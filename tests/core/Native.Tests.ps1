#Requires -Version 5.1
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Test bodies and fakes keep the contract signatures (param($Job, $Arguments), OnDone/OnProgress, event handlers) without using every parameter.')]
param()
# Pester 5 - src/core/Native.ps1 (ARCHITECTURE 12.1, 13.1, 22.1, 22.3)

BeforeAll {
    . (Join-Path $PSScriptRoot '_CoreTestHelper.ps1')
    Register-TestSafetyMock
    Initialize-TestCore

    function Get-TestTypeSource {
        param([Parameter(Mandatory)][string]$Namespace)
        "namespace $Namespace { public static class Probe { public static int Answer() { return 42; } } }"
    }
    $script:CacheBase = Join-Path $env:TEMP 'akari-tests-cache'
    Get-ChildItem -LiteralPath $script:CacheBase -Directory -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
    $script:CacheRun = Join-Path $script:CacheBase ([guid]::NewGuid().ToString('N'))
    $script:Cache = Join-Path $script:CacheRun 'cache'
}

Describe 'Add-AkariType' {
    It 'compiles into the cache with a .sha256 side file and loads the type' {
        $ns = 'AkTest' + [guid]::NewGuid().ToString('N')
        $t = Add-AkariType -Name 'Probe' -TypeDefinition (Get-TestTypeSource -Namespace $ns) -TypeName "$ns.Probe" -CacheRoot $script:Cache
        $t.FullName | Should -Be "$ns.Probe"
        $t::Answer() | Should -Be 42
        $dll = @(Get-ChildItem -LiteralPath $script:Cache -Filter 'Probe_*.dll')
        $dll.Count | Should -Be 1
        $dll[0].Name | Should -Match '^Probe_[0-9a-f]{12}\.dll$'
        $side = [System.IO.Path]::ChangeExtension($dll[0].FullName, '.sha256')
        ([System.IO.File]::ReadAllText($side)).Trim() | Should -Be (Get-FileHash -LiteralPath $dll[0].FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        @(Get-ChildItem -LiteralPath $script:Cache -Filter '*.tmp').Count | Should -Be 0
    }

    It 'returns the loaded type without compiling again' {
        $ns = 'AkTest' + [guid]::NewGuid().ToString('N')
        $src = Get-TestTypeSource -Namespace $ns
        $a = Add-AkariType -Name 'Again' -TypeDefinition $src -TypeName "$ns.Probe" -CacheRoot $script:Cache
        Mock Add-Type { throw 'should not compile' }
        $b = Add-AkariType -Name 'Again' -TypeDefinition $src -TypeName "$ns.Probe" -CacheRoot $script:Cache
        [object]::ReferenceEquals($a, $b) | Should -BeTrue
    }

    It 'deletes older DLLs of the same name' {
        $ns = 'AkTest' + [guid]::NewGuid().ToString('N')
        [void][System.IO.Directory]::CreateDirectory($script:Cache)
        Write-TestFile -Path (Join-Path $script:Cache 'Old_aaaaaaaaaaaa.dll') -Text 'x'
        Write-TestFile -Path (Join-Path $script:Cache 'Old_aaaaaaaaaaaa.sha256') -Text 'x'
        Write-TestFile -Path (Join-Path $script:Cache 'Older_aaaaaaaaaaaa.dll') -Text 'x'
        [void](Add-AkariType -Name 'Old' -TypeDefinition (Get-TestTypeSource -Namespace $ns) -TypeName "$ns.Probe" -CacheRoot $script:Cache)
        Test-Path -LiteralPath (Join-Path $script:Cache 'Old_aaaaaaaaaaaa.dll') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:Cache 'Old_aaaaaaaaaaaa.sha256') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:Cache 'Older_aaaaaaaaaaaa.dll') | Should -BeTrue
    }

    It 'loads a verified DLL compiled by another process' {
        $ns = 'AkTest' + [guid]::NewGuid().ToString('N')
        $src = Get-TestTypeSource -Namespace $ns
        $cache = Join-Path $script:CacheRun 'shared'
        $native = Join-Path $script:RepoRoot 'src\core\Native.ps1'
        $srcFile = Join-Path $TestDrive "$ns.cs"
        Write-TestFile -Path $srcFile -Text $src
        $cmd = ". '$native'; [void](Add-AkariType -Name Shared -TypeDefinition ([IO.File]::ReadAllText('$srcFile')) -TypeName '$ns.Probe' -CacheRoot '$cache')"
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $cmd
        $dll = @(Get-ChildItem -LiteralPath $cache -Filter 'Shared_*.dll')
        $dll.Count | Should -Be 1
        $stamp = $dll[0].LastWriteTimeUtc
        $t = Add-AkariType -Name 'Shared' -TypeDefinition $src -TypeName "$ns.Probe" -CacheRoot $cache
        $t::Answer() | Should -Be 42
        $t.Assembly.Location | Should -BeNullOrEmpty
        (Get-AkariInternalSha256 -Bytes ([System.IO.File]::ReadAllBytes($dll[0].FullName))) | Should -Be ([System.IO.File]::ReadAllText([System.IO.Path]::ChangeExtension($dll[0].FullName, '.sha256')).Trim())
        (Get-Item -LiteralPath $dll[0].FullName).LastWriteTimeUtc | Should -Be $stamp
    }

    It 'never loads a tampered DLL (hash mismatch) and compiles in memory instead' {
        $ns = 'AkTest' + [guid]::NewGuid().ToString('N')
        $src = Get-TestTypeSource -Namespace $ns
        $cache = Join-Path $script:CacheRun 'tampered'
        $native = Join-Path $script:RepoRoot 'src\core\Native.ps1'
        $srcFile = Join-Path $TestDrive "$ns.cs"
        Write-TestFile -Path $srcFile -Text $src
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ". '$native'; [void](Add-AkariType -Name Tam -TypeDefinition ([IO.File]::ReadAllText('$srcFile')) -TypeName '$ns.Probe' -CacheRoot '$cache')"
        $side = @(Get-ChildItem -LiteralPath $cache -Filter 'Tam_*.sha256')[0].FullName
        Write-TestFile -Path $side -Text ('0' * 64)
        $t = Add-AkariType -Name 'Tam' -TypeDefinition $src -TypeName "$ns.Probe" -CacheRoot $cache
        $t::Answer() | Should -Be 42
        $t.Assembly.Location | Should -BeNullOrEmpty
    }

    It 'compiles in memory when the cache folder cannot be created' {
        $ns = 'AkTest' + [guid]::NewGuid().ToString('N')
        $blocker = Join-Path $TestDrive 'blocker'
        Write-TestFile -Path $blocker -Text 'file, not folder'
        $t = Add-AkariType -Name 'Mem' -TypeDefinition (Get-TestTypeSource -Namespace $ns) -TypeName "$ns.Probe" -CacheRoot (Join-Path $blocker 'sub')
        $t::Answer() | Should -Be 42
    }

    It 'uses Get-AkariPath Cache by default' {
        $ns = 'AkTest' + [guid]::NewGuid().ToString('N')
        $default = Join-Path $script:CacheRun 'defaultcache'
        Mock Test-AkariAdmin { $false }
        Mock Get-AkariPath -ParameterFilter { $Name -eq 'Cache' } -MockWith { $default }
        [void](Add-AkariType -Name 'Def' -TypeDefinition (Get-TestTypeSource -Namespace $ns) -TypeName "$ns.Probe")
        @(Get-ChildItem -LiteralPath $default -Filter 'Def_*.dll').Count | Should -Be 1
    }

    It 'throws when the source does not define the type' {
        $ns = 'AkTest' + [guid]::NewGuid().ToString('N')
        { Add-AkariType -Name 'Wrong' -TypeDefinition (Get-TestTypeSource -Namespace $ns) -TypeName "$ns.Missing" -CacheRoot $script:Cache } | Should -Throw '*not produced*'
    }
}


