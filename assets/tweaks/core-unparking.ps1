#Requires -Version 5.1
# Akari Optimizer v5 - tweak core-unparking (apply). Origin: _scripts/core-unparking.ps1 (V2).
# Minimum active cores = 100% ON AC only (battery unchanged) in the active scheme.
# The manifest hides this item on hybrid CPUs (requisitos.cpuHibrida = false): there the
# Thread Director uses parking to keep games on the P-cores and waking every core can cost FPS.
# Note: High performance and Ultimate Performance plans already disable core parking.
. (Join-Path $PSScriptRoot '_akari.ps1')

$sub = '54533251-82be-4824-96c1-47b60b740d00'
$minCores = '0cc5b647-c1df-4637-891a-dec35c318583'
$maxCores = 'ea062031-0e34-4ff1-9b6d-eb1059334028'
$base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\' + $sub
$plano = Get-AkariActiveScheme
if (-not $plano) { Write-Output '[ERRO] active power scheme not found'; exit 1 }

# Keep the original values of this plan once (the undo restores them)
$registro = @()
$estado = Read-AkariState -Id 'core-unparking'
if ($null -ne $estado) { $registro = @($estado) }
if (-not ($registro | Where-Object { $_.Plano -eq $plano })) {
    $registro += [pscustomobject]@{
        Plano = $plano
        MinAC = Get-AkariPowerAcValue -SubGroup $sub -Setting $minCores -Scheme $plano
        MaxAC = Get-AkariPowerAcValue -SubGroup $sub -Setting $maxCores -Scheme $plano
        AttrMin = Get-AkariRegValue -Path ($base + '\' + $minCores) -Name 'Attributes'
        AttrMax = Get-AkariRegValue -Path ($base + '\' + $maxCores) -Name 'Attributes'
    }
    Save-AkariState -Id 'core-unparking' -InputObject @($registro)
}

$okMin = Invoke-AkariPowerAcSetting -SubGroup $sub -Setting $minCores -Value 100
$okMax = Invoke-AkariPowerAcSetting -SubGroup $sub -Setting $maxCores -Value 100
if ($okMin -and $okMax) {
    # Attributes = 2 only SHOWS the option in the power panel; it does not wake any core by itself
    Set-ItemProperty -LiteralPath ($base + '\' + $minCores) -Name 'Attributes' -Value 2 -Type DWord -Force
    Set-ItemProperty -LiteralPath ($base + '\' + $maxCores) -Name 'Attributes' -Value 2 -Type DWord -Force
    Write-Output '[OK] minimum active cores = 100% on AC (battery unchanged)'
    Write-Output '[i] measure the 1% low before and after: idle cores awake only add power and heat'
    exit 0
}
# Failed: nothing stays half done
$original = $registro | Where-Object { $_.Plano -eq $plano } | Select-Object -First 1
if ($okMin -and $null -ne $original.MinAC) { [void](Invoke-AkariPowerAcSetting -SubGroup $sub -Setting $minCores -Value ([int]$original.MinAC)) }
if ($okMax -and $null -ne $original.MaxAC) { [void](Invoke-AkariPowerAcSetting -SubGroup $sub -Setting $maxCores -Value ([int]$original.MaxAC)) }
$resto = @($registro | Where-Object { $_.Plano -ne $plano })
if ($resto.Count -gt 0) { Save-AkariState -Id 'core-unparking' -InputObject $resto } else { Clear-AkariState -Id 'core-unparking' }
Write-Output '[ERRO] powercfg did not apply the core parking values'
exit 1
