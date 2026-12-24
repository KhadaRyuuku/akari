#Requires -Version 5.1
# Akari Optimizer v5 - src/ui/pages/Log.ps1 (owner: UI-Pages)
# Log page controller: session log console bound to the collection of Get-AkariLogEntry
# (the core's own ObservableCollection, ARCHITECTURE 22.9), level chips with live counts,
# auto-scroll that pauses while the user reads above the end, copy, export and logs folder.
# Contract: docs/ARCHITECTURE.md sections 6, 13.3, 15 and 22. Only defines functions.
# The list is bound once through a ListCollectionView: new lines arrive by CollectionChanged
# (UI thread) and only the counters change; nothing rebuilds the list.

function Get-AkariLogPageLevel {
    <#
    .SYNOPSIS
        Filters of the console, in chip order ('all' = every level).
    .OUTPUTS
        System.String[]
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    return @('all', 'INFO', 'OK', 'AVISO', 'ERRO')
}

function Get-AkariLogPageState {
    <#
    .SYNOPSIS
        Returns the Log page state hashtable (script scope), creating it on first use.
    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $var = Get-Variable -Name 'AkariLog' -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $var -or $null -eq $var.Value) {
        $script:AkariLog = @{
            Root      = $null
            Entries   = $null
            View      = $null
            Handler   = $null
            Chips     = $null
            Counts    = @{ all = 0; INFO = 0; OK = 0; AVISO = 0; ERRO = 0 }
            Nivel     = 'all'
            RolarAuto = $true
            Seguir    = $true
            Visible   = $false
            Timer     = $null
            Scroll    = $null
            Window    = $null
            TrimBase  = $null
        }
    }
    return $script:AkariLog
}

# ---------------------------------------------------------------- pure helpers

function Get-AkariLogPageCount {
    <#
    .SYNOPSIS
        Number of entries per level, plus 'all'.
    .PARAMETER Entry
        LogEntry rows (BindableItem, hashtable or PSCustomObject).
    .OUTPUTS
        System.Collections.Hashtable with all, INFO, OK, AVISO, ERRO.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$Entry
    )
    $counts = @{ all = 0; INFO = 0; OK = 0; AVISO = 0; ERRO = 0 }
    foreach ($e in @($Entry)) {
        if ($null -eq $e) { continue }
        $counts.all++
        $level = [string](Get-AkariObjectValue -InputObject $e -Name 'Nivel' -Default '')
        if ($level -and $level -ne 'all' -and $counts.ContainsKey($level)) { $counts[$level]++ }
    }
    return $counts
}

function Format-AkariLogPageSubtitle {
    <#
    .SYNOPSIS
        Header subtitle: "Sessao de hoje - HH:mm" (or the day when the session began on another day).
    .PARAMETER Start
        Session start (Get-AkariLogSessionStart).
    .PARAMETER Now
        Reference time.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [datetime]$Start,

        [datetime]$Now = (Get-Date)
    )
    $hora = Format-AkariDate -Date $Start -Format hora
    if ($Start.Date -eq $Now.Date) { return (Get-AkariText -Key 'log.subtitulo' -Arguments @($hora)) }
    return (Get-AkariText -Key 'log.subtitulo.outroDia' -Arguments @((Format-AkariDate -Date $Start -Format dia), $hora))
}

function Test-AkariLogPageAtEnd {
    <#
    .SYNOPSIS
        True when the scroll position shows the last line (half a line of tolerance).
    .PARAMETER Offset
        VerticalOffset of the ScrollViewer.
    .PARAMETER Viewport
        ViewportHeight.
    .PARAMETER Extent
        ExtentHeight.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [double]$Offset,

        [Parameter(Mandatory)]
        [double]$Viewport,

        [Parameter(Mandatory)]
        [double]$Extent
    )
    return (($Offset + $Viewport) -ge ($Extent - 0.5))
}

function Get-AkariLogPageLevelFilter {
    <#
    .SYNOPSIS
        Levels for Get-AkariLogText / Export-AkariLog from the selected chip ($null = all).
    .OUTPUTS
        System.String[] or $null
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $state = Get-AkariLogPageState
    if ($state.Nivel -eq 'all') { return $null }
    return , @([string]$state.Nivel)
}

# ---------------------------------------------------------------- view

