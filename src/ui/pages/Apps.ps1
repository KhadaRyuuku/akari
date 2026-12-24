#Requires -Version 5.1
# Akari Optimizer v5 - src/ui/pages/Apps.ps1 (owner: UI-Pages)
# Apps controller: catalog of config/apps.json in cards by category, search, status from
# winget (job), multi-selection and the footer actions (install, update all, uninstall),
# plus the "Ferramentas externas" card (WinUtil and the link-only apps of the manifest).
# Contract: docs/ARCHITECTURE.md sections 12.2 (AppRow), 15 and 22. Only defines functions.
# winget never runs on the UI thread: Test-AkariWinget and Get-AkariAppStatus go to a job.
# Install / update / uninstall only through Invoke-AkariAppsFlow (Flows.ps1).

function Get-AkariAppsState {
    <#
    .SYNOPSIS
        Returns the Apps state hashtable (script scope), creating it on first use.
    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $var = Get-Variable -Name 'AkariApps' -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $var -or $null -eq $var.Value) {
        $script:AkariApps = @{
            Root          = $null
            Rows          = $null
            Chips         = $null
            Externos      = $null
            Categoria     = 'todos'
            Busca         = ''
            SearchTimer   = $null
            Winget        = $null
            Verificando   = $true
            StatusErro    = $false
            Checked       = $false
            StatusJob     = $null
            StatusPending = $false
        }
    }
    return $script:AkariApps
}

# ---------------------------------------------------------------- pure helpers

function ConvertTo-AkariAppsSearchText {
    <#
    .SYNOPSIS
        Text normalized for the search: lower case, without accents, trimmed.
    .PARAMETER Text
        Text to normalize.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Text
    )
    if (-not $Text) { return '' }
    $decomposed = $Text.Normalize([System.Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $decomposed.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($c) }
    }
    return $sb.ToString().ToLowerInvariant().Trim()
}

function Get-AkariAppsMonogram {
    <#
    .SYNOPSIS
        First two letters or digits of the app name ("7-Zip" -> "7Z", "OBS Studio" -> "OB").
    .PARAMETER Name
        Brand name.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Name
    )
    $clean = ([string]$Name) -replace '[^A-Za-z0-9]', ''
    if ($clean.Length -gt 2) { $clean = $clean.Substring(0, 2) }
    return $clean
}

function Test-AkariAppsSiteOnly {
    <#
    .SYNOPSIS
        $true for an app that is only a link to its official site (fonte url without url, e.g. EXM).
    .PARAMETER App
        apps.json entry.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [object]$App
    )
    $fonte = [string](Get-AkariObjectValue -InputObject $App -Name 'fonte' -Default '')
    $url = [string](Get-AkariObjectValue -InputObject $App -Name 'url' -Default '')
    $site = [string](Get-AkariObjectValue -InputObject $App -Name 'site' -Default '')
    return ($fonte -eq 'url' -and -not $url -and [bool]$site)
}

function ConvertTo-AkariAppRow {
    <#
    .SYNOPSIS
        AppRow (ARCHITECTURE 12.2) of an apps.json entry, in the 'verificando' state
        (or 'site' for link-only apps).
    .PARAMETER App
        apps.json entry.
    .OUTPUTS
        Akari.BindableItem
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$App
    )
    $id = [string](Get-AkariObjectValue -InputObject $App -Name 'id' -Default '')
    $nome = [string](Get-AkariObjectValue -InputObject $App -Name 'nome' -Default $id)
    $categoria = [string](Get-AkariObjectValue -InputObject $App -Name 'categoria' -Default '')
    $nota = $null
    $notaKey = [string](Get-AkariObjectValue -InputObject $App -Name 'nota' -Default '')
    if ($notaKey) { $nota = Get-AkariText -Key $notaKey }
    $siteOnly = Test-AkariAppsSiteOnly -App $App
    $site = $null
    if ($siteOnly) { $site = [string](Get-AkariObjectValue -InputObject $App -Name 'site') }
    $row = ConvertTo-AkariBindableItem -Property @{
        Id               = $id
        Nome             = $nome
        Monograma        = (Get-AkariAppsMonogram -Name $nome)
        Categoria        = $categoria
        CategoriaNome    = (Get-AkariText -Key ('categoria.app.{0}' -f $categoria))
        Fonte            = [string](Get-AkariObjectValue -InputObject $App -Name 'fonte' -Default '')
        Status           = 'verificando'
        StatusRotulo     = ''
        StatusDica       = $null
        VersaoInstalada  = $null
        VersaoDisponivel = $null
        Selecionado      = $false
        Selecionavel     = (-not $siteOnly)
        Site             = $site
        Nota             = $nota
        Busca            = (ConvertTo-AkariAppsSearchText -Text ('{0} {1}' -f $nome, $id))
        App              = $App
    }
    $status = 'verificando'
    if ($siteOnly) { $status = 'site' }
    Sync-AkariAppRowStatus -Row $row -Status $status
    return $row
}

