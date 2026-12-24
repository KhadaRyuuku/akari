Set-StrictMode -Version Latest
# Akari Optimizer v5 - Winget.ps1 (owner: Integracoes)
# Apps of the catalog: winget / msstore (through winget) / url (pinned download).
# Status from Microsoft.WinGet.Client when present, otherwise one 'winget list' and
# one 'winget upgrade' parsed by column position (headers are localized).
# This file only defines functions: it is dot-sourced by the UI and by workers.

function Get-AkariInternalWingetCode {
    <#
    .SYNOPSIS
        winget return codes used here (HRESULT as Int32, winget docs/returnCodes.md).
    .OUTPUTS
        [hashtable]
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    return @{
        NoApplicationsFound     = -1978335212   # 0x8A150014
        UpdateNotApplicable     = -1978335189   # 0x8A15002B
        PackageAlreadyInstalled = -1978335135   # 0x8A150061
        RebootToFinish          = -1978334967   # 0x8A150109
        RebootForInstall        = -1978334966   # 0x8A15010A
        AlreadyInstalled        = -1978334963   # 0x8A15010D
    }
}

function ConvertFrom-AkariInternalConsoleText {
    <#
    .SYNOPSIS
        Cleans console output: ANSI escapes, backspaces and carriage-return overwrites.
    .DESCRIPTION
        Each line keeps what a console would show at the end: for "a\rb" the last
        non-blank segment. Trailing spaces are removed. Empty lines are kept.
    .PARAMETER Text
        Raw output.
    .OUTPUTS
        [string] lines (enumerated).
    #>
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Text)
    if ($null -eq $Text -or $Text.Length -eq 0) { return }
    $t = [regex]::Replace($Text, '\x1B\[[0-9;?]*[ -/]*[@-~]', '')
    $t = $t.Replace("`r`n", "`n")
    foreach ($bruta in $t.Split([char]"`n")) {
        $linha = $bruta
        if ($linha.IndexOf([char]8) -ge 0) {
            $sb = New-Object System.Text.StringBuilder
            foreach ($c in $linha.ToCharArray()) {
                if ($c -eq [char]8) { if ($sb.Length -gt 0) { [void]$sb.Remove($sb.Length - 1, 1) } }
                else { [void]$sb.Append($c) }
            }
            $linha = $sb.ToString()
        }
        if ($linha.IndexOf([char]"`r") -ge 0) {
            $ultimo = ''
            foreach ($seg in $linha.Split([char]"`r")) { if ($seg.Trim().Length -gt 0) { $ultimo = $seg } }
            $linha = $ultimo
        }
        $linha.TrimEnd()
    }
}

function Test-AkariInternalNoiseLine {
    <#
    .SYNOPSIS
        True for spinner frames, progress bars and empty lines of winget output.
    .PARAMETER Line
        Clean line.
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][AllowEmptyString()][string]$Line)
    if ($null -eq $Line -or $Line.Trim().Length -eq 0) { return $true }
    if ($Line -match '^\s*[-\\|/]\s*$') { return $true }
    if ($Line.IndexOf([char]0x2588) -ge 0 -or $Line.IndexOf([char]0x2592) -ge 0) { return $true }
    if ($Line -match '^\s*[\d.,]+\s*[KMG]?B\s*/\s*[\d.,]+\s*[KMG]?B\s*$') { return $true }
    if ($Line -match '^\s*\d{1,3}\s*%\s*$') { return $true }
    return $false
}

function Get-AkariInternalCharWidth {
    <#
    .SYNOPSIS
        Console cell width of a UTF-16 code unit.
    .DESCRIPTION
        0 for marks/format characters (UnicodeCategory Mn, Me, Cf) and for a low surrogate;
        2 for East Asian wide/fullwidth ranges, wide emoji of the BMP and a high surrogate
        (the pair counts 2: supplementary-plane emoji and CJK extensions are wide); else 1.
    .PARAMETER Char
        Character.
    .OUTPUTS
        [int] 0, 1 or 2.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][char]$Char)
    $c = [int]$Char
    if ($c -ge 0xDC00 -and $c -le 0xDFFF) { return 0 }
    if ($c -ge 0xD800 -and $c -le 0xDBFF) { return 2 }
    $cat = [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($Char)
    if ($cat -eq [System.Globalization.UnicodeCategory]::NonSpacingMark -or
        $cat -eq [System.Globalization.UnicodeCategory]::EnclosingMark -or
        $cat -eq [System.Globalization.UnicodeCategory]::Format) { return 0 }
    if (($c -ge 0x1100 -and $c -le 0x115F) -or ($c -ge 0x2E80 -and $c -le 0xA4CF) -or ($c -ge 0xAC00 -and $c -le 0xD7A3) -or
        ($c -ge 0xF900 -and $c -le 0xFAFF) -or ($c -ge 0xFE30 -and $c -le 0xFE4F) -or ($c -ge 0xFF00 -and $c -le 0xFF60) -or
        ($c -ge 0xFFE0 -and $c -le 0xFFE6)) { return 2 }
    # emoji with East Asian Width = W inside the BMP
    $emoji = @(0x231A, 0x231B, 0x23E9, 0x23EA, 0x23EB, 0x23EC, 0x23F0, 0x23F3, 0x25FD, 0x25FE, 0x2614, 0x2615, 0x267F, 0x2693,
        0x26A1, 0x26AA, 0x26AB, 0x26BD, 0x26BE, 0x26C4, 0x26C5, 0x26CE, 0x26D4, 0x26EA, 0x26F2, 0x26F3, 0x26F5, 0x26FA, 0x26FD,
        0x2705, 0x270A, 0x270B, 0x2728, 0x274C, 0x274E, 0x2753, 0x2754, 0x2755, 0x2757, 0x2795, 0x2796, 0x2797, 0x27B0, 0x27BF,
        0x2B1B, 0x2B1C, 0x2B50, 0x2B55)
    if (($c -ge 0x2648 -and $c -le 0x2653) -or $emoji -contains $c) { return 2 }
    return 1
}

function ConvertTo-AkariInternalCellMap {
    <#
    .SYNOPSIS
        Cell position of each character of a line (winget pads by display width).
    .PARAMETER Line
        Line.
    .OUTPUTS
        [int[]] start cell of each char, plus one final entry with the total width.
    #>
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Line)
    $map = New-Object 'int[]' ($Line.Length + 1)
    $pos = 0
    $largo = $false
    foreach ($ch in $Line.ToCharArray()) { if ([int]$ch -ge 0x0300 -or [int]$ch -eq 0x00AD) { $largo = $true; break } }
    if (-not $largo) {
        for ($i = 0; $i -le $Line.Length; $i++) { $map[$i] = $i }
        return , $map
    }
    for ($i = 0; $i -lt $Line.Length; $i++) {
        $map[$i] = $pos
        $pos += Get-AkariInternalCharWidth -Char $Line[$i]
    }
    $map[$Line.Length] = $pos
    return , $map
}

