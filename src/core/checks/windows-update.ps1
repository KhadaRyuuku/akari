Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'windows-update' (read-only, run by Diagnostico.ps1)

function Test-AkariWindowsUpdateCheck {
    <#
    .SYNOPSIS
        Last Windows update installed more than 45 days ago.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    # PowerShell gives InstalledOn as a date; without its type data it is text in month/day/year
    $datas = @(foreach ($h in @(Get-AkariInternalCimData -ClassName Win32_QuickFixEngineering)) {
            $t = Get-AkariInternalValue -InputObject $h -Name 'InstalledOn'
            if ($t -is [datetime]) { $t; continue }
            $d = [datetime]::MinValue
            if ([datetime]::TryParseExact([string]$t, [string[]]@('M/d/yyyy', 'yyyyMMdd'), $inv, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { $d }
        })
    if ($datas.Count -eq 0) { return (ConvertTo-AkariInternalUnavailable -Id 'windows-update' -Motivo ausente) }
    $ultima = $datas | Sort-Object -Descending | Select-Object -First 1
    $dias = [int][math]::Max(0, [math]::Floor(($Contexto.Agora - $ultima).TotalDays))
    $texto = Format-AkariDate -Date $ultima -Format dataCompleta
    $dados = @{ data = $ultima.ToString('yyyy-MM-dd'); dias = $dias }
    if ($dias -le 45) { return (ConvertTo-AkariCheckResult -Id 'windows-update' -Status ok -Evidencia 'diag.windowsUpdate.ok' -Argumentos @($texto) -Agora $texto -Dados $dados) }
    return (ConvertTo-AkariCheckResult -Id 'windows-update' -Status conferir -Evidencia 'diag.windowsUpdate.evidencia' -Argumentos @($dias) -Agora $texto `
            -Esperado (Get-AkariText -Key 'diag.windowsUpdate.esperado' -Arguments @(45)) -Dados $dados)
}
