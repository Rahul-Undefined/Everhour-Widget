# ===========================================================================
#  POLLING
# ===========================================================================
function Apply-TimerData($d, $at) {
    # an answer from before the newest one says nothing any more
    if ($at -is [DateTime]) {
        $late = ($Script:TimerDataAt - $at).TotalSeconds
        if ($late -gt 0 -and $late -lt 60) { return }
        $Script:TimerDataAt = $at
    }
    $wasRunning = $Script:IsRunning
    $wasTask = $Script:TaskId
    if ($d -and $d.status -eq "active") {
        # time on a comment, a project or a website has no task, but it runs
        $id = if ($d.task -and $d.task.id) { [string]$d.task.id } else { "none" }
        if ($wasRunning -and $id -ne $wasTask) { Fold-RunningIntoRecords }     # Everhour has just saved the one before
        $prevLive = if ($wasRunning) { Get-LiveElapsed } else { -1 }
        $Script:IsRunning    = $true
        $Script:TaskId       = $id
        $Script:TaskName     = if ($d.task -and $d.task.id) { [string]$d.task.name } elseif (([string]$d.comment).Trim()) { [string]$d.comment } else { "Time without a task" }
        $Script:BaseDuration = 0; try { $Script:BaseDuration = [int]$d.duration } catch { }
        $Script:TimerToday   = 0; try { $Script:TimerToday = [int]$d.today } catch { }
        $Script:TimerComment = [string]$d.comment
        $Script:TimerDate    = [string]$d.userDate
        # Real time: Everhour counted whole seconds at the moment it answered
        # (mid round trip), so anchor there plus half a second - not when the
        # answer reached us, which made the clock run a second or two behind.
        if ($at -is [DateTime]) { $Script:LastPollAt = $at.AddMilliseconds(-500) } else { $Script:LastPollAt = Get-Date }
        # never tick backwards by a hair after a refresh of the same timer
        if ($wasRunning -and $wasTask -eq $Script:TaskId -and $prevLive -ge 0) {
            $back = $prevLive - (Get-LiveElapsed)
            if ($back -gt 0 -and $back -lt 2) { $Script:LastPollAt = $Script:LastPollAt.AddSeconds(-$back) }
        }
        $Script:LastRunAt    = Get-Date
        # the task to resume is the last work: after a break the button must not
        # put the next morning on the break task
        if ($Script:TaskId -ne "none" -and -not (Test-IsBreak $Script:TaskName) -and
            ($Script:Cfg.LastTaskId -ne $Script:TaskId -or $Script:Cfg.LastTaskName -ne $Script:TaskName)) {
            $Script:Cfg.LastTaskId = $Script:TaskId
            $Script:Cfg.LastTaskName = $Script:TaskName
            Save-Config
        }
        # remember the break task, so focus sessions can switch to it for you
        if ($Script:TaskId -ne "none" -and (Test-IsBreak $Script:TaskName) -and $Script:Cfg.BreakTaskId -ne $Script:TaskId) {
            $Script:Cfg.BreakTaskId = $Script:TaskId
            $Script:Cfg.BreakTaskName = $Script:TaskName
            Save-Config
        }
    } else {
        if ($wasRunning) {
            Fold-RunningIntoRecords
            $Script:LastRunAt = Get-Date
            $Script:StoppedSince = Get-Date
            $Script:Cfg.LastStopAt = (Get-Date).ToString("o")
            Save-Config
        }
        $Script:IsRunning = $false
        $Script:TaskId = ""
        $Script:TaskName = ""
        $Script:TimerDate = ""
    }
    if ($wasRunning -ne $Script:IsRunning -or $wasTask -ne $Script:TaskId) {
        $Script:RecordsAt = [DateTime]::MinValue    # refetch today's entries soon
    }
}

function Request-Poll([switch]$Force) {
    if ($Script:PollBusy) { if ($Force) { $Script:PollAgain = $true }; return }
    if (-not $Force -and (Get-Date) -lt $Script:BackoffUntil) { return }
    if ([string]::IsNullOrWhiteSpace((Get-ApiKey))) { return }
    $Script:PollBusy = $true
    $Script:LastPollReq = Get-Date
    $reqs = @()
    if (-not $Script:UserId) { $reqs += @{ Name = "me"; Path = "/users/me" } }
    $reqs += @{ Name = "timer"; Path = "/timers/current" }
    $cr = Get-ClockRequest
    if ($cr) { $reqs += $cr }
    Invoke-Api -Requests $reqs -OnDone { param($m) On-Poll $m }
}

