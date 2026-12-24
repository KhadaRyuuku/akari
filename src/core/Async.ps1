Set-StrictMode -Version Latest
# Akari Optimizer v5 - RunspacePool, data-only queue, UI pump, cooperative cancellation.
# Contract: docs/ARCHITECTURE.md sections 11, 13.8 and 22.4.
# Workers never touch the UI nor invoke a scriptblock of another runspace: they run TEXT and only
# enqueue plain data in $AkariSync.Queue; the pump runs OnProgress/OnDone on the UI thread.
# This file only defines functions (it is also loaded by the async workers).

function Get-AkariInternalWorkerPreamble {
    # Fixed text executed by every worker (ARCHITECTURE 11)
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return @'
param($AkariSync, $JobId, $JobName, $Arguments, $UserCode)
$akariStatus = 'Completed'
$akariOutput = @()
$akariError = $null
$akariWatch = [System.Diagnostics.Stopwatch]::StartNew()
try {
    if (-not (Get-Command -Name Write-AkariLog -CommandType Function -ErrorAction SilentlyContinue)) {
        foreach ($akariModule in $AkariSync.ModulePaths) { . $akariModule }
    }
    $ErrorActionPreference = 'Stop'
    # Reused runspace: never trust caches of a previous job (settings, manifest, sessions)
    Clear-AkariInternalCache
    Initialize-AkariPath -AppRoot $AkariSync.AppRoot -DataRoot $AkariSync.DataRoot -NoCreate
    Initialize-AkariRuntime -DryRun:([bool]$AkariSync.DryRun) -NoElevate:([bool]$AkariSync.NoElevate)
    Initialize-AkariLog -Sync $AkariSync -Worker
    Initialize-AkariI18n -Language $AkariSync.Language
    $Job = [pscustomobject]@{ Id = $JobId; Name = $JobName; Sync = $AkariSync }
    $akariBody = [scriptblock]::Create($UserCode)
    $akariOutput = @(& $akariBody -Job $Job -Arguments $Arguments)
    $akariCancel = $false
    if ($AkariSync.Cancel.TryGetValue($JobId, [ref]$akariCancel) -and $akariCancel) {
        # A batch result decides: Canceled only when it reports Cancelado
        $akariReported = $null
        foreach ($akariItem in $akariOutput) {
            if ($null -ne $akariItem -and $null -ne $akariItem.psobject.Properties['Cancelado']) { $akariReported = [bool]$akariItem.Cancelado }
        }
        if ($null -eq $akariReported -or $akariReported) { $akariStatus = 'Canceled' }
    }
} catch {
    $akariStatus = 'Failed'
    $akariError = $_.Exception.Message
    if (Get-Command -Name Write-AkariLog -CommandType Function -ErrorAction SilentlyContinue) {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($akariError))
    }
}
try { if (Get-Command -Name Close-AkariInternalDetectRunspace -CommandType Function -ErrorAction SilentlyContinue) { Close-AkariInternalDetectRunspace } } catch { $null = $_ }
$AkariSync.Queue.Enqueue([pscustomobject]@{
    JobId = $JobId; Kind = 'done'; Data = $null; Status = $akariStatus; Output = $akariOutput
    Error = $akariError; DurationMs = [int]$akariWatch.ElapsedMilliseconds
})
'@
}

function Get-AkariInternalAsyncState {
    [CmdletBinding()]
    param()
    return (Get-AkariInternalScriptValue -Name 'AkariAsyncState')
}

