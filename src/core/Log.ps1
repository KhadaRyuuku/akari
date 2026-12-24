Set-StrictMode -Version Latest
# Akari Optimizer v5 - session log in memory and in logs\akari_yyyyMMdd.log.
# Contract: docs/ARCHITECTURE.md sections 6 and 13.3.
# This file only defines functions (it is also loaded by the async workers).

function Get-AkariInternalLogLock {
    # Lock object of the log file; shared with the workers through $AkariSync.LogLock
    [CmdletBinding()]
    param()
    $state = Get-AkariInternalScriptValue -Name 'AkariLogLockObject'
    if ($null -eq $state) {
        $state = [object]::new()
        $script:AkariLogLockObject = $state
    }
    return $state
}

function Get-AkariInternalLogState {
    [CmdletBinding()]
    param()
    return (Get-AkariInternalScriptValue -Name 'AkariLogState')
}

function Initialize-AkariLog {
    <#
    .SYNOPSIS
        Starts the log of this session (UI) or of a worker.
    .DESCRIPTION
        UI: creates the in-memory collection, records the session start and deletes log files older
        than RetentionDays. Worker (-Worker): no collection; each line goes to the file and to the
        queue (Kind = 'log'). Lines produced before this call (pending) are written now.
    .PARAMETER Sync
        $AkariSync of the async layer (lock and queue).
    .PARAMETER Worker
        Worker mode.
    .PARAMETER RetentionDays
        Days of log files to keep (default 30).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [System.Collections.IDictionary]$Sync,
        [switch]$Worker,
        [ValidateRange(1, 3650)][int]$RetentionDays = 30
    )
    $ErrorActionPreference = 'Stop'
    $lock = $null
    if ($null -ne $Sync -and $Sync.Contains('LogLock') -and $null -ne $Sync['LogLock']) { $lock = $Sync['LogLock'] }
    if ($null -eq $lock) { $lock = Get-AkariInternalLogLock }

    $entries = $null
    if (-not $Worker) { $entries = [System.Collections.ObjectModel.ObservableCollection[object]]::new() }

    $script:AkariLogState = @{
        Worker       = [bool]$Worker
        Sync         = $Sync
        Lock         = $lock
        LogsDir      = (Get-AkariPath -Name Logs)
        SessionStart = (Get-Date)
        Entries      = $entries
        MaxEntries   = 10000
    }

    if (-not $Worker) {
        try {
            $limit = (Get-Date).Date.AddDays(-$RetentionDays)
            foreach ($f in @(Get-ChildItem -LiteralPath $script:AkariLogState.LogsDir -File -Filter 'akari_*.log' -ErrorAction SilentlyContinue)) {
                $day = [datetime]::MinValue
                $ok = $f.Name -match '^akari_(\d{8})\.log$' -and [datetime]::TryParseExact($Matches[1], 'yyyyMMdd', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$day)
                if (-not $ok) { $day = $f.LastWriteTime.Date }
                if ($day -lt $limit) { $f.Delete() }
            }
        } catch {
            Write-Verbose ('log retention: ' + $_.Exception.Message)
        }
    }

    foreach ($p in @(Get-AkariInternalPendingLog)) {
        Write-AkariLog -Level $p.Level -Message (Get-AkariText -Key $p.Key -Arguments $p.Arguments)
    }
}

function Get-AkariLogFile {
    <#
    .SYNOPSIS
        Path of today's log file.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $state = Get-AkariInternalLogState
    $dir = $null
    if ($null -ne $state) { $dir = $state.LogsDir } else { $dir = Get-AkariPath -Name Logs }
    return (Join-Path $dir ('akari_{0}.log' -f (Get-Date).ToString('yyyyMMdd', [System.Globalization.CultureInfo]::InvariantCulture)))
}

function Get-AkariLogSessionStart {
    <#
    .SYNOPSIS
        Time when Initialize-AkariLog ran in this process.
    .OUTPUTS
        [datetime]
    #>
    [CmdletBinding()]
    [OutputType([datetime])]
    param()
    $state = Get-AkariInternalLogState
    if ($null -eq $state) { return (Get-Date) }
    return [datetime]$state.SessionStart
}

