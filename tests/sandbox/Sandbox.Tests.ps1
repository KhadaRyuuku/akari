#Requires -Version 5.1
# Pester 5 - tests/sandbox: the kit is well formed and refuses to run outside Windows Sandbox.
# Nothing here opens the Sandbox or changes Windows.

BeforeAll {
    $script:Dir = $PSScriptRoot
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
}

Describe 'Windows Sandbox kit' {
    It 'Akari.wsb is valid XML, maps the repository read-only and starts the app' {
        $xml = [xml][System.IO.File]::ReadAllText((Join-Path $script:Dir 'Akari.wsb'))
        $maps = @($xml.Configuration.MappedFolders.MappedFolder)
        $maps.Count | Should -Be 1
        $maps[0].ReadOnly | Should -Be 'true'
        $maps[0].SandboxFolder | Should -Be 'C:\Akari\repo'
        $xml.Configuration.LogonCommand.Command | Should -Be 'cmd.exe /c C:\Akari\repo\tests\sandbox\Logon.cmd App'
    }

    It 'Start-AkariSandbox -NoStart writes the .wsb of <Modo>: repository read-only, only the results writable' -ForEach @(@{ Modo = 'App' }, @{ Modo = 'Presets' }, @{ Modo = 'Interface' }) {
        $file = & (Join-Path $script:Dir 'Start-AkariSandbox.ps1') -Modo $Modo -NoStart
        $file | Should -BeLike (Join-Path $script:RepoRoot 'TestResults\sandbox\*.wsb')
        $xml = [xml][System.IO.File]::ReadAllText($file)
        $maps = @($xml.Configuration.MappedFolders.MappedFolder)
        $maps[0].HostFolder | Should -Be $script:RepoRoot
        $maps[0].ReadOnly | Should -Be 'true'
        $maps[1].HostFolder | Should -Be (Join-Path $script:RepoRoot 'TestResults\sandbox')
        $maps[1].ReadOnly | Should -Be 'false'
        $xml.Configuration.LogonCommand.Command | Should -Be ('cmd.exe /c C:\Akari\repo\tests\sandbox\Logon.cmd ' + $Modo)
    }

    It 'Start-AkariSandbox leaves the .NET runtime DLLs of this PC where Logon.cmd looks for them' {
        $null = & (Join-Path $script:Dir 'Start-AkariSandbox.ps1') -NoStart
        $here = @(Get-ChildItem -Path (Join-Path ([Environment]::SystemDirectory) '*_clr0400.dll') | ForEach-Object { $_.Name })
        $here.Count | Should -BeGreaterThan 0
        @(Get-ChildItem -LiteralPath (Join-Path $script:RepoRoot 'TestResults\dotnet') | ForEach-Object { $_.Name } | Where-Object { $here -contains $_ }).Count | Should -Be $here.Count
        [System.IO.File]::ReadAllText((Join-Path $script:Dir 'Logon.cmd')) | Should -BeLike '*(C:\Akari\repo\TestResults\dotnet\*_clr0400.dll)*'
    }

    It 'Logon.cmd refuses to run here, before it copies or starts anything' {
        $file = Join-Path $script:Dir 'Logon.cmd'
        $out = & (Join-Path ([Environment]::SystemDirectory) 'cmd.exe') /d /c $file App
        $LASTEXITCODE | Should -Be 1
        $out | Should -BeLike '*only runs inside Windows Sandbox*'
        $text = [System.IO.File]::ReadAllText($file)
        $guard = $text.IndexOf('if /i not "%USERNAME%"=="WDAGUtilityAccount" goto refuse')
        $guard | Should -BeGreaterThan 0
        foreach ($action in 'copy /y', 'powershell.exe" -NoProfile') { $text.IndexOf($action) | Should -BeGreaterThan $guard }
    }

    It 'Invoke-InSandbox knows this is not the Sandbox and refuses to run' {
        $script = Join-Path $script:Dir 'Invoke-InSandbox.ps1'
        & $script -CheckOnly | Should -BeFalse
        { & $script -Modo Presets } | Should -Throw '*only runs inside Windows Sandbox*'
        { & $script -Modo App } | Should -Throw '*only runs inside Windows Sandbox*'
        { & $script -Modo Interface } | Should -Throw '*only runs inside Windows Sandbox*'
        $start = [System.IO.File]::ReadAllText((Join-Path $script:Dir 'Invoke-InterfaceTest.ps1'))
        $guard = $start.IndexOf('if (-not (Test-AkariSandbox)) { throw')
        $guard | Should -BeGreaterThan 0
        foreach ($action in 'Add-Type', 'Start-Process', 'Invoke()') { $start.IndexOf($action) | Should -BeGreaterThan $guard }
    }

    Context 'report and snapshot (functions read from the script, which itself does not run)' {
        BeforeAll {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:Dir 'Invoke-InSandbox.ps1'), [ref]$null, [ref]$null)
            foreach ($name in 'ConvertTo-SandboxReportText', 'Get-SandboxSnapshot') {
                $f = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
                . ([scriptblock]::Create($f.Extent.Text))
            }
            function Get-AkariRegistryValue { param([string]$Path, [string]$Name) $null = $Path, $Name; [pscustomobject]@{ Existe = $true; Tipo = 'DWord'; Valor = 1 } }
            function Get-AkariServiceState { param([string]$Name) $null = $Name; [pscustomobject]@{ Existe = $false; Startup = $null } }
            function Get-AkariTweakState { param([object[]]$Tweak) $null = $Tweak; [pscustomobject]@{ Estado = 'aplicado'; OpcaoAtiva = 'google' } }
            function Get-TestRow {
                param([string]$Lote, [string[]]$NaoVoltaram = @(), [string]$Falha)
                [pscustomobject]@{ Lote = $Lote; Itens = 2; Aplicar = 'sucesso'; Ok = 2; Pulados = 0; ErrosAplicar = @(); Mudaram = 3; Desfazer = 'sucesso'; ErrosDesfazer = @(); NaoVoltaram = $NaoVoltaram; Falha = $Falha; Aplicados = @('a', 'b') }
            }
        }

        It 'says OK only when every batch finished and everything is back' {
            $left = @(@{ Titulo = 'Recusados'; Lista = @('x (motivo)', 'y (motivo)') }, @{ Titulo = 'Vazio'; Lista = @() })
            $ok = ConvertTo-SandboxReportText -Report @((Get-TestRow -Lote 'seguro'), (Get-TestRow -Lote 'gamer')) -NotProved $left -Finished $true
            $ok | Should -Match 'Resultado: OK\*\*: 2 tweaks aplicados e desfeitos, com cada valor conferido no Windows. 2 nao foram provados'
            $ok | Should -Match '## Recusados\r\n\r\n- x \(motivo\)\r\n- y \(motivo\)'
            $ok | Should -Not -Match 'Vazio'
            ConvertTo-SandboxReportText -Report @((Get-TestRow -Lote 'seguro')) -NotProved @() -Finished $false | Should -Match 'Resultado: INCOMPLETO'
            ConvertTo-SandboxReportText -Report @((Get-TestRow -Lote 'gamer' -NaoVoltaram 'a: 1 -> 2')) -NotProved @() -Finished $true | Should -Match 'FALHOU\*\* em gamer'
            ConvertTo-SandboxReportText -Report @((Get-TestRow -Lote 'extremo' -Falha 'boom')) -NotProved @() -Finished $true | Should -Match '## extremo: parou com erro\r\n\r\n- boom'
        }

        It 'the snapshot leaves out ps1 items without detect: their state is only history' {
            $map = Get-SandboxSnapshot -Tweak @(
                [pscustomobject]@{ id = 'r'; tipo = 'registry'; registry = @([pscustomobject]@{ path = 'HKLM:\X'; name = 'v' }) },
                [pscustomobject]@{ id = 's'; tipo = 'service'; servicos = @([pscustomobject]@{ nome = 'Svc' }) },
                [pscustomobject]@{ id = 'com'; tipo = 'ps1'; reversivel = $true; detect = 'tweaks/com.detect.ps1' },
                [pscustomobject]@{ id = 'sem'; tipo = 'ps1'; reversivel = $true })
            @($map.Keys | Sort-Object) -join ',' | Should -Be 'HKLM:\X|v,service|Svc,state|com'
            $map['state|com'] | Should -Be 'aplicado/google'
        }
    }

    It 'the tweaks the kit may leave out exist in the manifest and it loads the modules of main.ps1' {
        $text = [System.IO.File]::ReadAllText((Join-Path $script:Dir 'Invoke-InSandbox.ps1'))
        $ids = @([regex]::Match($text, "foreach \(\`$id in ([^)]+)\)").Groups[1].Value -split ', ' | ForEach-Object { $_.Trim("'") }) + 'usb-hid-energia-off'
        $ids.Count | Should -Be 7
        $known = @(([System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'config\tweaks.json')) | ConvertFrom-Json).tweaks | ForEach-Object { $_.id })
        @($ids | Where-Object { $known -notcontains $_ }) -join ', ' | Should -BeNullOrEmpty
        $main = [regex]::Match([System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'src\main.ps1')), "\`$coreModules = @\(([^)]+)\)").Groups[1].Value
        [regex]::Match($text, "foreach \(\`$module in ([^)]+)\)").Groups[1].Value | Should -Be ($main -replace ", 'Backdrop'", '')
    }

    It 'the refusal comes before anything that copies, loads or changes' {
        $text = [System.IO.File]::ReadAllText((Join-Path $script:Dir 'Invoke-InSandbox.ps1'))
        $guard = $text.IndexOf('if (-not $inside) { throw')
        $guard | Should -BeGreaterThan 0
        foreach ($action in 'Copy-Item', 'Start-Process', 'File]::Delete', 'Initialize-AkariPath', 'Invoke-AkariTweakBatch') {
            $text.IndexOf($action) | Should -BeGreaterThan $guard
        }
    }
}
