Set-StrictMode -Version Latest
# Akari Optimizer v5 - interface texts, plural, number/date formatting, WPF string dictionary.
# Contract: docs/ARCHITECTURE.md sections 7, 13.4 and 22.2/22.3.
# This file only defines functions (it is also loaded by the async workers).

function Get-AkariInternalI18nRoot {
    # i18n folder: Get-AkariPath I18n, or the repository folder next to src\core
    [CmdletBinding()]
    [OutputType([string])]
    param()
    try {
        return (Get-AkariPath -Name I18n)
    } catch {
        return [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\i18n'))
    }
}

function Read-AkariInternalI18nFile {
    # Flat JSON key -> string; $null when the file does not exist
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if (-not [System.IO.File]::Exists($Path)) { return $null }
    $json = Read-AkariJson -Path $Path
    $dict = [System.Collections.Generic.Dictionary[string,string]]::new([System.StringComparer]::Ordinal)
    foreach ($p in $json.psobject.Properties) {
        if ($p.Name -eq '$schema') { continue }
        $dict[$p.Name] = [string]$p.Value
    }
    return , $dict
}

function Get-AkariInternalI18nTable {
    # Interface file merged with the manifest file (interface wins; conflicts returned)
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Language)
    $ui = Read-AkariInternalI18nFile -Path (Join-Path $Root ($Language + '.json'))
    if ($null -eq $ui) { return $null }
    $conflicts = [System.Collections.Generic.List[string]]::new()
    $manifest = Read-AkariInternalI18nFile -Path (Join-Path $Root ($Language + '.manifest.json'))
    if ($null -ne $manifest) {
        foreach ($k in $manifest.Keys) {
            if ($ui.ContainsKey($k)) { $conflicts.Add($k) } else { $ui[$k] = $manifest[$k] }
        }
    }
    return [pscustomobject]@{ Strings = $ui; Conflicts = $conflicts.ToArray() }
}

function Get-AkariInternalCultureFor {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Language)
    if ($Language -eq 'en') { return [System.Globalization.CultureInfo]::GetCultureInfo('en-US') }
    return [System.Globalization.CultureInfo]::GetCultureInfo('pt-BR')
}

function Initialize-AkariI18n {
    <#
    .SYNOPSIS
        Loads the texts of a language (i18n/<lang>.json + i18n/<lang>.manifest.json) with pt-BR as fallback.
    .DESCRIPTION
        A manifest key never overrides an interface key (the interface wins; AVISO in the log).
        A missing language file falls back to pt-BR.
    .PARAMETER Language
        pt-BR or en.
    .PARAMETER I18nRoot
        Folder with the JSON files (tests); default Get-AkariPath I18n.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('pt-BR', 'en')][string]$Language,
        [string]$I18nRoot
    )
    $ErrorActionPreference = 'Stop'
    $root = $I18nRoot
    if (-not $root) { $root = Get-AkariInternalI18nRoot }

    $fallback = Get-AkariInternalI18nTable -Root $root -Language 'pt-BR'
    if ($null -eq $fallback) { throw ("i18n file not found: {0}" -f (Join-Path $root 'pt-BR.json')) }
    $current = $fallback
    $lang = $Language
    if ($Language -ne 'pt-BR') {
        $current = Get-AkariInternalI18nTable -Root $root -Language $Language
        if ($null -eq $current) {
            $current = $fallback
            $lang = 'pt-BR'
        }
    }
    $script:AkariI18nState = @{
        Language = $lang
        Root     = $root
        Strings  = $current.Strings
        Fallback = $fallback.Strings
        Missing  = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        Culture  = Get-AkariInternalCultureFor -Language $lang
    }
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($k in @($current.Conflicts) + @($fallback.Conflicts)) {
        if ($seen.Add([string]$k)) {
            Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.i18n.conflito' -Arguments @($k))
        }
    }
}

function Get-AkariInternalI18nState {
    # Current state; loads pt-BR on demand (ARCHITECTURE 22.2)
    [CmdletBinding()]
    param()
    $state = Get-AkariInternalScriptValue -Name 'AkariI18nState'
    if ($null -ne $state) { return $state }
    try {
        Initialize-AkariI18n -Language 'pt-BR'
    } catch {
        Write-Verbose ('i18n on demand: ' + $_.Exception.Message)
        return $null
    }
    return (Get-AkariInternalScriptValue -Name 'AkariI18nState')
}

