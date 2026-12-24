#Requires -Version 5.1
# Pester 5 - src/ui/pages/Config.xaml + Config.ps1 (ARCHITECTURE 5, 15, 18, 22.4, 22.6).
# The core is faked (_ShellStubs + Mocks): settings live in memory, the update check, the
# updater, the backdrop, links and folders are Mocked. Nothing touches the network, the
# registry or the real settings.json, and no window, browser or Explorer is opened.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    . (Join-Path $script:RepoRoot 'tests\ui\_ShellStubs.ps1')
    $null = Initialize-AkariShellTestHost
    $UI = @{}
    $null = $UI.Count
    . (Join-Path $script:RepoRoot 'src\ui\Shell.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\dialogs\Dialogs.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\Flows.ps1')
    . (Join-Path $script:RepoRoot 'src\ui\pages\Config.ps1')

    # Stubs of the core functions this page calls that _ShellStubs does not have
    $script:TestLanguage = 'pt-BR'
    function Get-AkariLanguage {
        [CmdletBinding()]
        param([switch]$ListAvailable)
        if ($ListAvailable) {
            return @([pscustomobject]@{ Codigo = 'pt-BR'; Nome = 'Portugues (Brasil)' }, [pscustomobject]@{ Codigo = 'en'; Nome = 'English' })
        }
        return $script:TestLanguage
    }
    function Restart-AkariUi { [CmdletBinding(SupportsShouldProcess)] param([Parameter(Mandatory)][ValidateSet('pt-BR', 'en')][string]$Language) $null = $PSCmdlet.ShouldProcess($Language) }
    function Start-AkariUpdate { [CmdletBinding(SupportsShouldProcess)] param() $null = $PSCmdlet.ShouldProcess('update'); return [pscustomobject]@{ Ok = $false; FecharApp = $false; Erro = 'stub'; Simulado = $false } }

    function Initialize-TestConfigSetting {
        $script:StubSettings.idioma = 'pt-BR'
        $script:StubSettings.vidro = 60
        $script:StubSettings.pontoRestauracao = $true
        $script:StubSettings.backupRegistro = $true
        $script:StubSettings.confirmarRiscoAlto = $true
        $script:StubSettings.checarAtualizacoes = $true
        $script:TestLanguage = 'pt-BR'
    }
    function Get-TestAppInfo {
        [pscustomobject]@{ Versao = '5.0.0'; Canal = 'estavel'; DiscordUrl = 'https://discord.gg/swhW4H7npy'; GitHubUrl = 'https://github.com/KhadaRyuuku' }
    }
    function Invoke-TestClick {
        param([System.Windows.UIElement]$Element)
        $Element.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, $Element))
    }
    $script:ConfigXaml = Join-Path $script:RepoRoot 'src\ui\pages\Config.xaml'
    $script:ConfigPs1 = Join-Path $script:RepoRoot 'src\ui\pages\Config.ps1'
}

