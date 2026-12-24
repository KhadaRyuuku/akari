#Requires -Version 5.1
# Akari Optimizer v5 - tweak energia-opcoes-ocultas (detect, read-only): bit 1 of Attributes = hidden.
. (Join-Path $PSScriptRoot '_akari.ps1')

$base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\54533251-82be-4824-96c1-47b60b740d00'
$total = 0
$visiveis = 0
foreach ($s in @('be337238-0d82-4146-a960-4f3749d470c7', '0cc5b647-c1df-4637-891a-dec35c318583', 'ea062031-0e34-4ff1-9b6d-eb1059334028', '36687f9e-e3a5-4dbf-b1dc-15eb381c6863')) {
    $a = Get-AkariRegValue -Path ($base + '\' + $s) -Name 'Attributes'
    if ($null -eq $a) { continue }
    $total++
    if (([int64]$a -band 1) -eq 0) { $visiveis++ }
}
if ($total -gt 0 -and $visiveis -eq $total) { 'aplicado' } elseif ($visiveis -gt 0) { 'parcial' } else { 'nao-aplicado' }
