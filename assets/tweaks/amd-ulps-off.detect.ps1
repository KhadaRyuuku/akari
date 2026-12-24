#Requires -Version 5.1
# Akari Optimizer v5 - tweak amd-ulps-off (detect, read-only).
. (Join-Path $PSScriptRoot '_akari.ps1')

$chaves = @(Get-AkariAmdAdapterKey)
$off = @($chaves | Where-Object { (Get-AkariRegValue -Path $_ -Name 'EnableUlps') -eq 0 }).Count
if ($chaves.Count -gt 0 -and $off -eq $chaves.Count) { 'aplicado' } elseif ($off -gt 0) { 'parcial' } else { 'nao-aplicado' }
