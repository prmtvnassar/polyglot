#!/usr/bin/env bash
# Default: unmodified Gowin synthesis gate. FPGA normalization is opt-in.
# No placement/routing, bitstream or hardware programming.
set -euo pipefail
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
out="$repo_root/test/output/pio_day_one/builder"
mkdir -p "$out"
mode="${1:---unmodified}"
case "$mode" in
    --frontend-help|--generic-core|--normalized-generic-core|--unmodified|--fpga-normalized) ;;
    *) printf 'Unknown mode: %s\n' "$mode" >&2; exit 2 ;;
esac
if [[ "$mode" == "--unmodified" ]]; then
    # Invalidate old results even if source checking or the frontend fails.
    rm -f -- "$out/synthesis_unmodified.exit_code" "$out/synthesis_unmodified.log" \
        "$out/synthesis_unmodified.console.log" "$out/synthesis_unmodified.ys" \
        "$out/synth_unmodified.json" "$out/synth_unmodified.v" "$out/unmodified_stats.json"
    printf 'RUNNING\n' > "$out/synthesis_unmodified.status"
    trap 'result=$?; if [[ ! -f "$out/synthesis_unmodified.exit_code" ]]; then printf "%s\n" "$result" > "$out/synthesis_unmodified.exit_code"; printf "FAIL\n" > "$out/synthesis_unmodified.status"; fi' EXIT
fi
python3 "$repo_root/tools/import_cramium_pio.py" --check
if [[ -f "$HOME/oss-cad-suite/environment" ]]; then
    source "$HOME/oss-cad-suite/environment"
fi
if [[ "$mode" == "--frontend-help" ]]; then
    yosys -V
    yosys -m slang -Q -T -p 'help read_slang'
    exit
fi
cd "$repo_root/third_party/cramium_pio"
top=pio_day_one_top
prefix=generic_top
extra="$repo_root/src/engine_day_one/pio_day_one_top.sv"
if [[ "$mode" == "--generic-core" || "$mode" == "--normalized-generic-core" ]]; then
    top=pio_ahb
    prefix=generic_core
    extra=""
fi
{
    date -u '+UTC %Y-%m-%dT%H:%M:%SZ'
    yosys -V
    verilator --version
    printf 'Slang plugin: %s\n' "$(yosys-config --datdir)/plugins/slang.so"
    printf 'Synthesis mapping family: gw5a; no package placement is performed\n'
    printf 'Prospective route device: GW5AST-LV138PG484AC1/I0, family GW5AST-138C\n'
    printf 'Physical board revision: UNKNOWN; no hardware programmed\n'
    printf 'Top: %s; APB/execution clock target: 50 MHz / 20 ns (not timing closure)\n' "$top"
    printf 'Upstream: 8a08e7e14c064331d7bffa5dfe61d1072ab606fe; imported RTL unchanged\n'
} > "$out/$prefix.environment.txt"
# Single unit retains upstream shared macros. Logic->bit constant sfrlock
# wildcard type diagnostics are demoted but visible. No widths are changed.
cat > "$out/$prefix.ys" <<EOF
read_slang --single-unit --top $top -Wno-error=implicit-port-type-mismatch -DFPGA -Isoc_oss/rtl/common -Isoc_oss/rtl/amba -f sources.f $extra
hierarchy -check -top $top
proc
opt
check -assert
scc -expect 0
tee -o $out/$prefix.stats.json stat -json
write_json $out/$prefix.json
write_rtlil $out/$prefix.il
write_verilog -noattr $out/$prefix.v
EOF
yosys -m slang -Q -T -l "$out/$prefix.log" -s "$out/$prefix.ys" > "$out/$prefix.console.log" 2>&1
if [[ "$mode" == "--generic-core" ]]; then
    tail -n 12 "$out/$prefix.console.log"
    exit
fi
if [[ "$mode" == "--unmodified" ]]; then
    # Separate outputs prevent an old normalized netlist being mistaken for a
    # successful unmodified run after a failed mapper invocation.
    cat > "$out/synthesis_unmodified.ys" <<EOF
read_rtlil $out/$prefix.il
synth_gowin -family gw5a -nowidelut -top pio_day_one_top -json $out/synth_unmodified.json
check -assert
scc -expect 0
select -assert-none t:\$*
tee -o $out/unmodified_stats.json stat -json
write_verilog -noattr $out/synth_unmodified.v
EOF
    set +e
    yosys -Q -T -l "$out/synthesis_unmodified.log" -s "$out/synthesis_unmodified.ys" > "$out/synthesis_unmodified.console.log" 2>&1
    result=$?
    set -e
    printf '%s\n' "$result" > "$out/synthesis_unmodified.exit_code"
    if [[ "$result" == 0 ]]; then
        printf 'PASS\n' > "$out/synthesis_unmodified.status"
    else
        printf 'FAIL\n' > "$out/synthesis_unmodified.status"
    fi
    tail -n 15 "$out/synthesis_unmodified.console.log"
    exit "$result"
fi
printf 'Experimental mode: changes internal FPGA startup values; reset before use.\n' >&2
python3 "$repo_root/tools/normalize_engine_fpga_init.py" \
    "$out/$prefix.json" "$out/$prefix.normalize.ys" "$out/$prefix.normalization_audit.json"
if [[ "$mode" == "--normalized-generic-core" ]]; then
    cat > "$out/normalized_core.ys" <<EOF
read_rtlil $out/$prefix.il
script $out/$prefix.normalize.ys
check -assert
scc -expect 0
write_verilog -noattr $out/normalized_core.v
EOF
    yosys -Q -T -l "$out/normalized_core.log" -s "$out/normalized_core.ys" > "$out/normalized_core.console.log" 2>&1
    tail -n 12 "$out/normalized_core.console.log"
    exit
fi
cat > "$out/synthesis.ys" <<EOF
read_rtlil $out/$prefix.il
script $out/$prefix.normalize.ys
write_json $out/normalized_top.json
synth_gowin -family gw5a -nowidelut -top pio_day_one_top -run begin:map_ffs
write_rtlil $out/pre_dfflegalize.il
synth_gowin -family gw5a -nowidelut -top pio_day_one_top -run map_ffs: -json $out/synth.json
check -assert
scc -expect 0
select -assert-none t:\$*
tee -o $out/gowin_stats.json stat -json
write_verilog -noattr $out/synth.v
EOF
printf 'RUNNING\n' > "$out/synthesis.status"
rm -f -- "$out/synthesis.exit_code"
set +e
yosys -Q -T -l "$out/synthesis.log" -s "$out/synthesis.ys" > "$out/synthesis.console.log" 2>&1
result=$?
set -e
printf '%s\n' "$result" > "$out/synthesis.exit_code"
if [[ "$result" == 0 ]]; then
    printf 'PASS\n' > "$out/synthesis.status"
else
    printf 'FAIL\n' > "$out/synthesis.status"
fi
tail -n 50 "$out/synthesis.console.log"
exit "$result"
