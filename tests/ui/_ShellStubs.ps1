#Requires -Version 5.1
# Test-only stubs of the src/core functions the shell calls, with the contract
# signatures (docs/ARCHITECTURE.md 13 and 22.3). Tests Mock them as needed.
# Never loaded by the app. Also sets up the WPF Application (theme + pt-BR strings)
# the same way main.ps1 does, and a test BindableItem type.

Set-StrictMode -Version Latest

$script:StubRepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Windows.Forms

if (-not ('AkariShellTest.BindableItem' -as [type])) {
    Add-Type -TypeDefinition @'
using System.Collections.Generic;
using System.ComponentModel;
namespace AkariShellTest {
    public sealed class BindableItem : INotifyPropertyChanged {
        private readonly Dictionary<string, object> values = new Dictionary<string, object>();
        public event PropertyChangedEventHandler PropertyChanged;
        public object this[string name] {
            get { object v; return values.TryGetValue(name, out v) ? v : null; }
            set { Set(name, value); }
        }
        public void Set(string name, object value) {
            object old;
            if (values.TryGetValue(name, out old) && Equals(old, value)) { return; }
            values[name] = value;
            var h = PropertyChanged;
            if (h != null) { h(this, new PropertyChangedEventArgs("Item[]")); h(this, new PropertyChangedEventArgs(name)); }
        }
        public bool Has(string name) { return values.ContainsKey(name); }
        public string[] Names { get { return new List<string>(values.Keys).ToArray(); } }
    }
}
'@
}

function Initialize-AkariShellTestHost {
    <#
    .SYNOPSIS
        One WPF Application per process with Theme.xaml + pt-BR strings (marker Akari.TestHost).
    #>
    [CmdletBinding()]
    param()
    $app = [System.Windows.Application]::Current
    if ($null -eq $app) {
        $app = [System.Windows.Application]::new()
        $app.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown
    }
    if (-not $app.Resources.Contains('Akari.TestHost')) {
        $themePath = Join-Path $script:StubRepoRoot 'src\ui\Theme.xaml'
        $app.Resources.MergedDictionaries.Add([System.Windows.Markup.XamlReader]::Parse([System.IO.File]::ReadAllText($themePath, [System.Text.Encoding]::UTF8)))
        $dict = [System.Windows.ResourceDictionary]::new()
        $json = ConvertFrom-Json ([System.IO.File]::ReadAllText((Join-Path $script:StubRepoRoot 'i18n\pt-BR.json'), [System.Text.Encoding]::UTF8))
        foreach ($p in $json.PSObject.Properties) { $dict[$p.Name] = [string]$p.Value }
        $app.Resources.MergedDictionaries.Add($dict)
        $app.Resources.Add('Akari.TestHost', [string]'pt-BR')
    }
    return $app
}

# ---------------------------------------------------------------- state of the stubs
$script:StubSettings = @{
    idioma = 'pt-BR'; vidro = 60; pontoRestauracao = $true; backupRegistro = $true; confirmarRiscoAlto = $true
    checarAtualizacoes = $false; sidebarRecolhida = $false; logRolarAuto = $true; janela = $null
}
$script:StubRuntime = [pscustomobject]@{ DryRun = $false; NoElevate = $true; Admin = $false }
$script:StubBusy = $false
$script:StubLog = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
$script:StubJobs = New-Object System.Collections.Generic.List[object]
$script:StubLogCalls = New-Object System.Collections.Generic.List[object]