function Get-AkariInternalCellText {
    <#
    .SYNOPSIS
        Text of a line between two cell positions (End = -1 means to the end).
    .PARAMETER Line
        Line.
    .PARAMETER Map
        Result of ConvertTo-AkariInternalCellMap.
    .PARAMETER Start
        First cell.
    .PARAMETER End
        Cell after the last one, or -1.
    .OUTPUTS
        [string] trimmed.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][string]$Line, [int[]]$Map, [int]$Start, [int]$End)
    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $Line.Length; $i++) {
        $p = $Map[$i]
        if ($p -lt $Start) { continue }
        if ($End -ge 0 -and $p -ge $End) { break }
        [void]$sb.Append($Line[$i])
    }
    return $sb.ToString().Trim()
}

function Get-AkariInternalCellChar {
    <#
    .SYNOPSIS
        Character that starts exactly at a cell ($null when the cell is inside a wide char or past the end).
    .PARAMETER Line
        Line.
    .PARAMETER Map
        Cell map.
    .PARAMETER Cell
        Cell position.
    .OUTPUTS
        [string] one character or $null.
    #>
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Line, [int[]]$Map, [int]$Cell)
    for ($i = 0; $i -lt $Line.Length; $i++) {
        if ($Map[$i] -eq $Cell) { return [string]$Line[$i] }
        if ($Map[$i] -gt $Cell) { return $null }
    }
    return $null
}

function ConvertFrom-AkariWingetTable {
    <#
    .SYNOPSIS
        Parses the tables of 'winget list' / 'winget upgrade' by column position.
    .DESCRIPTION
        A table is the line before a dashed line (header) plus the rows after it up to an
        empty line. Columns start where a header word starts (the header text is localized
        and never compared); a start is kept only if every row has a space just before it.
        Columns: 0 name, 1 id, 2 version; with 5+ columns 3 = available and the last =
        source; with 4 columns the 4th is 'available' when it holds versions. IDs cut with
        an ellipsis are returned without it and with Truncado = $true.
    .PARAMETER Text
        Raw output of winget (progress, \r and spinner frames are handled).
    .OUTPUTS
        { Nome; Id; Versao; Disponivel; Origem; Truncado }[]
    #>
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Text)
    $linhas = @(ConvertFrom-AkariInternalConsoleText -Text $Text)
    for ($i = 1; $i -lt $linhas.Count; $i++) {
        if ($linhas[$i] -notmatch '^\s*-{10,}\s*$') { continue }
        $h = $i - 1
        while ($h -ge 0 -and (Test-AkariInternalNoiseLine -Line $linhas[$h])) { $h-- }
        if ($h -lt 0) { continue }
        $cab = $linhas[$h]
        $cabMap = ConvertTo-AkariInternalCellMap -Line $cab
        $inicios = New-Object System.Collections.Generic.List[int]
        for ($k = 0; $k -lt $cab.Length; $k++) {
            if ($cab[$k] -ne ' ' -and ($k -eq 0 -or $cab[$k - 1] -eq ' ')) { $inicios.Add($cabMap[$k]) }
        }
        if ($inicios.Count -lt 3) { continue }

        $rows = New-Object System.Collections.Generic.List[string]
        for ($j = $i + 1; $j -lt $linhas.Count; $j++) {
            $l = $linhas[$j]
            if ($l.Trim().Length -eq 0) { break }
            if ($l -match '^\s*-{10,}\s*$') { if ($rows.Count -gt 0) { $rows.RemoveAt($rows.Count - 1) }; break }
            if ($l -match '^\s*[-\\|/]\s*$') { continue }
            # prose after the table ('11 upgrades available.', '... explicit targeting:') ends it
            if ($l.TrimEnd() -match '[.:]$' -and $l.Trim() -notmatch '\s{2,}') { break }
            $rows.Add($l)
        }
        $maps = @{}
        foreach ($r in $rows) { $maps[$r] = ConvertTo-AkariInternalCellMap -Line $r }

        $cols = New-Object System.Collections.Generic.List[int]
        $cols.Add($inicios[0])
        for ($c = 1; $c -lt $inicios.Count; $c++) {
            $cel = $inicios[$c]
            $valida = $true
            foreach ($r in $rows) {
                $m = $maps[$r]
                if ($m[$r.Length] -le $cel) { continue }
                $antes = Get-AkariInternalCellChar -Line $r -Map $m -Cell ($cel - 1)
                if ($antes -ne ' ') { $valida = $false; break }
            }
            if ($valida) { $cols.Add($cel) }
        }
        if ($cols.Count -lt 3) { continue }

        $valores = New-Object System.Collections.Generic.List[object]
        foreach ($r in $rows) {
            $m = $maps[$r]
            $campos = for ($c = 0; $c -lt $cols.Count; $c++) {
                $fim = -1
                if ($c + 1 -lt $cols.Count) { $fim = $cols[$c + 1] }
                Get-AkariInternalCellText -Line $r -Map $m -Start $cols[$c] -End $fim
            }
            $valores.Add([object[]]@($campos))
        }
        $quatroDisponivel = $false
        if ($cols.Count -eq 4) {
            # source names only (winget/msstore) = Source column; any version-like value = Available
            $vals = @($valores | ForEach-Object { [string]$_[3] } | Where-Object { $_ })
            $soOrigem = $vals.Count -gt 0 -and @($vals | Where-Object { $_ -notmatch '^(winget|msstore)$' }).Count -eq 0
            if (-not $soOrigem) { foreach ($v in $vals) { if ($v -match '^\d') { $quatroDisponivel = $true; break } } }
        }
        foreach ($v in $valores) {
            $id = [string]$v[1]
            if (-not $id) { continue }
            $trunc = $false
            if ($id.EndsWith([string][char]0x2026)) { $id = $id.Substring(0, $id.Length - 1); $trunc = $true }
            elseif ($id.EndsWith('...')) { $id = $id.Substring(0, $id.Length - 3); $trunc = $true }
            $disp = $null
            $origem = $null
            if ($cols.Count -ge 5) { $disp = $v[3]; $origem = $v[$cols.Count - 1] }
            elseif ($cols.Count -eq 4) { if ($quatroDisponivel) { $disp = $v[3] } else { $origem = $v[3] } }
            if (-not $disp) { $disp = $null }
            if (-not $origem) { $origem = $null }
            [pscustomobject]@{ Nome = $v[0]; Id = $id.Trim(); Versao = $v[2]; Disponivel = $disp; Origem = $origem; Truncado = $trunc }
        }
    }
}

