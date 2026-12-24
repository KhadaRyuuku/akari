#Requires -Version 5.1
# Akari Optimizer v5 - tweak msi-mode (undo): puts back the ORIGINAL MSISupported of each key changed by the
# apply (absent -> value removed; 0/1 -> value written) and reads it back. The .reg files of the apply stay
# in %ProgramData%\Akari\estado\msi-mode as an extra, for manual recovery.
. (Join-Path $PSScriptRoot '_akari.ps1')

$registro = @(Read-AkariState -Id 'msi-mode') | Where-Object { $null -ne $_ -and $_.Caminho }
if (@($registro).Count -eq 0) { Write-Output '[--] nothing to restore'; Clear-AkariState -Id 'msi-mode'; exit 0 }
$falhas = @()
foreach ($r in $registro) {
    if (-not (Test-Path -LiteralPath $r.Caminho)) { Write-Output '[--] device key no longer exists (skipped)'; continue }
    if ($r.Existia) {
        Set-ItemProperty -LiteralPath $r.Caminho -Name 'MSISupported' -Value ([int]$r.Valor) -Type DWord -Force
        $ok = ((Get-AkariRegValue -Path $r.Caminho -Name 'MSISupported') -eq [int]$r.Valor)
    } else {
        Remove-ItemProperty -LiteralPath $r.Caminho -Name 'MSISupported' -Force -ErrorAction SilentlyContinue
        $ok = ($null -eq (Get-AkariRegValue -Path $r.Caminho -Name 'MSISupported'))
    }
    if ($ok) { Write-Output ('[OK] {0}: original MSISupported restored' -f (Split-Path -Leaf (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $r.Caminho))))) }
    else { Write-Output ('[ERRO] MSISupported did not go back to the original value: {0}' -f $r.Caminho); $falhas += $r }
}
if ($falhas.Count -gt 0) { Save-AkariState -Id 'msi-mode' -InputObject @($falhas); exit 1 }
Clear-AkariState -Id 'msi-mode'
exit 3010
