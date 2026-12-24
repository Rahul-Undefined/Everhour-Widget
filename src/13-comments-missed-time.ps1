# ===========================================================================
#  NOTE ON THE RUNNING TIMER, and ADDING MISSED TIME
# ===========================================================================
function Show-NoteDialog {
    if (-not $Script:IsRunning) { return }
    $d = New-Dialog "Comment on this entry" 440 236
    $f = $d.Form
    $f.Controls.Add((New-Label "What are you working on in '$($Script:TaskName)'?" 22 56 396 40 $FontUI $UI.Muted))
    $tb = New-TextBox 22 100 396 ([string]$Script:TimerComment) "Add a comment"
    $f.Controls.Add($tb)
    $f.Controls.Add((New-Label "Posted to Everhour on today's entry. The timer keeps running." 22 136 396 20 $FontSmall $UI.Muted))
    $Script:NoteBox = $tb; $Script:NoteOk = $false
    $bc = New-FlatButton -Text "Cancel" -X 212 -Y 178 -W 92 -H 36
    $bs = New-FlatButton -Text "Post comment" -X 312 -Y 178 -W 106 -H 36 -Primary
    $bc.Add_Click({ $this.FindForm().Close() })
    $bs.Add_Click({ $Script:NoteOk = $true; $this.FindForm().Close() })
    $f.Controls.Add($bc); $f.Controls.Add($bs); $f.AcceptButton = $bs
    $f.Add_Shown({ $Script:NoteBox.Focus() | Out-Null; $Script:NoteBox.SelectAll() })
    [void]$f.ShowDialog()
    $note = $Script:NoteBox.Text.Trim()
    $f.Dispose()
    if ($Script:NoteOk -and $Script:IsRunning) {
        # Everhour keeps the note with the timer it was started with, so restart
        # the same task with the new note; the time carries on in the same entry.
        Start-Timer $Script:TaskId $Script:TaskName $note "Comment posted"
    }
}

function Add-PickedTime {
    $pk = $Script:PK
    if ($pk.Lb.SelectedIndex -lt 0 -or $pk.Lb.SelectedIndex -ge $pk.Items.Count) { $pk.Hint.Text = "Pick a task first."; return }
    $sel = $pk.Items[$pk.Lb.SelectedIndex]
    $min = [double]$pk.Minutes
    if ($min -le 0) { $pk.Hint.Text = "Choose how long."; return }
    if (-not $Script:UserId) { $pk.Hint.Text = "Still connecting to Everhour - try again in a moment."; Request-Poll -Force; return }
    if ($pk.Busy) { return }
    $pk.Busy = $true
    $pk.Hint.Text = "Adding..."
    $body = @{ time = [int]($min * 60); date = $pk.Date.ToString("yyyy-MM-dd"); user = $Script:UserId }
    if ($pk.Note.Text.Trim()) { $body.comment = $pk.Note.Text.Trim() }
    $Script:AddInfo = "Added $(Format-Short ($min * 60)) to $($sel.Name)"
    Invoke-Api -Requests @(@{ Name = "add"; Path = "/tasks/$($sel.Id)/time"; Method = "Post"; Body = $body }) -OnDone {
        param($m)
        $pk = $Script:PK
        $r = $m["add"]
        $Script:RecordsAt = [DateTime]::MinValue; $Script:WeekAt = [DateTime]::MinValue
        if ($r -and $r.Ok) {
            Play-Sound "soft"
            Set-Toast "Time added" 3
            if ($pk -and -not $pk.Form.IsDisposed) { $pk.Form.Close() }
            Show-Balloon "Time added" $Script:AddInfo ""
        } elseif ($pk -and -not $pk.Form.IsDisposed) {
            $pk.Busy = $false
            $pk.Hint.ForeColor = $UI.Danger
            $pk.Hint.Text = if ($r -and $r.Code -gt 0) { "Everhour said no ($($r.Code)). Check the date isn't locked." }
                            else { "No answer. It may be saved: check today's list before you add it again." }
        }
    }
}

