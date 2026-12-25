<#
Akari Optimizer v5 - bootstrap (the code that runs on "irm <url> | iex").

REQUIREMENT: the GitHub repository and its releases must be PUBLIC. "irm | iex" cannot
authenticate, so a private repository cannot be installed this way.

Official command (release copy: version and SHA256 stamped, no BOM):
    irm https://github.com/KhadaRyuuku/akari/releases/latest/download/bootstrap.ps1 | iex
Do not pipe the repository copy of this file ("raw.githubusercontent.com"): it has a UTF-8 BOM
(repository rule) and "iex" fails on a leading BOM.

Trust model (read before changing anything):
  * Stage 1 (this session, NOT elevated) only downloads to a temporary folder and checks the
    SHA256. It never extracts and never executes anything from the package.
  * Stage 2 is ONE elevated powershell.exe (absolute path, -EncodedCommand) that locks the ACL of
    %ProgramData%\Akari and its app\ folder (Administrators/SYSTEM full control, Users read and
    execute), reads the zip into memory, CHECKS THE SHA256 AGAIN on those bytes (no TOCTOU),
    extracts from that buffer (zip slip protected) into a temporary folder inside app\, swaps it
    in with renames and only then runs src\main.ps1.
  * The cache (app\<version>\) is reused only if DataRoot, app\ and the version folder are owned
    and writable by administrators only AND the hash marker matches. A user-writable folder is
    never trusted, whatever its marker says. AKARI_DATA_ROOT is NOT honored here.
  * Stamped copy (release asset): the SHA256 is stamped into this file by Compile.ps1. Anyone who
    can replace the release assets can replace this file too, so the stamp protects against a
    corrupted or tampered zip, not against a compromised release.
  * Unstamped copy (run from the repo): the hash comes from the SHA256SUMS asset of the SAME
    release. That is WEAKER (zip and hash come from one place); the screen says so. Use the
    stamped release copy.

This code runs inside the session of whoever pasted it: it never calls "exit"; it only returns.
Compile.ps1 replaces the two placeholders below; leave them untouched. No telemetry; the only
network calls go to github.com / api.github.com.
#>

$AkariBootStampVersion = '@@AKARI_VERSION@@'
$AkariBootStampSha256 = '@@AKARI_ZIP_SHA256@@'

# ---- shared by stage 1 and stage 2 (stage 2 is rebuilt from these definitions) ----------------

function Write-AkariBootMessage {
    <#
    .SYNOPSIS
        Writes one line to the console host (not to the pipeline).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Message,
        [switch]$IsError
    )
    if ($IsError) { $Host.UI.WriteErrorLine("Akari: $Message") } else { $Host.UI.WriteLine("Akari: $Message") }
}

function Get-AkariBootBytesHash {
    <#
    .SYNOPSIS
        SHA256 of a byte array as lowercase hex.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return ([System.BitConverter]::ToString($sha.ComputeHash($Bytes)) -replace '-', '').ToLowerInvariant() } finally { $sha.Dispose() }
}

function Test-AkariBootAclTrust {
    <#
    .SYNOPSIS
        True when an owner SID and a list of ACEs describe an administrators-only-writable object.
    .DESCRIPTION
        Rule items need Sid, Type (Allow/Deny) and Rights (FileSystemRights as int). Only SYSTEM,
        Administrators, TrustedInstaller and CREATOR OWNER may hold write-like rights.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$OwnerSid,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rule
    )
    $owners = @('S-1-5-18', 'S-1-5-32-544', 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
    if ($owners -notcontains $OwnerSid) { return $false }
    $writers = $owners + 'S-1-3-0'
    # WriteData, AppendData, WriteEA, DeleteSubdirectoriesAndFiles, WriteAttributes, Delete,
    # ChangePermissions, TakeOwnership, GenericAll, GenericWrite
    $writeMask = 2 -bor 4 -bor 16 -bor 64 -bor 256 -bor 65536 -bor 262144 -bor 524288 -bor 0x10000000 -bor 0x40000000
    foreach ($r in $Rule) {
        if ([string]$r.Type -ne 'Allow') { continue }
        if (([int]$r.Rights -band $writeMask) -ne 0 -and $writers -notcontains [string]$r.Sid) { return $false }
    }
    return $true
}

