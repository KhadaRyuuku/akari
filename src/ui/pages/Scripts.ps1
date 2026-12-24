#Requires -Version 5.1
# Akari Optimizer v5 - src/ui/pages/Scripts.ps1 (owner: UI-Pages)
# Scripts page controller: section chips (Scripts, Manutencao, Atalhos do Windows), the
# list of scripts.json items, the read-only viewer, the footer of the selected script and
# the grid of Windows shortcuts (atalhos.json).
# Contract: docs/ARCHITECTURE.md sections 12.2, 15 and 22. Only defines functions.
# Running a script only goes through Invoke-AkariScriptFlow (Flows.ps1). Shortcuts open
# by absolute path after the same validation the manifest does.

function Get-AkariScriptsState {
    <#
    .SYNOPSIS
        Returns the Scripts page state hashtable (script scope), creating it on first use.
    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $var = Get-Variable -Name 'AkariScripts' -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $var -or $null -eq $var.Value) {
        $script:AkariScripts = @{
            Root        = $null
            Rows        = @()
            AtalhoRows  = @()
            Lista       = $null
            Atalhos     = $null
            Secao       = 'scripts'
            Selecionado = @{}
            Atual       = $null
            Code        = @{}
        }
    }
    return $script:AkariScripts
}

# ---------------------------------------------------------------- rows (pure)

function Get-AkariScriptsNote {
    <#
    .SYNOPSIS
        Footer note of a script: its nota key or, without one, "Sem reinicio . nao reversivel".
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
    $key = [string](Get-AkariObjectValue -InputObject $Script -Name 'nota' -Default '')
    if ($key) { return (Get-AkariText -Key $key) }
    if ([bool](Get-AkariObjectValue -InputObject $Script -Name 'reiniciar' -Default $false)) { $reboot = Get-AkariText -Key 'scripts.nota.exigeReinicio' }
    else { $reboot = Get-AkariText -Key 'scripts.nota.semReinicio' }
    if ([bool](Get-AkariObjectValue -InputObject $Script -Name 'reversivel' -Default $false)) { $undo = Get-AkariText -Key 'scripts.nota.reversivel' }
    else { $undo = Get-AkariText -Key 'scripts.nota.naoReversivel' }
    return ($reboot + (Get-AkariText -Key 'comum.separador') + $undo)
}

function ConvertTo-AkariScriptRow {
    <#
    .SYNOPSIS
        ScriptRow (ARCHITECTURE 12.2) of a scripts.json item.
    .DESCRIPTION
        Titulo = the nome key or, without one, the file name (TituloArquivo = $true: the card
        shows it in mono, as the design does). Caminho = the resolved asset path ('' when it
        cannot be resolved). Linhas and Info are filled when the script is opened in the viewer.
    .PARAMETER Script
        scripts.json item (manifest object).
    .OUTPUTS
        BindableItem
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Script
    )
    $arquivo = [string](Get-AkariObjectValue -InputObject $Script -Name 'arquivo' -Default '')
    $file = [System.IO.Path]::GetFileName($arquivo)
    $nomeKey = [string](Get-AkariObjectValue -InputObject $Script -Name 'nome' -Default '')
    $titulo = $file
    if ($nomeKey) { $titulo = Get-AkariText -Key $nomeKey }
    $descKey = [string](Get-AkariObjectValue -InputObject $Script -Name 'descricao' -Default '')
    $descricao = ''
    if ($descKey) { $descricao = Get-AkariText -Key $descKey }
    $risco = [string](Get-AkariObjectValue -InputObject $Script -Name 'risco' -Default 'baixo')
    if (@('baixo', 'medio', 'alto') -notcontains $risco) { $risco = 'baixo' }
    $tipo = [System.IO.Path]::GetExtension($file).TrimStart('.').ToLowerInvariant()
    if ($tipo -eq 'cmd') { $tipo = 'bat' }
    $argumentos = (@(Get-AkariObjectValue -InputObject $Script -Name 'argumentos' -Default @()) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ }) -join ' '
    $caminho = ''
    if ($arquivo) {
        try { $caminho = [string](Resolve-AkariAssetPath -RelativePath $arquivo) }
        catch { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
    }
    return (ConvertTo-AkariBindableItem -Property @{
            Id               = [string](Get-AkariObjectValue -InputObject $Script -Name 'id' -Default '')
            Arquivo          = $file
            Titulo           = $titulo
            TituloArquivo    = (-not $nomeKey)
            Descricao        = $descricao
            Nota             = (Get-AkariScriptsNote -Script $Script)
            Risco            = $risco
            RiscoRotulo      = (Get-AkariText -Key ('risco.' + $risco))
            RiscoRotuloLongo = (Get-AkariText -Key ('risco.rotulo.' + $risco))
            Tipo             = $tipo
            Argumentos       = $argumentos
            Reiniciar        = [bool](Get-AkariObjectValue -InputObject $Script -Name 'reiniciar' -Default $false)
            Reversivel       = [bool](Get-AkariObjectValue -InputObject $Script -Name 'reversivel' -Default $false)
            Secao            = [string](Get-AkariObjectValue -InputObject $Script -Name 'secao' -Default 'scripts')
            Caminho          = $caminho
            Linhas           = 0
            Info             = ''
            Selecionado      = $false
            Script           = $Script
        })
}

