# Read only: can this server become a domain controller?
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'SilentlyContinue'
function Judge($ok, $yes, $no) { if ($ok) { "PASS $yes" } else { "FAIL $no" } }
foreach ($f in @('promote.ps1', 'structure.ps1')) {
    $bad = $null; $tokens = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile("C:\Windows\winlab\$f", [ref]$tokens, [ref]$bad)
    Judge ($bad.Count -eq 0 -and $tokens.Count -gt 50) "Windows finds no mistakes in $f" "Windows finds a mistake in ${f}: $($bad[0].Message)"
}
$os = Get-CimInstance Win32_ComputerSystem
if ($os.DomainRole -eq 5) { "INFO this is already a domain controller of $($os.Domain)"; "DC $($os.Domain)"; 'END'; exit }
Judge ($os.DomainRole -eq 2) 'Windows is in no domain yet' "Windows has an unexpected role ($($os.DomainRole))"
Judge (-not (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')) 'no restart is waiting' 'a restart is still waiting'
$free = [math]::Round((Get-PSDrive C).Free / 1073741824)
Judge ($free -ge 15) "enough space on the disk ($free GB free)" "not enough space on the disk ($free GB)"
Judge ((Get-WindowsFeature AD-Domain-Services).InstallState -in @('Available', 'Installed')) 'the domain role can be installed without internet' 'the domain role cannot be installed without internet'
$ip = @(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -eq '@ADDRESS@' })
Judge ($ip.Count -eq 1 -and $ip[0].PrefixOrigin -eq 'Manual') 'the network address is fixed' 'the network address is not fixed'
Judge ($null -ne (Resolve-DnsName login.microsoftonline.com -Server '@GATEWAY@' -Type A)) 'names are looked up by the firewall' 'the firewall does not look up names'
'END'
