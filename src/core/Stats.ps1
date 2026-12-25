Set-StrictMode -Version Latest
# Akari Optimizer v5 - Stats.ps1 (owner: Integracoes)
# System information (feeds the manifest requirements), live samples for the
# Painel, idle snapshots Antes/Depois in stats.json.
# Detection reused from the V2 pack (legacy/_scripts/detector.ps1 and _comum.ps1).
# This file only defines functions: it is dot-sourced by the UI and by workers.

function Get-AkariInternalCimData {
    <#
    .SYNOPSIS
        Get-CimInstance that never throws (missing class/namespace -> nothing).
    .PARAMETER ClassName
        CIM class.
    .PARAMETER Namespace
        CIM namespace. Default root\cimv2.
    .PARAMETER Filter
        Optional WQL filter.
    .OUTPUTS
        CIM instances (enumerated).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ClassName,
        [string]$Namespace = 'root\cimv2',
        [string]$Filter
    )
    $p = @{ ClassName = $ClassName; Namespace = $Namespace; ErrorAction = 'Stop' }
    if ($Filter) { $p.Filter = $Filter }
    try { Get-CimInstance @p } catch { Write-Verbose ("CIM {0}: {1}" -f $ClassName, $_.Exception.Message) }
}

function Get-AkariInternalOsBuild {
    <#
    .SYNOPSIS
        Windows build number of this PC.
    .OUTPUTS
        [int]
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param()
    return [int][Environment]::OSVersion.Version.Build
}

function ConvertTo-AkariInternalMemorySize {
    <#
    .SYNOPSIS
        Converts HardwareInformation.(qw)MemorySize (QWORD, DWORD or REG_BINARY) to bytes.
    .PARAMETER Value
        Raw registry value.
    .OUTPUTS
        [double] bytes or $null.
    #>
    [CmdletBinding()]
    param([AllowNull()][object]$Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [byte[]]) {
        if ($Value.Length -ge 8) { return [double][System.BitConverter]::ToUInt64($Value, 0) }
        if ($Value.Length -ge 4) { return [double][System.BitConverter]::ToUInt32($Value, 0) }
        return $null
    }
    if ($Value -is [int]) { return [double]([uint32]([long]$Value -band 0xFFFFFFFFL)) }
    try { return [double]$Value } catch { return $null }
}

function Get-AkariInternalVideoRegistry {
    <#
    .SYNOPSIS
        Reads the display adapter class keys (real VRAM, provider), read-only.
    .OUTPUTS
        { DriverDesc; ProviderName; MatchingDeviceId; MemoryBytes }[]
    #>
    [CmdletBinding()]
    param()
    $lista = New-Object System.Collections.Generic.List[object]
    try {
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
        try {
            $cls = $base.OpenSubKey('SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}')
            if ($null -ne $cls) {
                try {
                    foreach ($n in $cls.GetSubKeyNames()) {
                        if ($n -notmatch '^\d{4}$') { continue }
                        $k = $null
                        try { $k = $cls.OpenSubKey($n) } catch { $k = $null }
                        if ($null -eq $k) { continue }
                        try {
                            $mem = ConvertTo-AkariInternalMemorySize -Value $k.GetValue('HardwareInformation.qwMemorySize')
                            if ($null -eq $mem) { $mem = ConvertTo-AkariInternalMemorySize -Value $k.GetValue('HardwareInformation.MemorySize') }
                            $lista.Add([pscustomobject]@{
                                    DriverDesc       = [string]$k.GetValue('DriverDesc')
                                    ProviderName     = [string]$k.GetValue('ProviderName')
                                    MatchingDeviceId = [string]$k.GetValue('MatchingDeviceId')
                                    MemoryBytes      = $mem
                                })
                        } finally { $k.Dispose() }
                    }
                } finally { $cls.Dispose() }
            }
        } finally { $base.Dispose() }
    } catch {
        Write-Verbose $_.Exception.Message
    }
    $lista.ToArray()
}

function Get-AkariInternalWindowsVersion {
    <#
    .SYNOPSIS
        EditionID / DisplayVersion / UBR from HKLM\...\CurrentVersion (read-only).
    .OUTPUTS
        { EditionID; DisplayVersion; ReleaseId; ProductName; UBR }
    #>
    [CmdletBinding()]
    param()
    $r = [pscustomobject]@{ EditionID = $null; DisplayVersion = $null; ReleaseId = $null; ProductName = $null; UBR = $null }
    try {
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
        try {
            $k = $base.OpenSubKey('SOFTWARE\Microsoft\Windows NT\CurrentVersion')
            if ($null -ne $k) {
                try {
                    foreach ($n in 'EditionID', 'DisplayVersion', 'ReleaseId', 'ProductName', 'UBR') { $r.$n = $k.GetValue($n) }
                } finally { $k.Dispose() }
            }
        } finally { $base.Dispose() }
    } catch {
        Write-Verbose $_.Exception.Message
    }
    return $r
}