function ConvertTo-AkariAtalhoRow {
    <#
    .SYNOPSIS
        AtalhoRow (ARCHITECTURE 12.2) of an atalhos.json item: Id, Nome, Icone (glyph), Atalho (ref).
    .PARAMETER Atalho
        atalhos.json item (manifest object).
    .OUTPUTS
        BindableItem
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Atalho
    )
    $icone = ''
    $hex = [string](Get-AkariObjectValue -InputObject $Atalho -Name 'icone' -Default '')
    if ($hex -cmatch '^[0-9A-F]{4}\z') { $icone = [string][char][System.Convert]::ToInt32($hex, 16) }
    $nomeKey = [string](Get-AkariObjectValue -InputObject $Atalho -Name 'nome' -Default '')
    $nome = [string](Get-AkariObjectValue -InputObject $Atalho -Name 'id' -Default '')
    if ($nomeKey) { $nome = Get-AkariText -Key $nomeKey }
    return (ConvertTo-AkariBindableItem -Property @{
            Id     = [string](Get-AkariObjectValue -InputObject $Atalho -Name 'id' -Default '')
            Nome   = $nome
            Icone  = $icone
            Atalho = $Atalho
        })
}

function Get-AkariScriptsLineClass {
    <#
    .SYNOPSIS
        Color class of a viewer line: comentario, eco, comando or texto.
    .PARAMETER Text
        Line text.
    .PARAMETER Tipo
        ps1 or bat.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyString()]
        [string]$Text,

        [ValidateSet('ps1', 'bat')]
        [string]$Tipo = 'ps1'
    )
    $s = $Text.Trim()
    if (-not $s) { return 'texto' }
    if ($Tipo -eq 'bat') {
        if ($s -match '^(::|rem(\s|$))') { return 'comentario' }
        if ($s -match '^@?echo(\.|\s|$)') { return 'eco' }
        if ($s -match '^@?(del|erase|rd|rmdir|md|mkdir|for|if|set|setlocal|endlocal|exit|goto|call|start|taskkill|netsh|ipconfig|reg|sc|net|powercfg|bcdedit|dism|sfc|cd|pushd|popd|copy|xcopy|robocopy|move|timeout|wmic|powershell|cmd)(\s|$)') { return 'comando' }
        return 'texto'
    }
    if ($s.StartsWith('#')) { return 'comentario' }
    if ($s -match '^(Write-(Host|Output|Verbose|Warning|Information))\b') { return 'eco' }
    if ($s -match '^(\$|\[|\.\s|&\s)' -or $s -match '^[A-Za-z]+-[A-Za-z]+\b' -or
        $s -match '^(foreach|for|if|elseif|else|while|do|try|catch|finally|function|param|return|exit|switch|throw|break|continue|trap)\b') { return 'comando' }
    return 'texto'
}

function ConvertTo-AkariScriptsCodeLine {
    <#
    .SYNOPSIS
        CodeLine rows (Numero, Texto, Classe) of a script file; ps1 block comments are
        comentario from the opening line to the closing one.
    .PARAMETER Line
        Lines of the file.
    .PARAMETER Tipo
        ps1 or bat.
    .OUTPUTS
        System.Object[] of BindableItem
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [AllowNull()]
        [string[]]$Line = @(),

        [ValidateSet('ps1', 'bat')]
        [string]$Tipo = 'ps1'
    )
    $rows = New-Object System.Collections.Generic.List[object]
    $inBlock = $false
    $n = 0
    foreach ($l in @($Line)) {
        $n++
        $text = ([string]$l).Replace("`t", '    ')
        $trim = $text.Trim()
        $classe = 'texto'
        if ($Tipo -eq 'ps1' -and ($inBlock -or $trim.StartsWith('<#'))) {
            $classe = 'comentario'
            $inBlock = -not $trim.EndsWith('#>')
        } else {
            $classe = Get-AkariScriptsLineClass -Text $text -Tipo $Tipo
        }
        $shown = $text
        if (-not $shown) { $shown = ' ' }
        $rows.Add((ConvertTo-AkariBindableItem -Property @{ Numero = [string]$n; Texto = $shown; Classe = $classe }))
    }
    return , $rows.ToArray()
}

