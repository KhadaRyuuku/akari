#Requires -Version 5.1
# Akari Optimizer v5 - tweak dns-servidor (apply -Opcao cloudflare|google|quad9).
# Origin: CMD Executaveis/04_DNS_Escolher.ps1 (the interactive menu became the option selector of the UI).
# Truth about DNS: it only changes the time to RESOLVE names (sites, login and matchmaking servers),
# NOT the ping inside the match. The static DNS servers each adapter had before (or "automatic")
# are saved once in the state, so the undo puts them back.
param(
    [ValidateSet('cloudflare', 'google', 'quad9')]
    [string]$Opcao = 'cloudflare'
)
. (Join-Path $PSScriptRoot '_akari.ps1')

$servidores = @{
    cloudflare = @('1.1.1.1', '1.0.0.1', '2606:4700:4700::1111', '2606:4700:4700::1001')
    google     = @('8.8.8.8', '8.8.4.4', '2001:4860:4860::8888', '2001:4860:4860::8844')
    quad9      = @('9.9.9.9', '149.112.112.112', '2620:fe::fe', '2620:fe::9')
}
$adaptadores = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
if ($adaptadores.Count -eq 0) { Write-Output '[ERRO] no connected physical adapter'; exit 1 }
$registro = @(@(Read-AkariState -Id 'dns-servidor') | Where-Object { $null -ne $_ -and $_.Guid })
$erros = 0
foreach ($a in $adaptadores) {
    $guid = [string]$a.InterfaceGuid
    if (-not ($registro | Where-Object { $_.Guid -eq $guid })) {
        $v4 = [string](Get-AkariRegValue -Path ('HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\' + $guid) -Name 'NameServer')
        $v6 = [string](Get-AkariRegValue -Path ('HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\Interfaces\' + $guid) -Name 'NameServer')
        $estaticos = @(@($v4 -split '[ ,]+') + @($v6 -split '[ ,]+') | Where-Object { $_ })
        $registro += [pscustomobject]@{ Guid = $guid; Nome = $a.Name; Estaticos = @($estaticos) }
    }
    try {
        Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $servidores[$Opcao] -ErrorAction Stop
        Write-Output ('[OK] {0}: DNS {1}' -f $a.Name, $Opcao)
    } catch { Write-Output ('[ERRO] {0}: {1}' -f $a.Name, $_.Exception.Message); $erros++ }
}
Save-AkariState -Id 'dns-servidor' -InputObject @($registro)
& (Join-Path ([Environment]::SystemDirectory) 'ipconfig.exe') /flushdns 2>&1 | Out-Null
if ($erros -gt 0) { exit 1 }
exit 0
