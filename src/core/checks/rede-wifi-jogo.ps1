Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'rede-wifi-jogo' (read-only, run by Diagnostico.ps1)

function Test-AkariRedeWifiJogoCheck {
    <#
    .SYNOPSIS
        Internet through Wi-Fi while a wired port is free.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $ns = 'root\StandardCimv2'
    $placas = @(Get-AkariInternalCimData -ClassName MSFT_NetAdapter -Namespace $ns | Where-Object {
            [bool](Get-AkariInternalValue -InputObject $_ -Name 'ConnectorPresent') -and -not [bool](Get-AkariInternalValue -InputObject $_ -Name 'Virtual')
        })
    if ($placas.Count -eq 0) { return (ConvertTo-AkariInternalUnavailable -Id 'rede-wifi-jogo' -Motivo ausente) }
    # NdisPhysicalMedium 9 = 802.11, 14 = 802.3; MediaConnectState 1 = connected, 2 = no cable
    $wifi = @($placas | Where-Object { [int]$_.NdisPhysicalMedium -eq 9 -and [int]$_.MediaConnectState -eq 1 }).Count -gt 0
    $caboLigado = @($placas | Where-Object { [int]$_.NdisPhysicalMedium -eq 14 -and [int]$_.MediaConnectState -eq 1 }).Count -gt 0
    $portaLivre = @($placas | Where-Object { [int]$_.NdisPhysicalMedium -eq 14 -and [int]$_.MediaConnectState -eq 2 }).Count -gt 0
    $dados = @{ wifi = $wifi; cabo = $caboLigado; portaLivre = $portaLivre }
    if ($wifi -and -not $caboLigado -and $portaLivre) {
        return (ConvertTo-AkariCheckResult -Id 'rede-wifi-jogo' -Status conferir -Evidencia 'diag.redeWifiJogo.evidencia' -Agora 'Wi-Fi' -Esperado (Get-AkariText -Key 'diag.redeWifiJogo.esperado') -Dados $dados)
    }
    return (ConvertTo-AkariCheckResult -Id 'rede-wifi-jogo' -Status ok -Evidencia 'diag.redeWifiJogo.ok' -Dados $dados)
}
