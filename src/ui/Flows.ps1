#Requires -Version 5.1
# Akari Optimizer v5 - src/ui/Flows.ps1 (owner: UI-Shell)
# The 8 flows that change the system (ARCHITECTURE 17, names from 22.3): busy check,
# confirmation, exclusive job, progress overlay, result, restart banner and page refresh.
# Pages, presets and Backup call these; nobody calls Engine/Backup/Winget/Nvidia directly.
# Callbacks never close over local variables (ARCHITECTURE 22.6): the data of the
# pending dialog lives in (Get-AkariShellState).FlowContexts[<flow key>] and the data of each running
# job in (Get-AkariShellState).FlowJobs[<job name>]; callbacks only call functions.

function Test-AkariFlowBusy {
    <#
    .SYNOPSIS
        $true (and shows erro.ocupado) when an exclusive job is running.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    if (-not (Test-AkariBusy)) { return $false }
    Show-AkariPriorityMessage -Title (Get-AkariText -Key 'dlg.ocupado.titulo') -Text (Get-AkariText -Key 'erro.ocupado') -Tag 'busy'
    return $true
}

function ConvertTo-AkariBatchResult {
    <#
    .SYNOPSIS
        Builds a BatchResult (ARCHITECTURE 9.2) from ItemResults, with the status rules of
        the contract (aborted, canceled, simulated, success, error, partial).
    .PARAMETER Item
        ItemResult objects (may be empty).
    .PARAMETER Acao
        Batch action (aplicar, script, gpu-importar, ponto, backup...).
    .PARAMETER Cancelado
        The batch was canceled.
    .PARAMETER Abortado
        The batch stopped before changing anything.
    .PARAMETER MotivoAborto
        Reason shown in the Result dialog.
    .OUTPUTS
        PSCustomObject (BatchResult).
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]]$Item = @(),

        [Parameter(Mandatory)]
        [string]$Acao,

        [switch]$Cancelado,

        [switch]$Abortado,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$MotivoAborto
    )
    $items = @($Item | Where-Object { $null -ne $_ })
    $count = @{ ok = 0; pulado = 0; erro = 0; simulado = 0 }
    $reboot = 0
    foreach ($i in $items) {
        $s = [string](Get-AkariObjectValue -InputObject $i -Name 'Status' -Default 'erro')
        if (-not $count.ContainsKey($s)) { $s = 'erro' }
        $count[$s]++
        if ($s -eq 'ok' -and [bool](Get-AkariObjectValue -InputObject $i -Name 'RequerReinicio' -Default $false)) { $reboot++ }
    }
    $total = $items.Count
    if ($Abortado) { $status = 'erro' }
    elseif ($Cancelado) { $status = 'cancelado' }
    elseif ($count.simulado -gt 0 -and ($count.simulado + $count.pulado) -eq $total) { $status = 'simulado' }
    elseif ($count.erro -eq 0) { $status = 'sucesso' }
    elseif (($count.ok + $count.pulado) -eq 0) { $status = 'erro' }
    else { $status = 'parcial' }
    $reason = $null
    if ($MotivoAborto) { $reason = $MotivoAborto }
    return [pscustomobject]@{
        Acao             = $Acao
        Preset           = $null
        Origem           = $null
        Total            = $total
        Ok               = $count.ok
        Pulado           = $count.pulado
        Erro             = $count.erro
        Simulado         = $count.simulado
        RequerReinicio   = $reboot
        Cancelado        = [bool]$Cancelado
        Abortado         = [bool]$Abortado
        MotivoAborto     = $reason
        Status           = $status
        Itens            = $items
        SessaoBackup     = $null
        PontoRestauracao = $null
        HistoricoId      = $null
    }
}

function ConvertFrom-AkariRestorePointResult {
    <#
    .SYNOPSIS
        ItemResult of a manual restore point from the New-AkariRestorePoint result.
    .PARAMETER InputObject
        { Ok; Sequencia; Descricao; JaExistiam; BloqueadoPorPolitica; Erro; Simulado }.
    .PARAMETER Descricao
        Description used when the result has none.
    .OUTPUTS
        PSCustomObject (ItemResult).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$InputObject,

        [Parameter(Mandatory)]
        [string]$Descricao
    )
    $name = [string](Get-AkariObjectValue -InputObject $InputObject -Name 'Descricao' -Default $Descricao)
    if (-not $name) { $name = $Descricao }
    $status = 'erro'
    $err = $null
    if ([bool](Get-AkariObjectValue -InputObject $InputObject -Name 'Simulado' -Default $false)) { $status = 'simulado' }
    elseif ([bool](Get-AkariObjectValue -InputObject $InputObject -Name 'Ok' -Default $false)) { $status = 'ok' }
    elseif ([bool](Get-AkariObjectValue -InputObject $InputObject -Name 'BloqueadoPorPolitica' -Default $false)) { $err = Get-AkariText -Key 'log.msg.ponto.politica' }
    elseif ([bool](Get-AkariObjectValue -InputObject $InputObject -Name 'JaExistiam' -Default $false)) { $err = Get-AkariText -Key 'log.msg.ponto.existente' }
    else { $err = Get-AkariText -Key 'log.msg.ponto.falhou' -Arguments @([string](Get-AkariObjectValue -InputObject $InputObject -Name 'Erro' -Default '')) }
    return [pscustomobject]@{
        Id = 'ponto'; Nome = $name; Prefixo = $null; Acao = 'ponto'; Status = $status; RequerReinicio = $false
        Mensagens = @(); Erro = $err; Opcao = $null; DuracaoMs = 0
    }
}

