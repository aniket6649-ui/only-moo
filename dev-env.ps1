# Optional mock-testing environment (development only).
# Load it in a shell to test the Google Sheets and email code paths without
# real credentials:
#   . .\dev-env.ps1
# It writes to data\mock-sheets.jsonl and data\mock-email.jsonl.
# It contains NO real credentials.

$env:ONLYMOO_MOCK_SHEETS = "1"
$env:ONLYMOO_MOCK_EMAIL = "1"
$env:ONLYMOO_ALLOW_MOCKS = "1"
$env:ADMIN_EMAIL_TO = "aniket6649@gmail.com"