function Initialize-AkariLogPageData {
    <#
    .SYNOPSIS
        Binds the session collection to the console (once) and builds the level chips.
    .PARAMETER Entry
        Session collection; default Get-AkariLogEntry (the core's own collection).
    #>
    [CmdletBinding()]
    param(
        [System.Collections.ObjectModel.ObservableCollection[object]]$Entry
    )
    $ErrorActionPreference = 'Stop'
    $state = Get-AkariLogPageState
    if ($null -eq $Entry) { $Entry = Get-AkariLogEntry }
    Remove-AkariLogPageHook

    $state.Entries = $Entry
    $state.View = [System.Windows.Data.ListCollectionView]::new($Entry)
    $chips = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    foreach ($level in (Get-AkariLogPageLevel)) {
        $label = $null
        if ($level -eq 'all') { $label = Get-AkariText -Key 'log.filtro.tudo' }
        else { $label = Get-AkariText -Key ('log.nivel.' + $level.ToLowerInvariant()) }
        $chips.Add((ConvertTo-AkariBindableItem -Property @{ Nivel = $level; Rotulo = $label; Contagem = 0; Selecionado = ($level -eq 'all') }))
    }
    $state.Chips = $chips
    $state.Counts = Get-AkariLogPageCount -Entry @($Entry)
    $UI.Log_Niveis.ItemsSource = $chips
    $UI.Log_Lista.ItemsSource = $state.View

    $handler = [System.Collections.Specialized.NotifyCollectionChangedEventHandler] {
        param($s, $e)
        $null = $s
        # Never log from here: the collection is the session log itself (reentrancy)
        try { Receive-AkariLogPageChange -ChangeEvent $e } catch { Write-Verbose ('log page: ' + $_.Exception.Message) }
    }
    $Entry.add_CollectionChanged($handler)
    $state.Handler = $handler

    $rolar = Get-AkariSetting -Name 'logRolarAuto'
    $state.RolarAuto = ($null -eq $rolar) -or [bool]$rolar
    $state.Seguir = $true
    $UI.Log_RolarAuto.IsChecked = $state.RolarAuto

    Select-AkariLogPageLevel -Nivel 'all'
    Sync-AkariLogPageChip
    Sync-AkariLogPageSubtitle
}

function Remove-AkariLogPageHook {
    <#
    .SYNOPSIS
        Detaches the page from the session collection (before binding again after Restart-AkariUi).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $state = Get-AkariLogPageState
    if ($null -eq $state.Entries -or $null -eq $state.Handler) { return }
    if (-not $PSCmdlet.ShouldProcess('Log_Lista', 'Detach')) { return }
    try { $state.Entries.remove_CollectionChanged($state.Handler) } catch { $null = $_ }
    $state.Handler = $null
}

function Receive-AkariLogPageChange {
    <#
    .SYNOPSIS
        CollectionChanged of the session log: updates the counters and the empty state.
        The list itself follows the collection through the view.
    .PARAMETER ChangeEvent
        NotifyCollectionChangedEventArgs.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.Specialized.NotifyCollectionChangedEventArgs]$ChangeEvent
    )
    $state = Get-AkariLogPageState
    if ($ChangeEvent.Action -eq [System.Collections.Specialized.NotifyCollectionChangedAction]::Reset) {
        $state.Counts = Get-AkariLogPageCount -Entry @($state.Entries)
    } else {
        foreach ($pair in @(@{ Items = $ChangeEvent.OldItems; Delta = -1 }, @{ Items = $ChangeEvent.NewItems; Delta = 1 })) {
            if ($null -eq $pair.Items) { continue }
            foreach ($e in $pair.Items) {
                $level = [string](Get-AkariObjectValue -InputObject $e -Name 'Nivel' -Default '')
                $state.Counts.all = [Math]::Max(0, $state.Counts.all + $pair.Delta)
                if ($level -and $level -ne 'all' -and $state.Counts.ContainsKey($level)) {
                    $state.Counts[$level] = [Math]::Max(0, $state.Counts[$level] + $pair.Delta)
                }
            }
        }
        if ($ChangeEvent.Action -eq [System.Collections.Specialized.NotifyCollectionChangedAction]::Remove) {
            Move-AkariLogPageTrimmed -ChangeEvent $ChangeEvent
        }
    }
    Sync-AkariLogPageChip
    Sync-AkariLogPageEmpty
}

