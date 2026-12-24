#Requires -Version 5.1
<#
.SYNOPSIS
    Runs PSScriptAnalyzer over the project sources (legacy/, design/ and dist/ excluded).

.DESCRIPTION
    Uses PSScriptAnalyzerSettings.psd1 from the repository root. Prints every
    finding and exits with code 1 when there is at least one Warning or Error.

.PARAMETER Path
    Repository root. Defaults to the parent of this script folder.

.EXAMPLE
    .\build\Invoke-AkariLint.ps1
#>
[CmdletBinding()]
param(
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Container })]
    [string]$Path
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# $PSScriptRoot is empty inside param() defaults under "powershell -File" (5.1)
if (-not $Path) { $Path = Split-Path -Parent $PSScriptRoot }

Import-Module PSScriptAnalyzer -ErrorAction Stop

$root = (Resolve-Path -LiteralPath $Path).ProviderPath.TrimEnd('\')
$settings = Join-Path $root 'PSScriptAnalyzerSettings.psd1'
$excluded = @('legacy', 'design', 'dist', '.git', 'TestResults')

$files = @(Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object {
    $rel = $_.FullName.Substring($root.Length).TrimStart('\')
    ($_.Extension -in '.ps1', '.psm1', '.psd1') -and ($excluded -notcontains (($rel -split '\\')[0]))
})

$findings = New-Object System.Collections.Generic.List[object]
foreach ($file in $files) {
    $result = @(Invoke-ScriptAnalyzer -Path $file.FullName -Settings $settings)
    foreach ($r in $result) { $findings.Add($r) }
}

if ($findings.Count -eq 0) {
    Write-Output ("PSScriptAnalyzer: 0 findings in {0} files" -f $files.Count)
    exit 0
}

foreach ($f in $findings) {
    $rel = $f.ScriptPath.Substring($root.Length).TrimStart('\')
    Write-Output ("{0}:{1} [{2}] {3}: {4}" -f $rel, $f.Line, $f.Severity, $f.RuleName, $f.Message)
}
Write-Output ("PSScriptAnalyzer: {0} finding(s)" -f $findings.Count)
exit 1