function Get-AkariInternalGpuVendor {
    <#
    .SYNOPSIS
        Vendor of a display adapter: PCI vendor id first, then anchored names.
    .PARAMETER Name
        Adapter name.
    .PARAMETER PnpDeviceId
        PNPDeviceID (PCI\VEN_xxxx...).
    .PARAMETER Compatibility
        AdapterCompatibility (WMI).
    .PARAMETER Provider
        ProviderName of the driver (registry).
    .OUTPUTS
        'nvidia' | 'amd' | 'intel' | 'outro'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([string]$Name, [string]$PnpDeviceId, [string]$Compatibility, [string]$Provider)
    if ($PnpDeviceId -match 'VEN_10DE') { return 'nvidia' }
    if ($PnpDeviceId -match 'VEN_(1002|1022)') { return 'amd' }
    if ($PnpDeviceId -match 'VEN_8086') { return 'intel' }
    foreach ($t in @($Compatibility, $Provider)) {
        if (-not $t) { continue }
        if ($t -match '^NVIDIA') { return 'nvidia' }
        # anchored: a loose "ATI" matches "CorporATIon" (V2 lesson)
        if ($t -match '^(Advanced Micro Devices|ATI Technologies|AMD)') { return 'amd' }
        if ($t -match '^Intel') { return 'intel' }
    }
    if ($Name -match 'NVIDIA|GeForce|Quadro') { return 'nvidia' }
    if ($Name -match '^(AMD|Radeon)|Radeon') { return 'amd' }
    if ($Name -match '^Intel') { return 'intel' }
    return 'outro'
}

function ConvertTo-AkariNvidiaDriverVersion {
    <#
    .SYNOPSIS
        Converts the WMI DriverVersion of NVIDIA to the public number (32.0.15.6636 -> 566.36).
    .PARAMETER DriverVersion
        Windows driver version.
    .OUTPUTS
        [string] or the input when it does not look like an NVIDIA version.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyString()][string]$DriverVersion)
    if (-not $DriverVersion) { return $DriverVersion }
    $partes = $DriverVersion.Split('.')
    if ($partes.Count -lt 2) { return $DriverVersion }
    $digitos = ($partes[$partes.Count - 2] + $partes[$partes.Count - 1]) -replace '\D', ''
    if ($digitos.Length -lt 5) { return $DriverVersion }
    $d = $digitos.Substring($digitos.Length - 5)
    return ('{0}.{1}' -f [int]$d.Substring(0, 3), $d.Substring(3))
}

function Get-AkariInternalRamType {
    <#
    .SYNOPSIS
        SMBIOS memory type code to a name.
    .PARAMETER Code
        Win32_PhysicalMemory.SMBIOSMemoryType.
    .OUTPUTS
        'DDR4' etc. or $null.
    #>
    [CmdletBinding()]
    param([AllowNull()][object]$Code)
    if ($null -eq $Code) { return $null }
    $mapa = @{ 18 = 'DDR'; 19 = 'DDR2'; 20 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 27 = 'LPDDR'; 28 = 'LPDDR2'
        29 = 'LPDDR3'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
    $c = [int]$Code
    if ($mapa.ContainsKey($c)) { return $mapa[$c] }
    return $null
}

function Get-AkariInternalEditionFamily {
    <#
    .SYNOPSIS
        EditionID -> 'Pro' | 'Home' | $null (section 8.4).
    .PARAMETER EditionId
        Value of HKLM\...\CurrentVersion\EditionID.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$EditionId)
    if (-not $EditionId) { return $null }
    if ($EditionId -match '^Core') { return 'Home' }
    if ($EditionId -match '^(Professional|Enterprise|Education|IoTEnterprise|Server)') { return 'Pro' }
    return $null
}

