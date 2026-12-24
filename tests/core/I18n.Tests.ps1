#Requires -Version 5.1
# Pester 5 - src/core/I18n.ps1 (ARCHITECTURE 7, 13.4, 22.2, 22.3)

BeforeAll {
    . (Join-Path $PSScriptRoot '_CoreTestHelper.ps1')
    Register-TestSafetyMock
    Initialize-TestCore

    $script:Root = Join-Path $TestDrive 'i18n-sample'
    Write-TestJson -Path (Join-Path $script:Root 'pt-BR.json') -Object ([ordered]@{
            'a.ola' = 'Ola {0}'; 'a.so' = 'so pt'; 'a.itens.um' = '1 item'; 'a.itens.n' = '{0} itens'; 'a.base' = 'base {0}'
            'a.dup' = 'interface'; 'a.num' = 'valor {0}'; 'a.ruim' = 'chave {1}'
            'formato.hora' = 'HH:mm'; 'formato.dataCompleta' = 'dd/MM/yyyy'; 'unidade.kb' = 'KB'; 'unidade.mb' = 'MB'; 'unidade.gb' = 'GB'; 'unidade.tb' = 'TB'
            'tempo.agora' = 'agora'; 'tempo.minutos.um' = 'ha 1 minuto'; 'tempo.minutos.n' = 'ha {0} minutos'; 'tempo.horas.um' = 'ha 1 hora'; 'tempo.horas.n' = 'ha {0} horas'
            'tempo.dias.um' = 'ha 1 dia'; 'tempo.dias.n' = 'ha {0} dias'; 'idioma.pt-BR' = 'Portugues'; 'idioma.en' = 'English'
            'log.msg.i18n.chaveFaltando' = 'Texto sem traducao: {0}'; 'log.msg.i18n.conflito' = 'Conflito: {0}'; 'log.nivel.aviso' = 'AVISO'; 'log.nivel.info' = 'INFO'
        })
    Write-TestJson -Path (Join-Path $script:Root 'pt-BR.manifest.json') -Object ([ordered]@{ 'tweak.x.nome' = 'Tweak X'; 'a.dup' = 'manifesto' })
    Write-TestJson -Path (Join-Path $script:Root 'en.json') -Object ([ordered]@{ 'a.ola' = 'Hello {0}'; 'a.itens.um' = 'one item'; 'a.itens.n' = '{0} items'; 'formato.hora' = 'h:mm tt'; 'a.num' = 'value {0}' })
    Write-TestJson -Path (Join-Path $script:Root 'en.manifest.json') -Object ([ordered]@{ 'tweak.x.nome' = 'Tweak X en' })
}

Describe 'Texts' {
    BeforeEach { Initialize-AkariI18n -Language pt-BR -I18nRoot $script:Root }

    It 'formats placeholders with the culture' {
        Get-AkariText -Key 'a.ola' -Arguments @('Akari') | Should -Be 'Ola Akari'
        Get-AkariText -Key 'a.num' -Arguments @(2.5) | Should -Be 'valor 2,5'
        Get-AkariText -Key 'a.so' | Should -Be 'so pt'
    }

    It 'uses .um / .n with -Count and falls back to the base key' {
        Get-AkariText -Key 'a.itens' -Count 1 | Should -Be '1 item'
        Get-AkariText -Key 'a.itens' -Count 0 | Should -Be '0 itens'
        Get-AkariText -Key 'a.itens' -Count 7 | Should -Be '7 itens'
        Get-AkariText -Key 'a.itens' -Count 7 -Arguments @('x') | Should -Be 'x itens'
        Get-AkariText -Key 'a.base' -Count 3 | Should -Be 'base 3'
    }

    It 'merges the manifest file without overriding the interface (AVISO once)' {
        Get-AkariText -Key 'tweak.x.nome' | Should -Be 'Tweak X'
        Get-AkariText -Key 'a.dup' | Should -Be 'interface'
        @(Get-TestLogLine | Where-Object { $_ -match 'AVISO Conflito: a\.dup$' }).Count | Should -BeGreaterThan 0
    }

    It 'returns [key] with one AVISO per missing key' {
        $before = @(Get-TestLogLine | Where-Object { $_ -match 'nao\.existe' }).Count
        Get-AkariText -Key 'nao.existe' | Should -Be '[nao.existe]'
        Get-AkariText -Key 'nao.existe' | Should -Be '[nao.existe]'
        Get-AkariText -Key 'nao.existe' -Count 2 | Should -Be '[nao.existe]'
        @(Get-TestLogLine | Where-Object { $_ -match 'AVISO Texto sem traducao: nao\.existe' }).Count | Should -Be ($before + 1)
    }

    It 'returns the template when the placeholders do not match' {
        Get-AkariText -Key 'a.ruim' -Arguments @('x') | Should -Be 'chave {1}'
    }

    It 'Test-AkariTextKey' {
        Test-AkariTextKey -Key 'a.ola' | Should -BeTrue
        Test-AkariTextKey -Key 'tweak.x.nome' | Should -BeTrue
        Test-AkariTextKey -Key 'zzz.zzz' | Should -BeFalse
    }
}

