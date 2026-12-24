#Requires -Version 5.1
# Akari Optimizer v5 - src/ui/pages/Gpu.ps1 (owner: UI-Pages)
# GPU page controller. NVIDIA (priority when the PC has NVIDIA and AMD): card of the
# board, profiles of the pack (gpu.json) with the active one (settings), "Restaurar padrao
# do driver" (manual, errata 22.6), export of the current profile and import of a .nip of
# the PC. AMD: driver tweaks (apply flow) and the Adrenalin guide (gpu.amdGuiaFeitos).
# Intel or no GPU: empty state.
# Contract: docs/ARCHITECTURE.md sections 15, 17 and 22. Only defines functions.
# Imports go only through Invoke-AkariNvidiaImportFlow (which downloads the pinned Profile
# Inspector with Invoke-AkariInspectorDownload when it is missing, D-006); the AMD tweaks
# only through Invoke-AkariApplyFlow. Detection, nvidia-smi and the Inspector version run
# in jobs; the UI thread only formats data and touches controls. There is no
# Exit-AkariGpuPage: nothing keeps running while the page is hidden.

function Get-AkariGpuState {
    <#
    .SYNOPSIS
        Returns the Gpu page state hashtable (script scope), creating it on first use.
    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $var = Get-Variable -Name 'AkariGpu' -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $var -or $null -eq $var.Value) {
        $script:AkariGpu = @{
            Root           = $null
            Modo           = 'carregando'
            Adapter        = $null
            Inspector      = $null
            Perfis         = $null
            Ajustes        = $null
            Guia           = $null
            GuiaItens      = New-Object System.Collections.Generic.List[object]
            DetailsJob     = $null
            DetailsPending = $false
            StateJob       = $null
            StatePending   = $false
            StateGen       = 0
            StateJobGen    = -1
            ExportJob      = $null
        }
    }
    return $script:AkariGpu
}

# ---------------------------------------------------------------- detection and formatting (pure)

function Get-AkariGpuAdapter {
    <#
    .SYNOPSIS
        GPU the page is about, from SystemInfo: NVIDIA first, then AMD, then Intel
        (ARCHITECTURE 15). GpuPrincipal is used when it is of the chosen vendor; otherwise
        the board of that vendor with the most VRAM.
    .PARAMETER SystemInfo
        SystemInfo kept by the shell (Gpus, GpuPrincipal) or $null.
    .OUTPUTS
        PSCustomObject { Fabricante ('nvidia'|'amd'|'intel'|'nenhuma'); Nome; VramGB; Driver } or $null without SystemInfo.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$SystemInfo
    )
    if ($null -eq $SystemInfo) { return $null }
    $principal = Get-AkariObjectValue -InputObject $SystemInfo -Name 'GpuPrincipal'
    $gpus = @(Get-AkariObjectValue -InputObject $SystemInfo -Name 'Gpus' -Default @() | Where-Object { $null -ne $_ })
    if ($gpus.Count -eq 0 -and $null -ne $principal) { $gpus = @($principal) }
    foreach ($vendor in @('nvidia', 'amd', 'intel')) {
        $match = @($gpus | Where-Object { [string](Get-AkariObjectValue -InputObject $_ -Name 'Fabricante') -eq $vendor })
        if ($match.Count -eq 0) { continue }
        $pick = $null
        if ($null -ne $principal -and [string](Get-AkariObjectValue -InputObject $principal -Name 'Fabricante') -eq $vendor) { $pick = $principal }
        else { $pick = @($match | Sort-Object -Property @{ Expression = { [double](Get-AkariObjectValue -InputObject $_ -Name 'VramGB' -Default 0) } } -Descending)[0] }
        return [pscustomobject]@{
            Fabricante = $vendor
            Nome       = [string](Get-AkariObjectValue -InputObject $pick -Name 'Nome' -Default '')
            VramGB     = Get-AkariObjectValue -InputObject $pick -Name 'VramGB'
            Driver     = [string](Get-AkariObjectValue -InputObject $pick -Name 'Driver' -Default '')
        }
    }
    return [pscustomobject]@{ Fabricante = 'nenhuma'; Nome = ''; VramGB = $null; Driver = '' }
}

function Get-AkariGpuMode {
    <#
    .SYNOPSIS
        Page mode from the adapter: nvidia, amd, vazio (Intel or none) or carregando.
    .PARAMETER Adapter
        Get-AkariGpuAdapter result or $null (SystemInfo not read yet).
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object]$Adapter
    )
    if ($null -eq $Adapter) { return 'carregando' }
    $vendor = [string](Get-AkariObjectValue -InputObject $Adapter -Name 'Fabricante' -Default 'nenhuma')
    if ($vendor -eq 'nvidia' -or $vendor -eq 'amd') { return $vendor }
    return 'vazio'
}

function Format-AkariGpuName {
    <#
    .SYNOPSIS
        Board name without the vendor prefix ("NVIDIA GeForce RTX 3060" -> "GeForce RTX 3060").
    .PARAMETER Nome
        Name from SystemInfo.
    .PARAMETER Fabricante
        nvidia or amd.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Nome,

        [string]$Fabricante
    )
    $name = ([string]$Nome).Trim()
    if ($Fabricante -eq 'nvidia') { $short = $name -replace '^NVIDIA\s+', '' }
    elseif ($Fabricante -eq 'amd') { $short = $name -replace '^(AMD|ATI)\s+', '' }
    else { $short = $name }
    if ($short) { return $short }
    if ($name) { return $name }
    return (Get-AkariText -Key 'comum.desconhecido')
}

function ConvertTo-AkariGpuInspectorInfo {
    <#
    .SYNOPSIS
        Plain data of Get-AkariProfileInspector (Versao and Fixado as strings).
    .PARAMETER Inspector
        { Disponivel; Caminho; Versao; Silencioso; Fixado (tool.json object or version) } or $null.
    .OUTPUTS
        PSCustomObject { Disponivel; Versao; Silencioso; Fixado } or $null.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Inspector
    )
    if ($null -eq $Inspector) { return $null }
    $pinned = Get-AkariObjectValue -InputObject $Inspector -Name 'Fixado'
    $pinnedText = $null
    if ($pinned -is [string]) { $pinnedText = $pinned }
    elseif ($null -ne $pinned) { $pinnedText = [string](Get-AkariObjectValue -InputObject $pinned -Name 'versao' -Default '') }
    if (-not $pinnedText) { $pinnedText = $null }
    $version = Get-AkariObjectValue -InputObject $Inspector -Name 'Versao'
    $versionText = $null
    if ($null -ne $version -and [string]$version) { $versionText = [string]$version }
    return [pscustomobject]@{
        Disponivel = [bool](Get-AkariObjectValue -InputObject $Inspector -Name 'Disponivel' -Default $false)
        Versao     = $versionText
        Silencioso = [bool](Get-AkariObjectValue -InputObject $Inspector -Name 'Silencioso' -Default $false)
        Fixado     = $pinnedText
    }
}

