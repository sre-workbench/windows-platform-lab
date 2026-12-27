# The Administrator password is older than the domain, so it has only an old RC4 key. A new password also makes the modern AES keys.
# set: gives the account the new password and tests it. test: only tests a login with Kerberos. The password comes in through SSH and is stored nowhere.
param([string]$Secret, [string]$Mode)
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$WarningPreference = 'SilentlyContinue'
try {
    if ($Secret.Length -lt 20) { throw 'the password did not arrive, nothing was changed' }
    $d = Get-ADDomain
    if ($Mode -eq 'set') {
        Set-ADAccountPassword -Identity Administrator -Reset -NewPassword (ConvertTo-SecureString $Secret -AsPlainText -Force)
        'PASS the Administrator has the new password, with modern AES keys'
    }
    Add-Type -AssemblyName System.DirectoryServices.Protocols
    $start = (Get-Date).AddSeconds(-2)
    $c = New-Object System.DirectoryServices.Protocols.LdapConnection "dc01.$($d.DNSRoot):389"
    $c.AuthType = 'Kerberos'
    $c.SessionOptions.Signing = $true
    $c.SessionOptions.Sealing = $true
    $c.Bind((New-Object Net.NetworkCredential 'Administrator', $Secret, $d.DNSRoot))
    'PASS a login with the password works, with Kerberos'
    Start-Sleep 3
    $kinds = @()
    foreach ($e in @(Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4768, 4769; StartTime = $start } -ErrorAction SilentlyContinue)) {
        $x = @{}
        foreach ($n in ([xml]$e.ToXml()).Event.EventData.Data) { $x[$n.Name] = $n.'#text' }
        if ($x.TargetUserName -like 'Administrator*' -and $x.Status -eq '0x0') { $kinds += $x.TicketEncryptionType }
    }
    $kinds = @($kinds | Sort-Object -Unique)
    if (-not $kinds.Count) { 'INFO Windows did not log the kind of encryption' }
    elseif (@($kinds | Where-Object { $_ -notin @('0x11', '0x12', '0x13', '0x14') }).Count) { "FAIL old encryption was used: $($kinds -join ', ')" }
    else { "PASS the tickets use AES ($($kinds -join ', '))" }
    'LOGIN'
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
'END'
