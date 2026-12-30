# ===========================================================================
#  SETTINGS + SETUP HUB
#  One widget-style card for both the first-run questions and Settings.
#  Pages slide in and out, one question at a time; every answer is saved and
#  shown on the widget straight away - there is no Save button.
# ===========================================================================
$Script:TextSizes = [ordered]@{ "S" = @{ Time = 15; Task = 8.5 }; "M" = @{ Time = 18; Task = 9 }; "L" = @{ Time = 22; Task = 10.5 } }
$Script:SetupPages = @("welcome", "connect", "theme", "shape", "font", "size", "workday", "breaks", "target", "finish")
# a team package has the answers already: only your own token is asked for
if ($Script:Team) { $Script:SetupPages = if ($Script:Team.AskLook) { @("welcome", "connect", "theme", "shape", "finish") } else { @("welcome", "connect", "finish") } }
function Get-PageAfter([string]$page) { return $Script:SetupPages[[array]::IndexOf($Script:SetupPages, $page) + 1] }
$Script:HubW = 400

function Set-Cfg([string]$key, $value) {
    $Script:Cfg[$key] = $value
    Save-Config
    Apply-Theme
}

function Toggle-Cfg([string]$key) {
    if ($key -eq "_autostart") {
        if (Test-Autostart) { Remove-Autostart } else { Install-Autostart | Out-Null }
        return
    }
    Set-Cfg $key (-not [bool]$Script:Cfg[$key])
    if ($key -eq "HotkeyEnabled") { Register-Hotkey }
    if ($key -eq "AutoUpdate") { $Script:AutoInstallPending = [bool](Test-AutoInstall); Show-UpdateState }
    if ($key -eq "AutoHide" -and -not $Script:Cfg.AutoHide) { Show-FromHide }
    if ($key -eq "ClockInOut") { $Script:ClockAt = [DateTime]::MinValue; if ($Script:Cfg.ClockInOut) { Request-Poll -Force } else { Render } }
}

function Get-CurrentThemeName {
    foreach ($name in $Script:Themes.Keys) {
        $t = $Script:Themes[$name]; $same = $true
        foreach ($k in $t.Keys) { if ([string]$Script:Cfg[$k] -ne $t[$k]) { $same = $false } }
        if ($same) { return $name }
    }
    return "Custom"
}

function Format-Days([string]$days) {
    $d = @(([string]$days) -split "," | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if (($d -join ",") -eq "Mon,Tue,Wed,Thu,Fri") { return "Mon-Fri" }
    if (($d -join ",") -eq "Mon,Tue,Wed,Thu,Fri,Sat") { return "Mon-Sat" }
    if ($d.Count -eq 7) { return "Every day" }
    if ($d.Count -eq 0) { return "No days" }
    return ($d -join ", ")
}

# ---------------------------------------------------------------------------
#  Hub building blocks (logical 96-DPI coordinates; scaled inside)
# ---------------------------------------------------------------------------
function Add-HubCtrl($p, $c) { $p.Controls.Add($c); return $c }

function New-PaintPanel([int]$x, [int]$y, [int]$w, [int]$h) {
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point((Px $x), (Px $y))
    $p.Size = New-Object System.Drawing.Size((Px $w), (Px $h))
    $p.BackColor = $UI.Bg
    Set-DoubleBuffered $p
    return $p
}

function Start-Paint($e) {
    $g = $e.Graphics
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
    return $g
}

function Draw-UiText($g, [string]$text, $font, $color, $rect, [string]$align = "Left") {
    $flags = [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix
    $flags = $flags -bor $(switch ($align) { "Right" { [System.Windows.Forms.TextFormatFlags]::Right } "Center" { [System.Windows.Forms.TextFormatFlags]::HorizontalCenter } default { [System.Windows.Forms.TextFormatFlags]::Left } })
    [System.Windows.Forms.TextRenderer]::DrawText($g, $text, $font, $rect, $color, $flags)
}

# A switch bound straight to a config key (or "_autostart").
function New-HubToggle([string]$label, [string]$key, [int]$x, [int]$y, [int]$w = 352, [string]$sub = "") {
    $h = if ($sub) { 48 } else { 36 }
    $p = New-PaintPanel $x $y $w $h
    $p.Cursor = "Hand"
    $p.Tag = @{ Key = $key; Text = $label; Sub = $sub }
    $p.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e
        $on = if ($s.Tag.Key -eq "_autostart") { Test-Autostart } else { [bool]$Script:Cfg[$s.Tag.Key] }
        $sw = [single](Px 38); $sh = [single](Px 22)
        $sx = $s.Width - $sw - 2; $sy = ($s.Height - $sh) / 2
        Fill-Round $g $(if ($on) { $UI.Accent } else { $UI.Line }) $sx $sy $sw $sh ($sh / 2)
        $kd = $sh - (Px 6)
        $kx = if ($on) { $sx + $sw - $kd - (Px 3) } else { $sx + (Px 3) }
        Fill-Round $g ([System.Drawing.Color]::White) $kx ($sy + (Px 3)) $kd $kd ($kd / 2)
        if ($s.Tag.Sub) {
            Draw-UiText $g $s.Tag.Text $FontUI $UI.Text (New-Object System.Drawing.Rectangle(0, (Px 3), [int]($sx - (Px 8)), (Px 22)))
            Draw-UiText $g $s.Tag.Sub $FontSmall $UI.Muted (New-Object System.Drawing.Rectangle(0, (Px 24), [int]($sx - (Px 8)), (Px 20)))
        } else {
            Draw-UiText $g $s.Tag.Text $FontUI $UI.Text (New-Object System.Drawing.Rectangle(0, 0, [int]($sx - (Px 8)), $s.Height))
        }
    })
    $p.Add_Click({ param($s, $e) Toggle-Cfg $s.Tag.Key; $s.Invalidate() })
    return $p
}

# Something that is the same for everyone: says so where the switch would be.
function New-FixedRow([string]$label, [string]$sub, [string]$state, [int]$x, [int]$y, [int]$w = 352) {
    $p = New-PaintPanel $x $y $w 48
    $p.Tag = @{ Text = $label; Sub = $sub; State = $state }
    $p.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e
        $sw = [System.Windows.Forms.TextRenderer]::MeasureText($s.Tag.State, $FontUIBold).Width + (Px 4)
        Draw-UiText $g $s.Tag.State $FontUIBold $UI.Muted (New-Object System.Drawing.Rectangle(($s.Width - $sw), 0, $sw, $s.Height)) "Right"
        Draw-UiText $g $s.Tag.Text $FontUI $UI.Text (New-Object System.Drawing.Rectangle(0, (Px 3), ($s.Width - $sw - (Px 8)), (Px 22)))
        Draw-UiText $g $s.Tag.Sub $FontSmall $UI.Muted (New-Object System.Drawing.Rectangle(0, (Px 24), ($s.Width - $sw - (Px 8)), (Px 20)))
    })
    return $p
}

# Pill chips. $Get returns the current value; $Set receives the picked value.
# -Unit adds a "Custom" chip that turns into a small number box.
function New-Chips($opts, [int]$x, [int]$y, [int]$w, [scriptblock]$Get, [scriptblock]$Set, [string]$Unit = "", [switch]$Multi) {
    $all = @($opts)
    if ($Unit) { $all += @{ L = "Custom"; V = "__custom" } }
    # lay the chips out once, wrapping onto new rows
    $rects = @(); $cx = 0; $cy = 0; $ch = Px 34; $gap = Px 8
    foreach ($o in $all) {
        $tw = [System.Windows.Forms.TextRenderer]::MeasureText([string]$o.L, $FontUIBold).Width + (Px 26)
        if ($o.V -eq "__custom") { $tw += Px 34 }
        if ($cx -gt 0 -and $cx + $tw -gt (Px $w)) { $cx = 0; $cy += $ch + $gap }
        $rects += [pscustomobject]@{ Opt = $o; Rect = (New-Object System.Drawing.Rectangle($cx, $cy, $tw, $ch)) }
        $cx += $tw + $gap
    }
    $p = New-PaintPanel $x $y $w 10
    $p.Height = $cy + $ch + 2
    $p.Cursor = "Hand"
    $p.Tag = @{ Rects = $rects; Get = $Get; Set = $Set; Unit = $Unit; Multi = [bool]$Multi; Box = $null; Vals = @($opts | ForEach-Object { $_.V }) }
    $p.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e
        $t = $s.Tag
        $cur = & $t.Get
        foreach ($r in $t.Rects) {
            $v = $r.Opt.V
            $sel = if ($t.Multi) { @($cur) -contains $v } elseif ($v -eq "__custom") { $null -ne $cur -and -not ($t.Vals -contains $cur) } else { $cur -eq $v }
            $rc = $r.Rect
            Fill-Round $g $(if ($sel) { $UI.Accent } else { $UI.Card }) $rc.X $rc.Y ($rc.Width - 1) ($rc.Height - 1) ($rc.Height / 2)
            $lbl = [string]$r.Opt.L
            if ($v -eq "__custom" -and $sel) { $lbl = "$cur $($t.Unit)" }
            $fc = if ($sel) { $UI.OnAccent } else { $UI.Text }
            Draw-UiText $g $lbl $FontUIBold $fc $rc "Center"
        }
    })
    $p.Add_MouseClick({
        param($s, $e)
        $t = $s.Tag
        foreach ($r in $t.Rects) {
            if (-not $r.Rect.Contains($e.Location)) { continue }
            $v = $r.Opt.V
            if ($v -eq "__custom") {
                if (-not $t.Box) {
                    $tb = New-Object System.Windows.Forms.TextBox
                    $tb.Font = $FontUIBold; $tb.BorderStyle = "None"; $tb.TextAlign = "Center"
                    $tb.BackColor = $UI.Accent; $tb.ForeColor = [System.Drawing.Color]::White
                    $tb.Tag = $s
                    $tb.Add_KeyDown({ param($b, $ev) if ($ev.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { $ev.SuppressKeyPress = $true; Commit-ChipBox $b } })
                    $tb.Add_Leave({ Commit-ChipBox $this })
                    $s.Controls.Add($tb)
                    $t.Box = $tb
                }
                $rc = $r.Rect
                $t.Box.SetBounds(($rc.X + (Px 12)), ($rc.Y + (Px 8)), ($rc.Width - (Px 24)), (Px 18))
                $cur = & $t.Get
                $t.Box.Text = if ($null -ne $cur -and -not ($t.Vals -contains $cur)) { [string]$cur } else { "" }
                $t.Box.Visible = $true
                $t.Box.Focus() | Out-Null
            } elseif ($t.Multi) {
                $cur = @(& $t.Get)
                $new = if ($cur -contains $v) { @($cur | Where-Object { $_ -ne $v }) } else { @($cur + $v) }
                & $t.Set $new
            } else {
                & $t.Set $v
            }
            $s.Invalidate()
            return
        }
    })
    return $p
}

function Commit-ChipBox($tb) {
    if (-not $tb.Visible) { return }
    $tb.Visible = $false
    $chips = $tb.Tag
    $n = 0.0
    if ([double]::TryParse($tb.Text.Trim(), [ref]$n) -and $n -gt 0) { & $chips.Tag.Set $n }
    $chips.Invalidate()
}

# A row you tap to open another page.
function New-NavRow([string]$label, [scriptblock]$Value, [string]$page, [int]$x, [int]$y, [int]$w = 352) {
    $p = New-PaintPanel $x $y $w 46
    $p.Cursor = "Hand"
    $p.Tag = @{ Text = $label; Value = $Value; Page = $page; Hover = $false; Action = $null }
    $p.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e
        $bg = if ($s.Tag.Hover) { $UI.Sel } else { $UI.Card }
        Fill-Round $g $bg 0 0 ($s.Width - 1) ($s.Height - 1) (Px 10)
        $vw = [int]($s.Width * 0.5)
        Draw-UiText $g $s.Tag.Text $FontUI $(if ($s.Tag.Danger) { $UI.Danger } else { $UI.Text }) (New-Object System.Drawing.Rectangle((Px 14), 0, ($s.Width - $vw), $s.Height))
        $val = if ($s.Tag.Value) { [string](& $s.Tag.Value) } else { "" }
        Draw-UiText $g $val $FontUI $UI.Muted (New-Object System.Drawing.Rectangle(($s.Width - $vw - (Px 30)), 0, $vw, $s.Height)) "Right"
        if ($s.Tag.Page) { Draw-UiText $g ([string][char]0x203A) $FontTitle $UI.Muted (New-Object System.Drawing.Rectangle(($s.Width - (Px 26)), 0, (Px 18), $s.Height)) "Center" }
    })
    $p.Add_MouseEnter({ $this.Tag.Hover = $true; $this.Invalidate() })
    $p.Add_MouseLeave({ $this.Tag.Hover = $false; $this.Invalidate() })
    $p.Add_Click({
        param($s, $e)
        if ($s.Tag.Action) { & $s.Tag.Action $s } elseif ($s.Tag.Page) { Hub-Go $s.Tag.Page 1 -Push }
    })
    return $p
}
function New-ActionRow([string]$label, [scriptblock]$Action, [int]$x, [int]$y, [switch]$Danger) {
    $p = New-NavRow $label $null "" $x $y
    $p.Tag.Action = $Action
    $p.Tag.Danger = [bool]$Danger
    return $p
}

function New-Caps([string]$text, [int]$x, [int]$y) { return New-Label $text.ToUpper() $x $y 352 18 $FontCaps $UI.Muted }