function Initialize-AkariAsync {
    <#
    .SYNOPSIS
        Creates the RunspacePool, the shared $AkariSync and (unless -NoDispatcher) the 75 ms pump timer.
    .PARAMETER ModulePath
        Explicit list of src/core files loaded by the workers (without Backdrop.ps1).
    .PARAMETER AppRoot
        Application root.
    .PARAMETER DataRoot
        Data root.
    .PARAMETER Language
        Language of the worker texts.
    .PARAMETER MaxRunspaces
        Pool size (default 6, ARCHITECTURE 22.4).
    .PARAMETER NoDispatcher
        No DispatcherTimer (tests call Invoke-AkariAsyncPump / Wait-AkariAsync).
    .OUTPUTS
        [hashtable] $AkariSync (synchronized).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string[]]$ModulePath,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$AppRoot,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$DataRoot,
        [Parameter(Mandatory)][ValidateSet('pt-BR', 'en')][string]$Language,
        [ValidateRange(1, 32)][int]$MaxRunspaces = 6,
        [switch]$NoDispatcher
    )
    $ErrorActionPreference = 'Stop'
    foreach ($m in $ModulePath) { if (-not [System.IO.File]::Exists($m)) { throw ("Worker module not found: {0}" -f $m) } }
    if ($null -ne (Get-AkariInternalAsyncState)) { Stop-AkariAsyncAll -TimeoutSeconds 2 -Confirm:$false }

    $runtime = Get-AkariRuntime
    $sync = [hashtable]::Synchronized(@{})
    $sync.Queue = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
    $sync.Cancel = [System.Collections.Concurrent.ConcurrentDictionary[string,bool]]::new()
    $sync.ModulePaths = [string[]]@($ModulePath | ForEach-Object { [System.IO.Path]::GetFullPath($_) })
    $sync.AppRoot = $AppRoot
    $sync.DataRoot = $DataRoot
    $sync.Language = $Language
    $sync.DryRun = [bool]$runtime.DryRun
    $sync.NoElevate = [bool]$runtime.NoElevate
    $sync.LogLock = Get-AkariInternalLogLock

    $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    $pool = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool($iss)
    [void]$pool.SetMinRunspaces(1)
    [void]$pool.SetMaxRunspaces($MaxRunspaces)
    $pool.ThreadOptions = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
    $pool.Open()

    $timer = $null
    if (-not $NoDispatcher) {
        Add-Type -AssemblyName WindowsBase
        $timer = (New-Object -TypeName System.Windows.Threading.DispatcherTimer).psobject.BaseObject
        $timer.Interval = [TimeSpan]::FromMilliseconds(75)
        $timer.Add_Tick({
                try {
                    Invoke-AkariAsyncPump
                } catch {
                    Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
                }
            })
    }
    $script:AkariAsyncState = @{
        Pool     = $pool
        Timer    = $timer
        Jobs     = [System.Collections.Generic.List[object]]::new()
        Finished = [System.Collections.Generic.List[object]]::new()
        Preamble = Get-AkariInternalWorkerPreamble
    }
    $script:AkariSync = $sync
    return $sync
}

function ConvertTo-AkariInternalPlainData {
    # Deep copy of the arguments with an allow-list of types: string, primitive numbers, bool,
    # datetime/timespan/guid, enums, dictionaries, lists and PSCustomObjects with NoteProperties only.
    # Anything else (scriptblock, WPF or other live objects) throws (ARCHITECTURE 11, review PR #6).
    [CmdletBinding()]
    param([AllowNull()][object]$Value, [int]$Depth = 0)
    if ($null -eq $Value) { return $null }
    if ($Depth -gt 20) { throw 'Async arguments are nested too deeply.' }
    if ($Value -is [System.Management.Automation.PSObject] -and -not ($Value.psobject.BaseObject -is [System.Management.Automation.PSCustomObject])) { $Value = $Value.psobject.BaseObject }
    if ($Value -is [string] -or $Value -is [char] -or $Value -is [bool] -or $Value -is [datetime] -or $Value -is [System.DateTimeOffset] -or
        $Value -is [timespan] -or $Value -is [guid] -or $Value -is [enum] -or $Value -is [decimal] -or
        ($Value -is [ValueType] -and $Value.GetType().IsPrimitive)) { return $Value }
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = @{}
        foreach ($k in @($Value.Keys)) { $copy[[string]$k] = ConvertTo-AkariInternalPlainData -Value $Value[$k] -Depth ($Depth + 1) }
        return $copy
    }
    if ($Value -is [System.Management.Automation.PSCustomObject] -or ($Value -is [System.Management.Automation.PSObject] -and $Value.psobject.BaseObject -is [System.Management.Automation.PSCustomObject])) {
        $copy = [ordered]@{}
        foreach ($p in $Value.psobject.Properties) {
            if ($p.MemberType -ne 'NoteProperty') { throw ("Async arguments must be plain data (property '{0}')." -f $p.Name) }
            $copy[$p.Name] = ConvertTo-AkariInternalPlainData -Value $p.Value -Depth ($Depth + 1)
        }
        return [pscustomobject]$copy
    }
    if ($Value -is [System.Collections.IList]) {
        $items = [System.Collections.Generic.List[object]]::new()
        foreach ($x in $Value) { $items.Add((ConvertTo-AkariInternalPlainData -Value $x -Depth ($Depth + 1))) }
        return , $items.ToArray()
    }
    throw ("Async arguments must be plain data (type {0})." -f $Value.GetType().FullName)
}

