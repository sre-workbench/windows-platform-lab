# Reads every filled in script with the parser of PowerShell, and then with PSScriptAnalyzer.
$bad = 0
$files = @(Get-ChildItem $env:CHECK -Recurse -Filter *.ps1)
foreach ($f in $files) {
    $errors = $null
    [void][Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errors)
    foreach ($e in $errors) { "$($f.Name):$($e.Extent.StartLineNumber) $($e.Message)"; $bad++ }
}
if (-not (Get-Module PSScriptAnalyzer)) { Import-Module PSScriptAnalyzer -ErrorAction Stop }
$skip = @(
    'PSAvoidUsingConvertToSecureStringWithPlainText'  # the passwords arrive through SSH as text, there is no other way in
    'PSAvoidUsingPlainTextForPassword'
    'PSAvoidInvokingEmptyMembers'                     # policies.ps1 reads a registry value by a name from a list
    'PSUseShouldProcessForStateChangingFunctions'     # small helpers inside one script
)
foreach ($r in @(Invoke-ScriptAnalyzer $env:CHECK -Recurse -Severity Error, Warning -ExcludeRule $skip)) { "$($r.ScriptName):$($r.Line) $($r.RuleName) $($r.Message)"; $bad++ }
"$($files.Count) scripts"
exit [int]($bad -gt 0)