function Format-AkariScriptsViewerInfo {
    <#
    .SYNOPSIS
        Viewer header text: "somente leitura . N linhas" (+ " . argumentos: ...").
    .PARAMETER Linhas
        Number of lines.
    .PARAMETER Argumentos
        Arguments of the item ('' = none).
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [int]$Linhas = 0,

        [AllowEmptyString()]
        [string]$Argumentos = ''
    )
    $text = Get-AkariText -Key 'scripts.visualizador.linhas' -Count $Linhas
    if ($Argumentos) { $text += (Get-AkariText -Key 'comum.separador') + (Get-AkariText -Key 'scripts.visualizador.argumentos' -Arguments @($Argumentos)) }
    return $text
}

function Resolve-AkariAtalhoCommand {
    <#
    .SYNOPSIS
        What Start-Process opens for a shortcut, validated again (defense in depth, 22.1.5).
    .DESCRIPTION
        The target goes through the same allowlist as the manifest (Get-AkariAtalhoTargetError):
        uri only ms-settings:<page> or windowsdefender:; comando only a .msc/.cpl name or a
        program of the allowlist with its own argument rule. A command is resolved to its
        absolute path in %SystemRoot%\System32 and must exist there (control.exe: the .cpl too).
        Anything else throws: nothing from the manifest reaches Start-Process unchecked.
    .PARAMETER Atalho
        atalhos.json item.
    .OUTPUTS
        PSCustomObject { FilePath; Arguments ('' = none) }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [object]$Atalho
    )
    $tipo = Get-AkariObjectValue -InputObject $Atalho -Name 'tipo'
    $alvo = Get-AkariObjectValue -InputObject $Atalho -Name 'alvo'
    $argsValue = Get-AkariObjectValue -InputObject $Atalho -Name 'argumentos'
    $problem = Get-AkariAtalhoTargetError -Tipo $tipo -Alvo $alvo -Argumentos $argsValue
    if ($problem) { throw [System.ArgumentException]::new(("{0}: '{1}' '{2}'" -f $problem, $alvo, $argsValue)) }
    if ($tipo -ceq 'uri') { return [pscustomobject]@{ FilePath = [string]$alvo; Arguments = '' } }
    $system32 = [Environment]::SystemDirectory
    $full = Join-Path $system32 ([string]$alvo)
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw [System.IO.FileNotFoundException]::new($full) }
    $arguments = ''
    if ($null -ne $argsValue) {
        $arguments = [string]$argsValue
        if ([string]$alvo -eq 'control.exe') {
            $cpl = Join-Path $system32 $arguments
            if (-not (Test-Path -LiteralPath $cpl -PathType Leaf)) { throw [System.IO.FileNotFoundException]::new($cpl) }
        }
    }
    return [pscustomobject]@{ FilePath = $full; Arguments = $arguments }
}

# ---------------------------------------------------------------- actions

function Open-AkariAtalho {
    <#
    .SYNOPSIS
        Opens a Windows shortcut (settings page or system tool). Changes nothing by itself,
        so it also opens in -DryRun. Failure: AVISO in the log and the scripts.atalhos.erro toast.
    .PARAMETER Row
        AtalhoRow.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Row
    )
    $nome = [string]$Row['Nome']
    try {
        $cmd = Resolve-AkariAtalhoCommand -Atalho $Row['Atalho']
        Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.atalho' -Arguments @($nome))
        if ($cmd.Arguments) { Start-Process -FilePath $cmd.FilePath -ArgumentList $cmd.Arguments -ErrorAction Stop }
        else { Start-Process -FilePath $cmd.FilePath -ErrorAction Stop }
    } catch {
        $text = Get-AkariText -Key 'scripts.atalhos.erro' -Arguments @($nome)
        Write-AkariLog -Level AVISO -Message ($text + (Get-AkariText -Key 'comum.separador') + $_.Exception.Message)
        Show-AkariToast -Text $text
    }
}

