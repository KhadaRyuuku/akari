#Requires -Version 5.1
<#
.SYNOPSIS
    Akari Optimizer v5 - entry point (owner: UI-Shell).

.DESCRIPTION
    Load order and life cycle of docs/ARCHITECTURE.md section 3, with the errata of
    section 22 (assemblies first, explicit file list, absolute powershell.exe path,
    quoted arguments on relaunch, mutex only after the admin check).

.PARAMETER NoElevate
    Do not elevate (development/QA, section 19).

.PARAMETER DryRun
    Simulation mode: nothing changes in Windows (section 19).

.PARAMETER Language
    Forces the interface language of this session (not saved).

.PARAMETER DataRoot
    Overrides the data folder (same as $env:AKARI_DATA_ROOT).

.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File .\src\main.ps1 -NoElevate -DryRun
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = '$UI and $AkariSync live in the script scope and are read by the UI functions (dynamic scope)')]
[CmdletBinding()]
param(
    [switch]$NoElevate,

    [switch]$DryRun,

    [ValidateSet('pt-BR', 'en')]
    [string]$Language,

    [string]$DataRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ---- Step 0a: modules only from Windows and Program Files. The default list starts in Documents, a
# folder that any program of the user can write to, and this process runs as administrator.
$env:PSModulePath = [System.IO.Path]::Combine($PSHOME, 'Modules') + ';' + [System.IO.Path]::Combine([Environment]::GetFolderPath('ProgramFiles'), 'WindowsPowerShell\Modules')

function ConvertTo-AkariQuotedArgument {
    <#
    .SYNOPSIS
        Quotes one command line argument (CommandLineToArgvW rules): wrapped in double
        quotes, inner quotes escaped and backslashes before them doubled.
    .PARAMETER Value
        Argument.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Value
    )
    $escaped = [regex]::Replace($Value, '(\\*)"', { param($m) ($m.Groups[1].Value * 2) + '\"' })
    $escaped = [regex]::Replace($escaped, '(\\+)$', { param($m) $m.Groups[1].Value * 2 })
    return '"' + $escaped + '"'
}

function Get-AkariLaunchArgument {
    <#
    .SYNOPSIS
        Command line to relaunch this script (64-bit, STA or elevated) with the same
        parameters, every argument quoted.
    .PARAMETER ScriptPath
        This script.
    .PARAMETER Bound
        $PSBoundParameters of the script.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$ScriptPath,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Bound
    )
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($a in @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', $ScriptPath)) { $list.Add($a) }
    if ($Bound.ContainsKey('NoElevate') -and [bool]$Bound['NoElevate']) { $list.Add('-NoElevate') }
    if ($Bound.ContainsKey('DryRun') -and [bool]$Bound['DryRun']) { $list.Add('-DryRun') }
    if ($Bound.ContainsKey('Language') -and $Bound['Language']) { $list.Add('-Language'); $list.Add([string]$Bound['Language']) }
    if ($Bound.ContainsKey('DataRoot') -and $Bound['DataRoot']) { $list.Add('-DataRoot'); $list.Add([string]$Bound['DataRoot']) }
    return (($list | ForEach-Object { ConvertTo-AkariQuotedArgument -Value $_ }) -join ' ')
}

function Test-AkariProcessAdmin {
    <#
    .SYNOPSIS
        $true when this process runs elevated (checked before src/core is loaded).
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Show-AkariFatalMessage {
    <#
    .SYNOPSIS
        MessageBox with a fixed ASCII English text (errors before the i18n is loaded, 22.2).
    .PARAMETER Text
        Message.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Text
    )
    [void][System.Windows.MessageBox]::Show($Text, 'Akari Optimizer', [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error)
}

function Test-AkariUnsafeFolder {
    <#
    .SYNOPSIS
        $true when Users, Authenticated Users or Everyone may change the folder (write,
        append, delete, change permissions, take ownership or generic write/all).
    .DESCRIPTION
        An elevated process must not dot-source code from such a folder: any user could
        replace it. Deny entries are not subtracted (conservative).
    .PARAMETER Path
        Folder to check.
    .PARAMETER Acl
        Security descriptor to check instead of Get-Acl -Path (tests).
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [System.Security.AccessControl.FileSystemSecurity]$Acl
    )
    if ($null -eq $Acl) { $Acl = Get-Acl -LiteralPath $Path }
    $unsafe = @('S-1-5-32-545', 'S-1-5-11', 'S-1-1-0')
    $write = [int]([System.Security.AccessControl.FileSystemRights]'WriteData, AppendData, WriteExtendedAttributes, WriteAttributes, DeleteSubdirectoriesAndFiles, Delete, ChangePermissions, TakeOwnership')
    $generic = 0x40000000 -bor 0x10000000
    foreach ($rule in $Acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -ne [System.Security.AccessControl.AccessControlType]::Allow) { continue }
        if ($unsafe -notcontains $rule.IdentityReference.Value) { continue }
        $rights = [int]$rule.FileSystemRights
        if (($rights -band $write) -ne 0 -or ($rights -band $generic) -ne 0) { return $true }
    }
    return $false
}

