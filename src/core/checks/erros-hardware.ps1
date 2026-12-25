Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'erros-hardware' (read-only, run by Diagnostico.ps1)

function Test-AkariErrosHardwareCheck {
    <#
    .SYNOPSIS
        Hardware errors of the last 30 days (WHEA-Logger).
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $eventos = @(Get-AkariInternalEventRecord -Filter @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; StartTime = $Contexto.Agora.AddDays(-30) })
    # Level 1-3 = critical, error and warning; level 4 is only information
    $erros = @($eventos | Where-Object { $null -ne $_.Level -and [int]$_.Level -ge 1 -and [int]$_.Level -le 3 })
    $n = $erros.Count
    if ($n -eq 0) { return (ConvertTo-AkariCheckResult -Id 'erros-hardware' -Status ok -Evidencia 'diag.errosHardware.ok' -Dados @{ quantidade = 0 }) }
    # The query stops at 200 events
    $total = [string]$n
    if ($eventos.Count -ge 200) { $total += '+' }
    $graves = @($erros | Where-Object { [int]$_.Level -le 2 }).Count
    $ids = @($erros | ForEach-Object { [int]$_.Id } | Sort-Object -Unique)
    return (ConvertTo-AkariCheckResult -Id 'erros-hardware' -Status atencao -Evidencia 'diag.errosHardware.evidencia' -Contagem $n -Argumentos @($total, $graves) `
            -Agora ('{0} (WHEA {1})' -f $total, ($ids -join ', ')) -Esperado '0' -Dados @{ quantidade = $n; graves = $graves; eventos = [int[]]$ids })
}
