#Requires -Version 5.1
# Pester 5 - src/core/Nvidia.ps1. The Profile Inspector is never run: process start,
# download and export are mocked; only fake files in TestDrive are touched.

BeforeAll {
    $script:Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . (Join-Path $PSScriptRoot '_CoreStubs.ps1')
    . (Join-Path $script:Repo 'src\core\Net.ps1')
    . (Join-Path $script:Repo 'src\core\Stats.ps1')
    . (Join-Path $script:Repo 'src\core\Winget.ps1')
    . (Join-Path $script:Repo 'src\core\Nvidia.ps1')

    function Write-TestToolJson {
        param([string]$Root)
        $dir = Join-Path $Root 'assets\tools\nvidiaProfileInspector'
        [void](New-Item -ItemType Directory -Path $dir -Force)
        $json = '{ "id": "nvidiaProfileInspector", "nome": "NVIDIA Profile Inspector", "versao": "3.0.2.3",' +
        ' "url": "https://github.com/Orbmu2k/nvidiaProfileInspector/releases/download/v3.0.2.3/nvidiaProfileInspector.zip",' +
        ' "sha256": "e2d12f0956377efd0021bf5b1f63e5b05ecd6732a311274db679dbe598ad4e61", "exe": "nvidiaProfileInspector.exe",' +
        ' "licenca": "MIT", "site": "https://github.com/Orbmu2k/nvidiaProfileInspector" }'
        [System.IO.File]::WriteAllText((Join-Path $dir 'tool.json'), $json)
    }
}

