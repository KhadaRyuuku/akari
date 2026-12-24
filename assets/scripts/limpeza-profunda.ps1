#Requires -Version 5.1
# Akari Optimizer v5 - deep cleanup. Origin: CMD Executaveis/03_Limpeza_Profunda.bat (non-interactive port:
# the choice prompts became switches, all off by default).
# ALL temp files (not only old ones), Windows Update download cache, Delivery Optimization cache, error
# reports and memory dumps (minidumps and MEMORY.DMP: blue screens can no longer be analyzed), DNS cache
# and Disk Cleanup (profile 777, removed at the end). Prefetch and old driver packages are NOT deleted.
#   -EsvaziarLixeira  also empties the Recycle Bin (user files: not reversible)
#   -ComShader        also clears the shader cache (only after a driver change)
#   -WinSxS Segura|ResetBase  DISM StartComponentCleanup (ResetBase: installed updates can no longer be removed)
param(
    [switch]$EsvaziarLixeira,
    [switch]$ComShader,
    [ValidateSet('Nao', 'Segura', 'ResetBase')]
    [string]$WinSxS = 'Nao'
)

$sys32 = [Environment]::SystemDirectory

function Clear-AkariTree {
    # Deletes files older than $Limite and the folders left empty that are older than $Limite.
    # Junctions and symbolic links are NEVER followed nor deleted: they can point outside the folder.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Pasta, [Parameter(Mandatory)][datetime]$Limite, [Parameter(Mandatory)][hashtable]$Estado)
    foreach ($i in @(Get-ChildItem -LiteralPath $Pasta -Force -ErrorAction SilentlyContinue)) {
        if ($i.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { $Estado.Links++; continue }
        if ($i.PSIsContainer) {
            $antes = $i.LastWriteTime
            Clear-AkariTree -Pasta $i.FullName -Limite $Limite -Estado $Estado
            if ($antes -lt $Limite -and @(Get-ChildItem -LiteralPath $i.FullName -Force -ErrorAction SilentlyContinue).Count -eq 0) {
                Remove-Item -LiteralPath $i.FullName -Force -ErrorAction SilentlyContinue
            }
        } elseif ($i.LastWriteTime -lt $Limite) {
            try {
                $tam = $i.Length
                Remove-Item -LiteralPath $i.FullName -Force -ErrorAction Stop
                $Estado.Bytes += $tam
            } catch {
                $Estado.EmUso++
            }
        }
    }
}

function Clear-AkariFolderContent {
    # Everything inside the folder (no age filter), without following junctions or symbolic links
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Caminho)
    if (Test-Path -LiteralPath $Caminho -PathType Container) { Clear-AkariTree -Pasta $Caminho -Limite (Get-Date) -Estado @{ Bytes = 0; EmUso = 0; Links = 0 } }
}

Write-Output '[1/8] user and system temp files'
Clear-AkariFolderContent -Caminho $env:TEMP
Clear-AkariFolderContent -Caminho (Join-Path ([Environment]::GetFolderPath('Windows')) 'Temp')

