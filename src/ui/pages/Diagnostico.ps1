#Requires -Version 5.1
# Akari Optimizer v5 - src/ui/pages/Diagnostico.ps1 (owner: UI-Pages)
# "Diagnostico do PC" page controller: runs the read-only checks in a worker, shows the findings by
# group, the guides and the tweaks ready to apply. Only defines functions.
# Nothing is fixed from here: the buttons open Invoke-AkariApplyFlow (ConfirmApply, backup and
# restore point), a validated shortcut, another page or a guide.

function Get-AkariDiagnosticoState {
    <#
    .SYNOPSIS
        Returns the Diagnostico page state hashtable (script scope), creating it on first use.
    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $var = Get-Variable -Name 'AkariDiagnostico' -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $var -or $null -eq $var.Value) {
        $script:AkariDiagnostico = @{
            Root           = $null
            Lista          = $null
            Leitura        = $null
            Lida           = $false
            Manifest       = $null
            Filtro         = 'todos'
            Aberto         = @{ atencao = $true; conferir = $true; ok = $false; semLeitura = $false }
            Expandidos     = @{}
            Recomendados   = @()
            Handle         = $null
            Desatualizada  = $false
            PrimeiraFechada = $false
            Retorno        = $null
        }
    }
    return $script:AkariDiagnostico
}

# ---------------------------------------------------------------- rows (pure)

function Get-AkariDiagnosticoGroup {
    <#
    .SYNOPSIS
        Group of a result: atencao, conferir, ok or semLeitura (indisponivel and erro).
    .PARAMETER Status
        Status of the result.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Status)
    if ($Status -in 'atencao', 'conferir', 'ok') { return $Status }
    return 'semLeitura'
}

function Get-AkariDiagnosticoCountText {
    <#
    .SYNOPSIS
        "2 pedem atencao . 6 vale conferir . 1 sem leitura" (and "17 estao certos" with -Todos).
        "Tudo certo" only when every check answered.
    .PARAMETER Resumo
        Result of Get-AkariDiagnosticoResumo.
    .PARAMETER Todos
        Also counts the checks without findings.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object]$Resumo,

        [switch]$Todos
    )
    $parts = @()
    if ([int]$Resumo.Atencao -gt 0) { $parts += Get-AkariText -Key 'diag.conta.atencao' -Count ([int]$Resumo.Atencao) }
    if ([int]$Resumo.Conferir -gt 0) { $parts += Get-AkariText -Key 'diag.conta.conferir' -Count ([int]$Resumo.Conferir) }
    if ($Todos -and [int]$Resumo.Ok -gt 0) { $parts += Get-AkariText -Key 'diag.conta.ok' -Count ([int]$Resumo.Ok) }
    if ([int]$Resumo.SemLeitura -gt 0) { $parts += Get-AkariText -Key 'diag.conta.semLeitura' -Count ([int]$Resumo.SemLeitura) }
    if ($parts.Count -eq 0) { return (Get-AkariText -Key 'diag.conta.nada') }
    return ($parts -join (Get-AkariText -Key 'comum.separador'))
}

function Get-AkariDiagnosticoOpenLink {
    <#
    .SYNOPSIS
        Buttons "Abrir ..." of a check: visible shortcuts and pages, at most two.
    .PARAMETER Check
        diagnostico.json item.
    .PARAMETER Manifest
        Imported manifest.
    .OUTPUTS
        { Tipo; Alvo; Rotulo; Atalho }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Check,

        [Parameter(Mandatory)]
        [object]$Manifest
    )
    foreach ($a in @(Get-AkariObjectValue -InputObject $Check -Name 'abrir' -Default @())) {
        if ($null -eq $a) { continue }
        $alvo = [string]$a.alvo
        if ([string]$a.tipo -eq 'atalho') {
            $at = @($Manifest.Atalhos | Where-Object { [string]$_.id -eq $alvo -and [bool](Get-AkariObjectValue -InputObject $_ -Name 'Visivel' -Default $true) }) | Select-Object -First 1
            if ($null -eq $at) { continue }
            $rotulo = Get-AkariText -Key 'diag.abrir.config'
            if ([string]$at.tipo -eq 'comando') { $rotulo = Get-AkariText -Key 'diag.abrir.alvo' -Arguments @((Get-AkariText -Key ([string]$at.nome))) }
            [pscustomobject]@{ Tipo = 'atalho'; Alvo = $alvo; Rotulo = $rotulo; Atalho = $at }
        } else {
            $rotulo = Get-AkariText -Key 'diag.abrir.manutencao'
            if ($alvo -ne 'Scripts') { $rotulo = Get-AkariText -Key 'diag.abrir.pagina' -Arguments @((Get-AkariText -Key ('nav.' + $alvo.ToLowerInvariant()))) }
            [pscustomobject]@{ Tipo = 'pagina'; Alvo = $alvo; Rotulo = $rotulo; Atalho = $null }
        }
    }
}

