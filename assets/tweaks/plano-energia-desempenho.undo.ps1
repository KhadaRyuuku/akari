#Requires -Version 5.1
# Akari Optimizer v5 - tweak plano-energia-desempenho (undo): back to the plan in use before the
# apply (saved state) or, without it, to Balanced (Windows default),
# and removal of the plan copies created by the apply.
. (Join-Path $PSScriptRoot '_akari.ps1')

$equilibrado = '381b4222-f694-41f0-9685-ff5bb260df2e'
$copias = @('88888888-4444-4444-4444-121212121212', '88888888-4444-4444-4444-121212121213')

$ok = $false
$estado = Read-AkariState -Id 'plano-energia-desempenho'
foreach ($plano in @(if ($null -ne $estado -and $estado.Plano) { [string]$estado.Plano }; $equilibrado)) {
    [void](Invoke-AkariPowercfg -ArgumentList @('-setactive', $plano))
    if ((Get-AkariActiveScheme) -eq $plano) { $ok = $true; break }
}
if (-not $ok) { Write-Output '[ERRO] could not activate the previous plan nor the Balanced one'; exit 1 }
Clear-AkariState -Id 'plano-energia-desempenho'
Write-Output ('[OK] power plan {0} active' -f $plano)
$existentes = @(Get-AkariRegSubKeyName -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes')
foreach ($c in $copias) {
    if ($c -eq $plano -or $existentes -notcontains $c) { continue }
    if ((Invoke-AkariPowercfg -ArgumentList @('-delete', $c)) -eq 0) { Write-Output '[OK] plan copy created by Akari removed' }
    else { Write-Output '[AVISO] the plan copy created by Akari could not be removed' }
}
exit 0
