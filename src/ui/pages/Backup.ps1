#Requires -Version 5.1
# Akari Optimizer v5 - src/ui/pages/Backup.ps1 (owner: UI-Pages)
# Backup controller: restore point card, reserved space / protection state, the timeline
# (backup sessions + system restore points, named with the history entries that link to
# them, grouped by day) with the Tudo / Pontos / Registro filters, and the footer.
# Contract: docs/ARCHITECTURE.md sections 10, 12.2 (BackupDayGroup, BackupEntry), 15, 17, 22.
# Only defines functions. Sessions, restore points, history and protection are read in a
# job, never on the UI thread. Restore point, manual backup, session restore and "Desfazer
# tudo" only through the Invoke-Akari*Flow of Flows.ps1. Restoring a system point opens
# rstrui.exe (absolute path) after a confirmation: the app never calls Restore-Computer.
# Deleting a session moves its folder to the Recycle Bin, only inside the backups folder.

function Get-AkariBackupState {
    <#
    .SYNOPSIS
        Returns the Backup state hashtable (script scope), creating it on first use.
    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $var = Get-Variable -Name 'AkariBackup' -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $var -or $null -eq $var.Value) {
        $script:AkariBackup = @{
            Root        = $null
            Entries     = @()
            Groups      = $null
            Filtro      = 'tudo'
            Data        = $null
            Lido        = $false
            Erro        = $false
            DataJob     = $null
            DataPending = $false
            DeleteJob   = $null
            Pending     = $null
            Today       = $null
        }
    }
    return $script:AkariBackup
}

# ---------------------------------------------------------------- pure helpers

function Get-AkariBackupPresetName {
    <#
    .SYNOPSIS
        Display name of a preset id (seguro, gamer, extremo); other values are returned as they are.
    .PARAMETER Preset
        Preset id.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Preset
    )
    switch ($Preset) {
        'seguro' { return (Get-AkariText -Key 'preset.seguro.nome') }
        'gamer' { return (Get-AkariText -Key 'preset.gamer.nome') }
        'extremo' { return (Get-AkariText -Key 'preset.extremo.nome') }
    }
    return [string]$Preset
}

function Get-AkariBackupHistoryIndex {
    <#
    .SYNOPSIS
        Indexes the history entries that point to a backup session or a restore point.
    .PARAMETER History
        { Acao; Preset; Itens; Ok; Reinicio; Sessao; Sequencia } (slim entries of the data job).
    .OUTPUTS
        @{ Sessoes = @{ id -> entry }; Pontos = @{ sequence -> entry } } (the newest wins).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$History = @()
    )
    $sessions = @{}
    $points = @{}
    foreach ($h in @($History)) {
        if ($null -eq $h) { continue }
        $id = [string](Get-AkariObjectValue -InputObject $h -Name 'Sessao' -Default '')
        if ($id) { $sessions[$id] = $h }
        $seq = Get-AkariObjectValue -InputObject $h -Name 'Sequencia'
        if ($null -ne $seq -and [string]$seq -ne '') { $points[[string][int]$seq] = $h }
    }
    return @{ Sessoes = $sessions; Pontos = $points }
}

function Format-AkariBackupFolder {
    <#
    .SYNOPSIS
        Backups folder for the footer: %ProgramData%\... when it is under ProgramData.
    .PARAMETER Path
        Absolute path of the backups folder.
    .PARAMETER ProgramData
        ProgramData folder (default $env:ProgramData).
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Path,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$ProgramData = $env:ProgramData
    )
    if (-not $Path) { return '' }
    if ($ProgramData) {
        $base = $ProgramData.TrimEnd('\')
        if ($Path.StartsWith($base + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return ('%ProgramData%' + $Path.Substring($base.Length)) }
    }
    return $Path
}

function Get-AkariBackupPointTitle {
    <#
    .SYNOPSIS
        Title of a restore point that has no history entry: the Akari description without the
        "Akari . " prefix, or the Windows description as it is.
    .PARAMETER Descricao
        Restore point description.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Descricao
    )
    if (-not $Descricao) { return (Get-AkariText -Key 'backup.tipo.ponto') }
    $prefix = 'Akari ' + [char]0x00B7 + ' '
    if ($Descricao.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase) -and $Descricao.Length -gt $prefix.Length) {
        $rest = $Descricao.Substring($prefix.Length)
        return ($rest.Substring(0, 1).ToUpper((Get-AkariCulture)) + $rest.Substring(1))
    }
    return $Descricao
}

function Join-AkariBackupText {
    <#
    .SYNOPSIS
        Joins the non-empty parts with the separator of the interface (" . ").
    .PARAMETER Part
        Parts of the text.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]$Part = @()
    )
    $parts = @($Part | Where-Object { $_ })
    return ($parts -join (Get-AkariText -Key 'comum.separador'))
}

