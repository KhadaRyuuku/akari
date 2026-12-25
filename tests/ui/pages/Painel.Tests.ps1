#Requires -Version 5.1
# Pester 5 - src/ui/pages/Painel.xaml + Painel.ps1 (ARCHITECTURE 15, 22.3, 22.5, 22.6).
# The core is faked: jobs are recorded by the Invoke-AkariAsync stub, worker bodies run
# against Mocks, the sampler and the flows are Mocked. Nothing reads or changes the system.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    . (Join-Path $script:RepoRoot 'tests\ui\_ShellStubs.ps1')
    $null = Initialize-AkariShellTestHost
    $UI = @{}
    $null = $UI.Count
    . (Join-Path $script:RepoRoot 'src\ui\Shell.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\dialogs\Dialogs.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\Flows.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\pages\Painel.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\pages\Diagnostico.ps1')

    # Core functions the Painel calls that the shell stubs do not define (contract signatures, 13)
    function Format-AkariNumber {
        [CmdletBinding()]
        param([Parameter(Mandatory)][double]$Value, [int]$Decimals = 1)
        return $Value.ToString(('N' + $Decimals), [System.Globalization.CultureInfo]::GetCultureInfo('pt-BR'))
    }
    function Format-AkariRelativeTime { [CmdletBinding()] param([Parameter(Mandatory)][datetime]$Date, [datetime]$Now) $null = $Now; return ('rel:{0:yyyyMMdd}' -f $Date) }
    function Get-AkariPresetItem { [CmdletBinding()] param([Parameter(Mandatory)][string]$PresetId) return @([pscustomobject]@{ id = "$PresetId-1"; risco = 'baixo' }) }
    function Get-AkariLastApply { [CmdletBinding()] param() return $null }
    function Get-AkariStatsComparison { [CmdletBinding()] param() return $null }
    function Get-AkariRestorePoint { [CmdletBinding()] param() return @() }
    function Start-AkariStatsSampler {
        [CmdletBinding(SupportsShouldProcess)]
        param([Parameter(Mandatory)][scriptblock]$OnSample, [int]$IntervalMs = 1000)
        if (-not $PSCmdlet.ShouldProcess('sampler')) { return $null }
        $script:TestOnSample = $OnSample
        $null = $IntervalMs
        return [pscustomobject]@{ Id = 's'; Name = 'stats-sampler'; State = 'Running' }
    }
    function Get-AkariAsyncJob {
        [CmdletBinding()]
        param([string]$Name, [switch]$Running)
        $null = $Name, $Running
        foreach ($j in $script:StubJobs) { $j.Handle }
    }
    function Get-AkariDiagnostico { [CmdletBinding()] param() return $null }
    function Get-AkariDiagnosticoResumo {
        [CmdletBinding()]
        param([AllowNull()][AllowEmptyCollection()][object[]]$Resultado)
        [pscustomobject]@{ Atencao = 0; Conferir = 0; Ok = @($Resultado).Count; SemLeitura = 0; Total = @($Resultado).Count }
    }
    function Invoke-AkariIdleSnapshot { [CmdletBinding()] param([object]$Job, [int]$IdleSeconds = 30, [int]$Samples = 10, [int]$MaxWaitSeconds = 180) $null = $Job, $IdleSeconds, $Samples, $MaxWaitSeconds }
    function Save-AkariStatsSnapshot {
        [CmdletBinding(SupportsShouldProcess)]
        param([Parameter(Mandatory)][object]$Snapshot, [Parameter(Mandatory)][string]$Rotulo, [string]$Preset)
        if (-not $PSCmdlet.ShouldProcess($Rotulo)) { return $null }
        $null = $Snapshot, $Preset
        return 'id'
    }

    function Get-TestJob {
        param([string]$Name)
        @($script:StubJobs | Where-Object { $_.Name -eq $Name }) | Select-Object -Last 1
    }
    function Complete-TestJob {
        param([object]$Job, [string]$Status = 'Completed', [object[]]$Output = @(), [string]$ErrorText)
        & $Job.OnDone ([pscustomobject]@{ Id = '1'; Name = $Job.Name; Status = $Status; Output = $Output; Error = $ErrorText; DurationMs = 1 }) $Job.Handle
    }
    function Get-TestPreset {
        param([string]$Id, [string]$Risco = 'baixo', [int]$Count = 3, [bool]$Reboot = $false, [bool]$Revisar = $false, [bool]$Destaque = $false)
        [pscustomobject]@{
            id = $Id; nome = "preset.$Id.nome"; descricao = "preset.$Id.descricao"; risco = $Risco; revisar = $Revisar; destaque = $Destaque
            ItensVisiveis = @(1..$Count | Where-Object { $Count -gt 0 } | ForEach-Object { "$Id-$_" }); RequerReinicio = $Reboot
        }
    }
    function Get-TestSample {
        param([double]$Cpu = 6, [int]$Processos = 112)
        [pscustomobject]@{ Data = Get-Date; CpuPct = $Cpu; RamUsadaGB = 6.14; RamTotalGB = 15.9; RamPct = 38.6; Processos = $Processos; Threads = 1842 }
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
    $script:PainelXaml = Join-Path $script:RepoRoot 'src\ui\pages\Painel.xaml'
    $script:PainelPs1 = Join-Path $script:RepoRoot 'src\ui\pages\Painel.ps1'
}