function Invoke-AkariInternalExe {
    <#
    .SYNOPSIS
        Runs an executable hidden with redirected output and a timeout (no log per line).
    .DESCRIPTION
        Used for winget (UTF-8 when redirected) and nvidia-smi. Kills the process on timeout.
    .PARAMETER FilePath
        Absolute path of the executable.
    .PARAMETER ArgumentList
        Arguments (quoted by ConvertTo-AkariInternalArgumentString).
    .PARAMETER TimeoutSeconds
        Timeout. Default 300.
    .PARAMETER Utf8
        Decode the output as UTF-8 (otherwise the OEM code page).
    .OUTPUTS
        { ExitCode; Texto; Saida (clean lines); TimedOut }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [ValidateRange(1, 86400)][int]$TimeoutSeconds = 300,
        [switch]$Utf8
    )
    $ErrorActionPreference = 'Stop'
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $FilePath
    $psi.Arguments = ConvertTo-AkariInternalArgumentString -ArgumentList $ArgumentList
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $enc = [System.Text.Encoding]::UTF8
    if (-not $Utf8) { $enc = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage) }
    $psi.StandardOutputEncoding = $enc
    $psi.StandardErrorEncoding = $enc
    $p = [System.Diagnostics.Process]::Start($psi)
    try {
        $tOut = $p.StandardOutput.ReadToEndAsync()
        $tErr = $p.StandardError.ReadToEndAsync()
        $saiu = $p.WaitForExit($TimeoutSeconds * 1000)
        if (-not $saiu) {
            try { $p.Kill() } catch { Write-Verbose $_.Exception.Message }
            [void]$p.WaitForExit(5000)
        } else {
            $p.WaitForExit()
        }
        $texto = ''
        if ($tOut.Wait(5000)) { $texto = $tOut.Result }
        if ($tErr.Wait(2000) -and $tErr.Result) { $texto = $texto + "`n" + $tErr.Result }
        $code = -1
        if ($saiu) { $code = $p.ExitCode }
        return [pscustomobject]@{
            ExitCode = $code
            Texto    = $texto
            Saida    = @(ConvertFrom-AkariInternalConsoleText -Text $texto | Where-Object { -not (Test-AkariInternalNoiseLine -Line $_) })
            TimedOut = -not $saiu
        }
    } finally {
        $p.Dispose()
    }
}

function Invoke-AkariInternalWaitProcess {
    <#
    .SYNOPSIS
        Starts a process (visible or hidden) and waits for it with a timeout.
    .PARAMETER FilePath
        Absolute path of the executable.
    .PARAMETER ArgumentList
        Arguments.
    .PARAMETER Hidden
        Hidden window.
    .PARAMETER TimeoutSeconds
        Timeout.
    .PARAMETER KillOnTimeout
        Kill the process when the timeout expires (otherwise it is left open).
    .PARAMETER WaitTree
        After the process exits, also wait (same timeout) for the processes it started
        (installers that hand over to a child before the file can be deleted).
    .OUTPUTS
        { ExitCode; TimedOut }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [switch]$Hidden,
        [ValidateRange(1, 86400)][int]$TimeoutSeconds = 300,
        [switch]$KillOnTimeout,
        [switch]$WaitTree
    )
    $ErrorActionPreference = 'Stop'
    $p = @{ FilePath = $FilePath; PassThru = $true }
    $args2 = ConvertTo-AkariInternalArgumentString -ArgumentList $ArgumentList
    if ($args2) { $p.ArgumentList = $args2 }
    if ($Hidden) { $p.WindowStyle = 'Hidden' }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $inicio = (Get-Date).AddSeconds(-1)
    $proc = Start-Process @p
    $null = $proc.Handle
    $raiz = $proc.Id
    $saiu = $proc.WaitForExit($TimeoutSeconds * 1000)
    if (-not $saiu) {
        if ($KillOnTimeout) { try { $proc.Kill() } catch { Write-Verbose $_.Exception.Message } }
        return [pscustomobject]@{ ExitCode = $null; TimedOut = $true }
    }
    $code = $proc.ExitCode
    if ($WaitTree) {
        while (@(Get-AkariInternalChildProcessId -ParentId $raiz -Since $inicio).Count -gt 0) {
            if ($sw.Elapsed.TotalSeconds -ge $TimeoutSeconds) { return [pscustomobject]@{ ExitCode = $code; TimedOut = $true } }
            Start-Sleep -Milliseconds 500
        }
    }
    return [pscustomobject]@{ ExitCode = $code; TimedOut = $false }
}

function Get-AkariInternalChildProcessId {
    <#
    .SYNOPSIS
        Ids of the live descendants of a process started after a given time (read-only).
    .PARAMETER ParentId
        Root process id (may have exited already).
    .PARAMETER Since
        Only processes created after this time (guards against reused ids).
    .OUTPUTS
        [int[]]
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][int]$ParentId, [Parameter(Mandatory)][datetime]$Since)
    $todos = @(Get-AkariInternalCimData -ClassName Win32_Process | Where-Object {
            $null -ne $_.CreationDate -and $_.CreationDate -ge $Since })
    $pais = New-Object System.Collections.Generic.HashSet[int]
    [void]$pais.Add($ParentId)
    $achou = $true
    $ids = New-Object System.Collections.Generic.List[int]
    while ($achou) {
        $achou = $false
        foreach ($pr in $todos) {
            $id = [int]$pr.ProcessId
            if ($pais.Contains([int]$pr.ParentProcessId) -and -not $pais.Contains($id)) {
                [void]$pais.Add($id)
                $ids.Add($id)
                $achou = $true
            }
        }
    }
    return $ids.ToArray()
}

function Get-AkariInternalAppInstallerLocation {
    <#
    .SYNOPSIS
        InstallLocation of the newest Microsoft.DesktopAppInstaller package (under Program Files\WindowsApps).
    .OUTPUTS
        [string] or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    try {
        $pkg = @(Get-AppxPackage -Name Microsoft.DesktopAppInstaller -ErrorAction Stop | Sort-Object -Property { [version]$_.Version } -Descending) | Select-Object -First 1
        if ($null -eq $pkg -or -not $pkg.InstallLocation) { return $null }
        $raiz = [System.IO.Path]::GetFullPath((Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'WindowsApps')).TrimEnd('\') + '\'
        $loc = [System.IO.Path]::GetFullPath([string]$pkg.InstallLocation)
        if (-not $loc.StartsWith($raiz, [System.StringComparison]::OrdinalIgnoreCase)) { return $null }
        return $loc
    } catch {
        Write-Verbose $_.Exception.Message
        return $null
    }
}

function Test-AkariInternalFile {
    <#
    .SYNOPSIS
        File exists (wrapper so tests do not mock Test-Path globally).
    .PARAMETER Path
        File path.
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][AllowEmptyString()][string]$Path)
    if (-not $Path) { return $false }
    return [System.IO.File]::Exists($Path)
}

