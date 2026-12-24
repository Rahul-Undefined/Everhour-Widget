# Refreshes the tour: draws the widget's current pictures, copies the ones the
# tour uses into assets\tour (and the README's into docs), and writes the
# browser version, assets\guide.html, from the same list of scenes.
param([string]$Pictures = "")      # a folder with fresh -RenderPreview pictures, to skip drawing them
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot
$utf8 = New-Object Text.UTF8Encoding($false)
if (-not $Pictures) {
    $Pictures = Join-Path $env:TEMP ("eh-guide-" + [guid]::NewGuid().ToString("N"))
    $ps = @("widget", "pages") | ForEach-Object { Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$root\EverhourWidget.ps1`" -RenderPreview `"$Pictures`" -PreviewSet $_" -WindowStyle Hidden -PassThru }
    $ps | Wait-Process -Timeout 180
}
$src = [IO.File]::ReadAllText((Join-Path $root "src\18-settings-window.ps1"))
Invoke-Expression ([regex]::Match($src, '(?ms)^\$Script:TourScenes = @\(.*?^\)').Value)
$tour = Join-Path $root "assets\tour"
Get-ChildItem $tour -Filter *.png | Remove-Item
foreach ($n in @($Script:TourScenes | Where-Object { $_.img } | ForEach-Object { $_.img } | Select-Object -Unique)) { Copy-Item (Join-Path $Pictures "$n.png") $tour }
foreach ($f in Get-ChildItem (Join-Path $root "docs") -Filter *.png) { $n = Join-Path $Pictures $f.Name; if (Test-Path $n) { Copy-Item $n $f.FullName -Force } }
$js = @($Script:TourScenes | ForEach-Object {
    $o = [ordered]@{ ch = $_.ch }
    if ($_.mock) { $o.mock = $_.mock } else { $o.img = "tour/$($_.img).png"; $o.r = $_.r }
    $o.t = $_.t; $o.d = $_.d
    "    " + ([pscustomobject]$o | ConvertTo-Json -Compress)
}) -join ",`n"
$html = [IO.File]::ReadAllText((Join-Path $root "docs\guide.template.html")).Replace("{{SCENES}}", "[`n$js`n  ]")
$html = [regex]::Replace($html, '(<img [^>]*?) width="\d+" height="\d+"', '$1')
$full = "<!doctype html>`n<html lang=`"en`">`n<head>`n<meta charset=`"utf-8`">`n<meta name=`"viewport`" content=`"width=device-width, initial-scale=1, viewport-fit=cover`">`n</head>`n<body>`n$html`n</body>`n</html>`n"
[IO.File]::WriteAllText((Join-Path $root "assets\guide.html"), $full, $utf8)
"tour: $($Script:TourScenes.Count) scenes, $(@(Get-ChildItem $tour).Count) pictures, guide.html $([int]((Get-Item (Join-Path $root 'assets\guide.html')).Length/1KB)) KB"
