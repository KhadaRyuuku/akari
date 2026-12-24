#Requires -Version 5.1
# Pester 5 - src/ui/pages/Apps.xaml + Apps.ps1 (ARCHITECTURE 12.2, 15, 17, 22.6).
# The core is faked: jobs are recorded by the Invoke-AkariAsync stub, worker bodies run
# against Mocks (Test-AkariWinget, Get-AkariAppStatus, Invoke-AkariAppBatch), and
# Start-Process / Open-AkariUrl are Mocked. Nothing installs, opens or reads winget.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    . (Join-Path $script:RepoRoot 'tests\ui\_ShellStubs.ps1')
    $null = Initialize-AkariShellTestHost
    $UI = @{}
    $null = $UI.Count
    . (Join-Path $script:RepoRoot 'src\ui\Shell.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\dialogs\Dialogs.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\Flows.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\pages\Apps.ps1')

    # Core functions the page calls that the shell stubs do not define (contract signatures, 13.11)
    function Test-AkariWinget { [CmdletBinding()] param() return [pscustomobject]@{ Disponivel = $true; Versao = '1.9.0'; Caminho = 'C:\winget.exe' } }
    function Get-AkariAppStatus { [CmdletBinding()] param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$App, [object]$Job) $null = $App, $Job }
    function Open-AkariAppInstallerStore { [CmdletBinding()] param() }

    function Get-TestApp {
        param([string]$Id, [string]$Nome, [string]$Categoria, [string]$Fonte = 'winget', [string]$Site, [string]$Nota)
        $h = [ordered]@{ id = $Id; nome = $Nome; categoria = $Categoria; fonte = $Fonte }
        if ($Site) { $h.site = $Site }
        if ($Nota) { $h.nota = $Nota }
        [pscustomobject]$h
    }
    function Get-TestCatalog {
        @(
            (Get-TestApp -Id 'Brave.Brave' -Nome 'Brave' -Categoria 'navegadores'),
            (Get-TestApp -Id 'Mozilla.Firefox' -Nome 'Firefox' -Categoria 'navegadores'),
            (Get-TestApp -Id 'Discord.Discord' -Nome 'Discord' -Categoria 'utilitarios'),
            (Get-TestApp -Id '7zip.7zip' -Nome '7-Zip' -Categoria 'utilitarios'),
            (Get-TestApp -Id 'Git.Git' -Nome 'Git' -Categoria 'dev'),
            (Get-TestApp -Id 'Wagnardsoft.ISLC' -Nome 'ISLC' -Categoria 'ferramentas' -Nota 'catalogo.wagnardsoft-islc.nota'),
            (Get-TestApp -Id 'exm-free-tweaking-utility' -Nome 'EXM Free Tweaking Utility' -Categoria 'ferramentas' -Fonte 'url' -Site 'https://exmtweaks.com' -Nota 'catalogo.exm-free-tweaking-utility.nota')
        )
    }
    function Get-TestStatus {
        @(
            [pscustomobject]@{ Id = 'Brave.Brave'; Status = 'instalado'; VersaoInstalada = '1.70'; VersaoDisponivel = $null },
            [pscustomobject]@{ Id = 'Mozilla.Firefox'; Status = 'disponivel'; VersaoInstalada = $null; VersaoDisponivel = $null },
            [pscustomobject]@{ Id = 'discord.discord'; Status = 'atualizacao'; VersaoInstalada = '1.0'; VersaoDisponivel = '1.1' },
            [pscustomobject]@{ Id = '7zip.7zip'; Status = 'disponivel'; VersaoInstalada = $null; VersaoDisponivel = $null },
            [pscustomobject]@{ Id = 'Git.Git'; Status = 'desconhecido'; VersaoInstalada = $null; VersaoDisponivel = $null },
            [pscustomobject]@{ Id = 'Wagnardsoft.ISLC'; Status = 'instalado'; VersaoInstalada = '1.0.3'; VersaoDisponivel = $null },
            [pscustomobject]@{ Id = 'exm-free-tweaking-utility'; Status = 'site'; VersaoInstalada = $null; VersaoDisponivel = $null }
        )
    }
    function Get-TestJob {
        param([string]$Name)
        @($script:StubJobs | Where-Object { $_.Name -eq $Name }) | Select-Object -Last 1
    }
    function Complete-TestJob {
        param([object]$Job, [string]$Status = 'Completed', [object[]]$Output = @(), [string]$ErrorText)
        & $Job.OnDone ([pscustomobject]@{ Id = $Job.Handle.Id; Name = $Job.Name; Status = $Status; Output = $Output; Error = $ErrorText; DurationMs = 1 }) $Job.Handle
    }
    function Complete-TestStatus {
        # Finishes the status job with the winget answer of the test
        param([object]$Winget = [pscustomobject]@{ Disponivel = $true; Versao = '1.9.0'; Caminho = 'C:\winget.exe' }, [object[]]$Status = (Get-TestStatus))
        Complete-TestJob -Job (Get-TestJob -Name 'apps-status') -Output @([pscustomobject]@{ Winget = $Winget; Status = $Status; Erro = $null })
    }
    function Get-TestRow {
        param([string]$Id)
        @((Get-AkariAppsState).Rows | Where-Object { $_['Id'] -eq $Id })[0]
    }
    function Get-TestVisibleId {
        $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView((Get-AkariAppsState).Rows)
        @($view | ForEach-Object { [string]$_['Id'] })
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
        param([double]$Width = 880, [double]$Height = 660)
        $script:Root.Measure([System.Windows.Size]::new($Width, $Height))
        $script:Root.Arrange([System.Windows.Rect]::new(0, 0, $Width, $Height))
        $script:Root.UpdateLayout()
    }
    $script:AppsXaml = Join-Path $script:RepoRoot 'src\ui\pages\Apps.xaml'
    $script:AppsPs1 = Join-Path $script:RepoRoot 'src\ui\pages\Apps.ps1'
}

