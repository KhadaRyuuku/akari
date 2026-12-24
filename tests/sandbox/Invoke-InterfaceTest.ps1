#Requires -Version 5.1
<#
.SYNOPSIS
    Applies the Seguro preset and undoes it by clicking in the real window, inside Windows Sandbox.
.DESCRIPTION
    Called only by Invoke-InSandbox.ps1 -Modo Interface, in its scope (engine loaded, Sandbox
    confirmed). Panel -> Aplicar -> confirm -> result; Backup -> Desfazer tudo -> confirm -> result.
    The Sandbox has no System Protection: the first apply asks for the restore point, as the app
    suggests, and has to stop without changing anything; the second one goes without the point.
    Between the steps it reads the registry, the services and the detected states from Windows, not
    from the app. "Desfazer tudo" also lists what was already in place before the test: those items
    must come unticked. Writes interface.md, the photos and the log of the app.
.PARAMETER Main
    src\main.ps1 of the copy in Program Files.
.PARAMETER OutDir
    Results folder.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Main,
    [Parameter(Mandatory)][string]$OutDir
)

if (-not (Test-AkariSandbox)) { throw 'only runs inside Windows Sandbox' }
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms
$ae = [System.Windows.Automation.AutomationElement]
$below = [System.Windows.Automation.TreeScope]::Descendants

function Wait-SandboxElement {
    # First enabled element with this AutomationId in the windows of the app
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Id, [int]$Seconds = 30)
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $byProcess = New-Object System.Windows.Automation.PropertyCondition($ae::ProcessIdProperty, $app.Id)
    $byId = New-Object System.Windows.Automation.PropertyCondition($ae::AutomationIdProperty, $Id)
    while ($clock.Elapsed.TotalSeconds -lt $Seconds) {
        if ($app.HasExited) { throw ('the app closed by itself, exit code {0}' -f $app.ExitCode) }
        foreach ($w in $ae::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, $byProcess)) {
            $e = $w.FindFirst($below, $byId)
            if ($null -ne $e -and $e.Current.IsEnabled) { return $e }
        }
        Start-Sleep -Milliseconds 200
    }
    throw ('{0} did not show up in {1} s' -f $Id, $Seconds)
}

