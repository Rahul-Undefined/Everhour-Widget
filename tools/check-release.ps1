# Will every widget out there accept what is (about to be) published?
#
#   before a push:  powershell -ExecutionPolicy Bypass -File tools\check-release.ps1
#   after a push:   powershell -ExecutionPolicy Bypass -File tools\check-release.ps1 -Online
#
# The widgets refuse an update as a whole if a single signed file differs, so a
# commit that touches a shipped file without a new tools\release.ps1 run would
# stop updates for everyone. This finds that first, with the widget's own check.
param([switch]$Online)      # what GitHub serves right now instead of the last commit
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot
$script = [IO.File]::ReadAllText((Join-Path $root "EverhourWidget.ps1"))
$Script:Why = ""
function Write-Log($m) { $Script:Why = $m }
foreach ($name in "ReleaseKeys", "UpdateBase", "UpdateZipUrl", "ReleaseFile") { Invoke-Expression ([regex]::Match($script, "(?m)^\`$Script:$name\s*=.*$").Value) }
Invoke-Expression ([regex]::Match($script, '(?ms)^function Read-Release\(.*?^\}').Value)
$verOf = { param($t) [regex]::Match($t, '(?m)^\$Script:Version = "([\d.]+)"').Groups[1].Value }
$utf8 = New-Object Text.UTF8Encoding($false)

# the same zip a widget downloads: from GitHub, or made by git from the last commit
Add-Type -AssemblyName System.IO.Compression
if ($Online) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $wc = New-Object Net.WebClient
    $relText = $utf8.GetString($wc.DownloadData($Script:UpdateBase + $Script:ReleaseFile + "?t=" + [DateTime]::UtcNow.Ticks))
    $bytes = $wc.DownloadData($Script:UpdateZipUrl)
    $old = $utf8.GetString($wc.DownloadData($Script:UpdateBase + "version.json?t=" + [DateTime]::UtcNow.Ticks))
} else {
    if (& git -C $root status --porcelain) { "note: there are changes that aren't committed; this checks the last commit" }
    $tmp = Join-Path $env:TEMP ("everhour-widget-check-" + [guid]::NewGuid().ToString("N") + ".zip")
    & git -C $root archive --format=zip --prefix=Everhour-Widget-main/ -o $tmp HEAD
    if ($LASTEXITCODE) { throw "git archive failed" }
    try { $bytes = [IO.File]::ReadAllBytes($tmp) } finally { Remove-Item $tmp -Force }
    $relText = (& git -C $root show "HEAD:$($Script:ReleaseFile)") -join "`n"
    $old = (& git -C $root show "HEAD:version.json") -join "`n"
}
$rel = Read-Release $relText
if (-not $rel) { throw "NOT OK: $($Script:Why)" }
$za = New-Object IO.Compression.ZipArchive((New-Object IO.MemoryStream(, $bytes)))
$by = @{}; foreach ($en in $za.Entries) { $i = $en.FullName.IndexOf("/"); if ($i -gt 0) { $by[$en.FullName.Substring($i + 1)] = $en } }
$sha = [Security.Cryptography.SHA256]::Create()
$wrong = @(); $widget = ""
foreach ($f in $rel.Files) {
    $en = $by[[string]$f.p]
    if (-not $en) { $wrong += "$($f.p) (missing)"; continue }
    $ms = New-Object IO.MemoryStream; $st = $en.Open(); $st.CopyTo($ms); $st.Dispose()
    if ((([BitConverter]::ToString($sha.ComputeHash($ms.ToArray()))) -replace "-", "").ToLower() -ne [string]$f.h) { $wrong += [string]$f.p }
    if ($f.p -eq "EverhourWidget.ps1") { $widget = $utf8.GetString($ms.ToArray()) }
}
if ($wrong) { throw "NOT OK: every widget would refuse this update. Run tools\release.ps1 again, then commit. Different from the signed list: $($wrong -join ', ')" }
if ((& $verOf $widget) -ne $rel.Version) { throw "NOT OK: the widget says version $(& $verOf $widget), the signed list $($rel.Version)" }
if ([string]($old | ConvertFrom-Json).version -ne $rel.Version) { throw "NOT OK: version.json, for widgets up to 9.7, says something else" }
"OK: $(if ($Online) { 'GitHub serves' } else { 'the last commit is' }) version $($rel.Version), signed, all $($rel.Files.Count) files right. Widgets will install it."
