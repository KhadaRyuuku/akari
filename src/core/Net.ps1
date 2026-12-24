Set-StrictMode -Version Latest
# Akari Optimizer v5 - Net.ps1 (owner: Integracoes)
# Downloads checked by SHA256, GitHub releases (update check) and the small
# private helpers shared by the Integracoes files (Net.ps1 loads first of them).
# This file only defines functions: it is dot-sourced by the UI and by workers.

function Get-AkariInternalValue {
    <#
    .SYNOPSIS
        Reads an optional property of a PSCustomObject or hashtable (StrictMode safe).
    .PARAMETER InputObject
        Object or hashtable. $null returns $null.
    .PARAMETER Name
        Property or key name.
    .OUTPUTS
        The value, or $null when it does not exist.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()][object]$InputObject,
        [Parameter(Mandatory)][string]$Name
    )
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) {
        if ($InputObject.Contains($Name)) { return $InputObject[$Name] }
        return $null
    }
    $p = $InputObject.psobject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function ConvertTo-AkariInternalDate {
    <#
    .SYNOPSIS
        Converts an ISO 8601 string (or a DateTime) to a local DateTime.
    .PARAMETER Value
        String, DateTime or DateTimeOffset.
    .OUTPUTS
        [datetime] or $null when it cannot be parsed.
    #>
    [CmdletBinding()]
    param([AllowNull()][object]$Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [datetime]) { return $Value }
    if ($Value -is [System.DateTimeOffset]) { return $Value.LocalDateTime }
    $offset = [System.DateTimeOffset]::MinValue
    $ok = [System.DateTimeOffset]::TryParse([string]$Value, [System.Globalization.CultureInfo]::InvariantCulture,
        [System.Globalization.DateTimeStyles]::AssumeLocal, [ref]$offset)
    if ($ok) { return $offset.LocalDateTime }
    return $null
}

