#Requires -Version 5.1
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Test bodies and fakes keep the contract signatures (param($Job, $Arguments), OnDone/OnProgress, event handlers) without using every parameter.')]
param()
# Pester 5 - src/core/Async.ps1 (ARCHITECTURE 11, 13.8, 22.4) with REAL runspaces.
# The worker bodies only log, send progress, sleep or throw: nothing touches Windows.

BeforeAll {
    . (Join-Path $PSScriptRoot '_CoreTestHelper.ps1')
    Register-TestSafetyMock
    Initialize-TestCore
    $script:Sync = Initialize-AkariAsync -ModulePath $script:CoreFiles -AppRoot $script:TestApp -DataRoot $script:TestData -Language 'pt-BR' -NoDispatcher
}

AfterAll { Stop-AkariAsyncAll -TimeoutSeconds 2 }

Describe 'Initialize-AkariAsync' {
    It 'creates the synchronized $AkariSync of section 11' {
        $script:Sync.GetType().Name | Should -Be 'SyncHashtable'
        $script:Sync.Queue.GetType().Name | Should -Be 'ConcurrentQueue`1'
        $script:Sync.Cancel.GetType().Name | Should -Be 'ConcurrentDictionary`2'
        $script:Sync.ModulePaths.Count | Should -Be $script:CoreFiles.Count
        $script:Sync.Language | Should -Be 'pt-BR'
        $script:Sync.DryRun | Should -BeFalse
        [object]::ReferenceEquals($script:Sync.LogLock, (Get-AkariInternalLogLock)) | Should -BeTrue
        $script:AkariAsyncState.Pool.GetMaxRunspaces() | Should -Be 6
    }

    It 'rejects missing worker modules' {
        { Initialize-AkariAsync -ModulePath @('C:\nao\existe.ps1') -AppRoot $script:TestApp -DataRoot $script:TestData -Language 'pt-BR' -NoDispatcher } | Should -Throw '*not found*'
    }
}

