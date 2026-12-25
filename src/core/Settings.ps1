Set-StrictMode -Version Latest
# Akari Optimizer v5 - paths, atomic JSON, settings.json, app info, admin and dry-run state.
# Contract: docs/ARCHITECTURE.md sections 5, 13.2, 19 and 22.1/22.3.
# This file only defines functions (it is also loaded by the async workers).

function Get-AkariInternalScriptValue {
    # Value of a script-scope variable or $null when it was never set (strict-mode safe)
    param([string]$Name)
    # PSVariable.Get walks the scope chain like Get-Variable but ~40x faster (hot path of the UI import)
    $v = $ExecutionContext.SessionState.PSVariable.Get($Name)
    if ($null -eq $v) { return $null }
    return , $v.Value
}

function Add-AkariInternalPendingLog {
    # Keeps a log line produced before Initialize-AkariLog (flushed by it)
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('INFO', 'OK', 'AVISO', 'ERRO')][string]$Level,
        [Parameter(Mandatory)][string]$Key,
        [object[]]$Arguments = @()
    )
    $list = Get-AkariInternalScriptValue -Name 'AkariPendingLog'
    if ($null -eq $list) {
        $list = [System.Collections.Generic.List[object]]::new()
        $script:AkariPendingLog = $list
    }
    $list.Add([pscustomobject]@{ Level = $Level; Key = $Key; Arguments = $Arguments })
}

function Get-AkariInternalPendingLog {
    # Returns and clears the pending log lines
    [CmdletBinding()]
    param()
    $list = Get-AkariInternalScriptValue -Name 'AkariPendingLog'
    if ($null -eq $list) { return @() }
    $items = $list.ToArray()
    $list.Clear()
    return $items
}

