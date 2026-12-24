#Requires -Version 5.1
# Akari Optimizer v5 - tweak usb-hid-energia-off (undo): turns power saving back on only on the devices
# and values the apply changed (saved state). Without state there is nothing safe to restore.
. (Join-Path $PSScriptRoot '_akari.ps1')

$estado = Read-AkariState -Id 'usb-hid-energia-off'
if ($null -eq $estado) { Write-Output '[--] no saved state: nothing to restore'; exit 0 }
$wmi = @($estado.Wmi | Where-Object { $_ })
$n = 0
foreach ($d in @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -match '^(USB|HID)\\' -and $wmi -contains $_.InstanceName })) {
    Set-CimInstance -InputObject $d -Property @{ Enable = $true } -ErrorAction SilentlyContinue
    $n++
}
foreach ($chave in @($estado.Novos | Where-Object { $_ })) { Remove-ItemProperty -LiteralPath $chave -Name 'SelectiveSuspendOn' -Force -ErrorAction SilentlyContinue }
foreach ($r in @($estado.Registro | Where-Object { $_ })) {
    if (Test-Path -LiteralPath $r.Caminho) {
        Set-ItemProperty -LiteralPath $r.Caminho -Name $r.Nome -Value ([int64]$r.Valor) -Type DWord -Force -ErrorAction SilentlyContinue
        $n++
    }
}
Clear-AkariState -Id 'usb-hid-energia-off'
Write-Output ('[OK] {0} item(s) restored. Restart the PC.' -f $n)
exit 3010
