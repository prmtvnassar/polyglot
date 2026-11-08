#!/usr/bin/env python3
"""Independent comparison of imported bytes with pinned Git objects."""
from pathlib import Path
import hashlib
import json
import subprocess

root = Path(__file__).resolve().parents[2]
import_root = root / "third_party/cramium_pio"
upstream = root / "research_notes/Protocol engine two week baseline/cram_soc"
manifest = json.loads((import_root / "source_manifest.json").read_text())
results = []
for item in manifest["files"]:
    committed = subprocess.check_output(
        ["git", "-C", str(upstream), "show", f"{manifest['commit']}:{item['path']}"]
    )
    imported = (import_root / item["path"]).read_bytes()
    assert imported == committed, f"Imported file differs from Git object: {item['path']}"
    digest = hashlib.sha256(committed).hexdigest()
    assert digest == item["sha256"], f"Manifest hash mismatch: {item['path']}"
    results.append({"file": item["path"], "sha256": digest, "matches_git_object": True})
print(json.dumps({"status": "PASS", "commit": manifest["commit"], "files": results}, indent=2))
