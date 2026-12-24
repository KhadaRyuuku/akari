#Requires -Version 5.1
# Akari Optimizer v5 - tweak nagle-off (undo): the values each interface had before the apply (saved state:
# absent -> removed, otherwise written back). Without state, the three values are removed from every
# interface (Windows default).
. (Join-Path $PSScriptRoot '_akari.ps1')

$registro = @(@(Read-AkariState -Id 'nagle-off') | Where-Object { $null -ne $_ -and $_.Caminho })
$n = 0
if ($registro.Count -gt 0) {
    foreach ($r in $registro) {
        if (-not (Test-Path -LiteralPath $r.Caminho)) { continue }
        if ($null -eq $r.Valor) { Remove-ItemProperty -LiteralPath $r.Caminho -Name $r.Nome -Force -ErrorAction SilentlyContinue }
        else { Set-ItemProperty -LiteralPath $r.Caminho -Name $r.Nome -Value ([int64]$r.Valor) -Type DWord -Force }
        $n++
    }
    Clear-AkariState -Id 'nagle-off'
    Write-Output ('[OK] {0} value(s) back to what they were before the apply' -f $n)
    exit 3010
}
$base = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
foreach ($k in @(Get-AkariRegSubKeyName -Path $base)) {
    $p = $base + '\' + $k
    foreach ($v in @('TcpAckFrequency', 'TCPNoDelay', 'TcpDelAckTicks')) {
        if ($null -ne (Get-AkariRegValue -Path $p -Name $v)) {
            Remove-ItemProperty -LiteralPath $p -Name $v -Force
            $n++
        }
    }
}
if ($n -gt 0) { Write-Output ('[OK] {0} value(s) removed: Nagle back to the default' -f $n); exit 3010 }
Write-Output '[--] nothing to remove'
exit 0
