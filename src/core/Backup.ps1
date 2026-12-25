Set-StrictMode -Version Latest
# Akari Optimizer v5 - restore points, backup sessions (backups\<id>\session.json) and history.json.
# Contract: docs/ARCHITECTURE.md sections 5, 10, 13.6, 19.2 and 22.3.
# This file only defines functions (it is also loaded by the async workers).

# ---------------------------------------------------------------- system protection / restore points

function Get-AkariSystemProtection {
    <#
    .SYNOPSIS
        System protection (System Restore) state and shadow storage usage of a drive.
    .PARAMETER Drive
        Drive letter (default $env:SystemDrive).
    .OUTPUTS
        [pscustomobject] { Drive; Habilitada (bool or $null); UsadoGB; MaximoGB; Percentual }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([ValidatePattern('^[A-Za-z]:\\?$')][string]$Drive = $env:SystemDrive)
    $ErrorActionPreference = 'Stop'
    $letter = $Drive.Substring(0, 1).ToUpperInvariant() + ':'
    $result = [pscustomobject]@{ Drive = $letter; Habilitada = $null; UsadoGB = $null; MaximoGB = $null; Percentual = $null }
    try {
        $v = Get-AkariRegistryValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SPP\Clients' -Name '{09F7EDC5-294E-4180-AF6A-FB0E6A0E9513}'
        $token = '(' + $letter.Substring(0, 1) + '%3A)'
        $result.Habilitada = $false
        if ($v.Existe) {
            foreach ($line in @($v.Valor)) { if (([string]$line).IndexOf($token, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { $result.Habilitada = $true } }
        }
    } catch {
        Write-Verbose ('system protection state: ' + $_.Exception.Message)
    }
    try {
        $vol = Get-CimInstance -ClassName Win32_Volume -Filter ("DriveLetter='{0}'" -f $letter) -ErrorAction Stop | Select-Object -First 1
        if ($null -ne $vol) {
            $storage = @(Get-CimInstance -ClassName Win32_ShadowStorage -ErrorAction Stop | Where-Object { $null -ne $_.Volume -and [string]$_.Volume.DeviceID -eq [string]$vol.DeviceID }) | Select-Object -First 1
            if ($null -ne $storage) {
                $max = [double]$storage.MaxSpace
                if ($max -le 0 -or $max -gt [double]$vol.Capacity) { $max = [double]$vol.Capacity }
                $used = [double]$storage.UsedSpace
                $result.UsadoGB = [math]::Round($used / 1GB, 1)
                $result.MaximoGB = [math]::Round($max / 1GB, 1)
                if ($max -gt 0) { $result.Percentual = [int][math]::Round($used / $max * 100) }
            }
        }
    } catch {
        Write-Verbose ('shadow storage: ' + $_.Exception.Message)
    }
    return $result
}

function Enable-AkariSystemProtection {
    <#
    .SYNOPSIS
        Turns on system protection of a drive (Enable-ComputerRestore).
    .PARAMETER Drive
        Drive letter (default $env:SystemDrive).
    .OUTPUTS
        [bool] ($true in simulation)
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param([ValidatePattern('^[A-Za-z]:\\?$')][string]$Drive = $env:SystemDrive)
    $ErrorActionPreference = 'Stop'
    $letter = $Drive.Substring(0, 1).ToUpperInvariant() + ':'
    $msg = Get-AkariText -Key 'log.msg.ponto.protecaoAtivada' -Arguments @($letter)
    if (-not ((Test-AkariShouldChange -Target $letter -Action $msg) -and $PSCmdlet.ShouldProcess($letter, $msg))) { Write-AkariLog -Level INFO -Message $msg -Simulado; return $true }
    try {
        Enable-ComputerRestore -Drive ($letter + '\') -ErrorAction Stop
        Write-AkariLog -Level INFO -Message $msg
        return $true
    } catch {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.ponto.falhou' -Arguments @($_.Exception.Message))
        return $false
    }
}

function Get-AkariRestorePoint {
    <#
    .SYNOPSIS
        System restore points (empty when they cannot be read).
    .OUTPUTS
        { Sequencia; Descricao; Data; CriadoPeloAkari }[] oldest first.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    $ErrorActionPreference = 'Stop'
    $points = @()
    try { $points = @(Get-ComputerRestorePoint -ErrorAction Stop) } catch { Write-Verbose ('restore points: ' + $_.Exception.Message) }
    $akari = 'Akari ' + [char]0x00B7 + ' '
    $list = foreach ($p in $points) {
        if ($null -eq $p) { continue }
        $data = $null
        try { $data = [System.Management.ManagementDateTimeConverter]::ToDateTime([string]$p.CreationTime) } catch { $data = $null }
        $desc = [string]$p.Description
        [pscustomobject]@{
            Sequencia       = [int]$p.SequenceNumber
            Descricao       = $desc
            Data            = $data
            CriadoPeloAkari = $desc.StartsWith($akari, [System.StringComparison]::OrdinalIgnoreCase)
        }
    }
    @($list) | Sort-Object -Property Sequencia
}

function New-AkariRestorePoint {
    <#
    .SYNOPSIS
        Creates a restore point with the protocol of ARCHITECTURE 10.1.
    .DESCRIPTION
        Policy DisableSR/DisableConfig = 1 -> not created (BloqueadoPorPolitica), policy untouched.
        Protection off -> turned on. SystemRestorePointCreationFrequency is set to 0 only while the
        point is created and restored in 'finally'. -DryRun / -WhatIf -> Simulado.
    .PARAMETER Description
        Description (starts with "Akari . ").
    .OUTPUTS
        [pscustomobject] { Ok; Sequencia; Descricao; JaExistiam; BloqueadoPorPolitica; Erro; Simulado }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][ValidateLength(1, 256)][string]$Description)
    $ErrorActionPreference = 'Stop'
    $res = [pscustomobject]@{ Ok = $false; Sequencia = $null; Descricao = $Description; JaExistiam = $false; BloqueadoPorPolitica = $false; Erro = $null; Simulado = $false }
    $before = @(Get-AkariRestorePoint)
    $res.JaExistiam = ($before.Count -gt 0)

    $policy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore'
    foreach ($n in @('DisableSR', 'DisableConfig')) {
        $v = Get-AkariRegistryValue -Path $policy -Name $n
        if ($v.Existe -and $v.Tipo -eq 'DWord' -and [uint32]$v.Valor -eq 1) {
            $res.BloqueadoPorPolitica = $true
            Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.ponto.politica')
            return $res
        }
    }

    $action = Get-AkariText -Key 'log.msg.ponto.criando' -Arguments @($Description)
    if (-not ((Test-AkariShouldChange -Target 'SystemRestore' -Action $action) -and $PSCmdlet.ShouldProcess('SystemRestore', $action))) { Write-AkariLog -Level INFO -Message $action -Simulado;
        $res.Simulado = $true
        return $res
    }
    Write-AkariLog -Level INFO -Message $action

    $prot = Get-AkariSystemProtection
    if ($prot.Habilitada -eq $false) { [void](Enable-AkariSystemProtection -Drive $prot.Drive -Confirm:$false) }

    $freqKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $freqName = 'SystemRestorePointCreationFrequency'
    $original = Get-AkariRegistryValue -Path $freqKey -Name $freqName
    try {
        [void](Set-AkariRegistryValue -Path $freqKey -Name $freqName -Type DWord -Value 0 -Confirm:$false)
        try {
            Checkpoint-Computer -Description $Description -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningAction SilentlyContinue
        } catch {
            $res.Erro = $_.Exception.Message
        }
    } catch {
        $res.Erro = $_.Exception.Message
    } finally {
        try {
            if ($original.Existe) { [void](Set-AkariRegistryValue -Path $freqKey -Name $freqName -Type $original.Tipo -Value $original.Valor -Confirm:$false) }
            else { [void](Remove-AkariRegistryValue -Path $freqKey -Name $freqName -Confirm:$false) }
        } catch {
            Write-AkariLog -Level AVISO -Prefix 'reg' -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($freqName, $_.Exception.Message))
        }
    }

    $after = @(Get-AkariRestorePoint)
    $known = @{}
    foreach ($b in $before) { $known[[int]$b.Sequencia] = $true }
    $new = @($after | Where-Object { -not $known.ContainsKey([int]$_.Sequencia) } | Sort-Object -Property Sequencia)
    if ($new.Count -gt 0) {
        $last = $new[$new.Count - 1]
        $res.Ok = $true
        $res.Sequencia = [int]$last.Sequencia
        if ($last.Descricao) { $res.Descricao = $last.Descricao }
        Write-AkariLog -Level OK -Message (Get-AkariText -Key 'log.msg.ponto.criado' -Arguments @($res.Sequencia))
    } elseif ($after.Count -gt 0) {
        $res.JaExistiam = $true
    } else {
        $motivo = $res.Erro
        if (-not $motivo) { $motivo = '-' }
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.ponto.falhou' -Arguments @($motivo))
    }
    return $res
}

