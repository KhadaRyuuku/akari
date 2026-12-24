Set-StrictMode -Version Latest
# Akari Optimizer v5 - Nvidia.ps1 (owner: Integracoes)
# GPU summary, NVIDIA Profile Inspector (official release, pinned by tool.json and
# SHA256 - DECISIONS D-006), export/import of .nip profiles and open games.
# Profile Inspector command line (source of v3.0.2.3, App.xaml.cs):
#   <file>.nip              import (forwarded to a running instance); asks merge/replace
#                           when a profile already exists, then shows a result dialog
#   -silentImport / -silent import with no prompt and no dialog, mode Replace by default. A profile that
#                           fails is NOT reported (exit code 0): the import is checked with an export
#   -mergeImport            keeps the settings that are not in the file
#   -replaceImport          resets each profile of the file first
#   -exportCustomized       writes CustomProfiles_yyyy-MM-dd_HH-mm-ss.nip next to the exe, exits
# 2.x has no -exportCustomized. This file only defines functions.

function Get-AkariInternalNvidiaSmiPath {
    <#
    .SYNOPSIS
        Absolute path of nvidia-smi.exe or $null.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    foreach ($c in @((Join-Path ([Environment]::SystemDirectory) 'nvidia-smi.exe'),
            (Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'NVIDIA Corporation\NVSMI\nvidia-smi.exe'))) {
        if (Test-AkariInternalFile -Path $c) { return $c }
    }
    return $null
}

function Get-AkariGpuInfo {
    <#
    .SYNOPSIS
        Main GPU for the GPU page (NVIDIA first, then AMD, then Intel).
    .DESCRIPTION
        NVIDIA driver from 'nvidia-smi --query-gpu=driver_version --format=csv,noheader'
        when it exists, otherwise from the WMI DriverVersion (32.0.15.6636 -> 566.36).
    .PARAMETER SystemInfo
        SystemInfo already collected (otherwise Get-AkariSystemInfo).
    .OUTPUTS
        { Fabricante ('nvidia'|'amd'|'intel'|'nenhuma'); Nome; VramGB; Driver; Gpus }
    #>
    [CmdletBinding()]
    param([object]$SystemInfo)
    $ErrorActionPreference = 'Stop'
    if ($null -eq $SystemInfo) { $SystemInfo = Get-AkariSystemInfo }
    $gpus = @(Get-AkariInternalValue -InputObject $SystemInfo -Name 'Gpus' | Where-Object { $null -ne $_ })
    $r = [pscustomobject]@{ Fabricante = 'nenhuma'; Nome = $null; VramGB = $null; Driver = $null; Gpus = $gpus }
    foreach ($f in 'nvidia', 'amd', 'intel') {
        $g = @($gpus | Where-Object { $_.Fabricante -eq $f } | Sort-Object -Property @{ Expression = { [double]$_.VramGB } } -Descending) | Select-Object -First 1
        if ($null -eq $g) { continue }
        $r.Fabricante = $f
        $r.Nome = $g.Nome
        $r.VramGB = $g.VramGB
        $r.Driver = $g.Driver
        break
    }
    if ($r.Fabricante -eq 'nvidia') {
        $smi = Get-AkariInternalNvidiaSmiPath
        if ($smi) {
            try {
                $x = Invoke-AkariInternalExe -FilePath $smi -ArgumentList @('--query-gpu=driver_version', '--format=csv,noheader') -TimeoutSeconds 15
                $v = @($x.Saida | Where-Object { $_ -match '^\s*\d+\.\d+' }) | Select-Object -First 1
                if ($x.ExitCode -eq 0 -and $v) { $r.Driver = $v.Trim() }
            } catch {
                Write-Verbose $_.Exception.Message
            }
        }
    }
    if ($r.Fabricante -ne 'nenhuma' -and $null -eq (Get-Variable -Name AkariGpuLogged -Scope Script -ValueOnly -ErrorAction SilentlyContinue)) {
        Write-AkariLog -Level INFO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.gpu.detectada' -Arguments @($r.Nome, $r.Driver))
        Set-Variable -Name AkariGpuLogged -Scope Script -Value $true
    }
    return $r
}

