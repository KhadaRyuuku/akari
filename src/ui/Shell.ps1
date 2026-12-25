#Requires -Version 5.1
# Akari Optimizer v5 - src/ui/Shell.ps1 (owner: UI-Shell)
# Window shell: Import-AkariXaml, main window wiring (title bar, sidebar,
# navigation, banners, toast), lazy page loading and UI restart.
# Contract: docs/ARCHITECTURE.md sections 3, 14 and 22. Only defines functions.

function Get-AkariShellState {
    <#
    .SYNOPSIS
        Returns the shell state hashtable (script scope), creating it on first use.
    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $var = Get-Variable -Name 'AkariShellState' -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $var -or $null -eq $var.Value) {
        $script:AkariShellState = @{
            Window             = $null
            Mutex              = $null
            CurrentPage        = $null
            Pages              = @{}
            SidebarCollapsed   = $false
            SidebarNarrow      = $false
            SidebarPreference  = $false
            SidebarOverride    = $null
            ToastTimer         = $null
            SystemInfo         = $null
            Protection         = $null
            ForceClose         = $false
            DialogCache        = @{}
            DialogCurrent      = $null
            DialogContext      = $null
            DialogQueue        = New-Object System.Collections.Generic.List[object]
            DialogSuspended    = $null
            ProgressLog        = $null
            RebootPending      = 0
            RebootDismissed    = $false
            FlowContexts       = @{}
            FlowJobs           = @{}
            FlowHandle         = $null
            PendingFocus       = $null
            UpdateCheck        = $null
        }
    }
    return $script:AkariShellState
}

function Get-AkariObjectValue {
    <#
    .SYNOPSIS
        Reads a field from a hashtable, an Akari.BindableItem or a PSCustomObject without
        failing under StrictMode when the field does not exist.
        Collections are returned to the pipeline (enumerated): wrap the call in @() for arrays.
    .PARAMETER InputObject
        Object to read.
    .PARAMETER Name
        Field name.
    .PARAMETER Default
        Value returned when the field does not exist.
    .OUTPUTS
        System.Object
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$InputObject,

        [Parameter(Mandatory)]
        [string]$Name,

        [AllowNull()]
        [object]$Default = $null
    )
    if ($null -eq $InputObject) { return $Default }
    if ($InputObject -is [System.Collections.IDictionary]) {
        if ($InputObject.Contains($Name)) { return $InputObject[$Name] }
        return $Default
    }
    if ($null -ne $InputObject.PSObject.Methods['Has']) {
        if ($InputObject.Has($Name)) { return $InputObject[$Name] }
        return $Default
    }
    $prop = $InputObject.PSObject.Properties[$Name]
    if ($null -ne $prop) { return $prop.Value }
    return $Default
}

function Get-AkariXamlGlobalName {
    <#
    .SYNOPSIS
        x:Name / Name values of a XAML document that are not inside a template, a style
        or a resource section (the names Import-AkariXaml registers in $UI).
    .PARAMETER Xml
        Parsed XAML document.
    .OUTPUTS
        System.String[]
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [xml]$Xml
    )
    $xamlNs = 'http://schemas.microsoft.com/winfx/2006/xaml'
    $names = New-Object System.Collections.Generic.List[string]
    $stack = New-Object System.Collections.Stack
    $stack.Push(@($Xml.DocumentElement, $false))
    while ($stack.Count -gt 0) {
        $pair = $stack.Pop()
        $node = $pair[0]
        $ln = $node.LocalName
        $scoped = [bool]$pair[1] -or $ln -like '*Template' -or $ln -eq 'Style' -or $ln -eq 'ResourceDictionary' -or $ln -like '*.Resources'
        if (-not $scoped) {
            $n = $node.GetAttribute('Name', $xamlNs)
            if (-not $n) { $n = $node.GetAttribute('Name') }
            if ($n) { $names.Add($n) }
        }
        foreach ($child in $node.ChildNodes) {
            if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element) { $stack.Push(@($child, $scoped)) }
        }
    }
    return , $names.ToArray()
}

function Import-AkariXaml {
    <#
    .SYNOPSIS
        Loads a XAML file and registers every global named element in $UI.
    .DESCRIPTION
        Reads the file as UTF-8, collects the global names (outside templates, styles and
        resource sections), parses it with XamlReader and stores $UI[<name>] = FindName(<name>).
        A name already in $UI or a name FindName cannot resolve throws.
    .PARAMETER Path
        XAML file.
    .OUTPUTS
        The root element.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateScript({ Test-Path -LiteralPath $_ -PathType Leaf })]
        [string]$Path
    )
    $ErrorActionPreference = 'Stop'
    $table = Get-Variable -Name 'UI' -ValueOnly -ErrorAction SilentlyContinue
    if ($table -isnot [hashtable]) { throw [System.InvalidOperationException]::new('$UI (hashtable) must exist before Import-AkariXaml (main.ps1 creates it).') }
    $text = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $Path).ProviderPath, [System.Text.Encoding]::UTF8)
    $names = Get-AkariXamlGlobalName -Xml ([xml]$text)
    foreach ($n in $names) {
        if ($table.ContainsKey($n)) { throw [System.InvalidOperationException]::new(("XAML name '{0}' from {1} is already registered in `$UI." -f $n, $Path)) }
    }
    $root = [System.Windows.Markup.XamlReader]::Parse($text)
    foreach ($n in $names) {
        $element = $root.FindName($n)
        if ($null -eq $element) { throw [System.InvalidOperationException]::new(("XAML name '{0}' from {1} was not found after parsing." -f $n, $Path)) }
        $table[$n] = $element
    }
    return $root
}