Describe 'Config.xaml' {
    BeforeAll {
        $script:XamlText = [System.IO.File]::ReadAllText($script:ConfigXaml, [System.Text.Encoding]::UTF8)
        $script:Strings = @{}
        foreach ($lang in @('pt-BR', 'en')) {
            $json = ConvertFrom-Json ([System.IO.File]::ReadAllText((Join-Path $script:RepoRoot ('i18n\{0}.json' -f $lang)), [System.Text.Encoding]::UTF8))
            $script:Strings[$lang] = @($json.PSObject.Properties | ForEach-Object { $_.Name })
        }
    }

    It 'loads with the theme and the strings as a UserControl' {
        $root = [System.Windows.Markup.XamlReader]::Parse($script:XamlText)
        $root | Should -BeOfType ([System.Windows.Controls.UserControl])
    }

    It 'every global name uses the Config_ prefix and templates have no names' {
        $names = Get-AkariXamlGlobalName -Xml ([xml]$script:XamlText)
        $names.Count | Should -BeGreaterThan 15
        @($names | Where-Object { $_ -notmatch '^Config_[A-Za-z0-9]+$' }) | Should -BeNullOrEmpty
        @(([xml]$script:XamlText).SelectNodes('//*[local-name()="DataTemplate"]//@*[local-name()="Name"]')).Count | Should -Be 0
    }

    It 'has no x:Class nor event attributes' {
        $script:XamlText | Should -Not -Match 'x:Class'
        $script:XamlText | Should -Not -Match '\s(Click|Checked|Unchecked|Loaded|ValueChanged|SelectionChanged|MouseDown)='
    }

    It 'every DynamicResource exists (brushes in the theme, texts in pt-BR and en)' {
        $app = [System.Windows.Application]::Current
        $keys = @([regex]::Matches($script:XamlText, '\{DynamicResource ([^}\s]+)\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $keys.Count | Should -BeGreaterThan 25
        foreach ($k in $keys) {
            if ($k -like 'B.*') { $app.Resources.Contains($k) -or $null -ne $app.TryFindResource($k) | Should -BeTrue -Because $k; continue }
            $script:Strings['pt-BR'] | Should -Contain $k
            $script:Strings['en'] | Should -Contain $k
        }
    }

    It 'uses the glass brushes only as DynamicResource and has no footer (22.6)' {
        $script:XamlText | Should -Not -Match '\{StaticResource B\.Glass'
        $script:XamlText | Should -Not -Match 'B\.Footer'
        $script:XamlText | Should -Not -Match 'Config_Rodape'
    }

    It 'keeps only the dark theme: Claro is disabled with the "em breve" tooltip (Q6)' {
        $root = [System.Windows.Markup.XamlReader]::Parse($script:XamlText)
        $claro = $root.FindName('Config_TemaClaro')
        $claro.IsEnabled | Should -BeFalse
        [System.Windows.Controls.ToolTipService]::GetShowOnDisabled($claro) | Should -BeTrue
        $root.FindName('Config_TemaEscuro').IsChecked | Should -BeTrue
        $script:XamlText | Should -Match 'ToolTip="\{DynamicResource config\.tema\.claro\.dica\}"'
    }

    It 'uses the Windows 10 folder glyph (ED25)' {
        $script:XamlText | Should -Match '&#xED25;'
        $script:XamlText | Should -Not -Match '&#xE838;|&#xE8B7;'
    }

    It 'every literal Get-AkariText key of Config.ps1 exists in pt-BR and en' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:ConfigPs1, [ref]$null, [ref]$null)
        $calls = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Get-AkariText' }, $true)
        $keys = New-Object System.Collections.Generic.List[string]
        foreach ($c in $calls) {
            $e = $c.CommandElements
            for ($i = 1; $i -lt $e.Count - 1; $i++) {
                if ($e[$i] -is [System.Management.Automation.Language.CommandParameterAst] -and $e[$i].ParameterName -eq 'Key' -and $e[$i + 1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $keys.Add($e[$i + 1].Value) }
            }
        }
        $keys.Count | Should -BeGreaterThan 15
        foreach ($k in ($keys | Sort-Object -Unique)) {
            foreach ($lang in @('pt-BR', 'en')) { $script:Strings[$lang] | Should -Contain $k -Because "$k ($lang)" }
        }
    }

    It 'uses only ASCII in the controller' {
        $text = [System.IO.File]::ReadAllText($script:ConfigPs1, [System.Text.Encoding]::UTF8)
        ($text.ToCharArray() | Where-Object { [int]$_ -gt 127 -and [int]$_ -ne 0xFEFF }) | Should -BeNullOrEmpty
    }

    It 'changes nothing outside settings: no deletes, downloads, processes or registry, update only in Complete-AkariConfigUpdateRun' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:ConfigPs1, [ref]$null, [ref]$null)
        $commands = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)
        $forbidden = @('Remove-Item', 'Clear-Content', 'Start-Process', 'Invoke-WebRequest', 'Invoke-RestMethod', 'Invoke-AkariDownload',
            'Install-AkariProfileInspector', 'Set-ItemProperty', 'New-ItemProperty', 'Invoke-Expression', 'Save-AkariSetting', 'Write-AkariJson')
        @($commands | Where-Object { $forbidden -contains $_.GetCommandName() }) | Should -BeNullOrEmpty
        $update = @($commands | Where-Object { $_.GetCommandName() -eq 'Start-AkariUpdate' })
        $update.Count | Should -Be 1
        $fn = $update[0].Parent
        while ($null -ne $fn -and $fn -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) { $fn = $fn.Parent }
        $fn.Name | Should -Be 'Complete-AkariConfigUpdateRun'
    }
}

