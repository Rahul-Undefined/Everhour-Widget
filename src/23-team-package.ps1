# ===========================================================================
#  TEAM PACKAGE  ("Make Team Package.bat": -BuildTeam)
#  Asks once for the company's work hours, break and meeting words, allowance
#  and target, and writes a Share zip with them inside. Starts from this PC's
#  own settings; nothing here is saved back to them, and the API token is
#  never part of it.
# ===========================================================================
function Build-Page-team($p) {
    $H = $Script:Hub
    $y = Add-Hero $p "Team package" "New people get these answers filled in and only paste their own API token. They can still change their settings later."
    [void](Add-HubCtrl $p (New-Caps "Team or company name" 24 $y)); $y += 22
    $H.TeamName = New-TextBox 24 $y 352 ([string]$Script:TeamDraft.Name) "e.g. Acme"
    [void](Add-HubCtrl $p $H.TeamName); $y += 42
    [void](Add-HubCtrl $p (New-Caps "Work hours (24-hour clock)" 24 $y)); $y += 22
    $H.TeamStart = New-TextBox 24 $y 90 ([string]$Script:Cfg.WorkStart) "09:30"; [void](Add-HubCtrl $p $H.TeamStart)
    [void](Add-HubCtrl $p (New-Label "to" 126 ($y + 3) 24 22 $FontUI $UI.Muted))
    $H.TeamEnd = New-TextBox 156 $y 90 ([string]$Script:Cfg.WorkEnd) "18:30"; [void](Add-HubCtrl $p $H.TeamEnd); $y += 42
    [void](Add-HubCtrl $p (New-Caps "Work days" 24 $y)); $y += 22
    $days = @("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun") | ForEach-Object { @{ L = $_; V = $_ } }
    $ch = Add-HubCtrl $p (New-Chips $days 24 $y 352 { @(([string]$Script:Cfg.WorkDays) -split "," | ForEach-Object { $_.Trim() } | Where-Object { $_ }) } {
        param($v)
        $order = @("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")
        $Script:Cfg.WorkDays = (@($order | Where-Object { @($v) -contains $_ })) -join ","
    } -Multi)
    $y = Below $ch
    [void](Add-HubCtrl $p (New-Caps "A task is a break when its name has" 24 $y)); $y += 22
    $H.TeamBreak = New-TextBox 24 $y 352 ([string]$Script:Cfg.BreakKeywords) "break, lunch"; [void](Add-HubCtrl $p $H.TeamBreak); $y += 42
    [void](Add-HubCtrl $p (New-Caps "Screen lock never breaks tasks with" 24 $y)); $y += 22
    $H.TeamKeep = New-TextBox 24 $y 352 ([string]$Script:Cfg.LockKeepWords) "meeting, call, training"; [void](Add-HubCtrl $p $H.TeamKeep); $y += 42
    [void](Add-HubCtrl $p (New-Caps "Daily break allowance" 24 $y)); $y += 22
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "30 min"; V = 30 }, @{ L = "45 min"; V = 45 }, @{ L = "1 hour"; V = 60 }, @{ L = "90 min"; V = 90 }) 24 $y 352 { [int]$Script:Cfg.BreakLimitMinutes } { param($v) $Script:Cfg.BreakLimitMinutes = [int][Math]::Min(600, $v) } "min")
    $y = Below $ch
    [void](Add-HubCtrl $p (New-Caps "Daily target" 24 $y)); $y += 22
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "7 h"; V = 7 }, @{ L = "8 h"; V = 8 }, @{ L = "9 h"; V = 9 }) 24 $y 352 { [double]$Script:Cfg.DailyTargetHours } { param($v) $Script:Cfg.DailyTargetHours = [double][Math]::Min(24, $v) } "h")
    $y = Below $ch
    [void](Add-HubCtrl $p (New-Caps "Look" 24 $y)); $y += 22
    $looks = @(@{ L = "Standard"; V = "standard" }, @{ L = "Same as mine"; V = "mine" }, @{ L = "Let them choose"; V = "ask" })
    $ch = Add-HubCtrl $p (New-Chips $looks 24 $y 352 { $Script:TeamDraft.Look } { param($v) $Script:TeamDraft.Look = $v })
    $y = Below $ch
    $H.TeamNote = New-Label "" 24 $y 352 40 $FontUI $UI.Muted; [void](Add-HubCtrl $p $H.TeamNote); $y += 44
    $b = New-FlatButton -Text "Create package" -X 24 -Y $y -W 352 -H 44 -Primary
    $b.Add_Click({ Save-TeamPackage })
    [void](Add-HubCtrl $p $b); $y += 60
    $sp = New-PaintPanel 0 $y 1 1; [void](Add-HubCtrl $p $sp)
    return "Team package"
}
function Get-TeamJson {
    $c = $Script:Cfg
    $set = [ordered]@{}
    foreach ($k in @("BreakKeywords", "LockKeepWords", "BreakLimitMinutes", "DailyTargetHours", "WorkStart", "WorkEnd", "WorkDays")) { $set[$k] = $c[$k] }
    foreach ($k in @("BreakOnLock", "ClockInOut", "HideFromCapture", "AutoUpdate")) { $set[$k] = $true }
    if ($Script:TeamDraft.Look -eq "mine") {
        $th = Get-CurrentThemeName
        if ($th -ne "Custom") { $set.Theme = $th }
        foreach ($k in @("Shape", "TextSize", "FontFamily")) { $set[$k] = $c[$k] }
    }
    return ([pscustomobject][ordered]@{ Team = $Script:TeamDraft.Name; Rev = (Get-Date).ToString("yyyyMMdd-HHmmss"); AskLook = ($Script:TeamDraft.Look -eq "ask"); Settings = [pscustomobject]$set } | ConvertTo-Json -Depth 4)
}
function Save-TeamPackage {
    $H = $Script:Hub
    $say = { param($t, $c) $H.TeamNote.ForeColor = $c; $H.TeamNote.Text = $t; $H.TeamNote.Refresh() }
    $ws = $H.TeamStart.Text.Trim(); $we = $H.TeamEnd.Text.Trim()
    if (-not (Parse-HHmm $ws) -or -not (Parse-HHmm $we)) { & $say "Write the work hours like 09:30 and 18:30." $UI.Danger; return }
    if (-not $H.TeamBreak.Text.Trim()) { & $say "Give at least one word that marks a break task." $UI.Danger; return }
    $Script:TeamDraft.Name = $H.TeamName.Text.Trim()
    $Script:Cfg.WorkStart = $ws; $Script:Cfg.WorkEnd = $we
    $Script:Cfg.BreakKeywords = $H.TeamBreak.Text.Trim(); $Script:Cfg.LockKeepWords = $H.TeamKeep.Text.Trim()
    & $say "Making the package..." $UI.Muted
    try {
        $json = Get-TeamJson
        # kept here for next time (and for Build Share Folder.bat); not in git
        [IO.File]::WriteAllText((Join-Path $ScriptDir $Script:TeamFile), $json, (New-Object Text.UTF8Encoding($false)))
        $zip = New-SharePackage $json $Script:TeamDraft.Name
        & $say "Ready: Share\Everhour Widget.zip - send it to your team." $UI.Good
        Start-Process explorer.exe "/select,`"$zip`""
    } catch { & $say "Couldn't make it: $($_.Exception.Message)" $UI.Danger }
}
if ($BuildTeam) {
    $Script:TeamDraft = @{ Name = $(if ($Script:Team) { $Script:Team.Name } else { "" }); Look = $(if ($Script:Team -and $Script:Team.AskLook) { "ask" } else { "standard" }) }
    if ($Script:Team) { foreach ($k in $Script:Team.Values.Keys) { if ($k -in @("BreakKeywords", "LockKeepWords", "BreakLimitMinutes", "DailyTargetHours", "WorkStart", "WorkEnd", "WorkDays")) { $Script:Cfg[$k] = $Script:Team.Values[$k] } } }
    [void](Show-Hub "team" "team")
    exit
}

