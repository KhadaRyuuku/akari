Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'tweaks-desfeitos' (read-only, run by Diagnostico.ps1)

function Test-AkariTweaksDesfeitosCheck {
    <#
    .SYNOPSIS
        Tweaks applied by Akari that Windows changed back (history x current state).
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $ultimo = @{}
    $ordem = @{}
    $n = 0
    foreach ($e in @(Get-AkariHistory)) {
        foreach ($i in @(Get-AkariInternalMemberList -Object $e -Name 'itens')) {
            if ($null -ne $i -and [string]$i.status -eq 'ok') { $ultimo[[string]$i.id] = [string]$e.acao; $n++; $ordem[[string]$i.id] = $n }
        }
    }
    $aplicados = @($Contexto.Tweaks | Where-Object { $null -ne $_ -and $_.reversivel -and $ultimo.ContainsKey([string]$_.id) -and $ultimo[[string]$_.id] -eq 'aplicar' })
    if ($aplicados.Count -eq 0) { return (ConvertTo-AkariCheckResult -Id 'tweaks-desfeitos' -Status ok -Evidencia 'diag.tweaksDesfeitos.semAplicados' -Dados @{ aplicados = 0 }) }
    # Two tweaks can write the same value: it belongs to the last one applied, and the other one is
    # not undone (applying it again would undo the last one)
    $dono = @{}
    foreach ($t in @($aplicados | Sort-Object -Property { $ordem[[string]$_.id] })) {
        foreach ($v in @(Get-AkariInternalTweakEntry -Tweak $t)) { $dono[$v] = [string]$t.id }
    }
    $desfeitos = @(foreach ($s in @(Get-AkariTweakState -Tweak $aplicados)) {
            if ($s.Estado -notin 'nao-aplicado', 'parcial') { continue }
            $t = @($aplicados | Where-Object { [string]$_.id -eq $s.Id })[0]
            $valores = @(Get-AkariInternalTweakEntry -Tweak $t)
            $meus = @($valores | Where-Object { $dono[$_] -eq [string]$t.id })
            if ([string]$t.tipo -eq 'registry') {
                # 'parcial' is only certain here, where every value was written and read back
                $fora = @($t.registry | Where-Object { $meus -contains ('{0}|{1}' -f $_.path, $_.name).ToLowerInvariant() -and -not (Test-AkariInternalEntryMatch -Entry $_) })
                if ($fora.Count -gt 0) { [string]$s.Id }
            } elseif ($s.Estado -eq 'nao-aplicado' -and ($valores.Count -eq 0 -or $meus.Count -gt 0)) { [string]$s.Id }
        })
    $dados = @{ aplicados = $aplicados.Count; desfeitos = $desfeitos.Count }
    if ($desfeitos.Count -eq 0) { return (ConvertTo-AkariCheckResult -Id 'tweaks-desfeitos' -Status ok -Evidencia 'diag.tweaksDesfeitos.ok' -Contagem $aplicados.Count -Dados $dados) }
    return (ConvertTo-AkariCheckResult -Id 'tweaks-desfeitos' -Status conferir -Evidencia 'diag.tweaksDesfeitos.evidencia' -Contagem $desfeitos.Count -Argumentos @($desfeitos.Count, $aplicados.Count) `
            -Agora (Get-AkariText -Key 'diag.tweaksDesfeitos.agora' -Arguments @(($aplicados.Count - $desfeitos.Count), $aplicados.Count)) `
            -Esperado (Get-AkariText -Key 'diag.tweaksDesfeitos.agora' -Arguments @($aplicados.Count, $aplicados.Count)) -Dados $dados -Tweaks $desfeitos)
}
