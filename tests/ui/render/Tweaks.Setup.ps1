#Requires -Version 5.1
# Render sample data for the Tweaks page (build/New-AkariScreenComparison.ps1 -Page Tweaks [-Compact]).
# Development only, never loaded by the app. The rows are read from the design export itself
# (design/extracted/02-tweaks.html, array T) so the render shows exactly the design data; the
# selection and the open row are the initial state of that export. Nothing touches the system.
# Returns a scriptblock param($root, $pageRoot) that fills MainWindow + Tweaks.

$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$html = [System.IO.File]::ReadAllText((Join-Path $repoRoot 'design\extracted\02-tweaks.html'), [System.Text.Encoding]::UTF8)

$riskMap = @{ lo = 'baixo'; md = 'medio'; hi = 'alto' }
$typeMap = @{ ps1 = 'ps1'; reg = 'registry'; bat = 'bat' }
$selectedIds = @('d1', 'd2', 'd3', 'd4', 'd5', 'd7', 'g1', 'g2', 'g3', 'g4', 'p1', 'p2')
$openId = 'd2'
$sampleRows = New-Object System.Collections.Generic.List[object]
foreach ($m in [regex]::Matches($html, "(?m)^\s*\['([a-z]\d)',(.*)\],?\s*$")) {
    $values = @([regex]::Matches($m.Value, "'((?:[^'\\]|\\.)*)'|,(\d)(?=,)") | ForEach-Object {
            if ($_.Groups[1].Success) { $_.Groups[1].Value.Replace('\\', '\') } else { $_.Groups[2].Value }
        })
    # id, categoria, nome, descricao, tag, risco, reinicio, o que muda, como desfazer
    if ($values.Count -lt 9) { continue }
    $sampleRows.Add(@{
            Id = $values[0]; Categoria = $values[1]; Nome = $values[2]; Descricao = $values[3]; TipoTag = $values[4]
            Tipo = $typeMap[$values[4]]; Risco = $riskMap[$values[5]]; RequerReinicio = ($values[6] -eq '1')
            OQueMuda = $values[7]; ComoDesfazer = $values[8]; Reversivel = $true; Experimental = $false; Avancado = $false
            Estado = 'nao-aplicado'; EstadoRotulo = $null; EstadoDica = $null; TemOpcoes = $false; Opcoes = $null
            Selecionado = ($selectedIds -contains $values[0]); Expandido = ($values[0] -eq $openId)
        })
}
if ($sampleRows.Count -eq 0) { throw 'No sample rows found in design/extracted/02-tweaks.html.' }

$setup = {
    param($root, $pageRoot)
    $res = [System.Windows.Application]::Current.Resources
    $current = 'desempenho'
    foreach ($row in $sampleRows) { $row.RiscoRotulo = [string]$res['risco.' + $row.Risco] }

    $order = @('desempenho', 'jogos', 'entrada', 'privacidade', 'rede', 'energia', 'visual', 'servicos', 'politicas', 'apps', 'limpeza')
    $chips = New-Object System.Collections.Generic.List[object]
    foreach ($c in $order) {
        $n = @($sampleRows | Where-Object { $_.Categoria -eq $c }).Count
        if ($n -gt 0) { $chips.Add(@{ Id = $c; Nome = [string]$res['categoria.tweak.' + $c]; Contagem = $n; Selecionado = ($c -eq $current) }) }
    }
    $inCategory = New-Object System.Collections.Generic.List[object]
    foreach ($row in $sampleRows) { if ($row.Categoria -eq $current) { $inCategory.Add($row) } }
    $categorySelected = @($inCategory | Where-Object { $_.Selecionado }).Count
    $selected = @($sampleRows | Where-Object { $_.Selecionado })
    $reboot = @($selected | Where-Object { $_.RequerReinicio }).Count

    $pageRoot.FindName('Tweaks_Chips').ItemsSource = $chips.ToArray()
    $pageRoot.FindName('Tweaks_Lista').ItemsSource = $inCategory.ToArray()
    $pageRoot.FindName('Tweaks_Resumo').Text = [string]::Format([string]$res['tweaks.resumo'], [string]$res['categoria.tweak.' + $current],
        [string]::Format([string]$res['comum.itens.n'], $inCategory.Count), [string]::Format([string]$res['comum.selecionados.n'], $categorySelected))
    $pageRoot.FindName('Tweaks_SelecionarCategoria').IsChecked = $null
    $pageRoot.FindName('Tweaks_RodapeSelecionados').Text = [string]$selected.Count
    $pageRoot.FindName('Tweaks_RodapeSelecionadosRotulo').Text = [string]$res['tweaks.rodape.selecionados.n']
    $pageRoot.FindName('Tweaks_RodapeReinicio').Text = [string]$reboot
    $pageRoot.FindName('Tweaks_RodapeReinicioRotulo').Text = [string]$res['tweaks.rodape.reinicio.n']

    $root.FindName('Main_NavTweaks').IsChecked = $true
    $root.FindName('Main_TitleVersion').Text = [string]::Format([string]$res['app.versaoCurta'], '5.0')
    $root.FindName('Main_AdminVersion').Text = [string]::Format([string]$res['sidebar.admin.versao'], '5.0.0')

    # 900x600: what Sync-AkariSidebarAuto / Set-AkariSidebarCollapsed and Sync-AkariTweaksLayout do in the app
    $page = $pageRoot
    $window = $root
    $root.FindName('Main_Root').Add_SizeChanged({
            param($s)
            if ($s.ActualWidth -ge 1000) { return }
            $sidebar = $window.FindName('Main_Sidebar')
            $sidebar.Width = [double]$sidebar.FindResource('S.SidebarCollapsed')
            $sidebar.Padding = [System.Windows.Thickness]::new(8, 10, 8, 10)
            foreach ($n in 'Main_NavPainel', 'Main_NavDiagnostico', 'Main_NavTweaks', 'Main_NavApps', 'Main_NavGpu', 'Main_NavScripts', 'Main_NavBackup', 'Main_NavLog', 'Main_NavConfig') {
                $window.FindName($n).HorizontalContentAlignment = [System.Windows.HorizontalAlignment]::Center
            }
            $window.FindName('Main_AdminText').Visibility = [System.Windows.Visibility]::Collapsed
            $card = $window.FindName('Main_AdminCard')
            $card.Height = 38
            $card.Padding = [System.Windows.Thickness]::new(11, 0, 0, 0)
            $button = $window.FindName('Main_BtnSidebar')
            $button.Width = 40
            $button.Content = [string][char]0xE89F
            $page.FindName('Tweaks_Busca').Width = 200
        }.GetNewClosure())
}.GetNewClosure()

return $setup