function Get-AkariInternalInspectorTool {
    <#
    .SYNOPSIS
        Reads assets/tools/nvidiaProfileInspector/tool.json ($null when missing or unreadable).
    .OUTPUTS
        tool.json object or $null.
    #>
    [CmdletBinding()]
    param()
    $p = Join-Path (Get-AkariPath -Name Assets) 'tools\nvidiaProfileInspector\tool.json'
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    try { return (Read-AkariJson -Path $p) } catch {
        Write-AkariLog -Level AVISO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.manifesto.erroArquivo' -Arguments @($p, $_.Exception.Message))
        return $null
    }
}

function Get-AkariInternalInspectorToolProblem {
    <#
    .SYNOPSIS
        First invalid field of tool.json (tool.schema.json rules; no '..' in the exe path), or
        $null when it is valid. Used before building any path from versao/exe.
    .PARAMETER Tool
        tool.json object.
    .OUTPUTS
        [string] 'id' | 'versao' | 'url' | 'sha256' | 'exe' or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Tool)
    $id = [string](Get-AkariInternalValue -InputObject $Tool -Name 'id')
    $versao = [string](Get-AkariInternalValue -InputObject $Tool -Name 'versao')
    $url = [string](Get-AkariInternalValue -InputObject $Tool -Name 'url')
    $sha = [string](Get-AkariInternalValue -InputObject $Tool -Name 'sha256')
    $exe = [string](Get-AkariInternalValue -InputObject $Tool -Name 'exe')
    if ($id -notmatch '^[A-Za-z0-9]+([.-][A-Za-z0-9]+)*$') { return 'id' }
    if ($versao -notmatch '^[0-9]+(\.[0-9]+){1,3}$') { return 'versao' }
    if ($url -notmatch '^https://\S+\.zip$') { return 'url' }
    if ($sha -notmatch '^[a-fA-F0-9]{64}$') { return 'sha256' }
    if ($exe -notmatch '^[A-Za-z0-9._/-]+\.exe$' -or $exe -match '\.\.') { return 'exe' }
    return $null
}

function Get-AkariInternalFileVersion {
    <#
    .SYNOPSIS
        FileVersion of an executable as [version].
    .PARAMETER Path
        Executable.
    .OUTPUTS
        [version] or $null.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    try {
        $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
        $v = [version]::new($vi.FileMajorPart, $vi.FileMinorPart, $vi.FileBuildPart, $vi.FilePrivatePart)
        if ($v.Major -eq 0 -and $v.Minor -eq 0) { return (ConvertTo-AkariInternalVersion -Text $vi.FileVersion) }
        return $v
    } catch {
        return $null
    }
}

