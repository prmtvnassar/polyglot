#!/usr/bin/env bash
# Runs every engine test. Needs node and iverilog on the PATH (verilator is used if present).
#   bash test/run.sh                                    everything, on src/polyglot_core.v
#   FIRMWARE=some/folder bash test/run.sh               the original programs from another folder
#   ENGINE_V=other/engine.v bash test/run.sh            another Verilog engine (skips the broken copies)
#   RANDOM_PROGRAMS=5000 BROKEN_PROGRAMS=200 bash test/run.sh   more random programs (default 400, 50)
# The cocotb chip test is separate: cd test && make
set -euo pipefail
cd "$(dirname "$0")"
root=$(cd .. && pwd)
core=${ENGINE_V:-$root/src/polyglot_core.v}
core=$(for f in $core; do case $f in /*) echo "$f";; *) echo "$root/$f";; esac; done)
export ENGINE_V="$core"
[ -n "${FIRMWARE:-}" ] && case $FIRMWARE in /*) ;; *) export FIRMWARE="$root/$FIRMWARE";; esac
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

echo "== 1. every program against independent protocol models"
node programs.test.js
echo "== 2. Verilog against the simulator, tick by tick; broken copies"
node verilog.test.js "${RANDOM_PROGRAMS:-400}" "${BROKEN_PROGRAMS:-50}"
echo "== 3. reset, stop and start, loading, divider"
# shellcheck disable=SC2086
iverilog -g2012 -o "$tmp/control.vvp" testbenches/tb_control.v $core
vvp -n "$tmp/control.vvp" | grep -v '\$finish' | tee "$tmp/control.log"
grep -q '^CONTROL PASS$' "$tmp/control.log"
echo "== 4. pin cleaning (src/pin_sync.v)"
iverilog -g2012 -o "$tmp/pinsync.vvp" testbenches/tb_pinsync.v "$root/src/pin_sync.v"
vvp -n "$tmp/pinsync.vvp" | grep -v '\$finish' | tee "$tmp/pinsync.log"
grep -q '^PINSYNC PASS$' "$tmp/pinsync.log"
if command -v verilator >/dev/null; then
  echo "== 5. lint"
  # shellcheck disable=SC2086
  verilator --lint-only -Wall --top-module polyglot_core $core
  verilator --lint-only -Wall "$root/src/pin_sync.v"
  echo "lint clean"
fi
echo "ALL ENGINE TESTS PASS"
