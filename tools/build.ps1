# Joins src\*.ps1, in name order, into EverhourWidget.ps1 - the one file that is
# shipped. The widget stays a single script: nothing to go missing on a PC, and
# older versions can still update to it. Edit src\, then run this.
param([switch]$Check)      # only say whether EverhourWidget.ps1 is up to date
$root = Split-Path $PSScriptRoot
$out = Join-Path $root "EverhourWidget.ps1"
$parts = @(Get-ChildItem (Join-Path $root "src") -Filter "*.ps1" | Sort-Object Name)
if ($parts.Count -eq 0) { throw "src\ is empty" }
$text = -join @($parts | ForEach-Object { [IO.File]::ReadAllText($_.FullName) })
$errs = $null
[void][System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$errs)
if ($errs.Count) { $errs | Select-Object -First 5 | ForEach-Object { "line $($_.Extent.StartLineNumber): $($_.Message)" }; throw "not built: $($errs.Count) errors" }
if ($Check) {
    $same = (Test-Path $out) -and ([IO.File]::ReadAllText($out) -ceq $text)
    if ($same) { "EverhourWidget.ps1 matches src\ ($($parts.Count) parts)" } else { throw "EverhourWidget.ps1 differs from src\ - run tools\build.ps1" }
    return
}
[IO.File]::WriteAllText($out, $text, (New-Object Text.UTF8Encoding($true)))
"built EverhourWidget.ps1 from $($parts.Count) parts"
