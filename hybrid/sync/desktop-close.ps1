# Closes the desktop again and removes everything that was opened. Runs as SYSTEM, also by itself after 60 minutes.
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Continue'
$ts = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
Set-ItemProperty $ts -Name fDenyTSConnections -Value 1
Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Active Setup\Installed Components\{A509B1A7-37EF-4b3f-8CFC-4F3A74704073}' -Name IsInstalled -Value 1
Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Active Setup\Installed Components\{A509B1A8-37EF-4b3f-8CFC-4F3A74704073}' -Name IsInstalled -Value 1
Remove-Item 'C:\Users\Public\Desktop\Entra sync sign-in.lnk', 'C:\ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp\Entra sync sign-in.lnk' -Force -ErrorAction SilentlyContinue
foreach ($s in @(Get-CimInstance Win32_Process -Filter "Name = 'explorer.exe'" | Select-Object -ExpandProperty SessionId -Unique)) { logoff.exe $s }
Start-Sleep 5
if ((Get-ItemProperty $ts).fDenyTSConnections -eq 1) { 'PASS remote desktop is switched off again' } else { 'FAIL remote desktop is still on' }
if (@(Get-CimInstance Win32_Process -Filter "Name = 'explorer.exe'").Count) { 'FAIL someone is still signed in to the desktop' } else { 'PASS nobody is signed in to the desktop' }
Unregister-ScheduledTask winlab-close -Confirm:$false -ErrorAction SilentlyContinue
'END'
