# CLAUDE.md — Akari Optimizer v5

Pack de otimização para Windows 10/11 em **Windows PowerShell 5.1 + WPF (XamlReader)**, sem `.exe`, distribuído com `irm | iex`.
Contrato completo: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md). Decisões: [`DECISIONS.md`](DECISIONS.md). Spec original: [`docs/PROMPT.md`](docs/PROMPT.md).

## Segurança de desenvolvimento (não negociável)

- Esta máquina é o PC de uso do dono. **Nunca** aplique tweak, import de perfil NVIDIA, mudança de serviço, ponto de restauração, `bcdedit` ou script de `legacy/`/`assets/`.
- Testes de registro **só** em `HKCU:\Software\AkariTest` (o teste cria e apaga). Nada de HKLM fora de `Mock`.
- Serviços, processos, downloads, winget e `Checkpoint-Computer` sempre com `Mock` do Pester.
- Para abrir o app: `$env:AKARI_DATA_ROOT = "$env:TEMP\akari-dev"; powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File .\src\main.ps1 -NoElevate -DryRun` (modo simulação: nada muda no Windows; ver ARCHITECTURE §19).
- `legacy/` (pack V2) é só leitura, fica fora do git, caminhos com acento: use `-LiteralPath` e aspas.

## Comandos

Cada comando num `powershell.exe` novo, com o PATH recarregado:

```powershell
$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build\Format-AkariFiles.ps1          # antes de todo commit
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build\Format-AkariFiles.ps1 -Check   # tem que sair 0
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build\Invoke-AkariLint.ps1           # 0 achados
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build\Invoke-AkariTests.ps1          # tudo verde (-Coverage: src/core >= 80%)
```

- Pester **5.7.1** sempre (`Import-Module Pester -RequiredVersion 5.7.1`; o 6.x também está instalado). Nunca reimporte Pester na mesma sessão.
- Render de página para comparar com `design/png/`: `powershell.exe -NoProfile -STA -Command ". .\tests\_lib\AkariRender.ps1; Invoke-AkariRenderCompare -Page Tweaks"` → `TestResults/render/`.

## PowerShell 5.1

- Proibido: `??`, `?:`, `?.`, `&&`/`||` de pipeline, `ForEach-Object -Parallel`, classes PS, `using namespace` depois de código.
- Funções: `Verbo-Akari<Substantivo>` com verbo aprovado e substantivo **no singular**; `[CmdletBinding()]`, parâmetros tipados e validados, comment-based help. Verbos `New/Set/Remove/Start/Stop/Restart/Reset/Update` → `SupportsShouldProcess` + `$PSCmdlet.ShouldProcess` (o lint cobra e o `-DryRun` depende disso).
- Em `src/core`: `Set-StrictMode -Version Latest` no topo; `$ErrorActionPreference = 'Stop'` dentro das funções; `try/catch` com `Write-AkariLog`. Arquivos de `src/core` só definem funções (o mesmo arquivo carrega nos workers).
- Nada de `Write-Host`, `$global:`, código morto, TODO solto ou valor fixo de exemplo na UI.
- **PSObject**: objeto de `New-Object` guardado em coleção/dicionário `.NET` continua embrulhado e o WPF não entende. Para WPF use `[Tipo]::new(...)` ou `.psobject.BaseObject`.
- `return , $lista` só quando o chamador atribui; se ele faz pipe, devolva os itens.

## Encoding

- `.ps1`/`.psm1`/`.psd1`: UTF-8 **com BOM** e **só ASCII** (comentários sem acento). O formatter corrige BOM/CRLF, não corrige acento.
- `.json`/`.xaml`/`.md`: UTF-8 sem BOM (podem ter acento). Ler sempre com `[IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)`; gravar JSON com `Write-AkariJson` (atômico).
- CRLF em tudo, exceto `.yml` (LF).

## i18n