function Test-AkariAdmin {
    <#
    .SYNOPSIS
        Tells whether the current process runs elevated (Administrators role).
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $ErrorActionPreference = 'Stop'
    try {
        $id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = [System.Security.Principal.WindowsPrincipal]::new($id)
        return [bool]$principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Protect-AkariInternalDataRoot {
    # ARCHITECTURE 22.1: Administrators and SYSTEM full control, Users read/execute, no inheritance
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    try {
        if (([System.IO.File]::GetAttributes($Path) -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'the data folder is a reparse point' }
        $acl = [System.Security.AccessControl.DirectorySecurity]::new()
        $acl.SetAccessRuleProtection($true, $false)
        $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
        $propagate = [System.Security.AccessControl.PropagationFlags]::None
        $allow = [System.Security.AccessControl.AccessControlType]::Allow
        $admins = [System.Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
        $system = [System.Security.Principal.SecurityIdentifier]::new('S-1-5-18')
        $users = [System.Security.Principal.SecurityIdentifier]::new('S-1-5-32-545')
        $full = [System.Security.AccessControl.FileSystemRights]::FullControl
        $read = [System.Security.AccessControl.FileSystemRights]::ReadAndExecute
        $acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new($admins, $full, $inherit, $propagate, $allow))
        $acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new($system, $full, $inherit, $propagate, $allow))
        $acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new($users, $read, $inherit, $propagate, $allow))
        $acl.SetOwner($admins)
        Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
        return $true
    } catch {
        Add-AkariInternalPendingLog -Level AVISO -Key 'log.msg.dataRoot.acl' -Arguments @($Path, $_.Exception.Message)
        return $false
    }
}

function Initialize-AkariInternalPathTable {
    # Builds the path table from the stored request and the known runtime flags
    [CmdletBinding()]
    param()
    $state = Get-AkariInternalScriptValue -Name 'AkariPathState'
    if ($null -eq $state) { return }

    $runtime = Get-AkariInternalScriptValue -Name 'AkariRuntimeState'
    $admin = Test-AkariAdmin
    $dryRun = $false
    $noElevate = $false
    if ($null -ne $runtime) {
        $dryRun = [bool]$runtime.DryRun
        $noElevate = [bool]$runtime.NoElevate
    }

    $default = Join-Path $env:ProgramData 'Akari'
    $overridden = $false
    $dataRoot = $default
    if ($state.RequestedDataRoot) {
        # Runtime still unknown (main.ps1 calls Initialize-AkariRuntime next): provisional, decided there
        if ($null -eq $runtime -or (-not $admin) -or $dryRun -or $noElevate) {
            $dataRoot = $state.RequestedDataRoot
            $overridden = $true
        } elseif (-not $state.WarnedOverride) {
            $state.WarnedOverride = $true
            Add-AkariInternalPendingLog -Level AVISO -Key 'log.msg.dataRoot.ignorado' -Arguments @($state.RequestedDataRoot)
        }
    }
    $dataRoot = [System.IO.Path]::GetFullPath($dataRoot).TrimEnd('\')
    $appRoot = $state.AppRoot

    $cache = Join-Path $env:LOCALAPPDATA 'Akari\cache'
    # Elevated: cache inside the locked data folder, never with a DataRoot override (review PR #6)
    if ($admin) { $cache = ''; if (-not $overridden) { $cache = Join-Path $dataRoot 'cache' } }

    $config = Join-Path $appRoot 'config'
    $table = @{
        AppRoot  = $appRoot
        Src      = Join-Path $appRoot 'src'
        Config   = $config
        Schema   = Join-Path $config 'schema'
        I18n     = Join-Path $appRoot 'i18n'
        Assets   = Join-Path $appRoot 'assets'
        DataRoot = $dataRoot
        Settings = Join-Path $dataRoot 'settings.json'
        Stats    = Join-Path $dataRoot 'stats.json'
        History  = Join-Path $dataRoot 'history.json'
        Backups  = Join-Path $dataRoot 'backups'
        Diagnosticos = Join-Path $dataRoot 'diagnosticos'
        Estado   = Join-Path $dataRoot 'estado'
        Logs     = Join-Path $dataRoot 'logs'
        App      = Join-Path $dataRoot 'app'
        Tools    = Join-Path $dataRoot 'tools'
        Cache    = $cache
    }
    $state.Table = $table

    # Nothing is created before Initialize-AkariRuntime decides the data folder
    if (-not $state.NoCreate -and $null -ne $runtime) {
        $dirs = @($dataRoot, $table.Backups, $table.Estado, $table.Logs, $table.App, $table.Tools)
        foreach ($d in $dirs) {
            if (-not [System.IO.Directory]::Exists($d)) { [void][System.IO.Directory]::CreateDirectory($d) }
        }
        $isDefault = [string]::Equals($dataRoot, [System.IO.Path]::GetFullPath($default).TrimEnd('\'), [System.StringComparison]::OrdinalIgnoreCase)
        if ($admin -and $isDefault -and ($null -ne $runtime) -and (-not $dryRun) -and (-not $state.Protected)) {
            $state.Protected = Protect-AkariInternalDataRoot -Path $dataRoot
        }
    }
}

function Initialize-AkariPath {
    <#
    .SYNOPSIS
        Sets the application and data folders used by every other core function.
    .DESCRIPTION
        DataRoot: parameter > $env:AKARI_DATA_ROOT > "$env:ProgramData\Akari". The override is only
        honored without admin, with -DryRun or with -NoElevate (ARCHITECTURE 22.1); elevated
        production ignores it with an AVISO. Without -NoCreate the data folders are created and, when
        elevated (not DryRun), the default data folder is locked with a restricted ACL.
    .PARAMETER AppRoot
        Root of the application (folder that contains src, config, i18n and assets).
    .PARAMETER DataRoot
        Alternative data folder (tests and development).
    .PARAMETER NoCreate
        Do not create folders (workers).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$AppRoot,
        [string]$DataRoot,
        [switch]$NoCreate
    )
    $ErrorActionPreference = 'Stop'
    $requested = $DataRoot
    if (-not $requested -and $env:AKARI_DATA_ROOT) { $requested = $env:AKARI_DATA_ROOT }
    # The workers and the scripts of the app receive the folder already in use: the default one is no override
    if ($requested -and [string]::Equals([System.IO.Path]::GetFullPath($requested).TrimEnd('\'), (Join-Path $env:ProgramData 'Akari'), [System.StringComparison]::OrdinalIgnoreCase)) { $requested = $null }
    $script:AkariPathState = @{
        AppRoot           = [System.IO.Path]::GetFullPath($AppRoot).TrimEnd('\')
        RequestedDataRoot = $requested
        NoCreate          = [bool]$NoCreate
        WarnedOverride    = $false
        Protected         = $false
        Table             = @{}
    }
    Initialize-AkariInternalPathTable
}

function Get-AkariPath {
    <#
    .SYNOPSIS
        Returns one of the folders or files configured by Initialize-AkariPath.
    .PARAMETER Name
        Logical name of the path.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('AppRoot', 'Src', 'Config', 'Schema', 'I18n', 'Assets', 'DataRoot', 'Settings', 'Stats', 'History', 'Backups', 'Diagnosticos', 'Estado', 'Logs', 'App', 'Tools', 'Cache')]
        [string]$Name
    )
    $ErrorActionPreference = 'Stop'
    $state = Get-AkariInternalScriptValue -Name 'AkariPathState'
    if ($null -eq $state -or -not $state.Table.ContainsKey($Name)) {
        throw 'Akari paths are not initialized (call Initialize-AkariPath first).'
    }
    return [string]$state.Table[$Name]
}

function Initialize-AkariRuntime {
    <#
    .SYNOPSIS
        Records the development switches (-DryRun, -NoElevate) and whether the process is elevated.
    .PARAMETER DryRun
        Simulation mode: nothing changes in Windows (ARCHITECTURE 19.2).
    .PARAMETER NoElevate
        The process did not try to elevate itself.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [switch]$DryRun,
        [switch]$NoElevate
    )
    $ErrorActionPreference = 'Stop'
    $script:AkariRuntimeState = @{
        DryRun    = [bool]$DryRun
        NoElevate = [bool]$NoElevate
        Admin     = Test-AkariAdmin
    }
    # The data folder rules depend on these flags (main.ps1 calls Initialize-AkariPath first)
    Initialize-AkariInternalPathTable
}

function Get-AkariRuntime {
    <#
    .SYNOPSIS
        Returns the runtime flags.
    .OUTPUTS
        [pscustomobject] { DryRun; NoElevate; Admin }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    $state = Get-AkariInternalScriptValue -Name 'AkariRuntimeState'
    if ($null -eq $state) {
        return [pscustomobject]@{ DryRun = $false; NoElevate = $false; Admin = (Test-AkariAdmin) }
    }
    return [pscustomobject]@{ DryRun = [bool]$state.DryRun; NoElevate = [bool]$state.NoElevate; Admin = [bool]$state.Admin }
}

function Test-AkariShouldChange {
    <#
    .SYNOPSIS
        Single decision point of the simulation mode (ARCHITECTURE 22.3 / 22.9). Logs nothing.
    .DESCRIPTION
        $false in -DryRun. Otherwise returns ShouldProcess (honors -WhatIf/-Confirm inherited from
        the caller). The caller logs its normal line with -Simulado when it gets $false, and
        combines the gate with its own call (the lint requires it in the caller):
        if (-not ((Test-AkariShouldChange -Target $t -Action $a) -and $PSCmdlet.ShouldProcess($t, $a))) {
            Write-AkariLog -Level INFO -Message $a -Simulado; return ... }
    .PARAMETER Target
        What is going to change (path, service name, item).
    .PARAMETER Action
        Localized text of the change (ShouldProcess message).
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Target,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Action
    )
    $ErrorActionPreference = 'Stop'
    if ((Get-AkariRuntime).DryRun) { return $false }
    return $PSCmdlet.ShouldProcess($Target, $Action)
}

function Clear-AkariInternalCache {
    # Forgets cached settings, manifest, sessions and parsed .reg files (start of every worker job)
    [CmdletBinding()]
    param()
    foreach ($n in @('AkariSettingCache', 'AkariManifestCache', 'AkariSessionCache', 'AkariRegFileCache')) {
        Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue
    }
}

function Get-AkariAppInfo {
    <#
    .SYNOPSIS
        Static information about the application (single source of the version).
    .OUTPUTS
        [pscustomobject]
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    $owner = 'KhadaRyuuku'
    $repo = 'akari'
    return [pscustomobject]@{
        Versao               = '5.1.0'
        Canal                = 'estavel'
        RepoOwner            = $owner
        RepoNome             = $repo
        RepoUrl              = "https://github.com/$owner/$repo"
        ReleasesApi          = "https://api.github.com/repos/$owner/$repo/releases/latest"
        DiscordUrl           = 'https://discord.gg/swhW4H7npy'
        GitHubUrl            = "https://github.com/$owner"
        WinUtilUrl           = 'https://christitus.com/win'
        AppInstallerStoreUri = 'ms-windows-store://pdp/?ProductId=9NBLGGH4NNS1'
    }
}

function Read-AkariJson {
    <#
    .SYNOPSIS
        Reads a UTF-8 JSON file (with or without BOM).
    .PARAMETER Path
        File to read.
    .OUTPUTS
        [object] parsed with ConvertFrom-Json. Throws with the path in the message.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path)
    $ErrorActionPreference = 'Stop'
    try {
        $text = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
        if ([string]::IsNullOrWhiteSpace($text)) { throw 'empty file' }
        return (ConvertFrom-Json -InputObject $text)
    } catch {
        throw ("Cannot read JSON '{0}': {1}" -f $Path, $_.Exception.Message)
    }
}

function Write-AkariJson {
    <#
    .SYNOPSIS
        Writes an object as JSON (UTF-8 without BOM) atomically (temporary file + replace).
    .PARAMETER Path
        Destination file. The folder is created when missing.
    .PARAMETER InputObject
        Object to serialize. Pass arrays with -InputObject @(...).
    .PARAMETER Depth
        ConvertTo-Json depth (default 10).
    .OUTPUTS
        None.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory)][AllowNull()][AllowEmptyCollection()][object]$InputObject,
        [ValidateRange(1, 100)][int]$Depth = 10
    )
    $ErrorActionPreference = 'Stop'
    if (-not $PSCmdlet.ShouldProcess($Path, 'Write JSON')) { return }
    $full = [System.IO.Path]::GetFullPath($Path)
    $dir = [System.IO.Path]::GetDirectoryName($full)
    if (-not [System.IO.Directory]::Exists($dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
    $json = ConvertTo-Json -InputObject $InputObject -Depth $Depth
    $tmp = $full + '.tmp'
    [System.IO.File]::WriteAllText($tmp, $json, [System.Text.UTF8Encoding]::new($false))
    if ([System.IO.File]::Exists($full)) {
        try {
            [System.IO.File]::Replace($tmp, $full, $null)
        } catch {
            [System.IO.File]::Copy($tmp, $full, $true)
            [System.IO.File]::Delete($tmp)
        }
    } else {
        [System.IO.File]::Move($tmp, $full)
    }
}

function Get-AkariDefaultSetting {
    <#
    .SYNOPSIS
        Default values of settings.json (ARCHITECTURE 5).
    .OUTPUTS
        [pscustomobject]
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    return [pscustomobject]@{
        versao             = 1
        idioma             = 'pt-BR'
        tema               = 'escuro'
        vidro              = 60
        pontoRestauracao   = $true
        backupRegistro     = $true
        confirmarRiscoAlto = $true
        checarAtualizacoes = $true
        sidebarRecolhida   = $false
        logRolarAuto       = $true
        janela             = $null
        gpu                = [pscustomobject]@{ amdGuiaFeitos = @(); nvidiaPerfilAtivo = $null }
    }
}

function Get-AkariInternalMember {
    # Property value of a PSCustomObject/hashtable or $null (strict-mode safe)
    param([object]$Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return , $Object[$Name] }
        return $null
    }
    $p = $Object.psobject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return , $p.Value
}

