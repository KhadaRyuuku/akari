#Requires -Version 5.1
# Akari Optimizer v5 - src/ui/pages/Tweaks.ps1 (owner: UI-Pages)
# Tweaks page controller (ARCHITECTURE 9.1, 12.2, 15 and 22): rows from the manifest,
# search / risk / category / preset filters, selection (the row toggle selects, D-011),
# state detection in a worker job and Apply / Undo through Invoke-AkariApplyFlow.
# Event handlers only call functions; the page state lives in $script:AkariTweaks (22.6).

function Get-AkariTweaksState {
    <#
    .SYNOPSIS
        Returns the page state hashtable (script scope), creating it on first use.
    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $var = Get-Variable -Name 'AkariTweaks' -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $var -or $null -eq $var.Value) {
        $script:AkariTweaks = @{
            Root          = $null
            Rows          = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
            Chips         = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
            ById          = @{}
            View          = $null
            Manifest      = $null
            Loaded        = $null
            Categoria     = $null
            Risco         = 'todos'
            Busca         = ''
            Preset        = $null
            PresetFiltro  = $false
            PendingPreset = $null
            CategoryCheck = $false
            Conferidos    = ''
            Conferindo    = $false
            DetectId      = $null
            DetectHandle  = $null
            Detected      = $false
            Entered       = $false
            Timer         = $null
        }
    }
    return $script:AkariTweaks
}

function ConvertTo-AkariSearchText {
    <#
    .SYNOPSIS
        Text normalized for the search: no accents, lower case, single spaces.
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
    $sb = [System.Text.StringBuilder]::new($decomposed.Length)
    foreach ($ch in $decomposed.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($ch) }
    }
    $plain = $sb.ToString().Normalize([System.Text.NormalizationForm]::FormC).ToLowerInvariant()
    return (($plain -replace '\s+', ' ').Trim())
}

function Get-AkariTweakStateText {
    <#
    .SYNOPSIS
        Badge label and tooltip of a detected state (ARCHITECTURE 9.1).
    .PARAMETER Estado
        aplicado, nao-aplicado, parcial, desconhecido or detectando.
    .PARAMETER Fonte
        registro, servico, detect, historico or nenhuma.
    .OUTPUTS
        @{ Rotulo; Dica } ($null when there is nothing to show).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Estado,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$Fonte
    )
    $label = $null
    $tip = $null
    switch ($Estado) {
        'aplicado' { $label = Get-AkariText -Key 'tweaks.estado.aplicado'; $tip = Get-AkariText -Key 'tweaks.estado.aplicado.dica' }
        'parcial' { $label = Get-AkariText -Key 'tweaks.estado.parcial'; $tip = Get-AkariText -Key 'tweaks.estado.parcial.dica' }
        'desconhecido' { $tip = Get-AkariText -Key 'tweaks.estado.desconhecido.dica' }
        'detectando' { $tip = Get-AkariText -Key 'tweaks.estado.detectando' }
    }
    if ($Fonte -eq 'historico' -and ($Estado -eq 'aplicado' -or $Estado -eq 'nao-aplicado')) { $tip = Get-AkariText -Key 'tweaks.estado.historico.dica' }
    return @{ Rotulo = $label; Dica = $tip }
}

function ConvertTo-AkariTweakRow {
    <#
    .SYNOPSIS
        TweakRow (ARCHITECTURE 12.2) of a manifest tweak. Nothing is selected.
    .PARAMETER Tweak
        Tweak of the manifest (PSCustomObject with the JSON fields + Prefixo, Presets, Visivel).
    .OUTPUTS
        Akari.BindableItem
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Tweak
    )
    $id = [string](Get-AkariObjectValue -InputObject $Tweak -Name 'id')
    $name = Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $Tweak -Name 'nome'))
    $description = Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $Tweak -Name 'descricao'))
    $category = [string](Get-AkariObjectValue -InputObject $Tweak -Name 'categoria')
    $risk = [string](Get-AkariObjectValue -InputObject $Tweak -Name 'risco' -Default 'baixo')
    $tag = [string](Get-AkariObjectValue -InputObject $Tweak -Name 'Prefixo' -Default '')
    if (-not $tag) {
        switch ([string](Get-AkariObjectValue -InputObject $Tweak -Name 'tipo')) {
            'ps1' { $tag = 'ps1' }
            'bat' { $tag = 'bat' }
            'service' { $tag = 'svc' }
            default { $tag = 'reg' }
        }
    }
    $options = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    foreach ($o in @(Get-AkariObjectValue -InputObject $Tweak -Name 'opcoes' -Default @())) {
        if ($null -eq $o) { continue }
        $options.Add((ConvertTo-AkariBindableItem -Property @{
                    Id   = [string](Get-AkariObjectValue -InputObject $o -Name 'id')
                    Nome = Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $o -Name 'nome'))
                }))
    }
    $firstOption = $null
    if ($options.Count -gt 0) { $firstOption = [string]$options[0]['Id'] }
    $presets = [string[]]@(Get-AkariObjectValue -InputObject $Tweak -Name 'Presets' -Default @())
    return (ConvertTo-AkariBindableItem -Property @{
            Id               = $id
            Nome             = $name
            Descricao        = $description
            OQueMuda         = Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $Tweak -Name 'oQueMuda'))
            ComoDesfazer     = Get-AkariText -Key ([string](Get-AkariObjectValue -InputObject $Tweak -Name 'comoDesfazer'))
            Categoria        = $category
            CategoriaNome    = Get-AkariText -Key ('categoria.tweak.' + $category)
            Tipo             = [string](Get-AkariObjectValue -InputObject $Tweak -Name 'tipo')
            TipoTag          = $tag
            Risco            = $risk
            RiscoRotulo      = Get-AkariText -Key ('risco.' + $risk)
            RequerReinicio   = [bool](Get-AkariObjectValue -InputObject $Tweak -Name 'reiniciar' -Default $false)
            Reversivel       = [bool](Get-AkariObjectValue -InputObject $Tweak -Name 'reversivel' -Default $false)
            Experimental     = [bool](Get-AkariObjectValue -InputObject $Tweak -Name 'experimental' -Default $false)
            Avancado         = [bool](Get-AkariObjectValue -InputObject $Tweak -Name 'avancado' -Default $false)
            Estado           = 'desconhecido'
            EstadoRotulo     = $null
            EstadoDica       = $null
            Selecionado      = $false
            Expandido        = $false
            TemOpcoes        = $options.Count -gt 0
            Opcoes           = $options
            OpcaoSelecionada = $firstOption
            OpcaoAtiva       = $null
            OpcaoAtivaNome   = $null
            Presets          = $presets
            Busca            = ConvertTo-AkariSearchText -Text ('{0} {1} {2}' -f $name, $description, $id)
            Tweak            = $Tweak
        })
}

