# Fills the new domain. Can run again: what exists already is left alone.
param([string]$Company)
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$WarningPreference = 'SilentlyContinue'
function Step($name, [scriptblock]$do) {
    try { $x = & $do; if ($x) { "PASS $name ($($x | Select-Object -Last 1))" } else { "PASS $name" } }
    catch { "FAIL ${name}: $($_.Exception.Message -replace '\s+', ' ')" }
}
function Add-Unit($name, $path, $text) {
    if (-not (Get-ADOrganizationalUnit -Filter "Name -eq '$name'" -SearchBase $path -SearchScope OneLevel)) {
        New-ADOrganizationalUnit -Name $name -Path $path -Description $text -ProtectedFromAccidentalDeletion $true
    }
}
$ready = $false
foreach ($i in 1..60) { try { $d = Get-ADDomain; $ready = $true; break } catch { Start-Sleep 10 } }
if (-not $ready) { 'FAIL the domain does not answer 10 minutes after the restart'; 'END'; exit }
$dn = $d.DistinguishedName; $top = "OU=$Company,$dn"
foreach ($i in 1..60) { if (@(Get-SmbShare | Where-Object Name -in @('SYSVOL', 'NETLOGON')).Count -eq 2) { break }; Start-Sleep 10 }
"PASS the domain answers: $($d.DNSRoot), short name $($d.NetBIOSName)"

Step 'DNS sends other names only to the firewall' {
    Set-DnsServerForwarder -IPAddress '@GATEWAY@' -UseRootHint $false
    $card = Get-NetAdapter -Physical | Where-Object Status -eq 'Up' | Select-Object -First 1
    Set-DnsClientServerAddress -InterfaceIndex $card.ifIndex -ServerAddresses '@ADDRESS@', '127.0.0.1'
}
Step 'the newest level: Windows Server 2025' {
    if ([string](Get-ADDomain).DomainMode -ne 'Windows2025Domain') { Set-ADDomainMode -Identity $d.DNSRoot -DomainMode Windows2025Domain -Confirm:$false }
    if ([string](Get-ADForest).ForestMode -ne 'Windows2025Forest') { Set-ADForestMode -Identity $d.Forest -ForestMode Windows2025Forest -Confirm:$false }
}
Step 'the recycle bin for deleted accounts is on' {
    $b = Get-ADOptionalFeature 'Recycle Bin Feature'
    if (-not $b.EnabledScopes.Count) { Enable-ADOptionalFeature 'Recycle Bin Feature' -Scope ForestOrConfigurationSet -Target $d.Forest -Confirm:$false }
}
Step 'normal users cannot add computers to the domain' {
    Set-ADDomain -Identity $d.DNSRoot -Replace @{ 'ms-DS-MachineAccountQuota' = 0 }
}
Step 'the print service is off' {
    Set-Service Spooler -StartupType Disabled; Stop-Service Spooler -Force
}
Step 'the folders (organizational units)' {
    Add-Unit $Company $dn 'Made-up company, only for this lab'
    Add-Unit 'Staff' $top 'People, the only folder that will go to Entra'
    Add-Unit 'Groups' $top 'Teams and access'
    Add-Unit 'Computers' $top 'Workstations'
    Add-Unit 'Servers' $top 'Servers, not domain controllers'
    Add-Unit 'Service accounts' $top 'Accounts for programs'
    Add-Unit 'Admins' $top 'Administrators, never go to Entra'
    Add-Unit 'Left the company' $top 'Switched off accounts'
}
Step 'new computers and users land in the right folder' {
    redircmp.exe "OU=Computers,$top" | Out-Null; if ($LASTEXITCODE -ne 0) { throw 'redircmp' }
    redirusr.exe "OU=Staff,$top" | Out-Null; if ($LASTEXITCODE -ne 0) { throw 'redirusr' }
}
Step 'the groups' {
    foreach ($g in @('Finance', 'Sales', 'Operations', 'HR', 'IT')) {
        if (-not (Get-ADGroup -Filter "Name -eq 'Team $g'")) { New-ADGroup -Name "Team $g" -GroupScope Global -GroupCategory Security -Path "OU=Groups,$top" -Description "Everyone in $g" }
    }
    foreach ($g in @('Finance', 'Operations', 'HR')) {
        foreach ($r in @('read', 'write')) {
            if (-not (Get-ADGroup -Filter "Name -eq 'Files $g $r'")) { New-ADGroup -Name "Files $g $r" -GroupScope DomainLocal -GroupCategory Security -Path "OU=Groups,$top" -Description "May $r the files of $g" }
        }
        $has = @(Get-ADGroupMember "Files $g write" | Where-Object Name -eq "Team $g")
        if (-not $has.Count) { Add-ADGroupMember "Files $g write" -Members (Get-ADGroup -Filter "Name -eq 'Team $g'") }
    }
}
Step 'the made-up people' {
    $people = @'
Anna;Bakker;Finance;Finance lead
Omar;Haddad;Finance;Bookkeeper
Lotte;Smit;Finance;Bookkeeper
Priya;Nair;Finance;Controller
Daan;Visser;Sales;Sales lead
Elena;Rossi;Sales;Account manager
Jonas;Weber;Sales;Account manager
Fatima;Amrani;Sales;Account manager
Bram;Mulder;Sales;Customer support
Sofia;Costa;Sales;Customer support
Willem;Dekker;Operations;Operations lead
Mei;Chen;Operations;Planner
Tomasz;Nowak;Operations;Planner
Eva;Jansen;Operations;Planner
Yusuf;Demir;Operations;Warehouse
Noor;Peters;Operations;Warehouse
Lucas;Martin;Operations;Warehouse
Ines;Garcia;Operations;Warehouse
Kofi;Mensah;Operations;Driver
Pieter;Vos;Operations;Driver
Sanne;Kok;HR;HR lead
Marie;Dubois;HR;Recruiter
Finn;Larsen;IT;IT lead
Leila;Karim;IT;System administrator
Hugo;Meijer;IT;Service desk
'@ -split '\r?\n' | Where-Object { $_ }
    $random = [Security.Cryptography.RandomNumberGenerator]::Create()
    foreach ($p in $people) {
        $first, $last, $team, $job = $p -split ';'
        $id = "$first.$last".ToLower()
        if (Get-ADUser -Filter "SamAccountName -eq '$id'") { continue }
        $bytes = New-Object byte[] 24; $random.GetBytes($bytes)
        $secret = ConvertTo-SecureString ('Aa1-' + ([BitConverter]::ToString($bytes) -replace '-', '')) -AsPlainText -Force
        $o = @{
            Name = "$first $last"; GivenName = $first; Surname = $last; DisplayName = "$first $last"; SamAccountName = $id
            UserPrincipalName = "$id@$($d.DNSRoot)"; EmailAddress = "$id@$($d.DNSRoot)"; Department = $team; Title = $job; Company = $Company
            Description = 'Made-up person'; Path = "OU=Staff,$top"; AccountPassword = $secret; Enabled = $true
        }
        New-ADUser @o
        Add-ADGroupMember "Team $team" -Members $id
    }
    $n = @(Get-ADUser -Filter * -SearchBase "OU=Staff,$top").Count
    if ($n -ne 25) { throw "$n people instead of 25" }
    '25, random passwords that nobody knows'
}
'END'
