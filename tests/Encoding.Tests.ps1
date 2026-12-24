#Requires -Version 5.1
# Pester 5 - encoding rules of the project (see CLAUDE.md, "Encoding").

BeforeDiscovery {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    $skip = @('legacy', 'design', 'dist', '.git', 'TestResults')
    $all = Get-ChildItem -LiteralPath $script:RepoRoot -Recurse -File -Force | Where-Object {
        $rel = $_.FullName.Substring($script:RepoRoot.Length).TrimStart('\')
        $skip -notcontains (($rel -split '\\')[0])
    }
    $script:PsFiles = @($all | Where-Object { $_.Extension -in '.ps1', '.psm1', '.psd1' } |
        ForEach-Object { @{ Rel = $_.FullName.Substring($script:RepoRoot.Length).TrimStart('\'); Full = $_.FullName } })
    $script:TextFiles = @($all | Where-Object { $_.Extension -in '.json', '.xaml' } |
        ForEach-Object { @{ Rel = $_.FullName.Substring($script:RepoRoot.Length).TrimStart('\'); Full = $_.FullName } })
}

Describe 'PowerShell files' {
    It '<Rel> has a UTF-8 BOM' -ForEach $script:PsFiles {
        $bytes = [System.IO.File]::ReadAllBytes($Full)
        ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should -BeTrue
    }

    It '<Rel> is ASCII-only' -ForEach $script:PsFiles {
        $bytes = [System.IO.File]::ReadAllBytes($Full)
        $body = $bytes | Select-Object -Skip 3
        @($body | Where-Object { $_ -gt 0x7F }).Count | Should -Be 0
    }
}

Describe 'JSON and XAML files' {
    It '<Rel> is valid UTF-8 without BOM' -ForEach $script:TextFiles {
        $bytes = [System.IO.File]::ReadAllBytes($Full)
        ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should -BeFalse
        $strict = New-Object System.Text.UTF8Encoding($false, $true)
        { $strict.GetString($bytes) } | Should -Not -Throw
    }

    It '<Rel> parses' -ForEach ($script:TextFiles | Where-Object { $_.Rel -like '*.json' }) {
        $text = [System.IO.File]::ReadAllText($Full, [System.Text.Encoding]::UTF8)
        { $text | ConvertFrom-Json } | Should -Not -Throw
    }
}
