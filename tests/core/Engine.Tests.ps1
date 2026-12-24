#Requires -Version 5.1
# Pester 5 - src/core/Engine.ps1 (ARCHITECTURE 9, 13.7, 22.3-22.5)
# Registry: only HKCU:\Software\AkariTest (created and deleted here). Services, restore points and
# reg import are mocked. Child processes only run fake scripts from TestDrive.

BeforeAll {
    . (Join-Path $PSScriptRoot '_CoreTestHelper.ps1')
    Register-TestSafetyMock

    function ConvertTo-TestObject {
        # Same shape as ConvertFrom-Json of the manifest
        param([Parameter(Mandatory)][object]$Value)
        ConvertTo-Json -InputObject $Value -Depth 12 | ConvertFrom-Json
    }

    function Get-TestJob {
        [pscustomobject]@{
            Id   = 'job-test'
            Name = 'test'
            Sync = @{
                Queue  = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]')
                Cancel = (New-Object 'System.Collections.Concurrent.ConcurrentDictionary[string,bool]')
            }
        }
    }

    function Get-TestQueueData {
        param([Parameter(Mandatory)][object]$Job)
        $m = $null
        while ($Job.Sync.Queue.TryDequeue([ref]$m)) { $m.Data }
    }

    function Write-TestAsset {
        param([Parameter(Mandatory)][string]$Rel, [Parameter(Mandatory)][string]$Text)
        Write-TestFile -Path (Join-Path (Get-AkariPath -Name Assets) $Rel) -Text $Text -Bom:($Rel -like '*.ps1')
    }

    function Register-TestServiceMock {
        $script:Svc = @{
            Fax     = @{ StartType = 'Manual'; Status = 'Running'; Delayed = $false }
            WSearch = @{ StartType = 'Automatic'; Status = 'Running'; Delayed = $true }
        }
        Mock Get-Service {
            $n = @($Name)[0]
            if ($script:Svc.ContainsKey($n)) { [pscustomobject]@{ Name = $n; StartType = $script:Svc[$n].StartType; Status = $script:Svc[$n].Status } }
        }
        Mock Set-Service { $script:Svc[$Name].StartType = [string]$StartupType; $script:Svc[$Name].Delayed = $false }
        Mock Stop-Service { $script:Svc[@($Name)[0]].Status = 'Stopped' }
        Mock Start-Service { $script:Svc[@($Name)[0]].Status = 'Running' }
        Mock Invoke-AkariInternalSc {
            $n = $ArgumentList[1]
            $script:Svc[$n].StartType = 'Automatic'
            $script:Svc[$n].Delayed = ($ArgumentList[3] -eq 'delayed-auto')
            [pscustomobject]@{ ExitCode = 0; Output = '' }
        }
        Mock Get-AkariRegistryValue -ParameterFilter { $Name -eq 'DelayedAutostart' } -MockWith {
            $n = ($Path -split '\\')[-1]
            if ($script:Svc.ContainsKey($n) -and $script:Svc[$n].Delayed) { [pscustomobject]@{ Existe = $true; ChaveExiste = $true; Tipo = 'DWord'; Valor = [uint32]1 } }
            else { [pscustomobject]@{ Existe = $false; ChaveExiste = $true; Tipo = $null; Valor = $null } }
        }
    }

    function Register-TestRegImportMock {
        # Simulates reg.exe import by applying the parsed entries to the test key
        Mock Invoke-AkariInternalRegImport {
            $script:Imported += , $Path
            $parsed = ConvertFrom-AkariRegFile -Path $Path
            foreach ($e in @($parsed.Entradas)) {
                if ((Get-AkariInternalMember -Object $e -Name 'remover') -eq $true) { [void](Remove-AkariRegistryValue -Path $e.path -Name $e.name) }
                else { [void](Set-AkariRegistryValue -Path $e.path -Name $e.name -Type $e.type -Value $e.value) }
            }
            [pscustomobject]@{ Ok = $true; Simulado = $false; Erro = $null }
        }
    }
    $script:Imported = @()
}

AfterAll { Remove-TestKey }

Describe 'Registry helpers (HKCU:\Software\AkariTest)' {
    BeforeAll { Initialize-TestCore }
    BeforeEach { Reset-TestKey }

    It 'writes and reads <Type>' -ForEach @(
        @{ Type = 'DWord'; Value = 3000000000; Expected = [uint32]3000000000 }
        @{ Type = 'DWord'; Value = 4294967295; Expected = [uint32]4294967295 }
        @{ Type = 'DWord'; Value = 7; Expected = [uint32]7 }
        @{ Type = 'QWord'; Value = '0xFFFFFFFFFFFFFFFF'; Expected = [uint64]::MaxValue }
        @{ Type = 'QWord'; Value = 5; Expected = [uint64]5 }
        @{ Type = 'String'; Value = 'Alto'; Expected = 'Alto' }
        @{ Type = 'ExpandString'; Value = '%TEMP%\akari'; Expected = '%TEMP%\akari' }
        @{ Type = 'Binary'; Value = '01,ab,ff'; Expected = '01,ab,ff' }
    ) {
        $r = Set-AkariRegistryValue -Path $script:TestKey -Name 'v' -Type $Type -Value $Value
        $r.Ok | Should -BeTrue
        $r.Simulado | Should -BeFalse
        $g = Get-AkariRegistryValue -Path $script:TestKey -Name 'v'
        $g.Existe | Should -BeTrue
        $g.ChaveExiste | Should -BeTrue
        $g.Tipo | Should -Be $Type
        $g.Valor | Should -Be $Expected
        Test-AkariRegistryValue -Path $script:TestKey -Name 'v' -Type $Type -Value $Value | Should -BeTrue
    }

    It 'keeps the DWord bit pattern above 0x7FFFFFFF' {
        [void](Set-AkariRegistryValue -Path $script:TestKey -Name 'big' -Type DWord -Value 4294967295)
        $raw = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\AkariTest'); $raw.GetValue('big') | Should -Be -1; $raw.Dispose()
        Test-AkariRegistryValue -Path $script:TestKey -Name 'big' -Type DWord -Value -1 | Should -BeTrue
        Test-AkariRegistryValue -Path $script:TestKey -Name 'big' -Type DWord -Value '0xFFFFFFFF' | Should -BeTrue
    }

    It 'compares with the rules of 9.4' {
        [void](Set-AkariRegistryValue -Path $script:TestKey -Name 's' -Type String -Value 'High')
        [void](Set-AkariRegistryValue -Path $script:TestKey -Name 'm' -Type MultiString -Value @('a', 'B'))
        [void](Set-AkariRegistryValue -Path $script:TestKey -Name 'b' -Type Binary -Value 'aa,bb')
        Test-AkariRegistryValue -Path $script:TestKey -Name 's' -Type String -Value 'high' | Should -BeTrue
        Test-AkariRegistryValue -Path $script:TestKey -Name 's' -Type ExpandString -Value 'High' | Should -BeFalse
        Test-AkariRegistryValue -Path $script:TestKey -Name 'm' -Type MultiString -Value @('A', 'b') | Should -BeTrue
        Test-AkariRegistryValue -Path $script:TestKey -Name 'm' -Type MultiString -Value @('a') | Should -BeFalse
        Test-AkariRegistryValue -Path $script:TestKey -Name 'm' -Type MultiString -Value @('a', 'c') | Should -BeFalse
        Test-AkariRegistryValue -Path $script:TestKey -Name 'b' -Type Binary -Value 'AABB' | Should -BeTrue
        Test-AkariRegistryValue -Path $script:TestKey -Name 'b' -Type Binary -Value 'aa' | Should -BeFalse
        Test-AkariRegistryValue -Path $script:TestKey -Name 'b' -Type Binary -Value 'aa,bc' | Should -BeFalse
        Test-AkariRegistryValue -Path $script:TestKey -Name 'nada' -Type String -Value 'x' | Should -BeFalse
        ((Get-AkariRegistryValue -Path $script:TestKey -Name 'm').Valor -join ',') | Should -Be 'a,B'
    }

    It 'creates missing keys, removes values and empty keys' {
        $sub = $script:TestKey + '\Nova\Sub'
        (Get-AkariRegistryValue -Path $sub -Name 'x').ChaveExiste | Should -BeFalse
        [void](Set-AkariRegistryValue -Path $sub -Name 'x' -Type DWord -Value 1)
        [void](Set-AkariRegistryValue -Path $sub -Name '' -Type String -Value 'padrao')
        (Get-AkariRegistryValue -Path $sub -Name '').Valor | Should -Be 'padrao'
        Remove-AkariRegistryValue -Path $sub -Name 'x' -RemoveEmptyKey | Should -BeTrue
        Test-Path -LiteralPath $sub | Should -BeTrue
        Remove-AkariRegistryValue -Path $sub -Name '' -RemoveEmptyKey | Should -BeTrue
        Test-Path -LiteralPath $sub | Should -BeFalse
        Remove-AkariRegistryValue -Path ($script:TestKey + '\NaoExiste') -Name 'x' | Should -BeTrue
        Remove-AkariRegistryValue -Path $script:TestKey -Name 'naoexiste' | Should -BeTrue
        @(Get-TestLogLine | Where-Object { $_ -match '\[reg\] HKCU:\\Software\\AkariTest\\Nova\\Sub' }).Count | Should -BeGreaterThan 1
    }

    It 'only logs in -DryRun and -WhatIf' {
        Initialize-AkariRuntime -DryRun -NoElevate
        try {
            $r = Set-AkariRegistryValue -Path $script:TestKey -Name 'sim' -Type DWord -Value 1
            $r.Simulado | Should -BeTrue
            $r.Ok | Should -BeTrue
            (Get-AkariRegistryValue -Path $script:TestKey -Name 'sim').Existe | Should -BeFalse
            @(Get-TestLogLine | Where-Object { $_ -match 'INFO  \[reg\] \[simulacao\] HKCU:\\Software\\AkariTest .* sim = 1$' }).Count | Should -Be 1
            New-ItemProperty -LiteralPath $script:TestKey -Name 'keep' -Value 1 -PropertyType DWord | Out-Null
            Remove-AkariRegistryValue -Path $script:TestKey -Name 'keep' | Should -BeTrue
            (Get-AkariRegistryValue -Path $script:TestKey -Name 'keep').Existe | Should -BeTrue
        } finally {
            Initialize-AkariRuntime -NoElevate
        }
        (Set-AkariRegistryValue -Path $script:TestKey -Name 'wi' -Type DWord -Value 1 -WhatIf).Simulado | Should -BeTrue
        (Get-AkariRegistryValue -Path $script:TestKey -Name 'wi').Existe | Should -BeFalse
    }

    It 'reports a read-back mismatch as ERRO' {
        Mock Test-AkariRegistryValue { $false }
        $r = Set-AkariRegistryValue -Path $script:TestKey -Name 'c' -Type DWord -Value 1
        $r.Ok | Should -BeFalse
        $r.Lido | Should -Be 1
        @(Get-TestLogLine | Where-Object { $_ -match 'ERRO  \[reg\] .*c: gravado 1, lido 1' }).Count | Should -Be 1
    }

    It 'converts manifest values' {
        ConvertTo-AkariRegistryData -Type DWord -Value 4294967295 | Should -Be -1
        ConvertTo-AkariRegistryData -Type DWord -Value '10' | Should -Be 10
        ConvertTo-AkariRegistryData -Type QWord -Value ([decimal]'18446744073709551615') | Should -Be -1
        ConvertTo-AkariRegistryData -Type String -Value $null | Should -Be ''
        ConvertTo-AkariRegistryData -Type ExpandString -Value $null | Should -Be ''
        $m = ConvertTo-AkariRegistryData -Type MultiString -Value 'so um'
        $m.GetType().Name | Should -Be 'String[]'
        (ConvertTo-AkariRegistryData -Type MultiString -Value $null).Count | Should -Be 0
        $b = ConvertTo-AkariRegistryData -Type Binary -Value 'aabb'
        $b.GetType().Name | Should -Be 'Byte[]'
        $b.Length | Should -Be 2
        (ConvertTo-AkariRegistryData -Type Binary -Value $null).Length | Should -Be 0
        (ConvertTo-AkariRegistryData -Type None -Value @(1, 2)).Length | Should -Be 2
        { ConvertTo-AkariRegistryData -Type DWord -Value 4294967296 } | Should -Throw '*range*'
        { ConvertTo-AkariRegistryData -Type DWord -Value 'abc' } | Should -Throw
        { ConvertTo-AkariRegistryData -Type DWord -Value 1.5 } | Should -Throw
        { ConvertTo-AkariRegistryData -Type DWord -Value $true } | Should -Throw
        { ConvertTo-AkariRegistryData -Type Binary -Value 'abc' } | Should -Throw
    }

    It 'reads None values as hex and parses the hive forms' {
        $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\AkariTest', $true)
        $k.SetValue('none', [byte[]](1, 2), [Microsoft.Win32.RegistryValueKind]::None)
        $k.Dispose()
        $g = Get-AkariRegistryValue -Path 'HKEY_CURRENT_USER\Software\AkariTest' -Name 'none'
        $g.Tipo | Should -Be 'None'
        $g.Valor | Should -Be '01,02'
        (Split-AkariInternalRegistryPath -Path 'HKCR\.txt').Display | Should -Be 'HKLM:\SOFTWARE\Classes\.txt'
        (Split-AkariInternalRegistryPath -Path 'HKEY_USERS\.DEFAULT\x').Display | Should -Be 'HKU:\.DEFAULT\x'
        (Split-AkariInternalRegistryPath -Path 'HKCC\x').RegName | Should -Be 'HKLM\SYSTEM\CurrentControlSet\Hardware Profiles\Current\x'
        { Split-AkariInternalRegistryPath -Path 'XYZ\a' } | Should -Throw '*Unsupported*'
        { Split-AkariInternalRegistryPath -Path 'semhive' } | Should -Throw '*Invalid*'
        Format-AkariInternalRegistryDisplay -Value $null | Should -Be '(null)'
    }
}