function Get-AkariProfileInspector {
    <#
    .SYNOPSIS
        Where the NVIDIA Profile Inspector is and which version it is.
    .DESCRIPTION
        Looks in <DataRoot>\tools\nvidiaProfileInspector\<versao>\ (runtime download) and in
        assets/tools/nvidiaProfileInspector\[<versao>\] (embedded by Compile.ps1).
    .OUTPUTS
        { Disponivel; Caminho; Versao ([version]|$null); Silencioso (2.x, or 3.0.2.3 and later); Fixado (tool.json) }
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $tool = Get-AkariInternalInspectorTool
    $r = [pscustomobject]@{ Disponivel = $false; Caminho = $null; Versao = $null; Silencioso = $false; Fixado = $tool }
    $exe = 'nvidiaProfileInspector.exe'
    $versao = $null
    if ($null -ne $tool) {
        # an invalid tool.json never becomes a path (same checks as Install-AkariProfileInspector)
        $motivo = Get-AkariInternalInspectorToolProblem -Tool $tool
        if ($motivo) {
            Write-Verbose ('tool.json: invalid ' + $motivo)
            return $r
        }
        $e = [string](Get-AkariInternalValue -InputObject $tool -Name 'exe')
        if ($e) { $exe = $e.Replace('/', '\') }
        $versao = [string](Get-AkariInternalValue -InputObject $tool -Name 'versao')
    }
    $candidatos = New-Object System.Collections.Generic.List[string]
    if ($versao) { $candidatos.Add((Join-Path (Join-Path (Join-Path (Get-AkariPath -Name Tools) 'nvidiaProfileInspector') $versao) $exe)) }
    $assets = Join-Path (Get-AkariPath -Name Assets) 'tools\nvidiaProfileInspector'
    if ($versao) { $candidatos.Add((Join-Path (Join-Path $assets $versao) $exe)) }
    $candidatos.Add((Join-Path $assets $exe))
    foreach ($c in $candidatos) {
        if (Test-Path -LiteralPath $c -PathType Leaf) {
            $r.Disponivel = $true
            $r.Caminho = $c
            $r.Versao = Get-AkariInternalFileVersion -Path $c
            $r.Silencioso = ($null -ne $r.Versao -and ($r.Versao.Major -lt 3 -or $r.Versao -ge [version]'3.0.2.3'))
            break
        }
    }
    return $r
}

function Install-AkariProfileInspector {
    <#
    .SYNOPSIS
        Downloads the pinned Profile Inspector zip (tool.json), checks the SHA256 and extracts it.
    .PARAMETER Job
        Worker job.
    .OUTPUTS
        { Ok; Caminho; Erro; Simulado }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([object]$Job)
    $ErrorActionPreference = 'Stop'
    $r = [pscustomobject]@{ Ok = $false; Caminho = $null; Erro = $null; Simulado = $false }
    $tool = Get-AkariInternalInspectorTool
    if ($null -eq $tool) {
        $r.Erro = 'tool.json'
        Write-AkariLog -Level ERRO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.gpu.inspectorAusente')
        return $r
    }
    $versao = [string](Get-AkariInternalValue -InputObject $tool -Name 'versao')
    $url = [string](Get-AkariInternalValue -InputObject $tool -Name 'url')
    $sha = [string](Get-AkariInternalValue -InputObject $tool -Name 'sha256')
    $id = [string](Get-AkariInternalValue -InputObject $tool -Name 'id')
    # validated before the DryRun gate (tool.schema.json rules; no '..' in the exe path)
    $motivo = Get-AkariInternalInspectorToolProblem -Tool $tool
    if ($motivo) {
        $r.Erro = Get-AkariText -Key 'log.msg.manifesto.itemInvalido' -Arguments @('tool.json', $id, $motivo)
        Write-AkariLog -Level ERRO -Prefix gpu -Message $r.Erro
        return $r
    }
    if (-not ((Test-AkariShouldChange -Target $url -Action 'download') -and $PSCmdlet.ShouldProcess($url, 'download Profile Inspector'))) {
        Write-AkariLog -Level INFO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.download.inicio' -Arguments @($url)) -Simulado
        $r.Simulado = $true
        return $r
    }
    $dir = Join-Path (Join-Path (Get-AkariPath -Name Tools) 'nvidiaProfileInspector') $versao
    $zip = Join-Path (Join-Path (Get-AkariPath -Name Tools) 'downloads') ('nvidiaProfileInspector_' + $versao + '.zip')
    $tmp = $dir + '.tmp'
    try {
        $d = Invoke-AkariDownload -Url $url -Destination $zip -Sha256 $sha -Job $Job
        if (-not $d.Ok) { $r.Erro = $d.Erro; return $r }
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $tmp)
        $exe = Join-Path $tmp ([string]$tool.exe).Replace('/', '\')
        if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw ('{0} not found in the zip' -f $tool.exe) }
        if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
        Move-Item -LiteralPath $tmp -Destination $dir
        $r.Ok = $true
        $r.Caminho = Join-Path $dir ([string]$tool.exe).Replace('/', '\')
        Write-AkariLog -Level OK -Prefix gpu -Message (Get-AkariText -Key 'log.msg.gpu.inspectorPronto' -Arguments @($versao, $dir))
    } catch {
        $r.Erro = $_.Exception.Message
        Write-AkariLog -Level ERRO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.download.erro' -Arguments @($url, $r.Erro))
    } finally {
        if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    }
    return $r
}

function Export-AkariNvidiaProfile {
    <#
    .SYNOPSIS
        Exports all customized driver profiles to a .nip file (-exportCustomized, 3.x only).
    .DESCRIPTION
        The Inspector writes CustomProfiles_<timestamp>.nip next to its exe and exits; the
        newest such file is moved to -Destination. Hidden, killed after 60 s (a driver
        error dialog would otherwise hang). In -DryRun: [simulacao], nothing runs.
    .PARAMETER Destination
        .nip file to create.
    .PARAMETER Job
        Worker job (cancellation before starting).
    .PARAMETER SemLog
        No log line (export that only checks an import).
    .OUTPUTS
        { Ok; Caminho; Erro; Simulado }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Destination,
        [object]$Job,
        [switch]$SemLog
    )
    $ErrorActionPreference = 'Stop'
    $r = [pscustomobject]@{ Ok = $false; Caminho = $null; Erro = $null; Simulado = $false }
    if (-not ((Test-AkariShouldChange -Target $Destination -Action 'export') -and $PSCmdlet.ShouldProcess($Destination, 'export NVIDIA profiles'))) {
        Write-AkariLog -Level INFO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.gpu.exportado' -Arguments @($Destination)) -Simulado
        $r.Simulado = $true
        return $r
    }
    if (Test-AkariInternalCancel -Job $Job) { $r.Erro = 'canceled'; return $r }
    $npi = Get-AkariProfileInspector
    if (-not $npi.Disponivel) { $r.Erro = Get-AkariText -Key 'log.msg.gpu.inspectorAusente'; return $r }
    if ($null -eq $npi.Versao -or $npi.Versao.Major -lt 3) { $r.Erro = '-exportCustomized'; return $r }
    try {
        $pasta = Split-Path -Parent $npi.Caminho
        $inicio = (Get-Date).AddSeconds(-2)
        $x = Invoke-AkariInternalWaitProcess -FilePath $npi.Caminho -ArgumentList @('-exportCustomized') -Hidden -TimeoutSeconds 60 -KillOnTimeout
        if ($x.TimedOut) { $r.Erro = Get-AkariText -Key 'log.msg.gpu.timeout' -Arguments @(60); return $r }
        $arq = @(Get-ChildItem -LiteralPath $pasta -Filter 'CustomProfiles_*.nip' -File -ErrorAction SilentlyContinue |
                Where-Object { $_.LastWriteTime -ge $inicio -and $_.Length -gt 0 } | Sort-Object -Property LastWriteTime -Descending) | Select-Object -First 1
        if ($null -eq $arq) { $r.Erro = '-exportCustomized: no file'; return $r }
        $dirDest = Split-Path -Parent $Destination
        if ($dirDest -and -not (Test-Path -LiteralPath $dirDest)) { [void](New-Item -ItemType Directory -Path $dirDest -Force) }
        Move-Item -LiteralPath $arq.FullName -Destination $Destination -Force
        $r.Ok = $true
        $r.Caminho = $Destination
        if (-not $SemLog) { Write-AkariLog -Level OK -Prefix gpu -Message (Get-AkariText -Key 'log.msg.gpu.exportado' -Arguments @($Destination)) }
    } catch {
        $r.Erro = $_.Exception.Message
    }
    return $r
}

function Set-AkariInternalSessionField {
    <#
    .SYNOPSIS
        Sets a field (nip, perfilImportado) on a session object or hashtable.
    .PARAMETER Session
        Session.
    .PARAMETER Name
        Field.
    .PARAMETER Value
        Value.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][object]$Session, [Parameter(Mandatory)][string]$Name, [AllowNull()][object]$Value)
    if (-not $PSCmdlet.ShouldProcess('session', $Name)) { return }
    if ($Session -is [System.Collections.IDictionary]) { $Session[$Name] = $Value; return }
    $Session | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
}

