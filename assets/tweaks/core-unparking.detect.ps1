#Requires -Version 5.1
# Akari Optimizer v5 - tweak core-unparking (detect, read-only): minimum active cores on AC.
. (Join-Path $PSScriptRoot '_akari.ps1')

$v = Get-AkariPowerAcValue -SubGroup '54533251-82be-4824-96c1-47b60b740d00' -Setting '0cc5b647-c1df-4637-891a-dec35c318583'
if ($v -eq 100) { 'aplicado' } else { 'nao-aplicado' }
