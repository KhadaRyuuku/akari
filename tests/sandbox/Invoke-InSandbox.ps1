#Requires -Version 5.1
<#
.SYNOPSIS
    Runs INSIDE Windows Sandbox: opens the app or applies and undoes every preset for real.
.DESCRIPTION
    Refuses to run anywhere else: the user must be WDAGUtilityAccount (SID ending in -504) and the
    read-only folder C:\Akari\repo must exist. Presets mode runs four batches, one after the other:
    Seguro, Gamer, Extremo and "outros" (the visible tweaks that are in no preset, such as the DNS
    server). Only what the apply touched is undone: a tweak that was already in place is skipped,
    and undoing it would put the Windows default there. After each undo it checks that every
    registry value, service startup type and detected state is back, and saves the report, so a
    failure never loses the previous batches.
    Some parts of Windows do not work in the Sandbox at all (power plans, USB power over WMI).
    Each one is tried first WITHOUT Akari; only when Windows itself refuses, the tweaks that need
    it are left out. The report lists everything that was not proved here, and why.
    Windows Sandbox has no System Protection, so the restore point is replaced by a fake one:
    creating a real point has to be checked on a PC or a virtual machine.
.PARAMETER Modo
    App, Presets or Interface (preset Seguro through the window, see Invoke-InterfaceTest.ps1).
.PARAMETER CheckOnly
    Only tells whether this is Windows Sandbox (True/False).
#>
[CmdletBinding()]
param(
    [ValidateSet('App', 'Presets', 'Interface')]
    [string]$Modo = 'App',

    [switch]$CheckOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$InformationPreference = 'Continue'

function Test-AkariSandbox {
    # Built-in Sandbox user (RID 504, disabled on a normal PC) + the mapped folder of the .wsb
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $sid = [string][System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    return ([Environment]::UserName -eq 'WDAGUtilityAccount' -and $sid -match '^S-1-5-21-.+-504\z' -and [System.IO.Directory]::Exists('C:\Akari\repo'))
}

function ConvertTo-SandboxReportText {
    # Markdown of the batches done so far (no accents: this file is ASCII)
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Report,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$NotProved,
        [Parameter(Mandatory)][bool]$Finished
    )
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# Presets no Windows Sandbox')
    $lines.Add('')
    $lines.Add(('Windows {0}, {1}. Ponto de restauracao simulado (a Sandbox nao tem Protecao do Sistema).' -f [Environment]::OSVersion.Version, (Get-Date -Format 'yyyy-MM-dd HH:mm')))
    $lines.Add('')
    $bad = @($Report | Where-Object { $_.Falha -or @($_.ErrosAplicar).Count -gt 0 -or @($_.ErrosDesfazer).Count -gt 0 -or @($_.NaoVoltaram).Count -gt 0 })
    if (-not $Finished) { $lines.Add('**Resultado: INCOMPLETO** (o teste ainda esta rodando ou parou no meio)') }
    elseif ($bad.Count -gt 0) { $lines.Add(('**Resultado: FALHOU** em {0}' -f (@($bad | ForEach-Object { $_.Lote }) -join ', '))) }
    else {
        $done = @($Report | ForEach-Object { $_.Aplicados } | Sort-Object -Unique).Count
        $left = @($NotProved | ForEach-Object { $_.Lista }).Count
        $lines.Add(('**Resultado: OK**: {0} tweaks aplicados e desfeitos, com cada valor conferido no Windows. {1} nao foram provados aqui (listas abaixo)' -f $done, $left))
    }
    $lines.Add('')
    $lines.Add('| Lote | Itens | Aplicar | Ok | Pulados | Valores que mudaram | Desfazer | Nao voltaram |')
    $lines.Add('|---|---|---|---|---|---|---|---|')
    foreach ($r in $Report) { $lines.Add(('| {0} | {1} | {2} | {3} | {4} | {5} | {6} | {7} |' -f $r.Lote, $r.Itens, $r.Aplicar, $r.Ok, $r.Pulados, $r.Mudaram, $r.Desfazer, @($r.NaoVoltaram).Count)) }
    $groups = New-Object System.Collections.Generic.List[object]
    foreach ($r in $Report) {
        $groups.Add(@{ Titulo = $r.Lote + ': parou com erro'; Lista = @($r.Falha | Where-Object { $_ }) })
        $groups.Add(@{ Titulo = $r.Lote + ': erros ao aplicar'; Lista = @($r.ErrosAplicar) })
        $groups.Add(@{ Titulo = $r.Lote + ': erros ao desfazer'; Lista = @($r.ErrosDesfazer) })
        $groups.Add(@{ Titulo = $r.Lote + ': nao voltaram'; Lista = @($r.NaoVoltaram) })
    }
    foreach ($g in $NotProved) { $groups.Add(@{ Titulo = $g.Titulo; Lista = @($g.Lista) }) }
    foreach ($g in $groups) {
        if ($g.Lista.Count -eq 0) { continue }
        $lines.Add('')
        $lines.Add('## ' + $g.Titulo)
        $lines.Add('')
        foreach ($l in $g.Lista) { $lines.Add('- ' + $l) }
    }
    return (($lines -join "`r`n") + "`r`n")
}

function Get-SandboxSnapshot {
    # 'registry path|name', 'service|name' and 'state|id' (ps1 items with a detection script) -> text
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][object[]]$Tweak)
    $map = @{}
    foreach ($t in $Tweak) {
        if ($t.tipo -eq 'registry') {
            foreach ($e in $t.registry) {
                $v = Get-AkariRegistryValue -Path $e.path -Name $e.name
                $text = '(absent)'
                if ($v.Existe) { $text = '{0}:{1}' -f $v.Tipo, (@($v.Valor) -join ',') }
                $map[$e.path + '|' + $e.name] = $text
            }
        } elseif ($t.tipo -eq 'service') {
            foreach ($s in $t.servicos) {
                $v = Get-AkariServiceState -Name $s.nome
                $text = '(absent)'
                if ($v.Existe) { $text = [string]$v.Startup }
                $map['service|' + $s.nome] = $text
            }
        } elseif ($t.reversivel -and $t.PSObject.Properties['detect']) {
            # Without detect the state comes from the history of the app, not from Windows
            $v = @(Get-AkariTweakState -Tweak $t)[0]
            $map['state|' + $t.id] = '{0}/{1}' -f $v.Estado, $v.OpcaoAtiva
        }
    }
    return $map
}

