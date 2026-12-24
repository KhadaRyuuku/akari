#Requires -Version 5.1
# Akari Optimizer v5 - tweak amd-ulps-off (undo): original EnableUlps (saved by the apply) or 1 (driver default).
. (Join-Path $PSScriptRoot '_akari.ps1')

$registro = @(Read-AkariState -Id 'amd-ulps-off') | Where-Object { $null -ne $_ }
foreach ($c in @(Get-AkariAmdAdapterKey)) {
    $salvo = $registro | Where-Object { $_.Caminho -eq $c } | Select-Object -First 1
    if ($salvo -and $null -ne $salvo.UlpsOriginal) {
        Set-ItemProperty -LiteralPath $c -Name 'EnableUlps' -Value ([int]$salvo.UlpsOriginal) -Type DWord -Force
    } else {
        Set-ItemProperty -LiteralPath $c -Name 'EnableUlps' -Value 1 -Type DWord -Force
    }
    Remove-ItemProperty -LiteralPath $c -Name 'EnableUlps_NA' -ErrorAction SilentlyContinue
    Write-Output ('[OK] {0}: EnableUlps restored' -f (Split-Path -Leaf $c))
}
Clear-AkariState -Id 'amd-ulps-off'
exit 3010
