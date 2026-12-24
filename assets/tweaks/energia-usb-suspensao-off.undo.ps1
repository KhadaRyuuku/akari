#Requires -Version 5.1
# Akari Optimizer v5 - tweak energia-usb-suspensao-off (undo): the AC value saved for the active plan before the apply;
# without saved state, the Windows default of the V2 undo block (1).
. (Join-Path $PSScriptRoot '_akari.ps1')

$sub = '2a737441-1930-4402-8d77-b2bebba308a3'
$set = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
$plano = Get-AkariActiveScheme
$registro = @(@(Read-AkariState -Id 'energia-usb-suspensao-off') | Where-Object { $null -ne $_ -and $_.Plano })
$salvo = $registro | Where-Object { $_.Plano -eq $plano } | Select-Object -First 1
$valor = 1
if ($salvo -and $null -ne $salvo.Valor) { $valor = [int]$salvo.Valor; Write-Output '[i] value saved before the apply found for the active plan' }
else { Write-Output '[AVISO] no saved value for the active plan: using the Windows default (1)' }
if (-not (Invoke-AkariPowerAcSetting -SubGroup $sub -Setting $set -Value $valor)) { Write-Output '[ERRO] powercfg did not restore USB selective suspend'; exit 1 }
$resto = @($registro | Where-Object { $_.Plano -ne $plano })
if ($resto.Count -gt 0) { Save-AkariState -Id 'energia-usb-suspensao-off' -InputObject $resto } else { Clear-AkariState -Id 'energia-usb-suspensao-off' }
Write-Output ('[OK] USB selective suspend = {0} (AC, active scheme)' -f $valor)
exit 0
