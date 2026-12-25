Set-StrictMode -Version Latest
# Akari Optimizer v5 - Diagnostico.ps1 (owner: Core)
# "Diagnostico do PC": runs the read-only checks of src/core/checks in parallel, compares
# with the previous reading and builds the anonymous report. Nothing here changes Windows:
# a finding only points to tweaks, a settings page or a guide.
# This file only defines functions: it is dot-sourced by the UI and by workers.

function ConvertTo-AkariCheckResult {
    <#
    .SYNOPSIS
        Result object of one check (the same shape for every check).
    .PARAMETER Id
        Check id.
    .PARAMETER Status
        atencao, conferir, ok, indisponivel or erro.
    .PARAMETER Evidencia
        i18n key of the one-line evidence (.um/.n with -Contagem).
    .PARAMETER Argumentos
        Values for the placeholders of the evidence.
    .PARAMETER Contagem
        Quantity for the plural form of the evidence.
    .PARAMETER Confianca
        confirmado or provavel (shown as a badge).
    .PARAMETER Agora
        Value found, ready to show.
    .PARAMETER Esperado
        Expected value, ready to show.
    .PARAMETER Dados
        Raw data behind the finding.
    .PARAMETER Tweaks
        Tweak ids found by the check itself (tweaks-desfeitos).
    .PARAMETER Profundo
        Only the deep reading can see this answer: a finding stays until the next deep reading.
    .PARAMETER Resolver
        i18n key that replaces comoResolver when the usual fix does not apply; the guide of the
        check, written for the usual fix, is hidden too.
    .OUTPUTS
        { Id; Status; Confianca; Agora; Esperado; Evidencia; Argumentos; Contagem; Dados; Tweaks; Profundo; Resolver; LidoEm }
        LidoEm is the date of the deep reading when the finding comes from a previous one.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')][string]$Id,
        [Parameter(Mandatory)][ValidateSet('atencao', 'conferir', 'ok', 'indisponivel', 'erro')][string]$Status,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Evidencia,
        [AllowNull()][AllowEmptyCollection()][object[]]$Argumentos = @(),
        [System.Nullable[int]]$Contagem,
        [ValidateSet('confirmado', 'provavel')][string]$Confianca = 'confirmado',
        [AllowEmptyString()][string]$Agora = '',
        [AllowEmptyString()][string]$Esperado = '',
        [hashtable]$Dados = @{},
        [AllowEmptyCollection()][string[]]$Tweaks = @(),
        [switch]$Profundo,
        [AllowEmptyString()][string]$Resolver = ''
    )
    return [pscustomobject]@{
        Id         = $Id
        Status     = $Status
        Confianca  = $Confianca
        Agora      = $Agora
        Esperado   = $Esperado
        Evidencia  = $Evidencia
        Argumentos = [object[]]@($Argumentos)
        Contagem   = $Contagem
        Dados      = $Dados
        Tweaks     = [string[]]@($Tweaks)
        Profundo   = [bool]$Profundo
        Resolver   = $Resolver
        LidoEm     = $null
    }
}

function Get-AkariCheckEvidence {
    <#
    .SYNOPSIS
        One-line text of the evidence of a result, in the language of the app.
    .PARAMETER Resultado
        Result of a check.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Resultado)
    $a = @{ Key = [string]$Resultado.Evidencia }
    if ($null -ne $Resultado.Contagem) { $a.Count = [int]$Resultado.Contagem }
    # Without arguments the plural form receives the quantity
    if (@($Resultado.Argumentos).Count -gt 0) { $a.Arguments = @($Resultado.Argumentos) }
    $texto = Get-AkariText @a
    if ($null -eq $Resultado.LidoEm) { return $texto }
    return (Get-AkariText -Key 'diag.evidencia.profunda' -Arguments @($texto, (Format-AkariDate -Date $Resultado.LidoEm -Format dataCurta)))
}

function Get-AkariCheckFunctionName {
    <#
    .SYNOPSIS
        Name of the function of a check: 'ram-xmp' -> Test-AkariRamXmpCheck.
    .PARAMETER Id
        Check id.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')][string]$Id)
    $parts = foreach ($p in $Id.Split('-')) { $p.Substring(0, 1).ToUpperInvariant() + $p.Substring(1) }
    return ('Test-Akari' + ($parts -join '') + 'Check')
}

# ---------------------------------------------------------------- sources shared by the checks

function Get-AkariInternalEventRecord {
    # Events of a filter, newest first; no match is an empty list, any other failure throws
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Filter, [ValidateRange(1, 1000)][int]$Maximo = 200)
    try {
        return @(Get-WinEvent -FilterHashtable $Filter -MaxEvents $Maximo -ErrorAction Stop)
    } catch {
        if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { return @() }
        throw
    }
}

function Get-AkariInternalSystemTool {
    # Text of a read-only system tool (System32); a failure throws
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('fsutil.exe', 'powercfg.exe', 'bcdedit.exe')][string]$Name,
        [Parameter(Mandatory)][string[]]$ArgumentList
    )
    $r = Invoke-AkariInternalNative -FilePath (Join-Path ([Environment]::SystemDirectory) $Name) -ArgumentList $ArgumentList -TimeoutSeconds 4
    if ($r.ExitCode -ne 0) { throw ('{0}: exit code {1}' -f $Name, $r.ExitCode) }
    return [string]$r.Output
}

