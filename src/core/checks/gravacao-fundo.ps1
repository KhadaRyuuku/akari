Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'gravacao-fundo' (read-only, run by Diagnostico.ps1)

function Test-AkariGravacaoFundoCheck {
    <#
    .SYNOPSIS
        Xbox Game Bar capture and background recording.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $dvr = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'
    $politica = Get-AkariRegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' -Name 'AllowGameDVR'
    $hist = Get-AkariRegistryValue -Path $dvr -Name 'HistoricalCaptureEnabled'
    $captura = Get-AkariRegistryValue -Path $dvr -Name 'AppCaptureEnabled'
    $jogo = Get-AkariRegistryValue -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_Enabled'
    $bloqueada = $politica.Existe -and [int]$politica.Valor -eq 0
    $fundo = $hist.Existe -and [int]$hist.Valor -eq 1
    $ligada = ($captura.Existe -and [int]$captura.Valor -eq 1) -or ($jogo.Existe -and [int]$jogo.Valor -eq 1)
    $dados = @{ politica = $bloqueada; fundo = $fundo; captura = $ligada }
    $on = Get-AkariText -Key 'diag.valor.ligado'
    $off = Get-AkariText -Key 'diag.valor.desligado'
    if (-not $bloqueada -and $fundo) { return (ConvertTo-AkariCheckResult -Id 'gravacao-fundo' -Status conferir -Evidencia 'diag.gravacaoFundo.evidencia' -Agora $on -Esperado $off -Dados $dados) }
    # The default of Windows: nothing is recorded by itself, but the capture is ready to be used
    if (-not $bloqueada -and $ligada) {
        return (ConvertTo-AkariCheckResult -Id 'gravacao-fundo' -Status conferir -Confianca provavel -Evidencia 'diag.gravacaoFundo.captura' `
                -Agora (Get-AkariText -Key 'diag.gravacaoFundo.capturaLigada') -Esperado (Get-AkariText -Key 'diag.gravacaoFundo.capturaDesligada') -Dados $dados)
    }
    return (ConvertTo-AkariCheckResult -Id 'gravacao-fundo' -Status ok -Evidencia 'diag.gravacaoFundo.ok' -Agora $off -Dados $dados)
}