function Get-AkariInternalMemberList {
    # Items of an array member, enumerated (nothing when absent); use inside @() or foreach
    param([object]$Object, [string]$Name)
    $v = Get-AkariInternalMember -Object $Object -Name $Name
    if ($null -eq $v) { return }
    foreach ($x in @($v)) { if ($null -ne $x) { $x } }
}

function Test-AkariInternalMember {
    # Tells whether an object/hashtable has a member
    param([object]$Object, [string]$Name)
    if ($null -eq $Object) { return $false }
    if ($Object -is [System.Collections.IDictionary]) { return $Object.Contains($Name) }
    return ($null -ne $Object.psobject.Properties[$Name])
}

function ConvertTo-AkariInternalSetting {
    # Merges a settings object read from disk over the defaults, keeping only valid values
    [CmdletBinding()]
    param([AllowNull()][object]$Source)
    $s = Get-AkariDefaultSetting
    if ($null -eq $Source) { return $s }
    $v = Get-AkariInternalMember -Object $Source -Name 'idioma'
    if ($v -is [string] -and @('pt-BR', 'en') -contains $v) { $s.idioma = $v }
    $v = Get-AkariInternalMember -Object $Source -Name 'vidro'
    if (($v -is [int] -or $v -is [long] -or $v -is [double] -or $v -is [decimal]) -and $v -ge 0 -and $v -le 100) { $s.vidro = [int]$v }
    foreach ($b in @('pontoRestauracao', 'backupRegistro', 'confirmarRiscoAlto', 'checarAtualizacoes', 'sidebarRecolhida', 'logRolarAuto')) {
        $v = Get-AkariInternalMember -Object $Source -Name $b
        if ($v -is [bool]) { $s.$b = $v }
    }
    $j = Get-AkariInternalMember -Object $Source -Name 'janela'
    if ($null -ne $j -and -not ($j -is [string]) -and -not ($j -is [array])) {
        $janela = [pscustomobject]@{}
        foreach ($n in @('largura', 'altura')) {
            $x = Get-AkariInternalMember -Object $j -Name $n
            if (($x -is [int] -or $x -is [long] -or $x -is [double] -or $x -is [decimal])) { $janela | Add-Member -NotePropertyName $n -NotePropertyValue ([double]$x) }
        }
        $m = Get-AkariInternalMember -Object $j -Name 'maximizada'
        if ($m -is [bool]) { $janela | Add-Member -NotePropertyName 'maximizada' -NotePropertyValue $m }
        $s.janela = $janela
    }
    $g = Get-AkariInternalMember -Object $Source -Name 'gpu'
    if ($null -ne $g) {
        $feitos = Get-AkariInternalMember -Object $g -Name 'amdGuiaFeitos'
        if ($null -ne $feitos) { $s.gpu.amdGuiaFeitos = @(@($feitos) | Where-Object { $_ -is [string] } | Select-Object -Unique) }
        $s.gpu.nvidiaPerfilAtivo = ConvertTo-AkariInternalActiveProfile -Perfil (Get-AkariInternalMember -Object $g -Name 'nvidiaPerfilAtivo')
    }
    return $s
}

