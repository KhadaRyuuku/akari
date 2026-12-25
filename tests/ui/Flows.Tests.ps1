#Requires -Version 5.1
# Pester 5 - src/ui/Flows.ps1 (ARCHITECTURE 17, 22.3-22.5). Jobs are recorded by
# the Invoke-AkariAsync stub; the tests run the worker bodies against fake core
# functions and call OnProgress/OnDone by hand. Nothing touches the system.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . (Join-Path $PSScriptRoot '_ShellStubs.ps1')
    $null = Initialize-AkariShellTestHost
    $UI = @{}
    $null = $UI.Count
    . (Join-Path $script:RepoRoot 'src\ui\Shell.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\dialogs\Dialogs.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\Flows.ps1')

    function Get-TestTweak {
        param([string]$Id, [string]$Risco = 'baixo')
        [pscustomobject]@{ id = $Id; nome = "tweak.$Id.nome"; oQueMuda = "tweak.$Id.muda"; risco = $Risco; reiniciar = $false; Visivel = $true }
    }
    function Get-TestJob {
        param([string]$Name)
        @($script:StubJobs | Where-Object { $_.Name -eq $Name }) | Select-Object -Last 1
    }
    function Get-TestItem {
        param([string]$Status, [bool]$Reboot = $false)
        [pscustomobject]@{ Id = 'x'; Nome = 'X'; Prefixo = 'reg'; Acao = 'aplicar'; Status = $Status; RequerReinicio = $Reboot; Mensagens = @(); Erro = $null; Opcao = $null; DuracaoMs = 1 }
    }
    function Invoke-TestWorker {
        # Runs a recorded worker body with a fake job (core calls are Mocked by the test)
        param([object]$Job)
        & $Job.ScriptBlock -Job ([pscustomobject]@{ Id = '1'; Name = $Job.Name; Sync = @{} }) -Arguments $Job.Arguments
    }
    function Complete-TestJob {
        param([object]$Job, [string]$Status = 'Completed', [object[]]$Output = @(), [string]$ErrorText)
        & $Job.OnDone ([pscustomobject]@{ Id = '1'; Name = $Job.Name; Status = $Status; Output = $Output; Error = $ErrorText; DurationMs = 1 }) $Job.Handle
    }
}

