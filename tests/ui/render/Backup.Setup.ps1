#Requires -Version 5.1
# Sample data for the Backup render (build/New-AkariScreenComparison.ps1 -Page Backup).
# Returns a scriptblock param($root, $pageRoot) that fills the page through the real
# controller (src/ui/pages/Backup.ps1) with the values of design/png/06-backup.png.
# Nothing here reads or changes the system: sessions, restore points, history links and
# the reserved space are fixed objects (no CIM, no backups folder, no history.json).

$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))

{
    param($root, $pageRoot)
    $ErrorActionPreference = 'Stop'
    . (Join-Path $repoRoot 'src\core\Settings.ps1')
    . (Join-Path $repoRoot 'src\core\I18n.ps1')
    . (Join-Path $repoRoot 'src\ui\Shell.ps1')
    . (Join-Path $repoRoot 'src\ui\pages\Backup.ps1')
    Initialize-AkariI18n -Language 'pt-BR' -I18nRoot (Join-Path $repoRoot 'i18n')
    # Rows as hashtables: {Binding [Nome]} reads them through the indexer like a BindableItem
    function ConvertTo-AkariBindableItem {
        param([hashtable]$Property = @{})
        $h = @{}
        foreach ($k in $Property.Keys) { $h[$k] = $Property[$k] }
        return $h
    }
    function Write-AkariLog { param([string]$Level, [string]$Message, [string]$Prefix, [switch]$Simulado) $null = $Level, $Message, $Prefix, $Simulado }

    $res = [System.Windows.Application]::Current.Resources
    $root.FindName('Main_NavBackup').IsChecked = $true
    $root.FindName('Main_TitleVersion').Text = [string]::Format([string]$res['app.versaoCurta'], '5.0')
    $root.FindName('Main_AdminVersion').Text = [string]::Format([string]$res['sidebar.admin.versao'], '5.0.0')
    $root.FindName('Main_AdminTitle').SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'sidebar.admin.titulo')
    $root.FindName('Main_AdminIcon').SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'B.RiskLowFg')

    $UI = @{}
    $xaml = [xml][System.IO.File]::ReadAllText((Join-Path $repoRoot 'src\ui\pages\Backup.xaml'), [System.Text.Encoding]::UTF8)
    foreach ($n in (Get-AkariXamlGlobalName -Xml $xaml)) { $UI[$n] = $pageRoot.FindName($n) }

    $state = Get-AkariBackupState
    $state.Root = $pageRoot
    Initialize-AkariBackupData

    $today = [datetime]::new(2026, 12, 15)
    $akari = 'Akari ' + [char]0x00B7 + ' '
    $keys = @('Power', 'Multimedia\SystemProfile', 'GameConfigStore', 'Dwm', 'Explorer', 'Mouse', 'Keyboard', 'Tcpip', 'PriorityControl')
    $data = [pscustomobject]@{
        Sessoes   = @(
            [pscustomobject]@{ Id = '2026-12-15_1042'; Data = $today.AddHours(10).AddMinutes(42).AddSeconds(30); Tipo = 'aplicacao'; Preset = $null; Origem = 'tweaks'; QtdItens = 12; QtdValores = 14; QtdChaves = 9; Chaves = $keys; TamanhoBytes = 312 * 1024; Caminho = 'C:\ProgramData\Akari\backups\2026-12-15_1042'; PontoRestauracao = $null; Perfil = $null },
            [pscustomobject]@{ Id = '2026-12-13_2110'; Data = $today.AddDays(-2).AddHours(21).AddMinutes(10).AddSeconds(40); Tipo = 'aplicacao'; Preset = 'gamer'; Origem = 'painel'; QtdItens = 64; QtdValores = 70; QtdChaves = 31; Chaves = $keys; TamanhoBytes = [long](1.2 * 1MB); Caminho = 'C:\ProgramData\Akari\backups\2026-12-13_2110'; PontoRestauracao = $null; Perfil = $null },
            [pscustomobject]@{ Id = '2026-12-08_1903'; Data = $today.AddDays(-7).AddHours(19).AddMinutes(3); Tipo = 'manual'; Preset = $null; Origem = 'backup'; QtdItens = 0; QtdValores = 0; QtdChaves = 1; Chaves = @('HKCU'); TamanhoBytes = 48MB; Caminho = 'C:\ProgramData\Akari\backups\2026-12-08_1903'; PontoRestauracao = $null; Perfil = $null }
        )
        Pontos    = @(
            [pscustomobject]@{ Sequencia = 11; Descricao = ($akari + 'antes de aplicar 64 itens'); Data = $today.AddDays(-2).AddHours(21).AddMinutes(10).AddSeconds(5); CriadoPeloAkari = $true },
            [pscustomobject]@{ Sequencia = 12; Descricao = ($akari + 'antes de aplicar 12 itens'); Data = $today.AddHours(10).AddMinutes(42).AddSeconds(5); CriadoPeloAkari = $true }
        )
        Historico = @(
            [pscustomobject]@{ Acao = 'aplicar'; Preset = 'gamer'; Itens = 64; Ok = 64; Reinicio = 1; Sessao = '2026-12-13_2110'; Sequencia = 11 },
            [pscustomobject]@{ Acao = 'aplicar'; Preset = $null; Itens = 12; Ok = 12; Reinicio = 0; Sessao = '2026-12-15_1042'; Sequencia = 12 }
        )
        Protecao  = [pscustomobject]@{ Drive = 'C:'; Habilitada = $true; UsadoGB = 4.2; MaximoGB = 10.0; Percentual = 42 }
        Admin     = $true
        Erro      = $null
        Backups   = (Join-Path $env:ProgramData 'Akari\backups')
    }
    Show-AkariBackupData -Data $data -Today $today
}.GetNewClosure()
