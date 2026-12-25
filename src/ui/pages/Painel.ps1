#Requires -Version 5.1
# Akari Optimizer v5 - src/ui/pages/Painel.ps1 (owner: UI-Pages)
# Painel (home) controller: header with the last optimization, live cards fed by the
# stats sampler, system card, before x after card, presets and footer.
# Contract: docs/ARCHITECTURE.md sections 15 and 22. Only defines functions.
# Heavy reads (history, stats.json, backups, restore points, protection, idle snapshot)
# run in jobs; the UI thread only formats data and touches controls.

function Get-AkariPainelState {
    <#
    .SYNOPSIS
        Returns the Painel state hashtable (script scope), creating it on first use.
    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $var = Get-Variable -Name 'AkariPainel' -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $var -or $null -eq $var.Value) {
        $script:AkariPainel = @{
            Root          = $null
            Presets       = $null
            Visible       = $false
            LiveHandle    = $null
            Window        = $null
            Cpu           = New-Object System.Collections.Generic.List[double]
            Antes         = $null
            DataJob       = $null
            DataPending   = $false
            MeasureJob    = $null
            MeasureRotulo = $null
            MeasureStart  = $null
            MedicaoAviso  = $null
            SubtitleRead  = $false
        }
    }
    return $script:AkariPainel
}

function ConvertTo-AkariPainelDate {
    <#
    .SYNOPSIS
        Local DateTime from a DateTime or an ISO 8601 string ($null when it cannot be read).
    .PARAMETER Value
        DateTime or string.
    .OUTPUTS
        System.DateTime or $null
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Value
    )
    if ($null -eq $Value) { return $null }
    if ($Value -is [datetime]) { return [datetime]$Value }
    if ($Value -is [System.DateTimeOffset]) { return $Value.LocalDateTime }
    $text = [string]$Value
    if (-not $text) { return $null }
    $parsed = [System.DateTimeOffset]::MinValue
    if ([System.DateTimeOffset]::TryParse($text, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsed)) {
        return $parsed.LocalDateTime
    }
    return $null
}

function Get-AkariPainelPresetName {
    <#
    .SYNOPSIS
        Localized name of a preset id (seguro, gamer, extremo).
    .PARAMETER PresetId
        Preset id.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$PresetId
    )
    return (Get-AkariText -Key ('preset.{0}.nome' -f $PresetId))
}

# ---------------------------------------------------------------- formatting (pure)

function Format-AkariPainelSubtitle {
    <#
    .SYNOPSIS
        Header subtitle from the last apply of the history.
    .PARAMETER LastApply
        Get-AkariLastApply entry or $null.
    .PARAMETER Now
        Reference time for the relative date.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object]$LastApply,

        [datetime]$Now = (Get-Date)
    )
    if ($null -eq $LastApply) { return (Get-AkariText -Key 'painel.subtitulo.nunca') }
    $date = ConvertTo-AkariPainelDate -Value (Get-AkariObjectValue -InputObject $LastApply -Name 'data')
    $resumo = Get-AkariObjectValue -InputObject $LastApply -Name 'resumo'
    $ok = [int](Get-AkariObjectValue -InputObject $resumo -Name 'ok' -Default 0)
    if ($null -eq $date -or $ok -le 0) { return (Get-AkariText -Key 'painel.subtitulo.nunca') }
    $when = Format-AkariRelativeTime -Date $date -Now $Now
    $preset = [string](Get-AkariObjectValue -InputObject $LastApply -Name 'preset' -Default '')
    if (@('seguro', 'gamer', 'extremo') -contains $preset) {
        return (Get-AkariText -Key 'painel.subtitulo.preset' -Count $ok -Arguments @($when, (Get-AkariPainelPresetName -PresetId $preset), $ok))
    }
    return (Get-AkariText -Key 'painel.subtitulo.manual' -Count $ok -Arguments @($when, $ok))
}

