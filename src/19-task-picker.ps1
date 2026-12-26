# ===========================================================================
#  TASK PICKER
# ===========================================================================
function Fill-Picker($items, [string]$note) {
    $pk = $Script:PK
    if (-not $pk -or $pk.Form.IsDisposed) { return }
    $pk.Items.Clear()
    $pk.Lb.BeginUpdate()
    $pk.Lb.Items.Clear()
    foreach ($it in @($items)) { if ($it) { [void]$pk.Items.Add($it); [void]$pk.Lb.Items.Add($it.Name) } }
    $pk.Lb.EndUpdate()
    if ($pk.Lb.Items.Count -gt 0) { $pk.Lb.SelectedIndex = 0 }
    $pk.Hint.Text = $note
}

function Load-PickerRecent {
    if (-not $Script:UserId) {
        Invoke-Api -Requests @(@{ Name = "me"; Path = "/users/me" }) -OnDone {
            param($m)
            $r = $m["me"]
            if ($r -and $r.Ok -and $r.Data.id) { $Script:UserId = $r.Data.id; Load-PickerRecent }
            elseif ($Script:PK -and -not $Script:PK.Form.IsDisposed) { $Script:PK.Hint.Text = "Can't reach Everhour - try searching" }
        }
        return
    }
    $from = (Get-Date).AddDays(-21).ToString("yyyy-MM-dd")
    $to = (Get-Date).ToString("yyyy-MM-dd")
    Invoke-Api -Requests @(@{ Name = "recent"; Path = "/users/$($Script:UserId)/time?from=$from&to=$to&limit=500" }) -OnDone {
        param($m)
        $pk = $Script:PK
        if (-not $pk -or $pk.Form.IsDisposed) { return }
        $r = $m["recent"]
        $map = @{}
        if ($r -and $r.Ok) {
            foreach ($rec in @($r.Data)) {
                if (-not $rec -or -not $rec.task -or -not $rec.task.id) { continue }
                $id = [string]$rec.task.id
                $date = [string]$rec.date
                if (-not $map.ContainsKey($id)) { $map[$id] = [pscustomobject]@{ Id = $id; Name = [string]$rec.task.name; Last = $date; Sec = 0; Sub = "" } }
                $e = $map[$id]
                if ($date -gt $e.Last) { $e.Last = $date }
                try { $e.Sec += [int]$rec.time } catch { }
            }
        }
        $last = [string]$Script:Cfg.LastTaskId
        if ($last -and -not $map.ContainsKey($last)) {
            $map[$last] = [pscustomobject]@{ Id = $last; Name = [string]$Script:Cfg.LastTaskName; Last = "9999"; Sec = 0; Sub = "" }
        }
        foreach ($fv in (Get-Favs)) {
            if (-not $map.ContainsKey([string]$fv.Id)) { $map[[string]$fv.Id] = [pscustomobject]@{ Id = [string]$fv.Id; Name = [string]$fv.Name; Last = "9999"; Sec = 0; Sub = "" } }
        }
        $items = @($map.Values | Sort-Object @{ Expression = { Test-Fav $_.Id }; Descending = $true }, @{ Expression = { $_.Id -eq $last }; Descending = $true }, @{ Expression = "Last"; Descending = $true }, @{ Expression = "Sec"; Descending = $true })
        foreach ($it in $items) {
            $parts = @()
            if (Test-Fav $it.Id) { $parts += "Favourite" }
            if ($it.Id -eq $last) { $parts += "Last used" }
            if ($it.Last -ne "9999") { $parts += (Format-Day $it.Last) }
            if ($it.Sec -gt 0) { $parts += ((Format-Short $it.Sec) + " in 3 weeks") }
            if (Test-IsBreak $it.Name) { $parts += "break" }
            $it.Sub = $parts -join "  |  "
        }
        $pk.Recent = $items
        if ($pk.Tb.Text.Trim().Length -lt 2) {
            if ($items.Count -gt 0) { Fill-Picker $items "Tasks you've tracked recently" }
            elseif ($r -and $r.Ok) { Fill-Picker @() "No recent tasks - search for one above" }
            else { Fill-Picker @() "Can't reach Everhour - try again in a moment" }
        }
    }
}

