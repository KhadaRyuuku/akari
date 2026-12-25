#Requires -Version 5.1
# Pester 5 - completeness of the integrated app (ARCHITECTURE 22.7, 22.8, 22.10).
# Static only: files are read and parsed (AST), nothing of the app runs.

BeforeDiscovery {
    $root = Split-Path -Parent $PSScriptRoot
    $rel = { param($File) @{ Rel = $File.FullName.Substring($root.Length + 1); Full = $File.FullName } }
    $script:SrcCases = @(Get-ChildItem -LiteralPath (Join-Path $root 'src') -Recurse -File -Filter *.ps1 | ForEach-Object { & $rel $_ })
    $script:AssetCases = @(Get-ChildItem -LiteralPath (Join-Path $root 'assets') -Recurse -File -Filter *.ps1 | ForEach-Object { & $rel $_ })
    $script:PathCases = @($script:SrcCases) + @($script:AssetCases) + @(@{ Rel = 'bootstrap.ps1'; Full = (Join-Path $root 'bootstrap.ps1') })
    $script:DetectCases = @($script:AssetCases | Where-Object { $_.Rel -like '*.detect.ps1' })
    $script:XamlCases = @(Get-ChildItem -LiteralPath (Join-Path $root 'src\ui') -Recurse -File -Filter *.xaml | ForEach-Object { & $rel $_ })
    $script:PageCases = @('Painel', 'Diagnostico', 'Tweaks', 'Apps', 'Gpu', 'Scripts', 'Backup', 'Log', 'Config') | ForEach-Object { @{ Page = $_ } }
}

