#Requires -Version 5.1
# Pester 5 - src/core/Winget.ps1. Nothing is installed, updated or removed: winget is
# always mocked; the parser runs on real captures of this PC (fixtures/, read-only
# 'winget list' / 'winget upgrade' / 'winget --version') and on synthetic samples.

BeforeAll {
    $script:Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . (Join-Path $PSScriptRoot '_CoreStubs.ps1')
    . (Join-Path $script:Repo 'src\core\Net.ps1')
    . (Join-Path $script:Repo 'src\core\Stats.ps1')
    . (Join-Path $script:Repo 'src\core\Winget.ps1')
    $fx = Join-Path $PSScriptRoot 'fixtures'
    $script:ListText = [System.IO.File]::ReadAllText((Join-Path $fx 'winget-list.pt-BR.txt'), [System.Text.Encoding]::UTF8)
    $script:UpgradeText = [System.IO.File]::ReadAllText((Join-Path $fx 'winget-upgrade.pt-BR.txt'), [System.Text.Encoding]::UTF8)
    $script:VersionText = [System.IO.File]::ReadAllText((Join-Path $fx 'winget-version.txt'), [System.Text.Encoding]::UTF8)
    $script:Ell = [string][char]0x2026

    function Get-TestTable {
        <# Builds a winget-like table: header, dashes, rows padded to the column widths. #>
        param([string[]]$Header, [object[]]$Rows)
        $w = for ($c = 0; $c -lt $Header.Count; $c++) {
            $m = $Header[$c].Length
            foreach ($r in $Rows) { if ($r[$c].Length -gt $m) { $m = $r[$c].Length } }
            $m + 1
        }
        $fmt = { param($cells) $s = ''; for ($c = 0; $c -lt $cells.Count; $c++) { $s += $cells[$c].PadRight($w[$c]) }; $s.TrimEnd() }
        $linhas = @((& $fmt $Header), ('-' * ((@($w) | Measure-Object -Sum).Sum)))
        foreach ($r in $Rows) { $linhas += (& $fmt $r) }
        return ($linhas -join "`r`n")
    }
}

