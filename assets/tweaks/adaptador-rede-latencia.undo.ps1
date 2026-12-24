#Requires -Version 5.1
# Akari Optimizer v5 - tweak adaptador-rede-latencia (undo): previous values saved by the apply;
# without saved state, the touched keywords go back to the driver default.
. (Join-Path $PSScriptRoot '_akari.ps1')

$registro = @(Read-AkariState -Id 'adaptador-rede-latencia') | Where-Object { $null -ne $_ }
$adaptadores = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'Disabled' })
foreach ($a in $adaptadores) {
    $todos = @($registro | Where-Object { $_.Adaptador -eq $a.Name })
    $meus = @($todos | Where-Object { $_.Chave -notlike '*:*' })
    foreach ($r in $meus) {
        try {
            Set-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $r.Chave -RegistryValue @($r.Valor) -NoRestart -ErrorAction Stop
            Write-Output ('[OK] {0} restored' -f $r.Chave)
        } catch {
            Reset-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $r.Chave -NoRestart -ErrorAction SilentlyContinue
            Write-Output ('[OK] {0} back to the driver default' -f $r.Chave)
        }
    }
    if ($todos.Count -eq 0) {
        foreach ($k in @('*EEE', '*FlowControl', '*InterruptModeration', '*LsoV2IPv4', '*LsoV2IPv6', '*PacketCoalescing', '*SelectiveSuspend')) {
            Reset-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $k -NoRestart -ErrorAction SilentlyContinue
        }
        Write-Output ('[AVISO] {0}: no saved state, main keywords back to the driver default' -f $a.Name)
        Enable-NetAdapterPowerManagement -Name $a.Name -NoRestart -ErrorAction SilentlyContinue
    }
    # Power saving: only what the apply turned off comes back on
    $ligar = @($todos | Where-Object { $_.Chave -like 'energia:*' } | ForEach-Object { $_.Chave.Substring(8) })
    $extra = @{}
    foreach ($e in $ligar) { if ($e -ne 'AllowComputerToTurnOffDevice') { $extra[$e] = 'Enabled' } }
    if ($extra.Count -gt 0) { Set-NetAdapterPowerManagement -Name $a.Name -NoRestart -ErrorAction SilentlyContinue @extra }
    if ($ligar -contains 'AllowComputerToTurnOffDevice') {
        $pm = Get-NetAdapterPowerManagement -Name $a.Name -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($pm) { $pm.AllowComputerToTurnOffDevice = 'Enabled'; $pm | Set-NetAdapterPowerManagement -NoRestart -ErrorAction SilentlyContinue }
    }
    if ($todos | Where-Object { $_.Chave -eq 'remover:PnPCapabilities' }) {
        Remove-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword 'PnPCapabilities' -AllProperties -NoRestart -ErrorAction SilentlyContinue
    }
    if ($ligar.Count -gt 0) { Write-Output ('[OK] power saving restored: {0}' -f ($ligar -join ', ')) }
    Restart-NetAdapter -Name $a.Name -ErrorAction SilentlyContinue
}
Clear-AkariState -Id 'adaptador-rede-latencia'
exit 0
