#Requires -Version 5.1
<#
.SYNOPSIS
    Inventories the V2 pack (read-only) and checks that every value/action is covered by config/*.json.

.DESCRIPTION
    Mechanical and reproducible part of the migration (docs/ARCHITECTURE.md, section 8; docs/PROMPT.md 0.6).
    NOTHING in the legacy folder is executed or written: .ps1 files are only parsed (AST), .reg/.bat
    files are only read as text, shortcuts are not even opened.

    Atoms extracted from the pack:
      - GPEDIT/*.reg                    every value of every key ("reg" / "reg-remove")
      - _scripts/*.ps1 and the .ps1 of "CMD Executaveis"
                                        Set-Reg / Remove-Reg / Set-Servico calls, system commands
                                        (powercfg, netsh, bcdedit, reg, DISM, Appx, services, ...),
                                        and the data tables they iterate (services, apps, NDIS keywords)
      - the non-launcher .bat/.cmd      every command line (for-loops expanded)
      - every other file                one "arquivo" atom (launchers, binaries, shortcuts, docs)

    Coverage of each atom, in this order:
      1. registry atom whose path+name exists in a registry entry of config/tweaks.json
         (apply value must equal "value"; -Desfazer value must equal "padrao")
      2. first rule of build/Migrate-LegacyMap.ps1 whose file and key patterns match
         (destination = an id that must exist in config/*.json, or "nao" with a reason)
      3. otherwise: pending (coverage below 100%).

.PARAMETER LegacyPath
    Folder of the V2 pack (read-only).

.PARAMETER Report
    Writes the coverage report (Markdown) to -ReportPath and returns the summary.

.PARAMETER ReportPath
    Report file. Default: docs/MIGRACAO.md.

.PARAMETER ConfigPath
    Folder with tweaks.json, scripts.json, ... Default: config/.

.OUTPUTS
    Without -Report: the atoms with their coverage. With -Report: { Total; Migrados; NaoMigrados; Pendentes; Divergencias; Cobertura; Relatorio }.

.EXAMPLE
    .\build\Migrate-Legacy.ps1 -LegacyPath ..\akari-optimizer\legacy -Report
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Container })]
    [string]$LegacyPath,

    [switch]$Report,

    [string]$ReportPath,

    [string]$ConfigPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
if (-not $ConfigPath) { $ConfigPath = Join-Path $repo 'config' }
if (-not $ReportPath) { $ReportPath = Join-Path $repo 'docs\MIGRACAO.md' }
. (Join-Path $PSScriptRoot 'Migrate-LegacyMap.ps1')

$legacy = (Resolve-Path -LiteralPath $LegacyPath).ProviderPath.TrimEnd('\')
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Get-AkariRelativePath {
    param([Parameter(Mandatory)][string]$FullName)
    $FullName.Substring($legacy.Length).TrimStart('\') -replace '\\', '/'
}

function Read-AkariLegacyText {
    # .reg files of the pack are UTF-16LE with BOM or ASCII; everything else UTF-8/ANSI
    param([Parameter(Mandatory)][string]$Path)
    $b = [System.IO.File]::ReadAllBytes($Path)
    if ($b.Length -ge 2 -and $b[0] -eq 0xFF -and $b[1] -eq 0xFE) { return [System.Text.Encoding]::Unicode.GetString($b, 2, $b.Length - 2) }
    if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { return [System.Text.Encoding]::UTF8.GetString($b, 3, $b.Length - 3) }
    return [System.Text.Encoding]::UTF8.GetString($b)
}

function ConvertTo-AkariRegPath {
    param([Parameter(Mandatory)][string]$Key)
    $k = $Key.Trim().TrimEnd('\')
    $k = $k -replace '^HKEY_LOCAL_MACHINE\\', 'HKLM:\' -replace '^HKEY_CURRENT_USER\\', 'HKCU:\' -replace '^HKEY_USERS\\', 'HKU:\'
    $k = $k -replace '^HKLM\\', 'HKLM:\' -replace '^HKCU\\', 'HKCU:\'
    return $k
}

function ConvertTo-AkariAtom {
    param(
        [string]$Arquivo, [string]$Tipo, [string]$Chave, [string]$Modo = 'aplicar',
        [string]$Path, [string]$Nome, [string]$TipoValor, [object]$Valor, [int]$Linha
    )
    [pscustomobject]@{
        Arquivo = $Arquivo; Tipo = $Tipo; Chave = $Chave; Modo = $Modo; Path = $Path; Nome = $Nome
        TipoValor = $TipoValor; Valor = $Valor; Linha = $Linha
        Destino = $null; Status = 'pendente'; Motivo = $null; Divergencia = $null
    }
}

# ------------------------------------------------------------------ .reg files
function Get-AkariRegFileAtom {
    param([Parameter(Mandatory)][System.IO.FileInfo]$File)
    $rel = Get-AkariRelativePath -FullName $File.FullName
    $chave = $null
    $n = 0
    foreach ($linha in ((Read-AkariLegacyText -Path $File.FullName) -split "`r?`n")) {
        $n++
        $l = $linha.Trim()
        if (-not $l -or $l.StartsWith(';') -or $l -like 'Windows Registry Editor*') { continue }
        if ($l -match '^\[(-?)(.+)\]$') { $chave = ConvertTo-AkariRegPath -Key $Matches[2]; continue }
        if ($l -match '^"(.+?)"=(.*)$') {
            $nome = $Matches[1]
            $dado = $Matches[2]
            $p = $chave
            if ($dado -eq '-') {
                ConvertTo-AkariAtom -Arquivo $rel -Tipo 'reg-remove' -Chave "$p\$nome" -Path $p -Nome $nome -Linha $n
            } elseif ($dado -match '^dword:([0-9a-fA-F]{8})$') {
                ConvertTo-AkariAtom -Arquivo $rel -Tipo 'reg' -Chave "$p\$nome" -Path $p -Nome $nome -TipoValor 'DWord' -Valor ([Convert]::ToUInt32($Matches[1], 16)) -Linha $n
            } elseif ($dado -match '^"(.*)"$') {
                ConvertTo-AkariAtom -Arquivo $rel -Tipo 'reg' -Chave "$p\$nome" -Path $p -Nome $nome -TipoValor 'String' -Valor $Matches[1] -Linha $n
            } else {
                ConvertTo-AkariAtom -Arquivo $rel -Tipo 'reg' -Chave "$p\$nome" -Path $p -Nome $nome -TipoValor 'Outro' -Valor $dado -Linha $n
            }
        }
    }
}

# ------------------------------------------------------------------ .ps1 files (AST only, never executed)
$script:ComandosDeSistema = @(
    'powercfg', 'powercfg.exe', 'netsh', 'netsh.exe', 'bcdedit', 'bcdedit.exe', 'reg', 'reg.exe', 'DISM', 'DISM.exe',
    'sfc', 'sfc.exe', 'ipconfig', 'ipconfig.exe', 'gpupdate', 'gpupdate.exe', 'usoclient', 'usoclient.exe',
    'fsutil', 'fsutil.exe', 'vssadmin', 'vssadmin.exe', 'pnputil', 'pnputil.exe', 'cleanmgr',
    'Get-AppxPackage', 'Remove-AppxPackage', 'Add-AppxPackage', 'Set-Service', 'Stop-Service', 'Start-Service',
    'Set-ItemProperty', 'New-ItemProperty', 'Remove-ItemProperty', 'Remove-Item', 'Rename-Item',
    'Set-NetAdapterAdvancedProperty', 'Disable-NetAdapterPowerManagement', 'Restart-NetAdapter', 'Export-Csv',
    'Set-DnsClientServerAddress', 'Set-CimInstance', 'Enable-ComputerRestore', 'Checkpoint-Computer',
    'Stop-Process', 'Start-Process', 'Clear-RecycleBin', 'Read-Host', 'Save-Estado', 'Set-Content'
)

function Get-AkariConstantMap {
    # "$x = 'text'" assignments, expanded in source order (simple constant propagation)
    param([Parameter(Mandatory)]$Ast)
    $map = @{}
    $todas = $Ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)
    foreach ($st in @($todas | Sort-Object -Property { $_.Extent.StartOffset })) {
        if ($st.Left -isnot [System.Management.Automation.Language.VariableExpressionAst]) { continue }
        $right = $st.Right
        if ($right -is [System.Management.Automation.Language.CommandExpressionAst]) { $right = $right.Expression }
        $nome = $st.Left.VariablePath.UserPath
        if ($right -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $map[$nome] = $right.Value }
        elseif ($right -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) { $map[$nome] = Resolve-AkariText -Text $right.Value -Map $map }
    }
    return $map
}

function Resolve-AkariText {
    param([AllowEmptyString()][string]$Text, [hashtable]$Map)
    $saida = $Text
    foreach ($m in @([regex]::Matches($Text, '\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?') | Sort-Object -Property Index -Descending)) {
        $n = $m.Groups[1].Value
        if ($Map.ContainsKey($n)) { $saida = $saida.Remove($m.Index, $m.Length).Insert($m.Index, [string]$Map[$n]) }
    }
    return $saida
}

function Resolve-AkariElement {
    param($Element, [hashtable]$Map)
    if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { return $Element.Value }
    if ($Element -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) { return (Resolve-AkariText -Text $Element.Value -Map $Map) }
    if ($Element -is [System.Management.Automation.Language.VariableExpressionAst]) {
        $n = $Element.VariablePath.UserPath
        if ($Map.ContainsKey($n)) { return $Map[$n] }
        return $Element.Extent.Text
    }
    if ($Element -is [System.Management.Automation.Language.ConstantExpressionAst]) { return $Element.Value }
    return $Element.Extent.Text
}

function Test-AkariUndoBranch {
    # True when the node is inside the body of "if ($Desfazer) { ... }"
    param($Node)
    $p = $Node.Parent
    while ($p) {
        if ($p -is [System.Management.Automation.Language.IfStatementAst]) {
            $c = $p.Clauses[0]
            if ($c.Item1.Extent.Text -match '^\$Desfazer$' -and $Node.Extent.StartOffset -ge $c.Item2.Extent.StartOffset -and $Node.Extent.EndOffset -le $c.Item2.Extent.EndOffset) { return $true }
        }
        $p = $p.Parent
    }
    return $false
}

function Get-AkariPs1Atom {
    param([Parameter(Mandatory)][System.IO.FileInfo]$File)
    $rel = Get-AkariRelativePath -FullName $File.FullName
    $tokens = $null
    $erros = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($File.FullName, [ref]$tokens, [ref]$erros)
    $map = Get-AkariConstantMap -Ast $ast

    # Data tables: "$x = [ordered]@{ ... }" at top level
    foreach ($st in @($ast.EndBlock.Statements)) {
        if ($st -isnot [System.Management.Automation.Language.AssignmentStatementAst]) { continue }
        if ($st.Left -isnot [System.Management.Automation.Language.VariableExpressionAst]) { continue }
        $ht = $st.Right
        if ($ht -is [System.Management.Automation.Language.CommandExpressionAst]) { $ht = $ht.Expression }
        if ($ht -is [System.Management.Automation.Language.ConvertExpressionAst]) { $ht = $ht.Child }
        if ($ht -isnot [System.Management.Automation.Language.HashtableAst]) { continue }
        $var = $st.Left.VariablePath.UserPath
        foreach ($par in $ht.KeyValuePairs) {
            $k = Resolve-AkariElement -Element $par.Item1 -Map $map
            ConvertTo-AkariAtom -Arquivo $rel -Tipo 'tabela' -Chave ('${0}:{1}' -f $var, $k) -Nome ([string]$k) -Linha $par.Item1.Extent.StartLineNumber
        }
    }

    $cmds = $ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.CommandAst] }, $true)
    foreach ($c in $cmds) {
        $nome = $c.GetCommandName()
        if (-not $nome) { continue }
        $modo = 'aplicar'
        if (Test-AkariUndoBranch -Node $c) { $modo = 'desfazer' }
        $pos = @($c.CommandElements | Select-Object -Skip 1 | Where-Object { $_ -isnot [System.Management.Automation.Language.CommandParameterAst] })
        $linha = $c.Extent.StartLineNumber
        switch -Regex ($nome) {
            '^Set-Reg$' {
                $p = ConvertTo-AkariRegPath -Key ([string](Resolve-AkariElement -Element $pos[0] -Map $map))
                $n = [string](Resolve-AkariElement -Element $pos[1] -Map $map)
                $v = Resolve-AkariElement -Element $pos[2] -Map $map
                $t = 'DWord'
                if ($pos.Count -ge 4) { $t = [string](Resolve-AkariElement -Element $pos[3] -Map $map) }
                ConvertTo-AkariAtom -Arquivo $rel -Tipo 'reg' -Chave "$p\$n" -Modo $modo -Path $p -Nome $n -TipoValor $t -Valor $v -Linha $linha
                continue
            }
            '^Remove-Reg$' {
                $p = ConvertTo-AkariRegPath -Key ([string](Resolve-AkariElement -Element $pos[0] -Map $map))
                $n = [string](Resolve-AkariElement -Element $pos[1] -Map $map)
                ConvertTo-AkariAtom -Arquivo $rel -Tipo 'reg-remove' -Chave "$p\$n" -Modo $modo -Path $p -Nome $n -Linha $linha
                continue
            }
            '^Set-Servico$' {
                $n = [string](Resolve-AkariElement -Element $pos[0] -Map $map)
                $t = [string](Resolve-AkariElement -Element $pos[1] -Map $map)
                ConvertTo-AkariAtom -Arquivo $rel -Tipo 'servico' -Chave "$n -> $t" -Modo $modo -Nome $n -Valor $t -Linha $linha
                continue
            }
            default {
                if ($script:ComandosDeSistema -notcontains $nome) { continue }
                $partes = @($c.CommandElements | ForEach-Object {
                        if ($_ -is [System.Management.Automation.Language.CommandParameterAst]) { $_.Extent.Text }
                        else { [string](Resolve-AkariElement -Element $_ -Map $map) }
                    })
                $texto = (($partes -join ' ') -replace '\s+', ' ').Trim()
                if ($texto.Length -gt 140) { $texto = $texto.Substring(0, 140) }
                ConvertTo-AkariAtom -Arquivo $rel -Tipo 'comando' -Chave $texto -Modo $modo -Linha $linha
            }
        }
    }
}

# ------------------------------------------------------------------ .bat / .cmd (text only)
function Get-AkariBatAtom {
    param([Parameter(Mandatory)][System.IO.FileInfo]$File)
    $rel = Get-AkariRelativePath -FullName $File.FullName
    $vars = @{}
    $linhas = @((Read-AkariLegacyText -Path $File.FullName) -split "`r?`n")
    $i = 0
    while ($i -lt $linhas.Count) {
        $l = $linhas[$i].Trim()
        $num = $i + 1
        $i++
        if (-not $l -or $l -match '^(::|rem\b|@echo|echo\b|echo\.|title\b|color\b|exit\b|\)$|:[A-Za-z]|goto\b|pause\b|net session|setlocal|endlocal|if %errorLevel%)') { continue }
        if ($l -match '^set "?([A-Za-z_]+)=(.*?)"?$') { $vars[$Matches[1]] = $Matches[2]; continue }
        $expande = { param($t) [regex]::Replace($t, '%([A-Za-z_]+)%', { param($m) if ($vars.ContainsKey($m.Groups[1].Value)) { $vars[$m.Groups[1].Value] } else { $m.Value } }) }
        if ($l -match '^for\s+%%(\w)\s+in\s+\($') {
            $itens = @()
            while ($i -lt $linhas.Count -and $linhas[$i].Trim() -notmatch '^\)\s*do\s+(.+)$') { $itens += $linhas[$i].Trim(); $i++ }
            $null = $linhas[$i].Trim() -match '^\)\s*do\s+(.+)$'
            $cmd = $Matches[1]
            $i++
            foreach ($it in $itens) {
                $txt = (& $expande ($cmd -replace '%%~?\w', $it.Trim('"'))) -replace '\s+', ' '
                ConvertTo-AkariAtom -Arquivo $rel -Tipo 'comando' -Chave $txt.Trim() -Linha $num
            }
            continue
        }
        $txt = ((& $expande $l) -replace '\s+', ' ').Trim()
        ConvertTo-AkariAtom -Arquivo $rel -Tipo 'comando' -Chave $txt -Linha $num
    }
}

# ------------------------------------------------------------------ inventory
function Get-AkariLegacyAtom {
    $todos = New-Object System.Collections.Generic.List[object]
    $arquivos = @(Get-ChildItem -LiteralPath $legacy -Recurse -File -Force | Sort-Object -Property FullName)
    foreach ($f in $arquivos) {
        $rel = Get-AkariRelativePath -FullName $f.FullName
        if ($rel -like 'LOGS/*') { continue }
        $fino = $false
        if ($f.Extension -eq '.reg' -and $rel -like 'GPEDIT/*') { foreach ($a in @(Get-AkariRegFileAtom -File $f)) { $todos.Add($a) }; $fino = $true }
        elseif ($f.Extension -eq '.ps1' -and ($rel -like '_scripts/*' -or $rel -like 'CMD Execut*')) { foreach ($a in @(Get-AkariPs1Atom -File $f)) { $todos.Add($a) }; $fino = $true }
        elseif ($f.Extension -eq '.bat' -and $rel -like 'CMD Execut*/*' -and -not ([System.IO.File]::ReadAllText($f.FullName) -match 'set "PS1=')) {
            foreach ($a in @(Get-AkariBatAtom -File $f)) { $todos.Add($a) }; $fino = $true
        }
        $todos.Add((ConvertTo-AkariAtom -Arquivo $rel -Tipo 'arquivo' -Chave $rel))
        $null = $fino
    }
    if (Test-Path -LiteralPath (Join-Path $legacy 'LOGS')) { $todos.Add((ConvertTo-AkariAtom -Arquivo 'LOGS/' -Tipo 'arquivo' -Chave 'LOGS/')) }
    return $todos
}