function ConvertTo-AkariBackupPointEntry {
    <#
    .SYNOPSIS
        BackupEntry (ARCHITECTURE 12.2) of a system restore point.
    .DESCRIPTION
        With a history entry (apply / undo / restore that created the point): title from the
        operation ("Preset Gamer", "Antes de aplicar 12 tweaks") and its summary. Without it:
        the description. Only points created by Akari can be deleted here.
    .PARAMETER Point
        { Sequencia; Descricao; Data; CriadoPeloAkari }.
    .PARAMETER History
        Slim history entry linked to the point, or $null.
    .OUTPUTS
        Akari.BindableItem
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Point,

        [AllowNull()]
        [object]$History
    )
    $seq = [int](Get-AkariObjectValue -InputObject $Point -Name 'Sequencia' -Default 0)
    $desc = [string](Get-AkariObjectValue -InputObject $Point -Name 'Descricao' -Default '')
    $date = [datetime](Get-AkariObjectValue -InputObject $Point -Name 'Data')
    $akari = [bool](Get-AkariObjectValue -InputObject $Point -Name 'CriadoPeloAkari' -Default $false)
    # Only the CriadoPeloAkari flag of Windows decides: a history link alone never makes a
    # point "Akari" (nor deletable)
    if ($null -ne $History -and $akari) {
        $preset = [string](Get-AkariObjectValue -InputObject $History -Name 'Preset' -Default '')
        $acao = [string](Get-AkariObjectValue -InputObject $History -Name 'Acao' -Default '')
        $count = [int](Get-AkariObjectValue -InputObject $History -Name 'Itens' -Default 0)
        $meta = Get-AkariText -Key 'backup.meta.automatico'
        if ($preset -and $acao -eq 'aplicar') {
            $title = Get-AkariText -Key 'backup.entrada.preset' -Arguments @((Get-AkariBackupPresetName -Preset $preset))
            $ok = [int](Get-AkariObjectValue -InputObject $History -Name 'Ok' -Default 0)
            $reboot = [int](Get-AkariObjectValue -InputObject $History -Name 'Reinicio' -Default 0)
            $rebootText = $null
            if ($reboot -gt 0) { $rebootText = Get-AkariText -Key 'backup.meta.reinicios' -Count $reboot }
            $meta = Join-AkariBackupText -Part @((Get-AkariText -Key 'backup.meta.aplicados' -Count $ok), $rebootText)
        } elseif ($acao -eq 'desfazer') {
            $title = Get-AkariText -Key 'backup.entrada.desfazer' -Count $count
        } elseif ($acao -eq 'restaurar') {
            $title = Get-AkariText -Key 'backup.entrada.restauracao'
        } else {
            $title = Get-AkariText -Key 'backup.entrada.aplicacao' -Count $count
        }
    } else {
        $title = Get-AkariBackupPointTitle -Descricao $desc
        if ($akari) { $meta = Get-AkariText -Key 'backup.meta.akari' } else { $meta = Get-AkariText -Key 'backup.meta.externo' }
    }
    $tip = Get-AkariText -Key 'backup.excluir'
    if (-not $akari) { $tip = Get-AkariText -Key 'backup.excluir.soAkari' }
    return (ConvertTo-AkariBindableItem -Property @{
            Id          = ('ponto-{0}' -f $seq)
            Tipo        = 'ponto'
            TipoRotulo  = (Get-AkariText -Key 'backup.tipo.ponto')
            Data        = $date
            Hora        = (Format-AkariDate -Date $date -Format hora)
            Titulo      = $title
            Meta        = $meta
            Descricao   = $desc
            Detalhe     = (Get-AkariText -Key 'backup.detalhe.ponto' -Arguments @($desc, $seq))
            Destaque    = $true
            Restauravel = $true
            Removivel   = $akari
            ExcluirDica = $tip
            Expandido   = $false
            Sequencia   = $seq
            SessaoId    = $null
            Caminho     = $null
        })
}

function ConvertTo-AkariBackupSessionEntry {
    <#
    .SYNOPSIS
        BackupEntry (ARCHITECTURE 12.2) of a backup session (Get-AkariBackupSession summary).
    .DESCRIPTION
        Title by type: aplicacao = "Backup de N chaves" (or "Antes de aplicar N tweaks" when
        only services were saved), desfazer, restauracao, manual, gpu (profile imported).
        Meta: preset name or the first keys, then the size of the folder.
    .PARAMETER Session
        { Id; Data; Tipo; Preset; QtdItens; QtdValores; QtdChaves; Chaves; TamanhoBytes; Caminho; Perfil }.
    .OUTPUTS
        Akari.BindableItem
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Session
    )
    $id = [string](Get-AkariObjectValue -InputObject $Session -Name 'Id' -Default '')
    $date = [datetime](Get-AkariObjectValue -InputObject $Session -Name 'Data')
    $tipo = [string](Get-AkariObjectValue -InputObject $Session -Name 'Tipo' -Default '')
    $preset = [string](Get-AkariObjectValue -InputObject $Session -Name 'Preset' -Default '')
    $itens = [int](Get-AkariObjectValue -InputObject $Session -Name 'QtdItens' -Default 0)
    $valores = [int](Get-AkariObjectValue -InputObject $Session -Name 'QtdValores' -Default 0)
    $exported = [int](Get-AkariObjectValue -InputObject $Session -Name 'QtdChaves' -Default 0)
    $keys = @(@(Get-AkariObjectValue -InputObject $Session -Name 'Chaves' -Default @()) | Where-Object { $_ } | ForEach-Object { [string]$_ })
    $size = [long](Get-AkariObjectValue -InputObject $Session -Name 'TamanhoBytes' -Default 0)
    $path = [string](Get-AkariObjectValue -InputObject $Session -Name 'Caminho' -Default '')
    $perfil = [string](Get-AkariObjectValue -InputObject $Session -Name 'Perfil' -Default '')
    $keyCount = $exported
    if ($keyCount -le 0) { $keyCount = $keys.Count }

    $kind = 'registro'
    switch ($tipo) {
        'desfazer' { $title = Get-AkariText -Key 'backup.entrada.desfazer' -Count $itens }
        'restauracao' { $title = Get-AkariText -Key 'backup.entrada.restauracao' }
        'manual' { $title = Get-AkariText -Key 'backup.entrada.manual' }
        'gpu' {
            $kind = 'gpu'
            if ($perfil) {
                $name = $perfil
                $nameKey = 'nip.{0}.nome' -f $perfil
                if ($perfil -match '^[a-z0-9]+(-[a-z0-9]+)*$' -and (Test-AkariTextKey -Key $nameKey)) { $name = Get-AkariText -Key $nameKey }
                $title = Get-AkariText -Key 'backup.entrada.gpu' -Arguments @($name)
            } else {
                $title = Get-AkariText -Key 'backup.tipo.gpu'
            }
        }
        default {
            if ($keyCount -gt 0) { $title = Get-AkariText -Key 'backup.entrada.chaves' -Count $keyCount }
            else { $title = Get-AkariText -Key 'backup.entrada.aplicacao' -Count $itens }
        }
    }

    $first = $null
    if ($preset) { $first = Get-AkariText -Key 'backup.entrada.preset' -Arguments @((Get-AkariBackupPresetName -Preset $preset)) }
    elseif ($keys.Count -gt 3) { $first = ($keys[0..2] -join ', ') + [char]0x2026 }
    elseif ($keys.Count -gt 0) { $first = $keys -join ', ' }
    $meta = Join-AkariBackupText -Part @($first, (Format-AkariBytes -Bytes ([math]::Max(0L, $size))))

    $detail = New-Object System.Collections.Generic.List[string]
    if ($keys.Count -gt 0) { $detail.Add((Get-AkariText -Key 'backup.detalhe.chaves' -Arguments @(($keys -join ', ')))) }
    if ($valores -gt 0) { $detail.Add((Get-AkariText -Key 'backup.detalhe.valores' -Count $valores)) }
    if ($path) { $detail.Add((Get-AkariText -Key 'backup.detalhe.pasta' -Arguments @($path))) }

    $typeKey = 'backup.tipo.registro'
    if ($kind -eq 'gpu') { $typeKey = 'backup.tipo.gpu' }
    return (ConvertTo-AkariBindableItem -Property @{
            Id          = ('sessao-{0}' -f $id)
            Tipo        = $kind
            TipoRotulo  = (Get-AkariText -Key $typeKey)
            Data        = $date
            Hora        = (Format-AkariDate -Date $date -Format hora)
            Titulo      = $title
            Meta        = $meta
            Descricao   = $title
            Detalhe     = ($detail.ToArray() -join [Environment]::NewLine)
            Destaque    = $false
            Restauravel = $true
            Removivel   = $true
            ExcluirDica = (Get-AkariText -Key 'backup.excluir')
            Expandido   = $false
            Sequencia   = $null
            SessaoId    = $id
            TipoSessao  = $tipo
            Caminho     = $path
        })
}

