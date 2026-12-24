#Requires -Version 5.1
# Akari Optimizer v5 - tweak amd-ulps-off (apply). Origin: _scripts/amd.ps1 (V2).
# Honesty: ULPS was made to power down the SECONDARY GPU in CrossFire (dead technology).
# On a single card it gives NO FPS. Worth testing against black screen after idle, TDR
# ("driver stopped responding") or a ~1 s hitch when coming back from the desktop.
. (Join-Path $PSScriptRoot '_akari.ps1')

$chaves = @(Get-AkariAmdAdapterKey)
if ($chaves.Count -eq 0) { Write-Output '[--] no AMD GPU on this PC: nothing to do'; exit 0 }
$registro = @()
$estado = Read-AkariState -Id 'amd-ulps-off'
if ($null -ne $estado) { $registro = @($estado) }
$erros = 0
foreach ($c in $chaves) {
    if (-not ($registro | Where-Object { $_.Caminho -eq $c })) {
        $registro += [pscustomobject]@{ Caminho = $c; UlpsOriginal = Get-AkariRegValue -Path $c -Name 'EnableUlps' }
    }
    Set-ItemProperty -LiteralPath $c -Name 'EnableUlps' -Value 0 -Type DWord -Force
    Set-ItemProperty -LiteralPath $c -Name 'EnableUlps_NA' -Value 0 -Type DWord -Force
    if ((Get-AkariRegValue -Path $c -Name 'EnableUlps') -eq 0) { Write-Output ('[OK] {0}: EnableUlps = 0' -f (Split-Path -Leaf $c)) }
    else { Write-Output ('[ERRO] {0}: EnableUlps did not read back' -f (Split-Path -Leaf $c)); $erros++ }
}
Save-AkariState -Id 'amd-ulps-off' -InputObject @($registro)
Write-Output '[i] if the black screen / TDR symptom does not improve, undo it: it is only extra power draw'
if ($erros -gt 0) { exit 1 }
exit 3010
