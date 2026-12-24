#Requires -Version 5.1
# Akari Optimizer v5 - src/ui/pages/Config.ps1 (owner: UI-Pages)
# Config page controller: theme (dark only, DECISIONS Q6), glass intensity (live through the
# Backdrop, saved when released), language (confirmation + Restart-AkariUi), the safety and
# update toggles of settings.json, the version row (Checar agora / Atualizar), About links
# and the Data card (data folder, logs, Profile Inspector - read only, nothing is downloaded).
# Contract: docs/ARCHITECTURE.md sections 5, 15, 18 and 22. Only defines functions.
# Only the UI thread writes settings.json (22.4): every change goes through Set-AkariSetting.

function Get-AkariConfigState {
    <#
    .SYNOPSIS
        Returns the Config page state hashtable (script scope), creating it on first use.
    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $var = Get-Variable -Name 'AkariConfig' -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $var -or $null -eq $var.Value) {
        $script:AkariConfig = @{
            Root            = $null
            Syncing         = $false
            Idiomas         = @()
            IdiomaPendente  = $null
            VidroPendente   = $null
            ApplyTimer      = $null
            SaveTimer       = $null
            Verificando     = $false
            Inspector       = $null
            InspectorLido   = $false
            InspectorJob    = $null
        }
    }
    return $script:AkariConfig
}

# ---------------------------------------------------------------- pure helpers

function ConvertTo-AkariConfigUpdateState {
    <#
    .SYNOPSIS
        State of the version row from a Test-AkariUpdate result.
    .PARAMETER Result
        { Disponivel; Atual; Nova; Erro } or $null (not checked in this session).
    .OUTPUTS
        Hashtable { Estado = naoVerificado|atual|nova|erro; Nova }
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [AllowNull()]
        [object]$Result
    )
    if ($null -eq $Result) { return @{ Estado = 'naoVerificado'; Nova = $null } }
    $erro = [string](Get-AkariObjectValue -InputObject $Result -Name 'Erro' -Default '')
    if ($erro) { return @{ Estado = 'erro'; Nova = $null } }
    $nova = [string](Get-AkariObjectValue -InputObject $Result -Name 'Nova' -Default '')
    if ([bool](Get-AkariObjectValue -InputObject $Result -Name 'Disponivel' -Default $false) -and $nova) {
        return @{ Estado = 'nova'; Nova = $nova }
    }
    return @{ Estado = 'atual'; Nova = $null }
}

function Get-AkariConfigVersionText {
    <#
    .SYNOPSIS
        Subtitle of the version row (config.versao.*).
    .PARAMETER Estado
        naoVerificado, verificando, atual, nova or erro.
    .PARAMETER Nova
        New version (Estado nova).
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('naoVerificado', 'verificando', 'atual', 'nova', 'erro')]
        [string]$Estado,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$Nova
    )
    switch ($Estado) {
        'verificando' { return (Get-AkariText -Key 'config.versao.verificando') }
        'atual' { return (Get-AkariText -Key 'config.versao.atual') }
        'nova' { return (Get-AkariText -Key 'config.versao.nova' -Arguments @($Nova)) }
        'erro' { return (Get-AkariText -Key 'config.versao.erro') }
    }
    return (Get-AkariText -Key 'config.versao.naoVerificado')
}

function ConvertTo-AkariConfigInspectorInfo {
    <#
    .SYNOPSIS
        Plain data of Get-AkariProfileInspector (Versao and Fixado as strings).
    .PARAMETER Inspector
        { Disponivel; Caminho; Versao; Silencioso; Fixado (tool.json object or version) } or $null.
    .OUTPUTS
        PSCustomObject { Disponivel; Versao; Fixado } or $null.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Inspector
    )
    if ($null -eq $Inspector) { return $null }
    $pinned = Get-AkariObjectValue -InputObject $Inspector -Name 'Fixado'
    $pinnedText = ''
    if ($pinned -is [string]) { $pinnedText = $pinned }
    elseif ($null -ne $pinned) { $pinnedText = [string](Get-AkariObjectValue -InputObject $pinned -Name 'versao' -Default '') }
    $version = Get-AkariObjectValue -InputObject $Inspector -Name 'Versao'
    $versionText = ''
    if ($null -ne $version) { $versionText = [string]$version }
    return [pscustomobject]@{
        Disponivel = [bool](Get-AkariObjectValue -InputObject $Inspector -Name 'Disponivel' -Default $false)
        Versao     = $versionText
        Fixado     = $pinnedText
    }
}

