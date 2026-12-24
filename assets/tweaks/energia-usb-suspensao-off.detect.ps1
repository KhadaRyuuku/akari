#Requires -Version 5.1
# Akari Optimizer v5 - tweak energia-usb-suspensao-off (detect, read-only): AC value of the active scheme.
. (Join-Path $PSScriptRoot '_akari.ps1')

$v = Get-AkariPowerAcValue -SubGroup '2a737441-1930-4402-8d77-b2bebba308a3' -Setting '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
if ($v -eq 0) { 'aplicado' } else { 'nao-aplicado' }