function Get-AkariNavItem {
    <#
    .SYNOPSIS
        The 9 navigation RadioButtons of the sidebar, in display order.
    .OUTPUTS
        System.Windows.Controls.RadioButton[]
    #>
    [CmdletBinding()]
    param()
    return @($UI.Main_NavPainel, $UI.Main_NavDiagnostico, $UI.Main_NavTweaks, $UI.Main_NavApps, $UI.Main_NavGpu,
        $UI.Main_NavScripts, $UI.Main_NavBackup, $UI.Main_NavLog, $UI.Main_NavConfig)
}

function Select-AkariNavItem {
    <#
    .SYNOPSIS
        Checks the sidebar item of a page (Uid = page name); no page unchecks all.
    .PARAMETER Name
        Page name or empty.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Name
    )
    foreach ($nav in (Get-AkariNavItem)) {
        if ($null -eq $nav) { continue }
        $nav.IsChecked = ($nav.Uid -eq $Name -and [bool]$Name)
    }
}

function Show-AkariUnexpectedError {
    <#
    .SYNOPSIS
        Logs an unexpected exception (ERRO) and shows the generic error dialog.
    .PARAMETER Exception
        The exception.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Exception]$Exception
    )
    $message = $Exception.Message
    if ($Exception -is [System.Management.Automation.RuntimeException] -and $null -ne $Exception.InnerException) {
        $message = $Exception.InnerException.Message
    }
    try { Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($message)) } catch { $null = $_ }
    try {
        Show-AkariMessage -Title (Get-AkariText -Key 'erro.inesperado.titulo') -Text (Get-AkariText -Key 'erro.inesperado.texto')
    } catch { $null = $_ }
}

function Invoke-AkariUiLater {
    <#
    .SYNOPSIS
        Runs a scriptblock on the UI thread after the current dispatcher work finishes
        (Background priority). Without a WPF Application it runs right away.
    .PARAMETER ScriptBlock
        Code to run (created on the UI runspace).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [scriptblock]$ScriptBlock
    )
    $app = [System.Windows.Application]::Current
    if ($null -eq $app) { & $ScriptBlock; return }
    [void]$app.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [System.Action]$ScriptBlock)
}

function Invoke-AkariPageFunction {
    <#
    .SYNOPSIS
        Calls <Verb>-Akari<Page>Page when the page controller defines it.
    .PARAMETER Verb
        Initialize, Enter, Exit or Sync.
    .PARAMETER Name
        Page name.
    .PARAMETER Parameter
        Passed to Enter- as -Parameter.
    .OUTPUTS
        System.Boolean: $true when the function exists.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Enter', 'Exit', 'Sync')]
        [string]$Verb,

        [Parameter(Mandatory)]
        [string]$Name,

        [hashtable]$Parameter
    )
    $cmd = Get-Command -Name ('{0}-Akari{1}Page' -f $Verb, $Name) -CommandType Function -ErrorAction SilentlyContinue
    if ($null -eq $cmd) { return $false }
    if ($PSBoundParameters.ContainsKey('Parameter') -and $null -ne $Parameter) { & $cmd -Parameter $Parameter | Out-Null }
    else { & $cmd | Out-Null }
    return $true
}

function Show-AkariPage {
    <#
    .SYNOPSIS
        Shows a page in Main_PageHost, loading it on the first navigation.
    .DESCRIPTION
        First time: calls Initialize-Akari<Page>Page (src/ui/pages/<Page>.ps1). The page root
        is the FrameworkElement it returns or, if it returns none, the element named <Page>_Root.
        Then Exit- of the current page, Enter- of the new one. A missing page throws
        a clear InvalidOperationException and keeps the current page.
    .PARAMETER Name
        Painel, Diagnostico, Tweaks, Apps, Gpu, Scripts, Backup, Log or Config.
    .PARAMETER Parameter
        Passed to Enter-Akari<Page>Page (example: Log with @{ Nivel = 'ERRO' }).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Painel', 'Diagnostico', 'Tweaks', 'Apps', 'Gpu', 'Scripts', 'Backup', 'Log', 'Config')]
        [string]$Name,

        [hashtable]$Parameter
    )
    $ErrorActionPreference = 'Stop'
    $state = Get-AkariShellState
    $hasParameter = $PSBoundParameters.ContainsKey('Parameter') -and $null -ne $Parameter

    if ($state.CurrentPage -eq $Name) {
        if ($hasParameter) { [void](Invoke-AkariPageFunction -Verb Enter -Name $Name -Parameter $Parameter) }
        Select-AkariNavItem -Name $Name
        return
    }

    if (-not $state.Pages.ContainsKey($Name)) {
        $init = Get-Command -Name ('Initialize-Akari{0}Page' -f $Name) -CommandType Function -ErrorAction SilentlyContinue
        if ($null -eq $init) {
            throw [System.InvalidOperationException]::new(("Page '{0}' is not available: function Initialize-Akari{0}Page was not found (src\ui\pages\{0}.ps1 is missing or was not loaded)." -f $Name))
        }
        $output = @(& $init)
        $root = $null
        foreach ($o in $output) { if ($o -is [System.Windows.FrameworkElement]) { $root = $o.psobject.BaseObject } }
        if ($null -eq $root) {
            $key = $Name + '_Root'
            if ($UI.ContainsKey($key)) { $root = $UI[$key] }
        }
        if ($null -eq $root) {
            throw [System.InvalidOperationException]::new(("Initialize-Akari{0}Page did not return the page root and no element is named {0}_Root." -f $Name))
        }
        $state.Pages[$Name] = $root
    }

    $old = $state.CurrentPage
    if ($old) {
        try { [void](Invoke-AkariPageFunction -Verb Exit -Name $old) }
        catch { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
    }
    $UI.Main_PageHost.Content = $state.Pages[$Name]
    $state.CurrentPage = $Name
    Select-AkariNavItem -Name $Name
    if ($hasParameter) { [void](Invoke-AkariPageFunction -Verb Enter -Name $Name -Parameter $Parameter) }
    else { [void](Invoke-AkariPageFunction -Verb Enter -Name $Name) }
}

