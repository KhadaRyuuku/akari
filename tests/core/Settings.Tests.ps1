#Requires -Version 5.1
# Pester 5 - src/core/Settings.ps1 (ARCHITECTURE 5, 13.2, 19, 22.1, 22.3)

BeforeAll {
    . (Join-Path $PSScriptRoot '_CoreTestHelper.ps1')
    Register-TestSafetyMock
}

Describe 'Paths' {
    BeforeEach {
        $script:SavedEnv = $env:AKARI_DATA_ROOT
        $env:AKARI_DATA_ROOT = $null
    }
    AfterEach { $env:AKARI_DATA_ROOT = $script:SavedEnv }

    It 'uses -DataRoot and creates the data folders' {
        Mock Test-AkariAdmin { $false }
        Remove-Variable -Name AkariRuntimeState -Scope Script -ErrorAction SilentlyContinue
        $data = Join-Path $TestDrive 'd1'
        Initialize-AkariPath -AppRoot (Join-Path $TestDrive 'app1') -DataRoot $data
        Test-Path -LiteralPath $data | Should -BeFalse
        Initialize-AkariRuntime -NoElevate
        Get-AkariPath -Name DataRoot | Should -Be $data
        Get-AkariPath -Name Settings | Should -Be (Join-Path $data 'settings.json')
        Get-AkariPath -Name Config | Should -Be (Join-Path $TestDrive 'app1\config')
        Get-AkariPath -Name Schema | Should -Be (Join-Path $TestDrive 'app1\config\schema')
        foreach ($n in 'Backups', 'Estado', 'Logs', 'App', 'Tools') { Test-Path -LiteralPath (Get-AkariPath -Name $n) | Should -BeTrue }
        $script:AkariPathState.Table.Cache | Should -Be (Join-Path $env:LOCALAPPDATA 'Akari\cache')
    }

    It 'falls back to $env:AKARI_DATA_ROOT, then to ProgramData' {
        $env:AKARI_DATA_ROOT = Join-Path $TestDrive 'fromenv'
        Initialize-AkariPath -AppRoot $TestDrive -NoCreate
        Get-AkariPath -Name DataRoot | Should -Be (Join-Path $TestDrive 'fromenv')
        Test-Path -LiteralPath (Join-Path $TestDrive 'fromenv') | Should -BeFalse
        $env:AKARI_DATA_ROOT = $null
        Initialize-AkariPath -AppRoot $TestDrive -NoCreate
        Get-AkariPath -Name DataRoot | Should -Be (Join-Path $env:ProgramData 'Akari')
    }

    It 'ignores the override when elevated without -DryRun/-NoElevate and locks the default folder' {
        Mock Test-AkariAdmin { $true }
        Mock Protect-AkariInternalDataRoot { $true }
        Mock Add-AkariInternalPendingLog { }
        Initialize-AkariPath -AppRoot $TestDrive -DataRoot (Join-Path $TestDrive 'ignored') -NoCreate
        Get-AkariPath -Name DataRoot | Should -Be (Join-Path $TestDrive 'ignored')
        $script:AkariPathState.Table.Cache | Should -Be ''
        Initialize-AkariRuntime
        Get-AkariPath -Name DataRoot | Should -Be (Join-Path $env:ProgramData 'Akari')
        $script:AkariPathState.Table.Cache | Should -Be (Join-Path $env:ProgramData 'Akari\cache')
        Should -Invoke Add-AkariInternalPendingLog -Times 1 -ParameterFilter { $Key -eq 'log.msg.dataRoot.ignorado' }
        Should -Invoke Protect-AkariInternalDataRoot -Times 0
        Initialize-AkariRuntime -NoElevate
        Get-AkariPath -Name DataRoot | Should -Be (Join-Path $TestDrive 'ignored')
        $script:AkariPathState.Table.Cache | Should -Be ''
    }

    It 'elevated, the default folder sent to a worker is not an override: no AVISO' {
        Mock Test-AkariAdmin { $true }
        Mock Protect-AkariInternalDataRoot { $true }
        Mock Add-AkariInternalPendingLog { }
        try {
            Initialize-AkariPath -AppRoot $TestDrive -DataRoot ((Join-Path $env:ProgramData 'akari') + '\') -NoCreate
            Initialize-AkariRuntime
            Get-AkariPath -Name DataRoot | Should -Be (Join-Path $env:ProgramData 'Akari')
            Should -Invoke Add-AkariInternalPendingLog -Times 0
        } finally { Initialize-AkariRuntime -NoElevate }
    }

    It 'locks the default data folder only when elevated, not DryRun and allowed to create' {
        Mock Test-AkariAdmin { $true }
        Mock Protect-AkariInternalDataRoot { $true }
        Mock Add-AkariInternalPendingLog { }
        Remove-Variable -Name AkariRuntimeState -Scope Script -ErrorAction SilentlyContinue
        $fakeProgramData = Join-Path $TestDrive 'pd'
        $saved = $env:ProgramData
        try {
            $env:ProgramData = $fakeProgramData
            Initialize-AkariPath -AppRoot $TestDrive
            Should -Invoke Protect-AkariInternalDataRoot -Times 0
            Initialize-AkariRuntime
            Should -Invoke Protect-AkariInternalDataRoot -Times 1 -ParameterFilter { $Path -eq (Join-Path $fakeProgramData 'Akari') }
            $script:AkariPathState.Table.Cache | Should -Be (Join-Path $fakeProgramData 'Akari\cache')
            Test-Path -LiteralPath (Join-Path $fakeProgramData 'Akari\cache') | Should -BeFalse
            Initialize-AkariRuntime -DryRun
            Should -Invoke Protect-AkariInternalDataRoot -Times 1
        } finally {
            $env:ProgramData = $saved
            Initialize-AkariRuntime -NoElevate
        }
    }

    It 'builds a restricted ACL (Set-Acl mocked) and reports failures as pending AVISO' {
        Mock Set-Acl { }
        $dir = Join-Path $TestDrive 'acl'
        [void](New-Item -ItemType Directory -Path $dir)
        Protect-AkariInternalDataRoot -Path $dir | Should -BeTrue
        Should -Invoke Set-Acl -Times 1 -ParameterFilter { $AclObject.AreAccessRulesProtected -and @($AclObject.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier])).Count -eq 3 }
        Mock Set-Acl { throw 'denied' }
        [void](Get-AkariInternalPendingLog)
        Protect-AkariInternalDataRoot -Path $dir | Should -BeFalse
        @(Get-AkariInternalPendingLog).Key | Should -Be 'log.msg.dataRoot.acl'
    }

    It 'throws when not initialized' {
        Remove-Variable -Name AkariPathState -Scope Script -ErrorAction SilentlyContinue
        { Get-AkariPath -Name DataRoot } | Should -Throw '*not initialized*'
    }
}