function Invoke-AkariInternalSrRemove {
    # SRRemoveRestorePoint of srclient.dll (P/Invoke compiled by Add-AkariType); returns the Win32 code
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][int]$Sequencia)
    $src = @'
namespace Akari
{
    public static class SrClient
    {
        [System.Runtime.InteropServices.DllImport("srclient.dll")]
        public static extern int SRRemoveRestorePoint(int index);
    }
}
'@
    $type = Add-AkariType -Name 'AkariSrClient' -TypeDefinition $src -TypeName 'Akari.SrClient'
    return [int]$type::SRRemoveRestorePoint($Sequencia)
}

function Remove-AkariRestorePoint {
    <#
    .SYNOPSIS
        Deletes a system restore point (SRRemoveRestorePoint).
    .PARAMETER Sequencia
        Sequence number of the point.
    .OUTPUTS
        [bool] ($true in simulation)
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param([Parameter(Mandatory)][ValidateRange(0, [int]::MaxValue)][int]$Sequencia)
    $ErrorActionPreference = 'Stop'
    $msg = Get-AkariText -Key 'log.msg.ponto.excluido' -Arguments @($Sequencia)
    if (-not ((Test-AkariShouldChange -Target ([string]$Sequencia) -Action $msg) -and $PSCmdlet.ShouldProcess([string]$Sequencia, $msg))) { Write-AkariLog -Level INFO -Message $msg -Simulado; return $true }
    try {
        $code = Invoke-AkariInternalSrRemove -Sequencia $Sequencia
        if ($code -ne 0) { throw ('SRRemoveRestorePoint: {0}' -f $code) }
        Write-AkariLog -Level INFO -Message $msg
        return $true
    } catch {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($Sequencia, $_.Exception.Message))
        return $false
    }
}

# ---------------------------------------------------------------- backup sessions

function New-AkariBackupSession {
    <#
    .SYNOPSIS
        New backup session in memory (the folder is created on the first write).
    .DESCRIPTION
        In -DryRun / -WhatIf the session is simulated: nothing is ever written in backups\.
    .PARAMETER Tipo
        aplicacao, desfazer, restauracao, manual or gpu.
    .PARAMETER Preset
        seguro, gamer or extremo.
    .PARAMETER Origem
        painel, tweaks, apps, gpu, scripts, backup or diagnostico.
    .OUTPUTS
        Session object.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateSet('aplicacao', 'desfazer', 'restauracao', 'manual', 'gpu')][string]$Tipo,
        [ValidateSet('seguro', 'gamer', 'extremo')][string]$Preset,
        [ValidateSet('painel', 'tweaks', 'apps', 'gpu', 'scripts', 'backup', 'diagnostico')][string]$Origem
    )
    $ErrorActionPreference = 'Stop'
    $simulado = (Get-AkariRuntime).DryRun -or (-not $PSCmdlet.ShouldProcess((Get-AkariPath -Name Backups), ('backup session ' + $Tipo)))
    $presetValue = $null
    if ($Preset) { $presetValue = $Preset }
    $origemValue = $null
    if ($Origem) { $origemValue = $Origem }
    return [pscustomobject]@{
        Id               = $null
        Tipo             = $Tipo
        Preset           = $presetValue
        Origem           = $origemValue
        Data             = (Get-Date)
        Itens            = [System.Collections.Generic.List[object]]::new()
        ItemIndex        = [System.Collections.Generic.Dictionary[string,object]]::new([System.StringComparer]::Ordinal)
        RegExports       = [System.Collections.Generic.List[object]]::new()
        ExportedKeys     = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        Pasta            = $null
        Simulado         = [bool]$simulado
        PontoRestauracao = $null
        HistoricoId      = $null
        Nip              = $null
        PerfilImportado  = $null
    }
}

function Get-AkariInternalSessionAcao {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Tipo)
    switch ($Tipo) {
        'desfazer' { return 'desfazer' }
        'restauracao' { return 'restaurar' }
    }
    return 'aplicar'
}

function Add-AkariInternalBackupItem {
    # Item of a session for a tweak (created when missing)
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Session, [Parameter(Mandatory)][string]$TweakId, [Parameter(Mandatory)][string]$TipoTweak)
    $item = $null
    if ($Session.ItemIndex.TryGetValue($TweakId, [ref]$item)) { return $item }
    $item = [pscustomobject]@{
        id            = $TweakId
        tipo          = $TipoTweak
        acao          = (Get-AkariInternalSessionAcao -Tipo $Session.Tipo)
        opcaoAnterior = $null
        registry      = [System.Collections.Generic.List[object]]::new()
        servicos      = [System.Collections.Generic.List[object]]::new()
        Seen          = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    }
    $Session.Itens.Add($item)
    $Session.ItemIndex[$TweakId] = $item
    return $item
}

function Get-AkariInternalPendingItem {
    # 'aplicacao' session: item of the tweak in the most recent session that touched it, when that
    # session is an application not undone since (review PR #6); otherwise $null
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Session, [Parameter(Mandatory)][string]$TweakId)
    if ($Session.Tipo -ne 'aplicacao') { return $null }
    foreach ($s in @(Get-AkariInternalSessionList)) {
        if ($Session.Id -and $s.Id -eq $Session.Id) { continue }
        foreach ($it in @(Get-AkariInternalMemberList -Object $s.Json -Name 'itens')) {
            if ([string]$it.id -ne $TweakId) { continue }
            if ([string]$s.Json.tipo -eq 'aplicacao') { return $it }
            return $null
        }
    }
    return $null
}

