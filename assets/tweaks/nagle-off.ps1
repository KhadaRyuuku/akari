#Requires -Version 5.1
# Akari Optimizer v5 - tweak nagle-off (apply). Origin: _scripts/nagle.ps1 (V2, kept: matches only the
# interfaces with an active IPv4) deduplicated with CMD Executaveis/03_Nagle_OFF_Jogos_TCP.ps1 (same values).
# Who gains: games that send SMALL packets over TCP (WoW, several MMOs, emulators).
# No effect on UDP games (Valorant, CS2, Fortnite, Apex, OW2, R6, LoL gameplay).
# Who loses: heavy download/upload on the same PC (more small packets, less throughput).
# The previous values of each interface are saved once in the state (the undo puts them back).
. (Join-Path $PSScriptRoot '_akari.ps1')

$nomes = @('TcpAckFrequency', 'TCPNoDelay', 'TcpDelAckTicks')
$ips = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notmatch '^127\.' } | ForEach-Object { $_.IPAddress })
if ($ips.Count -eq 0) { Write-Output '[ERRO] no interface with an active IPv4'; exit 1 }
$registro = @(@(Read-AkariState -Id 'nagle-off') | Where-Object { $null -ne $_ -and $_.Caminho })
$n = 0
foreach ($p in @(Get-AkariActiveInterfaceKey)) {
    $dhcp = [string](Get-AkariRegValue -Path $p -Name 'DhcpIPAddress')
    $static = @(Get-AkariRegValue -Path $p -Name 'IPAddress')
    $bate = $false
    foreach ($ip in $ips) { if ($dhcp -eq $ip -or $static -contains $ip) { $bate = $true } }
    if (-not $bate) { continue }
    if (-not ($registro | Where-Object { $_.Caminho -eq $p })) {
        foreach ($v in $nomes) { $registro += [pscustomobject]@{ Caminho = $p; Nome = $v; Valor = Get-AkariRegValue -Path $p -Name $v } }
        Save-AkariState -Id 'nagle-off' -InputObject @($registro)
    }
    Set-ItemProperty -LiteralPath $p -Name 'TcpAckFrequency' -Value 1 -Type DWord -Force
    Set-ItemProperty -LiteralPath $p -Name 'TCPNoDelay' -Value 1 -Type DWord -Force
    Set-ItemProperty -LiteralPath $p -Name 'TcpDelAckTicks' -Value 0 -Type DWord -Force
    Write-Output ('[OK] interface {0}' -f (Split-Path -Leaf $p))
    $n++
}
if ($n -eq 0) { Write-Output '[ERRO] no registry interface matched the active IPs'; exit 1 }
Write-Output '[i] measure before and after: ping -t for 60 s and look at the VARIATION, not the average. Takes effect after restart.'
exit 3010