# ---- Step 0 (22.2): WPF assemblies before any MessageBox (Forms only for file dialogs and Screen)
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Windows.Forms

$scriptPath = $PSCommandPath
$srcRoot = $PSScriptRoot
$appRoot = Split-Path -Parent $srcRoot
$powershellExe = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$launchArguments = Get-AkariLaunchArgument -ScriptPath $scriptPath -Bound $PSBoundParameters

# ---- Step 1: Windows PowerShell 5.1 only
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    Show-AkariFatalMessage -Text 'Akari Optimizer needs Windows PowerShell 5.1 (powershell.exe), not PowerShell 7.'
    exit 1
}

# ---- Step 2: 64-bit process (avoids the WOW64 redirection of HKLM\SOFTWARE)
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $native = Join-Path ([Environment]::GetFolderPath('Windows')) 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
    $child = Start-Process -FilePath $native -ArgumentList $launchArguments -PassThru -Wait -NoNewWindow
    exit $child.ExitCode
}

# ---- Step 3: STA thread (WPF)
if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA) {
    $child = Start-Process -FilePath $powershellExe -ArgumentList $launchArguments -PassThru -Wait -NoNewWindow
    exit $child.ExitCode
}

# ---- Step 4: elevation (no mutex is held here, 22.2)
$isAdmin = Test-AkariProcessAdmin
$elevationFailed = $false
if (-not $isAdmin -and -not $NoElevate) {
    try {
        Start-Process -FilePath $powershellExe -Verb RunAs -WindowStyle Hidden -ArgumentList $launchArguments | Out-Null
        exit 0
    } catch {
        $elevationFailed = $true
    }
}

# ---- Step 4b (22.1): elevated production run only from a folder other users cannot change
$production = $isAdmin -and -not $DryRun -and -not $NoElevate
$ignoredDataRoot = $null
if ($production) {
    if (Test-AkariUnsafeFolder -Path $appRoot) {
        Show-AkariFatalMessage -Text ('Akari Optimizer will not run as administrator from "{0}": other users can change files in this folder. Install it with the official command: irm https://github.com/KhadaRyuuku/akari/releases/latest/download/bootstrap.ps1 | iex' -f $appRoot)
        exit 6
    }
    if ($DataRoot) {
        $ignoredDataRoot = $DataRoot
        $DataRoot = ''
    }
}

# ---- Step 5: single instance, only after the admin check (or -NoElevate)
$mutex = $null
if (-not $elevationFailed) {
    $acquired = $false
    try {
        $mutex = New-Object System.Threading.Mutex($false, 'Global\AKARI_V5')
        try { $acquired = $mutex.WaitOne(0) }
        catch [System.Threading.AbandonedMutexException] { $acquired = $true }
    } catch [System.UnauthorizedAccessException] {
        $acquired = $false
    }
    if (-not $acquired) {
        Show-AkariFatalMessage -Text 'Akari Optimizer is already open in another window.'
        exit 3
    }
}

