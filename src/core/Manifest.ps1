Set-StrictMode -Version Latest
# Akari Optimizer v5 - loads and validates config/*.json at runtime, requirements and presets.
# Contract: docs/ARCHITECTURE.md sections 8 and 13.5.
# This file only defines functions (it is also loaded by the async workers).

function Resolve-AkariAssetPath {
    <#
    .SYNOPSIS
        Full path of a file referenced by the manifest (relative to assets/).
    .DESCRIPTION
        Throws when the path is rooted or when the resolved path leaves the assets folder.
    .PARAMETER RelativePath
        Path such as 'tweaks/x.ps1'.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$RelativePath)
    $ErrorActionPreference = 'Stop'
    $assets = [System.IO.Path]::GetFullPath((Get-AkariPath -Name Assets)).TrimEnd('\')
    $rel = $RelativePath.Replace('/', '\')
    if ([System.IO.Path]::IsPathRooted($rel) -or $rel.Contains(':')) {
        throw ("Asset path must be relative to assets/: '{0}'" -f $RelativePath)
    }
    $full = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($assets, $rel))
    if (-not $full.StartsWith($assets + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw ("Asset path leaves assets/: '{0}'" -f $RelativePath)
    }
    return $full
}

function Test-AkariRequirement {
    <#
    .SYNOPSIS
        Evaluates the 'requisitos' of an item against SystemInfo (ARCHITECTURE 8.4).
    .DESCRIPTION
        Without SystemInfo (or with an unknown field) the requirement is considered met.
    .PARAMETER Requisitos
        Object or hashtable { ramMinGB; edicao; gpu; cpuHibrida; buildMin; notebook }.
    .PARAMETER SystemInfo
        Result of Get-AkariSystemInfo.
    .OUTPUTS
        [pscustomobject] { Atende (bool); Motivos (string[] localized) }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowNull()][object]$Requisitos,
        [AllowNull()][object]$SystemInfo
    )
    $ErrorActionPreference = 'Stop'
    $motivos = [System.Collections.Generic.List[string]]::new()
    if ($null -ne $Requisitos -and $null -ne $SystemInfo) {
        $ram = Get-AkariInternalMember -Object $Requisitos -Name 'ramMinGB'
        $sysRam = Get-AkariInternalMember -Object $SystemInfo -Name 'RamGB'
        if ($null -ne $ram -and $null -ne $sysRam -and ([double]$sysRam -lt ([double]$ram - 0.5))) {
            $motivos.Add((Get-AkariText -Key 'requisito.ramMinGB' -Arguments @($ram)))
        }
        $edicao = Get-AkariInternalMember -Object $Requisitos -Name 'edicao'
        $familia = Get-AkariInternalMember -Object $SystemInfo -Name 'EdicaoFamilia'
        if ($edicao -and $familia -and ([string]$familia -ne [string]$edicao)) {
            $motivos.Add((Get-AkariText -Key ('requisito.edicao.' + $edicao)))
        }
        $gpu = Get-AkariInternalMember -Object $Requisitos -Name 'gpu'
        if ($null -ne $gpu -and @($gpu).Count -gt 0) {
            $fabricantes = Get-AkariInternalMember -Object $SystemInfo -Name 'GpuFabricantes'
            if ($null -eq $fabricantes) {
                $gpus = Get-AkariInternalMember -Object $SystemInfo -Name 'Gpus'
                if ($null -ne $gpus) { $fabricantes = @(@($gpus) | ForEach-Object { Get-AkariInternalMember -Object $_ -Name 'Fabricante' }) }
            }
            if ($null -ne $fabricantes) {
                $hit = @(@($gpu) | Where-Object { @($fabricantes) -contains $_ })
                if ($hit.Count -eq 0) {
                    $names = @(@($gpu) | ForEach-Object { Get-AkariText -Key ('gpu.fabricante.' + $_) })
                    $motivos.Add((Get-AkariText -Key 'requisito.gpu' -Arguments @($names -join (Get-AkariText -Key 'requisito.gpu.ou'))))
                }
            }
        }
        $hibrida = Get-AkariInternalMember -Object $Requisitos -Name 'cpuHibrida'
        $sysHibrida = Get-AkariInternalMember -Object $SystemInfo -Name 'CpuHibrida'
        if ($null -ne $hibrida -and $null -ne $sysHibrida -and ([bool]$hibrida -ne [bool]$sysHibrida)) {
            if ([bool]$hibrida) { $motivos.Add((Get-AkariText -Key 'requisito.cpuHibrida.sim')) } else { $motivos.Add((Get-AkariText -Key 'requisito.cpuHibrida.nao')) }
        }
        $build = Get-AkariInternalMember -Object $Requisitos -Name 'buildMin'
        $sysBuild = Get-AkariInternalMember -Object $SystemInfo -Name 'Build'
        if ($null -ne $build -and $null -ne $sysBuild -and ([int]$sysBuild -lt [int]$build)) {
            $motivos.Add((Get-AkariText -Key 'requisito.buildMin' -Arguments @($build)))
        }
        $note = Get-AkariInternalMember -Object $Requisitos -Name 'notebook'
        $sysNote = Get-AkariInternalMember -Object $SystemInfo -Name 'Notebook'
        if ($null -ne $note -and $null -ne $sysNote -and ([bool]$note -ne [bool]$sysNote)) {
            if ([bool]$note) { $motivos.Add((Get-AkariText -Key 'requisito.notebook.sim')) } else { $motivos.Add((Get-AkariText -Key 'requisito.notebook.nao')) }
        }
    }
    return [pscustomobject]@{ Atende = ($motivos.Count -eq 0); Motivos = [string[]]$motivos.ToArray() }
}

function Test-AkariInternalIsInteger {
    param([object]$Value)
    if ($null -eq $Value -or $Value -is [bool]) { return $false }
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [uint32] -or $Value -is [uint64] -or $Value -is [int16] -or $Value -is [byte]) { return $true }
    if ($Value -is [decimal] -or $Value -is [double]) { return ([math]::Floor([double]$Value) -eq [double]$Value) }
    return $false
}