function ConvertTo-AkariBackupEntryList {
    <#
    .SYNOPSIS
        Every BackupEntry of the data job result, newest first.
    .DESCRIPTION
        Sorted by minute (newest first), then points before sessions of the same minute
        (the point is created before the session of the same apply), then by time.
        Entries without a date are skipped.
    .PARAMETER Data
        { Sessoes; Pontos; Historico } of the data job.
    .OUTPUTS
        System.Object[]
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Data
    )
    if ($null -eq $Data) { return , @() }
    $index = Get-AkariBackupHistoryIndex -History @(Get-AkariObjectValue -InputObject $Data -Name 'Historico' -Default @())
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($p in @(Get-AkariObjectValue -InputObject $Data -Name 'Pontos' -Default @())) {
        if ($null -eq $p -or (Get-AkariObjectValue -InputObject $p -Name 'Data') -isnot [datetime]) { continue }
        $key = [string][int](Get-AkariObjectValue -InputObject $p -Name 'Sequencia' -Default 0)
        $h = $null
        if ($index.Pontos.ContainsKey($key)) { $h = $index.Pontos[$key] }
        $list.Add((ConvertTo-AkariBackupPointEntry -Point $p -History $h))
    }
    foreach ($s in @(Get-AkariObjectValue -InputObject $Data -Name 'Sessoes' -Default @())) {
        if ($null -eq $s -or (Get-AkariObjectValue -InputObject $s -Name 'Data') -isnot [datetime]) { continue }
        $list.Add((ConvertTo-AkariBackupSessionEntry -Session $s))
    }
    $minute = [TimeSpan]::TicksPerMinute
    $sorted = @($list.ToArray() | Sort-Object -Property @(
            @{ Expression = { $t = ([datetime]$_['Data']).Ticks; $t - ($t % $minute) }; Descending = $true },
            @{ Expression = { if ([string]$_['Tipo'] -eq 'ponto') { 0 } else { 1 } }; Ascending = $true },
            @{ Expression = { ([datetime]$_['Data']).Ticks }; Descending = $true }
        ))
    return , $sorted
}

function Test-AkariBackupEntryVisible {
    <#
    .SYNOPSIS
        Timeline filter: tudo, pontos (system points) or registro (sessions, GPU profile included).
    .PARAMETER Entry
        BackupEntry.
    .PARAMETER Filtro
        tudo, pontos or registro.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [object]$Entry,

        [ValidateSet('tudo', 'pontos', 'registro')]
        [string]$Filtro = 'tudo'
    )
    if ($null -eq $Entry) { return $false }
    $tipo = [string]$Entry['Tipo']
    switch ($Filtro) {
        'pontos' { return ($tipo -eq 'ponto') }
        'registro' { return ($tipo -ne 'ponto') }
    }
    return $true
}

function Get-AkariBackupDayLabel {
    <#
    .SYNOPSIS
        Day header of the timeline in upper case: HOJE, ONTEM or "13 DE DEZEMBRO".
    .PARAMETER Date
        Day of the group.
    .PARAMETER Today
        Reference day (default: today).
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [datetime]$Date,

        [System.Nullable[datetime]]$Today
    )
    $ref = (Get-Date).Date
    if ($null -ne $Today) { $ref = ([datetime]$Today).Date }
    $day = $Date.Date
    if ($day -eq $ref) { $text = Get-AkariText -Key 'tempo.hoje' }
    elseif ($day -eq $ref.AddDays(-1)) { $text = Get-AkariText -Key 'tempo.ontem' }
    else { $text = Format-AkariDate -Date $day -Format dia }
    return $text.ToUpper((Get-AkariCulture))
}

function Get-AkariBackupGroupList {
    <#
    .SYNOPSIS
        BackupDayGroup rows (ARCHITECTURE 12.2) of the entries the filter shows.
    .PARAMETER Entry
        BackupEntry rows, newest first.
    .PARAMETER Filtro
        tudo, pontos or registro.
    .PARAMETER Today
        Reference day for HOJE / ONTEM.
    .OUTPUTS
        System.Collections.ObjectModel.ObservableCollection[object]
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$Entry = @(),

        [ValidateSet('tudo', 'pontos', 'registro')]
        [string]$Filtro = 'tudo',

        [System.Nullable[datetime]]$Today
    )
    $groups = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $current = $null
    foreach ($e in @($Entry)) {
        if (-not (Test-AkariBackupEntryVisible -Entry $e -Filtro $Filtro)) { continue }
        $day = ([datetime]$e['Data']).Date
        if ($null -eq $current -or [datetime]$current['Dia'] -ne $day) {
            $current = ConvertTo-AkariBindableItem -Property @{
                Dia       = $day
                DiaRotulo = (Get-AkariBackupDayLabel -Date $day -Today $Today)
                Itens     = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
            }
            $groups.Add($current)
        }
        $current['Itens'].Add($e)
    }
    return , $groups
}

