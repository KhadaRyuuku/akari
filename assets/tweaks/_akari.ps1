#Requires -Version 5.1
# Akari Optimizer v5 - shared helpers for assets/tweaks/*.ps1.
# Dot-source only: . (Join-Path $PSScriptRoot '_akari.ps1')
# Never referenced by the manifest. Defines functions only; nothing runs here.
# Registry reads use the .NET API in the 64-bit view (no WOW64 redirection).

function Get-AkariRegValue {
    <#
    .SYNOPSIS
        Reads a registry value (64-bit view). Returns $null when the key or the value does not exist.
    .PARAMETER Path
        HKLM:\... or HKCU:\...
    .PARAMETER Name
        Value name.
    .OUTPUTS
        The raw value or $null.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('^HK(LM|CU):\\')][string]$Path,
        [Parameter(Mandatory)][string]$Name
    )
    $hive = [Microsoft.Win32.RegistryHive]::LocalMachine
    if ($Path -like 'HKCU:*') { $hive = [Microsoft.Win32.RegistryHive]::CurrentUser }
    $sub = $Path -replace '^HK(LM|CU):\\', ''
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, [Microsoft.Win32.RegistryView]::Registry64)
    try {
        $key = $base.OpenSubKey($sub)
        if ($null -eq $key) { return $null }
        try {
            return $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        } finally { $key.Close() }
    } finally { $base.Close() }
}

function Get-AkariRegSubKeyName {
    <#
    .SYNOPSIS
        Lists the sub key names of a registry key (64-bit view). Empty when the key does not exist.
    .PARAMETER Path
        HKLM:\... or HKCU:\...
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidatePattern('^HK(LM|CU):\\')][string]$Path)
    $hive = [Microsoft.Win32.RegistryHive]::LocalMachine
    if ($Path -like 'HKCU:*') { $hive = [Microsoft.Win32.RegistryHive]::CurrentUser }
    $sub = $Path -replace '^HK(LM|CU):\\', ''
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, [Microsoft.Win32.RegistryView]::Registry64)
    try {
        $key = $base.OpenSubKey($sub)
        if ($null -eq $key) { return }
        try { $key.GetSubKeyNames() } finally { $key.Close() }
    } finally { $base.Close() }
}

function Get-AkariStatePath {
    <#
    .SYNOPSIS
        Path of the state file a tweak keeps between apply and undo: %ProgramData%\Akari\estado\<id>.json.
    .PARAMETER Id
        Tweak id.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidatePattern('^[a-z0-9-]+$')][string]$Id)
    Join-Path (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Akari\estado') ($Id + '.json')
}

function Read-AkariState {
    <#
    .SYNOPSIS
        Reads the state file of a tweak. Returns $null when it is missing or unreadable.
    .PARAMETER Id
        Tweak id.
    .OUTPUTS
        System.Object
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Id)
    $p = Get-AkariStatePath -Id $Id
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    try {
        return ([System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
    } catch {
        return $null
    }
}

function Save-AkariState {
    <#
    .SYNOPSIS
        Writes the state file of a tweak (UTF-8 without BOM).
    .PARAMETER Id
        Tweak id.
    .PARAMETER InputObject
        Data to keep (plain objects only).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][AllowEmptyCollection()][object]$InputObject
    )
    $p = Get-AkariStatePath -Id $Id
    $dir = Split-Path -Parent $p
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $json = ConvertTo-Json -InputObject $InputObject -Depth 6
    [System.IO.File]::WriteAllText($p, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Clear-AkariState {
    <#
    .SYNOPSIS
        Deletes the state file of a tweak (after a successful undo).
    .PARAMETER Id
        Tweak id.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Id)
    $p = Get-AkariStatePath -Id $Id
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
}

function Get-AkariSystemExe {
    <#
    .SYNOPSIS
        Absolute path of a Windows executable in System32.
    .PARAMETER Name
        File name, e.g. powercfg.exe.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9._-]+\.exe$')][string]$Name)
    Join-Path ([Environment]::SystemDirectory) $Name
}

function Invoke-AkariPowercfg {
    <#
    .SYNOPSIS
        Runs powercfg.exe with the given arguments and returns its exit code (the output is not echoed:
        it is localized and the log is ASCII-only).
    .PARAMETER ArgumentList
        powercfg arguments.
    .OUTPUTS
        System.Int32
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$ArgumentList)
    $exe = Get-AkariSystemExe -Name 'powercfg.exe'
    & $exe @ArgumentList 2>&1 | Out-Null
    return [int]$LASTEXITCODE
}

