#Requires -Version 5.1
# Pester 5 - XAML contract (docs/ARCHITECTURE.md, "XAML e nomes"):
#   - Theme.xaml + the string dictionary load into Application.Current.Resources;
#   - every src/ui/**/*.xaml parses with XamlReader.Parse;
#   - no x:Class, x:Code, EventSetter or event attributes;
#   - global x:Name values are unique and use the prefix of their file;
#   - every $UI.<Name> / $UI['<Name>'] used in src/**/*.ps1 exists in some XAML;
#   - every {StaticResource k} / {DynamicResource k} key exists in the theme,
#     in the i18n strings or in the file itself;
#   - the glass brushes are only referenced with DynamicResource.

BeforeDiscovery {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $uiRoot = Join-Path $script:RepoRoot 'src\ui'
    $pages = @('Painel', 'Diagnostico', 'Tweaks', 'Apps', 'Gpu', 'Scripts', 'Backup', 'Log', 'Config')

    $script:ViewCases = @()
    if (Test-Path -LiteralPath $uiRoot) {
        $script:ViewCases = @(Get-ChildItem -LiteralPath $uiRoot -Recurse -File -Filter '*.xaml' |
            Where-Object { -not ($_.Name -eq 'Theme.xaml' -and $_.DirectoryName -eq $uiRoot) } |
            ForEach-Object {
                $rel = $_.FullName.Substring($script:RepoRoot.Length).TrimStart('\')
                $base = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
                $folder = Split-Path -Leaf $_.DirectoryName
                $prefix = ''
                if ($_.DirectoryName -eq $uiRoot -and $base -eq 'MainWindow') { $prefix = 'Main' }
                elseif ($folder -eq 'pages' -and $pages -contains $base) { $prefix = $base }
                elseif ($folder -eq 'dialogs') { $prefix = 'Dlg' + $base }
                @{ Rel = $rel; Full = $_.FullName; Prefix = $prefix }
            })
    }
}

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:XamlNs = 'http://schemas.microsoft.com/winfx/2006/xaml'
    $script:PageNames = @('Painel', 'Diagnostico', 'Tweaks', 'Apps', 'Gpu', 'Scripts', 'Backup', 'Log', 'Config')
    $script:EventNames = @(
        'Click', 'Checked', 'Unchecked', 'Indeterminate', 'Loaded', 'Unloaded', 'Initialized',
        'SelectionChanged', 'TextChanged', 'ValueChanged', 'SizeChanged', 'LayoutUpdated',
        'KeyDown', 'KeyUp', 'GotFocus', 'LostFocus', 'GotKeyboardFocus', 'LostKeyboardFocus',
        'MouseDown', 'MouseUp', 'MouseEnter', 'MouseLeave', 'MouseMove', 'MouseWheel',
        'MouseLeftButtonDown', 'MouseLeftButtonUp', 'MouseRightButtonDown', 'MouseRightButtonUp',
        'MouseDoubleClick', 'TouchDown', 'TouchUp', 'DragEnter', 'DragLeave', 'DragOver', 'Drop',
        'Scroll', 'ScrollChanged', 'Expanded', 'Collapsed', 'Opened', 'Closed', 'Closing',
        'ContentRendered', 'Activated', 'Deactivated', 'StateChanged', 'LocationChanged',
        'SourceInitialized', 'DropDownOpened', 'DropDownClosed', 'Selected', 'Unselected', 'Tick',
        'Completed', 'RequestNavigate', 'Navigated', 'DataContextChanged', 'IsVisibleChanged',
        'IsEnabledChanged', 'TargetUpdated', 'SourceUpdated', 'ContextMenuOpening',
        'ContextMenuClosing', 'ToolTipOpening', 'ToolTipClosing', 'PasswordChanged',
        'DragStarted', 'DragDelta', 'DragCompleted'
    )
    # Hashtable members that may legitimately follow $UI. in PowerShell code
    $script:UiTableMembers = @('Keys', 'Values', 'Count', 'ContainsKey', 'Contains', 'Add', 'Remove', 'Clear', 'GetEnumerator', 'Item')

    function Read-TestUtf8 {
        param([Parameter(Mandatory)][string]$Path)
        return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    }

    function Get-TestRel {
        param([Parameter(Mandatory)][string]$Path)
        return $Path.Substring($script:RepoRoot.Length).TrimStart('\')
    }

    function Read-TestI18n {
        # pt-BR.json merged with pt-BR.manifest.json (when it exists)
        param([Parameter(Mandatory)][string]$Language)
        $map = @{}
        foreach ($name in @("$Language.json", "$Language.manifest.json")) {
            $p = Join-Path $script:RepoRoot ('i18n\' + $name)
            if (-not (Test-Path -LiteralPath $p)) { continue }
            $obj = ConvertFrom-Json -InputObject (Read-TestUtf8 -Path $p)
            foreach ($prop in $obj.PSObject.Properties) { $map[$prop.Name] = [string]$prop.Value }
        }
        return $map
    }

    function Get-XamlGlobalName {
        # x:Name / Name of elements that are NOT inside a template, a style or a
        # resource section: those are the names Import-AkariXaml puts in $UI.
        param([Parameter(Mandatory)][xml]$Xml)
        $names = New-Object System.Collections.Generic.List[string]
        $stack = New-Object System.Collections.Stack
        $stack.Push(@($Xml.DocumentElement, $false))
        while ($stack.Count -gt 0) {
            $pair = $stack.Pop()
            $node = $pair[0]
            $ln = $node.LocalName
            $scoped = [bool]$pair[1] -or $ln -like '*Template' -or $ln -eq 'Style' -or
                      $ln -eq 'ResourceDictionary' -or $ln -like '*.Resources'
            if (-not $scoped) {
                $n = $node.GetAttribute('Name', $script:XamlNs)
                if (-not $n) { $n = $node.GetAttribute('Name') }
                if ($n) { $names.Add($n) }
            }
            foreach ($child in $node.ChildNodes) {
                if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element) { $stack.Push(@($child, $scoped)) }
            }
        }
        $names
    }

    function Get-XamlKey {
        param([Parameter(Mandatory)][xml]$Xml)
        $keys = New-Object System.Collections.Generic.List[string]
        foreach ($node in $Xml.SelectNodes('//*')) {
            $k = $node.GetAttribute('Key', $script:XamlNs)
            if ($k) { $keys.Add($k) }
        }
        $keys
    }

    function Get-XamlResourceReference {
        # String keys used with StaticResource / DynamicResource (markup or element syntax)
        param([Parameter(Mandatory)][string]$Text, [Parameter(Mandatory)][xml]$Xml)
        $refs = New-Object System.Collections.Generic.List[string]
        foreach ($m in [regex]::Matches($Text, '\{(?:StaticResource|DynamicResource)\s+(?:ResourceKey=)?([^}\s,]+)\s*\}')) {
            $k = $m.Groups[1].Value
            if (-not $k.StartsWith('{')) { $refs.Add($k) }
        }
        foreach ($node in $Xml.SelectNodes('//*')) {
            if ($node.LocalName -eq 'StaticResource' -or $node.LocalName -eq 'DynamicResource') {
                $k = $node.GetAttribute('ResourceKey')
                if ($k -and -not $k.StartsWith('{')) { $refs.Add($k) }
            }
        }
        $refs
    }

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
    if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA) {
        throw 'The WPF tests need an STA thread. Run them with powershell.exe (STA by default) through build\Invoke-AkariTests.ps1.'
    }

    $script:ThemePath = Join-Path $script:RepoRoot 'src\ui\Theme.xaml'
    $script:ThemeText = Read-TestUtf8 -Path $script:ThemePath
    $script:ThemeXml = [xml]$script:ThemeText
    $script:ThemeKeys = New-Object 'System.Collections.Generic.HashSet[string]' -ArgumentList @(, [string[]]@(Get-XamlKey -Xml $script:ThemeXml))
    $script:Strings = Read-TestI18n -Language 'pt-BR'

    # Same setup main.ps1 does (docs/ARCHITECTURE.md, "Carga"): one Application per
    # process, theme + strings merged into Application.Current.Resources.
    $script:App = [System.Windows.Application]::Current
    if ($null -eq $script:App) {
        $script:App = [System.Windows.Application]::new()
        $script:App.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown
    }
    if (-not $script:App.Resources.Contains('Akari.TestHost')) {
        $theme = [System.Windows.Markup.XamlReader]::Parse($script:ThemeText)
        $dict = [System.Windows.ResourceDictionary]::new()
        foreach ($k in $script:Strings.Keys) { $dict.Add($k, [string]$script:Strings[$k]) }
        $script:App.Resources.MergedDictionaries.Add($theme)
        $script:App.Resources.MergedDictionaries.Add($dict)
        $script:App.Resources.Add('Akari.TestHost', [string]'pt-BR')
    }
}

