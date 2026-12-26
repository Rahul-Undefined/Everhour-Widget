# ===========================================================================
#  MAIN WIDGET  (custom drawn on a per-pixel-alpha window)
# ===========================================================================
$Script:IsExpanded   = $false
$Script:LastInteract = Get-Date
$Script:Hover        = ""
$Script:Hits         = @()
$Script:Ready        = $false
$Script:Layered      = $Script:HasWinApi
$Script:F            = @{}
$Script:C            = @{}
$Script:Frame        = $null
$Script:Mode         = "idle"
$Script:Pal          = $null
$Script:DotCache     = @{}
$Script:ListLayer    = $null       # the drawn list + buttons, reused between frames
$Script:ListLayerKey = ""
$Script:ListLayerHits = @()
$Script:BgLayer      = $null       # the card behind it: shadow, gradient, glow, border
$Script:BgLayerKey   = ""
$Script:PointerOver  = $false
$Script:PushFails    = 0
$Script:RenderOk     = $false

$form                 = New-Object System.Windows.Forms.Form
$form.Text            = "Everhour Widget"
$form.FormBorderStyle = "None"
$form.StartPosition   = "Manual"
$form.ShowInTaskbar   = $false
$form.TopMost         = [bool]$Script:Cfg.AlwaysOnTop
$form.Location        = New-Object System.Drawing.Point(-32000, -32000)
$form.Size            = New-Object System.Drawing.Size(10, 10)
Set-DoubleBuffered $form

$Script:SF = @{}
foreach ($align in @("Left", "Right", "Center")) {
    $fmt = New-Object System.Drawing.StringFormat
    $fmt.Alignment = switch ($align) { "Left" { "Near" } "Right" { "Far" } default { "Center" } }
    $fmt.LineAlignment = "Center"
    $fmt.Trimming = "EllipsisCharacter"
    $fmt.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
    $Script:SF[$align] = $fmt
}
$Script:MeasureBmp = New-Object System.Drawing.Bitmap(1, 1)
$Script:MeasureG = [System.Drawing.Graphics]::FromImage($Script:MeasureBmp)
$Script:MeasureG.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit

function New-PxFont([string]$key, [double]$pt, $style = [System.Drawing.FontStyle]::Regular) {
    $px = [single]($pt * 96.0 / 72.0 * $Script:Scale)
    $fam = Get-FontFamilyObj $key
    if (-not $fam.IsStyleAvailable($style)) { $style = [System.Drawing.FontStyle]::Regular }
    try { return New-Object System.Drawing.Font($fam, $px, $style, [System.Drawing.GraphicsUnit]::Pixel) }
    catch { return New-Object System.Drawing.Font("Segoe UI", $px, $style, [System.Drawing.GraphicsUnit]::Pixel) }
}

function A($color, [int]$alpha) { return [System.Drawing.Color]::FromArgb([Math]::Max(0, [Math]::Min(255, $alpha)), $color) }

function Mix($c1, $c2, [double]$t) {
    return [System.Drawing.Color]::FromArgb(
        [int]($c1.R + ($c2.R - $c1.R) * $t), [int]($c1.G + ($c2.G - $c1.G) * $t), [int]($c1.B + ($c2.B - $c1.B) * $t))
}

