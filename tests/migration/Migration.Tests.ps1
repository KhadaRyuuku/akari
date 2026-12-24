#Requires -Version 5.1
# Pester 5 - migration of the V2 pack (build/Migrate-Legacy.ps1) and the scripts in assets/.
# The coverage test needs the V2 pack (read-only): $env:AKARI_LEGACY_PATH or <repo>\legacy.
# The pack is not in git nor in CI: without it that test is skipped.

BeforeDiscovery {
    $repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:LegacyPath = $null
    foreach ($c in @($env:AKARI_LEGACY_PATH, (Join-Path $repo 'legacy'))) {
        if ($c -and (Test-Path -LiteralPath $c -PathType Container) -and (Test-Path -LiteralPath (Join-Path $c '_scripts') -PathType Container)) { $script:LegacyPath = $c; break }
    }
    $script:SemLegacy = ($null -eq $script:LegacyPath)

    $tweaksPath = Join-Path $repo 'config\tweaks.json'
    $script:AssetCases = @()
    if (Test-Path -LiteralPath $tweaksPath) {
        $tw = @(([System.IO.File]::ReadAllText($tweaksPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json).tweaks)
        foreach ($t in $tw) {
            foreach ($f in @('aplicar', 'desfazer', 'detect')) {
                if ($t.psobject.Properties[$f] -and $t.$f -like '*.ps1') { $script:AssetCases += @{ Id = $t.id; Campo = $f; Rel = $t.$f } }
            }
        }
    }
    $script:ScriptCases = @(Get-ChildItem -LiteralPath (Join-Path $repo 'assets') -Recurse -File -Filter '*.ps1' -ErrorAction SilentlyContinue |
            ForEach-Object { @{ Rel = $_.FullName.Substring($repo.Length).TrimStart('\'); Full = $_.FullName } })
}

BeforeAll {
    $script:Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Tweaks = @(([System.IO.File]::ReadAllText((Join-Path $script:Repo 'config\tweaks.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json).tweaks)
}

Describe 'Migration coverage (V2 pack, read-only)' {
    It 'covers 100% of the values and actions of the pack (migrated or justified)' -Skip:$script:SemLegacy -TestCases @(@{ Legacy = $script:LegacyPath }) {
        $out = Join-Path $TestDrive 'MIGRACAO.md'
        $r = & (Join-Path $script:Repo 'build\Migrate-Legacy.ps1') -LegacyPath $Legacy -Report -ReportPath $out
        $pend = @()
        if ($r.Pendentes -gt 0) {
            $pend = @(& (Join-Path $script:Repo 'build\Migrate-Legacy.ps1') -LegacyPath $Legacy | Where-Object { $_.Status -eq 'pendente' } |
                    ForEach-Object { '{0}:{1} {2}' -f $_.Arquivo, $_.Linha, $_.Chave })
        }
        $pend | Should -BeNullOrEmpty
        $r.Cobertura | Should -Be 100
        Test-Path -LiteralPath $out | Should -BeTrue
    }

    It 'docs/MIGRACAO.md is up to date with the generator' -Skip:$script:SemLegacy -TestCases @(@{ Legacy = $script:LegacyPath }) {
        $out = Join-Path $TestDrive 'MIGRACAO-atual.md'
        $null = & (Join-Path $script:Repo 'build\Migrate-Legacy.ps1') -LegacyPath $Legacy -Report -ReportPath $out
        $gerado = [System.IO.File]::ReadAllText($out, [System.Text.Encoding]::UTF8)
        $comitado = [System.IO.File]::ReadAllText((Join-Path $script:Repo 'docs\MIGRACAO.md'), [System.Text.Encoding]::UTF8)
        $comitado | Should -BeExactly $gerado
    }
}

Describe 'Scripts referenced by tweaks.json' {
    It '<Id>.<Campo> (<Rel>) exists and parses' -ForEach $script:AssetCases {
        $p = Join-Path (Join-Path $script:Repo 'assets') ($Rel -replace '/', '\')
        Test-Path -LiteralPath $p -PathType Leaf | Should -BeTrue
        $tokens = $null
        $erros = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($p, [ref]$tokens, [ref]$erros)
        @($erros) | Should -BeNullOrEmpty
    }

    It 'every reversible ps1/bat tweak has desfazer' {
        @($script:Tweaks | Where-Object { $_.reversivel -and @('ps1', 'bat') -contains $_.tipo -and -not $_.psobject.Properties['desfazer'] } | ForEach-Object { $_.id }) | Should -BeNullOrEmpty
    }

    It 'every tweak with opcoes takes -Opcao in its aplicar script' {
        $bad = foreach ($t in @($script:Tweaks | Where-Object { $_.psobject.Properties['opcoes'] })) {
            $p = Join-Path (Join-Path $script:Repo 'assets') ($t.aplicar -replace '/', '\')
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($p, [ref]$null, [ref]$null)
            if (-not $ast.ParamBlock -or -not @($ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'Opcao' })) { $t.id }
        }
        @($bad) | Should -BeNullOrEmpty
    }
}

Describe 'assets/**/*.ps1 contract (ARCHITECTURE 8.5 and 22.8)' {
    It '<Rel> parses, starts with #Requires and has no interaction, mutex or self-elevation' -ForEach $script:ScriptCases {
        $tokens = $null
        $erros = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($Full, [ref]$tokens, [ref]$erros)
        @($erros) | Should -BeNullOrEmpty
        ([System.IO.File]::ReadAllText($Full)).TrimStart([char]0xFEFF) | Should -Match '^#Requires -Version 5\.1'
        $cmds = @($ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
        @($cmds | Where-Object { @('Read-Host', 'pause', 'choice', 'choice.exe', 'Write-Host') -contains $_ }) | Should -BeNullOrEmpty
        ($ast.Extent.Text -match 'System\.Threading\.Mutex|-Verb\s+RunAs') | Should -BeFalse
    }

    It '<Rel>: detect scripts are read-only and do not exit' -ForEach @($script:ScriptCases | Where-Object { $_.Rel -like '*.detect.ps1' }) {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($Full, [ref]$null, [ref]$null)
        $cmds = @($ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
        @($cmds | Where-Object { $_ -match '^(Set|New|Remove|Add|Clear|Rename|Move|Copy|Start|Stop|Restart|Enable|Disable|Invoke|Save|Export|Out|Tee|Write)-' -and $_ -ne 'Write-Output' }) | Should -BeNullOrEmpty
        # No native tool at all: powercfg/reg/sc/netsh/bcdedit/... can write, and a detect must stay read-only
        @($cmds | Where-Object { $_ -match '(?i)^(powercfg|reg|sc|netsh|bcdedit|dism|pnputil|wmic|schtasks|fsutil)(\.exe)?$' }) | Should -BeNullOrEmpty
        $escrita = @($ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $true) |
                Where-Object { $_.Expression.Extent.Text -match '(?i)IO\.File|IO\.Directory|Registry' -and $_.Member.Extent.Text -match '(?i)^(Write|Append|Delete|Move|Copy|Create|Replace|Set|SetValue|DeleteValue|CreateSubKey|DeleteSubKey)' })
        $escrita | Should -BeNullOrEmpty
        @($ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.ExitStatementAst] }, $true)) | Should -BeNullOrEmpty
    }
}

Describe 'State files of reversible ps1 tweaks' {
    It 'every state id written by aplicar is the tweak id and is read back by desfazer' {
        $ids = {
            param([string]$Path)
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$null)
            @($ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.CommandAst] }, $true) |
                    Where-Object { @('Save-AkariState', 'Read-AkariState', 'Clear-AkariState', 'Get-AkariStatePath', 'Invoke-AkariAppRemoval', 'Invoke-AkariAppRestore') -contains $_.GetCommandName() } |
                    ForEach-Object {
                        $els = @($_.CommandElements)
                        for ($i = 1; $i -lt $els.Count - 1; $i++) {
                            if ($els[$i] -is [System.Management.Automation.Language.CommandParameterAst] -and $els[$i].ParameterName -eq 'Id') { [string]$els[$i + 1].Extent.Text.Trim("'") }
                        }
                    })
        }
        $bad = foreach ($t in @($script:Tweaks | Where-Object { $_.tipo -eq 'ps1' -and $_.reversivel })) {
            $aplicar = Join-Path (Join-Path $script:Repo 'assets') ($t.aplicar -replace '/', '\')
            $desfazer = Join-Path (Join-Path $script:Repo 'assets') ($t.desfazer -replace '/', '\')
            $a = @(& $ids $aplicar | Sort-Object -Unique)
            $d = @(& $ids $desfazer | Sort-Object -Unique)
            foreach ($x in $a) {
                if ($x -ne $t.id) { '{0}: aplicar uses state id {1}' -f $t.id, $x }
                if ($d -notcontains $x) { '{0}: desfazer does not read state {1}' -f $t.id, $x }
            }
        }
        @($bad) | Should -BeNullOrEmpty
    }
}
