Set-StrictMode -Version Latest
# Akari Optimizer v5 - apply / undo / detect tweaks; registry, service and process helpers.
# Contract: docs/ARCHITECTURE.md sections 8.5, 9, 13.7 and 22.3/22.4/22.5.
# This file only defines functions (it is also loaded by the async workers).

# ---------------------------------------------------------------- registry

function Split-AkariInternalRegistryPath {
    # HKLM:\x, HKCU:\x, HKLM\x, HKEY_LOCAL_MACHINE\x, HKCR, HKU, HKCC -> hive, subkey and display forms
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $m = [regex]::Match($Path.Trim(), '^(?<hive>[A-Za-z_]+):?\\(?<sub>.+?)\\?$')
    if (-not $m.Success) { throw ("Invalid registry path '{0}'" -f $Path) }
    $sub = $m.Groups['sub'].Value
    $hiveName = $m.Groups['hive'].Value.ToUpperInvariant()
    switch ($hiveName) {
        { $_ -eq 'HKLM' -or $_ -eq 'HKEY_LOCAL_MACHINE' } { $hive = [Microsoft.Win32.RegistryHive]::LocalMachine; $short = 'HKLM' }
        { $_ -eq 'HKCU' -or $_ -eq 'HKEY_CURRENT_USER' } { $hive = [Microsoft.Win32.RegistryHive]::CurrentUser; $short = 'HKCU' }
        { $_ -eq 'HKCR' -or $_ -eq 'HKEY_CLASSES_ROOT' } { $hive = [Microsoft.Win32.RegistryHive]::LocalMachine; $short = 'HKLM'; $sub = 'SOFTWARE\Classes\' + $sub }
        { $_ -eq 'HKU' -or $_ -eq 'HKEY_USERS' } { $hive = [Microsoft.Win32.RegistryHive]::Users; $short = 'HKU' }
        { $_ -eq 'HKCC' -or $_ -eq 'HKEY_CURRENT_CONFIG' } { $hive = [Microsoft.Win32.RegistryHive]::LocalMachine; $short = 'HKLM'; $sub = 'SYSTEM\CurrentControlSet\Hardware Profiles\Current\' + $sub }
        default { throw ("Unsupported registry hive in '{0}'" -f $Path) }
    }
    return [pscustomobject]@{
        Hive    = $hive
        SubKey  = $sub
        Display = ('{0}:\{1}' -f $short, $sub)
        RegName = ('{0}\{1}' -f $short, $sub)
    }
}

function Open-AkariInternalBaseKey {
    [CmdletBinding()]
    param([Parameter(Mandatory)][Microsoft.Win32.RegistryHive]$Hive)
    return [Microsoft.Win32.RegistryKey]::OpenBaseKey($Hive, [Microsoft.Win32.RegistryView]::Registry64)
}

function ConvertTo-AkariInternalHex {
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyCollection()][byte[]]$Bytes)
    if ($null -eq $Bytes -or $Bytes.Length -eq 0) { return '' }
    return ((@($Bytes) | ForEach-Object { $_.ToString('x2') }) -join ',')
}

function ConvertFrom-AkariInternalRegistryData {
    # .NET registry data -> manifest format (DWord/QWord unsigned, Binary hex 'aa,bb', MultiString string[])
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Kind, [AllowNull()][object]$Raw)
    switch ($Kind) {
        'DWord' { return [BitConverter]::ToUInt32([BitConverter]::GetBytes([int]$Raw), 0) }
        'QWord' { return [BitConverter]::ToUInt64([BitConverter]::GetBytes([long]$Raw), 0) }
        'String' { return [string]$Raw }
        'ExpandString' { return [string]$Raw }
        'MultiString' { return , [string[]]@($Raw) }
    }
    if ($Raw -is [byte[]]) { return (ConvertTo-AkariInternalHex -Bytes $Raw) }
    if ($null -eq $Raw) { return '' }
    return [string]$Raw
}

function Get-AkariRegistryValue {
    <#
    .SYNOPSIS
        Reads a registry value through the .NET API in the 64-bit view.
    .PARAMETER Path
        Key path (HKLM:\..., HKCU:\...).
    .PARAMETER Name
        Value name ('' = default value).
    .OUTPUTS
        [pscustomobject] { Existe; ChaveExiste; Tipo; Valor } (Valor in manifest format).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name
    )
    $ErrorActionPreference = 'Stop'
    $p = Split-AkariInternalRegistryPath -Path $Path
    $base = Open-AkariInternalBaseKey -Hive $p.Hive
    try {
        $key = $base.OpenSubKey($p.SubKey, $false)
        if ($null -eq $key) { return [pscustomobject]@{ Existe = $false; ChaveExiste = $false; Tipo = $null; Valor = $null } }
        try {
            $names = @($key.GetValueNames())
            $found = $false
            foreach ($n in $names) { if ([string]::Equals($n, $Name, [System.StringComparison]::OrdinalIgnoreCase)) { $found = $true; break } }
            if (-not $found) { return [pscustomobject]@{ Existe = $false; ChaveExiste = $true; Tipo = $null; Valor = $null } }
            $kind = [string]$key.GetValueKind($Name)
            $raw = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            $valor = ConvertFrom-AkariInternalRegistryData -Kind $kind -Raw $raw
            return [pscustomobject]@{ Existe = $true; ChaveExiste = $true; Tipo = $kind; Valor = $valor }
        } finally {
            $key.Dispose()
        }
    } finally {
        $base.Dispose()
    }
}

function ConvertTo-AkariInternalUnsigned {
    # Number, decimal string or '0x..' -> [decimal] within 0..Max (negative Int32/Int64 = same bits)
    [CmdletBinding()]
    param([AllowNull()][object]$Value, [Parameter(Mandatory)][decimal]$Max, [Parameter(Mandatory)][string]$Type)
    if ($null -eq $Value -or $Value -is [bool]) { throw ("Invalid {0} value" -f $Type) }
    $d = $null
    if ($Value -is [string]) {
        $s = $Value.Trim()
        if ($s -match '^0x([0-9a-fA-F]{1,16})$') { $d = [decimal][uint64]::Parse($Matches[1], [System.Globalization.NumberStyles]::HexNumber) }
        elseif ($s -match '^-?\d+$') { $d = [decimal]::Parse($s, [System.Globalization.CultureInfo]::InvariantCulture) }
        else { throw ("Invalid {0} value '{1}'" -f $Type, $Value) }
    } else {
        $d = [decimal]$Value
    }
    if ($d -ne [math]::Truncate($d)) { throw ("Invalid {0} value '{1}'" -f $Type, $Value) }
    if ($d -lt 0) { $d = $d + $Max + 1 }
    if ($d -lt 0 -or $d -gt $Max) { throw ("{0} value out of range: {1}" -f $Type, $Value) }
    return $d
}

function ConvertTo-AkariInternalByte {
    # 'aa,bb,cc' / 'aabbcc' / byte[] / int[] -> byte[]
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyCollection()][AllowEmptyString()][object]$Value)
    if ($null -eq $Value) { return , [byte[]]@() }
    if ($Value -is [byte[]]) { return , $Value }
    if ($Value -is [string]) {
        $s = ($Value -replace '[\s,]', '')
        if ($s.Length % 2 -ne 0 -or $s -notmatch '^[0-9a-fA-F]*$') { throw ("Invalid binary value '{0}'" -f $Value) }
        $bytes = New-Object byte[] ($s.Length / 2)
        for ($i = 0; $i -lt $bytes.Length; $i++) { $bytes[$i] = [Convert]::ToByte($s.Substring($i * 2, 2), 16) }
        return , $bytes
    }
    return , [byte[]]@($Value | ForEach-Object { [byte]$_ })
}

function ConvertTo-AkariRegistryData {
    <#
    .SYNOPSIS
        Converts a manifest value to the .NET data written by RegistryKey.SetValue.
    .DESCRIPTION
        DWord > 2147483647 keeps the same bit pattern in an Int32 (ARCHITECTURE 9.4).
    .PARAMETER Type
        DWord, QWord, String, ExpandString, MultiString, Binary or None.
    .PARAMETER Value
        Manifest value.
    .OUTPUTS
        [int], [long], [string], [string[]] or [byte[]].
    #>
    [CmdletBinding()]
    [OutputType([int], [long], [string], [string[]], [byte[]])]
    param(
        [Parameter(Mandatory)][ValidateSet('DWord', 'QWord', 'String', 'ExpandString', 'MultiString', 'Binary', 'None')][string]$Type,
        [AllowNull()][AllowEmptyCollection()][AllowEmptyString()][object]$Value
    )
    $ErrorActionPreference = 'Stop'
    switch ($Type) {
        'DWord' {
            $d = ConvertTo-AkariInternalUnsigned -Value $Value -Max 4294967295 -Type 'DWord'
            return [BitConverter]::ToInt32([BitConverter]::GetBytes([uint32]$d), 0)
        }
        'QWord' {
            $d = ConvertTo-AkariInternalUnsigned -Value $Value -Max ([decimal][uint64]::MaxValue) -Type 'QWord'
            return [BitConverter]::ToInt64([BitConverter]::GetBytes([uint64]$d), 0)
        }
        'String' { if ($null -eq $Value) { return '' } return [string]$Value }
        'ExpandString' { if ($null -eq $Value) { return '' } return [string]$Value }
        'MultiString' {
            if ($null -eq $Value) { return , [string[]]@() }
            return , [string[]]@(@($Value) | ForEach-Object { [string]$_ })
        }
    }
    return , (ConvertTo-AkariInternalByte -Value $Value)
}

function Format-AkariInternalRegistryDisplay {
    # Short text of a value for the log
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyCollection()][object]$Value)
    if ($null -eq $Value) { return '(null)' }
    if ($Value -is [array]) { return ((@($Value) | ForEach-Object { [string]$_ }) -join '; ') }
    return [string]$Value
}

function Test-AkariRegistryValue {
    <#
    .SYNOPSIS
        Compares the current registry value with the expected type and value (ARCHITECTURE 9.4).
    .DESCRIPTION
        DWord/QWord as unsigned numbers; String/ExpandString OrdinalIgnoreCase; MultiString same count
        and items; Binary same bytes; different type = different.
    .PARAMETER Path
        Key path.
    .PARAMETER Name
        Value name.
    .PARAMETER Type
        Expected type.
    .PARAMETER Value
        Expected value (manifest format).
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name,
        [Parameter(Mandatory)][ValidateSet('DWord', 'QWord', 'String', 'ExpandString', 'MultiString', 'Binary', 'None')][string]$Type,
        [AllowNull()][AllowEmptyCollection()][AllowEmptyString()][object]$Value
    )
    $ErrorActionPreference = 'Stop'
    $cur = Get-AkariRegistryValue -Path $Path -Name $Name
    if (-not $cur.Existe -or $cur.Tipo -ne $Type) { return $false }
    $cmp = [System.StringComparison]::OrdinalIgnoreCase
    switch ($Type) {
        'DWord' { return ([uint32]$cur.Valor -eq [uint32](ConvertTo-AkariInternalUnsigned -Value $Value -Max 4294967295 -Type 'DWord')) }
        'QWord' { return ([uint64]$cur.Valor -eq [uint64](ConvertTo-AkariInternalUnsigned -Value $Value -Max ([decimal][uint64]::MaxValue) -Type 'QWord')) }
        'String' { return [string]::Equals([string]$cur.Valor, [string]$Value, $cmp) }
        'ExpandString' { return [string]::Equals([string]$cur.Valor, [string]$Value, $cmp) }
        'MultiString' {
            $a = @($cur.Valor)
            $b = @()
            if ($null -ne $Value) { $b = @($Value) }
            if ($a.Count -ne $b.Count) { return $false }
            for ($i = 0; $i -lt $a.Count; $i++) { if (-not [string]::Equals([string]$a[$i], [string]$b[$i], $cmp)) { return $false } }
            return $true
        }
    }
    $x = ConvertTo-AkariInternalByte -Value $cur.Valor
    $y = ConvertTo-AkariInternalByte -Value $Value
    if ($x.Length -ne $y.Length) { return $false }
    for ($i = 0; $i -lt $x.Length; $i++) { if ($x[$i] -ne $y[$i]) { return $false } }
    return $true
}