function Test-AkariInternalRegistryValueShape {
    # Same value rules as the schema for registry[].value
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Type, [AllowNull()][AllowEmptyCollection()][AllowEmptyString()][object]$Value)
    switch ($Type) {
        'DWord' { return ((Test-AkariInternalIsInteger -Value $Value) -and [double]$Value -ge 0 -and [double]$Value -le 4294967295) }
        'QWord' {
            if (Test-AkariInternalIsInteger -Value $Value) { return ([double]$Value -ge 0) }
            return ($Value -is [string] -and $Value -match '^0x[0-9a-fA-F]{1,16}$')
        }
        'String' { return ($Value -is [string]) }
        'ExpandString' { return ($Value -is [string]) }
        'MultiString' { return ($Value -is [array] -and @($Value | Where-Object { $_ -isnot [string] }).Count -eq 0) }
        'Binary' { return ($Value -is [string] -and $Value -match '^([0-9a-fA-F]{2}(,[0-9a-fA-F]{2})*)?$') }
    }
    return $false
}

function Test-AkariInternalRequisitoShape {
    # Reason when 'requisitos' is malformed, $null when valid or absent
    [CmdletBinding()]
    param([AllowNull()][object]$Requisitos)
    if ($null -eq $Requisitos) { return $null }
    if ($Requisitos -is [string] -or $Requisitos -is [array]) { return "invalid 'requisitos'" }
    foreach ($p in $Requisitos.psobject.Properties) {
        switch ($p.Name) {
            'ramMinGB' { if (-not (Test-AkariInternalIsInteger -Value $p.Value)) { return "invalid 'requisitos.ramMinGB'" } }
            'buildMin' { if (-not (Test-AkariInternalIsInteger -Value $p.Value)) { return "invalid 'requisitos.buildMin'" } }
            'edicao' { if (@('Pro', 'Home') -cnotcontains $p.Value) { return "invalid 'requisitos.edicao'" } }
            'gpu' { if (@(@($p.Value) | Where-Object { @('nvidia', 'amd', 'intel') -notcontains $_ }).Count -gt 0 -or @($p.Value).Count -eq 0) { return "invalid 'requisitos.gpu'" } }
            'cpuHibrida' { if ($p.Value -isnot [bool]) { return "invalid 'requisitos.cpuHibrida'" } }
            'notebook' { if ($p.Value -isnot [bool]) { return "invalid 'requisitos.notebook'" } }
            default { return ("unknown requirement '{0}'" -f $p.Name) }
        }
    }
    return $null
}

function Test-AkariInternalAsset {
    # Reason when an asset reference is invalid, $null when it exists inside assets/
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Field, [AllowNull()][object]$Value, [Parameter(Mandatory)][string]$Pattern, [switch]$Required)
    if ($null -eq $Value -or [string]$Value -eq '') {
        if ($Required) { return ("missing field '{0}'" -f $Field) }
        return $null
    }
    if ($Value -isnot [string] -or $Value -notmatch $Pattern) { return ("invalid '{0}'" -f $Field) }
    try {
        $full = Resolve-AkariAssetPath -RelativePath $Value
    } catch {
        return ("'{0}' outside assets/" -f $Field)
    }
    if (-not [System.IO.File]::Exists($full)) { return ("file not found '{0}'" -f $Value) }
    return $null
}

function Get-AkariInternalMissingField {
    # First required field missing, or $null
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Item, [Parameter(Mandatory)][string[]]$Fields)
    foreach ($f in $Fields) {
        if (-not (Test-AkariInternalMember -Object $Item -Name $f)) { return ("missing field '{0}'" -f $f) }
        if ($null -eq (Get-AkariInternalMember -Object $Item -Name $f)) { return ("missing field '{0}'" -f $f) }
    }
    return $null
}

function Test-AkariInternalRegistryEntry {
    # Reason when a registry entry is invalid, $null when valid
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Entry, [Parameter(Mandatory)][int]$Index)
    $where = 'registry[{0}]' -f $Index
    $path = Get-AkariInternalMember -Object $Entry -Name 'path'
    if ($path -isnot [string] -or $path -notmatch '^(HKLM|HKCU):\\[^\\]+(\\[^\\]+)*$') { return "invalid '$where.path'" }
    $name = Get-AkariInternalMember -Object $Entry -Name 'name'
    if ($name -isnot [string] -or $name.Length -eq 0) { return "invalid '$where.name'" }
    if (-not (Test-AkariInternalMember -Object $Entry -Name 'padrao')) { return "missing field '$where.padrao'" }
    $padrao = Get-AkariInternalMember -Object $Entry -Name 'padrao'
    if ($null -eq $padrao -or $padrao -is [string] -or $padrao -is [array]) { return "invalid '$where.padrao'" }
    $hasValue = Test-AkariInternalMember -Object $padrao -Name 'value'
    $ausente = (Get-AkariInternalMember -Object $padrao -Name 'ausente') -eq $true
    if (-not $hasValue -and -not $ausente) { return "invalid '$where.padrao'" }
    $padraoType = Get-AkariInternalMember -Object $padrao -Name 'type'
    $types = @('DWord', 'QWord', 'String', 'ExpandString', 'MultiString', 'Binary')
    if ($null -ne $padraoType -and $types -cnotcontains $padraoType) { return "invalid '$where.padrao.type'" }

    $remover = (Get-AkariInternalMember -Object $Entry -Name 'remover') -eq $true
    $type = Get-AkariInternalMember -Object $Entry -Name 'type'
    if ($remover) {
        if ((Test-AkariInternalMember -Object $Entry -Name 'type') -or (Test-AkariInternalMember -Object $Entry -Name 'value')) { return "'$where' remover with type/value" }
        if ($hasValue -and $null -eq $padraoType) { return "'$where.padrao' needs type" }
    } else {
        if ($types -cnotcontains $type) { return "invalid '$where.type'" }
        if (-not (Test-AkariInternalMember -Object $Entry -Name 'value')) { return "missing field '$where.value'" }
        if (-not (Test-AkariInternalRegistryValueShape -Type $type -Value (Get-AkariInternalMember -Object $Entry -Name 'value'))) { return "invalid '$where.value'" }
    }
    if ($hasValue) {
        $t = $padraoType
        if ($null -eq $t) { $t = $type }
        if (-not (Test-AkariInternalRegistryValueShape -Type $t -Value (Get-AkariInternalMember -Object $padrao -Name 'value'))) { return "invalid '$where.padrao.value'" }
    }
    return $null
}