function Invoke-AkariNavigation {
    <#
    .SYNOPSIS
        Show-AkariPage for UI events: an error is logged and shown, and the sidebar goes
        back to the current page.
    .PARAMETER Name
        Page name.
    .PARAMETER Parameter
        Passed to Show-AkariPage.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [hashtable]$Parameter
    )
    try {
        if ($PSBoundParameters.ContainsKey('Parameter') -and $null -ne $Parameter) { Show-AkariPage -Name $Name -Parameter $Parameter }
        else { Show-AkariPage -Name $Name }
    } catch {
        Show-AkariUnexpectedError -Exception $_.Exception
        Select-AkariNavItem -Name (Get-AkariShellState).CurrentPage
    }
}

function Get-AkariCurrentPage {
    <#
    .SYNOPSIS
        Name of the page in Main_PageHost ($null before the first navigation).
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return (Get-AkariShellState).CurrentPage
}

function Invoke-AkariPageRefresh {
    <#
    .SYNOPSIS
        Calls Sync-Akari<Page>Page of the pages already initialized (after a flow).
    .PARAMETER Name
        Only these pages. Default: every initialized page.
    #>
    [CmdletBinding()]
    param(
        [string[]]$Name
    )
    $state = Get-AkariShellState
    $targets = @($state.Pages.Keys | Sort-Object)
    if ($PSBoundParameters.ContainsKey('Name') -and $null -ne $Name) { $targets = @($targets | Where-Object { $Name -contains $_ }) }
    foreach ($page in $targets) {
        try { [void](Invoke-AkariPageFunction -Verb Sync -Name $page) }
        catch { Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
    }
}

function Set-AkariSidebarCollapsed {
    <#
    .SYNOPSIS
        Collapses (56 px, icons + tooltips) or expands (220 px) the sidebar.
    .DESCRIPTION
        Visual only: does not change settings.sidebarRecolhida (Switch-AkariSidebar does).
    .PARAMETER Collapsed
        $true = 56 px.
    .PARAMETER Animate
        200 ms animation (D.Normal, E.Out) of the width and the padding.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [bool]$Collapsed,

        [switch]$Animate
    )
    if (-not $PSCmdlet.ShouldProcess('Main_Sidebar', 'Set collapsed state')) { return }
    $sidebar = $UI.Main_Sidebar
    $widthKey = 'S.Sidebar'
    $padding = [System.Windows.Thickness]::new(10)
    if ($Collapsed) {
        $widthKey = 'S.SidebarCollapsed'
        $padding = [System.Windows.Thickness]::new(8, 10, 8, 10)
    }
    $width = [double]$sidebar.FindResource($widthKey)
    $fromWidth = $sidebar.ActualWidth
    if ($fromWidth -le 0) { $fromWidth = $sidebar.Width }
    $fromPadding = $sidebar.Padding

    $sidebar.BeginAnimation([System.Windows.FrameworkElement]::WidthProperty, $null)
    $sidebar.BeginAnimation([System.Windows.Controls.Border]::PaddingProperty, $null)
    $sidebar.Width = $width
    $sidebar.Padding = $padding
    if ($Animate -and $fromWidth -gt 0 -and [math]::Abs($fromWidth - $width) -gt 0.5) {
        $duration = [System.Windows.Duration]$sidebar.FindResource('D.Normal')
        $ease = $sidebar.FindResource('E.Out')
        $wa = [System.Windows.Media.Animation.DoubleAnimation]::new($fromWidth, $width, $duration)
        $wa.EasingFunction = $ease
        $wa.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
        $pa = [System.Windows.Media.Animation.ThicknessAnimation]::new($fromPadding, $padding, $duration)
        $pa.EasingFunction = $ease
        $pa.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
        $sidebar.BeginAnimation([System.Windows.FrameworkElement]::WidthProperty, $wa)
        $sidebar.BeginAnimation([System.Windows.Controls.Border]::PaddingProperty, $pa)
    }

    $align = [System.Windows.HorizontalAlignment]::Left
    if ($Collapsed) { $align = [System.Windows.HorizontalAlignment]::Center }
    foreach ($nav in (Get-AkariNavItem)) {
        [System.Windows.Controls.ToolTipService]::SetIsEnabled($nav, $Collapsed)
        $nav.HorizontalContentAlignment = $align
    }
    if ($Collapsed) {
        $UI.Main_AdminText.Visibility = [System.Windows.Visibility]::Collapsed
        $UI.Main_AdminCard.Height = 38
        $UI.Main_AdminCard.Padding = [System.Windows.Thickness]::new(11, 0, 0, 0)
        $UI.Main_BtnSidebar.Width = 40
        $UI.Main_BtnSidebar.Content = [string][char]0xE89F
    } else {
        $UI.Main_AdminText.Visibility = [System.Windows.Visibility]::Visible
        $UI.Main_AdminCard.Height = [double]::NaN
        $UI.Main_AdminCard.Padding = [System.Windows.Thickness]::new(12, 10, 12, 10)
        $UI.Main_BtnSidebar.Width = 44
        $UI.Main_BtnSidebar.Content = [string][char]0xE8A0
    }
    (Get-AkariShellState).SidebarCollapsed = $Collapsed
}

