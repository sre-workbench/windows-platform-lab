# Gives everyone in Staff a sign-in name that Entra knows. The old internal name does not work there. Runs as SYSTEM. @NEW@ is filled in by the laptop.
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$new = '@NEW@'
try {
    $d = Get-ADDomain
    if ($new -eq 'internal') { $new = $d.DNSRoot }
    elseif ($new -notmatch '^[a-z0-9-]+\.onmicrosoft\.com$') { throw 'the new name is not what I expect, nothing was changed' }
    $ou = [string](Get-ADOrganizationalUnit -Filter "Name -eq 'Staff'").DistinguishedName
    $all = @(Get-ADUser -Filter * -SearchBase $ou)
    if ($all.Count -ne 25) { throw "there are $($all.Count) people in Staff, expected 25. Nothing was changed" }
    'PASS 25 people found in Staff'
    if ($new -ne $d.DNSRoot -and @((Get-ADForest).UPNSuffixes) -notcontains $new) {
        Set-ADForest -Identity $d.Forest -UPNSuffixes @{ Add = $new }
        if (@((Get-ADForest).UPNSuffixes) -notcontains $new) { throw 'the domain does not accept the new ending. Nobody was changed' }
    }
    'PASS the domain knows the new ending'
    foreach ($u in $all) {
        $name = "$($u.SamAccountName)@$new"
        if ($u.UserPrincipalName -ne $name) { Set-ADUser -Identity $u.DistinguishedName -UserPrincipalName $name }
    }
    $left = @(Get-ADUser -Filter * -SearchBase $ou | Where-Object { $_.UserPrincipalName -ne "$($_.SamAccountName)@$new" })
    if ($left.Count) { throw "$($left.Count) people still have the old name" }
    'PASS all 25 people have the new name in the domain'
    if (@(Get-ADUser -Filter * | Where-Object { $_.DistinguishedName -notlike "*,$ou" -and $_.UserPrincipalName -like "*@$new" }).Count -and $new -ne $d.DNSRoot) { 'FAIL someone outside Staff has the new name too' } else { 'PASS nobody outside Staff was changed' }
    'READY'
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
'END'
