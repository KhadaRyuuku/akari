#Requires -Version 5.1
# Pester 5 - src/main.ps1 (ARCHITECTURE 3 and errata 22.1/22.2). main.ps1 cannot open
# without src/core, so it is checked through its AST; the quoting helpers are
# extracted and run in isolation. Nothing is launched.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:MainPath = Join-Path $script:RepoRoot 'src\main.ps1'
    $tokens = $null
    $errors = $null
    $script:Ast = [System.Management.Automation.Language.Parser]::ParseFile($script:MainPath, [ref]$tokens, [ref]$errors)
    $script:ParseErrors = $errors
    $script:Text = [System.IO.File]::ReadAllText($script:MainPath, [System.Text.Encoding]::UTF8)

    function Get-TestOffset {
        param([string]$Pattern)
        $m = [regex]::Match($script:Text, $Pattern)
        if (-not $m.Success) { return -1 }
        return $m.Index
    }

    # Load the helper functions of main.ps1 without running the script body
    $helpers = $script:Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)
    foreach ($h in $helpers) { . ([scriptblock]::Create($h.Extent.Text)) }
}

Describe 'src/main.ps1' {
    It 'parses without errors' {
        $script:ParseErrors | Should -BeNullOrEmpty
    }

    It 'has the parameters of section 3' {
        $params = $script:Ast.ParamBlock.Parameters
        ($params | ForEach-Object { $_.Name.VariablePath.UserPath }) -join ',' | Should -Be 'NoElevate,DryRun,Language,DataRoot'
        ($params | Where-Object { $_.Name.VariablePath.UserPath -eq 'NoElevate' }).StaticType | Should -Be ([System.Management.Automation.SwitchParameter])
        $lang = $params | Where-Object { $_.Name.VariablePath.UserPath -eq 'Language' }
        $set = $lang.Attributes | Where-Object { $_.TypeName.Name -eq 'ValidateSet' }
        ($set.PositionalArguments | ForEach-Object { $_.Value }) -join ',' | Should -Be 'pt-BR,en'
    }

    It 'requires PowerShell 5.1' {
        $script:Ast.ScriptRequirements.RequiredPSVersion | Should -Be ([version]'5.1')
    }

    It 'loads the WPF assemblies before any MessageBox (22.2)' {
        $addType = Get-TestOffset '(?m)^Add-Type -AssemblyName PresentationFramework'
        $addType | Should -BeGreaterThan 0
        $firstUse = Get-TestOffset '(?m)^\s+Show-AkariFatalMessage -Text'
        $addType | Should -BeLessThan $firstUse
    }

    It 'follows the order of section 3' {
        $steps = @(
            '(?m)^Add-Type -AssemblyName',
            "PSEdition -ne 'Desktop'",
            'Is64BitProcess',
            'GetApartmentState\(\) -ne',
            '-Verb RunAs',
            'Test-AkariUnsafeFolder -Path \$appRoot',
            "Mutex\(\`$false, 'Global\\AKARI_V5'\)",
            '\$coreModules = @',
            'if \(\$elevationFailed\) \{',
            'Show-AkariAdminRequired',
            '(?m)^    Initialize-AkariPath @pathArguments',
            'Initialize-AkariRuntime -DryRun:\$DryRun -NoElevate:\$NoElevate',
            '(?m)^    Initialize-AkariLog',
            '\$settings = Get-AkariSetting',
            'Initialize-AkariI18n -Language \$uiLanguage\r?\n    Initialize-AkariNativeType',
            'MergedDictionaries.Add\(\$theme\)',
            'Add_DispatcherUnhandledException',
            '(?m)^    \$UI = @\{\}',
            "'ui\\Shell.ps1', 'ui\\dialogs",
            '\(Get-AkariShellState\).Mutex = \$mutex',
            'Initialize-AkariAsync -ModulePath',
            'Initialize-AkariMainWindow',
            'Invoke-AkariStartup',
            '\$app.Run\(\$window\)'
        )
        $last = -1
        foreach ($s in $steps) {
            $at = Get-TestOffset $s
            $at | Should -BeGreaterThan $last -Because "step '$s' must come after the previous one"
            $last = $at
        }
    }

    It 'takes the mutex only after the elevation check and not on the AdminRequired path (22.2)' {
        $script:Text | Should -Match 'if \(-not \$elevationFailed\) \{\s+\$acquired = \$false'
        $script:Text | Should -Match 'AbandonedMutexException'
        $script:Text | Should -Match 'UnauthorizedAccessException'
    }

    It 'initializes only what AdminRequired needs on the elevation-failed path, writing nothing' {
        $if = $script:Ast.Find({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] -and $n.Clauses[0].Item1.Extent.Text -eq '$elevationFailed' }, $true)
        $if | Should -Not -BeNullOrEmpty
        $body = $if.Clauses[0].Item2.Extent.Text
        $body | Should -Match 'NoCreate = \$true'
        $body | Should -Match 'Initialize-AkariI18n'
        foreach ($forbidden in 'Initialize-AkariLog', 'Get-AkariSetting', 'Set-AkariSetting', 'Initialize-AkariNativeType', 'Write-AkariLog', 'Initialize-AkariAsync') {
            $body | Should -Not -Match $forbidden -Because "$forbidden writes to the data folder"
        }
        $body | Should -Match 'exit 1'
        $body | Should -Match 'exit 0'
    }

    It 'guards steps 7-13 with a fatal ASCII message, ReleaseMutex and exit 5' {
        $try = $script:Ast.Find({ param($n) $n -is [System.Management.Automation.Language.TryStatementAst] -and $n.Body.Extent.Text -match 'Initialize-AkariAsync' }, $true)
        $try | Should -Not -BeNullOrEmpty
        $try.Body.Extent.Text | Should -Match '\$coreModules'
        $try.Body.Extent.Text | Should -Match '\$app.Run\(\$window\)'
        $catch = $try.CatchClauses[0].Body.Extent.Text
        $catch | Should -Match 'Show-AkariFatalMessage'
        $catch | Should -Match 'ReleaseMutex'
        $catch | Should -Match 'exit 5'
    }

    It 'refuses an unsafe app folder before loading anything and drops -DataRoot when elevated (22.1)' {
        $script:Text | Should -Match '\$production = \$isAdmin -and -not \$DryRun -and -not \$NoElevate'
        (Get-TestOffset 'exit 6') | Should -BeLessThan (Get-TestOffset '\$coreModules = @')
        $script:Text | Should -Match 'irm https://github.com/KhadaRyuuku/akari/releases/latest/download/bootstrap.ps1 \| iex'
        $script:Text | Should -Match '\$ignoredDataRoot = \$DataRoot\s+\$DataRoot = '''''
        $script:Text | Should -Match "log.msg.dataRootIgnorado"
    }

    It 'dot-sources an explicit list, never a glob (22.1)' {
        $script:Text | Should -Not -Match 'Get-ChildItem'
        $script:Text | Should -Not -Match '\*\.ps1'
        $script:Text | Should -Match "@\('Native', 'Settings', 'Log', 'I18n', 'Manifest', 'Backup', 'Engine', 'Async', 'Net', 'Stats', 'Winget', 'Nvidia', 'Diagnostico', 'Backdrop'\)"
        $script:Text | Should -Match "@\('ui\\Shell.ps1', 'ui\\dialogs\\Dialogs.ps1', 'ui\\Flows.ps1'\)"
        $script:Text | Should -Match "@\('Painel', 'Diagnostico', 'Tweaks', 'Apps', 'Gpu', 'Scripts', 'Backup', 'Log', 'Config'\)"
        $script:Text | Should -Match "if \(\`$module -ne 'Backdrop'\) \{ \`$workerModules.Add"
    }

    It 'runs powershell.exe by absolute path, without extra windows (22.1)' {
        $script:Text | Should -Match "Join-Path \(\[Environment\]::SystemDirectory\) 'WindowsPowerShell\\v1.0\\powershell.exe'"
        $script:Text | Should -Match "Join-Path \(\[Environment\]::GetFolderPath\('Windows'\)\) 'Sysnative\\WindowsPowerShell\\v1.0\\powershell.exe'"
        $script:Text | Should -Not -Match "-FilePath 'powershell"
        $script:Text | Should -Not -Match '-FilePath powershell'
        @([regex]::Matches($script:Text, '-PassThru -Wait -NoNewWindow')).Count | Should -Be 2
        @([regex]::Matches($script:Text, '-Verb RunAs -WindowStyle Hidden')).Count | Should -Be 2
    }

    It 'takes modules only from Windows and Program Files, before any command' {
        $m = Get-TestOffset '(?m)^\$env:PSModulePath = '
        $m | Should -BeGreaterThan 0
        $m | Should -BeLessThan (Get-TestOffset '(?m)^function ')
        $script:Text | Should -Match "Combine\(\`$PSHOME, 'Modules'\)"
    }

    It 'ends the process for good only when it was opened just for the app' {
        # A check stuck in a driver must not hold the process; a console of the user must not close
        $script:Text | Should -Match "(?s)'-File', '-EncodedCommand' \}\)\.Count -gt 0\) \{ \[Environment\]::Exit\(0\) \}\r?\nexit 0\s*$"
    }

    It 'uses only ASCII fixed texts before the i18n' {
        foreach ($m in [regex]::Matches($script:Text, "Show-AkariFatalMessage -Text '([^']*)'")) {
            $m.Groups[1].Value | Should -Match '^[\x20-\x7E]+$'
        }
    }
}

Describe 'Relaunch arguments (22.1)' {
    It 'quotes <Value>' -ForEach @(
        @{ Value = 'C:\Program Files\Akari\main.ps1'; Expected = '"C:\Program Files\Akari\main.ps1"' }
        @{ Value = 'a"b'; Expected = '"a\"b"' }
        @{ Value = 'C:\pasta\'; Expected = '"C:\pasta\\"' }
        @{ Value = 'x\"y'; Expected = '"x\\\"y"' }
        @{ Value = ''; Expected = '""' }
    ) {
        ConvertTo-AkariQuotedArgument -Value $Value | Should -BeExactly $Expected
    }

    It 'repeats the original parameters, every argument quoted' {
        $line = Get-AkariLaunchArgument -ScriptPath 'C:\A B\main.ps1' -Bound @{ NoElevate = [switch]$true; DryRun = [switch]$false; Language = 'en'; DataRoot = 'C:\dados "x"' }
        $line | Should -BeExactly '"-NoProfile" "-ExecutionPolicy" "Bypass" "-STA" "-File" "C:\A B\main.ps1" "-NoElevate" "-Language" "en" "-DataRoot" "C:\dados \"x\""'
    }

    It 'survives the Windows command line parser' {
        $values = @('C:\A B\main.ps1', 'with "quotes"', 'trail\', 'plain')
        $line = ($values | ForEach-Object { ConvertTo-AkariQuotedArgument -Value $_ }) -join ' '
        if (-not ('AkariShellTest.ArgvParser' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace AkariShellTest {
    public static class ArgvParser {
        [DllImport("shell32.dll", SetLastError = true)]
        static extern IntPtr CommandLineToArgvW([MarshalAs(UnmanagedType.LPWStr)] string cmd, out int count);
        [DllImport("kernel32.dll")]
        static extern IntPtr LocalFree(IntPtr mem);
        public static string[] Split(string line) {
            int n; IntPtr p = CommandLineToArgvW("x.exe " + line, out n);
            var r = new string[n - 1];
            for (int i = 1; i < n; i++) { r[i - 1] = Marshal.PtrToStringUni(Marshal.ReadIntPtr(p, i * IntPtr.Size)); }
            LocalFree(p); return r;
        }
    }
}
'@
        }
        [AkariShellTest.ArgvParser]::Split($line) | Should -Be $values
    }
}

Describe 'Test-AkariUnsafeFolder (22.1)' {
    BeforeAll {
        function Get-TestAcl {
            param([string]$Sid, [System.Security.AccessControl.FileSystemRights]$Rights, [string]$Type = 'Allow')
            $acl = [System.Security.AccessControl.DirectorySecurity]::new()
            $acl.SetAccessRuleProtection($true, $false)
            $admins = [System.Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
            $acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new($admins, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
            if ($Sid) {
                $acl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new([System.Security.Principal.SecurityIdentifier]::new($Sid), $Rights, 'ContainerInherit,ObjectInherit', 'None', $Type))
            }
            return $acl
        }
    }

    It '<Case> -> <Expected>' -ForEach @(
        @{ Case = 'Users Modify'; Sid = 'S-1-5-32-545'; Rights = 'Modify'; Type = 'Allow'; Expected = $true }
        @{ Case = 'Authenticated Users Write'; Sid = 'S-1-5-11'; Rights = 'Write'; Type = 'Allow'; Expected = $true }
        @{ Case = 'Everyone FullControl'; Sid = 'S-1-1-0'; Rights = 'FullControl'; Type = 'Allow'; Expected = $true }
        @{ Case = 'Users AppendData only'; Sid = 'S-1-5-32-545'; Rights = 'AppendData'; Type = 'Allow'; Expected = $true }
        @{ Case = 'Users ReadAndExecute'; Sid = 'S-1-5-32-545'; Rights = 'ReadAndExecute'; Type = 'Allow'; Expected = $false }
        @{ Case = 'Users Write denied'; Sid = 'S-1-5-32-545'; Rights = 'Write'; Type = 'Deny'; Expected = $false }
        @{ Case = 'only Administrators'; Sid = ''; Rights = 'Read'; Type = 'Allow'; Expected = $false }
    ) {
        Test-AkariUnsafeFolder -Path 'C:\nao-usado' -Acl (Get-TestAcl -Sid $Sid -Rights $Rights -Type $Type) | Should -Be $Expected
    }
}
