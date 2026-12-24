#Requires -Version 5.1
# Akari Optimizer v5 - tweak rede-tcp-ajustes (undo): each TCP/IP setting back to the value it had before
# the apply (saved state); without saved state, the Windows default.
. (Join-Path $PSScriptRoot '_akari.ps1')

$valores = [ordered]@{
    autotuninglevel = 'normal'; rss = 'enabled'; ecncapability = 'default'; rsc = 'enabled'
    heuristics = 'default'; timestamps = 'default'; icmpredirects = 'enabled'
}
$estado = Read-AkariState -Id 'rede-tcp-ajustes'
if ($null -eq $estado) { Write-Output '[AVISO] no saved values: using the Windows defaults' }
else {
    foreach ($k in @($valores.Keys)) {
        $v = [string]$estado.$k
        # Only a plain word reaches netsh
        if ($v -match '^[A-Za-z]+\z') { $valores[$k] = $v.ToLowerInvariant() }
    }
}
$netsh = Get-AkariSystemExe -Name 'netsh.exe'
$erros = 0
foreach ($k in @($valores.Keys)) {
    $p = @('int', 'tcp', 'set', 'global', ('{0}={1}' -f $k, $valores[$k]))
    if ($k -eq 'heuristics') { $p = @('int', 'tcp', 'set', 'heuristics', $valores[$k]) }
    if ($k -eq 'icmpredirects') { $p[1] = 'ip' }
    & $netsh @p 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) { Write-Output ('[OK] netsh {0}' -f ($p -join ' ')) }
    else { Write-Output ('[ERRO] netsh {0} (code {1})' -f ($p -join ' '), $LASTEXITCODE); $erros++ }
}
if ($erros -gt 0) { exit 1 }
Clear-AkariState -Id 'rede-tcp-ajustes'
exit 0