# ---------------------------------------------------------------- Native / Settings
function ConvertTo-AkariBindableItem {
    [CmdletBinding()]
    param([hashtable]$Property = @{})
    $item = [AkariShellTest.BindableItem]::new()
    foreach ($k in $Property.Keys) {
        $v = $Property[$k]
        if ($null -ne $v -and $v -is [psobject] -and $v.psobject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) { $v = $v.psobject.BaseObject }
        $item.Set($k, $v)
    }
    return $item
}
function Get-AkariPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('AppRoot', 'Src', 'Config', 'Schema', 'I18n', 'Assets', 'DataRoot', 'Settings', 'Stats', 'History', 'Backups', 'Diagnosticos', 'Logs', 'App', 'Tools', 'Cache')][string]$Name)
    switch ($Name) {
        'Src' { return (Join-Path $script:StubRepoRoot 'src') }
        'AppRoot' { return $script:StubRepoRoot }
        default { return (Join-Path $env:TEMP ('akari-shell-test\' + $Name)) }
    }
}
function Get-AkariRuntime { [CmdletBinding()] param() return $script:StubRuntime }
function Get-AkariAppInfo { [CmdletBinding()] param() return [pscustomobject]@{ Versao = '5.0.0'; Canal = 'estavel' } }
function Get-AkariSetting {
    [CmdletBinding()]
    param([string]$Name)
    if (-not $Name) { return [pscustomobject]$script:StubSettings }
    if ($script:StubSettings.ContainsKey($Name)) { return $script:StubSettings[$Name] }
    return $null
}
function Set-AkariSetting {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Name, [AllowNull()][object]$Value)
    if ($PSCmdlet.ShouldProcess($Name)) { $script:StubSettings[$Name] = $Value }
}
function Test-AkariShouldChange {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Target, [Parameter(Mandatory)][string]$Action)
    $null = $Target, $Action
    return -not $script:StubRuntime.DryRun
}

# ---------------------------------------------------------------- Log / I18n
function Write-AkariLog {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('INFO', 'OK', 'AVISO', 'ERRO')][string]$Level, [Parameter(Mandatory)][AllowEmptyString()][string]$Message, [string]$Prefix, [switch]$Simulado)
    $script:StubLogCalls.Add([pscustomobject]@{ Level = $Level; Message = $Message; Prefix = $Prefix; Simulado = [bool]$Simulado })
}
function Get-AkariLogEntry { [CmdletBinding()] param() return , $script:StubLog }
function Get-AkariText {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Key, [object[]]$Arguments, [int]$Count = -1)
    $k = $Key
    if ($Count -ge 0) { if ($Count -eq 1) { $k = $Key + '.um' } else { $k = $Key + '.n' } ; if ($null -eq $Arguments) { $Arguments = @($Count) } }
    if ($null -ne $Arguments -and @($Arguments).Count -gt 0) { return ('{0}|{1}' -f $k, ($Arguments -join ',')) }
    return $k
}
function Initialize-AkariI18n { [CmdletBinding()] param([Parameter(Mandatory)][ValidateSet('pt-BR', 'en')][string]$Language, [string]$I18nRoot) $null = $Language, $I18nRoot }
function Get-AkariI18nDictionary { [CmdletBinding()] param() return [System.Windows.Application]::Current.Resources.MergedDictionaries[1] }
function Format-AkariDate { [CmdletBinding()] param([Parameter(Mandatory)][datetime]$Date, [Parameter(Mandatory)][ValidateSet('hora', 'horaSegundos', 'dataCurta', 'dataCompleta', 'dia')][string]$Format) return ('{0}:{1:yyyyMMddHHmm}' -f $Format, $Date) }

# ---------------------------------------------------------------- Manifest / Backup / Engine
function Import-AkariManifest { [CmdletBinding()] param([object]$SystemInfo, [string]$ConfigRoot) $null = $SystemInfo, $ConfigRoot }
function Get-AkariManifest { [CmdletBinding()] param() return [pscustomobject]@{ Tweaks = @() } }
function Get-AkariTweak { [CmdletBinding()] param([Parameter(Mandatory)][string]$Id) return [pscustomobject]@{ id = $Id; nome = "tweak.$Id.nome"; risco = 'baixo'; reiniciar = $false } }
function Get-AkariBackupSession { [CmdletBinding()] param([string]$Id) return [pscustomobject]@{ id = $Id; data = '2026-12-13T21:10:00-03:00' } }
function Get-AkariSystemInfo { [CmdletBinding()] param([switch]$Refresh) $null = $Refresh; return $null }
function Get-AkariSystemProtection { [CmdletBinding()] param([string]$Drive) $null = $Drive; return $null }
function Test-AkariUpdate { [CmdletBinding()] param() return $null }