function ConvertTo-AkariDiagnosticoRow {
    <#
    .SYNOPSIS
        Row of a finding for the list.
    .PARAMETER Check
        diagnostico.json item.
    .PARAMETER Resultado
        Result of the check.
    .PARAMETER Manifest
        Imported manifest (tweaks and shortcuts).
    .PARAMETER Expandido
        Starts open.
    .OUTPUTS
        Akari.BindableItem
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Check,

        [Parameter(Mandatory)]
        [object]$Resultado,

        [Parameter(Mandatory)]
        [object]$Manifest,

        [bool]$Expandido
    )
    $icons = @{ estabilidade = 0xE9D9; hardware = 0xE950; jogo = 0xE7FC; atualizacoes = 0xE895 }
    $name = Get-AkariText -Key ([string]$Check.titulo)
    $problema = $Resultado.Status -in 'atencao', 'conferir'

    $agora = [string]$Resultado.Agora
    $esperado = [string]$Resultado.Esperado
    $valores = $agora
    $valoresTitulo = Get-AkariText -Key 'diag.detalhe.agora'
    if ($problema -and $agora -and $esperado) {
        $valores = '{0} {1} {2}' -f $agora, [char]0x2192, $esperado
        $valoresTitulo = Get-AkariText -Key 'diag.detalhe.valores'
    }

    # Names behind a count (devices, startup programs): the evidence line only has room for some
    $nomes = @(@(Get-AkariObjectValue -InputObject $Resultado.Dados -Name 'nomes' -Default @()) | Where-Object { $_ })
    $nomesTexto = ''
    if ($nomes.Count -gt 0) {
        $nomesTexto = @($nomes | Select-Object -First 12) -join "`n"
        if ($nomes.Count -gt 12) { $nomesTexto += "`n" + (Get-AkariText -Key 'diag.detalhe.mais' -Count ($nomes.Count - 12)) }
    }

    $tweaks = @(Get-AkariDiagnosticoTweak -Check $Check -Resultado $Resultado -Tweak @($Manifest.Tweaks))
    $corrigir = ''
    if ($tweaks.Count -gt 0) {
        $key = 'diag.corrigir'
        if (@($Resultado.Tweaks).Count -gt 0) { $key = 'diag.reaplicar' }
        $corrigir = Get-AkariText -Key $key -Count $tweaks.Count
    }

    $links = @()
    if ($problema) { $links = @(Get-AkariDiagnosticoOpenLink -Check $Check -Manifest $Manifest) }
    $rotulos = @('', '')
    for ($i = 0; $i -lt $links.Count -and $i -lt 2; $i++) { $rotulos[$i] = [string]$links[$i].Rotulo }

    # The guide teaches the usual fix: it goes away when this finding is solved in another way
    $resolver = [string]$Check.comoResolver
    $guia = [string](Get-AkariObjectValue -InputObject $Check -Name 'guia' -Default '')
    if ($Resultado.Resolver) { $resolver = [string]$Resultado.Resolver; $guia = '' }

    $mudanca = [string](Get-AkariObjectValue -InputObject $Resultado -Name 'Mudanca' -Default '')
    $mudancaRotulo = ''
    if ($mudanca -eq 'novo' -or $mudanca -eq 'resolvido') { $mudancaRotulo = Get-AkariText -Key ('diag.mudanca.' + $mudanca) }
    $categoria = [string]$Check.categoria
    return (ConvertTo-AkariBindableItem -Property @{
            EhGrupo       = $false
            EhLinha       = $true
            Id            = [string]$Check.id
            Grupo         = Get-AkariDiagnosticoGroup -Status $Resultado.Status
            Nome          = $name
            Icone         = [string][char]$icons[$categoria]
            Evidencia     = Get-AkariCheckEvidence -Resultado $Resultado
            CategoriaNome = Get-AkariText -Key ('diag.categoria.' + $categoria)
            Provavel      = $problema -and $Resultado.Confianca -eq 'provavel'
            TemMudanca    = [bool]$mudancaRotulo
            MudancaRotulo = $mudancaRotulo
            Expandido     = $Expandido
            DetalhesRotulo = Get-AkariText -Key 'diag.linha.detalhesDe' -Arguments @($name)
            Problema      = $problema
            PorQue        = Get-AkariText -Key ([string]$Check.porQueImporta)
            Resolver      = Get-AkariText -Key $resolver
            TemValores    = [bool]$valores
            ValoresTitulo = $valoresTitulo
            Valores       = $valores
            TemNomes      = [bool]$nomesTexto
            Nomes         = $nomesTexto
            TemCorrigir   = $tweaks.Count -gt 0
            CorrigirRotulo = $corrigir
            Tweaks        = $tweaks
            TemGuia       = $problema -and [bool]$guia
            Guia          = $guia
            Links         = $links
            TemAbrir1     = [bool]$rotulos[0]
            Abrir1Rotulo  = $rotulos[0]
            TemAbrir2     = [bool]$rotulos[1]
            Abrir2Rotulo  = $rotulos[1]
        })
}

