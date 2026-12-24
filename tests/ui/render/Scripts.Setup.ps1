#Requires -Version 5.1
# Sample data for the Scripts render (build/New-AkariScreenComparison.ps1 -Page Scripts).
# Returns a scriptblock param($root, $pageRoot) that fills the page through the real
# controller (src/ui/pages/Scripts.ps1) with the five scripts of design/png/05-scripts.png.
# The texts and the code of the design live in Scripts.sample.json (accents stay out of
# this .ps1). Nothing here reads or changes the system: no script file is opened.

$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$samplePath = Join-Path $PSScriptRoot 'Scripts.sample.json'

{
    param($root, $pageRoot)
    $ErrorActionPreference = 'Stop'
    . (Join-Path $repoRoot 'src\core\Settings.ps1')
    . (Join-Path $repoRoot 'src\core\I18n.ps1')
    . (Join-Path $repoRoot 'src\ui\Shell.ps1')
    . (Join-Path $repoRoot 'src\ui\pages\Scripts.ps1')
    Initialize-AkariI18n -Language 'pt-BR' -I18nRoot (Join-Path $repoRoot 'i18n')
    $sample = ConvertFrom-Json ([System.IO.File]::ReadAllText($samplePath, [System.Text.Encoding]::UTF8))
    $sampleText = @{}
    foreach ($p in $sample.textos.PSObject.Properties) { $sampleText[$p.Name] = [string]$p.Value }
    $realGetText = ${function:Get-AkariText}

    # Sample keys answer from Scripts.sample.json, the rest from the real i18n
    function Get-AkariText {
        param([string]$Key, [object[]]$Arguments, [System.Nullable[int]]$Count)
        if ($sampleText.ContainsKey($Key)) { return $sampleText[$Key] }
        $p = @{ Key = $Key }
        if ($PSBoundParameters.ContainsKey('Arguments')) { $p.Arguments = $Arguments }
        if ($PSBoundParameters.ContainsKey('Count')) { $p.Count = $Count }
        return (& $realGetText @p)
    }
    # Rows as hashtables: {Binding [Nome]} reads them through the indexer like a BindableItem
    function ConvertTo-AkariBindableItem {
        param([hashtable]$Property = @{})
        $h = @{}
        foreach ($k in $Property.Keys) { $h[$k] = $Property[$k] }
        return $h
    }
    function Resolve-AkariAssetPath {
        param([string]$RelativePath)
        return ('C:\akari-render\assets\' + $RelativePath.Replace('/', '\'))
    }
    function Get-AkariPath {
        param([string]$Name)
        return ('C:\akari-render\' + $Name.ToLowerInvariant())
    }
    function Write-AkariLog {
        param([string]$Level, [string]$Message)
        $null = $Level, $Message
    }
    function Get-AkariManifest {
        return [pscustomobject]@{ Scripts = @($sample.scripts); Atalhos = @() }
    }

    $res = [System.Windows.Application]::Current.Resources
    $root.FindName('Main_NavScripts').IsChecked = $true
    $root.FindName('Main_TitleVersion').Text = [string]::Format([string]$res['app.versaoCurta'], '5.0')
    $root.FindName('Main_AdminVersion').Text = [string]::Format([string]$res['sidebar.admin.versao'], '5.0.0')
    $root.FindName('Main_AdminTitle').SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'sidebar.admin.titulo')
    $root.FindName('Main_AdminIcon').SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'B.RiskLowFg')

    $UI = @{}
    $xaml = [xml][System.IO.File]::ReadAllText((Join-Path $repoRoot 'src\ui\pages\Scripts.xaml'), [System.Text.Encoding]::UTF8)
    foreach ($n in (Get-AkariXamlGlobalName -Xml $xaml)) { $UI[$n] = $pageRoot.FindName($n) }

    $state = Get-AkariScriptsState
    $state.Root = $pageRoot
    $state.Lista = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $state.Atalhos = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $UI.Scripts_Lista.ItemsSource = $state.Lista
    $UI.Scripts_Atalhos.ItemsSource = $state.Atalhos
    Sync-AkariScriptsPage
    # The selected script shows the code of the design (cache filled, no file read)
    $state.Code['text|C:\akari-render\assets\scripts\limpar-temp.bat'] = [string[]]@($sample.codigo)
    $state.Code.Remove('rows|C:\akari-render\assets\scripts\limpar-temp.bat')
    Select-AkariScriptsRow -Row $state.Lista[0]
}.GetNewClosure()