function Sync-AkariAppRowStatus {
    <#
    .SYNOPSIS
        Writes the status of a row (label, tooltip with versions, selectable).
    .PARAMETER Row
        AppRow.
    .PARAMETER Status
        instalado, disponivel, atualizacao, site, verificando or desconhecido.
    .PARAMETER VersaoInstalada
        Installed version, when known.
    .PARAMETER VersaoDisponivel
        Available version, when known.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Row,

        [Parameter(Mandatory)]
        [ValidateSet('instalado', 'disponivel', 'atualizacao', 'site', 'verificando', 'desconhecido')]
        [string]$Status,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$VersaoInstalada,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$VersaoDisponivel
    )
    $tip = $null
    switch ($Status) {
        'instalado' { if ($VersaoInstalada) { $tip = Get-AkariText -Key 'apps.status.versao' -Arguments @($VersaoInstalada) } }
        'atualizacao' {
            if ($VersaoInstalada -and $VersaoDisponivel) { $tip = Get-AkariText -Key 'apps.status.versoes' -Arguments @($VersaoInstalada, $VersaoDisponivel) }
            elseif ($VersaoDisponivel) { $tip = Get-AkariText -Key 'apps.status.versao' -Arguments @($VersaoDisponivel) }
        }
        'disponivel' { if ($VersaoDisponivel) { $tip = Get-AkariText -Key 'apps.status.versao' -Arguments @($VersaoDisponivel) } }
    }
    $Row['VersaoInstalada'] = $VersaoInstalada
    $Row['VersaoDisponivel'] = $VersaoDisponivel
    $Row['StatusRotulo'] = Get-AkariText -Key ('apps.status.{0}' -f $Status)
    $Row['StatusDica'] = $tip
    $Row['Status'] = $Status
    $selectable = $Status -ne 'site'
    $Row['Selecionavel'] = $selectable
    if (-not $selectable) { $Row['Selecionado'] = $false }
}

function Get-AkariAppsCategoryList {
    <#
    .SYNOPSIS
        Category ids for the chips: those present in the catalog, in the schema order
        (the external tools card lives in Ferramentas).
    .PARAMETER App
        apps.json entries.
    .OUTPUTS
        System.String[]
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [AllowEmptyCollection()]
        [object[]]$App = @()
    )
    $present = @{}
    foreach ($a in @($App)) { $present[[string](Get-AkariObjectValue -InputObject $a -Name 'categoria' -Default '')] = $true }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($c in @('navegadores', 'jogos', 'dev', 'utilitarios', 'midia', 'ferramentas')) { if ($present.ContainsKey($c)) { $out.Add($c) } }
    return , $out.ToArray()
}

function Test-AkariAppsRowVisible {
    <#
    .SYNOPSIS
        Filter of the grid: category chip and search (name or ID, without accents).
        In Ferramentas the link-only apps are in the external tools card, not in the grid.
    .PARAMETER Row
        AppRow.
    .PARAMETER Categoria
        Selected chip ('todos' or a category id).
    .PARAMETER Busca
        Normalized search text.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [object]$Row,

        [string]$Categoria = 'todos',

        [AllowEmptyString()]
        [string]$Busca = ''
    )
    if ($null -eq $Row) { return $false }
    if ($Categoria -and $Categoria -ne 'todos') {
        if ([string]$Row['Categoria'] -ne $Categoria) { return $false }
        if ($Categoria -eq 'ferramentas' -and [string]$Row['Status'] -eq 'site' -and -not $Busca) { return $false }
    }
    if ($Busca -and ([string]$Row['Busca']).IndexOf($Busca, [System.StringComparison]::Ordinal) -lt 0) { return $false }
    return $true
}