function Invoke-AkariScriptsRun {
    <#
    .SYNOPSIS
        Executar: hands the selected script to Invoke-AkariScriptFlow (confirmation, DryRun,
        progress and result are the flow's job).
    #>
    [CmdletBinding()]
    param()
    $row = (Get-AkariScriptsState).Atual
    if ($null -eq $row) { return }
    Invoke-AkariScriptFlow -Script $row['Script']
}

function Open-AkariScriptsFolder {
    <#
    .SYNOPSIS
        Abrir pasta: Explorer with the selected script file selected.
    #>
    [CmdletBinding()]
    param()
    $row = (Get-AkariScriptsState).Atual
    if ($null -eq $row -or -not [string]$row['Caminho']) { return }
    Open-AkariPath -Path ([string]$row['Caminho']) -Select
}

function Copy-AkariScriptsCode {
    <#
    .SYNOPSIS
        Copiar: the text of the script in the viewer to the clipboard + toast.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariScriptsState
    $row = $state.Atual
    if ($null -eq $row) { return }
    $lines = Read-AkariScriptsFile -Path ([string]$row['Caminho'])
    try {
        [System.Windows.Clipboard]::SetText(($lines -join "`r`n"))
        Show-AkariToast -Text (Get-AkariText -Key 'comum.copiado')
    } catch {
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
}

function Test-AkariScriptsPath {
    <#
    .SYNOPSIS
        $true when a path resolves to a file inside <assets>\scripts\ (the viewer reads nothing else).
    .PARAMETER Path
        Absolute path.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowEmptyString()]
        [string]$Path
    )
    if (-not $Path) { return $false }
    try {
        $folder = [System.IO.Path]::GetFullPath((Join-Path (Get-AkariPath -Name Assets) 'scripts')).TrimEnd('\') + '\'
        $full = [System.IO.Path]::GetFullPath($Path)
    } catch {
        return $false
    }
    return $full.StartsWith($folder, [System.StringComparison]::OrdinalIgnoreCase) -and $full.Length -gt $folder.Length
}

function Read-AkariScriptsFile {
    <#
    .SYNOPSIS
        Lines of a script of assets/scripts (small text files; cached per path).
        A path outside <assets>\scripts\ or an unreadable file: AVISO and no lines.
    .PARAMETER Path
        Absolute path ('' = no lines).
    .OUTPUTS
        System.String[]
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [AllowEmptyString()]
        [string]$Path
    )
    if (-not $Path) { return , [string[]]@() }
    if (-not (Test-AkariScriptsPath -Path $Path)) {
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @(('outside assets\scripts: ' + $Path)))
        return , [string[]]@()
    }
    $state = Get-AkariScriptsState
    $key = 'text|' + $Path
    if (-not $state.Code.ContainsKey($key)) {
        $lines = [string[]]@()
        try { $lines = [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8) }
        catch { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
        $state.Code[$key] = $lines
    }
    return , [string[]]$state.Code[$key]
}

# ---------------------------------------------------------------- page

function Select-AkariScriptsRow {
    <#
    .SYNOPSIS
        Marks a card as selected, loads its file in the viewer and points the viewer header
        and the footer at it.
    .PARAMETER Row
        ScriptRow of the current list.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Row
    )
    $state = Get-AkariScriptsState
    foreach ($r in @($state.Lista)) { $r['Selecionado'] = [object]::ReferenceEquals($r, $Row) }
    $state.Atual = $Row
    $state.Selecionado[[string]$Row['Secao']] = [string]$Row['Id']

    $path = [string]$Row['Caminho']
    $tipo = 'ps1'
    if ([string]$Row['Tipo'] -eq 'bat') { $tipo = 'bat' }
    $key = 'rows|' + $path
    if (-not $state.Code.ContainsKey($key)) {
        $state.Code[$key] = ConvertTo-AkariScriptsCodeLine -Line (Read-AkariScriptsFile -Path $path) -Tipo $tipo
    }
    $code = @($state.Code[$key])
    $Row['Linhas'] = $code.Count
    $Row['Info'] = Format-AkariScriptsViewerInfo -Linhas $code.Count -Argumentos ([string]$Row['Argumentos'])
    $UI.Scripts_Codigo.ItemsSource = $code
    $UI.Scripts_CodigoHost.ScrollToHome()
    $UI.Scripts_VisCabecalho.DataContext = $Row
    $UI.Scripts_RodapeScript.DataContext = $Row
    $UI.Scripts_Executar.IsEnabled = $true
    $UI.Scripts_AbrirPasta.IsEnabled = [bool]$path
    $UI.Scripts_Copiar.IsEnabled = $code.Count -gt 0
}