$inside = Test-AkariSandbox
if ($CheckOnly) { return $inside }
if (-not $inside) { throw 'This script changes Windows for real and only runs inside Windows Sandbox. Use tests\sandbox\Start-AkariSandbox.ps1.' }

$exe = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$principal = New-Object System.Security.Principal.WindowsPrincipal([System.Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process -FilePath $exe -Verb RunAs -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -Modo {1}' -f $PSCommandPath, $Modo)
    return
}

# Program Files: the app refuses to run elevated from a folder other users can change
$appRoot = Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Akari'
foreach ($folder in 'src', 'config', 'i18n', 'assets') {
    [void][System.IO.Directory]::CreateDirectory($appRoot)
    Copy-Item -LiteralPath (Join-Path 'C:\Akari\repo' $folder) -Destination $appRoot -Recurse -Force
}

if ($Modo -eq 'App') {
    Start-Process -FilePath $exe -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -STA -File "{0}"' -f (Join-Path $appRoot 'src\main.ps1'))
    return
}

$out = 'C:\Akari\resultados'
if (-not [System.IO.Directory]::Exists($out)) { $out = [Environment]::GetFolderPath('Desktop') }
# The result of an older run must never pass for this one
foreach ($name in 'resultado.md', 'resultado.json', 'akari.log') { [System.IO.File]::Delete((Join-Path $out $name)) }

foreach ($module in 'Native', 'Settings', 'Log', 'I18n', 'Manifest', 'Backup', 'Engine', 'Async', 'Net', 'Stats', 'Winget', 'Nvidia', 'Diagnostico') {
    . (Join-Path $appRoot ('src\core\{0}.ps1' -f $module))
}
Initialize-AkariPath -AppRoot $appRoot
Initialize-AkariRuntime
Initialize-AkariLog
Initialize-AkariI18n -Language 'pt-BR'
$null = Import-AkariManifest -SystemInfo (Get-AkariSystemInfo)
$tweaks = @((Get-AkariManifest).Tweaks)

if ($Modo -eq 'Interface') {
    . (Join-Path $PSScriptRoot 'Invoke-InterfaceTest.ps1') -Main (Join-Path $appRoot 'src\main.ps1') -OutDir $out
    return
}

function New-AkariRestorePoint {
    # Fake point (see .DESCRIPTION)
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes nothing')]
    [CmdletBinding()]
    param([string]$Description)
    return [pscustomobject]@{ Ok = $true; Sequencia = 1; Descricao = $Description; JaExistiam = $true; BloqueadoPorPolitica = $false; Erro = $null; Simulado = $false }
}

# What Windows itself refuses in here, tried without Akari -> the tweaks that need it
$refused = @{}
$power = Start-Process -FilePath (Join-Path ([Environment]::SystemDirectory) 'powercfg.exe') -ArgumentList '/getactivescheme' -WindowStyle Hidden -Wait -PassThru
if ($power.ExitCode -ne 0) {
    foreach ($id in 'core-unparking', 'plano-energia-desempenho', 'energia-usb-suspensao-off', 'energia-pcie-aspm-off', 'energia-disco-sem-desligar', 'energia-opcoes-ocultas') {
        $refused[$id] = 'powercfg /getactivescheme falha sozinho, codigo {0}' -f $power.ExitCode
    }
}
try { $null = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -OperationTimeoutSec 15 -ErrorAction Stop }
catch { $refused['usb-hid-energia-off'] = 'a consulta WMI MSPower_DeviceEnable falha sozinha: {0}' -f $_.Exception.Message.Trim() }

$visible = @($tweaks | Where-Object { $_.Visivel -and -not $refused.ContainsKey([string]$_.id) })
$hidden = @($tweaks | Where-Object { -not $_.Visivel } | ForEach-Object { '{0} ({1})' -f $_.id, (@($_.Motivos) -join ', ') })
$blocked = @($tweaks | Where-Object { $_.Visivel -and $refused.ContainsKey([string]$_.id) } | ForEach-Object { '{0} ({1})' -f $_.id, $refused[[string]$_.id] })
$manual = @($visible | Where-Object { @('registry', 'service') -notcontains $_.tipo -and -not $_.PSObject.Properties['detect'] } | ForEach-Object { [string]$_.id })
$batches = [ordered]@{}
$inPreset = @{}
foreach ($preset in 'seguro', 'gamer', 'extremo') {
    $batches[$preset] = @(Get-AkariPresetItem -PresetId $preset | Where-Object { -not $refused.ContainsKey([string]$_.id) })
    foreach ($t in $batches[$preset]) { $inPreset[[string]$t.id] = $true }
}
$batches['outros'] = @($visible | Where-Object { -not $inPreset.ContainsKey([string]$_.id) })

$report = New-Object System.Collections.Generic.List[object]
$same = New-Object System.Collections.Generic.List[string]
$save = {
    param([bool]$Finished)
    $applied = @($report | ForEach-Object { $_.Aplicados })
    $notProved = @(
        @{ Titulo = 'Rodaram sem erro, mas sem deteccao: conferir a mao'; Lista = $manual }
        @{ Titulo = 'Nao testados: ja estavam assim na Sandbox'; Lista = @($same | Sort-Object -Unique | Where-Object { $applied -notcontains $_ }) }
        @{ Titulo = 'Nao testados: o Windows da Sandbox recusa, mesmo sem o Akari'; Lista = $blocked }
        @{ Titulo = 'Nao testados: esta Sandbox nao atende os requisitos'; Lista = $hidden }
    )
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText((Join-Path $out 'resultado.json'), (ConvertTo-Json -InputObject $report.ToArray() -Depth 5), $utf8)
    [System.IO.File]::WriteAllText((Join-Path $out 'resultado.md'), (ConvertTo-SandboxReportText -Report $report.ToArray() -NotProved $notProved -Finished $Finished), $utf8)
    Copy-Item -LiteralPath (Get-AkariLogFile) -Destination (Join-Path $out 'akari.log') -Force
}
foreach ($batch in @($batches.Keys)) {
    $items = @($batches[$batch])
    if ($items.Count -eq 0) { continue }
    $row = [pscustomobject]@{
        Lote = $batch; Itens = $items.Count; Aplicar = '-'; Ok = 0; Pulados = 0; ErrosAplicar = @(); Mudaram = 0; Desfazer = '-'; ErrosDesfazer = @(); NaoVoltaram = @(); Falha = $null; Aplicados = @()
    }
    $report.Add($row)
    try {
        $extra = @{ Opcoes = @{} }
        if ($batch -ne 'outros') { $extra['Preset'] = $batch }
        foreach ($t in $items) { if ($t.PSObject.Properties['opcoes']) { $extra.Opcoes[[string]$t.id] = [string]@($t.opcoes)[0].id } }
        $before = Get-SandboxSnapshot -Tweak $items
        Write-Information ('{0}: aplicando {1} itens...' -f $batch, $items.Count)
        $applied = Invoke-AkariTweakBatch -Tweak $items -Action Apply -CreateRestorePoint -Confirm:$false @extra
        $row.Aplicar = $applied.Status
        $row.Ok = $applied.Ok
        $row.Pulados = $applied.Pulado
        $row.ErrosAplicar = @($applied.Itens | Where-Object { $_.Status -eq 'erro' } | ForEach-Object { '{0}: {1}' -f $_.Id, $_.Erro })
        $row.Aplicados = @($applied.Itens | Where-Object { $_.Status -eq 'ok' -and $manual -notcontains $_.Id } | ForEach-Object { $_.Id })
        $skipped = @($applied.Itens | Where-Object { $_.Status -eq 'pulado' } | ForEach-Object { $_.Id })
        foreach ($id in $skipped) { $same.Add($id) }
        $after = Get-SandboxSnapshot -Tweak $items
        $row.Mudaram = @($before.Keys | Where-Object { $before[$_] -cne $after[$_] }).Count
        Write-Information ('{0}: desfazendo...' -f $batch)
        $undone = Invoke-AkariTweakBatch -Tweak @($items | Where-Object { $skipped -notcontains $_.id }) -Action Undo -Confirm:$false
        $row.Desfazer = $undone.Status
        $row.ErrosDesfazer = @($undone.Itens | Where-Object { $_.Status -eq 'erro' } | ForEach-Object { '{0}: {1}' -f $_.Id, $_.Erro })
        $end = Get-SandboxSnapshot -Tweak $items
        $row.NaoVoltaram = @($before.Keys | Sort-Object | Where-Object { $before[$_] -cne $end[$_] } | ForEach-Object { '{0}: {1} -> {2}' -f $_, $before[$_], $end[$_] })
    } catch {
        $row.Falha = '{0} (linha {1})' -f $_.Exception.Message, $_.InvocationInfo.ScriptLineNumber
    }
    & $save $false
}
& $save $true
Write-Information ($report | Format-Table Lote, Itens, Aplicar, Ok, Pulados, Mudaram, Desfazer -AutoSize | Out-String)
Write-Information ('Resultado em {0}. Pode fechar a Sandbox.' -f $out)
# The output of this script goes to logon.log: this is what a person sees in the Sandbox
Start-Process -FilePath (Join-Path ([Environment]::SystemDirectory) 'notepad.exe') -ArgumentList ('"{0}"' -f (Join-Path $out 'resultado.md'))
