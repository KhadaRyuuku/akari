#Requires -Version 5.1
# Akari Optimizer v5 - tweak rede-tcp-ajustes (apply).
# Origin: _scripts/tweak-rede.ps1 (TCP defaults) + CMD Executaveis/01_Rede_TCPIP_Netsh.bat (more complete; kept).
# Honesty: ping depends on distance and on the ISP. Most competitive games use UDP; these TCP
# settings help downloads, launchers, TCP voice/chat and TCP games. Gains are stability, not raw ping.
. (Join-Path $PSScriptRoot '_akari.ps1')

# Keep the values in use once (the undo puts them back)
if ($null -eq (Read-AkariState -Id 'rede-tcp-ajustes')) {
    try {
        $tcp = Get-NetTCPSetting -SettingName Internet -ErrorAction Stop
        $off = Get-NetOffloadGlobalSetting -ErrorAction Stop
        $ip = Get-NetIPv4Protocol -ErrorAction Stop
        Save-AkariState -Id 'rede-tcp-ajustes' -InputObject ([pscustomobject][ordered]@{
                autotuninglevel = [string]$tcp.AutoTuningLevelLocal
                rss             = [string]$off.ReceiveSideScaling
                ecncapability   = [string]$tcp.EcnCapability
                rsc             = [string]$off.ReceiveSegmentCoalescing
                heuristics      = [string]$tcp.ScalingHeuristics
                timestamps      = [string]$tcp.Timestamps
                icmpredirects   = [string]$ip.IcmpRedirects
            })
    } catch {
        Write-Output ('[ERRO] could not read the current TCP/IP settings, nothing changed: {0}' -f ($_.Exception.Message -replace '[^\x20-\x7E]', '?'))
        exit 1
    }
}

$netsh = Get-AkariSystemExe -Name 'netsh.exe'
$passos = @(
    @('int', 'tcp', 'set', 'global', 'autotuninglevel=normal'),
    @('int', 'tcp', 'set', 'global', 'rss=enabled'),
    @('int', 'tcp', 'set', 'global', 'ecncapability=default'),
    @('int', 'tcp', 'set', 'global', 'rsc=disabled'),
    @('int', 'tcp', 'set', 'heuristics', 'disabled'),
    @('int', 'tcp', 'set', 'global', 'timestamps=disabled'),
    @('int', 'ip', 'set', 'global', 'icmpredirects=disabled')
)
$erros = 0
foreach ($p in $passos) {
    & $netsh @p 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) { Write-Output ('[OK] netsh {0}' -f ($p -join ' ')) }
    else { Write-Output ('[ERRO] netsh {0} (code {1})' -f ($p -join ' '), $LASTEXITCODE); $erros++ }
}
& (Get-AkariSystemExe -Name 'ipconfig.exe') /flushdns 2>&1 | Out-Null
Write-Output '[OK] DNS cache flushed'
if ($erros -gt 0) { exit 1 }
exit 0