function Get-AkariInternalWiredSpeed {
    # Highest speed (Mbps) of the '*SpeedDuplex' options of an adapter; 0 = the driver does not say
    [CmdletBinding()]
    [OutputType([int])]
    param([AllowNull()][AllowEmptyCollection()][string[]]$Opcoes)
    $max = 0
    foreach ($o in @($Opcoes)) {
        if ([string]$o -notmatch '(\d+(?:[.,]\d+)?)\s*([GM])\s*(?:bps|bit|b/s)') { continue }
        $v = [double]::Parse($Matches[1].Replace(',', '.'), [System.Globalization.CultureInfo]::InvariantCulture)
        if ($Matches[2] -eq 'G') { $v = $v * 1000 }
        if ($v -gt $max) { $max = [int]$v }
    }
    return $max
}

function Format-AkariInternalLinkSpeed {
    # 100 -> '100 Mbps', 2500 -> '2,5 Gbps'
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][double]$Mbps)
    if ($Mbps -lt 1000) { return ('{0} Mbps' -f [int][math]::Round($Mbps)) }
    $g = [math]::Round($Mbps / 1000, 1)
    $dec = 1
    if ($g -eq [math]::Floor($g)) { $dec = 0 }
    return ('{0} Gbps' -f (Format-AkariNumber -Value $g -Decimals $dec))
}

function Get-AkariInternalDisplaySource {
    # C# that lists the modes of each active screen (user32, reads only)
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
namespace Akari {
  public static class DisplayModes {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct DEVMODE {
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
      public ushort dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
      public uint dmFields;
      public int dmPositionX, dmPositionY;
      public uint dmDisplayOrientation, dmDisplayFixedOutput;
      public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
      public ushort dmLogPixels;
      public uint dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
      public uint dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct DISPLAY_DEVICE {
      public uint cb;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
      public uint StateFlags;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern bool EnumDisplayDevices(string device, uint index, ref DISPLAY_DEVICE info, uint flags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern bool EnumDisplaySettings(string device, int mode, ref DEVMODE info);
    // { width, height, current Hz, highest Hz at the same resolution } of each active screen
    public static int[][] Read() {
      List<int[]> screens = new List<int[]>();
      for (uint i = 0; i < 64; i++) {
        DISPLAY_DEVICE d = new DISPLAY_DEVICE();
        d.cb = (uint)Marshal.SizeOf(typeof(DISPLAY_DEVICE));
        if (!EnumDisplayDevices(null, i, ref d, 0)) { break; }
        // 1 = attached to the desktop, 8 = mirroring driver
        if ((d.StateFlags & 1) == 0 || (d.StateFlags & 8) != 0) { continue; }
        DEVMODE now = new DEVMODE();
        now.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
        if (!EnumDisplaySettings(d.DeviceName, -1, ref now)) { continue; }
        uint best = now.dmDisplayFrequency;
        for (int m = 0; m < 5000; m++) {
          DEVMODE mode = new DEVMODE();
          mode.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
          if (!EnumDisplaySettings(d.DeviceName, m, ref mode)) { break; }
          // 2 = interlaced
          if (mode.dmPelsWidth == now.dmPelsWidth && mode.dmPelsHeight == now.dmPelsHeight && (mode.dmDisplayFlags & 2) == 0 && mode.dmDisplayFrequency > best) { best = mode.dmDisplayFrequency; }
        }
        screens.Add(new int[] { (int)now.dmPelsWidth, (int)now.dmPelsHeight, (int)now.dmDisplayFrequency, (int)best });
      }
      return screens.ToArray();
    }
  }
}
"@
}

function Get-AkariInternalDisplayMode {
    # { Tela; Largura; Altura; Hz; HzMaximo } of each active screen (0 or 1 Hz = the driver does not say)
    [CmdletBinding()]
    param()
    $type = Add-AkariType -Name 'AkariDisplayModes' -TypeDefinition (Get-AkariInternalDisplaySource) -TypeName 'Akari.DisplayModes'
    $n = 0
    foreach ($s in $type::Read()) {
        $n++
        if ($s[2] -le 1) { continue }
        [pscustomobject]@{ Tela = $n; Largura = $s[0]; Altura = $s[1]; Hz = $s[2]; HzMaximo = $s[3] }
    }
}

function Test-AkariInternalStartupOff {
    # Was this startup entry turned off in the Task Manager? (first byte odd in StartupApproved)
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string[]]$Path)
    foreach ($p in $Path) {
        $v = Get-AkariRegistryValue -Path $p -Name $Name
        if (-not $v.Existe -or [string]$v.Tipo -ne 'Binary') { continue }
        $bytes = ConvertTo-AkariInternalByte -Value $v.Valor
        if ($bytes.Length -gt 0 -and ($bytes[0] -band 1) -eq 1) { return $true }
    }
    return $false
}

function Get-AkariInternalDiskCounter {
    # { Wear; Temperature; ... } of each disk (admin only)
    [CmdletBinding()]
    param()
    Get-PhysicalDisk -ErrorAction Stop | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
}

function Get-AkariInternalTweakEntry {
    # 'path|name' of every registry value that a tweak writes (registry and .reg tweaks)
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Tweak)
    $entradas = @()
    if ([string]$Tweak.tipo -eq 'registry') { $entradas = @($Tweak.registry) }
    elseif ([string]$Tweak.tipo -eq 'regfile') { $entradas = @((Get-AkariInternalRegFile -Path (Resolve-AkariAssetPath -RelativePath $Tweak.arquivo)).Entradas) }
    foreach ($e in $entradas) { if ($null -ne $e) { ('{0}|{1}' -f $e.path, $e.name).ToLowerInvariant() } }
}

