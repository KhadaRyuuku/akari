#Requires -Version 5.1
# Sample data for the Gpu render (build/New-AkariScreenComparison.ps1 -Page Gpu).
# Returns a scriptblock param($root, $pageRoot) that fills the page through the real
# controller (src/ui/pages/Gpu.ps1) with the values of design/png/04-nvidia.png.
# Nothing here reads or changes the system: SystemInfo, the Profile Inspector, the pack
# profiles and the active profile are fixed; no job, no Inspector, no import.
# The design shows three sample profiles that are not in the pack: their texts live here
# (\u escapes keep this file ASCII) and are served by a Get-AkariText wrapper.

$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))

{
    param($root, $pageRoot)
    $ErrorActionPreference = 'Stop'
    . (Join-Path $repoRoot 'src\core\Settings.ps1')
    . (Join-Path $repoRoot 'src\core\I18n.ps1')
    . (Join-Path $repoRoot 'src\ui\Shell.ps1')
    . (Join-Path $repoRoot 'src\ui\pages\Gpu.ps1')
    Initialize-AkariI18n -Language 'pt-BR' -I18nRoot (Join-Path $repoRoot 'i18n')
    # Rows as hashtables: {Binding [Nome]} reads them through the indexer like a BindableItem
    function ConvertTo-AkariBindableItem {
        param([hashtable]$Property = @{})
        $h = @{}
        foreach ($k in $Property.Keys) { $h[$k] = $Property[$k] }
        return $h
    }

    $design = @{}
    $samples = @{
        'render.competitivo.nome'  = 'Competitivo \u2013 baixa lat\u00eancia'
        'render.competitivo.desc'  = 'Menor input lag poss\u00edvel, abrindo m\u00e3o de um pouco de qualidade de imagem.'
        'render.competitivo.chip1' = 'Baixa lat\u00eancia: Ultra'
        'render.competitivo.chip2' = 'V-Sync: Desligado'
        'render.competitivo.chip3' = 'Energia: M\u00e1ximo desempenho'
        'render.competitivo.chip4' = 'Texturas: Alto desempenho'
        'render.equilibrado.nome'  = 'Equilibrado'
        'render.equilibrado.desc'  = 'Ganha lat\u00eancia sem perda de qualidade vis\u00edvel. Bom ponto de partida.'
        'render.equilibrado.chip1' = 'Baixa lat\u00eancia: Ligado'
        'render.equilibrado.chip2' = 'Energia: M\u00e1ximo desempenho'
        'render.equilibrado.chip3' = 'Cache de shader: 10 GB'
        'render.qualidade.nome'    = 'Qualidade'
        'render.qualidade.desc'    = 'Imagem mais n\u00edtida pra jogos single-player e capturas.'
        'render.qualidade.chip1'   = 'Anisotr\u00f3pica: 16x'
        'render.qualidade.chip2'   = 'Texturas: Alta qualidade'
        'render.qualidade.chip3'   = 'LOD bias negativo: Clamp'
    }
    foreach ($k in $samples.Keys) { $design[$k] = [regex]::Unescape($samples[$k]) }
    $realText = ${function:Get-AkariText}
    $script:AkariRenderDesign = $design
    $script:AkariRenderText = $realText
    function Get-AkariText {
        param([Parameter(Mandatory)][string]$Key, [object[]]$Arguments, [int]$Count = -1)
        if ($script:AkariRenderDesign.ContainsKey($Key)) { return $script:AkariRenderDesign[$Key] }
        $p = @{ Key = $Key }
        if ($null -ne $Arguments) { $p.Arguments = $Arguments }
        if ($Count -ge 0) { $p.Count = $Count }
        return (& $script:AkariRenderText @p)
    }

    $perfis = @(
        [pscustomobject]@{ id = 'competitivo'; nome = 'render.competitivo.nome'; descricao = 'render.competitivo.desc'; arquivo = 'nvidia/competitivo.nip'; risco = 'medio'
            resumo = @('render.competitivo.chip1', 'render.competitivo.chip2', 'render.competitivo.chip3', 'render.competitivo.chip4') },
        [pscustomobject]@{ id = 'equilibrado'; nome = 'render.equilibrado.nome'; descricao = 'render.equilibrado.desc'; arquivo = 'nvidia/equilibrado.nip'; risco = 'baixo'
            resumo = @('render.equilibrado.chip1', 'render.equilibrado.chip2', 'render.equilibrado.chip3') },
        [pscustomobject]@{ id = 'qualidade'; nome = 'render.qualidade.nome'; descricao = 'render.qualidade.desc'; arquivo = 'nvidia/qualidade.nip'; risco = 'baixo'
            resumo = @('render.qualidade.chip1', 'render.qualidade.chip2', 'render.qualidade.chip3') }
    )
    $script:AkariRenderManifest = [pscustomobject]@{ Gpu = [pscustomobject]@{ nvidia = [pscustomobject]@{ perfis = $perfis }; amd = [pscustomobject]@{ tweaks = @(); guia = @() } } }
    function Get-AkariManifest { return $script:AkariRenderManifest }
    $now = Get-Date
    $script:AkariRenderAtivo = [pscustomobject]@{ Id = 'competitivo'; Data = (Get-Date -Year $now.Year -Month 12 -Day 13 -Hour 21 -Minute 10 -Second 0) }
    function Get-AkariNvidiaActiveProfile { return $script:AkariRenderAtivo }

    $res = [System.Windows.Application]::Current.Resources
    $root.FindName('Main_NavGpu').IsChecked = $true
    $root.FindName('Main_TitleVersion').Text = [string]::Format([string]$res['app.versaoCurta'], '5.0')
    $root.FindName('Main_AdminVersion').Text = [string]::Format([string]$res['sidebar.admin.versao'], '5.0.0')
    $root.FindName('Main_AdminTitle').SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'sidebar.admin.titulo')
    $root.FindName('Main_AdminIcon').SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'B.RiskLowFg')

    $UI = @{}
    $xaml = [xml][System.IO.File]::ReadAllText((Join-Path $repoRoot 'src\ui\pages\Gpu.xaml'), [System.Text.Encoding]::UTF8)
    foreach ($n in (Get-AkariXamlGlobalName -Xml $xaml)) { $UI[$n] = $pageRoot.FindName($n) }

    (Get-AkariShellState).SystemInfo = [pscustomobject]@{
        Gpus         = @([pscustomobject]@{ Nome = 'NVIDIA GeForce RTX 3060'; Fabricante = 'nvidia'; VramGB = 12; Driver = '566.36' })
        GpuPrincipal = [pscustomobject]@{ Nome = 'NVIDIA GeForce RTX 3060'; Fabricante = 'nvidia'; VramGB = 12; Driver = '566.36' }
    }
    $state = Get-AkariGpuState
    $state.Root = $pageRoot
    $state.Visible = $true
    $state.Perfis = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $state.Ajustes = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $state.Guia = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $UI.Gpu_Perfis.ItemsSource = $state.Perfis
    $state.Adapter = Get-AkariGpuAdapter -SystemInfo (Get-AkariShellState).SystemInfo
    $state.Modo = Get-AkariGpuMode -Adapter $state.Adapter
    $state.Inspector = [pscustomobject]@{ Disponivel = $true; Versao = '2.4.0.4'; Silencioso = $true; Fixado = '2.4.0.4' }
    Show-AkariGpuMode
    Show-AkariGpuCard
    Show-AkariGpuProfile
}.GetNewClosure()