function Receive-AkariFlowProgress {
    <#
    .SYNOPSIS
        OnProgress of the batch jobs: maps { Etapa; Indice; Total; Nome } to the overlay.
    .PARAMETER Data
        Progress message (ARCHITECTURE 9.2).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Data
    )
    $step = [string](Get-AkariObjectValue -InputObject $Data -Name 'Etapa' -Default '')
    $index = [int](Get-AkariObjectValue -InputObject $Data -Name 'Indice' -Default 0)
    $total = [int](Get-AkariObjectValue -InputObject $Data -Name 'Total' -Default 0)
    $name = [string](Get-AkariObjectValue -InputObject $Data -Name 'Nome' -Default '')
    switch ($step) {
        'ponto' { Write-AkariProgress -Indeterminate -ItemText (Get-AkariText -Key 'dlg.progresso.etapa.ponto') }
        'backup' { Write-AkariProgress -Indeterminate -ItemText (Get-AkariText -Key 'dlg.progresso.etapa.backup') }
        'item' {
            Write-AkariProgress -Value ([math]::Max(0, $index - 1)) -Maximum $total -ItemText (Get-AkariText -Key 'dlg.progresso.item' -Arguments @($index, $total, $name))
        }
        'itemFeito' { Write-AkariProgress -Value $index -Maximum $total }
        'fim' { Write-AkariProgress -Value $total -Maximum $total }
    }
}

function Complete-AkariFlow {
    <#
    .SYNOPSIS
        Shared OnDone of the flows: builds the BatchResult, shows Result, the restart
        banner (pending restarts add up) and refreshes the pages.
    .PARAMETER Result
        Async result { Status; Output; Error }.
    .PARAMETER Acao
        Batch action for synthetic results.
    .PARAMETER Kind
        batch (Output = BatchResult), item (ItemResult), ponto (New-AkariRestorePoint),
        backup (session id) or ids (no Result: returns the output).
    .PARAMETER Refresh
        Pages passed to Invoke-AkariPageRefresh.
    .PARAMETER NoReboot
        Never shows the restart banner (GPU import).
    .PARAMETER Descricao
        Restore point description (Kind ponto).
    .OUTPUTS
        The BatchResult shown.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result,

        [Parameter(Mandatory)]
        [string]$Acao,

        [ValidateSet('batch', 'item', 'ponto', 'backup')]
        [string]$Kind = 'batch',

        [string[]]$Refresh = @(),

        [switch]$NoReboot,

        [string]$Descricao = ''
    )
    $status = [string](Get-AkariObjectValue -InputObject $Result -Name 'Status' -Default 'Failed')
    $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
    $last = $null
    if ($output.Count -gt 0) { $last = $output[$output.Count - 1] }

    $batch = $null
    if ($status -eq 'Failed') {
        $batch = ConvertTo-AkariBatchResult -Acao $Acao -Abortado -MotivoAborto ([string](Get-AkariObjectValue -InputObject $Result -Name 'Error' -Default ''))
    } elseif ($null -eq $last) {
        if ($status -eq 'Canceled') { $batch = ConvertTo-AkariBatchResult -Acao $Acao -Cancelado }
        elseif ($Kind -eq 'backup') { $batch = ConvertTo-AkariBatchResult -Acao $Acao -Item @(ConvertTo-AkariBackupItem -SessionId $null) }
        else { $batch = ConvertTo-AkariBatchResult -Acao $Acao -Abortado }
    } else {
        switch ($Kind) {
            'batch' {
                if ($null -ne (Get-AkariObjectValue -InputObject $last -Name 'Total') -and $null -ne (Get-AkariObjectValue -InputObject $last -Name 'Status')) { $batch = $last }
                else { $batch = ConvertTo-AkariBatchResult -Acao $Acao -Abortado }
            }
            'item' { $batch = ConvertTo-AkariBatchResult -Acao $Acao -Item @($last) -Cancelado:($status -eq 'Canceled') }
            'ponto' { $batch = ConvertTo-AkariBatchResult -Acao $Acao -Item @(ConvertFrom-AkariRestorePointResult -InputObject $last -Descricao $Descricao) }
            'backup' { $batch = ConvertTo-AkariBatchResult -Acao $Acao -Item @(ConvertTo-AkariBackupItem -SessionId ([string]$last)) }
        }
    }

    Close-AkariProgress
    Show-AkariResult -Result $batch
    $reboot = [int](Get-AkariObjectValue -InputObject $batch -Name 'RequerReinicio' -Default 0)
    if (-not $NoReboot -and $reboot -gt 0 -and [string](Get-AkariObjectValue -InputObject $batch -Name 'Status') -ne 'simulado') {
        $state = Get-AkariShellState
        $state.RebootPending = [int]$state.RebootPending + $reboot
        Show-AkariRebootBanner -Count $state.RebootPending
    }
    if ($Refresh.Count -gt 0) { Invoke-AkariPageRefresh -Name $Refresh }
    return $batch
}

function ConvertTo-AkariBackupItem {
    <#
    .SYNOPSIS
        ItemResult of the manual registry backup from the session id it returned.
    .PARAMETER SessionId
        Session id, or empty when nothing was written (dry run or nothing to save).
    .OUTPUTS
        PSCustomObject (ItemResult).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$SessionId
    )
    $status = 'ok'
    $err = $null
    if (-not $SessionId) {
        # Outside -DryRun an empty answer means nothing was saved: an error, never a success
        $status = 'erro'
        $err = Get-AkariText -Key 'dlg.resultado.backup.vazio'
        if ([bool](Get-AkariObjectValue -InputObject (Get-AkariRuntime) -Name 'DryRun' -Default $false)) { $status = 'simulado'; $err = $null }
    }
    return [pscustomobject]@{
        Id = $SessionId; Nome = (Get-AkariText -Key 'backup.entrada.manual'); Prefixo = 'reg'; Acao = 'backup'; Status = $status
        RequerReinicio = $false; Mensagens = @(); Erro = $err; Opcao = $null; DuracaoMs = 0
    }
}

