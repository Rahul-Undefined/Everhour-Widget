# ===========================================================================
#  AUTO-UPDATE
#  Every release comes with assets/release.json: its version, notes and the
#  SHA-256 of every file, signed with a private key that never leaves the
#  maintainer's PC. The widget knows only the matching public key. It installs
#  a download when the signature is right, the version is newer, and every
#  single file matches its fingerprint - so nobody who gets into the download
#  site, or the network on the way, can put their own code on a PC.
#  The version it replaces is kept; if the new one doesn't start properly the
#  old one is put back by itself (-WatchUpdate, above).
# ===========================================================================
$Script:UpdateBase   = "https://raw.githubusercontent.com/Rahul-Undefined/Everhour-Widget/main/"
$Script:UpdateZipUrl = "https://github.com/Rahul-Undefined/Everhour-Widget/archive/refs/heads/main.zip"
$Script:ReleaseFile  = "assets/release.json"
$Script:ReleaseKeys  = @("<RSAKeyValue><Modulus>vOeLM2Rie7F8EhaI9Dx6qGKGhWqdKR94ApBiYvvdcoQnkNj/Hl22Cp36B1lEU7E9ZfCQQCAmNphqMA1KJ0jn29dgFjrib/b7FV5RPwS2Z3Hgh/K1Xhw3qs0DQJBJqEr2GfEErRFj3+IVNLqygz2rzzfzSsoJjzKz4UBKfjbvafVnOBP4XJn61G66KXbT/Dk1XY/XTy1WWy9j4tXLpfpVldBc0qFw6fswFQUj3r4CjCA4fCZcY7bwcSfXHuk2OQcMcndlbaAjD6eCxJufdaBfJNHgw4jsItOT3ruTuTwJfacfbZY4DmvlwatL/7NcR3efd5cIetbiGx869mSOeo7+iST/zjKS78wAGJ1URj3vgWBju44V7xvMKBU6NwY+ZLR5mc3LGdcdQOek2ZG+N0VZEoTRwIc7xSAavhZ3h62qaoQJVVNjOh+fH8OQo+Vo49rbSHqgHLmu29UOo6MLGP1FbkkwXB8SRzFL7JjXfdQ0IRjSDaJQd0CqYfO9/cy/w3fJ</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>")
$Script:UpdateAvail  = $null         # @{ Version; Notes; Files; Text }
$Script:UpdBusy      = $false
$Script:UpdNextAt    = (Get-Date).AddSeconds((Get-Random -Minimum 30 -Maximum 150))      # after the start: not every PC at once
$Script:StartedAt    = Get-Date
$Script:StartReported = $false