function Set-AkariRegistryValue {
    <#
    .SYNOPSIS
        Writes a registry value (creates the key when missing) and reads it back.
    .DESCRIPTION
        -DryRun / -WhatIf: logs the line with [simulacao] and changes nothing (Simulado = $true).
        A different value on the read back is logged as ERRO log.msg.reg.conferencia (Ok = $false).
    .PARAMETER Path
        Key path.
    .PARAMETER Name
        Value name.
    .PARAMETER Type
        DWord, QWord, String, ExpandString, MultiString, Binary or None.
    .PARAMETER Value
        Manifest value.
    .OUTPUTS
        [pscustomobject] { Ok; Lido; Simulado }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name,
        [Parameter(Mandatory)][ValidateSet('DWord', 'QWord', 'String', 'ExpandString', 'MultiString', 'Binary', 'None')][string]$Type,
        [AllowNull()][AllowEmptyCollection()][AllowEmptyString()][object]$Value
    )
    $ErrorActionPreference = 'Stop'
    $p = Split-AkariInternalRegistryPath -Path $Path
    $shown = Format-AkariInternalRegistryDisplay -Value $Value
    $msg = Get-AkariText -Key 'log.msg.reg.gravado' -Arguments @($p.Display, $Name, $shown)
    $target = $p.Display + '\' + $Name
    if (-not ((Test-AkariShouldChange -Target $target -Action $msg) -and $PSCmdlet.ShouldProcess($target, $msg))) { Write-AkariLog -Level INFO -Message $msg -Prefix 'reg' -Simulado;
        return [pscustomobject]@{ Ok = $true; Lido = $null; Simulado = $true }
    }
    $data = ConvertTo-AkariRegistryData -Type $Type -Value $Value
    $kind = [Microsoft.Win32.RegistryValueKind]$Type
    $base = Open-AkariInternalBaseKey -Hive $p.Hive
    try {
        $key = $base.CreateSubKey($p.SubKey, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree)
        if ($null -eq $key) { throw ("Cannot open '{0}' for writing" -f $p.Display) }
        try { $key.SetValue($Name, $data, $kind) } finally { $key.Dispose() }
    } finally {
        $base.Dispose()
    }
    $read = Get-AkariRegistryValue -Path $Path -Name $Name
    $ok = Test-AkariRegistryValue -Path $Path -Name $Name -Type $Type -Value $Value
    if ($ok) {
        Write-AkariLog -Level INFO -Message $msg -Prefix 'reg'
    } else {
        Write-AkariLog -Level ERRO -Prefix 'reg' -Message (Get-AkariText -Key 'log.msg.reg.conferencia' -Arguments @($p.Display, $Name, $shown, (Format-AkariInternalRegistryDisplay -Value $read.Valor)))
    }
    return [pscustomobject]@{ Ok = $ok; Lido = $read.Valor; Simulado = $false }
}

function Remove-AkariRegistryValue {
    <#
    .SYNOPSIS
        Deletes a registry value; with -RemoveEmptyKey also deletes the key when it became empty.
    .PARAMETER Path
        Key path.
    .PARAMETER Name
        Value name.
    .PARAMETER RemoveEmptyKey
        Delete the key when it has no values and no subkeys afterwards.
    .OUTPUTS
        [bool] $true when the value no longer exists (or in simulation).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name,
        [switch]$RemoveEmptyKey
    )
    $ErrorActionPreference = 'Stop'
    $p = Split-AkariInternalRegistryPath -Path $Path
    $msg = Get-AkariText -Key 'log.msg.reg.removido' -Arguments @($p.Display, $Name)
    $target = $p.Display + '\' + $Name
    if (-not ((Test-AkariShouldChange -Target $target -Action $msg) -and $PSCmdlet.ShouldProcess($target, $msg))) { Write-AkariLog -Level INFO -Message $msg -Prefix 'reg' -Simulado; return $true }
    $base = Open-AkariInternalBaseKey -Hive $p.Hive
    try {
        $key = $base.OpenSubKey($p.SubKey, $true)
        if ($null -eq $key) { return $true }
        $empty = $false
        try {
            $existing = @($key.GetValueNames() | Where-Object { [string]::Equals($_, $Name, [System.StringComparison]::OrdinalIgnoreCase) })
            if ($existing.Count -gt 0) {
                $key.DeleteValue($Name, $false)
                Write-AkariLog -Level INFO -Message $msg -Prefix 'reg'
            }
            $empty = ($key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0)
        } finally {
            $key.Dispose()
        }
        if ($RemoveEmptyKey -and $empty) { $base.DeleteSubKey($p.SubKey, $false) }
    } finally {
        $base.Dispose()
    }
    return (-not (Get-AkariRegistryValue -Path $Path -Name $Name).Existe)
}

function ConvertFrom-AkariInternalRegString {
    # Unescapes the content of a .reg quoted string
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $sb = [System.Text.StringBuilder]::new()
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $c = $Text[$i]
        if ($c -eq '\' -and $i + 1 -lt $Text.Length) { $i++; [void]$sb.Append($Text[$i]) } else { [void]$sb.Append($c) }
    }
    return $sb.ToString()
}

function Read-AkariInternalRegQuoted {
    # Reads a quoted token starting at $Start; returns { Value; Next } (index after the closing quote)
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Line, [Parameter(Mandatory)][int]$Start)
    $i = $Start + 1
    while ($i -lt $Line.Length) {
        if ($Line[$i] -eq '\') { $i += 2; continue }
        if ($Line[$i] -eq '"') { break }
        $i++
    }
    if ($i -ge $Line.Length) { throw 'unterminated string' }
    return [pscustomobject]@{ Value = (ConvertFrom-AkariInternalRegString -Text $Line.Substring($Start + 1, $i - $Start - 1)); Next = $i + 1 }
}

function ConvertFrom-AkariInternalRegData {
    # Data part of a .reg value line -> { Type; Value; Remover }
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Data)
    $d = $Data.Trim()
    if ($d -eq '-') { return [pscustomobject]@{ Type = $null; Value = $null; Remover = $true } }
    if ($d.StartsWith('"')) {
        $q = Read-AkariInternalRegQuoted -Line $d -Start 0
        return [pscustomobject]@{ Type = 'String'; Value = $q.Value; Remover = $false }
    }
    $m = [regex]::Match($d, '^dword:([0-9a-fA-F]{1,8})$')
    if ($m.Success) { return [pscustomobject]@{ Type = 'DWord'; Value = [uint32]::Parse($m.Groups[1].Value, [System.Globalization.NumberStyles]::HexNumber); Remover = $false } }
    $m = [regex]::Match($d, '^hex(\((?<k>[0-9a-fA-F]+)\))?:(?<b>.*)$')
    if (-not $m.Success) { throw ("unsupported data '{0}'" -f $d) }
    $kindHex = 3
    if ($m.Groups['k'].Success) { $kindHex = [Convert]::ToInt32($m.Groups['k'].Value, 16) }
    $hexText = ($m.Groups['b'].Value -replace '\s', '').TrimEnd(',')
    $bytes = ConvertTo-AkariInternalByte -Value $hexText
    $unicode = [System.Text.Encoding]::Unicode
    switch ($kindHex) {
        0 { return [pscustomobject]@{ Type = 'None'; Value = (ConvertTo-AkariInternalHex -Bytes $bytes); Remover = $false } }
        1 { return [pscustomobject]@{ Type = 'String'; Value = $unicode.GetString($bytes).TrimEnd([char]0); Remover = $false } }
        2 { return [pscustomobject]@{ Type = 'ExpandString'; Value = $unicode.GetString($bytes).TrimEnd([char]0); Remover = $false } }
        3 { return [pscustomobject]@{ Type = 'Binary'; Value = (ConvertTo-AkariInternalHex -Bytes $bytes); Remover = $false } }
        4 {
            if ($bytes.Length -ne 4) { throw 'hex(4) needs 4 bytes' }
            return [pscustomobject]@{ Type = 'DWord'; Value = [BitConverter]::ToUInt32($bytes, 0); Remover = $false }
        }
        5 {
            if ($bytes.Length -ne 4) { throw 'hex(5) needs 4 bytes' }
            [array]::Reverse($bytes)
            return [pscustomobject]@{ Type = 'DWord'; Value = [BitConverter]::ToUInt32($bytes, 0); Remover = $false }
        }
        7 {
            $text = $unicode.GetString($bytes)
            $parts = @($text.Split([char]0))
            $n = $parts.Count
            while ($n -gt 0 -and $parts[$n - 1] -eq '') { $n-- }
            $items = [string[]]@()
            if ($n -gt 0) { $items = [string[]]$parts[0..($n - 1)] }
            return [pscustomobject]@{ Type = 'MultiString'; Value = $items; Remover = $false }
        }
        11 {
            if ($bytes.Length -ne 8) { throw 'hex(b) needs 8 bytes' }
            return [pscustomobject]@{ Type = 'QWord'; Value = [BitConverter]::ToUInt64($bytes, 0); Remover = $false }
        }
    }
    throw ("unsupported value type hex({0:x})" -f $kindHex)
}

