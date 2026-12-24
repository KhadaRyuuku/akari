#Requires -Version 5.1
# Akari Optimizer v5 - tweak apps-remover-agressivo (undo): re-registers the removed apps from their install folder.
. (Join-Path $PSScriptRoot '_akari.ps1')

# The function returns its messages and, last, how many apps failed
$saida = @(Invoke-AkariAppRestore -Id 'apps-remover-agressivo')
$saida | Select-Object -SkipLast 1
if ([int]$saida[-1] -gt 0) { exit 1 }
exit 0
