#Requires -Version 5.1
# Pester 5 - src/core/Backdrop.ps1 (needs STA: powershell.exe is STA by default).
# No real window is changed: windows are never shown (HWND = 0) and the DWM wrappers are
# mocked; the real P/Invoke only runs with IntPtr.Zero (DWM rejects it, nothing changes).

BeforeAll {
    $script:Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . (Join-Path $PSScriptRoot '_CoreStubs.ps1')
    . (Join-Path $script:Repo 'src\core\Net.ps1')
    . (Join-Path $script:Repo 'src\core\Stats.ps1')
    . (Join-Path $script:Repo 'src\core\Backdrop.ps1')
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    # Same Application as the other WPF tests (one per process); the theme is merged only
    # while these tests run and removed afterwards.
    $script:App = [System.Windows.Application]::Current
    if ($null -eq $script:App) {
        $script:App = [System.Windows.Application]::new()
        $script:App.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown
    }
    $script:Theme = $null
    if ($null -eq $script:App.TryFindResource('B.WindowFallback')) {
        $text = [System.IO.File]::ReadAllText((Join-Path $script:Repo 'src\ui\Theme.xaml'), [System.Text.Encoding]::UTF8)
        $script:Theme = [System.Windows.Markup.XamlReader]::Parse($text)
        $script:App.Resources.MergedDictionaries.Add($script:Theme)
    }

    function ConvertTo-TestHex {
        param([System.Windows.Media.Color]$Color)
        return ('#{0:X2}{1:X2}{2:X2}{3:X2}' -f $Color.A, $Color.R, $Color.G, $Color.B)
    }
}

AfterAll {
    foreach ($k in 'B.Glass', 'B.GlassCard', 'B.GlassHover') { $script:App.Resources.Remove($k) }
    if ($null -ne $script:Theme) { [void]$script:App.Resources.MergedDictionaries.Remove($script:Theme) }
}