function ConvertTo-AkariInternalArgumentString {
    <#
    .SYNOPSIS
        Joins arguments into one command line, quoting like CommandLineToArgvW expects.
    .PARAMETER ArgumentList
        Arguments (each one becomes exactly one argv entry).
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyCollection()][string[]]$ArgumentList)
    $partes = foreach ($a in @($ArgumentList)) {
        if ($null -eq $a) { continue }
        if ($a.Length -gt 0 -and $a -notmatch '[\s"]') { $a; continue }
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.Append('"')
        $barras = 0
        foreach ($c in $a.ToCharArray()) {
            if ($c -eq [char]'\') { $barras++; continue }
            if ($c -eq [char]'"') {
                [void]$sb.Append([string]::new([char]'\', $barras * 2 + 1)).Append('"')
                $barras = 0
                continue
            }
            if ($barras -gt 0) { [void]$sb.Append([string]::new([char]'\', $barras)) }
            [void]$sb.Append($c)
            $barras = 0
        }
        if ($barras -gt 0) { [void]$sb.Append([string]::new([char]'\', $barras * 2)) }
        [void]$sb.Append('"')
        $sb.ToString()
    }
    return (@($partes) -join ' ')
}

function Get-AkariInternalPowerShellPath {
    <#
    .SYNOPSIS
        Absolute path of Windows PowerShell 5.1 (errata 22.1 item 5).
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return (Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe')
}

function Test-AkariInternalCancel {
    <#
    .SYNOPSIS
        Test-AkariAsyncCancel that accepts a missing job (direct calls and tests).
    .PARAMETER Job
        Job object of the worker or $null.
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][object]$Job)
    if ($null -eq $Job) { return $false }
    return [bool](Test-AkariAsyncCancel -Job $Job)
}

function Send-AkariInternalProgress {
    <#
    .SYNOPSIS
        Send-AkariAsyncProgress that ignores a missing job.
    .PARAMETER Job
        Job object of the worker or $null.
    .PARAMETER Data
        Pure data sent to the UI.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()][object]$Job,
        [Parameter(Mandatory)][object]$Data
    )
    if ($null -eq $Job) { return }
    Send-AkariAsyncProgress -Job $Job -Data $Data
}

function Enable-AkariInternalTlsProtocol {
    <#
    .SYNOPSIS
        Adds TLS 1.2 to the process security protocols (idempotent).
    #>
    [CmdletBinding()]
    param()
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
}

function Get-AkariFileHash {
    <#
    .SYNOPSIS
        SHA256 of a file in lowercase hex.
    .PARAMETER Path
        File to hash.
    .OUTPUTS
        [string] 64 lowercase hex characters.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path)
    $ErrorActionPreference = 'Stop'
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [System.IO.File]::OpenRead($Path)
        try { $bytes = $sha.ComputeHash($stream) } finally { $stream.Dispose() }
    } finally { $sha.Dispose() }
    return ([System.BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant())
}

function Invoke-AkariDownload {
    <#
    .SYNOPSIS
        Downloads an https URL to a file and checks its SHA256 (never runs anything).
    .DESCRIPTION
        TLS 1.2, User-Agent 'akari-optimizer', temporary file next to the destination,
        hash checked before the move. Wrong hash: the file is deleted and
        log.msg.download.hashErro is logged. -Sha256 is mandatory (errata 22.1 item 4).
        In -DryRun nothing is downloaded: logs [simulacao] and returns Simulado = $true.
    .PARAMETER Url
        https URL.
    .PARAMETER Destination
        Final file path (the folder is created when missing).
    .PARAMETER Sha256
        Expected SHA256 (64 hex).
    .PARAMETER Job
        Worker job (cancellation before the download starts).
    .OUTPUTS
        { Ok; Caminho; Sha256; Erro; Simulado }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidatePattern('^https://\S+$')][string]$Url,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Destination,
        [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}$')][string]$Sha256,
        [object]$Job
    )
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $result = [pscustomobject]@{ Ok = $false; Caminho = $null; Sha256 = $null; Erro = $null; Simulado = $false }
    $nome = [System.IO.Path]::GetFileName($Destination)

    # elevated: only into <DataRoot>\tools (ACL-protected), never into a user-writable folder
    if ([bool](Get-AkariRuntime).Admin) {
        $tools = [System.IO.Path]::GetFullPath((Get-AkariPath -Name Tools)).TrimEnd('\') + '\'
        if (-not [System.IO.Path]::GetFullPath($Destination).StartsWith($tools, [System.StringComparison]::OrdinalIgnoreCase)) {
            $result.Erro = 'destination outside tools'
            Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.download.erro' -Arguments @($Url, $result.Erro))
            return $result
        }
    }

    if (-not ((Test-AkariShouldChange -Target $Url -Action 'download') -and $PSCmdlet.ShouldProcess($Url, 'download'))) {
        Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.download.inicio' -Arguments @($Url)) -Simulado
        $result.Simulado = $true
        return $result
    }
    if (Test-AkariInternalCancel -Job $Job) {
        $result.Erro = 'canceled'
        return $result
    }

    $tmp = $Destination + '.download'
    try {
        $dir = [System.IO.Path]::GetDirectoryName($Destination)
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        Enable-AkariInternalTlsProtocol
        Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.download.inicio' -Arguments @($Url))
        Invoke-WebRequest -Uri $Url -OutFile $tmp -UseBasicParsing -UserAgent 'akari-optimizer' -TimeoutSec 60
        $hash = Get-AkariFileHash -Path $tmp
        $result.Sha256 = $hash
        if ($hash -ne $Sha256.ToLowerInvariant()) {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
            $msg = Get-AkariText -Key 'log.msg.download.hashErro' -Arguments @($nome, $Sha256.ToLowerInvariant(), $hash)
            Write-AkariLog -Level ERRO -Message $msg
            $result.Erro = $msg
            return $result
        }
        Move-Item -LiteralPath $tmp -Destination $Destination -Force
        Write-AkariLog -Level OK -Message (Get-AkariText -Key 'log.msg.download.hashOk' -Arguments @($nome))
        $result.Ok = $true
        $result.Caminho = $Destination
    } catch {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        $result.Erro = $_.Exception.Message
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.download.erro' -Arguments @($Url, $result.Erro))
    }
    return $result
}

function Get-AkariInternalWebText {
    <#
    .SYNOPSIS
        Reads a small text resource over https (SHA256SUMS of a release).
    .PARAMETER Url
        https URL.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][ValidatePattern('^https://\S+$')][string]$Url)
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    Enable-AkariInternalTlsProtocol
    $r = Invoke-WebRequest -Uri $Url -UseBasicParsing -UserAgent 'akari-optimizer' -TimeoutSec 30
    $content = $r.Content
    if ($content -is [byte[]]) { return [System.Text.Encoding]::UTF8.GetString($content) }
    return [string]$content
}

function Get-AkariInternalSumHash {
    <#
    .SYNOPSIS
        Finds the hash of a file name in a SHA256SUMS text ('<hex>  <name>' or '<hex> *<name>').
    .PARAMETER Text
        Content of SHA256SUMS.
    .PARAMETER Name
        File name to look for (case-insensitive).
    .OUTPUTS
        [string] lowercase hex or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory)][string]$Name
    )
    if (-not $Text) { return $null }
    foreach ($linha in ($Text -split "\r?\n")) {
        if ($linha -match '^\s*([a-fA-F0-9]{64})\s+\*?(.+?)\s*$') {
            $arquivo = ($Matches[2] -replace '^.*[\\/]', '')
            if ([string]::Equals($arquivo, $Name, [System.StringComparison]::OrdinalIgnoreCase)) {
                return $Matches[1].ToLowerInvariant()
            }
        }
    }
    return $null
}

