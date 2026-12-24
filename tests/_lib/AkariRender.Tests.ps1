#Requires -Version 5.1
# Pester 5 - development render helper (XAML -> PNG and PNG comparison).

BeforeAll {
    . (Join-Path $PSScriptRoot 'AkariRender.ps1')

    $script:XamlA = Join-Path $TestDrive 'a.xaml'
    $script:XamlB = Join-Path $TestDrive 'b.xaml'
    $ns = 'xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"'
    $a = '<UserControl ' + $ns + '><Border Style="{StaticResource Glass}" Margin="20"><TextBlock Style="{StaticResource T.PageTitle}" Text="{DynamicResource nav.inicio}"/></Border></UserControl>'
    $b = '<UserControl ' + $ns + '><Border Background="{StaticResource B.Accent}" Margin="20"/></UserControl>'
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($script:XamlA, $a, $utf8)
    [System.IO.File]::WriteAllText($script:XamlB, $b, $utf8)
    $script:XamlToggle = Join-Path $TestDrive 'toggle.xaml'
    $tg = '<Border ' + $ns + ' Background="#FF000000"><CheckBox Style="{StaticResource Toggle}" IsChecked="True" HorizontalAlignment="Left" Margin="12,0,0,0"/></Border>'
    [System.IO.File]::WriteAllText($script:XamlToggle, $tg, $utf8)
}

Describe 'Export-AkariXamlPng' {
    It 'writes a PNG with the requested size' {
        $out = Export-AkariXamlPng -Path $script:XamlA -OutFile (Join-Path $TestDrive 'a.png') -Width 320 -Height 200
        $out.Exists | Should -BeTrue
        $px = Read-AkariPngPixel -Path $out.FullName
        $px.Width | Should -Be 320
        $px.Height | Should -Be 200
    }

    It 'renders the same XAML identically twice' {
        $one = Export-AkariXamlPng -Path $script:XamlA -OutFile (Join-Path $TestDrive 'a1.png') -Width 320 -Height 200
        $two = Export-AkariXamlPng -Path $script:XamlA -OutFile (Join-Path $TestDrive 'a2.png') -Width 320 -Height 200
        (Compare-AkariPng -Expected $one.FullName -Actual $two.FullName -Tolerance 0).DifferentPixels | Should -Be 0
    }

    It 'refuses -Page when the root has no Main_PageHost' {
        { Export-AkariXamlPng -Path $script:XamlA -OutFile (Join-Path $TestDrive 'x.png') -Page Tweaks } | Should -Throw
    }
    It 'lets trigger animations finish with -SettleMilliseconds (toggle knob on the right)' {
        $out = Export-AkariXamlPng -Path $script:XamlToggle -OutFile (Join-Path $TestDrive 'tg.png') -Width 100 -Height 100 -SettleMilliseconds 450
        $px = Read-AkariPngPixel -Path $out.FullName
        # Checked knob is the dark OnAccent ellipse inside the light track: find the darkest pixel on the middle row
        $row = 50
        $best = 999
        $bestX = -1
        for ($x = 14; $x -lt 46; $x++) {
            $v = [int]$px.Pixels[$row * $px.Stride + $x * 4]
            if ($v -lt $best) { $best = $v; $bestX = $x }
        }
        $bestX | Should -BeGreaterThan 30
    }
}

Describe 'Compare-AkariPng' {
    It 'reports different pixels and writes the diff image' {
        $one = Export-AkariXamlPng -Path $script:XamlA -OutFile (Join-Path $TestDrive 'c1.png') -Width 320 -Height 200
        $two = Export-AkariXamlPng -Path $script:XamlB -OutFile (Join-Path $TestDrive 'c2.png') -Width 320 -Height 200
        $r = Compare-AkariPng -Expected $one.FullName -Actual $two.FullName -DiffFile (Join-Path $TestDrive 'c.diff.png')
        $r.SameSize | Should -BeTrue
        $r.DifferentPixels | Should -BeGreaterThan 0
        Test-Path -LiteralPath $r.DiffFile | Should -BeTrue
    }

    It 'treats different sizes as 100% different' {
        $one = Export-AkariXamlPng -Path $script:XamlA -OutFile (Join-Path $TestDrive 's1.png') -Width 320 -Height 200
        $two = Export-AkariXamlPng -Path $script:XamlA -OutFile (Join-Path $TestDrive 's2.png') -Width 300 -Height 200
        $r = Compare-AkariPng -Expected $one.FullName -Actual $two.FullName
        $r.SameSize | Should -BeFalse
        $r.Percent | Should -Be 100
    }
}
