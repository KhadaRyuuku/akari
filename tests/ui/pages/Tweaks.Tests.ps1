#Requires -Version 5.1
# Pester 5 - src/ui/pages/Tweaks.ps1 + Tweaks.xaml (ARCHITECTURE 9.1, 12.2, 15, 22.5, 22.6).
# Core functions are stubs (tests/ui/_ShellStubs.ps1) and the manifest is a small fake;
# jobs are recorded by the Invoke-AkariAsync stub and run by hand. Nothing touches the system.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    . (Join-Path $script:RepoRoot 'tests\ui\_ShellStubs.ps1')
    $script:App = Initialize-AkariShellTestHost
    $UI = @{}
    $null = $UI.Count
    . (Join-Path $script:RepoRoot 'src\ui\Shell.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\dialogs\Dialogs.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\Flows.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\pages\Tweaks.ps1')

    # Worker functions of the detection job (contract signatures, ARCHITECTURE 13.7 / 13.8)
    function Get-AkariTweakState {
        [CmdletBinding()]
        param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Tweak, [object]$Job)
        $null = $Job
        foreach ($t in $Tweak) { [pscustomobject]@{ Id = $t.id; Estado = 'nao-aplicado'; Fonte = 'registro'; OpcaoAtiva = $null; Detalhes = @() } }
    }
    function Send-AkariAsyncProgress { [CmdletBinding()] param([AllowNull()][object]$Job, [AllowNull()][object]$Data) $null = $Job, $Data }
    function Test-AkariAsyncCancel { [CmdletBinding()] param([AllowNull()][object]$Job) $null = $Job; return $false }

    $script:XamlPath = Join-Path $script:RepoRoot 'src\ui\pages\Tweaks.xaml'

    function Get-TestTweak {
        param(
            [string]$Id, [string]$Categoria = 'desempenho', [string]$Risco = 'baixo', [bool]$Reiniciar = $false, [bool]$Reversivel = $true,
            [string[]]$Presets = @(), [bool]$Visivel = $true, [switch]$Avancado, [switch]$Experimental, [object[]]$Opcoes, [string]$Tipo = 'registry'
        )
        $t = [ordered]@{
            id = $Id; nome = "tweak.$Id.nome"; descricao = "tweak.$Id.desc"; oQueMuda = "tweak.$Id.muda"; comoDesfazer = "tweak.$Id.desfaz"
            categoria = $Categoria; tipo = $Tipo; risco = $Risco; reiniciar = $Reiniciar; reversivel = $Reversivel
        }
        if ($Avancado) { $t.avancado = $true }
        if ($Experimental) { $t.experimental = $true }
        if ($Opcoes) { $t.opcoes = $Opcoes }
        $o = [pscustomobject]$t
        $prefix = 'reg'
        if ($Tipo -eq 'ps1') { $prefix = 'ps1' }
        $o | Add-Member -NotePropertyName Prefixo -NotePropertyValue $prefix
        $o | Add-Member -NotePropertyName Presets -NotePropertyValue $Presets
        $o | Add-Member -NotePropertyName Visivel -NotePropertyValue $Visivel
        $motivos = @()
        if (-not $Visivel) { $motivos = @('requisito.ramMinGB|16') }
        $o | Add-Member -NotePropertyName Motivos -NotePropertyValue $motivos
        return $o
    }

    function Get-TestManifest {
        param([datetime]$Carregado = [datetime]'2026-12-18T10:00:00')
        $dns = @([pscustomobject]@{ id = 'cloudflare'; nome = 'tweak.dns.opcao.cloudflare' }, [pscustomobject]@{ id = 'google'; nome = 'tweak.dns.opcao.google' })
        [pscustomobject]@{
            Tweaks     = @(
                (Get-TestTweak -Id 'plano' -Reiniciar $true -Presets @('gamer', 'extremo')),
                (Get-TestTweak -Id 'spectre' -Risco 'alto' -Reiniciar $true -Presets @('extremo')),
                (Get-TestTweak -Id 'parking' -Risco 'medio' -Reversivel $false -Avancado -Presets @('extremo')),
                (Get-TestTweak -Id 'oculto' -Visivel $false),
                (Get-TestTweak -Id 'dns' -Categoria 'rede' -Tipo 'ps1' -Opcoes $dns),
                (Get-TestTweak -Id 'nagle' -Categoria 'rede' -Experimental -Presets @('extremo'))
            )
            Categorias = @('desempenho', 'rede')
            Presets    = @()
            Carregado  = $Carregado
        }
    }

    function Get-TestRow { param([string]$Id) (Get-AkariTweaksState).ById[$Id] }
    function Find-TestVisual {
        param([System.Windows.DependencyObject]$Root, [type]$Type)
        for ($i = 0; $i -lt [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($Root); $i++) {
            $child = [System.Windows.Media.VisualTreeHelper]::GetChild($Root, $i)
            if ($child -is $Type) { $child }
            Find-TestVisual -Root $child -Type $Type
        }
    }
    function Get-TestPattern {
        param([System.Windows.UIElement]$Element, [System.Windows.Automation.Peers.PatternInterface]$Pattern)
        [System.Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($Element).GetPattern($Pattern)
    }
    function Get-TestDetectJob { @($script:StubJobs | Where-Object { $_.Name -eq 'tweaks-detect' }) | Select-Object -Last 1 }
}

Describe 'Tweaks.xaml' {
    BeforeAll {
        $script:Text = [System.IO.File]::ReadAllText($script:XamlPath, [System.Text.Encoding]::UTF8)
        $script:Xml = [xml]$script:Text
    }

    It 'parses with the theme and the strings' {
        $root = [System.Windows.Markup.XamlReader]::Parse($script:Text)
        $root | Should -BeOfType ([System.Windows.Controls.UserControl])
        $root.Name | Should -Be 'Tweaks_Root'
    }

    It 'has no x:Class and every global name uses the Tweaks_ prefix' {
        $script:Text | Should -Not -Match 'x:Class'
        $names = Get-AkariXamlGlobalName -Xml $script:Xml
        $names.Count | Should -BeGreaterThan 10
        @($names | Where-Object { $_ -cnotmatch '^Tweaks_[A-Za-z0-9]+$' }) | Should -BeNullOrEmpty
    }

    It 'every DynamicResource key exists in the theme or the strings' {
        $keys = @([regex]::Matches($script:Text, '\{DynamicResource\s+([^}\s]+)\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $keys.Count | Should -BeGreaterThan 10
        @($keys | Where-Object { $null -eq $script:App.TryFindResource($_) }) | Should -BeNullOrEmpty
    }

    It 'every new string exists in pt-BR and en' {
        foreach ($lang in 'pt-BR', 'en') {
            $json = [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot "i18n\$lang.json"), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            foreach ($k in 'tweaks.selecionarCategoria.dica', 'tweaks.preset.filtro', 'tweaks.preset.sair', 'tweaks.preset.sair.dica') {
                $json.PSObject.Properties[$k] | Should -Not -BeNullOrEmpty -Because "$k ($lang)"
            }
        }
    }

    It 'the option ComboBox shows keyboard focus and a disabled look' {
        $style = $script:Xml.UserControl.'UserControl.Resources'.Style | Where-Object { $_.Key -eq 'Tweaks.Option' }
        $triggers = $style.Setter | Where-Object { $_.Property -eq 'Template' } | ForEach-Object { $_.'Setter.Value'.ControlTemplate.'ControlTemplate.Triggers'.Trigger }
        $focus = $triggers | Where-Object { $_.Property -eq 'IsKeyboardFocusWithin' }
        ($focus.Setter | Where-Object { $_.Property -eq 'BorderBrush' }).Value | Should -Be '{StaticResource B.Accent}'
        ($triggers | Where-Object { $_.Property -eq 'IsEnabled' -and $_.Value -eq 'False' }) | Should -Not -BeNullOrEmpty
    }

    It 'template actions use Uid and have no x:Name (22.6)' {
        foreach ($uid in 'selecionar', 'expandir', 'categoria') { $script:Text | Should -Match ('Uid="{0}"' -f $uid) }
    }
}

Describe 'Tweaks page controller' {
    BeforeEach {
        Reset-AkariShellTestState
        $script:AkariTweaks = $null
        Mock Get-AkariManifest { Get-TestManifest }
        Mock Invoke-AkariApplyFlow {}
        $script:Root = Initialize-AkariTweaksPage
    }

    AfterEach {
        # The debounce DispatcherTimer must not tick into the next test file
        $s = Get-AkariTweaksState
        if ($null -ne $s.Timer) { $s.Timer.Stop() }
    }

    Context 'ConvertTo-AkariSearchText' {
        It 'removes accents, case and extra spaces' {
            $accented = '  Plano de  Energia M{0}XIMO, a{1}{2}o ' -f [char]0x00C1, [char]0x00E7, [char]0x00E3
            ConvertTo-AkariSearchText -Text $accented | Should -Be 'plano de energia maximo, acao'
            ConvertTo-AkariSearchText -Text '' | Should -Be ''
        }
    }

    Context 'rows and chips' {
        It 'returns the page root and binds the collections' {
            $script:Root | Should -Be $UI.Tweaks_Root
            $UI.Tweaks_Lista.ItemsSource | Should -Be (Get-AkariTweaksState).Rows
        }

        It 'creates a row per visible tweak with nothing selected' {
            $rows = (Get-AkariTweaksState).Rows
            @($rows | ForEach-Object { $_['Id'] }) | Should -Be @('plano', 'spectre', 'parking', 'dns', 'nagle')
            @($rows | Where-Object { $_['Selecionado'] }).Count | Should -Be 0
        }

        It 'maps the TweakRow fields' {
            $r = Get-TestRow 'spectre'
            $r['Nome'] | Should -Be 'tweak.spectre.nome'
            $r['Descricao'] | Should -Be 'tweak.spectre.desc'
            $r['OQueMuda'] | Should -Be 'tweak.spectre.muda'
            $r['ComoDesfazer'] | Should -Be 'tweak.spectre.desfaz'
            $r['TipoTag'] | Should -Be 'reg'
            $r['Risco'] | Should -Be 'alto'
            $r['RiscoRotulo'] | Should -Be 'risco.alto'
            $r['RequerReinicio'] | Should -BeTrue
            $r['CategoriaNome'] | Should -Be 'categoria.tweak.desempenho'
            $r['Expandido'] | Should -BeFalse
            $r['Tweak'].id | Should -Be 'spectre'
            (Get-TestRow 'parking')['Avancado'] | Should -BeTrue
            (Get-TestRow 'nagle')['Experimental'] | Should -BeTrue
        }

        It 'maps the options of a tweak with opcoes (first option preselected)' {
            $r = Get-TestRow 'dns'
            $r['TemOpcoes'] | Should -BeTrue
            @($r['Opcoes']).Count | Should -Be 2
            $r['Opcoes'][1]['Nome'] | Should -Be 'tweak.dns.opcao.google'
            $r['OpcaoSelecionada'] | Should -Be 'cloudflare'
            (Get-TestRow 'plano')['TemOpcoes'] | Should -BeFalse
        }

        It 'builds one chip per category with visible items and selects the first' {
            $chips = (Get-AkariTweaksState).Chips
            @($chips | ForEach-Object { $_['Id'] }) | Should -Be @('desempenho', 'rede')
            $chips[0]['Contagem'] | Should -Be 3
            $chips[1]['Contagem'] | Should -Be 2
            $chips[0]['Selecionado'] | Should -BeTrue
            (Get-AkariTweaksState).Categoria | Should -Be 'desempenho'
        }

        It 'shows the hidden items of the category with their reasons' {
            $UI.Tweaks_Ocultos.Visibility | Should -Be ([System.Windows.Visibility]::Visible)
            (@($UI.Tweaks_Ocultos.Inlines | ForEach-Object { $_.Text }) -join '') | Should -Be 'comum.separadortweaks.ocultos.um|1'
            @($UI.Tweaks_Ocultos.Inlines)[1].TextDecorations | Should -Be ([System.Windows.TextDecorations]::Underline)
            [string]$UI.Tweaks_Ocultos.ToolTip | Should -Match 'tweaks\.ocultos\.item\|tweak\.oculto\.nome,requisito\.ramMinGB\|16'
            Select-AkariTweaksCategory -Id 'rede'
            $UI.Tweaks_Ocultos.Visibility | Should -Be ([System.Windows.Visibility]::Collapsed)
        }

        It 'shows the no-manifest state when the manifest is missing' {
            Reset-AkariShellTestState
            $script:AkariTweaks = $null
            Mock Get-AkariManifest { throw 'not imported' }
            $null = Initialize-AkariTweaksPage
            (Get-AkariTweaksState).Rows.Count | Should -Be 0
            $UI.Tweaks_SemManifesto.Visibility | Should -Be ([System.Windows.Visibility]::Visible)
            $UI.Tweaks_Aplicar.IsEnabled | Should -BeFalse
        }
    }

    Context 'filters and summary' {
        It 'summary = category, items shown and selected in the category' {
            $UI.Tweaks_Resumo.Text | Should -Be 'tweaks.resumo|categoria.tweak.desempenho,comum.itens.n|3,comum.selecionados.n|0'
        }

        It 'filters by category' {
            Select-AkariTweaksCategory -Id 'rede'
            @($UI.Tweaks_Lista.Items | ForEach-Object { $_['Id'] }) | Should -Be @('dns', 'nagle')
            (Get-AkariTweaksState).Chips[1]['Selecionado'] | Should -BeTrue
            (Get-AkariTweaksState).Chips[0]['Selecionado'] | Should -BeFalse
        }

        It 'filters by risk and syncs the segmented control' {
            Select-AkariTweaksRisk -Risco 'alto'
            @($UI.Tweaks_Lista.Items | ForEach-Object { $_['Id'] }) | Should -Be @('spectre')
            $UI.Tweaks_RiscoAlto.IsChecked | Should -BeTrue
            $UI.Tweaks_RiscoTodos.IsChecked | Should -BeFalse
        }

        It 'filters by the search text (debounced) and shows the empty state' {
            $UI.Tweaks_Busca.Text = 'PARKING'
            (Get-AkariTweaksState).Timer.IsEnabled | Should -BeTrue
            Invoke-AkariTweaksSearch
            @($UI.Tweaks_Lista.Items | ForEach-Object { $_['Id'] }) | Should -Be @('parking')
            $UI.Tweaks_Busca.Text = 'nada assim'
            Invoke-AkariTweaksSearch
            $UI.Tweaks_Lista.Items.Count | Should -Be 0
            $UI.Tweaks_Vazio.Visibility | Should -Be ([System.Windows.Visibility]::Visible)
        }

        It 'Limpar filtros resets search and risk' {
            Select-AkariTweaksRisk -Risco 'medio'
            $UI.Tweaks_Busca.Text = 'zzz'
            Invoke-AkariTweaksSearch
            Clear-AkariTweaksFilter
            (Get-AkariTweaksState).Busca | Should -Be ''
            (Get-AkariTweaksState).Risco | Should -Be 'todos'
            (Get-AkariTweaksState).Timer.IsEnabled | Should -BeFalse
            $UI.Tweaks_Lista.Items.Count | Should -Be 3
            $UI.Tweaks_Vazio.Visibility | Should -Be ([System.Windows.Visibility]::Collapsed)
        }

        It 'items and selected of the summary use the same base: the rows shown in the category' {
            (Get-TestRow 'plano')['Selecionado'] = $true
            (Get-TestRow 'parking')['Selecionado'] = $true
            Invoke-AkariTweaksFilter
            $UI.Tweaks_Resumo.Text | Should -Be 'tweaks.resumo|categoria.tweak.desempenho,comum.itens.n|3,comum.selecionados.n|2'
            Select-AkariTweaksRisk -Risco 'baixo'
            $UI.Tweaks_Resumo.Text | Should -Be 'tweaks.resumo|categoria.tweak.desempenho,comum.itens.um|1,comum.selecionados.um|1'
            Select-AkariTweaksRisk -Risco 'alto'
            $UI.Tweaks_Resumo.Text | Should -Be 'tweaks.resumo|categoria.tweak.desempenho,comum.itens.um|1,comum.selecionados.n|0'
        }

        It 'computes the summary once per refresh' {
            Mock Get-AkariTweakSummary { [pscustomobject]@{ Shown = 0; ShownSelected = 0; InCategory = 0; CategorySelected = 0; Eligible = 0; Selected = 0; Reboot = 0; Reversible = 0; CategoryCheck = $false } }
            Invoke-AkariTweaksFilter
            Should -Invoke Get-AkariTweakSummary -Times 1 -Exactly
        }

        It 'chip click selects the category of its DataContext' {
            $source = [System.Windows.Controls.RadioButton]::new()
            $source.Uid = 'categoria'
            $source.DataContext = (Get-AkariTweaksState).Chips[1]
            Invoke-AkariTweaksChipClick -Source $source
            (Get-AkariTweaksState).Categoria | Should -Be 'rede'
        }
    }

    Context 'UI Automation (Narrator changes IsChecked without a Click)' {
        BeforeEach {
            $script:Later = New-Object System.Collections.Generic.List[scriptblock]
            Mock Invoke-AkariUiLater { $script:Later.Add($ScriptBlock) }
            $size = [System.Windows.Size]::new(880, 660)
            $script:Root.Measure($size)
            $script:Root.Arrange([System.Windows.Rect]::new($size))
            $script:Root.UpdateLayout()
            foreach ($b in $script:Later.ToArray()) { & $b }
            $script:Later.Clear()
            $script:Toggles = @(Find-TestVisual -Root $UI.Tweaks_Lista -Type ([System.Windows.Controls.CheckBox]) | Where-Object { $_.Uid -eq 'selecionar' })
        }

        AfterEach {
            # Pending layout would raise the row events inside the next test file
            $script:Root.UpdateLayout()
        }

        It 'toggling rows refreshes the footer with a single queued check' {
            $script:Toggles.Count | Should -Be 3
            (Get-TestPattern -Element $script:Toggles[0] -Pattern Toggle).Toggle()
            (Get-TestPattern -Element $script:Toggles[2] -Pattern Toggle).Toggle()
            $script:Later.Count | Should -Be 1
            & $script:Later[0]
            $UI.Tweaks_RodapeSelecionados.Text | Should -Be '2'
            $UI.Tweaks_Aplicar.IsEnabled | Should -BeTrue
        }

        It 'notices one row off and another on, even with the same count' {
            (Get-TestPattern -Element $script:Toggles[0] -Pattern Toggle).Toggle()
            & $script:Later[0]
            $script:Later.Clear()
            $UI.Tweaks_RodapeReinicio.Text | Should -Be '1'
            (Get-TestPattern -Element $script:Toggles[0] -Pattern Toggle).Toggle()
            (Get-TestPattern -Element $script:Toggles[2] -Pattern Toggle).Toggle()
            & $script:Later[0]
            $UI.Tweaks_RodapeSelecionados.Text | Should -Be '1'
            $UI.Tweaks_RodapeReinicio.Text | Should -Be '0'
        }

        It 'loading a preset keeps it; toggling a row afterwards drops it' {
            Select-AkariTweaksPreset -PresetId 'gamer'
            foreach ($b in $script:Later.ToArray()) { & $b }
            $script:Later.Clear()
            (Get-AkariTweaksState).Preset | Should -Be 'gamer'
            $script:Root.UpdateLayout()
            $row = @(Find-TestVisual -Root $UI.Tweaks_Lista -Type ([System.Windows.Controls.CheckBox]) | Where-Object { $_.Uid -eq 'selecionar' })[0]
            (Get-TestPattern -Element $row -Pattern Toggle).Toggle()
            foreach ($b in $script:Later.ToArray()) { & $b }
            (Get-AkariTweaksState).Preset | Should -BeNullOrEmpty
        }

        It 'chips, risk segments, the whole-category check and the preset filter respond' {
            $chips = @(Find-TestVisual -Root $UI.Tweaks_Chips -Type ([System.Windows.Controls.RadioButton]))
            (Get-TestPattern -Element $chips[1] -Pattern SelectionItem).Select()
            (Get-AkariTweaksState).Categoria | Should -Be 'rede'
            (Get-TestPattern -Element $UI.Tweaks_RiscoAlto -Pattern SelectionItem).Select()
            (Get-AkariTweaksState).Risco | Should -Be 'alto'
            (Get-TestPattern -Element $UI.Tweaks_RiscoTodos -Pattern SelectionItem).Select()
            (Get-AkariTweaksState).Risco | Should -Be 'todos'
            (Get-TestPattern -Element $UI.Tweaks_SelecionarCategoria -Pattern Toggle).Toggle()
            (Get-TestRow 'dns')['Selecionado'] | Should -BeTrue
            (Get-TestPattern -Element $UI.Tweaks_SelecionarCategoria -Pattern Toggle).Toggle()
            (Get-TestRow 'dns')['Selecionado'] | Should -BeFalse
            Select-AkariTweaksPreset -PresetId 'gamer'
            $before = $UI.Tweaks_Lista.Items.Count
            (Get-TestPattern -Element $UI.Tweaks_PresetFiltro -Pattern Toggle).Toggle()
            (Get-AkariTweaksState).PresetFiltro | Should -BeFalse
            $UI.Tweaks_Lista.Items.Count | Should -BeGreaterThan $before
        }
    }

    Context 'selection and footer' {
        It 'footer counts every category, restarts and enables the buttons' {
            $UI.Tweaks_Aplicar.IsEnabled | Should -BeFalse
            $UI.Tweaks_Desfazer.IsEnabled | Should -BeFalse
            (Get-TestRow 'plano')['Selecionado'] = $true
            (Get-TestRow 'nagle')['Selecionado'] = $true
            $toggle = [System.Windows.Controls.CheckBox]::new()
            $toggle.Uid = 'selecionar'
            $toggle.DataContext = Get-TestRow 'plano'
            Invoke-AkariTweaksListClick -Source $toggle
            $UI.Tweaks_RodapeSelecionados.Text | Should -Be '2'
            $UI.Tweaks_RodapeSelecionadosRotulo.Text | Should -Be 'tweaks.rodape.selecionados.n|2'
            $UI.Tweaks_RodapeReinicio.Text | Should -Be '1'
            $UI.Tweaks_RodapeReinicioRotulo.Text | Should -Be 'tweaks.rodape.reinicio.um|1'
            $UI.Tweaks_Aplicar.IsEnabled | Should -BeTrue
            $UI.Tweaks_Desfazer.IsEnabled | Should -BeTrue
            $UI.Tweaks_Resumo.Text | Should -Match 'comum\.selecionados\.um\|1$'
        }

        It 'Desfazer is disabled when only non-reversible items are selected' {
            (Get-TestRow 'parking')['Selecionado'] = $true
            Sync-AkariTweaksSummary
            $UI.Tweaks_Aplicar.IsEnabled | Should -BeTrue
            $UI.Tweaks_Desfazer.IsEnabled | Should -BeFalse
        }

        It 'the (i) button expands and collapses the row' {
            $button = [System.Windows.Controls.Button]::new()
            $button.Uid = 'expandir'
            $button.DataContext = Get-TestRow 'spectre'
            Invoke-AkariTweaksListClick -Source $button
            (Get-TestRow 'spectre')['Expandido'] | Should -BeTrue
            Invoke-AkariTweaksListClick -Source $button
            (Get-TestRow 'spectre')['Expandido'] | Should -BeFalse
        }

        It 'whole category never selects high risk, advanced or experimental items' {
            Switch-AkariTweaksCategorySelection
            (Get-TestRow 'plano')['Selecionado'] | Should -BeTrue
            (Get-TestRow 'spectre')['Selecionado'] | Should -BeFalse
            (Get-TestRow 'parking')['Selecionado'] | Should -BeFalse
            $UI.Tweaks_SelecionarCategoria.IsChecked | Should -BeTrue
            Select-AkariTweaksCategory -Id 'rede'
            Switch-AkariTweaksCategorySelection
            (Get-TestRow 'dns')['Selecionado'] | Should -BeTrue
            (Get-TestRow 'nagle')['Selecionado'] | Should -BeFalse
        }

        It 'whole category clears the category when everything eligible is selected' {
            Switch-AkariTweaksCategorySelection
            (Get-TestRow 'spectre')['Selecionado'] = $true
            Sync-AkariTweaksSummary
            Switch-AkariTweaksCategorySelection
            @((Get-AkariTweaksState).Rows | Where-Object { $_['Selecionado'] }).Count | Should -Be 0
            $UI.Tweaks_SelecionarCategoria.IsChecked | Should -BeFalse
        }

        It 'the category check is indeterminate with a partial selection' {
            (Get-TestRow 'spectre')['Selecionado'] = $true
            Sync-AkariTweaksSummary
            $UI.Tweaks_SelecionarCategoria.IsChecked | Should -BeNullOrEmpty
        }
    }

    Context 'presets (-Parameter)' {
        It 'loads a preset for review: every preset item from presets.json is selected, advanced ones included; only high risk stays unchecked (22.5); nothing is applied' {
            Enter-AkariTweaksPage -Parameter @{ Preset = 'extremo' }
            (Get-TestRow 'plano')['Selecionado'] | Should -BeTrue
            (Get-TestRow 'parking')['Selecionado'] | Should -BeTrue
            (Get-TestRow 'nagle')['Selecionado'] | Should -BeTrue
            (Get-TestRow 'spectre')['Selecionado'] | Should -BeFalse
            (Get-TestRow 'dns')['Selecionado'] | Should -BeFalse
            (Get-AkariTweaksState).Preset | Should -Be 'extremo'
            $UI.Tweaks_PresetFiltro.Visibility | Should -Be ([System.Windows.Visibility]::Visible)
            $UI.Tweaks_PresetFiltro.IsChecked | Should -BeTrue
            $UI.Tweaks_PresetFiltro.Content | Should -Be 'tweaks.preset.filtro|preset.extremo.nome'
            Should -Invoke Invoke-AkariApplyFlow -Times 0
        }

        It 'the preset filter shows only the preset items of the category' {
            Enter-AkariTweaksPage -Parameter @{ Preset = 'gamer' }
            @($UI.Tweaks_Lista.Items | ForEach-Object { $_['Id'] }) | Should -Be @('plano')
            (Get-AkariTweaksState).PresetFiltro = $false
            Invoke-AkariTweaksFilter
            $UI.Tweaks_Lista.Items.Count | Should -Be 3
        }

        It 'moves to the first category that has preset items' {
            Select-AkariTweaksCategory -Id 'rede'
            Select-AkariTweaksPreset -PresetId 'gamer'
            (Get-AkariTweaksState).Categoria | Should -Be 'desempenho'
        }

        It 'editing the selection by hand drops the preset (no -Preset on Apply) and hides its controls' {
            Select-AkariTweaksPreset -PresetId 'extremo'
            $toggle = [System.Windows.Controls.CheckBox]::new()
            $toggle.Uid = 'selecionar'
            $toggle.DataContext = Get-TestRow 'dns'
            (Get-TestRow 'dns')['Selecionado'] = $true
            Invoke-AkariTweaksListClick -Source $toggle
            (Get-AkariTweaksState).Preset | Should -BeNullOrEmpty
            (Get-AkariTweaksState).PresetFiltro | Should -BeFalse
            $UI.Tweaks_PresetFiltro.Visibility | Should -Be ([System.Windows.Visibility]::Collapsed)
            $UI.Tweaks_PresetSair.Visibility | Should -Be ([System.Windows.Visibility]::Collapsed)
            (Get-TestRow 'plano')['Selecionado'] | Should -BeTrue
            Invoke-AkariTweaksAction -Action Apply
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter { -not $Preset -and $Action -eq 'Apply' }
        }

        It '"Selecionar categoria inteira" after a preset also turns it into a manual selection' {
            Select-AkariTweaksPreset -PresetId 'gamer'
            Switch-AkariTweaksCategorySelection
            (Get-AkariTweaksState).Preset | Should -BeNullOrEmpty
            $UI.Tweaks_PresetSair.Visibility | Should -Be ([System.Windows.Visibility]::Collapsed)
        }

        It 'Sair do preset keeps the selection and hides the preset controls' {
            Select-AkariTweaksPreset -PresetId 'gamer'
            Clear-AkariTweaksPreset
            (Get-AkariTweaksState).Preset | Should -BeNullOrEmpty
            (Get-TestRow 'plano')['Selecionado'] | Should -BeTrue
            $UI.Tweaks_PresetSair.Visibility | Should -Be ([System.Windows.Visibility]::Collapsed)
        }

        It 'a preset asked before the manifest is imported is applied when the rows arrive' {
            Reset-AkariShellTestState
            $script:AkariTweaks = $null
            Mock Get-AkariManifest { throw 'not imported' }
            $null = Initialize-AkariTweaksPage
            Enter-AkariTweaksPage -Parameter @{ Preset = 'gamer' }
            Mock Get-AkariManifest { Get-TestManifest }
            Sync-AkariTweaksPage
            (Get-TestRow 'plano')['Selecionado'] | Should -BeTrue
            (Get-AkariTweaksState).Preset | Should -Be 'gamer'
        }
    }

    Context 'Apply and Undo (Invoke-AkariApplyFlow)' {
        It 'Apply sends every selected tweak, the options and Source tweaks' {
            (Get-TestRow 'plano')['Selecionado'] = $true
            (Get-TestRow 'spectre')['Selecionado'] = $true
            (Get-TestRow 'dns')['Selecionado'] = $true
            (Get-TestRow 'dns')['OpcaoSelecionada'] = 'google'
            Invoke-AkariTweaksAction -Action Apply
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter {
                $Action -eq 'Apply' -and $Source -eq 'tweaks' -and -not $Preset -and
                (@($Items | ForEach-Object { $_.id }) -join ',') -eq 'plano,spectre,dns' -and $Opcoes['dns'] -eq 'google' -and $Opcoes.Count -eq 1
            }
        }

        It 'Apply with a loaded preset passes -Preset (ConfirmApply unchecks high risk, 22.5)' {
            Select-AkariTweaksPreset -PresetId 'extremo'
            Invoke-AkariTweaksAction -Action Apply
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter { $Preset -eq 'extremo' -and $Action -eq 'Apply' }
        }

        It 'Undo sends only the reversible selected tweaks, without preset' {
            Select-AkariTweaksPreset -PresetId 'extremo'
            Invoke-AkariTweaksAction -Action Undo
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter {
                $Action -eq 'Undo' -and -not $Preset -and (@($Items | ForEach-Object { $_.id }) -join ',') -eq 'plano,nagle'
            }
        }

        It 'nothing selected does not call the flow' {
            Invoke-AkariTweaksAction -Action Apply
            Should -Invoke Invoke-AkariApplyFlow -Times 0
        }

        It 'Sync after a flow clears the selection and the preset and detects again' {
            Enter-AkariTweaksPage -Parameter @{ Preset = 'gamer' }
            $before = @($script:StubJobs | Where-Object { $_.Name -eq 'tweaks-detect' }).Count
            Sync-AkariTweaksPage
            @((Get-AkariTweaksState).Rows | Where-Object { $_['Selecionado'] }).Count | Should -Be 0
            (Get-AkariTweaksState).Preset | Should -BeNullOrEmpty
            @($script:StubJobs | Where-Object { $_.Name -eq 'tweaks-detect' }).Count | Should -Be ($before + 1)
        }

        It 'Sync rebuilds the rows when the manifest was imported again' {
            (Get-TestRow 'plano')['Selecionado'] = $true
            Mock Get-AkariManifest { Get-TestManifest -Carregado ([datetime]'2026-12-18T11:00:00') }
            $oldRow = Get-TestRow 'plano'
            Sync-AkariTweaksPage
            [object]::ReferenceEquals((Get-TestRow 'plano'), $oldRow) | Should -BeFalse
        }
    }

    Context 'state detection (worker job)' {
        It 'the first Enter starts one non-exclusive detection job and marks rows as detecting' {
            Enter-AkariTweaksPage
            Enter-AkariTweaksPage
            @($script:StubJobs | Where-Object { $_.Name -eq 'tweaks-detect' }).Count | Should -Be 1
            $job = Get-TestDetectJob
            $job.Exclusive | Should -BeFalse
            @($job.Arguments.Tweaks | ForEach-Object { $_.id }) | Should -Be @('plano', 'spectre', 'parking', 'dns', 'nagle')
            (Get-TestRow 'plano')['Estado'] | Should -Be 'detectando'
            $UI.Tweaks_Detectando.Visibility | Should -Be ([System.Windows.Visibility]::Visible)
        }

        It 'the worker body sends one TweakState per tweak through the queue' {
            Enter-AkariTweaksPage
            $job = Get-TestDetectJob
            $script:Sent = New-Object System.Collections.Generic.List[object]
            Mock Send-AkariAsyncProgress { $script:Sent.Add($Data) }
            Mock Get-AkariTweakState { if ($Tweak[0].id -eq 'spectre') { throw 'boom' } else { [pscustomobject]@{ Id = $Tweak[0].id; Estado = 'aplicado'; Fonte = 'registro'; OpcaoAtiva = $null; Detalhes = @() } } }
            & $job.ScriptBlock -Job $null -Arguments $job.Arguments
            $script:Sent.Count | Should -Be 5
            ($script:Sent | Where-Object { $_.Id -eq 'spectre' }).Estado | Should -Be 'desconhecido'
            ($script:Sent | Where-Object { $_.Id -eq 'plano' }).Estado | Should -Be 'aplicado'
        }

        It 'OnProgress updates the row badge, tooltip and active option' {
            Enter-AkariTweaksPage
            $job = Get-TestDetectJob
            & $job.OnProgress ([pscustomobject]@{ Id = 'plano'; Estado = 'aplicado'; Fonte = 'registro'; OpcaoAtiva = $null }) $job.Handle
            (Get-TestRow 'plano')['Estado'] | Should -Be 'aplicado'
            (Get-TestRow 'plano')['EstadoRotulo'] | Should -Be 'tweaks.estado.aplicado'
            (Get-TestRow 'plano')['EstadoDica'] | Should -Be 'tweaks.estado.aplicado.dica'
            & $job.OnProgress ([pscustomobject]@{ Id = 'dns'; Estado = 'aplicado'; Fonte = 'detect'; OpcaoAtiva = 'google' }) $job.Handle
            (Get-TestRow 'dns')['OpcaoAtiva'] | Should -Be 'google'
            (Get-TestRow 'dns')['OpcaoSelecionada'] | Should -Be 'google'
            (Get-TestRow 'dns')['OpcaoAtivaNome'] | Should -Be 'tweaks.opcao.ativa|tweak.dns.opcao.google'
            & $job.OnProgress ([pscustomobject]@{ Id = 'nagle'; Estado = 'nao-aplicado'; Fonte = 'historico' }) $job.Handle
            (Get-TestRow 'nagle')['EstadoRotulo'] | Should -BeNullOrEmpty
            (Get-TestRow 'nagle')['EstadoDica'] | Should -Be 'tweaks.estado.historico.dica'
        }

        It 'messages of a replaced detection are ignored' {
            Enter-AkariTweaksPage
            $old = Get-TestDetectJob
            Invoke-AkariTweaksDetection
            & $old.OnProgress ([pscustomobject]@{ Id = 'plano'; Estado = 'aplicado' }) $old.Handle
            (Get-TestRow 'plano')['Estado'] | Should -Be 'detectando'
            $old.Handle.State | Should -Be 'Canceled'
        }

        It 'OnDone turns rows without an answer into desconhecido and hides the indicator' {
            Enter-AkariTweaksPage
            $job = Get-TestDetectJob
            & $job.OnProgress ([pscustomobject]@{ Id = 'plano'; Estado = 'parcial'; Fonte = 'registro' }) $job.Handle
            & $job.OnDone ([pscustomobject]@{ Name = 'tweaks-detect'; Status = 'Completed'; Output = @() }) $job.Handle
            (Get-TestRow 'plano')['Estado'] | Should -Be 'parcial'
            (Get-TestRow 'spectre')['Estado'] | Should -Be 'desconhecido'
            (Get-TestRow 'spectre')['EstadoDica'] | Should -Be 'tweaks.estado.desconhecido.dica'
            $UI.Tweaks_Detectando.Visibility | Should -Be ([System.Windows.Visibility]::Collapsed)
        }
    }

    Context 'layout' {
        It 'search box is 200 px on a narrow page and 240 px otherwise' {
            Sync-AkariTweaksLayout -Width 842
            $UI.Tweaks_Busca.Width | Should -Be 200
            Sync-AkariTweaksLayout -Width 878
            $UI.Tweaks_Busca.Width | Should -Be 240
        }
    }
}