function Test-AkariLogPageLevelMatch {
    <#
    .SYNOPSIS
        True when an entry passes the selected level filter.
    .PARAMETER Entry
        LogEntry (BindableItem, hashtable or PSCustomObject).
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [object]$Entry
    )
    $state = Get-AkariLogPageState
    if ($null -eq $Entry) { return $false }
    if ($state.Nivel -eq 'all') { return $true }
    return ([string](Get-AkariObjectValue -InputObject $Entry -Name 'Nivel' -Default '') -eq [string]$state.Nivel)
}

function Move-AkariLogPageTrimmed {
    <#
    .SYNOPSIS
        Session limit (10 000 lines): the core removes the oldest lines from the top. When the
        console is not following the end, the offset goes back by the visible lines removed, so
        the lines the user is reading stay in place.
    .PARAMETER ChangeEvent
        NotifyCollectionChangedEventArgs of a Remove.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.Specialized.NotifyCollectionChangedEventArgs]$ChangeEvent
    )
    $state = Get-AkariLogPageState
    if ($state.RolarAuto -and $state.Seguir) { return }
    if ($ChangeEvent.OldStartingIndex -ne 0 -or $null -eq $ChangeEvent.OldItems) { return }
    $sv = $state.Scroll
    if ($null -eq $sv) { return }
    $removed = 0
    foreach ($e in $ChangeEvent.OldItems) { if (Test-AkariLogPageLevelMatch -Entry $e) { $removed++ } }
    if ($removed -eq 0) { return }
    # Several removals before the next layout: count from the offset already requested
    $base = $state.TrimBase
    if ($null -eq $base) { $base = $sv.VerticalOffset }
    if ($base -le 0) { return }
    $target = [Math]::Max(0, $base - $removed)
    $state.TrimBase = $target
    $sv.ScrollToVerticalOffset($target)
}

function Sync-AkariLogPageChip {
    <#
    .SYNOPSIS
        Copies the counters into the level chips.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariLogPageState
    if ($null -eq $state.Chips) { return }
    foreach ($chip in $state.Chips) { $chip['Contagem'] = [int]$state.Counts[[string]$chip['Nivel']] }
}

function Sync-AkariLogPageEmpty {
    <#
    .SYNOPSIS
        Shows "Nada registrado" (empty session) or "Nenhuma linha com esse nivel" (empty filter).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariLogPageState
    if (-not $UI.ContainsKey('Log_Vazio')) { return }
    $visible = [int]$state.Counts[[string]$state.Nivel]
    if ($visible -gt 0) {
        $UI.Log_Vazio.Visibility = [System.Windows.Visibility]::Collapsed
        return
    }
    $key = 'log.vazio'
    if ([int]$state.Counts.all -gt 0) { $key = 'log.vazio.filtro' }
    $UI.Log_Vazio.SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, $key)
    $UI.Log_Vazio.Visibility = [System.Windows.Visibility]::Visible
}

function Sync-AkariLogPageSubtitle {
    <#
    .SYNOPSIS
        Header subtitle from the session start.
    #>
    [CmdletBinding()]
    param()
    $UI.Log_Subtitulo.Text = Format-AkariLogPageSubtitle -Start (Get-AkariLogSessionStart) -Now (Get-Date)
}

function Sync-AkariLogPageCursor {
    <#
    .SYNOPSIS
        Current time on the cursor line (same format as the log lines).
    #>
    [CmdletBinding()]
    param()
    $UI.Log_CursorHora.Text = (Get-Date).ToString('HH:mm:ss.fff', [System.Globalization.CultureInfo]::InvariantCulture)
}

function Select-AkariLogPageLevel {
    <#
    .SYNOPSIS
        Filters the console by level ('all' shows everything) and follows the end again.
    .PARAMETER Nivel
        all, INFO, OK, AVISO or ERRO.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('all', 'INFO', 'OK', 'AVISO', 'ERRO')]
        [string]$Nivel
    )
    $state = Get-AkariLogPageState
    $state.Nivel = $Nivel
    if ($null -ne $state.Chips) {
        foreach ($chip in $state.Chips) { $chip['Selecionado'] = ([string]$chip['Nivel'] -eq $Nivel) }
    }
    if ($null -ne $state.View) {
        if ($Nivel -eq 'all') {
            $state.View.Filter = $null
        } else {
            # No closure: it would hide the page functions; the level is read from the page state.
            # Get-AkariObjectValue accepts BindableItem, hashtable and PSCustomObject entries.
            $state.View.Filter = [System.Predicate[object]] {
                param($i)
                [string](Get-AkariObjectValue -InputObject $i -Name 'Nivel' -Default '') -eq [string]$script:AkariLog.Nivel
            }
        }
    }
    $state.Seguir = $true
    Sync-AkariLogPageEmpty
    if ($state.Visible) { Invoke-AkariUiLater -ScriptBlock { Move-AkariLogPageToEnd } }
}