function Get-AkariSetting {
    <#
    .SYNOPSIS
        Returns the settings (cached) or one value of them.
    .DESCRIPTION
        Reads settings.json on first use. Unreadable file: AVISO log.msg.settings.erro and defaults.
    .PARAMETER Name
        Optional setting name; accepts a dotted path such as 'gpu.amdGuiaFeitos'.
    .OUTPUTS
        [pscustomobject] or the value ($null when the name does not exist).
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param([string]$Name)
    $ErrorActionPreference = 'Stop'
    $cache = Get-AkariInternalScriptValue -Name 'AkariSettingCache'
    if ($null -eq $cache) {
        $source = $null
        $file = Get-AkariPath -Name Settings
        if ([System.IO.File]::Exists($file)) {
            try {
                $source = Read-AkariJson -Path $file
            } catch {
                $msg = $_.Exception.Message
                if (Get-Command -Name Write-AkariLog -CommandType Function -ErrorAction SilentlyContinue) {
                    Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.settings.erro' -Arguments @($msg))
                }
            }
        }
        $cache = ConvertTo-AkariInternalSetting -Source $source
        $script:AkariSettingCache = $cache
    }
    if (-not $Name) { return $cache }
    $node = $cache
    foreach ($part in $Name.Split('.')) {
        if (-not (Test-AkariInternalMember -Object $node -Name $part)) { return $null }
        $node = Get-AkariInternalMember -Object $node -Name $part
    }
    if ($node -is [array]) { return , $node }
    return $node
}

