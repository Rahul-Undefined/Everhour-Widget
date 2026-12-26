# ===========================================================================
#  SOUNDS  (short chimes made on the fly - no sound files)
# ===========================================================================
$Script:SoundDefs = @{
    start = @(@(659.25, 987.77), 0.10)
    stop  = @(@(783.99, 523.25), 0.11)
    soft  = @(@(587.33, 783.99), 0.12)
    chime = @(@(523.25, 659.25, 783.99, 1046.5), 0.10)
    alert = @(@(880.0, 0.0, 880.0, 0.0, 880.0), 0.09)
}
$Script:SoundCache = @{}
function Play-Sound([string]$name) {
    if (-not $Script:Cfg.Sounds -or -not $Script:HasWinApi -or $RenderPreview) { return }
    try {
        if (-not $Script:SoundCache.ContainsKey($name)) {
            $def = $Script:SoundDefs[$name]
            $Script:SoundCache[$name] = [EhWin]::Tone([double[]]$def[0], [double]$def[1], 0.22)
        }
        [EhSound]::Play($Script:SoundCache[$name])
    } catch { }
}

# ===========================================================================
#  FAVOURITE TASKS  (one-click chips on the widget)
# ===========================================================================
function Get-Favs { return @(@($Script:Cfg.Favorites) | Where-Object { $_ -and $_.Id }) }
function Test-Fav([string]$id) { return [bool](Get-Favs | Where-Object { $_.Id -eq $id }) }
function Toggle-Fav([string]$id, [string]$name) {
    if (Test-Fav $id) {
        $Script:Cfg.Favorites = @(Get-Favs | Where-Object { $_.Id -ne $id })
        Set-Toast "Removed from favourites" 2
    } else {
        if ((Get-Favs).Count -ge 5) { Set-Toast "Up to 5 favourites" 3 -IsError; return }
        $Script:Cfg.Favorites = @(Get-Favs) + [pscustomobject]@{ Id = $id; Name = $name }
        Set-Toast "Added to favourites" 2
    }
    Save-Config
    Render
}
function Start-Fav([int]$i) {
    $favs = Get-Favs
    if ($i -lt 0 -or $i -ge $favs.Count) { return }
    $f = $favs[$i]
    if ($Script:IsRunning -and $Script:TaskId -eq $f.Id) { return }
    if ($Script:IsRunning -and $Script:Cfg.ConfirmSwitch) {
        if (-not (Show-Message "Switch task?" "Stop '$($Script:TaskName)' and start '$($f.Name)'?" "Switch" "Cancel")) { return }
    }
    Start-Timer $f.Id $f.Name ""
}

# ===========================================================================
#  FOCUS SESSIONS  (e.g. 25 min work, 5 min break, switching tasks for you)
# ===========================================================================
$Script:FocusPhase = ""          # "", focus, rest
$Script:FocusEnd = [DateTime]::MinValue
$Script:FocusLen = 1
$Script:FocusWork = $null

function Start-Focus([int]$min = 0) {
    if ($min -le 0) { $min = [int]$Script:Cfg.FocusMinutes }
    $Script:FocusPhase = "focus"
    $Script:FocusLen = $min * 60
    $Script:FocusEnd = (Get-Date).AddMinutes($min)
    $Script:FocusWork = $null
    if (-not $Script:IsRunning) { Resume-LastTask } else { Play-Sound "start" }
    Set-Toast "Focus $min min" 3
}
function Stop-Focus { $Script:FocusPhase = ""; Set-Toast "Focus ended" 2 }

function Get-FocusLeft { return [Math]::Max(0, ($Script:FocusEnd - (Get-Date)).TotalSeconds) }
function Get-FocusLabel {
    if (-not $Script:FocusPhase) { return "" }
    $left = Get-FocusLeft
    $txt = if ($left -ge 60) { "{0}m left" -f [int][Math]::Ceiling($left / 60) } else { "{0}s left" -f [int]$left }
    if ($Script:FocusPhase -eq "focus") { return "Focus  $txt" }
    return "Break  $txt"
}

function Check-Focus {
    if (-not $Script:FocusPhase -or (Get-Date) -lt $Script:FocusEnd) { return }
    # nobody is there: it ends once the screen is unlocked and the timer is settled
    if ($Script:ScreenLocked -or $Script:LockResume -or $Script:ActionBusy) { return }
    $auto = [bool]$Script:Cfg.FocusAutoBreak
    if ($Script:FocusPhase -eq "focus") {
        Play-Sound "chime"
        $rest = [int]$Script:Cfg.FocusBreakMinutes
        if ($rest -le 0) { $Script:FocusPhase = ""; Show-Balloon "Focus session done" "Nice work - keep going or take a breather." ""; return }
        $Script:FocusPhase = "rest"
        $Script:FocusLen = $rest * 60
        $Script:FocusEnd = (Get-Date).AddMinutes($rest)
        $Script:FocusWork = @{ Id = $Script:TaskId; Name = $Script:TaskName; Comment = [string]$Script:TimerComment }
        if ($auto -and $Script:Cfg.BreakTaskId -and $Script:IsRunning -and $Script:TaskId -ne "none" -and -not (Test-IsBreak $Script:TaskName)) {
            Start-Timer $Script:Cfg.BreakTaskId $Script:Cfg.BreakTaskName "" "Break started" $Script:TaskId
            Show-Balloon "Focus session done" "Break started for $rest min. I'll tell you when it's over." ""
        } else {
            Show-Balloon "Focus session done" "Time for a $rest-minute break." ""
        }
    } else {
        $Script:FocusPhase = ""
        Play-Sound "chime"
        $w = $Script:FocusWork
        if ($auto -and $w -and $w.Id -and $Script:IsRunning -and (Test-IsBreak $Script:TaskName)) {
            Start-Timer $w.Id $w.Name $w.Comment "Back to work" $Script:TaskId
            Show-Balloon "Break over" "Back to $($w.Name)." ""
        } else {
            Show-Balloon "Break over" "Ready for the next focus session?" "focus"
        }
    }
}