function Start-AkariFlowJob {
    <#
    .SYNOPSIS
        Starts the exclusive job of a flow and opens the progress overlay. A busy pool
        (AkariBusy) shows erro.ocupado.
    .DESCRIPTION
        -Completion is kept in (Get-AkariShellState).FlowJobs[<Name>] and read back by
        Complete-AkariFlowJob when the job ends (no closures, 22.6).
    .PARAMETER Name
        Job name.
    .PARAMETER ScriptBlock
        Worker body: param($Job, $Arguments).
    .PARAMETER Arguments
        Pure data for the worker.
    .PARAMETER Title
        Progress title.
    .PARAMETER Cancelable
        Cooperative cancel button (Stop-AkariAsync).
    .PARAMETER Completion
        @{ Handler = flow|nvidia|inspector|undo; Acao; Kind; Refresh; NoReboot; Descricao; Context }.
    .OUTPUTS
        The job handle, or $null when it could not start.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [scriptblock]$ScriptBlock,

        [hashtable]$Arguments = @{},

        [Parameter(Mandatory)]
        [string]$Title,

        [switch]$Cancelable,

        [Parameter(Mandatory)]
        [hashtable]$Completion
    )
    if (-not $PSCmdlet.ShouldProcess($Name, 'Start exclusive job')) { return $null }
    $state = Get-AkariShellState
    $state.FlowJobs[$Name] = $Completion
    try {
        $handle = Invoke-AkariAsync -Name $Name -Exclusive -Arguments $Arguments -ScriptBlock $ScriptBlock `
            -OnProgress { param($Data) Receive-AkariFlowProgress -Data $Data } -OnDone { param($Result) Complete-AkariFlowJob -Result $Result }
    } catch {
        $state.FlowJobs.Remove($Name)
        if ($_.Exception.Message -match 'AkariBusy' -or $_.FullyQualifiedErrorId -match 'AkariBusy') {
            Show-AkariPriorityMessage -Title (Get-AkariText -Key 'dlg.ocupado.titulo') -Text (Get-AkariText -Key 'erro.ocupado') -Tag 'busy'
        } else {
            Show-AkariUnexpectedError -Exception $_.Exception
        }
        return $null
    }
    $state.FlowHandle = $handle
    if ($Cancelable) {
        Show-AkariProgress -Title $Title -Cancelable -OnCancel {
            $h = (Get-AkariShellState).FlowHandle
            if ($null -ne $h) { Stop-AkariAsync -Handle $h }
        }
    } else {
        Show-AkariProgress -Title $Title
    }
    return $handle
}

function Complete-AkariFlowJob {
    <#
    .SYNOPSIS
        OnDone of every flow job: dispatches to the completion saved by Start-AkariFlowJob.
    .PARAMETER Result
        Async result { Id; Name; Status; Output; Error; DurationMs }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    $state = Get-AkariShellState
    $name = [string](Get-AkariObjectValue -InputObject $Result -Name 'Name' -Default '')
    $ctx = $null
    if ($state.FlowJobs.ContainsKey($name)) {
        $ctx = $state.FlowJobs[$name]
        $state.FlowJobs.Remove($name)
    }
    $state.FlowHandle = $null
    if ($null -eq $ctx) { $ctx = @{ Handler = 'flow'; Acao = $name; Kind = 'batch' } }
    switch ([string]$ctx.Handler) {
        'nvidia' {
            $importContext = @{}
            if ($ctx.ContainsKey('Context') -and $ctx.Context -is [hashtable]) { $importContext = $ctx.Context }
            Complete-AkariNvidiaImport -Result $Result -Context $importContext
        }
        'inspector' { Complete-AkariInspectorDownload -Result $Result -Context $ctx.Context }
        'undo' { Complete-AkariUndoAllCandidate -Result $Result }
        default {
            $refresh = @()
            if ($ctx.ContainsKey('Refresh') -and $null -ne $ctx.Refresh) { $refresh = @($ctx.Refresh) }
            $kind = 'batch'
            if ($ctx.ContainsKey('Kind') -and $ctx.Kind) { $kind = [string]$ctx.Kind }
            $description = ''
            if ($ctx.ContainsKey('Descricao') -and $ctx.Descricao) { $description = [string]$ctx.Descricao }
            $noReboot = $ctx.ContainsKey('NoReboot') -and [bool]$ctx.NoReboot
            # The profile that was active is not the one in the driver any more (before the Gpu page refresh)
            if ($ctx.ContainsKey('Gpu') -and $ctx.Gpu) {
                $last = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @()) | Select-Object -Last 1
                if ([string](Get-AkariObjectValue -InputObject $last -Name 'Status') -eq 'sucesso') { Set-AkariSetting -Name 'gpu.nvidiaPerfilAtivo' -Value $null }
            }
            [void](Complete-AkariFlow -Result $Result -Acao ([string]$ctx.Acao) -Kind $kind -Refresh $refresh -NoReboot:$noReboot -Descricao $description)
        }
    }
}

# ---------------------------------------------------------------- Apply / Undo

function Invoke-AkariApplyFlow {
    <#
    .SYNOPSIS
        Apply or undo tweaks: ConfirmApply -> progress -> Invoke-AkariTweakBatch -> Result
        -> restart banner -> refresh (Tweaks, Painel, Backup, Gpu).
    .PARAMETER Items
        Manifest tweaks.
    .PARAMETER Action
        Apply or Undo.
    .PARAMETER Preset
        seguro, gamer or extremo.
    .PARAMETER Source
        painel, tweaks, backup, gpu or diagnostico (history origin).
    .PARAMETER Opcoes
        Tweak id -> option id.
    .PARAMETER Unchecked
        Ids that start unchecked in ConfirmApply (see Show-AkariConfirmApply).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Items,

        [Parameter(Mandatory)]
        [ValidateSet('Apply', 'Undo')]
        [string]$Action,

        [ValidateSet('seguro', 'gamer', 'extremo')]
        [string]$Preset,

        [ValidateSet('painel', 'tweaks', 'backup', 'gpu', 'diagnostico')]
        [string]$Source,

        [hashtable]$Opcoes,

        [string[]]$Unchecked = @()
    )
    $list = @($Items | Where-Object { $null -ne $_ })
    if ($list.Count -eq 0) { return }
    if (Test-AkariFlowBusy) { return }
    (Get-AkariShellState).FlowContexts['apply'] = @{ Action = $Action; Preset = $Preset; Source = $Source; Opcoes = $Opcoes }
    $onConfirm = {
        param($Items, $CreateRestorePoint)
        Invoke-AkariApplyJob -Context (Get-AkariShellState).FlowContexts['apply'] -Items $Items -CreateRestorePoint ([bool]$CreateRestorePoint)
    }
    if ($Preset) { Show-AkariConfirmApply -Items $list -Action $Action -Preset $Preset -OnConfirm $onConfirm }
    else { Show-AkariConfirmApply -Items $list -Action $Action -Unchecked $Unchecked -OnConfirm $onConfirm }
}

function Invoke-AkariApplyJob {
    <#
    .SYNOPSIS
        Second half of the apply flow (after ConfirmApply): the exclusive 'apply' job.
    .DESCRIPTION
        Apply with the extremo preset or a high-risk item requires a NEW restore point
        (22.5): -RequireNewRestorePoint is passed to Invoke-AkariTweakBatch.
    .PARAMETER Context
        @{ Action; Preset; Source; Opcoes }.
    .PARAMETER Items
        Checked tweaks.
    .PARAMETER CreateRestorePoint
        Checkbox of ConfirmApply.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$Context,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Items,

        [bool]$CreateRestorePoint
    )
    if ($Items.Count -eq 0) { return }
    if (Test-AkariFlowBusy) { return }
    $action = [string]$Context.Action
    $high = @($Items | Where-Object { [string](Get-AkariObjectValue -InputObject $_ -Name 'risco') -eq 'alto' }).Count -gt 0
    $requireNew = $action -eq 'Apply' -and ($Context.Preset -eq 'extremo' -or $high)
    if ($requireNew) { $CreateRestorePoint = $true }
    $arguments = @{
        Tweaks                 = $Items
        Action                 = $action
        Opcoes                 = $Context.Opcoes
        CreateRestorePoint     = $CreateRestorePoint
        RequireNewRestorePoint = $requireNew
        Preset                 = $Context.Preset
        Origem                 = $Context.Source
    }
    $acao = 'desfazer'
    $titleKey = 'dlg.progresso.titulo.desfazer'
    if ($action -eq 'Apply') { $acao = 'aplicar'; $titleKey = 'dlg.progresso.titulo.aplicar' }
    $completion = @{ Handler = 'flow'; Acao = $acao; Kind = 'batch'; Refresh = @('Tweaks', 'Painel', 'Backup', 'Gpu', 'Diagnostico') }
    [void](Start-AkariFlowJob -Name 'apply' -Title (Get-AkariText -Key $titleKey) -Cancelable -Arguments $arguments -Completion $completion -ScriptBlock {
            param($Job, $Arguments)
            $batch = @{ Tweak = $Arguments.Tweaks; Action = $Arguments.Action; Job = $Job }
            if ($Arguments.Opcoes) { $batch.Opcoes = $Arguments.Opcoes }
            if ($Arguments.CreateRestorePoint) { $batch.CreateRestorePoint = $true }
            if ($Arguments.RequireNewRestorePoint) { $batch.RequireNewRestorePoint = $true }
            if ($Arguments.Preset) { $batch.Preset = $Arguments.Preset }
            if ($Arguments.Origem) { $batch.Origem = $Arguments.Origem }
            Invoke-AkariTweakBatch @batch
        })
}

# ---------------------------------------------------------------- Apps

function Invoke-AkariAppsFlow {
    <#
    .SYNOPSIS
        Install, update or uninstall apps (Invoke-AkariAppBatch). Uninstall asks first.
    .PARAMETER Apps
        apps.json entries.
    .PARAMETER Action
        Install, Update or Uninstall.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Apps,

        [Parameter(Mandatory)]
        [ValidateSet('Install', 'Update', 'Uninstall')]
        [string]$Action
    )
    $list = @($Apps | Where-Object { $null -ne $_ })
    if ($list.Count -eq 0) { return }
    if (Test-AkariFlowBusy) { return }
    if ($Action -eq 'Uninstall') {
        (Get-AkariShellState).FlowContexts['apps'] = @{ Apps = $list; Action = $Action }
        Show-AkariMessage -Title (Get-AkariText -Key 'apps.confirmar.desinstalar.titulo' -Count $list.Count) `
            -Text (Get-AkariText -Key 'apps.confirmar.desinstalar.texto') -ConfirmText (Get-AkariText -Key 'apps.confirmar.desinstalar.botao') `
            -CancelText (Get-AkariText -Key 'comum.cancelar') -Danger -OnConfirm {
            $f = (Get-AkariShellState).FlowContexts['apps']
            Invoke-AkariAppsJob -Apps $f.Apps -Action $f.Action
        }
        return
    }
    Invoke-AkariAppsJob -Apps $list -Action $Action
}

function Invoke-AkariAppsJob {
    <#
    .SYNOPSIS
        Exclusive 'apps' job of the apps flow.
    .PARAMETER Apps
        apps.json entries.
    .PARAMETER Action
        Install, Update or Uninstall.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object[]]$Apps,

        [Parameter(Mandatory)]
        [ValidateSet('Install', 'Update', 'Uninstall')]
        [string]$Action
    )
    if (Test-AkariFlowBusy) { return }
    switch ($Action) {
        'Install' { $titleKey = 'dlg.progresso.titulo.apps'; $acao = 'apps-instalar' }
        'Update' { $titleKey = 'dlg.progresso.titulo.appsAtualizar'; $acao = 'apps-atualizar' }
        default { $titleKey = 'dlg.progresso.titulo.appsDesinstalar'; $acao = 'apps-desinstalar' }
    }
    $completion = @{ Handler = 'flow'; Acao = $acao; Kind = 'batch'; Refresh = @('Apps') }
    [void](Start-AkariFlowJob -Name 'apps' -Title (Get-AkariText -Key $titleKey) -Cancelable -Arguments @{ Apps = $Apps; Action = $Action } -Completion $completion -ScriptBlock {
            param($Job, $Arguments)
            Invoke-AkariAppBatch -App $Arguments.Apps -Action $Arguments.Action -Job $Job
        })
}

# ---------------------------------------------------------------- Script

function Get-AkariScriptTitle {
    <#
    .SYNOPSIS
        Display name of a scripts.json item: its nome key or the file name.
    .PARAMETER Script
        scripts.json item.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object]$Script
    )
    $key = [string](Get-AkariObjectValue -InputObject $Script -Name 'nome' -Default '')
    if ($key) { return (Get-AkariText -Key $key) }
    return (Split-Path -Leaf ([string](Get-AkariObjectValue -InputObject $Script -Name 'arquivo' -Default '')))
}

function Invoke-AkariScriptFlow {
    <#
    .SYNOPSIS
        Runs a script of the Scripts page: confirmation (note, reversible) -> progress
        -> Invoke-AkariScript -> Result -> restart banner when it needs one.
    .PARAMETER Script
        scripts.json item.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Script
    )
    if (Test-AkariFlowBusy) { return }
    $title = Get-AkariScriptTitle -Script $Script
    $parts = New-Object System.Collections.Generic.List[string]
    $noteKey = [string](Get-AkariObjectValue -InputObject $Script -Name 'nota' -Default '')
    if ($noteKey) { $parts.Add((Get-AkariText -Key $noteKey)) }
    if (-not [bool](Get-AkariObjectValue -InputObject $Script -Name 'reversivel' -Default $false)) { $parts.Add((Get-AkariText -Key 'scripts.confirmar.naoReversivel')) }
    $text = Get-AkariText -Key 'scripts.confirmar.texto' -Arguments @(($parts -join ' '))
    $danger = [string](Get-AkariObjectValue -InputObject $Script -Name 'risco' -Default '') -eq 'alto'
    (Get-AkariShellState).FlowContexts['script'] = @{ Script = $Script; Title = $title }
    Show-AkariMessage -Title (Get-AkariText -Key 'scripts.confirmar.titulo' -Arguments @($title)) -Text $text `
        -ConfirmText (Get-AkariText -Key 'scripts.confirmar.botao') -CancelText (Get-AkariText -Key 'comum.cancelar') -Danger:$danger -OnConfirm {
        $f = (Get-AkariShellState).FlowContexts['script']
        Invoke-AkariScriptJob -Script $f.Script -Title $f.Title
    }
}

