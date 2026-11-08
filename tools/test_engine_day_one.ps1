param(
    [string]$Distribution = 'Ubuntu'
)

# The SystemVerilog-interface core is simulated with WSL's Verilator.
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
& wsl -d $Distribution --cd $repoRoot -- bash tools/test_engine_day_one.sh
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
