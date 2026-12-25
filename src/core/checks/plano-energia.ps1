Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'plano-energia' (read-only, run by Diagnostico.ps1)

function Test-AkariPlanoEnergiaCheck {
    <#
    .SYNOPSIS
        Power saver plan, or Balanced on a desktop.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $txt = Get-AkariInternalSystemTool -Name powercfg.exe -ArgumentList @('/getactivescheme')
    if ($txt -notmatch '([0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12})\s*(?:\((.+)\))?') { return (ConvertTo-AkariInternalUnavailable -Id 'plano-energia' -Motivo erro -Detalhe 'unexpected powercfg output') }
    $guid = $Matches[1].ToLowerInvariant()
    $nome = $guid
    if ($Matches.ContainsKey(2) -and $Matches[2]) { $nome = $Matches[2].Trim() }
    $notebook = [bool](Get-AkariInternalValue -InputObject $Contexto.SystemInfo -Name 'Notebook')
    $dados = @{ guid = $guid; notebook = $notebook }
    $esperado = Get-AkariText -Key 'diag.planoEnergia.esperado'
    if ($guid -eq 'a1841308-3541-4fab-bc81-f71556f20b4a') {
        return (ConvertTo-AkariCheckResult -Id 'plano-energia' -Status atencao -Evidencia 'diag.planoEnergia.economia' -Argumentos @($nome) -Agora $nome -Esperado $esperado -Dados $dados)
    }
    if ($guid -eq '381b4222-f694-41f0-9685-ff5bb260df2e' -and -not $notebook) {
        # Ryzen 9 X3D: only half of the cores have the 3D V-Cache, and it is Balanced that parks the others
        if ([string](Get-AkariInternalValue -InputObject $Contexto.SystemInfo -Name 'CpuNome') -match 'Ryzen 9 \d{4}X3D') {
            return (ConvertTo-AkariCheckResult -Id 'plano-energia' -Status ok -Confianca provavel -Evidencia 'diag.planoEnergia.x3d' -Argumentos @($nome) -Agora $nome -Dados $dados)
        }
        return (ConvertTo-AkariCheckResult -Id 'plano-energia' -Status conferir -Evidencia 'diag.planoEnergia.evidencia' -Argumentos @($nome) -Agora $nome -Esperado $esperado -Dados $dados)
    }
    return (ConvertTo-AkariCheckResult -Id 'plano-energia' -Status ok -Evidencia 'diag.planoEnergia.ok' -Argumentos @($nome) -Agora $nome -Dados $dados)
}
