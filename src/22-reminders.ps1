# ===========================================================================
#  REMINDERS (tray balloon; the tray icon only shows while a balloon is up)
# ===========================================================================
$notify = New-Object System.Windows.Forms.NotifyIcon
try {
    $ib = New-Object System.Drawing.Bitmap(32, 32)
    $ig = [System.Drawing.Graphics]::FromImage($ib)
    $ig.SmoothingMode = "AntiAlias"
    Fill-Round $ig (ToColor "#22C55E") 2 2 28 28 14
    $ig.Dispose()
    $notify.Icon = [System.Drawing.Icon]::FromHandle($ib.GetHicon())
} catch { $notify.Icon = [System.Drawing.SystemIcons]::Information }
$notify.Text = "Everhour Widget"
$notify.Visible = $false
$Script:BalloonAction = ""
$Script:NotifyHideAt = [DateTime]::MaxValue

function Show-Balloon([string]$title, [string]$text, [string]$action) {
    $Script:BalloonAction = $action
    $notify.Visible = $true
    $notify.ShowBalloonTip(8000, $title, $text, [System.Windows.Forms.ToolTipIcon]::Info)
    $Script:NotifyHideAt = (Get-Date).AddSeconds(20)
}
$notify.Add_BalloonTipClicked({
    $notify.Visible = $false
    switch ($Script:BalloonAction) {
        "picker" { Show-TaskPicker }
        "key"    { Change-ApiKey | Out-Null }
        "update" { Install-Update }
        "focus"  { Start-Focus 0 }
    }
})
$notify.Add_BalloonTipClosed({ $notify.Visible = $false })

function Test-WorkTime($now) {
    $days = @(([string]$Script:Cfg.WorkDays) -split "," | ForEach-Object { $_.Trim() })
    if ($days -notcontains $now.DayOfWeek.ToString().Substring(0, 3)) { return $false }
    $ws = Parse-HHmm $Script:Cfg.WorkStart; $we = Parse-HHmm $Script:Cfg.WorkEnd
    if (-not $ws -or -not $we) { return $false }
    $t = $now.TimeOfDay
    if ($ws -le $we) { return ($t -ge $ws -and $t -le $we) }
    return ($t -ge $ws -or $t -le $we)    # overnight shift
}

function Check-IdleNudge {
    if (-not $Script:Cfg.IdleNudge -or $Script:IsRunning -or $Script:LastError) { return }
    if ($Script:Mode -eq "clockedout") { return }      # off for the day: no reminders
    try {
        $now = Get-Date
        if (-not (Test-WorkTime $now)) { return }
        $idleMin = ($now - $Script:LastRunAt).TotalMinutes
        if ($idleMin -lt [int]$Script:Cfg.IdleNudgeMinutes) { return }
        if (($now - $Script:NudgedAt).TotalMinutes -lt [int]$Script:Cfg.IdleNudgeMinutes) { return }
        $Script:NudgedAt = $now
        Play-Sound "soft"
        Show-Balloon "No timer running" "You haven't tracked time for $([int]$idleMin) minutes. Click here to start one." "picker"
    } catch { }
}

