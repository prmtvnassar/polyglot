# Reproduce the standalone extraction/elaboration check. This is not a functional test.
$ErrorActionPreference = 'Stop'
$checkout = Join-Path $PSScriptRoot 'cram_soc'
$sources = @(
    'soc_oss/rtl/common/io_interface_def_v0.1.sv',
    'soc_oss/rtl/amba/apb_sfr_v0.1.sv',
    'soc_oss/rtl/amba/amba_components_v0.2.sv',
    'deps/pio/pio_apb.sv',
    'deps/pio/rp_pio.sv',
    'candidate/pio/rtl/pio_decoder.v',
    'candidate/pio/rtl/pio_divider.v',
    'candidate/pio/rtl/pio_fifo.v',
    'candidate/pio/rtl/pio_isr.v',
    'candidate/pio/rtl/pio_machine.v',
    'candidate/pio/rtl/pio_osr.v',
    'candidate/pio/rtl/pio_pc.v',
    'candidate/pio/rtl/pio_scratch.v',
    'sim_support/cdc_blinded.v'
)
# WSL writes warning diagnostics to stderr even on a successful check.
$ErrorActionPreference = 'Continue'
& wsl -d Ubuntu --cd $checkout -- verilator --lint-only --Wno-fatal -Wno-TIMESCALEMOD -Wno-WIDTH --top-module pio_ahb -DFPGA -Isoc_oss/rtl/common @sources *> (Join-Path $PSScriptRoot 'cramium_lint.log')
$lintExit = $LASTEXITCODE
Get-Content -LiteralPath (Join-Path $PSScriptRoot 'cramium_lint.log')
Write-Output "Verilator exit code: $lintExit"
exit $lintExit
