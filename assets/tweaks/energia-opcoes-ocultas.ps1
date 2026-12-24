#Requires -Version 5.1
# Akari Optimizer v5 - tweak energia-opcoes-ocultas (apply). Origin: CMD Executaveis/Energia Opcoes Ocultas.bat.
# Shows in powercfg.cpl > Advanced settings the options Windows hides (boost, core parking, EPP,
# C-states, AHCI/USB 3 link power...). No value is changed, the options are only shown.
. (Join-Path $PSScriptRoot '_akari.ps1')

$proc = '54533251-82be-4824-96c1-47b60b740d00'
$itens = @(
    @($proc, 'be337238-0d82-4146-a960-4f3749d470c7'), @($proc, '0cc5b647-c1df-4637-891a-dec35c318583'),
    @($proc, 'ea062031-0e34-4ff1-9b6d-eb1059334028'), @($proc, '5d76a2ca-e8c0-402f-a133-2158492d58ad'),
    @($proc, '36687f9e-e3a5-4dbf-b1dc-15eb381c6863'), @($proc, '06cadf0e-64ed-448a-8927-ce7bf90eb35d'),
    @($proc, '12a0ab44-fe28-4fa9-b3bd-4b64f44960a6'), @($proc, '4d2b0152-7d5c-498b-88e2-34345392a2c5'),
    @($proc, '7f2f5cfa-f10c-4823-b5e1-e93ae85f46b5'), @($proc, '93b8b6dc-0698-4d1c-9ee4-0644e900c85d'),
    @($proc, 'bae08b81-2d5e-4688-ad6a-13243356654b'), @($proc, '619b7505-003b-4e82-b7a6-4dd29c300971'),
    @($proc, '8baa4a8a-14c6-4451-8e8b-14bdbd197537'),
    @('0012ee47-9041-4b5d-9b77-535fba8b1442', '0b2d69d7-a2a1-449c-9680-f91c70521c60'),
    @('2a737441-1930-4402-8d77-b2bebba308a3', 'd4e98f31-5ffe-4ce1-be31-1b38b384c009'),
    @('2a737441-1930-4402-8d77-b2bebba308a3', '0853a681-27c8-4100-a2fd-82013e970683')
)
# Keep which options were hidden once: the undo hides only those (another program may have shown the rest)
if ($null -eq (Read-AkariState -Id 'energia-opcoes-ocultas')) {
    $ocultas = @(foreach ($i in $itens) {
            $a = Get-AkariRegValue -Path ('HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\{0}\{1}' -f $i[0], $i[1]) -Name 'Attributes'
            if ($null -ne $a -and ([int64]$a -band 1) -eq 1) { $i[1] }
        })
    Save-AkariState -Id 'energia-opcoes-ocultas' -InputObject ([pscustomobject]@{ Ocultas = @($ocultas) })
}
$n = 0
foreach ($i in $itens) {
    if ((Invoke-AkariPowercfg -ArgumentList @('-attributes', $i[0], $i[1], '-ATTRIB_HIDE')) -eq 0) { $n++ }
}
if ($n -eq 0) { Clear-AkariState -Id 'energia-opcoes-ocultas'; Write-Output '[ERRO] powercfg did not show any of the hidden power options'; exit 1 }
Write-Output ('[OK] {0} of {1} hidden power options are now visible (options missing on this PC are skipped)' -f $n, $itens.Count)
exit 0