function Get-AkariSidebarTarget {
    <#
    .SYNOPSIS
        Collapsed state the sidebar should have now: manual override while the window is
        narrow, otherwise narrow window (< 1000 px) or the saved preference.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $state = Get-AkariShellState
    if ($null -ne $state.SidebarOverride) { return [bool]$state.SidebarOverride }
    return ([bool]$state.SidebarNarrow -or [bool]$state.SidebarPreference)
}

function Switch-AkariSidebar {
    <#
    .SYNOPSIS
        Main_BtnSidebar: toggles the sidebar. Wide window: saves sidebarRecolhida.
        Narrow window (auto-collapsed): temporary override, nothing saved.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariShellState
    $next = -not [bool]$state.SidebarCollapsed
    if ($state.SidebarNarrow) {
        $state.SidebarOverride = $next
    } else {
        $state.SidebarPreference = $next
        Set-AkariSetting -Name 'sidebarRecolhida' -Value $next
    }
    Set-AkariSidebarCollapsed -Collapsed $next -Animate
}

function Sync-AkariSidebarAuto {
    <#
    .SYNOPSIS
        Collapses the sidebar below 1000 px of window width and restores it above,
        without touching settings.sidebarRecolhida.
    .PARAMETER Width
        Current window width (DIPs).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [double]$Width
    )
    $state = Get-AkariShellState
    $narrow = $Width -lt 1000
    if ($narrow -eq [bool]$state.SidebarNarrow) { return }
    $state.SidebarNarrow = $narrow
    $state.SidebarOverride = $null
    $target = Get-AkariSidebarTarget
    if ($target -ne [bool]$state.SidebarCollapsed) { Set-AkariSidebarCollapsed -Collapsed $target -Animate }
}

function ConvertTo-AkariMaximizedMargin {
    <#
    .SYNOPSIS
        Pure computation of the Main_Root margin of a maximized window: the part of the
        window outside the monitor work area, in DIPs (never negative).
    .PARAMETER WindowRect
        Window client rectangle on the screen, in device pixels.
    .PARAMETER WorkArea
        Work area of the monitor, in device pixels.
    .PARAMETER ScaleX
        Device pixels per DIP, horizontal (1.0 at 96 DPI).
    .PARAMETER ScaleY
        Device pixels per DIP, vertical.
    .OUTPUTS
        System.Windows.Thickness
    #>
    [CmdletBinding()]
    [OutputType([System.Windows.Thickness])]
    param(
        [Parameter(Mandatory)]
        [System.Windows.Rect]$WindowRect,

        [Parameter(Mandatory)]
        [System.Windows.Rect]$WorkArea,

        [ValidateRange(0.1, 10)]
        [double]$ScaleX = 1,

        [ValidateRange(0.1, 10)]
        [double]$ScaleY = 1
    )
    $left = [math]::Max([double]0, ($WorkArea.Left - $WindowRect.Left) / $ScaleX)
    $top = [math]::Max([double]0, ($WorkArea.Top - $WindowRect.Top) / $ScaleY)
    $right = [math]::Max([double]0, ($WindowRect.Right - $WorkArea.Right) / $ScaleX)
    $bottom = [math]::Max([double]0, ($WindowRect.Bottom - $WorkArea.Bottom) / $ScaleY)
    return [System.Windows.Thickness]::new($left, $top, $right, $bottom)
}

function ConvertTo-AkariWindowLimit {
    <#
    .SYNOPSIS
        Pure computation of MaxWidth/MaxHeight for a borderless window: the work area of
        its monitor (device pixels -> DIPs) plus the frame Windows keeps off-screen.
    .PARAMETER WorkArea
        Work area of the monitor, in device pixels.
    .PARAMETER ScaleX
        Device pixels per DIP, horizontal.
    .PARAMETER ScaleY
        Device pixels per DIP, vertical.
    .PARAMETER FrameX
        Off-screen frame per side, horizontal (DIPs).
    .PARAMETER FrameY
        Off-screen frame per side, vertical (DIPs).
    .OUTPUTS
        System.Windows.Size
    #>
    [CmdletBinding()]
    [OutputType([System.Windows.Size])]
    param(
        [Parameter(Mandatory)]
        [System.Windows.Rect]$WorkArea,

        [ValidateRange(0.1, 10)]
        [double]$ScaleX = 1,

        [ValidateRange(0.1, 10)]
        [double]$ScaleY = 1,

        [ValidateRange(0, 100)]
        [double]$FrameX = 0,

        [ValidateRange(0, 100)]
        [double]$FrameY = 0
    )
    return [System.Windows.Size]::new($WorkArea.Width / $ScaleX + 2 * $FrameX, $WorkArea.Height / $ScaleY + 2 * $FrameY)
}