function Get-AkariInternalWingetPath {
    <#
    .SYNOPSIS
        Absolute path of winget.exe from a trusted folder, or $null.
    .DESCRIPTION
        First the InstallLocation of Microsoft.DesktopAppInstaller (Program Files\WindowsApps).
        Elevated, nothing else is accepted (the LOCALAPPDATA alias and PATH are user-writable).
        Not elevated: the LOCALAPPDATA alias (when LOCALAPPDATA is set), then PATH.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $loc = Get-AkariInternalAppInstallerLocation
    if ($loc) {
        $c = Join-Path $loc 'winget.exe'
        if (Test-AkariInternalFile -Path $c) { return $c }
    }
    if ([bool](Get-AkariRuntime).Admin) { return $null }
    if ($env:LOCALAPPDATA) {
        $c = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
        if (Test-AkariInternalFile -Path $c) { return $c }
    }
    $cmd = Get-Command -Name winget.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $cmd) { return $cmd.Source }
    return $null
}

function Test-AkariWinget {
    <#
    .SYNOPSIS
        Is winget available? Version and path.
    .OUTPUTS
        { Disponivel; Versao; Caminho }
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $r = [pscustomobject]@{ Disponivel = $false; Versao = $null; Caminho = $null }
    $path = Get-AkariInternalWingetPath
    if (-not $path) { return $r }
    try {
        $x = Invoke-AkariInternalExe -FilePath $path -ArgumentList @('--version') -TimeoutSeconds 30 -Utf8
        $txt = (@($x.Saida) -join ' ')
        if ($x.ExitCode -eq 0 -and $txt -match 'v?(\d+(\.\d+)+)') {
            $r.Disponivel = $true
            $r.Versao = $Matches[1]
            $r.Caminho = $path
        }
    } catch {
        Write-Verbose $_.Exception.Message
    }
    return $r
}

function Get-AkariInternalWingetModule {
    <#
    .SYNOPSIS
        Microsoft.WinGet.Client module that may be loaded (elevated: only from ProgramFiles/SystemRoot).
    .OUTPUTS
        module info or $null.
    #>
    [CmdletBinding()]
    param()
    $mods = @(Get-Module -ListAvailable -Name Microsoft.WinGet.Client | Sort-Object -Property Version -Descending)
    if (-not [bool](Get-AkariRuntime).Admin) { return ($mods | Select-Object -First 1) }
    $confiaveis = @([Environment]::GetFolderPath('ProgramFiles'), [Environment]::GetFolderPath('Windows')) | Where-Object { $_ } | ForEach-Object { [System.IO.Path]::GetFullPath($_).TrimEnd('\') + '\' }
    foreach ($m in $mods) {
        $base = [System.IO.Path]::GetFullPath([string]$m.ModuleBase)
        foreach ($c in $confiaveis) { if ($base.StartsWith($c, [System.StringComparison]::OrdinalIgnoreCase)) { return $m } }
    }
    return $null
}

function Get-AkariInternalWingetPackage {
    <#
    .SYNOPSIS
        Installed packages with available versions (module Microsoft.WinGet.Client or CLI parse).
    .DESCRIPTION
        The CLI fallback throws when 'winget list' or 'winget upgrade' fails or times out
        (exit code other than 0 / "no package found"), so the caller reports 'desconhecido'.
    .PARAMETER WingetPath
        Path of winget.exe for the CLI fallback.
    .OUTPUTS
        { Nome; Id; Versao; Disponivel; Origem; Truncado }[]
    #>
    [CmdletBinding()]
    param([string]$WingetPath)
    $mod = Get-AkariInternalWingetModule
    if ($null -ne $mod) {
        try {
            Import-Module -Name $mod.Path -ErrorAction Stop
            $pk = @(Get-WinGetPackage -ErrorAction Stop)
            foreach ($p in $pk) {
                $disp = $null
                if ([bool](Get-AkariInternalValue -InputObject $p -Name 'IsUpdateAvailable')) {
                    $disp = @(Get-AkariInternalValue -InputObject $p -Name 'AvailableVersions') | Select-Object -First 1
                }
                [pscustomobject]@{ Nome = [string]$p.Name; Id = [string]$p.Id; Versao = [string](Get-AkariInternalValue -InputObject $p -Name 'InstalledVersion')
                    Disponivel = $disp; Origem = Get-AkariInternalValue -InputObject $p -Name 'Source'; Truncado = $false }
            }
            return
        } catch {
            Write-Verbose $_.Exception.Message
        }
    }
    if (-not $WingetPath) { throw 'winget not found' }
    $semPacote = (Get-AkariInternalWingetCode).NoApplicationsFound
    $tabelas = @{}
    foreach ($cmd in 'list', 'upgrade') {
        $x = Invoke-AkariInternalExe -FilePath $WingetPath -ArgumentList @($cmd, '--accept-source-agreements') -TimeoutSeconds 180 -Utf8
        if ($x.TimedOut) { throw ('winget {0}: timeout' -f $cmd) }
        if ($x.ExitCode -ne 0 -and $x.ExitCode -ne $semPacote) { throw ('winget {0}: 0x{1:X8}' -f $cmd, $x.ExitCode) }
        $tabelas[$cmd] = @(ConvertFrom-AkariWingetTable -Text $x.Texto)
    }
    $dispPorId = @{}
    foreach ($u in $tabelas['upgrade']) { if ($u.Disponivel -and -not $dispPorId.ContainsKey($u.Id.ToLowerInvariant())) { $dispPorId[$u.Id.ToLowerInvariant()] = $u.Disponivel } }
    foreach ($i in $tabelas['list']) {
        $k = $i.Id.ToLowerInvariant()
        if ($dispPorId.ContainsKey($k)) { $i.Disponivel = $dispPorId[$k] }
        $i
    }
}

function Find-AkariInternalPackage {
    <#
    .SYNOPSIS
        Finds the installed row of an app id (exact, or unique prefix when the id was truncated).
    .PARAMETER Package
        Rows of Get-AkariInternalWingetPackage.
    .PARAMETER Id
        Catalog id.
    .OUTPUTS
        row or $null.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Package, [Parameter(Mandatory)][string]$Id)
    $achado = $null
    foreach ($p in @($Package)) {
        if ([string]::Equals($p.Id, $Id, [System.StringComparison]::OrdinalIgnoreCase)) {
            if ($null -eq $achado -or ($p.Disponivel -and -not $achado.Disponivel)) { $achado = $p }
        }
    }
    if ($null -ne $achado) { return $achado }
    $parciais = @($Package | Where-Object { $_.Truncado -and $_.Id.Length -ge 4 -and $Id.StartsWith($_.Id, [System.StringComparison]::OrdinalIgnoreCase) })
    # a truncated id is only trusted when exactly one installed id has that prefix
    $ids = @($parciais | ForEach-Object { $_.Id.ToLowerInvariant() } | Select-Object -Unique)
    if ($ids.Count -eq 1) {
        $comUp = @($parciais | Where-Object { $_.Disponivel })
        if ($comUp.Count -gt 0) { return $comUp[0] }
        return $parciais[0]
    }
    return $null
}

function Find-AkariInternalPackageByName {
    <#
    .SYNOPSIS
        Finds an installed row by display name (apps fonte=url, not known to winget by id).
    .PARAMETER Package
        Installed rows.
    .PARAMETER Name
        Brand name of the catalog ('WizTree' matches 'WizTree v4.33').
    .OUTPUTS
        row or $null.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Package, [Parameter(Mandatory)][string]$Name)
    $re = '^' + [regex]::Escape($Name) + '(\s+([vV]?\d|\()|$)'
    foreach ($p in @($Package)) { if ([string]$p.Nome -match $re) { return $p } }
    return $null
}