Describe 'Theme.xaml' {
    It 'parses into a ResourceDictionary' {
        $parsed = [System.Windows.Markup.XamlReader]::Parse($script:ThemeText)
        $parsed | Should -BeOfType ([System.Windows.ResourceDictionary])
    }

    It 'defines the glass brushes swapped at runtime' {
        foreach ($k in 'B.Glass', 'B.GlassHover', 'B.GlassCard', 'B.WindowFallback') {
            $script:ThemeKeys.Contains($k) | Should -BeTrue -Because "$k is replaced by Set-AkariGlassIntensity"
        }
    }

    It 'resolves every StaticResource/DynamicResource it uses' {
        $missing = @(Get-XamlResourceReference -Text $script:ThemeText -Xml $script:ThemeXml |
            Where-Object { -not $script:ThemeKeys.Contains($_) } | Sort-Object -Unique)
        $missing | Should -BeNullOrEmpty
    }

    It 'updates a Glass card when B.GlassCard is replaced in Application.Resources' {
        # Resource changes reach elements that live in a tree (the real cards are in the window)
        $window = [System.Windows.Window]::new()
        $border = [System.Windows.Controls.Border]::new()
        $border.Style = $script:App.Resources['Glass']
        $window.Content = $border
        $border.Background | Should -BeOfType ([System.Windows.Media.LinearGradientBrush])
        $solid = [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.Color]::FromArgb(255, 23, 23, 26))
        try {
            $script:App.Resources['B.GlassCard'] = $solid
            [object]::ReferenceEquals($border.Background, $solid) | Should -BeTrue
        } finally {
            $script:App.Resources.Remove('B.GlassCard')
        }
        $border.Background | Should -BeOfType ([System.Windows.Media.LinearGradientBrush])
    }
}