Describe 'Jobs in real runspaces' {
    It 'runs a job that sends progress, logs and returns data' {
        $script:Progress = New-Object 'System.Collections.Generic.List[object]'
        $script:DoneResult = $null
        $h = Invoke-AkariAsync -Name 'progresso' -Arguments @{ N = 3 } -ScriptBlock {
            param($Job, $Arguments)
            for ($i = 1; $i -le $Arguments.N; $i++) { Send-AkariAsyncProgress -Job $Job -Data @{ Indice = $i } }
            Write-AkariLog -Level OK -Message ('do worker ' + (Get-AkariText -Key 'comum.ok'))
            [pscustomobject]@{ Soma = 1 + 2; DryRun = (Get-AkariRuntime).DryRun; Dados = (Get-AkariPath -Name DataRoot) }
        } -OnProgress { param($Data, $Handle) $script:Progress.Add($Data) } -OnDone { param($Result, $Handle) $script:DoneResult = $Result }
        $h.State | Should -Be 'Running'
        $h.Exclusive | Should -BeFalse
        $r = Wait-AkariAsync -Handle $h -TimeoutSeconds 60
        $r.Status | Should -Be 'Completed'
        $r.Name | Should -Be 'progresso'
        $r.Id | Should -Be $h.Id
        $r.Output[0].Soma | Should -Be 3
        $r.Output[0].Dados | Should -Be $script:TestData
        $r.DurationMs | Should -BeGreaterThan -1
        $h.State | Should -Be 'Completed'
        $h.Result.Status | Should -Be 'Completed'
        ($script:Progress | ForEach-Object { $_.Indice }) -join ',' | Should -Be '1,2,3'
        $script:DoneResult.Name | Should -Be 'progresso'
        (Get-AkariLogText) | Should -Match 'OK    do worker OK'
        @(Get-TestLogLine | Where-Object { $_ -match 'do worker OK$' }).Count | Should -Be 1
    }

    It 'reports a throwing job as Failed and logs the error' {
        $h = Invoke-AkariAsync -Name 'lanca' -ScriptBlock { param($Job, $Arguments) throw 'falha no worker' }
        $r = Wait-AkariAsync -Handle $h
        $r.Status | Should -Be 'Failed'
        $r.Error | Should -Be 'falha no worker'
        (Get-AkariLogText -Level ERRO) | Should -Match 'falha no worker'
    }

    It 'cancels cooperatively' {
        $h = Invoke-AkariAsync -Name 'cancelavel' -ScriptBlock {
            param($Job, $Arguments)
            $n = 0
            while (-not (Test-AkariAsyncCancel -Job $Job) -and $n -lt 600) { Start-Sleep -Milliseconds 50; $n++ }
            $n
        }
        Start-Sleep -Milliseconds 300
        Stop-AkariAsync -Handle $h
        $r = Wait-AkariAsync -Handle $h -TimeoutSeconds 30
        $r.Status | Should -Be 'Canceled'
        $r.Output[0] | Should -BeLessThan 600
        $script:Sync.Cancel.ContainsKey($h.Id) | Should -BeFalse
    }

    It 'allows only one exclusive job at a time (AkariBusy)' {
        $a = Invoke-AkariAsync -Name 'exclusivo-a' -Exclusive -ScriptBlock { param($Job, $Arguments) while (-not (Test-AkariAsyncCancel -Job $Job)) { Start-Sleep -Milliseconds 50 } }
        Test-AkariBusy | Should -BeTrue
        $err = $null
        try { [void](Invoke-AkariAsync -Name 'exclusivo-b' -Exclusive -ScriptBlock { param($Job, $Arguments) 1 }) } catch { $err = $_ }
        $err | Should -Not -BeNullOrEmpty
        $err.Exception.Message | Should -Be 'AkariBusy'
        $err.FullyQualifiedErrorId | Should -Match '^AkariBusy'
        $normal = Invoke-AkariAsync -Name 'normal' -ScriptBlock { param($Job, $Arguments) 'ok' }
        (Wait-AkariAsync -Handle $normal).Output[0] | Should -Be 'ok'
        @(Get-AkariAsyncJob -Running | Where-Object { $_.Name -eq 'exclusivo-a' }).Count | Should -Be 1
        Stop-AkariAsync -Handle $a
        (Wait-AkariAsync -Handle $a -TimeoutSeconds 30).Status | Should -Be 'Canceled'
        Test-AkariBusy | Should -BeFalse
        $b = Invoke-AkariAsync -Name 'exclusivo-b' -Exclusive -ScriptBlock { param($Job, $Arguments) 'b' }
        (Wait-AkariAsync -Handle $b).Status | Should -Be 'Completed'
        @(Get-AkariAsyncJob -Name 'exclusivo-b').Count | Should -Be 1
    }

    It 'synthesizes Failed when the worker ends without a result, Canceled after -Force' {
        $h = Invoke-AkariAsync -Name 'quebrado' -ScriptBlock { param($Job, $Arguments) exit 3 }
        $r = Wait-AkariAsync -Handle $h
        $r.Status | Should -Be 'Failed'
        $r.Error | Should -Not -BeNullOrEmpty
        $f = Invoke-AkariAsync -Name 'forcado' -ScriptBlock { param($Job, $Arguments) Start-Sleep -Seconds 60 }
        Start-Sleep -Milliseconds 500
        Stop-AkariAsync -Handle $f -Force
        (Wait-AkariAsync -Handle $f -TimeoutSeconds 30).Status | Should -Be 'Canceled'
    }

    It 'passes the dry-run flag to the workers' {
        $script:Sync.DryRun = $true
        try {
            $h = Invoke-AkariAsync -Name 'dry' -ScriptBlock { param($Job, $Arguments) (Get-AkariRuntime).DryRun }
            (Wait-AkariAsync -Handle $h).Output[0] | Should -BeTrue
        } finally { $script:Sync.DryRun = $false }
    }

    It 'rejects scriptblocks in the arguments and needs initialization' {
        { Invoke-AkariAsync -Name 'x' -Arguments @{ Cb = { 1 } } -ScriptBlock { param($Job, $Arguments) 1 } } | Should -Throw '*plain data*'
        { Invoke-AkariAsync -Name 'x' -Arguments @{ L = @(@{ O = [pscustomobject]@{ A = { 2 } } }) } -ScriptBlock { param($Job, $Arguments) 1 } } | Should -Throw '*plain data*'
        $src = [pscustomobject]@{ A = 1; B = @('x'); C = @{ D = 2 }; E = [datetime]'2026-12-15'; F = $null; G = [System.DayOfWeek]::Monday }
        $copy = ConvertTo-AkariInternalPlainData -Value $src
        [object]::ReferenceEquals($copy, $src) | Should -BeFalse
        $copy.C.D | Should -Be 2
        $copy.B.Count | Should -Be 1
        $copy.B.GetType().Name | Should -Be 'Object[]'
        $src.C.D = 9
        $copy.C.D | Should -Be 2
        $o = [pscustomobject]@{ A = 1 }
        $o | Add-Member -MemberType ScriptProperty -Name S -Value { 1 }
        { ConvertTo-AkariInternalPlainData -Value $o } | Should -Throw '*plain data*'
        { ConvertTo-AkariInternalPlainData -Value ([System.Text.StringBuilder]::new()) } | Should -Throw '*StringBuilder*'
        $deep = @{}
        $cur = $deep
        foreach ($i in 1..25) { $cur.N = @{}; $cur = $cur.N }
        { ConvertTo-AkariInternalPlainData -Value $deep } | Should -Throw '*deeply*'
    }

    It 'gives the worker a copy of the arguments' {
        $args1 = @{ Lista = @(1, 2) }
        $h = Invoke-AkariAsync -Name 'copia' -Arguments $args1 -ScriptBlock { param($Job, $Arguments) $Arguments.Lista.Count }
        $args1.Lista = @()
        (Wait-AkariAsync -Handle $h).Output[0] | Should -Be 2
    }

    It 'synthesizes Failed only after the queue was fully drained' {
        $h = Invoke-AkariAsync -Name 'tarde' -ScriptBlock { param($Job, $Arguments) exit 1 }
        $j = Find-AkariInternalJob -Id $h.Id
        $w = [System.Diagnostics.Stopwatch]::StartNew()
        while (-not $j.AsyncResult.IsCompleted -and $w.Elapsed.TotalSeconds -lt 30) { Start-Sleep -Milliseconds 20 }
        foreach ($i in 1..1005) { $script:Sync.Queue.Enqueue([pscustomobject]@{ JobId = $null; Kind = 'outro'; Data = $null }) }
        Invoke-AkariAsyncPump
        $h.State | Should -Be 'Running'
        Invoke-AkariAsyncPump
        $h.State | Should -Be 'Failed'
    }

    It 'reports Completed when a batch result says it was not cancelled' {
        $h = Invoke-AkariAsync -Name 'lote' -ScriptBlock {
            param($Job, $Arguments)
            while (-not (Test-AkariAsyncCancel -Job $Job)) { Start-Sleep -Milliseconds 50 }
            [pscustomobject]@{ Cancelado = $false; Status = 'sucesso' }
        }
        Start-Sleep -Milliseconds 300
        Stop-AkariAsync -Handle $h
        (Wait-AkariAsync -Handle $h -TimeoutSeconds 30).Status | Should -Be 'Completed'
    }

    It 'does not reuse settings cached by a previous job in the same runspace' {
        Set-AkariSetting -Name 'vidro' -Value 10
        $h1 = Invoke-AkariAsync -Name 's1' -ScriptBlock { param($Job, $Arguments) Get-AkariSetting -Name 'vidro' }
        (Wait-AkariAsync -Handle $h1).Output[0] | Should -Be 10
        Set-AkariSetting -Name 'vidro' -Value 20
        $all = foreach ($i in 1..6) { Invoke-AkariAsync -Name ('s2-' + $i) -ScriptBlock { param($Job, $Arguments) Start-Sleep -Milliseconds 200; Get-AkariSetting -Name 'vidro' } }
        foreach ($h in $all) { (Wait-AkariAsync -Handle $h).Output[0] | Should -Be 20 }
    }

    It 'keeps the pump safe when a callback throws' {
        $h = Invoke-AkariAsync -Name 'callback' -ScriptBlock { param($Job, $Arguments) Send-AkariAsyncProgress -Job $Job -Data 1; 'fim' } -OnProgress { param($Data, $Handle) throw 'callback progress' } -OnDone { param($Result, $Handle) throw 'callback done' }
        (Wait-AkariAsync -Handle $h).Status | Should -Be 'Completed'
        (Get-AkariLogText -Level ERRO) | Should -Match 'callback progress'
        (Get-AkariLogText -Level ERRO) | Should -Match 'callback done'
    }

    It 'Wait-AkariAsync throws on timeout' {
        $h = Invoke-AkariAsync -Name 'lento' -ScriptBlock { param($Job, $Arguments) while (-not (Test-AkariAsyncCancel -Job $Job)) { Start-Sleep -Milliseconds 50 } }
        { Wait-AkariAsync -Handle $h -TimeoutSeconds 1 } | Should -Throw '*did not finish*'
        Stop-AkariAsync -Handle $h
        [void](Wait-AkariAsync -Handle $h -TimeoutSeconds 30)
    }

    It 'worker helpers are no-ops without a job' {
        { Send-AkariAsyncProgress -Job $null -Data 1 } | Should -Not -Throw
        Test-AkariAsyncCancel -Job $null | Should -BeFalse
        Stop-AkariAsync -Handle ([pscustomobject]@{ Id = 'x'; Name = 'x' }) -WhatIf
    }
}

