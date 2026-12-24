#Requires -Version 5.1
# Pester 5 - src/core/Stats.ps1. CIM and registry are mocked for the decisions; the
# read-only helpers are also called for real on this PC (nothing is written).

BeforeAll {
    $script:Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . (Join-Path $PSScriptRoot '_CoreStubs.ps1')
    . (Join-Path $script:Repo 'tests\_lib\JsonSchemaLite.ps1')
    . (Join-Path $script:Repo 'src\core\Net.ps1')
    . (Join-Path $script:Repo 'src\core\Stats.ps1')
    $script:StatsSchema = [System.IO.File]::ReadAllText((Join-Path $script:Repo 'config\schema\stats.schema.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json

    function Set-TestCim {
        <# Mocks every CIM class used by Get-AkariSystemInfo from a hashtable ClassName -> objects. #>
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'test helper')]
        param([hashtable]$Data)
        $script:CimData = $Data
        Mock Get-AkariInternalCimData { if ($script:CimData.ContainsKey($ClassName)) { $script:CimData[$ClassName] } }
    }
}

Describe 'Stats.ps1' {
    BeforeEach {
        Initialize-AkariTestStub -Root $TestDrive
        Remove-Variable -Name AkariSystemInfoCache -Scope Script -ErrorAction SilentlyContinue
    }

    Context 'pure helpers' {
        It 'vendor of <Name>' -ForEach @(
            @{ Name = 'x'; Pnp = 'PCI\VEN_10DE&DEV_1'; Compat = ''; Prov = ''; Out = 'nvidia' }
            @{ Name = 'x'; Pnp = 'PCI\VEN_1002&DEV_1'; Compat = ''; Prov = ''; Out = 'amd' }
            @{ Name = 'x'; Pnp = 'PCI\VEN_8086&DEV_1'; Compat = ''; Prov = ''; Out = 'intel' }
            @{ Name = 'x'; Pnp = ''; Compat = 'Advanced Micro Devices, Inc.'; Prov = ''; Out = 'amd' }
            @{ Name = 'x'; Pnp = ''; Compat = 'Contoso Corporation'; Prov = 'ATI Technologies Inc.'; Out = 'amd' }
            @{ Name = 'x'; Pnp = ''; Compat = 'Microsoft Corporation'; Prov = ''; Out = 'outro' }
            @{ Name = 'x'; Pnp = ''; Compat = 'NVIDIA'; Prov = ''; Out = 'nvidia' }
            @{ Name = 'x'; Pnp = ''; Compat = 'Intel Corporation'; Prov = ''; Out = 'intel' }
            @{ Name = 'GeForce GTX 1060'; Pnp = ''; Compat = ''; Prov = ''; Out = 'nvidia' }
            @{ Name = 'Radeon RX 6600'; Pnp = ''; Compat = ''; Prov = ''; Out = 'amd' }
            @{ Name = 'Intel Arc A750'; Pnp = ''; Compat = ''; Prov = ''; Out = 'intel' }
        ) {
            Get-AkariInternalGpuVendor -Name $Name -PnpDeviceId $Pnp -Compatibility $Compat -Provider $Prov | Should -Be $Out
        }

        It 'converts the NVIDIA driver <In> -> <Out>' -ForEach @(
            @{ In = '32.0.15.6636'; Out = '566.36' }
            @{ In = '32.0.16.2147'; Out = '621.47' }
            @{ In = '31.0.15.3623'; Out = '536.23' }
            @{ In = 'abc'; Out = 'abc' }
            @{ In = '1.2'; Out = '1.2' }
            @{ In = ''; Out = '' }
        ) {
            ConvertTo-AkariNvidiaDriverVersion -DriverVersion $In | Should -Be $Out
        }

        It 'maps RAM types and edition families' {
            Get-AkariInternalRamType -Code 26 | Should -Be 'DDR4'
            Get-AkariInternalRamType -Code 34 | Should -Be 'DDR5'
            Get-AkariInternalRamType -Code 0 | Should -BeNullOrEmpty
            Get-AkariInternalRamType -Code $null | Should -BeNullOrEmpty
            Get-AkariInternalEditionFamily -EditionId 'CoreSingleLanguage' | Should -Be 'Home'
            Get-AkariInternalEditionFamily -EditionId 'Professional' | Should -Be 'Pro'
            Get-AkariInternalEditionFamily -EditionId 'EnterpriseS' | Should -Be 'Pro'
            Get-AkariInternalEditionFamily -EditionId 'Education' | Should -Be 'Pro'
            Get-AkariInternalEditionFamily -EditionId 'Cloud' | Should -BeNullOrEmpty
            Get-AkariInternalEditionFamily -EditionId '' | Should -BeNullOrEmpty
        }

        It 'converts memory size values' {
            ConvertTo-AkariInternalMemorySize -Value ([long]6442450944) | Should -Be 6442450944
            ConvertTo-AkariInternalMemorySize -Value ([System.BitConverter]::GetBytes([uint64]8589934592)) | Should -Be 8589934592
            ConvertTo-AkariInternalMemorySize -Value ([System.BitConverter]::GetBytes([uint32]4294967295)) | Should -Be 4294967295
            ConvertTo-AkariInternalMemorySize -Value ([int]-1) | Should -Be 4294967295
            ConvertTo-AkariInternalMemorySize -Value ([byte[]](1, 2)) | Should -BeNullOrEmpty
            ConvertTo-AkariInternalMemorySize -Value 'x' | Should -BeNullOrEmpty
            ConvertTo-AkariInternalMemorySize -Value $null | Should -BeNullOrEmpty
        }
    }

    Context 'Get-AkariSystemInfo (mocked CIM)' {
        It 'detects a Windows 11 desktop with AMD GPU and a hybrid Intel CPU' {
            Set-TestCim @{
                Win32_Processor       = @([pscustomobject]@{ Name = '12th Gen Intel(R) Core(TM)  i5-12600K '; Manufacturer = 'GenuineIntel'; NumberOfCores = 10; NumberOfLogicalProcessors = 16 })
                Win32_VideoController = @(
                    [pscustomobject]@{ Name = 'AMD Radeon RX 6800'; PNPDeviceID = 'PCI\VEN_1002&DEV_73BF&SUBSYS_1'; AdapterCompatibility = 'Advanced Micro Devices, Inc.'; AdapterRAM = 4293918720; DriverVersion = '31.0.24027.1012' }
                    [pscustomobject]@{ Name = 'Parsec Virtual Display Adapter'; PNPDeviceID = 'ROOT\DISPLAY\0000'; AdapterCompatibility = 'Parsec'; AdapterRAM = 0; DriverVersion = '1' }
                )
                Win32_PhysicalMemory  = @(
                    [pscustomobject]@{ Capacity = 17179869184; ConfiguredClockSpeed = 3200; Speed = 3600; SMBIOSMemoryType = 26 }
                    [pscustomobject]@{ Capacity = 17179869184; ConfiguredClockSpeed = 3200; Speed = 3600; SMBIOSMemoryType = 26 }
                )
                Win32_OperatingSystem = @([pscustomobject]@{ Caption = 'Microsoft Windows 10 Pro'; BuildNumber = '22631' })
                Win32_SystemEnclosure = @([pscustomobject]@{ ChassisTypes = @(3) })
                Win32_LogicalDisk     = @([pscustomobject]@{ FreeSpace = 107374182400; Size = 536870912000 })
                MSFT_Partition        = @([pscustomobject]@{ DriveLetter = 'D'; DiskNumber = 1 }, [pscustomobject]@{ DriveLetter = ($env:SystemDrive.TrimEnd(':')); DiskNumber = 0 })
                MSFT_PhysicalDisk     = @([pscustomobject]@{ DeviceId = '0'; FriendlyName = 'Samsung SSD 870'; BusType = 11; MediaType = 4; Size = 1000204886016 })
            }
            Mock Get-AkariInternalVideoRegistry {
                [pscustomobject]@{ DriverDesc = 'AMD Radeon RX 6800'; ProviderName = 'Advanced Micro Devices, Inc.'; MatchingDeviceId = 'PCI\VEN_1002&DEV_73BF'; MemoryBytes = 17163091968 }
            }
            Mock Get-AkariInternalWindowsVersion { [pscustomobject]@{ EditionID = 'Professional'; DisplayVersion = '23H2'; ReleaseId = '2009'; ProductName = 'Windows 10 Pro'; UBR = 1 } }
            $i = Get-AkariSystemInfo
            $i.CpuNome | Should -Be '12th Gen Intel(R) Core(TM) i5-12600K'
            $i.Nucleos | Should -Be 10
            $i.Threads | Should -Be 16
            $i.CpuHibrida | Should -BeTrue
            $i.CpuFabricante | Should -Be 'intel'
            @($i.Gpus).Count | Should -Be 1
            $i.Gpus[0].Fabricante | Should -Be 'amd'
            $i.Gpus[0].VramGB | Should -Be 16
            $i.GpuPrincipal.Nome | Should -Be 'AMD Radeon RX 6800'
            $i.GpuFabricantes | Should -Be @('amd')
            $i.RamGB | Should -Be 32
            $i.RamTipo | Should -Be 'DDR4'
            $i.RamMTs | Should -Be 3200
            $i.Pentes | Should -Be 2
            $i.WindowsNome | Should -Be 'Windows 11 Pro'
            $i.WindowsProduto | Should -Be '11 Pro'
            $i.EdicaoFamilia | Should -Be 'Pro'
            $i.Build | Should -Be 22631
            $i.DisplayVersion | Should -Be '23H2'
            $i.Notebook | Should -BeFalse
            $i.DiscoTipo | Should -Be 'SSD'
            $i.DiscoModelo | Should -Be 'Samsung SSD 870'
            $i.DiscoTamanhoGB | Should -Be 932
            $i.DiscoLivreGB | Should -Be 100
            $i.PowerShell | Should -Match '^5\.1'
            Get-AkariSystemInfo | Should -Be $i
            Should -Invoke Get-AkariInternalWindowsVersion -Times 1 -Exactly
            [void](Get-AkariSystemInfo -Refresh)
            Should -Invoke Get-AkariInternalWindowsVersion -Times 2 -Exactly
        }

        It 'falls back for notebooks without PCI GPUs, memory modules or storage data' {
            Set-TestCim @{
                Win32_Processor       = @([pscustomobject]@{ Name = 'AMD Ryzen 7 5800H'; Manufacturer = 'AuthenticAMD'; NumberOfCores = 8; NumberOfLogicalProcessors = 16 })
                Win32_VideoController = @(
                    [pscustomobject]@{ Name = 'Microsoft Basic Display Adapter'; PNPDeviceID = 'ROOT\BASIC'; AdapterCompatibility = 'Microsoft'; AdapterRAM = 0; DriverVersion = '10' }
                    [pscustomobject]@{ Name = 'NVIDIA GeForce RTX 3060 Laptop GPU'; PNPDeviceID = 'SWD\X'; AdapterCompatibility = 'NVIDIA'; AdapterRAM = -1; DriverVersion = '32.0.15.6636' }
                )
                Win32_ComputerSystem  = @([pscustomobject]@{ TotalPhysicalMemory = 16978542592 })
                Win32_OperatingSystem = @([pscustomobject]@{ Caption = 'Microsoft Windows 10 Home'; BuildNumber = $null })
                Win32_SystemEnclosure = @([pscustomobject]@{ ChassisTypes = @(10) })
            }
            Mock Get-AkariInternalVideoRegistry { }
            Mock Get-AkariInternalWindowsVersion { [pscustomobject]@{ EditionID = 'Core'; DisplayVersion = $null; ReleaseId = '2009'; ProductName = 'Windows 10 Home'; UBR = 1 } }
            Mock Get-AkariInternalOsBuild { 19045 }
            $i = Get-AkariSystemInfo
            $i.CpuFabricante | Should -Be 'amd'
            $i.CpuHibrida | Should -BeFalse
            @($i.Gpus).Count | Should -Be 1
            $i.Gpus[0].Driver | Should -Be '566.36'
            $i.Gpus[0].VramGB | Should -BeNullOrEmpty
            $i.RamGB | Should -Be 15.8
            $i.RamMTs | Should -BeNullOrEmpty
            $i.Build | Should -Be 19045
            $i.WindowsNome | Should -Be 'Windows 10 Home'
            $i.DisplayVersion | Should -Be '2009'
            $i.EdicaoFamilia | Should -Be 'Home'
            $i.Notebook | Should -BeTrue
            $i.DiscoTipo | Should -BeNullOrEmpty
        }

        It 'hybrid CPU: <Name> <Cores>C/<Threads>T = <Out>' -ForEach @(
            @{ Name = '12th Gen Intel(R) Core(TM) i5-12400'; Cores = 6; Threads = 12; Out = $false }
            @{ Name = '12th Gen Intel(R) Core(TM) i5-12600K'; Cores = 10; Threads = 16; Out = $true }
            @{ Name = '13th Gen Intel(R) Core(TM) i5-13400F'; Cores = 10; Threads = 10; Out = $true }
            @{ Name = 'Intel(R) Core(TM) Ultra 9 285K'; Cores = 24; Threads = 24; Out = $true }
            @{ Name = 'Intel(R) Core(TM) i7-9700K CPU @ 3.60GHz'; Cores = 8; Threads = 8; Out = $false }
        ) {
            Set-TestCim @{ Win32_Processor = @([pscustomobject]@{ Name = $Name; Manufacturer = 'GenuineIntel'; NumberOfCores = $Cores; NumberOfLogicalProcessors = $Threads }) }
            Mock Get-AkariInternalVideoRegistry { }
            Mock Get-AkariInternalWindowsVersion { [pscustomobject]@{ EditionID = 'Professional'; DisplayVersion = '22H2'; ReleaseId = '2009'; ProductName = 'Windows 10 Pro'; UBR = 1 } }
            (Get-AkariSystemInfo -Refresh).CpuHibrida | Should -Be $Out
        }

        It 'notebook: chassis <Chassis>, battery <Battery> = <Out>' -ForEach @(
            @{ Chassis = @(3); Battery = $true; Out = $false }
            @{ Chassis = @(7); Battery = $false; Out = $false }
            @{ Chassis = @(10); Battery = $false; Out = $true }
            @{ Chassis = @(2); Battery = $true; Out = $true }
            @{ Chassis = @(9, 3); Battery = $true; Out = $true }
        ) {
            $cim = @{ Win32_SystemEnclosure = @([pscustomobject]@{ ChassisTypes = $Chassis }) }
            if ($Battery) { $cim.Win32_Battery = @([pscustomobject]@{ Name = 'UPS' }) }
            Set-TestCim $cim
            Mock Get-AkariInternalVideoRegistry { }
            Mock Get-AkariInternalWindowsVersion { [pscustomobject]@{ EditionID = 'Core'; DisplayVersion = '22H2'; ReleaseId = '2009'; ProductName = 'Windows 10 Home'; UBR = 1 } }
            (Get-AkariSystemInfo -Refresh).Notebook | Should -Be $Out
        }

        It 'treats a saturated WMI AdapterRAM as unknown VRAM' {
            Set-TestCim @{ Win32_VideoController = @(
                    [pscustomobject]@{ Name = 'NVIDIA GeForce RTX 4070'; PNPDeviceID = 'PCI\VEN_10DE&DEV_2786'; AdapterCompatibility = 'NVIDIA'; AdapterRAM = 4293918720; DriverVersion = '32.0.15.6636' }
                    [pscustomobject]@{ Name = 'Intel(R) UHD Graphics 770'; PNPDeviceID = 'PCI\VEN_8086&DEV_4680'; AdapterCompatibility = 'Intel Corporation'; AdapterRAM = 2147479552; DriverVersion = '31.0' }
                ) }
            Mock Get-AkariInternalVideoRegistry { }
            $g = @(Get-AkariInternalGpuList)
            $g[0].VramGB | Should -BeNullOrEmpty
            $g[1].VramGB | Should -Be 2
        }
        It 'reads NVMe and HD disk types' {
            Set-TestCim @{
                MSFT_Partition    = @([pscustomobject]@{ DriveLetter = 'C'; DiskNumber = 2 })
                MSFT_PhysicalDisk = @([pscustomobject]@{ DeviceId = '2'; FriendlyName = ''; Model = 'WD Blue '; BusType = 17; MediaType = 4; Size = 512110190592 })
            }
            $d = Get-AkariInternalSystemDisk -Drive 'C:'
            $d.Tipo | Should -Be 'NVMe'
            $d.Modelo | Should -Be 'WD Blue'
            $script:CimData.MSFT_PhysicalDisk[0].BusType = 7
            $script:CimData.MSFT_PhysicalDisk[0].MediaType = 3
            (Get-AkariInternalSystemDisk -Drive 'C:').Tipo | Should -Be 'HD'
            $script:CimData.MSFT_PhysicalDisk[0].DeviceId = '9'
            (Get-AkariInternalSystemDisk -Drive 'C:').Tipo | Should -BeNullOrEmpty
        }
    }

    Context 'read-only helpers on this PC' {
        It 'reads CIM, registry, memory, processes and services without errors' {
            @(Get-AkariInternalCimData -ClassName Win32_OperatingSystem).Count | Should -Be 1
            @(Get-AkariInternalCimData -ClassName Akari_DoesNotExist).Count | Should -Be 0
            @(Get-AkariInternalCimData -ClassName Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'").Count | Should -Be 1
            { @(Get-AkariInternalVideoRegistry) } | Should -Not -Throw
            (Get-AkariInternalWindowsVersion).EditionID | Should -Not -BeNullOrEmpty
            Get-AkariInternalOsBuild | Should -BeGreaterThan 10000
            (Get-AkariInternalMemoryInfo).TotalBytes | Should -BeGreaterThan 0
            (Get-AkariInternalProcessCount).Processos | Should -BeGreaterThan 0
            Get-AkariRunningServiceCount | Should -BeGreaterThan 0
            Get-AkariInternalLastBoot | Should -BeOfType ([datetime])
            Get-AkariInternalCpuPercent | Should -Not -BeNullOrEmpty
            Get-AkariInternalCpuPercent | Should -BeGreaterOrEqual 0
        }

        It 'falls back to LoadPercentage without a counter' {
            Remove-Variable -Name AkariCpuCounter -Scope Script -ErrorAction SilentlyContinue
            Mock Start-Sleep { throw 'no counter' }
            Mock Get-AkariInternalCimData { [pscustomobject]@{ LoadPercentage = 30 }, [pscustomobject]@{ LoadPercentage = 10 } }
            Get-AkariInternalCpuPercent | Should -Be 20
            Mock Get-AkariInternalCimData { }
            Get-AkariInternalCpuPercent | Should -BeNullOrEmpty
            Remove-Variable -Name AkariCpuCounter -Scope Script -ErrorAction SilentlyContinue
        }
    }

    Context 'live sample and sampler' {
        BeforeEach {
            Mock Get-AkariInternalCpuPercent { 12.5 }
            Mock Get-AkariInternalMemoryInfo { [pscustomobject]@{ TotalBytes = 16GB; LivreBytes = 12GB } }
            Mock Get-AkariInternalProcessCount { [pscustomobject]@{ Processos = 150; Threads = 2000 } }
        }

        It 'builds a live sample' {
            $s = Get-AkariLiveSample
            $s.CpuPct | Should -Be 12.5
            $s.RamUsadaGB | Should -Be 4
            $s.RamTotalGB | Should -Be 16
            $s.RamPct | Should -Be 25
            $s.Processos | Should -Be 150
            $s.Threads | Should -Be 2000
        }

        It 'starts one sampler, forwards samples and stops it' {
            Mock Invoke-AkariAsync {
                $script:SamplerBody = $ScriptBlock
                $script:SamplerProgress = $OnProgress
                [pscustomobject]@{ Id = '9'; Name = $Name; State = 'Running'; Arguments = $Arguments }
            }
            Mock Stop-AkariAsync { $Handle.State = 'Canceled' }
            $script:Recebidas = New-Object System.Collections.Generic.List[object]
            $h = Start-AkariStatsSampler -OnSample { param($Sample) $script:Recebidas.Add($Sample) } -IntervalMs 500
            $h.Name | Should -Be 'stats-sampler'
            $h.Arguments.IntervalMs | Should -Be 500
            Start-AkariStatsSampler -OnSample { } | Should -Be $h
            Should -Invoke Invoke-AkariAsync -Times 1 -Exactly
            & $script:SamplerProgress ([pscustomobject]@{ CpuPct = 1 }) $h
            $script:Recebidas.Count | Should -Be 1

            $script:Voltas = 0
            Mock Test-AkariAsyncCancel { $script:Voltas++; $script:Voltas -gt 3 }
            Mock Start-Sleep { }
            & $script:SamplerBody -Job ([pscustomobject]@{ Id = 1 }) -Arguments @{ IntervalMs = 300 }
            $script:AkariStubProgress.Count | Should -Be 1
            Should -Invoke Start-Sleep -Times 1

            Stop-AkariStatsSampler
            Should -Invoke Stop-AkariAsync -Times 1
            $h.State | Should -Be 'Canceled'
            Stop-AkariStatsSampler
            Should -Invoke Stop-AkariAsync -Times 1 -Exactly
        }

        It 'does not start with -WhatIf' {
            Mock Invoke-AkariAsync { }
            Start-AkariStatsSampler -OnSample { } -WhatIf | Should -BeNullOrEmpty
            Should -Invoke Invoke-AkariAsync -Times 0
        }
    }

    Context 'Invoke-AkariIdleSnapshot' {
        BeforeEach {
            Mock Start-Sleep { }
            Mock Get-AkariInternalMemoryInfo { [pscustomobject]@{ TotalBytes = 16GB; LivreBytes = 12GB } }
            Mock Get-AkariRunningServiceCount { 80 }
            Mock Get-AkariInternalOsBuild { 19045 }
        }

        It 'waits for idle (restarting the count) and averages the samples' {
            $script:Cpu = New-Object System.Collections.Generic.Queue[double]
            foreach ($v in 0, 5, 50, 5, 5, 5) { $script:Cpu.Enqueue($v) }
            Mock Get-AkariInternalCpuPercent { $script:Cpu.Dequeue() }
            $script:Procs = New-Object System.Collections.Generic.Queue[int]
            foreach ($v in 100, 104) { $script:Procs.Enqueue($v) }
            Mock Get-AkariInternalProcessCount { [pscustomobject]@{ Processos = $script:Procs.Dequeue(); Threads = 1 } }
            $job = [pscustomobject]@{ Id = 1 }
            $r = Invoke-AkariIdleSnapshot -Job $job -IdleSeconds 3 -Samples 2
            $r.Ok | Should -BeTrue
            $r.Motivo | Should -BeNullOrEmpty
            $r.Snapshot.RamUsadaGB | Should -Be 4
            $r.Snapshot.RamTotalGB | Should -Be 16
            $r.Snapshot.Processos | Should -Be 102
            $r.Snapshot.Servicos | Should -Be 80
            $r.Snapshot.Amostras | Should -Be 2
            $r.Snapshot.Build | Should -Be 19045
            $fases = @($script:AkariStubProgress | ForEach-Object { $_.Fase })
            @($fases | Where-Object { $_ -eq 'aguardando' }).Count | Should -Be 5
            @($fases | Where-Object { $_ -eq 'amostrando' }).Count | Should -Be 2
            @($script:AkariStubProgress | Where-Object { $_.Fase -eq 'aguardando' } | ForEach-Object { $_.Restante }) | Should -Be @(2, 3, 2, 1, 0)
        }

        It 'gives up when the PC never goes idle' {
            Mock Get-AkariInternalCpuPercent { 90 }
            $r = Invoke-AkariIdleSnapshot -IdleSeconds 3 -MaxWaitSeconds 4
            $r.Ok | Should -BeFalse
            $r.Motivo | Should -Be 'naoOcioso'
            $script:AkariStubLog[-1].Message | Should -Be 'log.msg.stats.naoOcioso|4'
            Should -Invoke Start-Sleep -Times 4 -Exactly
        }

        It 'stops when canceled while waiting or sampling' {
            Mock Get-AkariInternalCpuPercent { 1 }
            Mock Test-AkariAsyncCancel { $true }
            (Invoke-AkariIdleSnapshot -Job ([pscustomobject]@{ Id = 1 }) -IdleSeconds 2).Motivo | Should -Be 'cancelado'
            $script:Chamadas = 0
            Mock Test-AkariAsyncCancel { $script:Chamadas++; $script:Chamadas -gt 2 }
            (Invoke-AkariIdleSnapshot -Job ([pscustomobject]@{ Id = 1 }) -IdleSeconds 2 -Samples 5).Motivo | Should -Be 'cancelado'
        }
    }

    Context 'stats.json' {
        BeforeEach {
            $script:Snap = [pscustomobject]@{ RamUsadaGB = 3.21; RamTotalGB = 16; Processos = 120; Servicos = 90; Amostras = 10; Build = 19045 }
        }

        It 'saves snapshots that match stats.schema.json' {
            $id = Save-AkariStatsSnapshot -Snapshot $script:Snap -Rotulo antes
            $id | Should -Match '^\d{8}-\d{6}$'
            $script:AkariStubLastApply = [pscustomobject]@{ data = (Get-Date).ToString('o'); preset = 'gamer' }
            $id2 = Save-AkariStatsSnapshot -Snapshot $script:Snap -Rotulo depois
            $id2 | Should -Not -Be $id
            $id3 = Save-AkariStatsSnapshot -Snapshot $script:Snap -Rotulo depois -Preset extremo
            $j = Read-AkariJson -Path (Get-AkariPath -Name Stats)
            @($j.snapshots).Count | Should -Be 3
            $j.snapshots[0].preset | Should -BeNullOrEmpty
            $j.snapshots[1].preset | Should -Be 'gamer'
            $j.snapshots[2].preset | Should -Be 'extremo'
            $j.snapshots[2].id | Should -Be $id3
            @(Test-AkariJsonSchema -Json $j -Schema $script:StatsSchema) | Should -BeNullOrEmpty
            $script:AkariStubLog[-1].Message | Should -Be 'log.msg.stats.snapshot|stats.rotulo.depois|3.2|120|90'
        }

        It 'resolves id collisions in the same second' {
            Mock Get-Date { [datetime]'2026-12-16T10:00:00' }
            Save-AkariStatsSnapshot -Snapshot $script:Snap -Rotulo antes | Should -Be '20261216-100000'
            Save-AkariStatsSnapshot -Snapshot $script:Snap -Rotulo antes | Should -Be '20261216-100000-2'
            Save-AkariStatsSnapshot -Snapshot $script:Snap -Rotulo antes | Should -Be '20261216-100000-3'
        }

        It 'keeps the last 50 snapshots' {
            $lista = for ($i = 0; $i -lt 50; $i++) {
                [pscustomobject]@{ id = ('20260101-0000{0:00}' -f $i); data = '2026-01-01T00:00:00'; rotulo = 'antes'; preset = $null
                    ramUsadaGB = 1; ramTotalGB = 2; processos = 3; servicos = 4; amostras = 1; build = 1 }
            }
            Write-AkariJson -Path (Get-AkariPath -Name Stats) -InputObject ([pscustomobject]@{ versao = 1; snapshots = [object[]]$lista })
            [void](Save-AkariStatsSnapshot -Snapshot $script:Snap -Rotulo antes)
            $j = Read-AkariJson -Path (Get-AkariPath -Name Stats)
            @($j.snapshots).Count | Should -Be 50
            $j.snapshots[0].id | Should -Be '20260101-000001'
        }

        It 'starts over when stats.json is unreadable and reports write errors' {
            [System.IO.File]::WriteAllText((Get-AkariPath -Name Stats), '{ broken')
            Save-AkariStatsSnapshot -Snapshot $script:Snap -Rotulo antes | Should -Not -BeNullOrEmpty
            @($script:AkariStubLog | Where-Object { $_.Level -eq 'AVISO' -and $_.Message -like 'log.msg.stats.erro*' }).Count | Should -Be 1
            Mock Write-AkariJson { throw 'disk full' }
            Save-AkariStatsSnapshot -Snapshot $script:Snap -Rotulo antes | Should -BeNullOrEmpty
            $script:AkariStubLog[-1].Level | Should -Be 'ERRO'
            Save-AkariStatsSnapshot -Snapshot $script:Snap -Rotulo antes -WhatIf | Should -BeNullOrEmpty
        }
    }

    Context 'Get-AkariStatsComparison' {
        BeforeEach {
            function Add-TestSnapshot {
                param([string]$Rotulo, [datetime]$Data)
                $p = Get-AkariPath -Name Stats
                $atual = @()
                if (Test-Path -LiteralPath $p) { $atual = @((Read-AkariJson -Path $p).snapshots) }
                $novo = [pscustomobject]@{ id = $Data.ToString('yyyyMMdd-HHmmss'); data = $Data.ToString('o'); rotulo = $Rotulo; preset = $null
                    ramUsadaGB = 1; ramTotalGB = 2; processos = 3; servicos = 4; amostras = 1; build = 1 }
                Write-AkariJson -Path $p -InputObject ([pscustomobject]@{ versao = 1; snapshots = [object[]](@($atual) + $novo) })
            }
            $script:T0 = (Get-Date).AddDays(-3)
        }

        It 'asks for an antes without data' {
            $c = Get-AkariStatsComparison
            $c.Antes | Should -BeNullOrEmpty
            $c.ProximoRotulo | Should -Be 'antes'
            $c.SugerirDepois | Should -BeFalse
        }

        It 'keeps antes while there was no apply and restart after it' {
            Add-TestSnapshot -Rotulo antes -Data $script:T0
            (Get-AkariStatsComparison).ProximoRotulo | Should -Be 'antes'
            $script:AkariStubLastApply = [pscustomobject]@{ data = $script:T0.AddHours(1).ToString('o') }
            Mock Get-AkariInternalLastBoot { $script:T0.AddMinutes(30) }
            (Get-AkariStatsComparison).ProximoRotulo | Should -Be 'antes'
        }

        It 'suggests depois after apply + restart, until it is measured' {
            Add-TestSnapshot -Rotulo antes -Data $script:T0
            $script:AkariStubLastApply = [pscustomobject]@{ data = $script:T0.AddHours(1).ToString('o') }
            Mock Get-AkariInternalLastBoot { $script:T0.AddHours(2) }
            $c = Get-AkariStatsComparison
            $c.ProximoRotulo | Should -Be 'depois'
            $c.SugerirDepois | Should -BeTrue
            $c.Antes.rotulo | Should -Be 'antes'
            Add-TestSnapshot -Rotulo depois -Data $script:T0.AddHours(3)
            $c = Get-AkariStatsComparison
            $c.Depois.rotulo | Should -Be 'depois'
            $c.SugerirDepois | Should -BeFalse
        }

        It 'ignores a broken last apply' {
            Add-TestSnapshot -Rotulo antes -Data $script:T0
            Mock Get-AkariLastApply { throw 'history unreadable' }
            (Get-AkariStatsComparison).ProximoRotulo | Should -Be 'antes'
        }
    }
}
