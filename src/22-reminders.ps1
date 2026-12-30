# ===========================================================================
#  REMINDERS: tray balloons (the tray icon only shows while one is up), and the
#  window that says no timer is running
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

# ---------------------------------------------------------------------------
#  NO TIMER RUNNING: a small window in the corner of the screen, five minutes
#  after the timer stopped and every five minutes after that, until a timer
#  runs or you clock out. The same for everyone: no switch. A window of its own,
#  because Windows holds notifications back in Do not disturb. It never takes
#  the keyboard, and screen sharing doesn't see it.
# ---------------------------------------------------------------------------
$Script:NudgeMinutes = 5
$Script:NudgeForm = $null
$Script:NudgeLeft = 0          # seconds it still stays, counted while someone is at the PC

# Which reminder fits now: "timer", "clockin" (a work day, and nobody clocked
# in yet), or "" for none.
function Get-NudgeKind {
    if ($Script:IsRunning -or $Script:LastError -or -not $Script:FirstPollDone -or $Script:ScreenLocked) { return "" }
    if ($Script:ActionBusy -or $Script:ClockBusy -or $Script:LockResume -or $Script:ResumeTry) { return "" }
    if ($Script:HubOpen -or $Script:PickerOpen -or $Script:Dragging -or $menu.Visible) { return "" }
    foreach ($o in [System.Windows.Forms.Application]::OpenForms) { if ($o.Modal) { return "" } }
    if ((Test-ClockOn) -and $Script:ClockUsed -and $Script:ClockState -eq "out") {
        if ($Script:ClockInAt -or $Script:ClockOutAt -or -not (Test-WorkTime (Get-Date))) { return "" }     # done for the day
        return "clockin"
    }
    if (Test-OnTheClock) { return "timer" }
    return ""
}

# Since when nothing is tracked: the timer stopped, you clocked in, or the
# work day began (nobody counts the evening before).
function Get-NudgeSince {
    $s = Get-OffSince
    if (-not ((Test-ClockOn) -and $Script:ClockState -eq "in")) {
        $ws = Parse-HHmm $Script:Cfg.WorkStart
        if ($ws) {
            $t = (Get-Date).Date.Add($ws)
            if ($t -gt (Get-Date)) { $t = $t.AddDays(-1) }
            if ($t -gt $s) { $s = $t }
        }
    }
    return $s
}

function Get-NudgeText([string]$kind) {
    $min = [int][Math]::Floor(((Get-Date) - (Get-NudgeSince)).TotalMinutes)
    $for = if ($min -ge 60) { Format-Short ($min * 60) } elseif ($min -eq 1) { "1 minute" } else { "$min minutes" }
    if ($kind -eq "clockin") { return "Your work day started $for ago." }
    if ($min -lt 1) { return "Your time isn't being recorded." }
    return "Nothing has been tracked for $for."
}

function Close-Nudge {
    $f = $Script:NudgeForm
    if (-not $f) { return }
    $Script:NudgeForm = $null
    try { $f.Close(); $f.Dispose() } catch { }
}

