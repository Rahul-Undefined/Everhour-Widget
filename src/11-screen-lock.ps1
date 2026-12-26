# ===========================================================================
#  SCREEN LOCK = BREAK
#  Lock the screen while clocked in and working: the timer switches to your
#  break task, so the locked time counts as break. Unlock: back to the task
#  you were on, with its note. Clocked out, on a break already, or with no
#  timer running, locking changes nothing. (No timecards on the account:
#  your work hours decide instead.)
# ===========================================================================
$Script:LockSeqSeen  = 0
$Script:ScreenLocked = $false
$Script:LockedAt     = Get-Date
$Script:LockCheck    = $false      # just locked: decide what to do (waits for a request on its way)
# One lock break, a single object that moves along: LockBreak while locked,
# LockResume after unlocking until fresh data is in, ResumeTry while the switch
# back is on its way. @{ Id; Name; Comment; BreakId; BreakName; Started; TriedAt;
# LockedAt; StartedAt; UnlockedAt; Tries; Restart }
$Script:LockBreak    = $null
$Script:LockResume   = $null
$Script:LockAsk      = $null
$Script:ResumeTry    = $null
$Script:BreakFindAt   = [DateTime]::MinValue

function Test-OnTheClock {
    # an account that never clocks in reads as "out" all day: work hours decide there
    if ((Test-ClockOn) -and ($Script:ClockUsed -or $Script:ClockState -eq "in")) { return ($Script:ClockState -eq "in") }
    return (Test-WorkTime (Get-Date))
}

# No break task learned yet: look it up by its name, quietly.
function Find-BreakTask {
    if ($Script:Cfg.BreakTaskId -or -not $Script:UserId) { return }
    if (((Get-Date) - $Script:BreakFindAt).TotalMinutes -lt 30) { return }
    $Script:BreakFindAt = Get-Date
    $kw = @(([string]$Script:Cfg.BreakKeywords) -split "," | ForEach-Object { $_.Trim() } | Where-Object { $_ }) | Select-Object -First 1
    if (-not $kw) { return }
    Invoke-Api -Requests @(@{ Name = "bfind"; Path = "/tasks/search?query=$([System.Uri]::EscapeDataString($kw))&limit=100" }) -OnDone {
        param($m)
        $r = $m["bfind"]
        if (-not $r -or -not $r.Ok) { $Script:BreakFindAt = (Get-Date).AddMinutes(-29) }     # no answer: again in a minute
        if (-not $r -or -not $r.Ok -or $Script:Cfg.BreakTaskId) { return }
        # exactly that name. More than one: an open task before a finished one,
        # then the one you have the most time on
        $me = [string]$Script:UserId
        $hit = @($r.Data) | Where-Object { $_ -and $_.id -and (Test-IsBreak ([string]$_.name)) } |
               Sort-Object @{ Expression = { $_.status -in @("completed", "closed") } }, @{ Expression = { try { [int]$_.time.users.$me } catch { 0 } }; Descending = $true } |
               Select-Object -First 1
        if ($hit) {
            $Script:Cfg.BreakTaskId = [string]$hit.id
            $Script:Cfg.BreakTaskName = [string]$hit.name
            Save-Config
        }
    }
}

# Work that carries on with the screen locked: a meeting, a call, training,
# a client visit... The task name or its note says so with one of the
# "keep working" words (whole words, any case).
function Test-KeepsWorking([string]$text) {
    if ([string]::IsNullOrWhiteSpace($text)) { return $false }
    foreach ($w in (([string]$Script:Cfg.LockKeepWords) -split ",")) {
        $w = $w.Trim()
        if (-not $w) { continue }
        # plurals too: meetings, calls, demos
        if ([regex]::IsMatch($text, '(?<![\p{L}\p{N}])' + [regex]::Escape($w) + '(?:s|es)?(?![\p{L}\p{N}])', 'IgnoreCase')) { return $true }
    }
    return $false
}

# A call is going on: some app (Teams, Zoom, Meet in a browser...) is using
# the microphone right now. Windows notes it per app; "stop" 0 = still on.
function Test-MicInUse {
    try {
        $root = "HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone"
        if (-not (Test-Path $root)) { return $false }
        foreach ($k in @(Get-ChildItem $root -Recurse -ErrorAction SilentlyContinue)) {
            $v = Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue
            if ($v -and $null -ne $v.LastUsedTimeStart -and $null -ne $v.LastUsedTimeStop -and
                [long]$v.LastUsedTimeStart -gt 0 -and [long]$v.LastUsedTimeStop -eq 0) { return $true }
        }
    } catch { }
    return $false
}