function Get-AkariAppsCount {
    <#
    .SYNOPSIS
        Footer and header counters.
    .PARAMETER Row
        AppRows.
    .OUTPUTS
        { Selecionados; Instalar; Instalados; Atualizacoes; Desconhecidos }
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$Row = @()
    )
    $sel = 0; $install = 0; $installed = 0; $updates = 0; $unknown = 0
    foreach ($r in @($Row)) {
        if ($null -eq $r) { continue }
        $status = [string]$r['Status']
        if ($status -eq 'atualizacao') { $updates++ }
        if ($status -eq 'desconhecido') { $unknown++ }
        if (-not [bool]$r['Selecionado']) { continue }
        $sel++
        if (@('disponivel', 'desconhecido') -contains $status) { $install++ }
        elseif (@('instalado', 'atualizacao') -contains $status) { $installed++ }
    }
    return [pscustomobject]@{ Selecionados = $sel; Instalar = $install; Instalados = $installed; Atualizacoes = $updates; Desconhecidos = $unknown }
}

function Format-AkariAppsSummary {
    <#
    .SYNOPSIS
        Header subtitle: "via winget - N no catalogo - M atualizacoes" (or the check state).
    .PARAMETER Total
        Apps in the catalog.
    .PARAMETER Atualizacoes
        Apps with an update.
    .PARAMETER Estado
        verificando, semWinget, erro or ok.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [int]$Total = 0,

        [int]$Atualizacoes = 0,

        [ValidateSet('verificando', 'semWinget', 'erro', 'ok')]
        [string]$Estado = 'ok'
    )
    $catalog = Get-AkariText -Key 'apps.resumo.catalogo' -Count $Total
    switch ($Estado) {
        'verificando' { $second = Get-AkariText -Key 'apps.resumo.verificando' }
        'semWinget' { $second = Get-AkariText -Key 'apps.resumo.semWinget' }
        'erro' { $second = Get-AkariText -Key 'apps.resumo.erro' }
        default {
            if ($Atualizacoes -gt 0) { $second = Get-AkariText -Key 'apps.resumo.atualizacoes' -Count $Atualizacoes }
            else { $second = Get-AkariText -Key 'apps.resumo.semAtualizacoes' }
        }
    }
    return (Get-AkariText -Key 'apps.resumo' -Arguments @($catalog, $second))
}

function Get-AkariAppsActionList {
    <#
    .SYNOPSIS
        apps.json entries a footer action works on.
    .DESCRIPTION
        Install: selected apps not installed (or not checked: winget skips what is
        already there). Uninstall: selected installed apps. Update: every app with an update.
    .PARAMETER Row
        AppRows.
    .PARAMETER Action
        Install, Update or Uninstall.
    .OUTPUTS
        System.Object[]
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$Row = @(),

        [Parameter(Mandatory)]
        [ValidateSet('Install', 'Update', 'Uninstall')]
        [string]$Action
    )
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($r in @($Row)) {
        if ($null -eq $r) { continue }
        $status = [string]$r['Status']
        $sel = [bool]$r['Selecionado']
        $take = $false
        switch ($Action) {
            'Install' { $take = $sel -and (@('disponivel', 'desconhecido') -contains $status) }
            'Uninstall' { $take = $sel -and (@('instalado', 'atualizacao') -contains $status) }
            'Update' { $take = $status -eq 'atualizacao' }
        }
        if ($take) { $out.Add($r['App']) }
    }
    return , $out.ToArray()
}

# ---------------------------------------------------------------- view