function Test-AkariGpuInspectorPinned {
    <#
    .SYNOPSIS
        $true when the Inspector found is the version pinned by tool.json.
    .PARAMETER Inspector
        ConvertTo-AkariGpuInspectorInfo result.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [object]$Inspector
    )
    $current = [string](Get-AkariObjectValue -InputObject $Inspector -Name 'Versao' -Default '')
    $pinned = [string](Get-AkariObjectValue -InputObject $Inspector -Name 'Fixado' -Default '')
    if (-not $current -or -not $pinned) { return $false }
    $a = $null
    $b = $null
    if ([version]::TryParse($current, [ref]$a) -and [version]::TryParse($pinned, [ref]$b)) { return ($a -eq $b) }
    return ($current -eq $pinned)
}

function Format-AkariGpuInfo {
    <#
    .SYNOPSIS
        Second line of the GPU card: driver, VRAM and (NVIDIA) the Profile Inspector.
    .PARAMETER Adapter
        Get-AkariGpuAdapter result (Driver possibly refined by nvidia-smi).
    .PARAMETER Inspector
        ConvertTo-AkariGpuInspectorInfo result, or $null while it is being read.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object]$Adapter,

        [AllowNull()]
        [object]$Inspector
    )
    $vendor = [string](Get-AkariObjectValue -InputObject $Adapter -Name 'Fabricante' -Default '')
    $driver = [string](Get-AkariObjectValue -InputObject $Adapter -Name 'Driver' -Default '')
    $vram = Get-AkariObjectValue -InputObject $Adapter -Name 'VramGB'
    $vramText = $null
    if ($null -ne $vram -and [double]$vram -gt 0) { $vramText = Format-AkariNumber -Value ([math]::Round([double]$vram)) -Decimals 0 }
    $npiVersion = [string](Get-AkariObjectValue -InputObject $Inspector -Name 'Versao' -Default '')
    $npiReady = [bool](Get-AkariObjectValue -InputObject $Inspector -Name 'Disponivel' -Default $false) -and $npiVersion
    if ($driver -and $vramText) {
        if ($vendor -eq 'amd') { return (Get-AkariText -Key 'gpu.info.amd' -Arguments @($driver, $vramText)) }
        if ($vendor -eq 'nvidia' -and $null -ne $Inspector) {
            if ($npiReady) { return (Get-AkariText -Key 'gpu.info.nvidia' -Arguments @($driver, $vramText, $npiVersion)) }
            return (Get-AkariText -Key 'gpu.info.nvidiaSemInspector' -Arguments @($driver, $vramText))
        }
    }
    $parts = New-Object System.Collections.Generic.List[string]
    if ($driver) { $parts.Add((Get-AkariText -Key 'gpu.info.driver' -Arguments @($driver))) }
    if ($vramText) { $parts.Add((Get-AkariText -Key 'gpu.info.vram' -Arguments @($vramText))) }
    if ($vendor -eq 'nvidia' -and $null -ne $Inspector) {
        if ($npiReady) { $parts.Add((Get-AkariText -Key 'gpu.info.inspector' -Arguments @($npiVersion))) }
        else { $parts.Add((Get-AkariText -Key 'gpu.info.semInspector')) }
    }
    if ($parts.Count -eq 0) { return (Get-AkariText -Key 'comum.desconhecido') }
    return ($parts.ToArray() -join (Get-AkariText -Key 'comum.separador'))
}

function Format-AkariGpuInspectorTip {
    <#
    .SYNOPSIS
        Tooltip of the card line: version pinned by tool.json and silent import or window.
    .PARAMETER Inspector
        ConvertTo-AkariGpuInspectorInfo result or $null (still reading: no tooltip).
    .OUTPUTS
        System.String (empty while it is being read)
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object]$Inspector
    )
    if ($null -eq $Inspector) { return '' }
    $pinned = [string](Get-AkariObjectValue -InputObject $Inspector -Name 'Fixado' -Default '')
    $lines = New-Object System.Collections.Generic.List[string]
    if (-not [bool](Get-AkariObjectValue -InputObject $Inspector -Name 'Disponivel' -Default $false)) {
        if ($pinned) { $lines.Add((Get-AkariText -Key 'gpu.inspector.dica.ausente' -Arguments @($pinned))) }
        else { $lines.Add((Get-AkariText -Key 'gpu.inspector.dica.semFixacao')) }
        return ($lines.ToArray() -join [Environment]::NewLine)
    }
    if (-not $pinned) { $lines.Add((Get-AkariText -Key 'gpu.inspector.dica.semFixacao')) }
    elseif (Test-AkariGpuInspectorPinned -Inspector $Inspector) { $lines.Add((Get-AkariText -Key 'gpu.inspector.dica.fixada' -Arguments @($pinned))) }
    else { $lines.Add((Get-AkariText -Key 'gpu.inspector.dica.outraVersao' -Arguments @($pinned))) }
    if ([bool](Get-AkariObjectValue -InputObject $Inspector -Name 'Silencioso' -Default $false)) { $lines.Add((Get-AkariText -Key 'gpu.inspector.dica.silenciosa')) }
    else { $lines.Add((Get-AkariText -Key 'gpu.inspector.dica.janela')) }
    return ($lines.ToArray() -join [Environment]::NewLine)
}

function ConvertTo-AkariGpuProfileRow {
    <#
    .SYNOPSIS
        NvidiaProfileRow (ARCHITECTURE 12.2) from a profile of gpu.json.
    .PARAMETER Perfil
        Manifest.Gpu.nvidia.perfis item.
    .PARAMETER AtivoId
        Id of the active pack profile (settings gpu.nvidiaPerfilAtivo) or empty.
    .OUTPUTS
        Akari.BindableItem
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Perfil,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$AtivoId
    )
    $id = [string](Get-AkariObjectValue -InputObject $Perfil -Name 'id')
    $risco = [string](Get-AkariObjectValue -InputObject $Perfil -Name 'risco' -Default 'baixo')
    $active = [bool]($AtivoId -and $AtivoId -eq $id)
    $chips = [string[]]@(@(Get-AkariObjectValue -InputObject $Perfil -Name 'resumo' -Default @()) | Where-Object { $_ } | ForEach-Object { Get-AkariText -Key ([string]$_) })
    $button = Get-AkariText -Key 'gpu.perfil.importar'
    if ($active) { $button = Get-AkariText -Key 'gpu.perfil.reimportar' }
    return (ConvertTo-AkariBindableItem -Property @{
            Id          = $id
            Nome        = (Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $Perfil -Name 'nome')))
            Descricao   = (Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $Perfil -Name 'descricao')))
            Arquivo     = [System.IO.Path]::GetFileName([string](Get-AkariObjectValue -InputObject $Perfil -Name 'arquivo' -Default ''))
            Risco       = $risco
            RiscoRotulo = (Get-AkariText -Key ('risco.' + $risco))
            Chips       = $chips
            Ativo       = $active
            BotaoRotulo = $button
            Perfil      = $Perfil
        })
}

