# Read only: is Windows itself as it should be?
$ErrorActionPreference = 'SilentlyContinue'
function Judge($ok, $yes, $no) { if ($ok) { "PASS $yes" } else { "FAIL $no" } }
function Opens($name, $port) { $c = New-Object Net.Sockets.TcpClient; try { $c.ConnectAsync($name, $port).Wait(4000) -and $c.Connected } catch { $false } finally { $c.Dispose() } }
$v = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
"INFO $((Get-CimInstance Win32_OperatingSystem).Caption), build $($v.CurrentBuild).$($v.UBR)"
Judge ($v.EditionID -eq 'ServerStandardEval') 'it is the evaluation edition' "it is another edition: $($v.EditionID)"
Judge (Confirm-SecureBootUEFI) 'Secure Boot is on' 'Secure Boot is off'
Judge ((Get-Tpm).TpmPresent) 'the security chip (TPM) is present' 'there is no TPM'
$d = @(Get-PnpDevice -PresentOnly | Where-Object { $_.Status -eq 'Error' -and $_.InstanceId -notlike 'ACPI\QEMU0002*' })
if ($d.Count) { "FAIL without a driver: $(($d.InstanceId -replace '&SUBSYS.*$', '') -join ', ')" } else { 'PASS all devices that matter have a driver' }
Judge (-not (Test-Path C:\Windows\Panther\unattend.xml)) 'no answer file with a password is left' 'an answer file is left in C:\Windows\Panther'
Judge (-not (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon').DefaultPassword) 'there is no automatic login' 'an automatic login is set'
Judge (Opens 'login.microsoftonline.com' 443) 'Microsoft sign-in can be reached' 'Microsoft sign-in cannot be reached'
Judge (-not (Opens 'github.com' 443)) 'other websites are closed' 'other websites are open'
$reach = @('@CLOSED@' -split ' ' | Where-Object { $_ } | Where-Object { $h, $p = $_ -split ':'; Opens $h ([int]$p) })
Judge ($reach.Count -eq 0) 'the other machines of the lab are closed' "Windows can reach $($reach.Count) address(es) that must be closed"
Judge ([Math]::Abs([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - @NOW@) -le 120) 'the clock is right' 'the clock is wrong'
'END'
