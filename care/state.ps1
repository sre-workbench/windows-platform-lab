# After the updates: version, activation and virus scanner. Also removes the files of the installation.
$ProgressPreference = 'SilentlyContinue'
function Judge($ok, $yes, $no) { if ($ok) { "PASS $yes" } else { "FAIL $no" } }
$v = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
"INFO build $($v.CurrentBuild).$($v.UBR)"
Judge ([int]$v.CurrentBuild -eq 26100 -and $v.UBR -ge @MINBUILD@) 'the security updates are installed' 'the security updates are missing (older than build 26100.@MINBUILD@)'
Judge (-not (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')) 'no restart is waiting' 'a restart is still needed'
cscript.exe //nologo C:\Windows\System32\slmgr.vbs /ato | Out-Null
$l = Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL" | Select-Object -First 1
Judge ($l.LicenseStatus -eq 1) "the evaluation is activated, $([math]::Floor($l.GracePeriodRemaining / 1440)) days left" "the evaluation is not activated yet (status $($l.LicenseStatus))"
$m = Get-MpComputerStatus
Judge ($m.RealTimeProtectionEnabled -and $m.AntivirusSignatureAge -le 2) 'the virus scanner is on and up to date' 'the virus scanner is off or old'
Get-PnpDevice -PresentOnly | Where-Object Status -eq 'Error' | ForEach-Object { 'INFO without a driver: ' + ($_.InstanceId -replace '&SUBSYS.*$', '') + " (code $($_.ConfigManagerErrorCode))" }
Unregister-ScheduledTask winlab-update -Confirm:$false -ErrorAction SilentlyContinue
Remove-Item 'C:\Windows\winlab-update.ps1', 'C:\Windows\winlab-update.txt' -Force -ErrorAction SilentlyContinue
Remove-Item 'C:\winlab', 'C:\Windows\Setup\Scripts\SetupComplete.cmd' -Recurse -Force -ErrorAction SilentlyContinue
Judge (-not ((Test-Path C:\winlab) -or (Test-Path C:\Windows\winlab-update.ps1))) 'the installation files inside Windows are removed' 'installation files are left in C:\winlab'
'END'