function Invoke-AkariScriptJob {
    <#
    .SYNOPSIS
        Exclusive 'script' job of the script flow (indeterminate, not cancelable).
    .PARAMETER Script
        scripts.json item.
    .PARAMETER Title
        Display name.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Script,

        [Parameter(Mandatory)]
        [string]$Title
    )
    if (Test-AkariFlowBusy) { return }
    $completion = @{ Handler = 'flow'; Acao = 'script'; Kind = 'item'; Refresh = @('Scripts', 'Painel', 'Backup') }
    [void](Start-AkariFlowJob -Name 'script' -Title (Get-AkariText -Key 'dlg.progresso.titulo.script' -Arguments @($Title)) -Arguments @{ Script = $Script } -Completion $completion -ScriptBlock {
            param($Job, $Arguments)
            Invoke-AkariScript -Script $Arguments.Script -Job $Job
        })
}

# ---------------------------------------------------------------- NVIDIA

function Invoke-AkariNvidiaImportFlow {
    <#
    .SYNOPSIS
        Imports a .nip profile: open games warning -> Profile Inspector download if
        missing -> notice when the Inspector is not silent -> progress ->
        Import-AkariNvidiaProfile -> Result; success saves gpu.nvidiaPerfilAtivo (22.4).
        Refreshes Gpu and Backup; never shows the restart strip.
    .PARAMETER Perfil
        gpu.json nvidia profile.
    .PARAMETER Path
        A .nip file chosen on the PC.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Perfil')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Perfil')]
        [object]$Perfil,

        [Parameter(Mandatory, ParameterSetName = 'Path')]
        [string]$Path
    )
    if (Test-AkariFlowBusy) { return }
    $context = @{ Perfil = $null; Path = $null }
    if ($PSCmdlet.ParameterSetName -eq 'Perfil') { $context.Perfil = $Perfil } else { $context.Path = $Path }
    (Get-AkariShellState).FlowContexts['nvidia'] = $context
    $games = @(Get-AkariRunningGame | Where-Object { $_ })
    if ($games.Count -gt 0) {
        Show-AkariMessage -Title (Get-AkariText -Key 'gpu.jogoAberto.titulo') -Text (Get-AkariText -Key 'gpu.jogoAberto.texto' -Arguments @(($games -join ', '))) `
            -ConfirmText (Get-AkariText -Key 'gpu.jogoAberto.botao') -CancelText (Get-AkariText -Key 'comum.cancelar') `
            -OnConfirm { Invoke-AkariNvidiaStep -Context (Get-AkariShellState).FlowContexts['nvidia'] -Stage 'Inspector' }
        return
    }
    Invoke-AkariNvidiaStep -Context $context -Stage 'Inspector'
}