function ConvertFrom-AkariRegFile {
    <#
    .SYNOPSIS
        Parses a .reg file into entries in the registry[] format of the manifest.
    .DESCRIPTION
        Supports UTF-16LE (BOM), UTF-8 and ANSI files, 'Windows Registry Editor Version 5.00' and
        REGEDIT4 headers, [key] and [-key], "name"/@ values, strings, dword:, hex:, hex(0/1/2/4/5/7/b):,
        '=-' removals, comments and line continuations.
    .PARAMETER Path
        .reg file.
    .OUTPUTS
        [pscustomobject] { Entradas (entries {path,name,type,value} or {path,name,remover}); Chaves (string[]); ChavesRemovidas (string[]) }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path)
    $ErrorActionPreference = 'Stop'
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $text = $null
    if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
        $text = [System.Text.Encoding]::Unicode.GetString($bytes, 2, $bytes.Length - 2)
    } elseif ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $text = [System.Text.Encoding]::UTF8.GetString($bytes, 3, $bytes.Length - 3)
    } else {
        try { $text = [System.Text.UTF8Encoding]::new($false, $true).GetString($bytes) } catch { $text = [System.Text.Encoding]::Default.GetString($bytes) }
    }
    $raw = $text -split "\r?\n"
    $lines = [System.Collections.Generic.List[string]]::new()
    $pending = $null
    foreach ($l in $raw) {
        $t = $l.TrimEnd()
        # A comment line inside a continued hex value is skipped (regedit does the same)
        if ($null -ne $pending -and $t.TrimStart().StartsWith(';')) { continue }
        if ($null -ne $pending) { $t = $pending + $t.TrimStart(); $pending = $null }
        if ($t.EndsWith('\') -and -not $t.StartsWith('[')) { $pending = $t.Substring(0, $t.Length - 1); continue }
        $lines.Add($t)
    }
    if ($null -ne $pending) { $lines.Add($pending) }

    $first = @($lines | Where-Object { $_.Trim() -ne '' -and -not $_.TrimStart().StartsWith(';') } | Select-Object -First 1)
    if ($first.Count -eq 0 -or ($first[0].Trim() -ne 'Windows Registry Editor Version 5.00' -and $first[0].Trim() -ne 'REGEDIT4')) {
        throw ("'{0}' is not a .reg file" -f $Path)
    }

    $entries = [System.Collections.Generic.List[object]]::new()
    $keys = [System.Collections.Generic.List[string]]::new()
    $deleted = [System.Collections.Generic.List[string]]::new()
    $current = $null
    $skipSection = $false
    $lineNo = 0
    $headerSeen = $false
    foreach ($line in $lines) {
        $lineNo++
        $t = $line.Trim()
        if ($t -eq '' -or $t.StartsWith(';')) { continue }
        if (-not $headerSeen) { $headerSeen = $true; continue }
        if ($t.StartsWith('[')) {
            if (-not $t.EndsWith(']')) { throw ("{0}:{1}: invalid key line" -f $Path, $lineNo) }
            $inner = $t.Substring(1, $t.Length - 2)
            if ($inner.StartsWith('-')) {
                $p = Split-AkariInternalRegistryPath -Path $inner.Substring(1)
                if (-not $deleted.Contains($p.Display)) { $deleted.Add($p.Display) }
                $current = $null
                $skipSection = $true
            } else {
                $p = Split-AkariInternalRegistryPath -Path $inner
                $current = $p.Display
                $skipSection = $false
                if (-not $keys.Contains($current)) { $keys.Add($current) }
            }
            continue
        }
        if ($skipSection) { continue }
        if ($null -eq $current) { throw ("{0}:{1}: value outside a key" -f $Path, $lineNo) }
        try {
            $name = $null
            $rest = $null
            if ($t.StartsWith('@')) {
                $name = ''
                $rest = $t.Substring(1).TrimStart()
            } elseif ($t.StartsWith('"')) {
                $q = Read-AkariInternalRegQuoted -Line $t -Start 0
                $name = $q.Value
                $rest = $t.Substring($q.Next).TrimStart()
            } else {
                throw 'invalid value line'
            }
            if (-not $rest.StartsWith('=')) { throw "missing '='" }
            $data = ConvertFrom-AkariInternalRegData -Data $rest.Substring(1)
        } catch {
            throw ("{0}:{1}: {2}" -f $Path, $lineNo, $_.Exception.Message)
        }
        if ($data.Remover) {
            $entries.Add([pscustomobject]@{ path = $current; name = $name; remover = $true })
        } else {
            $entries.Add([pscustomobject]@{ path = $current; name = $name; type = $data.Type; value = $data.Value })
        }
    }
    return [pscustomobject]@{
        Entradas        = $entries.ToArray()
        Chaves          = [string[]]$keys.ToArray()
        ChavesRemovidas = [string[]]$deleted.ToArray()
    }
}

function Get-AkariInternalRegFile {
    # Parsed .reg of a tweak (cached by path + write time)
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $cache = Get-AkariInternalScriptValue -Name 'AkariRegFileCache'
    if ($null -eq $cache) { $cache = @{}; $script:AkariRegFileCache = $cache }
    $stamp = [System.IO.File]::GetLastWriteTimeUtc($Path).Ticks
    $hit = $cache[$Path]
    if ($null -ne $hit -and $hit.Stamp -eq $stamp) { return $hit.Value }
    $value = ConvertFrom-AkariRegFile -Path $Path
    $cache[$Path] = @{ Stamp = $stamp; Value = $value }
    return $value
}

function Get-AkariInternalKeyTreeValue {
    # Every value under a key, recursively: { path; name } (used for [-key] sections)
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $p = Split-AkariInternalRegistryPath -Path $Path
    $base = Open-AkariInternalBaseKey -Hive $p.Hive
    try {
        $stack = [System.Collections.Generic.Stack[string]]::new()
        $stack.Push($p.SubKey)
        $prefix = $p.Display.Substring(0, $p.Display.IndexOf(':'))
        while ($stack.Count -gt 0) {
            $sub = $stack.Pop()
            $key = $base.OpenSubKey($sub, $false)
            if ($null -eq $key) { continue }
            try {
                $names = @($key.GetValueNames())
                if ($names.Count -eq 0) { $names = @('') }
                foreach ($n in $names) { [pscustomobject]@{ path = ('{0}:\{1}' -f $prefix, $sub); name = $n } }
                foreach ($c in $key.GetSubKeyNames()) { $stack.Push($sub + '\' + $c) }
            } finally {
                $key.Dispose()
            }
        }
    } finally {
        $base.Dispose()
    }
}

function Test-AkariInternalKeyExist {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    $p = Split-AkariInternalRegistryPath -Path $Path
    $base = Open-AkariInternalBaseKey -Hive $p.Hive
    try {
        $key = $base.OpenSubKey($p.SubKey, $false)
        if ($null -eq $key) { return $false }
        $key.Dispose()
        return $true
    } finally {
        $base.Dispose()
    }
}

# ---------------------------------------------------------------- services

function Get-AkariServiceState {
    <#
    .SYNOPSIS
        Startup type and running state of a service (AutomaticDelayed detected by DelayedAutostart).
    .PARAMETER Name
        Service name.
    .OUTPUTS
        [pscustomobject] { Existe; Startup; Rodando }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9_.-]+$')][string]$Name)
    $ErrorActionPreference = 'Stop'
    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $svc) { return [pscustomobject]@{ Existe = $false; Startup = $null; Rodando = $false } }
    $startup = [string]$svc.StartType
    if ($startup -eq 'Automatic') {
        try {
            $d = Get-AkariRegistryValue -Path ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $Name) -Name 'DelayedAutostart'
            if ($d.Existe -and $d.Tipo -eq 'DWord' -and [uint32]$d.Valor -eq 1) { $startup = 'AutomaticDelayed' }
        } catch {
            Write-Verbose ('DelayedAutostart: ' + $_.Exception.Message)
        }
    }
    return [pscustomobject]@{ Existe = $true; Startup = $startup; Rodando = ([string]$svc.Status -eq 'Running') }
}

function Invoke-AkariInternalNative {
    # Runs a system executable without logging its output; returns { ExitCode; Output }
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$FilePath, [string[]]$ArgumentList = @(), [int]$TimeoutSeconds = 120)
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $FilePath
    $psi.Arguments = Join-AkariInternalArgument -ArgumentList $ArgumentList
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $oem = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
    $psi.StandardOutputEncoding = $oem
    $psi.StandardErrorEncoding = $oem
    $proc = [System.Diagnostics.Process]::Start($psi)
    try {
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($TimeoutSeconds * 1000)) {
            try { $proc.Kill() } catch { Write-Verbose $_.Exception.Message }
            return [pscustomobject]@{ ExitCode = -1; Output = 'timeout' }
        }
        $proc.WaitForExit()
        [void][System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]@($outTask, $errTask), 5000)
        return [pscustomobject]@{ ExitCode = $proc.ExitCode; Output = ($outTask.Result + $errTask.Result).Trim() }
    } finally {
        $proc.Dispose()
    }
}

function Invoke-AkariInternalSc {
    # sc.exe (only for AutomaticDelayed / Automatic from delayed)
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$ArgumentList)
    return (Invoke-AkariInternalNative -FilePath (Join-Path ([Environment]::SystemDirectory) 'sc.exe') -ArgumentList $ArgumentList)
}

function Set-AkariServiceStartup {
    <#
    .SYNOPSIS
        Changes the startup type of a service (AutomaticDelayed via sc.exe), optionally stopping or starting it.
    .PARAMETER Name
        Service name.
    .PARAMETER Startup
        Disabled, Manual, Automatic or AutomaticDelayed.
    .PARAMETER Stop
        Stop the service afterwards (Stop-Service -Force).
    .PARAMETER StartIfWasRunning
        Start the service afterwards (it was running before the change being undone).
    .OUTPUTS
        [pscustomobject] { Ok; Depois; Existe; Simulado }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9_.-]+$')][string]$Name,
        [Parameter(Mandatory)][ValidateSet('Disabled', 'Manual', 'Automatic', 'AutomaticDelayed')][string]$Startup,
        [switch]$Stop,
        [switch]$StartIfWasRunning
    )
    $ErrorActionPreference = 'Stop'
    $before = Get-AkariServiceState -Name $Name
    if (-not $before.Existe) {
        Write-AkariLog -Level INFO -Prefix 'svc' -Message (Get-AkariText -Key 'log.msg.svc.inexistente' -Arguments @($Name))
        return [pscustomobject]@{ Ok = $true; Depois = $null; Existe = $false; Simulado = $false }
    }
    if (@('Disabled', 'Manual', 'Automatic', 'AutomaticDelayed') -notcontains $before.Startup) {
        Write-AkariLog -Level AVISO -Prefix 'svc' -Message (Get-AkariText -Key 'log.msg.svc.naoSuportado' -Arguments @($Name, $before.Startup))
        return [pscustomobject]@{ Ok = $false; Depois = $before.Startup; Existe = $true; Simulado = $false }
    }
    $msg = Get-AkariText -Key 'log.msg.svc.alterado' -Arguments @($Name, $before.Startup, $Startup)
    if (-not ((Test-AkariShouldChange -Target $Name -Action $msg) -and $PSCmdlet.ShouldProcess($Name, $msg))) { Write-AkariLog -Level INFO -Message $msg -Prefix 'svc' -Simulado;
        return [pscustomobject]@{ Ok = $true; Depois = $null; Existe = $true; Simulado = $true }
    }
    if ($Startup -eq 'AutomaticDelayed') {
        $r = Invoke-AkariInternalSc -ArgumentList @('config', $Name, 'start=', 'delayed-auto')
        if ($r.ExitCode -ne 0) { throw ("sc.exe config {0}: {1}" -f $Name, $r.Output) }
    } elseif ($Startup -eq 'Automatic' -and $before.Startup -eq 'AutomaticDelayed') {
        $r = Invoke-AkariInternalSc -ArgumentList @('config', $Name, 'start=', 'auto')
        if ($r.ExitCode -ne 0) { throw ("sc.exe config {0}: {1}" -f $Name, $r.Output) }
    } else {
        Set-Service -Name $Name -StartupType $Startup -Confirm:$false -ErrorAction Stop
    }
    if ($Stop) {
        Stop-Service -Name $Name -Force -Confirm:$false -ErrorAction Stop
        Write-AkariLog -Level INFO -Prefix 'svc' -Message (Get-AkariText -Key 'log.msg.svc.parado' -Arguments @($Name))
    }
    if ($StartIfWasRunning) { Start-Service -Name $Name -Confirm:$false -ErrorAction Stop }
    $after = Get-AkariServiceState -Name $Name
    $ok = ($after.Startup -eq $Startup)
    if ($ok) { Write-AkariLog -Level INFO -Prefix 'svc' -Message $msg }
    else { Write-AkariLog -Level ERRO -Prefix 'svc' -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($Name, $after.Startup)) }
    return [pscustomobject]@{ Ok = $ok; Depois = $after.Startup; Existe = $true; Simulado = $false }
}

# ---------------------------------------------------------------- processes