function Test-AkariBootFolderTrust {
    <#
    .SYNOPSIS
        True when a folder exists, is not a reparse point and only administrators can write to it.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $false }
        $item = Get-Item -LiteralPath $Path -Force
        if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { return $false }
        $acl = Get-Acl -LiteralPath $Path
        $owner = $acl.GetOwner([System.Security.Principal.SecurityIdentifier]).Value
        $rules = @()
        foreach ($r in $acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])) {
            $rules += [pscustomobject]@{ Sid = $r.IdentityReference.Value; Type = [string]$r.AccessControlType; Rights = [int]$r.FileSystemRights }
        }
        return (Test-AkariBootAclTrust -OwnerSid $owner -Rule $rules)
    } catch {
        return $false
    }
}

function Test-AkariBootCache {
    <#
    .SYNOPSIS
        True when app\<version> holds the expected package inside an administrators-only tree.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$DataRoot,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$Sha256
    )
    $appRoot = Join-Path $DataRoot 'app'
    $appDir = Join-Path $appRoot $Version
    foreach ($d in $DataRoot, $appRoot, $appDir) {
        if (-not (Test-AkariBootFolderTrust -Path $d)) { return $false }
    }
    $marker = Join-Path $appDir '.akari-package.sha256'
    if (-not (Test-Path -LiteralPath $marker -PathType Leaf)) { return $false }
    if (-not (Test-Path -LiteralPath (Join-Path $appDir 'src\main.ps1') -PathType Leaf)) { return $false }
    return (([System.IO.File]::ReadAllText($marker)).Trim() -eq $Sha256.ToLowerInvariant())
}

# ---- stage 2 (runs elevated; serialized into -EncodedCommand) ---------------------------------

function Get-AkariBootLockedAcl {
    <#
    .SYNOPSIS
        Builds the ACL used for the trusted folders: owned by Administrators, no inheritance,
        admins/SYSTEM full, Users read.
    #>
    [CmdletBinding()]
    param()
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $inherit = [System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit
    $none = [System.Security.AccessControl.PropagationFlags]::None
    $allow = [System.Security.AccessControl.AccessControlType]::Allow
    foreach ($spec in @(@('S-1-5-18', 'FullControl'), @('S-1-5-32-544', 'FullControl'), @('S-1-5-32-545', 'ReadAndExecute'))) {
        $sid = New-Object System.Security.Principal.SecurityIdentifier($spec[0])
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($sid, $spec[1], $inherit, $none, $allow)))
    }
    $acl.SetOwner((New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')))
    return $acl
}

function Protect-AkariBootFolder {
    <#
    .SYNOPSIS
        Applies the locked ACL and the Administrators owner to a folder, in ONE Set-Acl.
    .DESCRIPTION
        Set-Acl writes the whole descriptor. A second call with an object that only has the owner
        replaces the locked rules with the inherited ones, and the trust check then refuses the folder.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Path)
    if (-not $PSCmdlet.ShouldProcess($Path, 'lock ACL')) { return }
    Set-Acl -LiteralPath $Path -AclObject (Get-AkariBootLockedAcl) -ErrorAction Stop
}

function Remove-AkariBootDownload {
    <#
    .SYNOPSIS
        Deletes the downloaded zip and the temporary folder stage 1 made for it (only when empty).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$ZipPath)
    if (-not $ZipPath -or -not $PSCmdlet.ShouldProcess($ZipPath, 'delete')) { return }
    try {
        [System.IO.File]::Delete($ZipPath)
        $dir = Split-Path -Parent $ZipPath
        if ((Split-Path -Leaf $dir) -match '^akari-boot-[0-9a-f]{32}\z') { [System.IO.Directory]::Delete($dir) }
    } catch {
        $null = $_
    }
}

