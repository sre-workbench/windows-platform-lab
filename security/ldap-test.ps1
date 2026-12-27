# A real test: does the directory refuse a correct password that arrives without encryption?
# A wrong password would prove nothing, so it makes a temporary account, and removes it again.
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$WarningPreference = 'SilentlyContinue'
$name = 'winlab-ldaptest'
try {
    $d = Get-ADDomain
    $bytes = New-Object byte[] 24
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $secret = 'Aa1-' + ([BitConverter]::ToString($bytes) -replace '-', '')
    if (Get-ADUser -Filter "SamAccountName -eq '$name'") { Remove-ADUser $name -Confirm:$false }
    New-ADUser -Name $name -SamAccountName $name -UserPrincipalName "$name@$($d.DNSRoot)" -Path "CN=Users,$($d.DistinguishedName)" -AccountPassword (ConvertTo-SecureString $secret -AsPlainText -Force) -Enabled $true
    # A plain LDAP login on port 389, written out byte by byte, so that the answer of the directory is read directly.
    $dn = [Text.Encoding]::ASCII.GetBytes("$name@$($d.DNSRoot)")
    $pw = [Text.Encoding]::ASCII.GetBytes($secret)
    $op = [byte[]](@(2, 1, 3, 4, $dn.Length) + $dn + @(0x80, $pw.Length) + $pw)
    $msg = [byte[]](@(0x30, ($op.Length + 5), 2, 1, 1, 0x60, $op.Length) + $op)
    if ($msg.Length -gt 129) { throw 'the test login is too long' }
    $tcp = New-Object Net.Sockets.TcpClient
    try {
        $tcp.Connect("dc01.$($d.DNSRoot)", 389)
        $net = $tcp.GetStream()
        $net.ReadTimeout = 15000
        $net.Write($msg, 0, $msg.Length)
        $buf = New-Object byte[] 4096
        $len = $net.Read($buf, 0, $buf.Length)
    }
    finally { $tcp.Close() }
    $code = -1
    for ($i = 0; $i -lt $len - 2; $i++) { if ($buf[$i] -eq 10 -and $buf[$i + 1] -eq 1) { $code = $buf[$i + 2]; break } }
    if ($code -eq 8) { 'PASS the directory refuses even a correct password when it comes without encryption' }
    elseif ($code -eq 0) { 'FAIL the directory accepts a password without encryption' }
    else { "FAIL the test of the directory gave code $code" }
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
finally {
    try { if (Get-ADUser -Filter "SamAccountName -eq '$name'") { Remove-ADUser $name -Confirm:$false; 'PASS the temporary test account is removed' } } catch { "FAIL remove the account $name by hand" }
}
'END'