function Get-AkariActiveScheme {
    <#
    .SYNOPSIS
        GUID of the active power scheme (read from the registry, no process started).
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    param()
    [string](Get-AkariRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes' -Name 'ActivePowerScheme')
}

function Get-AkariPowerAcValue {
    <#
    .SYNOPSIS
        AC value of a power setting in a scheme: the user override first, then the Windows default. A setting
        that the scheme does not store has the value of its base scheme (power saver, high performance or balanced).
    .PARAMETER SubGroup
        Sub group GUID.
    .PARAMETER Setting
        Setting GUID.
    .PARAMETER Scheme
        Scheme GUID (default: the active scheme).
    .OUTPUTS
        System.Int64 or $null
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SubGroup,
        [Parameter(Mandatory)][string]$Setting,
        [string]$Scheme
    )
    if (-not $Scheme) { $Scheme = Get-AkariActiveScheme }
    if (-not $Scheme) { return $null }
    foreach ($root in @('User\PowerSchemes', 'User\Default\PowerSchemes')) {
        $p = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\{0}\{1}\{2}\{3}' -f $root, $Scheme, $SubGroup, $Setting
        $v = Get-AkariRegValue -Path $p -Name 'ACSettingIndex'
        if ($null -ne $v) { return [int64]$v }
    }
    $power = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power'
    $bases = @('a1841308-3541-4fab-bc81-f71556f20b4a', '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c', '381b4222-f694-41f0-9685-ff5bb260df2e')
    $base = $Scheme
    if ($bases -notcontains $Scheme) {
        $n = Get-AkariRegValue -Path ('{0}\User\PowerSchemes\{1}\245d8541-3943-4422-b025-13a784f679b7' -f $power, $Scheme) -Name 'ACSettingIndex'
        if ($null -eq $n -or [int64]$n -notin 0, 1, 2) { return $null }
        $base = $bases[[int]$n]
    }
    # The value of the manufacturer of the PC, when there is one, comes before the one of Windows
    foreach ($name in 'OverrideACSettingIndex', 'ProvAcSettingIndex', 'ACSettingIndex') {
        $v = Get-AkariRegValue -Path ('{0}\PowerSettings\{1}\{2}\DefaultPowerSchemeValues\{3}' -f $power, $SubGroup, $Setting, $base) -Name $name
        if ($null -ne $v) { return [int64]$v }
    }
    return $null
}

function Invoke-AkariPowerAcSetting {
    <#
    .SYNOPSIS
        Sets the AC value of a power setting in the active scheme and re-applies the scheme.
    .PARAMETER SubGroup
        Sub group GUID.
    .PARAMETER Setting
        Setting GUID.
    .PARAMETER Value
        New AC value.
    .OUTPUTS
        System.Boolean (true when the value reads back as expected)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SubGroup,
        [Parameter(Mandatory)][string]$Setting,
        [Parameter(Mandatory)][int]$Value
    )
    $rc = Invoke-AkariPowercfg -ArgumentList @('-setacvalueindex', 'SCHEME_CURRENT', $SubGroup, $Setting, [string]$Value)
    if ($rc -ne 0) { return $false }
    [void](Invoke-AkariPowercfg -ArgumentList @('-setactive', 'SCHEME_CURRENT'))
    return ((Get-AkariPowerAcValue -SubGroup $SubGroup -Setting $Setting) -eq $Value)
}

function Get-AkariActiveInterfaceKey {
    <#
    .SYNOPSIS
        Tcpip interface keys that have an IPv4 address (DHCP or static), read from the registry.
    .OUTPUTS
        System.String (HKLM:\ paths)
    #>
    [CmdletBinding()]
    param()
    $base = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
    foreach ($n in @(Get-AkariRegSubKeyName -Path $base)) {
        $p = $base + '\' + $n
        $dhcp = [string](Get-AkariRegValue -Path $p -Name 'DhcpIPAddress')
        $static = @(Get-AkariRegValue -Path $p -Name 'IPAddress') | Where-Object { $_ -and $_ -ne '0.0.0.0' }
        if (($dhcp -and $dhcp -ne '0.0.0.0') -or @($static).Count -gt 0) { $p }
    }
}

