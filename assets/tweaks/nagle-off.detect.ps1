#Requires -Version 5.1
# Akari Optimizer v5 - tweak nagle-off (detect, read-only): interfaces with an IPv4 address in the registry.
. (Join-Path $PSScriptRoot '_akari.ps1')

$chaves = @(Get-AkariActiveInterfaceKey)
$ok = @($chaves | Where-Object { (Get-AkariRegValue -Path $_ -Name 'TcpAckFrequency') -eq 1 -and (Get-AkariRegValue -Path $_ -Name 'TCPNoDelay') -eq 1 }).Count
if ($chaves.Count -gt 0 -and $ok -eq $chaves.Count) { 'aplicado' } elseif ($ok -gt 0) { 'parcial' } else { 'nao-aplicado' }
