#!/usr/bin/env python3
"""Reproduce the unmodified, pinned Cramium PIO day-one extraction."""
from pathlib import Path
import hashlib
import json
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
UPSTREAM = ROOT / "research_notes/Protocol engine two week baseline/cram_soc"
DEST = ROOT / "third_party/cramium_pio"
COMMIT = "8a08e7e14c064331d7bffa5dfe61d1072ab606fe"
SOURCES = [
    "soc_oss/rtl/common/io_interface_def_v0.1.sv",
    "soc_oss/rtl/amba/apb_sfr_v0.1.sv",
    "soc_oss/rtl/amba/amba_components_v0.2.sv",
    "deps/pio/pio_apb.sv",
    "deps/pio/rp_pio.sv",
    "candidate/pio/rtl/pio_decoder.v",
    "candidate/pio/rtl/pio_divider.v",
    "candidate/pio/rtl/pio_fifo.v",
    "candidate/pio/rtl/pio_isr.v",
    "candidate/pio/rtl/pio_machine.v",
    "candidate/pio/rtl/pio_osr.v",
    "candidate/pio/rtl/pio_pc.v",
    "candidate/pio/rtl/pio_scratch.v",
    "sim_support/cdc_blinded.v",
]
INCLUDES = [
    "soc_oss/rtl/common/template.sv",
    "soc_oss/rtl/common/amba_interface_def_v0.2.sv",
]


def main():
    if "--check" in sys.argv[1:]:
        manifest = json.loads((DEST / "source_manifest.json").read_text(encoding="utf-8"))
        if manifest["commit"] != COMMIT or manifest["compilation_units"] != SOURCES:
            raise SystemExit("Import manifest revision or ordered source list does not match the pinned extraction")
        for item in manifest["files"]:
            actual = hashlib.sha256((DEST / item["path"]).read_bytes()).hexdigest()
            if actual != item["sha256"]:
                raise SystemExit(f"Imported source hash mismatch: {item['path']}")
        if (DEST / "sources.f").read_text(encoding="utf-8").splitlines() != SOURCES:
            raise SystemExit("sources.f does not match the ordered manifest")
        print(f"Verified SHA256 of {len(manifest['files'])} pinned extraction files")
        return
    revision = subprocess.check_output(
        ["git", "-C", str(UPSTREAM), "rev-parse", "HEAD"], text=True
    ).strip()
    if revision != COMMIT:
        raise SystemExit(f"Expected {COMMIT}; checkout is {revision}")
    files = []
    for relative in SOURCES + INCLUDES + ["LICENSE"]:
        source = UPSTREAM / relative
        data = source.read_bytes()
        committed = subprocess.check_output(
            ["git", "-C", str(UPSTREAM), "show", f"{COMMIT}:{relative}"]
        )
        if data != committed:
            # A Windows checkout may normalize line endings. Never import a
            # local modification: use the exact committed object instead.
            if data.replace(b"\r\n", b"\n") != committed.replace(b"\r\n", b"\n"):
                raise SystemExit(f"Locally modified upstream source: {relative}")
        target = DEST / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(committed)
        files.append({"path": relative, "sha256": hashlib.sha256(committed).hexdigest()})
    manifest = {
        "repository": "https://github.com/buncram/cram-soc",
        "commit": COMMIT,
        "top": "pio_ahb",
        "defines": ["FPGA"],
        "include_dirs": ["soc_oss/rtl/common", "soc_oss/rtl/amba"],
        "compilation_units": SOURCES,
        "include_dependencies": INCLUDES,
        "local_modifications": [],
        "files": files,
    }
    DEST.mkdir(parents=True, exist_ok=True)
    (DEST / "source_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    (DEST / "sources.f").write_text("\n".join(SOURCES) + "\n", encoding="utf-8")
    print(f"Imported {len(SOURCES)} compilation units, {len(INCLUDES)} includes and LICENSE at {COMMIT}")
    print(f"SHA256 manifest: {DEST / 'source_manifest.json'}")


if __name__ == "__main__":
    main()
