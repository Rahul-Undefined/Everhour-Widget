# Makes a release: sets the version, builds the script, fingerprints every
# shipped file and signs the list (assets\release.json). Installed widgets
# accept nothing that isn't signed here. Publishing is a separate step: commit
# and push.
#
#   powershell -ExecutionPolicy Bypass -File tools\release.ps1 -Version 9.9 -Notes "What changed, for users"
#
# The signing key is the certificate "Everhour Widget Releases" in this Windows
# account. Keep a backup ("Backup signing key.bat"): without it no installed
# widget can ever be updated again.
param([Parameter(Mandatory)][string]$Version, [Parameter(Mandatory)][string]$Notes)
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot
$utf8 = New-Object Text.UTF8Encoding($false)
$Version = [string][version]$Version

$cert = Get-ChildItem Cert:\CurrentUser\My | Where-Object { $_.Subject -eq "CN=Everhour Widget Releases" -and $_.HasPrivateKey } | Select-Object -First 1
if (-not $cert) { throw "The signing key isn't in this Windows account. Restore it from its backup (.pfx) first." }

# 1. version number, then build
$f = Get-ChildItem (Join-Path $root "src") -Filter "*.ps1" | Where-Object { Select-String -Path $_.FullName -Pattern '^\$Script:Version = "' -Quiet } | Select-Object -First 1
$t = [IO.File]::ReadAllText($f.FullName)
[IO.File]::WriteAllText($f.FullName, [regex]::Replace($t, '(?m)^(\$Script:Version = ")[\d.]+(")', ('${1}' + $Version + '${2}')), $utf8)
$rm = Join-Path $root "READ ME FIRST.txt"
[IO.File]::WriteAllText($rm, [regex]::Replace([IO.File]::ReadAllText($rm), '\(v[\d.]+\)', "(v$Version)"), $utf8)
& (Join-Path $PSScriptRoot "build.ps1")

# 2. every shipped file with its size and SHA-256
$script = [IO.File]::ReadAllText((Join-Path $root "EverhourWidget.ps1"))
$list = [regex]::Match($script, '(?ms)^\$Script:AppFiles = @\((.*?)\)').Groups[1].Value
$paths = @([regex]::Matches($list, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
$as = Join-Path $root "assets"
$paths += @(Get-ChildItem $as -Recurse -File | ForEach-Object { "assets/" + $_.FullName.Substring($as.Length + 1).Replace("\", "/") } | Where-Object { $_ -ne "assets/release.json" } | Sort-Object)
$files = @(foreach ($p in $paths) {
    $full = Join-Path $root ($p.Replace("/", "\"))
    if (-not (Test-Path $full)) { throw "missing: $p" }
    [pscustomobject][ordered]@{ p = $p; s = (Get-Item $full).Length; h = (Get-FileHash $full -Algorithm SHA256).Hash.ToLower() }
})

# 3. sign
$payload = [pscustomobject][ordered]@{ product = "EverhourWidget"; version = $Version; date = (Get-Date).ToString("yyyy-MM-dd"); notes = $Notes; files = $files } | ConvertTo-Json -Depth 4 -Compress
$bytes = $utf8.GetBytes($payload)
$rsa = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($cert)
$sig = $rsa.SignData($bytes, [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
$envelope = "{`n  `"payload`": `"$([Convert]::ToBase64String($bytes))`",`n  `"signature`": `"$([Convert]::ToBase64String($sig))`"`n}`n"
[IO.File]::WriteAllText((Join-Path $root "assets\release.json"), $envelope, $utf8)
# what widgets up to v9.7 look at
[IO.File]::WriteAllText((Join-Path $root "version.json"), ([pscustomobject][ordered]@{ version = $Version; notes = $Notes } | ConvertTo-Json) + "`n", $utf8)

# 4. read it back the way a widget does, with the public key inside the script
function Write-Log($m) { throw $m }
Invoke-Expression ([regex]::Match($script, '(?m)^\$Script:ReleaseKeys\s*=.*$').Value)
Invoke-Expression ([regex]::Match($script, '(?ms)^function Read-Release\(.*?^\}').Value)
$back = Read-Release ([IO.File]::ReadAllText((Join-Path $root "assets\release.json")))
if ($back.Version -ne $Version -or @($back.Files).Count -ne $files.Count) { throw "the signed file doesn't read back correctly" }

# 5. GitHub serves what's in git, not what's on this disk: stage everything and
# compare, so that no signed file can differ (line endings, a forgotten file)
Push-Location $root
try {
    & git add -A; if ($LASTEXITCODE) { throw "git add failed" }
    & git add --renormalize .; if ($LASTEXITCODE) { throw "git add --renormalize failed" }
    $staged = @{}
    foreach ($l in @(& git -c core.quotepath=off ls-files -s)) { $c = $l -split "`t", 2; $staged[$c[1]] = ($c[0] -split " ")[1] }
    foreach ($f in $files) {
        $now = (& git hash-object --no-filters -- $f.p)
        if (-not $staged[$f.p]) { throw "$($f.p) is signed but not in git (ignored?)" }
        if ($staged[$f.p] -ne $now) { throw "$($f.p): git has a different version than the signed one" }
    }
} finally { Pop-Location }
"release $Version signed: $($files.Count) files, checked with the key inside the widget, identical in git. Now: git commit, git push"
