<#
  Stop the only.moo backend started by start.ps1.

    powershell -ExecutionPolicy Bypass -File .\stop.ps1
#>

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$pidFile = Join-Path $root "data\server.pid"
$server = Join-Path $root "server.ps1"
$serverPattern = '(?i)-File\s+"?' + [regex]::Escape($server) + '"?(\s|$)'
$stopped = 0

if (Test-Path -LiteralPath $pidFile) {
  $oldText = (Get-Content -LiteralPath $pidFile -Raw).Trim()
  $oldPid = 0
  if ([int]::TryParse($oldText, [ref]$oldPid)) {
    $oldProcess = Get-CimInstance Win32_Process -Filter ("ProcessId = " + $oldPid) -ErrorAction SilentlyContinue
    if ($oldProcess -and $oldProcess.Name -ieq "powershell.exe" -and $oldProcess.CommandLine -and $oldProcess.CommandLine -match $serverPattern) {
      Stop-Process -Id $oldPid -Force -ErrorAction SilentlyContinue
      $stopped++
    }
  }
  Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
}

$stale = Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue |
  Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine -match $serverPattern }
foreach ($process in $stale) {
  Stop-Process -Id $process.ProcessId -Force -ErrorAction SilentlyContinue
  $stopped++
}

Write-Host ("Stopped {0} server process(es)." -f $stopped)
