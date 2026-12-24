#Requires -Version 5.1
# Akari Optimizer v5 - tweak hibernacao-off (detect, read-only).
. (Join-Path $PSScriptRoot '_akari.ps1')

$hib = Get-AkariRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name 'HibernateEnabled'
$boot = Get-AkariRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'HiberbootEnabled'
$n = 0
if ($hib -eq 0) { $n++ }
if ($boot -eq 0) { $n++ }
if ($n -eq 2) { 'aplicado' } elseif ($n -eq 1) { 'parcial' } else { 'nao-aplicado' }