function Initialize-AkariAppsData {
    <#
    .SYNOPSIS
        Builds the rows, the chips and the external tools from the manifest and binds them
        to the page (also used by the render setup).
    .PARAMETER App
        apps.json entries (default: Manifest.Apps).
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]]$App
    )
    $state = Get-AkariAppsState
    if (-not $PSBoundParameters.ContainsKey('App')) {
        $App = @()
        try { $App = @((Get-AkariManifest).Apps) }
        catch { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
    }
    $App = @($App | Where-Object { $null -ne $_ })

    $state.Rows = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    foreach ($a in $App) { $state.Rows.Add((ConvertTo-AkariAppRow -App $a)) }
    $state.Chips = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $state.Chips.Add((ConvertTo-AkariBindableItem -Property @{ Id = 'todos'; Nome = (Get-AkariText -Key 'categoria.app.todos'); Selecionado = $true }))
    foreach ($c in (Get-AkariAppsCategoryList -App $App)) {
        $state.Chips.Add((ConvertTo-AkariBindableItem -Property @{ Id = $c; Nome = (Get-AkariText -Key ('categoria.app.{0}' -f $c)); Selecionado = $false }))
    }
    $state.Externos = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $state.Externos.Add((ConvertTo-AkariBindableItem -Property @{
                Id = 'winutil'; Tipo = 'winutil'; Url = $null
                Nome = (Get-AkariText -Key 'apps.externos.winutil.nome')
                Texto = (Get-AkariText -Key 'apps.externos.winutil.texto')
                Botao = (Get-AkariText -Key 'apps.externos.winutil.botao')
            }))
    foreach ($r in $state.Rows) {
        if ([string]$r['Status'] -ne 'site') { continue }
        $texto = [string]$r['Nota']
        if (-not $texto) { $texto = [string]$r['Site'] }
        $state.Externos.Add((ConvertTo-AkariBindableItem -Property @{
                    Id = [string]$r['Id']; Tipo = 'site'; Url = [string]$r['Site']; Nome = [string]$r['Nome']; Texto = $texto
                    Botao = (Get-AkariText -Key 'apps.site.abrir')
                }))
    }
    $state.Categoria = 'todos'
    $state.Busca = ''

    $UI.Apps_Grade.ItemsSource = $state.Rows
    $UI.Apps_Chips.ItemsSource = $state.Chips
    $UI.Apps_ExternosLista.ItemsSource = $state.Externos
    $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($state.Rows)
    $view.Filter = [System.Predicate[object]] {
        param($i)
        $s = Get-AkariAppsState
        return (Test-AkariAppsRowVisible -Row $i -Categoria $s.Categoria -Busca $s.Busca)
    }
    Sync-AkariAppsView
}

function Sync-AkariAppsView {
    <#
    .SYNOPSIS
        Refreshes the filter, the external tools card, the empty states, the header and the footer.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariAppsState
    if ($null -eq $state.Rows) { return }
    $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($state.Rows)
    $view.Refresh()
    $visible = 0
    foreach ($r in $view) { $null = $r; $visible++ }

    $collapsed = [System.Windows.Visibility]::Collapsed
    $shown = [System.Windows.Visibility]::Visible
    $semWinget = $null -ne $state.Winget -and -not [bool](Get-AkariObjectValue -InputObject $state.Winget -Name 'Disponivel' -Default $false)
    $externos = $state.Categoria -eq 'ferramentas' -and -not $state.Busca

    if ($semWinget) {
        $UI.Apps_SemWinget.Visibility = $shown
        $UI.Apps_Scroll.Visibility = $collapsed
        $UI.Apps_Vazio.Visibility = $collapsed
    } else {
        $UI.Apps_SemWinget.Visibility = $collapsed
        $UI.Apps_Scroll.Visibility = $shown
        if ($visible -eq 0 -and -not $externos) { $UI.Apps_Vazio.Visibility = $shown } else { $UI.Apps_Vazio.Visibility = $collapsed }
    }
    if ($externos) { $UI.Apps_Externos.Visibility = $shown } else { $UI.Apps_Externos.Visibility = $collapsed }

    $count = Get-AkariAppsCount -Row @($state.Rows)
    $estado = 'ok'
    if ($state.Verificando) { $estado = 'verificando' }
    elseif ($semWinget) { $estado = 'semWinget' }
    elseif ($state.StatusErro -or $count.Desconhecidos -gt 0) { $estado = 'erro' }
    $UI.Apps_Resumo.Text = Format-AkariAppsSummary -Total $state.Rows.Count -Atualizacoes $count.Atualizacoes -Estado $estado
    Sync-AkariAppsFooter
}

