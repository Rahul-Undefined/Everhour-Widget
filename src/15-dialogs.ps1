# ===========================================================================
#  UI TOOLKIT (dialogs)
# ===========================================================================
$UI = @{
    Bg      = [System.Drawing.ColorTranslator]::FromHtml("#17171B")
    Card    = [System.Drawing.ColorTranslator]::FromHtml("#222228")
    Sel     = [System.Drawing.ColorTranslator]::FromHtml("#2C2C35")
    Line    = [System.Drawing.ColorTranslator]::FromHtml("#33333B")
    Text    = [System.Drawing.ColorTranslator]::FromHtml("#E8E8ED")
    Muted   = [System.Drawing.ColorTranslator]::FromHtml("#8B8B96")
    Accent  = [System.Drawing.ColorTranslator]::FromHtml("#3B82F6")
    AccentH = [System.Drawing.ColorTranslator]::FromHtml("#5B96F8")
    Good    = [System.Drawing.ColorTranslator]::FromHtml("#4ADE80")
    Danger  = [System.Drawing.ColorTranslator]::FromHtml("#F87171")
    OnAccent = [System.Drawing.Color]::White
    IsLight = $false
}

# Settings, the task picker and every dialog take their colours from the
# widget's theme, so the whole app looks like one piece.
function Update-UiPalette {
    $c = $Script:Cfg
    $back = ToColor $c.BackColor; $acc = ToColor $c.AccentColor
    $text = ToColor $c.TimeColor; $task = ToColor $c.TaskColor; $idle = ToColor $c.IdleColor
    $light = IsLight $back
    $toward = if ($light) { [System.Drawing.Color]::Black } else { [System.Drawing.Color]::White }
    $UI.IsLight = $light
    $UI.Bg      = $back
    $UI.Card    = Mix $back $toward $(if ($light) { 0.05 } else { 0.06 })
    $UI.Sel     = Mix (Mix $back $toward 0.10) $acc 0.14
    $UI.Line    = Mix $back $toward $(if ($light) { 0.13 } else { 0.15 })
    $UI.Text    = $text
    $UI.Muted   = Mix $idle $task 0.6
    $UI.Accent  = $acc
    $UI.AccentH = Mix $acc $toward 0.15
    $UI.Danger  = ToColor $c.ErrorColor
    $UI.Good    = if ($light) { ToColor "#16A34A" } else { ToColor "#4ADE80" }
    $UI.OnAccent = if (IsLight $acc) { ToColor "#111114" } else { [System.Drawing.Color]::White }
    if ($Script:HasWinApi) {
        try {
            [EhMenuColors]::Bg = $UI.Card; [EhMenuColors]::Hover = $UI.Sel; [EhMenuColors]::Line = $UI.Line
            [EhMenuColors]::Text = $UI.Text; [EhMenuColors]::Muted = $UI.Muted
        } catch { }
    }
    if ($menu) { $menu.BackColor = $UI.Card; $menu.ForeColor = $UI.Text }
}

