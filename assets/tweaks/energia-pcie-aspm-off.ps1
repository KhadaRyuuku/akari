#Requires -Version 5.1
# Akari Optimizer v5 - tweak energia-pcie-aspm-off (apply). Origin: _scripts/tweak-energia.ps1 (V2).
# PCI Express ASPM: AC value of the active power scheme -> 0. The previous value of this plan is saved once
# in the state, so the undo puts back exactly what was there.
. (Join-Path $PSScriptRoot '_akari.ps1')

$sub = '501a4d13-42af-4429-9fd1-a8218c268e20'
$set = 'ee12f906-d277-404b-b6da-e5fa1a576df5'
$plano = Get-AkariActiveScheme
if (-not $plano) { Write-Output '[ERRO] active power scheme not found'; exit 1 }
$registro = @(@(Read-AkariState -Id 'energia-pcie-aspm-off') | Where-Object { $null -ne $_ -and $_.Plano })
if (-not ($registro | Where-Object { $_.Plano -eq $plano })) {
    $registro += [pscustomobject]@{ Plano = $plano; Valor = Get-AkariPowerAcValue -SubGroup $sub -Setting $set -Scheme $plano }
    Save-AkariState -Id 'energia-pcie-aspm-off' -InputObject @($registro)
}
if (Invoke-AkariPowerAcSetting -SubGroup $sub -Setting $set -Value 0) {
    Write-Output '[OK] PCI Express ASPM = 0 (AC, active scheme)'
    exit 0
}
Write-Output '[ERRO] powercfg did not apply PCI Express ASPM'
exit 1
