# ===========================================================================
#  STATE
# ===========================================================================
$Script:UserId        = $null
$Script:UserName      = ""
$Script:IsRunning     = $false
$Script:TaskId        = ""
$Script:TaskName      = ""
$Script:BaseDuration  = 0
$Script:TimerToday    = 0
$Script:TimerDate     = ""          # the day Everhour saves the running timer to
$Script:TimerDataAt   = [DateTime]::MinValue
$Script:LastPollAt    = Get-Date
$Script:LastPollReq   = [DateTime]::MinValue
$Script:LastRunAt     = Get-Date
$Script:NudgedAt      = [DateTime]::MinValue
$Script:LastError     = ""          # "", AUTH, RATE, OFFLINE
$Script:FirstPollDone = $false
$Script:PollBusy      = $false
$Script:PollAgain     = $false
$Script:ActionBusy    = $false
$Script:RecBusy       = $false
$Script:RecordsAt     = [DateTime]::MinValue
$Script:RecordsDate   = ""
$Script:RecordsLoaded = $false
$Script:TodayByTask   = @{}
$Script:TodayRecordsTotal = 0
$Script:WeekRecordsTotal  = 0
$Script:WeekLoaded    = $false
$Script:WeekAt        = [DateTime]::MinValue
$Script:WeekDate      = ""
$Script:Toast         = ""
$Script:ToastUntil    = [DateTime]::MinValue
$Script:ToastIsError  = $false
$Script:Clock         = [Diagnostics.Stopwatch]::StartNew()
$Script:OpenGroup     = "today"     # which list is open: today, week or none
$Script:ListScroll    = 0

# When did the timer stop? Remembered across restarts so "off for 0:42" is right.
$Script:StoppedSince = Get-Date
try {
    if ($Script:Cfg.LastStopAt) {
        $ls = [DateTime]::Parse([string]$Script:Cfg.LastStopAt, [Globalization.CultureInfo]::InvariantCulture)
        if (((Get-Date) - $ls).TotalHours -lt 20) { $Script:StoppedSince = $ls }
    }
} catch { }

function Set-Toast([string]$text, [int]$seconds = 3, [switch]$IsError) {
    $Script:Toast = $text
    $Script:ToastUntil = (Get-Date).AddSeconds($seconds)
    $Script:ToastIsError = [bool]$IsError
    Render
}

# ===========================================================================
#  FORMATTING
# ===========================================================================
function Format-HMS([double]$sec) {
    if ($sec -lt 0) { $sec = 0 }
    $ts = [TimeSpan]::FromSeconds([int]$sec)
    $h = [int][Math]::Floor($ts.TotalHours)   # v3 used [int], which rounds 0:40 up to 1:40
    if ($Script:Cfg.ShowSeconds) { return "{0:D2}:{1:D2}:{2:D2}" -f $h, $ts.Minutes, $ts.Seconds }
    return "{0:D2}:{1:D2}" -f $h, $ts.Minutes
}
function Format-Short([double]$sec) {
    if ($sec -lt 0) { $sec = 0 }
    $ts = [TimeSpan]::FromSeconds([int]$sec)
    $h = [int][Math]::Floor($ts.TotalHours)
    if ($h -gt 0) { return "{0}h {1:D2}m" -f $h, $ts.Minutes }
    return "{0}m" -f $ts.Minutes
}
function Format-Target([double]$hours) {
    return ("{0:0.#}h" -f $hours)
}
function Format-Day([string]$isoDate) {
    try {
        $d = [DateTime]::ParseExact($isoDate, "yyyy-MM-dd", $null)
        $diff = ((Get-Date).Date - $d.Date).Days
        if ($diff -eq 0) { return "Today" }
        if ($diff -eq 1) { return "Yesterday" }
        if ($diff -lt 7) { return $d.ToString("dddd") }
        return $d.ToString("ddd d MMM")
    } catch { return "" }
}