# Dialog fonts: Inter when bundled (private font, registered for GDI too),
# otherwise Segoe UI.
function New-UiFont([double]$pt, [switch]$Bold) {
    $style = if ($Bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    if ($Script:HasWinApi -and $Script:FontNames.ContainsKey("Inter")) {
        try { return New-Object System.Drawing.Font((Get-FontFamilyObj "Inter"), [single]$pt, $style, [System.Drawing.GraphicsUnit]::Point) } catch { }
    }
    $fam = if ($Bold) { "Segoe UI Semibold" } else { "Segoe UI" }
    return New-Object System.Drawing.Font($fam, [single]$pt)
}
$FontUI     = New-UiFont 9.25
$FontUIBold = New-UiFont 9.25 -Bold
$FontTitle  = New-UiFont 12.5 -Bold
$FontHero   = New-UiFont 15 -Bold
$FontSmall  = New-UiFont 8.25
$FontCaps   = New-UiFont 7.5 -Bold

$Script:DwmRounded = $false
function Set-DwmLook($f) {
    if (-not $Script:HasWinApi) { return }
    try {
        $pref = 2   # DWMWCP_ROUND
        if ([EhWin]::DwmSetWindowAttribute($f.Handle, 33, [ref]$pref, 4) -eq 0) {
            $Script:DwmRounded = $true
            $col = ([int]$UI.Line.B -shl 16) -bor ([int]$UI.Line.G -shl 8) -bor [int]$UI.Line.R
            [EhWin]::DwmSetWindowAttribute($f.Handle, 34, [ref]$col, 4) | Out-Null
        }
    } catch { }
}

# Screen sharing (Teams, Zoom, Meet...) and screenshots skip windows marked
# WDA_EXCLUDEFROMCAPTURE; you still see them on your own screen.
function Set-CaptureHidden($f, [switch]$Always) {
    if (-not $Script:HasWinApi -or -not $f.IsHandleCreated) { return }
    try {
        $aff = if ($Script:Cfg.HideFromCapture -or $Always) { 0x11 } else { 0 }
        if (-not [EhWin]::SetWindowDisplayAffinity($f.Handle, $aff) -and $aff -ne 0) {
            Write-Log "Hide-from-screen-share not supported on this Windows version"
        }
    } catch { }
}

# Settings and dialogs see-through like the widget, but never so faint the
# text gets hard to read.
function Get-DialogOpacity { return [Math]::Max(0.9, [Math]::Min(1.0, [double]$Script:Cfg.Opacity / 100.0)) }

function Set-DoubleBuffered($ctrl) {
    try {
        $ctrl.GetType().GetProperty("DoubleBuffered", [Reflection.BindingFlags]"NonPublic,Instance").SetValue($ctrl, $true, $null)
    } catch { }
}

function Set-Cue($tb, [string]$text) {
    if (-not $Script:HasWinApi) { return }
    $tb.Tag = $text
    $tb.Add_HandleCreated({ param($s, $e) try { [EhWin]::SendMessage($s.Handle, 0x1501, [IntPtr]1, [string]$s.Tag) | Out-Null } catch { } })
}

function Enable-Drag($ctrl) {
    $ctrl.Add_MouseDown({
        param($s, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
            $fm = $s.FindForm()
            $Script:DlgDrag = @{ Form = $fm; Start = [System.Windows.Forms.Cursor]::Position; Orig = $fm.Location }
        }
    })
    $ctrl.Add_MouseMove({
        if ($Script:DlgDrag) {
            $n = [System.Windows.Forms.Cursor]::Position; $d = $Script:DlgDrag
            $d.Form.Location = New-Object System.Drawing.Point(($d.Orig.X + $n.X - $d.Start.X), ($d.Orig.Y + $n.Y - $d.Start.Y))
        }
    })
    $ctrl.Add_MouseUp({ $Script:DlgDrag = $null })
}

function New-FlatButton {
    param([string]$Text, [int]$X, [int]$Y, [int]$W = 92, [int]$H = 32, [switch]$Primary, [switch]$Ghost)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text; $b.Font = $FontUI
    $b.Location = New-Object System.Drawing.Point((Px $X), (Px $Y))
    $b.Size = New-Object System.Drawing.Size((Px $W), (Px $H))
    $b.FlatStyle = "Flat"
    $b.Cursor = "Hand"
    $b.UseVisualStyleBackColor = $false
    if ($Primary) {
        $b.BackColor = $UI.Accent; $b.ForeColor = $UI.OnAccent
        $b.FlatAppearance.BorderSize = 0
        $b.FlatAppearance.MouseOverBackColor = $UI.AccentH
        $b.Font = $FontUIBold
    } elseif ($Ghost) {
        $b.BackColor = $UI.Bg; $b.ForeColor = $UI.Muted
        $b.FlatAppearance.BorderSize = 1
        $b.FlatAppearance.BorderColor = $UI.Line
        $b.FlatAppearance.MouseOverBackColor = $UI.Card
    } else {
        $b.BackColor = $UI.Card; $b.ForeColor = $UI.Text
        $b.FlatAppearance.BorderSize = 1
        $b.FlatAppearance.BorderColor = $UI.Line
        $b.FlatAppearance.MouseOverBackColor = $UI.Sel
    }
    return $b
}

function New-Label([string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H, $Font = $FontUI, $Color = $null) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text; $l.Font = $Font
    $l.ForeColor = if ($Color) { $Color } else { $UI.Text }
    $l.BackColor = [System.Drawing.Color]::Transparent
    $l.Location = New-Object System.Drawing.Point((Px $X), (Px $Y))
    $l.Size = New-Object System.Drawing.Size((Px $W), (Px $H))
    return $l
}

function New-TextBox([int]$X, [int]$Y, [int]$W, [string]$Text = "", [string]$Cue = "") {
    $t = New-Object System.Windows.Forms.TextBox
    $t.Font = $FontUI; $t.BorderStyle = "FixedSingle"
    $t.BackColor = $UI.Card; $t.ForeColor = $UI.Text
    $t.Location = New-Object System.Drawing.Point((Px $X), (Px $Y))
    $t.Width = Px $W
    $t.Text = $Text
    if ($Cue) { Set-Cue $t $Cue }
    return $t
}

function New-NumBox([double]$min, [double]$max, [double]$val, [int]$x, [int]$y, [int]$decimals = 0, [double]$step = 1) {
    $n = New-Object System.Windows.Forms.NumericUpDown
    $n.DecimalPlaces = $decimals; $n.Increment = $step
    $n.Minimum = $min; $n.Maximum = $max; $n.Value = [Math]::Max($min, [Math]::Min($max, $val))
    $n.Font = $FontUI
    $n.BorderStyle = "FixedSingle"
    $n.BackColor = $UI.Card; $n.ForeColor = $UI.Text
    $n.Location = New-Object System.Drawing.Point((Px $x), (Px $y))
    $n.Width = Px 100
    return $n
}

# Dark, owner-drawn drop-down. -FontPreview draws each font name in its own font.
function New-DarkCombo([string[]]$items, [string]$selected, [int]$x, [int]$y, [int]$w, [switch]$FontPreview) {
    $cb = New-Object System.Windows.Forms.ComboBox
    $cb.DropDownStyle = "DropDownList"
    $cb.FlatStyle = "Flat"
    $cb.Font = $FontUI
    $cb.DrawMode = "OwnerDrawFixed"
    $cb.ItemHeight = if ($FontPreview) { Px 26 } else { Px 22 }
    $cb.BackColor = $UI.Card; $cb.ForeColor = $UI.Text
    $cb.Location = New-Object System.Drawing.Point((Px $x), (Px $y))
    $cb.Width = Px $w
    $cb.Tag = [bool]$FontPreview
    foreach ($i in $items) { [void]$cb.Items.Add($i) }
    $cb.SelectedItem = $selected
    if ($cb.SelectedIndex -lt 0 -and $cb.Items.Count -gt 0) { $cb.SelectedIndex = 0 }
    $cb.Add_DrawItem({
        param($s, $e)
        if ($e.Index -lt 0) { return }
        $sel = ($e.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0
        $bg = if ($sel) { $UI.Sel } else { $UI.Card }
        $br = New-Object System.Drawing.SolidBrush($bg); $e.Graphics.FillRectangle($br, $e.Bounds); $br.Dispose()
        $name = [string]$s.Items[$e.Index]
        $r = New-Object System.Drawing.Rectangle(($e.Bounds.X + (Px 6)), $e.Bounds.Y, ($e.Bounds.Width - (Px 8)), $e.Bounds.Height)
        $flags = [System.Windows.Forms.TextFormatFlags]::Left -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix
        $font = $FontUI; $own = $false
        if ($s.Tag -and $Script:FontCatalog.Contains($name)) {
            try { $font = New-Object System.Drawing.Font((Get-FontFamilyObj $name), [single]10.5); $own = $true } catch { }
        }
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $name, $font, $r, $UI.Text, $flags)
        if ($s.Tag -and $Script:FontCatalog.Contains($name)) {
            $hint = [string]$Script:FontCatalog[$name].Hint
            [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $hint, $FontSmall, $r, $UI.Muted,
                ([System.Windows.Forms.TextFormatFlags]::Right -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter))
        }
        if ($own) { $font.Dispose() }
    })
    return $cb
}

# Borderless dark dialog with a draggable title bar and a close button.
function New-Dialog([string]$Title, [int]$W, [int]$H) {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $Title
    $f.FormBorderStyle = "None"
    $f.StartPosition = "Manual"
    $f.BackColor = $UI.Bg
    $f.ShowInTaskbar = $false
    $f.TopMost = $true
    $f.KeyPreview = $true
    $wa = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position).WorkingArea
    $w = Px $W
    $h = [Math]::Min((Px $H), $wa.Height - (Px 40))
    $f.Size = New-Object System.Drawing.Size($w, $h)
    $f.Location = New-Object System.Drawing.Point(($wa.Left + [int](($wa.Width - $w) / 2)), ($wa.Top + [int](($wa.Height - $h) / 2)))

    $bar = New-Object System.Windows.Forms.Panel
    $bar.Location = New-Object System.Drawing.Point(0, 0)
    $bar.Size = New-Object System.Drawing.Size($w, (Px 54))
    $bar.BackColor = $UI.Bg
    $f.Controls.Add($bar)

    $lbl = New-Label $Title 22 15 360 28 $FontTitle
    $bar.Controls.Add($lbl)

    $x = New-Object System.Windows.Forms.Label
    $x.Text = [char]0x2715
    $x.Font = New-Object System.Drawing.Font("Segoe UI", 10.5)
    $x.ForeColor = $UI.Muted
    $x.BackColor = [System.Drawing.Color]::Transparent
    $x.TextAlign = "MiddleCenter"
    $x.Location = New-Object System.Drawing.Point(($w - (Px 48)), (Px 13))
    $x.Size = New-Object System.Drawing.Size((Px 32), (Px 30))
    $x.Cursor = "Hand"
    $x.Add_MouseEnter({ param($s, $e) $s.ForeColor = $UI.Text; $s.BackColor = $UI.Card })
    $x.Add_MouseLeave({ param($s, $e) $s.ForeColor = $UI.Muted; $s.BackColor = [System.Drawing.Color]::Transparent })
    $x.Add_Click({ param($s, $e) $s.FindForm().Close() })
    $bar.Controls.Add($x)

    Enable-Drag $bar
    Enable-Drag $lbl

    $f.Add_KeyDown({ param($s, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $s.Close() } })
    $f.Add_Shown({ param($s, $e) Set-DwmLook $s; Set-CaptureHidden $s; $s.Opacity = Get-DialogOpacity; $s.Activate(); $s.BringToFront() })
    $f.Add_Paint({
        param($s, $e)
        if (-not $Script:DwmRounded) {
            $p = New-Object System.Drawing.Pen($UI.Line)
            $e.Graphics.DrawRectangle($p, 0, 0, $s.Width - 1, $s.Height - 1)
            $p.Dispose()
        }
    })
    return @{ Form = $f; Bar = $bar; Title = $lbl; Close = $x }
}

