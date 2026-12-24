#Requires -Version 5.1
# Pester 5 - src/ui/pages/Backup.xaml + Backup.ps1 (ARCHITECTURE 10, 12.2, 15, 17, 22.6).
# The core is faked: jobs are recorded by the Invoke-AkariAsync stub, worker bodies run
# against Mocks (Get-AkariBackupSession, Get-AkariRestorePoint, Get-AkariHistory,
# Get-AkariSystemProtection, Remove-AkariRestorePoint), and Start-Process, the flows and the
# Recycle Bin call are Mocked. Nothing creates a restore point, restores, opens rstrui or
# deletes anything outside TestDrive. Dates are built as local DateTime values and the
# expected texts use the same conversion as the code (no time zone dependency).

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    . (Join-Path $script:RepoRoot 'tests\ui\_ShellStubs.ps1')
    $null = Initialize-AkariShellTestHost
    $UI = @{}
    $null = $UI.Count
    . (Join-Path $script:RepoRoot 'src\ui\Shell.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\dialogs\Dialogs.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\Flows.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\pages\Backup.ps1')

    # Core functions the page calls that the shell stubs do not define (contract signatures, 13.4 / 13.6)
    function Get-AkariCulture { [CmdletBinding()] param() return [System.Globalization.CultureInfo]::GetCultureInfo('pt-BR') }
    function Format-AkariNumber { [CmdletBinding()] param([Parameter(Mandatory)][double]$Value, [int]$Decimals = 1) return ('n{0}:{1}' -f $Decimals, $Value.ToString([System.Globalization.CultureInfo]::InvariantCulture)) }
    function Format-AkariBytes { [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Contract name (13.4).')] [CmdletBinding()] param([Parameter(Mandatory)][long]$Bytes) return ('bytes:{0}' -f $Bytes) }
    function Test-AkariTextKey { [CmdletBinding()] param([Parameter(Mandatory)][string]$Key) return ($Key -eq 'nip.akari-v2.nome') }
    function Get-AkariRestorePoint { [CmdletBinding()] param() }
    function Get-AkariHistory { [CmdletBinding()] param([int]$Last) $null = $Last }
    function Move-AkariItemToRecycleBin { [CmdletBinding(SupportsShouldProcess)] param([Parameter(Mandatory)][string]$Path) if ($PSCmdlet.ShouldProcess($Path)) { throw 'Move-AkariItemToRecycleBin must be Mocked' } }
    function Remove-AkariRestorePoint { [CmdletBinding(SupportsShouldProcess)] param([Parameter(Mandatory)][int]$Sequencia) if ($PSCmdlet.ShouldProcess([string]$Sequencia)) { return $true } }

    $script:Today = [datetime]::new(2026, 12, 15)
    $script:Akari = 'Akari ' + [char]0x00B7 + ' '
    function Get-TestSession {
        param([string]$Id, [datetime]$Data, [string]$Tipo = 'aplicacao', [string]$Preset, [int]$QtdItens = 3, [int]$QtdValores = 4, [int]$QtdChaves = 0,
            [string[]]$Chaves = @(), [long]$TamanhoBytes = 1024, [string]$Perfil)
        [pscustomobject]@{
            Id = $Id; Data = $Data; Tipo = $Tipo; Preset = $Preset; Origem = 'tweaks'; QtdItens = $QtdItens; QtdValores = $QtdValores; QtdChaves = $QtdChaves
            Chaves = $Chaves; TamanhoBytes = $TamanhoBytes; Caminho = ('C:\ProgramData\Akari\backups\' + $Id); PontoRestauracao = $null; Perfil = $Perfil
        }
    }
    function Get-TestPoint {
        param([int]$Sequencia, [datetime]$Data, [string]$Descricao, [bool]$Akari = $true)
        [pscustomobject]@{ Sequencia = $Sequencia; Descricao = $Descricao; Data = $Data; CriadoPeloAkari = $Akari }
    }
    function Get-TestData {
        param([bool]$Admin = $true, [string]$Erro)
        [pscustomobject]@{
            Sessoes   = @(
                (Get-TestSession -Id '2026-12-15_1042' -Data $script:Today.AddHours(10).AddMinutes(42).AddSeconds(30) -QtdChaves 9 -Chaves @('Power', 'SystemProfile', 'GameConfigStore', 'Dwm')),
                (Get-TestSession -Id '2026-12-13_2110' -Data $script:Today.AddDays(-2).AddHours(21).AddMinutes(10).AddSeconds(40) -Preset 'gamer' -QtdChaves 31 -Chaves @('Power')),
                (Get-TestSession -Id '2026-12-08_1903' -Data $script:Today.AddDays(-7).AddHours(19).AddMinutes(3) -Tipo 'manual' -QtdItens 0 -QtdChaves 1 -Chaves @('HKCU'))
            )
            Pontos    = @(
                (Get-TestPoint -Sequencia 11 -Data $script:Today.AddDays(-2).AddHours(21).AddMinutes(10).AddSeconds(5) -Descricao ($script:Akari + 'antes de aplicar 64 itens')),
                (Get-TestPoint -Sequencia 12 -Data $script:Today.AddHours(10).AddMinutes(42).AddSeconds(5) -Descricao ($script:Akari + 'antes de aplicar 12 itens'))
            )
            Historico = @(
                [pscustomobject]@{ Acao = 'aplicar'; Preset = 'gamer'; Itens = 64; Ok = 64; Reinicio = 1; Sessao = '2026-12-13_2110'; Sequencia = 11 },
                [pscustomobject]@{ Acao = 'aplicar'; Preset = $null; Itens = 12; Ok = 12; Reinicio = 0; Sessao = '2026-12-15_1042'; Sequencia = 12 }
            )
            Protecao  = [pscustomobject]@{ Drive = 'C:'; Habilitada = $true; UsadoGB = 4.2; MaximoGB = 10.0; Percentual = 42 }
            Admin     = $Admin
            Erro      = $Erro
            Backups   = (Join-Path $env:ProgramData 'Akari\backups')
        }
    }
    function Get-TestJob {
        param([string]$Name)
        @($script:StubJobs | Where-Object { $_.Name -eq $Name }) | Select-Object -Last 1
    }
    function Complete-TestJob {
        param([object]$Job, [string]$Status = 'Completed', [object[]]$Output = @(), [string]$ErrorText)
        & $Job.OnDone ([pscustomobject]@{ Id = $Job.Handle.Id; Name = $Job.Name; Status = $Status; Output = $Output; Error = $ErrorText; DurationMs = 1 }) $Job.Handle
    }
    function Complete-TestData {
        param([object]$Data = (Get-TestData))
        Complete-TestJob -Job (Get-TestJob -Name 'backup-dados') -Output @($Data)
        (Get-AkariBackupState).Today = $script:Today
        Sync-AkariBackupView
    }
    function Get-TestEntry {
        param([string]$Id)
        @((Get-AkariBackupState).Entries | Where-Object { $_['Id'] -eq $Id })[0]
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
    function Invoke-TestClick {
        param([System.Windows.UIElement]$Element)
        $Element.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
    }
    $script:BackupXaml = Join-Path $script:RepoRoot 'src\ui\pages\Backup.xaml'
    $script:BackupPs1 = Join-Path $script:RepoRoot 'src\ui\pages\Backup.ps1'
}

Describe 'Backup.xaml' {
    BeforeAll {
        $script:XamlText = [System.IO.File]::ReadAllText($script:BackupXaml, [System.Text.Encoding]::UTF8)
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

    It 'every global name uses the Backup_ prefix and data templates have no names' {
        $names = Get-AkariXamlGlobalName -Xml ([xml]$script:XamlText)
        $names.Count | Should -BeGreaterThan 20
        @($names | Where-Object { $_ -notmatch '^Backup_[A-Za-z0-9]+$' }) | Should -BeNullOrEmpty
        $all = @(([xml]$script:XamlText).SelectNodes('//*[local-name()="DataTemplate"]//@*[local-name()="Name"]') | ForEach-Object { $_.Value })
        $all | Should -BeNullOrEmpty -Because 'DataTemplate elements have no x:Name (22.6)'
    }

    It 'the row actions are declared by Uid (restaurar, excluir, expandir)' {
        foreach ($uid in @('restaurar', 'excluir', 'expandir')) { $script:XamlText | Should -Match ('Uid="{0}"' -f $uid) }
    }

    It 'every DynamicResource exists (brushes in the theme, texts in pt-BR and en)' {
        $app = [System.Windows.Application]::Current
        $keys = @([regex]::Matches($script:XamlText, '\{DynamicResource ([^}\s]+)\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $keys.Count | Should -BeGreaterThan 15
        foreach ($k in $keys) {
            if ($k -like 'B.*') { $app.Resources.Contains($k) -or $null -ne $app.TryFindResource($k) | Should -BeTrue -Because $k; continue }
            $script:Strings['pt-BR'] | Should -Contain $k
            $script:Strings['en'] | Should -Contain $k
        }
    }

    It 'every literal Get-AkariText key of Backup.ps1 exists in pt-BR and en' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:BackupPs1, [ref]$null, [ref]$null)
        $calls = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Get-AkariText' }, $true)
        $keys = New-Object System.Collections.Generic.List[string]
        foreach ($c in $calls) {
            $e = $c.CommandElements
            for ($i = 1; $i -lt $e.Count - 1; $i++) {
                if ($e[$i] -is [System.Management.Automation.Language.CommandParameterAst] -and $e[$i].ParameterName -eq 'Key' -and $e[$i + 1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $keys.Add($e[$i + 1].Value) }
            }
        }
        $keys.Count | Should -BeGreaterThan 30
        foreach ($k in ($keys | Sort-Object -Unique)) {
            foreach ($lang in @('pt-BR', 'en')) {
                ($script:Strings[$lang] -contains $k -or ($script:Strings[$lang] -contains ($k + '.n') -and $script:Strings[$lang] -contains ($k + '.um'))) | Should -BeTrue -Because "$k ($lang)"
            }
        }
    }

    It 'uses only ASCII in the controller and never calls the system changes directly' {
        $text = [System.IO.File]::ReadAllText($script:BackupPs1, [System.Text.Encoding]::UTF8)
        ($text.ToCharArray() | Where-Object { [int]$_ -gt 127 -and [int]$_ -ne 0xFEFF }) | Should -BeNullOrEmpty
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:BackupPs1, [ref]$null, [ref]$null)
        $commands = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ } | Sort-Object -Unique)
        foreach ($forbidden in @('Restore-Computer', 'Checkpoint-Computer', 'New-AkariRestorePoint', 'Restore-AkariBackupSession', 'New-AkariManualRegistryBackup',
                'Get-AkariUndoAllCandidate', 'Remove-AkariBackupSession', 'Remove-Item', 'Enable-ComputerRestore', 'Enable-AkariSystemProtection', 'Invoke-AkariTweakBatch')) {
            $commands | Should -Not -Contain $forbidden -Because $forbidden
        }
        $text | Should -Not -Match 'Directory\]::Delete'
        $text | Should -Match "Join-Path \(\[Environment\]::SystemDirectory\) 'rstrui\.exe'"
        $text | Should -Match "Join-Path \(\[Environment\]::SystemDirectory\) 'SystemPropertiesProtection\.exe'"
        $text | Should -Not -Match 'SystemRoot'
    }
}

Describe 'Backup.ps1 helpers' {
    It 'preset names come from the i18n; other values stay' {
        Get-AkariBackupPresetName -Preset 'gamer' | Should -Be 'preset.gamer.nome'
        Get-AkariBackupPresetName -Preset 'outro' | Should -Be 'outro'
        Get-AkariBackupPresetName -Preset $null | Should -Be ''
    }

    It 'indexes the history by session id and restore point sequence' {
        $index = Get-AkariBackupHistoryIndex -History @(
            [pscustomobject]@{ Acao = 'aplicar'; Sessao = 'a'; Sequencia = 3 },
            [pscustomobject]@{ Acao = 'desfazer'; Sessao = $null; Sequencia = 4 },
            [pscustomobject]@{ Acao = 'restaurar'; Sessao = 'a'; Sequencia = $null },
            $null)
        $index.Sessoes['a'].Acao | Should -Be 'restaurar' -Because 'the newest entry wins'
        $index.Pontos['3'].Acao | Should -Be 'aplicar'
        $index.Pontos['4'].Acao | Should -Be 'desfazer'
        $index.Pontos.Count | Should -Be 2
    }

    It 'shows the backups folder with %ProgramData% when it is under it' {
        Format-AkariBackupFolder -Path 'C:\ProgramData\Akari\backups' -ProgramData 'C:\ProgramData' | Should -Be '%ProgramData%\Akari\backups'
        Format-AkariBackupFolder -Path 'c:\programdata\Akari\backups' -ProgramData 'C:\ProgramData\' | Should -Be '%ProgramData%\Akari\backups'
        Format-AkariBackupFolder -Path 'D:\dev\akari\backups' -ProgramData 'C:\ProgramData' | Should -Be 'D:\dev\akari\backups'
        Format-AkariBackupFolder -Path 'C:\ProgramDataX\backups' -ProgramData 'C:\ProgramData' | Should -Be 'C:\ProgramDataX\backups'
        Format-AkariBackupFolder -Path '' | Should -Be ''
    }

    It 'point title without history: Akari prefix removed and capitalized, Windows text as it is' {
        Get-AkariBackupPointTitle -Descricao ($script:Akari + 'ponto manual') | Should -BeExactly 'Ponto manual'
        Get-AkariBackupPointTitle -Descricao 'Windows Update' | Should -BeExactly 'Windows Update'
        Get-AkariBackupPointTitle -Descricao '' | Should -Be 'backup.tipo.ponto'
    }

    Context 'restore point entries' {
        It 'a preset apply shows the preset, the items applied and the restarts' {
            $h = [pscustomobject]@{ Acao = 'aplicar'; Preset = 'gamer'; Itens = 64; Ok = 63; Reinicio = 2; Sessao = $null; Sequencia = 11 }
            $e = ConvertTo-AkariBackupPointEntry -Point (Get-TestPoint -Sequencia 11 -Data $script:Today.AddHours(21) -Descricao 'x') -History $h
            $e['Id'] | Should -Be 'ponto-11'
            $e['Tipo'] | Should -Be 'ponto'
            $e['TipoRotulo'] | Should -Be 'backup.tipo.ponto'
            $e['Titulo'] | Should -Be 'backup.entrada.preset|preset.gamer.nome'
            $e['Meta'] | Should -Be 'backup.meta.aplicados.n|63comum.separadorbackup.meta.reinicios.n|2'
            $e['Destaque'] | Should -BeTrue
            $e['Restauravel'] | Should -BeTrue
            $e['Removivel'] | Should -BeTrue
            $e['Sequencia'] | Should -Be 11
            $e['Hora'] | Should -Be ('hora:{0:yyyyMMddHHmm}' -f $script:Today.AddHours(21))
            $e['Expandido'] | Should -BeFalse
            $e['Detalhe'] | Should -Be 'backup.detalhe.ponto|x,11'
        }

        It 'a preset apply without restarts omits the restart part' {
            $h = [pscustomobject]@{ Acao = 'aplicar'; Preset = 'seguro'; Itens = 1; Ok = 1; Reinicio = 0 }
            (ConvertTo-AkariBackupPointEntry -Point (Get-TestPoint -Sequencia 1 -Data $script:Today -Descricao 'x') -History $h)['Meta'] | Should -Be 'backup.meta.aplicados.um|1'
        }

        It 'apply / undo / restore without preset: "<Expected>"' -ForEach @(
            @{ Acao = 'aplicar'; Expected = 'backup.entrada.aplicacao.n|12' }
            @{ Acao = 'desfazer'; Expected = 'backup.entrada.desfazer.n|12' }
            @{ Acao = 'restaurar'; Expected = 'backup.entrada.restauracao' }
        ) {
            $h = [pscustomobject]@{ Acao = $Acao; Preset = $null; Itens = 12; Ok = 12; Reinicio = 0 }
            $e = ConvertTo-AkariBackupPointEntry -Point (Get-TestPoint -Sequencia 5 -Data $script:Today -Descricao 'x') -History $h
            $e['Titulo'] | Should -Be $Expected
            $e['Meta'] | Should -Be 'backup.meta.automatico'
            $e['Removivel'] | Should -BeTrue
        }

        It 'a point linked to the history but not marked as Akari by Windows is not deletable nor named by the history' {
            $h = [pscustomobject]@{ Acao = 'aplicar'; Preset = 'gamer'; Itens = 12; Ok = 12; Reinicio = 0 }
            $e = ConvertTo-AkariBackupPointEntry -Point (Get-TestPoint -Sequencia 5 -Data $script:Today -Descricao 'Windows Update' -Akari $false) -History $h
            $e['Removivel'] | Should -BeFalse
            $e['ExcluirDica'] | Should -Be 'backup.excluir.soAkari'
            $e['Titulo'] | Should -Be 'Windows Update'
            $e['Meta'] | Should -Be 'backup.meta.externo'
        }

        It 'an Akari point without history keeps its description and can be deleted' {
            $e = ConvertTo-AkariBackupPointEntry -Point (Get-TestPoint -Sequencia 7 -Data $script:Today -Descricao ($script:Akari + 'ponto manual')) -History $null
            $e['Titulo'] | Should -BeExactly 'Ponto manual'
            $e['Meta'] | Should -Be 'backup.meta.akari'
            $e['Removivel'] | Should -BeTrue
            $e['ExcluirDica'] | Should -Be 'backup.excluir'
        }

        It 'a Windows point can be restored but not deleted here' {
            $e = ConvertTo-AkariBackupPointEntry -Point (Get-TestPoint -Sequencia 8 -Data $script:Today -Descricao 'Windows Update' -Akari $false) -History $null
            $e['Titulo'] | Should -Be 'Windows Update'
            $e['Meta'] | Should -Be 'backup.meta.externo'
            $e['Restauravel'] | Should -BeTrue
            $e['Removivel'] | Should -BeFalse
            $e['ExcluirDica'] | Should -Be 'backup.excluir.soAkari'
        }
    }

    Context 'session entries' {
        It 'an apply session: key count, the first 3 keys with an ellipsis and the size' {
            $s = Get-TestSession -Id '2026-12-15_1042' -Data $script:Today.AddHours(10) -QtdChaves 9 -Chaves @('Power', 'SystemProfile', 'GameConfigStore', 'Dwm') -TamanhoBytes 319488
            $e = ConvertTo-AkariBackupSessionEntry -Session $s
            $e['Id'] | Should -Be 'sessao-2026-12-15_1042'
            $e['Tipo'] | Should -Be 'registro'
            $e['TipoRotulo'] | Should -Be 'backup.tipo.registro'
            $e['Titulo'] | Should -Be 'backup.entrada.chaves.n|9'
            $e['Meta'] | Should -Be (('Power, SystemProfile, GameConfigStore' + [char]0x2026) + 'comum.separador' + 'bytes:319488')
            $e['Destaque'] | Should -BeFalse
            $e['SessaoId'] | Should -Be '2026-12-15_1042'
            $e['Removivel'] | Should -BeTrue
            $e['Detalhe'] | Should -Be (@('backup.detalhe.chaves|Power, SystemProfile, GameConfigStore, Dwm', 'backup.detalhe.valores.n|4', 'backup.detalhe.pasta|C:\ProgramData\Akari\backups\2026-12-15_1042') -join [Environment]::NewLine)
        }

        It 'without .reg exports the title counts the keys of the saved values' {
            $s = Get-TestSession -Id '2026-12-15_1042' -Data $script:Today -QtdChaves 0 -Chaves @('Power', 'Dwm')
            $e = ConvertTo-AkariBackupSessionEntry -Session $s
            $e['Titulo'] | Should -Be 'backup.entrada.chaves.n|2'
            $e['Meta'] | Should -Be 'Power, Dwmcomum.separadorbytes:1024'
        }

        It 'only services saved: "Antes de aplicar N tweaks"' {
            $s = Get-TestSession -Id '2026-12-15_1042' -Data $script:Today -QtdItens 1 -QtdValores 1 -Chaves @()
            $e = ConvertTo-AkariBackupSessionEntry -Session $s
            $e['Titulo'] | Should -Be 'backup.entrada.aplicacao.um|1'
            $e['Meta'] | Should -Be 'bytes:1024'
        }

        It 'a preset session shows the preset in the meta' {
            $s = Get-TestSession -Id '2026-12-13_2110' -Data $script:Today -Preset 'gamer' -QtdChaves 31 -Chaves @('Power')
            (ConvertTo-AkariBackupSessionEntry -Session $s)['Meta'] | Should -Be 'backup.entrada.preset|preset.gamer.nomecomum.separadorbytes:1024'
        }

        It 'session type <Tipo>: <Expected>' -ForEach @(
            @{ Tipo = 'desfazer'; Perfil = $null; Expected = 'backup.entrada.desfazer.n|3'; Kind = 'registro' }
            @{ Tipo = 'restauracao'; Perfil = $null; Expected = 'backup.entrada.restauracao'; Kind = 'registro' }
            @{ Tipo = 'manual'; Perfil = $null; Expected = 'backup.entrada.manual'; Kind = 'registro' }
            @{ Tipo = 'gpu'; Perfil = 'akari-v2'; Expected = 'backup.entrada.gpu|nip.akari-v2.nome'; Kind = 'gpu' }
            @{ Tipo = 'gpu'; Perfil = 'meu perfil.nip'; Expected = 'backup.entrada.gpu|meu perfil.nip'; Kind = 'gpu' }
            @{ Tipo = 'gpu'; Perfil = $null; Expected = 'backup.tipo.gpu'; Kind = 'gpu' }
        ) {
            $s = Get-TestSession -Id '2026-12-15_1042' -Data $script:Today -Tipo $Tipo -Perfil $Perfil
            $e = ConvertTo-AkariBackupSessionEntry -Session $s
            $e['Titulo'] | Should -Be $Expected
            $e['Tipo'] | Should -Be $Kind
        }
    }

    It 'the entry list is newest first, the point before the session of the same minute, dateless items skipped' {
        $data = Get-TestData
        $data.Pontos += [pscustomobject]@{ Sequencia = 99; Descricao = 'sem data'; Data = $null; CriadoPeloAkari = $false }
        $list = ConvertTo-AkariBackupEntryList -Data $data
        @($list | ForEach-Object { $_['Id'] }) | Should -Be @('ponto-12', 'sessao-2026-12-15_1042', 'ponto-11', 'sessao-2026-12-13_2110', 'sessao-2026-12-08_1903')
        ($list | Where-Object { $_['Id'] -eq 'ponto-12' })['Titulo'] | Should -Be 'backup.entrada.aplicacao.n|12' -Because 'named by the history entry of the point'
        $empty = ConvertTo-AkariBackupEntryList -Data $null
        $empty.Count | Should -Be 0
    }

    It 'filter <Filtro>' -ForEach @(
        @{ Filtro = 'tudo'; Expected = 'ponto,registro,gpu' }
        @{ Filtro = 'pontos'; Expected = 'ponto' }
        @{ Filtro = 'registro'; Expected = 'registro,gpu' }
    ) {
        $rows = @('ponto', 'registro', 'gpu') | ForEach-Object { ConvertTo-AkariBindableItem -Property @{ Tipo = $_ } }
        (@($rows | Where-Object { Test-AkariBackupEntryVisible -Entry $_ -Filtro $Filtro } | ForEach-Object { $_['Tipo'] }) -join ',') | Should -Be $Expected
    }

    It 'day labels: HOJE, ONTEM, then the formatted day in upper case' {
        Get-AkariBackupDayLabel -Date $script:Today.AddHours(10) -Today $script:Today | Should -BeExactly 'TEMPO.HOJE'
        Get-AkariBackupDayLabel -Date $script:Today.AddDays(-1).AddHours(23) -Today $script:Today | Should -BeExactly 'TEMPO.ONTEM'
        Get-AkariBackupDayLabel -Date $script:Today.AddDays(-2).AddHours(21) -Today $script:Today | Should -BeExactly ('DIA:{0:yyyyMMddHHmm}' -f $script:Today.AddDays(-2))
    }

    It 'groups the visible entries by day' {
        $list = ConvertTo-AkariBackupEntryList -Data (Get-TestData)
        $groups = Get-AkariBackupGroupList -Entry $list -Filtro 'tudo' -Today $script:Today
        $groups.Count | Should -Be 3
        @($groups | ForEach-Object { $_['Itens'].Count }) | Should -Be @(2, 2, 1)
        $groups[0]['DiaRotulo'] | Should -Be 'TEMPO.HOJE'
        $groups[0]['Dia'] | Should -Be $script:Today
        $points = Get-AkariBackupGroupList -Entry $list -Filtro 'pontos' -Today $script:Today
        @($points | ForEach-Object { $_['Itens'].Count }) | Should -Be @(1, 1)
        (Get-AkariBackupGroupList -Entry @() -Filtro 'registro').Count | Should -Be 0
    }

    Context 'reserved space card' {
        It 'not read yet: loading' {
            (Get-AkariBackupProtectionView -Protection $null).Estado | Should -Be 'carregando'
        }
        It 'usage: label, used, total and percent' {
            $v = Get-AkariBackupProtectionView -Protection ([pscustomobject]@{ Drive = 'C:'; Habilitada = $true; UsadoGB = 4.2; MaximoGB = 10.0; Percentual = 42 })
            $v.Estado | Should -Be 'espaco'
            $v.Rotulo | Should -Be 'backup.espaco.rotulo|C:'
            $v.Usado | Should -Be 'n1:4.2'
            $v.De | Should -Be 'backup.espaco.de|n0:10'
            $v.Percentual | Should -Be 42
            (Get-AkariBackupProtectionView -Protection ([pscustomobject]@{ Drive = 'C:'; Habilitada = $true; UsadoGB = 1.0; MaximoGB = 12.5; Percentual = $null })).De | Should -Be 'backup.espaco.de|n1:12.5'
            (Get-AkariBackupProtectionView -Protection ([pscustomobject]@{ Drive = 'C:'; Habilitada = $true; UsadoGB = 1.0; MaximoGB = 4.0; Percentual = $null })).Percentual | Should -Be 25
        }
        It 'protection off' {
            $v = Get-AkariBackupProtectionView -Protection ([pscustomobject]@{ Drive = 'D:'; Habilitada = $false; UsadoGB = $null; MaximoGB = $null; Percentual = $null })
            $v.Estado | Should -Be 'desligada'
            $v.Texto | Should -Be 'backup.espaco.desligada|D:'
        }
        It 'unreadable usage, with the admin hint when not elevated' {
            $p = [pscustomobject]@{ Drive = 'C:'; Habilitada = $null; UsadoGB = $null; MaximoGB = $null; Percentual = $null }
            (Get-AkariBackupProtectionView -Protection $p -Admin $true).Texto | Should -Be 'backup.espaco.semLeitura|C:'
            $v = Get-AkariBackupProtectionView -Protection $p -Admin $false
            $v.Estado | Should -Be 'semLeitura'
            $v.Texto | Should -Be 'backup.espaco.semLeitura|C: backup.espaco.semAdmin'
        }
    }

    Context 'session folder check' {
        BeforeEach {
            $script:Backups = Join-Path $TestDrive ('backups-' + [guid]::NewGuid().ToString('N'))
            $script:Session = Join-Path $script:Backups '2026-12-15_1042'
            [void][System.IO.Directory]::CreateDirectory($script:Session)
            [System.IO.File]::WriteAllText((Join-Path $script:Session 'session.json'), '{}')
        }
        It 'accepts a session folder right inside the backups folder' {
            Test-AkariBackupSessionFolder -Path $script:Session -BackupRoot $script:Backups | Should -BeTrue
            Test-AkariBackupSessionFolder -Path ($script:Session + '\') -BackupRoot ($script:Backups + '\') | Should -BeTrue
        }
        It 'refuses <Case>' -ForEach @(
            @{ Case = 'the backups folder itself'; Rel = '' }
            @{ Case = 'a path that climbs out'; Rel = '2026-12-15_1042\..\..\outra\2026-12-15_1042' }
            @{ Case = 'a nested folder'; Rel = '2026-12-15_1042\2026-12-15_1043' }
            @{ Case = 'a name that is not a session id'; Rel = 'fotos' }
            @{ Case = 'a missing folder'; Rel = '2026-12-16_0000' }
        ) {
            $target = $script:Backups
            if ($Rel) { $target = Join-Path $script:Backups $Rel }
            if ($Rel -eq 'fotos' -or $Rel -like '*\2026-12-15_1043' -or $Rel -like '*outra*') {
                [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetFullPath($target))
                [System.IO.File]::WriteAllText((Join-Path ([System.IO.Path]::GetFullPath($target)) 'session.json'), '{}')
            }
            Test-AkariBackupSessionFolder -Path $target -BackupRoot $script:Backups | Should -BeFalse
        }
        It 'refuses a folder without session.json and empty arguments' {
            Remove-Item -LiteralPath (Join-Path $script:Session 'session.json')
            Test-AkariBackupSessionFolder -Path $script:Session -BackupRoot $script:Backups | Should -BeFalse
            Test-AkariBackupSessionFolder -Path '' -BackupRoot $script:Backups | Should -BeFalse
            Test-AkariBackupSessionFolder -Path $script:Session -BackupRoot '' | Should -BeFalse
        }
        It 'refuses a sibling folder whose name starts like the backups folder' {
            $sibling = Join-Path ($script:Backups + 'x') '2026-12-15_1042'
            [void][System.IO.Directory]::CreateDirectory($sibling)
            [System.IO.File]::WriteAllText((Join-Path $sibling 'session.json'), '{}')
            Test-AkariBackupSessionFolder -Path $sibling -BackupRoot $script:Backups | Should -BeFalse
        }

        Context 'links (junctions only inside TestDrive)' {
            BeforeEach {
                $script:Target = Join-Path $TestDrive ('alvo-' + [guid]::NewGuid().ToString('N'))
                [void][System.IO.Directory]::CreateDirectory($script:Target)
                [System.IO.File]::WriteAllText((Join-Path $script:Target 'session.json'), '{}')
            }
            It 'refuses a session folder that is a junction' {
                $link = Join-Path $script:Backups '2026-12-15_1043'
                $null = New-Item -ItemType Junction -Path $link -Value $script:Target
                Test-AkariBackupSessionFolder -Path $link -BackupRoot $script:Backups | Should -BeFalse
            }
            It 'refuses when the backups folder is a junction' {
                $link = Join-Path $TestDrive ('bk-link-' + [guid]::NewGuid().ToString('N'))
                $null = New-Item -ItemType Junction -Path $link -Value $script:Backups
                Test-AkariBackupSessionFolder -Path (Join-Path $link '2026-12-15_1042') -BackupRoot $link | Should -BeFalse
            }
            It 'refuses when the data folder is a junction, accepts the real one' {
                $link = Join-Path $TestDrive ('data-link-' + [guid]::NewGuid().ToString('N'))
                $null = New-Item -ItemType Junction -Path $link -Value $script:Target
                Test-AkariBackupSessionFolder -Path $script:Session -BackupRoot $script:Backups -DataRoot $link | Should -BeFalse
                Test-AkariBackupSessionFolder -Path $script:Session -BackupRoot $script:Backups -DataRoot $TestDrive | Should -BeTrue
                Test-AkariBackupSessionFolder -Path $script:Session -BackupRoot $script:Backups -DataRoot (Join-Path $TestDrive 'nao-existe') | Should -BeFalse
            }
        }
    }

    Context 'moving a session to the Recycle Bin' {
        BeforeEach {
            Reset-AkariShellTestState
            $script:Backups = Join-Path $TestDrive ('rb-' + [guid]::NewGuid().ToString('N'))
            $script:Session = Join-Path $script:Backups '2026-12-15_1042'
            [void][System.IO.Directory]::CreateDirectory($script:Session)
            [System.IO.File]::WriteAllText((Join-Path $script:Session 'session.json'), '{}')
            Mock Get-AkariPath { $script:Backups } -ParameterFilter { $Name -eq 'Backups' }
            Mock Get-AkariPath { [string]$TestDrive } -ParameterFilter { $Name -eq 'DataRoot' }
            Mock Move-AkariItemToRecycleBin { [pscustomobject]@{ Status = 'ok'; Codigo = 0; Erro = $null } }
        }
        It 'moves the folder through the core function (mocked) and logs it' {
            Remove-AkariBackupSessionFolder -SessionId '2026-12-15_1042' -Confirm:$false | Should -Be 'ok'
            Should -Invoke Move-AkariItemToRecycleBin -Times 1 -Exactly -ParameterFilter { $Path -eq $script:Session }
            @($script:StubLogCalls | Where-Object { $_.Message -eq 'log.msg.backup.lixeira|2026-12-15_1042' -and -not $_.Simulado }).Count | Should -Be 1
        }
        It 'Windows asked to delete for good and the user cancelled: nothing deleted, said honestly' {
            Mock Move-AkariItemToRecycleBin { [pscustomobject]@{ Status = 'cancelado'; Codigo = 1223; Erro = $null } }
            Remove-AkariBackupSessionFolder -SessionId '2026-12-15_1042' -Confirm:$false | Should -Be 'cancelado'
            @($script:StubLogCalls | Where-Object { $_.Message -eq 'log.msg.backup.lixeiraCancelada|2026-12-15_1042' }).Count | Should -Be 1
            @($script:StubLogCalls | Where-Object { $_.Message -eq 'log.msg.backup.lixeira|2026-12-15_1042' }).Count | Should -Be 0
        }
        It 'in -DryRun nothing moves and the log line is simulated' {
            $script:StubRuntime.DryRun = $true
            Remove-AkariBackupSessionFolder -SessionId '2026-12-15_1042' -Confirm:$false | Should -Be 'simulado'
            Should -Invoke Move-AkariItemToRecycleBin -Times 0 -Exactly
            @($script:StubLogCalls | Where-Object { $_.Simulado -and $_.Message -eq 'log.msg.backup.lixeira|2026-12-15_1042' }).Count | Should -Be 1
            [System.IO.Directory]::Exists($script:Session) | Should -BeTrue
        }
        It '-WhatIf moves nothing' {
            Remove-AkariBackupSessionFolder -SessionId '2026-12-15_1042' -WhatIf | Should -Be 'simulado'
            Should -Invoke Move-AkariItemToRecycleBin -Times 0 -Exactly
        }
        It 'a folder already gone is reported as such' {
            Remove-AkariBackupSessionFolder -SessionId '2026-12-16_0000' -Confirm:$false | Should -Be 'ausente'
            Should -Invoke Move-AkariItemToRecycleBin -Times 0 -Exactly
        }
        It 'a folder that is not a session is refused with AVISO' {
            Remove-Item -LiteralPath (Join-Path $script:Session 'session.json')
            Remove-AkariBackupSessionFolder -SessionId '2026-12-15_1042' -Confirm:$false | Should -Be 'recusado'
            Should -Invoke Move-AkariItemToRecycleBin -Times 0 -Exactly
            @($script:StubLogCalls | Where-Object { $_.Level -eq 'AVISO' -and $_.Message -like 'log.msg.backup.foraDaPasta*' }).Count | Should -Be 1
        }
        It 'a session folder that is a junction is refused' {
            $target = Join-Path $TestDrive ('alvo-' + [guid]::NewGuid().ToString('N'))
            [void][System.IO.Directory]::CreateDirectory($target)
            [System.IO.File]::WriteAllText((Join-Path $target 'session.json'), '{}')
            $null = New-Item -ItemType Junction -Path (Join-Path $script:Backups '2026-12-15_1043') -Value $target
            Remove-AkariBackupSessionFolder -SessionId '2026-12-15_1043' -Confirm:$false | Should -Be 'recusado'
            Should -Invoke Move-AkariItemToRecycleBin -Times 0 -Exactly
        }
        It 'a data folder that is a junction is refused' {
            $link = Join-Path $TestDrive ('data-link-' + [guid]::NewGuid().ToString('N'))
            $null = New-Item -ItemType Junction -Path $link -Value $script:Backups
            $script:Link = $link
            Mock Get-AkariPath { $script:Link } -ParameterFilter { $Name -eq 'DataRoot' }
            Remove-AkariBackupSessionFolder -SessionId '2026-12-15_1042' -Confirm:$false | Should -Be 'recusado'
            Should -Invoke Move-AkariItemToRecycleBin -Times 0 -Exactly
        }
        It 'an invalid id never reaches the file system' {
            { Remove-AkariBackupSessionFolder -SessionId '..\..\Windows' -Confirm:$false } | Should -Throw
            Should -Invoke Move-AkariItemToRecycleBin -Times 0 -Exactly
        }
        It 'a failure is logged as ERRO' {
            Mock Move-AkariItemToRecycleBin { [pscustomobject]@{ Status = 'erro'; Codigo = 120; Erro = 'em uso' } }
            Remove-AkariBackupSessionFolder -SessionId '2026-12-15_1042' -Confirm:$false | Should -Be 'erro'
            @($script:StubLogCalls | Where-Object { $_.Level -eq 'ERRO' -and $_.Message -eq 'log.msg.item.erro|2026-12-15_1042,em uso' }).Count | Should -Be 1
        }
    }
}

Describe 'Backup.ps1 page' {
    BeforeEach {
        Reset-AkariShellTestState
        $script:AkariBackup = $null
        $null = Initialize-AkariMainWindow
        Mock Invoke-AkariUiLater { & $ScriptBlock }
        Mock Start-Process {}
        Mock Show-AkariToast {}
        Mock Invoke-AkariPageRefresh {}
        $script:Root = Initialize-AkariBackupPage
    }

    It 'Initialize binds the groups and shows the loading state' {
        $script:Root | Should -BeOfType ([System.Windows.Controls.UserControl])
        $s = Get-AkariBackupState
        $UI.Backup_Lista.ItemsSource | Should -Be $s.Groups
        $UI.Backup_Carregando.Visibility | Should -Be 'Visible'
        $UI.Backup_Scroll.Visibility | Should -Be 'Collapsed'
        $UI.Backup_EspacoCarregando.Visibility | Should -Be 'Visible'
        $UI.Backup_RodapeItens.Text | Should -Be ''
        $UI.Backup_FiltroTudo.IsChecked | Should -BeTrue
    }

    It 'Enter reads in a non-exclusive job once; the worker only reads' {
        Mock Get-AkariBackupSession {
            if ($Id) { return [pscustomobject]@{ id = $Id; perfilImportado = 'akari-v2' } }
            (Get-TestSession -Id '2026-12-15_1042' -Data $script:Today -Tipo 'gpu'), (Get-TestSession -Id '2026-12-14_1000' -Data $script:Today.AddDays(-1))
        }
        Mock Get-AkariRestorePoint { Get-TestPoint -Sequencia 3 -Data $script:Today -Descricao 'x' }
        Mock Get-AkariHistory {
            [pscustomobject]@{ id = '1'; acao = 'aplicar'; preset = 'gamer'; itens = @([pscustomobject]@{ id = 'a' }, [pscustomobject]@{ id = 'b' }); resumo = [pscustomobject]@{ ok = 2; pulado = 0; erro = 0; requerReinicio = 1 }; sessaoBackup = '2026-12-14_1000'; pontoRestauracao = [pscustomobject]@{ sequencia = 3; descricao = 'x' } }
            [pscustomobject]@{ id = '2'; acao = 'apps-instalar'; preset = $null; itens = @(); resumo = [pscustomobject]@{ ok = 1; pulado = 0; erro = 0; requerReinicio = 0 }; sessaoBackup = $null; pontoRestauracao = $null }
        }
        Mock Get-AkariSystemProtection { [pscustomobject]@{ Drive = 'C:'; Habilitada = $true; UsadoGB = 1.0; MaximoGB = 2.0; Percentual = 50 } }
        Enter-AkariBackupPage
        $job = Get-TestJob -Name 'backup-dados'
        $job | Should -Not -BeNullOrEmpty
        $job.Exclusive | Should -BeFalse
        $out = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments $job.Arguments
        @($out.Sessoes).Count | Should -Be 2
        @($out.Sessoes)[0].Perfil | Should -Be 'akari-v2'
        @($out.Sessoes)[1].Perfil | Should -BeNullOrEmpty
        @($out.Pontos).Count | Should -Be 1
        @($out.Historico).Count | Should -Be 1 -Because 'only entries that point to a session or a restore point'
        @($out.Historico)[0].Itens | Should -Be 2
        @($out.Historico)[0].Reinicio | Should -Be 1
        @($out.Historico)[0].Sequencia | Should -Be 3
        $out.Protecao.Percentual | Should -Be 50
        $out.Admin | Should -BeFalse
        $out.Erro | Should -BeNullOrEmpty
        $out.Backups | Should -Be (Get-AkariPath -Name Backups)
        Enter-AkariBackupPage
        @($script:StubJobs | Where-Object { $_.Name -eq 'backup-dados' }).Count | Should -Be 1 -Because 'a second request while one runs is queued'
    }

    It 'a session read failure in the worker becomes Erro' {
        Mock Get-AkariBackupSession { throw 'acesso negado' }
        Enter-AkariBackupPage
        $job = Get-TestJob -Name 'backup-dados'
        $out = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments $job.Arguments
        $out.Erro | Should -Be 'acesso negado'
    }

    It 'the job result fills the timeline, the space card and the footer' {
        Enter-AkariBackupPage
        Complete-TestData
        $s = Get-AkariBackupState
        $s.Groups.Count | Should -Be 3
        $UI.Backup_Scroll.Visibility | Should -Be 'Visible'
        $UI.Backup_Trilho.Visibility | Should -Be 'Visible'
        $UI.Backup_Carregando.Visibility | Should -Be 'Collapsed'
        $UI.Backup_PontosAviso.Visibility | Should -Be 'Collapsed'
        $UI.Backup_Espaco.Visibility | Should -Be 'Visible'
        $UI.Backup_EspacoRotulo.Text | Should -Be 'backup.espaco.rotulo|C:'
        $UI.Backup_EspacoBarra.Value | Should -Be 42
        $UI.Backup_RodapeItens.Text | Should -Be 'backup.rodape.itens.n|5'
        $UI.Backup_RodapePasta.Text | Should -Be (Format-AkariBackupFolder -Path (Join-Path $env:ProgramData 'Akari\backups'))
        $UI.Backup_RodapePasta.Text | Should -BeLike '%ProgramData%*'
    }

    It 'the filters show only points or only backups; the footer keeps counting everything' {
        Enter-AkariBackupPage
        Complete-TestData
        $UI.Backup_FiltroPontos.IsChecked = $true
        (Get-AkariBackupState).Filtro | Should -Be 'pontos'
        @((Get-AkariBackupState).Groups | ForEach-Object { $_['Itens'] } | ForEach-Object { $_['Tipo'] }) | Should -Be @('ponto', 'ponto')
        $UI.Backup_FiltroRegistro.IsChecked = $true
        @((Get-AkariBackupState).Groups | ForEach-Object { $_['Itens'] } | ForEach-Object { $_['Tipo'] }) | Should -Be @('registro', 'registro', 'registro')
        $UI.Backup_RodapeItens.Text | Should -Be 'backup.rodape.itens.n|5'
        $UI.Backup_FiltroTudo.IsChecked = $true
        (Get-AkariBackupState).Groups.Count | Should -Be 3
    }

    It 'nothing at all: the empty state' {
        Enter-AkariBackupPage
        $data = Get-TestData
        $data.Sessoes = @(); $data.Pontos = @(); $data.Historico = @()
        Complete-TestData -Data $data
        $UI.Backup_Vazio.Visibility | Should -Be 'Visible'
        $UI.Backup_Scroll.Visibility | Should -Be 'Collapsed'
        $UI.Backup_Trilho.Visibility | Should -Be 'Collapsed'
        $UI.Backup_VazioTitulo.Text | Should -Be 'backup.vazio.titulo'
        $UI.Backup_VazioTexto.Text | Should -Be 'backup.vazio.texto'
        $UI.Backup_RodapeItens.Text | Should -Be 'backup.rodape.itens.n|0'
    }

    It 'an empty filter says what is missing' {
        Enter-AkariBackupPage
        $data = Get-TestData
        $data.Pontos = @()
        Complete-TestData -Data $data
        Select-AkariBackupFilter -Id 'pontos'
        $UI.Backup_Vazio.Visibility | Should -Be 'Visible'
        $UI.Backup_VazioTitulo.Text | Should -Be 'backup.vazio.pontos.titulo'
        $UI.Backup_VazioTexto.Text | Should -Be 'backup.vazio.texto'
        $data = Get-TestData
        $data.Sessoes = @()
        Invoke-AkariBackupDataJob
        Complete-TestData -Data $data
        Select-AkariBackupFilter -Id 'registro'
        $UI.Backup_Vazio.Visibility | Should -Be 'Visible'
        $UI.Backup_VazioTitulo.Text | Should -Be 'backup.vazio.registro.titulo'
    }

    It 'without admin the points are honestly unread: note in Tudo, explained in the empty Pontos filter' {
        Enter-AkariBackupPage
        $data = Get-TestData -Admin $false
        $data.Pontos = @()
        $data.Protecao = [pscustomobject]@{ Drive = 'C:'; Habilitada = $true; UsadoGB = $null; MaximoGB = $null; Percentual = $null }
        Complete-TestData -Data $data
        $UI.Backup_PontosAviso.Visibility | Should -Be 'Visible'
        $UI.Backup_EspacoSemLeitura.Visibility | Should -Be 'Visible'
        $UI.Backup_EspacoSemLeitura.Text | Should -Be 'backup.espaco.semLeitura|C: backup.espaco.semAdmin'
        Select-AkariBackupFilter -Id 'pontos'
        $UI.Backup_VazioTexto.Text | Should -Be 'backup.pontos.semAdmin'
        $UI.Backup_PontosAviso.Visibility | Should -Be 'Collapsed'
    }

    It 'protection off shows the button that opens the Windows settings' {
        Enter-AkariBackupPage
        $data = Get-TestData
        $data.Protecao = [pscustomobject]@{ Drive = 'C:'; Habilitada = $false; UsadoGB = $null; MaximoGB = $null; Percentual = $null }
        Complete-TestData -Data $data
        $UI.Backup_EspacoDesligada.Visibility | Should -Be 'Visible'
        $UI.Backup_Espaco.Visibility | Should -Be 'Collapsed'
        Mock Show-AkariMessage { $script:TestOnConfirm = $OnConfirm }
        Invoke-TestClick -Element $UI.Backup_AtivarProtecao
        Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter {
            $Title -eq 'backup.espaco.ativar.confirmar.titulo' -and $Text -eq 'backup.espaco.ativar.confirmar.texto|C:' -and $ConfirmText -eq 'backup.espaco.ativar.confirmar.botao'
        }
        Should -Invoke Start-Process -Times 0 -Exactly -Because 'nothing opens before the confirmation'
        & $script:TestOnConfirm
        $exe = Join-Path ([Environment]::SystemDirectory) 'SystemPropertiesProtection.exe'
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq $exe }
    }

    It 'cancelling "Ativar protecao" opens nothing' {
        Enter-AkariBackupPage
        Complete-TestData
        Request-AkariBackupProtectionSetting
        (Get-AkariShellState).DialogCurrent | Should -Be 'Message'
        Invoke-AkariMessageAction -Action cancel
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'in -DryRun "Ativar protecao" opens nothing' {
        $script:StubRuntime.DryRun = $true
        Start-AkariBackupProtectionSetting
        Should -Invoke Start-Process -Times 0 -Exactly
        Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'backup.simulado.protecao' }
    }

    It 'a failed job shows the error state; Tentar de novo reads again' {
        Enter-AkariBackupPage
        Complete-TestJob -Job (Get-TestJob -Name 'backup-dados') -Status 'Failed' -ErrorText 'boom'
        $UI.Backup_Erro.Visibility | Should -Be 'Visible'
        $UI.Backup_Scroll.Visibility | Should -Be 'Collapsed'
        @($script:StubLogCalls | Where-Object { $_.Level -eq 'ERRO' }).Count | Should -Be 1
        Invoke-TestClick -Element $UI.Backup_TentarDeNovo
        @($script:StubJobs | Where-Object { $_.Name -eq 'backup-dados' }).Count | Should -Be 2
        $UI.Backup_Carregando.Visibility | Should -Be 'Visible'
        Complete-TestData
        $UI.Backup_Erro.Visibility | Should -Be 'Collapsed'
        $UI.Backup_Scroll.Visibility | Should -Be 'Visible'
    }

    It 'a session read error in the result shows the error state and logs it' {
        Enter-AkariBackupPage
        Complete-TestData -Data (Get-TestData -Erro 'acesso negado')
        $UI.Backup_Erro.Visibility | Should -Be 'Visible'
        @($script:StubLogCalls | Where-Object { $_.Level -eq 'ERRO' -and $_.Message -eq 'log.msg.erroInesperado|acesso negado' }).Count | Should -Be 1
    }

    It 'a request while the job runs is queued once; a late result of another job is ignored' {
        Enter-AkariBackupPage
        Sync-AkariBackupPage
        Sync-AkariBackupPage
        @($script:StubJobs | Where-Object { $_.Name -eq 'backup-dados' }).Count | Should -Be 1
        $job = Get-TestJob -Name 'backup-dados'
        & $job.OnDone ([pscustomobject]@{ Id = 'outro'; Name = 'backup-dados'; Status = 'Completed'; Output = @(Get-TestData); Error = $null; DurationMs = 1 }) $null
        (Get-AkariBackupState).Groups.Count | Should -Be 0
        Complete-TestData
        @($script:StubJobs | Where-Object { $_.Name -eq 'backup-dados' }).Count | Should -Be 2
    }

    It 'the left column and footer buttons call the flows' {
        Mock Invoke-AkariRestorePointFlow {}
        Mock Invoke-AkariManualBackupFlow {}
        Mock Invoke-AkariUndoAllFlow {}
        Mock Open-AkariPath {}
        Invoke-TestClick -Element $UI.Backup_CriarPonto
        Invoke-TestClick -Element $UI.Backup_SoRegistro
        Invoke-TestClick -Element $UI.Backup_DesfazerTudo
        Invoke-TestClick -Element $UI.Backup_AbrirPasta
        Should -Invoke Invoke-AkariRestorePointFlow -Times 1 -Exactly
        Should -Invoke Invoke-AkariManualBackupFlow -Times 1 -Exactly
        Should -Invoke Invoke-AkariUndoAllFlow -Times 1 -Exactly
        Should -Invoke Open-AkariPath -Times 1 -Exactly
    }

    It '"Abrir pasta" opens the backups folder, or the data folder while it does not exist' {
        Mock Open-AkariPath {}
        $script:TestBackups = Join-Path $TestDrive 'open-backups'
        Mock Get-AkariPath { $script:TestBackups } -ParameterFilter { $Name -eq 'Backups' }
        Mock Get-AkariPath { 'C:\dados' } -ParameterFilter { $Name -eq 'DataRoot' }
        Open-AkariBackupFolder
        Should -Invoke Open-AkariPath -Times 1 -Exactly -ParameterFilter { $Path -eq 'C:\dados' }
        [void][System.IO.Directory]::CreateDirectory($script:TestBackups)
        Open-AkariBackupFolder
        Should -Invoke Open-AkariPath -Times 1 -Exactly -ParameterFilter { $Path -eq $script:TestBackups }
    }

    Context 'rows' {
        BeforeEach {
            Enter-AkariBackupPage
            Complete-TestData
            Invoke-TestLayout
            $script:Buttons = @(Find-TestVisual -Root $UI.Backup_Lista -Type ([System.Windows.Controls.Button]))
            $script:TestOnConfirm = $null
        }

        It 'every row has restaurar, excluir and expandir buttons' {
            @($script:Buttons | Where-Object { $_.Uid -eq 'restaurar' }).Count | Should -Be 5
            @($script:Buttons | Where-Object { $_.Uid -eq 'excluir' }).Count | Should -Be 5
            @($script:Buttons | Where-Object { $_.Uid -eq 'expandir' }).Count | Should -Be 5
        }

        It 'expandir toggles the details through the list handler' {
            $b = $script:Buttons | Where-Object { $_.Uid -eq 'expandir' -and $_.DataContext['Id'] -eq 'sessao-2026-12-15_1042' }
            Invoke-TestClick -Element $b
            (Get-TestEntry -Id 'sessao-2026-12-15_1042')['Expandido'] | Should -BeTrue
            Invoke-TestClick -Element $b
            (Get-TestEntry -Id 'sessao-2026-12-15_1042')['Expandido'] | Should -BeFalse
        }

        It 'Restaurar on a session goes only through Invoke-AkariBackupRestoreFlow' {
            Mock Invoke-AkariBackupRestoreFlow {}
            $b = $script:Buttons | Where-Object { $_.Uid -eq 'restaurar' -and $_.DataContext['Id'] -eq 'sessao-2026-12-13_2110' }
            Invoke-TestClick -Element $b
            Should -Invoke Invoke-AkariBackupRestoreFlow -Times 1 -Exactly -ParameterFilter { $SessionId -eq '2026-12-13_2110' }
            Should -Invoke Start-Process -Times 0 -Exactly
        }

        It 'Restaurar on a point asks, then opens rstrui.exe by absolute path; never Restore-Computer' {
            Mock Restore-Computer {}
            Mock Show-AkariMessage { $script:TestOnConfirm = $OnConfirm }
            $b = $script:Buttons | Where-Object { $_.Uid -eq 'restaurar' -and $_.DataContext['Id'] -eq 'ponto-12' }
            Invoke-TestClick -Element $b
            Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter { $Title -eq 'backup.restaurar.ponto.titulo' -and $Text -eq ('backup.restaurar.ponto.texto|' + $script:Akari + 'antes de aplicar 12 itens') -and $ConfirmText -eq 'backup.restaurar.ponto.botao' }
            Should -Invoke Start-Process -Times 0 -Exactly
            & $script:TestOnConfirm
            $exe = Join-Path $env:SystemRoot 'System32\rstrui.exe'
            Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq $exe }
            Should -Invoke Restore-Computer -Times 0 -Exactly
            @($script:StubLogCalls | Where-Object { $_.Message -eq 'log.msg.rstrui' -and -not $_.Simulado }).Count | Should -Be 1
        }

        It 'in -DryRun the confirmed point restore opens nothing' {
            $script:StubRuntime.DryRun = $true
            Mock Show-AkariMessage { $script:TestOnConfirm = $OnConfirm }
            Request-AkariBackupSystemRestore -Item (Get-TestEntry -Id 'ponto-12')
            & $script:TestOnConfirm
            Should -Invoke Start-Process -Times 0 -Exactly
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'backup.simulado.rstrui' }
            @($script:StubLogCalls | Where-Object { $_.Simulado -and $_.Message -eq 'log.msg.rstrui' }).Count | Should -Be 1
        }

        It 'cancelling the real point restore dialog opens nothing' {
            Request-AkariBackupSystemRestore -Item (Get-TestEntry -Id 'ponto-12')
            (Get-AkariShellState).DialogCurrent | Should -Be 'Message'
            Invoke-AkariMessageAction -Action cancel
            Should -Invoke Start-Process -Times 0 -Exactly
        }

        It 'while a flow runs nothing is asked nor opened' {
            $script:StubBusy = $true
            Mock Show-AkariMessage {}
            Mock Show-AkariPriorityMessage {}
            Request-AkariBackupSystemRestore -Item (Get-TestEntry -Id 'ponto-12')
            Request-AkariBackupDelete -Item (Get-TestEntry -Id 'sessao-2026-12-15_1042')
            Should -Invoke Show-AkariMessage -Times 0 -Exactly
            Should -Invoke Show-AkariPriorityMessage -Times 2 -Exactly
            (Get-AkariBackupState).Pending | Should -BeNullOrEmpty
        }

        It 'excluir on a session asks (Recycle Bin), then moves it and refreshes' {
            Mock Show-AkariMessage { $script:TestOnConfirm = $OnConfirm }
            Mock Remove-AkariBackupSessionFolder { 'ok' }
            $b = $script:Buttons | Where-Object { $_.Uid -eq 'excluir' -and $_.DataContext['Id'] -eq 'sessao-2026-12-15_1042' }
            Invoke-TestClick -Element $b
            Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter { $Danger -and $Title -eq 'backup.excluir.sessao.titulo' -and $Text -like 'backup.excluir.sessao.texto|backup.entrada.chaves.n|9*' }
            Should -Invoke Remove-AkariBackupSessionFolder -Times 0 -Exactly
            & $script:TestOnConfirm
            Should -Invoke Remove-AkariBackupSessionFolder -Times 1 -Exactly -ParameterFilter { $SessionId -eq '2026-12-15_1042' }
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'backup.excluir.feito' }
            Should -Invoke Invoke-AkariPageRefresh -Times 1 -Exactly -ParameterFilter { ($Name -join ',') -eq 'Backup,Painel' }
            (Get-AkariBackupState).Pending | Should -BeNullOrEmpty
        }

        It 'a simulated or failed session delete only shows a toast: <Result>' -ForEach @(
            @{ Result = 'simulado'; Toast = 'backup.excluir.simulado' }
            @{ Result = 'erro'; Toast = 'backup.excluir.falhou' }
            @{ Result = 'recusado'; Toast = 'backup.excluir.falhou' }
            @{ Result = 'cancelado'; Toast = 'backup.excluir.cancelado' }
        ) {
            $script:TestResult = $Result
            Mock Show-AkariMessage { $script:TestOnConfirm = $OnConfirm }
            Mock Remove-AkariBackupSessionFolder { $script:TestResult }
            Request-AkariBackupDelete -Item (Get-TestEntry -Id 'sessao-2026-12-08_1903')
            & $script:TestOnConfirm
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq $Toast }
            Should -Invoke Invoke-AkariPageRefresh -Times 0 -Exactly
        }

        It 'the delete dialog warns about the undo only for apply and undo sessions: <Tipo>' -ForEach @(
            @{ Tipo = 'aplicacao'; Warn = $true }
            @{ Tipo = 'desfazer'; Warn = $true }
            @{ Tipo = 'gpu'; Warn = $false }
            @{ Tipo = 'manual'; Warn = $false }
        ) {
            Mock Show-AkariMessage { $script:TestMessageText = $Text }
            $item = Get-TestEntry -Id 'sessao-2026-12-15_1042'
            $item['TipoSessao'] = $Tipo
            Request-AkariBackupDelete -Item $item
            ($script:TestMessageText -like '*backup.excluir.sessao.desfazer') | Should -Be $Warn
        }

        It 'cancelling the real delete dialog deletes nothing' {
            Mock Remove-AkariBackupSessionFolder { 'ok' }
            Request-AkariBackupDelete -Item (Get-TestEntry -Id 'sessao-2026-12-15_1042')
            (Get-AkariShellState).DialogCurrent | Should -Be 'Message'
            Invoke-AkariMessageAction -Action cancel
            Should -Invoke Remove-AkariBackupSessionFolder -Times 0 -Exactly
            (Get-AkariBackupState).Pending | Should -BeNullOrEmpty
        }

        It 'excluir on an Akari point asks (permanent), then deletes it in an exclusive job' {
            Mock Show-AkariMessage { $script:TestOnConfirm = $OnConfirm }
            Mock Remove-AkariRestorePoint { $true }
            Mock Get-AkariRestorePoint { Get-TestPoint -Sequencia 11 -Data $script:Today -Descricao 'x' }
            $b = $script:Buttons | Where-Object { $_.Uid -eq 'excluir' -and $_.DataContext['Id'] -eq 'ponto-11' }
            Invoke-TestClick -Element $b
            Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter { $Danger -and $Title -eq 'backup.excluir.titulo' -and $Text -like 'backup.excluir.texto|backup.entrada.preset|preset.gamer.nome*' }
            & $script:TestOnConfirm
            $job = Get-TestJob -Name 'backup-excluir-ponto'
            $job.Exclusive | Should -BeTrue
            $job.Arguments.Sequencia | Should -Be 11
            $out = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments $job.Arguments
            Should -Invoke Remove-AkariRestorePoint -Times 1 -Exactly -ParameterFilter { $Sequencia -eq 11 }
            Complete-TestJob -Job $job -Output @($out)
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'backup.excluir.ponto.feito' }
            Should -Invoke Invoke-AkariPageRefresh -Times 1 -Exactly
        }

        It 'the point delete job reads again and refuses: <Case>' -ForEach @(
            @{ Case = 'a point Windows does not mark as Akari'; Akari = $false; Sequencia = 12 }
            @{ Case = 'a point that is gone (another one is there)'; Akari = $true; Sequencia = 13 }
        ) {
            $script:TestAkari = $Akari
            $script:TestSequencia = $Sequencia
            Mock Get-AkariRestorePoint { Get-TestPoint -Sequencia $script:TestSequencia -Data $script:Today -Descricao 'x' -Akari $script:TestAkari }
            Mock Remove-AkariRestorePoint { $true }
            Invoke-AkariBackupPointDeleteJob -Sequencia 12
            $job = Get-TestJob -Name 'backup-excluir-ponto'
            $out = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments $job.Arguments
            Should -Invoke Remove-AkariRestorePoint -Times 0 -Exactly
            $out.Recusado | Should -BeTrue
            @($script:StubLogCalls | Where-Object { $_.Level -eq 'AVISO' -and $_.Message -eq 'log.msg.ponto.naoAkari|12' }).Count | Should -Be 1
            Complete-TestJob -Job $job -Output @($out)
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'backup.excluir.recusado' }
            Should -Invoke Invoke-AkariPageRefresh -Times 1 -Exactly -ParameterFilter { ($Name -join ',') -eq 'Backup' }
        }

        It 'the point delete job: simulated or failed result' {
            Invoke-AkariBackupPointDeleteJob -Sequencia 12
            $job = Get-TestJob -Name 'backup-excluir-ponto'
            Complete-TestJob -Job $job -Output @([pscustomobject]@{ Ok = $true; Simulado = $true })
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'backup.excluir.simulado' }
            Invoke-AkariBackupPointDeleteJob -Sequencia 12
            Complete-TestJob -Job (Get-TestJob -Name 'backup-excluir-ponto') -Status 'Failed' -ErrorText 'acesso negado'
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'backup.excluir.falhou' }
            Should -Invoke Invoke-AkariPageRefresh -Times 0 -Exactly
        }

        It 'a Windows point cannot be deleted (button off, action ignored)' {
            $data = Get-TestData
            $data.Pontos += Get-TestPoint -Sequencia 20 -Data $script:Today.AddHours(8) -Descricao 'Windows Update' -Akari $false
            Invoke-AkariBackupDataJob
            Complete-TestData -Data $data
            Invoke-TestLayout
            $b = @(Find-TestVisual -Root $UI.Backup_Lista -Type ([System.Windows.Controls.Button]) | Where-Object { $_.Uid -eq 'excluir' -and $_.DataContext['Id'] -eq 'ponto-20' })[0]
            $b.IsEnabled | Should -BeFalse
            Mock Show-AkariMessage {}
            Invoke-AkariBackupEntryAction -Action 'excluir' -Item (Get-TestEntry -Id 'ponto-20')
            Should -Invoke Show-AkariMessage -Times 0 -Exactly
        }
    }
}