Describe 'DispatcherTimer pump and shutdown' {
    It 'pumps through the DispatcherTimer and stops it when idle' {
        Stop-AkariAsyncAll -TimeoutSeconds 2
        Get-AkariAsyncJob | Should -BeNullOrEmpty
        Test-AkariBusy | Should -BeFalse
        { Invoke-AkariAsync -Name 'x' -ScriptBlock { 1 } } | Should -Throw '*not initialized*'
        [void](Initialize-AkariAsync -ModulePath $script:CoreFiles -AppRoot $script:TestApp -DataRoot $script:TestData -Language 'pt-BR' -MaxRunspaces 2)
        $timer = $script:AkariAsyncState.Timer
        $timer.Interval.TotalMilliseconds | Should -Be 75
        $script:TimerDone = $null
        $frame = New-Object System.Windows.Threading.DispatcherFrame
        $script:Frame = $frame
        $h = Invoke-AkariAsync -Name 'timer' -ScriptBlock { param($Job, $Arguments) 'via timer' } -OnDone { param($Result, $Handle) $script:TimerDone = $Result; $script:Frame.Continue = $false }
        $timer.IsEnabled | Should -BeTrue
        $guard = New-Object System.Windows.Threading.DispatcherTimer
        $guard.Interval = [TimeSpan]::FromSeconds(60)
        $guard.Add_Tick({ $script:Frame.Continue = $false })
        $guard.Start()
        [System.Windows.Threading.Dispatcher]::PushFrame($frame)
        $guard.Stop()
        $script:TimerDone.Output[0] | Should -Be 'via timer'
        $h.State | Should -Be 'Completed'
        Invoke-AkariAsyncPump
        $timer.IsEnabled | Should -BeFalse
    }

    It 'Stop-AkariAsyncAll cancels, forces the rest and closes the pool' {
        $coop = Invoke-AkariAsync -Name 'coop' -ScriptBlock { param($Job, $Arguments) while (-not (Test-AkariAsyncCancel -Job $Job)) { Start-Sleep -Milliseconds 50 } }
        $stuck = Invoke-AkariAsync -Name 'teimoso' -ScriptBlock { param($Job, $Arguments) Start-Sleep -Seconds 60 }
        Start-Sleep -Milliseconds 500
        Stop-AkariAsyncAll -TimeoutSeconds 2 -WhatIf
        $script:AkariAsyncState | Should -Not -BeNullOrEmpty
        Stop-AkariAsyncAll -TimeoutSeconds 2
        $coop.State | Should -Be 'Canceled'
        $stuck.State | Should -BeIn @('Canceled', 'Running')
        $script:AkariAsyncState | Should -BeNullOrEmpty
        Invoke-AkariAsyncPump
        { Stop-AkariAsyncAll } | Should -Not -Throw
    }
}
