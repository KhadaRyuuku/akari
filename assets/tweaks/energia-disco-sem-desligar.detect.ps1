#Requires -Version 5.1
# Akari Optimizer v5 - tweak energia-disco-sem-desligar (detect, read-only): AC value of the active scheme.
. (Join-Path $PSScriptRoot '_akari.ps1')

$v = Get-AkariPowerAcValue -SubGroup '0012ee47-9041-4b5d-9b77-535fba8b1442' -Setting '6738e2c4-e8a5-4a42-b16a-e040e769756e'
if ($v -eq 0) { 'aplicado' } else { 'nao-aplicado' }
