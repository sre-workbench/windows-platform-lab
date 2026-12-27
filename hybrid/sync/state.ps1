# Read only: is the sync agent signed in and connected, and are its rights normal? Runs as SYSTEM.
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
function Judge([bool]$Good, [string]$Yes, [string]$No) { if ($Good) { "PASS $Yes" } else { "FAIL $No" } }
try {
    $s = Get-CimInstance Win32_Service -Filter "Name = 'AADConnectProvisioningAgent'"
    Judge ($s.State -eq 'Running') 'the sync agent runs' 'the sync agent does not run'
    Judge ($s.StartName -like '*provAgentgMSA$*') 'it runs with its own account' "it runs as $($s.StartName), so the sign-in was not completed"
    $a = Get-ADServiceAccount provAgentgMSA -Properties MemberOf, KerberosEncryptionType
    # The agent puts its account in Performance Log Users. That is normal and gives no control over the domain.
    $more = @($a.MemberOf | ForEach-Object { ($_ -split ',')[0] -replace '^CN=' } | Where-Object { $_ -ne 'Performance Log Users' })
    Judge (-not $more.Count) 'its account is in no administrator group' "its account is also a member of: $($more -join ', ')"
    Judge ([string]$a.KerberosEncryptionType -notmatch 'RC4|DES') 'its account uses only modern keys' 'its account also allows old keys'
    $u = Get-Service | Where-Object { $_.DisplayName -like '*Connect*Updater*' -or $_.Name -like '*AgentUpdater*' } | Select-Object -First 1
    "INFO updater of the agent: $(if ($u) { $u.Status } else { 'not there' })"
    $e = @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = (Get-Date).AddMinutes(-15); Level = 1, 2 } -ErrorAction SilentlyContinue | Where-Object ProviderName -Match 'AADConnect|Provisioning')
    "INFO errors of the agent in the last 15 minutes: $($e.Count)"
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
'END'
