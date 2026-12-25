Set-StrictMode -Version Latest
# Akari Optimizer v5 - check 'apps-inicializacao' (read-only, run by Diagnostico.ps1)

function Test-AkariAppsInicializacaoCheck {
    <#
    .SYNOPSIS
        More than 10 programs starting with Windows.
    .PARAMETER Contexto
        { SystemInfo; Tweaks; Profunda; Agora }.
    .OUTPUTS
        Result of ConvertTo-AkariCheckResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][hashtable]$Contexto)
    $null = $Contexto
    $base = 'Software\Microsoft\Windows\CurrentVersion'
    $aprovado = $base + '\Explorer\StartupApproved'
    $nomes = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $fontes = @(
        @{ Raiz = 'HKCU:\'; Chave = "$base\Run"; Aprovado = "$aprovado\Run" }
        @{ Raiz = 'HKLM:\'; Chave = "$base\Run"; Aprovado = "$aprovado\Run" }
        @{ Raiz = 'HKLM:\'; Chave = 'Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Aprovado = "$aprovado\Run32" }
    )
    foreach ($f in $fontes) {
        foreach ($n in @(Get-AkariInternalStartupName -Path ($f.Raiz + $f.Chave) -ApprovedPath ($f.Raiz + $f.Aprovado))) { [void]$nomes.Add($n) }
    }
    # Startup folders: Win32_StartupCommand gives the name of the shortcut
    foreach ($s in @(Get-AkariInternalCimData -ClassName Win32_StartupCommand)) {
        if ([string](Get-AkariInternalValue -InputObject $s -Name 'Location') -notmatch 'Startup$') { continue }
        $n = [string](Get-AkariInternalValue -InputObject $s -Name 'Name')
        if ($n -and -not (Test-AkariInternalStartupOff -Name ($n + '.lnk') -Path @("HKCU:\$aprovado\StartupFolder", "HKLM:\$aprovado\StartupFolder"))) { [void]$nomes.Add($n) }
    }
    $qtd = $nomes.Count
    $dados = @{ quantidade = $qtd; nomes = [string[]]@($nomes | Sort-Object) }
    $agora = Get-AkariText -Key 'diag.appsInicializacao.apps' -Count $qtd
    if ($qtd -le 10) { return (ConvertTo-AkariCheckResult -Id 'apps-inicializacao' -Status ok -Evidencia 'diag.appsInicializacao.ok' -Contagem $qtd -Agora $agora -Dados $dados) }
    return (ConvertTo-AkariCheckResult -Id 'apps-inicializacao' -Status conferir -Evidencia 'diag.appsInicializacao.evidencia' -Argumentos @($qtd) -Agora $agora `
            -Esperado (Get-AkariText -Key 'diag.appsInicializacao.esperado' -Arguments @(10)) -Dados $dados)
}