function Get-AkariAmdAdapterKey {
    <#
    .SYNOPSIS
        Display adapter class keys whose driver is AMD. The provider match is anchored:
        a loose 'ATI' would match inside 'CorporATIon' (Intel).
    .OUTPUTS
        System.String (HKLM:\ paths)
    #>
    [CmdletBinding()]
    param()
    $classe = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    foreach ($n in @(Get-AkariRegSubKeyName -Path $classe | Where-Object { $_ -match '^\d{4}$' })) {
        $p = $classe + '\' + $n
        $fab = [string](Get-AkariRegValue -Path $p -Name 'ProviderName')
        $desc = [string](Get-AkariRegValue -Path $p -Name 'DriverDesc')
        if ($fab -match '^(Advanced Micro Devices|ATI Technologies|AMD)' -or $desc -match '(?i)\bRadeon\b|\bFirePro\b') { $p }
    }
}

function Get-AkariAppList {
    <#
    .SYNOPSIS
        Native (UWP) apps removed by the debloat tweaks, as in the V2 pack (debloat.ps1).
    .PARAMETER Perfil
        Seguro: only apps without functional consequence. Agressivo: adds Xbox overlay, media players, Phone Link,
        Outlook/Mail, Teams, To Do, Sound Recorder and Quick Assist.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary (package name -> ASCII label)
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Seguro', 'Agressivo')][string]$Perfil)
    $lista = [ordered]@{
        'Microsoft.BingWeather'                  = 'Clima'
        'Microsoft.BingNews'                     = 'Noticias'
        'Microsoft.GetHelp'                      = 'Obter Ajuda'
        'Microsoft.Getstarted'                   = 'Dicas'
        'Microsoft.WindowsMaps'                  = 'Mapas'
        'Microsoft.WindowsFeedbackHub'           = 'Hub de Feedback'
        'Microsoft.MicrosoftSolitaireCollection' = 'Solitaire'
        'Microsoft.MicrosoftOfficeHub'           = 'Atalho promocional do Office'
        'Microsoft.549981C3F5F10'                = 'Cortana'
        'Microsoft.PowerAutomateDesktop'         = 'Power Automate'
        'Clipchamp.Clipchamp'                    = 'Clipchamp'
        'Microsoft.People'                       = 'Pessoas'
    }
    if ($Perfil -eq 'Agressivo') {
        $lista['Microsoft.XboxGamingOverlay'] = 'Xbox Game Bar'
        $lista['Microsoft.XboxGameOverlay'] = 'Overlay Xbox'
        $lista['Microsoft.XboxSpeechToTextOverlay'] = 'Legenda por voz do Xbox'
        $lista['Microsoft.ZuneMusic'] = 'Media Player'
        $lista['Microsoft.ZuneVideo'] = 'Filmes e TV'
        $lista['Microsoft.YourPhone'] = 'Vincular ao Celular'
        $lista['Microsoft.OutlookForWindows'] = 'Outlook novo'
        $lista['Microsoft.windowscommunicationsapps'] = 'Email e Calendario'
        $lista['MicrosoftTeams'] = 'Teams pessoal'
        $lista['MSTeams'] = 'Teams novo'
        $lista['Microsoft.Todos'] = 'Microsoft To Do'
        $lista['Microsoft.WindowsSoundRecorder'] = 'Gravador de Som'
        $lista['MicrosoftCorporationII.QuickAssist'] = 'Assistencia Rapida'
    }
    return $lista
}

