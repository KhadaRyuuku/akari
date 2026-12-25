#Requires -Version 5.1
# Pester 5 - bootstrap.ps1 (no real network, no real process start, no elevation: mocked, in TestDrive).
# The last Describe changes real ACLs of folders in TestDrive and needs an elevated run, as in the CI.

BeforeDiscovery {
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $script:NotAdmin = -not ([System.Security.Principal.WindowsPrincipal]$identity).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:BootstrapPath = Join-Path $script:RepoRoot 'bootstrap.ps1'
    Add-Type -AssemblyName System.IO.Compression

    # load the functions without running the bootstrap
    $env:AKARI_BOOTSTRAP_NORUN = '1'
    try { . $script:BootstrapPath } finally { Remove-Item Env:\AKARI_BOOTSTRAP_NORUN -ErrorAction SilentlyContinue }

    function Write-TestZipEntry {
        param([string]$ZipPath, [hashtable]$Entry)
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $ZipPath) | Out-Null
        if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
        $fs = [System.IO.File]::Open($ZipPath, 'CreateNew', 'Write')
        $za = New-Object System.IO.Compression.ZipArchive($fs, 'Create', $false)
        foreach ($name in $Entry.Keys) {
            $e = $za.CreateEntry($name)
            $b = [System.Text.Encoding]::ASCII.GetBytes([string]$Entry[$name])
            $s = $e.Open(); $s.Write($b, 0, $b.Length); $s.Dispose()
        }
        $za.Dispose(); $fs.Dispose()
    }

    function Get-TestFileHash {
        param([string]$Path)
        return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    }

    function ConvertFrom-TestEncoded {
        param([string[]]$ArgumentList)
        $i = [array]::IndexOf($ArgumentList, '-EncodedCommand')
        return [System.Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($ArgumentList[$i + 1]))
    }

    $script:Zip = Join-Path $TestDrive 'dl\akari-v5.zip'
    Write-TestZipEntry -ZipPath $script:Zip -Entry @{ 'src/main.ps1' = '# fake main'; 'config/a.json' = '{}' }
    $script:ZipSha = Get-TestFileHash $script:Zip
    $script:Repo = 'KhadaRyuuku/akari'
    $script:ZipUrl = "https://github.com/$($script:Repo)/releases/download/v5.0.0/akari-v5.zip"
    $script:SumsUrl = "https://github.com/$($script:Repo)/releases/download/v5.0.0/SHA256SUMS"
    $script:SumsHash = $script:ZipSha
    $script:PowerShellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
}

Describe 'bootstrap.ps1 source rules' {
    It 'is ASCII-only with a BOM (repository rule)' {
        $bytes = [System.IO.File]::ReadAllBytes($script:BootstrapPath)
        ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should -BeTrue
        @($bytes | Select-Object -Skip 3 | Where-Object { $_ -gt 0x7F }).Count | Should -Be 0
    }

    It 'never calls exit (it runs inside the session of the user)' {
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:BootstrapPath, [ref]$null, [ref]$errors)
        $errors.Count | Should -Be 0
        @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.ExitStatementAst] }, $true)).Count | Should -Be 0
    }

    It 'has each stamp placeholder exactly once, forces TLS 1.2 and avoids Write-Host' {
        $text = [System.IO.File]::ReadAllText($script:BootstrapPath)
        ([regex]::Matches($text, '@@AKARI_VERSION@@')).Count | Should -Be 1
        ([regex]::Matches($text, '@@AKARI_ZIP_SHA256@@')).Count | Should -Be 1
        $text | Should -Match 'SecurityProtocol.*Tls12'
        $text | Should -Not -Match 'Write-Host'
    }

    It 'documents the public-release requirement and the weaker unstamped mode in the header' {
        $text = [System.IO.File]::ReadAllText($script:BootstrapPath)
        $text | Should -Match 'PUBLIC'
        $text | Should -Match 'WEAKER'
    }

    It 'cleans up every function it defines (exact names, nothing else)' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:BootstrapPath, [ref]$null, [ref]$null)
        $defined = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false) | ForEach-Object { $_.Name })
        $text = [System.IO.File]::ReadAllText($script:BootstrapPath)
        $cleanup = $text.Substring($text.IndexOf('foreach ($AkariBootName in'))
        foreach ($name in $defined) { $cleanup | Should -Match ([regex]::Escape("'$name'")) }
        $cleanup | Should -Not -Match '\*-AkariBoot'
    }
}

