#Requires -Version 5.1
# Pester 5 - src/ui/pages/Gpu.xaml + Gpu.ps1 (ARCHITECTURE 15, 17, 22.4, 22.6).
# The core is faked: jobs are recorded by the Invoke-AkariAsync stub, worker bodies run
# against Mocks, dialogs and flows are Mocked. Nothing imports a profile, downloads or
# opens the Profile Inspector, or touches the system.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    . (Join-Path $script:RepoRoot 'tests\ui\_ShellStubs.ps1')
    $null = Initialize-AkariShellTestHost
    $UI = @{}
    $null = $UI.Count
    . (Join-Path $script:RepoRoot 'src\ui\Shell.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\dialogs\Dialogs.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\Flows.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\pages\Gpu.ps1')

    # Core functions the page calls that the shell stubs do not define (contract signatures, 13)
    function Format-AkariNumber {
        [CmdletBinding()]
        param([Parameter(Mandatory)][double]$Value, [int]$Decimals = 1)
        return $Value.ToString(('N' + $Decimals), [System.Globalization.CultureInfo]::GetCultureInfo('pt-BR'))
    }
    function Get-AkariNvidiaActiveProfile { [CmdletBinding()] param() return $null }
    function Get-AkariGpuInfo { [CmdletBinding()] param([object]$SystemInfo) $null = $SystemInfo; return $null }
    function Get-AkariTweakState { [CmdletBinding()] param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Tweak, [object]$Job) $null = $Tweak, $Job }
    function Export-AkariNvidiaProfile {
        [CmdletBinding(SupportsShouldProcess)]
        param([Parameter(Mandatory)][string]$Destination, [object]$Job)
        if (-not $PSCmdlet.ShouldProcess($Destination)) { return }
        $null = $Job
        throw 'Export-AkariNvidiaProfile must be mocked in tests'
    }
    function Open-AkariProfileInspector { [CmdletBinding()] param() throw 'Open-AkariProfileInspector must be mocked in tests' }

    function Get-TestJob {
        param([string]$Name)
        @($script:StubJobs | Where-Object { $_.Name -eq $Name }) | Select-Object -Last 1
    }
    function Complete-TestJob {
        param([object]$Job, [string]$Status = 'Completed', [object[]]$Output = @(), [string]$ErrorText)
        & $Job.OnDone ([pscustomobject]@{ Id = '1'; Name = $Job.Name; Status = $Status; Output = $Output; Error = $ErrorText; DurationMs = 1 }) $Job.Handle
    }
    function Get-TestGpu {
        param([string]$Nome, [string]$Fabricante, [double]$Vram = 8, [string]$Driver = '1.0')
        [pscustomobject]@{ Nome = $Nome; Fabricante = $Fabricante; VramGB = $Vram; Driver = $Driver }
    }
    function Get-TestManifest {
        $perfil = [pscustomobject]@{ id = 'akari-v2'; nome = 'nip.akari-v2.nome'; descricao = 'nip.akari-v2.desc'; arquivo = 'nvidia/akari-v2.nip'; risco = 'baixo'
            resumo = @('nip.akari-v2.chip.1', 'nip.akari-v2.chip.2') }
        $guia = @(
            [pscustomobject]@{ id = 'amd-anti-lag'; secao = 'guia.secao.global'; titulo = 'guia.amd-anti-lag.titulo'; valor = 'guia.amd-anti-lag.valor'; porque = 'guia.amd-anti-lag.porque' },
            [pscustomobject]@{ id = 'amd-chill'; secao = 'guia.secao.global'; titulo = 'guia.amd-chill.titulo'; valor = 'guia.amd-chill.valor'; porque = 'guia.amd-chill.porque' },
            [pscustomobject]@{ id = 'amd-freesync'; secao = 'guia.secao.freesync'; titulo = 'guia.amd-freesync.titulo'; valor = 'guia.amd-freesync.valor'; porque = 'guia.amd-freesync.porque' }
        )
        [pscustomobject]@{ Tweaks = @(); Gpu = [pscustomobject]@{
                nvidia = [pscustomobject]@{ perfis = @($perfil) }
                amd    = [pscustomobject]@{ tweaks = [string[]]@('amd-ulps-off', 'amd-oculto'); guia = $guia } } }
    }
    function Get-TestTweak {
        param([string]$Id, [bool]$Reversivel = $true, [bool]$Visivel = $true)
        [pscustomobject]@{ id = $Id; nome = "tweak.$Id.nome"; descricao = "tweak.$Id.desc"; risco = 'baixo'; reiniciar = $true; reversivel = $Reversivel; Visivel = $Visivel }
    }
    function Get-TestInspector {
        param([bool]$Disponivel = $true, [string]$Versao = '3.0.2.3', [bool]$Silencioso = $false, [string]$Fixado = '3.0.2.3')
        [pscustomobject]@{ Disponivel = $Disponivel; Versao = $Versao; Silencioso = $Silencioso; Fixado = $Fixado }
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
    $script:GpuXaml = Join-Path $script:RepoRoot 'src\ui\pages\Gpu.xaml'
    $script:GpuPs1 = Join-Path $script:RepoRoot 'src\ui\pages\Gpu.ps1'
}