# Signed release text -> its contents, or $null if anything about it is off.
function Read-Release([string]$text) {
    try {
        $env0 = $text | ConvertFrom-Json
        $data = [Convert]::FromBase64String([string]$env0.payload)
        $sig  = [Convert]::FromBase64String([string]$env0.signature)
        $valid = $false
        foreach ($k in $Script:ReleaseKeys) {
            $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
            try {
                $rsa.PersistKeyInCsp = $false
                $rsa.FromXmlString($k)
                if ($rsa.VerifyData($data, $sig, [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)) { $valid = $true }
            } finally { $rsa.Dispose() }
        }
        if (-not $valid) { throw "the signature is not valid" }
        $m = [Text.Encoding]::UTF8.GetString($data) | ConvertFrom-Json
        if ($m.product -ne "EverhourWidget") { throw "it is for something else" }
        $files = @($m.files)
        foreach ($f in $files) {
            if ([string]$f.p -notmatch '^[A-Za-z0-9 ._/-]+$' -or [string]$f.p -match '\.\.|^/' -or [string]$f.h -notmatch '^[0-9a-f]{64}$') { throw "a file entry is malformed" }
        }
        if (-not @($files | Where-Object { $_.p -eq "EverhourWidget.ps1" })) { throw "it lists no widget" }
        return @{ Version = [string][version]([string]$m.version); Notes = [string]$m.notes; Files = $files; Text = $text }
    } catch { Write-Log "Release information refused: $($_.Exception.Message)"; return $null }
}

$Script:UpdWorker = {
    param($Kind, $Base, $ReleaseFile, $ZipUrl, $Files)
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
    $ProgressPreference = "SilentlyContinue"      # counting progress makes downloads crawl in PowerShell 5.1
    $res = [pscustomobject]@{ Name = $Kind; Ok = $false; Code = 0; Data = $null; Error = "" }
    $curl = Join-Path $env:WINDIR "System32\curl.exe"
    try {
        if ($Kind -eq "updcheck") {
            # raw.githubusercontent.com is IPv6-first; on networks where IPv6
            # half-works .NET hangs there while everything else is fine. So:
            # .NET with a short wait, then curl over IPv4, then the GitHub API.
            # Whichever answers, the signature decides whether it counts.
            $url = $Base + $ReleaseFile + "?t=" + [DateTime]::UtcNow.Ticks
            $errs = @(); $txt = ""
            try { $txt = [string](Invoke-WebRequest -Uri $url -TimeoutSec 8 -UseBasicParsing).Content } catch { $errs += $_.Exception.Message }
            if ($txt -notmatch '"payload"' -and (Test-Path $curl)) {
                try { $txt = (& $curl -4 -s -f --proto "=https" -m 15 $url) -join "`n" } catch { $errs += "curl: " + $_.Exception.Message }
            }
            if ($txt -notmatch '"payload"') {
                try {
                    $api = ($Base + $ReleaseFile) -replace '^https://raw\.githubusercontent\.com/([^/]+)/([^/]+)/([^/]+)/(.+)$', 'https://api.github.com/repos/$1/$2/contents/$4?ref=$3'
                    $c = (Invoke-WebRequest -Uri $api -Headers @{ Accept = "application/vnd.github.raw" } -TimeoutSec 15 -UseBasicParsing).Content
                    $txt = if ($c -is [byte[]]) { [Text.Encoding]::UTF8.GetString($c) } else { [string]$c }
                } catch { $errs += "api: " + $_.Exception.Message }
            }
            if ($txt -notmatch '"payload"') { throw ($errs -join " | ") }
            $res.Data = $txt
        } else {
            $dir = Join-Path $env:TEMP ("everhour-widget-update-" + [guid]::NewGuid().ToString("N"))
            New-Item -ItemType Directory -Path $dir | Out-Null
            $res.Data = $dir
            $zip = Join-Path $dir "update.zip"
            try { Invoke-WebRequest -Uri $ZipUrl -OutFile $zip -UseBasicParsing -TimeoutSec 180 }
            catch {
                if (-not (Test-Path $curl)) { throw }
                & $curl -4 -s -f -L --proto "=https" --proto-redir "=https" -m 240 -o $zip $ZipUrl
                if ($LASTEXITCODE -ne 0) { throw "download failed (curl $LASTEXITCODE)" }
            }
            # Take only the files the signed list names, straight out of the zip,
            # and only when size and fingerprint are exactly right.
            Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
            $out = Join-Path $dir "files"
            $sha = [Security.Cryptography.SHA256]::Create()
            $za = [IO.Compression.ZipFile]::OpenRead($zip)
            try {
                $byName = @{}
                foreach ($en in $za.Entries) { $i = $en.FullName.IndexOf("/"); if ($i -gt 0) { $byName[$en.FullName.Substring($i + 1)] = $en } }
                foreach ($f in $Files) {
                    $en = $byName[[string]$f.p]
                    if (-not $en) { throw "$($f.p) is missing from the download" }
                    if ($en.Length -ne [long]$f.s) { throw "$($f.p) is not the signed file (size)" }
                    $ms = New-Object IO.MemoryStream
                    $st = $en.Open(); try { $st.CopyTo($ms) } finally { $st.Dispose() }
                    $bytes = $ms.ToArray(); $ms.Dispose()
                    if ((([BitConverter]::ToString($sha.ComputeHash($bytes))) -replace "-", "").ToLower() -ne [string]$f.h) { throw "$($f.p) is not the signed file (fingerprint)" }
                    $dst = Join-Path $out (([string]$f.p) -replace "/", "\")
                    New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
                    [IO.File]::WriteAllBytes($dst, $bytes)
                }
            } finally { $za.Dispose() }
        }
        $res.Ok = $true
    } catch { $res.Error = $_.Exception.Message }
    $res
}.ToString()

function Start-UpdateJob([string]$kind, $files, [scriptblock]$OnDone) {
    $ps = [powershell]::Create()
    $ps.RunspacePool = $Script:Pool
    [void]$ps.AddScript($Script:UpdWorker).AddArgument($kind).AddArgument($Script:UpdateBase).AddArgument($Script:ReleaseFile).AddArgument($Script:UpdateZipUrl).AddArgument($files)
    $h = $ps.BeginInvoke()
    [void]$Script:Jobs.Add([pscustomobject]@{ PS = $ps; Handle = $h; OnDone = $OnDone })
}

# Where things stand, for the update card in Settings and the timing below.
$Script:UpdPhase    = ""       # "", check, get
$Script:UpdError    = ""       # "", check, verify, install: how the last try ended
$Script:UpdOkAt     = $null    # last time the check got an answer
$Script:UpdSkipped  = ""       # a newer version that had to be undone on this PC
$Script:UpdRetry    = $false   # ...and is offered again because they asked
$Script:UpdWanted   = $false   # they clicked, so it goes ahead during a focus session too
$Script:UpdBusyAt   = [DateTime]::MinValue
$Script:UpdFails    = 0
$Script:UpdGetFails = 0
$Script:AutoInstallPending = $false

function Set-UpdPhase([string]$phase, [string]$err = "") {
    $Script:UpdPhase = $phase; $Script:UpdError = $err
    Show-UpdateState
}

function Check-Update([switch]$Manual) {
    if ($Script:UpdBusy) { return }
    $Script:UpdBusy = $true; $Script:UpdBusyAt = Get-Date
    $Script:UpdManual = [bool]$Manual
    Set-UpdPhase "check"
    Start-UpdateJob "updcheck" @() { param($m) On-UpdateCheck $m["updcheck"] }
}
function On-UpdateCheck($r) {
    $Script:UpdBusy = $false
    $rel = if ($r -and $r.Ok) { Read-Release ([string]$r.Data) } else { $null }
    if (-not $rel) {
        # Not online yet, or a whole office asking GitHub at once: again in
        # 10-20 minutes, then less and less often - not hours later.
        $Script:UpdFails++
        $Script:UpdNextAt = (Get-Date).AddMinutes([Math]::Min(120.0, 5 * [Math]::Pow(2, $Script:UpdFails)) + (Get-Random -Minimum 0 -Maximum 10))
        Set-UpdPhase "" $(if ($r -and $r.Ok) { "verify" } else { "check" })
        return
    }
    $Script:UpdFails = 0
    $Script:UpdOkAt = Get-Date
    $Script:UpdNextAt = (Get-Date).AddMinutes(180 + (Get-Random -Minimum 0 -Maximum 30))
    $Script:UpdSkipped = ""; $Script:UpdRetry = $false; $Script:AutoInstallPending = $false
    $skip = ""; try { $skip = ([string](Get-Content $SkipPath -TotalCount 1 -ErrorAction Stop)).Trim() } catch { }
    if ([version]$rel.Version -le [version]$Script:Version) { $Script:UpdateAvail = $null }
    elseif ($rel.Version -eq $skip -and -not $Script:UpdManual) {
        $Script:UpdateAvail = $null       # had to be undone here once; the next release is tried again
        $Script:UpdSkipped = $rel.Version
    } else {
        $Script:UpdateAvail = $rel
        $Script:UpdRetry = ($rel.Version -eq $skip)
        if (Test-AutoInstall) { $Script:AutoInstallPending = $true }      # installs itself, no click needed
        elseif (-not $Script:UpdManual -and $Script:UpdNotified -ne $rel.Version) {
            $Script:UpdNotified = $rel.Version
            Show-Balloon "Widget update: v$($rel.Version)" "$($rel.Notes) Click the Update pill on the widget to install." "update"
        }
    }
    Set-UpdPhase ""
    Render
}
function Test-AutoInstall { return ($Script:Cfg.AutoUpdate -and $Script:UpdateAvail -and -not $Script:UpdRetry -and -not (Test-Path (Join-Path $ScriptDir ".git"))) }

# Once a second: look for a new version (a minute or two after the start, then
# every three hours) and install a waiting one at a good moment.
function Update-Tick($now) {
    if ($Script:UpdBusy -and -not $Script:UpdHeld -and ($now - $Script:UpdBusyAt).TotalMinutes -gt 20) {
        Write-Log "An update request never came back; starting over"
        $Script:UpdBusy = $false; $Script:UpdNextAt = $now
    }
    if ($now -ge $Script:UpdNextAt) { Check-Update }
    if ($Script:UpdHeld) {
        if (($Script:UpdWanted -or $Script:Cfg.AutoUpdate) -and (Test-CanRestart)) { On-UpdateDownloaded $Script:UpdHeld }
    } elseif ($Script:AutoInstallPending -and $Script:Cfg.AutoUpdate -and (Test-CanRestart)) { Install-Update -Auto }
}

# Never restart in the middle of something: a window or dialog open, a request
# on its way, a locked screen.
function Test-CanRestart {
    if ($Script:HubOpen -or $Script:PickerOpen -or $Script:ActionBusy -or $Script:ClockBusy -or $Script:Dragging -or
        $Script:ScreenLocked -or $Script:LockResume -or $menu.Visible) { return $false }
    if ($Script:FocusPhase -and -not $Script:UpdWanted) { return $false }      # a restart would end their focus session
    foreach ($f in [System.Windows.Forms.Application]::OpenForms) { if ($f.Modal) { return $false } }
    return $true
}
$Script:UpdHeld = $null      # downloaded, waiting for a good moment

function Install-Update([switch]$Auto) {
    if (Test-Path (Join-Path $ScriptDir ".git")) {
        Show-Message "Update" "This is the development copy. Use tools\release.ps1 there; installed copies update themselves." | Out-Null
        return
    }
    if (-not $Auto) { $Script:UpdWanted = $true }
    if ($Script:UpdBusy -or -not $Script:UpdateAvail) { return }
    $Script:UpdWanted = -not $Auto
    $Script:AutoInstallPending = $false
    $Script:UpdBusy = $true; $Script:UpdBusyAt = Get-Date
    Set-Toast "Updating..." 180
    Set-UpdPhase "get"
    Start-UpdateJob "updget" $Script:UpdateAvail.Files { param($m) On-UpdateDownloaded $m["updget"] }
}
function On-UpdateDownloaded($r) {
    if ($r -and $r.Ok -and -not (Test-CanRestart)) {
        $Script:UpdHeld = $r; Set-Toast "" 0; Set-UpdPhase ""
        # they asked for it on the update page: close that window, and it goes on
        if ($Script:UpdWanted -and $Script:HubOpen -and $Script:Hub.PageName -eq "account" -and
            @([System.Windows.Forms.Application]::OpenForms | Where-Object { $_.Modal }).Count -eq 1) { $Script:Hub.Form.Close() }
        return
    }
    $Script:UpdHeld = $null
    $Script:UpdBusy = $false
    $dir = if ($r) { [string]$r.Data } else { "" }
    $rel = $Script:UpdateAvail
    try {
        if (-not ($r -and $r.Ok)) { throw "download: $($r.Error)" }
        $src = Join-Path $dir "files"
        $new = Join-Path $src "EverhourWidget.ps1"
        $errs = $null; $tok = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($new, [ref]$tok, [ref]$errs)
        if ($errs.Count -gt 0) { throw "the new script has $($errs.Count) errors" }
        $vm = Select-String -Path $new -Pattern '^\$Script:Version = "([\d.]+)"' | Select-Object -First 1
        if (-not $vm -or $vm.Matches[0].Groups[1].Value -ne $rel.Version) { throw "the new script is not version $($rel.Version)" }
        $kept = Save-PreviousCopy
        # the widget itself last, so an interrupted copy still leaves a working one
        foreach ($f in @($rel.Files | Sort-Object { $_.p -eq "EverhourWidget.ps1" })) {
            $rp = ([string]$f.p) -replace "/", "\"
            $dst = Join-Path $ScriptDir $rp
            New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
            if (-not (Copy-IfChanged (Join-Path $src $rp) $dst) -and $rp -eq "EverhourWidget.ps1") { throw "the widget file couldn't be replaced" }
        }
        [IO.File]::WriteAllText((Join-Path $ScriptDir ($Script:ReleaseFile -replace "/", "\")), $rel.Text)
        Write-Log "Updated from $($Script:Version) to $($rel.Version)"
        Remove-UpdateTemp $dir
        Remove-Item $StartedPath -Force -ErrorAction SilentlyContinue
        Restart-Widget "-Updated"
        if ($kept) { Start-Hidden (Join-Path $PreviousDir "EverhourWidget.ps1") "-WatchUpdate $($rel.Version)" }
    } catch {
        Set-Toast "Update postponed" 6 -IsError
        Write-Log "Update not installed: $($_.Exception.Message)"
        if ($dir) { Remove-UpdateTemp $dir }
        # often just a release still spreading to the download servers: look
        # again in about half an hour, then less and less often
        $Script:UpdGetFails++
        $Script:UpdNextAt = (Get-Date).AddMinutes([Math]::Min(360.0, 10 * [Math]::Pow(2, $Script:UpdGetFails)) + (Get-Random -Minimum 0 -Maximum 20))
        $Script:UpdWanted = $false
        Set-UpdPhase "" "install"
    }
}
# The installed copy as it is now, next to it: what -WatchUpdate goes back to.
function Save-PreviousCopy {
    if ($ScriptDir -ne $InstallDir) { return $false }
    try {
        if (Test-Path $PreviousDir) { Remove-Item $PreviousDir -Recurse -Force -ErrorAction Stop }
        Copy-Item $InstallDir $PreviousDir -Recurse -Force -ErrorAction Stop
        return $true
    } catch { Write-Log "Previous version not kept: $($_.Exception.Message)"; return $false }
}
# the downloaded zip and its unpacked files (about 5 MB) - gone once used
function Remove-UpdateTemp([string]$src) {
    try {
        $dir = (Get-Item $src -ErrorAction Stop).FullName
        while ($dir -and (Split-Path $dir -Leaf) -notlike "everhour-widget-update-*") { $dir = Split-Path $dir -Parent }
        $tempDir = (Get-Item $env:TEMP).FullName      # long form: %TEMP% may be an 8.3 short path
        if ($dir -and (Split-Path $dir -Parent) -eq $tempDir) { Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue }
    } catch { }
}
# leftovers from interrupted updates, and the launch files of v5 - v9.7
function Clear-OldUpdateTemp {
    try {
        Get-ChildItem $env:TEMP -Filter "everhour-widget-*" -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt (Get-Date).AddHours(-1) } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    } catch { }
}
function Restart-Widget([string]$extraArgs = "") {
    try { $Script:Mutex.ReleaseMutex() } catch { }
    Start-Hidden $ScriptPath $extraArgs
    $form.Close()
}
# Once a version has been up and drawing for a few seconds it says so, which
# ends the watch over an update.
function Report-Start([switch]$Closing) {
    if ($Script:StartReported -or -not $Script:RenderOk -or (-not $Closing -and ((Get-Date) - $Script:StartedAt).TotalSeconds -lt 8)) { return }
    $Script:StartReported = $true
    try { [pscustomobject]@{ version = $Script:Version; at = (Get-Date).ToString("o") } | ConvertTo-Json -Compress | Set-Content $StartedPath -Encoding UTF8 } catch { }
}

