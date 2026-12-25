<#
.SYNOPSIS
    Renders a page with tests/_lib/AkariRender.ps1 and saves it side by side with its design PNG.
.DESCRIPTION
    Development helper (never shipped). Writes docs/screens/<page>-comparacao.png: the design
    reference on the left, the rendered XAML (MainWindow + page) on the right, each with a caption
    line, and the pixel match from Compare-AkariPng in the right caption.
    Sample data: when tests/ui/render/<Page>.Setup.ps1 exists, it must return a scriptblock
    (param($root, $pageRoot)) that fills the page before the snapshot.
    Run in Windows PowerShell 5.1 with -STA (WPF):
        powershell -NoProfile -STA -File build\New-AkariScreenComparison.ps1 -Page Painel
.PARAMETER Page
    Painel, Diagnostico, Tweaks, Apps, Gpu, Scripts, Backup, Log or Config.
.PARAMETER Compact
    Tweaks at 900x600 (design 09-tweaks-900x600), saved as tweaks-900x600-comparacao.png.
.PARAMETER OutDir
    Output folder. Default docs/screens.
.OUTPUTS
    PSCustomObject with Path, Similarity, Render and Design.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Painel', 'Diagnostico', 'Tweaks', 'Apps', 'Gpu', 'Scripts', 'Backup', 'Log', 'Config')]
    [string]$Page,

    [switch]$Compact,

    [string]$OutDir
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $OutDir) { $OutDir = Join-Path $repoRoot 'docs\screens' }
$OutDir = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($OutDir)
if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA) {
    throw 'Run with powershell.exe -STA (WPF needs an STA thread).'
}
. (Join-Path $repoRoot 'tests\_lib\AkariRender.ps1')

$setup = $null
$setupFile = Join-Path $repoRoot ('tests\ui\render\{0}.Setup.ps1' -f $Page)
if (Test-Path -LiteralPath $setupFile -PathType Leaf) {
    $setup = & $setupFile
    if ($setup -isnot [scriptblock]) { throw ('{0} must return a scriptblock.' -f $setupFile) }
}

$compare = Invoke-AkariRenderCompare -Page $Page -Compact:$Compact -Setup $setup

function Read-AkariComparisonImage {
    param([Parameter(Mandatory)][string]$Path)
    $bitmap = [System.Windows.Media.Imaging.BitmapImage]::new()
    $bitmap.BeginInit()
    $bitmap.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
    $bitmap.UriSource = [Uri]::new([System.IO.Path]::GetFullPath($Path))
    $bitmap.EndInit()
    $bitmap.Freeze()
    return $bitmap
}

$left = Read-AkariComparisonImage -Path $compare.Design
$right = Read-AkariComparisonImage -Path $compare.Render
$gap = 24
$caption = 36
$width = [int]($left.PixelWidth + $gap + $right.PixelWidth)
$height = [int]($caption + [Math]::Max($left.PixelHeight, $right.PixelHeight))

$inv = [Globalization.CultureInfo]::InvariantCulture
$similarity = $null
$designName = 'design/png/' + [System.IO.Path]::GetFileName($compare.Design)
if ($compare.SameSize) {
    $similarity = (100.0 - [double]$compare.Percent) / 100.0
    $renderName = [string]::Format($inv, 'render: MainWindow.xaml + pages/{0}.xaml  -  {1:N1}% of pixels match the design', $Page, ($similarity * 100))
} else {
    $renderName = [string]::Format($inv, 'render: pages/{0}.xaml  -  size differs (design {1}x{2}, render {3}x{4})', $Page, $left.PixelWidth, $left.PixelHeight, $right.PixelWidth, $right.PixelHeight)
}

$visual = [System.Windows.Media.DrawingVisual]::new()
$dc = $visual.RenderOpen()
try {
    $dc.DrawRectangle([System.Windows.Media.Brushes]::Black, $null, [System.Windows.Rect]::new(0, 0, $width, $height))
    $face = [System.Windows.Media.Typeface]::new('Segoe UI')
    $gray = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.Color]::FromRgb(0xC8, 0xC8, 0xCC))
    foreach ($item in @(@($designName, 0), @($renderName, ($left.PixelWidth + $gap)))) {
        $text = [System.Windows.Media.FormattedText]::new([string]$item[0], [Globalization.CultureInfo]::InvariantCulture, [System.Windows.FlowDirection]::LeftToRight, $face, 14, $gray)
        $dc.DrawText($text, [System.Windows.Point]::new([double]$item[1] + 4, 9))
    }
    $dc.DrawImage($left, [System.Windows.Rect]::new(0, $caption, $left.PixelWidth, $left.PixelHeight))
    $dc.DrawImage($right, [System.Windows.Rect]::new($left.PixelWidth + $gap, $caption, $right.PixelWidth, $right.PixelHeight))
} finally { $dc.Close() }

$target = [System.Windows.Media.Imaging.RenderTargetBitmap]::new($width, $height, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
$target.Render($visual)
$encoder = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
$encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($target))

$fileName = $Page.ToLowerInvariant() + '-comparacao.png'
if ($Compact) { $fileName = 'tweaks-900x600-comparacao.png' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$out = Join-Path ([System.IO.Path]::GetFullPath($OutDir)) $fileName
$stream = [System.IO.File]::Create($out)
try { $encoder.Save($stream) } finally { $stream.Dispose() }

[pscustomobject]@{ Path = $out; Similarity = $similarity; Render = $compare.Render; Design = $compare.Design }
