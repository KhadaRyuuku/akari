Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'ram-xmp' (read-only, run by Diagnostico.ps1)

function Test-AkariRamXmpCheck {
    <#
    .SYNOPSIS
        RAM running below the speed printed by its maker (XMP/EXPO off).
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $pentes = @(Get-AkariInternalCimData -ClassName Win32_PhysicalMemory)
    $lidos = @(foreach ($p in $pentes) {
            $v = Get-AkariInternalRamSpeed -Module $p
            if ($v.Configurado -gt 0 -and $v.Nominal -gt 0) { $v }
        })
    if ($lidos.Count -eq 0) { return (ConvertTo-AkariInternalUnavailable -Id 'ram-xmp' -Motivo ausente) }
    $cfg = ($lidos | Measure-Object -Property Configurado -Minimum).Minimum
    # The slowest module sets the speed of all of them
    $nom = ($lidos | Measure-Object -Property Nominal -Minimum).Minimum
    $dados = @{ configurado = [int]$cfg; nominal = [int]$nom; pentes = $pentes.Count }
    $agora = '{0} MT/s' -f [int]$cfg
    # 1% of tolerance: 3199 and 3200 are the same module
    if ($cfg -ge $nom * 0.99) { return (ConvertTo-AkariCheckResult -Id 'ram-xmp' -Status ok -Confianca provavel -Evidencia 'diag.ramXmp.ok' -Argumentos @($agora) -Agora $agora -Dados $dados) }
    $esperado = '{0} MT/s' -f [int]$nom
    $notebook = [bool](Get-AkariInternalValue -InputObject $Contexto.SystemInfo -Name 'Notebook')
    if ($notebook) {
        return (ConvertTo-AkariCheckResult -Id 'ram-xmp' -Status conferir -Confianca provavel -Evidencia 'diag.ramXmp.notebook' -Resolver 'diag.ramXmp.resolverNotebook' -Argumentos @($agora, $esperado) -Agora $agora -Esperado $esperado -Dados $dados)
    }
    return (ConvertTo-AkariCheckResult -Id 'ram-xmp' -Status atencao -Confianca provavel -Evidencia 'diag.ramXmp.evidencia' -Argumentos @($agora, $esperado) -Agora $agora -Esperado $esperado -Dados $dados)
}