# ---- Steps 7-13 under one guard: a failure shows a fixed ASCII message, releases the mutex, exit 5
try {
    # ---- Step 7: src/core in the fixed order of section 1 (explicit list, 22.1)
    $coreModules = @('Native', 'Settings', 'Log', 'I18n', 'Manifest', 'Backup', 'Engine', 'Async', 'Net', 'Stats', 'Winget', 'Nvidia', 'Diagnostico', 'Backdrop')
    $workerModules = New-Object System.Collections.Generic.List[string]
    foreach ($module in $coreModules) {
        $file = Join-Path $srcRoot ('core\{0}.ps1' -f $module)
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw ('src\core\{0}.ps1 was not found' -f $module) }
        . $file
        if ($module -ne 'Backdrop') { $workerModules.Add($file) }
    }
    $themePath = Join-Path $srcRoot 'ui\Theme.xaml'

    if ($elevationFailed) {
        # AdminRequired path: only what the window needs; nothing is written to ProgramData
        $pathArguments = @{ AppRoot = $appRoot; NoCreate = $true }
        if ($DataRoot) { $pathArguments.DataRoot = $DataRoot }
        Initialize-AkariPath @pathArguments
        Initialize-AkariRuntime -NoElevate
        $uiLanguage = 'pt-BR'
        if ($Language) { $uiLanguage = $Language }
        Initialize-AkariI18n -Language $uiLanguage
        $app = [System.Windows.Application]::Current
        if ($null -eq $app) { $app = [System.Windows.Application]::new() }
        $app.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown
        $app.Resources.MergedDictionaries.Add([System.Windows.Markup.XamlReader]::Parse([System.IO.File]::ReadAllText($themePath, [System.Text.Encoding]::UTF8)))
        $app.Resources.MergedDictionaries.Add((Get-AkariI18nDictionary).psobject.BaseObject)
        $UI = @{}
        . (Join-Path $srcRoot 'ui\Shell.ps1')
        . (Join-Path $srcRoot 'ui\dialogs\Dialogs.ps1')
        while ($true) {
            if ((Show-AkariAdminRequired) -ne 'retry') { exit 1 }
            try {
                Start-Process -FilePath $powershellExe -Verb RunAs -WindowStyle Hidden -ArgumentList $launchArguments | Out-Null
                exit 0
            } catch {
                $null = $_
            }
        }
    }

    $pathArguments = @{ AppRoot = $appRoot }
    if ($DataRoot) { $pathArguments.DataRoot = $DataRoot }
    Initialize-AkariPath @pathArguments
    Initialize-AkariRuntime -DryRun:$DryRun -NoElevate:$NoElevate
    Initialize-AkariLog
    $settings = Get-AkariSetting
    $uiLanguage = [string]$settings.idioma
    if ($Language) { $uiLanguage = $Language }
    if (@('pt-BR', 'en') -notcontains $uiLanguage) { $uiLanguage = 'pt-BR' }
    Initialize-AkariI18n -Language $uiLanguage
    Initialize-AkariNativeType

    $appInfo = Get-AkariAppInfo
    Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.inicio' -Arguments @($appInfo.Versao, $PSVersionTable.PSVersion.ToString(), [Environment]::OSVersion.Version.ToString()))
    if ((Get-AkariRuntime).Admin) { Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.admin') }
    else { Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.semAdmin') }
    if ($DryRun) { Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.simulacao') }
    if ($ignoredDataRoot) { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.dataRootIgnorado' -Arguments @($ignoredDataRoot)) }

    # ---- Step 8: Application, theme (index 0) and strings (index 1)
    $app = [System.Windows.Application]::Current
    if ($null -eq $app) { $app = [System.Windows.Application]::new() }
    $app.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown
    $theme = [System.Windows.Markup.XamlReader]::Parse([System.IO.File]::ReadAllText($themePath, [System.Text.Encoding]::UTF8))
    $app.Resources.MergedDictionaries.Clear()
    $app.Resources.MergedDictionaries.Add($theme)
    $app.Resources.MergedDictionaries.Add((Get-AkariI18nDictionary).psobject.BaseObject)
    $app.Add_DispatcherUnhandledException({
            param($s, $e)
            [void]$s
            Show-AkariUnexpectedError -Exception $e.Exception
            $e.Handled = $true
        })

    # ---- Step 9: UI (explicit list, 22.1). $UI is created here, before the UI files.
    $UI = @{}
    foreach ($file in @('ui\Shell.ps1', 'ui\dialogs\Dialogs.ps1', 'ui\Flows.ps1')) {
        . (Join-Path $srcRoot $file)
    }
    foreach ($page in @('Painel', 'Diagnostico', 'Tweaks', 'Apps', 'Gpu', 'Scripts', 'Backup', 'Log', 'Config')) {
        $file = Join-Path $srcRoot ('ui\pages\{0}.ps1' -f $page)
        if (Test-Path -LiteralPath $file -PathType Leaf) { . $file }
        else { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @(('src\ui\pages\{0}.ps1 not found' -f $page))) }
    }
    (Get-AkariShellState).Mutex = $mutex

    # ---- Step 10: worker pool and the queue pump
    $AkariSync = Initialize-AkariAsync -ModulePath $workerModules.ToArray() -AppRoot (Get-AkariPath -Name AppRoot) -DataRoot (Get-AkariPath -Name DataRoot) -Language $uiLanguage

    # ---- Steps 11-12: main window, Painel, startup and update-check jobs
    $window = Initialize-AkariMainWindow
    $app.MainWindow = $window
    Invoke-AkariStartup

    # ---- Step 13: message loop (the window must be visible in < 2 s: no CIM/winget before this)
    [void]$app.Run($window)
} catch {
    $detail = $_.Exception.Message
    try { Write-AkariLog -Level ERRO -Message $detail } catch { $null = $_ }
    Show-AkariFatalMessage -Text ('Akari Optimizer could not start and will close. Details: ' + $detail)
    if ($null -ne $mutex) {
        try { $mutex.ReleaseMutex() } catch { $null = $_ }
        $mutex.Dispose()
    }
    exit 5
}
# A check stuck in a driver leaves a thread behind: ending the process here never waits for it. Only a
# process opened just for the app ends this way (stage 2 of bootstrap.ps1 or -File), not a console.
if (@([Environment]::GetCommandLineArgs() | Where-Object { $_ -in '-File', '-EncodedCommand' }).Count -gt 0) { [Environment]::Exit(0) }
exit 0
