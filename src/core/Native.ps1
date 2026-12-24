Set-StrictMode -Version Latest
# Akari Optimizer v5 - compiled C# helpers with a DLL cache, and Akari.BindableItem.
# Contract: docs/ARCHITECTURE.md sections 12.1, 13.1 and 22.1/22.3.
# This file only defines functions (it is also loaded by the async workers).

function Get-AkariInternalSha256 {
    # Lowercase hex SHA256 of a byte array
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $digest = $sha.ComputeHash($Bytes)
    } finally {
        $sha.Dispose()
    }
    return (-join ($digest | ForEach-Object { $_.ToString('x2') }))
}

function Test-AkariInternalAdminOnlyAcl {
    # True when no identity other than Administrators/SYSTEM can write, delete or change the folder
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][object]$Acl, [switch]$RequireAdminOwner)
    $trusted = @('S-1-5-32-544', 'S-1-5-18')
    if ($RequireAdminOwner) {
        $owner = $Acl.GetOwner([System.Security.Principal.SecurityIdentifier])
        if ($null -eq $owner -or $trusted -notcontains $owner.Value) { return $false }
    }
    $R = [System.Security.AccessControl.FileSystemRights]
    $write = [int]($R::WriteData -bor $R::AppendData -bor $R::WriteExtendedAttributes -bor $R::WriteAttributes -bor $R::Delete -bor $R::DeleteSubdirectoriesAndFiles -bor $R::ChangePermissions -bor $R::TakeOwnership)
    foreach ($rule in $Acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -ne [System.Security.AccessControl.AccessControlType]::Allow) { continue }
        if ($trusted -contains $rule.IdentityReference.Value) { continue }
        if (([int]$rule.FileSystemRights -band $write) -ne 0) { return $false }
    }
    return $true
}

function Get-AkariInternalAdminOnlySecurity {
    # Protected ACL: Administrators and SYSTEM full control (folder or file), owner Administrators
    [CmdletBinding()]
    param([switch]$File)
    $admins = [System.Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
    $system = [System.Security.Principal.SecurityIdentifier]::new('S-1-5-18')
    $full = [System.Security.AccessControl.FileSystemRights]::FullControl
    $allow = [System.Security.AccessControl.AccessControlType]::Allow
    if ($File) {
        $acl = [System.Security.AccessControl.FileSecurity]::new()
        $acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new($admins, $full, $allow))
        $acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new($system, $full, $allow))
    } else {
        $acl = [System.Security.AccessControl.DirectorySecurity]::new()
        $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
        $none = [System.Security.AccessControl.PropagationFlags]::None
        $acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new($admins, $full, $inherit, $none, $allow))
        $acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new($system, $full, $inherit, $none, $allow))
    }
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner($admins)
    return , $acl
}