function Format-AkariPainelSystemInfo {
    <#
    .SYNOPSIS
        Texts of the Sistema card (CPU, GPU, RAM, Windows, Disco) from SystemInfo.
    .PARAMETER Info
        Get-AkariSystemInfo result.
    .OUTPUTS
        System.Collections.Hashtable with Cpu, Gpu, Ram, Windows, Disco.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [object]$Info
    )
    $unknown = Get-AkariText -Key 'comum.desconhecido'
    $out = @{ Cpu = $unknown; Gpu = $unknown; Ram = $unknown; Windows = $unknown; Disco = $unknown }

    $cpuName = [string](Get-AkariObjectValue -InputObject $Info -Name 'CpuNome' -Default '')
    $cores = Get-AkariObjectValue -InputObject $Info -Name 'Nucleos'
    $threads = Get-AkariObjectValue -InputObject $Info -Name 'Threads'
    if ($cpuName -and $null -ne $cores -and $null -ne $threads) {
        $out.Cpu = Get-AkariText -Key 'painel.sistema.cpuValor' -Arguments @($cpuName.Trim(), [int]$cores, [int]$threads)
    } elseif ($cpuName) { $out.Cpu = $cpuName.Trim() }

    $gpu = Get-AkariObjectValue -InputObject $Info -Name 'GpuPrincipal'
    if ($null -eq $gpu) { $gpu = @(Get-AkariObjectValue -InputObject $Info -Name 'Gpus' -Default @()) | Select-Object -First 1 }
    $gpuName = [string](Get-AkariObjectValue -InputObject $gpu -Name 'Nome' -Default '')
    if ($gpuName) {
        $vram = Get-AkariObjectValue -InputObject $gpu -Name 'VramGB'
        if ($null -ne $vram -and [double]$vram -gt 0) {
            $out.Gpu = Get-AkariText -Key 'painel.sistema.gpuValor' -Arguments @($gpuName.Trim(), (Format-AkariNumber -Value ([math]::Round([double]$vram)) -Decimals 0))
        } else { $out.Gpu = $gpuName.Trim() }
    }

    $ram = Get-AkariObjectValue -InputObject $Info -Name 'RamGB'
    if ($null -ne $ram -and [double]$ram -gt 0) {
        $ramText = Format-AkariNumber -Value ([math]::Round([double]$ram)) -Decimals 0
        $ramType = [string](Get-AkariObjectValue -InputObject $Info -Name 'RamTipo' -Default '')
        $ramMts = Get-AkariObjectValue -InputObject $Info -Name 'RamMTs'
        if ($ramType -and $null -ne $ramMts -and [int]$ramMts -gt 0) {
            $out.Ram = Get-AkariText -Key 'painel.sistema.ramValor' -Arguments @($ramText, $ramType, [int]$ramMts)
        } else { $out.Ram = Get-AkariText -Key 'painel.sistema.ramValorSimples' -Arguments @($ramText) }
    }

    $product = [string](Get-AkariObjectValue -InputObject $Info -Name 'WindowsProduto' -Default '')
    $build = Get-AkariObjectValue -InputObject $Info -Name 'Build'
    if ($product -and $null -ne $build) {
        $display = [string](Get-AkariObjectValue -InputObject $Info -Name 'DisplayVersion' -Default '')
        $out.Windows = ((Get-AkariText -Key 'painel.sistema.windowsValor' -Arguments @($product, $display, [int]$build)) -replace '\s{2,}', ' ')
    } elseif ($product) { $out.Windows = $product }

    $size = Get-AkariObjectValue -InputObject $Info -Name 'DiscoTamanhoGB'
    $free = Get-AkariObjectValue -InputObject $Info -Name 'DiscoLivreGB'
    if ($null -ne $size -and $null -ne $free -and [double]$size -gt 0) {
        $kind = [string](Get-AkariObjectValue -InputObject $Info -Name 'DiscoTipo' -Default '')
        if (-not $kind) { $kind = [string](Get-AkariObjectValue -InputObject $Info -Name 'DiscoSistema' -Default '') }
        # Size in GiB (rounded) -> decimal GB/TB, the way disks are sold (931 GiB = 1 TB)
        $decimalGb = [double]$size * 1.073741824
        if ($decimalGb -ge 990) {
            $tb = [math]::Round($decimalGb / 1000, 1)
            $decimals = 1
            if ($tb -eq [math]::Round($tb)) { $decimals = 0 }
            $sizeText = Get-AkariText -Key 'painel.sistema.tamanhoTB' -Arguments @((Format-AkariNumber -Value $tb -Decimals $decimals))
        } else {
            $sizeText = Get-AkariText -Key 'painel.sistema.tamanhoGB' -Arguments @((Format-AkariNumber -Value ([math]::Round($decimalGb)) -Decimals 0))
        }
        $out.Disco = ((Get-AkariText -Key 'painel.sistema.discoValor' -Arguments @($kind, $sizeText, (Format-AkariNumber -Value ([math]::Floor([double]$free)) -Decimals 0))).Trim())
    }
    return $out
}

function Format-AkariPainelProcessDiff {
    <#
    .SYNOPSIS
        "N a menos que antes da otimizacao" from the live count and the 'antes' snapshot.
    .PARAMETER Processos
        Live process count.
    .PARAMETER Antes
        'antes' snapshot of stats.json or $null.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [int]$Processos,

        [AllowNull()]
        [object]$Antes
    )
    $before = Get-AkariObjectValue -InputObject $Antes -Name 'processos'
    if ($null -eq $before) { return (Get-AkariText -Key 'painel.processos.semAntes') }
    $diff = [int]$before - $Processos
    if ($diff -gt 0) { return (Get-AkariText -Key 'painel.processos.menos' -Arguments @($diff)) }
    if ($diff -lt 0) { return (Get-AkariText -Key 'painel.processos.mais' -Arguments @(-$diff)) }
    return (Get-AkariText -Key 'painel.processos.igual')
}

function ConvertTo-AkariPainelPresetCard {
    <#
    .SYNOPSIS
        PresetCard row (ARCHITECTURE 12.2) from a preset of the manifest.
    .PARAMETER Preset
        Manifest.Presets item (presets.json + ItensVisiveis, RequerReinicio).
    .OUTPUTS
        Akari.BindableItem
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Preset
    )
    $id = [string](Get-AkariObjectValue -InputObject $Preset -Name 'id')
    $risco = [string](Get-AkariObjectValue -InputObject $Preset -Name 'risco' -Default 'baixo')
    $itens = [string[]]@(Get-AkariObjectValue -InputObject $Preset -Name 'ItensVisiveis' -Default @() | Where-Object { $_ })
    $count = $itens.Count
    $revisar = [bool](Get-AkariObjectValue -InputObject $Preset -Name 'revisar' -Default $false)
    if ($count -eq 0) {
        $resumo = Get-AkariText -Key 'painel.preset.vazio'
    } elseif ([bool](Get-AkariObjectValue -InputObject $Preset -Name 'RequerReinicio' -Default $false)) {
        $resumo = Get-AkariText -Key 'painel.preset.comReinicio' -Count $count
    } else {
        $resumo = Get-AkariText -Key 'painel.preset.semReinicio' -Count $count
    }
    $botao = Get-AkariText -Key 'painel.preset.aplicar'
    if ($revisar) { $botao = Get-AkariText -Key 'painel.preset.revisar' }
    return (ConvertTo-AkariBindableItem -Property @{
            Id               = $id
            Nome             = (Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $Preset -Name 'nome')))
            Descricao        = (Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $Preset -Name 'descricao')))
            Risco            = $risco
            RiscoRotuloLongo = (Get-AkariText -Key ('risco.rotulo.' + $risco))
            Resumo           = $resumo
            Revisar          = $revisar
            BotaoRotulo      = $botao
            Destaque         = [bool](Get-AkariObjectValue -InputObject $Preset -Name 'destaque' -Default $false)
            Habilitado       = ($count -gt 0)
            Itens            = $itens
        })
}