function Get-AkariWindowScreen {
    <#
    .SYNOPSIS
        Monitor data of a shown window: client rectangle and work area of its own monitor
        (device pixels) and the DPI scale. $null before the window has an HWND.
    .PARAMETER Window
        The main window.
    .OUTPUTS
        PSCustomObject { WindowRect; WorkArea; ScaleX; ScaleY } or $null.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Windows.Window]$Window
    )
    $source = [System.Windows.PresentationSource]::FromVisual($Window)
    if ($null -eq $source) { return $null }
    $hwnd = [System.Windows.Interop.WindowInteropHelper]::new($Window).Handle
    if ($hwnd -eq [IntPtr]::Zero) { return $null }
    $toDevice = $source.CompositionTarget.TransformToDevice
    $work = [System.Windows.Forms.Screen]::FromHandle($hwnd).WorkingArea
    $origin = $Window.PointToScreen([System.Windows.Point]::new(0, 0))
    return [pscustomobject]@{
        WindowRect = [System.Windows.Rect]::new($origin.X, $origin.Y, $Window.ActualWidth * $toDevice.M11, $Window.ActualHeight * $toDevice.M22)
        WorkArea   = [System.Windows.Rect]::new($work.Left, $work.Top, $work.Width, $work.Height)
        ScaleX     = $toDevice.M11
        ScaleY     = $toDevice.M22
    }
}

function Get-AkariMaximizedMargin {
    <#
    .SYNOPSIS
        Margin that keeps Main_Root inside the work area of the window's monitor while
        maximized (WindowChrome places part of the window outside the screen).
    .PARAMETER Window
        The main window.
    .OUTPUTS
        System.Windows.Thickness
    #>
    [CmdletBinding()]
    [OutputType([System.Windows.Thickness])]
    param(
        [Parameter(Mandatory)]
        [System.Windows.Window]$Window
    )
    $fallback = [System.Windows.SystemParameters]::WindowResizeBorderThickness
    try {
        $screen = Get-AkariWindowScreen -Window $Window
        if ($null -eq $screen) { return $fallback }
        return (ConvertTo-AkariMaximizedMargin -WindowRect $screen.WindowRect -WorkArea $screen.WorkArea -ScaleX $screen.ScaleX -ScaleY $screen.ScaleY)
    } catch {
        return $fallback
    }
}

function Sync-AkariWindowFrame {
    <#
    .SYNOPSIS
        Maximize/restore glyph (E922/E923) and tooltip, and the Main_Root margin that
        compensates the border WindowChrome pushes off-screen when maximized.
    .PARAMETER Margin
        Margin to use when maximized (tests); default: measured on the window's monitor.
    #>
    [CmdletBinding()]
    param(
        [System.Nullable[System.Windows.Thickness]]$Margin
    )
    $window = (Get-AkariShellState).Window
    if ($null -eq $window) { return }
    $maximized = $window.WindowState -eq [System.Windows.WindowState]::Maximized
    $button = $UI.Main_BtnMaximize
    if ($maximized) {
        $button.Content = [string][char]0xE923
        $key = 'titlebar.restaurar'
        if ($null -ne $Margin) { $UI.Main_Root.Margin = $Margin.Value } else { $UI.Main_Root.Margin = Get-AkariMaximizedMargin -Window $window }
    } else {
        $button.Content = [string][char]0xE922
        $key = 'titlebar.maximizar'
        $UI.Main_Root.Margin = [System.Windows.Thickness]::new(0)
    }
    $button.SetResourceReference([System.Windows.FrameworkElement]::ToolTipProperty, $key)
    $button.SetResourceReference([System.Windows.Automation.AutomationProperties]::NameProperty, $key)
}

function Sync-AkariWindowLimit {
    <#
    .SYNOPSIS
        Limits MaxWidth/MaxHeight to the work area of the monitor the window is on (plus
        the off-screen frame), so a maximized borderless window never covers the taskbar.
    #>
    [CmdletBinding()]
    param()
    $window = (Get-AkariShellState).Window
    if ($null -eq $window) { return }
    try {
        $screen = Get-AkariWindowScreen -Window $window
        if ($null -eq $screen) { return }
        $primary = [System.Windows.SystemParameters]::WorkArea
        $frameX = [math]::Max([double]0, ([System.Windows.SystemParameters]::MaximizedPrimaryScreenWidth - $primary.Width) / 2)
        $frameY = [math]::Max([double]0, ([System.Windows.SystemParameters]::MaximizedPrimaryScreenHeight - $primary.Height) / 2)
        $limit = ConvertTo-AkariWindowLimit -WorkArea $screen.WorkArea -ScaleX $screen.ScaleX -ScaleY $screen.ScaleY -FrameX $frameX -FrameY $frameY
        $window.MaxWidth = $limit.Width
        $window.MaxHeight = $limit.Height
    } catch {
        $null = $_
    }
}

function Show-AkariToast {
    <#
    .SYNOPSIS
        Short notice at the bottom of the content area ("Copiado", "Log copiado"); hides after 2 s.
    .PARAMETER Text
        Localized text.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Text
    )
    $state = Get-AkariShellState
    $UI.Main_ToastText.Text = $Text
    $toast = $UI.Main_ToastHost
    $toast.Visibility = [System.Windows.Visibility]::Visible
    $fade = [System.Windows.Media.Animation.DoubleAnimation]::new(0, 1, [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(150)))
    $toast.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fade)
    if ($null -eq $state.ToastTimer) {
        $timer = [System.Windows.Threading.DispatcherTimer]::new()
        $timer.Interval = [TimeSpan]::FromSeconds(2)
        $timer.Add_Tick({
                $s = Get-AkariShellState
                $s.ToastTimer.Stop()
                if ($UI.ContainsKey('Main_ToastHost')) { $UI.Main_ToastHost.Visibility = [System.Windows.Visibility]::Collapsed }
            })
        $state.ToastTimer = $timer
    }
    $state.ToastTimer.Stop()
    $state.ToastTimer.Start()
}

