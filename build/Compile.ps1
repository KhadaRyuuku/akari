#Requires -Version 5.1
<#
.SYNOPSIS
    Builds the release artifacts: dist/akari-v5.zip, dist/SHA256SUMS and dist/bootstrap.ps1.

.DESCRIPTION
    1. Validates the sources: src/main.ps1 must exist, Format-AkariFiles.ps1 -Check must pass and
       assets/tools/ must not contain committed binaries (they come only from tool.json, D-006).
    2. Stages src/, config/, i18n/, assets/, LICENSE and README.md (never legacy/, design/,
       tests/, build/, .github/ or docs/; also skips Thumbs.db, desktop.ini, .DS_Store, .gitkeep,
       *.log, *.tmp and reparse points).
    3. For every assets/tools/<folder>/tool.json (unless -SkipTools): downloads the pinned zip,
       fails the build when the SHA256 differs, extracts it into assets/tools/<folder>/ inside the
       package and writes LICENSE.txt next to it (D-006). licencaUrl must be https; when the
       optional licencaSha256 is present the downloaded license text must match it.
    4. Writes a deterministic zip (sorted entries, forward slashes, fixed timestamps).
    5. Writes dist/SHA256SUMS (sha256sum format) for the zip and the stamped bootstrap.
    6. Writes dist/bootstrap.ps1: the root bootstrap.ps1 with the version and the zip SHA256
       stamped over the @@AKARI_VERSION@@ / @@AKARI_ZIP_SHA256@@ placeholders. The release copy is
       written WITHOUT a BOM on purpose: "irm | iex" breaks on a leading BOM (verified on 5.1).

    Everything is built in <OutDir>\_work and moved to <OutDir> only when the whole build
    succeeded, so a failed build never leaves a mix of old and new files.

    With -SkipTools and at least one tool.json in the repo the package would lack binaries: only
    the zip and NOT-RELEASABLE.txt are written (no stamped bootstrap, no SHA256SUMS).

    Release flow: run this script, then upload the three files of dist/ to the GitHub release
    v<Version> (draft first; the owner publishes).

.PARAMETER Version
    Release version (x.y.z[-suffix]). Default 5.1.0.

.PARAMETER OutDir
    Output folder. Default <repo>\dist.

.PARAMETER SkipTools
    Do not download third-party tools (smoke test / CI).

.PARAMETER SkipFormatCheck
    Skip the Format-AkariFiles.ps1 -Check validation (tests only; never use for a release).

.PARAMETER RepoRoot
    Repository root. Default: parent of this script folder (override is for tests).

.EXAMPLE
    .\build\Compile.ps1 -Version 5.1.0

.EXAMPLE
    .\build\Compile.ps1 -SkipTools
#>
[CmdletBinding()]
param(
    [ValidateScript({
            if ($_ -match '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?\z') { return $true }
            throw "Version '$_' is not valid. Use x.y.z or x.y.z-suffix, for example 5.1.0."
        })]
    [string]$Version = '5.1.0',

    [string]$OutDir,

    [switch]$SkipTools,

    [switch]$SkipFormatCheck,

    [string]$RepoRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# $PSScriptRoot is empty inside param() defaults under "powershell -File" (5.1)
if (-not $RepoRoot) { $RepoRoot = Split-Path -Parent $PSScriptRoot }
$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).ProviderPath.TrimEnd('\')
if (-not $OutDir) { $OutDir = Join-Path $RepoRoot 'dist' }

$zipName = 'akari-v5.zip'
$includeDirs = @('src', 'config', 'i18n', 'assets')
$includeFiles = @('LICENSE', 'README.md')
$excludedNames = @('.gitkeep', 'Thumbs.db', 'desktop.ini', '.DS_Store')
$excludedPatterns = @('*.log', '*.tmp')
$binaryExtensions = @('.exe', '.dll', '.msi', '.sys', '.scr', '.com')
$placeholderVersion = '@@AKARI_VERSION@@'
$placeholderSha = '@@AKARI_ZIP_SHA256@@'
$releaseNames = @('akari-v5.zip', 'bootstrap.ps1', 'SHA256SUMS', 'NOT-RELEASABLE.txt')

function Write-AkariBuildMessage {
    <#
    .SYNOPSIS
        Writes a build progress line to the host (not to the pipeline).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Message)
    $Host.UI.WriteLine("[compile] $Message")
}

