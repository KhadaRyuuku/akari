#Requires -Version 5.1
<#
.SYNOPSIS
    Runs the Pester 5 test suite, optionally with code coverage of src/core.

.DESCRIPTION
    Always imports Pester 5.7.1 (see DECISIONS.md D-002). With -Coverage the
    run fails when the line coverage of src/core is below -MinimumCoverage.
    Results go to TestResults/ (ignored by git).

.PARAMETER Path
    Test folder or file. Defaults to tests/.

.PARAMETER Coverage
    Measure code coverage of src/core/*.ps1.

.PARAMETER MinimumCoverage
    Minimum percentage required when -Coverage is used. Default 80.

.EXAMPLE
    .\build\Invoke-AkariTests.ps1 -Coverage
#>
[CmdletBinding()]
param(
    [string]$Path,

    [switch]$Coverage,

    [ValidateRange(0, 100)]
    [int]$MinimumCoverage = 80
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
if (-not $Path) { $Path = Join-Path $root 'tests' }

# Re-importing Pester 5 in the same session breaks its Should operators, so
# only import when the right version is not loaded yet.
$loaded = @(Get-Module Pester)
if ($loaded.Count -gt 0 -and ($loaded | Where-Object { $_.Version -ne [version]'5.7.1' })) {
    throw 'Another Pester version is loaded in this session. Run the tests in a new powershell.exe process.'
}
if ($loaded.Count -eq 0) { Import-Module Pester -RequiredVersion 5.7.1 -ErrorAction Stop }

$outDir = Join-Path $root 'TestResults'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$config = New-PesterConfiguration
$config.Run.Path = $Path
$config.Run.PassThru = $true
$config.Output.Verbosity = 'Normal'
$config.TestResult.Enabled = $true
$config.TestResult.OutputPath = Join-Path $outDir 'testResults.xml'

if ($Coverage) {
    $config.CodeCoverage.Enabled = $true
    # Tracing instead of one breakpoint per command: same coverage, a fraction of the time
    $config.CodeCoverage.UseBreakpoints = $false
    $config.CodeCoverage.Path = @(Get-ChildItem -LiteralPath (Join-Path $root 'src\core') -Filter '*.ps1' | ForEach-Object { $_.FullName })
    $config.CodeCoverage.OutputPath = Join-Path $outDir 'coverage.xml'
    $config.CodeCoverage.CoveragePercentTarget = $MinimumCoverage
}

$result = Invoke-Pester -Configuration $config

$failed = $result.FailedCount + $result.FailedBlocksCount + $result.FailedContainersCount
if ($failed -gt 0) {
    Write-Output "Pester: $failed failure(s)"
    exit 1
}

if ($Coverage) {
    $pct = [math]::Round($result.CodeCoverage.CoveragePercent, 2)
    Write-Output "Coverage of src/core: $pct% (minimum $MinimumCoverage%)"
    if ($pct -lt $MinimumCoverage) { exit 1 }
}
exit 0
