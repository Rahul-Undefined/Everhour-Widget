# ===========================================================================
#  CONFIG
# ===========================================================================
$Script:Defaults = [ordered]@{
    ConfigVersion       = 8
    ApiKey              = ""      # legacy plain-text key; migrated to ApiKeyProtected
    ApiKeyProtected     = ""
    OnboardingDone      = $false
    RefreshSeconds      = 10
    Opacity             = 92      # background only - text always stays solid
    BackColor           = "#1C1C21"
    AccentColor         = "#4ADE80"
    IdleColor           = "#6B6B76"
    ErrorColor          = "#F87171"
    TaskColor           = "#C9C9D1"
    TimeColor           = "#FFFFFF"
    FontFamily          = "Inter"
    TimerFontFamily     = ""      # "" = same as FontFamily
    TimeFontSize        = 18
    TaskFontSize        = 9
    Shape               = "Large" # Large, Square or Wide
    TextSize            = "M"     # S, M or L
    AutoHide            = $false  # slide into the screen edge when not in use
    Width               = 300
    SquareSize          = 180
    CornerRadius        = 14
    Animations          = $true
    EdgeLights          = $true
    RedWhenStopped      = $true
    BreakKeywords       = "Break Time"    # the break task's exact name (more than one: commas)
    BreakLimitMinutes   = 60
    AlwaysOnTop         = $false
    HideFromCapture     = $true   # invisible in screen shares / screenshots
    ShowTodayTotal      = $true
    ShowSeconds         = $true
    ShowWeekTotal       = $true
    DailyTargetHours    = 8
    AutoCollapseSeconds = 15
    ConfirmSwitch       = $true
    HotkeyEnabled       = $true
    Hotkey              = "Ctrl+Alt+E"
    PosX                = $null
    PosY                = $null
    IdleNudge           = $false
    IdleNudgeMinutes    = 15
    WorkStart           = "09:30"
    WorkEnd             = "18:30"
    WorkDays            = "Mon,Tue,Wed,Thu,Fri"
    LastTaskId          = ""
    LastTaskName        = ""
    LastStopAt          = ""
    Favorites           = @()     # pinned tasks: @{ Id; Name }, up to 5
    Sounds              = $true
    FocusMinutes        = 25
    FocusBreakMinutes   = 5
    FocusAutoBreak      = $true   # switch to your break task and back
    BreakTaskId         = ""      # learned from the last break task you ran
    BreakTaskName       = ""
    AutoUpdate          = $true
    PrivacyMode         = $false  # eye on the widget: hide task names and times
    ClockInOut          = $true   # Everhour timecards: clock in / out from the widget
    StayOnDesktop       = $true   # still showing after Win+D / Show desktop
    BreakOnLock         = $true   # screen locked while working: break task, back on unlock
    LockBreakState      = $null   # the task to go back to, if the PC restarts during a lock break
    TeamRev             = ""      # which team-settings.json was last taken in...
    TeamValues          = $null   # ...and what it said, to tell your own changes from the team's
    # work that goes on with the laptop locked or shut: no break for these
    LockKeepWords       = "meeting, call, sync, standup, stand-up, scrum, huddle, interview, training, workshop, webinar, presentation, demo, discussion, 1:1, one-on-one, client visit, site visit, offline"
}

$Script:Themes = [ordered]@{
    "Graphite" = @{ BackColor = "#1C1C21"; TaskColor = "#C9C9D1"; TimeColor = "#FFFFFF"; AccentColor = "#4ADE80"; IdleColor = "#6B6B76"; ErrorColor = "#F87171" }
    "Ocean"    = @{ BackColor = "#141A22"; TaskColor = "#C7D2DE"; TimeColor = "#FFFFFF"; AccentColor = "#38BDF8"; IdleColor = "#5E6B7A"; ErrorColor = "#F87171" }
    "Midnight" = @{ BackColor = "#0F172A"; TaskColor = "#CBD5E1"; TimeColor = "#F8FAFC"; AccentColor = "#A78BFA"; IdleColor = "#64748B"; ErrorColor = "#F87171" }
    "Forest"   = @{ BackColor = "#122019"; TaskColor = "#C7D7CE"; TimeColor = "#F0FFF6"; AccentColor = "#34D399"; IdleColor = "#5F7A6C"; ErrorColor = "#F87171" }
    "Sunset"   = @{ BackColor = "#1F1720"; TaskColor = "#E4D3DA"; TimeColor = "#FFF7F0"; AccentColor = "#FB923C"; IdleColor = "#7D6870"; ErrorColor = "#F87171" }
    "Light"    = @{ BackColor = "#F7F7FA"; TaskColor = "#3F3F46"; TimeColor = "#111114"; AccentColor = "#16A34A"; IdleColor = "#A1A1AA"; ErrorColor = "#DC2626" }
}

