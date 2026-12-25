Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'monitor-hz' (read-only, run by Diagnostico.ps1)

function Test-AkariMonitorHzCheck {
    <#
    .SYNOPSIS
        Monitor running below the refresh rate it accepts at the current resolution.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $telas = @(Get-AkariInternalDisplayMode)
    if ($telas.Count -eq 0) { return (ConvertTo-AkariInternalUnavailable -Id 'monitor-hz' -Motivo ausente) }
    # 59/60 and 143/144 are the same mode with another rounding
    $ruins = @($telas | Where-Object { $_.HzMaximo - $_.Hz -gt 5 } | Sort-Object -Property @{ Expression = { $_.HzMaximo - $_.Hz } } -Descending)
    $dados = @{ telas = [object[]]@($telas | ForEach-Object { @{ tela = $_.Tela; largura = $_.Largura; altura = $_.Altura; hz = $_.Hz; maximo = $_.HzMaximo } }) }
    if ($ruins.Count -eq 0) {
        $agora = @($telas | ForEach-Object { '{0} Hz' -f $_.Hz }) -join ' + '
        return (ConvertTo-AkariCheckResult -Id 'monitor-hz' -Status ok -Evidencia 'diag.monitorHz.ok' -Argumentos @($agora) -Agora $agora -Dados $dados)
    }
    $t = $ruins[0]
    return (ConvertTo-AkariCheckResult -Id 'monitor-hz' -Status atencao -Evidencia 'diag.monitorHz.evidencia' -Argumentos @($t.Tela, $t.Hz, $t.HzMaximo, ('{0}x{1}' -f $t.Largura, $t.Altura)) `
            -Agora ('{0} Hz' -f $t.Hz) -Esperado ('{0} Hz' -f $t.HzMaximo) -Dados $dados)
}