# iOS-style scrolling wheel (hours / minutes). Drag, scroll or click above /
# below the middle; it glides to the nearest value.
function New-Wheel($values, [int]$index, [int]$x, [int]$y, [int]$w, [int]$h, [scriptblock]$OnChange) {
    $p = New-PaintPanel $x $y $w $h
    $p.Cursor = "SizeNS"
    $p.Tag = @{ Vals = @($values); Idx = $index; Off = [double]$index; Drag = $false; Moved = $false; Y0 = 0; Off0 = 0.0; OnChange = $OnChange }
    $p.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e
        $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
        $t = $s.Tag; $n = $t.Vals.Count
        Fill-Round $g $UI.Card 0 0 ($s.Width - 1) ($s.Height - 1) (Px 12)
        $rh = [single](Px 34); $mid = $s.Height / 2
        Fill-Round $g $UI.Sel (Px 4) ($mid - $rh / 2) ($s.Width - (Px 8)) $rh (Px 8)
        $base = [int][Math]::Floor($t.Off)
        for ($k = $base - 3; $k -le $base + 4; $k++) {
            $d = $k - $t.Off
            $cy = $mid + $d * $rh
            $ad = [Math]::Abs($d)
            if ($ad -gt 2.6) { continue }
            $a = [int](255 * [Math]::Max(0.12, 1 - $ad / 2.6))
            $font = if ($ad -lt 0.5) { Get-SceneFont ([single](Px 22)) -Bold } else { Get-SceneFont ([single](Px 17)) }
            $v = $t.Vals[(($k % $n) + $n) % $n]
            Draw-Text $g ([string]$v) $font (A $UI.Text $a) 0 ($cy - $rh / 2) $s.Width $rh "Center"
        }
    })
    $p.Add_MouseDown({ param($s, $e) $s.Tag.Drag = $true; $s.Tag.Moved = $false; $s.Tag.Y0 = $e.Y; $s.Tag.Off0 = $s.Tag.Off })
    $p.Add_MouseMove({
        param($s, $e)
        if (-not $s.Tag.Drag) { return }
        $dy = $e.Y - $s.Tag.Y0
        if ([Math]::Abs($dy) -gt 3) { $s.Tag.Moved = $true }
        if ($s.Tag.Moved) { $s.Tag.Off = $s.Tag.Off0 - $dy / (Px 34); $s.Tag.Idx = [int][Math]::Round($s.Tag.Off); $s.Invalidate() }
    })
    $p.Add_MouseUp({
        param($s, $e)
        $t = $s.Tag
        if (-not $t.Drag) { return }
        $t.Drag = $false
        if (-not $t.Moved) {
            if ($e.Y -lt $s.Height / 2 - (Px 17)) { $t.Idx-- } elseif ($e.Y -gt $s.Height / 2 + (Px 17)) { $t.Idx++ }
        }
        Fire-Wheel $s
    })
    $p.Add_MouseWheel({ param($s, $e) if ($e.Delta -gt 0) { $s.Tag.Idx-- } else { $s.Tag.Idx++ }; Fire-Wheel $s })
    $p.Add_MouseEnter({ $this.Focus() | Out-Null })
    $Script:Hub.Wheels += $p
    return $p
}
function Get-WheelValue($wh) { $n = $wh.Tag.Vals.Count; return $wh.Tag.Vals[((($wh.Tag.Idx) % $n) + $n) % $n] }
function Fire-Wheel($wh) { if ($wh.Tag.OnChange) { & $wh.Tag.OnChange } }

# Live widget preview inside the hub (sample data, current look).
function New-PreviewStage([int]$x, [int]$y, [int]$w, [int]$h, [string[]]$modes) {
    $p = New-PaintPanel $x $y $w $h
    $p.Tag = @{ Modes = $modes }
    $p.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e
        Fill-Round $g $UI.Card 0 0 ($s.Width - 1) ($s.Height - 1) (Px 14)
        $t = Get-HubTime
        $ms = $s.Tag.Modes
        $i = [int][Math]::Floor($t / 3.5) % $ms.Count
        try {
            $bmp = Build-DemoFrame $ms[$i] $t
            $sc = [Math]::Min(1.0, [Math]::Min(($s.Width - (Px 16)) / $bmp.Width, ($s.Height - (Px 26)) / $bmp.Height))
            $bw = [int]($bmp.Width * $sc); $bh = [int]($bmp.Height * $sc)
            $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g.DrawImage($bmp, [int](($s.Width - $bw) / 2), [int](($s.Height - (Px 18) - $bh) / 2), $bw, $bh)
            $bmp.Dispose()
        } catch { }
        if ($ms.Count -gt 1) {
            $names = @{ work = "Working"; break = "On a break"; overbreak = "Break over the limit"; stopped = "Timer off" }
            Draw-UiText $g $names[$ms[$i]] $FontSmall $UI.Muted (New-Object System.Drawing.Rectangle(0, ($s.Height - (Px 22)), $s.Width, (Px 20))) "Center"
        }
    })
    $Script:Hub.Stages += $p
    return $p
}

# The three tutorial scenes, playing one after another, shrunk to fit.
function New-TutorialStage([int]$x, [int]$y, [int]$w, [int]$h) {
    $p = New-PaintPanel $x $y $w $h
    $p.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e
        $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
        $t = (Get-HubTime) % 19.2
        $sc = [single]($s.Width / 512.0)
        $g.ScaleTransform($sc, $sc)
        try {
            if ($t -lt 7.2) { Draw-SceneToken $g $t; $cap = "1  Scroll down, copy the API Token" }
            elseif ($t -lt 12.8) { Draw-ScenePaste $g ($t - 7.2); $cap = "2  It connects by itself" }
            else { Draw-SceneProfile $g ($t - 12.8); $cap = "Another page opened? Go this way" }
            Draw-Pill $g $cap ([System.Drawing.Color]::FromArgb(230, 20, 20, 24)) ([System.Drawing.Color]::White) 10 200
        } catch { }
    })
    $Script:Hub.Stages += $p
    return $p
}

function New-ThemeTile([string]$name, [int]$x, [int]$y, [int]$w, [int]$h = 64) {
    $p = New-PaintPanel $x $y $w $h
    $p.Cursor = "Hand"
    $p.Tag = $name
    $p.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e
        $t = $Script:Themes[[string]$s.Tag]
        $sel = ((Get-CurrentThemeName) -eq [string]$s.Tag)
        $bg = ToColor $t.BackColor
        $rect = New-Object System.Drawing.RectangleF(1, 1, ($s.Width - 3), ($s.Height - 3))
        $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $bg, (Mix $bg (ToColor $t.AccentColor) 0.18), [single]30)
        $pp = New-RoundPath 1 1 ($s.Width - 3) ($s.Height - 3) (Px 12)
        $g.FillPath($lg, $pp); $lg.Dispose()
        $pen = New-Object System.Drawing.Pen($(if ($sel) { $UI.Accent } else { $UI.Line }), $(if ($sel) { 2.5 } else { 1 }))
        $g.DrawPath($pen, $pp); $pp.Dispose(); $pen.Dispose()
        for ($i = 0; $i -lt 6; $i++) { Fill-Circle $g (A (ToColor $t.AccentColor) $(if ($i -lt 4) { 230 } else { 60 })) ((Px 12) + $i * (Px 7)) (Px 13) ([single](Px 2)) }
        Draw-UiText $g ([string]$s.Tag) $FontUIBold (ToColor $t.TaskColor) (New-Object System.Drawing.Rectangle((Px 10), ($s.Height - (Px 30)), ($s.Width - (Px 14)), (Px 24)))
    })
    $p.Add_Click({
        param($s, $e)
        $t = $Script:Themes[[string]$s.Tag]
        foreach ($k in $t.Keys) { $Script:Cfg[$k] = $t[$k] }
        Save-Config; Apply-Theme
        foreach ($c in $s.Parent.Controls) { $c.Invalidate() }
        if ($Script:HubOpen) { Queue-HubRetheme }
    })
    return $p
}

# Repaint the open Settings / setup window in the new theme. Runs a moment
# later, because the page holding the clicked tile gets rebuilt.
function Queue-HubRetheme {
    $Script:RethemeKick = New-Object System.Windows.Forms.Timer
    $Script:RethemeKick.Interval = 30
    $Script:RethemeKick.Add_Tick({ $Script:RethemeKick.Stop(); $Script:RethemeKick.Dispose(); Hub-Retheme })
    $Script:RethemeKick.Start()
}
function Hub-Retheme {
    $H = $Script:Hub
    if (-not $H -or -not $H.Form -or $H.Form.IsDisposed) { return }
    $H.Form.BackColor = $UI.Bg; $H.View.BackColor = $UI.Bg; $H.Bar.BackColor = $UI.Bg
    $H.BackBtn.ForeColor = $UI.Text; $H.TitleLbl.ForeColor = $UI.Text; $H.CloseBtn.ForeColor = $UI.Muted
    if ($H.Next) {
        $H.Next.BackColor = $UI.Accent; $H.Next.ForeColor = $UI.OnAccent
        $H.Next.FlatAppearance.MouseOverBackColor = $UI.AccentH
        $H.Dots.BackColor = $UI.Bg
    }
    Set-DwmLook $H.Form
    $scroll = 0
    if ($H.Current) { $scroll = -$H.Current.AutoScrollPosition.Y }
    Hub-Go $H.PageName 1 -NoAnim
    if ($scroll -gt 0) { $H.Current.AutoScrollPosition = New-Object System.Drawing.Point(0, $scroll) }
    $H.Form.Invalidate($true)
}

function New-ShapeTile([string]$name, [string]$desc, [int]$x, [int]$y, [int]$w, [int]$h) {
    $p = New-PaintPanel $x $y $w $h
    $p.Cursor = "Hand"
    $p.Tag = @{ Name = $name; Desc = $desc }
    $p.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e
        $nm = $s.Tag.Name
        $sel = ([string]$Script:Cfg.Shape -eq $nm)
        Fill-Round $g $(if ($sel) { $UI.Sel } else { $UI.Card }) 1 1 ($s.Width - 3) ($s.Height - 3) (Px 12)
        if ($sel) { $pen = New-Object System.Drawing.Pen($UI.Accent, 2.5); $pp = New-RoundPath 1 1 ($s.Width - 3) ($s.Height - 3) (Px 12); $g.DrawPath($pen, $pp); $pp.Dispose(); $pen.Dispose() }
        $acc = ToColor $Script:Cfg.AccentColor
        $cx = $s.Width / 2; $top = Px 16
        switch ($nm) {
            "Wide"   { $rw = Px 80; $rh = Px 30 }
            "Square" { $rw = Px 52; $rh = Px 52 }
            default  { $rw = Px 56; $rh = Px 76 }
        }
        $rx = $cx - $rw / 2
        Fill-Round $g (ToColor "#2E2E36") $rx $top $rw $rh (Px 8)
        Fill-Circle $g $acc ($rx + $rw - (Px 9)) ($top + (Px 9)) ([single](Px 5))
        Fill-Round $g (ToColor "#8B8B96") ($rx + (Px 6)) ($top + $rh / 2 - (Px 3)) ($rw * 0.45) (Px 5) (Px 2)
        Fill-Round $g $acc ($rx + (Px 6)) ($top + $rh - (Px 9)) ($rw * 0.5) (Px 3) (Px 1)
        if ($nm -eq "Large") { for ($i = 0; $i -lt 3; $i++) { Fill-Round $g (ToColor "#45454F") ($rx + (Px 6)) ($top + $rh * 0.6 + $i * (Px 6) - (Px 20)) ($rw - (Px 12)) (Px 2) (Px 1) } }
        Draw-UiText $g $nm $FontUIBold $UI.Text (New-Object System.Drawing.Rectangle(0, ($s.Height - (Px 46)), $s.Width, (Px 22))) "Center"
        Draw-UiText $g $s.Tag.Desc $FontSmall $UI.Muted (New-Object System.Drawing.Rectangle((Px 4), ($s.Height - (Px 26)), ($s.Width - (Px 8)), (Px 20))) "Center"
    })
    $p.Add_Click({
        param($s, $e)
        $Script:IsExpanded = $false
        Set-Cfg "Shape" $s.Tag.Name
        foreach ($c in $s.Parent.Controls) { $c.Invalidate() }
    })
    return $p
}

# Scrolling list of fonts, each shown in its own typeface.
function New-FontList([int]$x, [int]$y, [int]$w, [int]$h) {
    $box = New-Object System.Windows.Forms.Panel
    $box.Location = New-Object System.Drawing.Point((Px $x), (Px $y))
    $box.Size = New-Object System.Drawing.Size((Px $w), (Px $h))
    $box.BackColor = $UI.Bg
    $box.AutoScroll = $true
    $i = 0
    foreach ($key in (Get-AvailableFonts)) {
        $t = New-PaintPanel 0 ($i * 54) ($w - 20) 48
        $t.Cursor = "Hand"
        $t.Tag = $key
        $t.Add_Paint({
            param($s, $e)
            $g = Start-Paint $e
            $k = [string]$s.Tag
            $sel = ([string]$Script:Cfg.FontFamily -eq $k)
            Fill-Round $g $(if ($sel) { $UI.Sel } else { $UI.Card }) 0 0 ($s.Width - 1) ($s.Height - 1) (Px 10)
            if ($sel) { Fill-Round $g $UI.Accent 0 (Px 10) (Px 3) ($s.Height - (Px 20)) (Px 1) }
            if (-not $Script:TileFonts) { $Script:TileFonts = @{} }
            if (-not $Script:TileFonts.ContainsKey($k)) {
                $fam = Get-FontFamilyObj $k
                $bst = if ($fam.IsStyleAvailable([System.Drawing.FontStyle]::Bold)) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
                $Script:TileFonts[$k] = @((New-Object System.Drawing.Font($fam, [single]11)), (New-Object System.Drawing.Font($fam, [single]14, $bst)))
            }
            $fs = $Script:TileFonts[$k]
            Draw-UiText $g $k $fs[0] $UI.Text (New-Object System.Drawing.Rectangle((Px 14), (Px 2), ($s.Width / 2), (Px 26)))
            $hint = if ($Script:FontCatalog.Contains($k)) { [string]$Script:FontCatalog[$k].Hint } else { "" }
            Draw-UiText $g $hint $FontSmall $UI.Muted (New-Object System.Drawing.Rectangle((Px 14), (Px 26), ($s.Width / 2), (Px 18)))
            Draw-UiText $g "01:23:45" $fs[1] $(if ($sel) { $UI.Accent } else { $UI.Text }) (New-Object System.Drawing.Rectangle(($s.Width / 2), 0, ($s.Width / 2 - (Px 12)), $s.Height)) "Right"
        })
        $t.Add_Click({
            param($s, $e)
            Set-Cfg "FontFamily" ([string]$s.Tag)
            foreach ($c in $s.Parent.Controls) { $c.Invalidate() }
        })
        $box.Controls.Add($t)
        $i++
    }
    return $box
}