# ---- team settings: a team-settings.json next to the widget (made with "Make
#      Team Package") carries a company's own defaults. A first run starts from
#      them; later they only replace values you never changed yourself. ----
$Script:TeamKeys = @("BreakKeywords", "LockKeepWords", "BreakLimitMinutes", "DailyTargetHours", "WorkStart", "WorkEnd", "WorkDays",
                     "IdleNudge", "IdleNudgeMinutes", "BreakOnLock", "ClockInOut", "HideFromCapture", "AutoUpdate", "RedWhenStopped",
                     "ConfirmSwitch", "Sounds", "Shape", "TextSize", "FontFamily")
$Script:Team = $null
function Read-Team {
    $f = Join-Path $ScriptDir $Script:TeamFile
    if ($RenderPreview -or -not (Test-Path $f)) { return $null }
    try {
        $j = [IO.File]::ReadAllText($f) | ConvertFrom-Json
        $vals = [ordered]@{}
        foreach ($k in $Script:TeamKeys) {
            $pr = $j.Settings.PSObject.Properties[$k]
            if (-not $pr -or $null -eq $pr.Value) { continue }
            $def = $Script:Defaults[$k]
            # only the kind of value the setting holds, and nothing outlandish
            if ($def -is [bool]) { if ($pr.Value -is [bool]) { $vals[$k] = $pr.Value } }
            elseif ($def -is [string]) { $t = [string]$pr.Value; if ($t.Length -le 400) { $vals[$k] = $t } }
            else { $n = 0.0; if ([double]::TryParse([string]$pr.Value, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)) { $vals[$k] = $n } }
        }
        $th = [string]$j.Settings.Theme
        if ($th -and $Script:Themes.Contains($th)) { foreach ($k in $Script:Themes[$th].Keys) { $vals[$k] = $Script:Themes[$th][$k] } }
        $name = ([string]$j.Team).Trim(); if ($name.Length -gt 40) { $name = $name.Substring(0, 40) }
        return @{ Name = $name; Rev = [string]$j.Rev; AskLook = ($j.AskLook -eq $true); Values = $vals }
    } catch { Write-Log "Team settings not read: $($_.Exception.Message)"; return $null }
}
function Merge-Team($cfg, $team, [bool]$fresh) {
    if (-not $fresh -and [string]$cfg.TeamRev -eq $team.Rev) { return }
    foreach ($k in $team.Values.Keys) {
        $cur = [string]$cfg[$k]
        $was = $null; if ($cfg.TeamValues) { $was = $cfg.TeamValues.PSObject.Properties[$k] }
        if ($fresh -or $cur -eq [string]$Script:Defaults[$k] -or ($was -and $cur -eq [string]$was.Value)) { $cfg[$k] = $team.Values[$k] }
    }
    $cfg.TeamRev = $team.Rev
    $cfg.TeamValues = [pscustomobject]$team.Values
}