function Test-AkariInternalTweak {
    # Reason when a tweak is invalid, $null when valid (ARCHITECTURE 8.1 / 8.3)
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Tweak)
    $miss = Get-AkariInternalMissingField -Item $Tweak -Fields @('id', 'nome', 'descricao', 'oQueMuda', 'comoDesfazer', 'categoria', 'tipo', 'risco', 'reiniciar', 'reversivel')
    if ($miss) { return $miss }
    $keyRx = '^[a-z][a-zA-Z0-9-]*(\.[a-zA-Z0-9-]+)+$'
    foreach ($f in @('nome', 'descricao', 'oQueMuda', 'comoDesfazer')) {
        if ([string]$Tweak.$f -notmatch $keyRx) { return ("invalid '{0}'" -f $f) }
    }
    $categorias = @('desempenho', 'jogos', 'entrada', 'privacidade', 'rede', 'energia', 'visual', 'servicos', 'politicas', 'apps', 'limpeza')
    if ($categorias -cnotcontains $Tweak.categoria) { return "invalid 'categoria'" }
    if (@('registry', 'regfile', 'ps1', 'bat', 'service') -cnotcontains $Tweak.tipo) { return "invalid 'tipo'" }
    if (@('baixo', 'medio', 'alto') -cnotcontains $Tweak.risco) { return "invalid 'risco'" }
    foreach ($f in @('reiniciar', 'reversivel')) { if ($Tweak.$f -isnot [bool]) { return ("invalid '{0}'" -f $f) } }
    foreach ($f in @('experimental', 'avancado')) {
        if ((Test-AkariInternalMember -Object $Tweak -Name $f) -and ($Tweak.$f -isnot [bool])) { return ("invalid '{0}'" -f $f) }
    }
    $req = Test-AkariInternalRequisitoShape -Requisitos (Get-AkariInternalMember -Object $Tweak -Name 'requisitos')
    if ($req) { return $req }

    $tipo = [string]$Tweak.tipo
    $assetRx = '^tweaks/[a-z0-9][a-z0-9._-]*\.(ps1|bat|cmd|reg)$'
    $allowed = @{
        registry = @('registry')
        regfile  = @('arquivo', 'desfazer', 'detect')
        ps1      = @('aplicar', 'desfazer', 'detect', 'opcoes', 'timeoutSeg')
        bat      = @('aplicar', 'desfazer', 'detect', 'timeoutSeg')
        service  = @('servicos')
    }
    foreach ($f in @('registry', 'arquivo', 'aplicar', 'desfazer', 'detect', 'servicos', 'opcoes', 'timeoutSeg')) {
        if ((Test-AkariInternalMember -Object $Tweak -Name $f) -and ($allowed[$tipo] -notcontains $f)) { return ("field '{0}' not allowed for tipo {1}" -f $f, $tipo) }
    }
    switch ($tipo) {
        'registry' {
            $entries = Get-AkariInternalMember -Object $Tweak -Name 'registry'
            if ($null -eq $entries -or $entries -isnot [array] -or $entries.Count -eq 0) { return "missing field 'registry'" }
            for ($i = 0; $i -lt $entries.Count; $i++) {
                $r = Test-AkariInternalRegistryEntry -Entry $entries[$i] -Index $i
                if ($r) { return $r }
            }
        }
        'regfile' {
            foreach ($f in @('arquivo', 'desfazer', 'detect')) {
                $v = Get-AkariInternalMember -Object $Tweak -Name $f
                if ($null -ne $v -and ([string]$v -notmatch $assetRx)) { return ("invalid '{0}'" -f $f) }
            }
            $r = Test-AkariInternalAsset -Field 'arquivo' -Value (Get-AkariInternalMember -Object $Tweak -Name 'arquivo') -Pattern '\.reg$' -Required
            if ($r) { return $r }
            $r = Test-AkariInternalAsset -Field 'desfazer' -Value (Get-AkariInternalMember -Object $Tweak -Name 'desfazer') -Pattern '\.reg$'
            if ($r) { return $r }
            $r = Test-AkariInternalAsset -Field 'detect' -Value (Get-AkariInternalMember -Object $Tweak -Name 'detect') -Pattern '\.ps1$'
            if ($r) { return $r }
        }
        { $_ -eq 'ps1' -or $_ -eq 'bat' } {
            $ext = '\.ps1$'
            if ($tipo -eq 'bat') { $ext = '\.(bat|cmd)$' }
            foreach ($f in @('aplicar', 'desfazer', 'detect')) {
                $v = Get-AkariInternalMember -Object $Tweak -Name $f
                if ($null -ne $v -and ([string]$v -notmatch $assetRx)) { return ("invalid '{0}'" -f $f) }
                $pattern = $ext
                if ($f -eq 'detect') { $pattern = '\.ps1$' }
                $r = Test-AkariInternalAsset -Field $f -Value $v -Pattern $pattern -Required:($f -eq 'aplicar')
                if ($r) { return $r }
            }
            if ($Tweak.reversivel -and $null -eq (Get-AkariInternalMember -Object $Tweak -Name 'desfazer')) { return "reversivel requires 'desfazer'" }
            $r = Test-AkariInternalAsset -Field 'detect' -Value (Get-AkariInternalMember -Object $Tweak -Name 'detect') -Pattern '\.ps1$'
            if ($r) { return $r }
            $timeout = Get-AkariInternalMember -Object $Tweak -Name 'timeoutSeg'
            if ($null -ne $timeout -and (-not (Test-AkariInternalIsInteger -Value $timeout) -or $timeout -lt 10 -or $timeout -gt 7200)) { return "invalid 'timeoutSeg'" }
            $opcoes = Get-AkariInternalMember -Object $Tweak -Name 'opcoes'
            if ($null -ne $opcoes) {
                if ($opcoes -isnot [array] -or $opcoes.Count -lt 2) { return "invalid 'opcoes'" }
                $seen = @{}
                foreach ($o in $opcoes) {
                    $oid = Get-AkariInternalMember -Object $o -Name 'id'
                    $onome = Get-AkariInternalMember -Object $o -Name 'nome'
                    if ($oid -isnot [string] -or $oid -notmatch '^[a-z0-9]+(-[a-z0-9]+)*$' -or $seen.ContainsKey($oid)) { return "invalid 'opcoes.id'" }
                    if ($onome -isnot [string] -or $onome -notmatch $keyRx) { return "invalid 'opcoes.nome'" }
                    $seen[$oid] = $true
                }
            }
        }
        'service' {
            $svcs = Get-AkariInternalMember -Object $Tweak -Name 'servicos'
            if ($null -eq $svcs -or $svcs -isnot [array] -or $svcs.Count -eq 0) { return "missing field 'servicos'" }
            $startups = @('Disabled', 'Manual', 'Automatic', 'AutomaticDelayed')
            foreach ($s in $svcs) {
                $n = Get-AkariInternalMember -Object $s -Name 'nome'
                if ($n -isnot [string] -or $n -notmatch '^[A-Za-z0-9_.-]+$') { return "invalid 'servicos.nome'" }
                if ($startups -cnotcontains (Get-AkariInternalMember -Object $s -Name 'startup')) { return "invalid 'servicos.startup'" }
                if ($startups -cnotcontains (Get-AkariInternalMember -Object $s -Name 'padrao')) { return "invalid 'servicos.padrao'" }
                $parar = Get-AkariInternalMember -Object $s -Name 'parar'
                if ($null -ne $parar -and $parar -isnot [bool]) { return "invalid 'servicos.parar'" }
            }
        }
    }
    return $null
}