# ---------------------------------------------------------------------------
#  Pages. Each returns its title and fills the panel it is given.
# ---------------------------------------------------------------------------
function Below($c, [int]$gap = 14) { return [int][Math]::Ceiling($c.Bottom / $Script:Scale) + $gap }

function Add-Hero($p, [string]$title, [string]$sub, [int]$y = 4) {
    $sz = [System.Windows.Forms.TextRenderer]::MeasureText($title, $FontHero, (New-Object System.Drawing.Size((Px 352), 0)), [System.Windows.Forms.TextFormatFlags]::WordBreak)
    $th = [int][Math]::Ceiling($sz.Height / $Script:Scale) + 4
    [void](Add-HubCtrl $p (New-Label $title 24 $y 352 $th $FontHero $UI.Text))
    $y += $th + 2
    if ($sub) {
        $sz2 = [System.Windows.Forms.TextRenderer]::MeasureText($sub, $FontUI, (New-Object System.Drawing.Size((Px 352), 0)), [System.Windows.Forms.TextFormatFlags]::WordBreak)
        $sh = [int][Math]::Ceiling($sz2.Height / $Script:Scale) + 4
        [void](Add-HubCtrl $p (New-Label $sub 24 $y 352 $sh $FontUI $UI.Muted))
        $y += $sh
    }
    return $y + 12
}

function Build-Page-welcome($p) {
    $y = if ($Script:Team) {
        $tn = if ($Script:Team.Name) { $Script:Team.Name } else { "your team" }
        Add-Hero $p "Your Everhour widget, ready for $tn" "Work hours and breaks are already set. You only connect your own Everhour account."
    } else { Add-Hero $p "Let's set up your Everhour widget" "A few quick questions - each answer saves on its own, and you can change anything later." }
    [void](Add-HubCtrl $p (New-PreviewStage 24 $y 352 210 @("work", "break", "overbreak", "stopped")))
    $y += 222
    $pts = @("Turns red the moment no timer is running", "Warns you when breaks run past your limit", "Hidden from screen sharing, so only you see it")
    foreach ($t in $pts) {
        $dot = New-PaintPanel 26 ($y + 7) 8 8
        $dot.Add_Paint({ param($s, $e) $g = Start-Paint $e; Fill-Circle $g $UI.Accent ($s.Width / 2) ($s.Height / 2) ($s.Width / 2) })
        [void](Add-HubCtrl $p $dot)
        [void](Add-HubCtrl $p (New-Label $t 42 $y 330 22 $FontUI $UI.Text))
        $y += 26
    }
    return "Welcome"
}

function Build-Page-connect($p) {
    $H = $Script:Hub
    $setup = ($H.Mode -eq "setup")
    $y = Add-Hero $p "Connect Everhour" $(if ($setup) { "Everhour opens in your browser, on the page with your API Token. Copy it there and this window does the rest." }
                                          else { "Open your Everhour profile and copy the API Token there. This window does the rest." })
    [void](Add-HubCtrl $p (New-TutorialStage 24 $y 352 162))
    $y += 172
    $bo = New-FlatButton -Text $(if ($setup) { "Open the Everhour page again" } else { "Open my Everhour page" }) -X 24 -Y $y -W 352 -H 34
    $bo.Add_Click({ Open-TokenPage })
    [void](Add-HubCtrl $p $bo)
    $y += 42
    $kb = New-TextBox 24 ($y + 2) 256 "" "Paste your API token"
    $kb.UseSystemPasswordChar = $true
    [void](Add-HubCtrl $p $kb)
    $H.KeyBox = $kb
    $bp = New-FlatButton -Text "Paste" -X 288 -Y $y -W 88 -H 30
    $bp.Add_Click({ try { $c = [System.Windows.Forms.Clipboard]::GetText().Trim(); if ($c) { $Script:Hub.KeyBox.Text = $c } } catch { } })
    [void](Add-HubCtrl $p $bp)
    $kb.Add_KeyDown({ param($s, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { $e.SuppressKeyPress = $true; Hub-Connect } })
    $y += 38
    $H.KeyStatus = New-Label "" 24 $y 352 40 $FontUI $UI.Muted
    [void](Add-HubCtrl $p $H.KeyStatus)
    $y += 42
    if ($H.Mode -ne "setup") {
        $bc = New-FlatButton -Text "Connect" -X 24 -Y $y -W 352 -H 38 -Primary
        $bc.Add_Click({ Hub-Connect })
        [void](Add-HubCtrl $p $bc)
        $y += 46
    }
    [void](Add-HubCtrl $p (New-Label "Stored encrypted on this PC. Only ever sent to api.everhour.com." 24 $y 352 20 $FontSmall $UI.Muted))
    if ($H.HadKey -or $H.KeyOk) {
        $who = if ($Script:UserName) { " as $($Script:UserName)" } else { "" }
        $H.KeyStatus.ForeColor = $UI.Good
        $H.KeyStatus.Text = "Connected$who. Paste a new token only if you want to change it."
    } else {
        $H.KeyStatus.Text = "Asked to sign in first? Sign in, then press the button above once more."
        $clip = if ($RenderPreview) { "" } else { Get-ClipToken }
        if ($clip) {
            $kb.Text = $clip
            $H.KeyStatus.ForeColor = $UI.Good
            $H.KeyStatus.Text = "Found a token on your clipboard - press Connect."
        }
    }
    $H.ClipSeq = Get-ClipSeq
    return "Connect"
}

# Only something shaped like an Everhour token (hex groups joined by dashes) -
# never a random password or another service's key.
function Get-ClipToken {
    try {
        $c = [System.Windows.Forms.Clipboard]::GetText().Trim()
        if ($c.Length -le 80 -and $c -match '^[0-9a-fA-F]{4,}(-[0-9a-fA-F]{4,}){3,}$') { return $c }
    } catch { }
    return ""
}
# Windows counts every copy; looking at the number doesn't open the clipboard.
function Get-ClipSeq { if ($Script:HasWinApi) { try { return [EhWin]::GetClipboardSequenceNumber() } catch { } }; return 0 }

# Opens the browser on Everhour's profile page. Someone who isn't signed in
# gets Everhour's sign-in page and then its home page, so the button stays.
# In the setup the window steps aside, so it doesn't cover the page.
function Open-TokenPage {
    $H = $Script:Hub
    $H.Opened = $true; $H.OpenAt = $null
    try { Start-Process $TokenPage -ErrorAction Stop }
    catch {
        Write-Log "Browser didn't open: $($_.Exception.Message)"
        if ($H.KeyStatus) { $H.KeyStatus.ForeColor = $UI.Danger; $H.KeyStatus.Text = "Your browser didn't open. Go to app.everhour.com, click your name (bottom-left), My Profile." }
        return
    }
    if ($H.Mode -eq "setup") {
        $wa = [System.Windows.Forms.Screen]::FromControl($H.Form).WorkingArea
        $H.MoveTo = $wa.Right - $H.Form.Width - (Px 16); $H.Aside = $true
    }
}

# While the Connect page is open: a token that was just copied goes in by itself.
function Watch-ForToken {
    $H = $Script:Hub
    if ($H.PageName -ne "connect" -or $H.Busy -or $H.Slide -or -not $H.KeyBox -or $H.KeyBox.IsDisposed) { return }
    if ($H.OpenAt -and $H.Clock.Elapsed.TotalSeconds -ge $H.OpenAt) { Open-TokenPage; return }
    $n = Get-ClipSeq
    if ($n -eq $H.ClipSeq) { return }
    $H.ClipSeq = $n
    $t = Get-ClipToken
    if (-not $t) { return }
    $H.KeyBox.Text = $t
    $H.Form.Activate()
    Hub-Connect
}

function Build-Page-theme($p) {
    $y = Add-Hero $p "Pick a theme" "The widget behind changes as you tap."
    $i = 0
    foreach ($name in $Script:Themes.Keys) {
        [void](Add-HubCtrl $p (New-ThemeTile $name (24 + ($i % 3) * 120) ($y + [Math]::Floor($i / 3) * 76) 112 68))
        $i++
    }
    $y += 160
    [void](Add-HubCtrl $p (New-PreviewStage 24 $y 352 180 @("work")))
    return "Theme"
}

function Build-Page-shape($p) {
    $y = Add-Hero $p "Choose a shape" "Large shows today's tasks all the time. Wide and Square open them with a click."
    [void](Add-HubCtrl $p (New-ShapeTile "Large" "Always open" 24 $y 112 150))
    [void](Add-HubCtrl $p (New-ShapeTile "Square" "Compact" 144 $y 112 150))
    [void](Add-HubCtrl $p (New-ShapeTile "Wide" "Slim bar" 264 $y 112 150))
    $y += 166
    [void](Add-HubCtrl $p (New-HubToggle "Auto-hide into the screen edge" "AutoHide" 24 $y 352 "Slides away when you're not using it; a dot strip shows the status"))
    return "Shape"
}

function Build-Page-font($p) {
    $y = Add-Hero $p "Pick a font" "Inter looks like an iPhone; Doto is the Nothing-phone dot style."
    [void](Add-HubCtrl $p (New-FontList 24 $y 352 372))
    return "Font"
}

function Build-Page-size($p) {
    $y = Add-Hero $p "Text size" ""
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "Small"; V = "S" }, @{ L = "Medium"; V = "M" }, @{ L = "Large"; V = "L" }) 24 $y 352 { [string]$Script:Cfg.TextSize } { param($v) Set-Cfg "TextSize" $v })
    $y = Below $ch
    [void](Add-HubCtrl $p (New-Caps "Background" 24 $y)); $y += 22
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "Glass"; V = 60 }, @{ L = "75%"; V = 75 }, @{ L = "90%"; V = 90 }, @{ L = "Solid"; V = 100 }) 24 $y 352 { [int]$Script:Cfg.Opacity } { param($v) Set-Cfg "Opacity" ([int]$v) })
    $y = Below $ch
    [void](Add-HubCtrl $p (New-PreviewStage 24 $y 352 200 @("work")))
    return "Size"
}

function Build-Page-workday($p) {
    $H = $Script:Hub
    $y = Add-Hero $p "Your work hours" "Scroll or drag the wheels. Used for reminders."
    $hours = 0..23 | ForEach-Object { "{0:D2}" -f $_ }
    $mins = 0..11 | ForEach-Object { "{0:D2}" -f ($_ * 5) }
    $ws = Parse-HHmm $Script:Cfg.WorkStart; $we = Parse-HHmm $Script:Cfg.WorkEnd
    if (-not $ws) { $ws = New-Object TimeSpan(9, 30, 0) }
    if (-not $we) { $we = New-Object TimeSpan(18, 30, 0) }
    [void](Add-HubCtrl $p (New-Label "Start" 24 $y 160 20 $FontCaps $UI.Muted))
    [void](Add-HubCtrl $p (New-Label "End" 216 $y 160 20 $FontCaps $UI.Muted))
    $y += 22
    $upd = { Update-WorkHoursFromWheels }
    $H.WSH = New-Wheel $hours $ws.Hours 24 $y 72 150 $upd;  [void](Add-HubCtrl $p $H.WSH)
    [void](Add-HubCtrl $p (New-Label ":" 98 ($y + 60) 14 30 $FontHero $UI.Muted))
    $H.WSM = New-Wheel $mins ([int][Math]::Round($ws.Minutes / 5)) 112 $y 72 150 $upd; [void](Add-HubCtrl $p $H.WSM)
    $H.WEH = New-Wheel $hours $we.Hours 216 $y 72 150 $upd; [void](Add-HubCtrl $p $H.WEH)
    [void](Add-HubCtrl $p (New-Label ":" 290 ($y + 60) 14 30 $FontHero $UI.Muted))
    $H.WEM = New-Wheel $mins ([int][Math]::Round($we.Minutes / 5)) 304 $y 72 150 $upd; [void](Add-HubCtrl $p $H.WEM)
    $y += 166
    [void](Add-HubCtrl $p (New-Caps "Work days" 24 $y)); $y += 22
    $days = @("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun") | ForEach-Object { @{ L = $_; V = $_ } }
    $ch = Add-HubCtrl $p (New-Chips $days 24 $y 352 { @(([string]$Script:Cfg.WorkDays) -split "," | ForEach-Object { $_.Trim() } | Where-Object { $_ }) } {
        param($v)
        $order = @("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")
        Set-Cfg "WorkDays" ((@($order | Where-Object { @($v) -contains $_ })) -join ",")
    } -Multi)
    $y = Below $ch 18
    [void](Add-HubCtrl $p (New-FixedRow "Reminder when no timer is running" "Until you start a timer or clock out" "Every $($Script:NudgeMinutes) min" 24 $y))
    return "Work hours"
}