function Get-AkariPainelComparisonView {
    <#
    .SYNOPSIS
        What the Antes x Depois card shows, from Get-AkariStatsComparison.
    .PARAMETER Comparison
        { Antes; Depois; ProximoRotulo; SugerirDepois } or $null.
    .PARAMETER LastApply
        Get-AkariLastApply entry or $null (decides the hint when only 'antes' exists).
    .OUTPUTS
        System.Collections.Hashtable { Estado (vazio|antes|ambos); Meta; Linhas (Ram, Processos, Servicos: { Antes; Depois });
        Dica; MedirDepois (bool) }
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [AllowNull()]
        [object]$Comparison,

        [AllowNull()]
        [object]$LastApply
    )
    $view = @{ Estado = 'vazio'; Meta = ''; Linhas = @{}; Dica = ''; MedirDepois = $false }
    $antes = Get-AkariObjectValue -InputObject $Comparison -Name 'Antes'
    if ($null -eq $antes) { return $view }
    $depois = Get-AkariObjectValue -InputObject $Comparison -Name 'Depois'
    $pending = Get-AkariText -Key 'painel.antesDepois.pendente'
    $rows = @{
        Ram       = @{ Antes = (Get-AkariText -Key 'painel.antesDepois.valorGB' -Arguments @((Format-AkariNumber -Value ([double](Get-AkariObjectValue -InputObject $antes -Name 'ramUsadaGB' -Default 0)) -Decimals 1))); Depois = $pending }
        Processos = @{ Antes = (Format-AkariNumber -Value ([double](Get-AkariObjectValue -InputObject $antes -Name 'processos' -Default 0)) -Decimals 0); Depois = $pending }
        Servicos  = @{ Antes = (Format-AkariNumber -Value ([double](Get-AkariObjectValue -InputObject $antes -Name 'servicos' -Default 0)) -Decimals 0); Depois = $pending }
    }
    if ($null -ne $depois) {
        $view.Estado = 'ambos'
        $rows.Ram.Depois = Get-AkariText -Key 'painel.antesDepois.valorGB' -Arguments @((Format-AkariNumber -Value ([double](Get-AkariObjectValue -InputObject $depois -Name 'ramUsadaGB' -Default 0)) -Decimals 1))
        $rows.Processos.Depois = Format-AkariNumber -Value ([double](Get-AkariObjectValue -InputObject $depois -Name 'processos' -Default 0)) -Decimals 0
        $rows.Servicos.Depois = Format-AkariNumber -Value ([double](Get-AkariObjectValue -InputObject $depois -Name 'servicos' -Default 0)) -Decimals 0
        $when = ConvertTo-AkariPainelDate -Value (Get-AkariObjectValue -InputObject $depois -Name 'data')
        $date = ''
        if ($null -ne $when) { $date = Format-AkariDate -Date $when -Format dataCurta }
        $preset = [string](Get-AkariObjectValue -InputObject $depois -Name 'preset' -Default '')
        if (@('seguro', 'gamer', 'extremo') -contains $preset) {
            $view.Meta = Get-AkariText -Key 'painel.antesDepois.metaPreset' -Arguments @($date, (Get-AkariPainelPresetName -PresetId $preset))
        } else {
            $view.Meta = Get-AkariText -Key 'painel.antesDepois.metaManual' -Arguments @($date)
        }
    } else {
        $view.Estado = 'antes'
        $when = ConvertTo-AkariPainelDate -Value (Get-AkariObjectValue -InputObject $antes -Name 'data')
        if ($null -ne $when) { $view.Meta = Get-AkariText -Key 'painel.antesDepois.metaAntes' -Arguments @((Format-AkariDate -Date $when -Format dataCurta)) }
    }
    $view.Linhas = $rows

    $next = [string](Get-AkariObjectValue -InputObject $Comparison -Name 'ProximoRotulo' -Default 'antes')
    if ($next -eq 'depois' -and ($view.Estado -eq 'antes' -or [bool](Get-AkariObjectValue -InputObject $Comparison -Name 'SugerirDepois' -Default $false))) {
        $view.Dica = Get-AkariText -Key 'painel.antesDepois.sugestao'
        $view.MedirDepois = $true
    } elseif ($view.Estado -eq 'antes') {
        $applied = ConvertTo-AkariPainelDate -Value (Get-AkariObjectValue -InputObject $LastApply -Name 'data')
        $measured = ConvertTo-AkariPainelDate -Value (Get-AkariObjectValue -InputObject $antes -Name 'data')
        if ($null -ne $applied -and $null -ne $measured -and $applied -gt $measured) { $view.Dica = Get-AkariText -Key 'painel.antesDepois.aguardandoDepois' }
    }
    return $view
}

# ---------------------------------------------------------------- rendering (UI thread)

function Show-AkariPainelSystem {
    <#
    .SYNOPSIS
        Fills the Sistema card from the SystemInfo kept by the shell (skeleton until it exists).
    #>
    [CmdletBinding()]
    param()
    $info = (Get-AkariShellState).SystemInfo
    if ($null -eq $info) {
        $UI.Painel_SistemaValores.Visibility = [System.Windows.Visibility]::Hidden
        $UI.Painel_SistemaSkeleton.Visibility = [System.Windows.Visibility]::Visible
        $UI.Painel_CpuRotulo.Text = Get-AkariText -Key 'painel.sistema.cpu'
        return
    }
    $texts = Format-AkariPainelSystemInfo -Info $info
    $UI.Painel_SistemaCpu.Text = $texts.Cpu
    $UI.Painel_SistemaGpu.Text = $texts.Gpu
    $UI.Painel_SistemaRam.Text = $texts.Ram
    $UI.Painel_SistemaWindows.Text = $texts.Windows
    $UI.Painel_SistemaDisco.Text = $texts.Disco
    $UI.Painel_SistemaSkeleton.Visibility = [System.Windows.Visibility]::Collapsed
    $UI.Painel_SistemaValores.Visibility = [System.Windows.Visibility]::Visible
    $cores = Get-AkariObjectValue -InputObject $info -Name 'Nucleos'
    if ($null -ne $cores -and [int]$cores -gt 0) { $UI.Painel_CpuRotulo.Text = Get-AkariText -Key 'painel.cpu.rotulo' -Arguments @([int]$cores) }
    else { $UI.Painel_CpuRotulo.Text = Get-AkariText -Key 'painel.sistema.cpu' }
}