function On-Poll($m) {
    $Script:PollBusy = $false
    $me = $m["me"]
    if ($me -and $me.Ok -and $me.Data -and $me.Data.id) {
        $Script:UserId = $me.Data.id
        $Script:UserName = [string]$me.Data.name
        if ($Script:Cfg.ClockInOut -and $Script:ClockState -eq "") { $Script:PollAgain = $true }    # now it can ask for the clock too
    }
    $t = $m["timer"]
    if ($t) {
        if ($t.Ok) {
            $Script:LastError = ""
            Apply-TimerData $t.Data $t.At
            $Script:FirstPollDone = $true
            if ($m["clock"]) { On-Clock $m["clock"]; $m.Remove("clock") }   # clock state first: the resume checks it
            Check-LockResume
        } else {
            $err = "OFFLINE"
            if ($t.Code -eq 401 -or $t.Code -eq 403) { $err = "AUTH" }
            elseif ($t.Code -eq 429) { $err = "RATE" }
            if ($err -eq "AUTH" -and $Script:LastError -ne "AUTH") {
                Show-Balloon "Everhour key rejected" "Your API key no longer works. Click here to enter a new one." "key"
            }
            $Script:LastError = $err
        }
    }
    if ($m["clock"]) { On-Clock $m["clock"] }
    if ($Script:PollAgain) { $Script:PollAgain = $false; Request-Poll -Force }
    Check-IdleNudge
    Render
}

function Request-Records([switch]$WithWeek) {
    if (-not $Script:UserId -or $Script:RecBusy) { return }
    if ((Get-Date) -lt $Script:BackoffUntil) { return }
    $Script:RecBusy = $true
    $today = (Get-Date).ToString("yyyy-MM-dd")
    $Script:RecReqDate = $today
    $reqs = @(@{ Name = "today"; Path = "/users/$($Script:UserId)/time?from=$today&to=$today&limit=500" })
    if ($WithWeek -and $Script:Cfg.ShowWeekTotal) {
        $mon = (Get-WeekStart).ToString("yyyy-MM-dd")
        $reqs += @{ Name = "week"; Path = "/users/$($Script:UserId)/time?from=$mon&to=$today&limit=500" }
    }
    # and the timer right after them: if it was stopped somewhere else (phone,
    # website) its time is in the entries by now and must not be counted twice
    $reqs += @{ Name = "after"; Path = "/timers/current" }
    Invoke-Api -Requests $reqs -OnDone { param($m) On-Records $m }
}

function Sum-Records($data) {
    $by = @{}; $sum = 0
    foreach ($r in @($data)) {
        if ($null -eq $r) { continue }
        $sec = 0; try { $sec = [int]$r.time } catch { }
        $id = "none"; $name = "(no task)"
        if ($r.task -and $r.task.id) { $id = [string]$r.task.id; $name = [string]$r.task.name }
        if (-not $by.ContainsKey($id)) { $by[$id] = @{ Name = $name; Sec = 0 } }
        $by[$id].Sec += $sec
        $sum += $sec
    }
    return @{ By = $by; Sum = $sum }
}

function On-Records($m) {
    $Script:RecBusy = $false
    $Script:RecordsAt = Get-Date      # also on failure, so offline doesn't hammer the API
    $t = $m["today"]
    $a = $m["after"]
    if ($t -and $t.Ok -and $a -and $a.Ok -and $Script:FirstPollDone) { Apply-TimerData $a.Data $a.At }
    if ($t -and $t.Ok) {
        $s = Sum-Records $t.Data
        # the week is read less often: what changed today moves it along
        if (-not $m["week"] -and $Script:WeekLoaded -and $Script:RecordsLoaded -and $Script:RecordsDate -eq $Script:RecReqDate) {
            foreach ($id in @(@($s.By.Keys) + @($Script:TodayByTask.Keys) | Select-Object -Unique)) {
                $new = if ($s.By.ContainsKey($id)) { $s.By[$id].Sec } else { 0 }
                $d = $new - (Get-RecordedForTask $id)
                if (-not $Script:WeekByTask.ContainsKey($id)) { $Script:WeekByTask[$id] = @{ Name = $s.By[$id].Name; Sec = 0 } }
                $Script:WeekByTask[$id].Sec += $d
                $Script:WeekRecordsTotal += $d
            }
        }
        $Script:TodayByTask = $s.By
        $Script:TodayRecordsTotal = $s.Sum
        $Script:RecordsDate = $Script:RecReqDate
        $Script:RecordsLoaded = $true
    }
    $w = $m["week"]
    if ($w) {
        $Script:WeekAt = Get-Date
        if ($w.Ok) {
            $ws = Sum-Records $w.Data
            $Script:WeekRecordsTotal = $ws.Sum
            $Script:WeekByTask = $ws.By
            $Script:WeekLoaded = $true
            $Script:WeekDate = $Script:RecReqDate
        }
    }
    Render
}

