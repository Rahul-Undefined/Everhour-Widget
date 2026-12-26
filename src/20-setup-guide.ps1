# ===========================================================================
#  SETUP GUIDE  (first run, and again from Settings / the menu)
#  Animated walkthrough of where the API token lives in Everhour, then a
#  few questions to make the widget yours.
# ===========================================================================
function Ease([double]$x) { if ($x -le 0) { return 0.0 }; if ($x -ge 1) { return 1.0 }; return $x * $x * (3 - 2 * $x) }
function Seg([double]$t, [double]$a, [double]$b) { return Ease (($t - $a) / ($b - $a)) }
function Lerp([double]$a, [double]$b, [double]$p) { return $a + ($b - $a) * $p }

$Script:SceneF = @{}
function Get-SceneFont([double]$px, [switch]$Bold) {
    $key = "$px|$Bold"
    if (-not $Script:SceneF.ContainsKey($key)) {
        $st = if ($Bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
        $fam = Get-FontFamilyObj "Inter"
        if (-not $fam.IsStyleAvailable($st)) { $st = [System.Drawing.FontStyle]::Regular }
        $Script:SceneF[$key] = New-Object System.Drawing.Font($fam, [single]$px, $st, [System.Drawing.GraphicsUnit]::Pixel)
    }
    return $Script:SceneF[$key]
}

function Draw-Cursor($g, [single]$x, [single]$y) {
    $pts = [System.Drawing.PointF[]]@(
        (New-Object System.Drawing.PointF($x, $y)), (New-Object System.Drawing.PointF($x, ($y + 17))),
        (New-Object System.Drawing.PointF(($x + 4), ($y + 13))), (New-Object System.Drawing.PointF(($x + 7.5), ($y + 20))),
        (New-Object System.Drawing.PointF(($x + 10), ($y + 19))), (New-Object System.Drawing.PointF(($x + 6.5), ($y + 12))),
        (New-Object System.Drawing.PointF(($x + 12), ($y + 12))))
    $b = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White); $g.FillPolygon($b, $pts); $b.Dispose()
    $p = New-Object System.Drawing.Pen([System.Drawing.Color]::Black, 1.2); $g.DrawPolygon($p, $pts); $p.Dispose()
}
function Draw-Ripple($g, [single]$x, [single]$y, [double]$p) {
    if ($p -le 0 -or $p -ge 1) { return }
    $r = 5 + 20 * $p
    $pen = New-Object System.Drawing.Pen((A ([System.Drawing.Color]::White) ([int](200 * (1 - $p)))), 2)
    $g.DrawEllipse($pen, ($x - $r), ($y - $r), (2 * $r), (2 * $r)); $pen.Dispose()
}
function Draw-Pill($g, [string]$text, $bg, $fg, [single]$x, [single]$y, [double]$alpha = 1) {
    $f = Get-SceneFont 11 -Bold
    $w = (Measure-W $text $f) + 16
    Fill-Round $g (A $bg ([int](255 * $alpha))) $x $y $w 24 12
    Draw-Text $g $text $f (A $fg ([int](255 * $alpha))) $x $y $w 24 "Center"
}
function Draw-Check($g, $color, [single]$x, [single]$y, [single]$s) {
    $p = New-Object System.Drawing.Pen($color, [single]2.2); $p.StartCap = "Round"; $p.EndCap = "Round"
    $g.DrawLines($p, [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF($x, ($y + $s * 0.5))),
        (New-Object System.Drawing.PointF(($x + $s * 0.38), ($y + $s * 0.85))), (New-Object System.Drawing.PointF(($x + $s), $y))))
    $p.Dispose()
}

