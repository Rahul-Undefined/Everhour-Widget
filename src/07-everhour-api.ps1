# ===========================================================================
#  BACKGROUND API ENGINE
#  Every Everhour call runs on a background runspace, so a slow network can
#  never freeze the widget. A UI timer collects finished calls and hands the
#  results to a callback on the UI thread.
# ===========================================================================
$Script:Pool = [runspacefactory]::CreateRunspacePool(1, 4)
$Script:Pool.Open()
$Script:Jobs = New-Object System.Collections.ArrayList

$Script:ApiWorker = {
    param($Base, $Key, $Requests)
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch { }
    # A request can depend on the ones before it in the same batch:
    #   Need    only sent if the one before it worked
    #   Only    only sent while this task is the running one ("none": no task)
    #   Unless  not sent, but fine, when this task is running already
    # Only and Unless go by a GET /timers/current earlier in the batch.
    $now = $null; $nowId = ""; $nowAt = $null; $failed = $false
    foreach ($rq in $Requests) {
        $res = [pscustomobject]@{ Name = $rq.Name; Ok = $false; Code = 0; Data = $null; Error = ""; At = $null; Wait = 0; Skipped = $false }
        if ($rq.Need -and $failed) { $res.Code = -1; $res.Error = "not sent"; $res; continue }
        if ($rq.Unless -and $nowId -eq $rq.Unless) { $res.Ok = $true; $res.Code = 200; $res.Data = $now; $res.At = $nowAt; $res.Skipped = $true; $res; continue }
        if ($rq.Only -and $nowId -ne $rq.Only) { $res.Code = -2; $res.Data = $now; $res.At = $nowAt; $res.Error = "the timer changed"; $failed = $true; $res; continue }
        if ($rq.Pause) { Start-Sleep -Seconds $rq.Pause }
        $t0 = [DateTime]::Now
        try {
            # no redirects: the key must never travel to another address
            $p = @{ Uri = $Base + $rq.Path; Headers = @{ "X-Api-Key" = $Key }; Method = $rq.Method; TimeoutSec = 20; UseBasicParsing = $true; MaximumRedirection = 0; ErrorAction = "Stop" }
            # Everhour answers 415 to a POST/PUT without a JSON body (clock-out
            # has nothing to send), so those always carry one, even if empty
            $body = $rq.Body
            if (-not $body -and $rq.Method -in @("Post", "Put")) { $body = "{}" }
            if ($body) {
                $p.Body = [Text.Encoding]::UTF8.GetBytes($body)
                $p.ContentType = "application/json; charset=utf-8"
            }
            $resp = Invoke-WebRequest @p
            $res.Code = [int]$resp.StatusCode
            if ($res.Code -ge 300) { throw "unexpected redirect ($($res.Code))" }
            # Everhour's answers name no text encoding, and PowerShell would then
            # read them as Latin-1 and garble names and notes; they are UTF-8
            $txt = ""
            if ($resp.RawContentStream) { $txt = [Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray()) }
            if ($txt.Trim()) { $res.Data = $txt | ConvertFrom-Json }
            $res.Ok = $true
        } catch {
            if ($_.Exception.Response) {
                try { $res.Code = [int]$_.Exception.Response.StatusCode } catch { }
                try { $res.Wait = [int]$_.Exception.Response.Headers["Retry-After"] } catch { }
            }
            $res.Error = $_.Exception.Message
        }
        # the server read its clock about half-way through the round trip
        $res.At = $t0.AddTicks([long](([DateTime]::Now - $t0).Ticks / 2))
        $failed = -not $res.Ok
        if ($rq.Path -eq "/timers/current" -and $rq.Method -eq "Get" -and $res.Ok) {
            $now = $res.Data; $nowAt = $res.At
            $nowId = if (-not $now -or $now.status -ne "active") { "" } elseif ($now.task -and $now.task.id) { [string]$now.task.id } else { "none" }
        }
        $res
    }
}.ToString()