# Does locking the screen now mean a break?
function Test-LockBreaks {
    if (-not $Script:Cfg.BreakOnLock -or -not $Script:IsRunning -or $Script:LastError -eq "AUTH") { return $false }
    if ($Script:TaskId -eq "none" -or (Test-IsBreak $Script:TaskName)) { return $false }
    if (-not (Test-OnTheClock)) { return $false }
    if ((Test-KeepsWorking $Script:TaskName) -or (Test-KeepsWorking ([string]$Script:TimerComment))) {
        Write-Log "Screen locked: timer left running (meeting / offline work)"; return $false
    }
    if (Test-MicInUse) { Write-Log "Screen locked: kept on the task (a call is using the microphone)"; return $false }
    return $true
}

function On-ScreenLock([DateTime]$At) {
    $Script:ScreenLocked = $true
    $Script:LockedAt = $At
    $Script:LockCheck = $true
    Check-LockStart
}
function Check-LockStart {
    # a timer being switched right now, or nothing known yet: decide once that's in
    if (-not $Script:LockCheck -or $Script:ActionBusy -or -not $Script:FirstPollDone) { return }
    if ($Script:Cfg.ClockInOut -and $Script:ClockState -eq "" -and ((Get-Date) - $Script:StartedAt).TotalSeconds -lt 60) { return }
    $Script:LockCheck = $false
    $lr = $Script:LockResume
    if ($lr) {
        # locked again before the switch back happened: still the same break
        $Script:LockResume = $null
        $lr.TriedAt = [DateTime]::MinValue
        $Script:LockBreak = $lr
    } elseif (Test-LockBreaks) {
        $Script:LockBreak = @{ Id = $Script:TaskId; Name = $Script:TaskName; Comment = [string]$Script:TimerComment
                               BreakId = ""; BreakName = ""; Started = $false; TriedAt = [DateTime]::MinValue
                               LockedAt = $Script:LockedAt; StartedAt = $null; UnlockedAt = $null; Tries = 0; Asks = 0; Restart = $false }
    }
    Try-LockBreak
}

# Start the break; retried while still locked (sleep can cut the network).
function Try-LockBreak {
    $lb = $Script:LockBreak
    if (-not $lb -or $lb.Started -or $Script:ActionBusy -or (Get-Date) -lt $Script:BackoffUntil) { return }
    if (((Get-Date) - $lb.TriedAt).TotalSeconds -lt $(if ($lb.Asks -gt 12) { 60 } else { 10 })) { return }
    $lb.TriedAt = Get-Date; $lb.Asks++
    if (-not $Script:Cfg.BreakTaskId) { Find-BreakTask; return }    # tries again next round
    $lb.BreakId = [string]$Script:Cfg.BreakTaskId; $lb.BreakName = [string]$Script:Cfg.BreakTaskName
    $Script:ActionBusy = $true
    $Script:LockAsk = $lb
    $body = @{ task = $lb.BreakId; userDate = (Get-Date).ToString("yyyy-MM-dd"); comment = "Screen inactive" }
    # Looks first. The break takes over from the task that was running at the
    # lock and from no other (it may have been switched on the phone); and if an
    # earlier try got through after all, it isn't started twice.
    Invoke-Api -Requests @(@{ Name = "now"; Path = "/timers/current" },
                           @{ Name = "lockbreak"; Path = "/timers"; Method = "Post"; Body = $body; Need = $true; Unless = $lb.BreakId; Only = $lb.Id }) -OnDone {
        param($m)
        $Script:ActionBusy = $false
        $r = $m["lockbreak"]
        $lb = $Script:LockAsk; $Script:LockAsk = $null
        $theirs = $r -and ($r.Code -eq -2 -or ($r.Skipped -and [string]$r.Data.comment -ne "Screen inactive"))
        if ($theirs) {
            if ($Script:LockBreak -eq $lb) { $Script:LockBreak = $null }
            if ($Script:LockResume -eq $lb) { $Script:LockResume = $null }
            Write-Log "Screen locked: the timer was changed somewhere else, left as it is"
        } elseif ($r -and $r.Code -in @(400, 403, 404) -and $lb -and -not $lb.Asked) {
            # a break task that is gone or closed: look for it once more
            $lb.Asked = $true
            $Script:Cfg.BreakTaskId = ""; $Script:Cfg.BreakTaskName = ""; $Script:BreakFindAt = [DateTime]::MinValue
            Save-Config
            Write-Log "Break task not accepted ($($r.Code)): looking it up again"
        } elseif ($r -and $r.Ok -and $lb) {
            # maybe unlocked meanwhile: then $lb is LockResume by now, and the next poll switches back
            $lb.Started = $true
            $lb.StartedAt = Get-Date
            if ($r.Skipped) { try { $lb.StartedAt = $r.At.AddSeconds(-[int]$r.Data.duration) } catch { } }
            if ($r.Data -and $r.Data.status -eq "active") { Apply-TimerData $r.Data $r.At }
            Save-LockBreak $lb
            Write-Log "Screen locked: break started"
        }
        Request-Poll -Force
    }
}