function Get-AkariInternalProfileName {
    <#
    .SYNOPSIS
        Display name of a pack profile (nip.<id>.nome) or the file name.
    .PARAMETER PerfilId
        Pack profile id.
    .PARAMETER Path
        .nip file.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([string]$PerfilId, [Parameter(Mandatory)][string]$Path)
    if ($PerfilId -and (Test-AkariTextKey -Key ('nip.' + $PerfilId + '.nome'))) { return (Get-AkariText -Key ('nip.' + $PerfilId + '.nome')) }
    return [System.IO.Path]::GetFileName($Path)
}

function Get-AkariInternalNipSetting {
    <#
    .SYNOPSIS
        Settings of a .nip file. A profile without name goes to the global one ("Base Profile"), as
        the Inspector does.
    .PARAMETER Path
        .nip file.
    .OUTPUTS
        [hashtable] '<profile>|<setting id>' -> value.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][string]$Path)
    $conf = New-Object System.Xml.XmlReaderSettings
    $conf.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $xml = New-Object System.Xml.XmlDocument
    $xml.XmlResolver = $null
    # From text: the files say utf-16 in the header and many are saved as UTF-8
    $reader = [System.Xml.XmlReader]::Create((New-Object System.IO.StringReader([System.IO.File]::ReadAllText($Path))), $conf)
    try { $xml.Load($reader) } finally { $reader.Dispose() }
    $map = @{}
    foreach ($p in $xml.SelectNodes('/ArrayOfProfile/Profile')) {
        $nome = 'Base Profile'
        $n = $p.SelectSingleNode('ProfileName')
        if ($null -ne $n -and $n.InnerText) { $nome = $n.InnerText }
        foreach ($s in $p.SelectNodes('Settings/ProfileSetting')) {
            $id = $s.SelectSingleNode('SettingID')
            $valor = $s.SelectSingleNode('SettingValue')
            if ($null -ne $id -and $null -ne $valor) { $map[('{0}|{1}' -f $nome, $id.InnerText)] = $valor.InnerText }
        }
    }
    return $map
}