function Sync-AkariAppsFooter {
    <#
    .SYNOPSIS
        Footer: selected count, "x pra instalar, y ja instalados" and the button states.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariAppsState
    if ($null -eq $state.Rows) { return }
    $count = Get-AkariAppsCount -Row @($state.Rows)
    $wingetOk = $null -ne $state.Winget -and [bool](Get-AkariObjectValue -InputObject $state.Winget -Name 'Disponivel' -Default $false)
    $UI.Apps_RodapeContagem.Text = [string]$count.Selecionados
    $UI.Apps_RodapeSelecionados.Text = Get-AkariText -Key 'apps.rodape.selecionados' -Count $count.Selecionados
    $UI.Apps_RodapeResumo.Text = Get-AkariText -Key 'apps.rodape.resumo' -Arguments @($count.Instalar, $count.Instalados)
    $UI.Apps_Instalar.IsEnabled = $wingetOk -and $count.Instalar -gt 0
    $UI.Apps_Desinstalar.IsEnabled = $wingetOk -and $count.Selecionados -gt 0
    $UI.Apps_AtualizarTodos.IsEnabled = $wingetOk -and $count.Atualizacoes -gt 0
}

function Sync-AkariAppsLayout {
    <#
    .SYNOPSIS
        4 card columns, 3 when the content area is narrower than 760 px.
    #>
    [CmdletBinding()]
    param()
    $width = [double]$UI.Apps_Conteudo.ActualWidth
    $columns = 4
    if ($width -gt 0 -and $width -lt 760) { $columns = 3 }
    if ([string]$UI.Apps_Grade.Tag -ne [string]$columns) { $UI.Apps_Grade.Tag = [int]$columns }
}

function Select-AkariAppsCategory {
    <#
    .SYNOPSIS
        Selects a category chip ('todos' or an id) and refreshes the grid.
    .PARAMETER Id
        Chip id.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Id
    )
    $state = Get-AkariAppsState
    $state.Categoria = $Id
    foreach ($c in @($state.Chips)) { $c['Selecionado'] = ([string]$c['Id'] -eq $Id) }
    Sync-AkariAppsView
}

function Clear-AkariAppsFilter {
    <#
    .SYNOPSIS
        "Limpar filtros": empty search and the Todos chip.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariAppsState
    if ($null -ne $state.SearchTimer) { $state.SearchTimer.Stop() }
    $state.Busca = ''
    $UI.Apps_Busca.Text = ''
    Select-AkariAppsCategory -Id 'todos'
}

function Receive-AkariAppsSearch {
    <#
    .SYNOPSIS
        Debounce tick of the search box (150 ms).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariAppsState
    if ($null -ne $state.SearchTimer) { $state.SearchTimer.Stop() }
    $state.Busca = ConvertTo-AkariAppsSearchText -Text ([string]$UI.Apps_Busca.Text)
    Sync-AkariAppsView
}

function Request-AkariAppsSearch {
    <#
    .SYNOPSIS
        TextChanged of the search box: restarts the 150 ms debounce.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariAppsState
    if ($null -eq $state.SearchTimer) { Receive-AkariAppsSearch; return }
    $state.SearchTimer.Stop()
    $state.SearchTimer.Start()
}

# ---------------------------------------------------------------- winget status (job)

function Invoke-AkariAppsStatusJob {
    <#
    .SYNOPSIS
        Checks winget and the status of every app in a job (never on the UI thread).
        A request while one runs is queued once.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariAppsState
    if ($null -eq $state.Rows) { return }
    if ($null -ne $state.StatusJob) { $state.StatusPending = $true; return }
    $state.StatusPending = $false
    $apps = @($state.Rows | ForEach-Object { $_['App'] })
    $state.Verificando = $true
    $state.StatusErro = $false
    foreach ($r in $state.Rows) {
        if ([string]$r['Status'] -ne 'site') { Sync-AkariAppRowStatus -Row $r -Status 'verificando' }
    }
    Sync-AkariAppsView
    try {
        $state.StatusJob = Invoke-AkariAsync -Name 'apps-status' -Arguments @{ Apps = $apps } -ScriptBlock {
            param($Job, $Arguments)
            $winget = Test-AkariWinget
            $status = @()
            $erro = $null
            if (@($Arguments.Apps).Count -gt 0) {
                try { $status = @(Get-AkariAppStatus -App @($Arguments.Apps) -Job $Job) }
                catch { $erro = $_.Exception.Message }
            }
            [pscustomobject]@{ Winget = $winget; Status = $status; Erro = $erro }
        } -OnDone { param($Result) Complete-AkariAppsStatus -Result $Result }
    } catch {
        $state.StatusJob = $null
        Write-AkariLog -Level ERRO -Prefix winget -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
        Show-AkariAppsStatus -Data $null
    }
}