function Get-AkariInternalGpuList {
    <#
    .SYNOPSIS
        Physical display adapters with vendor, real VRAM and driver.
    .OUTPUTS
        { Nome; Fabricante; VramGB; Driver }[]
    #>
    [CmdletBinding()]
    param()
    $todos = @(Get-AkariInternalCimData -ClassName Win32_VideoController)
    $pci = @($todos | Where-Object { [string](Get-AkariInternalValue -InputObject $_ -Name 'PNPDeviceID') -like 'PCI\*' })
    if ($pci.Count -gt 0) { $todos = $pci }
    $reg = @(Get-AkariInternalVideoRegistry)
    foreach ($g in $todos) {
        $nome = ([string]$g.Name).Trim()
        if ($nome -match '^Microsoft Basic (Display|Render)') { continue }
        $pnp = [string](Get-AkariInternalValue -InputObject $g -Name 'PNPDeviceID')
        $chave = $null
        foreach ($r in $reg) {
            if ($r.MatchingDeviceId -and $pnp.StartsWith($r.MatchingDeviceId, [System.StringComparison]::OrdinalIgnoreCase)) { $chave = $r; break }
        }
        if ($null -eq $chave) {
            foreach ($r in $reg) { if ([string]::Equals($r.DriverDesc, $nome, [System.StringComparison]::OrdinalIgnoreCase)) { $chave = $r; break } }
        }
        $provider = $null
        $bytes = $null
        if ($null -ne $chave) { $provider = $chave.ProviderName; $bytes = $chave.MemoryBytes }
        if ($null -eq $bytes -or $bytes -le 0) {
            $ram = Get-AkariInternalValue -InputObject $g -Name 'AdapterRAM'
            if ($null -ne $ram) {
                $bytes = [double]([uint32]([long]$ram -band 0xFFFFFFFFL))
                # AdapterRAM is a uint32: 0xFFFFFFFF / >= 4095 MB means "saturated", real size unknown
                if ($bytes -ge 4095MB) { $bytes = $null }
            }
        }
        $fab = Get-AkariInternalGpuVendor -Name $nome -PnpDeviceId $pnp -Provider $provider `
            -Compatibility ([string](Get-AkariInternalValue -InputObject $g -Name 'AdapterCompatibility'))
        $driver = [string](Get-AkariInternalValue -InputObject $g -Name 'DriverVersion')
        if ($fab -eq 'nvidia') { $driver = ConvertTo-AkariNvidiaDriverVersion -DriverVersion $driver }
        $vram = $null
        if ($null -ne $bytes -and $bytes -gt 0) { $vram = [math]::Round($bytes / 1GB, 1) }
        [pscustomobject]@{ Nome = $nome; Fabricante = $fab; VramGB = $vram; Driver = $driver }
    }
}

function Get-AkariInternalRamSpeed {
    <#
    .SYNOPSIS
        Speed of a memory module in MT/s: what it runs at and what it was made for.
    .DESCRIPTION
        Some BIOSes write the clock in MHz, which is half of the MT/s. A value below the slowest speed
        of the type (DDR4 1600, DDR5 3200), or that is half of the other one, is a clock.
    .PARAMETER Module
        Win32_PhysicalMemory instance.
    .OUTPUTS
        { Configurado; Nominal } (0 = not reported)
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][object]$Module)
    $cfg = [int](Get-AkariInternalValue -InputObject $Module -Name 'ConfiguredClockSpeed')
    $nom = [int](Get-AkariInternalValue -InputObject $Module -Name 'Speed')
    $minimo = 0
    switch ([int](Get-AkariInternalValue -InputObject $Module -Name 'SMBIOSMemoryType')) { 26 { $minimo = 1600 } 34 { $minimo = 3200 } }
    if ($cfg -gt 0 -and $cfg -lt $minimo) { $cfg *= 2 }
    if ($nom -gt 0 -and $nom -lt $minimo) { $nom *= 2 }
    # 1% of tolerance: 2134 and 2133 are the same speed
    foreach ($v in $cfg, ($cfg * 2)) { if ($cfg -gt 0 -and [math]::Abs($v - $nom) -le $nom * 0.01) { $cfg = $nom } }
    return [pscustomobject]@{ Configurado = $cfg; Nominal = $nom }
}

function Get-AkariInternalSystemDisk {
    <#
    .SYNOPSIS
        Type/model/size of the physical disk that holds the system drive, plus free space.
    .PARAMETER Drive
        System drive ('C:').
    .OUTPUTS
        { Tipo; Modelo; TamanhoGB; LivreGB }
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Drive)
    $r = [pscustomobject]@{ Tipo = $null; Modelo = $null; TamanhoGB = $null; LivreGB = $null }
    $letra = $Drive.TrimEnd(':', '\')
    $ld = @(Get-AkariInternalCimData -ClassName Win32_LogicalDisk -Filter ("DeviceID='{0}:'" -f $letra)) | Select-Object -First 1
    if ($null -ne $ld) {
        $livre = Get-AkariInternalValue -InputObject $ld -Name 'FreeSpace'
        if ($null -ne $livre) { $r.LivreGB = [math]::Round([double]$livre / 1GB, 1) }
        $tam = Get-AkariInternalValue -InputObject $ld -Name 'Size'
        if ($null -ne $tam) { $r.TamanhoGB = [math]::Round([double]$tam / 1GB, 0) }
    }
    $ns = 'root\Microsoft\Windows\Storage'
    $part = @(Get-AkariInternalCimData -ClassName MSFT_Partition -Namespace $ns |
            Where-Object { [string](Get-AkariInternalValue -InputObject $_ -Name 'DriveLetter') -eq $letra }) | Select-Object -First 1
    if ($null -eq $part) { return $r }
    $num = [string](Get-AkariInternalValue -InputObject $part -Name 'DiskNumber')
    $disco = @(Get-AkariInternalCimData -ClassName MSFT_PhysicalDisk -Namespace $ns |
            Where-Object { [string](Get-AkariInternalValue -InputObject $_ -Name 'DeviceId') -eq $num }) | Select-Object -First 1
    if ($null -eq $disco) { return $r }
    # Numbers, or their names once the Storage module is loaded in this session
    $bus = [string](Get-AkariInternalValue -InputObject $disco -Name 'BusType')
    $media = [string](Get-AkariInternalValue -InputObject $disco -Name 'MediaType')
    if ($bus -in '17', 'NVMe') { $r.Tipo = 'NVMe' }
    elseif ($media -in '4', 'SSD') { $r.Tipo = 'SSD' }
    elseif ($media -in '3', 'HDD') { $r.Tipo = 'HD' }
    $modelo = Get-AkariInternalValue -InputObject $disco -Name 'FriendlyName'
    if (-not $modelo) { $modelo = Get-AkariInternalValue -InputObject $disco -Name 'Model' }
    if ($modelo) { $r.Modelo = ([string]$modelo).Trim() }
    $size = Get-AkariInternalValue -InputObject $disco -Name 'Size'
    if ($null -ne $size) { $r.TamanhoGB = [math]::Round([double]$size / 1GB, 0) }
    return $r
}

function Get-AkariSystemInfo {
    <#
    .SYNOPSIS
        Hardware and Windows information of this PC (cached in memory).
    .DESCRIPTION
        CIM + read-only registry. Hybrid CPU, notebook, real VRAM, edition family and
        system disk follow docs/ARCHITECTURE.md section 13.10.
    .PARAMETER Refresh
        Ignore the cache and read again.
    .OUTPUTS
        SystemInfo (section 13.10). GpuPrincipal is a Gpus item or $null.
    #>
    [CmdletBinding()]
    param([switch]$Refresh)
    $ErrorActionPreference = 'Stop'
    $cache = Get-Variable -Name AkariSystemInfoCache -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -ne $cache -and -not $Refresh) { return $cache }

    $cpus = @(Get-AkariInternalCimData -ClassName Win32_Processor)
    $cpu1 = $cpus | Select-Object -First 1
    $cpuNome = $null
    $fabCpu = 'outro'
    $nucleos = 0
    $threads = 0
    foreach ($c in $cpus) {
        $nucleos += [int](Get-AkariInternalValue -InputObject $c -Name 'NumberOfCores')
        $threads += [int](Get-AkariInternalValue -InputObject $c -Name 'NumberOfLogicalProcessors')
    }
    if ($null -ne $cpu1) {
        $cpuNome = (([string]$cpu1.Name).Trim() -replace '\s{2,}', ' ')
        $m = [string](Get-AkariInternalValue -InputObject $cpu1 -Name 'Manufacturer')
        if ($m -eq 'GenuineIntel') { $fabCpu = 'intel' } elseif ($m -eq 'AuthenticAMD') { $fabCpu = 'amd' }
    }
    # Intel with fewer threads than 2x cores = E-cores without HT. The name only decides when the
    # counts do not already say "no E-cores" (i5-12400: 6C/12T is not hybrid); Core Ultra always is.
    $hibrida = ($fabCpu -eq 'intel' -and $threads -gt $nucleos -and $threads -lt (2 * $nucleos)) -or
    ([string]$cpuNome -match 'Core\(TM\) Ultra|Core Ultra') -or
    ([string]$cpuNome -match '1[2-9]th Gen' -and $threads -ne (2 * $nucleos))

    $gpus = @(Get-AkariInternalGpuList)
    $principal = $null
    foreach ($f in 'nvidia', 'amd', 'intel', 'outro') {
        $daMarca = @($gpus | Where-Object { $_.Fabricante -eq $f } | Sort-Object -Property @{ Expression = { [double]$_.VramGB } } -Descending)
        if ($daMarca.Count -gt 0) { $principal = $daMarca[0]; break }
    }

    $pentes = @(Get-AkariInternalCimData -ClassName Win32_PhysicalMemory)
    $instalado = 0.0
    $mts = 0
    $tipoCodigo = $null
    foreach ($p in $pentes) {
        $instalado += [double](Get-AkariInternalValue -InputObject $p -Name 'Capacity')
        $ram = Get-AkariInternalRamSpeed -Module $p
        $vel = $ram.Configurado
        if ($vel -le 0) { $vel = $ram.Nominal }
        if ($vel -gt $mts) { $mts = $vel }
        if ($null -eq $tipoCodigo) { $tipoCodigo = Get-AkariInternalValue -InputObject $p -Name 'SMBIOSMemoryType' }
    }
    if ($instalado -le 0) {
        $cs = @(Get-AkariInternalCimData -ClassName Win32_ComputerSystem) | Select-Object -First 1
        $instalado = [double](Get-AkariInternalValue -InputObject $cs -Name 'TotalPhysicalMemory')
    }
    $ramMts = $null
    if ($mts -gt 0) { $ramMts = $mts }

    $os = @(Get-AkariInternalCimData -ClassName Win32_OperatingSystem) | Select-Object -First 1
    $ver = Get-AkariInternalWindowsVersion
    $build = 0
    $buildTxt = [string](Get-AkariInternalValue -InputObject $os -Name 'BuildNumber')
    if ($buildTxt -match '^\d+$') { $build = [int]$buildTxt } else { $build = Get-AkariInternalOsBuild }
    $caption = ([string](Get-AkariInternalValue -InputObject $os -Name 'Caption')).Trim()
    if (-not $caption) { $caption = [string]$ver.ProductName }
    $winNome = ($caption -replace '^Microsoft\s+', '')
    # ProductName/Caption may still say "Windows 10" on Windows 11 builds
    if ($build -ge 22000) { $winNome = ($winNome -replace '^Windows 10\b', 'Windows 11') }
    $winProduto = ($winNome -replace '^Windows\s+', '')
    $display = $ver.DisplayVersion
    if (-not $display) { $display = $ver.ReleaseId }

    $bateria = @(Get-AkariInternalCimData -ClassName Win32_Battery).Count -gt 0
    $chassi = @(Get-AkariInternalCimData -ClassName Win32_SystemEnclosure | ForEach-Object { @(Get-AkariInternalValue -InputObject $_ -Name 'ChassisTypes') })
    $tipos = @($chassi | Where-Object { $null -ne $_ } | ForEach-Object { [int]$_ })
    $portatil = @($tipos | Where-Object { $_ -in 8, 9, 10, 11, 14, 30, 31, 32 }).Count -gt 0
    # a known desktop chassis wins over a battery (USB UPS shows up as Win32_Battery)
    $desktop = @($tipos | Where-Object { $_ -in 3, 4, 5, 6, 7, 13, 15, 16, 24, 35, 36 }).Count -gt 0
    $notebook = $portatil -or ($bateria -and -not $desktop)

    $drive = $env:SystemDrive
    if (-not $drive) { $drive = 'C:' }
    $disco = Get-AkariInternalSystemDisk -Drive $drive

    $info = [pscustomobject]@{
        CpuNome        = $cpuNome
        Nucleos        = $nucleos
        Threads        = $threads
        CpuHibrida     = [bool]$hibrida
        CpuFabricante  = $fabCpu
        Gpus           = @($gpus)
        GpuFabricantes = @($gpus | ForEach-Object { $_.Fabricante } | Select-Object -Unique)
        GpuPrincipal   = $principal
        RamGB          = [math]::Round($instalado / 1GB, 1)
        RamTipo        = Get-AkariInternalRamType -Code $tipoCodigo
        RamMTs         = $ramMts
        Pentes         = $pentes.Count
        WindowsNome    = $winNome
        WindowsProduto = $winProduto
        Edicao         = $ver.EditionID
        EdicaoFamilia  = Get-AkariInternalEditionFamily -EditionId $ver.EditionID
        Build          = $build
        DisplayVersion = $display
        Notebook       = [bool]$notebook
        DiscoSistema   = $drive
        DiscoTipo      = $disco.Tipo
        DiscoModelo    = $disco.Modelo
        DiscoTamanhoGB = $disco.TamanhoGB
        DiscoLivreGB   = $disco.LivreGB
        PowerShell     = $PSVersionTable.PSVersion.ToString()
        Coletado       = Get-Date
    }
    Set-Variable -Name AkariSystemInfoCache -Scope Script -Value $info
    return $info
}

function Get-AkariInternalCpuPercent {
    <#
    .SYNOPSIS
        Total CPU % from a PerformanceCounter kept alive in this runspace.
    .DESCRIPTION
        The first NextValue() of a new counter is always 0, so a new counter is primed
        and read again after 250 ms. Falls back to Win32_Processor.LoadPercentage.
    .OUTPUTS
        [double] or $null.
    #>
    [CmdletBinding()]
    param()
    $c = Get-Variable -Name AkariCpuCounter -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -eq $c) {
        try {
            $c = [System.Diagnostics.PerformanceCounter]::new('Processor', '% Processor Time', '_Total')
            [void]$c.NextValue()
            Start-Sleep -Milliseconds 250
            Set-Variable -Name AkariCpuCounter -Scope Script -Value $c
        } catch {
            $c = $null
        }
    }
    if ($null -ne $c) {
        try { return [math]::Round([double]$c.NextValue(), 1) } catch { Write-Verbose $_.Exception.Message }
    }
    $load = @(Get-AkariInternalCimData -ClassName Win32_Processor | ForEach-Object { Get-AkariInternalValue -InputObject $_ -Name 'LoadPercentage' } |
            Where-Object { $null -ne $_ })
    if ($load.Count -eq 0) { return $null }
    return [math]::Round([double](($load | Measure-Object -Average).Average), 1)
}

function Get-AkariInternalMemoryInfo {
    <#
    .SYNOPSIS
        Total and available physical memory (Microsoft.VisualBasic ComputerInfo).
    .OUTPUTS
        { TotalBytes; LivreBytes }
    #>
    [CmdletBinding()]
    param()
    Add-Type -AssemblyName Microsoft.VisualBasic
    $ci = [Microsoft.VisualBasic.Devices.ComputerInfo]::new()
    return [pscustomobject]@{ TotalBytes = [double]$ci.TotalPhysicalMemory; LivreBytes = [double]$ci.AvailablePhysicalMemory }
}

function Get-AkariInternalProcessCount {
    <#
    .SYNOPSIS
        Number of processes and threads of the PC.
    .OUTPUTS
        { Processos; Threads }
    #>
    [CmdletBinding()]
    param()
    $procs = [System.Diagnostics.Process]::GetProcesses()
    $t = 0
    foreach ($p in $procs) {
        try { $t += $p.Threads.Count } catch { Write-Verbose $_.Exception.Message }
        $p.Dispose()
    }
    return [pscustomobject]@{ Processos = $procs.Count; Threads = $t }
}

function Get-AkariLiveSample {
    <#
    .SYNOPSIS
        One live sample for the Painel cards.
    .OUTPUTS
        { Data; CpuPct; RamUsadaGB; RamTotalGB; RamPct; Processos; Threads }
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $cpu = Get-AkariInternalCpuPercent
    $mem = Get-AkariInternalMemoryInfo
    $pc = Get-AkariInternalProcessCount
    $usada = $mem.TotalBytes - $mem.LivreBytes
    $pct = 0.0
    if ($mem.TotalBytes -gt 0) { $pct = [math]::Round(100.0 * $usada / $mem.TotalBytes, 1) }
    return [pscustomobject]@{
        Data       = Get-Date
        CpuPct     = $cpu
        RamUsadaGB = [math]::Round($usada / 1GB, 2)
        RamTotalGB = [math]::Round($mem.TotalBytes / 1GB, 1)
        RamPct     = $pct
        Processos  = $pc.Processos
        Threads    = $pc.Threads
    }
}

function Get-AkariRunningServiceCount {
    <#
    .SYNOPSIS
        Number of running services.
    .OUTPUTS
        [int]
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param()
    return @(Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Running' }).Count
}

function Start-AkariStatsSampler {
    <#
    .SYNOPSIS
        Starts the live sampler job (one sample per interval) and calls OnSample on the UI thread.
    .DESCRIPTION
        Reads only (it also runs in -DryRun). A sampler already running is reused.
        The worker body is self-contained (section 11): Get-AkariLiveSample in a loop until
        Test-AkariAsyncCancel, the PerformanceCounter stays alive for the whole job.
    .PARAMETER OnSample
        param($Sample) called by the async pump on the UI thread.
    .PARAMETER IntervalMs
        Interval between samples. Default 1000.
    .OUTPUTS
        Handle of Invoke-AkariAsync.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][scriptblock]$OnSample,
        [ValidateRange(250, 60000)][int]$IntervalMs = 1000
    )
    $ErrorActionPreference = 'Stop'
    if (-not $PSCmdlet.ShouldProcess('stats', 'start sampler')) { return $null }
    $atual = Get-Variable -Name AkariStatsSampler -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -ne $atual -and [string](Get-AkariInternalValue -InputObject $atual -Name 'State') -eq 'Running') { return $atual }

    $callback = $OnSample
    $onProgress = { param($Data, $Handle) $null = $Handle; & $callback $Data }.GetNewClosure()
    $body = {
        param($Job, $Arguments)
        $intervalo = [int]$Arguments.IntervalMs
        while (-not (Test-AkariAsyncCancel -Job $Job)) {
            Send-AkariAsyncProgress -Job $Job -Data (Get-AkariLiveSample)
            $restante = $intervalo
            while ($restante -gt 0 -and -not (Test-AkariAsyncCancel -Job $Job)) {
                $passo = [math]::Min(200, $restante)
                Start-Sleep -Milliseconds $passo
                $restante -= $passo
            }
        }
    }
    $h = Invoke-AkariAsync -Name 'stats-sampler' -ScriptBlock $body -Arguments @{ IntervalMs = $IntervalMs } -OnProgress $onProgress
    Set-Variable -Name AkariStatsSampler -Scope Script -Value $h
    return $h
}

function Stop-AkariStatsSampler {
    <#
    .SYNOPSIS
        Stops the live sampler started by Start-AkariStatsSampler (cooperative).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $ErrorActionPreference = 'Stop'
    $h = Get-Variable -Name AkariStatsSampler -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -eq $h) { return }
    if (-not $PSCmdlet.ShouldProcess('stats', 'stop sampler')) { return }
    if ([string](Get-AkariInternalValue -InputObject $h -Name 'State') -eq 'Running') { Stop-AkariAsync -Handle $h }
    Set-Variable -Name AkariStatsSampler -Scope Script -Value $null
}

function Invoke-AkariIdleSnapshot {
    <#
    .SYNOPSIS
        Waits until the PC is idle and averages a few samples (RAM, processes, services).
    .DESCRIPTION
        Idle = CPU below 20% for IdleSeconds readings in a row (one per second; the count
        restarts when it goes above). Then Samples readings of 1 s are averaged.
        Progress: { Fase='aguardando'; Restante } and { Fase='amostrando'; Amostra; Total }.
    .PARAMETER Job
        Worker job (progress and cancellation).
    .PARAMETER IdleSeconds
        Idle seconds required. Default 30.
    .PARAMETER Samples
        Samples to average. Default 10.
    .PARAMETER MaxWaitSeconds
        Gives up (Motivo 'naoOcioso') after this many seconds waiting. Default 180.
    .OUTPUTS
        { Ok; Snapshot { Data; RamUsadaGB; RamTotalGB; Processos; Servicos; Amostras; Build }; Motivo }
    #>
    [CmdletBinding()]
    param(
        [object]$Job,
        [ValidateRange(1, 600)][int]$IdleSeconds = 30,
        [ValidateRange(1, 120)][int]$Samples = 10,
        [ValidateRange(1, 3600)][int]$MaxWaitSeconds = 180
    )
    $ErrorActionPreference = 'Stop'
    $limiar = 20
    $seguidos = 0
    $esperados = 0
    [void](Get-AkariInternalCpuPercent)
    while ($seguidos -lt $IdleSeconds) {
        if (Test-AkariInternalCancel -Job $Job) { return [pscustomobject]@{ Ok = $false; Snapshot = $null; Motivo = 'cancelado' } }
        if ($esperados -ge $MaxWaitSeconds) {
            Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.stats.naoOcioso' -Arguments @($MaxWaitSeconds))
            return [pscustomobject]@{ Ok = $false; Snapshot = $null; Motivo = 'naoOcioso' }
        }
        Start-Sleep -Seconds 1
        $esperados++
        $cpu = Get-AkariInternalCpuPercent
        if ($null -ne $cpu -and $cpu -lt $limiar) { $seguidos++ } else { $seguidos = 0 }
        Send-AkariInternalProgress -Job $Job -Data ([pscustomobject]@{ Fase = 'aguardando'; Restante = ($IdleSeconds - $seguidos) })
    }

    $ram = 0.0
    $total = 0.0
    $procs = 0.0
    $servs = 0.0
    for ($i = 1; $i -le $Samples; $i++) {
        if (Test-AkariInternalCancel -Job $Job) { return [pscustomobject]@{ Ok = $false; Snapshot = $null; Motivo = 'cancelado' } }
        $mem = Get-AkariInternalMemoryInfo
        $ram += ($mem.TotalBytes - $mem.LivreBytes)
        $total = $mem.TotalBytes
        $procs += (Get-AkariInternalProcessCount).Processos
        $servs += (Get-AkariRunningServiceCount)
        Send-AkariInternalProgress -Job $Job -Data ([pscustomobject]@{ Fase = 'amostrando'; Amostra = $i; Total = $Samples })
        if ($i -lt $Samples) { Start-Sleep -Seconds 1 }
    }
    $snap = [pscustomobject]@{
        Data       = Get-Date
        RamUsadaGB = [math]::Round(($ram / $Samples) / 1GB, 2)
        RamTotalGB = [math]::Round($total / 1GB, 1)
        Processos  = [int][math]::Round($procs / $Samples)
        Servicos   = [int][math]::Round($servs / $Samples)
        Amostras   = $Samples
        Build      = Get-AkariInternalOsBuild
    }
    return [pscustomobject]@{ Ok = $true; Snapshot = $snap; Motivo = $null }
}

function Get-AkariInternalStatsSnapshot {
    <#
    .SYNOPSIS
        Snapshots stored in stats.json (unreadable file -> AVISO and empty list).
    .OUTPUTS
        snapshot objects (enumerated), oldest first.
    #>
    [CmdletBinding()]
    param()
    $path = Get-AkariPath -Name Stats
    if (-not (Test-Path -LiteralPath $path)) { return }
    try {
        $j = Read-AkariJson -Path $path
        @(Get-AkariInternalValue -InputObject $j -Name 'snapshots') | Where-Object { $null -ne $_ }
    } catch {
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.stats.erro' -Arguments @($_.Exception.Message))
    }
}

function Save-AkariStatsSnapshot {
    <#
    .SYNOPSIS
        Appends a snapshot to stats.json (keeps the last 50).
    .DESCRIPTION
        stats.json does not change Windows, so it is written in -DryRun too (section 19.2).
        'depois' without -Preset takes the preset of the last apply (history).
    .PARAMETER Snapshot
        Snapshot of Invoke-AkariIdleSnapshot.
    .PARAMETER Rotulo
        'antes' or 'depois'.
    .PARAMETER Preset
        Preset of the last apply (only used with 'depois').
    .OUTPUTS
        [string] id (yyyyMMdd-HHmmss, -2... on collision) or $null.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][object]$Snapshot,
        [Parameter(Mandatory)][ValidateSet('antes', 'depois')][string]$Rotulo,
        [ValidateSet('seguro', 'gamer', 'extremo')][string]$Preset
    )
    $ErrorActionPreference = 'Stop'
    if (-not $PSCmdlet.ShouldProcess((Get-AkariPath -Name Stats), 'save snapshot')) { return $null }
    try {
        $lista = New-Object System.Collections.Generic.List[object]
        foreach ($s in @(Get-AkariInternalStatsSnapshot)) { $lista.Add($s) }
        $agora = Get-Date
        $base = $agora.ToString('yyyyMMdd-HHmmss')
        $id = $base
        $n = 2
        $ids = @($lista | ForEach-Object { [string](Get-AkariInternalValue -InputObject $_ -Name 'id') })
        while ($ids -contains $id) { $id = '{0}-{1}' -f $base, $n; $n++ }

        $presetFinal = $null
        if ($Rotulo -eq 'depois') {
            if ($Preset) { $presetFinal = $Preset }
            else {
                $ultima = Get-AkariLastApply
                $p = [string](Get-AkariInternalValue -InputObject $ultima -Name 'preset')
                if ($p -in 'seguro', 'gamer', 'extremo') { $presetFinal = $p }
            }
        }
        $build = Get-AkariInternalValue -InputObject $Snapshot -Name 'Build'
        if ($null -eq $build) { $build = Get-AkariInternalOsBuild }
        $entrada = [pscustomobject][ordered]@{
            id         = $id
            data       = $agora.ToString('o')
            rotulo     = $Rotulo
            preset     = $presetFinal
            ramUsadaGB = [double](Get-AkariInternalValue -InputObject $Snapshot -Name 'RamUsadaGB')
            ramTotalGB = [double](Get-AkariInternalValue -InputObject $Snapshot -Name 'RamTotalGB')
            processos  = [int](Get-AkariInternalValue -InputObject $Snapshot -Name 'Processos')
            servicos   = [int](Get-AkariInternalValue -InputObject $Snapshot -Name 'Servicos')
            amostras   = [math]::Max(1, [int](Get-AkariInternalValue -InputObject $Snapshot -Name 'Amostras'))
            build      = [int]$build
        }
        $lista.Add($entrada)
        while ($lista.Count -gt 50) { $lista.RemoveAt(0) }
        Write-AkariJson -Path (Get-AkariPath -Name Stats) -InputObject ([pscustomobject][ordered]@{ versao = 1; snapshots = [object[]]$lista.ToArray() })
        $rotuloTexto = Get-AkariText -Key ('stats.rotulo.' + $Rotulo)
        Write-AkariLog -Level OK -Message (Get-AkariText -Key 'log.msg.stats.snapshot' -Arguments @($rotuloTexto,
                (Format-AkariNumber -Value $entrada.ramUsadaGB -Decimals 1), $entrada.processos, $entrada.servicos))
        return $id
    } catch {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.stats.erro' -Arguments @($_.Exception.Message))
        return $null
    }
}

function Get-AkariInternalLastBoot {
    <#
    .SYNOPSIS
        Last boot time of Windows.
    .OUTPUTS
        [datetime] or $null.
    #>
    [CmdletBinding()]
    param()
    $os = @(Get-AkariInternalCimData -ClassName Win32_OperatingSystem) | Select-Object -First 1
    return ConvertTo-AkariInternalDate -Value (Get-AkariInternalValue -InputObject $os -Name 'LastBootUpTime')
}

function Get-AkariStatsComparison {
    <#
    .SYNOPSIS
        Data of the Antes x Depois card.
    .DESCRIPTION
        Antes = latest 'antes'. Depois = latest 'depois' after it. ProximoRotulo = 'depois'
        when there is an 'antes', the last apply (history) is after it and the PC restarted
        after that apply; otherwise 'antes'. SugerirDepois = 'depois' is next and there is no
        'depois' measured after the last apply.
    .OUTPUTS
        { Antes; Depois; ProximoRotulo; SugerirDepois }
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $snaps = @(Get-AkariInternalStatsSnapshot)
    $comData = @($snaps | ForEach-Object {
            [pscustomobject]@{ S = $_; D = (ConvertTo-AkariInternalDate -Value (Get-AkariInternalValue -InputObject $_ -Name 'data'))
                R = [string](Get-AkariInternalValue -InputObject $_ -Name 'rotulo') }
        } | Where-Object { $null -ne $_.D } | Sort-Object -Property D)
    $antes = @($comData | Where-Object { $_.R -eq 'antes' }) | Select-Object -Last 1
    $depois = $null
    if ($null -ne $antes) {
        $depois = @($comData | Where-Object { $_.R -eq 'depois' -and $_.D -gt $antes.D }) | Select-Object -Last 1
    }
    $ultimaData = $null
    try {
        $ultima = Get-AkariLastApply
        $ultimaData = ConvertTo-AkariInternalDate -Value (Get-AkariInternalValue -InputObject $ultima -Name 'data')
    } catch {
        Write-Verbose $_.Exception.Message
    }
    $proximo = 'antes'
    $sugerir = $false
    if ($null -ne $antes -and $null -ne $ultimaData -and $ultimaData -gt $antes.D) {
        $boot = Get-AkariInternalLastBoot
        if ($null -ne $boot -and $boot -gt $ultimaData) {
            $proximo = 'depois'
            $sugerir = ($null -eq $depois -or $depois.D -lt $ultimaData)
        }
    }
    $antesObj = $null
    $depoisObj = $null
    if ($null -ne $antes) { $antesObj = $antes.S }
    if ($null -ne $depois) { $depoisObj = $depois.S }
    return [pscustomobject]@{ Antes = $antesObj; Depois = $depoisObj; ProximoRotulo = $proximo; SugerirDepois = [bool]$sugerir }
}