function Get-AkariInternalTweakPrefix {
    # Log prefix of a tweak type
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][string]$Tipo)
    switch ($Tipo) {
        'registry' { return 'reg' }
        'regfile' { return 'reg' }
        'ps1' { return 'ps1' }
        'bat' { return 'bat' }
        'service' { return 'svc' }
    }
    return 'reg'
}

function Read-AkariInternalManifestFile {
    # Parsed file (versao 1) or $null with a warning
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$File, [Parameter(Mandatory)][object]$Context)
    $path = Join-Path $Root $File
    if (-not [System.IO.File]::Exists($path)) {
        Add-AkariInternalManifestWarning -Context $Context -Key 'log.msg.manifesto.erroArquivo' -Arguments @($File, 'file not found')
        return $null
    }
    try {
        $json = Read-AkariJson -Path $path
    } catch {
        Add-AkariInternalManifestWarning -Context $Context -Key 'log.msg.manifesto.erroArquivo' -Arguments @($File, $_.Exception.Message)
        return $null
    }
    if ((Get-AkariInternalMember -Object $json -Name 'versao') -ne 1) {
        Add-AkariInternalManifestWarning -Context $Context -Key 'log.msg.manifesto.erroArquivo' -Arguments @($File, "'versao' must be 1")
        return $null
    }
    return $json
}

function Add-AkariInternalManifestWarning {
    # Records (and logs unless quiet) one manifest warning
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Context, [Parameter(Mandatory)][string]$Key, [object[]]$Arguments = @())
    $text = Get-AkariText -Key $Key -Arguments $Arguments
    $Context.Avisos.Add($text)
    if (-not $Context.Quiet) { Write-AkariLog -Level AVISO -Message $text }
}

function Test-AkariInternalManifestKey {
    # Missing i18n keys only warn: the item still appears with [key]
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Context, [AllowNull()][object[]]$Keys)
    foreach ($k in @($Keys)) {
        if ($null -eq $k -or [string]$k -eq '') { continue }
        if (-not $Context.CheckedKeys.Add([string]$k)) { continue }
        $known = $false
        if ($null -ne $Context.I18n) { $known = $Context.I18n.Strings.ContainsKey([string]$k) -or $Context.I18n.Fallback.ContainsKey([string]$k) }
        if (-not $known) {
            $Context.Avisos.Add((Get-AkariText -Key 'log.msg.i18n.chaveFaltando' -Arguments @([string]$k)))
            if (-not $Context.Quiet) { [void](Get-AkariText -Key ([string]$k)) }
        }
    }
}

function Get-AkariInternalItemList {
    # Array member of a manifest file (empty array when absent or invalid)
    [CmdletBinding()]
    param([AllowNull()][object]$Json, [Parameter(Mandatory)][string]$Name)
    $v = Get-AkariInternalMember -Object $Json -Name $Name
    if ($null -eq $v) { return @() }
    return @($v)
}

function Add-AkariInternalNote {
    # Adds or replaces a NoteProperty
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Object, [Parameter(Mandatory)][string]$Name, [AllowNull()][AllowEmptyCollection()][object]$Value)
    # psobject.Properties directly: Add-Member costs ~1 ms per call and the import runs on the UI thread
    $props = $Object.psobject.Properties
    if ($null -ne $props[$Name]) { $props.Remove($Name) }
    $props.Add([System.Management.Automation.PSNoteProperty]::new($Name, $Value))
}

function Get-AkariAtalhoTargetError {
    <#
    .SYNOPSIS
        Checks the target of an atalhos.json item against the allowlist (22.1.5); '' when it
        may be opened, otherwise the technical reason.
    .DESCRIPTION
        uri: only ms-settings:<page> (lower case) or windowsdefender:, without arguments.
        comando: a .msc or .cpl file name without arguments, or one of the programs of the
        allowlist with its own argument rule: control.exe only '<name>.cpl', perfmon.exe only
        '/res', the other programs no arguments. Every pattern is anchored with \z (a trailing
        newline does not pass). Used by the manifest loader (first gate) and again by the
        Scripts page right before Start-Process.
    .PARAMETER Tipo
        uri or comando.
    .PARAMETER Alvo
        Target (uri or file name of %SystemRoot%\System32).
    .PARAMETER Argumentos
        Arguments string or $null.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()][object]$Tipo,
        [AllowNull()][object]$Alvo,
        [AllowNull()][object]$Argumentos
    )
    if ($Alvo -isnot [string] -or -not $Alvo) { return "invalid 'alvo'" }
    if ($null -ne $Argumentos -and $Argumentos -isnot [string]) { return "invalid 'argumentos'" }
    if ($Tipo -ceq 'uri') {
        if ($Alvo -cnotmatch '^(ms-settings:[a-z0-9-]*|windowsdefender:)\z') { return "invalid 'alvo'" }
        if ($null -ne $Argumentos) { return "invalid 'argumentos'" }
        return ''
    }
    if ($Tipo -cne 'comando') { return "invalid 'tipo'" }
    if ($Alvo -match '^[A-Za-z0-9_-]+\.(msc|cpl)\z') {
        if ($null -ne $Argumentos) { return "invalid 'argumentos'" }
        return ''
    }
    # Programs of System32 the shortcuts use today; $null = no arguments
    $allow = @{
        'control.exe'                     = '^[a-z0-9]+\.cpl\z'
        'perfmon.exe'                     = '^/res\z'
        'SystemPropertiesPerformance.exe' = $null
        'SystemPropertiesProtection.exe'  = $null
        'rstrui.exe'                      = $null
        'Taskmgr.exe'                     = $null
        'dxdiag.exe'                      = $null
        'cleanmgr.exe'                    = $null
        'msconfig.exe'                    = $null
        'regedt32.exe'                    = $null
    }
    if ($Alvo -notmatch '^[A-Za-z0-9_-]+\.exe\z' -or -not $allow.ContainsKey($Alvo)) { return "invalid 'alvo'" }
    $rule = $allow[$Alvo]
    if ($null -eq $rule) {
        if ($null -ne $Argumentos) { return "invalid 'argumentos'" }
        return ''
    }
    if ($null -eq $Argumentos -or $Argumentos -cnotmatch $rule) { return "invalid 'argumentos'" }
    return ''
}