function Get-AkariAppStatus {
    <#
    .SYNOPSIS
        Status of catalog apps: instalado / disponivel / atualizacao / site / desconhecido.
    .PARAMETER App
        Items of apps.json.
    .PARAMETER Job
        Worker job (cancellation before the winget calls).
    .OUTPUTS
        { Id; Status; VersaoInstalada; VersaoDisponivel }[] (enumerated)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$App,
        [object]$Job
    )
    $ErrorActionPreference = 'Stop'
    $pacotes = @()
    $wingetOk = $false
    $precisa = @($App | Where-Object { [string](Get-AkariInternalValue -InputObject $_ -Name 'fonte') -ne 'url' -or (Get-AkariInternalValue -InputObject $_ -Name 'url') })
    if ($precisa.Count -gt 0 -and -not (Test-AkariInternalCancel -Job $Job)) {
        $path = Get-AkariInternalWingetPath
        if ($path) {
            try {
                $pacotes = @(Get-AkariInternalWingetPackage -WingetPath $path)
                $wingetOk = $true
                $comUp = @($pacotes | Where-Object { $_.Disponivel }).Count
                Write-AkariLog -Level INFO -Prefix winget -Message (Get-AkariText -Key 'log.msg.winget.lista' -Arguments @($pacotes.Count, $comUp))
            } catch {
                Write-AkariLog -Level AVISO -Prefix winget -Message (Get-AkariText -Key 'log.msg.winget.erro' -Arguments @('winget list', $_.Exception.Message))
            }
        } else {
            Write-AkariLog -Level AVISO -Prefix winget -Message (Get-AkariText -Key 'log.msg.winget.ausente')
        }
    }
    foreach ($a in @($App)) {
        $id = [string](Get-AkariInternalValue -InputObject $a -Name 'id')
        $fonte = [string](Get-AkariInternalValue -InputObject $a -Name 'fonte')
        $r = [pscustomobject]@{ Id = $id; Status = 'desconhecido'; VersaoInstalada = $null; VersaoDisponivel = $null }
        if ($fonte -eq 'url') {
            if (-not (Get-AkariInternalValue -InputObject $a -Name 'url')) { $r.Status = 'site'; $r; continue }
            $r.Status = 'disponivel'
            $r.VersaoDisponivel = Get-AkariInternalValue -InputObject $a -Name 'versao'
            $p = Find-AkariInternalPackageByName -Package $pacotes -Name ([string](Get-AkariInternalValue -InputObject $a -Name 'nome'))
            if ($null -ne $p) {
                $r.Status = 'instalado'
                $r.VersaoInstalada = $p.Versao
                $vi = ConvertTo-AkariInternalVersion -Text $p.Versao
                $vc = ConvertTo-AkariInternalVersion -Text $r.VersaoDisponivel
                if ($null -ne $vi -and $null -ne $vc -and $vc -gt $vi) { $r.Status = 'atualizacao' }
            }
            $r
            continue
        }
        if (-not $wingetOk) { $r; continue }
        $p = Find-AkariInternalPackage -Package $pacotes -Id $id
        if ($null -eq $p) { $r.Status = 'disponivel' }
        else {
            $r.VersaoInstalada = $p.Versao
            if ($p.Disponivel) { $r.Status = 'atualizacao'; $r.VersaoDisponivel = $p.Disponivel } else { $r.Status = 'instalado' }
        }
        $r
    }
}

function Get-AkariInternalItemResult {
    <#
    .SYNOPSIS
        Empty ItemResult (section 9.2) for an app.
    .PARAMETER App
        Item of apps.json.
    .PARAMETER Acao
        instalar | atualizar | desinstalar.
    .OUTPUTS
        ItemResult
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$App, [Parameter(Mandatory)][string]$Acao)
    $prefixo = 'winget'
    if ([string](Get-AkariInternalValue -InputObject $App -Name 'fonte') -eq 'url') { $prefixo = 'app' }
    $nome = [string](Get-AkariInternalValue -InputObject $App -Name 'nome')
    if (-not $nome) { $nome = [string](Get-AkariInternalValue -InputObject $App -Name 'id') }
    return [pscustomobject]@{
        Id = [string](Get-AkariInternalValue -InputObject $App -Name 'id'); Nome = $nome; Prefixo = $prefixo; Acao = $Acao
        Status = 'erro'; RequerReinicio = $false; Mensagens = @(); Erro = $null; Opcao = $null; DuracaoMs = 0
    }
}

function Add-AkariInternalItemMessage {
    <#
    .SYNOPSIS
        Logs a message and appends it to ItemResult.Mensagens.
    .PARAMETER Result
        ItemResult.
    .PARAMETER Level
        Log level.
    .PARAMETER Message
        Localized text.
    .PARAMETER Simulado
        Tag [simulacao].
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Result,
        [Parameter(Mandatory)][ValidateSet('INFO', 'OK', 'AVISO', 'ERRO')][string]$Level,
        [Parameter(Mandatory)][string]$Message,
        [switch]$Simulado
    )
    Write-AkariLog -Level $Level -Prefix $Result.Prefixo -Message $Message -Simulado:$Simulado
    $Result.Mensagens = @($Result.Mensagens) + $Message
}