function Open-AkariPath {
    <#
    .SYNOPSIS
        Opens a folder in Explorer (or selects a file with -Select). Failure: AVISO in the
        log and a toast with erro.abrirPasta.
    .PARAMETER Path
        Folder or file.
    .PARAMETER Select
        Opens the parent folder with the item selected.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [switch]$Select
    )
    $explorer = Join-Path ([Environment]::GetFolderPath('Windows')) 'explorer.exe'
    try {
        if (-not (Test-Path -LiteralPath $Path)) { throw [System.IO.FileNotFoundException]::new($Path) }
        if ($Select) { Start-Process -FilePath $explorer -ArgumentList ('/select,"{0}"' -f $Path) -ErrorAction Stop }
        else { Start-Process -FilePath $explorer -ArgumentList ('"{0}"' -f $Path) -ErrorAction Stop }
    } catch {
        $text = Get-AkariText -Key 'erro.abrirPasta' -Arguments @($Path)
        Write-AkariLog -Level AVISO -Message $text
        Show-AkariToast -Text $text
    }
}

function Open-AkariUrl {
    <#
    .SYNOPSIS
        Opens an https:// address in the default browser.
    .PARAMETER Url
        Address; only https is accepted.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^https://[^\s"]+$')]
        [string]$Url
    )
    try {
        Start-Process -FilePath $Url -ErrorAction Stop
    } catch {
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
}

function Save-AkariWindowSetting {
    <#
    .SYNOPSIS
        Saves the window size and state in settings.janela (restored on the next start).
    #>
    [CmdletBinding()]
    param()
    $window = (Get-AkariShellState).Window
    if ($null -eq $window) { return }
    $maximized = $window.WindowState -eq [System.Windows.WindowState]::Maximized
    $width = $window.Width
    $height = $window.Height
    if ($maximized -and -not $window.RestoreBounds.IsEmpty) {
        $width = $window.RestoreBounds.Width
        $height = $window.RestoreBounds.Height
    }
    if ([double]::IsNaN($width) -or $width -lt 900) { $width = 900 }
    if ([double]::IsNaN($height) -or $height -lt 600) { $height = 600 }
    Set-AkariSetting -Name 'janela' -Value ([pscustomobject]@{
            largura    = [int][math]::Round($width)
            altura     = [int][math]::Round($height)
            maximizada = [bool]$maximized
        })
}

function Restore-AkariWindowSetting {
    <#
    .SYNOPSIS
        Applies settings.janela (size, maximized) to the main window before it is shown.
    .PARAMETER Window
        The main window.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Windows.Window]$Window
    )
    $saved = Get-AkariSetting -Name 'janela'
    $width = Get-AkariObjectValue -InputObject $saved -Name 'largura'
    $height = Get-AkariObjectValue -InputObject $saved -Name 'altura'
    if ($null -ne $width -and [double]$width -ge 900) { $Window.Width = [double]$width }
    if ($null -ne $height -and [double]$height -ge 600) { $Window.Height = [double]$height }
    if ([bool](Get-AkariObjectValue -InputObject $saved -Name 'maximizada' -Default $false)) {
        $Window.WindowState = [System.Windows.WindowState]::Maximized
    }
}

function Invoke-AkariWindowClosing {
    <#
    .SYNOPSIS
        Closing handler: with a flow running, cancels the close and asks
        (dlg.sair.ocupado.*); "Fechar mesmo assim" closes.
    .PARAMETER CancelEvent
        CancelEventArgs of Window.Closing.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.ComponentModel.CancelEventArgs]$CancelEvent
    )
    $state = Get-AkariShellState
    if ([bool](Get-Variable -Name 'AkariRestarting' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)) { return }
    if ($state.ForceClose) { return }
    if (-not (Test-AkariBusy)) { return }
    $CancelEvent.Cancel = $true
    Show-AkariPriorityMessage -Tag 'exit' -Title (Get-AkariText -Key 'dlg.sair.ocupado.titulo') -Text (Get-AkariText -Key 'dlg.sair.ocupado.texto') `
        -ConfirmText (Get-AkariText -Key 'dlg.sair.ocupado.fechar') -CancelText (Get-AkariText -Key 'dlg.sair.ocupado.esperar') -Danger `
        -OnConfirm {
        $s = Get-AkariShellState
        $s.ForceClose = $true
        $s.Window.Close()
    }
}

function Invoke-AkariShutdown {
    <#
    .SYNOPSIS
        Closed handler of the main window: leaves the page, stops the sampler and the
        jobs, saves the window, releases the mutex and shuts the application down.
        Skipped while Restart-AkariUi swaps the window ($script:AkariRestarting).
    #>
    [CmdletBinding()]
    param()
    if ([bool](Get-Variable -Name 'AkariRestarting' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)) { return }
    $state = Get-AkariShellState
    if ($state.CurrentPage) {
        try { [void](Invoke-AkariPageFunction -Verb Exit -Name $state.CurrentPage) } catch { $null = $_ }
    }
    try { Stop-AkariStatsSampler } catch { $null = $_ }
    try { Stop-AkariAsyncAll } catch { $null = $_ }
    try { Save-AkariWindowSetting } catch { $null = $_ }
    if ($null -ne $state.Mutex) {
        try { $state.Mutex.ReleaseMutex() } catch { $null = $_ }
        try { $state.Mutex.Dispose() } catch { $null = $_ }
        $state.Mutex = $null
    }
    $app = [System.Windows.Application]::Current
    if ($null -ne $app) { $app.Shutdown() }
}

