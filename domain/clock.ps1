# The clock of the domain follows the time server of Microsoft. Kerberos stops working when clocks differ more than 5 minutes.
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$WarningPreference = 'SilentlyContinue'
try {
    $peer = 'time.windows.com'
    $t = w32tm.exe /stripchart /computer:$peer /samples:2 /dataonly | Out-String
    if ($t -notmatch '[+-]\d+\.\d+s') { throw "the time server of Microsoft does not answer, the clock settings are not changed" }
    'PASS the time server of Microsoft answers'
    w32tm.exe /config "/manualpeerlist:$peer,0x8" /syncfromflags:manual /reliable:yes /update | Out-Null
    Restart-Service w32time -Force
    foreach ($i in 1..18) {
        Start-Sleep 5
        w32tm.exe /resync /force | Out-Null
        $s = [string](w32tm.exe /query /source)
        if ($s -like "*$peer*") { break }
    }
    if ($s -like "*$peer*") { 'PASS the domain gets its time from the time server of Microsoft' } else { "FAIL the domain still gets its time from: $($s.Trim())" }
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
'END'
