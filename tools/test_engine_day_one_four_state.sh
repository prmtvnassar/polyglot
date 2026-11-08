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
mkdir -p "$out"
if [[ ! -f "$netlist" ]]; then
    printf 'Generate the generic export first: bash tools/synth_engine_day_one.sh --generic-core\n' >&2
    exit 1
fi
{
    iverilog -V 2>/dev/null | head -n 2
    printf 'Netlist: %s\n' "$netlist"
    sha256sum "$netlist"
    printf 'iverilog -g2012 -DPIO_FOUR_STATE -s pio_smoke_tb <Yosys simlib.v> <generic_core.v> <pio_smoke_tb.sv>\n'
} > "$out/environment.log"
iverilog -g2012 -DPIO_FOUR_STATE -s pio_smoke_tb \
    -o /tmp/protocol-emulator-pio-day-one-four-state.vvp \
    "$(yosys-config --datdir)/simlib.v" \
    "$netlist" "$repo_root/test/engine_day_one/pio_smoke_tb.sv" \
    > "$out/build.log" 2>&1
vvp /tmp/protocol-emulator-pio-day-one-four-state.vvp "+OUTDIR=$out" \
    > "$out/run.log" 2>&1
cat "$out/run.log"
for mutation in BAD_READBACK APB_TIMEOUT APB_ERROR BAD_DELAY; do
    mutation_dir="$out/negative_${mutation,,}"
    mkdir -p "$mutation_dir"
    set +e
    vvp /tmp/protocol-emulator-pio-day-one-four-state.vvp \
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
python3 "$repo_root/test/engine_day_one/compare_traces.py" "$evidence_root" "$replay_name" \
    > "$out/trace_comparison.json"
cat "$out/trace_comparison.json"
printf 'Four-state evidence: %s\n' "$out"
