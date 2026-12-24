#Requires -Version 5.1
# Minimal stand-ins for the Core functions used by the Integracoes files, with the
# signatures of docs/ARCHITECTURE.md (sections 6, 9.2, 10.2, 11, 13.1-13.8, 22.3).
# Only for tests/integrations: the tests Mock them with Pester. State lives in
# $script: variables reset by Initialize-AkariTestStub.

function Initialize-AkariTestStub {
    <#
    .SYNOPSIS
        Resets the stub state (data root, log, history, progress, DryRun).
    .PARAMETER Root
        Fake data root (TestDrive).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root)
    $script:AkariStubRoot = $Root
    $script:AkariStubDryRun = $false
    $script:AkariStubAdmin = $false
    $script:AkariStubLog = New-Object System.Collections.Generic.List[object]
    $script:AkariStubHistory = New-Object System.Collections.Generic.List[object]
    $script:AkariStubProgress = New-Object System.Collections.Generic.List[object]
    $script:AkariStubSettings = @{}
    $script:AkariStubLastApply = $null
}

function Write-AkariLog {
    <#
    .SYNOPSIS
        Stub: records the log line.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('INFO', 'OK', 'AVISO', 'ERRO')][string]$Level,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Message,
        [ValidateSet('reg', 'ps1', 'bat', 'svc', 'app', 'winget', 'gpu')][string]$Prefix,
        [switch]$Simulado
    )
    $script:AkariStubLog.Add([pscustomobject]@{ Level = $Level; Message = $Message; Prefix = $Prefix; Simulado = [bool]$Simulado })
}

function Get-AkariText {
    <#
    .SYNOPSIS
        Stub: returns "key" or "key|arg1|arg2".
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'stub with the contract signature')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Key, [object[]]$Arguments, [int]$Count)
    if ($null -ne $Arguments -and @($Arguments).Count -gt 0) { return ($Key + '|' + (@($Arguments) -join '|')) }
    return $Key
}

function Test-AkariTextKey {
    <#
    .SYNOPSIS
        Stub: no manifest key exists.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'stub with the contract signature')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Key)
    return $false
}

function Get-AkariPath {
    <#
    .SYNOPSIS
        Stub: paths under the fake data root.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    switch ($Name) {
        'Assets' { return (Join-Path $script:AkariStubRoot 'assets') }
        'Tools' { return (Join-Path $script:AkariStubRoot 'tools') }
        'Stats' { return (Join-Path $script:AkariStubRoot 'stats.json') }
        'Backups' { return (Join-Path $script:AkariStubRoot 'backups') }
        default { return (Join-Path $script:AkariStubRoot $Name) }
    }
}

function Get-AkariRuntime {
    <#
    .SYNOPSIS
        Stub: runtime flags.
    #>
    [CmdletBinding()]
    param()
    return [pscustomobject]@{ DryRun = [bool]$script:AkariStubDryRun; NoElevate = $true; Admin = [bool]$script:AkariStubAdmin }
}

function Test-AkariShouldChange {
    <#
    .SYNOPSIS
        Stub of the single DryRun point (errata 22.3): $false in DryRun. Never logs (the caller logs with -Simulado).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'stub with the contract signature')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Target, [Parameter(Mandatory)][string]$Action)
    return (-not [bool]$script:AkariStubDryRun)
}

function Get-AkariSetting {
    <#
    .SYNOPSIS
        Stub: values from a hashtable.
    #>
    [CmdletBinding()]
    param([string]$Name)
    if (-not $Name) { return [pscustomobject]$script:AkariStubSettings }
    if ($script:AkariStubSettings.ContainsKey($Name)) { return $script:AkariStubSettings[$Name] }
    return $null
}

function Get-AkariAppInfo {
    <#
    .SYNOPSIS
        Stub: the values of section 13.2.
    #>
    [CmdletBinding()]
    param()
    return [pscustomobject]@{
        Versao = '5.0.0'; Canal = 'estavel'; RepoOwner = 'KhadaRyuuku'; RepoNome = 'akari'
        RepoUrl = 'https://github.com/KhadaRyuuku/akari'
        ReleasesApi = 'https://api.github.com/repos/KhadaRyuuku/akari/releases/latest'
        DiscordUrl = 'https://discord.gg/swhW4H7npy'; GitHubUrl = 'https://github.com/KhadaRyuuku'
        WinUtilUrl = 'https://christitus.com/win'; AppInstallerStoreUri = 'ms-windows-store://pdp/?ProductId=9NBLGGH4NNS1'
    }
}