function ConvertTo-AkariInternalSettingValue {
    # Hashtables become PSCustomObjects (same shape as values read from JSON)
    [CmdletBinding()]
    param([AllowNull()][object]$Value)
    if ($Value -is [System.Collections.IDictionary]) {
        $o = [pscustomobject]@{}
        foreach ($k in @($Value.Keys)) {
            $o | Add-Member -NotePropertyName ([string]$k) -NotePropertyValue (ConvertTo-AkariInternalSettingValue -Value $Value[$k])
        }
        return $o
    }
    if ($Value -is [datetime]) { return $Value.ToString('o') }
    if ($Value -is [array]) { return , @($Value) }
    return $Value
}

function Set-AkariSetting {
    <#
    .SYNOPSIS
        Changes one setting (dotted path allowed), updates the cache and saves settings.json.
    .PARAMETER Name
        Setting name, e.g. 'vidro' or 'gpu.nvidiaPerfilAtivo'.
    .PARAMETER Value
        New value (hashtables are stored as objects).
    .OUTPUTS
        None.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z][A-Za-z0-9]*(\.[A-Za-z][A-Za-z0-9]*)*$')][string]$Name,
        [Parameter(Mandatory)][AllowNull()][AllowEmptyCollection()][object]$Value
    )
    $ErrorActionPreference = 'Stop'
    if (-not $PSCmdlet.ShouldProcess($Name, 'Set setting')) { return }
    $settings = Get-AkariSetting
    $parts = $Name.Split('.')
    $node = $settings
    for ($i = 0; $i -lt $parts.Length - 1; $i++) {
        $child = Get-AkariInternalMember -Object $node -Name $parts[$i]
        if ($null -eq $child) {
            $child = [pscustomobject]@{}
            if (Test-AkariInternalMember -Object $node -Name $parts[$i]) { $node.($parts[$i]) = $child }
            else { $node | Add-Member -NotePropertyName $parts[$i] -NotePropertyValue $child }
        }
        $node = $child
    }
    $last = $parts[$parts.Length - 1]
    $converted = ConvertTo-AkariInternalSettingValue -Value $Value
    # same shape in memory and on disk (schema: id, data, nome?)
    if ($Name -eq 'gpu.nvidiaPerfilAtivo') { $converted = ConvertTo-AkariInternalActiveProfile -Perfil $converted }
    if (Test-AkariInternalMember -Object $node -Name $last) { $node.$last = $converted }
    else { $node | Add-Member -NotePropertyName $last -NotePropertyValue $converted }
    Save-AkariSetting -Settings $settings
}