function Add-AkariBackupRegistryValue {
    <#
    .SYNOPSIS
        Records the current state of a registry value in the session (once per tweak, path and name).
    .PARAMETER Session
        Backup session.
    .PARAMETER TweakId
        Tweak id.
    .PARAMETER TipoTweak
        Tweak type (registry, regfile...).
    .PARAMETER Path
        Key path.
    .PARAMETER Name
        Value name.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Session,
        [Parameter(Mandatory)][string]$TweakId,
        [Parameter(Mandatory)][string]$TipoTweak,
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name
    )
    $ErrorActionPreference = 'Stop'
    $item = Add-AkariInternalBackupItem -Session $Session -TweakId $TweakId -TipoTweak $TipoTweak
    $display = (Split-AkariInternalRegistryPath -Path $Path).Display
    if (-not $item.Seen.Add('reg|' + $display + '|' + $Name)) { return }
    # Re-applying a tweak that was never undone keeps the ORIGINAL value of the earlier session
    $pending = Get-AkariInternalPendingItem -Session $Session -TweakId $TweakId
    $cmp = [System.StringComparison]::OrdinalIgnoreCase
    foreach ($old in @(Get-AkariInternalMemberList -Object $pending -Name 'registry')) {
        if ([string]::Equals([string]$old.path, $display, $cmp) -and [string]::Equals([string]$old.name, $Name, $cmp)) {
            $item.registry.Add([pscustomobject]@{ path = $display; name = $Name; chaveExistia = [bool]$old.chaveExistia; existia = [bool]$old.existia; type = (Get-AkariInternalMember -Object $old -Name 'type'); value = (Get-AkariInternalMember -Object $old -Name 'value') })
            return
        }
    }
    $cur = Get-AkariRegistryValue -Path $display -Name $Name
    if (-not $cur.ChaveExiste) {
        # Parent keys that do not exist either are recorded first (top-most first): undo removes them
        $missing = [System.Collections.Generic.List[string]]::new()
        $parent = $display.Substring(0, $display.LastIndexOf('\'))
        while ($parent.IndexOf('\') -gt 0 -and -not (Test-AkariInternalKeyExist -Path $parent)) {
            $missing.Insert(0, $parent)
            $parent = $parent.Substring(0, $parent.LastIndexOf('\'))
        }
        foreach ($m in $missing) {
            if ($item.Seen.Add('reg|' + $m + '|')) {
                $item.registry.Add([pscustomobject]@{ path = $m; name = ''; chaveExistia = $false; existia = $false; type = $null; value = $null })
            }
        }
    }
    $record = [pscustomobject]@{ path = $display; name = $Name; chaveExistia = [bool]$cur.ChaveExiste; existia = [bool]$cur.Existe; type = $null; value = $null }
    if ($cur.Existe) {
        $record.type = $cur.Tipo
        $record.value = $cur.Valor
    }
    $item.registry.Add($record)
}

function Add-AkariBackupService {
    <#
    .SYNOPSIS
        Records the current startup type and running state of a service in the session.
    .PARAMETER Session
        Backup session.
    .PARAMETER TweakId
        Tweak id.
    .PARAMETER TipoTweak
        Tweak type.
    .PARAMETER Name
        Service name.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Session,
        [Parameter(Mandatory)][string]$TweakId,
        [Parameter(Mandatory)][string]$TipoTweak,
        [Parameter(Mandatory)][string]$Name
    )
    $ErrorActionPreference = 'Stop'
    $item = Add-AkariInternalBackupItem -Session $Session -TweakId $TweakId -TipoTweak $TipoTweak
    if (-not $item.Seen.Add('svc|' + $Name)) { return }
    $pending = Get-AkariInternalPendingItem -Session $Session -TweakId $TweakId
    foreach ($old in @(Get-AkariInternalMemberList -Object $pending -Name 'servicos')) {
        if ([string]::Equals([string]$old.nome, $Name, [System.StringComparison]::OrdinalIgnoreCase)) {
            $item.servicos.Add([pscustomobject]@{ nome = $Name; existia = [bool]$old.existia; startup = (Get-AkariInternalMember -Object $old -Name 'startup'); rodando = (Get-AkariInternalMember -Object $old -Name 'rodando') })
            return
        }
    }
    $st = Get-AkariServiceState -Name $Name
    # Boot/System start types are not supported (not restorable): nothing to record
    if ($st.Existe -and @('Disabled', 'Manual', 'Automatic', 'AutomaticDelayed') -notcontains $st.Startup) { return }
    $record = [pscustomobject]@{ nome = $Name; existia = [bool]$st.Existe; startup = $null; rodando = $null }
    if ($st.Existe) {
        $record.startup = $st.Startup
        $record.rodando = [bool]$st.Rodando
    }
    $item.servicos.Add($record)
}

function Add-AkariBackupOption {
    <#
    .SYNOPSIS
        Records the option that was active before applying a tweak with 'opcoes'.
    .PARAMETER Session
        Backup session.
    .PARAMETER TweakId
        Tweak id.
    .PARAMETER OpcaoAnterior
        Option id reported by the detect ('nenhuma' when none).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Session,
        [Parameter(Mandatory)][string]$TweakId,
        [Parameter(Mandatory)][AllowEmptyString()][string]$OpcaoAnterior
    )
    $ErrorActionPreference = 'Stop'
    $item = Add-AkariInternalBackupItem -Session $Session -TweakId $TweakId -TipoTweak 'ps1'
    if ($null -ne $item.opcaoAnterior) { return }
    $pending = Get-AkariInternalPendingItem -Session $Session -TweakId $TweakId
    $old = Get-AkariInternalMember -Object $pending -Name 'opcaoAnterior'
    if ($old) { $item.opcaoAnterior = [string]$old } else { $item.opcaoAnterior = $OpcaoAnterior }
}

function Get-AkariInternalSessionFolder {
    # Folder of the session; reserves yyyy-MM-dd_HHmm, then _HHmmss, then -2, -3...
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Session)
    if ($Session.Pasta) { return $Session.Pasta }
    $root = Get-AkariPath -Name Backups
    if (-not [System.IO.Directory]::Exists($root)) { [void][System.IO.Directory]::CreateDirectory($root) }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $candidates = @($Session.Data.ToString('yyyy-MM-dd_HHmm', $inv), $Session.Data.ToString('yyyy-MM-dd_HHmmss', $inv))
    # Atomic reservation: a private temporary folder is renamed to the first free name
    # (Directory.Move fails when the destination exists, so two writers never share a folder)
    $tmp = Join-Path $root ('.reserva-' + [guid]::NewGuid().ToString('N'))
    [void][System.IO.Directory]::CreateDirectory($tmp)
    $id = $null
    $n = 1
    try {
        while ($null -eq $id) {
            $c = $candidates[1]
            if ($n -eq 1) { $c = $candidates[0] } elseif ($n -gt 2) { $c = '{0}-{1}' -f $candidates[1], ($n - 1) }
            if (-not [System.IO.Directory]::Exists((Join-Path $root $c))) {
                try { [System.IO.Directory]::Move($tmp, (Join-Path $root $c)); $id = $c } catch [System.IO.IOException] { Write-Verbose ('session folder taken: ' + $c) }
            }
            $n++
            if ($n -gt 1000) { throw 'no free backup session name' }
        }
    } finally {
        if ([System.IO.Directory]::Exists($tmp)) { [System.IO.Directory]::Delete($tmp, $true) }
    }
    $dir = Join-Path $root $id
    $Session.Id = $id
    $Session.Pasta = $dir
    return $dir
}

function Invoke-AkariInternalRegExport {
    # reg.exe export of one key (64-bit view); returns the exit code
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][string]$Key, [Parameter(Mandatory)][string]$File)
    $r = Invoke-AkariInternalNative -FilePath (Join-Path ([Environment]::SystemDirectory) 'reg.exe') -ArgumentList @('export', $Key, $File, '/y', '/reg:64')
    return [int]$r.ExitCode
}

function Export-AkariRegistryKey {
    <#
    .SYNOPSIS
        Exports a registry key to NNN.reg inside the session folder (reg export).
    .PARAMETER Session
        Backup session.
    .PARAMETER Key
        Key path (HKLM:\... or HKLM\...).
    .OUTPUTS
        'NNN.reg', or $null when the key does not exist, was already exported or in simulation.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][object]$Session,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Key
    )
    $ErrorActionPreference = 'Stop'
    $p = Split-AkariInternalRegistryPath -Path $Key
    if ($Session.ExportedKeys.Contains($p.RegName)) { return $null }
    if (-not (Test-AkariInternalKeyExist -Path $p.Display)) { return $null }
    $msg = Get-AkariText -Key 'log.msg.reg.exportado' -Arguments @($p.RegName)
    if ($Session.Simulado -or -not ((Test-AkariShouldChange -Target $p.RegName -Action $msg) -and $PSCmdlet.ShouldProcess($p.RegName, $msg))) { Write-AkariLog -Level INFO -Message $msg -Prefix 'reg' -Simulado; return $null }
    $dir = Get-AkariInternalSessionFolder -Session $Session
    $file = '{0:000}.reg' -f ($Session.RegExports.Count + 1)
    $code = Invoke-AkariInternalRegExport -Key $p.RegName -File (Join-Path $dir $file)
    if ($code -ne 0) { throw ('reg export {0}: {1}' -f $p.RegName, $code) }
    [void]$Session.ExportedKeys.Add($p.RegName)
    $Session.RegExports.Add([pscustomobject]@{ chave = $p.RegName; arquivo = $file })
    return $file
}