Describe 'Apps.xaml' {
    BeforeAll {
        $script:XamlText = [System.IO.File]::ReadAllText($script:AppsXaml, [System.Text.Encoding]::UTF8)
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

    It 'every global name uses the Apps_ prefix and data templates have no names' {
        $names = Get-AkariXamlGlobalName -Xml ([xml]$script:XamlText)
        $names.Count | Should -BeGreaterThan 15
        @($names | Where-Object { $_ -notmatch '^Apps_[A-Za-z0-9]+$' }) | Should -BeNullOrEmpty
        $all = @(([xml]$script:XamlText).SelectNodes('//*[local-name()="DataTemplate"]//@*[local-name()="Name"]') | ForEach-Object { $_.Value })
        $all | Should -BeNullOrEmpty -Because 'DataTemplate elements have no x:Name (22.6; control templates of the local styles may name their parts)'
    }

    It 'every DynamicResource exists (brushes in the theme, texts in pt-BR and en)' {
        $app = [System.Windows.Application]::Current
        $keys = @([regex]::Matches($script:XamlText, '\{DynamicResource ([^}\s]+)\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $keys.Count | Should -BeGreaterThan 10
        foreach ($k in $keys) {
            if ($k -like 'B.*') { $app.Resources.Contains($k) -or $null -ne $app.TryFindResource($k) | Should -BeTrue -Because $k; continue }
            $script:Strings['pt-BR'] | Should -Contain $k
            $script:Strings['en'] | Should -Contain $k
        }
    }

    It 'every literal Get-AkariText key of Apps.ps1 exists in pt-BR and en' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:AppsPs1, [ref]$null, [ref]$null)
        $calls = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Get-AkariText' }, $true)
        $keys = New-Object System.Collections.Generic.List[string]
        foreach ($c in $calls) {
            $e = $c.CommandElements
            for ($i = 1; $i -lt $e.Count - 1; $i++) {
                if ($e[$i] -is [System.Management.Automation.Language.CommandParameterAst] -and $e[$i].ParameterName -eq 'Key' -and $e[$i + 1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $keys.Add($e[$i + 1].Value) }
            }
        }
        $keys.Count | Should -BeGreaterThan 15
        foreach ($k in ($keys | Sort-Object -Unique)) {
            foreach ($lang in @('pt-BR', 'en')) {
                ($script:Strings[$lang] -contains $k -or $script:Strings[$lang] -contains ($k + '.n')) | Should -BeTrue -Because "$k ($lang)"
            }
        }
    }

    It 'has a status label for every status the rows can take' {
        foreach ($s in @('instalado', 'disponivel', 'atualizacao', 'site', 'verificando', 'desconhecido')) {
            $script:Strings['pt-BR'] | Should -Contain ('apps.status.{0}' -f $s)
            $script:Strings['en'] | Should -Contain ('apps.status.{0}' -f $s)
        }
    }

    It 'uses only ASCII in the controller and never calls winget or the app batch directly' {
        $text = [System.IO.File]::ReadAllText($script:AppsPs1, [System.Text.Encoding]::UTF8)
        ($text.ToCharArray() | Where-Object { [int]$_ -gt 127 -and [int]$_ -ne 0xFEFF }) | Should -BeNullOrEmpty
        $text | Should -Not -Match '(Install|Update|Uninstall)-AkariApp\b'
        $text | Should -Not -Match 'Invoke-AkariAppBatch'
        $text | Should -Not -Match 'winget(\.exe)?\s+(install|upgrade|uninstall)'
    }
}

Describe 'Apps.ps1 helpers' {
    It 'normalizes the search text without accents or case' {
        ConvertTo-AkariAppsSearchText -Text ("  Utilit{0}rios {1}PIC " -f [char]0xE1, [char]0xC9) | Should -Be 'utilitarios epic'
        ConvertTo-AkariAppsSearchText -Text $null | Should -Be ''
    }

    It 'monogram <Expected>' -ForEach @(
        @{ Name = 'Brave'; Expected = 'Br' }
        @{ Name = '7-Zip'; Expected = '7Z' }
        @{ Name = 'OBS Studio'; Expected = 'OB' }
        @{ Name = 'X'; Expected = 'X' }
    ) {
        Get-AkariAppsMonogram -Name $Name | Should -BeExactly $Expected
    }

    It 'maps an apps.json entry to an AppRow in the verificando state' {
        $r = ConvertTo-AkariAppRow -App (Get-TestApp -Id 'Wagnardsoft.ISLC' -Nome 'ISLC' -Categoria 'ferramentas' -Nota 'catalogo.wagnardsoft-islc.nota')
        $r['Id'] | Should -Be 'Wagnardsoft.ISLC'
        $r['Monograma'] | Should -Be 'IS'
        $r['CategoriaNome'] | Should -Be 'categoria.app.ferramentas'
        $r['Status'] | Should -Be 'verificando'
        $r['StatusRotulo'] | Should -Be 'apps.status.verificando'
        $r['Selecionavel'] | Should -BeTrue
        $r['Selecionado'] | Should -BeFalse
        $r['Nota'] | Should -Be 'catalogo.wagnardsoft-islc.nota'
        $r['Busca'] | Should -Be 'islc wagnardsoft.islc'
        $r['App'].id | Should -Be 'Wagnardsoft.ISLC'
    }

    It 'a link-only app (EXM) is a site row that cannot be selected' {
        $r = ConvertTo-AkariAppRow -App (Get-TestApp -Id 'exm-free-tweaking-utility' -Nome 'EXM' -Categoria 'ferramentas' -Fonte 'url' -Site 'https://exmtweaks.com')
        $r['Status'] | Should -Be 'site'
        $r['Selecionavel'] | Should -BeFalse
        $r['Site'] | Should -Be 'https://exmtweaks.com'
    }

    It 'shows the versions in the status tooltip' {
        $r = ConvertTo-AkariAppRow -App (Get-TestApp -Id 'Discord.Discord' -Nome 'Discord' -Categoria 'utilitarios')
        Sync-AkariAppRowStatus -Row $r -Status 'atualizacao' -VersaoInstalada '1.0' -VersaoDisponivel '1.1'
        $r['StatusDica'] | Should -Be 'apps.status.versoes|1.0,1.1'
        Sync-AkariAppRowStatus -Row $r -Status 'instalado' -VersaoInstalada '1.1'
        $r['StatusDica'] | Should -Be 'apps.status.versao|1.1'
        Sync-AkariAppRowStatus -Row $r -Status 'disponivel'
        $r['StatusDica'] | Should -BeNullOrEmpty
    }

    It 'lists only the categories present, in the schema order' {
        $list = Get-AkariAppsCategoryList -App @((Get-TestApp -Id 'a.a' -Nome 'A' -Categoria 'midia'), (Get-TestApp -Id 'b.b' -Nome 'B' -Categoria 'navegadores'), (Get-TestApp -Id 'c.c' -Nome 'C' -Categoria 'midia'))
        $list | Should -Be @('navegadores', 'midia')
    }

    Context 'filter' {
        BeforeAll {
            $script:Rows = @(Get-TestCatalog | ForEach-Object { ConvertTo-AkariAppRow -App $_ })
        }
        It 'Todos shows every row' {
            @($script:Rows | Where-Object { Test-AkariAppsRowVisible -Row $_ -Categoria 'todos' -Busca '' }).Count | Should -Be 7
        }
        It 'a category shows only its rows' {
            @($script:Rows | Where-Object { Test-AkariAppsRowVisible -Row $_ -Categoria 'navegadores' -Busca '' } | ForEach-Object { $_['Id'] }) | Should -Be @('Brave.Brave', 'Mozilla.Firefox')
        }
        It 'Ferramentas leaves the link-only apps to the external tools card' {
            @($script:Rows | Where-Object { Test-AkariAppsRowVisible -Row $_ -Categoria 'ferramentas' -Busca '' } | ForEach-Object { $_['Id'] }) | Should -Be @('Wagnardsoft.ISLC')
        }
        It 'searches by name or winget ID' {
            @($script:Rows | Where-Object { Test-AkariAppsRowVisible -Row $_ -Busca 'mozilla' } | ForEach-Object { $_['Id'] }) | Should -Be @('Mozilla.Firefox')
            @($script:Rows | Where-Object { Test-AkariAppsRowVisible -Row $_ -Busca '7-zip' } | ForEach-Object { $_['Id'] }) | Should -Be @('7zip.7zip')
            @($script:Rows | Where-Object { Test-AkariAppsRowVisible -Row $_ -Busca 'nada' }).Count | Should -Be 0
        }
    }

    Context 'counters and actions' {
        BeforeAll {
            $script:Rows = @(Get-TestCatalog | ForEach-Object { ConvertTo-AkariAppRow -App $_ })
            $map = @{}
            foreach ($s in (Get-TestStatus)) { $map[$s.Id.ToLowerInvariant()] = $s.Status }
            foreach ($r in $script:Rows) { if ($r['Status'] -ne 'site') { Sync-AkariAppRowStatus -Row $r -Status $map[$r['Id'].ToLowerInvariant()] } }
            foreach ($id in @('Brave.Brave', 'Mozilla.Firefox', '7zip.7zip', 'Git.Git')) { ($script:Rows | Where-Object { $_['Id'] -eq $id })['Selecionado'] = $true }
        }
        It 'counts selected, to install, installed, updates and unknown' {
            $c = Get-AkariAppsCount -Row $script:Rows
            $c.Selecionados | Should -Be 4
            $c.Instalar | Should -Be 3 -Because 'disponivel and desconhecido (winget skips what is already installed)'
            $c.Instalados | Should -Be 1
            $c.Atualizacoes | Should -Be 1
            $c.Desconhecidos | Should -Be 1
        }
        It 'Install takes the selected apps that are not installed' {
            @(Get-AkariAppsActionList -Row $script:Rows -Action Install | ForEach-Object { $_.id }) | Should -Be @('Mozilla.Firefox', '7zip.7zip', 'Git.Git')
        }
        It 'Uninstall takes the selected installed apps' {
            @(Get-AkariAppsActionList -Row $script:Rows -Action Uninstall | ForEach-Object { $_.id }) | Should -Be @('Brave.Brave')
        }
        It 'Update takes every app with an update, selected or not' {
            @(Get-AkariAppsActionList -Row $script:Rows -Action Update | ForEach-Object { $_.id }) | Should -Be @('Discord.Discord')
        }
    }

    It 'summary <Estado>' -ForEach @(
        @{ Estado = 'ok'; Updates = 2; Expected = 'apps.resumo|apps.resumo.catalogo.n|12,apps.resumo.atualizacoes.n|2' }
        @{ Estado = 'ok'; Updates = 0; Expected = 'apps.resumo|apps.resumo.catalogo.n|12,apps.resumo.semAtualizacoes' }
        @{ Estado = 'verificando'; Updates = 0; Expected = 'apps.resumo|apps.resumo.catalogo.n|12,apps.resumo.verificando' }
        @{ Estado = 'semWinget'; Updates = 0; Expected = 'apps.resumo|apps.resumo.catalogo.n|12,apps.resumo.semWinget' }
        @{ Estado = 'erro'; Updates = 0; Expected = 'apps.resumo|apps.resumo.catalogo.n|12,apps.resumo.erro' }
    ) {
        Format-AkariAppsSummary -Total 12 -Atualizacoes $Updates -Estado $Estado | Should -Be $Expected
    }
}

Describe 'Apps.ps1 page' {
    BeforeEach {
        Reset-AkariShellTestState
        $script:AkariApps = $null
        $null = Initialize-AkariMainWindow
        Mock Invoke-AkariUiLater { & $ScriptBlock }
        Mock Get-AkariManifest { [pscustomobject]@{ Tweaks = @(); Apps = (Get-TestCatalog) } }
        Mock Open-AkariUrl {}
        Mock Start-Process {}
        Mock Show-AkariToast {}
        $script:Root = Initialize-AkariAppsPage
    }

    It 'Initialize builds rows, chips and the external tools from the manifest' {
        $script:Root | Should -BeOfType ([System.Windows.Controls.UserControl])
        $s = Get-AkariAppsState
        $s.Rows.Count | Should -Be 7
        $UI.Apps_Grade.ItemsSource | Should -Be $s.Rows
        @($s.Chips | ForEach-Object { $_['Id'] }) | Should -Be @('todos', 'navegadores', 'dev', 'utilitarios', 'ferramentas')
        $s.Chips[0]['Selecionado'] | Should -BeTrue
        @($s.Externos | ForEach-Object { $_['Tipo'] }) | Should -Be @('winutil', 'site')
        $s.Externos[1]['Url'] | Should -Be 'https://exmtweaks.com'
        $s.Externos[1]['Texto'] | Should -Be 'catalogo.exm-free-tweaking-utility.nota'
    }

    It 'before the check the summary says it is checking and the actions are off' {
        $UI.Apps_Resumo.Text | Should -Be 'apps.resumo|apps.resumo.catalogo.n|7,apps.resumo.verificando'
        $UI.Apps_Instalar.IsEnabled | Should -BeFalse
        $UI.Apps_Desinstalar.IsEnabled | Should -BeFalse
        $UI.Apps_AtualizarTodos.IsEnabled | Should -BeFalse
        $UI.Apps_RodapeContagem.Text | Should -Be '0'
        (Get-TestRow -Id 'Brave.Brave')['Status'] | Should -Be 'verificando'
    }

    It 'Enter checks winget in a non-exclusive job once; the worker only reads' {
        Mock Test-AkariWinget { [pscustomobject]@{ Disponivel = $true; Versao = '1.9.0'; Caminho = 'C:\winget.exe' } }
        Mock Get-AkariAppStatus { Get-TestStatus }
        Enter-AkariAppsPage
        $job = Get-TestJob -Name 'apps-status'
        $job | Should -Not -BeNullOrEmpty
        $job.Exclusive | Should -BeFalse
        @($job.Arguments.Apps).Count | Should -Be 7
        $out = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments $job.Arguments
        Should -Invoke Test-AkariWinget -Times 1 -Exactly
        Should -Invoke Get-AkariAppStatus -Times 1 -Exactly
        $out.Winget.Disponivel | Should -BeTrue
        @($out.Status).Count | Should -Be 7
        Enter-AkariAppsPage
        @($script:StubJobs | Where-Object { $_.Name -eq 'apps-status' }).Count | Should -Be 1
    }

    It 'the status job result fills the rows, the summary and the footer' {
        Enter-AkariAppsPage
        Complete-TestStatus
        (Get-TestRow -Id 'Brave.Brave')['Status'] | Should -Be 'instalado'
        (Get-TestRow -Id 'Discord.Discord')['Status'] | Should -Be 'atualizacao' -Because 'ids match without case'
        (Get-TestRow -Id 'Discord.Discord')['StatusDica'] | Should -Be 'apps.status.versoes|1.0,1.1'
        (Get-TestRow -Id 'Git.Git')['Status'] | Should -Be 'desconhecido'
        (Get-TestRow -Id 'exm-free-tweaking-utility')['Status'] | Should -Be 'site'
        $UI.Apps_Resumo.Text | Should -Be 'apps.resumo|apps.resumo.catalogo.n|7,apps.resumo.erro' -Because 'one app could not be checked'
        $UI.Apps_AtualizarTodos.IsEnabled | Should -BeTrue
        $UI.Apps_Instalar.IsEnabled | Should -BeFalse
        $UI.Apps_SemWinget.Visibility | Should -Be 'Collapsed'
    }

    It 'with every app checked the summary counts the updates' {
        Enter-AkariAppsPage
        $status = @(Get-TestStatus | ForEach-Object { if ($_.Status -eq 'desconhecido') { $_.Status = 'instalado' }; $_ })
        Complete-TestStatus -Status $status
        $UI.Apps_Resumo.Text | Should -Be 'apps.resumo|apps.resumo.catalogo.n|7,apps.resumo.atualizacoes.um|1'
    }

    It 'an app missing from the answer stays "not checked"' {
        Enter-AkariAppsPage
        Complete-TestStatus -Status @(Get-TestStatus | Where-Object { $_.Id -ne 'Brave.Brave' })
        (Get-TestRow -Id 'Brave.Brave')['Status'] | Should -Be 'desconhecido'
    }

    It 'without winget shows the empty state with the App Installer button and no actions' {
        Enter-AkariAppsPage
        Complete-TestStatus -Winget ([pscustomobject]@{ Disponivel = $false; Versao = $null; Caminho = $null }) -Status @()
        $UI.Apps_SemWinget.Visibility | Should -Be 'Visible'
        $UI.Apps_Scroll.Visibility | Should -Be 'Collapsed'
        $UI.Apps_Resumo.Text | Should -Be 'apps.resumo|apps.resumo.catalogo.n|7,apps.resumo.semWinget'
        $UI.Apps_Instalar.IsEnabled | Should -BeFalse
        $UI.Apps_AtualizarTodos.IsEnabled | Should -BeFalse
        Mock Open-AkariAppInstallerStore {}
        $UI.Apps_InstalarWinget.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
        Should -Invoke Open-AkariAppInstallerStore -Times 1 -Exactly
    }

    It 'a failed status job leaves every app "not checked" and the actions off' {
        Enter-AkariAppsPage
        Complete-TestJob -Job (Get-TestJob -Name 'apps-status') -Status 'Failed' -ErrorText 'boom'
        (Get-TestRow -Id 'Brave.Brave')['Status'] | Should -Be 'desconhecido'
        (Get-TestRow -Id 'Brave.Brave')['StatusRotulo'] | Should -Be 'apps.status.desconhecido'
        $UI.Apps_Resumo.Text | Should -Be 'apps.resumo|apps.resumo.catalogo.n|7,apps.resumo.erro'
        $UI.Apps_Instalar.IsEnabled | Should -BeFalse
        $UI.Apps_SemWinget.Visibility | Should -Be 'Collapsed'
        @($script:StubLogCalls | Where-Object { $_.Level -eq 'ERRO' }).Count | Should -Be 1
    }

    It 'a check requested while one runs is queued once' {
        Enter-AkariAppsPage
        Sync-AkariAppsPage
        Sync-AkariAppsPage
        @($script:StubJobs | Where-Object { $_.Name -eq 'apps-status' }).Count | Should -Be 1
        Complete-TestStatus
        @($script:StubJobs | Where-Object { $_.Name -eq 'apps-status' }).Count | Should -Be 2
    }

    It 'Enter checks again after a failed check, but not after a good one' {
        Enter-AkariAppsPage
        Complete-TestJob -Job (Get-TestJob -Name 'apps-status') -Status 'Failed' -ErrorText 'boom'
        Enter-AkariAppsPage
        @($script:StubJobs | Where-Object { $_.Name -eq 'apps-status' }).Count | Should -Be 2
        Complete-TestStatus -Status @(Get-TestStatus | ForEach-Object { if ($_.Status -eq 'desconhecido') { $_.Status = 'instalado' }; $_ })
        Enter-AkariAppsPage
        @($script:StubJobs | Where-Object { $_.Name -eq 'apps-status' }).Count | Should -Be 2
    }

    It 'Enter checks again while winget was missing (App Installer installed meanwhile)' {
        Enter-AkariAppsPage
        Complete-TestStatus -Winget ([pscustomobject]@{ Disponivel = $false; Versao = $null; Caminho = $null }) -Status @()
        $UI.Apps_SemWinget.Visibility | Should -Be 'Visible'
        Enter-AkariAppsPage
        @($script:StubJobs | Where-Object { $_.Name -eq 'apps-status' }).Count | Should -Be 2
        Complete-TestStatus
        $UI.Apps_SemWinget.Visibility | Should -Be 'Collapsed'
        $UI.Apps_AtualizarTodos.IsEnabled | Should -BeTrue
    }

    It 'a failed check after a good one turns the actions off again' {
        Enter-AkariAppsPage
        Complete-TestStatus
        Invoke-AkariAppsCardAction -Action 'selecionar' -Item (Get-TestRow -Id 'Mozilla.Firefox')
        Invoke-AkariAppsCardAction -Action 'selecionar' -Item (Get-TestRow -Id 'Brave.Brave')
        $UI.Apps_Instalar.IsEnabled | Should -BeTrue
        $UI.Apps_Desinstalar.IsEnabled | Should -BeTrue
        Invoke-AkariAppsStatusJob
        Complete-TestJob -Job (Get-TestJob -Name 'apps-status') -Status 'Failed' -ErrorText 'boom'
        (Get-AkariAppsState).Winget | Should -BeNullOrEmpty
        $UI.Apps_Instalar.IsEnabled | Should -BeFalse
        $UI.Apps_Desinstalar.IsEnabled | Should -BeFalse
        $UI.Apps_AtualizarTodos.IsEnabled | Should -BeFalse
        $UI.Apps_SemWinget.Visibility | Should -Be 'Collapsed'
    }

    It 'ignores a late result of another job (e.g. after Restart-AkariUi)' {
        Enter-AkariAppsPage
        $job = Get-TestJob -Name 'apps-status'
        $late = [pscustomobject]@{ Winget = [pscustomobject]@{ Disponivel = $true }; Status = (Get-TestStatus); Erro = $null }
        & $job.OnDone ([pscustomobject]@{ Id = 'outro'; Name = 'apps-status'; Status = 'Completed'; Output = @($late); Error = $null; DurationMs = 1 }) $null
        (Get-TestRow -Id 'Brave.Brave')['Status'] | Should -Be 'verificando'
        (Get-AkariAppsState).StatusJob | Should -Not -BeNullOrEmpty
        Complete-TestStatus
        (Get-TestRow -Id 'Brave.Brave')['Status'] | Should -Be 'instalado'
    }

    Context 'cards' {
        BeforeEach {
            Enter-AkariAppsPage
            Complete-TestStatus
            Invoke-TestLayout
            $script:Cards = @(Find-TestVisual -Root $UI.Apps_Grade -Type ([System.Windows.Controls.Button]) | Where-Object { $_.Uid -eq 'selecionar' })
        }

        It 'a click on the card toggles the selection through the list handler' {
            $script:Cards.Count | Should -Be 7
            $firefox = $script:Cards | Where-Object { $_.DataContext['Id'] -eq 'Mozilla.Firefox' }
            $firefox.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            (Get-TestRow -Id 'Mozilla.Firefox')['Selecionado'] | Should -BeTrue
            $UI.Apps_RodapeContagem.Text | Should -Be '1'
            $UI.Apps_RodapeSelecionados.Text | Should -Be 'apps.rodape.selecionados.um|1'
            $UI.Apps_RodapeResumo.Text | Should -Be 'apps.rodape.resumo|1,0'
            $UI.Apps_Instalar.IsEnabled | Should -BeTrue
            $firefox.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            (Get-TestRow -Id 'Mozilla.Firefox')['Selecionado'] | Should -BeFalse
            $UI.Apps_Instalar.IsEnabled | Should -BeFalse
        }

        It 'tells screen readers whether the card is selected' {
            $firefox = $script:Cards | Where-Object { $_.DataContext['Id'] -eq 'Mozilla.Firefox' }
            $exm = $script:Cards | Where-Object { $_.DataContext['Id'] -eq 'exm-free-tweaking-utility' }
            [System.Windows.Automation.AutomationProperties]::GetItemStatus($firefox) | Should -Be (Get-AkariShellTestString -Key 'apps.card.naoSelecionado')
            [System.Windows.Automation.AutomationProperties]::GetHelpText($firefox) | Should -Be 'apps.status.disponivel'
            [System.Windows.Automation.AutomationProperties]::GetItemStatus($exm) | Should -Be (Get-AkariShellTestString -Key 'apps.card.naoSelecionavel')
            Invoke-AkariAppsCardAction -Action 'selecionar' -Item (Get-TestRow -Id 'Mozilla.Firefox')
            [System.Windows.Automation.AutomationProperties]::GetItemStatus($firefox) | Should -Be (Get-AkariShellTestString -Key 'apps.card.selecionado')
        }

        It 'the link-only card does not select; its button opens the official site' {
            $exm = $script:Cards | Where-Object { $_.DataContext['Id'] -eq 'exm-free-tweaking-utility' }
            $exm.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            (Get-TestRow -Id 'exm-free-tweaking-utility')['Selecionado'] | Should -BeFalse
            $site = @(Find-TestVisual -Root $exm -Type ([System.Windows.Controls.Button]) | Where-Object { $_.Uid -eq 'site' })[0]
            $site.Visibility | Should -Be 'Visible'
            $site.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            Should -Invoke Open-AkariUrl -Times 1 -Exactly -ParameterFilter { $Url -eq 'https://exmtweaks.com' }
            Should -Invoke Start-Process -Times 0 -Exactly
        }

        It 'the category chips filter the grid; Ferramentas shows the external tools card' {
            $chips = @(Find-TestVisual -Root $UI.Apps_Chips -Type ([System.Windows.Controls.RadioButton]) | Where-Object { $_.Uid -eq 'categoria' })
            $chips.Count | Should -Be 5
            $peer = [System.Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement(($chips | Where-Object { $_.DataContext['Id'] -eq 'navegadores' }))
            $peer.GetPattern([System.Windows.Automation.Peers.PatternInterface]::SelectionItem).Select()
            Get-TestVisibleId | Should -Be @('Brave.Brave', 'Mozilla.Firefox')
            $UI.Apps_Externos.Visibility | Should -Be 'Collapsed'
            Select-AkariAppsCategory -Id 'ferramentas'
            Get-TestVisibleId | Should -Be @('Wagnardsoft.ISLC')
            $UI.Apps_Externos.Visibility | Should -Be 'Visible'
            @((Get-AkariAppsState).Chips | Where-Object { $_['Selecionado'] } | ForEach-Object { $_['Id'] }) | Should -Be @('ferramentas')
        }

        It 'the search filters by name or ID after the debounce and shows the empty state' {
            $UI.Apps_Busca.Text = 'VALVE'
            (Get-AkariAppsState).SearchTimer.IsEnabled | Should -BeTrue
            Receive-AkariAppsSearch
            @(Get-TestVisibleId).Count | Should -Be 0
            $UI.Apps_Vazio.Visibility | Should -Be 'Visible'
            $UI.Apps_LimparFiltros.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            $UI.Apps_Busca.Text | Should -Be ''
            @(Get-TestVisibleId).Count | Should -Be 7
            $UI.Apps_Vazio.Visibility | Should -Be 'Collapsed'
            $UI.Apps_Busca.Text = 'git.'
            Receive-AkariAppsSearch
            Get-TestVisibleId | Should -Be @('Git.Git')
        }

        It 'selection survives the category filter' {
            Invoke-AkariAppsCardAction -Action 'selecionar' -Item (Get-TestRow -Id 'Mozilla.Firefox')
            Select-AkariAppsCategory -Id 'dev'
            $UI.Apps_RodapeContagem.Text | Should -Be '1'
        }

        It 'uses 4 columns, 3 when the content area is narrower than 760 px' {
            Sync-AkariAppsLayout
            [int]$UI.Apps_Grade.Tag | Should -Be 4
            Invoke-TestLayout -Width 760
            Sync-AkariAppsLayout
            [int]$UI.Apps_Grade.Tag | Should -Be 3
        }
    }

    Context 'footer actions go through Invoke-AkariAppsFlow' {
        BeforeEach {
            Enter-AkariAppsPage
            Complete-TestStatus
            Mock Invoke-AkariAppsFlow {}
        }

        It 'Instalar selecionados sends the selected apps not installed' {
            foreach ($id in @('Brave.Brave', 'Mozilla.Firefox', '7zip.7zip')) { Invoke-AkariAppsCardAction -Action 'selecionar' -Item (Get-TestRow -Id $id) }
            $UI.Apps_RodapeResumo.Text | Should -Be 'apps.rodape.resumo|2,1'
            $UI.Apps_Instalar.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            Should -Invoke Invoke-AkariAppsFlow -Times 1 -Exactly -ParameterFilter { $Action -eq 'Install' -and (@($Apps | ForEach-Object { $_.id }) -join ',') -eq 'Mozilla.Firefox,7zip.7zip' }
        }

        It 'Atualizar todos sends every app with an update' {
            $UI.Apps_AtualizarTodos.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            Should -Invoke Invoke-AkariAppsFlow -Times 1 -Exactly -ParameterFilter { $Action -eq 'Update' -and (@($Apps | ForEach-Object { $_.id }) -join ',') -eq 'Discord.Discord' }
        }

        It 'Desinstalar sends the selected installed apps' {
            foreach ($id in @('Brave.Brave', 'Discord.Discord', 'Mozilla.Firefox')) { Invoke-AkariAppsCardAction -Action 'selecionar' -Item (Get-TestRow -Id $id) }
            $UI.Apps_Desinstalar.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            Should -Invoke Invoke-AkariAppsFlow -Times 1 -Exactly -ParameterFilter { $Action -eq 'Uninstall' -and (@($Apps | ForEach-Object { $_.id }) -join ',') -eq 'Brave.Brave,Discord.Discord' }
        }

        It 'Desinstalar with no installed app selected only shows a toast' {
            Invoke-AkariAppsCardAction -Action 'selecionar' -Item (Get-TestRow -Id 'Mozilla.Firefox')
            $UI.Apps_Desinstalar.IsEnabled | Should -BeTrue
            Invoke-AkariAppsAction -Action Uninstall
            Should -Invoke Invoke-AkariAppsFlow -Times 0 -Exactly
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'apps.desinstalar.nenhum' }
        }

        It 'Sync after the flow clears the selection and checks again' {
            Invoke-AkariAppsCardAction -Action 'selecionar' -Item (Get-TestRow -Id 'Mozilla.Firefox')
            Sync-AkariAppsPage
            (Get-TestRow -Id 'Mozilla.Firefox')['Selecionado'] | Should -BeFalse
            (Get-TestRow -Id 'Mozilla.Firefox')['Status'] | Should -Be 'verificando'
            @($script:StubJobs | Where-Object { $_.Name -eq 'apps-status' }).Count | Should -Be 2
        }
    }

    It 'the real apps flow runs Invoke-AkariAppBatch in the exclusive job (mocked)' {
        Enter-AkariAppsPage
        Complete-TestStatus
        Mock Invoke-AkariAppBatch { [pscustomobject]@{ Acao = 'Install'; Total = 1; Ok = 0; Pulado = 0; Erro = 0; Simulado = 1; RequerReinicio = 0; Status = 'simulado'; MotivoAborto = $null; Itens = @() } }
        Invoke-AkariAppsCardAction -Action 'selecionar' -Item (Get-TestRow -Id 'Mozilla.Firefox')
        Invoke-AkariAppsAction -Action Install
        $job = Get-TestJob -Name 'apps'
        $job.Exclusive | Should -BeTrue
        $job.Arguments.Action | Should -Be 'Install'
        $null = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments $job.Arguments
        Should -Invoke Invoke-AkariAppBatch -Times 1 -Exactly -ParameterFilter { $Action -eq 'Install' -and @($App)[0].id -eq 'Mozilla.Firefox' }
    }

    Context 'external tools' {
        BeforeEach {
            Mock Get-AkariAppInfo { [pscustomobject]@{ Versao = '5.0.0'; WinUtilUrl = 'https://christitus.com/win' } }
            $script:TestOnConfirm = $null
            Mock Show-AkariMessage { $script:TestOnConfirm = $OnConfirm }
        }

        It 'WinUtil asks first and shows the command' {
            Invoke-AkariAppsExternal -Item (Get-AkariAppsState).Externos[0]
            Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter { $Danger -and $Title -eq 'apps.externos.winutil.confirmar.titulo' -and $Text -match 'apps\.externos\.winutil\.endereco\|https://christitus\.com/win' }
            Should -Invoke Start-Process -Times 0 -Exactly
        }

        It 'the button of the card reaches the list handler' {
            Select-AkariAppsCategory -Id 'ferramentas'
            Invoke-TestLayout
            $buttons = @(Find-TestVisual -Root $UI.Apps_ExternosLista -Type ([System.Windows.Controls.Button]) | Where-Object { $_.Uid -eq 'abrir' })
            $buttons.Count | Should -Be 2
            ($buttons | Where-Object { $_.DataContext['Tipo'] -eq 'site' }).RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            Should -Invoke Open-AkariUrl -Times 1 -Exactly -ParameterFilter { $Url -eq 'https://exmtweaks.com' }
            Should -Invoke Show-AkariMessage -Times 0 -Exactly
        }

        It 'in -DryRun WinUtil never starts and the log line is simulated' {
            $script:StubRuntime.DryRun = $true
            Start-AkariWinUtil
            Should -Invoke Start-Process -Times 0 -Exactly
            @($script:StubLogCalls | Where-Object { $_.Simulado -and $_.Message -eq 'log.msg.winutil|https://christitus.com/win' }).Count | Should -Be 1
        }

        It 'confirmed, it opens an elevated powershell.exe by absolute path (mocked)' {
            Start-AkariWinUtil
            $exe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq $exe -and $Verb -eq 'RunAs' -and ($ArgumentList -join ' ') -match 'irm https://christitus\.com/win \| iex' }
        }

        It 'running the captured OnConfirm starts WinUtil once outside -DryRun, with the toast after it' {
            Invoke-AkariAppsExternal -Item (Get-AkariAppsState).Externos[0]
            $script:TestOnConfirm | Should -Not -BeNullOrEmpty
            & $script:TestOnConfirm
            Should -Invoke Start-Process -Times 1 -Exactly
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'log.msg.winutil|https://christitus.com/win' }
        }

        It 'running the captured OnConfirm in -DryRun starts nothing and shows no toast' {
            $script:StubRuntime.DryRun = $true
            Invoke-AkariAppsExternal -Item (Get-AkariAppsState).Externos[0]
            & $script:TestOnConfirm
            Should -Invoke Start-Process -Times 0 -Exactly
            Should -Invoke Show-AkariToast -Times 0 -Exactly
        }

        It 'a failed Start-Process (UAC refused) logs AVISO and shows no toast' {
            Mock Start-Process { throw 'cancelado pelo usuario' }
            Start-AkariWinUtil
            Should -Invoke Show-AkariToast -Times 0 -Exactly
            @($script:StubLogCalls | Where-Object { $_.Level -eq 'AVISO' }).Count | Should -Be 1
        }

        It 'refuses a WinUtil address that is not https with plain path characters: <Url>' -ForEach @(
            @{ Url = 'http://christitus.com/win' }
            @{ Url = 'https://christitus.com/win;calc' }
            @{ Url = 'https://christitus.com/win"x' }
            @{ Url = 'https://christitus.com/w in' }
        ) {
            $script:TestUrl = $Url
            Mock Get-AkariAppInfo { [pscustomobject]@{ Versao = '5.0.0'; WinUtilUrl = $script:TestUrl } }
            Start-AkariWinUtil
            Should -Invoke Start-Process -Times 0 -Exactly
        }
    }

    It 'cancelling the real WinUtil dialog runs nothing' {
        Mock Get-AkariAppInfo { [pscustomobject]@{ Versao = '5.0.0'; WinUtilUrl = 'https://christitus.com/win' } }
        Invoke-AkariAppsExternal -Item (Get-AkariAppsState).Externos[0]
        (Get-AkariShellState).DialogCurrent | Should -Be 'Message'
        Invoke-AkariMessageAction -Action cancel
        Should -Invoke Start-Process -Times 0 -Exactly
        @($script:StubLogCalls | Where-Object { $_.Message -like 'log.msg.winutil*' }).Count | Should -Be 0
    }
}
