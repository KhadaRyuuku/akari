#Requires -Version 5.1
# Sample data for the Log render (build/New-AkariScreenComparison.ps1 -Page Log).
# Returns a scriptblock param($root, $pageRoot) that fills the page through the real
# controller (src/ui/pages/Log.ps1) with the lines of design/png/07-log.png, read from the
# design export itself (design/extracted/07-log.html, array L). Nothing reads or changes the system.

$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$html = [System.IO.File]::ReadAllText((Join-Path $repoRoot 'design\extracted\07-log.html'), [System.Text.Encoding]::UTF8)
$sampleLines = New-Object System.Collections.Generic.List[object]
foreach ($m in [regex]::Matches($html, "(?m)^\s*\['(\d{2}:\d{2}:\d{2}\.\d{3})','(INFO|OK|AVISO|ERRO)','((?:[^'\\]|\\.)*)'\],?\s*$")) {
    $sampleLines.Add(@{ Hora = $m.Groups[1].Value; Nivel = $m.Groups[2].Value; Texto = $m.Groups[3].Value.Replace('\\', '\') })
}
if ($sampleLines.Count -eq 0) { throw 'No sample lines found in design/extracted/07-log.html.' }

{
    param($root, $pageRoot)
    $ErrorActionPreference = 'Stop'
    . (Join-Path $repoRoot 'src\core\Settings.ps1')
    . (Join-Path $repoRoot 'src\core\I18n.ps1')
    . (Join-Path $repoRoot 'src\ui\Shell.ps1')
    . (Join-Path $repoRoot 'src\ui\pages\Log.ps1')
    Initialize-AkariI18n -Language 'pt-BR' -I18nRoot (Join-Path $repoRoot 'i18n')
    # Rows as hashtables: {Binding [Nome]} reads them through the indexer like a BindableItem
    function ConvertTo-AkariBindableItem {
        param([hashtable]$Property = @{})
        $h = @{}
        foreach ($k in $Property.Keys) { $h[$k] = $Property[$k] }
        return $h
    }
    function Get-AkariSetting { param([string]$Name) $null = $Name; return $true }
    function Get-AkariLogSessionStart { return (Get-Date).Date.AddHours(10).AddMinutes(41) }

    $res = [System.Windows.Application]::Current.Resources
    $root.FindName('Main_NavLog').IsChecked = $true
    $root.FindName('Main_TitleVersion').Text = [string]::Format([string]$res['app.versaoCurta'], '5.0')
    $root.FindName('Main_AdminVersion').Text = [string]::Format([string]$res['sidebar.admin.versao'], '5.0.0')
    $root.FindName('Main_AdminTitle').SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'sidebar.admin.titulo')
    $root.FindName('Main_AdminIcon').SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'B.RiskLowFg')

    $UI = @{}
    $xaml = [xml][System.IO.File]::ReadAllText((Join-Path $repoRoot 'src\ui\pages\Log.xaml'), [System.Text.Encoding]::UTF8)
    foreach ($n in (Get-AkariXamlGlobalName -Xml $xaml)) { $UI[$n] = $pageRoot.FindName($n) }

    $entries = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    foreach ($l in $sampleLines) {
        $prefixo = $null
        $mensagem = $l.Texto
        $pm = [regex]::Match($mensagem, '^\[(reg|ps1|bat|svc|app|winget|gpu)\] (.*)$')
        if ($pm.Success) { $prefixo = $pm.Groups[1].Value; $mensagem = $pm.Groups[2].Value }
        $entries.Add(@{
                Hora = $l.Hora; Nivel = $l.Nivel; NivelRotulo = [string]$res['log.nivel.' + $l.Nivel.ToLowerInvariant()]
                Prefixo = $prefixo; Simulado = $false; Mensagem = $mensagem; Texto = ('{0} {1,-5} {2}' -f $l.Hora, $l.Nivel, $l.Texto)
            })
    }
    $state = Get-AkariLogPageState
    $state.Root = $pageRoot
    Initialize-AkariLogPageData -Entry $entries
    $UI.Log_CursorHora.Text = '10:42:19.007'
}.GetNewClosure()
