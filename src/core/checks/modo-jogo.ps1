Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'modo-jogo' (read-only, run by Diagnostico.ps1)

function Test-AkariModoJogoCheck {
    <#
    .SYNOPSIS
        Game Mode turned off.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $v = Get-AkariRegistryValue -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled'
    # Without the value Windows uses the default: on
    if (-not $v.Existe -or [int]$v.Valor -ne 0) { return (ConvertTo-AkariCheckResult -Id 'modo-jogo' -Status ok -Evidencia 'diag.modoJogo.ok' -Agora (Get-AkariText -Key 'diag.valor.ligado') -Dados @{ valor = $v.Valor }) }
    return (ConvertTo-AkariCheckResult -Id 'modo-jogo' -Status conferir -Evidencia 'diag.modoJogo.evidencia' -Agora (Get-AkariText -Key 'diag.valor.desligado') `
            -Esperado (Get-AkariText -Key 'diag.valor.ligado') -Dados @{ valor = 0 })
}
