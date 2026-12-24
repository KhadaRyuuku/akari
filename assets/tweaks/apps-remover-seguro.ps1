#Requires -Version 5.1
# Akari Optimizer v5 - tweak apps-remover-seguro (apply). Origin: _scripts/debloat.ps1 -Perfil Seguro (V2).
# Removes native apps for the CURRENT USER only (no -AllUsers, provisioned package kept): files stay on
# disk and the undo is local and instant. It gives no FPS: a closed UWP app uses no CPU.
. (Join-Path $PSScriptRoot '_akari.ps1')

# The function returns its messages and, last, how many apps failed
$saida = @(Invoke-AkariAppRemoval -Id 'apps-remover-seguro' -Perfil Seguro)
$saida | Select-Object -SkipLast 1
if ([int]$saida[-1] -gt 0) { exit 1 }
exit 0
