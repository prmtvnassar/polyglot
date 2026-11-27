#!/usr/bin/env bash
# Runs every engine test. Needs node and iverilog on the PATH (verilator is used if present).
#   bash test/engine/run.sh            test the programs in firmware/ on the reference engine
#   FIRMWARE=some/folder bash test/engine/run.sh                 test programs from another folder
#   ENGINE_V="src/te16_core.v src/te16_imem.v" bash test/engine/run.sh   test your own Verilog
#   ENGINE_JS=other/engine.js bash test/engine/run.sh            use a different assembler and model (default tools/engine.js)
set -euo pipefail
cd "$(dirname "$0")"
root=$(cd ../.. && pwd)
core=${ENGINE_V:-$root/test/engine/reference/te16_core.v}
core=$(for f in $core; do case $f in /*) echo "$f";; *) echo "$root/$f";; esac; done)
export ENGINE_V="$core"
[ -n "${FIRMWARE:-}" ] && case $FIRMWARE in /*) ;; *) export FIRMWARE="$root/$FIRMWARE";; esac
[ -n "${ENGINE_JS:-}" ] && case $ENGINE_JS in /*) ;; *) export ENGINE_JS="$root/$ENGINE_JS";; esac
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

echo "== 1. programs against independent protocol models"
node programs.test.js
echo "== 1b. instruction set v1 programs (firmware/v1/) with the chip's pin delay"
node v1.test.js
echo "== 2. Verilog against the software model, tick by tick"
node lockstep.js "${RANDOM_PROGRAMS:-400}"
if [ "$core" != "$root/test/engine/reference/te16_core.v" ]; then
  echo "== 2b. broken copies of the v1 engine (each must be caught)"
  node v1_broken.js "${V1_BROKEN_PROGRAMS:-50}"
fi
echo "== 3. reset, stop and start, loading, divider"
# shellcheck disable=SC2086
iverilog -g2012 -o "$tmp/control.vvp" ../testbenches/tb_control.v $core
vvp -n "$tmp/control.vvp" | grep -v '\$finish' | tee "$tmp/control.log"
grep -q '^CONTROL PASS$' "$tmp/control.log"
echo "== 4. pin cleaning (src/pin_sync.v)"
iverilog -g2012 -o "$tmp/pinsync.vvp" ../testbenches/tb_pinsync.v "$root/src/pin_sync.v"
vvp -n "$tmp/pinsync.vvp" | grep -v '\$finish' | tee "$tmp/pinsync.log"
grep -q '^PINSYNC PASS$' "$tmp/pinsync.log"
if command -v verilator >/dev/null; then
  echo "== 5. lint"
  # shellcheck disable=SC2086
  verilator --lint-only -Wall --top-module te16_core $core
  verilator --lint-only -Wall "$root/src/pin_sync.v"
  echo "lint clean"
fi
echo "ALL ENGINE TESTS PASS"
