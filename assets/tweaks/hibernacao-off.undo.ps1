#Requires -Version 5.1
# Akari Optimizer v5 - tweak hibernacao-off (undo): hibernation and Fast Startup back to what they were
# before the apply (saved state) or, without saved state, back on (Windows default).
. (Join-Path $PSScriptRoot '_akari.ps1')

$power = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power'
$session = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'
$hibOriginal = 1
$bootOriginal = 1
$estado = Read-AkariState -Id 'hibernacao-off'
if ($null -ne $estado) {
    $hibOriginal = $estado.Hibernate
    $bootOriginal = $estado.Hiberboot
}

# Fast Startup
if ($null -eq $bootOriginal) { Remove-ItemProperty -LiteralPath $session -Name 'HiberbootEnabled' -Force -ErrorAction SilentlyContinue }
else { Set-ItemProperty -LiteralPath $session -Name 'HiberbootEnabled' -Value ([int]$bootOriginal) -Type DWord -Force }

# Hibernation ($null = never set: Windows treats it as on where the PC supports it)
if ($null -ne $hibOriginal -and [int]$hibOriginal -eq 0) {
    Clear-AkariState -Id 'hibernacao-off'
    Write-Output '[OK] Fast Startup restored; hibernation was already off before the tweak and stays off'
    exit 0
}
[void](Invoke-AkariPowercfg -ArgumentList @('-h', 'on'))
if ((Get-AkariRegValue -Path $power -Name 'HibernateEnabled') -eq 1) {
    Clear-AkariState -Id 'hibernacao-off'
    Write-Output '[OK] hibernation and Fast Startup restored'
    exit 0
}
# This PC does not support hibernation: only the registry value goes back
if ($null -eq $hibOriginal) { Remove-ItemProperty -LiteralPath $power -Name 'HibernateEnabled' -Force -ErrorAction SilentlyContinue }
elseif ($null -ne $estado) { Set-ItemProperty -LiteralPath $power -Name 'HibernateEnabled' -Value ([int]$hibOriginal) -Type DWord -Force }
Clear-AkariState -Id 'hibernacao-off'
Write-Output '[AVISO] Fast Startup restored; hibernation is not available on this PC (powercfg -h on was refused)'
exit 0
