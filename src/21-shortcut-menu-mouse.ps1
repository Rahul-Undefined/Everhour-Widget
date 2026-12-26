# ===========================================================================
#  HOTKEY
# ===========================================================================
$Script:Hot = $null
$Script:HotkeyStatus = ""
function Parse-Hotkey([string]$str) {
    if ([string]::IsNullOrWhiteSpace($str)) { return $null }
    $mod = 0; $vk = 0
    foreach ($p in $str.Split("+")) {
        switch ($p.Trim()) {
            "Ctrl"  { $mod = $mod -bor 2 }
            "Alt"   { $mod = $mod -bor 1 }
            "Shift" { $mod = $mod -bor 4 }
            "Win"   { $mod = $mod -bor 8 }
            default {
                try { $vk = [int]([System.Windows.Forms.Keys]$p.Trim()) } catch { return $null }
            }
        }
    }
    if ($mod -eq 0 -or $vk -eq 0) { return $null }
    return @{ Mod = $mod; Vk = $vk }
}
function Register-Hotkey {
    if (-not $Script:HasWinApi) { return }
    try {
        if (-not $Script:Hot) {
            $Script:Hot = New-Object EhHotkey
            $Script:Hot.add_Pressed({
                if ($Script:IsRunning) { Set-Toast "Stopping..." 3 } else { Set-Toast "Starting..." 3 }
                Toggle-Timer
            })
        }
        $Script:Hot.Unregister()
        $Script:HotkeyStatus = ""
        if (-not $Script:Cfg.HotkeyEnabled) { return }
        $hk = Parse-Hotkey $Script:Cfg.Hotkey
        if (-not $hk) { $Script:HotkeyStatus = "Shortcut not valid"; return }
        if (-not $Script:Hot.Register([uint32]$hk.Mod, [uint32]$hk.Vk)) {
            $Script:HotkeyStatus = "$($Script:Cfg.Hotkey) is already used by another app - pick another."
            Write-Log "Hotkey $($Script:Cfg.Hotkey) could not be registered"
        }
    } catch { Write-Log "Hotkey setup failed: $($_.Exception.Message)" }
}

# ===========================================================================
#  CONTEXT MENU
# ===========================================================================
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$menu.ShowImageMargin = $false
$menu.Font = $FontUI
if ($Script:HasWinApi) { try { $menu.Renderer = New-Object EhMenuRenderer } catch { } }
$menu.BackColor = $UI.Card
$menu.ForeColor = $UI.Text
$miStart    = $menu.Items.Add("Start a timer...")
$miResume   = $menu.Items.Add("Resume last task")
$miStop     = $menu.Items.Add("Stop timer")
$miClock    = $menu.Items.Add("Clock in")
$miFavs     = New-Object System.Windows.Forms.ToolStripMenuItem("Favourites")
$miFocus    = New-Object System.Windows.Forms.ToolStripMenuItem("Focus")
[void]$menu.Items.Add($miFavs); [void]$menu.Items.Add($miFocus)
$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null
$miNote     = $menu.Items.Add("Comment...")
$miAddTime  = $menu.Items.Add("Add missed time...")
$miPrivacy  = $menu.Items.Add("Hide names and times")
$miPrivacy.Add_Click({ Toggle-Cfg "PrivacyMode" })
$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null
$miRefresh  = $menu.Items.Add("Refresh now")
$miOpen     = $menu.Items.Add("Open Everhour")
$miShape    = $menu.Items.Add("Shape")
function Get-NextShape { switch ([string]$Script:Cfg.Shape) { "Large" { return "Square" } "Square" { return "Wide" } default { return "Large" } } }
$miSettings = $menu.Items.Add("Settings...")
$miGuide    = $menu.Items.Add("Setup guide...")
$miHowTo    = $menu.Items.Add("How to use...")
$miHowTo.Add_Click({ Show-Hub "settings" "tour" | Out-Null })
$miUpdate   = $menu.Items.Add("Install update")
$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null
$miExit     = $menu.Items.Add("Exit")
foreach ($mi in $menu.Items) { $mi.Padding = New-Object System.Windows.Forms.Padding(4, 3, 4, 3) }
foreach ($sub in @($miFavs, $miFocus)) {
    $sub.DropDown.BackColor = $UI.Card; $sub.DropDown.ForeColor = $UI.Text
    if ($menu.Renderer) { $sub.DropDown.Renderer = $menu.Renderer }
    $sub.DropDown.ShowImageMargin = $false
}