function Read-Config {
    $cfg = [ordered]@{}
    foreach ($k in $Script:Defaults.Keys) { $cfg[$k] = $Script:Defaults[$k] }
    $ver = 8
    # the settings file, or yesterday's copy if a power cut left it unreadable
    $saved = $null
    foreach ($f in @($ConfigPath, "$ConfigPath.bak")) {
        if ($saved -or -not (Test-Path $f)) { continue }
        try {
            $saved = Get-Content $f -Raw | ConvertFrom-Json
            if ($saved -isnot [pscustomobject]) { $saved = $null; throw "not a settings file" }
            if ($f -ne $ConfigPath) { Write-Log "Settings restored from the backup copy" }
        } catch { Write-Log "Config read failed ($(Split-Path $f -Leaf)): $($_.Exception.Message)" }
    }
    if ($saved) {
        foreach ($k in $Script:Defaults.Keys) {
            if ($null -ne $saved.PSObject.Properties[$k]) { $cfg[$k] = $saved.$k }
        }
        $ver = 3
        if ($null -ne $saved.PSObject.Properties["ConfigVersion"]) { $ver = [int]$saved.ConfigVersion }
    }
    if ($ver -lt 4) {
        # v3 configs: anything still on an old default moves to the new design's
        # default. v3 also silently raised RefreshSeconds after rate limits.
        $old = @{ BackColor = "#1E1E22"; AccentColor = "#5AC882"; IdleColor = "#5A5A60"; ErrorColor = "#D25A5A"
                  TaskColor = "#DCDCE1"; TimeColor = "#FFFFFF"; Width = 260; TimeFontSize = 16; Opacity = 94; CornerRadius = 10 }
        foreach ($k in $old.Keys) { if ([string]$cfg[$k] -eq [string]$old[$k]) { $cfg[$k] = $Script:Defaults[$k] } }
        if ([int]$cfg.RefreshSeconds -gt 20 -and [int]$cfg.RefreshSeconds -le 60) { $cfg.RefreshSeconds = 20 }
    }
    if ($ver -lt 5) {
        # v5: modern bundled fonts replace the old Windows defaults
        if ([string]$cfg.FontFamily -in @("Segoe UI", "Arial", "Segoe UI Semibold", "Calibri", "Tahoma", "Verdana")) { $cfg.FontFamily = "Inter" }
        $cfg.OnboardingDone = $false     # show the new setup guide once
    }
    if ($ver -lt 6) {
        # v6: the always-open Large shape is the default; sizes become S / M / L
        if ([string]$cfg.Shape -eq "Wide") { $cfg.Shape = "Large" }
        $tf = [int]$cfg.TimeFontSize
        $cfg.TextSize = if ($tf -le 16) { "S" } elseif ($tf -le 19) { "M" } else { "L" }
        $cfg.OnboardingDone = $false     # show the new setup flow once
    }
    if ($ver -lt 7) {
        # v8.7: closer to real time - the old 20 s default refresh becomes 10 s
        if ([int]$cfg.RefreshSeconds -eq 20) { $cfg.RefreshSeconds = 10 }
    }
    if ($ver -lt 8) {
        # v9.9: a break is the task with exactly this name. Words found anywhere
        # in a name made "Cost breakdown" a break too.
        $cfg.BreakKeywords = "Break Time"
    }
    $cfg.ConfigVersion = 8
    $Script:Team = Read-Team
    if ($Script:Team) { Merge-Team $cfg $Script:Team ($null -eq $saved) }
    return $cfg
}

function Limit([double]$v, [double]$lo, [double]$hi) { return [Math]::Max($lo, [Math]::Min($hi, $v)) }

function Normalize-Config {
    $c = $Script:Cfg
    try { $c.RefreshSeconds      = [int](Limit $c.RefreshSeconds 5 300) }        catch { $c.RefreshSeconds = 10 }
    try { $c.Opacity             = [int](Limit $c.Opacity 30 100) }              catch { $c.Opacity = 92 }
    try { $c.Width               = [int](Limit $c.Width 240 600) }               catch { $c.Width = 300 }
    try { $c.SquareSize          = [int](Limit $c.SquareSize 150 280) }          catch { $c.SquareSize = 180 }
    try { $c.TimeFontSize        = [int](Limit $c.TimeFontSize 10 40) }          catch { $c.TimeFontSize = 18 }
    try { $c.TaskFontSize        = [int](Limit $c.TaskFontSize 7 18) }           catch { $c.TaskFontSize = 9 }
    try { $c.CornerRadius        = [int](Limit $c.CornerRadius 0 40) }           catch { $c.CornerRadius = 14 }
    try { $c.AutoCollapseSeconds = [int](Limit $c.AutoCollapseSeconds 0 300) }   catch { $c.AutoCollapseSeconds = 15 }
    try { $c.IdleNudgeMinutes    = [int](Limit $c.IdleNudgeMinutes 5 240) }      catch { $c.IdleNudgeMinutes = 15 }
    try { $c.DailyTargetHours    = [double](Limit $c.DailyTargetHours 0 24) }    catch { $c.DailyTargetHours = 8 }
    try { $c.BreakLimitMinutes   = [int](Limit $c.BreakLimitMinutes 0 600) }     catch { $c.BreakLimitMinutes = 60 }
    if ($c.Shape -notin @("Wide", "Square", "Large")) { $c.Shape = "Large" }
    if ($c.TextSize -notin @("S", "M", "L")) { $c.TextSize = "M" }
    if (-not (Parse-HHmm $c.WorkStart)) { $c.WorkStart = "09:30" }
    if (-not (Parse-HHmm $c.WorkEnd))   { $c.WorkEnd   = "18:30" }
    if ($null -eq $c.WorkDays) { $c.WorkDays = "Mon,Tue,Wed,Thu,Fri" }
    # empty, or the old words (an older team package): the name everyone uses
    if (([string]$c.BreakKeywords).Trim() -in @("", "break, lunch")) { $c.BreakKeywords = "Break Time" }
    if ($null -eq $c.LockKeepWords) { $c.LockKeepWords = $Script:Defaults.LockKeepWords }
    try { $c.FocusMinutes      = [int](Limit $c.FocusMinutes 5 180) }      catch { $c.FocusMinutes = 25 }
    try { $c.FocusBreakMinutes = [int](Limit $c.FocusBreakMinutes 0 60) }  catch { $c.FocusBreakMinutes = 5 }
    $c.Favorites = @(@($c.Favorites) | Where-Object { $_ -and $_.Id } | Select-Object -First 5 |
        ForEach-Object { [pscustomobject]@{ Id = [string]$_.Id; Name = [string]$_.Name } })
}