function Format-AkariConfigInspectorText {
    <#
    .SYNOPSIS
        Status of the Profile Inspector row: "<version> . baixado", "<pinned> . baixa na
        primeira importacao", "nao baixado" or "verificando".
    .PARAMETER Inspector
        ConvertTo-AkariConfigInspectorInfo result, or $null while it is being read.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object]$Inspector
    )
    if ($null -eq $Inspector) { return (Get-AkariText -Key 'config.dados.inspector.verificando') }
    $versao = [string](Get-AkariObjectValue -InputObject $Inspector -Name 'Versao' -Default '')
    $fixado = [string](Get-AkariObjectValue -InputObject $Inspector -Name 'Fixado' -Default '')
    if ([bool](Get-AkariObjectValue -InputObject $Inspector -Name 'Disponivel' -Default $false)) {
        if (-not $versao) { $versao = $fixado }
        if ($versao) { return (Get-AkariText -Key 'config.dados.inspector.baixado' -Arguments @($versao)) }
        return (Get-AkariText -Key 'config.dados.inspector.baixadoSemVersao')
    }
    if ($fixado) { return (Get-AkariText -Key 'config.dados.inspector.naoBaixado' -Arguments @($fixado)) }
    return (Get-AkariText -Key 'config.dados.inspector.ausente')
}

function Format-AkariConfigUrlText {
    <#
    .SYNOPSIS
        Address shown next to the links: without the scheme and the trailing slash.
    .PARAMETER Url
        https address.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Url
    )
    if (-not $Url) { return '' }
    return ($Url -replace '^[A-Za-z]+://', '').TrimEnd('/')
}

function Get-AkariConfigLanguageRow {
    <#
    .SYNOPSIS
        Rows { Codigo; Nome } of the language selector (languages with an i18n file).
    .OUTPUTS
        System.Object[] of BindableItem
    #>
    [CmdletBinding()]
    param()
    $list = @()
    try { $list = @(Get-AkariLanguage -ListAvailable) }
    catch { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($l in $list) {
        $codigo = [string](Get-AkariObjectValue -InputObject $l -Name 'Codigo' -Default '')
        if (@('pt-BR', 'en') -notcontains $codigo) { continue }
        $nome = [string](Get-AkariObjectValue -InputObject $l -Name 'Nome' -Default '')
        if (-not $nome) { $nome = Get-AkariText -Key ('idioma.' + $codigo) }
        $rows.Add((ConvertTo-AkariBindableItem -Property @{ Codigo = $codigo; Nome = $nome }))
    }
    return , $rows.ToArray()
}

function Get-AkariConfigCurrentLanguage {
    <#
    .SYNOPSIS
        Language of the interface now (I18n), falling back to settings.idioma.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $lang = ''
    try { $lang = [string](Get-AkariLanguage) } catch { Write-Verbose ('config idioma: ' + $_.Exception.Message) }
    if (-not $lang) { $lang = [string](Get-AkariSetting -Name 'idioma') }
    if (-not $lang) { $lang = 'pt-BR' }
    return $lang
}

# ---------------------------------------------------------------- sync (UI)

function Sync-AkariConfigGlassLabel {
    <#
    .SYNOPSIS
        "{0}%" next to the glass slider.
    #>
    [CmdletBinding()]
    param()
    $p = [int][Math]::Round([double]$UI.Config_Vidro.Value)
    $UI.Config_VidroValor.Text = Get-AkariText -Key 'config.vidro.valor' -Arguments @($p)
}

function Sync-AkariConfigLanguage {
    <#
    .SYNOPSIS
        Selects the current language in the selector (also after a cancelled change).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariConfigState
    $lang = Get-AkariConfigCurrentLanguage
    $was = $state.Syncing
    $state.Syncing = $true
    try {
        $target = $null
        foreach ($r in @($state.Idiomas)) { if ([string]$r['Codigo'] -eq $lang) { $target = $r } }
        $UI.Config_Idioma.SelectedItem = $target
    } finally {
        $state.Syncing = $was
    }
}

function Sync-AkariConfigUpdate {
    <#
    .SYNOPSIS
        Version row: "Versao x", the state text and the button (Checar agora / Atualizar).
        The last check result lives in the shell state (UpdateCheck), filled by the startup
        check or by Checar agora.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariConfigState
    $info = Get-AkariAppInfo
    $UI.Config_VersaoRotulo.Text = Get-AkariText -Key 'config.versao.rotulo' -Arguments @([string](Get-AkariObjectValue -InputObject $info -Name 'Versao' -Default ''))
    if ($state.Verificando) { $update = @{ Estado = 'verificando'; Nova = $null } }
    else { $update = ConvertTo-AkariConfigUpdateState -Result (Get-AkariObjectValue -InputObject (Get-AkariShellState) -Name 'UpdateCheck') }
    $UI.Config_VersaoTexto.Text = Get-AkariConfigVersionText -Estado $update.Estado -Nova $update.Nova
    if ($update.Estado -eq 'nova') {
        $UI.Config_ChecarIcone.Text = [string][char]0xE896
        $UI.Config_ChecarTexto.SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'config.versao.atualizar')
        $UI.Config_Checar.Tag = 'atualizar'
    } else {
        $UI.Config_ChecarIcone.Text = [string][char]0xE72C
        $UI.Config_ChecarTexto.SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'config.versao.checar')
        $UI.Config_Checar.Tag = 'checar'
    }
    $UI.Config_Checar.IsEnabled = -not $state.Verificando
}

