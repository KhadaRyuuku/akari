#Requires -Version 5.1
# Pester 5 - build/Compile.ps1 (no real network: Invoke-WebRequest is mocked; everything lives in TestDrive).

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Compile = Join-Path $script:RepoRoot 'build\Compile.ps1'
    $script:RealBootstrap = Join-Path $script:RepoRoot 'bootstrap.ps1'
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    function Write-TestFile {
        param([string]$Path, [string]$Text, [switch]$Bom)
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path) | Out-Null
        $enc = New-Object System.Text.UTF8Encoding([bool]$Bom)
        [System.IO.File]::WriteAllText($Path, (($Text -replace "`r?`n", "`r`n") + "`r`n"), $enc)
    }

    function Write-TestZip {
        param([string]$SourceDir, [string]$ZipPath)
        if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $ZipPath) | Out-Null
        $src = (Resolve-Path -LiteralPath $SourceDir).ProviderPath.TrimEnd('\')
        $fs = [System.IO.File]::Open($ZipPath, 'CreateNew', 'Write')
        $zip = New-Object System.IO.Compression.ZipArchive($fs, 'Create', $false)
        foreach ($f in Get-ChildItem -LiteralPath $src -Recurse -File) {
            $e = $zip.CreateEntry($f.FullName.Substring($src.Length).TrimStart('\').Replace('\', '/'))
            $s = $e.Open(); $b = [System.IO.File]::ReadAllBytes($f.FullName); $s.Write($b, 0, $b.Length); $s.Dispose()
        }
        $zip.Dispose(); $fs.Dispose()
    }

    function Get-TestEntry {
        param([string]$ZipPath)
        $z = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
        try { return @($z.Entries | ForEach-Object { $_.FullName }) } finally { $z.Dispose() }
    }

    function Write-FakeRepo {
        param([string]$Root, [switch]$WithTool, [string]$ToolSha256 = '', [string]$LicenseSha256 = '')
        Write-TestFile (Join-Path $Root 'src\main.ps1') "# main`nWrite-Output 'x'" -Bom
        Write-TestFile (Join-Path $Root 'src\core\Log.ps1') "function Get-Foo { 1 }" -Bom
        Write-TestFile (Join-Path $Root 'src\core\checks\a-b.ps1') "function Test-AkariABCheck { 1 }" -Bom
        Write-TestFile (Join-Path $Root 'config\tweaks.json') '{ "a": 1 }'
        Write-TestFile (Join-Path $Root 'config\guias\a-b.md') '# Guia'
        Write-TestFile (Join-Path $Root 'i18n\pt-BR.json') '{ "k": "valor" }'
        Write-TestFile (Join-Path $Root 'assets\scripts\a.ps1') "# asset" -Bom
        Write-TestFile (Join-Path $Root 'assets\.gitkeep') ''
        foreach ($junk in 'Thumbs.db', 'desktop.ini', '.DS_Store', 'debug.log', 'scratch.tmp') { Write-TestFile (Join-Path $Root "assets\scripts\$junk") 'junk' }
        Write-TestFile (Join-Path $Root 'LICENSE') 'MIT'
        Write-TestFile (Join-Path $Root 'README.md') '# Akari'
        Copy-Item -LiteralPath $script:RealBootstrap -Destination (Join-Path $Root 'bootstrap.ps1')
        foreach ($d in 'legacy', 'design', 'tests', 'build', '.github', 'docs') {
            Write-TestFile (Join-Path $Root "$d\should-not-ship.txt") 'nope'
        }
        if ($WithTool) {
            $json = @{
                id = 'fakeTool'; nome = 'Fake Tool'; versao = '1.2.3'
                url = 'https://example.invalid/fake/tool.zip'; sha256 = $ToolSha256; exe = 'bin/fake.exe'
                licenca = 'MIT'; licencaUrl = 'https://example.invalid/fake/LICENSE'; site = 'https://example.invalid/fake'
            }
            if ($LicenseSha256) { $json.licencaSha256 = $LicenseSha256 }
            $json = $json | ConvertTo-Json
            Write-TestFile (Join-Path $Root 'assets\tools\fakeTool\tool.json') $json
        }
    }

    # the "downloaded" tool zip (bin/fake.exe + readme.txt)
    $script:ToolSrc = Join-Path $TestDrive 'toolsrc'
    Write-TestFile (Join-Path $script:ToolSrc 'bin\fake.exe') 'MZ-not-a-real-exe'
    Write-TestFile (Join-Path $script:ToolSrc 'readme.txt') 'tool readme'
    $script:ToolZip = Join-Path $TestDrive 'dl\tool.zip'
    Write-TestZip -SourceDir $script:ToolSrc -ZipPath $script:ToolZip
    $script:ToolSha = (Get-FileHash -LiteralPath $script:ToolZip -Algorithm SHA256).Hash.ToLowerInvariant()

    function Get-TestToolZip { return $script:ToolZip }

    function Invoke-TestCompile {
        param([string]$Root, [string]$Out, [switch]$SkipTools)
        & $script:Compile -RepoRoot $Root -OutDir $Out -Version '5.0.0' -SkipFormatCheck -SkipTools:$SkipTools | Out-Null
    }
}

Describe 'Compile.ps1 package' {
    BeforeAll {
        $script:Repo = Join-Path $TestDrive 'repo1'
        $script:Out = Join-Path $TestDrive 'out1'
        Write-FakeRepo -Root $script:Repo -WithTool -ToolSha256 $script:ToolSha
        $tz = Get-TestToolZip
        Mock Invoke-WebRequest ({
                param($Uri, $OutFile)
                if ($Uri -like '*/LICENSE') { Set-Content -LiteralPath $OutFile -Value 'MIT License text' -Encoding Ascii }
                else { Copy-Item -LiteralPath $tz -Destination $OutFile -Force }
            }.GetNewClosure())
        Invoke-TestCompile -Root $script:Repo -Out $script:Out
        $script:Entries = Get-TestEntry (Join-Path $script:Out 'akari-v5.zip')
    }

    It 'creates the zip, SHA256SUMS and bootstrap.ps1 and cleans its work folder' {
        Test-Path (Join-Path $script:Out 'akari-v5.zip') | Should -BeTrue
        Test-Path (Join-Path $script:Out 'SHA256SUMS') | Should -BeTrue
        Test-Path (Join-Path $script:Out 'bootstrap.ps1') | Should -BeTrue
        Test-Path (Join-Path $script:Out '_work') | Should -BeFalse
    }

    It 'contains src, config, i18n, assets, LICENSE and README.md' {
        $script:Entries | Should -Contain 'src/main.ps1'
        $script:Entries | Should -Contain 'src/core/Log.ps1'
        $script:Entries | Should -Contain 'src/core/checks/a-b.ps1'
        $script:Entries | Should -Contain 'config/tweaks.json'
        $script:Entries | Should -Contain 'config/guias/a-b.md'
        $script:Entries | Should -Contain 'i18n/pt-BR.json'
        $script:Entries | Should -Contain 'assets/scripts/a.ps1'
        $script:Entries | Should -Contain 'LICENSE'
        $script:Entries | Should -Contain 'README.md'
    }

    It 'excludes Thumbs.db, desktop.ini, .DS_Store, *.log and *.tmp' {
        @($script:Entries | Where-Object { $_ -match '(Thumbs\.db|desktop\.ini|\.DS_Store|\.log|\.tmp)$' }).Count | Should -Be 0
        $script:Entries | Should -Contain 'assets/scripts/a.ps1'
    }

    It 'the stamped bootstrap parses on this PowerShell with no errors' {
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:Out 'bootstrap.ps1'), [ref]$null, [ref]$errors)
        $errors.Count | Should -Be 0
    }

    It 'excludes legacy, design, tests, build, .github, docs, bootstrap and .gitkeep' {
        @($script:Entries | Where-Object { $_ -match '^(legacy|design|tests|build|\.github|docs)/' }).Count | Should -Be 0
        $script:Entries | Should -Not -Contain 'bootstrap.ps1'
        @($script:Entries | Where-Object { $_ -like '*.gitkeep' }).Count | Should -Be 0
    }

    It 'uses forward slashes and sorted (ordinal) entries' {
        @($script:Entries | Where-Object { $_ -match '\\' }).Count | Should -Be 0
        $sorted = New-Object System.Collections.Generic.List[string]
        $sorted.AddRange([string[]]$script:Entries)
        $sorted.Sort([StringComparer]::Ordinal)
        ($script:Entries -join '|') | Should -BeExactly ($sorted -join '|')
    }

    It 'embeds the tool extracted under assets/tools/(tool folder)/ with its license text' {
        $script:Entries | Should -Contain 'assets/tools/fakeTool/bin/fake.exe'
        $script:Entries | Should -Contain 'assets/tools/fakeTool/tool.json'
        $script:Entries | Should -Contain 'assets/tools/fakeTool/LICENSE.txt'
        $z = [System.IO.Compression.ZipFile]::OpenRead((Join-Path $script:Out 'akari-v5.zip'))
        try {
            $e = $z.GetEntry('assets/tools/fakeTool/LICENSE.txt')
            $r = New-Object System.IO.StreamReader($e.Open())
            $text = $r.ReadToEnd(); $r.Dispose()
        } finally { $z.Dispose() }
        $text | Should -Match 'Fake Tool 1\.2\.3'
        $text | Should -Match 'License: MIT'
        $text | Should -Match 'MIT License text'
    }

    It 'writes SHA256SUMS in sha256sum format (lowercase, two spaces, LF) matching the files' {
        $raw = [System.IO.File]::ReadAllText((Join-Path $script:Out 'SHA256SUMS'))
        $raw | Should -Not -Match "`r"
        $raw.EndsWith("`n") | Should -BeTrue
        $lines = @($raw.TrimEnd("`n") -split "`n")
        $lines.Count | Should -Be 2
        foreach ($l in $lines) {
            $l | Should -MatchExactly '^[0-9a-f]{64}  (akari-v5\.zip|bootstrap\.ps1)$'
            $hash, $name = $l -split '  ', 2
            (Get-FileHash -LiteralPath (Join-Path $script:Out $name) -Algorithm SHA256).Hash.ToLowerInvariant() | Should -BeExactly $hash
        }
    }

    It 'stamps the version and the zip SHA256 into dist/bootstrap.ps1 (ASCII, no BOM)' {
        $path = Join-Path $script:Out 'bootstrap.ps1'
        $bytes = [System.IO.File]::ReadAllBytes($path)
        ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB) | Should -BeFalse
        @($bytes | Where-Object { $_ -gt 0x7F }).Count | Should -Be 0
        $text = [System.Text.Encoding]::ASCII.GetString($bytes)
        $zipHash = (Get-FileHash -LiteralPath (Join-Path $script:Out 'akari-v5.zip') -Algorithm SHA256).Hash.ToLowerInvariant()
        $text | Should -Match ([regex]::Escape("`$AkariBootStampVersion = '5.0.0'"))
        $text | Should -Match ([regex]::Escape("`$AkariBootStampSha256 = '$zipHash'"))
        $text | Should -Not -Match '@@AKARI_'
    }

    It 'downloaded the tool zip and its license, nothing else' {
        Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope Describe
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope Describe -ParameterFilter { $Uri -eq 'https://example.invalid/fake/tool.zip' }
    }

    It 'is deterministic: the same input gives a byte-identical zip' {
        $out2 = Join-Path $TestDrive 'out1b'
        Invoke-TestCompile -Root $script:Repo -Out $out2
        (Get-FileHash -LiteralPath (Join-Path $out2 'akari-v5.zip')).Hash | Should -BeExactly (Get-FileHash -LiteralPath (Join-Path $script:Out 'akari-v5.zip')).Hash
    }
}

