#Requires -Version 5.1
# Pester 5 - src/core/Net.ps1 (downloads, releases, update). No network: Invoke-WebRequest,
# Invoke-RestMethod and Start-Process are always mocked.

BeforeAll {
    $script:Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . (Join-Path $PSScriptRoot '_CoreStubs.ps1')
    . (Join-Path $script:Repo 'src\core\Net.ps1')
    $script:AbcHash = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
}

Describe 'Net.ps1' {

BeforeEach {
    Initialize-AkariTestStub -Root $TestDrive
}

Describe 'private helpers' {
    It 'quotes arguments like CommandLineToArgvW: <Case>' -ForEach @(
        @{ Case = 'plain'; In = @('a', 'b'); Out = 'a b' }
        @{ Case = 'space'; In = @('C:\a b\x.nip'); Out = '"C:\a b\x.nip"' }
        @{ Case = 'quote'; In = @('say "hi"'); Out = '"say \"hi\""' }
        @{ Case = 'trailing backslash'; In = @('C:\a b\'); Out = '"C:\a b\\"' }
        @{ Case = 'empty'; In = @(''); Out = '""' }
        @{ Case = 'backslash before quote'; In = @('a\"b c'); Out = '"a\\\"b c"' }
    ) {
        ConvertTo-AkariInternalArgumentString -ArgumentList $In | Should -Be $Out
    }

    It 'returns an empty string for no arguments' {
        ConvertTo-AkariInternalArgumentString -ArgumentList @() | Should -Be ''
    }

    It 'reads optional values of objects and hashtables' {
        Get-AkariInternalValue -InputObject ([pscustomobject]@{ a = 1 }) -Name 'a' | Should -Be 1
        Get-AkariInternalValue -InputObject ([pscustomobject]@{ a = 1 }) -Name 'b' | Should -BeNullOrEmpty
        Get-AkariInternalValue -InputObject @{ a = 2 } -Name 'a' | Should -Be 2
        Get-AkariInternalValue -InputObject @{ a = 2 } -Name 'b' | Should -BeNullOrEmpty
        Get-AkariInternalValue -InputObject $null -Name 'a' | Should -BeNullOrEmpty
    }

    It 'parses ISO dates' {
        $d = ConvertTo-AkariInternalDate -Value '2026-12-15T10:42:00-03:00'
        $d | Should -BeOfType ([datetime])
        $d.ToUniversalTime().Hour | Should -Be 13
        $now = Get-Date
        ConvertTo-AkariInternalDate -Value $now | Should -Be $now
        (ConvertTo-AkariInternalDate -Value ([DateTimeOffset]::new($now))) | Should -Be $now
        ConvertTo-AkariInternalDate -Value 'not a date' | Should -BeNullOrEmpty
        ConvertTo-AkariInternalDate -Value $null | Should -BeNullOrEmpty
    }

    It 'parses versions' {
        ConvertTo-AkariInternalVersion -Text 'v5.0.1' | Should -Be ([version]'5.0.1')
        ConvertTo-AkariInternalVersion -Text '5.1.0-beta' | Should -Be ([version]'5.1.0')
        ConvertTo-AkariInternalVersion -Text 'abc' | Should -BeNullOrEmpty
        ConvertTo-AkariInternalVersion -Text '' | Should -BeNullOrEmpty
    }

    It 'points to the absolute Windows PowerShell' {
        Get-AkariInternalPowerShellPath | Should -Be (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe')
    }

    It 'ignores progress and cancellation without a job' {
        Test-AkariInternalCancel -Job $null | Should -BeFalse
        Send-AkariInternalProgress -Job $null -Data @{ a = 1 }
        $script:AkariStubProgress.Count | Should -Be 0
        Send-AkariInternalProgress -Job ([pscustomobject]@{ Id = 1 }) -Data @{ a = 1 }
        $script:AkariStubProgress.Count | Should -Be 1
        Mock Test-AkariAsyncCancel { $true }
        Test-AkariInternalCancel -Job ([pscustomobject]@{ Id = 1 }) | Should -BeTrue
    }

    It 'enables TLS 1.2' {
        Enable-AkariInternalTlsProtocol
        ([System.Net.ServicePointManager]::SecurityProtocol -band [System.Net.SecurityProtocolType]::Tls12) | Should -Be ([System.Net.SecurityProtocolType]::Tls12)
    }

    It 'finds a hash in SHA256SUMS' {
        $sums = "$($script:AbcHash)  bootstrap.ps1`r`n" + ('0' * 64) + " *dist/akari-v5.zip`n"
        Get-AkariInternalSumHash -Text $sums -Name 'bootstrap.ps1' | Should -Be $script:AbcHash
        Get-AkariInternalSumHash -Text $sums -Name 'AKARI-V5.ZIP' | Should -Be ('0' * 64)
        Get-AkariInternalSumHash -Text $sums -Name 'missing.txt' | Should -BeNullOrEmpty
        Get-AkariInternalSumHash -Text '' -Name 'x' | Should -BeNullOrEmpty
    }

    It 'reads web text (string and bytes)' {
        Mock Invoke-WebRequest { [pscustomobject]@{ Content = 'abc' } }
        Get-AkariInternalWebText -Url 'https://example.test/SHA256SUMS' | Should -Be 'abc'
        Mock Invoke-WebRequest { [pscustomobject]@{ Content = [byte[]](0x61, 0x62) } }
        Get-AkariInternalWebText -Url 'https://example.test/SHA256SUMS' | Should -Be 'ab'
    }

    It 'treats a process without WPF application as UI thread' {
        Test-AkariInternalUiThread | Should -BeTrue
    }
}

Describe 'Get-AkariFileHash' {
    It 'returns lowercase SHA256' {
        $p = Join-Path $TestDrive 'abc.txt'
        [System.IO.File]::WriteAllText($p, 'abc')
        Get-AkariFileHash -Path $p | Should -BeExactly $script:AbcHash
    }
}

Describe 'Invoke-AkariDownload' {
    BeforeEach {
        $script:Dest = Join-Path $TestDrive ('dl\' + [guid]::NewGuid().ToString('N') + '.zip')
        Mock Invoke-WebRequest { [System.IO.File]::WriteAllText($OutFile, 'abc') }
    }

    It 'requires the SHA256 and an https URL' {
        @((Get-Command Invoke-AkariDownload).Parameters['Sha256'].Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] })[0].Mandatory | Should -BeTrue
        { Invoke-AkariDownload -Url 'http://x.test/a.zip' -Destination $script:Dest -Sha256 $script:AbcHash } | Should -Throw
    }

    It 'downloads, checks the hash and moves the file' {
        $r = Invoke-AkariDownload -Url 'https://x.test/a.zip' -Destination $script:Dest -Sha256 $script:AbcHash.ToUpperInvariant()
        $r.Ok | Should -BeTrue
        $r.Caminho | Should -Be $script:Dest
        $r.Sha256 | Should -Be $script:AbcHash
        Test-Path -LiteralPath $script:Dest | Should -BeTrue
        Test-Path -LiteralPath ($script:Dest + '.download') | Should -BeFalse
        Should -Invoke Invoke-WebRequest -Times 1 -ParameterFilter { $UserAgent -eq 'akari-optimizer' -and $UseBasicParsing }
        @($script:AkariStubLog | Where-Object { $_.Level -eq 'OK' -and $_.Message -like 'log.msg.download.hashOk*' }).Count | Should -Be 1
    }

    It 'deletes the file when the hash does not match' {
        $r = Invoke-AkariDownload -Url 'https://x.test/a.zip' -Destination $script:Dest -Sha256 ('0' * 64)
        $r.Ok | Should -BeFalse
        $r.Erro | Should -BeLike 'log.msg.download.hashErro*'
        Test-Path -LiteralPath $script:Dest | Should -BeFalse
        Test-Path -LiteralPath ($script:Dest + '.download') | Should -BeFalse
        @($script:AkariStubLog | Where-Object { $_.Level -eq 'ERRO' }).Count | Should -Be 1
    }

    It 'reports network errors and cleans the temporary file' {
        Mock Invoke-WebRequest { [System.IO.File]::WriteAllText($OutFile, 'x'); throw 'offline' }
        $r = Invoke-AkariDownload -Url 'https://x.test/a.zip' -Destination $script:Dest -Sha256 $script:AbcHash
        $r.Ok | Should -BeFalse
        $r.Erro | Should -Be 'offline'
        Test-Path -LiteralPath ($script:Dest + '.download') | Should -BeFalse
        ($script:AkariStubLog | Where-Object { $_.Level -eq 'ERRO' }).Message | Should -BeLike 'log.msg.download.erro*offline'
    }

    It 'only logs [simulacao] in DryRun' {
        $script:AkariStubDryRun = $true
        $r = Invoke-AkariDownload -Url 'https://x.test/a.zip' -Destination $script:Dest -Sha256 $script:AbcHash
        $r.Simulado | Should -BeTrue
        $r.Ok | Should -BeFalse
        Should -Invoke Invoke-WebRequest -Times 0
        $script:AkariStubLog[0].Simulado | Should -BeTrue
        @($script:AkariStubLog | Where-Object { $_.Simulado }).Count | Should -Be 1
    }

    It 'refuses a destination outside tools when elevated' {
        $script:AkariStubAdmin = $true
        $r = Invoke-AkariDownload -Url 'https://x.test/a.zip' -Destination (Join-Path $TestDrive 'elsewhere\a.zip') -Sha256 $script:AbcHash
        $r.Ok | Should -BeFalse
        $r.Erro | Should -Be 'destination outside tools'
        Should -Invoke Invoke-WebRequest -Times 0
        $ok = Invoke-AkariDownload -Url 'https://x.test/a.zip' -Destination (Join-Path $TestDrive 'tools\downloads\a.zip') -Sha256 $script:AbcHash
        $ok.Ok | Should -BeTrue
    }

    It 'honors -WhatIf' {
        $r = Invoke-AkariDownload -Url 'https://x.test/a.zip' -Destination $script:Dest -Sha256 $script:AbcHash -WhatIf
        $r.Simulado | Should -BeTrue
        Should -Invoke Invoke-WebRequest -Times 0
    }

    It 'stops before downloading when the job was canceled' {
        Mock Test-AkariAsyncCancel { $true }
        $r = Invoke-AkariDownload -Url 'https://x.test/a.zip' -Destination $script:Dest -Sha256 $script:AbcHash -Job ([pscustomobject]@{ Id = 1 })
        $r.Erro | Should -Be 'canceled'
        Should -Invoke Invoke-WebRequest -Times 0
    }
}

Describe 'Get-AkariLatestRelease / Test-AkariUpdate' {
    BeforeEach {
        Mock Invoke-RestMethod {
            [pscustomobject]@{
                tag_name = 'v5.1.0'; html_url = 'https://github.com/KhadaRyuuku/akari/releases/tag/v5.1.0'
                published_at = '2026-12-20T10:00:00Z'
                assets = @(
                    [pscustomobject]@{ name = 'other.zip'; browser_download_url = 'https://x.test/other.zip' }
                    [pscustomobject]@{ name = 'akari-v5.zip'; browser_download_url = 'https://x.test/akari-v5.zip' }
                    [pscustomobject]@{ name = 'SHA256SUMS'; browser_download_url = 'https://x.test/SHA256SUMS' }
                    [pscustomobject]@{ name = 'bootstrap.ps1'; browser_download_url = 'https://x.test/bootstrap.ps1' }
                )
            }
        }
    }

    It 'reads the latest release' {
        $r = Get-AkariLatestRelease
        $r.Erro | Should -BeNullOrEmpty
        $r.Versao | Should -Be '5.1.0'
        $r.Tag | Should -Be 'v5.1.0'
        $r.ZipUrl | Should -Be 'https://x.test/akari-v5.zip'
        $r.Sha256SumsUrl | Should -Be 'https://x.test/SHA256SUMS'
        $r.BootstrapUrl | Should -Be 'https://x.test/bootstrap.ps1'
        $r.Publicado | Should -BeOfType ([datetime])
        Should -Invoke Invoke-RestMethod -ParameterFilter { $Uri -like 'https://api.github.com/repos/KhadaRyuuku/*' -and $UserAgent -eq 'akari-optimizer' }
    }

    It 'returns the error when the API fails' {
        Mock Invoke-RestMethod { throw '404 Not Found' }
        (Get-AkariLatestRelease).Erro | Should -Be '404 Not Found'
    }

    It 'flags a release without tag' {
        Mock Invoke-RestMethod { [pscustomobject]@{ name = 'x' } }
        (Get-AkariLatestRelease).Erro | Should -Not -BeNullOrEmpty
    }

    It 'reports a newer version' {
        $u = Test-AkariUpdate
        $u.Disponivel | Should -BeTrue
        $u.Atual | Should -Be '5.0.0'
        $u.Nova | Should -Be '5.1.0'
        $script:AkariStubLog[-1].Message | Should -Be 'log.msg.atualizacao.disponivel|5.1.0'
    }

    It 'reports the same version as current' {
        Mock Get-AkariLatestRelease { [pscustomobject]@{ Versao = '5.0.0'; Erro = $null } }
        (Test-AkariUpdate).Disponivel | Should -BeFalse
        $script:AkariStubLog[-1].Message | Should -Be 'log.msg.atualizacao.atual|5.0.0'
    }

    It 'compares text when the version does not parse' {
        Mock Get-AkariLatestRelease { [pscustomobject]@{ Versao = 'nightly'; Erro = $null } }
        (Test-AkariUpdate).Disponivel | Should -BeTrue
    }

    It 'logs AVISO when the check fails' {
        Mock Get-AkariLatestRelease { [pscustomobject]@{ Versao = $null; Erro = 'offline' } }
        $u = Test-AkariUpdate
        $u.Erro | Should -Be 'offline'
        $script:AkariStubLog[-1].Level | Should -Be 'AVISO'
        Mock Get-AkariLatestRelease { [pscustomobject]@{ Versao = $null; Erro = $null } }
        (Test-AkariUpdate).Erro | Should -Be 'no version'
    }
}

Describe 'Start-AkariUpdate' {
    BeforeEach {
        Mock Test-AkariUpdate { [pscustomobject]@{ Disponivel = $true; Atual = '5.0.0'; Nova = '5.1.0'; Erro = $null } }
        Mock Get-AkariLatestRelease { [pscustomobject]@{ Versao = '5.1.0'; Tag = 'v5.1.0'; Erro = $null
                BootstrapUrl = 'https://x.test/bootstrap.ps1'; Sha256SumsUrl = 'https://x.test/SHA256SUMS' } }
        Mock Get-AkariInternalWebText { "$($script:AbcHash)  bootstrap.ps1" }
        Mock Invoke-AkariDownload { [pscustomobject]@{ Ok = $true; Caminho = "C:\Data\it's\bootstrap.ps1"; Erro = $null } }
        Mock Start-Process { }
    }

    It 'runs the checked bootstrap elevated and asks the UI to close' {
        $r = Start-AkariUpdate
        $r.Ok | Should -BeTrue
        $r.FecharApp | Should -BeTrue
        Should -Invoke Invoke-AkariDownload -Times 1 -ParameterFilter { $Sha256 -eq $script:AbcHash -and $Url -eq 'https://x.test/bootstrap.ps1' }
        Should -Invoke Start-Process -Times 1 -ParameterFilter {
            $FilePath -eq (Get-AkariInternalPowerShellPath) -and $Verb -eq 'RunAs' -and $ArgumentList -like "*Wait-Process -Id $PID*" -and $ArgumentList -like "*it''s*"
        }
    }

    It 'requires an available update' {
        Mock Test-AkariUpdate { [pscustomobject]@{ Disponivel = $false; Atual = '5.0.0'; Nova = '5.0.0'; Erro = $null } }
        $r = Start-AkariUpdate
        $r.Ok | Should -BeFalse
        $r.FecharApp | Should -BeFalse
        $r.Erro | Should -Be 'no update available'
        Should -Invoke Get-AkariLatestRelease -Times 0
        Should -Invoke Start-Process -Times 0
    }

    It 'refuses to run outside the UI thread' {
        Mock Test-AkariInternalUiThread { $false }
        (Start-AkariUpdate).Erro | Should -BeLike '*UI thread*'
        Should -Invoke Test-AkariUpdate -Times 0
    }

    It 'only logs one [simulacao] line in DryRun' {
        $script:AkariStubDryRun = $true
        $r = Start-AkariUpdate
        $r.Simulado | Should -BeTrue
        $r.FecharApp | Should -BeFalse
        Should -Invoke Start-Process -Times 0
        Should -Invoke Invoke-AkariDownload -Times 0
        @($script:AkariStubLog | Where-Object { $_.Simulado }).Count | Should -Be 1
    }

    It 'stops when the release has no bootstrap' {
        Mock Get-AkariLatestRelease { [pscustomobject]@{ Versao = '5.1.0'; Tag = 'v5.1.0'; Erro = $null; BootstrapUrl = $null; Sha256SumsUrl = $null } }
        (Start-AkariUpdate).Ok | Should -BeFalse
        Should -Invoke Start-Process -Times 0
        $script:AkariStubLog[-1].Level | Should -Be 'ERRO'
    }

    It 'stops when SHA256SUMS does not list the bootstrap' {
        Mock Get-AkariInternalWebText { 'nothing' }
        (Start-AkariUpdate).Erro | Should -Be 'bootstrap.ps1 not listed in SHA256SUMS'
        Should -Invoke Start-Process -Times 0
    }

    It 'stops when the download fails' {
        Mock Invoke-AkariDownload { [pscustomobject]@{ Ok = $false; Caminho = $null; Erro = 'x' } }
        (Start-AkariUpdate).Erro | Should -Be 'x'
        Should -Invoke Start-Process -Times 0
    }
}
}
