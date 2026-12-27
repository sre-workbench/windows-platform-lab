# Writes the temporary sign-in to a file that only SYSTEM and administrators can read. It comes in through SSH.
param([string]$Text)
$ErrorActionPreference = 'Stop'
$f = 'C:\Windows\winlab\arc.json'
try {
    if ($Text.Length -lt 60) { throw 'empty' }
    [void](New-Item $f -ItemType File -Force)
    icacls.exe $f /inheritance:r /grant '*S-1-5-18:F' '*S-1-5-32-544:F' | Out-Null
    if ($LASTEXITCODE) { throw 'rights' }
    Set-Content $f $Text -NoNewline -Encoding Ascii
    'SAVED'
}
catch { Remove-Item $f -Force -ErrorAction SilentlyContinue; 'NO' }
