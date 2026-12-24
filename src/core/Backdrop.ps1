Set-StrictMode -Version Latest
# Akari Optimizer v5 - Backdrop.ps1 (owner: Integracoes; UI thread only, not loaded in workers)
# DWM: immersive dark mode, rounded corners, Mica/Acrylic (build >= 22621) and the
# runtime glass intensity of B.Glass / B.GlassCard / B.GlassHover (section 18).
# Uses Get-AkariInternalOsBuild (Stats.ps1). This file only defines functions.

function Get-AkariInternalDwmSource {
    <#
    .SYNOPSIS
        C# source of the DWM P/Invoke wrapper (Akari.Dwm).
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return @'
using System;
using System.Runtime.InteropServices;
namespace Akari {
    public static class Dwm {
        [StructLayout(LayoutKind.Sequential)]
        public struct Margins { public int Left; public int Right; public int Top; public int Bottom; }
        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);
        [DllImport("dwmapi.dll")]
        private static extern int DwmExtendFrameIntoClientArea(IntPtr hwnd, ref Margins margins);
        public static int SetAttribute(IntPtr hwnd, int attribute, int value) {
            return DwmSetWindowAttribute(hwnd, attribute, ref value, 4);
        }
        public static int ExtendFrame(IntPtr hwnd) {
            Margins m = new Margins { Left = -1, Right = -1, Top = -1, Bottom = -1 };
            return DwmExtendFrameIntoClientArea(hwnd, ref m);
        }
    }
}
'@
}

function Invoke-AkariInternalDwmAttribute {
    <#
    .SYNOPSIS
        DwmSetWindowAttribute with an int value.
    .PARAMETER Handle
        HWND.
    .PARAMETER Attribute
        DWMWINDOWATTRIBUTE.
    .PARAMETER Value
        Value.
    .OUTPUTS
        [int] HRESULT.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][IntPtr]$Handle, [Parameter(Mandatory)][int]$Attribute, [Parameter(Mandatory)][int]$Value)
    $t = Add-AkariType -Name 'AkariDwm' -TypeDefinition (Get-AkariInternalDwmSource) -TypeName 'Akari.Dwm'
    return [int]$t::SetAttribute($Handle, $Attribute, $Value)
}

function Invoke-AkariInternalDwmExtend {
    <#
    .SYNOPSIS
        DwmExtendFrameIntoClientArea with margins -1 (sheet of glass).
    .PARAMETER Handle
        HWND.
    .OUTPUTS
        [int] HRESULT.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][IntPtr]$Handle)
    $t = Add-AkariType -Name 'AkariDwm' -TypeDefinition (Get-AkariInternalDwmSource) -TypeName 'Akari.Dwm'
    return [int]$t::ExtendFrame($Handle)
}

function Get-AkariInternalWindowHandle {
    <#
    .SYNOPSIS
        HWND of a WPF window (IntPtr.Zero before SourceInitialized; never creates one).
    .PARAMETER Window
        Window.
    .OUTPUTS
        [IntPtr]
    #>
    [CmdletBinding()]
    [OutputType([IntPtr])]
    param([Parameter(Mandatory)][System.Windows.Window]$Window)
    return [System.Windows.Interop.WindowInteropHelper]::new($Window).Handle
}

function Clear-AkariInternalCompositionBackground {
    <#
    .SYNOPSIS
        Makes the HwndSource composition background transparent (needed for Mica).
    .PARAMETER Handle
        HWND.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][IntPtr]$Handle)
    if ($Handle -eq [IntPtr]::Zero) { return }
    $src = [System.Windows.Interop.HwndSource]::FromHwnd($Handle)
    if ($null -ne $src -and $null -ne $src.CompositionTarget) {
        $src.CompositionTarget.BackgroundColor = [System.Windows.Media.Colors]::Transparent
    }
}

function Test-AkariBackdropSupport {
    <#
    .SYNOPSIS
        True when DWMWA_SYSTEMBACKDROP_TYPE exists (Windows 11 build >= 22621).
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    return ((Get-AkariInternalOsBuild) -ge 22621)
}

