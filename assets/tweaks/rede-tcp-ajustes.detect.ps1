#Requires -Version 5.1
# Akari Optimizer v5 - tweak rede-tcp-ajustes (detect, read-only; NetTCPIP cmdlets, about 0.5 s).
$tcp = Get-NetTCPSetting -SettingName Internet -ErrorAction Stop
$off = Get-NetOffloadGlobalSetting -ErrorAction Stop
$ip = Get-NetIPv4Protocol -ErrorAction Stop
$checks = @(
    ([string]$tcp.AutoTuningLevelLocal -eq 'Normal'),
    ([string]$tcp.ScalingHeuristics -eq 'Disabled'),
    ([string]$tcp.Timestamps -eq 'Disabled'),
    ([string]$off.ReceiveSideScaling -eq 'Enabled'),
    ([string]$off.ReceiveSegmentCoalescing -eq 'Disabled'),
    ([string]$ip.IcmpRedirects -eq 'Disabled')
)
$ok = @($checks | Where-Object { $_ }).Count
if ($ok -eq $checks.Count) { 'aplicado' } elseif ($ok -ge 4) { 'parcial' } else { 'nao-aplicado' }
