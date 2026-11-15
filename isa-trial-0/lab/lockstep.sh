# Step 2 of 2 (WSL with oss-cad-suite): simulate the core on every dumped case at div = 1
# and compare its state after every tick with the JS model's trace.
# Pass te16_core_mutant.v as the argument to see the check fail.
cd "$(dirname "$0")"
export PATH=$HOME/oss-cad-suite/bin:$PATH
iverilog -g2012 -o run/sim tb_lockstep.v "${1:-te16_core.v}" || exit 1
fail=0
while read c ticks ntx; do
  (cd run/$c && vvp -n ../sim +ticks=$ticks +ntx=$ntx > /dev/null)
  if cmp -s run/$c/js_trace.txt run/$c/rtl_trace.txt; then echo "$c: MATCH ($ticks ticks)"
  else echo "$c: MISMATCH"; fail=1; fi
done < run/cases.txt
exit $fail