function Test-AkariTweakBulkEligible {
    <#
    .SYNOPSIS
        Whether a row may be selected without the user touching it (preset, whole category):
        never high risk; whole-category selection also skips advanced and experimental items.
    .PARAMETER Row
        TweakRow.
    .PARAMETER Category
        Rule of "Selecionar categoria inteira" (skips avancado and experimental too).
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [object]$Row,

        [switch]$Category
    )
    if ([string]$Row['Risco'] -eq 'alto') { return $false }
    if ($Category -and ([bool]$Row['Avancado'] -or [bool]$Row['Experimental'])) { return $false }
    return $true
}

function Test-AkariTweakRowMatch {
    <#
    .SYNOPSIS
        Filter of the list: current category, risk, search text and preset filter.
    .PARAMETER Row
        TweakRow.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [object]$Row
    )
    if ($null -eq $Row) { return $false }
    $state = Get-AkariTweaksState
    if ([string]$Row['Categoria'] -ne [string]$state.Categoria) { return $false }
    if ($state.Risco -ne 'todos' -and [string]$Row['Risco'] -ne $state.Risco) { return $false }
    if ($state.Busca -and ([string]$Row['Busca']).IndexOf([string]$state.Busca, [System.StringComparison]::Ordinal) -lt 0) { return $false }
    if ($state.PresetFiltro -and $state.Preset -and @($Row['Presets']) -notcontains $state.Preset) { return $false }
    return $true
}

function Get-AkariTweakSelection {
    <#
    .SYNOPSIS
        Selected rows (every category), in manifest order.
    .OUTPUTS
        Akari.BindableItem[]
    #>
    [CmdletBinding()]
    param()
    foreach ($row in (Get-AkariTweaksState).Rows) {
        if ([bool]$row['Selecionado']) { $row }
    }
}

function Get-AkariTweakSummary {
    <#
    .SYNOPSIS
        Counters of the page: rows shown, selected in the category, eligible in the category,
        selected overall, restarts and reversible among the selected.
    .OUTPUTS
        PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    $state = Get-AkariTweaksState
    $shown = 0; $shownSelected = 0; $inCategory = 0; $categorySelected = 0; $eligible = 0; $eligibleSelected = 0
    $selected = 0; $reboot = 0; $reversible = 0
    foreach ($row in $state.Rows) {
        $isSelected = [bool]$row['Selecionado']
        if ($isSelected) {
            $selected++
            if ([bool]$row['RequerReinicio']) { $reboot++ }
            if ([bool]$row['Reversivel']) { $reversible++ }
        }
        if ([string]$row['Categoria'] -ne [string]$state.Categoria) { continue }
        $inCategory++
        if ($isSelected) { $categorySelected++ }
        if (Test-AkariTweakBulkEligible -Row $row -Category) {
            $eligible++
            if ($isSelected) { $eligibleSelected++ }
        }
        if (Test-AkariTweakRowMatch -Row $row) {
            $shown++
            if ($isSelected) { $shownSelected++ }
        }
    }
    $check = $false
    if ($categorySelected -gt 0) {
        $check = $null
        if ($eligible -gt 0 -and $eligibleSelected -eq $eligible) { $check = $true }
    }
    return [pscustomobject]@{
        Shown = $shown; ShownSelected = $shownSelected; InCategory = $inCategory; CategorySelected = $categorySelected; Eligible = $eligible
        Selected = $selected; Reboot = $reboot; Reversible = $reversible; CategoryCheck = $check
    }
}

