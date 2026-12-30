# Sample images of the widget, its dialogs and the guide (design checks, README).
if ($RenderPreview) {
    if (-not (Test-Path $RenderPreview)) { New-Item -ItemType Directory -Path $RenderPreview -Force | Out-Null }
    # the standard look and settings, whatever this PC's own are
    foreach ($k in @($Script:Defaults.Keys)) { $Script:Cfg[$k] = $Script:Defaults[$k] }
    $Script:Layered = $true
    $Script:FirstPollDone = $true
    $Script:RecordsLoaded = $true; $Script:WeekLoaded = $true
    $Script:TodayByTask = @{
        "ev:1" = @{ Name = "Q4 dashboard redesign"; Sec = 3000 }
        "ev:2" = @{ Name = "Client sync call"; Sec = 2700 }
        "ev:3" = @{ Name = "Break Time"; Sec = 1500 }
        "ev:4" = @{ Name = "Email and planning"; Sec = 900 }
    }
    $Script:TodayRecordsTotal = 8100
    $Script:WeekRecordsTotal = 19 * 3600 + 1500
    $Script:Cfg.LastTaskId = "ev:1"; $Script:Cfg.LastTaskName = "Q4 dashboard redesign"
    $Script:Cfg.Favorites = @([pscustomobject]@{ Id = "ev:1"; Name = "Q4 dashboard redesign" }, [pscustomobject]@{ Id = "ev:2"; Name = "Client sync call" }, [pscustomobject]@{ Id = "ev:3"; Name = "Break Time" })
    $Script:Cfg.Animations = $true
    $Script:FixedAnimT = 2.3
    function Save-Preview([string]$name) {
        Update-ModeAndPalette -Snap
        $fr = Build-Frame $Script:Pal $Script:Mode
        $pad = Px 24
        $canvas = New-Object System.Drawing.Bitmap(($fr.Width + 2 * $pad), ($fr.Height + 2 * $pad))
        $cg = [System.Drawing.Graphics]::FromImage($canvas)
        $rect = New-Object System.Drawing.Rectangle(0, 0, $canvas.Width, $canvas.Height)
        $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, (ToColor "#6E9A3C"), (ToColor "#2E4A22"), 60)
        $cg.FillRectangle($lg, $rect); $lg.Dispose()
        $cg.DrawImage($fr, $pad, $pad, $fr.Width, $fr.Height)
        $cg.Dispose(); $fr.Dispose()
        $canvas.Save((Join-Path $RenderPreview "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
        $canvas.Dispose()
        # where everything clickable is, for the tour's highlights
        $areas = [ordered]@{}; foreach ($h in $Script:Hits) { $areas[$h.Name] = @([int]($h.Rect.X + $pad), [int]($h.Rect.Y + $pad), [int]$h.Rect.Width, [int]$h.Rect.Height) }
        [pscustomobject]$areas | ConvertTo-Json -Compress | Set-Content (Join-Path $RenderPreview "$name.json") -Encoding ASCII
    }
    function Set-Run([string]$id, [string]$name, [int]$dur, [int]$today) {
        $Script:IsRunning = $true; $Script:TaskId = $id; $Script:TaskName = $name
        $Script:BaseDuration = $dur; $Script:TimerToday = $today; $Script:LastPollAt = Get-Date
    }
    if ($PreviewSet -eq "bench") {
        $Script:Ready = $false
        function Bench([string]$n, [int]$k, [scriptblock]$sb) {
            for ($i = 0; $i -lt 5; $i++) { & $sb }
            $sw = [Diagnostics.Stopwatch]::StartNew()
            for ($i = 0; $i -lt $k; $i++) { & $sb }
            Write-Host ("{0,-34} {1,7:N2} ms" -f $n, ($sw.Elapsed.TotalMilliseconds / $k))
        }
        foreach ($shape in @("Square", "Large", "Wide")) {
            $Script:Cfg.Shape = $shape; Apply-Theme
            foreach ($mode in @("work", "break", "stopped")) {
                if ($mode -eq "stopped") { $Script:IsRunning = $false; $Script:TaskId = ""; $Script:TaskName = "" }
                elseif ($mode -eq "work") { Set-Run "ev:1" "Q4 dashboard redesign" 4935 6120 } else { Set-Run "ev:3" "Break Time" 900 1500 }
                Update-ModeAndPalette -Snap
                Bench "$shape $mode Build-Frame" 25 { (Build-Frame $Script:Pal $Script:Mode).Dispose() }
            }
        }
        $Script:Cfg.Shape = "Large"; Apply-Theme; Set-Run "ev:1" "Q4 dashboard redesign" 4935 6120; Update-ModeAndPalette -Snap
        $bm = Build-Frame $Script:Pal $Script:Mode; $bg = [System.Drawing.Graphics]::FromImage($bm); $bg.SmoothingMode = "AntiAlias"
        Bench "Update-ModeAndPalette" 50 { Update-ModeAndPalette }
        Bench "Draw-EdgeLights (Large)" 50 { Draw-EdgeLights $bg $Script:Pal "work" ([single](Px 300)) ([single](Px 380)) ([single](Px 24)) 2.3 }
        Bench "PushLayered (off screen)" 50 { [void][EhWin]::PushLayered($form.Handle, $bm, -9000, -9000) }
        Bench "Get-BreakdownRows" 50 { Get-BreakdownRows }
        Bench "Clone bitmap" 50 { $bm.Clone().Dispose() }
        exit
    }
    $Script:Ready = $false; Apply-Theme
    if ($PreviewSet -in @("all", "widget")) {
    foreach ($shape in @("Wide", "Square", "Large")) {
        $Script:Cfg.Shape = $shape; Apply-Theme
        $sfx = $shape.ToLower()
        Set-Run "ev:1" "Q4 dashboard redesign" 4935 6120
        Save-Preview "$sfx-running"
        $Script:IsExpanded = $true; Save-Preview "$sfx-running-expanded"; $Script:IsExpanded = $false
        Set-Run "ev:3" "Break Time" 900 1500
        Save-Preview "$sfx-break"
        $Script:TodayByTask["ev:3"].Sec = 4300; Set-Run "ev:3" "Break Time" 2100 4300
        Save-Preview "$sfx-overbreak"
        $Script:TodayByTask["ev:3"].Sec = 1500
        $Script:IsRunning = $false; $Script:TaskId = ""; $Script:StoppedSince = (Get-Date).AddMinutes(-23)
        Save-Preview "$sfx-stopped"
        $Script:Hover = "toggle"; Save-Preview "$sfx-stopped-hover"; $Script:Hover = ""
    }
    # auto-hide edge strip
    foreach ($mode in @("work", "stopped")) {
        $Script:IsRunning = ($mode -eq "work"); if ($Script:IsRunning) { Set-Run "ev:1" "Q4 dashboard redesign" 4935 6120 }
        Update-ModeAndPalette -Snap
        $pk = Build-Peek $Script:Pal $Script:Mode
        $canvas = New-Object System.Drawing.Bitmap(($pk.Width + 60), ($pk.Height + 40))
        $cg = [System.Drawing.Graphics]::FromImage($canvas); $cg.Clear((ToColor "#4E7A2C")); $cg.DrawImage($pk, 30, 20, $pk.Width, $pk.Height); $cg.Dispose()
        $canvas.Save((Join-Path $RenderPreview "peek-$mode.png"), [System.Drawing.Imaging.ImageFormat]::Png)
        $canvas.Dispose(); $pk.Dispose()
    }
    $Script:IsRunning = $false; $Script:TaskId = ""

    # focus session look
    $Script:Cfg.Shape = "Large"; Apply-Theme; Set-Run "ev:1" "Q4 dashboard redesign" 4935 6120
    $Script:FocusPhase = "focus"; $Script:FocusLen = 1500; $Script:FocusEnd = (Get-Date).AddMinutes(17)
    Save-Preview "large-focus"
    $Script:FocusPhase = ""
    $Script:WeekByTask = @{ "ev:1" = @{ Name = "Q4 dashboard redesign"; Sec = 31000 }; "ev:2" = @{ Name = "Client sync call"; Sec = 14000 }
                            "ev:3" = @{ Name = "Break Time"; Sec = 9000 }; "ev:4" = @{ Name = "Email and planning"; Sec = 6000 }
                            "ev:5" = @{ Name = "Internal meeting"; Sec = 5400 }; "ev:6" = @{ Name = "Code review"; Sec = 3600 }; "ev:7" = @{ Name = "Hiring"; Sec = 1800 } }
    $Script:OpenGroup = "week"; Save-Preview "large-week"
    $Script:ListScroll = 2; Save-Preview "large-week-scrolled"; $Script:ListScroll = 0
    $Script:OpenGroup = ""; Save-Preview "large-groups-closed"
    $Script:OpenGroup = "today"
    $Script:Cfg.PrivacyMode = $true; Save-Preview "large-privacy"
    $Script:Cfg.Shape = "Wide"; Apply-Theme; Save-Preview "wide-privacy"; $Script:Cfg.Shape = "Large"; Apply-Theme
    $Script:Cfg.PrivacyMode = $false
    $Script:UpdateAvail = @{ Version = "8.1"; Notes = "" }; Save-Preview "large-update-pill"
    $Script:Cfg.Shape = "Wide"; Apply-Theme; Save-Preview "wide-update-pill"; $Script:UpdateAvail = $null
    $Script:Cfg.Shape = "Large"; Apply-Theme
    $Script:FocusPhase = ""; $Script:IsRunning = $false; $Script:TaskId = ""
    # clock in / out
    $Script:ClockUsed = $true
    $Script:ClockState = "out"; $Script:ClockInAt = (Get-Date).Date.AddHours(9.5); $Script:ClockOutAt = (Get-Date).Date.AddHours(18.6)
    foreach ($shape in @("Large", "Square", "Wide")) { $Script:Cfg.Shape = $shape; Apply-Theme; Save-Preview "$($shape.ToLower())-clockedout" }
    $Script:Cfg.Shape = "Large"; Apply-Theme
    $Script:Hover = "toggle"; Save-Preview "large-clockedout-hover"; $Script:Hover = ""
    $Script:ClockState = "in"; $Script:ClockOutAt = $null; $Script:ClockInAt = (Get-Date).AddMinutes(-4); $Script:StoppedSince = (Get-Date).AddHours(-15)
    Save-Preview "large-clockedin-stopped"
    Set-Run "ev:1" "Q4 dashboard redesign" 4935 6120; Save-Preview "large-clockedin-running"
    Set-Run "ev:5" "Internal meeting" 1260 1260; Save-Preview "large-meeting"
    # the window that says no timer is running
    $Script:IsRunning = $false; $Script:TaskId = ""; $Script:LastRunAt = (Get-Date).AddMinutes(-10)
    $Script:ClockInAt = (Get-Date).AddHours(-3); $Script:StoppedSince = (Get-Date).AddMinutes(-10).AddSeconds(-5)
    Show-Nudge "timer"
    [System.Windows.Forms.Application]::DoEvents()
    $nf = $Script:NudgeForm; $pad = Px 24
    $nb = New-Object System.Drawing.Bitmap($nf.Width, $nf.Height)
    $nf.DrawToBitmap($nb, (New-Object System.Drawing.Rectangle(0, 0, $nf.Width, $nf.Height)))
    Close-Nudge
    $canvas = New-Object System.Drawing.Bitmap(($nb.Width + 2 * $pad), ($nb.Height + 2 * $pad))
    $cg = Start-Paint @{ Graphics = [System.Drawing.Graphics]::FromImage($canvas) }
    $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.Rectangle(-1, -1, ($canvas.Width + 2), ($canvas.Height + 2))), (ToColor "#6E9A3C"), (ToColor "#2E4A22"), 60)
    $cg.FillRectangle($lg, 0, 0, $canvas.Width, $canvas.Height); $lg.Dispose()
    $tb = New-Object System.Drawing.TextureBrush($nb); $tb.TranslateTransform($pad, $pad)
    $rp = New-RoundPath $pad $pad ($nb.Width - 1) ($nb.Height - 1) (Px 9)
    $cg.FillPath($tb, $rp); $rp.Dispose(); $tb.Dispose(); $cg.Dispose()
    $canvas.Save((Join-Path $RenderPreview "reminder.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $canvas.Dispose(); $nb.Dispose()
    $Script:IsRunning = $false; $Script:TaskId = ""; $Script:ClockState = ""; $Script:ClockUsed = $false
    # the quick-control pill (comment, eye) in every shape, mode and a few themes
    $keep = @{}; foreach ($k in $Script:Themes["Graphite"].Keys) { $keep[$k] = $Script:Cfg[$k] }
    foreach ($th in @("Graphite", "Light", "Ocean")) {
        foreach ($k in $Script:Themes[$th].Keys) { $Script:Cfg[$k] = $Script:Themes[$th][$k] }
        foreach ($shape in @("Large", "Square", "Wide")) {
            $Script:Cfg.Shape = $shape; Apply-Theme
            Set-Run "ev:1" "Q4 dashboard redesign" 4935 6120; $Script:TimerComment = "design review"
            Save-Preview "pill-$($th.ToLower())-$($shape.ToLower())-work"
            Set-Run "ev:3" "Break Time" 900 1500; $Script:TimerComment = ""
            Save-Preview "pill-$($th.ToLower())-$($shape.ToLower())-break"
            $Script:IsRunning = $false; $Script:TaskId = ""; $Script:StoppedSince = (Get-Date).AddMinutes(-23)
            Save-Preview "pill-$($th.ToLower())-$($shape.ToLower())-stopped"
        }
    }
    foreach ($k in $keep.Keys) { $Script:Cfg[$k] = $keep[$k] }
    $Script:Cfg.Shape = "Large"; Apply-Theme
    Set-Run "ev:1" "Q4 dashboard redesign" 4935 6120; $Script:TimerComment = "design review"
    foreach ($h in @("note", "eye")) { $Script:Hover = $h; Save-Preview "pill-hover-$h" }
    $Script:Hover = ""; $Script:TimerComment = ""; $Script:IsRunning = $false; $Script:TaskId = ""
    }
    if ($PreviewSet -in @("all", "pages", "team")) {
    # hub: walk through every setup page, then Settings and its sub-pages
    $Script:CapQueue = New-Object System.Collections.Queue
    foreach ($pg in $Script:SetupPages) { $Script:CapQueue.Enqueue("setup:$pg") }
    $ct = New-Object System.Windows.Forms.Timer
    $ct.Interval = 900
    $ct.Add_Tick({
        $H = $Script:Hub
        if (-not $H -or $H.Form.IsDisposed -or -not $H.Form.Visible) { return }
        if ($H.Slide) { Finish-Slide }
        $f = $H.Form
        $nm = "$($H.Mode)-$($H.PageName)$($Script:CapSuffix)"
        if ($Script:CapScrollNext) { $H.Current.AutoScrollPosition = New-Object System.Drawing.Point(0, 99999); $f.Refresh(); $nm += "-bottom" }
        $cb = New-Object System.Drawing.Bitmap($f.Width, $f.Height)
        $f.DrawToBitmap($cb, (New-Object System.Drawing.Rectangle(0, 0, $f.Width, $f.Height)))
        $cb.Save((Join-Path $RenderPreview "hub-$nm.png"), [System.Drawing.Imaging.ImageFormat]::Png)
        $cb.Dispose()
        if ($Script:CapScrollNext) { $Script:CapScrollNext = $false; $H.Current.AutoScrollPosition = New-Object System.Drawing.Point(0, 0) }
        if ($Script:CapQueue.Count -eq 0) { $this.Stop(); $f.Close(); return }
        $next = [string]$Script:CapQueue.Dequeue()
        $parts = $next.Split(":")
        if ($parts[0] -ne $H.Mode) { $f.Close(); return }
        if ($parts[1] -eq "_scroll") { $Script:CapScrollNext = $true; return }
        Hub-Go $parts[1] 1 -NoAnim
    })
    if ($PreviewSet -ne "pages") {
        # what a team package looks like: its three questions, and the builder
        $pagesWere = $Script:SetupPages; $queueWas = $Script:CapQueue
        $Script:Team = @{ Name = "Omnifi"; AskLook = $false }; $Script:TeamDraft = @{ Name = "Omnifi"; Look = "standard" }
        $Script:SetupPages = @("welcome", "connect", "finish")
        $Script:CapSuffix = "-team"
        $Script:CapQueue = New-Object System.Collections.Queue
        foreach ($pg in @("connect", "finish")) { $Script:CapQueue.Enqueue("setup:$pg") }
        $ct.Start(); Show-Hub "setup" | Out-Null
        $Script:CapQueue.Enqueue("team:_scroll")
        $ct.Start(); Show-Hub "team" "team" | Out-Null
        $ct.Stop()
        $Script:Team = $null; $Script:SetupPages = $pagesWere; $Script:CapQueue = $queueWas; $Script:CapSuffix = ""
        if ($PreviewSet -eq "team") { Write-Host "Preview images written to $RenderPreview"; exit }
    }
    [void]$Script:CapQueue.Dequeue()      # setup starts on its first page by itself
    $ct.Start()
    Show-Hub "setup" | Out-Null
    $Script:UpdOkAt = Get-Date
    foreach ($pg in @("tour", "appearance", "behaviour", "focusbreaks", "workday", "favourites", "advanced", "account")) { $Script:CapQueue.Enqueue("settings:$pg") }
    $ct.Start()
    Show-Hub "settings" | Out-Null
    foreach ($th in @("Ocean", "Light", "Sunset")) {
        foreach ($k in $Script:Themes[$th].Keys) { $Script:Cfg[$k] = $Script:Themes[$th][$k] }
        Apply-Theme
        $Script:CapSuffix = "-" + $th.ToLower()
        $Script:CapQueue.Enqueue("settings:appearance")
        $ct.Start()
        Show-Hub "settings" | Out-Null
    }
    $Script:CapSuffix = ""
    $ct.Stop()
    # add-missed-time picker
    $pt = New-Object System.Windows.Forms.Timer
    $pt.Interval = 4500
    $pt.Add_Tick({
        $this.Stop()
        $fm = $Script:PK.Form
        $cb = New-Object System.Drawing.Bitmap($fm.Width, $fm.Height)
        $fm.DrawToBitmap($cb, (New-Object System.Drawing.Rectangle(0, 0, $fm.Width, $fm.Height)))
        $cb.Save((Join-Path $RenderPreview "picker-addtime.png"), [System.Drawing.Imaging.ImageFormat]::Png)
        $cb.Dispose(); $fm.Close()
    })
    $pt.Start(); Show-TaskPicker -AddTime
    }
    Write-Host "Preview images written to $RenderPreview"
    exit
}


[System.Windows.Forms.Application]::Run($form)