function Write-AkariInternalLogFile {
    # Appends one line (UTF-8 with BOM on a new file, CRLF) under the shared lock; never throws
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Line, [Parameter(Mandatory)][object]$Lock)
    $path = Get-AkariLogFile
    $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($Line + "`r`n")
    $taken = $false
    try {
        [System.Threading.Monitor]::Enter($Lock, [ref]$taken)
        for ($attempt = 0; $attempt -lt 3; $attempt++) {
            try {
                $dir = [System.IO.Path]::GetDirectoryName($path)
                if (-not [System.IO.Directory]::Exists($dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
                $fs = [System.IO.FileStream]::new($path, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
                try {
                    if ($fs.Length -eq 0) { $fs.Write([byte[]](0xEF, 0xBB, 0xBF), 0, 3) }
                    $fs.Write($bytes, 0, $bytes.Length)
                } finally {
                    $fs.Dispose()
                }
                return
            } catch [System.IO.IOException] {
                Start-Sleep -Milliseconds 20
            }
        }
    } catch {
        Write-Verbose ('log file: ' + $_.Exception.Message)
    } finally {
        if ($taken) { [System.Threading.Monitor]::Exit($Lock) }
    }
}

function ConvertTo-AkariInternalLogRow {
    # LogEntry for the UI: Akari.BindableItem when the type is loaded, PSCustomObject otherwise
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Entry)
    if ($null -eq ('Akari.BindableItem' -as [type])) { return $Entry }
    if ($Entry.GetType().FullName -eq 'Akari.BindableItem') { return $Entry }
    $map = [ordered]@{}
    foreach ($p in $Entry.psobject.Properties) { $map[$p.Name] = $p.Value }
    return (ConvertTo-AkariBindableItem -Property $map)
}

function Add-AkariInternalLogRow {
    # Adds a row to the session collection (UI thread), keeping at most MaxEntries
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$State, [Parameter(Mandatory)][object]$Entry)
    $col = $State.Entries
    if ($null -eq $col) { return }
    $col.Add((ConvertTo-AkariInternalLogRow -Entry $Entry))
    while ($col.Count -gt $State.MaxEntries) { $col.RemoveAt(0) }
}

function Get-AkariInternalEntryValue {
    # Reads a field of a LogEntry (BindableItem or PSCustomObject)
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Entry, [Parameter(Mandatory)][string]$Name)
    if ($Entry.GetType().FullName -eq 'Akari.BindableItem') { return $Entry[$Name] }
    $p = $Entry.psobject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function Write-AkariLog {
    <#
    .SYNOPSIS
        Writes one log line: 'HH:mm:ss.fff NIVEL [prefixo] [simulacao] mensagem'.
    .DESCRIPTION
        Never throws. Before Initialize-AkariLog nothing is written.
    .PARAMETER Level
        INFO, OK, AVISO or ERRO.
    .PARAMETER Message
        Already localized text (line breaks become spaces).
    .PARAMETER Prefix
        reg, ps1, bat, svc, app, winget or gpu.
    .PARAMETER Simulado
        Adds the [simulacao] tag (-DryRun).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('INFO', 'OK', 'AVISO', 'ERRO')][string]$Level,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Message,
        [ValidateSet('reg', 'ps1', 'bat', 'svc', 'app', 'winget', 'gpu')][string]$Prefix,
        [switch]$Simulado
    )
    $state = Get-AkariInternalLogState
    if ($null -eq $state) { return }
    try {
        $now = Get-Date
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        $text = ($Message -replace '\r?\n', ' ').TrimEnd()
        $tagPrefix = ''
        if ($Prefix) { $tagPrefix = '[' + $Prefix + '] ' }
        $tagSim = ''
        if ($Simulado) { $tagSim = '[simulacao] ' }
        $hora = $now.ToString('HH:mm:ss.fff', $inv)
        $line = [string]::Format($inv, '{0} {1,-5} {2}{3}{4}', $hora, $Level, $tagPrefix, $tagSim, $text)

        Write-AkariInternalLogFile -Line $line -Lock $state.Lock

        $rotulo = $Level
        if (Get-Command -Name Get-AkariText -CommandType Function -ErrorAction SilentlyContinue) {
            $rotulo = Get-AkariText -Key ('log.nivel.' + $Level.ToLowerInvariant())
        }
        $prefixValue = $null
        if ($Prefix) { $prefixValue = $Prefix }
        $entry = [pscustomobject]@{
            Hora        = $hora
            Nivel       = $Level
            NivelRotulo = $rotulo
            Prefixo     = $prefixValue
            Simulado    = [bool]$Simulado
            Mensagem    = $text
            Texto       = $line
            Data        = $now
        }
        if ($state.Worker) {
            if ($null -ne $state.Sync -and $state.Sync.Contains('Queue')) {
                $state.Sync['Queue'].Enqueue([pscustomobject]@{
                        JobId = $null; Kind = 'log'; Data = $entry; Status = $null; Output = $null; Error = $null; DurationMs = 0
                    })
            }
        } else {
            Add-AkariInternalLogRow -State $state -Entry $entry
        }
    } catch {
        Write-Verbose ('Write-AkariLog: ' + $_.Exception.Message)
    }
}