Describe 'Flows.ps1' {
    BeforeEach {
        Reset-AkariShellTestState
        $null = Initialize-AkariMainWindow
        Mock Invoke-AkariPageRefresh {}
        Mock Invoke-AkariUiLater { & $ScriptBlock }
    }

    Context 'ConvertTo-AkariBatchResult' {
        It 'status <Expected>' -ForEach @(
            @{ Items = @('ok', 'pulado'); Expected = 'sucesso' }
            @{ Items = @('ok', 'erro'); Expected = 'parcial' }
            @{ Items = @('erro', 'erro'); Expected = 'erro' }
            @{ Items = @('pulado', 'erro'); Expected = 'parcial' }
            @{ Items = @('simulado', 'pulado'); Expected = 'simulado' }
            @{ Items = @(); Expected = 'sucesso' }
        ) {
            $r = ConvertTo-AkariBatchResult -Acao 'aplicar' -Item @($Items | ForEach-Object { Get-TestItem -Status $_ })
            $r.Status | Should -Be $Expected
            $r.Total | Should -Be $Items.Count
        }

        It 'aborted and canceled win, and restarts count only ok items' {
            (ConvertTo-AkariBatchResult -Acao x -Item @(Get-TestItem ok) -Abortado -MotivoAborto 'm').Status | Should -Be 'erro'
            (ConvertTo-AkariBatchResult -Acao x -Item @(Get-TestItem ok) -Cancelado).Status | Should -Be 'cancelado'
            (ConvertTo-AkariBatchResult -Acao x -Item @((Get-TestItem ok $true), (Get-TestItem erro $true))).RequerReinicio | Should -Be 1
        }

        It 'maps New-AkariRestorePoint results' {
            (ConvertFrom-AkariRestorePointResult -InputObject ([pscustomobject]@{ Ok = $true; Descricao = 'd' }) -Descricao 'x').Status | Should -Be 'ok'
            (ConvertFrom-AkariRestorePointResult -InputObject ([pscustomobject]@{ Ok = $false; Simulado = $true }) -Descricao 'x').Status | Should -Be 'simulado'
            (ConvertFrom-AkariRestorePointResult -InputObject ([pscustomobject]@{ Ok = $false; BloqueadoPorPolitica = $true }) -Descricao 'x').Erro | Should -Be 'log.msg.ponto.politica'
            (ConvertFrom-AkariRestorePointResult -InputObject ([pscustomobject]@{ Ok = $false; JaExistiam = $true }) -Descricao 'x').Erro | Should -Be 'log.msg.ponto.existente'
            (ConvertFrom-AkariRestorePointResult -InputObject ([pscustomobject]@{ Ok = $false; Erro = 'vss' }) -Descricao 'x').Erro | Should -Be 'log.msg.ponto.falhou|vss'
        }
    }

    Context 'busy' {
        It '<Name> shows erro.ocupado and starts nothing' -ForEach @(
            @{ Name = 'apply'; Run = { Invoke-AkariApplyFlow -Items @(Get-TestTweak a) -Action Apply } }
            @{ Name = 'apps'; Run = { Invoke-AkariAppsFlow -Apps @([pscustomobject]@{ id = 'x' }) -Action Install } }
            @{ Name = 'script'; Run = { Invoke-AkariScriptFlow -Script ([pscustomobject]@{ arquivo = 'scripts/a.ps1'; risco = 'baixo'; reversivel = $true }) } }
            @{ Name = 'gpu'; Run = { Invoke-AkariNvidiaImportFlow -Path 'C:\x.nip' } }
            @{ Name = 'ponto'; Run = { Invoke-AkariRestorePointFlow } }
            @{ Name = 'backup'; Run = { Invoke-AkariManualBackupFlow } }
            @{ Name = 'restore'; Run = { Invoke-AkariBackupRestoreFlow -SessionId '2026-12-13_2110' } }
            @{ Name = 'undo'; Run = { Invoke-AkariUndoAllFlow } }
        ) {
            $script:StubBusy = $true
            & $Run
            $script:StubJobs.Count | Should -Be 0
            $UI.DlgMessage_Title.Text | Should -Be 'dlg.ocupado.titulo'
            $UI.DlgMessage_Text.Text | Should -Be 'erro.ocupado'
        }
    }

    Context 'Invoke-AkariApplyFlow' {
        It 'does nothing without items' {
            Invoke-AkariApplyFlow -Items @() -Action Apply
            (Get-AkariShellState).DialogCurrent | Should -BeNullOrEmpty
        }

        It 'confirms, then runs an exclusive apply job with the batch arguments' {
            Invoke-AkariApplyFlow -Items @((Get-TestTweak a), (Get-TestTweak b)) -Action Apply -Source tweaks -Opcoes @{ a = 'cloudflare' }
            (Get-AkariShellState).DialogCurrent | Should -Be 'ConfirmApply'
            $script:StubSettings.pontoRestauracao | Should -BeTrue
            Invoke-AkariConfirmApplyAction -Action confirm
            $job = Get-TestJob apply
            $job.Exclusive | Should -BeTrue
            $job.Arguments.Action | Should -Be 'Apply'
            @($job.Arguments.Tweaks).Count | Should -Be 2
            $job.Arguments.CreateRestorePoint | Should -BeTrue
            $job.Arguments.RequireNewRestorePoint | Should -BeFalse
            $job.Arguments.Origem | Should -Be 'tweaks'
            (Get-AkariShellState).DialogCurrent | Should -Be 'Progress'
            $UI.DlgProgress_Title.Text | Should -Be 'dlg.progresso.titulo.aplicar'
            $UI.DlgProgress_Cancel.Visibility | Should -Be 'Visible'
        }

        It 'the worker calls Invoke-AkariTweakBatch with the switches' {
            Mock Invoke-AkariTweakBatch { [pscustomobject]@{ Status = 'sucesso' } }
            Invoke-AkariApplyFlow -Items @((Get-TestTweak a), (Get-TestTweak b alto)) -Action Apply -Preset extremo -Source painel
            ((Get-AkariShellState).DialogContext.Items | Where-Object { $_['Risco'] -eq 'alto' })['Marcado'] = $true
            Invoke-AkariConfirmApplyAction -Action confirm
            Invoke-AkariConfirmApplyAction -Action confirmHigh
            [void](Invoke-TestWorker -Job (Get-TestJob apply))
            Should -Invoke Invoke-AkariTweakBatch -Times 1 -Exactly -ParameterFilter {
                @($Tweak).Count -eq 2 -and $Action -eq 'Apply' -and $CreateRestorePoint -and $RequireNewRestorePoint -and
                $Preset -eq 'extremo' -and $Origem -eq 'painel' -and $Job.Name -eq 'apply'
            } -Because 'extremo or a high item requires a NEW restore point (22.5)'
        }

        It 'undo never requires a new restore point' {
            Invoke-AkariApplyFlow -Items @(Get-TestTweak b alto) -Action Undo -Source backup
            Invoke-AkariConfirmApplyAction -Action confirm
            $job = Get-TestJob apply
            $job.Arguments.Action | Should -Be 'Undo'
            $job.Arguments.RequireNewRestorePoint | Should -BeFalse
            $UI.DlgProgress_Title.Text | Should -Be 'dlg.progresso.titulo.desfazer'
        }

        It 'maps the progress messages' {
            Invoke-AkariApplyFlow -Items @(Get-TestTweak a) -Action Apply
            Invoke-AkariConfirmApplyAction -Action confirm
            $job = Get-TestJob apply
            & $job.OnProgress @{ Etapa = 'ponto' } $job.Handle
            $UI.DlgProgress_Bar.IsIndeterminate | Should -BeTrue
            $UI.DlgProgress_Item.Text | Should -Be 'dlg.progresso.etapa.ponto'
            & $job.OnProgress ([pscustomobject]@{ Etapa = 'item'; Indice = 3; Total = 12; Nome = 'Plano' }) $job.Handle
            $UI.DlgProgress_Bar.IsIndeterminate | Should -BeFalse
            $UI.DlgProgress_Bar.Value | Should -Be 2
            $UI.DlgProgress_Item.Text | Should -Be 'dlg.progresso.item|3,12,Plano'
            & $job.OnProgress @{ Etapa = 'itemFeito'; Indice = 3; Total = 12 } $job.Handle
            $UI.DlgProgress_Bar.Value | Should -Be 3
        }

        It 'cancel stops the job cooperatively' {
            Mock Stop-AkariAsync {}
            Invoke-AkariApplyFlow -Items @(Get-TestTweak a) -Action Apply
            Invoke-AkariConfirmApplyAction -Action confirm
            Invoke-AkariProgressCancel
            Should -Invoke Stop-AkariAsync -Times 1
        }

        It 'OnDone shows the result, adds pending restarts and refreshes the pages' {
            Invoke-AkariApplyFlow -Items @(Get-TestTweak a) -Action Apply
            Invoke-AkariConfirmApplyAction -Action confirm
            $batch = ConvertTo-AkariBatchResult -Acao aplicar -Item @((Get-TestItem ok $true), (Get-TestItem ok $true))
            Complete-TestJob -Job (Get-TestJob apply) -Output @($batch)
            (Get-AkariShellState).DialogCurrent | Should -Be 'Result'
            $UI.DlgResult_Title.Text | Should -Be 'dlg.resultado.sucesso.titulo'
            $UI.DlgRebootBanner_Text.Text | Should -Be 'banner.reinicio.texto.n|2'
            Should -Invoke Invoke-AkariPageRefresh -Times 1 -ParameterFilter { ($Name -join ',') -eq 'Tweaks,Painel,Backup,Gpu,Diagnostico' }
            Invoke-AkariResultAction -Action close
            Invoke-AkariApplyFlow -Items @(Get-TestTweak a) -Action Apply
            Invoke-AkariConfirmApplyAction -Action confirm
            Complete-TestJob -Job (Get-TestJob apply) -Output @(ConvertTo-AkariBatchResult -Acao aplicar -Item @(Get-TestItem ok $true))
            $UI.DlgRebootBanner_Text.Text | Should -Be 'banner.reinicio.texto.n|3'
        }

        It 'a simulated batch never shows the restart strip' {
            Invoke-AkariApplyFlow -Items @(Get-TestTweak a) -Action Apply
            Invoke-AkariConfirmApplyAction -Action confirm
            $batch = ConvertTo-AkariBatchResult -Acao aplicar -Item @(Get-TestItem simulado)
            $batch.RequerReinicio = 1
            Complete-TestJob -Job (Get-TestJob apply) -Output @($batch)
            $UI.ContainsKey('DlgRebootBanner_Root') | Should -BeFalse
            $UI.DlgResult_Title.Text | Should -Be 'dlg.resultado.simulado.titulo'
        }

        It 'a failed job shows an aborted result with the error' {
            Invoke-AkariApplyFlow -Items @(Get-TestTweak a) -Action Apply
            Invoke-AkariConfirmApplyAction -Action confirm
            Complete-TestJob -Job (Get-TestJob apply) -Status Failed -ErrorText 'runspace quebrado'
            $UI.DlgResult_Title.Text | Should -Be 'dlg.resultado.erro.titulo'
            @($UI.DlgResult_Extra.ItemsSource) -join ',' | Should -Be 'dlg.resultado.motivo|runspace quebrado'
        }

        It 'shows erro.ocupado when the pool refuses the exclusive job' {
            Mock Invoke-AkariAsync { throw 'AkariBusy' }
            Invoke-AkariApplyFlow -Items @(Get-TestTweak a) -Action Apply
            Invoke-AkariConfirmApplyAction -Action confirm
            $UI.DlgMessage_Title.Text | Should -Be 'dlg.ocupado.titulo'
        }
    }

    Context 'Invoke-AkariAppsFlow' {
        It 'installs without asking' {
            Invoke-AkariAppsFlow -Apps @([pscustomobject]@{ id = 'Mozilla.Firefox' }) -Action Install
            $job = Get-TestJob apps
            $job.Exclusive | Should -BeTrue
            $job.Arguments.Action | Should -Be 'Install'
            $UI.DlgProgress_Title.Text | Should -Be 'dlg.progresso.titulo.apps'
        }

        It 'asks before uninstalling' {
            Invoke-AkariAppsFlow -Apps @([pscustomobject]@{ id = 'a' }, [pscustomobject]@{ id = 'b' }) -Action Uninstall
            $script:StubJobs.Count | Should -Be 0
            $UI.DlgMessage_Title.Text | Should -Be 'apps.confirmar.desinstalar.titulo.n|2'
            Invoke-AkariMessageAction -Action confirm
            (Get-TestJob apps).Arguments.Action | Should -Be 'Uninstall'
            $UI.DlgProgress_Title.Text | Should -Be 'dlg.progresso.titulo.appsDesinstalar'
        }

        It 'the worker calls Invoke-AkariAppBatch and OnDone refreshes Apps' {
            Mock Invoke-AkariAppBatch { 'ok' }
            Invoke-AkariAppsFlow -Apps @([pscustomobject]@{ id = 'x' }) -Action Update
            Invoke-TestWorker -Job (Get-TestJob apps) | Should -Be 'ok'
            Should -Invoke Invoke-AkariAppBatch -Times 1 -Exactly -ParameterFilter { @($App).Count -eq 1 -and $Action -eq 'Update' -and $Job.Name -eq 'apps' }
            Complete-TestJob -Job (Get-TestJob apps) -Output @(ConvertTo-AkariBatchResult -Acao apps-atualizar -Item @(Get-TestItem ok))
            Should -Invoke Invoke-AkariPageRefresh -Times 1 -ParameterFilter { ($Name -join ',') -eq 'Apps' }
        }
    }

    Context 'Invoke-AkariScriptFlow' {
        It 'confirms with the note, runs and shows the restart strip' {
            $s = [pscustomobject]@{ arquivo = 'scripts/limpeza.bat'; risco = 'alto'; reiniciar = $true; reversivel = $false; nota = 'script.x.nota' }
            Invoke-AkariScriptFlow -Script $s
            $UI.DlgMessage_Title.Text | Should -Be 'scripts.confirmar.titulo|limpeza.bat'
            $UI.DlgMessage_Text.Text | Should -Be 'scripts.confirmar.texto|script.x.nota scripts.confirmar.naoReversivel'
            $UI.DlgMessage_Confirm.Style | Should -Be ([System.Windows.Application]::Current.Resources['Btn.Danger'])
            Invoke-AkariMessageAction -Action confirm
            $job = Get-TestJob script
            $job.Exclusive | Should -BeTrue
            $UI.DlgProgress_Title.Text | Should -Be 'dlg.progresso.titulo.script|limpeza.bat'
            $UI.DlgProgress_Cancel.Visibility | Should -Be 'Collapsed'
            Mock Invoke-AkariScript { [pscustomobject]@{ Status = 'ok'; RequerReinicio = $true } }
            $item = Invoke-TestWorker -Job $job
            Should -Invoke Invoke-AkariScript -Times 1 -Exactly -ParameterFilter { $Script.arquivo -eq 'scripts/limpeza.bat' -and $Job.Name -eq 'script' }
            Complete-TestJob -Job $job -Output @($item)
            $UI.DlgRebootBanner_Text.Text | Should -Be 'banner.reinicio.texto.um|1'
        }
    }

    Context 'Invoke-AkariNvidiaImportFlow' {
        It 'warns about open games first' {
            Mock Get-AkariRunningGame { 'Valorant', 'CS2' }
            Invoke-AkariNvidiaImportFlow -Path 'C:\perfil.nip'
            $UI.DlgMessage_Text.Text | Should -Be 'gpu.jogoAberto.texto|Valorant, CS2'
            $script:StubJobs.Count | Should -Be 0
            Invoke-AkariMessageAction -Action confirm
            (Get-TestJob gpu).Arguments.Path | Should -Be 'C:\perfil.nip'
        }

        It 'downloads the Profile Inspector when missing and then imports' {
            $script:InspectorReady = $false
            Mock Get-AkariProfileInspector { [pscustomobject]@{ Disponivel = $script:InspectorReady; Versao = [version]'2.4.0'; Silencioso = $true; Fixado = '3.0.2.3' } }
            Invoke-AkariNvidiaImportFlow -Perfil ([pscustomobject]@{ id = 'competitivo'; arquivo = 'nvidia/competitivo.nip' })
            $UI.DlgMessage_Text.Text | Should -Be 'gpu.inspector.ausente.texto|3.0.2.3'
            Invoke-AkariMessageAction -Action confirm
            $download = Get-TestJob gpu-inspector
            $download.Exclusive | Should -BeTrue
            $UI.DlgProgress_Title.Text | Should -Be 'dlg.progresso.titulo.inspector'
            $script:InspectorReady = $true
            Complete-TestJob -Job $download -Output @([pscustomobject]@{ Ok = $true; Caminho = 'x'; Erro = $null })
            $import = Get-TestJob gpu
            $import.Arguments.Arquivo | Should -Be 'nvidia/competitivo.nip'
            $import.Arguments.PerfilId | Should -Be 'competitivo'
        }

        It 'shows the download error' {
            Mock Get-AkariProfileInspector { [pscustomobject]@{ Disponivel = $false; Fixado = '3.0.2.3' } }
            Invoke-AkariNvidiaImportFlow -Path 'C:\a.nip'
            Invoke-AkariMessageAction -Action confirm
            Complete-TestJob -Job (Get-TestJob gpu-inspector) -Output @([pscustomobject]@{ Ok = $false; Erro = 'hash' })
            $UI.DlgResult_Title.Text | Should -Be 'dlg.resultado.erro.titulo'
            @($UI.DlgResult_Extra.ItemsSource) -join ',' | Should -Be 'dlg.resultado.motivo|hash'
        }

        It 'explains the Inspector 3.x window before importing' {
            Mock Get-AkariProfileInspector { [pscustomobject]@{ Disponivel = $true; Versao = [version]'3.0.1.7'; Silencioso = $false; Fixado = '3.0.2.3' } }
            Invoke-AkariNvidiaImportFlow -Path 'C:\a.nip'
            $UI.DlgMessage_Title.Text | Should -Be 'gpu.inspector.janela.titulo'
            $UI.DlgMessage_Text.Text | Should -Be 'gpu.inspector.janela.texto|3.0.1.7'
            Invoke-AkariMessageAction -Action confirm
            Get-TestJob gpu | Should -Not -BeNullOrEmpty
        }

        It 'the worker resolves the pack file and saves the active profile on success' {
            Mock Import-AkariNvidiaProfile { [pscustomobject]@{ Status = 'ok'; RequerReinicio = $true; PerfilAtivo = [pscustomobject]@{ Id = $PerfilId; Data = '2026-12-16T10:00:00-03:00' } } }
            Invoke-AkariNvidiaImportFlow -Perfil ([pscustomobject]@{ id = 'competitivo'; arquivo = 'nvidia/competitivo.nip' })
            $job = Get-TestJob gpu
            $item = Invoke-TestWorker -Job $job
            Should -Invoke Import-AkariNvidiaProfile -Times 1 -Exactly -ParameterFilter { $Path -eq 'C:\assets\nvidia/competitivo.nip' -and $PerfilId -eq 'competitivo' -and $Job.Name -eq 'gpu' }
            Complete-TestJob -Job $job -Output @($item)
            $script:StubSettings['gpu.nvidiaPerfilAtivo'].Id | Should -Be 'competitivo'
            $UI.ContainsKey('DlgRebootBanner_Root') | Should -BeFalse -Because 'the GPU import never shows the restart strip'
            Should -Invoke Invoke-AkariPageRefresh -Times 1 -ParameterFilter { ($Name -join ',') -eq 'Gpu,Backup' }
        }

        It 'shows the version pinned by the tool.json object, and an honest text without it' {
            Mock Get-AkariProfileInspector { [pscustomobject]@{ Disponivel = $false; Versao = $null; Silencioso = $false
                    Fixado = [pscustomobject]@{ id = 'nvidiaProfileInspector'; versao = '3.0.2.3'; sha256 = 'x' } } }
            Invoke-AkariNvidiaImportFlow -Path 'C:\a.nip'
            $UI.DlgMessage_Text.Text | Should -Be 'gpu.inspector.ausente.texto|3.0.2.3'
            Invoke-AkariMessageAction -Action cancel
            Mock Get-AkariProfileInspector { [pscustomobject]@{ Disponivel = $false; Versao = $null; Silencioso = $false; Fixado = $null } }
            Invoke-AkariNvidiaImportFlow -Path 'C:\a.nip'
            $UI.DlgMessage_Text.Text | Should -Be 'gpu.inspector.ausente.textoSemVersao'
        }

        It 'saves the active profile before refreshing the Gpu page' {
            $script:TestOrder = New-Object System.Collections.Generic.List[string]
            Mock Set-AkariSetting { $script:TestOrder.Add('setting:' + $Name) }
            Mock Invoke-AkariPageRefresh { $script:TestOrder.Add('refresh:' + ($Name -join ',')) }
            Invoke-AkariNvidiaImportFlow -Perfil ([pscustomobject]@{ id = 'competitivo'; arquivo = 'nvidia/competitivo.nip' })
            Complete-TestJob -Job (Get-TestJob gpu) -Output @([pscustomobject]@{ Status = 'ok'; RequerReinicio = $false; PerfilAtivo = [pscustomobject]@{ Id = 'competitivo'; Data = '2026-12-16T10:00:00-03:00' } })
            ($script:TestOrder -join '>') | Should -Be 'setting:gpu.nvidiaPerfilAtivo>refresh:Gpu,Backup'
        }

        It 'a .nip of the PC saves Id arquivo with the file name and the date' {
            Invoke-AkariNvidiaImportFlow -Path 'D:\perfis\meu perfil.nip'
            $job = Get-TestJob gpu
            Complete-TestJob -Job $job -Output @([pscustomobject]@{ Status = 'ok'; RequerReinicio = $false; PerfilAtivo = $null })
            $saved = $script:StubSettings['gpu.nvidiaPerfilAtivo']
            $saved.Id | Should -Be 'arquivo'
            $saved.Nome | Should -Be 'meu perfil.nip'
            $parsed = [System.DateTimeOffset]::MinValue
            [System.DateTimeOffset]::TryParse([string]$saved.Data, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsed) | Should -BeTrue
            [string]$saved.Data | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}'
        }

        It 'a simulated .nip import saves nothing' {
            Invoke-AkariNvidiaImportFlow -Path 'D:\perfis\meu.nip'
            Complete-TestJob -Job (Get-TestJob gpu) -Output @([pscustomobject]@{ Status = 'simulado'; RequerReinicio = $false; PerfilAtivo = $null })
            $script:StubSettings.ContainsKey('gpu.nvidiaPerfilAtivo') | Should -BeFalse
        }

        It 'does not save the active profile when the import failed' {
            Invoke-AkariNvidiaImportFlow -Path 'C:\a.nip'
            Complete-TestJob -Job (Get-TestJob gpu) -Output @([pscustomobject]@{ Status = 'erro'; Erro = 'x'; PerfilAtivo = [pscustomobject]@{ Id = 'z' } })
            $script:StubSettings.ContainsKey('gpu.nvidiaPerfilAtivo') | Should -BeFalse
        }
    }

    Context 'Backup flows' {
        It 'creates a restore point with the manual description' {
            Invoke-AkariRestorePointFlow
            $job = Get-TestJob ponto
            $job.Exclusive | Should -BeTrue
            $job.Arguments.Descricao | Should -Be 'backup.ponto.descricao.manual'
            Mock New-AkariRestorePoint { [pscustomobject]@{ Ok = $true; Sequencia = 7; Descricao = $Description } }
            $r = Invoke-TestWorker -Job $job
            Should -Invoke New-AkariRestorePoint -Times 1 -Exactly -ParameterFilter { $Description -eq 'backup.ponto.descricao.manual' }
            Complete-TestJob -Job $job -Output @($r)
            $UI.DlgResult_Text.Text | Should -Be 'dlg.resultado.sucesso.ponto'
            Should -Invoke Invoke-AkariPageRefresh -Times 1 -ParameterFilter { ($Name -join ',') -eq 'Backup,Painel' }
        }

        It 'reports a restore point blocked by policy' {
            Invoke-AkariRestorePointFlow
            Complete-TestJob -Job (Get-TestJob ponto) -Output @([pscustomobject]@{ Ok = $false; BloqueadoPorPolitica = $true })
            $UI.DlgResult_Title.Text | Should -Be 'dlg.resultado.erro.titulo'
            @($UI.DlgResult_List.ItemsSource)[0]['Mensagem'] | Should -Be 'log.msg.ponto.politica'
        }

        It 'saves the manual registry backup (simulated in -DryRun)' {
            Invoke-AkariManualBackupFlow
            $job = Get-TestJob backup
            $job.Exclusive | Should -BeTrue
            Invoke-TestWorker -Job $job | Should -Be '2026-12-16_1000'
            Complete-TestJob -Job $job -Output @('2026-12-16_1000')
            $UI.DlgResult_Text.Text | Should -Be 'dlg.resultado.sucesso.backup'
            Invoke-AkariResultAction -Action close
            $script:StubRuntime = [pscustomobject]@{ DryRun = $true; NoElevate = $true; Admin = $false }
            Invoke-AkariManualBackupFlow
            Complete-TestJob -Job (Get-TestJob backup) -Output @()
            $UI.DlgResult_Title.Text | Should -Be 'dlg.resultado.simulado.titulo'
        }

        It 'restoring an NVIDIA profile (<Fim>) clears the active pack profile only when it worked' -ForEach @(
            @{ Fim = 'ok'; Vezes = 1 }
            @{ Fim = 'erro'; Vezes = 0 }
        ) {
            Mock Get-AkariBackupSession { [pscustomobject]@{ id = $Id; data = '2026-12-13T21:10:00-03:00'; tipo = 'gpu' } }
            Mock Set-AkariSetting {}
            Invoke-AkariBackupRestoreFlow -SessionId '2026-12-13_2110'
            $UI.DlgMessage_Text.Text | Should -BeLike 'backup.restaurar.sessao.textoGpu|*'
            Invoke-AkariMessageAction -Action confirm
            Complete-TestJob -Job (Get-TestJob restore) -Output @(ConvertTo-AkariBatchResult -Acao restaurar -Item @(Get-TestItem $Fim $false))
            Should -Invoke Set-AkariSetting -Times $Vezes -Exactly -ParameterFilter { $Name -eq 'gpu.nvidiaPerfilAtivo' -and $null -eq $Value }
        }

        It 'restores a session after confirming with its date' {
            Invoke-AkariBackupRestoreFlow -SessionId '2026-12-13_2110'
            $UI.DlgMessage_Text.Text | Should -BeLike 'backup.restaurar.sessao.texto|tempo.dataHora|dataCurta:*'
            $script:StubJobs.Count | Should -Be 0
            Invoke-AkariMessageAction -Action confirm
            $job = Get-TestJob restore
            $job.Arguments.Id | Should -Be '2026-12-13_2110'
            Mock Restore-AkariBackupSession { 'ok' }
            Invoke-TestWorker -Job $job | Should -Be 'ok'
            Should -Invoke Restore-AkariBackupSession -Times 1 -Exactly -ParameterFilter { $Id -eq '2026-12-13_2110' -and $Job.Name -eq 'restore' }
            Complete-TestJob -Job $job -Output @(ConvertTo-AkariBatchResult -Acao restaurar -Item @(Get-TestItem ok $true))
            $UI.DlgRebootBanner_Text.Text | Should -Be 'banner.reinicio.texto.um|1'
        }
    }

    Context 'Review fixes' {
        It 'a canceled batch reaches the Result as cancelado' {
            Invoke-AkariApplyFlow -Items @((Get-TestTweak a), (Get-TestTweak b)) -Action Apply
            Invoke-AkariConfirmApplyAction -Action confirm
            $batch = ConvertTo-AkariBatchResult -Acao aplicar -Item @(Get-TestItem ok) -Cancelado
            Complete-TestJob -Job (Get-TestJob apply) -Status Canceled -Output @($batch)
            $UI.DlgResult_Title.Text | Should -Be 'dlg.resultado.cancelado.titulo'
            $UI.DlgResult_Text.Text | Should -Be 'dlg.resultado.cancelado.texto|1,1'
        }

        It 'a canceled job without output is still cancelado' {
            Invoke-AkariAppsFlow -Apps @([pscustomobject]@{ id = 'x' }) -Action Install
            Complete-TestJob -Job (Get-TestJob apps) -Status Canceled -Output @()
            $UI.DlgResult_Title.Text | Should -Be 'dlg.resultado.cancelado.titulo'
        }

        It 'an empty manual backup outside -DryRun is an error' {
            Invoke-AkariManualBackupFlow
            Complete-TestJob -Job (Get-TestJob backup) -Output @()
            $UI.DlgResult_Title.Text | Should -Be 'dlg.resultado.erro.titulo'
            @($UI.DlgResult_List.ItemsSource)[0]['Mensagem'] | Should -Be 'dlg.resultado.backup.vazio'
        }

        It 'Undo never locks the restore point checkbox' {
            $script:StubSettings.pontoRestauracao = $false
            Invoke-AkariApplyFlow -Items @(Get-TestTweak b alto) -Action Undo -Source backup
            $UI.DlgConfirmApply_Ponto.IsEnabled | Should -BeTrue
            $UI.DlgConfirmApply_Ponto.IsChecked | Should -BeFalse
            Invoke-AkariConfirmApplyAction -Action confirm
            (Get-TestJob apply).Arguments.CreateRestorePoint | Should -BeFalse
        }

        It 'keeps the context of each pending dialog under its own flow key' {
            Invoke-AkariAppsFlow -Apps @([pscustomobject]@{ id = 'a' }) -Action Uninstall
            Invoke-AkariScriptFlow -Script ([pscustomobject]@{ arquivo = 'scripts/x.ps1'; risco = 'baixo'; reversivel = $true })
            $contexts = (Get-AkariShellState).FlowContexts
            $contexts['apps'].Action | Should -Be 'Uninstall'
            $contexts['script'].Title | Should -Be 'x.ps1'
            Invoke-AkariMessageAction -Action confirm
            (Get-TestJob apps).Arguments.Action | Should -Be 'Uninstall'
        }
    }

    Context 'Invoke-AkariUndoAllFlow' {
        It 'passes the visible tweaks to Get-AkariUndoAllCandidate (22.4)' {
            Mock Get-AkariManifest { [pscustomobject]@{ Tweaks = @((Get-TestTweak a), [pscustomobject]@{ id = 'oculto'; Visivel = $false }, (Get-TestTweak b)) } }
            Invoke-AkariUndoAllFlow
            $job = Get-TestJob undo-candidates
            $job.Exclusive | Should -BeTrue
            (@($job.Arguments.Tweaks) | ForEach-Object { $_.id }) -join ',' | Should -Be 'a,b'
            Mock Get-AkariUndoAllCandidate { @($Tweak) }
            Mock Get-AkariHistoryState { if ($TweakId -eq 'b') { 'aplicado' } }
            (@(Invoke-TestWorker -Job $job) | ForEach-Object { '{0}={1}' -f $_.Id, $_.Registrado }) -join ',' | Should -Be 'a=False,b=True'
            Should -Invoke Get-AkariUndoAllCandidate -Times 1 -Exactly -ParameterFilter { @($Tweak).Count -eq 2 -and $Job.Name -eq 'undo-candidates' }
        }

        It 'says there is nothing to undo' {
            Mock Get-AkariManifest { [pscustomobject]@{ Tweaks = @(Get-TestTweak a) } }
            Invoke-AkariUndoAllFlow
            Complete-TestJob -Job (Get-TestJob undo-candidates) -Output @()
            $UI.DlgMessage_Text.Text | Should -Be 'backup.desfazerTudo.nada'
        }

        It 'opens the undo confirmation with the candidates' {
            Mock Get-AkariManifest { [pscustomobject]@{ Tweaks = @((Get-TestTweak a), (Get-TestTweak b)) } }
            Invoke-AkariUndoAllFlow
            Complete-TestJob -Job (Get-TestJob undo-candidates) -Output @([pscustomobject]@{ Id = 'a'; Registrado = $true }, [pscustomobject]@{ Id = 'b'; Registrado = $true })
            (Get-AkariShellState).DialogCurrent | Should -Be 'ConfirmApply'
            $UI.DlgConfirmApply_Title.Text | Should -Be 'dlg.confirmar.titulo.desfazer.n|2'
            $UI.DlgConfirmApply_Subtitle.Text | Should -Be 'dlg.confirmar.subtitulo'
            Invoke-AkariConfirmApplyAction -Action confirm
            (Get-TestJob apply).Arguments.Origem | Should -Be 'backup'
        }

        It 'leaves unchecked what Akari has no record of applying, and says why' {
            Mock Get-AkariManifest { [pscustomobject]@{ Tweaks = @((Get-TestTweak a), (Get-TestTweak b)) } }
            Invoke-AkariUndoAllFlow
            Complete-TestJob -Job (Get-TestJob undo-candidates) -Output @([pscustomobject]@{ Id = 'a'; Registrado = $false }, [pscustomobject]@{ Id = 'b'; Registrado = $true })
            $UI.DlgConfirmApply_Subtitle.Text | Should -Be 'dlg.confirmar.subtitulo.semRegistro'
            @((Get-AkariShellState).DialogContext.Items | Where-Object { $_['Marcado'] } | ForEach-Object { $_['Id'] }) -join ',' | Should -Be 'b'
            Invoke-AkariConfirmApplyAction -Action confirm
            @((Get-TestJob apply).Arguments.Tweaks | ForEach-Object { $_.id }) -join ',' | Should -Be 'b'
        }
    }
}