function ConvertTo-AkariDiagnosticoGroupRow {
    <#
    .SYNOPSIS
        Header row of a group.
    .PARAMETER Grupo
        atencao, conferir, ok or semLeitura.
    .PARAMETER Contagem
        Checks in the group.
    .PARAMETER Resolvidos
        Findings solved since the previous reading (group ok).
    .PARAMETER Expandido
        Group open.
    .OUTPUTS
        Akari.BindableItem
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('atencao', 'conferir', 'ok', 'semLeitura')]
        [string]$Grupo,

        [int]$Contagem,

        [int]$Resolvidos,

        [bool]$Expandido
    )
    $nota = ''
    if ($Resolvidos -gt 0) { $nota = Get-AkariText -Key 'diag.grupo.resolvidos' -Count $Resolvidos }
    $nome = Get-AkariText -Key ('diag.grupo.' + $Grupo)
    $chave = 'diag.grupo.fechado'
    if ($Expandido) { $chave = 'diag.grupo.aberto' }
    return (ConvertTo-AkariBindableItem -Property @{
            EhGrupo   = $true
            EhLinha   = $false
            Grupo     = $Grupo
            Nome      = $nome
            Rotulo    = Get-AkariText -Key $chave -Arguments @($nome, (Get-AkariText -Key 'diag.checagens' -Count $Contagem))
            Contagem  = [string]$Contagem
            Nota      = $nota
            Expandido = $Expandido
        })
}

# ---------------------------------------------------------------- page

function Get-AkariDiagnosticoManifest {
    <#
    .SYNOPSIS
        Imported manifest, or $null while the startup job did not finish.
    #>
    [CmdletBinding()]
    param()
    try { return (Get-AkariManifest) } catch { Write-Verbose $_.Exception.Message; return $null }
}

function Sync-AkariDiagnosticoList {
    <#
    .SYNOPSIS
        Rebuilds the list from the reading, the filter and the open groups.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariDiagnosticoState
    $state.Lista.Clear()
    $leitura = $state.Leitura
    $manifest = $state.Manifest
    $visible = [System.Windows.Visibility]::Visible
    $collapsed = [System.Windows.Visibility]::Collapsed
    $lendo = $null -ne $state.Handle
    $UI.Diagnostico_Skeleton.Visibility = $collapsed
    $UI.Diagnostico_Vazio.Visibility = $collapsed
    if ($null -eq $leitura -or $null -eq $manifest) {
        if ($lendo) { $UI.Diagnostico_Skeleton.Visibility = $visible; return }
        $UI.Diagnostico_VazioTitulo.Text = Get-AkariText -Key 'diag.vazio.titulo'
        $UI.Diagnostico_VazioTexto.Text = Get-AkariText -Key 'diag.vazio.texto'
        $UI.Diagnostico_Vazio.Visibility = $visible
        return
    }
    $byId = @{}
    foreach ($c in @($manifest.Diagnostico)) { $byId[[string]$c.id] = $c }
    $grupos = @{ atencao = @(); conferir = @(); ok = @(); semLeitura = @() }
    foreach ($r in @($leitura.Resultados)) {
        if ($byId.ContainsKey($r.Id)) { $grupos[(Get-AkariDiagnosticoGroup -Status $r.Status)] += $r }
    }
    foreach ($g in 'atencao', 'conferir', 'ok', 'semLeitura') {
        $itens = @($grupos[$g])
        if ($itens.Count -eq 0) { continue }
        if ($state.Filtro -ne 'todos' -and $state.Filtro -ne $g) { continue }
        # A group chosen by its chip is always open
        $aberto = [bool]$state.Aberto[$g] -or $state.Filtro -eq $g
        $resolvidos = @($itens | Where-Object { [string](Get-AkariObjectValue -InputObject $_ -Name 'Mudanca') -eq 'resolvido' })
        $state.Lista.Add((ConvertTo-AkariDiagnosticoGroupRow -Grupo $g -Contagem $itens.Count -Resolvidos $resolvidos.Count -Expandido $aberto))
        if (-not $aberto) { continue }
        # What was solved comes first
        foreach ($r in @($resolvidos) + @($itens | Where-Object { $resolvidos -notcontains $_ })) {
            $state.Lista.Add((ConvertTo-AkariDiagnosticoRow -Check $byId[$r.Id] -Resultado $r -Manifest $manifest -Expandido ([bool]$state.Expandidos[$r.Id])))
        }
    }
    if ($state.Lista.Count -eq 0) {
        $UI.Diagnostico_VazioTitulo.Text = Get-AkariText -Key 'diag.vazioGrupo.titulo'
        $UI.Diagnostico_VazioTexto.Text = Get-AkariText -Key 'diag.vazioGrupo.texto'
        $UI.Diagnostico_Vazio.Visibility = $visible
    }
}