function Get-AkariInternalSessionExtraFile {
    # Files written in the session folder by other modules (e.g. the .nip of a gpu session)
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Session)
    if (-not $Session.Pasta -or -not [System.IO.Directory]::Exists($Session.Pasta)) { return }
    $known = @($Session.RegExports | ForEach-Object { [string]$_.arquivo }) + 'session.json'
    foreach ($f in [System.IO.Directory]::GetFiles($Session.Pasta)) {
        $name = [System.IO.Path]::GetFileName($f)
        if ($known -notcontains $name -and $name -notlike '*.tmp') { $name }
    }
}

function Test-AkariInternalSessionEmpty {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][object]$Session)
    if ($Session.Itens.Count -gt 0) { return $false }
    if ($Session.Nip) { return $false }
    if ($Session.Tipo -eq 'manual' -and $Session.RegExports.Count -gt 0) { return $false }
    if (@(Get-AkariInternalSessionExtraFile -Session $Session).Count -gt 0) { return $false }
    return $true
}

function Get-AkariBackupSessionPath {
    <#
    .SYNOPSIS
        Folder of a backup session (created on first use) for files attached by other modules (22.9).
    .DESCRIPTION
        Integrations write the exported .nip of a 'gpu' session here; Save-AkariBackupSession keeps the
        extra files (the first .nip found becomes the 'nip' field). A simulated session (-DryRun /
        -WhatIf) gets a temporary folder outside backups\, so nothing is written there.
    .PARAMETER Session
        Backup session.
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Session)
    $ErrorActionPreference = 'Stop'
    if ($Session.Simulado) {
        $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('akari-simulacao\' + [guid]::NewGuid().ToString('N'))
        [void][System.IO.Directory]::CreateDirectory($tmp)
        return $tmp
    }
    return (Get-AkariInternalSessionFolder -Session $Session)
}

function ConvertTo-AkariInternalSessionJson {
    # Session object -> backup-session.schema.json shape
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Session)
    $itens = foreach ($it in $Session.Itens) {
        $o = [ordered]@{ id = $it.id; tipo = $it.tipo; acao = $it.acao }
        if ($null -ne $it.opcaoAnterior) { $o.opcaoAnterior = $it.opcaoAnterior }
        if ($it.registry.Count -gt 0) {
            $o.registry = [object[]]@(foreach ($r in $it.registry) {
                    $v = [ordered]@{ path = $r.path; name = $r.name; chaveExistia = $r.chaveExistia; existia = $r.existia }
                    if ($r.existia) {
                        $v.type = $r.type
                        if ($r.value -is [array]) { $v.value = [object[]]@($r.value) } else { $v.value = $r.value }
                    }
                    [pscustomobject]$v
                })
        }
        if ($it.servicos.Count -gt 0) {
            $o.servicos = [object[]]@(foreach ($s in $it.servicos) {
                    $v = [ordered]@{ nome = $s.nome; existia = $s.existia }
                    if ($s.existia) { $v.startup = $s.startup; $v.rodando = $s.rodando }
                    [pscustomobject]$v
                })
        }
        [pscustomobject]$o
    }
    $ponto = $null
    if ($null -ne $Session.PontoRestauracao) {
        $ponto = [pscustomobject]@{ sequencia = [int]$Session.PontoRestauracao.Sequencia; descricao = [string]$Session.PontoRestauracao.Descricao }
    }
    $out = [ordered]@{
        versao           = 1
        id               = $Session.Id
        data             = $Session.Data.ToString('o')
        tipo             = $Session.Tipo
        preset           = $Session.Preset
        historicoId      = $Session.HistoricoId
        pontoRestauracao = $ponto
        itens            = [object[]]@($itens)
        regExports       = [object[]]@($Session.RegExports.ToArray())
        nip              = $Session.Nip
        perfilImportado  = $Session.PerfilImportado
    }
    if ($Session.Origem) { $out.origem = $Session.Origem }
    return [pscustomobject]$out
}

function Save-AkariBackupSession {
    <#
    .SYNOPSIS
        Writes session.json (empty sessions are not written; nothing in -DryRun / -WhatIf).
    .PARAMETER Session
        Backup session.
    .PARAMETER HistoryId
        Id of the history entry of this operation.
    .PARAMETER RestorePoint
        { Sequencia; Descricao } of the restore point created before.
    .OUTPUTS
        Session id or $null.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][object]$Session,
        [string]$HistoryId,
        [object]$RestorePoint
    )
    $ErrorActionPreference = 'Stop'
    if ($HistoryId) { $Session.HistoricoId = $HistoryId }
    if ($null -ne $RestorePoint) { $Session.PontoRestauracao = $RestorePoint }
    if ($Session.Simulado -or (Get-AkariRuntime).DryRun) { return $null }
    if (-not $PSCmdlet.ShouldProcess((Get-AkariPath -Name Backups), 'Save backup session')) { return $null }
    if (Test-AkariInternalSessionEmpty -Session $Session) {
        if ($Session.Pasta -and [System.IO.Directory]::Exists($Session.Pasta)) { [System.IO.Directory]::Delete($Session.Pasta, $true) }
        $Session.Pasta = $null
        $Session.Id = $null
        return $null
    }
    $dir = Get-AkariInternalSessionFolder -Session $Session
    if (-not $Session.Nip) {
        $nip = @(Get-AkariInternalSessionExtraFile -Session $Session | Where-Object { $_ -match '^[A-Za-z0-9._-]+\.nip$' }) | Select-Object -First 1
        if ($nip) { $Session.Nip = $nip }
    }
    Write-AkariJson -Path (Join-Path $dir 'session.json') -InputObject (ConvertTo-AkariInternalSessionJson -Session $Session) -Confirm:$false
    return $Session.Id
}

function Read-AkariInternalSessionFile {
    # Parsed session.json (cached by write time) or $null
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Folder)
    $file = Join-Path $Folder 'session.json'
    if (-not [System.IO.File]::Exists($file)) { return $null }
    $cache = Get-AkariInternalScriptValue -Name 'AkariSessionCache'
    if ($null -eq $cache) { $cache = @{}; $script:AkariSessionCache = $cache }
    $stamp = [System.IO.File]::GetLastWriteTimeUtc($file).Ticks
    $hit = $cache[$file]
    if ($null -ne $hit -and $hit.Stamp -eq $stamp) { return $hit.Value }
    try {
        $json = Read-AkariJson -Path $file
    } catch {
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.manifesto.erroArquivo' -Arguments @($file, $_.Exception.Message))
        return $null
    }
    $cache[$file] = @{ Stamp = $stamp; Value = $json }
    return $json
}

function Get-AkariInternalSessionList {
    # Every readable session, newest first
    [CmdletBinding()]
    param()
    $root = Get-AkariPath -Name Backups
    if (-not [System.IO.Directory]::Exists($root)) { return }
    $list = foreach ($d in [System.IO.Directory]::GetDirectories($root)) {
        $name = [System.IO.Path]::GetFileName($d)
        if ($name -notmatch '^\d{4}-\d{2}-\d{2}_\d{4}(\d{2})?(-\d+)?$') { continue }
        $json = Read-AkariInternalSessionFile -Folder $d
        if ($null -eq $json) { continue }
        $when = [datetime]::MinValue
        try { $when = [DateTimeOffset]::Parse([string]$json.data, [System.Globalization.CultureInfo]::InvariantCulture).UtcDateTime } catch { Write-Verbose ('session date: ' + $name) }
        [pscustomobject]@{ Id = $name; Folder = $d; When = $when; Json = $json }
    }
    @($list) | Sort-Object -Property @{ Expression = 'When'; Descending = $true }, @{ Expression = 'Id'; Descending = $true }
}

