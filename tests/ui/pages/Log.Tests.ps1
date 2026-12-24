#Requires -Version 5.1
# Pester 5 - src/ui/pages/Log.xaml + Log.ps1 (ARCHITECTURE 6, 12.2, 13.3, 15, 22.6, 22.9).
# The core is faked: Get-AkariLogEntry returns the stub collection of _ShellStubs.ps1 (the same
# object every call, like the core), Get-AkariLogText / Export-AkariLog / Get-AkariLogFile are
# local stubs checked with Mock, the clipboard, the Save dialog, the toast and Explorer are Mocked.
# Dates are passed explicitly, so nothing depends on the local time zone (CI runs in UTC).

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    . (Join-Path $script:RepoRoot 'tests\ui\_ShellStubs.ps1')
    $null = Initialize-AkariShellTestHost
    $UI = @{}
    $null = $UI.Count
    . (Join-Path $script:RepoRoot 'src\ui\Shell.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\dialogs\Dialogs.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\pages\Log.ps1')

    # Core functions of 13.3 that the shell stubs do not define (contract signatures)
    function Get-AkariLogSessionStart { [CmdletBinding()] param() return [datetime]::new(2026, 12, 15, 10, 41, 0) }
    function Get-AkariLogText { [CmdletBinding()] param([ValidateSet('INFO', 'OK', 'AVISO', 'ERRO')][string[]]$Level) $null = $Level; return 'texto' }
    function Export-AkariLog {
        [CmdletBinding(SupportsShouldProcess)]
        param([Parameter(Mandatory)][string]$Path, [ValidateSet('INFO', 'OK', 'AVISO', 'ERRO')][string[]]$Level)
        $null = $Path, $Level, $PSCmdlet.ShouldProcess($Path)
    }
    function Get-AkariLogFile { [CmdletBinding()] param() return $script:TestLogFile }

    function Get-TestEntry {
        param([string]$Nivel = 'INFO', [string]$Mensagem = 'linha', [string]$Prefixo, [switch]$Simulado, [string]$Hora = '10:42:11.204')
        $tagP = ''
        if ($Prefixo) { $tagP = '[' + $Prefixo + '] ' }
        $tagS = ''
        if ($Simulado) { $tagS = '[simulacao] ' }
        $p = $null
        if ($Prefixo) { $p = $Prefixo }
        ConvertTo-AkariBindableItem -Property @{
            Hora = $Hora; Nivel = $Nivel; NivelRotulo = ('log.nivel.' + $Nivel.ToLowerInvariant()); Prefixo = $p; Simulado = [bool]$Simulado
            Mensagem = $Mensagem; Texto = ('{0} {1,-5} {2}{3}{4}' -f $Hora, $Nivel, $tagP, $tagS, $Mensagem)
        }
    }
    function Add-TestEntry {
        param([string]$Nivel = 'INFO', [string]$Mensagem = 'linha', [string]$Prefixo)
        $script:StubLog.Add((Get-TestEntry -Nivel $Nivel -Mensagem $Mensagem -Prefixo $Prefixo))
    }
    function Get-TestVisibleText {
        @((Get-AkariLogPageState).View | ForEach-Object { [string]$_['Mensagem'] })
    }
    function Get-TestChip {
        param([string]$Nivel)
        @((Get-AkariLogPageState).Chips | Where-Object { $_['Nivel'] -eq $Nivel })[0]
    }
    function Find-TestVisual {
        param([System.Windows.DependencyObject]$Root, [type]$Type)
        $found = New-Object System.Collections.Generic.List[object]
        $stack = New-Object System.Collections.Stack
        $stack.Push($Root)
        while ($stack.Count -gt 0) {
            $node = $stack.Pop()
            if ($node -is $Type) { $found.Add($node) }
            for ($i = 0; $i -lt [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($node); $i++) { $stack.Push([System.Windows.Media.VisualTreeHelper]::GetChild($node, $i)) }
        }
        $found.ToArray()
    }
    function Invoke-TestLayout {
        param([double]$Width = 880, [double]$Height = 600)
        $root = $UI.Log_Root
        $root.Measure([System.Windows.Size]::new($Width, $Height))
        $root.Arrange([System.Windows.Rect]::new(0, 0, $Width, $Height))
        $root.UpdateLayout()
    }
    function Invoke-TestLayoutPass {
        # Layout plus an idle dispatcher turn: the ScrollViewer runs its queued scroll commands there
        for ($i = 0; $i -lt 4; $i++) {
            $UI.Log_Root.UpdateLayout()
            [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([System.Action] { }, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
        }
    }
    function Initialize-TestPage {
        Remove-AkariLogPageHook
        Reset-AkariShellTestState
        $script:StubSettings.logRolarAuto = $true
        Add-TestEntry -Nivel INFO -Mensagem 'inicio'
        Add-TestEntry -Nivel OK -Mensagem 'admin'
        Add-TestEntry -Nivel ERRO -Mensagem 'falhou' -Prefixo 'bat'
        Add-TestEntry -Nivel AVISO -Mensagem 'resumo'
        $null = Initialize-AkariLogPage
    }
    $script:LogXaml = Join-Path $script:RepoRoot 'src\ui\pages\Log.xaml'
    $script:LogPs1 = Join-Path $script:RepoRoot 'src\ui\pages\Log.ps1'
    $script:TestLogFile = Join-Path $env:TEMP ('akari-log-page-test\akari_{0}.log' -f [guid]::NewGuid().ToString('N'))
}

AfterAll {
    if (Get-Command -Name Remove-AkariLogPageHook -ErrorAction SilentlyContinue) { Remove-AkariLogPageHook }
    $dir = Split-Path -Parent $script:TestLogFile
    if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
}

Describe 'Log.xaml' {
    BeforeAll {
        $script:XamlText = [System.IO.File]::ReadAllText($script:LogXaml, [System.Text.Encoding]::UTF8)
        $script:Strings = @{}
        foreach ($lang in @('pt-BR', 'en')) {
            $json = ConvertFrom-Json ([System.IO.File]::ReadAllText((Join-Path $script:RepoRoot ('i18n\{0}.json' -f $lang)), [System.Text.Encoding]::UTF8))
            $script:Strings[$lang] = @($json.PSObject.Properties | ForEach-Object { $_.Name })
        }
    }

    It 'loads with the theme and the strings as a UserControl' {
        $root = [System.Windows.Markup.XamlReader]::Parse($script:XamlText)
        $root | Should -BeOfType ([System.Windows.Controls.UserControl])
    }

    It 'every global name uses the Log_ prefix and data templates have no names' {
        $names = Get-AkariXamlGlobalName -Xml ([xml]$script:XamlText)
        $names.Count | Should -BeGreaterThan 10
        @($names | Where-Object { $_ -notmatch '^Log_[A-Za-z0-9]+$' }) | Should -BeNullOrEmpty
        $all = @(([xml]$script:XamlText).SelectNodes('//*[local-name()="DataTemplate"]//@*[local-name()="Name"]') | ForEach-Object { $_.Value })
        $all | Should -BeNullOrEmpty -Because 'DataTemplate elements have no x:Name (22.6)'
    }

    It 'every DynamicResource exists (brushes in the theme, texts in pt-BR and en)' {
        $app = [System.Windows.Application]::Current
        $keys = @([regex]::Matches($script:XamlText, '\{DynamicResource ([^}\s]+)\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $keys.Count | Should -BeGreaterThan 8
        foreach ($k in $keys) {
            if ($k -like 'B.*') { $app.Resources.Contains($k) -or $null -ne $app.TryFindResource($k) | Should -BeTrue -Because $k; continue }
            $script:Strings['pt-BR'] | Should -Contain $k
            $script:Strings['en'] | Should -Contain $k
        }
    }

    It 'every literal Get-AkariText key of Log.ps1 exists in pt-BR and en' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:LogPs1, [ref]$null, [ref]$null)
        $calls = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Get-AkariText' }, $true)
        $keys = New-Object System.Collections.Generic.List[string]
        foreach ($c in $calls) {
            $e = $c.CommandElements
            for ($i = 1; $i -lt $e.Count - 1; $i++) {
                if ($e[$i] -is [System.Management.Automation.Language.CommandParameterAst] -and $e[$i].ParameterName -eq 'Key' -and $e[$i + 1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $keys.Add($e[$i + 1].Value) }
            }
        }
        $keys.Count | Should -BeGreaterThan 8
        foreach ($k in ($keys | Sort-Object -Unique)) {
            foreach ($lang in @('pt-BR', 'en')) {
                ($script:Strings[$lang] -contains $k -or $script:Strings[$lang] -contains ($k + '.n')) | Should -BeTrue -Because "$k ($lang)"
            }
        }
        foreach ($level in @('info', 'ok', 'aviso', 'erro')) { $script:Strings['en'] | Should -Contain ('log.nivel.' + $level) }
    }

    It 'the console list is virtualized with recycling and item scrolling' {
        $root = [System.Windows.Markup.XamlReader]::Parse($script:XamlText)
        $list = $root.FindName('Log_Lista')
        [System.Windows.Controls.VirtualizingPanel]::GetIsVirtualizing($list) | Should -BeTrue
        [System.Windows.Controls.VirtualizingPanel]::GetVirtualizationMode($list) | Should -Be ([System.Windows.Controls.VirtualizationMode]::Recycling)
        [System.Windows.Controls.ScrollViewer]::GetCanContentScroll($list) | Should -BeTrue
        $list.SelectionMode | Should -Be ([System.Windows.Controls.SelectionMode]::Extended)
        $script:XamlText | Should -Match '<VirtualizingStackPanel'
    }

    It 'has no footer and ends the console with the cursor line (22.6)' {
        $script:XamlText | Should -Not -Match 'B\.Footer'
        $root = [System.Windows.Markup.XamlReader]::Parse($script:XamlText)
        $body = $root.FindName('Log_Corpo')
        $body.Children[$body.Children.Count - 1].Name | Should -Be 'Log_Cursor'
        $root.FindName('Log_CursorBloco').Opacity | Should -Be 0.7
    }

    It 'uses only ASCII in the controller' {
        $text = [System.IO.File]::ReadAllText($script:LogPs1, [System.Text.Encoding]::UTF8)
        ($text.ToCharArray() | Where-Object { [int]$_ -gt 127 -and [int]$_ -ne 0xFEFF }) | Should -BeNullOrEmpty
    }
}

Describe 'Log.ps1 helpers' {
    It 'counts the entries per level' {
        $c = Get-AkariLogPageCount -Entry @((Get-TestEntry -Nivel INFO), (Get-TestEntry -Nivel ERRO), (Get-TestEntry -Nivel ERRO), [pscustomobject]@{ Nivel = 'OK' })
        $c.all | Should -Be 4
        $c.INFO | Should -Be 1
        $c.OK | Should -Be 1
        $c.AVISO | Should -Be 0
        $c.ERRO | Should -Be 2
        (Get-AkariLogPageCount -Entry @()).all | Should -Be 0
    }

    It 'subtitle: today with the start time, another day with the date' {
        $start = [datetime]::new(2026, 12, 15, 10, 41, 0)
        Format-AkariLogPageSubtitle -Start $start -Now ([datetime]::new(2026, 12, 15, 23, 0, 0)) | Should -Be 'log.subtitulo|hora:202612151041'
        Format-AkariLogPageSubtitle -Start $start -Now ([datetime]::new(2026, 12, 16, 0, 30, 0)) | Should -Be 'log.subtitulo.outroDia|dia:202612151041,hora:202612151041'
    }

    It 'at the end: <Offset> + <Viewport> of <Extent> = <Expected>' -ForEach @(
        @{ Offset = 80; Viewport = 20; Extent = 100; Expected = $true }
        @{ Offset = 79.6; Viewport = 20; Extent = 100; Expected = $true }
        @{ Offset = 60; Viewport = 20; Extent = 100; Expected = $false }
        @{ Offset = 0; Viewport = 20; Extent = 10; Expected = $true }
    ) {
        Test-AkariLogPageAtEnd -Offset $Offset -Viewport $Viewport -Extent $Extent | Should -Be $Expected
    }

    It 'has the five filters in chip order' {
        Get-AkariLogPageLevel | Should -Be @('all', 'INFO', 'OK', 'AVISO', 'ERRO')
    }
}

Describe 'Log.ps1 page' {
    BeforeEach {
        Initialize-TestPage
        Mock Show-AkariToast { }
        Mock Invoke-AkariUiLater { & $ScriptBlock }
    }

    Context 'binding' {
        It 'binds the list to the core collection itself, through a view' {
            $view = $UI.Log_Lista.ItemsSource
            $view.GetType().FullName | Should -Be 'System.Windows.Data.ListCollectionView'
            [object]::ReferenceEquals($view.SourceCollection, $script:StubLog) | Should -BeTrue
            @($view).Count | Should -Be 4
        }

        It 'builds the level chips with counts, Tudo selected' {
            $chips = (Get-AkariLogPageState).Chips
            @($chips | ForEach-Object { $_['Nivel'] }) | Should -Be @('all', 'INFO', 'OK', 'AVISO', 'ERRO')
            (Get-TestChip -Nivel 'all')['Rotulo'] | Should -Be 'log.filtro.tudo'
            (Get-TestChip -Nivel 'AVISO')['Rotulo'] | Should -Be 'log.nivel.aviso'
            (Get-TestChip -Nivel 'all')['Contagem'] | Should -Be 4
            (Get-TestChip -Nivel 'ERRO')['Contagem'] | Should -Be 1
            (Get-TestChip -Nivel 'all')['Selecionado'] | Should -BeTrue
            (Get-TestChip -Nivel 'ERRO')['Selecionado'] | Should -BeFalse
            $UI.Log_Niveis.ItemsSource | Should -Be $chips
        }

        It 'shows the session start in the subtitle and the clock on the cursor line' {
            $UI.Log_Subtitulo.Text | Should -Match '^log\.subtitulo(\.outroDia)?\|'
            Enter-AkariLogPage
            $UI.Log_CursorHora.Text | Should -Match '^\d{2}:\d{2}:\d{2}\.\d{3}$'
        }

        It 'new lines appear live and update the counters without rebuilding the list' {
            $view = $UI.Log_Lista.ItemsSource
            Add-TestEntry -Nivel ERRO -Mensagem 'outra falha'
            Add-TestEntry -Nivel OK -Mensagem 'ok de novo'
            [object]::ReferenceEquals($UI.Log_Lista.ItemsSource, $view) | Should -BeTrue
            Get-TestVisibleText | Should -Be @('inicio', 'admin', 'falhou', 'resumo', 'outra falha', 'ok de novo')
            (Get-TestChip -Nivel 'all')['Contagem'] | Should -Be 6
            (Get-TestChip -Nivel 'ERRO')['Contagem'] | Should -Be 2
            (Get-TestChip -Nivel 'OK')['Contagem'] | Should -Be 2
        }

        It 'removed lines (session limit) and a cleared log update the counters' {
            $script:StubLog.RemoveAt(0)
            (Get-TestChip -Nivel 'all')['Contagem'] | Should -Be 3
            (Get-TestChip -Nivel 'INFO')['Contagem'] | Should -Be 0
            $script:StubLog.Clear()
            (Get-TestChip -Nivel 'all')['Contagem'] | Should -Be 0
            (Get-TestChip -Nivel 'ERRO')['Contagem'] | Should -Be 0
            $UI.Log_Vazio.Visibility | Should -Be ([System.Windows.Visibility]::Visible)
        }

        It 'a replaced entry (PSCustomObject turned into a row) keeps the counters' {
            $script:StubLog[1] = Get-TestEntry -Nivel OK -Mensagem 'admin'
            (Get-TestChip -Nivel 'OK')['Contagem'] | Should -Be 1
            (Get-TestChip -Nivel 'all')['Contagem'] | Should -Be 4
        }

        It 'a second initialization (Restart-AkariUi) detaches the old handler' {
            $UI.Clear()
            $null = Initialize-AkariLogPage
            Add-TestEntry -Nivel INFO -Mensagem 'depois'
            (Get-TestChip -Nivel 'all')['Contagem'] | Should -Be 5
            (Get-TestChip -Nivel 'INFO')['Contagem'] | Should -Be 2
        }

        It 'reads logRolarAuto for the checkbox' {
            $script:StubSettings.logRolarAuto = $false
            Initialize-AkariLogPageData
            $UI.Log_RolarAuto.IsChecked | Should -BeFalse
            (Get-AkariLogPageState).RolarAuto | Should -BeFalse
        }
    }

    Context 'filter' {
        It 'filters by level and keeps filtering new lines' {
            Select-AkariLogPageLevel -Nivel ERRO
            Get-TestVisibleText | Should -Be @('falhou')
            (Get-TestChip -Nivel 'ERRO')['Selecionado'] | Should -BeTrue
            (Get-TestChip -Nivel 'all')['Selecionado'] | Should -BeFalse
            Add-TestEntry -Nivel INFO -Mensagem 'info nova'
            Add-TestEntry -Nivel ERRO -Mensagem 'erro novo'
            Get-TestVisibleText | Should -Be @('falhou', 'erro novo')
            Select-AkariLogPageLevel -Nivel all
            @(Get-TestVisibleText).Count | Should -Be 6
        }

        It 'the filter also reads PSCustomObject entries (Get-AkariObjectValue)' {
            $script:StubLog.Add([pscustomobject]@{ Hora = '10:42:12.000'; Nivel = 'ERRO'; NivelRotulo = 'ERRO'; Prefixo = $null; Simulado = $false; Mensagem = 'pso'; Texto = 'x' })
            Select-AkariLogPageLevel -Nivel ERRO
            $visible = @((Get-AkariLogPageState).View)
            $visible.Count | Should -Be 2
            $visible[1].Mensagem | Should -Be 'pso'
            (Get-TestChip -Nivel 'ERRO')['Contagem'] | Should -Be 2
        }

        It 'a level chip selected by UI Automation (Narrator) filters the list (Uid="nivel" handler)' {
            Invoke-TestLayout
            $radio = @(Find-TestVisual -Root $UI.Log_Niveis -Type ([System.Windows.Controls.RadioButton]) | Where-Object { $_.DataContext['Nivel'] -eq 'AVISO' })[0]
            $peer = [System.Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($radio)
            $peer.GetPattern([System.Windows.Automation.Peers.PatternInterface]::SelectionItem).Select()
            (Get-AkariLogPageState).Nivel | Should -Be 'AVISO'
            Get-TestVisibleText | Should -Be @('resumo')
        }

        It 'empty filter shows the filter message, empty session the session message' {
            $UI.Log_Vazio.Visibility | Should -Be ([System.Windows.Visibility]::Collapsed)
            $script:StubLog.RemoveAt(1)
            Select-AkariLogPageLevel -Nivel OK
            $UI.Log_Vazio.Visibility | Should -Be ([System.Windows.Visibility]::Visible)
            $UI.Log_Vazio.Text | Should -Be (Get-AkariShellTestString -Key 'log.vazio.filtro')
            Add-TestEntry -Nivel OK -Mensagem 'voltou'
            $UI.Log_Vazio.Visibility | Should -Be ([System.Windows.Visibility]::Collapsed)
            $script:StubLog.Clear()
            $UI.Log_Vazio.Text | Should -Be (Get-AkariShellTestString -Key 'log.vazio')
        }

        It 'Enter with @{ Nivel = <Nivel> } opens filtered to <Expected>' -ForEach @(
            @{ Nivel = 'ERRO'; Expected = 'ERRO' }
            @{ Nivel = 'erro'; Expected = 'ERRO' }
            @{ Nivel = 'all'; Expected = 'all' }
            @{ Nivel = 'nada'; Expected = 'all' }
        ) {
            Enter-AkariLogPage -Parameter @{ Nivel = $Nivel }
            (Get-AkariLogPageState).Nivel | Should -BeExactly $Expected
            Exit-AkariLogPage
        }
    }

    Context 'copy, export and folder' {
        BeforeEach {
            Mock Copy-AkariLogPageClipboard { $true }
        }

        It 'Copiar without a selection copies the current filter (all levels)' {
            Mock Get-AkariLogText { 'tudo' }
            Copy-AkariLogPageText
            Should -Invoke Get-AkariLogText -Times 1 -ParameterFilter { $null -eq $Level }
            Should -Invoke Copy-AkariLogPageClipboard -Times 1 -ParameterFilter { $Text -eq 'tudo' }
            Should -Invoke Show-AkariToast -Times 1 -ParameterFilter { $Text -eq 'log.copiado' }
        }

        It 'Copiar with a level filter passes the level to Get-AkariLogText' {
            Mock Get-AkariLogText { 'erros' }
            Select-AkariLogPageLevel -Nivel ERRO
            Copy-AkariLogPageText
            Should -Invoke Get-AkariLogText -Times 1 -ParameterFilter { @($Level) -join ',' -eq 'ERRO' }
        }

        It 'Copiar with selected lines copies them in log order' {
            $UI.Log_Lista.SelectedItems.Add($script:StubLog[3])
            $UI.Log_Lista.SelectedItems.Add($script:StubLog[0])
            Copy-AkariLogPageText
            $expected = ([string]$script:StubLog[0]['Texto']) + "`r`n" + ([string]$script:StubLog[3]['Texto'])
            Should -Invoke Copy-AkariLogPageClipboard -Times 1 -ParameterFilter { $Text -eq $expected }
            Should -Invoke Show-AkariToast -Times 1 -ParameterFilter { $Text -eq 'log.copiadoLinhas.n|2' }
        }

        It 'Ctrl+C without a selection does nothing' {
            Copy-AkariLogPageText -Selection
            Should -Invoke Copy-AkariLogPageClipboard -Times 0
            Should -Invoke Show-AkariToast -Times 0
        }

        It 'a busy clipboard shows the copy error' {
            Mock Copy-AkariLogPageClipboard { $false }
            Copy-AkariLogPageText
            Should -Invoke Show-AkariToast -Times 1 -ParameterFilter { $Text -eq 'log.copiar.erro' }
        }

        It 'an empty log copies nothing' {
            Mock Get-AkariLogText { '' }
            Copy-AkariLogPageText
            Should -Invoke Copy-AkariLogPageClipboard -Times 0
            Should -Invoke Show-AkariToast -Times 1 -ParameterFilter { $Text -eq 'log.vazio' }
        }

        It 'Exportar suggests akari-log_yyyyMMdd-HHmm.txt and exports the filter' {
            Mock Show-AkariLogPageSaveDialog { 'C:\tmp\saida.txt' }
            Mock Export-AkariLog { }
            Select-AkariLogPageLevel -Nivel AVISO
            Invoke-AkariLogPageExport
            Should -Invoke Show-AkariLogPageSaveDialog -Times 1 -ParameterFilter { $FileName -match '^log\.exportar\.nome\|\d{8}-\d{4}$' }
            Should -Invoke Export-AkariLog -Times 1 -ParameterFilter { $Path -eq 'C:\tmp\saida.txt' -and (@($Level) -join ',') -eq 'AVISO' }
            Should -Invoke Show-AkariToast -Times 1 -ParameterFilter { $Text -eq 'log.exportado' }
        }

        It 'Exportar also runs in -DryRun (app data to a file the user picked, the PC does not change)' {
            $script:StubRuntime = [pscustomobject]@{ DryRun = $true; NoElevate = $true; Admin = $false }
            $script:ExportOut = Join-Path (Split-Path -Parent $script:TestLogFile) 'export-dryrun.txt'
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $script:ExportOut)
            Mock Show-AkariLogPageSaveDialog { $script:ExportOut }
            Mock Export-AkariLog { [System.IO.File]::WriteAllText($Path, 'linhas') }
            Invoke-AkariLogPageExport
            Should -Invoke Export-AkariLog -Times 1 -ParameterFilter { $Path -eq $script:ExportOut }
            Test-Path -LiteralPath $script:ExportOut | Should -BeTrue
            Should -Invoke Show-AkariToast -Times 1 -ParameterFilter { $Text -eq 'log.exportado' }
            # The core export is not gated by the DryRun switch (Test-AkariShouldChange) either
            $core = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:RepoRoot 'src\core\Log.ps1'), [ref]$null, [ref]$null)
            $fn = $core.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Export-AkariLog' }, $true)
            $fn | Should -Not -BeNullOrEmpty
            $fn.Extent.Text | Should -Not -Match 'Test-AkariShouldChange|DryRun'
        }

        It 'Exportar canceled writes nothing' {
            Mock Show-AkariLogPageSaveDialog { $null }
            Mock Export-AkariLog { }
            Invoke-AkariLogPageExport
            Should -Invoke Export-AkariLog -Times 0
        }

        It 'Exportar failure shows the error toast' {
            Mock Show-AkariLogPageSaveDialog { 'C:\tmp\saida.txt' }
            Mock Export-AkariLog { throw 'acesso negado' }
            Invoke-AkariLogPageExport
            Should -Invoke Show-AkariToast -Times 1 -ParameterFilter { $Text -eq 'log.exportar.erro|acesso negado' }
        }

        It 'Abrir pasta selects today''s log file, or opens the folder when it does not exist' {
            Mock Open-AkariPath { }
            Open-AkariLogPageFolder
            Should -Invoke Open-AkariPath -Times 1 -ParameterFilter { -not $Select -and $Path -like '*Logs' }
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $script:TestLogFile)
            [System.IO.File]::WriteAllText($script:TestLogFile, 'x')
            Open-AkariLogPageFolder
            Should -Invoke Open-AkariPath -Times 1 -ParameterFilter { $Select -and $Path -eq $script:TestLogFile }
        }

        It 'the buttons are wired' {
            Mock Copy-AkariLogPageText { }
            Mock Invoke-AkariLogPageExport { }
            Mock Open-AkariLogPageFolder { }
            foreach ($b in @($UI.Log_Copiar, $UI.Log_Exportar, $UI.Log_AbrirPasta)) {
                $b.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, $b))
            }
            Should -Invoke Copy-AkariLogPageText -Times 1
            Should -Invoke Invoke-AkariLogPageExport -Times 1
            Should -Invoke Open-AkariLogPageFolder -Times 1
        }
    }

    Context 'scrolling, virtualization and cursor' {
        BeforeEach {
            for ($i = 0; $i -lt 400; $i++) { Add-TestEntry -Nivel INFO -Mensagem ('linha {0}' -f $i) }
            # Real (invisible) window: the ScrollViewer and the panel behave as in the app
            $script:TestWindow = [System.Windows.Window]::new()
            $script:TestWindow.WindowStyle = 'None'; $script:TestWindow.ShowInTaskbar = $false; $script:TestWindow.ShowActivated = $false
            $script:TestWindow.Width = 880; $script:TestWindow.Height = 600; $script:TestWindow.Opacity = 0
            $script:TestWindow.Content = $UI.Log_Root
            $script:TestWindow.Show()
            (Get-AkariShellState).Window = $script:TestWindow
            Invoke-TestLayoutPass
            Enter-AkariLogPage
            Invoke-TestLayoutPass
        }
        AfterEach {
            Exit-AkariLogPage
            $script:TestWindow.Content = $null
            $script:TestWindow.Close()
        }

        It 'realizes only the visible rows' {
            $items = @(Find-TestVisual -Root $UI.Log_Lista -Type ([System.Windows.Controls.ListBoxItem]))
            $items.Count | Should -BeGreaterThan 5
            $items.Count | Should -BeLessThan 80
        }

        It 'follows the end, pauses when the user scrolls up and resumes at the end' {
            $sv = (Get-AkariLogPageState).Scroll
            $sv | Should -Not -BeNullOrEmpty
            Test-AkariLogPageAtEnd -Offset $sv.VerticalOffset -Viewport $sv.ViewportHeight -Extent $sv.ExtentHeight | Should -BeTrue

            $sv.ScrollToTop()
            Invoke-TestLayoutPass
            (Get-AkariLogPageState).Seguir | Should -BeFalse
            Add-TestEntry -Nivel OK -Mensagem 'nova'
            Invoke-TestLayoutPass
            $sv.VerticalOffset | Should -Be 0

            $sv.ScrollToEnd()
            Invoke-TestLayoutPass
            (Get-AkariLogPageState).Seguir | Should -BeTrue
            Add-TestEntry -Nivel OK -Mensagem 'mais uma'
            Invoke-TestLayoutPass
            Test-AkariLogPageAtEnd -Offset $sv.VerticalOffset -Viewport $sv.ViewportHeight -Extent $sv.ExtentHeight | Should -BeTrue
        }

        It 'auto-scroll off keeps the position and saves the setting; on jumps to the end' {
            $sv = (Get-AkariLogPageState).Scroll
            $peer = [System.Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($UI.Log_RolarAuto)
            $toggle = $peer.GetPattern([System.Windows.Automation.Peers.PatternInterface]::Toggle)
            $toggle.Toggle()
            $script:StubSettings.logRolarAuto | Should -BeFalse
            $before = $sv.VerticalOffset
            for ($i = 0; $i -lt 5; $i++) { Add-TestEntry -Nivel OK -Mensagem 'nova' }
            Invoke-TestLayoutPass
            $sv.VerticalOffset | Should -Be $before
            Test-AkariLogPageAtEnd -Offset $sv.VerticalOffset -Viewport $sv.ViewportHeight -Extent $sv.ExtentHeight | Should -BeFalse
            $toggle.Toggle()
            Invoke-TestLayoutPass
            $script:StubSettings.logRolarAuto | Should -BeTrue
            Test-AkariLogPageAtEnd -Offset $sv.VerticalOffset -Viewport $sv.ViewportHeight -Extent $sv.ExtentHeight | Should -BeTrue
        }

        It 'the cursor line sits inside the console, below the list' {
            $body = $UI.Log_Corpo
            $cursor = $UI.Log_Cursor.TransformToAncestor($body).Transform([System.Windows.Point]::new(0, 0))
            $list = $UI.Log_Lista.TransformToAncestor($body).Transform([System.Windows.Point]::new(0, 0))
            [Math]::Abs($cursor.Y - ($list.Y + $UI.Log_Lista.ActualHeight)) | Should -BeLessThan 1
            ($cursor.Y + $UI.Log_Cursor.ActualHeight) | Should -BeLessOrEqual ($body.ActualHeight + 0.5)
        }

        It 'the cursor clock runs only while the page is visible' {
            (Get-AkariLogPageState).Timer.IsEnabled | Should -BeTrue
            Exit-AkariLogPage
            (Get-AkariLogPageState).Timer.IsEnabled | Should -BeFalse
            $UI.Log_CursorBloco.HasAnimatedProperties | Should -BeFalse
            Enter-AkariLogPage
        }

        It 'session limit: lines removed from the top do not move the view when not following' {
            $sv = (Get-AkariLogPageState).Scroll
            $view = (Get-AkariLogPageState).View
            $sv.ScrollToVerticalOffset(100)
            Invoke-TestLayoutPass
            (Get-AkariLogPageState).Seguir | Should -BeFalse
            $first = $view.GetItemAt([int]$sv.VerticalOffset)
            # The core adds the new line, then removes the oldest one (MaxEntries)
            for ($i = 0; $i -lt 3; $i++) {
                Add-TestEntry -Nivel INFO -Mensagem ('limite {0}' -f $i)
                $script:StubLog.RemoveAt(0)
            }
            Invoke-TestLayoutPass
            $sv.VerticalOffset | Should -Be 97
            [object]::ReferenceEquals($view.GetItemAt([int]$sv.VerticalOffset), $first) | Should -BeTrue
            (Get-AkariLogPageState).Seguir | Should -BeFalse

            # Removed lines hidden by the filter do not count
            Select-AkariLogPageLevel -Nivel INFO
            $sv.ScrollToVerticalOffset(50)
            Invoke-TestLayoutPass
            $script:StubLog.Insert(0, (Get-TestEntry -Nivel ERRO -Mensagem 'topo'))
            Invoke-TestLayoutPass
            $before = $sv.VerticalOffset
            $script:StubLog.RemoveAt(0)
            Invoke-TestLayoutPass
            $sv.VerticalOffset | Should -Be $before
        }

        It 'session limit while following: stays at the end' {
            $sv = (Get-AkariLogPageState).Scroll
            for ($i = 0; $i -lt 3; $i++) {
                Add-TestEntry -Nivel INFO -Mensagem ('limite {0}' -f $i)
                $script:StubLog.RemoveAt(0)
            }
            Invoke-TestLayoutPass
            Test-AkariLogPageAtEnd -Offset $sv.VerticalOffset -Viewport $sv.ViewportHeight -Extent $sv.ExtentHeight | Should -BeTrue
        }

        It 'stops the clock and the blink while the window is minimized and resumes on restore' {
            $animated = [System.Windows.SystemParameters]::ClientAreaAnimation
            (Get-AkariLogPageState).Timer.IsEnabled | Should -BeTrue
            $UI.Log_CursorBloco.HasAnimatedProperties | Should -Be $animated
            $script:TestWindow.WindowState = [System.Windows.WindowState]::Minimized
            Invoke-TestLayoutPass
            (Get-AkariLogPageState).Timer.IsEnabled | Should -BeFalse
            $UI.Log_CursorBloco.HasAnimatedProperties | Should -BeFalse
            $script:TestWindow.WindowState = [System.Windows.WindowState]::Normal
            Invoke-TestLayoutPass
            (Get-AkariLogPageState).Timer.IsEnabled | Should -BeTrue
            $UI.Log_CursorBloco.HasAnimatedProperties | Should -Be $animated

            # Page hidden: restoring the window does not start them again
            Exit-AkariLogPage
            $script:TestWindow.WindowState = [System.Windows.WindowState]::Minimized
            Invoke-TestLayoutPass
            $script:TestWindow.WindowState = [System.Windows.WindowState]::Normal
            Invoke-TestLayoutPass
            (Get-AkariLogPageState).Timer.IsEnabled | Should -BeFalse
            # Entering while minimized keeps them off
            $script:TestWindow.WindowState = [System.Windows.WindowState]::Minimized
            Invoke-TestLayoutPass
            Enter-AkariLogPage
            (Get-AkariLogPageState).Timer.IsEnabled | Should -BeFalse
            $script:TestWindow.WindowState = [System.Windows.WindowState]::Normal
            Invoke-TestLayoutPass
            (Get-AkariLogPageState).Timer.IsEnabled | Should -BeTrue
        }
    }
}