function Sync-AkariDiagnosticoHeader {
    <#
    .SYNOPSIS
        Subtitle, chip counts, first-reading card, footer and buttons.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariDiagnosticoState
    $visible = [System.Windows.Visibility]::Visible
    $collapsed = [System.Windows.Visibility]::Collapsed
    $leitura = $state.Leitura
    $lendo = $null -ne $state.Handle
    $resumo = Get-AkariDiagnosticoResumo -Resultado @()
    if ($null -ne $leitura) { $resumo = Get-AkariDiagnosticoResumo -Resultado @($leitura.Resultados) }
    $UI.Diagnostico_ChipTodos.Tag = [string]$resumo.Total
    $UI.Diagnostico_ChipAtencao.Tag = [string]$resumo.Atencao
    $UI.Diagnostico_ChipConferir.Tag = [string]$resumo.Conferir
    $UI.Diagnostico_ChipOk.Tag = [string]$resumo.Ok

    if ($lendo) { $UI.Diagnostico_Subtitulo.Text = Get-AkariText -Key 'diag.subtitulo.lendo' }
    elseif ($null -eq $leitura) { $UI.Diagnostico_Subtitulo.Text = Get-AkariText -Key 'diag.subtitulo.nunca' }
    else {
        $UI.Diagnostico_Subtitulo.Text = Get-AkariText -Key 'diag.subtitulo.leitura' -Arguments @((Format-AkariRelativeTime -Date $leitura.Data), (Get-AkariText -Key 'diag.checagens' -Count $resumo.Total))
    }

    $primeira = $null -ne $leitura -and [bool]$leitura.Primeira -and -not $state.PrimeiraFechada -and -not $lendo
    $UI.Diagnostico_Primeira.Visibility = $collapsed
    if ($primeira) {
        $UI.Diagnostico_PrimeiraTexto.Text = Get-AkariDiagnosticoCountText -Resumo $resumo -Todos
        $UI.Diagnostico_Primeira.Visibility = $visible
    }

    # Low risk and reversible tweaks of the findings; the rest only from its own row
    $rec = [ordered]@{}
    if ($null -ne $leitura -and $null -ne $state.Manifest) {
        $byId = @{}
        foreach ($c in @($state.Manifest.Diagnostico)) { $byId[[string]$c.id] = $c }
        foreach ($r in @($leitura.Resultados)) {
            if (-not $byId.ContainsKey($r.Id)) { continue }
            foreach ($t in @(Get-AkariDiagnosticoTweak -Check $byId[$r.Id] -Resultado $r -Tweak @($state.Manifest.Tweaks))) {
                if ($null -ne $t -and (Test-AkariDiagnosticoRecomendado -Tweak $t)) { $rec[[string]$t.id] = $t }
            }
        }
    }
    $state.Recomendados = @($rec.Values)
    $n = $state.Recomendados.Count
    if ($n -gt 0) {
        $UI.Diagnostico_RodapeTitulo.Text = Get-AkariText -Key 'diag.rodape' -Count $n
        $UI.Diagnostico_RodapeTexto.Text = Get-AkariText -Key 'diag.rodape.texto'
        $UI.Diagnostico_Ativar.Content = Get-AkariText -Key 'diag.ativar' -Count $n
    } elseif ($null -eq $leitura) {
        $UI.Diagnostico_RodapeTitulo.Text = Get-AkariText -Key 'diag.rodape.espera'
        $UI.Diagnostico_RodapeTexto.Text = Get-AkariText -Key 'diag.rodape.espera.texto'
        $UI.Diagnostico_Ativar.Content = Get-AkariText -Key 'diag.acao.ativar'
    } else {
        $UI.Diagnostico_RodapeTitulo.Text = Get-AkariText -Key 'diag.rodape.nenhum'
        $UI.Diagnostico_RodapeTexto.Text = Get-AkariText -Key 'diag.rodape.nada'
        $UI.Diagnostico_Ativar.Content = Get-AkariText -Key 'diag.acao.ativar'
    }
    $UI.Diagnostico_Ativar.IsEnabled = $n -gt 0 -and -not $lendo
    $UI.Diagnostico_VerMuda.IsEnabled = $n -gt 0
    $UI.Diagnostico_Relatorio.IsEnabled = $null -ne $leitura -and -not $lendo
    $UI.Diagnostico_Analisar.IsEnabled = -not $lendo -and $null -ne $state.Manifest
    $UI.Diagnostico_Profunda.IsEnabled = -not $lendo -and $null -ne $state.Manifest
    if ($lendo) { $UI.Diagnostico_Progresso.Visibility = $visible } else { $UI.Diagnostico_Progresso.Visibility = $collapsed }
}

function Select-AkariDiagnosticoFilter {
    <#
    .SYNOPSIS
        Chip clicked: todos, atencao, conferir or ok.
    .PARAMETER Filtro
        Group to show.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('todos', 'atencao', 'conferir', 'ok')]
        [string]$Filtro
    )
    $state = Get-AkariDiagnosticoState
    if ($state.Filtro -eq $Filtro) { return }
    $state.Filtro = $Filtro
    Sync-AkariDiagnosticoList
    $UI.Diagnostico_Rolagem.ScrollToTop()
}

# ---------------------------------------------------------------- reading