function Get-AkariBackupSession {
    <#
    .SYNOPSIS
        Backup sessions (summaries) or one complete session.
    .PARAMETER Id
        Session id (folder name); returns the complete session.json.
    .OUTPUTS
        Without -Id: { Id; Data; Tipo; Preset; Origem; QtdItens; QtdValores; QtdChaves; Chaves; TamanhoBytes; Caminho; PontoRestauracao }[] oldest first.
        With -Id: the session object (schema backup-session) or $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([ValidatePattern('^\d{4}-\d{2}-\d{2}_\d{4}(\d{2})?(-\d+)?$')][string]$Id)
    $ErrorActionPreference = 'Stop'
    if ($Id) {
        $dir = Join-Path (Get-AkariPath -Name Backups) $Id
        return (Read-AkariInternalSessionFile -Folder $dir)
    }
    $all = @(Get-AkariInternalSessionList)
    [array]::Reverse($all)
    foreach ($s in $all) {
        $j = $s.Json
        $itens = @(Get-AkariInternalMemberList -Object $j -Name 'itens' | Where-Object { $null -ne $_ })
        $valores = 0
        $leafs = [System.Collections.Generic.List[string]]::new()
        foreach ($it in $itens) {
            $regs = @(Get-AkariInternalMemberList -Object $it -Name 'registry' | Where-Object { $null -ne $_ })
            $svcs = @(Get-AkariInternalMemberList -Object $it -Name 'servicos' | Where-Object { $null -ne $_ })
            $valores += $regs.Count + $svcs.Count
            foreach ($r in $regs) { $leaf = ([string]$r.path).Split('\')[-1]; if (-not $leafs.Contains($leaf)) { $leafs.Add($leaf) } }
        }
        $exports = @(Get-AkariInternalMemberList -Object $j -Name 'regExports' | Where-Object { $null -ne $_ })
        if ($exports.Count -gt 0) {
            $leafs.Clear()
            foreach ($e in $exports) { $leaf = ([string]$e.chave).Split('\')[-1]; if (-not $leafs.Contains($leaf)) { $leafs.Add($leaf) } }
        }
        $size = 0L
        foreach ($f in [System.IO.Directory]::GetFiles($s.Folder)) { $size += ([System.IO.FileInfo]::new($f)).Length }
        $ponto = Get-AkariInternalMember -Object $j -Name 'pontoRestauracao'
        $pontoOut = $null
        if ($null -ne $ponto) { $pontoOut = [pscustomobject]@{ Sequencia = [int]$ponto.sequencia; Descricao = [string]$ponto.descricao } }
        [pscustomobject]@{
            Id               = $s.Id
            Data             = $s.When.ToLocalTime()
            Tipo             = [string]$j.tipo
            Preset           = Get-AkariInternalMember -Object $j -Name 'preset'
            Origem           = Get-AkariInternalMember -Object $j -Name 'origem'
            QtdItens         = $itens.Count
            QtdValores       = $valores
            QtdChaves        = $exports.Count
            Chaves           = [string[]]$leafs.ToArray()
            TamanhoBytes     = $size
            Caminho          = $s.Folder
            PontoRestauracao = $pontoOut
        }
    }
}

function Get-AkariInternalBackupItem {
    # Item of a tweak in the most recent session of a type (default 'aplicacao')
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$TweakId, [string]$Tipo = 'aplicacao')
    foreach ($s in @(Get-AkariInternalSessionList)) {
        if ([string]$s.Json.tipo -ne $Tipo) { continue }
        foreach ($it in @(Get-AkariInternalMemberList -Object $s.Json -Name 'itens')) {
            if ($null -ne $it -and [string]$it.id -eq $TweakId) { return $it }
        }
    }
    return $null
}

function Get-AkariBackupValue {
    <#
    .SYNOPSIS
        Previous value of a registry entry recorded by the most recent 'aplicacao' session of the tweak.
    .PARAMETER TweakId
        Tweak id.
    .PARAMETER Path
        Key path.
    .PARAMETER Name
        Value name.
    .OUTPUTS
        valorRegistro { path; name; chaveExistia; existia; type; value } or $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$TweakId,
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name
    )
    $ErrorActionPreference = 'Stop'
    $display = (Split-AkariInternalRegistryPath -Path $Path).Display
    $cmp = [System.StringComparison]::OrdinalIgnoreCase
    foreach ($s in @(Get-AkariInternalSessionList)) {
        if ([string]$s.Json.tipo -ne 'aplicacao') { continue }
        foreach ($it in @(Get-AkariInternalMemberList -Object $s.Json -Name 'itens')) {
            if ($null -eq $it -or [string]$it.id -ne $TweakId) { continue }
            foreach ($r in @(Get-AkariInternalMemberList -Object $it -Name 'registry')) {
                if ($null -ne $r -and [string]::Equals([string]$r.path, $display, $cmp) -and [string]::Equals([string]$r.name, $Name, $cmp)) { return $r }
            }
        }
    }
    return $null
}

function Get-AkariBackupServiceState {
    <#
    .SYNOPSIS
        Previous state of a service recorded by the most recent 'aplicacao' session of the tweak.
    .PARAMETER TweakId
        Tweak id.
    .PARAMETER Name
        Service name.
    .OUTPUTS
        estadoServico { nome; existia; startup; rodando } or $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$TweakId, [Parameter(Mandatory)][string]$Name)
    $ErrorActionPreference = 'Stop'
    foreach ($s in @(Get-AkariInternalSessionList)) {
        if ([string]$s.Json.tipo -ne 'aplicacao') { continue }
        foreach ($it in @(Get-AkariInternalMemberList -Object $s.Json -Name 'itens')) {
            if ($null -eq $it -or [string]$it.id -ne $TweakId) { continue }
            foreach ($r in @(Get-AkariInternalMemberList -Object $it -Name 'servicos')) {
                if ($null -ne $r -and [string]::Equals([string]$r.nome, $Name, [System.StringComparison]::OrdinalIgnoreCase)) { return $r }
            }
        }
    }
    return $null
}

function Get-AkariBackupOption {
    <#
    .SYNOPSIS
        Option that was active before the most recent application of a tweak with 'opcoes'.
    .PARAMETER TweakId
        Tweak id.
    .OUTPUTS
        [string] or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$TweakId)
    $ErrorActionPreference = 'Stop'
    foreach ($s in @(Get-AkariInternalSessionList)) {
        if ([string]$s.Json.tipo -ne 'aplicacao') { continue }
        foreach ($it in @(Get-AkariInternalMemberList -Object $s.Json -Name 'itens')) {
            if ($null -eq $it -or [string]$it.id -ne $TweakId) { continue }
            $o = Get-AkariInternalMember -Object $it -Name 'opcaoAnterior'
            if ($o) { return [string]$o }
        }
    }
    return $null
}

function Get-AkariInternalTweakForRestore {
    # Tweak of the manifest (imported quietly in workers) or $null
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$TweakId)
    $t = Get-AkariTweak -Id $TweakId
    if ($null -ne $t) { return $t }
    try {
        [void](Get-AkariInternalManifest)
        return (Get-AkariTweak -Id $TweakId)
    } catch {
        Write-Verbose ('manifest for restore: ' + $_.Exception.Message)
        return $null
    }
}