function Get-AkariInternalAppSkip {
    <#
    .SYNOPSIS
        ItemResult for actions that never run: invalid item ('erro'), site-only app or uninstall of a url app ('pulado').
    .PARAMETER App
        Item of apps.json.
    .PARAMETER Acao
        instalar | atualizar | desinstalar.
    .OUTPUTS
        ItemResult or $null.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$App, [Parameter(Mandatory)][string]$Acao)
    $r = Get-AkariInternalItemResult -App $App -Acao $Acao
    $fonte = [string](Get-AkariInternalValue -InputObject $App -Name 'fonte')
    $url = [string](Get-AkariInternalValue -InputObject $App -Name 'url')
    # validated before the DryRun gate: an invalid item is an error even in simulation
    $motivo = $null
    switch ($fonte) {
        'winget' { if ($r.Id -notmatch '^[A-Za-z0-9][A-Za-z0-9_+-]*(\.[A-Za-z0-9_+-]+)+$') { $motivo = 'id' } }
        'msstore' { if ($r.Id -cnotmatch '^[A-Z0-9]{12}$') { $motivo = 'id' } }
        'url' {
            if ($r.Id -cnotmatch '^[a-z0-9]+(-[a-z0-9]+)*$') { $motivo = 'id' }
            elseif ($url -and $url -notmatch '^https://\S+$') { $motivo = 'url' }
        }
        default { $motivo = 'fonte' }
    }
    if ($motivo) {
        $r.Erro = Get-AkariText -Key 'log.msg.manifesto.itemInvalido' -Arguments @('apps.json', $r.Id, $motivo)
        Add-AkariInternalItemMessage -Result $r -Level ERRO -Message $r.Erro
        return $r
    }
    if ($fonte -ne 'url') { return $null }
    if ($url -and $Acao -ne 'desinstalar' -and [string](Get-AkariInternalValue -InputObject $App -Name 'sha256') -notmatch '^[a-fA-F0-9]{64}$') {
        $r.Erro = Get-AkariText -Key 'log.msg.app.semHash' -Arguments @($r.Nome)
        Add-AkariInternalItemMessage -Result $r -Level ERRO -Message $r.Erro
        return $r
    }
    if (-not (Get-AkariInternalValue -InputObject $App -Name 'url')) {
        $r.Status = 'pulado'
        Add-AkariInternalItemMessage -Result $r -Level INFO -Message (Get-AkariText -Key 'log.msg.app.site' -Arguments @($r.Nome, [string](Get-AkariInternalValue -InputObject $App -Name 'site')))
        return $r
    }
    if ($Acao -eq 'desinstalar') {
        $r.Status = 'pulado'
        Add-AkariInternalItemMessage -Result $r -Level INFO -Message (Get-AkariText -Key 'log.msg.app.semDesinstalar' -Arguments @($r.Nome))
        return $r
    }
    return $null
}

function Invoke-AkariInternalUrlInstaller {
    <#
    .SYNOPSIS
        Downloads (pinned SHA256) and runs the installer of an app fonte=url, then deletes it.
    .PARAMETER App
        Item of apps.json.
    .PARAMETER Result
        ItemResult to fill.
    .PARAMETER Job
        Worker job.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$App, [Parameter(Mandatory)][object]$Result, [object]$Job)
    $url = [string](Get-AkariInternalValue -InputObject $App -Name 'url')
    $sha = [string](Get-AkariInternalValue -InputObject $App -Name 'sha256')

    $arquivo = [System.IO.Path]::GetFileName([uri]::UnescapeDataString(([uri]$url).AbsolutePath))
    if (-not $arquivo -or $arquivo -notmatch '\.(exe|msi)$') { $arquivo = $Result.Id + '.exe' }
    $dest = Join-Path (Join-Path (Get-AkariPath -Name Tools) 'downloads') ($Result.Id + '_' + $arquivo)
    $d = Invoke-AkariDownload -Url $url -Destination $dest -Sha256 $sha -Job $Job
    if (-not $d.Ok) {
        $Result.Erro = $d.Erro
        $Result.Mensagens = @($Result.Mensagens) + [string]$d.Erro
        return
    }
    try {
        $argumentos = @(Get-AkariInternalValue -InputObject $App -Name 'argumentos' | Where-Object { $null -ne $_ })
        $exe = $dest
        $lista = $argumentos
        if ($dest -match '\.msi$') {
            $exe = Join-Path ([Environment]::SystemDirectory) 'msiexec.exe'
            $lista = @('/i', $dest) + $argumentos
        }
        Add-AkariInternalItemMessage -Result $Result -Level INFO -Message (Get-AkariText -Key 'log.msg.app.instalando' -Arguments @($Result.Nome))
        $x = Invoke-AkariInternalWaitProcess -FilePath $exe -ArgumentList $lista -Hidden:($argumentos.Count -gt 0) -TimeoutSeconds 3600 -WaitTree
        if ($x.TimedOut) {
            $Result.Erro = Get-AkariText -Key 'log.msg.script.timeout' -Arguments @($arquivo, 3600)
            Add-AkariInternalItemMessage -Result $Result -Level ERRO -Message $Result.Erro
        } elseif ($x.ExitCode -eq 0 -or $x.ExitCode -eq 3010 -or $x.ExitCode -eq 1641) {
            $Result.Status = 'ok'
            $Result.RequerReinicio = ($x.ExitCode -ne 0)
            Add-AkariInternalItemMessage -Result $Result -Level OK -Message (Get-AkariText -Key 'log.msg.winget.ok' -Arguments @($Result.Nome))
        } else {
            $Result.Erro = Get-AkariText -Key 'log.msg.script.codigo' -Arguments @($arquivo, $x.ExitCode)
            Add-AkariInternalItemMessage -Result $Result -Level ERRO -Message $Result.Erro
        }
    } finally {
        Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-AkariInternalAppAction {
    <#
    .SYNOPSIS
        Shared body of Install/Update/Uninstall-AkariApp.
    .PARAMETER App
        Item of apps.json.
    .PARAMETER Acao
        instalar | atualizar | desinstalar.
    .PARAMETER Simular
        -DryRun / -WhatIf: only log [simulacao].
    .PARAMETER Job
        Worker job.
    .OUTPUTS
        ItemResult
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$App,
        [Parameter(Mandatory)][ValidateSet('instalar', 'atualizar', 'desinstalar')][string]$Acao,
        [switch]$Simular,
        [object]$Job
    )
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $r = Get-AkariInternalItemResult -App $App -Acao $Acao
    $id = $r.Id
    $fonte = [string](Get-AkariInternalValue -InputObject $App -Name 'fonte')
    $chave = @{ instalar = 'log.msg.winget.instalando'; atualizar = 'log.msg.winget.atualizando'; desinstalar = 'log.msg.winget.desinstalando' }[$Acao]
    $inicio = Get-AkariText -Key $chave -Arguments @($r.Nome, $id)
    try {
        if ($Simular) {
            $r.Status = 'simulado'
            Add-AkariInternalItemMessage -Result $r -Level INFO -Message $inicio -Simulado
            return $r
        }
        if ($fonte -eq 'url') {
            Invoke-AkariInternalUrlInstaller -App $App -Result $r -Job $Job
            return $r
        }
        $winget = Get-AkariInternalWingetPath
        if (-not $winget) {
            $r.Erro = Get-AkariText -Key 'log.msg.winget.ausente'
            Add-AkariInternalItemMessage -Result $r -Level ERRO -Message $r.Erro
            return $r
        }
        $a = switch ($Acao) {
            'instalar' { @('install', '--id', $id, '-e', '--silent', '--accept-source-agreements', '--accept-package-agreements', '--disable-interactivity') }
            'atualizar' { @('upgrade', '--id', $id, '-e', '--silent', '--accept-source-agreements', '--accept-package-agreements', '--disable-interactivity') }
            'desinstalar' { @('uninstall', '--id', $id, '-e', '--silent', '--disable-interactivity') }
        }
        if ($fonte -eq 'msstore') { $a = @($a) + @('--source', 'msstore') }
        Add-AkariInternalItemMessage -Result $r -Level INFO -Message $inicio
        $tempo = 1800
        if ($Acao -eq 'desinstalar') { $tempo = 600 }
        $x = Invoke-AkariInternalExe -FilePath $winget -ArgumentList $a -TimeoutSeconds $tempo -Utf8
        foreach ($l in @($x.Saida)) { Write-AkariLog -Level INFO -Prefix winget -Message $l.Trim() }
        $c = Get-AkariInternalWingetCode
        $reinicio = @($c.RebootToFinish, $c.RebootForInstall, 3010, 1641)
        if ($x.TimedOut) {
            $r.Erro = Get-AkariText -Key 'log.msg.script.timeout' -Arguments @('winget', $tempo)
            Add-AkariInternalItemMessage -Result $r -Level ERRO -Message $r.Erro
        } elseif ($x.ExitCode -eq 0) {
            $r.Status = 'ok'
            Add-AkariInternalItemMessage -Result $r -Level OK -Message (Get-AkariText -Key 'log.msg.winget.ok' -Arguments @($r.Nome))
        } elseif ($reinicio -contains $x.ExitCode) {
            $r.Status = 'ok'
            $r.RequerReinicio = $true
            Add-AkariInternalItemMessage -Result $r -Level OK -Message (Get-AkariText -Key 'log.msg.winget.reinicio' -Arguments @($r.Nome))
        } elseif ($Acao -eq 'instalar' -and ($x.ExitCode -eq $c.PackageAlreadyInstalled -or $x.ExitCode -eq $c.AlreadyInstalled)) {
            $r.Status = 'pulado'
            Add-AkariInternalItemMessage -Result $r -Level INFO -Message (Get-AkariText -Key 'log.msg.winget.jaInstalado' -Arguments @($r.Nome))
        } elseif ($Acao -eq 'atualizar' -and $x.ExitCode -eq $c.UpdateNotApplicable) {
            $r.Status = 'pulado'
            Add-AkariInternalItemMessage -Result $r -Level INFO -Message (Get-AkariText -Key 'log.msg.winget.semAtualizacao' -Arguments @($r.Nome))
        } elseif ($Acao -ne 'instalar' -and $x.ExitCode -eq $c.NoApplicationsFound) {
            $r.Status = 'pulado'
            Add-AkariInternalItemMessage -Result $r -Level INFO -Message (Get-AkariText -Key 'log.msg.winget.naoInstalado' -Arguments @($r.Nome))
        } else {
            $r.Erro = Get-AkariText -Key 'log.msg.winget.erro' -Arguments @($r.Nome, ('0x{0:X8}' -f $x.ExitCode))
            Add-AkariInternalItemMessage -Result $r -Level ERRO -Message $r.Erro
        }
    } catch {
        $r.Status = 'erro'
        $r.Erro = $_.Exception.Message
        Add-AkariInternalItemMessage -Result $r -Level ERRO -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($r.Nome, $r.Erro))
    } finally {
        $r.DuracaoMs = [int]$sw.ElapsedMilliseconds
    }
    return $r
}

