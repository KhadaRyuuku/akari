#Requires -Version 5.1
# Pester 5 - src/ui/dialogs/Dialogs.ps1 (ARCHITECTURE 16 and 22.5): overlay queue,
# Esc/Enter, ConfirmApply, Progress, Result, banners and AdminRequired.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . (Join-Path $PSScriptRoot '_ShellStubs.ps1')
    $null = Initialize-AkariShellTestHost
    $UI = @{}
    $null = $UI.Count
    . (Join-Path $script:RepoRoot 'src\ui\Shell.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\dialogs\Dialogs.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\Flows.ps1')

    function Get-TestKey {
        param([System.Windows.Input.Key]$Key)
        $source = [System.Windows.Interop.HwndSource]::new([System.Windows.Interop.HwndSourceParameters]::new('akari-test'))
        $script:TestSources.Add($source)
        $k = [System.Windows.Input.KeyEventArgs]::new([System.Windows.Input.Keyboard]::PrimaryDevice, $source, 0, $Key)
        $k.RoutedEvent = [System.Windows.Input.Keyboard]::PreviewKeyDownEvent
        return $k
    }
    function Get-TestTweak {
        param([string]$Id, [string]$Risco = 'baixo', [bool]$Reiniciar = $false)
        [pscustomobject]@{ id = $Id; nome = "tweak.$Id.nome"; oQueMuda = "tweak.$Id.muda"; risco = $Risco; reiniciar = $Reiniciar }
    }
    function Get-TestLogEntry {
        param([string]$Message)
        ConvertTo-AkariBindableItem -Property @{ Hora = '10:00:00'; Nivel = 'INFO'; NivelRotulo = 'INFO'; Mensagem = $Message }
    }
    $script:TestSources = New-Object System.Collections.Generic.List[object]
}

AfterAll {
    foreach ($s in $script:TestSources) { $s.Dispose() }
}

