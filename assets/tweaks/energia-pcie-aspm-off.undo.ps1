#Requires -Version 5.1
# Akari Optimizer v5 - tweak energia-pcie-aspm-off (undo): the AC value saved for the active plan before the apply;
# without saved state, the Windows default of the V2 undo block (1).
. (Join-Path $PSScriptRoot '_akari.ps1')

$sub = '501a4d13-42af-4429-9fd1-a8218c268e20'
$set = 'ee12f906-d277-404b-b6da-e5fa1a576df5'
$plano = Get-AkariActiveScheme
$registro = @(@(Read-AkariState -Id 'energia-pcie-aspm-off') | Where-Object { $null -ne $_ -and $_.Plano })
$salvo = $registro | Where-Object { $_.Plano -eq $plano } | Select-Object -First 1
$valor = 1
if ($salvo -and $null -ne $salvo.Valor) { $valor = [int]$salvo.Valor; Write-Output '[i] value saved before the apply found for the active plan' }
else { Write-Output '[AVISO] no saved value for the active plan: using the Windows default (1)' }
if (-not (Invoke-AkariPowerAcSetting -SubGroup $sub -Setting $set -Value $valor)) { Write-Output '[ERRO] powercfg did not restore PCI Express ASPM'; exit 1 }
$resto = @($registro | Where-Object { $_.Plano -ne $plano })
if ($resto.Count -gt 0) { Save-AkariState -Id 'energia-pcie-aspm-off' -InputObject $resto } else { Clear-AkariState -Id 'energia-pcie-aspm-off' }
Write-Output ('[OK] PCI Express ASPM = {0} (AC, active scheme)' -f $valor)
exit 0