function Get-AkariBuildFile {
    <#
    .SYNOPSIS
        Lists the files of a tree, skipping reparse points and the excluded names.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root)

    $pending = New-Object System.Collections.Generic.Stack[string]
    $pending.Push($Root)
    while ($pending.Count -gt 0) {
        $dir = $pending.Pop()
        foreach ($item in @(Get-ChildItem -LiteralPath $dir -Force)) {
            if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }
            if ($item.PSIsContainer) { $pending.Push($item.FullName); continue }
            if ($excludedNames -contains $item.Name) { continue }
            $skip = $false
            foreach ($pattern in $excludedPatterns) { if ($item.Name -like $pattern) { $skip = $true } }
            if (-not $skip) { $item }
        }
    }
}

function Test-AkariBuildSource {
    <#
    .SYNOPSIS
        Fails with a clear message when the repository is not ready to be packaged.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [switch]$SkipFormat
    )

    $main = Join-Path $Root 'src\main.ps1'
    if (-not (Test-Path -LiteralPath $main -PathType Leaf)) {
        throw "src\main.ps1 not found in '$Root'. The app entry point is missing; nothing to package."
    }
    foreach ($name in $includeDirs) {
        if (-not (Test-Path -LiteralPath (Join-Path $Root $name) -PathType Container)) {
            throw "Required folder '$name' not found in '$Root'."
        }
    }
    foreach ($name in $includeFiles) {
        if (-not (Test-Path -LiteralPath (Join-Path $Root $name) -PathType Leaf)) {
            throw "Required file '$name' not found in '$Root'."
        }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $Root 'bootstrap.ps1') -PathType Leaf)) {
        throw "bootstrap.ps1 not found in '$Root'."
    }

    $tools = Join-Path $Root 'assets\tools'
    if (Test-Path -LiteralPath $tools -PathType Container) {
        $binaries = @(Get-AkariBuildFile -Root $tools | Where-Object { $binaryExtensions -contains $_.Extension.ToLowerInvariant() })
        if ($binaries.Count -gt 0) {
            $list = ($binaries | ForEach-Object { $_.FullName.Substring($Root.Length).TrimStart('\') }) -join ', '
            throw "Binaries must not be committed under assets\tools (they come from tool.json): $list"
        }
    }

    if ($SkipFormat) { return }
    $format = Join-Path $PSScriptRoot 'Format-AkariFiles.ps1'
    if (-not (Test-Path -LiteralPath $format -PathType Leaf)) {
        throw "Format-AkariFiles.ps1 not found next to Compile.ps1 ('$format')."
    }
    Set-Variable -Name LASTEXITCODE -Scope Global -Value 0
    $out = @(& $format -Check -Path $Root)
    if ($LASTEXITCODE -ne 0) {
        throw ("Format-AkariFiles.ps1 -Check failed. Run build\Format-AkariFiles.ps1 and fix the rest:`r`n" + ($out -join "`r`n"))
    }
}

function Copy-AkariBuildTree {
    <#
    .SYNOPSIS
        Copies a folder tree into the staging area (excluded names and reparse points skipped).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$Destination
    )

    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    $srcFull = (Resolve-Path -LiteralPath $Source).ProviderPath.TrimEnd('\')
    foreach ($file in @(Get-AkariBuildFile -Root $srcFull)) {
        $rel = $file.FullName.Substring($srcFull.Length).TrimStart('\')
        $target = Join-Path $Destination $rel
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
        Copy-Item -LiteralPath $file.FullName -Destination $target -Force
    }
}

function Read-AkariBuildTool {
    <#
    .SYNOPSIS
        Reads and validates an assets/tools/<folder>/tool.json.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $text = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    try { $tool = $text | ConvertFrom-Json } catch { throw "Invalid JSON in '$Path': $($_.Exception.Message)" }
    foreach ($field in 'id', 'nome', 'versao', 'url', 'sha256', 'exe', 'licenca', 'site') {
        if (-not ($tool.PSObject.Properties.Name -contains $field) -or [string]::IsNullOrWhiteSpace([string]$tool.$field)) {
            throw "tool.json '$Path' is missing the field '$field'."
        }
    }
    if ($tool.url -notmatch '^https://[^\s]+\.zip\z') { throw "tool.json '$Path': url must be an https .zip link." }
    if ($tool.sha256 -notmatch '^[a-fA-F0-9]{64}\z') { throw "tool.json '$Path': sha256 must be 64 hex characters." }
    if ($tool.exe -match '(^|[\\/])\.\.([\\/]|$)' -or $tool.exe -match '^[\\/]|:') { throw "tool.json '$Path': exe must be a relative path inside the zip." }
    if ($tool.PSObject.Properties.Name -contains 'licencaUrl' -and -not [string]::IsNullOrWhiteSpace([string]$tool.licencaUrl)) {
        if ($tool.licencaUrl -notmatch '^https://[^\s]+\z') { throw "tool.json '$Path': licencaUrl must be an https link." }
    }
    if ($tool.PSObject.Properties.Name -contains 'licencaSha256' -and -not [string]::IsNullOrWhiteSpace([string]$tool.licencaSha256)) {
        if ($tool.licencaSha256 -notmatch '^[a-fA-F0-9]{64}\z') { throw "tool.json '$Path': licencaSha256 must be 64 hex characters." }
    }
    return $tool
}

function Save-AkariBuildFile {
    <#
    .SYNOPSIS
        Downloads an https URL to a file (TLS 1.2, no progress bar, timeout).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Url,
        [Parameter(Mandatory)][string]$Path
    )
    $oldProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        for ($try = 1; $true; $try++) {
            try {
                Invoke-WebRequest -Uri $Url -OutFile $Path -UseBasicParsing -UserAgent 'akari-optimizer-build' -TimeoutSec 600
                break
            } catch {
                # A server error or a dropped connection passes; the SHA256 is still checked by the caller
                if ($try -ge 4) { throw }
                Write-AkariBuildMessage "download failed ($($_.Exception.Message.Trim())), trying again ($try of 3)"
                Start-Sleep -Seconds (5 * $try)
            }
        }
    } finally {
        $ProgressPreference = $oldProgress
    }
}

function Add-AkariBuildTool {
    <#
    .SYNOPSIS
        Downloads one pinned tool, verifies its SHA256 and extracts it into the staging folder.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ToolJson,
        [Parameter(Mandatory)][string]$StageToolDir,
        [Parameter(Mandatory)][string]$WorkDir
    )

    $tool = Read-AkariBuildTool -Path $ToolJson
    $folder = Split-Path -Leaf (Split-Path -Parent $ToolJson)
    New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
    $zipPath = Join-Path $WorkDir "$folder.zip"

    Write-AkariBuildMessage "tool $($tool.nome) $($tool.versao): downloading $($tool.url)"
    Save-AkariBuildFile -Url $tool.url -Path $zipPath

    $actual = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $tool.sha256.ToLowerInvariant()) {
        throw "SHA256 mismatch for tool '$($tool.id)': expected $($tool.sha256.ToLowerInvariant()) but got $actual ($($tool.url))."
    }

    New-Item -ItemType Directory -Force -Path $StageToolDir | Out-Null
    Expand-Archive -LiteralPath $zipPath -DestinationPath $StageToolDir -Force

    $exePath = Join-Path $StageToolDir ($tool.exe -replace '/', '\')
    if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
        throw "Tool '$($tool.id)': '$($tool.exe)' was not found inside the downloaded zip."
    }

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("$($tool.nome) $($tool.versao)")
    $lines.Add("License: $($tool.licenca)")
    $lines.Add("Site: $($tool.site)")
    $lines.Add("Source: $($tool.url)")
    $lines.Add("SHA256: $($tool.sha256.ToLowerInvariant())")
    $hasUrl = $tool.PSObject.Properties.Name -contains 'licencaUrl' -and -not [string]::IsNullOrWhiteSpace([string]$tool.licencaUrl)
    if ($hasUrl) {
        $lines.Add("License text: $($tool.licencaUrl)")
        $licPath = Join-Path $WorkDir "$folder.license"
        Save-AkariBuildFile -Url $tool.licencaUrl -Path $licPath
        $hasPin = $tool.PSObject.Properties.Name -contains 'licencaSha256' -and -not [string]::IsNullOrWhiteSpace([string]$tool.licencaSha256)
        if ($hasPin) {
            $licActual = (Get-FileHash -LiteralPath $licPath -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($licActual -ne $tool.licencaSha256.ToLowerInvariant()) {
                throw "License text SHA256 mismatch for tool '$($tool.id)': expected $($tool.licencaSha256.ToLowerInvariant()) but got $licActual."
            }
        }
        $lines.Add('')
        $lines.Add(([System.IO.File]::ReadAllText($licPath, [System.Text.Encoding]::UTF8)).TrimEnd())
    }
    $licenseText = ($lines -join "`r`n") + "`r`n"
    [System.IO.File]::WriteAllText((Join-Path $StageToolDir 'LICENSE.txt'), $licenseText, (New-Object System.Text.UTF8Encoding($false)))
}