Describe 'Nvidia.ps1' {
    BeforeEach {
        Initialize-AkariTestStub -Root $TestDrive
        Remove-Variable -Name AkariGpuLogged -Scope Script -ErrorAction SilentlyContinue
        $script:Info = [pscustomobject]@{ Gpus = @(
                [pscustomobject]@{ Nome = 'Intel(R) UHD Graphics'; Fabricante = 'intel'; VramGB = 2; Driver = '32.0.101.7092' }
                [pscustomobject]@{ Nome = 'NVIDIA GeForce RTX 3050'; Fabricante = 'nvidia'; VramGB = 6; Driver = '621.47' }
            ) }
    }

    Context 'Get-AkariGpuInfo' {
        It 'prefers NVIDIA and reads the driver from nvidia-smi' {
            Mock Get-AkariInternalNvidiaSmiPath { 'C:\Windows\System32\nvidia-smi.exe' }
            Mock Invoke-AkariInternalExe { [pscustomobject]@{ ExitCode = 0; Texto = ''; Saida = @('566.36'); TimedOut = $false } }
            $g = Get-AkariGpuInfo -SystemInfo $script:Info
            $g.Fabricante | Should -Be 'nvidia'
            $g.Nome | Should -Be 'NVIDIA GeForce RTX 3050'
            $g.VramGB | Should -Be 6
            $g.Driver | Should -Be '566.36'
            @($g.Gpus).Count | Should -Be 2
            Should -Invoke Invoke-AkariInternalExe -ParameterFilter { ($ArgumentList -join ' ') -eq '--query-gpu=driver_version --format=csv,noheader' }
            $script:AkariStubLog[0].Message | Should -Be 'log.msg.gpu.detectada|NVIDIA GeForce RTX 3050|566.36'
            [void](Get-AkariGpuInfo -SystemInfo $script:Info)
            $script:AkariStubLog.Count | Should -Be 1
        }

        It 'keeps the WMI driver when nvidia-smi is missing or fails' {
            Mock Get-AkariInternalNvidiaSmiPath { $null }
            (Get-AkariGpuInfo -SystemInfo $script:Info).Driver | Should -Be '621.47'
            Mock Get-AkariInternalNvidiaSmiPath { 'C:\x\nvidia-smi.exe' }
            Mock Invoke-AkariInternalExe { throw 'NVML error' }
            (Get-AkariGpuInfo -SystemInfo $script:Info).Driver | Should -Be '621.47'
        }

        It 'reports AMD, Intel or none' {
            $amd = [pscustomobject]@{ Gpus = @([pscustomobject]@{ Nome = 'Radeon'; Fabricante = 'amd'; VramGB = 8; Driver = '31.0' }) }
            (Get-AkariGpuInfo -SystemInfo $amd).Fabricante | Should -Be 'amd'
            Mock Get-AkariSystemInfo { [pscustomobject]@{ Gpus = @() } }
            $n = Get-AkariGpuInfo
            $n.Fabricante | Should -Be 'nenhuma'
            $n.Nome | Should -BeNullOrEmpty
        }

        It 'finds nvidia-smi only by absolute path' {
            Mock Test-AkariInternalFile { $false }
            Get-AkariInternalNvidiaSmiPath | Should -BeNullOrEmpty
            Mock Test-AkariInternalFile { $true }
            Get-AkariInternalNvidiaSmiPath | Should -Be (Join-Path $env:SystemRoot 'System32\nvidia-smi.exe')
        }
    }

    Context 'Profile Inspector location and install' {
        BeforeEach {
            foreach ($d in 'assets', 'tools') {
                $p = Join-Path $TestDrive $d
                if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force }
            }
        }

        It 'is missing without tool.json and exe' {
            $p = Get-AkariProfileInspector
            $p.Disponivel | Should -BeFalse
            $p.Fixado | Should -BeNullOrEmpty
        }

        It 'finds the downloaded 3.x exe' {
            Write-TestToolJson -Root $TestDrive
            $exe = Join-Path $TestDrive 'tools\nvidiaProfileInspector\3.0.2.3\nvidiaProfileInspector.exe'
            [void](New-Item -ItemType File -Path $exe -Force)
            Mock Get-AkariInternalFileVersion { [version]'3.0.2.3' }
            $p = Get-AkariProfileInspector
            $p.Disponivel | Should -BeTrue
            $p.Caminho | Should -Be $exe
            $p.Versao | Should -Be ([version]'3.0.2.3')
            $p.Silencioso | Should -BeTrue
            Mock Get-AkariInternalFileVersion { [version]'3.0.1.7' }
            (Get-AkariProfileInspector).Silencioso | Should -BeFalse -Because 'it always opens its window'
            $p.Fixado.versao | Should -Be '3.0.2.3'
        }

        It 'finds an embedded 2.x exe as silent' {
            $exe = Join-Path $TestDrive 'assets\tools\nvidiaProfileInspector\nvidiaProfileInspector.exe'
            [void](New-Item -ItemType File -Path $exe -Force)
            Mock Get-AkariInternalFileVersion { [version]'2.4.0.34' }
            $p = Get-AkariProfileInspector
            $p.Caminho | Should -Be $exe
            $p.Silencioso | Should -BeTrue
        }

        It 'warns about an unreadable tool.json' {
            $dir = Join-Path $TestDrive 'assets\tools\nvidiaProfileInspector'
            [void](New-Item -ItemType Directory -Path $dir -Force)
            [System.IO.File]::WriteAllText((Join-Path $dir 'tool.json'), '{ broken')
            Get-AkariInternalInspectorTool | Should -BeNullOrEmpty
            $script:AkariStubLog[-1].Level | Should -Be 'AVISO'
        }

        It 'reads file versions' {
            (Get-AkariInternalFileVersion -Path (Get-AkariInternalPowerShellPath)).Major | Should -Be 10
            Get-AkariInternalFileVersion -Path (Join-Path $TestDrive 'none.exe') | Should -BeNullOrEmpty
        }

        It 'downloads, checks and extracts the pinned zip' {
            Write-TestToolJson -Root $TestDrive
            Mock Invoke-AkariDownload {
                $dir = Split-Path -Parent $Destination
                [void](New-Item -ItemType Directory -Path $dir -Force)
                Add-Type -AssemblyName System.IO.Compression.FileSystem
                $src = Join-Path $TestDrive 'zipsrc'
                [void](New-Item -ItemType Directory -Path $src -Force)
                [System.IO.File]::WriteAllText((Join-Path $src 'nvidiaProfileInspector.exe'), 'exe')
                if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination }
                [System.IO.Compression.ZipFile]::CreateFromDirectory($src, $Destination)
                [pscustomobject]@{ Ok = $true; Caminho = $Destination; Sha256 = $Sha256; Erro = $null; Simulado = $false }
            }
            $r = Install-AkariProfileInspector
            $r.Ok | Should -BeTrue
            $r.Caminho | Should -Be (Join-Path $TestDrive 'tools\nvidiaProfileInspector\3.0.2.3\nvidiaProfileInspector.exe')
            Test-Path -LiteralPath $r.Caminho | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $TestDrive 'tools\downloads\nvidiaProfileInspector_3.0.2.3.zip') | Should -BeFalse
            Should -Invoke Invoke-AkariDownload -ParameterFilter { $Sha256 -eq 'e2d12f0956377efd0021bf5b1f63e5b05ecd6732a311274db679dbe598ad4e61' }
            $r2 = Install-AkariProfileInspector
            $r2.Ok | Should -BeTrue
        }

        It 'fails when the zip has no exe or the download fails' {
            Write-TestToolJson -Root $TestDrive
            Mock Invoke-AkariDownload {
                $dir = Split-Path -Parent $Destination
                [void](New-Item -ItemType Directory -Path $dir -Force)
                Add-Type -AssemblyName System.IO.Compression.FileSystem
                $src = Join-Path $TestDrive 'vazio'
                [void](New-Item -ItemType Directory -Path $src -Force)
                [System.IO.File]::WriteAllText((Join-Path $src 'readme.txt'), 'x')
                if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination }
                [System.IO.Compression.ZipFile]::CreateFromDirectory($src, $Destination)
                [pscustomobject]@{ Ok = $true; Caminho = $Destination; Sha256 = $Sha256; Erro = $null; Simulado = $false }
            }
            $r = Install-AkariProfileInspector
            $r.Ok | Should -BeFalse
            $r.Erro | Should -BeLike '*not found in the zip'
            Test-Path -LiteralPath (Join-Path $TestDrive 'tools\nvidiaProfileInspector\3.0.2.3.tmp') | Should -BeFalse
            Mock Invoke-AkariDownload { [pscustomobject]@{ Ok = $false; Caminho = $null; Sha256 = $null; Erro = 'hash'; Simulado = $false } }
            (Install-AkariProfileInspector).Erro | Should -Be 'hash'
        }

        It 'rejects an invalid tool.json before the DryRun gate' {
            Write-TestToolJson -Root $TestDrive
            $f = Join-Path $TestDrive 'assets\tools\nvidiaProfileInspector\tool.json'
            $j = [System.IO.File]::ReadAllText($f).Replace('"nvidiaProfileInspector.exe"', '"..\\evil.exe"')
            [System.IO.File]::WriteAllText($f, $j)
            Mock Invoke-AkariDownload { }
            $script:AkariStubDryRun = $true
            $r = Install-AkariProfileInspector
            $r.Erro | Should -Be 'log.msg.manifesto.itemInvalido|tool.json|nvidiaProfileInspector|exe'
            $r.Simulado | Should -BeFalse
            [System.IO.File]::WriteAllText($f, $j.Replace('"..\\evil.exe"', '"nvidiaProfileInspector.exe"').Replace('https://github.com', 'http://github.com'))
            (Install-AkariProfileInspector).Erro | Should -BeLike '*|url'
            Should -Invoke Invoke-AkariDownload -Times 0
        }

        It 'never builds the Inspector path from an invalid tool.json' {
            Write-TestToolJson -Root $TestDrive
            $f = Join-Path $TestDrive 'assets\tools\nvidiaProfileInspector\tool.json'
            $good = [System.IO.File]::ReadAllText($f)
            [void](New-Item -ItemType File -Path (Join-Path $TestDrive 'tools\nvidiaProfileInspector\3.0.2.3\nvidiaProfileInspector.exe') -Force)
            [void](New-Item -ItemType File -Path (Join-Path $TestDrive 'assets\tools\nvidiaProfileInspector\nvidiaProfileInspector.exe') -Force)
            Mock Get-AkariInternalFileVersion { [version]'3.0.2.3' }
            (Get-AkariProfileInspector).Disponivel | Should -BeTrue
            foreach ($bad in @(
                    $good.Replace('"nvidiaProfileInspector.exe"', '"..\\..\\evil.exe"'),
                    $good.Replace('"nvidiaProfileInspector.exe"', '"sub/../nvidiaProfileInspector.exe"'),
                    $good.Replace('"3.0.2.3"', '"..\\.."'),
                    $good.Replace('https://github.com', 'http://github.com'))) {
                [System.IO.File]::WriteAllText($f, $bad)
                $p = Get-AkariProfileInspector
                $p.Disponivel | Should -BeFalse
                $p.Caminho | Should -BeNullOrEmpty
            }
        }

        It 'Get-AkariInternalInspectorToolProblem names the first invalid field' {
            Write-TestToolJson -Root $TestDrive
            $tool = Get-AkariInternalInspectorTool
            Get-AkariInternalInspectorToolProblem -Tool $tool | Should -BeNullOrEmpty
            $tool.exe = 'a/../b.exe'
            Get-AkariInternalInspectorToolProblem -Tool $tool | Should -Be 'exe'
            $tool.versao = '3'
            Get-AkariInternalInspectorToolProblem -Tool $tool | Should -Be 'versao'
        }

        It 'simulates in DryRun and fails without tool.json' {
            (Install-AkariProfileInspector).Erro | Should -Be 'tool.json'
            Write-TestToolJson -Root $TestDrive
            Mock Invoke-AkariDownload { }
            $script:AkariStubDryRun = $true
            $r = Install-AkariProfileInspector
            $r.Simulado | Should -BeTrue
            Should -Invoke Invoke-AkariDownload -Times 0
            @($script:AkariStubLog | Where-Object { $_.Simulado }).Count | Should -Be 1
        }
    }

    Context 'Export-AkariNvidiaProfile' {
        BeforeEach {
            $script:NpiDir = Join-Path $TestDrive 'npi'
            [void](New-Item -ItemType Directory -Path $script:NpiDir -Force)
            $script:Npi = [pscustomobject]@{ Disponivel = $true; Caminho = (Join-Path $script:NpiDir 'nvidiaProfileInspector.exe'); Versao = [version]'3.0.2.3'; Silencioso = $false; Fixado = $null }
            Mock Get-AkariProfileInspector { $script:Npi }
            $script:Dest = Join-Path $TestDrive ('backups\s' + [guid]::NewGuid().ToString('N') + '\perfil.nip')
        }

        It 'runs -exportCustomized hidden and moves the file' {
            Mock Invoke-AkariInternalWaitProcess {
                [System.IO.File]::WriteAllText((Join-Path $script:NpiDir 'CustomProfiles_2026-12-16_10-00-00.nip'), '<xml/>')
                [pscustomobject]@{ ExitCode = 0; TimedOut = $false }
            }
            $r = Export-AkariNvidiaProfile -Destination $script:Dest
            $r.Ok | Should -BeTrue
            Test-Path -LiteralPath $script:Dest | Should -BeTrue
            @(Get-ChildItem -LiteralPath $script:NpiDir -Filter '*.nip').Count | Should -Be 0
            Should -Invoke Invoke-AkariInternalWaitProcess -ParameterFilter { $ArgumentList -contains '-exportCustomized' -and $Hidden -and $KillOnTimeout -and $TimeoutSeconds -eq 60 }
        }

        It 'fails without a new file, on timeout, on 2.x and without the Inspector' {
            Mock Invoke-AkariInternalWaitProcess { [pscustomobject]@{ ExitCode = 0; TimedOut = $false } }
            (Export-AkariNvidiaProfile -Destination $script:Dest).Erro | Should -Be '-exportCustomized: no file'
            Mock Invoke-AkariInternalWaitProcess { [pscustomobject]@{ ExitCode = $null; TimedOut = $true } }
            (Export-AkariNvidiaProfile -Destination $script:Dest).Erro | Should -Be 'log.msg.gpu.timeout|60'
            Mock Invoke-AkariInternalWaitProcess { throw 'cannot start' }
            (Export-AkariNvidiaProfile -Destination $script:Dest).Erro | Should -Be 'cannot start'
            $script:Npi.Versao = [version]'2.4.0.34'
            (Export-AkariNvidiaProfile -Destination $script:Dest).Erro | Should -Be '-exportCustomized'
            $script:Npi.Disponivel = $false
            (Export-AkariNvidiaProfile -Destination $script:Dest).Erro | Should -Be 'log.msg.gpu.inspectorAusente'
        }

        It 'simulates in DryRun and stops when canceled' {
            Mock Invoke-AkariInternalWaitProcess { }
            $script:AkariStubDryRun = $true
            (Export-AkariNvidiaProfile -Destination $script:Dest).Simulado | Should -BeTrue
            $script:AkariStubDryRun = $false
            Mock Test-AkariAsyncCancel { $true }
            (Export-AkariNvidiaProfile -Destination $script:Dest -Job ([pscustomobject]@{ Id = 1 })).Erro | Should -Be 'canceled'
            Should -Invoke Invoke-AkariInternalWaitProcess -Times 0
        }
    }

    Context 'Import-AkariNvidiaProfile' {
        BeforeEach {
            $script:Nip = Join-Path $TestDrive 'Akari V2.nip'
            [System.IO.File]::WriteAllText($script:Nip, '<xml/>')
            $script:Npi = [pscustomobject]@{ Disponivel = $true; Caminho = 'C:\npi\nvidiaProfileInspector.exe'; Versao = [version]'3.0.2.3'; Silencioso = $false; Fixado = $null }
            Mock Get-AkariProfileInspector { $script:Npi }
            Mock Get-AkariGpuInfo { [pscustomobject]@{ Fabricante = 'nvidia'; Gpus = $script:Info.Gpus } }
            Mock Get-AkariRunningGame { @() }
            Mock Export-AkariNvidiaProfile { [pscustomobject]@{ Ok = $true; Caminho = $Destination; Erro = $null; Simulado = $false } }
            Mock Save-AkariBackupSession { $Session.Id }
            Mock Invoke-AkariInternalWaitProcess { [pscustomobject]@{ ExitCode = 0; TimedOut = $false } }
        }

        It 'imports silently on 3.0.2.3 (<Modo>) and checks the result in the driver' -ForEach @(
            @{ Modo = 'mesclar'; Chave = '-mergeImport' }
            @{ Modo = 'substituir'; Chave = '-replaceImport' }
        ) {
            $script:Npi.Silencioso = $true
            $nip = '<?xml version="1.0" encoding="utf-16"?><ArrayOfProfile><Profile><Settings><ProfileSetting><SettingID>1</SettingID><SettingValue>7</SettingValue></ProfileSetting></Settings></Profile></ArrayOfProfile>'
            [System.IO.File]::WriteAllText($script:Nip, $nip)
            $script:Exportado = $nip.Replace('<Profile>', '<Profile><ProfileName>Base Profile</ProfileName>')
            Mock Export-AkariNvidiaProfile {
                if ($SemLog) { [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $Destination)); [System.IO.File]::WriteAllText($Destination, $script:Exportado); $script:Copia = $Destination }
                [pscustomobject]@{ Ok = $true; Caminho = $Destination; Erro = $null; Simulado = $false }
            }
            $r = Import-AkariNvidiaProfile -Path $script:Nip -PerfilId 'akari-v2' -Modo $Modo
            $r.Status | Should -Be 'ok'
            $r.PerfilAtivo.Id | Should -Be 'akari-v2'
            Should -Invoke Invoke-AkariInternalWaitProcess -Times 1 -Exactly -ParameterFilter { ($ArgumentList -join '|') -eq ('-silentImport|' + $Chave + '|' + $script:Nip) -and $Hidden -and $KillOnTimeout }
            $r.Mensagens | Should -Contain 'log.msg.gpu.conferido|1'
            [System.IO.File]::Exists($script:Copia) | Should -BeFalse

            # The Inspector exits with 0 even when a profile fails: another value in the driver is an error
            $script:Exportado = $script:Exportado.Replace('>7<', '>8<')
            $r = Import-AkariNvidiaProfile -Path $script:Nip -PerfilId 'akari-v2' -Modo $Modo
            $r.Status | Should -Be 'erro'
            $r.Erro | Should -Be 'log.msg.gpu.naoEntrou|1|1'
            $r.PerfilAtivo | Should -BeNullOrEmpty
            $script:AkariStubHistory[-1].status | Should -Be 'erro'
        }

        It 'a setting equal to the NVIDIA default is not in the export: AVISO, not an error' {
            $script:Npi.Silencioso = $true
            $um = '<ProfileSetting><SettingID>1</SettingID><SettingValue>7</SettingValue></ProfileSetting>'
            [System.IO.File]::WriteAllText($script:Nip, '<ArrayOfProfile><Profile><Settings>' + $um + $um.Replace('>1<', '>2<') + '</Settings></Profile></ArrayOfProfile>')
            Mock Export-AkariNvidiaProfile {
                if ($SemLog) { [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $Destination)); [System.IO.File]::WriteAllText($Destination, '<ArrayOfProfile><Profile><ProfileName>Base Profile</ProfileName><Settings><ProfileSetting><SettingID>1</SettingID><SettingValue>7</SettingValue></ProfileSetting></Settings></Profile></ArrayOfProfile>') }
                [pscustomobject]@{ Ok = $true; Caminho = $Destination; Erro = $null; Simulado = $false }
            }
            $r = Import-AkariNvidiaProfile -Path $script:Nip
            $r.Status | Should -Be 'ok'
            $r.Mensagens | Should -Contain 'log.msg.gpu.ausentes|1|2'
        }

        It 'says so when the import could not be checked' {
            $script:Npi.Silencioso = $true
            Mock Export-AkariNvidiaProfile { [pscustomobject]@{ Ok = (-not $SemLog); Caminho = $Destination; Erro = 'x'; Simulado = $false } }
            $r = Import-AkariNvidiaProfile -Path $script:Nip
            $r.Status | Should -Be 'ok'
            $r.Mensagens | Should -Contain 'log.msg.gpu.semConferencia|x'
            @($script:AkariStubLog | Where-Object { $_.Level -eq 'OK' }).Count | Should -Be 0
        }

        It 'imports with a visible 3.x window, honest AVISO and returns PerfilAtivo' {
            $r = Import-AkariNvidiaProfile -Path $script:Nip -PerfilId 'akari-v2'
            $r.Status | Should -Be 'ok'
            $r.Prefixo | Should -Be 'gpu'
            $r.Acao | Should -Be 'gpu'
            $r.Id | Should -Be 'akari-v2'
            $r.PerfilAtivo.Id | Should -Be 'akari-v2'
            $r.PerfilAtivo.Data | Should -Not -BeNullOrEmpty
            Should -Invoke Invoke-AkariInternalWaitProcess -ParameterFilter { $ArgumentList.Count -eq 1 -and $ArgumentList[0] -eq $script:Nip -and -not $Hidden -and $TimeoutSeconds -eq 300 -and -not $KillOnTimeout }
            Should -Invoke Export-AkariNvidiaProfile -ParameterFilter { $Destination -eq (Join-Path $TestDrive 'backups\2026-12-16_1200\perfil.nip') }
            Should -Invoke Save-AkariBackupSession -ParameterFilter { $Session.nip -eq 'perfil.nip' -and $Session.perfilImportado -eq 'akari-v2' }
            ($script:AkariStubLog | Where-Object { $_.Message -like 'log.msg.gpu.janela*' }).Level | Should -Be 'AVISO'
            @($script:AkariStubLog | Where-Object { $_.Level -eq 'OK' }).Count | Should -Be 0
            $h = $script:AkariStubHistory[0]
            $h.acao | Should -Be 'gpu-importar'
            $h.status | Should -Be 'sucesso'
            $h.sessaoBackup | Should -Be '2026-12-16_1200'
            $script:AkariStubSettings.Count | Should -Be 0
        }

        It 'imports silently on 2.x' {
            $script:Npi.Versao = [version]'2.4.0.34'
            $script:Npi.Silencioso = $true
            $r = Import-AkariNvidiaProfile -Path $script:Nip
            $r.Status | Should -Be 'ok'
            $r.Id | Should -Be 'Akari V2.nip'
            $r.PerfilAtivo | Should -BeNullOrEmpty
            Should -Invoke Invoke-AkariInternalWaitProcess -ParameterFilter { $ArgumentList[0] -eq '-silentImport' -and $Hidden -and $KillOnTimeout -and $TimeoutSeconds -eq 60 }
            ($script:AkariStubLog | Where-Object { $_.Message -like 'log.msg.gpu.importado*' }).Level | Should -Be 'OK'
        }

        It 'reports timeout and exit codes as errors in the history' {
            Mock Invoke-AkariInternalWaitProcess { [pscustomobject]@{ ExitCode = $null; TimedOut = $true } }
            $r = Import-AkariNvidiaProfile -Path $script:Nip -PerfilId 'akari-v2'
            $r.Status | Should -Be 'erro'
            $r.Erro | Should -Be 'log.msg.gpu.timeout|300'
            $r.PerfilAtivo | Should -BeNullOrEmpty
            $script:AkariStubHistory[0].status | Should -Be 'erro'
            $script:AkariStubHistory[0].itens[0].mensagem | Should -Be 'log.msg.gpu.timeout|300'
            Mock Invoke-AkariInternalWaitProcess { [pscustomobject]@{ ExitCode = 2; TimedOut = $false } }
            (Import-AkariNvidiaProfile -Path $script:Nip).Erro | Should -Be 'log.msg.script.codigo|nvidiaProfileInspector.exe|2'
        }

        It 'goes on with AVISO when the backup export fails, and warns about games' {
            Mock Export-AkariNvidiaProfile { [pscustomobject]@{ Ok = $false; Caminho = $null; Erro = '-exportCustomized'; Simulado = $false } }
            Mock Get-AkariRunningGame { @('Counter-Strike 2', 'VALORANT') }
            $r = Import-AkariNvidiaProfile -Path $script:Nip -PerfilId 'akari-v2'
            $r.Status | Should -Be 'ok'
            $r.Mensagens | Should -Contain 'log.msg.gpu.semExportacao|-exportCustomized'
            $r.Mensagens | Should -Contain 'log.msg.gpu.jogoAberto|Counter-Strike 2, VALORANT'
            Should -Invoke Save-AkariBackupSession -Times 0
            $script:AkariStubHistory[0].sessaoBackup | Should -BeNullOrEmpty
        }

        It 'refuses to import while the Inspector is open' {
            Mock Get-Process { [pscustomobject]@{ MainWindowHandle = [System.IntPtr]42 } } -ParameterFilter { $Name -eq 'nvidiaProfileInspector' }
            (Import-AkariNvidiaProfile -Path $script:Nip).Erro | Should -Be 'log.msg.gpu.inspectorAberto'
            Should -Invoke Invoke-AkariInternalWaitProcess -Times 0
            # a silent run of it (no window) is not in the way
            Mock Get-Process { [pscustomobject]@{ MainWindowHandle = [System.IntPtr]::Zero } } -ParameterFilter { $Name -eq 'nvidiaProfileInspector' }
            (Import-AkariNvidiaProfile -Path $script:Nip).Status | Should -Be 'ok'
        }

        It 'fails before launching without file, Inspector or NVIDIA GPU' {
            (Import-AkariNvidiaProfile -Path (Join-Path $TestDrive 'none.nip')).Erro | Should -BeLike 'log.msg.gpu.arquivoAusente*'
            Mock Get-AkariGpuInfo { [pscustomobject]@{ Fabricante = 'amd'; Gpus = @([pscustomobject]@{ Fabricante = 'amd' }) } }
            (Import-AkariNvidiaProfile -Path $script:Nip).Erro | Should -Be 'log.msg.gpu.semNvidia'
            $script:Npi.Disponivel = $false
            (Import-AkariNvidiaProfile -Path $script:Nip).Erro | Should -Be 'log.msg.gpu.inspectorAusente'
            Should -Invoke Invoke-AkariInternalWaitProcess -Times 0
            $script:AkariStubHistory.Count | Should -Be 0
        }

        It 'only simulates in DryRun and with -WhatIf (no session, no history)' {
            Mock New-AkariBackupSession { }
            $script:AkariStubDryRun = $true
            (Import-AkariNvidiaProfile -Path $script:Nip -PerfilId 'akari-v2').Status | Should -Be 'simulado'
            @($script:AkariStubLog | Where-Object { $_.Simulado }).Count | Should -Be 1
            $script:Npi.Disponivel = $false
            (Import-AkariNvidiaProfile -Path (Join-Path $TestDrive 'none.nip')).Status | Should -Be 'simulado'
            $script:Npi.Disponivel = $true
            $script:AkariStubDryRun = $false
            (Import-AkariNvidiaProfile -Path $script:Nip -WhatIf).Status | Should -Be 'simulado'
            Should -Invoke Invoke-AkariInternalWaitProcess -Times 0
            Should -Invoke New-AkariBackupSession -Times 0
            $script:AkariStubHistory.Count | Should -Be 0
        }

        It 'uses the pack name and tolerates history errors and hashtable sessions' {
            Mock Test-AkariTextKey { $true }
            Mock New-AkariBackupSession { @{ Id = 'h1' } }
            Mock Get-AkariBackupSessionPath { Join-Path $TestDrive 'backups\h1' }
            Mock Add-AkariHistoryEntry { throw 'locked' }
            $r = Import-AkariNvidiaProfile -Path $script:Nip -PerfilId 'akari-v2'
            $r.Nome | Should -Be 'nip.akari-v2.nome'
            $r.Status | Should -Be 'ok'
            Should -Invoke Save-AkariBackupSession -ParameterFilter { $Session['nip'] -eq 'perfil.nip' }
            $script:AkariStubLog[-1].Level | Should -Be 'AVISO'
        }
    }

    Context 'helpers' {
        It 'warns when the backup session is not saved' {
            $script:Nip = Join-Path $TestDrive 'x.nip'
            [System.IO.File]::WriteAllText($script:Nip, '<xml/>')
            Mock Get-AkariProfileInspector { [pscustomobject]@{ Disponivel = $true; Caminho = 'C:\npi\nvidiaProfileInspector.exe'; Versao = [version]'3.0.2.3'; Silencioso = $false } }
            Mock Get-AkariGpuInfo { [pscustomobject]@{ Fabricante = 'nvidia'; Gpus = @([pscustomobject]@{ Fabricante = 'nvidia' }) } }
            Mock Get-AkariRunningGame { @() }
            Mock Export-AkariNvidiaProfile { [pscustomobject]@{ Ok = $true; Caminho = $Destination; Erro = $null; Simulado = $false } }
            Mock Save-AkariBackupSession { $null }
            Mock Invoke-AkariInternalWaitProcess { [pscustomobject]@{ ExitCode = 0; TimedOut = $false } }
            $r = Import-AkariNvidiaProfile -Path $script:Nip
            $r.Status | Should -Be 'ok'
            $r.Mensagens | Should -Contain 'log.msg.gpu.semBackup'
            $script:AkariStubHistory[0].sessaoBackup | Should -BeNullOrEmpty
        }

        It 'does not touch the session with -WhatIf' {
            $s = @{ Id = 'y' }
            Set-AkariInternalSessionField -Session $s -Name 'nip' -Value 'a' -WhatIf
            $s.ContainsKey('nip') | Should -BeFalse
        }

        It 'lists running known games once' {
            Mock Get-Process { [pscustomobject]@{ ProcessName = 'cs2' }, [pscustomobject]@{ ProcessName = 'explorer' }, [pscustomobject]@{ ProcessName = 'CS2' }, [pscustomobject]@{ ProcessName = 'r5apex_dx12' } }
            Get-AkariRunningGame | Should -Be @('Apex Legends', 'Counter-Strike 2')
            Mock Get-Process { }
            @(Get-AkariRunningGame).Count | Should -Be 0
        }

        It 'opens the Profile Inspector when available' {
            Mock Start-Process { }
            Mock Get-AkariProfileInspector { [pscustomobject]@{ Disponivel = $true; Caminho = 'C:\npi\nvidiaProfileInspector.exe' } }
            Open-AkariProfileInspector
            Should -Invoke Start-Process -ParameterFilter { $FilePath -eq 'C:\npi\nvidiaProfileInspector.exe' -and $WorkingDirectory -eq 'C:\npi' }
            Mock Start-Process { throw 'blocked' }
            Open-AkariProfileInspector
            $script:AkariStubLog[-1].Level | Should -Be 'ERRO'
            Mock Get-AkariProfileInspector { [pscustomobject]@{ Disponivel = $false; Caminho = $null } }
            Open-AkariProfileInspector
            $script:AkariStubLog[-1].Message | Should -Be 'log.msg.gpu.inspectorAusente'
        }

        It 'reads the active pack profile from settings' {
            Get-AkariNvidiaActiveProfile | Should -BeNullOrEmpty
            $script:AkariStubSettings['gpu.nvidiaPerfilAtivo'] = [pscustomobject]@{ id = 'akari-v2'; data = '2026-12-15T10:42:00-03:00' }
            $a = Get-AkariNvidiaActiveProfile
            $a.Id | Should -Be 'akari-v2'
            $a.Data | Should -BeOfType ([datetime])
            Mock Get-AkariSetting { throw 'x' }
            Get-AkariNvidiaActiveProfile | Should -BeNullOrEmpty
        }
    }
}