Describe 'Trusted DLL cache when elevated (review PR #6)' {
    It 'does not trust a folder owned by a non-admin user' {
        $parent = Join-Path $TestDrive 'dataroot-user'
        [void][System.IO.Directory]::CreateDirectory($parent)
        Test-AkariInternalTrustedCache -Path (Join-Path $parent 'cache') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $parent 'cache') | Should -BeFalse
        Test-AkariInternalTrustedCache -Path (Join-Path $TestDrive 'naoexiste\cache') | Should -BeFalse
    }

    It 'does not trust reparse points' {
        $target = Join-Path $TestDrive 'alvo'
        $link = Join-Path $TestDrive 'juncao'
        [void][System.IO.Directory]::CreateDirectory($target)
        & cmd.exe /d /c mklink /J "$link" "$target" | Out-Null
        Mock Get-Acl { Get-AkariInternalAdminOnlySecurity }
        Test-AkariInternalTrustedCache -Path (Join-Path $link 'cache') | Should -BeFalse
        Test-AkariInternalTrustedCache -Path $link | Should -BeFalse
    }

    It 'trusts an admin-owned admin-only folder and fixes the ACL of the cache folder' {
        $parent = Join-Path $TestDrive 'dataroot-admin'
        [void][System.IO.Directory]::CreateDirectory($parent)
        Write-TestFile -Path (Join-Path $parent 'cache\velho.dll') -Text 'x'
        $script:AclCalls = 0
        Mock Get-Acl {
            $script:AclCalls++
            if ($LiteralPath -like '*\cache' -and $script:AclCalls -eq 2) {
                $open = Get-AkariInternalAdminOnlySecurity
                $users = [System.Security.Principal.SecurityIdentifier]::new('S-1-5-32-545')
                $open.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new($users, 'Modify', 'Allow'))
                return $open
            }
            Get-AkariInternalAdminOnlySecurity
        }
        Mock Set-Acl { }
        Test-AkariInternalTrustedCache -Path (Join-Path $parent 'cache') | Should -BeTrue
        Should -Invoke Set-Acl -Times 2
        Mock Set-Acl { throw 'acesso negado' }
        $script:AclCalls = 0
        Test-AkariInternalTrustedCache -Path (Join-Path $parent 'cache') | Should -BeFalse
    }

    It 'checks owner and write rights' {
        $acl = Get-AkariInternalAdminOnlySecurity
        Test-AkariInternalAdminOnlyAcl -Acl $acl -RequireAdminOwner | Should -BeTrue
        $acl.SetOwner([System.Security.Principal.WindowsIdentity]::GetCurrent().User)
        Test-AkariInternalAdminOnlyAcl -Acl $acl -RequireAdminOwner | Should -BeFalse
        Test-AkariInternalAdminOnlyAcl -Acl $acl | Should -BeTrue
        $read = Get-AkariInternalAdminOnlySecurity
        $read.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new([System.Security.Principal.SecurityIdentifier]::new('S-1-5-32-545'), 'ReadAndExecute', 'Allow'))
        Test-AkariInternalAdminOnlyAcl -Acl $read | Should -BeTrue
        $read.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new([System.Security.Principal.SecurityIdentifier]::new('S-1-5-32-545'), 'Delete', 'Deny'))
        Test-AkariInternalAdminOnlyAcl -Acl $read | Should -BeTrue
    }

    It 'compiles in memory when elevated and the cache is not trusted or disabled' {
        Mock Test-AkariAdmin { $true }
        $ns = 'AkTest' + [guid]::NewGuid().ToString('N')
        $script:UntrustedDir = Join-Path $script:CacheRun 'naoconfiavel'
        Mock Get-AkariPath -ParameterFilter { $Name -eq 'Cache' } -MockWith { $script:UntrustedDir }
        Mock Test-AkariInternalTrustedCache { $false }
        $t = Add-AkariType -Name 'Untrusted' -TypeDefinition (Get-TestTypeSource -Namespace $ns) -TypeName "$ns.Probe"
        $t::Answer() | Should -Be 42
        Test-Path -LiteralPath $script:UntrustedDir | Should -BeFalse
        $ns2 = 'AkTest' + [guid]::NewGuid().ToString('N')
        Mock Get-AkariPath -ParameterFilter { $Name -eq 'Cache' } -MockWith { '' }
        (Add-AkariType -Name 'Disabled' -TypeDefinition (Get-TestTypeSource -Namespace $ns2) -TypeName "$ns2.Probe")::Answer() | Should -Be 42
        $ns3 = 'AkTest' + [guid]::NewGuid().ToString('N')
        Mock Get-AkariPath -ParameterFilter { $Name -eq 'Cache' } -MockWith { throw 'not initialized' }
        (Add-AkariType -Name 'NoPaths' -TypeDefinition (Get-TestTypeSource -Namespace $ns3) -TypeName "$ns3.Probe")::Answer() | Should -Be 42
        Should -Invoke Test-AkariInternalTrustedCache -Times 1
    }
}
Describe 'Akari.BindableItem' {
    BeforeAll {
        Mock Get-AkariPath -ParameterFilter { $Name -eq 'Cache' } -MockWith { Join-Path $script:CacheRun 'bicache' }
        Initialize-AkariNativeType
    }

    It 'is compiled by Initialize-AkariNativeType' {
        ('Akari.BindableItem' -as [type]) | Should -Not -BeNullOrEmpty
    }

    It 'creates a raw item with the initial values' {
        $item = ConvertTo-AkariBindableItem -Property ([ordered]@{ Id = 'x'; Nome = 'Nome X'; Selecionado = $false })
        $item.GetType().FullName | Should -Be 'Akari.BindableItem'
        $item['Id'] | Should -Be 'x'
        $item['Selecionado'] | Should -BeFalse
        $item['Nada'] | Should -BeNullOrEmpty
        $item.Has('Nome') | Should -BeTrue
        $item.Has('Nada') | Should -BeFalse
        ($item.Names -join ',') | Should -Be 'Id,Nome,Selecionado'
        $list = New-Object 'System.Collections.Generic.List[object]'
        $list.Add($item)
        $list[0].GetType().FullName | Should -Be 'Akari.BindableItem'
    }

    It 'raises PropertyChanged only when the value changes' {
        $item = ConvertTo-AkariBindableItem
        $script:Events = New-Object 'System.Collections.Generic.List[string]'
        $item.add_PropertyChanged({ param($s, $e) $script:Events.Add($e.PropertyName) })
        $item.Set('A', 1)
        $item['A'] = 1
        $item['A'] = 2
        ($script:Events -join ',') | Should -Be 'Item[],A,Item[],A'
        $item.Set('Vazio', $null)
        $item.Has('Vazio') | Should -BeTrue
        $script:Events.Count | Should -Be 4
    }

    It 'unwraps PSObject values but keeps PSCustomObject' {
        $item = ConvertTo-AkariBindableItem
        $wrapped = New-Object System.Text.StringBuilder
        $item.Set('Sb', $wrapped)
        $item.Set('Obj', [pscustomobject]@{ A = 1 })
        $probe = Add-AkariType -Name 'PsoProbe' -TypeDefinition 'namespace AkProbe { public static class Pso { public static bool Is(object i, string n) { return i.GetType().GetProperty("Item").GetValue(i, new object[] { n }) is System.Management.Automation.PSObject; } } }' -TypeName 'AkProbe.Pso' -ReferencedAssemblies @([psobject].Assembly.Location) -CacheRoot (Join-Path $script:CacheRun 'probecache')
        $probe::Is($item, 'Sb') | Should -BeFalse
        $probe::Is($item, 'Obj') | Should -BeTrue
        $item['Obj'].A | Should -Be 1
    }

    It 'rejects a null name' {
        $item = ConvertTo-AkariBindableItem
        { $item.Set([NullString]::Value, 1) } | Should -Throw
    }
}

