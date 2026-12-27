# Installs the sync agent of Microsoft Entra, not signed in and not connected yet. Runs as SYSTEM. The hash is filled in by the laptop.
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$exe = 'C:\Windows\winlab\sync.exe'
$dir = "$env:ProgramFiles\Microsoft Azure AD Connect Provisioning Agent"
try {
    $inf = @(Get-ChildItem C:\Windows\SYSVOL\domain\Policies -Recurse -Filter GptTmpl.inf | Select-String 'SeServiceLogonRight' | Where-Object { $_.Line -notmatch 'S-1-5-80-0(\D|$)' })
    if ($inf.Count) { throw 'a policy of the domain decides which services may start, the agent would stop working. Nothing was installed' }
    if (-not (Test-Path "$dir\Microsoft.CloudSync.PowerShell.dll")) {
        if ((Get-FileHash $exe).Hash -ne '@HASH@') { throw 'the installer did not arrive complete, it is not used' }
        $s = Get-AuthenticodeSignature $exe
        if ([string]$s.Status -ne 'Valid' -or $s.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { throw "the installer is not signed by Microsoft ($($s.Status)), it is not used" }
        'PASS the installer is complete and signed by Microsoft'
    }
    $t = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\TLS 1.2'
    foreach ($k in "$t\Client", "$t\Server") {
        if (-not (Test-Path $k)) { [void](New-Item $k -Force) }
        [void](New-ItemProperty $k -Name Enabled -Value 1 -PropertyType DWord -Force)
        [void](New-ItemProperty $k -Name DisabledByDefault -Value 0 -PropertyType DWord -Force)
    }
    [void](New-ItemProperty 'HKLM:\SOFTWARE\Microsoft\.NETFramework\v4.0.30319' -Name SchUseStrongCrypto -Value 1 -PropertyType DWord -Force)
    'PASS programs now use modern encryption by default'
    if (Test-Path "$dir\Microsoft.CloudSync.PowerShell.dll") { 'PASS the sync agent is installed already' }
    else {
        $p = Start-Process $exe -ArgumentList '/quiet /norestart' -PassThru
        [void]$p.Handle   # without this, Windows PowerShell forgets the exit code
        if (-not $p.WaitForExit(720000)) { throw 'the installation took longer than 12 minutes' }
        if ($p.ExitCode -notin 0, 3010) { throw "the installation stopped with number $($p.ExitCode)" }
        if (-not (Test-Path "$dir\Microsoft.CloudSync.PowerShell.dll")) { throw 'the agent was not found after the installation' }
        'PASS the sync agent is installed'
    }
    'READY'
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
'END'