Describe 'Languages and fallback' {
    It 'uses en and falls back to pt-BR for missing keys' {
        Initialize-AkariI18n -Language en -I18nRoot $script:Root
        Get-AkariLanguage | Should -Be 'en'
        Get-AkariText -Key 'a.ola' -Arguments @('A') | Should -Be 'Hello A'
        Get-AkariText -Key 'a.so' | Should -Be 'so pt'
        Get-AkariText -Key 'tweak.x.nome' | Should -Be 'Tweak X en'
        Get-AkariText -Key 'a.num' -Arguments @(2.5) | Should -Be 'value 2.5'
        (Get-AkariCulture).Name | Should -Be 'en-US'
        @(Get-AkariLanguage -ListAvailable).Codigo | Should -Be @('pt-BR', 'en')
    }

    It 'falls back to pt-BR when the language file is missing' {
        $root = Join-Path $TestDrive 'onlypt'
        Write-TestJson -Path (Join-Path $root 'pt-BR.json') -Object @{ 'a.b' = 'pt'; 'idioma.pt-BR' = 'Portugues' }
        Initialize-AkariI18n -Language en -I18nRoot $root
        Get-AkariLanguage | Should -Be 'pt-BR'
        Get-AkariText -Key 'a.b' | Should -Be 'pt'
        @(Get-AkariLanguage -ListAvailable).Count | Should -Be 1
    }

    It 'throws when pt-BR is missing' {
        { Initialize-AkariI18n -Language pt-BR -I18nRoot (Join-Path $TestDrive 'nada') } | Should -Throw '*pt-BR.json*'
    }

    It 'loads pt-BR on demand without Initialize-AkariI18n (22.2)' {
        Remove-Variable -Name AkariI18nState -Scope Script
        Get-AkariText -Key 'comum.cancelar' | Should -Be 'Cancelar'
        Get-AkariLanguage | Should -Be 'pt-BR'
    }

    It 'degrades to [key] when nothing can be loaded' {
        Remove-Variable -Name AkariI18nState -Scope Script
        Mock Initialize-AkariI18n { throw 'no files' }
        Get-AkariText -Key 'comum.cancelar' | Should -Be '[comum.cancelar]'
        Test-AkariTextKey -Key 'comum.cancelar' | Should -BeFalse
        Get-AkariLanguage | Should -Be 'pt-BR'
        (Get-AkariCulture).Name | Should -Be 'pt-BR'
        { Get-AkariI18nDictionary } | Should -Throw
    }

    It 'uses the repository i18n folder when the paths are not initialized' {
        $saved = Get-AkariInternalScriptValue -Name AkariPathState
        Remove-Variable -Name AkariPathState -Scope Script
        try {
            Get-AkariInternalI18nRoot | Should -Be (Join-Path $script:RepoRoot 'i18n')
        } finally {
            $script:AkariPathState = $saved
        }
    }
}

