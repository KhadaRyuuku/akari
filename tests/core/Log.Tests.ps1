#Requires -Version 5.1
# Pester 5 - src/core/Log.ps1 (ARCHITECTURE 6, 13.3)

BeforeAll {
    . (Join-Path $PSScriptRoot '_CoreTestHelper.ps1')
    Register-TestSafetyMock
    $script:LineRx = '^(?<hora>\d{2}:\d{2}:\d{2}\.\d{3}) (?<nivel>INFO|OK|AVISO|ERRO)\s+(?:\[(?<prefixo>reg|ps1|bat|svc|app|winget|gpu)\] )?(?<sim>\[simulacao\] )?(?<msg>.*)$'
}

Describe 'Write-AkariLog (UI mode)' {
    BeforeEach { Initialize-TestCore }

    It 'writes the exact line format to a UTF-8 file with BOM and CRLF' {
        Write-AkariLog -Level OK -Message 'Plano de energia' -Prefix ps1
        Write-AkariLog -Level AVISO -Message 'resumo'
        Write-AkariLog -Level INFO -Message 'simulado' -Prefix reg -Simulado
        Write-AkariLog -Level ERRO -Message ("linha 1`r`nlinha 2")
        $file = Get-AkariLogFile
        $file | Should -Match ('akari_' + (Get-Date).ToString('yyyyMMdd') + '\.log$')
        $bytes = [System.IO.File]::ReadAllBytes($file)
        $bytes[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
        $text = [System.Text.Encoding]::UTF8.GetString($bytes, 3, $bytes.Length - 3)
        ([regex]::Matches($text, "`r`n")).Count | Should -Be 4
        $lines = Get-TestLogLine
        $lines.Count | Should -Be 4
        foreach ($l in $lines) { $l | Should -Match $script:LineRx }
        $lines[0] | Should -Match '^\d{2}:\d{2}:\d{2}\.\d{3} OK    \[ps1\] Plano de energia$'
        $lines[1] | Should -Match '^\S+ AVISO resumo$'
        $lines[2] | Should -Match '^\S+ INFO  \[reg\] \[simulacao\] simulado$'
        $lines[3] | Should -Match '^\S+ ERRO  linha 1 linha 2$'
    }

    It 'appends without a second BOM' {
        Write-AkariLog -Level INFO -Message 'a'
        Initialize-AkariLog
        Write-AkariLog -Level INFO -Message 'b'
        $bytes = [System.IO.File]::ReadAllBytes((Get-AkariLogFile))
        $count = 0
        for ($i = 0; $i -lt $bytes.Length - 2; $i++) { if ($bytes[$i] -eq 0xEF -and $bytes[$i + 1] -eq 0xBB -and $bytes[$i + 2] -eq 0xBF) { $count++ } }
        $count | Should -Be 1
    }

    It 'keeps the session entries in memory as BindableItem rows' {
        Write-AkariLog -Level OK -Message 'antes do tipo' -Prefix svc
        Initialize-AkariNativeType
        Write-AkariLog -Level ERRO -Message 'depois do tipo'
        $col = Get-AkariLogEntry
        $col.GetType().Name | Should -Be 'ObservableCollection`1'
        $col.Count | Should -Be 2
        foreach ($e in $col) { $e.GetType().FullName | Should -Be 'Akari.BindableItem' }
        $col[0]['Nivel'] | Should -Be 'OK'
        $col[0]['Prefixo'] | Should -Be 'svc'
        $col[0]['NivelRotulo'] | Should -Be 'OK'
        $col[1]['Mensagem'] | Should -Be 'depois do tipo'
        $col[1]['Texto'] | Should -Match $script:LineRx
        $col[1]['Simulado'] | Should -BeFalse
    }

    It 'filters the text by level and exports with BOM' {
        Write-AkariLog -Level INFO -Message 'i1'
        Write-AkariLog -Level ERRO -Message 'e1'
        Write-AkariLog -Level OK -Message 'o1'
        $t = Get-AkariLogText -Level ERRO, OK
        ($t -split "`r`n").Count | Should -Be 2
        $t | Should -Not -Match 'i1'
        (Get-AkariLogText) -split "`r`n" | Should -HaveCount 3
        $out = Join-Path $TestDrive 'export.txt'
        Export-AkariLog -Path $out -Level ERRO
        $bytes = [System.IO.File]::ReadAllBytes($out)
        $bytes[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
        [System.IO.File]::ReadAllText($out) | Should -Match 'e1'
        @(Get-TestLogLine | Where-Object { $_ -like '*export.txt*' }).Count | Should -Be 1
    }

    It 'Export-AkariLog honors -WhatIf and reports failures' {
        $out = Join-Path $TestDrive 'whatif.txt'
        Export-AkariLog -Path $out -WhatIf
        Test-Path -LiteralPath $out | Should -BeFalse
        { Export-AkariLog -Path (Join-Path $TestDrive 'missing\dir\x.txt') } | Should -Throw
        @(Get-TestLogLine | Where-Object { $_ -match ' ERRO ' }).Count | Should -Be 1
    }

    It 'adds worker entries to memory only' {
        $before = @(Get-TestLogLine).Count
        Add-AkariLogEntry -Entry ([pscustomobject]@{ Hora = '10:00:00.000'; Nivel = 'OK'; NivelRotulo = 'OK'; Prefixo = $null; Simulado = $false; Mensagem = 'do worker'; Texto = '10:00:00.000 OK    do worker'; Data = (Get-Date) })
        @(Get-TestLogLine).Count | Should -Be $before
        (Get-AkariLogText) | Should -Match 'do worker'
    }

    It 'caps the in-memory collection' {
        $script:AkariLogState.MaxEntries = 3
        1..5 | ForEach-Object { Write-AkariLog -Level INFO -Message ('m' + $_) }
        $col = Get-AkariLogEntry
        $col.Count | Should -Be 3
        (Get-AkariLogText) | Should -Match 'm5'
        (Get-AkariLogText) | Should -Not -Match 'm1'
    }

    It 'reports the session start' {
        (Get-AkariLogSessionStart) | Should -BeOfType [datetime]
        ((Get-Date) - (Get-AkariLogSessionStart)).TotalMinutes | Should -BeLessThan 5
    }

    It 'flushes lines produced before the log started' {
        Add-AkariInternalPendingLog -Level AVISO -Key 'log.msg.dataRoot.ignorado' -Arguments @('X:\pasta')
        Initialize-AkariLog
        @(Get-TestLogLine | Where-Object { $_ -match 'AVISO .*X:\\pasta' }).Count | Should -Be 1
    }
}

Describe 'Write-AkariLog (worker mode and edge cases)' {
    BeforeEach { Initialize-TestCore }

    It 'writes the file and enqueues Kind=log without a collection' {
        $sync = [hashtable]::Synchronized(@{ Queue = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'); LogLock = [object]::new() })
        Initialize-AkariLog -Sync $sync -Worker
        Write-AkariLog -Level OK -Message 'no worker' -Prefix winget
        $msg = $null
        $sync.Queue.TryDequeue([ref]$msg) | Should -BeTrue
        $msg.Kind | Should -Be 'log'
        $msg.Data.Mensagem | Should -Be 'no worker'
        $msg.Data.Prefixo | Should -Be 'winget'
        @(Get-TestLogLine | Where-Object { $_ -match '\[winget\] no worker$' }).Count | Should -Be 1
        (Get-AkariLogEntry).Count | Should -Be 0
        Get-AkariLogText | Should -Be ''
        Add-AkariLogEntry -Entry $msg.Data
        (Get-AkariLogEntry).Count | Should -Be 0
    }

    It 'does nothing before Initialize-AkariLog and never throws' {
        Remove-Variable -Name AkariLogState -Scope Script
        { Write-AkariLog -Level INFO -Message 'x' } | Should -Not -Throw
        (Get-AkariLogEntry).Count | Should -Be 0
        (Get-AkariLogSessionStart) | Should -BeOfType [datetime]
        Get-AkariLogFile | Should -Match 'akari_\d{8}\.log$'
    }

    It 'survives a locked file' {
        $file = Get-AkariLogFile
        Write-AkariLog -Level INFO -Message 'primeira'
        $fs = [System.IO.File]::Open($file, 'Open', 'ReadWrite', 'None')
        try {
            { Write-AkariLog -Level INFO -Message 'bloqueada' } | Should -Not -Throw
        } finally {
            $fs.Dispose()
        }
        (Get-AkariLogText) | Should -Match 'bloqueada'
    }

    It 'deletes log files older than the retention' {
        $logs = Get-AkariPath -Name Logs
        $old = Join-Path $logs ('akari_' + (Get-Date).AddDays(-40).ToString('yyyyMMdd') + '.log')
        $recent = Join-Path $logs ('akari_' + (Get-Date).AddDays(-3).ToString('yyyyMMdd') + '.log')
        $odd = Join-Path $logs 'akari_odd.log'
        foreach ($f in @($old, $recent, $odd)) { Write-TestFile -Path $f -Text 'x' }
        (Get-Item -LiteralPath $odd).LastWriteTime = (Get-Date).AddDays(-60)
        Initialize-AkariLog -RetentionDays 30
        Test-Path -LiteralPath $old | Should -BeFalse
        Test-Path -LiteralPath $odd | Should -BeFalse
        Test-Path -LiteralPath $recent | Should -BeTrue
    }
}

Describe 'ConvertFrom-AkariLogLine' {
    It 'parses <Line>' -ForEach @(
        @{ Line = '10:42:10.512 OK    [ps1] Plano de energia'; Nivel = 'OK'; Prefixo = 'ps1'; Sim = $false; Msg = 'Plano de energia' }
        @{ Line = '10:42:11.530 AVISO 10 de 12 aplicados'; Nivel = 'AVISO'; Prefixo = $null; Sim = $false; Msg = '10 de 12 aplicados' }
        @{ Line = '10:42:11.530 INFO  [reg] [simulacao] HKCU:\x = 1'; Nivel = 'INFO'; Prefixo = 'reg'; Sim = $true; Msg = 'HKCU:\x = 1' }
        @{ Line = "10:42:11.530 ERRO  [simulacao] falhou`r`n"; Nivel = 'ERRO'; Prefixo = $null; Sim = $true; Msg = 'falhou' }
    ) {
        $r = ConvertFrom-AkariLogLine -Line $Line
        $r.Hora | Should -Match '^\d{2}:\d{2}:\d{2}\.\d{3}$'
        $r.Nivel | Should -Be $Nivel
        $r.Prefixo | Should -Be $Prefixo
        $r.Simulado | Should -Be $Sim
        $r.Mensagem | Should -Be $Msg
    }

    It 'returns $null for other text' {
        ConvertFrom-AkariLogLine -Line 'qualquer coisa' | Should -BeNullOrEmpty
        ConvertFrom-AkariLogLine -Line '' | Should -BeNullOrEmpty
    }
}
