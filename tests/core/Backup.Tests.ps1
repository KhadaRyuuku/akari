#Requires -Version 5.1
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Test bodies and fakes keep the contract signatures (param($Job, $Arguments), OnDone/OnProgress, event handlers) without using every parameter.')]
param()
# Pester 5 - src/core/Backup.ps1 (ARCHITECTURE 10, 13.6, 19.2, 22.9)
# Restore points, protection and services are always mocked; registry only in HKCU:\Software\AkariTest.

BeforeAll {
    . (Join-Path $PSScriptRoot '_CoreTestHelper.ps1')
    Register-TestSafetyMock

    function ConvertTo-TestObject {
        param([Parameter(Mandatory)][object]$Value)
        ConvertTo-Json -InputObject $Value -Depth 12 | ConvertFrom-Json
    }

    function Clear-TestData {
        Get-ChildItem -LiteralPath (Get-AkariPath -Name Backups) -Directory | Remove-Item -Recurse -Force
        $h = Get-AkariPath -Name History
        if (Test-Path -LiteralPath $h) { Remove-Item -LiteralPath $h }
        Remove-Variable -Name AkariSessionCache -Scope Script -ErrorAction SilentlyContinue
    }

    $script:Akari = 'Akari ' + [char]0xB7 + ' '
}

AfterAll { Remove-TestKey }

