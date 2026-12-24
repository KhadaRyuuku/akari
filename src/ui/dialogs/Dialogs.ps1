#Requires -Version 5.1
# Akari Optimizer v5 - src/ui/dialogs/Dialogs.ps1 (owner: UI-Shell)
# Overlay dialogs in Main_OverlayHost (one at a time, queue), the reboot and update
# banners and the AdminRequired window. Contract: docs/ARCHITECTURE.md 16 and 22.
# Only defines functions. Per-show data lives in (Get-AkariShellState).DialogContext.

function Get-AkariDialogRoot {
    <#
    .SYNOPSIS
        Loads src/ui/dialogs/<Name>.xaml once (lazy), wires its buttons and caches it.
    .PARAMETER Name
        ConfirmApply, Progress, Result, Message or RebootBanner.
    .OUTPUTS
        The dialog root element.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('ConfirmApply', 'Progress', 'Result', 'Message', 'RebootBanner')]
        [string]$Name
    )
    $ErrorActionPreference = 'Stop'
    $state = Get-AkariShellState
    if ($state.DialogCache.ContainsKey($Name)) { return $state.DialogCache[$Name] }
    $root = Import-AkariXaml -Path (Join-Path (Get-AkariPath -Name Src) ('ui\dialogs\{0}.xaml' -f $Name))
    switch ($Name) {
        'ConfirmApply' {
            $UI.DlgConfirmApply_Confirm.Add_Click({ Invoke-AkariConfirmApplyAction -Action 'confirm' })
            $UI.DlgConfirmApply_Cancel.Add_Click({ Invoke-AkariConfirmApplyAction -Action 'cancel' })
            $UI.DlgConfirmApply_Back.Add_Click({ Invoke-AkariConfirmApplyAction -Action 'back' })
            $UI.DlgConfirmApply_ConfirmHigh.Add_Click({ Invoke-AkariConfirmApplyAction -Action 'confirmHigh' })
            # Checked/Unchecked instead of Click: Narrator changes IsChecked without a Click
            $point = {
                $ctx = (Get-AkariShellState).DialogContext
                if ($null -ne $ctx -and -not $ctx.PontoLocked) { $ctx.PontoUser = [bool]$UI.DlgConfirmApply_Ponto.IsChecked }
            }
            $UI.DlgConfirmApply_Ponto.Add_Checked($point)
            $UI.DlgConfirmApply_Ponto.Add_Unchecked($point)
        }
        'Progress' {
            $UI.DlgProgress_Cancel.Add_Click({ Invoke-AkariProgressCancel })
        }
        'Result' {
            $UI.DlgResult_Close.Add_Click({ Invoke-AkariResultAction -Action 'close' })
            $UI.DlgResult_ViewLog.Add_Click({ Invoke-AkariResultAction -Action 'log' })
        }
        'Message' {
            $UI.DlgMessage_Confirm.Add_Click({ Invoke-AkariMessageAction -Action 'confirm' })
            $UI.DlgMessage_Cancel.Add_Click({ Invoke-AkariMessageAction -Action 'cancel' })
        }
        'RebootBanner' {
            $UI.DlgRebootBanner_Now.Add_Click({
                    Show-AkariMessage -Title (Get-AkariText -Key 'banner.reinicio.confirmar.titulo') -Text (Get-AkariText -Key 'banner.reinicio.confirmar.texto') `
                        -ConfirmText (Get-AkariText -Key 'banner.reinicio.agora') -CancelText (Get-AkariText -Key 'comum.cancelar') -OnConfirm { Restart-AkariComputer }
                })
            $UI.DlgRebootBanner_Later.Add_Click({ Hide-AkariRebootBanner })
        }
    }
    $state.DialogCache[$Name] = $root
    return $root
}

function Add-AkariDialogRequest {
    <#
    .SYNOPSIS
        Queues a dialog request when another dialog is open.
    .DESCRIPTION
        A request equal to one already waiting (same command and title) replaces it.
    .PARAMETER Command
        Show-Akari* function to call later.
    .PARAMETER Parameters
        Its bound parameters.
    .OUTPUTS
        System.Boolean: $true when queued (the caller must return).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$Command,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Parameters
    )
    $state = Get-AkariShellState
    if (-not $state.DialogCurrent) { return $false }
    $copy = @{}
    foreach ($k in $Parameters.Keys) { $copy[$k] = $Parameters[$k] }
    Add-AkariQueuedDialog -Request @{ Command = $Command; Parameters = $copy; Tag = $null }
    return $true
}

function Open-AkariOverlay {
    <#
    .SYNOPSIS
        Shows a dialog root in Main_OverlayHost and focuses its main control.
    .PARAMETER Name
        Dialog name (DialogCurrent).
    .PARAMETER Root
        Dialog root element.
    .PARAMETER Focus
        Element that receives the keyboard focus.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [System.Windows.UIElement]$Root,

        [System.Windows.UIElement]$Focus
    )
    $state = Get-AkariShellState
    $overlay = $UI.Main_OverlayHost
    if ($null -eq $state.DialogSuspended) { $overlay.Children.Clear() }
    $parent = [System.Windows.Media.VisualTreeHelper]::GetParent($Root)
    if ($parent -is [System.Windows.Controls.Panel]) { $parent.Children.Remove($Root) }
    [void]$overlay.Children.Add($Root)
    $overlay.Visibility = [System.Windows.Visibility]::Visible
    $state.DialogCurrent = $Name
    if ($null -ne $Focus) { Request-AkariDialogFocus -Element $Focus }
}

function Request-AkariDialogFocus {
    <#
    .SYNOPSIS
        Gives the keyboard focus to a dialog control once the dispatcher is idle.
    .PARAMETER Element
        Control to focus.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Windows.UIElement]$Element
    )
    (Get-AkariShellState).PendingFocus = $Element
    Invoke-AkariUiLater -ScriptBlock {
        $target = (Get-AkariShellState).PendingFocus
        if ($null -ne $target) { [void]$target.Focus() }
    }
}

function Close-AkariOverlay {
    <#
    .SYNOPSIS
        Removes the current dialog. Without -NoResume the next queued dialog opens
        (or the overlay hides).
    .PARAMETER NoResume
        Leave the queue alone: the caller opens the next dialog or calls Resume-AkariDialogQueue.
    #>
    [CmdletBinding()]
    param(
        [switch]$NoResume
    )
    $state = Get-AkariShellState
    $children = $UI.Main_OverlayHost.Children
    $suspended = $state.DialogSuspended
    if ($null -ne $suspended) {
        # A priority dialog over a suspended one (Progress): go back to it
        if ($children.Count -gt 1) { $children.RemoveAt($children.Count - 1) }
        $state.DialogSuspended = $null
        $state.DialogCurrent = $suspended.Name
        $state.DialogContext = $suspended.Context
        return
    }
    $children.Clear()
    $state.DialogCurrent = $null
    $state.DialogContext = $null
    if (-not $NoResume) { Resume-AkariDialogQueue }
}

function Resume-AkariDialogQueue {
    <#
    .SYNOPSIS
        Opens the next queued dialog, or hides the overlay when nothing is waiting.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariShellState
    if ($state.DialogCurrent) { return }
    if ($state.DialogQueue.Count -gt 0) {
        $next = $state.DialogQueue[0]
        $state.DialogQueue.RemoveAt(0)
        $p = $next.Parameters
        & $next.Command @p
        return
    }
    $UI.Main_OverlayHost.Visibility = [System.Windows.Visibility]::Collapsed
}

function Add-AkariQueuedDialog {
    <#
    .SYNOPSIS
        Puts a dialog request in the queue. An equal request already waiting (same command
        and title) is dropped first, so stale duplicates never pile up.
    .PARAMETER Request
        @{ Command; Parameters; Tag }.
    .PARAMETER First
        Insert at the head of the queue (priority messages).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$Request,

        [switch]$First
    )
    $queue = (Get-AkariShellState).DialogQueue
    $title = $null
    if ($Request.Parameters.ContainsKey('Title')) { $title = [string]$Request.Parameters['Title'] }
    for ($i = $queue.Count - 1; $i -ge 0; $i--) {
        $old = $queue[$i]
        $oldTitle = $null
        if ($old.Parameters.ContainsKey('Title')) { $oldTitle = [string]$old.Parameters['Title'] }
        if ($old.Command -eq $Request.Command -and $oldTitle -eq $title) { $queue.RemoveAt($i) }
    }
    if ($First) { $queue.Insert(0, $Request) } else { $queue.Add($Request) }
}

function Remove-AkariQueuedDialog {
    <#
    .SYNOPSIS
        Drops waiting requests that became obsolete (example: busy notices once the flow ended).
    .PARAMETER Tag
        Tag given by Show-AkariPriorityMessage.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string]$Tag
    )
    if (-not $PSCmdlet.ShouldProcess($Tag, 'Remove queued dialogs')) { return }
    $queue = (Get-AkariShellState).DialogQueue
    for ($i = $queue.Count - 1; $i -ge 0; $i--) {
        if ([string]$queue[$i].Tag -eq $Tag) { $queue.RemoveAt($i) }
    }
}

function Show-AkariPriorityMessage {
    <#
    .SYNOPSIS
        Message that cannot wait behind a running flow ("sair ocupado", erro.ocupado):
        it opens over an open Progress (which comes back when it closes) and otherwise
        goes to the head of the queue. The same message already open is not repeated.
    .PARAMETER Title
        Localized title.
    .PARAMETER Text
        Localized text.
    .PARAMETER ConfirmText
        Main button.
    .PARAMETER CancelText
        Cancel button.
    .PARAMETER Danger
        Main button with Btn.Danger.
    .PARAMETER OnConfirm
        Called on confirm.
    .PARAMETER OnCancel
        Called on cancel.
    .PARAMETER Tag
        Tag used to drop the request later if it is still queued.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Title,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Text,

        [string]$ConfirmText,

        [string]$CancelText,

        [switch]$Danger,

        [scriptblock]$OnConfirm,

        [scriptblock]$OnCancel,

        [string]$Tag = 'priority'
    )
    $state = Get-AkariShellState
    $p = @{}
    foreach ($k in $PSBoundParameters.Keys) { if ($k -ne 'Tag') { $p[$k] = $PSBoundParameters[$k] } }
    $current = $state.DialogCurrent
    if (-not $current) { Show-AkariMessage @p; return }
    if ($current -eq 'Message' -and [string]$state.DialogContext.Title -eq $Title) { return }
    if ($current -eq 'Message' -or $null -ne $state.DialogSuspended) {
        Add-AkariQueuedDialog -Request @{ Command = 'Show-AkariMessage'; Parameters = $p; Tag = $Tag } -First
        return
    }
    $state.DialogSuspended = @{ Name = $current; Context = $state.DialogContext }
    $state.DialogCurrent = $null
    $state.DialogContext = $null
    Show-AkariMessage @p
}

function Invoke-AkariDialogKey {
    <#
    .SYNOPSIS
        PreviewKeyDown of the main window: Esc = cancel and Enter = main action of the
        open dialog.
    .DESCRIPTION
        Auto-repeated keys are swallowed. Enter on a focused Button is left to that button
        (Cancelar, Ver no log, Voltar click themselves). The high-risk step never confirms
        with Enter, and Esc only cancels a running flow when its Cancelar has the focus.
    .PARAMETER KeyEvent
        KeyEventArgs.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Windows.Input.KeyEventArgs]$KeyEvent
    )
    $state = Get-AkariShellState
    if (-not $state.DialogCurrent) { return }
    $key = $KeyEvent.Key
    if ($key -ne [System.Windows.Input.Key]::Escape -and $key -ne [System.Windows.Input.Key]::Enter) { return }
    if ($KeyEvent.IsRepeat) { $KeyEvent.Handled = $true; return }
    $escape = $key -eq [System.Windows.Input.Key]::Escape
    $source = $KeyEvent.OriginalSource
    if (-not $escape -and $source -is [System.Windows.Controls.Button]) { return }
    $KeyEvent.Handled = $true
    switch ($state.DialogCurrent) {
        'ConfirmApply' {
            if ($escape) { Invoke-AkariConfirmApplyAction -Action 'cancel' }
            elseif ($UI.DlgConfirmApply_Step2.Visibility -eq [System.Windows.Visibility]::Visible) { return }
            elseif ($UI.DlgConfirmApply_Confirm.IsEnabled) { Invoke-AkariConfirmApplyAction -Action 'confirm' }
        }
        'Message' {
            if ($escape -and $state.DialogContext.HasCancel) { Invoke-AkariMessageAction -Action 'cancel' }
            else { Invoke-AkariMessageAction -Action 'confirm' }
        }
        'Result' { Invoke-AkariResultAction -Action 'close' }
        'Progress' {
            if ($escape -and [object]::ReferenceEquals($source, $UI.DlgProgress_Cancel)) { Invoke-AkariProgressCancel }
        }
    }
}

function New-AkariObservableList {
    <#
    .SYNOPSIS
        ObservableCollection[object] filled with the given items (UI thread only).
    .PARAMETER Item
        Items to add.
    .OUTPUTS
        System.Collections.ObjectModel.ObservableCollection[object]
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$Item
    )
    $list = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    if ($PSCmdlet.ShouldProcess('ObservableCollection', 'Create')) {
        foreach ($i in @($Item)) { if ($null -ne $i) { $list.Add($i.psobject.BaseObject) } }
    }
    return , $list
}

# ---------------------------------------------------------------- Message

function Show-AkariMessage {
    <#
    .SYNOPSIS
        Generic notice or confirmation overlay.
    .DESCRIPTION
        The cancel button appears when -CancelText or -OnCancel is given. Esc = cancel
        (or close a notice), Enter = confirm.
    .PARAMETER Title
        Localized title.
    .PARAMETER Text
        Localized text.
    .PARAMETER ConfirmText
        Main button (default comum.ok).
    .PARAMETER CancelText
        Cancel button (default comum.cancelar when -OnCancel is given).
    .PARAMETER Danger
        Main button with Btn.Danger.
    .PARAMETER OnConfirm
        Called after the dialog closes, on confirm.
    .PARAMETER OnCancel
        Called after the dialog closes, on cancel.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Title,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Text,

        [string]$ConfirmText,

        [string]$CancelText,

        [switch]$Danger,

        [scriptblock]$OnConfirm,

        [scriptblock]$OnCancel
    )
    $ErrorActionPreference = 'Stop'
    if (Add-AkariDialogRequest -Command 'Show-AkariMessage' -Parameters $PSBoundParameters) { return }
    $root = Get-AkariDialogRoot -Name 'Message'
    $UI.DlgMessage_Title.Text = $Title
    $UI.DlgMessage_Text.Text = $Text
    $UI.DlgMessage_Text.Visibility = if ($Text) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
    $hasCancel = $PSBoundParameters.ContainsKey('CancelText') -or $PSBoundParameters.ContainsKey('OnCancel')
    if (-not $ConfirmText) { $ConfirmText = Get-AkariText -Key 'comum.ok' }
    if (-not $CancelText) { $CancelText = Get-AkariText -Key 'comum.cancelar' }
    $UI.DlgMessage_Confirm.Content = $ConfirmText
    $UI.DlgMessage_Cancel.Content = $CancelText
    $UI.DlgMessage_Cancel.Visibility = if ($hasCancel) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
    $styleKey = if ($Danger) { 'Btn.Danger' } else { 'Btn.Primary' }
    $UI.DlgMessage_Confirm.Style = $UI.DlgMessage_Confirm.FindResource($styleKey)
    $state = Get-AkariShellState
    Open-AkariOverlay -Name 'Message' -Root $root -Focus $UI.DlgMessage_Confirm
    $state.DialogContext = @{ OnConfirm = $OnConfirm; OnCancel = $OnCancel; HasCancel = $hasCancel; Title = $Title }
}

function Invoke-AkariMessageAction {
    <#
    .SYNOPSIS
        Confirm or cancel of the Message dialog: closes it and runs the callback.
    .PARAMETER Action
        confirm or cancel.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('confirm', 'cancel')]
        [string]$Action
    )
    $state = Get-AkariShellState
    if ($state.DialogCurrent -ne 'Message') { return }
    $ctx = $state.DialogContext
    $callback = if ($Action -eq 'confirm') { $ctx.OnConfirm } else { $ctx.OnCancel }
    Close-AkariOverlay -NoResume
    try {
        if ($null -ne $callback) { & $callback }
    } finally {
        Resume-AkariDialogQueue
    }
}

# ---------------------------------------------------------------- ConfirmApply

function Show-AkariConfirmApply {
    <#
    .SYNOPSIS
        Confirmation of an apply/undo batch, grouped by risk (high first).
    .DESCRIPTION
        With -Preset, high-risk items start unchecked (and the extremo warning appears);
        without it every item starts checked. Apply with a high item checked (or the
        extremo preset) locks "create restore point" on (22.5). Apply with a high item
        checked and settings.confirmarRiscoAlto asks a second confirmation.
    .PARAMETER Items
        Manifest tweaks.
    .PARAMETER Action
        Apply or Undo.
    .PARAMETER Preset
        seguro, gamer or extremo.
    .PARAMETER Unchecked
        Ids that start unchecked because Akari has no record of applying them ("Desfazer
        tudo", 22.4); the subtitle then says so.
    .PARAMETER OnConfirm
        param([object[]]$Items, [bool]$CreateRestorePoint): checked tweaks only.
    .PARAMETER OnCancel
        Called when the user cancels.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object[]]$Items,

        [Parameter(Mandatory)]
        [ValidateSet('Apply', 'Undo')]
        [string]$Action,

        [ValidateSet('seguro', 'gamer', 'extremo')]
        [string]$Preset,

        [string[]]$Unchecked = @(),

        [Parameter(Mandatory)]
        [scriptblock]$OnConfirm,

        [scriptblock]$OnCancel
    )
    $ErrorActionPreference = 'Stop'
    if (Add-AkariDialogRequest -Command 'Show-AkariConfirmApply' -Parameters $PSBoundParameters) { return }
    $root = Get-AkariDialogRoot -Name 'ConfirmApply'

    $all = New-Object System.Collections.Generic.List[object]
    $groups = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $hasHigh = $false
    foreach ($risk in @('alto', 'medio', 'baixo')) {
        $members = @($Items | Where-Object {
                $r = [string](Get-AkariObjectValue -InputObject $_ -Name 'risco' -Default 'baixo')
                if (@('alto', 'medio', 'baixo') -notcontains $r) { $r = 'baixo' }
                $r -eq $risk
            })
        if ($members.Count -eq 0) { continue }
        if ($risk -eq 'alto') { $hasHigh = $true }
        $rows = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
        foreach ($t in $members) {
            $muda = Get-AkariObjectValue -InputObject $t -Name 'oQueMuda'
            $row = ConvertTo-AkariBindableItem -Property @{
                Id             = [string](Get-AkariObjectValue -InputObject $t -Name 'id')
                Nome           = Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $t -Name 'nome'))
                Risco          = $risk
                RiscoRotulo    = Get-AkariText -Key ('risco.' + $risk)
                RequerReinicio = [bool](Get-AkariObjectValue -InputObject $t -Name 'reiniciar' -Default $false)
                Marcado        = -not ($PSBoundParameters.ContainsKey('Preset') -and $risk -eq 'alto') -and $Unchecked -notcontains [string](Get-AkariObjectValue -InputObject $t -Name 'id')
                OQueMuda       = if ($muda) { Get-AkariText -Key ([string]$muda) } else { '' }
                Item           = $t
            }
            $row.add_PropertyChanged({ Sync-AkariConfirmApply })
            $rows.Add($row)
            $all.Add($row)
        }
        $label = Get-AkariText -Key 'dlg.confirmar.grupo' -Arguments @((Get-AkariText -Key ('risco.rotulo.' + $risk)), $members.Count)
        $groups.Add((ConvertTo-AkariBindableItem -Property @{ Risco = $risk; Rotulo = $label; Itens = $rows }))
    }

    $UI.DlgConfirmApply_Groups.ItemsSource = $groups
    $subtitle = if ($Unchecked.Count -gt 0) { 'dlg.confirmar.subtitulo.semRegistro' } else { 'dlg.confirmar.subtitulo' }
    $UI.DlgConfirmApply_Subtitle.Text = Get-AkariText -Key $subtitle
    $UI.DlgConfirmApply_Step1.Visibility = [System.Windows.Visibility]::Visible
    $UI.DlgConfirmApply_Step2.Visibility = [System.Windows.Visibility]::Collapsed
    $showExtremo = $PSBoundParameters.ContainsKey('Preset') -and $hasHigh
    $UI.DlgConfirmApply_ExtremoAviso.Visibility = if ($showExtremo) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
    $confirmKey = if ($Action -eq 'Apply') { 'dlg.confirmar.aplicar' } else { 'dlg.confirmar.desfazer' }
    $UI.DlgConfirmApply_Confirm.Content = Get-AkariText -Key $confirmKey

    $state = Get-AkariShellState
    $protection = $state.Protection
    $enabled = Get-AkariObjectValue -InputObject $protection -Name 'Habilitada'
    if ($null -ne $protection -and $enabled -eq $false) {
        $UI.DlgConfirmApply_ProtecaoAviso.Text = Get-AkariText -Key 'dlg.confirmar.protecaoDesligada' -Arguments @([string](Get-AkariObjectValue -InputObject $protection -Name 'Drive' -Default $env:SystemDrive))
        $UI.DlgConfirmApply_ProtecaoAviso.Visibility = [System.Windows.Visibility]::Visible
    } else {
        $UI.DlgConfirmApply_ProtecaoAviso.Visibility = [System.Windows.Visibility]::Collapsed
    }
    $pontoUser = [bool](Get-AkariSetting -Name 'pontoRestauracao')
    $UI.DlgConfirmApply_Ponto.IsChecked = $pontoUser

    Open-AkariOverlay -Name 'ConfirmApply' -Root $root -Focus $UI.DlgConfirmApply_Confirm
    $state.DialogContext = @{
        Action      = $Action
        Preset      = $Preset
        OnConfirm   = $OnConfirm
        OnCancel    = $OnCancel
        Items       = $all
        PontoUser   = $pontoUser
        PontoLocked = $false
    }
    Sync-AkariConfirmApply
}

function Sync-AkariConfirmApply {
    <#
    .SYNOPSIS
        Updates the ConfirmApply title, reboot count, main button and the restore point
        lock from the checked items.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariShellState
    if ($state.DialogCurrent -ne 'ConfirmApply' -or $null -eq $state.DialogContext) { return }
    $ctx = $state.DialogContext
    $marked = @($ctx.Items | Where-Object { [bool]$_['Marcado'] })
    $count = $marked.Count
    if ($ctx.Preset) {
        $UI.DlgConfirmApply_Title.Text = Get-AkariText -Key 'dlg.confirmar.titulo.preset' -Arguments @((Get-AkariText -Key ('preset.' + $ctx.Preset + '.nome')))
    } elseif ($ctx.Action -eq 'Apply') {
        $UI.DlgConfirmApply_Title.Text = Get-AkariText -Key 'dlg.confirmar.titulo.aplicar' -Count $count
    } else {
        $UI.DlgConfirmApply_Title.Text = Get-AkariText -Key 'dlg.confirmar.titulo.desfazer' -Count $count
    }
    $reboot = @($marked | Where-Object { [bool]$_['RequerReinicio'] }).Count
    if ($reboot -eq 0) { $UI.DlgConfirmApply_Reinicio.Text = Get-AkariText -Key 'dlg.confirmar.reinicio.nenhum' }
    else { $UI.DlgConfirmApply_Reinicio.Text = Get-AkariText -Key 'dlg.confirmar.reinicio' -Count $reboot }
    $UI.DlgConfirmApply_Confirm.IsEnabled = $count -gt 0
    $UI.DlgConfirmApply_Nenhum.Visibility = if ($count -gt 0) { [System.Windows.Visibility]::Collapsed } else { [System.Windows.Visibility]::Visible }

    $highMarked = @($marked | Where-Object { [string]$_['Risco'] -eq 'alto' }).Count -gt 0
    $lock = $ctx.Action -eq 'Apply' -and ($ctx.Preset -eq 'extremo' -or $highMarked)
    $ctx.PontoLocked = $lock
    $ponto = $UI.DlgConfirmApply_Ponto
    if ($lock) {
        $hint = Get-AkariText -Key 'dlg.confirmar.pontoObrigatorio'
        $ponto.IsChecked = $true
        $ponto.IsEnabled = $false
        $ponto.ToolTip = $hint
        $UI.DlgConfirmApply_PontoDica.Text = $hint
    } else {
        if (-not $ponto.IsEnabled) { $ponto.IsChecked = [bool]$ctx.PontoUser }
        $ponto.IsEnabled = $true
        $ponto.ToolTip = $null
        $UI.DlgConfirmApply_PontoDica.Text = Get-AkariText -Key 'dlg.confirmar.ponto.dica'
    }
}

function Invoke-AkariConfirmApplyAction {
    <#
    .SYNOPSIS
        Buttons of ConfirmApply: confirm (may open the high-risk step), confirmHigh,
        back and cancel.
    .PARAMETER Action
        confirm, confirmHigh, back or cancel.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('confirm', 'confirmHigh', 'back', 'cancel')]
        [string]$Action
    )
    $state = Get-AkariShellState
    if ($state.DialogCurrent -ne 'ConfirmApply') { return }
    $ctx = $state.DialogContext
    switch ($Action) {
        'back' {
            $UI.DlgConfirmApply_Step2.Visibility = [System.Windows.Visibility]::Collapsed
            $UI.DlgConfirmApply_Step1.Visibility = [System.Windows.Visibility]::Visible
            return
        }
        'cancel' {
            $callback = $ctx.OnCancel
            Close-AkariOverlay -NoResume
            try { if ($null -ne $callback) { & $callback } } finally { Resume-AkariDialogQueue }
            return
        }
    }
    $marked = @($ctx.Items | Where-Object { [bool]$_['Marcado'] })
    if ($marked.Count -eq 0) { return }
    if ($Action -eq 'confirm' -and $ctx.Action -eq 'Apply') {
        $high = @($marked | Where-Object { [string]$_['Risco'] -eq 'alto' })
        if ($high.Count -gt 0 -and [bool](Get-AkariSetting -Name 'confirmarRiscoAlto')) {
            $UI.DlgConfirmApply_HighList.ItemsSource = (New-AkariObservableList -Item $high)
            $UI.DlgConfirmApply_Step1.Visibility = [System.Windows.Visibility]::Collapsed
            $UI.DlgConfirmApply_Step2.Visibility = [System.Windows.Visibility]::Visible
            Request-AkariDialogFocus -Element $UI.DlgConfirmApply_Back
            return
        }
    }
    $items = @($marked | ForEach-Object { $_['Item'] })
    $createPoint = [bool]$UI.DlgConfirmApply_Ponto.IsChecked
    $callback = $ctx.OnConfirm
    Close-AkariOverlay -NoResume
    try { & $callback $items $createPoint } finally { Resume-AkariDialogQueue }
}

# ---------------------------------------------------------------- Progress

function Show-AkariProgress {
    <#
    .SYNOPSIS
        Progress overlay of a flow: bar, current item, live mini-log and cancel.
    .PARAMETER Title
        Localized title.
    .PARAMETER Cancelable
        Shows the cancel button (cooperative: the current item finishes).
    .PARAMETER OnCancel
        Called once when the user cancels (Stop-AkariAsync).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Title,

        [switch]$Cancelable,

        [scriptblock]$OnCancel
    )
    $ErrorActionPreference = 'Stop'
    if (Add-AkariDialogRequest -Command 'Show-AkariProgress' -Parameters $PSBoundParameters) { return }
    $root = Get-AkariDialogRoot -Name 'Progress'
    $state = Get-AkariShellState
    $UI.DlgProgress_Title.Text = $Title
    $UI.DlgProgress_Bar.Maximum = 1
    $UI.DlgProgress_Bar.Value = 0
    $UI.DlgProgress_Bar.IsIndeterminate = $true
    $UI.DlgProgress_Item.Text = ''
    $UI.DlgProgress_Canceling.Visibility = [System.Windows.Visibility]::Collapsed
    $UI.DlgProgress_Cancel.IsEnabled = $true
    $UI.DlgProgress_Cancel.Visibility = if ($Cancelable) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }

    $mini = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $UI.DlgProgress_Log.ItemsSource = $mini
    Remove-AkariProgressLogHook
    $source = $null
    try { $source = Get-AkariLogEntry } catch { $source = $null }
    if ($source -is [System.Collections.Specialized.INotifyCollectionChanged]) {
        $handler = [System.Collections.Specialized.NotifyCollectionChangedEventHandler] { Add-AkariProgressLogLine -ChangeEvent $args[1] }
        $source.add_CollectionChanged($handler)
        $state.ProgressLog = @{ Source = $source; Handler = $handler; Lines = $mini }
    } else {
        $state.ProgressLog = @{ Source = $null; Handler = $null; Lines = $mini }
    }

    $focus = $null
    if ($Cancelable) { $focus = $UI.DlgProgress_Cancel }
    Open-AkariOverlay -Name 'Progress' -Root $root -Focus $focus
    $state.DialogContext = @{ Cancelable = [bool]$Cancelable; OnCancel = $OnCancel; Canceling = $false }
}

function Add-AkariProgressLogLine {
    <#
    .SYNOPSIS
        CollectionChanged of the session log: keeps the last 6 new entries in the mini-log.
    .PARAMETER ChangeEvent
        NotifyCollectionChangedEventArgs.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.Specialized.NotifyCollectionChangedEventArgs]$ChangeEvent
    )
    $hook = (Get-AkariShellState).ProgressLog
    if ($null -eq $hook -or $null -eq $ChangeEvent.NewItems) { return }
    if ($ChangeEvent.Action -ne [System.Collections.Specialized.NotifyCollectionChangedAction]::Add) { return }
    foreach ($entry in $ChangeEvent.NewItems) { $hook.Lines.Add($entry) }
    while ($hook.Lines.Count -gt 6) { $hook.Lines.RemoveAt(0) }
}

function Remove-AkariProgressLogHook {
    <#
    .SYNOPSIS
        Detaches the mini-log from the session log collection.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $state = Get-AkariShellState
    $hook = $state.ProgressLog
    if ($null -eq $hook) { return }
    if (-not $PSCmdlet.ShouldProcess('DlgProgress_Log', 'Detach')) { return }
    if ($null -ne $hook.Source -and $null -ne $hook.Handler) {
        try { $hook.Source.remove_CollectionChanged($hook.Handler) } catch { $null = $_ }
    }
    $state.ProgressLog = $null
}

function Write-AkariProgress {
    <#
    .SYNOPSIS
        Updates the Progress overlay (replaces Update-AkariProgress, ARCHITECTURE 22.3).
    .PARAMETER Value
        Items done.
    .PARAMETER Maximum
        Total items.
    .PARAMETER ItemText
        Current item or step text.
    .PARAMETER Indeterminate
        Pulsing bar (restore point, backup, scripts).
    .PARAMETER Canceling
        Shows dlg.progresso.cancelando and disables the cancel button.
    #>
    [CmdletBinding()]
    param(
        [ValidateRange(0, [int]::MaxValue)]
        [int]$Value,

        [ValidateRange(0, [int]::MaxValue)]
        [int]$Maximum,

        [AllowEmptyString()]
        [string]$ItemText,

        [switch]$Indeterminate,

        [switch]$Canceling
    )
    if (-not $UI.ContainsKey('DlgProgress_Bar')) { return }
    $bar = $UI.DlgProgress_Bar
    if ($Indeterminate) {
        $bar.IsIndeterminate = $true
    } elseif ($PSBoundParameters.ContainsKey('Value') -or $PSBoundParameters.ContainsKey('Maximum')) {
        $bar.IsIndeterminate = $false
        if ($PSBoundParameters.ContainsKey('Maximum')) { $bar.Maximum = [math]::Max(1, $Maximum) }
        if ($PSBoundParameters.ContainsKey('Value')) { $bar.Value = [math]::Min($bar.Maximum, $Value) }
    }
    if ($PSBoundParameters.ContainsKey('ItemText')) { $UI.DlgProgress_Item.Text = $ItemText }
    if ($Canceling) {
        $UI.DlgProgress_Canceling.Visibility = [System.Windows.Visibility]::Visible
        $UI.DlgProgress_Cancel.IsEnabled = $false
    }
}

function Invoke-AkariProgressCancel {
    <#
    .SYNOPSIS
        Cancel button / Esc of the Progress overlay (once).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariShellState
    if ($state.DialogCurrent -ne 'Progress') { return }
    $ctx = $state.DialogContext
    if (-not $ctx.Cancelable -or $ctx.Canceling) { return }
    $ctx.Canceling = $true
    Write-AkariProgress -Canceling
    if ($null -ne $ctx.OnCancel) { & $ctx.OnCancel }
}

function Close-AkariProgress {
    <#
    .SYNOPSIS
        Closes the Progress overlay (the next queued dialog opens).
        A Progress suspended under a priority message is removed too, and busy
        notices still queued become obsolete.
    #>
    [CmdletBinding()]
    param()
    Remove-AkariProgressLogHook
    Remove-AkariQueuedDialog -Tag 'busy'
    $state = Get-AkariShellState
    if ($state.DialogCurrent -eq 'Progress') { Close-AkariOverlay; return }
    if ($null -ne $state.DialogSuspended -and $state.DialogSuspended.Name -eq 'Progress') {
        $progress = $state.DialogCache['Progress']
        if ($null -ne $progress) { $UI.Main_OverlayHost.Children.Remove($progress) }
        $state.DialogSuspended = $null
    }
}

# ---------------------------------------------------------------- Result

function Get-AkariResultMessage {
    <#
    .SYNOPSIS
        Failure text of an ItemResult: Erro, or its messages joined.
    .PARAMETER Item
        ItemResult.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object]$Item
    )
    $err = Get-AkariObjectValue -InputObject $Item -Name 'Erro'
    if ($err) { return [string]$err }
    $messages = @(Get-AkariObjectValue -InputObject $Item -Name 'Mensagens' -Default @())
    return (($messages | Where-Object { $_ }) -join (Get-AkariText -Key 'comum.separador'))
}

function Show-AkariResult {
    <#
    .SYNOPSIS
        Result overlay of a BatchResult (sucesso, parcial, erro, cancelado, simulado).
        Replaces an open Progress overlay directly.
    .PARAMETER Result
        BatchResult (ARCHITECTURE 9.2).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    $ErrorActionPreference = 'Stop'
    $state = Get-AkariShellState
    if ($state.DialogCurrent -eq 'Progress') {
        Remove-AkariProgressLogHook
        Remove-AkariQueuedDialog -Tag 'busy'
        Close-AkariOverlay -NoResume
    } elseif ($null -ne $state.DialogSuspended -and $state.DialogSuspended.Name -eq 'Progress') {
        Close-AkariProgress
    }
    if (Add-AkariDialogRequest -Command 'Show-AkariResult' -Parameters $PSBoundParameters) { return }
    $root = Get-AkariDialogRoot -Name 'Result'

    $status = [string](Get-AkariObjectValue -InputObject $Result -Name 'Status' -Default 'erro')
    $acao = [string](Get-AkariObjectValue -InputObject $Result -Name 'Acao' -Default '')
    $total = [int](Get-AkariObjectValue -InputObject $Result -Name 'Total' -Default 0)
    $ok = [int](Get-AkariObjectValue -InputObject $Result -Name 'Ok' -Default 0)
    $skipped = [int](Get-AkariObjectValue -InputObject $Result -Name 'Pulado' -Default 0)
    $failed = [int](Get-AkariObjectValue -InputObject $Result -Name 'Erro' -Default 0)
    $simulated = [int](Get-AkariObjectValue -InputObject $Result -Name 'Simulado' -Default 0)
    $reboot = [int](Get-AkariObjectValue -InputObject $Result -Name 'RequerReinicio' -Default 0)
    $reason = Get-AkariObjectValue -InputObject $Result -Name 'MotivoAborto'
    $items = @(Get-AkariObjectValue -InputObject $Result -Name 'Itens' -Default @())

    $extra = New-Object System.Collections.Generic.List[string]
    switch ($status) {
        'sucesso' {
            $glyph = 0xE73E; $brush = 'B.RiskLowFg'
            $title = Get-AkariText -Key 'dlg.resultado.sucesso.titulo'
            switch ($acao) {
                'aplicar' { $text = Get-AkariText -Key 'dlg.resultado.sucesso.aplicar' -Count $ok }
                'desfazer' { $text = Get-AkariText -Key 'dlg.resultado.sucesso.desfazer' -Count $ok }
                'ponto' { $text = Get-AkariText -Key 'dlg.resultado.sucesso.ponto' }
                'backup' { $text = Get-AkariText -Key 'dlg.resultado.sucesso.backup' }
                default { $text = Get-AkariText -Key 'dlg.resultado.sucesso.generico' }
            }
            if ($skipped -gt 0) { $extra.Add((Get-AkariText -Key 'dlg.resultado.pulados' -Count $skipped)) }
            if ($reboot -gt 0) { $extra.Add((Get-AkariText -Key 'dlg.resultado.reinicio' -Count $reboot)) }
        }
        'parcial' {
            $glyph = 0xE7BA; $brush = 'B.RiskMedFg'
            $title = Get-AkariText -Key 'dlg.resultado.parcial.titulo'
            $text = Get-AkariText -Key 'dlg.resultado.parcial.texto' -Arguments @(($ok + $skipped), $total)
            if ($reboot -gt 0) { $extra.Add((Get-AkariText -Key 'dlg.resultado.reinicio' -Count $reboot)) }
        }
        'cancelado' {
            $glyph = 0xE711; $brush = 'B.NeutralFg'
            $title = Get-AkariText -Key 'dlg.resultado.cancelado.titulo'
            $text = Get-AkariText -Key 'dlg.resultado.cancelado.texto' -Arguments @(($ok + $skipped + $failed + $simulated), $total)
            if ($reboot -gt 0) { $extra.Add((Get-AkariText -Key 'dlg.resultado.reinicio' -Count $reboot)) }
        }
        'simulado' {
            $glyph = 0xE946; $brush = 'B.NeutralFg'
            $title = Get-AkariText -Key 'dlg.resultado.simulado.titulo'
            $text = Get-AkariText -Key 'dlg.resultado.simulado.texto' -Count $simulated
        }
        default {
            $glyph = 0xE783; $brush = 'B.RiskHighFg'
            $title = Get-AkariText -Key 'dlg.resultado.erro.titulo'
            $text = Get-AkariText -Key 'dlg.resultado.erro.texto'
            if ($reason) { $extra.Add((Get-AkariText -Key 'dlg.resultado.motivo' -Arguments @([string]$reason))) }
        }
    }

    $UI.DlgResult_Icon.Text = [string][char]$glyph
    $UI.DlgResult_Icon.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $brush)
    $UI.DlgResult_Title.Text = $title
    $UI.DlgResult_Text.Text = $text
    $UI.DlgResult_Extra.ItemsSource = [string[]]$extra.ToArray()

    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($i in $items) {
        if ([string](Get-AkariObjectValue -InputObject $i -Name 'Status') -ne 'erro') { continue }
        $rows.Add((ConvertTo-AkariBindableItem -Property @{
                    Nome     = [string](Get-AkariObjectValue -InputObject $i -Name 'Nome' -Default '')
                    Prefixo  = [string](Get-AkariObjectValue -InputObject $i -Name 'Prefixo' -Default '')
                    Mensagem = Get-AkariResultMessage -Item $i
                }))
    }
    $UI.DlgResult_List.ItemsSource = (New-AkariObservableList -Item $rows.ToArray())
    $UI.DlgResult_ListHost.Visibility = if ($rows.Count -gt 0) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }

    Open-AkariOverlay -Name 'Result' -Root $root -Focus $UI.DlgResult_Close
    $state.DialogContext = @{ HasError = ($failed -gt 0 -or $status -eq 'erro'); Status = $status }
}

function Invoke-AkariResultAction {
    <#
    .SYNOPSIS
        Buttons of the Result overlay: close, or open the Log page (filtered to ERRO when
        the flow had errors).
    .PARAMETER Action
        close or log.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('close', 'log')]
        [string]$Action
    )
    $state = Get-AkariShellState
    if ($state.DialogCurrent -ne 'Result') { return }
    $hasError = [bool]$state.DialogContext.HasError
    Close-AkariOverlay -NoResume
    try {
        if ($Action -eq 'log') {
            if ($hasError) { Invoke-AkariNavigation -Name 'Log' -Parameter @{ Nivel = 'ERRO' } }
            else { Invoke-AkariNavigation -Name 'Log' }
        }
    } finally {
        Resume-AkariDialogQueue
    }
}

# ---------------------------------------------------------------- Banners

function Show-AkariRebootBanner {
    <#
    .SYNOPSIS
        Shows the "restart to finish" strip in Main_BannerHost (after the dry-run strip).
    .PARAMETER Count
        Items waiting for a restart.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$Count
    )
    $root = Get-AkariDialogRoot -Name 'RebootBanner'
    $bannerHost = $UI.Main_BannerHost
    if (-not $bannerHost.Children.Contains($root)) {
        $index = $bannerHost.Children.IndexOf($UI.Main_DryRunBanner) + 1
        $bannerHost.Children.Insert($index, $root)
    }
    $UI.DlgRebootBanner_Text.Text = Get-AkariText -Key 'banner.reinicio.texto' -Count $Count
    $root.Visibility = [System.Windows.Visibility]::Visible
    (Get-AkariShellState).RebootDismissed = $false
}

function Hide-AkariRebootBanner {
    <#
    .SYNOPSIS
        Hides the restart strip until the next flow that needs a restart.
    #>
    [CmdletBinding()]
    param()
    (Get-AkariShellState).RebootDismissed = $true
    if ($UI.ContainsKey('DlgRebootBanner_Root')) { $UI.DlgRebootBanner_Root.Visibility = [System.Windows.Visibility]::Collapsed }
}

function Restart-AkariComputer {
    <#
    .SYNOPSIS
        "Reiniciar agora" of the restart strip. In -DryRun only logs ([simulacao]).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Restart-Computer')) { return }
    if (-not (Test-AkariShouldChange -Target $env:COMPUTERNAME -Action 'Restart-Computer')) { return }
    Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.reinicio')
    Restart-Computer
}

function Show-AkariUpdateBanner {
    <#
    .SYNOPSIS
        Shows the "new version available" strip.
    .PARAMETER Version
        New version (example 5.1.0).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Version
    )
    $UI.Main_UpdateText.Text = Get-AkariText -Key 'banner.atualizacao.texto' -Arguments @($Version)
    $UI.Main_UpdateBanner.Visibility = [System.Windows.Visibility]::Visible
}

function Hide-AkariUpdateBanner {
    <#
    .SYNOPSIS
        Hides the update strip.
    #>
    [CmdletBinding()]
    param()
    $UI.Main_UpdateBanner.Visibility = [System.Windows.Visibility]::Collapsed
}

# ---------------------------------------------------------------- AdminRequired

function Show-AkariAdminRequired {
    <#
    .SYNOPSIS
        Own window shown when elevation was refused or failed (before the main window).
    .OUTPUTS
        'retry' or 'close'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $ErrorActionPreference = 'Stop'
    foreach ($k in @($UI.Keys)) { if ($k -like 'DlgAdminRequired_*') { $UI.Remove($k) } }
    $window = Import-AkariXaml -Path (Join-Path (Get-AkariPath -Name Src) 'ui\dialogs\AdminRequired.xaml')
    $UI.DlgAdminRequired_Retry.Add_Click({ param($s) [System.Windows.Window]::GetWindow($s).DialogResult = $true })
    $UI.DlgAdminRequired_Close.Add_Click({ param($s) [System.Windows.Window]::GetWindow($s).DialogResult = $false })
    $answer = $window.ShowDialog()
    if ($answer -eq $true) { return 'retry' }
    return 'close'
}
