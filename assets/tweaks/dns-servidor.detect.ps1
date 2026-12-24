#Requires -Version 5.1
# Akari Optimizer v5 - tweak dns-servidor (detect, read-only): static IPv4 DNS of the interfaces in the registry.
# Last line: cloudflare | google | quad9 | nenhuma.
. (Join-Path $PSScriptRoot '_akari.ps1')

$base = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
$todos = @()
foreach ($k in @(Get-AkariRegSubKeyName -Path $base)) {
    $ns = [string](Get-AkariRegValue -Path ($base + '\' + $k) -Name 'NameServer')
    if ($ns) { $todos += @($ns -split '[ ,]+' | Where-Object { $_ }) }
}
$ativa = 'nenhuma'
if ($todos -contains '1.1.1.1') { $ativa = 'cloudflare' }
elseif ($todos -contains '8.8.8.8') { $ativa = 'google' }
elseif ($todos -contains '9.9.9.9') { $ativa = 'quad9' }
$ativa
