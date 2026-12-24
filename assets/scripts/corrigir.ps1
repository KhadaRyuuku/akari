#Requires -Version 5.1
# Akari Optimizer v5 - fixes typical damage of old optimization packs. Origin: _scripts/corrigir.ps1 (V2).
# Every fix RESTORES a Windows default; no installed app is touched. Non-interactive.
# NOT reversible on purpose (see _scripts/desfazer-tudo.ps1 of V2): undoing would bring the defect back.
# To go back to a state before it, use System Restore (rstrui.exe).
# Fullscreen Optimizations are no longer reset here: in v5 the fso-off tweak is a deliberate choice
# with its own undo. SysMain: the manifest passes -ManterSysMainDesativado (sysmain-off is a deliberate
# tweak); without the switch a disabled SysMain goes back to Automatic.
param(
    [switch]$ManterSysMainDesativado,
    [switch]$NaoMexerNoPagefile
)

$script:Ok = 0
$script:Erros = 0
function Write-AkariFix { param([string]$Texto) Write-Output ('[OK] {0}' -f $Texto); $script:Ok++ }
function Write-AkariSkip { param([string]$Texto) Write-Output ('[--] {0}' -f $Texto) }
function Get-AkariValue { param([string]$Path, [string]$Name) (Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue).$Name }
function Remove-AkariValueIfPresent {
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Path, [string]$Name, [string]$Motivo)
    if ($null -eq (Get-AkariValue -Path $Path -Name $Name)) { Write-AkariSkip ('{0} (already absent)' -f $Name); return }
    if ($PSCmdlet.ShouldProcess("$Path\$Name", 'remove')) {
        Remove-ItemProperty -LiteralPath $Path -Name $Name -Force -ErrorAction SilentlyContinue
        Write-AkariFix ('{0} removed ({1})' -f $Name, $Motivo)
    }
}
function Write-AkariRegValue {
    param([string]$Path, [string]$Name, [object]$Value, [string]$Type, [string]$Motivo)
    Set-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -Type $Type -Force -ErrorAction SilentlyContinue
    if ("$(Get-AkariValue -Path $Path -Name $Name)" -eq "$Value") { Write-AkariFix ('{0} = {1} ({2})' -f $Name, $Value, $Motivo) }
    else { Write-Output ('[ERRO] {0}: could not write {1}' -f $Name, $Path); $script:Erros++ }
}
function Restore-AkariServiceStartup {
    param([string]$Nome, [string]$Tipo, [string]$Motivo)
    $s = Get-Service -Name $Nome -ErrorAction SilentlyContinue
    if (-not $s) { return }
    if ($s.StartType -ne 'Disabled') { Write-AkariSkip ('{0} ok ({1})' -f $Nome, $s.StartType); return }
    Set-Service -Name $Nome -StartupType $Tipo -ErrorAction SilentlyContinue
    if ((Get-Service -Name $Nome -ErrorAction SilentlyContinue).StartType -eq $Tipo) { Write-AkariFix ('service {0} -> {1} ({2})' -f $Nome, $Tipo, $Motivo) }
    else { Write-Output ('[ERRO] service {0} is still disabled' -f $Nome); $script:Erros++ }
}

