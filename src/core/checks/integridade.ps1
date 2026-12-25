Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'integridade' (read-only, run by Diagnostico.ps1)

function Test-AkariIntegridadeCheck {
    <#
    .SYNOPSIS
        Windows component store health (Repair-WindowsImage -CheckHealth); deep check.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $estado = [string](Repair-WindowsImage -Online -CheckHealth -ErrorAction Stop).ImageHealthState
    if ($estado -eq 'Healthy') { return (ConvertTo-AkariCheckResult -Id 'integridade' -Status ok -Evidencia 'diag.integridade.ok' -Dados @{ estado = $estado }) }
    if ($estado -ne 'Repairable' -and $estado -ne 'NonRepairable') { return (ConvertTo-AkariInternalUnavailable -Id 'integridade' -Motivo erro -Detalhe ('ImageHealthState: ' + $estado)) }
    return (ConvertTo-AkariCheckResult -Id 'integridade' -Status atencao -Evidencia 'diag.integridade.evidencia' `
            -Agora (Get-AkariText -Key ('diag.integridade.' + $estado)) -Esperado (Get-AkariText -Key 'diag.integridade.Healthy') -Dados @{ estado = $estado })
}