Describe 'Compile.ps1 failures and options' {
    BeforeAll {
        $tz = Get-TestToolZip
        Mock Invoke-WebRequest ({ param($Uri, $OutFile) $null = $Uri; Copy-Item -LiteralPath $tz -Destination $OutFile -Force }.GetNewClosure())
    }

    It 'fails the build when the tool SHA256 differs and leaves no zip' {
        $repo = Join-Path $TestDrive 'repo-badhash'
        $out = Join-Path $TestDrive 'out-badhash'
        Write-FakeRepo -Root $repo -WithTool -ToolSha256 ('0' * 64)
        { Invoke-TestCompile -Root $repo -Out $out } | Should -Throw '*SHA256 mismatch*fakeTool*'
        Test-Path (Join-Path $out 'akari-v5.zip') | Should -BeFalse
        Test-Path (Join-Path $out '_work') | Should -BeFalse
    }

    It '-SkipTools does not download but keeps tool.json' {
        $repo = Join-Path $TestDrive 'repo-skip'
        $out = Join-Path $TestDrive 'out-skip'
        Write-FakeRepo -Root $repo -WithTool -ToolSha256 $script:ToolSha
        Invoke-TestCompile -Root $repo -Out $out -SkipTools
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        Test-Path (Join-Path $out 'NOT-RELEASABLE.txt') | Should -BeTrue
        Test-Path (Join-Path $out 'bootstrap.ps1') | Should -BeFalse
        Test-Path (Join-Path $out 'SHA256SUMS') | Should -BeFalse
        $entries = Get-TestEntry (Join-Path $out 'akari-v5.zip')
        $entries | Should -Contain 'assets/tools/fakeTool/tool.json'
        $entries | Should -Not -Contain 'assets/tools/fakeTool/bin/fake.exe'
    }

    It 'rejects a tool whose exe is missing from the downloaded zip' {
        $repo = Join-Path $TestDrive 'repo-noexe'
        Write-FakeRepo -Root $repo -WithTool -ToolSha256 $script:ToolSha
        $tj = Join-Path $repo 'assets\tools\fakeTool\tool.json'
        [System.IO.File]::WriteAllText($tj, ([System.IO.File]::ReadAllText($tj).Replace('bin/fake.exe', 'bin/other.exe')))
        { Invoke-TestCompile -Root $repo -Out (Join-Path $TestDrive 'out-noexe') } | Should -Throw '*other.exe*'
    }

    It 'rejects a tool.json with a non-https url' {
        $repo = Join-Path $TestDrive 'repo-http'
        Write-FakeRepo -Root $repo -WithTool -ToolSha256 $script:ToolSha
        $tj = Join-Path $repo 'assets\tools\fakeTool\tool.json'
        [System.IO.File]::WriteAllText($tj, ([System.IO.File]::ReadAllText($tj).Replace('https://example.invalid/fake/tool.zip', 'http://example.invalid/fake/tool.zip')))
        { Invoke-TestCompile -Root $repo -Out (Join-Path $TestDrive 'out-http') } | Should -Throw '*https*'
    }

    It 'fails with a clear message when src/main.ps1 is missing' {
        $repo = Join-Path $TestDrive 'repo-nomain'
        Write-FakeRepo -Root $repo
        Remove-Item -LiteralPath (Join-Path $repo 'src\main.ps1')
        { Invoke-TestCompile -Root $repo -Out (Join-Path $TestDrive 'out-nomain') } | Should -Throw '*src\main.ps1 not found*'
    }

    It 'fails when the bootstrap placeholders are missing' {
        $repo = Join-Path $TestDrive 'repo-noph'
        Write-FakeRepo -Root $repo
        Set-Content -LiteralPath (Join-Path $repo 'bootstrap.ps1') -Value '# nothing' -Encoding Ascii
        { Invoke-TestCompile -Root $repo -Out (Join-Path $TestDrive 'out-noph') } | Should -Throw '*placeholder*'
    }

    It 'runs Format -Check: a well-formed repo passes, a broken file fails the build' {
        $repo = Join-Path $TestDrive 'repo-format'
        Write-FakeRepo -Root $repo
        $out = Join-Path $TestDrive 'out-format'
        { & $script:Compile -RepoRoot $repo -OutDir $out -SkipTools | Out-Null } | Should -Not -Throw
        Test-Path (Join-Path $out 'akari-v5.zip') | Should -BeTrue

        Write-TestFile (Join-Path $repo 'src\bad.ps1') '# no bom here'
        { & $script:Compile -RepoRoot $repo -OutDir (Join-Path $TestDrive 'out-format2') -SkipTools | Out-Null } | Should -Throw '*Format-AkariFiles*'
    }

    It 'rejects an invalid -Version with a specific message (valid repo root)' {
        $repo = Join-Path $TestDrive 'repo-ver'
        Write-FakeRepo -Root $repo
        { & $script:Compile -RepoRoot $repo -OutDir (Join-Path $TestDrive 'out-ver') -Version 'abc' -SkipFormatCheck } | Should -Throw '*is not valid*for example*'
        { & $script:Compile -RepoRoot $repo -OutDir (Join-Path $TestDrive 'out-ver') -Version "5.0.0`n" -SkipFormatCheck } | Should -Throw '*is not valid*'
    }

    It 'a -SkipTools build of a repo without tools is still releasable (stamped bootstrap and sums)' {
        $repo = Join-Path $TestDrive 'repo-notools'
        $out = Join-Path $TestDrive 'out-notools'
        Write-FakeRepo -Root $repo
        Invoke-TestCompile -Root $repo -Out $out -SkipTools
        Test-Path (Join-Path $out 'SHA256SUMS') | Should -BeTrue
        Test-Path (Join-Path $out 'NOT-RELEASABLE.txt') | Should -BeFalse
    }

    It 'rejects a licencaUrl that is not https' {
        $repo = Join-Path $TestDrive 'repo-lichttp'
        Write-FakeRepo -Root $repo -WithTool -ToolSha256 $script:ToolSha
        $tj = Join-Path $repo 'assets\tools\fakeTool\tool.json'
        [System.IO.File]::WriteAllText($tj, ([System.IO.File]::ReadAllText($tj).Replace('https://example.invalid/fake/LICENSE', 'http://example.invalid/fake/LICENSE')))
        { Invoke-TestCompile -Root $repo -Out (Join-Path $TestDrive 'out-lichttp') } | Should -Throw '*licencaUrl must be an https*'
    }

    It 'checks licencaSha256 when present (match passes, mismatch fails the build)' {
        $licHash = (Get-FileHash -LiteralPath $script:ToolZip -Algorithm SHA256).Hash.ToLowerInvariant()
        $ok = Join-Path $TestDrive 'repo-licok'
        Write-FakeRepo -Root $ok -WithTool -ToolSha256 $script:ToolSha -LicenseSha256 $licHash
        { Invoke-TestCompile -Root $ok -Out (Join-Path $TestDrive 'out-licok') } | Should -Not -Throw
        $bad = Join-Path $TestDrive 'repo-licbad'
        Write-FakeRepo -Root $bad -WithTool -ToolSha256 $script:ToolSha -LicenseSha256 ('1' * 64)
        { Invoke-TestCompile -Root $bad -Out (Join-Path $TestDrive 'out-licbad') } | Should -Throw '*License text SHA256 mismatch*'
    }

    It 'tries a failed download again and gives up after four times' {
        Mock Start-Sleep { }
        $script:Tries = @{ Falhas = 2; Feitas = 0 }
        $tries = $script:Tries
        $tz = Get-TestToolZip
        Mock Invoke-WebRequest ({
                param($Uri, $OutFile)
                $tries.Feitas++
                if ($tries.Feitas -le $tries.Falhas) { throw "503 $Uri" }
                Copy-Item -LiteralPath $tz -Destination $OutFile -Force
            }.GetNewClosure())
        $repo = Join-Path $TestDrive 'repo-retry'
        Write-FakeRepo -Root $repo -WithTool -ToolSha256 $script:ToolSha
        $out = Join-Path $TestDrive 'out-retry'
        { Invoke-TestCompile -Root $repo -Out $out } | Should -Not -Throw
        Test-Path (Join-Path $out 'akari-v5.zip') | Should -BeTrue
        Should -Invoke Start-Sleep -Times 2 -Exactly
        $script:Tries.Feitas = 0
        $script:Tries.Falhas = 99
        { Invoke-TestCompile -Root $repo -Out (Join-Path $TestDrive 'out-retry2') } | Should -Throw '*503*'
        $script:Tries.Feitas | Should -Be 4
    }

    It 'refuses binaries committed under assets/tools (with or without tool.json)' {
        $repo = Join-Path $TestDrive 'repo-bin'
        Write-FakeRepo -Root $repo
        Write-TestFile (Join-Path $repo 'assets\tools\loose\tool.exe') 'MZ'
        { Invoke-TestCompile -Root $repo -Out (Join-Path $TestDrive 'out-bin') } | Should -Throw '*Binaries must not be committed*'
        $repo2 = Join-Path $TestDrive 'repo-bin2'
        Write-FakeRepo -Root $repo2 -WithTool -ToolSha256 $script:ToolSha
        Write-TestFile (Join-Path $repo2 'assets\tools\fakeTool\extra.dll') 'MZ'
        { Invoke-TestCompile -Root $repo2 -Out (Join-Path $TestDrive 'out-bin2') } | Should -Throw '*Binaries must not be committed*'
    }

    It 'a failed build leaves the previous artifacts untouched; a good build replaces stale ones' {
        $repo = Join-Path $TestDrive 'repo-swap'
        $out = Join-Path $TestDrive 'out-swap'
        Write-FakeRepo -Root $repo -WithTool -ToolSha256 ('0' * 64)
        New-Item -ItemType Directory -Force -Path $out | Out-Null
        foreach ($n in 'akari-v5.zip', 'bootstrap.ps1', 'SHA256SUMS') { Set-Content -LiteralPath (Join-Path $out $n) -Value 'old' }
        { Invoke-TestCompile -Root $repo -Out $out } | Should -Throw
        (Get-Content -LiteralPath (Join-Path $out 'SHA256SUMS') -Raw).Trim() | Should -BeExactly 'old'
        $good = Join-Path $TestDrive 'repo-swap2'
        Write-FakeRepo -Root $good
        Set-Content -LiteralPath (Join-Path $out 'NOT-RELEASABLE.txt') -Value 'stale'
        Invoke-TestCompile -Root $good -Out $out
        Test-Path (Join-Path $out 'NOT-RELEASABLE.txt') | Should -BeFalse
        (Get-Content -LiteralPath (Join-Path $out 'SHA256SUMS') -Raw) | Should -Match '^[0-9a-f]{64}  '
    }

    It 'skips reparse points (a junction inside assets is not followed)' {
        $repo = Join-Path $TestDrive 'repo-junction'
        Write-FakeRepo -Root $repo
        $outside = Join-Path $TestDrive 'outside-secret'
        Write-TestFile (Join-Path $outside 'secret.txt') 'secret'
        New-Item -ItemType Junction -Path (Join-Path $repo 'assets\link') -Target $outside | Out-Null
        $out = Join-Path $TestDrive 'out-junction'
        Invoke-TestCompile -Root $repo -Out $out
        @(Get-TestEntry (Join-Path $out 'akari-v5.zip') | Where-Object { $_ -like '*secret*' -or $_ -like 'assets/link*' }).Count | Should -Be 0
    }
}
