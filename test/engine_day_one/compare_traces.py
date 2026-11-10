#!/usr/bin/env python3
"""Compare all external trace samples of the RTL and translated core smoke runs.

This is bounded stimulus equivalence, not formal equivalence of every PIO mode.
Private debug columns intentionally do not participate in the comparison.
"""
from pathlib import Path
import csv
import json
import sys

root = Path(__file__).resolve().parents[2]
evidence = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "test/output/pio_day_one/verifier"
replay_name = sys.argv[2] if len(sys.argv) > 2 else "four_state"
first_cycle = int(sys.argv[3]) if len(sys.argv) > 3 else 1
rtl = list(csv.DictReader((evidence / "positive/cycles.csv").open()))
translated = list(csv.DictReader((evidence / replay_name / "cycles.csv").open()))
fields = [
    "cycle", "phase", "resetn", "gpio_in", "gpio_out", "gpio_oe", "peer_low",
    "psel", "penable", "paddr", "prdata",
]
assert len(rtl) == len(translated), f"Trace lengths differ: {len(rtl)} / {len(translated)}"
first_checked = first_cycle - 1
assert rtl[first_checked]["resetn"] == translated[first_checked]["resetn"] == "0", "Comparison must start under reset"
checked = 0
for a, b in zip(rtl, translated):
    if int(a["cycle"]) < first_cycle:
        continue
    # Samples begin 1 ns AFTER the first rising clock edge under reset.
    # Power-up/pre-reset state is deliberately outside this comparison.
    for field in fields:
        assert a[field].lower() == b[field].lower(), (
            f"cycle {a['cycle']} field {field}: RTL {a[field]} != translated {b[field]}"
        )
    checked += 1
print(json.dumps({
    "status": "PASS", "first_cycle_compared": first_cycle,
    "cycles_compared": checked, "external_fields": fields,
    "scope": "day-one stimulus from first settled reset clock through repeatable restart; excludes pre-reset state; not formal equivalence",
}, indent=2))
