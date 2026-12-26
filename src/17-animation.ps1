# ===========================================================================
#  ANIMATION CLOCK
#  Drawing costs battery, so frames come only as fast as they are worth:
#  30 fps while sliding or changing colour, 15 with the pointer on the widget,
#  8 - 10 for the red / break effects, 5 for the calm "work" look (its dots
#  move once a second anyway). One a second when nobody can be watching -
#  other windows cover the widget, or no key or mouse for two minutes - and
#  none at all while the screen is locked. A third fewer on battery.
#  Everything is time-based, so motion stays even whatever the rate. Nothing
#  extra when animations are off (the 1-second clock redraws then).
# ===========================================================================
$Script:LastAnimAt = 0.0
$Script:WatchedAt  = -10.0      # when "can anyone see it?" was last looked up
$Script:Watched    = $true
$Script:OnBattery  = $false
$Script:PowerAt    = -60.0

function Test-Watched([double]$now) {
    if ($now - $Script:WatchedAt -lt 0.5) { return $Script:Watched }
    $Script:WatchedAt = $now
    $Script:Watched = $true
    if ($Script:HasWinApi) {
        try {
            if ([EhWin]::IdleSeconds() -gt 120) { $Script:Watched = $false }
            elseif ($Script:HideP -lt 0.999) { $b = $form.Bounds; $Script:Watched = [EhWin]::OnShow($form.Handle, $b.X, $b.Y, $b.Width, $b.Height) }
        } catch { }
    }
    return $Script:Watched
}

function Get-FrameInterval([double]$now) {
    if (($Script:HideP -gt 0 -and $Script:HideP -lt 1) -or -not $Script:PalSettled) { return 33 }
    if (-not (Test-Watched $now)) { return 1000 }
    $busy = $Script:Mode -in @("stopped", "overbreak", "break")
    $ms = if ($Script:HideP -ge 1) { if ($busy) { 125 } else { 500 } }
          elseif ($Script:PointerOver) { 66 }
          elseif ($Script:Mode -eq "overbreak") { 100 }
          elseif ($busy) { 125 }
          else { 200 }
    if ($now - $Script:PowerAt -gt 30) {
        $Script:PowerAt = $now
        try { $Script:OnBattery = ([System.Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus -eq "Offline") } catch { }
    }
    if ($Script:OnBattery) { $ms = [int]($ms * 1.5) }
    return $ms
}

$animTimer = New-Object System.Windows.Forms.Timer
$animTimer.Interval = 50
$animTimer.Add_Tick({
    if ($Script:ScreenLocked) { if ($animTimer.Interval -ne 1000) { $animTimer.Interval = 1000 }; return }
    $now = $Script:Clock.Elapsed.TotalSeconds
    $dt = [Math]::Min(0.1, [Math]::Max(0.0, $now - $Script:LastAnimAt))
    $Script:LastAnimAt = $now
    if ($Script:HideP -ne $Script:HideTarget) {
        $step = $dt / 0.32
        if ($Script:HideTarget -eq 1) { $Script:HideP = [Math]::Min(1.0, $Script:HideP + $step) }
        else { $Script:HideP = [Math]::Max(0.0, $Script:HideP - $step) }
    }
    try { $Script:PointerOver = $form.Bounds.Contains([System.Windows.Forms.Cursor]::Position) } catch { $Script:PointerOver = $false }
    Set-Doing "drawing"
    Update-ModeAndPalette
    if (-not $Script:Dragging) { Render }
    Set-Doing "after drawing"
    $want = Get-FrameInterval $now
    if ($animTimer.Interval -ne $want) { $animTimer.Interval = $want }
})
function Update-AnimTimer {
    if (-not $Script:Ready) { return }
    if ($Script:Cfg.Animations) { if (-not $animTimer.Enabled) { $Script:LastAnimAt = $Script:Clock.Elapsed.TotalSeconds; $animTimer.Start() } }
    else { $animTimer.Stop() }
}