function Save-SandboxPhoto {
    # PNG of the Sandbox screen
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    Start-Sleep -Milliseconds 700
    $area = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap($area.Width, $area.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($area.Location, [System.Drawing.Point]::Empty, $area.Size)
    $g.Dispose()
    $bmp.Save((Join-Path $OutDir ('interface-{0}.png' -f $Name)), [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

function Invoke-SandboxClick {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Id, [int]$Seconds = 30)
    (Wait-SandboxElement -Id $Id -Seconds $Seconds).GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
}

function Clear-SandboxPoint {
    # Unticks "create a restore point" in the confirmation
    [CmdletBinding()]
    param()
    $box = (Wait-SandboxElement -Id 'DlgConfirmApply_Ponto').GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern)
    if ($box.Current.ToggleState -eq [System.Windows.Automation.ToggleState]::On) { $box.Toggle() }
}

function Read-SandboxResult {
    # Title and text of the result dialog, then closes it
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Photo)
    $null = Wait-SandboxElement -Id 'DlgResult_Close' -Seconds 150
    Save-SandboxPhoto -Name $Photo
    $title = (Wait-SandboxElement -Id 'DlgResult_Title').Current.Name
    $text = (Wait-SandboxElement -Id 'DlgResult_Text').Current.Name
    Invoke-SandboxClick -Id 'DlgResult_Close'
    return ('{0}: {1}' -f $title, $text)
}

$items = @(Get-AkariPresetItem -PresetId 'seguro')
# The ones with an undo: a cleanup deletes files and has none
$names = @($items | Where-Object { $_.reversivel } | ForEach-Object { Get-AkariText -Key ([string]$_.nome) })
$before = Get-SandboxSnapshot -Tweak $items
$lines = New-Object System.Collections.Generic.List[string]
$lines.Add('# Preset Seguro pela interface, no Windows Sandbox')
$lines.Add('')
$app = Start-Process -FilePath $exe -WindowStyle Hidden -PassThru -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -STA -File "{0}" -Language pt-BR' -f $Main)
$problem = $null
try {
    Write-Information 'interface: aplicando...'
    (Wait-SandboxElement -Id 'Painel' -Seconds 60).GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    # The first "aplicar" button of the page is the one of the Seguro card
    Invoke-SandboxClick -Id 'aplicar'
    $null = Wait-SandboxElement -Id 'DlgConfirmApply_Confirm'
    Save-SandboxPhoto -Name '1-confirmar'
    Invoke-SandboxClick -Id 'DlgConfirmApply_Confirm'
    $refused = Read-SandboxResult -Photo '2-sem-ponto'
    $lines.Add('- Aplicar com ponto de restauracao, que a Sandbox nao cria: ' + $refused)
    $now = Get-SandboxSnapshot -Tweak $items
    $touched = @($before.Keys | Where-Object { $before[$_] -cne $now[$_] })
    if ($touched.Count -gt 0) { throw ('changed without the restore point: {0}' -f ($touched -join ', ')) }
    if ($refused -notlike ((Get-AkariText -Key 'dlg.resultado.erro.titulo') + '*')) { throw 'the apply went on without the restore point' }

    Invoke-SandboxClick -Id 'aplicar'
    $null = Wait-SandboxElement -Id 'DlgConfirmApply_Confirm'
    Clear-SandboxPoint
    Invoke-SandboxClick -Id 'DlgConfirmApply_Confirm'
    $lines.Add('- Aplicar sem o ponto: ' + (Read-SandboxResult -Photo '3-aplicado'))
    $after = Get-SandboxSnapshot -Tweak $items
    $changed = @($before.Keys | Where-Object { $before[$_] -cne $after[$_] }).Count
    $off = @(Get-AkariTweakState -Tweak $items | Where-Object { $_.Estado -ne 'aplicado' } | ForEach-Object { '{0} ({1})' -f $_.Id, $_.Estado })
    $lines.Add(('- No Windows, depois de aplicar: {0} valores mudaram, {1} de {2} itens aplicados' -f $changed, ($items.Count - $off.Count), $items.Count))
    if ($off.Count -gt 0) { throw ('not applied: {0}' -f ($off -join ', ')) }

    Write-Information 'interface: desfazendo...'
    (Wait-SandboxElement -Id 'Backup').GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    Invoke-SandboxClick -Id 'Backup_DesfazerTudo'
    $null = Wait-SandboxElement -Id 'DlgConfirmApply_Confirm' -Seconds 60
    # The list itself has no automation element: the check boxes of the window, except the restore point one
    $window = $ae::FromHandle([IntPtr](Get-Process -Id $app.Id).MainWindowHandle)
    $boxes = @($window.FindAll($below, (New-Object System.Windows.Automation.PropertyCondition($ae::ControlTypeProperty, [System.Windows.Automation.ControlType]::CheckBox))) | Where-Object { $_.Current.AutomationId -ne 'DlgConfirmApply_Ponto' })
    $listed = @($boxes | ForEach-Object { $_.Current.Name })
    $missing = @($names | Where-Object { $listed -notcontains $_ })
    if ($missing.Count -gt 0) { throw ('Desfazer tudo did not list: {0}' -f ($missing -join ', ')) }
    $others = @($boxes | Where-Object { $names -notcontains $_.Current.Name })
    $on = @($boxes | Where-Object { $_.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Current.ToggleState -eq [System.Windows.Automation.ToggleState]::On } | ForEach-Object { $_.Current.Name })
    if ((@($on | Sort-Object) -join '|') -cne (@($names | Sort-Object) -join '|')) { throw ('ticked in Desfazer tudo: {0}' -f ($on -join ', ')) }
    $lines.Add(('- Desfazer tudo listou os {0} itens do preset que tem desfazer e mais {1} que ja estavam assim antes, desmarcados: {2}' -f $names.Count, $others.Count, (@($others | ForEach-Object { $_.Current.Name }) -join ', ')))
    Clear-SandboxPoint
    Save-SandboxPhoto -Name '4-desfazer'
    Invoke-SandboxClick -Id 'DlgConfirmApply_Confirm'
    $lines.Add('- Desfazer: ' + (Read-SandboxResult -Photo '5-desfeito'))
    $end = Get-SandboxSnapshot -Tweak $items
    $left = @($before.Keys | Sort-Object | Where-Object { $before[$_] -cne $end[$_] } | ForEach-Object { '{0}: {1} -> {2}' -f $_, $before[$_], $end[$_] })
    $lines.Add(('- No Windows, depois de desfazer: {0} valores diferentes do inicio' -f $left.Count))
    if ($changed -eq 0) { throw 'the apply changed nothing in Windows' }
    if ($left.Count -gt 0) { throw ('not back: {0}' -f ($left -join '; ')) }
} catch {
    $problem = '{0} (linha {1})' -f $_.Exception.Message, $_.InvocationInfo.ScriptLineNumber
    Save-SandboxPhoto -Name 'erro'
} finally {
    if (-not $app.HasExited) { $app.Kill() }
}
$log = @(Get-ChildItem -LiteralPath (Split-Path -Parent (Get-AkariLogFile)) -Filter *.log | ForEach-Object { [System.IO.File]::ReadAllLines($_.FullName, [System.Text.Encoding]::UTF8) })
# The failed restore point is expected (see .DESCRIPTION)
$point = (Get-AkariText -Key 'log.msg.ponto.falhou' -Arguments @('')).Trim()
$errors = @($log | Where-Object { $_ -cmatch '\sERRO\s' -and -not $_.Contains($point) })
if (-not $problem -and $errors.Count -gt 0) { $problem = 'the log has ERRO lines' }
$lines.Add('')
if ($problem) { $lines.Add('**Resultado: FALHOU**: ' + $problem) } else { $lines.Add('**Resultado: OK**') }
foreach ($e in $errors) { $lines.Add('- ' + $e) }
$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllLines((Join-Path $OutDir 'interface.md'), $lines, $utf8)
[System.IO.File]::WriteAllLines((Join-Path $OutDir 'akari.log'), [string[]]$log, $utf8)
Write-Information ($lines -join [Environment]::NewLine)