function Restore-AkariInternalSessionItem {
    # Restores one item of a session; returns { Status; Erro; Reboot }
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Item,
        [Parameter(Mandatory)][string]$SourceTipo,
        [AllowNull()][object]$Tweak,
        [object]$Job,
        [Parameter(Mandatory)][object]$Target
    )
    $id = [string]$Item.id
    $tipo = [string]$Item.tipo
    $regs = @(@(Get-AkariInternalMemberList -Object $Item -Name 'registry') | Where-Object { $null -ne $_ })
    $svcs = @(@(Get-AkariInternalMemberList -Object $Item -Name 'servicos') | Where-Object { $null -ne $_ })
    foreach ($r in $regs) { Add-AkariBackupRegistryValue -Session $Target -TweakId $id -TipoTweak $tipo -Path $r.path -Name $r.name }
    foreach ($s in $svcs) { Add-AkariBackupService -Session $Target -TweakId $id -TipoTweak $tipo -Name $s.nome }
    if ($regs.Count -eq 0 -and $svcs.Count -eq 0) { [void](Add-AkariInternalBackupItem -Session $Target -TweakId $id -TipoTweak $tipo) }
    [void](Save-AkariBackupSession -Session $Target -Confirm:$false)

    $simulado = (Get-AkariRuntime).DryRun
    [array]::Reverse($regs)
    foreach ($r in $regs) {
        $err = Restore-AkariInternalRegistryRecord -Record $r -Confirm:$false
        if ($err) { return [pscustomobject]@{ Status = 'erro'; Erro = $err; Reboot = $false } }
    }
    foreach ($s in $svcs) {
        if (-not $s.existia) { continue }
        $r = Set-AkariServiceStartup -Name $s.nome -Startup $s.startup -StartIfWasRunning:([bool]$s.rodando) -Confirm:$false
        if ($r.Simulado) { $simulado = $true }
        if (-not $r.Ok) { return [pscustomobject]@{ Status = 'erro'; Erro = (Get-AkariText -Key 'log.msg.svc.alterado' -Arguments @($s.nome, $r.Depois, $s.startup)); Reboot = $false } }
    }
    $reboot = $false
    if (($tipo -eq 'ps1' -or $tipo -eq 'bat') -and $regs.Count -eq 0 -and $svcs.Count -eq 0) {
        if ($null -eq $Tweak -or $SourceTipo -eq 'restauracao') { return [pscustomobject]@{ Status = 'pulado'; Erro = $null; Reboot = $false } }
        $opcoes = Get-AkariInternalMember -Object $Tweak -Name 'opcoes'
        $prev = Get-AkariInternalMember -Object $Item -Name 'opcaoAnterior'
        $validPrev = ($null -ne $opcoes -and $prev -and @(@($opcoes) | Where-Object { $_.id -eq $prev }).Count -gt 0)
        $rel = $null
        $opcao = $null
        if ($validPrev) { $rel = [string]$Tweak.aplicar; $opcao = [string]$prev }
        elseif ($SourceTipo -eq 'desfazer') { $rel = [string]$Tweak.aplicar; if ($null -ne $opcoes) { $opcao = [string]@($opcoes)[0].id } }
        else { $rel = [string](Get-AkariInternalMember -Object $Tweak -Name 'desfazer') }
        if (-not $rel) { return [pscustomobject]@{ Status = 'pulado'; Erro = $null; Reboot = $false } }
        $sr = Invoke-AkariInternalScriptResult -Tweak $Tweak -Relative $rel -Opcao $opcao -Job $Job
        if ($sr.Simulado) { $simulado = $true }
        if (-not $sr.Ok) { return [pscustomobject]@{ Status = 'erro'; Erro = $sr.Erro; Reboot = $false } }
        $reboot = $sr.Reboot
    }
    if ($simulado) { return [pscustomobject]@{ Status = 'simulado'; Erro = $null; Reboot = $false } }
    if ($null -ne $Tweak -and $Tweak.reiniciar) { $reboot = $true }
    return [pscustomobject]@{ Status = 'ok'; Erro = $null; Reboot = $reboot }
}

function Resolve-AkariInternalSessionFile {
    # File named by a session.json, validated by pattern and kept inside the session folder
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][AllowEmptyString()][string]$Name, [Parameter(Mandatory)][string]$Pattern)
    if ($Name -notmatch $Pattern) { throw ("invalid file name in session.json: '{0}'" -f $Name) }
    $root = [System.IO.Path]::GetFullPath($Folder).TrimEnd('\')
    $full = [System.IO.Path]::GetFullPath((Join-Path $root $Name))
    if (-not $full.StartsWith($root + '\', [System.StringComparison]::OrdinalIgnoreCase)) { throw ("file outside the session folder: '{0}'" -f $Name) }
    return $full
}

function Restore-AkariBackupSession {
    <#
    .SYNOPSIS
        Restores a backup session (values and services in reverse order; .reg import for 'manual';
        NVIDIA profile for 'gpu'), after saving the current state in a 'restauracao' session.
    .PARAMETER Id
        Session id.
    .PARAMETER Job
        Async job (progress, cancellation between items).
    .OUTPUTS
        BatchResult (Acao 'restaurar').
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidatePattern('^\d{4}-\d{2}-\d{2}_\d{4}(\d{2})?(-\d+)?$')][string]$Id,
        [object]$Job
    )
    $ErrorActionPreference = 'Stop'
    $batch = [pscustomobject]@{
        Acao = 'restaurar'; Preset = $null; Origem = 'backup'; Total = 0; Ok = 0; Pulado = 0; Erro = 0; Simulado = 0
        RequerReinicio = 0; Cancelado = $false; Abortado = $false; MotivoAborto = $null; Status = 'sucesso'
        Itens = @(); SessaoBackup = $null; PontoRestauracao = $null; HistoricoId = $null
    }
    $results = [System.Collections.Generic.List[object]]::new()
    $whatIf = $false
    try {
        $src = Get-AkariBackupSession -Id $Id
        if ($null -eq $src) { throw ("Backup session '{0}' not found" -f $Id) }
        Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.backup.restaurando' -Arguments @($Id))
        $whatIf = -not $PSCmdlet.ShouldProcess($Id, 'Restore backup session')
        $target = New-AkariBackupSession -Tipo restauracao -Origem backup -Confirm:$false
        $folder = Join-Path (Get-AkariPath -Name Backups) $Id
        $srcTipo = [string]$src.tipo

        $work = [System.Collections.Generic.List[object]]::new()
        if ($srcTipo -eq 'manual') {
            foreach ($e in @(Get-AkariInternalMemberList -Object $src -Name 'regExports')) { if ($null -ne $e) { $work.Add([pscustomobject]@{ Kind = 'reg'; Value = $e }) } }
        } elseif ($srcTipo -eq 'gpu') {
            $nip = Get-AkariInternalMember -Object $src -Name 'nip'
            if ($nip) { $work.Add([pscustomobject]@{ Kind = 'gpu'; Value = $nip }) }
        } else {
            $itens = @(@(Get-AkariInternalMemberList -Object $src -Name 'itens') | Where-Object { $null -ne $_ })
            [array]::Reverse($itens)
            foreach ($it in $itens) { $work.Add([pscustomobject]@{ Kind = 'item'; Value = $it }) }
        }
        $total = $work.Count
        $batch.Total = $total

        for ($i = 0; $i -lt $total; $i++) {
            if (Test-AkariAsyncCancel -Job $Job) { $batch.Cancelado = $true; break }
            $w = $work[$i]
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            $data = @{ Id = ''; Nome = ''; Prefixo = 'reg'; Acao = 'restaurar'; Status = 'ok'; RequerReinicio = $false; Mensagens = @(); Erro = $null; Opcao = $null; DuracaoMs = 0 }
            try {
                switch ($w.Kind) {
                    'reg' {
                        $data.Id = [string]$w.Value.chave
                        $data.Nome = [string]$w.Value.chave
                        Send-AkariAsyncProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'item'; Indice = $i + 1; Total = $total; Id = $data.Id; Nome = $data.Nome; Resultado = $null })
                        $file = Resolve-AkariInternalSessionFile -Folder $folder -Name ([string]$w.Value.arquivo) -Pattern '^\d{3}\.reg$'
                        $parsed = ConvertFrom-AkariRegFile -Path $file
                        $itemId = 'registro-{0:000}' -f ($i + 1)
                        foreach ($e in @($parsed.Entradas)) { Add-AkariBackupRegistryValue -Session $target -TweakId $itemId -TipoTweak 'regfile' -Path $e.path -Name $e.name }
                        [void](Save-AkariBackupSession -Session $target -Confirm:$false)
                        $imp = Invoke-AkariInternalRegImport -Path $file -Confirm:$false
                        if ($imp.Simulado) { $data.Status = 'simulado' }
                        elseif (-not $imp.Ok) { $data.Status = 'erro'; $data.Erro = $imp.Erro }
                    }
                    'gpu' {
                        $data.Id = [string]$w.Value
                        $data.Nome = [string]$w.Value
                        $data.Prefixo = 'gpu'
                        Send-AkariAsyncProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'item'; Indice = $i + 1; Total = $total; Id = $data.Id; Nome = $data.Nome; Resultado = $null })
                        if (-not (Get-Command -Name Import-AkariNvidiaProfile -ErrorAction SilentlyContinue)) { throw 'Import-AkariNvidiaProfile is not available' }
                        $g = Import-AkariNvidiaProfile -Path (Resolve-AkariInternalSessionFile -Folder $folder -Name ([string]$w.Value) -Pattern '^[A-Za-z0-9._-]+\.nip$') -Modo substituir -Job $Job
                        $data.Status = [string]$g.Status
                        $data.Erro = $g.Erro
                    }
                    'item' {
                        $tweak = Get-AkariInternalTweakForRestore -TweakId ([string]$w.Value.id)
                        $data.Id = [string]$w.Value.id
                        $data.Nome = $data.Id
                        if ($null -ne $tweak) { $data.Nome = Get-AkariText -Key ([string]$tweak.nome) }
                        $data.Prefixo = Get-AkariInternalTweakPrefix -Tipo ([string]$w.Value.tipo)
                        Send-AkariAsyncProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'item'; Indice = $i + 1; Total = $total; Id = $data.Id; Nome = $data.Nome; Resultado = $null })
                        $r = Restore-AkariInternalSessionItem -Item $w.Value -SourceTipo $srcTipo -Tweak $tweak -Job $Job -Target $target
                        $data.Status = $r.Status
                        $data.Erro = $r.Erro
                        $data.RequerReinicio = ($r.Status -eq 'ok' -and $r.Reboot)
                    }
                }
            } catch {
                $data.Status = 'erro'
                $data.Erro = $_.Exception.Message
            }
            if ($whatIf -and $data.Status -eq 'ok') { $data.Status = 'simulado' }
            if ((Get-AkariRuntime).DryRun -and $data.Status -eq 'ok') { $data.Status = 'simulado' }
            switch ($data.Status) {
                'ok' { $batch.Ok++; if ($data.RequerReinicio) { $batch.RequerReinicio++ }; Write-AkariLog -Level OK -Prefix $data.Prefixo -Message $data.Nome }
                'pulado' { $batch.Pulado++ }
                'erro' { $batch.Erro++; Write-AkariLog -Level ERRO -Prefix $data.Prefixo -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($data.Nome, $data.Erro)) }
                default { $batch.Simulado++; Write-AkariLog -Level OK -Prefix $data.Prefixo -Message $data.Nome -Simulado }
            }
            $data.DuracaoMs = [int]$watch.ElapsedMilliseconds
            $res = ConvertTo-AkariInternalItemResult -Data $data
            $results.Add($res)
            Send-AkariAsyncProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'itemFeito'; Indice = $i + 1; Total = $total; Id = $data.Id; Nome = $data.Nome; Resultado = $res })
        }
        $batch.Itens = $results.ToArray()
        $batch.Status = Get-AkariInternalBatchStatus -Batch $batch -WhatIfMode:$whatIf
        $sid = Save-AkariBackupSession -Session $target -Confirm:$false
        $batch.SessaoBackup = $sid
        if (($batch.Ok + $batch.Erro) -gt 0) {
            $hid = Add-AkariHistoryEntry -Entry $batch -Confirm:$false
            if ($hid) {
                $batch.HistoricoId = $hid
                if ($sid) { [void](Save-AkariBackupSession -Session $target -HistoryId $hid -Confirm:$false) }
                Write-AkariLog -Level INFO -Message (Get-AkariText -Key 'log.msg.historico')
            }
        }
    } catch {
        $batch.Abortado = $true
        $batch.MotivoAborto = $_.Exception.Message
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.erroInesperado' -Arguments @($_.Exception.Message))
    }
    $batch.Itens = $results.ToArray()
    $batch.Status = Get-AkariInternalBatchStatus -Batch $batch -WhatIfMode:$whatIf
    Send-AkariAsyncProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'fim'; Indice = $results.Count; Total = $batch.Total; Id = $null; Nome = $null; Resultado = $null })
    return $batch
}

