# Read only: is the domain healthy and still locked down?
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'SilentlyContinue'
$WarningPreference = 'SilentlyContinue'
function Judge($ok, $yes, $no) { if ($ok) { "PASS $yes" } else { "FAIL $no" } }
$d = Get-ADDomain; $f = Get-ADForest; $dn = $d.DistinguishedName
Judge ((Get-CimInstance Win32_ComputerSystem).DomainRole -eq 5) "DC01 leads the domain $($d.DNSRoot)" 'DC01 is not a domain controller'
Judge ([string]$d.DomainMode -eq 'Windows2025Domain' -and [string]$f.ForestMode -eq 'Windows2025Forest') 'the domain has the level of Windows Server 2025' "the level is $($d.DomainMode) and $($f.ForestMode)"
foreach ($s in @('NTDS', 'DNS', 'Kdc', 'Netlogon', 'DFSR', 'ADWS')) { if ((Get-Service $s).Status -ne 'Running') { "FAIL the service $s does not run" } }
$shares = @(Get-SmbShare | Where-Object Name -in @('SYSVOL', 'NETLOGON'))
Judge ($shares.Count -eq 2) 'the shared folders for policies are there' 'the shared folders for policies are missing'
Judge ([string](Get-NetConnectionProfile | Select-Object -First 1).NetworkCategory -eq 'DomainAuthenticated') 'the Windows firewall uses its domain profile' 'the Windows firewall does not use its domain profile'
Judge (@(Get-NetFirewallProfile | Where-Object { [string]$_.Enabled -ne 'True' }).Count -eq 0) 'the Windows firewall is on' 'the Windows firewall is off'
Judge ($null -ne (Resolve-DnsName "_ldap._tcp.dc._msdcs.$($d.DNSRoot)" -Type SRV)) 'the domain can be found with DNS' 'the domain cannot be found with DNS'
$fw = @((Get-DnsServerForwarder).IPAddress | ForEach-Object { [string]$_ })
Judge ($fw.Count -eq 1 -and $fw[0] -eq '@GATEWAY@') 'DNS only asks the firewall' 'DNS asks other servers'
# the checks of Microsoft: first as this user, and what does not pass also as SYSTEM, because a login with a key has no password for the network
$names = @('Connectivity', 'Advertising', 'Services', 'NetLogons', 'KnowsOfRoleHolders', 'MachineAccount', 'SysVolCheck')
$text = ($names | ForEach-Object { dcdiag.exe /test:$_ }) -join "`n"
$left = @($names | Where-Object { $text -notmatch "passed test\s+$_" })
if ($left.Count) {
    $file = 'C:\Windows\Temp\winlab-dcdiag.txt'
    $list = ($left | ForEach-Object { "dcdiag.exe /test:$_" }) -join ' & '
    $act = New-ScheduledTaskAction -Execute cmd.exe -Argument "/c ($list) > $file 2>&1"
    [void](Register-ScheduledTask winlab-dcdiag -Action $act -User SYSTEM -RunLevel Highest -Force)
    Start-ScheduledTask winlab-dcdiag
    foreach ($i in 1..30) { Start-Sleep 5; if ([string](Get-ScheduledTask winlab-dcdiag).State -ne 'Running') { break } }
    $text = (Get-Content $file) -join "`n"
    Unregister-ScheduledTask winlab-dcdiag -Confirm:$false; Remove-Item $file -Force
    $left = @($left | Where-Object { $text -notmatch "passed test\s+$_" })
}
if ($left.Count) {
    "FAIL Microsoft checks that did not pass: $($left -join ', ')"
    $text -split "`n" | Where-Object { $_ -match 'error|fail|warning|not |could|skipping' } | Select-Object -Unique -First 8 | ForEach-Object { "INFO dcdiag: $($_.Trim())" }
}
else { "PASS all $($names.Count) Microsoft checks (dcdiag) pass" }
Judge ((Get-ADObject $dn -Properties 'ms-DS-MachineAccountQuota').'ms-DS-MachineAccountQuota' -eq 0) 'normal users cannot add computers' 'normal users can add computers'
Judge (@((Get-ADOptionalFeature 'Recycle Bin Feature').EnabledScopes).Count -gt 0) 'the recycle bin is on' 'the recycle bin is off'
Judge (-not (Get-SmbServerConfiguration).EnableSMB1Protocol) 'the old file protocol SMB1 is off' 'the old file protocol SMB1 is on'
Judge ([string](Get-Service Spooler).Status -eq 'Stopped') 'the print service is off' 'the print service runs'
$schema = (Get-ADRootDSE).schemaNamingContext
$dmsa = [guid](Get-ADObject -SearchBase $schema -LDAPFilter '(lDAPDisplayName=msDS-DelegatedManagedServiceAccount)' -Properties schemaIDGUID).schemaIDGUID
$sid = $d.DomainSID.Value
$admins = @('S-1-5-18', 'S-1-5-32-544', "$sid-512", "$sid-519")
$units = @(Get-ADOrganizationalUnit -Filter * | ForEach-Object DistinguishedName) + @("CN=Users,$dn", "CN=Computers,$dn", "CN=Managed Service Accounts,$dn", $dn)
$risk = @(); $read = 0
foreach ($u in $units) {
    $acl = Get-Acl "AD:\$u"; if ($acl) { $read++ }
    foreach ($a in $acl.Access) {
        if ([string]$a.AccessControlType -ne 'Allow') { continue }
        $r = [string]$a.ActiveDirectoryRights
        $all = $a.ObjectType -eq [guid]::Empty
        $own = $r -match 'GenericAll' -and $all -or $r -match 'WriteDacl|WriteOwner'
        $make = $r -match 'CreateChild' -and ($all -or $a.ObjectType -eq $dmsa)
        if (-not ($own -or $make)) { continue }
        try { $who = $a.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } catch { $who = [string]$a.IdentityReference }
        if ($who -notin $admins) { $risk += "$($a.IdentityReference) on $(($u -split ',')[0])" }
    }
}
if ($read -ne $units.Count -or $dmsa -eq [guid]::Empty) { 'FAIL the rights on the folders could not be read' }
elseif ($risk.Count) { "FAIL more than administrators can create service accounts (BadSuccessor): $(($risk | Select-Object -Unique) -join '; ')" }
else { "PASS only administrators can create service accounts in all $read folders (BadSuccessor)" }
$source = ([string](w32tm.exe /query /source)).Trim()
Judge ($source -like '*time.windows.com*') 'the domain gets its time from the time server of Microsoft' "the domain gets its time from: $source"
'END'
