Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'hpet-forcado' (read-only, run by Diagnostico.ps1)

function Test-AkariHpetForcadoCheck {
    <#
    .SYNOPSIS
        Platform clock (HPET) forced in the boot configuration.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $txt = Get-AkariInternalSystemTool -Name bcdedit.exe -ArgumentList @('/enum', '{current}')
    # The names are never translated; the value is ('Yes', 'Sim', 'Oui'). Every 'no' starts with N.
    $forcado = $false
    if ($txt -match '(?m)^\s*useplatformclock\s+(\S+)') { $forcado = $Matches[1] -notmatch '^(?i)n' }
    if (-not $forcado) { return (ConvertTo-AkariCheckResult -Id 'hpet-forcado' -Status ok -Evidencia 'diag.hpetForcado.ok' -Dados @{ forcado = $false }) }
    return (ConvertTo-AkariCheckResult -Id 'hpet-forcado' -Status conferir -Evidencia 'diag.hpetForcado.evidencia' -Agora 'useplatformclock Yes' `
            -Esperado (Get-AkariText -Key 'diag.hpetForcado.esperado') -Dados @{ forcado = $true })
}
