#Requires -Version 5.1
# Sample data for the Config render (build/New-AkariScreenComparison.ps1 -Page Config).
# Returns a scriptblock param($root, $pageRoot) that fills the page through the real
# controller (src/ui/pages/Config.ps1) with the state of design/png/08-config.png: glass 60,
# the three safety toggles and the update toggle on, pt-BR, version checked and current.
# Nothing here reads or changes the system: settings, paths and the update result are fakes.

$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))

{
    param($root, $pageRoot)
    $ErrorActionPreference = 'Stop'
    . (Join-Path $repoRoot 'src\core\Settings.ps1')
    . (Join-Path $repoRoot 'src\core\I18n.ps1')
    . (Join-Path $repoRoot 'src\ui\Shell.ps1')
    . (Join-Path $repoRoot 'src\ui\pages\Config.ps1')
    Initialize-AkariI18n -Language 'pt-BR' -I18nRoot (Join-Path $repoRoot 'i18n')
    # Rows as hashtables: {Binding [Nome]} reads them through the indexer like a BindableItem
    function ConvertTo-AkariBindableItem {
        param([hashtable]$Property = @{})
        $h = @{}
        foreach ($k in $Property.Keys) { $h[$k] = $Property[$k] }
        return $h
    }
    $sampleSettings = @{ idioma = 'pt-BR'; vidro = 60; pontoRestauracao = $true; backupRegistro = $true; confirmarRiscoAlto = $true; checarAtualizacoes = $true }
    function Get-AkariSetting {
        param([string]$Name)
        return $sampleSettings[$Name]
    }
    function Get-AkariPath {
        param([string]$Name)
        if ($Name -eq 'DataRoot') { return 'C:\ProgramData\Akari' }
        return ('C:\ProgramData\Akari\' + $Name.ToLowerInvariant())
    }
    function Write-AkariLog {
        param([string]$Level, [string]$Message)
        $null = $Level, $Message
    }

    $res = [System.Windows.Application]::Current.Resources
    $root.FindName('Main_NavConfig').IsChecked = $true
    $root.FindName('Main_TitleVersion').Text = [string]::Format([string]$res['app.versaoCurta'], '5.0')
    $root.FindName('Main_AdminVersion').Text = [string]::Format([string]$res['sidebar.admin.versao'], '5.0.0')
    $root.FindName('Main_AdminTitle').SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'sidebar.admin.titulo')
    $root.FindName('Main_AdminIcon').SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'B.RiskLowFg')

    $UI = @{}
    $xaml = [xml][System.IO.File]::ReadAllText((Join-Path $repoRoot 'src\ui\pages\Config.xaml'), [System.Text.Encoding]::UTF8)
    foreach ($n in (Get-AkariXamlGlobalName -Xml $xaml)) { $UI[$n] = $pageRoot.FindName($n) }

    (Get-AkariShellState).UpdateCheck = [pscustomobject]@{ Disponivel = $false; Atual = '5.0.0'; Nova = '5.0.0'; Erro = $null }
    $state = Get-AkariConfigState
    $state.Root = $pageRoot
    $state.Inspector = [pscustomobject]@{ Disponivel = $true; Versao = '3.0.2.3'; Fixado = '3.0.2.3' }
    $state.InspectorLido = $true
    Sync-AkariConfigPage
}.GetNewClosure()