function Run-PickerSearch {
    $pk = $Script:PK
    if (-not $pk -or $pk.Form.IsDisposed) { return }
    $q = $pk.Tb.Text.Trim()
    if ($q.Length -lt 2) { Fill-Picker $pk.Recent "Tasks you've tracked recently"; return }
    $pk.Hint.Text = "Searching..."
    $enc = [System.Uri]::EscapeDataString($q)
    $pk.Query = $q
    Invoke-Api -Requests @(@{ Name = "search"; Path = "/tasks/search?query=$enc&limit=50" }) -OnDone {
        param($m)
        $pk = $Script:PK
        if (-not $pk -or $pk.Form.IsDisposed) { return }
        if ($pk.Tb.Text.Trim() -ne $pk.Query) { return }   # user kept typing
        $r = $m["search"]
        if (-not $r -or -not $r.Ok) { Fill-Picker $pk.Recent "Search unavailable - showing recent tasks"; return }
        $items = @()
        foreach ($t in @($r.Data)) {
            if (-not $t -or -not $t.id) { continue }
            $sub = ""
            try { if ($t.time -and $t.time.total) { $sub = "Total " + (Format-Short ([int]$t.time.total)) } } catch { }
            $items += [pscustomobject]@{ Id = [string]$t.id; Name = [string]$t.name; Sub = $sub }
        }
        if ($items.Count -gt 0) { Fill-Picker $items "$($items.Count) result(s) for '$($pk.Query)'" }
        else { Fill-Picker @() "No tasks match '$($pk.Query)'" }
    }
}

function Draw-Star($g, $color, [single]$cx, [single]$cy, [single]$r, [bool]$filled) {
    $pts = New-Object 'System.Drawing.PointF[]' 10
    for ($i = 0; $i -lt 10; $i++) {
        $rr = if ($i % 2 -eq 0) { $r } else { $r * 0.45 }
        $ang = -[Math]::PI / 2 + $i * [Math]::PI / 5
        $pts[$i] = New-Object System.Drawing.PointF(($cx + $rr * [Math]::Cos($ang)), ($cy + $rr * [Math]::Sin($ang)))
    }
    if ($filled) { $b = New-Object System.Drawing.SolidBrush($color); $g.FillPolygon($b, $pts); $b.Dispose() }
    else { $pen = New-Object System.Drawing.Pen($color, 1.4); $g.DrawPolygon($pen, $pts); $pen.Dispose() }
}

