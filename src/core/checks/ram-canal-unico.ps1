Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'ram-canal-unico' (read-only, run by Diagnostico.ps1)

function Test-AkariRamCanalUnicoCheck {
    <#
    .SYNOPSIS
        One module, or every module in the same channel.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $pentes = @(Get-AkariInternalCimData -ClassName Win32_PhysicalMemory)
    if ($pentes.Count -eq 0) { return (ConvertTo-AkariInternalUnavailable -Id 'ram-canal-unico' -Motivo ausente) }
    $slots = 0
    foreach ($a in @(Get-AkariInternalCimData -ClassName Win32_PhysicalMemoryArray)) {
        $uso = Get-AkariInternalValue -InputObject $a -Name 'Use'
        if ($null -eq $uso -or [int]$uso -eq 3) { $slots += [int](Get-AkariInternalValue -InputObject $a -Name 'MemoryDevices') }
    }
    # Channel read from the slot name: 'ChannelA-DIMM0', 'Controller1-ChannelA', 'DIMM_A2', 'P0 CHANNEL B'
    $canais = @(foreach ($p in $pentes) {
            $nome = '{0} {1}' -f (Get-AkariInternalValue -InputObject $p -Name 'DeviceLocator'), (Get-AkariInternalValue -InputObject $p -Name 'BankLabel')
            $ctl = ''
            if ($nome -match '(?i)controller\s*(\d)') { $ctl = $Matches[1] }
            if ($nome -match '(?i)channel\s*([A-H])') { $ctl + $Matches[1].ToUpperInvariant() }
            elseif ($nome -match '(?i)DIMM[_ ]?([A-H])\d?\b') { $ctl + $Matches[1].ToUpperInvariant() }
        })
    $unicos = @($canais | Sort-Object -Unique)
    $dados = @{ pentes = $pentes.Count; slots = $slots; canais = [string[]]$unicos }
    $agora = Get-AkariText -Key 'diag.ramCanalUnico.pentes' -Count $pentes.Count
    $esperado = Get-AkariText -Key 'diag.ramCanalUnico.esperado'
    if ($pentes.Count -eq 1 -and $slots -eq 1) {
        return (ConvertTo-AkariCheckResult -Id 'ram-canal-unico' -Status ok -Confianca provavel -Evidencia 'diag.ramCanalUnico.umSlot' -Agora $agora -Dados $dados)
    }
    if ($pentes.Count -eq 1) {
        return (ConvertTo-AkariCheckResult -Id 'ram-canal-unico' -Status conferir -Confianca provavel -Evidencia 'diag.ramCanalUnico.evidencia' -Agora $agora -Esperado $esperado -Dados $dados)
    }
    if ($canais.Count -eq $pentes.Count -and $unicos.Count -eq 1) {
        return (ConvertTo-AkariCheckResult -Id 'ram-canal-unico' -Status conferir -Confianca provavel -Evidencia 'diag.ramCanalUnico.mesmoCanal' -Argumentos @($pentes.Count) -Agora $agora -Esperado $esperado -Dados $dados)
    }
    return (ConvertTo-AkariCheckResult -Id 'ram-canal-unico' -Status ok -Confianca provavel -Evidencia 'diag.ramCanalUnico.ok' -Argumentos @($pentes.Count) -Agora $agora -Dados $dados)
}
