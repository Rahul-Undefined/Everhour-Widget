# ===========================================================================
#  CLOCK: polling schedule, auto-collapse, redraw when animations are off
# ===========================================================================
$uiTimer = New-Object System.Windows.Forms.Timer
$uiTimer.Interval = 1000
$uiTimer.Add_Tick({
    $now = Get-Date
    Set-Doing "the once-a-second check"

    if (($now - $Script:LastPollReq).TotalSeconds -ge (Get-PollInterval)) { Request-Poll }

    # today's entries: refresh after changes, every few minutes, and at midnight
    if ($Script:UserId -and -not $Script:ScreenLocked) {
        $todayStr = $now.ToString("yyyy-MM-dd")
        $maxAge = if (Test-ShowsList) { 60 } else { 180 }
        $weekDue = (Test-ShowsList) -and
                   ((($now - $Script:WeekAt).TotalSeconds -gt 300) -or $Script:WeekDate -ne $todayStr)
        if ($Script:RecordsDate -ne $todayStr -and $Script:RecordsLoaded) {
            $Script:RecordsLoaded = $false; $Script:TodayByTask = @{}; $Script:TodayRecordsTotal = 0
            $Script:RecordsAt = [DateTime]::MinValue
        }
        if ((($now - $Script:RecordsAt).TotalSeconds -gt $maxAge) -or $weekDue) { Request-Records -WithWeek:$weekDue }
    }

    if ($Script:IsExpanded -and [int]$Script:Cfg.AutoCollapseSeconds -gt 0 -and -not $Script:Dragging) {
        $overIt = $false
        try { $overIt = $form.Bounds.Contains([System.Windows.Forms.Cursor]::Position) } catch { }
        if ($overIt -or $menu.Visible) { $Script:LastInteract = $now }
        elseif (($now - $Script:LastInteract).TotalSeconds -ge [int]$Script:Cfg.AutoCollapseSeconds) {
            Set-Expanded $false
        }
    }

    # auto-hide: slide into the edge after a few seconds without the pointer
    if ($Script:Cfg.AutoHide -and $Script:HideTarget -eq 0 -and -not $Script:Dragging -and -not $Script:HubOpen -and -not $Script:PickerOpen -and -not $menu.Visible) {
        $overIt = $false
        try { $overIt = $form.Bounds.Contains([System.Windows.Forms.Cursor]::Position) } catch { }
        if ($overIt) { $Script:LastInteract = $now }
        elseif (($now - $Script:LastInteract).TotalSeconds -ge 4) { Start-AutoHide }
    }
    if (-not $Script:Cfg.AutoHide -and $Script:HideTarget -eq 1) { Show-FromHide }

    # Win+R "Everhour" (or the Start shortcut) while already running: come forward
    try { if ($Script:ShowSignal -and $Script:ShowSignal.WaitOne(0)) { Bring-Forward } } catch { }
    if ($Script:ForwardUntil -and $now -gt $Script:ForwardUntil) {
        $Script:ForwardUntil = $null
        if ($Script:HideTarget -eq 0) { $form.TopMost = [bool]$Script:Cfg.AlwaysOnTop }
    }

    Check-ScreenLock
    if ($Script:Cfg.BreakOnLock -and -not $Script:Cfg.BreakTaskId -and ($now - $Script:StartedAt).TotalSeconds -gt 15) { Find-BreakTask }
    Check-Focus
    if (($now - $Script:StartedAt).TotalSeconds -gt 20) { Ensure-Assets }
    Report-Start
    # look for a new version shortly after start, then every 6 hours
    if (($now - $Script:StartedAt).TotalSeconds -gt $Script:UpdFirstWait -and ($now - $Script:UpdCheckedAt).TotalHours -ge 6) { Check-Update }
    if (($Script:AutoInstallPending -or $Script:UpdHeld) -and (Test-CanRestart)) {
        if ($Script:UpdHeld) { On-UpdateDownloaded $Script:UpdHeld } else { $Script:AutoInstallPending = $false; Install-Update }
    }

    if ($notify.Visible -and $now -gt $Script:NotifyHideAt) { $notify.Visible = $false }
    if (-not $Script:Cfg.Animations) {
        Update-ModeAndPalette
        if (-not $Script:Dragging) { Render }
    }
    Set-Doing "after the once-a-second check"
})

