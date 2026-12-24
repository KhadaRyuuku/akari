#Requires -Version 5.1
# Akari Optimizer v5 - tweak apps-remover-agressivo (apply). Origin: _scripts/debloat.ps1 -Perfil Agressivo (V2).
# Removes native apps for the CURRENT USER only (no -AllUsers, provisioned package kept): files stay on
# disk and the undo is local and instant. It gives no FPS: a closed UWP app uses no CPU.
. (Join-Path $PSScriptRoot '_akari.ps1')

# The function returns its messages and, last, how many apps failed
$saida = @(Invoke-AkariAppRemoval -Id 'apps-remover-agressivo' -Perfil Agressivo)
$saida | Select-Object -SkipLast 1
if ([int]$saida[-1] -gt 0) { exit 1 }
exit 0