function Format-AkariGpuActiveProfile {
    <#
    .SYNOPSIS
        "Ativo agora: <perfil> - importado em dd/MM" from settings gpu.nvidiaPerfilAtivo.
    .PARAMETER Ativo
        Get-AkariGpuActiveProfile result { Id; Data; Nome } or $null (Id 'arquivo' = a .nip of the PC).
    .PARAMETER Perfis
        Profiles of gpu.json (to show the localized name).
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object]$Ativo,

        [AllowEmptyCollection()]
        [object[]]$Perfis = @()
    )
    $id = [string](Get-AkariObjectValue -InputObject $Ativo -Name 'Id' -Default '')
    if (-not $id) { return (Get-AkariText -Key 'gpu.perfis.nenhumAtivo') }
    $name = $id
    if ($id -eq 'arquivo') {
        # a .nip of the PC: its file name (settings keep it as gpu.nvidiaPerfilAtivo.nome; generic text if missing)
        $name = [string](Get-AkariObjectValue -InputObject $Ativo -Name 'Nome' -Default '')
        if (-not $name) { $name = Get-AkariText -Key 'gpu.perfis.arquivoPc' }
    } else {
        $pack = @($Perfis | Where-Object { $null -ne $_ -and [string](Get-AkariObjectValue -InputObject $_ -Name 'id') -eq $id }) | Select-Object -First 1
        if ($null -ne $pack) { $name = Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $pack -Name 'nome')) }
    }
    $date = Get-AkariObjectValue -InputObject $Ativo -Name 'Data'
    if ($date -is [string] -and $date) {
        $parsed = [System.DateTimeOffset]::MinValue
        if ([System.DateTimeOffset]::TryParse($date, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsed)) { $date = $parsed.LocalDateTime }
        else { $date = $null }
    }
    if ($date -is [datetime]) { return (Get-AkariText -Key 'gpu.perfis.ativo' -Arguments @($name, (Format-AkariDate -Date $date -Format dataCurta))) }
    return (Get-AkariText -Key 'gpu.perfis.ativoSemData' -Arguments @($name))
}

function ConvertTo-AkariGpuTweakRow {
    <#
    .SYNOPSIS
        Row of an AMD driver tweak (amd.tweaks of gpu.json), state still being detected.
    .PARAMETER Tweak
        Tweak of the manifest.
    .OUTPUTS
        Akari.BindableItem { Id; Nome; Descricao; Risco; RiscoRotulo; RequerReinicio; Reversivel; Estado; EstadoRotulo; EstadoDica; Tweak }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Tweak
    )
    $risco = [string](Get-AkariObjectValue -InputObject $Tweak -Name 'risco' -Default 'baixo')
    $desc = [string](Get-AkariObjectValue -InputObject $Tweak -Name 'descricao' -Default '')
    $descText = ''
    if ($desc) { $descText = Get-AkariText -Key $desc }
    return (ConvertTo-AkariBindableItem -Property @{
            Id             = [string](Get-AkariObjectValue -InputObject $Tweak -Name 'id')
            Nome           = (Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $Tweak -Name 'nome')))
            Descricao      = $descText
            Risco          = $risco
            RiscoRotulo    = (Get-AkariText -Key ('risco.' + $risco))
            RequerReinicio = [bool](Get-AkariObjectValue -InputObject $Tweak -Name 'reiniciar' -Default $false)
            Reversivel     = [bool](Get-AkariObjectValue -InputObject $Tweak -Name 'reversivel' -Default $true)
            Estado         = 'detectando'
            EstadoRotulo   = (Get-AkariText -Key 'tweaks.estado.detectando')
            EstadoDica     = ''
            Tweak          = $Tweak
        })
}

function Set-AkariGpuTweakRowState {
    <#
    .SYNOPSIS
        Puts a detected TweakState on an AMD tweak row (badge only for aplicado/parcial, 9.1).
    .PARAMETER Row
        Row of ConvertTo-AkariGpuTweakRow.
    .PARAMETER State
        TweakState { Id; Estado; Fonte } or $null (not detected).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [object]$Row,

        [AllowNull()]
        [object]$State
    )
    if (-not $PSCmdlet.ShouldProcess([string]$Row['Id'], 'show state')) { return }
    $estado = [string](Get-AkariObjectValue -InputObject $State -Name 'Estado' -Default 'desconhecido')
    $fonte = [string](Get-AkariObjectValue -InputObject $State -Name 'Fonte' -Default '')
    $label = ''
    $tip = ''
    switch ($estado) {
        'aplicado' { $label = Get-AkariText -Key 'tweaks.estado.aplicado'; $tip = Get-AkariText -Key 'tweaks.estado.aplicado.dica' }
        'parcial' { $label = Get-AkariText -Key 'tweaks.estado.parcial'; $tip = Get-AkariText -Key 'tweaks.estado.parcial.dica' }
        'nao-aplicado' { $label = '' }
        default { $estado = 'desconhecido'; $tip = Get-AkariText -Key 'tweaks.estado.desconhecido.dica' }
    }
    if ($fonte -eq 'historico' -and $estado -ne 'desconhecido') { $tip = Get-AkariText -Key 'tweaks.estado.historico.dica' }
    $Row['Estado'] = $estado
    $Row['EstadoRotulo'] = $label
    $Row['EstadoDica'] = $tip
}

