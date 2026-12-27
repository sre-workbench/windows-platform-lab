# Security policies for the domain, as two new Group Policy Objects. The two default policies of Windows are not touched.
# Can run again. Runs as SYSTEM. To go back: the snapshot, or remove the two policies.
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$WarningPreference = 'SilentlyContinue'
function Judge($ok, $yes, $no) { if ($ok) { "PASS $yes" } else { "FAIL $no" } }
$d = Get-ADDomain; $dns = $d.DNSRoot; $dn = $d.DistinguishedName
$company = (Get-Culture).TextInfo.ToTitleCase($dns.Split('.')[1])
$root = Join-Path (Get-SmbShare SYSVOL).Path "$dns\Policies"
$log = '[{35378EAC-683F-11D2-A89A-00C04FBBCFA2}{D02B1F72-3407-48AE-BA88-E8213C6761F1}]'
$sec = '[{827D319E-6EAC-11D2-A4EA-00C04F79F83A}{803E14A0-B4FB-11D0-A0D0-00A0C90F574B}]'
$aud = '[{F3CCC681-B74C-4060-9F26-CD84525DCA2A}{0F3F3735-573D-9804-99E4-AB2A69BA5FD4}]'

function Get-Policy($name, $text, $target) {
    $g = Get-GPO -All -Domain $dns | Where-Object DisplayName -eq $name
    if (-not $g) { $g = New-GPO -Name $name -Comment $text -Domain $dns }
    $linked = @((Get-GPInheritance -Target $target -Domain $dns).GpoLinks | Where-Object DisplayName -eq $name)
    if (-not $linked.Count) { [void](New-GPLink -Guid $g.Id -Target $target -Domain $dns -LinkEnabled Yes -Order 1) }
    $g
}
function Set-PolicyFile($g, $file, $text, $encoding, $extensions) {
    $id = "{$(([string]$g.Id).ToUpper())}"
    $folder = Join-Path $root $id
    if (-not (Test-Path $folder)) { throw "the folder of the policy is missing: $id" }
    $path = Join-Path $folder $file
    if ((Test-Path $path) -and [IO.File]::ReadAllText($path) -eq $text) { return }
    [void](New-Item (Split-Path $path) -ItemType Directory -Force)
    [IO.File]::WriteAllText($path, $text, $encoding)
    $ad = "CN=$id,CN=Policies,CN=System,$dn"
    $o = Get-ADObject $ad -Properties versionNumber, gPCMachineExtensionNames
    $all = @([regex]::Matches([string]$o.gPCMachineExtensionNames, '\[[^\]]+\]') | ForEach-Object Value) + $extensions | Sort-Object -Unique
    $n = [int]$o.versionNumber + 1
    Set-ADObject $ad -Replace @{ gPCMachineExtensionNames = ($all -join ''); versionNumber = $n }
    $ini = Join-Path $folder 'gpt.ini'
    [IO.File]::WriteAllText($ini, ([IO.File]::ReadAllText($ini) -replace '(?m)^Version=\d+', "Version=$n"), [Text.Encoding]::ASCII)
}
$head = "[Unicode]`r`nUnicode=yes`r`n[Version]`r`nsignature=`"`$CHICAGO`$`"`r`nRevision=1`r`n"
$inf = 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf'
$checks = @(
    @('0CCE923F', 'Credential Validation', 3), @('0CCE9242', 'Kerberos Authentication Service', 3), @('0CCE9240', 'Kerberos Service Ticket Operations', 3),
    @('0CCE9236', 'Computer Account Management', 1), @('0CCE9237', 'Security Group Management', 1), @('0CCE9235', 'User Account Management', 3),
    @('0CCE923A', 'Other Account Management Events', 1), @('0CCE923B', 'Directory Service Access', 2), @('0CCE923C', 'Directory Service Changes', 1),
    @('0CCE9217', 'Account Lockout', 2), @('0CCE9215', 'Logon', 3), @('0CCE921B', 'Special Logon', 1),
    @('0CCE922F', 'Audit Policy Change', 1), @('0CCE9230', 'Authentication Policy Change', 1), @('0CCE9231', 'Authorization Policy Change', 1),
    @('0CCE9210', 'Security State Change', 1), @('0CCE9211', 'Security System Extension', 1), @('0CCE9212', 'System Integrity', 3)
)
$tail = '-69AE-11D9-BED3-505054503030}'
$word = @{ 1 = 'Success'; 2 = 'Failure'; 3 = 'Success and Failure' }
try {
    "INFO this runs as $(whoami.exe)"
    # a trial first: when making or removing a policy is refused, nothing else happens
    $trial = New-GPO -Name "winlab trial $(Get-Random)" -Domain $dns
    $there = Test-Path (Join-Path $root "{$(([string]$trial.Id).ToUpper())}")
    Remove-GPO -Guid $trial.Id -Domain $dns
    if (-not $there) { throw 'a trial policy was made, but its folder is missing. Nothing else was changed' }
    'PASS a trial policy can be made and is removed again'
    $known = (auditpol.exe /get /category:* /r | Out-String).ToUpper()
    $unknown = @($checks | Where-Object { $known -notmatch "\{$($_[0])-" })
    if ($unknown.Count) { throw "Windows does not know the log setting $($unknown[0][1]). Nothing else was changed" }

    $g = Get-Policy "$company - Passwords and lockout" 'Long passwords without a forced change, and a lock after 10 wrong tries' $dn
    Set-PolicyFile $g $inf ($head + "[System Access]`r`nMinimumPasswordAge = 1`r`nMaximumPasswordAge = -1`r`nMinimumPasswordLength = 14`r`nPasswordComplexity = 1`r`nPasswordHistorySize = 24`r`nLockoutBadCount = 10`r`nResetLockoutCount = 10`r`nLockoutDuration = 10`r`nClearTextPassword = 0`r`n") ([Text.Encoding]::Unicode) @($sec)
    'PASS policy 1: passwords and lockout, for the whole domain'

    $g = Get-Policy "$company - Domain controllers" 'Safer sign-in, less old technology, and a log of important events' "OU=Domain Controllers,$dn"
    $p = 'HKLM\SOFTWARE\Policies\Microsoft\Windows'
    foreach ($r in @(@("$p\PowerShell\ScriptBlockLogging", 'EnableScriptBlockLogging', 1), @("$p NT\DNSClient", 'EnableMulticast', 0), @("$p\EventLog\Security", 'MaxSize', 262144))) {
        $now = Get-GPRegistryValue -Guid $g.Id -Domain $dns -Key $r[0] -ValueName $r[1] -ErrorAction SilentlyContinue
        if ($null -eq $now -or $now.Value -ne $r[2]) { [void](Set-GPRegistryValue -Guid $g.Id -Domain $dns -Key $r[0] -ValueName $r[1] -Type DWord -Value $r[2]) }
    }
    $lsa = 'MACHINE\System\CurrentControlSet\Control\Lsa'; $srv = 'MACHINE\System\CurrentControlSet\Services'
    $values = @("$lsa\LmCompatibilityLevel=4,5", "$lsa\NoLMHash=4,1", "$lsa\RestrictAnonymousSAM=4,1", "$lsa\SCENoApplyLegacyAuditPolicy=4,1", "$lsa\MSV1_0\AuditReceivingNTLMTraffic=4,2",
        "$srv\Netlogon\Parameters\AuditNTLMInDomain=4,7", "$srv\LanManServer\Parameters\RequireSecuritySignature=4,1", "$srv\LanmanWorkstation\Parameters\RequireSecuritySignature=4,1",
        "$srv\NTDS\Parameters\LdapEnforceChannelBinding=4,2")
    Set-PolicyFile $g $inf ($head + "[Registry Values]`r`n" + ($values -join "`r`n") + "`r`n[Service General Setting]`r`n`"Spooler`",4,`"`"`r`n") ([Text.Encoding]::Unicode) @($sec)
    $csv = "Machine Name,Policy Target,Subcategory,Subcategory GUID,Inclusion Setting,Exclusion Setting,Setting Value`r`n"
    foreach ($c in $checks) { $csv += ",System,Audit $($c[1]),{$($c[0].ToLower())$($tail.ToLower()),$($word[$c[2]]),,$($c[2])`r`n" }
    Set-PolicyFile $g 'Machine\Microsoft\Windows NT\Audit\audit.csv' $csv ([Text.Encoding]::ASCII) @($sec, $aud, $log)
    'PASS policy 2: domain controllers'

    # only AES: never before every account that is in use has modern keys
    $born = (Get-ADObject $dn -Properties whenCreated).whenCreated
    $old = @(Get-ADUser -Filter 'Enabled -eq $true' -Properties PasswordLastSet | Where-Object { $_.PasswordLastSet -lt $born } | ForEach-Object SamAccountName)
    $rc4 = @(Get-ADObject -LDAPFilter '(&(msDS-SupportedEncryptionTypes:1.2.840.113556.1.4.804:=7)(!(objectClass=computer)))' -Properties 'msDS-SupportedEncryptionTypes' | ForEach-Object Name)
    $aes = -not $old.Count -and -not $rc4.Count
    if ($aes) {
        $g = Get-Policy "$company - Only AES for Kerberos" 'Switches off the old RC4 and DES encryption for sign-in' $dn
        Set-PolicyFile $g $inf ($head + "[Registry Values]`r`nMACHINE\Software\Microsoft\Windows\CurrentVersion\Policies\System\Kerberos\Parameters\SupportedEncryptionTypes=4,2147483640`r`n") ([Text.Encoding]::Unicode) @($sec)
        [void](Set-GPLink -Guid $g.Id -Target $dn -Domain $dns -LinkEnabled Yes)
        'PASS policy 3: only AES for Kerberos, RC4 is off'
    }
    else { "FAIL RC4 stays on, because these accounts have no modern keys or ask for RC4: $(($old + $rc4) -join ', ')" }

    gpupdate.exe /target:computer /force /wait:300 | Out-Null
    foreach ($i in 1..12) { $w = Get-ADDefaultDomainPasswordPolicy; if ($w.MinPasswordLength -eq 14 -and $w.LockoutThreshold -eq 10) { break }; Start-Sleep 10 }
    Judge ($w.MinPasswordLength -eq 14 -and $w.ComplexityEnabled -and $w.PasswordHistoryCount -eq 24 -and -not $w.ReversibleEncryptionEnabled) 'passwords: at least 14 characters, not one of the last 24' "the password rules are not active (length $($w.MinPasswordLength))"
    Judge ($w.LockoutThreshold -eq 10 -and $w.LockoutDuration.TotalMinutes -eq 10) 'an account locks for 10 minutes after 10 wrong passwords' "the lockout is not active ($($w.LockoutThreshold))"
    $wrong = @()
    foreach ($v in $values) { $k, $x = $v -split '=4,'; $i = $k.LastIndexOf('\'); $now = (Get-ItemProperty ($k.Substring(0, $i) -replace '^MACHINE', 'HKLM:') -ErrorAction SilentlyContinue).($k.Substring($i + 1)); if ([string]$now -ne $x) { $wrong += $k.Substring($i + 1) } }
    Judge ($wrong.Count -eq 0) "all $($values.Count) sign-in and network settings are active" "not active: $($wrong -join ', ')"
    $rows = @(auditpol.exe /get /category:* /r | Where-Object { $_ } | ConvertFrom-Csv)
    $wrong = @(foreach ($c in $checks) { $r = $rows | Where-Object { $_.'Subcategory GUID' -like "{$($c[0])-*" } | Select-Object -First 1; if ($r.'Inclusion Setting' -ne $word[$c[2]]) { $c[1] } })
    Judge ($wrong.Count -eq 0) "Windows logs all $($checks.Count) kinds of important events" "not logged as asked: $($wrong -join ', ')"
    Judge ((Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging' -ErrorAction SilentlyContinue).EnableScriptBlockLogging -eq 1) 'PowerShell scripts are logged' 'PowerShell scripts are not logged'
    if ($aes) {
        $k = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System\Kerberos\Parameters' -ErrorAction SilentlyContinue).SupportedEncryptionTypes
        Judge ($k -eq 2147483640) 'Windows only accepts AES for Kerberos' "the AES setting is not active ($k)"
        $k = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\KDC' -ErrorAction SilentlyContinue).DefaultDomainSupportedEncTypes
        Judge ($null -eq $k -or ($k -band 7) -eq 0) 'no setting on this server brings RC4 back' "a setting on this server allows RC4 ($k)"
    }
    try {
        Add-Type -AssemblyName System.DirectoryServices.Protocols
        $c = New-Object System.DirectoryServices.Protocols.LdapConnection "dc01.${dns}:389"
        $c.AuthType = 'Basic'; $c.SessionOptions.ProtocolVersion = 3
        $c.Bind((New-Object Net.NetworkCredential "winlab-nobody@$dns", 'not-a-real-password'))
        'FAIL the directory accepts a password without encryption'
    }
    catch {
        $x = $_.Exception
        while ($x.InnerException) { $x = $x.InnerException }
        if ($x -is [System.DirectoryServices.Protocols.LdapException] -and $x.ErrorCode -eq 8) { 'PASS the directory refuses a password without encryption' }
        elseif ($x -is [System.DirectoryServices.Protocols.LdapException]) { "INFO the directory answered code $($x.ErrorCode) to an unencrypted login" }
        else { "INFO the unencrypted login could not be tried: $($x.Message -replace '\s+', ' ')" }
    }
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ') (line $($_.InvocationInfo.ScriptLineNumber))" }
'END'