Describe 'Config.ps1 helpers' {
    Context 'ConvertTo-AkariConfigUpdateState' {
        It 'is naoVerificado without a result' {
            (ConvertTo-AkariConfigUpdateState -Result $null).Estado | Should -Be 'naoVerificado'
        }
        It 'is erro when the check failed' {
            (ConvertTo-AkariConfigUpdateState -Result ([pscustomobject]@{ Disponivel = $false; Nova = $null; Erro = 'timeout' })).Estado | Should -Be 'erro'
        }
        It 'is nova with the version when an update exists' {
            $s = ConvertTo-AkariConfigUpdateState -Result ([pscustomobject]@{ Disponivel = $true; Atual = '5.0.0'; Nova = '5.1.0'; Erro = $null })
            $s.Estado | Should -Be 'nova'
            $s.Nova | Should -Be '5.1.0'
        }
        It 'is atual otherwise' {
            (ConvertTo-AkariConfigUpdateState -Result ([pscustomobject]@{ Disponivel = $false; Atual = '5.0.0'; Nova = '5.0.0'; Erro = $null })).Estado | Should -Be 'atual'
        }
    }

    Context 'Get-AkariConfigVersionText' {
        It 'maps each state to config.versao.*' {
            Get-AkariConfigVersionText -Estado 'naoVerificado' | Should -Be 'config.versao.naoVerificado'
            Get-AkariConfigVersionText -Estado 'verificando' | Should -Be 'config.versao.verificando'
            Get-AkariConfigVersionText -Estado 'atual' | Should -Be 'config.versao.atual'
            Get-AkariConfigVersionText -Estado 'erro' | Should -Be 'config.versao.erro'
            Get-AkariConfigVersionText -Estado 'nova' -Nova '5.1.0' | Should -Be 'config.versao.nova|5.1.0'
        }
    }

    Context 'Profile Inspector' {
        It 'reads the pinned version from the tool.json object' {
            $i = ConvertTo-AkariConfigInspectorInfo -Inspector ([pscustomobject]@{ Disponivel = $false; Versao = $null; Fixado = [pscustomobject]@{ versao = '3.0.2.3' } })
            $i.Disponivel | Should -BeFalse
            $i.Fixado | Should -Be '3.0.2.3'
            $i.Versao | Should -Be ''
            ConvertTo-AkariConfigInspectorInfo -Inspector $null | Should -BeNullOrEmpty
        }
        It 'formats downloaded, not downloaded, unknown and checking' {
            Format-AkariConfigInspectorText -Inspector ([pscustomobject]@{ Disponivel = $true; Versao = '2.4.0'; Fixado = '3.0.2.3' }) | Should -Be 'config.dados.inspector.baixado|2.4.0'
            Format-AkariConfigInspectorText -Inspector ([pscustomobject]@{ Disponivel = $true; Versao = ''; Fixado = '' }) | Should -Be 'config.dados.inspector.baixadoSemVersao'
            Format-AkariConfigInspectorText -Inspector ([pscustomobject]@{ Disponivel = $false; Versao = ''; Fixado = '3.0.2.3' }) | Should -Be 'config.dados.inspector.naoBaixado|3.0.2.3'
            Format-AkariConfigInspectorText -Inspector ([pscustomobject]@{ Disponivel = $false; Versao = ''; Fixado = '' }) | Should -Be 'config.dados.inspector.ausente'
            Format-AkariConfigInspectorText -Inspector $null | Should -Be 'config.dados.inspector.verificando'
        }
    }

    It 'Format-AkariConfigUrlText drops the scheme and the trailing slash' {
        Format-AkariConfigUrlText -Url 'https://github.com/KhadaRyuuku/' | Should -Be 'github.com/KhadaRyuuku'
        Format-AkariConfigUrlText -Url '' | Should -Be ''
    }

    It 'Get-AkariConfigLanguageRow lists only the supported languages' {
        $rows = Get-AkariConfigLanguageRow
        @($rows | ForEach-Object { $_['Codigo'] }) | Should -Be @('pt-BR', 'en')
        $rows[1]['Nome'] | Should -Be 'English'
    }
}