function ConvertTo-AkariGpuGuideSection {
    <#
    .SYNOPSIS
        Cards of the Adrenalin guide: one per section (order of gpu.json), AmdGuideItem rows.
    .PARAMETER Guia
        Manifest.Gpu.amd.guia items.
    .PARAMETER Feitos
        Ids already done (settings gpu.amdGuiaFeitos).
    .OUTPUTS
        Akari.BindableItem[] { Secao; Itens (ObservableCollection of AmdGuideItem) }
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]]$Guia = @(),

        [AllowEmptyCollection()]
        [string[]]$Feitos = @()
    )
    $done = @{}
    foreach ($f in @($Feitos)) { if ($f) { $done[[string]$f] = $true } }
    $sections = New-Object System.Collections.Generic.List[object]
    $byKey = @{}
    foreach ($g in @($Guia)) {
        if ($null -eq $g) { continue }
        $key = [string](Get-AkariObjectValue -InputObject $g -Name 'secao')
        if (-not $byKey.ContainsKey($key)) {
            $section = ConvertTo-AkariBindableItem -Property @{
                Id    = $key
                Secao = (Get-AkariText -Key $key)
                Itens = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
            }
            $byKey[$key] = $section
            $sections.Add($section)
        }
        $id = [string](Get-AkariObjectValue -InputObject $g -Name 'id')
        $byKey[$key]['Itens'].Add((ConvertTo-AkariBindableItem -Property @{
                    Id     = $id
                    Secao  = $key
                    Titulo = (Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $g -Name 'titulo')))
                    Valor  = (Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $g -Name 'valor')))
                    Porque = (Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $g -Name 'porque')))
                    Feito  = [bool]$done.ContainsKey($id)
                }))
    }
    return $sections.ToArray()
}

function Format-AkariGpuGuideProgress {
    <#
    .SYNOPSIS
        "N de M feitos" of the Adrenalin guide.
    .PARAMETER Item
        AmdGuideItem rows.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyCollection()]
        [object[]]$Item = @()
    )
    $all = @($Item | Where-Object { $null -ne $_ })
    $done = @($all | Where-Object { [bool]$_['Feito'] }).Count
    return (Get-AkariText -Key 'gpu.amd.guia.progresso' -Arguments @($done, $all.Count))
}

# ---------------------------------------------------------------- manifest and settings reads

function Get-AkariGpuManifestPart {
    <#
    .SYNOPSIS
        Manifest.Gpu ($null while the manifest is not imported).
    .OUTPUTS
        PSCustomObject { nvidia { perfis }; amd { tweaks; guia } } or $null.
    #>
    [CmdletBinding()]
    param()
    $manifest = $null
    try { $manifest = Get-AkariManifest } catch { $manifest = $null }
    return (Get-AkariObjectValue -InputObject $manifest -Name 'Gpu')
}

function Get-AkariGpuPackProfile {
    <#
    .SYNOPSIS
        NVIDIA profiles of gpu.json (empty while the manifest is not imported).
    .OUTPUTS
        Profile objects.
    #>
    [CmdletBinding()]
    param()
    $nvidia = Get-AkariObjectValue -InputObject (Get-AkariGpuManifestPart) -Name 'nvidia'
    foreach ($p in @(Get-AkariObjectValue -InputObject $nvidia -Name 'perfis' -Default @())) { if ($null -ne $p) { $p } }
}

function Get-AkariGpuAmdTweak {
    <#
    .SYNOPSIS
        Visible tweaks listed in amd.tweaks of gpu.json, in that order.
    .OUTPUTS
        Tweak objects.
    #>
    [CmdletBinding()]
    param()
    $amd = Get-AkariObjectValue -InputObject (Get-AkariGpuManifestPart) -Name 'amd'
    foreach ($id in @(Get-AkariObjectValue -InputObject $amd -Name 'tweaks' -Default @())) {
        if (-not $id) { continue }
        $t = Get-AkariTweak -Id ([string]$id)
        if ($null -ne $t -and [bool](Get-AkariObjectValue -InputObject $t -Name 'Visivel' -Default $true)) { $t }
    }
}

function Get-AkariGpuActiveProfile {
    <#
    .SYNOPSIS
        Active profile from settings: a pack profile, or Id 'arquivo' with the file name of a
        .nip of the PC (Nome). $null when none or unreadable.
    .OUTPUTS
        { Id; Data; Nome } or $null.
    #>
    [CmdletBinding()]
    param()
    try {
        $active = Get-AkariNvidiaActiveProfile
        if ($null -eq $active) { return $null }
        $raw = Get-AkariSetting -Name 'gpu.nvidiaPerfilAtivo'
        return [pscustomobject]@{
            Id   = [string](Get-AkariObjectValue -InputObject $active -Name 'Id' -Default '')
            Data = Get-AkariObjectValue -InputObject $active -Name 'Data'
            Nome = [string](Get-AkariObjectValue -InputObject $raw -Name 'Nome' -Default '')
        }
    } catch {
        Write-AkariLog -Level AVISO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
        return $null
    }
}

# ---------------------------------------------------------------- rendering (UI thread)

function Show-AkariGpuMode {
    <#
    .SYNOPSIS
        Title, subtitle and the panels of the current mode (nvidia, amd, vazio, carregando).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariGpuState
    $visible = [System.Windows.Visibility]::Visible
    $collapsed = [System.Windows.Visibility]::Collapsed
    $text = [System.Windows.Controls.TextBlock]::TextProperty
    $mode = $state.Modo
    switch ($mode) {
        'nvidia' { $title = 'gpu.fabricante.nvidia'; $subtitle = 'gpu.subtitulo.nvidia' }
        'amd' { $title = 'gpu.fabricante.amd'; $subtitle = 'gpu.subtitulo.amd' }
        'vazio' { $title = 'gpu.titulo'; $subtitle = 'gpu.subtitulo.nenhuma' }
        default { $title = 'gpu.titulo'; $subtitle = 'comum.carregando' }
    }
    $UI.Gpu_Titulo.SetResourceReference($text, $title)
    $UI.Gpu_Subtitulo.SetResourceReference($text, $subtitle)

    if ($mode -eq 'vazio') { $UI.Gpu_Topo.Visibility = $collapsed } else { $UI.Gpu_Topo.Visibility = $visible }
    if ($mode -eq 'nvidia') { $UI.Gpu_Aviso.Visibility = $visible } else { $UI.Gpu_Aviso.Visibility = $collapsed }
    $span = 1
    if ($mode -eq 'amd') { $span = 3 }
    [System.Windows.Controls.Grid]::SetColumnSpan($UI.Gpu_Cartao, $span)
    if ($mode -eq 'nvidia') { $UI.Gpu_Nvidia.Visibility = $visible } else { $UI.Gpu_Nvidia.Visibility = $collapsed }
    if ($mode -eq 'amd') { $UI.Gpu_Amd.Visibility = $visible } else { $UI.Gpu_Amd.Visibility = $collapsed }
    if ($mode -eq 'vazio') { $UI.Gpu_Vazio.Visibility = $visible } else { $UI.Gpu_Vazio.Visibility = $collapsed }
    if ($mode -eq 'nvidia' -or $mode -eq 'amd') { $UI.Gpu_Rodape.Visibility = $visible } else { $UI.Gpu_Rodape.Visibility = $collapsed }
    if ($mode -eq 'nvidia') { $UI.Gpu_RodapeNvidia.Visibility = $visible } else { $UI.Gpu_RodapeNvidia.Visibility = $collapsed }
    if ($mode -eq 'amd') { $UI.Gpu_RodapeAmd.Visibility = $visible } else { $UI.Gpu_RodapeAmd.Visibility = $collapsed }
}