function Join-AkariInternalArgument {
    # Command line from an argument list (Windows quoting rules); pre-quoted arguments pass as is
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyCollection()][string[]]$ArgumentList)
    $parts = foreach ($a in @($ArgumentList)) {
        if ($null -eq $a -or $a -eq '') { '""'; continue }
        if ($a.Length -ge 2 -and $a.StartsWith('"') -and $a.EndsWith('"')) { $a; continue }
        if ($a -notmatch '[\s"]') { $a; continue }
        $sb = [System.Text.StringBuilder]::new()
        [void]$sb.Append('"')
        $slashes = 0
        foreach ($ch in $a.ToCharArray()) {
            if ($ch -eq '\') { $slashes++; continue }
            if ($ch -eq '"') { [void]$sb.Append('\', $slashes * 2 + 1); [void]$sb.Append('"'); $slashes = 0; continue }
            if ($slashes -gt 0) { [void]$sb.Append('\', $slashes); $slashes = 0 }
            [void]$sb.Append($ch)
        }
        if ($slashes -gt 0) { [void]$sb.Append('\', $slashes * 2) }
        [void]$sb.Append('"')
        $sb.ToString()
    }
    return (@($parts) -join ' ')
}

function Get-AkariInternalProcessLabel {
    # Short name of what a process runs (script file for powershell -File / cmd /c)
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$FilePath, [string[]]$ArgumentList = @())
    $list = @($ArgumentList)
    for ($i = 0; $i -lt $list.Count - 1; $i++) {
        if ($list[$i] -eq '-File') { return [System.IO.Path]::GetFileName($list[$i + 1].Trim('"')) }
        if ($list[$i] -eq '/c') {
            $m = [regex]::Match($list[$i + 1], '^"*([^"]+)"')
            if ($m.Success) { return [System.IO.Path]::GetFileName($m.Groups[1].Value) }
            return [System.IO.Path]::GetFileName($list[$i + 1].Trim('"'))
        }
    }
    return [System.IO.Path]::GetFileName($FilePath)
}

function Stop-AkariInternalProcessTree {
    # Kills a process and its children
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][System.Diagnostics.Process]$Process)
    if (-not $PSCmdlet.ShouldProcess([string]$Process.Id, 'Kill process tree')) { return }
    try {
        [void](Invoke-AkariInternalNative -FilePath (Join-Path ([Environment]::SystemDirectory) 'taskkill.exe') -ArgumentList @('/PID', [string]$Process.Id, '/T', '/F') -TimeoutSeconds 15)
    } catch {
        Write-Verbose ('taskkill: ' + $_.Exception.Message)
    }
    try { if (-not $Process.HasExited) { $Process.Kill() } } catch { Write-Verbose ('kill: ' + $_.Exception.Message) }
}

function Invoke-AkariProcess {
    <#
    .SYNOPSIS
        Runs a process with redirected output (OEM code page), timeout and logging of every line.
    .DESCRIPTION
        Each output line goes to the log as INFO with the prefix. Timeout -> process tree killed,
        ERRO log.msg.script.timeout. Exit code other than 0/3010 -> ERRO log.msg.script.codigo.
        -DryRun / -WhatIf: nothing runs (Simulado = $true, ExitCode 0).
    .PARAMETER FilePath
        Executable (use absolute paths).
    .PARAMETER ArgumentList
        Arguments (quoted with the Windows rules; pre-quoted arguments pass as is).
    .PARAMETER TimeoutSeconds
        Maximum time (default 300).
    .PARAMETER Prefix
        Log prefix (ps1, bat, ...).
    .PARAMETER Job
        Async job (the running process is never interrupted by a cancel request).
    .OUTPUTS
        [pscustomobject] { ExitCode; Saida (string[]); TimedOut; Simulado }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Job', Justification = 'Contract parameter (ARCHITECTURE 13.7): cancellation is cooperative between items, so a running process is never interrupted.')]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [ValidateRange(1, 86400)][int]$TimeoutSeconds = 300,
        [string]$Prefix,
        [object]$Job
    )
    $ErrorActionPreference = 'Stop'
    $logPrefix = $null
    if (@('reg', 'ps1', 'bat', 'svc', 'app', 'winget', 'gpu') -contains $Prefix) { $logPrefix = $Prefix }
    $label = Get-AkariInternalProcessLabel -FilePath $FilePath -ArgumentList $ArgumentList
    $action = Get-AkariText -Key 'log.msg.script.inicio' -Arguments @($label)
    $logArgs = @{}
    if ($logPrefix) { $logArgs.Prefix = $logPrefix }
    if (-not ((Test-AkariShouldChange -Target $FilePath -Action $action) -and $PSCmdlet.ShouldProcess($FilePath, $action))) {
        Write-AkariLog -Level INFO -Message $action @logArgs -Simulado
        return [pscustomobject]@{ ExitCode = 0; Saida = [string[]]@(); TimedOut = $false; Simulado = $true }
    }
    Write-AkariLog -Level INFO -Message $action @logArgs

    $oem = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $FilePath
    $psi.Arguments = Join-AkariInternalArgument -ArgumentList $ArgumentList
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $oem
    $psi.StandardErrorEncoding = $oem
    $psi.WorkingDirectory = [System.IO.Path]::GetTempPath()
    # Scripts of assets/ find the data and state folders through these variables (22.9)
    try {
        $psi.EnvironmentVariables['AKARI_DATA_ROOT'] = Get-AkariPath -Name DataRoot
        $psi.EnvironmentVariables['AKARI_ESTADO'] = Get-AkariPath -Name Estado
    } catch {
        Write-Verbose ('process environment: ' + $_.Exception.Message)
    }

    $saida = [System.Collections.Generic.List[string]]::new()
    $timedOut = $false
    $proc = [System.Diagnostics.Process]::Start($psi)
    try {
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $readers = @($proc.StandardOutput, $proc.StandardError)
        $tasks = @($readers[0].ReadLineAsync(), $readers[1].ReadLineAsync())
        while ($true) {
            $progress = $false
            for ($i = 0; $i -lt 2; $i++) {
                $task = $tasks[$i]
                if ($null -eq $task -or -not $task.IsCompleted) { continue }
                $line = $task.Result
                if ($null -eq $line) { $tasks[$i] = $null; continue }
                $progress = $true
                $tasks[$i] = $readers[$i].ReadLineAsync()
                $clean = $line.TrimEnd()
                if ($clean -eq '' -or $clean.StartsWith('#< CLIXML') -or $clean.StartsWith('<Objs ')) { continue }
                $saida.Add($clean)
                Write-AkariLog -Level INFO -Message $clean @logArgs
            }
            if ($null -eq $tasks[0] -and $null -eq $tasks[1]) { break }
            if ($watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
                $timedOut = $true
                Stop-AkariInternalProcessTree -Process $proc -Confirm:$false
                break
            }
            if (-not $progress) {
                $pendingTasks = [System.Threading.Tasks.Task[]]@($tasks | Where-Object { $null -ne $_ })
                [void][System.Threading.Tasks.Task]::WaitAny($pendingTasks, 100)
            }
        }
        $exit = -1
        if ($timedOut) {
            [void]$proc.WaitForExit(5000)
            Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.script.timeout' -Arguments @($label, $TimeoutSeconds)) @logArgs
        } else {
            $proc.WaitForExit()
            $exit = $proc.ExitCode
            if ($exit -ne 0 -and $exit -ne 3010) {
                Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.script.codigo' -Arguments @($label, $exit)) @logArgs
            }
        }
        return [pscustomobject]@{ ExitCode = $exit; Saida = [string[]]$saida.ToArray(); TimedOut = $timedOut; Simulado = $false }
    } finally {
        $proc.Dispose()
    }
}

function Get-AkariInternalCmdPath {
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return (Join-Path ([Environment]::SystemDirectory) 'cmd.exe')
}

# ---------------------------------------------------------------- detection

function Clear-AkariInternalDetectZombie {
    # Disposes timed-out detect pipelines whose stop finished; with -Force closes the rest asynchronously
    [CmdletBinding()]
    param([switch]$Force)
    $zombies = Get-AkariInternalScriptValue -Name 'AkariDetectZombies'
    if ($null -eq $zombies) { return }
    foreach ($z in @($zombies.ToArray())) {
        if ($z.Stop.IsCompleted) {
            try { $z.PowerShell.EndStop($z.Stop) } catch { Write-Verbose ('detect EndStop: ' + $_.Exception.Message) }
            try { $z.PowerShell.Dispose() } catch { Write-Verbose ('detect Dispose: ' + $_.Exception.Message) }
            try { $z.Runspace.Dispose() } catch { Write-Verbose ('detect runspace: ' + $_.Exception.Message) }
            [void]$zombies.Remove($z)
        } elseif ($Force) {
            try { $z.Runspace.CloseAsync() } catch { Write-Verbose ('detect CloseAsync: ' + $_.Exception.Message) }
            [void]$zombies.Remove($z)
        }
    }
}

function Close-AkariInternalDetectRunspace {
    # Closes the cached detect runspace and the timed-out ones (end of every worker job)
    [CmdletBinding()]
    param()
    $rs = Get-AkariInternalScriptValue -Name 'AkariDetectRunspace'
    if ($null -ne $rs) {
        try { $rs.Dispose() } catch { Write-Verbose ('detect runspace: ' + $_.Exception.Message) }
        $script:AkariDetectRunspace = $null
    }
    Clear-AkariInternalDetectZombie -Force
}

function Invoke-AkariInternalDetect {
    # Runs a detect.ps1 in a separate runspace (StrictMode Off, timeout 5 s); last output line or $null.
    # On timeout the pipeline is stopped in the background and disposed later (no leak, no block).
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    Clear-AkariInternalDetectZombie
    $timeoutMs = Get-AkariInternalScriptValue -Name 'AkariDetectTimeoutMs'
    if ($null -eq $timeoutMs) { $timeoutMs = 5000 }
    $rs = Get-AkariInternalScriptValue -Name 'AkariDetectRunspace'
    if ($null -eq $rs -or $rs.RunspaceStateInfo.State -ne [System.Management.Automation.Runspaces.RunspaceState]::Opened) {
        $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
        $rs.Open()
        $script:AkariDetectRunspace = $rs
    }
    $ps = [System.Management.Automation.PowerShell]::Create()
    $ps.Runspace = $rs
    $code = 'param($DetectPath) Set-StrictMode -Off; $ErrorActionPreference = ''Continue''; $ProgressPreference = ''SilentlyContinue''; & $DetectPath 2>$null | ForEach-Object { [string]$_ }'
    [void]$ps.AddScript($code).AddArgument($Path)
    $keep = $false
    try {
        $handle = $ps.BeginInvoke()
        if (-not $handle.AsyncWaitHandle.WaitOne([int]$timeoutMs)) {
            $zombies = Get-AkariInternalScriptValue -Name 'AkariDetectZombies'
            if ($null -eq $zombies) { $zombies = [System.Collections.Generic.List[object]]::new(); $script:AkariDetectZombies = $zombies }
            $zombies.Add([pscustomobject]@{ PowerShell = $ps; Runspace = $rs; Stop = $ps.BeginStop($null, $null) })
            $script:AkariDetectRunspace = $null
            $keep = $true
            return $null
        }
        $out = @($ps.EndInvoke($handle))
        $lines = @($out | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -ne '' })
        if ($lines.Count -eq 0) { return $null }
        return $lines[$lines.Count - 1]
    } catch {
        return $null
    } finally {
        if (-not $keep) { $ps.Dispose() }
    }
}

function ConvertFrom-AkariInternalDetectLine {
    # Protocol of ARCHITECTURE 8.5 -> { Estado; OpcaoAtiva }
    [CmdletBinding()]
    param([AllowNull()][string]$Line, [AllowNull()][object]$Opcoes)
    $estado = 'desconhecido'
    $opcao = $null
    if ($null -ne $Line) {
        $cmp = [System.StringComparison]::OrdinalIgnoreCase
        if ($null -ne $Opcoes) {
            if ([string]::Equals($Line, 'nenhuma', $cmp)) { $estado = 'nao-aplicado' }
            else {
                foreach ($o in @($Opcoes)) {
                    if ([string]::Equals($Line, [string]$o.id, $cmp)) { $estado = 'aplicado'; $opcao = [string]$o.id; break }
                }
            }
        }
        if ($estado -eq 'desconhecido') {
            if ([string]::Equals($Line, 'aplicado', $cmp) -or [string]::Equals($Line, 'True', $cmp)) { $estado = 'aplicado' }
            elseif ([string]::Equals($Line, 'nao-aplicado', $cmp) -or [string]::Equals($Line, 'False', $cmp)) { $estado = 'nao-aplicado' }
            elseif ([string]::Equals($Line, 'parcial', $cmp)) { $estado = 'parcial' }
        }
    }
    return [pscustomobject]@{ Estado = $estado; OpcaoAtiva = $opcao }
}

function Get-AkariInternalAggregateState {
    [CmdletBinding()]
    [OutputType([string])]
    param([int]$Match, [int]$Total)
    if ($Total -le 0) { return 'desconhecido' }
    if ($Match -eq $Total) { return 'aplicado' }
    if ($Match -eq 0) { return 'nao-aplicado' }
    return 'parcial'
}

function Test-AkariInternalEntryMatch {
    # Whether a registry entry of the manifest (or of a parsed .reg) matches the current value
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][object]$Entry)
    if ((Get-AkariInternalMember -Object $Entry -Name 'remover') -eq $true) {
        return (-not (Get-AkariRegistryValue -Path $Entry.path -Name $Entry.name).Existe)
    }
    return (Test-AkariRegistryValue -Path $Entry.path -Name $Entry.name -Type $Entry.type -Value $Entry.value)
}

