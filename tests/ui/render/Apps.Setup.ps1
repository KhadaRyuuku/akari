#Requires -Version 5.1
# Sample data for the Apps render (build/New-AkariScreenComparison.ps1 -Page Apps).
# Returns a scriptblock param($root, $pageRoot) that fills the page through the real
# controller (src/ui/pages/Apps.ps1) with the values of design/png/03-apps.png.
# Nothing here reads or changes the system: the catalog comes from config/apps.json (the
# 12 apps of the design) and the winget status is fixed (no winget call).

$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))

{
    param($root, $pageRoot)
    $ErrorActionPreference = 'Stop'
    . (Join-Path $repoRoot 'src\core\Settings.ps1')
    . (Join-Path $repoRoot 'src\core\I18n.ps1')
    . (Join-Path $repoRoot 'src\ui\Shell.ps1')
    . (Join-Path $repoRoot 'src\ui\pages\Apps.ps1')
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
    $root.FindName('Main_NavApps').IsChecked = $true
    $root.FindName('Main_TitleVersion').Text = [string]::Format([string]$res['app.versaoCurta'], '5.0')
    $root.FindName('Main_AdminVersion').Text = [string]::Format([string]$res['sidebar.admin.versao'], '5.0.0')
    $root.FindName('Main_AdminTitle').SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'sidebar.admin.titulo')
    $root.FindName('Main_AdminIcon').SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'B.RiskLowFg')

    $UI = @{}
    $xaml = [xml][System.IO.File]::ReadAllText((Join-Path $repoRoot 'src\ui\pages\Apps.xaml'), [System.Text.Encoding]::UTF8)
    foreach ($n in (Get-AkariXamlGlobalName -Xml $xaml)) { $UI[$n] = $pageRoot.FindName($n) }

    $catalog = ConvertFrom-Json ([System.IO.File]::ReadAllText((Join-Path $repoRoot 'config\apps.json'), [System.Text.Encoding]::UTF8))
    $apps = @($catalog.apps | Where-Object { $_.categoria -ne 'ferramentas' } | Select-Object -First 12)
    $state = Get-AkariAppsState
    $state.Root = $pageRoot
    Initialize-AkariAppsData -App $apps

    $design = @{
        'Brave.Brave' = 'instalado'; 'Mozilla.Firefox' = 'disponivel'; 'Valve.Steam' = 'instalado'; 'EpicGames.EpicGamesLauncher' = 'disponivel'
        'Discord.Discord' = 'atualizacao'; 'Microsoft.VisualStudioCode' = 'atualizacao'; 'Git.Git' = 'instalado'; 'Microsoft.WindowsTerminal' = 'instalado'
        '7zip.7zip' = 'disponivel'; 'voidtools.Everything' = 'disponivel'; 'OBSProject.OBSStudio' = 'instalado'; 'VideoLAN.VLC' = 'disponivel'
    }
    $status = @($apps | ForEach-Object { [pscustomobject]@{ Id = $_.id; Status = $design[$_.id]; VersaoInstalada = $null; VersaoDisponivel = $null } })
    Show-AkariAppsStatus -Data ([pscustomobject]@{ Winget = [pscustomobject]@{ Disponivel = $true; Versao = '1.9'; Caminho = 'winget.exe' }; Status = $status; Erro = $null })
    foreach ($r in $state.Rows) {
        if (@('Mozilla.Firefox', '7zip.7zip', 'voidtools.Everything') -contains [string]$r['Id']) { Invoke-AkariAppsCardAction -Action 'selecionar' -Item $r }
    }
}.GetNewClosure()