Describe 'i18n string dictionary' {
    It 'loads every pt-BR string into Application.Resources' {
        $script:Strings.Count | Should -BeGreaterThan 0
        $script:App.Resources['nav.inicio'] | Should -Be $script:Strings['nav.inicio']
    }
}

Describe 'XAML views' {
    It '<Rel> parses with XamlReader and the theme' -ForEach $script:ViewCases {
        $text = Read-TestUtf8 -Path $Full
        { [System.Windows.Markup.XamlReader]::Parse($text) | Out-Null } | Should -Not -Throw
    }

    It '<Rel> has no x:Class, x:Code, EventSetter or event attributes' -ForEach $script:ViewCases {
        $xml = [xml](Read-TestUtf8 -Path $Full)
        $problems = New-Object System.Collections.Generic.List[string]
        foreach ($node in $xml.SelectNodes('//*')) {
            if ($node.LocalName -eq 'Code' -and $node.NamespaceURI -eq $script:XamlNs) { $problems.Add('x:Code element') }
            if ($node.LocalName -eq 'EventSetter') { $problems.Add('EventSetter element') }
            foreach ($attr in $node.Attributes) {
                if ($attr.LocalName -eq 'Class' -and $attr.NamespaceURI -eq $script:XamlNs) { $problems.Add('x:Class') ; continue }
                if ($attr.Prefix -eq 'xmlns' -or $attr.Name -eq 'xmlns') { continue }
                $last = ($attr.LocalName -split '\.')[-1]
                if ($script:EventNames -contains $last -or $last -cmatch '^Preview[A-Z]') {
                    $problems.Add(('event attribute {0}="{1}" on <{2}>' -f $attr.Name, $attr.Value, $node.Name))
                }
            }
        }
        $problems | Should -BeNullOrEmpty
    }

    It '<Rel> names use the prefix <Prefix>_' -ForEach $script:ViewCases {
        $names = @(Get-XamlGlobalName -Xml ([xml](Read-TestUtf8 -Path $Full)))
        if (-not $Prefix) {
            $names | Should -BeNullOrEmpty -Because 'only MainWindow.xaml, pages/<Pagina>.xaml and dialogs/*.xaml may declare global names'
        } else {
            $bad = @($names | Where-Object { $_ -cnotmatch ('^{0}_[A-Za-z0-9]+$' -f [regex]::Escape($Prefix)) })
            $bad | Should -BeNullOrEmpty
        }
    }

    It '<Rel> only uses resource keys that exist' -ForEach $script:ViewCases {
        $text = Read-TestUtf8 -Path $Full
        $xml = [xml]$text
        $local = @(Get-XamlKey -Xml $xml)
        $missing = @(Get-XamlResourceReference -Text $text -Xml $xml | Where-Object {
                -not $script:ThemeKeys.Contains($_) -and -not $script:Strings.ContainsKey($_) -and $local -notcontains $_
            } | Sort-Object -Unique)
        $missing | Should -BeNullOrEmpty
    }

    It '<Rel> is a page with a known name' -ForEach @($script:ViewCases | Where-Object { $_.Rel -like 'src\ui\pages\*' }) {
        $script:PageNames -contains [System.IO.Path]::GetFileNameWithoutExtension($Full) | Should -BeTrue
    }
}