function Find-AkariInternalText {
    # Template of a key in the language or in pt-BR; $null when absent
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$State, [Parameter(Mandatory)][string]$Key)
    $v = $null
    if ($State.Strings.TryGetValue($Key, [ref]$v)) { return $v }
    if ($State.Fallback.TryGetValue($Key, [ref]$v)) { return $v }
    return $null
}

function Get-AkariText {
    <#
    .SYNOPSIS
        Localized text of a key, with .NET placeholders and plural (.um / .n).
    .DESCRIPTION
        With -Count looks up '<key>.um' (Count = 1) or '<key>.n', then '<key>'; without -Arguments
        uses @($Count). Missing in the language -> pt-BR -> '[key]' and one AVISO per key.
        Works before Initialize-AkariI18n (loads pt-BR on demand).
    .PARAMETER Key
        Flat dotted key.
    .PARAMETER Arguments
        Values for {0}, {1}...
    .PARAMETER Count
        Quantity for the plural form.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Key,
        [AllowNull()][AllowEmptyCollection()][object[]]$Arguments,
        [System.Nullable[int]]$Count
    )
    $state = Get-AkariInternalI18nState
    if ($null -eq $state) { return ('[' + $Key + ']') }

    $candidates = @($Key)
    if ($null -ne $Count) {
        $suffix = '.n'
        if ($Count -eq 1) { $suffix = '.um' }
        $candidates = @(($Key + $suffix), $Key)
        if (-not $PSBoundParameters.ContainsKey('Arguments')) { $Arguments = @($Count) }
    }
    $template = $null
    foreach ($c in $candidates) {
        $template = Find-AkariInternalText -State $state -Key $c
        if ($null -ne $template) { break }
    }
    if ($null -eq $template) {
        if ($state.Missing.Add($Key)) {
            if (Get-Command -Name Write-AkariLog -CommandType Function -ErrorAction SilentlyContinue) {
                Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.i18n.chaveFaltando' -Arguments @($Key))
            }
        }
        return ('[' + $Key + ']')
    }
    if ($null -eq $Arguments -or $Arguments.Count -eq 0) { return $template }
    try {
        return [string]::Format($state.Culture, $template, $Arguments)
    } catch {
        return $template
    }
}

function Test-AkariTextKey {
    <#
    .SYNOPSIS
        Tells whether a key exists in the current language or in pt-BR.
    .PARAMETER Key
        Key to test.
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Key)
    $state = Get-AkariInternalI18nState
    if ($null -eq $state) { return $false }
    return ($null -ne (Find-AkariInternalText -State $state -Key $Key))
}

function Get-AkariLanguage {
    <#
    .SYNOPSIS
        Current language code, or the available languages.
    .PARAMETER ListAvailable
        Returns { Codigo; Nome } for each language that has an i18n file.
    .OUTPUTS
        [string] or [pscustomobject[]]
    #>
    [CmdletBinding()]
    [OutputType([string], [pscustomobject])]
    param([switch]$ListAvailable)
    $state = Get-AkariInternalI18nState
    if (-not $ListAvailable) {
        if ($null -eq $state) { return 'pt-BR' }
        return [string]$state.Language
    }
    $root = Get-AkariInternalI18nRoot
    if ($null -ne $state) { $root = $state.Root }
    foreach ($code in @('pt-BR', 'en')) {
        if ([System.IO.File]::Exists((Join-Path $root ($code + '.json')))) {
            [pscustomobject]@{ Codigo = $code; Nome = (Get-AkariText -Key ('idioma.' + $code)) }
        }
    }
}

function Get-AkariCulture {
    <#
    .SYNOPSIS
        Culture used to format numbers and dates (pt-BR or en-US).
    .OUTPUTS
        [System.Globalization.CultureInfo]
    #>
    [CmdletBinding()]
    [OutputType([System.Globalization.CultureInfo])]
    param()
    $state = Get-AkariInternalI18nState
    if ($null -eq $state) { return (Get-AkariInternalCultureFor -Language 'pt-BR') }
    return $state.Culture
}

