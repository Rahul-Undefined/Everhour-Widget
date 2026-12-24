# ===========================================================================
#  DIAGNOSTICS / AUTOSTART TEST
#  These run before the single-instance lock, because the widget may already
#  be running and holding it.
# ===========================================================================
if ($StopOthers) {
    $procs = Get-WidgetProcesses
    if ($procs.Count -eq 0) { Write-Host "No widget was running." }
    foreach ($p in $procs) {
        try { Stop-Process -Id $p.ProcessId -Force; Write-Host "Stopped widget (PID $($p.ProcessId))." } catch { }
    }
    exit
}

if ($Diagnose) {
    Write-Host ""
    Write-Host "==== EVERHOUR WIDGET v$($Script:Version) - DIAGNOSTICS ====" -ForegroundColor Cyan
    Write-Host ""

    Write-Host "[1] Environment" -ForegroundColor Yellow
    Write-Host "    PowerShell   : $($PSVersionTable.PSVersion)"
    Write-Host "    Language mode: $($ExecutionContext.SessionState.LanguageMode)"
    if ($ExecutionContext.SessionState.LanguageMode -ne "FullLanguage") {
        Write-Host "    ** This PC restricts PowerShell. The widget cannot run here. **" -ForegroundColor Red
    }
    Write-Host "    Win32 helpers: $(if ($Script:HasWinApi) { 'OK' } else { 'NOT AVAILABLE (basic look only)' })"
    Write-Host "    Fonts loaded : $($Script:FontNames.Count) bundled"
    Write-Host "    Display scale: $([int]($Script:Scale * 100))%"
    Write-Host "    Script path  : $ScriptPath"
    Write-Host ""

    Write-Host "[2] Will it start when Windows starts?" -ForegroundColor Yellow
    $ok = $true
    $runVal = (Get-ItemProperty $RunKey -Name $AutoName -ErrorAction SilentlyContinue).$AutoName
    $task = Get-ScheduledTask -TaskName $AutoName -ErrorAction SilentlyContinue
    if (-not $runVal -and -not $task) {
        Write-Host "    NO - no startup entry found." -ForegroundColor Red
        Write-Host "    Fix: start the widget once, or turn it on in Settings."
        $ok = $false
    } else {
        Write-Host "    Run key      : $(if ($runVal) { 'FOUND - ' + $runVal } else { 'missing' })"
        Write-Host "    Logon task   : $(if ($task) { 'FOUND (' + $task.State + ')' } else { 'missing (the Run key is enough)' })"
        $ap = (Get-ItemProperty $AppPathKey -ErrorAction SilentlyContinue).'(default)'
        Write-Host "    Win+R Everhour: $(if ($ap) { 'registered' } else { 'not registered' })"

        if ($runVal -and $runVal -match '\.vbs') { Write-Host "    ** Old launcher. Start the widget once to update it. **" -ForegroundColor Yellow }
        $m = [regex]::Match([string]$(if ($runVal) { $runVal } else { $task.Actions[0].Arguments }), '-File\s+"([^"]+)"')
        if ($m.Success) {
            $target = $m.Groups[1].Value
            Write-Host "      starts: $target"
            if (Test-Path $target) {
                Write-Host "      that file exists: YES"
                if ($target -ne $ScriptPath) {
                    Write-Host "    ** Starts a DIFFERENT copy than the one you just ran. **" -ForegroundColor Yellow
                    Write-Host "       Start the widget from the copy you want and this corrects itself."
                }
            } else {
                Write-Host "      that file exists: NO - startup is broken" -ForegroundColor Red
                Write-Host "       Fix: run 'Install Everhour Widget.cmd' again."
                $ok = $false
            }
        }
    }
    Write-Host ""
    if ($ok) { Write-Host "    VERDICT: autostart is correctly configured." -ForegroundColor Green }
    else     { Write-Host "    VERDICT: autostart will NOT work - see above." -ForegroundColor Red }
    Write-Host ""

    Write-Host "[3] Running right now?" -ForegroundColor Yellow
    $procs = Get-WidgetProcesses
    if ($procs.Count -eq 0) { Write-Host "    Not running." }
    elseif ($procs.Count -eq 1) { Write-Host "    Running (1 copy, correct)." -ForegroundColor Green }
    else { Write-Host "    Running $($procs.Count) copies - that's a duplicate." -ForegroundColor Yellow }
    Write-Host ""

    Write-Host "[4] Everhour connection" -ForegroundColor Yellow
    $key = Get-ApiKey
    if ([string]::IsNullOrWhiteSpace($key)) {
        Write-Host "    No API key saved yet."
    } else {
        Write-Host "    Key storage: $(if ($Script:Cfg.ApiKeyProtected) { 'encrypted (Windows DPAPI)' } else { 'plain text' })"
        $hdr = @{ "X-Api-Key" = $key }
        try {
            $me = Invoke-RestMethod -Uri "$ApiBase/users/me" -Headers $hdr -TimeoutSec 20 -MaximumRedirection 0
            Write-Host "    Key works. Signed in as: $($me.name)" -ForegroundColor Green

            # Numbers behind "today" - lets us check the widget adds them up the
            # same way Everhour does.
            $t = Invoke-RestMethod -Uri "$ApiBase/timers/current" -Headers $hdr -TimeoutSec 20 -MaximumRedirection 0
            $d = (Get-Date).ToString("yyyy-MM-dd")
            $recs = @(Invoke-RestMethod -Uri "$ApiBase/users/$($me.id)/time?from=$d&to=$d&limit=500" -Headers $hdr -TimeoutSec 20 -MaximumRedirection 0)
            $sum = 0; $forTask = 0
            foreach ($r in $recs) {
                if ($null -eq $r) { continue }
                $sum += [int]$r.time
                if ($t.task -and $r.task -and $r.task.id -eq $t.task.id) { $forTask += [int]$r.time }
            }
            Write-Host "    Timer status : $($t.status)"
            if ($t.status -eq "active") {
                Write-Host "      timer.duration = $($t.duration)s   timer.today = $($t.today)s"
                Write-Host "      saved time on this task today = $($forTask)s"
            }
            Write-Host "    Saved time entries today: $(@($recs | Where-Object { $_ }).Count), total $($sum)s"
        } catch {
            $code = $null
            if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
            if ($code -eq 401 -or $code -eq 403) {
                Write-Host "    Key REJECTED by Everhour (HTTP $code). Re-enter it in Settings." -ForegroundColor Red
            } else {
                Write-Host "    Could not reach Everhour: $($_.Exception.Message)" -ForegroundColor Red
            }
        }
    }
    Write-Host ""

    Write-Host "[5] Recent errors" -ForegroundColor Yellow
    if (Test-Path $LogPath) { Get-Content $LogPath -Tail 15 | ForEach-Object { "    $_" } }
    else { Write-Host "    None logged." }
    Write-Host ""
    exit
}

