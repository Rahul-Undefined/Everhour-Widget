# ===========================================================================
#  SHARE FOLDER + SETUP
#  -BuildShare writes .\Share\Everhour Widget (and a zip) to hand to anyone.
#  On their laptop, "Install Everhour Widget.cmd" runs -Setup, which copies
#  the widget to %LOCALAPPDATA%\Programs\EverhourWidget and starts it there,
#  so it keeps working even if the shared folder is deleted.
# ===========================================================================
$Script:AppFiles = @("EverhourWidget.ps1", "Install Everhour Widget.cmd", "Start Everhour Widget.cmd", "Stop Widget.bat",
                     "Test Autostart Now.bat", "Troubleshoot.bat", "Uninstall Everhour Widget.bat", "READ ME FIRST.txt")
$Script:TeamFile = "team-settings.json"      # a team's own defaults; never part of an update

# Fonts live in assets\fonts. (Up to v8.0 they were in .\fonts; older
# updaters copy that folder over fonts the running widget has locked, and
# fail - so the folder moved, and those updaters now skip it.)
function Get-FontDir([string]$root) {
    $a = Join-Path $root "assets\fonts"
    if (Test-Path $a) { return $a }
    return (Join-Path $root "fonts")
}

# Copy one file, skipping it when the target already has the same content.
# Returns $false only when it really couldn't be written.
function Copy-IfChanged([string]$src, [string]$dst) {
    if (Test-Path $dst) {
        try {
            if ((Get-Item $src).Length -eq (Get-Item $dst).Length -and
                (Get-FileHash $src -Algorithm SHA1).Hash -eq (Get-FileHash $dst -Algorithm SHA1).Hash) { return $true }
        } catch { }
    }
    try { Copy-Item $src $dst -Force -ErrorAction Stop; return $true }
    catch { Write-Log "Couldn't replace $(Split-Path $dst -Leaf): $($_.Exception.Message)"; return $false }
}

# Copies the widget; returns $true when the script itself is in place. A
# font file the running widget holds open is left alone - it never changes.
function Copy-AppFiles([string]$from, [string]$to) {
    New-Item -ItemType Directory -Force -Path $to | Out-Null
    $ok = $true
    foreach ($f in $Script:AppFiles) {
        $src = Join-Path $from $f
        if (Test-Path $src) {
            $copied = Copy-IfChanged $src (Join-Path $to $f)
            if (-not $copied -and $f -eq "EverhourWidget.ps1") { $ok = $false }
        }
    }
    # everything under assets (fonts, the tour and its pictures), whatever is added later
    $as = Join-Path $from "assets"
    if (Test-Path $as) {
        foreach ($ff in Get-ChildItem $as -Recurse -File) {
            $dst = Join-Path (Join-Path $to "assets") $ff.FullName.Substring($as.Length + 1)
            New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
            [void](Copy-IfChanged $ff.FullName $dst)
        }
    } elseif (Test-Path (Join-Path $from "fonts")) {
        # packages from before v8.1 kept the fonts in .\fonts
        $fd = Join-Path $to "assets\fonts"
        New-Item -ItemType Directory -Force -Path $fd | Out-Null
        foreach ($ff in Get-ChildItem (Join-Path $from "fonts") -File) { [void](Copy-IfChanged $ff.FullName (Join-Path $fd $ff.Name)) }
    }
    return $ok
}

