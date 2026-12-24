#Requires -Version 5.1
# Akari Optimizer v5 - maintenance and repair. Origin: _scripts/manutencao.ps1 (V2). Non-interactive.
#   -Acao Integridade    DISM ScanHealth + RestoreHealth + SFC (15-40 min)
#   -Acao WindowsUpdate  stops the services in the right order and RENAMES the caches (.old)
#   -Acao ShaderCache    clears the shader cache (only after a driver change)
#   -Acao OneDriveOff    removes OneDrive from startup (OneDrive stays installed)
#   -Acao OneDriveDel    uninstalls OneDrive (destructive; refuses when user folders are redirected into OneDrive, unless -Forcar)
param(
    [ValidateSet('Integridade', 'WindowsUpdate', 'ShaderCache', 'OneDriveOff', 'OneDriveDel')]
    [string]$Acao = 'Integridade',
    [switch]$Forcar
)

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

$sys32 = [Environment]::SystemDirectory

switch ($Acao) {
    'Integridade' {
        Write-Output '[i] order: ScanHealth -> RestoreHealth -> SFC. It can take 15-40 min.'
        $dism = Join-Path $sys32 'Dism.exe'
        & $dism /Online /Cleanup-Image /ScanHealth 2>&1 | Out-Null
        Write-Output ('[i] DISM ScanHealth code {0}' -f $LASTEXITCODE)
        & $dism /Online /Cleanup-Image /RestoreHealth 2>&1 | Out-Null
        $rcDism = $LASTEXITCODE
        if ($rcDism -eq 0) { Write-Output '[OK] DISM RestoreHealth finished' }
        else {
            Write-Output ('[ERRO] DISM RestoreHealth code {0}' -f $rcDism)
            Write-Output '[AVISO] common causes: no internet, Windows Update disabled, or a modified ISO (no repair there)'
        }
        & (Join-Path $sys32 'sfc.exe') /scannow 2>&1 | Out-Null
        Write-Output ('[i] SFC code {0}' -f $LASTEXITCODE)
        Write-Output '[i] if SFC repaired something, restart and run it again until no violation is found'
        Write-Output '[i] detailed log: C:\Windows\Logs\CBS\CBS.log'
        if ($rcDism -ne 0) { exit 1 }
        exit 0
    }
    'WindowsUpdate' {
        Write-Output '[i] renames the caches (does not delete them); Windows recreates them'
        # Stopping only wuauserv leaves files in use and corrupts the cache: bits and cryptsvc too
        foreach ($s in @('wuauserv', 'bits', 'cryptsvc', 'msiserver', 'usosvc')) { Stop-Service -Name $s -Force -ErrorAction SilentlyContinue }
        Write-Output '[OK] services stopped in the right order'
        $erros = 0
        foreach ($par in @(@((Join-Path ([Environment]::GetFolderPath('Windows')) 'SoftwareDistribution'), 'SoftwareDistribution'), @((Join-Path $sys32 'catroot2'), 'catroot2'))) {
            $velho = $par[0] + '.old'
            if (Test-Path -LiteralPath $velho) { Remove-Item -LiteralPath $velho -Recurse -Force -ErrorAction SilentlyContinue }
            if (Test-Path -LiteralPath $par[0]) {
                Rename-Item -LiteralPath $par[0] -NewName ($par[1] + '.old') -Force -ErrorAction SilentlyContinue
                if (Test-Path -LiteralPath $velho) { Write-Output ('[OK] {0} renamed to .old' -f $par[1]) }
                else { Write-Output ('[AVISO] {0} in use: could not rename' -f $par[1]); $erros++ }
            }
        }
        foreach ($s in @('cryptsvc', 'bits', 'wuauserv', 'msiserver', 'usosvc')) { Start-Service -Name $s -ErrorAction SilentlyContinue }
        Write-Output '[OK] services started again'
        & (Join-Path $sys32 'UsoClient.exe') StartScan 2>&1 | Out-Null
        Write-Output '[OK] new update scan requested'
        Write-Output '[i] the old folders stay as .old: delete them once Windows Update works again'
        if ($erros -gt 0) { exit 1 }
        exit 0
    }
    'ShaderCache' {
        Write-Output '[i] use ONLY after changing the driver or on new stutter, not as a routine'
        Write-Output '[i] the first minutes of each game will stutter MORE until the shaders recompile'
        # Guard: clears again only if the video driver changed since the last cleanup (or -Forcar)
        $estadoDir = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Akari\estado'
        $estado = Join-Path $estadoDir 'shadercache.json'
        $drv = (@(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { '{0}={1}' -f $_.Name, $_.DriverVersion }) | Sort-Object) -join ';'
        $ultimo = $null
        if (Test-Path -LiteralPath $estado) {
            try { $ultimo = [System.IO.File]::ReadAllText($estado, [System.Text.Encoding]::UTF8) | ConvertFrom-Json } catch { $ultimo = $null }
        }
        if ($ultimo -and $ultimo.Drivers -eq $drv -and -not $Forcar) {
            Write-Output ('[--] same video driver as the last cleanup ({0}): nothing to do' -f $ultimo.Data)
            exit 0
        }
        if (-not (Test-Path -LiteralPath $estadoDir)) { New-Item -ItemType Directory -Path $estadoDir -Force | Out-Null }
        $json = ConvertTo-Json -InputObject ([pscustomobject]@{ Drivers = $drv; Data = (Get-Date).ToString('o') })
        [System.IO.File]::WriteAllText($estado, $json, (New-Object System.Text.UTF8Encoding($false)))
        $alvos = @(
            @((Join-Path $env:LOCALAPPDATA 'D3DSCache'), 'DirectX cache'),
            @((Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache'), 'NVIDIA DXCache'),
            @((Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache'), 'NVIDIA GLCache'),
            @((Join-Path $env:LOCALAPPDATA 'NVIDIA Corporation\NV_Cache'), 'NVIDIA NV_Cache (user)'),
            @((Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'NVIDIA Corporation\NV_Cache'), 'NVIDIA NV_Cache (system)'),
            @((Join-Path $env:LOCALAPPDATA 'AMD\DxCache'), 'AMD DxCache'),
            @((Join-Path $env:LOCALAPPDATA 'AMD\GLCache'), 'AMD GLCache'),
            @((Join-Path $env:LOCALAPPDATA 'AMD\DxcCache'), 'AMD DxcCache'),
            @((Join-Path $env:LOCALAPPDATA 'AMD\VkCache'), 'AMD VkCache'),
            @((Join-Path $env:LOCALAPPDATA 'Intel\ShaderCache'), 'Intel ShaderCache')
        )
        foreach ($a in $alvos) {
            if (-not (Test-Path -LiteralPath $a[0])) { Write-Output ('[--] {0} (does not exist)' -f $a[1]); continue }
            Clear-AkariTree -Pasta $a[0] -Limite (Get-Date) -Estado @{ Bytes = 0; EmUso = 0; Links = 0 }
            Write-Output ('[OK] {0}' -f $a[1])
        }
        exit 0
    }
    'OneDriveOff' {
        Write-Output '[i] reversible: OneDrive stays installed and working'
        $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
        foreach ($v in @('OneDrive', 'OneDriveSetup')) {
            if ($null -ne (Get-ItemProperty -LiteralPath $run -Name $v -ErrorAction SilentlyContinue)) {
                Remove-ItemProperty -LiteralPath $run -Name $v -Force
                Write-Output ('[OK] {0} no longer starts with Windows' -f $v)
            } else { Write-Output ('[--] {0} (already absent)' -f $v) }
        }
        Write-Output '[i] to revert: open OneDrive > Settings and tick "Start OneDrive when I sign in"'
        exit 0
    }
    'OneDriveDel' {
        Write-Output '[AVISO] DESTRUCTIVE. Files that exist ONLY in the cloud become unavailable locally.'
        # Known Folder Move: Desktop/Documents/Pictures redirected into OneDrive -> abort unless -Forcar
        $usf = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction SilentlyContinue
        $dentro = @()
        if ($usf) {
            foreach ($prop in @($usf.psobject.Properties | Where-Object { $_.Name -notlike 'PS*' })) {
                if ([string]$prop.Value -match '(?i)\\OneDrive') { $dentro += $prop.Name }
            }
        }
        if ($dentro.Count -gt 0 -and -not $Forcar) {
            Write-Output ('[ERRO] user folders redirected into OneDrive ({0}): unlink them in OneDrive > Backup first. Nothing was changed.' -f ($dentro -join ', '))
            exit 1
        }
        if ($dentro.Count -gt 0) { Write-Output '[AVISO] folders redirected into OneDrive, continuing because of -Forcar' }
        Stop-Process -Name OneDrive -Force -ErrorAction SilentlyContinue
        $setup = @(
            (Join-Path ([Environment]::GetFolderPath('Windows')) 'SysWOW64\OneDriveSetup.exe'),
            (Join-Path $sys32 'OneDriveSetup.exe'),
            (Join-Path $env:LOCALAPPDATA 'Microsoft\OneDrive\OneDriveSetup.exe')
        ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if (-not $setup) { Write-Output '[ERRO] OneDrive uninstaller not found'; exit 1 }
        $p = Start-Process -FilePath $setup -ArgumentList '/uninstall' -PassThru -WindowStyle Hidden
        if (-not $p.WaitForExit(300000)) { Write-Output '[ERRO] the uninstaller did not finish in 5 min'; exit 1 }
        if ($p.ExitCode -ne 0) { Write-Output ('[ERRO] OneDriveSetup /uninstall returned code {0}' -f $p.ExitCode); exit 1 }
        Write-Output '[OK] OneDrive uninstalled'
        Write-Output '[i] to reinstall: microsoft.com/microsoft-365/onedrive/download or the Microsoft Store'
        exit 0
    }
}
