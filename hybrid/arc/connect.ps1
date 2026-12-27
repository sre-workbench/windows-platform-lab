# Connects the locked agent to Azure, and proves that it keeps working after the policies are applied again. Runs as SYSTEM.
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$f = 'C:\Windows\winlab\arc.json'
$az = "$env:ProgramFiles\AzureConnectedMachineAgent\azcmagent.exe"
function Agent {
    $ErrorActionPreference = 'Continue'
    & $az @args 2>&1 | ForEach-Object { "$_" }
}
function Connected { ((Agent show -j) -join ' ') -match '"status"\s*:\s*"Connected"' }
try {
    if (Connected) { 'PASS the agent is connected already' }
    else {
        foreach ($i in 1..8) {
            $o = @(Agent connect --config $f --tenant-id '@TENANT@' --subscription-id '@SUB@' --resource-group '@GROUP@' --location '@REGION@' --resource-name DC01 --cloud AzureCloud @TAGS@)
            if ($LASTEXITCODE -eq 0) { break }
            # A new right in Azure needs some minutes before it works everywhere.
            if (($o -join ' ') -notmatch 'AuthorizationFailed|Forbidden|40[13]|AADSTS7000|AADSTS70001|not found in the directory|invalid_client|does not have authorization') { break }
            Start-Sleep 30
        }
        if (-not (Connected)) {
            $o | Where-Object { $_ -match 'error|fail|AZCM|unreachable|denied' } | Select-Object -Last 8 | ForEach-Object { 'INFO ' + ($_ -replace '\s+', ' ').Substring(0, [math]::Min(260, ($_ -replace '\s+', ' ').Length)) }
            throw 'the agent did not connect'
        }
        'PASS the agent is connected'
    }
    gpupdate.exe /force /wait:120 | Out-Null
    Restart-Service himds -Force
    foreach ($i in 1..24) { Start-Sleep 5; if (Connected) { break } }
    if (Connected) { 'PASS it is connected again after the policies were applied and the service restarted' } else { 'FAIL it is not connected any more after the policies were applied' }
    $open = @(foreach ($x in @('incomingconnections.enabled', 'guestconfiguration.enabled', 'extensions.enabled')) { if (((Agent config get $x) -join ' ') -notmatch '\bfalse\b') { $x } })
    if ($open.Count) { "FAIL not locked any more: $($open -join ', ')" } else { 'PASS all three locks are still on' }
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
finally { Remove-Item $f -Force -ErrorAction SilentlyContinue }
if (Test-Path $f) { 'FAIL the temporary sign-in is still on the server' } else { 'PASS the temporary sign-in is removed from the server' }
'END'
