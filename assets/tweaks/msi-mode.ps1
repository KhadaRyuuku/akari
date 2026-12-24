#Requires -Version 5.1
# Akari Optimizer v5 - tweak msi-mode (apply). Origin: _scripts/msi-mode.ps1 (V2).
# Message Signaled Interrupts on Display and USB controllers.
# Safety locks: (1) only Display and USB classes, NEVER storage, network or audio;
# (2) only devices whose driver already declares MessageSignaledInterruptProperties;
# (3) the ORIGINAL value of each key (absent/0/1) is saved in the state BEFORE the change, plus an
#     extra .reg export named by a hash of the InstanceId (backup failed = device skipped).
# Recovery if a device stops working: Safe Mode and undo this tweak.
. (Join-Path $PSScriptRoot '_akari.ps1')

$enumBase = 'HKLM:\SYSTEM\CurrentControlSet\Enum'
$backup = Join-Path (Split-Path -Parent (Get-AkariStatePath -Id 'msi-mode')) 'msi-mode'
$reg = Get-AkariSystemExe -Name 'reg.exe'
$sha = [System.Security.Cryptography.SHA256]::Create()

$mudar = @()
foreach ($classe in @('Display', 'USB')) {
    foreach ($d in @(Get-PnpDevice -Class $classe -Status OK -ErrorAction SilentlyContinue | Sort-Object -Property InstanceId)) {
        $nome = $d.FriendlyName
        if (-not $nome) { $nome = $d.Name }
        if ($nome -match 'Hub Raiz|Root Hub|Generic USB Hub|Composite|Dispositivo USB Composto') { continue }
        $p = Join-Path (Join-Path $enumBase $d.InstanceId) 'Device Parameters\Interrupt Management\MessageSignaledInterruptProperties'
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $atual = Get-AkariRegValue -Path $p -Name 'MSISupported'
        if ($atual -eq 1) { Write-Output ('[--] {0}: already MSI' -f ($nome -replace '[^\x20-\x7E]', '?')); continue }
        $mudar += [pscustomobject]@{ Nome = ($nome -replace '[^\x20-\x7E]', '?'); Caminho = $p; Classe = $classe; InstanceId = $d.InstanceId; Atual = $atual }
    }
}

$registro = @()
$estado = Read-AkariState -Id 'msi-mode'
if ($null -ne $estado) { $registro = @($estado | Where-Object { $null -ne $_ -and $_.Caminho }) }
$erros = 0
if ($mudar.Count -gt 0 -and -not (Test-Path -LiteralPath $backup)) { New-Item -ItemType Directory -Path $backup -Force | Out-Null }
foreach ($a in $mudar) {
    $hash = (($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($a.InstanceId)) | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0, 16)
    $arquivo = Join-Path $backup ('{0}_{1}.reg' -f $a.Classe, $hash)
    & $reg export ($a.Caminho -replace '^HKLM:\\', 'HKLM\') $arquivo /y 2>&1 | Out-Null
    if (-not (Test-Path -LiteralPath $arquivo)) { Write-Output ('[ERRO] {0}: backup failed, device SKIPPED for safety' -f $a.Nome); $erros++; continue }
    # The original value is kept once per key: re-applying never overwrites it
    if (-not ($registro | Where-Object { $_.Caminho -eq $a.Caminho })) {
        $registro += [pscustomobject]@{ Caminho = $a.Caminho; Existia = ($null -ne $a.Atual); Valor = $a.Atual; Arquivo = $arquivo }
    }
    Set-ItemProperty -LiteralPath $a.Caminho -Name 'MSISupported' -Value 1 -Type DWord -Force
    if ((Get-AkariRegValue -Path $a.Caminho -Name 'MSISupported') -eq 1) { Write-Output ('[OK] {0}: MSI on' -f $a.Nome) }
    else { Write-Output ('[ERRO] {0}: value did not read back' -f $a.Nome); $erros++ }
}
# Empty state = nothing to change (modern GPUs and many xHCI already ship in MSI)
Save-AkariState -Id 'msi-mode' -InputObject @($registro)
if ($mudar.Count -eq 0) { Write-Output '[i] nothing to change: every Display/USB device that supports MSI is already in MSI'; exit 0 }
Write-Output '[i] takes effect after restart; measure with LatencyMon (max interrupt latency) before and after'
if ($erros -gt 0) { exit 1 }
exit 3010
