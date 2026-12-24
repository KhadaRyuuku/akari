#Requires -Version 5.1
# Akari Optimizer v5 - tweak core-unparking (undo): original values of the active plan (saved by the
# apply) or, without saved state, 5% / 100% (Balanced default). The options are hidden again.
. (Join-Path $PSScriptRoot '_akari.ps1')

$sub = '54533251-82be-4824-96c1-47b60b740d00'
$minCores = '0cc5b647-c1df-4637-891a-dec35c318583'
$maxCores = 'ea062031-0e34-4ff1-9b6d-eb1059334028'
$base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\' + $sub
$plano = Get-AkariActiveScheme

$minAC = 5
$maxAC = 100
$attrMin = 1
$attrMax = 1
$registro = @(Read-AkariState -Id 'core-unparking') | Where-Object { $null -ne $_ }
$salvo = $registro | Where-Object { $_.Plano -eq $plano } | Select-Object -First 1
if ($salvo) {
    if ($null -ne $salvo.MinAC) { $minAC = [int]$salvo.MinAC }
    if ($null -ne $salvo.MaxAC) { $maxAC = [int]$salvo.MaxAC }
    if ($null -ne $salvo.AttrMin) { $attrMin = [int]$salvo.AttrMin }
    if ($null -ne $salvo.AttrMax) { $attrMax = [int]$salvo.AttrMax }
    Write-Output '[i] original values of the active plan found'
} else {
    Write-Output '[AVISO] no saved state for this plan: using 5% / 100% (Balanced default)'
}
$okMin = Invoke-AkariPowerAcSetting -SubGroup $sub -Setting $minCores -Value $minAC
$okMax = Invoke-AkariPowerAcSetting -SubGroup $sub -Setting $maxCores -Value $maxAC
Set-ItemProperty -LiteralPath ($base + '\' + $minCores) -Name 'Attributes' -Value $attrMin -Type DWord -Force
Set-ItemProperty -LiteralPath ($base + '\' + $maxCores) -Name 'Attributes' -Value $attrMax -Type DWord -Force
$resto = @($registro | Where-Object { $_.Plano -ne $plano })
if ($resto.Count -gt 0) { Save-AkariState -Id 'core-unparking' -InputObject $resto } else { Clear-AkariState -Id 'core-unparking' }
if ($okMin -and $okMax) { Write-Output ('[OK] minimum active cores restored: AC={0}%' -f $minAC); exit 0 }
Write-Output '[ERRO] powercfg did not restore the core parking values'
exit 1