function Get-AkariBackupProtectionView {
    <#
    .SYNOPSIS
        State of the reserved space card from Get-AkariSystemProtection.
    .PARAMETER Protection
        { Drive; Habilitada; UsadoGB; MaximoGB; Percentual } or $null (not read yet).
    .PARAMETER Admin
        The process is elevated (shadow storage needs it).
    .OUTPUTS
        { Estado (carregando, espaco, desligada, semLeitura); Rotulo; Usado; De; Percentual; Texto }
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Protection,

        [bool]$Admin = $true
    )
    $view = [pscustomobject]@{ Estado = 'carregando'; Rotulo = ''; Usado = ''; De = ''; Percentual = 0; Texto = '' }
    if ($null -eq $Protection) { return $view }
    $drive = [string](Get-AkariObjectValue -InputObject $Protection -Name 'Drive' -Default '')
    if (-not $drive) { $drive = [string]$env:SystemDrive }
    $enabled = Get-AkariObjectValue -InputObject $Protection -Name 'Habilitada'
    $used = Get-AkariObjectValue -InputObject $Protection -Name 'UsadoGB'
    $max = Get-AkariObjectValue -InputObject $Protection -Name 'MaximoGB'
    if ($null -ne $enabled -and -not [bool]$enabled) {
        $view.Estado = 'desligada'
        $view.Texto = Get-AkariText -Key 'backup.espaco.desligada' -Arguments @($drive)
        return $view
    }
    if ($null -eq $used -or $null -eq $max -or [double]$max -le 0) {
        $view.Estado = 'semLeitura'
        $text = Get-AkariText -Key 'backup.espaco.semLeitura' -Arguments @($drive)
        if (-not $Admin) { $text = $text + ' ' + (Get-AkariText -Key 'backup.espaco.semAdmin') }
        $view.Texto = $text
        return $view
    }
    $maxDecimals = 1
    if ([double]$max -eq [math]::Floor([double]$max)) { $maxDecimals = 0 }
    $pct = Get-AkariObjectValue -InputObject $Protection -Name 'Percentual'
    if ($null -eq $pct) { $pct = [math]::Round([double]$used / [double]$max * 100) }
    $view.Estado = 'espaco'
    $view.Rotulo = Get-AkariText -Key 'backup.espaco.rotulo' -Arguments @($drive)
    $view.Usado = Format-AkariNumber -Value ([double]$used) -Decimals 1
    $view.De = Get-AkariText -Key 'backup.espaco.de' -Arguments @((Format-AkariNumber -Value ([double]$max) -Decimals $maxDecimals))
    $view.Percentual = [int][math]::Max(0, [math]::Min(100, [double]$pct))
    return $view
}

