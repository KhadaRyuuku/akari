#Requires -Version 5.1
# Akari Optimizer v5 - tweak dns-servidor (undo): puts back the static DNS servers each adapter had before
# the apply; automatic DNS (DHCP) only where it was automatic or when there is no saved state.
. (Join-Path $PSScriptRoot '_akari.ps1')

$registro = @(@(Read-AkariState -Id 'dns-servidor') | Where-Object { $null -ne $_ -and $_.Guid })
$adaptadores = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
$erros = 0
foreach ($a in $adaptadores) {
    $salvo = $registro | Where-Object { $_.Guid -eq [string]$a.InterfaceGuid } | Select-Object -First 1
    $estaticos = @()
    if ($salvo) { $estaticos = @($salvo.Estaticos | Where-Object { $_ }) }
    try {
        if ($estaticos.Count -gt 0) {
            Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $estaticos -ErrorAction Stop
            Write-Output ('[OK] {0}: previous static DNS restored ({1})' -f $a.Name, ($estaticos -join ', '))
        } else {
            Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses -ErrorAction Stop
            Write-Output ('[OK] {0}: automatic DNS' -f $a.Name)
        }
    } catch { Write-Output ('[ERRO] {0}: {1}' -f $a.Name, $_.Exception.Message); $erros++ }
}
& (Join-Path ([Environment]::SystemDirectory) 'ipconfig.exe') /flushdns 2>&1 | Out-Null
if ($erros -gt 0) { exit 1 }
Clear-AkariState -Id 'dns-servidor'
exit 0