Describe 'Runtime and dry-run gate' {
    BeforeAll { Initialize-TestCore }

    It 'reports the flags' {
        Initialize-AkariRuntime -DryRun -NoElevate
        $r = Get-AkariRuntime
        $r.DryRun | Should -BeTrue
        $r.NoElevate | Should -BeTrue
        $r.Admin | Should -BeOfType [bool]
        Initialize-AkariRuntime -NoElevate
        (Get-AkariRuntime).DryRun | Should -BeFalse
    }

    It 'has defaults before Initialize-AkariRuntime' {
        $saved = Get-AkariInternalScriptValue -Name AkariRuntimeState
        Remove-Variable -Name AkariRuntimeState -Scope Script
        (Get-AkariRuntime).DryRun | Should -BeFalse
        $script:AkariRuntimeState = $saved
    }

    It 'Test-AkariAdmin returns a bool' {
        Test-AkariAdmin | Should -BeOfType [bool]
    }

    It 'Test-AkariShouldChange returns false in DryRun without logging (22.9)' {
        Initialize-AkariRuntime -DryRun -NoElevate
        $before = @(Get-TestLogLine).Count
        Test-AkariShouldChange -Target 'x' -Action 'acao simulada' | Should -BeFalse
        @(Get-TestLogLine).Count | Should -Be $before
        Initialize-AkariRuntime -NoElevate
        Test-AkariShouldChange -Target 'x' -Action 'real' | Should -BeTrue
        Test-AkariShouldChange -Target 'x' -Action 'real' -WhatIf | Should -BeFalse
    }

    It 'Get-AkariAppInfo has the fixed values' {
        $i = Get-AkariAppInfo
        $i.Versao | Should -Be '5.0.0'
        $i.ReleasesApi | Should -Be 'https://api.github.com/repos/KhadaRyuuku/akari/releases/latest'
        $i.RepoUrl | Should -Be 'https://github.com/KhadaRyuuku/akari'
        $i.DiscordUrl | Should -Be 'https://discord.gg/swhW4H7npy'
        $i.AppInstallerStoreUri | Should -Match 'ProductId=9NBLGGH4NNS1'
    }
}