function Show-Message([string]$Title, [string]$Text, [string]$OkText = "OK", [string]$CancelText = "") {
    $sz = [System.Windows.Forms.TextRenderer]::MeasureText($Text, $FontUI,
        (New-Object System.Drawing.Size((Px 356), 0)), [System.Windows.Forms.TextFormatFlags]::WordBreak)
    $textH = [int][Math]::Ceiling($sz.Height / $Script:Scale) + 6
    $d = New-Dialog $Title 400 (58 + $textH + 74)
    $f = $d.Form
    $f.Controls.Add((New-Label $Text 22 56 356 $textH $FontUI $UI.Text))
    $Script:MsgResult = $false
    $by = 58 + $textH + 16
    $ok = New-FlatButton -Text $OkText -X 286 -Y $by -W 92 -H 34 -Primary
    $ok.Add_Click({ $Script:MsgResult = $true; $this.FindForm().Close() })
    $f.Controls.Add($ok)
    $f.AcceptButton = $ok
    if ($CancelText) {
        $cn = New-FlatButton -Text $CancelText -X 186 -Y $by -W 92 -H 34
        $cn.Add_Click({ $this.FindForm().Close() })
        $f.Controls.Add($cn)
    }
    [void]$f.ShowDialog()
    $f.Dispose()
    return $Script:MsgResult
}

function Change-ApiKey {
    return (Show-Hub "settings" "connect")
}

function After-KeyChanged {
    $Script:LastError = ""
    $Script:RecordsLoaded = $false; $Script:WeekLoaded = $false
    $Script:RecordsAt = [DateTime]::MinValue
    Request-Poll -Force
    Render
}