function Get-AkariInternalStartupName {
    # Names of the active entries of a Run key
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$ApprovedPath)
    $p = Split-AkariInternalRegistryPath -Path $Path
    $base = Open-AkariInternalBaseKey -Hive $p.Hive
    $names = @()
    try {
        $key = $base.OpenSubKey($p.SubKey, $false)
        if ($null -ne $key) { try { $names = @($key.GetValueNames() | Where-Object { $_ }) } finally { $key.Dispose() } }
    } finally {
        $base.Dispose()
    }
    foreach ($n in $names) { if (-not (Test-AkariInternalStartupOff -Name $n -Path @($ApprovedPath))) { $n } }
}

# ---------------------------------------------------------------- engine

function Get-AkariInternalCheckScript {
    # Runs one check inside the pool; the functions of src/core are already in the session state
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return @'
param($AkariSync, $AppRoot, $DataRoot, $Language, $DryRun, $NoElevate, $Path, $Function, $Contexto)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if ($null -eq (Get-Variable -Name AkariCheckReady -Scope Global -ErrorAction SilentlyContinue)) {
    Initialize-AkariPath -AppRoot $AppRoot -DataRoot $DataRoot -NoCreate
    Initialize-AkariRuntime -DryRun:$DryRun -NoElevate:$NoElevate
    if ($null -ne $AkariSync) { Initialize-AkariLog -Sync $AkariSync -Worker }
    Initialize-AkariI18n -Language $Language
    $global:AkariCheckReady = $true
}
. $Path
& $Function -Contexto $Contexto
'@
}

function Open-AkariInternalCheckPool {
    # RunspacePool with the *-Akari* functions of this session (no module is read again)
    [CmdletBinding()]
    param([ValidateRange(1, 8)][int]$Maximo = 4)
    $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    # -ListImported: without it, a module of the user with the same function name would come first
    foreach ($f in @(Get-Command -CommandType Function -Name '*-Akari*' -ListImported)) {
        $iss.Commands.Add([System.Management.Automation.Runspaces.SessionStateFunctionEntry]::new($f.Name, $f.Definition))
    }
    $pool = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool($iss)
    [void]$pool.SetMinRunspaces(1)
    [void]$pool.SetMaxRunspaces($Maximo)
    $pool.Open()
    return $pool
}

function ConvertTo-AkariInternalUnavailable {
    # Result of a check that could not answer
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][ValidateSet('tempo', 'admin', 'ausente', 'erro')][string]$Motivo,
        [string]$Detalhe
    )
    $status = 'indisponivel'
    if ($Motivo -eq 'erro') { $status = 'erro' }
    $r = ConvertTo-AkariCheckResult -Id $Id -Status $status -Evidencia ('diag.comum.' + $Motivo) -Dados @{ motivo = $Motivo }
    if ($Detalhe) { $r.Dados.detalhe = $Detalhe }
    return $r
}

function ConvertFrom-AkariInternalCheckError {
    # Error of a check -> 'ausente' (cmdlet or class that this Windows does not have) or 'erro'
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Id, [Parameter(Mandatory)][System.Exception]$Exception)
    $e = $Exception
    while ($null -ne $e) {
        if ($e -is [System.Management.Automation.CommandNotFoundException]) { return (ConvertTo-AkariInternalUnavailable -Id $Id -Motivo ausente -Detalhe $e.Message) }
        if ($e -is [System.UnauthorizedAccessException]) { return (ConvertTo-AkariInternalUnavailable -Id $Id -Motivo admin -Detalhe $e.Message) }
        if ($null -eq $e.InnerException) { break }
        $e = $e.InnerException
    }
    return (ConvertTo-AkariInternalUnavailable -Id $Id -Motivo erro -Detalhe $e.Message)
}