function Sync-AkariTweaksSummary {
    <#
    .SYNOPSIS
        Refreshes the summary line, the hidden-items note, the whole-category check and the footer.
    .PARAMETER Summary
        Get-AkariTweakSummary already computed for this refresh (computed here when omitted).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Summary
    )
    $state = Get-AkariTweaksState
    $s = $Summary
    if ($null -eq $s) { $s = Get-AkariTweakSummary }
    $categoryName = ''
    if ($state.Categoria) { $categoryName = Get-AkariText -Key ('categoria.tweak.' + $state.Categoria) }
    $UI.Tweaks_Resumo.Text = Get-AkariText -Key 'tweaks.resumo' -Arguments @(
        $categoryName,
        (Get-AkariText -Key 'comum.itens' -Count $s.Shown),
        (Get-AkariText -Key 'comum.selecionados' -Count $s.ShownSelected))

    $hidden = @()
    if ($null -ne $state.Manifest -and $state.Categoria) {
        $hidden = @(@($state.Manifest.Tweaks) | Where-Object {
                $null -ne $_ -and -not [bool](Get-AkariObjectValue -InputObject $_ -Name 'Visivel' -Default $true) -and
                [string](Get-AkariObjectValue -InputObject $_ -Name 'categoria') -eq $state.Categoria
            })
    }
    if ($hidden.Count -gt 0) {
        $UI.Tweaks_Ocultos.Inlines.Clear()
        $UI.Tweaks_Ocultos.Inlines.Add([System.Windows.Documents.Run]::new((Get-AkariText -Key 'comum.separador')))
        $count = [System.Windows.Documents.Run]::new((Get-AkariText -Key 'tweaks.ocultos' -Count $hidden.Count))
        $count.TextDecorations = [System.Windows.TextDecorations]::Underline
        $UI.Tweaks_Ocultos.Inlines.Add($count)
        $lines = New-Object System.Collections.Generic.List[string]
        $lines.Add((Get-AkariText -Key 'tweaks.ocultos.titulo'))
        foreach ($t in $hidden) {
            $reasons = @(Get-AkariObjectValue -InputObject $t -Name 'Motivos' -Default @()) -join (Get-AkariText -Key 'comum.separador')
            $lines.Add((Get-AkariText -Key 'tweaks.ocultos.item' -Arguments @((Get-AkariText -Key ([string]$t.nome)), $reasons)))
        }
        $UI.Tweaks_Ocultos.ToolTip = ($lines.ToArray() -join [Environment]::NewLine)
        $UI.Tweaks_Ocultos.Visibility = [System.Windows.Visibility]::Visible
    } else {
        $UI.Tweaks_Ocultos.ToolTip = $null
        $UI.Tweaks_Ocultos.Visibility = [System.Windows.Visibility]::Collapsed
    }

    $state.Conferidos = Get-AkariTweaksSelectionKey
    $state.CategoryCheck = $s.CategoryCheck
    $UI.Tweaks_SelecionarCategoria.IsChecked = $s.CategoryCheck
    $UI.Tweaks_SelecionarCategoria.IsEnabled = ($s.Eligible -gt 0 -or $s.CategorySelected -gt 0)

    $UI.Tweaks_RodapeSelecionados.Text = [string]$s.Selected
    $UI.Tweaks_RodapeSelecionadosRotulo.Text = Get-AkariText -Key 'tweaks.rodape.selecionados' -Count $s.Selected
    $UI.Tweaks_RodapeReinicio.Text = [string]$s.Reboot
    $UI.Tweaks_RodapeReinicioRotulo.Text = Get-AkariText -Key 'tweaks.rodape.reinicio' -Count $s.Reboot
    $UI.Tweaks_Aplicar.IsEnabled = $s.Selected -gt 0
    $UI.Tweaks_Desfazer.IsEnabled = $s.Reversible -gt 0
}

function Invoke-AkariTweaksFilter {
    <#
    .SYNOPSIS
        Re-applies the list filter and refreshes the empty states and the summary.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariTweaksState
    if ($null -ne $state.View) { $state.View.Refresh() }
    $collapsed = [System.Windows.Visibility]::Collapsed
    $visible = [System.Windows.Visibility]::Visible
    $s = Get-AkariTweakSummary
    $hasRows = $state.Rows.Count -gt 0
    $UI.Tweaks_Vazio.Visibility = $collapsed
    if ($hasRows -and $s.Shown -eq 0) { $UI.Tweaks_Vazio.Visibility = $visible }
    Sync-AkariTweaksSummary -Summary $s
}

function Sync-AkariTweaksEmptyState {
    <#
    .SYNOPSIS
        Shows "loading" while the startup job imports the manifest, or the no-manifest state.
    .PARAMETER Loading
        The manifest is still being imported.
    #>
    [CmdletBinding()]
    param(
        [switch]$Loading
    )
    $state = Get-AkariTweaksState
    $collapsed = [System.Windows.Visibility]::Collapsed
    $visible = [System.Windows.Visibility]::Visible
    $UI.Tweaks_Carregando.Visibility = $collapsed
    $UI.Tweaks_SemManifesto.Visibility = $collapsed
    if ($state.Rows.Count -gt 0) { return }
    if ($Loading) { $UI.Tweaks_Carregando.Visibility = $visible }
    else { $UI.Tweaks_SemManifesto.Visibility = $visible }
}

