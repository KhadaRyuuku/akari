#Requires -Version 5.1
# Akari Optimizer v5 - tweak plano-energia-desempenho (apply). Origin: _scripts/tweak-energia.ps1 (V2).
# Desktop -> Ultimate Performance (copied to a fixed GUID, no parsing of localized text).
# Notebook -> High performance: Ultimate on a notebook only adds heat and thermal throttling,
# which costs MORE FPS than the plan gains.
# Some PCs only have the plan of the manufacturer or of another program. Ultimate Performance (hidden) is
# still there, and it is High performance plus "the disk never turns off": a copy of it with the disk time
# of High performance is that plan, also with a fixed GUID, and the undo deletes it.
. (Join-Path $PSScriptRoot '_akari.ps1')

$ultSrc = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
$ultDst = '88888888-4444-4444-4444-121212121212'
$alto = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$altoDst = '88888888-4444-4444-4444-121212121213'
$subDisco = '0012ee47-9041-4b5d-9b77-535fba8b1442'
$tempoDisco = '6738e2c4-e8a5-4a42-b16a-e040e769756e'

# Keep the plan in use once (the undo goes back to it)
$guardou = $false
if ($null -eq (Read-AkariState -Id 'plano-energia-desempenho')) {
    Save-AkariState -Id 'plano-energia-desempenho' -InputObject ([pscustomobject]@{ Plano = Get-AkariActiveScheme })
    $guardou = $true
}

$notebook = (@(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue).Count -gt 0)
$tentar = @(
    @{ Nome = 'Ultimate Performance'; Plano = $ultDst; Copia = $true },
    @{ Nome = 'High performance'; Plano = $alto; Copia = $false },
    @{ Nome = 'High performance (copy)'; Plano = $altoDst; Copia = $true }
)
if ($notebook) {
    Write-Output '[i] notebook detected: High performance plan'
    $tentar = @($tentar[1], $tentar[2])
} else { Write-Output '[i] desktop detected: Ultimate Performance plan' }

foreach ($t in $tentar) {
    $criou = $false
    if ($t.Copia -and @(Get-AkariRegSubKeyName -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes') -notcontains $t.Plano) {
        $criou = ((Invoke-AkariPowercfg -ArgumentList @('-duplicatescheme', $ultSrc, $t.Plano)) -eq 0)
        if ($criou -and $t.Plano -eq $altoDst) {
            [void](Invoke-AkariPowercfg -ArgumentList @('-changename', $altoDst, 'High performance (Akari)'))
            foreach ($v in '-setacvalueindex', '-setdcvalueindex') { [void](Invoke-AkariPowercfg -ArgumentList @($v, $altoDst, $subDisco, $tempoDisco, '1200')) }
        }
    }
    [void](Invoke-AkariPowercfg -ArgumentList @('-setactive', $t.Plano))
    if ((Get-AkariActiveScheme) -eq $t.Plano) {
        if (-not $notebook -and $t.Plano -ne $ultDst) { Write-Output '[AVISO] Ultimate Performance unavailable on this PC: High performance used' }
        Write-Output ('[OK] {0} plan active' -f $t.Nome)
        exit 0
    }
    # A copy that does not start is not left behind
    if ($criou) { [void](Invoke-AkariPowercfg -ArgumentList @('-delete', $t.Plano)) }
}
if ($guardou) { Clear-AkariState -Id 'plano-energia-desempenho' }
Write-Output '[ERRO] could not activate a performance plan'
exit 1