function New-RoundPath([single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    if ($r -le 0.5) { $p.AddRectangle((New-Object System.Drawing.RectangleF($x, $y, $w, $h))); return $p }
    $r = [Math]::Min($r, [Math]::Min($w, $h) / 2)
    $d = $r * 2
    $p.AddArc($x, $y, $d, $d, 180, 90)
    $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}

function Fill-Round($g, $color, [single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
    if ($w -le 0 -or $h -le 0) { return }
    $p = New-RoundPath $x $y $w $h $r
    $b = New-Object System.Drawing.SolidBrush($color)
    $g.FillPath($b, $p)
    $b.Dispose(); $p.Dispose()
}

function Fill-Circle($g, $color, [single]$cx, [single]$cy, [single]$r) {
    $b = New-Object System.Drawing.SolidBrush($color)
    $g.FillEllipse($b, ($cx - $r), ($cy - $r), (2 * $r), (2 * $r))
    $b.Dispose()
}

function Draw-Text($g, [string]$text, $font, $color, [single]$x, [single]$y, [single]$w, [single]$h, [string]$align = "Left") {
    if ($w -le 1 -or [string]::IsNullOrEmpty($text)) { return }
    $b = New-Object System.Drawing.SolidBrush($color)
    $g.DrawString($text, $font, $b, (New-Object System.Drawing.RectangleF($x, $y, $w, $h)), $Script:SF[$align])
    $b.Dispose()
}

function Measure-W([string]$text, $font) {
    if ([string]::IsNullOrEmpty($text)) { return 0 }
    return $Script:MeasureG.MeasureString($text, $font, (New-Object System.Drawing.SizeF(4000, 400)), $Script:SF["Left"]).Width
}

function Add-Hit([string]$name, [single]$x, [single]$y, [single]$w, [single]$h) {
    $Script:Hits += [pscustomobject]@{ Name = $name; Rect = (New-Object System.Drawing.RectangleF($x, $y, $w, $h)) }
}

# ---------------------------------------------------------------------------
#  MODES + PALETTES
#    work       timer running on a normal task       -> your theme
#    break      running a break task, within allowance -> calm teal gradient
#    overbreak  break allowance used up              -> fast red/orange gradient
#    stopped    no timer running                     -> red gradient, red dot circling
#    idle       connecting / offline / red turned off -> your theme
#  Colours glide from one palette to the next instead of jumping.
# ---------------------------------------------------------------------------
function Get-Mode {
    if ($Script:IsRunning) {
        if (Test-IsBreak $Script:TaskName) {
            $limit = [double]$Script:Cfg.BreakLimitMinutes * 60
            # a break left running since yesterday is over the limit by itself
            if ($limit -gt 0 -and [Math]::Max((Get-BreakTotal), (Get-LiveElapsed)) -gt $limit) { return "overbreak" }
            return "break"
        }
        return "work"
    }
    if (-not $Script:FirstPollDone -or $Script:LastError) { return "idle" }
    if ((Test-ClockOn) -and $Script:ClockState -eq "out" -and $Script:ClockUsed) { return "clockedout" }
    if ($Script:Cfg.RedWhenStopped) { return "stopped" }
    return "idle"
}

function Get-ModePalette([string]$mode) {
    $C = $Script:C
    switch ($mode) {
        "break" {
            return @{ Bg1 = ToColor "#0B3A40"; Bg2 = ToColor "#1B2B5E"; Accent = ToColor "#5EEAD4"; Glow = ToColor "#67E8F9"
                      Task = ToColor "#CCFBF1"; Time = ToColor "#FFFFFF"; Muted = ToColor "#6FB7B0"; Error = $C.Error; Dot = ToColor "#5EEAD4" }
        }
        "overbreak" {
            return @{ Bg1 = ToColor "#7F1D1D"; Bg2 = ToColor "#EA580C"; Accent = ToColor "#FFE4E6"; Glow = ToColor "#FB7185"
                      Task = ToColor "#FFE4E6"; Time = ToColor "#FFFFFF"; Muted = ToColor "#FDA4AF"; Error = ToColor "#FFF1F2"; Dot = ToColor "#FFE4E6" }
        }
        "stopped" {
            return @{ Bg1 = ToColor "#3A0A0F"; Bg2 = ToColor "#B4182C"; Accent = ToColor "#FECDD3"; Glow = ToColor "#F43F5E"
                      Task = ToColor "#FECDD3"; Time = ToColor "#FFFFFF"; Muted = ToColor "#FB7185"; Error = ToColor "#FFF1F2"; Dot = ToColor "#FF4D5E" }
        }
        "clockedout" {
            # off for the day: a calm night-blue, nothing counting
            return @{ Bg1 = ToColor "#11131C"; Bg2 = ToColor "#262B45"; Accent = ToColor "#A5B4FC"; Glow = ToColor "#818CF8"
                      Task = ToColor "#C7D2FE"; Time = ToColor "#E0E7FF"; Muted = ToColor "#6E76A0"; Error = $C.Error; Dot = ToColor "#A5B4FC" }
        }
        default {
            return @{ Bg1 = $C.Back; Bg2 = (Mix $C.Back $C.Accent 0.10); Accent = $C.Accent; Glow = $C.Accent
                      Task = $C.Task; Time = $C.Time; Muted = $C.Idle; Error = $C.Error; Dot = $C.Accent }
        }
    }
}

function Step-Pal($pal, $target, [double]$k) {
    $done = $true
    foreach ($key in @($target.Keys)) {
        $a = $pal[$key]; $b = $target[$key]
        if (-not $a) { $pal[$key] = $b; continue }
        if ([Math]::Abs($a.R - $b.R) + [Math]::Abs($a.G - $b.G) + [Math]::Abs($a.B - $b.B) -le 6) { $pal[$key] = $b; continue }
        $pal[$key] = Mix $a $b $k
        $done = $false
    }
    return $done
}

function Update-ModeAndPalette([switch]$Snap) {
    $prev = $Script:Mode
    $Script:Mode = Get-Mode
    if ($Script:Ready -and $Script:Mode -eq "overbreak" -and $prev -and $prev -ne "overbreak") { Play-Sound "alert" }
    $target = Get-ModePalette $Script:Mode
    if (-not $Script:Pal -or $Snap -or -not $Script:Cfg.Animations) {
        $Script:Pal = @{}; foreach ($k in $target.Keys) { $Script:Pal[$k] = $target[$k] }
        $Script:PalSettled = $true
    } else {
        # time-based easing: the same glide whatever the frame rate
        $now = $Script:Clock.Elapsed.TotalSeconds
        $dt = [Math]::Min(0.2, [Math]::Max(0.001, $now - $Script:PalAt))
        $Script:PalSettled = Step-Pal $Script:Pal $target (1 - [Math]::Exp(-$dt / 0.22))
    }
    $Script:PalAt = $Script:Clock.Elapsed.TotalSeconds
}

function Get-AnimTime {
    if (-not $Script:Cfg.Animations) { return 0.0 }
    if ($Script:FixedAnimT) { return $Script:FixedAnimT }
    return $Script:Clock.Elapsed.TotalSeconds
}

function Apply-Theme {
    $c = $Script:Cfg
    Update-UiPalette
    $Script:C = @{
        Back   = ToColor $c.BackColor
        Task   = ToColor $c.TaskColor
        Time   = ToColor $c.TimeColor
        Accent = ToColor $c.AccentColor
        Idle   = ToColor $c.IdleColor
        Error  = ToColor $c.ErrorColor
    }
    foreach ($old in $Script:F.Values) { try { $old.Dispose() } catch { } }
    $Script:ListLayerKey = ""; $Script:FavLayout = $null
    $fam = [string]$c.FontFamily
    $tfam = if ([string]::IsNullOrWhiteSpace($c.TimerFontFamily)) { $fam } else { [string]$c.TimerFontFamily }
    $sz = $Script:TextSizes[[string]$c.TextSize]
    if (-not $sz) { $sz = $Script:TextSizes["M"] }
    $tm = [double]$sz.Time; $tk = [double]$sz.Task
    $Script:F = @{
        Task      = New-PxFont $fam $tk
        TaskBold  = New-PxFont $fam $tk ([System.Drawing.FontStyle]::Bold)
        Time      = New-PxFont $tfam $tm ([System.Drawing.FontStyle]::Bold)
        TimeBig   = New-PxFont $tfam ($tm * 1.35) ([System.Drawing.FontStyle]::Bold)
        Small     = New-PxFont $fam ([Math]::Max(7, $tk - 1))
        SmallBold = New-PxFont $fam ([Math]::Max(7, $tk - 1.5)) ([System.Drawing.FontStyle]::Bold)
        Caps      = New-PxFont $fam ([Math]::Max(6.5, $tk - 2)) ([System.Drawing.FontStyle]::Bold)
    }
    $form.TopMost = [bool]$c.AlwaysOnTop
    if (-not $Script:Layered) {
        $form.BackColor = $Script:C.Back
        $form.Opacity = [double]$c.Opacity / 100.0
    }
    Set-CaptureHidden $form -Always:($Script:HideTarget -eq 1)
    if ($Script:HideTarget -eq 1) { $form.TopMost = $true }
    Update-ModeAndPalette
    Update-AnimTimer
    Render
}

function Get-FrameMargin { if ($Script:Layered) { return (Px 12) } else { return 0 } }

function Get-ShapeWidth {
    switch ([string]$Script:Cfg.Shape) { "Square" { return (Px $Script:Cfg.SquareSize) } "Large" { return (Px 300) } default { return (Px $Script:Cfg.Width) } }
}

function Get-CollapsedFrameHeight {
    if ($Script:Cfg.Shape -eq "Square") { return (Px $Script:Cfg.SquareSize) + 2 * (Get-FrameMargin) }
    if ($Script:Cfg.Shape -eq "Large") { return (Px 400) + 2 * (Get-FrameMargin) }
    $P = Px 16
    $hT = $Script:F.Task.GetHeight(); $hB = $Script:F.Time.GetHeight()
    $topH = [Math]::Max((Px 38), $hT + $hB - (Px 1))
    $h = $P + $topH + $P + (Px 14)
    return [int][Math]::Ceiling($h) + 2 * (Get-FrameMargin)
}

function Render {
    if (-not $Script:Ready) { return }
    try { Render-Core; $Script:RenderOk = $true }
    catch {
        $Script:RenderOk = $false
        if (-not $Script:RenderLogAt -or ((Get-Date) - $Script:RenderLogAt).TotalMinutes -ge 5) {      # not once per frame
            $Script:RenderLogAt = Get-Date
            Write-Log "Render failed: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)"
        }
    }
}

function Render-Core {
    if ($Script:HideP -ge 0.999) {
        $pk = Build-Peek $Script:Pal $Script:Mode
        Push-Peek $pk
        Push-ExtraPeeks $pk
        $pk.Dispose()
        return
    }
    $slide = 0.0
    if ($Script:HideP -gt 0.001) { $slide = Ease $Script:HideP }
    Push-Frame (Build-Frame $Script:Pal $Script:Mode) $slide
}

# ---------------------------------------------------------------------------
#  AUTO-HIDE: the widget slides into the nearest side edge; a slim pill of
#  dots stays visible and keeps showing the status. Hover it to bring the
#  widget back.
# ---------------------------------------------------------------------------
$Script:HideP = 0.0
$Script:HideTarget = 0
$Script:HideSide = "right"

function Get-AnchorScreen {
    $an = Get-Anchor
    return [System.Windows.Forms.Screen]::FromPoint((New-Object System.Drawing.Point(($an.X + 40), ($an.Y + 20)))).WorkingArea
}

function Start-AutoHide {
    if ($Script:HideTarget -eq 1) { return }
    $wa = Get-AnchorScreen
    $cxw = $form.Left + $form.Width / 2
    $Script:HideSide = if ($cxw -gt ($wa.Left + $wa.Width / 2)) { "right" } else { "left" }
    $Script:HideTarget = 1
    # the edge strip stays above every window, and never shows in a screen share
    $form.TopMost = $true
    Set-CaptureHidden $form -Always
    if (-not $Script:Cfg.Animations) { $Script:HideP = 1.0; Render }
    Update-AnimTimer
}

function Show-FromHide {
    if ($Script:HideTarget -eq 0) { return }
    $Script:HideTarget = 0
    Hide-ExtraPeeks
    $form.TopMost = [bool]$Script:Cfg.AlwaysOnTop
    Set-CaptureHidden $form
    $Script:PeekY = $null
    $Script:LastInteract = Get-Date
    if (-not $Script:Cfg.Animations) { $Script:HideP = 0.0; Render }
    Update-AnimTimer
}

# Opened again while it is already running: slide out of the edge, sit above
# other windows for a few seconds and open the list so it is easy to spot.
$Script:ForwardUntil = $null
function Bring-Forward {
    Show-FromHide
    Place-Form
    $form.TopMost = $true
    $Script:ForwardUntil = (Get-Date).AddSeconds(6)
    $Script:LastInteract = Get-Date
    if (-not $Script:IsExpanded -and $Script:Cfg.Shape -ne "Large") { Set-Expanded $true }
    Render
}

# The strip on every other monitor too: hover any of them and the widget
# slides out on that screen.
$Script:PeekForms = @{}
function Get-PeekForm([string]$dev) {
    $pf = $Script:PeekForms[$dev]
    if ($pf -and -not $pf.IsDisposed) { return $pf }
    $pf = New-Object System.Windows.Forms.Form
    $pf.Text = "Everhour Widget edge"
    $pf.FormBorderStyle = "None"; $pf.ShowInTaskbar = $false; $pf.StartPosition = "Manual"
    $pf.Location = New-Object System.Drawing.Point(-32000, -32000); $pf.Size = New-Object System.Drawing.Size(10, 10)
    $pf.TopMost = $true
    $pf.Tag = $dev
    $pf.Add_MouseMove({ param($s, $e) Reveal-OnScreen ([string]$s.Tag) })
    $pf.Add_MouseDown({ param($s, $e) Reveal-OnScreen ([string]$s.Tag) })
    $null = $pf.Handle
    $ex = [EhWin]::GetWindowLong($pf.Handle, -20) -bor 0x80 -bor 0x08000000 -bor 0x00080000   # tool window, no-activate, layered
    [EhWin]::SetWindowLong($pf.Handle, -20, $ex) | Out-Null
    Set-CaptureHidden $pf -Always
    $Script:PeekForms[$dev] = $pf
    return $pf
}
function Push-ExtraPeeks($bmp) {
    if (-not $Script:Layered -or -not $Script:HasWinApi) { return }
    $an = Get-Anchor
    $mainScr = [System.Windows.Forms.Screen]::FromPoint((New-Object System.Drawing.Point(($an.X + 40), ($an.Y + 20))))
    $mwa = $mainScr.WorkingArea
    $py = if ($Script:PeekY) { $Script:PeekY } else { $mwa.Top + $mwa.Height / 2 }
    $rel = [Math]::Max(0.0, [Math]::Min(1.0, ($py - $mwa.Top) / [Math]::Max(1, $mwa.Height)))
    $seen = @{}
    foreach ($scr in [System.Windows.Forms.Screen]::AllScreens) {
        if ($scr.DeviceName -eq $mainScr.DeviceName) { continue }
        $seen[$scr.DeviceName] = $true
        try {
            $pf = Get-PeekForm $scr.DeviceName
            $wa = $scr.WorkingArea
            $x = if ($Script:HideSide -eq "right") { $wa.Right - $bmp.Width + (Px 4) } else { $wa.Left - (Px 4) }
            $y = [int]($wa.Top + $rel * $wa.Height)
            $y = [Math]::Max($wa.Top, [Math]::Min($y, $wa.Bottom - $bmp.Height))
            [EhWin]::PushLayered($pf.Handle, $bmp, $x, $y) | Out-Null
            [EhWin]::ShowWindow($pf.Handle, 4) | Out-Null    # SW_SHOWNOACTIVATE
        } catch { }
    }
    foreach ($k in @($Script:PeekForms.Keys)) {
        if (-not $seen.ContainsKey($k)) { try { $Script:PeekForms[$k].Dispose() } catch { }; $Script:PeekForms.Remove($k) }
    }
}
function Hide-ExtraPeeks {
    foreach ($pf in $Script:PeekForms.Values) { if ($pf -and -not $pf.IsDisposed) { try { [EhWin]::ShowWindow($pf.Handle, 0) | Out-Null } catch { } } }
}
function Reveal-OnScreen([string]$dev) {
    if ($Script:HideTarget -ne 1) { return }
    $scr = [System.Windows.Forms.Screen]::AllScreens | Where-Object { $_.DeviceName -eq $dev } | Select-Object -First 1
    if ($scr) {
        $mwa = Get-AnchorScreen
        $an = Get-Anchor
        $rel = [Math]::Max(0.0, [Math]::Min(1.0, ($an.Y - $mwa.Top) / [Math]::Max(1, $mwa.Height)))
        $wa = $scr.WorkingArea
        $M = Get-FrameMargin
        $w = (Get-ShapeWidth) + 2 * $M
        $x = if ($Script:HideSide -eq "right") { $wa.Right - $w - (Px 8) + $M } else { $wa.Left + (Px 8) - $M }
        $Script:Anchor = New-Object System.Drawing.Point($x, [int]($wa.Top + $rel * $wa.Height))
        $Script:Cfg.PosX = $Script:Anchor.X; $Script:Cfg.PosY = $Script:Anchor.Y
        Save-Config
    }
    Show-FromHide
}

function Build-Peek($Pal, [string]$Mode) {
    $M = [single](Px 6)
    $w = [single](Px 16); $h = [single](Px 84)
    $at = Get-AnimTime
    $bmp = New-Object System.Drawing.Bitmap([int]($w + 2 * $M), [int]($h + 2 * $M), [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)
    $pulse = 0.5 + 0.5 * [Math]::Sin($at * 2 * [Math]::PI / $(if ($Mode -eq "overbreak") { 1.1 } else { 2.8 }))
    $glowA = if ($Mode -in @("stopped", "overbreak")) { [int](40 + 70 * $pulse) } else { 30 }
    Fill-Round $g (A $Pal.Glow $glowA) 0 0 ($w + 2 * $M) ($h + 2 * $M) (($w + 2 * $M) / 2)
    $rect = New-Object System.Drawing.RectangleF($M, $M, $w, $h)
    $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, (A $Pal.Bg1 245), (A $Pal.Bg2 245), [single]90)
    $pp = New-RoundPath $M $M $w $h ($w / 2)
    $g.FillPath($lg, $pp); $lg.Dispose(); $pp.Dispose()
    $n = 7; $rd = [single](Px 2.4); $cx = $M + $w / 2
    for ($i = 0; $i -lt $n; $i++) {
        $cy = $M + (Px 12) + $i * (($h - (Px 24)) / ($n - 1))
        $a = 60
        switch ($Mode) {
            { $_ -eq "work" -or $_ -eq "break" } {
                $el = Get-LiveTaskToday     # ring follows the big number
                $on = ($i -lt [Math]::Ceiling(($el % 60) / 60.0 * $n))
                if ([int][Math]::Floor($el / 60) % 2 -eq 1) { $on = -not $on }     # alternate laps, no jump at :00
                if ($on) { $a = 240 }
            }
            "overbreak" { $a = [int](80 + 175 * (0.5 + 0.5 * [Math]::Sin($at * 6 - $i * 0.9))) }
            "stopped"   { $head = ($at * 3.0) % $n; $d = [Math]::Abs($i - $head); $a = [int]([Math]::Max(50, 255 - $d * 70)) }
        }
        Fill-Circle $g (A $Pal.Dot $a) $cx $cy $rd
    }
    $g.Dispose()
    return $bmp
}

function Push-Peek($bmp) {
    $wa = Get-AnchorScreen
    $an = Get-Anchor
    $x = if ($Script:HideSide -eq "right") { $wa.Right - $bmp.Width + (Px 4) } else { $wa.Left - (Px 4) }
    $y = [int]($form.Top + $form.Height / 2 - $bmp.Height / 2)
    if ($Script:PeekY) { $y = $Script:PeekY } else { $Script:PeekY = $y }
    $y = [Math]::Max($wa.Top, [Math]::Min($y, $wa.Bottom - $bmp.Height))
    $Script:Hits = @([pscustomobject]@{ Name = "peek"; Rect = (New-Object System.Drawing.RectangleF(0, 0, $bmp.Width, $bmp.Height)) })
    if ($Script:Layered) {
        try { [EhWin]::PushLayered($form.Handle, $bmp, $x, $y) | Out-Null } catch { }
    } else {
        if ($Script:Frame) { $Script:Frame.Dispose() }
        $Script:Frame = $bmp.Clone()
        $form.SetBounds($x, $y, $bmp.Width, $bmp.Height)
        $form.Invalidate()
    }
}

# ---- edge lights: dots evenly spaced along the inside of the card edge,
#      starting at top-centre and running clockwise ----
function Get-EdgeDots([single]$x, [single]$y, [single]$w, [single]$h, [single]$r, [single]$spacing) {
    $key = "$x|$y|$w|$h|$r|$spacing"
    if ($Script:DotCache.ContainsKey($key)) { return $Script:DotCache[$key] }
    $p = New-RoundPath $x $y $w $h $r
    $p.Flatten($null, 0.2)
    $pts = $p.PathPoints
    $p.Dispose()
    $n = $pts.Length
    $cum = New-Object double[] ($n + 1)
    for ($i = 0; $i -lt $n; $i++) {
        $a = $pts[$i]; $b = $pts[($i + 1) % $n]
        $cum[$i + 1] = $cum[$i] + [Math]::Sqrt(($b.X - $a.X) * ($b.X - $a.X) + ($b.Y - $a.Y) * ($b.Y - $a.Y))
    }
    $total = $cum[$n]
    # arc position of top-centre
    $s0 = 0.0; $best = [double]::MaxValue
    for ($i = 0; $i -lt $n; $i++) {
        $d = [Math]::Abs($pts[$i].X - ($x + $w / 2)) + [Math]::Abs($pts[$i].Y - $y) * 4
        if ($d -lt $best) { $best = $d; $s0 = $cum[$i] }
    }
    $count = [Math]::Max(12, [int][Math]::Floor($total / $spacing))
    $step = $total / $count
    $out = New-Object 'System.Drawing.PointF[]' $count
    $seg = 0
    for ($k = 0; $k -lt $count; $k++) {
        $s = ($s0 + $k * $step) % $total
        $seg = 0
        while ($seg -lt $n - 1 -and $cum[$seg + 1] -lt $s) { $seg++ }
        $a = $pts[$seg]; $b = $pts[($seg + 1) % $n]
        $len = $cum[$seg + 1] - $cum[$seg]
        $t = if ($len -gt 0) { ($s - $cum[$seg]) / $len } else { 0 }
        $out[$k] = New-Object System.Drawing.PointF(($a.X + ($b.X - $a.X) * $t), ($a.Y + ($b.Y - $a.Y) * $t))
    }
    if ($Script:DotCache.Count -gt 24) { $Script:DotCache = @{} }
    $Script:DotCache[$key] = $out
    return $out
}

# Fills a run of dots as one path - far cheaper than one call per dot.
function Fill-DotRun($g, $color, $dots, [int]$from, [int]$to, [single]$rd) {
    if ($to -lt $from) { return }
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = 2 * $rd
    for ($i = $from; $i -le $to; $i++) { $p.AddEllipse(($dots[$i].X - $rd), ($dots[$i].Y - $rd), $d, $d) }
    $b = New-Object System.Drawing.SolidBrush($color)
    $g.FillPath($b, $p)
    $b.Dispose(); $p.Dispose()
}

function Draw-EdgeLights($g, $pal, [string]$mode, [single]$W, [single]$H, [single]$R, [double]$at) {
    $ins = [single](Px 6)
    $dots = Get-EdgeDots $ins $ins ($W - 2 * $ins) ($H - 2 * $ins) ([Math]::Max(2, $R - $ins + (Px 1))) ([single](Px 9))
    $n = $dots.Length
    $rd = [single][Math]::Max(1.2, (Px 1.5))
    $dim = A $pal.Muted 55
    switch ($mode) {
        { $_ -eq "work" -or $_ -eq "break" } {
            # One lap per minute, like a seconds hand - while working and on a
            # break alike (the break's allowance is on the bar below). Laps
            # alternate: one lap lights the ring up, the next switches it off
            # behind the head, so the motion never jumps back to empty at :00.
            # In a focus session (or its break) the ring shows the time left
            # draining away instead.
            $el = Get-LiveTaskToday     # ring follows the big number
            $lit = ($el % 60) / 60.0 * $n
            $fillLap = ([int][Math]::Floor($el / 60) % 2 -eq 0)
            if (($mode -eq "work" -and $Script:FocusPhase -eq "focus") -or ($mode -eq "break" -and $Script:FocusPhase -eq "rest")) {
                $lit = (Get-FocusLeft) / [Math]::Max(1, $Script:FocusLen) * ($n - 1); $fillLap = $true
            }
            $full = [int][Math]::Min($n - 1, [Math]::Floor($lit))
            $onA = 235
            if ($mode -eq "break") { $onA = [int](200 + 55 * [Math]::Sin($at * 2 * [Math]::PI / 4)) }    # gentle breathing on a break
            $on = A $pal.Dot $onA
            if ($fillLap) {
                Fill-DotRun $g $on $dots 0 ($full - 1) $rd
                Fill-DotRun $g $dim $dots ($full + 1) ($n - 1) $rd
            } else {
                Fill-DotRun $g $dim $dots 0 ($full - 1) $rd
                Fill-DotRun $g $on $dots ($full + 1) ($n - 1) $rd
            }
            $hd = $dots[$full]
            Fill-Circle $g (A $pal.Dot ([int](110 + 145 * ($lit - [Math]::Floor($lit))))) $hd.X $hd.Y ($rd * 1.15)
            Fill-Circle $g (A $pal.Glow 75) $hd.X $hd.Y ($rd * 2.8)
        }
        "overbreak" {
            # a bright wave chasing round the edge, in 4 brightness bands
            $bands = @(@(), @(), @(), @())
            for ($i = 0; $i -lt $n; $i++) {
                $wv = 0.5 + 0.5 * [Math]::Sin(2 * [Math]::PI * ($i / $n * 3 - $at * 1.2))
                $bands[[Math]::Min(3, [int]($wv * 4))] += $i
            }
            for ($b = 0; $b -lt 4; $b++) {
                if ($bands[$b].Count -eq 0) { continue }
                $p = New-Object System.Drawing.Drawing2D.GraphicsPath
                $rr = $rd * (0.85 + 0.12 * $b); $d = 2 * $rr
                foreach ($i in $bands[$b]) { $p.AddEllipse(($dots[$i].X - $rr), ($dots[$i].Y - $rr), $d, $d) }
                $br = New-Object System.Drawing.SolidBrush((A $pal.Dot (70 + 60 * $b)))
                $g.FillPath($br, $p); $br.Dispose(); $p.Dispose()
            }
        }
        "clockedout" {
            # resting: the whole ring breathes slowly, nothing runs
            $ba = if ($Script:Cfg.Animations) { [int](40 + 45 * (0.5 + 0.5 * [Math]::Sin($at * 2 * [Math]::PI / 6))) } else { 60 }
            Fill-DotRun $g (A $pal.Dot $ba) $dots 0 ($n - 1) $rd
        }
        "stopped" {
            # a red comet running round the edge
            Fill-DotRun $g (A $pal.Dot 45) $dots 0 ($n - 1) $rd
            $head = ($at * 0.28 % 1.0) * $n
            $tail = 9
            for ($k = $tail; $k -ge 0; $k--) {
                $idx = [int]([Math]::Floor($head) - $k)
                $idx = (($idx % $n) + $n) % $n
                $fade = 1.0 - $k / ($tail + 1)
                Fill-Circle $g (A $pal.Dot ([int](255 * $fade))) $dots[$idx].X $dots[$idx].Y ($rd * (0.8 + 0.7 * $fade))
            }
            $hd = $dots[[int][Math]::Floor($head) % $n]
            Fill-Circle $g (A $pal.Glow 90) $hd.X $hd.Y ($rd * 3.2)
        }
        default {
            Fill-DotRun $g $dim $dots 0 ($n - 1) $rd
        }
    }
}

# Little coffee cup with rising steam, for breaks.
function Draw-Cup($g, $color, [single]$x, [single]$y, [single]$s, [double]$at) {
    $pen = New-Object System.Drawing.Pen($color, [single][Math]::Max(1.2, $s * 0.11))
    $pen.StartCap = "Round"; $pen.EndCap = "Round"
    $g.DrawArc($pen, $x, ($y + $s * 0.25), ($s * 0.72), ($s * 0.75), 0, 180)
    $g.DrawLine($pen, $x, ($y + $s * 0.62), ($x + $s * 0.72), ($y + $s * 0.62))
    $g.DrawLine($pen, $x, ($y + $s * 0.45), $x, ($y + $s * 0.62))
    $g.DrawLine($pen, ($x + $s * 0.72), ($y + $s * 0.45), ($x + $s * 0.72), ($y + $s * 0.62))
    $g.DrawArc($pen, ($x + $s * 0.62), ($y + $s * 0.45), ($s * 0.3), ($s * 0.28), -90, 180)
    for ($i = 0; $i -lt 2; $i++) {
        $ph = ($at * 0.8 + $i * 0.5) % 1.0
        $sx = $x + $s * (0.22 + $i * 0.28)
        $sy = $y + $s * 0.38 - $ph * $s * 0.35
        $sp = New-Object System.Drawing.Pen((A $color ([int](200 * (1 - $ph)))), [single][Math]::Max(1, $s * 0.08))
        $g.DrawBezier($sp, $sx, $sy, ($sx + $s * 0.08), ($sy - $s * 0.08), ($sx - $s * 0.08), ($sy - $s * 0.16), $sx, ($sy - $s * 0.24))
        $sp.Dispose()
    }
    $pen.Dispose()
}

# The soft shadow only changes with size and colour, so draw it once and reuse it.
$Script:ShadowCache = @{}
function Get-ShadowLayer([int]$bw, [int]$bh, [int]$M, [single]$W, [single]$H, [single]$R, $color) {
    $key = "$bw|$bh|$R|$($color.ToArgb())"
    if ($Script:ShadowCache.ContainsKey($key)) { return $Script:ShadowCache[$key] }
    if ($Script:ShadowCache.Count -gt 12) {
        foreach ($v in $Script:ShadowCache.Values) { $v.Dispose() }
        $Script:ShadowCache = @{}
    }
    $sb = New-Object System.Drawing.Bitmap($bw, $bh, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $sg = [System.Drawing.Graphics]::FromImage($sb)
    $sg.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $card = New-RoundPath $M $M ($W - 1) ($H - 1) $R
    $sg.SetClip($card, [System.Drawing.Drawing2D.CombineMode]::Exclude)
    $shadow = New-Object System.Drawing.SolidBrush($color)
    for ($i = [int]$M; $i -ge 1; $i--) {
        $sp = New-RoundPath ($M - $i) ($M - $i + (Px 2)) ($W - 1 + 2 * $i) ($H - 1 + 2 * $i) ($R + $i)
        $sg.FillPath($shadow, $sp); $sp.Dispose()
    }
    $shadow.Dispose(); $card.Dispose(); $sg.Dispose()
    $Script:ShadowCache[$key] = $sb
    return $sb
}

function Build-Frame($Pal, [string]$Mode) {
    $F = $Script:F; $cfg = $Script:Cfg
    $at = Get-AnimTime
    $isLarge = ($cfg.Shape -eq "Large")
    $square = ($cfg.Shape -eq "Square" -or $isLarge)
    $expanded = $Script:IsExpanded -or $isLarge
    $M = Get-FrameMargin
    $P = [single](Px 16)
    $R = [single]$(if ($square) { Px 24 } else { Px 16 })
    $hT = [single]$F.Task.GetHeight(); $hB = [single]$F.Time.GetHeight(); $hS = [single]$F.Small.GetHeight()
    $hC = [single]$F.Caps.GetHeight()
    $target = [double]$cfg.DailyTargetHours
    $showToday = [bool]$cfg.ShowTodayTotal
    $now = Get-Date
    $today = Get-TodayTotal
    $hasToday = $Script:RecordsLoaded -or $Script:IsRunning
    $isBreak = ($Mode -eq "break" -or $Mode -eq "overbreak")
    $breakSec = if ($isBreak) { [Math]::Max((Get-BreakTotal), (Get-LiveElapsed)) } else { 0 }
    $limit = [double]$cfg.BreakLimitMinutes * 60
    $showBar = ($showToday -and $target -gt 0) -or ($isBreak -and $limit -gt 0)
    $stoppedShow = ($Mode -eq "stopped")
    $offSince = Get-OffSince
    $clockBtn = Test-ClockOn

    # ---------- what goes where ----------
    if ($square) {
        $W = if ($isLarge) { [single](Px 300) } else { [single](Px $cfg.SquareSize) }
        if ($expanded) { $W = [single][Math]::Max($W, (Px 290)) }
        $btnD = [single](Px 34)
        $btnX = $W - $P - $btnD; $btnY = $P - (Px 2)
        $capsRect = @(($P + (Px 2)), $P, ($btnX - $P - (Px 8)), ($btnD - (Px 4)))
        $timeFont = $F.TimeBig
        if ((Measure-W "00:00:00" $timeFont) -gt ($W - 2 * $P)) { $timeFont = $F.Time }
        $hTime = [single]$timeFont.GetHeight()
        $stackH = ($hT - (Px 2)) + ($hTime - (Px 4)) + $hS
        $top = $btnY + $btnD
        if ($expanded) {
            # open: the block sits right under the top row, list follows
            $taskY = $top + (Px 8)
            $timeY = $taskY + $hT - (Px 2)
            $todayY = $timeY + $hTime - (Px 4)
            $barY = $todayY + $hS + (Px 10)
            $y = $barY + (Px 4)
            $collapsedBottom = $y + $P
        } else {
            # closed square: the block is centred between the top row and the bar
            $sqH = [single](Px $cfg.SquareSize)
            $barY = $sqH - $P - (Px 4)
            $taskY = $top + ($barY - (Px 6) - $top - $stackH) / 2
            $timeY = $taskY + $hT - (Px 2)
            $todayY = $timeY + $hTime - (Px 4)
            $y = $sqH - $P
            $collapsedBottom = $sqH
        }
        $line1 = @(($P + (Px 2)), $taskY, ($W - 2 * $P), $hT)
        $timeRect = @(($P - (Px 1)), $timeY, ($W - 2 * $P), $hTime)
    } else {
        $W = [single](Px $cfg.Width)
        $btnD = [single](Px 40)
        $topH = [single][Math]::Max($btnD, $hT + $hB - (Px 1))
        $btnX = $P; $btnY = $P + ($topH - $btnD) / 2
        $x0 = $P + $btnD + (Px 12)
        $line1Y = $P + ($topH - ($hT + $hB - (Px 1))) / 2
        $line1 = @($x0, $line1Y, ($W - $P - $x0), $hT)
        $timeFont = $F.Time; $hTime = $hB
        $timeRect = @(($x0 - (Px 1)), ($line1Y + $hT - (Px 1)), ($W - $P - $x0), $hB)
        $y = $P + $topH
        $barY = $y + (Px 10)
        $y = $barY + (Px 4)
        $collapsedBottom = $y + $P
    }
    $expStart = $y

    $rows = @(); $more = 0
    $rowH = $hT + (Px 11)
    $btnH = [single](Px 30)
    $grpH = $hS + (Px 14)
    if ($expanded) {
        # TODAY and THIS WEEK are groups; at most one is open, showing 5 rows
        # that scroll, so the widget never grows past one open group
        $open = [string]$Script:OpenGroup
        $listAll = @()
        if ($open -eq "today") { $listAll = @(Get-BreakdownRows) } elseif ($open -eq "week") { $listAll = @(Get-WeekRows) }
        $vis = [Math]::Min(5, $listAll.Count)
        $maxScroll = [Math]::Max(0, $listAll.Count - 5)
        $scroll = [int][Math]::Max(0, [Math]::Min($Script:ListScroll, $maxScroll))
        $Script:ListScroll = $scroll
        $listH = if ($vis -eq 0) { $hT + (Px 8) } else { $vis * $rowH }
        $y += (Px 12) + 1 + (Px 6) + 2 * $grpH
        if ($open) { $y += $listH + (Px 4) }
        $favL = Get-FavLayout $W $P
        if ($favL) { $y += $hS + (Px 6) + $favL.H + (Px 10) }
        $y += (Px 6) + $btnH
        $H = [single][Math]::Ceiling($y + $P)
    } else {
        $H = [single][Math]::Ceiling($collapsedBottom)
    }
    $bw = [int]($W + 2 * $M); $bh = [int]($H + 2 * $M)
    $bmp = New-Object System.Drawing.Bitmap($bw, $bh, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $g.Clear([System.Drawing.Color]::Transparent)
    $Script:Hits = @()

    $pulse = 0.5 + 0.5 * [Math]::Sin($at * 2 * [Math]::PI / $(if ($Mode -eq "overbreak") { 1.1 } else { 3.2 }))

    # Shadow, gradient, glow and border: drawn on their own picture and reused.
    # They drift slowly, so a few redraws a second look the same as every frame.
    $bgRate = switch ($Mode) { "overbreak" { 6 } "stopped" { 3 } "break" { 3 } default { 1 } }
    $bgKey = "$bw|$bh|$R|$Mode|$($cfg.Opacity)|$($Script:Layered)|$($Pal.Bg1.ToArgb())|$($Pal.Bg2.ToArgb())|$($Pal.Glow.ToArgb())|$([Math]::Floor($at * $bgRate))"
    if (-not $Script:BgLayer -or $Script:BgLayerKey -cne $bgKey) {
    $gFrame = $g
    $layer = New-Object System.Drawing.Bitmap($bw, $bh, [System.Drawing.Imaging.PixelFormat]::Format32bppPArgb)
    $g = [System.Drawing.Graphics]::FromImage($layer)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

    # ---------- soft shadow ----------
    $card = New-RoundPath $M $M ($W - 1) ($H - 1) $R
    if ($M -gt 0) {
        $sc = [System.Drawing.Color]::FromArgb(7, 0, 0, 0)
        if ($Mode -eq "stopped" -or $Mode -eq "overbreak") { $sc = [System.Drawing.Color]::FromArgb(6 + 2 * [int]([Math]::Round(3 * $pulse)), 200, 20, 40) }
        $g.DrawImageUnscaled((Get-ShadowLayer $bw $bh $M $W $H $R $sc), 0, 0)
    }

    # ---------- gradient background (flows in break / red modes) ----------
    $bgAlpha = 255
    if ($Script:Layered) { $bgAlpha = [int](255 * [double]$cfg.Opacity / 100.0) }
    if ($Mode -ne "work" -and $Mode -ne "idle") { $bgAlpha = [Math]::Max($bgAlpha, 236) }
    $gr = New-Object System.Drawing.RectangleF($M, $M, ($W * 0.9), $H)
    $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush($gr, (A $Pal.Bg1 $bgAlpha), (A $Pal.Bg2 $bgAlpha), [single]25)
    $lg.WrapMode = [System.Drawing.Drawing2D.WrapMode]::TileFlipXY
    if ($Mode -ne "work" -and $Mode -ne "idle") {
        $speed = if ($Mode -eq "overbreak") { 0.45 } elseif ($Mode -eq "stopped") { 0.12 } else { 0.08 }
        $lg.TranslateTransform([single](($at * $speed * $W * 1.8) % ($W * 1.8)), 0)
    }
    $g.FillPath($lg, $card); $lg.Dispose()

    # drifting glow
    $ga = switch ($Mode) { "work" { 30 } "break" { [int](30 + 30 * $pulse) } "overbreak" { [int](40 + 80 * $pulse) } "stopped" { [int](30 + 45 * $pulse) } default { 14 } }
    $gx = $M + $W * (0.5 + 0.42 * [Math]::Sin($at * 0.45)); $gy = $M + $H * (0.35 + 0.25 * [Math]::Cos($at * 0.6))
    $gr2 = [single]([Math]::Max($W, $H) * 0.62)
    $gpath = New-Object System.Drawing.Drawing2D.GraphicsPath
    $gpath.AddEllipse(($gx - $gr2), ($gy - $gr2), (2 * $gr2), (2 * $gr2))
    $pg = New-Object System.Drawing.Drawing2D.PathGradientBrush($gpath)
    $pg.CenterColor = A $Pal.Glow $ga
    $pg.SurroundColors = [System.Drawing.Color[]]@((A $Pal.Glow 0))
    $g.SetClip($card)
    $g.FillPath($pg, $gpath)
    $g.ResetClip()
    $pg.Dispose(); $gpath.Dispose()

    $edge = if (IsLight $Pal.Bg1) { [System.Drawing.Color]::FromArgb(30, 0, 0, 0) } else { [System.Drawing.Color]::FromArgb(26, 255, 255, 255) }
    $ew = [single]1
    if ($Mode -eq "stopped" -or $Mode -eq "overbreak") { $edge = A $Pal.Glow ([int](70 + 110 * $pulse)); $ew = [single]1.5 }
    $pen = New-Object System.Drawing.Pen($edge, $ew); $g.DrawPath($pen, $card); $pen.Dispose()
    $card.Dispose()
    $g.Dispose(); $g = $gFrame
    if ($Script:BgLayer) { $Script:BgLayer.Dispose() }
    $Script:BgLayer = $layer; $Script:BgLayerKey = $bgKey
    }
    $g.DrawImageUnscaled($Script:BgLayer, 0, 0)

    $g.TranslateTransform($M, $M)

    # ---------- edge lights ----------
    if ($cfg.EdgeLights) { Draw-EdgeLights $g $Pal $Mode $W $H $R $at }

    # ---------- start / stop button ----------
    $cx = $btnX + $btnD / 2; $cy = $btnY + $btnD / 2
    $hovBtn = ($Script:Hover -eq "toggle")
    if ($Script:LastError -eq "AUTH") {
        Fill-Circle $g (A $Pal.Error $(if ($hovBtn) { 90 } else { 55 })) $cx $cy ($btnD / 2)
        Draw-Text $g "!" $F.TaskBold $Pal.Error ($cx - $btnD / 2) ($cy - $btnD / 2) $btnD $btnD "Center"
    } elseif ($Script:IsRunning) {
        $fillC = $Pal.Accent; if ($hovBtn) { $fillC = Mix $Pal.Accent ([System.Drawing.Color]::White) 0.2 }
        Fill-Circle $g (A $Pal.Glow 50) $cx $cy ($btnD / 2 + (Px 3))
        Fill-Circle $g $fillC $cx $cy ($btnD / 2)
        $sq = $btnD * 0.30
        Fill-Round $g $Pal.Bg1 ($cx - $sq / 2) ($cy - $sq / 2) $sq $sq (Px 2)
    } elseif ($Mode -eq "clockedout") {
        # clock face: click to clock in
        Fill-Circle $g (A $Pal.Accent $(if ($hovBtn) { 90 } else { 48 })) $cx $cy ($btnD / 2)
        $cr = $btnD * 0.24
        $cpen = New-Object System.Drawing.Pen($Pal.Accent, [single][Math]::Max(1.5, (Px 1.8)))
        $cpen.StartCap = "Round"; $cpen.EndCap = "Round"
        $g.DrawEllipse($cpen, ($cx - $cr), ($cy - $cr), (2 * $cr), (2 * $cr))
        $g.DrawLine($cpen, $cx, $cy, $cx, ($cy - $cr * 0.62))
        $g.DrawLine($cpen, $cx, $cy, ($cx + $cr * 0.5), ($cy + $cr * 0.18))
        $cpen.Dispose()
    } else {
        $breathe = 1.0
        if ($Mode -eq "stopped") { $breathe = 1.0 + 0.06 * $pulse }
        $rr = $btnD / 2 * $breathe
        Fill-Circle $g (A $Pal.Accent $(if ($hovBtn) { 90 } else { 48 })) $cx $cy $rr
        $tri = $btnD * 0.17
        $pts = [System.Drawing.PointF[]]@(
            (New-Object System.Drawing.PointF(($cx - $tri * 0.8), ($cy - $tri * 1.15))),
            (New-Object System.Drawing.PointF(($cx - $tri * 0.8), ($cy + $tri * 1.15))),
            (New-Object System.Drawing.PointF(($cx + $tri * 1.25), $cy)))
        $tb = New-Object System.Drawing.SolidBrush($Pal.Accent); $g.FillPolygon($tb, $pts); $tb.Dispose()
    }
    Add-Hit "toggle" ($btnX + $M) ($btnY + $M) $btnD $btnD

    # ---------- quick controls: comment + privacy eye in one pill ----------
    # Grouped in a soft capsule inside the content area - well clear of the
    # edge lights - so they read as one small control, not loose glyphs.
    # Large / Square: in the top row, left of the round button.
    # Wide: at the right end of the task line.
    $slots = @()
    if ($Script:IsRunning) { $slots += "note" }        # comment on the running entry
    $slots += "eye"
    $slotW = [single](Px 26); $pillH = [single](Px 22); $pPad = [single](Px 2)
    $pillW = $slots.Count * $slotW + 2 * $pPad
    if ($square) { $pillR = $btnX - (Px 8); $pcy = $btnY + $btnD / 2 }
    else { $pillR = $line1[0] + $line1[2]; $pcy = $line1[1] + $hT / 2 }
    $pillX = $pillR - $pillW; $pillY = $pcy - $pillH / 2
    Fill-Round $g (A $Pal.Muted 34) $pillX $pillY $pillW $pillH ($pillH / 2)
    $es = [single](Px 7)
    for ($si = 0; $si -lt $slots.Count; $si++) {
        $nm = $slots[$si]
        $sx = $pillX + $pPad + $si * $slotW + $slotW / 2
        $hov = ($Script:Hover -eq $nm)
        if ($si -gt 0) {     # hairline between the two
            $dp = New-Object System.Drawing.Pen((A $Pal.Muted 60), 1)
            $g.DrawLine($dp, ($sx - $slotW / 2), ($pillY + (Px 6)), ($sx - $slotW / 2), ($pillY + $pillH - (Px 6))); $dp.Dispose()
        }
        if ($hov) { Fill-Circle $g (A $Pal.Muted 80) $sx $pcy ($pillH / 2 - (Px 2)) }
        $ic = if ($nm -eq "eye" -and $cfg.PrivacyMode) { $Pal.Accent } elseif ($hov) { $Pal.Time } else { $Pal.Task }
        if ($nm -eq "note") {
            # filled bubble = this entry already has a comment
            $has = -not [string]::IsNullOrWhiteSpace([string]$Script:TimerComment)
            Draw-Bubble $g $(if ($has -and -not $hov) { $Pal.Accent } else { $ic }) $sx $pcy $es $has
        } else { Draw-Eye $g $ic $sx $pcy $es ([bool]$cfg.PrivacyMode) }
        Add-Hit $nm ($sx - $slotW / 2 + $M) ($pillY + $M) $slotW $pillH
    }
    if ($square) { $capsRect[2] = [single][Math]::Max(0, $pillX - (Px 8) - $capsRect[0]) }
    $quickLeft = $pillX

    # ---------- status chip ----------
    $chip = ""; $chipC = $Pal.Error; $chipHit = ""
    if ($Script:Toast -and $now -lt $Script:ToastUntil) {
        $chip = $Script:Toast
        $chipC = if ($Script:ToastIsError) { $Pal.Error } else { $Pal.Accent }
    } elseif ($Script:LastError -eq "OFFLINE") { $chip = "offline" }
    elseif ($Script:LastError -eq "RATE") { $chip = "slowing down" }
    elseif ($Script:LastError -eq "AUTH") { $chip = "key rejected" }
    elseif ($Script:UpdateAvail) { $chip = "Update to v$($Script:UpdateAvail.Version)"; $chipC = $Pal.Accent; $chipHit = "update" }
    elseif ($Script:FocusPhase -and -not $square) { $chip = (Get-FocusLabel).ToLower(); $chipC = $Pal.Accent }

    # ---------- texts ----------
    $l1 = ""; $l1C = $Pal.Task; $l1F = $F.Task
    if ($hovBtn -and $Script:LastError -eq "AUTH") { $l1 = "Click to enter your API token"; $l1C = $Pal.Error }
    # hovering a quick control: the task line says what it does
    elseif ($Script:Hover -eq "note") {
        $cm = [string]$Script:TimerComment
        $l1 = if ($cm.Trim()) { "Comment: " + $(if ($cfg.PrivacyMode) { Hide-Name $cm } else { $cm }) } else { "Add a comment to this entry" }
        $l1C = $Pal.Accent
    }
    elseif ($Script:Hover -eq "eye") { $l1 = if ($cfg.PrivacyMode) { "Show names and times" } else { "Hide names and times" }; $l1C = $Pal.Accent }
    elseif ($hovBtn -and $Script:IsRunning) { $l1 = "Stop timer"; $l1C = $Pal.Accent }
    elseif ($hovBtn -and $Mode -eq "clockedout") { $l1 = "Clock in"; $l1C = $Pal.Accent }
    elseif ($hovBtn) {
        $l1C = $Pal.Accent
        $l1 = if ($cfg.LastTaskId) { "Resume  " + $cfg.LastTaskName } else { "Start a timer" }
    }
    elseif ($Mode -eq "overbreak") { $l1 = "Break over by " + (Format-Short ($breakSec - $limit)); $l1F = $F.TaskBold }
    elseif ($Script:IsRunning) { $l1 = $Script:TaskName }
    elseif (-not $Script:FirstPollDone -and -not $Script:LastError) { $l1 = "Connecting to Everhour..."; $l1C = $Pal.Muted }
    elseif ($stoppedShow) { $l1 = "Timer off since " + $offSince.ToString("h:mm tt"); $l1C = $Pal.Task }
    elseif ($Mode -eq "clockedout") {
        $l1 = if ($Script:ClockOutAt) { "Clocked out at " + $Script:ClockOutAt.ToString("h:mm tt") } else { "Not clocked in yet" }
        $l1C = $Pal.Task
    }
    else { $l1 = "Not tracking"; $l1C = $Pal.Muted }

    $timeText = Format-HMS 0
    $timeC = A $Pal.Time 115
    # Running: the big number is the task's whole day (what Everhour shows),
    # and "session" shows this run on its own - only when the two differ,
    # i.e. you came back to a task that already had time today.
    $sessText = ""
    if ($Script:IsRunning) {
        $timeText = Format-HMS (Get-LiveTaskToday); $timeC = $Pal.Time
        if ((Get-TaskEarlier) -ge 30) { $sessText = Hide-Num (Format-HMS (Get-LiveElapsed)) }
    }
    elseif ($stoppedShow) { $timeText = Format-HMS (($now - $offSince).TotalSeconds); $timeC = $Pal.Time }
    if ($cfg.PrivacyMode) {
        if ($Script:TaskName -and $l1 -eq $Script:TaskName) { $l1 = Hide-Name $l1 }
        elseif ($l1 -like "Resume  *") { $l1 = "Resume  " + (Hide-Name $cfg.LastTaskName) }
        $l1 = Hide-Num $l1
        $timeText = Hide-Num $timeText
    }

    if ($square) {
        $caps = switch ($Mode) { "work" { "TRACKING" } "break" { "ON BREAK" } "overbreak" { "BREAK OVER" } "stopped" { "TIMER OFF" } "clockedout" { "CLOCKED OUT" } default { "EVERHOUR" } }
        if ($Script:FocusPhase) { $caps = (Get-FocusLabel).ToUpper() }
        $cxp = $capsRect[0]
        if ($isBreak) { Draw-Cup $g $Pal.Accent $cxp ($capsRect[1] + (Px 6)) ([single](Px 15)) $at; $cxp += (Px 20) }
        elseif ($Mode -eq "work" -or $Mode -eq "stopped") {
            $da = if ($Mode -eq "work") { 255 } else { [int](120 + 135 * $pulse) }
            Fill-Circle $g (A $Pal.Dot $da) ($cxp + (Px 4)) ($capsRect[1] + $capsRect[3] / 2) ([single](Px 3.5)); $cxp += (Px 13)
        }
        if ($chip) {
            if ($chipHit) {
                $pw = [Math]::Min((Measure-W $chip $F.SmallBold) + (Px 14), $capsRect[0] + $capsRect[2] - $cxp)
                $ph = $hS + (Px 6); $py0 = $capsRect[1] + ($capsRect[3] - $ph) / 2
                Fill-Round $g (A $chipC $(if ($Script:Hover -eq $chipHit) { 90 } else { 50 })) ($cxp - (Px 4)) $py0 $pw $ph ($ph / 2)
                Draw-Text $g $chip $F.SmallBold $Pal.Time ($cxp - (Px 4)) $py0 $pw $ph "Center"
                Add-Hit $chipHit ($cxp - (Px 4) + $M) ($py0 + $M) $pw $ph
            } else {
                Draw-Text $g $chip $F.SmallBold $chipC $cxp $capsRect[1] ($capsRect[0] + $capsRect[2] - $cxp) $capsRect[3] "Left"
            }
        } else {
            # a label cut to "TRACKI..." looks broken: if it doesn't fit, the status dot speaks alone
            $capW = $capsRect[0] + $capsRect[2] - $cxp
            if ((Measure-W $caps $F.Caps) -le $capW) { Draw-Text $g $caps $F.Caps $Pal.Muted $cxp $capsRect[1] $capW $capsRect[3] "Left" }
        }
        if ($stoppedShow -and -not $hovBtn) { $l1 = Hide-Num ("Off since " + $offSince.ToString("h:mm tt")) }
        Draw-Text $g $l1 $l1F $l1C $line1[0] $line1[1] $line1[2] $line1[3] "Left"
        Draw-Text $g $timeText $timeFont $timeC $timeRect[0] $timeRect[1] $timeRect[2] $timeRect[3] "Left"
        $rowW = $W - 2 * $P
        # this session, right-aligned on the day row: "session 0:12:03",
        # or just "now 0:12:03" when the row is tight
        $sessW = 0; $sessLbl = ""
        if ($sessText) {
            $sv = Measure-W $sessText $F.SmallBold
            $sessLbl = "session "; $sessW = (Measure-W $sessLbl $F.Small) + $sv
        }
        if ($showToday -or $isBreak) {
            $main = ""; $suffix = ""; $short = ""
            if ($Mode -eq "overbreak") { $main = "+" + (Format-Short ($breakSec - $limit)); $suffix = "  over break"; $short = " over" }
            elseif ($isBreak) { $main = Format-Short $breakSec; $suffix = "  of " + (Format-Short $limit) + " break"; $short = " / " + (Format-Short $limit) }
            else {
                $main = if ($hasToday) { Format-Short $today } else { "--" }
                $suffix = if ($target -gt 0) { "  of " + (Format-Target $target) + " today" } else { "  today" }
                $short = if ($target -gt 0) { " / " + (Format-Target $target) } else { "" }
            }
            $main = Hide-Num $main; $suffix = Hide-Num $suffix; $short = Hide-Num $short
            $mw = Measure-W $main $F.SmallBold
            $gapS = [single](Px 10)
            if ($sessText) {
                # make room: shorter day suffix first, then the shorter label
                if ($mw + (Measure-W $suffix $F.Small) + $gapS + $sessW -gt $rowW) { $suffix = $short }
                if ($mw + (Measure-W $suffix $F.Small) + $gapS + $sessW -gt $rowW) { $sessLbl = "now "; $sessW = (Measure-W $sessLbl $F.Small) + (Measure-W $sessText $F.SmallBold) }
                if ($mw + (Measure-W $suffix $F.Small) + $gapS + $sessW -gt $rowW) { $suffix = "" }
            }
            Draw-Text $g $main $F.SmallBold $Pal.Task $P $todayY ($mw + (Px 2)) $hS "Left"
            Draw-Text $g $suffix $F.Small $Pal.Muted ($P + $mw) $todayY ($rowW - $mw - $sessW) $hS "Left"
        }
        if ($sessText) {
            $sv = Measure-W $sessText $F.SmallBold
            Draw-Text $g $sessText $F.SmallBold $Pal.Accent ($W - $P - $sv) $todayY ($sv + (Px 2)) $hS "Right"
            $lw = Measure-W $sessLbl $F.Small
            Draw-Text $g $sessLbl $F.Small $Pal.Muted ($W - $P - $sv - $lw) $todayY ($lw + (Px 1)) $hS "Right"
        }
    } else {
        $lineR = $quickLeft - (Px 8)       # task name and chip stop before the control pill
        if ($chip) {
            $cw = (Measure-W $chip $F.Small) + (Px 10)
            $ch = $hS + (Px 2)
            $chX = $lineR - $cw; $chY = $line1[1] + ($hT - $ch) / 2
            Fill-Round $g (A $chipC 38) $chX $chY $cw $ch ($ch / 2)
            Draw-Text $g $chip $F.Small $chipC $chX $chY $cw $ch "Center"
            if ($chipHit) { Add-Hit $chipHit ($chX + $M) ($chY + $M) $cw $ch }
            $lineR = $chX - (Px 6)
        }
        $lx = $line1[0]
        if ($isBreak -and -not $hovBtn) { Draw-Cup $g $Pal.Accent $lx ($line1[1] + (Px 1)) ([single](Px 13)) $at; $lx += (Px 18) }
        Draw-Text $g $l1 $l1F $l1C $lx $line1[1] ($lineR - $lx) $hT "Left"

        $timeW = Measure-W $timeText $timeFont
        Draw-Text $g $timeText $timeFont $timeC $timeRect[0] $timeRect[1] ($timeW + (Px 4)) $hB "Left"

        if ($showToday -or $isBreak) {
            if ($Mode -eq "overbreak") { $main = "+" + (Format-Short ($breakSec - $limit)); $suffix = " over" }
            elseif ($isBreak) { $main = Format-Short $breakSec; $suffix = " / " + (Format-Short $limit) }
            else {
                $main = if ($hasToday) { Format-Short $today } else { "--" }
                $suffix = if ($target -gt 0) { " / " + (Format-Target $target) } else { " today" }
            }
            $main = Hide-Num $main; $suffix = Hide-Num $suffix
            $sw = Measure-W $suffix $F.Small
            $mw = Measure-W $main $F.SmallBold
            $xr = $W - $P
            $avail = $xr - ($timeRect[0] + $timeW + (Px 10))
            if ($avail -ge ($sw + $mw)) {
                $ly = $timeRect[1] + $hB - $hS - (Px 6)
                Draw-Text $g $suffix $F.Small $Pal.Muted ($xr - $sw) $ly ($sw + (Px 1)) $hS "Right"
                Draw-Text $g $main $F.SmallBold $Pal.Task ($xr - $sw - $mw) $ly $mw $hS "Right"
            }
        }
    }

    # ---------- Wide: this session at the right end of the bar row ----------
    $barCut = [single]0
    if (-not $square -and $sessText) {
        $sv = Measure-W $sessText $F.SmallBold
        $lbl = "session "; $lw = Measure-W $lbl $F.Small
        $sy = $barY + (Px 2) - $hS / 2
        Draw-Text $g $sessText $F.SmallBold $Pal.Accent ($W - $P - $sv) $sy ($sv + (Px 2)) $hS "Right"
        Draw-Text $g $lbl $F.Small $Pal.Muted ($W - $P - $sv - $lw) $sy ($lw + (Px 1)) $hS "Right"
        $barCut = $sv + $lw + (Px 10)
    }

    # ---------- progress bar: day target, or break allowance ----------
    if ($showBar) {
        $bx = $P; $bwid = $W - 2 * $P - $barCut; $bhgt = [single](Px 4)
        Fill-Round $g (A $Pal.Muted 60) $bx $barY $bwid $bhgt ($bhgt / 2)
        $frac = 0.0
        if ($isBreak) { $frac = [Math]::Min(1.0, $breakSec / [Math]::Max(1, $limit)) }
        elseif ($hasToday) { $frac = [Math]::Min(1.0, $today / ($target * 3600.0)) }
        if ($frac -gt 0) {
            $fw = [single][Math]::Max($bhgt, $bwid * $frac)
            Fill-Round $g $Pal.Accent $bx $barY $fw $bhgt ($bhgt / 2)
            if ($Mode -eq "overbreak") {
                # moving warning stripes
                $clipP = New-RoundPath $bx $barY $fw $bhgt ($bhgt / 2)
                $g.SetClip($clipP)
                $spen = New-Object System.Drawing.Pen((A $Pal.Bg1 170), [single](Px 2))
                $off = ($at * (Px 18)) % (Px 8)
                for ($sx = $bx - (Px 8) + $off; $sx -lt $bx + $fw; $sx += (Px 8)) { $g.DrawLine($spen, $sx, ($barY + $bhgt), ($sx + (Px 4)), $barY) }
                $spen.Dispose(); $g.ResetClip(); $clipP.Dispose()
            } elseif ($Script:PointerOver -and $Script:Cfg.Animations -and ($Mode -eq "work" -or $Mode -eq "break")) {
                # shimmer sliding along the filled part, while the pointer is here
                $sh = ($at % 2.6) / 2.6
                $sx = $bx - (Px 40) + ($fw + (Px 80)) * $sh
                $clipP = New-RoundPath $bx $barY $fw $bhgt ($bhgt / 2)
                $g.SetClip($clipP)
                $srect = New-Object System.Drawing.RectangleF($sx, $barY, (Px 40), $bhgt)
                $slg = New-Object System.Drawing.Drawing2D.LinearGradientBrush($srect, (A ([System.Drawing.Color]::White) 0), (A ([System.Drawing.Color]::White) 150), [single]0)
                $blend = New-Object System.Drawing.Drawing2D.Blend(3)
                $blend.Factors = [single[]]@(0, 1, 0); $blend.Positions = [single[]]@(0, 0.5, 1)
                $slg.Blend = $blend
                $g.FillRectangle($slg, $srect)
                $slg.Dispose(); $g.ResetClip(); $clipP.Dispose()
            }
        }
    }

    # ---------- expanded: today's breakdown, week, buttons ----------
    # The costliest part to draw and it changes about once a minute, so it is
    # kept as a ready picture and redrawn only when something in it changed.
    $listKey = ""
    if ($expanded) {
        $kb = New-Object System.Text.StringBuilder
        [void]$kb.Append("$bw|$bh|$expStart|$open|$scroll|$($listAll.Count)|$($Script:Hover)|$($cfg.PrivacyMode)|$Mode|$square|$clockBtn|$($Script:ClockState)|$($Script:IsRunning)|$($Script:TaskId)|$($Script:RecordsLoaded)|$($Script:WeekLoaded)|$hasToday|$(Format-Short $today)|$(Format-Short (Get-WeekTotal))")
        foreach ($k in @("Bg1", "Accent", "Task", "Time", "Muted")) { [void]$kb.Append("|" + $Pal[$k].ToArgb()) }
        $kMax = if ($listAll.Count) { [Math]::Max(1, $listAll[0].Sec) } else { 1 }
        for ($r = $scroll; $r -lt $scroll + $vis; $r++) { $row = $listAll[$r]; [void]$kb.Append("|$($row.Id):$($row.Name):$(Format-Short $row.Sec):$([int](200 * $row.Sec / $kMax)):$($row.Running)") }
        if ($favL) { foreach ($it in $favL.Items) { [void]$kb.Append("|$($it.Id):$($it.Name)") } }
        $listKey = $kb.ToString()
    }
    if ($expanded -and $Script:ListLayer -and $Script:ListLayerKey -ceq $listKey) {
        $g.DrawImageUnscaled($Script:ListLayer, -$M, -$M)
        $Script:Hits += $Script:ListLayerHits
    } elseif ($expanded) {
        $gFrame = $g; $hitsBefore = $Script:Hits; $Script:Hits = @()
        $layer = New-Object System.Drawing.Bitmap($bw, $bh, [System.Drawing.Imaging.PixelFormat]::Format32bppPArgb)
        $g = [System.Drawing.Graphics]::FromImage($layer)
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
        $g.TranslateTransform($M, $M)
        $ey = $expStart + (Px 12)
        $lp = New-Object System.Drawing.Pen((A $Pal.Muted 70), 1)
        $g.DrawLine($lp, $P, $ey, ($W - $P), $ey); $lp.Dispose()
        $ey += 1 + (Px 6)
        $Script:RowNames = @{}
        foreach ($grp in @("today", "week")) {
            $isOpen = ($open -eq $grp)
            $hovG = ($Script:Hover -eq "grp:$grp")
            if ($hovG) { Fill-Round $g (A $Pal.Muted 32) ($P - (Px 6)) $ey ($W - 2 * $P + (Px 12)) $grpH (Px 8) }
            # caret: down when open, right when closed
            $cy = $ey + $grpH / 2; $cx = $P + (Px 4); $cs = [single](Px 3.5)
            $tri = if ($isOpen) {
                [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF(($cx - $cs), ($cy - $cs * 0.6))), (New-Object System.Drawing.PointF(($cx + $cs), ($cy - $cs * 0.6))), (New-Object System.Drawing.PointF($cx, ($cy + $cs * 0.8))))
            } else {
                [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF(($cx - $cs * 0.6), ($cy - $cs))), (New-Object System.Drawing.PointF(($cx - $cs * 0.6), ($cy + $cs))), (New-Object System.Drawing.PointF(($cx + $cs * 0.8), $cy)))
            }
            $tb = New-Object System.Drawing.SolidBrush($(if ($isOpen) { $Pal.Task } else { $Pal.Muted })); $g.FillPolygon($tb, $tri); $tb.Dispose()
            $label = if ($grp -eq "today") { "TODAY" } else { "THIS WEEK" }
            Draw-Text $g $label $F.Caps $(if ($isOpen) { $Pal.Task } else { $Pal.Muted }) ($P + (Px 14)) $ey ($W / 2) $grpH "Left"
            $tot = if ($grp -eq "today") { if ($hasToday) { Format-Short $today } else { "--" } } else { $wk = Get-WeekTotal; if ($wk -ge 0) { Format-Short $wk } else { "--" } }
            Draw-Text $g (Hide-Num $tot) $F.SmallBold $Pal.Task ($W / 2) $ey ($W / 2 - $P) $grpH "Right"
            Add-Hit "grp:$grp" ($P - (Px 6) + $M) ($ey + $M) ($W - 2 * $P + (Px 12)) $grpH
            $ey += $grpH
            if (-not $isOpen) { continue }
            if ($vis -eq 0) {
                $msg = if ($grp -eq "today") { if ($Script:RecordsLoaded) { "Nothing tracked yet today" } else { "Loading..." } } else { if ($Script:WeekLoaded) { "Nothing tracked this week" } else { "Loading..." } }
                Draw-Text $g $msg $F.Task $Pal.Muted $P $ey ($W - 2 * $P) $hT "Left"
                $ey += $hT + (Px 8) + (Px 4)
                continue
            }
            $listTop = $ey
            $maxSec = [Math]::Max(1, $listAll[0].Sec)
            $durW = [single](Px 66)
            for ($r = $scroll; $r -lt $scroll + $vis; $r++) {
                $row = $listAll[$r]
                $Script:RowNames[[string]$row.Id] = [string]$row.Name
                $hovR = ($Script:Hover -eq "row:$($row.Id)")
                if ($hovR) { Fill-Round $g (A $Pal.Muted 34) ($P - (Px 6)) ($ey - (Px 3)) ($W - 2 * $P + (Px 12)) ($rowH - (Px 1)) (Px 7) }
                $nc = if ($row.Running) { $Pal.Time } else { $Pal.Task }
                $nf = if ($row.Running) { $F.TaskBold } else { $F.Task }
                Draw-Text $g (Hide-Name $row.Name) $nf $nc $P $ey ($W - 2 * $P - $durW) $hT "Left"
                $dc = if ($row.Running) { $Pal.Accent } else { $Pal.Task }
                $durText = if ($hovR -and -not $row.Running) { "start" } else { Hide-Num (Format-Short $row.Sec) }
                if ($hovR -and -not $row.Running) { $dc = $Pal.Accent }
                Draw-Text $g $durText $F.Task $dc ($W - $P - $durW) $ey $durW $hT "Right"
                $by = $ey + $hT + (Px 2); $bhh = [single][Math]::Max(2, (Px 3))
                Fill-Round $g (A $Pal.Muted 40) $P $by ($W - 2 * $P) $bhh ($bhh / 2)
                $fc = if ($row.Running) { $Pal.Accent } elseif (Test-IsBreak $row.Name) { A (ToColor "#5EEAD4") 190 } else { A $Pal.Muted 190 }
                Fill-Round $g $fc $P $by ([Math]::Max($bhh, ($W - 2 * $P) * $row.Sec / $maxSec)) $bhh ($bhh / 2)
                Add-Hit "row:$($row.Id)" ($P - (Px 6) + $M) ($ey - (Px 3) + $M) ($W - 2 * $P + (Px 12)) $rowH
                $ey += $rowH
            }
            if ($maxScroll -gt 0) {
                # thin scrollbar on the right of the list
                $trackH = $vis * $rowH - (Px 6)
                $sx = $W - (Px 9)
                Fill-Round $g (A $Pal.Muted 40) $sx $listTop (Px 3) $trackH (Px 1.5)
                $thH = [Math]::Max((Px 14), $trackH * $vis / $listAll.Count)
                $thY = $listTop + ($trackH - $thH) * $scroll / $maxScroll
                Fill-Round $g (A $Pal.Task 150) $sx $thY (Px 3) $thH (Px 1.5)
            }
            Add-Hit "list" $M ($listTop + $M) $W ($vis * $rowH)
            $ey += (Px 4)
        }
        if ($favL) {            # favourite tasks as one-click chips
            $ey += (Px 4)
            Draw-Text $g "QUICK SWITCH" $F.Caps $Pal.Muted $P $ey ($W - 2 * $P) $hS "Left"
            $ey += $hS + (Px 6)
            foreach ($it in $favL.Items) {
                $cx0 = $P + $it.X; $cy0 = $ey + $it.Y
                $on = ($Script:IsRunning -and $Script:TaskId -eq $it.Id)
                $hov = ($Script:Hover -eq "fav:$($it.I)")
                $bg = if ($on) { A $Pal.Accent 150 } elseif ($hov) { A $Pal.Muted 95 } else { A $Pal.Muted 45 }
                Fill-Round $g $bg $cx0 $cy0 $it.W $favL.Ch ($favL.Ch / 2)
                Draw-Text $g (Hide-Name $it.Name) $F.Small $(if ($on) { $Pal.Time } else { $Pal.Task }) ($cx0 + (Px 8)) $cy0 ($it.W - (Px 16)) $favL.Ch "Center"
                Add-Hit "fav:$($it.I)" ($cx0 + $M) ($cy0 + $M) $it.W $favL.Ch
            }
            $ey += $favL.H + (Px 10)
        }
        $ey += (Px 6)

        $gap = [single](Px 6)
        $labels = @(
            @{ Name = "b_start"; Text = $(if ($Script:IsRunning) { if ($square) { "Switch" } else { "Switch task" } } elseif ($square) { "Start" } else { "Start task" }); Primary = $true },
            @{ Name = "b_stop"; Text = $(if ($Script:IsRunning) { "Stop" } else { "Resume" }); Primary = $false })
        $rowW = $W - 2 * $P
        if ($clockBtn) {
            # clock in / out takes the third place; Settings shrinks to a gear
            $clockIn = ($Script:ClockState -eq "in")
            $labels += @{ Name = "b_clock"; Text = $(if ($clockIn) { "Clock out" } else { "Clock in" }); Primary = (-not $clockIn) }
            if ($Mode -eq "clockedout") { $labels[0].Primary = $false }
            $gx = $W - $P - $btnH
            $hovS = ($Script:Hover -eq "b_settings")
            Fill-Round $g (A $Pal.Muted $(if ($hovS) { 90 } else { 48 })) $gx $ey $btnH $btnH ($btnH / 2)
            Draw-Gear $g $Pal.Task ($gx + $btnH / 2) ($ey + $btnH / 2) ([single]($btnH * 0.22))
            Add-Hit "b_settings" ($gx + $M) ($ey + $M) $btnH $btnH
            $rowW -= $btnH + $gap
        } else {
            $labels += @{ Name = "b_settings"; Text = "Settings"; Primary = $false }
        }
        # Each button is as wide as its word plus padding; the spare room is
        # shared equally. Too tight? Smaller text first, then squeeze evenly.
        $avail = $rowW - 2 * $gap
        $pad = [single](Px 14)
        $fonts = @(); $need = @()
        foreach ($small in @($false, $true)) {
            $fonts = @(foreach ($lb in $labels) {
                if ($small) { if ($lb.Primary) { $F.SmallBold } else { $F.Small } } else { if ($lb.Primary) { $F.TaskBold } else { $F.Task } }
            })
            $need = @(for ($i = 0; $i -lt 3; $i++) { (Measure-W $labels[$i].Text $fonts[$i]) + $pad })
            if (($need | Measure-Object -Sum).Sum -le $avail) { break }
        }
        $sum = ($need | Measure-Object -Sum).Sum
        $widths = if ($sum -le $avail) { @($need | ForEach-Object { [single]($_ + ($avail - $sum) / 3) }) }
                  else { @($need | ForEach-Object { [single]($_ * $avail / $sum) }) }
        $bx = $P - $gap; $bW = 0
        for ($i = 0; $i -lt 3; $i++) {
            $bx += $bW + $gap
            $bW = $widths[$i]
            $hov = ($Script:Hover -eq $labels[$i].Name)
            $bf = $fonts[$i]
            if ($labels[$i].Primary) {
                Fill-Round $g (A $Pal.Accent $(if ($hov) { 140 } else { 95 })) $bx $ey $bW $btnH ($btnH / 2)
                Draw-Text $g $labels[$i].Text $bf $Pal.Time $bx $ey $bW $btnH "Center"
            } else {
                Fill-Round $g (A $Pal.Muted $(if ($hov) { 90 } else { 48 })) $bx $ey $bW $btnH ($btnH / 2)
                Draw-Text $g $labels[$i].Text $bf $Pal.Task $bx $ey $bW $btnH "Center"
            }
            Add-Hit $labels[$i].Name ($bx + $M) ($ey + $M) $bW $btnH
        }
        $g.Dispose(); $g = $gFrame
        if ($Script:ListLayer) { $Script:ListLayer.Dispose() }
        $Script:ListLayer = $layer; $Script:ListLayerKey = $listKey; $Script:ListLayerHits = $Script:Hits
        $g.DrawImageUnscaled($layer, -$M, -$M)
        $Script:Hits = @($hitsBefore) + @($Script:ListLayerHits)
    }

    $g.Dispose()
    return $bmp
}

# ---- privacy: the eye on the widget hides task names and every number ----
function Hide-Name([string]$s) {
    if (-not $Script:Cfg.PrivacyMode -or [string]::IsNullOrEmpty($s)) { return $s }
    return ([string][char]0x2022) * 8
}
function Hide-Num([string]$s) {
    if (-not $Script:Cfg.PrivacyMode -or [string]::IsNullOrEmpty($s)) { return $s }
    return ($s -replace '\d', [string][char]0x2022)
}
function Draw-Bubble($g, $color, [single]$cx, [single]$cy, [single]$s, [bool]$filled) {
    $w = $s * 1.9; $h = $s * 1.4
    $x = $cx - $w / 2; $y = $cy - $h / 2 - $s * 0.15
    $p = New-RoundPath $x $y $w $h ($s * 0.45)
    $pen = New-Object System.Drawing.Pen($color, [single][Math]::Max(1.3, $s * 0.17))
    $pen.LineJoin = "Round"
    # the little tail, bottom-left
    $tail = [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF(($x + $w * 0.28), ($y + $h - 0.5))),
        (New-Object System.Drawing.PointF(($x + $w * 0.2), ($y + $h + $s * 0.45))),
        (New-Object System.Drawing.PointF(($x + $w * 0.5), ($y + $h - 0.5))))
    if ($filled) {
        $b = New-Object System.Drawing.SolidBrush($color); $g.FillPath($b, $p); $g.FillPolygon($b, $tail); $b.Dispose()
    } else {
        $g.DrawPath($pen, $p); $g.DrawLines($pen, $tail)
    }
    $pen.Dispose(); $p.Dispose()
}
function Draw-Gear($g, $color, [single]$cx, [single]$cy, [single]$s) {
    $pen = New-Object System.Drawing.Pen($color, [single][Math]::Max(1.4, $s * 0.42))
    $pen.StartCap = "Round"; $pen.EndCap = "Round"
    for ($k = 0; $k -lt 8; $k++) {
        $a = $k * [Math]::PI / 4
        $g.DrawLine($pen, ($cx + [Math]::Cos($a) * $s * 0.9), ($cy + [Math]::Sin($a) * $s * 0.9), ($cx + [Math]::Cos($a) * $s * 1.25), ($cy + [Math]::Sin($a) * $s * 1.25))
    }
    $pen.Width = [single][Math]::Max(1.3, $s * 0.3)
    $g.DrawEllipse($pen, ($cx - $s * 0.78), ($cy - $s * 0.78), ($s * 1.56), ($s * 1.56))
    $pen.Dispose()
}
function Draw-Eye($g, $color, [single]$cx, [single]$cy, [single]$s, [bool]$closed) {
    $pen = New-Object System.Drawing.Pen($color, [single][Math]::Max(1.3, $s * 0.16))
    $pen.StartCap = "Round"; $pen.EndCap = "Round"
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.AddBezier(($cx - $s), $cy, ($cx - $s * 0.45), ($cy - $s * 0.75), ($cx + $s * 0.45), ($cy - $s * 0.75), ($cx + $s), $cy)
    $p.AddBezier(($cx + $s), $cy, ($cx + $s * 0.45), ($cy + $s * 0.75), ($cx - $s * 0.45), ($cy + $s * 0.75), ($cx - $s), $cy)
    $g.DrawPath($pen, $p); $p.Dispose()
    Fill-Circle $g $color $cx $cy ($s * 0.3)
    if ($closed) { $g.DrawLine($pen, ($cx - $s * 0.85), ($cy + $s * 0.75), ($cx + $s * 0.85), ($cy - $s * 0.75)) }
    $pen.Dispose()
}
function Get-FavLayout([single]$W, [single]$P) {
    $favs = @(Get-Favs)
    if ($favs.Count -eq 0) { return $null }
    $fk = "$W|$P|$($Script:Cfg.PrivacyMode)|" + (@($favs | ForEach-Object { "$($_.Id):$($_.Name)" }) -join "|")
    if ($Script:FavLayout -and $Script:FavLayoutKey -ceq $fk) { return $Script:FavLayout }
    $ch = [single](Px 26); $gap = [single](Px 6); $maxW = $W - 2 * $P
    $x = [single]0; $y = [single]0; $items = @()
    for ($i = 0; $i -lt $favs.Count; $i++) {
        $nm = Hide-Name ([string]$favs[$i].Name)
        $tw =[single][Math]::Min($maxW * 0.62, (Measure-W $nm $Script:F.Small) + (Px 22))
        if ($x -gt 0 -and $x + $tw -gt $maxW) { $x = 0; $y += $ch + $gap }
        $items += [pscustomobject]@{ I = $i; Id = [string]$favs[$i].Id; Name = $nm; X = $x; Y = $y; W = $tw }
        $x += $tw + $gap
    }
    $Script:FavLayout = @{ Items = $items; H = $y + $ch; Ch = $ch }; $Script:FavLayoutKey = $fk
    return $Script:FavLayout
}

function Get-Anchor {
    if (-not $Script:Anchor) { Place-Form }
    return $Script:Anchor
}

function Push-Frame($bmp, [double]$slide = 0) {
    $an = Get-Anchor
    $wa = [System.Windows.Forms.Screen]::FromPoint((New-Object System.Drawing.Point(($an.X + 40), ($an.Y + 20)))).WorkingArea
    $M = Get-FrameMargin
    # always keep the whole card on screen: grow up / left instead of off an edge
    $px = $an.X; $py = $an.Y
    if ($px + $bmp.Width - $M -gt $wa.Right) { $px = $wa.Right - $bmp.Width + $M }
    if ($px + $M -lt $wa.Left) { $px = $wa.Left - $M }
    if ($py + $bmp.Height - $M -gt $wa.Bottom) { $py = $wa.Bottom - $bmp.Height + $M }
    if ($py + $M -lt $wa.Top) { $py = $wa.Top - $M }
    if ($slide -gt 0) {
        # sliding into the side edge (auto-hide)
        $tx = if ($Script:HideSide -eq "right") { $wa.Right - $M } else { $wa.Left - $bmp.Width + $M }
        $px = [int]($px + ($tx - $px) * $slide)
    }
    if ($Script:Layered) {
        $ok = $false
        try { $ok = [EhWin]::PushLayered($form.Handle, $bmp, $px, $py) } catch { }
        $bmp.Dispose()
        # Windows refuses now and then (screen just locked, display changing);
        # only a window that never works is worth the plain look
        if ($ok) { $Script:PushFails = 0 } elseif (++$Script:PushFails -ge 20) { Switch-ToBasicWindow }
        return
    }
    if ($Script:Frame) { $Script:Frame.Dispose() }
    $Script:Frame = $bmp
    $form.SetBounds($px, $py, $bmp.Width, $bmp.Height)
    try {
        $p = New-RoundPath 0 0 $bmp.Width $bmp.Height (Px $(if ($Script:Cfg.Shape -eq "Wide") { 16 } else { 24 }))
        $form.Region = New-Object System.Drawing.Region($p); $p.Dispose()
    } catch { }
    $form.Invalidate()
}

# If per-pixel alpha isn't available, fall back to an ordinary window.
function Switch-ToBasicWindow {
    if (-not $Script:Layered) { return }
    Write-Log "Layered window unavailable; using basic window"
    $Script:Layered = $false
    if ($Script:HasWinApi) {
        try {
            $ex = [EhWin]::GetWindowLong($form.Handle, -20)
            [EhWin]::SetWindowLong($form.Handle, -20, ($ex -band (-bnot 0x00080000))) | Out-Null
        } catch { }
    }
    Apply-Theme
}
$form.Add_Paint({
    param($s, $e)
    if (-not $Script:Layered -and $Script:Frame) { $e.Graphics.DrawImageUnscaled($Script:Frame, 0, 0) }
})

function Test-OnScreen([int]$x, [int]$y) {
    $pt = New-Object System.Drawing.Point(($x + 40), ($y + 20))
    foreach ($scr in [System.Windows.Forms.Screen]::AllScreens) {
        if ($scr.WorkingArea.Contains($pt)) { return $true }
    }
    return $false
}

function Place-Form {
    if ($null -ne $Script:Cfg.PosX -and $null -ne $Script:Cfg.PosY) {
        $x = [int]$Script:Cfg.PosX; $y = [int]$Script:Cfg.PosY
        if (Test-OnScreen $x $y) { $Script:Anchor = New-Object System.Drawing.Point($x, $y); return }
    }
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $M = Get-FrameMargin
    $w = (Get-ShapeWidth) + 2 * $M
    $h = Get-CollapsedFrameHeight
    $Script:Anchor = New-Object System.Drawing.Point(($wa.Right - $w - (Px 8) + $M), ($wa.Bottom - $h - (Px 8) + $M))
}

function Test-ShowsList { return ($Script:IsExpanded -or $Script:Cfg.Shape -eq "Large") }

function Set-Expanded([bool]$on) {
    if ($Script:Cfg.Shape -eq "Large") { $on = $false }    # Large is always open
    $Script:IsExpanded = $on
    $Script:LastInteract = Get-Date
    if ($on) {
        $stale = ((Get-Date) - $Script:RecordsAt).TotalSeconds -gt 45
        $weekStale = $Script:Cfg.ShowWeekTotal -and (((Get-Date) - $Script:WeekAt).TotalSeconds -gt 120)
        if ($stale -or $weekStale) { Request-Records -WithWeek:$weekStale }
    }
    Render
}

