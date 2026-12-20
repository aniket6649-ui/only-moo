<#
  only.moo backend
  - Serves the public website and the separate admin dashboard.
  - POST /api/contact validates, saves locally, syncs to Google Sheets and sends email.
  - Admin API: login, logout, session, list/search/filter/delete enquiries.
  - Credentials come from environment variables, .env.local or config/admin.json.
    No secrets are in the public website files.

  Run:
    powershell -ExecutionPolicy Bypass -File .\server.ps1
  Public site:
    http://localhost:8000/
    http://<this-PC-LAN-IP>:8000/   (phones/other devices on the same Wi-Fi;
                                     requires the one-time network-setup.ps1)
  Admin:
    http://localhost:8000/admin      (this computer only)
#>

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$dataDir = Join-Path $root "data"
$dataFile = Join-Path $dataDir "contacts.jsonl"
$mockSheetsFile = Join-Path $dataDir "mock-sheets.jsonl"
$mockEmailFile = Join-Path $dataDir "mock-email.jsonl"

$allowedServices = @{
  "web-design"          = "Website Design"
  "web-development"     = "Website Development"
  "social-media-design" = "Social Media Design"
  "branding-logo"       = "Branding and Logo Design"
  "digital-marketing"   = "Digital Marketing"
  "creative-design"     = "Creative Design"
  "other"               = "Something else"
}
$contentTypes = @{
  ".html"        = "text/html; charset=utf-8"
  ".css"         = "text/css; charset=utf-8"
  ".js"          = "text/javascript; charset=utf-8"
  ".json"        = "application/json; charset=utf-8"
  ".webmanifest" = "application/manifest+json; charset=utf-8"
  ".svg"         = "image/svg+xml"
  ".png"         = "image/png"
  ".jpg"         = "image/jpeg"
  ".jpeg"        = "image/jpeg"
  ".webp"        = "image/webp"
  ".ico"         = "image/x-icon"
}

$maxBodyBytes = 10000
$duplicateWindowSeconds = 60
$minFormSeconds = 1.5
$rateLimitWindowMinutes = 10
$rateLimitMax = 5
$sessionHours = 8

# Load local configuration when environment variables are not already set.
# 1. .env.local  (KEY=VALUE lines)
# 2. config/admin.json  (owner login hash; never served to visitors)
$envFile = Join-Path $root ".env.local"
if (Test-Path -LiteralPath $envFile) {
  foreach ($line in [System.IO.File]::ReadAllLines($envFile)) {
    $trimmed = $line.Trim()
    if ($trimmed.Length -eq 0 -or $trimmed.StartsWith("#")) { continue }
    $splitAt = $trimmed.IndexOf("=")
    if ($splitAt -lt 1) { continue }
    $key = $trimmed.Substring(0, $splitAt).Trim()
    $value = $trimmed.Substring($splitAt + 1).Trim()
    if ($value.Length -ge 2 -and $value.StartsWith('"') -and $value.EndsWith('"')) {
      $value = $value.Substring(1, $value.Length - 2)
    }
    if ([string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable($key))) {
      [Environment]::SetEnvironmentVariable($key, $value, "Process")
    }
  }
}
$adminConfigFile = Join-Path $root "config\admin.json"
if (Test-Path -LiteralPath $adminConfigFile) {
  try {
    $adminConfig = [System.IO.File]::ReadAllText($adminConfigFile) | ConvertFrom-Json
    if ($adminConfig) {
      if ([string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable("ADMIN_EMAIL")) -and $adminConfig.email) {
        [Environment]::SetEnvironmentVariable("ADMIN_EMAIL", [string]$adminConfig.email, "Process")
      }
      if ([string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable("ADMIN_PASSWORD_HASH")) -and $adminConfig.passwordHash) {
        [Environment]::SetEnvironmentVariable("ADMIN_PASSWORD_HASH", [string]$adminConfig.passwordHash, "Process")
      }
      if ([string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable("ADMIN_PASSWORD_SALT")) -and $adminConfig.passwordSalt) {
        [Environment]::SetEnvironmentVariable("ADMIN_PASSWORD_SALT", [string]$adminConfig.passwordSalt, "Process")
      }
      if ([string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable("ADMIN_PASSWORD_ITERATIONS")) -and $adminConfig.iterations) {
        [Environment]::SetEnvironmentVariable("ADMIN_PASSWORD_ITERATIONS", [string]$adminConfig.iterations, "Process")
      }
    }
  } catch {
    Write-Host ("Could not read config\admin.json: " + $_.Exception.Message)
  }
}

