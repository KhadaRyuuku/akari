Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'tela-azul' (read-only, run by Diagnostico.ps1)

function Test-AkariTelaAzulCheck {
    <#
    .SYNOPSIS
        Blue screens of the last 30 days (BugCheck 1001).
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $eventos = @(Get-AkariInternalEventRecord -Filter @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001; StartTime = $Contexto.Agora.AddDays(-30) })
    $n = $eventos.Count
    if ($n -eq 0) { return (ConvertTo-AkariCheckResult -Id 'tela-azul' -Status ok -Evidencia 'diag.telaAzul.ok' -Dados @{ quantidade = 0 }) }
    $codigos = @(foreach ($e in $eventos) {
            $p = @($e.Properties)
            if ($p.Count -gt 0 -and [string]$p[0].Value -match '0x0*([0-9a-fA-F]+)') { '0x' + $Matches[1].ToUpperInvariant() }
        })
    $codigos = @($codigos | Select-Object -Unique)
    $agora = [string]$n
    if ($codigos.Count -gt 0) { $agora = '{0} ({1})' -f $n, (@($codigos | Select-Object -First 3) -join ', ') }
    $ultimo = ($eventos | Sort-Object -Property TimeCreated -Descending | Select-Object -First 1).TimeCreated
    return (ConvertTo-AkariCheckResult -Id 'tela-azul' -Status atencao -Evidencia 'diag.telaAzul.evidencia' -Contagem $n `
            -Argumentos @($n, (Format-AkariDate -Date $ultimo -Format dataCurta)) -Agora $agora -Esperado '0' -Dados @{ quantidade = $n; codigos = [string[]]$codigos })
}