function Show-AkariPainelPreset {
    <#
    .SYNOPSIS
        Rebuilds the 3 preset cards from the manifest (empty until it is imported).
    #>
    [CmdletBinding()]
    param()
    $col = (Get-AkariPainelState).Presets
    $col.Clear()
    $manifest = $null
    try { $manifest = Get-AkariManifest } catch { $manifest = $null }
    if ($null -eq $manifest) { return }
    foreach ($p in @(Get-AkariObjectValue -InputObject $manifest -Name 'Presets' -Default @())) {
        if ($null -eq $p) { continue }
        $col.Add((ConvertTo-AkariPainelPresetCard -Preset $p))
    }
}

function Show-AkariPainelProtection {
    <#
    .SYNOPSIS
        Footer: system protection state (dot + text).
    .PARAMETER Protection
        Get-AkariSystemProtection result or $null (still reading).
    .PARAMETER Read
        $true when the read finished (a $null Protection then means it could not be read).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Protection,

        [bool]$Read = $true
    )
    $drive = [string](Get-AkariObjectValue -InputObject $Protection -Name 'Drive' -Default '')
    if (-not $drive) { $drive = [string]$env:SystemDrive }
    $enabled = Get-AkariObjectValue -InputObject $Protection -Name 'Habilitada'
    $brush = 'B.NeutralFg'
    if (-not $Read) {
        $text = Get-AkariText -Key 'painel.rodape.protecaoVerificando'
    } elseif ($null -eq $enabled) {
        $text = Get-AkariText -Key 'painel.rodape.protecaoDesconhecida' -Arguments @($drive)
    } elseif ([bool]$enabled) {
        $text = Get-AkariText -Key 'painel.rodape.protecaoAtiva' -Arguments @($drive)
        $brush = 'B.RiskLowFg'
    } else {
        $text = Get-AkariText -Key 'painel.rodape.protecaoDesligada' -Arguments @($drive)
        $brush = 'B.RiskHighFg'
    }
    $UI.Painel_ProtecaoTexto.Text = $text
    $UI.Painel_ProtecaoPonto.SetResourceReference([System.Windows.Shapes.Shape]::FillProperty, $brush)
}

function Show-AkariPainelLastBackup {
    <#
    .SYNOPSIS
        Footer: date of the newest backup (registry session or restore point).
    .PARAMETER Date
        Newest backup date or $null.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Date
    )
    $when = ConvertTo-AkariPainelDate -Value $Date
    if ($null -eq $when) { $UI.Painel_UltimoBackup.Text = Get-AkariText -Key 'painel.rodape.semBackup'; return }
    $UI.Painel_UltimoBackup.Text = Get-AkariText -Key 'painel.rodape.ultimoBackup' -Arguments @((Format-AkariDate -Date $when -Format dataCurta), (Format-AkariDate -Date $when -Format hora))
}

function Format-AkariPainelHealth {
    <#
    .SYNOPSIS
        Text of the "Saude do PC" card: "3 pedem atencao . 5 vale conferir . leitura de hoje 14:02".
    .PARAMETER Leitura
        { Resumo; Data } of the last saved reading, or $null.
    .PARAMETER Now
        Reference time (default: now).
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object]$Leitura,

        [System.Nullable[datetime]]$Now
    )
    if ($null -eq $Leitura) { return (Get-AkariText -Key 'painel.saude.nunca') }
    $ref = Get-Date
    if ($null -ne $Now) { $ref = [datetime]$Now }
    $data = [datetime]$Leitura.Data
    $hora = Format-AkariDate -Date $data -Format hora
    if ($data.Date -eq $ref.Date) { $quando = Get-AkariText -Key 'painel.saude.hoje' -Arguments @($hora) }
    else { $quando = Get-AkariText -Key 'painel.saude.data' -Arguments @((Format-AkariDate -Date $data -Format dataCurta), $hora) }
    return ('{0}{1}{2}' -f (Get-AkariDiagnosticoCountText -Resumo $Leitura.Resumo), (Get-AkariText -Key 'comum.separador'), $quando)
}

function Show-AkariPainelComparison {
    <#
    .SYNOPSIS
        Antes x Depois card: empty state, 'antes' only (pending) or both values.
    .PARAMETER Comparison
        Get-AkariStatsComparison result or $null.
    .PARAMETER LastApply
        Get-AkariLastApply entry or $null.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Comparison,

        [AllowNull()]
        [object]$LastApply
    )
    $state = Get-AkariPainelState
    $state.Antes = Get-AkariObjectValue -InputObject $Comparison -Name 'Antes'
    $view = Get-AkariPainelComparisonView -Comparison $Comparison -LastApply $LastApply
    $visible = [System.Windows.Visibility]::Visible
    $collapsed = [System.Windows.Visibility]::Collapsed
    $UI.Painel_AdMeta.Text = $view.Meta
    if ($view.Estado -eq 'vazio') {
        $UI.Painel_AdValores.Visibility = $collapsed
        $UI.Painel_AdVazio.Visibility = $visible
    } else {
        $UI.Painel_AdVazio.Visibility = $collapsed
        $UI.Painel_AdValores.Visibility = $visible
        $both = $view.Estado -eq 'ambos'
        $rows = @(
            @{ Antes = $UI.Painel_AdRamAntes; Seta = $UI.Painel_AdRamSeta; Depois = $UI.Painel_AdRamDepois; Linha = $view.Linhas.Ram },
            @{ Antes = $UI.Painel_AdProcessosAntes; Seta = $UI.Painel_AdProcessosSeta; Depois = $UI.Painel_AdProcessosDepois; Linha = $view.Linhas.Processos },
            @{ Antes = $UI.Painel_AdServicosAntes; Seta = $UI.Painel_AdServicosSeta; Depois = $UI.Painel_AdServicosDepois; Linha = $view.Linhas.Servicos }
        )
        foreach ($r in $rows) {
            $r.Antes.Text = $r.Linha.Antes
            $r.Depois.Text = $r.Linha.Depois
            if ($both) {
                $r.Antes.TextDecorations = [System.Windows.TextDecorations]::Strikethrough
                $r.Antes.SetResourceReference([System.Windows.Documents.TextElement]::ForegroundProperty, 'B.Strike')
                $r.Depois.FontSize = 22
                $r.Depois.SetResourceReference([System.Windows.Documents.TextElement]::ForegroundProperty, 'B.Text')
            } else {
                $r.Antes.TextDecorations = $null
                $r.Antes.SetResourceReference([System.Windows.Documents.TextElement]::ForegroundProperty, 'B.Text')
                $r.Depois.FontSize = 13
                $r.Depois.SetResourceReference([System.Windows.Documents.TextElement]::ForegroundProperty, 'B.TextSecondary')
            }
        }
    }
    $measuring = $null -ne $state.MeasureJob
    # The notice of the last measurement (not idle, discarded) stays until the next one
    $hint = $view.Dica
    if ($state.MedicaoAviso) { $hint = $state.MedicaoAviso }
    $UI.Painel_AdDicaTexto.Text = $hint
    if ($hint -and -not $measuring) { $UI.Painel_AdDica.Visibility = $visible } else { $UI.Painel_AdDica.Visibility = $collapsed }
    if ($view.MedirDepois) { $UI.Painel_AdMedirDepois.Visibility = $visible } else { $UI.Painel_AdMedirDepois.Visibility = $collapsed }
    $UI.Painel_AdMedir.IsEnabled = -not $measuring
    if ($measuring) { $UI.Painel_AdMedicao.Visibility = $visible } else { $UI.Painel_AdMedicao.Visibility = $collapsed }
}

