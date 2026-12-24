#Requires -Version 5.1
# Akari Optimizer v5 - removes ghost (not present) devices. Origin: CMD Executaveis/09_Dispositivos_Fantasmas_Remover.ps1.
# Entries of mice, keyboards, pen drives, headsets, hubs and cameras that were connected once and are
# still registered. They do not cost FPS, but keep old filter drivers around. If the device is connected
# again, Windows reinstalls it (its driver settings go back to the default).
# Classes: USB, HIDClass, Mouse, Keyboard, Image, Camera, WPD. Bluetooth is left out on purpose
# (removing a paired device that is only switched off loses the pairing), and so is any BTHENUM/BTHLE
# device of the other classes. Needs Windows 10 2004+ (pnputil /remove-device). The confirmation is
# the app's confirmation before running this script.
$classes = @('USB', 'HIDClass', 'Mouse', 'Keyboard', 'Image', 'Camera', 'WPD')
$fantasmas = @(Get-PnpDevice -ErrorAction SilentlyContinue |
        Where-Object { -not $_.Present -and $classes -contains $_.Class -and $_.InstanceId -notmatch '^(BTHENUM|BTHLE|BTHLEDEVICE|BTH)\\' } |
        Sort-Object -Property Class, FriendlyName)
if ($fantasmas.Count -eq 0) { Write-Output '[--] no ghost device in these classes'; exit 0 }

Write-Output ('[i] {0} ghost device(s) will be removed:' -f $fantasmas.Count)
foreach ($g in $fantasmas) { Write-Output ('    {0} | {1} | {2}' -f $g.Class, ($g.FriendlyName -replace '[^\x20-\x7E]', '?'), $g.InstanceId) }

$pnputil = Join-Path ([Environment]::SystemDirectory) 'pnputil.exe'
$erros = 0
foreach ($g in $fantasmas) {
    & $pnputil /remove-device $g.InstanceId 2>&1 | Out-Null
    $nome = ($g.FriendlyName -replace '[^\x20-\x7E]', '?')
    if ($LASTEXITCODE -eq 0) { Write-Output ('[OK] removed: {0} ({1})' -f $nome, $g.Class) }
    else { Write-Output ('[ERRO] {0}: pnputil code {1}' -f $nome, $LASTEXITCODE); $erros++ }
}
Write-Output '[i] restart the PC'
if ($erros -gt 0) { exit 1 }
exit 0