function Test-AkariInternalCheck {
    # Reason why an item of diagnostico.json is invalid, or $null. The links must point to
    # tweaks and shortcuts already accepted, so the page never opens an unchecked target.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Check, [Parameter(Mandatory)][object]$Tweak, [Parameter(Mandatory)][hashtable]$Atalho)
    $miss = Get-AkariInternalMissingField -Item $Check -Fields @('id', 'categoria', 'titulo', 'porQueImporta', 'comoResolver', 'severidadeSeFalhar', 'custo', 'requerAdmin')
    if ($miss) { return $miss }
    if ($Check.categoria -cnotin 'estabilidade', 'hardware', 'jogo', 'atualizacoes') { return "invalid 'categoria'" }
    if ($Check.severidadeSeFalhar -cnotin 'atencao', 'conferir') { return "invalid 'severidadeSeFalhar'" }
    if ($Check.custo -cnotin 'rapido', 'profundo') { return "invalid 'custo'" }
    if ($Check.requerAdmin -isnot [bool]) { return "invalid 'requerAdmin'" }
    foreach ($t in (Get-AkariInternalItemList -Json $Check -Name 'tweaks')) {
        if (-not $Tweak.ContainsKey([string]$t)) { return ('unknown tweak: ' + $t) }
    }
    $open = @(Get-AkariInternalItemList -Json $Check -Name 'abrir')
    if ($open.Count -gt 2) { return "invalid 'abrir'" }
    foreach ($a in $open) {
        $alvo = [string](Get-AkariInternalMember -Object $a -Name 'alvo')
        switch -CaseSensitive ([string](Get-AkariInternalMember -Object $a -Name 'tipo')) {
            'atalho' { if (-not $Atalho.ContainsKey($alvo)) { return ('unknown shortcut: ' + $alvo) } }
            'pagina' { if ($alvo -cnotin 'Tweaks', 'Apps', 'Gpu', 'Scripts') { return "invalid 'abrir'" } }
            default { return "invalid 'abrir'" }
        }
    }
    $guia = Get-AkariInternalMember -Object $Check -Name 'guia'
    if ($null -ne $guia -and ($guia -isnot [string] -or $guia -cnotmatch '^[a-z0-9]+(-[a-z0-9]+)*\z')) { return "invalid 'guia'" }
    $limite = Get-AkariInternalMember -Object $Check -Name 'timeoutSeg'
    if ($null -ne $limite -and (-not (Test-AkariInternalIsInteger -Value $limite) -or $limite -lt 1 -or $limite -gt 600)) { return "invalid 'timeoutSeg'" }
    return $null
}