function Get-AkariInternalTweakState {
    # TweakState of one tweak (ARCHITECTURE 9.1 / 9.4)
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Tweak)
    $id = [string]$Tweak.id
    $detalhes = [System.Collections.Generic.List[string]]::new()
    $estado = 'desconhecido'
    $fonte = 'nenhuma'
    $opcao = $null
    try {
        $detect = Get-AkariInternalMember -Object $Tweak -Name 'detect'
        switch ([string]$Tweak.tipo) {
            'registry' {
                $entries = @($Tweak.registry)
                $match = 0
                foreach ($e in $entries) {
                    $ok = Test-AkariInternalEntryMatch -Entry $e
                    if ($ok) { $match++ }
                    $detalhes.Add(('{0}\{1}: {2}' -f $e.path, $e.name, $ok))
                }
                $estado = Get-AkariInternalAggregateState -Match $match -Total $entries.Count
                $fonte = 'registro'
            }
            'regfile' {
                if ($detect) {
                    $line = Invoke-AkariInternalDetect -Path (Resolve-AkariAssetPath -RelativePath $detect)
                    $estado = (ConvertFrom-AkariInternalDetectLine -Line $line -Opcoes $null).Estado
                    $fonte = 'detect'
                } else {
                    $parsed = Get-AkariInternalRegFile -Path (Resolve-AkariAssetPath -RelativePath $Tweak.arquivo)
                    $total = 0
                    $match = 0
                    foreach ($e in @($parsed.Entradas)) {
                        $total++
                        $ok = Test-AkariInternalEntryMatch -Entry $e
                        if ($ok) { $match++ }
                        $detalhes.Add(('{0}\{1}: {2}' -f $e.path, $e.name, $ok))
                    }
                    foreach ($k in @($parsed.ChavesRemovidas)) {
                        $total++
                        $ok = -not (Test-AkariInternalKeyExist -Path $k)
                        if ($ok) { $match++ }
                        $detalhes.Add(('[-{0}]: {1}' -f $k, $ok))
                    }
                    $estado = Get-AkariInternalAggregateState -Match $match -Total $total
                    $fonte = 'registro'
                }
            }
            'service' {
                $exist = 0
                $match = 0
                foreach ($s in @($Tweak.servicos)) {
                    $st = Get-AkariServiceState -Name $s.nome
                    if (-not $st.Existe) { $detalhes.Add(('{0}: -' -f $s.nome)); continue }
                    $exist++
                    if ($st.Startup -eq $s.startup) { $match++ }
                    $detalhes.Add(('{0}: {1}' -f $s.nome, $st.Startup))
                }
                $estado = Get-AkariInternalAggregateState -Match $match -Total $exist
                $fonte = 'servico'
            }
            default {
                if ($detect) {
                    $line = Invoke-AkariInternalDetect -Path (Resolve-AkariAssetPath -RelativePath $detect)
                    $parsed = ConvertFrom-AkariInternalDetectLine -Line $line -Opcoes (Get-AkariInternalMember -Object $Tweak -Name 'opcoes')
                    $estado = $parsed.Estado
                    $opcao = $parsed.OpcaoAtiva
                    $fonte = 'detect'
                    if ($null -ne $line) { $detalhes.Add($line) }
                } else {
                    $h = Get-AkariHistoryState -TweakId $id
                    if ($null -ne $h) { $estado = $h; $fonte = 'historico' }
                }
            }
        }
    } catch {
        $estado = 'desconhecido'
        $detalhes.Add($_.Exception.Message)
    }
    if ($estado -eq 'desconhecido' -and $fonte -ne 'historico') { $fonte = 'nenhuma' }
    return [pscustomobject]@{ Id = $id; Estado = $estado; Fonte = $fonte; OpcaoAtiva = $opcao; Detalhes = [string[]]$detalhes.ToArray() }
}

function Get-AkariTweakState {
    <#
    .SYNOPSIS
        Detects the state of tweaks (registry, services, detect.ps1 or history). Reads only.
    .PARAMETER Tweak
        Tweaks of the manifest.
    .PARAMETER Job
        Async job: stops between tweaks when cancellation is requested.
    .OUTPUTS
        TweakState[] { Id; Estado; Fonte; OpcaoAtiva; Detalhes }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Tweak,
        [object]$Job
    )
    $ErrorActionPreference = 'Stop'
    foreach ($t in $Tweak) {
        if (Test-AkariAsyncCancel -Job $Job) { break }
        Get-AkariInternalTweakState -Tweak $t
    }
}

# ---------------------------------------------------------------- apply / undo

function ConvertTo-AkariInternalItemResult {
    # ItemResult of ARCHITECTURE 9.2
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Data)
    $mensagens = [string[]]@()
    if ($Data.ContainsKey('Mensagens') -and $null -ne $Data.Mensagens) { $mensagens = [string[]]@($Data.Mensagens) }
    return [pscustomobject]@{
        Id             = [string]$Data.Id
        Nome           = [string]$Data.Nome
        Prefixo        = [string]$Data.Prefixo
        Acao           = [string]$Data.Acao
        Status         = [string]$Data.Status
        RequerReinicio = [bool]$Data.RequerReinicio
        Mensagens      = $mensagens
        Erro           = $Data.Erro
        Opcao          = $Data.Opcao
        DuracaoMs      = [int]$Data.DuracaoMs
    }
}

function Restore-AkariInternalRegistryRecord {
    # Writes back a valorRegistro from a backup session; returns $null or an error text
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][object]$Record)
    if (-not $PSCmdlet.ShouldProcess(([string]$Record.path + '\' + [string]$Record.name), 'Restore registry value')) { return $null }
    if ($Record.existia) {
        $type = [string]$Record.type
        if (@('DWord', 'QWord', 'String', 'ExpandString', 'MultiString', 'Binary', 'None') -notcontains $type) {
            return ("unsupported type {0} for {1}\{2}" -f $type, $Record.path, $Record.name)
        }
        $r = Set-AkariRegistryValue -Path $Record.path -Name $Record.name -Type $type -Value $Record.value
        if (-not $r.Ok) { return (Get-AkariText -Key 'log.msg.reg.conferencia' -Arguments @($Record.path, $Record.name, (Format-AkariInternalRegistryDisplay -Value $Record.value), (Format-AkariInternalRegistryDisplay -Value $r.Lido))) }
        return $null
    }
    $removeKey = -not [bool]$Record.chaveExistia
    if ($Record.chaveExistia -and -not (Test-AkariInternalKeyExist -Path $Record.path)) {
        $msg = Get-AkariText -Key 'log.msg.reg.chaveCriada' -Arguments @($Record.path)
        if ((Test-AkariShouldChange -Target $Record.path -Action $msg) -and $PSCmdlet.ShouldProcess($Record.path, $msg)) {
            $p = Split-AkariInternalRegistryPath -Path $Record.path
            $base = Open-AkariInternalBaseKey -Hive $p.Hive
            try { $base.CreateSubKey($p.SubKey).Dispose() } finally { $base.Dispose() }
            Write-AkariLog -Level INFO -Prefix 'reg' -Message $msg
        } else {
            Write-AkariLog -Level INFO -Prefix 'reg' -Message $msg -Simulado
        }
    }
    if (-not (Remove-AkariRegistryValue -Path $Record.path -Name $Record.name -RemoveEmptyKey:$removeKey)) {
        return (Get-AkariText -Key 'log.msg.reg.removido' -Arguments @($Record.path, $Record.name))
    }
    return $null
}

function Invoke-AkariInternalRegImport {
    # reg.exe import (64-bit view); simulation aware; returns { Ok; Simulado; Erro }
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Path)
    $msg = Get-AkariText -Key 'log.msg.reg.importado' -Arguments @([System.IO.Path]::GetFileName($Path))
    if (-not ((Test-AkariShouldChange -Target $Path -Action $msg) -and $PSCmdlet.ShouldProcess($Path, $msg))) { Write-AkariLog -Level INFO -Message $msg -Prefix 'reg' -Simulado;
        return [pscustomobject]@{ Ok = $true; Simulado = $true; Erro = $null }
    }
    $r = Invoke-AkariInternalNative -FilePath (Join-Path ([Environment]::SystemDirectory) 'reg.exe') -ArgumentList @('import', $Path, '/reg:64')
    if ($r.ExitCode -ne 0) { return [pscustomobject]@{ Ok = $false; Simulado = $false; Erro = ('reg import: ' + $r.Output) } }
    Write-AkariLog -Level INFO -Prefix 'reg' -Message $msg
    return [pscustomobject]@{ Ok = $true; Simulado = $false; Erro = $null }
}

function Save-AkariInternalTweakBackup {
    # Records the previous state of a tweak in the session and persists it (throws on failure)
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Tweak, [Parameter(Mandatory)][object]$Session, [AllowNull()][object]$State)
    $id = [string]$Tweak.id
    $tipo = [string]$Tweak.tipo
    switch ($tipo) {
        'registry' {
            foreach ($e in @($Tweak.registry)) { Add-AkariBackupRegistryValue -Session $Session -TweakId $id -TipoTweak $tipo -Path $e.path -Name $e.name }
        }
        'regfile' {
            $parsed = Get-AkariInternalRegFile -Path (Resolve-AkariAssetPath -RelativePath $Tweak.arquivo)
            foreach ($e in @($parsed.Entradas)) { Add-AkariBackupRegistryValue -Session $Session -TweakId $id -TipoTweak $tipo -Path $e.path -Name $e.name }
            foreach ($k in @($parsed.ChavesRemovidas)) {
                foreach ($v in @(Get-AkariInternalKeyTreeValue -Path $k)) { Add-AkariBackupRegistryValue -Session $Session -TweakId $id -TipoTweak $tipo -Path $v.path -Name $v.name }
            }
            $previous = Get-AkariInternalBackupItem -TweakId $id
            if ($null -ne $previous) {
                foreach ($r in @(Get-AkariInternalMemberList -Object $previous -Name 'registry')) {
                    if ($null -ne $r) { Add-AkariBackupRegistryValue -Session $Session -TweakId $id -TipoTweak $tipo -Path $r.path -Name $r.name }
                }
            }
        }
        'service' {
            foreach ($s in @($Tweak.servicos)) { Add-AkariBackupService -Session $Session -TweakId $id -TipoTweak $tipo -Name $s.nome }
        }
        default {
            [void](Add-AkariInternalBackupItem -Session $Session -TweakId $id -TipoTweak $tipo)
            if ($null -ne (Get-AkariInternalMember -Object $Tweak -Name 'opcoes')) {
                $anterior = 'nenhuma'
                if ($null -ne $State -and $State.OpcaoAtiva) { $anterior = [string]$State.OpcaoAtiva }
                Add-AkariBackupOption -Session $Session -TweakId $id -OpcaoAnterior $anterior
            }
        }
    }
    [void](Save-AkariBackupSession -Session $Session)
}

