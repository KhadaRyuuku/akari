Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'hags' (read-only, run by Diagnostico.ps1)

function Test-AkariHagsCheck {
    <#
    .SYNOPSIS
        Hardware-accelerated GPU scheduling turned off although the driver offers it.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $v = Get-AkariRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode'
    # The driver creates the value when it supports HAGS: without it there is nothing to turn on
    if (-not $v.Existe) { return (ConvertTo-AkariCheckResult -Id 'hags' -Status ok -Confianca provavel -Evidencia 'diag.hags.semSuporte' -Dados @{ valor = $null }) }
    if ([int]$v.Valor -eq 2) { return (ConvertTo-AkariCheckResult -Id 'hags' -Status ok -Evidencia 'diag.hags.ok' -Agora (Get-AkariText -Key 'diag.valor.ligado') -Dados @{ valor = 2 }) }
    return (ConvertTo-AkariCheckResult -Id 'hags' -Status conferir -Confianca provavel -Evidencia 'diag.hags.evidencia' -Agora (Get-AkariText -Key 'diag.valor.desligado') `
            -Esperado (Get-AkariText -Key 'diag.valor.ligado') -Dados @{ valor = [int]$v.Valor })
}
