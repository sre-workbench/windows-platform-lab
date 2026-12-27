# Runs once as SYSTEM at the end of the Windows installation. Results go to C:\winlab\result.txt.
$ErrorActionPreference = 'Stop'
$result = 'C:\winlab\result.txt'
function Step($name, [scriptblock]$do) {
    try { & $do | Out-Null; "PASS $name" | Add-Content $result }
    catch { "FAIL ${name}: $($_.Exception.Message -replace '\s+', ' ')" | Add-Content $result }
}
function Set-Policy($path, $name, $value) {
    if (-not (Test-Path $path)) { New-Item $path -Force | Out-Null }
    New-ItemProperty $path -Name $name -Value $value -PropertyType DWord -Force | Out-Null
}
Set-Content $result "START $(Get-Date -Format s)"

Step 'drivers' {
    pnputil.exe /add-driver C:\winlab\drivers\*.inf /subdirs /install
    if ($LASTEXITCODE -notin 0, 259, 3010) { throw "pnputil $LASTEXITCODE" }
}
Step 'guest agent' {
    $p = Start-Process msiexec.exe -ArgumentList '/i C:\winlab\qemu-ga-x86_64.msi /qn /norestart' -Wait -PassThru
    if ($p.ExitCode -notin 0, 3010) { throw "msiexec $($p.ExitCode)" }
}
Step 'network address' {
    $card = $null
    foreach ($i in 1..30) { $card = Get-NetAdapter -Physical | Where-Object Status -eq 'Up' | Select-Object -First 1; if ($card) { break }; Start-Sleep 2 }
    if (-not $card) { throw 'no network card' }
    Set-NetIPInterface -InterfaceIndex $card.ifIndex -AddressFamily IPv4 -Dhcp Disabled
    Get-NetIPAddress -InterfaceIndex $card.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Remove-NetIPAddress -Confirm:$false
    New-NetIPAddress -InterfaceIndex $card.ifIndex -IPAddress '@ADDRESS@' -PrefixLength @PREFIX@ -DefaultGateway '@GATEWAY@'
    Set-DnsClientServerAddress -InterfaceIndex $card.ifIndex -ServerAddresses '@GATEWAY@'
}
Step 'SSH with a key only' {
    Set-Service sshd -StartupType Automatic
    Start-Service sshd
    foreach ($i in 1..15) { if (Test-Path C:\ProgramData\ssh\sshd_config) { break }; Start-Sleep 1 }
    $keys = 'C:\ProgramData\ssh\administrators_authorized_keys'
    Copy-Item C:\winlab\key.pub $keys -Force
    icacls.exe $keys /inheritance:r /grant '*S-1-5-32-544:F' /grant '*S-1-5-18:F'
    if ($LASTEXITCODE -ne 0) { throw 'icacls' }
    $config = 'C:\ProgramData\ssh\sshd_config'
    $first = "# winlab: the first value counts, so these lines stand on top`r`nPasswordAuthentication no`r`nKbdInteractiveAuthentication no`r`nPubkeyAuthentication yes`r`n"
    [IO.File]::WriteAllText($config, $first + [IO.File]::ReadAllText($config))
    & C:\Windows\System32\OpenSSH\sshd.exe -t
    if ($LASTEXITCODE -ne 0) { throw 'sshd does not accept its settings' }
    if (-not (Test-Path HKLM:\SOFTWARE\OpenSSH)) { New-Item HKLM:\SOFTWARE\OpenSSH -Force | Out-Null }
    New-ItemProperty HKLM:\SOFTWARE\OpenSSH -Name DefaultShell -Value C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -PropertyType String -Force
    Restart-Service sshd
    Set-NetFirewallRule -Name OpenSSH-Server-In-TCP -Enabled True -Profile Any
}
Step 'privacy' {
    Set-Policy 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' AllowTelemetry 0
    Set-Policy 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OOBE' DisablePrivacyExperience 1
    Set-Policy 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting' Disabled 1
    Set-Policy 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' DisableWindowsConsumerFeatures 1
}
Step 'updates only by hand' {
    Set-Policy 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' NoAutoUpdate 1
}
Step 'closed by default' {
    Set-Policy 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' fDenyTSConnections 1
    Set-Policy 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' EnableMulticast 0
    Set-NetFirewallProfile -All -Enabled True -DefaultInboundAction Block
}
Step 'no installation passwords left' {
    foreach ($f in 'C:\Windows\Panther\unattend.xml', 'C:\Windows\Panther\Unattend\unattend.xml', 'C:\Windows\Panther\unattend-original.xml', 'C:\Windows\System32\Sysprep\unattend.xml') { if (Test-Path $f) { Remove-Item $f -Force } }
}
Add-Content $result "END $(Get-Date -Format s)"