function Save-Config {
    if ($Script:SideJob) { return }    # previews and tools work on a copy; never persist it
    try {
        if (-not (Test-Path $ConfigDir)) { New-Item -ItemType Directory -Path $ConfigDir -Force | Out-Null }
        # write-then-rename so a crash mid-save can't leave a half-written file
        $tmp = "$ConfigPath.tmp"
        [pscustomobject]$Script:Cfg | ConvertTo-Json -Depth 4 | Set-Content -Path $tmp -Encoding UTF8
        # swapped in one step; a scanner or backup may have the file open for a
        # moment, so try again before settling for a plain overwrite
        for ($i = 0; $i -lt 4 -and (Test-Path $tmp); $i++) {
            try { if (Test-Path $ConfigPath) { [IO.File]::Replace($tmp, $ConfigPath, [NullString]::Value) } else { [IO.File]::Move($tmp, $ConfigPath) } }
            catch { Start-Sleep -Milliseconds 40 }
        }
        if (Test-Path $tmp) { Copy-Item $tmp $ConfigPath -Force -ErrorAction Stop; Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
    } catch { Write-Log "Config save failed: $($_.Exception.Message)" }
}

function Copy-Config {
    $o = [ordered]@{}
    foreach ($k in $Script:Cfg.Keys) { $o[$k] = $Script:Cfg[$k] }
    return $o
}

function Parse-HHmm([string]$s) {
    $m = [regex]::Match([string]$s, '^\s*(\d{1,2})[:.](\d{2})\s*$')
    if (-not $m.Success) { return $null }
    $h = [int]$m.Groups[1].Value; $mi = [int]$m.Groups[2].Value
    if ($h -gt 23 -or $mi -gt 59) { return $null }
    return New-Object TimeSpan($h, $mi, 0)
}

# ---- API key: kept encrypted with Windows DPAPI (only this Windows user on
#      this PC can decrypt it) instead of plain text in config.json ----
$Script:ApiKeyCache = $null
function Protect-Key([string]$plain) {
    $b = [Text.Encoding]::UTF8.GetBytes($plain)
    $e = [Security.Cryptography.ProtectedData]::Protect($b, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
    return [Convert]::ToBase64String($e)
}
function Unprotect-Key([string]$b64) {
    try {
        $e = [Convert]::FromBase64String($b64)
        $b = [Security.Cryptography.ProtectedData]::Unprotect($e, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
        return [Text.Encoding]::UTF8.GetString($b)
    } catch { return "" }
}
function Get-ApiKey {
    if ($Script:ApiKeyCache) { return $Script:ApiKeyCache }
    $k = ""
    if (-not [string]::IsNullOrWhiteSpace($Script:Cfg.ApiKeyProtected)) { $k = Unprotect-Key $Script:Cfg.ApiKeyProtected }
    if (-not $k -and -not [string]::IsNullOrWhiteSpace($Script:Cfg.ApiKey)) { $k = [string]$Script:Cfg.ApiKey }
    $Script:ApiKeyCache = $k
    return $k
}
function Set-ApiKey([string]$key) {
    $key = $key.Trim()
    $Script:ApiKeyCache = $key
    try {
        $Script:Cfg.ApiKeyProtected = Protect-Key $key
        $Script:Cfg.ApiKey = ""
    } catch {
        # never fall back to plain text on disk: keep it for this session only
        Write-Log "Key encryption failed, key kept in memory only: $($_.Exception.Message)"
        try { Show-Balloon "Token not saved" "Windows couldn't encrypt your Everhour token, so it is kept only until the widget closes." "" } catch { }
        return
    }
    Save-Config
}

$Script:Cfg = Read-Config
Normalize-Config
if (-not [string]::IsNullOrWhiteSpace($Script:Cfg.ApiKey)) { Set-ApiKey ([string]$Script:Cfg.ApiKey) }
Save-Config
if (-not $Script:SideJob -and $Script:Cfg.ApiKeyProtected) { Copy-Item $ConfigPath "$ConfigPath.bak" -Force -ErrorAction SilentlyContinue }

function ToColor([string]$hex) {
    try { return [System.Drawing.ColorTranslator]::FromHtml($hex) } catch { return [System.Drawing.Color]::Gray }
}
function ToHex($color) { return ("#{0:X2}{1:X2}{2:X2}" -f $color.R, $color.G, $color.B) }
function IsLight($color) {
    return ((0.299 * $color.R) + (0.587 * $color.G) + (0.114 * $color.B)) -gt 150
}