function Invoke-AkariDiagnosticoReading {
    <#
    .SYNOPSIS
        Starts a reading in a worker: runs the checks, compares with the previous reading and saves it.
    .PARAMETER Profunda
        Also runs the slow checks (Windows files, disk wear).
    #>
    [CmdletBinding()]
    param(
        [switch]$Profunda
    )
    $state = Get-AkariDiagnosticoState
    if ($null -ne $state.Handle -or $null -eq $state.Manifest) { return }
    $checks = @($state.Manifest.Diagnostico)
    if ($checks.Count -eq 0) { return }
    $total = $checks.Count
    if (-not $Profunda) { $total = @($checks | Where-Object { [string]$_.custo -ne 'profundo' }).Count }
    $state.Desatualizada = $false
    try {
        $state.Handle = Invoke-AkariAsync -Name 'diagnostico' -Arguments @{
            Check = $checks; Tweaks = @($state.Manifest.Tweaks); SystemInfo = (Get-AkariShellState).SystemInfo; Profunda = [bool]$Profunda
        } -ScriptBlock {
            param($Job, $Arguments)
            $leitura = Invoke-AkariDiagnostico -Check @($Arguments.Check) -Contexto @{ SystemInfo = $Arguments.SystemInfo; Tweaks = @($Arguments.Tweaks) } -Profunda:([bool]$Arguments.Profunda) -Job $Job
            if (-not $leitura.Cancelada) {
                $leitura = Compare-AkariDiagnostico -Leitura $leitura -Anterior (Get-AkariDiagnostico)
                [void](Save-AkariDiagnostico -Leitura $leitura)
            }
            $leitura
        } -OnProgress { param($Data, $Handle) Receive-AkariDiagnosticoProgress -Data $Data -Handle $Handle } `
            -OnDone { param($Result, $Handle) Complete-AkariDiagnosticoReading -Result $Result -Handle $Handle }
    } catch {
        $state.Handle = $null
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
        Show-AkariToast -Text (Get-AkariText -Key 'diag.erro')
        return
    }
    Show-AkariDiagnosticoProgress -Feitas 0 -Total $total
    Sync-AkariDiagnosticoHeader
    if ($null -eq $state.Leitura) { Sync-AkariDiagnosticoList }
}

function Show-AkariDiagnosticoProgress {
    <#
    .SYNOPSIS
        "12 de 27 checagens" and the bar.
    .PARAMETER Feitas
        Finished checks.
    .PARAMETER Total
        Checks of this reading.
    #>
    [CmdletBinding()]
    param([int]$Feitas, [int]$Total)
    $UI.Diagnostico_ProgressoTexto.Text = Get-AkariText -Key 'diag.progresso' -Arguments @($Feitas, $Total)
    $UI.Diagnostico_ProgressoBarra.Maximum = [Math]::Max(1, $Total)
    $UI.Diagnostico_ProgressoBarra.Value = $Feitas
}

function Receive-AkariDiagnosticoProgress {
    <#
    .SYNOPSIS
        OnProgress of the reading job.
    .PARAMETER Data
        { Feitas; Total; Resultado }.
    .PARAMETER Handle
        Job handle (a replaced job is ignored).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Data,

        [AllowNull()]
        [object]$Handle
    )
    $state = Get-AkariDiagnosticoState
    # Without the elements, the language changed during the reading and the page was not opened again
    if ($null -eq $Data -or $null -eq $state.Handle -or -not $UI.ContainsKey('Diagnostico_Lista')) { return }
    if ($null -ne $Handle -and [string]$Handle.Id -ne [string]$state.Handle.Id) { return }
    Show-AkariDiagnosticoProgress -Feitas ([int]$Data.Feitas) -Total ([int]$Data.Total)
}

function Complete-AkariDiagnosticoReading {
    <#
    .SYNOPSIS
        OnDone of the reading job: shows the new reading and refreshes the Painel card. When an action
        changed the PC in the middle of it, reads again.
    .PARAMETER Result
        Async result { Status; Output; Error }.
    .PARAMETER Handle
        Job handle.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result,

        [AllowNull()]
        [object]$Handle
    )
    $state = Get-AkariDiagnosticoState
    if ($null -ne $Handle -and $null -ne $state.Handle -and [string]$Handle.Id -ne [string]$state.Handle.Id) { return }
    $state.Handle = $null
    $leitura = $null
    $status = [string](Get-AkariObjectValue -InputObject $Result -Name 'Status')
    if ($status -eq 'Completed') {
        $output = @(@(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @()) | Where-Object { $null -ne $_ -and $null -ne $_.psobject.Properties['Resultados'] })
        if ($output.Count -gt 0) { $leitura = $output[$output.Count - 1] }
    }
    if ($null -ne $leitura -and -not [bool]$leitura.Cancelada) {
        $state.Leitura = $leitura
        $state.Lida = $true
        $state.PrimeiraFechada = $false
        $state.Expandidos = @{}
        $r = Get-AkariDiagnosticoResumo -Resultado @($leitura.Resultados)
        Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.diagnostico' -Arguments @($r.Total, (Format-AkariNumber -Value ($leitura.DuracaoMs / 1000) -Decimals 1), $r.Atencao, $r.Conferir, $r.SemLeitura))
        Invoke-AkariPageRefresh -Name 'Painel'
    } elseif ($status -eq 'Canceled' -or $null -ne $leitura) {
        Show-AkariToast -Text (Get-AkariText -Key 'diag.cancelada')
    } else {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @([string](Get-AkariObjectValue -InputObject $Result -Name 'Error')))
        Show-AkariToast -Text (Get-AkariText -Key 'diag.erro')
    }
    if (-not $UI.ContainsKey('Diagnostico_Lista')) { return }
    if ($status -eq 'Completed' -and $state.Desatualizada -and (Get-AkariCurrentPage) -eq 'Diagnostico' -and -not (Test-AkariBusy)) { Invoke-AkariDiagnosticoReading }
    Sync-AkariDiagnosticoHeader
    Sync-AkariDiagnosticoList
}

function Request-AkariDiagnosticoReading {
    <#
    .SYNOPSIS
        "Analisar agora" and "Verificacao profunda": not while another action runs, because the values
        would change in the middle of the reading.
    .PARAMETER Profunda
        Deep reading.
    #>
    [CmdletBinding()]
    param([switch]$Profunda)
    if (Test-AkariFlowBusy) { return }
    Invoke-AkariDiagnosticoReading -Profunda:$Profunda
}

# ---------------------------------------------------------------- guides and actions

function Show-AkariDiagnosticoStep {
    <#
    .SYNOPSIS
        Replaces the reading by a page of step cards (guide or "Ver o que muda").
    .PARAMETER Titulo
        Title.
    .PARAMETER Intro
        Line under the title.
    .PARAMETER Passos
        { Numero; Titulo; Texto }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Titulo,

        [AllowEmptyString()]
        [string]$Intro,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Passos
    )
    $UI.Diagnostico_GuiaTitulo.Text = $Titulo
    $UI.Diagnostico_GuiaIntro.Text = $Intro
    $UI.Diagnostico_GuiaPassos.ItemsSource = @($Passos | ForEach-Object { ConvertTo-AkariBindableItem -Property @{ Numero = [string]$_.Numero; Titulo = [string]$_.Titulo; Texto = [string]$_.Texto } })
    $UI.Diagnostico_GuiaRolagem.ScrollToTop()
    (Get-AkariDiagnosticoState).Retorno = [System.Windows.Input.Keyboard]::FocusedElement
    $UI.Diagnostico_Conteudo.Visibility = [System.Windows.Visibility]::Collapsed
    $UI.Diagnostico_Guia.Visibility = [System.Windows.Visibility]::Visible
    [void]$UI.Diagnostico_GuiaVoltar.Focus()
}

function Hide-AkariDiagnosticoStep {
    <#
    .SYNOPSIS
        Voltar: shows the reading again.
    .PARAMETER Foco
        Gives the keyboard focus back to the button that opened the guide.
    #>
    [CmdletBinding()]
    param([switch]$Foco)
    $UI.Diagnostico_Guia.Visibility = [System.Windows.Visibility]::Collapsed
    $UI.Diagnostico_Conteudo.Visibility = [System.Windows.Visibility]::Visible
    $state = Get-AkariDiagnosticoState
    $antes = $state.Retorno
    $state.Retorno = $null
    if ($Foco -and $antes -is [System.Windows.UIElement]) { [void]$antes.Focus() }
}

function Set-AkariDiagnosticoGroupFocus {
    <#
    .SYNOPSIS
        Keyboard focus on the header of a group: the list is rebuilt when it opens or closes, and the
        button that was clicked no longer exists.
    .PARAMETER Grupo
        atencao, conferir, ok or semLeitura.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Grupo)
    $lista = (Get-AkariDiagnosticoState).Lista
    for ($i = 0; $i -lt $lista.Count; $i++) {
        if (-not $lista[$i]['EhGrupo'] -or [string]$lista[$i]['Grupo'] -ne $Grupo) { continue }
        if (-not $PSCmdlet.ShouldProcess($Grupo, 'Focus')) { return }
        $UI.Diagnostico_Lista.UpdateLayout()
        $c = $UI.Diagnostico_Lista.ItemContainerGenerator.ContainerFromIndex($i)
        if ($null -ne $c) { [void]$c.MoveFocus([System.Windows.Input.TraversalRequest]::new([System.Windows.Input.FocusNavigationDirection]::First)) }
        return
    }
}

function Open-AkariDiagnosticoGuide {
    <#
    .SYNOPSIS
        Opens a guide of config/guias.
    .PARAMETER Id
        Guide id.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Id
    )
    $guia = Read-AkariGuia -Id $Id
    if ($null -eq $guia) {
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.manifesto.erroArquivo' -Arguments @(('guias/{0}.md' -f $Id), 'file not found'))
        return
    }
    Show-AkariDiagnosticoStep -Titulo $guia.Titulo -Intro $guia.Intro -Passos @($guia.Passos)
}

function Show-AkariDiagnosticoChange {
    <#
    .SYNOPSIS
        "Ver o que muda": what each recommended tweak changes and how to undo it.
    #>
    [CmdletBinding()]
    param()
    $n = 0
    $passos = foreach ($t in @((Get-AkariDiagnosticoState).Recomendados)) {
        $n++
        $texto = '{0}{1}{2}: {3}{1}{4}: {5}' -f (Get-AkariText -Key ([string]$t.descricao)), "`n", (Get-AkariText -Key 'tweaks.detalhe.oQueMuda'), (Get-AkariText -Key ([string]$t.oQueMuda)),
        (Get-AkariText -Key 'tweaks.detalhe.comoDesfazer'), (Get-AkariText -Key ([string]$t.comoDesfazer))
        [pscustomobject]@{ Numero = $n; Titulo = Get-AkariText -Key ([string]$t.nome); Texto = $texto }
    }
    if ($n -eq 0) { return }
    Show-AkariDiagnosticoStep -Titulo (Get-AkariText -Key 'diag.muda.titulo') -Intro (Get-AkariText -Key 'diag.muda.texto') -Passos @($passos)
}