# ---------------------------------------------------------------- scrolling

function Move-AkariLogPageToEnd {
    <#
    .SYNOPSIS
        Scrolls the console to the last line when auto-scroll is on and the user is not reading above.
    .PARAMETER Force
        Scrolls even if the user had scrolled up (auto-scroll turned on again).
    #>
    [CmdletBinding()]
    param(
        [switch]$Force
    )
    $state = Get-AkariLogPageState
    if (-not $state.RolarAuto) { return }
    if (-not $Force -and -not $state.Seguir) { return }
    $state.Seguir = $true
    $sv = $state.Scroll
    if ($null -eq $sv -and $null -ne $UI.Log_Lista.Template) {
        [void]$UI.Log_Lista.ApplyTemplate()
        $sv = $UI.Log_Lista.Template.FindName('Sv', $UI.Log_Lista)
        $state.Scroll = $sv
    }
    if ($null -ne $sv) { $sv.ScrollToVerticalOffset([Math]::Max(0, $sv.ExtentHeight - $sv.ViewportHeight)) }
}

function Receive-AkariLogPageScroll {
    <#
    .SYNOPSIS
        ScrollChanged of the console. A scroll by the user (no extent or viewport change)
        decides whether the console follows the end; new lines scroll to the end only
        while it follows.
    .PARAMETER ScrollEvent
        ScrollChangedEventArgs.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Windows.Controls.ScrollChangedEventArgs]$ScrollEvent
    )
    $sv = $ScrollEvent.OriginalSource -as [System.Windows.Controls.ScrollViewer]
    if ($null -eq $sv) { return }
    $state = Get-AkariLogPageState
    $state.Scroll = $sv
    $state.TrimBase = $null
    if ($ScrollEvent.ExtentHeightChange -eq 0 -and $ScrollEvent.ViewportHeightChange -eq 0) {
        $state.Seguir = Test-AkariLogPageAtEnd -Offset $sv.VerticalOffset -Viewport $sv.ViewportHeight -Extent $sv.ExtentHeight
    } elseif ($state.RolarAuto -and $state.Seguir) {
        $sv.ScrollToVerticalOffset([Math]::Max(0, $sv.ExtentHeight - $sv.ViewportHeight))
    } elseif ($ScrollEvent.ExtentHeightChange -gt 0 -and $ScrollEvent.VerticalChange -gt 0) {
        # The VirtualizingStackPanel keeps a list that was at the end glued to it; hold the position
        $sv.ScrollToVerticalOffset($sv.VerticalOffset - $ScrollEvent.VerticalChange)
    }
}

function Switch-AkariLogPageAutoScroll {
    <#
    .SYNOPSIS
        "Rolar automaticamente": saves logRolarAuto and, when turned on, jumps to the end.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariLogPageState
    if ([bool]$UI.Log_RolarAuto.IsChecked -eq [bool]$state.RolarAuto) { return }
    $state.RolarAuto = [bool]$UI.Log_RolarAuto.IsChecked
    Set-AkariSetting -Name 'logRolarAuto' -Value $state.RolarAuto
    if ($state.RolarAuto) { Move-AkariLogPageToEnd -Force }
}

# ---------------------------------------------------------------- actions

function Get-AkariLogPageSelection {
    <#
    .SYNOPSIS
        Selected lines of the console, in log order.
    .OUTPUTS
        System.Collections.Hashtable with Text (CRLF lines) and Count.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $state = Get-AkariLogPageState
    $selected = $UI.Log_Lista.SelectedItems
    if ($null -eq $selected -or $selected.Count -eq 0 -or $null -eq $state.Entries) { return @{ Text = ''; Count = 0 } }
    $set = [System.Collections.Generic.HashSet[object]]::new()
    foreach ($s in $selected) { [void]$set.Add($s) }
    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($e in $state.Entries) {
        if ($set.Contains($e)) { $lines.Add([string](Get-AkariObjectValue -InputObject $e -Name 'Texto' -Default '')) }
    }
    return @{ Text = ($lines.ToArray() -join "`r`n"); Count = $lines.Count }
}

