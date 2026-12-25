Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'driver-gpu-antigo' (read-only, run by Diagnostico.ps1)

function Test-AkariDriverGpuAntigoCheck {
    <#
    .SYNOPSIS
        NVIDIA or AMD driver older than six months.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $placas = @(foreach ($v in @(Get-AkariInternalCimData -ClassName Win32_VideoController)) {
            $fab = Get-AkariInternalGpuVendor -Name ([string](Get-AkariInternalValue -InputObject $v -Name 'Name')) -PnpDeviceId ([string](Get-AkariInternalValue -InputObject $v -Name 'PNPDeviceID')) `
                -Compatibility ([string](Get-AkariInternalValue -InputObject $v -Name 'AdapterCompatibility')) -Provider ''
            $data = Get-AkariInternalValue -InputObject $v -Name 'DriverDate'
            if ($fab -in 'nvidia', 'amd' -and $null -ne $data) { [pscustomobject]@{ Nome = ([string]$v.Name).Trim(); Data = [datetime]$data } }
        })
    if ($placas.Count -eq 0) { return (ConvertTo-AkariCheckResult -Id 'driver-gpu-antigo' -Status ok -Evidencia 'diag.driverGpuAntigo.semPlaca' -Dados @{ placas = 0 }) }
    $p = $placas | Sort-Object -Property Data | Select-Object -First 1
    $texto = Format-AkariDate -Date $p.Data -Format dataCompleta
    $dados = @{ data = $p.Data.ToString('yyyy-MM-dd') }
    if ($p.Data -ge $Contexto.Agora.AddMonths(-6)) { return (ConvertTo-AkariCheckResult -Id 'driver-gpu-antigo' -Status ok -Evidencia 'diag.driverGpuAntigo.ok' -Argumentos @($texto) -Agora $texto -Dados $dados) }
    $meses = [int][math]::Floor(($Contexto.Agora - $p.Data).TotalDays / 30.44)
    return (ConvertTo-AkariCheckResult -Id 'driver-gpu-antigo' -Status conferir -Evidencia 'diag.driverGpuAntigo.evidencia' -Argumentos @($p.Nome, $meses) -Agora $texto `
            -Esperado (Get-AkariText -Key 'diag.driverGpuAntigo.esperado') -Dados $dados)
}
