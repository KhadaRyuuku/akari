#Requires -Version 5.1
# Sample data for the Diagnostico render (build/New-AkariScreenComparison.ps1 -Page Diagnostico).
# Returns a scriptblock param($root, $pageRoot) that fills the page through the real controller
# (src/ui/pages/Diagnostico.ps1) with a fixed reading. Nothing here reads or changes the system: no check runs.

$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))

{
    param($root, $pageRoot)
    $ErrorActionPreference = 'Stop'
    foreach ($f in 'core\Settings', 'core\I18n', 'core\Manifest', 'core\Diagnostico', 'ui\Shell', 'ui\pages\Diagnostico') { . (Join-Path $repoRoot ('src\{0}.ps1' -f $f)) }
    Initialize-AkariI18n -Language 'pt-BR' -I18nRoot (Join-Path $repoRoot 'i18n')
    # Rows as hashtables: {Binding [Nome]} reads them through the indexer like a BindableItem
    function ConvertTo-AkariBindableItem {
        param([hashtable]$Property = @{})
        $h = @{}
        foreach ($k in $Property.Keys) { $h[$k] = $Property[$k] }
        return $h
    }

    $res = [System.Windows.Application]::Current.Resources
    $root.FindName('Main_NavDiagnostico').IsChecked = $true
    $root.FindName('Main_TitleVersion').Text = [string]::Format([string]$res['app.versaoCurta'], '5.1')
    $root.FindName('Main_AdminVersion').Text = [string]::Format([string]$res['sidebar.admin.versao'], '5.1.0')

    $UI = @{}
    $xaml = [xml][System.IO.File]::ReadAllText((Join-Path $repoRoot 'src\ui\pages\Diagnostico.xaml'), [System.Text.Encoding]::UTF8)
    foreach ($n in (Get-AkariXamlGlobalName -Xml $xaml)) { $UI[$n] = $pageRoot.FindName($n) }

    $read = { param($Name) [System.IO.File]::ReadAllText((Join-Path $repoRoot ('config\{0}.json' -f $Name)), [System.Text.Encoding]::UTF8) | ConvertFrom-Json }
    $manifest = [pscustomobject]@{ Tweaks = @((& $read 'tweaks').tweaks); Atalhos = @((& $read 'atalhos').atalhos); Diagnostico = @((& $read 'diagnostico').checagens) }

    $found = @{
        'monitor-hz'          = @{ Status = 'atencao'; Evidencia = 'diag.monitorHz.evidencia'; Argumentos = @('1', 60, 144, '1920x1080'); Agora = '60 Hz'; Esperado = '144 Hz' }
        'trim'                = @{ Status = 'atencao'; Evidencia = 'diag.trim.evidencia'; Agora = 'Desligado'; Esperado = 'Ligado' }
        'ram-canal-unico'     = @{ Status = 'conferir'; Confianca = 'provavel'; Evidencia = 'diag.ramCanalUnico.evidencia'; Agora = '1 pente'; Esperado = '2 canais' }
        'rede-wifi-jogo'      = @{ Status = 'conferir'; Evidencia = 'diag.redeWifiJogo.evidencia'; Agora = 'Wi-Fi'; Esperado = 'Cabo de rede' }
        'modo-jogo'           = @{ Status = 'conferir'; Evidencia = 'diag.modoJogo.evidencia'; Agora = 'Desligado'; Esperado = 'Ligado' }
        'gravacao-fundo'      = @{ Status = 'conferir'; Evidencia = 'diag.gravacaoFundo.evidencia'; Agora = 'Ligado'; Esperado = 'Desligado' }
        'apps-desatualizados' = @{ Status = 'conferir'; Evidencia = 'diag.appsDesatualizados.evidencia'; Contagem = 10; Agora = '10 desatualizados'; Esperado = '0' }
        'hpet-forcado'        = @{ Status = 'indisponivel'; Evidencia = 'diag.comum.admin' }
    }
    $results = foreach ($c in $manifest.Diagnostico) {
        if ($c.custo -eq 'profundo') { continue }
        $a = @{ Status = 'ok'; Evidencia = 'diag.modoJogo.ok' }
        if ($found.ContainsKey($c.id)) { $a = $found[$c.id] }
        $r = ConvertTo-AkariCheckResult -Id $c.id @a
        $change = 'igual'
        if ($c.id -eq 'trim') { $change = 'novo' }
        if ($c.id -eq 'tela-azul') { $change = 'resolvido' }
        $r | Add-Member -NotePropertyName Mudanca -NotePropertyValue $change
        $r
    }

    $state = Get-AkariDiagnosticoState
    $state.Root = $pageRoot
    $state.Lista = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $UI.Diagnostico_Lista.ItemsSource = $state.Lista
    $state.Manifest = $manifest
    $state.Leitura = [pscustomobject]@{ Data = (Get-Date).AddMinutes(-3); Profunda = $false; DuracaoMs = 1200; Resultados = @($results); Primeira = $false }
    $state.Expandidos['monitor-hz'] = $true
    if ($env:AKARI_RENDER_DIAG -eq 'primeira') { $state.Leitura.Primeira = $true; $state.Expandidos = @{} }
    Sync-AkariDiagnosticoHeader
    Sync-AkariDiagnosticoList
    if ($env:AKARI_RENDER_DIAG -eq 'guia') {
        function Get-AkariPath { param($Name) $null = $Name; Join-Path $repoRoot 'config' }
        Open-AkariDiagnosticoGuide -Id 'monitor-hz'
    }
    if ($env:AKARI_RENDER_DIAG -eq 'lendo') {
        $state.Leitura = $null
        $state.Handle = [pscustomobject]@{ Id = 'x' }
        Show-AkariDiagnosticoProgress -Feitas 12 -Total 27
        Sync-AkariDiagnosticoHeader
        Sync-AkariDiagnosticoList
    }
}.GetNewClosure()
