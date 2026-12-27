# Opens the desktop for the sign-in of the sync agent. Only for the SSH tunnel: the Windows firewall keeps the port closed. Runs as SYSTEM.
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$dir = "$env:ProgramFiles\Microsoft Azure AD Connect Provisioning Agent"
try {
    if (-not (Test-Path "$dir\AADConnectProvisioningAgentWizard.exe")) { throw 'the sign-in program of the agent was not found' }
    $rules = @(Get-NetFirewallRule -DisplayGroup 'Remote Desktop' | Where-Object { [string]$_.Enabled -eq 'True' })
    if ($rules.Count) { throw 'the Windows firewall would let remote desktop in from outside, so it is not opened' }
    'PASS the Windows firewall keeps remote desktop closed for the network'
    if (-not @(Get-KdsRootKey | Where-Object { $_.EffectiveTime -le (Get-Date) }).Count) {
        # One domain controller, so there is nobody to wait 10 hours for.
        [void](Add-KdsRootKey -EffectiveTime (Get-Date).AddHours(-10))
        'INFO a key for managed service accounts is made, the old one was not valid yet'
    }
    $d = Get-ADDomain
    if (-not @(Get-ADServiceAccount -Filter "Name -eq 'provAgentgMSA'").Count) {
        New-ADServiceAccount -Name provAgentgMSA -DNSHostName "provAgentgMSA.$($d.DNSRoot)" -KerberosEncryptionType AES128, AES256 -PrincipalsAllowedToRetrieveManagedPassword (Get-ADComputer $env:COMPUTERNAME) -Description 'Sync agent of Microsoft Entra'
    }
    if (Test-ADServiceAccount provAgentgMSA) { 'PASS the account for the agent is ready, with only modern keys and no password that anyone knows' } else { throw 'the account for the agent does not work' }
    # Safety: Windows closes everything itself after 60 minutes.
    $act = New-ScheduledTaskAction -Execute powershell.exe -Argument '-NoProfile -ExecutionPolicy Bypass -File C:\Windows\winlab\rdpclose.ps1'
    $when = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(60)
    [void](Register-ScheduledTask winlab-close -Action $act -Trigger $when -User SYSTEM -RunLevel Highest -Force)
    'PASS the safety clock runs: Windows closes the desktop itself after 60 minutes'
    $ws = New-Object -ComObject WScript.Shell
    $l = $ws.CreateShortcut('C:\Users\Public\Desktop\Entra sync sign-in.lnk')
    $l.TargetPath = "$dir\AADConnectProvisioningAgentWizard.exe"
    $l.Save()
    Copy-Item 'C:\Users\Public\Desktop\Entra sync sign-in.lnk' 'C:\ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp\Entra sync sign-in.lnk' -Force
    Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Active Setup\Installed Components\{A509B1A7-37EF-4b3f-8CFC-4F3A74704073}' -Name IsInstalled -Value 0
    Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Active Setup\Installed Components\{A509B1A8-37EF-4b3f-8CFC-4F3A74704073}' -Name IsInstalled -Value 0
    Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -Name UserAuthentication -Value 1
    Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0
    'READY'
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
'END'
