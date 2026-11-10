param(
    [string]$Distribution = 'Ubuntu',
    [switch]$Wrapper
)

# The SystemVerilog-interface core is simulated with WSL's Verilator.
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
if ($Wrapper) {
    & wsl -d $Distribution --cd $repoRoot -- env PIO_TEST_WRAPPER=1 bash tools/test_engine_day_one.sh
} else {
    & wsl -d $Distribution --cd $repoRoot -- bash tools/test_engine_day_one.sh
}
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