function New-AkariBuildZip {
    <#
    .SYNOPSIS
        Writes a deterministic zip of a staging folder (sorted entries, "/" separators, fixed time).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$StageDir,
        [Parameter(Mandatory)][string]$ZipPath
    )

    Add-Type -AssemblyName System.IO.Compression
    $stageFull = (Resolve-Path -LiteralPath $StageDir).ProviderPath.TrimEnd('\')
    $sorted = New-Object System.Collections.Generic.List[object]
    foreach ($f in @(Get-ChildItem -LiteralPath $stageFull -Recurse -File -Force)) {
        $sorted.Add([pscustomobject]@{ Entry = $f.FullName.Substring($stageFull.Length).TrimStart('\').Replace('\', '/'); Path = $f.FullName })
    }
    # ordinal ordering (culture independent) keeps the zip byte-identical between runs
    $sorted.Sort([System.Comparison[object]] { param($x, $y) [string]::CompareOrdinal($x.Entry, $y.Entry) })

    if (-not $PSCmdlet.ShouldProcess($ZipPath, 'write zip')) { return }
    if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
    $stamp = New-Object System.DateTimeOffset(2020, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
    $fs = [System.IO.File]::Open($ZipPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
    try {
        $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false)
        try {
            foreach ($f in $sorted) {
                $entry = $zip.CreateEntry($f.Entry, [System.IO.Compression.CompressionLevel]::Optimal)
                $entry.LastWriteTime = $stamp
                $es = $entry.Open()
                try {
                    $in = [System.IO.File]::OpenRead($f.Path)
                    try { $in.CopyTo($es) } finally { $in.Dispose() }
                } finally {
                    $es.Dispose()
                }
            }
        } finally {
            $zip.Dispose()
        }
    } finally {
        $fs.Dispose()
    }
}

function Get-AkariBuildHash {
    <#
    .SYNOPSIS
        Returns the SHA256 of a file as lowercase hex.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

# ---- main ----------------------------------------------------------------------------------

Write-AkariBuildMessage "version $Version, repo $RepoRoot"
Test-AkariBuildSource -Root $RepoRoot -SkipFormat:$SkipFormatCheck

$bootstrapSource = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'bootstrap.ps1'), [System.Text.Encoding]::UTF8)
foreach ($ph in $placeholderVersion, $placeholderSha) {
    $count = ([regex]::Matches($bootstrapSource, [regex]::Escape($ph))).Count
    if ($count -ne 1) { throw "bootstrap.ps1 must contain the placeholder $ph exactly once (found $count)." }
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = (Resolve-Path -LiteralPath $OutDir).ProviderPath.TrimEnd('\')
$work = Join-Path $OutDir '_work'
if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
$stage = Join-Path $work 'stage'
$built = Join-Path $work 'out'
New-Item -ItemType Directory -Force -Path $stage, $built | Out-Null

try {
    foreach ($name in $includeDirs) {
        Copy-AkariBuildTree -Source (Join-Path $RepoRoot $name) -Destination (Join-Path $stage $name)
    }
    foreach ($name in $includeFiles) {
        Copy-Item -LiteralPath (Join-Path $RepoRoot $name) -Destination (Join-Path $stage $name) -Force
    }

    $toolsRoot = Join-Path $RepoRoot 'assets\tools'
    $toolJsons = @()
    if (Test-Path -LiteralPath $toolsRoot -PathType Container) {
        $toolJsons = @(Get-ChildItem -LiteralPath $toolsRoot -Directory | Sort-Object Name |
                ForEach-Object { Join-Path $_.FullName 'tool.json' } | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })
    }
    $releasable = $true
    if ($SkipTools) {
        if ($toolJsons.Count -gt 0) {
            $releasable = $false
            Write-AkariBuildMessage "-SkipTools: $($toolJsons.Count) tool(s) NOT embedded. The package is not releasable."
        }
    } else {
        foreach ($tj in $toolJsons) {
            $folder = Split-Path -Leaf (Split-Path -Parent $tj)
            Add-AkariBuildTool -ToolJson $tj -StageToolDir (Join-Path $stage "assets\tools\$folder") -WorkDir (Join-Path $work 'downloads')
        }
    }

    New-AkariBuildZip -StageDir $stage -ZipPath (Join-Path $built $zipName)
    $zipSha = Get-AkariBuildHash -Path (Join-Path $built $zipName)
    Write-AkariBuildMessage "$zipName sha256 $zipSha"

    if ($releasable) {
        $stamped = $bootstrapSource.Replace($placeholderVersion, $Version).Replace($placeholderSha, $zipSha)
        if ($stamped -match '@@AKARI_') { throw 'Unreplaced @@AKARI_ placeholder left in the stamped bootstrap.' }
        if ($stamped -match '[^\x00-\x7F]') { throw 'The stamped bootstrap contains non-ASCII characters.' }
        $bootstrapOut = Join-Path $built 'bootstrap.ps1'
        [System.IO.File]::WriteAllText($bootstrapOut, $stamped, (New-Object System.Text.UTF8Encoding($false)))

        $sums = @(
            ('{0}  {1}' -f (Get-AkariBuildHash -Path $bootstrapOut), 'bootstrap.ps1'),
            ('{0}  {1}' -f $zipSha, $zipName)
        ) | Sort-Object { ($_ -split '  ', 2)[1] }
        [System.IO.File]::WriteAllText((Join-Path $built 'SHA256SUMS'), (($sums -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))
    } else {
        [System.IO.File]::WriteAllText((Join-Path $built 'NOT-RELEASABLE.txt'), "This package was built with -SkipTools: the third-party tools are missing. Do not publish it.`r`n", (New-Object System.Text.UTF8Encoding($false)))
    }

    # the build succeeded: replace the previous artifacts all at once
    foreach ($name in $releaseNames) {
        $old = Join-Path $OutDir $name
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
    }
    foreach ($file in @(Get-ChildItem -LiteralPath $built -File)) {
        Move-Item -LiteralPath $file.FullName -Destination (Join-Path $OutDir $file.Name) -Force
    }
} finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-AkariBuildMessage "done: $OutDir"
exit 0
