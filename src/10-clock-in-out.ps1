# ===========================================================================
#  CLOCK IN / CLOCK OUT  (Everhour timecards)
#  Clocked out, the widget rests: nothing counts and nothing turns red. It
#  starts counting again from the moment you clock in - from the widget or
#  in Everhour itself (the state is re-read with every refresh).
#  ClockState: "" not known yet, "in", "out", "na" (not available to you)
# ===========================================================================
$Script:ClockState = ""
$Script:ClockUsed  = $false       # this account keeps timecards at all
$Script:ClockInAt  = $null
$Script:ClockOutAt = $null
$Script:ClockAt    = [DateTime]::MinValue
$Script:ClockBusy  = $false

function Test-ClockOn { return ([bool]$Script:Cfg.ClockInOut -and $Script:ClockState -in @("in", "out")) }

function Get-ClockRequest {
    if (-not $Script:Cfg.ClockInOut -or -not $Script:UserId) { return $null }
    $age = ((Get-Date) - $Script:ClockAt).TotalSeconds
    $due = if ($Script:ClockState -eq "na") { 1800 } else { 15 }
    if ($age -lt $due) { return $null }
    $Script:ClockAt = Get-Date
    # a week back, until we know this account uses timecards at all; then today
    $back = if ($Script:ClockUsed) { 0 } else { -7 }
    $from = (Get-Date).AddDays($back).ToString("yyyy-MM-dd"); $to = (Get-Date).ToString("yyyy-MM-dd")
    return @{ Name = "clock"; Path = "/users/$($Script:UserId)/timecards?from=$from&to=$to" }
}

function Read-ClockTime([string]$s, [DateTime]$day) {
    if ([string]::IsNullOrWhiteSpace($s)) { return $null }
    $ts = Parse-HHmm $s
    if ($ts) { return $day.Date.Add($ts) }
    try { return [DateTime]::Parse($s, [Globalization.CultureInfo]::InvariantCulture) } catch { return $null }
}

# One timecard -> in/out, when you clocked in (the latest time) and out.
function Apply-Timecard($tc) {
    $today = (Get-Date).Date
    $state = "out"; $inAt = $null; $outAt = $null
    if ($tc) {
        $inAt  = Read-ClockTime ([string]$tc.clockIn) $today
        $outAt = Read-ClockTime ([string]$tc.clockOut) $today
        if ($inAt -and -not $outAt) { $state = "in" }
        # clocking in again later in the day: the history has the latest one
        foreach ($h in @($tc.history)) {
            if (-not $h -or $h.previousTime) { continue }      # skips edits of a time
            $hAt = Read-ClockTime ([string]$h.time) $today
            if ([string]$h.action -eq "clock-in") { $state = "in"; if ($hAt) { $inAt = $hAt } }
            elseif ([string]$h.action -eq "clock-out") { $state = "out"; if ($hAt) { $outAt = $hAt } }
        }
        if ($state -eq "in" -and $outAt -and $inAt -and $outAt -gt $inAt) { $state = "out" }
    }
    $was = $Script:ClockState
    $Script:ClockState = $state
    $Script:ClockInAt = $inAt; $Script:ClockOutAt = $outAt
    if ($was -eq "out" -and $state -eq "in" -and -not $Script:IsRunning) {
        # clocked in somewhere else: count the time off from now, not from yesterday
        $Script:StoppedSince = Get-Date
    }
}

function On-Clock($r) {
    if (-not $r) { return }
    if (-not $r.Ok) {
        if ($r.Code -in @(402, 403, 404)) { $Script:ClockState = "na" }
        return
    }
    $cards = @($r.Data | Where-Object { $_ })
    if (@($cards | Where-Object { $_.clockIn -or $_.history }).Count -gt 0) { $Script:ClockUsed = $true }
    $todayStr = (Get-Date).ToString("yyyy-MM-dd")
    $tc = $cards | Where-Object { [string]$_.date -eq $todayStr } | Select-Object -Last 1
    Apply-Timecard $tc
    Render
}

function Clock-In {
    if ($Script:ClockBusy -or -not $Script:UserId) { return }
    $Script:ClockBusy = $true
    Set-Toast "Clocking in..." 20
    Invoke-Api -Requests @(@{ Name = "cin"; Path = "/users/$($Script:UserId)/timecards/clock-in"; Method = "Post"; Body = @{ userDate = (Get-Date).ToString("yyyy-MM-dd") } }) -OnDone {
        param($m)
        $Script:ClockBusy = $false
        $r = $m["cin"]
        if ($r -and $r.Ok) {
            $Script:ClockUsed = $true
            if ($r.Data -and ($r.Data.clockIn -or $r.Data.history)) { Apply-Timecard $r.Data }
            if ($Script:ClockState -ne "in") { $Script:ClockState = "in"; $Script:ClockInAt = Get-Date }
            if (-not $Script:IsRunning) { $Script:StoppedSince = Get-Date }
            Play-Sound "start"
            Set-Toast "Clocked in" 3
        } else {
            Set-Toast (Get-ClockError $r "in") 5 -IsError
        }
        $Script:ClockAt = [DateTime]::MinValue
        Request-Poll -Force
    }
}

function Clock-Out {
    if ($Script:ClockBusy -or -not $Script:UserId) { return }
    if ($Script:IsRunning) {
        if (-not (Show-Message "Clock out?" "This stops '$($Script:TaskName)' and clocks you out for the day." "Clock out" "Cancel")) { return }
    }
    $Script:ClockBusy = $true
    Set-Toast "Clocking out..." 20
    $reqs = @()
    if ($Script:IsRunning) { $reqs += @{ Name = "stop"; Path = "/timers/current"; Method = "Delete" } }
    # not clocked out while the timer still runs: its time would go on counting
    $reqs += @{ Name = "cout"; Path = "/users/$($Script:UserId)/timecards/clock-out"; Method = "Post"; Need = $true }
    Invoke-Api -Requests $reqs -OnDone {
        param($m)
        $Script:ClockBusy = $false
        if ($m["stop"] -and $m["stop"].Ok) { Apply-TimerData $null $m["stop"].At; $Script:FocusPhase = "" }
        $r = $m["cout"]
        if ($r -and $r.Ok) {
            if ($r.Data -and ($r.Data.clockIn -or $r.Data.history)) { Apply-Timecard $r.Data }
            if ($Script:ClockState -ne "out") { $Script:ClockState = "out"; $Script:ClockOutAt = Get-Date }
            Play-Sound "stop"
            Set-Toast "Clocked out" 3
        } elseif ($m["stop"] -and -not $m["stop"].Ok) {
            Set-Toast "Timer didn't stop - try again" 6 -IsError
        } else {
            Set-Toast (Get-ClockError $r "out") 5 -IsError
        }
        $Script:ClockAt = [DateTime]::MinValue
        Request-Poll -Force
    }
}

function Get-ClockError($r, [string]$what) {
    if (-not $r -or $r.Code -eq 0) { return "No connection - try again" }
    if ($r.Code -in @(401, 403)) { return "Not allowed to clock $what" }
    return "Couldn't clock $what ($($r.Code))"
}

function Toggle-Clock { if ($Script:ClockState -eq "in") { Clock-Out } else { Clock-In } }