Describe 'ConvertFrom-AkariRegFile' {
    BeforeAll {
        Initialize-TestCore
        $script:RegText = @'
Windows Registry Editor Version 5.00

; comentario
[HKEY_CURRENT_USER\Software\AkariTest\Reg]
"Texto"="C:\\pasta \"x\""
"Num"=dword:0000000a
@="padrao"
"Bin"=hex:01,02,\
  03
"Exp"=hex(2):25,00,54,00,45,00,4d,00,50,00,25,00,00,00
"Multi"=hex(7):61,00,00,00,62,00,00,00,00,00
"Q"=hex(b):ff,ff,ff,ff,ff,ff,ff,ff
"Nenhum"=hex(0):aa
"Hex1"=hex(1):41,00,00,00
"D4"=hex(4):01,00,00,00
"D5"=hex(5):00,00,00,02
"Apagar"=-

[-HKEY_CURRENT_USER\Software\AkariTest\Velha]
"Ignorado"=dword:00000001

[HKEY_LOCAL_MACHINE\SOFTWARE\Akari]
'@
    }

    It 'parses every value kind (<Encoding>)' -ForEach @(@{ Encoding = 'unicode' }, @{ Encoding = 'utf8' }, @{ Encoding = 'utf8bom' }) {
        $p = Join-Path $TestDrive ('t_' + $Encoding + '.reg')
        Write-TestFile -Path $p -Text $script:RegText -Unicode:($Encoding -eq 'unicode') -Bom:($Encoding -eq 'utf8bom')
        $r = ConvertFrom-AkariRegFile -Path $p
        ($r.Chaves -join '|') | Should -Be 'HKCU:\Software\AkariTest\Reg|HKLM:\SOFTWARE\Akari'
        ($r.ChavesRemovidas -join '|') | Should -Be 'HKCU:\Software\AkariTest\Velha'
        $e = @{}
        foreach ($x in $r.Entradas) { $e[$x.name] = $x }
        $e.Count | Should -Be 12
        $e['Texto'].value | Should -Be 'C:\pasta "x"'
        $e['Num'].type | Should -Be 'DWord'
        $e['Num'].value | Should -Be 10
        $e[''].value | Should -Be 'padrao'
        $e['Bin'].value | Should -Be '01,02,03'
        $e['Exp'].type | Should -Be 'ExpandString'
        $e['Exp'].value | Should -Be '%TEMP%'
        ($e['Multi'].value -join ',') | Should -Be 'a,b'
        $e['Q'].value | Should -Be ([uint64]::MaxValue)
        $e['Nenhum'].type | Should -Be 'None'
        $e['Hex1'].value | Should -Be 'A'
        $e['D4'].value | Should -Be 1
        $e['D5'].value | Should -Be 2
        $e['Apagar'].remover | Should -BeTrue
        $e['Texto'].path | Should -Be 'HKCU:\Software\AkariTest\Reg'
    }

    It 'skips comments before the header and inside continued values' {
        $p = Join-Path $TestDrive 'comentarios.reg'
        Write-TestFile -Path $p -Text "; cabecalho comentado`r`nWindows Registry Editor Version 5.00`r`n`r`n[HKEY_CURRENT_USER\Software\AkariTest]`r`n`"Bin`"=hex:01,\`r`n; no meio`r`n  02`r`n"
        (ConvertFrom-AkariRegFile -Path $p).Entradas[0].value | Should -Be '01,02'
    }

    It 'accepts REGEDIT4' {
        $p = Join-Path $TestDrive 'r4.reg'
        Write-TestFile -Path $p -Text "REGEDIT4`r`n`r`n[HKEY_CURRENT_USER\Software\AkariTest]`r`n`"a`"=`"b`"`r`n"
        (ConvertFrom-AkariRegFile -Path $p).Entradas[0].value | Should -Be 'b'
    }

    It 'rejects <Name>' -ForEach @(
        @{ Name = 'no header'; Text = "[HKEY_CURRENT_USER\x]`r`n" ; Rx = 'not a .reg' }
        @{ Name = 'value outside a key'; Text = "REGEDIT4`r`n`"a`"=`"b`"`r`n"; Rx = 'outside a key' }
        @{ Name = 'bad key line'; Text = "REGEDIT4`r`n[HKEY_CURRENT_USER\x`r`n"; Rx = 'invalid key' }
        @{ Name = 'bad value line'; Text = "REGEDIT4`r`n[HKEY_CURRENT_USER\x]`r`nlixo`r`n"; Rx = 'invalid value' }
        @{ Name = 'missing ='; Text = "REGEDIT4`r`n[HKEY_CURRENT_USER\x]`r`n`"a`" `"b`"`r`n"; Rx = "missing '='" }
        @{ Name = 'unsupported type'; Text = "REGEDIT4`r`n[HKEY_CURRENT_USER\x]`r`n`"a`"=hex(8):00`r`n"; Rx = 'unsupported' }
        @{ Name = 'bad data'; Text = "REGEDIT4`r`n[HKEY_CURRENT_USER\x]`r`n`"a`"=word:1`r`n"; Rx = 'unsupported data' }
        @{ Name = 'bad qword'; Text = "REGEDIT4`r`n[HKEY_CURRENT_USER\x]`r`n`"a`"=hex(b):00`r`n"; Rx = '8 bytes' }
        @{ Name = 'bad dword4'; Text = "REGEDIT4`r`n[HKEY_CURRENT_USER\x]`r`n`"a`"=hex(4):00`r`n"; Rx = '4 bytes' }
        @{ Name = 'bad dword5'; Text = "REGEDIT4`r`n[HKEY_CURRENT_USER\x]`r`n`"a`"=hex(5):00`r`n"; Rx = '4 bytes' }
        @{ Name = 'unterminated'; Text = "REGEDIT4`r`n[HKEY_CURRENT_USER\x]`r`n`"a=1`r`n"; Rx = 'unterminated' }
    ) {
        $p = Join-Path $TestDrive 'bad.reg'
        Write-TestFile -Path $p -Text $Text
        { ConvertFrom-AkariRegFile -Path $p } | Should -Throw "*$Rx*"
    }

    It 'falls back to ANSI for invalid UTF-8 and caches by write time' {
        $p = Join-Path $TestDrive 'ansi.reg'
        $bytes = [System.Text.Encoding]::ASCII.GetBytes("REGEDIT4`r`n[HKEY_CURRENT_USER\Software\AkariTest]`r`n`"a`"=`"x") + [byte]0xE9 + [System.Text.Encoding]::ASCII.GetBytes("`"`r`n")
        [System.IO.File]::WriteAllBytes($p, $bytes)
        (ConvertFrom-AkariRegFile -Path $p).Entradas[0].value.Length | Should -Be 2
        $a = Get-AkariInternalRegFile -Path $p
        $b = Get-AkariInternalRegFile -Path $p
        [object]::ReferenceEquals($a, $b) | Should -BeTrue
    }
}

Describe 'Services' {
    BeforeAll { Initialize-TestCore }
    BeforeEach { Register-TestServiceMock }

    It 'reads startup, delayed start and running state' {
        $s = Get-AkariServiceState -Name WSearch
        $s.Existe | Should -BeTrue
        $s.Startup | Should -Be 'AutomaticDelayed'
        $s.Rodando | Should -BeTrue
        (Get-AkariServiceState -Name Fax).Startup | Should -Be 'Manual'
        (Get-AkariServiceState -Name NaoExiste).Existe | Should -BeFalse
    }

    It 'sets Disabled with Set-Service and stops the service' {
        $r = Set-AkariServiceStartup -Name Fax -Startup Disabled -Stop
        $r.Ok | Should -BeTrue
        $r.Depois | Should -Be 'Disabled'
        $script:Svc.Fax.Status | Should -Be 'Stopped'
        Should -Invoke Set-Service -Times 1 -ParameterFilter { $Name -eq 'Fax' -and $StartupType -eq 'Disabled' }
        @(Get-TestLogLine | Where-Object { $_ -match '\[svc\] Servi.o Fax: Manual .* Disabled' }).Count | Should -Be 1
    }

    It 'uses sc.exe for AutomaticDelayed and to leave delayed start' {
        (Set-AkariServiceStartup -Name Fax -Startup AutomaticDelayed).Depois | Should -Be 'AutomaticDelayed'
        Should -Invoke Invoke-AkariInternalSc -Times 1 -ParameterFilter { ($ArgumentList -join ' ') -eq 'config Fax start= delayed-auto' }
        (Set-AkariServiceStartup -Name WSearch -Startup Automatic -StartIfWasRunning).Depois | Should -Be 'Automatic'
        Should -Invoke Invoke-AkariInternalSc -Times 1 -ParameterFilter { ($ArgumentList -join ' ') -eq 'config WSearch start= auto' }
        Should -Invoke Start-Service -Times 1
    }

    It 'refuses Boot/System start types with a message (no exception)' {
        $script:Svc['Boot1'] = @{ StartType = 'Boot'; Status = 'Running'; Delayed = $false }
        $r = Set-AkariServiceStartup -Name Boot1 -Startup Disabled
        $r.Ok | Should -BeFalse
        $r.Depois | Should -Be 'Boot'
        Should -Invoke Set-Service -Times 0
        @(Get-TestLogLine | Where-Object { $_ -match 'AVISO \[svc\] .*Boot1.*Boot' }).Count | Should -Be 1
        $s = New-AkariBackupSession -Tipo aplicacao
        Add-AkariBackupService -Session $s -TweakId 'b' -TipoTweak service -Name 'Boot1'
        $s.Itens[0].servicos.Count | Should -Be 0
    }

    It 'skips missing services, simulates in -DryRun and reports failures' {
        $r = Set-AkariServiceStartup -Name NaoExiste -Startup Disabled
        $r.Existe | Should -BeFalse
        $r.Ok | Should -BeTrue
        Initialize-AkariRuntime -DryRun -NoElevate
        try {
            (Set-AkariServiceStartup -Name Fax -Startup Disabled).Simulado | Should -BeTrue
            Should -Invoke Set-Service -Times 0
        } finally { Initialize-AkariRuntime -NoElevate }
        Mock Set-Service { }
        (Set-AkariServiceStartup -Name Fax -Startup Disabled).Ok | Should -BeFalse
        Mock Invoke-AkariInternalSc { [pscustomobject]@{ ExitCode = 5; Output = 'negado' } }
        { Set-AkariServiceStartup -Name Fax -Startup AutomaticDelayed } | Should -Throw '*negado*'
    }
}

Describe 'Invoke-AkariProcess' {
    BeforeAll {
        Initialize-TestCore
        $script:Ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $script:Dir = Join-Path $TestDrive 'proc dir'
        Write-TestFile -Path (Join-Path $script:Dir 'ok.ps1') -Text "Write-Output 'linha um'`r`n[Console]::Error.WriteLine('erro padrao')`r`nWrite-Output ''`r`nexit 0" -Bom
        Write-TestFile -Path (Join-Path $script:Dir 'reboot.ps1') -Text 'exit 3010' -Bom
        Write-TestFile -Path (Join-Path $script:Dir 'fail.ps1') -Text "Write-Output 'falhando'`r`nexit 5" -Bom
        Write-TestFile -Path (Join-Path $script:Dir 'slow.ps1') -Text 'Start-Sleep -Seconds 30' -Bom
        Write-TestFile -Path (Join-Path $script:Dir 'eco.bat') -Text "@echo off`r`necho saida bat %1`r`nexit /b 0"
    }

    It 'captures output lines (stdout and stderr) and logs them with the prefix' {
        $r = Invoke-AkariProcess -FilePath $script:Ps -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $script:Dir 'ok.ps1')) -Prefix ps1
        $r.ExitCode | Should -Be 0
        $r.TimedOut | Should -BeFalse
        $r.Simulado | Should -BeFalse
        $r.Saida | Should -Contain 'linha um'
        $r.Saida | Should -Contain 'erro padrao'
        $lines = Get-TestLogLine
        @($lines | Where-Object { $_ -match 'INFO  \[ps1\] Executando ok\.ps1$' }).Count | Should -Be 1
        @($lines | Where-Object { $_ -match 'INFO  \[ps1\] linha um$' }).Count | Should -Be 1
    }

    It 'returns 3010 without error and logs other codes as ERRO' {
        (Invoke-AkariProcess -FilePath $script:Ps -ArgumentList @('-NoProfile', '-File', (Join-Path $script:Dir 'reboot.ps1'))).ExitCode | Should -Be 3010
        $r = Invoke-AkariProcess -FilePath $script:Ps -ArgumentList @('-NoProfile', '-File', (Join-Path $script:Dir 'fail.ps1')) -Prefix 'nada'
        $r.ExitCode | Should -Be 5
        @(Get-TestLogLine | Where-Object { $_ -match 'ERRO  fail\.ps1 terminou com c.digo 5$' }).Count | Should -Be 1
    }

    It 'kills the process tree on timeout' {
        $w = [System.Diagnostics.Stopwatch]::StartNew()
        $r = Invoke-AkariProcess -FilePath $script:Ps -ArgumentList @('-NoProfile', '-File', (Join-Path $script:Dir 'slow.ps1')) -TimeoutSeconds 2 -Prefix ps1
        $w.Elapsed.TotalSeconds | Should -BeLessThan 20
        $r.TimedOut | Should -BeTrue
        $r.ExitCode | Should -Be -1
        @(Get-TestLogLine | Where-Object { $_ -match 'ERRO  \[ps1\] slow\.ps1 n.o terminou em 2 s' }).Count | Should -Be 1
    }

    It 'runs .bat files through cmd /c with pre-quoted paths' {
        $bat = Join-Path $script:Dir 'eco.bat'
        $r = Invoke-AkariProcess -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') -ArgumentList @('/d', '/c', ('""' + $bat + '" arg1"')) -Prefix bat
        $r.ExitCode | Should -Be 0
        $r.Saida | Should -Contain 'saida bat arg1'
        @(Get-TestLogLine | Where-Object { $_ -match 'Executando eco\.bat$' }).Count | Should -Be 1
    }

    It 'does not run anything in -DryRun or -WhatIf' {
        Initialize-AkariRuntime -DryRun -NoElevate
        try {
            $r = Invoke-AkariProcess -FilePath $script:Ps -ArgumentList @('-File', (Join-Path $script:Dir 'fail.ps1')) -Prefix ps1
            $r.Simulado | Should -BeTrue
            $r.ExitCode | Should -Be 0
            @(Get-TestLogLine | Where-Object { $_ -match '\[ps1\] \[simulacao\] Executando fail\.ps1$' }).Count | Should -Be 1
        } finally { Initialize-AkariRuntime -NoElevate }
        (Invoke-AkariProcess -FilePath $script:Ps -WhatIf).Simulado | Should -BeTrue
    }

    It 'passes AKARI_DATA_ROOT and AKARI_ESTADO to the child process (22.9)' {
        Write-TestFile -Path (Join-Path $script:Dir 'env.ps1') -Text 'Write-Output $env:AKARI_ESTADO' -Bom
        $r = Invoke-AkariProcess -FilePath $script:Ps -ArgumentList @('-NoProfile', '-File', (Join-Path $script:Dir 'env.ps1'))
        $r.Saida | Should -Contain (Get-AkariPath -Name Estado)
    }

    It 'quotes arguments with the Windows rules' {
        Join-AkariInternalArgument -ArgumentList @('a', 'b c', '', 'x"y', 'tail\', 'sp ace\', '"pre quoted"') | Should -Be 'a "b c" "" "x\"y" tail\ "sp ace\\" "pre quoted"'
        Get-AkariInternalProcessLabel -FilePath 'C:\x\cmd.exe' -ArgumentList @('/d', '/c', 'eco.bat') | Should -Be 'eco.bat'
        Get-AkariInternalProcessLabel -FilePath 'C:\x\tool.exe' | Should -Be 'tool.exe'
    }

    It 'runs system executables without logging (internal)' {
        $r = Invoke-AkariInternalNative -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') -ArgumentList @('/d', '/c', 'echo oi')
        $r.ExitCode | Should -Be 0
        $r.Output | Should -Be 'oi'
        (Invoke-AkariInternalNative -FilePath $script:Ps -ArgumentList @('-NoProfile', '-File', (Join-Path $script:Dir 'slow.ps1')) -TimeoutSeconds 1).ExitCode | Should -Be -1
    }
}

Describe 'Detection' {
    BeforeAll {
        Initialize-TestCore
        Write-TestAsset -Rel 'tweaks\aplicado.detect.ps1' -Text "Write-Output 'qualquer'`r`nWrite-Output 'aplicado'"
        Write-TestAsset -Rel 'tweaks\strict.detect.ps1' -Text "if (`$naoDefinida) { 'x' }`r`nGet-Item 'HKCU:\Software\AkariTest\NaoExiste'`r`n'True'"
        Write-TestAsset -Rel 'tweaks\lento.detect.ps1' -Text "Start-Sleep -Seconds 5`r`n'aplicado'"
        Write-TestAsset -Rel 'tweaks\lanca.detect.ps1' -Text "throw 'falha'"
        Write-TestAsset -Rel 'tweaks\vazio.detect.ps1' -Text '$null = 1'
    }

    It 'maps the protocol of 8.5' {
        (ConvertFrom-AkariInternalDetectLine -Line 'aplicado').Estado | Should -Be 'aplicado'
        (ConvertFrom-AkariInternalDetectLine -Line 'True').Estado | Should -Be 'aplicado'
        (ConvertFrom-AkariInternalDetectLine -Line 'False').Estado | Should -Be 'nao-aplicado'
        (ConvertFrom-AkariInternalDetectLine -Line 'nao-aplicado').Estado | Should -Be 'nao-aplicado'
        (ConvertFrom-AkariInternalDetectLine -Line 'parcial').Estado | Should -Be 'parcial'
        (ConvertFrom-AkariInternalDetectLine -Line 'talvez').Estado | Should -Be 'desconhecido'
        (ConvertFrom-AkariInternalDetectLine -Line $null).Estado | Should -Be 'desconhecido'
        $opcoes = ConvertTo-TestObject @(@{ id = 'google' }, @{ id = 'cloudflare' })
        $r = ConvertFrom-AkariInternalDetectLine -Line 'Cloudflare' -Opcoes $opcoes
        $r.Estado | Should -Be 'aplicado'
        $r.OpcaoAtiva | Should -Be 'cloudflare'
        (ConvertFrom-AkariInternalDetectLine -Line 'nenhuma' -Opcoes $opcoes).Estado | Should -Be 'nao-aplicado'
    }

    It 'runs detect.ps1 in a separate runspace with StrictMode Off' {
        Invoke-AkariInternalDetect -Path (Resolve-AkariAssetPath -RelativePath 'tweaks/aplicado.detect.ps1') | Should -Be 'aplicado'
        Invoke-AkariInternalDetect -Path (Resolve-AkariAssetPath -RelativePath 'tweaks/strict.detect.ps1') | Should -Be 'True'
        Invoke-AkariInternalDetect -Path (Resolve-AkariAssetPath -RelativePath 'tweaks/lanca.detect.ps1') | Should -BeNullOrEmpty
        Invoke-AkariInternalDetect -Path (Resolve-AkariAssetPath -RelativePath 'tweaks/vazio.detect.ps1') | Should -BeNullOrEmpty
    }

    It 'gives up after the timeout and recovers' {
        $script:AkariDetectTimeoutMs = 500
        try {
            Invoke-AkariInternalDetect -Path (Resolve-AkariAssetPath -RelativePath 'tweaks/lento.detect.ps1') | Should -BeNullOrEmpty
            $script:AkariDetectZombies.Count | Should -Be 1
            $z = $script:AkariDetectZombies[0]
            [void]$z.Stop.AsyncWaitHandle.WaitOne(10000)
            Clear-AkariInternalDetectZombie
            $script:AkariDetectZombies.Count | Should -Be 0
            $z.Runspace.RunspaceStateInfo.State | Should -Be 'Closed'
            Invoke-AkariInternalDetect -Path (Resolve-AkariAssetPath -RelativePath 'tweaks/aplicado.detect.ps1') | Should -Be 'aplicado'
            [void](Invoke-AkariInternalDetect -Path (Resolve-AkariAssetPath -RelativePath 'tweaks/lento.detect.ps1'))
            Close-AkariInternalDetectRunspace
            $script:AkariDetectRunspace | Should -BeNullOrEmpty
            $script:AkariDetectZombies.Count | Should -Be 0
        } finally {
            Remove-Variable -Name AkariDetectTimeoutMs -Scope Script
        }
    }
}

Describe 'Tweaks end to end' {
    BeforeAll {
        Initialize-TestCore
        Register-TestServiceMock
        Register-TestRegImportMock
        $k = $script:TestKey
        $script:Reg = ConvertTo-TestObject @{
            id = 'reg-teste'; nome = 'tweak.reg-teste.nome'; descricao = 'd'; oQueMuda = 'm'; comoDesfazer = 'u'; categoria = 'desempenho'; tipo = 'registry'
            risco = 'baixo'; reiniciar = $true; reversivel = $true; Ordem = 0
            registry = @(
                @{ path = $k; name = 'Prioridade'; type = 'DWord'; value = 6; padrao = @{ value = 2 } }
                @{ path = "$k\Criada"; name = 'Nova'; type = 'String'; value = 'High'; padrao = @{ ausente = $true } }
                @{ path = $k; name = 'Remover'; remover = $true; padrao = @{ value = 1; type = 'DWord' } }
            )
        }
        $script:Svc1 = ConvertTo-TestObject @{
            id = 'svc-teste'; nome = 'tweak.svc-teste.nome'; descricao = 'd'; oQueMuda = 'm'; comoDesfazer = 'u'; categoria = 'servicos'; tipo = 'service'
            risco = 'medio'; reiniciar = $false; reversivel = $true; Ordem = 1
            servicos = @(@{ nome = 'Fax'; startup = 'Disabled'; padrao = 'Manual'; parar = $true }, @{ nome = 'NaoExiste'; startup = 'Disabled'; padrao = 'Manual' })
        }
        Write-TestAsset -Rel 'tweaks\dns.ps1' -Text "param([string]`$Opcao)`r`nNew-Item -Path 'HKCU:\Software\AkariTest' -Force | Out-Null`r`nSet-ItemProperty -LiteralPath 'HKCU:\Software\AkariTest' -Name Dns -Value `$Opcao`r`nWrite-Output ('dns ' + `$Opcao)`r`nexit 0"
        Write-TestAsset -Rel 'tweaks\dns.undo.ps1' -Text "Remove-ItemProperty -LiteralPath 'HKCU:\Software\AkariTest' -Name Dns -ErrorAction SilentlyContinue`r`nexit 0"
        Write-TestAsset -Rel 'tweaks\dns.detect.ps1' -Text "`$v = (Get-ItemProperty -LiteralPath 'HKCU:\Software\AkariTest' -Name Dns -ErrorAction SilentlyContinue).Dns`r`nif (`$v) { `$v } else { 'nenhuma' }"
        $script:Dns = ConvertTo-TestObject @{
            id = 'dns-teste'; nome = 'tweak.dns-teste.nome'; descricao = 'd'; oQueMuda = 'm'; comoDesfazer = 'u'; categoria = 'rede'; tipo = 'ps1'
            risco = 'baixo'; reiniciar = $false; reversivel = $true; aplicar = 'tweaks/dns.ps1'; desfazer = 'tweaks/dns.undo.ps1'; detect = 'tweaks/dns.detect.ps1'
            opcoes = @(@{ id = 'google'; nome = 'tweak.dns.opcao.google' }, @{ id = 'cloudflare'; nome = 'tweak.dns.opcao.cloudflare' })
        }
        Write-TestAsset -Rel 'tweaks\ok.bat' -Text "@echo off`r`necho bat ok`r`nexit /b 3010"
        Write-TestAsset -Rel 'tweaks\undo.bat' -Text "@echo off`r`nexit /b 0"
        Write-TestAsset -Rel 'tweaks\falha.bat' -Text "@echo off`r`nexit /b 7"
        $script:Bat = ConvertTo-TestObject @{
            id = 'bat-teste'; nome = 'tweak.bat-teste.nome'; descricao = 'd'; oQueMuda = 'm'; comoDesfazer = 'u'; categoria = 'limpeza'; tipo = 'bat'
            risco = 'baixo'; reiniciar = $false; reversivel = $true; aplicar = 'tweaks/ok.bat'; desfazer = 'tweaks/undo.bat'
        }
        $script:BatFail = ConvertTo-TestObject @{
            id = 'bat-falha'; nome = 'tweak.bat-falha.nome'; descricao = 'd'; oQueMuda = 'm'; comoDesfazer = 'u'; categoria = 'limpeza'; tipo = 'bat'
            risco = 'baixo'; reiniciar = $false; reversivel = $false; aplicar = 'tweaks/falha.bat'
        }
        Write-TestAsset -Rel 'tweaks\arq.reg' -Text "Windows Registry Editor Version 5.00`r`n`r`n[HKEY_CURRENT_USER\Software\AkariTest\RegFile]`r`n`"A`"=dword:00000001`r`n`"B`"=`"texto`"`r`n`r`n[-HKEY_CURRENT_USER\Software\AkariTest\Apagada]`r`n"
        Write-TestAsset -Rel 'tweaks\arq.undo.reg' -Text "Windows Registry Editor Version 5.00`r`n`r`n[HKEY_CURRENT_USER\Software\AkariTest\RegFile]`r`n`"A`"=-`r`n"
        $script:RegFile = ConvertTo-TestObject @{
            id = 'regfile-teste'; nome = 'tweak.regfile-teste.nome'; descricao = 'd'; oQueMuda = 'm'; comoDesfazer = 'u'; categoria = 'visual'; tipo = 'regfile'
            risco = 'baixo'; reiniciar = $false; reversivel = $true; arquivo = 'tweaks/arq.reg'; desfazer = 'tweaks/arq.undo.reg'
        }
    }
    BeforeEach {
        Reset-TestKey
        New-ItemProperty -LiteralPath $script:TestKey -Name 'Prioridade' -Value 2 -PropertyType DWord | Out-Null
        New-ItemProperty -LiteralPath $script:TestKey -Name 'Remover' -Value 9 -PropertyType DWord | Out-Null
        $backups = Get-AkariPath -Name Backups
        Get-ChildItem -LiteralPath $backups -Directory | Remove-Item -Recurse -Force
        $h = Get-AkariPath -Name History
        if (Test-Path -LiteralPath $h) { Remove-Item -LiteralPath $h }
        Remove-Variable -Name AkariSessionCache -Scope Script -ErrorAction SilentlyContinue
        Register-TestServiceMock
    }

    It 'registry: apply -> detect -> undo restores the original values (including "did not exist")' {
        (Get-AkariTweakState -Tweak @($script:Reg)).Estado | Should -Be 'nao-aplicado'
        $s = New-AkariBackupSession -Tipo aplicacao -Origem tweaks
        $r = Invoke-AkariTweak -Tweak $script:Reg -Action Apply -Session $s
        $r.Status | Should -Be 'ok' -Because $r.Erro
        $r.RequerReinicio | Should -BeTrue
        $r.Prefixo | Should -Be 'reg'
        $r.Acao | Should -Be 'aplicar'
        (Get-ItemProperty -LiteralPath $script:TestKey).Prioridade | Should -Be 6
        (Get-AkariRegistryValue -Path $script:TestKey -Name 'Remover').Existe | Should -BeFalse
        $st = Get-AkariTweakState -Tweak @($script:Reg)
        $st.Estado | Should -Be 'aplicado'
        $st.Fonte | Should -Be 'registro'
        $st.Detalhes.Count | Should -Be 3
        $id = Save-AkariBackupSession -Session $s
        $id | Should -Match '^\d{4}-\d{2}-\d{2}_\d{4}'
        Get-TestSchemaError -File (Join-Path (Get-AkariPath -Name Backups) "$id\session.json") -Schema 'backup-session.schema.json' | Should -BeNullOrEmpty

        (Invoke-AkariTweak -Tweak $script:Reg -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao)).Status | Should -Be 'pulado'

        $u = Invoke-AkariTweak -Tweak $script:Reg -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)
        $u.Status | Should -Be 'ok' -Because $u.Erro
        $u.Acao | Should -Be 'desfazer'
        (Get-ItemProperty -LiteralPath $script:TestKey).Prioridade | Should -Be 2
        (Get-ItemProperty -LiteralPath $script:TestKey).Remover | Should -Be 9
        Test-Path -LiteralPath ($script:TestKey + '\Criada') | Should -BeFalse
        (Invoke-AkariTweak -Tweak $script:Reg -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)).Status | Should -Be 'pulado'
    }

    It 'registry: undo without backup goes back to padrao with a message' {
        Set-ItemProperty -LiteralPath $script:TestKey -Name 'Prioridade' -Value 6
        [void](New-Item -Path ($script:TestKey + '\Criada') -Force)
        New-ItemProperty -LiteralPath ($script:TestKey + '\Criada') -Name 'Nova' -Value 'High' | Out-Null
        $u = Invoke-AkariTweak -Tweak $script:Reg -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)
        $u.Status | Should -Be 'ok' -Because $u.Erro
        $u.Mensagens[0] | Should -Match 'sem backup'
        (Get-ItemProperty -LiteralPath $script:TestKey).Prioridade | Should -Be 2
        (Get-ItemProperty -LiteralPath $script:TestKey).Remover | Should -Be 1
        (Get-AkariRegistryValue -Path ($script:TestKey + '\Criada') -Name 'Nova').Existe | Should -BeFalse
    }

    It 'skips undo of non reversible tweaks and of tweaks at the default' {
        $nr = ConvertTo-TestObject @{ id = 'nr'; nome = 'n'; tipo = 'registry'; reversivel = $false; reiniciar = $false; registry = @() }
        $r = Invoke-AkariTweak -Tweak $nr -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)
        $r.Status | Should -Be 'pulado'
        $r.Mensagens[0] | Should -Match 'revers'
        Remove-ItemProperty -LiteralPath $script:TestKey -Name 'Prioridade'
        $only = ConvertTo-TestObject @{ id = 'so-um'; nome = 'n'; tipo = 'registry'; reversivel = $true; reiniciar = $false; registry = @(@{ path = $script:TestKey; name = 'Prioridade'; type = 'DWord'; value = 6; padrao = @{ ausente = $true } }) }
        (Invoke-AkariTweak -Tweak $only -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)).Status | Should -Be 'pulado'
    }

    It 'fails the item and changes nothing when the backup cannot be saved' {
        Mock Save-AkariBackupSession { throw 'disco cheio' }
        $r = Invoke-AkariTweak -Tweak $script:Reg -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao)
        $r.Status | Should -Be 'erro'
        $r.Erro | Should -Match 'disco cheio'
        (Get-ItemProperty -LiteralPath $script:TestKey).Prioridade | Should -Be 2
    }

    It 'reports write failures as item errors' {
        Mock Set-AkariRegistryValue -ParameterFilter { $Name -eq 'Prioridade' } -MockWith { [pscustomobject]@{ Ok = $false; Lido = 5; Simulado = $false } }
        $r = Invoke-AkariTweak -Tweak $script:Reg -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao)
        $r.Status | Should -Be 'erro'
        $r.Erro | Should -Match 'lido 5'
        Mock Set-AkariRegistryValue -ParameterFilter { $Name -eq 'Prioridade' } -MockWith { throw 'acesso negado' }
        (Invoke-AkariTweak -Tweak $script:Reg -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao)).Erro | Should -Match 'acesso negado'
    }

    It 'simulates everything in -DryRun' {
        Initialize-AkariRuntime -DryRun -NoElevate
        try {
            $s = New-AkariBackupSession -Tipo aplicacao
            $s.Simulado | Should -BeTrue
            $r = Invoke-AkariTweak -Tweak $script:Reg -Action Apply -Session $s
            $r.Status | Should -Be 'simulado'
            $r.RequerReinicio | Should -BeFalse
            (Get-ItemProperty -LiteralPath $script:TestKey).Prioridade | Should -Be 2
            Save-AkariBackupSession -Session $s | Should -BeNullOrEmpty
            @(Get-ChildItem -LiteralPath (Get-AkariPath -Name Backups)).Count | Should -Be 0
            @(Get-TestLogLine | Where-Object { $_ -match 'OK    \[reg\] \[simulacao\] ' }).Count | Should -Be 1
        } finally { Initialize-AkariRuntime -NoElevate }
        (Invoke-AkariTweak -Tweak $script:Reg -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao) -WhatIf).Status | Should -Be 'simulado'
        (Get-ItemProperty -LiteralPath $script:TestKey).Prioridade | Should -Be 2
    }

    It 'service: apply skips missing services, undo restores startup and running state' {
        $s = New-AkariBackupSession -Tipo aplicacao
        $r = Invoke-AkariTweak -Tweak $script:Svc1 -Action Apply -Session $s
        $r.Status | Should -Be 'ok' -Because $r.Erro
        $r.Prefixo | Should -Be 'svc'
        $script:Svc.Fax.StartType | Should -Be 'Disabled'
        $script:Svc.Fax.Status | Should -Be 'Stopped'
        (Get-AkariTweakState -Tweak @($script:Svc1)).Estado | Should -Be 'aplicado'
        [void](Save-AkariBackupSession -Session $s)
        $u = Invoke-AkariTweak -Tweak $script:Svc1 -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)
        $u.Status | Should -Be 'ok' -Because $u.Erro
        $script:Svc.Fax.StartType | Should -Be 'Manual'
        $script:Svc.Fax.Status | Should -Be 'Running'
        $script:Svc.Remove('Fax')
        (Get-AkariTweakState -Tweak @($script:Svc1)).Estado | Should -Be 'desconhecido'
        (Invoke-AkariTweak -Tweak $script:Svc1 -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao)).Status | Should -Be 'pulado'
    }

    It 'service: undo without backup uses padrao' {
        $script:Svc.Fax.StartType = 'Disabled'
        (Invoke-AkariTweak -Tweak $script:Svc1 -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)).Status | Should -Be 'ok'
        $script:Svc.Fax.StartType | Should -Be 'Manual'
    }

    It 'ps1 with options: apply, switch option, undo back to the previous option, undo to none' {
        $s = New-AkariBackupSession -Tipo aplicacao
        $r = Invoke-AkariTweak -Tweak $script:Dns -Action Apply -Session $s -Opcao 'google'
        $r.Status | Should -Be 'ok' -Because $r.Erro
        $r.Opcao | Should -Be 'google'
        [void](Save-AkariBackupSession -Session $s)
        $st = Get-AkariTweakState -Tweak @($script:Dns)
        $st.Estado | Should -Be 'aplicado'
        $st.OpcaoAtiva | Should -Be 'google'
        $st.Fonte | Should -Be 'detect'
        (Invoke-AkariTweak -Tweak $script:Dns -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao) -Opcao 'google').Status | Should -Be 'pulado'
        Start-Sleep -Milliseconds 1100
        $s2 = New-AkariBackupSession -Tipo aplicacao
        (Invoke-AkariTweak -Tweak $script:Dns -Action Apply -Session $s2 -Opcao 'cloudflare').Status | Should -Be 'ok'
        [void](Save-AkariBackupSession -Session $s2)
        # The first application was never undone: the original option ('nenhuma') is kept (review PR #6)
        Get-AkariBackupOption -TweakId 'dns-teste' | Should -Be 'nenhuma'
        (Invoke-AkariTweak -Tweak $script:Dns -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)).Status | Should -Be 'ok'
        (Get-AkariRegistryValue -Path $script:TestKey -Name 'Dns').Existe | Should -BeFalse
        Get-ChildItem -LiteralPath (Get-AkariPath -Name Backups) -Directory | Remove-Item -Recurse -Force
        Remove-Variable -Name AkariSessionCache -Scope Script -ErrorAction SilentlyContinue
        $prev = New-AkariBackupSession -Tipo aplicacao
        Add-AkariBackupOption -Session $prev -TweakId 'dns-teste' -OpcaoAnterior 'google'
        [void](Save-AkariBackupSession -Session $prev)
        Set-ItemProperty -LiteralPath $script:TestKey -Name 'Dns' -Value 'cloudflare'
        (Invoke-AkariTweak -Tweak $script:Dns -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)).Status | Should -Be 'ok'
        (Get-ItemProperty -LiteralPath $script:TestKey).Dns | Should -Be 'google'
    }

    It 'ps1: an unknown option falls back to the first one; detection contradiction is an error' {
        $r = Invoke-AkariTweak -Tweak $script:Dns -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao) -Opcao 'nada'
        $r.Opcao | Should -Be 'google'
        Mock Get-AkariInternalTweakState -ParameterFilter { $true } -MockWith { [pscustomobject]@{ Id = 'dns-teste'; Estado = 'nao-aplicado'; Fonte = 'detect'; OpcaoAtiva = $null; Detalhes = @() } }
        $r = Invoke-AkariTweak -Tweak $script:Dns -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao) -Opcao 'cloudflare'
        $r.Status | Should -Be 'erro'
        $r.Erro | Should -Match 'detec'
    }

    It 'bat: exit 3010 requires a reboot, history gives the state, failures are errors' {
        (Get-AkariTweakState -Tweak @($script:Bat)).Estado | Should -Be 'desconhecido'
        $r = Invoke-AkariTweak -Tweak $script:Bat -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao)
        $r.Status | Should -Be 'ok' -Because $r.Erro
        $r.RequerReinicio | Should -BeTrue
        $r.Prefixo | Should -Be 'bat'
        [void](Add-AkariHistoryEntry -Entry ([pscustomobject]@{ Acao = 'aplicar'; Origem = 'tweaks'; Preset = $null; Ok = 1; Pulado = 0; Erro = 0; RequerReinicio = 1; Status = 'sucesso'; Itens = @($r); SessaoBackup = $null; PontoRestauracao = $null }))
        $st = Get-AkariTweakState -Tweak @($script:Bat)
        $st.Estado | Should -Be 'aplicado'
        $st.Fonte | Should -Be 'historico'
        (Invoke-AkariTweak -Tweak $script:Bat -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)).Status | Should -Be 'ok'
        $f = Invoke-AkariTweak -Tweak $script:BatFail -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao)
        $f.Status | Should -Be 'erro'
        $f.Erro | Should -Match 'c.digo 7'
    }

    It 'ps1 without detect falls back to the history like bat (22.9)' {
        $p = ConvertTo-TestObject @{ id = 'p-sem-detect'; nome = 'n'; tipo = 'ps1'; reversivel = $true; reiniciar = $false; aplicar = 'tweaks/dns.ps1'; desfazer = 'tweaks/dns.undo.ps1' }
        $s = Get-AkariTweakState -Tweak @($p)
        $s.Estado | Should -Be 'desconhecido'
        $s.Fonte | Should -Be 'nenhuma'
        Mock Get-AkariHistoryState { 'aplicado' }
        $s = Get-AkariTweakState -Tweak @($p)
        $s.Estado | Should -Be 'aplicado'
        $s.Fonte | Should -Be 'historico'
    }

    It 'regfile: apply by reg import, detect by parse, undo by value' {
        [void](New-Item -Path ($script:TestKey + '\Apagada\Filha') -Force)
        New-ItemProperty -LiteralPath ($script:TestKey + '\Apagada\Filha') -Name 'Velho' -Value 'v' | Out-Null
        (Get-AkariTweakState -Tweak @($script:RegFile)).Estado | Should -Be 'nao-aplicado'
        Mock Invoke-AkariInternalRegImport -ParameterFilter { $Path -like '*arq.reg' } -MockWith {
            [void](Set-AkariRegistryValue -Path ($script:TestKey + '\RegFile') -Name 'A' -Type DWord -Value 1)
            [void](Set-AkariRegistryValue -Path ($script:TestKey + '\RegFile') -Name 'B' -Type String -Value 'texto')
            Remove-Item -LiteralPath ($script:TestKey + '\Apagada') -Recurse -Force
            [pscustomobject]@{ Ok = $true; Simulado = $false; Erro = $null }
        }
        $s = New-AkariBackupSession -Tipo aplicacao
        $r = Invoke-AkariTweak -Tweak $script:RegFile -Action Apply -Session $s
        $r.Status | Should -Be 'ok' -Because $r.Erro
        [void](Save-AkariBackupSession -Session $s)
        (Get-AkariTweakState -Tweak @($script:RegFile)).Estado | Should -Be 'aplicado'
        (Invoke-AkariTweak -Tweak $script:RegFile -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)).Status | Should -Be 'ok'
        Test-Path -LiteralPath ($script:TestKey + '\RegFile') | Should -BeFalse
        (Get-ItemProperty -LiteralPath ($script:TestKey + '\Apagada\Filha')).Velho | Should -Be 'v'
    }

    It 'reapplying a partial tweak keeps the original value of the application not yet undone' {
        $s1 = New-AkariBackupSession -Tipo aplicacao
        (Invoke-AkariTweak -Tweak $script:Reg -Action Apply -Session $s1).Status | Should -Be 'ok'
        [void](Save-AkariBackupSession -Session $s1)
        Remove-Variable -Name AkariSessionCache -Scope Script -ErrorAction SilentlyContinue
        Set-ItemProperty -LiteralPath $script:TestKey -Name 'Prioridade' -Value 4
        (Get-AkariTweakState -Tweak @($script:Reg)).Estado | Should -Be 'parcial'
        Start-Sleep -Milliseconds 1100
        $s2 = New-AkariBackupSession -Tipo aplicacao
        (Invoke-AkariTweak -Tweak $script:Reg -Action Apply -Session $s2).Status | Should -Be 'ok'
        [void](Save-AkariBackupSession -Session $s2)
        (@($s2.Itens[0].registry) | Where-Object { $_.name -eq 'Prioridade' }).value | Should -Be 2
        (Invoke-AkariTweak -Tweak $script:Reg -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)).Status | Should -Be 'ok'
        (Get-ItemProperty -LiteralPath $script:TestKey).Prioridade | Should -Be 2
        (Get-ItemProperty -LiteralPath $script:TestKey).Remover | Should -Be 9
    }

    It 'undo removes the parent keys created by the application' {
        $deep = ConvertTo-TestObject @{ id = 'fundo'; nome = 'n'; tipo = 'registry'; reversivel = $true; reiniciar = $false
            registry = @(@{ path = "$($script:TestKey)\Pai\Filho\Neto"; name = 'V'; type = 'DWord'; value = 1; padrao = @{ ausente = $true } }, @{ path = "$($script:TestKey)\Pai\Outro"; name = 'W'; type = 'DWord'; value = 1; padrao = @{ ausente = $true } })
        }
        $s = New-AkariBackupSession -Tipo aplicacao
        (Invoke-AkariTweak -Tweak $deep -Action Apply -Session $s).Status | Should -Be 'ok'
        [void](Save-AkariBackupSession -Session $s)
        ($s.Itens[0].registry | ForEach-Object { $_.path.Substring($script:TestKey.Length) + '|' + $_.name }) -join ',' | Should -Be '\Pai|,\Pai\Filho|,\Pai\Filho\Neto|V,\Pai\Outro|W'
        Get-TestSchemaError -File (Join-Path $s.Pasta 'session.json') -Schema 'backup-session.schema.json' | Should -BeNullOrEmpty
        (Invoke-AkariTweak -Tweak $deep -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)).Status | Should -Be 'ok'
        Test-Path -LiteralPath ($script:TestKey + '\Pai') | Should -BeFalse
        Test-Path -LiteralPath $script:TestKey | Should -BeTrue
    }

    It 'regfile [-key]: records empty subkeys, verifies the removal and recreates them on undo' {
        [void](New-Item -Path ($script:TestKey + '\Apagada\Vazia') -Force)
        [void](New-Item -Path ($script:TestKey + '\Apagada\Filha') -Force)
        New-ItemProperty -LiteralPath ($script:TestKey + '\Apagada\Filha') -Name 'Velho' -Value 'v' | Out-Null
        Mock Invoke-AkariInternalRegImport -ParameterFilter { $Path -like '*arq.reg' } -MockWith {
            [void](Set-AkariRegistryValue -Path ($script:TestKey + '\RegFile') -Name 'A' -Type DWord -Value 1)
            [void](Set-AkariRegistryValue -Path ($script:TestKey + '\RegFile') -Name 'B' -Type String -Value 'texto')
            [pscustomobject]@{ Ok = $true; Simulado = $false; Erro = $null }
        }
        $r = Invoke-AkariTweak -Tweak $script:RegFile -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao)
        $r.Status | Should -Be 'erro'
        $r.Erro | Should -Match 'Apagada'
        Remove-Item -LiteralPath ($script:TestKey + '\Apagada') -Recurse -Force
        Remove-Variable -Name AkariSessionCache -Scope Script -ErrorAction SilentlyContinue
        (Invoke-AkariTweak -Tweak $script:RegFile -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)).Status | Should -Be 'ok'
        Test-Path -LiteralPath ($script:TestKey + '\Apagada\Vazia') | Should -BeTrue
        (Get-ItemProperty -LiteralPath ($script:TestKey + '\Apagada\Filha')).Velho | Should -Be 'v'
    }

    It 'regfile: verification error, undo with the undo file, error without backup and undo file' {
        Mock Invoke-AkariInternalRegImport { [pscustomobject]@{ Ok = $true; Simulado = $false; Erro = $null } }
        $r = Invoke-AkariTweak -Tweak $script:RegFile -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao)
        $r.Status | Should -Be 'erro'
        $r.Erro | Should -Match 'RegFile'
        [void](New-Item -Path ($script:TestKey + '\RegFile') -Force)
        New-ItemProperty -LiteralPath ($script:TestKey + '\RegFile') -Name 'A' -Value 1 -PropertyType DWord | Out-Null
        Get-ChildItem -LiteralPath (Get-AkariPath -Name Backups) -Directory | Remove-Item -Recurse -Force
        Remove-Variable -Name AkariSessionCache -Scope Script -ErrorAction SilentlyContinue
        $u = Invoke-AkariTweak -Tweak $script:RegFile -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)
        $u.Status | Should -Be 'ok' -Because $u.Erro
        Should -Invoke Invoke-AkariInternalRegImport -Times 1 -ParameterFilter { $Path -like '*arq.undo.reg' }
        $semUndo = ConvertTo-TestObject @{ id = 'sem-undo'; nome = 'n'; tipo = 'regfile'; reversivel = $true; reiniciar = $false; arquivo = 'tweaks/arq.reg' }
        $e = Invoke-AkariTweak -Tweak $semUndo -Action Undo -Session (New-AkariBackupSession -Tipo desfazer)
        $e.Status | Should -Be 'erro'
        $e.Erro | Should -Match 'sem backup e sem arquivo'
        Mock Invoke-AkariInternalRegImport { [pscustomobject]@{ Ok = $false; Simulado = $false; Erro = 'reg import: falhou' } }
        (Invoke-AkariTweak -Tweak $script:RegFile -Action Apply -Session (New-AkariBackupSession -Tipo aplicacao)).Erro | Should -Be 'reg import: falhou'
    }

    It 'regfile: reg import is only simulated in -DryRun (no mock needed)' {
        Initialize-AkariRuntime -DryRun -NoElevate
        try {
            $imp = & (Get-Command Invoke-AkariInternalRegImport -CommandType Function).ScriptBlock -Path (Resolve-AkariAssetPath -RelativePath 'tweaks/arq.reg')
            $imp.Simulado | Should -BeTrue
        } finally { Initialize-AkariRuntime -NoElevate }
    }
}

Describe 'Invoke-AkariTweakBatch' {
    BeforeAll {
        Initialize-TestCore
        Register-TestServiceMock
        $k = $script:TestKey
        $script:T1 = ConvertTo-TestObject @{ id = 't1'; nome = 'tweak.t1.nome'; tipo = 'registry'; risco = 'baixo'; reiniciar = $true; reversivel = $true; Ordem = 0; registry = @(@{ path = $k; name = 'T1'; type = 'DWord'; value = 1; padrao = @{ ausente = $true } }) }
        $script:T2 = ConvertTo-TestObject @{ id = 't2'; nome = 'tweak.t2.nome'; tipo = 'registry'; risco = 'medio'; reiniciar = $false; reversivel = $true; Ordem = 1; registry = @(@{ path = "$k\Sub"; name = 'T2'; type = 'String'; value = 'x'; padrao = @{ ausente = $true } }) }
        $script:T3 = ConvertTo-TestObject @{ id = 't3'; nome = 'tweak.t3.nome'; tipo = 'registry'; risco = 'alto'; reiniciar = $false; reversivel = $true; Ordem = 2; registry = @(@{ path = $k; name = 'T3'; type = 'DWord'; value = 3; padrao = @{ ausente = $true } }) }
        $script:BatchFields = 'Acao,Preset,Origem,Total,Ok,Pulado,Erro,Simulado,RequerReinicio,Cancelado,Abortado,MotivoAborto,Status,Itens,SessaoBackup,PontoRestauracao,HistoricoId'
        $script:ItemFields = 'Id,Nome,Prefixo,Acao,Status,RequerReinicio,Mensagens,Erro,Opcao,DuracaoMs'
    }
    BeforeEach {
        Reset-TestKey
        Get-ChildItem -LiteralPath (Get-AkariPath -Name Backups) -Directory | Remove-Item -Recurse -Force
        $h = Get-AkariPath -Name History
        if (Test-Path -LiteralPath $h) { Remove-Item -LiteralPath $h }
        Remove-Variable -Name AkariSessionCache -Scope Script -ErrorAction SilentlyContinue
        Mock New-AkariRestorePoint { [pscustomobject]@{ Ok = $true; Sequencia = 42; Descricao = $Description; JaExistiam = $true; BloqueadoPorPolitica = $false; Erro = $null; Simulado = $false } }
    }

    It 'applies in manifest order with restore point, backup, history and progress' {
        $job = Get-TestJob
        $b = Invoke-AkariTweakBatch -Tweak @($script:T2, $script:T1) -Action Apply -CreateRestorePoint -Preset gamer -Origem painel -Job $job
        ($b.psobject.Properties.Name -join ',') | Should -Be $script:BatchFields
        ($b.Itens[0].psobject.Properties.Name -join ',') | Should -Be $script:ItemFields
        $b.Status | Should -Be 'sucesso'
        $b.Acao | Should -Be 'aplicar'
        $b.Total | Should -Be 2
        $b.Ok | Should -Be 2
        $b.RequerReinicio | Should -Be 1
        (@($b.Itens) | ForEach-Object { $_.Id }) -join ',' | Should -Be 't1,t2'
        $b.PontoRestauracao.Sequencia | Should -Be 42
        $b.SessaoBackup | Should -Not -BeNullOrEmpty
        $b.HistoricoId | Should -Match '^\d{8}-\d{6}'
        Should -Invoke New-AkariRestorePoint -Times 1 -ParameterFilter { $Description -like 'Akari * antes de aplicar 2 itens' }
        $dir = Join-Path (Get-AkariPath -Name Backups) $b.SessaoBackup
        Get-TestSchemaError -File (Join-Path $dir 'session.json') -Schema 'backup-session.schema.json' | Should -BeNullOrEmpty
        Get-TestSchemaError -File (Get-AkariPath -Name History) -Schema 'history.schema.json' | Should -BeNullOrEmpty
        $session = Get-AkariBackupSession -Id $b.SessaoBackup
        $session.historicoId | Should -Be $b.HistoricoId
        $session.pontoRestauracao.sequencia | Should -Be 42
        $session.preset | Should -Be 'gamer'
        @($session.regExports).Count | Should -Be 1
        Test-Path -LiteralPath (Join-Path $dir '001.reg') | Should -BeTrue
        $etapas = @(Get-TestQueueData -Job $job | ForEach-Object { $_.Etapa })
        ($etapas -join ',') | Should -Be 'ponto,backup,item,itemFeito,item,itemFeito,fim'
        $lines = Get-TestLogLine
        @($lines | Where-Object { $_ -match 'INFO  Aplicando 2 itens selecionados$' }).Count | Should -Be 1
        @($lines | Where-Object { $_ -match 'INFO  Preset Gamer$' }).Count | Should -Be 1
        @($lines | Where-Object { $_ -match 'OK    2 de 2 aplicados . 0 falharam . 1 exigem rein' }).Count | Should -Be 1
        (Get-AkariLastApply).id | Should -Be $b.HistoricoId
    }

    It 'undoes in reverse order and reports partial results' {
        [void](Invoke-AkariTweakBatch -Tweak @($script:T1, $script:T2) -Action Apply)
        Mock Set-AkariRegistryValue -ParameterFilter { $Name -eq 'T1' } -MockWith { throw 'negado' }
        Mock Remove-AkariRegistryValue -ParameterFilter { $Name -eq 'T1' } -MockWith { throw 'negado' }
        $u = Invoke-AkariTweakBatch -Tweak @($script:T1, $script:T2) -Action Undo -Origem tweaks
        $u.Acao | Should -Be 'desfazer'
        (@($u.Itens) | ForEach-Object { $_.Id }) -join ',' | Should -Be 't2,t1'
        $u.Status | Should -Be 'parcial'
        $u.Erro | Should -Be 1
        @(Get-TestLogLine | Where-Object { $_ -match 'INFO  Ponto de restaura.* pulado' }).Count | Should -BeGreaterThan 0
        @(Get-TestLogLine | Where-Object { $_ -match 'AVISO 1 de 2 desfeitos . 1 falharam' }).Count | Should -Be 1
    }

    It 'continues when no new point is created but older ones exist' {
        Mock New-AkariRestorePoint { [pscustomobject]@{ Ok = $false; Sequencia = $null; Descricao = 'd'; JaExistiam = $true; BloqueadoPorPolitica = $false; Erro = $null; Simulado = $false } }
        $b = Invoke-AkariTweakBatch -Tweak @($script:T1) -Action Apply -CreateRestorePoint
        $b.Status | Should -Be 'sucesso'
        $b.PontoRestauracao | Should -BeNullOrEmpty
        @(Get-TestLogLine | Where-Object { $_ -match 'AVISO Nenhum ponto novo' }).Count | Should -Be 1
    }

    It 'aborts when the point failed and none exists' {
        Mock New-AkariRestorePoint { [pscustomobject]@{ Ok = $false; Sequencia = $null; Descricao = 'd'; JaExistiam = $false; BloqueadoPorPolitica = $false; Erro = 'VSS parado'; Simulado = $false } }
        $b = Invoke-AkariTweakBatch -Tweak @($script:T1) -Action Apply -CreateRestorePoint
        $b.Abortado | Should -BeTrue
        $b.Status | Should -Be 'erro'
        $b.MotivoAborto | Should -Match 'VSS parado'
        $b.Itens.Count | Should -Be 0
        (Get-AkariRegistryValue -Path $script:TestKey -Name 'T1').Existe | Should -BeFalse
        Test-Path -LiteralPath (Get-AkariPath -Name History) | Should -BeFalse
    }

    It 'requires a NEW point for high risk items or the extremo preset (22.5)' {
        Mock New-AkariRestorePoint { [pscustomobject]@{ Ok = $false; Sequencia = $null; Descricao = 'd'; JaExistiam = $true; BloqueadoPorPolitica = $false; Erro = $null; Simulado = $false } }
        $b = Invoke-AkariTweakBatch -Tweak @($script:T1, $script:T3) -Action Apply
        $b.Abortado | Should -BeTrue
        $b.MotivoAborto | Should -Match 'ponto de restaura'
        Should -Invoke New-AkariRestorePoint -Times 1
        (Invoke-AkariTweakBatch -Tweak @($script:T1) -Action Apply -Preset extremo).Abortado | Should -BeTrue
        (Invoke-AkariTweakBatch -Tweak @($script:T1) -Action Apply -RequireNewRestorePoint).Abortado | Should -BeTrue
        (Invoke-AkariTweakBatch -Tweak @($script:T3) -Action Undo).Abortado | Should -BeFalse
    }

    It 'stops between items when cancelled (the current item finishes)' {
        $script:CancelCalls = 0
        Mock Test-AkariAsyncCancel { $script:CancelCalls++; $script:CancelCalls -gt 1 }
        $b = Invoke-AkariTweakBatch -Tweak @($script:T1, $script:T2) -Action Apply -Job (Get-TestJob)
        $b.Cancelado | Should -BeTrue
        $b.Status | Should -Be 'cancelado'
        $b.Itens.Count | Should -Be 1
        @(Get-TestLogLine | Where-Object { $_ -match 'Cancelado depois de 1 de 2' }).Count | Should -Be 1
        (Get-AkariHistory -Last 1).status | Should -Be 'cancelado'
    }

    It 'writes nothing to backups or history in -DryRun and returns simulado' {
        Mock New-AkariRestorePoint { [pscustomobject]@{ Ok = $false; Sequencia = $null; Descricao = 'd'; JaExistiam = $false; BloqueadoPorPolitica = $false; Erro = $null; Simulado = $true } }
        Initialize-AkariRuntime -DryRun -NoElevate
        try {
            $b = Invoke-AkariTweakBatch -Tweak @($script:T1, $script:T3) -Action Apply -CreateRestorePoint
        } finally { Initialize-AkariRuntime -NoElevate }
        $b.Status | Should -Be 'simulado'
        $b.Simulado | Should -Be 2
        $b.RequerReinicio | Should -Be 0
        $b.SessaoBackup | Should -BeNullOrEmpty
        $b.HistoricoId | Should -BeNullOrEmpty
        @(Get-ChildItem -LiteralPath (Get-AkariPath -Name Backups)).Count | Should -Be 0
        Test-Path -LiteralPath (Get-AkariPath -Name History) | Should -BeFalse
        (Get-AkariRegistryValue -Path $script:TestKey -Name 'T1').Existe | Should -BeFalse
    }

    It 'returns simulado with -WhatIf' {
        $b = Invoke-AkariTweakBatch -Tweak @($script:T1) -Action Apply -WhatIf
        $b.Status | Should -Be 'simulado'
        (Get-AkariRegistryValue -Path $script:TestKey -Name 'T1').Existe | Should -BeFalse
    }

    It 'does not write the session nor history when everything was skipped' {
        [void](Invoke-AkariTweakBatch -Tweak @($script:T1) -Action Apply)
        $before = @(Get-AkariHistory).Count
        $b = Invoke-AkariTweakBatch -Tweak @($script:T1) -Action Apply
        $b.Pulado | Should -Be 1
        $b.Status | Should -Be 'sucesso'
        $b.SessaoBackup | Should -BeNullOrEmpty
        @(Get-AkariHistory).Count | Should -Be $before
    }

    It 'a cleanup (no undo, no detect) runs every time; with an undo, the history says it is already applied' {
        Write-TestAsset -Rel 'tweaks\limpa.ps1' -Text "Write-Output '[OK] limpo'`r`nexit 0"
        $c = ConvertTo-TestObject @{ id = 'limpa'; nome = 'n'; tipo = 'ps1'; risco = 'baixo'; reversivel = $false; reiniciar = $false; aplicar = 'tweaks/limpa.ps1' }
        $u = ConvertTo-TestObject @{ id = 'com-undo'; nome = 'n'; tipo = 'ps1'; risco = 'baixo'; reversivel = $true; reiniciar = $false; aplicar = 'tweaks/limpa.ps1'; desfazer = 'tweaks/limpa.ps1' }
        [void](Invoke-AkariTweakBatch -Tweak @($c, $u) -Action Apply)
        $b = Invoke-AkariTweakBatch -Tweak @($c, $u) -Action Apply
        (@($b.Itens | ForEach-Object { '{0}={1}' -f $_.Id, $_.Status }) -join ',') | Should -Be 'limpa=ok,com-undo=pulado'
    }

    It 'warns when a key export fails and aborts on unexpected errors' {
        Mock Export-AkariRegistryKey { throw 'export falhou' }
        (Invoke-AkariTweakBatch -Tweak @($script:T1) -Action Apply).Status | Should -Be 'sucesso'
        @(Get-TestLogLine | Where-Object { $_ -match 'AVISO \[reg\] .*export falhou' }).Count | Should -Be 1
        Mock New-AkariBackupSession { throw 'inesperado' }
        $b = Invoke-AkariTweakBatch -Tweak @($script:T2) -Action Apply
        $b.Abortado | Should -BeTrue
        $b.MotivoAborto | Should -Be 'inesperado'
    }

    It 'status rules of 9.2' {
        $base = @{ Abortado = $false; Cancelado = $false; Ok = 0; Pulado = 0; Erro = 0; Simulado = 0 }
        $o = [pscustomobject]$base; $o.Erro = 2; Get-AkariInternalBatchStatus -Batch $o | Should -Be 'erro'
        $o = [pscustomobject]$base; $o.Erro = 1; $o.Pulado = 1; Get-AkariInternalBatchStatus -Batch $o | Should -Be 'parcial'
        $o = [pscustomobject]$base; $o.Pulado = 3; Get-AkariInternalBatchStatus -Batch $o | Should -Be 'sucesso'
        $o = [pscustomobject]$base; $o.Simulado = 3; Get-AkariInternalBatchStatus -Batch $o | Should -Be 'simulado'
    }
}

Describe 'Get-AkariUndoAllCandidate and Invoke-AkariScript' {
    BeforeAll {
        Initialize-TestCore
        Write-TestAsset -Rel 'scripts\ok.ps1' -Text "param([string]`$Acao)`r`nWrite-Output ('acao ' + `$Acao)`r`nexit 0"
        Write-TestAsset -Rel 'scripts\falha.ps1' -Text 'exit 4'
        Write-TestAsset -Rel 'scripts\eco.cmd' -Text "@echo off`r`necho cmd %1`r`nexit /b 3010"
    }
    BeforeEach {
        Reset-TestKey
        $h = Get-AkariPath -Name History
        if (Test-Path -LiteralPath $h) { Remove-Item -LiteralPath $h }
    }

    It 'lists visible reversible tweaks that are applied, partial or applied by history' {
        $k = $script:TestKey
        New-ItemProperty -LiteralPath $k -Name 'A' -Value 1 -PropertyType DWord | Out-Null
        $a = ConvertTo-TestObject @{ id = 'a'; nome = 'n'; tipo = 'registry'; reversivel = $true; reiniciar = $false; registry = @(@{ path = $k; name = 'A'; type = 'DWord'; value = 1; padrao = @{ ausente = $true } }) }
        $n = ConvertTo-TestObject @{ id = 'n'; nome = 'n'; tipo = 'registry'; reversivel = $true; reiniciar = $false; registry = @(@{ path = $k; name = 'N'; type = 'DWord'; value = 1; padrao = @{ ausente = $true } }) }
        $hid = ConvertTo-TestObject @{ id = 'oculto'; nome = 'n'; tipo = 'registry'; reversivel = $true; reiniciar = $false; Visivel = $false; registry = @(@{ path = $k; name = 'A'; type = 'DWord'; value = 1; padrao = @{ ausente = $true } }) }
        $nr = ConvertTo-TestObject @{ id = 'nr'; nome = 'n'; tipo = 'registry'; reversivel = $false; reiniciar = $false; registry = @(@{ path = $k; name = 'A'; type = 'DWord'; value = 1; padrao = @{ ausente = $true } }) }
        $bat = ConvertTo-TestObject @{ id = 'b'; nome = 'n'; tipo = 'ps1'; reversivel = $true; reiniciar = $false; aplicar = 'tweaks/x.ps1'; desfazer = 'tweaks/x.ps1' }
        Mock Get-AkariHistoryState -ParameterFilter { $TweakId -eq 'b' } -MockWith { 'aplicado' }
        @(Get-AkariUndoAllCandidate -Tweak @($a, $n, $hid, $nr, $bat) | ForEach-Object { $_.id }) -join ',' | Should -Be 'a,b'
        $script:CancelCalls = 0
        Mock Test-AkariAsyncCancel { $true }
        @(Get-AkariUndoAllCandidate -Tweak @($a) -Job (Get-TestJob)).Count | Should -Be 0
    }

    It 'runs a script with arguments and records the history' {
        $s = ConvertTo-TestObject @{ id = 'limpar'; arquivo = 'scripts/ok.ps1'; descricao = 'd'; risco = 'baixo'; reiniciar = $true; reversivel = $false; secao = 'manutencao'; argumentos = @('-Acao', 'Limpar'); timeoutSeg = 60 }
        $r = Invoke-AkariScript -Script $s
        $r.Status | Should -Be 'ok' -Because $r.Erro
        $r.Acao | Should -Be 'script'
        $r.Nome | Should -Be 'ok.ps1'
        $r.RequerReinicio | Should -BeTrue
        @(Get-TestLogLine | Where-Object { $_ -match 'INFO  \[ps1\] acao Limpar$' }).Count | Should -Be 1
        $h = @(Get-AkariHistory)
        $h[-1].acao | Should -Be 'script'
        $h[-1].origem | Should -Be 'scripts'
        Get-TestSchemaError -File (Get-AkariPath -Name History) -Schema 'history.schema.json' | Should -BeNullOrEmpty
    }

    It 'reports failures, runs .cmd files and simulates in -DryRun' {
        $f = ConvertTo-TestObject @{ id = 'falha'; arquivo = 'scripts/falha.ps1'; nome = 'script.falha.nome'; descricao = 'd'; risco = 'baixo'; reiniciar = $false; reversivel = $false; secao = 'scripts' }
        $r = Invoke-AkariScript -Script $f
        $r.Status | Should -Be 'erro'
        $r.Erro | Should -Match 'c.digo 4'
        (Get-AkariHistory -Last 1).status | Should -Be 'erro'
        $c = ConvertTo-TestObject @{ id = 'eco'; arquivo = 'scripts/eco.cmd'; descricao = 'd'; risco = 'baixo'; reiniciar = $false; reversivel = $false; secao = 'scripts'; argumentos = @('X') }
        $rc = Invoke-AkariScript -Script $c
        $rc.Prefixo | Should -Be 'bat'
        $rc.RequerReinicio | Should -BeTrue
        @(Get-TestLogLine | Where-Object { $_ -match '\[bat\] cmd X$' }).Count | Should -Be 1
        $bad = ConvertTo-TestObject @{ id = 'ruim'; arquivo = 'scripts/falha.ps1'; descricao = 'd'; risco = 'baixo'; reiniciar = $false; reversivel = $false; secao = 'scripts'; argumentos = @('a b') }
        $rb = Invoke-AkariScript -Script $bad
        $rb.Status | Should -Be 'erro'
        $rb.Erro | Should -Match 'invalid argument'
        $miss = ConvertTo-TestObject @{ id = 'm'; arquivo = '../fora.ps1'; descricao = 'd'; risco = 'baixo'; reiniciar = $false; reversivel = $false; secao = 'scripts' }
        (Invoke-AkariScript -Script $miss).Status | Should -Be 'erro'
        $count = @(Get-AkariHistory).Count
        Initialize-AkariRuntime -DryRun -NoElevate
        try { (Invoke-AkariScript -Script $f).Status | Should -Be 'simulado' } finally { Initialize-AkariRuntime -NoElevate }
        (Invoke-AkariScript -Script $f -WhatIf).Status | Should -Be 'simulado'
        @(Get-AkariHistory).Count | Should -Be $count
    }

    It 'reports script timeouts' {
        Write-TestAsset -Rel 'scripts\lento.ps1' -Text 'Start-Sleep -Seconds 30'
        $s = ConvertTo-TestObject @{ id = 'lento'; arquivo = 'scripts/lento.ps1'; descricao = 'd'; risco = 'baixo'; reiniciar = $false; reversivel = $false; secao = 'scripts'; timeoutSeg = 1 }
        $r = Invoke-AkariScript -Script $s
        $r.Status | Should -Be 'erro'
        $r.Erro | Should -Match '1 s'
    }
}