function Install-AkariApp {
    <#
    .SYNOPSIS
        Installs one catalog app (winget, msstore or pinned url). Site-only apps are skipped.
    .PARAMETER App
        Item of apps.json.
    .PARAMETER Job
        Worker job.
    .OUTPUTS
        ItemResult (Prefixo 'winget' or 'app').
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][object]$App, [object]$Job)
    $ErrorActionPreference = 'Stop'
    $skip = Get-AkariInternalAppSkip -App $App -Acao 'instalar'
    if ($null -ne $skip) { return $skip }
    $alvo = [string](Get-AkariInternalValue -InputObject $App -Name 'id')
    $mudar = (Test-AkariShouldChange -Target $alvo -Action 'install') -and $PSCmdlet.ShouldProcess($alvo, 'install')
    return (Invoke-AkariInternalAppAction -App $App -Acao 'instalar' -Simular:(-not $mudar) -Job $Job)
}

function Update-AkariApp {
    <#
    .SYNOPSIS
        Updates one catalog app (winget upgrade; url apps run the pinned installer again).
    .PARAMETER App
        Item of apps.json.
    .PARAMETER Job
        Worker job.
    .OUTPUTS
        ItemResult
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][object]$App, [object]$Job)
    $ErrorActionPreference = 'Stop'
    $skip = Get-AkariInternalAppSkip -App $App -Acao 'atualizar'
    if ($null -ne $skip) { return $skip }
    $alvo = [string](Get-AkariInternalValue -InputObject $App -Name 'id')
    $mudar = (Test-AkariShouldChange -Target $alvo -Action 'update') -and $PSCmdlet.ShouldProcess($alvo, 'update')
    return (Invoke-AkariInternalAppAction -App $App -Acao 'atualizar' -Simular:(-not $mudar) -Job $Job)
}

function Uninstall-AkariApp {
    <#
    .SYNOPSIS
        Uninstalls one catalog app with winget (url apps: skipped, use Windows Settings).
    .PARAMETER App
        Item of apps.json.
    .PARAMETER Job
        Worker job.
    .OUTPUTS
        ItemResult
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][object]$App, [object]$Job)
    $ErrorActionPreference = 'Stop'
    $skip = Get-AkariInternalAppSkip -App $App -Acao 'desinstalar'
    if ($null -ne $skip) { return $skip }
    $alvo = [string](Get-AkariInternalValue -InputObject $App -Name 'id')
    $mudar = (Test-AkariShouldChange -Target $alvo -Action 'uninstall') -and $PSCmdlet.ShouldProcess($alvo, 'uninstall')
    return (Invoke-AkariInternalAppAction -App $App -Acao 'desinstalar' -Simular:(-not $mudar) -Job $Job)
}