function Resolve-AkariBootEntryPath {
    <#
    .SYNOPSIS
        Maps a zip entry name to a full path inside Root; throws on zip slip attempts.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$Name
    )
    if ($Name.Contains(':') -or $Name.StartsWith('/') -or $Name.StartsWith('\')) { throw "unsafe zip entry '$Name'" }
    $rel = $Name.Replace('/', '\')
    foreach ($seg in $rel.Split('\')) { if ($seg -eq '..') { throw "unsafe zip entry '$Name'" } }
    $rootFull = [System.IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $full = [System.IO.Path]::GetFullPath((Join-Path $rootFull $rel))
    if (-not $full.StartsWith($rootFull, [System.StringComparison]::OrdinalIgnoreCase)) { throw "unsafe zip entry '$Name'" }
    return $full
}

function Expand-AkariBootBuffer {
    <#
    .SYNOPSIS
        Extracts a zip held in memory into a new folder, with zip slip and size limits.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][byte[]]$Bytes,
        [Parameter(Mandatory)][string]$Destination
    )
    Add-Type -AssemblyName System.IO.Compression
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    $ms = New-Object System.IO.MemoryStream(, $Bytes)
    $zip = New-Object System.IO.Compression.ZipArchive($ms, [System.IO.Compression.ZipArchiveMode]::Read)
    try {
        if ($zip.Entries.Count -gt 20000) { throw 'the package has too many entries' }
        $total = [int64]0
        foreach ($e in $zip.Entries) { $total += $e.Length }
        if ($total -gt 1GB) { throw 'the package is too large' }
        foreach ($e in $zip.Entries) {
            $target = Resolve-AkariBootEntryPath -Root $Destination -Name $e.FullName
            if ($e.FullName.EndsWith('/') -or $e.FullName.EndsWith('\')) {
                New-Item -ItemType Directory -Force -Path $target | Out-Null
                continue
            }
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
            $in = $e.Open()
            try {
                $out = [System.IO.File]::Open($target, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
                try { $in.CopyTo($out) } finally { $out.Dispose() }
            } finally {
                $in.Dispose()
            }
        }
    } finally {
        $zip.Dispose()
        $ms.Dispose()
    }
}

function Invoke-AkariBootMain {
    <#
    .SYNOPSIS
        Runs the app entry point inside this (elevated, STA) session.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    & $Path
}

function Invoke-AkariBootElevated {
    <#
    .SYNOPSIS
        Stage 2: lock the folders, re-verify the zip bytes, extract atomically and run main.ps1.
    .DESCRIPTION
        Returns $true when main.ps1 was started. ZipPath may be empty when the trusted cache is
        expected to be valid. DataRoot defaults to %ProgramData%\Akari (tests only override it).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$Sha256,
        [string]$ZipPath,
        [string]$DataRoot
    )
    $ErrorActionPreference = 'Stop'
    try {
        if ($Version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?\z') { throw "invalid version '$Version'" }
        if ($Sha256 -notmatch '^[0-9a-fA-F]{64}\z') { throw 'invalid SHA256' }
        $Sha256 = $Sha256.ToLowerInvariant()
        if (-not $DataRoot) { $DataRoot = Join-Path $env:ProgramData 'Akari' }
        $appRoot = Join-Path $DataRoot 'app'
        $appDir = Join-Path $appRoot $Version

        foreach ($d in $DataRoot, $appRoot) {
            New-Item -ItemType Directory -Force -Path $d | Out-Null
            Protect-AkariBootFolder -Path $d
            if (-not (Test-AkariBootFolderTrust -Path $d)) { throw "could not make '$d' administrators-only" }
        }

        if (Test-AkariBootCache -DataRoot $DataRoot -Version $Version -Sha256 $Sha256) {
            Write-AkariBootMessage "version $Version is already installed in a trusted folder; using it."
        } else {
            if (-not $ZipPath) { throw 'the installed copy is missing or not trusted and no package was supplied' }
            $bytes = [System.IO.File]::ReadAllBytes($ZipPath)
            $actual = Get-AkariBootBytesHash -Bytes $bytes
            if ($actual -ne $Sha256) { throw "SHA256 mismatch (expected $Sha256, got $actual). Nothing was extracted or executed." }
            Write-AkariBootMessage 'SHA256 verified on the bytes about to be extracted. Extracting...'
            $temp = Join-Path $appRoot ('.tmp-' + [guid]::NewGuid().ToString('N'))
            $old = Join-Path $appRoot ('.old-' + [guid]::NewGuid().ToString('N'))
            try {
                Expand-AkariBootBuffer -Bytes $bytes -Destination $temp
                if (-not (Test-Path -LiteralPath (Join-Path $temp 'src\main.ps1') -PathType Leaf)) { throw 'the package does not contain src\main.ps1' }
                [System.IO.File]::WriteAllText((Join-Path $temp '.akari-package.sha256'), $Sha256, (New-Object System.Text.UTF8Encoding($false)))
                $moved = $false
                if (Test-Path -LiteralPath $appDir) { [System.IO.Directory]::Move($appDir, $old); $moved = $true }
                try {
                    [System.IO.Directory]::Move($temp, $appDir)
                } catch {
                    if ($moved -and -not (Test-Path -LiteralPath $appDir)) { [System.IO.Directory]::Move($old, $appDir) }
                    throw
                }
            } finally {
                foreach ($p in $temp, $old) {
                    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
                }
            }
            if (-not (Test-AkariBootFolderTrust -Path $appDir)) { throw "the extracted folder '$appDir' is not administrators-only" }
            Remove-AkariBootDownload -ZipPath $ZipPath
        }
        Invoke-AkariBootMain -Path (Join-Path $appDir 'src\main.ps1')
        return $true
    } catch {
        Write-AkariBootMessage "stage 2 failed: $($_.Exception.Message)" -IsError
        Remove-AkariBootDownload -ZipPath $ZipPath
        return $false
    }
}

# ---- stage 1 (this session, not elevated) -----------------------------------------------------

function Get-AkariBootWebErrorText {
    <#
    .SYNOPSIS
        Turns a web exception into a message that says what to do.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][object]$Exception,
        [Parameter(Mandatory)][string]$Url
    )
    $code = 0
    try { if ($Exception.Response) { $code = [int]$Exception.Response.StatusCode } } catch { $code = 0 }
    if ($code -eq 404) { return "not found (404): $Url. The release does not exist yet, or the repository is private. 'irm | iex' needs a public repository with a published release." }
    if ($code -eq 401 -or $code -eq 403) { return "access denied ($code): $Url. The repository is private, or GitHub is rate limiting this address. Try again later." }
    return "request failed for ${Url}: $($Exception.Message)"
}

function Save-AkariBootFile {
    <#
    .SYNOPSIS
        Downloads an https URL to a file (no progress bar, generic user agent, timeout).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('^https://')][string]$Url,
        [Parameter(Mandatory)][string]$Path
    )
    $ProgressPreference = 'SilentlyContinue'
    try {
        Invoke-WebRequest -Uri $Url -OutFile $Path -UseBasicParsing -UserAgent 'akari-optimizer-bootstrap' -TimeoutSec 600
    } catch {
        throw (Get-AkariBootWebErrorText -Exception $_.Exception -Url $Url)
    }
}

function Get-AkariBootHash {
    <#
    .SYNOPSIS
        SHA256 of a file as lowercase hex.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-AkariBootRelease {
    <#
    .SYNOPSIS
        Resolves what to install: version, zip URL, expected zip SHA256 and whether it is stamped.
    #>
    [CmdletBinding()]
    param(
        [string]$StampVersion,
        [string]$StampSha256,
        [Parameter(Mandatory)][string]$Repo,
        [Parameter(Mandatory)][string]$WorkDir
    )

    $versionPattern = '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?\z'
    if ($StampVersion -match '^[0-9]+\.') {
        if ($StampVersion -notmatch $versionPattern) { throw "Invalid stamped version '$StampVersion'." }
        if ($StampSha256 -notmatch '^[0-9a-fA-F]{64}\z') { throw 'Invalid stamped SHA256.' }
        return [pscustomobject]@{
            Version = $StampVersion
            ZipUrl  = "https://github.com/$Repo/releases/download/v$StampVersion/akari-v5.zip"
            Sha256  = $StampSha256.ToLowerInvariant()
            Stamped = $true
        }
    }

    Write-AkariBootMessage 'WARNING: this copy has no stamped hash. The hash will come from the SHA256SUMS of the same release (weaker). Use the release copy of bootstrap.ps1.'
    $apiUrl = "https://api.github.com/repos/$Repo/releases/latest"
    try {
        $release = Invoke-RestMethod -Uri $apiUrl -UseBasicParsing -UserAgent 'akari-optimizer-bootstrap' -Headers @{ Accept = 'application/vnd.github+json' } -TimeoutSec 30
    } catch {
        throw (Get-AkariBootWebErrorText -Exception $_.Exception -Url $apiUrl)
    }
    $tag = [string]$release.tag_name
    $version = $tag -replace '^v', ''
    if ($version -notmatch $versionPattern) { throw "Unexpected release tag '$tag'." }

    $prefix = "https://github.com/$Repo/releases/download/"
    $zipAsset = @($release.assets | Where-Object { $_.name -eq 'akari-v5.zip' }) | Select-Object -First 1
    $sumsAsset = @($release.assets | Where-Object { $_.name -eq 'SHA256SUMS' }) | Select-Object -First 1
    if (-not $zipAsset -or -not $sumsAsset) { throw "Release $tag has no akari-v5.zip and SHA256SUMS assets." }
    foreach ($asset in $zipAsset, $sumsAsset) {
        if (([string]$asset.browser_download_url) -notlike "$prefix*") { throw "Unexpected asset URL '$($asset.browser_download_url)'." }
    }

    $sumsPath = Join-Path $WorkDir 'SHA256SUMS'
    Save-AkariBootFile -Url $sumsAsset.browser_download_url -Path $sumsPath
    $expected = $null
    foreach ($line in [System.IO.File]::ReadAllLines($sumsPath)) {
        if ($line -match '^([0-9a-fA-F]{64})\s+\*?(.+?)\s*\z' -and $Matches[2] -eq 'akari-v5.zip') { $expected = $Matches[1].ToLowerInvariant() }
    }
    if (-not $expected) { throw 'SHA256SUMS has no entry for akari-v5.zip.' }

    return [pscustomobject]@{ Version = $version; ZipUrl = [string]$zipAsset.browser_download_url; Sha256 = $expected; Stamped = $false }
}

function Get-AkariBootPowerShellPath {
    <#
    .SYNOPSIS
        Absolute path of Windows PowerShell 5.1.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return (Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe')
}

function Get-AkariBootStageTwoCommand {
    <#
    .SYNOPSIS
        Builds the -EncodedCommand text of stage 2 from the stage 2 function definitions.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$Sha256,
        [string]$ZipPath,
        [string]$DataRoot
    )
    $names = 'Write-AkariBootMessage', 'Get-AkariBootBytesHash', 'Test-AkariBootAclTrust', 'Test-AkariBootFolderTrust',
    'Test-AkariBootCache', 'Get-AkariBootLockedAcl', 'Protect-AkariBootFolder', 'Remove-AkariBootDownload', 'Resolve-AkariBootEntryPath',
    'Expand-AkariBootBuffer', 'Invoke-AkariBootMain', 'Invoke-AkariBootElevated'
    $text = New-Object System.Text.StringBuilder
    # before any cmdlet: the default module list starts in Documents, which any program of the user can write to
    [void]$text.AppendLine('$env:PSModulePath = [IO.Path]::Combine($PSHOME, ''Modules'')')
    foreach ($n in $names) {
        $body = (Get-Item -LiteralPath "Function:\$n").ScriptBlock.ToString()
        # drop comments and indentation: the whole command must stay far below the 32767 character limit
        $parseErrors = $null
        $tokens = [System.Management.Automation.PSParser]::Tokenize($body, [ref]$parseErrors)
        foreach ($c in @($tokens | Where-Object { $_.Type -eq 'Comment' } | Sort-Object Start -Descending)) {
            $body = $body.Remove($c.Start, $c.Length)
        }
        $body = $body -replace '(?m)^[ \t]+', '' -replace '(\r?\n)(\s*\r?\n)+', '$1'
        [void]$text.AppendLine("function $n {$body}")
    }
    $q = { param($s) "'" + $s.Replace("'", "''") + "'" }
    $call = "`$ok = Invoke-AkariBootElevated -Version $(& $q $Version) -Sha256 $(& $q $Sha256)"
    if ($ZipPath) { $call += " -ZipPath $(& $q $ZipPath)" }
    if ($DataRoot) { $call += " -DataRoot $(& $q $DataRoot)" }
    [void]$text.AppendLine($call)
    [void]$text.AppendLine('if (-not $ok) { Start-Sleep -Seconds 20 }')
    return $text.ToString()
}

function Invoke-AkariBoot {
    <#
    .SYNOPSIS
        Stage 1: download and verify (or find a trusted cache), then start the elevated stage 2.
    .DESCRIPTION
        Returns $true when stage 2 was started, $false otherwise (a message explains why).
        Never calls exit.
    .PARAMETER StampVersion
        Version stamped by Compile.ps1 (empty/placeholder = ask the releases API).
    .PARAMETER StampSha256
        Zip SHA256 stamped by Compile.ps1.
    .PARAMETER DataRoot
        Tests only. Default and production value: %ProgramData%\Akari.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [string]$StampVersion,
        [string]$StampSha256,
        [string]$DataRoot
    )

    $ErrorActionPreference = 'Stop'
    $repo = 'KhadaRyuuku/akari'
    $oldProtocol = [Net.ServicePointManager]::SecurityProtocol
    $work = $null
    $zipPath = ''
    $launched = $false
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        if (-not $DataRoot) { $DataRoot = Join-Path $env:ProgramData 'Akari' }
        $work = Join-Path ([System.IO.Path]::GetTempPath()) ('akari-boot-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path $work | Out-Null

        $plan = Get-AkariBootRelease -StampVersion $StampVersion -StampSha256 $StampSha256 -Repo $repo -WorkDir $work

        if (Test-AkariBootCache -DataRoot $DataRoot -Version $plan.Version -Sha256 $plan.Sha256) {
            Write-AkariBootMessage "version $($plan.Version) is already installed in a trusted folder."
        } else {
            $zipPath = Join-Path $work 'akari-v5.zip'
            Write-AkariBootMessage "downloading version $($plan.Version)..."
            Save-AkariBootFile -Url $plan.ZipUrl -Path $zipPath
            $actual = Get-AkariBootHash -Path $zipPath
            if ($actual -ne $plan.Sha256) {
                Write-AkariBootMessage "SHA256 mismatch (expected $($plan.Sha256), got $actual). Nothing was extracted or executed." -IsError
                return $false
            }
            Write-AkariBootMessage 'SHA256 verified. It is checked again, elevated, right before extraction.'
        }

        $dataRootArg = ''
        if ($PSBoundParameters.ContainsKey('DataRoot')) { $dataRootArg = $DataRoot }
        $command = Get-AkariBootStageTwoCommand -Version $plan.Version -Sha256 $plan.Sha256 -ZipPath $zipPath -DataRoot $dataRootArg
        $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($command))
        try {
            Start-Process -FilePath (Get-AkariBootPowerShellPath) -Verb RunAs -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-EncodedCommand', $encoded
        } catch {
            Write-AkariBootMessage 'administrator permission was not granted (UAC was declined or failed). Akari was not started. Run the command again and accept the prompt.' -IsError
            return $false
        }
        $launched = $true
        Write-AkariBootMessage 'started the elevated installer.'
        return $true
    } catch {
        Write-AkariBootMessage "could not prepare the app: $($_.Exception.Message)" -IsError
        return $false
    } finally {
        [Net.ServicePointManager]::SecurityProtocol = $oldProtocol
        # after a successful launch stage 2 owns (and deletes) the downloaded zip and its folder
        if ((-not $launched -or -not $zipPath) -and $work -and (Test-Path -LiteralPath $work)) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

if ($env:AKARI_BOOTSTRAP_NORUN -ne '1') {
    try {
        $null = Invoke-AkariBoot -StampVersion $AkariBootStampVersion -StampSha256 $AkariBootStampSha256
    } finally {
        # leave nothing behind in the session of whoever pasted the command (exact names only)
        foreach ($AkariBootName in 'Write-AkariBootMessage', 'Get-AkariBootBytesHash', 'Test-AkariBootAclTrust', 'Test-AkariBootFolderTrust',
            'Test-AkariBootCache', 'Get-AkariBootLockedAcl', 'Protect-AkariBootFolder', 'Remove-AkariBootDownload', 'Resolve-AkariBootEntryPath',
            'Expand-AkariBootBuffer', 'Invoke-AkariBootMain', 'Invoke-AkariBootElevated', 'Get-AkariBootWebErrorText',
            'Save-AkariBootFile', 'Get-AkariBootHash', 'Get-AkariBootRelease', 'Get-AkariBootPowerShellPath',
            'Get-AkariBootStageTwoCommand', 'Invoke-AkariBoot') {
            Remove-Item -LiteralPath "Function:\$AkariBootName" -ErrorAction SilentlyContinue
        }
        Remove-Variable -Name AkariBootStampVersion, AkariBootStampSha256, AkariBootName -ErrorAction SilentlyContinue
    }
}