function Test-AkariBackupSessionFolder {
    <#
    .SYNOPSIS
        $true when a path is a session folder directly inside the backups folder: same parent,
        session id name, a real folder (not a link) with session.json, and neither the backups
        folder nor the data folder is a link (reparse point).
    .PARAMETER Path
        Folder to check.
    .PARAMETER BackupRoot
        The backups folder (Get-AkariPath -Name Backups).
    .PARAMETER DataRoot
        The data folder (Get-AkariPath -Name DataRoot), checked too when given.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Path,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$BackupRoot,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$DataRoot
    )
    if (-not $Path -or -not $BackupRoot) { return $false }
    try {
        $root = [System.IO.Path]::GetFullPath($BackupRoot).TrimEnd('\')
        $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
        foreach ($folder in @($root, $DataRoot)) {
            if (-not $folder) { continue }
            $f = [System.IO.Path]::GetFullPath($folder).TrimEnd('\')
            if (-not [System.IO.Directory]::Exists($f)) { return $false }
            if (([System.IO.File]::GetAttributes($f) -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
        }
    } catch {
        return $false
    }
    if (-not $root -or -not $full.StartsWith($root + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
    $parent = [System.IO.Path]::GetDirectoryName($full)
    if (-not [string]::Equals($parent, $root, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
    if ([System.IO.Path]::GetFileName($full) -notmatch '^\d{4}-\d{2}-\d{2}_\d{4}(\d{2})?(-\d+)?$') { return $false }
    if (-not [System.IO.Directory]::Exists($full)) { return $false }
    $attributes = [System.IO.File]::GetAttributes($full)
    if (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
    return [System.IO.File]::Exists((Join-Path $full 'session.json'))
}

# ---------------------------------------------------------------- view

function Initialize-AkariBackupData {
    <#
    .SYNOPSIS
        Creates the group collection and binds it to the timeline (also used by the render setup).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariBackupState
    $state.Entries = @()
    $state.Groups = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    $state.Filtro = 'tudo'
    $UI.Backup_Lista.ItemsSource = $state.Groups
}

function Show-AkariBackupData {
    <#
    .SYNOPSIS
        Applies the data job result: timeline entries, reserved space card and footer.
    .PARAMETER Data
        { Sessoes; Pontos; Historico; Protecao; Admin; Erro; Backups } or $null (job failed).
    .PARAMETER Today
        Reference day for HOJE / ONTEM (render and tests).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Data,

        [System.Nullable[datetime]]$Today
    )
    $state = Get-AkariBackupState
    $state.Today = $Today
    $state.Lido = $true
    if ($null -eq $Data -or [string](Get-AkariObjectValue -InputObject $Data -Name 'Erro' -Default '')) {
        $state.Erro = $true
        if ($null -ne $Data) { $state.Data = $Data }
        $state.Entries = @()
    } else {
        $state.Erro = $false
        $state.Data = $Data
        $state.Entries = ConvertTo-AkariBackupEntryList -Data $Data
    }
    $protection = Get-AkariObjectValue -InputObject $Data -Name 'Protecao'
    if ($null -eq $protection) { $protection = (Get-AkariShellState).Protection }
    Show-AkariBackupProtection -Protection $protection -Admin ([bool](Get-AkariObjectValue -InputObject $Data -Name 'Admin' -Default $true))
    Sync-AkariBackupView
}

function Show-AkariBackupProtection {
    <#
    .SYNOPSIS
        Reserved space card: usage bar, protection off (+ "Ativar protecao"), unreadable or loading.
    .PARAMETER Protection
        Get-AkariSystemProtection result or $null.
    .PARAMETER Admin
        The process is elevated.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$Protection,

        [bool]$Admin = $true
    )
    $view = Get-AkariBackupProtectionView -Protection $Protection -Admin $Admin
    $collapsed = [System.Windows.Visibility]::Collapsed
    $shown = [System.Windows.Visibility]::Visible
    $UI.Backup_Espaco.Visibility = $collapsed
    $UI.Backup_EspacoDesligada.Visibility = $collapsed
    $UI.Backup_EspacoSemLeitura.Visibility = $collapsed
    $UI.Backup_EspacoCarregando.Visibility = $collapsed
    switch ($view.Estado) {
        'espaco' {
            $UI.Backup_EspacoRotulo.Text = $view.Rotulo
            $UI.Backup_EspacoUsado.Text = $view.Usado
            $UI.Backup_EspacoDe.Text = $view.De
            $UI.Backup_EspacoBarra.Value = [double]$view.Percentual
            $UI.Backup_Espaco.Visibility = $shown
        }
        'desligada' {
            $UI.Backup_EspacoDesligadaTexto.Text = $view.Texto
            $UI.Backup_EspacoDesligada.Visibility = $shown
        }
        'semLeitura' {
            $UI.Backup_EspacoSemLeitura.Text = $view.Texto
            $UI.Backup_EspacoSemLeitura.Visibility = $shown
        }
        default { $UI.Backup_EspacoCarregando.Visibility = $shown }
    }
}

function Sync-AkariBackupView {
    <#
    .SYNOPSIS
        Rebuilds the groups of the current filter and shows the list, loading, empty or error state.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariBackupState
    if ($null -eq $state.Groups) { return }
    $groups = Get-AkariBackupGroupList -Entry @($state.Entries) -Filtro $state.Filtro -Today $state.Today
    $state.Groups.Clear()
    foreach ($g in $groups) { $state.Groups.Add($g) }

    $collapsed = [System.Windows.Visibility]::Collapsed
    $shown = [System.Windows.Visibility]::Visible
    $admin = [bool](Get-AkariObjectValue -InputObject $state.Data -Name 'Admin' -Default $true)
    $UI.Backup_Carregando.Visibility = $collapsed
    $UI.Backup_Erro.Visibility = $collapsed
    $UI.Backup_Vazio.Visibility = $collapsed
    $UI.Backup_Scroll.Visibility = $collapsed
    $UI.Backup_Trilho.Visibility = $collapsed
    $UI.Backup_PontosAviso.Visibility = $collapsed
    if (-not $state.Lido) {
        $UI.Backup_Carregando.Visibility = $shown
    } elseif ($state.Erro) {
        $UI.Backup_Erro.Visibility = $shown
    } elseif ($state.Groups.Count -eq 0) {
        switch ($state.Filtro) {
            'pontos' { $UI.Backup_VazioTitulo.Text = Get-AkariText -Key 'backup.vazio.pontos.titulo' }
            'registro' { $UI.Backup_VazioTitulo.Text = Get-AkariText -Key 'backup.vazio.registro.titulo' }
            default { $UI.Backup_VazioTitulo.Text = Get-AkariText -Key 'backup.vazio.titulo' }
        }
        if (-not $admin -and $state.Filtro -ne 'registro') { $UI.Backup_VazioTexto.Text = Get-AkariText -Key 'backup.pontos.semAdmin' }
        else { $UI.Backup_VazioTexto.Text = Get-AkariText -Key 'backup.vazio.texto' }
        $UI.Backup_Vazio.Visibility = $shown
    } else {
        $UI.Backup_Scroll.Visibility = $shown
        $UI.Backup_Trilho.Visibility = $shown
        if (-not $admin -and $state.Filtro -eq 'tudo') { $UI.Backup_PontosAviso.Visibility = $shown }
    }
    Sync-AkariBackupFooter
}

function Sync-AkariBackupFooter {
    <#
    .SYNOPSIS
        Footer: "N itens . backups de registro em <pasta>" (all entries, every filter).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariBackupState
    $folder = [string](Get-AkariObjectValue -InputObject $state.Data -Name 'Backups' -Default '')
    if (-not $state.Lido -or -not $folder) {
        $UI.Backup_RodapeItens.Text = ''
        $UI.Backup_RodapePasta.Text = ''
        return
    }
    $UI.Backup_RodapeItens.Text = Get-AkariText -Key 'backup.rodape.itens' -Count @($state.Entries).Count
    $UI.Backup_RodapePasta.Text = Format-AkariBackupFolder -Path $folder
    $UI.Backup_RodapePasta.ToolTip = $folder
}

function Select-AkariBackupFilter {
    <#
    .SYNOPSIS
        Chip Tudo / Pontos do sistema / Backups de registro.
    .PARAMETER Id
        tudo, pontos or registro.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('tudo', 'pontos', 'registro')]
        [string]$Id
    )
    $state = Get-AkariBackupState
    if ($state.Filtro -eq $Id) { return }
    $state.Filtro = $Id
    Sync-AkariBackupView
}

# ---------------------------------------------------------------- data job

function Invoke-AkariBackupDataJob {
    <#
    .SYNOPSIS
        Reads the sessions, the restore points, the history links and the system protection
        in a job (a request while one runs is queued once).
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariBackupState
    if ($null -eq $state.Groups) { return }
    if ($null -ne $state.DataJob) { $state.DataPending = $true; return }
    $state.DataPending = $false
    if ($state.Erro) { $state.Lido = $false; Sync-AkariBackupView }
    try {
        $state.DataJob = Invoke-AkariAsync -Name 'backup-dados' -ScriptBlock {
            param($Job, $Arguments)
            $null = $Job, $Arguments
            $erro = $null
            $sessoes = @()
            try {
                $sessoes = @(foreach ($s in @(Get-AkariBackupSession)) {
                        if ($null -eq $s) { continue }
                        $perfil = $null
                        if ([string]$s.Tipo -eq 'gpu') {
                            try {
                                $full = Get-AkariBackupSession -Id ([string]$s.Id)
                                if ($null -ne $full -and $null -ne $full.psobject.Properties['perfilImportado']) { $perfil = [string]$full.perfilImportado }
                            } catch { Write-Verbose ('backup gpu session: ' + $_.Exception.Message) }
                        }
                        $s | Add-Member -NotePropertyName 'Perfil' -NotePropertyValue $perfil -Force -PassThru
                    })
            } catch { $erro = $_.Exception.Message }
            $pontos = @()
            try { $pontos = @(Get-AkariRestorePoint) } catch { Write-Verbose ('backup restore points: ' + $_.Exception.Message) }
            $historico = @()
            try {
                $historico = @(foreach ($h in @(Get-AkariHistory)) {
                        if ($null -eq $h) { continue }
                        $sessao = $null
                        if ($null -ne $h.psobject.Properties['sessaoBackup']) { $sessao = $h.sessaoBackup }
                        $seq = $null
                        if ($null -ne $h.psobject.Properties['pontoRestauracao'] -and $null -ne $h.pontoRestauracao) { $seq = $h.pontoRestauracao.sequencia }
                        if (-not $sessao -and $null -eq $seq) { continue }
                        $ok = 0
                        $reboot = 0
                        if ($null -ne $h.psobject.Properties['resumo'] -and $null -ne $h.resumo) { $ok = [int]$h.resumo.ok; $reboot = [int]$h.resumo.requerReinicio }
                        $preset = $null
                        if ($null -ne $h.psobject.Properties['preset']) { $preset = $h.preset }
                        $count = 0
                        if ($null -ne $h.psobject.Properties['itens']) { $count = @($h.itens | Where-Object { $null -ne $_ }).Count }
                        [pscustomobject]@{ Acao = [string]$h.acao; Preset = $preset; Itens = $count; Ok = $ok; Reinicio = $reboot; Sessao = $sessao; Sequencia = $seq }
                    })
            } catch { Write-Verbose ('backup history: ' + $_.Exception.Message) }
            $protecao = $null
            try { $protecao = Get-AkariSystemProtection } catch { Write-Verbose ('backup protection: ' + $_.Exception.Message) }
            [pscustomobject]@{
                Sessoes   = $sessoes
                Pontos    = $pontos
                Historico = $historico
                Protecao  = $protecao
                Admin     = [bool](Get-AkariRuntime).Admin
                Erro      = $erro
                Backups   = (Get-AkariPath -Name Backups)
            }
        } -OnDone { param($Result) Complete-AkariBackupData -Result $Result }
    } catch {
        $state.DataJob = $null
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
        Show-AkariBackupData -Data $null
    }
}

function Complete-AkariBackupData {
    <#
    .SYNOPSIS
        OnDone of the data job (a result of an older job is ignored).
    .PARAMETER Result
        Async result { Id; Status; Output; Error }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    $state = Get-AkariBackupState
    $current = $state.DataJob
    $id = [string](Get-AkariObjectValue -InputObject $Result -Name 'Id' -Default '')
    if ($null -eq $current -or [string](Get-AkariObjectValue -InputObject $current -Name 'Id' -Default '') -ne $id) { return }
    $state.DataJob = $null
    $data = $null
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Completed') {
        $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
        if ($output.Count -gt 0) { $data = $output[$output.Count - 1] }
    } else {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @([string](Get-AkariObjectValue -InputObject $Result -Name 'Error')))
    }
    $sessionError = [string](Get-AkariObjectValue -InputObject $data -Name 'Erro' -Default '')
    if ($sessionError) { Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($sessionError)) }
    Show-AkariBackupData -Data $data
    if ($state.DataPending) { Invoke-AkariBackupDataJob }
}

# ---------------------------------------------------------------- row actions

function Invoke-AkariBackupEntryAction {
    <#
    .SYNOPSIS
        Click inside a timeline row: expandir (details), restaurar or excluir.
    .PARAMETER Action
        Uid of the button.
    .PARAMETER Item
        BackupEntry (DataContext).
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
        'expandir' { $Item['Expandido'] = -not [bool]$Item['Expandido'] }
        'restaurar' {
            if (-not [bool]$Item['Restauravel']) { return }
            if ([string]$Item['Tipo'] -eq 'ponto') { Request-AkariBackupSystemRestore -Item $Item }
            else {
                $id = [string]$Item['SessaoId']
                if ($id) { Invoke-AkariBackupRestoreFlow -SessionId $id }
            }
        }
        'excluir' { Request-AkariBackupDelete -Item $Item }
    }
}

