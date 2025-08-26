
# Configuration variables
$LibPath = "C:\Users\DominicAminbaAmoak\PowerShell\Scripts\my-scripts\calendar_notif\google.libs" # folder with the four Google .NET DLLs
$CredPath = "C:\Users\DominicAminbaAmoak\PowerShell\Scripts\my-scripts\calendar_notif\credentials_calendar_notif.json" # OAuth client credentials JSON
$TokenPath = "C:\Users\DominicAminbaAmoak\PowerShell\Scripts\my-scripts\calendar_notif\google.token" # where to cache your OAuth token
$ShowAllDay = $true # show all-day events
$MaxLines = 12 # keep the toast readable
$LogFile = "C:\Users\DominicAminbaAmoak\PowerShell\Scripts\my-scripts\calendar_notif\CalendarNotify.log"  # optional log

# load Google API Libraries to be able to acll Google services (these are .NET libraries)
Add-Type -Path (Join-Path $LibPath "Google.Apis.Core.dll")
Add-Type -Path (Join-Path $LibPath "Google.Apis.dll")
Add-Type -Path (Join-Path $LibPath "Google.Apis.Auth.dll")
Add-Type -Path (Join-Path $LibPath "Google.Apis.Calendar.v3.dll")

# Ensure BurntToast is available (install once if needed)
if (-not (Get-Module -ListAvailable -Name BurntToast)) {
    Write-Host "BurntToast not found. Install it with: Install-Module BurntToast -Scope CurrentUser" -ForegroundColor Yellow
}
Import-Module BurntToast -ErrorAction Stop

# Authenticate (first run opens a browser)
$scopes = @("https://www.googleapis.com/auth/calendar.readonly")

# Set up token cache folder
$null = New-Item -ItemType Directory -Force -Path $TokenPath

# Create a FileDataStore for token persistence using the FleDataStore type from Google.Apis
$FileDataStoreType = [Type]::GetType("Google.Apis.Util.Store.FileDataStore, Google.Apis")
$dataStore = [Activator]::CreateInstance($FileDataStoreType, $TokenPath, $true)

$clientSecrets = [Google.Apis.Auth.OAuth2.GoogleClientSecrets]::FromFile($CredPath)
$cred = [Google.Apis.Auth.OAuth2.GoogleWebAuthorizationBroker]::AuthorizeAsync(
    $clientSecrets.Secrets,
    $scopes,
    "user",
    [Threading.CancellationToken]::None,
    $dataStore
).Result

# Connect to Google API
$initializer = New-Object Google.Apis.Services.BaseClientService+Initializer
$initializer.HttpClientInitializer = $cred
$initializer.ApplicationName = "PowerShell Google Calendar Notifier"
$service = New-Object Google.Apis.Calendar.v3.CalendarService($initializer)

# Query events for the day
$todayStart = [DateTimeOffset](Get-Date).Date
$todayEnd   = $todayStart.AddDays(1)

$request = $service.Events.List("primary")
$request.TimeMin = $todayStart.ToString("o")
$request.TimeMax = $todayEnd.ToString("o")
$request.SingleEvents = $true
$request.OrderBy = "startTime"

$events = $request.Execute().Items

# Format the results
function Format-EventRow {
    param($e)

    $isAllDay = $false
    $start = $e.Start.DateTime
    $end = $e.End.DateTime

    if (-not $start) {
        # All-day event: Start.Date (yyyy-MM-dd), End.Date (next day)
        $isAllDay = $true
        $start = [DateTime]::Parse($e.Start.Date).ToShortDateString()
        if ($ShowAllDay) {
            return ("{0}  (All day)" -f $e.Summary)
        } else {
            return $null
        }
    } else {
        # Timed event: convert to local time
        $startLocal = [DateTimeOffset]::Parse($e.Start.DateTime).LocalDateTime
        $endLocal   = [DateTimeOffset]::Parse($e.End.DateTime).LocalDateTime

        $timeRange = "{0:HH:mm}-{1:HH:mm}" -f $startLocal, $endLocal
        return ("{0}  ({1})" -f $e.Summary, $timeRange)
    }
}

$lines = @()
foreach ($e in $events) {
    $row = Format-EventRow -e $e
    if ($row) { $lines += $row }
}

if (-not $lines -or $lines.Count -eq 0) {
    $lines = @("No events today 🎉")
}

# Trim to a reasonable number of lines for toast UI
$extra = 0
if ($lines.Count -gt $MaxLines) {
    $extra = $lines.Count - $MaxLines
    $lines = $lines[0..($MaxLines-1)] + @("…and $extra more")
}

# Send toast notification
$title = "Today's Calendar"
$subtitle = "{0:ddd, dd MMM}" -f (Get-Date)
$text = $lines -join "`n"

try {
    New-BurntToastNotification -Text $title, $subtitle, $text | Out-Null
} catch {
    Write-Warning "Toast failed (perhaps notifications are disabled). Outputting to console instead."
    Write-Host "`n$title`n$subtitle`n$text"
}

# Log file for trobleshooting (optional)
#try {
#    $logEntry = "[{0}] {1} | {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $subtitle, ($lines -join " ; ")
#    Add-Content -Path $LogFile -Value $logEntry
#} catch { }
