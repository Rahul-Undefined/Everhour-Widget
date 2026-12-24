# ===========================================================================
#  FONTS  (bundled open-source fonts in .\fonts, loaded privately - nothing
#  is installed on the PC)
# ===========================================================================
$Script:FontCatalog = [ordered]@{
    "Inter"             = @{ File = "Inter";           Hint = "iPhone style" }
    "Geist"             = @{ File = "Geist";           Hint = "clean, Vercel" }
    "Space Grotesk"     = @{ File = "SpaceGrotesk";    Hint = "Nothing style" }
    "Doto"              = @{ File = "Doto";            Hint = "Nothing dot-matrix" }
    "Space Mono"        = @{ File = "SpaceMono";       Hint = "retro mono" }
    "Poppins"           = @{ File = "Poppins";         Hint = "friendly, round" }
    "Manrope"           = @{ File = "Manrope";         Hint = "modern" }
    "Outfit"            = @{ File = "Outfit";          Hint = "geometric" }
    "Plus Jakarta Sans" = @{ File = "PlusJakartaSans"; Hint = "startup style" }
    "Sora"              = @{ File = "Sora";            Hint = "wide, techy" }
    "DM Sans"           = @{ File = "DMSans";          Hint = "Google style" }
    "JetBrains Mono"    = @{ File = "JetBrainsMono";   Hint = "coder mono" }
    "Segoe UI Variable" = @{ System = "Segoe UI Variable Display"; Hint = "Windows 11" }
    "Bahnschrift"       = @{ System = "Bahnschrift";   Hint = "DIN, Windows" }
    "Cascadia Code"     = @{ System = "Cascadia Code"; Hint = "Windows mono" }
    "Segoe UI"          = @{ System = "Segoe UI";      Hint = "classic Windows" }
    "Arial"             = @{ System = "Arial";         Hint = "classic" }
}
$Script:Pfc = New-Object System.Drawing.Text.PrivateFontCollection
$Script:FontNames = @{}     # catalog key -> real family name inside the collection
$Script:FamCache = @{}

function Load-Fonts {
    if ($Uninstall -or $WatchUpdate) { return }      # these two must not hold the font files they replace
    $dir = Join-Path $ScriptDir "assets\fonts"
    if (-not (Test-Path $dir)) { $dir = Join-Path $ScriptDir "fonts" }
    if (-not (Test-Path $dir)) { return }
    foreach ($key in $Script:FontCatalog.Keys) {
        $e = $Script:FontCatalog[$key]
        if (-not $e.File) { continue }
        $reg = Join-Path $dir "$($e.File)-Regular.ttf"
        $bold = Join-Path $dir "$($e.File)-Bold.ttf"
        if (-not (Test-Path $reg -ErrorAction SilentlyContinue)) { continue }    # also: a file Windows is still deleting
        try {
            # static instances of variable fonts carry odd names ("Outfit Thin"),
            # so read the real one from the file
            $tmp = New-Object System.Drawing.Text.PrivateFontCollection
            $tmp.AddFontFile($reg)
            $Script:FontNames[$key] = $tmp.Families[0].Name
            $tmp.Dispose()
            $Script:Pfc.AddFontFile($reg)
            if (Test-Path $bold) { $Script:Pfc.AddFontFile($bold) }
            if ($Script:HasWinApi) {
                # also visible to GDI, so ordinary WinForms controls can use them
                [EhWin]::AddFontResourceEx($reg, 0x10, [IntPtr]::Zero) | Out-Null
                if (Test-Path $bold) { [EhWin]::AddFontResourceEx($bold, 0x10, [IntPtr]::Zero) | Out-Null }
            }
        } catch { Write-Log "Font $key failed to load: $($_.Exception.Message)" }
    }
}

function Get-FontFamilyObj([string]$key) {
    if ($Script:FamCache.ContainsKey($key)) { return $Script:FamCache[$key] }
    $fam = $null
    if ($Script:FontNames.ContainsKey($key)) {
        $fam = $Script:Pfc.Families | Where-Object { $_.Name -eq $Script:FontNames[$key] } | Select-Object -First 1
    }
    if (-not $fam) {
        $sys = $key
        if ($Script:FontCatalog.Contains($key) -and $Script:FontCatalog[$key].System) { $sys = $Script:FontCatalog[$key].System }
        try { $fam = New-Object System.Drawing.FontFamily($sys) } catch { $fam = $null }
    }
    if (-not $fam) { $fam = New-Object System.Drawing.FontFamily("Segoe UI") }
    $Script:FamCache[$key] = $fam
    return $fam
}

function Get-AvailableFonts {
    $installed = @{}
    foreach ($ff in [System.Drawing.FontFamily]::Families) { $installed[$ff.Name] = $true }
    $out = @()
    foreach ($key in $Script:FontCatalog.Keys) {
        $e = $Script:FontCatalog[$key]
        if ($Script:FontNames.ContainsKey($key) -or ($e.System -and $installed.ContainsKey($e.System))) { $out += $key }
    }
    return $out
}

Load-Fonts