Describe 'Move-AkariItemToRecycleBin' {
    BeforeEach {
        Initialize-TestCore
        $script:Item = Join-Path $TestDrive ('rb_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        [void][System.IO.Directory]::CreateDirectory($script:Item)
        [System.IO.File]::WriteAllText((Join-Path $script:Item 'session.json'), '{}')
        Mock Invoke-AkariInternalShellRecycle { [pscustomobject]@{ Codigo = 0; Abortado = $false } }
    }

    It 'the native type sends FO_DELETE with ALLOWUNDO, NOCONFIRMATION, WANTNUKEWARNING and SILENT' {
        $t = Add-AkariType -Name 'AkariShellFileOperation' -TypeDefinition (Get-AkariInternalShellFileOperationSource) -TypeName 'Akari.ShellFileOperation' -CacheRoot (Join-Path $script:CacheRun 'shellop')
        $t::FO_DELETE | Should -Be 3
        [int]$t::RecycleFlags | Should -Be (0x0040 -bor 0x0010 -bor 0x4000 -bor 0x0004)
        (Get-AkariInternalShellFileOperationSource) | Should -Match 'path \+ "\\0\\0"'
    }

    It 'ok when Windows moved the item (mocked)' {
        Mock Invoke-AkariInternalShellRecycle { [System.IO.Directory]::Delete($Path, $true); [pscustomobject]@{ Codigo = 0; Abortado = $false } }
        $r = Move-AkariItemToRecycleBin -Path ($script:Item + '\') -Confirm:$false
        $r.Status | Should -Be 'ok'
        Should -Invoke Invoke-AkariInternalShellRecycle -Times 1 -Exactly -ParameterFilter { $Path -eq $script:Item }
    }

    It 'cancelado when the user refused the permanent delete warning; nothing is deleted' {
        Mock Invoke-AkariInternalShellRecycle { [pscustomobject]@{ Codigo = 1223; Abortado = $true } }
        (Move-AkariItemToRecycleBin -Path $script:Item -Confirm:$false).Status | Should -Be 'cancelado'
        [System.IO.Directory]::Exists($script:Item) | Should -BeTrue
        Mock Invoke-AkariInternalShellRecycle { [pscustomobject]@{ Codigo = 0; Abortado = $true } }
        (Move-AkariItemToRecycleBin -Path $script:Item -Confirm:$false).Status | Should -Be 'cancelado'
    }

    It 'erro with the code, or when the item is still there' {
        Mock Invoke-AkariInternalShellRecycle { [pscustomobject]@{ Codigo = 0x78; Abortado = $false } }
        $r = Move-AkariItemToRecycleBin -Path $script:Item -Confirm:$false
        $r.Status | Should -Be 'erro'
        $r.Codigo | Should -Be 0x78
        $r.Erro | Should -Be 'SHFileOperation 0x78'
        Mock Invoke-AkariInternalShellRecycle { [pscustomobject]@{ Codigo = 0; Abortado = $false } }
        (Move-AkariItemToRecycleBin -Path $script:Item -Confirm:$false).Status | Should -Be 'erro'
        Mock Invoke-AkariInternalShellRecycle { throw 'boom' }
        (Move-AkariItemToRecycleBin -Path $script:Item -Confirm:$false).Erro | Should -Be 'boom'
    }

    It 'refuses <Case> without calling Windows' -ForEach @(
        @{ Case = 'a wildcard'; Rel = '*' }
        @{ Case = 'a relative path'; Rel = 'relativo' }
        @{ Case = 'a missing item'; Rel = 'nao-existe' }
        @{ Case = 'a drive root'; Rel = 'raiz' }
    ) {
        switch ($Rel) {
            '*' { $p = Join-Path $TestDrive '*' }
            'relativo' { $p = 'pasta\sub' }
            'nao-existe' { $p = Join-Path $TestDrive 'nao-existe' }
            'raiz' { $p = [System.IO.Path]::GetPathRoot($TestDrive) }
        }
        (Move-AkariItemToRecycleBin -Path $p -Confirm:$false).Status | Should -Be 'erro'
        Should -Invoke Invoke-AkariInternalShellRecycle -Times 0 -Exactly
    }

    It 'in -DryRun and with -WhatIf nothing moves' {
        (Move-AkariItemToRecycleBin -Path $script:Item -WhatIf).Status | Should -Be 'simulado'
        Initialize-TestCore -DryRun
        (Move-AkariItemToRecycleBin -Path $script:Item -Confirm:$false).Status | Should -Be 'simulado'
        Should -Invoke Invoke-AkariInternalShellRecycle -Times 0 -Exactly
        [System.IO.Directory]::Exists($script:Item) | Should -BeTrue
    }

    # Real call, opt-in only: it puts this TestDrive folder in the Recycle Bin of the machine.
    It 'really moves a TestDrive folder to the Recycle Bin (AKARI_TEST_RECYCLE=1)' -Skip:($env:AKARI_TEST_RECYCLE -ne '1') {
        $real = Join-Path $TestDrive ('akari-rb-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        [void][System.IO.Directory]::CreateDirectory($real)
        [System.IO.File]::WriteAllText((Join-Path $real 'a.txt'), 'x')
        $real.StartsWith([string]$TestDrive, [System.StringComparison]::OrdinalIgnoreCase) | Should -BeTrue
        # The BeforeEach mock is replaced by the real native call (same code as the internal function)
        Mock Invoke-AkariInternalShellRecycle { $t = Add-AkariType -Name 'AkariShellFileOperation' -TypeDefinition (Get-AkariInternalShellFileOperationSource) -TypeName 'Akari.ShellFileOperation' -CacheRoot (Join-Path $script:CacheRun 'shellop'); $a = $false; $c = [int]$t::Recycle($Path, [ref]$a); [pscustomobject]@{ Codigo = $c; Abortado = $a } }
        $r = Move-AkariItemToRecycleBin -Path $real -Confirm:$false
        $r.Status | Should -Be 'ok'
        [System.IO.Directory]::Exists($real) | Should -BeFalse
    }
}