function Sync-AkariConfigInspector {
    <#
    .SYNOPSIS
        Profile Inspector row text.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariConfigState
    $info = $null
    if ($state.InspectorLido) {
        $info = $state.Inspector
        if ($null -eq $info) { $info = [pscustomobject]@{ Disponivel = $false; Versao = ''; Fixado = '' } }
    }
    $UI.Config_InspectorTexto.Text = Format-AkariConfigInspectorText -Inspector $info
}

# ---------------------------------------------------------------- glass

function Receive-AkariConfigGlassChange {
    <#
    .SYNOPSIS
        Slider moved: updates the label, applies the intensity after 50 ms without changes
        and saves vidro after 500 ms (or when the thumb is released).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariConfigState
    Sync-AkariConfigGlassLabel
    if ($state.Syncing) { return }
    $state.VidroPendente = [int][Math]::Round([double]$UI.Config_Vidro.Value)
    foreach ($t in @($state.ApplyTimer, $state.SaveTimer)) {
        if ($null -ne $t) { $t.Stop(); $t.Start() }
    }
}

function Invoke-AkariConfigGlassApply {
    <#
    .SYNOPSIS
        Applies the pending intensity to the glass brushes and the window backdrop (live).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariConfigState
    if ($null -ne $state.ApplyTimer) { $state.ApplyTimer.Stop() }
    if ($null -eq $state.VidroPendente) { return }
    $window = Get-AkariObjectValue -InputObject (Get-AkariShellState) -Name 'Window'
    if ($null -ne $window) { Set-AkariGlassIntensity -Percent ([int]$state.VidroPendente) -Window $window }
    else { Set-AkariGlassIntensity -Percent ([int]$state.VidroPendente) }
}

function Save-AkariConfigGlass {
    <#
    .SYNOPSIS
        Applies the pending intensity now and writes vidro to settings.json when it changed.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $state = Get-AkariConfigState
    if ($null -ne $state.SaveTimer) { $state.SaveTimer.Stop() }
    if ($null -eq $state.VidroPendente) { return }
    if (-not $PSCmdlet.ShouldProcess('vidro', 'Save')) { return }
    Invoke-AkariConfigGlassApply
    $p = [int]$state.VidroPendente
    $state.VidroPendente = $null
    $saved = Get-AkariSetting -Name 'vidro'
    if ($null -eq $saved -or [int]$saved -ne $p) { Set-AkariSetting -Name 'vidro' -Value $p }
}

# ---------------------------------------------------------------- settings toggles

function Switch-AkariConfigToggle {
    <#
    .SYNOPSIS
        Click on a settings toggle: writes the boolean setting.
    .PARAMETER Name
        pontoRestauracao, backupRegistro, confirmarRiscoAlto or checarAtualizacoes.
    .PARAMETER Control
        The toggle (CheckBox).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('pontoRestauracao', 'backupRegistro', 'confirmarRiscoAlto', 'checarAtualizacoes')]
        [string]$Name,

        [Parameter(Mandatory)]
        [object]$Control
    )
    if ((Get-AkariConfigState).Syncing) { return }
    Set-AkariSetting -Name $Name -Value ([bool]$Control.IsChecked)
}