function On-ScreenUnlock {
    $Script:ScreenLocked = $false
    $Script:LockCheck = $false
    $lb = $Script:LockBreak
    $Script:LockBreak = $null
    if (-not $lb) { return }
    # a focus session waits while you're away
    if ($Script:FocusPhase -eq "focus") { $Script:FocusEnd = $Script:FocusEnd + ((Get-Date) - $Script:LockedAt) }
    # decide on fresh data: the last poll may be from before a sleep, and the
    # request for the break may still be on its way
    $lb.UnlockedAt = Get-Date
    $Script:LockResume = $lb
    Request-Poll -Force
}

# Remembered on disk too: a restart or a flat battery during the break must
# not leave you on the break task when you come back.
function Save-LockBreak($lb) {
    $new = if ($lb) { [pscustomobject]@{ Id = $lb.Id; Name = $lb.Name; Comment = $lb.Comment; BreakId = $lb.BreakId; At = $lb.LockedAt.ToString("o") } } else { $null }
    if (-not $new -and -not $Script:Cfg.LockBreakState) { return }
    $Script:Cfg.LockBreakState = $new
    Save-Config
}
function Restore-LockBreak {
    $st = $Script:Cfg.LockBreakState
    if (-not $st -or -not $st.Id -or -not $st.BreakId) { return }
    $at = Get-Date
    try { $at = [DateTime]::Parse([string]$st.At, [Globalization.CultureInfo]::InvariantCulture) } catch { }
    $lb = @{ Id = [string]$st.Id; Name = [string]$st.Name; Comment = [string]$st.Comment; BreakId = [string]$st.BreakId; BreakName = ""
             Started = $true; TriedAt = [DateTime]::MinValue; LockedAt = $at; StartedAt = $at; UnlockedAt = (Get-Date); Tries = 0; Restart = $true }
    # still locked: the break goes on until someone is there
    if ($Script:ScreenLocked) { $Script:LockBreak = $lb; $Script:LockCheck = $false } else { $Script:LockResume = $lb }
}