function Invoke-AkariDiagnosticoFix {
    <#
    .SYNOPSIS
        Opens the normal apply flow with the tweaks of a finding (or the recommended ones).
        High-risk items come unchecked.
    .PARAMETER Tweak
        Tweaks of the manifest.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Tweak
    )
    $itens = @($Tweak | Where-Object { $null -ne $_ })
    if ($itens.Count -eq 0) { return }
    $altos = [string[]]@($itens | Where-Object { [string]$_.risco -eq 'alto' } | ForEach-Object { [string]$_.id })
    # A tweak with options is applied again with the option it had
    $opcoes = @{}
    foreach ($t in $itens) {
        $lista = @(@(Get-AkariObjectValue -InputObject $t -Name 'opcoes' -Default @()) | Where-Object { $null -ne $_ })
        if ($lista.Count -eq 0) { continue }
        $ultima = Get-AkariDiagnosticoLastOption -Id ([string]$t.id)
        if (@($lista | ForEach-Object { [string]$_.id }) -notcontains $ultima) { $ultima = [string]$lista[0].id }
        $opcoes[[string]$t.id] = $ultima
    }
    Invoke-AkariApplyFlow -Items $itens -Action Apply -Source diagnostico -Opcoes $opcoes -Unchecked $altos
}

function Get-AkariDiagnosticoLastOption {
    <#
    .SYNOPSIS
        Option used the last time a tweak was applied ('' when the history does not say).
    .PARAMETER Id
        Tweak id.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Id)
    $ultima = ''
    try {
        foreach ($e in @(Get-AkariHistory)) {
            if ([string](Get-AkariObjectValue -InputObject $e -Name 'acao') -ne 'aplicar') { continue }
            foreach ($i in @(Get-AkariObjectValue -InputObject $e -Name 'itens' -Default @())) {
                if ($null -eq $i -or [string]$i.id -ne $Id -or [string]$i.status -ne 'ok') { continue }
                $o = [string](Get-AkariObjectValue -InputObject $i -Name 'opcao' -Default '')
                if ($o) { $ultima = $o }
            }
        }
    } catch { Write-Verbose $_.Exception.Message }
    return $ultima
}

