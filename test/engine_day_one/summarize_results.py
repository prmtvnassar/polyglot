#!/usr/bin/env python3
"""Summarize completed evidence and independently constrain the FPGA init diff."""
from pathlib import Path
import hashlib
import json
import re

root = Path(__file__).resolve().parents[2]
evidence = root / "test/output/pio_day_one/verifier"
builder = root / "test/output/pio_day_one/builder"

def read_json(path):
    return json.loads(path.read_text())

variants = ["positive", "four_state", "normalized_four_state"]
metrics = {name: read_json(evidence / name / "metrics.json") for name in variants}
assert all(m["status"] == "PASS" for m in metrics.values())
keys = [key for key in metrics["positive"] if key != "simulation"]
for name, data in metrics.items():
    assert all(data[key] == metrics["positive"][key] for key in keys), f"Metrics differ: {name}"
for subdir in [evidence, evidence / "four_state", evidence / "normalized_four_state"]:
    assert all(value == "PASS" for value in read_json(subdir / "suite.json").values())
comparisons = {
    name: read_json(evidence / name / "trace_comparison.json")
    for name in variants[1:]
}
assert all(c["status"] == "PASS" for c in comparisons.values())

before = (builder / "generic_core.v").read_text().splitlines()
after = (builder / "normalized_core.v").read_text().splitlines()
assert len(before) == len(after), "Normalization changed Verilog line count"
pattern = re.compile(
    r"\s*reg \[31:0\] \\(rp_pio\.sfr_sm([0-3])_(clkdiv|execctrl|shiftctrl|pinctrl)"
    r"\.apb_sfr\.sfrdatarr)\s*= 32'd(\d+);"
)
reset_values = {"clkdiv": 0x10000, "execctrl": 0x1F000, "shiftctrl": 0xC0000, "pinctrl": 0x14000000}
changed_signals = set()
changed_bits = 0
for old, new in zip(before, after):
    if old == new:
        continue
    a, b = pattern.fullmatch(old), pattern.fullmatch(new)
    assert a and b and a.group(1) == b.group(1), f"Unexpected logic/text change: {old!r} / {new!r}"
    assert int(a.group(4)) == 0 and int(b.group(4)) == reset_values[b.group(3)]
    changed_signals.add(a.group(1))
    changed_bits += int(b.group(4)).bit_count()
assert len(changed_signals) == 16 and changed_bits == 40
import_review = read_json(evidence / "import_crossreview.json")
assert import_review["status"] == "PASS" and len(import_review["files"]) == 17
summary = {
    "status": "PASS",
    "upstream_commit": import_review["commit"],
    "functional_runs": {name: value["status"] for name, value in metrics.items()},
    "assertions_per_run": metrics["positive"]["checks"],
    "metrics": metrics["positive"],
    "negative_checker_cases_per_run": 4,
    "external_cycles_compared": {name: value["cycles_compared"] for name, value in comparisons.items()},
    "independent_import_hashes_verified": 17,
    "independent_normalization_diff": {"initializer_signals_only": 16, "bits_changed": 40, "reset_before_use_required": True},
    "limits": ["No physical board test", "No UART/I2C protocol implementation", "No routed FPGA timing or ASIC area", "No watchdog or two-clock safe-abort guarantee", "No pre-reset or general formal equivalence", "SET/WAIT smoke does not prove FIFO/OUT/IN instruction correctness"],
}
if (evidence / "wrapper/positive/metrics.json").exists():
    wrapper_metrics = read_json(evidence / "wrapper/positive/metrics.json")
    wrapper_four_state = read_json(evidence / "wrapper_normalized_four_state/metrics.json")
    for data in (wrapper_metrics, wrapper_four_state):
        assert all(data[key] == metrics["positive"][key] for key in keys)
    for path in (evidence / "wrapper/suite.json", evidence / "wrapper_normalized_four_state/suite.json"):
        assert all(value == "PASS" for value in read_json(path).values())
    comparison = read_json(evidence / "wrapper_normalized_four_state/trace_comparison.json")
    assert comparison["status"] == "PASS" and comparison["first_cycle_compared"] == 2
    summary["external_reset_wrapper"] = {
        "rtl": "PASS", "four_state_normalized": "PASS",
        "negative_checker_cases_per_run": 4,
        "first_cycle_compared": 2, "cycles_compared": comparison["cycles_compared"],
        "contract": "explicit external reset assertion before use; first clock sample is pre-reset and excluded",
        "normalized_input_json_sha256": hashlib.sha256((evidence / "wrapper_normalized_input.json").read_bytes()).hexdigest(),
        "normalized_top_verilog_sha256": hashlib.sha256((evidence / "wrapper_normalized_top.v").read_bytes()).hexdigest(),
    }
if (evidence / "gowin_mapped_four_state/metrics.json").exists():
    mapped_path = evidence / "gowin_mapped_four_state"
    mapped = read_json(mapped_path / "metrics.json")
    assert all(mapped[key] == metrics["positive"][key] for key in keys)
    assert "mapped Gowin netlist" in mapped["simulation"]
    assert all(value == "PASS" for value in read_json(mapped_path / "suite.json").values())
    comparison = read_json(mapped_path / "trace_comparison.json")
    assert comparison["status"] == "PASS" and comparison["first_cycle_compared"] == 2
    review = read_json(evidence / "synthesis_crossreview.json")
    assert review["status"] == "PASS" and review["generic_cell_count"] == 0
    assert review["netlist_verilog_sha256"] == hashlib.sha256((builder / "synth.v").read_bytes()).hexdigest()
    hashes = {}
    for line in (mapped_path / "environment.log").read_text().splitlines():
        match = re.fullmatch(r"([0-9a-f]{64})\s+(.+)", line)
        if match:
            hashes[match.group(2)] = match.group(1)
    libraries = {name: digest for name, digest in hashes.items() if name.endswith("/simlib.v") or name.endswith("/gowin/cells_sim.v")}
    assert len(libraries) == 2 and review["netlist_verilog_sha256"] in hashes.values()
    summary["gowin_mapped_replay"] = {
        "status": "PASS", "assertions": mapped["checks"],
        "negative_checker_cases": 4,
        "first_cycle_compared": 2, "cycles_compared": comparison["cycles_compared"],
        "netlist_verilog_sha256": review["netlist_verilog_sha256"],
        "simulation_libraries_sha256": libraries,
        "scope": "functional four-state simulation of mapped wrapper; no routed delays or physical board test",
    }
print(json.dumps(summary, indent=2))