# Share\Everhour Widget (and a zip): everything another laptop needs. With
# team settings, new people get those answers filled in and are asked only
# for their own API token - which is never part of the package.
function New-SharePackage([string]$TeamJson = "", [string]$TeamName = "") {
    $shareRoot = Join-Path $ScriptDir "Share"
    $out = Join-Path $shareRoot "Everhour Widget"
    if (Test-Path $out) { Remove-Item $out -Recurse -Force }
    [void](Copy-AppFiles $ScriptDir $out)
    if ($TeamJson) { [IO.File]::WriteAllText((Join-Path $out $Script:TeamFile), $TeamJson, (New-Object Text.UTF8Encoding($false))) }
    $head = "EVERHOUR WIDGET$(if ($TeamName) { " FOR $($TeamName.ToUpper())" }) - HOW TO INSTALL"
    $step3 = if ($TeamJson) { "3. Your browser opens Everhour on the page with your own API Token. Sign in,`r`n   scroll to Application Access and copy it - the widget connects by itself.`r`n   Work hours, breaks and the rest are already set." }
             else { "3. Your browser opens Everhour on the page with your API Token. Sign in,`r`n   scroll to Application Access and copy it - the widget connects by itself.`r`n   Pick a look, done." }
    @"
$head
$("=" * $head.Length)

1. Unzip "Everhour Widget.zip" (right-click it, Extract All).
2. Double-click:  Install Everhour Widget.cmd
   (If Windows asks whether to run it, choose Run, or More info > Run anyway.)
$step3

The widget installs for this Windows user only (no admin rights), starts by
itself at every sign-in, and keeps working if you delete this folder.

To remove it: Windows Settings > Apps > Everhour Widget > Uninstall.

Need help? Run Troubleshoot.bat in this folder and send the
troubleshoot-log.txt it creates (your token is never in it).
"@ | Set-Content (Join-Path $out "HOW TO INSTALL.txt") -Encoding UTF8
    $zip = Join-Path $shareRoot "Everhour Widget.zip"
    if (Test-Path $zip) { Remove-Item $zip -Force }
    Compress-Archive -Path $out -DestinationPath $zip
    return $zip
}

if ($BuildShare) {
    $tj = Join-Path $ScriptDir $Script:TeamFile
    $json = ""; $tn = ""
    if (Test-Path $tj) { $json = [IO.File]::ReadAllText($tj); try { $tn = [string]($json | ConvertFrom-Json).Team } catch { } }
    $zip = New-SharePackage $json $tn
    Write-Host "Share package ready$(if ($tn) { " for $tn" }):"
    Write-Host "  $zip"
    exit
}

# -WatchUpdate <version>: started from the kept previous copy right after an
# update. If the new version doesn't report that it runs well within 90 s,
# put the previous one back and leave that version alone from then on.
if ($WatchUpdate) {
    $good = $false
    for ($i = 0; $i -lt 90 -and -not $good; $i++) {      # counted, not timed: sleep mode doesn't use it up
        Start-Sleep -Seconds 1
        try { $good = ([string](Get-Content $StartedPath -Raw -ErrorAction Stop | ConvertFrom-Json).version -eq $WatchUpdate) } catch { }
    }
    if (-not $good) {
        Write-Log "Version $WatchUpdate did not start properly; going back to $($Script:Version)"
        foreach ($p in (Get-WidgetProcesses)) { try { Stop-Process -Id $p.ProcessId -Force } catch { } }
        Start-Sleep -Seconds 1
        [void](Copy-AppFiles $ScriptDir $InstallDir)
        try { Set-Content -Path $SkipPath -Value $WatchUpdate -Encoding ASCII } catch { }
        Start-Hidden (Join-Path $InstallDir "EverhourWidget.ps1")
    }
    exit
}

if ($Setup) {
    # installing again cancels a pending uninstall clean-up at next sign-in
    Remove-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce" -Name "EverhourWidgetCleanup" -ErrorAction SilentlyContinue
    try {
        if ($ScriptDir -ne $InstallDir) {
            foreach ($p in (Get-WidgetProcesses)) { try { Stop-Process -Id $p.ProcessId -Force } catch { } }
            Start-Sleep -Milliseconds 800
            if (-not (Copy-AppFiles $ScriptDir $InstallDir)) { throw "The widget file couldn't be written to $InstallDir." }
            $tf = Join-Path $ScriptDir $Script:TeamFile
            if (Test-Path $tf) { Copy-Item $tf (Join-Path $InstallDir $Script:TeamFile) -Force }
            # files copied from a download or zip carry "blocked" marks; clear them
            Get-ChildItem $InstallDir -Recurse -File | Unblock-File -ErrorAction SilentlyContinue
        }
        Start-Hidden (Join-Path $InstallDir "EverhourWidget.ps1")
    } catch {
        Write-Log "Setup failed: $($_.Exception.Message)"
        [System.Windows.Forms.MessageBox]::Show("Setup could not copy the widget:`r`n$($_.Exception.Message)", "Everhour Widget") | Out-Null
    }
    exit
}

