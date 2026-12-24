#Requires -Version 5.1
# Akari Optimizer v5 - tweak energia-pcie-aspm-off (detect, read-only): AC value of the active scheme.
. (Join-Path $PSScriptRoot '_akari.ps1')

$v = Get-AkariPowerAcValue -SubGroup '501a4d13-42af-4429-9fd1-a8218c268e20' -Setting 'ee12f906-d277-404b-b6da-e5fa1a576df5'
if ($v -eq 0) { 'aplicado' } else { 'nao-aplicado' }
