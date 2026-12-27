# Takes the Azure Arc agent off the server again. Runs as SYSTEM.
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$az = "$env:ProgramFiles\AzureConnectedMachineAgent\azcmagent.exe"
try {
    if (Test-Path $az) {
        $ErrorActionPreference = 'Continue'; & $az disconnect --force-local-only 2>&1 | Out-Null; $ErrorActionPreference = 'Stop'
        $p = Get-ChildItem HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall | ForEach-Object { Get-ItemProperty $_.PSPath } | Where-Object DisplayName -like 'Azure Connected Machine Agent*' | Select-Object -First 1
        if (-not $p) { throw 'the agent was not found in the list of programs' }
        $r = Start-Process msiexec.exe -ArgumentList "/x $($p.PSChildName) /qn /norestart" -Wait -PassThru
        if ($r.ExitCode -notin 0, 1605, 3010) { throw "removing stopped with number $($r.ExitCode)" }
    }
    if (Test-Path $az) { throw 'the agent is still there' }
    'PASS the agent is removed from Windows'
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
'END'