function Test-AkariTweaksStartupRunning {
    <#
    .SYNOPSIS
        Whether the startup job (SystemInfo + manifest) is still running.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    if ($null -eq (Get-Command -Name Get-AkariAsyncJob -ErrorAction SilentlyContinue)) { return $false }
    try { return (@(Get-AkariAsyncJob -Name 'startup' -Running).Count -gt 0) } catch { return $false }
}

function Import-AkariTweaksRow {
    <#
    .SYNOPSIS
        (Re)builds the rows and the category chips from the imported manifest. Only visible
        tweaks become rows; nothing is selected.
    .OUTPUTS
        System.Boolean: $true when the manifest was available.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $state = Get-AkariTweaksState
    $manifest = $null
    try { $manifest = Get-AkariManifest } catch { $manifest = $null }
    $state.Rows.Clear()
    $state.Chips.Clear()
    $state.ById = @{}
    $state.Manifest = $manifest
    $state.Detected = $false
    if ($null -eq $manifest) {
        $state.Loaded = $null
        Sync-AkariTweaksEmptyState -Loading:(Test-AkariTweaksStartupRunning)
        Invoke-AkariTweaksFilter
        return $false
    }
    $state.Loaded = Get-AkariObjectValue -InputObject $manifest -Name 'Carregado'
    $counts = @{}
    foreach ($t in @($manifest.Tweaks)) {
        if ($null -eq $t -or -not [bool](Get-AkariObjectValue -InputObject $t -Name 'Visivel' -Default $true)) { continue }
        $row = ConvertTo-AkariTweakRow -Tweak $t
        $state.Rows.Add($row)
        $state.ById[[string]$row['Id']] = $row
        $c = [string]$row['Categoria']
        if ($counts.ContainsKey($c)) { $counts[$c]++ } else { $counts[$c] = 1 }
    }
    $categories = @(@(Get-AkariObjectValue -InputObject $manifest -Name 'Categorias' -Default @()) | Where-Object { $counts.ContainsKey([string]$_) })
    if ($categories -notcontains $state.Categoria) {
        $state.Categoria = $null
        if ($categories.Count -gt 0) { $state.Categoria = [string]$categories[0] }
    }
    foreach ($c in $categories) {
        $state.Chips.Add((ConvertTo-AkariBindableItem -Property @{
                    Id = [string]$c; Nome = Get-AkariText -Key ('categoria.tweak.' + $c); Contagem = [int]$counts[[string]$c]
                    Selecionado = ([string]$c -eq $state.Categoria)
                }))
    }
    Sync-AkariTweaksEmptyState
    if ($state.PendingPreset) {
        $pending = $state.PendingPreset
        $state.PendingPreset = $null
        Select-AkariTweaksPreset -PresetId $pending
    } else {
        Sync-AkariTweaksPresetControl
        Invoke-AkariTweaksFilter
    }
    return $true
}

function Select-AkariTweaksCategory {
    <#
    .SYNOPSIS
        Shows one category (chip) and refreshes the list.
    .PARAMETER Id
        Category id.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Id
    )
    $state = Get-AkariTweaksState
    $state.Categoria = $Id
    foreach ($chip in $state.Chips) { $chip['Selecionado'] = ([string]$chip['Id'] -eq $Id) }
    Invoke-AkariTweaksFilter
}

function Select-AkariTweaksRisk {
    <#
    .SYNOPSIS
        Risk filter (segmented control).
    .PARAMETER Risco
        todos, baixo, medio or alto.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('todos', 'baixo', 'medio', 'alto')]
        [string]$Risco
    )
    $state = Get-AkariTweaksState
    $state.Risco = $Risco
    $map = @{ todos = $UI.Tweaks_RiscoTodos; baixo = $UI.Tweaks_RiscoBaixo; medio = $UI.Tweaks_RiscoMedio; alto = $UI.Tweaks_RiscoAlto }
    foreach ($k in $map.Keys) { $map[$k].IsChecked = ($k -eq $Risco) }
    Invoke-AkariTweaksFilter
}

function Invoke-AkariTweaksSearch {
    <#
    .SYNOPSIS
        Debounce tick of the search box: stores the normalized text and filters.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariTweaksState
    if ($null -ne $state.Timer) { $state.Timer.Stop() }
    $state.Busca = ConvertTo-AkariSearchText -Text ([string]$UI.Tweaks_Busca.Text)
    Invoke-AkariTweaksFilter
}

function Request-AkariTweaksSearch {
    <#
    .SYNOPSIS
        TextChanged of the search box: restarts the 150 ms debounce.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariTweaksState
    if ($null -eq $state.Timer) { Invoke-AkariTweaksSearch; return }
    $state.Timer.Stop()
    $state.Timer.Start()
}

function Clear-AkariTweaksFilter {
    <#
    .SYNOPSIS
        "Limpar filtros": empty search, risk Todos and preset filter off.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariTweaksState
    $UI.Tweaks_Busca.Text = ''
    if ($null -ne $state.Timer) { $state.Timer.Stop() }
    $state.Busca = ''
    $state.PresetFiltro = $false
    Sync-AkariTweaksPresetControl
    Select-AkariTweaksRisk -Risco 'todos'
}