function Invoke-AkariInternalScriptResult {
    # Runs a tweak script and maps the exit code -> { Ok; Reboot; Erro; Simulado }
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Tweak, [Parameter(Mandatory)][string]$Relative, [string]$Opcao, [object]$Job)
    $path = Resolve-AkariAssetPath -RelativePath $Relative
    $timeout = 300
    $t = Get-AkariInternalMember -Object $Tweak -Name 'timeoutSeg'
    if ($null -ne $t) { $timeout = [int]$t }
    if ($Tweak.tipo -eq 'bat') {
        $r = Invoke-AkariProcess -FilePath (Get-AkariInternalCmdPath) -ArgumentList @('/d', '/c', ('""' + $path + '""')) -TimeoutSeconds $timeout -Prefix 'bat' -Job $Job
    } else {
        $argList = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $path)
        if ($Opcao) { $argList += @('-Opcao', $Opcao) }
        $r = Invoke-AkariProcess -FilePath (Get-AkariInternalPowerShellPath) -ArgumentList $argList -TimeoutSeconds $timeout -Prefix 'ps1' -Job $Job
    }
    $label = [System.IO.Path]::GetFileName($path)
    if ($r.Simulado) { return [pscustomobject]@{ Ok = $true; Reboot = $false; Erro = $null; Simulado = $true } }
    if ($r.TimedOut) { return [pscustomobject]@{ Ok = $false; Reboot = $false; Erro = (Get-AkariText -Key 'log.msg.script.timeout' -Arguments @($label, $timeout)); Simulado = $false } }
    if ($r.ExitCode -eq 0 -or $r.ExitCode -eq 3010) { return [pscustomobject]@{ Ok = $true; Reboot = ($r.ExitCode -eq 3010); Erro = $null; Simulado = $false } }
    return [pscustomobject]@{ Ok = $false; Reboot = $false; Erro = (Get-AkariText -Key 'log.msg.script.codigo' -Arguments @($label, $r.ExitCode)); Simulado = $false }
}

function Invoke-AkariInternalTweakChange {
    # Executes the change of one tweak; returns { Ok; Reboot; Erro; Simulado; Pulado }
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Tweak,
        [Parameter(Mandatory)][string]$Action,
        [string]$Opcao,
        [object]$Job,
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[string]]$Mensagens,
        [Parameter(Mandatory)][string]$Nome
    )
    $id = [string]$Tweak.id
    $result = [pscustomobject]@{ Ok = $true; Reboot = $false; Erro = $null; Simulado = $false; Pulado = $false }
    switch ([string]$Tweak.tipo) {
        'registry' {
            $entries = @($Tweak.registry)
            if ($Action -eq 'Undo') { [array]::Reverse($entries) }
            $warned = $false
            $restored = $null
            foreach ($e in $entries) {
                $isRemove = (Get-AkariInternalMember -Object $e -Name 'remover') -eq $true
                if ($Action -eq 'Apply') {
                    if ($isRemove) {
                        if (-not (Remove-AkariRegistryValue -Path $e.path -Name $e.name)) { $result.Ok = $false; $result.Erro = Get-AkariText -Key 'log.msg.reg.removido' -Arguments @($e.path, $e.name); break }
                    } else {
                        $r = Set-AkariRegistryValue -Path $e.path -Name $e.name -Type $e.type -Value $e.value
                        if ($r.Simulado) { $result.Simulado = $true }
                        if (-not $r.Ok) { $result.Ok = $false; $result.Erro = Get-AkariText -Key 'log.msg.reg.conferencia' -Arguments @($e.path, $e.name, (Format-AkariInternalRegistryDisplay -Value $e.value), (Format-AkariInternalRegistryDisplay -Value $r.Lido)); break }
                    }
                    continue
                }
                if ($null -eq $restored) {
                    # Undo: every record of the latest application (parent keys created by it included)
                    $restored = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                    $records = @(Get-AkariInternalMemberList -Object (Get-AkariInternalBackupItem -TweakId $id) -Name 'registry')
                    [array]::Reverse($records)
                    $err = $null
                    foreach ($rec in $records) {
                        $err = Restore-AkariInternalRegistryRecord -Record $rec -Confirm:$false
                        if ($err) { break }
                        [void]$restored.Add(([string]$rec.path + '|' + [string]$rec.name))
                    }
                    if ($err) { $result.Ok = $false; $result.Erro = $err; break }
                }
                $entryPath = (Split-AkariInternalRegistryPath -Path $e.path).Display
                if ($restored.Contains($entryPath + '|' + [string]$e.name)) { continue }
                $backup = Get-AkariBackupValue -TweakId $id -Path $e.path -Name $e.name
                if ($null -ne $backup) {
                    $err = Restore-AkariInternalRegistryRecord -Record $backup -Confirm:$false
                } else {
                    if (-not $warned) {
                        $warned = $true
                        $m = Get-AkariText -Key 'log.msg.item.semBackup' -Arguments @($Nome)
                        $Mensagens.Add($m)
                        Write-AkariLog -Level INFO -Prefix 'reg' -Message $m
                    }
                    $padrao = $e.padrao
                    $err = $null
                    if ((Get-AkariInternalMember -Object $padrao -Name 'ausente') -eq $true) {
                        if (-not (Remove-AkariRegistryValue -Path $e.path -Name $e.name)) { $err = Get-AkariText -Key 'log.msg.reg.removido' -Arguments @($e.path, $e.name) }
                    } else {
                        $type = Get-AkariInternalMember -Object $padrao -Name 'type'
                        if (-not $type) { $type = $e.type }
                        $r = Set-AkariRegistryValue -Path $e.path -Name $e.name -Type $type -Value $padrao.value
                        if (-not $r.Ok) { $err = Get-AkariText -Key 'log.msg.reg.conferencia' -Arguments @($e.path, $e.name, (Format-AkariInternalRegistryDisplay -Value $padrao.value), (Format-AkariInternalRegistryDisplay -Value $r.Lido)) }
                    }
                }
                if ($err) { $result.Ok = $false; $result.Erro = $err; break }
            }
            if ((Get-AkariRuntime).DryRun) { $result.Simulado = $true }
        }
        'regfile' {
            if ($Action -eq 'Apply') {
                $path = Resolve-AkariAssetPath -RelativePath $Tweak.arquivo
                $imp = Invoke-AkariInternalRegImport -Path $path -Confirm:$false
                if ($imp.Simulado) { $result.Simulado = $true; break }
                if (-not $imp.Ok) { $result.Ok = $false; $result.Erro = $imp.Erro; break }
                $parsed = Get-AkariInternalRegFile -Path $path
                foreach ($e in @($parsed.Entradas)) {
                    if (-not (Test-AkariInternalEntryMatch -Entry $e)) {
                        $cur = Get-AkariRegistryValue -Path $e.path -Name $e.name
                        $shownValue = '-'
                        if (-not ((Get-AkariInternalMember -Object $e -Name 'remover') -eq $true)) { $shownValue = Format-AkariInternalRegistryDisplay -Value $e.value }
                        $result.Ok = $false
                        $result.Erro = Get-AkariText -Key 'log.msg.reg.conferencia' -Arguments @($e.path, $e.name, $shownValue, (Format-AkariInternalRegistryDisplay -Value $cur.Valor))
                        Write-AkariLog -Level ERRO -Prefix 'reg' -Message $result.Erro
                        break
                    }
                }
                if ($result.Ok) {
                    foreach ($k in @($parsed.ChavesRemovidas)) {
                        if (Test-AkariInternalKeyExist -Path $k) {
                            $result.Ok = $false
                            $result.Erro = Get-AkariText -Key 'log.msg.reg.conferencia' -Arguments @($k, '', '-', $k)
                            Write-AkariLog -Level ERRO -Prefix 'reg' -Message $result.Erro
                            break
                        }
                    }
                }
                break
            }
            $item = Get-AkariInternalBackupItem -TweakId $id
            $records = @()
            if ($null -ne $item) { $records = @(@(Get-AkariInternalMemberList -Object $item -Name 'registry') | Where-Object { $null -ne $_ }) }
            if ($records.Count -gt 0) {
                [array]::Reverse($records)
                foreach ($rec in $records) {
                    $err = Restore-AkariInternalRegistryRecord -Record $rec -Confirm:$false
                    if ($err) { $result.Ok = $false; $result.Erro = $err; break }
                }
                if ((Get-AkariRuntime).DryRun) { $result.Simulado = $true }
                break
            }
            $undoFile = Get-AkariInternalMember -Object $Tweak -Name 'desfazer'
            if ($undoFile) {
                $m = Get-AkariText -Key 'log.msg.item.semBackup' -Arguments @($Nome)
                $Mensagens.Add($m)
                Write-AkariLog -Level INFO -Prefix 'reg' -Message $m
                $imp = Invoke-AkariInternalRegImport -Path (Resolve-AkariAssetPath -RelativePath $undoFile) -Confirm:$false
                if ($imp.Simulado) { $result.Simulado = $true }
                elseif (-not $imp.Ok) { $result.Ok = $false; $result.Erro = $imp.Erro }
                break
            }
            $result.Ok = $false
            $result.Erro = Get-AkariText -Key 'log.msg.item.semPadrao'
        }
        'service' {
            $svcs = @($Tweak.servicos)
            if ($Action -eq 'Undo') { [array]::Reverse($svcs) }
            $existing = 0
            foreach ($s in $svcs) {
                if ($Action -eq 'Apply') {
                    $r = Set-AkariServiceStartup -Name $s.nome -Startup $s.startup -Stop:((Get-AkariInternalMember -Object $s -Name 'parar') -eq $true)
                } else {
                    $b = Get-AkariBackupServiceState -TweakId $id -Name $s.nome
                    if ($null -ne $b -and $b.existia) {
                        $r = Set-AkariServiceStartup -Name $s.nome -Startup $b.startup -StartIfWasRunning:([bool]$b.rodando)
                    } elseif ($null -ne $b) {
                        continue
                    } else {
                        $r = Set-AkariServiceStartup -Name $s.nome -Startup $s.padrao
                    }
                }
                if (-not $r.Existe) { continue }
                $existing++
                if ($r.Simulado) { $result.Simulado = $true }
                if (-not $r.Ok) { $result.Ok = $false; $result.Erro = Get-AkariText -Key 'log.msg.svc.alterado' -Arguments @($s.nome, $r.Depois, $s.startup); break }
            }
            if ($existing -eq 0 -and $result.Ok) { $result.Pulado = $true }
        }
        default {
            $rel = $null
            $useOpcao = $null
            if ($Action -eq 'Apply') {
                $rel = [string]$Tweak.aplicar
                $useOpcao = $Opcao
            } else {
                $opcoes = Get-AkariInternalMember -Object $Tweak -Name 'opcoes'
                $prev = $null
                if ($null -ne $opcoes) { $prev = Get-AkariBackupOption -TweakId $id }
                if ($prev -and @(@($opcoes) | Where-Object { $_.id -eq $prev }).Count -gt 0) {
                    $rel = [string]$Tweak.aplicar
                    $useOpcao = $prev
                } else {
                    $rel = [string](Get-AkariInternalMember -Object $Tweak -Name 'desfazer')
                }
            }
            $r = Invoke-AkariInternalScriptResult -Tweak $Tweak -Relative $rel -Opcao $useOpcao -Job $Job
            $result.Ok = $r.Ok
            $result.Reboot = $r.Reboot
            $result.Erro = $r.Erro
            $result.Simulado = $r.Simulado
            if ($r.Ok -and -not $r.Simulado -and (Get-AkariInternalMember -Object $Tweak -Name 'detect')) {
                $after = Get-AkariInternalTweakState -Tweak $Tweak
                $contrary = $false
                if ($Action -eq 'Apply') {
                    $contrary = ($after.Estado -eq 'nao-aplicado') -or ($useOpcao -and $after.OpcaoAtiva -and $after.OpcaoAtiva -ne $useOpcao)
                } elseif ($useOpcao) {
                    $contrary = ($after.OpcaoAtiva -and $after.OpcaoAtiva -ne $useOpcao)
                } else {
                    $contrary = ($after.Estado -eq 'aplicado')
                }
                if ($contrary) {
                    $result.Ok = $false
                    $result.Erro = Get-AkariText -Key 'log.msg.item.naoConfirmado'
                }
            }
        }
    }
    return $result
}