function Test-AkariInternalNipImport {
    <#
    .SYNOPSIS
        Checks a silent import: exports the profiles of the driver again and looks for each setting of the file.
    .DESCRIPTION
        The export only has what differs from the NVIDIA default, so a setting that is not there may be
        fine (Ausentes). One with another value, or none found at all, means the import did not work.
    .PARAMETER Path
        Imported .nip.
    .PARAMETER Job
        Worker job.
    .OUTPUTS
        { Total; Diferentes; Ausentes; Erro }
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [object]$Job)
    $r = [pscustomobject]@{ Total = 0; Diferentes = 0; Ausentes = 0; Erro = $null }
    $copia = Join-Path (Get-AkariPath -Name Cache) ('conferencia-{0}.nip' -f [guid]::NewGuid().ToString('N'))
    try {
        $exp = Export-AkariNvidiaProfile -Destination $copia -Job $Job -SemLog
        if (-not $exp.Ok) { $r.Erro = [string]$exp.Erro; return $r }
        $esperado = Get-AkariInternalNipSetting -Path $Path
        $atual = Get-AkariInternalNipSetting -Path $copia
        $r.Total = $esperado.Count
        foreach ($k in $esperado.Keys) {
            if (-not $atual.ContainsKey($k)) { $r.Ausentes++ }
            elseif ($atual[$k] -cne $esperado[$k]) { $r.Diferentes++ }
        }
    } catch {
        $r.Erro = $_.Exception.Message
    } finally {
        Remove-Item -LiteralPath $copia -Force -ErrorAction SilentlyContinue
    }
    return $r
}