function Initialize-AkariMainWindow {
    <#
    .SYNOPSIS
        Loads src/ui/MainWindow.xaml and wires the title bar, sidebar, navigation,
        banners and window events (ARCHITECTURE 3, step 11).
    .OUTPUTS
        System.Windows.Window (not shown).
    #>
    [CmdletBinding()]
    [OutputType([System.Windows.Window])]
    param()
    $ErrorActionPreference = 'Stop'
    $state = Get-AkariShellState
    $window = Import-AkariXaml -Path (Join-Path (Get-AkariPath -Name Src) 'ui\MainWindow.xaml')
    $state.Window = $window
    $state.ForceClose = $false

    $info = Get-AkariAppInfo
    $version = [string]$info.Versao
    $short = (@($version -split '\.') | Select-Object -First 2) -join '.'
    $UI.Main_TitleVersion.Text = Get-AkariText -Key 'app.versaoCurta' -Arguments @($short)
    $UI.Main_AdminVersion.Text = Get-AkariText -Key 'sidebar.admin.versao' -Arguments @($version)

    $runtime = Get-AkariRuntime
    if ([bool](Get-AkariObjectValue -InputObject $runtime -Name 'Admin' -Default $false)) {
        $UI.Main_AdminTitle.SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'sidebar.admin.titulo')
        $UI.Main_AdminCard.SetResourceReference([System.Windows.FrameworkElement]::ToolTipProperty, 'sidebar.admin.dica')
        $UI.Main_AdminIcon.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'B.RiskLowFg')
    } else {
        $UI.Main_AdminTitle.SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'sidebar.semAdmin.titulo')
        $UI.Main_AdminCard.SetResourceReference([System.Windows.FrameworkElement]::ToolTipProperty, 'sidebar.semAdmin.dica')
        $UI.Main_AdminIcon.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'B.RiskMedFg')
    }
    if ([bool](Get-AkariObjectValue -InputObject $runtime -Name 'DryRun' -Default $false)) {
        $UI.Main_DryRunBanner.Visibility = [System.Windows.Visibility]::Visible
    }

    $UI.Main_BtnMinimize.Add_Click({ (Get-AkariShellState).Window.WindowState = [System.Windows.WindowState]::Minimized })
    $UI.Main_BtnMaximize.Add_Click({
            $w = (Get-AkariShellState).Window
            if ($w.WindowState -eq [System.Windows.WindowState]::Maximized) { $w.WindowState = [System.Windows.WindowState]::Normal }
            else { $w.WindowState = [System.Windows.WindowState]::Maximized }
        })
    $UI.Main_BtnClose.Add_Click({ (Get-AkariShellState).Window.Close() })
    $UI.Main_BtnSidebar.Add_Click({ Switch-AkariSidebar })
    foreach ($nav in (Get-AkariNavItem)) {
        # Checked, not Click: mouse, keyboard and screen readers (UI Automation Select) all raise it.
        # Select-AkariNavItem also does, but only for the page already shown.
        $nav.Add_Checked({ param($s) if ($s.Uid -ne (Get-AkariShellState).CurrentPage) { Invoke-AkariNavigation -Name $s.Uid } })
    }
    $UI.Main_UpdateView.Add_Click({ Hide-AkariUpdateBanner; Invoke-AkariNavigation -Name 'Config' })
    $UI.Main_UpdateClose.Add_Click({ Hide-AkariUpdateBanner })

    $window.Add_SourceInitialized({
            param($s)
            try {
                Initialize-AkariWindowChrome -Window $s
                Set-AkariGlassIntensity -Percent ([int](Get-AkariSetting -Name 'vidro')) -Window $s
            } catch {
                Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
            }
            Sync-AkariWindowLimit
            Sync-AkariWindowFrame
        })
    $window.Add_SizeChanged({ param($s) Sync-AkariSidebarAuto -Width $s.ActualWidth; Sync-AkariWindowFrame })
    $window.Add_StateChanged({ Sync-AkariWindowFrame; Invoke-AkariUiLater -ScriptBlock { Sync-AkariWindowLimit; Sync-AkariWindowFrame } })
    $window.Add_LocationChanged({ Sync-AkariWindowLimit })
    $window.Add_PreviewKeyDown({ Invoke-AkariDialogKey -KeyEvent $args[1] })
    $window.Add_Closing({ Invoke-AkariWindowClosing -CancelEvent $args[1] })
    $window.Add_Closed({ Invoke-AkariShutdown })

    Restore-AkariWindowSetting -Window $window
    $state.SidebarPreference = [bool](Get-AkariSetting -Name 'sidebarRecolhida')
    $state.SidebarNarrow = $window.Width -lt 1000 -and $window.WindowState -ne [System.Windows.WindowState]::Maximized
    $state.SidebarOverride = $null
    Set-AkariSidebarCollapsed -Collapsed (Get-AkariSidebarTarget)
    Sync-AkariWindowFrame
    return $window
}