function Show-Nudge([string]$kind) {
    Close-Nudge
    $wd = 384; $ht = 148
    $f = New-Object System.Windows.Forms.Form
    $f.Text = "Everhour reminder"
    $f.FormBorderStyle = "None"; $f.StartPosition = "Manual"; $f.ShowInTaskbar = $false
    $f.BackColor = $UI.Bg
    $w = Px $wd; $h = Px $ht
    $wa = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position).WorkingArea
    $x = $wa.Right - $w - (Px 16); $y = $wa.Bottom - $h - (Px 16)
    $b = $form.Bounds
    if ($b.IntersectsWith((New-Object System.Drawing.Rectangle($x, $y, $w, $h)))) {
        # the widget is there: above it, or beside it if there's no room
        if ($b.Top - $h -ge $wa.Top) { $y = $b.Top - $h } else { $x = [Math]::Max($wa.Left, $b.Left - $w) }
    }
    $f.SetBounds($x, $y, $w, $h)
    $last = [string]$Script:Cfg.LastTaskName
    $resume = $kind -eq "timer" -and $Script:Cfg.LastTaskId
    $f.Controls.Add((New-Label $(if ($kind -eq "clockin") { "You haven't clocked in yet" } else { "No timer is running" }) 40 13 296 26 $FontTitle))
    $t = New-Label (Get-NudgeText $kind) 18 44 348 20 $FontUI $UI.Text
    $f.Controls.Add($t)
    $sub = if ($resume -and $last -and -not $Script:Cfg.PrivacyMode) { "Last task: $last" } elseif ($kind -eq "clockin") { "Clock in, then start your task." } else { "Start one, so your time counts." }
    $l = New-Label $sub 18 65 348 20 $FontUI $UI.Muted
    $l.AutoEllipsis = $true; $l.UseMnemonic = $false
    $f.Controls.Add($l)
    $c = New-Label ([string][char]0x2715) ($wd - 40) 10 28 28 (New-Object System.Drawing.Font("Segoe UI", 9.5)) $UI.Muted
    $c.TextAlign = "MiddleCenter"; $c.Cursor = "Hand"
    $c.Add_Click({ Close-Nudge })
    $f.Controls.Add($c)
    $btn = @()
    if ($kind -eq "clockin") {
        $o = New-FlatButton -Text "Clock in" -X 18 -Y 98 -W 140 -H 34 -Primary; $o.Add_Click({ Close-Nudge; Clock-In }); $btn += $o
    } else {
        $bx = 18
        if ($resume) { $o = New-FlatButton -Text "Resume last task" -X $bx -Y 98 -W 142 -H 34 -Primary; $o.Add_Click({ Close-Nudge; Resume-LastTask }); $btn += $o; $bx += 150 }
        $o = New-FlatButton -Text "Choose a task" -X $bx -Y 98 -W 112 -H 34 -Primary:(-not $resume); $o.Add_Click({ Close-Nudge; Show-TaskPicker }); $btn += $o; $bx += 120
        if ((Test-ClockOn) -and $Script:ClockState -eq "in") { $o = New-FlatButton -Text "Clock out" -X $bx -Y 98 -W 78 -H 34 -Ghost; $o.Add_Click({ Close-Nudge; Clock-Out }); $btn += $o }
    }
    foreach ($o in $btn) { $o.TabStop = $false; $f.Controls.Add($o) }
    $f.Tag = @{ Kind = $kind; Text = $t }
    $f.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e
        Fill-Round $g $UI.Danger (Px 19) (Px 18) (Px 11) (Px 11) ((Px 11) / 2)
        if (-not $Script:DwmRounded) { $p = New-Object System.Drawing.Pen($UI.Line); $g.DrawRectangle($p, 0, 0, $s.Width - 1, $s.Height - 1); $p.Dispose() }
    })
    # On top without taking the keyboard from what you're typing in. Not with
    # TopMost: set before the window exists, it brings the window to the front.
    $null = $f.Handle
    $ex = [EhWin]::GetWindowLong($f.Handle, -20) -bor 0x80 -bor 0x08000000
    [EhWin]::SetWindowLong($f.Handle, -20, $ex) | Out-Null
    Set-DwmLook $f; Set-CaptureHidden $f
    $Script:NudgeForm = $f
    $Script:NudgeLeft = 45
    [EhWin]::ShowWindow($f.Handle, 4) | Out-Null       # shown, not activated
    [EhWin]::SetTopmost($f.Handle, $true)
}

# Once a second: is a reminder due, or the one on screen no longer needed?
function Check-IdleNudge {
    try {
        $kind = Get-NudgeKind
        $f = $Script:NudgeForm
        if ($f -and $f.Tag.Kind -ne $kind) { Close-Nudge; $f = $null }
        if (-not $kind) { return }
        $now = Get-Date
        if ($f) {
            $txt = Get-NudgeText $kind
            if ($f.Tag.Text.Text -ne $txt) { $f.Tag.Text.Text = $txt }
            # stays while you're away from the PC or pointing at it
            if (-not $f.Bounds.Contains([System.Windows.Forms.Cursor]::Position) -and [EhWin]::IdleSeconds() -lt 10) { $Script:NudgeLeft-- }
            if ($Script:NudgeLeft -le 0) { Close-Nudge; $f = $null }
        }
        $from = Get-NudgeSince
        foreach ($d in @($Script:LastRunAt, $Script:NudgedAt)) { if ($d -gt $from) { $from = $d } }
        if (($now - $from).TotalMinutes -lt $Script:NudgeMinutes) { return }
        $Script:NudgedAt = $now
        if ($f) { $Script:NudgeLeft = 45; return }       # still there from last time
        Write-Log "Reminder: no timer running"
        Play-Sound "soft"
        if ($Script:HasWinApi) { Show-Nudge $kind }
        else { Show-Balloon "No timer running" (Get-NudgeText $kind) "picker" }
    } catch { Write-Log "Reminder: $($_.Exception.Message)"; $Script:NudgedAt = Get-Date }
}