function Show-AkariScriptsSection {
    <#
    .SYNOPSIS
        Shows a section: the list + viewer + script footer (scripts, manutencao) or the
        shortcut grid (atalhos); empty sections show the empty state.
    .PARAMETER Secao
        scripts, manutencao or atalhos.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('scripts', 'manutencao', 'atalhos')]
        [string]$Secao
    )
    $state = Get-AkariScriptsState
    $state.Secao = $Secao
    switch ($Secao) {
        'scripts' { $UI.Scripts_ChipScripts.IsChecked = $true }
        'manutencao' { $UI.Scripts_ChipManutencao.IsChecked = $true }
        'atalhos' { $UI.Scripts_ChipAtalhos.IsChecked = $true }
    }
    $visible = [System.Windows.Visibility]::Visible
    $collapsed = [System.Windows.Visibility]::Collapsed

    if ($Secao -eq 'atalhos') {
        $has = @($state.AtalhoRows).Count -gt 0
        $UI.Scripts_ListaHost.Visibility = $collapsed
        $UI.Scripts_Visualizador.Visibility = $collapsed
        $UI.Scripts_RodapeScript.Visibility = $collapsed
        $UI.Scripts_Acoes.Visibility = $collapsed
        $UI.Scripts_RodapeAtalhos.Visibility = $visible
        if ($has) { $UI.Scripts_AtalhosHost.Visibility = $visible } else { $UI.Scripts_AtalhosHost.Visibility = $collapsed }
        $UI.Scripts_Vazio.SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'scripts.atalhos.vazio')
        if ($has) { $UI.Scripts_Vazio.Visibility = $collapsed } else { $UI.Scripts_Vazio.Visibility = $visible }
        return
    }

    $UI.Scripts_AtalhosHost.Visibility = $collapsed
    $UI.Scripts_RodapeAtalhos.Visibility = $collapsed
    $state.Lista.Clear()
    foreach ($r in @($state.Rows)) { if ([string]$r['Secao'] -eq $Secao) { $state.Lista.Add($r) } }
    $UI.Scripts_Vazio.SetResourceReference([System.Windows.Controls.TextBlock]::TextProperty, 'scripts.vazio')
    if ($state.Lista.Count -eq 0) {
        $state.Atual = $null
        $UI.Scripts_ListaHost.Visibility = $collapsed
        $UI.Scripts_Visualizador.Visibility = $collapsed
        $UI.Scripts_RodapeScript.Visibility = $collapsed
        $UI.Scripts_Acoes.Visibility = $collapsed
        $UI.Scripts_Vazio.Visibility = $visible
        return
    }
    $UI.Scripts_Vazio.Visibility = $collapsed
    $UI.Scripts_ListaHost.Visibility = $visible
    $UI.Scripts_Visualizador.Visibility = $visible
    $UI.Scripts_RodapeScript.Visibility = $visible
    $UI.Scripts_Acoes.Visibility = $visible
    $target = $state.Lista[0]
    $wanted = $null
    if ($state.Selecionado.ContainsKey($Secao)) { $wanted = $state.Selecionado[$Secao] }
    foreach ($r in $state.Lista) { if ([string]$r['Id'] -eq $wanted) { $target = $r; break } }
    Select-AkariScriptsRow -Row $target
}

function Sync-AkariScriptsChipCount {
    <#
    .SYNOPSIS
        Visible item count of each section chip (Tag of Chip.Count).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariScriptsState
    $UI.Scripts_ChipScripts.Tag = [string]@($state.Rows | Where-Object { [string]$_['Secao'] -eq 'scripts' }).Count
    $UI.Scripts_ChipManutencao.Tag = [string]@($state.Rows | Where-Object { [string]$_['Secao'] -eq 'manutencao' }).Count
    $UI.Scripts_ChipAtalhos.Tag = [string]@($state.AtalhoRows).Count
}

function Invoke-AkariScriptsListAction {
    <#
    .SYNOPSIS
        Click inside the script list or the shortcut grid (Uid selecionar / abrir, 22.6).
    .PARAMETER Source
        OriginalSource of the routed Click.
    .OUTPUTS
        System.Boolean: $true when the click was handled.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [object]$Source
    )
    if ($null -eq $Source -or $Source -isnot [System.Windows.FrameworkElement]) { return $false }
    $item = $Source.DataContext
    if ($null -eq $item) { return $false }
    switch ([string]$Source.Uid) {
        'selecionar' { Select-AkariScriptsRow -Row $item; return $true }
        'abrir' { Open-AkariAtalho -Row $item; return $true }
    }
    return $false
}

