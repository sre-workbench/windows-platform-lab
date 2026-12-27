# Installs new virus definitions from a file. Only when the file is really signed by Microsoft.
param([string]$Hash)
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$f = 'C:\Windows\winlab\mpam-fe.exe'
try {
    if ((Get-FileHash $f).Hash -ne $Hash) { throw 'the file did not arrive complete, it is not used' }
    $s = Get-AuthenticodeSignature $f
    if ([string]$s.Status -ne 'Valid' -or $s.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { throw "the file is not signed by Microsoft ($($s.Status)), it is not used" }
    'PASS the file is complete and signed by Microsoft'
    $old = (Get-MpComputerStatus).AntivirusSignatureVersion
    $p = Start-Process $f -Wait -PassThru
    foreach ($i in 1..12) { $m = Get-MpComputerStatus; if ($m.AntivirusSignatureVersion -ne $old) { break }; Start-Sleep 5 }
    if ($m.AntivirusSignatureVersion -eq $old) { "INFO the version stayed $($old -replace '\.', '-') (result $($p.ExitCode))" } else { "INFO from version $($old -replace '\.', '-') to $($m.AntivirusSignatureVersion -replace '\.', '-')" }
    if ($m.RealTimeProtectionEnabled -and $m.AntivirusSignatureAge -le 2) { "PASS the virus scanner is on, its definitions are $($m.AntivirusSignatureAge) days old" } else { "FAIL the virus scanner is off or its definitions are $($m.AntivirusSignatureAge) days old" }
}
catch { "FAIL $($_.Exception.Message -replace '\s+', ' ')" }
'END'