function Copy-AkariLogPageClipboard {
    <#
    .SYNOPSIS
        Puts text on the clipboard.
    .PARAMETER Text
        Text to copy.
    .OUTPUTS
        System.Boolean: $false when the clipboard is busy.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$Text
    )
    try {
        [System.Windows.Clipboard]::SetDataObject($Text, $true)
        return $true
    } catch {
        Write-Verbose ('clipboard: ' + $_.Exception.Message)
        return $false
    }
}

function Copy-AkariLogPageText {
    <#
    .SYNOPSIS
        Copiar: the selected lines or, without a selection, every line of the current filter.
    .PARAMETER Selection
        Only the selection (Ctrl+C): does nothing when no line is selected.
    #>
    [CmdletBinding()]
    param(
        [switch]$Selection
    )
    $sel = Get-AkariLogPageSelection
    $text = ''
    $toast = $null
    if ($sel.Count -gt 0) {
        $text = $sel.Text
        $toast = Get-AkariText -Key 'log.copiadoLinhas' -Count $sel.Count -Arguments @($sel.Count)
    } elseif ($Selection) {
        return
    } else {
        $levels = Get-AkariLogPageLevelFilter
        if ($null -eq $levels) { $text = Get-AkariLogText } else { $text = Get-AkariLogText -Level $levels }
        $toast = Get-AkariText -Key 'log.copiado'
    }
    if (-not $text) {
        Show-AkariToast -Text (Get-AkariText -Key 'log.vazio')
        return
    }
    if (Copy-AkariLogPageClipboard -Text $text) { Show-AkariToast -Text $toast }
    else { Show-AkariToast -Text (Get-AkariText -Key 'log.copiar.erro') }
}

function Show-AkariLogPageSaveDialog {
    <#
    .SYNOPSIS
        Windows "Save as" dialog for the .txt export.
    .PARAMETER FileName
        Suggested file name.
    .OUTPUTS
        System.String (chosen path) or $null when canceled.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$FileName
    )
    $dialog = [Microsoft.Win32.SaveFileDialog]::new()
    $dialog.FileName = $FileName
    $dialog.Filter = Get-AkariText -Key 'log.exportar.filtro'
    $dialog.DefaultExt = '.txt'
    $dialog.AddExtension = $true
    $dialog.OverwritePrompt = $true
    $owner = $null
    if ($null -ne $UI.Log_Root) { $owner = [System.Windows.Window]::GetWindow($UI.Log_Root) }
    $ok = $null
    if ($null -ne $owner) { $ok = $dialog.ShowDialog($owner) } else { $ok = $dialog.ShowDialog() }
    if ($ok -eq $true) { return $dialog.FileName }
    return $null
}

function Invoke-AkariLogPageExport {
    <#
    .SYNOPSIS
        Exportar .txt: asks for the file (akari-log_yyyyMMdd-HHmm.txt) and saves the lines of the
        current filter with Export-AkariLog (UTF-8 with BOM).
    .DESCRIPTION
        Also runs in -DryRun: exporting copies the app's own data to a file the user picked and
        does not change the PC (like logs\ and settings.json, ARCHITECTURE 19.2).
    #>
    [CmdletBinding()]
    param()
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmm', [System.Globalization.CultureInfo]::InvariantCulture)
    $path = Show-AkariLogPageSaveDialog -FileName (Get-AkariText -Key 'log.exportar.nome' -Arguments @($stamp))
    if (-not $path) { return }
    $levels = Get-AkariLogPageLevelFilter
    try {
        if ($null -eq $levels) { Export-AkariLog -Path $path } else { Export-AkariLog -Path $path -Level $levels }
        Show-AkariToast -Text (Get-AkariText -Key 'log.exportado')
    } catch {
        Show-AkariToast -Text (Get-AkariText -Key 'log.exportar.erro' -Arguments @($_.Exception.Message))
    }
}

