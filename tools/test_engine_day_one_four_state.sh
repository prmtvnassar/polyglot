#!/usr/bin/env bash
set -euo pipefail
repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
evidence_root=${PIO_TEST_OUTPUT:-"$repo_root/test/output/pio_day_one/verifier"}
if [[ -f "$HOME/oss-cad-suite/environment" ]]; then
    source "$HOME/oss-cad-suite/environment"
fi
netlist=${PIO_GENERIC_NETLIST:-"$repo_root/test/output/pio_day_one/builder/generic_core.v"}
replay_name=${PIO_FOUR_STATE_LABEL:-four_state}
out="$evidence_root/$replay_name"
simulation_image="/tmp/protocol-emulator-pio-day-one-${replay_name}.vvp"
wrapper_mode=${PIO_TEST_WRAPPER:-0}
bench_defines=(-DPIO_FOUR_STATE)
sim_libraries=("$(yosys-config --datdir)/simlib.v")
if [[ "${PIO_GOWIN_CELLS:-0}" == 1 ]]; then
    sim_libraries+=("$(yosys-config --datdir)/gowin/cells_sim.v")
    bench_defines+=(-DPIO_MAPPED_GOWIN)
fi
first_compare_cycle=1
if [[ "$wrapper_mode" == 1 ]]; then
    bench_defines+=(-DPIO_TOP_WRAPPER)
    # The first sample precedes the explicit external reset assertion. Compare
    # from its first settled reset edge, rather than making a power-up claim.
    first_compare_cycle=2
fi
mkdir -p "$out"
if [[ ! -f "$netlist" ]]; then
    printf 'Generate the generic export first: bash tools/synth_engine_day_one.sh --generic-core\n' >&2
    exit 1
fi
compile_command=(iverilog -g2012 "${bench_defines[@]}" -s pio_smoke_tb
    -o "$simulation_image" "${sim_libraries[@]}"
    "$netlist" "$repo_root/test/engine_day_one/pio_smoke_tb.sv")
{
    iverilog -V 2>/dev/null | head -n 2
    printf 'Netlist: %s\n' "$netlist"
    sha256sum "$netlist"
    printf 'Simulation libraries:\n'
    sha256sum "${sim_libraries[@]}"
    printf 'Command: '
    printf '%q ' "${compile_command[@]}"
    printf '\n'
} > "$out/environment.log"
"${compile_command[@]}" > "$out/build.log" 2>&1
vvp "$simulation_image" "+OUTDIR=$out" \
    > "$out/run.log" 2>&1
cat "$out/run.log"
for mutation in BAD_READBACK APB_TIMEOUT APB_ERROR BAD_DELAY; do
    mutation_dir="$out/negative_${mutation,,}"
    mkdir -p "$mutation_dir"
    set +e
    vvp "$simulation_image" \
        "+OUTDIR=$mutation_dir" "+INJECT_$mutation" > "$mutation_dir/run.log" 2>&1
    status=$?
    set -e
    if [[ $status -eq 0 ]]; then
        printf 'FAIL: four-state injected %s unexpectedly passed\n' "$mutation" >&2
        exit 1
    fi
    case "$mutation" in
        BAD_READBACK) expected='READBACK instruction slot 0' ;;
        APB_TIMEOUT) expected='APB_TIMEOUT:' ;;
        APB_ERROR) expected='APB_PSLVERR asserted' ;;
        BAD_DELAY) expected='TOGGLE_TIMING SET \[3\] baseline' ;;
    esac
    if ! grep -q -- "$expected" "$mutation_dir/run.log"; then
        cat "$mutation_dir/run.log" >&2
        printf 'FAIL: four-state injected %s failed for unexpected reason\n' "$mutation" >&2
        exit 1
    fi
    printf 'PASS four-state negative checker test: %s rejected (exit %s)\n' "$mutation" "$status"
done
printf '{"positive":"PASS","negative_readback":"PASS","negative_timeout":"PASS","negative_error":"PASS","negative_delay":"PASS"}\n' \
    > "$out/suite.json"
python3 "$repo_root/test/engine_day_one/compare_traces.py" "$evidence_root" "$replay_name" "$first_compare_cycle" \
    > "$out/trace_comparison.json"
cat "$out/trace_comparison.json"
printf 'Four-state evidence: %s\n' "$out"