Describe 'Gpu.xaml' {
    BeforeAll {
        $script:XamlText = [System.IO.File]::ReadAllText($script:GpuXaml, [System.Text.Encoding]::UTF8)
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

    It 'every global name uses the Gpu_ prefix and templates have no x:Name' {
        $names = Get-AkariXamlGlobalName -Xml ([xml]$script:XamlText)
        $names.Count | Should -BeGreaterThan 20
        @($names | Where-Object { $_ -notmatch '^Gpu_[A-Za-z0-9]+$' }) | Should -BeNullOrEmpty
        $all = @(([xml]$script:XamlText).SelectNodes('//@*[local-name()="Name"]') | ForEach-Object { $_.Value })
        @($all | Where-Object { $_ -notmatch '^Gpu_' }) | Should -BeNullOrEmpty -Because 'template elements have no x:Name (22.6)'
        $script:XamlText | Should -Not -Match '\sClick="'
    }

    It 'row actions are declared by Uid (importar, aplicar, desfazer)' {
        foreach ($uid in @('importar', 'aplicar', 'desfazer')) { $script:XamlText | Should -Match ('Uid="{0}"' -f $uid) }
    }

    It 'every DynamicResource exists (brushes in the theme, texts in pt-BR and en)' {
        $app = [System.Windows.Application]::Current
        $keys = @([regex]::Matches($script:XamlText, '\{DynamicResource ([^}\s]+)\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $keys.Count | Should -BeGreaterThan 15
        foreach ($k in $keys) {
            if ($k -like 'B.*') { $app.Resources.Contains($k) -or $null -ne $app.TryFindResource($k) | Should -BeTrue -Because $k; continue }
            $script:Strings['pt-BR'] | Should -Contain $k
            $script:Strings['en'] | Should -Contain $k
        }
    }

    It 'every literal Get-AkariText key of Gpu.ps1 and every resource key it sets exists in pt-BR and en' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:GpuPs1, [ref]$null, [ref]$null)
        $calls = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Get-AkariText' }, $true)
        $keys = New-Object System.Collections.Generic.List[string]
        foreach ($c in $calls) {
            $e = $c.CommandElements
            for ($i = 1; $i -lt $e.Count - 1; $i++) {
                if ($e[$i] -is [System.Management.Automation.Language.CommandParameterAst] -and $e[$i].ParameterName -eq 'Key' -and $e[$i + 1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $keys.Add($e[$i + 1].Value) }
            }
        }
        $keys.Count | Should -BeGreaterThan 30
        $text = [System.IO.File]::ReadAllText($script:GpuPs1, [System.Text.Encoding]::UTF8)
        foreach ($m in [regex]::Matches($text, "\`$(?:title|subtitle) = '([^']+)'")) { $keys.Add($m.Groups[1].Value) }
        foreach ($k in ($keys | Sort-Object -Unique)) {
            foreach ($lang in @('pt-BR', 'en')) {
                ($script:Strings[$lang] -contains $k -or $script:Strings[$lang] -contains ($k + '.n')) | Should -BeTrue -Because "$k ($lang)"
            }
        }
    }

    It 'uses only ASCII in the controller and in the render setup' {
        foreach ($p in @($script:GpuPs1, (Join-Path $script:RepoRoot 'tests\ui\render\Gpu.Setup.ps1'))) {
            $text = [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8)
            ($text.ToCharArray() | Where-Object { [int]$_ -gt 127 -and [int]$_ -ne 0xFEFF }) | Should -BeNullOrEmpty -Because $p
        }
    }
}

Describe 'Gpu.ps1 detection and formatting' {
    Context 'Get-AkariGpuAdapter / Get-AkariGpuMode' {
        It 'NVIDIA has priority over AMD even when GpuPrincipal is the AMD board' {
            $amd = Get-TestGpu -Nome 'AMD Radeon RX 6600' -Fabricante 'amd' -Vram 16
            $nv = Get-TestGpu -Nome 'NVIDIA GeForce RTX 3060' -Fabricante 'nvidia' -Vram 12 -Driver '566.36'
            $a = Get-AkariGpuAdapter -SystemInfo ([pscustomobject]@{ Gpus = @($amd, $nv); GpuPrincipal = $amd })
            $a.Fabricante | Should -Be 'nvidia'
            $a.Nome | Should -Be 'NVIDIA GeForce RTX 3060'
            $a.Driver | Should -Be '566.36'
            Get-AkariGpuMode -Adapter $a | Should -Be 'nvidia'
        }
        It 'uses GpuPrincipal when it is of the chosen vendor, else the one with most VRAM' {
            $small = Get-TestGpu -Nome 'NVIDIA A' -Fabricante 'nvidia' -Vram 4
            $big = Get-TestGpu -Nome 'NVIDIA B' -Fabricante 'nvidia' -Vram 12
            (Get-AkariGpuAdapter -SystemInfo ([pscustomobject]@{ Gpus = @($small, $big); GpuPrincipal = $small })).Nome | Should -Be 'NVIDIA A'
            (Get-AkariGpuAdapter -SystemInfo ([pscustomobject]@{ Gpus = @($small, $big); GpuPrincipal = $null })).Nome | Should -Be 'NVIDIA B'
        }
        It 'AMD only is amd; Intel or no GPU is the empty state; no SystemInfo is loading' {
            Get-AkariGpuMode -Adapter (Get-AkariGpuAdapter -SystemInfo ([pscustomobject]@{ Gpus = @(Get-TestGpu -Nome 'AMD Radeon' -Fabricante 'amd'); GpuPrincipal = $null })) | Should -Be 'amd'
            Get-AkariGpuMode -Adapter (Get-AkariGpuAdapter -SystemInfo ([pscustomobject]@{ Gpus = @(Get-TestGpu -Nome 'Intel UHD' -Fabricante 'intel'); GpuPrincipal = $null })) | Should -Be 'vazio'
            $none = Get-AkariGpuAdapter -SystemInfo ([pscustomobject]@{ Gpus = @(); GpuPrincipal = $null })
            $none.Fabricante | Should -Be 'nenhuma'
            Get-AkariGpuMode -Adapter $none | Should -Be 'vazio'
            Get-AkariGpuAdapter -SystemInfo $null | Should -BeNullOrEmpty
            Get-AkariGpuMode -Adapter $null | Should -Be 'carregando'
        }
        It 'falls back to GpuPrincipal when Gpus is empty' {
            $a = Get-AkariGpuAdapter -SystemInfo ([pscustomobject]@{ Gpus = @(); GpuPrincipal = (Get-TestGpu -Nome 'AMD Radeon' -Fabricante 'amd') })
            $a.Fabricante | Should -Be 'amd'
        }
    }

    It 'Format-AkariGpuName drops the vendor prefix' {
        Format-AkariGpuName -Nome 'NVIDIA GeForce RTX 3060' -Fabricante 'nvidia' | Should -Be 'GeForce RTX 3060'
        Format-AkariGpuName -Nome 'AMD Radeon RX 7800 XT' -Fabricante 'amd' | Should -Be 'Radeon RX 7800 XT'
        Format-AkariGpuName -Nome '' -Fabricante 'nvidia' | Should -Be 'comum.desconhecido'
    }

    Context 'Format-AkariGpuInfo' {
        BeforeAll { $script:Nv = Get-TestGpu -Nome 'NVIDIA GeForce RTX 3060' -Fabricante 'nvidia' -Vram 12 -Driver '566.36' }
        It 'NVIDIA with the Inspector' {
            Format-AkariGpuInfo -Adapter $script:Nv -Inspector (Get-TestInspector -Versao '2.4.0.4') | Should -Be 'gpu.info.nvidia|566.36,12,2.4.0.4'
        }
        It 'NVIDIA without the Inspector says it is not downloaded' {
            Format-AkariGpuInfo -Adapter $script:Nv -Inspector (Get-TestInspector -Disponivel $false -Versao $null) | Should -Be 'gpu.info.nvidiaSemInspector|566.36,12'
        }
        It 'while the Inspector is being read shows only driver and VRAM' {
            Format-AkariGpuInfo -Adapter $script:Nv -Inspector $null | Should -Be 'gpu.info.driver|566.36comum.separadorgpu.info.vram|12'
        }
        It 'AMD and missing data' {
            Format-AkariGpuInfo -Adapter (Get-TestGpu -Nome 'AMD' -Fabricante 'amd' -Vram 16 -Driver '32.0.1') -Inspector $null | Should -Be 'gpu.info.amd|32.0.1,16'
            Format-AkariGpuInfo -Adapter ([pscustomobject]@{ Fabricante = 'amd'; Nome = 'x'; VramGB = $null; Driver = '' }) -Inspector $null | Should -Be 'comum.desconhecido'
        }
    }

    Context 'Profile Inspector (version, pinned, silent)' {
        It 'ConvertTo-AkariGpuInspectorInfo turns tool.json and [version] into strings' {
            $raw = [pscustomobject]@{ Disponivel = $true; Caminho = 'x'; Versao = [version]'3.0.2.3'; Silencioso = $false
                Fixado = [pscustomobject]@{ id = 'nvidiaProfileInspector'; versao = '3.0.2.3' } }
            $i = ConvertTo-AkariGpuInspectorInfo -Inspector $raw
            $i.Versao | Should -Be '3.0.2.3'
            $i.Fixado | Should -Be '3.0.2.3'
            $i.Silencioso | Should -BeFalse
            (ConvertTo-AkariGpuInspectorInfo -Inspector ([pscustomobject]@{ Disponivel = $false; Versao = $null; Silencioso = $false; Fixado = $null })).Fixado | Should -BeNullOrEmpty
        }
        It 'tooltip: pinned and window (3.x)' {
            $tip = Format-AkariGpuInspectorTip -Inspector (Get-TestInspector)
            $tip | Should -Match 'gpu.inspector.dica.fixada\|3.0.2.3'
            $tip | Should -Match 'gpu.inspector.dica.janela'
        }
        It 'tooltip: another version, silent (2.x)' {
            $tip = Format-AkariGpuInspectorTip -Inspector (Get-TestInspector -Versao '2.4.0.4' -Silencioso $true)
            $tip | Should -Match 'gpu.inspector.dica.outraVersao\|3.0.2.3'
            $tip | Should -Match 'gpu.inspector.dica.silenciosa'
        }
        It 'tooltip: missing (downloaded on the first import) and while reading' {
            Format-AkariGpuInspectorTip -Inspector (Get-TestInspector -Disponivel $false -Versao $null) | Should -Be 'gpu.inspector.dica.ausente|3.0.2.3'
            Format-AkariGpuInspectorTip -Inspector (Get-TestInspector -Disponivel $false -Versao $null -Fixado $null) | Should -Be 'gpu.inspector.dica.semFixacao'
            Format-AkariGpuInspectorTip -Inspector $null | Should -BeNullOrEmpty
        }
    }

    Context 'profiles and the active one' {
        BeforeAll { $script:Perfil = (Get-TestManifest).Gpu.nvidia.perfis[0] }
        It 'maps a gpu.json profile to an NvidiaProfileRow' {
            $r = ConvertTo-AkariGpuProfileRow -Perfil $script:Perfil -AtivoId ''
            $r['Id'] | Should -Be 'akari-v2'
            $r['Nome'] | Should -Be 'nip.akari-v2.nome'
            $r['Arquivo'] | Should -Be 'akari-v2.nip'
            $r['RiscoRotulo'] | Should -Be 'risco.baixo'
            @($r['Chips']) | Should -Be @('nip.akari-v2.chip.1', 'nip.akari-v2.chip.2')
            $r['Ativo'] | Should -BeFalse
            $r['BotaoRotulo'] | Should -Be 'gpu.perfil.importar'
            $r['Perfil'].id | Should -Be 'akari-v2'
        }
        It 'the active profile says Reimportar' {
            $r = ConvertTo-AkariGpuProfileRow -Perfil $script:Perfil -AtivoId 'akari-v2'
            $r['Ativo'] | Should -BeTrue
            $r['BotaoRotulo'] | Should -Be 'gpu.perfil.reimportar'
        }
        It 'Format-AkariGpuActiveProfile: none, with a date (DateTime or ISO text), unknown id, no date' {
            Format-AkariGpuActiveProfile -Ativo $null -Perfis @($script:Perfil) | Should -Be 'gpu.perfis.nenhumAtivo'
            Format-AkariGpuActiveProfile -Ativo ([pscustomobject]@{ Id = 'akari-v2'; Data = [datetime]'2026-12-13T21:10:00' }) -Perfis @($script:Perfil) |
                Should -Be 'gpu.perfis.ativo|nip.akari-v2.nome,dataCurta:202612132110'
            Format-AkariGpuActiveProfile -Ativo ([pscustomobject]@{ Id = 'akari-v2'; Data = '2026-12-13T21:10:00-03:00' }) -Perfis @($script:Perfil) |
                Should -Match ('^gpu.perfis.ativo\|nip.akari-v2.nome,dataCurta:' + [System.DateTimeOffset]::Parse('2026-12-13T21:10:00-03:00', [System.Globalization.CultureInfo]::InvariantCulture).LocalDateTime.ToString('yyyyMMdd'))
            Format-AkariGpuActiveProfile -Ativo ([pscustomobject]@{ Id = 'outro'; Data = $null }) -Perfis @($script:Perfil) | Should -Be 'gpu.perfis.ativoSemData|outro'
        }
        It 'Format-AkariGpuActiveProfile: a .nip of the PC by its file name, or a generic name when it has none' {
            $pack = [pscustomobject]@{ id = 'arquivo'; nome = 'nip.x.nome' }
            Format-AkariGpuActiveProfile -Ativo ([pscustomobject]@{ Id = 'arquivo'; Nome = 'meu.nip'; Data = [datetime]'2026-12-16T10:00:00' }) -Perfis @($pack) |
                Should -Be 'gpu.perfis.ativo|meu.nip,dataCurta:202612161000'
            Format-AkariGpuActiveProfile -Ativo ([pscustomobject]@{ Id = 'arquivo'; Nome = ''; Data = [datetime]'2026-12-16T10:00:00' }) -Perfis @() |
                Should -Be 'gpu.perfis.ativo|gpu.perfis.arquivoPc,dataCurta:202612161000'
        }
    }

    Context 'AMD rows and guide' {
        It 'a tweak row starts as detecting and takes the detected state' {
            $row = ConvertTo-AkariGpuTweakRow -Tweak (Get-TestTweak -Id 'amd-ulps-off')
            $row['Estado'] | Should -Be 'detectando'
            $row['EstadoRotulo'] | Should -Be 'tweaks.estado.detectando'
            $row['RequerReinicio'] | Should -BeTrue
            Set-AkariGpuTweakRowState -Row $row -State ([pscustomobject]@{ Id = 'amd-ulps-off'; Estado = 'aplicado'; Fonte = 'detect' })
            $row['Estado'] | Should -Be 'aplicado'
            $row['EstadoRotulo'] | Should -Be 'tweaks.estado.aplicado'
            Set-AkariGpuTweakRowState -Row $row -State ([pscustomobject]@{ Id = 'amd-ulps-off'; Estado = 'nao-aplicado'; Fonte = 'detect' })
            $row['EstadoRotulo'] | Should -BeNullOrEmpty
            Set-AkariGpuTweakRowState -Row $row -State $null
            $row['Estado'] | Should -Be 'desconhecido'
            $row['EstadoDica'] | Should -Be 'tweaks.estado.desconhecido.dica'
        }
        It 'groups the guide by section, in order, with the done items from settings' {
            $sections = @(ConvertTo-AkariGpuGuideSection -Guia (Get-TestManifest).Gpu.amd.guia -Feitos @('amd-chill'))
            $sections.Count | Should -Be 2
            $sections[0]['Secao'] | Should -Be 'guia.secao.global'
            $sections[0]['Itens'].Count | Should -Be 2
            $sections[0]['Itens'][1]['Feito'] | Should -BeTrue
            $sections[1]['Itens'][0]['Titulo'] | Should -Be 'guia.amd-freesync.titulo'
            $all = @($sections | ForEach-Object { $_['Itens'] })
            Format-AkariGpuGuideProgress -Item $all | Should -Be 'gpu.amd.guia.progresso|1,3'
        }
    }
}

Describe 'Gpu.ps1 page' {
    BeforeEach {
        Reset-AkariShellTestState
        $script:AkariGpu = $null
        $script:StubSettings.Remove('gpu.amdGuiaFeitos')
        $null = Initialize-AkariMainWindow
        Mock Invoke-AkariUiLater { & $ScriptBlock }
        Mock Get-AkariManifest { Get-TestManifest }
        Mock Get-AkariTweak { if ($Id -eq 'amd-oculto') { Get-TestTweak -Id $Id -Visivel $false } else { Get-TestTweak -Id $Id } }
        Mock Show-AkariMessage {}
        Mock Show-AkariToast {}
        Mock Show-AkariProgress {}
        Mock Write-AkariProgress {}
        Mock Close-AkariProgress {}
        Mock Invoke-AkariApplyFlow {}
        Mock Get-AkariGpuAdrenalinPath { $null }
        $script:Root = Initialize-AkariGpuPage
    }

    It 'without SystemInfo shows the loading state and starts no job' {
        $script:Root | Should -BeOfType ([System.Windows.Controls.UserControl])
        (Get-AkariGpuState).Modo | Should -Be 'carregando'
        $UI.Gpu_CartaoSkeleton.Visibility | Should -Be 'Visible'
        $UI.Gpu_CartaoConteudo.Visibility | Should -Be 'Collapsed'
        $UI.Gpu_Nvidia.Visibility | Should -Be 'Collapsed'
        $UI.Gpu_Amd.Visibility | Should -Be 'Collapsed'
        $UI.Gpu_Vazio.Visibility | Should -Be 'Collapsed'
        $UI.Gpu_Rodape.Visibility | Should -Be 'Collapsed'
        $UI.Gpu_Subtitulo.Text | Should -Be (Get-AkariShellTestString -Key 'comum.carregando')
        $script:StubJobs.Count | Should -Be 0
    }

    Context 'NVIDIA' {
        BeforeEach {
            (Get-AkariShellState).SystemInfo = [pscustomobject]@{
                Gpus         = @((Get-TestGpu -Nome 'AMD Radeon(TM) Graphics' -Fabricante 'amd' -Vram 0.5), (Get-TestGpu -Nome 'NVIDIA GeForce RTX 3060' -Fabricante 'nvidia' -Vram 12 -Driver '566.14'))
                GpuPrincipal = (Get-TestGpu -Nome 'NVIDIA GeForce RTX 3060' -Fabricante 'nvidia' -Vram 12 -Driver '566.14')
            }
            Sync-AkariGpuPage
        }

        It 'shows the NVIDIA card, the note, the pack profiles and the footer' {
            (Get-AkariGpuState).Modo | Should -Be 'nvidia'
            $UI.Gpu_Titulo.Text | Should -Be (Get-AkariShellTestString -Key 'gpu.fabricante.nvidia')
            $UI.Gpu_Subtitulo.Text | Should -Be (Get-AkariShellTestString -Key 'gpu.subtitulo.nvidia')
            $UI.Gpu_Nome.Text | Should -Be 'GeForce RTX 3060'
            $UI.Gpu_Info.Text | Should -Be 'gpu.info.driver|566.14comum.separadorgpu.info.vram|12'
            $UI.Gpu_Aviso.Visibility | Should -Be 'Visible'
            $UI.Gpu_Nvidia.Visibility | Should -Be 'Visible'
            $UI.Gpu_RodapeNvidia.Visibility | Should -Be 'Visible'
            $UI.Gpu_RodapeAmd.Visibility | Should -Be 'Collapsed'
            $UI.Gpu_PerfisResumo.Text | Should -Be 'gpu.perfis.resumo|1'
            $UI.Gpu_PerfilAtivo.Text | Should -Be 'gpu.perfis.nenhumAtivo'
            (Get-AkariGpuState).Perfis.Count | Should -Be 1
            $UI.Gpu_Perfis.ItemsSource | Should -Be (Get-AkariGpuState).Perfis
        }

        It 'the details job reads nvidia-smi and the Inspector; the card shows version, pinned and silent' {
            $job = Get-TestJob -Name 'gpu-detalhes'
            $job | Should -Not -BeNullOrEmpty
            $job.Exclusive | Should -BeFalse
            $job.Arguments.SystemInfo | Should -Not -BeNullOrEmpty
            Mock Get-AkariGpuInfo { [pscustomobject]@{ Fabricante = 'nvidia'; Nome = 'x'; VramGB = 12; Driver = '566.36'; Gpus = @() } }
            Mock Get-AkariProfileInspector { [pscustomobject]@{ Disponivel = $true; Caminho = 'C:\x.exe'; Versao = [version]'3.0.2.3'; Silencioso = $false
                    Fixado = [pscustomobject]@{ id = 'nvidiaProfileInspector'; versao = '3.0.2.3' } } }
            $out = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments $job.Arguments
            Should -Invoke Get-AkariGpuInfo -Times 1 -Exactly
            $out.Inspector.Fixado | Should -Be '3.0.2.3'
            $out.Inspector.Versao | Should -BeOfType ([string])
            Complete-TestJob -Job $job -Output @($out)
            $UI.Gpu_Info.Text | Should -Be 'gpu.info.nvidia|566.36,12,3.0.2.3'
            [string]$UI.Gpu_Info.ToolTip | Should -Match 'gpu.inspector.dica.fixada\|3.0.2.3'
            [string]$UI.Gpu_Info.ToolTip | Should -Match 'gpu.inspector.dica.janela'
        }

        It 'without the Inspector the card says it is not downloaded' {
            Complete-TestJob -Job (Get-TestJob -Name 'gpu-detalhes') -Output @([pscustomobject]@{ Driver = '566.36'; Inspector = (Get-TestInspector -Disponivel $false -Versao $null) })
            $UI.Gpu_Info.Text | Should -Be 'gpu.info.nvidiaSemInspector|566.36,12'
            [string]$UI.Gpu_Info.ToolTip | Should -Be 'gpu.inspector.dica.ausente|3.0.2.3'
        }

        It 'Sync shows the active pack profile saved by the flow (setting before refresh, 22.4)' {
            Mock Get-AkariNvidiaActiveProfile { [pscustomobject]@{ Id = 'akari-v2'; Data = [datetime]'2026-12-13T21:10:00' } }
            Sync-AkariGpuPage
            $row = (Get-AkariGpuState).Perfis[0]
            $row['Ativo'] | Should -BeTrue
            $row['BotaoRotulo'] | Should -Be 'gpu.perfil.reimportar'
            $UI.Gpu_PerfilAtivo.Text | Should -Be 'gpu.perfis.ativo|nip.akari-v2.nome,dataCurta:202612132110'
        }

        It 'the details job no longer rebuilds the profile rows' {
            $before = (Get-AkariGpuState).Perfis[0]
            Complete-TestJob -Job (Get-TestJob -Name 'gpu-detalhes') -Output @([pscustomobject]@{ Driver = $null; Inspector = (Get-TestInspector) })
            [object]::ReferenceEquals($before, (Get-AkariGpuState).Perfis[0]) | Should -BeTrue
            $UI.Gpu_Info.Text | Should -Match '^gpu.info.nvidia\|566.14,'
        }

        It 'a .nip of the PC is shown as active by its file name and no pack profile is marked' {
            Mock Get-AkariNvidiaActiveProfile { [pscustomobject]@{ Id = 'arquivo'; Data = [datetime]'2026-12-16T10:00:00' } }
            $script:StubSettings['gpu.nvidiaPerfilAtivo'] = @{ Id = 'arquivo'; Nome = 'meu.nip'; Data = '2026-12-16T10:00:00' }
            Sync-AkariGpuPage
            $UI.Gpu_PerfilAtivo.Text | Should -Be 'gpu.perfis.ativo|meu.nip,dataCurta:202612161000'
            (Get-AkariGpuState).Perfis[0]['Ativo'] | Should -BeFalse
            (Get-AkariGpuState).Perfis[0]['BotaoRotulo'] | Should -Be 'gpu.perfil.importar'
        }

        It 'a failed details job logs ERRO and keeps driver and VRAM' {
            Complete-TestJob -Job (Get-TestJob -Name 'gpu-detalhes') -Status 'Failed' -ErrorText 'boom'
            @($script:StubLogCalls | Where-Object { $_.Level -eq 'ERRO' -and $_.Prefix -eq 'gpu' }).Count | Should -Be 1
            $UI.Gpu_Info.Text | Should -Be 'gpu.info.driver|566.14comum.separadorgpu.info.vram|12'
        }

        It 'a second Sync while the details job runs is queued once' {
            Sync-AkariGpuPage
            Sync-AkariGpuPage
            @($script:StubJobs | Where-Object { $_.Name -eq 'gpu-detalhes' }).Count | Should -Be 1
            Complete-TestJob -Job (Get-TestJob -Name 'gpu-detalhes') -Output @([pscustomobject]@{ Driver = '566.36'; Inspector = (Get-TestInspector) })
            @($script:StubJobs | Where-Object { $_.Name -eq 'gpu-detalhes' }).Count | Should -Be 2
        }

        It 'Importar of a row reaches the list handler through Uid and opens the import flow with the profile' {
            Mock Invoke-AkariNvidiaImportFlow {}
            $script:Root.Measure([System.Windows.Size]::new(880, 660))
            $script:Root.Arrange([System.Windows.Rect]::new(0, 0, 880, 660))
            $script:Root.UpdateLayout()
            $buttons = @(Find-TestVisual -Root $UI.Gpu_Perfis -Type ([System.Windows.Controls.Button]) | Where-Object { $_.Uid -eq 'importar' })
            $buttons.Count | Should -Be 1
            $buttons[0].RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            Should -Invoke Invoke-AkariNvidiaImportFlow -Times 1 -Exactly -ParameterFilter { $Perfil.id -eq 'akari-v2' }
        }

        It 'Importar goes through the real flow: without the Inspector it offers the pinned download, never imports directly' {
            Mock Get-AkariProfileInspector { [pscustomobject]@{ Disponivel = $false; Caminho = $null; Versao = $null; Silencioso = $false; Fixado = '3.0.2.3' } }
            Mock Import-AkariNvidiaProfile {}
            Mock Install-AkariProfileInspector {}
            Invoke-AkariGpuProfileAction -Item (Get-AkariGpuState).Perfis[0]
            Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter { $Title -eq 'gpu.inspector.ausente.titulo' -and $null -ne $OnConfirm }
            Should -Invoke Import-AkariNvidiaProfile -Times 0 -Exactly
            Should -Invoke Install-AkariProfileInspector -Times 0 -Exactly
            (Get-AkariShellState).FlowContexts['nvidia'].Perfil.id | Should -Be 'akari-v2'
        }

        Context 'Restaurar padrao do driver' {
            It 'opens the manual message and, on confirm, the Inspector (no false [OK])' {
                Mock Get-AkariProfileInspector { [pscustomobject]@{ Disponivel = $true; Caminho = 'C:\x.exe'; Versao = [version]'3.0.2.3'; Silencioso = $false; Fixado = '3.0.2.3' } }
                Mock Open-AkariProfileInspector {}
                $UI.Gpu_Restaurar.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
                Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter {
                    $Title -eq 'gpu.restaurar.manual.titulo' -and $Text -eq 'gpu.restaurar.manual.texto' -and $ConfirmText -eq 'gpu.restaurar.manual.botao' -and $null -ne $OnConfirm }
                Should -Invoke Open-AkariProfileInspector -Times 0 -Exactly
                Open-AkariGpuRestoreTool
                Should -Invoke Open-AkariProfileInspector -Times 1 -Exactly
                @($script:StubLogCalls | Where-Object { $_.Level -eq 'OK' }).Count | Should -Be 0
                @($script:StubLogCalls | Where-Object { $_.Message -eq 'log.msg.gpu.abrirInspector' -and -not $_.Simulado }).Count | Should -Be 1
            }
            It 'in -DryRun the confirm only logs [simulacao] and nothing opens' {
                $script:StubRuntime.DryRun = $true
                Mock Open-AkariProfileInspector {}
                Open-AkariGpuRestoreTool
                Should -Invoke Open-AkariProfileInspector -Times 0 -Exactly
                @($script:StubLogCalls | Where-Object { $_.Message -eq 'log.msg.gpu.abrirInspector' -and $_.Simulado }).Count | Should -Be 1
                Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'gpu.restaurar.simulado' }
            }
            It 'without the Inspector only explains the manual steps' {
                Mock Get-AkariProfileInspector { [pscustomobject]@{ Disponivel = $false; Caminho = $null; Versao = $null; Silencioso = $false; Fixado = '3.0.2.3' } }
                Invoke-AkariGpuRestore
                Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter { $Text -eq 'gpu.restaurar.semInspector.texto' -and $null -eq $OnConfirm }
            }
        }

        Context 'footer' {
            It 'Importar .nip do PC opens the file dialog and the import flow with -Path' {
                Mock Invoke-AkariNvidiaImportFlow {}
                Mock Select-AkariGpuNipFile { 'D:\perfis\meu.nip' } -ParameterFilter { $Mode -eq 'Open' }
                $UI.Gpu_ImportarArquivo.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
                Should -Invoke Invoke-AkariNvidiaImportFlow -Times 1 -Exactly -ParameterFilter { $Path -eq 'D:\perfis\meu.nip' }
            }
            It 'canceling the file dialog does nothing' {
                Mock Invoke-AkariNvidiaImportFlow {}
                Mock Select-AkariGpuNipFile { $null }
                Invoke-AkariGpuImportFile
                Should -Invoke Invoke-AkariNvidiaImportFlow -Times 0 -Exactly
            }
            It 'Exportar without the Inspector explains it; with 2.x says the version cannot export' {
                Mock Select-AkariGpuNipFile { 'D:\x.nip' }
                (Get-AkariGpuState).Inspector = Get-TestInspector -Disponivel $false -Versao $null
                Invoke-AkariGpuExport
                Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter { $Text -eq 'gpu.exportar.semInspector.texto' }
                (Get-AkariGpuState).Inspector = Get-TestInspector -Versao '2.4.0.4' -Silencioso $true
                Invoke-AkariGpuExport
                Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter { $Text -eq 'gpu.exportar.versao.texto|2.4.0.4' }
                Should -Invoke Select-AkariGpuNipFile -Times 0 -Exactly
                Get-TestJob -Name 'gpu-exportar' | Should -BeNullOrEmpty
            }
            It 'Exportar with 3.x: save dialog, exclusive job, progress, toast' {
                (Get-AkariGpuState).Inspector = Get-TestInspector
                Mock Select-AkariGpuNipFile { 'D:\perfil.nip' } -ParameterFilter { $Mode -eq 'Save' -and $FileName -match '^gpu.exportar.nome\|\d{8}-\d{4}$' }
                $UI.Gpu_Exportar.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
                $job = Get-TestJob -Name 'gpu-exportar'
                $job | Should -Not -BeNullOrEmpty
                $job.Exclusive | Should -BeTrue
                $job.Arguments.Destination | Should -Be 'D:\perfil.nip'
                Should -Invoke Show-AkariProgress -Times 1 -Exactly -ParameterFilter { $Title -eq 'gpu.exportar.progresso' }
                Mock Export-AkariNvidiaProfile { [pscustomobject]@{ Ok = $true; Caminho = $Destination; Erro = $null; Simulado = $false } }
                $out = & $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments $job.Arguments
                Should -Invoke Export-AkariNvidiaProfile -Times 1 -Exactly -ParameterFilter { $Destination -eq 'D:\perfil.nip' }
                Complete-TestJob -Job $job -Output @($out)
                Should -Invoke Close-AkariProgress -Times 1 -Exactly
                Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'gpu.exportar.ok' }
                (Get-AkariGpuState).ExportJob | Should -BeNullOrEmpty
            }
            It 'Exportar simulated or failed' {
                (Get-AkariGpuState).Inspector = Get-TestInspector
                Mock Select-AkariGpuNipFile { 'D:\perfil.nip' }
                Invoke-AkariGpuExport
                Complete-TestJob -Job (Get-TestJob -Name 'gpu-exportar') -Output @([pscustomobject]@{ Ok = $false; Caminho = $null; Erro = $null; Simulado = $true })
                Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'gpu.exportar.simulado' }
                Invoke-AkariGpuExport
                Complete-TestJob -Job (Get-TestJob -Name 'gpu-exportar') -Output @([pscustomobject]@{ Ok = $false; Caminho = $null; Erro = '-exportCustomized: no file'; Simulado = $false })
                Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter { $Title -eq 'gpu.exportar.erro.titulo' -and $Text -eq '-exportCustomized: no file' }
            }
            It 'Exportar does nothing while a flow is running' {
                $script:StubBusy = $true
                Mock Show-AkariPriorityMessage {}
                Mock Select-AkariGpuNipFile { 'D:\perfil.nip' }
                (Get-AkariGpuState).Inspector = Get-TestInspector
                Invoke-AkariGpuExport
                Get-TestJob -Name 'gpu-exportar' | Should -BeNullOrEmpty
                Should -Invoke Select-AkariGpuNipFile -Times 0 -Exactly
            }
        }
    }

    Context 'AMD' {
        BeforeEach {
            (Get-AkariShellState).SystemInfo = [pscustomobject]@{ Gpus = @(Get-TestGpu -Nome 'AMD Radeon RX 7800 XT' -Fabricante 'amd' -Vram 16 -Driver '32.0.12011.1036'); GpuPrincipal = $null }
            $script:StubSettings['gpu.amdGuiaFeitos'] = @('amd-chill')
            Sync-AkariGpuPage
        }

        It 'shows the AMD card across the row, the visible driver tweaks and the guide; no NVIDIA note' {
            (Get-AkariGpuState).Modo | Should -Be 'amd'
            $UI.Gpu_Titulo.Text | Should -Be (Get-AkariShellTestString -Key 'gpu.fabricante.amd')
            $UI.Gpu_Nome.Text | Should -Be 'Radeon RX 7800 XT'
            $UI.Gpu_Info.Text | Should -Be 'gpu.info.amd|32.0.12011.1036,16'
            $UI.Gpu_Aviso.Visibility | Should -Be 'Collapsed'
            [System.Windows.Controls.Grid]::GetColumnSpan($UI.Gpu_Cartao) | Should -Be 3
            $UI.Gpu_Amd.Visibility | Should -Be 'Visible'
            $UI.Gpu_Nvidia.Visibility | Should -Be 'Collapsed'
            $UI.Gpu_RodapeAmd.Visibility | Should -Be 'Visible'
            $UI.Gpu_AbrirAdrenalin.Visibility | Should -Be 'Collapsed'
            (Get-AkariGpuState).Ajustes.Count | Should -Be 1 -Because 'hidden tweaks are left out'
            (Get-AkariGpuState).Guia.Count | Should -Be 2
            $UI.Gpu_GuiaProgresso.Text | Should -Be 'gpu.amd.guia.progresso|1,3'
            $UI.Gpu_RodapeGuia.Text | Should -Be 'gpu.amd.guia.progresso|1,3'
            Get-TestJob -Name 'gpu-detalhes' | Should -BeNullOrEmpty
        }

        It 'detects the tweak state in a job' {
            $job = Get-TestJob -Name 'gpu-amd-estado'
            $job | Should -Not -BeNullOrEmpty
            @($job.Arguments.Tweaks).Count | Should -Be 1
            Mock Get-AkariTweakState { [pscustomobject]@{ Id = 'amd-ulps-off'; Estado = 'aplicado'; Fonte = 'detect'; OpcaoAtiva = $null; Detalhes = @() } }
            $out = @(& $job.ScriptBlock -Job ([pscustomobject]@{ Id = '1' }) -Arguments $job.Arguments)
            Should -Invoke Get-AkariTweakState -Times 1 -Exactly
            Complete-TestJob -Job $job -Output $out
            (Get-AkariGpuState).Ajustes[0]['Estado'] | Should -Be 'aplicado'
        }

        It 'Aplicar and Desfazer go through the apply flow with source gpu' {
            $script:Root.Measure([System.Windows.Size]::new(880, 660))
            $script:Root.Arrange([System.Windows.Rect]::new(0, 0, 880, 660))
            $script:Root.UpdateLayout()
            $buttons = @(Find-TestVisual -Root $UI.Gpu_AmdAjustes -Type ([System.Windows.Controls.Button]))
            $apply = $buttons | Where-Object { $_.Uid -eq 'aplicar' }
            $undo = $buttons | Where-Object { $_.Uid -eq 'desfazer' }
            $apply.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter { $Action -eq 'Apply' -and $Source -eq 'gpu' -and @($Items).Count -eq 1 -and $Items[0].id -eq 'amd-ulps-off' }
            $undo.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            Should -Invoke Invoke-AkariApplyFlow -Times 1 -Exactly -ParameterFilter { $Action -eq 'Undo' -and $Source -eq 'gpu' -and $Items[0].id -eq 'amd-ulps-off' }
        }

        It 'Desfazer of a tweak without undo does nothing' {
            $row = ConvertTo-AkariGpuTweakRow -Tweak (Get-TestTweak -Id 'x' -Reversivel $false)
            Invoke-AkariGpuTweakAction -Item $row -Acao 'desfazer'
            Should -Invoke Invoke-AkariApplyFlow -Times 0 -Exactly
        }

        It 'checking a guide item saves gpu.amdGuiaFeitos and updates the progress' {
            $item = (Get-AkariGpuState).GuiaItens | Where-Object { $_['Id'] -eq 'amd-anti-lag' }
            $item['Feito'] = $true
            @($script:StubSettings['gpu.amdGuiaFeitos']) | Should -Be @('amd-anti-lag', 'amd-chill')
            $UI.Gpu_GuiaProgresso.Text | Should -Be 'gpu.amd.guia.progresso|2,3'
            $item['Feito'] = $false
            @($script:StubSettings['gpu.amdGuiaFeitos']) | Should -Be @('amd-chill')
        }

        It 'a state result of rows rebuilt by a Sync is discarded and detection runs again' {
            $old = Get-TestJob -Name 'gpu-amd-estado'
            Sync-AkariGpuPage
            @($script:StubJobs | Where-Object { $_.Name -eq 'gpu-amd-estado' }).Count | Should -Be 1 -Because 'the second request waits for the running job'
            Complete-TestJob -Job $old -Output @([pscustomobject]@{ Id = 'amd-ulps-off'; Estado = 'aplicado'; Fonte = 'detect' })
            (Get-AkariGpuState).Ajustes[0]['Estado'] | Should -Be 'detectando' -Because 'the old generation is discarded'
            $new = Get-TestJob -Name 'gpu-amd-estado'
            [object]::ReferenceEquals($new, $old) | Should -BeFalse
            Complete-TestJob -Job $new -Output @([pscustomobject]@{ Id = 'amd-ulps-off'; Estado = 'aplicado'; Fonte = 'detect' })
            (Get-AkariGpuState).Ajustes[0]['Estado'] | Should -Be 'aplicado'
            @($script:StubJobs | Where-Object { $_.Name -eq 'gpu-amd-estado' }).Count | Should -Be 2
        }

        It 'Abrir o Adrenalin starts it, but only logs [simulacao] in -DryRun' {
            Mock Get-AkariGpuAdrenalinPath { 'C:\Program Files\AMD\CNext\CNext\RadeonSoftware.exe' }
            Mock Start-Process {}
            $script:StubRuntime.DryRun = $true
            $UI.Gpu_AbrirAdrenalin.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            Should -Invoke Start-Process -Times 0 -Exactly
            Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'gpu.amd.adrenalinSimulado' }
            @($script:StubLogCalls | Where-Object { $_.Message -eq 'log.msg.atalho|AMD Software' -and $_.Simulado }).Count | Should -Be 1
            $script:StubRuntime.DryRun = $false
            Open-AkariGpuAdrenalin
            Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -like '*RadeonSoftware.exe' }
        }

        It 'looks for the Adrenalin under the Program Files folder of the system' {
            $root = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -eq (Join-Path $root 'AMD\CNext\CNext\RadeonSoftware.exe') }
            & (Get-Command Get-AkariGpuAdrenalinPath -CommandType Function).ScriptBlock | Should -Be (Join-Path $root 'AMD\CNext\CNext\RadeonSoftware.exe')
        }

        It 'shows Abrir o Adrenalin only when it is installed' {
            Mock Get-AkariGpuAdrenalinPath { 'C:\Program Files\AMD\CNext\CNext\RadeonSoftware.exe' }
            Sync-AkariGpuPage
            $UI.Gpu_AbrirAdrenalin.Visibility | Should -Be 'Visible'
        }
    }

    Context 'Intel or no GPU' {
        It 'shows the empty state without footer, and the button opens Tweaks' {
            Mock Invoke-AkariNavigation {}
            (Get-AkariShellState).SystemInfo = [pscustomobject]@{ Gpus = @(Get-TestGpu -Nome 'Intel(R) UHD Graphics' -Fabricante 'intel'); GpuPrincipal = $null }
            Sync-AkariGpuPage
            (Get-AkariGpuState).Modo | Should -Be 'vazio'
            $UI.Gpu_Vazio.Visibility | Should -Be 'Visible'
            $UI.Gpu_Topo.Visibility | Should -Be 'Collapsed'
            $UI.Gpu_Rodape.Visibility | Should -Be 'Collapsed'
            $UI.Gpu_Subtitulo.Text | Should -Be (Get-AkariShellTestString -Key 'gpu.subtitulo.nenhuma')
            $script:StubJobs.Count | Should -Be 0
            $UI.Gpu_AbrirTweaks.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            Should -Invoke Invoke-AkariNavigation -Times 1 -Exactly -ParameterFilter { $Name -eq 'Tweaks' }
        }
    }

    It 'Enter reads the page again; the page has no Exit (nothing runs while hidden)' {
        (Get-AkariShellState).SystemInfo = [pscustomobject]@{ Gpus = @(Get-TestGpu -Nome 'NVIDIA X' -Fabricante 'nvidia'); GpuPrincipal = $null }
        Enter-AkariGpuPage
        (Get-AkariGpuState).Modo | Should -Be 'nvidia'
        Get-TestJob -Name 'gpu-detalhes' | Should -Not -BeNullOrEmpty
        Get-Command -Name 'Exit-AkariGpuPage' -CommandType Function -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        (Get-AkariGpuState).ContainsKey('Visible') | Should -BeFalse
    }
}
