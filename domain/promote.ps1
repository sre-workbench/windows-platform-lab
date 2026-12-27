# Makes DC01 the first domain controller of a new, made-up domain. The password (for repairs) comes in through SSH and is stored nowhere.
param([string]$Secret, [string]$Domain, [string]$Short)
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$WarningPreference = 'SilentlyContinue'
try {
    if ($Secret.Length -lt 20) { throw 'the password did not arrive' }
    $f = Install-WindowsFeature AD-Domain-Services, DNS -IncludeManagementTools
    if (-not $f.Success) { throw 'the roles could not be installed' }
    'PASS the domain and DNS roles are installed'
    $o = @{
        DomainName = $Domain; DomainNetbiosName = $Short; ForestMode = 'WinThreshold'; DomainMode = 'WinThreshold'
        InstallDns = $true; CreateDnsDelegation = $false; Force = $true
        SafeModeAdministratorPassword = (ConvertTo-SecureString $Secret -AsPlainText -Force)
    }
    $t = @(Test-ADDSForestInstallation @o | Where-Object { [string]$_.Status -eq 'Error' })
    if ($t.Count) { throw "Windows refuses: $($t[0].Message)" }
    'PASS Windows says the domain can be made'
    $r = Install-ADDSForest @o -NoRebootOnCompletion
    if ([string]$r.Status -ne 'Success') { throw "the domain was not made: $($r.Message)" }
    $log = 'C:\Windows\debug\dcpromoui.log'
    if ((Test-Path $log) -and (Select-String -Path $log -Pattern 'error configuring DNS' -Quiet)) { 'FAIL Windows did not set up DNS for this domain name, see docs/problems.md' }
    'PASS the domain is made, a restart is needed'
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
'END'