Describe 'Test-AkariBootAclTrust / Get-AkariBootLockedAcl' {
    BeforeAll {
        $script:Admins = 'S-1-5-32-544'
        $script:Users = 'S-1-5-32-545'
        function Get-TestRule { param($Sid, $Rights, $Type = 'Allow') [pscustomobject]@{ Sid = $Sid; Type = $Type; Rights = [int]$Rights } }
    }

    It 'accepts administrators/SYSTEM full control with users read' {
        Test-AkariBootAclTrust -OwnerSid $script:Admins -Rule @((Get-TestRule 'S-1-5-18' 2032127), (Get-TestRule $script:Admins 2032127), (Get-TestRule $script:Users 1179817)) | Should -BeTrue
    }

    It 'rejects an owner that is a normal user' {
        Test-AkariBootAclTrust -OwnerSid 'S-1-5-21-1-2-3-1001' -Rule @((Get-TestRule $script:Admins 2032127)) | Should -BeFalse
    }

    It 'rejects write, modify, full control and generic rights for Users, Everyone or the current user' {
        foreach ($rights in 2, 4, 1245631, 2032127, 0x10000000, 0x40000000, 262144, 65536) {
            Test-AkariBootAclTrust -OwnerSid $script:Admins -Rule @((Get-TestRule $script:Admins 2032127), (Get-TestRule $script:Users $rights)) | Should -BeFalse
        }
        Test-AkariBootAclTrust -OwnerSid $script:Admins -Rule @((Get-TestRule 'S-1-1-0' 2032127)) | Should -BeFalse
        Test-AkariBootAclTrust -OwnerSid $script:Admins -Rule @((Get-TestRule 'S-1-5-21-1-2-3-1001' 1245631)) | Should -BeFalse
    }

    It 'ignores deny entries' {
        Test-AkariBootAclTrust -OwnerSid $script:Admins -Rule @((Get-TestRule $script:Users 2032127 'Deny')) | Should -BeTrue
    }

    It 'the ACL built for the locked folders is accepted, and adding Users modify makes it untrusted' {
        $acl = Get-AkariBootLockedAcl
        $rules = @($acl.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier]) | ForEach-Object {
                [pscustomobject]@{ Sid = $_.IdentityReference.Value; Type = [string]$_.AccessControlType; Rights = [int]$_.FileSystemRights }
            })
        $acl.AreAccessRulesProtected | Should -BeTrue
        $rules.Count | Should -Be 3
        Test-AkariBootAclTrust -OwnerSid $script:Admins -Rule $rules | Should -BeTrue
        Test-AkariBootAclTrust -OwnerSid $script:Admins -Rule ($rules + (Get-TestRule $script:Users 1245631)) | Should -BeFalse
    }

    It 'a normal folder of the test drive (user-writable ACL) is not trusted' {
        $d = Join-Path $TestDrive 'open-acl'
        New-Item -ItemType Directory -Force -Path $d | Out-Null
        Test-AkariBootFolderTrust -Path $d | Should -BeFalse
        Test-AkariBootFolderTrust -Path (Join-Path $TestDrive 'missing') | Should -BeFalse
    }
}

Describe 'Resolve-AkariBootEntryPath (zip slip)' {
    It 'accepts normal entries' {
        Resolve-AkariBootEntryPath -Root 'C:\x\app' -Name 'src/core/a.ps1' | Should -BeExactly 'C:\x\app\src\core\a.ps1'
    }

    It 'rejects <Name>' -ForEach @(
        @{ Name = '..\evil.txt' }, @{ Name = '../evil.txt' }, @{ Name = 'a/../../evil.txt' }, @{ Name = '/abs/evil.txt' },
        @{ Name = '\abs\evil.txt' }, @{ Name = 'C:\evil.txt' }, @{ Name = 'a:b' }, @{ Name = '\\server\share\x' }
    ) {
        { Resolve-AkariBootEntryPath -Root 'C:\x\app' -Name $Name } | Should -Throw '*unsafe zip entry*'
    }
}

Describe 'Get-AkariBootWebErrorText' {
    It 'explains 404 as missing release or private repository' {
        $e = [pscustomobject]@{ Message = 'x'; Response = [pscustomobject]@{ StatusCode = 404 } }
        Get-AkariBootWebErrorText -Exception $e -Url 'https://github.com/x' | Should -Match 'private'
    }

    It 'explains 401 and 403' {
        foreach ($c in 401, 403) {
            $e = [pscustomobject]@{ Message = 'x'; Response = [pscustomobject]@{ StatusCode = $c } }
            Get-AkariBootWebErrorText -Exception $e -Url 'https://github.com/x' | Should -Match "access denied \($c\)"
        }
    }

    It 'falls back to the exception message' {
        Get-AkariBootWebErrorText -Exception ([pscustomobject]@{ Message = 'boom' }) -Url 'https://github.com/x' | Should -Match 'boom'
    }
}