# Scene 1: click your name at the bottom-left, then "My Profile".
function Draw-SceneProfile($g, [double]$t) {
    $W = 512; $H = 236
    $t = $t % 6.4
    Fill-Round $g (ToColor "#1A1A1C") 0 0 $W $H 12
    Fill-Round $g (ToColor "#222224") 0 0 200 $H 12
    $bar = ToColor "#303034"
    for ($i = 0; $i -lt 4; $i++) {
        Fill-Circle $g $bar 22 (22 + $i * 28) 6
        Fill-Round $g $bar 36 (18 + $i * 28) (70 + ($i * 23) % 50) 8 4
    }
    for ($i = 0; $i -lt 5; $i++) { Fill-Round $g (ToColor "#262629") 220 (22 + $i * 38) (260 - ($i * 37) % 90) 22 6 }
    $sep = New-Object System.Drawing.Pen((ToColor "#333337"), 1); $g.DrawLine($sep, 0, ($H - 44), 200, ($H - 44)); $sep.Dispose()
    Fill-Circle $g (ToColor "#5A6B7D") 28 ($H - 22) 12
    Draw-Text $g "Your name" (Get-SceneFont 12.5) (ToColor "#E6E6E6") 48 ($H - 32) 140 20 "Left"

    $mp = Seg $t 1.45 1.9
    if ($mp -gt 0) {
        $my = 8 + (1 - $mp) * 18
        $aa = [int](255 * $mp)
        Fill-Round $g (A (ToColor "#2A2A2D") $aa) 8 $my 186 172 8
        Fill-Round $g (A (ToColor "#E5A82E") $aa) 22 ($my + 10) 158 28 4
        Draw-Text $g "Clock-Out" (Get-SceneFont 12 -Bold) (A (ToColor "#FFFFFF") $aa) 22 ($my + 10) 158 28 "Center"
        Draw-Text $g "You've clocked in at 10:32 am" (Get-SceneFont 10) (A (ToColor "#BDBDBD") $aa) 8 ($my + 42) 186 16 "Center"
        $items = @("My Profile", "Integrations", "Request a Demo", "Help Docs", "Sign Out")
        $hov = Seg $t 2.6 2.8
        for ($i = 0; $i -lt $items.Count; $i++) {
            $iy = $my + 64 + $i * 21
            if ($i -eq 0 -and $hov -gt 0) { Fill-Round $g (A (ToColor "#3A3A3F") ([int]($aa * $hov))) 12 $iy 178 21 4 }
            $c = if ($i -eq 4) { ToColor "#E5534B" } else { ToColor "#ECECEC" }
            Draw-Text $g $items[$i] (Get-SceneFont 12) (A $c $aa) 20 $iy 170 21 "Left"
        }
    }
    # cursor path: in from the right -> your name -> My Profile
    $p1 = Seg $t 0.2 1.2; $p2 = Seg $t 1.95 2.7
    $cx = Lerp (Lerp 440 70 $p1) 72 $p2
    $cy = Lerp (Lerp 70 ($H - 24) $p1) 82 $p2
    Draw-Ripple $g 70 ($H - 24) (($t - 1.25) / 0.45)
    Draw-Ripple $g 72 82 (($t - 2.95) / 0.45)
    if ($t -gt 3.1 -and $t -lt 5.8) { Draw-Pill $g "Open My Profile" $UI.Accent ([System.Drawing.Color]::White) 210 70 (Seg $t 3.1 3.4) }
    Draw-Cursor $g $cx $cy
    if ($t -gt 5.9) { $fb = New-Object System.Drawing.SolidBrush((A (ToColor "#17171B") ([int](255 * (Seg $t 5.9 6.4))))); $g.FillRectangle($fb, 0, 0, $W, $H); $fb.Dispose() }
}