function Invoke-AkariDiagnostico {
    <#
    .SYNOPSIS
        Runs the checks in parallel and returns the reading. Reads only.
    .DESCRIPTION
        At most 4 checks at a time. Each one has its own limit (timeoutSeg, 5 s by default; at least
        30 s in the deep reading, because a sleeping disk takes long to answer): over it, the check is
        reported as 'indisponivel' and its thread is left behind, so a stuck provider never holds the
        reading. The whole quick reading also has a limit (OrcamentoSegundos).
    .PARAMETER Check
        Items of diagnostico.json.
    .PARAMETER Contexto
        { SystemInfo; Tweaks } sent by the UI.
    .PARAMETER Profunda
        Also runs the checks with custo = profundo.
    .PARAMETER CheckRoot
        Folder of the check files (tests). Default: src/core/checks.
    .PARAMETER OrcamentoSegundos
        Limit of the whole reading. Default: 10 s (quick) or 300 s (deep).
    .PARAMETER Job
        Async job: progress { Feitas; Total; Resultado } and cancellation.
    .OUTPUTS
        { Data; Profunda; DuracaoMs; Cancelada; Idioma; Resultados }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Check,
        [hashtable]$Contexto = @{},
        [switch]$Profunda,
        [string]$CheckRoot,
        [ValidateRange(0, 3600)][double]$OrcamentoSegundos = 0,
        [object]$Job
    )
    $ErrorActionPreference = 'Stop'
    if (-not $CheckRoot) { $CheckRoot = Join-Path (Get-AkariPath -Name Src) 'core\checks' }
    if ($OrcamentoSegundos -le 0) {
        $OrcamentoSegundos = 10
        if ($Profunda) { $OrcamentoSegundos = 300 }
    }
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $data = Get-Date
    $ctx = @{ SystemInfo = $null; Tweaks = @(); Profunda = [bool]$Profunda; Agora = $data }
    foreach ($k in @($Contexto.Keys)) { $ctx[$k] = $Contexto[$k] }
    if ($null -eq $ctx.SystemInfo) { $ctx.SystemInfo = Get-AkariSystemInfo }

    $admin = [bool](Get-AkariRuntime).Admin
    $lista = @($Check | Where-Object { $Profunda -or [string]$_.custo -ne 'profundo' })
    $results = @{}
    $total = $lista.Count
    $queue = [System.Collections.Generic.List[object]]::new()
    foreach ($c in $lista) {
        $limite = Get-AkariInternalMember -Object $c -Name 'timeoutSeg'
        if ($null -eq $limite) { $limite = 5 }
        $ordem = [double]$limite
        if ($Profunda) { $limite = [math]::Max(30, [double]$limite) }
        $queue.Add([pscustomobject]@{ Id = [string]$c.id; Limite = [double]$limite; Ordem = $ordem; Admin = [bool]$c.requerAdmin; Profundo = [string]$c.custo -eq 'profundo' })
    }
    # The slow ones start first, so they share the time with the others
    $queue = [System.Collections.Generic.List[object]]@($queue | Sort-Object -Property @{ Expression = 'Ordem'; Descending = $true })

    $running = [System.Collections.Generic.List[object]]::new()
    $script = Get-AkariInternalCheckScript
    $runtime = Get-AkariRuntime
    $sync = Get-AkariInternalScriptValue -Name 'AkariSync'
    $max = 4
    $pool = $null
    $cancelada = $false
    $done = {
        param($Result)
        $results[$Result.Id] = $Result
        if ($null -ne $Job) { Send-AkariAsyncProgress -Job $Job -Data ([pscustomobject]@{ Feitas = $results.Count; Total = $total; Resultado = $Result }) }
    }
    try {
        while ($queue.Count -gt 0 -or $running.Count -gt 0) {
            if (-not $cancelada -and $null -ne $Job -and (Test-AkariAsyncCancel -Job $Job)) { $cancelada = $true; $queue.Clear() }
            $estourou = $watch.Elapsed.TotalSeconds -ge $OrcamentoSegundos
            if ($estourou) {
                foreach ($q in $queue.ToArray()) { & $done (ConvertTo-AkariInternalUnavailable -Id $q.Id -Motivo tempo) }
                $queue.Clear()
            }
            while ($running.Count -lt 4 -and $queue.Count -gt 0) {
                $q = $queue[0]
                $queue.RemoveAt(0)
                if ($q.Admin -and -not $admin) { & $done (ConvertTo-AkariInternalUnavailable -Id $q.Id -Motivo admin); continue }
                $path = Join-Path $CheckRoot ($q.Id + '.ps1')
                if (-not [System.IO.File]::Exists($path)) { & $done (ConvertTo-AkariInternalUnavailable -Id $q.Id -Motivo ausente -Detalhe 'file not found'); continue }
                if ($null -eq $pool) { $pool = Open-AkariInternalCheckPool -Maximo $max }
                $ps = [System.Management.Automation.PowerShell]::Create()
                $ps.RunspacePool = $pool
                [void]$ps.AddScript($script).AddParameters(@{
                        AkariSync = $sync; AppRoot = (Get-AkariPath -Name AppRoot); DataRoot = (Get-AkariPath -Name DataRoot); Language = (Get-AkariLanguage)
                        DryRun = [bool]$runtime.DryRun; NoElevate = [bool]$runtime.NoElevate
                        Path = $path; Function = (Get-AkariCheckFunctionName -Id $q.Id); Contexto = $ctx
                    })
                $running.Add([pscustomobject]@{ Id = $q.Id; Limite = $q.Limite; Profundo = $q.Profundo; PowerShell = $ps; Handle = $ps.BeginInvoke(); Relogio = [System.Diagnostics.Stopwatch]::StartNew() })
            }
            foreach ($r in $running.ToArray()) {
                if ($r.Handle.IsCompleted) {
                    [void]$running.Remove($r)
                    $res = $null
                    try {
                        $out = @($r.PowerShell.EndInvoke($r.Handle) | Where-Object { $null -ne $_ -and $null -ne $_.psobject.Properties['Status'] -and $null -ne $_.psobject.Properties['Id'] })
                        if ($out.Count -gt 0) {
                            $res = $out[$out.Count - 1]
                            if ($r.Profundo -and $res.Status -in 'atencao', 'conferir', 'ok') { Add-AkariInternalNote -Object $res -Name 'Profundo' -Value $true }
                        } else { $res = ConvertTo-AkariInternalUnavailable -Id $r.Id -Motivo erro -Detalhe 'no result' }
                    } catch {
                        $res = ConvertFrom-AkariInternalCheckError -Id $r.Id -Exception $_.Exception
                    } finally {
                        $r.PowerShell.Dispose()
                    }
                    & $done $res
                } elseif ($r.Relogio.Elapsed.TotalSeconds -ge $r.Limite -or $estourou -or $cancelada) {
                    # The thread may be stuck in a provider: ask it to stop, do not wait, and open another slot
                    [void]$running.Remove($r)
                    [void]$r.PowerShell.BeginStop($null, $null)
                    $max++
                    [void]$pool.SetMaxRunspaces($max)
                    if (-not $cancelada) { & $done (ConvertTo-AkariInternalUnavailable -Id $r.Id -Motivo tempo) }
                }
            }
            if ($running.Count -gt 0) { Start-Sleep -Milliseconds 20 }
        }
    } finally {
        # Never waits: a stuck thread ends on its own
        if ($null -ne $pool) { [void]$pool.BeginClose($null, $null) }
    }
    $ordered = @(foreach ($c in $lista) { if ($results.ContainsKey([string]$c.id)) { $results[[string]$c.id] } })
    return [pscustomobject]@{
        Data = $data; Profunda = [bool]$Profunda; DuracaoMs = [int]$watch.ElapsedMilliseconds; Cancelada = $cancelada; Idioma = (Get-AkariLanguage); Resultados = [object[]]$ordered
    }
}

