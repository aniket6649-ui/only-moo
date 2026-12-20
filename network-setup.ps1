<#
  One-time network permissions for only.moo (run as Administrator).

    powershell -ExecutionPolicy Bypass -File .\network-setup.ps1

  What it does on this computer:
    1. Reserves http://+:8000/ for your Windows user, so server.ps1 can
       listen on the local network without running as Administrator.
    2. Adds a Windows Firewall rule for TCP 8000, limited to the local
       subnet and to Windows PowerShell, so phones and other devices on
       the same Wi-Fi can open the public website.
    3. Leaves the admin dashboard reachable from this computer only.

  After this one-time step, run start.ps1 normally (not as Administrator).
  To undo both changes:  .\network-setup.ps1 -Remove
#>

param(
  [switch]$Remove
)

$ErrorActionPreference = "Stop"

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Write-Host "This one-time setup needs Administrator permission."
  Write-Host "Open PowerShell as administrator (right-click > Run as administrator), then run:"
  Write-Host ('  powershell -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"')
  exit 1
}

$port = 8000
$url = "http://+:" + $port + "/"
$ruleName = "only.moo website (TCP " + $port + ")"
$currentUser = $env:USERDOMAIN + "\" + $env:USERNAME

if ($Remove) {
  Write-Host "Removing the only.moo network permissions..."
  & netsh http delete urlacl ("url=" + $url) 2>&1 | Out-Null
  & netsh advfirewall firewall delete rule ("name=" + $ruleName) 2>&1 | Out-Null
  Write-Host "Done. Restart only.moo with start.ps1; it will listen on localhost only."
  exit 0
}

Write-Host ("1/2 Reserving " + $url + " for " + $currentUser + " ...")
& netsh http delete urlacl ("url=" + $url) 2>&1 | Out-Null
$aclOutput = & netsh http add urlacl ("url=" + $url) ("user=" + $currentUser) 2>&1
if ($LASTEXITCODE -ne 0) {
  Write-Host ("Could not reserve the URL: " + ($aclOutput -join " "))
  exit 1
}
Write-Host "    URL reservation added."

Write-Host ("2/2 Adding Windows Firewall rule '" + $ruleName + "' (local subnet only) ...")
$powershellExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
& netsh advfirewall firewall delete rule ("name=" + $ruleName) 2>&1 | Out-Null
$firewallOutput = & netsh advfirewall firewall add rule ("name=" + $ruleName) ("description=Allow the only.moo website (server.ps1) to be opened from phones and other devices on the same local network.") dir=in action=allow enable=yes protocol=TCP ("localport=" + $port) ("program=" + $powershellExe) profile=any remoteip=localsubnet 2>&1
if ($LASTEXITCODE -ne 0) {
  Write-Host ("Could not add the firewall rule: " + ($firewallOutput -join " "))
  Write-Host "The URL reservation was added. You can allow TCP port 8000 for Windows PowerShell in Windows Firewall manually."
  exit 1
}
Write-Host "    Firewall rule added."

Write-Host ""
Write-Host "Network setup complete."
Write-Host "Now start the site normally (not as Administrator):"
Write-Host "  powershell -ExecutionPolicy Bypass -File .\start.ps1"
Write-Host "start.ps1 will print the address to open on your phone (for example http://10.114.98.170:8000/)."
Write-Host "On the phone, use that address - not localhost, because localhost means the phone itself."
