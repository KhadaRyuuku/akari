Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'vbs-hvci' (read-only, run by Diagnostico.ps1)

function Test-AkariVbsHvciCheck {
    <#
    .SYNOPSIS
        Virtualization-based security and Memory Integrity (information only).
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $g = @(Get-AkariInternalCimData -ClassName Win32_DeviceGuard -Namespace 'root\Microsoft\Windows\DeviceGuard') | Select-Object -First 1
    $vbs = Get-AkariInternalValue -InputObject $g -Name 'VirtualizationBasedSecurityStatus'
    if ($null -eq $vbs) { return (ConvertTo-AkariInternalUnavailable -Id 'vbs-hvci' -Motivo ausente) }
    # VBS: 2 = running; SecurityServicesRunning: 2 = memory integrity (HVCI)
    $rodando = [int]$vbs -eq 2
    $hvci = @(@(Get-AkariInternalValue -InputObject $g -Name 'SecurityServicesRunning') | Where-Object { $null -ne $_ -and [int]$_ -eq 2 }).Count -gt 0
    $dados = @{ vbs = [int]$vbs; hvci = $hvci }
    if ($hvci) { return (ConvertTo-AkariCheckResult -Id 'vbs-hvci' -Status conferir -Evidencia 'diag.vbsHvci.evidencia' -Agora (Get-AkariText -Key 'diag.valor.ligado') -Dados $dados) }
    if ($rodando) { return (ConvertTo-AkariCheckResult -Id 'vbs-hvci' -Status conferir -Evidencia 'diag.vbsHvci.soVbs' -Agora (Get-AkariText -Key 'diag.valor.ligado') -Dados $dados) }
    return (ConvertTo-AkariCheckResult -Id 'vbs-hvci' -Status ok -Evidencia 'diag.vbsHvci.ok' -Agora (Get-AkariText -Key 'diag.valor.desligado') -Dados $dados)
}