Describe 'Formatting' {
    BeforeAll { Initialize-AkariI18n -Language pt-BR }

    It 'formats numbers with the culture' {
        Format-AkariNumber -Value 2.94 | Should -Be '2,9'
        Format-AkariNumber -Value 1234.5 -Decimals 0 | Should -Be '1.235'
    }

    It 'formats bytes as <Expected>' -ForEach @(
        @{ Bytes = 0; Expected = '0 KB' }
        @{ Bytes = 500; Expected = '1 KB' }
        @{ Bytes = 319488; Expected = '312 KB' }
        @{ Bytes = 1258291; Expected = '1,2 MB' }
        @{ Bytes = 3221225472; Expected = '3,0 GB' }
        @{ Bytes = 2199023255552; Expected = '2,0 TB' }
    ) {
        Format-AkariBytes -Bytes $Bytes | Should -Be $Expected
    }

    It 'formats dates with the i18n formats' {
        $d = [datetime]'2026-12-15T09:05:07'
        Format-AkariDate -Date $d -Format hora | Should -Be '09:05'
        Format-AkariDate -Date $d -Format horaSegundos | Should -Be '09:05:07'
        Format-AkariDate -Date $d -Format dataCurta | Should -Be '15/12'
        Format-AkariDate -Date $d -Format dataCompleta | Should -Be '15/12/2026'
        Format-AkariDate -Date $d -Format dia | Should -Be '15 de dezembro'
    }

    It 'formats relative time' {
        $now = [datetime]'2026-12-15T12:00:00'
        Format-AkariRelativeTime -Date $now.AddSeconds(-20) -Now $now | Should -Be 'agora mesmo'
        Format-AkariRelativeTime -Date $now.AddMinutes(-1) -Now $now | Should -Match '^h. 1 minuto$'
        Format-AkariRelativeTime -Date $now.AddMinutes(-5) -Now $now | Should -Match '^h. 5 minutos$'
        Format-AkariRelativeTime -Date $now.AddHours(-3) -Now $now | Should -Match '^h. 3 horas$'
        Format-AkariRelativeTime -Date $now.AddDays(-2) -Now $now | Should -Match '^h. 2 dias$'
        Format-AkariRelativeTime -Date $now.AddDays(1) -Now $now | Should -Be 'agora mesmo'
        Format-AkariRelativeTime -Date (Get-Date) | Should -Be 'agora mesmo'
    }
}

Describe 'Get-AkariI18nDictionary' {
    It 'returns a ResourceDictionary of raw strings with the pt-BR fallback' {
        Initialize-AkariI18n -Language en -I18nRoot $script:Root
        $rd = Get-AkariI18nDictionary
        $rd.GetType().FullName | Should -Be 'System.Windows.ResourceDictionary'
        $rd['a.ola'] | Should -Be 'Hello {0}'
        $rd['a.so'] | Should -Be 'so pt'
        $rd['a.ola'].GetType().FullName | Should -Be 'System.String'
    }
}

Describe 'Keys used by src/core' {
    It 'every literal Get-AkariText key of the core exists in pt-BR and en' {
        $keys = New-Object 'System.Collections.Generic.HashSet[string]'
        foreach ($f in $script:CoreFiles) {
            $text = [System.IO.File]::ReadAllText($f)
            foreach ($m in [regex]::Matches($text, "-Key '([a-z][a-zA-Z0-9-]*(\.[a-zA-Z0-9-]+)+)'")) { [void]$keys.Add($m.Groups[1].Value) }
        }
        $keys.Count | Should -BeGreaterThan 30
        foreach ($lang in @('pt-BR', 'en')) {
            $json = Read-AkariJson -Path (Join-Path $script:RepoRoot "i18n\$lang.json")
            $names = @($json.psobject.Properties.Name)
            $missing = @($keys | Where-Object { $names -notcontains $_ -and $names -notcontains ($_ + '.um') })
            $missing | Should -BeNullOrEmpty -Because $lang
        }
    }
}