Write-Output '--- PLACEBOS AND LEFTOVERS ---'
Remove-AkariValueIfPresent -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' -Name 'GPU_SCHEDULER_MODE' -Motivo 'variable that does not exist in Windows: pure placebo'
$lixo = @(Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings' -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -notmatch '^\{?[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-' })
foreach ($k in $lixo) {
    Remove-Item -LiteralPath $k.PSPath -Recurse -Force -ErrorAction SilentlyContinue
    Write-AkariFix 'corrupted PowerSettings key removed (.reg saved with the wrong encoding)'
}
if ($lixo.Count -eq 0) { Write-AkariSkip 'no corrupted key in PowerSettings' }
Remove-AkariValueIfPresent -Path 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'NoInstrumentation' -Motivo 'no effect on performance'
Remove-AkariValueIfPresent -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'NoInstrumentation' -Motivo 'no effect on performance'
if ((Get-AkariValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat' -Name 'AITEnable') -eq 0) {
    Remove-AkariValueIfPresent -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat' -Name 'AITEnable' -Motivo 'breaks compatibility shims without any FPS gain'
}

Write-Output '--- MEMORY, PREFETCH AND PAGE FILE ---'
$mm = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
$pp = $mm + '\PrefetchParameters'
$ep = Get-AkariValue -Path $pp -Name 'EnablePrefetcher'
if ($null -ne $ep -and $ep -ne 3) { Write-AkariRegValue -Path $pp -Name 'EnablePrefetcher' -Value 3 -Type DWord -Motivo ('was {0}: less Prefetch makes boot and apps SLOWER' -f $ep) }
else { Write-AkariSkip 'EnablePrefetcher already default (3)' }
$es = Get-AkariValue -Path $pp -Name 'EnableSuperfetch'
if ($null -ne $es -and $es -ne 3) { Write-AkariRegValue -Path $pp -Name 'EnableSuperfetch' -Value 3 -Type DWord -Motivo ('was {0}' -f $es) }
# From GPEDIT/06_PowerThrottling_OFF.reg (MegaPack): LargeSystemCache = 1 is the file SERVER mode and makes games worse
if ((Get-AkariValue -Path $mm -Name 'LargeSystemCache') -eq 1) { Write-AkariRegValue -Path $mm -Name 'LargeSystemCache' -Value 0 -Type DWord -Motivo 'server mode back to the client default' }
else { Write-AkariSkip 'LargeSystemCache ok' }
if ($ManterSysMainDesativado) { Write-AkariSkip 'SysMain kept as it is (-ManterSysMainDesativado)' }
else {
    Restore-AkariServiceStartup -Nome 'SysMain' -Tipo 'Automatic' -Motivo 'Microsoft keeps it on for SSD/NVMe too; standby memory is freed on demand'
    if ((Get-Service -Name SysMain -ErrorAction SilentlyContinue).StartType -eq 'Automatic') { Start-Service -Name SysMain -ErrorAction SilentlyContinue }
}
if ($NaoMexerNoPagefile) { Write-AkariSkip 'page file kept as it is (-NaoMexerNoPagefile)' }
else {
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    if ($cs -and -not $cs.AutomaticManagedPagefile) {
        $pf = @(Get-CimInstance -ClassName Win32_PageFileSetting -ErrorAction SilentlyContinue)
        if ($pf.Count -eq 0) {
            Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -ErrorAction SilentlyContinue
            Write-AkariFix 'page file back to automatic management (it was DISABLED: causes crashes in DX12/UE5)'
        } else { Write-AkariSkip ('manual page file {0}-{1} MB: deliberate setting, kept' -f $pf[0].InitialSize, $pf[0].MaximumSize) }
    } else { Write-AkariSkip 'page file managed by Windows' }
}

Write-Output '--- TIMEOUTS THAT CAUSE DATA LOSS ---'
$desk = 'HKCU:\Control Panel\Desktop'
if ((Get-AkariValue -Path $desk -Name 'AutoEndTasks') -eq '1') { Write-AkariRegValue -Path $desk -Name 'AutoEndTasks' -Value '0' -Type String -Motivo 'with 1 Windows closes hung apps without asking' }
else { Write-AkariSkip 'AutoEndTasks ok' }
$hung = Get-AkariValue -Path $desk -Name 'HungAppTimeout'
if ($hung -and [int]$hung -lt 5000) { Write-AkariRegValue -Path $desk -Name 'HungAppTimeout' -Value '5000' -Type String -Motivo ('was {0} ms' -f $hung) } else { Write-AkariSkip 'HungAppTimeout ok' }
$wka = Get-AkariValue -Path $desk -Name 'WaitToKillAppTimeout'
if ($wka -and [int]$wka -lt 20000) { Write-AkariRegValue -Path $desk -Name 'WaitToKillAppTimeout' -Value '20000' -Type String -Motivo ('was {0} ms' -f $wka) } else { Write-AkariSkip 'WaitToKillAppTimeout ok' }
Remove-AkariValueIfPresent -Path $desk -Name 'LowLevelHooksTimeout' -Motivo 'absent by default; low values break overlay and keyboard hooks'
$ctrl = 'HKLM:\SYSTEM\CurrentControlSet\Control'
$wks = Get-AkariValue -Path $ctrl -Name 'WaitToKillServiceTimeout'
if ($wks -and [int]$wks -lt 5000) { Write-AkariRegValue -Path $ctrl -Name 'WaitToKillServiceTimeout' -Value '5000' -Type String -Motivo ('was {0} ms: low values corrupt data at shutdown' -f $wks) } else { Write-AkariSkip 'WaitToKillServiceTimeout ok' }

Write-Output '--- SCHEDULING AND MULTIMEDIA ---'
$sp = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
if ((Get-AkariValue -Path $sp -Name 'SystemResponsiveness') -eq 0) { Write-AkariRegValue -Path $sp -Name 'SystemResponsiveness' -Value 10 -Type DWord -Motivo 'zero removes the MMCSS reserve and causes audio crackle' }
else { Write-AkariSkip 'SystemResponsiveness ok' }
if ((Get-AkariValue -Path $sp -Name 'NetworkThrottlingIndex') -is [string]) { Remove-AkariValueIfPresent -Path $sp -Name 'NetworkThrottlingIndex' -Motivo 'it was TEXT: written the wrong way it did nothing' }
$pc = 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl'
$cur = Get-AkariValue -Path $pc -Name 'Win32PrioritySeparation'
$cs1 = Get-AkariValue -Path 'HKLM:\SYSTEM\ControlSet001\Control\PriorityControl' -Name 'Win32PrioritySeparation'
if ($null -ne $cs1 -and $cs1 -ne $cur) { Write-AkariRegValue -Path $pc -Name 'Win32PrioritySeparation' -Value 2 -Type DWord -Motivo ('Windows default; control sets differed (Current={0}, CS001={1})' -f $cur, $cs1) }
elseif ($cur -notin @(2, 38)) { Write-AkariRegValue -Path $pc -Name 'Win32PrioritySeparation' -Value 2 -Type DWord -Motivo ('Windows default; was {0}: exotic value of an old pack' -f $cur) }
else { Write-AkariSkip ('Win32PrioritySeparation ok ({0})' -f $cur) }

Write-Output '--- SERVICES WRONGLY DISABLED ---'
$restaurar = [ordered]@{
    'Ndu' = 'Automatic'; 'wuauserv' = 'Manual'; 'BITS' = 'Manual'; 'CryptSvc' = 'Automatic'; 'Dnscache' = 'Automatic'
    'Audiosrv' = 'Automatic'; 'AudioEndpointBuilder' = 'Automatic'; 'Themes' = 'Automatic'; 'EventLog' = 'Automatic'
    'Dhcp' = 'Automatic'; 'nsi' = 'Automatic'; 'Schedule' = 'Automatic'; 'PlugPlay' = 'Manual'
}
foreach ($n in @($restaurar.Keys)) { Restore-AkariServiceStartup -Nome $n -Tipo $restaurar[$n] -Motivo 'Windows default' }

Write-Output '--- SECURITY ---'
Remove-AkariValueIfPresent -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender' -Name 'DisableAntiSpyware' -Motivo 'policy that blocked Defender'
Remove-AkariValueIfPresent -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore' -Name 'DisableSR' -Motivo 'policy that blocked System Restore'
$mp = Get-MpComputerStatus -ErrorAction SilentlyContinue
if ($mp -and -not $mp.RealTimeProtectionEnabled) {
    Write-Output '[AVISO] Defender real-time protection OFF. Tamper Protection prevents turning it on by script.'
    Write-Output '[AVISO] Turn it on in: Windows Security > Virus and threat protection'
} elseif ($mp) { Write-AkariSkip 'Defender real-time protection on' }

Write-Output '--- NETWORK ---'
$tcp = Get-NetTCPSetting -SettingName Internet -ErrorAction SilentlyContinue
if ($tcp -and [string]$tcp.AutoTuningLevelLocal -ne 'Normal') {
    & (Join-Path ([Environment]::SystemDirectory) 'netsh.exe') int tcp set global autotuninglevel=normal 2>&1 | Out-Null
    Write-AkariFix 'TCP autotuninglevel back to normal (disabled/restricted limits the internet speed)'
} else { Write-AkariSkip 'TCP auto-tuning ok' }

Write-Output '--- NOTIFICATIONS ---'
$push = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications'
if ((Get-AkariValue -Path $push -Name 'ToastEnabled') -eq 0) {
    Remove-AkariValueIfPresent -Path $push -Name 'ToastEnabled' -Motivo 'it silenced ALL notifications, security alerts included'
    Write-Output '[i] to silence only while gaming, use Focus Assist (ms-settings:quiethours)'
} else { Write-AkariSkip 'notifications ok' }

Write-Output ('fixes: {0}   errors: {1}' -f $script:Ok, $script:Erros)
if ($script:Erros -gt 0) { exit 1 }
exit 0
