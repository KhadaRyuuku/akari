#Requires -Version 5.1
# Pester 5 - end to end: every preset of the REAL config/tweaks.json applied, detected and undone.
# Safety: every registry path is rewritten to HKCU:\Software\AkariTest\<hive>\... before anything
# runs (and Register-TestSafetyMock throws on a write outside that key), services live in an
# in-memory table, the restore point is mocked. The ps1 tweaks are not run here: they only run
# inside Windows Sandbox (tests/sandbox).

BeforeDiscovery {
    $script:PresetCases = @(
        @{ Preset = 'seguro' }
        @{ Preset = 'gamer' }
        @{ Preset = 'extremo' }
        @{ Preset = 'todos' }
    )
}

BeforeAll {
    . (Join-Path (Split-Path -Parent $PSScriptRoot) 'core\_CoreTestHelper.ps1')
    Register-TestSafetyMock

    function Get-TestJson {
        param([Parameter(Mandatory)][string]$Name)
        [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot ('config\' + $Name)), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    }

    function ConvertTo-TestPath {
        # HKLM:\X -> HKCU:\Software\AkariTest\HKLM\X
        param([Parameter(Mandatory)][string]$Path)
        if ($Path -cnotmatch '^(HKLM|HKCU):\\(.+)\z') { throw ('unexpected registry path: ' + $Path) }
        return ('{0}\{1}\{2}' -f $script:TestKey, $Matches[1], $Matches[2])
    }

    function Get-TestTweak {
        # Real tweaks of the preset ('todos' = every one) of the types this test can run, redirected
        param([Parameter(Mandatory)][string]$Preset)
        $all = @((Get-TestJson -Name 'tweaks.json').tweaks)
        $ids = $null
        if ($Preset -ne 'todos') { $ids = @(@((Get-TestJson -Name 'presets.json').presets) | Where-Object { $_.id -eq $Preset } | ForEach-Object { $_.itens }) }
        for ($i = 0; $i -lt $all.Count; $i++) {
            $t = $all[$i]
            if ($null -ne $ids -and $ids -notcontains $t.id) { continue }
            if (@('registry', 'service') -notcontains $t.tipo) { continue }
            if ($t.tipo -eq 'registry') { foreach ($e in $t.registry) { $e.path = ConvertTo-TestPath -Path $e.path } }
            $t | Add-Member -NotePropertyName Ordem -NotePropertyValue $i
            $t
        }
    }

    function Get-TestSnapshot {
        # Every key ('key|' -> '(key)') and value ('key|name' -> 'kind:data') under the test key
        $map = @{}
        $stack = New-Object System.Collections.Stack
        $stack.Push('Software\AkariTest')
        while ($stack.Count -gt 0) {
            $path = [string]$stack.Pop()
            $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($path)
            if ($null -eq $key) { continue }
            $map[($path + '|(key)').ToLowerInvariant()] = '(key)'
            try {
                foreach ($n in $key.GetValueNames()) {
                    $v = $key.GetValue($n, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    $map[($path + '|' + $n).ToLowerInvariant()] = '{0}:{1}' -f $key.GetValueKind($n), (@($v) -join ',')
                }
                foreach ($s in $key.GetSubKeyNames()) { $stack.Push($path + '\' + $s) }
            } finally { $key.Close() }
        }
        return $map
    }

    function Compare-TestSnapshot {
        # Differences as text ('' = equal)
        param([hashtable]$Before, [hashtable]$After)
        $diff = New-Object System.Collections.Generic.List[string]
        foreach ($k in $Before.Keys) {
            if (-not $After.ContainsKey($k)) { $diff.Add('missing ' + $k) }
            elseif ($After[$k] -cne $Before[$k]) { $diff.Add(('{0}: {1} -> {2}' -f $k, $Before[$k], $After[$k])) }
        }
        foreach ($k in $After.Keys) { if (-not $Before.ContainsKey($k)) { $diff.Add('left behind ' + $k + ' = ' + $After[$k]) } }
        return ($diff -join '; ')
    }

    function Initialize-TestStart {
        # Starting point of each registry value, in turns: key absent; other data; only a neighbour value
        param([object[]]$Tweak)
        $seen = @{}
        $i = 0
        foreach ($e in @($Tweak | Where-Object { $_.tipo -eq 'registry' } | ForEach-Object { $_.registry })) {
            $id = ($e.path + '|' + $e.name).ToLowerInvariant()
            if ($seen.ContainsKey($id)) { continue }
            $seen[$id] = $true
            $sub = $e.path.Substring('HKCU:\'.Length)
            switch ($i % 3) {
                1 {
                    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($sub)
                    if ($e.type -eq 'DWord') { $key.SetValue($e.name, 4242, [Microsoft.Win32.RegistryValueKind]::DWord) }
                    else { $key.SetValue($e.name, 'antes', [Microsoft.Win32.RegistryValueKind]::String) }
                    $key.Close()
                }
                2 {
                    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($sub)
                    $key.SetValue('AkariVizinho', 7, [Microsoft.Win32.RegistryValueKind]::DWord)
                    $key.Close()
                }
            }
            $i++
        }
    }

    function Register-TestServiceTable {
        # In-memory services: every service of the tweaks exists, with a startup that is not the target
        param([object[]]$Tweak)
        $script:Svc = @{}
        $i = 0
        foreach ($s in @($Tweak | Where-Object { $_.tipo -eq 'service' } | ForEach-Object { $_.servicos })) {
            if ($script:Svc.ContainsKey($s.nome)) { continue }
            $start = 'Manual'
            if ($s.startup -eq 'Manual') { $start = 'Automatic' }
            $status = 'Stopped'
            if ($i % 2 -eq 0) { $status = 'Running' }
            $script:Svc[$s.nome] = @{ StartType = $start; Status = $status; Delayed = $false }
            $i++
        }
    }

    function Get-TestServiceText {
        return (@($script:Svc.Keys | Sort-Object | ForEach-Object { '{0}={1}/{2}/{3}' -f $_, $script:Svc[$_].StartType, $script:Svc[$_].Status, $script:Svc[$_].Delayed }) -join '; ')
    }

    Mock Get-Service {
        $n = [string]@($Name)[0]
        if ($script:Svc.ContainsKey($n)) { [pscustomobject]@{ Name = $n; StartType = $script:Svc[$n].StartType; Status = $script:Svc[$n].Status } }
    }
    Mock Set-Service { $script:Svc[$Name].StartType = [string]$StartupType; $script:Svc[$Name].Delayed = $false }
    Mock Stop-Service { $script:Svc[[string]@($Name)[0]].Status = 'Stopped' }
    Mock Start-Service { $script:Svc[[string]@($Name)[0]].Status = 'Running' }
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
    Mock New-AkariRestorePoint { [pscustomobject]@{ Ok = $true; Sequencia = 42; Descricao = $Description; JaExistiam = $true; BloqueadoPorPolitica = $false; Erro = $null; Simulado = $false } }
}

AfterAll {
    Remove-TestKey
}

Describe 'Preset <Preset>: apply, detect, undo' -ForEach $script:PresetCases {
    BeforeAll {
        Initialize-TestCore
        Reset-TestKey
        $script:Tweaks = @(Get-TestTweak -Preset $Preset)
        Initialize-TestStart -Tweak $script:Tweaks
        Register-TestServiceTable -Tweak $script:Tweaks
        $script:Before = Get-TestSnapshot
        $script:ServicesBefore = Get-TestServiceText
        $script:BatchArgs = @{}
        if ($Preset -ne 'todos') { $script:BatchArgs['Preset'] = $Preset }
    }

    It 'has something to run, all of it inside the test key' {
        $script:Tweaks.Count | Should -BeGreaterThan 0
        $script:Tweaks | Where-Object { $_.tipo -eq 'registry' } | ForEach-Object { $_.registry } | ForEach-Object { $_.path | Should -BeLike 'HKCU:\Software\AkariTest\*' }
    }

    It 'applies every item without an error' {
        $extra = $script:BatchArgs
        $script:Applied = Invoke-AkariTweakBatch -Tweak $script:Tweaks -Action Apply -CreateRestorePoint @extra
        @($script:Applied.Itens | Where-Object { $_.Status -eq 'erro' } | ForEach-Object { '{0}: {1}' -f $_.Id, $_.Erro }) -join '; ' | Should -BeNullOrEmpty
        $script:Applied.Status | Should -Be 'sucesso'
        $script:Applied.Total | Should -Be $script:Tweaks.Count
    }

    It 'detects every item as applied and writes the manifest values' {
        # Only when every tweak runs together: FilterKeys on (fast repeat) and off (accessibility
        # shortcuts) are alternatives by design, so the later one wins and the other is 'parcial'
        $expected = $null
        if ($Preset -eq 'todos') { $expected = 'acessibilidade-atalhos-off=parcial' }
        @(Get-AkariTweakState -Tweak $script:Tweaks | Where-Object { $_.Estado -ne 'aplicado' } | ForEach-Object { '{0}={1}' -f $_.Id, $_.Estado }) -join '; ' | Should -Be ([string]$expected)
        Compare-TestSnapshot -Before $script:Before -After (Get-TestSnapshot) | Should -Not -BeNullOrEmpty
    }

    It 'undoes every item and the registry and the services are exactly as before' {
        $undo = Invoke-AkariTweakBatch -Tweak $script:Tweaks -Action Undo
        @($undo.Itens | Where-Object { $_.Status -eq 'erro' } | ForEach-Object { '{0}: {1}' -f $_.Id, $_.Erro }) -join '; ' | Should -BeNullOrEmpty
        $undo.Status | Should -Be 'sucesso'
        Compare-TestSnapshot -Before $script:Before -After (Get-TestSnapshot) | Should -BeNullOrEmpty
        Get-TestServiceText | Should -Be $script:ServicesBefore
    }

    It 'after the undo nothing is detected as applied' {
        @(Get-AkariTweakState -Tweak $script:Tweaks | Where-Object { $_.Estado -eq 'aplicado' } | ForEach-Object { $_.Id }) -join '; ' | Should -BeNullOrEmpty
    }
}
