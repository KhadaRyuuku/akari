Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'disco-espaco' (read-only, run by Diagnostico.ps1)

function Test-AkariDiscoEspacoCheck {
    <#
    .SYNOPSIS
        Free space of the system drive.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $drive = [Environment]::SystemDirectory.Substring(0, 2)
    $d = @(Get-AkariInternalCimData -ClassName Win32_LogicalDisk -Filter ("DeviceID='{0}'" -f $drive)) | Select-Object -First 1
    $livre = Get-AkariInternalValue -InputObject $d -Name 'FreeSpace'
    $total = Get-AkariInternalValue -InputObject $d -Name 'Size'
    if ($null -eq $livre -or -not $total) { return (ConvertTo-AkariInternalUnavailable -Id 'disco-espaco' -Motivo ausente) }
    $pct = [double]$livre / [double]$total * 100
    $agora = '{0}% ({1} GB)' -f (Format-AkariNumber -Value ([math]::Floor($pct)) -Decimals 0), (Format-AkariNumber -Value ([double]$livre / 1GB) -Decimals 0)
    $dados = @{ livreGB = [math]::Round([double]$livre / 1GB, 1); totalGB = [math]::Round([double]$total / 1GB, 1); pct = [math]::Round($pct, 1) }
    if ($pct -ge 15) { return (ConvertTo-AkariCheckResult -Id 'disco-espaco' -Status ok -Evidencia 'diag.discoEspaco.ok' -Argumentos @($drive, $agora) -Agora $agora -Dados $dados) }
    $status = 'conferir'
    if ($pct -lt 10) { $status = 'atencao' }
    return (ConvertTo-AkariCheckResult -Id 'disco-espaco' -Status $status -Evidencia 'diag.discoEspaco.evidencia' -Argumentos @($drive, $agora) -Agora $agora `
            -Esperado (Get-AkariText -Key 'diag.valor.aoMenosPct' -Arguments @(15)) -Dados $dados)
}
