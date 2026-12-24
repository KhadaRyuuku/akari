#Requires -Version 5.1
# Akari Optimizer v5 - tweak plano-energia-desempenho (detect, read-only).
. (Join-Path $PSScriptRoot '_akari.ps1')

$planos = @(
    '88888888-4444-4444-4444-121212121212', '88888888-4444-4444-4444-121212121213'
    '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c', 'e9a42b02-d5df-448d-aa00-03f14749eb61'
)
if ($planos -contains (Get-AkariActiveScheme)) { 'aplicado' } else { 'nao-aplicado' }