$googleSheetsUrl = [Environment]::GetEnvironmentVariable("GOOGLE_SHEETS_WEBAPP_URL")
$googleSheetsSecret = [Environment]::GetEnvironmentVariable("GOOGLE_SHEETS_SECRET")
$smtpHost = [Environment]::GetEnvironmentVariable("SMTP_HOST")
$smtpPort = [Environment]::GetEnvironmentVariable("SMTP_PORT")
$smtpUser = [Environment]::GetEnvironmentVariable("SMTP_USER")
$smtpPassword = [Environment]::GetEnvironmentVariable("SMTP_PASSWORD")
$smtpUseSsl = [Environment]::GetEnvironmentVariable("SMTP_USE_SSL")
$mailFrom = [Environment]::GetEnvironmentVariable("MAIL_FROM")
$adminEmailTo = [Environment]::GetEnvironmentVariable("ADMIN_EMAIL_TO")
$adminEmail = [Environment]::GetEnvironmentVariable("ADMIN_EMAIL")
$adminPasswordHash = [Environment]::GetEnvironmentVariable("ADMIN_PASSWORD_HASH")
$adminPasswordSalt = [Environment]::GetEnvironmentVariable("ADMIN_PASSWORD_SALT")
$adminIterations = 210000
$iterationsText = [Environment]::GetEnvironmentVariable("ADMIN_PASSWORD_ITERATIONS")
if ($iterationsText -match '^\d+$') { $adminIterations = [int]$iterationsText }
$mockSheets = [Environment]::GetEnvironmentVariable("ONLYMOO_MOCK_SHEETS") -eq "1"
$mockEmail = [Environment]::GetEnvironmentVariable("ONLYMOO_MOCK_EMAIL") -eq "1"
$allowMocks = [Environment]::GetEnvironmentVariable("ONLYMOO_ALLOW_MOCKS") -eq "1"
$rateLimitText = [Environment]::GetEnvironmentVariable("ONLYMOO_RATE_LIMIT_MAX")
if ($rateLimitText -match '^\d+$') { $rateLimitMax = [int]$rateLimitText }
$loginMaxAttempts = 8
$loginMaxText = [Environment]::GetEnvironmentVariable("ONLYMOO_LOGIN_MAX_ATTEMPTS")
if ($loginMaxText -match '^[1-9]\d*$') { $loginMaxAttempts = [int]$loginMaxText }
$loginWindowMinutes = 10

# Set ONLYMOO_LAN=0 to restrict the server to this computer again.
$lanAccessEnabled = $true
$lanSetting = [Environment]::GetEnvironmentVariable("ONLYMOO_LAN")
if ($lanSetting -match '^(0|off|false|no)$') { $lanAccessEnabled = $false }

# Owner notification address. Change it in .env.local if needed.
if ([string]::IsNullOrWhiteSpace($adminEmailTo)) { $adminEmailTo = "aniket6649@gmail.com" }

$script:Sessions = @{}
$script:RateLimits = @{}
$script:LoginFailures = @{}

if (-not (Test-Path -LiteralPath $dataDir)) {
  New-Item -ItemType Directory -Path $dataDir | Out-Null
}
foreach ($file in @($dataFile, $mockSheetsFile, $mockEmailFile)) {
  if (-not (Test-Path -LiteralPath $file)) {
    [System.IO.File]::WriteAllText($file, "", (New-Object System.Text.UTF8Encoding($false)))
  }
}

function Send-Json {
  param(
    [Parameter(Mandatory = $true)] $Context,
    [Parameter(Mandatory = $true)] [int] $Status,
    [Parameter(Mandatory = $true)] $Payload
  )

  $json = $Payload | ConvertTo-Json -Compress -Depth 5
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
  $response = $Context.Response
  $response.StatusCode = $Status
  $response.ContentType = "application/json; charset=utf-8"
  if (-not $response.Headers["Cache-Control"]) {
    $response.Headers.Add("Cache-Control", "no-store")
  }
  $response.ContentLength64 = $bytes.Length
  if ($Context.Request.HttpMethod -ne "HEAD") {
    $response.OutputStream.Write($bytes, 0, $bytes.Length)
  }
}

function Send-Text {
  param(
    [Parameter(Mandatory = $true)] $Context,
    [Parameter(Mandatory = $true)] [int] $Status,
    [Parameter(Mandatory = $true)] [string] $Text
  )

  $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
  $response = $Context.Response
  $response.StatusCode = $Status
  $response.ContentType = "text/plain; charset=utf-8"
  $response.ContentLength64 = $bytes.Length
  if ($Context.Request.HttpMethod -ne "HEAD") {
    $response.OutputStream.Write($bytes, 0, $bytes.Length)
  }
}