Describe 'Config.ps1 page' {
    BeforeEach {
        Reset-AkariShellTestState
        Initialize-TestConfigSetting
        $script:AkariConfig = $null
        Mock Get-AkariAppInfo { Get-TestAppInfo }
        Mock Invoke-AkariUiLater { & $ScriptBlock }
        Mock Show-AkariToast {}
        Mock Open-AkariUrl {}
        Mock Open-AkariPath {}
        $script:Root = Initialize-AkariConfigPage
        Enter-AkariConfigPage
    }

    AfterEach {
        # no timer of this page may tick later in other test files (they pump the dispatcher)
        Suspend-AkariConfigTimer
    }

    It 'returns the page root and fills every control from settings.json' {
        $script:Root | Should -BeOfType ([System.Windows.Controls.UserControl])
        $UI.Config_Vidro.Value | Should -Be 60
        $UI.Config_VidroValor.Text | Should -Be 'config.vidro.valor|60'
        $UI.Config_Ponto.IsChecked | Should -BeTrue
        $UI.Config_Backup.IsChecked | Should -BeTrue
        $UI.Config_RiscoAlto.IsChecked | Should -BeTrue
        $UI.Config_ChecarAtualizacoes.IsChecked | Should -BeTrue
        $UI.Config_Idioma.SelectedItem['Codigo'] | Should -Be 'pt-BR'
        $UI.Config_VersaoRotulo.Text | Should -Be 'config.versao.rotulo|5.0.0'
        $UI.Config_VersaoTexto.Text | Should -Be 'config.versao.naoVerificado'
        $UI.Config_GitHubTexto.Text | Should -Be 'github.com/KhadaRyuuku'
        $UI.Config_Discord.ToolTip | Should -Be 'https://discord.gg/swhW4H7npy'
        $UI.Config_PastaTexto.Text | Should -Be (Get-AkariPath -Name DataRoot)
        $UI.Config_TemaEscuro.IsChecked | Should -BeTrue
        $UI.Config_TemaClaro.IsEnabled | Should -BeFalse
    }

    It 'shows settings that are off' {
        $script:StubSettings.backupRegistro = $false
        $script:StubSettings.checarAtualizacoes = $false
        $script:StubSettings.vidro = 0
        Sync-AkariConfigPage
        $UI.Config_Backup.IsChecked | Should -BeFalse
        $UI.Config_ChecarAtualizacoes.IsChecked | Should -BeFalse
        $UI.Config_Vidro.Value | Should -Be 0
        $UI.Config_VidroValor.Text | Should -Be 'config.vidro.valor|0'
    }

    Context 'toggles' {
        It 'each toggle writes its own setting once, off and on again' {
            Mock Set-AkariSetting {}
            $map = [ordered]@{ Config_Ponto = 'pontoRestauracao'; Config_Backup = 'backupRegistro'; Config_RiscoAlto = 'confirmarRiscoAlto'; Config_ChecarAtualizacoes = 'checarAtualizacoes' }
            foreach ($n in $map.Keys) {
                $setting = $map[$n]
                $UI[$n].IsChecked = $false
                Should -Invoke Set-AkariSetting -Times 1 -Exactly -ParameterFilter { $Name -eq $setting -and $Value -eq $false }
                $UI[$n].IsChecked = $true
                Should -Invoke Set-AkariSetting -Times 1 -Exactly -ParameterFilter { $Name -eq $setting -and $Value -eq $true }
            }
            Should -Invoke Set-AkariSetting -Times 8 -Exactly
        }

        It 'UI Automation Toggle() (Narrator, no Click) saves the setting exactly once' {
            Mock Set-AkariSetting {}
            foreach ($n in @('Config_Ponto', 'Config_Backup', 'Config_RiscoAlto', 'Config_ChecarAtualizacoes')) {
                $peer = [System.Windows.Automation.Peers.CheckBoxAutomationPeer]::new($UI[$n])
                $provider = $peer.GetPattern([System.Windows.Automation.Peers.PatternInterface]::Toggle)
                [System.Windows.Automation.Provider.IToggleProvider].GetMethod('Toggle').Invoke($provider, @())
                $UI[$n].IsChecked | Should -BeFalse
            }
            Should -Invoke Set-AkariSetting -Times 4 -Exactly
            Should -Invoke Set-AkariSetting -Times 1 -Exactly -ParameterFilter { $Name -eq 'pontoRestauracao' -and $Value -eq $false }
            Should -Invoke Set-AkariSetting -Times 1 -Exactly -ParameterFilter { $Name -eq 'checarAtualizacoes' -and $Value -eq $false }
            $script:StubSettings.backupRegistro = $true
            Sync-AkariConfigPage
            $UI.Config_Backup.IsChecked | Should -BeTrue
            Should -Invoke Set-AkariSetting -Times 4 -Exactly -Because 'Sync-AkariConfigPage writes nothing'
        }

        It 'a real click saves once too' {
            Mock Set-AkariSetting {}
            # OnClick of ToggleButton flips IsChecked and raises Click: only the Unchecked handler saves
            $method = [System.Windows.Controls.Primitives.ToggleButton].GetMethod('OnClick', [System.Reflection.BindingFlags]'Instance, NonPublic')
            $method.Invoke($UI.Config_RiscoAlto, @())
            $UI.Config_RiscoAlto.IsChecked | Should -BeFalse
            Should -Invoke Set-AkariSetting -Times 1 -Exactly -ParameterFilter { $Name -eq 'confirmarRiscoAlto' -and $Value -eq $false }
        }

        It 'syncing the page writes nothing and applies nothing' {
            Mock Set-AkariSetting {}
            Mock Set-AkariGlassIntensity {}
            $script:StubSettings.vidro = 30
            $script:StubSettings.pontoRestauracao = $false
            Sync-AkariConfigPage
            $UI.Config_Vidro.Value | Should -Be 30
            $UI.Config_Ponto.IsChecked | Should -BeFalse
            (Get-AkariConfigState).VidroPendente | Should -BeNullOrEmpty
            Save-AkariConfigGlass
            Should -Invoke Set-AkariSetting -Times 0
            Should -Invoke Set-AkariGlassIntensity -Times 0
        }
    }

    Context 'glass' {
        It 'moving the slider updates the label and waits before applying' {
            Mock Set-AkariGlassIntensity {}
            $UI.Config_Vidro.Value = 35
            $UI.Config_VidroValor.Text | Should -Be 'config.vidro.valor|35'
            (Get-AkariConfigState).VidroPendente | Should -Be 35
            (Get-AkariConfigState).ApplyTimer.IsEnabled | Should -BeTrue
            (Get-AkariConfigState).SaveTimer.IsEnabled | Should -BeTrue
            Should -Invoke Set-AkariGlassIntensity -Times 0
        }

        It 'applies live and saves vidro once when released' {
            Mock Set-AkariGlassIntensity {}
            $UI.Config_Vidro.Value = 35
            Save-AkariConfigGlass
            Should -Invoke Set-AkariGlassIntensity -Times 1 -Exactly -ParameterFilter { $Percent -eq 35 }
            $script:StubSettings.vidro | Should -Be 35
            (Get-AkariConfigState).VidroPendente | Should -BeNullOrEmpty
            (Get-AkariConfigState).SaveTimer.IsEnabled | Should -BeFalse
        }

        It 'passes the main window to the backdrop' {
            Mock Set-AkariGlassIntensity {}
            $window = [System.Windows.Window]::new()
            try {
                (Get-AkariShellState).Window = $window
                $UI.Config_Vidro.Value = 0
                Invoke-AkariConfigGlassApply
                Should -Invoke Set-AkariGlassIntensity -Times 1 -Exactly -ParameterFilter { $Percent -eq 0 -and [object]::ReferenceEquals($Window, $window) }
            } finally {
                $window.Close()
            }
        }

        It 'does not write when the value went back to the saved one' {
            Mock Set-AkariGlassIntensity {}
            Mock Set-AkariSetting {}
            $UI.Config_Vidro.Value = 40
            $UI.Config_Vidro.Value = 60
            Save-AkariConfigGlass
            Should -Invoke Set-AkariSetting -Times 0
        }

        It 'leaving the page flushes a pending change' {
            Mock Set-AkariGlassIntensity {}
            $UI.Config_Vidro.Value = 80
            Exit-AkariConfigPage
            $script:StubSettings.vidro | Should -Be 80
            (Get-AkariConfigState).ApplyTimer.IsEnabled | Should -BeFalse
            (Get-AkariConfigState).SaveTimer.IsEnabled | Should -BeFalse
        }

        It 'loading the page again (Restart-AkariUi) stops the timers of the old one' {
            $UI.Config_Vidro.Value = 20
            $old = Get-AkariConfigState
            $old.SaveTimer.IsEnabled | Should -BeTrue
            $UI.Clear()
            $null = Initialize-AkariConfigPage
            $old.ApplyTimer.IsEnabled | Should -BeFalse
            $old.SaveTimer.IsEnabled | Should -BeFalse
        }
    }

    Context 'language' {
        BeforeEach {
            $script:TestOnConfirm = $null
            $script:TestOnCancel = $null
            Mock Show-AkariMessage { $script:TestOnConfirm = $OnConfirm; $script:TestOnCancel = $OnCancel }
            Mock Restart-AkariUi { $script:TestLanguage = $Language }
            Mock Invoke-AkariNavigation {}
        }

        It 'asks before reloading the interface' {
            $UI.Config_Idioma.SelectedItem = (Get-AkariConfigState).Idiomas[1]
            Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter { $Title -eq 'dlg.idioma.titulo' -and $ConfirmText -eq 'dlg.idioma.botao' }
            Should -Invoke Restart-AkariUi -Times 0
            (Get-AkariConfigState).IdiomaPendente | Should -Be 'en'
        }

        It 'confirm restarts the UI in the new language and comes back to Config' {
            $UI.Config_Idioma.SelectedItem = (Get-AkariConfigState).Idiomas[1]
            & $script:TestOnConfirm
            Should -Invoke Restart-AkariUi -Times 1 -Exactly -ParameterFilter { $Language -eq 'en' }
            Should -Invoke Invoke-AkariNavigation -Times 1 -Exactly -ParameterFilter { $Name -eq 'Config' }
        }

        It 'cancel puts the current language back without asking again' {
            $UI.Config_Idioma.SelectedItem = (Get-AkariConfigState).Idiomas[1]
            & $script:TestOnCancel
            $UI.Config_Idioma.SelectedItem['Codigo'] | Should -Be 'pt-BR'
            Should -Invoke Show-AkariMessage -Times 1 -Exactly
            (Get-AkariConfigState).IdiomaPendente | Should -BeNullOrEmpty
        }

        It 'a refused restart (operation running) also puts the language back' {
            Mock Restart-AkariUi {}
            $UI.Config_Idioma.SelectedItem = (Get-AkariConfigState).Idiomas[1]
            & $script:TestOnConfirm
            Should -Invoke Invoke-AkariNavigation -Times 0
            $UI.Config_Idioma.SelectedItem['Codigo'] | Should -Be 'pt-BR'
        }

        It 'picking the current language asks nothing' {
            $UI.Config_Idioma.SelectedItem = (Get-AkariConfigState).Idiomas[1]
            $UI.Config_Idioma.SelectedItem = (Get-AkariConfigState).Idiomas[0]
            Should -Invoke Show-AkariMessage -Times 1 -Exactly
        }
    }

    Context 'updates' {
        It 'Checar agora runs Test-AkariUpdate in a job and shows checking' {
            Invoke-TestClick -Element $UI.Config_Checar
            $job = @($script:StubJobs | Where-Object { $_.Name -eq 'config-atualizacao' })
            $job.Count | Should -Be 1
            $job[0].ScriptBlock.ToString() | Should -Match 'Test-AkariUpdate'
            $UI.Config_VersaoTexto.Text | Should -Be 'config.versao.verificando'
            $UI.Config_Checar.IsEnabled | Should -BeFalse
            Invoke-TestClick -Element $UI.Config_Checar
            @($script:StubJobs | Where-Object { $_.Name -eq 'config-atualizacao' }).Count | Should -Be 1
        }

        It 'a new version turns the button into Atualizar' {
            Invoke-TestClick -Element $UI.Config_Checar
            $job = @($script:StubJobs | Where-Object { $_.Name -eq 'config-atualizacao' })[0]
            & $job.OnDone ([pscustomobject]@{ Status = 'Completed'; Output = @([pscustomobject]@{ Disponivel = $true; Atual = '5.0.0'; Nova = '5.1.0'; Erro = $null }); Error = $null })
            $UI.Config_VersaoTexto.Text | Should -Be 'config.versao.nova|5.1.0'
            $UI.Config_Checar.Tag | Should -Be 'atualizar'
            $UI.Config_Checar.IsEnabled | Should -BeTrue
            $UI.Config_ChecarIcone.Text | Should -Be ([string][char]0xE896)
            (Get-AkariShellState).UpdateCheck.Nova | Should -Be '5.1.0'
        }

        It 'a failed job shows the error state' {
            Invoke-TestClick -Element $UI.Config_Checar
            $job = @($script:StubJobs | Where-Object { $_.Name -eq 'config-atualizacao' })[0]
            & $job.OnDone ([pscustomobject]@{ Status = 'Failed'; Output = @(); Error = 'boom' })
            $UI.Config_VersaoTexto.Text | Should -Be 'config.versao.erro'
            $UI.Config_Checar.Tag | Should -Be 'checar'
        }

        It 'shows the result of the startup check kept by the shell' {
            (Get-AkariShellState).Pages['Config'] = $script:Root
            $update = [pscustomobject]@{ Disponivel = $false; Atual = '5.0.0'; Nova = '5.0.0'; Erro = $null }
            Complete-AkariUpdateCheck -Result ([pscustomobject]@{ Status = 'Completed'; Output = @($update); Error = $null })
            $UI.Config_VersaoTexto.Text | Should -Be 'config.versao.atual'
        }

        Context 'Atualizar' {
            BeforeEach {
                $script:TestOnConfirm = $null
                Mock Show-AkariMessage { $script:TestOnConfirm = $OnConfirm }
                Mock Show-AkariProgress {}
                Mock Write-AkariProgress {}
                Mock Close-AkariProgress {}
                (Get-AkariShellState).UpdateCheck = [pscustomobject]@{ Disponivel = $true; Atual = '5.0.0'; Nova = '5.1.0'; Erro = $null }
                Sync-AkariConfigUpdate
            }

            It 'asks first and does not update on its own' {
                Mock Start-AkariUpdate {}
                Invoke-TestClick -Element $UI.Config_Checar
                Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter { $Title -eq 'config.atualizar.confirmar.titulo|5.1.0' -and $ConfirmText -eq 'config.atualizar.confirmar.botao' -and $CancelText }
                Should -Invoke Start-AkariUpdate -Times 0
            }

            It 'confirm runs the updater with a progress overlay and closes the window when asked' {
                $window = [pscustomobject]@{ Closed = 0 }
                $window | Add-Member -MemberType ScriptMethod -Name Close -Value { $this.Closed++ }
                (Get-AkariShellState).Window = $window
                Mock Start-AkariUpdate { [pscustomobject]@{ Ok = $true; FecharApp = $true; Erro = $null; Simulado = $false } }
                Invoke-TestClick -Element $UI.Config_Checar
                & $script:TestOnConfirm
                Should -Invoke Show-AkariProgress -Times 1 -Exactly -ParameterFilter { $Title -eq 'config.atualizar.progresso' }
                Should -Invoke Start-AkariUpdate -Times 1 -Exactly
                Should -Invoke Close-AkariProgress -Times 1 -Exactly
                $window.Closed | Should -Be 1
            }

            It 'in simulation mode only shows a toast' {
                Mock Start-AkariUpdate { [pscustomobject]@{ Ok = $false; FecharApp = $false; Erro = $null; Simulado = $true } }
                Invoke-TestClick -Element $UI.Config_Checar
                & $script:TestOnConfirm
                Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'config.atualizar.simulado' }
            }

            It 'an error shows a toast with the reason' {
                Mock Start-AkariUpdate { throw 'no network' }
                Invoke-TestClick -Element $UI.Config_Checar
                & $script:TestOnConfirm
                Should -Invoke Close-AkariProgress -Times 1 -Exactly
                Should -Invoke Show-AkariToast -Times 1 -Exactly -ParameterFilter { $Text -eq 'config.atualizar.erro|no network' }
            }

            It 'with an operation running it does not update' {
                Mock Start-AkariUpdate {}
                $script:StubBusy = $true
                Invoke-TestClick -Element $UI.Config_Checar
                & $script:TestOnConfirm
                Should -Invoke Start-AkariUpdate -Times 0
                Should -Invoke Show-AkariMessage -Times 1 -Exactly -ParameterFilter { $Text -eq 'erro.ocupado' }
            }
        }
    }

    Context 'data card and links' {
        It 'reads the Profile Inspector in a job when the page is shown' {
            $job = @($script:StubJobs | Where-Object { $_.Name -eq 'config-inspector' })
            $job.Count | Should -Be 1
            $job[0].ScriptBlock.ToString() | Should -Match 'Get-AkariProfileInspector'
            $job[0].ScriptBlock.ToString() | Should -Not -Match 'Install-AkariProfileInspector|Invoke-AkariDownload'
            $UI.Config_InspectorTexto.Text | Should -Be 'config.dados.inspector.verificando'
            & $job[0].OnDone ([pscustomobject]@{ Status = 'Completed'; Output = @([pscustomobject]@{ Disponivel = $false; Versao = ''; Fixado = '3.0.2.3' }); Error = $null })
            $UI.Config_InspectorTexto.Text | Should -Be 'config.dados.inspector.naoBaixado|3.0.2.3'
        }

        It 'the job body turns the Inspector into plain data' {
            $job = @($script:StubJobs | Where-Object { $_.Name -eq 'config-inspector' })[0]
            $out = & $job.ScriptBlock $null @{}
            $out.Disponivel | Should -BeTrue
            $out.Versao | Should -Be '2.4.0'
            $out.Fixado | Should -Be '3.0.2.3'
        }

        It 'a failed read shows not downloaded' {
            $job = @($script:StubJobs | Where-Object { $_.Name -eq 'config-inspector' })[0]
            & $job.OnDone ([pscustomobject]@{ Status = 'Failed'; Output = @(); Error = 'x' })
            $UI.Config_InspectorTexto.Text | Should -Be 'config.dados.inspector.ausente'
        }

        It 'opens Discord and GitHub by the app info addresses' {
            Invoke-TestClick -Element $UI.Config_Discord
            Invoke-TestClick -Element $UI.Config_GitHub
            Should -Invoke Open-AkariUrl -Times 1 -Exactly -ParameterFilter { $Url -eq 'https://discord.gg/swhW4H7npy' }
            Should -Invoke Open-AkariUrl -Times 1 -Exactly -ParameterFilter { $Url -eq 'https://github.com/KhadaRyuuku' }
        }

        It 'opens the data folder and the logs folder' {
            Invoke-TestClick -Element $UI.Config_AbrirPasta
            Invoke-TestClick -Element $UI.Config_AbrirLogs
            $dados = Get-AkariPath -Name DataRoot
            $logs = Get-AkariPath -Name Logs
            Should -Invoke Open-AkariPath -Times 1 -Exactly -ParameterFilter { $Path -eq $dados }
            Should -Invoke Open-AkariPath -Times 1 -Exactly -ParameterFilter { $Path -eq $logs }
        }
    }
}