Describe 'Painel.xaml' {
    BeforeAll {
        $script:XamlText = [System.IO.File]::ReadAllText($script:PainelXaml, [System.Text.Encoding]::UTF8)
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

    It 'every global name uses the Painel_ prefix' {
        $names = Get-AkariXamlGlobalName -Xml ([xml]$script:XamlText)
        $names.Count | Should -BeGreaterThan 20
        @($names | Where-Object { $_ -notmatch '^Painel_[A-Za-z0-9]+$' }) | Should -BeNullOrEmpty
        $all = @(([xml]$script:XamlText).SelectNodes('//@*[local-name()="Name"]') | ForEach-Object { $_.Value })
        @($all | Where-Object { $_ -notmatch '^Painel_' }) | Should -BeNullOrEmpty -Because 'template elements have no x:Name (22.6)'
    }

    It 'every DynamicResource exists (brushes in the theme, texts in pt-BR and en)' {
        $app = [System.Windows.Application]::Current
        $keys = @([regex]::Matches($script:XamlText, '\{DynamicResource ([^}\s]+)\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $keys.Count | Should -BeGreaterThan 10
        foreach ($k in $keys) {
            if ($k -like 'B.*') { $app.Resources.Contains($k) -or $null -ne $app.TryFindResource($k) | Should -BeTrue -Because $k; continue }
            $script:Strings['pt-BR'] | Should -Contain $k
            $script:Strings['en'] | Should -Contain $k
        }
    }

    It 'every literal Get-AkariText key of Painel.ps1 exists in pt-BR and en' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:PainelPs1, [ref]$null, [ref]$null)
        $calls = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Get-AkariText' }, $true)
        $keys = New-Object System.Collections.Generic.List[string]
        foreach ($c in $calls) {
            $e = $c.CommandElements
            for ($i = 1; $i -lt $e.Count - 1; $i++) {
                if ($e[$i] -is [System.Management.Automation.Language.CommandParameterAst] -and $e[$i].ParameterName -eq 'Key' -and $e[$i + 1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $keys.Add($e[$i + 1].Value) }
            }
        }
        $keys.Count | Should -BeGreaterThan 20
        foreach ($k in ($keys | Sort-Object -Unique)) {
            foreach ($lang in @('pt-BR', 'en')) {
                ($script:Strings[$lang] -contains $k -or $script:Strings[$lang] -contains ($k + '.n')) | Should -BeTrue -Because "$k ($lang)"
            }
        }
    }

    It 'uses only ASCII in the controller' {
        $text = [System.IO.File]::ReadAllText($script:PainelPs1, [System.Text.Encoding]::UTF8)
        ($text.ToCharArray() | Where-Object { [int]$_ -gt 127 -and [int]$_ -ne 0xFEFF }) | Should -BeNullOrEmpty
    }
}

Describe 'Painel.ps1 formatting' {
    Context 'Format-AkariPainelSubtitle' {
        It 'says it was never optimized without history' {
            Format-AkariPainelSubtitle -LastApply $null | Should -Be 'painel.subtitulo.nunca'
        }
        It 'uses the preset, the relative date and the count of applied items' {
            $e = [pscustomobject]@{ data = '2026-12-16T10:00:00-03:00'; preset = 'gamer'; resumo = [pscustomobject]@{ ok = 12 } }
            Format-AkariPainelSubtitle -LastApply $e | Should -Be 'painel.subtitulo.preset.n|rel:20261216,preset.gamer.nome,12'
        }
        It 'falls back to manual selection without preset (singular)' {
            $e = [pscustomobject]@{ data = '2026-12-16T10:00:00-03:00'; preset = $null; resumo = [pscustomobject]@{ ok = 1 } }
            Format-AkariPainelSubtitle -LastApply $e | Should -Be 'painel.subtitulo.manual.um|rel:20261216,1'
        }
        It 'treats an unreadable date as never optimized' {
            Format-AkariPainelSubtitle -LastApply ([pscustomobject]@{ data = 'x'; resumo = [pscustomobject]@{ ok = 3 } }) | Should -Be 'painel.subtitulo.nunca'
        }
    }

    Context 'Format-AkariPainelSystemInfo' {
        It 'maps SystemInfo to the five lines' {
            $info = [pscustomobject]@{
                CpuNome = 'AMD Ryzen 5 5600 '; Nucleos = 6; Threads = 12
                GpuPrincipal = [pscustomobject]@{ Nome = 'NVIDIA GeForce RTX 3060'; VramGB = 12 }
                RamGB = 16; RamTipo = 'DDR4'; RamMTs = 3200
                WindowsProduto = '11 Pro'; DisplayVersion = '24H2'; Build = 26100
                DiscoSistema = 'C:'; DiscoTipo = 'NVMe'; DiscoTamanhoGB = 931; DiscoLivreGB = 412.7
            }
            $t = Format-AkariPainelSystemInfo -Info $info
            $t.Cpu | Should -Be 'painel.sistema.cpuValor|AMD Ryzen 5 5600,6,12'
            $t.Gpu | Should -Be 'painel.sistema.gpuValor|NVIDIA GeForce RTX 3060,12'
            $t.Ram | Should -Be 'painel.sistema.ramValor|16,DDR4,3200'
            $t.Windows | Should -Be 'painel.sistema.windowsValor|11 Pro,24H2,26100'
            $t.Disco | Should -Be 'painel.sistema.discoValor|NVMe,painel.sistema.tamanhoTB|1,412'
        }
        It 'shows smaller disks in decimal GB and falls back when data is missing' {
            $t = Format-AkariPainelSystemInfo -Info ([pscustomobject]@{ CpuNome = 'X'; RamGB = 8; DiscoSistema = 'C:'; DiscoTamanhoGB = 477; DiscoLivreGB = 100 })
            $t.Cpu | Should -Be 'X'
            $t.Gpu | Should -Be 'comum.desconhecido'
            $t.Ram | Should -Be 'painel.sistema.ramValorSimples|8'
            $t.Windows | Should -Be 'comum.desconhecido'
            $t.Disco | Should -Be 'painel.sistema.discoValor|C:,painel.sistema.tamanhoGB|512,100'
        }
    }

    Context 'Format-AkariPainelProcessDiff' {
        It '<Expected>' -ForEach @(
            @{ Live = 112; Before = 168; Expected = 'painel.processos.menos|56' }
            @{ Live = 170; Before = 168; Expected = 'painel.processos.mais|2' }
            @{ Live = 168; Before = 168; Expected = 'painel.processos.igual' }
        ) {
            Format-AkariPainelProcessDiff -Processos $Live -Antes ([pscustomobject]@{ processos = $Before }) | Should -Be $Expected
        }
        It 'says there is no measurement without an antes snapshot' {
            Format-AkariPainelProcessDiff -Processos 100 -Antes $null | Should -Be 'painel.processos.semAntes'
        }
    }

    Context 'ConvertTo-AkariPainelPresetCard' {
        It 'counts the visible items and the restart' {
            $c = ConvertTo-AkariPainelPresetCard -Preset (Get-TestPreset -Id 'gamer' -Risco 'medio' -Count 64 -Reboot $true -Destaque $true)
            $c['Id'] | Should -Be 'gamer'
            $c['Nome'] | Should -Be 'preset.gamer.nome'
            $c['RiscoRotuloLongo'] | Should -Be 'risco.rotulo.medio'
            $c['Resumo'] | Should -Be 'painel.preset.comReinicio.n|64'
            $c['BotaoRotulo'] | Should -Be 'painel.preset.aplicar'
            $c['Destaque'] | Should -BeTrue
            $c['Habilitado'] | Should -BeTrue
            @($c['Itens']).Count | Should -Be 64
        }
        It 'Extremo says Revisar' {
            $c = ConvertTo-AkariPainelPresetCard -Preset (Get-TestPreset -Id 'extremo' -Risco 'alto' -Count 1 -Revisar $true)
            $c['Resumo'] | Should -Be 'painel.preset.semReinicio.um|1'
            $c['BotaoRotulo'] | Should -Be 'painel.preset.revisar'
            $c['Revisar'] | Should -BeTrue
        }
        It 'a preset without visible items is disabled' {
            $c = ConvertTo-AkariPainelPresetCard -Preset (Get-TestPreset -Id 'seguro' -Count 0)
            $c['Habilitado'] | Should -BeFalse
            $c['Resumo'] | Should -Be 'painel.preset.vazio'
        }
    }

    Context 'Format-AkariPainelHealth' {
        It 'invites to the first reading, then shows only the counts that matter and when it was' {
            Format-AkariPainelHealth -Leitura $null | Should -Be 'painel.saude.nunca'
            $l = [pscustomobject]@{ Data = [datetime]'2026-12-16T14:02:00'; Resumo = [pscustomobject]@{ Atencao = 3; Conferir = 1; Ok = 20; SemLeitura = 1; Total = 25 } }
            Format-AkariPainelHealth -Leitura $l -Now ([datetime]'2026-12-16T20:00:00') | Should -Be 'diag.conta.atencao.n|3comum.separadordiag.conta.conferir.um|1comum.separadordiag.conta.semLeitura.um|1comum.separadorpainel.saude.hoje|hora:202612161402'
            Format-AkariPainelHealth -Leitura $l -Now ([datetime]'2026-12-17T08:00:00') | Should -Match 'painel\.saude\.data\|dataCurta:202612161402,hora:202612161402$'
        }
    }

    Context 'Get-AkariPainelComparisonView' {
        BeforeAll {
            $script:Antes = [pscustomobject]@{ data = '2026-12-10T10:00:00-03:00'; rotulo = 'antes'; ramUsadaGB = 2.9; processos = 168; servicos = 214 }
            $script:Depois = [pscustomobject]@{ data = '2026-12-13T21:10:00-03:00'; rotulo = 'depois'; preset = 'gamer'; ramUsadaGB = 1.6; processos = 112; servicos = 151 }
        }
        It 'is empty without an antes measurement' {
            (Get-AkariPainelComparisonView -Comparison $null -LastApply $null).Estado | Should -Be 'vazio'
            (Get-AkariPainelComparisonView -Comparison ([pscustomobject]@{ Antes = $null; Depois = $null; ProximoRotulo = 'antes'; SugerirDepois = $false }) -LastApply $null).Estado | Should -Be 'vazio'
        }
        It 'shows antes with depois pending and no hint before any apply' {
            $v = Get-AkariPainelComparisonView -Comparison ([pscustomobject]@{ Antes = $script:Antes; Depois = $null; ProximoRotulo = 'antes'; SugerirDepois = $false }) -LastApply $null
            $v.Estado | Should -Be 'antes'
            $v.Linhas.Ram.Antes | Should -Be 'painel.antesDepois.valorGB|2,9'
            $v.Linhas.Processos.Depois | Should -Be 'painel.antesDepois.pendente'
            $v.Meta | Should -Match '^painel.antesDepois.metaAntes\|dataCurta:'
            $v.Dica | Should -BeNullOrEmpty
            $v.MedirDepois | Should -BeFalse
        }
        It 'asks for a restart when the apply came after antes' {
            $last = [pscustomobject]@{ data = '2026-12-12T10:00:00-03:00' }
            $v = Get-AkariPainelComparisonView -Comparison ([pscustomobject]@{ Antes = $script:Antes; Depois = $null; ProximoRotulo = 'antes'; SugerirDepois = $false }) -LastApply $last
            $v.Dica | Should -Be 'painel.antesDepois.aguardandoDepois'
            $v.MedirDepois | Should -BeFalse
        }
        It 'offers "Medir o depois" when the next label is depois' {
            $v = Get-AkariPainelComparisonView -Comparison ([pscustomobject]@{ Antes = $script:Antes; Depois = $null; ProximoRotulo = 'depois'; SugerirDepois = $true }) -LastApply $null
            $v.Dica | Should -Be 'painel.antesDepois.sugestao'
            $v.MedirDepois | Should -BeTrue
        }
        It 'shows both values with the date and the preset of depois' {
            $v = Get-AkariPainelComparisonView -Comparison ([pscustomobject]@{ Antes = $script:Antes; Depois = $script:Depois; ProximoRotulo = 'antes'; SugerirDepois = $false }) -LastApply $null
            $v.Estado | Should -Be 'ambos'
            $v.Linhas.Ram.Depois | Should -Be 'painel.antesDepois.valorGB|1,6'
            $v.Linhas.Servicos.Antes | Should -Be '214'
            $v.Linhas.Servicos.Depois | Should -Be '151'
            $v.Meta | Should -Match '^painel.antesDepois.metaPreset\|dataCurta:\d+,preset.gamer.nome$'
            $v.Dica | Should -BeNullOrEmpty
        }
    }

    Context 'ConvertTo-AkariPainelSparkline' {
        It 'anchors the newest point on the right edge and maps 0-100% to the height' {
            $p = ConvertTo-AkariPainelSparkline -Value @(0, 50, 100)
            $p.Count | Should -Be 3
            $p[2].X | Should -Be 240
            $p[2].Y | Should -Be 1
            $p[1].Y | Should -Be 12
            $p[0].Y | Should -Be 23
            $p[0].X | Should -BeLessThan $p[1].X
        }
        It 'draws a short flat line for one sample and nothing for none' {
            (ConvertTo-AkariPainelSparkline -Value @(30)).Count | Should -Be 2
            (ConvertTo-AkariPainelSparkline -Value @()).Count | Should -Be 0
        }
    }
}

Describe 'Painel.ps1 page' {
    BeforeEach {
        Reset-AkariShellTestState
        $script:AkariPainel = $null
        $script:TestOnSample = $null
        $null = Initialize-AkariMainWindow
        Mock Invoke-AkariUiLater { & $ScriptBlock }
        Mock Get-AkariManifest {
            [pscustomobject]@{ Tweaks = @(); Presets = @(
                    (Get-TestPreset -Id 'seguro' -Count 38),
                    (Get-TestPreset -Id 'gamer' -Risco 'medio' -Count 64 -Reboot $true -Destaque $true),
                    (Get-TestPreset -Id 'extremo' -Risco 'alto' -Count 91 -Reboot $true -Revisar $true)) }
        }
        $script:Root = Initialize-AkariPainelPage
    }

    It 'Initialize returns the root and fills the preset cards from the manifest' {
        $script:Root | Should -BeOfType ([System.Windows.Controls.UserControl])
        $col = (Get-AkariPainelState).Presets
        $col.Count | Should -Be 3
        $col[1]['Resumo'] | Should -Be 'painel.preset.comReinicio.n|64'
        $UI.Painel_Presets.ItemsSource | Should -Be $col
    }

    It 'shows skeletons until SystemInfo and the first sample exist' {
        $UI.Painel_SistemaSkeleton.Visibility | Should -Be 'Visible'
        $UI.Painel_SistemaValores.Visibility | Should -Be 'Hidden'
        $UI.Painel_CpuSkeleton.Visibility | Should -Be 'Visible'
        $UI.Painel_CpuNumero.Visibility | Should -Be 'Hidden'
        $UI.Painel_ProtecaoTexto.Text | Should -Be 'painel.rodape.protecaoVerificando'
    }


    It 'Sync shows the system card once the shell has SystemInfo' {
        (Get-AkariShellState).SystemInfo = [pscustomobject]@{ CpuNome = 'CPU X'; Nucleos = 6; Threads = 12; RamGB = 16 }
        Sync-AkariPainelPage
        $UI.Painel_SistemaValores.Visibility | Should -Be 'Visible'
        $UI.Painel_SistemaSkeleton.Visibility | Should -Be 'Collapsed'
        $UI.Painel_SistemaCpu.Text | Should -Be 'painel.sistema.cpuValor|CPU X,6,12'
        $UI.Painel_CpuRotulo.Text | Should -Be 'painel.cpu.rotulo|6'
    }

    It 'Enter starts the sampler and the data job; Exit stops the sampler' {
        Mock Start-AkariStatsSampler { [pscustomobject]@{ State = 'Running' } }
        Mock Stop-AkariStatsSampler {}
        Enter-AkariPainelPage
        Should -Invoke Start-AkariStatsSampler -Times 1 -Exactly
        Get-TestJob -Name 'painel-dados' | Should -Not -BeNullOrEmpty
        Test-AkariPainelLive | Should -BeTrue
        Exit-AkariPainelPage
        Should -Invoke Stop-AkariStatsSampler -Times 1 -Exactly
        Test-AkariPainelLive | Should -BeFalse
    }

    It 'starts the sampler again when its job is no longer running' {
        $script:TestSamplerHandle = [pscustomobject]@{ State = 'Running' }
        Mock Start-AkariStatsSampler { $script:TestSamplerHandle }
        Enter-AkariPainelPage
        Resume-AkariPainelLive
        Should -Invoke Start-AkariStatsSampler -Times 1 -Exactly
        $script:TestSamplerHandle.State = 'Failed'
        Test-AkariPainelLive | Should -BeFalse
        $script:TestSamplerHandle = [pscustomobject]@{ State = 'Running' }
        Resume-AkariPainelLive
        Should -Invoke Start-AkariStatsSampler -Times 2 -Exactly
        Test-AkariPainelLive | Should -BeTrue
    }

    It 'does not sample while the window is minimized and resumes when restored' {
        Mock Start-AkariStatsSampler { [pscustomobject]@{ State = 'Running' } }
        Mock Stop-AkariStatsSampler {}
        $w = (Get-AkariShellState).Window
        $w.WindowState = [System.Windows.WindowState]::Minimized
        Enter-AkariPainelPage
        Should -Invoke Start-AkariStatsSampler -Times 0 -Exactly
        $w.WindowState = [System.Windows.WindowState]::Normal
        Sync-AkariPainelWindowState
        Should -Invoke Start-AkariStatsSampler -Times 1 -Exactly
        $w.WindowState = [System.Windows.WindowState]::Minimized
        Sync-AkariPainelWindowState
        Should -Invoke Stop-AkariStatsSampler -Times 1 -Exactly
    }

    It 'a live sample fills the three cards through the sampler callback' {
        Enter-AkariPainelPage
        (Get-AkariPainelState).Antes = [pscustomobject]@{ processos = 168 }
        & $script:TestOnSample (Get-TestSample -Cpu 6.4 -Processos 112)
        $UI.Painel_CpuValor.Text | Should -Be '6'
        $UI.Painel_RamValor.Text | Should -Be '6,1'
        $UI.Painel_RamTotal.Text | Should -Be 'painel.ram.total|16'
        $UI.Painel_RamBarra.Value | Should -Be 38.6
        $UI.Painel_ProcessosNumero.Text | Should -Be '112'
        $UI.Painel_Threads.Text | Should -Be 'painel.processos.threads|1.842'
        $UI.Painel_ProcessosDiferenca.Text | Should -Be 'painel.processos.menos|56'
        $UI.Painel_CpuNumero.Visibility | Should -Be 'Visible'
        $UI.Painel_CpuSkeleton.Visibility | Should -Be 'Collapsed'
        $UI.Painel_CpuGrafico.Points.Count | Should -Be 2
        for ($i = 0; $i -lt 70; $i++) { Receive-AkariPainelSample -Sample (Get-TestSample) }
        $UI.Painel_CpuGrafico.Points.Count | Should -Be 60
    }

    It 'ignores samples while the page is hidden' {
        Receive-AkariPainelSample -Sample (Get-TestSample)
        $UI.Painel_CpuNumero.Visibility | Should -Be 'Hidden'
    }

    It 'the data job reads history, stats, backups and protection, and the page shows them' {
        $sessionDate = [datetime]'2026-12-13T21:10:00'
        Mock Get-AkariBackupSession { @([pscustomobject]@{ Id = 'a'; Data = [datetime]'2026-12-01T10:00:00' }, [pscustomobject]@{ Id = 'b'; Data = $sessionDate }) }
        Mock Get-AkariRestorePoint { @([pscustomobject]@{ Sequencia = 1; Data = [datetime]'2026-12-05T10:00:00' }) }
        Mock Get-AkariLastApply { [pscustomobject]@{ data = '2026-12-16T10:00:00-03:00'; preset = 'gamer'; resumo = [pscustomobject]@{ ok = 12 } } }
        Mock Get-AkariStatsComparison { [pscustomobject]@{ Antes = $null; Depois = $null; ProximoRotulo = 'antes'; SugerirDepois = $false } }
        Mock Get-AkariSystemProtection { [pscustomobject]@{ Drive = 'C:'; Habilitada = $true } }
        Sync-AkariPainelPage
        $job = Get-TestJob -Name 'painel-dados'
        $out = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments @{}
        $out.UltimoBackup | Should -Be $sessionDate
        Complete-TestJob -Job $job -Output @($out)
        $UI.Painel_Subtitulo.Text | Should -Be 'painel.subtitulo.preset.n|rel:20261216,preset.gamer.nome,12'
        $UI.Painel_ProtecaoTexto.Text | Should -Be 'painel.rodape.protecaoAtiva|C:'
        $UI.Painel_ProtecaoPonto.Fill | Should -Be ([System.Windows.Application]::Current.Resources['B.RiskLowFg'])
        $UI.Painel_UltimoBackup.Text | Should -Be 'painel.rodape.ultimoBackup|dataCurta:202612132110,hora:202612132110'
        $UI.Painel_AdVazio.Visibility | Should -Be 'Visible'
        $UI.Painel_AdValores.Visibility | Should -Be 'Collapsed'
        (Get-AkariShellState).Protection.Habilitada | Should -BeTrue
        [System.Windows.Automation.AutomationProperties]::GetName($UI.Painel_Saude) | Should -Be 'painel.saude.titulo: painel.saude.nunca'
        $UI.Painel_SaudeTexto.Text | Should -Be 'painel.saude.nunca'
    }

    It 'the health card shows the last checkup; a failure to read it does not hurt the rest' {
        Mock Get-AkariDiagnostico { [pscustomobject]@{ Data = [datetime]'2026-12-10T09:30:00'; Resultados = @(1, 2) } }
        Mock Get-AkariDiagnosticoResumo { [pscustomobject]@{ Atencao = 2; Conferir = 0; Ok = 0; SemLeitura = 0; Total = 2 } }
        Sync-AkariPainelPage
        $job = Get-TestJob -Name 'painel-dados'
        $out = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments @{}
        Complete-TestJob -Job $job -Output @($out)
        $UI.Painel_SaudeTexto.Text | Should -Be 'diag.conta.atencao.n|2comum.separadorpainel.saude.data|dataCurta:202612100930,hora:202612100930'
        Mock Get-AkariDiagnostico { throw 'broken' }
        $out = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments @{}
        $out.Saude | Should -BeNullOrEmpty
        @($out.PSObject.Properties | ForEach-Object { $_.Name }) | Should -Contain 'Protection'
    }

    It 'a second Sync while the data job runs is queued once' {
        Sync-AkariPainelPage
        Sync-AkariPainelPage
        Sync-AkariPainelPage
        @($script:StubJobs | Where-Object { $_.Name -eq 'painel-dados' }).Count | Should -Be 1
        Complete-TestJob -Job (Get-TestJob -Name 'painel-dados') -Status 'Failed' -ErrorText 'x'
        @($script:StubJobs | Where-Object { $_.Name -eq 'painel-dados' }).Count | Should -Be 2
    }

    It 'a failed data job never claims "no optimization" and keeps what was already read' {
        $UI.Painel_Subtitulo.Text | Should -Be ([System.Windows.Application]::Current.Resources['comum.carregando'])
        Show-AkariPainelData -Data $null
        $UI.Painel_Subtitulo.Text | Should -Be 'painel.subtitulo.desconhecido'
        $UI.Painel_ProtecaoTexto.Text | Should -Match '^painel.rodape.protecaoDesconhecida'
        $UI.Painel_UltimoBackup.Text | Should -BeNullOrEmpty
        $last = [pscustomobject]@{ data = '2026-12-16T10:00:00-03:00'; preset = 'gamer'; resumo = [pscustomobject]@{ ok = 12 } }
        Show-AkariPainelData -Data ([pscustomobject]@{ Protection = $null; LastApply = $last; Comparison = $null; UltimoBackup = [datetime]'2026-12-13T21:10:00' })
        Sync-AkariPainelPage
        Complete-TestJob -Job (Get-TestJob -Name 'painel-dados') -Status 'Failed' -ErrorText 'x'
        $UI.Painel_Subtitulo.Text | Should -Be 'painel.subtitulo.preset.n|rel:20261216,preset.gamer.nome,12'
        $UI.Painel_UltimoBackup.Text | Should -Be 'painel.rodape.ultimoBackup|dataCurta:202612132110,hora:202612132110'
    }

    It 'shows both measurements struck through and the off protection in the footer' {
        $data = [pscustomobject]@{
            Protection   = [pscustomobject]@{ Drive = 'C:'; Habilitada = $false }
            LastApply    = $null
            Comparison   = [pscustomobject]@{
                Antes = [pscustomobject]@{ data = '2026-12-10T10:00:00-03:00'; ramUsadaGB = 2.9; processos = 168; servicos = 214 }
                Depois = [pscustomobject]@{ data = '2026-12-13T21:10:00-03:00'; preset = 'gamer'; ramUsadaGB = 1.6; processos = 112; servicos = 151 }
                ProximoRotulo = 'antes'; SugerirDepois = $false
            }
            UltimoBackup = $null
        }
        Show-AkariPainelData -Data $data
        $UI.Painel_AdValores.Visibility | Should -Be 'Visible'
        $UI.Painel_AdVazio.Visibility | Should -Be 'Collapsed'
        $UI.Painel_AdRamAntes.Text | Should -Be 'painel.antesDepois.valorGB|2,9'
        $UI.Painel_AdRamDepois.Text | Should -Be 'painel.antesDepois.valorGB|1,6'
        $UI.Painel_AdRamAntes.TextDecorations | Should -Be ([System.Windows.TextDecorations]::Strikethrough)
        $UI.Painel_AdDica.Visibility | Should -Be 'Collapsed'
        $UI.Painel_ProtecaoTexto.Text | Should -Be 'painel.rodape.protecaoDesligada|C:'
        $UI.Painel_ProtecaoPonto.Fill | Should -Be ([System.Windows.Application]::Current.Resources['B.RiskHighFg'])
    }

    Context 'measurement' {
        It 'Medir agora measures in a job, with inline status, then saves antes in a second job' {
            $UI.Painel_AdMedir.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            $job = Get-TestJob -Name 'painel-medicao'
            $job | Should -Not -BeNullOrEmpty
            $job.Exclusive | Should -BeFalse
            $UI.Painel_AdMedicao.Visibility | Should -Be 'Visible'
            $UI.Painel_AdMedir.IsEnabled | Should -BeFalse
            & $job.OnProgress ([pscustomobject]@{ Fase = 'amostrando'; Amostra = 3; Total = 10 })
            $UI.Painel_AdMedicaoTexto.Text | Should -Be 'painel.medicao.amostrando|3,10'

            Mock Invoke-AkariIdleSnapshot { [pscustomobject]@{ Ok = $true; Snapshot = [pscustomobject]@{ RamUsadaGB = 2 }; Motivo = $null } }
            Mock Save-AkariStatsSnapshot { 'snap-1' }
            $out = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments $job.Arguments
            Should -Invoke Save-AkariStatsSnapshot -Times 0 -Exactly -Because 'the measuring worker does not save'
            Complete-TestJob -Job $job -Output @($out)
            $UI.Painel_AdMedicao.Visibility | Should -Be 'Collapsed'
            $save = Get-TestJob -Name 'painel-medicao-salvar'
            $save | Should -Not -BeNullOrEmpty
            $save.Arguments.Rotulo | Should -Be 'antes'
            $saved = & $save.ScriptBlock -Job ([pscustomobject]@{ Id = '2' }) -Arguments $save.Arguments
            Should -Invoke Save-AkariStatsSnapshot -Times 1 -Exactly -ParameterFilter { $Rotulo -eq 'antes' -and $Snapshot.RamUsadaGB -eq 2 }
            Mock Show-AkariToast {}
            Complete-TestJob -Job $save -Output @($saved)
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'painel.medicao.salva' }
            Get-TestJob -Name 'painel-dados' | Should -Not -BeNullOrEmpty
        }

        It 'keeps the "not idle" notice after the card is read again, until the next measurement' {
            Invoke-AkariPainelMeasure -Rotulo 'depois'
            $job = Get-TestJob -Name 'painel-medicao'
            Mock Invoke-AkariIdleSnapshot { [pscustomobject]@{ Ok = $false; Snapshot = $null; Motivo = 'naoOcioso' } }
            $out = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments $job.Arguments
            Complete-TestJob -Job $job -Output @($out)
            Get-TestJob -Name 'painel-medicao-salvar' | Should -BeNullOrEmpty
            $UI.Painel_AdDicaTexto.Text | Should -Be 'painel.medicao.naoOcioso'
            $UI.Painel_AdDica.Visibility | Should -Be 'Visible'
            Sync-AkariPainelPage
            $data = [pscustomobject]@{ Protection = $null; LastApply = $null; UltimoBackup = $null
                Comparison = [pscustomobject]@{ Antes = $null; Depois = $null; ProximoRotulo = 'antes'; SugerirDepois = $false } }
            Complete-TestJob -Job (Get-TestJob -Name 'painel-dados') -Output @($data)
            $UI.Painel_AdDicaTexto.Text | Should -Be 'painel.medicao.naoOcioso'
            $UI.Painel_AdDica.Visibility | Should -Be 'Visible'
            Invoke-AkariPainelMeasure -Rotulo 'antes'
            (Get-AkariPainelState).MedicaoAviso | Should -BeNullOrEmpty
            $UI.Painel_AdDica.Visibility | Should -Be 'Collapsed'
        }

        It 'discards the measurement when a flow ran meanwhile' {
            Invoke-AkariPainelMeasure -Rotulo 'antes'
            $job = Get-TestJob -Name 'painel-medicao'
            Start-Sleep -Milliseconds 20
            $null = Invoke-AkariAsync -Name 'apply' -Exclusive -ScriptBlock { param($Job, $Arguments) $null = $Job, $Arguments }
            (Get-TestJob -Name 'apply').Handle.State = 'Completed'
            Complete-TestJob -Job $job -Output @([pscustomobject]@{ Ok = $true; Motivo = $null; Snapshot = [pscustomobject]@{ RamUsadaGB = 2 } })
            Get-TestJob -Name 'painel-medicao-salvar' | Should -BeNullOrEmpty
            $UI.Painel_AdDicaTexto.Text | Should -Be 'painel.medicao.descartada'
            $UI.Painel_AdDica.Visibility | Should -Be 'Visible'
        }

        It 'discards the measurement when a flow is still running at the end' {
            Invoke-AkariPainelMeasure -Rotulo 'antes'
            $job = Get-TestJob -Name 'painel-medicao'
            $script:StubBusy = $true
            Complete-TestJob -Job $job -Output @([pscustomobject]@{ Ok = $true; Motivo = $null; Snapshot = [pscustomobject]@{ RamUsadaGB = 2 } })
            Get-TestJob -Name 'painel-medicao-salvar' | Should -BeNullOrEmpty
            (Get-AkariPainelState).MedicaoAviso | Should -Be 'painel.medicao.descartada'
        }

        It 'cancel stops the job and a second click does not start another' {
            Invoke-AkariPainelMeasure -Rotulo 'antes'
            Invoke-AkariPainelMeasure -Rotulo 'antes'
            @($script:StubJobs | Where-Object { $_.Name -eq 'painel-medicao' }).Count | Should -Be 1
            Mock Stop-AkariAsync {}
            $UI.Painel_AdCancelar.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            Should -Invoke Stop-AkariAsync -Times 1 -Exactly
            $UI.Painel_AdCancelar.IsEnabled | Should -BeFalse
        }

        It 'does not measure while a flow is running' {
            $script:StubBusy = $true
            Mock Show-AkariPriorityMessage {}
            Invoke-AkariPainelMeasure -Rotulo 'antes'
            Get-TestJob -Name 'painel-medicao' | Should -BeNullOrEmpty
        }
    }

    Context 'actions' {
        BeforeEach {
            Mock Invoke-AkariApplyFlow {}
            Mock Invoke-AkariNavigation {}
            Mock Invoke-AkariRestorePointFlow {}
        }

        It 'Aplicar sends the preset items to the apply flow (ConfirmApply), source painel' {
            $card = (Get-AkariPainelState).Presets | Where-Object { $_['Id'] -eq 'gamer' }
            Invoke-AkariPainelPresetAction -Item $card
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter { $Preset -eq 'gamer' -and $Action -eq 'Apply' -and $Source -eq 'painel' -and $Items[0].id -eq 'gamer-1' }
            Should -Invoke Invoke-AkariNavigation -Times 0 -Exactly
        }

        It 'Revisar (Extremo) goes through the same apply flow: ConfirmApply is where the user reviews' {
            $card = (Get-AkariPainelState).Presets | Where-Object { $_['Id'] -eq 'extremo' }
            $card['BotaoRotulo'] | Should -Be 'painel.preset.revisar'
            Invoke-AkariPainelPresetAction -Item $card
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter { $Preset -eq 'extremo' -and $Action -eq 'Apply' -and $Source -eq 'painel' -and $Items[0].id -eq 'extremo-1' }
            Should -Invoke Invoke-AkariNavigation -Times 0 -Exactly
        }

        It 'a disabled card does nothing' {
            $card = ConvertTo-AkariPainelPresetCard -Preset (Get-TestPreset -Id 'seguro' -Count 0)
            Invoke-AkariPainelPresetAction -Item $card
            Should -Invoke Invoke-AkariApplyFlow -Times 0 -Exactly
        }

        It 'the card buttons reach the list handler through Uid' {
            $script:Root.Measure([System.Windows.Size]::new(880, 660))
            $script:Root.Arrange([System.Windows.Rect]::new(0, 0, 880, 660))
            $script:Root.UpdateLayout()
            $buttons = @(Find-TestVisual -Root $UI.Painel_Presets -Type ([System.Windows.Controls.Button]) | Where-Object { $_.Uid -eq 'aplicar' -and $_.Visibility -eq 'Visible' })
            $buttons.Count | Should -Be 3
            $gamer = $buttons | Where-Object { $_.DataContext['Id'] -eq 'gamer' }
            $gamer.Style | Should -Be ($UI.Painel_Root.Resources['Painel.PresetBotaoPrimario'])
            $gamer.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter { $Preset -eq 'gamer' }
        }

        It 'header and footer buttons navigate or start the restore point flow' {
            $click = [System.Windows.Controls.Button]::ClickEvent
            $UI.Painel_RestaurarBackup.RaiseEvent([System.Windows.RoutedEventArgs]::new($click))
            Should -Invoke Invoke-AkariNavigation -Times 1 -Exactly -ParameterFilter { $Name -eq 'Backup' }
            $UI.Painel_CriarPonto.RaiseEvent([System.Windows.RoutedEventArgs]::new($click))
            Should -Invoke Invoke-AkariRestorePointFlow -Times 1 -Exactly
            $UI.Painel_Log.RaiseEvent([System.Windows.RoutedEventArgs]::new($click))
            Should -Invoke Invoke-AkariNavigation -Times 1 -Exactly -ParameterFilter { $Name -eq 'Log' }
            $UI.Painel_Saude.RaiseEvent([System.Windows.RoutedEventArgs]::new($click))
            Should -Invoke Invoke-AkariNavigation -Times 1 -Exactly -ParameterFilter { $Name -eq 'Diagnostico' }
        }
    }
}