function Switch-AkariTweaksCategorySelection {
    <#
    .SYNOPSIS
        "Selecionar categoria inteira": everything eligible selected -> clears the category;
        otherwise selects every eligible row (never high risk, advanced or experimental).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariTweaksState
    if ($state.Preset) {
        # Editing the selection by hand turns a loaded preset into a manual selection
        $state.Preset = $null
        $state.PresetFiltro = $false
        Sync-AkariTweaksPresetControl
    }
    $clear = $state.CategoryCheck -eq $true
    foreach ($row in $state.Rows) {
        if ([string]$row['Categoria'] -ne [string]$state.Categoria) { continue }
        if ($clear) { $row['Selecionado'] = $false }
        elseif (Test-AkariTweakBulkEligible -Row $row -Category) { $row['Selecionado'] = $true }
    }
    Invoke-AkariTweaksFilter
}

function Clear-AkariTweakSelection {
    <#
    .SYNOPSIS
        Unselects every row and collapses the details.
    #>
    [CmdletBinding()]
    param()
    foreach ($row in (Get-AkariTweaksState).Rows) {
        $row['Selecionado'] = $false
        $row['Expandido'] = $false
    }
}

function Sync-AkariTweaksPresetControl {
    <#
    .SYNOPSIS
        Shows the preset filter and "Sair do preset" only while a preset is loaded.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariTweaksState
    $mode = [System.Windows.Visibility]::Collapsed
    if ($state.Preset) {
        $mode = [System.Windows.Visibility]::Visible
        $UI.Tweaks_PresetFiltro.Content = Get-AkariText -Key 'tweaks.preset.filtro' -Arguments @((Get-AkariText -Key ('preset.{0}.nome' -f $state.Preset)))
    } else {
        $state.PresetFiltro = $false
    }
    $UI.Tweaks_PresetFiltro.IsChecked = [bool]$state.PresetFiltro
    $UI.Tweaks_PresetFiltro.Visibility = $mode
    $UI.Tweaks_PresetSair.Visibility = $mode
}

function Select-AkariTweaksPreset {
    <#
    .SYNOPSIS
        Loads a preset for review (nothing is applied): selects its visible items except
        high-risk ones, turns the preset filter on and shows the first category with items.
    .PARAMETER PresetId
        seguro, gamer or extremo.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('seguro', 'gamer', 'extremo')]
        [string]$PresetId
    )
    $state = Get-AkariTweaksState
    if ($state.Rows.Count -eq 0) { $state.PendingPreset = $PresetId; return }
    Clear-AkariTweakSelection
    $first = $null
    foreach ($row in $state.Rows) {
        if (@($row['Presets']) -notcontains $PresetId) { continue }
        if ($null -eq $first) { $first = [string]$row['Categoria'] }
        if (Test-AkariTweakBulkEligible -Row $row) { $row['Selecionado'] = $true }
    }
    $state.Preset = $PresetId
    $state.PresetFiltro = $true
    if ($null -ne $first -and $first -ne $state.Categoria) {
        $state.Categoria = $first
        foreach ($chip in $state.Chips) { $chip['Selecionado'] = ([string]$chip['Id'] -eq $first) }
    }
    Sync-AkariTweaksPresetControl
    Invoke-AkariTweaksFilter
}

function Clear-AkariTweaksPreset {
    <#
    .SYNOPSIS
        "Sair do preset": keeps the selection, drops the preset (manual selection) and its filter.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariTweaksState
    $state.Preset = $null
    $state.PresetFiltro = $false
    Sync-AkariTweaksPresetControl
    Invoke-AkariTweaksFilter
}

function Invoke-AkariTweaksAction {
    <#
    .SYNOPSIS
        Footer buttons: Apply (every selected) or Undo (selected reversible) through
        Invoke-AkariApplyFlow (ConfirmApply, restore point, progress, result).
    .PARAMETER Action
        Apply or Undo.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Apply', 'Undo')]
        [string]$Action
    )
    $state = Get-AkariTweaksState
    $rows = @(Get-AkariTweakSelection)
    if ($Action -eq 'Undo') { $rows = @($rows | Where-Object { [bool]$_['Reversivel'] }) }
    if ($rows.Count -eq 0) { return }
    $items = @($rows | ForEach-Object { $_['Tweak'] })
    $flow = @{ Items = $items; Action = $Action; Source = 'tweaks' }
    if ($Action -eq 'Apply') {
        $options = @{}
        foreach ($row in $rows) {
            if ([bool]$row['TemOpcoes'] -and $row['OpcaoSelecionada']) { $options[[string]$row['Id']] = [string]$row['OpcaoSelecionada'] }
        }
        if ($options.Count -gt 0) { $flow.Opcoes = $options }
        if ($state.Preset) { $flow.Preset = [string]$state.Preset }
    }
    Invoke-AkariApplyFlow @flow
}