function Invoke-AkariNvidiaStep {
    <#
    .SYNOPSIS
        Steps of the NVIDIA import flow after the open games check.
    .PARAMETER Context
        @{ Perfil; Path }.
    .PARAMETER Stage
        Inspector (download / window notice) or Import.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$Context,

        [Parameter(Mandatory)]
        [ValidateSet('Inspector', 'Import')]
        [string]$Stage
    )
    if (Test-AkariFlowBusy) { return }
    $state = Get-AkariShellState
    $state.FlowContexts['nvidia'] = $Context
    if ($Stage -eq 'Inspector') {
        $inspector = Get-AkariProfileInspector
        if (-not [bool](Get-AkariObjectValue -InputObject $inspector -Name 'Disponivel' -Default $false)) {
            $pinned = Get-AkariNvidiaPinnedVersion -Inspector $inspector
            if ($pinned) { $missingText = Get-AkariText -Key 'gpu.inspector.ausente.texto' -Arguments @($pinned) }
            else { $missingText = Get-AkariText -Key 'gpu.inspector.ausente.textoSemVersao' }
            Show-AkariMessage -Title (Get-AkariText -Key 'gpu.inspector.ausente.titulo') -Text $missingText `
                -ConfirmText (Get-AkariText -Key 'gpu.inspector.ausente.botao') -CancelText (Get-AkariText -Key 'comum.cancelar') `
                -OnConfirm { Invoke-AkariInspectorDownload -Context (Get-AkariShellState).FlowContexts['nvidia'] }
            return
        }
        if (-not [bool](Get-AkariObjectValue -InputObject $inspector -Name 'Silencioso' -Default $false)) {
            $version = [string](Get-AkariObjectValue -InputObject $inspector -Name 'Versao' -Default '')
            Show-AkariMessage -Title (Get-AkariText -Key 'gpu.inspector.janela.titulo') -Text (Get-AkariText -Key 'gpu.inspector.janela.texto' -Arguments @($version)) `
                -ConfirmText (Get-AkariText -Key 'comum.continuar') -CancelText (Get-AkariText -Key 'comum.cancelar') `
                -OnConfirm { Invoke-AkariNvidiaStep -Context (Get-AkariShellState).FlowContexts['nvidia'] -Stage 'Import' }
            return
        }
    }
    $arguments = @{ Path = $Context.Path; Arquivo = $null; PerfilId = $null }
    if ($null -ne $Context.Perfil) {
        $arguments.Arquivo = [string](Get-AkariObjectValue -InputObject $Context.Perfil -Name 'arquivo')
        $arguments.PerfilId = [string](Get-AkariObjectValue -InputObject $Context.Perfil -Name 'id')
    }
    $completion = @{ Handler = 'nvidia'; Context = @{ Path = [string]$Context.Path } }
    [void](Start-AkariFlowJob -Name 'gpu' -Title (Get-AkariText -Key 'dlg.progresso.titulo.gpu') -Arguments $arguments -Completion $completion -ScriptBlock {
            param($Job, $Arguments)
            $nip = $Arguments.Path
            if (-not $nip) { $nip = Resolve-AkariAssetPath -RelativePath $Arguments.Arquivo }
            $import = @{ Path = $nip; Job = $Job }
            if ($Arguments.PerfilId) { $import.PerfilId = $Arguments.PerfilId }
            Import-AkariNvidiaProfile @import
        })
}

