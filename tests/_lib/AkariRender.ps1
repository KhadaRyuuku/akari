#Requires -Version 5.1
<#
.SYNOPSIS
    Development helper: renders Akari XAML (MainWindow + page, a page alone or a
    dialog) to PNG with RenderTargetBitmap and compares it with design/png/*.png.

.DESCRIPTION
    Never used by the app. Needs an STA thread (powershell.exe is STA by default).
    The theme and the i18n strings are merged into Application.Current.Resources
    the same way main.ps1 does, so StaticResource / DynamicResource resolve.
    Page controllers do NOT run: the render shows the XAML as authored (empty
    states, design-time text). Use -Setup to fill sample rows for a visual check
    (sample data lives only in the caller, never in src/).

.EXAMPLE
    powershell.exe -NoProfile -STA -Command ". .\tests\_lib\AkariRender.ps1; Invoke-AkariRenderCompare -Page Tweaks"
    Renders MainWindow + Tweaks at 1100x700, compares with design/png/02-tweaks.png and
    writes TestResults/render/02-tweaks.png and 02-tweaks.diff.png.

.EXAMPLE
    . .\tests\_lib\AkariRender.ps1
    Export-AkariXamlPng -Path .\src\ui\dialogs\ConfirmApply.xaml -OutFile .\TestResults\render\confirm.png -Width 1100 -Height 700
#>

Set-StrictMode -Version Latest

function Get-AkariRenderRepoRoot {
    <#
    .SYNOPSIS
        Repository root (two levels above tests/_lib).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
}

function Initialize-AkariRenderHost {
    <#
    .SYNOPSIS
        Creates (or reuses) the WPF Application and merges Theme.xaml + the strings of -Language.
    .PARAMETER RepoRoot
        Repository root. Defaults to the parent of tests/.
    .PARAMETER Language
        pt-BR or en. <lang>.json is merged with <lang>.manifest.json when it exists.
    #>
    [CmdletBinding()]
    param(
        [string]$RepoRoot = (Get-AkariRenderRepoRoot),

        [ValidateSet('pt-BR', 'en')]
        [string]$Language = 'pt-BR'
    )
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
    if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA) {
        throw 'Rendering WPF needs an STA thread: use powershell.exe (STA by default) or -STA.'
    }
    $app = [System.Windows.Application]::Current
    if ($null -eq $app) {
        $app = [System.Windows.Application]::new()
        $app.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown
    }
    $themePath = Join-Path $RepoRoot 'src\ui\Theme.xaml'
    if (-not $app.Resources.Contains('Akari.TestHost')) {
        $theme = [System.Windows.Markup.XamlReader]::Parse([System.IO.File]::ReadAllText($themePath, [System.Text.Encoding]::UTF8))
        $app.Resources.MergedDictionaries.Add($theme)
        $app.Resources.Add('Akari.TestHost', [string]'')
    }
    if ([string]$app.Resources['Akari.TestHost'] -ne $Language) {
        $dict = [System.Windows.ResourceDictionary]::new()
        foreach ($name in @("$Language.json", "$Language.manifest.json")) {
            $p = Join-Path $RepoRoot ('i18n\' + $name)
            if (-not (Test-Path -LiteralPath $p)) { continue }
            $obj = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8))
            foreach ($prop in $obj.PSObject.Properties) { $dict[$prop.Name] = [string]$prop.Value }
        }
        # Replace the previous string dictionary (the one that has nav.inicio)
        $old = @($app.Resources.MergedDictionaries | Where-Object { $_.Contains('nav.inicio') })
        foreach ($o in $old) { [void]$app.Resources.MergedDictionaries.Remove($o) }
        $app.Resources.MergedDictionaries.Add($dict)
        $app.Resources['Akari.TestHost'] = [string]$Language
    }
    return $app
}

function Wait-AkariRenderSettle {
    <#
    .SYNOPSIS
        Hosts an element off screen for a while so animations run, then detaches it and lays it out again.
    .PARAMETER Element
        Element to host (it must have no parent).
    .PARAMETER Milliseconds
        How long to pump the dispatcher.
    .PARAMETER Size
        Size to measure and arrange after detaching.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Windows.FrameworkElement]$Element,

        [Parameter(Mandatory)]
        [int]$Milliseconds,

        [Parameter(Mandatory)]
        [System.Windows.Size]$Size
    )
    $window = [System.Windows.Window]::new()
    $window.WindowStyle = [System.Windows.WindowStyle]::None
    $window.ShowInTaskbar = $false
    $window.ShowActivated = $false
    $window.Left = -32000
    $window.Top = -32000
    $window.SizeToContent = [System.Windows.SizeToContent]::WidthAndHeight
    $window.Content = $Element
    try {
        $window.Show()
        $script:AkariRenderFrame = [System.Windows.Threading.DispatcherFrame]::new()
        $script:AkariRenderTimer = [System.Windows.Threading.DispatcherTimer]::new()
        $script:AkariRenderTimer.Interval = [TimeSpan]::FromMilliseconds($Milliseconds)
        $script:AkariRenderTimer.Add_Tick({
                $script:AkariRenderTimer.Stop()
                $script:AkariRenderFrame.Continue = $false
            })
        $script:AkariRenderTimer.Start()
        [System.Windows.Threading.Dispatcher]::PushFrame($script:AkariRenderFrame)
    } finally {
        $window.Content = $null
        $window.Close()
    }
    $Element.Measure($Size)
    $Element.Arrange([System.Windows.Rect]::new($Size))
    $Element.UpdateLayout()
}

function Export-AkariXamlPng {
    <#
    .SYNOPSIS
        Renders a XAML file to a PNG of -Width x -Height pixels (96 DPI).
    .DESCRIPTION
        A Window root is rendered through its Content inside a frame that imitates the
        window (B.WindowFallback background, B.Border border, R.Window corners), like
        the design export. With -Page and a MainWindow root, src/ui/pages/<Page>.xaml is
        placed in Main_PageHost first. A UserControl or any other root is rendered inside
        the same frame.
    .PARAMETER Path
        XAML file to render.
    .PARAMETER OutFile
        PNG to write (folders are created).
    .PARAMETER Width
        Pixel width. Default 1100.
    .PARAMETER Height
        Pixel height. Default 700.
    .PARAMETER Page
        Page to insert in Main_PageHost when Path is MainWindow.xaml.
    .PARAMETER Language
        Strings to use: pt-BR (default) or en.
    .PARAMETER Setup
        Optional scriptblock called with the loaded root (and the page root, if any)
        before layout; use it to fill sample rows in development.
    .PARAMETER SettleMilliseconds
        When above 0, the frame is hosted for this long in a borderless window placed off
        screen (never activated, not in the taskbar) so Loaded events and trigger animations
        (toggle knob, fades) reach their final state before the snapshot. 0 = static layout only.
    .OUTPUTS
        System.IO.FileInfo of the PNG.
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory)]
        [ValidateScript({ Test-Path -LiteralPath $_ -PathType Leaf })]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$OutFile,

        [ValidateRange(100, 4000)]
        [int]$Width = 1100,

        [ValidateRange(100, 4000)]
        [int]$Height = 700,

        [ValidateSet('Painel', 'Diagnostico', 'Tweaks', 'Apps', 'Gpu', 'Scripts', 'Backup', 'Log', 'Config')]
        [string]$Page,

        [ValidateSet('pt-BR', 'en')]
        [string]$Language = 'pt-BR',

        [scriptblock]$Setup,

        [ValidateRange(0, 5000)]
        [int]$SettleMilliseconds = 0
    )
    $repoRoot = Get-AkariRenderRepoRoot
    $app = Initialize-AkariRenderHost -RepoRoot $repoRoot -Language $Language
    $root = [System.Windows.Markup.XamlReader]::Parse([System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $Path).ProviderPath, [System.Text.Encoding]::UTF8))

    $pageRoot = $null
    if ($Page) {
        $hostControl = $null
        if ($root -is [System.Windows.FrameworkElement]) { $hostControl = $root.FindName('Main_PageHost') }
        if ($null -eq $hostControl) { throw '-Page needs a root with a Main_PageHost element (src/ui/MainWindow.xaml).' }
        $pagePath = Join-Path $repoRoot ('src\ui\pages\' + $Page + '.xaml')
        $pageRoot = [System.Windows.Markup.XamlReader]::Parse([System.IO.File]::ReadAllText($pagePath, [System.Text.Encoding]::UTF8))
        $hostControl.Content = $pageRoot
    }
    if ($Setup) { & $Setup $root $pageRoot }

    $content = $root
    if ($root -is [System.Windows.Window]) {
        $content = $root.Content
        $root.Content = $null
    }
    $frame = [System.Windows.Controls.Border]::new()
    $frame.Width = $Width
    $frame.Height = $Height
    $frame.Background = $app.Resources['B.WindowFallback']
    $frame.BorderBrush = $app.Resources['B.Border']
    $frame.BorderThickness = [System.Windows.Thickness]::new(1)
    $frame.CornerRadius = $app.Resources['R.Window']
    $frame.ClipToBounds = $true
    $frame.Child = $content

    $size = [System.Windows.Size]::new($Width, $Height)
    $frame.Measure($size)
    $frame.Arrange([System.Windows.Rect]::new($size))
    $frame.UpdateLayout()
    # Let bindings and deferred layout run before the snapshot
    $frame.Dispatcher.Invoke([System.Action] {}, [System.Windows.Threading.DispatcherPriority]::ContextIdle)
    if ($SettleMilliseconds -gt 0) { Wait-AkariRenderSettle -Element $frame -Milliseconds $SettleMilliseconds -Size $size }

    $bitmap = [System.Windows.Media.Imaging.RenderTargetBitmap]::new($Width, $Height, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($frame)
    $encoder = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
    $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bitmap))

    $full = [System.IO.Path]::GetFullPath($OutFile)
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $full) | Out-Null
    $stream = [System.IO.File]::Create($full)
    try { $encoder.Save($stream) } finally { $stream.Dispose() }
    return (Get-Item -LiteralPath $full)
}

function Read-AkariPngPixel {
    <#
    .SYNOPSIS
        Decodes a PNG into Bgra32 bytes. Returns @{ Width; Height; Stride; Pixels }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    $stream = [System.IO.File]::OpenRead((Resolve-Path -LiteralPath $Path).ProviderPath)
    try {
        $decoder = [System.Windows.Media.Imaging.BitmapDecoder]::Create($stream, [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
        $source = [System.Windows.Media.Imaging.FormatConvertedBitmap]::new($decoder.Frames[0], [System.Windows.Media.PixelFormats]::Bgra32, $null, 0)
        $stride = $source.PixelWidth * 4
        $pixels = New-Object byte[] ($stride * $source.PixelHeight)
        $source.CopyPixels($pixels, $stride, 0)
        return [pscustomobject]@{ Width = $source.PixelWidth; Height = $source.PixelHeight; Stride = $stride; Pixels = $pixels }
    } finally {
        $stream.Dispose()
    }
}

function Compare-AkariPng {
    <#
    .SYNOPSIS
        Compares two PNGs pixel by pixel. Optionally writes a diff image.
    .PARAMETER Expected
        Reference image (for example design/png/02-tweaks.png).
    .PARAMETER Actual
        Rendered image.
    .PARAMETER Tolerance
        Maximum difference per channel (0-255) that still counts as equal. Default 24
        (absorbs font hinting and blur differences).
    .PARAMETER DiffFile
        When given, writes a PNG where different pixels are red over a dimmed copy of Actual.
    .OUTPUTS
        PSCustomObject: Width, Height, DifferentPixels, Percent, SameSize, DiffFile.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Expected,

        [Parameter(Mandatory)]
        [string]$Actual,

        [ValidateRange(0, 255)]
        [int]$Tolerance = 24,

        [string]$DiffFile
    )
    Add-Type -AssemblyName PresentationCore, WindowsBase
    $a = Read-AkariPngPixel -Path $Expected
    $b = Read-AkariPngPixel -Path $Actual
    if ($a.Width -ne $b.Width -or $a.Height -ne $b.Height) {
        return [pscustomobject]@{ Width = $b.Width; Height = $b.Height; DifferentPixels = $b.Width * $b.Height; Percent = 100.0; SameSize = $false; DiffFile = $null }
    }
    $pa = $a.Pixels
    $pb = $b.Pixels
    $diff = New-Object byte[] $pb.Length
    $count = 0
    for ($i = 0; $i -lt $pb.Length; $i += 4) {
        $d = [math]::Max([math]::Max([math]::Abs($pa[$i] - $pb[$i]), [math]::Abs($pa[$i + 1] - $pb[$i + 1])), [math]::Abs($pa[$i + 2] - $pb[$i + 2]))
        if ($d -gt $Tolerance) {
            $count++
            $diff[$i] = 0; $diff[$i + 1] = 0; $diff[$i + 2] = 255; $diff[$i + 3] = 255
        } else {
            $diff[$i] = [byte]($pb[$i] / 3); $diff[$i + 1] = [byte]($pb[$i + 1] / 3); $diff[$i + 2] = [byte]($pb[$i + 2] / 3); $diff[$i + 3] = 255
        }
    }
    $written = $null
    if ($DiffFile) {
        $img = [System.Windows.Media.Imaging.BitmapSource]::Create($b.Width, $b.Height, 96, 96, [System.Windows.Media.PixelFormats]::Bgra32, $null, $diff, $b.Stride)
        $encoder = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
        $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($img))
        $full = [System.IO.Path]::GetFullPath($DiffFile)
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $full) | Out-Null
        $stream = [System.IO.File]::Create($full)
        try { $encoder.Save($stream) } finally { $stream.Dispose() }
        $written = $full
    }
    $total = $b.Width * $b.Height
    return [pscustomobject]@{
        Width           = $b.Width
        Height          = $b.Height
        DifferentPixels = $count
        Percent         = [math]::Round(100.0 * $count / $total, 2)
        SameSize        = $true
        DiffFile        = $written
    }
}

function Invoke-AkariRenderCompare {
    <#
    .SYNOPSIS
        Renders MainWindow + a page and compares it with the matching design/png screen.
    .PARAMETER Page
        Painel, Diagnostico, Tweaks, Apps, Gpu, Scripts, Backup, Log or Config.
    .PARAMETER Compact
        Tweaks at 900x600 (design/png/09-tweaks-900x600.png).
    .PARAMETER OutDir
        Output folder. Default TestResults/render (ignored by git).
    .PARAMETER Setup
        Passed to Export-AkariXamlPng.
    .OUTPUTS
        The Compare-AkariPng result plus Render (PNG path) and Design (reference path).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Painel', 'Diagnostico', 'Tweaks', 'Apps', 'Gpu', 'Scripts', 'Backup', 'Log', 'Config')]
        [string]$Page,

        [switch]$Compact,

        [string]$OutDir,

        [scriptblock]$Setup
    )
    $repoRoot = Get-AkariRenderRepoRoot
    if (-not $OutDir) { $OutDir = Join-Path $repoRoot 'TestResults\render' }
    # Diagnostico (v5.1) has no design screen: it is compared with Tweaks, the page it follows
    $map = @{ Painel = '01-painel'; Diagnostico = '02-tweaks'; Tweaks = '02-tweaks'; Apps = '03-apps'; Gpu = '04-nvidia'; Scripts = '05-scripts'; Backup = '06-backup'; Log = '07-log'; Config = '08-config' }
    $name = $map[$Page]
    $width = 1100
    $height = 700
    if ($Compact) {
        if ($Page -ne 'Tweaks') { throw '-Compact only exists for Tweaks (design 09-tweaks-900x600).' }
        $name = '09-tweaks-900x600'
        $width = 900
        $height = 600
    }
    $saida = $name
    if ($Page -eq 'Diagnostico') { $saida = 'diagnostico' }
    $render = Join-Path $OutDir ($saida + '.png')
    Export-AkariXamlPng -Path (Join-Path $repoRoot 'src\ui\MainWindow.xaml') -OutFile $render -Width $width -Height $height -Page $Page -Setup $Setup -SettleMilliseconds 450 | Out-Null
    $design = Join-Path $repoRoot ('design\png\' + $name + '.png')
    $result = Compare-AkariPng -Expected $design -Actual $render -DiffFile (Join-Path $OutDir ($saida + '.diff.png'))
    $result | Add-Member -NotePropertyName Render -NotePropertyValue $render
    $result | Add-Member -NotePropertyName Design -NotePropertyValue $design
    return $result
}