# ===========================================================================
#  TIME MATHS
#  Saved time entries don't move while a timer runs, so the running task's
#  share comes from the timer (timer.today, which counts the current run).
#  Taking the larger of the two keeps it right either way.
# ===========================================================================
function Get-LiveElapsed {
    if (-not $Script:IsRunning) { return 0 }
    return $Script:BaseDuration + ((Get-Date) - $Script:LastPollAt).TotalSeconds
}
# The running task's whole day = what it had before this session + the
# session. Checked against the live API: timer.today and the saved entries
# both leave the running session out (today=0, no entries, while a 23-min
# session ran), so the two are added - not max()ed, which made a task you
# came back to restart from 0:00 while Everhour kept the full day.
# Everhour saves a run to the day it was started on, all of it. Past midnight
# it is still yesterday's: it isn't part of today's totals.
function Test-RunIsToday { return (-not $Script:TimerDate -or $Script:TimerDate -eq (Get-Date).ToString("yyyy-MM-dd")) }
function Test-RunIsThisWeek { return (-not $Script:TimerDate -or [string]::CompareOrdinal($Script:TimerDate, (Get-WeekStart).ToString("yyyy-MM-dd")) -ge 0) }
function Get-TaskEarlier {
    if (-not $Script:IsRunning -or -not (Test-RunIsToday)) { return 0 }
    return [Math]::Max([double]$Script:TimerToday, (Get-RecordedForTask $Script:TaskId))
}
function Get-LiveTaskToday {
    if (-not $Script:IsRunning) { return 0 }
    return (Get-TaskEarlier) + (Get-LiveElapsed)
}
function Get-RecordedForTask([string]$id) {
    if ($id -and $Script:TodayByTask.ContainsKey($id)) { return [double]$Script:TodayByTask[$id].Sec }
    return 0
}
function Get-TodayTotal {
    $rec = [double]$Script:TodayRecordsTotal
    if (-not $Script:IsRunning -or -not (Test-RunIsToday)) { return $rec }
    $recTask = Get-RecordedForTask $Script:TaskId
    return ($rec - $recTask) + [Math]::Max($recTask, (Get-LiveTaskToday))
}
# What the run going on adds to this week's saved entries.
function Get-RunForWeek {
    if (Test-RunIsToday) { return [Math]::Max(0, (Get-LiveTaskToday) - (Get-RecordedForTask $Script:TaskId)) }
    if (Test-RunIsThisWeek) { return (Get-LiveElapsed) }
    return 0
}
function Get-WeekTotal {
    if (-not $Script:WeekLoaded) { return -1 }
    $w = [double]$Script:WeekRecordsTotal
    if ($Script:IsRunning) { $w += (Get-RunForWeek) }
    return $w
}
function Get-BreakdownRows {
    $rows = @{}
    foreach ($k in $Script:TodayByTask.Keys) {
        $v = $Script:TodayByTask[$k]
        $rows[$k] = [pscustomobject]@{ Id = $k; Name = $v.Name; Sec = [double]$v.Sec; Running = $false }
    }
    if ($Script:IsRunning -and (Test-RunIsToday)) {
        $live = Get-LiveTaskToday
        if ($rows.ContainsKey($Script:TaskId)) {
            $rows[$Script:TaskId].Sec = [Math]::Max($rows[$Script:TaskId].Sec, $live)
            $rows[$Script:TaskId].Running = $true
        } else {
            $rows[$Script:TaskId] = [pscustomobject]@{ Id = $Script:TaskId; Name = $Script:TaskName; Sec = $live; Running = $true }
        }
    }
    return @($rows.Values | Where-Object { $_.Sec -gt 0 } | Sort-Object -Property Sec -Descending)
}

# This week, task by task (the running task counts its live time).
$Script:WeekByTask = @{}
function Get-WeekRows {
    $rows = @{}
    foreach ($k in $Script:WeekByTask.Keys) {
        $v = $Script:WeekByTask[$k]
        $rows[$k] = [pscustomobject]@{ Id = $k; Name = $v.Name; Sec = [double]$v.Sec; Running = $false }
    }
    if ($Script:IsRunning) {
        $extra = Get-RunForWeek
        if ($rows.ContainsKey($Script:TaskId)) { $rows[$Script:TaskId].Sec += $extra; $rows[$Script:TaskId].Running = $true }
        else { $rows[$Script:TaskId] = [pscustomobject]@{ Id = $Script:TaskId; Name = $Script:TaskName; Sec = $extra; Running = $true } }
    }
    return @($rows.Values | Where-Object { $_.Sec -gt 0 } | Sort-Object -Property Sec -Descending)
}