function Request-AkariBackupSystemRestore {
    <#
    .SYNOPSIS
        "Restaurar" on a system point: confirmation, then Windows System Restore (rstrui.exe).
    .PARAMETER Item
        BackupEntry of the point.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Item
    )
    if (Test-AkariFlowBusy) { return }
    $name = [string]$Item['Descricao']
    if (-not $name) { $name = [string]$Item['Titulo'] }
    Show-AkariMessage -Title (Get-AkariText -Key 'backup.restaurar.ponto.titulo') -Text (Get-AkariText -Key 'backup.restaurar.ponto.texto' -Arguments @($name)) `
        -ConfirmText (Get-AkariText -Key 'backup.restaurar.ponto.botao') -CancelText (Get-AkariText -Key 'comum.cancelar') `
        -OnConfirm { Start-AkariBackupSystemRestore }
}

function Start-AkariBackupSystemRestore {
    <#
    .SYNOPSIS
        Opens Windows System Restore (rstrui.exe by absolute path). The user picks the point in
        the Windows wizard; the app never calls Restore-Computer. In -DryRun nothing opens.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $exe = Join-Path ([Environment]::SystemDirectory) 'rstrui.exe'
    $text = Get-AkariText -Key 'log.msg.rstrui'
    if (-not ((Test-AkariShouldChange -Target $exe -Action $text) -and $PSCmdlet.ShouldProcess($exe, $text))) {
        Write-AkariLog -Level INFO -Message $text -Simulado
        Show-AkariToast -Text (Get-AkariText -Key 'backup.simulado.rstrui')
        return
    }
    try {
        Start-Process -FilePath $exe -ErrorAction Stop
        Write-AkariLog -Level INFO -Message $text
    } catch {
        Show-AkariUnexpectedError -Exception $_.Exception
    }
}

function Request-AkariBackupProtectionSetting {
    <#
    .SYNOPSIS
        "Ativar protecao": explains what opens and asks before opening the Windows dialog.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariBackupState
    $drive = [string](Get-AkariObjectValue -InputObject (Get-AkariObjectValue -InputObject $state.Data -Name 'Protecao') -Name 'Drive' -Default '')
    if (-not $drive) { $drive = [string]$env:SystemDrive }
    Show-AkariMessage -Title (Get-AkariText -Key 'backup.espaco.ativar.confirmar.titulo') -Text (Get-AkariText -Key 'backup.espaco.ativar.confirmar.texto' -Arguments @($drive)) `
        -ConfirmText (Get-AkariText -Key 'backup.espaco.ativar.confirmar.botao') -CancelText (Get-AkariText -Key 'comum.cancelar') `
        -OnConfirm { Start-AkariBackupProtectionSetting }
}

function Start-AkariBackupProtectionSetting {
    <#
    .SYNOPSIS
        "Ativar protecao": opens the System Protection tab of Windows (SystemPropertiesProtection.exe
        by absolute path) so the user turns it on there. In -DryRun nothing opens.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $exe = Join-Path ([Environment]::SystemDirectory) 'SystemPropertiesProtection.exe'
    $text = Get-AkariText -Key 'log.msg.protecaoSistema'
    if (-not ((Test-AkariShouldChange -Target $exe -Action $text) -and $PSCmdlet.ShouldProcess($exe, $text))) {
        Write-AkariLog -Level INFO -Message $text -Simulado
        Show-AkariToast -Text (Get-AkariText -Key 'backup.simulado.protecao')
        return
    }
    try {
        Start-Process -FilePath $exe -ErrorAction Stop
        Write-AkariLog -Level INFO -Message $text
    } catch {
        Show-AkariUnexpectedError -Exception $_.Exception
    }
}

