#!/usr/bin/env bash
set -euo pipefail

# Run from WSL/Linux. Default source is the isolated pinned import, not the SoC.
repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source_root=${PIO_SOURCE_ROOT:-"$repo_root/third_party/cramium_pio"}
wrapper_mode=${PIO_TEST_WRAPPER:-0}
if [[ "$wrapper_mode" == 1 ]]; then
    default_evidence="$repo_root/test/output/pio_day_one/verifier/wrapper"
    default_build="/tmp/protocol-emulator-pio-day-one-wrapper-verilator"
    trace_defines=(-DPIO_TOP_WRAPPER)
else
    default_evidence="$repo_root/test/output/pio_day_one/verifier"
    default_build="/tmp/protocol-emulator-pio-day-one-verilator"
    trace_defines=(-DPIO_INTERNAL_TRACE)
fi
evidence_root=${PIO_TEST_OUTPUT:-"$default_evidence"}
build_root=${PIO_TEST_BUILD:-"$default_build"}
mkdir -p "$evidence_root" "$build_root"

if [[ -f "$source_root/sources.f" ]]; then
    mapfile -t relative_sources < <(sed '/^[[:space:]]*#/d; /^[[:space:]]*$/d; s/\r$//' "$source_root/sources.f")
else
    relative_sources=(
        soc_oss/rtl/common/io_interface_def_v0.1.sv
        soc_oss/rtl/amba/apb_sfr_v0.1.sv
        soc_oss/rtl/amba/amba_components_v0.2.sv
        deps/pio/pio_apb.sv
        deps/pio/rp_pio.sv
        candidate/pio/rtl/pio_decoder.v
        candidate/pio/rtl/pio_divider.v
        candidate/pio/rtl/pio_fifo.v
        candidate/pio/rtl/pio_isr.v
        candidate/pio/rtl/pio_machine.v
        candidate/pio/rtl/pio_osr.v
        candidate/pio/rtl/pio_pc.v
        candidate/pio/rtl/pio_scratch.v
        sim_support/cdc_blinded.v
    )
fi
sources=()
for source in "${relative_sources[@]}"; do
    sources+=("$source_root/$source")
done
if [[ "$wrapper_mode" == 1 ]]; then
    sources+=("$repo_root/src/engine_day_one/pio_day_one_top.sv")
fi

{
    printf 'source_root=%s\nbuild_root=%s\nevidence_root=%s\n' "$source_root" "$build_root" "$evidence_root"
    verilator --version
    g++ --version | head -n 1
    printf 'verilator --binary --timing --trace --assert --Wno-fatal -Wno-TIMESCALEMOD -Wno-WIDTH -DFPGA %s --top-module pio_smoke_tb\n' "${trace_defines[*]}"
    printf 'source=%s\n' "${sources[@]}"
} > "$evidence_root/environment.log"

verilator --binary --timing --trace --assert \
    --Wno-fatal -Wno-TIMESCALEMOD -Wno-WIDTH -DFPGA "${trace_defines[@]}" \
    --top-module pio_smoke_tb \
    -I"$source_root/soc_oss/rtl/common" \
    --Mdir "$build_root" -j 2 \
    "${sources[@]}" "$repo_root/test/engine_day_one/pio_smoke_tb.sv" \
    > "$evidence_root/build.log" 2>&1

ulimit -c 0 || true
mkdir -p "$evidence_root/positive"
"$build_root/Vpio_smoke_tb" "+OUTDIR=$evidence_root/positive" \
    > "$evidence_root/positive/run.log" 2>&1
cat "$evidence_root/positive/run.log"

# Test the checker as well as the DUT. These injections alter only the testbench
# response sample/program seed. Expected nonzero exit plus a specific diagnostic
# proves a mismatch, timeout, error, or cycle error cannot silently pass.
for mutation in BAD_READBACK APB_TIMEOUT APB_ERROR BAD_DELAY; do
    mutation_dir="$evidence_root/negative_${mutation,,}"
    mkdir -p "$mutation_dir"
    set +e
    "$build_root/Vpio_smoke_tb" "+OUTDIR=$mutation_dir" "+INJECT_$mutation" \
        > "$mutation_dir/run.log" 2>&1
    status=$?
    set -e
    if [[ $status -eq 0 ]]; then
        printf 'FAIL: injected %s unexpectedly passed\n' "$mutation" >&2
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
        printf 'FAIL: injected %s failed for an unexpected reason\n' "$mutation" >&2
        exit 1
    fi
    printf 'PASS negative checker test: %s rejected (exit %s)\n' "$mutation" "$status"
done
printf '{"positive":"PASS","negative_readback":"PASS","negative_timeout":"PASS","negative_error":"PASS","negative_delay":"PASS"}\n' \
    > "$evidence_root/suite.json"
printf 'Evidence: %s\n' "$evidence_root"