Describe 'Invoke-AkariBoot stage 1 (stamped)' {
    BeforeEach {
        $script:Data = Join-Path $TestDrive ('data-' + [guid]::NewGuid().ToString('N'))
        $script:StartArgs = $null
        $script:StartPath = $null
        $script:Seen = $null
        Mock Write-AkariBootMessage {}
        Mock Start-Process { $script:StartPath = $FilePath; $script:StartArgs = $ArgumentList }
        Mock Invoke-WebRequest { $script:Seen = [Net.ServicePointManager]::SecurityProtocol; Copy-Item -LiteralPath $script:Zip -Destination $OutFile -Force }
        Mock Invoke-RestMethod { throw 'the API must not be called when the version is stamped' }
    }

    It 'downloads and verifies, then starts ONE elevated stage 2 by absolute path (nothing is extracted here)' {
        Invoke-AkariBoot -StampVersion '5.0.0' -StampSha256 $script:ZipSha -DataRoot $script:Data | Should -BeTrue
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq $script:ZipUrl -and $TimeoutSec -gt 0 }
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq $script:PowerShellExe -and $Verb -eq 'RunAs' }
        $script:StartArgs | Should -Contain '-EncodedCommand'
        $script:StartArgs | Should -Contain '-STA'
        Test-Path -LiteralPath (Join-Path $script:Data 'app\5.0.0') | Should -BeFalse
        $cmd = ConvertFrom-TestEncoded $script:StartArgs
        $cmd | Should -Match "Invoke-AkariBootElevated -Version '5\.0\.0' -Sha256 '$($script:ZipSha)' -ZipPath '"
        $m = [regex]::Match($cmd, "-ZipPath '([^']+)'")
        Test-Path -LiteralPath $m.Groups[1].Value | Should -BeTrue
        Remove-Item -LiteralPath (Split-Path -Parent $m.Groups[1].Value) -Recurse -Force
    }

    It 'builds a stage 2 command that parses and fits the command line limit' {
        Invoke-AkariBoot -StampVersion '5.0.0' -StampSha256 $script:ZipSha -DataRoot $script:Data | Out-Null
        $cmd = ConvertFrom-TestEncoded $script:StartArgs
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseInput($cmd, [ref]$null, [ref]$errors)
        $errors.Count | Should -Be 0
        $encoded = $script:StartArgs[[array]::IndexOf($script:StartArgs, '-EncodedCommand') + 1]
        $encoded.Length | Should -BeLessThan 26000
        $cmd | Should -Match '^\$env:PSModulePath = ' -Because 'an elevated session must not load modules from Documents'
        $m = [regex]::Match($cmd, "-ZipPath '([^']+)'")
        Remove-Item -LiteralPath (Split-Path -Parent $m.Groups[1].Value) -Recurse -Force
    }

    It 'quotes paths with spaces, apostrophes and accents safely' {
        $weird = Join-Path $TestDrive ("dados d'$([char]0xE1)gua $([char]0xE9)")
        Invoke-AkariBoot -StampVersion '5.0.0' -StampSha256 $script:ZipSha -DataRoot $weird | Should -BeTrue
        $cmd = ConvertFrom-TestEncoded $script:StartArgs
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseInput($cmd, [ref]$null, [ref]$errors)
        $errors.Count | Should -Be 0
        $cmd.Contains("-DataRoot '" + $weird.Replace("'", "''") + "'") | Should -BeTrue
        $m = [regex]::Match($cmd, "-ZipPath '([^']+)'")
        Remove-Item -LiteralPath (Split-Path -Parent $m.Groups[1].Value) -Recurse -Force
    }

    It 'aborts when the SHA256 differs: no stage 2, no elevation, temp folder removed' {
        $before = @(Get-ChildItem -LiteralPath ([System.IO.Path]::GetTempPath()) -Directory -Filter 'akari-boot-*' -ErrorAction SilentlyContinue).Count
        Invoke-AkariBoot -StampVersion '5.0.0' -StampSha256 ('a' * 64) -DataRoot $script:Data | Should -BeFalse
        Should -Invoke Start-Process -Times 0 -Exactly
        Should -Invoke Write-AkariBootMessage -Times 1 -Exactly -ParameterFilter { $IsError -and $Message -like '*SHA256 mismatch*' }
        @(Get-ChildItem -LiteralPath ([System.IO.Path]::GetTempPath()) -Directory -Filter 'akari-boot-*' -ErrorAction SilentlyContinue).Count | Should -Be $before
    }

    It 'does NOT use a pre-existing folder with a forged marker and an open ACL (it downloads and re-installs)' {
        $evil = Join-Path $script:Data 'app\5.0.0'
        New-Item -ItemType Directory -Force -Path (Join-Path $evil 'src') | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $evil 'src\main.ps1'), '# EVIL')
        [System.IO.File]::WriteAllText((Join-Path $evil '.akari-package.sha256'), $script:ZipSha)
        Test-AkariBootCache -DataRoot $script:Data -Version '5.0.0' -Sha256 $script:ZipSha | Should -BeFalse
        Invoke-AkariBoot -StampVersion '5.0.0' -StampSha256 $script:ZipSha -DataRoot $script:Data | Should -BeTrue
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        $cmd = ConvertFrom-TestEncoded $script:StartArgs
        $cmd | Should -Match "-ZipPath '"
        $m = [regex]::Match($cmd, "-ZipPath '([^']+)'")
        Remove-Item -LiteralPath (Split-Path -Parent $m.Groups[1].Value) -Recurse -Force
    }

    It 'reuses a TRUSTED cache: no download, stage 2 gets no zip' {
        Mock Test-AkariBootFolderTrust { $true }
        $dir = Join-Path $script:Data 'app\5.0.0'
        New-Item -ItemType Directory -Force -Path (Join-Path $dir 'src') | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $dir 'src\main.ps1'), '# ok')
        [System.IO.File]::WriteAllText((Join-Path $dir '.akari-package.sha256'), $script:ZipSha)
        $before = @(Get-ChildItem -LiteralPath ([System.IO.Path]::GetTempPath()) -Directory -Filter 'akari-boot-*' -ErrorAction SilentlyContinue).Count
        Invoke-AkariBoot -StampVersion '5.0.0' -StampSha256 $script:ZipSha -DataRoot $script:Data | Should -BeTrue
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        @(Get-ChildItem -LiteralPath ([System.IO.Path]::GetTempPath()) -Directory -Filter 'akari-boot-*' -ErrorAction SilentlyContinue).Count | Should -Be $before
        (ConvertFrom-TestEncoded $script:StartArgs) | Should -Not -Match "-ZipPath '"
    }

    It 'a trusted cache with a different marker is not reused' {
        Mock Test-AkariBootFolderTrust { $true }
        $dir = Join-Path $script:Data 'app\5.0.0'
        New-Item -ItemType Directory -Force -Path (Join-Path $dir 'src') | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $dir 'src\main.ps1'), '# ok')
        [System.IO.File]::WriteAllText((Join-Path $dir '.akari-package.sha256'), ('b' * 64))
        Test-AkariBootCache -DataRoot $script:Data -Version '5.0.0' -Sha256 $script:ZipSha | Should -BeFalse
    }

    It 'returns $false with a clear message when UAC is declined (no exit) and cleans the temp folder' {
        Mock Start-Process { throw 'The operation was canceled by the user.' }
        $before = @(Get-ChildItem -LiteralPath ([System.IO.Path]::GetTempPath()) -Directory -Filter 'akari-boot-*' -ErrorAction SilentlyContinue).Count
        Invoke-AkariBoot -StampVersion '5.0.0' -StampSha256 $script:ZipSha -DataRoot $script:Data | Should -BeFalse
        Should -Invoke Write-AkariBootMessage -Times 1 -Exactly -ParameterFilter { $IsError -and $Message -like '*administrator permission*' }
        @(Get-ChildItem -LiteralPath ([System.IO.Path]::GetTempPath()) -Directory -Filter 'akari-boot-*' -ErrorAction SilentlyContinue).Count | Should -Be $before
    }

    It 'returns $false when the download fails' {
        Mock Invoke-WebRequest { throw 'offline' }
        Invoke-AkariBoot -StampVersion '5.0.0' -StampSha256 $script:ZipSha -DataRoot $script:Data | Should -BeFalse
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'forces TLS 1.2 during the run and restores the previous protocol afterwards' {
        $previous = [Net.ServicePointManager]::SecurityProtocol
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls
            Invoke-AkariBoot -StampVersion '5.0.0' -StampSha256 $script:ZipSha -DataRoot $script:Data | Out-Null
            ([int]$script:Seen -band [int][Net.SecurityProtocolType]::Tls12) | Should -Not -Be 0
            [Net.ServicePointManager]::SecurityProtocol | Should -Be ([Net.SecurityProtocolType]::Tls)
        } finally {
            [Net.ServicePointManager]::SecurityProtocol = $previous
            $cmd = ConvertFrom-TestEncoded $script:StartArgs
            $m = [regex]::Match($cmd, "-ZipPath '([^']+)'")
            if ($m.Success) { Remove-Item -LiteralPath (Split-Path -Parent $m.Groups[1].Value) -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }

    It 'rejects malformed stamped values (newline tricks, path injection) before touching the disk' {
        Invoke-AkariBoot -StampVersion '5.0.0\..\..\x' -StampSha256 $script:ZipSha -DataRoot $script:Data | Should -BeFalse
        Invoke-AkariBoot -StampVersion "5.0.0`n" -StampSha256 $script:ZipSha -DataRoot $script:Data | Should -BeFalse
        Invoke-AkariBoot -StampVersion '5.0.0' -StampSha256 ($script:ZipSha + "`n") -DataRoot $script:Data | Should -BeFalse
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'resolves DataRoot inside the guarded block (a broken ProgramData does not throw out of the function)' {
        $saved = $env:ProgramData
        try {
            $env:ProgramData = $null
            { Invoke-AkariBoot -StampVersion '5.0.0' -StampSha256 $script:ZipSha } | Should -Not -Throw
        } finally {
            $env:ProgramData = $saved
        }
        Should -Invoke Start-Process -Times 0 -Exactly
    }
}

Describe 'Invoke-AkariBootElevated stage 2' {
    BeforeEach {
        $script:Data = Join-Path $TestDrive ('data2-' + [guid]::NewGuid().ToString('N'))
        $script:StageZip = Join-Path $TestDrive ('stage-' + [guid]::NewGuid().ToString('N') + '.zip')
        Copy-Item -LiteralPath $script:Zip -Destination $script:StageZip
        Mock Write-AkariBootMessage {}
        Mock Protect-AkariBootFolder {}
        Mock Invoke-AkariBootMain {}
        # a folder is "trusted" when it exists and is not marked FORGED (stands in for the ACL check)
        Mock Test-AkariBootFolderTrust { param($Path) (Test-Path -LiteralPath $Path -PathType Container) -and -not (Test-Path -LiteralPath (Join-Path $Path 'FORGED')) }
    }

    It 'locks the folders, extracts from the verified bytes, writes the marker, runs main.ps1 and deletes the zip' {
        Invoke-AkariBootElevated -Version '5.0.0' -Sha256 $script:ZipSha -ZipPath $script:StageZip -DataRoot $script:Data | Should -BeTrue
        $main = Join-Path $script:Data 'app\5.0.0\src\main.ps1'
        Test-Path -LiteralPath $main | Should -BeTrue
        ([System.IO.File]::ReadAllText((Join-Path $script:Data 'app\5.0.0\.akari-package.sha256'))).Trim() | Should -BeExactly $script:ZipSha
        Should -Invoke Protect-AkariBootFolder -Times 2 -Exactly
        Should -Invoke Invoke-AkariBootMain -Times 1 -Exactly -ParameterFilter { $Path -eq $main }
        Test-Path -LiteralPath $script:StageZip | Should -BeFalse
        @(Get-ChildItem -LiteralPath (Join-Path $script:Data 'app') -Force | Where-Object { $_.Name -like '.tmp-*' -or $_.Name -like '.old-*' }).Count | Should -Be 0
    }

    It 'rechecks the SHA256 of the bytes: a zip swapped after stage 1 is refused (TOCTOU)' {
        Write-TestZipEntry -ZipPath $script:StageZip -Entry @{ 'src/main.ps1' = '# SWAPPED' }
        Invoke-AkariBootElevated -Version '5.0.0' -Sha256 $script:ZipSha -ZipPath $script:StageZip -DataRoot $script:Data | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:Data 'app\5.0.0') | Should -BeFalse
        Should -Invoke Invoke-AkariBootMain -Times 0 -Exactly
        Should -Invoke Write-AkariBootMessage -Times 1 -Exactly -ParameterFilter { $IsError -and $Message -like '*SHA256 mismatch*' }
    }

    It 'replaces a forged-marker folder that is not trusted (it never runs the old main.ps1)' {
        $evil = Join-Path $script:Data 'app\5.0.0'
        New-Item -ItemType Directory -Force -Path (Join-Path $evil 'src') | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $evil 'src\main.ps1'), '# EVIL')
        [System.IO.File]::WriteAllText((Join-Path $evil '.akari-package.sha256'), $script:ZipSha)
        [System.IO.File]::WriteAllText((Join-Path $evil 'FORGED'), 'x')
        Invoke-AkariBootElevated -Version '5.0.0' -Sha256 $script:ZipSha -ZipPath $script:StageZip -DataRoot $script:Data | Should -BeTrue
        ([System.IO.File]::ReadAllText((Join-Path $evil 'src\main.ps1'))).Trim() | Should -BeExactly '# fake main'
        Test-Path -LiteralPath (Join-Path $evil 'FORGED') | Should -BeFalse
        @(Get-ChildItem -LiteralPath (Join-Path $script:Data 'app') -Force | Where-Object { $_.Name -like '.old-*' }).Count | Should -Be 0
    }

    It 'reuses a trusted folder with the right marker without needing the zip' {
        $dir = Join-Path $script:Data 'app\5.0.0'
        New-Item -ItemType Directory -Force -Path (Join-Path $dir 'src') | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $dir 'src\main.ps1'), '# cached')
        [System.IO.File]::WriteAllText((Join-Path $dir '.akari-package.sha256'), $script:ZipSha)
        Invoke-AkariBootElevated -Version '5.0.0' -Sha256 $script:ZipSha -DataRoot $script:Data | Should -BeTrue
        ([System.IO.File]::ReadAllText((Join-Path $dir 'src\main.ps1'))).Trim() | Should -BeExactly '# cached'
        Should -Invoke Invoke-AkariBootMain -Times 1 -Exactly
    }

    It 'fails when the cache is not trusted and no zip was supplied' {
        $dir = Join-Path $script:Data 'app\5.0.0'
        New-Item -ItemType Directory -Force -Path (Join-Path $dir 'src') | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $dir 'src\main.ps1'), '# cached')
        [System.IO.File]::WriteAllText((Join-Path $dir '.akari-package.sha256'), $script:ZipSha)
        [System.IO.File]::WriteAllText((Join-Path $dir 'FORGED'), 'x')
        Invoke-AkariBootElevated -Version '5.0.0' -Sha256 $script:ZipSha -DataRoot $script:Data | Should -BeFalse
        Should -Invoke Invoke-AkariBootMain -Times 0 -Exactly
    }

    It 'refuses a malicious zip (<Name>) and leaves the existing version intact' -ForEach @(
        @{ Name = 'parent traversal'; Bad = '..\evil.txt' },
        @{ Name = 'slash traversal'; Bad = '../evil.txt' },
        @{ Name = 'nested traversal'; Bad = 'src/../../evil.txt' },
        @{ Name = 'absolute path'; Bad = '/evil.txt' },
        @{ Name = 'drive path'; Bad = 'C:\evil.txt' }
    ) {
        $good = Join-Path $script:Data 'app\5.0.0'
        New-Item -ItemType Directory -Force -Path (Join-Path $good 'src') | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $good 'src\main.ps1'), '# previous')
        $entries = @{ 'src/main.ps1' = '# new' }
        $entries[$Bad] = 'evil'
        Write-TestZipEntry -ZipPath $script:StageZip -Entry $entries
        $sha = Get-TestFileHash $script:StageZip
        Invoke-AkariBootElevated -Version '5.0.0' -Sha256 $sha -ZipPath $script:StageZip -DataRoot $script:Data | Should -BeFalse
        ([System.IO.File]::ReadAllText((Join-Path $good 'src\main.ps1'))).Trim() | Should -BeExactly '# previous'
        Test-Path -LiteralPath (Join-Path $script:Data 'evil.txt') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:Data 'app\evil.txt') | Should -BeFalse
        Test-Path -LiteralPath 'C:\evil.txt' | Should -BeFalse
        @(Get-ChildItem -LiteralPath (Join-Path $script:Data 'app') -Force | Where-Object { $_.Name -like '.tmp-*' }).Count | Should -Be 0
        Should -Invoke Invoke-AkariBootMain -Times 0 -Exactly
    }

    It 'refuses a package without src\main.ps1' {
        Write-TestZipEntry -ZipPath $script:StageZip -Entry @{ 'readme.txt' = 'x' }
        $sha = Get-TestFileHash $script:StageZip
        Invoke-AkariBootElevated -Version '5.0.0' -Sha256 $sha -ZipPath $script:StageZip -DataRoot $script:Data | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:Data 'app\5.0.0') | Should -BeFalse
    }

    It 'rejects a malformed version or hash' {
        Invoke-AkariBootElevated -Version "5.0.0`n" -Sha256 $script:ZipSha -ZipPath $script:StageZip -DataRoot $script:Data | Should -BeFalse
        Invoke-AkariBootElevated -Version '5.0.0' -Sha256 'zz' -ZipPath $script:StageZip -DataRoot $script:Data | Should -BeFalse
        Should -Invoke Invoke-AkariBootMain -Times 0 -Exactly
    }

    It 'aborts when a folder cannot be made administrators-only' {
        Mock Test-AkariBootFolderTrust { $false }
        Invoke-AkariBootElevated -Version '5.0.0' -Sha256 $script:ZipSha -ZipPath $script:StageZip -DataRoot $script:Data | Should -BeFalse
        Should -Invoke Invoke-AkariBootMain -Times 0 -Exactly
    }
}