function Complete-AkariAppsStatus {
    <#
    .SYNOPSIS
        OnDone of the status job.
    .PARAMETER Result
        Async result { Status; Output; Error }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    $state = Get-AkariAppsState
    # A late result (job of an earlier page instance, e.g. after Restart-AkariUi) is ignored
    $current = $state.StatusJob
    $id = [string](Get-AkariObjectValue -InputObject $Result -Name 'Id' -Default '')
    if ($null -eq $current -or [string](Get-AkariObjectValue -InputObject $current -Name 'Id' -Default '') -ne $id) { return }
    $state.StatusJob = $null
    $data = $null
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Completed') {
        $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
        if ($output.Count -gt 0) { $data = $output[$output.Count - 1] }
    } else {
        Write-AkariLog -Level ERRO -Prefix winget -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @([string](Get-AkariObjectValue -InputObject $Result -Name 'Error')))
    }
    Show-AkariAppsStatus -Data $data
    if ($state.StatusPending) { Invoke-AkariAppsStatusJob }
}

function Show-AkariAppsStatus {
    <#
    .SYNOPSIS
        Applies the status job result to the rows (honest 'desconhecido' when it failed).
    .PARAMETER Data
        { Winget; Status ({ Id; Status; VersaoInstalada; VersaoDisponivel }[]); Erro } or $null.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Data
    )
    $state = Get-AkariAppsState
    if ($null -eq $state.Rows) { return }
    $state.Verificando = $false
    $state.Checked = $true
    $byId = @{}
    if ($null -eq $Data) {
        # Without an answer the page cannot tell whether winget exists: everything stays
        # 'desconhecido' and the actions stay off until a check succeeds
        $state.StatusErro = $true
        $state.Winget = $null
    } else {
        $state.Winget = Get-AkariObjectValue -InputObject $Data -Name 'Winget'
        if ($null -eq $state.Winget) { $state.Winget = [pscustomobject]@{ Disponivel = $false; Versao = $null; Caminho = $null } }
        $state.StatusErro = [bool](Get-AkariObjectValue -InputObject $Data -Name 'Erro')
        foreach ($s in @(Get-AkariObjectValue -InputObject $Data -Name 'Status' -Default @())) {
            if ($null -eq $s) { continue }
            $byId[([string](Get-AkariObjectValue -InputObject $s -Name 'Id' -Default '')).ToLowerInvariant()] = $s
        }
    }
    $known = @('instalado', 'disponivel', 'atualizacao', 'site')
    foreach ($r in $state.Rows) {
        if ([string]$r['Status'] -eq 'site') { continue }
        $key = ([string]$r['Id']).ToLowerInvariant()
        $status = 'desconhecido'
        $vi = $null
        $vd = $null
        if ($byId.ContainsKey($key)) {
            $s = $byId[$key]
            $st = [string](Get-AkariObjectValue -InputObject $s -Name 'Status' -Default '')
            if ($known -contains $st) { $status = $st }
            $vi = [string](Get-AkariObjectValue -InputObject $s -Name 'VersaoInstalada' -Default '')
            $vd = [string](Get-AkariObjectValue -InputObject $s -Name 'VersaoDisponivel' -Default '')
        }
        Sync-AkariAppRowStatus -Row $r -Status $status -VersaoInstalada $vi -VersaoDisponivel $vd
    }
    Sync-AkariAppsView
}

# ---------------------------------------------------------------- actions