function Get-SafeFilePath {
  param([Parameter(Mandatory = $true)] [string] $UrlPath)

  try {
    $decoded = [Uri]::UnescapeDataString($UrlPath)
  } catch {
    return $null
  }
  if ($decoded.IndexOf([char]0) -ge 0 -or $decoded.IndexOf(':') -ge 0) { return $null }

  $relative = $decoded.TrimStart("/")
  if ([string]::IsNullOrWhiteSpace($relative)) { $relative = "index.html" }
  if ($relative -ieq "admin") { $relative = "admin.html" }
  $relative = $relative -replace "/", "\"
  try {
    $full = [System.IO.Path]::GetFullPath((Join-Path $root $relative))
  } catch {
    return $null
  }
  $rootWithSlash = [System.IO.Path]::GetFullPath($root).TrimEnd("\") + "\"

  if (-not $full.StartsWith($rootWithSlash, [System.StringComparison]::OrdinalIgnoreCase)) {
    return $null
  }

  # Never serve private folders, scripts, configuration or logs.
  $fileName = [System.IO.Path]::GetFileName($full)
  if ($fileName.StartsWith(".env", [System.StringComparison]::OrdinalIgnoreCase)) { return $null }
  foreach ($blockedDir in @("data", "config", "backup")) {
    $prefix = [System.IO.Path]::GetFullPath((Join-Path $root $blockedDir)).TrimEnd("\") + "\"
    if ($full.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { return $null }
  }
  $extension = [System.IO.Path]::GetExtension($full).ToLowerInvariant()
  # Allow the public PWA manifest, but keep private JSON (config/data) blocked.
  $isPublicManifest = ($fileName -ieq "manifest.webmanifest")
  if (-not $isPublicManifest -and @(".ps1", ".json", ".md", ".gs", ".log", ".pid", ".tmp", ".bak") -contains $extension) {
    return $null
  }
  return $full
}

function Read-JsonBody {
  param([Parameter(Mandatory = $true)] $Request)

  if ($Request.ContentLength64 -gt $maxBodyBytes) {
    return @{ Error = "Your submission is too long. Please shorten it and try again."; Status = 413 }
  }

  # Read with a hard byte cap so chunked requests cannot bypass the size limit.
  $buffer = New-Object byte[] 4096
  $memory = New-Object System.IO.MemoryStream
  try {
    while (($chunk = $Request.InputStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
      if (($memory.Length + $chunk) -gt $maxBodyBytes) {
        return @{ Error = "Your submission is too long. Please shorten it and try again."; Status = 413 }
      }
      $memory.Write($buffer, 0, $chunk)
    }
    $raw = [System.Text.Encoding]::UTF8.GetString($memory.ToArray()).TrimStart([char]0xFEFF)
  } finally {
    $memory.Dispose()
  }

  if ([string]::IsNullOrWhiteSpace($raw)) {
    return @{ Error = "No data was received."; Status = 400 }
  }
  try { $body = $raw | ConvertFrom-Json } catch {
    return @{ Error = "The data could not be read. Please try again."; Status = 400 }
  }
  return @{ Body = $body }
}

function Get-Enquiries {
  $items = @()
  if (-not (Test-Path -LiteralPath $dataFile)) { return $items }
  foreach ($line in [System.IO.File]::ReadLines($dataFile)) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    try { $items += ($line | ConvertFrom-Json) } catch { continue }
  }
  return $items
}

function Save-Enquiry {
  param([Parameter(Mandatory = $true)] $Record)
  $line = $Record | ConvertTo-Json -Compress -Depth 5
  $writer = [System.IO.File]::AppendText($dataFile)
  try { $writer.WriteLine($line) } finally { $writer.Dispose() }
}

function Remove-Enquiry {
  param([Parameter(Mandatory = $true)] [string] $Id)

  $items = @(Get-Enquiries | Where-Object { [string]$_.id -ne $Id })
  $tempFile = $dataFile + ".tmp"
  $writer = [System.IO.File]::CreateText($tempFile)
  try {
    foreach ($item in $items) {
      $writer.WriteLine(($item | ConvertTo-Json -Compress -Depth 5))
    }
  } finally { $writer.Dispose() }
  Move-Item -LiteralPath $tempFile -Destination $dataFile -Force
  return $items.Count
}

function Test-DuplicateEnquiry {
  param([Parameter(Mandatory = $true)] $Record)

  $cutoff = [DateTimeOffset]::UtcNow.AddSeconds(-$duplicateWindowSeconds)
  foreach ($old in Get-Enquiries) {
    try { $submitted = [DateTimeOffset]::Parse([string]$old.submittedAt) } catch { continue }
    if ($submitted -lt $cutoff) { continue }
    if (
      ([string]$old.email -ieq $Record.email) -and
      ([string]$old.name -ceq $Record.name) -and
      ([string]$old.service -ceq $Record.service) -and
      ([string]$old.details -ceq $Record.details)
    ) { return $true }
  }
  return $false
}

function Test-RateLimit {
  param([Parameter(Mandatory = $true)] [string] $Ip)

  $now = [DateTimeOffset]::UtcNow
  $cutoff = $now.AddMinutes(-$rateLimitWindowMinutes)
  $recent = @()
  if ($script:RateLimits.ContainsKey($Ip)) {
    $recent = @($script:RateLimits[$Ip] | Where-Object { $_ -gt $cutoff })
  }
  if ($recent.Count -ge $rateLimitMax) {
    $script:RateLimits[$Ip] = $recent
    return $false
  }
  $script:RateLimits[$Ip] = @($recent + @($now))
  return $true
}

function Test-LoginThrottle {
  param([Parameter(Mandatory = $true)] [string] $Ip)

  $cutoff = [DateTimeOffset]::UtcNow.AddMinutes(-$loginWindowMinutes)
  $recent = @()
  if ($script:LoginFailures.ContainsKey($Ip)) {
    $recent = @($script:LoginFailures[$Ip] | Where-Object { $_ -gt $cutoff })
  }
  $script:LoginFailures[$Ip] = $recent
  return ($recent.Count -lt $loginMaxAttempts)
}

function Add-LoginFailure {
  param([Parameter(Mandatory = $true)] [string] $Ip)

  $recent = @()
  if ($script:LoginFailures.ContainsKey($Ip)) { $recent = @($script:LoginFailures[$Ip]) }
  $script:LoginFailures[$Ip] = @($recent + @([DateTimeOffset]::UtcNow))
}

function Clear-LoginFailures {
  param([Parameter(Mandatory = $true)] [string] $Ip)

  if ($script:LoginFailures.ContainsKey($Ip)) { $script:LoginFailures.Remove($Ip) }
}

function Validate-ContactBody {
  param($Body)

  if ($null -eq $Body) {
    return @{ Error = "No form data was received."; Status = 400 }
  }
  $name = ([string]$Body.name).Trim()
  $email = ([string]$Body.email).Trim()
  $service = ([string]$Body.service).Trim()
  $details = ([string]$Body.details).Trim()

  if ($name.Length -lt 2 -or $name.Length -gt 80) {
    return @{ Error = "Please enter your full name (2-80 characters)."; Status = 400 }
  }
  if ($email.Length -gt 120 -or $email -notmatch '^[^\s@]+@[^\s@]+\.[^\s@]+$') {
    return @{ Error = "Please enter a valid email address."; Status = 400 }
  }
  if (-not $allowedServices.ContainsKey($service)) {
    return @{ Error = "Please choose a valid service."; Status = 400 }
  }
  if ($details.Length -lt 10 -or $details.Length -gt 1200) {
    return @{ Error = "Please write 10-1200 characters about your project."; Status = 400 }
  }

  return @{
    Record = [ordered]@{
      id          = [guid]::NewGuid().ToString()
      submittedAt = [DateTimeOffset]::UtcNow.ToString("o")
      name        = $name
      email       = $email
      service     = $service
      serviceName = $allowedServices[$service]
      details     = $details
    }
  }
}

function Send-ToGoogleSheets {
  param([Parameter(Mandatory = $true)] $Record)

  if ($mockSheets) {
    $line = $Record | ConvertTo-Json -Compress -Depth 5
    $writer = [System.IO.File]::AppendText($mockSheetsFile)
    try { $writer.WriteLine($line) } finally { $writer.Dispose() }
    return @{ ok = $true; status = "mock"; message = "mock row written" }
  }
  if ([string]::IsNullOrWhiteSpace($googleSheetsUrl) -or [string]::IsNullOrWhiteSpace($googleSheetsSecret)) {
    return @{ ok = $false; status = "not_configured"; message = "GOOGLE_SHEETS_WEBAPP_URL and GOOGLE_SHEETS_SECRET must both be set" }
  }

  try {
    $payload = @{
      name        = $Record.name
      email       = $Record.email
      service     = $Record.service
      serviceName = $Record.serviceName
      details     = $Record.details
      submittedAt = $Record.submittedAt
      secret      = $googleSheetsSecret
    } | ConvertTo-Json -Compress -Depth 4
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
    $request = [System.Net.HttpWebRequest]::Create($googleSheetsUrl)
    $request.Method = "POST"
    $request.ContentType = "application/json"
    $request.ContentLength = $bytes.Length
    $request.Timeout = 10000
    if (-not [string]::IsNullOrWhiteSpace($googleSheetsSecret)) {
      $request.Headers.Add("x-omoo-secret", $googleSheetsSecret)
    }
    $stream = $request.GetRequestStream()
    try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
    $response = $request.GetResponse()
    try {
      $status = [int]$response.StatusCode
      $reader = New-Object System.IO.StreamReader($response.GetResponseStream())
      try { $body = $reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally { $response.Dispose() }
    if ($status -lt 200 -or $status -ge 300) {
      return @{ ok = $false; status = "failed"; message = "Sheets returned HTTP $status." }
    }
    $parsed = $null
    try { $parsed = $body | ConvertFrom-Json } catch { $parsed = $null }
    if ($null -eq $parsed -or $parsed.ok -ne $true) {
      $detail = ""
      if ($parsed -and $parsed.message) { $detail = " " + ([string]$parsed.message).TrimEnd('.') }
      return @{ ok = $false; status = "failed"; message = "Sheets did not confirm the row.$detail" }
    }
    return @{ ok = $true; status = "ok"; message = "row added" }
  } catch [System.Net.WebException] {
    $code = 0
    try {
      if ($_.Exception.Response) {
        $code = [int]$_.Exception.Response.StatusCode
        $_.Exception.Response.Dispose()
      }
    } catch { $code = 0 }
    if ($code -gt 0) { return @{ ok = $false; status = "failed"; message = "Sheets returned HTTP $code." } }
    return @{ ok = $false; status = "failed"; message = "Sheets could not be reached." }
  } catch {
    return @{ ok = $false; status = "failed"; message = "Sheets request failed." }
  }
}

function Send-NotificationEmail {
  param([Parameter(Mandatory = $true)] $Record)

  $subject = "New only.moo enquiry from $($Record.name)"
  $bodyText = "Full Name: $($Record.name)`r`nEmail: $($Record.email)`r`nService: $($Record.serviceName)`r`nSubmission Date: $($Record.submittedAt)`r`n`r`nProject Details:`r`n$($Record.details)"

  if ($mockEmail) {
    $mock = [ordered]@{
      to      = $adminEmailTo
      from    = $mailFrom
      subject = $subject
      body    = $bodyText
    }
    $line = $mock | ConvertTo-Json -Compress -Depth 4
    $writer = [System.IO.File]::AppendText($mockEmailFile)
    try { $writer.WriteLine($line) } finally { $writer.Dispose() }
    return @{ ok = $true; status = "mock"; message = "mock email written" }
  }
  if (
    [string]::IsNullOrWhiteSpace($smtpHost) -or
    [string]::IsNullOrWhiteSpace($smtpUser) -or
    [string]::IsNullOrWhiteSpace($smtpPassword) -or
    [string]::IsNullOrWhiteSpace($mailFrom) -or
    [string]::IsNullOrWhiteSpace($adminEmailTo)
  ) {
    return @{ ok = $false; status = "not_configured"; message = "SMTP settings are incomplete" }
  }

  try {
    $port = 587
    if (-not [string]::IsNullOrWhiteSpace($smtpPort)) { $port = [int]$smtpPort }
    $mail = New-Object System.Net.Mail.MailMessage($mailFrom, $adminEmailTo, $subject, $bodyText)
    $mail.IsBodyHtml = $false
    $smtp = New-Object System.Net.Mail.SmtpClient($smtpHost, $port)
    $smtp.EnableSsl = ($smtpUseSsl -ne "false")
    $smtp.Timeout = 10000
    $smtp.Credentials = New-Object System.Net.NetworkCredential($smtpUser, $smtpPassword)
    try { $smtp.Send($mail) } finally { $smtp.Dispose() }
    return @{ ok = $true; status = "ok"; message = "email sent" }
  } catch {
    return @{ ok = $false; status = "failed"; message = "Email delivery failed." }
  }
}

function Get-IntegrationText {
  param(
    [Parameter(Mandatory = $true)] [string] $Name,
    [Parameter(Mandatory = $true)] $Result
  )
  switch ($Result.status) {
    "ok" { return "$Name updated" }
    "mock" { return "$Name mock test received" }
    "not_configured" { return "$Name is not configured" }
    default { return ("$Name failed. $($Result.message)").TrimEnd('.') }
  }
}

function Handle-ContactPost {
  param([Parameter(Mandatory = $true)] $Context)

  $contentType = [string]$Context.Request.ContentType
  if ($contentType -notmatch "application/json") {
    Send-Json -Context $Context -Status 415 -Payload @{ ok = $false; message = "Please send the form as JSON." }
    return
  }
  $read = Read-JsonBody -Request $Context.Request
  if ($read.ContainsKey("Error")) {
    Send-Json -Context $Context -Status ([int]$read.Status) -Payload @{ ok = $false; message = $read.Error }
    return
  }
  $body = $read.Body

  # Honeypot: bots fill this hidden field. Real visitors never see it.
  if (-not [string]::IsNullOrWhiteSpace([string]$body.website)) {
    Send-Json -Context $Context -Status 200 -Payload @{
      ok = $true
      message = "Thank you - your enquiry has been saved."
    }
    return
  }

  $elapsed = -1
  if (-not [int]::TryParse([string]$body.elapsedMs, [ref]$elapsed) -or $elapsed -lt ($minFormSeconds * 1000)) {
    Send-Json -Context $Context -Status 429 -Payload @{
      ok = $false
      message = "Please take a moment before submitting your enquiry."
    }
    return
  }

  $ip = $Context.Request.RemoteEndPoint.Address.ToString()
  if (-not (Test-RateLimit -Ip $ip)) {
    Send-Json -Context $Context -Status 429 -Payload @{
      ok = $false
      message = "Too many enquiries were submitted recently. Please try again later."
    }
    return
  }

  $validated = Validate-ContactBody -Body $body
  if ($validated.ContainsKey("Error")) {
    Send-Json -Context $Context -Status ([int]$validated.Status) -Payload @{ ok = $false; message = $validated.Error }
    return
  }
  $record = $validated.Record
  if (Test-DuplicateEnquiry -Record $record) {
    Send-Json -Context $Context -Status 409 -Payload @{
      ok = $false
      message = "This enquiry was already submitted. Please wait a moment before sending it again."
    }
    return
  }

  $sheetResult = Send-ToGoogleSheets -Record $record
  $emailResult = Send-NotificationEmail -Record $record

  $record["sheetsStatus"] = $sheetResult.status
  $record["emailStatus"] = $emailResult.status

  try {
    Save-Enquiry -Record $record
  } catch {
    Send-Json -Context $Context -Status 500 -Payload @{
      ok = $false
      message = "Sorry, we could not save your enquiry. Please try again."
    }
    return
  }

  $message = "Thank you - your enquiry has been saved."
  if ($sheetResult.status -ne "ok") { $message += " " + (Get-IntegrationText -Name "Google Sheets" -Result $sheetResult) + "." }
  if ($emailResult.status -ne "ok") { $message += " " + (Get-IntegrationText -Name "Email notification" -Result $emailResult) + "." }

  Send-Json -Context $Context -Status 200 -Payload @{
    ok        = $true
    id        = $record.id
    message   = $message
    sheets    = $sheetResult.status
    email     = $emailResult.status
  }
}

function Test-AdminConfigured {
  return (-not [string]::IsNullOrWhiteSpace($adminEmail)) -and
         (-not [string]::IsNullOrWhiteSpace($adminPasswordHash)) -and
         (-not [string]::IsNullOrWhiteSpace($adminPasswordSalt))
}

function Verify-AdminPassword {
  param([Parameter(Mandatory = $true)] [string] $Password)

  if (-not (Test-AdminConfigured)) { return $false }
  try {
    $saltBytes = [Convert]::FromBase64String($adminPasswordSalt)
    $stored = [Convert]::FromBase64String($adminPasswordHash)
    if ($saltBytes.Length -lt 8) { return $false }
    $pbkdf2 = New-Object System.Security.Cryptography.Rfc2898DeriveBytes($Password, $saltBytes, $adminIterations, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
    try { $computed = $pbkdf2.GetBytes(32) } finally { $pbkdf2.Dispose() }
    if ($computed.Length -ne $stored.Length) { return $false }
    $diff = 0
    for ($i = 0; $i -lt $computed.Length; $i++) {
      $diff = $diff -bor ($computed[$i] -bxor $stored[$i])
    }
    return ($diff -eq 0)
  } catch {
    return $false
  }
}

function New-AdminSession {
  $bytes = New-Object byte[] 32
  $random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
  try { $random.GetBytes($bytes) } finally { $random.Dispose() }
  $token = [Convert]::ToBase64String($bytes).Replace("+", "-").Replace("/", "_").TrimEnd("=")
  $script:Sessions[$token] = [DateTimeOffset]::UtcNow.AddHours($sessionHours)
  return $token
}

function Get-SessionToken {
  param([Parameter(Mandatory = $true)] $Context)
  $cookie = [string]$Context.Request.Headers["Cookie"]
  if ($cookie -match '(?:^|;\s*)omoo_admin=([^;]+)') { return $matches[1] }
  return ""
}

function Test-AdminSession {
  param([AllowEmptyString()] [string] $Token = "")

  if ([string]::IsNullOrEmpty($Token) -or $Token -notmatch '^[A-Za-z0-9_-]{20,}$') { return $false }
  if (-not $script:Sessions.ContainsKey($Token)) { return $false }
  $expiry = $script:Sessions[$Token]
  if ([DateTimeOffset]::UtcNow -gt $expiry) {
    $script:Sessions.Remove($Token)
    return $false
  }
  return $true
}

function Set-SessionCookie {
  param(
    [Parameter(Mandatory = $true)] $Context,
    [Parameter(Mandatory = $true)] [string] $Token,
    [int] $MaxAge = -1
  )
  $cookie = "omoo_admin=$Token; Path=/; HttpOnly; SameSite=Strict"
  if ($MaxAge -eq 0) { $cookie += "; Max-Age=0" }
  if ($Context.Request.IsSecureConnection) { $cookie += "; Secure" }
  $Context.Response.Headers.Add("Set-Cookie", $cookie)
}

function Require-Admin {
  param([Parameter(Mandatory = $true)] $Context)
  if (-not (Test-AdminSession -Token (Get-SessionToken -Context $Context))) {
    Send-Json -Context $Context -Status 401 -Payload @{ ok = $false; message = "Please log in to continue." }
    return $false
  }
  return $true
}

function Handle-AdminLogin {
  param([Parameter(Mandatory = $true)] $Context)

  if (-not (Test-AdminConfigured)) {
    Send-Json -Context $Context -Status 503 -Payload @{
      ok = $false
      message = "Admin login is not configured. Set the admin environment variables first."
    }
    return
  }
  $ip = $Context.Request.RemoteEndPoint.Address.ToString()
  if (-not (Test-LoginThrottle -Ip $ip)) {
    Send-Json -Context $Context -Status 429 -Payload @{
      ok = $false
      message = "Too many failed login attempts. Please wait a few minutes and try again."
    }
    return
  }
  $read = Read-JsonBody -Request $Context.Request
  if ($read.ContainsKey("Error")) {
    Send-Json -Context $Context -Status ([int]$read.Status) -Payload @{ ok = $false; message = $read.Error }
    return
  }
  $email = ([string]$read.Body.email).Trim()
  $password = [string]$read.Body.password
  if ($email -ine $adminEmail.Trim() -or -not (Verify-AdminPassword -Password $password)) {
    Add-LoginFailure -Ip $ip
    Send-Json -Context $Context -Status 401 -Payload @{ ok = $false; message = "Incorrect email or password." }
    return
  }
  Clear-LoginFailures -Ip $ip
  $token = New-AdminSession
  Set-SessionCookie -Context $Context -Token $token
  Send-Json -Context $Context -Status 200 -Payload @{ ok = $true; email = $adminEmail.Trim() }
}

function Handle-AdminLogout {
  param([Parameter(Mandatory = $true)] $Context)
  $token = Get-SessionToken -Context $Context
  if ($token) { $script:Sessions.Remove($token) }
  Set-SessionCookie -Context $Context -Token "logged-out" -MaxAge 0
  Send-Json -Context $Context -Status 200 -Payload @{ ok = $true }
}

function Handle-AdminSession {
  param([Parameter(Mandatory = $true)] $Context)
  if (-not (Require-Admin -Context $Context)) { return }
  Send-Json -Context $Context -Status 200 -Payload @{ ok = $true; email = $adminEmail.Trim() }
}

function Text-Matches {
  param([string] $Text, [string] $Query)
  if ([string]::IsNullOrWhiteSpace($Query)) { return $true }
  return ([string]$Text).IndexOf($Query, [System.StringComparison]::OrdinalIgnoreCase) -ge 0
}

function Handle-AdminList {
  param([Parameter(Mandatory = $true)] $Context)

  if (-not (Require-Admin -Context $Context)) { return }
  $all = @(Get-Enquiries)
  $q = [string]$Context.Request.QueryString["q"]
  $service = [string]$Context.Request.QueryString["service"]
  $fromText = [string]$Context.Request.QueryString["from"]
  $toText = [string]$Context.Request.QueryString["to"]

  $fromDate = $null
  $toDate = $null
  if ($fromText -match '^\d{4}-\d{2}-\d{2}$') {
    try { $fromDate = [DateTimeOffset]::Parse($fromText) } catch { $fromDate = $null }
  }
  if ($toText -match '^\d{4}-\d{2}-\d{2}$') {
    try { $toDate = [DateTimeOffset]::Parse($toText).AddDays(1).AddTicks(-1) } catch { $toDate = $null }
  }

  $items = @($all | Where-Object {
    $matchesSearch = (Text-Matches -Text $_.name -Query $q) -or
                     (Text-Matches -Text $_.email -Query $q) -or
                     (Text-Matches -Text $_.details -Query $q)
    $matchesService = [string]::IsNullOrWhiteSpace($service) -or ([string]$_.service -ceq $service)

    $matchesDate = $true
    try { $submitted = [DateTimeOffset]::Parse([string]$_.submittedAt) } catch { $submitted = $null }
    if ($fromDate -and $submitted -and $submitted -lt $fromDate) { $matchesDate = $false }
    if ($toDate -and $submitted -and $submitted -gt $toDate) { $matchesDate = $false }

    $matchesSearch -and $matchesService -and $matchesDate
  } | Sort-Object -Property submittedAt -Descending)

  Send-Json -Context $Context -Status 200 -Payload @{
    ok       = $true
    items    = $items
    total    = $items.Count
    allTotal = $all.Count
  }
}

function Handle-AdminDelete {
  param([Parameter(Mandatory = $true)] $Context)

  if (-not (Require-Admin -Context $Context)) { return }
  $id = [string]$Context.Request.QueryString["id"]
  if ([string]::IsNullOrWhiteSpace($id)) {
    Send-Json -Context $Context -Status 400 -Payload @{ ok = $false; message = "No enquiry ID was provided." }
    return
  }
  $before = @(Get-Enquiries).Count
  $after = Remove-Enquiry -Id $id
  if ($after -eq $before) {
    Send-Json -Context $Context -Status 404 -Payload @{ ok = $false; message = "Enquiry not found." }
    return
  }
  Send-Json -Context $Context -Status 200 -Payload @{ ok = $true; message = "Enquiry deleted." }
}

function Handle-MockSheets {
  param([Parameter(Mandatory = $true)] $Context)

  if (-not $allowMocks) {
    Send-Text -Context $Context -Status 404 -Text "Not found"
    return
  }
  $read = Read-JsonBody -Request $Context.Request
  if ($read.ContainsKey("Error")) {
    Send-Json -Context $Context -Status ([int]$read.Status) -Payload @{ ok = $false; message = $read.Error }
    return
  }
  $line = $read.Body | ConvertTo-Json -Compress -Depth 5
  $writer = [System.IO.File]::AppendText($mockSheetsFile)
  try { $writer.WriteLine($line) } finally { $writer.Dispose() }
  Send-Json -Context $Context -Status 200 -Payload @{ ok = $true; message = "Mock row written" }
}

function Handle-Health {
  param([Parameter(Mandatory = $true)] $Context)

  $emailConfigured = -not (
    [string]::IsNullOrWhiteSpace($smtpHost) -or
    [string]::IsNullOrWhiteSpace($smtpUser) -or
    [string]::IsNullOrWhiteSpace($smtpPassword) -or
    [string]::IsNullOrWhiteSpace($mailFrom)
  )
  Send-Json -Context $Context -Status 200 -Payload @{
    ok               = $true
    storage          = (Test-Path -LiteralPath $dataFile)
    adminConfigured  = (Test-AdminConfigured)
    sheetsConfigured = (-not [string]::IsNullOrWhiteSpace($googleSheetsUrl)) -and (-not [string]::IsNullOrWhiteSpace($googleSheetsSecret))
    emailConfigured  = $emailConfigured
    mockSheets       = $mockSheets
    mockEmail        = $mockEmail
    lanBound         = $lanBound
  }
}

function Handle-StaticGet {
  param([Parameter(Mandatory = $true)] $Context)

  $path = Get-SafeFilePath -UrlPath $Context.Request.Url.AbsolutePath
  if ($null -eq $path) {
    Send-Text -Context $Context -Status 403 -Text "Forbidden"
    return
  }
  # The owner dashboard files are private to this computer. Check the
  # resolved file name (not just the URL) so encoded dot segments,
  # backslashes, trailing dots/spaces or 8.3 short names cannot expose
  # admin.html / admin.css / admin.js to other devices on the network.
  if (-not (Test-LoopbackClient -Context $Context)) {
    $leaf = [System.IO.Path]::GetFileName($path).TrimEnd([char[]]@(" ", ".")).ToLowerInvariant()
    if ($leaf.StartsWith("admin", [System.StringComparison]::Ordinal)) {
      Send-Text -Context $Context -Status 404 -Text "Not found"
      return
    }
  }
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
    Send-Text -Context $Context -Status 404 -Text "Not found"
    return
  }
  $extension = [System.IO.Path]::GetExtension($path).ToLowerInvariant()
  if (-not $contentTypes.ContainsKey($extension)) {
    Send-Text -Context $Context -Status 404 -Text "Not found"
    return
  }

  $bytes = [System.IO.File]::ReadAllBytes($path)
  $response = $Context.Response
  $response.StatusCode = 200
  $response.ContentType = $contentTypes[$extension]
  $response.ContentLength64 = $bytes.Length
  # Admin files must never be cached; public assets revalidate every time so
  # an old cached stylesheet/script cannot make the page look broken.
  if (-not $response.Headers["Cache-Control"]) {
    if ([System.IO.Path]::GetFileName($path).ToLowerInvariant() -like "admin*") {
      $response.Headers.Add("Cache-Control", "no-store")
    } else {
      $response.Headers.Add("Cache-Control", "no-cache")
    }
  }
  if ($Context.Request.HttpMethod -ne "HEAD") {
    $response.OutputStream.Write($bytes, 0, $bytes.Length)
  }
}

# Hosts this server answers to. Keeps DNS-rebinding sites out and blocks
# unknown host names when the listener is open to the local network.
function Get-AllowedHostInfo {
  $hosts = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
  $lanAddresses = New-Object System.Collections.ArrayList
  foreach ($name in @("localhost", "127.0.0.1", "::1")) { [void]$hosts.Add($name) }
  if (-not [string]::IsNullOrWhiteSpace($env:COMPUTERNAME)) { [void]$hosts.Add($env:COMPUTERNAME) }
  try {
    foreach ($adapter in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
      if ($adapter.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
      if ($adapter.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
      foreach ($unicast in $adapter.GetIPProperties().UnicastAddresses) {
        $address = $unicast.Address
        if ($address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
          $text = $address.ToString()
          if ($text.StartsWith("169.254.") -or $address.Equals([System.Net.IPAddress]::Loopback)) { continue }
          [void]$hosts.Add($text)
          if (-not $lanAddresses.Contains($text)) { [void]$lanAddresses.Add($text) }
        } elseif ($address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
          if ($address.IsIPv6LinkLocal -or $address.IsIPv6Multicast) { continue }
          [void]$hosts.Add($address.ToString())
        }
      }
    }
  } catch { }
  return @{ Hosts = $hosts; LanAddresses = @($lanAddresses.ToArray()) }
}

function Get-RequestHostName {
  param([Parameter(Mandatory = $true)] $Context)
  $name = ([string]$Context.Request.Headers["Host"]).Trim()
  if ($name.StartsWith("[")) {
    $end = $name.IndexOf("]")
    if ($end -gt 0) { $name = $name.Substring(1, $end - 1) }
  } else {
    $colon = $name.IndexOf(":")
    if ($colon -ge 0) { $name = $name.Substring(0, $colon) }
  }
  return $name.Trim().TrimEnd([char]".")
}

function Test-LoopbackClient {
  param([Parameter(Mandatory = $true)] $Context)
  try {
    $address = $Context.Request.RemoteEndPoint.Address
    if ($address.IsIPv4MappedToIPv6) { $address = $address.MapToIPv4() }
    return [System.Net.IPAddress]::IsLoopback($address)
  } catch {
    return $false
  }
}

# Try to listen on the local network first. Windows needs the one-time
# network-setup.ps1 reservation for this; without it we safely fall back
# to localhost/127.0.0.1 so the site on this computer always works.
$listener = $null
$lanBound = $false
if ($lanAccessEnabled) {
  $lanListener = New-Object System.Net.HttpListener
  try {
    $lanListener.Prefixes.Add("http://+:8000/")
    $lanListener.Start()
    $listener = $lanListener
    $lanBound = $true
  } catch {
    try { $lanListener.Close() } catch { }
  }
}
if ($null -eq $listener) {
  $listener = New-Object System.Net.HttpListener
  $listener.Prefixes.Add("http://localhost:8000/")
  $listener.Prefixes.Add("http://127.0.0.1:8000/")
  $listener.Start()
}

$hostInfo = Get-AllowedHostInfo
$allowedHosts = $hostInfo.Hosts
$lanAddresses = $hostInfo.LanAddresses

Write-Host "only.moo server running at http://localhost:8000/"
Write-Host "Admin dashboard: http://localhost:8000/admin (this computer only)"
if ($lanBound) {
  if ($lanAddresses.Count -gt 0) {
    foreach ($lanIp in $lanAddresses) {
      Write-Host ("On this network: http://{0}:8000/" -f $lanIp)
    }
  } else {
    Write-Host "On this network: enabled (no active LAN address found)"
  }
} else {
  Write-Host "Network access: localhost only. Run network-setup.ps1 as administrator once to allow phones and other devices."
}
Write-Host "Enquiries: $dataFile"
Write-Host "Press Ctrl+C to stop."

try {
  while ($listener.IsListening) {
    $context = $listener.GetContext()
    try {
      $context.Response.Headers.Add("X-Content-Type-Options", "nosniff")
      $context.Response.Headers.Add("X-Frame-Options", "SAMEORIGIN")
      $context.Response.Headers.Add("Referrer-Policy", "strict-origin-when-cross-origin")
      $context.Response.Headers.Add("Content-Security-Policy", "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; font-src 'self'; connect-src 'self'; object-src 'none'; base-uri 'none'; form-action 'self'; frame-ancestors 'self'")

      $path = $context.Request.Url.AbsolutePath
      $decodedPath = $path
      try { $decodedPath = [Uri]::UnescapeDataString($path) } catch { }
      $method = $context.Request.HttpMethod
      $isAdminPath = (
        $decodedPath -ieq "/admin" -or
        $decodedPath -ieq "/admin/" -or
        $decodedPath -ieq "/admin.html" -or
        $decodedPath -ieq "/admin.css" -or
        $decodedPath -ieq "/admin.js" -or
        $decodedPath -ieq "/api/admin" -or
        $decodedPath.StartsWith("/api/admin/", [System.StringComparison]::OrdinalIgnoreCase)
      )

      $requestHost = Get-RequestHostName -Context $context
      $hostAllowed = $allowedHosts.Contains($requestHost)
      if (-not $hostAllowed -and $lanBound) {
        # Accept any literal IP address (the Wi-Fi address can change between
        # restarts), while still rejecting unknown domain names (DNS rebinding).
        $parsedHost = $null
        if ([System.Net.IPAddress]::TryParse($requestHost, [ref]$parsedHost)) { $hostAllowed = $true }
      }

      if (-not $hostAllowed) {
        Send-Text -Context $context -Status 400 -Text "Invalid host"
      } elseif ($isAdminPath -and -not (Test-LoopbackClient -Context $context)) {
        # The owner dashboard and its API stay private to this computer.
        Send-Text -Context $context -Status 404 -Text "Not found"
      } elseif ($path -eq "/api/contact" -and $method -eq "POST") {
        Handle-ContactPost -Context $context
      } elseif ($path -eq "/api/contact") {
        Send-Json -Context $context -Status 405 -Payload @{ ok = $false; message = "Method not allowed." }
      } elseif ($path -eq "/api/health" -and ($method -eq "GET" -or $method -eq "HEAD")) {
        Handle-Health -Context $context
      } elseif ($path -eq "/api/admin/login" -and $method -eq "POST") {
        Handle-AdminLogin -Context $context
      } elseif ($path -eq "/api/admin/logout" -and $method -eq "POST") {
        Handle-AdminLogout -Context $context
      } elseif ($path -eq "/api/admin/session" -and $method -eq "GET") {
        Handle-AdminSession -Context $context
      } elseif ($path -eq "/api/admin/enquiries" -and $method -eq "GET") {
        Handle-AdminList -Context $context
      } elseif ($path -eq "/api/admin/enquiries" -and $method -eq "DELETE") {
        Handle-AdminDelete -Context $context
      } elseif ($path -eq "/mock/sheets" -and $method -eq "POST") {
        Handle-MockSheets -Context $context
      } elseif ($method -eq "GET" -or $method -eq "HEAD") {
        Handle-StaticGet -Context $context
      } else {
        Send-Text -Context $context -Status 405 -Text "Method not allowed"
      }
    } catch {
      Write-Host ("Request error: " + $_.Exception.Message)
      try {
        if (-not $context.Response.OutputStream.CanWrite) { throw }
        Send-Json -Context $context -Status 500 -Payload @{
          ok = $false
          message = "The server had a problem. Please try again."
        }
      } catch {
        Write-Host ("Response error: " + $_.Exception.Message)
      }
    } finally {
      $context.Response.Close()
    }
  }
} finally {
  $listener.Stop()
  $listener.Close()
}
