Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'windows-em-hd' (read-only, run by Diagnostico.ps1)

function Test-AkariWindowsEmHdCheck {
    <#
    .SYNOPSIS
        Windows installed on a hard disk.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $disco = Get-AkariInternalSystemDisk -Drive ([Environment]::SystemDirectory.Substring(0, 2))
    if (-not $disco.Tipo) { return (ConvertTo-AkariInternalUnavailable -Id 'windows-em-hd' -Motivo ausente) }
    if ($disco.Tipo -ne 'HD') { return (ConvertTo-AkariCheckResult -Id 'windows-em-hd' -Status ok -Evidencia 'diag.windowsEmHd.ok' -Argumentos @($disco.Tipo) -Agora $disco.Tipo -Dados @{ tipo = $disco.Tipo }) }
    return (ConvertTo-AkariCheckResult -Id 'windows-em-hd' -Status conferir -Evidencia 'diag.windowsEmHd.evidencia' -Agora 'HD' -Esperado 'SSD' -Dados @{ tipo = 'HD' })
}
