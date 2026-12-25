Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'trim' (read-only, run by Diagnostico.ps1)

function Test-AkariTrimCheck {
    <#
    .SYNOPSIS
        TRIM turned off with Windows on an SSD.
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
    if ($disco.Tipo -eq 'HD') { return (ConvertTo-AkariCheckResult -Id 'trim' -Status ok -Evidencia 'diag.trim.semSsd' -Dados @{ tipo = 'HD' }) }
    $txt = Get-AkariInternalSystemTool -Name fsutil.exe -ArgumentList @('behavior', 'query', 'DisableDeleteNotify')
    # Windows 10 and 11 write 'NTFS DisableDeleteNotify = 0'; the old format has no 'NTFS'
    if ($txt -notmatch '(?m)^\s*(?:NTFS\s+)?DisableDeleteNotify\s*=\s*(\d)') { return (ConvertTo-AkariInternalUnavailable -Id 'trim' -Motivo erro -Detalhe 'unexpected fsutil output') }
    $desligado = $Matches[1] -eq '1'
    if (-not $desligado) { return (ConvertTo-AkariCheckResult -Id 'trim' -Status ok -Evidencia 'diag.trim.ok' -Agora (Get-AkariText -Key 'diag.valor.ligado') -Dados @{ desligado = $false }) }
    if ($disco.Tipo -notin 'SSD', 'NVMe') {
        # RAID and some USB boxes do not tell the type of the disk
        return (ConvertTo-AkariCheckResult -Id 'trim' -Status conferir -Confianca provavel -Evidencia 'diag.trim.semTipo' -Agora (Get-AkariText -Key 'diag.valor.desligado') `
                -Esperado (Get-AkariText -Key 'diag.valor.ligado') -Dados @{ desligado = $true; tipo = $null })
    }
    return (ConvertTo-AkariCheckResult -Id 'trim' -Status atencao -Evidencia 'diag.trim.evidencia' -Agora (Get-AkariText -Key 'diag.valor.desligado') `
            -Esperado (Get-AkariText -Key 'diag.valor.ligado') -Dados @{ desligado = $true; tipo = $disco.Tipo })
}