function Request-AkariBackupDelete {
    <#
    .SYNOPSIS
        Trash button: confirmation (session -> Recycle Bin; Akari restore point -> deleted for good).
    .PARAMETER Item
        BackupEntry.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Item
    )
    if (-not [bool]$Item['Removivel']) { return }
    if (Test-AkariFlowBusy) { return }
    $state = Get-AkariBackupState
    $when = Get-AkariText -Key 'tempo.dataHora' -Arguments @((Format-AkariDate -Date ([datetime]$Item['Data']) -Format dataCurta), [string]$Item['Hora'])
    $name = Join-AkariBackupText -Part @([string]$Item['Titulo'], $when)
    if ([string]$Item['Tipo'] -eq 'ponto') {
        $state.Pending = @{ Tipo = 'ponto'; Sequencia = [int]$Item['Sequencia']; SessaoId = $null }
        Show-AkariMessage -Title (Get-AkariText -Key 'backup.excluir.titulo') -Text (Get-AkariText -Key 'backup.excluir.texto' -Arguments @($name)) `
            -ConfirmText (Get-AkariText -Key 'backup.excluir.botao') -CancelText (Get-AkariText -Key 'comum.cancelar') -Danger `
            -OnConfirm { Invoke-AkariBackupDeleteConfirmed } -OnCancel { (Get-AkariBackupState).Pending = $null }
    } else {
        $state.Pending = @{ Tipo = 'sessao'; Sequencia = $null; SessaoId = [string]$Item['SessaoId'] }
        $text = Get-AkariText -Key 'backup.excluir.sessao.texto' -Arguments @($name)
        # The undo of the tweaks reads the newest 'aplicacao' session (and "voltar o desfazer" the
        # 'desfazer' one): deleting it makes them fall back to the previous session
        if (@('aplicacao', 'desfazer') -contains [string]$Item['TipoSessao']) {
            $text = $text + [Environment]::NewLine + [Environment]::NewLine + (Get-AkariText -Key 'backup.excluir.sessao.desfazer')
        }
        Show-AkariMessage -Title (Get-AkariText -Key 'backup.excluir.sessao.titulo') -Text $text `
            -ConfirmText (Get-AkariText -Key 'backup.excluir.sessao.botao') -CancelText (Get-AkariText -Key 'comum.cancelar') -Danger `
            -OnConfirm { Invoke-AkariBackupDeleteConfirmed } -OnCancel { (Get-AkariBackupState).Pending = $null }
    }
}

function Invoke-AkariBackupDeleteConfirmed {
    <#
    .SYNOPSIS
        OnConfirm of the delete dialog: session to the Recycle Bin (UI thread, a rename) or
        the restore point in an exclusive job.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariBackupState
    $pending = $state.Pending
    $state.Pending = $null
    if ($null -eq $pending) { return }
    if (Test-AkariFlowBusy) { return }
    if ($pending.Tipo -eq 'ponto') {
        Invoke-AkariBackupPointDeleteJob -Sequencia ([int]$pending.Sequencia)
        return
    }
    $id = [string]$pending.SessaoId
    if ($id -notmatch '^\d{4}-\d{2}-\d{2}_\d{4}(\d{2})?(-\d+)?$') { return }
    $result = Remove-AkariBackupSessionFolder -SessionId $id -Confirm:$false
    switch ($result) {
        'ok' { Show-AkariToast -Text (Get-AkariText -Key 'backup.excluir.feito') }
        'ausente' { Show-AkariToast -Text (Get-AkariText -Key 'backup.excluir.feito') }
        'simulado' { Show-AkariToast -Text (Get-AkariText -Key 'backup.excluir.simulado') }
        'cancelado' { Show-AkariToast -Text (Get-AkariText -Key 'backup.excluir.cancelado') }
        default { Show-AkariToast -Text (Get-AkariText -Key 'backup.excluir.falhou') }
    }
    if (@('ok', 'ausente') -contains $result) { Invoke-AkariPageRefresh -Name @('Backup', 'Painel') }
}

function Remove-AkariBackupSessionFolder {
    <#
    .SYNOPSIS
        Moves a backup session folder to the Recycle Bin, never outside the backups folder.
    .DESCRIPTION
        The folder must be a direct child of Get-AkariPath -Name Backups, named like a
        session id, a real folder (not a link) with session.json, and neither the backups
        folder nor the data folder may be a link; anything else is refused with AVISO.
        Move-AkariItemToRecycleBin (core) moves it: when it cannot go to the Recycle Bin,
        Windows asks before deleting it for good and a cancel there deletes nothing. In -DryRun
        nothing moves (log line with [simulacao]).
    .PARAMETER SessionId
        Session id (folder name).
    .OUTPUTS
        ok, ausente (folder already gone), simulado, cancelado, recusado or erro.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^\d{4}-\d{2}-\d{2}_\d{4}(\d{2})?(-\d+)?$')]
        [string]$SessionId
    )
    $root = Get-AkariPath -Name Backups
    $dir = Join-Path $root $SessionId
    if (-not [System.IO.Directory]::Exists($dir)) { return 'ausente' }
    if (-not (Test-AkariBackupSessionFolder -Path $dir -BackupRoot $root -DataRoot (Get-AkariPath -Name DataRoot))) {
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.backup.foraDaPasta' -Arguments @($dir))
        return 'recusado'
    }
    $text = Get-AkariText -Key 'log.msg.backup.lixeira' -Arguments @($SessionId)
    if (-not ((Test-AkariShouldChange -Target $dir -Action $text) -and $PSCmdlet.ShouldProcess($dir, $text))) {
        Write-AkariLog -Level INFO -Message $text -Simulado
        return 'simulado'
    }
    $result = Move-AkariItemToRecycleBin -Path $dir -Confirm:$false
    switch ([string](Get-AkariObjectValue -InputObject $result -Name 'Status' -Default 'erro')) {
        'ok' {
            Write-AkariLog -Level INFO -Message $text
            return 'ok'
        }
        'cancelado' {
            Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.backup.lixeiraCancelada' -Arguments @($SessionId))
            return 'cancelado'
        }
        'simulado' {
            Write-AkariLog -Level INFO -Message $text -Simulado
            return 'simulado'
        }
    }
    Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($SessionId, [string](Get-AkariObjectValue -InputObject $result -Name 'Erro' -Default '')))
    return 'erro'
}

