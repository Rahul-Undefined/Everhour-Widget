# ===========================================================================
#  NOTE ON THE RUNNING TIMER, and ADDING MISSED TIME
# ===========================================================================
function Show-NoteDialog {
    if (-not $Script:IsRunning) { return }
    $forId = $Script:TaskId      # the screen can lock, and the task change, while this is open
    $d = New-Dialog "Comment on this entry" 440 236
    $f = $d.Form
    $f.Controls.Add((New-Label "What are you working on in '$($Script:TaskName)'?" 22 56 396 40 $FontUI $UI.Muted))
    $tb = New-TextBox 22 100 396 ([string]$Script:TimerComment) "Add a comment"
    $tb.MaxLength = 1000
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
    if ($Script:NoteOk) { Set-TimerComment $forId $note }
}

# Changes the comment of the running timer. It keeps running and keeps its
# time; starting the task again would save the time so far as whole minutes.
function Set-TimerComment([string]$forId, [string]$note) {
    if ($Script:ActionBusy) { Set-Toast "Busy - try again" 4 -IsError; return }
    $Script:ActionBusy = $true
    Set-Toast "Posting..." 20
    Invoke-Api -Requests @(@{ Name = "now"; Path = "/timers/current" },
                           @{ Name = "note"; Path = "/timers/current"; Method = "Put"; Body = @{ comment = $note }; Need = $true; Only = $forId }) -OnDone {
        param($m)
        $Script:ActionBusy = $false
        $r = $m["note"]
        if ($r -and $r.Ok) {
            if ($r.Data -and $r.Data.status -eq "active") { Apply-TimerData $r.Data $r.At }
            Set-Toast "Comment posted" 2
        } elseif ($r -and $r.Code -eq -2) { Set-Toast "Task changed - not posted" 6 -IsError }
        else { Set-Toast "Comment not posted" 5 -IsError }
        Request-Poll -Force
    }
}

$Script:AddBusy = $false
$Script:AddTry  = $null
function Add-PickedTime {
    $pk = $Script:PK
    if ($pk.Lb.SelectedIndex -lt 0 -or $pk.Lb.SelectedIndex -ge $pk.Items.Count) { $pk.Hint.Text = "Pick a task first."; return }
    $sel = $pk.Items[$pk.Lb.SelectedIndex]
    $min = [Math]::Round([double]$pk.Minutes)      # Everhour saves whole minutes
    if ($min -lt 1) { $pk.Hint.Text = "Choose how long."; return }
    if ($min -gt 1440) { $pk.Hint.Text = "A day has 24 hours: that's 1440 minutes at most."; return }
    if (-not $Script:UserId) { $pk.Hint.Text = "Still connecting to Everhour - try again in a moment."; Request-Poll -Force; return }
    if ($pk.Busy) { return }
    if ($Script:AddBusy) { $pk.Hint.Text = "Still checking the last one - a moment."; return }
    $pk.Busy = $true; $Script:AddBusy = $true
    $pk.Hint.ForeColor = $UI.Muted
    $day = $pk.Date.ToString("yyyy-MM-dd")
    $list = "/users/$($Script:UserId)/time?from=$day&to=$day&limit=500"
    if ($pk.Unsure) {
        # the last try got no answer: find out what became of it, add nothing
        $pk.Hint.Text = "Checking the last try..."
        $Script:AddTry = $pk.Unsure
        Invoke-Api -Requests @(@{ Name = "check"; Path = $Script:AddTry.List }) -OnDone { param($m) Complete-Add $null $m["check"] }
        return
    }
    $pk.Hint.Text = "Adding..."
    $body = @{ task = $sel.Id; time = [int]($min * 60); date = $day }
    if ($pk.Note.Text.Trim()) { $body.comment = $pk.Note.Text.Trim() }
    $Script:AddTry = @{ Id = $sel.Id; Sec = [int]($min * 60); List = $list; Before = 0; PK = $pk; Info = "Added $(Format-Short ($min * 60)) to $($sel.Name)" }
    # Everhour adds up: the same time sent twice counts twice. So it reads the
    # day first, and if the answer gets lost it reads the day again and compares.
    Invoke-Api -Requests @(@{ Name = "before"; Path = $list }, @{ Name = "add"; Path = "/time"; Method = "Post"; Body = $body; Need = $true }) -OnDone {
        param($m)
        $r = $m["add"]
        if ($r -and -not $r.Ok -and ($r.Code -eq 0 -or $r.Code -ge 500)) {
            $t = $Script:AddTry
            $t.Before = Get-TaskSum $m["before"].Data $t.Id
            if (-not $t.PK.Form.IsDisposed) { $t.PK.Unsure = $t; $t.PK.Hint.Text = "No answer - checking whether it was saved..." }
            Invoke-Api -Requests @(@{ Name = "check"; Path = $t.List; Pause = 4 }) -OnDone { param($m) Complete-Add $null $m["check"] }
            return
        }
        Complete-Add $r $null
    }
}
function Get-TaskSum($data, [string]$id) {
    $s = 0
    foreach ($r in @($data)) { if ($r -and $r.task -and [string]$r.task.id -eq $id) { try { $s += [int]$r.time } catch { } } }
    return $s
}
# $r: Everhour's answer to the add. $check: the day read again after no answer.
function Complete-Add($r, $check) {
    $Script:AddBusy = $false
    $t = $Script:AddTry
    $pk = $t.PK                              # the window it was added from, not one opened since
    $open = -not $pk.Form.IsDisposed
    $Script:RecordsAt = [DateTime]::MinValue; $Script:WeekAt = [DateTime]::MinValue
    # half a minute to spare: Everhour rounds
    $saved = ($r -and $r.Ok) -or ($check -and $check.Ok -and (Get-TaskSum $check.Data $t.Id) - $t.Before -ge $t.Sec - 30)
    if ($saved) {
        if ($open) { $pk.Unsure = $null; $pk.Form.Close() }
        Play-Sound "soft"
        Set-Toast "Time added" 3
        Show-Balloon "Time added" $t.Info ""
        return
    }
    if ($check -and -not $check.Ok) { Write-Log "Add time: no answer, and the check failed too ($($check.Code))" }
    if (-not $open) {
        if ($check -and -not $check.Ok) { Show-Balloon "Was the time added?" "Everhour couldn't be reached. Look at that day in Everhour before you add it again." "" }
        else { Show-Balloon "Time not added" "Everhour didn't take it. Nothing was saved, you can add it again." "" }
        return
    }
    $pk.Busy = $false
    $pk.Hint.ForeColor = $UI.Danger
    if ($check -and $check.Ok) { $pk.Unsure = $null; $pk.Hint.Text = "Nothing was saved. Press Add time to try again." }
    elseif ($check) { $pk.Hint.Text = "Still no connection. Press Add time to check; it won't be added twice." }
    elseif ($r -and $r.Code -gt 0) { $pk.Hint.Text = "Everhour said no ($($r.Code)). Check the date isn't locked." }
    else { $pk.Hint.Text = "Couldn't reach Everhour. Nothing was added." }
}

