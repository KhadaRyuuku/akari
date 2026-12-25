#Requires -Version 5.1
# Pester 5 - src/ui/Shell.ps1 (ARCHITECTURE 14 and 22). Core functions are stubs
# (tests/ui/_ShellStubs.ps1); pages are fake controllers with XAML in TestDrive.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . (Join-Path $PSScriptRoot '_ShellStubs.ps1')
    $null = Initialize-AkariShellTestHost
    $UI = @{}
    $null = $UI.Count
    . (Join-Path $script:RepoRoot 'src\ui\Shell.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\dialogs\Dialogs.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\Flows.ps1')

    $script:PageCalls = New-Object System.Collections.Generic.List[string]
    $script:FakePageXaml = Join-Path $TestDrive 'Tweaks.xaml'
    [System.IO.File]::WriteAllText($script:FakePageXaml, @'
<UserControl xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
             xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" x:Name="Tweaks_Root">
  <TextBlock x:Name="Tweaks_Titulo" Text="{DynamicResource tweaks.titulo}"/>
</UserControl>
'@, (New-Object System.Text.UTF8Encoding($false)))
}

Describe 'Shell.ps1' {
BeforeEach {
    Reset-AkariShellTestState
    Mock Invoke-AkariUiLater { & $ScriptBlock }
    $script:PageCalls.Clear()
    $script:Window = Initialize-AkariMainWindow
}

Describe 'Import-AkariXaml' {
    It 'registers the global names of MainWindow.xaml in $UI' {
        foreach ($n in 'Main_Root', 'Main_TitleBar', 'Main_BtnMinimize', 'Main_BtnMaximize', 'Main_BtnClose', 'Main_Sidebar', 'Main_BtnSidebar',
            'Main_NavPainel', 'Main_NavConfig', 'Main_AdminCard', 'Main_AdminTitle', 'Main_AdminVersion', 'Main_AdminIcon', 'Main_BannerHost',
            'Main_UpdateBanner', 'Main_DryRunBanner', 'Main_PageHost', 'Main_OverlayHost', 'Main_ToastHost', 'Main_ToastText', 'Main_TitleVersion') {
            $UI.ContainsKey($n) | Should -BeTrue -Because "$n is required by ARCHITECTURE 14.3"
        }
    }

    It 'does not register names inside templates' {
        $UI.Keys | Where-Object { $_ -notmatch '^(Main|Dlg[A-Za-z]+)_' } | Should -BeNullOrEmpty
    }

    It 'throws when a name is already registered' {
        { Import-AkariXaml -Path (Join-Path $script:RepoRoot 'src\ui\MainWindow.xaml') } | Should -Throw -ExpectedMessage "*already registered*"
    }

    It 'returns the root element' {
        $script:Window | Should -BeOfType ([System.Windows.Window])
    }
}

Describe 'Initialize-AkariMainWindow' {
    It 'fills the version from Get-AkariAppInfo (22.2)' {
        $UI.Main_TitleVersion.Text | Should -Be 'app.versaoCurta|5.0'
        $UI.Main_AdminVersion.Text | Should -Be 'sidebar.admin.versao|5.0.0'
    }

    It 'shows the no-admin card without elevation' {
        $UI.Main_AdminTitle.Text | Should -Be (Get-AkariShellTestString 'sidebar.semAdmin.titulo')
    }

    It 'shows the admin card when elevated' {
        Reset-AkariShellTestState
        $script:StubRuntime = [pscustomobject]@{ DryRun = $false; NoElevate = $false; Admin = $true }
        $null = Initialize-AkariMainWindow
        $UI.Main_AdminTitle.Text | Should -Be (Get-AkariShellTestString 'sidebar.admin.titulo')
    }

    It 'shows the simulation strip only with -DryRun' {
        $UI.Main_DryRunBanner.Visibility | Should -Be 'Collapsed'
        Reset-AkariShellTestState
        $script:StubRuntime = [pscustomobject]@{ DryRun = $true; NoElevate = $true; Admin = $false }
        $null = Initialize-AkariMainWindow
        $UI.Main_DryRunBanner.Visibility | Should -Be 'Visible'
    }

    It 'restores the saved window size and state' {
        Reset-AkariShellTestState
        $script:StubSettings.janela = [pscustomobject]@{ largura = 1200; altura = 800; maximizada = $true }
        try {
            $w = Initialize-AkariMainWindow
            $w.Width | Should -Be 1200
            $w.Height | Should -Be 800
            $w.WindowState | Should -Be 'Maximized'
        } finally { $script:StubSettings.janela = $null }
    }

    It 'uses the glyph Tag and the Uid of every nav item' {
        $navs = Get-AkariNavItem
        $navs.Count | Should -Be 9
        ($navs | ForEach-Object { $_.Uid }) -join ',' | Should -Be 'Painel,Diagnostico,Tweaks,Apps,Gpu,Scripts,Backup,Log,Config'
        ($navs | ForEach-Object { [int][char]$_.Tag }) | ForEach-Object { $_ | Should -BeGreaterThan 0xE000 }
    }

    It 'binds the caption buttons with hit testing in the chrome' {
        foreach ($b in $UI.Main_BtnMinimize, $UI.Main_BtnMaximize, $UI.Main_BtnClose) {
            [System.Windows.Shell.WindowChrome]::GetIsHitTestVisibleInChrome($b) | Should -BeTrue
        }
        $chrome = [System.Windows.Shell.WindowChrome]::GetWindowChrome($script:Window)
        $chrome.CaptionHeight | Should -Be 40
        $chrome.ResizeBorderThickness.Left | Should -Be 6
        $script:Window.MinWidth | Should -Be 900
        $script:Window.MinHeight | Should -Be 600
        $script:Window.WindowStyle | Should -Be 'None'
        $script:Window.AllowsTransparency | Should -BeFalse
    }
}

Describe 'Show-AkariPage' {
    BeforeEach {
        function Initialize-AkariTweaksPage { $script:PageCalls.Add('init'); Import-AkariXaml -Path $script:FakePageXaml }
        function Enter-AkariTweaksPage { param([hashtable]$Parameter) if ($Parameter) { $script:PageCalls.Add('enter:' + $Parameter.Nivel) } else { $script:PageCalls.Add('enter') } }
        function Exit-AkariTweaksPage { $script:PageCalls.Add('exit') }
        function Sync-AkariTweaksPage { $script:PageCalls.Add('sync') }
        function Initialize-AkariLogPage { $script:PageCalls.Add('log-init'); return [System.Windows.Controls.Grid]::new() }
    }

    It 'loads a page lazily, once' {
        Show-AkariPage -Name Tweaks
        Show-AkariPage -Name Log
        Show-AkariPage -Name Tweaks
        @($script:PageCalls | Where-Object { $_ -eq 'init' }).Count | Should -Be 1
        $script:PageCalls -join ',' | Should -Be 'init,enter,log-init,exit,enter'
        Get-AkariCurrentPage | Should -Be 'Tweaks'
        $UI.Main_PageHost.Content | Should -Be $UI.Tweaks_Root
        $UI.Main_NavTweaks.IsChecked | Should -BeTrue
        $UI.Main_NavLog.IsChecked | Should -BeFalse
    }

    It 'passes -Parameter to Enter- even when the page is already shown' {
        Show-AkariPage -Name Tweaks
        Show-AkariPage -Name Tweaks -Parameter @{ Nivel = 'ERRO' }
        $script:PageCalls -join ',' | Should -Be 'init,enter,enter:ERRO'
    }

    It 'fails clearly when the page controller does not exist' {
        { Show-AkariPage -Name Apps } | Should -Throw -ExpectedMessage "*Initialize-AkariAppsPage was not found*"
        Get-AkariCurrentPage | Should -BeNullOrEmpty
    }

    It 'keeps the current page when the new one fails' {
        Show-AkariPage -Name Tweaks
        { Show-AkariPage -Name Gpu } | Should -Throw
        Get-AkariCurrentPage | Should -Be 'Tweaks'
        $script:PageCalls -contains 'exit' | Should -BeFalse
    }

    It 'choosing a page that fails logs and shows the error once, and restores the sidebar' {
        Show-AkariPage -Name Tweaks
        $UI.Main_NavApps.IsChecked = $true
        @($script:StubLogCalls | Where-Object { $_.Level -eq 'ERRO' }).Count | Should -Be 1
        (Get-AkariShellState).DialogCurrent | Should -Be 'Message'
        $UI.Main_NavTweaks.IsChecked | Should -BeTrue
        $UI.Main_NavApps.IsChecked | Should -BeFalse
    }

    It 'selecting a sidebar item by UI Automation (screen readers) opens the page, once' {
        Show-AkariPage -Name Log
        $script:PageCalls.Clear()
        $peer = [System.Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($UI.Main_NavTweaks)
        $peer.GetPattern([System.Windows.Automation.Peers.PatternInterface]::SelectionItem).Select()
        Get-AkariCurrentPage | Should -Be 'Tweaks'
        $script:PageCalls -join ',' | Should -Be 'init,enter'
    }
    It 'Invoke-AkariPageRefresh calls Sync- of initialized pages only' {
        Invoke-AkariPageRefresh
        $script:PageCalls.Count | Should -Be 0
        Show-AkariPage -Name Tweaks
        Show-AkariPage -Name Log
        $script:PageCalls.Clear()
        Invoke-AkariPageRefresh -Name 'Tweaks', 'Painel'
        $script:PageCalls -join ',' | Should -Be 'sync'
    }
}

Describe 'Sidebar' {
    It 'collapses to S.SidebarCollapsed with tooltips and only the shield' {
        Set-AkariSidebarCollapsed -Collapsed $true
        $UI.Main_Sidebar.Width | Should -Be 56
        $UI.Main_AdminText.Visibility | Should -Be 'Collapsed'
        [System.Windows.Controls.ToolTipService]::GetIsEnabled($UI.Main_NavTweaks) | Should -BeTrue
        Set-AkariSidebarCollapsed -Collapsed $false
        $UI.Main_Sidebar.Width | Should -Be 220
        $UI.Main_AdminText.Visibility | Should -Be 'Visible'
        [System.Windows.Controls.ToolTipService]::GetIsEnabled($UI.Main_NavTweaks) | Should -BeFalse
    }

    It 'centers the icon and hides the label of collapsed items' {
        Set-AkariSidebarCollapsed -Collapsed $true
        $nav = $UI.Main_NavTweaks
        $nav.HorizontalContentAlignment | Should -Be 'Center'
        [void]$nav.ApplyTemplate()
        $nav.Template.FindName('Label', $nav).Visibility | Should -Be 'Collapsed'
        Set-AkariSidebarCollapsed -Collapsed $false
        $nav.HorizontalContentAlignment | Should -Be 'Left'
        $nav.Template.FindName('Label', $nav).Visibility | Should -Be 'Visible'
    }

    It 'animates the width for 200 ms and ends at the target' {
        Set-AkariSidebarCollapsed -Collapsed $true -Animate
        $UI.Main_Sidebar.HasAnimatedProperties | Should -BeTrue
        $UI.Main_Sidebar.GetValue([System.Windows.FrameworkElement]::WidthProperty) | Should -BeLessOrEqual 220
        $UI.Main_Sidebar.ReadLocalValue([System.Windows.FrameworkElement]::WidthProperty) | Should -Be 56
    }

    It 'the toggle saves sidebarRecolhida on a wide window' {
        Switch-AkariSidebar
        $script:StubSettings.sidebarRecolhida | Should -BeTrue
        (Get-AkariShellState).SidebarCollapsed | Should -BeTrue
    }

    It 'collapses below 1000 px without saving and comes back above' {
        Sync-AkariSidebarAuto -Width 950
        (Get-AkariShellState).SidebarCollapsed | Should -BeTrue
        $script:StubSettings.sidebarRecolhida | Should -BeFalse
        Switch-AkariSidebar
        (Get-AkariShellState).SidebarCollapsed | Should -BeFalse
        $script:StubSettings.sidebarRecolhida | Should -BeFalse
        Sync-AkariSidebarAuto -Width 1100
        Sync-AkariSidebarAuto -Width 940
        (Get-AkariShellState).SidebarCollapsed | Should -BeTrue
        Sync-AkariSidebarAuto -Width 1200
        (Get-AkariShellState).SidebarCollapsed | Should -BeFalse
    }

    It 'stays collapsed on a wide window when the preference says so' {
        $script:StubSettings.sidebarRecolhida = $true
        Reset-AkariShellTestStateKeepSetting
        $null = Initialize-AkariMainWindow
        (Get-AkariShellState).SidebarCollapsed | Should -BeTrue
    }
}

Describe 'Window frame' {
    It 'switches the maximize glyph and the root margin' {
        Sync-AkariWindowFrame
        [int][char][string]$UI.Main_BtnMaximize.Content | Should -Be 0xE922
        $UI.Main_Root.Margin.Left | Should -Be 0
        $script:Window.WindowState = 'Maximized'
        Sync-AkariWindowFrame
        [int][char][string]$UI.Main_BtnMaximize.Content | Should -Be 0xE923
        $UI.Main_Root.Margin.Left | Should -BeGreaterThan 0
        $UI.Main_BtnMaximize.ToolTip | Should -Be (Get-AkariShellTestString 'titlebar.restaurar')
    }
}

Describe 'Toast, paths and URLs' {
    It 'shows the toast text' {
        Show-AkariToast -Text 'Copiado'
        $UI.Main_ToastText.Text | Should -Be 'Copiado'
        $UI.Main_ToastHost.Visibility | Should -Be 'Visible'
        (Get-AkariShellState).ToastTimer.IsEnabled | Should -BeTrue
        (Get-AkariShellState).ToastTimer.Stop()
    }

    It 'rejects a non-https URL' {
        { Open-AkariUrl -Url 'http://example.com' } | Should -Throw
    }

    It 'opens https URLs with Start-Process' {
        Mock Start-Process {}
        Open-AkariUrl -Url 'https://github.com/KhadaRyuuku'
        Should -Invoke Start-Process -Times 1 -ParameterFilter { $FilePath -eq 'https://github.com/KhadaRyuuku' }
    }

    It 'opens folders with the absolute explorer.exe and selects files' {
        Mock Start-Process {}
        Open-AkariPath -Path $TestDrive -Select
        Should -Invoke Start-Process -Times 1 -ParameterFilter { $FilePath -eq (Join-Path $env:SystemRoot 'explorer.exe') -and $ArgumentList -like '/select,*' }
    }

    It 'reports a missing folder with erro.abrirPasta' {
        Mock Start-Process {}
        Open-AkariPath -Path (Join-Path $TestDrive 'nao-existe')
        Should -Invoke Start-Process -Times 0
        $UI.Main_ToastText.Text | Should -BeLike 'erro.abrirPasta|*'
        @($script:StubLogCalls | Where-Object { $_.Level -eq 'AVISO' }).Count | Should -Be 1
        (Get-AkariShellState).ToastTimer.Stop()
    }
}

Describe 'Closing and restart' {
    It 'cancels the close while busy and asks' {
        $script:StubBusy = $true
        $args0 = [System.ComponentModel.CancelEventArgs]::new()
        Invoke-AkariWindowClosing -CancelEvent $args0
        $args0.Cancel | Should -BeTrue
        $UI.DlgMessage_Title.Text | Should -Be 'dlg.sair.ocupado.titulo'
    }

    It 'lets the window close when idle' {
        $args0 = [System.ComponentModel.CancelEventArgs]::new()
        Invoke-AkariWindowClosing -CancelEvent $args0
        $args0.Cancel | Should -BeFalse
    }

    It 'skips the shutdown while Restart-AkariUi swaps the window' {
        Mock Stop-AkariAsyncAll {}
        $script:AkariRestarting = $true
        try { Invoke-AkariShutdown } finally { $script:AkariRestarting = $false }
        Should -Invoke Stop-AkariAsyncAll -Times 0
    }

    It 'Restart-AkariUi refuses while busy' {
        $script:StubBusy = $true
        Mock Set-AkariSetting {}
        Restart-AkariUi -Language en
        Should -Invoke Set-AkariSetting -Times 0
        (Get-AkariShellState).DialogCurrent | Should -Be 'Message'
    }

    It 'Restart-AkariUi saves the language and rebuilds the window' {
        Mock Invoke-AkariStartup {}
        Mock Initialize-AkariI18n {}
        $old = $script:Window
        $oldRoot = $UI.Main_Root
        Mock Initialize-AkariMainWindow {
            $w = [System.Windows.Window]::new()
            $w.WindowStyle = 'None'; $w.ShowInTaskbar = $false; $w.ShowActivated = $false; $w.Width = 10; $w.Height = 10; $w.Opacity = 0
            (Get-AkariShellState).Window = $w
            return $w
        }
        Restart-AkariUi -Language en
        $script:StubSettings.idioma | Should -Be 'en'
        Should -Invoke Initialize-AkariI18n -Times 1 -ParameterFilter { $Language -eq 'en' }
        Should -Invoke Invoke-AkariStartup -Times 1
        $UI.ContainsKey('Main_Root') | Should -BeFalse -Because '$UI is cleared before the new window is built'
        [object]::ReferenceEquals($oldRoot, $UI['Main_Root']) | Should -BeFalse
        $old.IsVisible | Should -BeFalse
        [bool](Get-Variable -Name AkariRestarting -Scope Script -ValueOnly) | Should -BeFalse
        $script:StubSettings.idioma = 'pt-BR'
        (Get-AkariShellState).Window.Close()
    }
}
}

Describe 'Window geometry (pure)' {
    It 'maximized margin = part of the window outside the work area (<Case>)' -ForEach @(
        @{ Case = 'taskbar at the bottom, 96 DPI'; Win = @(-7, -7, 1934, 1056); Work = @(0, 0, 1920, 1040); Scale = 1.0; Expected = @(7, 7, 7, 9) }
        @{ Case = 'taskbar at the top'; Win = @(-7, -7, 1934, 1094); Work = @(0, 40, 1920, 1040); Scale = 1.0; Expected = @(7, 47, 7, 7) }
        @{ Case = '150% DPI'; Win = @(-11, -11, 2902, 1586); Work = @(0, 0, 2880, 1560); Scale = 1.5; Expected = @(7.33, 7.33, 7.33, 10) }
        @{ Case = 'second monitor on the left'; Win = @(-1927, -7, 1934, 1094); Work = @(-1920, 0, 1920, 1080); Scale = 1.0; Expected = @(7, 7, 7, 7) }
    ) {
        $m = ConvertTo-AkariMaximizedMargin -WindowRect ([System.Windows.Rect]::new($Win[0], $Win[1], $Win[2], $Win[3])) `
            -WorkArea ([System.Windows.Rect]::new($Work[0], $Work[1], $Work[2], $Work[3])) -ScaleX $Scale -ScaleY $Scale
        [math]::Round($m.Left, 2) | Should -Be $Expected[0]
        [math]::Round($m.Top, 2) | Should -Be $Expected[1]
        [math]::Round($m.Right, 2) | Should -Be $Expected[2]
        [math]::Round($m.Bottom, 2) | Should -Be $Expected[3]
    }

    It 'never returns a negative margin' {
        $m = ConvertTo-AkariMaximizedMargin -WindowRect ([System.Windows.Rect]::new(10, 10, 100, 100)) -WorkArea ([System.Windows.Rect]::new(0, 0, 1920, 1040))
        $m.Left + $m.Top + $m.Right + $m.Bottom | Should -Be 0
    }

    It 'limits the window to the work area of its monitor plus the frame' {
        $s = ConvertTo-AkariWindowLimit -WorkArea ([System.Windows.Rect]::new(1920, 0, 2560, 1400)) -ScaleX 1.25 -ScaleY 1.25 -FrameX 8 -FrameY 8
        $s.Width | Should -Be 2064
        $s.Height | Should -Be 1136
    }

    It 'a 1920x1080 screen at 150% still fits the minimum window (900x600)' {
        $s = ConvertTo-AkariWindowLimit -WorkArea ([System.Windows.Rect]::new(0, 0, 1920, 1040)) -ScaleX 1.5 -ScaleY 1.5 -FrameX 0 -FrameY 0
        $s.Width | Should -Be 1280
        [math]::Floor($s.Height) | Should -Be 693
    }
}

Describe 'Restart-AkariUi and the restart strip' {
    BeforeEach {
        Reset-AkariShellTestState
        Mock Invoke-AkariUiLater { & $ScriptBlock }
        $null = Initialize-AkariMainWindow
        Mock Invoke-AkariStartup {}
        Mock Initialize-AkariI18n {}
        Mock Show-AkariRebootBanner {}
        Mock Initialize-AkariMainWindow {
            $w = [System.Windows.Window]::new()
            $w.WindowStyle = 'None'; $w.ShowInTaskbar = $false; $w.ShowActivated = $false; $w.Width = 10; $w.Height = 10; $w.Opacity = 0
            (Get-AkariShellState).Window = $w
            return $w
        }
    }
    AfterEach { (Get-AkariShellState).Window.Close(); $script:StubSettings.idioma = 'pt-BR' }

    It 'keeps "Depois" across the restart' {
        $state = Get-AkariShellState
        $state.RebootPending = 2
        $state.RebootDismissed = $true
        Restart-AkariUi -Language en
        Should -Invoke Show-AkariRebootBanner -Times 0
    }

    It 'shows the pending restarts again when they were not dismissed' {
        (Get-AkariShellState).RebootPending = 2
        Restart-AkariUi -Language en
        Should -Invoke Show-AkariRebootBanner -Times 1 -ParameterFilter { $Count -eq 2 }
    }
}