function Test-AkariInternalTrustedCache {
    # Elevated process: the DLL cache is used only from a folder that a non-admin cannot change
    # (ARCHITECTURE 22.1, review of PR #6). Creates the folder with an admin-only ACL (recursive),
    # takes ownership when needed; any failure -> $false (the caller compiles in memory).
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    try {
        $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
        $parent = [System.IO.Path]::GetDirectoryName($full)
        foreach ($d in @($parent, $full)) {
            if ([System.IO.Directory]::Exists($d) -and (([System.IO.File]::GetAttributes($d) -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)) { return $false }
        }
        if (-not [System.IO.Directory]::Exists($parent)) { return $false }
        if (-not (Test-AkariInternalAdminOnlyAcl -Acl (Get-Acl -LiteralPath $parent) -RequireAdminOwner)) { return $false }
        if (-not [System.IO.Directory]::Exists($full)) { [void][System.IO.Directory]::CreateDirectory($full) }
        if (([System.IO.File]::GetAttributes($full) -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
        if (-not (Test-AkariInternalAdminOnlyAcl -Acl (Get-Acl -LiteralPath $full) -RequireAdminOwner)) {
            Set-Acl -LiteralPath $full -AclObject (Get-AkariInternalAdminOnlySecurity) -ErrorAction Stop
            foreach ($f in [System.IO.Directory]::GetFiles($full)) {
                Set-Acl -LiteralPath $f -AclObject (Get-AkariInternalAdminOnlySecurity -File) -ErrorAction Stop
            }
        }
        return (Test-AkariInternalAdminOnlyAcl -Acl (Get-Acl -LiteralPath $full) -RequireAdminOwner)
    } catch {
        Write-Verbose ('DLL cache not trusted: ' + $_.Exception.Message)
        return $false
    }
}

function Add-AkariType {
    <#
    .SYNOPSIS
        Compiles C# once and loads it from a DLL cache in the next sessions.
    .DESCRIPTION
        Returns the type when TypeName is already loaded. Hash = first 12 hex chars of
        SHA256(TypeDefinition|assemblies|PowerShell version|CLR version). DLL =
        <CacheRoot or Get-AkariPath Cache>\<Name>_<hash>.dll. The bytes are read once, checked
        against <Name>_<hash>.sha256 and loaded with Assembly.Load(byte[]) (no window between check
        and load). Elevated: the cache is used only from a trusted folder (not a reparse point,
        owned by Administrators/SYSTEM, admin-only ACL); never with a DataRoot override. Otherwise,
        or on any problem, compiles in memory. Older DLLs of the same Name are deleted.
    .PARAMETER Name
        Cache file prefix (letters and digits).
    .PARAMETER TypeDefinition
        C# source.
    .PARAMETER TypeName
        Full name of a type defined by the source.
    .PARAMETER ReferencedAssemblies
        Extra assemblies for the compiler.
    .PARAMETER CacheRoot
        Cache folder chosen by the caller (tests); default Get-AkariPath Cache.
    .OUTPUTS
        [type]
    #>
    [CmdletBinding()]
    [OutputType([type])]
    param(
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z][A-Za-z0-9]*$')][string]$Name,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$TypeDefinition,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$TypeName,
        [string[]]$ReferencedAssemblies = @(),
        [string]$CacheRoot
    )
    $ErrorActionPreference = 'Stop'
    $existing = $TypeName -as [type]
    if ($null -ne $existing) { return $existing }

    $refs = @($ReferencedAssemblies | Where-Object { $_ } | Sort-Object)
    $material = '{0}|{1}|{2}|{3}' -f $TypeDefinition, ($refs -join ';'), $PSVersionTable.PSVersion, [Environment]::Version
    $hash = (Get-AkariInternalSha256 -Bytes ([System.Text.Encoding]::UTF8.GetBytes($material))).Substring(0, 12)

    $addArgs = @{ TypeDefinition = $TypeDefinition; Language = 'CSharp' }
    if ($refs.Count -gt 0) { $addArgs.ReferencedAssemblies = $refs }

    $dir = $CacheRoot
    if (-not $dir) {
        $admin = Test-AkariAdmin
        try {
            $dir = Get-AkariPath -Name Cache
        } catch {
            $dir = $null
            if (-not $admin) { $dir = Join-Path $env:LOCALAPPDATA 'Akari\cache' }
        }
        if ($dir -and $admin -and -not (Test-AkariInternalTrustedCache -Path $dir)) { $dir = $null }
    }

    if ($dir) {
        try {
            if (-not [System.IO.Directory]::Exists($dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
            $dll = Join-Path $dir ('{0}_{1}.dll' -f $Name, $hash)
            $sidecar = Join-Path $dir ('{0}_{1}.sha256' -f $Name, $hash)
            $bytes = $null
            if ([System.IO.File]::Exists($dll)) {
                $cached = [System.IO.File]::ReadAllBytes($dll)
                $expected = $null
                if ([System.IO.File]::Exists($sidecar)) { $expected = ([System.IO.File]::ReadAllText($sidecar)).Trim().ToLowerInvariant() }
                if ($expected -and ($expected -eq (Get-AkariInternalSha256 -Bytes $cached))) { $bytes = $cached }
                else { $dir = $null }
            } else {
                $tmp = Join-Path $dir ('{0}_{1}.{2}.tmp' -f $Name, $hash, [guid]::NewGuid().ToString('N'))
                Add-Type @addArgs -OutputAssembly $tmp -OutputType Library
                $bytes = [System.IO.File]::ReadAllBytes($tmp)
                [System.IO.File]::Delete($tmp)
                [System.IO.File]::WriteAllBytes($dll, $bytes)
                [System.IO.File]::WriteAllText($sidecar, (Get-AkariInternalSha256 -Bytes $bytes), [System.Text.UTF8Encoding]::new($false))
                foreach ($old in @(Get-ChildItem -LiteralPath $dir -File -Filter ($Name + '_*') -ErrorAction SilentlyContinue)) {
                    if ($old.Name -notlike ('{0}_{1}.*' -f $Name, $hash) -and $old.Name -match ('^' + $Name + '_[0-9a-f]{12}\.(dll|sha256)$')) {
                        try { $old.Delete() } catch { Write-Verbose ('old cache file in use: ' + $old.FullName) }
                    }
                }
            }
            if ($null -ne $bytes) {
                $asm = [System.Reflection.Assembly]::Load($bytes)
                $t = $asm.GetType($TypeName)
                if ($null -ne $t) { return $t }
            }
        } catch {
            Write-Verbose ('Add-AkariType cache not usable, compiling in memory: ' + $_.Exception.Message)
        }
    }
    if ($null -eq ($TypeName -as [type])) { Add-Type @addArgs }
    $loaded = $TypeName -as [type]
    if ($null -eq $loaded) { throw ("Type '{0}' was not produced by the source of '{1}'." -f $TypeName, $Name) }
    return $loaded
}

function Get-AkariInternalBindableItemSource {
    # C# source of Akari.BindableItem (ARCHITECTURE 12.1)
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Management.Automation;

namespace Akari
{
    public sealed class BindableItem : INotifyPropertyChanged
    {
        private readonly Dictionary<string, object> values = new Dictionary<string, object>(StringComparer.Ordinal);
        private readonly List<string> order = new List<string>();

        public event PropertyChangedEventHandler PropertyChanged;

        public object this[string name]
        {
            get
            {
                object v;
                if (name != null && values.TryGetValue(name, out v)) { return v; }
                return null;
            }
            set { Set(name, value); }
        }

        public void Set(string name, object value)
        {
            if (name == null) { throw new ArgumentNullException("name"); }
            value = Unwrap(value);
            object old;
            bool exists = values.TryGetValue(name, out old);
            if (object.Equals(old, value))
            {
                if (!exists) { values[name] = value; order.Add(name); }
                return;
            }
            if (!exists) { order.Add(name); }
            values[name] = value;
            PropertyChangedEventHandler handler = PropertyChanged;
            if (handler != null)
            {
                handler(this, new PropertyChangedEventArgs("Item[]"));
                handler(this, new PropertyChangedEventArgs(name));
            }
        }

        public bool Has(string name)
        {
            return name != null && values.ContainsKey(name);
        }

        public string[] Names
        {
            get { return order.ToArray(); }
        }

        private static object Unwrap(object value)
        {
            PSObject pso = value as PSObject;
            if (pso == null) { return value; }
            object inner = pso.BaseObject;
            if (inner is PSCustomObject) { return value; }
            return inner;
        }
    }
}
'@
}

function Initialize-AkariNativeType {
    <#
    .SYNOPSIS
        Compiles or loads from the cache the Akari.BindableItem type.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    [void](Add-AkariType -Name 'BindableItem' -TypeDefinition (Get-AkariInternalBindableItemSource) -TypeName 'Akari.BindableItem')
}

function Get-AkariInternalShellFileOperationSource {
    # C# source of Akari.ShellFileOperation: SHFileOperationW with FO_DELETE to the Recycle Bin
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return @'
using System;
using System.Runtime.InteropServices;

namespace Akari
{
    public static class ShellFileOperation
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct SHFILEOPSTRUCT
        {
            public IntPtr hwnd;
            public uint wFunc;
            public string pFrom;
            public string pTo;
            public ushort fFlags;
            [MarshalAs(UnmanagedType.Bool)] public bool fAnyOperationsAborted;
            public IntPtr hNameMappings;
            public string lpszProgressTitle;
        }

        [DllImport("shell32.dll", EntryPoint = "SHFileOperationW", CharSet = CharSet.Unicode)]
        private static extern int SHFileOperation(ref SHFILEOPSTRUCT op);

        public const uint FO_DELETE = 0x0003;
        public const ushort FOF_SILENT = 0x0004;
        public const ushort FOF_NOCONFIRMATION = 0x0010;
        public const ushort FOF_ALLOWUNDO = 0x0040;
        public const ushort FOF_WANTNUKEWARNING = 0x4000;
        public const ushort RecycleFlags = FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_WANTNUKEWARNING | FOF_SILENT;

        // pFrom must end with a double NUL: the path itself, one NUL added here and the
        // terminator added by the marshaler.
        public static int Recycle(string path, out bool aborted)
        {
            if (string.IsNullOrEmpty(path)) { throw new ArgumentNullException("path"); }
            SHFILEOPSTRUCT op = new SHFILEOPSTRUCT();
            op.hwnd = IntPtr.Zero;
            op.wFunc = FO_DELETE;
            op.pFrom = path + "\0\0";
            op.pTo = null;
            op.fFlags = RecycleFlags;
            int result = SHFileOperation(ref op);
            aborted = op.fAnyOperationsAborted;
            return result;
        }
    }
}
'@
}

function Invoke-AkariInternalShellRecycle {
    # Calls Akari.ShellFileOperation.Recycle; returns { Codigo; Abortado }
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $type = Add-AkariType -Name 'AkariShellFileOperation' -TypeDefinition (Get-AkariInternalShellFileOperationSource) -TypeName 'Akari.ShellFileOperation'
    $aborted = $false
    $code = [int]$type::Recycle($Path, [ref]$aborted)
    return [pscustomobject]@{ Codigo = $code; Abortado = [bool]$aborted }
}

function Move-AkariItemToRecycleBin {
    <#
    .SYNOPSIS
        Moves a file or folder to the Windows Recycle Bin (SHFileOperation, FO_DELETE).
    .DESCRIPTION
        Flags FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_WANTNUKEWARNING | FOF_SILENT: no
        confirmation for a normal move, but when the item cannot go to the Recycle Bin (too
        big, drive without one) Windows asks before deleting it for good; cancelling there
        deletes nothing (Status 'cancelado'). Only absolute paths of an existing item, without
        wildcards and not a drive root. -DryRun / -WhatIf -> 'simulado' (nothing is logged here:
        the caller logs its own line).
    .PARAMETER Path
        File or folder.
    .OUTPUTS
        [pscustomobject] { Status (ok, cancelado, simulado, erro); Codigo; Erro }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path)
    $ErrorActionPreference = 'Stop'
    $res = [pscustomobject]@{ Status = 'erro'; Codigo = $null; Erro = $null }
    if ($Path.IndexOfAny([char[]]@('*', '?', [char]0)) -ge 0 -or -not [System.IO.Path]::IsPathRooted($Path)) {
        $res.Erro = 'Invalid path: ' + $Path
        return $res
    }
    try { $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\') } catch { $res.Erro = $_.Exception.Message; return $res }
    $root = ([string][System.IO.Path]::GetPathRoot($full)).TrimEnd('\')
    if (-not $full -or [string]::Equals($full, $root, [System.StringComparison]::OrdinalIgnoreCase)) {
        $res.Erro = 'Refusing a drive root: ' + $Path
        return $res
    }
    if (-not ([System.IO.Directory]::Exists($full) -or [System.IO.File]::Exists($full))) {
        $res.Erro = 'Not found: ' + $full
        return $res
    }
    $action = 'Move to the Recycle Bin'
    if (-not ((Test-AkariShouldChange -Target $full -Action $action) -and $PSCmdlet.ShouldProcess($full, $action))) {
        $res.Status = 'simulado'
        return $res
    }
    try {
        $r = Invoke-AkariInternalShellRecycle -Path $full
    } catch {
        $res.Erro = $_.Exception.Message
        return $res
    }
    $res.Codigo = [int]$r.Codigo
    if ([bool]$r.Abortado -or [int]$r.Codigo -eq 1223) {
        $res.Status = 'cancelado'
    } elseif ([int]$r.Codigo -ne 0) {
        $res.Erro = 'SHFileOperation 0x{0:X}' -f [int]$r.Codigo
    } elseif ([System.IO.Directory]::Exists($full) -or [System.IO.File]::Exists($full)) {
        $res.Erro = 'Still exists: ' + $full
    } else {
        $res.Status = 'ok'
    }
    return $res
}

function ConvertTo-AkariBindableItem {
    <#
    .SYNOPSIS
        Creates an Akari.BindableItem (raw .NET object, no PSObject) from a hashtable.
    .DESCRIPTION
        Renamed from New-AkariBindableItem (ARCHITECTURE 22.3). Loads the type when needed.
    .PARAMETER Property
        Initial values (name -> value).
    .OUTPUTS
        [Akari.BindableItem]
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param([System.Collections.IDictionary]$Property = @{})
    $ErrorActionPreference = 'Stop'
    if ($null -eq ('Akari.BindableItem' -as [type])) { Initialize-AkariNativeType }
    $item = New-Object -TypeName 'Akari.BindableItem'
    $item = $item.psobject.BaseObject
    foreach ($k in @($Property.Keys)) { $item.Set([string]$k, $Property[$k]) }
    return $item
}
