#!/usr/bin/env python3
"""Normalize only known Cramium SFR initial/reset conflicts for Gowin.

Imported RTL is untouched. FPGA power-up uses each SFR's specified async reset
value. External reset before engine use is mandatory; only post-reset behavior
is preserved. No instruction, reset or register update logic is changed.
"""
import argparse
import json
from pathlib import Path
import re

EXPECTED = {"clkdiv": 0x10000, "execctrl": 0x1F000, "shiftctrl": 0xC0000, "pinctrl": 0x14000000}
ALLOWED = re.compile(r"(?:core\.)?rp_pio\.sfr_sm([0-3])_(clkdiv|execctrl|shiftctrl|pinctrl)\.apb_sfr\.sfrdatarr")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input_json", type=Path)
    parser.add_argument("output_commands", type=Path)
    parser.add_argument("output_audit", type=Path)
    args = parser.parse_args()
    design = json.loads(args.input_json.read_text())
    if len(design["modules"]) != 1:
        raise SystemExit("Expected one fully elaborated PIO module")
    top, module = next(iter(design["modules"].items()))
    reset_by_bit, cell_by_bit = {}, {}
    for name, cell in module["cells"].items():
        if cell["type"] not in ("$adff", "$adffe"):
            continue
        reset = cell["parameters"]["ARST_VALUE"][::-1]
        for bit, value in zip(cell["connections"]["Q"], reset):
            if isinstance(bit, int):
                if bit in reset_by_bit and reset_by_bit[bit] != value:
                    raise SystemExit(f"Conflicting async reset drivers for bit {bit}")
                reset_by_bit[bit], cell_by_bit[bit] = value, name
    commands = ["# FPGA-only initial value normalization; imported RTL unchanged."]
    changes = []
    for name, net in module["netnames"].items():
        initial = net.get("attributes", {}).get("init")
        if initial is None:
            continue
        if len(initial) != len(net["bits"]):
            raise SystemExit(f"Unexpected init width for {name}")
        after, indices, cells = list(initial[::-1]), [], set()
        for index, bit in enumerate(net["bits"]):
            if not isinstance(bit, int) or bit not in reset_by_bit:
                continue
            reset_value = reset_by_bit[bit]
            if after[index] in "01" and reset_value in "01" and after[index] != reset_value:
                match = ALLOWED.fullmatch(name)
                if not match or after[index] != "0" or reset_value != "1":
                    raise SystemExit(f"Unexpected initial/reset conflict at {name}[{index}]")
                if not (EXPECTED[match.group(2)] >> index) & 1:
                    raise SystemExit(f"Conflict outside known SFR reset mask: {name}[{index}]")
                after[index] = reset_value
                indices.append(index)
                cells.add(cell_by_bit[bit])
        if indices:
            final = "".join(after[::-1])
            commands.append(f"setattr -set init {len(final)}'b{final} w:{name}")
            changes.append({"signal": name, "bit_indices": indices,
                "before_binary": initial, "after_binary": final,
                "source_cells": sorted(cells),
                "source_location": net.get("attributes", {}).get("src")})
    bits_changed = sum(len(c["bit_indices"]) for c in changes)
    if len(changes) != 16 or bits_changed != 40:
        raise SystemExit(f"Expected exactly 16 known SFRs / 40 bits; got {len(changes)} SFRs / {bits_changed} bits")
    audit = {"top": top, "upstream": "8a08e7e14c064331d7bffa5dfe61d1072ab606fe",
        "imported_rtl_modifications": [],
        "transform": "FPGA only: implicit two-state SFR startup zero -> specified async reset value, conflicting bits only",
        "required_contract": "Assert external reset before engine use. Only post-reset behavior is preserved.",
        "signals_changed": len(changes), "bits_changed": bits_changed, "changes": changes}
    args.output_commands.write_text("\n".join(commands) + "\n")
    args.output_audit.write_text(json.dumps(audit, indent=2) + "\n")
    print(f"Audited FPGA startup normalization: {len(changes)} SFRs, {bits_changed} bits; reset/ISA logic unchanged")


if __name__ == "__main__":
    main()
