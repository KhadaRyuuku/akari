#Requires -Version 5.1
# Akari Optimizer v5 - system health check (READ-ONLY). Origin: _scripts/saude.ps1 (V2).
# Changes nothing: only detects damage left by old optimization packs. Exit 0 always (diagnostic).
$ErrorActionPreference = 'SilentlyContinue'
$script:Alertas = 0

function Write-AkariOk { param([string]$Texto) Write-Output ('[OK]     {0}' -f $Texto) }
function Write-AkariInfo { param([string]$Texto) Write-Output ('[INFO]   {0}' -f $Texto) }
function Write-AkariAlert { param([string]$Texto) Write-Output ('[ALERTA] {0}' -f $Texto); $script:Alertas++ }
function Write-AkariSection { param([string]$Texto) Write-Output ''; Write-Output ('--- {0} ---' -f $Texto) }
function Get-AkariValue { param([string]$Path, [string]$Name) (Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue).$Name }

$sys32 = [Environment]::SystemDirectory

Write-AkariSection 'SECURITY'
$temDefender = [bool](Get-Service -Name WinDefend -ErrorAction SilentlyContinue)
$avs = @(Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue)
$avOn = @($avs | Where-Object { (($_.productState -shr 8) -band 0xFF) -in 0x10, 0x11 })
if ($avOn.Count -gt 0) {
    Write-AkariOk ('Antivirus active: {0}' -f (($avOn | ForEach-Object { $_.displayName }) -join ', '))
} elseif (-not $temDefender) {
    Write-AkariAlert 'NO active antivirus and the Defender service does NOT exist (removed). If on purpose, run on-demand scans.'
} else {
    $mp = Get-MpComputerStatus -ErrorAction SilentlyContinue
    if ($mp -and $mp.RealTimeProtectionEnabled) { Write-AkariOk 'Windows Defender real-time protection on' }
    elseif ($mp) { Write-AkariAlert 'Defender real-time protection OFF. Turn it on in Windows Security.' }
    else { Write-AkariAlert 'Defender installed but not responding, and no other antivirus is active.' }
}
$wu = Get-Service -Name wuauserv
if ($wu -and $wu.StartType -eq 'Disabled') { Write-AkariAlert 'Windows Update DISABLED. Real security risk. Enable it again.' }
elseif ($wu) { Write-AkariOk ('Windows Update: {0}' -f $wu.StartType) }
if ((Get-AkariValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore' -Name 'DisableSR') -eq 1) {
    Write-AkariAlert 'System Restore blocked by policy.'
} else {
    $rp = @(Get-ComputerRestorePoint).Count
    if ($rp -gt 0) { Write-AkariOk ('System Restore active ({0} restore point(s))' -f $rp) }
    else { Write-AkariAlert 'No restore point exists. Create one in the Backup tab before any tweak.' }
}

Write-AkariSection 'MEMORY AND DISK'
$cs = Get-CimInstance -ClassName Win32_ComputerSystem
if ($cs.AutomaticManagedPagefile) { Write-AkariOk 'Page file: managed by Windows (correct)' }
else {
    $pf = @(Get-CimInstance -ClassName Win32_PageFileSetting)
    if ($pf.Count -eq 0) { Write-AkariAlert 'PAGE FILE DISABLED. Causes crashes and stutter in modern games.' }
    else { Write-AkariInfo ('Manual page file: {0}-{1} MB' -f $pf[0].InitialSize, $pf[0].MaximumSize) }
}
$mm = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
$pref = Get-AkariValue -Path ($mm + '\PrefetchParameters') -Name 'EnablePrefetcher'
if ($null -eq $pref -or $pref -eq 3) { Write-AkariOk 'Prefetcher: default (3)' }
else { Write-AkariAlert ('Prefetcher = {0}. Should be 3: lower values make boot and apps SLOWER.' -f $pref) }
$sm = Get-Service -Name SysMain
if ($sm -and $sm.StartType -eq 'Disabled') { Write-AkariAlert 'SysMain DISABLED. Optimization myth: Windows uses it to preload apps.' }
elseif ($sm) { Write-AkariOk ('SysMain: {0}' -f $sm.StartType) }
Write-AkariInfo ('Installed RAM: {0} GB' -f [math]::Round($cs.TotalPhysicalMemory / 1GB, 1))

Write-AkariSection 'SCHEDULING AND LATENCY'
$w32 = Get-AkariValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation'
Write-AkariInfo ('Win32PrioritySeparation = {0} (recommended: 38 / 0x26)' -f $w32)
$cs1 = Get-AkariValue -Path 'HKLM:\SYSTEM\ControlSet001\Control\PriorityControl' -Name 'Win32PrioritySeparation'
if ($null -ne $cs1 -and $cs1 -ne $w32) { Write-AkariAlert ('ControlSet001 has a DIFFERENT value ({0}): an old pack wrote to the wrong control set.' -f $cs1) }
$sp = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
$sysr = Get-AkariValue -Path $sp -Name 'SystemResponsiveness'
if ($sysr -eq 0) { Write-AkariAlert 'SystemResponsiveness = 0. Removes the MMCSS reserve: causes audio crackle.' }
elseif ($null -eq $sysr) { Write-AkariInfo 'SystemResponsiveness: default (20)' }
else { Write-AkariInfo ('SystemResponsiveness = {0} (default 20, recommended 10)' -f $sysr) }
switch (Get-AkariValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode') {
    2 { Write-AkariOk 'HAGS (hardware GPU scheduling): ON' }
    1 { Write-AkariInfo 'HAGS: off' }
    default { Write-AkariInfo 'HAGS: not set, or the GPU/driver does not support it' }
}
$desk = 'HKCU:\Control Panel\Desktop'
if ((Get-AkariValue -Path $desk -Name 'AutoEndTasks') -eq '1') { Write-AkariAlert 'AutoEndTasks = 1. Windows closes hung apps without asking: unsaved work is lost.' }
$hung = Get-AkariValue -Path $desk -Name 'HungAppTimeout'
if ($hung -and [int]$hung -lt 5000) { Write-AkariAlert ('HungAppTimeout = {0} ms (default 5000). Too low.' -f $hung) }

Write-AkariSection 'SERVICES OLD PACKS USUALLY BREAK'
foreach ($n in @('AudioEndpointBuilder', 'Audiosrv', 'BITS', 'CryptSvc', 'Dhcp', 'Dnscache', 'EventLog', 'Ndu', 'nvlddmkm', 'Themes', 'WSearch')) {
    $s = Get-Service -Name $n
    if (-not $s) { continue }
    if ($s.StartType -eq 'Disabled') { Write-AkariAlert ('{0} DISABLED' -f $n) } else { Write-AkariOk ('{0}: {1}' -f $n, $s.StartType) }
}
$sp2 = Get-Service -Name Spooler
if ($sp2 -and $sp2.StartType -eq 'Disabled') { Write-AkariInfo 'Spooler (print queue) disabled: fine if on purpose and the PC does not print.' }
elseif ($sp2) { Write-AkariOk ('Spooler: {0}' -f $sp2.StartType) }

Write-AkariSection 'POWER'
$bat = @(Get-CimInstance -ClassName Win32_Battery).Count
if ($bat -gt 0) { Write-AkariInfo 'NOTEBOOK detected: do not use Ultimate Performance on battery (more heat, no relevant FPS gain).' }
else { Write-AkariOk 'Desktop detected (no battery).' }
Write-AkariInfo ('Active power scheme: {0}' -f (Get-AkariValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes' -Name 'ActivePowerScheme'))

Write-AkariSection 'NETWORK'
$nti = Get-AkariValue -Path $sp -Name 'NetworkThrottlingIndex'
if ($nti -is [string]) { Write-AkariAlert ('NetworkThrottlingIndex is TEXT (''{0}''). It must be a DWORD: as it is, it does nothing.' -f $nti) }
elseif ($null -eq $nti) { Write-AkariInfo 'NetworkThrottlingIndex: default (10)' }
else { Write-AkariInfo ('NetworkThrottlingIndex = {0} (4294967295 = disabled)' -f $nti) }
$tcp = Get-NetTCPSetting -SettingName Internet -ErrorAction SilentlyContinue
if ($tcp) {
    if ([string]$tcp.AutoTuningLevelLocal -ne 'Normal') { Write-AkariAlert ('TCP auto-tuning = {0}: limits download speed. Default is Normal.' -f $tcp.AutoTuningLevelLocal) }
    else { Write-AkariOk 'TCP auto-tuning: Normal' }
}

Write-AkariSection 'PLACEBOS AND LEFTOVERS OF OLD PACKS'
$gsm = Get-AkariValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' -Name 'GPU_SCHEDULER_MODE'
if ($gsm) { Write-AkariAlert ('GPU_SCHEDULER_MODE = {0}. This variable does NOT exist in Windows: pure placebo.' -f $gsm) }
foreach ($k in @(Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings' -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -notmatch '^\{?[0-9a-fA-F]{8}-' })) {
    Write-AkariAlert ('CORRUPTED registry key in PowerSettings: {0} (.reg file saved with the wrong encoding)' -f ($k.PSChildName -replace '[^\x20-\x7E]', '?'))
}
if ((Get-AkariValue -Path $mm -Name 'DisablePagingExecutive') -eq 1) { Write-AkariInfo 'DisablePagingExecutive = 1 (kernel kept in RAM). Gain not proven; harmless with 16 GB+.' }

Write-AkariSection 'AUDIT CHECKS (11/2026)'
$trim = (& (Join-Path $sys32 'fsutil.exe') behavior query DisableDeleteNotify 2>&1) -join ' '
if ($trim -match 'NTFS DisableDeleteNotify = 1') { Write-AkariAlert 'TRIM OFF on NTFS. SSD loses performance and wears more (fsutil behavior set DisableDeleteNotify 0).' }
elseif ($trim -match 'NTFS DisableDeleteNotify = 0') { Write-AkariOk 'TRIM on' }
if ((Get-AkariValue -Path $mm -Name 'LargeSystemCache') -eq 1) { Write-AkariAlert 'LargeSystemCache = 1 (server mode). On a personal PC the default is 0.' }
$mo = Get-AkariValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel' -Name 'MitigationOptions'
if ($null -ne $mo -and (($mo | ForEach-Object { '{0:X2}' -f $_ }) -join '') -match '2') { Write-AkariAlert 'System exploit mitigations forced OFF (MitigationOptions). Some anti-cheats depend on them.' }
if ((Get-AkariValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -Name 'OverlayTestMode') -eq 5) { Write-AkariInfo 'MPO off (OverlayTestMode=5). Keep it only if there was flicker or black screen with several monitors.' }
if ((Get-AkariValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff') -eq 1 -and $bat -gt 0) { Write-AkariAlert 'PowerThrottlingOff = 1 on a NOTEBOOK: costs battery and temperature.' }
if ((Get-AkariValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -Name 'NoAutoUpdate') -eq 1) { Write-AkariInfo 'Automatic updates blocked by policy (NoAutoUpdate=1). Install the cumulative updates manually.' }
Write-AkariInfo ('Windows build: {0}.{1}' -f [Environment]::OSVersion.Version.Build, (Get-AkariValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name 'UBR'))
$ger = @(Get-Process -Name 'ParkControl', 'ProcessLasso', 'QuickCPU', 'bitsumsessionagent' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name -Unique)
if ($ger.Count -gt 0) { Write-AkariAlert ('Third-party power manager running: {0}. It overrides the power plan.' -f ($ger -join ', ')) }
$pentes = @(Get-CimInstance -ClassName Win32_PhysicalMemory)
$canais = @($pentes | ForEach-Object { if ($_.DeviceLocator -match 'Channel([A-Z])') { $Matches[1] } } | Sort-Object -Unique)
if ($pentes.Count -ge 1 -and $canais.Count -le 1) { Write-AkariInfo ('RAM in single channel ({0} module(s)). A second identical module is the biggest hardware gain for games.' -f $pentes.Count) }
$bcd = (& (Join-Path $sys32 'bcdedit.exe') /enum '{current}' 2>&1) -join "`n"
foreach ($v in @('useplatformclock', 'useplatformtick', 'disabledynamictick', 'tscsyncpolicy')) {
    if ($bcd -match "(?m)^$v\s+(\S+)") { Write-AkariInfo ('BCD: {0} = {1} (not default; keep only if you measured a gain)' -f $v, $Matches[1]) }
}

Write-Output ''
if ($script:Alertas -eq 0) { Write-Output 'NO ALERT. System in a healthy state.' }
else { Write-Output ('{0} ALERT(S) FOUND. "Fix old packs" (Maintenance) restores the Windows defaults.' -f $script:Alertas) }
exit 0
