# Runs one of our scripts as Windows itself (SYSTEM). A login with an SSH key has no proof of identity for the domain, SYSTEM has.
param([string]$Name)
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$out = 'C:\Windows\winlab\out.txt'
try {
    $act = New-ScheduledTaskAction -Execute cmd.exe -Argument "/c powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Windows\winlab\$Name > $out 2>&1"
    [void](Register-ScheduledTask winlab-system -Action $act -User SYSTEM -RunLevel Highest -Force)
    Start-ScheduledTask winlab-system
    foreach ($i in 1..180) { Start-Sleep 5; if ([string](Get-ScheduledTask winlab-system).State -ne 'Running') { break } }
    if (Test-Path $out) { Get-Content $out } else { 'FAIL Windows did not run the script' }
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
finally { Unregister-ScheduledTask winlab-system -Confirm:$false -ErrorAction SilentlyContinue }
