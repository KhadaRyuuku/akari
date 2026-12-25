Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'rede-velocidade' (read-only, run by Diagnostico.ps1)

function Test-AkariRedeVelocidadeCheck {
    <#
    .SYNOPSIS
        Wired link slower than the network card (bad cable or port).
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
    # NdisPhysicalMedium 14 = 802.3 (cable); MediaConnectState 1 = connected
    $cabo = @(Get-AkariInternalCimData -ClassName MSFT_NetAdapter -Namespace $ns | Where-Object {
            [int](Get-AkariInternalValue -InputObject $_ -Name 'NdisPhysicalMedium') -eq 14 -and [bool](Get-AkariInternalValue -InputObject $_ -Name 'ConnectorPresent') -and
            -not [bool](Get-AkariInternalValue -InputObject $_ -Name 'Virtual') -and [int](Get-AkariInternalValue -InputObject $_ -Name 'MediaConnectState') -eq 1
        })
    if ($cabo.Count -eq 0) { return (ConvertTo-AkariCheckResult -Id 'rede-velocidade' -Status ok -Evidencia 'diag.redeVelocidade.semCabo' -Dados @{ conectados = 0 }) }
    $opcoes = @(Get-AkariInternalCimData -ClassName MSFT_NetAdapterAdvancedPropertySettingData -Namespace $ns -Filter "RegistryKeyword='*SpeedDuplex'")
    $lidos = @(foreach ($a in $cabo) {
            $mbps = [double](Get-AkariInternalValue -InputObject $a -Name 'Speed') / 1000000
            $prop = @($opcoes | Where-Object { [string]$_.Name -eq [string]$a.Name }) | Select-Object -First 1
            $max = Get-AkariInternalWiredSpeed -Opcoes @(Get-AkariInternalValue -InputObject $prop -Name 'ValidDisplayValues')
            $valor = @(Get-AkariInternalValue -InputObject $prop -Name 'RegistryValue') | Select-Object -First 1
            if ($mbps -gt 0 -and $max -gt 0) { [pscustomobject]@{ Mbps = $mbps; Max = $max; Fixa = ($null -ne $valor -and [string]$valor -ne '0') } }
        })
    if ($lidos.Count -eq 0) { return (ConvertTo-AkariInternalUnavailable -Id 'rede-velocidade' -Motivo ausente) }
    # 1 Gbps on a 2.5 Gbps card is normal (the router decides). 100 Mbps on a gigabit card is not.
    $ruim = @($lidos | Where-Object { $_.Mbps -le 100 -and $_.Max -ge 1000 }) | Select-Object -First 1
    if ($null -eq $ruim) {
        $melhor = $lidos | Sort-Object -Property Mbps -Descending | Select-Object -First 1
        $agora = Format-AkariInternalLinkSpeed -Mbps $melhor.Mbps
        return (ConvertTo-AkariCheckResult -Id 'rede-velocidade' -Status ok -Evidencia 'diag.redeVelocidade.ok' -Argumentos @($agora) -Agora $agora -Dados @{ mbps = $melhor.Mbps; maximo = $melhor.Max })
    }
    $agora = Format-AkariInternalLinkSpeed -Mbps $ruim.Mbps
    $esperado = Format-AkariInternalLinkSpeed -Mbps $ruim.Max
    $chave = 'diag.redeVelocidade.evidencia'
    $resolver = ''
    if ($ruim.Fixa) { $chave = 'diag.redeVelocidade.fixa'; $resolver = 'diag.redeVelocidade.resolverFixa' }
    return (ConvertTo-AkariCheckResult -Id 'rede-velocidade' -Status atencao -Evidencia $chave -Resolver $resolver -Argumentos @($agora, $esperado) -Agora $agora -Esperado $esperado `
            -Dados @{ mbps = $ruim.Mbps; maximo = $ruim.Max; fixa = $ruim.Fixa })
}