function Invoke-AkariAppsCardAction {
    <#
    .SYNOPSIS
        Click inside a card: 'selecionar' toggles the selection, 'site' opens the official site.
    .PARAMETER Action
        Uid of the button.
    .PARAMETER Item
        AppRow (DataContext).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Action,

        [AllowNull()]
        [object]$Item
    )
    if ($null -eq $Item) { return }
    switch ($Action) {
        'selecionar' {
            if (-not [bool]$Item['Selecionavel']) { return }
            $Item['Selecionado'] = -not [bool]$Item['Selecionado']
            Sync-AkariAppsFooter
        }
        'site' {
            $url = [string]$Item['Site']
            if ($url) { Open-AkariUrl -Url $url }
        }
    }
}

function Invoke-AkariAppsAction {
    <#
    .SYNOPSIS
        Footer buttons: Invoke-AkariAppsFlow with the apps the action works on.
    .PARAMETER Action
        Install, Update or Uninstall.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Install', 'Update', 'Uninstall')]
        [string]$Action
    )
    $state = Get-AkariAppsState
    $apps = Get-AkariAppsActionList -Row @($state.Rows) -Action $Action
    if ($apps.Count -eq 0) {
        if ($Action -eq 'Uninstall') { Show-AkariToast -Text (Get-AkariText -Key 'apps.desinstalar.nenhum') }
        return
    }
    Invoke-AkariAppsFlow -Apps $apps -Action $Action
}

function Invoke-AkariAppsExternal {
    <#
    .SYNOPSIS
        Button of the external tools card: WinUtil asks first (third-party code, shows the
        command); link-only apps open the official site.
    .PARAMETER Item
        Row of Apps_ExternosLista.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Item
    )
    if ($null -eq $Item) { return }
    if ([string]$Item['Tipo'] -eq 'site') {
        $url = [string]$Item['Url']
        if ($url) { Open-AkariUrl -Url $url }
        return
    }
    $address = [string](Get-AkariAppInfo).WinUtilUrl
    $text = (Get-AkariText -Key 'apps.externos.winutil.confirmar.texto') + [Environment]::NewLine + [Environment]::NewLine +
    (Get-AkariText -Key 'apps.externos.winutil.endereco' -Arguments @($address))
    Show-AkariMessage -Title (Get-AkariText -Key 'apps.externos.winutil.confirmar.titulo') -Text $text `
        -ConfirmText (Get-AkariText -Key 'apps.externos.winutil.confirmar.botao') -CancelText (Get-AkariText -Key 'comum.cancelar') -Danger `
        -OnConfirm { Start-AkariWinUtil }
}

function Start-AkariWinUtil {
    <#
    .SYNOPSIS
        Opens WinUtil (Chris Titus) in a new elevated PowerShell window: irm <url> | iex.
    .DESCRIPTION
        Third-party code, only after the confirmation of Invoke-AkariAppsExternal. In
        -DryRun nothing starts: the log line gets the [simulacao] tag. powershell.exe is
        resolved by absolute path (ARCHITECTURE 22.1).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $url = [string](Get-AkariAppInfo).WinUtilUrl
    if ($url -notmatch '^https://[A-Za-z0-9./_-]+$') { return }
    $text = Get-AkariText -Key 'log.msg.winutil' -Arguments @($url)
    if (-not ((Test-AkariShouldChange -Target 'WinUtil' -Action $text) -and $PSCmdlet.ShouldProcess('WinUtil', $text))) {
        Write-AkariLog -Level INFO -Prefix app -Message $text -Simulado
        return
    }
    $exe = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $command = '"irm {0} | iex"' -f $url
    try {
        Start-Process -FilePath $exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $command) -Verb RunAs -ErrorAction Stop
        Write-AkariLog -Level INFO -Prefix app -Message $text
        Show-AkariToast -Text $text
    } catch {
        Write-AkariLog -Level AVISO -Prefix app -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
}

# ---------------------------------------------------------------- page contract