- **Nenhum texto de interface em `.ps1`.** XAML: `{DynamicResource chave}`. PS: `Get-AkariText -Key k [-Arguments @(...)] [-Count n]`.
- `i18n/<lang>.json` = interface (dono UI-Shell após a fase 0); `i18n/<lang>.manifest.json` = itens do manifesto (Migrador). Idiomas `pt-BR` (padrão) e `en`, **mesmas chaves e placeholders** nos dois.
- Chaves planas com pontos; plural em `<chave>.um` / `<chave>.n`; placeholders .NET `{0}`.
- Namespaces exclusivos do manifesto: `tweak.`, `script.`, `atalho.`, `catalogo.`, `nip.`, `guia.`.

## WPF / XAML

- **Sem `x:Class`, `x:Code`, `EventSetter` nem atributos de evento.** Eventos no PS: `$UI.Tweaks_Aplicar.Add_Click({ ... })`.
- `$UI` = hashtable única preenchida por `Import-AkariXaml`. Nomes globais únicos com prefixo: `Main_*` (MainWindow), `<Pagina>_*` (`Painel, Tweaks, Apps, Gpu, Scripts, Backup, Log, Config`), `Dlg<Nome>_*` (dialogs). Referencie com nome literal (`$UI.Tweaks_Lista`).
- Cores/estilos só do `src/ui/Theme.xaml`. `B.Glass`, `B.GlassHover`, `B.GlassCard` **só com DynamicResource** (o slider de vidro troca em runtime).
- Ícones = glifos Segoe Fluent Icons por código (`&#xE713;` / `[char]0xE713`), nunca emoji.
- Linhas de lista = `Akari.BindableItem` (`{Binding [Nome]}`, `{Binding [Selecionado], Mode=TwoWay}`) em `ObservableCollection[object]`; lista de tweaks com `VirtualizingStackPanel`.
- Página = `src/ui/pages/<P>.xaml` (UserControl) + `<P>.ps1` com `Initialize-/Enter-/Exit-Akari<P>Page` (+ `Update-` opcional). Diálogos = overlays em `Main_OverlayHost`. Ações que mudam o sistema passam **sempre** pelos fluxos de `src/ui/Flows.ps1`.

## Async

- A UI nunca trava: trabalho pesado em `Invoke-AkariAsync -Name -ScriptBlock { param($Job, $Arguments) ... } [-Arguments] [-OnProgress] [-OnDone] [-Exclusive]`.
- O worker roda texto (dot-source de `src/core` + corpo); fala com a UI só por dados na fila (`Send-AkariAsyncProgress`), cancelamento cooperativo (`Test-AkariAsyncCancel`). **Nenhum scriptblock criado num runspace é invocado em outro.** Argumentos e retorno = dados puros.
- Só o thread da UI mexe em controles e em `ObservableCollection`.

## Manifesto e dados

- A UI é gerada de `config/*.json` (schemas em `config/schema/`, validados por `tests/Manifest.Tests.ps1`). Tweak novo = entrada nova no JSON, sem mexer em XAML.
- `presets.json` é a única fonte dos presets. Risco alto, `experimental`, `avancado` e itens com `opcoes` nunca entram em seguro/gamer.
- Dados em `%ProgramData%\Akari\` (ou `$env:AKARI_DATA_ROOT`): `settings.json`, `stats.json`, `history.json`, `backups\<id>\session.json`, `logs\akari_yyyyMMdd.log`.
- Log: `HH:mm:ss.fff NIVEL [prefixo] mensagem`, níveis INFO/OK/AVISO/ERRO, prefixos `reg ps1 bat svc app winget gpu`.

## Donos e fluxo de trabalho

- Cada arquivo tem um dono (tabela em ARCHITECTURE §2). Não edite arquivo de outro subagente; mudança de contrato só pelo orquestrador.
- Branch por fase `fase-N-<nome>` → commits pequenos em **Conventional Commits** (`feat:`, `fix:`, `test:`, `docs:`, `chore:`, `refactor:`) → PR com o que fez / como testou / decisões → revisão do subagente Revisor → `gh pr merge --squash --delete-branch`. Subagentes não fazem push nem PR (o orquestrador faz).
- Mensagem de commit termina com uma linha em branco e `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- "Pronto" = Format `-Check` 0, Lint 0, testes verdes, sem TODO, decisões novas anotadas para o `DECISIONS.md` (contexto → escolha → alternativa descartada).
