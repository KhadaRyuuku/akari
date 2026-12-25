Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'uptime' (read-only, run by Diagnostico.ps1)

function Test-AkariUptimeCheck {
    <#
    .SYNOPSIS
        Days since Windows really started (LastBootUpTime).
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $os = @(Get-AkariInternalCimData -ClassName Win32_OperatingSystem) | Select-Object -First 1
    $boot = Get-AkariInternalValue -InputObject $os -Name 'LastBootUpTime'
    if ($null -eq $boot) { return (ConvertTo-AkariInternalUnavailable -Id 'uptime' -Motivo ausente) }
    $dias = [math]::Floor(($Contexto.Agora - [datetime]$boot).TotalDays)
    if ($dias -lt 0) { $dias = 0 }
    $texto = Get-AkariText -Key 'diag.valor.dias' -Count ([int]$dias)
    if ($dias -le 7) { return (ConvertTo-AkariCheckResult -Id 'uptime' -Status ok -Evidencia 'diag.uptime.ok' -Agora $texto -Dados @{ dias = [int]$dias }) }
    return (ConvertTo-AkariCheckResult -Id 'uptime' -Status conferir -Evidencia 'diag.uptime.evidencia' -Argumentos @([int]$dias) -Agora $texto `
            -Esperado (Get-AkariText -Key 'diag.valor.ateDias' -Arguments @(7)) -Dados @{ dias = [int]$dias })
}