# ===========================================================================
#  TIMER ACTIONS
# ===========================================================================
# -Only: the switch happens only if that task is still the running one - for
# switches the widget makes by itself, so it never undoes one of yours.
function Start-Timer([string]$TaskId, [string]$TaskName, [string]$Comment, [string]$DoneText = "Started", [string]$Only = "") {
    if (-not $TaskId -or $TaskId -eq "none") { return }
    if ($Script:ActionBusy) { Set-Toast "Busy - try again" 4 -IsError; return }
    if ($Script:LockResume) { $Script:LockResume = $null; Save-LockBreak $null }    # you chose a task yourself
    $Script:ActionBusy = $true
    $body = @{ task = $TaskId; userDate = (Get-Date).ToString("yyyy-MM-dd") }
    if (-not [string]::IsNullOrWhiteSpace($Comment)) { $body.comment = $Comment.Trim() }
    $Script:StartDoneText = $DoneText
    Set-Toast "Starting..." 20
    # Looks first: a task that is running already (an answer that got lost, a
    # start on the phone) isn't started a second time.
    Invoke-Api -Requests @(@{ Name = "now"; Path = "/timers/current" },
                           @{ Name = "start"; Path = "/timers"; Method = "Post"; Body = $body; Need = $true; Unless = $TaskId; Only = $Only }) -OnDone {
        param($m)
        $Script:ActionBusy = $false
        $r = $m["start"]
        $code = if ($r -and $r.Code -eq -1 -and $m["now"]) { $m["now"].Code } elseif ($r) { $r.Code } else { 0 }
        if ($r -and $r.Code -eq -2) {
            # changed in the meantime by you, somewhere else: that stays
            $Script:ResumeTry = $null; Save-LockBreak $null
            Set-Toast "" 0
        } elseif ($r -and $r.Ok) {
            if ($r.Data -and $r.Data.status -eq "active") { Apply-TimerData $r.Data $r.At }
            $Script:LastError = ""
            $Script:ClockAt = [DateTime]::MinValue    # Everhour may clock you in with the timer
            Play-Sound "start"
            Set-Toast $Script:StartDoneText 2
            Complete-Resume $true
        } elseif ($code -eq 401 -or $code -eq 403) {
            Set-Toast "Key rejected" 5 -IsError
            Complete-Resume $false
        } else {
            Set-Toast "Couldn't start the timer" 5 -IsError
            Complete-Resume $false
        }
        Request-Poll -Force
    }
}

function Stop-Timer {
    if ($Script:ActionBusy) { return }
    $Script:ActionBusy = $true
    Set-Toast "Stopping..." 20
    Invoke-Api -Requests @(@{ Name = "stop"; Path = "/timers/current"; Method = "Delete" }) -OnDone {
        param($m)
        $Script:ActionBusy = $false
        $r = $m["stop"]
        if ($r -and $r.Ok) {
            Apply-TimerData $null $r.At
            if ($Script:FocusPhase -eq "focus") { $Script:FocusPhase = "" }    # stopping ends the focus session
            Play-Sound "stop"
            Set-Toast "Timer stopped" 2
        } else {
            Set-Toast "Couldn't stop the timer" 5 -IsError
        }
        Request-Poll -Force
    }
}

function Resume-LastTask {
    if ($Script:Cfg.LastTaskId) { Start-Timer $Script:Cfg.LastTaskId $Script:Cfg.LastTaskName "" }
    else { Show-TaskPicker }
}

function Toggle-Timer {
    if ($Script:LastError -eq "AUTH") { Change-ApiKey | Out-Null; return }
    # nothing known yet: a timer may be running already, started somewhere else
    if (-not $Script:FirstPollDone) { Set-Toast "Still connecting, try again" 3; Request-Poll -Force; return }
    if ($Script:IsRunning) { Stop-Timer }
    elseif ((Get-Mode) -eq "clockedout") { Clock-In }
    else { Resume-LastTask }
}

