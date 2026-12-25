#Requires -Version 5.1
# Pester 5 - src/ui/pages/Diagnostico.xaml + Diagnostico.ps1. No check runs here: the readings are fixed,
# the jobs are the stubs of _ShellStubs.ps1 and the apply flow, the shortcuts and the clipboard are mocked.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    # Pure functions of the core first; the stubs replace the ones that touch the PC
    foreach ($f in 'Settings', 'I18n', 'Manifest', 'Diagnostico') { . (Join-Path $script:RepoRoot ('src\core\{0}.ps1' -f $f)) }
    . (Join-Path $script:RepoRoot 'tests\ui\_ShellStubs.ps1')
    $null = Initialize-AkariShellTestHost
    $UI = @{}
    $null = $UI.Count
    foreach ($f in 'Shell', 'dialogs\Dialogs', 'Flows', 'pages\Log', 'pages\Scripts', 'pages\Diagnostico') { . (Join-Path $script:RepoRoot ('src\ui\{0}.ps1' -f $f)) }
    function Get-AkariHistory { [CmdletBinding()] param([int]$Last) $null = $Last }

    $script:PageXaml = Join-Path $script:RepoRoot 'src\ui\pages\Diagnostico.xaml'
    $script:PagePs1 = Join-Path $script:RepoRoot 'src\ui\pages\Diagnostico.ps1'

    function Get-TestTweak {
        param([string]$Id, [string]$Risco = 'baixo', [bool]$Reversivel = $true, [object[]]$Opcoes)
        $t = [pscustomobject]@{ id = $Id; nome = "tweak.$Id.nome"; descricao = "tweak.$Id.desc"; oQueMuda = "tweak.$Id.muda"; comoDesfazer = "tweak.$Id.desfaz"; risco = $Risco; reversivel = $Reversivel; reiniciar = $false; Visivel = $true }
        if ($Opcoes) { $t | Add-Member -NotePropertyName opcoes -NotePropertyValue $Opcoes }
        $t
    }
    function Get-TestCheck {
        param([string]$Id, [string]$Categoria = 'hardware', [string[]]$Tweaks = @(), [object[]]$Abrir, [string]$Guia, [string]$Custo = 'rapido')
        $g = $null
        if ($Guia) { $g = $Guia }
        [pscustomobject]@{ id = $Id; categoria = $Categoria; titulo = "diag.$Id.titulo"; porQueImporta = "diag.$Id.porque"; comoResolver = "diag.$Id.resolver"; tweaks = $Tweaks; abrir = $Abrir; guia = $g; custo = $Custo; requerAdmin = $false }
    }
    function Get-TestResult {
        param([string]$Id, [string]$Status = 'ok', [string]$Mudanca = '', [hashtable]$Mais = @{})
        $r = ConvertTo-AkariCheckResult -Id $Id -Status $Status -Evidencia "diag.$Id.evidencia" @Mais
        $r | Add-Member -NotePropertyName Mudanca -NotePropertyValue $Mudanca -PassThru
    }
    function Get-TestReading {
        param([object[]]$Resultado = $script:Results, [switch]$Primeira)
        [pscustomobject]@{ Data = (Get-Date).AddMinutes(-5); Profunda = $false; DuracaoMs = 1234; Cancelada = $false; Primeira = [bool]$Primeira; Ultimos = @{}; Resultados = $Resultado }
    }
    function Get-TestRow {
        param([string]$Id)
        @((Get-AkariDiagnosticoState).Lista | Where-Object { $_['EhLinha'] -and $_['Id'] -eq $Id })[0]
    }
    function Get-TestListText {
        # 'atencao(1)+ a b | ok(2)-': groups with count and open/closed, then the rows
        $s = foreach ($i in (Get-AkariDiagnosticoState).Lista) {
            if ($i['EhGrupo']) { $m = '-'; if ($i['Expandido']) { $m = '+' }; '{0}({1}){2}' -f $i['Grupo'], $i['Contagem'], $m } else { $i['Id'] }
        }
        @($s) -join ' '
    }
    function Invoke-TestClick {
        # The same call of the list handler, with a button of the template
        param([string]$Uid, [object]$Item)
        $b = [System.Windows.Controls.Button]::new()
        $b.Uid = $Uid
        $b.DataContext = $Item
        Invoke-AkariDiagnosticoListAction -Source $b
    }
    function Initialize-TestPage {
        param([object]$Leitura, [switch]$SemManifesto)
        Reset-AkariShellTestState
        $script:TestReading = $Leitura
        $script:TestManifest = $null
        if (-not $SemManifesto) { $script:TestManifest = [pscustomobject]@{ Tweaks = $script:Tweaks; Atalhos = $script:Shortcuts; Diagnostico = $script:Checks } }
        $null = Initialize-AkariDiagnosticoPage
        Enter-AkariDiagnosticoPage
    }

    $script:Tweaks = @((Get-TestTweak 'baixo1'), (Get-TestTweak 'alto1' -Risco 'alto'), (Get-TestTweak 'medio1' -Risco 'medio'), (Get-TestTweak 'opt1' -Opcoes @([pscustomobject]@{ id = 'x' }, [pscustomobject]@{ id = 'y' })))
    $script:Shortcuts = @(
        [pscustomobject]@{ id = 'tela'; nome = 'atalho.tela'; tipo = 'ms-settings'; Visivel = $true }
        [pscustomobject]@{ id = 'eventos'; nome = 'atalho.eventos'; tipo = 'comando'; Visivel = $true }
        [pscustomobject]@{ id = 'oculto'; nome = 'atalho.oculto'; tipo = 'ms-settings'; Visivel = $false }
    )
    $script:Checks = @(
        (Get-TestCheck 'tela-hz' -Abrir @([pscustomobject]@{ tipo = 'atalho'; alvo = 'tela' }, [pscustomobject]@{ tipo = 'atalho'; alvo = 'oculto' }) -Guia 'monitor-hz')
        (Get-TestCheck 'com-tweak' -Categoria 'jogo' -Tweaks @('baixo1', 'alto1'))
        (Get-TestCheck 'sumiu' -Categoria 'jogo' -Abrir @([pscustomobject]@{ tipo = 'pagina'; alvo = 'Tweaks' }, [pscustomobject]@{ tipo = 'pagina'; alvo = 'Scripts' }))
        (Get-TestCheck 'boa' -Categoria 'estabilidade' -Abrir @([pscustomobject]@{ tipo = 'atalho'; alvo = 'eventos' }))
        (Get-TestCheck 'curada' -Categoria 'estabilidade')
        (Get-TestCheck 'sem-dado' -Categoria 'atualizacoes')
        (Get-TestCheck 'funda' -Custo 'profundo')
    )
    $script:Results = @(
        (Get-TestResult 'tela-hz' -Status atencao -Mudanca 'novo' -Mais @{ Agora = '60 Hz'; Esperado = '144 Hz' })
        (Get-TestResult 'com-tweak' -Status conferir -Mudanca 'igual' -Mais @{ Confianca = 'provavel'; Agora = 'a'; Esperado = 'b' })
        (Get-TestResult 'sumiu' -Status conferir -Mais @{ Tweaks = @('opt1', 'medio1') })
        (Get-TestResult 'boa' -Mais @{ Agora = 'x' })
        (Get-TestResult 'curada' -Mudanca 'resolvido')
        (Get-TestResult 'sem-dado' -Status indisponivel)
    )
}