# ---------------------------------------------------------------- language

function Receive-AkariConfigLanguageChange {
    <#
    .SYNOPSIS
        Language picked: asks to reload the interface (dlg.idioma.*); cancel goes back.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariConfigState
    if ($state.Syncing) { return }
    $row = $UI.Config_Idioma.SelectedItem
    if ($null -eq $row) { return }
    $code = [string]$row['Codigo']
    if (-not $code -or $code -eq (Get-AkariConfigCurrentLanguage)) { return }
    $state.IdiomaPendente = $code
    Show-AkariMessage -Title (Get-AkariText -Key 'dlg.idioma.titulo') -Text (Get-AkariText -Key 'dlg.idioma.texto') `
        -ConfirmText (Get-AkariText -Key 'dlg.idioma.botao') `
        -OnConfirm { Invoke-AkariUiLater -ScriptBlock { Invoke-AkariConfigLanguageRestart } } `
        -OnCancel {
        (Get-AkariConfigState).IdiomaPendente = $null
        Sync-AkariConfigLanguage
    }
}

function Invoke-AkariConfigLanguageRestart {
    <#
    .SYNOPSIS
        Reloads the interface in the pending language and comes back to Config. When the
        shell refuses (an operation is running) the selector goes back to the current language.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariConfigState
    $lang = [string]$state.IdiomaPendente
    $state.IdiomaPendente = $null
    if (@('pt-BR', 'en') -notcontains $lang) { return }
    Restart-AkariUi -Language $lang
    if ((Get-AkariConfigCurrentLanguage) -eq $lang) { Invoke-AkariNavigation -Name 'Config' }
    elseif ($null -ne (Get-AkariConfigState).Root) { Sync-AkariConfigLanguage }
}

# ---------------------------------------------------------------- updates

function Invoke-AkariConfigUpdateCheck {
    <#
    .SYNOPSIS
        "Checar agora": Test-AkariUpdate in a job (the network stays off the UI thread).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariConfigState
    if ($state.Verificando) { return }
    $state.Verificando = $true
    Sync-AkariConfigUpdate
    try {
        [void](Invoke-AkariAsync -Name 'config-atualizacao' -ScriptBlock {
                param($Job, $Arguments)
                $null = $Job, $Arguments
                Test-AkariUpdate
            } -OnDone { param($Result) Complete-AkariConfigUpdateCheck -Result $Result })
    } catch {
        $state.Verificando = $false
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
        (Get-AkariShellState).UpdateCheck = [pscustomobject]@{ Disponivel = $false; Atual = $null; Nova = $null; Erro = $_.Exception.Message }
        Sync-AkariConfigUpdate
    }
}

function Complete-AkariConfigUpdateCheck {
    <#
    .SYNOPSIS
        OnDone of "Checar agora": keeps the result in the shell state and redraws the row.
    .PARAMETER Result
        Async result { Status; Output; Error }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    $state = Get-AkariConfigState
    $state.Verificando = $false
    $update = $null
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Completed') {
        $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
        if ($output.Count -gt 0) { $update = $output[$output.Count - 1] }
    }
    if ($null -eq $update) {
        $erro = [string](Get-AkariObjectValue -InputObject $Result -Name 'Error' -Default '')
        if (-not $erro) { $erro = 'no result' }
        $update = [pscustomobject]@{ Disponivel = $false; Atual = $null; Nova = $null; Erro = $erro }
    }
    (Get-AkariShellState).UpdateCheck = $update
    if ($null -ne $state.Root) { Sync-AkariConfigUpdate }
}

function Invoke-AkariConfigUpdateButton {
    <#
    .SYNOPSIS
        Version row button: checks now, or (new version found) asks to update.
    #>
    [CmdletBinding()]
    param()
    if ([string]$UI.Config_Checar.Tag -ne 'atualizar') { Invoke-AkariConfigUpdateCheck; return }
    $update = ConvertTo-AkariConfigUpdateState -Result (Get-AkariObjectValue -InputObject (Get-AkariShellState) -Name 'UpdateCheck')
    Show-AkariMessage -Title (Get-AkariText -Key 'config.atualizar.confirmar.titulo' -Arguments @($update.Nova)) `
        -Text (Get-AkariText -Key 'config.atualizar.confirmar.texto') `
        -ConfirmText (Get-AkariText -Key 'config.atualizar.confirmar.botao') -CancelText (Get-AkariText -Key 'comum.cancelar') `
        -OnConfirm { Invoke-AkariConfigUpdateRun }
}

