#Requires -Version 5.1
# Akari Optimizer v5 - tweak msi-mode (detect, read-only): the keys changed by the apply still in MSI.
. (Join-Path $PSScriptRoot '_akari.ps1')

# An empty state file = the apply ran and every device was already in MSI (common on recent PCs)
if (-not (Test-Path -LiteralPath (Get-AkariStatePath -Id 'msi-mode'))) {
    'nao-aplicado'
} else {
    $lista = @(@(Read-AkariState -Id 'msi-mode') | Where-Object { $null -ne $_ -and $_.Caminho })
    $ok = @($lista | Where-Object { (Get-AkariRegValue -Path $_.Caminho -Name 'MSISupported') -eq 1 }).Count
    if ($ok -eq $lista.Count) { 'aplicado' } elseif ($ok -gt 0) { 'parcial' } else { 'nao-aplicado' }
}
