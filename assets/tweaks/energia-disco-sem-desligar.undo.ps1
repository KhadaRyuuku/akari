#Requires -Version 5.1
# Akari Optimizer v5 - tweak energia-disco-sem-desligar (undo): the AC value saved for the active plan before the apply;
# without saved state, the Windows default of the V2 undo block (1200).
. (Join-Path $PSScriptRoot '_akari.ps1')

$sub = '0012ee47-9041-4b5d-9b77-535fba8b1442'
$set = '6738e2c4-e8a5-4a42-b16a-e040e769756e'
$plano = Get-AkariActiveScheme
$registro = @(@(Read-AkariState -Id 'energia-disco-sem-desligar') | Where-Object { $null -ne $_ -and $_.Plano })
$salvo = $registro | Where-Object { $_.Plano -eq $plano } | Select-Object -First 1
$valor = 1200
if ($salvo -and $null -ne $salvo.Valor) { $valor = [int]$salvo.Valor; Write-Output '[i] value saved before the apply found for the active plan' }
else { Write-Output '[AVISO] no saved value for the active plan: using the Windows default (1200)' }
if (-not (Invoke-AkariPowerAcSetting -SubGroup $sub -Setting $set -Value $valor)) { Write-Output '[ERRO] powercfg did not restore Turn off hard disk after (seconds)'; exit 1 }
$resto = @($registro | Where-Object { $_.Plano -ne $plano })
if ($resto.Count -gt 0) { Save-AkariState -Id 'energia-disco-sem-desligar' -InputObject $resto } else { Clear-AkariState -Id 'energia-disco-sem-desligar' }
Write-Output ('[OK] Turn off hard disk after (seconds) = {0} (AC, active scheme)' -f $valor)
exit 0