function Update-WorkHoursFromWheels {
    $H = $Script:Hub
    $s = "{0}:{1}" -f (Get-WheelValue $H.WSH), (Get-WheelValue $H.WSM)
    $e = "{0}:{1}" -f (Get-WheelValue $H.WEH), (Get-WheelValue $H.WEM)
    $Script:Cfg.WorkStart = $s; $Script:Cfg.WorkEnd = $e
    Save-Config
}

function Build-Page-breaks($p) {
    $bt = ([string]$Script:Cfg.BreakKeywords -split ",")[0].Trim()
    $y = Add-Hero $p "Breaks" "Time on the task '$bt' counts as your break. Past your daily allowance, the widget turns red."
    [void](Add-HubCtrl $p (New-FixedRow "Break when the screen locks" "Only internal meetings keep running" "Always on" 24 $y)); $y += 58
    [void](Add-HubCtrl $p (New-Caps "Daily break allowance" 24 $y)); $y += 22
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "30 min"; V = 30 }, @{ L = "45 min"; V = 45 }, @{ L = "1 hour"; V = 60 }, @{ L = "90 min"; V = 90 }) 24 $y 352 { [int]$Script:Cfg.BreakLimitMinutes } { param($v) Set-Cfg "BreakLimitMinutes" ([int][Math]::Min(600, $v)) } "min")
    $y = Below $ch
    [void](Add-HubCtrl $p (New-PreviewStage 24 $y 352 170 @("break", "overbreak")))
    return "Breaks"
}

function Build-Page-target($p) {
    $y = Add-Hero $p "Daily target" "The bar under the timer fills up towards it."
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "6 h"; V = 6 }, @{ L = "7 h"; V = 7 }, @{ L = "8 h"; V = 8 }, @{ L = "9 h"; V = 9 }) 24 $y 352 { [double]$Script:Cfg.DailyTargetHours } { param($v) Set-Cfg "DailyTargetHours" ([double][Math]::Min(24, $v)) } "h")
    $y = Below $ch
    [void](Add-HubCtrl $p (New-HubToggle "Start automatically when Windows starts" "_autostart" 24 $y)); $y += 40
    [void](Add-HubCtrl $p (New-HubToggle "Hide from screen sharing and screenshots" "HideFromCapture" 24 $y)); $y += 40
    [void](Add-HubCtrl $p (New-HubToggle "Turn red when no timer is running" "RedWhenStopped" 24 $y)); $y += 40
    return "Daily target"
}

function Build-Page-finish($p) {
    $y = Add-Hero $p "You're all set" "Here's how it works:"
    $tips = @(
        @("Round button", "start / stop (resumes last task)"),
        @("Click the widget", "today's time, task by task"),
        @("Right-click", "start a task, settings, exit"),
        @($Script:Cfg.Hotkey, "start or stop from anywhere"))
    foreach ($t in $tips) {
        [void](Add-HubCtrl $p (New-Label $t[0] 24 $y 126 22 $FontUIBold $UI.Text))
        [void](Add-HubCtrl $p (New-Label $t[1] 152 $y 228 22 $FontUI $UI.Muted))
        $y += 28
    }
    $y += 14
    $b = New-FlatButton -Text "Start tracking" -X 24 -Y $y -W 352 -H 48 -Primary
    $b.Font = $FontTitle
    $b.Add_Click({ $Script:Hub.Done = $true; $Script:Hub.Form.Close() })
    [void](Add-HubCtrl $p $b)
    $y += 60
    [void](Add-HubCtrl $p (New-PreviewStage 24 $y 352 150 @("work")))
    return "Done"
}

# Settings home: a live preview and a short list of categories, each its own
# small page.
function Build-Page-home($p) {
    $y = 4
    [void](Add-HubCtrl $p (New-PreviewStage 24 $y 352 124 @("work")))
    $y += 134
    $rows = @(
        @("How to use", { "3-minute tour" }, "tour"),
        @("Appearance", { "{0}  |  {1}" -f (Get-CurrentThemeName), $Script:Cfg.Shape }, "appearance"),
        @("Widget", { $n = @("AlwaysOnTop", "HideFromCapture", "AutoHide", "Sounds") | Where-Object { $Script:Cfg[$_] }; "{0} on" -f @($n).Count }, "behaviour"),
        @("Focus and breaks", { "{0} min focus  |  {1} min breaks" -f $Script:Cfg.FocusMinutes, $Script:Cfg.BreakLimitMinutes }, "focusbreaks"),
        @("Work hours and reminders", { "{0}-{1}" -f $Script:Cfg.WorkStart, $Script:Cfg.WorkEnd }, "workday"),
        @("Favourite tasks", { "{0} pinned" -f @(Get-Favs).Count }, "favourites"),
        @("Advanced", { "{0:0.#} h target" -f [double]$Script:Cfg.DailyTargetHours }, "advanced"),
        @("Account and updates", { if ($Script:UpdateAvail) { "Update ready" } else { "v$($Script:Version)" } }, "account"))
    foreach ($r in $rows) {
        [void](Add-HubCtrl $p (New-NavRow $r[0] $r[1] $r[2] 24 $y)); $y += 52
    }
    [void](Add-HubCtrl $p (New-Label "Changes save automatically." 24 ($y + 6) 352 20 $FontSmall $UI.Muted))
    return "Settings"
}

function Build-Page-appearance($p) {
    $y = 4
    [void](Add-HubCtrl $p (New-Caps "Theme" 24 $y)); $y += 22
    $i = 0
    foreach ($name in $Script:Themes.Keys) {
        [void](Add-HubCtrl $p (New-ThemeTile $name (24 + ($i % 3) * 120) ($y + [Math]::Floor($i / 3) * 62) 112 56))
        $i++
    }
    $y += 132
    [void](Add-HubCtrl $p (New-Caps "Shape" 24 $y)); $y += 22
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "Large"; V = "Large" }, @{ L = "Square"; V = "Square" }, @{ L = "Wide"; V = "Wide" }) 24 $y 352 { [string]$Script:Cfg.Shape } { param($v) $Script:IsExpanded = $false; Set-Cfg "Shape" $v })
    $y = Below $ch 12
    [void](Add-HubCtrl $p (New-NavRow "Font" { [string]$Script:Cfg.FontFamily } "font" 24 $y)); $y += 58
    [void](Add-HubCtrl $p (New-Caps "Text size" 24 $y)); $y += 22
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "Small"; V = "S" }, @{ L = "Medium"; V = "M" }, @{ L = "Large"; V = "L" }) 24 $y 352 { [string]$Script:Cfg.TextSize } { param($v) Set-Cfg "TextSize" $v })
    $y = Below $ch 12
    [void](Add-HubCtrl $p (New-Caps "Background" 24 $y)); $y += 22
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "Glass"; V = 60 }, @{ L = "75%"; V = 75 }, @{ L = "90%"; V = 90 }, @{ L = "Solid"; V = 100 }) 24 $y 352 { [int]$Script:Cfg.Opacity } { param($v) Set-Cfg "Opacity" ([int]$v) })
    $y = Below $ch 8
    $sp = New-PaintPanel 0 $y 1 1; [void](Add-HubCtrl $p $sp)
    return "Appearance"
}

function Build-Page-behaviour($p) {
    $y = 4
    foreach ($t in @(@("Always on top of other windows", "AlwaysOnTop", ""),
                     @("Hide from screen sharing", "HideFromCapture", "Teams, Zoom and screenshots won't see it"),
                     @("Auto-hide into the screen edge", "AutoHide", "A dot strip stays; hover it to bring the widget back"),
                     @("Privacy mode", "PrivacyMode", "Hide task names and times - or tap the eye on the widget"),
                     @("Show seconds", "ShowSeconds", ""),
                     @("Show today's progress", "ShowTodayTotal", ""),
                     @("Ask before switching tasks", "ConfirmSwitch", ""),
                     @("Clock in / clock out", "ClockInOut", "Everhour timecards; clocked out, nothing counts"),
                     @("Stay visible on Show desktop", "StayOnDesktop", "Win+D or the taskbar corner won't hide it"),
                     @("Sounds", "Sounds", ""),
                     @("Start with Windows", "_autostart", ""))) {
        [void](Add-HubCtrl $p (New-HubToggle $t[0] $t[1] 24 $y 352 $t[2]))
        $y += $(if ($t[2]) { 54 } else { 40 })
    }
    return "Widget"
}

function Build-Page-focusbreaks($p) {
    $y = 4
    foreach ($t in @(@("Smooth animations", "Animations"), @("Edge lights", "EdgeLights"), @("Turn red when no timer runs", "RedWhenStopped"))) {
        [void](Add-HubCtrl $p (New-HubToggle $t[0] $t[1] 24 $y)); $y += 40
    }
    [void](Add-HubCtrl $p (New-FixedRow "Break when the screen locks" "Only internal meetings keep running" "Always on" 24 $y)); $y += 54
    $y += 8
    [void](Add-HubCtrl $p (New-NavRow "Focus sessions" { "{0} min  |  {1} min break" -f $Script:Cfg.FocusMinutes, $Script:Cfg.FocusBreakMinutes } "focus" 24 $y)); $y += 52
    [void](Add-HubCtrl $p (New-NavRow "Breaks" { "{0} min a day" -f $Script:Cfg.BreakLimitMinutes } "breaks" 24 $y)); $y += 52
    return "Focus and breaks"
}

# ---------------------------------------------------------------------------
#  HOW TO USE: a guided tour that plays inside Settings, over real screenshots
#  (assets\tour). r = the highlighted area [x, y, w, h] in the picture's pixels.
# ---------------------------------------------------------------------------
$Script:TourScenes = @(
    @{ ch = "Get started"; img = "hub-setup-welcome"; r = @(325, 752, 145, 50); t = "Install it"; d = "Unzip the package and double-click Install Everhour Widget. A short setup opens; press Get started." }
    @{ ch = "Get started"; img = "hub-setup-connect"; r = @(30, 188, 440, 262); t = "Everhour opens by itself"; d = "Your browser opens the page with your API Token. Sign in if asked, scroll to Application Access and copy it." }
    @{ ch = "Get started"; img = "hub-setup-connect"; r = @(30, 450, 440, 48); t = "It connects by itself"; d = "The copied token goes in here and is checked. You can also paste it and press Connect." }
    @{ ch = "Get started"; img = "hub-setup-theme"; r = @(30, 160, 440, 190); t = "Make it yours"; d = "Theme, shape, font, work hours, breaks and target. With a company package these are already set." }
    @{ ch = "Get started"; img = "hub-setup-finish"; r = @(30, 318, 440, 66); t = "Start tracking"; d = "Press Start tracking. From now on the widget starts with Windows by itself." }
    @{ ch = "The widget"; img = "large-running"; r = @(358, 63, 42, 42); t = "Start and stop"; d = "The round button starts or stops the timer. When nothing runs, it resumes your last task." }
    @{ ch = "The widget"; img = "large-running"; r = @(57, 112, 270, 62); t = "The task's whole day"; d = "The big timer counts everything you did on this task today, the same total Everhour shows." }
    @{ ch = "The widget"; img = "large-running"; r = @(262, 174, 146, 20); t = "This session"; d = "Came back to a task? Session shows only the time since you started it again." }
    @{ ch = "The widget"; img = "large-running"; r = @(57, 174, 350, 40); t = "Today's progress"; d = "All of today's time, filling up towards your daily target." }
    @{ ch = "The widget"; img = "large-running"; r = @(282, 70, 32, 28); t = "Comment"; d = "The bubble adds a comment to what you're doing; it appears in Everhour. Filled means there is one." }
    @{ ch = "The widget"; img = "large-running"; r = @(44, 44, 377, 566); t = "Edge lights"; d = "The dots round the border complete one lap every minute, on tasks and on breaks." }
    @{ ch = "Today and This week"; img = "large-running"; r = @(57, 232, 350, 162); t = "Today"; d = "Every task you tracked today. Double-click one to start it again; scroll for more." }
    @{ ch = "Today and This week"; img = "large-week-scrolled"; r = @(57, 266, 358, 196); t = "This week"; d = "Click This week for the whole week. Only one list is open at a time." }
    @{ ch = "Today and This week"; img = "large-groups-closed"; r = @(57, 232, 350, 68); t = "Close both"; d = "Click a heading to close its list; the widget gets shorter." }
    @{ ch = "Start, stop, switch"; img = "large-running"; r = @(57, 440, 350, 98); t = "Quick switch"; d = "Your favourite tasks, one click to start. Pin up to five with the star in the task picker." }
    @{ ch = "Start, stop, switch"; img = "large-running"; r = @(65, 555, 335, 38); t = "Switch, Stop, Settings"; d = "Switch opens the task picker: recent tasks, live search and a comment." }
    @{ ch = "Start, stop, switch"; mock = "keys"; t = "From anywhere"; d = "Press Ctrl + Alt + E in any app to start or stop, even when the widget is hidden." }
    @{ ch = "Start, stop, switch"; mock = "menu"; t = "Right-click for more"; d = "Favourites, focus, comment, add missed time, hide names, shape, settings and this tour." }
    @{ ch = "Clock in, clock out"; img = "large-clockedin-running"; r = @(245, 555, 109, 38); t = "Clock in and out"; d = "One click clocks you in or out in Everhour. Clocking out stops the running timer too." }
    @{ ch = "Clock in, clock out"; img = "large-clockedout"; r = @(57, 112, 300, 62); t = "Clocked out"; d = "The widget rests: nothing counts and nothing turns red until you clock in again." }
    @{ ch = "Colours"; img = "large-break"; r = @(44, 44, 377, 566); t = "On a break"; d = "Teal with a steaming cup. The bar shows how much of today's break allowance you've used." }
    @{ ch = "Colours"; img = "large-overbreak"; r = @(44, 44, 377, 566); t = "Break over the limit"; d = "Red-orange with chasing lights and an alert. Time to get back." }
    @{ ch = "Colours"; img = "large-stopped"; r = @(57, 112, 300, 62); t = "No timer running"; d = "The widget turns red and counts how long the timer has been off." }
    @{ ch = "Screen lock"; img = "hub-settings-focusbreaks"; r = @(28, 232, 446, 58); t = "Lock the screen = break"; d = "Press Win + L while you work and your break starts by itself. Unlock, and your task carries on. This is always on." }
    @{ ch = "Screen lock"; img = "large-meeting"; r = @(57, 112, 270, 62); t = "Only internal meetings keep running"; d = "On a task named Internal meeting, a lock changes nothing. Client meetings, calls and training become a break." }
    @{ ch = "Reminder"; img = "reminder"; r = $null; t = "No timer running?"; d = "After five minutes without a timer, and every five minutes after that, this small window asks you to start one." }
    @{ ch = "Focus"; img = "large-focus"; r = @(57, 66, 190, 34); t = "Focus sessions"; d = "Right-click, Focus, 25 or 50 min. The lights count down, then a chime and a break." }
    @{ ch = "Privacy"; img = "large-privacy"; r = @(314, 70, 32, 28); t = "Hide names and times"; d = "Click the eye and everything turns into dots. Also hidden from screen sharing." }
    @{ ch = "Shapes"; img = "square-running"; r = $null; t = "Square"; d = "A compact square. Click it to open the lists." }
    @{ ch = "Shapes"; img = "wide-running"; r = $null; t = "Wide"; d = "A slim bar for the top or bottom of the screen." }
    @{ ch = "Shapes"; img = "peek-stopped"; r = $null; t = "Auto-hide"; d = "The widget slides into the screen edge; this strip keeps showing the status. Hover it to bring it back." }
    @{ ch = "Settings"; img = "hub-settings-home"; r = @(30, 240, 440, 520); t = "Settings"; d = "Short pages; every change saves and shows on the widget at once." }
    @{ ch = "Settings"; img = "hub-settings-appearance"; r = @(30, 100, 440, 155); t = "Appearance"; d = "Six themes, three shapes, twelve fonts, text size and background." }
    @{ ch = "Settings"; img = "hub-settings-workday"; r = @(30, 190, 440, 190); t = "Work hours"; d = "Scroll the wheels to set your hours, then pick your work days." }
    @{ ch = "Updates"; img = "large-update-pill"; r = @(76, 68, 124, 30); t = "Always up to date"; d = "New versions install themselves. If you turned that off, click the Update pill." }
)
foreach ($sc in $Script:TourScenes) { $sc.Ms = [Math]::Max(5200, [Math]::Min(9500, 3200 + $sc.d.Length * 38)) }