Describe 'Diagnostico.xaml' {
    BeforeAll { $script:XamlText = [System.IO.File]::ReadAllText($script:PageXaml, [System.Text.Encoding]::UTF8) }

    It 'loads with the theme and the strings as a UserControl' {
        [System.Windows.Markup.XamlReader]::Parse($script:XamlText) | Should -BeOfType ([System.Windows.Controls.UserControl])
    }

    It 'every name uses the Diagnostico_ prefix and no template has names (22.6)' {
        $all = @(([xml]$script:XamlText).SelectNodes('//@*[local-name()="Name"]') | Where-Object { $_.Prefix -eq 'x' } | ForEach-Object { $_.Value })
        $all.Count | Should -BeGreaterThan 20
        @($all | Where-Object { $_ -notmatch '^Diagnostico_[A-Za-z0-9]+$' }) | Should -BeNullOrEmpty
    }

    It 'every action of the list template has its case in the click handler' {
        $uids = @([regex]::Matches($script:XamlText, '<Button[^>]*\sUid="([a-z0-9]+)"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $uids -join ',' | Should -Be 'abrir1,abrir2,corrigir,expandir,grupo,guia'
        $code = [System.IO.File]::ReadAllText($script:PagePs1)
        foreach ($u in $uids) { $code | Should -Match ("(?m)^\s+'{0}' \{{" -f $u) }
    }
}

Describe 'Diagnostico page' {
    BeforeAll {
        Mock Get-AkariDiagnostico { $script:TestReading }
        Mock Get-AkariManifest { if ($null -eq $script:TestManifest) { throw 'not imported' }; $script:TestManifest }
        Mock Format-AkariNumber { [string]$Value }
        Mock Show-AkariToast { }
        Mock Invoke-AkariApplyFlow { }
        Mock Invoke-AkariNavigation { }
        Mock Open-AkariAtalho { }
        Mock Invoke-AkariPageRefresh { }
        Mock Get-AkariCurrentPage { 'Diagnostico' }
        Mock Test-AkariDiagnosticoStale { $script:TestStale }
    }

    BeforeEach { $script:TestStale = $false }

    Context 'first visit' {
        It 'without a saved reading it reads right away: skeleton, progress and no buttons' {
            Initialize-TestPage
            $script:StubJobs.Count | Should -Be 1
            $script:StubJobs[0].Name | Should -Be 'diagnostico'
            $script:StubJobs[0].Exclusive | Should -BeFalse
            $script:StubJobs[0].Arguments.Profunda | Should -BeFalse
            $UI.Diagnostico_Skeleton.Visibility | Should -Be 'Visible'
            $UI.Diagnostico_Progresso.Visibility | Should -Be 'Visible'
            $UI.Diagnostico_ProgressoTexto.Text | Should -Be 'diag.progresso|0,6'
            $UI.Diagnostico_Analisar.IsEnabled | Should -BeFalse
            $UI.Diagnostico_Ativar.IsEnabled | Should -BeFalse
            $UI.Diagnostico_Relatorio.IsEnabled | Should -BeFalse
            $UI.Diagnostico_RodapeTitulo.Text | Should -Be 'diag.rodape.espera'
        }

        It 'does not start while another action runs, nor before the manifest is ready' {
            Initialize-TestPage -SemManifesto
            $script:StubJobs.Count | Should -Be 0
            $UI.Diagnostico_Analisar.IsEnabled | Should -BeFalse
            $UI.Diagnostico_Vazio.Visibility | Should -Be 'Visible'
            Reset-AkariShellTestState
            $script:TestManifest = [pscustomobject]@{ Tweaks = $script:Tweaks; Atalhos = @(); Diagnostico = $script:Checks }
            $script:StubBusy = $true
            $null = Initialize-AkariDiagnosticoPage
            Enter-AkariDiagnosticoPage
            $script:StubJobs.Count | Should -Be 0
            $UI.Diagnostico_VazioTitulo.Text | Should -Be 'diag.vazio.titulo'
        }

        It 'the startup refresh starts the reading of a page opened before the manifest' {
            Initialize-TestPage -SemManifesto
            $script:TestManifest = [pscustomobject]@{ Tweaks = $script:Tweaks; Atalhos = @(); Diagnostico = $script:Checks }
            Sync-AkariDiagnosticoPage
            $script:StubJobs.Count | Should -Be 1
        }

        It 'the worker reads, compares with the last one and saves; a canceled reading is not saved' {
            Initialize-TestPage
            $body = $script:StubJobs[0].ScriptBlock
            Mock Invoke-AkariDiagnostico { [pscustomobject]@{ Cancelada = $script:TestCancel; Resultados = @() } }
            Mock Compare-AkariDiagnostico { $Leitura }
            Mock Save-AkariDiagnostico { 'file' }
            $script:TestCancel = $false
            @(& $body 'job' $script:StubJobs[0].Arguments).Count | Should -Be 1
            Should -Invoke Invoke-AkariDiagnostico -Times 1 -Exactly -ParameterFilter { $Job -eq 'job' -and -not $Profunda -and @($Check).Count -eq 7 -and @($Contexto.Tweaks).Count -eq 4 }
            Should -Invoke Save-AkariDiagnostico -Times 1 -Exactly
            $script:TestCancel = $true
            $null = & $body 'job' $script:StubJobs[0].Arguments
            Should -Invoke Save-AkariDiagnostico -Times 1 -Exactly
        }

        It 'shows the progress of its own job and then the first-reading card' {
            Initialize-TestPage
            $h = $script:StubJobs[0].Handle
            & $script:StubJobs[0].OnProgress ([pscustomobject]@{ Feitas = 4; Total = 6; Resultado = $null }) $h
            $UI.Diagnostico_ProgressoTexto.Text | Should -Be 'diag.progresso|4,6'
            $UI.Diagnostico_ProgressoBarra.Value | Should -Be 4
            & $script:StubJobs[0].OnProgress ([pscustomobject]@{ Feitas = 5; Total = 6; Resultado = $null }) ([pscustomobject]@{ Id = 'outro' })
            $UI.Diagnostico_ProgressoBarra.Value | Should -Be 4
            & $script:StubJobs[0].OnDone ([pscustomobject]@{ Status = 'Completed'; Output = @(Get-TestReading -Primeira); Error = $null }) $h
            $UI.Diagnostico_Primeira.Visibility | Should -Be 'Visible'
            $UI.Diagnostico_PrimeiraTexto.Text | Should -Be 'diag.conta.atencao.um|1comum.separadordiag.conta.conferir.n|2comum.separadordiag.conta.ok.n|2comum.separadordiag.conta.semLeitura.um|1'
            $UI.Diagnostico_Skeleton.Visibility | Should -Be 'Collapsed'
            $UI.Diagnostico_Progresso.Visibility | Should -Be 'Collapsed'
            $UI.Diagnostico_Analisar.IsEnabled | Should -BeTrue
            Should -Invoke Invoke-AkariPageRefresh -Times 1 -Exactly -ParameterFilter { $Name -contains 'Painel' }
            @($script:StubLogCalls | Where-Object { $_.Message -like 'log.msg.diagnostico|*' }).Count | Should -Be 1
            $UI.Diagnostico_PrimeiraFechar.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $UI.Diagnostico_Primeira.Visibility | Should -Be 'Collapsed'
        }

        It 'a failure or a cancel leaves a message and the empty state' {
            Initialize-TestPage
            Complete-AkariDiagnosticoReading -Result ([pscustomobject]@{ Status = 'Failed'; Output = @(); Error = 'boom' }) -Handle $script:StubJobs[0].Handle
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'diag.erro' }
            @($script:StubLogCalls | Where-Object { $_.Level -eq 'ERRO' -and $_.Message -match 'boom' }).Count | Should -Be 1
            $UI.Diagnostico_Vazio.Visibility | Should -Be 'Visible'
            Request-AkariDiagnosticoReading
            $UI.Diagnostico_Cancelar.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $script:StubJobs[1].Handle.State | Should -Be 'Canceled'
            Complete-AkariDiagnosticoReading -Result ([pscustomobject]@{ Status = 'Canceled'; Output = @(); Error = $null }) -Handle $script:StubJobs[1].Handle
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'diag.cancelada' }
        }
    }

    Context 'with a saved reading' {
        BeforeEach { Initialize-TestPage -Leitura (Get-TestReading -Primeira) }

        It 'shows it without reading again, by severity, with Tudo certo closed' {
            $script:StubJobs.Count | Should -Be 0
            Get-TestListText | Should -Be 'atencao(1)+ tela-hz conferir(2)+ com-tweak sumiu ok(2)- semLeitura(1)-'
            $UI.Diagnostico_Subtitulo.Text | Should -Match '^diag\.subtitulo\.leitura\|tempo\.minutos\.n\|5,diag\.checagens\.n\|6$'
            '{0},{1},{2},{3}' -f $UI.Diagnostico_ChipTodos.Tag, $UI.Diagnostico_ChipAtencao.Tag, $UI.Diagnostico_ChipConferir.Tag, $UI.Diagnostico_ChipOk.Tag | Should -Be '6,1,2,2'
            $UI.Diagnostico_Primeira.Visibility | Should -Be 'Collapsed' -Because 'the card is only for the reading just made'
        }

        It 'a group opens and closes; the solved ones come first' {
            $ok = @((Get-AkariDiagnosticoState).Lista | Where-Object { $_['EhGrupo'] -and $_['Grupo'] -eq 'ok' })[0]
            $ok['Nota'] | Should -Be 'diag.grupo.resolvidos.um|1'
            $ok['Rotulo'] | Should -Be 'diag.grupo.fechado|diag.grupo.ok,diag.checagens.n|2' -Because 'the screen reader says the count and if it is open'
            Invoke-TestClick -Uid 'grupo' -Item $ok | Should -BeTrue
            Get-TestListText | Should -Be 'atencao(1)+ tela-hz conferir(2)+ com-tweak sumiu ok(2)+ curada boa semLeitura(1)-'
            Invoke-TestClick -Uid 'grupo' -Item @((Get-AkariDiagnosticoState).Lista | Where-Object { $_['EhGrupo'] })[0] | Should -BeTrue
            Get-TestListText | Should -Be 'atencao(1)- conferir(2)+ com-tweak sumiu ok(2)+ curada boa semLeitura(1)-'
        }

        It 'the chips filter, and an empty group says so' {
            $UI.Diagnostico_ChipOk.IsChecked = $true
            Get-TestListText | Should -Be 'ok(2)+ curada boa'
            $UI.Diagnostico_ChipConferir.IsChecked = $true
            Get-TestListText | Should -Be 'conferir(2)+ com-tweak sumiu'
            (Get-AkariDiagnosticoState).Leitura = Get-TestReading -Resultado @(Get-TestResult 'boa')
            Sync-AkariDiagnosticoList
            $UI.Diagnostico_Vazio.Visibility | Should -Be 'Visible'
            $UI.Diagnostico_VazioTitulo.Text | Should -Be 'diag.vazioGrupo.titulo'
        }

        It 'the row says what was found, why it matters and what to do' {
            $r = Get-TestRow 'tela-hz'
            $r['Nome'] | Should -Be 'diag.tela-hz.titulo'
            $r['Evidencia'] | Should -Be 'diag.tela-hz.evidencia'
            $r['Valores'] | Should -Be ('60 Hz {0} 144 Hz' -f [char]0x2192)
            $r['ValoresTitulo'] | Should -Be 'diag.detalhe.valores'
            $r['MudancaRotulo'] | Should -Be 'diag.mudanca.novo'
            $r['Provavel'] | Should -BeFalse
            $r['TemGuia'] | Should -BeTrue
            $r['Abrir1Rotulo'] | Should -Be 'diag.abrir.config'
            $r['TemAbrir2'] | Should -BeFalse -Because 'the second shortcut does not exist on this PC'
            $r['TemCorrigir'] | Should -BeFalse
            $c = Get-TestRow 'com-tweak'
            $c['Provavel'] | Should -BeTrue
            $c['TemMudanca'] | Should -BeFalse
            $c['CorrigirRotulo'] | Should -Be 'diag.corrigir.n|2'
            $s = Get-TestRow 'sumiu'
            $s['CorrigirRotulo'] | Should -Be 'diag.reaplicar.n|2'
            $s['Abrir1Rotulo'] | Should -Be 'diag.abrir.pagina|nav.tweaks'
            $s['Abrir2Rotulo'] | Should -Be 'diag.abrir.manutencao'
        }

        It 'a check without a problem has no buttons to fix or open' {
            $UI.Diagnostico_ChipOk.IsChecked = $true
            $b = Get-TestRow 'boa'
            $b['Problema'] | Should -BeFalse
            $b['TemAbrir1'] | Should -BeFalse
            $b['ValoresTitulo'] | Should -Be 'diag.detalhe.agora'
            $b['Valores'] | Should -Be 'x'
        }

        It 'lists the names behind a count, up to 12' {
            $r = Get-TestResult 'boa' -Status atencao -Mais @{ Dados = @{ nomes = [string[]]@(1..14 | ForEach-Object { "N$_" }) } }
            $row = ConvertTo-AkariDiagnosticoRow -Check $script:Checks[3] -Resultado $r -Manifest $script:TestManifest
            $lines = @($row['Nomes'] -split "`n")
            $lines.Count | Should -Be 13
            $lines[12] | Should -Be 'diag.detalhe.mais.n|2'
            $row['Abrir1Rotulo'] | Should -Be 'diag.abrir.alvo|atalho.eventos'
        }

        It 'the (i) button opens the detail and it stays open when the list is rebuilt' {
            Invoke-TestClick -Uid 'expandir' -Item (Get-TestRow 'tela-hz') | Should -BeTrue
            (Get-TestRow 'tela-hz')['Expandido'] | Should -BeTrue
            Sync-AkariDiagnosticoList
            (Get-TestRow 'tela-hz')['Expandido'] | Should -BeTrue
            Invoke-TestClick -Uid 'expandir' -Item (Get-TestRow 'tela-hz') | Should -BeTrue
            (Get-TestRow 'tela-hz')['Expandido'] | Should -BeFalse
        }

        It 'fixing goes through the normal apply flow, with high risk unchecked' {
            Invoke-TestClick -Uid 'corrigir' -Item (Get-TestRow 'com-tweak') | Should -BeTrue
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter {
                (@($Items | ForEach-Object { $_.id }) -join ',') -eq 'baixo1,alto1' -and $Action -eq 'Apply' -and $Source -eq 'diagnostico' -and (@($Unchecked) -join ',') -eq 'alto1' -and $Opcoes.Count -eq 0
            }
        }

        It 'applying again uses the option of the last time, or the first one' {
            Invoke-TestClick -Uid 'corrigir' -Item (Get-TestRow 'sumiu') | Should -BeTrue
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter { $Opcoes['opt1'] -eq 'x' }
            Mock Get-AkariHistory {
                foreach ($o in 'x', 'y') { [pscustomobject]@{ acao = 'aplicar'; itens = @([pscustomobject]@{ id = 'opt1'; status = 'ok'; opcao = $o }) } }
                [pscustomobject]@{ acao = 'aplicar'; itens = @([pscustomobject]@{ id = 'opt1'; status = 'erro'; opcao = 'x' }) }
                [pscustomobject]@{ acao = 'desfazer'; itens = @([pscustomobject]@{ id = 'opt1'; status = 'ok'; opcao = 'x' }) }
            }
            Invoke-TestClick -Uid 'corrigir' -Item (Get-TestRow 'sumiu') | Should -BeTrue
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter { $Opcoes['opt1'] -eq 'y' }
        }

        It 'the footer only offers low risk and reversible tweaks' {
            $UI.Diagnostico_RodapeTitulo.Text | Should -Be 'diag.rodape.n|2'
            $UI.Diagnostico_Ativar.Content | Should -Be 'diag.ativar.n|2'
            $UI.Diagnostico_Ativar.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter { (@($Items | ForEach-Object { $_.id }) -join ',') -eq 'baixo1,opt1' -and @($Unchecked).Count -eq 0 }
            (Get-AkariDiagnosticoState).Leitura = Get-TestReading -Resultado @(Get-TestResult 'boa')
            Sync-AkariDiagnosticoHeader
            $UI.Diagnostico_Ativar.IsEnabled | Should -BeFalse
            $UI.Diagnostico_VerMuda.IsEnabled | Should -BeFalse
            $UI.Diagnostico_RodapeTitulo.Text | Should -Be 'diag.rodape.nenhum'
        }

        It '"Ver o que muda" lists the recommended ones and applies nothing' {
            $UI.Diagnostico_VerMuda.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $UI.Diagnostico_Guia.Visibility | Should -Be 'Visible'
            $UI.Diagnostico_Conteudo.Visibility | Should -Be 'Collapsed'
            @($UI.Diagnostico_GuiaPassos.ItemsSource | ForEach-Object { $_['Titulo'] }) -join ',' | Should -Be 'tweak.baixo1.nome,tweak.opt1.nome'
            $UI.Diagnostico_GuiaPassos.ItemsSource[0]['Texto'] | Should -Match 'tweak\.baixo1\.muda'
            $UI.Diagnostico_GuiaPassos.ItemsSource[0]['Texto'] | Should -Match 'tweak\.baixo1\.desfaz'
            Should -Invoke Invoke-AkariApplyFlow -Times 0
            $UI.Diagnostico_GuiaVoltar.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $UI.Diagnostico_Conteudo.Visibility | Should -Be 'Visible'
        }

        It 'opens the guide in cards; a missing one is only a warning' {
            Mock Read-AkariGuia { if ($Id -eq 'monitor-hz') { [pscustomobject]@{ Id = $Id; Titulo = 'T'; Intro = 'I'; Passos = @([pscustomobject]@{ Numero = 1; Titulo = 'P'; Texto = 'X' }) } } }
            Invoke-TestClick -Uid 'guia' -Item (Get-TestRow 'tela-hz') | Should -BeTrue
            $UI.Diagnostico_GuiaTitulo.Text | Should -Be 'T'
            @($UI.Diagnostico_GuiaPassos.ItemsSource).Count | Should -Be 1
            Exit-AkariDiagnosticoPage
            $UI.Diagnostico_Guia.Visibility | Should -Be 'Collapsed'
            Open-AkariDiagnosticoGuide -Id 'outro'
            $UI.Diagnostico_Guia.Visibility | Should -Be 'Collapsed'
            @($script:StubLogCalls | Where-Object { $_.Level -eq 'AVISO' }).Count | Should -Be 1
        }

        It 'opens shortcuts and pages' {
            Invoke-TestClick -Uid 'abrir1' -Item (Get-TestRow 'tela-hz') | Should -BeTrue
            Should -Invoke Open-AkariAtalho -Times 1 -Exactly
            Invoke-TestClick -Uid 'abrir1' -Item (Get-TestRow 'sumiu') | Should -BeTrue
            Should -Invoke Invoke-AkariNavigation -Times 1 -Exactly -ParameterFilter { $Name -eq 'Tweaks' }
            Invoke-TestClick -Uid 'abrir2' -Item (Get-TestRow 'sumiu') | Should -BeTrue
            Should -Invoke Invoke-AkariNavigation -Times 1 -Exactly -ParameterFilter { $Name -eq 'Scripts' -and $Parameter.Secao -eq 'manutencao' }
            Invoke-TestClick -Uid 'nada' -Item (Get-TestRow 'sumiu') | Should -BeFalse
            Invoke-AkariDiagnosticoListAction -Source $null | Should -BeFalse
        }

        It 'copies the report and says when the clipboard is busy' {
            Mock Format-AkariDiagnosticoReport { 'relatorio' }
            Mock Copy-AkariLogPageClipboard { $script:TestClipboard }
            $script:TestClipboard = $true
            Copy-AkariDiagnosticoReport
            Should -Invoke Copy-AkariLogPageClipboard -Times 1 -Exactly -ParameterFilter { $Text -eq 'relatorio' }
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'diag.relatorio.copiado' }
            $script:TestClipboard = $false
            Copy-AkariDiagnosticoReport
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'log.copiar.erro' }
        }

        It 'Analisar agora and the deep check start one reading at a time, never during another action' {
            Mock Test-AkariFlowBusy { $script:TestBusy }
            $script:TestBusy = $true
            Request-AkariDiagnosticoReading
            $script:StubJobs.Count | Should -Be 0
            $script:TestBusy = $false
            Request-AkariDiagnosticoReading -Profunda
            Request-AkariDiagnosticoReading
            $script:StubJobs.Count | Should -Be 1
            $script:StubJobs[0].Arguments.Profunda | Should -BeTrue
            $UI.Diagnostico_ProgressoTexto.Text | Should -Be 'diag.progresso|0,7'
            Get-TestListText | Should -Match '^atencao' -Because 'the last reading stays on screen'
        }

        It 'an action done before this page was opened makes the saved reading old' {
            $script:TestStale = $true
            Initialize-TestPage -Leitura (Get-TestReading)
            $script:StubJobs.Count | Should -Be 1
            Get-TestListText | Should -Match '^atencao' -Because 'the last reading stays on screen'
            $UI.Diagnostico_Ativar.IsEnabled | Should -BeFalse
            Initialize-TestPage
            $script:StubJobs.Count | Should -Be 1 -Because 'without a reading there is nothing to compare'
        }

        It 'an action in the middle of a reading makes it read again when the first one ends' {
            Request-AkariDiagnosticoReading -Profunda
            Sync-AkariDiagnosticoPage
            $script:StubJobs.Count | Should -Be 1 -Because 'one reading at a time'
            $done = [pscustomobject]@{ Status = 'Completed'; Output = @(Get-TestReading); Error = $null }
            Complete-AkariDiagnosticoReading -Result $done -Handle $script:StubJobs[0].Handle
            $script:StubJobs.Count | Should -Be 2
            $script:StubJobs[1].Arguments.Profunda | Should -BeFalse
            Complete-AkariDiagnosticoReading -Result $done -Handle $script:StubJobs[1].Handle
            $script:StubJobs.Count | Should -Be 2 -Because 'nothing changed this time'
        }

        It 'a reading that ends after the language changed does not touch the old page' {
            Request-AkariDiagnosticoReading
            $h = $script:StubJobs[0].Handle
            $UI.Clear()
            Receive-AkariDiagnosticoProgress -Data ([pscustomobject]@{ Feitas = 1; Total = 6; Resultado = $null }) -Handle $h
            Complete-AkariDiagnosticoReading -Result ([pscustomobject]@{ Status = 'Completed'; Output = @(Get-TestReading); Error = $null }) -Handle $h
            (Get-AkariDiagnosticoState).Handle | Should -BeNullOrEmpty
            @($script:StubLogCalls | Where-Object { $_.Level -eq 'ERRO' }).Count | Should -Be 0
        }

        It 'a finding solved in another way has its own text and no guide' {
            $r = Get-TestResult 'tela-hz' -Status conferir -Mais @{ Agora = 'a'; Esperado = 'b'; Resolver = 'diag.outro.resolver' }
            $row = ConvertTo-AkariDiagnosticoRow -Check $script:Checks[0] -Resultado $r -Manifest $script:TestManifest
            $row['Resolver'] | Should -Be 'diag.outro.resolver'
            $row['TemGuia'] | Should -BeFalse
            (Get-TestRow 'tela-hz')['TemGuia'] | Should -BeTrue
        }

        It '"Tudo certo" only when every check answered' {
            Get-AkariDiagnosticoCountText -Resumo ([pscustomobject]@{ Atencao = 0; Conferir = 0; Ok = 5; SemLeitura = 0; Total = 5 }) | Should -Be 'diag.conta.nada'
            Get-AkariDiagnosticoCountText -Resumo ([pscustomobject]@{ Atencao = 0; Conferir = 0; Ok = 0; SemLeitura = 27; Total = 27 }) | Should -Be 'diag.conta.semLeitura.n|27'
        }

        It 'the keyboard focus stays on the group that was opened' {
            $w = [System.Windows.Window]::new()
            $w.Content = (Get-AkariDiagnosticoState).Root
            $w.Left = -4000; $w.Width = 1100; $w.Height = 700; $w.WindowStartupLocation = 'Manual'; $w.ShowActivated = $false; $w.ShowInTaskbar = $false
            $w.Show()
            try {
                $null = Invoke-TestClick -Uid 'grupo' -Item @((Get-AkariDiagnosticoState).Lista | Where-Object { $_['EhGrupo'] -and $_['Grupo'] -eq 'ok' })[0]
                $f = [System.Windows.Input.FocusManager]::GetFocusedElement($w)
                $f.Uid | Should -Be 'grupo'
                $f.DataContext['Grupo'] | Should -Be 'ok'
            } finally { $w.Content = $null; $w.Close() }
        }

        It 'after an action it reads again now, or at the next visit when another page is open' {
            Sync-AkariDiagnosticoPage
            $script:StubJobs.Count | Should -Be 1
            Initialize-TestPage -Leitura (Get-TestReading)
            Mock Get-AkariCurrentPage { 'Tweaks' }
            Sync-AkariDiagnosticoPage
            $script:StubJobs.Count | Should -Be 0
            Enter-AkariDiagnosticoPage
            $script:StubJobs.Count | Should -Be 1
        }
    }
}
