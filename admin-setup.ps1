<#
  only.moo admin credential setup.

  Creates or rotates the single owner login. The password is never stored in
  plain text: only a PBKDF2-SHA256 hash and a random salt are written to
  config/admin.json, which is never served to visitors.

  Interactive (asks for email and password):
    powershell -ExecutionPolicy Bypass -File .\admin-setup.ps1 -WriteConfig

  Non-interactive with a generated strong password (prints it once):
    powershell -ExecutionPolicy Bypass -File .\admin-setup.ps1 -Email owner@example.com -Generate -WriteConfig
#>

param(
  [string]$Email,
  [string]$Password,
  [switch]$Generate,
  [switch]$WriteConfig
)

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$configDir = Join-Path $root "config"
$configFile = Join-Path $configDir "admin.json"
$iterations = 210000

function New-RandomPassword {
  $chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%*-_"
  $bytes = New-Object byte[] 24
  $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
  try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
  $builder = New-Object System.Text.StringBuilder
  foreach ($b in $bytes) { [void]$builder.Append($chars[$b % $chars.Length]) }
  return $builder.ToString()
}

function Test-InteractiveHost {
  if ([Console]::IsInputRedirected) { return $false }
  return ($Host.Name -eq "ConsoleHost")
}

if ([string]::IsNullOrWhiteSpace($Email)) {
  if (Test-InteractiveHost) {
    $Email = Read-Host "Owner admin email"
  } else {
    throw "Email is required. Pass -Email <address>."
  }
}
$Email = $Email.Trim()
if ($Email -notmatch '^[^\s@]+@[^\s@]+\.[^\s@]+$') {
  throw "Please provide a valid email address."
}

if ($Generate) {
  $Password = New-RandomPassword
} elseif ([string]::IsNullOrWhiteSpace($Password)) {
  if (Test-InteractiveHost) {
    $secure = Read-Host "New admin password" -AsSecureString
    $Password = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto(
      [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    )
  } else {
    throw "Password is required. Pass -Password or -Generate."
  }
}
if ($Password.Length -lt 10) {
  throw "Password must be at least 10 characters."
}

$saltBytes = New-Object byte[] 16
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
try { $rng.GetBytes($saltBytes) } finally { $rng.Dispose() }

$pbkdf2 = New-Object System.Security.Cryptography.Rfc2898DeriveBytes(
  $Password,
  $saltBytes,
  $iterations,
  [System.Security.Cryptography.HashAlgorithmName]::SHA256
)
try { $hashBytes = $pbkdf2.GetBytes(32) } finally { $pbkdf2.Dispose() }

$record = [ordered]@{
  email          = $Email
  algorithm      = "PBKDF2-SHA256"
  iterations     = $iterations
  passwordSalt   = [Convert]::ToBase64String($saltBytes)
  passwordHash   = [Convert]::ToBase64String($hashBytes)
  createdAt      = [DateTimeOffset]::UtcNow.ToString("o")
}

if ($WriteConfig) {
  if (-not (Test-Path -LiteralPath $configDir)) {
    New-Item -ItemType Directory -Path $configDir | Out-Null
  }
  $json = $record | ConvertTo-Json -Depth 4
  [System.IO.File]::WriteAllText($configFile, $json, (New-Object System.Text.UTF8Encoding($false)))
  Write-Host ("Wrote admin credentials to " + $configFile)
}

Write-Host ""
if ($Generate) {
  Write-Host ("GENERATED_PASSWORD=" + $Password)
}
Write-Host ("ADMIN_EMAIL=" + $record.email)
Write-Host ("ADMIN_PASSWORD_SALT=" + $record.passwordSalt)
Write-Host ("ADMIN_PASSWORD_HASH=" + $record.passwordHash)
Write-Host ""
Write-Host "Keep these values private. The public website never receives them."