if ($TestAutostart) {
    Write-Host ""
    Write-Host "==== TESTING THE REAL STARTUP PATH ====" -ForegroundColor Cyan
    Write-Host "This runs the exact command Windows runs at login, so you don't"
    Write-Host "have to reboot to find out whether it works."
    Write-Host ""

    $runVal = (Get-ItemProperty $RunKey -Name $AutoName -ErrorAction SilentlyContinue).$AutoName
    if (-not $runVal) {
        Write-Host "FAIL: there is no startup entry to test." -ForegroundColor Red
        Write-Host "Start the widget once first." ; Write-Host ""
        exit
    }
    $rm = [regex]::Match([string]$runVal, '^"([^"]+)"\s*(.*)$')
    $tgt = $rm.Groups[1].Value; $arg = $rm.Groups[2].Value
    Write-Host "Windows will run:  $tgt $arg"
    Write-Host ""

    Write-Host "Closing any widget that's already open..."
    foreach ($p in (Get-WidgetProcesses)) { try { Stop-Process -Id $p.ProcessId -Force } catch { } }
    Start-Sleep -Seconds 3

    $before = (Get-WidgetProcesses).Count
    Write-Host "Widgets running now: $before  (should be 0)"
    Write-Host ""
    Write-Host "Launching it the way Windows would..."
    try { Start-Process -FilePath $tgt -ArgumentList $arg }
    catch { Write-Host "FAIL: could not launch - $($_.Exception.Message)" -ForegroundColor Red; Write-Host ""; exit }

    for ($i = 1; $i -le 10; $i++) {
        Start-Sleep -Seconds 1
        if ((Get-WidgetProcesses).Count -gt 0) { break }
    }
    Start-Sleep -Seconds 2
    $after = (Get-WidgetProcesses).Count

    Write-Host ""
    if ($after -gt 0) {
        Write-Host "PASS - the widget started from the startup entry." -ForegroundColor Green
        Write-Host "It will do exactly this when you power on. The widget should"
        Write-Host "be visible on your desktop now."
    } else {
        Write-Host "FAIL - nothing started." -ForegroundColor Red
        Write-Host "Run Troubleshoot.bat and send the output."
    }
    Write-Host ""
    exit
}

# Only one widget at a time. Starting it again (Win+R "Everhour", the Start
# shortcut) asks the running one to come to the front instead.
$Script:Mutex = New-Object System.Threading.Mutex($false, "Local\EverhourWidgetSingleInstance")
$Script:ShowSignal = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, "Local\EverhourWidgetShow")
if (-not $Script:SideJob) {
    $mine = $true
    try { $mine = $Script:Mutex.WaitOne(0, $false) }
    catch [System.Threading.AbandonedMutexException] { $mine = $true } catch { }
    if (-not $mine) {
        if (-not $AtLogon) { try { [void]$Script:ShowSignal.Set() } catch { } }
        exit
    }
}