function Show-AkariPainelSample {
    <#
    .SYNOPSIS
        Live cards: CPU % + sparkline (60 points), RAM in use + bar, processes + threads + difference.
    .PARAMETER Sample
        Get-AkariLiveSample result.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Sample
    )
    $state = Get-AkariPainelState
    $cpu = [double](Get-AkariObjectValue -InputObject $Sample -Name 'CpuPct' -Default 0)
    $cpu = [math]::Max([double]0, [math]::Min([double]100, $cpu))
    $state.Cpu.Add($cpu)
    while ($state.Cpu.Count -gt 60) { $state.Cpu.RemoveAt(0) }
    $UI.Painel_CpuValor.Text = Format-AkariNumber -Value ([math]::Round($cpu)) -Decimals 0
    $UI.Painel_CpuGrafico.Points = (ConvertTo-AkariPainelSparkline -Value $state.Cpu.ToArray())

    $used = [double](Get-AkariObjectValue -InputObject $Sample -Name 'RamUsadaGB' -Default 0)
    $UI.Painel_RamValor.Text = Format-AkariNumber -Value $used -Decimals 1
    $total = Get-AkariObjectValue -InputObject (Get-AkariShellState).SystemInfo -Name 'RamGB'
    if ($null -eq $total -or [double]$total -le 0) { $total = Get-AkariObjectValue -InputObject $Sample -Name 'RamTotalGB' -Default 0 }
    if ([double]$total -gt 0) { $UI.Painel_RamTotal.Text = Get-AkariText -Key 'painel.ram.total' -Arguments @((Format-AkariNumber -Value ([math]::Round([double]$total)) -Decimals 0)) }
    $UI.Painel_RamBarra.Value = [math]::Max([double]0, [math]::Min([double]100, [double](Get-AkariObjectValue -InputObject $Sample -Name 'RamPct' -Default 0)))

    $procs = [int](Get-AkariObjectValue -InputObject $Sample -Name 'Processos' -Default 0)
    $UI.Painel_ProcessosNumero.Text = Format-AkariNumber -Value $procs -Decimals 0
    $UI.Painel_Threads.Text = Get-AkariText -Key 'painel.processos.threads' -Arguments @((Format-AkariNumber -Value ([int](Get-AkariObjectValue -InputObject $Sample -Name 'Threads' -Default 0)) -Decimals 0))
    $UI.Painel_ProcessosDiferenca.Text = Format-AkariPainelProcessDiff -Processos $procs -Antes $state.Antes

    foreach ($pair in @(@($UI.Painel_CpuNumero, $UI.Painel_CpuSkeleton), @($UI.Painel_RamNumero, $UI.Painel_RamSkeleton), @($UI.Painel_ProcessosNumero, $UI.Painel_ProcessosSkeleton))) {
        $pair[0].Visibility = [System.Windows.Visibility]::Visible
        $pair[1].Visibility = [System.Windows.Visibility]::Collapsed
    }
}

function ConvertTo-AkariPainelSparkline {
    <#
    .SYNOPSIS
        Points of the CPU sparkline (240x24 canvas): the newest value on the right edge,
        one step per sample of a 60-sample window, 0-100% mapped to y 23..1.
    .PARAMETER Value
        CPU percentages, oldest first.
    .OUTPUTS
        System.Windows.Media.PointCollection
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [double[]]$Value
    )
    $points = [System.Windows.Media.PointCollection]::new()
    $n = $Value.Count
    if ($n -eq 0) { return , $points }
    $step = 240.0 / 59
    for ($i = 0; $i -lt $n; $i++) {
        $v = [math]::Max([double]0, [math]::Min([double]100, $Value[$i]))
        $x = 240.0 - ($n - 1 - $i) * $step
        $points.Add([System.Windows.Point]::new([math]::Round($x, 2), [math]::Round(23 - $v / 100 * 22, 2)))
    }
    if ($n -eq 1) { $points.Insert(0, [System.Windows.Point]::new(240.0 - $step, $points[0].Y)) }
    return , $points
}

# ---------------------------------------------------------------- live sampler

function Test-AkariPainelLive {
    <#
    .SYNOPSIS
        $true when the sampler started by the Painel is still running (its job may have died).
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $handle = (Get-AkariPainelState).LiveHandle
    if ($null -eq $handle) { return $false }
    return ([string](Get-AkariObjectValue -InputObject $handle -Name 'State') -eq 'Running')
}