function Test-AkariAppxInstalled {
    <#
    .SYNOPSIS
        True when a package is registered for the current user (per-user AppModel repository in HKCU, read-only and fast).
    .PARAMETER Name
        Package name (without version and publisher).
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    if ($null -eq $script:AkariAppxNames) {
        $script:AkariAppxNames = @(Get-AkariRegSubKeyName -Path 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages')
    }
    $prefix = $Name + '_'
    return (@($script:AkariAppxNames | Where-Object { $_.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0)
}

function Invoke-AkariAppRemoval {
    <#
    .SYNOPSIS
        Removes the apps of a debloat profile for the current user only (no -AllUsers, provisioned package kept:
        files stay on disk and the undo is local). Records what was removed in the tweak state.
    .PARAMETER Id
        Tweak id (state file name).
    .PARAMETER Perfil
        Seguro or Agressivo.
    .OUTPUTS
        System.Object[] (messages; the last item is the number of errors)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][ValidateSet('Seguro', 'Agressivo')][string]$Perfil
    )
    # Never removed: break the Store, the shell, Game Pass or the Xbox sign-in
    $proibidos = @('Microsoft.WindowsStore', 'Microsoft.DesktopAppInstaller', 'Microsoft.GamingApp', 'Microsoft.XboxIdentityProvider')
    $alvos = Get-AkariAppList -Perfil $Perfil
    $registro = @()
    $anterior = Read-AkariState -Id $Id
    if ($null -ne $anterior) { $registro = @($anterior) }
    $erros = 0
    foreach ($nome in @($alvos.Keys)) {
        if ($proibidos -contains $nome) { continue }
        $pkg = @(Get-AppxPackage -Name $nome -ErrorAction SilentlyContinue)
        if ($pkg.Count -eq 0) { Write-Output ('[--] {0} (not installed)' -f $alvos[$nome]); continue }
        $pkg | Remove-AppxPackage -ErrorAction SilentlyContinue
        if (@(Get-AppxPackage -Name $nome -ErrorAction SilentlyContinue).Count -gt 0) {
            Write-Output ('[ERRO] {0}: Windows refused the removal' -f $alvos[$nome])
            $erros++
        } else {
            Write-Output ('[OK] removed: {0}' -f $alvos[$nome])
            if (-not ($registro | Where-Object { $_.Id -eq $nome })) {
                $registro += [pscustomobject]@{ Id = $nome; Titulo = $alvos[$nome]; Data = (Get-Date).ToString('o') }
            }
        }
    }
    if ($registro.Count -gt 0) { Save-AkariState -Id $Id -InputObject @($registro) }
    Write-Output 'Kept on purpose: Game Pass (GamingApp) and Xbox sign-in (XboxIdentityProvider). Sign out to refresh the Start menu.'
    return $erros
}

function Invoke-AkariAppRestore {
    <#
    .SYNOPSIS
        Re-registers the apps recorded by Invoke-AkariAppRemoval from their install folder (local, no Store).
    .PARAMETER Id
        Tweak id (state file name).
    .OUTPUTS
        System.Object[] (messages; the last item is the number of apps that could not be restored)
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Id)
    $lista = @(Read-AkariState -Id $Id)
    if ($lista.Count -eq 0 -or $null -eq $lista[0]) { Write-Output '[--] no removal recorded: nothing to restore'; return 0 }
    $falhas = @()
    foreach ($item in $lista) {
        $pkg = Get-AppxPackage -AllUsers -Name $item.Id -ErrorAction SilentlyContinue | Select-Object -First 1
        $ok = $false
        if ($pkg -and $pkg.InstallLocation) {
            $m = Join-Path $pkg.InstallLocation 'AppXManifest.xml'
            if (Test-Path -LiteralPath $m) {
                Add-AppxPackage -DisableDevelopmentMode -Register $m -ErrorAction SilentlyContinue
                $ok = (@(Get-AppxPackage -Name $item.Id -ErrorAction SilentlyContinue).Count -gt 0)
            }
        }
        if ($ok) { Write-Output ('[OK] restored: {0}' -f $item.Titulo) }
        else { Write-Output ('[AVISO] {0}: files are gone, reinstall it from the Microsoft Store' -f $item.Titulo); $falhas += $item }
    }
    # Only what could not be restored stays in the state (a later undo tries again)
    if ($falhas.Count -gt 0) { Save-AkariState -Id $Id -InputObject @($falhas) } else { Clear-AkariState -Id $Id }
    Write-Output 'Sign out for the apps to come back to the Start menu.'
    return $falhas.Count
}

function Get-AkariAppDetectState {
    <#
    .SYNOPSIS
        Detect state of a debloat profile: aplicado (none installed), nao-aplicado (all installed) or parcial.
    .PARAMETER Perfil
        Seguro or Agressivo.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Seguro', 'Agressivo')][string]$Perfil)
    $nomes = @((Get-AkariAppList -Perfil $Perfil).Keys)
    $instalados = @($nomes | Where-Object { Test-AkariAppxInstalled -Name $_ }).Count
    if ($instalados -eq 0) { return 'aplicado' }
    if ($instalados -eq $nomes.Count) { return 'nao-aplicado' }
    return 'parcial'
}