function Get-AkariLatestRelease {
    <#
    .SYNOPSIS
        Latest release of the app on GitHub (Get-AkariAppInfo().ReleasesApi).
    .OUTPUTS
        { Versao; Tag; Url; Publicado; ZipUrl; Sha256SumsUrl; BootstrapUrl; Erro }
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $r = [pscustomobject]@{ Versao = $null; Tag = $null; Url = $null; Publicado = $null; ZipUrl = $null
        Sha256SumsUrl = $null; BootstrapUrl = $null; Erro = $null }
    try {
        $info = Get-AkariAppInfo
        Enable-AkariInternalTlsProtocol
        $rel = Invoke-RestMethod -Uri $info.ReleasesApi -UseBasicParsing -UserAgent 'akari-optimizer' -TimeoutSec 20 `
            -Headers @{ Accept = 'application/vnd.github+json' }
        $tag = [string](Get-AkariInternalValue -InputObject $rel -Name 'tag_name')
        if (-not $tag) { throw 'release without tag_name' }
        $r.Tag = $tag
        $r.Versao = ($tag -replace '^[vV]', '')
        $r.Url = Get-AkariInternalValue -InputObject $rel -Name 'html_url'
        $r.Publicado = ConvertTo-AkariInternalDate -Value (Get-AkariInternalValue -InputObject $rel -Name 'published_at')
        foreach ($a in @(Get-AkariInternalValue -InputObject $rel -Name 'assets')) {
            if ($null -eq $a) { continue }
            $n = [string](Get-AkariInternalValue -InputObject $a -Name 'name')
            $u = Get-AkariInternalValue -InputObject $a -Name 'browser_download_url'
            if ($n -match '\.zip$' -and ($null -eq $r.ZipUrl -or $n -match '^akari')) { $r.ZipUrl = $u }
            elseif ($n -eq 'SHA256SUMS') { $r.Sha256SumsUrl = $u }
            elseif ($n -eq 'bootstrap.ps1') { $r.BootstrapUrl = $u }
        }
    } catch {
        $r.Erro = $_.Exception.Message
    }
    return $r
}

function ConvertTo-AkariInternalVersion {
    <#
    .SYNOPSIS
        Parses '5.0.1', 'v5.0.1' or '5.0.1-beta' into [version].
    .PARAMETER Text
        Version text.
    .OUTPUTS
        [version] or $null.
    #>
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Text)
    if (-not $Text) { return $null }
    if ($Text -match '(\d+(\.\d+){1,3})') {
        $v = $null
        if ([version]::TryParse($Matches[1], [ref]$v)) { return $v }
    }
    return $null
}

function Test-AkariUpdate {
    <#
    .SYNOPSIS
        Compares the running version with the latest GitHub release.
    .OUTPUTS
        { Disponivel; Atual; Nova; Erro }
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $atual = (Get-AkariAppInfo).Versao
    $r = [pscustomobject]@{ Disponivel = $false; Atual = $atual; Nova = $null; Erro = $null }
    $rel = Get-AkariLatestRelease
    if ($rel.Erro -or -not $rel.Versao) {
        $r.Erro = $rel.Erro
        if (-not $r.Erro) { $r.Erro = 'no version' }
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.atualizacao.erro' -Arguments @($r.Erro))
        return $r
    }
    $r.Nova = $rel.Versao
    $va = ConvertTo-AkariInternalVersion -Text $atual
    $vn = ConvertTo-AkariInternalVersion -Text $rel.Versao
    if ($null -ne $va -and $null -ne $vn) { $r.Disponivel = ($vn -gt $va) }
    else { $r.Disponivel = -not [string]::Equals([string]$atual, [string]$rel.Versao, [System.StringComparison]::OrdinalIgnoreCase) }
    if ($r.Disponivel) {
        Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.atualizacao.disponivel' -Arguments @($rel.Versao))
    } else {
        Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.atualizacao.atual' -Arguments @($atual))
    }
    return $r
}

function Test-AkariInternalUiThread {
    <#
    .SYNOPSIS
        True on the WPF UI thread, or when there is no WPF application (worker without WPF / tests).
    .OUTPUTS
        [bool] $false only when a WPF application exists and this is not its thread.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $tipo = 'System.Windows.Application' -as [type]
    if ($null -eq $tipo) { return $true }
    $app = $tipo::Current
    if ($null -eq $app) { return $true }
    return [bool]$app.Dispatcher.CheckAccess()
}

function Start-AkariUpdate {
    <#
    .SYNOPSIS
        Starts the update to the latest release; the UI closes the app afterwards.
    .DESCRIPTION
        UI thread only. Requires Test-AkariUpdate().Disponivel. Downloads bootstrap.ps1 of the
        latest release with the hash listed in its SHA256SUMS (errata 22.1 item 4) and starts
        it elevated in a new Windows PowerShell (absolute path) that first waits for this
        process to exit (the bootstrap takes the mutex). This function does not close any
        window: it returns FecharApp = $true and the caller (UI) closes the main window.
        In -DryRun only logs [simulacao].
    .OUTPUTS
        { Ok; FecharApp; Erro; Simulado }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $ErrorActionPreference = 'Stop'
    $r = [pscustomobject]@{ Ok = $false; FecharApp = $false; Erro = $null; Simulado = $false }
    try {
        if (-not (Test-AkariInternalUiThread)) { throw 'Start-AkariUpdate must run on the UI thread' }
        $teste = Test-AkariUpdate
        if (-not $teste.Disponivel) {
            $r.Erro = $teste.Erro
            if (-not $r.Erro) { $r.Erro = 'no update available' }
            return $r
        }
        $rel = Get-AkariLatestRelease
        if ($rel.Erro -or -not $rel.BootstrapUrl -or -not $rel.Sha256SumsUrl) {
            $motivo = $rel.Erro
            if (-not $motivo) { $motivo = 'bootstrap.ps1/SHA256SUMS missing in the release' }
            throw $motivo
        }
        if (-not ((Test-AkariShouldChange -Target $rel.Tag -Action 'update') -and $PSCmdlet.ShouldProcess($rel.Tag, 'update'))) {
            Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.atualizacao.iniciando' -Arguments @($rel.Versao)) -Simulado
            $r.Simulado = $true
            return $r
        }
        $hash = Get-AkariInternalSumHash -Text (Get-AkariInternalWebText -Url $rel.Sha256SumsUrl) -Name 'bootstrap.ps1'
        if (-not $hash) { throw 'bootstrap.ps1 not listed in SHA256SUMS' }
        $dest = Join-Path (Get-AkariPath -Name Tools) 'downloads\bootstrap.ps1'
        $d = Invoke-AkariDownload -Url $rel.BootstrapUrl -Destination $dest -Sha256 $hash
        if (-not $d.Ok) { $r.Erro = $d.Erro; return $r }
        $cmd = "Wait-Process -Id $PID -Timeout 120 -ErrorAction SilentlyContinue; & '" + $d.Caminho.Replace("'", "''") + "'"
        $argumentos = ConvertTo-AkariInternalArgumentString -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $cmd)
        Start-Process -FilePath (Get-AkariInternalPowerShellPath) -Verb RunAs -ArgumentList $argumentos
        Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.atualizacao.iniciando' -Arguments @($rel.Versao))
        $r.Ok = $true
        $r.FecharApp = $true
    } catch {
        $r.Erro = $_.Exception.Message
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.atualizacao.erro' -Arguments @($r.Erro))
    }
    return $r
}