function Show-AkariGpuCard {
    <#
    .SYNOPSIS
        GPU card: skeleton until SystemInfo, then name, Detectada and the info line (+ tooltip).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariGpuState
    $adapter = $state.Adapter
    if ($null -eq $adapter -or $state.Modo -eq 'vazio' -or $state.Modo -eq 'carregando') {
        $UI.Gpu_CartaoConteudo.Visibility = [System.Windows.Visibility]::Collapsed
        $UI.Gpu_CartaoSkeleton.Visibility = [System.Windows.Visibility]::Visible
        return
    }
    $vendor = [string]$adapter.Fabricante
    $UI.Gpu_Nome.Text = Format-AkariGpuName -Nome ([string]$adapter.Nome) -Fabricante $vendor
    $inspector = $null
    if ($vendor -eq 'nvidia') { $inspector = $state.Inspector }
    $UI.Gpu_Info.Text = Format-AkariGpuInfo -Adapter $adapter -Inspector $inspector
    $tip = ''
    if ($vendor -eq 'nvidia') { $tip = Format-AkariGpuInspectorTip -Inspector $inspector }
    if ($tip) { $UI.Gpu_Info.ToolTip = $tip } else { $UI.Gpu_Info.ToolTip = $null }
    $UI.Gpu_CartaoSkeleton.Visibility = [System.Windows.Visibility]::Collapsed
    $UI.Gpu_CartaoConteudo.Visibility = [System.Windows.Visibility]::Visible
}

function Show-AkariGpuProfile {
    <#
    .SYNOPSIS
        Profiles of the pack ("Perfis do pack - N"), the active one (settings) and the rows.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariGpuState
    $packs = @(Get-AkariGpuPackProfile)
    $active = Get-AkariGpuActiveProfile
    $activeId = [string](Get-AkariObjectValue -InputObject $active -Name 'Id' -Default '')
    # a .nip of the PC is active: no pack profile is marked
    if ($activeId -eq 'arquivo') { $activeId = '' }
    $state.Perfis.Clear()
    foreach ($p in $packs) { $state.Perfis.Add((ConvertTo-AkariGpuProfileRow -Perfil $p -AtivoId $activeId)) }
    $UI.Gpu_PerfisResumo.Text = Get-AkariText -Key 'gpu.perfis.resumo' -Arguments @($packs.Count)
    $UI.Gpu_PerfilAtivo.Text = Format-AkariGpuActiveProfile -Ativo $active -Perfis $packs
    if ($packs.Count -eq 0) { $UI.Gpu_PerfisVazio.Visibility = [System.Windows.Visibility]::Visible }
    else { $UI.Gpu_PerfisVazio.Visibility = [System.Windows.Visibility]::Collapsed }
}

function Show-AkariGpuAmd {
    <#
    .SYNOPSIS
        AMD: driver tweak rows (state detected in a job) and the Adrenalin guide cards.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariGpuState
    # new rows: a state job already running belongs to the old ones (Complete discards it)
    $state.StateGen = [int]$state.StateGen + 1
    $state.Ajustes.Clear()
    foreach ($t in @(Get-AkariGpuAmdTweak)) { $state.Ajustes.Add((ConvertTo-AkariGpuTweakRow -Tweak $t)) }
    if ($state.Ajustes.Count -eq 0) { $UI.Gpu_AmdSemAjustes.Visibility = [System.Windows.Visibility]::Visible }
    else { $UI.Gpu_AmdSemAjustes.Visibility = [System.Windows.Visibility]::Collapsed }

    $amd = Get-AkariObjectValue -InputObject (Get-AkariGpuManifestPart) -Name 'amd'
    $feitos = [string[]]@(@(Get-AkariSetting -Name 'gpu.amdGuiaFeitos') | Where-Object { $_ } | ForEach-Object { [string]$_ })
    $state.Guia.Clear()
    $state.GuiaItens.Clear()
    foreach ($section in @(ConvertTo-AkariGpuGuideSection -Guia @(Get-AkariObjectValue -InputObject $amd -Name 'guia' -Default @()) -Feitos $feitos)) {
        foreach ($item in @($section['Itens'])) {
            $state.GuiaItens.Add($item)
            $item.add_PropertyChanged({
                    param($s, $e)
                    $null = $s
                    if ($e.PropertyName -eq 'Feito') { Save-AkariGpuGuide }
                })
        }
        $state.Guia.Add($section)
    }
    Show-AkariGpuGuideProgress
    if ($null -ne (Get-AkariGpuAdrenalinPath)) { $UI.Gpu_AbrirAdrenalin.Visibility = [System.Windows.Visibility]::Visible }
    else { $UI.Gpu_AbrirAdrenalin.Visibility = [System.Windows.Visibility]::Collapsed }
}

function Show-AkariGpuGuideProgress {
    <#
    .SYNOPSIS
        "N de M feitos" next to the guide title and in the footer.
    #>
    [CmdletBinding()]
    param()
    $text = Format-AkariGpuGuideProgress -Item (Get-AkariGpuState).GuiaItens.ToArray()
    $UI.Gpu_GuiaProgresso.Text = $text
    $UI.Gpu_RodapeGuia.Text = $text
}