function ConvertTo-AkariInternalActiveProfile {
    # gpu.nvidiaPerfilAtivo in the schema shape { id; data; nome? } (lowercase keys), from any
    # casing (Import-AkariNvidiaProfile returns Id/Data, the flow adds Nome). $null when invalid.
    # nome: file name of a .nip imported from the PC (id 'arquivo'); no paths, no control characters.
    [CmdletBinding()]
    [OutputType([object])]
    param([object]$Perfil)
    if ($null -eq $Perfil) { return $null }
    $pid0 = Get-AkariInternalMember -Object $Perfil -Name 'id'
    $pdata = Get-AkariInternalMember -Object $Perfil -Name 'data'
    if ($pid0 -isnot [string] -or $null -eq $pdata) { return $null }
    if ($pdata -is [datetime]) { $pdata = $pdata.ToString('o') }
    $ativo = [pscustomobject]@{ id = $pid0; data = [string]$pdata }
    $pnome = Get-AkariInternalMember -Object $Perfil -Name 'nome'
    if ($pnome -is [string] -and $pnome.Length -gt 0 -and $pnome.Length -le 260 -and $pnome -notmatch '[\x00-\x1F\\/]') {
        $ativo | Add-Member -NotePropertyName nome -NotePropertyValue $pnome
    }
    return $ativo
}

function Save-AkariSetting {
    <#
    .SYNOPSIS
        Saves settings.json (only the UI thread writes it).
    .PARAMETER Settings
        Settings object to save and cache; default = current cache.
    .OUTPUTS
        None.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([object]$Settings)
    $ErrorActionPreference = 'Stop'
    if ($null -eq $Settings) { $Settings = Get-AkariSetting }
    if (-not $PSCmdlet.ShouldProcess((Get-AkariPath -Name Settings), 'Save settings')) { return }
    $script:AkariSettingCache = $Settings
    $out = [ordered]@{ versao = 1 }
    foreach ($p in $Settings.psobject.Properties) {
        if ($p.Name -eq 'versao') { continue }
        if ($null -eq $p.Value) { continue }
        if ($p.Name -eq 'gpu') {
            $gpu = [ordered]@{}
            foreach ($gp in $p.Value.psobject.Properties) {
                if ($null -eq $gp.Value) { continue }
                if ($gp.Name -eq 'amdGuiaFeitos') { $gpu[$gp.Name] = [object[]]@($gp.Value) }
                elseif ($gp.Name -eq 'nvidiaPerfilAtivo') {
                    $ativo = ConvertTo-AkariInternalActiveProfile -Perfil $gp.Value
                    if ($null -ne $ativo) { $gpu[$gp.Name] = $ativo }
                }
                else { $gpu[$gp.Name] = $gp.Value }
            }
            $out['gpu'] = [pscustomobject]$gpu
            continue
        }
        $out[$p.Name] = $p.Value
    }
    Write-AkariJson -Path (Get-AkariPath -Name Settings) -InputObject ([pscustomobject]$out)
}
