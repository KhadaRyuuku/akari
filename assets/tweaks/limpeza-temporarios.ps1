#Requires -Version 5.1
# Akari Optimizer v5 - tweak limpeza-temporarios (apply, not reversible). Origin: _scripts/limpeza.ps1 (V2).
# Deletes only what Windows recreates by itself: user and Windows temp files older than 2 days
# (an installer in progress is kept), the Explorer thumbnail cache and the DNS cache.
# NOT deleted on purpose: Prefetch (boot and apps would be slower for days), shader cache
# (recompilation stutter), SoftwareDistribution (own script), Recycle Bin (user files).
param([int]$DiasMinimos = 2)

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

function Clear-AkariOldFile {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Caminho, [Parameter(Mandatory)][string]$Rotulo, [Parameter(Mandatory)][int]$Dias)
    if (-not (Test-Path -LiteralPath $Caminho -PathType Container)) { Write-Output ('[--] {0} (does not exist)' -f $Rotulo); return }
    $estado = @{ Bytes = 0; EmUso = 0; Links = 0 }
    Clear-AkariTree -Pasta $Caminho -Limite ((Get-Date).AddDays(-$Dias)) -Estado $estado
    Write-Output ('[OK] {0}: {1:N1} MB deleted, {2} in use kept, {3} link(s) not followed (only items older than {4} days)' -f $Rotulo, ($estado.Bytes / 1MB), $estado.EmUso, $estado.Links, $Dias)
}

$antes = [math]::Round((Get-PSDrive -Name C -ErrorAction SilentlyContinue).Free / 1GB, 2)
Clear-AkariOldFile -Caminho $env:TEMP -Rotulo 'user temp files' -Dias $DiasMinimos
Clear-AkariOldFile -Caminho (Join-Path ([Environment]::GetFolderPath('Windows')) 'Temp') -Rotulo 'Windows temp files' -Dias $DiasMinimos
$thumb = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer'
if (Test-Path -LiteralPath $thumb) {
    Get-ChildItem -LiteralPath $thumb -Filter 'thumbcache_*.db' -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Write-Output '[OK] Explorer thumbnail cache'
}
& (Join-Path ([Environment]::SystemDirectory) 'ipconfig.exe') /flushdns 2>&1 | Out-Null
Write-Output '[OK] DNS cache'
$depois = [math]::Round((Get-PSDrive -Name C -ErrorAction SilentlyContinue).Free / 1GB, 2)
Write-Output ('[i] free space on C: {0} GB -> {1} GB' -f $antes, $depois)
exit 0
