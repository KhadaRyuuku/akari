#Requires -Version 5.1
# Akari Optimizer v5 - tweak apps-remover-agressivo (detect, read-only): packages of the profile still registered for the user.
. (Join-Path $PSScriptRoot '_akari.ps1')

Get-AkariAppDetectState -Perfil Agressivo