function Remove-AkariBackupSession {
    <#
    .SYNOPSIS
        Deletes a backup session folder.
    .PARAMETER Id
        Session id.
    .OUTPUTS
        None.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][ValidatePattern('^\d{4}-\d{2}-\d{2}_\d{4}(\d{2})?(-\d+)?$')][string]$Id)
    $ErrorActionPreference = 'Stop'
    $dir = Join-Path (Get-AkariPath -Name Backups) $Id
    $msg = Get-AkariText -Key 'log.msg.backup.excluido' -Arguments @($Id)
    if (-not ((Test-AkariShouldChange -Target $dir -Action $msg) -and $PSCmdlet.ShouldProcess($dir, $msg))) { Write-AkariLog -Level INFO -Message $msg -Simulado; return }
    if ([System.IO.Directory]::Exists($dir)) { [System.IO.Directory]::Delete($dir, $true) }
    Write-AkariLog -Level INFO -Message $msg
}

function New-AkariManualRegistryBackup {
    <#
    .SYNOPSIS
        "Registry backup only": exports every key that the manifest touches into a 'manual' session.
    .PARAMETER Job
        Async job (progress per key).
    .OUTPUTS
        Session id, or $null (nothing exported or simulation).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string])]
    param([object]$Job)
    $ErrorActionPreference = 'Stop'
    try {
        $manifest = Get-AkariInternalManifest
        $keys = @(Get-AkariInternalBatchKey -Tweak @($manifest.Tweaks))
        $msg = Get-AkariText -Key 'log.msg.backup.salvando' -Count $keys.Count -Arguments @($keys.Count, (Get-AkariPath -Name Backups))
        if (-not ((Test-AkariShouldChange -Target (Get-AkariPath -Name Backups) -Action $msg) -and $PSCmdlet.ShouldProcess((Get-AkariPath -Name Backups), $msg))) { Write-AkariLog -Level INFO -Message $msg -Prefix 'reg' -Simulado; return $null }
        $session = New-AkariBackupSession -Tipo manual -Origem backup -Confirm:$false
        $n = 0
        foreach ($k in $keys) {
            $n++
            Send-AkariAsyncProgress -Job $Job -Data ([pscustomobject]@{ Etapa = 'backup'; Indice = $n; Total = $keys.Count; Id = $k; Nome = $k; Resultado = $null })
            try {
                [void](Export-AkariRegistryKey -Session $session -Key $k -Confirm:$false)
            } catch {
                Write-AkariLog -Level AVISO -Prefix 'reg' -Message (Get-AkariText -Key 'log.msg.item.erro' -Arguments @($k, $_.Exception.Message))
            }
        }
        $id = Save-AkariBackupSession -Session $session -Confirm:$false
        if ($id) {
            Write-AkariLog -Level INFO -Prefix 'reg' -Message (Get-AkariText -Key 'log.msg.backup.salvando' -Count $session.RegExports.Count -Arguments @($session.RegExports.Count, $id))
            Write-AkariLog -Level OK -Message (Get-AkariText -Key 'log.msg.backup.salvo' -Arguments @($id))
        }
        return $id
    } catch {
        Write-AkariLog -Level ERRO -Message (Get-AkariText -Key 'log.msg.backup.falhou' -Arguments @($_.Exception.Message))
        throw
    }
}

# ---------------------------------------------------------------- history

function Read-AkariInternalHistory {
    # history.json entries (oldest first); unreadable -> AVISO and empty
    [CmdletBinding()]
    param()
    $file = Get-AkariPath -Name History
    if (-not [System.IO.File]::Exists($file)) { return @() }
    try {
        $json = Read-AkariJson -Path $file
        $e = Get-AkariInternalMember -Object $json -Name 'entradas'
        if ($null -eq $e) { return @() }
        return @($e | Where-Object { $null -ne $_ })
    } catch {
        Write-AkariLog -Level AVISO -Message (Get-AkariText -Key 'log.msg.manifesto.erroArquivo' -Arguments @($file, $_.Exception.Message))
        return @()
    }
}