function Resume-AkariPainelLive {
    <#
    .SYNOPSIS
        Starts the stats sampler while the page is visible and the window is not minimized
        (again when the previous sampler job is no longer running).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariPainelState
    if (-not $state.Visible -or (Test-AkariPainelLive)) { return }
    $window = (Get-AkariShellState).Window
    if ($null -ne $window -and $window.WindowState -eq [System.Windows.WindowState]::Minimized) { return }
    $state.LiveHandle = $null
    try {
        $state.LiveHandle = Start-AkariStatsSampler -OnSample { param($Sample) Receive-AkariPainelSample -Sample $Sample }
    } catch {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
}

function Suspend-AkariPainelLive {
    <#
    .SYNOPSIS
        Stops the stats sampler (page hidden or window minimized).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariPainelState
    if ($null -eq $state.LiveHandle) { return }
    $state.LiveHandle = $null
    try { Stop-AkariStatsSampler } catch { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
}

function Receive-AkariPainelSample {
    <#
    .SYNOPSIS
        OnSample of the sampler (UI thread): ignored when the page is not visible.
    .PARAMETER Sample
        Get-AkariLiveSample result.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Sample
    )
    if ($null -eq $Sample -or -not (Get-AkariPainelState).Visible) { return }
    Show-AkariPainelSample -Sample $Sample
}

function Sync-AkariPainelWindowState {
    <#
    .SYNOPSIS
        Window StateChanged: pauses the sampler while minimized.
    #>
    [CmdletBinding()]
    param()
    $window = (Get-AkariShellState).Window
    if ($null -ne $window -and $window.WindowState -eq [System.Windows.WindowState]::Minimized) { Suspend-AkariPainelLive }
    else { Resume-AkariPainelLive }
}

# ---------------------------------------------------------------- data job (history, stats, backups, protection)

function Invoke-AkariPainelDataJob {
    <#
    .SYNOPSIS
        Reads the last apply, the before/after comparison, the newest backup and the
        system protection in a job (a second request while one runs is queued once).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariPainelState
    if ($null -ne $state.DataJob) { $state.DataPending = $true; return }
    $state.DataPending = $false
    try {
        $state.DataJob = Invoke-AkariAsync -Name 'painel-dados' -ScriptBlock {
            param($Job, $Arguments)
            $null = $Job, $Arguments
            $newest = $null
            try {
                foreach ($s in @(Get-AkariBackupSession)) {
                    if ($null -ne $s -and $s.Data -is [datetime] -and ($null -eq $newest -or $s.Data -gt $newest)) { $newest = $s.Data }
                }
            } catch { Write-Verbose ('painel sessions: ' + $_.Exception.Message) }
            try {
                foreach ($p in @(Get-AkariRestorePoint)) {
                    if ($null -ne $p -and $p.Data -is [datetime] -and ($null -eq $newest -or $p.Data -gt $newest)) { $newest = $p.Data }
                }
            } catch { Write-Verbose ('painel restore points: ' + $_.Exception.Message) }
            $last = $null
            try { $last = Get-AkariLastApply } catch { Write-Verbose ('painel history: ' + $_.Exception.Message) }
            $comparison = $null
            try { $comparison = Get-AkariStatsComparison } catch { Write-Verbose ('painel stats: ' + $_.Exception.Message) }
            $saude = $null
            try {
                $leitura = Get-AkariDiagnostico
                if ($null -ne $leitura) { $saude = [pscustomobject]@{ Data = $leitura.Data; Resumo = (Get-AkariDiagnosticoResumo -Resultado @($leitura.Resultados)) } }
            } catch { Write-Verbose ('painel checkup: ' + $_.Exception.Message) }
            [pscustomobject]@{
                Protection   = (Get-AkariSystemProtection)
                LastApply    = $last
                Comparison   = $comparison
                UltimoBackup = $newest
                Saude        = $saude
            }
        } -OnDone { param($Result) Complete-AkariPainelData -Result $Result }
    } catch {
        $state.DataJob = $null
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
}

function Complete-AkariPainelData {
    <#
    .SYNOPSIS
        OnDone of the data job: subtitle, Antes x Depois, footer.
    .PARAMETER Result
        Async result { Status; Output; Error }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    $state = Get-AkariPainelState
    $state.DataJob = $null
    $data = $null
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Completed') {
        $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
        if ($output.Count -gt 0) { $data = $output[$output.Count - 1] }
    } else {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @([string](Get-AkariObjectValue -InputObject $Result -Name 'Error')))
    }
    Show-AkariPainelData -Data $data
    if ($state.DataPending) { Invoke-AkariPainelDataJob }
}

function Show-AkariPainelData {
    <#
    .SYNOPSIS
        Applies the data job result to the header, the Antes x Depois card and the footer.
    .PARAMETER Data
        { Protection; LastApply; Comparison; UltimoBackup; Saude } or $null (job failed: the texts
        already shown stay; a subtitle never read says the history could not be read).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Data
    )
    $state = Get-AkariPainelState
    if ($null -eq $Data) {
        if (-not $state.SubtitleRead) { $UI.Painel_Subtitulo.Text = Get-AkariText -Key 'painel.subtitulo.desconhecido' }
        Show-AkariPainelProtection -Protection (Get-AkariShellState).Protection -Read $true
        return
    }
    $state.SubtitleRead = $true
    $last = Get-AkariObjectValue -InputObject $Data -Name 'LastApply'
    $UI.Painel_Subtitulo.Text = Format-AkariPainelSubtitle -LastApply $last
    Show-AkariPainelComparison -Comparison (Get-AkariObjectValue -InputObject $Data -Name 'Comparison') -LastApply $last
    $protection = Get-AkariObjectValue -InputObject $Data -Name 'Protection'
    if ($null -ne $protection) { (Get-AkariShellState).Protection = $protection }
    else { $protection = (Get-AkariShellState).Protection }
    Show-AkariPainelProtection -Protection $protection -Read $true
    Show-AkariPainelLastBackup -Date (Get-AkariObjectValue -InputObject $Data -Name 'UltimoBackup')
    $UI.Painel_SaudeTexto.Text = Format-AkariPainelHealth -Leitura (Get-AkariObjectValue -InputObject $Data -Name 'Saude')
    # The screen reader says the name of the button, not the text inside it
    [System.Windows.Automation.AutomationProperties]::SetName($UI.Painel_Saude, ('{0}: {1}' -f (Get-AkariText -Key 'painel.saude.titulo'), $UI.Painel_SaudeTexto.Text))
}