# ---------------------------------------------------------------- Async
function Invoke-AkariAsync {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][scriptblock]$ScriptBlock, [hashtable]$Arguments, [scriptblock]$OnProgress, [scriptblock]$OnDone, [switch]$Exclusive)
    $handle = [pscustomobject]@{ Id = [guid]::NewGuid().ToString(); Name = $Name; Exclusive = [bool]$Exclusive; StartedAt = Get-Date; State = 'Running'; Result = $null }
    $script:StubJobs.Add([pscustomobject]@{ Name = $Name; ScriptBlock = $ScriptBlock; Arguments = $Arguments; OnProgress = $OnProgress; OnDone = $OnDone; Exclusive = [bool]$Exclusive; Handle = $handle })
    return $handle
}
function Stop-AkariAsync { [CmdletBinding(SupportsShouldProcess)] param([Parameter(Mandatory)][object]$Handle, [switch]$Force) if ($PSCmdlet.ShouldProcess($Handle.Name, "stop $Force")) { $Handle.State = 'Canceled' } }
function Stop-AkariAsyncAll { [CmdletBinding(SupportsShouldProcess)] param([int]$TimeoutSeconds = 5) $null = $PSCmdlet.ShouldProcess('all', "stop $TimeoutSeconds") }
function Test-AkariBusy { [CmdletBinding()] param() return [bool]$script:StubBusy }

# ---------------------------------------------------------------- Integrations
function Get-AkariRunningGame { [CmdletBinding()] param() return @() }
function Get-AkariProfileInspector { [CmdletBinding()] param() return [pscustomobject]@{ Disponivel = $true; Caminho = 'x'; Versao = [version]'2.4.0'; Silencioso = $true; Fixado = '3.0.2.3' } }
function Stop-AkariStatsSampler { [CmdletBinding(SupportsShouldProcess)] param() $null = $PSCmdlet.ShouldProcess('sampler') }
function Initialize-AkariWindowChrome { [CmdletBinding()] param([Parameter(Mandatory)][System.Windows.Window]$Window) $null = $Window }
function Set-AkariGlassIntensity { [CmdletBinding(SupportsShouldProcess)] param([Parameter(Mandatory)][ValidateRange(0, 100)][int]$Percent, [System.Windows.Window]$Window) $null = $PSCmdlet.ShouldProcess("$Percent $Window") }

function Reset-AkariShellTestState {
    <#
    .SYNOPSIS
        Clears $UI, the shell state and the stub records between tests.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    if (-not $PSCmdlet.ShouldProcess('shell test state')) { return }
    if (Get-Command -Name Remove-AkariProgressLogHook -ErrorAction SilentlyContinue) { Remove-AkariProgressLogHook }
    $UI.Clear()
    $script:AkariShellState = $null
    $script:StubBusy = $false
    $script:StubRuntime = [pscustomobject]@{ DryRun = $false; NoElevate = $true; Admin = $false }
    $script:StubJobs.Clear()
    $script:StubLogCalls.Clear()
    $script:StubLog.Clear()
    $script:StubSettings.confirmarRiscoAlto = $true
    $script:StubSettings.pontoRestauracao = $true
    $script:StubSettings.sidebarRecolhida = $false
    $script:StubSettings.Remove('gpu.nvidiaPerfilAtivo')
}

function Reset-AkariShellTestStateKeepSetting {
    <#
    .SYNOPSIS
        Reset-AkariShellTestState that keeps the stub settings.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    if (-not $PSCmdlet.ShouldProcess('shell test state')) { return }
    $saved = @{}
    foreach ($k in $script:StubSettings.Keys) { $saved[$k] = $script:StubSettings[$k] }
    Reset-AkariShellTestState
    foreach ($k in $saved.Keys) { $script:StubSettings[$k] = $saved[$k] }
}

function Get-AkariShellTestString {
    <#
    .SYNOPSIS
        pt-BR text of a key, as loaded in Application.Resources.
    .PARAMETER Key
        i18n key.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Key)
    return [string][System.Windows.Application]::Current.Resources[$Key]
}