# ---------------------------------------------------------------- history

function Get-AkariDiagnosticoFile {
    <#
    .SYNOPSIS
        Saved readings (diagnosticos\*.json), oldest first.
    .OUTPUTS
        [System.IO.FileInfo[]]
    #>
    [CmdletBinding()]
    param()
    $dir = Get-AkariPath -Name Diagnosticos
    if (-not [System.IO.Directory]::Exists($dir)) { return }
    Get-ChildItem -LiteralPath $dir -File -Filter '*.json' | Where-Object { $_.BaseName -match '^\d{4}-\d{2}-\d{2}_\d{4}(\d{2})?(-\d+)?$' } | Sort-Object -Property BaseName
}

function ConvertTo-AkariInternalSavedResult {
    # Result -> object of the schema
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Resultado)
    $lido = $null
    if ($null -ne $Resultado.LidoEm) { $lido = ([datetime]$Resultado.LidoEm).ToString('o') }
    $r = $Resultado
    return [ordered]@{
        id = $r.Id; status = $r.Status; confianca = $r.Confianca; agora = $r.Agora; esperado = $r.Esperado; evidencia = $r.Evidencia
        argumentos = [object[]]@($r.Argumentos); contagem = $r.Contagem; mudanca = $r.Mudanca; dados = $r.Dados; tweaks = [string[]]@($r.Tweaks)
        profundo = [bool]$r.Profundo; resolver = [string]$r.Resolver; lidoEm = $lido
    }
}