# ------------------------------------------------------------------ manifest index
function Read-AkariConfig {
    param([Parameter(Mandatory)][string]$Name)
    [System.IO.File]::ReadAllText((Join-Path $ConfigPath $Name), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
}

$tweaks = @((Read-AkariConfig -Name 'tweaks.json').tweaks)
$scripts = @((Read-AkariConfig -Name 'scripts.json').scripts)
$presets = @((Read-AkariConfig -Name 'presets.json').presets)
$apps = @((Read-AkariConfig -Name 'apps.json').apps)
$atalhos = @((Read-AkariConfig -Name 'atalhos.json').atalhos)
$gpu = Read-AkariConfig -Name 'gpu.json'

$destinos = @{}
foreach ($t in $tweaks) { $destinos['tweak:' + $t.id] = $t }
foreach ($s in $scripts) { $destinos['script:' + $s.id] = $s }
foreach ($a in $apps) { $destinos['app:' + $a.id] = $a }
foreach ($a in $atalhos) { $destinos['atalho:' + $a.id] = $a }
foreach ($p in @($gpu.nvidia.perfis)) { $destinos['nip:' + $p.id] = $p }
$destinos['gpu:amd.guia'] = $gpu.amd
$destinos['tool:nvidiaProfileInspector'] = $true

$regIndex = @{}
foreach ($t in $tweaks) {
    if (-not ($t.psobject.Properties['registry'])) { continue }
    foreach ($e in @($t.registry)) {
        $k = ('{0}\{1}' -f $e.path, $e.name).ToLowerInvariant()
        if (-not $regIndex.ContainsKey($k)) { $regIndex[$k] = @() }
        $regIndex[$k] += , @($t.id, $e)
    }
}

function Test-AkariSameValue {
    param($A, $B)
    if ($null -eq $A -or $null -eq $B) { return $false }
    $na = 0.0
    $nb = 0.0
    if ([double]::TryParse([string]$A, [ref]$na) -and [double]::TryParse([string]$B, [ref]$nb)) { return ($na -eq $nb) }
    return ([string]$A -eq [string]$B)
}

function Invoke-AkariRule {
    param([Parameter(Mandatory)]$Atom, [Parameter(Mandatory)][bool]$Antes)
    foreach ($r in (Get-AkariMigrationRule)) {
        if ([bool]($r.Contains('Antes') -and $r.Antes) -ne $Antes) { continue }
        if ($Atom.Arquivo -notmatch $r.Arquivo) { continue }
        if ($r.Contains('Chave') -and $Atom.Chave -notmatch $r.Chave) { continue }
        if ($r.Contains('Tipo') -and $Atom.Tipo -ne $r.Tipo) { continue }
        $Atom.Destino = $r.Destino
        if ($r.Contains('Motivo')) { $Atom.Motivo = $r.Motivo }
        if ($r.Destino -eq 'nao') { $Atom.Status = 'nao-migrado'; return $true }
        foreach ($d in @($r.Destino -split ';')) {
            if ($d -notmatch '^(src|ui|backup|presets|config):' -and -not $destinos.ContainsKey($d)) { $Atom.Status = 'pendente'; $Atom.Motivo = 'destino inexistente: ' + $d; return $true }
        }
        $Atom.Status = 'migrado'
        return $true
    }
    return $false
}

function Resolve-AkariAtom {
    param([Parameter(Mandatory)]$Atom)
    if (Invoke-AkariRule -Atom $Atom -Antes $true) { return }
    if ($Atom.Tipo -eq 'reg' -or $Atom.Tipo -eq 'reg-remove') {
        $k = $Atom.Chave.ToLowerInvariant()
        if ($regIndex.ContainsKey($k)) {
            $alvo = $regIndex[$k][0]
            foreach ($cand in $regIndex[$k]) {
                if ($Atom.Modo -eq 'aplicar' -and $Atom.Tipo -eq 'reg' -and (Test-AkariSameValue -A $Atom.Valor -B $cand[1].value)) { $alvo = $cand; break }
            }
            $Atom.Destino = 'tweak:' + $alvo[0]
            $Atom.Status = 'migrado'
            $e = $alvo[1]
            $aus = [bool]($e.padrao.psobject.Properties['ausente'])
            if ($Atom.Modo -eq 'desfazer') {
                if ($Atom.Tipo -eq 'reg-remove' -and -not $aus) { $Atom.Divergencia = 'desfazer remove; padrao = {0}' -f $e.padrao.value }
                if ($Atom.Tipo -eq 'reg' -and ($aus -or -not (Test-AkariSameValue -A $Atom.Valor -B $e.padrao.value))) {
                    $pv = 'ausente'
                    if (-not $aus) { $pv = $e.padrao.value }
                    $Atom.Divergencia = 'desfazer = {0}; padrao = {1}' -f $Atom.Valor, $pv
                }
            } elseif ($Atom.Tipo -eq 'reg' -and -not (Test-AkariSameValue -A $Atom.Valor -B $e.value)) {
                $Atom.Divergencia = 'pack = {0}; v5 = {1}' -f $Atom.Valor, $e.value
            } elseif ($Atom.Tipo -eq 'reg-remove') {
                $Atom.Divergencia = 'pack remove o valor; v5 grava {0}' -f $e.value
            }
            if ($Atom.Divergencia) {
                $just = Get-AkariMigrationDivergence -Chave $Atom.Chave -Arquivo $Atom.Arquivo
                if ($just) { $Atom.Motivo = $just } else { $Atom.Status = 'pendente' }
            }
            return
        }
    }
    [void](Invoke-AkariRule -Atom $Atom -Antes $false)
}

$atomos = @(Get-AkariLegacyAtom)
foreach ($a in $atomos) { Resolve-AkariAtom -Atom $a }

if (-not $Report) { return $atomos }

# ------------------------------------------------------------------ report
function ConvertTo-AkariMd {
    param([AllowEmptyString()][AllowNull()][string]$Text)
    if ($null -eq $Text) { return '' }
    [System.Net.WebUtility]::HtmlDecode($Text).Replace('|', '\|')
}

$total = $atomos.Count
$migr = @($atomos | Where-Object { $_.Status -eq 'migrado' }).Count
$nao = @($atomos | Where-Object { $_.Status -eq 'nao-migrado' }).Count
$pend = @($atomos | Where-Object { $_.Status -eq 'pendente' })
$div = @($atomos | Where-Object { $_.Divergencia -and $_.Status -ne 'pendente' }).Count
$cob = 0
if ($total -gt 0) { $cob = [math]::Floor((($migr + $nao) / $total) * 1000) / 10 }

$ptPath = Join-Path (Join-Path $repo 'i18n') 'pt-BR.manifest.json'
$pt = $null
if (Test-Path -LiteralPath $ptPath) { $pt = [System.IO.File]::ReadAllText($ptPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json }
function Get-AkariName {
    param([string]$Key)
    if ($pt -and $pt.psobject.Properties[$Key]) { return $pt.$Key }
    return $Key
}

$presetDe = @{}
foreach ($p in $presets) { foreach ($i in @($p.itens)) { if (-not $presetDe.ContainsKey($i)) { $presetDe[$i] = @() }; $presetDe[$i] += $p.id } }

$md = New-Object System.Text.StringBuilder
function Add-AkariLine { param([AllowEmptyString()][string]$Text) [void]$md.AppendLine($Text) }

Add-AkariLine '# Migra&ccedil;&atilde;o do pack V2 para a v5'
Add-AkariLine ''
Add-AkariLine ('> Gerado por `build/Migrate-Legacy.ps1 -Report` (somente leitura no pack). N&atilde;o edite &agrave; m&atilde;o: corrija o `config/*.json` ou as regras de `build/Migrate-LegacyMap.ps1` e gere de novo.')
Add-AkariLine ''
Add-AkariLine '## Cobertura'
Add-AkariLine ''
Add-AkariLine '| a&ccedil;&otilde;es e valores do pack | migrados | n&atilde;o migrados (com motivo) | pendentes | diverg&ecirc;ncias justificadas | cobertura |'
Add-AkariLine '|---|---|---|---|---|---|'
Add-AkariLine ('| {0} | {1} | {2} | {3} | {4} | **{5}%** |' -f $total, $migr, $nao, $pend.Count, $div, $cob)
Add-AkariLine ''
Add-AkariLine ('Na v5: {0} tweaks, {1} scripts, {2} atalhos, {3} apps, {4} perfil NVIDIA, {5} itens no guia do Adrenalin.' -f $tweaks.Count, $scripts.Count, $atalhos.Count, $apps.Count, @($gpu.nvidia.perfis).Count, @($gpu.amd.guia).Count)
Add-AkariLine ''

Add-AkariLine '## Tweaks (origem &rarr; id na v5 &rarr; tipo &rarr; risco &rarr; preset)'
Add-AkariLine ''
Add-AkariLine '| origem no V2 | id na v5 | nome | categoria | tipo | risco | marcas | requisitos | presets |'
Add-AkariLine '|---|---|---|---|---|---|---|---|---|'
foreach ($t in $tweaks) {
    $marcas = @()
    if ($t.psobject.Properties['experimental']) { $marcas += 'experimental' }
    if ($t.psobject.Properties['avancado']) { $marcas += 'avan&ccedil;ado' }
    if ($t.reiniciar) { $marcas += 'rein&iacute;cio' }
    if (-not $t.reversivel) { $marcas += 'n&atilde;o revers&iacute;vel' }
    $req = ''
    if ($t.psobject.Properties['requisitos']) { $req = (@($t.requisitos.psobject.Properties | ForEach-Object { '{0}={1}' -f $_.Name, (@($_.Value) -join '/') }) -join ', ') }
    $pr = '&mdash;'
    if ($presetDe.ContainsKey($t.id)) { $pr = $presetDe[$t.id] -join ', ' }
    Add-AkariLine ('| {0} | `{1}` | {2} | {3} | {4} | {5} | {6} | {7} | {8} |' -f (ConvertTo-AkariMd $t.origem), $t.id, (ConvertTo-AkariMd (Get-AkariName $t.nome)), $t.categoria, $t.tipo, $t.risco, (ConvertTo-AkariMd ($marcas -join ', ')), $req, $pr)
}
Add-AkariLine ''

Add-AkariLine '## Scripts (abas Scripts e Manuten&ccedil;&atilde;o)'
Add-AkariLine ''
Add-AkariLine '| origem no V2 | id na v5 | arquivo | argumentos | se&ccedil;&atilde;o | risco | revers&iacute;vel |'
Add-AkariLine '|---|---|---|---|---|---|---|'
foreach ($s in $scripts) {
    $arg = ''
    if ($s.psobject.Properties['argumentos']) { $arg = @($s.argumentos) -join ' ' }
    $orig = ''
    if ($s.psobject.Properties['origem']) { $orig = $s.origem }
    $rev = 'n&atilde;o'
    if ($s.reversivel) { $rev = 'sim' }
    Add-AkariLine ('| {0} | `{1}` | {2} | {3} | {4} | {5} | {6} |' -f (ConvertTo-AkariMd $orig), $s.id, $s.arquivo, $arg, $s.secao, $s.risco, (ConvertTo-AkariMd $rev))
}
Add-AkariLine ''

Add-AkariLine '## Decis&otilde;es da migra&ccedil;&atilde;o'
Add-AkariLine ''
foreach ($d in (Get-AkariMigrationDecision)) { Add-AkariLine ('- ' + (ConvertTo-AkariMd $d)) }
Add-AkariLine ''

if ($pend.Count -gt 0) {
    Add-AkariLine '## PENDENTES (cobertura incompleta)'
    Add-AkariLine ''
    Add-AkariLine '| arquivo | linha | tipo | a&ccedil;&atilde;o | modo | diverg&ecirc;ncia / motivo |'
    Add-AkariLine '|---|---|---|---|---|---|'
    foreach ($a in $pend) { Add-AkariLine ('| {0} | {1} | {2} | `{3}` | {4} | {5} |' -f (ConvertTo-AkariMd $a.Arquivo), $a.Linha, $a.Tipo, (ConvertTo-AkariMd $a.Chave), $a.Modo, (ConvertTo-AkariMd ('{0} {1}' -f $a.Divergencia, $a.Motivo))) }
    Add-AkariLine ''
}

Add-AkariLine '## N&atilde;o migrado (motivo)'
Add-AkariLine ''
Add-AkariLine '| arquivo | linha | a&ccedil;&atilde;o | motivo |'
Add-AkariLine '|---|---|---|---|'
foreach ($a in @($atomos | Where-Object { $_.Status -eq 'nao-migrado' })) {
    Add-AkariLine ('| {0} | {1} | `{2}` | {3} |' -f (ConvertTo-AkariMd $a.Arquivo), $a.Linha, (ConvertTo-AkariMd $a.Chave), (ConvertTo-AkariMd $a.Motivo))
}
Add-AkariLine ''

Add-AkariLine '## Diverg&ecirc;ncias de valor justificadas'
Add-AkariLine ''
Add-AkariLine '| arquivo | linha | valor | diverg&ecirc;ncia | destino | justificativa |'
Add-AkariLine '|---|---|---|---|---|---|'
foreach ($a in @($atomos | Where-Object { $_.Divergencia -and $_.Status -ne 'pendente' })) {
    Add-AkariLine ('| {0} | {1} | `{2}` | {3} | `{4}` | {5} |' -f (ConvertTo-AkariMd $a.Arquivo), $a.Linha, (ConvertTo-AkariMd $a.Chave), (ConvertTo-AkariMd $a.Divergencia), $a.Destino, (ConvertTo-AkariMd $a.Motivo))
}
Add-AkariLine ''

Add-AkariLine '## Invent&aacute;rio completo (a&ccedil;&atilde;o do pack &rarr; destino na v5)'
Add-AkariLine ''
Add-AkariLine '| arquivo | linha | tipo | a&ccedil;&atilde;o | modo | destino | status |'
Add-AkariLine '|---|---|---|---|---|---|---|'
foreach ($a in $atomos) {
    $dest = ''
    if ($a.Destino) { $dest = '`' + $a.Destino + '`' }
    $lin = ''
    if ($a.Linha -gt 0) { $lin = [string]$a.Linha }
    Add-AkariLine ('| {0} | {1} | {2} | `{3}` | {4} | {5} | {6} |' -f (ConvertTo-AkariMd $a.Arquivo), $lin, $a.Tipo, (ConvertTo-AkariMd $a.Chave), $a.Modo, $dest, $a.Status)
}

$texto = [System.Net.WebUtility]::HtmlDecode($md.ToString()) -replace "`r?`n", "`r`n"
$dir = Split-Path -Parent $ReportPath
if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
[System.IO.File]::WriteAllText($ReportPath, $texto, $utf8)

[pscustomobject]@{
    Total        = $total
    Migrados     = $migr
    NaoMigrados  = $nao
    Pendentes    = $pend.Count
    Divergencias = $div
    Cobertura    = $cob
    Relatorio    = $ReportPath
}