function Initialize-AkariAppsPage {
    <#
    .SYNOPSIS
        First navigation: loads Apps.xaml, builds the collections and wires the events.
    .OUTPUTS
        The page root (UserControl).
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $script:AkariApps = $null
    $state = Get-AkariAppsState
    $root = Import-AkariXaml -Path (Join-Path (Get-AkariPath -Name Src) 'ui\pages\Apps.xaml')
    $state.Root = $root

    $timer = [System.Windows.Threading.DispatcherTimer]::new()
    $timer.Interval = [TimeSpan]::FromMilliseconds(150)
    $timer.Add_Tick({ Receive-AkariAppsSearch })
    $state.SearchTimer = $timer

    $UI.Apps_Busca.Add_TextChanged({ Request-AkariAppsSearch })
    $UI.Apps_LimparFiltros.Add_Click({ Clear-AkariAppsFilter })
    $UI.Apps_InstalarWinget.Add_Click({ Open-AkariAppInstallerStore })
    $UI.Apps_Instalar.Add_Click({ Invoke-AkariAppsAction -Action Install })
    $UI.Apps_AtualizarTodos.Add_Click({ Invoke-AkariAppsAction -Action Update })
    $UI.Apps_Desinstalar.Add_Click({ Invoke-AkariAppsAction -Action Uninstall })
    $UI.Apps_Conteudo.Add_SizeChanged({ Sync-AkariAppsLayout })

    $UI.Apps_Grade.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] {
            param($s, $e)
            $null = $s
            $b = $e.OriginalSource
            if ($null -eq $b) { return }
            $action = [string]$b.Uid
            if (@('selecionar', 'site') -notcontains $action) { return }
            $e.Handled = $true
            try { Invoke-AkariAppsCardAction -Action $action -Item $b.DataContext }
            catch { Show-AkariUnexpectedError -Exception $_.Exception }
        }, $true)
    # Checked instead of Click: Narrator (UI Automation) selects a chip without a Click
    $UI.Apps_Chips.AddHandler([System.Windows.Controls.Primitives.ToggleButton]::CheckedEvent, [System.Windows.RoutedEventHandler] {
            param($s, $e)
            $null = $s
            $b = $e.OriginalSource
            if ($null -eq $b -or [string]$b.Uid -ne 'categoria' -or $null -eq $b.DataContext) { return }
            $e.Handled = $true
            if ([string]$b.DataContext['Id'] -eq [string](Get-AkariAppsState).Categoria) { return }
            try { Select-AkariAppsCategory -Id ([string]$b.DataContext['Id']) }
            catch { Show-AkariUnexpectedError -Exception $_.Exception }
        }, $true)
    $UI.Apps_ExternosLista.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] {
            param($s, $e)
            $null = $s
            $b = $e.OriginalSource
            if ($null -eq $b -or [string]$b.Uid -ne 'abrir') { return }
            $e.Handled = $true
            try { Invoke-AkariAppsExternal -Item $b.DataContext }
            catch { Show-AkariUnexpectedError -Exception $_.Exception }
        }, $true)

    Initialize-AkariAppsData
    return $root
}

function Enter-AkariAppsPage {
    <#
    .SYNOPSIS
        Page shown: checks winget and the app status in a job the first time, and again
        after a failed check or while winget was missing.
    .PARAMETER Parameter
        Not used by Apps.
    #>
    [CmdletBinding()]
    param(
        [hashtable]$Parameter
    )
    $null = $Parameter
    $state = Get-AkariAppsState
    if ($null -eq $state.Root) { return }
    Sync-AkariAppsLayout
    if ($null -ne $state.StatusJob) { return }
    $wingetOk = $null -ne $state.Winget -and [bool](Get-AkariObjectValue -InputObject $state.Winget -Name 'Disponivel' -Default $false)
    # Checks again after a failure or without winget (App Installer may have been installed meanwhile)
    if (-not $state.Checked -or $state.StatusErro -or -not $wingetOk) { Invoke-AkariAppsStatusJob }
}

function Exit-AkariAppsPage {
    <#
    .SYNOPSIS
        Page hidden: applies a pending search right away (no timer left running).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariAppsState
    if ($null -ne $state.SearchTimer -and $state.SearchTimer.IsEnabled) { Receive-AkariAppsSearch }
}

function Sync-AkariAppsPage {
    <#
    .SYNOPSIS
        After an apps flow: clears the selection and checks the status again.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariAppsState
    if ($null -eq $state.Root -or $null -eq $state.Rows) { return }
    foreach ($r in $state.Rows) { $r['Selecionado'] = $false }
    Invoke-AkariAppsStatusJob
}
