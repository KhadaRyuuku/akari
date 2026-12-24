#Requires -Version 5.1
# Akari Optimizer v5 - tweak energia-disco-sem-desligar (apply). Origin: _scripts/tweak-energia.ps1 (V2).
# Turn off hard disk after (seconds): AC value of the active power scheme -> 0. The previous value of this plan is saved once
# in the state, so the undo puts back exactly what was there.
. (Join-Path $PSScriptRoot '_akari.ps1')

$sub = '0012ee47-9041-4b5d-9b77-535fba8b1442'
$set = '6738e2c4-e8a5-4a42-b16a-e040e769756e'
$plano = Get-AkariActiveScheme
if (-not $plano) { Write-Output '[ERRO] active power scheme not found'; exit 1 }
$registro = @(@(Read-AkariState -Id 'energia-disco-sem-desligar') | Where-Object { $null -ne $_ -and $_.Plano })
if (-not ($registro | Where-Object { $_.Plano -eq $plano })) {
    $registro += [pscustomobject]@{ Plano = $plano; Valor = Get-AkariPowerAcValue -SubGroup $sub -Setting $set -Scheme $plano }
    Save-AkariState -Id 'energia-disco-sem-desligar' -InputObject @($registro)
}
if (Invoke-AkariPowerAcSetting -SubGroup $sub -Setting $set -Value 0) {
    Write-Output '[OK] Turn off hard disk after (seconds) = 0 (AC, active scheme)'
    exit 0
}
Write-Output '[ERRO] powercfg did not apply Turn off hard disk after (seconds)'
exit 1