Describe 'Dialogs.ps1' {
    BeforeEach {
        Reset-AkariShellTestState
        Mock Invoke-AkariUiLater { & $ScriptBlock }
        $null = Initialize-AkariMainWindow
        $script:Calls = New-Object System.Collections.Generic.List[object]
    }

    Context 'Message and the queue' {
        It 'shows a notice with only the OK button' {
            Show-AkariMessage -Title 'T' -Text 'X'
            (Get-AkariShellState).DialogCurrent | Should -Be 'Message'
            $UI.Main_OverlayHost.Visibility | Should -Be 'Visible'
            $UI.DlgMessage_Cancel.Visibility | Should -Be 'Collapsed'
            $UI.DlgMessage_Confirm.Content | Should -Be 'comum.ok'
        }

        It 'runs OnConfirm after closing and hides the overlay' {
            Show-AkariMessage -Title 'T' -Text 'X' -ConfirmText 'Sim' -CancelText 'Nao' -Danger -OnConfirm { $script:Calls.Add('ok') }
            $UI.DlgMessage_Cancel.Visibility | Should -Be 'Visible'
            $UI.DlgMessage_Confirm.Style | Should -Be ([System.Windows.Application]::Current.Resources['Btn.Danger'])
            Invoke-AkariMessageAction -Action confirm
            $script:Calls -join ',' | Should -Be 'ok'
            (Get-AkariShellState).DialogCurrent | Should -BeNullOrEmpty
            $UI.Main_OverlayHost.Visibility | Should -Be 'Collapsed'
        }

        It 'queues a second dialog until the first one closes' {
            Show-AkariMessage -Title 'A' -Text 'X'
            Show-AkariMessage -Title 'B' -Text 'Y' -OnCancel { $script:Calls.Add('cancel-b') }
            $UI.DlgMessage_Title.Text | Should -Be 'A'
            Invoke-AkariMessageAction -Action confirm
            $UI.DlgMessage_Title.Text | Should -Be 'B'
            Invoke-AkariMessageAction -Action cancel
            $script:Calls -join ',' | Should -Be 'cancel-b'
            $UI.Main_OverlayHost.Visibility | Should -Be 'Collapsed'
        }

        It 'Esc cancels and Enter confirms' {
            Show-AkariMessage -Title 'A' -Text 'X' -CancelText 'c' -OnCancel { $script:Calls.Add('esc') } -OnConfirm { $script:Calls.Add('enter') }
            $k = Get-TestKey -Key Escape
            Invoke-AkariDialogKey -KeyEvent $k
            $k.Handled | Should -BeTrue
            Show-AkariMessage -Title 'B' -Text 'Y' -OnConfirm { $script:Calls.Add('enter') }
            Invoke-AkariDialogKey -KeyEvent (Get-TestKey -Key Enter)
            $script:Calls -join ',' | Should -Be 'esc,enter'
        }

        It 'ignores keys without a dialog' {
            $k = Get-TestKey -Key Escape
            Invoke-AkariDialogKey -KeyEvent $k
            $k.Handled | Should -BeFalse
        }
    }

    Context 'ConfirmApply' {
        It 'groups by risk, high first, and checks everything without a preset' {
            Show-AkariConfirmApply -Items @((Get-TestTweak a), (Get-TestTweak b alto), (Get-TestTweak c medio $true)) -Action Undo -OnConfirm { }
            $groups = @($UI.DlgConfirmApply_Groups.ItemsSource)
            ($groups | ForEach-Object { $_['Risco'] }) -join ',' | Should -Be 'alto,medio,baixo'
            $groups[0]['Rotulo'] | Should -Be 'dlg.confirmar.grupo|risco.rotulo.alto,1'
            @((Get-AkariShellState).DialogContext.Items | Where-Object { -not $_['Marcado'] }).Count | Should -Be 0
            $UI.DlgConfirmApply_Title.Text | Should -Be 'dlg.confirmar.titulo.desfazer.n|3'
            $UI.DlgConfirmApply_Reinicio.Text | Should -Be 'dlg.confirmar.reinicio.um|1'
            $UI.DlgConfirmApply_Ponto.IsEnabled | Should -BeTrue -Because 'undo never locks the restore point'
            $UI.DlgConfirmApply_ExtremoAviso.Visibility | Should -Be 'Collapsed'
        }

        It 'with a preset the high items start unchecked, with the warning, and extremo locks the point' {
            $script:StubSettings.pontoRestauracao = $false
            Show-AkariConfirmApply -Items @((Get-TestTweak a), (Get-TestTweak b alto)) -Action Apply -Preset extremo -OnConfirm { }
            $ctx = (Get-AkariShellState).DialogContext
            ($ctx.Items | Where-Object { $_['Risco'] -eq 'alto' })['Marcado'] | Should -BeFalse
            $UI.DlgConfirmApply_ExtremoAviso.Visibility | Should -Be 'Visible'
            $UI.DlgConfirmApply_Title.Text | Should -Be 'dlg.confirmar.titulo.preset|preset.extremo.nome'
            $UI.DlgConfirmApply_Ponto.IsChecked | Should -BeTrue
            $UI.DlgConfirmApply_Ponto.IsEnabled | Should -BeFalse
            $UI.DlgConfirmApply_PontoDica.Text | Should -Be 'dlg.confirmar.pontoObrigatorio'
        }

        It 'locks the point while a high item is checked and restores the choice after' {
            $script:StubSettings.pontoRestauracao = $false
            Show-AkariConfirmApply -Items @((Get-TestTweak a), (Get-TestTweak b alto)) -Action Apply -Preset gamer -OnConfirm { }
            $high = (Get-AkariShellState).DialogContext.Items | Where-Object { $_['Risco'] -eq 'alto' }
            $UI.DlgConfirmApply_Ponto.IsEnabled | Should -BeTrue
            $UI.DlgConfirmApply_Ponto.IsChecked | Should -BeFalse
            $high['Marcado'] = $true
            $UI.DlgConfirmApply_Ponto.IsEnabled | Should -BeFalse
            $UI.DlgConfirmApply_Ponto.IsChecked | Should -BeTrue
            $high['Marcado'] = $false
            $UI.DlgConfirmApply_Ponto.IsEnabled | Should -BeTrue
            $UI.DlgConfirmApply_Ponto.IsChecked | Should -BeFalse
        }

        It 'keeps the restore point choice made by UI Automation (Narrator) through a lock' {
            $script:StubSettings.pontoRestauracao = $true
            Show-AkariConfirmApply -Items @((Get-TestTweak a), (Get-TestTweak b alto)) -Action Apply -Preset gamer -OnConfirm { }
            $peer = [System.Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($UI.DlgConfirmApply_Ponto)
            $peer.GetPattern([System.Windows.Automation.Peers.PatternInterface]::Toggle).Toggle()
            $high = (Get-AkariShellState).DialogContext.Items | Where-Object { $_['Risco'] -eq 'alto' }
            $high['Marcado'] = $true
            $UI.DlgConfirmApply_Ponto.IsChecked | Should -BeTrue
            $high['Marcado'] = $false
            $UI.DlgConfirmApply_Ponto.IsChecked | Should -BeFalse
        }

        It 'disables the main button when nothing is checked' {
            Show-AkariConfirmApply -Items @((Get-TestTweak a)) -Action Apply -OnConfirm { }
            (Get-AkariShellState).DialogContext.Items[0]['Marcado'] = $false
            $UI.DlgConfirmApply_Confirm.IsEnabled | Should -BeFalse
            $UI.DlgConfirmApply_Nenhum.Visibility | Should -Be 'Visible'
            $UI.DlgConfirmApply_Title.Text | Should -Be 'dlg.confirmar.titulo.aplicar.n|0'
        }

        It 'asks a second confirmation for high items and passes only the checked ones' {
            Show-AkariConfirmApply -Items @((Get-TestTweak a), (Get-TestTweak b alto), (Get-TestTweak c)) -Action Apply `
                -OnConfirm { param($Items, $CreateRestorePoint) $script:Calls.Add(@{ Ids = (@($Items | ForEach-Object { $_.id }) -join ','); Ponto = $CreateRestorePoint }) }
            ((Get-AkariShellState).DialogContext.Items | Where-Object { $_['Id'] -eq 'c' })['Marcado'] = $false
            Invoke-AkariConfirmApplyAction -Action confirm
            $UI.DlgConfirmApply_Step2.Visibility | Should -Be 'Visible'
            @($UI.DlgConfirmApply_HighList.ItemsSource).Count | Should -Be 1
            @($UI.DlgConfirmApply_HighList.ItemsSource)[0]['OQueMuda'] | Should -Be 'tweak.b.muda'
            $script:Calls.Count | Should -Be 0
            Invoke-AkariConfirmApplyAction -Action back
            $UI.DlgConfirmApply_Step1.Visibility | Should -Be 'Visible'
            Invoke-AkariConfirmApplyAction -Action confirm
            Invoke-AkariConfirmApplyAction -Action confirmHigh
            $script:Calls.Count | Should -Be 1
            $script:Calls[0].Ids | Should -Be 'b,a'
            $script:Calls[0].Ponto | Should -BeTrue
            (Get-AkariShellState).DialogCurrent | Should -BeNullOrEmpty
        }

        It 'skips the second confirmation when confirmarRiscoAlto is off' {
            $script:StubSettings.confirmarRiscoAlto = $false
            Show-AkariConfirmApply -Items @((Get-TestTweak b alto)) -Action Apply -OnConfirm { $script:Calls.Add('ok') }
            Invoke-AkariConfirmApplyAction -Action confirm
            $script:Calls -join ',' | Should -Be 'ok'
        }

        It 'cancel runs OnCancel' {
            Show-AkariConfirmApply -Items @((Get-TestTweak a)) -Action Apply -OnConfirm { $script:Calls.Add('ok') } -OnCancel { $script:Calls.Add('cancel') }
            Invoke-AkariDialogKey -KeyEvent (Get-TestKey -Key Escape)
            $script:Calls -join ',' | Should -Be 'cancel'
        }

        It 'warns when the system protection is off' {
            (Get-AkariShellState).Protection = [pscustomobject]@{ Drive = 'C:'; Habilitada = $false }
            Show-AkariConfirmApply -Items @((Get-TestTweak a)) -Action Apply -OnConfirm { }
            $UI.DlgConfirmApply_ProtecaoAviso.Visibility | Should -Be 'Visible'
            $UI.DlgConfirmApply_ProtecaoAviso.Text | Should -Be 'dlg.confirmar.protecaoDesligada|C:'
        }
    }

    Context 'Progress' {
        It 'updates the bar, the item text and the cancel state' {
            Show-AkariProgress -Title 'P' -Cancelable -OnCancel { $script:Calls.Add('cancel') }
            $UI.DlgProgress_Bar.IsIndeterminate | Should -BeTrue
            Write-AkariProgress -Value 3 -Maximum 12 -ItemText 'item'
            $UI.DlgProgress_Bar.IsIndeterminate | Should -BeFalse
            $UI.DlgProgress_Bar.Value | Should -Be 3
            $UI.DlgProgress_Bar.Maximum | Should -Be 12
            $UI.DlgProgress_Item.Text | Should -Be 'item'
            Invoke-AkariProgressCancel
            Invoke-AkariDialogKey -KeyEvent (Get-TestKey -Key Escape)
            $script:Calls -join ',' | Should -Be 'cancel'
            $UI.DlgProgress_Canceling.Visibility | Should -Be 'Visible'
            $UI.DlgProgress_Cancel.IsEnabled | Should -BeFalse
        }

        It 'hides the cancel button when not cancelable' {
            Show-AkariProgress -Title 'P'
            $UI.DlgProgress_Cancel.Visibility | Should -Be 'Collapsed'
        }

        It 'keeps the last 6 log entries written after it opened' {
            $script:StubLog.Add((Get-TestLogEntry -Message 'antes'))
            Show-AkariProgress -Title 'P'
            1..8 | ForEach-Object { $script:StubLog.Add((Get-TestLogEntry -Message "m$_")) }
            (@($UI.DlgProgress_Log.ItemsSource) | ForEach-Object { $_['Mensagem'] }) -join ',' | Should -Be 'm3,m4,m5,m6,m7,m8'
            Close-AkariProgress
            $script:StubLog.Add((Get-TestLogEntry -Message 'depois'))
            @($UI.DlgProgress_Log.ItemsSource).Count | Should -Be 6
            $UI.Main_OverlayHost.Visibility | Should -Be 'Collapsed'
        }
    }

    Context 'Result' {
        It 'shows <Status>' -ForEach @(
            @{ Status = 'sucesso'; Title = 'dlg.resultado.sucesso.titulo'; Text = 'dlg.resultado.sucesso.aplicar.n|2'; List = 'Collapsed' }
            @{ Status = 'parcial'; Title = 'dlg.resultado.parcial.titulo'; Text = 'dlg.resultado.parcial.texto|2,3'; List = 'Visible' }
            @{ Status = 'erro'; Title = 'dlg.resultado.erro.titulo'; Text = 'dlg.resultado.erro.texto'; List = 'Visible' }
            @{ Status = 'cancelado'; Title = 'dlg.resultado.cancelado.titulo'; Text = 'dlg.resultado.cancelado.texto|3,3'; List = 'Visible' }
            @{ Status = 'simulado'; Title = 'dlg.resultado.simulado.titulo'; Text = 'dlg.resultado.simulado.texto.n|0'; List = 'Visible' }
        ) {
            $items = @([pscustomobject]@{ Nome = 'A'; Prefixo = 'reg'; Status = 'erro'; Erro = 'acesso negado'; Mensagens = @() })
            if ($Status -eq 'sucesso') { $items = @() }
            Show-AkariResult -Result ([pscustomobject]@{ Acao = 'aplicar'; Total = 3; Ok = 2; Pulado = 0; Erro = 1; Simulado = 0; RequerReinicio = 1; Status = $Status; MotivoAborto = 'falhou'; Itens = $items })
            $UI.DlgResult_Title.Text | Should -Be $Title
            $UI.DlgResult_Text.Text | Should -Be $Text
            $UI.DlgResult_ListHost.Visibility | Should -Be $List
            if ($Status -ne 'sucesso') { @($UI.DlgResult_List.ItemsSource)[0]['Mensagem'] | Should -Be 'acesso negado' }
        }

        It 'adds skipped, restarts and the abort reason' {
            Show-AkariResult -Result ([pscustomobject]@{ Acao = 'aplicar'; Total = 3; Ok = 2; Pulado = 1; Erro = 0; Simulado = 0; RequerReinicio = 2; Status = 'sucesso'; MotivoAborto = $null; Itens = @() })
            @($UI.DlgResult_Extra.ItemsSource) -join ',' | Should -Be 'dlg.resultado.pulados.um|1,dlg.resultado.reinicio.n|2'
            Invoke-AkariResultAction -Action close
            Show-AkariResult -Result (ConvertTo-AkariBatchResult -Acao 'aplicar' -Abortado -MotivoAborto 'sem ponto')
            @($UI.DlgResult_Extra.ItemsSource) -join ',' | Should -Be 'dlg.resultado.motivo|sem ponto'
        }

        It 'replaces an open Progress directly, ahead of the queue' {
            Show-AkariProgress -Title 'P'
            Show-AkariMessage -Title 'queued' -Text 'X'
            Show-AkariResult -Result (ConvertTo-AkariBatchResult -Acao 'script' -Item @([pscustomobject]@{ Status = 'ok' }))
            (Get-AkariShellState).DialogCurrent | Should -Be 'Result'
            Invoke-AkariResultAction -Action close
            $UI.DlgMessage_Title.Text | Should -Be 'queued'
        }

        It '"Ver no log" opens the Log page filtered to ERRO when the flow failed' {
            Mock Invoke-AkariNavigation {}
            Show-AkariResult -Result (ConvertTo-AkariBatchResult -Acao 'script' -Item @([pscustomobject]@{ Status = 'erro' }))
            Invoke-AkariResultAction -Action log
            Should -Invoke Invoke-AkariNavigation -Times 1 -ParameterFilter { $Name -eq 'Log' -and $Parameter.Nivel -eq 'ERRO' }
            Show-AkariResult -Result (ConvertTo-AkariBatchResult -Acao 'script' -Item @([pscustomobject]@{ Status = 'ok' }))
            Invoke-AkariResultAction -Action log
            Should -Invoke Invoke-AkariNavigation -Times 1 -ParameterFilter { $Name -eq 'Log' -and $null -eq $Parameter }
        }
    }

    Context 'Banners' {
        It 'shows the restart strip after the simulation strip' {
            Show-AkariRebootBanner -Count 3
            $UI.Main_BannerHost.Children.IndexOf($UI.DlgRebootBanner_Root) | Should -Be 1
            $UI.DlgRebootBanner_Text.Text | Should -Be 'banner.reinicio.texto.n|3'
            $UI.DlgRebootBanner_Root.Visibility | Should -Be 'Visible'
            Show-AkariRebootBanner -Count 1
            @($UI.Main_BannerHost.Children | Where-Object { $_ -eq $UI.DlgRebootBanner_Root }).Count | Should -Be 1
            Hide-AkariRebootBanner
            $UI.DlgRebootBanner_Root.Visibility | Should -Be 'Collapsed'
        }

        It '"Reiniciar agora" asks and then restarts' {
            Mock Restart-Computer {}
            Show-AkariRebootBanner -Count 1
            $UI.DlgRebootBanner_Now.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $UI.DlgMessage_Title.Text | Should -Be 'banner.reinicio.confirmar.titulo'
            Should -Invoke Restart-Computer -Times 0
            Invoke-AkariMessageAction -Action confirm
            Should -Invoke Restart-Computer -Times 1
            @($script:StubLogCalls | Where-Object { $_.Message -eq 'log.msg.reinicio' }).Count | Should -Be 1
        }

        It 'never restarts in -DryRun' {
            Mock Restart-Computer {}
            $script:StubRuntime = [pscustomobject]@{ DryRun = $true; NoElevate = $true; Admin = $false }
            Restart-AkariComputer
            Should -Invoke Restart-Computer -Times 0
        }

        It 'shows and hides the update strip' {
            Show-AkariUpdateBanner -Version '5.1.0'
            $UI.Main_UpdateText.Text | Should -Be 'banner.atualizacao.texto|5.1.0'
            $UI.Main_UpdateBanner.Visibility | Should -Be 'Visible'
            Hide-AkariUpdateBanner
            $UI.Main_UpdateBanner.Visibility | Should -Be 'Collapsed'
        }
    }

    Context 'Keyboard (review)' {
        It 'Enter on a focused Cancelar is left to that button' {
            Show-AkariMessage -Title 'A' -Text 'X' -CancelText 'c' -OnConfirm { $script:Calls.Add('confirm') }
            $k = Get-TestKey -Key Enter
            $UI.DlgMessage_Cancel.RaiseEvent($k)
            $script:Calls.Count | Should -Be 0
            $k.Handled | Should -BeFalse
            (Get-AkariShellState).DialogCurrent | Should -Be 'Message'
        }

        It 'Enter on "Ver no log" is left to that button' {
            Mock Invoke-AkariNavigation {}
            Show-AkariResult -Result (ConvertTo-AkariBatchResult -Acao 'script' -Item @([pscustomobject]@{ Status = 'ok' }))
            $UI.DlgResult_ViewLog.RaiseEvent((Get-TestKey -Key Enter))
            (Get-AkariShellState).DialogCurrent | Should -Be 'Result'
        }

        It 'ignores auto-repeated keys' {
            Show-AkariMessage -Title 'A' -Text 'X' -OnConfirm { $script:Calls.Add('confirm') }
            $k = Get-TestKey -Key Enter
            [System.Windows.Input.KeyEventArgs].GetField('_isRepeat', [System.Reflection.BindingFlags]'NonPublic,Instance').SetValue($k, $true)
            Invoke-AkariDialogKey -KeyEvent $k
            $k.Handled | Should -BeTrue
            $script:Calls.Count | Should -Be 0
        }

        It 'the high-risk step focuses Voltar and Enter does not confirm it' {
            Show-AkariConfirmApply -Items @((Get-TestTweak b alto)) -Action Apply -OnConfirm { $script:Calls.Add('ok') }
            Invoke-AkariConfirmApplyAction -Action confirm
            (Get-AkariShellState).PendingFocus | Should -Be $UI.DlgConfirmApply_Back
            Invoke-AkariDialogKey -KeyEvent (Get-TestKey -Key Enter)
            $script:Calls.Count | Should -Be 0
            $UI.DlgConfirmApply_Step2.Visibility | Should -Be 'Visible'
        }

        It 'Esc cancels a running flow only from its Cancelar button' {
            Show-AkariProgress -Title 'P' -Cancelable -OnCancel { $script:Calls.Add('cancel') }
            Invoke-AkariDialogKey -KeyEvent (Get-TestKey -Key Escape)
            $script:Calls.Count | Should -Be 0
            $UI.DlgProgress_Cancel.RaiseEvent((Get-TestKey -Key Escape))
            $script:Calls -join ',' | Should -Be 'cancel'
        }
    }

    Context 'Priority over Progress (review)' {
        It 'erro.ocupado opens over the Progress, which comes back' {
            Show-AkariProgress -Title 'P' -Cancelable
            $script:StubBusy = $true
            Test-AkariFlowBusy | Should -BeTrue
            (Get-AkariShellState).DialogCurrent | Should -Be 'Message'
            $UI.Main_OverlayHost.Children.Count | Should -Be 2
            Test-AkariFlowBusy | Should -BeTrue
            (Get-AkariShellState).DialogQueue.Count | Should -Be 0 -Because 'the same notice is not repeated'
            Invoke-AkariMessageAction -Action confirm
            (Get-AkariShellState).DialogCurrent | Should -Be 'Progress'
            $UI.Main_OverlayHost.Children.Count | Should -Be 1
            (Get-AkariShellState).DialogContext.Cancelable | Should -BeTrue
        }

        It '"sair ocupado" opens over the Progress' {
            Show-AkariProgress -Title 'P'
            $script:StubBusy = $true
            $e = [System.ComponentModel.CancelEventArgs]::new()
            Invoke-AkariWindowClosing -CancelEvent $e
            $e.Cancel | Should -BeTrue
            $UI.DlgMessage_Title.Text | Should -Be 'dlg.sair.ocupado.titulo'
            Invoke-AkariMessageAction -Action cancel
            (Get-AkariShellState).DialogCurrent | Should -Be 'Progress'
        }

        It 'a flow that ends under the notice drops the Progress and queues the Result' {
            Show-AkariProgress -Title 'P'
            $script:StubBusy = $true
            $null = Test-AkariFlowBusy
            Show-AkariResult -Result (ConvertTo-AkariBatchResult -Acao 'script' -Item @([pscustomobject]@{ Status = 'ok' }))
            $UI.Main_OverlayHost.Children.Contains($UI.DlgProgress_Root) | Should -BeFalse
            (Get-AkariShellState).DialogCurrent | Should -Be 'Message'
            Invoke-AkariMessageAction -Action confirm
            (Get-AkariShellState).DialogCurrent | Should -Be 'Result'
        }

        It 'stale duplicates and busy notices leave the queue' {
            Show-AkariMessage -Title 'A' -Text 'X'
            Show-AkariMessage -Title 'B' -Text 'Y'
            Show-AkariMessage -Title 'B' -Text 'Y2'
            (Get-AkariShellState).DialogQueue.Count | Should -Be 1
            Show-AkariPriorityMessage -Title 'busy' -Text 'Z' -Tag 'busy'
            (Get-AkariShellState).DialogQueue[0].Parameters.Title | Should -Be 'busy' -Because 'priority requests go first'
            Close-AkariProgress
            (Get-AkariShellState).DialogQueue.Count | Should -Be 1
        }
    }

    Context 'Restart banner (review)' {
        It '"Depois" is remembered until the next flow asks again' {
            Show-AkariRebootBanner -Count 1
            Hide-AkariRebootBanner
            (Get-AkariShellState).RebootDismissed | Should -BeTrue
            Show-AkariRebootBanner -Count 2
            (Get-AkariShellState).RebootDismissed | Should -BeFalse
        }
    }

    Context 'AdminRequired' {
        It 'is a Window with retry and close' {
            $w = Import-AkariXaml -Path (Join-Path $script:RepoRoot 'src\ui\dialogs\AdminRequired.xaml')
            $w | Should -BeOfType ([System.Windows.Window])
            $UI.DlgAdminRequired_Retry.IsDefault | Should -BeTrue
            $UI.DlgAdminRequired_Close.IsCancel | Should -BeTrue
        }
    }
}
