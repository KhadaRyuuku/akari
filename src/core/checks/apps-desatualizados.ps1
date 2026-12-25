Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'apps-desatualizados' (read-only, run by Diagnostico.ps1)

function Test-AkariAppsDesatualizadosCheck {
    <#
    .SYNOPSIS
        Programs with an update in winget.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $path = Get-AkariInternalWingetPath
    if (-not $path) { return (ConvertTo-AkariInternalUnavailable -Id 'apps-desatualizados' -Motivo ausente -Detalhe 'winget not found') }
    $semPacote = (Get-AkariInternalWingetCode).NoApplicationsFound
    $x = Invoke-AkariInternalExe -FilePath $path -ArgumentList @('upgrade', '--accept-source-agreements', '--disable-interactivity') -TimeoutSeconds 8 -Utf8
    if ($x.TimedOut) { return (ConvertTo-AkariInternalUnavailable -Id 'apps-desatualizados' -Motivo tempo) }
    if ($x.ExitCode -ne 0 -and $x.ExitCode -ne $semPacote) { throw ('winget upgrade: 0x{0:X8}' -f $x.ExitCode) }
    $n = @(ConvertFrom-AkariWingetTable -Text $x.Texto | Where-Object { $_.Disponivel }).Count
    if ($n -eq 0) { return (ConvertTo-AkariCheckResult -Id 'apps-desatualizados' -Status ok -Evidencia 'diag.appsDesatualizados.ok' -Agora '0' -Dados @{ quantidade = 0 }) }
    return (ConvertTo-AkariCheckResult -Id 'apps-desatualizados' -Status conferir -Evidencia 'diag.appsDesatualizados.evidencia' -Contagem $n `
            -Agora (Get-AkariText -Key 'diag.appsDesatualizados.agora' -Count $n) -Esperado '0' -Dados @{ quantidade = $n })
}