Describe 'Winget.ps1' {
    BeforeEach {
        Initialize-AkariTestStub -Root $TestDrive
    }

    Context 'console text' {
        It 'removes ANSI, backspaces and carriage-return overwrites' {
            $t = ([string][char]27) + "[2Kabc`b`bX`r`n  -`r  \`r  |`rNome  ID`r`nlast`r`n"
            $l = @(ConvertFrom-AkariInternalConsoleText -Text $t)
            $l[0] | Should -Be 'aX'
            $l[1] | Should -Be 'Nome  ID'
            $l[2] | Should -Be 'last'
            @(ConvertFrom-AkariInternalConsoleText -Text '').Count | Should -Be 0
        }

        It 'flags noise lines: <L>' -ForEach @(
            @{ L = ''; Out = $true }
            @{ L = '   -'; Out = $true }
            @{ L = ' \ '; Out = $true }
            @{ L = '  1.00 MB / 2.00 MB'; Out = $true }
            @{ L = ' 45%'; Out = $true }
            @{ L = 'Instalado com exito'; Out = $false }
        ) {
            Test-AkariInternalNoiseLine -Line $L | Should -Be $Out
        }

        It 'flags progress bars' {
            Test-AkariInternalNoiseLine -Line ('  ' + ([string][char]0x2588 * 5) + ([string][char]0x2592 * 5) + '  3 MB') | Should -BeTrue
        }

        It 'measures cell widths' {
            Get-AkariInternalCharWidth -Char 'a' | Should -Be 1
            Get-AkariInternalCharWidth -Char ([char]0x540D) | Should -Be 2
            Get-AkariInternalCharWidth -Char ([char]0xAC00) | Should -Be 2
            Get-AkariInternalCharWidth -Char ([char]0x0301) | Should -Be 0
            Get-AkariInternalCharWidth -Char ([char]0x20DD) | Should -Be 0
            Get-AkariInternalCharWidth -Char ([char]0x200B) | Should -Be 0
            Get-AkariInternalCharWidth -Char ([char]0x00AD) | Should -Be 0
            Get-AkariInternalCharWidth -Char ([char]0x2705) | Should -Be 2
            Get-AkariInternalCharWidth -Char ([char]0x2648) | Should -Be 2
            Get-AkariInternalCharWidth -Char ([char]0x2600) | Should -Be 1
            Get-AkariInternalCharWidth -Char ([char]0xD83D) | Should -Be 2
            Get-AkariInternalCharWidth -Char ([char]0xDE00) | Should -Be 0
        }
    }

    Context 'ConvertFrom-AkariWingetTable' {
        It 'parses the pt-BR list sample (spinner, ARP with spaces, MSIX, truncated id, CJK)' {
            $rows = @(ConvertFrom-AkariWingetTable -Text $script:ListText)
            $rows.Count | Should -Be 9
            $z = $rows | Where-Object { $_.Id -eq '7zip.7zip' }
            $z.Nome | Should -Be '7-Zip 24.08 (x64)'
            $z.Versao | Should -Be '24.08'
            $z.Disponivel | Should -Be '24.09'
            $z.Origem | Should -Be 'winget'
            $arp = $rows | Where-Object { $_.Id -eq 'ARP\Machine\X64\Fabrikam Game 123' }
            $arp.Versao | Should -Be 'Unknown'
            $arp.Origem | Should -BeNullOrEmpty
            ($rows | Where-Object { $_.Id -eq 'Contoso.Editor' }).Disponivel | Should -BeNullOrEmpty
            ($rows | Where-Object { $_.Id -like 'MSIX\*' }).Versao | Should -Be '1.0.0.0'
            $vc = $rows | Where-Object { $_.Truncado }
            $vc.Id | Should -Be 'Microsoft.VCRedist.2015+'
            $vc.Disponivel | Should -Be '14.42.0'
            $cjk = $rows | Where-Object { $_.Id -eq 'Northwind.Sample' }
            $cjk.Nome | Should -Be ([string][char]0x793A + [char]0x4F8B + [char]0x5E94 + [char]0x7528 + ' Pro')
            $cjk.Versao | Should -Be '2.0'
            ($rows | Where-Object { $_.Id -eq '9NBLGGH0TEST' }).Origem | Should -Be 'msstore'
        }

        It 'parses the pt-BR upgrade sample and stops at the summary lines' {
            $rows = @(ConvertFrom-AkariWingetTable -Text $script:UpgradeText)
            $rows.Count | Should -Be 3
            ($rows | Where-Object { $_.Id -eq 'Northwind.Browser' }).Disponivel | Should -Be '121.0'
            ($rows | Where-Object { $_.Id -eq 'Microsoft.VCRedist.2015+' }).Truncado | Should -BeTrue
        }
        It 'ignores spinner frames and progress before an English header' {
            $tab = Get-TestTable -Header @('Name', 'Id', 'Version', 'Available', 'Source') -Rows @(
                , @('Mozilla Firefox (x64 en-US)', 'Mozilla.Firefox', '120.0', '121.0', 'winget'))
            $t = "   -`r   \`r   |`r   /`r" + "`r`n" + '  1.00 MB / 2.00 MB' + "`r`n" + $tab + "`r`n1 upgrades available.`r`n"
            $r = @(ConvertFrom-AkariWingetTable -Text $t)
            $r.Count | Should -Be 1
            $r[0].Id | Should -Be 'Mozilla.Firefox'
            $r[0].Disponivel | Should -Be '121.0'
            $r[0].Origem | Should -Be 'winget'
        }

        It 'returns truncated ids without the ellipsis' {
            $tab = Get-TestTable -Header @('Nome', 'ID', 'Versao', 'Disponivel', 'Origem') -Rows @(
                @('Microsoft Visual C++ v14 Redistributable (x86) - 14.52', ('Microsoft.VCRedist.2015+' + $script:Ell), '14.52.1', '14.52.2', 'winget'),
                @('Algum App', 'Contoso.Really...', '1.0', '1.1', 'winget'))
            $r = @(ConvertFrom-AkariWingetTable -Text $tab)
            $r[0].Id | Should -Be 'Microsoft.VCRedist.2015+'
            $r[0].Truncado | Should -BeTrue
            $r[1].Id | Should -Be 'Contoso.Really'
            $r[1].Truncado | Should -BeTrue
        }

        It 'reads a 4th column with only source names as Source' {
            $t = Get-TestTable -Header @('Name', 'Id', 'Version', 'Col4') -Rows @(@('A', 'Contoso.A', '1.0', 'winget'), @('B', 'Contoso.B', '2.0', 'msstore'), @('C', 'ARP\C', '3.0', ''))
            $r = @(ConvertFrom-AkariWingetTable -Text $t)
            ($r | ForEach-Object { $_.Origem }) | Should -Be @('winget', 'msstore', $null)
            @($r | Where-Object { $_.Disponivel }).Count | Should -Be 0
        }

        It 'reads 4 columns as Source or Available by content' {
            $src = Get-TestTable -Header @('Name', 'Id', 'Version', 'Source') -Rows @(, @('Git', 'Git.Git', '2.45.0', 'winget'))
            $r = @(ConvertFrom-AkariWingetTable -Text $src)
            $r[0].Origem | Should -Be 'winget'
            $r[0].Disponivel | Should -BeNullOrEmpty
            $av = Get-TestTable -Header @('Name', 'Id', 'Version', 'Available') -Rows @(, @('Git', 'Git.Git', '2.45.0', '2.46.0'))
            $r = @(ConvertFrom-AkariWingetTable -Text $av)
            $r[0].Disponivel | Should -Be '2.46.0'
            $r[0].Origem | Should -BeNullOrEmpty
        }

        It 'aligns rows with East Asian wide names by display cells' {
            $nome = [string]([char]0x540D) + [string]([char]0x524D) + 'App'
            $hdr = 'Name'.PadRight(9) + 'Id'.PadRight(12) + 'Version'
            $row = $nome + '  ' + 'Contoso.App'.PadRight(12) + '1.0'
            $t = $hdr + "`r`n" + ('-' * 28) + "`r`n" + $row
            $r = @(ConvertFrom-AkariWingetTable -Text $t)
            $r[0].Nome | Should -Be $nome
            $r[0].Id | Should -Be 'Contoso.App'
            $r[0].Versao | Should -Be '1.0'
        }

        It 'drops a header word that is not a real column start' {
            $hdr = 'Package Name'.PadRight(20) + 'Id'.PadRight(14) + 'Version'
            $rows = @(('Firefox-Browser x'.PadRight(20) + 'Mozilla.Ff'.PadRight(14) + '1.0'), ('Abc'.PadRight(20) + 'Contoso.A'.PadRight(14) + '2.0'))
            $t = (@($hdr, ('-' * 41)) + $rows) -join "`r`n"
            $r = @(ConvertFrom-AkariWingetTable -Text $t)
            $r.Count | Should -Be 2
            $r[0].Nome | Should -Be 'Firefox-Browser x'
            $r[0].Id | Should -Be 'Mozilla.Ff'
        }

        It 'parses consecutive tables (explicit targeting section)' {
            $a = Get-TestTable -Header @('Name', 'Id', 'Version', 'Available', 'Source') -Rows @(, @('A', 'Contoso.A', '1.0', '2.0', 'winget'))
            $b = Get-TestTable -Header @('Name', 'Id', 'Version', 'Available', 'Source') -Rows @(, @('B', 'Contoso.B', '1.0', '3.0', 'winget'))
            $r = @(ConvertFrom-AkariWingetTable -Text ($a + "`r`nThe following packages require explicit targeting:`r`n" + $b))
            ($r | ForEach-Object { $_.Id }) | Should -Be @('Contoso.A', 'Contoso.B')
        }

        It 'returns nothing without a table' {
            @(ConvertFrom-AkariWingetTable -Text 'No installed package found matching input criteria.').Count | Should -Be 0
            @(ConvertFrom-AkariWingetTable -Text ("a b`r`n" + ('-' * 20))).Count | Should -Be 0
        }
    }

    Context 'process helpers (harmless real processes)' {
        It 'runs a command with redirected output' {
            $cmd = Join-Path $env:SystemRoot 'System32\cmd.exe'
            $x = Invoke-AkariInternalExe -FilePath $cmd -ArgumentList @('/d', '/c', 'echo hello & echo err 1>&2 & exit 3')
            $x.ExitCode | Should -Be 3
            $x.TimedOut | Should -BeFalse
            $x.Saida | Should -Contain 'hello'
            $x.Texto | Should -Match 'err'
            $y = Invoke-AkariInternalExe -FilePath $cmd -ArgumentList @('/d', '/c', 'echo ok') -Utf8
            $y.Saida | Should -Contain 'ok'
        }

        It 'kills a command on timeout' {
            $ping = Join-Path $env:SystemRoot 'System32\PING.EXE'
            $x = Invoke-AkariInternalExe -FilePath $ping -ArgumentList @('-n', '6', '127.0.0.1') -TimeoutSeconds 1
            $x.TimedOut | Should -BeTrue
            $x.ExitCode | Should -Be -1
        }

        It 'starts and waits for a process' {
            $cmd = Join-Path $env:SystemRoot 'System32\cmd.exe'
            (Invoke-AkariInternalWaitProcess -FilePath $cmd -ArgumentList @('/d', '/c', 'exit 7') -Hidden -TimeoutSeconds 30).ExitCode | Should -Be 7
            $ping = Join-Path $env:SystemRoot 'System32\PING.EXE'
            $x = Invoke-AkariInternalWaitProcess -FilePath $ping -ArgumentList @('-n', '6', '127.0.0.1') -Hidden -TimeoutSeconds 1 -KillOnTimeout
            $x.TimedOut | Should -BeTrue
            $x.ExitCode | Should -BeNullOrEmpty
        }

        It 'waits for the child processes of an installer' {
            $script:Filhos = New-Object System.Collections.Generic.Queue[object]
            $script:Filhos.Enqueue(@(4242)); $script:Filhos.Enqueue(@())
            Mock Get-AkariInternalChildProcessId { $script:Filhos.Dequeue() }
            Mock Start-Sleep { }
            $cmd = Join-Path $env:SystemRoot 'System32\cmd.exe'
            $x = Invoke-AkariInternalWaitProcess -FilePath $cmd -ArgumentList @('/d', '/c', 'exit 0') -Hidden -TimeoutSeconds 30 -WaitTree
            $x.ExitCode | Should -Be 0
            $x.TimedOut | Should -BeFalse
            Should -Invoke Get-AkariInternalChildProcessId -Times 2 -Exactly
            Should -Invoke Start-Sleep -Times 1 -Exactly
        }

        It 'reports a timeout when children never finish' {
            Mock Get-AkariInternalChildProcessId { @(4242) }
            $cmd = Join-Path $env:SystemRoot 'System32\cmd.exe'
            $x = Invoke-AkariInternalWaitProcess -FilePath $cmd -ArgumentList @('/d', '/c', 'exit 0') -Hidden -TimeoutSeconds 1 -WaitTree
            $x.TimedOut | Should -BeTrue
            $x.ExitCode | Should -Be 0
        }

        It 'lists descendants created after the start' {
            $agora = Get-Date
            Mock Get-AkariInternalCimData {
                [pscustomobject]@{ ProcessId = 10; ParentProcessId = 1; CreationDate = $agora }
                [pscustomobject]@{ ProcessId = 11; ParentProcessId = 10; CreationDate = $agora }
                [pscustomobject]@{ ProcessId = 12; ParentProcessId = 1; CreationDate = $agora.AddHours(-1) }
                [pscustomobject]@{ ProcessId = 13; ParentProcessId = 99; CreationDate = $agora }
            }
            @(Get-AkariInternalChildProcessId -ParentId 1 -Since $agora.AddMinutes(-1)) | Should -Be @(10, 11)
        }
    }

    Context 'winget discovery and status' {
        It 'resolves winget from App Installer, never from user folders when elevated' {
            Mock Get-AkariInternalAppInstallerLocation { 'C:\Program Files\WindowsApps\Microsoft.DesktopAppInstaller_1.0_x64__8wekyb3d8bbwe' }
            Mock Test-AkariInternalFile { $true }
            Get-AkariInternalWingetPath | Should -Be 'C:\Program Files\WindowsApps\Microsoft.DesktopAppInstaller_1.0_x64__8wekyb3d8bbwe\winget.exe'
            Mock Get-AkariInternalAppInstallerLocation { $null }
            $script:AkariStubAdmin = $true
            Get-AkariInternalWingetPath | Should -BeNullOrEmpty
            $script:AkariStubAdmin = $false
            Get-AkariInternalWingetPath | Should -Be (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe')
            Mock Test-AkariInternalFile { $false }
            Mock Get-Command -ParameterFilter { $Name -eq 'winget.exe' } { [pscustomobject]@{ Source = 'C:\Tools\winget.exe' } }
            Get-AkariInternalWingetPath | Should -Be 'C:\Tools\winget.exe'
            Mock Get-Command -ParameterFilter { $Name -eq 'winget.exe' } { }
            Get-AkariInternalWingetPath | Should -BeNullOrEmpty
        }

        It 'accepts the App Installer location only under Program Files\WindowsApps' {
            $script:Loc = Join-Path $env:ProgramFiles 'WindowsApps\Microsoft.DesktopAppInstaller_1.30_x64__8wekyb3d8bbwe'
            Mock Get-AppxPackage { [pscustomobject]@{ Version = '1.29.0.0'; InstallLocation = 'C:\old' }, [pscustomobject]@{ Version = '1.30.0.0'; InstallLocation = $script:Loc } }
            Get-AkariInternalAppInstallerLocation | Should -Be $script:Loc
            Mock Get-AppxPackage { [pscustomobject]@{ Version = '1.30.0.0'; InstallLocation = 'C:\Users\x\fake' } }
            Get-AkariInternalAppInstallerLocation | Should -BeNullOrEmpty
            Mock Get-AppxPackage { throw 'no appx' }
            Get-AkariInternalAppInstallerLocation | Should -BeNullOrEmpty
            Test-AkariInternalFile -Path '' | Should -BeFalse
            Test-AkariInternalFile -Path (Get-AkariInternalPowerShellPath) | Should -BeTrue
        }

        It 'reads the winget version (real capture)' {
            Mock Get-AkariInternalWingetPath { 'C:\w\winget.exe' }
            Mock Invoke-AkariInternalExe { [pscustomobject]@{ ExitCode = 0; Texto = $script:VersionText; Saida = @(ConvertFrom-AkariInternalConsoleText -Text $script:VersionText); TimedOut = $false } }
            $w = Test-AkariWinget
            $w.Disponivel | Should -BeTrue
            $w.Versao | Should -Be '1.30.320'
            $w.Caminho | Should -Be 'C:\w\winget.exe'
            Should -Invoke Invoke-AkariInternalExe -ParameterFilter { $ArgumentList -contains '--version' -and $Utf8 }
        }

        It 'reports winget missing or broken' {
            Mock Get-AkariInternalWingetPath { $null }
            (Test-AkariWinget).Disponivel | Should -BeFalse
            Mock Get-AkariInternalWingetPath { 'C:\w\winget.exe' }
            Mock Invoke-AkariInternalExe { [pscustomobject]@{ ExitCode = 1; Texto = ''; Saida = @(); TimedOut = $false } }
            (Test-AkariWinget).Disponivel | Should -BeFalse
            Mock Invoke-AkariInternalExe { throw 'blocked' }
            (Test-AkariWinget).Disponivel | Should -BeFalse
        }

        It 'merges list and upgrade from the CLI and fails on errors' {
            Mock Get-AkariInternalWingetModule { $null }
            Mock Invoke-AkariInternalExe -ParameterFilter { $ArgumentList[0] -eq 'list' } { [pscustomobject]@{ ExitCode = 0; Texto = $script:ListText; Saida = @(); TimedOut = $false } }
            Mock Invoke-AkariInternalExe -ParameterFilter { $ArgumentList[0] -eq 'upgrade' } { [pscustomobject]@{ ExitCode = 0; Texto = $script:UpgradeText; Saida = @(); TimedOut = $false } }
            $p = @(Get-AkariInternalWingetPackage -WingetPath 'C:\w\winget.exe')
            $p.Count | Should -Be 9
            @($p | Where-Object { $_.Disponivel }).Count | Should -Be 3
            Should -Invoke Invoke-AkariInternalExe -Times 2 -Exactly -ParameterFilter { $ArgumentList -contains '--accept-source-agreements' -and $Utf8 }
            Mock Invoke-AkariInternalExe -ParameterFilter { $ArgumentList[0] -eq 'upgrade' } { [pscustomobject]@{ ExitCode = -1978335212; Texto = 'No package'; Saida = @(); TimedOut = $false } }
            @(Get-AkariInternalWingetPackage -WingetPath 'C:\w\winget.exe').Count | Should -Be 9
            Mock Invoke-AkariInternalExe -ParameterFilter { $ArgumentList[0] -eq 'upgrade' } { [pscustomobject]@{ ExitCode = 0; Texto = ''; Saida = @(); TimedOut = $true } }
            { Get-AkariInternalWingetPackage -WingetPath 'C:\w\winget.exe' } | Should -Throw '*upgrade: timeout'
            Mock Invoke-AkariInternalExe -ParameterFilter { $ArgumentList[0] -eq 'list' } { [pscustomobject]@{ ExitCode = -2147024891; Texto = ''; Saida = @(); TimedOut = $false } }
            { Get-AkariInternalWingetPackage -WingetPath 'C:\w\winget.exe' } | Should -Throw '*list: 0x80070005'
            { Get-AkariInternalWingetPackage -WingetPath '' } | Should -Throw
        }

        It 'reports desconhecido (never disponivel) when winget list fails' {
            Mock Get-AkariInternalWingetPath { 'C:\w\winget.exe' }
            Mock Get-AkariInternalWingetModule { $null }
            Mock Invoke-AkariInternalExe { [pscustomobject]@{ ExitCode = 1; Texto = ''; Saida = @(); TimedOut = $false } }
            $s = @(Get-AkariAppStatus -App @([pscustomobject]@{ id = 'Mozilla.Firefox'; nome = 'Firefox'; fonte = 'winget' }))
            $s[0].Status | Should -Be 'desconhecido'
        }

        It 'prefers Microsoft.WinGet.Client when installed' {
            function Get-WinGetPackage { }
            Mock Get-AkariInternalWingetModule { [pscustomobject]@{ Name = 'Microsoft.WinGet.Client'; Path = 'C:\Program Files\WindowsPowerShell\Modules\Microsoft.WinGet.Client\Microsoft.WinGet.Client.psd1' } }
            Mock Import-Module { }
            Mock Get-WinGetPackage {
                [pscustomobject]@{ Name = 'Git'; Id = 'Git.Git'; InstalledVersion = '2.45'; IsUpdateAvailable = $true; AvailableVersions = @('2.47', '2.46'); Source = 'winget' }
                [pscustomobject]@{ Name = '7-Zip'; Id = '7zip.7zip'; InstalledVersion = '24.09'; IsUpdateAvailable = $false; AvailableVersions = @(); Source = 'winget' }
            }
            Mock Invoke-AkariInternalExe { }
            $p = @(Get-AkariInternalWingetPackage -WingetPath 'C:\w\winget.exe')
            $p.Count | Should -Be 2
            $p[0].Disponivel | Should -Be '2.47'
            $p[1].Disponivel | Should -BeNullOrEmpty
            Should -Invoke Invoke-AkariInternalExe -Times 0
            Should -Invoke Import-Module -ParameterFilter { $Name -like 'C:\Program Files\*' }
            Mock Get-WinGetPackage { throw 'COM error' }
            Mock Invoke-AkariInternalExe { [pscustomobject]@{ ExitCode = 0; Texto = $script:UpgradeText; Saida = @(); TimedOut = $false } }
            @(Get-AkariInternalWingetPackage -WingetPath 'C:\w\winget.exe').Count | Should -Be 3
        }

        It 'loads Microsoft.WinGet.Client elevated only from Program Files or SystemRoot' {
            $doc = [pscustomobject]@{ Name = 'Microsoft.WinGet.Client'; Version = [version]'2.0'; ModuleBase = 'C:\Users\x\Documents\WindowsPowerShell\Modules\Microsoft.WinGet.Client\2.0'; Path = 'a.psd1' }
            $pf = [pscustomobject]@{ Name = 'Microsoft.WinGet.Client'; Version = [version]'1.0'; ModuleBase = (Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules\Microsoft.WinGet.Client\1.0'); Path = 'b.psd1' }
            $script:Mods = @($doc, $pf)
            Mock Get-Module { $script:Mods }
            (Get-AkariInternalWingetModule).Path | Should -Be 'a.psd1'
            $script:AkariStubAdmin = $true
            (Get-AkariInternalWingetModule).Path | Should -Be 'b.psd1'
            $script:Mods = @($doc)
            Get-AkariInternalWingetModule | Should -BeNullOrEmpty
        }

        It 'matches packages by id and by name' {
            $rows = @(
                [pscustomobject]@{ Nome = 'Microsoft Visual C++'; Id = 'Microsoft.VCRedist.2015+'; Versao = '1'; Disponivel = $null; Truncado = $true }
                [pscustomobject]@{ Nome = 'Microsoft Visual C++'; Id = 'Microsoft.VCRedist.2015+'; Versao = '1'; Disponivel = '2'; Truncado = $true }
                [pscustomobject]@{ Nome = 'Contoso Runtime'; Id = 'Contoso.Runtime'; Versao = '1'; Disponivel = $null; Truncado = $false }
                [pscustomobject]@{ Nome = 'Contoso Runtime'; Id = 'Contoso.Runtime'; Versao = '1'; Disponivel = '2'; Truncado = $false }
                [pscustomobject]@{ Nome = 'Tree Size v4.33'; Id = 'ARP\x'; Versao = '4.33'; Disponivel = $null; Truncado = $false }
                [pscustomobject]@{ Nome = 'GameTools'; Id = 'ARP\y'; Versao = '1'; Disponivel = $null; Truncado = $false }
            )
            (Find-AkariInternalPackage -Package $rows -Id 'contoso.runtime').Disponivel | Should -Be '2'
            $vc = Find-AkariInternalPackage -Package $rows -Id 'Microsoft.VCRedist.2015+.x64'
            $vc.Id | Should -Be 'Microsoft.VCRedist.2015+'
            $vc.Disponivel | Should -Be '2'
            Find-AkariInternalPackage -Package $rows -Id 'Mozilla.Firefox' | Should -BeNullOrEmpty
            $dois = @($rows[0], [pscustomobject]@{ Nome = 'x'; Id = 'Microsoft.VCRedist'; Versao = '1'; Disponivel = $null; Truncado = $true })
            Find-AkariInternalPackage -Package $dois -Id 'Microsoft.VCRedist.2015+.x64' | Should -BeNullOrEmpty
            (Find-AkariInternalPackageByName -Package $rows -Name 'Tree Size').Versao | Should -Be '4.33'
            Find-AkariInternalPackageByName -Package $rows -Name 'Game' | Should -BeNullOrEmpty
            (Find-AkariInternalPackageByName -Package $rows -Name 'GameTools').Id | Should -Be 'ARP\y'
        }

        It 'computes the status of every kind of app' {
            Mock Get-AkariInternalWingetPath { 'C:\w\winget.exe' }
            Mock Get-AkariInternalWingetPackage { ConvertFrom-AkariWingetTable -Text $script:ListText }
            $apps = @(
                [pscustomobject]@{ id = '7zip.7zip'; nome = '7-Zip'; categoria = 'utilitarios'; fonte = 'winget' }
                [pscustomobject]@{ id = 'Contoso.Editor'; nome = 'Editor'; categoria = 'dev'; fonte = 'winget' }
                [pscustomobject]@{ id = 'Mozilla.Firefox'; nome = 'Firefox'; categoria = 'navegadores'; fonte = 'winget' }
                [pscustomobject]@{ id = '9NKSQGP7F2NH'; nome = 'WhatsApp'; categoria = 'utilitarios'; fonte = 'msstore' }
                [pscustomobject]@{ id = 'navegador'; nome = 'Navegador Exemplo'; categoria = 'utilitarios'; fonte = 'url'; url = 'https://x.test/w.exe'; sha256 = ('a' * 64); versao = '121.0' }
                [pscustomobject]@{ id = 'editor'; nome = 'Contoso Editor'; categoria = 'ferramentas'; fonte = 'url'; url = 'https://x.test/p.exe'; sha256 = ('a' * 64); versao = '3.2.1' }
                [pscustomobject]@{ id = 'islc'; nome = 'ISLC'; categoria = 'ferramentas'; fonte = 'url'; url = 'https://x.test/i.exe'; sha256 = ('a' * 64) }
                [pscustomobject]@{ id = 'exm'; nome = 'EXM'; categoria = 'ferramentas'; fonte = 'url'; site = 'https://exm.test' }
            )
            $s = @(Get-AkariAppStatus -App $apps)
            $s.Count | Should -Be 8
            ($s | ForEach-Object { $_.Status }) | Should -Be @('atualizacao', 'instalado', 'disponivel', 'disponivel', 'atualizacao', 'instalado', 'disponivel', 'site')
            $s[0].VersaoInstalada | Should -Be '24.08'
            $s[0].VersaoDisponivel | Should -Be '24.09'
            $s[4].VersaoInstalada | Should -Be '120.0'
            $s[4].VersaoDisponivel | Should -Be '121.0'
            $script:AkariStubLog[0].Message | Should -Be 'log.msg.winget.lista|9|3'
        }

        It 'reports desconhecido without winget or when listing fails' {
            $apps = @(
                [pscustomobject]@{ id = 'Contoso.Editor'; nome = 'Editor'; fonte = 'winget' }
                [pscustomobject]@{ id = 'islc'; nome = 'ISLC'; fonte = 'url'; url = 'https://x.test/i.exe'; sha256 = ('a' * 64) }
            )
            Mock Get-AkariInternalWingetPath { $null }
            $s = @(Get-AkariAppStatus -App $apps)
            $s[0].Status | Should -Be 'desconhecido'
            $s[1].Status | Should -Be 'disponivel'
            $script:AkariStubLog[-1].Message | Should -Be 'log.msg.winget.ausente'
            Mock Get-AkariInternalWingetPath { 'C:\w\winget.exe' }
            Mock Get-AkariInternalWingetPackage { throw 'source error' }
            (@(Get-AkariAppStatus -App $apps))[0].Status | Should -Be 'desconhecido'
            $script:AkariStubLog[-1].Level | Should -Be 'AVISO'
        }

        It 'does not call winget for site-only apps' {
            Mock Get-AkariInternalWingetPath { 'C:\w\winget.exe' }
            Mock Get-AkariInternalWingetPackage { }
            (Get-AkariAppStatus -App @([pscustomobject]@{ id = 'exm'; nome = 'EXM'; fonte = 'url'; site = 'https://exm.test' })).Status | Should -Be 'site'
            Should -Invoke Get-AkariInternalWingetPackage -Times 0
        }
    }

    Context 'install / update / uninstall' {
        BeforeEach {
            $script:Firefox = [pscustomobject]@{ id = 'Mozilla.Firefox'; nome = 'Firefox'; categoria = 'navegadores'; fonte = 'winget' }
            $script:Store = [pscustomobject]@{ id = '9NKSQGP7F2NH'; nome = 'WhatsApp'; categoria = 'utilitarios'; fonte = 'msstore' }
            Mock Get-AkariInternalWingetPath { 'C:\w\winget.exe' }
            Mock Invoke-AkariInternalExe { [pscustomobject]@{ ExitCode = 0; Texto = ''; Saida = @('Instalado com exito'); TimedOut = $false } }
        }

        It 'installs with the exact winget command' {
            $r = Install-AkariApp -App $script:Firefox
            $r.Status | Should -Be 'ok'
            $r.Prefixo | Should -Be 'winget'
            $r.Acao | Should -Be 'instalar'
            $r.Id | Should -Be 'Mozilla.Firefox'
            Should -Invoke Invoke-AkariInternalExe -ParameterFilter {
                ($ArgumentList -join ' ') -eq 'install --id Mozilla.Firefox -e --silent --accept-source-agreements --accept-package-agreements --disable-interactivity' -and $FilePath -eq 'C:\w\winget.exe'
            }
            @($script:AkariStubLog | Where-Object { $_.Message -eq 'Instalado com exito' -and $_.Prefix -eq 'winget' }).Count | Should -Be 1
            $r.Mensagens[-1] | Should -Be 'log.msg.winget.ok|Firefox'
        }

        It 'adds --source msstore and builds update/uninstall commands' {
            [void](Install-AkariApp -App $script:Store)
            Should -Invoke Invoke-AkariInternalExe -ParameterFilter { ($ArgumentList -join ' ') -like 'install --id 9NKSQGP7F2NH * --source msstore' }
            (Update-AkariApp -App $script:Firefox).Acao | Should -Be 'atualizar'
            Should -Invoke Invoke-AkariInternalExe -ParameterFilter { ($ArgumentList -join ' ') -eq 'upgrade --id Mozilla.Firefox -e --silent --accept-source-agreements --accept-package-agreements --disable-interactivity' }
            (Uninstall-AkariApp -App $script:Firefox).Acao | Should -Be 'desinstalar'
            Should -Invoke Invoke-AkariInternalExe -ParameterFilter { ($ArgumentList -join ' ') -eq 'uninstall --id Mozilla.Firefox -e --silent --disable-interactivity' -and $TimeoutSeconds -eq 600 }
        }

        It 'maps exit code <Code> of <Acao> to <Status>' -ForEach @(
            @{ Acao = 'Install'; Code = -1978335135; Status = 'pulado'; Msg = 'log.msg.winget.jaInstalado*'; Boot = $false }
            @{ Acao = 'Install'; Code = -1978334963; Status = 'pulado'; Msg = 'log.msg.winget.jaInstalado*'; Boot = $false }
            @{ Acao = 'Install'; Code = -1978334967; Status = 'ok'; Msg = 'log.msg.winget.reinicio*'; Boot = $true }
            @{ Acao = 'Install'; Code = 3010; Status = 'ok'; Msg = 'log.msg.winget.reinicio*'; Boot = $true }
            @{ Acao = 'Install'; Code = -1978335212; Status = 'erro'; Msg = 'log.msg.winget.erro|Firefox|0x8A150014'; Boot = $false }
            @{ Acao = 'Update'; Code = -1978335189; Status = 'pulado'; Msg = 'log.msg.winget.semAtualizacao*'; Boot = $false }
            @{ Acao = 'Update'; Code = -1978335212; Status = 'pulado'; Msg = 'log.msg.winget.naoInstalado*'; Boot = $false }
            @{ Acao = 'Uninstall'; Code = -1978335212; Status = 'pulado'; Msg = 'log.msg.winget.naoInstalado*'; Boot = $false }
            @{ Acao = 'Uninstall'; Code = 5; Status = 'erro'; Msg = 'log.msg.winget.erro|Firefox|0x00000005'; Boot = $false }
        ) {
            $script:Code = $Code
            Mock Invoke-AkariInternalExe { [pscustomobject]@{ ExitCode = $script:Code; Texto = ''; Saida = @(); TimedOut = $false } }
            $r = & "$Acao-AkariApp" -App $script:Firefox
            $r.Status | Should -Be $Status
            $r.RequerReinicio | Should -Be $Boot
            $r.Mensagens[-1] | Should -BeLike $Msg
        }

        It 'reports a winget timeout, a missing winget and exceptions' {
            Mock Invoke-AkariInternalExe { [pscustomobject]@{ ExitCode = -1; Texto = ''; Saida = @(); TimedOut = $true } }
            (Install-AkariApp -App $script:Firefox).Erro | Should -Be 'log.msg.script.timeout|winget|1800'
            Mock Invoke-AkariInternalExe { throw 'access denied' }
            $r = Install-AkariApp -App $script:Firefox
            $r.Status | Should -Be 'erro'
            $r.Erro | Should -Be 'access denied'
            Mock Get-AkariInternalWingetPath { $null }
            (Install-AkariApp -App $script:Firefox).Erro | Should -Be 'log.msg.winget.ausente'
        }

        It 'only simulates in DryRun and with -WhatIf' {
            $script:AkariStubDryRun = $true
            $r = Install-AkariApp -App $script:Firefox
            $r.Status | Should -Be 'simulado'
            $script:AkariStubLog[-1].Simulado | Should -BeTrue
            $script:AkariStubLog[-1].Message | Should -Be 'log.msg.winget.instalando|Firefox|Mozilla.Firefox'
            (Uninstall-AkariApp -App $script:Firefox).Status | Should -Be 'simulado'
            $script:AkariStubDryRun = $false
            (Update-AkariApp -App $script:Firefox -WhatIf).Status | Should -Be 'simulado'
            Should -Invoke Invoke-AkariInternalExe -Times 0
        }

        It 'writes exactly one [simulacao] line per simulated action' {
            $script:AkariStubDryRun = $true
            [void](Install-AkariApp -App $script:Firefox)
            @($script:AkariStubLog | Where-Object { $_.Simulado }).Count | Should -Be 1
        }

        It 'rejects invalid items before the DryRun gate: <Case>' -ForEach @(
            @{ Case = 'winget id'; App = [pscustomobject]@{ id = 'bad id'; nome = 'X'; fonte = 'winget' }; Msg = 'log.msg.manifesto.itemInvalido|apps.json|bad id|id' }
            @{ Case = 'msstore id'; App = [pscustomobject]@{ id = '9nblggh4nns1'; nome = 'X'; fonte = 'msstore' }; Msg = 'log.msg.manifesto.itemInvalido|apps.json|9nblggh4nns1|id' }
            @{ Case = 'url id'; App = [pscustomobject]@{ id = '..\evil'; nome = 'X'; fonte = 'url'; url = 'https://x.test/a.exe'; sha256 = ('a' * 64) }; Msg = 'log.msg.manifesto.itemInvalido|apps.json|..\evil|id' }
            @{ Case = 'http url'; App = [pscustomobject]@{ id = 'x'; nome = 'X'; fonte = 'url'; url = 'http://x.test/a.exe'; sha256 = ('a' * 64) }; Msg = 'log.msg.manifesto.itemInvalido|apps.json|x|url' }
            @{ Case = 'missing sha256'; App = [pscustomobject]@{ id = 'x'; nome = 'X'; fonte = 'url'; url = 'https://x.test/a.exe' }; Msg = 'log.msg.app.semHash|X' }
            @{ Case = 'unknown source'; App = [pscustomobject]@{ id = 'x'; nome = 'X'; fonte = 'ftp' }; Msg = 'log.msg.manifesto.itemInvalido|apps.json|x|fonte' }
        ) {
            $script:AkariStubDryRun = $true
            $r = Install-AkariApp -App $App
            $r.Status | Should -Be 'erro'
            $r.Erro | Should -Be $Msg
            @($script:AkariStubLog | Where-Object { $_.Simulado }).Count | Should -Be 0
        }

        It 'skips site-only apps and uninstall of url apps' {
            $site = [pscustomobject]@{ id = 'exm'; nome = 'EXM'; fonte = 'url'; site = 'https://exm.test' }
            $r = Install-AkariApp -App $site
            $r.Status | Should -Be 'pulado'
            $r.Prefixo | Should -Be 'app'
            $r.Mensagens[0] | Should -Be 'log.msg.app.site|EXM|https://exm.test'
            (Update-AkariApp -App $site).Status | Should -Be 'pulado'
            $url = [pscustomobject]@{ id = 'islc'; nome = 'ISLC'; fonte = 'url'; url = 'https://x.test/i.exe'; sha256 = ('a' * 64) }
            $u = Uninstall-AkariApp -App $url
            $u.Status | Should -Be 'pulado'
            $u.Mensagens[0] | Should -Be 'log.msg.app.semDesinstalar|ISLC'
        }
    }

    Context 'url installers' {
        BeforeEach {
            Mock Invoke-AkariDownload {
                $dir = Split-Path -Parent $Destination
                if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
                [System.IO.File]::WriteAllText($Destination, 'x')
                [pscustomobject]@{ Ok = $true; Caminho = $Destination; Sha256 = $Sha256; Erro = $null; Simulado = $false }
            }
            Mock Invoke-AkariInternalWaitProcess { [pscustomobject]@{ ExitCode = 0; TimedOut = $false } }
            $script:Exe = [pscustomobject]@{ id = 'islc'; nome = 'ISLC'; fonte = 'url'; url = 'https://x.test/dl/ISLC%20setup.exe?x=1'; sha256 = ('A' * 64); argumentos = @('/S') }
            $script:Msi = [pscustomobject]@{ id = 'tool'; nome = 'Tool'; fonte = 'url'; url = 'https://x.test/tool.msi'; sha256 = ('b' * 64) }
        }

        It 'downloads, runs hidden with arguments and deletes the installer' {
            $r = Install-AkariApp -App $script:Exe
            $r.Status | Should -Be 'ok'
            $r.Prefixo | Should -Be 'app'
            Should -Invoke Invoke-AkariDownload -ParameterFilter { $Sha256 -eq ('A' * 64) -and $Destination -like '*\tools\downloads\islc_ISLC setup.exe' }
            Should -Invoke Invoke-AkariInternalWaitProcess -ParameterFilter { $Hidden -and $ArgumentList -contains '/S' -and $FilePath -like '*islc_ISLC setup.exe' -and $TimeoutSeconds -eq 3600 }
            Test-Path -LiteralPath (Join-Path $TestDrive 'tools\downloads\islc_ISLC setup.exe') | Should -BeFalse
        }

        It 'runs .msi through msiexec, visible without arguments' {
            Mock Invoke-AkariInternalWaitProcess { [pscustomobject]@{ ExitCode = 3010; TimedOut = $false } }
            $r = Update-AkariApp -App $script:Msi
            $r.Status | Should -Be 'ok'
            $r.RequerReinicio | Should -BeTrue
            Should -Invoke Invoke-AkariInternalWaitProcess -ParameterFilter { $FilePath -eq (Join-Path $env:SystemRoot 'System32\msiexec.exe') -and $ArgumentList[0] -eq '/i' -and -not $Hidden }
        }

        It 'reports installer errors, timeouts, download failures and a missing hash' {
            Mock Invoke-AkariInternalWaitProcess { [pscustomobject]@{ ExitCode = 1603; TimedOut = $false } }
            (Install-AkariApp -App $script:Msi).Erro | Should -Be 'log.msg.script.codigo|tool.msi|1603'
            Mock Invoke-AkariInternalWaitProcess { [pscustomobject]@{ ExitCode = $null; TimedOut = $true } }
            (Install-AkariApp -App $script:Msi).Erro | Should -Be 'log.msg.script.timeout|tool.msi|3600'
            Mock Invoke-AkariDownload { [pscustomobject]@{ Ok = $false; Caminho = $null; Sha256 = $null; Erro = 'hash'; Simulado = $false } }
            $r = Install-AkariApp -App $script:Msi
            $r.Status | Should -Be 'erro'
            $r.Erro | Should -Be 'hash'
            $semHash = [pscustomobject]@{ id = 'x'; nome = 'X'; fonte = 'url'; url = 'https://x.test/'; sha256 = '' }
            (Install-AkariApp -App $semHash).Erro | Should -Be 'log.msg.app.semHash|X'
        }
    }

    Context 'Invoke-AkariAppBatch' {
        BeforeEach {
            $script:Apps = @(
                [pscustomobject]@{ id = 'A.A'; nome = 'A'; fonte = 'winget' }
                [pscustomobject]@{ id = 'B.B'; nome = 'B'; fonte = 'winget' }
                [pscustomobject]@{ id = 'C.C'; nome = 'C'; fonte = 'winget' }
            )
            $script:Res = @{ 'A.A' = 'ok'; 'B.B' = 'erro'; 'C.C' = 'pulado' }
            Mock Install-AkariApp {
                $st = $script:Res[$App.id]
                if ($WhatIfPreference) { $st = 'simulado' }
                [pscustomobject]@{ Id = $App.id; Nome = $App.nome; Prefixo = 'winget'; Acao = 'instalar'; Status = $st; RequerReinicio = ($App.id -eq 'A.A')
                    Mensagens = @(); Erro = $(if ($st -eq 'erro') { 'falhou' } else { $null }); Opcao = $null; DuracaoMs = 1 }
            }
            $script:Job = [pscustomobject]@{ Id = 1 }
        }

        It 'runs every app, reports progress and writes history' {
            $b = Invoke-AkariAppBatch -App $script:Apps -Action Install -Job $script:Job
            $b.Acao | Should -Be 'apps-instalar'
            $b.Origem | Should -Be 'apps'
            $b.Total | Should -Be 3
            $b.Ok | Should -Be 1
            $b.Erro | Should -Be 1
            $b.Pulado | Should -Be 1
            $b.RequerReinicio | Should -Be 1
            $b.Status | Should -Be 'parcial'
            $b.HistoricoId | Should -Be '20261216-120000'
            @($b.Itens).Count | Should -Be 3
            ($script:AkariStubProgress | ForEach-Object { $_.Etapa }) | Should -Be @('item', 'itemFeito', 'item', 'itemFeito', 'item', 'itemFeito', 'fim')
            $h = $script:AkariStubHistory[0]
            $h.acao | Should -Be 'apps-instalar'
            $h.origem | Should -Be 'apps'
            $h.status | Should -Be 'parcial'
            $h.resumo.ok | Should -Be 1
            $h.itens[1].mensagem | Should -Be 'falhou'
            ($script:AkariStubLog | Where-Object { $_.Message -like 'log.msg.winget.resumo*' }).Level | Should -Be 'AVISO'
        }

        It 'maps Update and Uninstall' {
            Mock Update-AkariApp { [pscustomobject]@{ Id = $App.id; Status = 'ok'; RequerReinicio = $false; Erro = $null } }
            Mock Uninstall-AkariApp { [pscustomobject]@{ Id = $App.id; Status = 'ok'; RequerReinicio = $false; Erro = $null } }
            $u = Invoke-AkariAppBatch -App $script:Apps -Action Update
            $u.Acao | Should -Be 'apps-atualizar'
            $u.Status | Should -Be 'sucesso'
            (Invoke-AkariAppBatch -App $script:Apps -Action Uninstall).Acao | Should -Be 'apps-desinstalar'
        }

        It 'stops between apps when canceled' {
            $script:N = New-Object System.Collections.Generic.Queue[bool]
            foreach ($v in $false, $true) { $script:N.Enqueue($v) }
            Mock Test-AkariAsyncCancel { $script:N.Dequeue() }
            $b = Invoke-AkariAppBatch -App $script:Apps -Action Install -Job $script:Job
            $b.Cancelado | Should -BeTrue
            $b.Status | Should -Be 'cancelado'
            @($b.Itens).Count | Should -Be 1
            @($script:AkariStubLog | Where-Object { $_.Message -eq 'log.msg.cancelado|1|3' }).Count | Should -Be 1
        }

        It 'simulates everything with -WhatIf and writes no history' {
            $b = Invoke-AkariAppBatch -App $script:Apps -Action Install -WhatIf
            $b.Status | Should -Be 'simulado'
            $b.Simulado | Should -Be 3
            $b.HistoricoId | Should -BeNullOrEmpty
            $script:AkariStubHistory.Count | Should -Be 0
        }

        It 'writes no history in DryRun' {
            $script:AkariStubDryRun = $true
            [void](Invoke-AkariAppBatch -App $script:Apps -Action Install)
            $script:AkariStubHistory.Count | Should -Be 0
        }

        It 'writes no history when nothing really ran' {
            $script:Res = @{ 'A.A' = 'pulado'; 'B.B' = 'pulado'; 'C.C' = 'pulado' }
            $b = Invoke-AkariAppBatch -App $script:Apps -Action Install
            $b.Status | Should -Be 'sucesso'
            $b.HistoricoId | Should -BeNullOrEmpty
            $script:AkariStubHistory.Count | Should -Be 0
        }

        It 'keeps going when the history cannot be written' {
            Mock Add-AkariHistoryEntry { throw 'locked' }
            $b = Invoke-AkariAppBatch -App $script:Apps -Action Install
            $b.HistoricoId | Should -BeNullOrEmpty
            $script:AkariStubLog[-1].Level | Should -Be 'AVISO'
        }

        It 'computes the batch status' {
            Get-AkariInternalAppBatchStatus -Ok 1 -Pulado 0 -Erro 0 -Simulado 0 | Should -Be 'sucesso'
            Get-AkariInternalAppBatchStatus -Ok 0 -Pulado 0 -Erro 2 -Simulado 0 | Should -Be 'erro'
            Get-AkariInternalAppBatchStatus -Ok 0 -Pulado 1 -Erro 1 -Simulado 0 | Should -Be 'parcial'
            Get-AkariInternalAppBatchStatus -Ok 0 -Pulado 1 -Erro 0 -Simulado 2 | Should -Be 'simulado'
            Get-AkariInternalAppBatchStatus -Ok 3 -Pulado 0 -Erro 0 -Simulado 0 -Cancelado | Should -Be 'cancelado'
        }
    }

    Context 'Open-AkariAppInstallerStore' {
        It 'opens the Store page and logs failures' {
            Mock Start-Process { }
            Open-AkariAppInstallerStore
            Should -Invoke Start-Process -ParameterFilter { $FilePath -eq 'ms-windows-store://pdp/?ProductId=9NBLGGH4NNS1' }
            Mock Start-Process { throw 'no store' }
            Open-AkariAppInstallerStore
            $script:AkariStubLog[-1].Level | Should -Be 'ERRO'
        }
    }
}