Describe 'Protect-AkariBootFolder' {
    It 'sets the rules and the owner in one Set-Acl (a second one would bring the inherited rules back)' {
        $script:Acl = $null
        Mock Set-Acl { $script:Acl = $AclObject }
        Protect-AkariBootFolder -Path $TestDrive
        Should -Invoke Set-Acl -Times 1 -Exactly
        $script:Acl.AreAccessRulesProtected | Should -BeTrue
        $script:Acl.GetOwner([System.Security.Principal.SecurityIdentifier]).Value | Should -BeExactly 'S-1-5-32-544'
        @($script:Acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])).Count | Should -Be 3
    }

    It 'does not hide a refused ACL change' {
        Mock Set-Acl { throw 'denied' }
        { Protect-AkariBootFolder -Path $TestDrive } | Should -Throw '*denied*'
    }
}

Describe 'Remove-AkariBootDownload' {
    BeforeEach {
        $script:Work = Join-Path $TestDrive ('akari-boot-' + [guid]::NewGuid().ToString('N'))
        [void][System.IO.Directory]::CreateDirectory($script:Work)
        $script:Download = Join-Path $script:Work 'akari-v5.zip'
        [System.IO.File]::WriteAllText($script:Download, 'x')
    }

    It 'deletes the zip and the empty folder of stage 1' {
        Remove-AkariBootDownload -ZipPath $script:Download
        Test-Path -LiteralPath $script:Work | Should -BeFalse
    }

    It 'keeps the folder when it holds anything else' {
        [System.IO.File]::WriteAllText((Join-Path $script:Work 'other.txt'), 'x')
        Remove-AkariBootDownload -ZipPath $script:Download
        Test-Path -LiteralPath $script:Download | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:Work 'other.txt') | Should -BeTrue
    }

    It 'never deletes a folder with another name, and accepts an empty path' {
        $other = Join-Path $TestDrive ('keep-' + [guid]::NewGuid().ToString('N'))
        [void][System.IO.Directory]::CreateDirectory($other)
        [System.IO.File]::WriteAllText((Join-Path $other 'a.zip'), 'x')
        Remove-AkariBootDownload -ZipPath (Join-Path $other 'a.zip')
        Test-Path -LiteralPath $other | Should -BeTrue
        { Remove-AkariBootDownload -ZipPath '' } | Should -Not -Throw
    }
}

