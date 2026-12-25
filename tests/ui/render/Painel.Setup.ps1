#Requires -Version 5.1
# Sample data for the Painel render (build/New-AkariScreenComparison.ps1 -Page Painel).
# Returns a scriptblock param($root, $pageRoot) that fills the page through the real
# controller (src/ui/pages/Painel.ps1) with the values of design/png/01-painel.png.
# Nothing here reads or changes the system: SystemInfo, samples, history and stats are fixed.

$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))

{
    param($root, $pageRoot)
    $ErrorActionPreference = 'Stop'
    . (Join-Path $repoRoot 'src\core\Settings.ps1')
    . (Join-Path $repoRoot 'src\core\I18n.ps1')
    . (Join-Path $repoRoot 'src\ui\Shell.ps1')
    . (Join-Path $repoRoot 'src\ui\pages\Painel.ps1')
    . (Join-Path $repoRoot 'src\ui\pages\Diagnostico.ps1')
    Initialize-AkariI18n -Language 'pt-BR' -I18nRoot (Join-Path $repoRoot 'i18n')
    # Rows as hashtables: {Binding [Nome]} reads them through the indexer like a BindableItem
    function ConvertTo-AkariBindableItem {
        param([hashtable]$Property = @{})
        $h = @{}
        foreach ($k in $Property.Keys) { $h[$k] = $Property[$k] }
        return $h
    }

    $res = [System.Windows.Application]::Current.Resources
    $root.FindName('Main_NavPainel').IsChecked = $true
    $root.FindName('Main_TitleVersion').Text = [string]::Format([string]$res['app.versaoCurta'], '5.0')
    $root.FindName('Main_AdminVersion').Text = [string]::Format([string]$res['sidebar.admin.versao'], '5.0.0')
    $root.FindName('Main_AdminTitle').SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'sidebar.admin.titulo')
    $root.FindName('Main_AdminIcon').SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'B.RiskLowFg')

    $UI = @{}
    $xaml = [xml][System.IO.File]::ReadAllText((Join-Path $repoRoot 'src\ui\pages\Painel.xaml'), [System.Text.Encoding]::UTF8)
    foreach ($n in (Get-AkariXamlGlobalName -Xml $xaml)) { $UI[$n] = $pageRoot.FindName($n) }

    $now = Get-Date
    (Get-AkariShellState).SystemInfo = [pscustomobject]@{
        CpuNome = 'AMD Ryzen 5 5600'; Nucleos = 6; Threads = 12
        GpuPrincipal = [pscustomobject]@{ Nome = 'NVIDIA GeForce RTX 3060'; Fabricante = 'nvidia'; VramGB = 12 }
        RamGB = 16; RamTipo = 'DDR4'; RamMTs = 3200
        WindowsProduto = '11 Pro'; DisplayVersion = '24H2'; Build = 26100
        DiscoSistema = 'C:'; DiscoTipo = 'NVMe'; DiscoTamanhoGB = 931; DiscoLivreGB = 412.4
    }
    $state = Get-AkariPainelState
    $state.Root = $pageRoot
    $state.Visible = $true
    $state.Presets = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $UI.Painel_Presets.ItemsSource = $state.Presets
    $presets = @(
        [pscustomobject]@{ id = 'seguro'; nome = 'preset.seguro.nome'; descricao = 'preset.seguro.descricao'; risco = 'baixo'; revisar = $false; ItensVisiveis = @(1..38 | ForEach-Object { "s$_" }); RequerReinicio = $false },
        [pscustomobject]@{ id = 'gamer'; nome = 'preset.gamer.nome'; descricao = 'preset.gamer.descricao'; risco = 'medio'; revisar = $false; destaque = $true; ItensVisiveis = @(1..64 | ForEach-Object { "g$_" }); RequerReinicio = $true },
        [pscustomobject]@{ id = 'extremo'; nome = 'preset.extremo.nome'; descricao = 'preset.extremo.descricao'; risco = 'alto'; revisar = $true; ItensVisiveis = @(1..91 | ForEach-Object { "e$_" }); RequerReinicio = $true }
    )
    foreach ($p in $presets) { $state.Presets.Add((ConvertTo-AkariPainelPresetCard -Preset $p)) }
    Show-AkariPainelSystem

    $depoisData = (Get-Date -Year $now.Year -Month 12 -Day 13 -Hour 21 -Minute 10 -Second 0)
    Show-AkariPainelData -Data ([pscustomobject]@{
            Protection   = [pscustomobject]@{ Drive = 'C:'; Habilitada = $true }
            LastApply    = [pscustomobject]@{ data = $now.AddDays(-2).ToString('o'); preset = 'gamer'; resumo = [pscustomobject]@{ ok = 12 } }
            Comparison   = [pscustomobject]@{
                Antes         = [pscustomobject]@{ data = $depoisData.AddDays(-1).ToString('o'); ramUsadaGB = 2.9; processos = 168; servicos = 214 }
                Depois        = [pscustomobject]@{ data = $depoisData.ToString('o'); preset = 'gamer'; ramUsadaGB = 1.6; processos = 112; servicos = 151 }
                ProximoRotulo = 'depois'; SugerirDepois = $false
            }
            UltimoBackup = $depoisData
            Saude        = [pscustomobject]@{ Data = $now.Date.AddHours(14).AddMinutes(2); Resumo = [pscustomobject]@{ Atencao = 3; Conferir = 5; Ok = 19; SemLeitura = 0; Total = 27 } }
        })

    $cpu = @(14, 18, 12, 22, 17, 25, 19, 16, 21, 13, 18, 15, 23, 19, 17, 14, 20, 18, 12, 16)
    for ($i = 0; $i -lt 60; $i++) {
        $v = $cpu[$i % $cpu.Count]
        if ($i -eq 59) { $v = 6 }
        Show-AkariPainelSample -Sample ([pscustomobject]@{ CpuPct = $v; RamUsadaGB = 6.1; RamTotalGB = 15.9; RamPct = 38.4; Processos = 112; Threads = 1842 })
    }
}.GetNewClosure()