# Every file the widget needs besides the script; missing ones are fetched.
$Script:TourImages = @{}
function Get-TourImage([string]$name) {
    if ($Script:TourImages.ContainsKey($name)) { return $Script:TourImages[$name] }
    $f = Join-Path $ScriptDir "assets\tour\$name.png"
    if (-not (Test-Path $f)) { return $null }
    try {
        # read into memory so the file isn't kept locked (updates replace it)
        $ms = New-Object System.IO.MemoryStream(, [IO.File]::ReadAllBytes($f))
        $tmp = [System.Drawing.Image]::FromStream($ms)
        $bmp = New-Object System.Drawing.Bitmap($tmp)
        $tmp.Dispose(); $ms.Dispose()
        $Script:TourImages[$name] = $bmp
        return $bmp
    } catch { return $null }
}

function Build-Page-tour($p) {
    $H = $Script:Hub
    $H.Tour = @{ Idx = 0; T0 = $H.Clock.Elapsed.TotalSeconds; Playing = $true; Paused = 0.0; From = $null; Pt = $null }
    $stage = New-PaintPanel 24 4 352 330
    $stage.Add_Paint({ param($s, $e) $g = Start-Paint $e; try { Draw-TourStage $g $s.Width $s.Height } catch { } })
    $stage.Cursor = "Hand"
    $stage.Add_Click({ Tour-Toggle })
    [void](Add-HubCtrl $p $stage)
    $Script:Hub.Stages += $stage
    $H.TourStage = $stage
    $H.TourChap = New-Label "" 24 344 352 18 $FontCaps $UI.Accent
    $H.TourTitle = New-Label "" 24 362 352 28 $FontTitle $UI.Text
    $H.TourText = New-Label "" 24 392 352 62 $FontUI $UI.Muted
    foreach ($c in @($H.TourChap, $H.TourTitle, $H.TourText)) { [void](Add-HubCtrl $p $c) }
    $bPrev = New-FlatButton -Text ([string][char]0x2039) -X 24 -Y 462 -W 52 -H 36
    $bPrev.Font = $FontTitle
    $bPrev.Add_Click({ Tour-Go ($Script:Hub.Tour.Idx - 1) })
    $H.TourPlay = New-FlatButton -Text "Pause" -X 82 -Y 462 -W 96 -H 36 -Primary
    $H.TourPlay.Add_Click({ Tour-Toggle })
    $bNext = New-FlatButton -Text ([string][char]0x203A) -X 184 -Y 462 -W 52 -H 36
    $bNext.Font = $FontTitle
    $bNext.Add_Click({ Tour-Go ($Script:Hub.Tour.Idx + 1) })
    $H.TourCount = New-Label "" 244 470 132 22 $FontSmall $UI.Muted
    $H.TourCount.TextAlign = "MiddleRight"
    foreach ($c in @($bPrev, $H.TourPlay, $bNext, $H.TourCount)) { [void](Add-HubCtrl $p $c) }
    # scrub bar: one segment per step, click to jump
    $bar = New-PaintPanel 24 508 352 14
    $bar.Cursor = "Hand"
    $bar.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e
        $n = $Script:TourScenes.Count; $gap = [single](Px 2)
        $w = ($s.Width - ($n - 1) * $gap) / $n; $h = [single](Px 5); $y = ($s.Height - $h) / 2
        $T = $Script:Hub.Tour
        for ($i = 0; $i -lt $n; $i++) {
            $x = $i * ($w + $gap)
            Fill-Round $g $UI.Line $x $y $w $h ($h / 2)
            $frac = if ($i -lt $T.Idx) { 1.0 } elseif ($i -gt $T.Idx) { 0.0 } else { [Math]::Min(1.0, (Get-TourElapsed) / ($Script:TourScenes[$i].Ms / 1000.0)) }
            if ($frac -gt 0) { Fill-Round $g $UI.Accent $x $y ([Math]::Max($h, $w * $frac)) $h ($h / 2) }
        }
    })
    $bar.Add_MouseClick({ param($s, $e) Tour-Go ([int][Math]::Floor($e.X / $s.Width * $Script:TourScenes.Count)) })
    [void](Add-HubCtrl $p $bar)
    $Script:Hub.Stages += $bar
    if (Test-Path (Join-Path $ScriptDir "assets\guide.html")) {
        $big = New-FlatButton -Text "Watch it full size in your browser" -X 24 -Y 532 -W 352 -H 32 -Ghost
        $big.Add_Click({ Open-Guide })
        [void](Add-HubCtrl $p $big)
    }
    Ensure-Assets
    Tour-Go 0
    return "How to use"
}

function Get-TourElapsed {
    $T = $Script:Hub.Tour
    if (-not $T.Playing) { return $T.Paused }
    return $Script:Hub.Clock.Elapsed.TotalSeconds - $T.T0
}

function Tour-Go([int]$i) {
    $H = $Script:Hub; $T = $H.Tour
    if (-not $T) { return }
    $n = $Script:TourScenes.Count
    $i = [Math]::Max(0, [Math]::Min($n - 1, $i))
    $T.From = $T.Pt
    $T.Idx = $i
    $T.T0 = $H.Clock.Elapsed.TotalSeconds; $T.Paused = 0.0
    $sc = $Script:TourScenes[$i]
    $H.TourChap.Text = $sc.ch.ToUpper()
    $H.TourTitle.Text = $sc.t
    $H.TourText.Text = $sc.d
    $H.TourCount.Text = "Step $($i + 1) of $n"
    $H.TourStage.Invalidate()
}

function Tour-Toggle {
    $T = $Script:Hub.Tour
    if (-not $T) { return }
    if ($T.Playing) { $T.Paused = Get-TourElapsed; $T.Playing = $false; $Script:Hub.TourPlay.Text = "Play" }
    else {
        if ($T.Idx -eq $Script:TourScenes.Count - 1 -and $T.Paused -ge $Script:TourScenes[$T.Idx].Ms / 1000.0) { Tour-Go 0 }
        $T.T0 = $Script:Hub.Clock.Elapsed.TotalSeconds - $T.Paused; $T.Playing = $true; $Script:Hub.TourPlay.Text = "Pause"
    }
}

# called from the hub clock: move on when a step's time is up
function Tour-Tick {
    $H = $Script:Hub; $T = $H.Tour
    if (-not $T -or $H.PageName -ne "tour" -or -not $T.Playing) { return }
    if ((Get-TourElapsed) -ge $Script:TourScenes[$T.Idx].Ms / 1000.0) {
        if ($T.Idx -lt $Script:TourScenes.Count - 1) { Tour-Go ($T.Idx + 1) }
        else { $T.Paused = $Script:TourScenes[$T.Idx].Ms / 1000.0; $T.Playing = $false; $H.TourPlay.Text = "Replay" }
    }
}

function Draw-TourStage($g, [int]$w, [int]$h) {
    $T = $Script:Hub.Tour
    $sc = $Script:TourScenes[$T.Idx]
    $el = Get-TourElapsed
    Fill-Round $g (ToColor "#14110F") 0 0 ($w - 1) ($h - 1) (Px 14)
    $acc = $UI.Accent
    if ($sc.mock -eq "keys") {
        $keys = @("Ctrl", "Alt", "E"); $kw = @((Px 70), (Px 60), (Px 50)); $kh = [single](Px 52)
        $total = ($kw | Measure-Object -Sum).Sum + 2 * (Px 36)
        $x = ($w - $total) / 2; $y = ($h - $kh) / 2 - (Px 10)
        for ($i = 0; $i -lt 3; $i++) {
            $down = ($el -ge 0.6 + $i * 0.35 -and $el -lt 2.4)
            $dy = if ($down) { Px 4 } else { 0 }
            Fill-Round $g (ToColor "#0A0807") $x ($y + (Px 6)) $kw[$i] $kh (Px 10)
            Fill-Round $g $(if ($down) { $acc } else { ToColor "#2B2420" }) $x ($y + $dy) $kw[$i] $kh (Px 10)
            Draw-Text $g $keys[$i] (Get-SceneFont ([single](Px 18)) -Bold) $(if ($down) { ToColor "#1A1410" } else { ToColor "#F3EEE8" }) $x ($y + $dy) $kw[$i] $kh "Center"
            $x += $kw[$i]
            if ($i -lt 2) { Draw-Text $g "+" (Get-SceneFont ([single](Px 18)) -Bold) (ToColor "#8D8178") $x $y (Px 36) $kh "Center"; $x += Px 36 }
        }
        Draw-Text $g "Works in any app" (Get-SceneFont ([single](Px 13))) (ToColor "#C9BFB5") 0 ($y + $kh + (Px 16)) $w (Px 22) "Center"
        $T.Pt = $null
        return
    }
    if ($sc.mock -eq "menu") {
        $items = @("Start a timer...", "Stop timer", "Favourites", "Focus", "-", "Comment...", "Add missed time...", "Hide names and times", "-", "Shape: switch to square", "Settings...", "How to use...")
        $mw = [single](Px 220); $ih = [single](Px 22)
        $mh = ($items | ForEach-Object { if ($_ -eq "-") { Px 9 } else { $ih } } | Measure-Object -Sum).Sum + (Px 12)
        $mx = ($w - $mw) / 2; $my = ($h - $mh) / 2
        Fill-Round $g (ToColor "#26201D") $mx $my $mw $mh (Px 8)
        $real = @($items | Where-Object { $_ -ne "-" })
        $hi = $real[[int][Math]::Floor([Math]::Max(0, $el - 0.5) / 0.52) % $real.Count]
        $yy = $my + (Px 6)
        foreach ($it in $items) {
            if ($it -eq "-") { Fill-Round $g (ToColor "#3A322D") ($mx + (Px 8)) ($yy + (Px 4)) ($mw - (Px 16)) 1 0; $yy += Px 9; continue }
            if ($it -eq $hi) { Fill-Round $g (ToColor "#3D342E") ($mx + (Px 4)) $yy ($mw - (Px 8)) $ih (Px 5) }
            Draw-Text $g $it (Get-SceneFont ([single](Px 12.5))) (ToColor "#ECE6DF") ($mx + (Px 14)) $yy ($mw - (Px 20)) $ih "Left"
            $yy += $ih
        }
        $T.Pt = $null
        return
    }
    $img = Get-TourImage $sc.img
    if (-not $img) {
        Draw-Text $g "Getting the tour pictures..." (Get-SceneFont ([single](Px 13))) (ToColor "#C9BFB5") 0 0 $w $h "Center"
        return
    }
    $pad = [single](Px 12)
    $k = [Math]::Min(($w - 2 * $pad) / $img.Width, ($h - 2 * $pad) / $img.Height)
    $iw = [single]($img.Width * $k); $ih2 = [single]($img.Height * $k)
    $dx = [single](($w - $iw) / 2); $dy = [single](($h - $ih2) / 2)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.DrawImage($img, $dx, $dy, $iw, $ih2)
    $target = New-Object System.Drawing.PointF(($dx + $iw * 0.62), ($dy + $ih2 * 0.55))
    if ($sc.r) {
        $r = $sc.r; $sp = [single](Px 4)
        $rx = $dx + $r[0] * $k - $sp; $ry = $dy + $r[1] * $k - $sp; $rw = $r[2] * $k + 2 * $sp; $rh = $r[3] * $k + 2 * $sp
        # dim everything but the highlighted part
        $hole = New-RoundPath $rx $ry $rw $rh (Px 8)
        $region = New-Object System.Drawing.Region((New-Object System.Drawing.RectangleF($dx, $dy, $iw, $ih2)))
        $region.Exclude($hole)
        $dim = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(160, 8, 6, 5))
        $g.FillRegion($dim, $region); $dim.Dispose(); $region.Dispose()
        $pen = New-Object System.Drawing.Pen($acc, [single](Px 2)); $g.DrawPath($pen, $hole); $pen.Dispose(); $hole.Dispose()
        $target = New-Object System.Drawing.PointF(($dx + ($r[0] + [Math]::Min($r[2] * 0.5, 60)) * $k), ($dy + ($r[1] + $r[3] * 0.5) * $k))
    }
    # the cursor glides to the highlight, then clicks
    $from = if ($T.From) { $T.From } else { New-Object System.Drawing.PointF(($w * 0.85), ($h * 0.9)) }
    $p = Ease (($el - 0.25) / 0.9)
    $cx = $from.X + ($target.X - $from.X) * $p; $cy = $from.Y + ($target.Y - $from.Y) * $p
    $T.Pt = New-Object System.Drawing.PointF($cx, $cy)
    $rp = ($el - 1.25) / 0.7
    if ($rp -gt 0 -and $rp -lt 1) {
        $rr = (Px 5) + (Px 22) * $rp
        $rpen = New-Object System.Drawing.Pen((A ([System.Drawing.Color]::White) ([int](220 * (1 - $rp)))), [single](Px 2.5))
        $g.DrawEllipse($rpen, ($target.X - $rr), ($target.Y - $rr), (2 * $rr), (2 * $rr)); $rpen.Dispose()
    }
    $state = $g.Save()
    $g.TranslateTransform($cx, $cy); $g.ScaleTransform([single]$Script:Scale, [single]$Script:Scale)
    Draw-Cursor $g 0 0
    $g.Restore($state)
}