Describe 'Named elements across files' {
    BeforeAll {
        $script:AllXaml = @(Get-ChildItem -LiteralPath (Join-Path $script:RepoRoot 'src\ui') -Recurse -File -Filter '*.xaml')
    }

    It 'global x:Name values are unique across every XAML file' {
        $seen = @{}
        $dupes = New-Object System.Collections.Generic.List[string]
        foreach ($f in $script:AllXaml) {
            foreach ($n in (Get-XamlGlobalName -Xml ([xml](Read-TestUtf8 -Path $f.FullName)))) {
                if ($seen.ContainsKey($n)) { $dupes.Add(('{0} in {1} and {2}' -f $n, $seen[$n], (Get-TestRel -Path $f.FullName))) }
                else { $seen[$n] = Get-TestRel -Path $f.FullName }
            }
        }
        $dupes | Should -BeNullOrEmpty
    }

    It 'no glass brush is referenced with StaticResource' {
        $bad = New-Object System.Collections.Generic.List[string]
        foreach ($f in $script:AllXaml) {
            $text = Read-TestUtf8 -Path $f.FullName
            foreach ($m in [regex]::Matches($text, '\{StaticResource\s+(B\.Glass(Card|Hover)?)\s*\}')) {
                $bad.Add(('{0}: {1}' -f (Get-TestRel -Path $f.FullName), $m.Groups[1].Value))
            }
        }
        $bad | Should -BeNullOrEmpty -Because 'Set-AkariGlassIntensity swaps these brushes at runtime (DynamicResource only)'
    }

    It 'every $UI reference in src/**/*.ps1 exists in some XAML' {
        $names = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        foreach ($f in $script:AllXaml) {
            foreach ($n in (Get-XamlGlobalName -Xml ([xml](Read-TestUtf8 -Path $f.FullName)))) { [void]$names.Add($n) }
        }
        $missing = New-Object System.Collections.Generic.List[string]
        $srcRoot = Join-Path $script:RepoRoot 'src'
        $scripts = @(Get-ChildItem -LiteralPath $srcRoot -Recurse -File -Filter '*.ps1' -ErrorAction SilentlyContinue)
        foreach ($s in $scripts) {
            $text = Read-TestUtf8 -Path $s.FullName
            $refs = @()
            $refs += @([regex]::Matches($text, '(?i:\$(?:script:)?UI)\.([A-Za-z_][A-Za-z0-9_]*)') | ForEach-Object { $_.Groups[1].Value })
            $refs += @([regex]::Matches($text, '(?i:\$(?:script:)?UI)\[\s*[''"]([^''"$]+)[''"]\s*\]') | ForEach-Object { $_.Groups[1].Value })
            foreach ($r in ($refs | Sort-Object -Unique)) {
                if ($script:UiTableMembers -contains $r) { continue }
                if (-not $names.Contains($r)) { $missing.Add(('{0}: {1}' -f (Get-TestRel -Path $s.FullName), $r)) }
            }
        }
        $missing | Should -BeNullOrEmpty
    }
}
