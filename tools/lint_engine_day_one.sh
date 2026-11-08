#!/usr/bin/env bash
# All default Verilator diagnostics remain visible in the saved log. Warnings
# are deliberately nonfatal so they can be inventoried separately from errors.
set -euo pipefail
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
out="$repo_root/test/output/pio_day_one/builder"
mkdir -p "$out"
python3 "$repo_root/tools/import_cramium_pio.py" --check
cd "$repo_root/third_party/cramium_pio"
verilator --version > "$out/lint.environment.txt"
set +e
verilator --lint-only --Wno-fatal --top-module pio_ahb -DFPGA \
    -Isoc_oss/rtl/common -Isoc_oss/rtl/amba -f sources.f \
    > "$out/lint.log" 2>&1
result=$?
set -e
printf '%s\n' "$result" > "$out/lint.exit_code"
python3 - "$out/lint.log" "$result" <<'PY'
from collections import Counter
from pathlib import Path
import re
import sys
log = Path(sys.argv[1]).read_text()
warnings = Counter(re.findall(r"%Warning-([A-Z0-9_]+):", log))
errors = re.findall(r"^%Error.*", log, re.MULTILINE)
print(f"Verilator elaboration exit: {sys.argv[2]}")
print(f"Warning categories (not suppressed): {dict(sorted(warnings.items()))}")
print(f"Errors: {len(errors)}")
print(f"Full log: {sys.argv[1]}")
for error in errors:
    print(error)
PY
exit "$result"