Describe 'JSON' {
    BeforeAll { Initialize-TestCore }

    It 'writes UTF-8 without BOM atomically and reads it back' {
        $p = Join-Path $TestDrive 'j\a.json'
        Write-AkariJson -Path $p -InputObject ([pscustomobject]@{ nome = ('Caf' + [char]0xE9); lista = @(1) })
        $bytes = [System.IO.File]::ReadAllBytes($p)
        $bytes[0] | Should -Not -Be 0xEF
        Test-Path -LiteralPath ($p + '.tmp') | Should -BeFalse
        $o = Read-AkariJson -Path $p
        $o.nome | Should -Be ('Caf' + [char]0xE9)
        @($o.lista).Count | Should -Be 1
        Write-AkariJson -Path $p -InputObject @(1, 2, 3)
        @(Read-AkariJson -Path $p).Count | Should -Be 3
    }

    It 'does not write with -WhatIf' {
        $p = Join-Path $TestDrive 'j\whatif.json'
        Write-AkariJson -Path $p -InputObject @{ a = 1 } -WhatIf
        Test-Path -LiteralPath $p | Should -BeFalse
    }

    It 'throws with the path for invalid and empty files' {
        $p = Join-Path $TestDrive 'j\bad.json'
        Write-TestFile -Path $p -Text '{ nope'
        { Read-AkariJson -Path $p } | Should -Throw "*$p*"
        Write-TestFile -Path $p -Text '  '
        { Read-AkariJson -Path $p } | Should -Throw '*empty*'
    }

    It 'reads files with BOM' {
        $p = Join-Path $TestDrive 'j\bom.json'
        Write-TestFile -Path $p -Text '{"a":1}' -Bom
        (Read-AkariJson -Path $p).a | Should -Be 1
    }
}

