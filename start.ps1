<#
  Start the only.moo backend as a detached background process.

    powershell -ExecutionPolicy Bypass -File .\start.ps1
    powershell -ExecutionPolicy Bypass -File .\start.ps1 -Mock   # test Sheets/email without live credentials

  Logs:  data\server.log  and  data\server.err.log
  PID:   data\server.pid
  Stop:  powershell -ExecutionPolicy Bypass -File .\stop.ps1
#>

param(
  [switch]$Mock,
  [int]$WaitSeconds = 20
)

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$server = Join-Path $root "server.ps1"
$dataDir = Join-Path $root "data"
$pidFile = Join-Path $dataDir "server.pid"
$logFile = Join-Path $dataDir "server.log"
$errFile = Join-Path $dataDir "server.err.log"

if (-not (Test-Path -LiteralPath $server)) {
  throw "server.ps1 was not found next to start.ps1."
}
if (-not (Test-Path -LiteralPath $dataDir)) {
  New-Item -ItemType Directory -Path $dataDir | Out-Null
}

# Stop a previously launched instance so the port is free.
$serverPattern = '(?i)-File\s+"?' + [regex]::Escape($server) + '"?(\s|$)'

function Get-OurServerProcesses {
  Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine -match $serverPattern }
}

if (Test-Path -LiteralPath $pidFile) {
  $oldText = (Get-Content -LiteralPath $pidFile -Raw).Trim()
  $oldPid = 0
  if ([int]::TryParse($oldText, [ref]$oldPid)) {
    $oldProcess = Get-CimInstance Win32_Process -Filter ("ProcessId = " + $oldPid) -ErrorAction SilentlyContinue
    if ($oldProcess -and $oldProcess.Name -ieq "powershell.exe" -and $oldProcess.CommandLine -and $oldProcess.CommandLine -match $serverPattern) {
      Stop-Process -Id $oldPid -Force -ErrorAction SilentlyContinue
    }
  }
  Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
}
foreach ($process in @(Get-OurServerProcesses)) {
  Stop-Process -Id $process.ProcessId -Force -ErrorAction SilentlyContinue
}
Start-Sleep -Milliseconds 500

# Optional mock mode for testing without live Google/SMTP credentials.
if ($Mock) {
  $env:ONLYMOO_MOCK_SHEETS = "1"
  $env:ONLYMOO_MOCK_EMAIL = "1"
  $env:ONLYMOO_ALLOW_MOCKS = "1"
}

$powershellExe = (Get-Command powershell.exe).Source
$argumentLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $server + '"'

$process = Start-Process -FilePath $powershellExe `
  -ArgumentList $argumentLine `
  -WorkingDirectory $root `
  -WindowStyle Hidden `
  -PassThru `
  -RedirectStandardOutput $logFile `
  -RedirectStandardError $errFile

Set-Content -LiteralPath $pidFile -Value $process.Id -Encoding ASCII

# Wait until the API answers.
$deadline = (Get-Date).AddSeconds($WaitSeconds)
$health = $null
while ((Get-Date) -lt $deadline) {
  Start-Sleep -Milliseconds 350
  try {
    $health = Invoke-RestMethod -Uri "http://localhost:8000/api/health" -TimeoutSec 2
    break
  } catch {
    if ($process.HasExited) { break }
  }
}

if ($null -eq $health) {
  Write-Host "The server did not become ready."
  if (Test-Path -LiteralPath $errFile) {
    Write-Host "--- data\server.err.log ---"
    Get-Content -LiteralPath $errFile -Tail 20
  }
  if (Test-Path -LiteralPath $logFile) {
    Write-Host "--- data\server.log ---"
    Get-Content -LiteralPath $logFile -Tail 20
  }
  exit 1
}

Write-Host "only.moo is running."
Write-Host ("  Public site:  http://localhost:8000/")
if ($health.lanBound) {
  $lanIps = @()
  try {
    $lanIps = @(Get-NetIPAddress -AddressFamily IPv4 -AddressState Preferred -ErrorAction Stop |
      Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
      Select-Object -ExpandProperty IPAddress -Unique)
  } catch { }
  if ($lanIps.Count -gt 0) {
    foreach ($lanIp in $lanIps) {
      Write-Host ("  On network:   http://" + $lanIp + ":8000/   (phones/other devices on this Wi-Fi use this, not localhost)")
    }
  } else {
    Write-Host "  On network:   enabled (no active LAN address found)"
  }
} else {
  Write-Host "  On network:   not enabled - run network-setup.ps1 as administrator once"
}
Write-Host ("  Admin login:  http://localhost:8000/admin   (this computer only)")
Write-Host ("  PID:          " + $process.Id)
Write-Host ("  Storage:      " + $(if ($health.storage) { "ready" } else { "missing" }))
Write-Host ("  Admin login:  " + $(if ($health.adminConfigured) { "configured" } else { "NOT configured (run admin-setup.ps1)" }))
Write-Host ("  Google Sheets:" + $(if ($health.sheetsConfigured) { " configured" } elseif ($health.mockSheets) { " mock mode" } else { " not configured (see .env.local)" }))
Write-Host ("  Email:        " + $(if ($health.emailConfigured) { "configured" } elseif ($health.mockEmail) { "mock mode" } else { "not configured (see .env.local)" }))