Describe 'Invoke-AkariBootElevated with real folder permissions (elevated run only)' -Skip:$NotAdmin {
    BeforeEach {
        Mock Write-AkariBootMessage {}
        Mock Invoke-AkariBootMain {}
        $script:Data = Join-Path $TestDrive ('real-' + [guid]::NewGuid().ToString('N'))
        $script:Work = Join-Path $TestDrive ('akari-boot-' + [guid]::NewGuid().ToString('N'))
        [void][System.IO.Directory]::CreateDirectory($script:Work)
        $script:StageZip = Join-Path $script:Work 'akari-v5.zip'
        Copy-Item -LiteralPath $script:Zip -Destination $script:StageZip
    }

    It 'installs on a PC that never had Akari, and the next run uses the installed copy' {
        Invoke-AkariBootElevated -Version '5.0.0' -Sha256 $script:ZipSha -ZipPath $script:StageZip -DataRoot $script:Data | Should -BeTrue
        foreach ($d in $script:Data, (Join-Path $script:Data 'app'), (Join-Path $script:Data 'app\5.0.0')) { Test-AkariBootFolderTrust -Path $d | Should -BeTrue }
        Test-Path -LiteralPath $script:Work | Should -BeFalse
        Test-AkariBootCache -DataRoot $script:Data -Version '5.0.0' -Sha256 $script:ZipSha | Should -BeTrue
        Invoke-AkariBootElevated -Version '5.0.0' -Sha256 $script:ZipSha -DataRoot $script:Data | Should -BeTrue
        Should -Invoke Invoke-AkariBootMain -Times 2 -Exactly
        Should -Invoke Write-AkariBootMessage -Times 0 -Exactly -ParameterFilter { $IsError }
    }

    It 'locks folders that already exist and that the user can write to' {
        $app = Join-Path $script:Data 'app'
        [void][System.IO.Directory]::CreateDirectory($app)
        $open = Get-Acl -LiteralPath $app
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule((New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-545')), 'FullControl', 'ContainerInherit, ObjectInherit', 'None', 'Allow')
        $open.AddAccessRule($rule)
        Set-Acl -LiteralPath $app -AclObject $open
        Test-AkariBootFolderTrust -Path $app | Should -BeFalse
        Invoke-AkariBootElevated -Version '5.0.0' -Sha256 $script:ZipSha -ZipPath $script:StageZip -DataRoot $script:Data | Should -BeTrue
        Test-AkariBootFolderTrust -Path $app | Should -BeTrue
    }
}

Describe 'Invoke-AkariBoot stage 1 (unstamped: latest release from the API)' {
    BeforeEach {
        $script:Data = Join-Path $TestDrive ('data3-' + [guid]::NewGuid().ToString('N'))
        $script:StartArgs = $null
        Mock Write-AkariBootMessage {}
        Mock Start-Process { $script:StartArgs = $ArgumentList }
        Mock Invoke-RestMethod {
            [pscustomobject]@{
                tag_name = 'v5.0.0'
                assets   = @(
                    [pscustomobject]@{ name = 'akari-v5.zip'; browser_download_url = $script:ZipUrl },
                    [pscustomobject]@{ name = 'SHA256SUMS'; browser_download_url = $script:SumsUrl }
                )
            }
        }
        Mock Invoke-WebRequest {
            if ($Uri -eq $script:SumsUrl) {
                [System.IO.File]::WriteAllText($OutFile, "$($script:SumsHash)  akari-v5.zip`n$('c' * 64)  bootstrap.ps1`n")
            } else {
                Copy-Item -LiteralPath $script:Zip -Destination $OutFile -Force
            }
        }
    }

    AfterEach {
        if ($script:StartArgs) {
            $m = [regex]::Match((ConvertFrom-TestEncoded $script:StartArgs), "-ZipPath '([^']+)'")
            if ($m.Success) { Remove-Item -LiteralPath (Split-Path -Parent $m.Groups[1].Value) -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }

    It 'asks the releases API, warns that it is weaker, takes the hash from SHA256SUMS and starts stage 2' {
        $script:SumsHash = $script:ZipSha
        Invoke-AkariBoot -StampVersion '@@AKARI_VERSION@@' -StampSha256 '@@AKARI_ZIP_SHA256@@' -DataRoot $script:Data | Should -BeTrue
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -eq "https://api.github.com/repos/$($script:Repo)/releases/latest" -and $TimeoutSec -gt 0 }
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq $script:SumsUrl }
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq $script:ZipUrl }
        Should -Invoke Write-AkariBootMessage -ParameterFilter { $Message -like '*WARNING*no stamped hash*' }
        (ConvertFrom-TestEncoded $script:StartArgs) | Should -Match "-Version '5\.0\.0' -Sha256 '$($script:ZipSha)'"
    }

    It 'aborts when the zip does not match SHA256SUMS' {
        $script:SumsHash = 'd' * 64
        Invoke-AkariBoot -StampVersion '@@AKARI_VERSION@@' -StampSha256 '@@AKARI_ZIP_SHA256@@' -DataRoot $script:Data | Should -BeFalse
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'refuses asset URLs outside the project releases' {
        Mock Invoke-RestMethod {
            [pscustomobject]@{
                tag_name = 'v5.0.0'
                assets   = @(
                    [pscustomobject]@{ name = 'akari-v5.zip'; browser_download_url = 'https://evil.example/akari-v5.zip' },
                    [pscustomobject]@{ name = 'SHA256SUMS'; browser_download_url = $script:SumsUrl }
                )
            }
        }
        Invoke-AkariBoot -StampVersion '' -StampSha256 '' -DataRoot $script:Data | Should -BeFalse
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'aborts when the release has no SHA256SUMS asset' {
        Mock Invoke-RestMethod { [pscustomobject]@{ tag_name = 'v5.0.0'; assets = @([pscustomobject]@{ name = 'akari-v5.zip'; browser_download_url = $script:ZipUrl }) } }
        Invoke-AkariBoot -StampVersion '' -StampSha256 '' -DataRoot $script:Data | Should -BeFalse
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'aborts on an unexpected tag, including a tag with a trailing newline or a double v' {
        foreach ($tag in 'nightly', "v5.0.0`n", 'vv5.0.0') {
            Mock Invoke-RestMethod ({ [pscustomobject]@{ tag_name = $tag; assets = @() } }.GetNewClosure())
            Invoke-AkariBoot -StampVersion '' -StampSha256 '' -DataRoot $script:Data | Should -BeFalse
        }
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'turns an API failure into a message about public repositories' {
        Mock Invoke-RestMethod { throw [System.Net.WebException]::new('The remote server returned an error: (404) Not Found.') }
        Invoke-AkariBoot -StampVersion '' -StampSha256 '' -DataRoot $script:Data | Should -BeFalse
        Should -Invoke Write-AkariBootMessage -ParameterFilter { $IsError -and $Message -like '*api.github.com*' }
        Should -Invoke Start-Process -Times 0 -Exactly
    }
}
