# Runs once as SYSTEM: finds, downloads and installs the updates of Microsoft. Never restarts by itself.
$ErrorActionPreference = 'Stop'; $log = 'C:\Windows\winlab-update.txt'
function Say($t) { Add-Content $log $t }
try {
    $s = New-Object -ComObject Microsoft.Update.Session
    $found = $s.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0 and Type='Software'").Updates
    $todo = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($u in $found) {
        if ($u.BrowseOnly) { Say "SKIP $($u.Title)"; continue }
        if (-not $u.EulaAccepted) { $u.AcceptEula() }
        [void]$todo.Add($u); Say "FOUND $($u.Title)"
    }
    if ($todo.Count -eq 0) { Say 'NONE' }
    else {
        Say 'STAGE downloading'
        $d = $s.CreateUpdateDownloader(); $d.Updates = $todo; [void]$d.Download()
        Say 'STAGE installing'
        $i = $s.CreateUpdateInstaller(); $i.Updates = $todo; $r = $i.Install()
        for ($n = 0; $n -lt $todo.Count; $n++) {
            $x = $r.GetUpdateResult($n)
            if ($x.ResultCode -in 2, 3) { Say "DONE $($todo.Item($n).Title)" } else { Say ('FAILED {0} (0x{1:X8})' -f $todo.Item($n).Title, $x.HResult) }
        }
        if ($r.RebootRequired) { Say 'REBOOT' }
    }
}
catch { Say "ERROR $($_.Exception.Message -replace '\s+', ' ')" }
Say 'END'