# Task picker. -AddTime turns it into "add missed time": pick a task, a day
# and how long, and it's added to Everhour without starting a timer.
function Show-TaskPicker([switch]$AddTime) {
    if ($Script:PickerOpen) { return }
    $Script:PickerOpen = $true
    $title = if ($AddTime) { "Add missed time" } else { "Start a timer" }
    $d = New-Dialog $title 500 $(if ($AddTime) { 700 } else { 540 })
    $f = $d.Form

    $tb = New-TextBox 22 60 456 "" "Search all tasks..."
    $f.Controls.Add($tb)

    $listH = if ($AddTime) { 210 } else { 290 }
    $lb = New-Object System.Windows.Forms.ListBox
    $lb.DrawMode = "OwnerDrawFixed"
    $lb.ItemHeight = Px 42
    $lb.IntegralHeight = $false
    $lb.Font = $FontUI
    $lb.BorderStyle = "None"
    $lb.BackColor = $UI.Card; $lb.ForeColor = $UI.Text
    $lb.Location = New-Object System.Drawing.Point((Px 22), (Px 100))
    $lb.Size = New-Object System.Drawing.Size((Px 456), (Px $listH))
    $f.Controls.Add($lb)
    $lb.Add_DrawItem({
        param($s, $e)
        if ($e.Index -lt 0 -or $e.Index -ge $Script:PK.Items.Count) { return }
        $it = $Script:PK.Items[$e.Index]
        $g = $e.Graphics
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $sel = ($e.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0
        $bg = if ($sel) { $UI.Sel } else { $UI.Card }
        $br = New-Object System.Drawing.SolidBrush($bg); $g.FillRectangle($br, $e.Bounds); $br.Dispose()
        if ($sel) {
            $ab = New-Object System.Drawing.SolidBrush($UI.Accent)
            $g.FillRectangle($ab, $e.Bounds.X, ($e.Bounds.Y + (Px 8)), (Px 3), ($e.Bounds.Height - (Px 16))); $ab.Dispose()
        }
        # star: pin as a favourite
        $fav = Test-Fav $it.Id
        Draw-Star $g $(if ($fav) { [System.Drawing.ColorTranslator]::FromHtml("#FBBF24") } else { $UI.Muted }) ($e.Bounds.Right - (Px 20)) ($e.Bounds.Y + $e.Bounds.Height / 2) ([single](Px 8)) $fav
        $flags = [System.Windows.Forms.TextFormatFlags]::Left -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor
                 [System.Windows.Forms.TextFormatFlags]::EndEllipsis -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix
        $x = $e.Bounds.X + (Px 14); $w = $e.Bounds.Width - (Px 52)
        if ($it.Sub) {
            $r1 = New-Object System.Drawing.Rectangle($x, ($e.Bounds.Y + (Px 3)), $w, (Px 20))
            $r2 = New-Object System.Drawing.Rectangle($x, ($e.Bounds.Y + (Px 21)), $w, (Px 18))
            [System.Windows.Forms.TextRenderer]::DrawText($g, $it.Name, $FontUI, $r1, $UI.Text, $flags)
            [System.Windows.Forms.TextRenderer]::DrawText($g, $it.Sub, $FontSmall, $r2, $UI.Muted, $flags)
        } else {
            $r1 = New-Object System.Drawing.Rectangle($x, $e.Bounds.Y, $w, $e.Bounds.Height)
            [System.Windows.Forms.TextRenderer]::DrawText($g, $it.Name, $FontUI, $r1, $UI.Text, $flags)
        }
    })
    $lb.Add_MouseClick({
        param($s, $e)
        if ($e.X -lt $s.ClientSize.Width - (Px 40)) { return }
        $i = $s.IndexFromPoint($e.Location)
        if ($i -lt 0 -or $i -ge $Script:PK.Items.Count) { return }
        $it = $Script:PK.Items[$i]
        Toggle-Fav $it.Id $it.Name
        $s.Invalidate()
    })

    $y = 100 + $listH + 12
    $Script:PK = @{ Form = $f; Tb = $tb; Lb = $lb; Items = (New-Object System.Collections.ArrayList); Recent = @(); Query = ""
                    AddTime = [bool]$AddTime; Date = (Get-Date).Date; Minutes = 30; Busy = $false; Unsure = $null }
    if ($AddTime) {
        $f.Controls.Add((New-Caps "When" 22 $y)); $y += 22
        $dc = New-Chips @(@{ L = "Today"; V = 0 }, @{ L = "Yesterday"; V = 1 }) 22 $y 200 {
            [int]((Get-Date).Date - $Script:PK.Date).TotalDays } { param($v) $Script:PK.Date = (Get-Date).Date.AddDays(-[int]$v); $Script:PK.Dtp.Value = $Script:PK.Date }
        $f.Controls.Add($dc)
        $dtp = New-Object System.Windows.Forms.DateTimePicker
        $dtp.Format = "Custom"; $dtp.CustomFormat = "ddd d MMM yyyy"; $dtp.Font = $FontUI
        $dtp.MaxDate = (Get-Date).Date
        $dtp.Value = (Get-Date).Date
        $dtp.Location = New-Object System.Drawing.Point((Px 250), (Px ($y + 4)))
        $dtp.Width = Px 228
        $dtp.Add_ValueChanged({ $Script:PK.Date = $this.Value.Date; $Script:PK.DateChips.Invalidate() })
        $f.Controls.Add($dtp)
        $Script:PK.Dtp = $dtp; $Script:PK.DateChips = $dc
        $y = Below $dc 10
        $f.Controls.Add((New-Caps "How long" 22 $y)); $y += 22
        $hc = New-Chips @(@{ L = "15 min"; V = 15 }, @{ L = "30 min"; V = 30 }, @{ L = "45 min"; V = 45 }, @{ L = "1 h"; V = 60 }, @{ L = "2 h"; V = 120 }) 22 $y 456 {
            [double]$Script:PK.Minutes } { param($v) $Script:PK.Minutes = [double]$v } "min"
        $f.Controls.Add($hc)
        $y = Below $hc 10
    }
    $note = New-TextBox 22 $y 456 "" $(if ($AddTime) { "What was it? (optional)" } else { "Note for this entry (optional)" })
    $f.Controls.Add($note)
    $y += 42
    $hint = New-Label "Loading recent tasks..." 22 $y 250 40 $FontSmall $UI.Muted
    if ($Script:IsRunning -and -not $AddTime) { $hint.Text = "Now tracking: $($Script:TaskName)" }
    $f.Controls.Add($hint)
    $btnCancel = New-FlatButton -Text "Cancel" -X 280 -Y ($y + 2) -W 92 -H 36
    $btnGo = New-FlatButton -Text $(if ($AddTime) { "Add time" } else { "Start" }) -X 380 -Y ($y + 2) -W 98 -H 36 -Primary
    $f.Controls.Add($btnCancel); $f.Controls.Add($btnGo)
    $f.Height = [Math]::Min($f.Height, (Px ($y + 58)))
    $Script:PK.Note = $note; $Script:PK.Hint = $hint

    $deb = New-Object System.Windows.Forms.Timer
    $deb.Interval = 350
    $deb.Add_Tick({ $this.Stop(); Run-PickerSearch })
    $Script:PK.Deb = $deb

    $tb.Add_TextChanged({ $Script:PK.Deb.Stop(); $Script:PK.Deb.Start() })
    $tb.Add_KeyDown({
        param($s, $e)
        $lb = $Script:PK.Lb
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Down -and $lb.Items.Count -gt 0) {
            $lb.SelectedIndex = [Math]::Min($lb.Items.Count - 1, $lb.SelectedIndex + 1); $e.Handled = $true
        } elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::Up -and $lb.Items.Count -gt 0) {
            $lb.SelectedIndex = [Math]::Max(0, $lb.SelectedIndex - 1); $e.Handled = $true
        } elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
            $e.SuppressKeyPress = $true; Start-PickedTask
        }
    })
    $lb.Add_DoubleClick({ param($s, $e) if ($s.PointToClient([System.Windows.Forms.Cursor]::Position).X -lt $s.ClientSize.Width - (Px 40)) { Start-PickedTask } })
    $lb.Add_KeyDown({ param($s, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { $e.SuppressKeyPress = $true; Start-PickedTask } })
    $note.Add_KeyDown({ param($s, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { $e.SuppressKeyPress = $true; Start-PickedTask } })
    $btnGo.Add_Click({ Start-PickedTask })
    $btnCancel.Add_Click({ $Script:PK.Form.Close() })

    Load-PickerRecent
    $f.Add_Shown({ $Script:PK.Tb.Focus() | Out-Null })
    try { [void]$f.ShowDialog() } finally {
        $deb.Stop(); $deb.Dispose()
        $f.Dispose()
        $Script:PickerOpen = $false
    }
}

function Start-PickedTask {
    $pk = $Script:PK
    if ($pk.AddTime) { Add-PickedTime; return }
    if ($pk.Lb.SelectedIndex -lt 0 -or $pk.Lb.SelectedIndex -ge $pk.Items.Count) { $pk.Hint.Text = "Pick a task first."; return }
    $sel = $pk.Items[$pk.Lb.SelectedIndex]
    if ($Script:IsRunning -and $sel.Id -eq $Script:TaskId) { $pk.Hint.Text = "That task is already running."; return }
    if ($Script:IsRunning -and $Script:Cfg.ConfirmSwitch) {
        $ok = Show-Message "Switch task?" "Stop '$($Script:TaskName)' and start '$($sel.Name)'?" "Switch" "Cancel"
        if (-not $ok) { return }
    }
    Start-Timer $sel.Id $sel.Name $pk.Note.Text
    $pk.Form.Close()
}