function Get-AkariHistory {
    <#
    .SYNOPSIS
        Entries of history.json, oldest first.
    .PARAMETER Last
        Only the last N entries.
    .OUTPUTS
        History entries.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([ValidateRange(1, 100000)][int]$Last)
    $ErrorActionPreference = 'Stop'
    $all = @(Read-AkariInternalHistory)
    if ($Last -and $all.Count -gt $Last) { $all = $all[($all.Count - $Last)..($all.Count - 1)] }
    foreach ($e in $all) { $e }
}

function ConvertTo-AkariInternalHistoryEntry {
    # BatchResult (or an entry already in the schema shape) -> history entry without id/data
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Entry)
    if (-not ((Test-AkariInternalMember -Object $Entry -Name 'Itens') -and (Test-AkariInternalMember -Object $Entry -Name 'Ok'))) {
        $o = [ordered]@{}
        foreach ($n in @('acao', 'preset', 'origem', 'status', 'itens', 'resumo', 'sessaoBackup', 'pontoRestauracao')) {
            if (Test-AkariInternalMember -Object $Entry -Name $n) { $o[$n] = Get-AkariInternalMember -Object $Entry -Name $n }
        }
        if ($o.Contains('itens')) { $o.itens = [object[]]@($o.itens | Where-Object { $null -ne $_ }) }
        return $o
    }
    $acao = [string]$Entry.Acao
    $origem = Get-AkariInternalMember -Object $Entry -Name 'Origem'
    if (-not $origem) {
        switch -Wildcard ($acao) {
            'apps-*' { $origem = 'apps' }
            'script' { $origem = 'scripts' }
            'gpu-importar' { $origem = 'gpu' }
            'restaurar' { $origem = 'backup' }
            default { $origem = 'tweaks' }
        }
    }
    $itens = foreach ($r in @($Entry.Itens)) {
        if ($null -eq $r -or @('ok', 'pulado', 'erro') -notcontains [string]$r.Status) { continue }
        $i = [ordered]@{ id = [string]$r.Id; status = [string]$r.Status; requerReinicio = [bool]$r.RequerReinicio }
        $op = Get-AkariInternalMember -Object $r -Name 'Opcao'
        if ($op -and [string]$op -match '^[a-z0-9]+(-[a-z0-9]+)*$') { $i.opcao = [string]$op }
        $err = Get-AkariInternalMember -Object $r -Name 'Erro'
        if ($err) {
            $m = [string]$err
            if ($m.Length -gt 1000) { $m = $m.Substring(0, 1000) }
            $i.mensagem = $m
        }
        [pscustomobject]$i
    }
    $status = [string]$Entry.Status
    if (@('sucesso', 'parcial', 'erro', 'cancelado') -notcontains $status) { $status = 'sucesso' }
    $ponto = $null
    $pr = Get-AkariInternalMember -Object $Entry -Name 'PontoRestauracao'
    if ($null -ne $pr) { $ponto = [pscustomobject]@{ sequencia = [int]$pr.Sequencia; descricao = [string]$pr.Descricao } }
    return [ordered]@{
        acao             = $acao
        preset           = (Get-AkariInternalMember -Object $Entry -Name 'Preset')
        origem           = $origem
        status           = $status
        itens            = [object[]]@($itens)
        resumo           = [pscustomobject]@{ ok = [int]$Entry.Ok; pulado = [int]$Entry.Pulado; erro = [int]$Entry.Erro; requerReinicio = [int]$Entry.RequerReinicio }
        sessaoBackup     = (Get-AkariInternalMember -Object $Entry -Name 'SessaoBackup')
        pontoRestauracao = $ponto
    }
}

function Add-AkariHistoryEntry {
    <#
    .SYNOPSIS
        Appends an entry to history.json (max 500 entries). Only exclusive jobs call it.
    .DESCRIPTION
        Accepts a BatchResult (converted) or an entry in the history schema shape. Nothing is written
        in -DryRun / -WhatIf.
    .PARAMETER Entry
        BatchResult or history entry.
    .OUTPUTS
        Entry id (yyyyMMdd-HHmmss[-n]) or $null.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Entry)
    $ErrorActionPreference = 'Stop'
    if ((Get-AkariRuntime).DryRun) { return $null }
    $file = Get-AkariPath -Name History
    if (-not $PSCmdlet.ShouldProcess($file, 'Add history entry')) { return $null }
    $e = ConvertTo-AkariInternalHistoryEntry -Entry $Entry
    $valid = @('aplicar', 'desfazer', 'restaurar', 'apps-instalar', 'apps-atualizar', 'apps-desinstalar', 'script', 'gpu-importar')
    if ($valid -notcontains [string]$e['acao']) { throw ("Invalid history 'acao': {0}" -f $e['acao']) }
    $all = [System.Collections.Generic.List[object]]::new()
    foreach ($x in @(Read-AkariInternalHistory)) { $all.Add($x) }
    $ids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($x in $all) { [void]$ids.Add([string](Get-AkariInternalMember -Object $x -Name 'id')) }
    $now = Get-Date
    $base = $now.ToString('yyyyMMdd-HHmmss', [System.Globalization.CultureInfo]::InvariantCulture)
    $id = $base
    $n = 2
    while ($ids.Contains($id)) { $id = '{0}-{1}' -f $base, $n; $n++ }
    $out = [ordered]@{ id = $id; data = $now.ToString('o') }
    foreach ($k in @($e.Keys)) { $out[$k] = $e[$k] }
    if (-not $out.Contains('itens')) { $out.itens = [object[]]@() }
    if (-not $out.Contains('resumo')) { $out.resumo = [pscustomobject]@{ ok = 0; pulado = 0; erro = 0; requerReinicio = 0 } }
    if (-not $out.Contains('status')) { $out.status = 'sucesso' }
    if (-not $out.Contains('origem') -or -not $out.origem) { $out.origem = 'tweaks' }
    $all.Add([pscustomobject]$out)
    while ($all.Count -gt 500) { $all.RemoveAt(0) }
    Write-AkariJson -Path $file -InputObject ([pscustomobject]@{ versao = 1; entradas = [object[]]$all.ToArray() }) -Confirm:$false
    return $id
}

function Get-AkariLastApply {
    <#
    .SYNOPSIS
        Most recent 'aplicar' entry with at least one item ok.
    .OUTPUTS
        History entry or $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    $ErrorActionPreference = 'Stop'
    $all = @(Read-AkariInternalHistory)
    for ($i = $all.Count - 1; $i -ge 0; $i--) {
        $e = $all[$i]
        $resumo = Get-AkariInternalMember -Object $e -Name 'resumo'
        if ([string]$e.acao -eq 'aplicar' -and $null -ne $resumo -and [int](Get-AkariInternalMember -Object $resumo -Name 'ok') -gt 0) { return $e }
    }
    return $null
}

function Get-AkariHistoryState {
    <#
    .SYNOPSIS
        State of a tweak according to the history (bat tweaks without detect, "Desfazer tudo").
    .PARAMETER TweakId
        Tweak id.
    .OUTPUTS
        'aplicado', 'nao-aplicado' or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$TweakId)
    $ErrorActionPreference = 'Stop'
    $all = @(Read-AkariInternalHistory)
    for ($i = $all.Count - 1; $i -ge 0; $i--) {
        $e = $all[$i]
        foreach ($it in @(Get-AkariInternalMemberList -Object $e -Name 'itens')) {
            if ($null -eq $it -or [string]$it.id -ne $TweakId -or [string]$it.status -ne 'ok') { continue }
            switch ([string]$e.acao) {
                'aplicar' { return 'aplicado' }
                'desfazer' { return 'nao-aplicado' }
                default { return $null }
            }
        }
    }
    return $null
}