function Add-AkariLogEntry {
    <#
    .SYNOPSIS
        Adds to the session collection an entry that came from a worker (memory only).
    .PARAMETER Entry
        LogEntry produced by Write-AkariLog in a worker.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Entry)
    $ErrorActionPreference = 'Stop'
    $state = Get-AkariInternalLogState
    if ($null -eq $state -or $state.Worker) { return }
    Add-AkariInternalLogRow -State $state -Entry $Entry
}

function Get-AkariLogEntry {
    <#
    .SYNOPSIS
        Session log entries for the Log page (UI thread).
    .OUTPUTS
        ObservableCollection[object] of LogEntry (Akari.BindableItem).
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.ObjectModel.ObservableCollection[object]])]
    param()
    $ErrorActionPreference = 'Stop'
    $state = Get-AkariInternalLogState
    if ($null -eq $state -or $null -eq $state.Entries) { return , ([System.Collections.ObjectModel.ObservableCollection[object]]::new()) }
    $col = $state.Entries
    if ($null -ne ('Akari.BindableItem' -as [type])) {
        for ($i = 0; $i -lt $col.Count; $i++) {
            if ($col[$i].GetType().FullName -ne 'Akari.BindableItem') { $col[$i] = ConvertTo-AkariInternalLogRow -Entry $col[$i] }
        }
    }
    return , $col
}

function Get-AkariLogText {
    <#
    .SYNOPSIS
        Session log as text (CRLF lines), optionally filtered by level.
    .PARAMETER Level
        Levels to keep (INFO, OK, AVISO, ERRO); all when omitted.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([ValidateSet('INFO', 'OK', 'AVISO', 'ERRO')][string[]]$Level)
    $ErrorActionPreference = 'Stop'
    $state = Get-AkariInternalLogState
    if ($null -eq $state -or $null -eq $state.Entries) { return '' }
    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($e in @($state.Entries)) {
        $nivel = [string](Get-AkariInternalEntryValue -Entry $e -Name 'Nivel')
        if ($Level -and ($Level -notcontains $nivel)) { continue }
        $lines.Add([string](Get-AkariInternalEntryValue -Entry $e -Name 'Texto'))
    }
    return ($lines.ToArray() -join "`r`n")
}

function Export-AkariLog {
    <#
    .SYNOPSIS
        Saves the session log as a .txt file (UTF-8 with BOM).
    .PARAMETER Path
        Destination file.
    .PARAMETER Level
        Levels to keep; all when omitted.
    .OUTPUTS
        None.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path,
        [ValidateSet('INFO', 'OK', 'AVISO', 'ERRO')][string[]]$Level
    )
    $ErrorActionPreference = 'Stop'
    if (-not $PSCmdlet.ShouldProcess($Path, 'Export log')) { return }
    try {
        $text = Get-AkariLogText -Level $Level
        if ($text) { $text += "`r`n" }
        [System.IO.File]::WriteAllText($Path, $text, [System.Text.UTF8Encoding]::new($true))
        Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.exportado' -Arguments @($Path))
    } catch {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
        throw
    }
}

function ConvertFrom-AkariLogLine {
    <#
    .SYNOPSIS
        Parses one log line with the regex of ARCHITECTURE 6.
    .PARAMETER Line
        Text line.
    .OUTPUTS
        [pscustomobject] { Hora; Nivel; Prefixo; Simulado; Mensagem } or $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Line)
    $rx = '^(?<hora>\d{2}:\d{2}:\d{2}\.\d{3}) (?<nivel>INFO|OK|AVISO|ERRO)\s+(?:\[(?<prefixo>reg|ps1|bat|svc|app|winget|gpu)\] )?(?<sim>\[simulacao\] )?(?<msg>.*)$'
    $m = [regex]::Match($Line.TrimEnd("`r", "`n"), $rx)
    if (-not $m.Success) { return $null }
    $prefixo = $null
    if ($m.Groups['prefixo'].Success) { $prefixo = $m.Groups['prefixo'].Value }
    return [pscustomobject]@{
        Hora     = $m.Groups['hora'].Value
        Nivel    = $m.Groups['nivel'].Value
        Prefixo  = $prefixo
        Simulado = $m.Groups['sim'].Success
        Mensagem = $m.Groups['msg'].Value
    }
}