# Double-click a task in the list to start it again.
function Start-TaskById([string]$id, [string]$name) {
    if (-not $id -or $id -eq "none") { return }
    if ($Script:IsRunning -and $Script:TaskId -eq $id) { Set-Toast "Already running" 2; return }
    if ($Script:IsRunning -and $Script:Cfg.ConfirmSwitch) {
        if (-not (Show-Message "Switch task?" "Stop '$($Script:TaskName)' and start '$name'?" "Switch" "Cancel")) { return }
    }
    Start-Timer $id $name ""
}
function Get-WeekStart {
    $d = (Get-Date).Date
    $off = (([int]$d.DayOfWeek) + 6) % 7    # Monday-based week
    return $d.AddDays(-$off)
}

# ---- breaks: the task with exactly the break task's name. Capitals, spaces
#      and dashes don't matter ("Break Time", "break-time"), any other word does:
#      "Cost breakdown" and "Break Time report" are work. ----
function Get-PlainName([string]$s) { return ([regex]::Replace($s, '[\s\-_\u2010-\u2015]+', '')).ToLowerInvariant() }
function Test-IsBreak([string]$name) {
    if ([string]::IsNullOrWhiteSpace($name)) { return $false }
    $n = Get-PlainName $name
    foreach ($w in (([string]$Script:Cfg.BreakKeywords) -split ",")) {
        $w = Get-PlainName $w
        if ($w -and $n -eq $w) { return $true }
    }
    return $false
}
# Forgets a task that was taken for the break task by its old name rule, or
# after the name was changed. The right one is looked up again.
function Repair-BreakTask {
    if (($Script:Cfg.BreakTaskId -or $Script:Cfg.BreakTaskName) -and -not (Test-IsBreak ([string]$Script:Cfg.BreakTaskName))) {
        $Script:Cfg.BreakTaskId = ""; $Script:Cfg.BreakTaskName = ""
    }
    if (Test-IsBreak ([string]$Script:Cfg.LastTaskName)) { $Script:Cfg.LastTaskId = ""; $Script:Cfg.LastTaskName = "" }
    $Script:BreakFindAt = [DateTime]::MinValue
}
Repair-BreakTask
function Get-BreakTotal {
    $sum = 0.0
    foreach ($r in (Get-BreakdownRows)) { if (Test-IsBreak $r.Name) { $sum += $r.Sec } }
    return $sum
}

# When a timer stops, count its run into today's entries straight away, so
# the total doesn't dip until the next refresh.
function Fold-RunningIntoRecords {
    if (-not $Script:RecordsLoaded -or -not $Script:TaskId) { return }
    if (-not (Test-RunIsToday)) { $Script:WeekAt = [DateTime]::MinValue; return }     # yesterday's: read it back instead
    $live = Get-LiveTaskToday
    if (-not $Script:TodayByTask.ContainsKey($Script:TaskId)) {
        $Script:TodayByTask[$Script:TaskId] = @{ Name = $Script:TaskName; Sec = 0 }
    }
    $e = $Script:TodayByTask[$Script:TaskId]
    $diff = [Math]::Max(0, $live - $e.Sec)
    $e.Sec += $diff
    $Script:TodayRecordsTotal += $diff
    if ($Script:WeekLoaded) {
        $Script:WeekRecordsTotal += $diff
        if (-not $Script:WeekByTask.ContainsKey($Script:TaskId)) { $Script:WeekByTask[$Script:TaskId] = @{ Name = $Script:TaskName; Sec = 0 } }
        $Script:WeekByTask[$Script:TaskId].Sec += $diff
    }
}