function Open-AkariDiagnosticoLink {
    <#
    .SYNOPSIS
        Opens a shortcut or a page of a finding.
    .PARAMETER Link
        Item of Get-AkariDiagnosticoOpenLink.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Link
    )
    if ($Link.Tipo -eq 'atalho') { Open-AkariAtalho -Row (ConvertTo-AkariAtalhoRow -Atalho $Link.Atalho); return }
    if ($Link.Alvo -eq 'Scripts') { Invoke-AkariNavigation -Name 'Scripts' -Parameter @{ Secao = 'manutencao' }; return }
    Invoke-AkariNavigation -Name ([string]$Link.Alvo)
}

function Copy-AkariDiagnosticoReport {
    <#
    .SYNOPSIS
        Copiar relatorio: the anonymous Markdown of the reading to the clipboard.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariDiagnosticoState
    if ($null -eq $state.Leitura -or $null -eq $state.Manifest) { return }
    $texto = Format-AkariDiagnosticoReport -Leitura $state.Leitura -Check @($state.Manifest.Diagnostico) -SystemInfo (Get-AkariShellState).SystemInfo
    if (Copy-AkariLogPageClipboard -Text $texto) { Show-AkariToast -Text (Get-AkariText -Key 'diag.relatorio.copiado') }
    else { Show-AkariToast -Text (Get-AkariText -Key 'log.copiar.erro') }
}

function Invoke-AkariDiagnosticoListAction {
    <#
    .SYNOPSIS
        Single click handler of the list (22.6): Uid grupo, expandir, corrigir, guia, abrir1 or abrir2.
    .PARAMETER Source
        OriginalSource of the routed Click.
    .OUTPUTS
        System.Boolean: $true when the click was handled.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [object]$Source
    )
    if ($null -eq $Source -or $Source -isnot [System.Windows.FrameworkElement]) { return $false }
    $item = $Source.DataContext
    if ($null -eq $item) { return $false }
    $state = Get-AkariDiagnosticoState
    switch ([string]$Source.Uid) {
        'grupo' {
            $g = [string]$item['Grupo']
            if ($state.Filtro -ne $g) { $state.Aberto[$g] = -not [bool]$state.Aberto[$g]; Sync-AkariDiagnosticoList; Set-AkariDiagnosticoGroupFocus -Grupo $g }
            return $true
        }
        'expandir' {
            $item['Expandido'] = -not [bool]$item['Expandido']
            $state.Expandidos[[string]$item['Id']] = [bool]$item['Expandido']
            return $true
        }
        'corrigir' { Invoke-AkariDiagnosticoFix -Tweak @($item['Tweaks']); return $true }
        'guia' { Open-AkariDiagnosticoGuide -Id ([string]$item['Guia']); return $true }
        'abrir1' { Open-AkariDiagnosticoLink -Link @($item['Links'])[0]; return $true }
        'abrir2' { Open-AkariDiagnosticoLink -Link @($item['Links'])[1]; return $true }
    }
    return $false
}