function Invoke-AkariConfigUpdateRun {
    <#
    .SYNOPSIS
        Confirmed update: progress overlay, then Start-AkariUpdate on the UI thread (core
        contract) once the overlay is drawn.
    #>
    [CmdletBinding()]
    param()
    if (Test-AkariBusy) {
        Show-AkariMessage -Title (Get-AkariText -Key 'dlg.ocupado.titulo') -Text (Get-AkariText -Key 'erro.ocupado')
        return
    }
    Show-AkariProgress -Title (Get-AkariText -Key 'config.atualizar.progresso')
    Write-AkariProgress -Indeterminate
    Invoke-AkariUiLater -ScriptBlock { Complete-AkariConfigUpdateRun }
}

function Complete-AkariConfigUpdateRun {
    <#
    .SYNOPSIS
        Runs Start-AkariUpdate: FecharApp closes the window (the updater reopens the app);
        -DryRun and errors show a toast.
    #>
    [CmdletBinding()]
    param()
    $r = $null
    try {
        $r = Start-AkariUpdate
    } catch {
        $r = [pscustomobject]@{ Ok = $false; FecharApp = $false; Erro = $_.Exception.Message; Simulado = $false }
    } finally {
        Close-AkariProgress
    }
    if ([bool](Get-AkariObjectValue -InputObject $r -Name 'FecharApp' -Default $false)) {
        $window = Get-AkariObjectValue -InputObject (Get-AkariShellState) -Name 'Window'
        if ($null -ne $window) { $window.Close() }
        return
    }
    if ([bool](Get-AkariObjectValue -InputObject $r -Name 'Simulado' -Default $false)) {
        Show-AkariToast -Text (Get-AkariText -Key 'config.atualizar.simulado')
        return
    }
    $erro = [string](Get-AkariObjectValue -InputObject $r -Name 'Erro' -Default '')
    if (-not $erro) { $erro = Get-AkariText -Key 'comum.desconhecido' }
    Show-AkariToast -Text (Get-AkariText -Key 'config.atualizar.erro' -Arguments @($erro))
}

# ---------------------------------------------------------------- data card and links

function Read-AkariConfigInspector {
    <#
    .SYNOPSIS
        Reads the Profile Inspector status (tool.json + file version) in a job. Nothing is
        downloaded from this page.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariConfigState
    if ($null -ne $state.InspectorJob) { return }
    try {
        $state.InspectorJob = Invoke-AkariAsync -Name 'config-inspector' -ScriptBlock {
            param($Job, $Arguments)
            $null = $Job, $Arguments
            $npi = Get-AkariProfileInspector
            if ($null -eq $npi) { return $null }
            $pinned = $npi.Fixado
            if ($null -ne $pinned -and $pinned -isnot [string]) {
                if ($pinned.PSObject.Properties['versao']) { $pinned = [string]$pinned.versao } else { $pinned = '' }
            }
            $version = ''
            if ($null -ne $npi.Versao) { $version = [string]$npi.Versao }
            [pscustomobject]@{ Disponivel = [bool]$npi.Disponivel; Versao = $version; Fixado = [string]$pinned }
        } -OnDone { param($Result) Complete-AkariConfigInspectorRead -Result $Result }
    } catch {
        $state.InspectorJob = $null
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
}

function Complete-AkariConfigInspectorRead {
    <#
    .SYNOPSIS
        OnDone of the Profile Inspector read.
    .PARAMETER Result
        Async result { Status; Output; Error }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    $state = Get-AkariConfigState
    $state.InspectorJob = $null
    $info = $null
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Completed') {
        $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
        if ($output.Count -gt 0) { $info = ConvertTo-AkariConfigInspectorInfo -Inspector $output[$output.Count - 1] }
    } else {
        Write-AkariLog -Level AVISO -Prefix gpu -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @([string](Get-AkariObjectValue -InputObject $Result -Name 'Error')))
    }
    $state.Inspector = $info
    $state.InspectorLido = $true
    if ($null -ne $state.Root) { Sync-AkariConfigInspector }
}