# Fetch any shipped file that's missing (deleted, or a font Windows held on to
# during an update). Each is checked against the signed list of this version
# before it is put in place.
$Script:AssetWorker = {
    param($Base, $Root, $Files)
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
    $got = 0; $err = ""
    foreach ($f in $Files) {
        $dst = Join-Path $Root ($f.p -replace "/", "\"); $part = "$dst.part"
        try {
            New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
            try { Invoke-WebRequest -Uri ($Base + $f.p) -OutFile $part -UseBasicParsing -TimeoutSec 20 }
            catch {
                # same IPv6 trouble as the update check: retry with curl over IPv4
                $curl = Join-Path $env:WINDIR "System32\curl.exe"
                if (-not (Test-Path $curl)) { throw }
                & $curl -4 -s -f -L --proto "=https" --proto-redir "=https" -m 120 -o $part ($Base + $f.p)
                if ($LASTEXITCODE -ne 0) { throw "curl exit $LASTEXITCODE" }
            }
            if ((Get-FileHash $part -Algorithm SHA256).Hash -ne $f.h) { throw "$($f.p) is not the signed file" }
            Move-Item $part $dst -Force
            $got++
        } catch { $err = $_.Exception.Message; Remove-Item $part -Force -ErrorAction SilentlyContinue }
    }
    [pscustomobject]@{ Name = "assets"; Ok = ($err -eq ""); Code = 0; Data = $got; Error = $err }
}.ToString()

function Ensure-Assets([switch]$Force) {
    if ($Script:AssetsBusy -or $RenderPreview) { return }
    if (-not $Force -and $Script:AssetsChecked) { return }
    $Script:AssetsChecked = $true
    if (Test-Path (Join-Path $ScriptDir ".git")) { return }
    $rf = Join-Path $ScriptDir ($Script:ReleaseFile -replace "/", "\")
    if (-not (Test-Path $rf)) { return }
    $rel = Read-Release ([IO.File]::ReadAllText($rf))
    if (-not $rel -or $rel.Version -ne $Script:Version) { return }
    $missing = @($rel.Files | Where-Object { $_.p -like "assets/*" -and -not (Test-Path (Join-Path $ScriptDir ($_.p -replace "/", "\")) -ErrorAction SilentlyContinue) })
    if ($missing.Count -eq 0) { return }
    $Script:AssetsBusy = $true
    $ps = [powershell]::Create()
    $ps.RunspacePool = $Script:Pool
    [void]$ps.AddScript($Script:AssetWorker).AddArgument($Script:UpdateBase).AddArgument($ScriptDir).AddArgument($missing)
    $h = $ps.BeginInvoke()
    [void]$Script:Jobs.Add([pscustomobject]@{ PS = $ps; Handle = $h; OnDone = {
        param($m)
        $Script:AssetsBusy = $false
        $r = $m["assets"]
        if ($r) { Write-Log "Fetched $($r.Data) missing file(s)$(if ($r.Error) { ': ' + $r.Error })" }
        if ($r -and [int]$r.Data -gt 0) { $Script:FamCache = @{}; Load-Fonts; Apply-Theme }   # fetched fonts show at once
        if ($Script:HubOpen -and $Script:Hub.TourStage -and -not $Script:Hub.TourStage.IsDisposed) { $Script:Hub.TourStage.Invalidate() }
    } })
}

# The update card: what's going on, and the one button that fits.
function Get-UpdateInfo {
    $v = $Script:Version
    $c = @{ Icon = "ok"; Title = "You're up to date"; Sub = "You have version $v"; Body = ""; Button = "Check for updates"; Primary = $false }
    $new = if ($Script:UpdateAvail) { "Version $($Script:UpdateAvail.Version)" } else { "" }
    if ($Script:UpdPhase -eq "check") { $c.Icon = "busy"; $c.Title = "Checking for updates..."; $c.Button = "" }
    elseif ($Script:UpdPhase -eq "get") {
        $c.Icon = "busy"; $c.Title = "Downloading version $($Script:UpdateAvail.Version)..."; $c.Button = ""
        $c.Body = "The widget restarts by itself when it's done. Your timer keeps running."
    } elseif ($Script:UpdHeld) {
        $c.Icon = "get"; $c.Title = "$new is downloaded"; $c.Body = "It installs as soon as you close this window."
        $c.Button = "Restart and install"; $c.Primary = $true
    } elseif ($Script:UpdError -eq "install") {
        $c.Icon = "bad"; $c.Title = "The update didn't install"; $c.Sub = "You still have version $v"
        $c.Body = if ($Script:Cfg.AutoUpdate) { "Nothing was changed. The widget tries again by itself, or you can try now." } else { "Nothing was changed. Try again now, or in a while." }
        $c.Button = "Try again"; $c.Primary = $true
    } elseif ($Script:UpdError -eq "verify" -and -not $new) {
        $c.Icon = "bad"; $c.Title = "The update couldn't be verified"; $c.Body = "Nothing was changed. The widget looks again by itself later."; $c.Button = "Try again"
    } elseif ($Script:UpdError -and -not $new) {
        $c.Icon = "off"; $c.Title = "Couldn't check for updates"; $c.Body = "Is this PC online? The widget also keeps trying by itself."; $c.Button = "Try again"
    } elseif ($new) {
        $c.Icon = "get"; $c.Title = "$new is ready"; $c.Body = [string]$Script:UpdateAvail.Notes
        if ($Script:UpdRetry) { $c.Body = "It didn't start on this PC last time, so version $v was put back." }
        elseif ($Script:AutoInstallPending) { $c.Sub = "Installs when you close this window" }
        $c.Button = "Download and install"; $c.Primary = $true
    } elseif ($Script:UpdSkipped) {
        $c.Icon = "off"; $c.Title = "You have version $v"; $c.Sub = "Version $($Script:UpdSkipped) didn't start on this PC"
        $c.Body = "So version $v was put back. The next version installs as usual."
    } elseif ($Script:UpdOkAt) {
        $at = $Script:UpdOkAt
        $when = if (((Get-Date) - $at).TotalMinutes -lt 2) { "just now" } elseif ($at.Date -eq (Get-Date).Date) { "at " + $at.ToString("HH:mm") } else { "on " + $at.ToString("d MMM", [Globalization.CultureInfo]::InvariantCulture) }
        $c.Sub = "Version $v  |  checked $when"
    } else { $c.Title = "You have version $v"; $c.Sub = "Not checked since the last start" }
    return $c
}
function Use-UpdateButton {
    if ($Script:UpdHeld) { $Script:UpdWanted = $true; $Script:Hub.Form.Close() }       # goes on within a second
    elseif ($Script:UpdateAvail) { Install-Update }
    else { Check-Update -Manual }
}
function New-UpdateCard([int]$x, [int]$y) {
    $p = New-PaintPanel $x $y 352 110
    $b = New-FlatButton -Text "" -X 14 -Y 58 -W 324 -H 38 -Primary
    $b.BackColor = $UI.Card; $b.FlatAppearance.MouseOverBackColor = $UI.Card; $b.FlatAppearance.MouseDownBackColor = $UI.Card
    $b.TabStop = $false      # never the key's target: a stray Space or Enter must not restart the widget
    $b.Add_Click({ $Script:Hub.Form.ActiveControl = $null; Use-UpdateButton })
    $b.Tag = @{ Hover = $false; Primary = $true }
    $b.Add_MouseEnter({ $this.Tag.Hover = $true; $this.Invalidate() })
    $b.Add_MouseLeave({ $this.Tag.Hover = $false; $this.Invalidate() })
    $b.Add_Paint({      # rounded, like the card it sits in
        param($s, $e)
        $g = Start-Paint $e; $t = $s.Tag
        $g.Clear($UI.Card)
        $w = $s.Width - 1; $h = $s.Height - 1; $r = [single](Px 9)
        $edge = if ($s.Focused -and $s.ShowFocusCues) { $UI.Text } elseif ($t.Primary) { $null } else { $UI.Line }
        $fill = if ($t.Primary) { if ($t.Hover) { $UI.AccentH } else { $UI.Accent } } elseif ($t.Hover) { $UI.Sel } else { $UI.Card }
        if ($edge) { Fill-Round $g $edge 0 0 $w $h $r; $o = [single](Px 1.2); Fill-Round $g $fill $o $o ($w - 2 * $o) ($h - 2 * $o) ($r - $o) }
        else { Fill-Round $g $fill 0 0 $w $h $r }
        Draw-UiText $g $s.Text $(if ($t.Primary) { $FontUIBold } else { $FontUI }) $(if ($t.Primary) { $UI.OnAccent } else { $UI.Text }) $s.ClientRectangle "Center"
    })
    $p.Controls.Add($b)
    $p.Tag = @{ Btn = $b; Info = $null }
    $p.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e; $c = $s.Tag.Info
        if (-not $c) { return }
        Fill-Round $g $UI.Card 0 0 ($s.Width - 1) ($s.Height - 1) (Px 12)
        $col = switch ($c.Icon) { "bad" { $UI.Danger } "off" { $UI.Muted } default { $UI.Accent } }
        $cx = [single](Px 32); $cy = [single](Px 30); $u = [single](Px 1)
        Fill-Circle $g (Mix $UI.Card $col 0.2) $cx $cy ([single](Px 17))
        $pen = New-Object System.Drawing.Pen($col, ([single](Px 2.2)))
        $pen.StartCap = "Round"; $pen.EndCap = "Round"; $pen.LineJoin = "Round"
        $pts = { param($a) , [System.Drawing.PointF[]]@($a | ForEach-Object { New-Object System.Drawing.PointF(($cx + $_[0] * $u), ($cy + $_[1] * $u)) }) }
        switch ($c.Icon) {
            "ok"    { $g.DrawLines($pen, (& $pts @(@(-6, 0.5), @(-2, 4.5), @(6.5, -4.5)))) }
            "get"   { $g.DrawLines($pen, (& $pts @(@(0, -7), @(0, 3)))); $g.DrawLines($pen, (& $pts @(@(-4, -1), @(0, 3), @(4, -1)))); $g.DrawLines($pen, (& $pts @(@(-6, 7), @(6, 7)))) }
            "busy"  { $g.DrawArc($pen, ($cx - 8 * $u), ($cy - 8 * $u), (16 * $u), (16 * $u), [single](($Script:Hub.Clock.Elapsed.TotalSeconds * 300) % 360), 250) }
            default { $g.DrawLines($pen, (& $pts @(@(0, -7), @(0, 1.5)))); Fill-Circle $g $col $cx ($cy + 6.5 * $u) ([single](1.6 * $u)) }
        }
        $pen.Dispose()
        $tx = Px 60; $tw = $s.Width - $tx - (Px 12)
        Draw-UiText $g $c.Title $FontUIBold $UI.Text (New-Object System.Drawing.Rectangle($tx, (Px 9), $tw, (Px 22)))
        Draw-UiText $g $c.Sub $FontUI $UI.Muted (New-Object System.Drawing.Rectangle($tx, (Px 30), $tw, (Px 22)))
        if ($c.Body) {
            [System.Windows.Forms.TextRenderer]::DrawText($g, $c.Body, $FontUI, (New-Object System.Drawing.Rectangle((Px 14), (Px 60), ($s.Width - (Px 28)), ($s.Tag.Btn.Top - (Px 60)))), $UI.Text,
                ([System.Windows.Forms.TextFormatFlags]::WordBreak -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix))
        }
        if ($c.Icon -eq "busy") {
            # a light running along where the button was
            $bw = $s.Width - (Px 28); $by = $s.Tag.Btn.Top + (Px 17); $lw = $bw * 0.3
            Fill-Round $g $UI.Line (Px 14) $by $bw (Px 4) (Px 2)
            $f = 0.5 - 0.5 * [Math]::Cos($Script:Hub.Clock.Elapsed.TotalSeconds * 2.6)
            Fill-Round $g $UI.Accent ((Px 14) + ($bw - $lw) * $f) $by $lw (Px 4) (Px 2)
        }
    })
    return $p
}
# Shows the current state; what's below the card moves along with its height.
function Show-UpdateState {
    if (-not $Script:HubOpen -or -not $Script:Hub) { return }
    $p = $Script:Hub.UpdCard
    if (-not $p -or $p.IsDisposed) { return }
    $c = Get-UpdateInfo; $b = $p.Tag.Btn; $p.Tag.Info = $c
    $top = 64
    if ($c.Body) {
        $sz = [System.Windows.Forms.TextRenderer]::MeasureText($c.Body, $FontUI, (New-Object System.Drawing.Size((Px 324), 0)), ([System.Windows.Forms.TextFormatFlags]::WordBreak -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix))
        $top += [int][Math]::Ceiling($sz.Height / $Script:Scale) + 8
    }
    $b.Text = $c.Button; $b.Visible = [bool]$c.Button; $b.Top = Px $top
    $b.Tag.Primary = $c.Primary; $b.Invalidate()
    $bottom = $p.Bottom; $d = (Px ($top + 52)) - $p.Height
    if ($d -ne 0) {
        $p.Height += $d
        if ($p.Parent) { foreach ($o in $p.Parent.Controls) { if ($o -ne $p -and $o.Top -ge $bottom) { $o.Top += $d } } }
    }
    $p.Invalidate()
}

function Build-Page-account($p) {
    $H = $Script:Hub
    $y = 4
    [void](Add-HubCtrl $p (New-Caps "Updates" 24 $y)); $y += 22
    $H.UpdCard = New-UpdateCard 24 $y
    [void](Add-HubCtrl $p $H.UpdCard)
    Show-UpdateState
    $y = Below $H.UpdCard 10
    [void](Add-HubCtrl $p (New-HubToggle "Install updates automatically" "AutoUpdate" 24 $y 352 "Recommended. Your settings and timer are kept.")); $y += 58
    [void](Add-HubCtrl $p (New-Caps "Account" 24 $y)); $y += 22
    $who = if ($Script:LastError -eq "AUTH") { "Your API token was rejected" } elseif ($Script:UserName) { "Connected as $($Script:UserName)" } else { "Connected to Everhour" }
    $H.AcctLabel = New-Label $who 24 $y 352 22 $FontUIBold $(if ($Script:LastError -eq "AUTH") { $UI.Danger } else { $UI.Text })
    [void](Add-HubCtrl $p $H.AcctLabel); $y += 30
    [void](Add-HubCtrl $p (New-NavRow "Change API token" $null "connect" 24 $y)); $y += 50
    [void](Add-HubCtrl $p (New-ActionRow "Test connection" { Hub-TestConnection } 24 $y)); $y += 50
    [void](Add-HubCtrl $p (New-ActionRow "Run the setup guide again" { $Script:Hub.RunSetup = $true; $Script:Hub.Form.Close() } 24 $y)); $y += 50
    [void](Add-HubCtrl $p (New-ActionRow "Open log folder" { Start-Process explorer.exe $ConfigDir } 24 $y)); $y += 60
    [void](Add-HubCtrl $p (New-ActionRow "Uninstall the widget..." {
        # a separate process asks first, then closes this one and cleans up
        $target = if (Test-Path (Join-Path $InstallDir "EverhourWidget.ps1")) { Join-Path $InstallDir "EverhourWidget.ps1" } else { $ScriptPath }
        Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$target`" -Uninstall" -WindowStyle Hidden
    } 24 $y)); $y += 47
    $sp = New-PaintPanel 0 $y 1 1; [void](Add-HubCtrl $p $sp)
    return "Account and updates"
}
function Build-Page-focus($p) {
    $H = $Script:Hub
    $y = Add-Hero $p "Focus sessions" "Work in focused blocks. The edge lights count down; when time's up you get a chime and a break."
    [void](Add-HubCtrl $p (New-Caps "Focus for" 24 $y)); $y += 22
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "25 min"; V = 25 }, @{ L = "45 min"; V = 45 }, @{ L = "50 min"; V = 50 }) 24 $y 352 { [int]$Script:Cfg.FocusMinutes } { param($v) Set-Cfg "FocusMinutes" ([int][Math]::Max(5, [Math]::Min(180, $v))) } "min")
    $y = Below $ch
    [void](Add-HubCtrl $p (New-Caps "Then a break of" 24 $y)); $y += 22
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "None"; V = 0 }, @{ L = "5 min"; V = 5 }, @{ L = "10 min"; V = 10 }, @{ L = "15 min"; V = 15 }) 24 $y 352 { [int]$Script:Cfg.FocusBreakMinutes } { param($v) Set-Cfg "FocusBreakMinutes" ([int][Math]::Min(60, $v)) } "min")
    $y = Below $ch
    $bt = if ($Script:Cfg.BreakTaskName) { "Uses '$($Script:Cfg.BreakTaskName)'" } else { "Looks for your task '$($Script:Cfg.BreakKeywords)'" }
    [void](Add-HubCtrl $p (New-HubToggle "Switch to my break task and back" "FocusAutoBreak" 24 $y 352 $bt)); $y += 62
    $b = New-FlatButton -Text "Start a focus session now" -X 24 -Y $y -W 352 -H 42 -Primary
    $b.Add_Click({ $Script:Hub.After = { Start-Focus 0 }; $Script:Hub.Form.Close() })
    [void](Add-HubCtrl $p $b)
    return "Focus"
}

function Build-Page-favourites($p) {
    $y = Add-Hero $p "Favourite tasks" "Up to 5. They show as one-click chips on the widget and in the right-click menu. Pin tasks with the star in the task picker."
    $favs = @(Get-Favs)
    if ($favs.Count -eq 0) {
        [void](Add-HubCtrl $p (New-Label "Nothing pinned yet." 24 $y 352 22 $FontUI $UI.Muted)); $y += 34
    }
    foreach ($fv in $favs) {
        $row = New-ActionRow ([string]$fv.Name) { param($row) Toggle-Fav $row.Tag.FavId ""; Hub-Go "favourites" 1 -NoAnim } 24 $y
        $row.Tag.FavId = [string]$fv.Id
        $row.Tag.Value = { "Remove" }
        [void](Add-HubCtrl $p $row); $y += 52
    }
    $y += 6
    $b = New-FlatButton -Text "Open the task picker" -X 24 -Y $y -W 352 -H 40
    $b.Add_Click({ $Script:Hub.After = { Show-TaskPicker }; $Script:Hub.Form.Close() })
    [void](Add-HubCtrl $p $b)
    return "Favourites"
}

function Build-Page-advanced($p) {
    $y = 4
    [void](Add-HubCtrl $p (New-Caps "Daily target" 24 $y)); $y += 22
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "6 h"; V = 6 }, @{ L = "7 h"; V = 7 }, @{ L = "8 h"; V = 8 }, @{ L = "9 h"; V = 9 }) 24 $y 352 { [double]$Script:Cfg.DailyTargetHours } { param($v) Set-Cfg "DailyTargetHours" ([double][Math]::Min(24, $v)) } "h")
    $y = Below $ch
    [void](Add-HubCtrl $p (New-Caps "Check Everhour every" 24 $y)); $y += 22
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "5 s"; V = 5 }, @{ L = "10 s"; V = 10 }, @{ L = "20 s"; V = 20 }, @{ L = "30 s"; V = 30 }) 24 $y 352 { [int]$Script:Cfg.RefreshSeconds } { param($v) Set-Cfg "RefreshSeconds" ([int]$v) })
    $y = Below $ch
    [void](Add-HubCtrl $p (New-Caps "Close the expanded view after" 24 $y)); $y += 22
    $ch = Add-HubCtrl $p (New-Chips @(@{ L = "Never"; V = 0 }, @{ L = "10 s"; V = 10 }, @{ L = "15 s"; V = 15 }, @{ L = "30 s"; V = 30 }) 24 $y 352 { [int]$Script:Cfg.AutoCollapseSeconds } { param($v) Set-Cfg "AutoCollapseSeconds" ([int]$v) })
    $y = Below $ch
    [void](Add-HubCtrl $p (New-Caps "Keyboard shortcut" 24 $y)); $y += 22
    [void](Add-HubCtrl $p (New-HubToggle "Start / stop from anywhere" "HotkeyEnabled" 24 $y 352 "Press it in any app - even when the widget is hidden")); $y += 54
    $hot = New-TextBox 24 $y 352 ([string]$Script:Cfg.Hotkey) "Click here, then press your keys"
    $hot.ReadOnly = $true; $hot.BackColor = $UI.Card; $hot.Cursor = "Hand"
    $hot.Add_KeyDown({
        param($s, $e)
        $e.SuppressKeyPress = $true; $e.Handled = $true
        $k = $e.KeyCode.ToString()
        if ($k -in @("ControlKey", "ShiftKey", "Menu", "LWin", "RWin", "Back", "Delete", "Escape")) { return }
        $parts = @()
        if ($e.Control) { $parts += "Ctrl" }
        if ($e.Alt) { $parts += "Alt" }
        if ($e.Shift) { $parts += "Shift" }
        if ($parts.Count -eq 0) { return }
        $s.Text = (($parts + $k) -join "+")
        $Script:Cfg.Hotkey = $s.Text; Save-Config; Register-Hotkey
        $Script:Hub.HotNote.Text = if ($Script:HotkeyStatus) { $Script:HotkeyStatus } else { "Saved - try it now." }
    })
    [void](Add-HubCtrl $p $hot); $y += 34
    $msg = if ($Script:HotkeyStatus) { $Script:HotkeyStatus } else { "Click the box and press the keys you want, e.g. Ctrl+Alt+E." }
    $Script:Hub.HotNote = New-Label $msg 24 $y 352 36 $FontSmall $UI.Muted
    [void](Add-HubCtrl $p $Script:Hub.HotNote); $y += 44

    return "Advanced"
}

# ---------------------------------------------------------------------------
#  Hub window and navigation
# ---------------------------------------------------------------------------
function Get-HubTime {
    if ($RenderPreview) { return 3.6 }
    return $Script:Hub.Clock.Elapsed.TotalSeconds
}

function Show-Hub([string]$Mode = "settings", [string]$Page = "") {
    if ($Script:HubOpen) { return $false }
    $Script:HubOpen = $true
    $setup = ($Mode -eq "setup")
    $H = @{ Mode = $Mode; Stack = (New-Object System.Collections.ArrayList); Clock = [Diagnostics.Stopwatch]::StartNew()
            Wheels = @(); Stages = @(); HadKey = -not [string]::IsNullOrWhiteSpace((Get-ApiKey)); KeyOk = $false; Busy = $false
            Done = $false; RunSetup = $false; Current = $null; Old = $null; Slide = $null; PageName = "" }
    if ($RenderPreview) { $H.HadKey = -not $setup }
    $Script:Hub = $H

    $W = $Script:HubW; $Hh = 660
    $footH = if ($setup) { 72 } else { 0 }
    $f = New-Object System.Windows.Forms.Form
    $f.Text = "Everhour Widget"
    $f.FormBorderStyle = "None"; $f.StartPosition = "Manual"
    $f.BackColor = $UI.Bg; $f.ShowInTaskbar = $setup; $f.TopMost = $true; $f.KeyPreview = $true
    $an = if ($Script:Anchor) { $Script:Anchor } else { [System.Windows.Forms.Cursor]::Position }
    $wa = [System.Windows.Forms.Screen]::FromPoint($an).WorkingArea
    $fw = Px $W; $fh = [Math]::Min((Px $Hh), $wa.Height - (Px 20))
    $f.Size = New-Object System.Drawing.Size($fw, $fh)
    if ($setup -or -not $Script:Anchor) {
        $fx = $wa.Left + [int](($wa.Width - $fw) / 2); $fy = $wa.Top + [int](($wa.Height - $fh) / 2)
    } else {
        # open beside the widget, on whichever side has room
        $fx = $form.Left - $fw - (Px 4)
        if ($fx -lt $wa.Left) { $fx = $form.Right + (Px 4) }
        $fx = [Math]::Max($wa.Left, [Math]::Min($fx, $wa.Right - $fw))
        $fy = [Math]::Max($wa.Top, [Math]::Min($form.Top, $wa.Bottom - $fh))
    }
    $f.Location = New-Object System.Drawing.Point($fx, $fy)
    $H.Form = $f; $H.HomeX = $fx

    # header: back, title, close
    # header in the widget's style: theme gradient with a strip of edge-light dots
    $bar = New-PaintPanel 0 0 $W 58
    $bar.Add_Paint({
        param($s, $e)
        $g = Start-Paint $e
        $rect = New-Object System.Drawing.Rectangle(0, 0, $s.Width, $s.Height)
        $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $UI.Bg, (Mix $UI.Bg $UI.Accent 0.22), [single]0)
        $g.FillRectangle($lg, $rect); $lg.Dispose()
        $n = [int]($s.Width / (Px 9))
        $lit = [int]($n * 0.35)
        for ($i = 0; $i -lt $n; $i++) {
            $a = if ($i -lt $lit) { 230 - $i * 3 } else { 45 }
            Fill-Circle $g (A $UI.Accent $a) ((Px 6) + $i * (Px 9)) ($s.Height - (Px 4)) ([single](Px 1.5))
        }
    })
    $f.Controls.Add($bar)
    $H.Bar = $bar
    $back = New-Label ([string][char]0x2039) 10 6 34 40 (New-Object System.Drawing.Font("Segoe UI", 20)) $UI.Text
    $back.TextAlign = "MiddleCenter"; $back.Cursor = "Hand"
    $back.Add_Click({ Hub-Back })
    $bar.Controls.Add($back); $H.BackBtn = $back
    $H.TitleLbl = New-Label "" 46 14 260 28 $FontTitle $UI.Text
    $bar.Controls.Add($H.TitleLbl)
    $x = New-Label ([string][char]0x2715) ($W - 46) 11 32 30 (New-Object System.Drawing.Font("Segoe UI", 10.5)) $UI.Muted
    $x.TextAlign = "MiddleCenter"; $x.Cursor = "Hand"
    $x.Add_Click({ $Script:Hub.Form.Close() })
    $bar.Controls.Add($x); $H.CloseBtn = $x
    Enable-Drag $bar; Enable-Drag $H.TitleLbl

    $vp = New-Object System.Windows.Forms.Panel
    $vp.Location = New-Object System.Drawing.Point(0, (Px 58))
    $vp.Size = New-Object System.Drawing.Size($fw, ($fh - (Px 58) - (Px $footH)))
    $vp.BackColor = $UI.Bg
    $f.Controls.Add($vp)
    $H.View = $vp

    if ($setup) {
        $dots = New-PaintPanel 24 0 160 16
        $dots.Top = $fh - (Px 46)
        $dots.Add_Paint({
            param($s, $e)
            $g = Start-Paint $e
            $n = $Script:SetupPages.Count
            $cur = [array]::IndexOf($Script:SetupPages, $Script:Hub.PageName)
            $x = 0.0
            for ($i = 0; $i -lt $n; $i++) {
                $w = if ($i -eq $cur) { Px 18 } else { Px 6 }
                Fill-Round $g $(if ($i -le $cur) { $UI.Accent } else { $UI.Line }) $x (Px 5) $w (Px 6) (Px 3)
                $x += $w + (Px 5)
            }
        })
        $f.Controls.Add($dots); $H.Dots = $dots
        $H.Next = New-FlatButton -Text "Next" -X ($W - 140) -Y 0 -W 116 -H 40 -Primary
        $H.Next.Top = $fh - (Px 58)
        $H.Next.Add_Click({ Hub-Next })
        $f.Controls.Add($H.Next)
    }

    # one clock for slides, wheels, previews and the fade-in
    $tick = New-Object System.Windows.Forms.Timer
    $tick.Interval = 16
    $tick.Add_Tick({ Hub-Tick })
    $H.Tick = $tick
    $H.Frame = 0

    $f.Add_KeyDown({ param($s, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $s.Close() } })
    $f.Add_Shown({
        param($s, $e)
        Set-DwmLook $s; Set-CaptureHidden $s
        $s.Activate()
        $Script:Hub.Tick.Start()
    })
    $f.Add_Paint({ param($s, $e) if (-not $Script:DwmRounded) { $pn = New-Object System.Drawing.Pen($UI.Line); $e.Graphics.DrawRectangle($pn, 0, 0, $s.Width - 1, $s.Height - 1); $pn.Dispose() } })

    $first = if ($setup) { "welcome" } elseif ($Page) { $Page } else { "home" }
    if ($Mode -eq "settings" -and $Page -and $Page -ne "home") { [void]$H.Stack.Add("home") }
    Hub-Go $first 1 -NoAnim
    if (-not $RenderPreview) { $f.Opacity = 0 }
    try { [void]$f.ShowDialog() } finally {
        $tick.Stop(); $tick.Dispose()
        $f.Dispose()
        $Script:HubOpen = $false
    }

    $haveKey = -not [string]::IsNullOrWhiteSpace((Get-ApiKey))
    if ($setup -and $haveKey) { $Script:Cfg.OnboardingDone = $true; Save-Config }
    if ($H.RunSetup) { return (Show-Hub "setup") }
    if ($H.After) { & $H.After }
    if ($setup -and $H.Done -and -not $Script:IsRunning -and $Script:Ready) { Show-TaskPicker }
    return $haveKey
}

function Hub-Go([string]$page, [int]$dir = 1, [switch]$NoAnim, [switch]$Push) {
    $H = $Script:Hub
    if ($H.Slide) { Finish-Slide }
    if ($Push -and $H.PageName) { [void]$H.Stack.Add($H.PageName) }
    $vp = $H.View
    $p = New-Object System.Windows.Forms.Panel
    $p.Size = $vp.ClientSize
    $p.BackColor = $UI.Bg
    $p.AutoScroll = $true
    Set-DoubleBuffered $p
    $title = & "Build-Page-$page" $p
    $H.PageName = $page
    $H.TitleLbl.Text = $(if ($H.Mode -eq "setup" -and $page -ne "home") { "Set up" } else { [string]$title })
    $setupIdx = [array]::IndexOf($Script:SetupPages, $page)
    $H.BackBtn.Visible = $(if ($H.Mode -eq "setup") { $setupIdx -gt 0 } else { $H.Stack.Count -gt 0 })
    if ($H.Next) {
        $H.Next.Visible = ($page -ne "finish")
        $H.Next.Text = switch ($page) { "welcome" { "Get started" } "connect" { if ($H.HadKey -or $H.KeyOk) { "Next" } else { "Connect" } } default { "Next" } }
        $H.Dots.Invalidate()
    }
    if ($NoAnim -or -not $H.Current) {
        if ($H.Current) { $vp.Controls.Remove($H.Current); $H.Current.Dispose() }
        $p.Location = New-Object System.Drawing.Point(0, 0)
        $vp.Controls.Add($p)
        $H.Current = $p
    } else {
        $p.Location = New-Object System.Drawing.Point(($dir * $vp.Width), 0)
        $vp.Controls.Add($p)
        $H.Slide = @{ Old = $H.Current; New = $p; Dir = $dir; T0 = $H.Clock.Elapsed.TotalSeconds }
        $H.Current = $p
    }
    if ($page -eq "connect" -and $H.KeyBox) {
        $H.KeyBox.Focus() | Out-Null
        # first time here: open Everhour's page for them, once the page is in place
        if ($H.Mode -eq "setup" -and -not $H.Opened -and -not $H.HadKey -and -not $H.KeyOk -and -not $H.KeyBox.Text -and -not $RenderPreview) { $H.OpenAt = $H.Clock.Elapsed.TotalSeconds + 1.2 }
    } elseif ($H.Aside) { $H.Aside = $false; $H.MoveTo = $H.HomeX }
}

function Finish-Slide {
    $H = $Script:Hub; $sl = $H.Slide
    if (-not $sl) { return }
    $sl.New.Left = 0
    $H.View.Controls.Remove($sl.Old); $sl.Old.Dispose()
    $H.Slide = $null
    $H.Wheels = @($H.Wheels | Where-Object { -not $_.IsDisposed })
    $H.Stages = @($H.Stages | Where-Object { -not $_.IsDisposed })
}

function Hub-Tick {
    $H = $Script:Hub
    if (-not $H -or $H.Form.IsDisposed) { return }
    $tgt = Get-DialogOpacity
    if ($H.Form.Opacity -lt $tgt - 0.005) { $H.Form.Opacity = [Math]::Min($tgt, $H.Form.Opacity + 0.12) }
    elseif ($H.Form.Opacity -gt $tgt + 0.005) { $H.Form.Opacity = $tgt }
    if ($H.Slide) {
        $p = ($H.Clock.Elapsed.TotalSeconds - $H.Slide.T0) / 0.26
        if ($p -ge 1) { Finish-Slide }
        else {
            $e = 1 - [Math]::Pow(1 - $p, 3)      # ease-out
            $w = $H.View.Width
            $H.Slide.New.Left = [int]($H.Slide.Dir * $w * (1 - $e))
            $H.Slide.Old.Left = [int](-$H.Slide.Dir * $w * $e)
        }
    }
    foreach ($wh in $H.Wheels) {
        if ($wh.IsDisposed -or $wh.Tag.Drag) { continue }
        $d = $wh.Tag.Idx - $wh.Tag.Off
        if ([Math]::Abs($d) -gt 0.002) { $wh.Tag.Off += $d * 0.28; $wh.Invalidate() }
    }
    Tour-Tick
    $H.Frame++
    if ($Script:UpdPhase -and $H.UpdCard -and -not $H.UpdCard.IsDisposed) { $H.UpdCard.Invalidate() }
    if ($H.Frame % 30 -eq 0) { Watch-ForToken }
    if ($Script:DlgDrag) { $H.MoveTo = $null; $H.Aside = $false }      # they put it where they want it
    elseif ($null -ne $H.MoveTo) {
        $d = $H.MoveTo - $H.Form.Left
        if ([Math]::Abs($d) -lt 3) { $H.Form.Left = $H.MoveTo; $H.MoveTo = $null }
        else { $H.Form.Left += [int]($d * 0.2 + [Math]::Sign($d)) }
    }
    if ($H.Frame % 3 -eq 0) { foreach ($st in $H.Stages) { if (-not $st.IsDisposed -and $st.Visible) { $st.Invalidate() } } }
}

function Hub-Back {
    $H = $Script:Hub
    if ($H.Mode -eq "setup") {
        $i = [array]::IndexOf($Script:SetupPages, $H.PageName)
        if ($i -gt 0) { Hub-Go $Script:SetupPages[$i - 1] -1 }
    } elseif ($H.Stack.Count -gt 0) {
        $prev = $H.Stack[$H.Stack.Count - 1]
        $H.Stack.RemoveAt($H.Stack.Count - 1)
        Hub-Go $prev -1
    }
}

function Hub-Next {
    $H = $Script:Hub
    $i = [array]::IndexOf($Script:SetupPages, $H.PageName)
    if ($H.PageName -eq "connect" -and -not ($H.HadKey -or $H.KeyOk)) { Hub-Connect; return }
    if ($H.PageName -eq "connect" -and $H.KeyBox -and $H.KeyBox.Text.Trim()) { Hub-Connect; return }
    if ($i -ge 0 -and $i -lt $Script:SetupPages.Count - 1) { Hub-Go $Script:SetupPages[$i + 1] 1 }
}

function Hub-Connect {
    $H = $Script:Hub
    $k = $H.KeyBox.Text.Trim()
    if (-not $k) {
        if ($H.HadKey -or $H.KeyOk) { if ($H.Mode -eq "setup") { Hub-Go (Get-PageAfter "connect") 1 }; return }
        $H.KeyStatus.ForeColor = $UI.Danger; $H.KeyStatus.Text = "Paste your API token first."
        return
    }
    if ($H.Busy) { return }
    $H.Busy = $true
    $H.KeyStatus.ForeColor = $UI.Muted; $H.KeyStatus.Text = "Checking with Everhour..."
    Invoke-Api -Key $k -Requests @(@{ Name = "me"; Path = "/users/me" }) -OnDone {
        param($m)
        $H = $Script:Hub
        $H.Busy = $false
        if ($H.Form.IsDisposed -or -not $H.KeyBox -or $H.KeyBox.IsDisposed) { return }
        $r = $m["me"]
        $k = $H.KeyBox.Text.Trim()
        $ok = $false
        if ($r -and $r.Ok -and $r.Data) {
            $Script:UserId = $r.Data.id
            $Script:UserName = [string]$r.Data.name
            $ok = $true
        } elseif ($r -and ($r.Code -eq 401 -or $r.Code -eq 403)) {
            $H.KeyStatus.ForeColor = $UI.Danger
            $H.KeyStatus.Text = "Everhour didn't accept that token. Copy it again and make sure you got all of it."
        } else {
            $ok = $true     # offline: keep it; the widget will say if it's wrong
        }
        if ($ok) {
            Set-ApiKey $k; $H.KeyOk = $true
            if ($Script:Ready) { After-KeyChanged }
            $H.KeyBox.Text = ""
            $who = if ($Script:UserName) { " as $($Script:UserName)" } else { "" }
            $H.KeyStatus.ForeColor = $UI.Good; $H.KeyStatus.Text = "Connected$who."
            # the token has done its job on the clipboard
            try { if ([System.Windows.Forms.Clipboard]::GetText().Trim() -eq $k) { [System.Windows.Forms.Clipboard]::Clear() } } catch { }
            if ($H.Mode -eq "setup") { Hub-Go (Get-PageAfter "connect") 1 }
        }
    }
}

function Hub-TestConnection {
    $Script:Hub.AcctLabel.ForeColor = $UI.Muted
    $Script:Hub.AcctLabel.Text = "Checking..."
    Invoke-Api -Requests @(@{ Name = "me"; Path = "/users/me" }) -OnDone {
        param($m)
        $lbl = $Script:Hub.AcctLabel
        if (-not $lbl -or $lbl.IsDisposed) { return }
        $r = $m["me"]
        if ($r -and $r.Ok) {
            $Script:UserName = [string]$r.Data.name
            $lbl.ForeColor = $UI.Good; $lbl.Text = "Working - connected as $($Script:UserName)"
        } elseif ($r -and ($r.Code -eq 401 -or $r.Code -eq 403)) {
            $lbl.ForeColor = $UI.Danger; $lbl.Text = "Everhour rejected the token"
        } else {
            $lbl.ForeColor = $UI.Danger; $lbl.Text = "Can't reach Everhour - check your internet"
        }
    }
}

function Show-Settings { Show-Hub "settings" | Out-Null }

# The same tour as a full-size page in the browser (shipped with the widget).
function Open-Guide {
    $g = Join-Path $ScriptDir "assets\guide.html"
    if (Test-Path $g) { Start-Process $g } else { Ensure-Assets -Force }
}