function Get-AkariInternalAppBatchStatus {
    <#
    .SYNOPSIS
        Status of a batch (section 9.2).
    .PARAMETER Ok
        Items ok.
    .PARAMETER Pulado
        Items skipped.
    .PARAMETER Erro
        Items with error.
    .PARAMETER Simulado
        Items simulated.
    .PARAMETER Cancelado
        Batch canceled.
    .OUTPUTS
        'sucesso' | 'parcial' | 'erro' | 'cancelado' | 'simulado'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([int]$Ok, [int]$Pulado, [int]$Erro, [int]$Simulado, [switch]$Cancelado)
    if ($Cancelado) { return 'cancelado' }
    if ($Simulado -gt 0 -and $Ok -eq 0 -and $Erro -eq 0) { return 'simulado' }
    if ($Erro -eq 0) { return 'sucesso' }
    if (($Ok + $Pulado) -eq 0) { return 'erro' }
    return 'parcial'
}

function Invoke-AkariAppBatch {
    <#
    .SYNOPSIS
        Installs / updates / uninstalls a list of apps, one at a time.
    .DESCRIPTION
        Progress { Etapa = 'item'|'itemFeito'|'fim'; Indice; Total; Id; Nome; Resultado }.
        Cancellation before each item (the current one always finishes). History entry
        apps-* (no backup session); nothing goes to history.json in -DryRun.
    .PARAMETER App
        Items of apps.json.
    .PARAMETER Action
        Install | Update | Uninstall.
    .PARAMETER Job
        Worker job.
    .OUTPUTS
        BatchResult
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$App,
        [Parameter(Mandatory)][ValidateSet('Install', 'Update', 'Uninstall')][string]$Action,
        [object]$Job
    )
    $ErrorActionPreference = 'Stop'
    $acaoLote = @{ Install = 'apps-instalar'; Update = 'apps-atualizar'; Uninstall = 'apps-desinstalar' }[$Action]
    $lista = @($App | Where-Object { $null -ne $_ })
    $total = $lista.Count
    $confirmado = $PSCmdlet.ShouldProcess(('{0} apps' -f $total), $Action)
    $itens = New-Object System.Collections.Generic.List[object]
    $cancelado = $false
    for ($i = 0; $i -lt $total; $i++) {
        $a = $lista[$i]
        if (Test-AkariInternalCancel -Job $Job) {
            $cancelado = $true
            Write-AkariLog -Level AVISO -Prefix winget -Message (Get-AkariText -Key 'log.msg.cancelado' -Arguments @($i, $total))
            break
        }
        $nome = [string](Get-AkariInternalValue -InputObject $a -Name 'nome')
        $id = [string](Get-AkariInternalValue -InputObject $a -Name 'id')
        Send-AkariInternalProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'item'; Indice = $i + 1; Total = $total; Id = $id; Nome = $nome; Resultado = $null })
        $res = switch ($Action) {
            'Install' { Install-AkariApp -App $a -Job $Job -WhatIf:(-not $confirmado) }
            'Update' { Update-AkariApp -App $a -Job $Job -WhatIf:(-not $confirmado) }
            'Uninstall' { Uninstall-AkariApp -App $a -Job $Job -WhatIf:(-not $confirmado) }
        }
        $itens.Add($res)
        Send-AkariInternalProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'itemFeito'; Indice = $i + 1; Total = $total; Id = $id; Nome = $nome; Resultado = $res })
    }
    $ok = @($itens | Where-Object { $_.Status -eq 'ok' }).Count
    $pulado = @($itens | Where-Object { $_.Status -eq 'pulado' }).Count
    $erro = @($itens | Where-Object { $_.Status -eq 'erro' }).Count
    $simulado = @($itens | Where-Object { $_.Status -eq 'simulado' }).Count
    $reinicio = @($itens | Where-Object { $_.Status -eq 'ok' -and $_.RequerReinicio }).Count
    $status = Get-AkariInternalAppBatchStatus -Ok $ok -Pulado $pulado -Erro $erro -Simulado $simulado -Cancelado:$cancelado
    $resultado = [pscustomobject]@{
        Acao = $acaoLote; Preset = $null; Origem = 'apps'; Total = $total; Ok = $ok; Pulado = $pulado; Erro = $erro; Simulado = $simulado
        RequerReinicio = $reinicio; Cancelado = $cancelado; Abortado = $false; MotivoAborto = $null; Status = $status
        Itens = [object[]]$itens.ToArray(); SessaoBackup = $null; PontoRestauracao = $null; HistoricoId = $null
    }
    $nivel = 'OK'
    if ($erro -gt 0) { $nivel = 'AVISO' }
    if ($simulado -gt 0) {
        Write-AkariLog -Level $nivel -Prefix winget -Simulado -Message (Get-AkariText -Key 'log.msg.winget.resumo' -Arguments @($ok, $total, $pulado, $erro))
    } elseif ($itens.Count -gt 0) {
        Write-AkariLog -Level $nivel -Prefix winget -Message (Get-AkariText -Key 'log.msg.winget.resumo' -Arguments @($ok, $total, $pulado, $erro))
    }
    $reais = @($itens | Where-Object { $_.Status -ne 'simulado' })
    # history only when something really ran (ok/erro); skipped-only or simulated batches leave no entry
    $executados = @($reais | Where-Object { $_.Status -eq 'ok' -or $_.Status -eq 'erro' })
    if ($executados.Count -gt 0 -and -not (Get-AkariRuntime).DryRun) {
        $statusHist = $status
        if ($statusHist -eq 'simulado') { $statusHist = 'sucesso' }
        $entrada = [pscustomobject][ordered]@{
            data = (Get-Date).ToString('o'); acao = $acaoLote; preset = $null; origem = 'apps'; status = $statusHist
            itens = [object[]]@($reais | ForEach-Object {
                    $h = [ordered]@{ id = $_.Id; status = $_.Status; requerReinicio = [bool]$_.RequerReinicio }
                    if ($_.Erro) { $h.mensagem = ([string]$_.Erro).Substring(0, [math]::Min(1000, ([string]$_.Erro).Length)) }
                    [pscustomobject]$h
                })
            resumo = [pscustomobject][ordered]@{ ok = $ok; pulado = $pulado; erro = $erro; requerReinicio = $reinicio }
            sessaoBackup = $null; pontoRestauracao = $null
        }
        try {
            $resultado.HistoricoId = Add-AkariHistoryEntry -Entry $entrada
            Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.historico')
        } catch {
            Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @('history.json', $_.Exception.Message))
        }
    }
    Send-AkariInternalProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'fim'; Indice = $itens.Count; Total = $total; Id = $null; Nome = $null; Resultado = $null })
    return $resultado
}

function Open-AkariAppInstallerStore {
    <#
    .SYNOPSIS
        Opens the App Installer page of the Microsoft Store (winget missing).
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    try {
        Start-Process -FilePath (Get-AkariAppInfo).AppInstallerStoreUri
    } catch {
        Write-AkariLog -Level ERRO -Prefix winget -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @('App Installer', $_.Exception.Message))
    }
}