function Open-AkariLogPageFolder {
    <#
    .SYNOPSIS
        Opens the logs folder in Explorer with today's file selected (or just the folder).
    #>
    [CmdletBinding()]
    param()
    $file = Get-AkariLogFile
    if ($file -and (Test-Path -LiteralPath $file -PathType Leaf)) { Open-AkariPath -Path $file -Select }
    else { Open-AkariPath -Path (Get-AkariPath -Name Logs) }
}

# ---------------------------------------------------------------- cursor animation

function Start-AkariLogPageCursor {
    <#
    .SYNOPSIS
        Starts the cursor clock (1 s) and the blink (opacity 0.7 / 0, 10 fps) while the page is
        visible and the window is not minimized.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $state = Get-AkariLogPageState
    if (-not $state.Visible -or (Test-AkariLogPageMinimized)) { return }
    if (-not $PSCmdlet.ShouldProcess('Log_Cursor', 'Start')) { return }
    Sync-AkariLogPageCursor
    if ($null -eq $state.Timer) {
        $timer = [System.Windows.Threading.DispatcherTimer]::new()
        $timer.Interval = [TimeSpan]::FromSeconds(1)
        $timer.Add_Tick({
                try { Sync-AkariLogPageCursor } catch { Write-Verbose ('log cursor: ' + $_.Exception.Message) }
            })
        $state.Timer = $timer
    }
    $state.Timer.Start()
    if (-not [System.Windows.SystemParameters]::ClientAreaAnimation) { return }
    $blink = [System.Windows.Media.Animation.DoubleAnimationUsingKeyFrames]::new()
    $blink.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(1060))
    $blink.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
    [void]$blink.KeyFrames.Add([System.Windows.Media.Animation.DiscreteDoubleKeyFrame]::new(0.7, [System.Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::Zero)))
    [void]$blink.KeyFrames.Add([System.Windows.Media.Animation.DiscreteDoubleKeyFrame]::new(0.0, [System.Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds(530))))
    [System.Windows.Media.Animation.Timeline]::SetDesiredFrameRate($blink, 10)
    $UI.Log_CursorBloco.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $blink)
}

function Stop-AkariLogPageCursor {
    <#
    .SYNOPSIS
        Stops the cursor clock and the blink (page hidden or window minimized).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $state = Get-AkariLogPageState
    if (-not $PSCmdlet.ShouldProcess('Log_Cursor', 'Stop')) { return }
    if ($null -ne $state.Timer) { $state.Timer.Stop() }
    if ($UI.ContainsKey('Log_CursorBloco') -and $null -ne $UI.Log_CursorBloco) {
        $UI.Log_CursorBloco.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
    }
}

function Test-AkariLogPageMinimized {
    <#
    .SYNOPSIS
        True when the main window is minimized.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $window = (Get-AkariShellState).Window
    return ($null -ne $window -and $window.WindowState -eq [System.Windows.WindowState]::Minimized)
}

function Sync-AkariLogPageWindowState {
    <#
    .SYNOPSIS
        Window StateChanged: stops the cursor clock and the blink while minimized and starts
        them again on restore when the page is visible.
    #>
    [CmdletBinding()]
    param()
    if (Test-AkariLogPageMinimized) { Stop-AkariLogPageCursor }
    else { Start-AkariLogPageCursor }
}

# ---------------------------------------------------------------- page contract