function Initialize-AkariWindowChrome {
    <#
    .SYNOPSIS
        Dark title bar and rounded corners for the main window (call on SourceInitialized).
    .DESCRIPTION
        DWMWA_USE_IMMERSIVE_DARK_MODE = 20 (19 before build 18985), corner preference 33 = 2
        (Windows 11). Keeps the window for Set-AkariGlassIntensity without -Window.
    .PARAMETER Window
        Main window.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Windows.Window]$Window)
    $ErrorActionPreference = 'Stop'
    Set-Variable -Name AkariChromeWindow -Scope Script -Value $Window
    try {
        $hwnd = Get-AkariInternalWindowHandle -Window $Window
        if ($hwnd -eq [IntPtr]::Zero) { return }
        $build = Get-AkariInternalOsBuild
        if ($build -ge 18985) { [void](Invoke-AkariInternalDwmAttribute -Handle $hwnd -Attribute 20 -Value 1) }
        elseif ($build -ge 17763) { [void](Invoke-AkariInternalDwmAttribute -Handle $hwnd -Attribute 19 -Value 1) }
        if ($build -ge 22000) { [void](Invoke-AkariInternalDwmAttribute -Handle $hwnd -Attribute 33 -Value 2) }
    } catch {
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
}

function Set-AkariBackdrop {
    <#
    .SYNOPSIS
        Mica / Acrylic behind the window, or the solid fallback (B.WindowFallback).
    .DESCRIPTION
        Only changes this app's window (also in -DryRun). Without support (build < 22621),
        with -Mode None or without HWND: Background = DynamicResource B.WindowFallback and
        backdrop 1 (none). Logs log.msg.vidro when the mode changes.
    .PARAMETER Window
        Window.
    .PARAMETER Mode
        Auto (= Mica) | Mica | Acrylic | None.
    .OUTPUTS
        'mica' | 'acrylic' | 'solido'
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Windows.Window]$Window,
        [Parameter(Mandatory)][ValidateSet('Auto', 'Mica', 'Acrylic', 'None')][string]$Mode
    )
    $ErrorActionPreference = 'Stop'
    $atual = Get-Variable -Name AkariBackdropMode -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if (-not $PSCmdlet.ShouldProcess('window', 'backdrop ' + $Mode)) {
        if ($atual) { return $atual }
        return 'solido'
    }
    $suporte = Test-AkariBackdropSupport
    $hwnd = Get-AkariInternalWindowHandle -Window $Window
    $modo = 'solido'
    if ($suporte -and $Mode -ne 'None' -and $hwnd -ne [IntPtr]::Zero) {
        $tipo = 2
        $modo = 'mica'
        if ($Mode -eq 'Acrylic') { $tipo = 3; $modo = 'acrylic' }
        try {
            $Window.Background = [System.Windows.Media.Brushes]::Transparent
            Clear-AkariInternalCompositionBackground -Handle $hwnd
            [void](Invoke-AkariInternalDwmExtend -Handle $hwnd)
            $hr = Invoke-AkariInternalDwmAttribute -Handle $hwnd -Attribute 38 -Value $tipo
            if ($hr -ne 0) { throw ('DwmSetWindowAttribute(38) = 0x{0:X8}' -f $hr) }
        } catch {
            Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
            $modo = 'solido'
        }
    }
    if ($modo -eq 'solido') {
        $Window.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'B.WindowFallback')
        if ($suporte -and $hwnd -ne [IntPtr]::Zero) {
            try { [void](Invoke-AkariInternalDwmAttribute -Handle $hwnd -Attribute 38 -Value 1) } catch { Write-Verbose $_.Exception.Message }
        }
    }
    if ($atual -ne $modo) {
        Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.vidro' -Arguments @((Get-AkariText -Key ('vidro.modo.' + $modo))))
        Set-Variable -Name AkariBackdropMode -Scope Script -Value $modo
    }
    return $modo
}