function Invoke-AkariAsync {
    <#
    .SYNOPSIS
        Runs a script block in a worker runspace (as text) and returns a handle.
    .DESCRIPTION
        The body declares param($Job, $Arguments), is self-contained and returns plain data. Progress
        goes through Send-AkariAsyncProgress; cancellation is cooperative (Test-AkariAsyncCancel).
        -Exclusive: only one exclusive job at a time; otherwise throws 'AkariBusy'.
    .PARAMETER Name
        Job name.
    .PARAMETER ScriptBlock
        Body (its text is sent; the block itself never runs in the worker).
    .PARAMETER Arguments
        Plain data for the body.
    .PARAMETER OnProgress
        param($Data, $Handle), run on the UI thread.
    .PARAMETER OnDone
        param($Result, $Handle), run on the UI thread; Result = { Id; Name; Status; Output; Error; DurationMs }.
    .PARAMETER Exclusive
        Exclusive job (apply, undo, restore, apps, script, gpu, restore point, manual backup).
    .OUTPUTS
        Handle { Id; Name; Exclusive; StartedAt; State; Result }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Name,
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [hashtable]$Arguments = @{},
        [scriptblock]$OnProgress,
        [scriptblock]$OnDone,
        [switch]$Exclusive
    )
    $ErrorActionPreference = 'Stop'
    $state = Get-AkariInternalAsyncState
    if ($null -eq $state) { throw 'Async is not initialized (call Initialize-AkariAsync first).' }
    if ($Exclusive -and (Test-AkariBusy)) {
        $ex = [System.InvalidOperationException]::new('AkariBusy')
        $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new($ex, 'AkariBusy', [System.Management.Automation.ErrorCategory]::ResourceBusy, $Name))
    }
    $plain = ConvertTo-AkariInternalPlainData -Value $Arguments

    $id = [guid]::NewGuid().ToString('N')
    $ps = [System.Management.Automation.PowerShell]::Create()
    $ps.RunspacePool = $state.Pool
    [void]$ps.AddScript($state.Preamble)
    [void]$ps.AddParameter('AkariSync', $script:AkariSync)
    [void]$ps.AddParameter('JobId', $id)
    [void]$ps.AddParameter('JobName', $Name)
    [void]$ps.AddParameter('Arguments', $plain)
    [void]$ps.AddParameter('UserCode', $ScriptBlock.ToString())

    $handle = [pscustomobject]@{ Id = $id; Name = $Name; Exclusive = [bool]$Exclusive; StartedAt = (Get-Date); State = 'Running'; Result = $null }
    $job = [pscustomobject]@{ Handle = $handle; PowerShell = $ps; AsyncResult = $null; OnProgress = $OnProgress; OnDone = $OnDone; Forced = $false }
    $state.Jobs.Add($job)
    $job.AsyncResult = $ps.BeginInvoke()
    if ($null -ne $state.Timer -and -not $state.Timer.IsEnabled) { $state.Timer.Start() }
    return $handle
}

function Send-AkariAsyncProgress {
    <#
    .SYNOPSIS
        Worker -> UI progress message (plain data). No-op without a job.
    .PARAMETER Job
        $Job of the worker body.
    .PARAMETER Data
        Plain data delivered to OnProgress.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()][object]$Job,
        [AllowNull()][object]$Data
    )
    if ($null -eq $Job) { return }
    $Job.Sync.Queue.Enqueue([pscustomobject]@{ JobId = $Job.Id; Kind = 'progress'; Data = $Data; Status = $null; Output = $null; Error = $null; DurationMs = 0 })
}

function Test-AkariAsyncCancel {
    <#
    .SYNOPSIS
        Whether the UI asked this job to stop (cooperative cancellation).
    .PARAMETER Job
        $Job of the worker body ($false without a job).
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][object]$Job)
    if ($null -eq $Job) { return $false }
    $v = $false
    if ($Job.Sync.Cancel.TryGetValue([string]$Job.Id, [ref]$v)) { return [bool]$v }
    return $false
}

function Find-AkariInternalJob {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Id)
    $state = Get-AkariInternalAsyncState
    if ($null -eq $state) { return $null }
    foreach ($j in $state.Jobs) { if ($j.Handle.Id -eq $Id) { return $j } }
    return $null
}

