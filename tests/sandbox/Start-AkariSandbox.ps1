#Requires -Version 5.1
<#
.SYNOPSIS
    Opens Windows Sandbox with this repository, to use the app or to apply and undo every preset.
.DESCRIPTION
    Runs on the PC and changes nothing in it: it writes a .wsb file and the results folder under
    TestResults\sandbox (ignored by git) and opens Windows Sandbox. The repository goes in as a
    read-only folder; only the results folder is writable from the Sandbox.
    It also copies the .NET runtime DLLs of this PC to TestResults\dotnet: the Sandbox image may
    lack one of them and then PowerShell does not start there (see Logon.cmd).
.PARAMETER Modo
    App: opens the Akari window. Presets: applies and undoes Seguro, Gamer, Extremo and the
    tweaks outside them, and writes resultado.md and resultado.json to TestResults\sandbox.
    Interface: applies the Seguro preset and undoes everything by clicking in the window, and
    writes interface.md and photos of the window there.
    All of them write logon.log there, with the start and the progress.
.PARAMETER NoStart
    Only writes the .wsb file and returns its path.
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tests\sandbox\Start-AkariSandbox.ps1 -Modo Presets
#>
[CmdletBinding(SupportsShouldProcess)]
[OutputType([string])]
param(
    [ValidateSet('App', 'Presets', 'Interface')]
    [string]$Modo = 'App',

    [switch]$NoStart
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$results = Join-Path $repo 'TestResults\sandbox'
$file = Join-Path $results ('Akari-{0}.wsb' -f $Modo)
if (-not $PSCmdlet.ShouldProcess($file, 'write and open')) { return }
[void][System.IO.Directory]::CreateDirectory($results)
$runtime = Join-Path $repo 'TestResults\dotnet'
[void][System.IO.Directory]::CreateDirectory($runtime)
Copy-Item -Path (Join-Path ([Environment]::SystemDirectory) '*_clr0400.dll') -Destination $runtime -Force

$escape = { param($Text) [System.Security.SecurityElement]::Escape($Text) }
$xml = @"
<Configuration>
  <VGpu>Enable</VGpu>
  <Networking>Enable</Networking>
  <MemoryInMB>4096</MemoryInMB>
  <MappedFolders>
    <MappedFolder>
      <HostFolder>$(& $escape $repo)</HostFolder>
      <SandboxFolder>C:\Akari\repo</SandboxFolder>
      <ReadOnly>true</ReadOnly>
    </MappedFolder>
    <MappedFolder>
      <HostFolder>$(& $escape $results)</HostFolder>
      <SandboxFolder>C:\Akari\resultados</SandboxFolder>
      <ReadOnly>false</ReadOnly>
    </MappedFolder>
  </MappedFolders>
  <LogonCommand>
    <Command>cmd.exe /c C:\Akari\repo\tests\sandbox\Logon.cmd $Modo</Command>
  </LogonCommand>
</Configuration>
"@
[System.IO.File]::WriteAllText($file, $xml, (New-Object System.Text.UTF8Encoding($false)))
if ($NoStart) { return $file }

$exe = Join-Path ([Environment]::SystemDirectory) 'WindowsSandbox.exe'
if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
    throw 'Windows Sandbox is not enabled. Turn on "Area Restrita do Windows" (Windows Sandbox) in the Windows optional features and restart the PC.'
}
# If PowerShell does not even start in there, the result of an older run must not pass for this one
foreach ($name in 'resultado.md', 'resultado.json', 'interface.md', 'akari.log', 'logon.log') { [System.IO.File]::Delete((Join-Path $results $name)) }
Start-Process -FilePath $exe -ArgumentList ('"{0}"' -f $file)
return $file