function Initialize-AkariScriptsPage {
    <#
    .SYNOPSIS
        First navigation: loads Scripts.xaml, creates the collections and wires the events.
    .OUTPUTS
        The page root (UserControl).
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $script:AkariScripts = $null
    $state = Get-AkariScriptsState
    $root = Import-AkariXaml -Path (Join-Path (Get-AkariPath -Name Src) 'ui\pages\Scripts.xaml')
    $state.Root = $root
    $state.Lista = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $state.Atalhos = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $UI.Scripts_Lista.ItemsSource = $state.Lista
    $UI.Scripts_Atalhos.ItemsSource = $state.Atalhos

    $UI.Scripts_ChipScripts.Add_Checked({ if ((Get-AkariScriptsState).Secao -ne 'scripts') { Show-AkariScriptsSection -Secao 'scripts' } })
    $UI.Scripts_ChipManutencao.Add_Checked({ if ((Get-AkariScriptsState).Secao -ne 'manutencao') { Show-AkariScriptsSection -Secao 'manutencao' } })
    $UI.Scripts_ChipAtalhos.Add_Checked({ if ((Get-AkariScriptsState).Secao -ne 'atalhos') { Show-AkariScriptsSection -Secao 'atalhos' } })
    $UI.Scripts_Copiar.Add_Click({ Copy-AkariScriptsCode })
    $UI.Scripts_AbrirPasta.Add_Click({ Open-AkariScriptsFolder })
    $UI.Scripts_Executar.Add_Click({ Invoke-AkariScriptsRun })
    $handler = [System.Windows.RoutedEventHandler] {
        param($s, $e)
        $null = $s
        try { if (Invoke-AkariScriptsListAction -Source $e.OriginalSource) { $e.Handled = $true } }
        catch { Show-AkariUnexpectedError -Exception $_.Exception }
    }
    $UI.Scripts_Lista.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, $handler, $true)
    $UI.Scripts_Atalhos.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, $handler, $true)

    Sync-AkariScriptsPage
    return $root
}

function Enter-AkariScriptsPage {
    <#
    .SYNOPSIS
        Page shown. -Parameter @{ Secao = 'scripts'|'manutencao'|'atalhos' } opens that section.
    .PARAMETER Parameter
        Optional hashtable with Secao.
    #>
    [CmdletBinding()]
    param(
        [hashtable]$Parameter
    )
    if ($null -eq (Get-AkariScriptsState).Root) { return }
    if ($null -ne $Parameter -and $Parameter.ContainsKey('Secao') -and @('scripts', 'manutencao', 'atalhos') -contains [string]$Parameter.Secao) {
        Show-AkariScriptsSection -Secao ([string]$Parameter.Secao)
    }
}

function Exit-AkariScriptsPage {
    <#
    .SYNOPSIS
        Page hidden: nothing runs in the background on this page.
    #>
    [CmdletBinding()]
    param()
    $null = Get-AkariScriptsState
}

function Sync-AkariScriptsPage {
    <#
    .SYNOPSIS
        Rebuilds the rows from the manifest (visible scripts and shortcuts) and shows the
        current section again, keeping the selected script of each section.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariScriptsState
    if ($null -eq $state.Root) { return }
    $manifest = $null
    try { $manifest = Get-AkariManifest }
    catch { Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message)) }
    $scripts = @(@(Get-AkariObjectValue -InputObject $manifest -Name 'Scripts' -Default @()) | Where-Object { $null -ne $_ -and [bool](Get-AkariObjectValue -InputObject $_ -Name 'Visivel' -Default $true) })
    $atalhos = @(@(Get-AkariObjectValue -InputObject $manifest -Name 'Atalhos' -Default @()) | Where-Object { $null -ne $_ -and [bool](Get-AkariObjectValue -InputObject $_ -Name 'Visivel' -Default $true) })
    $state.Rows = @($scripts | ForEach-Object { ConvertTo-AkariScriptRow -Script $_ })
    $state.AtalhoRows = @($atalhos | ForEach-Object { ConvertTo-AkariAtalhoRow -Atalho $_ })
    $state.Code = @{}
    $state.Atalhos.Clear()
    foreach ($a in $state.AtalhoRows) { $state.Atalhos.Add($a) }
    Sync-AkariScriptsChipCount
    Show-AkariScriptsSection -Secao $state.Secao
}
