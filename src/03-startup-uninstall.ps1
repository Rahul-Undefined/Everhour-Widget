# ===========================================================================
#  AUTOSTART  (through a headless console host, so no console window ever
#  appears - not even a flash at login. Up to v9.7 this went through small
#  .vbs files; Windows switches VBScript off by default from 2027.)
# ===========================================================================
$PsExe       = Join-Path $env:WINDIR "System32\WindowsPowerShell\v1.0\powershell.exe"
$ConhostExe  = Join-Path $env:WINDIR "System32\conhost.exe"
$OpenLink    = Join-Path $ConfigDir "Everhour.lnk"           # what Win+R "Everhour" opens
$RunKey      = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
$AppPathKey  = "HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\Everhour.exe"
$AutoName    = "EverhourWidget"

# The arguments that make conhost.exe run a script with no window at all.
function Get-LaunchArgs([string]$psPath, [string]$extraArgs = "", [string]$ps = $PsExe) {
    if ($ps -match ' ') { $ps = "`"$ps`"" }
    return ("--headless $ps -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$psPath`" $extraArgs").TrimEnd()
}
function Start-Hidden([string]$psPath, [string]$extraArgs = "") {
    Start-Process -FilePath $ConhostExe -ArgumentList (Get-LaunchArgs $psPath $extraArgs) -WorkingDirectory $env:USERPROFILE
}

# Win+R -> "Everhour" starts the widget (or shows it if it's running).
function Register-RunCommand {
    try {
        if (-not (Test-Path $ConfigDir)) { New-Item -ItemType Directory -Path $ConfigDir -Force | Out-Null }
        $sh = New-Object -ComObject WScript.Shell
        $l = $sh.CreateShortcut($OpenLink)
        $l.TargetPath = $ConhostExe; $l.Arguments = (Get-LaunchArgs $ScriptPath)
        $l.WorkingDirectory = $env:USERPROFILE; $l.WindowStyle = 7; $l.Description = "Everhour widget"
        $l.Save()
        New-Item $AppPathKey -Force | Out-Null
        Set-ItemProperty $AppPathKey -Name "(default)" -Value $OpenLink
    } catch { Write-Log "Win+R command not registered: $($_.Exception.Message)" }
}

# Launchers of v5 - v9.7.
function Remove-OldLaunchers {
    foreach ($f in @((Join-Path $ConfigDir "launch.vbs"), (Join-Path $ConfigDir "everhour.vbs"), $ShortcutPath)) { Remove-Item $f -Force -ErrorAction SilentlyContinue }
    if ($ScriptDir -eq $InstallDir) {
        foreach ($f in @("Start Everhour Widget.vbs", "Install Everhour Widget.vbs")) { Remove-Item (Join-Path $InstallDir $f) -Force -ErrorAction SilentlyContinue }
    }
}

# Start at sign-in two ways: a logon task in Task Scheduler (runs right away)
# and the registry Run key (works even where tasks are locked down). If both
# fire, the second start just exits. The old Startup-folder shortcut was slow
# and on some PCs never ran, so it is removed.
function Install-Autostart {
    try {
        $la = Get-LaunchArgs $ScriptPath "-AtLogon"
        $cmd = "`"$ConhostExe`" $la"
        # Windows ignores Run entries over 260 characters; a long profile path
        # gets the short program name instead
        if ($cmd.Length -gt 255) { $cmd = "`"$ConhostExe`" " + (Get-LaunchArgs $ScriptPath "-AtLogon" "powershell.exe") }
        if (-not (Test-Path $RunKey)) { New-Item $RunKey -Force | Out-Null }
        Set-ItemProperty $RunKey -Name $AutoName -Value $cmd
        try {
            $existing = Get-ScheduledTask -TaskName $AutoName -ErrorAction SilentlyContinue
            if (-not $existing -or $existing.Actions[0].Arguments -ne $la -or $existing.Actions[0].Execute -ne $ConhostExe) {
                $me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
                $a = New-ScheduledTaskAction -Execute $ConhostExe -Argument $la
                $tr = New-ScheduledTaskTrigger -AtLogOn -User $me
                $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
                $pr = New-ScheduledTaskPrincipal -UserId $me -LogonType Interactive -RunLevel Limited
                Register-ScheduledTask -TaskName $AutoName -Description "Starts the Everhour widget when you sign in" -Action $a -Trigger $tr -Settings $set -Principal $pr -Force | Out-Null
            }
        } catch { Write-Log "Logon task not created ($($_.Exception.Message)); the Run key still starts the widget" }
        Register-RunCommand
        Remove-OldLaunchers
        return $true
    } catch {
        Write-Log "Autostart install failed: $($_.Exception.Message)"
        return $false
    }
}