# Win+D / Show desktop: the desktop comes in front of every normal window,
# which buried the widget. While the desktop is in front, lift the widget
# into the topmost band; drop it back as soon as any other window is used.
$Script:DeskUp = $false
$deskTimer = New-Object System.Windows.Forms.Timer
$deskTimer.Interval = 250
$deskTimer.Add_Tick({
    if (-not $Script:HasWinApi -or -not $Script:Ready) { return }
    try {
        $front = $Script:Cfg.StayOnDesktop -and [EhWin]::DesktopInFront()
        if ($front) {
            # every tick: other code may have reset TopMost meanwhile
            $Script:DeskUp = $true
            if ($form.WindowState -ne "Normal") { $form.WindowState = "Normal" }
            [EhWin]::SetTopmost($form.Handle, $true)
        } elseif (-not $front -and $Script:DeskUp) {
            $Script:DeskUp = $false
            if (-not $form.TopMost) { [EhWin]::SetTopmost($form.Handle, $false) }
        }
    } catch { }
})
# never stay minimised (Win+M / minimise-all)
$form.Add_Resize({ if ($form.WindowState -eq "Minimized") { $form.WindowState = "Normal" } })

# Animations off: redraw the moment the shown second changes, not on a
# 1-second clock that drifts against it (which made seconds skip or lag).
$Script:LastSecShown = -1
$secTimer = New-Object System.Windows.Forms.Timer
$secTimer.Interval = 100
$secTimer.Add_Tick({
    if ($Script:Cfg.Animations -or $Script:Dragging) { return }
    $s = if ($Script:IsRunning) { [long][Math]::Floor((Get-LiveElapsed)) } else { [long][Math]::Floor(((Get-Date) - (Get-OffSince)).TotalSeconds) }
    if ($s -ne $Script:LastSecShown) { $Script:LastSecShown = $s; Render }
})

$form.Add_Shown({
    if ($Script:HasWinApi) {
        try {
            $GWL_EXSTYLE      = -20
            $WS_EX_TOOLWINDOW = 0x00000080
            $WS_EX_NOACTIVATE = 0x08000000
            $WS_EX_LAYERED    = 0x00080000
            $ex = [EhWin]::GetWindowLong($form.Handle, $GWL_EXSTYLE) -bor $WS_EX_TOOLWINDOW -bor $WS_EX_NOACTIVATE
            if ($Script:Layered) { $ex = $ex -bor $WS_EX_LAYERED }
            [EhWin]::SetWindowLong($form.Handle, $GWL_EXSTYLE, $ex) | Out-Null
        } catch { $Script:Layered = $false }
    }
    $Script:Ready = $true
    Apply-Theme
    Place-Form
    Render
    if (-not $NoAutoInstall) {
        Register-AppsEntry
        if (-not (Test-Autostart) -and -not $Script:Cfg.OnboardingDone) { Install-Autostart | Out-Null }
        else { Repair-Autostart }
    }
    Register-Hotkey
    Start-LockWatch
    Restore-LockBreak
    Request-Poll -Force
    $uiTimer.Start()
    $secTimer.Start()
    $deskTimer.Start()
    if (-not $RenderPreview) { Clear-OldUpdateTemp }
    Update-AnimTimer
    if ($Script:HasWinApi -and -not $RenderPreview) { [EhPulse]::Start($ConhostExe, (Get-LaunchArgs $ScriptPath), $env:USERPROFILE, $LogPath, (Join-Path $ConfigDir "restarts.txt")) }
    # First run (or first run of a new version): the setup questions. They
    # open just after the widget appears, so every answer shows on it live.
    if (-not $Script:Cfg.OnboardingDone -or [string]::IsNullOrWhiteSpace((Get-ApiKey))) {
        $Script:SetupKick = New-Object System.Windows.Forms.Timer
        $Script:SetupKick.Interval = 400
        $Script:SetupKick.Add_Tick({
            $Script:SetupKick.Stop()
            $ok = Show-Hub "setup"
            if (-not $ok -and [string]::IsNullOrWhiteSpace((Get-ApiKey))) { $form.Close() }
        })
        $Script:SetupKick.Start()
    }
})

$form.Add_FormClosing({
    if ($Script:HasWinApi) { [EhPulse]::Stop() }
    Report-Start -Closing      # closed by hand soon after an update isn't a failed update
    $uiTimer.Stop(); $secTimer.Stop(); $deskTimer.Stop(); $animTimer.Stop(); $Script:JobTimer.Stop()
    try { if ($Script:Hot) { $Script:Hot.Dispose() } } catch { }
    $notify.Visible = $false; $notify.Dispose()
})