function Import-AkariInternalManifest {
    # Worker-safe import; -Quiet does not write to the log
    [CmdletBinding()]
    param([AllowNull()][object]$SystemInfo, [string]$ConfigRoot, [switch]$Quiet)
    $root = $ConfigRoot
    if (-not $root) { $root = Get-AkariPath -Name Config }
    $ctx = [pscustomobject]@{
        Avisos      = [System.Collections.Generic.List[string]]::new()
        Quiet       = [bool]$Quiet
        CheckedKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        I18n        = (Get-AkariInternalI18nState)
    }
    $idRx = '^[a-z0-9]+(-[a-z0-9]+)*$'

    # --- tweaks
    $tweaks = [System.Collections.Generic.List[object]]::new()
    $byId = [System.Collections.Generic.Dictionary[string,object]]::new([System.StringComparer]::Ordinal)
    $json = Read-AkariInternalManifestFile -Root $root -File 'tweaks.json' -Context $ctx
    $ordem = 0
    foreach ($t in (Get-AkariInternalItemList -Json $json -Name 'tweaks')) {
        $id = [string](Get-AkariInternalMember -Object $t -Name 'id')
        $reason = $null
        if ($id -notmatch $idRx) { $reason = "invalid 'id'" }
        elseif ($byId.ContainsKey($id)) { $reason = 'duplicate id' }
        else { $reason = Test-AkariInternalTweak -Tweak $t }
        if ($reason) {
            Add-AkariInternalManifestWarning -Context $ctx -Key 'log.msg.manifesto.itemInvalido' -Arguments @('tweaks.json', $id, $reason)
            continue
        }
        $keys = @($t.nome, $t.descricao, $t.oQueMuda, $t.comoDesfazer) + @(Get-AkariInternalItemList -Json $t -Name 'opcoes' | ForEach-Object { $_.nome })
        Test-AkariInternalManifestKey -Context $ctx -Keys $keys
        $req = Test-AkariRequirement -Requisitos (Get-AkariInternalMember -Object $t -Name 'requisitos') -SystemInfo $SystemInfo
        Add-AkariInternalNote -Object $t -Name 'Prefixo' -Value (Get-AkariInternalTweakPrefix -Tipo $t.tipo)
        Add-AkariInternalNote -Object $t -Name 'Presets' -Value ([string[]]@())
        Add-AkariInternalNote -Object $t -Name 'Visivel' -Value $req.Atende
        Add-AkariInternalNote -Object $t -Name 'Motivos' -Value $req.Motivos
        Add-AkariInternalNote -Object $t -Name 'Ordem' -Value $ordem
        $ordem++
        $tweaks.Add($t)
        $byId[$id] = $t
    }

    # --- presets
    $presets = [System.Collections.Generic.List[object]]::new()
    $json = Read-AkariInternalManifestFile -Root $root -File 'presets.json' -Context $ctx
    $presetIds = @{}
    foreach ($p in (Get-AkariInternalItemList -Json $json -Name 'presets')) {
        $pidValue = [string](Get-AkariInternalMember -Object $p -Name 'id')
        $reason = Get-AkariInternalMissingField -Item $p -Fields @('id', 'nome', 'descricao', 'risco', 'revisar', 'itens')
        if (-not $reason) {
            if (@('seguro', 'gamer', 'extremo') -cnotcontains $pidValue) { $reason = "invalid 'id'" }
            elseif ($presetIds.ContainsKey($pidValue)) { $reason = 'duplicate id' }
            elseif (@('baixo', 'medio', 'alto') -cnotcontains $p.risco) { $reason = "invalid 'risco'" }
            elseif ($p.revisar -isnot [bool]) { $reason = "invalid 'revisar'" }
        }
        if ($reason) {
            Add-AkariInternalManifestWarning -Context $ctx -Key 'log.msg.manifesto.itemInvalido' -Arguments @('presets.json', $pidValue, $reason)
            continue
        }
        $presetIds[$pidValue] = $true
        Test-AkariInternalManifestKey -Context $ctx -Keys @($p.nome, $p.descricao)
        $kept = [System.Collections.Generic.List[string]]::new()
        foreach ($itemId in @($p.itens)) {
            $sid = [string]$itemId
            if (-not $byId.ContainsKey($sid)) {
                Add-AkariInternalManifestWarning -Context $ctx -Key 'log.msg.manifesto.itemInvalido' -Arguments @('presets.json', ($pidValue + ':' + $sid), 'unknown tweak')
                continue
            }
            $tw = $byId[$sid]
            if ($null -ne (Get-AkariInternalMember -Object $tw -Name 'opcoes')) {
                Add-AkariInternalManifestWarning -Context $ctx -Key 'log.msg.manifesto.itemInvalido' -Arguments @('presets.json', ($pidValue + ':' + $sid), 'item with opcoes')
                continue
            }
            if ($pidValue -ne 'extremo') {
                $why = $null
                if ($tw.risco -eq 'alto') { $why = 'risco alto' }
                elseif ((Get-AkariInternalMember -Object $tw -Name 'experimental') -eq $true) { $why = 'experimental' }
                elseif ((Get-AkariInternalMember -Object $tw -Name 'avancado') -eq $true) { $why = 'avancado' }
                if ($why) {
                    Add-AkariInternalManifestWarning -Context $ctx -Key 'log.msg.manifesto.itemInvalido' -Arguments @('presets.json', ($pidValue + ':' + $sid), $why)
                    continue
                }
            }
            if (-not $kept.Contains($sid)) { $kept.Add($sid) }
        }
        $keptSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        foreach ($k in $kept) { [void]$keptSet.Add($k) }
        $visible = @($tweaks | Where-Object { $_.Visivel -and $keptSet.Contains([string]$_.id) })
        foreach ($tw in @($tweaks | Where-Object { $keptSet.Contains([string]$_.id) })) {
            $tw.Presets = [string[]](@($tw.Presets) + $pidValue)
        }
        Add-AkariInternalNote -Object $p -Name 'itens' -Value ([string[]]$kept.ToArray())
        Add-AkariInternalNote -Object $p -Name 'ItensVisiveis' -Value ([string[]]@($visible | ForEach-Object { [string]$_.id }))
        Add-AkariInternalNote -Object $p -Name 'RequerReinicio' -Value (@($visible | Where-Object { $_.reiniciar }).Count -gt 0)
        $presets.Add($p)
    }

    # --- apps
    $apps = [System.Collections.Generic.List[object]]::new()
    $appIds = @{}
    $json = Read-AkariInternalManifestFile -Root $root -File 'apps.json' -Context $ctx
    foreach ($a in (Get-AkariInternalItemList -Json $json -Name 'apps')) {
        $aid = [string](Get-AkariInternalMember -Object $a -Name 'id')
        $reason = Get-AkariInternalMissingField -Item $a -Fields @('id', 'nome', 'categoria', 'fonte')
        if (-not $reason) {
            $url = Get-AkariInternalMember -Object $a -Name 'url'
            $site = Get-AkariInternalMember -Object $a -Name 'site'
            $sha = Get-AkariInternalMember -Object $a -Name 'sha256'
            if ($appIds.ContainsKey($aid)) { $reason = 'duplicate id' }
            elseif (@('navegadores', 'jogos', 'dev', 'utilitarios', 'midia', 'ferramentas') -cnotcontains $a.categoria) { $reason = "invalid 'categoria'" }
            elseif ($a.fonte -eq 'winget') { if ($aid -notmatch '^[A-Za-z0-9][A-Za-z0-9_+-]*(\.[A-Za-z0-9_+-]+)+$' -or $null -ne $url -or $null -ne $sha) { $reason = 'invalid winget app' } }
            elseif ($a.fonte -eq 'msstore') { if ($aid -cnotmatch '^[A-Z0-9]{12}$' -or $null -ne $url -or $null -ne $sha) { $reason = 'invalid msstore app' } }
            elseif ($a.fonte -eq 'url') {
                if ($aid -notmatch $idRx) { $reason = "invalid 'id'" }
                elseif ($null -ne $url) {
                    if ($url -notmatch '^https://\S+$' -or $sha -notmatch '^[a-fA-F0-9]{64}$') { $reason = "'url' requires https and sha256" }
                } elseif ($null -eq $site -or $site -notmatch '^https://\S+$') { $reason = "missing field 'site'" }
            } else { $reason = "invalid 'fonte'" }
        }
        if ($reason) {
            Add-AkariInternalManifestWarning -Context $ctx -Key 'log.msg.manifesto.itemInvalido' -Arguments @('apps.json', $aid, $reason)
            continue
        }
        $appIds[$aid] = $true
        Test-AkariInternalManifestKey -Context $ctx -Keys @((Get-AkariInternalMember -Object $a -Name 'nota'))
        $apps.Add($a)
    }

    # --- gpu
    $perfis = [System.Collections.Generic.List[object]]::new()
    $amdTweaks = [System.Collections.Generic.List[string]]::new()
    $guia = [System.Collections.Generic.List[object]]::new()
    $json = Read-AkariInternalManifestFile -Root $root -File 'gpu.json' -Context $ctx
    $nvidia = Get-AkariInternalMember -Object $json -Name 'nvidia'
    $amd = Get-AkariInternalMember -Object $json -Name 'amd'
    $perfilIds = @{}
    foreach ($pf in (Get-AkariInternalItemList -Json $nvidia -Name 'perfis')) {
        $fid = [string](Get-AkariInternalMember -Object $pf -Name 'id')
        $reason = Get-AkariInternalMissingField -Item $pf -Fields @('id', 'nome', 'descricao', 'arquivo', 'risco', 'resumo')
        if (-not $reason) {
            if ($fid -notmatch $idRx -or $perfilIds.ContainsKey($fid)) { $reason = "invalid 'id'" }
            elseif (@('baixo', 'medio', 'alto') -cnotcontains $pf.risco) { $reason = "invalid 'risco'" }
            else { $reason = Test-AkariInternalAsset -Field 'arquivo' -Value $pf.arquivo -Pattern '^nvidia/[a-z0-9][a-z0-9._-]*\.nip$' -Required }
        }
        if ($reason) {
            Add-AkariInternalManifestWarning -Context $ctx -Key 'log.msg.manifesto.itemInvalido' -Arguments @('gpu.json', $fid, $reason)
            continue
        }
        $perfilIds[$fid] = $true
        Test-AkariInternalManifestKey -Context $ctx -Keys (@($pf.nome, $pf.descricao) + @($pf.resumo))
        $perfis.Add($pf)
    }
    foreach ($tid in (Get-AkariInternalItemList -Json $amd -Name 'tweaks')) {
        if ($byId.ContainsKey([string]$tid)) { $amdTweaks.Add([string]$tid) }
        else { Add-AkariInternalManifestWarning -Context $ctx -Key 'log.msg.manifesto.itemInvalido' -Arguments @('gpu.json', [string]$tid, 'unknown tweak') }
    }
    foreach ($g in (Get-AkariInternalItemList -Json $amd -Name 'guia')) {
        $gid = [string](Get-AkariInternalMember -Object $g -Name 'id')
        $reason = Get-AkariInternalMissingField -Item $g -Fields @('id', 'secao', 'titulo', 'valor', 'porque')
        if ($reason) {
            Add-AkariInternalManifestWarning -Context $ctx -Key 'log.msg.manifesto.itemInvalido' -Arguments @('gpu.json', $gid, $reason)
            continue
        }
        Test-AkariInternalManifestKey -Context $ctx -Keys @($g.secao, $g.titulo, $g.valor, $g.porque)
        $guia.Add($g)
    }
    $gpuObj = [pscustomobject]@{
        nvidia = [pscustomobject]@{ perfis = $perfis.ToArray() }
        amd    = [pscustomobject]@{ tweaks = [string[]]$amdTweaks.ToArray(); guia = $guia.ToArray() }
    }

    # --- scripts
    $scripts = [System.Collections.Generic.List[object]]::new()
    $scriptIds = @{}
    $json = Read-AkariInternalManifestFile -Root $root -File 'scripts.json' -Context $ctx
    foreach ($s in (Get-AkariInternalItemList -Json $json -Name 'scripts')) {
        $sidValue = [string](Get-AkariInternalMember -Object $s -Name 'id')
        $reason = Get-AkariInternalMissingField -Item $s -Fields @('id', 'arquivo', 'descricao', 'risco', 'reiniciar', 'reversivel', 'secao')
        if (-not $reason) {
            if ($sidValue -notmatch $idRx) { $reason = "invalid 'id'" }
            elseif ($scriptIds.ContainsKey($sidValue)) { $reason = 'duplicate id' }
            elseif (@('baixo', 'medio', 'alto') -cnotcontains $s.risco) { $reason = "invalid 'risco'" }
            elseif (@('scripts', 'manutencao') -cnotcontains $s.secao) { $reason = "invalid 'secao'" }
            elseif ($s.reiniciar -isnot [bool] -or $s.reversivel -isnot [bool]) { $reason = "invalid 'reiniciar/reversivel'" }
            else {
                $reason = Test-AkariInternalAsset -Field 'arquivo' -Value $s.arquivo -Pattern '^scripts/[a-z0-9][a-z0-9._-]*\.(ps1|bat|cmd)$' -Required
                if (-not $reason) { $reason = Test-AkariInternalRequisitoShape -Requisitos (Get-AkariInternalMember -Object $s -Name 'requisitos') }
                $argsValue = Get-AkariInternalMember -Object $s -Name 'argumentos'
                if (-not $reason -and $null -ne $argsValue -and @(@($argsValue) | Where-Object { $_ -isnot [string] -or $_ -notmatch '^-?[A-Za-z0-9._:=]+$' }).Count -gt 0) { $reason = "invalid 'argumentos'" }
                $timeout = Get-AkariInternalMember -Object $s -Name 'timeoutSeg'
                if (-not $reason -and $null -ne $timeout -and (-not (Test-AkariInternalIsInteger -Value $timeout) -or $timeout -lt 10 -or $timeout -gt 7200)) { $reason = "invalid 'timeoutSeg'" }
            }
        }
        if ($reason) {
            Add-AkariInternalManifestWarning -Context $ctx -Key 'log.msg.manifesto.itemInvalido' -Arguments @('scripts.json', $sidValue, $reason)
            continue
        }
        $scriptIds[$sidValue] = $true
        Test-AkariInternalManifestKey -Context $ctx -Keys @((Get-AkariInternalMember -Object $s -Name 'nome'), $s.descricao, (Get-AkariInternalMember -Object $s -Name 'nota'), (Get-AkariInternalMember -Object $s -Name 'comoDesfazer'))
        $req = Test-AkariRequirement -Requisitos (Get-AkariInternalMember -Object $s -Name 'requisitos') -SystemInfo $SystemInfo
        Add-AkariInternalNote -Object $s -Name 'Visivel' -Value $req.Atende
        Add-AkariInternalNote -Object $s -Name 'Motivos' -Value $req.Motivos
        $scripts.Add($s)
    }

    # --- atalhos
    $atalhos = [System.Collections.Generic.List[object]]::new()
    $atalhoIds = @{}
    $json = Read-AkariInternalManifestFile -Root $root -File 'atalhos.json' -Context $ctx
    foreach ($at in (Get-AkariInternalItemList -Json $json -Name 'atalhos')) {
        $atid = [string](Get-AkariInternalMember -Object $at -Name 'id')
        $reason = Get-AkariInternalMissingField -Item $at -Fields @('id', 'nome', 'icone', 'alvo', 'tipo')
        if (-not $reason) {
            $argsValue = Get-AkariInternalMember -Object $at -Name 'argumentos'
            if ($atid -notmatch $idRx -or $atalhoIds.ContainsKey($atid)) { $reason = "invalid 'id'" }
            elseif ($at.icone -isnot [string] -or $at.icone -cnotmatch '^[0-9A-F]{4}\z') { $reason = "invalid 'icone'" }
            else {
                $reason = Get-AkariAtalhoTargetError -Tipo $at.tipo -Alvo $at.alvo -Argumentos $argsValue
            }
            if (-not $reason) { $reason = Test-AkariInternalRequisitoShape -Requisitos (Get-AkariInternalMember -Object $at -Name 'requisitos') }
        }
        if ($reason) {
            Add-AkariInternalManifestWarning -Context $ctx -Key 'log.msg.manifesto.itemInvalido' -Arguments @('atalhos.json', $atid, $reason)
            continue
        }
        $atalhoIds[$atid] = $true
        Test-AkariInternalManifestKey -Context $ctx -Keys @($at.nome)
        $req = Test-AkariRequirement -Requisitos (Get-AkariInternalMember -Object $at -Name 'requisitos') -SystemInfo $SystemInfo
        Add-AkariInternalNote -Object $at -Name 'Visivel' -Value $req.Atende
        Add-AkariInternalNote -Object $at -Name 'Motivos' -Value $req.Motivos
        $atalhos.Add($at)
    }

    # --- diagnostico
    $checagens = [System.Collections.Generic.List[object]]::new()
    $checkIds = @{}
    $json = Read-AkariInternalManifestFile -Root $root -File 'diagnostico.json' -Context $ctx
    foreach ($ck in (Get-AkariInternalItemList -Json $json -Name 'checagens')) {
        $ckid = [string](Get-AkariInternalMember -Object $ck -Name 'id')
        $reason = $null
        if ($ckid -notmatch $idRx -or $checkIds.ContainsKey($ckid)) { $reason = "invalid 'id'" }
        else { $reason = Test-AkariInternalCheck -Check $ck -Tweak $byId -Atalho $atalhoIds }
        if ($reason) {
            Add-AkariInternalManifestWarning -Context $ctx -Key 'log.msg.manifesto.itemInvalido' -Arguments @('diagnostico.json', $ckid, $reason)
            continue
        }
        $checkIds[$ckid] = $true
        Test-AkariInternalManifestKey -Context $ctx -Keys @($ck.titulo, $ck.porQueImporta, $ck.comoResolver)
        $checagens.Add($ck)
    }

    $ordemCategorias = @('desempenho', 'jogos', 'entrada', 'privacidade', 'rede', 'energia', 'visual', 'servicos', 'politicas', 'apps', 'limpeza')
    $categorias = @($ordemCategorias | Where-Object { $c = $_; @($tweaks | Where-Object { $_.Visivel -and $_.categoria -eq $c }).Count -gt 0 })

    $manifest = [pscustomobject]@{
        Tweaks     = $tweaks.ToArray()
        Categorias = [string[]]$categorias
        Presets    = $presets.ToArray()
        Apps       = $apps.ToArray()
        Gpu        = $gpuObj
        Scripts    = $scripts.ToArray()
        Atalhos    = $atalhos.ToArray()
        Diagnostico = $checagens.ToArray()
        Avisos     = [string[]]$ctx.Avisos.ToArray()
        Carregado  = (Get-Date)
    }
    $script:AkariManifestCache = @{ Manifest = $manifest; ById = $byId }

    if (-not $Quiet) {
        Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.manifesto' -Arguments @($tweaks.Count, $apps.Count, $perfis.Count, $scripts.Count))
        $hidden = @($tweaks | Where-Object { -not $_.Visivel }).Count
        if ($hidden -gt 0) { Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.manifesto.ocultos' -Count $hidden) }
    }
    return $manifest
}

function Import-AkariManifest {
    <#
    .SYNOPSIS
        Loads and validates config/*.json; invalid items are ignored with an AVISO (never throws for content).
    .PARAMETER SystemInfo
        Result of Get-AkariSystemInfo (requirements); without it everything is visible.
    .PARAMETER ConfigRoot
        Folder with the JSON files (tests); default Get-AkariPath Config.
    .OUTPUTS
        Manifest { Tweaks; Categorias; Presets; Apps; Gpu; Scripts; Atalhos; Diagnostico; Avisos; Carregado } (also cached).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowNull()][object]$SystemInfo,
        [string]$ConfigRoot
    )
    $ErrorActionPreference = 'Stop'
    try {
        return (Import-AkariInternalManifest -SystemInfo $SystemInfo -ConfigRoot $ConfigRoot)
    } catch {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
        throw
    }
}

function Get-AkariManifest {
    <#
    .SYNOPSIS
        Manifest imported by Import-AkariManifest (throws when not imported).
    .OUTPUTS
        [pscustomobject]
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    $ErrorActionPreference = 'Stop'
    $cache = Get-AkariInternalScriptValue -Name 'AkariManifestCache'
    if ($null -eq $cache) { throw 'The manifest was not imported (call Import-AkariManifest first).' }
    return $cache.Manifest
}

function Get-AkariInternalManifest {
    # Cached manifest; imports it quietly when missing (workers)
    [CmdletBinding()]
    param()
    $cache = Get-AkariInternalScriptValue -Name 'AkariManifestCache'
    if ($null -ne $cache) { return $cache.Manifest }
    return (Import-AkariInternalManifest -Quiet)
}

function Get-AkariTweak {
    <#
    .SYNOPSIS
        Tweak of the imported manifest by id.
    .PARAMETER Id
        Tweak id.
    .OUTPUTS
        Tweak object or $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Id)
    $cache = Get-AkariInternalScriptValue -Name 'AkariManifestCache'
    if ($null -eq $cache) { return $null }
    $t = $null
    if ($cache.ById.TryGetValue($Id, [ref]$t)) { return $t }
    return $null
}

function Get-AkariPresetItem {
    <#
    .SYNOPSIS
        Visible tweaks of a preset, in manifest order.
    .PARAMETER PresetId
        seguro, gamer or extremo.
    .OUTPUTS
        Tweak objects.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][ValidateSet('seguro', 'gamer', 'extremo')][string]$PresetId)
    $ErrorActionPreference = 'Stop'
    $m = Get-AkariManifest
    $preset = @($m.Presets | Where-Object { $_.id -eq $PresetId }) | Select-Object -First 1
    if ($null -eq $preset) { return }
    $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($i in @($preset.ItensVisiveis)) { [void]$set.Add([string]$i) }
    foreach ($t in $m.Tweaks) {
        if ($t.Visivel -and $set.Contains([string]$t.id)) { $t }
    }
}
