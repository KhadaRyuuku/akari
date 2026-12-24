#Requires -Version 5.1
<#
.SYNOPSIS
    Normalizes the encoding and line endings of the repository text files.

.DESCRIPTION
    Enforces the encoding rules of the project:
      - *.ps1 / *.psm1 / *.psd1 : UTF-8 WITH BOM, CRLF, ASCII-only content.
      - *.json / *.xaml / *.md / *.reg / *.wsb : UTF-8 without BOM, CRLF.
      - *.yml : UTF-8 without BOM, LF.
    Folders legacy/, design/, dist/ and .git/ are never touched.

    With -Check nothing is written: the script lists every file that would
    change (and every .ps1 with non-ASCII characters) and exits with code 1
    when anything is wrong. Use it in CI and before every commit.

.PARAMETER Path
    Root folder to scan. Defaults to the repository root.

.PARAMETER Check
    Report only; do not rewrite files.

.EXAMPLE
    .\build\Format-AkariFiles.ps1
    Rewrites every text file that is not normalized.

.EXAMPLE
    .\build\Format-AkariFiles.ps1 -Check
    Lists the problems and exits 1 if there is any.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Container })]
    [string]$Path,

    [switch]$Check
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# $PSScriptRoot is empty inside param() defaults under "powershell -File" (5.1)
if (-not $Path) { $Path = Split-Path -Parent $PSScriptRoot }

$excluded = @('legacy', 'design', 'dist', '.git', 'TestResults', 'node_modules')
$bomExtensions = @('.ps1', '.psm1', '.psd1')
$lfExtensions = @('.yml', '.yaml')
$plainExtensions = @('.json', '.xaml', '.md', '.reg', '.wsb', '.txt', '.editorconfig', '.gitignore', '.gitattributes', '.html')

$utf8Bom = New-Object System.Text.UTF8Encoding($true)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$strictUtf8 = New-Object System.Text.UTF8Encoding($false, $true)

$rootFull = (Resolve-Path -LiteralPath $Path).ProviderPath.TrimEnd('\')
$problems = New-Object System.Collections.Generic.List[string]

function Test-IsExcluded {
    param([Parameter(Mandatory)][string]$FullName)
    $rel = $FullName.Substring($rootFull.Length).TrimStart('\')
    $first = ($rel -split '\\')[0]
    return ($excluded -contains $first)
}

$files = Get-ChildItem -LiteralPath $rootFull -Recurse -File -Force |
    Where-Object { -not (Test-IsExcluded -FullName $_.FullName) }

foreach ($file in $files) {
    $ext = $file.Extension.ToLowerInvariant()
    if ($file.Name -in @('.editorconfig', '.gitignore', '.gitattributes')) { $ext = $file.Name }

    $wantBom = $bomExtensions -contains $ext
    $wantLf = $lfExtensions -contains $ext
    if (-not ($wantBom -or $wantLf -or ($plainExtensions -contains $ext))) { continue }

    $rel = $file.FullName.Substring($rootFull.Length).TrimStart('\')
    $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
    $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $offset = 0
    if ($hasBom) { $offset = 3 }

    try {
        $text = $strictUtf8.GetString($bytes, $offset, $bytes.Length - $offset)
    } catch {
        $problems.Add("$rel : not valid UTF-8")
        continue
    }

    if ($wantBom) {
        $nonAscii = [regex]::Matches($text, '[^\x00-\x7F]')
        if ($nonAscii.Count -gt 0) {
            $line = ($text.Substring(0, $nonAscii[0].Index) -split "`n").Count
            $problems.Add("$rel : non-ASCII character in a PowerShell file (first at line $line)")
        }
    }

    $normalized = $text -replace "`r`n", "`n" -replace "`r", "`n"
    if (-not $wantLf) { $normalized = $normalized -replace "`n", "`r`n" }
    $newline = "`r`n"
    if ($wantLf) { $newline = "`n" }
    if ($normalized.Length -gt 0 -and -not $normalized.EndsWith($newline)) { $normalized += $newline }

    $encodingOk = ($hasBom -eq $wantBom)
    $contentOk = ($normalized -ceq $text)
    if ($encodingOk -and $contentOk) { continue }

    $why = @()
    if (-not $encodingOk) { if ($wantBom) { $why += 'missing BOM' } else { $why += 'unexpected BOM' } }
    if (-not $contentOk) { $why += 'line endings' }

    if ($Check) {
        $problems.Add("$rel : $($why -join ', ')")
    } elseif ($PSCmdlet.ShouldProcess($rel, "normalize ($($why -join ', '))")) {
        $encoding = $utf8NoBom
        if ($wantBom) { $encoding = $utf8Bom }
        [System.IO.File]::WriteAllText($file.FullName, $normalized, $encoding)
        Write-Verbose "fixed $rel ($($why -join ', '))"
    }
}

if ($problems.Count -gt 0) {
    $problems | ForEach-Object { Write-Output $_ }
    if ($Check) { exit 1 }
    # Non-ASCII / invalid UTF-8 cannot be fixed automatically
    $unfixable = @($problems | Where-Object { $_ -match 'non-ASCII|not valid UTF-8' })
    if ($unfixable.Count -gt 0) { exit 1 }
}
exit 0