function Get-AkariNvidiaPinnedVersion {
    <#
    .SYNOPSIS
        Version pinned by tool.json from Get-AkariProfileInspector (Fixado is the tool.json
        object; a plain version string is accepted too). Empty when it is not known.
    .PARAMETER Inspector
        Get-AkariProfileInspector result.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object]$Inspector
    )
    $pinned = Get-AkariObjectValue -InputObject $Inspector -Name 'Fixado'
    if ($null -eq $pinned) { return '' }
    if ($pinned -is [string]) { return $pinned }
    return [string](Get-AkariObjectValue -InputObject $pinned -Name 'versao' -Default '')
}

function Invoke-AkariInspectorDownload {
    <#
    .SYNOPSIS
        Exclusive job that downloads the pinned Profile Inspector; on success the flow
        goes back to the Inspector step.
    .PARAMETER Context
        @{ Perfil; Path } of the NVIDIA flow.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$Context
    )
    if (Test-AkariFlowBusy) { return }
    [void](Start-AkariFlowJob -Name 'gpu-inspector' -Title (Get-AkariText -Key 'dlg.progresso.titulo.inspector') -Completion @{ Handler = 'inspector'; Context = $Context } -ScriptBlock {
            param($Job, $Arguments)
            [void]$Arguments
            Install-AkariProfileInspector -Job $Job
        })
}