function Save-AkariGpuGuide {
    <#
    .SYNOPSIS
        A guide item was checked or unchecked: saves gpu.amdGuiaFeitos (the UI is the only
        writer of settings.json, 22.4) and updates the progress.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    if (-not $PSCmdlet.ShouldProcess('gpu.amdGuiaFeitos', 'save')) { return }
    $ids = [string[]]@((Get-AkariGpuState).GuiaItens | Where-Object { [bool]$_['Feito'] } | ForEach-Object { [string]$_['Id'] })
    try { Set-AkariSetting -Name 'gpu.amdGuiaFeitos' -Value $ids }
    catch { Write-AkariLog -Level ERRO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
    Show-AkariGpuGuideProgress
}

# ---------------------------------------------------------------- jobs

function Invoke-AkariGpuDetailsJob {
    <#
    .SYNOPSIS
        NVIDIA: reads the driver (nvidia-smi through Get-AkariGpuInfo) and the Profile
        Inspector (version, pinned, silent) in a job; a request while one runs is queued once.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariGpuState
    if ($null -ne $state.DetailsJob) { $state.DetailsPending = $true; return }
    $state.DetailsPending = $false
    try {
        $state.DetailsJob = Invoke-AkariAsync -Name 'gpu-detalhes' -Arguments @{ SystemInfo = (Get-AkariShellState).SystemInfo } -ScriptBlock {
            param($Job, $Arguments)
            $null = $Job
            $gpu = $null
            try { $gpu = Get-AkariGpuInfo -SystemInfo $Arguments.SystemInfo } catch { Write-Verbose ('gpu info: ' + $_.Exception.Message) }
            $npi = $null
            try { $npi = Get-AkariProfileInspector } catch { Write-Verbose ('gpu inspector: ' + $_.Exception.Message) }
            $driver = $null
            if ($null -ne $gpu -and $gpu.PSObject.Properties['Driver']) { $driver = [string]$gpu.Driver }
            $info = $null
            if ($null -ne $npi) {
                $pinned = $npi.Fixado
                if ($null -ne $pinned -and $pinned -isnot [string]) {
                    if ($pinned.PSObject.Properties['versao']) { $pinned = [string]$pinned.versao } else { $pinned = $null }
                }
                $version = $null
                if ($null -ne $npi.Versao) { $version = [string]$npi.Versao }
                $info = [pscustomobject]@{ Disponivel = [bool]$npi.Disponivel; Versao = $version; Silencioso = [bool]$npi.Silencioso; Fixado = $pinned }
            }
            [pscustomobject]@{ Driver = $driver; Inspector = $info }
        } -OnDone { param($Result) Complete-AkariGpuDetail -Result $Result }
    } catch {
        $state.DetailsJob = $null
        Write-AkariLog -Level ERRO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
}

function Complete-AkariGpuDetail {
    <#
    .SYNOPSIS
        OnDone of the details job: driver and Inspector on the card.
    .PARAMETER Result
        Async result { Status; Output; Error }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    $state = Get-AkariGpuState
    $state.DetailsJob = $null
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Completed') {
        $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
        $data = $null
        if ($output.Count -gt 0) { $data = $output[$output.Count - 1] }
        $driver = [string](Get-AkariObjectValue -InputObject $data -Name 'Driver' -Default '')
        if ($driver -and $null -ne $state.Adapter) { $state.Adapter.Driver = $driver }
        $state.Inspector = ConvertTo-AkariGpuInspectorInfo -Inspector (Get-AkariObjectValue -InputObject $data -Name 'Inspector')
    } else {
        Write-AkariLog -Level ERRO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @([string](Get-AkariObjectValue -InputObject $Result -Name 'Error')))
    }
    if ($state.Modo -eq 'nvidia') { Show-AkariGpuCard }
    if ($state.DetailsPending) { Invoke-AkariGpuDetailsJob }
}

function Invoke-AkariGpuTweakStateJob {
    <#
    .SYNOPSIS
        AMD: detects the state of the driver tweaks in a job (queued once while one runs).
        The job is tagged with the generation of the rows it read (StateGen).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariGpuState
    $tweaks = @($state.Ajustes | ForEach-Object { $_['Tweak'] } | Where-Object { $null -ne $_ })
    if ($tweaks.Count -eq 0) { return }
    if ($null -ne $state.StateJob) { $state.StatePending = $true; return }
    $state.StatePending = $false
    $state.StateJobGen = [int]$state.StateGen
    try {
        $state.StateJob = Invoke-AkariAsync -Name 'gpu-amd-estado' -Arguments @{ Tweaks = $tweaks } -ScriptBlock {
            param($Job, $Arguments)
            Get-AkariTweakState -Tweak @($Arguments.Tweaks) -Job $Job
        } -OnDone { param($Result) Complete-AkariGpuTweakState -Result $Result }
    } catch {
        $state.StateJob = $null
        Write-AkariLog -Level ERRO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
}

function Complete-AkariGpuTweakState {
    <#
    .SYNOPSIS
        OnDone of the AMD state job: badges of the rows (failure = unknown, never applied).
        A result of an older generation (the rows were rebuilt by a Sync meanwhile) is
        discarded and the detection runs again for the current rows.
    .PARAMETER Result
        Async result whose Output is TweakState[].
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    $state = Get-AkariGpuState
    $state.StateJob = $null
    if ([int]$state.StateJobGen -ne [int]$state.StateGen) {
        $state.StatePending = $false
        Invoke-AkariGpuTweakStateJob
        return
    }
    $byId = @{}
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Completed') {
        foreach ($s in @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())) {
            $id = [string](Get-AkariObjectValue -InputObject $s -Name 'Id' -Default '')
            if ($id) { $byId[$id] = $s }
        }
    } else {
        Write-AkariLog -Level ERRO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @([string](Get-AkariObjectValue -InputObject $Result -Name 'Error')))
    }
    foreach ($row in @($state.Ajustes)) {
        $s = $null
        if ($byId.ContainsKey([string]$row['Id'])) { $s = $byId[[string]$row['Id']] }
        Set-AkariGpuTweakRowState -Row $row -State $s
    }
    if ($state.StatePending) { Invoke-AkariGpuTweakStateJob }
}

# ---------------------------------------------------------------- actions

function Invoke-AkariGpuProfileAction {
    <#
    .SYNOPSIS
        Importar / Reimportar of a pack profile: the NVIDIA import flow (open games, Inspector
        download when missing, window notice, progress, result, active profile).
    .PARAMETER Item
        NvidiaProfileRow.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Item
    )
    $pack = $Item['Perfil']
    if ($null -eq $pack) { return }
    Invoke-AkariNvidiaImportFlow -Perfil $pack
}

function Invoke-AkariGpuTweakAction {
    <#
    .SYNOPSIS
        Aplicar / Desfazer of an AMD driver tweak: the apply flow with source gpu.
    .PARAMETER Item
        AMD tweak row.
    .PARAMETER Acao
        aplicar or desfazer (Uid of the button).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Item,

        [Parameter(Mandatory)]
        [ValidateSet('aplicar', 'desfazer')]
        [string]$Acao
    )
    $tweak = $Item['Tweak']
    if ($null -eq $tweak) { return }
    if ($Acao -eq 'desfazer') {
        if (-not [bool]$Item['Reversivel']) { return }
        Invoke-AkariApplyFlow -Items @($tweak) -Action Undo -Source gpu
        return
    }
    Invoke-AkariApplyFlow -Items @($tweak) -Action Apply -Source gpu
}