function New-SubItem($parent, [string]$text, [scriptblock]$onClick, $tag = $null, [bool]$enabled = $true) {
    $it = New-Object System.Windows.Forms.ToolStripMenuItem($text)
    $it.Tag = $tag; $it.Enabled = $enabled
    $it.Padding = New-Object System.Windows.Forms.Padding(4, 3, 4, 3)
    if ($onClick) { $it.Add_Click($onClick) }
    [void]$parent.DropDownItems.Add($it)
}

$menu.Add_Opening({
    $miStop.Enabled = $Script:IsRunning
    $miClock.Visible = Test-ClockOn
    $miClock.Text = if ($Script:ClockState -eq "in") { "Clock out" } else { "Clock in" }
    $last = [string]$Script:Cfg.LastTaskName
    $miResume.Visible = (-not $Script:IsRunning) -and [bool]$Script:Cfg.LastTaskId
    if ($last.Length -gt 34) { $last = $last.Substring(0, 33) + "..." }
    $miResume.Text = "Resume  $last"
    $miStart.Text = if ($Script:IsRunning) { "Switch task..." } else { "Start a timer..." }
    $miShape.Text = "Shape: switch to " + (Get-NextShape).ToLower()
    $miNote.Enabled = $Script:IsRunning
    $miPrivacy.Text = if ($Script:Cfg.PrivacyMode) { "Show names and times" } else { "Hide names and times" }
    $miUpdate.Visible = [bool]$Script:UpdateAvail
    if ($Script:UpdateAvail) { $miUpdate.Text = "Install update (v$($Script:UpdateAvail.Version))" }

    $miFavs.DropDownItems.Clear()
    $favs = @(Get-Favs)
    for ($i = 0; $i -lt $favs.Count; $i++) {
        $nm = [string]$favs[$i].Name; if ($nm.Length -gt 40) { $nm = $nm.Substring(0, 39) + "..." }
        if ($Script:IsRunning -and $Script:TaskId -eq $favs[$i].Id) { $nm = "$nm   (running)" }
        New-SubItem $miFavs $nm { Start-Fav ([int]$this.Tag) } $i
    }
    if ($favs.Count -eq 0) { New-SubItem $miFavs "Pin tasks with the star in the task picker" $null $null $false }
    if ($Script:IsRunning -and $Script:TaskId -ne "none") {
        $pinned = Test-Fav $Script:TaskId
        New-SubItem $miFavs $(if ($pinned) { "Unpin the running task" } else { "Pin the running task" }) { Toggle-Fav $Script:TaskId $Script:TaskName }
    }

    $miFocus.DropDownItems.Clear()
    if ($Script:FocusPhase) {
        New-SubItem $miFocus (Get-FocusLabel) $null $null $false
        New-SubItem $miFocus "End focus session" { Stop-Focus }
    } else {
        $fm = [int]$Script:Cfg.FocusMinutes
        foreach ($m in @($fm, 50) | Select-Object -Unique) { New-SubItem $miFocus "Focus for $m min" { Start-Focus ([int]$this.Tag) } $m }
        New-SubItem $miFocus "Focus settings..." { Show-Hub "settings" "focus" | Out-Null }
    }
})
$miStart.Add_Click({ Show-TaskPicker })
$miResume.Add_Click({ Resume-LastTask })
$miStop.Add_Click({ Stop-Timer })
$miClock.Add_Click({ Toggle-Clock })
$miNote.Add_Click({ Show-NoteDialog })
$miAddTime.Add_Click({ Show-TaskPicker -AddTime })
$miRefresh.Add_Click({ $Script:RecordsAt = [DateTime]::MinValue; $Script:WeekAt = [DateTime]::MinValue; Request-Poll -Force })
$miOpen.Add_Click({ Start-Process "https://app.everhour.com/" })
$miShape.Add_Click({
    $Script:IsExpanded = $false
    Set-Cfg "Shape" (Get-NextShape)
})
$miSettings.Add_Click({ Show-Settings })
$miGuide.Add_Click({ Show-Hub "setup" | Out-Null })
$miUpdate.Add_Click({ Install-Update })
$miExit.Add_Click({ $form.Close() })
$form.ContextMenuStrip = $menu

