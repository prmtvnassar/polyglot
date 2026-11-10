#!/usr/bin/env python3
"""Independent post-map inspection of actual Yosys JSON, not only its stats."""
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path
import hashlib
import json
import re

root = Path(__file__).resolve().parents[2]
builder = root / "test/output/pio_day_one/builder"
design_file = builder / "synth.json"
design = json.loads(design_file.read_text())
module = design["modules"]["pio_day_one_top"]
types = Counter(cell["type"] for cell in module["cells"].values())
allowed = {"ALU", "DFF", "DFFCE", "DFFPE", "DFFRE", "DFFSE", "GND", "VCC", "IBUF", "OBUF", "LUT1", "LUT2", "LUT3", "LUT4", "RAM16SDP4"}
assert not any(kind.startswith("$") for kind in types), "Unmapped generic cell remains"
assert set(types) <= allowed, f"Unexpected primitive type: {set(types) - allowed}"
assert len(module["cells"]) > 1000 and types["LUT4"] > 0, "Engine optimized away"
stats = json.loads((builder / "gowin_stats.json").read_text())
assert dict(types) == stats["design"]["num_cells_by_type"], "Stats and actual netlist disagree"
assert (builder / "synthesis.exit_code").read_text().strip() == "0"
assert (builder / "synthesis.status").read_text().strip() == "PASS"
log = (builder / "synthesis.log").read_text()
assert "ERROR:" not in log
assert "Found 0 SCCs in module pio_day_one_top." in log
assert "Found and reported 0 problems." in log
warnings = sorted(set(line.strip() for line in log.splitlines() if "Warning:" in line))
assert not any(re.search(r"multiple.*driver|latch|logic loop|unmapped|unsupported", warning, re.I) for warning in warnings)
retained = {}
for number in range(4):
    prefix = f"core.rp_pio.mach[{number}].machine."
    nets = [net for name, net in module["netnames"].items() if name.startswith(prefix)]
    bits = {bit for net in nets for bit in net["bits"] if isinstance(bit, int)}
    assert nets and bits, f"State machine {number} disappeared from implementation"
    retained[f"sm{number}"] = {"named_nets": len(nets), "nonconstant_net_bits": len(bits)}
result = {
    "status": "PASS", "top": "pio_day_one_top", "mapped_cells": sum(types.values()),
    "cell_types": dict(sorted(types.items())), "generic_cell_count": 0,
    "luts": sum(value for kind, value in types.items() if kind.startswith("LUT")),
    "flip_flops": sum(value for kind, value in types.items() if kind.startswith("DFF")),
    "abstract_io_buffers": types["IBUF"] + types["OBUF"],
    "all_four_machines_retained": retained, "warnings": warnings,
    "netlist_json_sha256": hashlib.sha256(design_file.read_bytes()).hexdigest(),
    "netlist_verilog_sha256": hashlib.sha256((builder / "synth.v").read_bytes()).hexdigest(),
    "synthesis_script_sha256_at_review": hashlib.sha256((root / "tools/synth_engine_day_one.sh").read_bytes()).hexdigest(),
    "yosys_commands_sha256": hashlib.sha256((builder / "synthesis.ys").read_bytes()).hexdigest(),
    "netlist_modified_utc": datetime.fromtimestamp(design_file.stat().st_mtime, timezone.utc).isoformat(),
    "limits": "Normalized FPGA experiment outside the interface-only gate. Synthesis only; abstract pads, no routing, timing closure, physical board test or ASIC-area evidence. The script hash is its value at review time, not proof of the version used to build an older netlist.",
}
print(json.dumps(result, indent=2))