function Invoke-AkariBackupPointDeleteJob {
    <#
    .SYNOPSIS
        Deletes an Akari restore point (Remove-AkariRestorePoint) in an exclusive job.
    .PARAMETER Sequencia
        Sequence number of the point.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$Sequencia
    )
    $state = Get-AkariBackupState
    try {
        $state.DeleteJob = Invoke-AkariAsync -Name 'backup-excluir-ponto' -Exclusive -Arguments @{ Sequencia = $Sequencia } -ScriptBlock {
            param($Job, $Arguments)
            $null = $Job
            $seq = [int]$Arguments.Sequencia
            # Read again right before deleting: only a point Windows marks as created by Akari
            $point = @(Get-AkariRestorePoint | Where-Object { $null -ne $_ -and [int]$_.Sequencia -eq $seq }) | Select-Object -First 1
            if ($null -eq $point -or -not [bool]$point.CriadoPeloAkari) {
                Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.ponto.naoAkari' -Arguments @($seq))
                return [pscustomobject]@{ Ok = $false; Simulado = $false; Recusado = $true }
            }
            $ok = [bool](Remove-AkariRestorePoint -Sequencia $seq -Confirm:$false)
            [pscustomobject]@{ Ok = $ok; Simulado = [bool](Get-AkariRuntime).DryRun; Recusado = $false }
        } -OnDone { param($Result) Complete-AkariBackupPointDelete -Result $Result }
    } catch {
        $state.DeleteJob = $null
        if ($_.Exception.Message -match 'AkariBusy' -or $_.FullyQualifiedErrorId -match 'AkariBusy') { [void](Test-AkariFlowBusy); return }
        Show-AkariUnexpectedError -Exception $_.Exception
    }
}

function Complete-AkariBackupPointDelete {
    <#
    .SYNOPSIS
        OnDone of the restore point delete job: toast and refresh.
    .PARAMETER Result
        Async result { Status; Output; Error }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result
    )
    (Get-AkariBackupState).DeleteJob = $null
    $data = $null
    if ([string](Get-AkariObjectValue -InputObject $Result -Name 'Status') -eq 'Completed') {
        $output = @(Get-AkariObjectValue -InputObject $Result -Name 'Output' -Default @())
        if ($output.Count -gt 0) { $data = $output[$output.Count - 1] }
    } else {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @([string](Get-AkariObjectValue -InputObject $Result -Name 'Error')))
    }
    if ([bool](Get-AkariObjectValue -InputObject $data -Name 'Recusado' -Default $false)) {
        Show-AkariToast -Text (Get-AkariText -Key 'backup.excluir.recusado')
        Invoke-AkariPageRefresh -Name @('Backup')
        return
    }
    if ($null -eq $data -or -not [bool](Get-AkariObjectValue -InputObject $data -Name 'Ok' -Default $false)) {
        Show-AkariToast -Text (Get-AkariText -Key 'backup.excluir.falhou')
        return
    }
    if ([bool](Get-AkariObjectValue -InputObject $data -Name 'Simulado' -Default $false)) {
        Show-AkariToast -Text (Get-AkariText -Key 'backup.excluir.simulado')
        return
    }
    Show-AkariToast -Text (Get-AkariText -Key 'backup.excluir.ponto.feito')
    Invoke-AkariPageRefresh -Name @('Backup', 'Painel')
}

function Open-AkariBackupFolder {
    <#
    .SYNOPSIS
        "Abrir pasta de backups" (the data folder while no backup was saved yet).
    #>
    [CmdletBinding()]
    param()
    $path = Get-AkariPath -Name Backups
    if (-not [System.IO.Directory]::Exists($path)) { $path = Get-AkariPath -Name DataRoot }
    Open-AkariPath -Path $path
}

# ---------------------------------------------------------------- page contract

function Initialize-AkariBackupPage {
    <#
    .SYNOPSIS
        First navigation: loads Backup.xaml, creates the collections and wires the events.
    .OUTPUTS
        The page root (UserControl).
    #>
    [CmdletBinding()]
    param()
    $ErrorActionPreference = 'Stop'
    $script:AkariBackup = $null
    $state = Get-AkariBackupState
    $root = Import-AkariXaml -Path (Join-Path (Get-AkariPath -Name Src) 'ui\pages\Backup.xaml')
    $state.Root = $root

    $UI.Backup_CriarPonto.Add_Click({ Invoke-AkariRestorePointFlow })
    $UI.Backup_SoRegistro.Add_Click({ Invoke-AkariManualBackupFlow })
    $UI.Backup_AtivarProtecao.Add_Click({ Request-AkariBackupProtectionSetting })
    $UI.Backup_TentarDeNovo.Add_Click({ Invoke-AkariBackupDataJob })
    $UI.Backup_AbrirPasta.Add_Click({ Open-AkariBackupFolder })
    $UI.Backup_DesfazerTudo.Add_Click({ Invoke-AkariUndoAllFlow })
    $UI.Backup_FiltroTudo.Add_Checked({ Select-AkariBackupFilter -Id 'tudo' })
    $UI.Backup_FiltroPontos.Add_Checked({ Select-AkariBackupFilter -Id 'pontos' })
    $UI.Backup_FiltroRegistro.Add_Checked({ Select-AkariBackupFilter -Id 'registro' })
    $UI.Backup_Lista.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] {
            param($s, $e)
            $null = $s
            $b = $e.OriginalSource
            if ($null -eq $b) { return }
            $action = [string]$b.Uid
            if (@('expandir', 'restaurar', 'excluir') -notcontains $action) { return }
            $e.Handled = $true
            try { Invoke-AkariBackupEntryAction -Action $action -Item $b.DataContext }
            catch { Show-AkariUnexpectedError -Exception $_.Exception }
        }, $true)

    Initialize-AkariBackupData
    Show-AkariBackupProtection -Protection (Get-AkariShellState).Protection -Admin ([bool](Get-AkariRuntime).Admin)
    Sync-AkariBackupView
    return $root
}

function Enter-AkariBackupPage {
    <#
    .SYNOPSIS
        Page shown: reads the timeline and the protection again (job).
    .PARAMETER Parameter
        Not used by Backup.
    #>
    [CmdletBinding()]
    param(
        [hashtable]$Parameter
    )
    $null = $Parameter
    if ($null -eq (Get-AkariBackupState).Root) { return }
    Invoke-AkariBackupDataJob
}

function Exit-AkariBackupPage {
    <#
    .SYNOPSIS
        Page hidden: a pending delete confirmation is forgotten.
    #>
    [CmdletBinding()]
    param()
    $state = Get-AkariBackupState
    if ($null -ne $state.Pending -and $null -eq (Get-AkariShellState).DialogCurrent) { $state.Pending = $null }
}

function Sync-AkariBackupPage {
    <#
    .SYNOPSIS
        After startup or a flow (restore point, manual backup, restore, apply): reads again.
    #>
    [CmdletBinding()]
    param()
    if ($null -eq (Get-AkariBackupState).Root) { return }
    Invoke-AkariBackupDataJob
}