function Complete-AkariStartup {
    <#
    .SYNOPSIS
        OnDone of the startup job: keeps SystemInfo and the system protection, imports
        the manifest (UI thread) and refreshes the pages.
    .PARAMETER Result
        Async result { Status; Output; Error }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    $state = Get-AkariShellState
    $info = $null
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Completed') {
        $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
        if ($output.Count -gt 0) {
            $last = $output[$output.Count - 1]
            $info = Get-AkariObjectValue -InputObject $last -Name 'Info'
            $state.SystemInfo = $info
            $state.Protection = Get-AkariObjectValue -InputObject $last -Name 'Protection'
        }
    } else {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @([string](Get-AkariObjectValue -InputObject $Result -Name 'Error')))
    }
    try {
        if ($null -ne $info) { [void](Import-AkariManifest -SystemInfo $info) } else { [void](Import-AkariManifest) }
    } catch {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
    Invoke-AkariPageRefresh
}

function Complete-AkariUpdateCheck {
    <#
    .SYNOPSIS
        OnDone of the update-check job: keeps the result for the version row of Config
        (UpdateCheck) and shows the update banner when a new version exists.
    .PARAMETER Result
        Async result whose Output is Test-AkariUpdate.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -ne 'Completed') { return }
    $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
    if ($output.Count -eq 0) { return }
    $update = $output[$output.Count - 1]
    (Get-AkariShellState).UpdateCheck = $update
    Invoke-AkariPageRefresh -Name 'Config'
    if ([bool](Get-AkariObjectValue -InputObject $update -Name 'Disponivel' -Default $false)) {
        Show-AkariUpdateBanner -Version ([string](Get-AkariObjectValue -InputObject $update -Name 'Nova'))
    }
}

function Invoke-AkariStartup {
    <#
    .SYNOPSIS
        ARCHITECTURE 3, step 12: shows Painel, starts the startup job (SystemInfo +
        protection -> manifest) and, if enabled, the update check.
    #>
    [CmdletBinding()]
    param()
    Invoke-AkariNavigation -Name 'Painel'
    try {
        [void](Invoke-AkariAsync -Name 'startup' -ScriptBlock {
                param($Job, $Arguments)
                $null = $Job, $Arguments
                [pscustomobject]@{ Info = (Get-AkariSystemInfo); Protection = (Get-AkariSystemProtection) }
            } -OnDone { param($Result) Complete-AkariStartup -Result $Result })
    } catch {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
    if ([bool](Get-AkariSetting -Name 'checarAtualizacoes')) {
        try {
            [void](Invoke-AkariAsync -Name 'update-check' -ScriptBlock {
                    param($Job, $Arguments)
                    $null = $Job, $Arguments
                    Test-AkariUpdate
                } -OnDone { param($Result) Complete-AkariUpdateCheck -Result $Result })
        } catch {
            Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
        }
    }
}

function Restart-AkariUi {
    <#
    .SYNOPSIS
        Reloads the interface in another language without ending the process
        (ARCHITECTURE 3 step 15 and 22.2).
    .DESCRIPTION
        Saves idioma, reloads the strings (index 1 of the merged dictionaries), closes the
        current window with $script:AkariRestarting set (Closed skips the shutdown), clears
        $UI, pages and dialog cache, builds a new window and shows it with Show().
    .PARAMETER Language
        pt-BR or en.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('pt-BR', 'en')]
        [string]$Language
    )
    $ErrorActionPreference = 'Stop'
    if (Test-AkariBusy) {
        Show-AkariPriorityMessage -Title (Get-AkariText -Key 'dlg.ocupado.titulo') -Text (Get-AkariText -Key 'erro.ocupado') -Tag 'busy'
        return
    }
    if (-not $PSCmdlet.ShouldProcess($Language, 'Restart the interface')) { return }
    $state = Get-AkariShellState
    $app = [System.Windows.Application]::Current

    Set-AkariSetting -Name 'idioma' -Value $Language
    Initialize-AkariI18n -Language $Language
    $dictionary = (Get-AkariI18nDictionary).psobject.BaseObject
    $merged = $app.Resources.MergedDictionaries
    if ($merged.Count -ge 2) { $merged[1] = $dictionary } else { $merged.Add($dictionary) }
    $sync = Get-Variable -Name 'AkariSync' -ValueOnly -ErrorAction SilentlyContinue
    if ($sync -is [System.Collections.IDictionary]) { $sync['Language'] = $Language }
    Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.idioma' -Arguments @((Get-AkariText -Key ('idioma.' + $Language))))

    if ($state.CurrentPage) {
        try { [void](Invoke-AkariPageFunction -Verb Exit -Name $state.CurrentPage) } catch { $null = $_ }
    }
    $old = $state.Window
    $script:AkariRestarting = $true
    try {
        if ($null -ne $old) { $old.Close() }
    } finally {
        $script:AkariRestarting = $false
    }
    $UI.Clear()
    $state.Pages.Clear()
    $state.CurrentPage = $null
    $state.DialogCache.Clear()
    $state.DialogCurrent = $null
    $state.DialogContext = $null
    $state.DialogQueue.Clear()
    $state.DialogSuspended = $null
    Remove-AkariProgressLogHook
    $state.ToastTimer = $null

    $window = Initialize-AkariMainWindow
    if ($null -ne $app) { $app.MainWindow = $window }
    $window.Show()
    Invoke-AkariStartup
    if ($state.RebootPending -gt 0 -and -not [bool]$state.RebootDismissed) { Show-AkariRebootBanner -Count $state.RebootPending }
}