function Sync-AkariTweakRowState {
    <#
    .SYNOPSIS
        Writes a detected state (TweakState) into its row.
    .PARAMETER Row
        TweakRow.
    .PARAMETER State
        { Id; Estado; Fonte; OpcaoAtiva; Detalhes } or $null (= detectando).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Row,

        [AllowNull()]
        [object]$State
    )
    $estado = 'detectando'
    $fonte = $null
    $active = $null
    if ($null -ne $State) {
        $estado = [string](Get-AkariObjectValue -InputObject $State -Name 'Estado' -Default 'desconhecido')
        if (@('aplicado', 'nao-aplicado', 'parcial', 'desconhecido') -notcontains $estado) { $estado = 'desconhecido' }
        $fonte = [string](Get-AkariObjectValue -InputObject $State -Name 'Fonte' -Default '')
        $active = Get-AkariObjectValue -InputObject $State -Name 'OpcaoAtiva'
    }
    $text = Get-AkariTweakStateText -Estado $estado -Fonte $fonte
    $Row['Estado'] = $estado
    $Row['EstadoRotulo'] = $text.Rotulo
    $Row['EstadoDica'] = $text.Dica
    if (-not [bool]$Row['TemOpcoes']) { return }
    $activeOption = $null
    if ($active) { $activeOption = @($Row['Opcoes'] | Where-Object { [string]$_['Id'] -eq [string]$active }) | Select-Object -First 1 }
    $Row['OpcaoAtiva'] = $null
    $Row['OpcaoAtivaNome'] = $null
    if ($null -ne $activeOption) {
        $Row['OpcaoAtiva'] = [string]$activeOption['Id']
        $Row['OpcaoAtivaNome'] = Get-AkariText -Key 'tweaks.opcao.ativa' -Arguments @([string]$activeOption['Nome'])
        if (-not [bool]$Row['Selecionado']) { $Row['OpcaoSelecionada'] = [string]$activeOption['Id'] }
    } elseif ($estado -eq 'nao-aplicado') {
        $Row['OpcaoAtivaNome'] = Get-AkariText -Key 'tweaks.opcao.nenhuma'
    }
}