function Import-AkariNvidiaProfile {
    <#
    .SYNOPSIS
        Imports a .nip with the Profile Inspector, after a gpu backup of the current profiles.
    .DESCRIPTION
        2.x, and 3.0.2.3 or later: -silentImport, hidden, 60 s (killed on timeout); on 3.x the result
        is then checked in the driver (D-031). Other 3.x: visible window (the user confirms in it),
        waits up to 300 s; exit 0 = 'ok' but the log line is AVISO log.msg.gpu.janela (no false [OK]).
        Refused while the Inspector is open: it would take the file and answer before importing.
        Never writes settings.json (errata 22.4):
        a successful import of a pack profile returns PerfilAtivo = { Id; Data }.
        History 'gpu-importar' and backup session 'gpu' are skipped in -DryRun.
    .PARAMETER Path
        .nip to import.
    .PARAMETER PerfilId
        Id of the pack profile (gpu.json), when it is one.
    .PARAMETER Modo
        mesclar keeps the settings that are not in the file; substituir resets each profile of the file
        first (a backup goes back exactly as it was).
    .PARAMETER Job
        Worker job.
    .OUTPUTS
        ItemResult (Prefixo 'gpu', Acao 'gpu') + PerfilAtivo.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path,
        [ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')][string]$PerfilId,
        [ValidateSet('mesclar', 'substituir')][string]$Modo = 'mesclar',
        [object]$Job
    )
    $ErrorActionPreference = 'Stop'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $nome = Get-AkariInternalProfileName -PerfilId $PerfilId -Path $Path
    $itemId = $PerfilId
    if (-not $itemId) { $itemId = [System.IO.Path]::GetFileName($Path) }
    $r = [pscustomobject]@{ Id = $itemId; Nome = $nome; Prefixo = 'gpu'; Acao = 'gpu'; Status = 'erro'; RequerReinicio = $false
        Mensagens = @(); Erro = $null; Opcao = $null; DuracaoMs = 0; PerfilAtivo = $null }
    $lancou = $false
    $sessaoId = $null
    try {
        # DryRun gate first: a simulation never fails on missing files or tools
        if (-not ((Test-AkariShouldChange -Target $Path -Action 'import') -and $PSCmdlet.ShouldProcess($Path, 'import NVIDIA profile'))) {
            $r.Status = 'simulado'
            Add-AkariInternalItemMessage -Result $r -Level INFO -Message (Get-AkariText -Key 'log.msg.gpu.importado' -Arguments @($nome)) -Simulado
            return $r
        }
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw (Get-AkariText -Key 'log.msg.gpu.arquivoAusente' -Arguments @($Path)) }
        $npi = Get-AkariProfileInspector
        if (-not $npi.Disponivel) { throw (Get-AkariText -Key 'log.msg.gpu.inspectorAusente') }
        $aberto = @(Get-Process -Name ([System.IO.Path]::GetFileNameWithoutExtension($npi.Caminho)) -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [System.IntPtr]::Zero })
        if ($aberto.Count -gt 0) { throw (Get-AkariText -Key 'log.msg.gpu.inspectorAberto') }
        $versaoTxt = [string]$npi.Versao
        $gpu = Get-AkariGpuInfo
        if (@($gpu.Gpus | Where-Object { $_.Fabricante -eq 'nvidia' }).Count -eq 0) { throw (Get-AkariText -Key 'log.msg.gpu.semNvidia') }
        $jogos = @(Get-AkariRunningGame)
        if ($jogos.Count -gt 0) {
            Add-AkariInternalItemMessage -Result $r -Level AVISO -Message (Get-AkariText -Key 'log.msg.gpu.jogoAberto' -Arguments @($jogos -join ', '))
        }

        # backup of the current profiles (gpu session); failure = AVISO and go on
        $sessao = New-AkariBackupSession -Tipo gpu -Origem gpu
        $pasta = $null
        if ($null -ne $sessao) { $pasta = Get-AkariBackupSessionPath -Session $sessao }
        $exp = $null
        if ($pasta) { $exp = Export-AkariNvidiaProfile -Destination (Join-Path $pasta 'perfil.nip') -Job $Job }
        if ($null -ne $exp -and $exp.Ok) {
            Set-AkariInternalSessionField -Session $sessao -Name 'nip' -Value 'perfil.nip'
            Set-AkariInternalSessionField -Session $sessao -Name 'perfilImportado' -Value $itemId
            $sessaoId = Save-AkariBackupSession -Session $sessao
            if (-not $sessaoId) {
                Add-AkariInternalItemMessage -Result $r -Level AVISO -Message (Get-AkariText -Key 'log.msg.gpu.semBackup')
            }
        } else {
            $motivo = 'session'
            if ($null -ne $exp) { $motivo = $exp.Erro }
            Add-AkariInternalItemMessage -Result $r -Level AVISO -Message (Get-AkariText -Key 'log.msg.gpu.semExportacao' -Arguments @($motivo))
        }

        $lancou = $true
        if ($npi.Silencioso) {
            $lista = @('-silentImport')
            if ($npi.Versao.Major -ge 3) { $lista += $(if ($Modo -eq 'substituir') { '-replaceImport' } else { '-mergeImport' }) }
            $x = Invoke-AkariInternalWaitProcess -FilePath $npi.Caminho -ArgumentList ($lista + $Path) -Hidden -TimeoutSeconds 60 -KillOnTimeout
            $limite = 60
        } else {
            $x = Invoke-AkariInternalWaitProcess -FilePath $npi.Caminho -ArgumentList @($Path) -TimeoutSeconds 300
            $limite = 300
        }
        if ($x.TimedOut) {
            $r.Erro = Get-AkariText -Key 'log.msg.gpu.timeout' -Arguments @($limite)
            Add-AkariInternalItemMessage -Result $r -Level ERRO -Message $r.Erro
        } elseif ($x.ExitCode -ne 0) {
            $r.Erro = Get-AkariText -Key 'log.msg.script.codigo' -Arguments @([System.IO.Path]::GetFileName($npi.Caminho), $x.ExitCode)
            Add-AkariInternalItemMessage -Result $r -Level ERRO -Message $r.Erro
        } else {
            $r.Status = 'ok'
            $conf = $null
            if ($npi.Silencioso -and $npi.Versao.Major -ge 3) { $conf = Test-AkariInternalNipImport -Path $Path -Job $Job }
            if ($null -ne $conf -and $conf.Erro) {
                Add-AkariInternalItemMessage -Result $r -Level AVISO -Message (Get-AkariText -Key 'log.msg.gpu.semConferencia' -Arguments @($conf.Erro))
            } elseif ($null -ne $conf -and ($conf.Diferentes -gt 0 -or ($conf.Total -gt 0 -and $conf.Ausentes -eq $conf.Total))) {
                $r.Status = 'erro'
                $r.Erro = Get-AkariText -Key 'log.msg.gpu.naoEntrou' -Arguments @(($conf.Diferentes + $conf.Ausentes), $conf.Total)
                Add-AkariInternalItemMessage -Result $r -Level ERRO -Message $r.Erro
            } elseif ($npi.Silencioso) {
                if ($null -ne $conf -and $conf.Ausentes -gt 0) {
                    Add-AkariInternalItemMessage -Result $r -Level AVISO -Message (Get-AkariText -Key 'log.msg.gpu.ausentes' -Arguments @($conf.Ausentes, $conf.Total))
                } elseif ($null -ne $conf) {
                    Add-AkariInternalItemMessage -Result $r -Level INFO -Message (Get-AkariText -Key 'log.msg.gpu.conferido' -Arguments @($conf.Total))
                }
                Add-AkariInternalItemMessage -Result $r -Level OK -Message (Get-AkariText -Key 'log.msg.gpu.importado' -Arguments @($nome))
            } else {
                Add-AkariInternalItemMessage -Result $r -Level AVISO -Message (Get-AkariText -Key 'log.msg.gpu.janela' -Arguments @($versaoTxt))
            }
            if ($PerfilId -and $r.Status -eq 'ok') { $r.PerfilAtivo = [pscustomobject]@{ Id = $PerfilId; Data = (Get-Date).ToString('o') } }
        }
    } catch {
        $r.Status = 'erro'
        $r.Erro = $_.Exception.Message
        Add-AkariInternalItemMessage -Result $r -Level ERRO -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($nome, $r.Erro))
    } finally {
        $r.DuracaoMs = [int]$sw.ElapsedMilliseconds
    }
    if ($lancou) {
        $statusHist = 'erro'
        $ok = 0
        $erro = 1
        if ($r.Status -eq 'ok') { $statusHist = 'sucesso'; $ok = 1; $erro = 0 }
        $item = [ordered]@{ id = $itemId; status = $r.Status; requerReinicio = $false }
        if ($r.Erro) { $item.mensagem = [string]$r.Erro }
        $entrada = [pscustomobject][ordered]@{
            data = (Get-Date).ToString('o'); acao = 'gpu-importar'; preset = $null; origem = 'gpu'; status = $statusHist
            itens = [object[]]@([pscustomobject]$item)
            resumo = [pscustomobject][ordered]@{ ok = $ok; pulado = 0; erro = $erro; requerReinicio = 0 }
            sessaoBackup = $sessaoId; pontoRestauracao = $null
        }
        try {
            [void](Add-AkariHistoryEntry -Entry $entrada)
        } catch {
            Write-AkariLog -Level AVISO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @('history.json', $_.Exception.Message))
        }
    }
    return $r
}

