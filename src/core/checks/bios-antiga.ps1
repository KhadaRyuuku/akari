Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'bios-antiga' (read-only, run by Diagnostico.ps1)

function Test-AkariBiosAntigaCheck {
    <#
    .SYNOPSIS
        BIOS older than two years (information only).
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $b = @(Get-AkariInternalCimData -ClassName Win32_BIOS) | Select-Object -First 1
    $data = Get-AkariInternalValue -InputObject $b -Name 'ReleaseDate'
    if ($null -eq $data) { return (ConvertTo-AkariInternalUnavailable -Id 'bios-antiga' -Motivo ausente) }
    $data = [datetime]$data
    $texto = Format-AkariDate -Date $data -Format dataCompleta
    if ($data -ge $Contexto.Agora.AddYears(-2)) { return (ConvertTo-AkariCheckResult -Id 'bios-antiga' -Status ok -Evidencia 'diag.biosAntiga.ok' -Argumentos @($texto) -Agora $texto -Dados @{ data = $data.ToString('yyyy-MM-dd') }) }
    $anos = [int][math]::Floor(($Contexto.Agora - $data).TotalDays / 365.25)
    return (ConvertTo-AkariCheckResult -Id 'bios-antiga' -Status conferir -Evidencia 'diag.biosAntiga.evidencia' -Argumentos @($texto, $anos) -Agora $texto `
            -Esperado (Get-AkariText -Key 'diag.biosAntiga.esperado') -Dados @{ data = $data.ToString('yyyy-MM-dd'); anos = $anos })
}