function Invoke-AkariTweak {
    <#
    .SYNOPSIS
        Applies or undoes one tweak: detect, record the previous state in the session, execute, verify.
    .DESCRIPTION
        Already applied (or option already active) -> 'pulado'. Undo of a tweak at the default or not
        reversible -> 'pulado'. Failure to save the backup -> 'erro' and nothing changes.
        -DryRun / -WhatIf -> every change is only logged with [simulacao] (Status 'simulado').
    .PARAMETER Tweak
        Tweak of the manifest.
    .PARAMETER Action
        Apply or Undo.
    .PARAMETER Session
        Backup session (New-AkariBackupSession).
    .PARAMETER Opcao
        Option id for tweaks with 'opcoes' (default: the first option).
    .PARAMETER Job
        Async job.
    .OUTPUTS
        ItemResult { Id; Nome; Prefixo; Acao; Status; RequerReinicio; Mensagens; Erro; Opcao; DuracaoMs }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][object]$Tweak,
        [Parameter(Mandatory)][ValidateSet('Apply', 'Undo')][string]$Action,
        [Parameter(Mandatory)][object]$Session,
        [string]$Opcao,
        [object]$Job
    )
    $ErrorActionPreference = 'Stop'
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $id = [string]$Tweak.id
    $nome = Get-AkariText -Key ([string]$Tweak.nome)
    $prefixo = Get-AkariInternalTweakPrefix -Tipo ([string]$Tweak.tipo)
    $acao = 'aplicar'
    if ($Action -eq 'Undo') { $acao = 'desfazer' }
    $mensagens = [System.Collections.Generic.List[string]]::new()
    $opcoes = Get-AkariInternalMember -Object $Tweak -Name 'opcoes'
    $opcaoUsada = $null
    if ($Action -eq 'Apply' -and $null -ne $opcoes) {
        $opcaoUsada = $Opcao
        if (-not $opcaoUsada -or @(@($opcoes) | Where-Object { $_.id -eq $opcaoUsada }).Count -eq 0) { $opcaoUsada = [string]@($opcoes)[0].id }
    }
    $data = @{ Id = $id; Nome = $nome; Prefixo = $prefixo; Acao = $acao; Status = 'ok'; RequerReinicio = $false; Mensagens = $mensagens; Erro = $null; Opcao = $opcaoUsada; DuracaoMs = 0 }

    try {
        do {
        if ($Action -eq 'Undo' -and -not $Tweak.reversivel) {
            $data.Status = 'pulado'
            $m = Get-AkariText -Key 'log.msg.item.semDesfazer' -Arguments @($nome)
            $mensagens.Add($m)
            Write-AkariLog -Level INFO -Prefix $prefixo -Message $m
            break
        }
        $state = Get-AkariInternalTweakState -Tweak $Tweak
        # A cleanup (no undo, no detect) is "aplicado" only because it ran once: it always runs again
        $repete = -not $Tweak.reversivel -and -not (Get-AkariInternalMember -Object $Tweak -Name 'detect')
        if ($Action -eq 'Apply' -and -not $repete -and $state.Estado -eq 'aplicado' -and ($null -eq $opcaoUsada -or $state.OpcaoAtiva -eq $opcaoUsada)) {
            $data.Status = 'pulado'
            $m = Get-AkariText -Key 'log.msg.item.pulado' -Arguments @($nome)
            $mensagens.Add($m)
            Write-AkariLog -Level INFO -Prefix $prefixo -Message $m
            break
        }
        if ($Action -eq 'Undo' -and $state.Estado -eq 'nao-aplicado') {
            $data.Status = 'pulado'
            $m = Get-AkariText -Key 'log.msg.item.padrao' -Arguments @($nome)
            $mensagens.Add($m)
            Write-AkariLog -Level INFO -Prefix $prefixo -Message $m
            break
        }
        $whatIf = -not $PSCmdlet.ShouldProcess($nome, $acao)
        try {
            Save-AkariInternalTweakBackup -Tweak $Tweak -Session $Session -State $state
        } catch {
            $data.Status = 'erro'
            $data.Erro = Get-AkariText -Key 'log.msg.backup.falhou' -Arguments @($_.Exception.Message)
            Write-AkariLog -Level ERRO -Prefix $prefixo -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($nome, $data.Erro))
            break
        }
        if ($whatIf) {
            $data.Status = 'simulado'
            break
        }
        $r = Invoke-AkariInternalTweakChange -Tweak $Tweak -Action $Action -Opcao $opcaoUsada -Job $Job -Mensagens $mensagens -Nome $nome
        if (-not $r.Ok) {
            $data.Status = 'erro'
            $data.Erro = $r.Erro
            Write-AkariLog -Level ERRO -Prefix $prefixo -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($nome, $r.Erro))
        } elseif ($r.Simulado -or (Get-AkariRuntime).DryRun) {
            $data.Status = 'simulado'
            Write-AkariLog -Level OK -Prefix $prefixo -Message $nome -Simulado
        } elseif ($r.Pulado) {
            $data.Status = 'pulado'
            $m = Get-AkariText -Key 'log.msg.item.padrao' -Arguments @($nome)
            $mensagens.Add($m)
            Write-AkariLog -Level INFO -Prefix $prefixo -Message $m
        } else {
            $data.Status = 'ok'
            $data.RequerReinicio = ([bool]$Tweak.reiniciar -or $r.Reboot)
            Write-AkariLog -Level OK -Prefix $prefixo -Message $nome
        }
        } while ($false)
    } catch {
        $data.Status = 'erro'
        $data.Erro = $_.Exception.Message
        Write-AkariLog -Level ERRO -Prefix $prefixo -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($nome, $data.Erro))
    } finally {
        $data.DuracaoMs = [int]$watch.ElapsedMilliseconds
    }
    return (ConvertTo-AkariInternalItemResult -Data $data)
}

function Get-AkariInternalBatchStatus {
    # Status rule of ARCHITECTURE 9.2 ('pulado' counts as success)
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Batch, [switch]$WhatIfMode)
    if ($Batch.Abortado) { return 'erro' }
    if ($Batch.Cancelado) { return 'cancelado' }
    if (((Get-AkariRuntime).DryRun -or $WhatIfMode) -and $Batch.Erro -eq 0 -and $Batch.Ok -eq 0) { return 'simulado' }
    if ($Batch.Simulado -gt 0 -and $Batch.Erro -eq 0 -and $Batch.Ok -eq 0) { return 'simulado' }
    if ($Batch.Erro -eq 0) { return 'sucesso' }
    if (($Batch.Ok + $Batch.Pulado) -eq 0) { return 'erro' }
    return 'parcial'
}

function Get-AkariInternalBatchKey {
    # Registry keys touched by the registry/regfile items (for the .reg export), without repeats
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Tweak)
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($t in $Tweak) {
        $paths = @()
        if ($t.tipo -eq 'registry') { $paths = @(@($t.registry) | ForEach-Object { [string]$_.path }) }
        elseif ($t.tipo -eq 'regfile') {
            try {
                $parsed = Get-AkariInternalRegFile -Path (Resolve-AkariAssetPath -RelativePath $t.arquivo)
                $paths = @($parsed.Chaves) + @($parsed.ChavesRemovidas)
            } catch {
                Write-Verbose ('regfile keys: ' + $_.Exception.Message)
            }
        }
        foreach ($p in $paths) { if ($seen.Add($p)) { $p } }
    }
}