# Scene 2: scroll down to Application Access and copy the API Token.
function Draw-SceneToken($g, [double]$t) {
    $W = 512; $H = 236
    $t = $t % 7.2
    Fill-Round $g (ToColor "#1A1A1C") 0 0 $W $H 12
    $view = $g.Save()      # the stage draws this shrunk: keep its scale for what follows
    $g.SetClip((New-Object System.Drawing.RectangleF(0, 0, $W, $H)))
    $scroll = (Seg $t 0.7 2.4) * 250
    $g.TranslateTransform(0, [single](-$scroll))
    Draw-Text $g "My Profile" (Get-SceneFont 17 -Bold) (ToColor "#F0F0F0") 24 14 300 28 "Left"
    $fields = @("Full name", "Email", "Time zone", "Week starts on")
    for ($i = 0; $i -lt $fields.Count; $i++) {
        $fy = 56 + $i * 58
        Draw-Text $g $fields[$i] (Get-SceneFont 10.5) (ToColor "#9A9A9A") 24 $fy 200 16 "Left"
        Fill-Round $g (ToColor "#262629") 24 ($fy + 18) 300 28 4
        Fill-Round $g (ToColor "#3A3A3E") 34 ($fy + 29) (80 + ($i * 41) % 90) 7 3
    }
    Draw-Text $g "Application Access" (Get-SceneFont 17 -Bold) (ToColor "#F0F0F0") 24 300 300 28 "Left"
    $sp = New-Object System.Drawing.Pen((ToColor "#333337"), 1); $g.DrawLine($sp, 24, 332, 488, 332); $sp.Dispose()
    Draw-Text $g "API Token" (Get-SceneFont 11) (ToColor "#BDBDBD") 24 344 120 18 "Left"
    Fill-Round $g (ToColor "#3A3A3E") 24 366 300 36 4
    Fill-Round $g (ToColor "#7CCBFF") 34 377 230 14 2
    Fill-Round $g (ToColor "#2E2E31") 324 366 36 36 4
    $ip = New-Object System.Drawing.Pen((ToColor "#D0D0D0"), 1.4)
    $g.DrawRectangle($ip, 335, 375, 11, 13); $g.DrawRectangle($ip, 339, 379, 11, 13); $ip.Dispose()
    Draw-Text $g "Reset Token" (Get-SceneFont 12) (ToColor "#CFCFCF") 372 366 120 36 "Left"
    for ($i = 0; $i -lt 3; $i++) { Fill-Round $g (ToColor "#262629") 24 (430 + $i * 34) 380 22 6 }
    $g.Restore($view)
    # scrollbar
    Fill-Round $g (ToColor "#2A2A2D") ($W - 10) 8 4 ($H - 16) 2
    Fill-Round $g (ToColor "#5A5A60") ($W - 10) (8 + ($scroll / 250) * ($H - 16 - 70)) 4 70 2

    $btnY = 384 - $scroll
    $p = Seg $t 2.6 3.5
    $cx = Lerp 300 342 $p; $cy = Lerp 120 $btnY $p
    if ($t -gt 0.6 -and $t -lt 2.5) {
        # mouse-wheel hint while scrolling
        $wf = Get-SceneFont 14 -Bold
        Draw-Text $g ([string][char]0x2193) $wf (A ([System.Drawing.Color]::White) ([int](120 + 120 * [Math]::Sin($t * 9)))) 316 112 20 24 "Center"
    }
    Draw-Ripple $g 342 $btnY (($t - 3.6) / 0.45)
    if ($t -gt 3.7 -and $t -lt 6.6) {
        $ap = Seg $t 3.7 3.95
        Draw-Pill $g "Copied!" $UI.Good ([System.Drawing.Color]::Black) 318 ($btnY - 52) $ap
    }
    if ($t -gt 1.6 -and $t -lt 6.6) { Draw-Pill $g "Copy the API Token" $UI.Accent ([System.Drawing.Color]::White) 24 ($btnY + 26) (Seg $t 1.6 1.9) }
    Draw-Cursor $g $cx $cy
    if ($t -gt 6.7) { $fb = New-Object System.Drawing.SolidBrush((A (ToColor "#17171B") ([int](255 * (Seg $t 6.7 7.2))))); $g.FillRectangle($fb, 0, 0, $W, $H); $fb.Dispose() }
}

