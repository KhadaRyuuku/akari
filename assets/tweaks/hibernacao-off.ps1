#Requires -Version 5.1
# Akari Optimizer v5 - tweak hibernacao-off (apply). Origin: CMD Executaveis/05_Hibernacao_e_Inicializacao_Rapida_OFF.bat.
# Frees hiberfil.sys and turns Fast Startup off (Shut down really restarts drivers and kernel).
. (Join-Path $PSScriptRoot '_akari.ps1')

# Keep the original values once (the undo puts them back; $null = the value did not exist)
if ($null -eq (Read-AkariState -Id 'hibernacao-off')) {
    Save-AkariState -Id 'hibernacao-off' -InputObject ([pscustomobject]@{
            Hibernate = Get-AkariRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name 'HibernateEnabled'
            Hiberboot = Get-AkariRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'HiberbootEnabled'
        })
}
[void](Invoke-AkariPowercfg -ArgumentList @('-h', 'off'))
Set-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'HiberbootEnabled' -Value 0 -Type DWord -Force
$hib = Get-AkariRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name 'HibernateEnabled'
$boot = Get-AkariRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'HiberbootEnabled'
if ($hib -eq 0 -and $boot -eq 0) { Write-Output '[OK] hibernation and Fast Startup turned off'; exit 0 }
Write-Output ('[ERRO] read back HibernateEnabled={0} HiberbootEnabled={1}' -f $hib, $boot)
exit 1
