# Way back: switches off only the policy "Only AES for Kerberos".
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
try {
    $d = Get-ADDomain
    $g = Get-GPO -All -Domain $d.DNSRoot | Where-Object DisplayName -like '*Only AES for Kerberos'
    if ($g) { [void](Set-GPLink -Guid $g.Id -Target $d.DistinguishedName -Domain $d.DNSRoot -LinkEnabled No) }
    Remove-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System\Kerberos\Parameters' -Name SupportedEncryptionTypes -ErrorAction SilentlyContinue
    gpupdate.exe /target:computer /force /wait:300 | Out-Null
    'PASS the policy that allows only AES is off again'
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
'END'