function Remove-Autostart {
    Remove-ItemProperty $RunKey -Name $AutoName -ErrorAction SilentlyContinue
    try { Unregister-ScheduledTask -TaskName $AutoName -Confirm:$false -ErrorAction Stop } catch { }
    if (Test-Path $ShortcutPath) { Remove-Item $ShortcutPath -Force -ErrorAction SilentlyContinue }
}
function Test-Autostart {
    if (Test-Path $ShortcutPath) { return $true }     # older versions
    return [bool](Get-ItemProperty $RunKey -Name $AutoName -ErrorAction SilentlyContinue)
}

# Autostart records an absolute path to this script. If the folder is moved or
# renamed the entry goes stale, so it is rewritten on every start. A git
# checkout used for development never takes over from the installed copy.
function Repair-Autostart {
    if (-not (Test-Autostart)) { Register-RunCommand; Remove-OldLaunchers; return }
    if ((Test-Path (Join-Path $ScriptDir ".git")) -and (Test-Path (Join-Path $InstallDir "EverhourWidget.ps1")) -and $ScriptDir -ne $InstallDir) { return }
    try { Install-Autostart | Out-Null } catch { }
}

# Listed in Windows Settings > Apps (per user, no admin), so it can be
# removed like any other app. Only the installed copy registers itself.
$AppsKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\EverhourWidget"
function Register-AppsEntry {
    if ($ScriptDir -ne $InstallDir) { return }
    try {
        $ps = Join-Path $env:WINDIR "System32\WindowsPowerShell\v1.0\powershell.exe"
        $kb = 0; try { $kb = [int]((Get-ChildItem $InstallDir -Recurse -File | Measure-Object Length -Sum).Sum / 1KB) } catch { }
        New-Item $AppsKey -Force | Out-Null
        $vals = [ordered]@{
            DisplayName = "Everhour Widget"; DisplayVersion = [string]$Script:Version; Publisher = "Everhour Widget"
            InstallLocation = $InstallDir; DisplayIcon = "$ps,0"
            UninstallString = "`"$ps`" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ScriptPath`" -Uninstall"
        }
        foreach ($k in $vals.Keys) { Set-ItemProperty $AppsKey -Name $k -Value $vals[$k] }
        Set-ItemProperty $AppsKey -Name NoModify -Value 1 -Type DWord
        Set-ItemProperty $AppsKey -Name NoRepair -Value 1 -Type DWord
        Set-ItemProperty $AppsKey -Name EstimatedSize -Value $kb -Type DWord
    } catch { Write-Log "Apps list entry not written: $($_.Exception.Message)" }
}

