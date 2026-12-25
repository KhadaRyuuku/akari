Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'drivers-erro' (read-only, run by Diagnostico.ps1)

function Test-AkariDriversErroCheck {
    <#
    .SYNOPSIS
        Devices with a driver problem (Win32_PnPEntity, ConfigManagerErrorCode).
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    # The class always answers with many devices: an empty list means that the reading failed
    $todos = @(Get-AkariInternalCimData -ClassName Win32_PnPEntity)
    if ($todos.Count -eq 0) { return (ConvertTo-AkariInternalUnavailable -Id 'drivers-erro' -Motivo ausente) }
    # 22 = turned off by the user, 45 = not connected, 47 = USB drive safely removed: not a defect
    $ruins = @($todos | Where-Object {
            $c = Get-AkariInternalValue -InputObject $_ -Name 'ConfigManagerErrorCode'
            $null -ne $c -and [int]$c -notin 0, 22, 45, 47
        })
    $n = $ruins.Count
    if ($n -eq 0) { return (ConvertTo-AkariCheckResult -Id 'drivers-erro' -Status ok -Evidencia 'diag.driversErro.ok' -Dados @{ quantidade = 0 }) }
    $nomes = @($ruins | ForEach-Object { ([string](Get-AkariInternalValue -InputObject $_ -Name 'Name')).Trim() } | Where-Object { $_ } | Select-Object -Unique)
    $semDriver = @($ruins | Where-Object { [int]$_.ConfigManagerErrorCode -eq 28 }).Count
    $lista = Get-AkariText -Key 'diag.driversErro.semNome'
    if ($nomes.Count -gt 0) { $lista = @($nomes | Select-Object -First 3) -join ', ' }
    if ($nomes.Count -gt 3) { $lista += ', ...' }
    return (ConvertTo-AkariCheckResult -Id 'drivers-erro' -Status atencao -Evidencia 'diag.driversErro.evidencia' -Contagem $n -Argumentos @($n, $lista) `
            -Agora (Get-AkariText -Key 'diag.driversErro.agora' -Count $n) -Esperado '0' -Dados @{ quantidade = $n; semDriver = $semDriver; nomes = [string[]]$nomes })
}