function Open-AkariConfigLink {
    <#
    .SYNOPSIS
        Opens the Discord or GitHub address of Get-AkariAppInfo in the browser.
    .PARAMETER Kind
        Discord or GitHub.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Discord', 'GitHub')]
        [string]$Kind
    )
    $info = Get-AkariAppInfo
    $url = [string](Get-AkariObjectValue -InputObject $info -Name ($Kind + 'Url') -Default '')
    if ($url -notmatch '^https://') { return }
    Open-AkariUrl -Url $url
}

function Open-AkariConfigFolder {
    <#
    .SYNOPSIS
        Opens the data folder or the logs folder in Explorer.
    .PARAMETER Kind
        DataRoot or Logs.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('DataRoot', 'Logs')]
        [string]$Kind
    )
    Open-AkariPath -Path (Get-AkariPath -Name $Kind)
}

# ---------------------------------------------------------------- page contract

function Suspend-AkariConfigTimer {
    <#
    .SYNOPSIS
        Stops the glass timers (page hidden, or the page loaded again after Restart-AkariUi).
    #>
    [CmdletBinding()]
    param()
    $var = Get-Variable -Name 'AkariConfig' -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $var -or $null -eq $var.Value) { return }
    foreach ($t in @($var.Value.ApplyTimer, $var.Value.SaveTimer)) {
        if ($null -ne $t) { $t.Stop() }
    }
}

