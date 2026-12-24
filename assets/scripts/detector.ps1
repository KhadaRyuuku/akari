#Requires -Version 5.1
# Akari Optimizer v5 - hardware report (READ-ONLY). Origin: _scripts/detector.ps1 (V2). Changes nothing.
$ErrorActionPreference = 'SilentlyContinue'

function Write-AkariSection { param([string]$Texto) Write-Output ''; Write-Output ('--- {0} ---' -f $Texto) }

$os = Get-CimInstance -ClassName Win32_OperatingSystem
$cs = Get-CimInstance -ClassName Win32_ComputerSystem
$cpu = @(Get-CimInstance -ClassName Win32_Processor)
$gpu = @(Get-CimInstance -ClassName Win32_VideoController)

Write-AkariSection 'SYSTEM'
Write-Output ('Windows      : {0}' -f $os.Caption)
Write-Output ('Version      : {0} (build {1})' -f (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').DisplayVersion, $os.BuildNumber)
$up = (Get-Date) - $os.LastBootUpTime
Write-Output ('Up for       : {0}d {1}h {2}m' -f $up.Days, $up.Hours, $up.Minutes)

Write-AkariSection 'CPU'
foreach ($c in $cpu) {
    Write-Output $c.Name.Trim()
    Write-Output ('  Cores: {0} | Threads: {1} | Base clock: {2} MHz' -f $c.NumberOfCores, $c.NumberOfLogicalProcessors, $c.MaxClockSpeed)
    if ($c.Manufacturer -eq 'GenuineIntel' -and $c.NumberOfLogicalProcessors -gt $c.NumberOfCores -and $c.NumberOfLogicalProcessors -lt (2 * $c.NumberOfCores)) {
        $p = $c.NumberOfLogicalProcessors - $c.NumberOfCores
        Write-Output ('  Probably a hybrid CPU: {0} P-cores + {1} E-cores' -f $p, ($c.NumberOfCores - $p))
    }
}
$bateria = @(Get-CimInstance -ClassName Win32_Battery).Count -gt 0
$chassi = @((Get-CimInstance -ClassName Win32_SystemEnclosure).ChassisTypes)
if ($bateria -or ($chassi | Where-Object { $_ -in 8, 9, 10, 14, 31, 32 })) { Write-Output 'Type: NOTEBOOK' } else { Write-Output 'Type: desktop' }

Write-AkariSection 'MEMORY'
Write-Output ('Installed: {0} GB' -f [math]::Round($cs.TotalPhysicalMemory / 1GB, 1))
$pentes = @(Get-CimInstance -ClassName Win32_PhysicalMemory)
foreach ($p in $pentes) {
    $vel = $p.ConfiguredClockSpeed
    if (-not $vel) { $vel = $p.Speed }
    Write-Output ('  Slot {0}: {1} GB @ {2} MT/s' -f $p.DeviceLocator, [math]::Round($p.Capacity / 1GB, 0), $vel)
}
if ($pentes.Count -eq 1) { Write-Output '[ATENCAO] Only 1 module = single channel: in games it costs more FPS than any tweak.' }

Write-AkariSection 'GPU'
# AdapterRAM (WMI) is uint32 and saturates at 4 GB: the real VRAM is HardwareInformation.qwMemorySize
$vram = @{}
foreach ($k in @(Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}' | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
    $p = Get-ItemProperty -LiteralPath $k.PSPath
    $q = $p.'HardwareInformation.qwMemorySize'
    if ($p.DriverDesc -and $q) { $vram[[string]$p.DriverDesc] = [double]$q }
}
foreach ($g in $gpu) {
    Write-Output $g.Name
    if ($vram.ContainsKey([string]$g.Name)) { Write-Output ('  VRAM: {0} GB' -f [math]::Round($vram[[string]$g.Name] / 1GB, 1)) }
    Write-Output ('  Driver: {0}' -f $g.DriverVersion)
    if ($g.CurrentRefreshRate) {
        Write-Output ('  Mode: {0}x{1} @ {2} Hz' -f $g.CurrentHorizontalResolution, $g.CurrentVerticalResolution, $g.CurrentRefreshRate)
        if ($g.CurrentRefreshRate -le 60) { Write-Output '  [DICA] if your monitor supports more than 60 Hz, it is NOT configured (ms-settings:display-advanced)' }
    }
}

Write-AkariSection 'STORAGE'
foreach ($d in @(Get-PhysicalDisk)) {
    Write-Output ('{0} {1} GB | {2} | Health: {3}' -f $d.FriendlyName, [math]::Round($d.Size / 1GB, 0), $d.MediaType, $d.HealthStatus)
    if ($d.HealthStatus -ne 'Healthy') { Write-Output '  [ALERTA] disk reporting a problem: back up NOW' }
}
$sys = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='C:'"
if ($sys -and $sys.Size) {
    $pct = [math]::Round(($sys.FreeSpace / $sys.Size) * 100, 0)
    Write-Output ('Drive C: {0} GB free of {1} GB ({2}%)' -f [math]::Round($sys.FreeSpace / 1GB, 1), [math]::Round($sys.Size / 1GB, 1), $pct)
    if ($pct -lt 10) { Write-Output '[ALERTA] less than 10% free: an SSD loses a lot of performance like this' }
}
Write-Output ''
Write-Output 'Hardware bottlenecks are not solved by the registry: read the [ATENCAO] / [ALERTA] lines first.'
exit 0