Describe 'Backdrop.ps1' {
    BeforeEach {
        Initialize-AkariTestStub -Root $TestDrive
        Remove-Variable -Name AkariBackdropMode, AkariChromeWindow -Scope Script -ErrorAction SilentlyContinue
    }

    Context 'Get-AkariGlassColor (section 18 table)' {
        It '<Brush> at <P>% = <Hex>' -ForEach @(
            @{ Brush = 'B.Glass'; Base = '#17171A'; A = 0x0B; P = 0; Hex = '#FF17171A' }
            @{ Brush = 'B.Glass'; Base = '#17171A'; A = 0x0B; P = 60; Hex = '#6D252528' }
            @{ Brush = 'B.Glass'; Base = '#17171A'; A = 0x0B; P = 100; Hex = '#0BFFFFFF' }
            @{ Brush = 'B.GlassCard 0'; Base = '#17171A'; A = 0x1A; P = 0; Hex = '#FF17171A' }
            @{ Brush = 'B.GlassCard 0'; Base = '#17171A'; A = 0x1A; P = 60; Hex = '#76363638' }
            @{ Brush = 'B.GlassCard 0'; Base = '#17171A'; A = 0x1A; P = 100; Hex = '#1AFFFFFF' }
            @{ Brush = 'B.GlassHover'; Base = '#1E1E21'; A = 0x12; P = 0; Hex = '#FF1E1E21' }
            @{ Brush = 'B.GlassHover'; Base = '#1E1E21'; A = 0x12; P = 60; Hex = '#71343436' }
            @{ Brush = 'B.GlassHover'; Base = '#1E1E21'; A = 0x12; P = 100; Hex = '#12FFFFFF' }
        ) {
            $b = [System.Windows.Media.ColorConverter]::ConvertFromString($Base)
            ConvertTo-TestHex -Color (Get-AkariGlassColor -Base $b -GlassAlpha $A -Percent $P) | Should -Be $Hex
        }

        It 'returns transparent white for a fully transparent token at 100%' {
            $c = Get-AkariGlassColor -Base ([System.Windows.Media.Colors]::Black) -GlassAlpha 0 -Percent 100
            $c.A | Should -Be 0
        }
    }

    Context 'support and P/Invoke' {
        It 'needs build 22621' {
            Mock Get-AkariInternalOsBuild { 19045 }
            Test-AkariBackdropSupport | Should -BeFalse
            Mock Get-AkariInternalOsBuild { 22621 }
            Test-AkariBackdropSupport | Should -BeTrue
        }

        It 'compiles the DWM wrapper and changes nothing with a null HWND' {
            Invoke-AkariInternalDwmAttribute -Handle ([IntPtr]::Zero) -Attribute 20 -Value 1 | Should -Not -Be 0
            Invoke-AkariInternalDwmExtend -Handle ([IntPtr]::Zero) | Should -Not -Be 0
        }

        It 'has no HWND for a window that was never shown' {
            $w = [System.Windows.Window]::new()
            Get-AkariInternalWindowHandle -Window $w | Should -Be ([IntPtr]::Zero)
            { Clear-AkariInternalCompositionBackground -Handle ([IntPtr]::Zero) } | Should -Not -Throw
        }

        It 'reads token alphas with a default' {
            Get-AkariInternalTokenAlpha -Application $script:App -Key 'C.Glass' -Default 1 | Should -Be 0x0B
            Get-AkariInternalTokenAlpha -Application $script:App -Key 'C.DoesNotExist' -Default 7 | Should -Be 7
        }
    }

    Context 'Initialize-AkariWindowChrome' {
        BeforeEach {
            $script:Calls = New-Object System.Collections.Generic.List[string]
            Mock Invoke-AkariInternalDwmAttribute { $script:Calls.Add(('{0}={1}' -f $Attribute, $Value)); 0 }
            Mock Get-AkariInternalWindowHandle { [IntPtr]1234 }
            $script:Win = [System.Windows.Window]::new()
        }

        It 'sets dark mode and corners by build: <Build>' -ForEach @(
            @{ Build = 19045; Out = '20=1' }
            @{ Build = 18363; Out = '19=1' }
            @{ Build = 22631; Out = '20=1 33=2' }
            @{ Build = 10240; Out = '' }
        ) {
            $script:B = $Build
            Mock Get-AkariInternalOsBuild { $script:B }
            Initialize-AkariWindowChrome -Window $script:Win
            ($script:Calls -join ' ') | Should -Be $Out
        }

        It 'skips DWM without HWND and logs failures' {
            Mock Get-AkariInternalWindowHandle { [IntPtr]::Zero }
            Initialize-AkariWindowChrome -Window $script:Win
            $script:Calls.Count | Should -Be 0
            Mock Get-AkariInternalWindowHandle { [IntPtr]1234 }
            Mock Invoke-AkariInternalDwmAttribute { throw 'dwm off' }
            Initialize-AkariWindowChrome -Window $script:Win
            $script:AkariStubLog[-1].Level | Should -Be 'AVISO'
        }
    }

    Context 'Set-AkariBackdrop' {
        BeforeEach {
            $script:Calls = New-Object System.Collections.Generic.List[string]
            Mock Invoke-AkariInternalDwmAttribute { $script:Calls.Add(('{0}={1}' -f $Attribute, $Value)); 0 }
            Mock Invoke-AkariInternalDwmExtend { 0 }
            Mock Clear-AkariInternalCompositionBackground { }
            $script:Win = [System.Windows.Window]::new()
        }

        It 'falls back to B.WindowFallback on Windows 10 (this PC)' {
            Mock Get-AkariInternalOsBuild { 19045 }
            Set-AkariBackdrop -Window $script:Win -Mode Auto | Should -Be 'solido'
            $script:Win.Background | Should -BeOfType ([System.Windows.Media.DrawingBrush])
            $script:Calls.Count | Should -Be 0
            $script:AkariStubLog[-1].Message | Should -Be 'log.msg.vidro|vidro.modo.solido'
            [void](Set-AkariBackdrop -Window $script:Win -Mode Auto)
            $script:AkariStubLog.Count | Should -Be 1
        }

        It 'applies Mica (Auto) and Acrylic on build 22621+' {
            Mock Get-AkariInternalOsBuild { 22621 }
            Mock Get-AkariInternalWindowHandle { [IntPtr]1234 }
            Set-AkariBackdrop -Window $script:Win -Mode Auto | Should -Be 'mica'
            $script:Win.Background | Should -Be ([System.Windows.Media.Brushes]::Transparent)
            Set-AkariBackdrop -Window $script:Win -Mode Acrylic | Should -Be 'acrylic'
            ($script:Calls -join ' ') | Should -Be '38=2 38=3'
            Should -Invoke Invoke-AkariInternalDwmExtend -Times 2
            Should -Invoke Clear-AkariInternalCompositionBackground -Times 2
            Set-AkariBackdrop -Window $script:Win -Mode None | Should -Be 'solido'
            $script:Calls[-1] | Should -Be '38=1'
            $script:Win.Background | Should -BeOfType ([System.Windows.Media.DrawingBrush])
        }

        It 'falls back when DWM refuses the backdrop' {
            Mock Get-AkariInternalOsBuild { 22621 }
            Mock Get-AkariInternalWindowHandle { [IntPtr]1234 }
            Mock Invoke-AkariInternalDwmAttribute { -2147024809 }
            Set-AkariBackdrop -Window $script:Win -Mode Mica | Should -Be 'solido'
            @($script:AkariStubLog | Where-Object { $_.Level -eq 'AVISO' }).Count | Should -Be 1
        }

        It 'changes nothing with -WhatIf' {
            Set-AkariBackdrop -Window $script:Win -Mode Auto -WhatIf | Should -Be 'solido'
            $script:Win.Background | Should -BeNullOrEmpty
        }
    }

    Context 'Set-AkariGlassIntensity' {
        It 'replaces the glass brushes at the top level and drives the backdrop' {
            Mock Set-AkariBackdrop { 'solido' }
            $w = [System.Windows.Window]::new()
            Set-AkariGlassIntensity -Percent 60 -Window $w
            $g = $script:App.Resources['B.Glass']
            ConvertTo-TestHex -Color $g.Color | Should -Be '#6D252528'
            $g.IsFrozen | Should -BeTrue
            $c = $script:App.Resources['B.GlassCard']
            $c | Should -BeOfType ([System.Windows.Media.LinearGradientBrush])
            $c.MappingMode | Should -Be ([System.Windows.Media.BrushMappingMode]::Absolute)
            $c.EndPoint.Y | Should -Be 48
            ConvertTo-TestHex -Color $c.GradientStops[0].Color | Should -Be '#76363638'
            ConvertTo-TestHex -Color $c.GradientStops[1].Color | Should -Be '#6D252528'
            ConvertTo-TestHex -Color $script:App.Resources['B.GlassHover'].Color | Should -Be '#71343436'
            Should -Invoke Set-AkariBackdrop -ParameterFilter { $Mode -eq 'Auto' }
            Set-AkariGlassIntensity -Percent 0 -Window $w
            ConvertTo-TestHex -Color $script:App.Resources['B.Glass'].Color | Should -Be '#FF17171A'
            Should -Invoke Set-AkariBackdrop -ParameterFilter { $Mode -eq 'None' }
        }

        It 'uses the window of Initialize-AkariWindowChrome and honors -WhatIf' {
            Mock Set-AkariBackdrop { 'solido' }
            Mock Get-AkariInternalWindowHandle { [IntPtr]::Zero }
            $w = [System.Windows.Window]::new()
            Initialize-AkariWindowChrome -Window $w
            Set-AkariGlassIntensity -Percent 100
            Should -Invoke Set-AkariBackdrop -Times 1 -ParameterFilter { [object]::ReferenceEquals($Window, $w) }
            Set-AkariGlassIntensity -Percent 0 -WhatIf
            ConvertTo-TestHex -Color $script:App.Resources['B.Glass'].Color | Should -Be '#0BFFFFFF'
        }
    }
}
