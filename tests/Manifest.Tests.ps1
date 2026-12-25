#Requires -Version 5.1
# Pester 5 - manifest contract (docs/ARCHITECTURE.md, "Manifesto" and "i18n").
# Every block builds its tests from the files that exist: while config/*.json
# is not written yet, the per-file blocks generate no tests and the run passes.

BeforeDiscovery {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    $configDir = Join-Path $script:RepoRoot 'config'
    $schemaDir = Join-Path $configDir 'schema'
    $i18nDir = Join-Path $script:RepoRoot 'i18n'
    $toolsDir = Join-Path $script:RepoRoot 'assets\tools'

    $script:SchemaCases = @(Get-ChildItem -LiteralPath $schemaDir -File -Filter '*.schema.json' -ErrorAction SilentlyContinue |
        ForEach-Object { @{ Name = $_.Name; Full = $_.FullName } })

    $script:ConfigCases = @(Get-ChildItem -LiteralPath $configDir -File -Filter '*.json' -ErrorAction SilentlyContinue |
        ForEach-Object {
            $base = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
            @{ Name = $_.Name; Full = $_.FullName; Schema = (Join-Path $schemaDir ($base + '.schema.json')) }
        })

    $script:ToolCases = @(Get-ChildItem -LiteralPath $toolsDir -Recurse -File -Filter 'tool.json' -ErrorAction SilentlyContinue |
        ForEach-Object { @{ Rel = $_.FullName.Substring($script:RepoRoot.Length).TrimStart('\'); Full = $_.FullName } })

    $script:I18nCases = @(Get-ChildItem -LiteralPath $i18nDir -File -Filter '*.json' -ErrorAction SilentlyContinue |
        ForEach-Object { @{ Name = $_.Name; Full = $_.FullName } })

    # Pairs of files that must have exactly the same keys
    $script:I18nPairs = @()
    foreach ($suffix in @('.json', '.manifest.json')) {
        $a = Join-Path $i18nDir ('pt-BR' + $suffix)
        $b = Join-Path $i18nDir ('en' + $suffix)
        if ((Test-Path -LiteralPath $a) -or (Test-Path -LiteralPath $b)) {
            $script:I18nPairs += @{ Name = ('pt-BR' + $suffix + ' / en' + $suffix); Left = $a; Right = $b }
        }
    }

    function Get-DiscoveryCase {
        param([string]$File)
        if (Test-Path -LiteralPath (Join-Path $configDir $File)) { return @(@{ File = $File }) }
        return @()
    }
    $script:TweaksCase = Get-DiscoveryCase -File 'tweaks.json'
    $script:PresetsCase = Get-DiscoveryCase -File 'presets.json'
    $script:AppsCase = Get-DiscoveryCase -File 'apps.json'
    $script:GpuCase = Get-DiscoveryCase -File 'gpu.json'
    $script:ScriptsCase = Get-DiscoveryCase -File 'scripts.json'
    $script:AtalhosCase = Get-DiscoveryCase -File 'atalhos.json'
    $script:DiagnosticoCase = Get-DiscoveryCase -File 'diagnostico.json'
}

BeforeAll {
    . (Join-Path $PSScriptRoot '_lib\JsonSchemaLite.ps1')

    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    $script:ConfigDir = Join-Path $script:RepoRoot 'config'
    $script:SchemaDir = Join-Path $script:ConfigDir 'schema'
    $script:AssetsDir = Join-Path $script:RepoRoot 'assets'
    $script:I18nDir = Join-Path $script:RepoRoot 'i18n'

    function Get-TestOptional {
        # Value of an optional JSON member, or $null (strict-mode safe; arrays not enumerated)
        param([AllowNull()][object]$Object, [Parameter(Mandatory)][string]$Name)
        Get-AkariJsonMemberValue -Object $Object -Name $Name
    }

    function Get-TestArray {
        # Optional JSON array member as a PowerShell array (@() when absent)
        param([AllowNull()][object]$Object, [Parameter(Mandatory)][string]$Name)
        $v = Get-AkariJsonMemberValue -Object $Object -Name $Name
        if ($null -eq $v) { return @() }
        return @($v)
    }

    function Read-TestConfig {
        param([Parameter(Mandatory)][string]$File)
        Read-AkariTestJson -Path (Join-Path $script:ConfigDir $File)
    }

    function Get-TestI18nKeySet {
        # <lang>.json + <lang>.manifest.json, as the loader merges them
        param([Parameter(Mandatory)][string]$Language)
        $set = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        foreach ($name in @("$Language.json", "$Language.manifest.json")) {
            $p = Join-Path $script:I18nDir $name
            if (-not (Test-Path -LiteralPath $p)) { continue }
            foreach ($n in @(Get-AkariJsonMemberName -Object (Read-AkariTestJson -Path $p))) { [void]$set.Add($n) }
        }
        return , $set
    }

    function Get-TestMissingKey {
        # Lines "<context>: <key> (missing in <lang>)" for keys absent in pt-BR or en
        param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Reference)
        foreach ($lang in @('pt-BR', 'en')) {
            $set = Get-TestI18nKeySet -Language $lang
            foreach ($r in @($Reference | Where-Object { $null -ne $_ })) {
                if ($null -ne $r.Key -and -not $set.Contains([string]$r.Key)) {
                    '{0}: {1} (missing in {2})' -f $r.Context, $r.Key, $lang
                }
            }
        }
    }

    function ConvertTo-TestKeyRef {
        param([string]$Context, [AllowNull()][object]$Key)
        [pscustomobject]@{ Context = $Context; Key = $Key }
    }

    function Get-TestDuplicate {
        param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Values)
        @($Values | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
    }

    function Test-TestAsset {
        param([AllowNull()][string]$Rel)
        if (-not $Rel) { return $true }
        return (Test-Path -LiteralPath (Join-Path $script:AssetsDir ($Rel -replace '/', '\')) -PathType Leaf)
    }

    function Test-TestRegistryValue {
        # Same value rules the schema applies to registry[].value
        param([Parameter(Mandatory)][string]$Type, [AllowNull()][AllowEmptyCollection()][AllowEmptyString()][object]$Value)
        $kind = Get-AkariJsonKind -Value $Value
        switch ($Type) {
            'DWord' { return ($kind -eq 'integer' -and [double]$Value -ge 0 -and [double]$Value -le 4294967295) }
            'QWord' { return (($kind -eq 'integer' -and [double]$Value -ge 0) -or ($kind -eq 'string' -and [string]$Value -match '^0x[0-9a-fA-F]{1,16}$')) }
            'String' { return ($kind -eq 'string') }
            'ExpandString' { return ($kind -eq 'string') }
            'MultiString' { return ($kind -eq 'array' -and @($Value | Where-Object { (Get-AkariJsonKind -Value $_) -ne 'string' }).Count -eq 0) }
            'Binary' { return ($kind -eq 'string' -and [string]$Value -match '^([0-9a-fA-F]{2}(,[0-9a-fA-F]{2})*)?$') }
            default { return $false }
        }
    }

    function Get-TestPlaceholder {
        param([AllowNull()][string]$Text)
        @([regex]::Matches([string]$Text, '\{(\d+)(?:[,:][^}]*)?\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique) -join ','
    }
}

Describe 'JSON schemas (config/schema)' {
    It '<Name> is a draft-07 object schema' -ForEach $script:SchemaCases {
        $s = Read-AkariTestJson -Path $Full
        Get-AkariJsonKind -Value $s | Should -Be 'object'
        Get-TestOptional -Object $s -Name '$schema' | Should -Be 'http://json-schema.org/draft-07/schema#'
    }

    It '<Name>: every $ref resolves' -ForEach $script:SchemaCases {
        $s = Read-AkariTestJson -Path $Full
        $bad = @(Get-AkariSchemaRef -Schema $s | Sort-Object -Unique | Where-Object { -not (Resolve-AkariSchemaRef -Ref $_ -Root $s).Found })
        $bad | Should -BeNullOrEmpty
    }
}

Describe 'Config files (config/*.json)' {
    It '<Name> has a schema in config/schema' -ForEach $script:ConfigCases {
        Test-Path -LiteralPath $Schema | Should -BeTrue
    }

    It '<Name> validates against its schema' -ForEach $script:ConfigCases {
        $errors = @(Test-AkariJsonSchema -Json (Read-AkariTestJson -Path $Full) -Schema (Read-AkariTestJson -Path $Schema) | Format-AkariSchemaError)
        $errors | Should -BeNullOrEmpty
    }

    It '<Rel> validates against tool.schema.json' -ForEach $script:ToolCases {
        $schema = Read-AkariTestJson -Path (Join-Path $script:SchemaDir 'tool.schema.json')
        $errors = @(Test-AkariJsonSchema -Json (Read-AkariTestJson -Path $Full) -Schema $schema | Format-AkariSchemaError)
        $errors | Should -BeNullOrEmpty
    }
}

Describe 'i18n' {
    It '<Name> validates against i18n.schema.json' -ForEach $script:I18nCases {
        $schema = Read-AkariTestJson -Path (Join-Path $script:SchemaDir 'i18n.schema.json')
        $errors = @(Test-AkariJsonSchema -Json (Read-AkariTestJson -Path $Full) -Schema $schema | Format-AkariSchemaError)
        $errors | Should -BeNullOrEmpty
    }

    It '<Name> have the same keys' -ForEach $script:I18nPairs {
        Test-Path -LiteralPath $Left | Should -BeTrue
        Test-Path -LiteralPath $Right | Should -BeTrue
        $l = @(Get-AkariJsonMemberName -Object (Read-AkariTestJson -Path $Left))
        $r = @(Get-AkariJsonMemberName -Object (Read-AkariTestJson -Path $Right))
        $diff = @(Compare-Object -ReferenceObject $l -DifferenceObject $r -CaseSensitive | ForEach-Object { '{0} {1}' -f $_.SideIndicator, $_.InputObject })
        $diff | Should -BeNullOrEmpty
    }

    It '<Name> use the same placeholders' -ForEach $script:I18nPairs {
        $l = Read-AkariTestJson -Path $Left
        $r = Read-AkariTestJson -Path $Right
        $bad = foreach ($m in (Get-AkariJsonMember -Object $l)) {
            $other = Get-TestOptional -Object $r -Name $m.Name
            if ($null -ne $other -and (Get-TestPlaceholder -Text $m.Value) -ne (Get-TestPlaceholder -Text $other)) { $m.Name }
        }
        @($bad) | Should -BeNullOrEmpty
    }

    It '<Name> plural keys come in .um/.n pairs' -ForEach $script:I18nCases {
        $names = @(Get-AkariJsonMemberName -Object (Read-AkariTestJson -Path $Full))
        $bad = foreach ($n in $names) {
            if ($n -match '^(.+)\.um$' -and $names -cnotcontains ($Matches[1] + '.n')) { $n }
            if ($n -match '^(.+)\.n$' -and $names -cnotcontains ($Matches[1] + '.um')) { $n }
        }
        @($bad) | Should -BeNullOrEmpty
    }

    It 'manifest strings do not redefine interface keys' {
        $bad = foreach ($lang in @('pt-BR', 'en')) {
            $ui = Join-Path $script:I18nDir "$lang.json"
            $mf = Join-Path $script:I18nDir "$lang.manifest.json"
            if ((Test-Path -LiteralPath $ui) -and (Test-Path -LiteralPath $mf)) {
                $uiNames = @(Get-AkariJsonMemberName -Object (Read-AkariTestJson -Path $ui))
                foreach ($m in (Get-AkariJsonMember -Object (Read-AkariTestJson -Path $mf))) {
                    if ($uiNames -ccontains $m.Name) { '{0}: {1}' -f $lang, $m.Name }
                }
            }
        }
        @($bad) | Should -BeNullOrEmpty
    }

    It '<Name> keys use the manifest namespaces' -ForEach @($script:I18nCases | Where-Object { $_.Name -like '*.manifest.json' }) {
        $bad = @(Get-AkariJsonMemberName -Object (Read-AkariTestJson -Path $Full) |
            Where-Object { $_ -cnotmatch '^(tweak|script|atalho|catalogo|nip|guia)\.' })
        $bad | Should -BeNullOrEmpty -Because 'manifest strings live under tweak., script., atalho., catalogo., nip. and guia. (docs/ARCHITECTURE.md, i18n)'
    }

    It '<Name> does not use the manifest namespaces' -ForEach @($script:I18nCases | Where-Object { $_.Name -notlike '*.manifest.json' }) {
        $bad = @(Get-AkariJsonMemberName -Object (Read-AkariTestJson -Path $Full) |
            Where-Object { $_ -cmatch '^(tweak|script|atalho|catalogo|nip|guia)\.' })
        $bad | Should -BeNullOrEmpty
    }

    It 'every tweak and app category of the schemas has a name in pt-BR and en' {
        $tweakCats = (Read-AkariTestJson -Path (Join-Path $script:SchemaDir 'tweaks.schema.json')).definitions.categoria.enum
        $appSchema = Read-AkariTestJson -Path (Join-Path $script:SchemaDir 'apps.schema.json')
        $appCats = $appSchema.definitions.app.properties.categoria.enum
        $refs = @()
        $refs += @($tweakCats | ForEach-Object { ConvertTo-TestKeyRef -Context 'tweaks.schema categoria' -Key ('categoria.tweak.' + $_) })
        $refs += @($appCats | ForEach-Object { ConvertTo-TestKeyRef -Context 'apps.schema categoria' -Key ('categoria.app.' + $_) })
        @(Get-TestMissingKey -Reference $refs) | Should -BeNullOrEmpty
    }
}

Describe 'tweaks.json' -ForEach $script:TweaksCase {
    BeforeAll {
        $script:Tweaks = @((Read-TestConfig -File 'tweaks.json').tweaks)
    }

    It 'ids are unique' {
        Get-TestDuplicate -Values @($script:Tweaks | ForEach-Object { $_.id }) | Should -BeNullOrEmpty
    }

    It 'option ids are unique inside each tweak' {
        $bad = foreach ($t in $script:Tweaks) {
            foreach ($d in (Get-TestDuplicate -Values @(Get-TestArray -Object $t -Name 'opcoes' | ForEach-Object { $_.id }))) { '{0}: {1}' -f $t.id, $d }
        }
        @($bad) | Should -BeNullOrEmpty
    }

    It 'referenced files exist in assets/' {
        $bad = foreach ($t in $script:Tweaks) {
            foreach ($field in @('arquivo', 'aplicar', 'desfazer', 'detect')) {
                $rel = Get-TestOptional -Object $t -Name $field
                if (-not (Test-TestAsset -Rel $rel)) { '{0}.{1}: assets/{2}' -f $t.id, $field, $rel }
            }
        }
        @($bad) | Should -BeNullOrEmpty
    }

    It 'every i18n key exists in pt-BR and en' {
        $refs = foreach ($t in $script:Tweaks) {
            foreach ($field in @('nome', 'descricao', 'oQueMuda', 'comoDesfazer')) { ConvertTo-TestKeyRef -Context ('{0}.{1}' -f $t.id, $field) -Key (Get-TestOptional -Object $t -Name $field) }
            ConvertTo-TestKeyRef -Context ('{0}.categoria' -f $t.id) -Key ('categoria.tweak.' + $t.categoria)
            foreach ($o in (Get-TestArray -Object $t -Name 'opcoes')) { ConvertTo-TestKeyRef -Context ('{0}.opcoes.{1}' -f $t.id, $o.id) -Key $o.nome }
        }
        @(Get-TestMissingKey -Reference @($refs)) | Should -BeNullOrEmpty
    }

    It 'reversible ps1/bat tweaks have desfazer; registry and service entries have padrao' {
        $bad = foreach ($t in $script:Tweaks) {
            if ($t.reversivel -and @('ps1', 'bat') -contains $t.tipo -and -not (Get-TestOptional -Object $t -Name 'desfazer')) { '{0}: no desfazer' -f $t.id }
            foreach ($e in (Get-TestArray -Object $t -Name 'registry')) {
                if ($null -eq (Get-TestOptional -Object $e -Name 'padrao')) { '{0}: {1}\{2} without padrao' -f $t.id, $e.path, $e.name }
            }
            foreach ($s in (Get-TestArray -Object $t -Name 'servicos')) {
                if ($null -eq (Get-TestOptional -Object $s -Name 'padrao')) { '{0}: service {1} without padrao' -f $t.id, $s.nome }
            }
        }
        @($bad) | Should -BeNullOrEmpty
    }

    It 'registry padrao values match the entry type' {
        $bad = foreach ($t in $script:Tweaks) {
            foreach ($e in (Get-TestArray -Object $t -Name 'registry')) {
                $padrao = Get-TestOptional -Object $e -Name 'padrao'
                if ($null -eq $padrao -or (Test-AkariJsonHasMember -Object $padrao -Name 'ausente')) { continue }
                $type = Get-TestOptional -Object $padrao -Name 'type'
                if (-not $type) { $type = Get-TestOptional -Object $e -Name 'type' }
                if (-not $type -or -not (Test-TestRegistryValue -Type $type -Value (Get-TestOptional -Object $padrao -Name 'value'))) {
                    '{0}: {1}\{2} padrao does not fit type {3}' -f $t.id, $e.path, $e.name, $type
                }
            }
        }
        @($bad) | Should -BeNullOrEmpty
    }
}

Describe 'presets.json' -ForEach $script:PresetsCase {
    BeforeAll {
        $script:Presets = @((Read-TestConfig -File 'presets.json').presets)
        $script:TweakIndex = @{}
        $tweaksPath = Join-Path $script:ConfigDir 'tweaks.json'
        if (Test-Path -LiteralPath $tweaksPath) {
            foreach ($t in @((Read-AkariTestJson -Path $tweaksPath).tweaks)) { $script:TweakIndex[$t.id] = $t }
        }
    }

    It 'has seguro, gamer and extremo exactly once' {
        @($script:Presets | ForEach-Object { $_.id } | Sort-Object) -join ',' | Should -Be 'extremo,gamer,seguro'
    }

    It 'only references tweak ids that exist in tweaks.json' {
        $bad = foreach ($p in $script:Presets) {
            foreach ($id in @($p.itens)) { if (-not $script:TweakIndex.ContainsKey($id)) { '{0}: {1}' -f $p.id, $id } }
        }
        @($bad) | Should -BeNullOrEmpty
    }

    It 'seguro and gamer have no high-risk, experimental or avancado item' {
        $bad = foreach ($p in @($script:Presets | Where-Object { $_.id -eq 'seguro' -or $_.id -eq 'gamer' })) {
            foreach ($id in @($p.itens)) {
                if (-not $script:TweakIndex.ContainsKey($id)) { continue }
                $t = $script:TweakIndex[$id]
                if ($t.risco -eq 'alto') { '{0}: {1} is risco alto' -f $p.id, $id }
                if (Get-TestOptional -Object $t -Name 'experimental') { '{0}: {1} is experimental' -f $p.id, $id }
                if (Get-TestOptional -Object $t -Name 'avancado') { '{0}: {1} is avancado' -f $p.id, $id }
            }
        }
        @($bad) | Should -BeNullOrEmpty
    }

    It 'no preset contains a tweak with opcoes' {
        $bad = foreach ($p in $script:Presets) {
            foreach ($id in @($p.itens)) {
                if ($script:TweakIndex.ContainsKey($id) -and @(Get-TestArray -Object $script:TweakIndex[$id] -Name 'opcoes').Count -gt 0) { '{0}: {1}' -f $p.id, $id }
            }
        }
        @($bad) | Should -BeNullOrEmpty
    }

    It 'every i18n key exists in pt-BR and en' {
        $refs = foreach ($p in $script:Presets) {
            ConvertTo-TestKeyRef -Context ('{0}.nome' -f $p.id) -Key $p.nome
            ConvertTo-TestKeyRef -Context ('{0}.descricao' -f $p.id) -Key $p.descricao
        }
        @(Get-TestMissingKey -Reference @($refs)) | Should -BeNullOrEmpty
    }
}

Describe 'apps.json' -ForEach $script:AppsCase {
    BeforeAll {
        $script:Apps = @((Read-TestConfig -File 'apps.json').apps)
    }

    It 'ids are unique' {
        Get-TestDuplicate -Values @($script:Apps | ForEach-Object { $_.id }) | Should -BeNullOrEmpty
    }

    It 'every i18n key exists in pt-BR and en' {
        $refs = foreach ($a in $script:Apps) {
            ConvertTo-TestKeyRef -Context ('{0}.categoria' -f $a.id) -Key ('categoria.app.' + $a.categoria)
            $nota = Get-TestOptional -Object $a -Name 'nota'
            if ($nota) { ConvertTo-TestKeyRef -Context ('{0}.nota' -f $a.id) -Key $nota }
        }
        @(Get-TestMissingKey -Reference @($refs)) | Should -BeNullOrEmpty
    }
}

Describe 'gpu.json' -ForEach $script:GpuCase {
    BeforeAll {
        $script:Gpu = Read-TestConfig -File 'gpu.json'
        $script:Perfis = @($script:Gpu.nvidia.perfis)
        $script:Guia = @($script:Gpu.amd.guia)
    }

    It 'profile and guide ids are unique' {
        Get-TestDuplicate -Values @($script:Perfis | ForEach-Object { $_.id }) | Should -BeNullOrEmpty
        Get-TestDuplicate -Values @($script:Guia | ForEach-Object { $_.id }) | Should -BeNullOrEmpty
    }

    It '.nip files exist in assets/' {
        @($script:Perfis | Where-Object { -not (Test-TestAsset -Rel $_.arquivo) } | ForEach-Object { '{0}: assets/{1}' -f $_.id, $_.arquivo }) | Should -BeNullOrEmpty
    }

    It 'amd.tweaks reference tweak ids that exist in tweaks.json' {
        $ids = @()
        $tweaksPath = Join-Path $script:ConfigDir 'tweaks.json'
        if (Test-Path -LiteralPath $tweaksPath) { $ids = @((Read-AkariTestJson -Path $tweaksPath).tweaks | ForEach-Object { $_.id }) }
        @(@($script:Gpu.amd.tweaks) | Where-Object { $ids -notcontains $_ }) | Should -BeNullOrEmpty
    }

    It 'every i18n key exists in pt-BR and en' {
        $refs = @()
        foreach ($p in $script:Perfis) {
            $refs += ConvertTo-TestKeyRef -Context ('{0}.nome' -f $p.id) -Key $p.nome
            $refs += ConvertTo-TestKeyRef -Context ('{0}.descricao' -f $p.id) -Key $p.descricao
            foreach ($k in @($p.resumo)) { $refs += ConvertTo-TestKeyRef -Context ('{0}.resumo' -f $p.id) -Key $k }
        }
        foreach ($g in $script:Guia) {
            foreach ($field in @('secao', 'titulo', 'valor', 'porque')) { $refs += ConvertTo-TestKeyRef -Context ('{0}.{1}' -f $g.id, $field) -Key $g.$field }
        }
        @(Get-TestMissingKey -Reference $refs) | Should -BeNullOrEmpty
    }
}

Describe 'scripts.json' -ForEach $script:ScriptsCase {
    BeforeAll {
        $script:Scripts = @((Read-TestConfig -File 'scripts.json').scripts)
    }

    It 'ids are unique' {
        Get-TestDuplicate -Values @($script:Scripts | ForEach-Object { $_.id }) | Should -BeNullOrEmpty
    }

    It 'script files exist in assets/' {
        @($script:Scripts | Where-Object { -not (Test-TestAsset -Rel $_.arquivo) } | ForEach-Object { '{0}: assets/{1}' -f $_.id, $_.arquivo }) | Should -BeNullOrEmpty
    }

    It 'every i18n key exists in pt-BR and en' {
        $refs = foreach ($s in $script:Scripts) {
            foreach ($field in @('nome', 'descricao', 'nota', 'comoDesfazer')) {
                $k = Get-TestOptional -Object $s -Name $field
                if ($k) { ConvertTo-TestKeyRef -Context ('{0}.{1}' -f $s.id, $field) -Key $k }
            }
        }
        @(Get-TestMissingKey -Reference @($refs)) | Should -BeNullOrEmpty
    }
}

Describe 'atalhos.json' -ForEach $script:AtalhosCase {
    BeforeAll {
        $script:Atalhos = @((Read-TestConfig -File 'atalhos.json').atalhos)
    }

    It 'ids are unique' {
        Get-TestDuplicate -Values @($script:Atalhos | ForEach-Object { $_.id }) | Should -BeNullOrEmpty
    }

    It 'every i18n key exists in pt-BR and en' {
        $refs = foreach ($a in $script:Atalhos) { ConvertTo-TestKeyRef -Context ('{0}.nome' -f $a.id) -Key $a.nome }
        @(Get-TestMissingKey -Reference @($refs)) | Should -BeNullOrEmpty
    }
}

Describe 'diagnostico.json' -ForEach $script:DiagnosticoCase {
    BeforeAll {
        $script:Checks = @((Read-TestConfig -File 'diagnostico.json').checagens)
        $script:ChecksDir = Join-Path $script:RepoRoot 'src\core\checks'
        $script:GuidesDir = Join-Path $script:ConfigDir 'guias'
    }

    It 'ids are unique' {
        Get-TestDuplicate -Values @($script:Checks | ForEach-Object { $_.id }) | Should -BeNullOrEmpty
    }

    It 'every i18n key exists in pt-BR and en, in the manifest and in the code' {
        $refs = @(foreach ($c in $script:Checks) { foreach ($field in 'titulo', 'porQueImporta', 'comoResolver') { ConvertTo-TestKeyRef -Context ('{0}.{1}' -f $c.id, $field) -Key $c.$field } })
        $files = @(Get-ChildItem -LiteralPath $script:ChecksDir -File -Filter *.ps1) + @(Get-Item -LiteralPath (Join-Path $script:RepoRoot 'src\core\Diagnostico.ps1'), (Join-Path $script:RepoRoot 'src\ui\pages\Diagnostico.ps1'))
        $set = Get-TestI18nKeySet -Language 'pt-BR'
        foreach ($f in $files) {
            foreach ($m in [regex]::Matches([System.IO.File]::ReadAllText($f.FullName), "'(diag\.[A-Za-z0-9.]*[A-Za-z0-9])'")) {
                $k = $m.Groups[1].Value
                # A counted text is written without .um/.n
                if ($set.Contains($k + '.um')) { $refs += ConvertTo-TestKeyRef -Context $f.Name -Key ($k + '.n'); $k += '.um' }
                $refs += ConvertTo-TestKeyRef -Context $f.Name -Key $k
            }
        }
        $refs.Count | Should -BeGreaterThan 150
        @(Get-TestMissingKey -Reference $refs) | Should -BeNullOrEmpty
    }

    It 'links only to tweaks, shortcuts and guides that exist; a guide has both languages' {
        $tweaks = @((Read-TestConfig -File 'tweaks.json').tweaks | ForEach-Object { $_.id })
        $shortcuts = @((Read-TestConfig -File 'atalhos.json').atalhos | ForEach-Object { $_.id })
        $bad = foreach ($c in $script:Checks) {
            foreach ($t in @($c.tweaks | Where-Object { $_ })) { if ($tweaks -cnotcontains $t) { '{0}: tweak {1}' -f $c.id, $t } }
            foreach ($a in @($c.abrir | Where-Object { $_ })) { if ($a.tipo -eq 'atalho' -and $shortcuts -cnotcontains $a.alvo) { '{0}: atalho {1}' -f $c.id, $a.alvo } }
            if ($c.guia) { foreach ($s in '.md', '.en.md') { if (-not (Test-Path -LiteralPath (Join-Path $script:GuidesDir ($c.guia + $s)))) { '{0}: guia {1}{2}' -f $c.id, $c.guia, $s } } }
        }
        @($bad) | Should -BeNullOrEmpty
        $used = @($script:Checks | Where-Object { $_.guia } | ForEach-Object { $_.guia })
        @(Get-ChildItem -LiteralPath $script:GuidesDir -File | Where-Object { $used -cnotcontains ($_.Name -replace '(\.en)?\.md$', '') } | ForEach-Object { $_.Name }) | Should -BeNullOrEmpty -Because 'a guide nobody opens is dead text'
    }

    It 'every check has one file with the function of its name, and no file is left over' {
        $files = @(Get-ChildItem -LiteralPath $script:ChecksDir -File | ForEach-Object { $_.Name } | Sort-Object)
        $files -join ',' | Should -Be (@($script:Checks | ForEach-Object { $_.id + '.ps1' } | Sort-Object) -join ',')
        $bad = foreach ($c in $script:Checks) {
            $name = 'Test-Akari{0}Check' -f (@($c.id -split '-' | ForEach-Object { $_.Substring(0, 1).ToUpperInvariant() + $_.Substring(1) }) -join '')
            $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:ChecksDir ($c.id + '.ps1')), [ref]$null, [ref]$null)
            $found = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false) | ForEach-Object { $_.Name })
            if (($found -join ',') -cne $name) { '{0}: {1}' -f $c.id, ($found -join ',') }
        }
        @($bad) | Should -BeNullOrEmpty
    }

    It 'the check never promises FPS' {
        $bad = foreach ($lang in 'pt-BR', 'en') {
            $json = Read-AkariTestJson -Path (Join-Path $script:I18nDir "$lang.json")
            foreach ($m in (Get-AkariJsonMember -Object $json)) { if ($m.Name -like 'diag.*' -and $m.Value -match '(?i)\+?\d+\s*%?\s*(de\s+)?fps|(mais|ganh\w+|more|gain|boost)\s+(de\s+)?fps') { '{0}: {1}' -f $lang, $m.Name } }
        }
        @($bad) | Should -BeNullOrEmpty
    }
}