function Get-AkariI18nDictionary {
    <#
    .SYNOPSIS
        WPF ResourceDictionary with every text as a raw System.String (UI only).
    .DESCRIPTION
        Renamed from New-AkariI18nDictionary (ARCHITECTURE 22.3). pt-BR keys missing in the current
        language are included with the pt-BR text.
    .OUTPUTS
        [System.Windows.ResourceDictionary]
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param()
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework
    $state = Get-AkariInternalI18nState
    if ($null -eq $state) { throw 'i18n is not available.' }
    $rd = New-Object -TypeName System.Windows.ResourceDictionary
    $rd = $rd.psobject.BaseObject
    foreach ($k in $state.Fallback.Keys) { $rd[$k] = [string]$state.Fallback[$k] }
    foreach ($k in $state.Strings.Keys) { $rd[$k] = [string]$state.Strings[$k] }
    return , $rd
}

function Format-AkariNumber {
    <#
    .SYNOPSIS
        Number in the current culture ("2,9" in pt-BR, "2.9" in en).
    .PARAMETER Value
        Number to format.
    .PARAMETER Decimals
        Decimal places (default 1).
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][double]$Value,
        [ValidateRange(0, 10)][int]$Decimals = 1
    )
    return $Value.ToString(('N' + $Decimals), (Get-AkariCulture))
}

function Format-AkariBytes {
    <#
    .SYNOPSIS
        Size in KB (no decimals), MB, GB or TB (one decimal): "312 KB", "1,2 MB".
    .PARAMETER Bytes
        Size in bytes.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Name fixed by the contract (ARCHITECTURE 13.4); "Bytes" is the unit, not a collection.')]
    param([Parameter(Mandatory)][ValidateRange(0, [long]::MaxValue)][long]$Bytes)
    $kb = 1024.0
    if ($Bytes -lt ($kb * $kb)) {
        $n = [math]::Ceiling($Bytes / $kb)
        return ('{0} {1}' -f (Format-AkariNumber -Value $n -Decimals 0), (Get-AkariText -Key 'unidade.kb'))
    }
    $units = @(@{ Size = $kb * $kb; Key = 'unidade.mb' }, @{ Size = $kb * $kb * $kb; Key = 'unidade.gb' }, @{ Size = $kb * $kb * $kb * $kb; Key = 'unidade.tb' })
    $unit = $units[0]
    foreach ($u in $units) { if ($Bytes -ge $u.Size) { $unit = $u } }
    return ('{0} {1}' -f (Format-AkariNumber -Value ($Bytes / $unit.Size) -Decimals 1), (Get-AkariText -Key $unit.Key))
}

function Format-AkariDate {
    <#
    .SYNOPSIS
        Date/time with one of the formats of the i18n (formato.*).
    .PARAMETER Date
        Date to format.
    .PARAMETER Format
        hora, horaSegundos, dataCurta, dataCompleta or dia.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][datetime]$Date,
        [Parameter(Mandatory)][ValidateSet('hora', 'horaSegundos', 'dataCurta', 'dataCompleta', 'dia')][string]$Format
    )
    return $Date.ToString((Get-AkariText -Key ('formato.' + $Format)), (Get-AkariCulture))
}

function Format-AkariRelativeTime {
    <#
    .SYNOPSIS
        Relative time ("agora mesmo", "ha 2 dias").
    .PARAMETER Date
        Past date.
    .PARAMETER Now
        Reference time (default: now).
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][datetime]$Date,
        [System.Nullable[datetime]]$Now
    )
    $ref = Get-Date
    if ($null -ne $Now) { $ref = [datetime]$Now }
    $diff = $ref - $Date
    if ($diff.TotalMinutes -lt 1) { return (Get-AkariText -Key 'tempo.agora') }
    if ($diff.TotalHours -lt 1) { return (Get-AkariText -Key 'tempo.minutos' -Count ([int][math]::Floor($diff.TotalMinutes))) }
    if ($diff.TotalDays -lt 1) { return (Get-AkariText -Key 'tempo.horas' -Count ([int][math]::Floor($diff.TotalHours))) }
    return (Get-AkariText -Key 'tempo.dias' -Count ([int][math]::Floor($diff.TotalDays)))
}