function Invoke-AkariTweakBatch {
    <#
    .SYNOPSIS
        Applies or undoes a list of tweaks (restore point, backup, items in order, history).
    .DESCRIPTION
        ARCHITECTURE 9.3 and 22.5. Apply runs in manifest order, Undo in reverse order. Restore point:
        new point -> continue; no new point but older ones exist -> AVISO and continue; failed and no
        point at all -> abort. With -RequireNewRestorePoint, preset 'extremo' or any item of risk
        'alto' in Apply, a NEW point is mandatory (no new point = abort). Progress messages:
        { Etapa = ponto|backup|item|itemFeito|fim; Indice; Total; Id; Nome; Resultado }.
    .PARAMETER Tweak
        Tweaks of the manifest.
    .PARAMETER Action
        Apply or Undo.
    .PARAMETER Opcoes
        Hashtable tweak id -> option id.
    .PARAMETER CreateRestorePoint
        Create a restore point before changing anything.
    .PARAMETER RequireNewRestorePoint
        Abort unless a new restore point is created (implies -CreateRestorePoint).
    .PARAMETER Preset
        seguro, gamer or extremo.
    .PARAMETER Origem
        painel, tweaks, backup, gpu or diagnostico.
    .PARAMETER Job
        Async job (progress and cooperative cancellation between items).
    .OUTPUTS
        BatchResult (ARCHITECTURE 9.2).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Tweak,
        [Parameter(Mandatory)][ValidateSet('Apply', 'Undo')][string]$Action,
        [hashtable]$Opcoes = @{},
        [switch]$CreateRestorePoint,
        [switch]$RequireNewRestorePoint,
        [ValidateSet('seguro', 'gamer', 'extremo')][string]$Preset,
        [ValidateSet('painel', 'tweaks', 'backup', 'gpu', 'diagnostico')][string]$Origem,
        [object]$Job
    )
    $ErrorActionPreference = 'Stop'
    $acao = 'aplicar'
    if ($Action -eq 'Undo') { $acao = 'desfazer' }
    $presetValue = $null
    if ($Preset) { $presetValue = $Preset }
    $origemValue = $null
    if ($Origem) { $origemValue = $Origem }

    $items = @($Tweak | Where-Object { $null -ne $_ })
    $withOrder = @($items | Where-Object { $null -ne (Get-AkariInternalMember -Object $_ -Name 'Ordem') })
    if ($withOrder.Count -eq $items.Count -and $items.Count -gt 1) { $items = @($items | Sort-Object -Property Ordem) }
    if ($Action -eq 'Undo') { [array]::Reverse($items) }
    $total = $items.Count

    $batch = [pscustomobject]@{
        Acao = $acao; Preset = $presetValue; Origem = $origemValue; Total = $total; Ok = 0; Pulado = 0; Erro = 0; Simulado = 0
        RequerReinicio = 0; Cancelado = $false; Abortado = $false; MotivoAborto = $null; Status = 'sucesso'
        Itens = @(); SessaoBackup = $null; PontoRestauracao = $null; HistoricoId = $null
    }
    $results = [System.Collections.Generic.List[object]]::new()

    if ($Action -eq 'Apply') { Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.aplicando' -Count $total) }
    else { Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.desfazendo' -Count $total) }
    if ($presetValue) { Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.preset' -Arguments @((Get-AkariText -Key ('preset.' + $presetValue + '.nome')))) }

    $batchWhatIf = -not $PSCmdlet.ShouldProcess(('{0} ({1})' -f $acao, $total), $acao)
    $requireNew = [bool]$RequireNewRestorePoint
    if ($Action -eq 'Apply' -and ($presetValue -eq 'extremo' -or @($items | Where-Object { $_.risco -eq 'alto' }).Count -gt 0)) { $requireNew = $true }

    try {
        # 1. restore point
        if ($CreateRestorePoint -or $requireNew) {
            Send-AkariAsyncProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'ponto'; Indice = 0; Total = $total; Id = $null; Nome = $null; Resultado = $null })
            $descKey = 'backup.ponto.descricao.aplicar'
            if ($Action -eq 'Undo') { $descKey = 'backup.ponto.descricao.desfazer' }
            $point = New-AkariRestorePoint -Description (Get-AkariText -Key $descKey -Count $total)
            if ($point.Ok) {
                $batch.PontoRestauracao = [pscustomobject]@{ Sequencia = $point.Sequencia; Descricao = $point.Descricao }
            } elseif ($point.Simulado) {
                Write-Verbose 'restore point simulated'
            } elseif ($requireNew) {
                $batch.Abortado = $true
                $batch.MotivoAborto = Get-AkariText -Key 'log.msg.ponto.obrigatorio'
                Write-AkariLog -Level ERRO -Message $batch.MotivoAborto
            } elseif ($point.JaExistiam) {
                Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.ponto.existente')
            } else {
                $batch.Abortado = $true
                $motivo = $point.Erro
                if (-not $motivo) { $motivo = Get-AkariText -Key 'log.msg.ponto.politica' }
                $batch.MotivoAborto = Get-AkariText -Key 'log.msg.ponto.falhou' -Arguments @($motivo)
            }
        } else {
            Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.ponto.pulado')
        }

        if (-not $batch.Abortado) {
            # 2. backup session and .reg exports before any change
            Send-AkariAsyncProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'backup'; Indice = 0; Total = $total; Id = $null; Nome = $null; Resultado = $null })
            $tipoSessao = 'aplicacao'
            if ($Action -eq 'Undo') { $tipoSessao = 'desfazer' }
            $sessionArgs = @{ Tipo = $tipoSessao }
            if ($presetValue) { $sessionArgs.Preset = $presetValue }
            if ($origemValue) { $sessionArgs.Origem = $origemValue }
            $session = New-AkariBackupSession @sessionArgs -Confirm:$false
            if ($null -ne $batch.PontoRestauracao) { $session.PontoRestauracao = $batch.PontoRestauracao }
            if ([bool](Get-AkariSetting -Name 'backupRegistro')) {
                $exported = 0
                foreach ($k in @(Get-AkariInternalBatchKey -Tweak $items)) {
                    try {
                        if ($null -ne (Export-AkariRegistryKey -Session $session -Key $k -Confirm:$false)) { $exported++ }
                    } catch {
                        Write-AkariLog -Level AVISO -Prefix 'reg' -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($k, $_.Exception.Message))
                    }
                }
                if ($exported -gt 0) { Write-AkariLog -Level INFO -Prefix 'reg' -Message (Get-AkariText -Key 'log.msg.backup.salvando' -Count $exported -Arguments @($exported, $session.Id)) }
            }

            # 3. items
            for ($i = 0; $i -lt $total; $i++) {
                if (Test-AkariAsyncCancel -Job $Job) { $batch.Cancelado = $true; break }
                $t = $items[$i]
                $nome = Get-AkariText -Key ([string]$t.nome)
                Send-AkariAsyncProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'item'; Indice = $i + 1; Total = $total; Id = [string]$t.id; Nome = $nome; Resultado = $null })
                $opcao = $null
                if ($Opcoes.ContainsKey([string]$t.id)) { $opcao = [string]$Opcoes[[string]$t.id] }
                $r = Invoke-AkariTweak -Tweak $t -Action $Action -Session $session -Opcao $opcao -Job $Job
                $results.Add($r)
                switch ($r.Status) {
                    'ok' { $batch.Ok++; if ($r.RequerReinicio) { $batch.RequerReinicio++ } }
                    'pulado' { $batch.Pulado++ }
                    'erro' { $batch.Erro++ }
                    'simulado' { $batch.Simulado++ }
                }
                Send-AkariAsyncProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'itemFeito'; Indice = $i + 1; Total = $total; Id = [string]$t.id; Nome = $nome; Resultado = $r })
            }
            if ($batch.Cancelado) { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.cancelado' -Arguments @($results.Count, $total)) }

            # 4. session, history, summary
            $batch.Itens = $results.ToArray()
            $batch.Status = Get-AkariInternalBatchStatus -Batch $batch -WhatIfMode:$batchWhatIf
            $sessionId = Save-AkariBackupSession -Session $session -Confirm:$false
            $batch.SessaoBackup = $sessionId
            if ($sessionId) { Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.backup.salvo' -Arguments @($sessionId)) }
            if (($batch.Ok + $batch.Erro) -gt 0) {
                $hid = Add-AkariHistoryEntry -Entry $batch -Confirm:$false
                if ($hid) {
                    $batch.HistoricoId = $hid
                    if ($sessionId) { [void](Save-AkariBackupSession -Session $session -HistoryId $hid -Confirm:$false) }
                    Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.historico')
                }
            }
            $resumoKey = 'log.msg.resumo.aplicar'
            if ($Action -eq 'Undo') { $resumoKey = 'log.msg.resumo.desfazer' }
            $level = 'OK'
            if ($batch.Erro -gt 0) { $level = 'AVISO' }
            Write-AkariLog -Level $level -Message (Get-AkariText -Key $resumoKey -Arguments @($batch.Ok, $total, $batch.Erro, $batch.RequerReinicio))
        }
    } catch {
        $batch.Abortado = $true
        $batch.MotivoAborto = $_.Exception.Message
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
    $batch.Itens = $results.ToArray()
    $batch.Status = Get-AkariInternalBatchStatus -Batch $batch -WhatIfMode:$batchWhatIf
    Send-AkariAsyncProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'fim'; Indice = $results.Count; Total = $total; Id = $null; Nome = $null; Resultado = $null })
    return $batch
}

function Get-AkariUndoAllCandidate {
    <#
    .SYNOPSIS
        Tweaks for "Desfazer tudo": visible, reversible and applied/partial (or unknown with history 'aplicado').
    .PARAMETER Tweak
        Visible tweaks sent by the UI (ARCHITECTURE 22.4).
    .PARAMETER Job
        Async job (cancellation).
    .OUTPUTS
        Tweak objects in manifest order.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Tweak,
        [object]$Job
    )
    $ErrorActionPreference = 'Stop'
    $cands = @($Tweak | Where-Object { $null -ne $_ -and $_.reversivel -and ((Get-AkariInternalMember -Object $_ -Name 'Visivel') -ne $false) })
    $states = @{}
    foreach ($s in @(Get-AkariTweakState -Tweak $cands -Job $Job)) { $states[$s.Id] = $s }
    foreach ($t in $cands) {
        $s = $states[[string]$t.id]
        if ($null -eq $s) { continue }
        if ($s.Estado -eq 'aplicado' -or $s.Estado -eq 'parcial') { $t; continue }
        if ($s.Estado -eq 'desconhecido' -and (Get-AkariHistoryState -TweakId ([string]$t.id)) -eq 'aplicado') { $t }
    }
}

function Invoke-AkariScript {
    <#
    .SYNOPSIS
        Runs an item of scripts.json (Scripts page) and records it in the history ('script').
    .PARAMETER Script
        Item of the manifest (arquivo, argumentos, timeoutSeg, reiniciar...).
    .PARAMETER Job
        Async job.
    .OUTPUTS
        ItemResult (Acao 'script').
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][object]$Script,
        [object]$Job
    )
    $ErrorActionPreference = 'Stop'
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $arquivo = [string]$Script.arquivo
    $nomeKey = Get-AkariInternalMember -Object $Script -Name 'nome'
    $nome = [System.IO.Path]::GetFileName($arquivo)
    if ($nomeKey) { $nome = Get-AkariText -Key ([string]$nomeKey) }
    $prefixo = 'ps1'
    if ($arquivo -match '\.(bat|cmd)$') { $prefixo = 'bat' }
    $data = @{ Id = [string]$Script.id; Nome = $nome; Prefixo = $prefixo; Acao = 'script'; Status = 'ok'; RequerReinicio = $false; Mensagens = @(); Erro = $null; Opcao = $null; DuracaoMs = 0 }
    try {
        $path = Resolve-AkariAssetPath -RelativePath $arquivo
        $timeout = 300
        $t = Get-AkariInternalMember -Object $Script -Name 'timeoutSeg'
        if ($null -ne $t) { $timeout = [int]$t }
        $extra = @()
        $a = Get-AkariInternalMember -Object $Script -Name 'argumentos'
        if ($null -ne $a) { $extra = @(@($a) | ForEach-Object { [string]$_ }) }
        # Re-validated here: the arguments go to a command line (same rule as scripts.schema.json)
        foreach ($x in $extra) { if ($x -notmatch '^-?[A-Za-z0-9._:=]+$') { throw ("invalid argument '{0}'" -f $x) } }
        if (-not $PSCmdlet.ShouldProcess($nome, 'script')) {
            $data.Status = 'simulado'
        } else {
            if ($prefixo -eq 'bat') {
                $inner = '"' + $path + '"'
                if ($extra.Count -gt 0) { $inner += ' ' + ($extra -join ' ') }
                $r = Invoke-AkariProcess -FilePath (Get-AkariInternalCmdPath) -ArgumentList @('/d', '/c', ('"' + $inner + '"')) -TimeoutSeconds $timeout -Prefix 'bat' -Job $Job
            } else {
                $r = Invoke-AkariProcess -FilePath (Get-AkariInternalPowerShellPath) -ArgumentList (@('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $path) + $extra) -TimeoutSeconds $timeout -Prefix $prefixo -Job $Job
            }
            $label = [System.IO.Path]::GetFileName($path)
            if ($r.Simulado) {
                $data.Status = 'simulado'
            } elseif ($r.TimedOut) {
                $data.Status = 'erro'
                $data.Erro = Get-AkariText -Key 'log.msg.script.timeout' -Arguments @($label, $timeout)
            } elseif ($r.ExitCode -eq 0 -or $r.ExitCode -eq 3010) {
                $data.RequerReinicio = ([bool]$Script.reiniciar -or $r.ExitCode -eq 3010)
                Write-AkariLog -Level OK -Prefix $prefixo -Message $nome
            } else {
                $data.Status = 'erro'
                $data.Erro = Get-AkariText -Key 'log.msg.script.codigo' -Arguments @($label, $r.ExitCode)
            }
        }
    } catch {
        $data.Status = 'erro'
        $data.Erro = $_.Exception.Message
    }
    if ($data.Status -eq 'erro') { Write-AkariLog -Level ERRO -Prefix $prefixo -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($nome, $data.Erro)) }
    $data.DuracaoMs = [int]$watch.ElapsedMilliseconds
    $result = ConvertTo-AkariInternalItemResult -Data $data
    if ($result.Status -ne 'simulado') {
        $ok = 0
        $erro = 0
        $status = 'sucesso'
        if ($result.Status -eq 'ok') { $ok = 1 } else { $erro = 1; $status = 'erro' }
        $reboot = 0
        if ($result.RequerReinicio) { $reboot = 1 }
        $item = [ordered]@{ id = $result.Id; status = $result.Status; requerReinicio = $result.RequerReinicio }
        if ($result.Erro) { $item.mensagem = [string]$result.Erro }
        $entry = [pscustomobject]@{
            acao = 'script'; origem = 'scripts'; preset = $null; status = $status
            itens = @([pscustomobject]$item)
            resumo = [pscustomobject]@{ ok = $ok; pulado = 0; erro = $erro; requerReinicio = $reboot }
        }
        try { [void](Add-AkariHistoryEntry -Entry $entry -Confirm:$false) } catch { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
    }
    return $result
}
