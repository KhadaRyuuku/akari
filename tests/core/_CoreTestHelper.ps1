#Requires -Version 5.1
# Shared setup of the tests/core suite. Dot-source it inside BeforeAll.
# Safety (CLAUDE.md): the tests never write to HKLM, never create restore points and never change
# services; registry tests use only HKCU:\Software\AkariTest (created and deleted by the tests).

$script:RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
# The modules main.ps1 gives to the workers, in its order: with fewer, a name defined twice goes unseen
$mainAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:RepoRoot 'src\main.ps1'), [ref]$null, [ref]$null)
$coreList = $mainAst.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$coreModules' }, $true)
$script:CoreFiles = @($coreList.Right.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object { $_.Value } |
        Where-Object { $_ -ne 'Backdrop' } | ForEach-Object { Join-Path $script:RepoRoot ('src\core\' + $_ + '.ps1') })
if ($script:CoreFiles.Count -lt 12) { throw 'src\main.ps1: the $coreModules list was not found' }
foreach ($coreFile in $script:CoreFiles) { . $coreFile }

$script:TestKey = 'HKCU:\Software\AkariTest'

function Initialize-TestCore {
    # Fresh app/data roots in TestDrive, runtime, log and pt-BR texts
    param([switch]$DryRun, [string]$Language = 'pt-BR')
    $script:TestApp = Join-Path $TestDrive ('app_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $script:TestData = Join-Path $script:TestApp 'data'
    foreach ($d in @('config', 'assets\tweaks', 'assets\scripts', 'assets\nvidia', 'i18n')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $script:TestApp $d))
    }
    Copy-Item -Path (Join-Path $script:RepoRoot 'i18n\*.json') -Destination (Join-Path $script:TestApp 'i18n')
    foreach ($v in @('AkariSettingCache', 'AkariManifestCache', 'AkariSessionCache', 'AkariI18nState', 'AkariRegFileCache')) {
        Remove-Variable -Name $v -Scope Script -ErrorAction SilentlyContinue
    }
    Initialize-AkariPath -AppRoot $script:TestApp -DataRoot $script:TestData
    Initialize-AkariRuntime -DryRun:$DryRun -NoElevate
    Initialize-AkariLog
    Initialize-AkariI18n -Language $Language
}

function Register-TestSafetyMock {
    # Every call that could change Windows is mocked; registry writes outside the test key fail
    Mock Checkpoint-Computer { }
    Mock Enable-ComputerRestore { }
    Mock Set-Service { }
    Mock Start-Service { }
    Mock Stop-Service { }
    Mock Set-Acl { }
    Mock Get-AkariPath -ParameterFilter { $Name -eq 'Cache' } -MockWith { Join-Path $env:TEMP 'akari-tests-cache\shared' }
    Mock Invoke-AkariInternalSc { [pscustomobject]@{ ExitCode = 0; Output = '' } }
    Mock Invoke-AkariInternalSrRemove { 0 }
    Mock Invoke-AkariInternalRegImport { throw 'reg import must be mocked by the test' }
    Mock Set-AkariRegistryValue -ParameterFilter { $Path -notlike 'HKCU:\Software\AkariTest*' } -MockWith { throw ('unsafe registry write: ' + $Path) }
    Mock Remove-AkariRegistryValue -ParameterFilter { $Path -notlike 'HKCU:\Software\AkariTest*' } -MockWith { throw ('unsafe registry delete: ' + $Path) }
}

function Reset-TestKey {
    # Deletes and recreates HKCU:\Software\AkariTest
    [CmdletBinding(SupportsShouldProcess)]
    param()
    if ($PSCmdlet.ShouldProcess($script:TestKey, 'reset')) {
        if (Test-Path -LiteralPath $script:TestKey) { Remove-Item -LiteralPath $script:TestKey -Recurse -Force }
        [void](New-Item -Path $script:TestKey -Force)
    }
}

function Remove-TestKey {
    [CmdletBinding(SupportsShouldProcess)]
    param()
    if ($PSCmdlet.ShouldProcess($script:TestKey, 'remove')) {
        if (Test-Path -LiteralPath $script:TestKey) { Remove-Item -LiteralPath $script:TestKey -Recurse -Force }
    }
}

function Write-TestFile {
    # Writes a text file (UTF-8 without BOM unless -Bom / -Unicode)
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyString()][string]$Text, [switch]$Bom, [switch]$Unicode)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    $enc = [System.Text.UTF8Encoding]::new([bool]$Bom)
    if ($Unicode) { $enc = [System.Text.UnicodeEncoding]::new($false, $true) }
    [System.IO.File]::WriteAllText($Path, $Text, $enc)
}

function Write-TestJson {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][object]$Object)
    Write-TestFile -Path $Path -Text (ConvertTo-Json -InputObject $Object -Depth 12)
}

function Get-TestLogLine {
    # Lines of today's log file
    $f = Get-AkariLogFile
    if (-not (Test-Path -LiteralPath $f)) { return @() }
    return @([System.IO.File]::ReadAllLines($f, [System.Text.Encoding]::UTF8))
}

function Get-TestSchemaError {
    # JsonSchemaLite errors of an object (round trip through JSON) against a schema of config/schema
    param([Parameter(Mandatory)][string]$File, [Parameter(Mandatory)][string]$Schema)
    $data = Read-AkariTestJson -Path $File
    $sch = Read-AkariTestJson -Path (Join-Path $script:RepoRoot ('config\schema\' + $Schema))
    @(Test-AkariJsonSchema -Json $data -Schema $sch)
}

. (Join-Path $script:RepoRoot 'tests\_lib\JsonSchemaLite.ps1')