Describe 'System protection and restore points' {
    BeforeAll { Initialize-TestCore }

    It 'reads protection from SPP\Clients and the shadow storage' {
        Mock Get-AkariRegistryValue -ParameterFilter { $Path -like '*SPP\Clients' } -MockWith { [pscustomobject]@{ Existe = $true; ChaveExiste = $true; Tipo = 'MultiString'; Valor = @('\\?\Volume{1}\:(C%3A)') } }
        Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Volume' } -MockWith { [pscustomobject]@{ DeviceID = '\\?\Volume{1}\'; Capacity = 100GB } }
        Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_ShadowStorage' } -MockWith { [pscustomobject]@{ Volume = [pscustomobject]@{ DeviceID = '\\?\Volume{1}\' }; UsedSpace = 2GB; MaxSpace = 10GB } }
        $p = Get-AkariSystemProtection -Drive 'C:'
        $p.Drive | Should -Be 'C:'
        $p.Habilitada | Should -BeTrue
        $p.UsadoGB | Should -Be 2
        $p.MaximoGB | Should -Be 10
        $p.Percentual | Should -Be 20
        (Get-AkariSystemProtection -Drive 'D:\').Habilitada | Should -BeFalse
    }

    It 'returns unknown values when the reads fail' {
        Mock Get-AkariRegistryValue -ParameterFilter { $Path -like '*SPP\Clients' } -MockWith { throw 'negado' }
        Mock Get-CimInstance { throw 'wmi' }
        $p = Get-AkariSystemProtection
        $p.Habilitada | Should -BeNullOrEmpty
        $p.MaximoGB | Should -BeNullOrEmpty
    }

    It 'enables protection (mocked) and simulates in -DryRun' {
        Enable-AkariSystemProtection -Drive 'C:' | Should -BeTrue
        Should -Invoke Enable-ComputerRestore -Times 1 -ParameterFilter { $Drive -eq 'C:\' }
        Mock Enable-ComputerRestore { throw 'falhou' }
        Enable-AkariSystemProtection | Should -BeFalse
        Initialize-AkariRuntime -DryRun -NoElevate
        try {
            Enable-AkariSystemProtection | Should -BeTrue
            @(Get-TestLogLine | Where-Object { $_ -match '\[simulacao\] Prote..o do sistema ativada' }).Count | Should -Be 1
        } finally { Initialize-AkariRuntime -NoElevate }
    }

    It 'lists restore points and recognizes the ones created by Akari' {
        Mock Get-ComputerRestorePoint { @(
                [pscustomobject]@{ SequenceNumber = 7; Description = ($script:Akari + 'ponto manual'); CreationTime = '20261215104200.000000-000' }
                [pscustomobject]@{ SequenceNumber = 3; Description = 'Windows Update'; CreationTime = 'invalido' }
            ) }
        $r = @(Get-AkariRestorePoint)
        ($r | ForEach-Object { $_.Sequencia }) -join ',' | Should -Be '3,7'
        $r[1].CriadoPeloAkari | Should -BeTrue
        $r[0].CriadoPeloAkari | Should -BeFalse
        $r[1].Data | Should -BeOfType [datetime]
        $r[0].Data | Should -BeNullOrEmpty
        Mock Get-ComputerRestorePoint { throw 'acesso negado' }
        @(Get-AkariRestorePoint).Count | Should -Be 0
    }

    It 'removes a restore point through SRRemoveRestorePoint (mocked)' {
        Remove-AkariRestorePoint -Sequencia 7 | Should -BeTrue
        Should -Invoke Invoke-AkariInternalSrRemove -Times 1 -ParameterFilter { $Sequencia -eq 7 }
        Mock Invoke-AkariInternalSrRemove { 5 }
        Remove-AkariRestorePoint -Sequencia 7 | Should -BeFalse
        Initialize-AkariRuntime -DryRun -NoElevate
        try { Remove-AkariRestorePoint -Sequencia 7 | Should -BeTrue } finally { Initialize-AkariRuntime -NoElevate }
        Should -Invoke Invoke-AkariInternalSrRemove -Times 2
    }
}

Describe 'New-AkariRestorePoint (protocol 10.1, all mocked)' {
    BeforeAll { Initialize-TestCore }
    BeforeEach {
        $script:Points = @([pscustomobject]@{ SequenceNumber = 1; Description = 'antigo'; CreationTime = '20261201000000.000000-000' })
        $script:Freq = @{ Existe = $true; Valor = [uint32]1440 }
        $script:Writes = New-Object 'System.Collections.Generic.List[string]'
        Mock Get-ComputerRestorePoint { $script:Points }
        Mock Checkpoint-Computer { $script:Points += [pscustomobject]@{ SequenceNumber = 2; Description = $Description; CreationTime = '20261215104200.000000-000' } }
        Mock Get-AkariSystemProtection { [pscustomobject]@{ Drive = 'C:'; Habilitada = $true; UsadoGB = 1; MaximoGB = 10; Percentual = 10 } }
        Mock Get-AkariRegistryValue -ParameterFilter { $Path -like '*Policies*SystemRestore' } -MockWith { [pscustomobject]@{ Existe = $false; ChaveExiste = $false; Tipo = $null; Valor = $null } }
        Mock Get-AkariRegistryValue -ParameterFilter { $Name -eq 'SystemRestorePointCreationFrequency' } -MockWith {
            if ($script:Freq.Existe) { [pscustomobject]@{ Existe = $true; ChaveExiste = $true; Tipo = 'DWord'; Valor = $script:Freq.Valor } }
            else { [pscustomobject]@{ Existe = $false; ChaveExiste = $true; Tipo = $null; Valor = $null } }
        }
        Mock Set-AkariRegistryValue -ParameterFilter { $Name -eq 'SystemRestorePointCreationFrequency' } -MockWith { $script:Writes.Add('set ' + $Value); [pscustomobject]@{ Ok = $true; Lido = $Value; Simulado = $false } }
        Mock Remove-AkariRegistryValue -ParameterFilter { $Name -eq 'SystemRestorePointCreationFrequency' } -MockWith { $script:Writes.Add('remove'); $true }
    }

    It 'creates a new point with the frequency at 0 only during the creation' {
        $r = New-AkariRestorePoint -Description ($script:Akari + 'teste')
        $r.Ok | Should -BeTrue
        $r.Sequencia | Should -Be 2
        $r.JaExistiam | Should -BeTrue
        ($script:Writes -join '|') | Should -Be 'set 0|set 1440'
        Should -Invoke Checkpoint-Computer -Times 1 -ParameterFilter { $RestorePointType -eq 'MODIFY_SETTINGS' }
        @(Get-TestLogLine | Where-Object { $_ -match 'OK    Ponto de restaura..o criado \(seq\. 2\)' }).Count | Should -Be 1
    }

    It 'removes the frequency afterwards when it did not exist, even if the creation throws' {
        $script:Freq.Existe = $false
        Mock Checkpoint-Computer { throw 'VSS parado' }
        $r = New-AkariRestorePoint -Description 'x'
        $r.Ok | Should -BeFalse
        $r.JaExistiam | Should -BeTrue
        $r.Erro | Should -Be 'VSS parado'
        ($script:Writes -join '|') | Should -Be 'set 0|remove'
    }

    It 'reports failure when no point exists at all' {
        $script:Points = @()
        Mock Checkpoint-Computer { }
        $r = New-AkariRestorePoint -Description 'x'
        $r.Ok | Should -BeFalse
        $r.JaExistiam | Should -BeFalse
        @(Get-TestLogLine | Where-Object { $_ -match 'ERRO  N.o deu pra criar o ponto' }).Count | Should -Be 1
    }

    It 'turns protection on when it is off' {
        Mock Get-AkariSystemProtection { [pscustomobject]@{ Drive = 'C:'; Habilitada = $false; UsadoGB = $null; MaximoGB = $null; Percentual = $null } }
        [void](New-AkariRestorePoint -Description 'x')
        Should -Invoke Enable-ComputerRestore -Times 1
    }

    It 'does not touch a blocking policy' {
        Mock Get-AkariRegistryValue -ParameterFilter { $Path -like '*Policies*SystemRestore' -and $Name -eq 'DisableSR' } -MockWith { [pscustomobject]@{ Existe = $true; ChaveExiste = $true; Tipo = 'DWord'; Valor = [uint32]1 } }
        $r = New-AkariRestorePoint -Description 'x'
        $r.BloqueadoPorPolitica | Should -BeTrue
        $r.Ok | Should -BeFalse
        Should -Invoke Checkpoint-Computer -Times 0
        $script:Writes.Count | Should -Be 0
    }

    It 'only simulates in -DryRun and -WhatIf' {
        Initialize-AkariRuntime -DryRun -NoElevate
        try {
            $r = New-AkariRestorePoint -Description 'x'
            $r.Simulado | Should -BeTrue
        } finally { Initialize-AkariRuntime -NoElevate }
        (New-AkariRestorePoint -Description 'x' -WhatIf).Simulado | Should -BeTrue
        Should -Invoke Checkpoint-Computer -Times 0
        $script:Writes.Count | Should -Be 0
    }
}

Describe 'Backup sessions' {
    BeforeAll { Initialize-TestCore }
    BeforeEach {
        Clear-TestData
        Reset-TestKey
        New-ItemProperty -LiteralPath $script:TestKey -Name 'A' -Value 5 -PropertyType DWord | Out-Null
        New-ItemProperty -LiteralPath $script:TestKey -Name 'M' -Value @('x', 'y') -PropertyType MultiString | Out-Null
    }

    It 'records values once, exports keys and writes a schema-valid session' {
        $s = New-AkariBackupSession -Tipo aplicacao -Preset seguro -Origem painel
        $s.Pasta | Should -BeNullOrEmpty
        Add-AkariBackupRegistryValue -Session $s -TweakId 'tw-a' -TipoTweak registry -Path $script:TestKey -Name 'A'
        Add-AkariBackupRegistryValue -Session $s -TweakId 'tw-a' -TipoTweak registry -Path 'HKEY_CURRENT_USER\Software\AkariTest' -Name 'A'
        Add-AkariBackupRegistryValue -Session $s -TweakId 'tw-a' -TipoTweak registry -Path $script:TestKey -Name 'M'
        Add-AkariBackupRegistryValue -Session $s -TweakId 'tw-a' -TipoTweak registry -Path ($script:TestKey + '\Nada') -Name 'X'
        Mock Get-Service { [pscustomobject]@{ Name = 'Fax'; StartType = 'Manual'; Status = 'Running' } }
        Add-AkariBackupService -Session $s -TweakId 'tw-s' -TipoTweak service -Name 'Fax'
        Add-AkariBackupService -Session $s -TweakId 'tw-s' -TipoTweak service -Name 'Fax'
        Add-AkariBackupOption -Session $s -TweakId 'tw-o' -OpcaoAnterior 'nenhuma'
        $s.Itens.Count | Should -Be 3
        $s.Itens[0].registry.Count | Should -Be 3
        Export-AkariRegistryKey -Session $s -Key $script:TestKey | Should -Be '001.reg'
        Export-AkariRegistryKey -Session $s -Key 'HKCU\Software\AkariTest' | Should -BeNullOrEmpty
        Export-AkariRegistryKey -Session $s -Key ($script:TestKey + '\NaoExiste') | Should -BeNullOrEmpty
        $id = Save-AkariBackupSession -Session $s -HistoryId '20261215-104200' -RestorePoint ([pscustomobject]@{ Sequencia = 9; Descricao = 'p' })
        $id | Should -Be $s.Id
        $file = Join-Path (Get-AkariPath -Name Backups) "$id\session.json"
        Get-TestSchemaError -File $file -Schema 'backup-session.schema.json' | Should -BeNullOrEmpty
        Test-Path -LiteralPath (Join-Path (Get-AkariPath -Name Backups) "$id\001.reg") | Should -BeTrue
        $full = Get-AkariBackupSession -Id $id
        $full.historicoId | Should -Be '20261215-104200'
        $full.pontoRestauracao.sequencia | Should -Be 9
        $full.itens[0].acao | Should -Be 'aplicar'
        ($full.itens[0].registry[1].value -join ',') | Should -Be 'x,y'
        $full.itens[0].registry[2].chaveExistia | Should -BeFalse
        $full.itens[1].servicos[0].rodando | Should -BeTrue
        $full.itens[2].opcaoAnterior | Should -Be 'nenhuma'
    }

    It 'names folders yyyy-MM-dd_HHmm, then _HHmmss, then -2' {
        $ids = foreach ($i in 1..3) {
            $s = New-AkariBackupSession -Tipo aplicacao
            $s.Data = [datetime]'2026-12-15T10:42:30'
            Add-AkariBackupRegistryValue -Session $s -TweakId 'tw' -TipoTweak registry -Path $script:TestKey -Name 'A'
            Save-AkariBackupSession -Session $s
        }
        ($ids -join ',') | Should -Be '2026-12-15_1042,2026-12-15_104230,2026-12-15_104230-2'
        @(Get-ChildItem -LiteralPath (Get-AkariPath -Name Backups) -Directory -Force | Where-Object { $_.Name -like '.reserva-*' }).Count | Should -Be 0
    }

    It 'does not write empty sessions and removes their folder' {
        $s = New-AkariBackupSession -Tipo aplicacao
        Save-AkariBackupSession -Session $s | Should -BeNullOrEmpty
        [void](Export-AkariRegistryKey -Session $s -Key $script:TestKey)
        Test-Path -LiteralPath $s.Pasta | Should -BeTrue
        $dir = $s.Pasta
        Save-AkariBackupSession -Session $s | Should -BeNullOrEmpty
        Test-Path -LiteralPath $dir | Should -BeFalse
        $m = New-AkariBackupSession -Tipo manual
        [void](Export-AkariRegistryKey -Session $m -Key $script:TestKey)
        Save-AkariBackupSession -Session $m | Should -Not -BeNullOrEmpty
    }

    It 'keeps extra files attached through Get-AkariBackupSessionPath (22.9)' {
        $g = New-AkariBackupSession -Tipo gpu -Origem gpu
        $g.PerfilImportado = 'perfil-x'
        $dir = Get-AkariBackupSessionPath -Session $g
        $dir | Should -Be $g.Pasta
        Write-TestFile -Path (Join-Path $dir 'perfil.nip') -Text 'nip'
        $id = Save-AkariBackupSession -Session $g
        $id | Should -Not -BeNullOrEmpty
        $full = Get-AkariBackupSession -Id $id
        $full.nip | Should -Be 'perfil.nip'
        $full.perfilImportado | Should -Be 'perfil-x'
        Test-Path -LiteralPath (Join-Path $dir 'perfil.nip') | Should -BeTrue
        Get-TestSchemaError -File (Join-Path $dir 'session.json') -Schema 'backup-session.schema.json' | Should -BeNullOrEmpty
    }

    It 'writes nothing in -DryRun (temporary folder for attachments)' {
        Initialize-AkariRuntime -DryRun -NoElevate
        try {
            $s = New-AkariBackupSession -Tipo gpu
            $s.Simulado | Should -BeTrue
            $tmp = Get-AkariBackupSessionPath -Session $s
            $tmp | Should -Not -BeLike ((Get-AkariPath -Name Backups) + '*')
            Export-AkariRegistryKey -Session $s -Key $script:TestKey | Should -BeNullOrEmpty
            Add-AkariBackupRegistryValue -Session $s -TweakId 'tw' -TipoTweak registry -Path $script:TestKey -Name 'A'
            Save-AkariBackupSession -Session $s | Should -BeNullOrEmpty
        } finally { Initialize-AkariRuntime -NoElevate }
        @(Get-ChildItem -LiteralPath (Get-AkariPath -Name Backups)).Count | Should -Be 0
        (New-AkariBackupSession -Tipo manual -WhatIf).Simulado | Should -BeTrue
    }

    It 'throws when reg export fails' {
        Mock Invoke-AkariInternalRegExport { 1 }
        $s = New-AkariBackupSession -Tipo manual
        { Export-AkariRegistryKey -Session $s -Key $script:TestKey } | Should -Throw '*reg export*'
    }

    It 'summarizes the sessions and finds the latest backup of a tweak' {
        $s1 = New-AkariBackupSession -Tipo aplicacao -Preset gamer
        $s1.Data = (Get-Date).AddMinutes(-10)
        Add-AkariBackupRegistryValue -Session $s1 -TweakId 'tw' -TipoTweak registry -Path $script:TestKey -Name 'A'
        Mock Get-Service { [pscustomobject]@{ Name = 'Fax'; StartType = 'Disabled'; Status = 'Stopped' } }
        Add-AkariBackupService -Session $s1 -TweakId 'tw' -TipoTweak service -Name 'Fax'
        Add-AkariBackupOption -Session $s1 -TweakId 'op' -OpcaoAnterior 'google'
        [void](Export-AkariRegistryKey -Session $s1 -Key $script:TestKey)
        $id1 = Save-AkariBackupSession -Session $s1
        Set-ItemProperty -LiteralPath $script:TestKey -Name 'A' -Value 7
        $s2 = New-AkariBackupSession -Tipo aplicacao
        Add-AkariBackupRegistryValue -Session $s2 -TweakId 'tw' -TipoTweak registry -Path $script:TestKey -Name 'A'
        $id2 = Save-AkariBackupSession -Session $s2
        $d = New-AkariBackupSession -Tipo desfazer
        Add-AkariBackupRegistryValue -Session $d -TweakId 'tw' -TipoTweak registry -Path $script:TestKey -Name 'M'
        [void](Save-AkariBackupSession -Session $d)
        Write-TestFile -Path (Join-Path (Get-AkariPath -Name Backups) '2026-01-01_0000\session.json') -Text '{ ruim'
        [void][System.IO.Directory]::CreateDirectory((Join-Path (Get-AkariPath -Name Backups) 'outra-pasta'))

        $list = @(Get-AkariBackupSession)
        $list.Count | Should -Be 3
        $list[0].Id | Should -Be $id1
        $list[0].Preset | Should -Be 'gamer'
        $list[0].QtdItens | Should -Be 2
        $list[0].QtdValores | Should -Be 2
        $list[0].QtdChaves | Should -Be 1
        ($list[0].Chaves -join ',') | Should -Be 'AkariTest'
        $list[0].TamanhoBytes | Should -BeGreaterThan 0
        $list[1].Id | Should -Be $id2
        ($list[1].Chaves -join ',') | Should -Be 'AkariTest'
        (Get-AkariBackupValue -TweakId 'tw' -Path $script:TestKey -Name 'a').value | Should -Be 5
        Get-AkariBackupValue -TweakId 'tw' -Path $script:TestKey -Name 'M' | Should -BeNullOrEmpty
        Get-AkariBackupValue -TweakId 'outro' -Path $script:TestKey -Name 'A' | Should -BeNullOrEmpty
        (Get-AkariBackupServiceState -TweakId 'tw' -Name 'fax').startup | Should -Be 'Disabled'
        Get-AkariBackupServiceState -TweakId 'tw' -Name 'Outro' | Should -BeNullOrEmpty
        Get-AkariBackupOption -TweakId 'op' | Should -Be 'google'
        Get-AkariBackupOption -TweakId 'tw' | Should -BeNullOrEmpty
        Get-AkariBackupSession -Id '2030-01-01_0000' | Should -BeNullOrEmpty
        { Get-AkariBackupSession -Id '..\x' } | Should -Throw
    }

    It 'removes a session (simulated in -DryRun)' {
        $s = New-AkariBackupSession -Tipo manual
        [void](Export-AkariRegistryKey -Session $s -Key $script:TestKey)
        $id = Save-AkariBackupSession -Session $s
        Initialize-AkariRuntime -DryRun -NoElevate
        try { Remove-AkariBackupSession -Id $id } finally { Initialize-AkariRuntime -NoElevate }
        Test-Path -LiteralPath $s.Pasta | Should -BeTrue
        Remove-AkariBackupSession -Id $id
        Test-Path -LiteralPath $s.Pasta | Should -BeFalse
        @(Get-TestLogLine | Where-Object { $_ -match "Backup $id exclu" }).Count | Should -Be 2
        { Remove-AkariBackupSession -Id 'x' } | Should -Throw
    }
}

Describe 'Restore-AkariBackupSession' {
    BeforeAll {
        Initialize-TestCore
        Write-TestJson -Path (Join-Path (Get-AkariPath -Name Config) 'tweaks.json') -Object @{ versao = 1; tweaks = @(
                @{ id = 'tw'; nome = 'tweak.tw.nome'; descricao = 'd.x'; oQueMuda = 'm.x'; comoDesfazer = 'u.x'; categoria = 'desempenho'; tipo = 'registry'; risco = 'baixo'; reiniciar = $true; reversivel = $true
                    registry = @(@{ path = 'HKCU:\Software\AkariTest'; name = 'A'; type = 'DWord'; value = 1; padrao = @{ ausente = $true } })
                }
            )
        }
        Write-TestFile -Path (Join-Path (Get-AkariPath -Name Assets) 'tweaks\s.ps1') -Text 'exit 0' -Bom
    }
    BeforeEach {
        Clear-TestData
        Reset-TestKey
        Remove-Variable -Name AkariManifestCache -Scope Script -ErrorAction SilentlyContinue
        $script:Svc = @{ StartType = 'Disabled'; Status = 'Stopped' }
        Mock Get-Service { [pscustomobject]@{ Name = 'Fax'; StartType = $script:Svc.StartType; Status = $script:Svc.Status } }
        Mock Set-Service { $script:Svc.StartType = [string]$StartupType }
        Mock Start-Service { $script:Svc.Status = 'Running' }
    }

    It 'restores values and services in reverse order after saving the current state' {
        New-ItemProperty -LiteralPath $script:TestKey -Name 'A' -Value 5 -PropertyType DWord | Out-Null
        $script:Svc = @{ StartType = 'Manual'; Status = 'Running' }
        $s = New-AkariBackupSession -Tipo aplicacao -Origem tweaks
        Add-AkariBackupRegistryValue -Session $s -TweakId 'tw' -TipoTweak registry -Path $script:TestKey -Name 'A'
        Add-AkariBackupRegistryValue -Session $s -TweakId 'tw' -TipoTweak registry -Path ($script:TestKey + '\Nova') -Name 'B'
        Add-AkariBackupService -Session $s -TweakId 'svc' -TipoTweak service -Name 'Fax'
        $id = Save-AkariBackupSession -Session $s
        Set-ItemProperty -LiteralPath $script:TestKey -Name 'A' -Value 1
        [void](New-Item -Path ($script:TestKey + '\Nova') -Force)
        New-ItemProperty -LiteralPath ($script:TestKey + '\Nova') -Name 'B' -Value 'x' | Out-Null
        $script:Svc = @{ StartType = 'Disabled'; Status = 'Stopped' }

        $b = Restore-AkariBackupSession -Id $id -Job $null
        $b.Acao | Should -Be 'restaurar'
        $b.Status | Should -Be 'sucesso'
        $b.Ok | Should -Be 2
        $b.RequerReinicio | Should -Be 1
        (@($b.Itens) | ForEach-Object { $_.Id }) -join ',' | Should -Be 'svc,tw'
        @($b.Itens | Where-Object { $_.Id -eq 'tw' })[0].Nome | Should -Be '[tweak.tw.nome]'
        (Get-ItemProperty -LiteralPath $script:TestKey).A | Should -Be 5
        Test-Path -LiteralPath ($script:TestKey + '\Nova') | Should -BeFalse
        $script:Svc.StartType | Should -Be 'Manual'
        $script:Svc.Status | Should -Be 'Running'
        $back = Get-AkariBackupSession -Id $b.SessaoBackup
        $back.tipo | Should -Be 'restauracao'
        $back.historicoId | Should -Be $b.HistoricoId
        (@($back.itens | Where-Object { $_.id -eq 'tw' })[0].registry | Where-Object { $_.name -eq 'A' }).value | Should -Be 1
        (Get-AkariHistory -Last 1).acao | Should -Be 'restaurar'
        Get-TestSchemaError -File (Get-AkariPath -Name History) -Schema 'history.schema.json' | Should -BeNullOrEmpty
    }

    It 'restores a manual session with reg import (mocked) and a gpu session through Integrations' {
        $m = New-AkariBackupSession -Tipo manual
        [void](Export-AkariRegistryKey -Session $m -Key $script:TestKey)
        $id = Save-AkariBackupSession -Session $m
        Mock Invoke-AkariInternalRegImport { [pscustomobject]@{ Ok = $true; Simulado = $false; Erro = $null } }
        $b = Restore-AkariBackupSession -Id $id
        $b.Status | Should -Be 'sucesso'
        $b.Itens[0].Id | Should -Be 'HKCU\Software\AkariTest'
        Should -Invoke Invoke-AkariInternalRegImport -Times 1 -ParameterFilter { $Path -like '*001.reg' }

        Start-Sleep -Milliseconds 1100
        $g = New-AkariBackupSession -Tipo gpu
        Write-TestFile -Path (Join-Path (Get-AkariBackupSessionPath -Session $g) 'perfil.nip') -Text 'nip'
        $gid = Save-AkariBackupSession -Session $g
        (Restore-AkariBackupSession -Id $gid).Status | Should -Be 'erro'
        function Import-AkariNvidiaProfile { param($Path, $PerfilId, $Modo, $Job) [pscustomobject]@{ Status = $(if ($Modo -eq 'substituir') { 'ok' } else { 'erro' }); Erro = $null; Path = $Path } }
        $r = Restore-AkariBackupSession -Id $gid
        $r.Status | Should -Be 'sucesso'
        $r.Itens[0].Prefixo | Should -Be 'gpu'
        $r.Itens[0].Status | Should -Be 'ok' -Because 'a backup replaces the profile, it is not merged'
        Remove-Item -Path Function:\Import-AkariNvidiaProfile
    }

    It 'refuses file names of session.json that escape the session folder' {
        $m = New-AkariBackupSession -Tipo manual
        [void](Export-AkariRegistryKey -Session $m -Key $script:TestKey)
        $id = Save-AkariBackupSession -Session $m
        $file = Join-Path $m.Pasta 'session.json'
        $json = [System.IO.File]::ReadAllText($file).Replace('"001.reg"', '"..\\..\\x.reg"')
        Write-TestFile -Path $file -Text $json
        Remove-Variable -Name AkariSessionCache -Scope Script -ErrorAction SilentlyContinue
        Mock Invoke-AkariInternalRegImport { [pscustomobject]@{ Ok = $true; Simulado = $false; Erro = $null } }
        $b = Restore-AkariBackupSession -Id $id
        $b.Status | Should -Be 'erro'
        $b.Itens[0].Erro | Should -Match 'invalid file name'
        Should -Invoke Invoke-AkariInternalRegImport -Times 0
        { Resolve-AkariInternalSessionFile -Folder $m.Pasta -Name 'a.nip' -Pattern '^[a-z]+\.nip$' } | Should -Not -Throw
        { Resolve-AkariInternalSessionFile -Folder $m.Pasta -Name '..nip' -Pattern '^[A-Za-z0-9._-]+\.nip$' } | Should -Not -Throw
        { Resolve-AkariInternalSessionFile -Folder $m.Pasta -Name '..' -Pattern '.*' } | Should -Throw '*outside*'
    }

    It 'reruns scripts of ps1 items and skips them for restauracao sessions' {
        $tw = ConvertTo-TestObject @{ id = 'ps'; nome = 'tweak.ps.nome'; tipo = 'ps1'; reversivel = $true; reiniciar = $false; aplicar = 'tweaks/s.ps1'; desfazer = 'tweaks/s.ps1'; opcoes = @(@{ id = 'a'; nome = 'x.y' }, @{ id = 'b'; nome = 'x.z' }) }
        Mock Get-AkariInternalTweakForRestore { $tw }
        $s = New-AkariBackupSession -Tipo aplicacao
        Add-AkariBackupOption -Session $s -TweakId 'ps' -OpcaoAnterior 'b'
        $id = Save-AkariBackupSession -Session $s
        Mock Invoke-AkariInternalScriptResult { [pscustomobject]@{ Ok = $true; Reboot = $true; Erro = $null; Simulado = $false } }
        $b = Restore-AkariBackupSession -Id $id
        $b.Status | Should -Be 'sucesso'
        $b.RequerReinicio | Should -Be 1
        Should -Invoke Invoke-AkariInternalScriptResult -Times 1 -ParameterFilter { $Opcao -eq 'b' }
        Start-Sleep -Milliseconds 1100
        $d = New-AkariBackupSession -Tipo desfazer
        Add-AkariBackupOption -Session $d -TweakId 'ps' -OpcaoAnterior 'nenhuma'
        $did = Save-AkariBackupSession -Session $d
        [void](Restore-AkariBackupSession -Id $did)
        Should -Invoke Invoke-AkariInternalScriptResult -Times 1 -ParameterFilter { $Opcao -eq 'a' }
        $r = Get-AkariBackupSession | Where-Object { $_.Tipo -eq 'restauracao' } | Select-Object -First 1
        (Restore-AkariBackupSession -Id $r.Id).Pulado | Should -Be 1
        Mock Invoke-AkariInternalScriptResult { [pscustomobject]@{ Ok = $false; Reboot = $false; Erro = 'falhou'; Simulado = $false } }
        (Restore-AkariBackupSession -Id $id).Status | Should -Be 'erro'
    }

    It 'aborts for a missing session, cancels between items and simulates in -DryRun' {
        $b = Restore-AkariBackupSession -Id '2030-01-01_0000'
        $b.Abortado | Should -BeTrue
        $b.Status | Should -Be 'erro'
        New-ItemProperty -LiteralPath $script:TestKey -Name 'A' -Value 5 -PropertyType DWord | Out-Null
        $s = New-AkariBackupSession -Tipo aplicacao
        Add-AkariBackupRegistryValue -Session $s -TweakId 'tw' -TipoTweak registry -Path $script:TestKey -Name 'A'
        Add-AkariBackupRegistryValue -Session $s -TweakId 'tw2' -TipoTweak registry -Path $script:TestKey -Name 'A'
        $id = Save-AkariBackupSession -Session $s
        Set-ItemProperty -LiteralPath $script:TestKey -Name 'A' -Value 1
        $script:Calls = 0
        Mock Test-AkariAsyncCancel { $script:Calls++; $script:Calls -gt 1 }
        $c = Restore-AkariBackupSession -Id $id -Job ([pscustomobject]@{ Id = 'j'; Sync = @{ Queue = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]') } })
        $c.Cancelado | Should -BeTrue
        $c.Status | Should -Be 'cancelado'
        Mock Test-AkariAsyncCancel { $false }
        Set-ItemProperty -LiteralPath $script:TestKey -Name 'A' -Value 1
        Initialize-AkariRuntime -DryRun -NoElevate
        try { $d = Restore-AkariBackupSession -Id $id } finally { Initialize-AkariRuntime -NoElevate }
        $d.Status | Should -Be 'simulado'
        $d.SessaoBackup | Should -BeNullOrEmpty
        (Get-ItemProperty -LiteralPath $script:TestKey).A | Should -Be 1
        (Restore-AkariBackupSession -Id $id -WhatIf).Status | Should -Be 'simulado'
    }
}

Describe 'Manual registry backup' {
    BeforeAll {
        Initialize-TestCore
        Write-TestJson -Path (Join-Path (Get-AkariPath -Name Config) 'tweaks.json') -Object @{ versao = 1; tweaks = @(
                @{ id = 'tw'; nome = 'tweak.tw.nome'; descricao = 'd.x'; oQueMuda = 'm.x'; comoDesfazer = 'u.x'; categoria = 'desempenho'; tipo = 'registry'; risco = 'baixo'; reiniciar = $false; reversivel = $true
                    registry = @(@{ path = 'HKCU:\Software\AkariTest'; name = 'A'; type = 'DWord'; value = 1; padrao = @{ ausente = $true } }, @{ path = 'HKCU:\Software\AkariTest\NaoExiste'; name = 'A'; type = 'DWord'; value = 1; padrao = @{ ausente = $true } })
                }
            )
        }
    }
    BeforeEach { Clear-TestData; Reset-TestKey; Remove-Variable -Name AkariManifestCache -Scope Script -ErrorAction SilentlyContinue }

    It 'exports every existing key of the manifest into a manual session' {
        $job = [pscustomobject]@{ Id = 'j'; Sync = @{ Queue = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'); Cancel = (New-Object 'System.Collections.Concurrent.ConcurrentDictionary[string,bool]') } }
        $id = New-AkariManualRegistryBackup -Job $job
        $id | Should -Not -BeNullOrEmpty
        $s = Get-AkariBackupSession -Id $id
        $s.tipo | Should -Be 'manual'
        @($s.regExports).Count | Should -Be 1
        $job.Sync.Queue.Count | Should -Be 2
    }

    It 'warns about failed keys, simulates in -DryRun and rethrows unexpected errors' {
        Mock Export-AkariRegistryKey { throw 'falha' }
        New-AkariManualRegistryBackup | Should -BeNullOrEmpty
        @(Get-TestLogLine | Where-Object { $_ -match 'AVISO \[reg\] .*falha' }).Count | Should -Be 2
        Initialize-AkariRuntime -DryRun -NoElevate
        try { New-AkariManualRegistryBackup | Should -BeNullOrEmpty } finally { Initialize-AkariRuntime -NoElevate }
        Mock Get-AkariInternalManifest { throw 'sem manifesto' }
        { New-AkariManualRegistryBackup } | Should -Throw 'sem manifesto'
    }
}

Describe 'History' {
    BeforeAll { Initialize-TestCore }
    BeforeEach { Clear-TestData }

    It 'adds entries with unique ids, converts BatchResults and validates against the schema' {
        $batch = [pscustomobject]@{
            Acao = 'aplicar'; Preset = 'gamer'; Origem = 'painel'; Total = 3; Ok = 1; Pulado = 1; Erro = 1; Simulado = 0; RequerReinicio = 1
            Cancelado = $false; Abortado = $false; MotivoAborto = $null; Status = 'parcial'; SessaoBackup = '2026-12-15_1042'; HistoricoId = $null
            PontoRestauracao = [pscustomobject]@{ Sequencia = 3; Descricao = 'p' }
            Itens = @(
                [pscustomobject]@{ Id = 'a'; Status = 'ok'; RequerReinicio = $true; Opcao = 'google'; Erro = $null }
                [pscustomobject]@{ Id = 'b'; Status = 'pulado'; RequerReinicio = $false; Opcao = $null; Erro = $null }
                [pscustomobject]@{ Id = 'c'; Status = 'erro'; RequerReinicio = $false; Opcao = $null; Erro = ('x' * 1200) }
                [pscustomobject]@{ Id = 'd'; Status = 'simulado'; RequerReinicio = $false; Opcao = $null; Erro = $null }
            )
        }
        $id1 = Add-AkariHistoryEntry -Entry $batch
        $id2 = Add-AkariHistoryEntry -Entry ([pscustomobject]@{ acao = 'gpu-importar'; status = 'sucesso'; itens = @([pscustomobject]@{ id = 'perfil'; status = 'ok' }); resumo = [pscustomobject]@{ ok = 1; pulado = 0; erro = 0; requerReinicio = 0 } })
        $id3 = Add-AkariHistoryEntry -Entry @{ acao = 'script' }
        $id1 | Should -Match '^\d{8}-\d{6}$'
        $id2 | Should -Match '^\d{8}-\d{6}(-\d+)?$'
        @($id1, $id2, $id3) | Select-Object -Unique | Should -HaveCount 3
        Get-TestSchemaError -File (Get-AkariPath -Name History) -Schema 'history.schema.json' | Should -BeNullOrEmpty
        $all = @(Get-AkariHistory)
        $all.Count | Should -Be 3
        $all[0].itens.Count | Should -Be 3
        $all[0].itens[0].opcao | Should -Be 'google'
        $all[0].itens[2].mensagem.Length | Should -Be 1000
        $all[0].pontoRestauracao.sequencia | Should -Be 3
        $all[1].origem | Should -Be 'tweaks'
        $all[2].origem | Should -Be 'tweaks'
        (Get-AkariHistory -Last 1).id | Should -Be $id3
        { Add-AkariHistoryEntry -Entry @{ acao = 'nada' } } | Should -Throw '*acao*'
    }

    It 'maps the default origin of each action' -ForEach @(
        @{ Acao = 'apps-instalar'; Origem = 'apps' }, @{ Acao = 'script'; Origem = 'scripts' }, @{ Acao = 'gpu-importar'; Origem = 'gpu' }, @{ Acao = 'restaurar'; Origem = 'backup' }, @{ Acao = 'desfazer'; Origem = 'tweaks' }
    ) {
        [void](Add-AkariHistoryEntry -Entry ([pscustomobject]@{ Acao = $Acao; Origem = $null; Preset = $null; Ok = 1; Pulado = 0; Erro = 0; RequerReinicio = 0; Status = 'simulado'; Itens = @(); SessaoBackup = $null; PontoRestauracao = $null }))
        $last = Get-AkariHistory -Last 1
        $last.origem | Should -Be $Origem
        $last.status | Should -Be 'sucesso'
    }

    It 'keeps at most 500 entries' {
        $entries = foreach ($i in 1..500) { [pscustomobject]@{ id = ('20260101-{0:000000}' -f $i); data = '2026-01-01T00:00:00'; acao = 'script'; origem = 'scripts'; status = 'sucesso'; itens = @(); resumo = [pscustomobject]@{ ok = 0; pulado = 0; erro = 0; requerReinicio = 0 } } }
        Write-AkariJson -Path (Get-AkariPath -Name History) -InputObject ([pscustomobject]@{ versao = 1; entradas = [object[]]$entries })
        [void](Add-AkariHistoryEntry -Entry @{ acao = 'script' })
        $all = @(Get-AkariHistory)
        $all.Count | Should -Be 500
        $all[0].id | Should -Be '20260101-000002'
    }

    It 'gives the last apply and the state of a tweak' {
        Get-AkariLastApply | Should -BeNullOrEmpty
        Get-AkariHistoryState -TweakId 'x' | Should -BeNullOrEmpty
        $ok = @([pscustomobject]@{ id = 'x'; status = 'ok' })
        [void](Add-AkariHistoryEntry -Entry @{ acao = 'aplicar'; status = 'sucesso'; itens = $ok; resumo = [pscustomobject]@{ ok = 1; pulado = 0; erro = 0; requerReinicio = 0 } })
        Get-AkariHistoryState -TweakId 'x' | Should -Be 'aplicado'
        [void](Add-AkariHistoryEntry -Entry @{ acao = 'aplicar'; status = 'erro'; itens = @([pscustomobject]@{ id = 'x'; status = 'erro' }); resumo = [pscustomobject]@{ ok = 0; pulado = 0; erro = 1; requerReinicio = 0 } })
        (Get-AkariLastApply).resumo.ok | Should -Be 1
        Get-AkariHistoryState -TweakId 'x' | Should -Be 'aplicado'
        [void](Add-AkariHistoryEntry -Entry @{ acao = 'desfazer'; status = 'sucesso'; itens = $ok; resumo = [pscustomobject]@{ ok = 1; pulado = 0; erro = 0; requerReinicio = 0 } })
        Get-AkariHistoryState -TweakId 'x' | Should -Be 'nao-aplicado'
        [void](Add-AkariHistoryEntry -Entry @{ acao = 'restaurar'; status = 'sucesso'; itens = $ok; resumo = [pscustomobject]@{ ok = 1; pulado = 0; erro = 0; requerReinicio = 0 } })
        Get-AkariHistoryState -TweakId 'x' | Should -BeNullOrEmpty
    }

    It 'writes nothing in -DryRun / -WhatIf and survives an unreadable file' {
        Initialize-AkariRuntime -DryRun -NoElevate
        try { Add-AkariHistoryEntry -Entry @{ acao = 'script' } | Should -BeNullOrEmpty } finally { Initialize-AkariRuntime -NoElevate }
        Add-AkariHistoryEntry -Entry @{ acao = 'script' } -WhatIf | Should -BeNullOrEmpty
        Test-Path -LiteralPath (Get-AkariPath -Name History) | Should -BeFalse
        Write-TestFile -Path (Get-AkariPath -Name History) -Text '{ ruim'
        @(Get-AkariHistory).Count | Should -Be 0
        @(Get-TestLogLine | Where-Object { $_ -match 'AVISO .*history\.json' }).Count | Should -BeGreaterThan 0
        Write-TestJson -Path (Get-AkariPath -Name History) -Object @{ versao = 1 }
        @(Get-AkariHistory).Count | Should -Be 0
    }
}