function Read-AkariJson {
    <#
    .SYNOPSIS
        Stub: reads a JSON file.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    return ([System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
}

function Write-AkariJson {
    <#
    .SYNOPSIS
        Stub: writes a JSON file (UTF-8 without BOM).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][object]$InputObject, [int]$Depth = 10)
    $json = ConvertTo-Json -InputObject $InputObject -Depth $Depth
    [System.IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Format-AkariNumber {
    <#
    .SYNOPSIS
        Stub: invariant number text.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][double]$Value, [int]$Decimals = 1)
    return $Value.ToString('F' + $Decimals, [System.Globalization.CultureInfo]::InvariantCulture)
}

function Add-AkariType {
    <#
    .SYNOPSIS
        Stub: Add-Type in memory when the type does not exist.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'stub with the contract signature')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$TypeDefinition,
        [Parameter(Mandatory)][string]$TypeName,
        [string[]]$ReferencedAssemblies,
        [string]$CacheRoot
    )
    $t = $TypeName -as [type]
    if ($null -eq $t) { Add-Type -TypeDefinition $TypeDefinition; $t = $TypeName -as [type] }
    return $t
}

function New-AkariBackupSession {
    <#
    .SYNOPSIS
        Stub: in-memory session with a folder under the fake root.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Tipo, [string]$Preset, [string]$Origem)
    if (-not $PSCmdlet.ShouldProcess($Tipo, 'new session')) { return $null }
    return [pscustomobject]@{ Id = '2026-12-16_1200'; Tipo = $Tipo; Preset = $Preset; Origem = $Origem
        Caminho = (Join-Path $script:AkariStubRoot 'backups\2026-12-16_1200') }
}

function Save-AkariBackupSession {
    <#
    .SYNOPSIS
        Stub: returns the session id.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'stub with the contract signature')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Session, [string]$HistoryId, [object]$RestorePoint)
    return $Session.Id
}

function Add-AkariHistoryEntry {
    <#
    .SYNOPSIS
        Stub: records the entry.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Entry)
    $script:AkariStubHistory.Add($Entry)
    return '20261216-120000'
}

function Get-AkariLastApply {
    <#
    .SYNOPSIS
        Stub: last apply entry or $null.
    #>
    [CmdletBinding()]
    param()
    return $script:AkariStubLastApply
}

function Send-AkariAsyncProgress {
    <#
    .SYNOPSIS
        Stub: records the progress data.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'stub with the contract signature')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Job, [Parameter(Mandatory)][object]$Data)
    $script:AkariStubProgress.Add($Data)
}

function Test-AkariAsyncCancel {
    <#
    .SYNOPSIS
        Stub: never canceled (tests Mock it).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'stub with the contract signature')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Job)
    return $false
}

function Invoke-AkariAsync {
    <#
    .SYNOPSIS
        Stub: returns a running handle without running anything.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'stub with the contract signature')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [hashtable]$Arguments,
        [scriptblock]$OnProgress,
        [scriptblock]$OnDone,
        [switch]$Exclusive
    )
    return [pscustomobject]@{ Id = '1'; Name = $Name; Exclusive = [bool]$Exclusive; StartedAt = (Get-Date); State = 'Running'; Result = $null }
}

function Stop-AkariAsync {
    <#
    .SYNOPSIS
        Stub: marks the handle as canceled.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'stub with the contract signature')]
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][object]$Handle, [switch]$Force)
    if ($PSCmdlet.ShouldProcess($Handle.Name, 'stop')) { $Handle.State = 'Canceled' }
}

function Get-AkariBackupSessionPath {
    <#
    .SYNOPSIS
        Stub: folder of a session (Caminho of the stub session).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Session)
    return [string]$Session.Caminho
}