function Get-AkariGpuInspectorNow {
    <#
    .SYNOPSIS
        Profile Inspector info for an action: the one read by the details job, otherwise a
        direct read (small: tool.json and the file version).
    .OUTPUTS
        ConvertTo-AkariGpuInspectorInfo result.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariGpuState
    if ($null -ne $state.Inspector) { return $state.Inspector }
    $raw = $null
    try { $raw = Get-AkariProfileInspector } catch {
        Write-AkariLog -Level AVISO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
    $info = ConvertTo-AkariGpuInspectorInfo -Inspector $raw
    if ($null -eq $info) { $info = [pscustomobject]@{ Disponivel = $false; Versao = $null; Silencioso = $false; Fixado = $null } }
    return $info
}

function Invoke-AkariGpuRestore {
    <#
    .SYNOPSIS
        "Restaurar padrao do driver": the Profile Inspector has no command line restore, so
        the message explains the manual steps and opens it (no false [OK], errata 22.6).
        Without the Inspector: only the steps (Painel de Controle NVIDIA).
    #>
    [CmdletBinding()]
    param()
    $npi = Get-AkariGpuInspectorNow
    if (-not [bool]$npi.Disponivel) {
        Show-AkariMessage -Title (Get-AkariText -Key 'gpu.inspector.ausente.titulo') -Text (Get-AkariText -Key 'gpu.restaurar.semInspector.texto')
        return
    }
    Show-AkariMessage -Title (Get-AkariText -Key 'gpu.restaurar.manual.titulo') -Text (Get-AkariText -Key 'gpu.restaurar.manual.texto') `
        -ConfirmText (Get-AkariText -Key 'gpu.restaurar.manual.botao') -CancelText (Get-AkariText -Key 'comum.cancelar') `
        -OnConfirm { Open-AkariGpuRestoreTool }
}

function Open-AkariGpuRestoreTool {
    <#
    .SYNOPSIS
        Opens the Profile Inspector for the manual restore. In -DryRun it only logs
        [simulacao] and shows a toast (nothing opens).
    #>
    [CmdletBinding()]
    param()
    $message = Get-AkariText -Key 'log.msg.gpu.abrirInspector'
    if ([bool](Get-AkariObjectValue -InputObject (Get-AkariRuntime) -Name 'DryRun' -Default $false)) {
        Write-AkariLog -Level INFO -Prefix gpu -Message $message -Simulado
        Show-AkariToast -Text (Get-AkariText -Key 'gpu.restaurar.simulado')
        return
    }
    Write-AkariLog -Level INFO -Prefix gpu -Message $message
    try { Open-AkariProfileInspector }
    catch { Write-AkariLog -Level ERRO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
}

function Select-AkariGpuNipFile {
    <#
    .SYNOPSIS
        Open/Save file dialog for a .nip (filter gpu.arquivo.filtro), owned by the main window.
    .PARAMETER Mode
        Open (import a .nip of the PC) or Save (export the current profile).
    .PARAMETER FileName
        Suggested name (Save).
    .OUTPUTS
        System.String (full path) or $null when canceled.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Open', 'Save')]
        [string]$Mode,

        [string]$FileName
    )
    if ($Mode -eq 'Save') {
        $dialog = [Microsoft.Win32.SaveFileDialog]::new()
        $dialog.OverwritePrompt = $true
        $dialog.AddExtension = $true
        $dialog.DefaultExt = '.nip'
        if ($FileName) { $dialog.FileName = $FileName }
    } else {
        $dialog = [Microsoft.Win32.OpenFileDialog]::new()
        $dialog.CheckFileExists = $true
        $dialog.Multiselect = $false
    }
    $dialog.Filter = Get-AkariText -Key 'gpu.arquivo.filtro'
    $window = (Get-AkariShellState).Window
    if ($null -ne $window) { $ok = $dialog.ShowDialog($window) } else { $ok = $dialog.ShowDialog() }
    if ($ok -eq $true -and $dialog.FileName) { return [string]$dialog.FileName }
    return $null
}

function Invoke-AkariGpuImportFile {
    <#
    .SYNOPSIS
        "Importar .nip do PC...": OpenFileDialog -> the NVIDIA import flow with -Path.
    #>
    [CmdletBinding()]
    param()
    if (Test-AkariFlowBusy) { return }
    $path = Select-AkariGpuNipFile -Mode Open
    if (-not $path) { return }
    Invoke-AkariNvidiaImportFlow -Path $path
}

function Invoke-AkariGpuExport {
    <#
    .SYNOPSIS
        "Exportar perfil atual": SaveFileDialog -> exclusive job Export-AkariNvidiaProfile
        (needs the Profile Inspector 3.x, -exportCustomized) with the progress overlay.
        Writes only the chosen file; in -DryRun the function itself simulates.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariGpuState
    if ($null -ne $state.ExportJob) { return }
    if (Test-AkariFlowBusy) { return }
    $npi = Get-AkariGpuInspectorNow
    if (-not [bool]$npi.Disponivel) {
        Show-AkariMessage -Title (Get-AkariText -Key 'gpu.inspector.ausente.titulo') -Text (Get-AkariText -Key 'gpu.exportar.semInspector.texto')
        return
    }
    $version = $null
    if (-not $npi.Versao -or -not [version]::TryParse([string]$npi.Versao, [ref]$version) -or $version.Major -lt 3) {
        Show-AkariMessage -Title (Get-AkariText -Key 'gpu.exportar.versao.titulo') -Text (Get-AkariText -Key 'gpu.exportar.versao.texto' -Arguments @([string]$npi.Versao))
        return
    }
    $name = Get-AkariText -Key 'gpu.exportar.nome' -Arguments @((Get-Date).ToString('yyyyMMdd-HHmm', [System.Globalization.CultureInfo]::InvariantCulture))
    $path = Select-AkariGpuNipFile -Mode Save -FileName $name
    if (-not $path) { return }
    try {
        $state.ExportJob = Invoke-AkariAsync -Name 'gpu-exportar' -Exclusive -Arguments @{ Destination = $path } -ScriptBlock {
            param($Job, $Arguments)
            Export-AkariNvidiaProfile -Destination $Arguments.Destination -Job $Job
        } -OnDone { param($Result) Complete-AkariGpuExport -Result $Result }
    } catch {
        $state.ExportJob = $null
        if ($_.Exception.Message -match 'AkariBusy' -or $_.FullyQualifiedErrorId -match 'AkariBusy') {
            Show-AkariPriorityMessage -Title (Get-AkariText -Key 'dlg.ocupado.titulo') -Text (Get-AkariText -Key 'erro.ocupado') -Tag 'busy'
        } else {
            Show-AkariUnexpectedError -Exception $_.Exception
        }
        return
    }
    Show-AkariProgress -Title (Get-AkariText -Key 'gpu.exportar.progresso')
    Write-AkariProgress -Indeterminate -ItemText ([System.IO.Path]::GetFileName($path))
}

function Complete-AkariGpuExport {
    <#
    .SYNOPSIS
        OnDone of the export job: toast (exported / simulated) or a message with the error.
    .PARAMETER Result
        Async result whose Output is { Ok; Caminho; Erro; Simulado }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    (Get-AkariGpuState).ExportJob = $null
    Close-AkariProgress
    $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
    $out = $null
    if ($output.Count -gt 0) { $out = $output[$output.Count - 1] }
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Completed') {
        if ([bool](Get-AkariObjectValue -InputObject $out -Name 'Ok' -Default $false)) { Show-AkariToast -Text (Get-AkariText -Key 'gpu.exportar.ok'); return }
        if ([bool](Get-AkariObjectValue -InputObject $out -Name 'Simulado' -Default $false)) { Show-AkariToast -Text (Get-AkariText -Key 'gpu.exportar.simulado'); return }
    }
    $reason = [string](Get-AkariObjectValue -InputObject $out -Name 'Erro' -Default '')
    if (-not $reason) { $reason = [string](Get-AkariObjectValue -InputObject $Result -Name 'Error' -Default '') }
    if (-not $reason) { $reason = Get-AkariText -Key 'comum.desconhecido' }
    Write-AkariLog -Level ERRO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @((Get-AkariText -Key 'gpu.rodape.exportar'), $reason))
    Show-AkariMessage -Title (Get-AkariText -Key 'gpu.exportar.erro.titulo') -Text $reason
}