BeforeAll {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot

    function Get-TestAst {
        param([string]$Path)
        $errors = $null
        $tokens = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
        if (@($errors).Count -gt 0) { throw ('{0}: {1}' -f $Path, $errors[0].Message) }
        return $ast
    }
    function Get-TestCommand {
        param([string]$Path)
        return @((Get-TestAst -Path $Path).FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true))
    }

    # Interface keys + manifest keys of pt-BR; Manifest.Tests.ps1 already keeps en equal to it
    $script:Keys = @{}
    foreach ($name in 'pt-BR.json', 'pt-BR.manifest.json') {
        $json = [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot ('i18n\' + $name)), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        foreach ($p in $json.psobject.Properties) { $script:Keys[$p.Name] = $true }
    }
}

Describe 'Function names' {
    It 'no function of src is defined twice: every file is loaded in one scope and the last one would win' {
        $where = @{}
        foreach ($file in (Get-ChildItem -LiteralPath (Join-Path $script:RepoRoot 'src') -Recurse -File -Filter *.ps1)) {
            foreach ($f in (Get-TestAst -Path $file.FullName).FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
                if (-not $where.ContainsKey($f.Name)) { $where[$f.Name] = New-Object System.Collections.Generic.List[string] }
                $where[$f.Name].Add(('{0}:{1}' -f $file.Name, $f.Extent.StartLineNumber))
            }
        }
        $where.Count | Should -BeGreaterThan 500
        @($where.Keys | Where-Object { $where[$_].Count -gt 1 } | Sort-Object | ForEach-Object { '{0} ({1})' -f $_, ($where[$_] -join ', ') }) -join '; ' | Should -BeNullOrEmpty
    }
}

Describe 'Files the release needs' {
    It 'config/<_>.json exists' -ForEach @('tweaks', 'presets', 'apps', 'gpu', 'scripts', 'atalhos', 'diagnostico') {
        Join-Path $script:RepoRoot ('config\' + $_ + '.json') | Should -Exist
    }

    It 'page <Page>: XAML, controller, tests and design comparison exist' -ForEach $script:PageCases {
        Join-Path $script:RepoRoot ('src\ui\pages\' + $Page + '.xaml') | Should -Exist
        Join-Path $script:RepoRoot ('src\ui\pages\' + $Page + '.ps1') | Should -Exist
        Join-Path $script:RepoRoot ('tests\ui\pages\' + $Page + '.Tests.ps1') | Should -Exist
        Join-Path $script:RepoRoot ('docs\screens\' + $Page.ToLowerInvariant() + '-comparacao.png') | Should -Exist
    }

    It 'page <Page> defines the controller functions (Exit is optional: pages with a timer or sampler)' -ForEach $script:PageCases {
        $names = @((Get-TestAst -Path (Join-Path $script:RepoRoot ('src\ui\pages\' + $Page + '.ps1'))).FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false) | ForEach-Object { $_.Name })
        foreach ($verb in 'Initialize', 'Enter', 'Sync') {
            $names | Should -Contain ('{0}-Akari{1}Page' -f $verb, $Page)
        }
    }

    It 'dialog <_> exists' -ForEach @('AdminRequired', 'ConfirmApply', 'Message', 'Progress', 'RebootBanner', 'Result') {
        Join-Path $script:RepoRoot ('src\ui\dialogs\' + $_ + '.xaml') | Should -Exist
    }
}

Describe 'src/ui/**/*.xaml' {
    It '<Rel>: every control a screen reader stops at has a name' -ForEach $script:XamlCases {
        # Content set by the controllers, always plain text
        $byCode = @('DlgConfirmApply_Confirm', 'DlgMessage_Cancel', 'DlgMessage_Confirm', 'Tweaks_PresetFiltro')
        $text = [System.IO.File]::ReadAllText($Full, [System.Text.Encoding]::UTF8)
        $nameless = @(foreach ($m in [regex]::Matches($text, '<(Button|RadioButton|CheckBox|ComboBox|Slider|TextBox)\s[^>]*>')) {
                if ($m.Value -match 'AutomationProperties\.Name=|\sContent="\{(DynamicResource|Binding) ') { continue }
                if ($byCode -contains [regex]::Match($m.Value, 'x:Name="([^"]+)"').Groups[1].Value) { continue }
                $m.Value -replace '\s+', ' '
            })
        $nameless | Should -BeNullOrEmpty
    }
}
Describe 'src/**/*.ps1' {
    It '<Rel>: every literal i18n key exists' -ForEach $script:SrcCases {
        $missing = New-Object System.Collections.Generic.List[string]
        foreach ($cmd in (Get-TestCommand -Path $Full)) {
            $elements = $cmd.CommandElements
            for ($i = 0; $i -lt $elements.Count; $i++) {
                $e = $elements[$i]
                if ($e -isnot [System.Management.Automation.Language.CommandParameterAst] -or $e.ParameterName -notmatch 'Key$') { continue }
                $value = $e.Argument
                if ($null -eq $value -and $i + 1 -lt $elements.Count) { $value = $elements[$i + 1] }
                if ($value -isnot [System.Management.Automation.Language.StringConstantExpressionAst]) { continue }
                $key = $value.Value
                # Only dotted text keys; registry paths and property names are other '-Key' parameters
                if ($key -cnotmatch '^[a-z][A-Za-z0-9]*(\.[A-Za-z0-9-]+)+\z') { continue }
                if (-not ($script:Keys.ContainsKey($key) -or ($script:Keys.ContainsKey($key + '.um') -and $script:Keys.ContainsKey($key + '.n')))) {
                    $missing.Add(('{0} (line {1})' -f $key, $value.Extent.StartLineNumber))
                }
            }
        }
        $missing -join ', ' | Should -BeNullOrEmpty
    }

    It '<Rel>: every log.msg.* literal exists' -ForEach $script:SrcCases {
        $literals = (Get-TestAst -Path $Full).FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $n.Value -cmatch '^log\.msg(\.[A-Za-z0-9-]+)+\z' }, $true)
        $missing = @($literals | ForEach-Object { $_.Value } | Sort-Object -Unique | Where-Object {
                -not ($script:Keys.ContainsKey($_) -or ($script:Keys.ContainsKey($_ + '.um') -and $script:Keys.ContainsKey($_ + '.n')))
            })
        $missing -join ', ' | Should -BeNullOrEmpty
    }

}

Describe 'Paths used by elevated code' {
    It '<Rel>: Windows and Program Files paths do not come from environment variables' -ForEach $script:PathCases {
        $vars = (Get-TestAst -Path $Full).FindAll({ param($n) $n -is [System.Management.Automation.Language.VariableExpressionAst] -and $n.VariablePath.UserPath -match '^env:(SystemRoot|windir|ProgramFiles)\z' }, $true)
        @($vars | ForEach-Object { 'line {0}' -f $_.Extent.StartLineNumber }) -join ', ' | Should -BeNullOrEmpty
    }
}

Describe 'assets' {
    It '<Rel> only reads (no writing cmdlet, exit, prompt or elevation)' -ForEach $script:DetectCases {
        $ast = Get-TestAst -Path $Full
        $bad = @(Get-TestCommand -Path $Full | ForEach-Object {
                $name = [string]$_.GetCommandName()
                if ($name -match '^(Set|New|Remove|Clear|Rename|Move|Copy|Add|Stop|Start|Restart|Suspend|Resume|Enable|Disable|Register|Unregister|Install|Uninstall|Invoke)-' -and $name -notmatch '^(New-Object|Add-Type|Start-Sleep|Invoke-CimMethod)\z') { $name }
                if ($name -in 'Read-Host', 'pause', 'Out-File', 'Tee-Object', 'reg', 'reg.exe', 'sc.exe') { $name }
            })
        @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.ExitStatementAst] }, $true)).Count | Should -Be 0 -Because 'exit would end the host'
        $bad -join ', ' | Should -BeNullOrEmpty
        $ast.Extent.Text | Should -Not -Match '-Verb\s+RunAs'
        $ast.Extent.Text | Should -Not -Match '\.(SetValue|DeleteValue|DeleteSubKey|DeleteSubKeyTree|CreateSubKey)\('
    }

    It 'the .reg, .bat and .cmd files are ASCII with CRLF' {
        $bad = New-Object System.Collections.Generic.List[string]
        foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $script:RepoRoot 'assets') -Recurse -File | Where-Object { $_.Extension -in '.reg', '.bat', '.cmd' })) {
            $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
            $text = [System.Text.Encoding]::GetEncoding(28591).GetString($bytes)
            if ($text -match '[^\x00-\x7F]') { $bad.Add($f.Name + ': not ASCII') }
            if ($text -match '(?<!\r)\n') { $bad.Add($f.Name + ': LF without CR') }
        }
        $bad -join ', ' | Should -BeNullOrEmpty
    }
}