function Get-AkariGlassColor {
    <#
    .SYNOPSIS
        Effective glass color for an intensity (pure function, section 18).
    .DESCRIPTION
        t = p/100, a = GlassAlpha/255. alpha = (1 - t) + t*a;
        channel = ((1 - t)*base + t*a*255) / alpha, rounded AwayFromZero.
    .PARAMETER Base
        Opaque card color (#17171A, hover #1E1E21).
    .PARAMETER GlassAlpha
        Alpha byte of the white glass token (C.Glass 0x0B, C.GlassTop 0x1A, C.GlassHover 0x12).
    .PARAMETER Percent
        Intensity 0..100.
    .OUTPUTS
        [System.Windows.Media.Color]
    #>
    [CmdletBinding()]
    [OutputType([System.Windows.Media.Color])]
    param(
        [Parameter(Mandatory)][System.Windows.Media.Color]$Base,
        [Parameter(Mandatory)][byte]$GlassAlpha,
        [Parameter(Mandatory)][ValidateRange(0, 100)][int]$Percent
    )
    $t = $Percent / 100.0
    $a = $GlassAlpha / 255.0
    $alpha = (1.0 - $t) + $t * $a
    if ($alpha -le 0) { return [System.Windows.Media.Color]::FromArgb(0, 255, 255, 255) }
    $canais = foreach ($b in @($Base.R, $Base.G, $Base.B)) {
        $v = [math]::Round(((1.0 - $t) * $b + $t * $a * 255.0) / $alpha, [System.MidpointRounding]::AwayFromZero)
        [byte][math]::Max(0, [math]::Min(255, $v))
    }
    $ab = [byte][math]::Max(0, [math]::Min(255, [math]::Round($alpha * 255.0, [System.MidpointRounding]::AwayFromZero)))
    return [System.Windows.Media.Color]::FromArgb($ab, $canais[0], $canais[1], $canais[2])
}

function Get-AkariInternalTokenAlpha {
    <#
    .SYNOPSIS
        Alpha byte of a Color token of the theme (default when missing).
    .PARAMETER Application
        WPF application.
    .PARAMETER Key
        Resource key (C.Glass...).
    .PARAMETER Default
        Fallback alpha.
    .OUTPUTS
        [byte]
    #>
    [CmdletBinding()]
    [OutputType([byte])]
    param([Parameter(Mandatory)][object]$Application, [Parameter(Mandatory)][string]$Key, [Parameter(Mandatory)][byte]$Default)
    $c = $Application.TryFindResource($Key)
    if ($c -is [System.Windows.Media.Color]) { return $c.A }
    return $Default
}

function Set-AkariGlassIntensity {
    <#
    .SYNOPSIS
        Rebuilds B.Glass / B.GlassCard / B.GlassHover for an intensity and updates the backdrop.
    .DESCRIPTION
        Brushes are created with ::new(), frozen and written at the top level of
        Application.Current.Resources (precedence over the merged theme); every use is a
        DynamicResource, so the change is live. p = 0 -> backdrop off and B.WindowFallback.
    .PARAMETER Percent
        Intensity 0..100.
    .PARAMETER Window
        Window whose backdrop follows the intensity (default: the one of Initialize-AkariWindowChrome).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidateRange(0, 100)][int]$Percent,
        [System.Windows.Window]$Window
    )
    $ErrorActionPreference = 'Stop'
    if (-not $PSCmdlet.ShouldProcess('glass', [string]$Percent)) { return }
    $app = [System.Windows.Application]::Current
    if ($null -eq $app) { return }
    $base = [System.Windows.Media.Color]::FromRgb(0x17, 0x17, 0x1A)
    $baseHover = [System.Windows.Media.Color]::FromRgb(0x1E, 0x1E, 0x21)
    $aGlass = Get-AkariInternalTokenAlpha -Application $app -Key 'C.Glass' -Default 0x0B
    $aTop = Get-AkariInternalTokenAlpha -Application $app -Key 'C.GlassTop' -Default 0x1A
    $aHover = Get-AkariInternalTokenAlpha -Application $app -Key 'C.GlassHover' -Default 0x12

    $glass = [System.Windows.Media.SolidColorBrush]::new((Get-AkariGlassColor -Base $base -GlassAlpha $aGlass -Percent $Percent))
    $glass.Freeze()
    $hover = [System.Windows.Media.SolidColorBrush]::new((Get-AkariGlassColor -Base $baseHover -GlassAlpha $aHover -Percent $Percent))
    $hover.Freeze()
    $card = [System.Windows.Media.LinearGradientBrush]::new()
    $card.MappingMode = [System.Windows.Media.BrushMappingMode]::Absolute
    $card.StartPoint = [System.Windows.Point]::new(0, 0)
    $card.EndPoint = [System.Windows.Point]::new(0, 48)
    $card.GradientStops.Add([System.Windows.Media.GradientStop]::new((Get-AkariGlassColor -Base $base -GlassAlpha $aTop -Percent $Percent), 0.0))
    $card.GradientStops.Add([System.Windows.Media.GradientStop]::new((Get-AkariGlassColor -Base $base -GlassAlpha $aGlass -Percent $Percent), 1.0))
    $card.Freeze()
    $app.Resources['B.Glass'] = $glass
    $app.Resources['B.GlassCard'] = $card
    $app.Resources['B.GlassHover'] = $hover

    $alvo = $Window
    if ($null -eq $alvo) { $alvo = Get-Variable -Name AkariChromeWindow -Scope Script -ValueOnly -ErrorAction SilentlyContinue }
    if ($null -ne $alvo) {
        $modo = 'Auto'
        if ($Percent -eq 0) { $modo = 'None' }
        [void](Set-AkariBackdrop -Window $alvo -Mode $modo)
    }
}