# ---------------------------------------------------------------- idle measurement

function Invoke-AkariPainelMeasure {
    <#
    .SYNOPSIS
        "Medir agora" / "Medir o depois": waits for idle and averages samples in a job, with
        inline status and cancel. The snapshot is saved (stats.json) by a second short job,
        only when no flow ran during the measurement.
    .PARAMETER Rotulo
        antes or depois.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('antes', 'depois')]
        [string]$Rotulo
    )
    $state = Get-AkariPainelState
    if ($null -ne $state.MeasureJob) { return }
    if (Test-AkariFlowBusy) { return }
    $state.MeasureRotulo = $Rotulo
    $state.MeasureStart = Get-Date
    $state.MedicaoAviso = $null
    try {
        $state.MeasureJob = Invoke-AkariAsync -Name 'painel-medicao' -ScriptBlock {
            param($Job, $Arguments)
            $null = $Arguments
            $r = Invoke-AkariIdleSnapshot -Job $Job
            [pscustomobject]@{ Ok = [bool]$r.Ok; Motivo = $r.Motivo; Snapshot = $r.Snapshot }
        } -OnProgress { param($Data) Receive-AkariPainelMeasureProgress -Data $Data } -OnDone { param($Result) Complete-AkariPainelMeasure -Result $Result }
    } catch {
        $state.MeasureJob = $null
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
        return
    }
    $UI.Painel_AdMedicaoTexto.Text = Get-AkariText -Key 'painel.medicao.aguardando' -Arguments @(30)
    $UI.Painel_AdCancelar.IsEnabled = $true
    $UI.Painel_AdMedicao.Visibility = [System.Windows.Visibility]::Visible
    $UI.Painel_AdDica.Visibility = [System.Windows.Visibility]::Collapsed
    $UI.Painel_AdMedir.IsEnabled = $false
}

function Receive-AkariPainelMeasureProgress {
    <#
    .SYNOPSIS
        Progress of the measurement job: waiting for idle or sampling.
    .PARAMETER Data
        { Fase='aguardando'; Restante } or { Fase='amostrando'; Amostra; Total }.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Data
    )
    $phase = [string](Get-AkariObjectValue -InputObject $Data -Name 'Fase' -Default '')
    if ($phase -eq 'aguardando') {
        $UI.Painel_AdMedicaoTexto.Text = Get-AkariText -Key 'painel.medicao.aguardando' -Arguments @([int](Get-AkariObjectValue -InputObject $Data -Name 'Restante' -Default 0))
    } elseif ($phase -eq 'amostrando') {
        $UI.Painel_AdMedicaoTexto.Text = Get-AkariText -Key 'painel.medicao.amostrando' -Arguments @([int](Get-AkariObjectValue -InputObject $Data -Name 'Amostra' -Default 0), [int](Get-AkariObjectValue -InputObject $Data -Name 'Total' -Default 0))
    }
}

function Request-AkariPainelMeasureCancel {
    <#
    .SYNOPSIS
        "Cancelar medicao": cooperative stop of the measurement job.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariPainelState
    if ($null -eq $state.MeasureJob) { return }
    $UI.Painel_AdCancelar.IsEnabled = $false
    try { Stop-AkariAsync -Handle $state.MeasureJob } catch { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
}

function Test-AkariPainelFlowDuringMeasure {
    <#
    .SYNOPSIS
        $true when an exclusive job (apply, restore, script...) is running now or started after
        the measurement began: the snapshot would mix before and after and must be discarded.
        (No exclusive job was running when it began: Invoke-AkariPainelMeasure checks that.)
    .PARAMETER Since
        Start of the measurement.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [datetime]$Since
    )
    if (Test-AkariBusy) { return $true }
    foreach ($h in @(Get-AkariAsyncJob)) {
        if ($null -eq $h -or -not [bool](Get-AkariObjectValue -InputObject $h -Name 'Exclusive' -Default $false)) { continue }
        $started = Get-AkariObjectValue -InputObject $h -Name 'StartedAt'
        if ($started -is [datetime] -and $started -ge $Since) { return $true }
    }
    return $false
}

function Complete-AkariPainelMeasure {
    <#
    .SYNOPSIS
        OnDone of the measurement job: saves the snapshot in a short job, or keeps an inline
        notice (PC not idle, a flow ran meanwhile) until the next measurement.
    .PARAMETER Result
        Async result { Status; Output; Error }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    $state = Get-AkariPainelState
    $state.MeasureJob = $null
    $UI.Painel_AdMedicao.Visibility = [System.Windows.Visibility]::Collapsed
    $UI.Painel_AdMedir.IsEnabled = $true
    $status = [string](Get-AkariObjectValue -InputObject $Result -Name 'Status')
    $out = $null
    $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
    if ($output.Count -gt 0) { $out = $output[$output.Count - 1] }
    $snapshot = Get-AkariObjectValue -InputObject $out -Name 'Snapshot'
    if ($status -eq 'Completed' -and [bool](Get-AkariObjectValue -InputObject $out -Name 'Ok' -Default $false) -and $null -ne $snapshot) {
        if (Test-AkariPainelFlowDuringMeasure -Since $state.MeasureStart) {
            $state.MedicaoAviso = Get-AkariText -Key 'painel.medicao.descartada'
            Write-AkariLog -Level AVISO -Message $state.MedicaoAviso
        } else {
            Save-AkariPainelMeasure -Snapshot $snapshot -Rotulo $state.MeasureRotulo
            return
        }
    } elseif ($status -eq 'Completed' -and [string](Get-AkariObjectValue -InputObject $out -Name 'Motivo' -Default '') -eq 'naoOcioso') {
        $state.MedicaoAviso = Get-AkariText -Key 'painel.medicao.naoOcioso'
    } elseif ($status -eq 'Failed') {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @([string](Get-AkariObjectValue -InputObject $Result -Name 'Error')))
    }
    $UI.Painel_AdDicaTexto.Text = [string]$state.MedicaoAviso
    if ($state.MedicaoAviso) { $UI.Painel_AdDica.Visibility = [System.Windows.Visibility]::Visible }
}

