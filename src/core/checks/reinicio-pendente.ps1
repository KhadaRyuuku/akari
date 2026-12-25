Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'reinicio-pendente' (read-only, run by Diagnostico.ps1)

function Test-AkariReinicioPendenteCheck {
    <#
    .SYNOPSIS
        Pending restart (Windows Update, CBS and file renames).
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $wu = Test-AkariInternalKeyExist -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    $cbs = Test-AkariInternalKeyExist -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'
    $ren = Get-AkariRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name 'PendingFileRenameOperations'
    $arquivos = 0
    if ($ren.Existe) { $arquivos = @(@($ren.Valor) | Where-Object { [string]$_ -like '\??\*' }).Count }
    $dados = @{ windowsUpdate = $wu; componentes = $cbs; arquivos = $arquivos }
    if ($wu -or $cbs) {
        return (ConvertTo-AkariCheckResult -Id 'reinicio-pendente' -Status conferir -Evidencia 'diag.reinicioPendente.evidencia' `
                -Agora (Get-AkariText -Key 'diag.valor.pendente') -Esperado (Get-AkariText -Key 'diag.valor.nenhum') -Dados $dados)
    }
    if ($arquivos -gt 0) {
        # Some programs leave these entries forever, so this alone is only a probable restart
        return (ConvertTo-AkariCheckResult -Id 'reinicio-pendente' -Status conferir -Confianca provavel -Evidencia 'diag.reinicioPendente.arquivos' -Contagem $arquivos `
                -Agora (Get-AkariText -Key 'diag.valor.pendente') -Esperado (Get-AkariText -Key 'diag.valor.nenhum') -Dados $dados)
    }
    return (ConvertTo-AkariCheckResult -Id 'reinicio-pendente' -Status ok -Evidencia 'diag.reinicioPendente.ok' -Dados $dados)
}
