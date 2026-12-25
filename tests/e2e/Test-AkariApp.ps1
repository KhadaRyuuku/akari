#Requires -Version 5.1
<#
.SYNOPSIS
    Opens the real app in -NoElevate -DryRun, walks through the eight pages and checks the log.
.DESCRIPTION
    Uses a temporary data folder and never applies anything (-DryRun). The window is driven from
    outside by UI Automation: selects each sidebar item, waits for the page, photographs the
    window (PrintWindow, also when it is covered) and, at the end, closes it normally and reads
    the log. Only the process started here is closed. Throws when a page does not open, the log
    has an ERRO line or is missing, or the exit code is not 0; the temporary data folder is then
    kept for a look (its path is in the message) and removed otherwise.
.PARAMETER OutDir
    Folder of the photos. Default TestResults\app.
.PARAMETER Width
    Window width (saved in the temporary settings.json before the start).
.PARAMETER Height
    Window height.
.PARAMETER Vidro
    Glass intensity, 0 to 100.
.PARAMETER Idioma
    pt-BR or en.
.OUTPUTS
    { AbriuEmMs; Paginas ({ Pagina; Abriu; Ms; Foto }); Avisos; Log; Saida }
.EXAMPLE
    powershell -NoProfile -STA -File tests\e2e\Test-AkariApp.ps1 -Width 900 -Height 600 -Vidro 0
#>
[CmdletBinding()]
param(
    [string]$OutDir,

    [ValidateRange(900, 3000)]
    [int]$Width = 1100,

    [ValidateRange(600, 2000)]
    [int]$Height = 700,

    [ValidateRange(0, 100)]
    [int]$Vidro = 60,

    [ValidateSet('pt-BR', 'en')]
    [string]$Idioma = 'pt-BR'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $OutDir) { $OutDir = Join-Path $repo 'TestResults\app' }
[void][System.IO.Directory]::CreateDirectory($OutDir)
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing
if (-not ('AkariE2E.Native' -as [type])) {
    Add-Type -Namespace AkariE2E -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdc, uint flags);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
'@
}
[void][AkariE2E.Native]::SetProcessDPIAware()

$data = Join-Path ([System.IO.Path]::GetTempPath()) ('akari-app-' + [guid]::NewGuid().ToString('N'))
[void][System.IO.Directory]::CreateDirectory($data)
$settings = [ordered]@{ vidro = $Vidro; idioma = $Idioma; checarAtualizacoes = $false; janela = [ordered]@{ largura = $Width; altura = $Height; maximizada = $false } }
[System.IO.File]::WriteAllText((Join-Path $data 'settings.json'), (ConvertTo-Json -InputObject $settings), (New-Object System.Text.UTF8Encoding($false)))

function Save-AkariWindowPhoto {
    # PNG of a window by handle
    [CmdletBinding()]
    param([Parameter(Mandatory)][IntPtr]$Handle, [Parameter(Mandatory)][string]$Path)
    $r = New-Object AkariE2E.Native+RECT
    [void][AkariE2E.Native]::GetWindowRect($Handle, [ref]$r)
    $bmp = New-Object System.Drawing.Bitmap(($r.Right - $r.Left), ($r.Bottom - $r.Top))
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $hdc = $g.GetHdc()
    [void][AkariE2E.Native]::PrintWindow($Handle, $hdc, 2)
    $g.ReleaseHdc($hdc)
    $g.Dispose()
    $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

$exe = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$arguments = '-NoProfile -ExecutionPolicy Bypass -STA -File "{0}" -NoElevate -DryRun -DataRoot "{1}"' -f (Join-Path $repo 'src\main.ps1'), $data
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$process = Start-Process -FilePath $exe -ArgumentList $arguments -WindowStyle Hidden -PassThru
$pages = New-Object System.Collections.Generic.List[object]
$opened = $null
$exit = $null
try {
    $byProcess = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $process.Id)
    $window = $null
    $nav = $null
    while ($clock.Elapsed.TotalSeconds -lt 20 -and $null -eq $nav) {
        if ($process.HasExited) { throw ('the app closed by itself, exit code {0}' -f $process.ExitCode) }
        foreach ($w in [System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, $byProcess)) {
            $nav = $w.FindFirst([System.Windows.Automation.TreeScope]::Descendants, (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::AutomationIdProperty, 'Painel')))
            if ($null -ne $nav) { $window = $w; break }
        }
        if ($null -eq $nav) { Start-Sleep -Milliseconds 50 }
    }
    if ($null -eq $window) { throw ('the main window did not open in 20 s; windows of the process: {0}' -f (@([System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, $byProcess) | ForEach-Object { $_.Current.Name + ' / ' + (@($_.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) | ForEach-Object { $_.Current.Name }) -join ', ') }) -join '; ')) }
    $opened = [int]$clock.ElapsedMilliseconds
    $handle = [IntPtr]$window.Current.NativeWindowHandle

    foreach ($page in 'Painel', 'Diagnostico', 'Tweaks', 'Apps', 'Gpu', 'Scripts', 'Backup', 'Log', 'Config') {
        $item = $window.FindFirst([System.Windows.Automation.TreeScope]::Descendants, (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::AutomationIdProperty, $page)))
        $t = [System.Diagnostics.Stopwatch]::StartNew()
        $item.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
        # (AutomationId is the Uid of the sidebar item.) The page root is a UserControl of the page host: some named element of the page must exist
        $found = $false
        while ($t.Elapsed.TotalSeconds -lt 5 -and -not $found) {
            foreach ($e in $window.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
                if ([string]$e.Current.AutomationId -like ($page + '_*')) { $found = $true; break }
            }
            if (-not $found) { Start-Sleep -Milliseconds 100 }
        }
        $shown = [int]$t.ElapsedMilliseconds
        Start-Sleep -Milliseconds 2500
        $photo = Join-Path $OutDir ('{0}-{1}x{2}-v{3}-{4}.png' -f $page.ToLowerInvariant(), $Width, $Height, $Vidro, $Idioma)
        Save-AkariWindowPhoto -Handle $handle -Path $photo
        $pages.Add([pscustomobject]@{ Pagina = $page; Abriu = $found; Ms = $shown; Foto = $photo })
    }
    $window.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close()
    if ($process.WaitForExit(10000)) { $exit = $process.ExitCode }
} finally {
    if (-not $process.HasExited) { $process.Kill() }
}

$lines = @(Get-ChildItem -LiteralPath $data -Recurse -File -Filter *.log | ForEach-Object { [System.IO.File]::ReadAllLines($_.FullName, [System.Text.Encoding]::UTF8) })
$problems = @(
    $pages | Where-Object { -not $_.Abriu } | ForEach-Object { 'page {0} did not open' -f $_.Pagina }
    if ($lines.Count -eq 0) { 'the app wrote no log' }
    $lines | Where-Object { $_ -cmatch '\sERRO\s' }
    if ($exit -ne 0) { 'exit code {0}' -f $exit }
)
if ($problems.Count -gt 0) { throw ('{0} (data kept in {1})' -f ($problems -join '; '), $data) }
[System.IO.Directory]::Delete($data, $true)
[pscustomobject]@{
    AbriuEmMs = $opened
    Paginas   = $pages.ToArray()
    Avisos    = @($lines | Where-Object { $_ -cmatch '\sAVISO\s' })
    Log       = $lines
    Saida     = $exit
}