function Get-AkariGpuAdrenalinPath {
    <#
    .SYNOPSIS
        AMD Software: Adrenalin Edition executable, or $null when it is not installed.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $root = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
    if (-not $root) { return $null }
    $exe = Join-Path $root 'AMD\CNext\CNext\RadeonSoftware.exe'
    if (Test-Path -LiteralPath $exe -PathType Leaf) { return $exe }
    return $null
}

function Open-AkariGpuAdrenalin {
    <#
    .SYNOPSIS
        "Abrir o Adrenalin": starts the AMD Software. In -DryRun it only logs [simulacao] and
        shows a toast (no process starts), like Open-AkariGpuRestoreTool.
    #>
    [CmdletBinding()]
    param()
    $exe = Get-AkariGpuAdrenalinPath
    if (-not $exe) { return }
    $message = Get-AkariText -Key 'log.msg.atalho' -Arguments @('AMD Software')
    if ([bool](Get-AkariObjectValue -InputObject (Get-AkariRuntime) -Name 'DryRun' -Default $false)) {
        Write-AkariLog -Level INFO -Prefix gpu -Message $message -Simulado
        Show-AkariToast -Text (Get-AkariText -Key 'gpu.amd.adrenalinSimulado')
        return
    }
    Write-AkariLog -Level INFO -Prefix gpu -Message $message
    try { Start-Process -FilePath $exe }
    catch { Write-AkariLog -Level ERRO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
}

# ---------------------------------------------------------------- page contract

function Initialize-AkariGpuPage {
    <#
    .SYNOPSIS
        First navigation: loads Gpu.xaml, creates the collections and wires the events.
    .OUTPUTS
        The page root (UserControl).
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $script:AkariGpu = $null
    $state = Get-AkariGpuState
    $root = Import-AkariXaml -Path (Join-Path (Get-AkariPath -Name Src) 'ui\pages\Gpu.xaml')
    $state.Root = $root
    $state.Perfis = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $state.Ajustes = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $state.Guia = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $UI.Gpu_Perfis.ItemsSource = $state.Perfis
    $UI.Gpu_AmdAjustes.ItemsSource = $state.Ajustes
    $UI.Gpu_Guia.ItemsSource = $state.Guia

    $UI.Gpu_Restaurar.Add_Click({ Invoke-AkariGpuRestore })
    $UI.Gpu_Exportar.Add_Click({ Invoke-AkariGpuExport })
    $UI.Gpu_ImportarArquivo.Add_Click({ Invoke-AkariGpuImportFile })
    $UI.Gpu_AbrirAdrenalin.Add_Click({ Open-AkariGpuAdrenalin })
    $UI.Gpu_AbrirTweaks.Add_Click({ Invoke-AkariNavigation -Name 'Tweaks' })
    $UI.Gpu_Perfis.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] {
            param($s, $e)
            $null = $s
            $b = $e.OriginalSource
            if ($null -eq $b -or [string]$b.Uid -ne 'importar') { return }
            $e.Handled = $true
            try { Invoke-AkariGpuProfileAction -Item $b.DataContext }
            catch { Show-AkariUnexpectedError -Exception $_.Exception }
        }, $true)
    $UI.Gpu_AmdAjustes.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] {
            param($s, $e)
            $null = $s
            $b = $e.OriginalSource
            if ($null -eq $b -or @('aplicar', 'desfazer') -notcontains [string]$b.Uid) { return }
            $e.Handled = $true
            try { Invoke-AkariGpuTweakAction -Item $b.DataContext -Acao ([string]$b.Uid) }
            catch { Show-AkariUnexpectedError -Exception $_.Exception }
        }, $true)

    # The first Sync comes from Enter-AkariGpuPage (Show-AkariPage calls it right after)
    Show-AkariGpuMode
    return $root
}

function Enter-AkariGpuPage {
    <#
    .SYNOPSIS
        Page shown: reads the page data again.
    .PARAMETER Parameter
        Not used by the Gpu page.
    #>
    [CmdletBinding()]
    param(
        [hashtable]$Parameter
    )
    $null = $Parameter
    Sync-AkariGpuPage
}


function Sync-AkariGpuPage {
    <#
    .SYNOPSIS
        Reloads the page after startup or a flow: mode from SystemInfo, card, profiles (NVIDIA)
        or tweaks and guide (AMD), and the jobs that read the details.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariGpuState
    if ($null -eq $state.Root) { return }
    $adapter = Get-AkariGpuAdapter -SystemInfo (Get-AkariShellState).SystemInfo
    $oldDriver = [string](Get-AkariObjectValue -InputObject $state.Adapter -Name 'Driver' -Default '')
    if ($null -ne $adapter -and $null -ne $state.Adapter -and $oldDriver -and
        [string]$state.Adapter.Nome -eq [string]$adapter.Nome -and [string]$state.Adapter.Fabricante -eq [string]$adapter.Fabricante) {
        # keep the driver already refined by nvidia-smi
        $adapter.Driver = $oldDriver
    }
    $state.Adapter = $adapter
    $state.Modo = Get-AkariGpuMode -Adapter $adapter
    Show-AkariGpuMode
    Show-AkariGpuCard
    switch ($state.Modo) {
        'nvidia' {
            Show-AkariGpuProfile
            Invoke-AkariGpuDetailsJob
        }
        'amd' {
            Show-AkariGpuAmd
            Invoke-AkariGpuTweakStateJob
        }
    }
}