# -Uninstall: ask, then remove everything this widget put on the PC. The
# folders go a few seconds later from a hidden cmd, once this process (and
# the DLLs it has loaded) is gone. A development checkout is never deleted -
# only the installed copy in %LOCALAPPDATA%\Programs.
function Invoke-Uninstall {
    Set-Location $env:TEMP                      # don't hold the folders open
    $removeSettings = $true
    if (-not $Quiet) {
        [System.Windows.Forms.Application]::EnableVisualStyles()
        $f = New-Object System.Windows.Forms.Form
        $f.Text = "Uninstall Everhour Widget"; $f.FormBorderStyle = "FixedDialog"; $f.MaximizeBox = $false; $f.MinimizeBox = $false
        $f.StartPosition = "CenterScreen"; $f.ClientSize = New-Object System.Drawing.Size(420, 196); $f.TopMost = $true
        $f.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
        $l = New-Object System.Windows.Forms.Label
        $l.Text = "This removes the Everhour widget from this PC: it stops it, takes it out of Windows start-up and Win+R, and deletes its files.`r`n`r`nYour time in Everhour is not touched."
        $l.SetBounds(18, 16, 384, 84); $f.Controls.Add($l)
        $cb = New-Object System.Windows.Forms.CheckBox
        $cb.Text = "Also delete my settings and saved Everhour token"; $cb.Checked = $true; $cb.SetBounds(18, 104, 384, 24); $f.Controls.Add($cb)
        $ok = New-Object System.Windows.Forms.Button; $ok.Text = "Uninstall"; $ok.SetBounds(222, 148, 90, 30); $ok.DialogResult = "OK"; $f.Controls.Add($ok)
        $no = New-Object System.Windows.Forms.Button; $no.Text = "Cancel"; $no.SetBounds(318, 148, 84, 30); $no.DialogResult = "Cancel"; $f.Controls.Add($no)
        $f.AcceptButton = $ok; $f.CancelButton = $no
        if ($f.ShowDialog() -ne "OK") { return }
        $removeSettings = $cb.Checked
    } else { $removeSettings = -not $KeepSettings }

    # 1. stop every running copy
    foreach ($p in (Get-WidgetProcesses)) { try { Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop } catch { } }
    Start-Sleep -Milliseconds 600
    # 2. everything registered: start-up, sign-in task, Win+R, Apps list, launchers
    Remove-Autostart
    foreach ($k in @($AppPathKey, $AppsKey)) { Remove-Item $k -Recurse -Force -ErrorAction SilentlyContinue }
    Remove-Item $OpenLink -Force -ErrorAction SilentlyContinue
    Remove-OldLaunchers
    Get-ChildItem $env:TEMP -Filter "everhour-widget-*" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    # 3. folders, after this process exits
    $dirs = @()
    if (Test-Path (Join-Path $InstallDir "EverhourWidget.ps1")) { $dirs += $InstallDir }
    if (Test-Path $PreviousDir) { $dirs += $PreviousDir }
    if ($removeSettings -and (Test-Path $ConfigDir)) { $dirs += $ConfigDir }
    $leftOver = $false
    if ($dirs.Count) {
        # Folders go once nothing holds them: tried here for up to ~30 s, then by
        # a hidden cmd after this process has gone (it holds its helper
        # DLL). Anything Windows still keeps open - fonts, at times - is
        # cleared at the next sign-in by a one-time RunOnce entry (no admin).
        for ($try = 0; $try -lt 15 -and @($dirs | Where-Object { Test-Path $_ }).Count; $try++) {
            foreach ($d in $dirs) { if ($d -ne $ConfigDir) { Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue } }
            if (@($dirs | Where-Object { $_ -ne $ConfigDir -and (Test-Path $_) }).Count -eq 0) { break }
            Start-Sleep -Seconds 2
        }
        $rd = ($dirs | ForEach-Object { "rd /s /q `"$_`"" }) -join " & "
        Start-Process cmd.exe -ArgumentList "/c ping -n 4 127.0.0.1 >nul & $rd & ping -n 6 127.0.0.1 >nul & $rd" -WindowStyle Hidden -WorkingDirectory $env:TEMP
        $leftOver = (Test-Path (Join-Path $InstallDir "assets"))
        if ($leftOver) {
            try {
                $once = "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce"
                if (-not (Test-Path $once)) { New-Item $once -Force | Out-Null }
                Set-ItemProperty $once -Name "EverhourWidgetCleanup" -Value ("cmd.exe /c " + $rd)
            } catch { }
        }
    }
    if (-not $Quiet) {
        $msg = "Everhour Widget has been removed."
        if (-not $removeSettings) { $msg += "`r`n`r`nYour settings were kept in $ConfigDir - installing again picks them up." }
        if ($leftOver) { $msg += "`r`n`r`nA few files Windows still has open are removed automatically when you next sign in." }
        if ($ScriptDir -ne $InstallDir -and -not (Test-Path (Join-Path $ScriptDir ".git"))) { $msg += "`r`n`r`nYou can also delete the folder you installed from:`r`n$ScriptDir" }
        [System.Windows.Forms.MessageBox]::Show($msg, "Everhour Widget") | Out-Null
    }
}

if ($Install)   { if (Install-Autostart) { Write-Host "Installed." } else { Write-Host "Failed." } ; exit }

# Find running widgets. Must exclude THIS process: our own command line
# contains "EverhourWidget.ps1", so a naive match counts itself.
function Get-WidgetProcesses {
    try {
        return @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" |
            Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like '*EverhourWidget.ps1*' -and $_.CommandLine -notlike '*-Setup*' -and
                           $_.CommandLine -notlike '*-WatchUpdate*' -and $_.CommandLine -notlike '*-BuildTeam*' })
    } catch { return @() }
}

# (here, not earlier: Invoke-Uninstall needs Get-WidgetProcesses defined)
if ($Uninstall) { Invoke-Uninstall; exit }