function Initialize-AkariConfigPage {
    <#
    .SYNOPSIS
        First navigation: loads Config.xaml, creates the timers and wires the events.
    .OUTPUTS
        The page root (UserControl).
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    Suspend-AkariConfigTimer
    $script:AkariConfig = $null
    $state = Get-AkariConfigState
    $root = Import-AkariXaml -Path (Join-Path (Get-AkariPath -Name Src) 'ui\pages\Config.xaml')
    $state.Root = $root

    $apply = [System.Windows.Threading.DispatcherTimer]::new()
    $apply.Interval = [TimeSpan]::FromMilliseconds(50)
    $apply.Add_Tick({
            try { Invoke-AkariConfigGlassApply } catch { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
        })
    $state.ApplyTimer = $apply
    $save = [System.Windows.Threading.DispatcherTimer]::new()
    $save.Interval = [TimeSpan]::FromMilliseconds(500)
    $save.Add_Tick({
            try { Save-AkariConfigGlass } catch { Show-AkariUnexpectedError -Exception $_.Exception }
        })
    $state.SaveTimer = $save

    $UI.Config_Vidro.Add_ValueChanged({
            try { Receive-AkariConfigGlassChange } catch { Show-AkariUnexpectedError -Exception $_.Exception }
        })
    $UI.Config_Vidro.AddHandler([System.Windows.Controls.Primitives.Thumb]::DragCompletedEvent, [System.Windows.Controls.Primitives.DragCompletedEventHandler] {
            param($s, $e)
            $null = $s, $e
            try { Save-AkariConfigGlass } catch { Show-AkariUnexpectedError -Exception $_.Exception }
        })
    $UI.Config_Idioma.Add_SelectionChanged({
            try { Receive-AkariConfigLanguageChange } catch { Show-AkariUnexpectedError -Exception $_.Exception }
        })
    # Checked/Unchecked (not Click): the Narrator / UI Automation Toggle() changes IsChecked
    # without a Click. Tag = setting name; Sync-AkariConfigPage sets IsChecked with Syncing on.
    $UI.Config_Ponto.Tag = 'pontoRestauracao'
    $UI.Config_Backup.Tag = 'backupRegistro'
    $UI.Config_RiscoAlto.Tag = 'confirmarRiscoAlto'
    $UI.Config_ChecarAtualizacoes.Tag = 'checarAtualizacoes'
    $toggle = [System.Windows.RoutedEventHandler] {
        param($s, $e)
        $null = $e
        try { Switch-AkariConfigToggle -Name ([string]$s.Tag) -Control $s } catch { Show-AkariUnexpectedError -Exception $_.Exception }
    }
    foreach ($t in @($UI.Config_Ponto, $UI.Config_Backup, $UI.Config_RiscoAlto, $UI.Config_ChecarAtualizacoes)) {
        $t.Add_Checked($toggle)
        $t.Add_Unchecked($toggle)
    }
    $UI.Config_Checar.Add_Click({
            try { Invoke-AkariConfigUpdateButton } catch { Show-AkariUnexpectedError -Exception $_.Exception }
        })
    $UI.Config_Discord.Add_Click({
            try { Open-AkariConfigLink -Kind 'Discord' } catch { Show-AkariUnexpectedError -Exception $_.Exception }
        })
    $UI.Config_GitHub.Add_Click({
            try { Open-AkariConfigLink -Kind 'GitHub' } catch { Show-AkariUnexpectedError -Exception $_.Exception }
        })
    $UI.Config_AbrirPasta.Add_Click({
            try { Open-AkariConfigFolder -Kind 'DataRoot' } catch { Show-AkariUnexpectedError -Exception $_.Exception }
        })
    $UI.Config_AbrirLogs.Add_Click({
            try { Open-AkariConfigFolder -Kind 'Logs' } catch { Show-AkariUnexpectedError -Exception $_.Exception }
        })
    return $root
}

function Enter-AkariConfigPage {
    <#
    .SYNOPSIS
        Page shown: values from settings.json and the Profile Inspector status (job).
    .PARAMETER Parameter
        Not used.
    #>
    [CmdletBinding()]
    param(
        [hashtable]$Parameter
    )
    $null = $Parameter
    if ($null -eq (Get-AkariConfigState).Root) { return }
    Sync-AkariConfigPage
    Read-AkariConfigInspector
}

function Exit-AkariConfigPage {
    <#
    .SYNOPSIS
        Page hidden: a glass change still waiting is applied and saved.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariConfigState
    if ($null -eq $state.Root) { return }
    Save-AkariConfigGlass
    Suspend-AkariConfigTimer
}

function Sync-AkariConfigPage {
    <#
    .SYNOPSIS
        Fills every control from settings.json, the app info and the shell state.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariConfigState
    if ($null -eq $state.Root) { return }
    $state.Syncing = $true
    try {
        $UI.Config_TemaEscuro.IsChecked = $true
        $UI.Config_TemaClaro.IsEnabled = $false
        $vidro = 60
        $saved = Get-AkariSetting -Name 'vidro'
        if ($null -ne $saved) { $vidro = [Math]::Max(0, [Math]::Min(100, [int]$saved)) }
        if ($null -ne $state.VidroPendente) { $vidro = [int]$state.VidroPendente }
        $UI.Config_Vidro.Value = $vidro
        Sync-AkariConfigGlassLabel
        $UI.Config_Ponto.IsChecked = [bool](Get-AkariSetting -Name 'pontoRestauracao')
        $UI.Config_Backup.IsChecked = [bool](Get-AkariSetting -Name 'backupRegistro')
        $UI.Config_RiscoAlto.IsChecked = [bool](Get-AkariSetting -Name 'confirmarRiscoAlto')
        $UI.Config_ChecarAtualizacoes.IsChecked = [bool](Get-AkariSetting -Name 'checarAtualizacoes')
        $state.Idiomas = Get-AkariConfigLanguageRow
        $UI.Config_Idioma.ItemsSource = $state.Idiomas
        Sync-AkariConfigLanguage

        $info = Get-AkariAppInfo
        $discord = [string](Get-AkariObjectValue -InputObject $info -Name 'DiscordUrl' -Default '')
        $github = [string](Get-AkariObjectValue -InputObject $info -Name 'GitHubUrl' -Default '')
        $UI.Config_GitHubTexto.Text = Format-AkariConfigUrlText -Url $github
        if ($discord) { $UI.Config_Discord.ToolTip = $discord } else { $UI.Config_Discord.ToolTip = $null }
        if ($github) { $UI.Config_GitHub.ToolTip = $github } else { $UI.Config_GitHub.ToolTip = $null }
        $UI.Config_Discord.IsEnabled = $discord -match '^https://'
        $UI.Config_GitHub.IsEnabled = $github -match '^https://'

        $pasta = ''
        try { $pasta = [string](Get-AkariPath -Name DataRoot) }
        catch { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
        $UI.Config_PastaTexto.Text = $pasta
        $UI.Config_PastaTexto.ToolTip = $pasta
        Sync-AkariConfigUpdate
        Sync-AkariConfigInspector
    } finally {
        $state.Syncing = $false
    }
}