# ---------------------------------------------------------------- page contract

function Initialize-AkariDiagnosticoPage {
    <#
    .SYNOPSIS
        First navigation: loads Diagnostico.xaml, creates the list and wires the events.
    .OUTPUTS
        The page root (UserControl).
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $script:AkariDiagnostico = $null
    $state = Get-AkariDiagnosticoState
    $root = Import-AkariXaml -Path (Join-Path (Get-AkariPath -Name Src) 'ui\pages\Diagnostico.xaml')
    $state.Root = $root
    $state.Lista = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $UI.Diagnostico_Lista.ItemsSource = $state.Lista

    $UI.Diagnostico_Analisar.Add_Click({ Request-AkariDiagnosticoReading })
    $UI.Diagnostico_Profunda.Add_Click({ Request-AkariDiagnosticoReading -Profunda })
    $UI.Diagnostico_Cancelar.Add_Click({
            $h = (Get-AkariDiagnosticoState).Handle
            if ($null -ne $h) { Stop-AkariAsync -Handle $h }
        })
    $UI.Diagnostico_Relatorio.Add_Click({ Copy-AkariDiagnosticoReport })
    $UI.Diagnostico_PrimeiraFechar.Add_Click({ (Get-AkariDiagnosticoState).PrimeiraFechada = $true; Sync-AkariDiagnosticoHeader })
    $UI.Diagnostico_VerMuda.Add_Click({ Show-AkariDiagnosticoChange })
    $UI.Diagnostico_Ativar.Add_Click({ Invoke-AkariDiagnosticoFix -Tweak @((Get-AkariDiagnosticoState).Recomendados) })
    $UI.Diagnostico_GuiaVoltar.Add_Click({ Hide-AkariDiagnosticoStep -Foco })
    $UI.Diagnostico_ChipTodos.Add_Checked({ Select-AkariDiagnosticoFilter -Filtro 'todos' })
    $UI.Diagnostico_ChipAtencao.Add_Checked({ Select-AkariDiagnosticoFilter -Filtro 'atencao' })
    $UI.Diagnostico_ChipConferir.Add_Checked({ Select-AkariDiagnosticoFilter -Filtro 'conferir' })
    $UI.Diagnostico_ChipOk.Add_Checked({ Select-AkariDiagnosticoFilter -Filtro 'ok' })
    $UI.Diagnostico_Lista.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] {
            param($s, $e)
            $null = $s
            try { if (Invoke-AkariDiagnosticoListAction -Source $e.OriginalSource) { $e.Handled = $true } }
            catch { Show-AkariUnexpectedError -Exception $_.Exception }
        }, $true)
    return $root
}

function Enter-AkariDiagnosticoPage {
    <#
    .SYNOPSIS
        Page shown: the last saved reading; without one, or after an action that changed the PC (also
        before this page was opened or in a previous session), reads again.
    .PARAMETER Parameter
        Not used.
    #>
    [CmdletBinding()]
    param(
        [hashtable]$Parameter
    )
    $null = $Parameter
    $state = Get-AkariDiagnosticoState
    if ($null -eq $state.Root) { return }
    $state.Manifest = Get-AkariDiagnosticoManifest
    if (-not $state.Lida) {
        $state.Lida = $true
        $state.Leitura = Get-AkariDiagnostico
        # The card is only for the reading just made
        $state.PrimeiraFechada = $true
    }
    if ($null -ne $state.Leitura -and $null -eq $state.Handle -and -not $state.Desatualizada) { $state.Desatualizada = Test-AkariDiagnosticoStale -Leitura $state.Leitura }
    if ($null -ne $state.Manifest -and ($null -eq $state.Leitura -or $state.Desatualizada) -and -not (Test-AkariBusy)) { Invoke-AkariDiagnosticoReading }
    Sync-AkariDiagnosticoHeader
    Sync-AkariDiagnosticoList
}

function Exit-AkariDiagnosticoPage {
    <#
    .SYNOPSIS
        Page hidden: a running reading goes on and its result is kept.
    #>
    [CmdletBinding()]
    param()
    if ($null -ne (Get-AkariDiagnosticoState).Root) { Hide-AkariDiagnosticoStep }
}

function Sync-AkariDiagnosticoPage {
    <#
    .SYNOPSIS
        After startup: shows the page with the manifest. After an action: the reading is out of date, so
        it is made again now (page on screen) or at the next visit.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariDiagnosticoState
    if ($null -eq $state.Root) { return }
    if ($null -ne $state.Manifest) { $state.Desatualizada = $true }
    if ((Get-AkariCurrentPage) -eq 'Diagnostico') { Enter-AkariDiagnosticoPage }
}