function Complete-AkariInspectorDownload {
    <#
    .SYNOPSIS
        OnDone of the Profile Inspector download: continue the import (after the job
        bookkeeping finishes) or show the error.
    .PARAMETER Result
        Async result whose Output is { Ok; Caminho; Erro }.
    .PARAMETER Context
        @{ Perfil; Path } of the NVIDIA flow.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result,

        [Parameter(Mandatory)]
        [hashtable]$Context
    )
    $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
    $install = $null
    if ($output.Count -gt 0) { $install = $output[$output.Count - 1] }
    $ok = [string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Completed' -and [bool](Get-AkariObjectValue -InputObject $install -Name 'Ok' -Default $false)
    Close-AkariProgress
    if (-not $ok) {
        $reason = [string](Get-AkariObjectValue -InputObject $install -Name 'Erro' -Default (Get-AkariObjectValue -InputObject $Result -Name 'Error' -Default ''))
        Show-AkariResult -Result (ConvertTo-AkariBatchResult -Acao 'gpu-importar' -Abortado -MotivoAborto $reason)
        return
    }
    (Get-AkariShellState).FlowContexts['nvidia'] = $Context
    Invoke-AkariUiLater -ScriptBlock { Invoke-AkariNvidiaStep -Context (Get-AkariShellState).FlowContexts['nvidia'] -Stage 'Inspector' }
}

function Complete-AkariNvidiaImport {
    <#
    .SYNOPSIS
        OnDone of the import job: Result, gpu.nvidiaPerfilAtivo on success (22.4), then the
        refresh of Gpu and Backup (after the setting, so the page shows the new profile).
    .DESCRIPTION
        A pack profile saves the PerfilAtivo returned by Import-AkariNvidiaProfile. A .nip of
        the PC (-Path) saves { Id = 'arquivo'; Nome = <file name>; Data = <now, ISO 8601> }, so
        no pack profile stays marked as active.
    .PARAMETER Result
        Async result whose Output is the ItemResult (with PerfilAtivo).
    .PARAMETER Context
        @{ Path } of the import (empty for a pack profile).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result,

        [hashtable]$Context = @{}
    )
    $batch = Complete-AkariFlow -Result $Result -Acao 'gpu-importar' -Kind item -NoReboot
    $item = @(Get-AkariObjectValue -InputObject $batch -Name 'Itens' -Default @()) | Select-Object -First 1
    if ($null -ne $item -and [string](Get-AkariObjectValue -InputObject $item -Name 'Status') -eq 'ok') {
        $path = ''
        if ($Context.ContainsKey('Path') -and $Context.Path) { $path = [string]$Context.Path }
        $active = $null
        if ($path) { $active = @{ Id = 'arquivo'; Nome = [System.IO.Path]::GetFileName($path); Data = (Get-Date).ToString('o') } }
        else { $active = Get-AkariObjectValue -InputObject $item -Name 'PerfilAtivo' }
        if ($null -ne $active) { Set-AkariSetting -Name 'gpu.nvidiaPerfilAtivo' -Value $active }
    }
    Invoke-AkariPageRefresh -Name @('Gpu', 'Backup')
}

# ---------------------------------------------------------------- Backup

function Invoke-AkariRestorePointFlow {
    <#
    .SYNOPSIS
        Creates a manual restore point (Painel, Backup): progress -> New-AkariRestorePoint
        -> Result of one item -> refresh Backup and Painel.
    #>
    [CmdletBinding()]
    param()
    if (Test-AkariFlowBusy) { return }
    $description = Get-AkariText -Key 'backup.ponto.descricao.manual'
    $completion = @{ Handler = 'flow'; Acao = 'ponto'; Kind = 'ponto'; Descricao = $description; Refresh = @('Backup', 'Painel') }
    [void](Start-AkariFlowJob -Name 'ponto' -Title (Get-AkariText -Key 'dlg.progresso.titulo.ponto') -Arguments @{ Descricao = $description } -Completion $completion -ScriptBlock {
            param($Job, $Arguments)
            [void]$Job
            New-AkariRestorePoint -Description $Arguments.Descricao
        })
}

function Invoke-AkariManualBackupFlow {
    <#
    .SYNOPSIS
        "So backup do registro": progress -> New-AkariManualRegistryBackup -> Result.
    #>
    [CmdletBinding()]
    param()
    if (Test-AkariFlowBusy) { return }
    $completion = @{ Handler = 'flow'; Acao = 'backup'; Kind = 'backup'; Refresh = @('Backup', 'Painel') }
    [void](Start-AkariFlowJob -Name 'backup' -Title (Get-AkariText -Key 'dlg.progresso.titulo.backup') -Completion $completion -ScriptBlock {
            param($Job, $Arguments)
            [void]$Arguments
            New-AkariManualRegistryBackup -Job $Job
        })
}

