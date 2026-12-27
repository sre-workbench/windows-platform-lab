# Installs the Azure Arc agent and locks it before it is connected. Runs as SYSTEM. @HASH@ is filled in by the laptop.
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$msi = 'C:\Windows\winlab\arc.msi'
$log = 'C:\Windows\winlab\arc-msi.txt'
$az = "$env:ProgramFiles\AzureConnectedMachineAgent\azcmagent.exe"
function Agent {
    $ErrorActionPreference = 'Continue'
    & $az @args 2>&1 | ForEach-Object { "$_" }
}
try {
    $inf = @(Get-ChildItem C:\Windows\SYSVOL\domain\Policies -Recurse -Filter GptTmpl.inf | Select-String 'SeServiceLogonRight' | Where-Object { $_.Line -notmatch 'S-1-5-80-0(\D|$)' })
    if ($inf.Count) { throw 'a policy of the domain decides which services may start, the agent would stop working later. Nothing was installed' }
    'PASS no policy of the domain stops the agent'
    if (-not (Test-Path $az)) {
        if ((Get-FileHash $msi).Hash -ne '@HASH@') { throw 'the installer did not arrive complete, it is not used' }
        $s = Get-AuthenticodeSignature $msi
        if ([string]$s.Status -ne 'Valid' -or $s.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { throw "the installer is not signed by Microsoft ($($s.Status)), it is not used" }
        'PASS the installer is complete and signed by Microsoft'
        $p = Start-Process msiexec.exe -ArgumentList "/i $msi /qn /norestart /l*v $log" -Wait -PassThru
        if ($p.ExitCode -notin 0, 3010) {
            Get-Content $log -ErrorAction SilentlyContinue | Where-Object { $_ -match 'Error \d{4}|failed to start' } | Select-Object -First 4 | ForEach-Object { "INFO $_" }
            throw "the installation stopped with number $($p.ExitCode)"
        }
        if (-not (Test-Path $az)) { throw 'the agent was not found after the installation' }
        'PASS the agent is installed'
    }
    else { 'PASS the agent is installed already' }
    foreach ($i in 1..24) { if ([string](Get-Service himds).Status -eq 'Running') { break }; Start-Sleep 5 }
    if ([string](Get-Service himds).Status -eq 'Running') { 'PASS the service of the agent runs' } else { throw 'the service of the agent does not start' }
    foreach ($x in @('incomingconnections.enabled', 'guestconfiguration.enabled', 'extensions.enabled')) {
        $o = Agent config set $x false
        $n = (Agent config get $x) -join ' '
        if ($n -notmatch '\bfalse\b') { "INFO $x : $(($o + $n) -join ' ')"; throw 'the agent could not be locked, so it is not connected' }
    }
    'PASS locked before the connection: no remote access, no changes from Azure, no extensions'
    'READY'
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
'END'
