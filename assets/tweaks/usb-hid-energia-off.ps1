#Requires -Version 5.1
# Akari Optimizer v5 - tweak usb-hid-energia-off (apply). Origin: CMD Executaveis/07_USB_HID_Economia_Energia_OFF.ps1.
# Clears "Allow the computer to turn off this device to save power" on every USB controller, root hub
# and HID device (mouse, keyboard, headset) via WMI (MSPower_DeviceEnable, the same checkbox as the
# Device Manager), and turns off per-device selective suspend in the USB Device Parameters.
# Gain: no "wake up" hitch after the device stays idle. Notebook: slightly more battery use.
# Only what really changed (read back) goes to the state used by the undo.
. (Join-Path $PSScriptRoot '_akari.ps1')

$wmi = @()
$reg = @()
$novos = @()
$estado = Read-AkariState -Id 'usb-hid-energia-off'
if ($null -ne $estado) {
    $wmi = @($estado.Wmi | Where-Object { $_ })
    $reg = @($estado.Registro | Where-Object { $_ })
    $novos = @($estado.Novos | Where-Object { $_ })
}
$n = 0
foreach ($d in @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -match '^(USB|HID)\\' })) {
    if (-not $d.Enable) { continue }
    # The HID driver writes this value when the setting changes; where it did not exist, the undo removes it
    $chave = 'HKLM:\SYSTEM\CurrentControlSet\Enum\{0}\Device Parameters' -f ($d.InstanceName -replace '_\d+\z', '')
    $semValor = ($null -eq (Get-AkariRegValue -Path $chave -Name 'SelectiveSuspendOn'))
    Set-CimInstance -InputObject $d -Property @{ Enable = $false } -ErrorAction SilentlyContinue
    $depois = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object { $_.InstanceName -eq $d.InstanceName }) | Select-Object -First 1
    if (-not $depois -or $depois.Enable) { Write-Output ('[AVISO] device kept its power setting: {0}' -f ($d.InstanceName -replace '[^\x20-\x7E]', '?')); continue }
    if ($wmi -notcontains $d.InstanceName) { $wmi += $d.InstanceName }
    if ($semValor -and $novos -notcontains $chave) { $novos += $chave }
    $n++
}
foreach ($k in @(Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Enum\USB' -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -eq 'Device Parameters' })) {
    $p = 'HKLM:\' + ($k.Name -replace '^HKEY_LOCAL_MACHINE\\', '')
    foreach ($v in @('EnhancedPowerManagementEnabled', 'SelectiveSuspendEnabled', 'AllowIdleIrpInD3')) {
        $atual = Get-AkariRegValue -Path $p -Name $v
        if ($null -eq $atual -or $atual -eq 0) { continue }
        Set-ItemProperty -LiteralPath $p -Name $v -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
        if ((Get-AkariRegValue -Path $p -Name $v) -ne 0) { continue }
        $reg += [pscustomobject]@{ Caminho = $p; Nome = $v; Valor = [int64]$atual }
        $n++
    }
}
Save-AkariState -Id 'usb-hid-energia-off' -InputObject ([pscustomobject]@{ Wmi = @($wmi); Registro = @($reg); Novos = @($novos) })
Write-Output ('[OK] {0} item(s) changed. Restart the PC (or reconnect the peripherals).' -f $n)
exit 3010