function Stop-AkariAsync {
    <#
    .SYNOPSIS
        Asks a job to stop (cooperative); -Force stops its pipeline.
    .PARAMETER Handle
        Handle returned by Invoke-AkariAsync.
    .PARAMETER Force
        PowerShell.Stop() (the job ends as Canceled).
    .OUTPUTS
        None.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][object]$Handle,
        [switch]$Force
    )
    $ErrorActionPreference = 'Stop'
    if (-not $PSCmdlet.ShouldProcess([string]$Handle.Name, 'Cancel job')) { return }
    $sync = Get-AkariInternalScriptValue -Name 'AkariSync'
    if ($null -ne $sync) { $sync.Cancel[[string]$Handle.Id] = $true }
    if ($Force) {
        $job = Find-AkariInternalJob -Id ([string]$Handle.Id)
        if ($null -ne $job) {
            $job.Forced = $true
            [void]$job.PowerShell.BeginStop($null, $null)
        }
    }
}

function Complete-AkariInternalJob {
    # Finishes a job on the UI thread: result, handle, callbacks
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Job, [Parameter(Mandatory)][string]$Status, [AllowNull()][object]$Output, [AllowNull()][object]$ErrorText, [int]$DurationMs)
    $state = Get-AkariInternalAsyncState
    $handle = $Job.Handle
    $result = [pscustomobject]@{ Id = $handle.Id; Name = $handle.Name; Status = $Status; Output = [object[]]@($Output | Where-Object { $null -ne $_ }); Error = $ErrorText; DurationMs = $DurationMs }
    $handle.State = $Status
    $handle.Result = $result
    try { if ($Job.AsyncResult.IsCompleted) { [void]$Job.PowerShell.EndInvoke($Job.AsyncResult) } } catch { Write-Verbose ('EndInvoke: ' + $_.Exception.Message) }
    try { $Job.PowerShell.Dispose() } catch { Write-Verbose ('Dispose: ' + $_.Exception.Message) }
    [void]$state.Jobs.Remove($Job)
    $state.Finished.Add($handle)
    while ($state.Finished.Count -gt 50) { $state.Finished.RemoveAt(0) }
    $sync = Get-AkariInternalScriptValue -Name 'AkariSync'
    if ($null -ne $sync) { $removed = $false; [void]$sync.Cancel.TryRemove([string]$handle.Id, [ref]$removed) }
    if ($null -ne $Job.OnDone) {
        try {
            & $Job.OnDone $result $handle
        } catch {
            Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
        }
    }
}

function Invoke-AkariAsyncPump {
    <#
    .SYNOPSIS
        Drains the worker queue on the UI thread (log entries, OnProgress, OnDone) and detects broken jobs.
    .DESCRIPTION
        Called by the DispatcherTimer every 75 ms; public for tests. A job whose pipeline ended without
        a 'done' message gets a synthetic result (Failed, or Canceled after Stop-AkariAsync -Force).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariInternalAsyncState
    if ($null -eq $state) { return }
    $sync = Get-AkariInternalScriptValue -Name 'AkariSync'
    # Completed jobs are snapshotted BEFORE draining: their 'done' (if any) is already queued
    $ended = @($state.Jobs | Where-Object { $null -ne $_.AsyncResult -and $_.AsyncResult.IsCompleted })
    $msg = $null
    $count = 0
    $drained = $false
    while ($true) {
        if ($count -ge 1000) { break }
        if (-not $sync.Queue.TryDequeue([ref]$msg)) { $drained = $true; break }
        $count++
        try {
            switch ([string]$msg.Kind) {
                'log' { Add-AkariLogEntry -Entry $msg.Data }
                'progress' {
                    $job = Find-AkariInternalJob -Id ([string]$msg.JobId)
                    if ($null -ne $job -and $null -ne $job.OnProgress) { & $job.OnProgress $msg.Data $job.Handle }
                }
                'done' {
                    $job = Find-AkariInternalJob -Id ([string]$msg.JobId)
                    if ($null -ne $job) { Complete-AkariInternalJob -Job $job -Status ([string]$msg.Status) -Output $msg.Output -ErrorText $msg.Error -DurationMs ([int]$msg.DurationMs) }
                }
            }
        } catch {
            Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
        }
    }
    # Synthesize only after the queue was drained completely (the 'done' may still be queued)
    if (-not $drained) { $ended = @() }
    foreach ($job in $ended) {
        if (-not $state.Jobs.Contains($job)) { continue }
        $status = 'Failed'
        if ($job.Forced) { $status = 'Canceled' }
        $text = 'The worker ended without a result.'
        try {
            [void]$job.PowerShell.EndInvoke($job.AsyncResult)
            if ($job.PowerShell.Streams.Error.Count -gt 0) { $text = [string]$job.PowerShell.Streams.Error[0] }
        } catch {
            $text = $_.Exception.Message
        }
        $ms = [int]((Get-Date) - $job.Handle.StartedAt).TotalMilliseconds
        Complete-AkariInternalJob -Job $job -Status $status -Output @() -ErrorText $text -DurationMs $ms
    }
    if ($null -ne $state.Timer -and $state.Jobs.Count -eq 0 -and $sync.Queue.IsEmpty) { $state.Timer.Stop() }
}