function Invoke-AkariTweaksDetection {
    <#
    .SYNOPSIS
        Detects the state of every row in a worker job (never on the UI thread); each state
        comes back through the queue (OnProgress) and updates its row. A running detection
        is replaced.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariTweaksState
    if ($state.Rows.Count -eq 0) { return }
    $previous = $state.DetectHandle
    if ($null -ne $previous -and [string](Get-AkariObjectValue -InputObject $previous -Name 'State') -eq 'Running') {
        try { Stop-AkariAsync -Handle $previous } catch { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
    }
    $state.DetectId = $null
    $state.DetectHandle = $null
    foreach ($row in $state.Rows) { Sync-AkariTweakRowState -Row $row -State $null }
    $tweaks = @($state.Rows | ForEach-Object { $_['Tweak'] })
    try {
        $handle = Invoke-AkariAsync -Name 'tweaks-detect' -Arguments @{ Tweaks = $tweaks } -ScriptBlock {
            param($Job, $Arguments)
            foreach ($t in @($Arguments.Tweaks)) {
                if (Test-AkariAsyncCancel -Job $Job) { break }
                $s = $null
                try { $s = @(Get-AkariTweakState -Tweak @($t) -Job $Job) | Select-Object -First 1 } catch { $s = $null }
                if ($null -eq $s) { $s = [pscustomobject]@{ Id = [string]$t.id; Estado = 'desconhecido'; Fonte = 'nenhuma'; OpcaoAtiva = $null; Detalhes = @() } }
                Send-AkariAsyncProgress -Job $Job -Data $s
            }
        } -OnProgress { param($Data, $Handle) Receive-AkariTweaksDetection -Data $Data -Handle $Handle } `
            -OnDone { param($Result, $Handle) Complete-AkariTweaksDetection -Result $Result -Handle $Handle }
    } catch {
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
        foreach ($row in $state.Rows) { Sync-AkariTweakRowState -Row $row -State ([pscustomobject]@{ Estado = 'desconhecido' }) }
        return
    }
    $state.DetectHandle = $handle
    $state.DetectId = [string]$handle.Id
    $UI.Tweaks_Detectando.Visibility = [System.Windows.Visibility]::Visible
}

function Receive-AkariTweaksDetection {
    <#
    .SYNOPSIS
        OnProgress of the detection job: one TweakState per message.
    .PARAMETER Data
        TweakState.
    .PARAMETER Handle
        Job handle (messages of a replaced detection are ignored).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Data,

        [AllowNull()]
        [object]$Handle
    )
    $state = Get-AkariTweaksState
    if ($null -ne $Handle -and [string](Get-AkariObjectValue -InputObject $Handle -Name 'Id') -ne [string]$state.DetectId) { return }
    $id = [string](Get-AkariObjectValue -InputObject $Data -Name 'Id' -Default '')
    if (-not $id -or -not $state.ById.ContainsKey($id)) { return }
    Sync-AkariTweakRowState -Row $state.ById[$id] -State $Data
}

function Complete-AkariTweaksDetection {
    <#
    .SYNOPSIS
        OnDone of the detection job: rows without an answer become desconhecido.
    .PARAMETER Result
        Async result { Status; Error }.
    .PARAMETER Handle
        Job handle.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Result,

        [AllowNull()]
        [object]$Handle
    )
    $state = Get-AkariTweaksState
    if ($null -ne $Handle -and [string](Get-AkariObjectValue -InputObject $Handle -Name 'Id') -ne [string]$state.DetectId) { return }
    $state.DetectId = $null
    $state.DetectHandle = $null
    $state.Detected = $true
    $UI.Tweaks_Detectando.Visibility = [System.Windows.Visibility]::Collapsed
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Failed') {
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @([string](Get-AkariObjectValue -InputObject $Result -Name 'Error' -Default '')))
    }
    foreach ($row in $state.Rows) {
        if ([string]$row['Estado'] -eq 'detectando') { Sync-AkariTweakRowState -Row $row -State ([pscustomobject]@{ Estado = 'desconhecido' }) }
    }
}

function Invoke-AkariTweaksListClick {
    <#
    .SYNOPSIS
        Single click handler of the list (22.6): Uid selecionar (toggle) or expandir (i).
    .PARAMETER Source
        OriginalSource of the routed Click.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Source
    )
    if ($null -eq $Source -or $Source -isnot [System.Windows.FrameworkElement]) { return }
    $row = $Source.DataContext
    if ($null -eq $row) { return }
    switch ([string]$Source.Uid) {
        'selecionar' {
            # Editing the selection by hand turns a loaded preset into a manual selection
            if ((Get-AkariTweaksState).Preset) { Clear-AkariTweaksPreset } else { Sync-AkariTweaksSummary }
        }
        'expandir' { $row['Expandido'] = -not [bool]$row['Expandido'] }
    }
}

function Invoke-AkariTweaksChipClick {
    <#
    .SYNOPSIS
        Checked handler of the category chips (Uid categoria); the current category is ignored
        (the code itself checks its chip).
    .PARAMETER Source
        OriginalSource of the routed event.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Source
    )
    if ($null -eq $Source -or $Source -isnot [System.Windows.FrameworkElement] -or [string]$Source.Uid -ne 'categoria') { return }
    $chip = $Source.DataContext
    if ($null -eq $chip -or [string]$chip['Id'] -eq [string](Get-AkariTweaksState).Categoria) { return }
    Select-AkariTweaksCategory -Id ([string]$chip['Id'])
}

function Get-AkariTweaksSelectionKey {
    <#
    .SYNOPSIS
        Ids of the selected rows in one string, to tell whether the selection changed.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $ids = New-Object System.Collections.Generic.List[string]
    foreach ($row in (Get-AkariTweaksState).Rows) { if ($row['Selecionado']) { $ids.Add([string]$row['Id']) } }
    return ($ids -join '|')
}

function Request-AkariTweaksSelectionCheck {
    <#
    .SYNOPSIS
        Checked/Unchecked of a row toggle. Rows entering the view and selections made by code
        raise it too, so nothing is decided here: one check is queued for after the current work.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariTweaksState
    if ($state.Conferindo) { return }
    $state.Conferindo = $true
    Invoke-AkariUiLater -ScriptBlock { Update-AkariTweaksSelection }
}

function Update-AkariTweaksSelection {
    <#
    .SYNOPSIS
        Refreshes the footer when the selected rows are not the ones last shown: a toggle changed
        without a Click (Narrator). Drops a loaded preset, like a click does.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $state = Get-AkariTweaksState
    $state.Conferindo = $false
    if ((Get-AkariTweaksSelectionKey) -ceq $state.Conferidos -or -not $PSCmdlet.ShouldProcess('tweaks', 'Refresh the summary')) { return }
    if ($state.Preset) { Clear-AkariTweaksPreset } else { Sync-AkariTweaksSummary }
}

function Sync-AkariTweaksLayout {
    <#
    .SYNOPSIS
        Responsive layout: the search box is 200 px when the page is narrow (900 px window).
    .PARAMETER Width
        Page width (DIPs).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [double]$Width
    )
    $target = 240
    if ($Width -lt 860) { $target = 200 }
    if ($UI.Tweaks_Busca.Width -ne $target) { $UI.Tweaks_Busca.Width = $target }
}

function Initialize-AkariTweaksPage {
    <#
    .SYNOPSIS
        First navigation: loads Tweaks.xaml, creates the collections and wires the events.
    .OUTPUTS
        The page root (Tweaks_Root).
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $script:AkariTweaks = $null
    $state = Get-AkariTweaksState
    $root = Import-AkariXaml -Path (Join-Path (Get-AkariPath -Name Src) 'ui\pages\Tweaks.xaml')
    $state.Root = $root

    $UI.Tweaks_Lista.ItemsSource = $state.Rows
    $UI.Tweaks_Chips.ItemsSource = $state.Chips
    $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($state.Rows)
    $view.Filter = [Predicate[object]] { param($i) Test-AkariTweakRowMatch -Row $i }
    $state.View = $view

    $timer = [System.Windows.Threading.DispatcherTimer]::new()
    $timer.Interval = [TimeSpan]::FromMilliseconds(150)
    $timer.Add_Tick({ param($s) $s.Stop(); Invoke-AkariTweaksSearch })
    $state.Timer = $timer

    $UI.Tweaks_Busca.Add_TextChanged({ Request-AkariTweaksSearch })
    foreach ($segment in @($UI.Tweaks_RiscoTodos, $UI.Tweaks_RiscoBaixo, $UI.Tweaks_RiscoMedio, $UI.Tweaks_RiscoAlto)) {
        $segment.Add_Checked({ param($s) if ([string]$s.Uid -ne (Get-AkariTweaksState).Risco) { Select-AkariTweaksRisk -Risco ([string]$s.Uid) } })
    }
    # Checked/Unchecked instead of Click: Narrator (UI Automation) changes IsChecked without a Click
    $click = [System.Windows.Controls.Primitives.ButtonBase]::ClickEvent
    $checked = [System.Windows.Controls.Primitives.ToggleButton]::CheckedEvent
    $unchecked = [System.Windows.Controls.Primitives.ToggleButton]::UncheckedEvent
    $UI.Tweaks_Lista.AddHandler($click, [System.Windows.RoutedEventHandler] { Invoke-AkariTweaksListClick -Source $args[1].OriginalSource }, $true)
    foreach ($routed in @($checked, $unchecked)) {
        $UI.Tweaks_Lista.AddHandler($routed, [System.Windows.RoutedEventHandler] { Request-AkariTweaksSelectionCheck }, $true)
    }
    $UI.Tweaks_Chips.AddHandler($checked, [System.Windows.RoutedEventHandler] { Invoke-AkariTweaksChipClick -Source $args[1].OriginalSource }, $true)
    $UI.Tweaks_ChipsScroll.Add_PreviewMouseWheel({
            param($s, $e)
            if ($s.ScrollableWidth -le 0) { return }
            $s.ScrollToHorizontalOffset($s.HorizontalOffset - $e.Delta)
            $e.Handled = $true
        })
    $category = { param($s) if ($s.IsChecked -ne (Get-AkariTweaksState).CategoryCheck) { Switch-AkariTweaksCategorySelection } }
    $UI.Tweaks_SelecionarCategoria.Add_Checked($category)
    $UI.Tweaks_SelecionarCategoria.Add_Unchecked($category)
    $presetFilter = {
        param($s)
        $state = Get-AkariTweaksState
        if ([bool]$s.IsChecked -eq [bool]$state.PresetFiltro) { return }
        $state.PresetFiltro = [bool]$s.IsChecked
        Invoke-AkariTweaksFilter
    }
    $UI.Tweaks_PresetFiltro.Add_Checked($presetFilter)
    $UI.Tweaks_PresetFiltro.Add_Unchecked($presetFilter)
    $UI.Tweaks_PresetSair.Add_Click({ Clear-AkariTweaksPreset })
    $UI.Tweaks_LimparFiltros.Add_Click({ Clear-AkariTweaksFilter })
    $UI.Tweaks_Aplicar.Add_Click({ Invoke-AkariTweaksAction -Action Apply })
    $UI.Tweaks_Desfazer.Add_Click({ Invoke-AkariTweaksAction -Action Undo })
    $root.Add_SizeChanged({ param($s) Sync-AkariTweaksLayout -Width $s.ActualWidth })

    [void](Import-AkariTweaksRow)
    return $root
}

function Enter-AkariTweaksPage {
    <#
    .SYNOPSIS
        The page becomes visible: the first time starts the state detection. -Parameter
        @{ Preset = 'extremo' } loads a preset for review (Painel "Revisar"); nothing is applied.
    .PARAMETER Parameter
        Optional @{ Preset = seguro|gamer|extremo }.
    #>
    [CmdletBinding()]
    param(
        [hashtable]$Parameter
    )
    $state = Get-AkariTweaksState
    if (-not $state.Entered) {
        $state.Entered = $true
        if ($state.Rows.Count -gt 0 -and -not $state.Detected -and -not $state.DetectId) { Invoke-AkariTweaksDetection }
    }
    if ($null -ne $Parameter -and $Parameter.ContainsKey('Preset') -and @('seguro', 'gamer', 'extremo') -contains [string]$Parameter.Preset) {
        Select-AkariTweaksPreset -PresetId ([string]$Parameter.Preset)
    }
}

function Exit-AkariTweaksPage {
    <#
    .SYNOPSIS
        The page is hidden: stops the search debounce (a pending search is applied now).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariTweaksState
    if ($null -ne $state.Timer -and $state.Timer.IsEnabled) { Invoke-AkariTweaksSearch }
}

function Sync-AkariTweaksPage {
    <#
    .SYNOPSIS
        After a flow or the manifest import: rebuilds the rows when the manifest changed,
        otherwise clears the selection and the preset; then detects the states again.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariTweaksState
    $manifest = $null
    try { $manifest = Get-AkariManifest } catch { $manifest = $null }
    $loaded = $null
    if ($null -ne $manifest) { $loaded = Get-AkariObjectValue -InputObject $manifest -Name 'Carregado' }
    if ($null -eq $manifest -or $state.Rows.Count -eq 0 -or -not [object]::Equals($loaded, $state.Loaded)) {
        [void](Import-AkariTweaksRow)
    } else {
        Clear-AkariTweakSelection
        $state.Preset = $null
        $state.PresetFiltro = $false
        Sync-AkariTweaksPresetControl
        Invoke-AkariTweaksFilter
    }
    if ($state.Entered) { Invoke-AkariTweaksDetection }
}