function Invoke-Api {
    param([object[]]$Requests, [scriptblock]$OnDone, [string]$Key)
    if (-not $Key) { $Key = Get-ApiKey }
    $reqs = @(foreach ($r in $Requests) {
        $method = "Get"; if ($r.Method) { $method = $r.Method }
        $body = $null; if ($null -ne $r.Body) { $body = $r.Body | ConvertTo-Json -Depth 5 -Compress }
        @{ Name = $r.Name; Path = $r.Path; Method = $method; Body = $body; Need = $r.Need; Only = $r.Only; Unless = $r.Unless; Pause = $r.Pause }
    })
    $ps = [powershell]::Create()
    $ps.RunspacePool = $Script:Pool
    [void]$ps.AddScript($Script:ApiWorker).AddArgument($ApiBase).AddArgument($Key).AddArgument($reqs)
    $handle = $ps.BeginInvoke()
    [void]$Script:Jobs.Add([pscustomobject]@{ PS = $ps; Handle = $handle; OnDone = $OnDone })
}

$Script:BackoffUntil = [DateTime]::MinValue
$Script:SlowUntil    = [DateTime]::MinValue

$Script:FailRun      = 0          # polls failed in a row: ask less often until one works
$Script:FailLogged   = @{}        # the same failure is logged once in ten minutes

function Note-ApiResult($r) {
    if ($r.Name -eq "timer") { if ($r.Ok) { $Script:FailRun = 0 } else { $Script:FailRun++ } }
    if ($r.Ok -or $r.Code -lt 0) { return }      # below zero: never sent
    if ($r.Code -eq 429) {
        # Back off in memory only, for as long as Everhour asks. v3 wrote a
        # slower refresh into the config and never undid it.
        $Script:BackoffUntil = (Get-Date).AddSeconds([Math]::Max(30, [Math]::Min(600, [int]$r.Wait)))
        $Script:SlowUntil    = (Get-Date).AddMinutes(10)
    }
    if ($r.Code -eq 401 -or $r.Code -eq 403) { return }
    $k = "$($r.Name)|$($r.Code)"
    if ($Script:FailLogged[$k] -and ((Get-Date) - $Script:FailLogged[$k]).TotalMinutes -lt 10) { return }
    $Script:FailLogged[$k] = Get-Date
    Write-Log "API $($r.Name) failed ($($r.Code)): $($r.Error)$(if ($r.Code -eq 429) { ' - slowing down for 10 minutes' })"
}

# Seconds between two looks at the timer. Longer while the screen is locked
# and after failures, and never quite the same on two PCs.
$Script:PollJitter = Get-Random -Minimum 0.9 -Maximum 1.1
function Get-PollInterval {
    $n = [double]$Script:Cfg.RefreshSeconds
    if ((Get-Date) -lt $Script:SlowUntil) { $n = [Math]::Max($n, 60) }
    if ($Script:ScreenLocked -and -not $Script:LockBreak) { $n = [Math]::Max($n, 60) }
    if ($Script:FailRun -ge 3) { $n = [Math]::Max($n, [Math]::Min(60, $n * [Math]::Pow(2, $Script:FailRun - 2))) }
    return $n * $Script:PollJitter
}

# What the widget is busy with, for the log if it ever gets stuck there.
function Set-Doing([string]$what) { if ($Script:HasWinApi) { [EhPulse]::Doing = $what } }

function Pump-Jobs {
    for ($i = $Script:Jobs.Count - 1; $i -ge 0; $i--) {
        $j = $Script:Jobs[$i]
        if (-not $j.Handle.IsCompleted) { continue }
        $Script:Jobs.RemoveAt($i)
        $results = @()
        try { $results = @($j.PS.EndInvoke($j.Handle)) } catch { Write-Log "Worker failed: $($_.Exception.Message)" }
        try { $j.PS.Dispose() } catch { }
        $map = @{}
        foreach ($r in $results) { if ($r) { $map[[string]$r.Name] = $r; Note-ApiResult $r } }
        if ($j.OnDone) {
            Set-Doing "an answer from Everhour: $($map.Keys -join ', ')"
            try { & $j.OnDone $map } catch { Write-Log "Callback failed: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)" }
        }
    }
}

# Runs inside every message loop, including open dialogs.
$Script:JobTimer = New-Object System.Windows.Forms.Timer
$Script:JobTimer.Interval = 120
$Script:JobTimer.Add_Tick({ if ($Script:HasWinApi) { [EhPulse]::Beat() }; Pump-Jobs })
$Script:JobTimer.Start()