function Save-AkariPainelMeasure {
    <#
    .SYNOPSIS
        Short job that appends the measured snapshot to stats.json (the only writer, section 5),
        then the toast and a new read of the card.
    .PARAMETER Snapshot
        Snapshot of Invoke-AkariIdleSnapshot.
    .PARAMETER Rotulo
        antes or depois.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [object]$Snapshot,

        [Parameter(Mandatory)]
        [ValidateSet('antes', 'depois')]
        [string]$Rotulo
    )
    if (-not $PSCmdlet.ShouldProcess('stats.json', 'save ' + $Rotulo)) { return }
    try {
        [void](Invoke-AkariAsync -Name 'painel-medicao-salvar' -Arguments @{ Snapshot = $Snapshot; Rotulo = $Rotulo } -ScriptBlock {
                param($Job, $Arguments)
                $null = $Job
                Save-AkariStatsSnapshot -Snapshot $Arguments.Snapshot -Rotulo $Arguments.Rotulo
            } -OnDone { param($Result) Complete-AkariPainelMeasureSave -Result $Result })
    } catch {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
}

function Complete-AkariPainelMeasureSave {
    <#
    .SYNOPSIS
        OnDone of the save job: toast when stats.json got the snapshot, then the card is read again.
    .PARAMETER Result
        Async result { Status; Output; Error }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Completed' -and $output.Count -gt 0 -and $output[$output.Count - 1]) {
        Show-AkariToast -Text (Get-AkariText -Key 'painel.medicao.salva')
    } elseif ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Failed') {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @([string](Get-AkariObjectValue -InputObject $Result -Name 'Error')))
    }
    Invoke-AkariPainelDataJob
}

# ---------------------------------------------------------------- actions

function Invoke-AkariPainelPresetAction {
    <#
    .SYNOPSIS
        Button of a preset card (Aplicar or Revisar): the apply flow with the preset. ConfirmApply
        always opens; for Extremo the high-risk items come unchecked with the warning, and that
        is where the user reviews them (ARCHITECTURE 15, 22.5).
    .PARAMETER Item
        PresetCard row.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Item
    )
    $id = [string]$Item['Id']
    if (@('seguro', 'gamer', 'extremo') -notcontains $id) { return }
    if (-not [bool]$Item['Habilitado']) { return }
    $items = @(Get-AkariPresetItem -PresetId $id | Where-Object { $null -ne $_ })
    if ($items.Count -eq 0) { return }
    Invoke-AkariApplyFlow -Items $items -Action Apply -Preset $id -Source painel
}

# ---------------------------------------------------------------- page contract

function Initialize-AkariPainelPage {
    <#
    .SYNOPSIS
        First navigation: loads Painel.xaml, creates the preset collection and wires the events.
    .OUTPUTS
        The page root (UserControl).
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $script:AkariPainel = $null
    $state = Get-AkariPainelState
    $root = Import-AkariXaml -Path (Join-Path (Get-AkariPath -Name Src) 'ui\pages\Painel.xaml')
    $state.Root = $root
    $state.Presets = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $UI.Painel_Presets.ItemsSource = $state.Presets

    $UI.Painel_RestaurarBackup.Add_Click({ Invoke-AkariNavigation -Name 'Backup' })
    $UI.Painel_CriarPonto.Add_Click({ Invoke-AkariRestorePointFlow })
    $UI.Painel_Log.Add_Click({ Invoke-AkariNavigation -Name 'Log' })
    $UI.Painel_Saude.Add_Click({ Invoke-AkariNavigation -Name 'Diagnostico' })
    $UI.Painel_AdMedir.Add_Click({ Invoke-AkariPainelMeasure -Rotulo 'antes' })
    $UI.Painel_AdMedirDepois.Add_Click({ Invoke-AkariPainelMeasure -Rotulo 'depois' })
    $UI.Painel_AdCancelar.Add_Click({ Request-AkariPainelMeasureCancel })
    $UI.Painel_Presets.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] {
            param($s, $e)
            $null = $s
            $b = $e.OriginalSource
            if ($null -eq $b -or [string]$b.Uid -ne 'aplicar') { return }
            $e.Handled = $true
            try { Invoke-AkariPainelPresetAction -Item $b.DataContext }
            catch { Show-AkariUnexpectedError -Exception $_.Exception }
        }, $true)

    Show-AkariPainelProtection -Protection (Get-AkariShellState).Protection -Read ($null -ne (Get-AkariShellState).Protection)
    $UI.Painel_UltimoBackup.Text = ''
    Show-AkariPainelSystem
    Show-AkariPainelPreset
    return $root
}

function Enter-AkariPainelPage {
    <#
    .SYNOPSIS
        Page shown: starts the live sampler and reads the page data again.
    .PARAMETER Parameter
        Not used by the Painel.
    #>
    [CmdletBinding()]
    param(
        [hashtable]$Parameter
    )
    $null = $Parameter
    $state = Get-AkariPainelState
    $state.Visible = $true
    $window = (Get-AkariShellState).Window
    if ($null -ne $window -and -not [object]::ReferenceEquals($window, $state.Window)) {
        $state.Window = $window
        $window.Add_StateChanged({ Sync-AkariPainelWindowState })
    }
    Resume-AkariPainelLive
    Sync-AkariPainelPage
}

function Exit-AkariPainelPage {
    <#
    .SYNOPSIS
        Page hidden: stops the live sampler.
    #>
    [CmdletBinding()]
    param()
    (Get-AkariPainelState).Visible = $false
    Suspend-AkariPainelLive
}

function Sync-AkariPainelPage {
    <#
    .SYNOPSIS
        Reloads the page after startup or a flow: system card, presets and the data job.
    #>
    [CmdletBinding()]
    param()
    if ($null -eq (Get-AkariPainelState).Root) { return }
    Show-AkariPainelSystem
    Show-AkariPainelPreset
    Invoke-AkariPainelDataJob
}