# Called after every successful poll.
function Check-LockResume {
    $lr = $Script:LockResume
    if (-not $lr -or $Script:ScreenLocked -or $Script:ActionBusy -or $Script:PollAgain) { return }
    $Script:LockResume = $null
    # only if the break we started is still running, and you're still on the clock
    $ours = $lr.BreakId -and $Script:IsRunning -and $Script:TaskId -eq $lr.BreakId -and
            ($Script:TimerComment -eq "Screen inactive" -or (-not $Script:TimerComment -and -not $lr.Restart))
    if (-not $ours) {
        Save-LockBreak $null
        if ($Script:IsRunning -and $Script:TaskId -eq $lr.Id) { Show-BreakGap $lr }
        return
    }
    if ((Test-ClockOn) -and $Script:ClockUsed -and $Script:ClockState -ne "in") { Save-LockBreak $null; return }
    # locked and gone for the day: don't put a new day on yesterday's task
    if (($lr.UnlockedAt - $lr.LockedAt).TotalHours -ge 6) {
        Save-LockBreak $null
        Write-Log "Locked for more than 6 hours: break left running"
        Show-Balloon "Your break is still running" "It started when you locked the screen at $($lr.LockedAt.ToString('HH:mm, d MMM')). Start your task when you're ready, and correct the break in Everhour if you had gone home." "picker"
        return
    }
    $Script:ResumeTry = $lr
    Start-Timer $lr.Id $lr.Name $lr.Comment "Welcome back" $lr.BreakId
}
# The switch back to the task went through, or didn't: then again after the next poll.
function Complete-Resume([bool]$Ok) {
    $lr = $Script:ResumeTry
    if (-not $lr) { return }
    $Script:ResumeTry = $null
    if ($Ok) { Save-LockBreak $null; Show-BreakGap $lr; return }
    $lr.Tries++
    if ($lr.Tries -lt 5) { $Script:LockResume = $lr; return }
    Save-LockBreak $null
    Write-Log "Couldn't switch back to the task after the lock break"
    Show-Balloon "You're still on a break" "Everhour didn't accept the switch back to $($lr.Name). Start it from the widget." "picker"
}
# Say so when the break isn't the time you were away (no internet, no break task).
function Show-BreakGap($lr) {
    $from = if ($lr.StartedAt) { $lr.StartedAt } else { $lr.UnlockedAt }
    $late = [int][Math]::Floor(($from - $lr.LockedAt).TotalMinutes)
    $over = if ($lr.StartedAt -and -not $lr.Restart) { [int][Math]::Floor(((Get-Date) - $lr.UnlockedAt).TotalMinutes) } else { 0 }
    if ($late -ge 2) {
        $why = if ($lr.BreakId) { "Everhour couldn't be reached while the screen was locked" } else { "There's no task named '$(([string]$Script:Cfg.BreakKeywords -split ',')[0].Trim())' for you in Everhour" }
        Write-Log "Lock break: $late min not counted as break"
        Show-Balloon "Your break is missing $late min" "$why, so that time stayed on $($lr.Name)." ""
    } elseif ($over -ge 2) {
        Write-Log "Lock break: ran $over min too long"
        Show-Balloon "Your break is $over min too long" "Everhour couldn't be reached after you unlocked. You're back on $($lr.Name) now." ""
    }
}

function Read-LockState { return @{ Seq = [EhLock]::Seq; Locked = [EhLock]::Locked; LockedAt = [EhLock]::LockedAt; UnlockedAt = [EhLock]::UnlockedAt } }

function Start-LockWatch {
    if (-not $Script:HasWinApi) { return }
    try {
        [EhLock]::Start()
        $st = Read-LockState
        $Script:LockSeqSeen = $st.Seq
        if ($st.Locked) { $Script:ScreenLocked = $true; $Script:LockedAt = Get-Date; $Script:LockCheck = $true }
    } catch { Write-Log "Lock watch failed: $($_.Exception.Message)" }
}

function Check-ScreenLock {
    if (-not $Script:HasWinApi) { return }
    try {
        $st = Read-LockState
        if ($st.Seq -ne $Script:LockSeqSeen) {
            $Script:LockSeqSeen = $st.Seq
            if ($st.Locked -and -not $Script:ScreenLocked) { On-ScreenLock $st.LockedAt }
            elseif (-not $st.Locked -and $Script:ScreenLocked) { On-ScreenUnlock }
            elseif (-not $st.Locked -and ($st.UnlockedAt - $st.LockedAt).TotalMinutes -ge 2 -and (Test-LockBreaks)) {
                # the PC slept right through both
                Show-BreakGap @{ Name = $Script:TaskName; BreakId = "-"; LockedAt = $st.LockedAt; UnlockedAt = $st.UnlockedAt; StartedAt = $null }
            }
        }
        if ($Script:ScreenLocked) { Check-LockStart; Try-LockBreak }
    } catch { Write-Log "Lock check: $($_.Exception.Message)" }
}

# The time off counts from the later of: the timer stopping, clocking in.
function Get-OffSince {
    $s = $Script:StoppedSince
    if ((Test-ClockOn) -and $Script:ClockState -eq "in" -and $Script:ClockInAt -and $Script:ClockInAt -gt $s -and $Script:ClockInAt -le (Get-Date)) { $s = $Script:ClockInAt }
    return $s
}