# ===========================================================================
#  MOUSE: drag vs click, hover, hit areas
# ===========================================================================
$Script:Dragging  = $false
$Script:DragStart = New-Object System.Drawing.Point(0, 0)
$Script:FormStart = New-Object System.Drawing.Point(0, 0)
$Script:DidMove   = $false

function Get-HitAt($pt) {
    foreach ($h in $Script:Hits) { if ($h.Rect.Contains([single]$pt.X, [single]$pt.Y)) { return $h.Name } }
    return ""
}

$form.Add_MouseDown({
    param($s, $e)
    $Script:LastInteract = Get-Date
    if ($Script:HideTarget -eq 1) { Show-FromHide; return }
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $Script:Dragging  = $true
        $Script:DidMove   = $false
        $Script:DragStart = [System.Windows.Forms.Cursor]::Position
        $Script:FormStart = $form.Location
    }
})
$form.Add_MouseMove({
    param($s, $e)
    $Script:LastInteract = Get-Date
    if ($Script:HideTarget -eq 1) { Show-FromHide; return }     # hovering the edge strip brings it back
    if ($Script:Dragging) {
        $now = [System.Windows.Forms.Cursor]::Position
        $dx = $now.X - $Script:DragStart.X
        $dy = $now.Y - $Script:DragStart.Y
        if ([Math]::Abs($dx) -gt 4 -or [Math]::Abs($dy) -gt 4) { $Script:DidMove = $true }
        if ($Script:DidMove) {
            $form.Location = New-Object System.Drawing.Point(($Script:FormStart.X + $dx), ($Script:FormStart.Y + $dy))
        }
        return
    }
    $h = Get-HitAt $e.Location
    $form.Cursor = if ($h) { [System.Windows.Forms.Cursors]::Hand } else { [System.Windows.Forms.Cursors]::Default }
    if ($h -ne $Script:Hover) { $Script:Hover = $h; Render }
})
$form.Add_MouseDoubleClick({
    param($s, $e)
    $h = Get-HitAt $e.Location
    if ($h -like "row:*") {
        $id = $h.Substring(4)
        Start-TaskById $id ([string]$Script:RowNames[$id])
    }
})
$form.Add_MouseWheel({
    param($s, $e)
    $h = Get-HitAt $e.Location
    if ($h -like "row:*" -or $h -eq "list") {
        $Script:ListScroll += $(if ($e.Delta -gt 0) { -1 } else { 1 })
        $Script:LastInteract = Get-Date
        Render
    }
})
function Toggle-Group([string]$grp) {
    $Script:OpenGroup = if ($Script:OpenGroup -eq $grp) { "" } else { $grp }
    $Script:ListScroll = 0
    $Script:LastInteract = Get-Date
    if ($Script:OpenGroup -eq "week" -and -not $Script:WeekLoaded) { Request-Records -WithWeek }
    Render
}
$form.Add_MouseLeave({ if ($Script:Hover) { $Script:Hover = ""; Render } })
$form.Add_MouseUp({
    param($s, $e)
    $Script:LastInteract = Get-Date
    if (-not $Script:Dragging) { return }
    $Script:Dragging = $false
    if ($Script:DidMove) {
        $Script:Anchor = $form.Location
        $Script:Cfg.PosX = $form.Location.X
        $Script:Cfg.PosY = $form.Location.Y
        Save-Config
        return
    }
    if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left) { return }
    switch -Wildcard (Get-HitAt $e.Location) {
        "toggle"     { Toggle-Timer }
        "fav:*"      { Start-Fav ([int]((Get-HitAt $e.Location).Substring(4))) }
        "grp:*"      { Toggle-Group ((Get-HitAt $e.Location).Substring(4)) }
        "row:*"      { }    # double-click starts it
        "list"       { }
        "update"     { Install-Update }
        "eye"        { Toggle-Cfg "PrivacyMode"; Set-Toast $(if ($Script:Cfg.PrivacyMode) { "Hidden" } else { "Visible" }) 2 }
        "b_start"    { Show-TaskPicker }
        "b_stop"     { if ($Script:IsRunning) { Stop-Timer } else { Resume-LastTask } }
        "b_settings" { Show-Settings }
        "b_clock"    { Toggle-Clock }
        "note"       { Show-NoteDialog }
        default      { if ($Script:Cfg.Shape -ne "Large") { Set-Expanded (-not $Script:IsExpanded) } }
    }
})

