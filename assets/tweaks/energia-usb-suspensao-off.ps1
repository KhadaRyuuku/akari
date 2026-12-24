#Requires -Version 5.1
# Akari Optimizer v5 - tweak energia-usb-suspensao-off (apply). Origin: _scripts/tweak-energia.ps1 (V2).
# USB selective suspend: AC value of the active power scheme -> 0. The previous value of this plan is saved once
# in the state, so the undo puts back exactly what was there.
. (Join-Path $PSScriptRoot '_akari.ps1')

$sub = '2a737441-1930-4402-8d77-b2bebba308a3'
$set = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
$plano = Get-AkariActiveScheme
if (-not $plano) { Write-Output '[ERRO] active power scheme not found'; exit 1 }
$registro = @(@(Read-AkariState -Id 'energia-usb-suspensao-off') | Where-Object { $null -ne $_ -and $_.Plano })
if (-not ($registro | Where-Object { $_.Plano -eq $plano })) {
    $registro += [pscustomobject]@{ Plano = $plano; Valor = Get-AkariPowerAcValue -SubGroup $sub -Setting $set -Scheme $plano }
    Save-AkariState -Id 'energia-usb-suspensao-off' -InputObject @($registro)
}
if (Invoke-AkariPowerAcSetting -SubGroup $sub -Setting $set -Value 0) {
    Write-Output '[OK] USB selective suspend = 0 (AC, active scheme)'
    exit 0
}
Write-Output '[ERRO] powercfg did not apply USB selective suspend'
exit 1