Describe 'Settings' {
    BeforeEach { Initialize-TestCore }

    It 'returns the defaults without settings.json' {
        $s = Get-AkariSetting
        $s.idioma | Should -Be 'pt-BR'
        $s.vidro | Should -Be 60
        $s.backupRegistro | Should -BeTrue
        $s.sidebarRecolhida | Should -BeFalse
        $feitos = Get-AkariSetting -Name 'gpu.amdGuiaFeitos'
        $feitos.Count | Should -Be 0
        Get-AkariSetting -Name 'janela' | Should -BeNullOrEmpty
        Get-AkariSetting -Name 'naoExiste' | Should -BeNullOrEmpty
        Get-AkariSetting -Name 'gpu.naoExiste' | Should -BeNullOrEmpty
        (Get-AkariDefaultSetting).tema | Should -Be 'escuro'
    }

    It 'merges valid values from disk and ignores invalid ones' {
        Write-TestJson -Path (Get-AkariPath -Name Settings) -Object ([ordered]@{
                versao = 1; idioma = 'en'; vidro = 250; logRolarAuto = $false; pontoRestauracao = 'sim'
                janela = @{ largura = 1200; altura = 800; maximizada = $true }
                gpu = @{ amdGuiaFeitos = @('a', 'b', 'a', 3); nvidiaPerfilAtivo = @{ id = 'perfil-x'; data = '2026-12-15T10:00:00-03:00' } }
            })
        $s = Get-AkariSetting
        $s.idioma | Should -Be 'en'
        $s.vidro | Should -Be 60
        $s.logRolarAuto | Should -BeFalse
        $s.pontoRestauracao | Should -BeTrue
        $s.janela.largura | Should -Be 1200
        $s.janela.maximizada | Should -BeTrue
        $feitos = Get-AkariSetting -Name 'gpu.amdGuiaFeitos'
        ($feitos -join ',') | Should -Be 'a,b'
        (Get-AkariSetting -Name 'gpu.nvidiaPerfilAtivo').id | Should -Be 'perfil-x'
    }

    It 'falls back to the defaults with an AVISO when settings.json is unreadable' {
        Write-TestFile -Path (Get-AkariPath -Name Settings) -Text '{ broken'
        (Get-AkariSetting).vidro | Should -Be 60
        @(Get-TestLogLine | Where-Object { $_ -match '^\S+ AVISO .*settings\.json' }).Count | Should -Be 1
    }

    It 'Set-AkariSetting saves a schema-valid file, also with dotted names' {
        Set-AkariSetting -Name 'vidro' -Value 35
        Set-AkariSetting -Name 'gpu.amdGuiaFeitos' -Value @('x')
        Set-AkariSetting -Name 'gpu.nvidiaPerfilAtivo' -Value @{ id = 'p1'; data = [datetime]'2026-12-15T10:00:00' }
        Set-AkariSetting -Name 'janela' -Value @{ largura = 1100; altura = 700; maximizada = $false }
        $file = Get-AkariPath -Name Settings
        $o = Read-AkariJson -Path $file
        $o.vidro | Should -Be 35
        $o.gpu.nvidiaPerfilAtivo.id | Should -Be 'p1'
        Get-TestSchemaError -File $file -Schema 'settings.schema.json' | Should -BeNullOrEmpty
        Remove-Variable -Name AkariSettingCache -Scope Script
        Get-AkariSetting -Name 'vidro' | Should -Be 35
        $feitos = Get-AkariSetting -Name 'gpu.amdGuiaFeitos'
        ($feitos -join ',') | Should -Be 'x'
    }

    It 'keeps the file name of a .nip imported from the PC across a reload, and drops unsafe names' {
        Set-AkariSetting -Name 'gpu.nvidiaPerfilAtivo' -Value @{ Id = 'arquivo'; Nome = 'meu perfil.nip'; Data = '2026-12-16T10:00:00-03:00' }
        $file = Get-AkariPath -Name Settings
        Get-TestSchemaError -File $file -Schema 'settings.schema.json' | Should -BeNullOrEmpty
        Remove-Variable -Name AkariSettingCache -Scope Script
        $ativo = Get-AkariSetting -Name 'gpu.nvidiaPerfilAtivo'
        $ativo.id | Should -Be 'arquivo'
        $ativo.nome | Should -Be 'meu perfil.nip'
        Set-AkariSetting -Name 'gpu.nvidiaPerfilAtivo' -Value @{ id = 'arquivo'; nome = 'C:\x\y.nip'; data = '2026-12-16T10:00:00-03:00' }
        Remove-Variable -Name AkariSettingCache -Scope Script
        $ativo = Get-AkariSetting -Name 'gpu.nvidiaPerfilAtivo'
        $ativo.id | Should -Be 'arquivo'
        @($ativo.psobject.Properties.Name) | Should -Not -Contain 'nome'
        Get-TestSchemaError -File $file -Schema 'settings.schema.json' | Should -BeNullOrEmpty
    }

    It 'keeps gpu.nvidiaPerfilAtivo in the schema shape in memory too, equal to the file' {
        Set-AkariSetting -Name 'gpu.nvidiaPerfilAtivo' -Value @{ Id = 'arquivo'; Nome = 'C:\x\y.nip'; Data = [datetime]'2026-12-16T10:00:00'; Extra = 1 }
        $mem = Get-AkariSetting -Name 'gpu.nvidiaPerfilAtivo'
        @($mem.psobject.Properties.Name) | Should -Be @('id', 'data')
        $mem.data | Should -BeOfType ([string])
        Remove-Variable -Name AkariSettingCache -Scope Script
        $disk = Get-AkariSetting -Name 'gpu.nvidiaPerfilAtivo'
        ($disk | ConvertTo-Json -Compress) | Should -Be ($mem | ConvertTo-Json -Compress)
        Set-AkariSetting -Name 'gpu.nvidiaPerfilAtivo' -Value @{ Id = 'arquivo'; Nome = 'meu.nip'; Data = '2026-12-16T10:00:00-03:00' }
        @((Get-AkariSetting -Name 'gpu.nvidiaPerfilAtivo').psobject.Properties.Name) | Should -Be @('id', 'data', 'nome')
        Set-AkariSetting -Name 'gpu.nvidiaPerfilAtivo' -Value @{ Id = 3 }
        Get-AkariSetting -Name 'gpu.nvidiaPerfilAtivo' | Should -BeNullOrEmpty
    }

    It 'creates intermediate objects for new dotted names and omits nulls' {
        Set-AkariSetting -Name 'gpu.nvidiaPerfilAtivo' -Value $null
        Set-AkariSetting -Name 'novo.filho' -Value 1
        (Get-AkariSetting).novo.filho | Should -Be 1
        $text = [System.IO.File]::ReadAllText((Get-AkariPath -Name Settings))
        $text | Should -Not -Match 'nvidiaPerfilAtivo'
        $text | Should -Not -Match 'janela'
    }

    It 'Save-AkariSetting -WhatIf does not write' {
        Save-AkariSetting -Settings (Get-AkariDefaultSetting) -WhatIf
        Test-Path -LiteralPath (Get-AkariPath -Name Settings) | Should -BeFalse
        Set-AkariSetting -Name vidro -Value 1 -WhatIf
        (Get-AkariSetting).vidro | Should -Be 60
    }
}
