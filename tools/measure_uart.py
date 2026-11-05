#!/usr/bin/env python3
"""Reproducible generic/IHP cell comparison; not physical-design signoff."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "test/output/uart_area"
PDK_REVISION = "597570eec556a473d1eedb22c055545d4522f442"


def ihp_library():
    directory = OUT / "pdk"
    directory.mkdir(parents=True, exist_ok=True)
    base = f"https://raw.githubusercontent.com/IHP-GmbH/ihp-sg13cmos5l/{PDK_REVISION}/libs.ref/sg13cmos5l_stdcell/"
    paths = {"typ.lib": "lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib",
             "cells.cdl": "cdl/sg13cmos5l_stdcell.cdl"}
    for filename, remote in paths.items():
        # Always fetch from the pinned revision; a cached file is not evidence
        # that it came from that revision.
        with urlopen(base + remote, timeout=60) as response:
            (directory / filename).write_bytes(response.read())
    text = (directory / "typ.lib").read_text()
    cells = list(re.finditer(r'\bcell\s*\(\s*"?(\w+)"?\s*\)\s*\{', text))
    areas = {}
    for index, cell in enumerate(cells):
        end = cells[index + 1].start() if index + 1 < len(cells) else len(text)
        area = re.search(r'\barea\s*:\s*([\d.]+)', text[cell.end():end])
        areas[cell[1]] = float(area[1])
    transistors = {}
    current = None
    for line in (directory / "cells.cdl").read_text().splitlines():
        fields = line.split()
        if not fields:
            continue
        if fields[0].upper() == ".SUBCKT":
            current = fields[1]
            transistors[current] = 0
        elif fields[0].upper() == ".ENDS":
            current = None
        elif current and fields[0][0].upper() == "M":
            multiplicity = re.search(r'\bm=([\d.]+)', line, re.I)
            transistors[current] += float(multiplicity[1]) if multiplicity else 1
        elif current and fields[0][0].upper() == "X":
            raise ValueError("Hierarchical CDL requires a recursive transistor count")
    hashes = {name: hashlib.sha256((directory / name).read_bytes()).hexdigest() for name in paths}
    return directory / "typ.lib", areas, transistors, hashes


def measure(name, sources, top, library=None):
    script = OUT / f"{name}.ys"
    netlist = OUT / f"{name}.json"
    mapping = f"synth -top {top} -flatten\ncheck -assert\nstat\n"
    if library:
        lib = library[0].as_posix()
        mapping = (f"synth -top {top} -flatten -noabc\n"
                   f"read_liberty -lib -ignore_miss_func {lib}\n"
                   f"dfflibmap -liberty {lib}\nabc -liberty {lib}\nclean\ncheck -assert\nstat -liberty {lib}\n")
    script.write_text(
        "read_verilog " + " ".join(sources) + "\n"
        + mapping
        + f"write_json {netlist.as_posix()}\n",
        encoding="utf-8",
    )
    subprocess.run(["yosys", "-Q", "-T", "-l", str(OUT / f"{name}.log"),
                    "-s", str(script)], cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
    cells = json.loads(netlist.read_text())["modules"][top]["cells"]
    cells = {name: cell for name, cell in cells.items() if cell["type"] != "$scopeinfo"}
    counts = {}
    for cell in cells.values():
        kind = cell["type"]
        counts[kind] = counts.get(kind, 0) + 1
    flops = sum(n for kind, n in counts.items() if "DFF" in kind)
    result = {"total_generic_cells": len(cells), "flip_flops": flops,
            "combinational_generic_cells": len(cells) - flops, "cell_types": counts,
            "sha256": {s: hashlib.sha256((ROOT / s).read_bytes()).hexdigest() for s in sources}}
    if library:
        if any(kind not in library[1] or kind not in library[2] for kind in counts):
            raise ValueError(f"Unmapped or unknown cell in {name}: {counts}")
        result = {"mapped_cells": len(cells), "cell_types": counts, "sha256": result["sha256"],
                  "cell_area_um2": round(sum(library[1][k] * n for k, n in counts.items()), 4),
                  "schematic_mos_instances": int(sum(library[2][k] * n for k, n in counts.items()))}
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ihp", action="store_true", help="download pinned IHP library; map and count cell MOS instances")
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    library = ihp_library() if args.ihp else None
    report = {"tool": subprocess.check_output(["yosys", "-V"], text=True).strip(),
              "divisor": 434, "measurement": "generic cells; no PDK, no placement or timing"}
    if library:
        report.update(measurement="IHP typical 1.2V/25C, default ABC mapping, no timing target or physical design",
                      pdk_revision=PDK_REVISION, library_sha256=library[3],
                      exclusions="pads, tie cells, clock tree, routing, fillers, post-route resizing; MOS fingers are not counted separately")
    for name, sources, top in (
        ("counted", ["test/area/uart_tx_counted.v"], "uart_tx_counted"),
        ("marker", ["src/uart_tx.v"], "uart_tx"),
        ("chip", ["src/uart_tx.v", "src/project.v"], "tt_um_prmtvnassar_protocol_emulator"),
        ("board_demo", ["src/uart_tx.v", "src/project.v", "fpga/tang_mega_138k/uart_demo.v"], "uart_demo"),
    ):
        report[name] = measure(name + ("_ihp" if library else ""), sources, top, library)
        r = report[name]
        if library:
            print(f"{name}: {r['cell_area_um2']} um^2, {r['schematic_mos_instances']} schematic MOS instances, {r['mapped_cells']} cells")
        else:
            print(f"{name}: {r['flip_flops']} flip-flops, {r['combinational_generic_cells']} logic cells")
    (OUT / ("summary_ihp.json" if library else "summary.json")).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
