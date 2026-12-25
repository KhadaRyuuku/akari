Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'disco-saude' (read-only, run by Diagnostico.ps1)

function Test-AkariDiscoSaudeCheck {
    <#
    .SYNOPSIS
        Health the disks report (HealthStatus); wear and temperature in the deep reading.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $discos = @(Get-AkariInternalCimData -ClassName MSFT_PhysicalDisk -Namespace 'root\Microsoft\Windows\Storage')
    if ($discos.Count -eq 0) { return (ConvertTo-AkariInternalUnavailable -Id 'disco-saude' -Motivo ausente) }
    # HealthStatus: 0 healthy, 1 warning, 2 unhealthy, 5 unknown (many USB boxes)
    $lidos = @($discos | Where-Object { $null -ne (Get-AkariInternalValue -InputObject $_ -Name 'HealthStatus') -and [int]$_.HealthStatus -ne 5 })
    if ($lidos.Count -eq 0) { return (ConvertTo-AkariInternalUnavailable -Id 'disco-saude' -Motivo ausente) }
    $ruins = @($lidos | Where-Object { [int]$_.HealthStatus -ne 0 })
    $dados = @{ discos = $lidos.Count; ruins = $ruins.Count }
    if ($ruins.Count -gt 0) {
        $nome = ([string](Get-AkariInternalValue -InputObject $ruins[0] -Name 'FriendlyName')).Trim()
        $chave = 'diag.discoSaude.aviso'
        if ([int]$ruins[0].HealthStatus -eq 2) { $chave = 'diag.discoSaude.ruim' }
        return (ConvertTo-AkariCheckResult -Id 'disco-saude' -Status atencao -Evidencia 'diag.discoSaude.evidencia' -Argumentos @($nome) `
                -Agora (Get-AkariText -Key $chave) -Esperado (Get-AkariText -Key 'diag.discoSaude.saudavel') -Dados $dados)
    }
    $leuContador = $false
    if ($Contexto.Profunda) {
        $pior = 0
        $quente = 0
        foreach ($c in @(Get-AkariInternalDiskCounter)) {
            $w = Get-AkariInternalValue -InputObject $c -Name 'Wear'
            $t = Get-AkariInternalValue -InputObject $c -Name 'Temperature'
            if ($null -ne $w -or $null -ne $t) { $leuContador = $true }
            if ($null -ne $w -and [int]$w -gt $pior) { $pior = [int]$w }
            if ($null -ne $t -and [int]$t -gt $quente) { $quente = [int]$t }
        }
        $dados.desgaste = $pior
        $dados.temperatura = $quente
        if ($pior -ge 80) {
            return (ConvertTo-AkariCheckResult -Id 'disco-saude' -Status atencao -Profundo -Evidencia 'diag.discoSaude.desgaste' -Argumentos @($pior) -Agora ('{0}%' -f $pior) `
                    -Esperado (Get-AkariText -Key 'diag.valor.abaixoPct' -Arguments @(80)) -Dados $dados)
        }
        if ($quente -ge 70) {
            return (ConvertTo-AkariCheckResult -Id 'disco-saude' -Status conferir -Profundo -Resolver 'diag.discoSaude.resolverTemperatura' -Evidencia 'diag.discoSaude.temperatura' -Argumentos @($quente) -Agora ('{0} {1}C' -f $quente, [char]0xB0) `
                    -Esperado ('< 70 {0}C' -f [char]0xB0) -Dados $dados)
        }
    }
    return (ConvertTo-AkariCheckResult -Id 'disco-saude' -Status ok -Profundo:$leuContador -Evidencia 'diag.discoSaude.ok' -Contagem $lidos.Count -Agora (Get-AkariText -Key 'diag.discoSaude.saudavel') -Dados $dados)
}