Write-Output '[2/8] Windows Update download cache'
# Only the services that were running are started again (their previous state is kept)
$rodando = @(Get-Service -Name wuauserv, bits -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Running' } | ForEach-Object { $_.Name })
Stop-Service -Name wuauserv -Force -ErrorAction SilentlyContinue
Stop-Service -Name bits -Force -ErrorAction SilentlyContinue
Clear-AkariFolderContent -Caminho (Join-Path ([Environment]::GetFolderPath('Windows')) 'SoftwareDistribution\Download')
foreach ($s in @('bits', 'wuauserv')) { if ($rodando -contains $s) { Start-Service -Name $s -ErrorAction SilentlyContinue } }

Write-Output '[3/8] Delivery Optimization cache'
if (Get-Command -Name Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) {
    & (Get-Command -Name Delete-DeliveryOptimizationCache) -Force -ErrorAction SilentlyContinue
}

Write-Output '[4/8] error reports (WER) and old dumps'
Clear-AkariFolderContent -Caminho (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Microsoft\Windows\WER\ReportArchive')
Clear-AkariFolderContent -Caminho (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Microsoft\Windows\WER\ReportQueue')
Clear-AkariFolderContent -Caminho (Join-Path $env:LOCALAPPDATA 'CrashDumps')
Get-ChildItem -LiteralPath (Join-Path ([Environment]::GetFolderPath('Windows')) 'Minidump') -Filter '*.dmp' -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath (Join-Path ([Environment]::GetFolderPath('Windows')) 'MEMORY.DMP') -Force -ErrorAction SilentlyContinue

Write-Output '[5/8] DNS cache'
& (Join-Path $sys32 'ipconfig.exe') /flushdns 2>&1 | Out-Null

Write-Output '[6/8] Recycle Bin'
if ($EsvaziarLixeira) { Clear-RecycleBin -Force -ErrorAction SilentlyContinue; Write-Output '[OK] Recycle Bin emptied' }
else { Write-Output '[--] Recycle Bin kept (user files; use -EsvaziarLixeira)' }

# Device Driver Packages is NOT selected: it removes the old drivers used by driver rollback
Write-Output '[7/8] automatic Disk Cleanup (safe categories, profile 777; Downloads and old driver packages are NEVER selected)'
$vc = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
$marcadas = @()
foreach ($c in @('Active Setup Temp Folders', 'Delivery Optimization Files', 'Downloaded Program Files',
        'Internet Cache Files', 'Old ChkDsk Files', 'Setup Log Files', 'System error memory dump files', 'System error minidump files',
        'Temporary Files', 'Temporary Setup Files', 'Thumbnail Cache', 'Update Cleanup', 'Windows Error Reporting Files', 'Windows Upgrade Log Files')) {
    $k = Join-Path $vc $c
    if (Test-Path -LiteralPath $k) { Set-ItemProperty -LiteralPath $k -Name 'StateFlags0777' -Value 2 -Type DWord -Force -ErrorAction SilentlyContinue; $marcadas += $k }
}
$p = Start-Process -FilePath (Join-Path $sys32 'cleanmgr.exe') -ArgumentList '/sagerun:777' -PassThru
if (-not $p.WaitForExit(3600000)) { Write-Output '[AVISO] Disk Cleanup still running after 60 min' }
# The profile 777 is removed again: nothing of this cleanup stays in the registry
foreach ($k in $marcadas) { Remove-ItemProperty -LiteralPath $k -Name 'StateFlags0777' -ErrorAction SilentlyContinue }

Write-Output '[8/8] shader cache and WinSxS'
if ($ComShader) {
    foreach ($s in @('D3DSCache', 'NVIDIA\DXCache', 'NVIDIA\GLCache', 'AMD\DxCache', 'AMD\DxcCache', 'AMD\VkCache', 'AMD\GLCache')) {
        Clear-AkariFolderContent -Caminho (Join-Path $env:LOCALAPPDATA $s)
    }
    Clear-AkariFolderContent -Caminho (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'NVIDIA Corporation\NV_Cache')
    Write-Output '[OK] shader cache cleared (the first matches may stutter while shaders recompile)'
} else { Write-Output '[--] shader cache kept (use -ComShader only after a driver change)' }
$rc = 0
if ($WinSxS -ne 'Nao') {
    $argumentos = @('/Online', '/Cleanup-Image', '/StartComponentCleanup')
    if ($WinSxS -eq 'ResetBase') { $argumentos += '/ResetBase' }
    & (Join-Path $sys32 'Dism.exe') @argumentos 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) { Write-Output '[OK] WinSxS cleaned' } else { Write-Output ('[AVISO] DISM returned code {0}' -f $LASTEXITCODE); $rc = 1 }
} else { Write-Output '[--] WinSxS not cleaned' }
Write-Output '[i] restart the PC to free files that were in use'
exit $rc
