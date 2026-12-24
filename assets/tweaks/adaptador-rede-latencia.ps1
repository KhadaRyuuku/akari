#Requires -Version 5.1
# Akari Optimizer v5 - tweak adaptador-rede-latencia (apply). Origin: CMD Executaveis/02_Adaptador_Rede_Ajustes_Latencia.ps1.
# Advanced adapter properties by NDIS registry keyword (works on Realtek, Intel, Killer, MediaTek...):
# each setting is applied only when the driver has that option. The connection drops for about
# 3 seconds while the adapter restarts. Kept on purpose at the driver default: Checksum Offload,
# Jumbo Frame, Speed and Duplex, receive/transmit buffers.
. (Join-Path $PSScriptRoot '_akari.ps1')

$ajustes = [ordered]@{
    '*EEE' = '0'; 'EEELinkAdvertisement' = '0'; 'AdvancedEEE' = '0'; 'EnableGreenEthernet' = '0'
    'GigaLite' = '0'; 'PowerSavingMode' = '0'; 'EnablePowerManagement' = '0'; 'ReduceSpeedOnPowerDown' = '0'
    'ULPMode' = '0'; '*SelectiveSuspend' = '0'; '*DeviceSleepOnDisconnect' = '0'; '*FlowControl' = '0'
    '*InterruptModeration' = '0'; '*LsoV2IPv4' = '0'; '*LsoV2IPv6' = '0'; '*RSS' = '1'
    '*PacketCoalescing' = '0'; '*PMARPOffload' = '0'; '*PMNSOffload' = '0'; '*WakeOnMagicPacket' = '0'
    '*WakeOnPattern' = '0'; 'S5WakeOnLan' = '0'; 'WakeOnLink' = '0'; 'EnablePME' = '0'
}
# Power saving of the adapter (Device Manager > Power Management); the values are read back
$energia = @('AllowComputerToTurnOffDevice', 'ArpOffload', 'D0PacketCoalescing', 'DeviceSleepOnDisconnect', 'NSOffload', 'RsnRekeyOffload', 'SelectiveSuspend', 'WakeOnMagicPacket', 'WakeOnPattern')
$adaptadores = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'Disabled' })
if ($adaptadores.Count -eq 0) { Write-Output '[ERRO] no physical network adapter'; exit 1 }

# Previous values, once per adapter and keyword (the undo restores them)
$registro = @()
$estado = Read-AkariState -Id 'adaptador-rede-latencia'
if ($null -ne $estado) { $registro = @($estado) }
foreach ($a in $adaptadores) {
    Write-Output ('== {0}' -f $a.Name)
    $props = @(Get-NetAdapterAdvancedProperty -Name $a.Name -AllProperties -ErrorAction SilentlyContinue)
    foreach ($k in @($ajustes.Keys)) {
        $p = $props | Where-Object { $_.RegistryKeyword -eq $k } | Select-Object -First 1
        if (-not $p) { continue }
        if (-not ($registro | Where-Object { $_.Adaptador -eq $a.Name -and $_.Chave -eq $k })) {
            $registro += [pscustomobject]@{ Adaptador = $a.Name; Chave = $k; Valor = @($p.RegistryValue) }
        }
        try {
            Set-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $k -RegistryValue $ajustes[$k] -NoRestart -ErrorAction Stop
            Write-Output ('[OK] {0} = {1}' -f $k, $ajustes[$k])
        } catch {
            Write-Output ('[--] {0}: the driver did not accept the value (skipped)' -f $k)
        }
    }
    $pm = Get-NetAdapterPowerManagement -Name $a.Name -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $pm) { Write-Output '[--] the driver has no power saving settings'; continue }
    foreach ($e in $energia) {
        if ([string]$pm.$e -ne 'Enabled') { continue }
        if (-not ($registro | Where-Object { $_.Adaptador -eq $a.Name -and $_.Chave -eq ('energia:' + $e) })) {
            $registro += [pscustomobject]@{ Adaptador = $a.Name; Chave = 'energia:' + $e; Valor = 'Enabled' }
        }
    }
    Disable-NetAdapterPowerManagement -Name $a.Name -NoRestart -ErrorAction SilentlyContinue
    # This one is not covered by Disable-NetAdapterPowerManagement: only through the object
    if ([string]$pm.AllowComputerToTurnOffDevice -eq 'Enabled') {
        # Windows keeps it in PnPCapabilities; most adapters do not have the value and the undo removes it
        if (-not ($props | Where-Object { $_.RegistryKeyword -eq 'PnPCapabilities' }) -and -not ($registro | Where-Object { $_.Adaptador -eq $a.Name -and $_.Chave -eq 'remover:PnPCapabilities' })) {
            $registro += [pscustomobject]@{ Adaptador = $a.Name; Chave = 'remover:PnPCapabilities'; Valor = $null }
        }
        $pm = Get-NetAdapterPowerManagement -Name $a.Name -ErrorAction SilentlyContinue | Select-Object -First 1
        $pm.AllowComputerToTurnOffDevice = 'Disabled'
        $pm | Set-NetAdapterPowerManagement -NoRestart -ErrorAction SilentlyContinue
    }
    $pm = Get-NetAdapterPowerManagement -Name $a.Name -ErrorAction SilentlyContinue | Select-Object -First 1
    $ligados = @($energia | Where-Object { [string]$pm.$_ -eq 'Enabled' })
    if ($ligados.Count -eq 0) { Write-Output '[OK] power saving of the adapter off' }
    else { Write-Output ('[AVISO] the driver kept on: {0}' -f ($ligados -join ', ')) }
}
Save-AkariState -Id 'adaptador-rede-latencia' -InputObject @($registro)
foreach ($a in $adaptadores) { Restart-NetAdapter -Name $a.Name -ErrorAction SilentlyContinue }
Write-Output '[i] if the connection gets unstable, undo this tweak'
exit 0
