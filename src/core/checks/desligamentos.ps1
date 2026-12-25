Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'desligamentos' (read-only, run by Diagnostico.ps1)

function Test-AkariDesligamentosCheck {
    <#
    .SYNOPSIS
        Unexpected shutdowns of the last 7 days (Kernel-Power 41 and EventLog 6008).
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $eventos = @(Get-AkariInternalEventRecord -Filter @{ LogName = 'System'; Id = 41, 6008; StartTime = $Contexto.Agora.AddDays(-7) })
    # The same shutdown writes both events: the larger count is the number of shutdowns
    $kernel = @($eventos | Where-Object { $_.Id -eq 41 -and $_.ProviderName -eq 'Microsoft-Windows-Kernel-Power' }).Count
    $log = @($eventos | Where-Object { $_.Id -eq 6008 }).Count
    $n = [math]::Max($kernel, $log)
    if ($n -eq 0) { return (ConvertTo-AkariCheckResult -Id 'desligamentos' -Status ok -Evidencia 'diag.desligamentos.ok' -Dados @{ quantidade = 0 }) }
    $ultimo = ($eventos | Sort-Object -Property TimeCreated -Descending | Select-Object -First 1).TimeCreated
    $quando = '{0} {1}' -f (Format-AkariDate -Date $ultimo -Format dataCurta), (Format-AkariDate -Date $ultimo -Format hora)
    return (ConvertTo-AkariCheckResult -Id 'desligamentos' -Status atencao -Evidencia 'diag.desligamentos.evidencia' -Argumentos @($n, $quando) -Contagem $n `
            -Agora ([string]$n) -Esperado '0' -Dados @{ quantidade = $n; ultimo = $ultimo.ToString('o') })
}