function Wait-AkariAsync {
    <#
    .SYNOPSIS
        Pumps the queue until a job ends (tests and shutdown).
    .PARAMETER Handle
        Job handle.
    .PARAMETER TimeoutSeconds
        Maximum wait (default 60); throws TimeoutException.
    .OUTPUTS
        Result { Id; Name; Status; Output; Error; DurationMs }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][object]$Handle,
        [ValidateRange(0, 86400)][int]$TimeoutSeconds = 60
    )
    $ErrorActionPreference = 'Stop'
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        Invoke-AkariAsyncPump
        if ($Handle.State -ne 'Running') { return $Handle.Result }
        if ($watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw [System.TimeoutException]::new(('Job {0} did not finish in {1} s' -f $Handle.Name, $TimeoutSeconds)) }
        Start-Sleep -Milliseconds 25
    }
}

function Get-AkariAsyncJob {
    <#
    .SYNOPSIS
        Running jobs and the last finished ones.
    .PARAMETER Name
        Only jobs with this name.
    .PARAMETER Running
        Only running jobs.
    .OUTPUTS
        Handle[]
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,
        [switch]$Running
    )
    $state = Get-AkariInternalAsyncState
    if ($null -eq $state) { return }
    $all = @($state.Jobs | ForEach-Object { $_.Handle })
    if (-not $Running) { $all += @($state.Finished) }
    foreach ($h in $all) {
        if ($Name -and $h.Name -ne $Name) { continue }
        $h
    }
}

function Test-AkariBusy {
    <#
    .SYNOPSIS
        Whether an exclusive job is running.
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $state = Get-AkariInternalAsyncState
    if ($null -eq $state) { return $false }
    foreach ($j in $state.Jobs) { if ($j.Handle.Exclusive -and $j.Handle.State -eq 'Running') { return $true } }
    return $false
}

function Stop-AkariAsyncAll {
    <#
    .SYNOPSIS
        Cancels every job, waits up to TimeoutSeconds, forces the rest and closes the pool (shutdown).
    .PARAMETER TimeoutSeconds
        Cooperative wait (default 5).
    .OUTPUTS
        None.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([ValidateRange(0, 600)][int]$TimeoutSeconds = 5)
    $ErrorActionPreference = 'Stop'
    $state = Get-AkariInternalAsyncState
    if ($null -eq $state) { return }
    if (-not $PSCmdlet.ShouldProcess('async jobs', 'Stop all')) { return }
    $sync = Get-AkariInternalScriptValue -Name 'AkariSync'
    foreach ($j in @($state.Jobs)) { $sync.Cancel[[string]$j.Handle.Id] = $true }
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    while ($state.Jobs.Count -gt 0 -and $watch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        Invoke-AkariAsyncPump
        Start-Sleep -Milliseconds 25
    }
    $stops = [System.Collections.Generic.List[object]]::new()
    foreach ($j in @($state.Jobs)) {
        $j.Forced = $true
        try { $stops.Add($j.PowerShell.BeginStop($null, $null)) } catch { Write-Verbose $_.Exception.Message }
    }
    $deadline = [System.Diagnostics.Stopwatch]::StartNew()
    foreach ($h in $stops) {
        $left = 2000 - [int]$deadline.ElapsedMilliseconds
        if ($left -gt 0) { [void]$h.AsyncWaitHandle.WaitOne($left) }
    }
    Invoke-AkariAsyncPump
    foreach ($j in @($state.Jobs)) {
        try { $j.PowerShell.Dispose() } catch { Write-Verbose $_.Exception.Message }
    }
    if ($null -ne $state.Timer) { $state.Timer.Stop() }
    try { $state.Pool.Close(); $state.Pool.Dispose() } catch { Write-Verbose $_.Exception.Message }
    $script:AkariAsyncState = $null
}