function Get-AkariInternalGameList {
    <#
    .SYNOPSIS
        Known game processes -> brand names (shown as they are, like apps.json names).
    .OUTPUTS
        [hashtable] process name (lowercase, no .exe) -> name.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    return @{
        'cs2' = 'Counter-Strike 2'; 'valorant-win64-shipping' = 'VALORANT'; 'league of legends' = 'League of Legends'
        'fortniteclient-win64-shipping' = 'Fortnite'; 'r5apex' = 'Apex Legends'; 'r5apex_dx12' = 'Apex Legends'
        'gta5' = 'GTA V'; 'gta5_enhanced' = 'GTA V'; 'rocketleague' = 'Rocket League'; 'overwatch' = 'Overwatch 2'
        'cod' = 'Call of Duty'; 'rainbowsix' = 'Rainbow Six Siege'; 'rainbowsix_be' = 'Rainbow Six Siege'
        'dota2' = 'Dota 2'; 'eldenring' = 'Elden Ring'; 'robloxplayerbeta' = 'Roblox'; 'escapefromtarkov' = 'Escape from Tarkov'
        'tslgame' = 'PUBG: Battlegrounds'; 'deadlock' = 'Deadlock'; 'marvel-win64-shipping' = 'Marvel Rivals'
        'destiny2' = 'Destiny 2'; 'eldenringnightreign' = 'Elden Ring Nightreign'; 'cyberpunk2077' = 'Cyberpunk 2077'
        'witcher3' = 'The Witcher 3'; 'minecraft.windows' = 'Minecraft'; 'fc25' = 'EA SPORTS FC 25'; 'fc26' = 'EA SPORTS FC 26'
        'bf2042' = 'Battlefield 2042'; 'bf6' = 'Battlefield 6'; 'warframe.x64' = 'Warframe'; 'pathofexile' = 'Path of Exile'
        'pathofexile_x64' = 'Path of Exile'; 'helldivers2' = 'Helldivers 2'; 'thefinals' = 'THE FINALS'
    }
}