function ConvertFrom-AkariInternalSavedResult {
    # Object of the schema -> result
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Salvo)
    $r = $Salvo
    $dados = @{}
    if ($null -ne $r.dados) { foreach ($p in $r.dados.psobject.Properties) { $dados[$p.Name] = $p.Value } }
    $o = ConvertTo-AkariCheckResult -Id $r.id -Status $r.status -Confianca $r.confianca -Evidencia $r.evidencia -Agora $r.agora -Esperado $r.esperado `
        -Argumentos @($r.argumentos) -Contagem $r.contagem -Dados $dados -Tweaks @($r.tweaks) -Profundo:([bool]$r.profundo) -Resolver ([string]$r.resolver)
    if ($r.lidoEm) { $o.LidoEm = [datetime]$r.lidoEm }
    Add-AkariInternalNote -Object $o -Name 'Mudanca' -Value ([string]$r.mudanca)
    return $o
}

function Get-AkariDiagnostico {
    <#
    .SYNOPSIS
        Last saved reading, or $null. An unreadable file is skipped with an AVISO.
    .OUTPUTS
        { Data; Profunda; DuracaoMs; Idioma; Resultados; Profundos; Ultimos; Primeira } or $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    $ErrorActionPreference = 'Stop'
    $files = @(Get-AkariDiagnosticoFile)
    for ($i = $files.Count - 1; $i -ge 0; $i--) {
        try {
            $j = Read-AkariJson -Path $files[$i].FullName
            if ((Get-AkariInternalMember -Object $j -Name 'versao') -ne 1) { throw "'versao' must be 1" }
            $ultimos = @{}
            foreach ($p in $j.ultimos.psobject.Properties) { $ultimos[$p.Name] = [string]$p.Value }
            $res = foreach ($r in @($j.resultados)) { if ($null -ne $r) { ConvertFrom-AkariInternalSavedResult -Salvo $r } }
            $fundos = foreach ($r in @($j.profundos)) { if ($null -ne $r) { ConvertFrom-AkariInternalSavedResult -Salvo $r } }
            return [pscustomobject]@{
                Data = [datetime]$j.data; Profunda = [bool]$j.profunda; DuracaoMs = [int]$j.duracaoMs; Idioma = [string]$j.idioma; Resultados = [object[]]@($res)
                Profundos = [object[]]@($fundos); Ultimos = $ultimos; Primeira = [bool]$j.primeira
            }
        } catch {
            Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.manifesto.erroArquivo' -Arguments @($files[$i].Name, $_.Exception.Message))
        }
    }
    return $null
}

function Test-AkariDiagnosticoStale {
    <#
    .SYNOPSIS
        Is the reading out of date? Yes when the history has an action after it (also of a previous
        session) or when its texts are in another language.
    .PARAMETER Leitura
        Result of Get-AkariDiagnostico.
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][object]$Leitura)
    $idioma = [string](Get-AkariInternalMember -Object $Leitura -Name 'Idioma')
    if ($idioma -and $idioma -ne (Get-AkariLanguage)) { return $true }
    $ultima = @(Get-AkariHistory -Last 1) | Select-Object -First 1
    if ($null -eq $ultima) { return $false }
    try { return ([datetime]$ultima.data -gt [datetime]$Leitura.Data) } catch { return $true }
}

function Merge-AkariInternalDeepResult {
    # Findings that only the deep reading sees stay, with their date, until a deep reading answers
    # again: a quick reading that did not look for them must not say that they were solved.
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Leitura, [AllowNull()][object]$Anterior)
    $fundos = [ordered]@{}
    if ($null -ne $Anterior) { foreach ($p in @($Anterior.Profundos)) { if ($null -ne $p) { $fundos[$p.Id] = $p } } }
    $novos = @{}
    foreach ($r in @($Leitura.Resultados)) {
        if (-not $r.Profundo) { continue }
        $fundos.Remove($r.Id)
        if ($r.Status -notin 'atencao', 'conferir') { continue }
        $copia = $r.psobject.Copy()
        $copia.LidoEm = $Leitura.Data
        $fundos[$r.Id] = $copia
        $novos[$r.Id] = $true
    }
    $lista = [System.Collections.Generic.List[object]]::new()
    foreach ($r in @($Leitura.Resultados)) {
        # A problem seen now is more recent than the one of the deep reading
        if ($fundos.Contains($r.Id) -and -not $novos.ContainsKey($r.Id) -and $r.Status -notin 'atencao', 'conferir') { $lista.Add($fundos[$r.Id].psobject.Copy()) }
        else { $lista.Add($r) }
    }
    $lidos = @($Leitura.Resultados | ForEach-Object { $_.Id })
    foreach ($id in @($fundos.Keys)) { if ($lidos -notcontains $id) { $lista.Add($fundos[$id].psobject.Copy()) } }
    $Leitura.Resultados = [object[]]$lista.ToArray()
    foreach ($p in $fundos.Values) { Add-AkariInternalNote -Object $p -Name 'Mudanca' -Value '' }
    Add-AkariInternalNote -Object $Leitura -Name 'Profundos' -Value ([object[]]@($fundos.Values))
}

function Compare-AkariDiagnostico {
    <#
    .SYNOPSIS
        Marks each result of a reading as novo, resolvido or igual against the previous one.
    .DESCRIPTION
        Only conclusive answers count (atencao, conferir, ok): a check that could not answer keeps the
        last answer it had. A check seen for the first time has no mark. A finding of the deep reading
        stays in the quick ones, with its date (LidoEm).
    .PARAMETER Leitura
        Result of Invoke-AkariDiagnostico.
    .PARAMETER Anterior
        Result of Get-AkariDiagnostico or $null.
    .OUTPUTS
        The same reading, with Mudanca in each result, Profundos, Ultimos and Primeira.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][object]$Leitura,
        [AllowNull()][object]$Anterior
    )
    Merge-AkariInternalDeepResult -Leitura $Leitura -Anterior $Anterior
    $ultimos = @{}
    if ($null -ne $Anterior) { foreach ($k in @($Anterior.Ultimos.Keys)) { $ultimos[$k] = [string]$Anterior.Ultimos[$k] } }
    foreach ($r in @($Leitura.Resultados)) {
        $mudanca = ''
        $ruim = $r.Status -in 'atencao', 'conferir'
        if ($ruim -or $r.Status -eq 'ok') {
            if ($ultimos.ContainsKey($r.Id)) {
                $eraRuim = $ultimos[$r.Id] -in 'atencao', 'conferir'
                $mudanca = 'igual'
                if ($ruim -and -not $eraRuim) { $mudanca = 'novo' }
                elseif (-not $ruim -and $eraRuim) { $mudanca = 'resolvido' }
            }
            $ultimos[$r.Id] = [string]$r.Status
        }
        Add-AkariInternalNote -Object $r -Name 'Mudanca' -Value $mudanca
    }
    Add-AkariInternalNote -Object $Leitura -Name 'Ultimos' -Value $ultimos
    Add-AkariInternalNote -Object $Leitura -Name 'Primeira' -Value ($null -eq $Anterior)
    return $Leitura
}

function Save-AkariDiagnostico {
    <#
    .SYNOPSIS
        Saves a compared reading in diagnosticos\yyyy-MM-dd_HHmm.json and keeps the last 30.
    .DESCRIPTION
        Data of the app, like stats.json: it is also saved in -DryRun.
    .PARAMETER Leitura
        Result of Compare-AkariDiagnostico.
    .OUTPUTS
        File path, or $null with -WhatIf.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Leitura)
    $ErrorActionPreference = 'Stop'
    $dir = Get-AkariPath -Name Diagnosticos
    if (-not $PSCmdlet.ShouldProcess($dir, 'Save the reading')) { return $null }
    if (-not [System.IO.Directory]::Exists($dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $base = $Leitura.Data.ToString('yyyy-MM-dd_HHmm', $inv)
    if ([System.IO.File]::Exists((Join-Path $dir ($base + '.json')))) { $base = $Leitura.Data.ToString('yyyy-MM-dd_HHmmss', $inv) }
    $name = $base
    $n = 2
    while ([System.IO.File]::Exists((Join-Path $dir ($name + '.json')))) { $name = '{0}-{1}' -f $base, $n; $n++ }
    $file = Join-Path $dir ($name + '.json')
    $res = foreach ($r in @($Leitura.Resultados)) { ConvertTo-AkariInternalSavedResult -Resultado $r }
    $fundos = foreach ($r in @($Leitura.Profundos)) { ConvertTo-AkariInternalSavedResult -Resultado $r }
    $json = [ordered]@{
        versao = 1; data = $Leitura.Data.ToString('o'); profunda = [bool]$Leitura.Profunda; duracaoMs = [int]$Leitura.DuracaoMs; idioma = [string]$Leitura.Idioma
        primeira = [bool]$Leitura.Primeira; ultimos = $Leitura.Ultimos; resultados = [object[]]@($res); profundos = [object[]]@($fundos)
    }
    Write-AkariJson -Path $file -InputObject $json -Confirm:$false
    $all = @(Get-AkariDiagnosticoFile)
    for ($i = 0; $i -lt $all.Count - 30; $i++) {
        try { [System.IO.File]::Delete($all[$i].FullName) } catch { Write-Verbose $_.Exception.Message }
    }
    return $file
}

function Get-AkariDiagnosticoResumo {
    <#
    .SYNOPSIS
        Counts of a reading by group.
    .PARAMETER Resultado
        Results of a reading.
    .OUTPUTS
        { Atencao; Conferir; Ok; SemLeitura; Total }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([AllowNull()][AllowEmptyCollection()][object[]]$Resultado)
    $c = @{ atencao = 0; conferir = 0; ok = 0; indisponivel = 0; erro = 0 }
    $total = 0
    foreach ($r in @($Resultado)) { if ($null -ne $r) { $c[[string]$r.Status]++; $total++ } }
    return [pscustomobject]@{ Atencao = $c.atencao; Conferir = $c.conferir; Ok = $c.ok; SemLeitura = $c.indisponivel + $c.erro; Total = $total }
}

# ---------------------------------------------------------------- links

function Get-AkariDiagnosticoTweak {
    <#
    .SYNOPSIS
        Tweaks that solve a finding: the ones of diagnostico.json plus the ones the check found.
        Only visible tweaks, in manifest order.
    .PARAMETER Check
        Item of diagnostico.json.
    .PARAMETER Resultado
        Result of the check.
    .PARAMETER Tweak
        Tweaks of the manifest.
    .OUTPUTS
        Tweak objects.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Check,
        [Parameter(Mandatory)][object]$Resultado,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Tweak
    )
    if ($Resultado.Status -notin 'atencao', 'conferir') { return }
    $ids = @($Check.tweaks) + @($Resultado.Tweaks)
    foreach ($t in $Tweak) {
        if ($ids -contains [string]$t.id -and (Get-AkariInternalMember -Object $t -Name 'Visivel') -ne $false) { $t }
    }
}

function Test-AkariDiagnosticoRecomendado {
    <#
    .SYNOPSIS
        May this tweak be offered in "Ativar os N recomendados"? Low risk, reversible, not
        experimental and not advanced.
    .PARAMETER Tweak
        Tweak of the manifest.
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][object]$Tweak)
    return ([string]$Tweak.risco -eq 'baixo' -and [bool]$Tweak.reversivel -and
        -not [bool](Get-AkariInternalMember -Object $Tweak -Name 'experimental') -and -not [bool](Get-AkariInternalMember -Object $Tweak -Name 'avancado'))
}

# ---------------------------------------------------------------- report

function Protect-AkariReportText {
    <#
    .SYNOPSIS
        Removes personal data from a text: user, computer, profile paths, SID, MAC, IP and e-mail.
    .PARAMETER Text
        Text to clean.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyString()][string]$Text)
    if (-not $Text) { return '' }
    $x = '***'
    $t = $Text
    $t = [regex]::Replace($t, '(?i)\b[A-Z]:\\Users\\[^\\\r\n]+', 'C:\Users\' + $x)
    $t = [regex]::Replace($t, '\bS-1-\d+(-\d+)+\b', $x)
    $t = [regex]::Replace($t, '(?i)\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b', $x)
    $t = [regex]::Replace($t, '(?i)\b[0-9A-F]{2}([:-][0-9A-F]{2}){5}\b', $x)
    $t = [regex]::Replace($t, '(?<![\d.])((25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(25[0-5]|2[0-4]\d|1?\d?\d)(?![\d.])', $x)
    $t = [regex]::Replace($t, '(?i)(?<![0-9A-F:])(?=[0-9A-F:]*::|(?:[0-9A-F]{1,4}:){7})[0-9A-F:]{3,}(%\w+)?(?![0-9A-F:])', $x)
    foreach ($name in @([Environment]::MachineName, [Environment]::UserName, [Environment]::UserDomainName)) {
        if ($name -and $name.Length -ge 2) { $t = [regex]::Replace($t, '(?i)(?<![\p{L}\p{N}])' + [regex]::Escape($name) + '(?![\p{L}\p{N}])', $x) }
    }
    return $t
}

function Format-AkariDiagnosticoReport {
    <#
    .SYNOPSIS
        Short anonymous Markdown of a reading, for support on Discord.
    .DESCRIPTION
        Windows version, CPU, GPU, RAM, the findings (atencao and conferir) with Agora -> Esperado and
        the names of the checks that did not answer. Every value read from the PC goes through Protect-AkariReportText.
    .PARAMETER Leitura
        Compared reading.
    .PARAMETER Check
        Items of diagnostico.json.
    .PARAMETER SystemInfo
        Result of Get-AkariSystemInfo.
    .OUTPUTS
        [string] (CRLF)
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][object]$Leitura,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Check,
        [AllowNull()][object]$SystemInfo
    )
    $lines = [System.Collections.Generic.List[string]]::new()
    $quando = Get-AkariText -Key 'tempo.dataHora' -Arguments @((Format-AkariDate -Date $Leitura.Data -Format dataCompleta), (Format-AkariDate -Date $Leitura.Data -Format hora))
    $lines.Add(('**{0}** (v{1}, {2})' -f (Get-AkariText -Key 'diag.relatorio.titulo'), (Get-AkariAppInfo).Versao, $quando))
    if ($null -ne $SystemInfo) {
        $win = '{0} {1} (build {2})' -f $SystemInfo.WindowsNome, $SystemInfo.DisplayVersion, $SystemInfo.Build
        $gpu = @(@($SystemInfo.Gpus) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_.Nome }) -join ' + '
        $ram = '{0} GB {1}' -f (Format-AkariNumber -Value ([double]$SystemInfo.RamGB) -Decimals 0), $SystemInfo.RamTipo
        if ($SystemInfo.RamMTs) { $ram = '{0} {1} MT/s' -f $ram.Trim(), $SystemInfo.RamMTs }
        foreach ($p in @(@('Windows', $win), @('CPU', [string]$SystemInfo.CpuNome), @('GPU', $gpu), @('RAM', $ram.Trim()))) {
            $lines.Add(('- {0}: {1}' -f $p[0], (Protect-AkariReportText -Text $p[1])))
        }
    }
    $byId = @{}
    foreach ($c in $Check) { $byId[[string]$c.id] = $c }
    $algum = $false
    foreach ($grupo in 'atencao', 'conferir') {
        $itens = @($Leitura.Resultados | Where-Object { $_.Status -eq $grupo -and $byId.ContainsKey($_.Id) })
        if ($itens.Count -eq 0) { continue }
        $algum = $true
        $lines.Add('')
        $lines.Add(('**{0}** ({1})' -f (Get-AkariText -Key ('diag.grupo.' + $grupo)), $itens.Count))
        foreach ($r in $itens) {
            $txt = '- ' + (Get-AkariText -Key $byId[$r.Id].titulo)
            $agora = Protect-AkariReportText -Text $r.Agora
            $esperado = Protect-AkariReportText -Text $r.Esperado
            if ($agora -and $esperado) { $txt += ': {0} {1} {2}' -f $agora, [char]0x2192, $esperado }
            elseif ($agora) { $txt += ': ' + $agora }
            if ($r.Confianca -eq 'provavel') { $txt += ' ({0})' -f (Get-AkariText -Key 'diag.selo.provavel').ToLowerInvariant() }
            if ($null -ne $r.LidoEm) { $txt = Get-AkariText -Key 'diag.evidencia.profunda' -Arguments @($txt, (Format-AkariDate -Date $r.LidoEm -Format dataCurta)) }
            $lines.Add($txt)
        }
    }
    # A check without an answer is not a healthy one
    $mudos = @($Leitura.Resultados | Where-Object { $_.Status -in 'indisponivel', 'erro' -and $byId.ContainsKey($_.Id) })
    if (-not $algum) {
        $key = 'diag.relatorio.semAchados'
        if ($mudos.Count -gt 0) { $key = 'diag.relatorio.semAchadosParcial' }
        if (@($Leitura.Resultados | Where-Object { $_.Status -eq 'ok' }).Count -eq 0) { $key = 'diag.relatorio.semResposta' }
        $lines.Add('')
        $lines.Add((Get-AkariText -Key $key))
    }
    if ($mudos.Count -gt 0) {
        $lines.Add('')
        $lines.Add(('**{0}** ({1}): {2}' -f (Get-AkariText -Key 'diag.grupo.semLeitura'), $mudos.Count, (@($mudos | ForEach-Object { Get-AkariText -Key $byId[$_.Id].titulo }) -join ', ')))
    }
    return ($lines -join "`r`n")
}

# ---------------------------------------------------------------- guides

function Read-AkariGuia {
    <#
    .SYNOPSIS
        Guide of config/guias as cards: '# title', intro and one '## step' per card.
    .DESCRIPTION
        <id>.md is pt-BR and <id>.en.md is English; without the English file the pt-BR one is used.
    .PARAMETER Id
        Guide id.
    .PARAMETER Root
        Folder of the guides (tests).
    .OUTPUTS
        { Id; Titulo; Intro; Passos ({ Numero; Titulo; Texto }[]) } or $null when the guide does not exist.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')][string]$Id,
        [string]$Root
    )
    $ErrorActionPreference = 'Stop'
    if (-not $Root) { $Root = Join-Path (Get-AkariPath -Name Config) 'guias' }
    $file = Join-Path $Root ($Id + '.md')
    if ((Get-AkariLanguage) -eq 'en') {
        $en = Join-Path $Root ($Id + '.en.md')
        if ([System.IO.File]::Exists($en)) { $file = $en }
    }
    if (-not [System.IO.File]::Exists($file)) { return $null }
    $titulo = ''
    $intro = [System.Collections.Generic.List[string]]::new()
    $passos = [System.Collections.Generic.List[object]]::new()
    $texto = $intro
    foreach ($line in [System.IO.File]::ReadAllLines($file, [System.Text.Encoding]::UTF8)) {
        if ($line -match '^#\s+(.+)$') { $titulo = $Matches[1].Trim(); continue }
        if ($line -match '^##\s+(.+)$') {
            $texto = [System.Collections.Generic.List[string]]::new()
            $passos.Add([pscustomobject]@{ Numero = $passos.Count + 1; Titulo = $Matches[1].Trim(); Texto = $texto })
            continue
        }
        # A line break of the file is a space, an empty line is a paragraph; **bold** has no style in the cards
        $t = ($line.Trim() -replace '\*\*', '') -replace '^[-*]\s+', ([string][char]0x2022 + ' ')
        $texto.Add($t)
    }
    $join = {
        param($List)
        $s = ''
        foreach ($p in $List) {
            if ($p -eq '') { if ($s -and -not $s.EndsWith("`n")) { $s += "`n" }; continue }
            if ($s -and -not $s.EndsWith("`n")) { if ($p[0] -eq [char]0x2022) { $s += "`n" } else { $s += ' ' } }
            $s += $p
        }
        $s.Trim()
    }
    foreach ($p in $passos) { $p.Texto = & $join $p.Texto }
    return [pscustomobject]@{ Id = $Id; Titulo = $titulo; Intro = (& $join $intro); Passos = $passos.ToArray() }
}