function Invoke-AkariBackupRestoreFlow {
    <#
    .SYNOPSIS
        Restores a backup session: confirmation -> progress -> Restore-AkariBackupSession
        -> Result -> restart banner -> refresh.
    .PARAMETER SessionId
        Session id (folder name).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$SessionId
    )
    if (Test-AkariFlowBusy) { return }
    $when = $SessionId
    $textKey = 'backup.restaurar.sessao.texto'
    try {
        $session = Get-AkariBackupSession -Id $SessionId
        if ([string](Get-AkariObjectValue -InputObject $session -Name 'tipo') -eq 'gpu') { $textKey = 'backup.restaurar.sessao.textoGpu' }
        $raw = Get-AkariObjectValue -InputObject $session -Name 'data'
        if ($raw) {
            $date = [datetime]::Parse([string]$raw, [System.Globalization.CultureInfo]::InvariantCulture)
            $when = Get-AkariText -Key 'tempo.dataHora' -Arguments @((Format-AkariDate -Date $date -Format dataCurta), (Format-AkariDate -Date $date -Format hora))
        }
    } catch {
        $when = $SessionId
    }
    (Get-AkariShellState).FlowContexts['restore'] = @{ SessionId = $SessionId; Gpu = ($textKey -like '*Gpu') }
    Show-AkariMessage -Title (Get-AkariText -Key 'backup.restaurar.sessao.titulo') -Text (Get-AkariText -Key $textKey -Arguments @($when)) `
        -ConfirmText (Get-AkariText -Key 'backup.restaurar.sessao.botao') -CancelText (Get-AkariText -Key 'comum.cancelar') `
        -OnConfirm { $restore = (Get-AkariShellState).FlowContexts['restore']; Invoke-AkariBackupRestoreJob -SessionId ([string]$restore.SessionId) -Gpu:([bool]$restore.Gpu) }
}

function Invoke-AkariBackupRestoreJob {
    <#
    .SYNOPSIS
        Exclusive 'restore' job of the backup restore flow.
    .PARAMETER SessionId
        Session id.
    .PARAMETER Gpu
        NVIDIA profile session: on success no pack profile stays marked as active.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$SessionId,

        [switch]$Gpu
    )
    if (Test-AkariFlowBusy) { return }
    $completion = @{ Handler = 'flow'; Acao = 'restaurar'; Kind = 'batch'; Gpu = [bool]$Gpu; Refresh = @('Tweaks', 'Painel', 'Backup', 'Gpu', 'Diagnostico') }
    [void](Start-AkariFlowJob -Name 'restore' -Title (Get-AkariText -Key 'dlg.progresso.titulo.restaurar') -Arguments @{ Id = $SessionId } -Completion $completion -ScriptBlock {
            param($Job, $Arguments)
            Restore-AkariBackupSession -Id $Arguments.Id -Job $Job
        })
}

function Invoke-AkariUndoAllFlow {
    <#
    .SYNOPSIS
        "Desfazer tudo": job Get-AkariUndoAllCandidate with the visible tweaks (22.4);
        nothing -> backup.desfazerTudo.nada; otherwise the apply flow with Undo. A candidate
        that the history does not show as applied by Akari starts unchecked: undoing it
        would put the Windows default over a choice of the user.
    #>
    [CmdletBinding()]
    param()
    if (Test-AkariFlowBusy) { return }
    $visible = @()
    try { $visible = @((Get-AkariManifest).Tweaks | Where-Object { [bool](Get-AkariObjectValue -InputObject $_ -Name 'Visivel' -Default $true) }) }
    catch { $visible = @() }
    if ($visible.Count -eq 0) {
        Show-AkariMessage -Title (Get-AkariText -Key 'backup.desfazerTudo') -Text (Get-AkariText -Key 'backup.desfazerTudo.nada')
        return
    }
    [void](Start-AkariFlowJob -Name 'undo-candidates' -Title (Get-AkariText -Key 'dlg.progresso.titulo.verificando') -Arguments @{ Tweaks = $visible } `
            -Completion @{ Handler = 'undo' } -ScriptBlock {
            param($Job, $Arguments)
            Get-AkariUndoAllCandidate -Tweak $Arguments.Tweaks -Job $Job |
                ForEach-Object { [pscustomobject]@{ Id = [string]$_.id; Registrado = (Get-AkariHistoryState -TweakId ([string]$_.id)) -eq 'aplicado' } }
        })
}

function Complete-AkariUndoAllCandidate {
    <#
    .SYNOPSIS
        OnDone of the undo-all candidates job: message when nothing is applied, else the
        apply flow (Undo, source backup) after the job bookkeeping finishes.
    .PARAMETER Result
        Async result whose Output is the candidates ({ Id; Registrado }).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    Close-AkariProgress
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -ne 'Completed') {
        Show-AkariResult -Result (ConvertTo-AkariBatchResult -Acao 'desfazer' -Abortado -MotivoAborto ([string](Get-AkariObjectValue -InputObject $Result -Name 'Error' -Default '')))
        return
    }
    $found = @(@(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @()) | Where-Object { $null -ne $_ })
    $tweaks = @(@(foreach ($c in $found) { Get-AkariTweak -Id ([string]$c.Id) }) | Where-Object { $null -ne $_ })
    if ($tweaks.Count -eq 0) {
        Show-AkariMessage -Title (Get-AkariText -Key 'backup.desfazerTudo') -Text (Get-AkariText -Key 'backup.desfazerTudo.nada')
        return
    }
    (Get-AkariShellState).FlowContexts['undo'] = @{ UndoItems = $tweaks; Unchecked = [string[]]@($found | Where-Object { -not $_.Registrado } | ForEach-Object { [string]$_.Id }) }
    Invoke-AkariUiLater -ScriptBlock {
        $undo = (Get-AkariShellState).FlowContexts['undo']
        Invoke-AkariApplyFlow -Items @($undo.UndoItems) -Action Undo -Source backup -Unchecked $undo.Unchecked
    }
}