# ---------------------------------------------------------------- worker functions of the flows
# Literal signatures of docs/ARCHITECTURE.md 13 (+ 22.4/22.5). The flow tests run the
# worker bodies against these and check the calls with Mock / Should -Invoke.
function Invoke-AkariTweakBatch {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][object[]]$Tweak,
        [Parameter(Mandatory)][ValidateSet('Apply', 'Undo')][string]$Action,
        [hashtable]$Opcoes,
        [switch]$CreateRestorePoint,
        [switch]$RequireNewRestorePoint,
        [ValidateSet('seguro', 'gamer', 'extremo')][string]$Preset,
        [ValidateSet('painel', 'tweaks', 'backup', 'gpu', 'diagnostico')][string]$Origem,
        [object]$Job
    )
    if (-not $PSCmdlet.ShouldProcess('batch')) { return }
    $null = $Opcoes, $CreateRestorePoint, $RequireNewRestorePoint, $Preset, $Origem, $Job
    [pscustomobject]@{ Acao = $Action.ToLowerInvariant(); Total = @($Tweak).Count; Ok = @($Tweak).Count; Pulado = 0; Erro = 0; Simulado = 0; RequerReinicio = 0; Status = 'sucesso'; MotivoAborto = $null; Itens = @() }
}
function Invoke-AkariAppBatch {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][object[]]$App, [Parameter(Mandatory)][ValidateSet('Install', 'Update', 'Uninstall')][string]$Action, [object]$Job)
    if (-not $PSCmdlet.ShouldProcess('apps')) { return }
    $null = $Job
    [pscustomobject]@{ Acao = $Action; Total = @($App).Count; Ok = @($App).Count; Pulado = 0; Erro = 0; Simulado = 0; RequerReinicio = 0; Status = 'sucesso'; MotivoAborto = $null; Itens = @() }
}
function Invoke-AkariScript {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][object]$Script, [object]$Job)
    if (-not $PSCmdlet.ShouldProcess('script')) { return }
    $null = $Script, $Job
    [pscustomobject]@{ Status = 'ok'; RequerReinicio = $false; Nome = 'script'; Mensagens = @(); Erro = $null }
}
function Resolve-AkariAssetPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RelativePath)
    return ('C:\assets\' + $RelativePath)
}
function Import-AkariNvidiaProfile {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Path, [string]$PerfilId, [string]$Modo, [object]$Job)
    if (-not $PSCmdlet.ShouldProcess($Path)) { return }
    $null = $Job, $Modo
    [pscustomobject]@{ Status = 'ok'; RequerReinicio = $false; Nome = $Path; Mensagens = @(); Erro = $null; PerfilAtivo = [pscustomobject]@{ Id = $PerfilId; Data = '2026-12-16T10:00:00-03:00' } }
}
function Install-AkariProfileInspector {
    [CmdletBinding(SupportsShouldProcess)]
    param([object]$Job)
    if (-not $PSCmdlet.ShouldProcess('inspector')) { return }
    $null = $Job
    [pscustomobject]@{ Ok = $true; Caminho = 'C:\tools\nvidiaProfileInspector.exe'; Erro = $null }
}
function New-AkariRestorePoint {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Description)
    if (-not $PSCmdlet.ShouldProcess($Description)) { return }
    [pscustomobject]@{ Ok = $true; Sequencia = 1; Descricao = $Description; JaExistiam = $false; BloqueadoPorPolitica = $false; Erro = $null; Simulado = $false }
}
function New-AkariManualRegistryBackup {
    [CmdletBinding(SupportsShouldProcess)]
    param([object]$Job)
    if (-not $PSCmdlet.ShouldProcess('backup')) { return }
    $null = $Job
    return '2026-12-16_1000'
}
function Restore-AkariBackupSession {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Id, [object]$Job)
    if (-not $PSCmdlet.ShouldProcess($Id)) { return }
    $null = $Job
    [pscustomobject]@{ Acao = 'restaurar'; Total = 0; Ok = 0; Pulado = 0; Erro = 0; Simulado = 0; RequerReinicio = 0; Status = 'sucesso'; MotivoAborto = $null; Itens = @() }
}
function Get-AkariHistoryState {
    [CmdletBinding()]
    param([string]$TweakId)
    $null = $TweakId
}
function Get-AkariUndoAllCandidate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$Tweak, [object]$Job)
    $null = $Job
    return @($Tweak)
}