function Initialize-AkariLogPage {
    <#
    .SYNOPSIS
        First navigation: loads Log.xaml, binds the session collection and wires the events.
    .OUTPUTS
        The page root (UserControl).
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    Remove-AkariLogPageHook
    Stop-AkariLogPageCursor
    $script:AkariLog = $null
    $state = Get-AkariLogPageState
    $root = Import-AkariXaml -Path (Join-Path (Get-AkariPath -Name Src) 'ui\pages\Log.xaml')
    $state.Root = $root

    $UI.Log_Copiar.Add_Click({
            try { Copy-AkariLogPageText } catch { Show-AkariUnexpectedError -Exception $_.Exception }
        })
    $UI.Log_Exportar.Add_Click({
            try { Invoke-AkariLogPageExport } catch { Show-AkariUnexpectedError -Exception $_.Exception }
        })
    $UI.Log_AbrirPasta.Add_Click({
            try { Open-AkariLogPageFolder } catch { Show-AkariUnexpectedError -Exception $_.Exception }
        })
    # Checked/Unchecked instead of Click: Narrator (UI Automation) changes IsChecked without a Click
    $autoScroll = { try { Switch-AkariLogPageAutoScroll } catch { Show-AkariUnexpectedError -Exception $_.Exception } }
    $UI.Log_RolarAuto.Add_Checked($autoScroll)
    $UI.Log_RolarAuto.Add_Unchecked($autoScroll)
    $UI.Log_Niveis.AddHandler([System.Windows.Controls.Primitives.ToggleButton]::CheckedEvent, [System.Windows.RoutedEventHandler] {
            param($s, $e)
            $null = $s
            $b = $e.OriginalSource
            if ($null -eq $b -or [string]$b.Uid -ne 'nivel' -or $null -eq $b.DataContext) { return }
            $e.Handled = $true
            if ([string]$b.DataContext['Nivel'] -eq [string](Get-AkariLogPageState).Nivel) { return }
            try { Select-AkariLogPageLevel -Nivel ([string]$b.DataContext['Nivel']) }
            catch { Show-AkariUnexpectedError -Exception $_.Exception }
        }, $true)
    $UI.Log_Lista.AddHandler([System.Windows.Controls.ScrollViewer]::ScrollChangedEvent, [System.Windows.Controls.ScrollChangedEventHandler] {
            param($s, $e)
            $null = $s
            try { Receive-AkariLogPageScroll -ScrollEvent $e } catch { Write-Verbose ('log scroll: ' + $_.Exception.Message) }
        })
    $UI.Log_Lista.Add_KeyDown({
            param($s, $e)
            $null = $s
            $ctrl = ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) -ne 0
            if ($ctrl -and $e.Key -eq [System.Windows.Input.Key]::C) {
                $e.Handled = $true
                try { Copy-AkariLogPageText -Selection } catch { Show-AkariUnexpectedError -Exception $_.Exception }
            } elseif ($e.Key -eq [System.Windows.Input.Key]::Escape -and $UI.Log_Lista.SelectedItems.Count -gt 0) {
                $e.Handled = $true
                $UI.Log_Lista.UnselectAll()
            }
        })

    Initialize-AkariLogPageData
    return $root
}

function Enter-AkariLogPage {
    <#
    .SYNOPSIS
        Page shown: subtitle, optional level filter, cursor clock and blink, scroll to the end.
    .PARAMETER Parameter
        @{ Nivel = 'ERRO' } opens filtered (Result "Ver no log"); 'all' or a level.
    #>
    [CmdletBinding()]
    param(
        [hashtable]$Parameter
    )
    $state = Get-AkariLogPageState
    if ($null -eq $state.Root) { return }
    $state.Visible = $true
    Sync-AkariLogPageSubtitle
    if ($null -ne $Parameter -and $Parameter.ContainsKey('Nivel')) {
        $nivel = [string]$Parameter['Nivel']
        $match = @(Get-AkariLogPageLevel | Where-Object { $_ -eq $nivel })
        if ($match.Count -gt 0) { Select-AkariLogPageLevel -Nivel $match[0] }
    }
    $window = (Get-AkariShellState).Window
    if ($null -ne $window -and -not [object]::ReferenceEquals($window, $state.Window)) {
        $state.Window = $window
        $window.Add_StateChanged({
                try { Sync-AkariLogPageWindowState } catch { Write-Verbose ('log window state: ' + $_.Exception.Message) }
            })
    }
    Start-AkariLogPageCursor
    $state.Seguir = $true
    Invoke-AkariUiLater -ScriptBlock { Move-AkariLogPageToEnd }
}

function Exit-AkariLogPage {
    <#
    .SYNOPSIS
        Page hidden: stops the cursor clock and the blink.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariLogPageState
    $state.Visible = $false
    Stop-AkariLogPageCursor
}

function Sync-AkariLogPage {
    <#
    .SYNOPSIS
        Refresh after a flow (Invoke-AkariPageRefresh): recounts and updates the header.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariLogPageState
    if ($null -eq $state.Root) { return }
    $state.Counts = Get-AkariLogPageCount -Entry @($state.Entries)
    Sync-AkariLogPageChip
    Sync-AkariLogPageEmpty
    Sync-AkariLogPageSubtitle
}
