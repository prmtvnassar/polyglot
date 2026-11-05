<## Read-only UART smoke test. Run from PowerShell; no Python packages needed. ##>
[CmdletBinding()]
param(
    [string]$Port,
    [switch]$List,
    [ValidateRange(1, 1048576)][int]$Count = 1024,
    [ValidateRange(1, 300)][int]$TimeoutSeconds = 10,
    [string]$Bitstream,
    [string]$OutputPath
)
$ErrorActionPreference = 'Stop'
if ($List) {
    [System.IO.Ports.SerialPort]::GetPortNames() | Sort-Object
    return
}
if (-not $Port) { throw 'Specify -Port COM7 (use -List to find ports).' }
if (-not $OutputPath) { $OutputPath = Join-Path $PSScriptRoot '../test/output/uart-hardware.json' }
$bitstreamHash = $null
if ($Bitstream) { $bitstreamHash = (Get-FileHash -LiteralPath $Bitstream -Algorithm SHA256).Hash }
$serial = New-Object System.IO.Ports.SerialPort $Port,115200,None,8,One
$serial.Handshake = [System.IO.Ports.Handshake]::None
$serial.DtrEnable = $false
$serial.RtsEnable = $false
$serial.ReadTimeout = 250
$bytes = New-Object byte[] $Count
$received = 0
try {
    $serial.Open()
    # Opening a receiver in the middle of a frame may produce one partial byte.
    Start-Sleep -Milliseconds 100
    $serial.DiscardInBuffer()
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    while ($received -lt $Count -and [DateTime]::UtcNow -lt $deadline) {
        try { $received += $serial.Read($bytes, $received, $Count - $received) }
        catch [System.TimeoutException] { }
    }
} finally {
    $serial.Close()
    $serial.Dispose()
}
$bad = @()
for ($i = 0; $i -lt $received; $i++) {
    if ($bytes[$i] -ne 0x55) { $bad += $i }
}
$passed = ($received -eq $Count -and $bad.Count -eq 0)
$record = [ordered]@{
    utc = [DateTime]::UtcNow.ToString('o'); port = $Port; baud = 115200; format = '8N1'
    expected_hex = '55'; requested = $Count; received = $received
    bad_bytes = $bad.Count; first_bad_indices = @($bad | Select-Object -First 8)
    bitstream_sha256 = $bitstreamHash; passed = $passed
    limitation = 'Byte reception only; does not measure oscillator accuracy or ASIC timing.'
}
$parentDirectory = Split-Path -Parent ([IO.Path]::GetFullPath($OutputPath))
New-Item -ItemType Directory -Force -Path $parentDirectory | Out-Null
$record | ConvertTo-Json | Set-Content -LiteralPath $OutputPath -Encoding UTF8
if (-not $passed) { throw "UART FAIL: $received/$Count bytes; $($bad.Count) incorrect. See $OutputPath" }
Write-Output "UART PASS: $received bytes of 0x55 at 115200 8N1. Saved $OutputPath"
