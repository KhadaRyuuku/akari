#Requires -Version 5.1
# Pester 5 - assets/tweaks: apply, undo and detect scripts that already went wrong in Windows Sandbox or on a real PC.
# The scripts run in a temporary copy, next to an _akari.ps1 whose registry, powercfg and state folder
# are fake, and so are netsh, the network adapter and the app packages: nothing here reads or changes Windows.

BeforeAll {
    $script:Assets = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'assets\tweaks'
    $script:Fake = @"

function Get-AkariStatePath { param([string]`$Id) Join-Path `$PSScriptRoot (`$Id + '.json') }
function Add-FakeCall { param([string]`$Text) [System.IO.File]::AppendAllText("`$PSScriptRoot\calls.txt", `$Text + "``n") }
function Test-FakeRefusal { param([string]`$Text) @([System.IO.File]::ReadAllLines("`$PSScriptRoot\refuse.txt") | Where-Object { `$Text -like `$_ }).Count -gt 0 }
function Get-FakeRegistry {
    `$map = @{}
    foreach (`$line in [System.IO.File]::ReadAllLines("`$PSScriptRoot\registry.txt")) { `$i = `$line.LastIndexOf('='); `$map[`$line.Substring(0, `$i)] = [int]`$line.Substring(`$i + 1) }
    `$map
}
function Save-FakeRegistry { param([hashtable]`$Map) [System.IO.File]::WriteAllLines("`$PSScriptRoot\registry.txt", [string[]]@(`$Map.Keys | Sort-Object | ForEach-Object { '{0}={1}' -f `$_, `$Map[`$_] })) }
function Get-AkariRegValue { param([string]`$Path, [string]`$Name) (Get-FakeRegistry)[(Split-Path -Leaf `$Path) + '|' + `$Name] }
function Set-ItemProperty { [CmdletBinding()] param(`$LiteralPath, `$Name, `$Value, `$Type, [switch]`$Force) `$m = Get-FakeRegistry; `$m[(Split-Path -Leaf `$LiteralPath) + '|' + `$Name] = `$Value; Save-FakeRegistry -Map `$m }
function Remove-ItemProperty { [CmdletBinding()] param(`$LiteralPath, `$Name, [switch]`$Force) `$m = Get-FakeRegistry; `$m.Remove((Split-Path -Leaf `$LiteralPath) + '|' + `$Name); Save-FakeRegistry -Map `$m }
function Get-CimInstance {
    [CmdletBinding()] param(`$Namespace, `$ClassName)
    if (`$ClassName -ne 'MSPower_DeviceEnable') { return [pscustomobject]@{ Name = 'battery' } }
    [pscustomobject]@{ InstanceName = 'USB\VID_1&PID_2\3_0'; Enable = [bool](Get-FakeRegistry)['device|Enable'] }
}
function Set-CimInstance { [CmdletBinding()] param(`$InputObject, `$Property) foreach (`$k in 'device|Enable', 'Device Parameters|SelectiveSuspendOn') { `$p, `$n = `$k.Split('|'); Set-ItemProperty -LiteralPath ('x\' + `$p) -Name `$n -Value ([int]`$Property.Enable) } }
function Get-ChildItem { [CmdletBinding()] param(`$LiteralPath, [switch]`$Recurse) }
function Get-AkariRegSubKeyName { param([string]`$Path) `$f = "`$PSScriptRoot\plans.txt"; if ([System.IO.File]::Exists(`$f)) { [System.IO.File]::ReadAllLines(`$f) } }
function Get-AkariSystemExe { param([string]`$Name) Join-Path `$PSScriptRoot (`$Name + '.ps1') }
function Get-FakeNet { `$map = @{}; foreach (`$l in [System.IO.File]::ReadAllLines("`$PSScriptRoot\net.txt")) { `$k, `$v = `$l.Split('='); `$map[`$k] = `$v }; `$map }
function Get-NetTCPSetting { [CmdletBinding()] param(`$SettingName) `$n = Get-FakeNet; [pscustomobject]@{ AutoTuningLevelLocal = `$n.autotuninglevel; EcnCapability = `$n.ecncapability; ScalingHeuristics = `$n.heuristics; Timestamps = `$n.timestamps } }
function Get-NetOffloadGlobalSetting { [CmdletBinding()] param() `$n = Get-FakeNet; [pscustomobject]@{ ReceiveSideScaling = `$n.rss; ReceiveSegmentCoalescing = `$n.rsc } }
function Get-NetIPv4Protocol { [CmdletBinding()] param() [pscustomobject]@{ IcmpRedirects = (Get-FakeNet).icmpredirects } }
function Save-FakeAdapter { param(`$Map) [System.IO.File]::WriteAllText("`$PSScriptRoot\adapter.txt", (ConvertTo-Json -InputObject `$Map -Compress)) }
function Get-FakeAdapter { ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText("`$PSScriptRoot\adapter.txt")) }
function Get-NetAdapter { [CmdletBinding()] param([switch]`$Physical) [pscustomobject]@{ Name = 'Ethernet'; Status = 'Up' } }
function Get-NetAdapterAdvancedProperty { [CmdletBinding()] param(`$Name, [switch]`$AllProperties) `$a = Get-FakeAdapter; foreach (`$k in 'FlowControl', 'PnPCapabilities') { if (`$null -ne `$a.`$k) { [pscustomobject]@{ RegistryKeyword = `$k.Replace('Flow', '*Flow'); RegistryValue = @(`$a.`$k) } } } }
function Remove-NetAdapterAdvancedProperty { [CmdletBinding()] param(`$Name, `$RegistryKeyword, [switch]`$AllProperties, [switch]`$NoRestart) `$a = Get-FakeAdapter; `$a.`$RegistryKeyword = `$null; Save-FakeAdapter `$a }
function Set-NetAdapterAdvancedProperty { [CmdletBinding()] param(`$Name, `$RegistryKeyword, `$RegistryValue, [switch]`$NoRestart) `$a = Get-FakeAdapter; `$a.FlowControl = [string]@(`$RegistryValue)[0]; Save-FakeAdapter `$a }
function Get-NetAdapterPowerManagement { [CmdletBinding()] param(`$Name) Get-FakeAdapter }
function Disable-NetAdapterPowerManagement { [CmdletBinding()] param(`$Name, [switch]`$NoRestart) `$a = Get-FakeAdapter; foreach (`$k in 'ArpOffload', 'WakeOnPattern') { `$a.`$k = 'Disabled' }; Save-FakeAdapter `$a }
function Enable-NetAdapterPowerManagement { [CmdletBinding()] param(`$Name, [switch]`$NoRestart) `$a = Get-FakeAdapter; foreach (`$k in 'ArpOffload', 'WakeOnPattern') { `$a.`$k = 'Enabled' }; Save-FakeAdapter `$a }
function Set-NetAdapterPowerManagement {
    [CmdletBinding()] param([Parameter(ValueFromPipeline)]`$InputObject, `$Name, `$ArpOffload, `$WakeOnPattern, [switch]`$NoRestart)
    process { `$a = Get-FakeAdapter; if (`$InputObject) { `$a.AllowComputerToTurnOffDevice = `$InputObject.AllowComputerToTurnOffDevice; `$a.PnPCapabilities = '272' }; if (`$ArpOffload) { `$a.ArpOffload = `$ArpOffload }; if (`$WakeOnPattern) { `$a.WakeOnPattern = `$WakeOnPattern }; Save-FakeAdapter `$a }
}
function Restart-NetAdapter { [CmdletBinding()] param(`$Name) Add-FakeCall 'restart' }
function Get-AppxPackage {
    [CmdletBinding()] param(`$Name, [switch]`$AllUsers)
    `$f = 'apps.txt'; if (`$AllUsers) { `$f = 'staged.txt' }
    foreach (`$l in [System.IO.File]::ReadAllLines("`$PSScriptRoot\`$f")) { if (`$l -eq `$Name) { [pscustomobject]@{ Name = `$l; InstallLocation = "`$PSScriptRoot\pkg\`$l" } } }
}
function Remove-AppxPackage { [CmdletBinding()] param([Parameter(ValueFromPipeline)]`$Package) process { Add-FakeCall ('remove ' + `$Package.Name); [System.IO.File]::WriteAllLines("`$PSScriptRoot\apps.txt", [string[]]@([System.IO.File]::ReadAllLines("`$PSScriptRoot\apps.txt") | Where-Object { `$_ -ne `$Package.Name })) } }
function Add-AppxPackage { [CmdletBinding()] param(`$Register, [switch]`$DisableDevelopmentMode) [System.IO.File]::AppendAllText("`$PSScriptRoot\apps.txt", (Split-Path -Leaf (Split-Path -Parent `$Register)) + "``n") }
function Get-AkariActiveScheme { `$f = "`$PSScriptRoot\plan.txt"; if ([System.IO.File]::Exists(`$f)) { [System.IO.File]::ReadAllText(`$f) } else { 'plan' } }
function Get-AkariPowerAcValue { param(`$SubGroup, `$Setting, `$Scheme) 10 }
function Invoke-AkariPowerAcSetting { param(`$SubGroup, `$Setting, `$Value) Add-FakeCall "ac `$Setting `$Value"; -not (Test-FakeRefusal "ac `$Setting `$Value") }
function Invoke-AkariPowercfg {
    param([string[]]`$ArgumentList)
    `$text = `$ArgumentList -join ' '
    Add-FakeCall `$text
    if (Test-FakeRefusal `$text) { return 1 }
    if (`$text -like '-setactive *') { [System.IO.File]::WriteAllText("`$PSScriptRoot\plan.txt", `$ArgumentList[1]) }
    if (`$ArgumentList[0] -eq '-duplicatescheme') { [System.IO.File]::AppendAllText("`$PSScriptRoot\plans.txt", `$ArgumentList[2] + "``n") }
    if (`$ArgumentList[0] -eq '-delete') { [System.IO.File]::WriteAllLines("`$PSScriptRoot\plans.txt", [string[]]@(Get-AkariRegSubKeyName | Where-Object { `$_ -ne `$ArgumentList[1] })) }
    if (`$ArgumentList[0] -eq '-attributes') { Set-ItemProperty -LiteralPath ('x\' + `$ArgumentList[2]) -Name 'Attributes' -Value ([int](`$ArgumentList[3] -eq '+ATTRIB_HIDE')) }
    if (`$text -eq '-h on') { Set-ItemProperty -LiteralPath 'x\Power' -Name 'HibernateEnabled' -Value 1 }
    if (`$text -eq '-h off') { Set-ItemProperty -LiteralPath 'x\Power' -Name 'HibernateEnabled' -Value 0 }
    return 0
}
"@

    function Initialize-FakeTweak {
        param([string]$Id, [string[]]$Registry = @(), [string[]]$Refuse = @())
        $script:Dir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        [void][System.IO.Directory]::CreateDirectory($script:Dir)
        Copy-Item -Path (Join-Path $script:Assets ($Id + '*.ps1')) -Destination $script:Dir
        [System.IO.File]::WriteAllText((Join-Path $script:Dir '_akari.ps1'), [System.IO.File]::ReadAllText((Join-Path $script:Assets '_akari.ps1')) + $script:Fake)
        [System.IO.File]::WriteAllLines((Join-Path $script:Dir 'registry.txt'), $Registry)
        [System.IO.File]::WriteAllLines((Join-Path $script:Dir 'refuse.txt'), $Refuse)
        foreach ($name in 'calls', 'plans', 'apps', 'staged', 'net') { [System.IO.File]::WriteAllText((Join-Path $script:Dir ($name + '.txt')), '') }
        # Fake netsh: keeps "name=value" in net.txt ("set heuristics disabled" has no "=")
        [System.IO.File]::WriteAllLines((Join-Path $script:Dir 'netsh.exe.ps1'), [string[]]@(
                '$last = [string]$args[-1]'
                'if ($last -notlike "*=*") { $last = "{0}={1}" -f $args[-2], $last }'
                '$file = Join-Path $PSScriptRoot "net.txt"'
                '$name = $last.Split("=")[0]'
                '$rest = @([System.IO.File]::ReadAllLines($file) | Where-Object { $_ -notlike ($name + "=*") })'
                '[System.IO.File]::WriteAllLines($file, [string[]]@($rest + $last | Sort-Object))'
                'exit 0'
            ))
        [System.IO.File]::WriteAllText((Join-Path $script:Dir 'ipconfig.exe.ps1'), 'exit 0')
    }
    function Invoke-FakeTweak {
        param([string]$Name)
        # As in the app, where each script runs in its own powershell.exe
        Set-StrictMode -Off
        $output = @(& (Join-Path $script:Dir ($Name + '.ps1')))
        [pscustomobject]@{ Codigo = $LASTEXITCODE; Texto = $output -join "`n" }
    }
    function Get-FakeText { param([string]$Name) @([System.IO.File]::ReadAllLines((Join-Path $script:Dir ($Name + '.txt')))) -join ',' }
    function Test-FakeState { param([string]$Id) [System.IO.File]::Exists((Join-Path $script:Dir ($Id + '.json'))) }
}

Describe 'Tweak scripts' {
    It 'core-unparking: when powercfg refuses one value, the other goes back and nothing is left behind' {
        $max = 'ea062031-0e34-4ff1-9b6d-eb1059334028'
        $min = '0cc5b647-c1df-4637-891a-dec35c318583'
        Initialize-FakeTweak -Id 'core-unparking' -Refuse "ac $max 100"
        (Invoke-FakeTweak -Name 'core-unparking').Codigo | Should -Be 1
        Get-FakeText -Name 'calls' | Should -Be "ac $min 100,ac $max 100,ac $min 10"
        Get-FakeText -Name 'registry' | Should -BeNullOrEmpty
        Test-FakeState -Id 'core-unparking' | Should -BeFalse
    }

    It 'core-unparking: applied, it shows both options and keeps the original values' {
        Initialize-FakeTweak -Id 'core-unparking'
        (Invoke-FakeTweak -Name 'core-unparking').Codigo | Should -Be 0
        Get-FakeText -Name 'registry' | Should -BeLike '*|Attributes=2,*|Attributes=2'
        Test-FakeState -Id 'core-unparking' | Should -BeTrue
    }

    It 'energia-opcoes-ocultas: no option changed is an error, not "0 of 16 OK"' {
        Initialize-FakeTweak -Id 'energia-opcoes-ocultas' -Refuse '*'
        foreach ($name in 'energia-opcoes-ocultas', 'energia-opcoes-ocultas.undo') {
            $r = Invoke-FakeTweak -Name $name
            $r.Codigo | Should -Be 1
            $r.Texto | Should -BeLike '*ERRO*'
        }
    }

    It 'hibernacao-off: the undo puts back <Antes> (hibernation refused by the PC: <Recusa>)' -ForEach @(
        @{ Antes = 'Power|HiberbootEnabled=1'; Recusa = $true; Liga = $true }
        @{ Antes = 'Power|HibernateEnabled=0,Power|HiberbootEnabled=0'; Recusa = $false; Liga = $false }
        @{ Antes = 'Power|HibernateEnabled=1,Power|HiberbootEnabled=1'; Recusa = $false; Liga = $true }
    ) {
        $refuse = @()
        if ($Recusa) { $refuse = @('-h on') }
        Initialize-FakeTweak -Id 'hibernacao-off' -Registry ($Antes -split ',') -Refuse $refuse
        (Invoke-FakeTweak -Name 'hibernacao-off').Codigo | Should -Be 0
        Get-FakeText -Name 'registry' | Should -Be 'Power|HiberbootEnabled=0,Power|HibernateEnabled=0'
        (Invoke-FakeTweak -Name 'hibernacao-off.undo').Codigo | Should -Be 0
        Get-FakeText -Name 'registry' | Should -Be (@($Antes -split ',' | Sort-Object) -join ',')
        ((Get-FakeText -Name 'calls') -split ',') -contains '-h on' | Should -Be $Liga
        Test-FakeState -Id 'hibernacao-off' | Should -BeFalse
    }

    It 'plano-energia-desempenho: the undo goes back to the plan of the user, or to Balanced when it is gone (refused: <Recusa>)' -ForEach @(
        @{ Recusa = @(); Volta = 'plan' }
        @{ Recusa = @('-setactive plan'); Volta = '381b4222-f694-41f0-9685-ff5bb260df2e' }
    ) {
        Initialize-FakeTweak -Id 'plano-energia-desempenho' -Refuse $Recusa
        (Invoke-FakeTweak -Name 'plano-energia-desempenho').Codigo | Should -Be 0
        Get-FakeText -Name 'plan' | Should -Be '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
        (Invoke-FakeTweak -Name 'plano-energia-desempenho.undo').Codigo | Should -Be 0
        Get-FakeText -Name 'plan' | Should -Be $Volta
        Test-FakeState -Id 'plano-energia-desempenho' | Should -BeFalse
    }

    It 'plano-energia-desempenho: a PC without the High performance plan gets a copy of it, and the undo deletes the copy' {
        $copy = '88888888-4444-4444-4444-121212121213'
        Initialize-FakeTweak -Id 'plano-energia-desempenho' -Refuse '-setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
        (Invoke-FakeTweak -Name 'plano-energia-desempenho').Codigo | Should -Be 0
        Get-FakeText -Name 'plan' | Should -Be $copy
        Get-FakeText -Name 'plans' | Should -Be $copy
        Get-FakeText -Name 'calls' | Should -BeLike "*-duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 $copy*-setacvalueindex $copy * 1200*"
        (Invoke-FakeTweak -Name 'plano-energia-desempenho.detect').Texto | Should -Be 'aplicado'
        (Invoke-FakeTweak -Name 'plano-energia-desempenho.undo').Codigo | Should -Be 0
        Get-FakeText -Name 'plan' | Should -Be 'plan'
        Get-FakeText -Name 'plans' | Should -BeNullOrEmpty
    }

    It 'Get-AkariPowerAcValue: <Caso>' -ForEach @(
        @{ Caso = 'the value stored in the scheme comes first'; Valores = @{ 'User\PowerSchemes\p\s\c|ACSettingIndex' = 5; 'User\PowerSchemes\p\245d8541-3943-4422-b025-13a784f679b7|ACSettingIndex' = 1 }; Espera = 5 }
        @{ Caso = 'a scheme based on High performance uses its default'; Valores = @{ 'User\PowerSchemes\p\245d8541-3943-4422-b025-13a784f679b7|ACSettingIndex' = 1; 'PowerSettings\s\c\DefaultPowerSchemeValues\8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c|ACSettingIndex' = 0 }; Espera = 0 }
        @{ Caso = 'the value of the manufacturer beats the one of Windows'; Valores = @{ 'User\PowerSchemes\p\245d8541-3943-4422-b025-13a784f679b7|ACSettingIndex' = 2; 'PowerSettings\s\c\DefaultPowerSchemeValues\381b4222-f694-41f0-9685-ff5bb260df2e|ACSettingIndex' = 2; 'PowerSettings\s\c\DefaultPowerSchemeValues\381b4222-f694-41f0-9685-ff5bb260df2e|ProvAcSettingIndex' = 7 }; Espera = 7 }
        @{ Caso = 'an unknown base gives nothing'; Valores = @{}; Espera = $null }
    ) {
        $got = & {
            param($File, $Map)
            $null = $Map # read by the fake below
            . $File
            function Get-AkariRegValue { param([string]$Path, [string]$Name) $Map[$Path.Replace('HKLM:\SYSTEM\CurrentControlSet\Control\Power\', '') + '|' + $Name] }
            Get-AkariPowerAcValue -SubGroup 's' -Setting 'c' -Scheme 'p'
        } (Join-Path $script:Assets '_akari.ps1') $Valores
        $got | Should -Be $Espera
    }

    It 'rede-tcp-ajustes: the undo puts back <Volta> (saved state: <Aplicar>)' -ForEach @(
        @{ Aplicar = $true; Volta = 'autotuninglevel=normal,ecncapability=disabled,heuristics=disabled,icmpredirects=disabled,rsc=disabled,rss=disabled,timestamps=disabled' }
        @{ Aplicar = $false; Volta = 'autotuninglevel=normal,ecncapability=default,heuristics=default,icmpredirects=enabled,rsc=enabled,rss=enabled,timestamps=default' }
    ) {
        Initialize-FakeTweak -Id 'rede-tcp-ajustes'
        $before = 'autotuninglevel=Normal,ecncapability=Disabled,heuristics=Disabled,icmpredirects=Disabled,rsc=Disabled,rss=Disabled,timestamps=Disabled'
        [System.IO.File]::WriteAllLines((Join-Path $script:Dir 'net.txt'), $before.Split(','))
        if ($Aplicar) {
            (Invoke-FakeTweak -Name 'rede-tcp-ajustes').Codigo | Should -Be 0
            Get-FakeText -Name 'net' | Should -BeLike '*rss=enabled*'
            Test-FakeState -Id 'rede-tcp-ajustes' | Should -BeTrue
        }
        (Invoke-FakeTweak -Name 'rede-tcp-ajustes.undo').Codigo | Should -Be 0
        Get-FakeText -Name 'net' | Should -Be $Volta
        Test-FakeState -Id 'rede-tcp-ajustes' | Should -BeFalse
    }

    It 'energia-opcoes-ocultas: the undo hides only what the apply showed' {
        $boost = 'be337238-0d82-4146-a960-4f3749d470c7'
        $park = '0cc5b647-c1df-4637-891a-dec35c318583'
        Initialize-FakeTweak -Id 'energia-opcoes-ocultas' -Registry "$park|Attributes=0", "$boost|Attributes=1"
        (Invoke-FakeTweak -Name 'energia-opcoes-ocultas').Codigo | Should -Be 0
        Get-FakeText -Name 'registry' | Should -BeLike "*$boost|Attributes=0*"
        (Invoke-FakeTweak -Name 'energia-opcoes-ocultas.undo').Codigo | Should -Be 0
        Get-FakeText -Name 'registry' | Should -BeLike "*$park|Attributes=0*$boost|Attributes=1*"
        Test-FakeState -Id 'energia-opcoes-ocultas' | Should -BeFalse
    }

    It 'adaptador-rede-latencia: the undo turns back on only the power saving the apply turned off (PnPCapabilities before: <Pnp>)' -ForEach @(@{ Pnp = 'null'; Fim = 'null' }, @{ Pnp = '"16"'; Fim = '"272"' }) {
        $before = '{"PnPCapabilities":' + $Pnp + ',"FlowControl":"3","AllowComputerToTurnOffDevice":"Enabled","ArpOffload":"Enabled","WakeOnPattern":"Disabled"}'
        Initialize-FakeTweak -Id 'adaptador-rede-latencia'
        [System.IO.File]::WriteAllText((Join-Path $script:Dir 'adapter.txt'), $before)
        $r = Invoke-FakeTweak -Name 'adaptador-rede-latencia'
        $r.Codigo | Should -Be 0
        $r.Texto | Should -BeLike '*power saving of the adapter off*'
        Get-FakeText -Name 'adapter' | Should -Be '{"PnPCapabilities":"272","FlowControl":"0","AllowComputerToTurnOffDevice":"Disabled","ArpOffload":"Disabled","WakeOnPattern":"Disabled"}'
        (Invoke-FakeTweak -Name 'adaptador-rede-latencia.undo').Codigo | Should -Be 0
        Get-FakeText -Name 'adapter' | Should -Be $before.Replace((":{0}," -f $Pnp), (":{0}," -f $Fim))
        Test-FakeState -Id 'adaptador-rede-latencia' | Should -BeFalse
    }

    It 'usb-hid-energia-off: the undo leaves the registry as it was (<Antes>)' -ForEach @(
        @{ Antes = 'device|Enable=1' }
        @{ Antes = 'Device Parameters|SelectiveSuspendOn=1,device|Enable=1' }
        @{ Antes = 'device|Enable=0' }
    ) {
        Initialize-FakeTweak -Id 'usb-hid-energia-off' -Registry ($Antes -split ',')
        (Invoke-FakeTweak -Name 'usb-hid-energia-off').Codigo | Should -Be 3010
        Get-FakeText -Name 'registry' | Should -BeLike '*device|Enable=0'
        (Invoke-FakeTweak -Name 'usb-hid-energia-off.undo').Codigo | Should -Be 3010
        Get-FakeText -Name 'registry' | Should -Be $Antes
        Test-FakeState -Id 'usb-hid-energia-off' | Should -BeFalse
    }

    It '<Id>: removes only what is installed and the undo registers it again' -ForEach @(
        @{ Id = 'apps-remover-seguro'; App = 'Microsoft.BingWeather' }
        @{ Id = 'apps-remover-agressivo'; App = 'Microsoft.YourPhone' }
    ) {
        Initialize-FakeTweak -Id $Id
        $installed = 'Microsoft.WindowsStore', $App
        foreach ($f in 'apps', 'staged') { [System.IO.File]::WriteAllLines((Join-Path $script:Dir ($f + '.txt')), [string[]]$installed) }
        [void][System.IO.Directory]::CreateDirectory((Join-Path $script:Dir "pkg\$App"))
        [System.IO.File]::WriteAllText((Join-Path $script:Dir "pkg\$App\AppXManifest.xml"), '<x/>')
        (Invoke-FakeTweak -Name $Id).Codigo | Should -Be 0
        Get-FakeText -Name 'apps' | Should -Be 'Microsoft.WindowsStore'
        Get-FakeText -Name 'calls' | Should -Be "remove $App"
        (Invoke-FakeTweak -Name ($Id + '.undo')).Codigo | Should -Be 0
        Get-FakeText -Name 'apps' | Should -Be ($installed -join ',')
        Test-FakeState -Id $Id | Should -BeFalse
    }

    It 'plano-energia-desempenho: when no plan can be activated it fails and changes nothing' {
        Initialize-FakeTweak -Id 'plano-energia-desempenho' -Refuse '-setactive *'
        (Invoke-FakeTweak -Name 'plano-energia-desempenho').Codigo | Should -Be 1
        [System.IO.File]::Exists((Join-Path $script:Dir 'plan.txt')) | Should -BeFalse
        Get-FakeText -Name 'plans' | Should -BeNullOrEmpty
        Test-FakeState -Id 'plano-energia-desempenho' | Should -BeFalse
    }

    It 'msi-mode: with state <Estado> the detection says <Esperado>' -ForEach @(
        @{ Estado = $null; Esperado = 'nao-aplicado' }
        @{ Estado = '[]'; Esperado = 'aplicado' }
        @{ Estado = '[{"Caminho":"x\\A"},{"Caminho":"x\\B"}]'; Esperado = 'parcial' }
        @{ Estado = '[{"Caminho":"x\\B"}]'; Esperado = 'nao-aplicado' }
    ) {
        Initialize-FakeTweak -Id 'msi-mode' -Registry 'A|MSISupported=1', 'B|MSISupported=0'
        if ($null -ne $Estado) { [System.IO.File]::WriteAllText((Join-Path $script:Dir 'msi-mode.json'), $Estado) }
        (Invoke-FakeTweak -Name 'msi-mode.detect').Texto | Should -Be $Esperado
    }
}