function Get-AkariRunningGame {
    <#
    .SYNOPSIS
        Names of known games that are running now.
    .OUTPUTS
        [string[]] (unique, sorted)
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $mapa = Get-AkariInternalGameList
    $nomes = @(Get-Process -ErrorAction SilentlyContinue | ForEach-Object {
            $k = ([string]$_.ProcessName).ToLowerInvariant()
            if ($mapa.ContainsKey($k)) { $mapa[$k] }
        } | Sort-Object -Unique)
    return [string[]]$nomes
}

function Open-AkariProfileInspector {
    <#
    .SYNOPSIS
        Opens the Profile Inspector window (manual restore of the driver defaults, errata 22.6).
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $npi = Get-AkariProfileInspector
    if (-not $npi.Disponivel) {
        Write-AkariLog -Level AVISO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.gpu.inspectorAusente')
        return
    }
    try {
        Start-Process -FilePath $npi.Caminho -WorkingDirectory (Split-Path -Parent $npi.Caminho)
    } catch {
        Write-AkariLog -Level ERRO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @('Profile Inspector', $_.Exception.Message))
    }
}

function Get-AkariNvidiaActiveProfile {
    <#
    .SYNOPSIS
        Last pack profile imported successfully (settings gpu.nvidiaPerfilAtivo).
    .OUTPUTS
        { Id; Data } or $null.
    #>
    [CmdletBinding()]
    param()
    $v = $null
    try { $v = Get-AkariSetting -Name 'gpu.nvidiaPerfilAtivo' } catch { $v = $null }
    $id = [string](Get-AkariInternalValue -InputObject $v -Name 'id')
    if (-not $id) { return $null }
    return [pscustomobject]@{ Id = $id; Data = ConvertTo-AkariInternalDate -Value (Get-AkariInternalValue -InputObject $v -Name 'data') }
}