# Scene 3: the copied token lands in the box by itself and is checked.
function Draw-ScenePaste($g, [double]$t) {
    $W = 512; $H = 236
    $t = $t % 5.6
    Fill-Round $g (ToColor "#1A1A1C") 0 0 $W $H 12
    Draw-Text $g "API token" (Get-SceneFont 11) (ToColor "#9A9A9A") 24 40 200 18 "Left"
    $land = Seg $t 0.9 1.3
    Fill-Round $g (ToColor "#222228") 24 62 464 40 6
    $bp = New-Object System.Drawing.Pen((Mix (ToColor "#33333B") $UI.Accent $land), 1.5)
    $pp = New-RoundPath 24 62 464 40 6; $g.DrawPath($bp, $pp); $pp.Dispose(); $bp.Dispose()
    if ($t -lt 1.25) {
        # the copied token flies in from Everhour's page
        $p = Seg $t 0.2 1.2
        Draw-Pill $g ([string]([char]0x2022) * 12) $UI.Good ([System.Drawing.Color]::Black) ([single](Lerp 380 40 $p)) ([single](Lerp 4 70 $p)) ([Math]::Min(1, $t * 6))
    } else {
        $dots = [int][Math]::Min(26, 10 + ($t - 1.25) * 70)
        Draw-Text $g ([string]([char]0x2022) * $dots) (Get-SceneFont 14) (ToColor "#E8E8ED") 36 62 440 40 "Left"
    }
    if ($t -gt 1.5 -and $t -lt 2.6) { Draw-Text $g "Checking with Everhour..." (Get-SceneFont 12.5) (ToColor "#9A9A9A") 26 118 300 30 "Left" }
    if ($t -ge 2.6) {
        $ap = [int](255 * (Seg $t 2.6 2.9))
        Draw-Check $g (A $UI.Good $ap) 26 126 14
        Draw-Text $g "Connected - you're good to go" (Get-SceneFont 12.5 -Bold) (A $UI.Good $ap) 48 116 300 34 "Left"
    }
    if ($t -gt 5.1) { $fb = New-Object System.Drawing.SolidBrush((A (ToColor "#17171B") ([int](255 * (Seg $t 5.1 5.6))))); $g.FillRectangle($fb, 0, 0, $W, $H); $fb.Dispose() }
}

# A widget frame drawn with sample data, for the guide.
$Script:DemoVars = @("IsRunning", "TaskId", "TaskName", "BaseDuration", "TimerToday", "LastPollAt", "RecordsLoaded", "WeekLoaded",
                     "TodayByTask", "TodayRecordsTotal", "WeekRecordsTotal", "FirstPollDone", "LastError", "IsExpanded", "Hover",
                     "Toast", "Hits", "StoppedSince", "FocusPhase", "TimerDate")
$Script:DemoPal = $null
function Build-DemoFrame([string]$mode, [double]$t) {
    $saved = @{}
    foreach ($n in $Script:DemoVars) { $saved[$n] = (Get-Variable -Scope Script -Name $n).Value }
    try {
        $Script:FirstPollDone = $true; $Script:LastError = ""; $Script:IsExpanded = $false; $Script:Hover = ""; $Script:Toast = ""; $Script:FocusPhase = ""
        $Script:RecordsLoaded = $true; $Script:LastPollAt = Get-Date; $Script:TimerDate = ""
        $Script:TodayByTask = @{ "d1" = @{ Name = "Website redesign"; Sec = 7800 }; "d2" = @{ Name = "Break Time"; Sec = 1200 } }
        $Script:TodayRecordsTotal = 9000
        switch ($mode) {
            "work"      { $Script:IsRunning = $true; $Script:TaskId = "d1"; $Script:TaskName = "Website redesign"; $Script:BaseDuration = 2722 + [int]$t; $Script:TimerToday = 7800 + [int]$t }
            "break"     { $Script:IsRunning = $true; $Script:TaskId = "d2"; $Script:TaskName = "Break Time"; $Script:BaseDuration = 600 + [int]$t; $Script:TimerToday = 1200 + [int]$t }
            "overbreak" { $Script:IsRunning = $true; $Script:TaskId = "d2"; $Script:TaskName = "Break Time"; $Script:BaseDuration = 1500 + [int]$t; $Script:TimerToday = 4100 + [int]$t
                          $Script:TodayByTask["d2"].Sec = 4100 }
            default     { $Script:IsRunning = $false; $Script:TaskId = ""; $Script:TaskName = ""; $Script:StoppedSince = (Get-Date).AddSeconds(-1380 - $t) }
        }
        $target = Get-ModePalette $mode
        if (-not $Script:DemoPal) { $Script:DemoPal = @{}; foreach ($k in $target.Keys) { $Script:DemoPal[$k] = $target[$k] } }
        else { Step-Pal $Script:DemoPal $target 0.12 | Out-Null }
        return Build-Frame $Script:DemoPal $mode
    } finally {
        foreach ($n in $Script:DemoVars) { Set-Variable -Scope Script -Name $n -Value $saved[$n] }
    }
}

