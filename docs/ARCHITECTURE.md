# Akari Optimizer v5 — Arquitetura e contratos

> Contrato da fase 0 (subagente Arquiteto). Os outros subagentes implementam **só a partir deste documento**.
> Mudança de contrato (assinatura, campo, nome de arquivo, regra) só pelo orquestrador: ele decide, atualiza este arquivo e avisa os donos afetados.
> Fontes: `docs/PROMPT.md` (spec), `DECISIONS.md`, `src/ui/Theme.xaml`, `design/extracted/*.html`, `design/png/*.png`, pack V2 em `legacy/`.

Sumário

1. Visão geral e módulos
2. Donos dos arquivos
3. Carga e ciclo de vida (`main.ps1`)
4. Convenções de código
5. Dados em disco
6. Log
7. i18n
8. Manifesto
9. Engine (aplicar / desfazer / detectar)
10. Backup e ponto de restauração
11. Async (runspaces sem scriptblock cross-thread)
12. Binding (`Akari.BindableItem`) e objetos de linha
13. API pública de `src/core`
14. XAML, nomes e a janela principal
15. Páginas
16. Diálogos
17. Fluxos (`Flows.ps1`)
18. Vidro (intensidade) e backdrop
19. Modo desenvolvimento: `-NoElevate`, `-DryRun` e render em PNG
20. Testes
21. Decisões tomadas nesta fase

---

## 1. Visão geral e módulos

PowerShell 5.1 + WPF via `XamlReader`, sem `.exe`, distribuído por `irm | iex` (`bootstrap.ps1`). A UI é 100% gerada dos JSON em `config/`. Todo trabalho pesado roda em runspaces; a UI só é tocada no thread da UI.

```
                       bootstrap.ps1 (irm|iex)  -> %ProgramData%\Akari\app\<versao>\ -> src\main.ps1 (elevado)
                                                        |
 +------------------------------------------------------+-------------------------------------------------+
 | UI runspace (STA, thread da UI)                                                                         |
 |  main.ps1 --> Application.Current.Resources = Theme.xaml + dicionário de strings (I18n)                 |
 |     |-- src/ui/Shell.ps1   Import-AkariXaml, navegação, banners, toast           ($UI = @{ nome = el })  |
 |     |-- src/ui/dialogs/Dialogs.ps1 + *.xaml   overlays em Main_OverlayHost                               |
 |     |-- src/ui/Flows.ps1   Start-AkariApplyFlow / AppsFlow / ScriptFlow / NvidiaImportFlow ...          |
 |     |-- src/ui/pages/<Pagina>.ps1 + .xaml  (carga lazy na 1a navegação)                                 |
 |     '-- src/core/*.ps1  (todos, inclusive Backdrop.ps1)                                                 |
 |            ^  DispatcherTimer (75 ms) drena $AkariSync.Queue e chama OnProgress/OnDone/log              |
 +------------|--------------------------------------------------------------------------------------------+
              | ConcurrentQueue (dados puros; nunca scriptblock)
 +------------|--------------------------------------------------------------------------------------------+
 | Workers (RunspacePool, até 4)  script montado como TEXTO: dot-source de src/core/*.ps1 (menos           |
 | Backdrop.ps1) + corpo do usuário. Engine, Backup, Winget, Nvidia, Stats, Net rodam aqui.                 |
 +---------------------------------------------------------------------------------------------------------+
```

Módulos de `src/core` (ordem fixa de carga, dot-source):

| # | Arquivo | Dono | Worker? | Responsabilidade |
|---|---|---|---|---|
| 1 | `Native.ps1` | Core | sim | `Add-AkariType` (C# compilado em DLL com cache), `Akari.BindableItem` |
| 2 | `Settings.ps1` | Core | sim | caminhos, JSON atômico, `settings.json`, informações do app, admin/dry-run |
| 3 | `Log.ps1` | Core | sim | log em memória + arquivo, níveis INFO/OK/AVISO/ERRO |
| 4 | `I18n.ps1` | Core | sim | textos, plural, formatação de números/datas, ResourceDictionary de strings |
| 5 | `Manifest.ps1` | Core | sim | carga e validação de `config/*.json`, requisitos, presets |
| 6 | `Backup.ps1` | Core | sim | ponto de restauração, sessões de backup, `history.json` |
| 7 | `Engine.ps1` | Core | sim | aplicar/desfazer/detectar por tipo, helpers de registro/serviço/processo |
| 8 | `Async.ps1` | Core | sim | RunspacePool, fila, pump, cancelamento |
| 9 | `Net.ps1` | Integrações | sim | download com SHA256, releases do GitHub (atualização) |
| 10 | `Stats.ps1` | Integrações | sim | info do sistema, amostras ao vivo, snapshots Antes/Depois |
| 11 | `Winget.ps1` | Integrações | sim | winget/msstore/url: status, instalar, atualizar, desinstalar |
| 12 | `Nvidia.ps1` | Integrações | sim | GPU, Profile Inspector, import/export `.nip`, jogos abertos |
| 13 | `Diagnostico.ps1` | v5.1 | sim | checagens do PC só de leitura (seção 23); as de `checks/<id>.ps1` só carregam no runspace da própria checagem |
| 14 | `Backdrop.ps1` | Integrações | **não** | DWM (Mica/Acrylic, dark mode, cantos), intensidade do vidro |

Regra: arquivos de `src/core` só **definem funções** (e `Set-StrictMode -Version Latest` no topo). Nenhum código executável no topo, nenhum tipo WPF tocado fora de função: assim o mesmo arquivo carrega no worker. `$ErrorActionPreference = 'Stop'` é definido **dentro** de cada função pública (não no topo do arquivo).

---

## 2. Donos dos arquivos

Só o dono edita. Se precisar mudar arquivo de outro, peça ao orquestrador.

| Arquivos | Dono |
|---|---|
| `CLAUDE.md`, `docs/ARCHITECTURE.md`, `config/schema/*.schema.json`, `tests/_lib/*`, `tests/Manifest.Tests.ps1`, `tests/ui/Xaml.Tests.ps1` | Arquiteto (depois da fase 0: só via orquestrador) |
| `i18n/pt-BR.json`, `i18n/en.json` (strings de interface) | Arquiteto na fase 0, **UI-Shell** depois. Core/Integrações/UI-Páginas que precisarem de chave nova pedem ao UI-Shell (ou ao orquestrador, se o UI-Shell já terminou) |
| `i18n/pt-BR.manifest.json`, `i18n/en.manifest.json`, `config/*.json` (exceto `schema/`), `assets/**`, `build/Migrate-Legacy.ps1`, `docs/MIGRACAO.md` | Migrador |
| `src/core/{Native,Settings,Log,I18n,Manifest,Backup,Engine,Async}.ps1`, `tests/core/**` | Core |
| `src/core/{Net,Stats,Winget,Nvidia,Backdrop}.ps1`, `tests/integrations/**` | Integrações |
| `src/main.ps1`, `src/ui/MainWindow.xaml`, `src/ui/Shell.ps1`, `src/ui/Flows.ps1`, `src/ui/dialogs/**`, `src/ui/Theme.xaml` (depois da fase 0), `tests/ui/Shell*.Tests.ps1`, `tests/ui/Flows*.Tests.ps1` | UI-Shell |
| `src/ui/pages/{Painel,Tweaks,Apps,Gpu}.{xaml,ps1}`, `tests/ui/Pages.A.Tests.ps1` | UI-Páginas A |
| `src/ui/pages/{Scripts,Backup,Log,Config}.{xaml,ps1}`, `tests/ui/Pages.B.Tests.ps1` | UI-Páginas B |
| `build/Compile.ps1`, `bootstrap.ps1`, `.github/**`, `SHA256SUMS` | Build/Release |
| `tests/e2e/**`, `tests/sandbox/**`, `docs/QA-REPORT.md` | QA |
| `build/Format-AkariFiles.ps1`, `build/Invoke-AkariLint.ps1`, `build/Invoke-AkariTests.ps1`, `tests/Encoding.Tests.ps1`, `DECISIONS.md`, `README.md`, `SETUP.md`, `design/**` | Orquestrador |

`Theme.xaml`: depois da fase 0 o UI-Shell adiciona os tokens/estilos da seção 14.4 e os que as páginas pedirem (no mesmo padrão: `C.*` cor, `B.*` brush, estilos nomeados). Páginas não criam cores: só `UserControl.Resources` com estilos que usam chaves do tema.

---

## 3. Carga e ciclo de vida (`src/main.ps1`)

`main.ps1` (dono UI-Shell) — parâmetros:

```powershell
param(
    [switch]$NoElevate,          # não se auto-eleva (desenvolvimento/QA); ver seção 19
    [switch]$DryRun,             # modo simulação: nada muda no sistema; ver seção 19
    [ValidateSet('pt-BR','en')]
    [string]$Language,           # força o idioma desta sessão (não grava em settings)
    [string]$DataRoot            # sobrescreve a raiz de dados (equivale a $env:AKARI_DATA_ROOT)
)
```

Passo a passo (ordem obrigatória):

1. `#Requires -Version 5.1`. Se `$PSVersionTable.PSEdition -ne 'Desktop'` → mensagem (`[System.Windows.MessageBox]` com texto ASCII fixo em inglês, único texto fora do i18n porque o I18n ainda não carregou) e `exit 1`. Antes de tudo, `$env:PSModulePath` fica só com os módulos do Windows e de Arquivos de Programas (D-038).
2. **64 bits**: se `[Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess` → relança `"$env:SystemRoot\Sysnative\WindowsPowerShell\v1.0\powershell.exe"` com os mesmos argumentos e sai. (Evita o redirecionamento WOW64 de `HKLM\SOFTWARE`.)
3. **STA**: se `[Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA'` → relança com `-STA`.
4. **Admin**: se não é admin e não há `-NoElevate` → `Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-STA','-File',"`"$PSCommandPath`"", <args originais>` e `exit 0`. Se o `Start-Process` lançar (UAC recusado), segue até o passo 8 e mostra `AdminRequired` (Window própria): "Tentar de novo" repete o `Start-Process`; "Fechar" encerra.
5. **Mutex** `Global\AKARI_V5`: `New-Object System.Threading.Mutex($false, 'Global\AKARI_V5')`; `WaitOne(0)` (trate `AbandonedMutexException` como adquirido). Se não adquiriu → `MessageBox` com `erro.instancia` (depois do I18n) e `exit 3`.
6. `Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Windows.Forms` (Forms só para `SaveFileDialog`/`OpenFileDialog`; não usar controles Forms).
7. Dot-source de `src/core/*.ps1` na ordem da seção 1 e:
   `Initialize-AkariPath -AppRoot (Split-Path -Parent $PSScriptRoot) -DataRoot $DataRoot` →
   `Initialize-AkariRuntime -DryRun:$DryRun -NoElevate:$NoElevate` →
   `Initialize-AkariLog` → `$s = Get-AkariSetting` → `Initialize-AkariI18n -Language <$Language se veio, senão $s.idioma>` →
   `Initialize-AkariNativeType` (compila/carrega `Akari.BindableItem`).
   Primeiras linhas de log: `log.msg.inicio`, `log.msg.admin` (ou `log.msg.semAdmin`), `log.msg.simulacao` se `-DryRun`.
8. **Application**: se `[System.Windows.Application]::Current` é `$null` → `[System.Windows.Application]::new()`; `ShutdownMode = OnExplicitShutdown`. Mescla em `Application.Current.Resources.MergedDictionaries`: índice 0 = `Theme.xaml` (`XamlReader.Parse` do texto lido com `[IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)`), índice 1 = `New-AkariI18nDictionary`. Assim `StaticResource`/`DynamicResource` resolvem em qualquer XAML carregado depois. Liga `DispatcherUnhandledException` → `Write-AkariLog ERRO log.msg.erroInesperado` + `Show-AkariMessage erro.inesperado.*` + `Handled = $true`.
9. Dot-source da UI: `src/ui/Shell.ps1`, `src/ui/dialogs/Dialogs.ps1`, `src/ui/Flows.ps1`, `src/ui/pages/*.ps1` (ordem alfabética). Só definem funções. `$UI = @{}` é criado em `main.ps1` (escopo de script) antes disso.
10. `Initialize-AkariAsync -ModulePath <lista dos 12 módulos de worker> -AppRoot ... -DataRoot ... -Language ...` (cria o pool e o `DispatcherTimer` do pump).
11. `$window = Import-AkariXaml -Path src/ui/MainWindow.xaml`; liga titlebar, sidebar, navegação (seção 14.3). `SourceInitialized` → `Initialize-AkariWindowChrome -Window $window` e `Set-AkariGlassIntensity -Percent $s.vidro -Window $window`.
12. `Show-AkariPage -Name Painel` (lazy). Disparar o job `startup` (worker): `Get-AkariSystemInfo` + `Get-AkariSystemProtection`; no `OnDone`, `Import-AkariManifest -SystemInfo $info` (thread da UI, ~50 ms) e `Invoke-AkariPageRefresh`. Se `checarAtualizacoes` → job `update-check` (`Test-AkariUpdate`) → `Show-AkariUpdateBanner`.
13. `$app.Run($window)`. Meta: janela visível em **< 2 s** (nada de CIM/winget/detecção antes do `Run`).
14. **Fechar**: `Closing` → se `Test-AkariBusy` → `Show-AkariMessage dlg.sair.ocupado.*` (cancelar o fechamento se escolher esperar). `Closed` → `Exit-Akari<PaginaAtual>Page`, `Stop-AkariStatsSampler`, `Stop-AkariAsyncAll`, salvar `janela` em settings, `ReleaseMutex()`, `$app.Shutdown()`. Quando o processo foi aberto só para o app (`-File` ou `-EncodedCommand`), o fim é `[Environment]::Exit(0)`, que não espera uma checagem presa.
15. **Trocar idioma** (Config): `Restart-AkariUi -Language <l>` → grava `idioma`, `Initialize-AkariI18n`, troca o dicionário no índice 1, atualiza `$AkariSync.Language`, fecha a `MainWindow` atual (sem encerrar o app: `ShutdownMode` explícito), limpa `$UI` e as páginas inicializadas e repete os passos 11-12. O processo e o mutex continuam.

---

## 4. Convenções de código

- **PS 5.1**: sem `??`, `?:`, `?.`, `&&`/`||`, `ForEach-Object -Parallel`, `using namespace` depois de código, classes PS. Use `[Tipo]::new()` livremente.
- **Encoding**: `.ps1` com BOM UTF-8 e **só ASCII** (comentários sem acento). `.json`/`.xaml`/`.md` UTF-8 sem BOM. Ler sempre com `[IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)`; gravar JSON com `Write-AkariJson`.
- **Nenhum texto de interface em `.ps1`**: tudo via `Get-AkariText` (ou `{DynamicResource}` no XAML). Exceções aceitas, todas ASCII: identificadores técnicos (`reg`, `ps1`, `bat`, `svc`, `[simulacao]`), motivos técnicos de validação do manifesto em inglês curto (ex.: `missing field 'aplicar'`), mensagens de exceção do sistema repassadas como vieram.
- Funções públicas: `[CmdletBinding()]`, parâmetros tipados e validados, comment-based help (`.SYNOPSIS`, `.PARAMETER`, `.OUTPUTS`), nomes `Verbo-Akari<Substantivo>` com verbo aprovado e **substantivo no singular** (o lint cobra). Verbos `New/Set/Remove/Start/Stop/Restart/Reset/Update` exigem `[CmdletBinding(SupportsShouldProcess)]` e `$PSCmdlet.ShouldProcess(...)` (o lint cobra e o `-DryRun` depende disso).
- Dentro de função pública: `$ErrorActionPreference = 'Stop'`, `try/catch` com `Write-AkariLog -Level ERRO` e mensagem útil. Nada de `Write-Host`. Nada de `$global:`.
- **PSObject**: objetos criados com `New-Object` e guardados num dicionário/coleção `object` do .NET (ResourceDictionary, `ObservableCollection[object]`, `BindableItem.Set`) **continuam embrulhados em PSObject** e o WPF não os entende (comprovado nesta fase: um `SolidColorBrush` de `New-Object` no `ResourceDictionary` vira `$null` no binding). Regra: para objetos .NET que vão para o WPF use `[Tipo]::new(...)` ou `$x.psobject.BaseObject`. `BindableItem.Set` desembrulha sozinho.
- Funções que devolvem coleção para ser **atribuída** podem usar `return , $lista`; se o chamador vai fazer pipe, devolva os itens normalmente (o `, $lista` passa a lista inteira como um item no pipe).
- Scriptblocks de evento (`$btn.Add_Click({ ... })`) só são criados e executados no runspace da UI.
- Nada de valor fixo de exemplo na UI, código morto ou TODO solto.

---

## 5. Dados em disco

Raiz de dados: `%ProgramData%\Akari\`, sobrescrita por `$env:AKARI_DATA_ROOT` (ou `main.ps1 -DataRoot`). Testes usam `TestDrive`. Cache de DLLs fica fora: `%LOCALAPPDATA%\Akari\cache\`.

```
<DataRoot>\
  settings.json                      schema: config/schema/settings.schema.json  (só o thread da UI grava)
  stats.json                         schema: stats.schema.json                    (só o job de medição grava)
  history.json                       schema: history.schema.json                  (só jobs -Exclusive gravam)
  backups\
    2026-12-15_1042\                 id da sessão = nome da pasta: yyyy-MM-dd_HHmm, em colisão yyyy-MM-dd_HHmmss, depois -2, -3
      session.json                   schema: backup-session.schema.json
      001.reg 002.reg ...            reg export das chaves afetadas (se settings.backupRegistro)
      perfil.nip                     sessões tipo gpu
  diagnosticos\
    2026-12-15_1402.json             schema: diagnostico-leitura.schema.json (só o job do Diagnóstico grava; 30 últimas)
  logs\
    akari_20261215.log               um arquivo por dia, retenção de 30 dias
  app\
    5.0.0\                           zip extraído pelo bootstrap (Build/Release)
  tools\
    nvidiaProfileInspector\3.0.2.3\  ferramenta baixada e conferida (Nvidia.ps1)
    downloads\                       instaladores de apps fonte=url (apagados depois do uso)
%LOCALAPPDATA%\Akari\cache\
  BindableItem_<sha256-12>.dll       Add-AkariType
```

- JSON: `Write-AkariJson` grava UTF-8 **sem BOM**, `ConvertTo-Json -Depth 10`, de forma atômica (`<arquivo>.tmp` + `[IO.File]::Replace` / `Move`). Leitura com `Read-AkariJson`. Arquivo ilegível → AVISO no log + valores padrão (nunca derruba o app). Use `ConvertTo-Json -InputObject @(...)` para arrays (evita o embrulho `{value, Count}` do PS 5.1 visto no pack V2).
- Datas em JSON: ISO 8601 com offset, `(Get-Date).ToString('o')`.
- Ids de histórico/snapshot: `yyyyMMdd-HHmmss` (+ `-2`... em colisão).
- Limites: `history.json` mantém 500 entradas; `stats.json` 50 snapshots; logs 30 dias. Sessões de backup não são apagadas automaticamente (só pelo usuário, na tela Backup).

`settings.json` (padrões em `Get-AkariDefaultSetting`):

| campo | tipo | padrão | uso |
|---|---|---|---|
| `versao` | 1 | 1 | |
| `idioma` | `pt-BR`/`en` | `pt-BR` | |
| `tema` | `escuro` | `escuro` | v5 só escuro (Q6) |
| `vidro` | int 0-100 | 60 | intensidade do vidro (seção 18) |
| `pontoRestauracao` | bool | true | valor inicial do checkbox do ConfirmApply |
| `backupRegistro` | bool | true | exporta `.reg` das chaves (os valores em `session.json` são sempre salvos) |
| `confirmarRiscoAlto` | bool | true | 2a confirmação no ConfirmApply |
| `checarAtualizacoes` | bool | true | |
| `sidebarRecolhida` | bool | false | preferência manual |
| `logRolarAuto` | bool | true | |
| `janela` | `{largura, altura, maximizada}` | — | restaurada na abertura |
| `gpu.amdGuiaFeitos` | string[] | [] | checklist do Adrenalin |
| `gpu.nvidiaPerfilAtivo` | `{id, data}` | — | último perfil do pack importado com sucesso |

---

## 6. Log

Formato de linha (arquivo, export `.txt`, cópia):

```
HH:mm:ss.fff NIVEL [prefixo] [simulacao] mensagem
'{0:HH:mm:ss.fff} {1,-5} {2}{3}{4}' -f $agora, $nivel, $tagPrefixo, $tagSimulacao, $mensagem
    # $tagPrefixo = "[$Prefix] " ou '' ; $tagSimulacao = '[simulacao] ' ou ''  (if/else: PS 5.1 não tem ?:)
10:42:10.512 OK    [ps1] Plano de energia Desempenho Máximo
10:42:11.204 ERRO  [bat] Ajustar timers de boot — bcdedit: acesso negado (código 5)
10:42:11.530 AVISO 10 de 12 aplicados · 2 falharam · 2 exigem reinício
```

- Níveis (token fixo no arquivo, em qualquer idioma): `INFO`, `OK`, `AVISO`, `ERRO`. Na UI o rótulo vem de `log.nivel.info|ok|aviso|erro`.
- Prefixos: `reg` (registry/regfile), `ps1`, `bat`, `svc` (service), `app` (apps fonte=url, atalhos), `winget` (winget/msstore), `gpu` (NVIDIA/AMD). Scripts da aba Scripts usam o tipo do arquivo (`ps1`/`bat`).
- Regex de leitura: `^(?<hora>\d{2}:\d{2}:\d{2}\.\d{3}) (?<nivel>INFO|OK|AVISO|ERRO)\s+(?:\[(?<prefixo>reg|ps1|bat|svc|app|winget|gpu)\] )?(?<sim>\[simulacao\] )?(?<msg>.*)$`
- Arquivo `logs\akari_yyyyMMdd.log`, UTF-8 **com BOM** (abre certo no Bloco de Notas antigo), CRLF, append. Várias sessões no mesmo dia: cada sessão começa com a linha INFO `log.msg.inicio`. Export `.txt` = mesmas linhas, UTF-8 com BOM.
- A tela Log mostra as entradas **da sessão atual** (memória). Entradas vindas de workers chegam pela fila e entram na coleção no thread da UI.
- Escrita no arquivo protegida por `$AkariSync.LogLock` (`[Threading.Monitor]`), compartilhado entre runspaces.

---

## 7. i18n

- Arquivos: `i18n/<lang>.json` (interface) + `i18n/<lang>.manifest.json` (itens do manifesto, gerado pelo Migrador). O loader mescla os dois; chave do manifesto **não** sobrescreve chave de interface (vence a interface + AVISO). Idiomas: `pt-BR` (padrão e fallback) e `en`. Os dois idiomas têm exatamente as mesmas chaves e os mesmos placeholders (teste).
- Chaves planas com pontos: `^[a-z][a-zA-Z0-9-]*(\.[a-zA-Z0-9-]+)+$` (`config/schema/i18n.schema.json`).
- Namespaces do **manifesto** (e só dele): `tweak.`, `script.`, `atalho.`, `catalogo.`, `nip.`, `guia.`. A interface nunca usa esses prefixos (teste). Convenção do Migrador:
  - `tweak.<id>.nome|desc|muda|desfaz`, `tweak.<id>.opcao.<opcaoId>`
  - `script.<id>.nome|desc|nota|desfaz`
  - `atalho.<id>.nome`
  - `catalogo.<idApp>.nota` (`<idApp>` em minúsculas com `.`/`_` trocados por `-`: `Mozilla.Firefox` → `catalogo.mozilla-firefox.nota`)
  - `nip.<id>.nome|desc`, `nip.<id>.chip.<n>` (chips do resumo)
  - `guia.<id>.titulo|valor|porque`, `guia.secao.<secao>`
- Placeholders .NET `{0}`, `{1}`. Plural: `<chave>.um` (Count = 1) e `<chave>.n` (qualquer outro, inclusive 0). Os dois sempre existem juntos (teste).
- `Get-AkariText -Key k [-Arguments a] [-Count n]`: com `-Count`, procura `k.um`/`k.n` (fallback `k`); se `-Arguments` não vier, usa `@($Count)`. Chave ausente no idioma → pt-BR → `"[k]"` + AVISO `log.msg.i18n.chaveFaltando` (uma vez por chave).
- XAML: todo texto estático com `{DynamicResource <chave>}` (o ResourceDictionary tem `System.String` por chave). Placeholder de busca: `Tag="{DynamicResource tweaks.busca.placeholder}"` (estilo `SearchBox`). Texto com número é montado no PS com `Get-AkariText`.
- Rótulos de seção que o design mostra em caixa alta já estão em caixa alta na string (`tweaks.detalhe.oQueMuda` = "O QUE MUDA"); títulos de dia da linha do tempo usam `.ToUpper((Get-AkariCulture))` no PS.
- Formatos: `formato.hora|horaSegundos|dataCurta|dataCompleta|dia` + `Get-AkariCulture` (pt-BR usa vírgula decimal: "2,9 GB").

---

## 8. Manifesto

Arquivos em `config/` com `"$schema"` opcional e `"versao": 1`. Schemas (draft-07) em `config/schema/`; o teste `tests/Manifest.Tests.ps1` valida tudo que existir. **Em runtime** `Manifest.ps1` não usa o validador de testes: faz as checagens abaixo e ignora o item inválido com AVISO `log.msg.manifesto.itemInvalido` (arquivo, id, motivo técnico), sem derrubar o app.

### 8.1 `tweaks.json` (`tweaks.schema.json`)

| campo | obrigatório | regra |
|---|---|---|
| `id` | sim | `^[a-z0-9]+(-[a-z0-9]+)*$`, único |
| `nome`, `descricao`, `oQueMuda`, `comoDesfazer` | sim | chaves i18n (`tweak.<id>.nome|desc|muda|desfaz`) |
| `categoria` | sim | lista fechada, nesta ordem dos chips: `desempenho, jogos, entrada, privacidade, rede, energia, visual, servicos, politicas, apps, limpeza` (nome: `categoria.tweak.<id>`) |
| `tipo` | sim | `registry`, `regfile`, `ps1`, `bat`, `service` |
| `risco` | sim | `baixo`, `medio`, `alto` |
| `reiniciar`, `reversivel` | sim | bool |
| `experimental` | não | bool; sufixo `_TESTE` do pack; nunca em seguro/gamer |
| `avancado` | não | bool; itens "fora do fluxo automático" do `otimizar-tudo.ps1` (MSI Mode, Core unparking, FSO, Nagle, serviços agressivos, remoção de apps); nunca em seguro/gamer |
| `requisitos` | não | `{ramMinGB, edicao: Pro|Home, gpu: [nvidia|amd|intel], cpuHibrida, buildMin, notebook}` (seção 8.4) |
| `origem` | não | arquivo do pack V2 (rastreabilidade) |
| `registry` | tipo registry | `[{path,name,type,value,padrao}]` ou `[{path,name,remover:true,padrao}]` |
| `arquivo` | tipo regfile | `tweaks/<x>.reg`; `desfazer` (.reg) e `detect` (.ps1) opcionais |
| `aplicar` | tipo ps1/bat | `tweaks/<x>.ps1` ou `.bat/.cmd`; `desfazer` obrigatório se `reversivel`; `detect` (.ps1) opcional |
| `servicos` | tipo service | `[{nome, startup, padrao, parar}]`, startup/padrao ∈ `Disabled, Manual, Automatic, AutomaticDelayed` |
| `opcoes` | não (só ps1) | `[{id, nome}]` (≥ 2) → seletor na UI; `aplicar` recebe `-Opcao <id>` |
| `timeoutSeg` | não (ps1/bat) | 10..7200, padrão 300 |

Entrada de registro:
- `path`: `HKLM:\...` ou `HKCU:\...` (sem barra final). `name`: nome do valor (não vazio).
- `type`: `DWord` (0..4294967295), `QWord` (inteiro ≥ 0 ou `"0x..."`), `String`, `ExpandString`, `MultiString` (array de strings), `Binary` (hex `"aa,bb,cc"`, como no `.reg`).
- `padrao` (**obrigatório por entrada**, é o valor de fábrica do Windows): `{ "value": v }` (`type` opcional; sem `type` vale o da entrada) ou `{ "ausente": true }` (de fábrica o valor não existe → desfazer remove). Em entrada `remover`, `padrao` é `{ausente}` ou `{value, type}`.
- Exemplo:

```json
{ "id": "mmcss-games-priority", "nome": "tweak.mmcss-games-priority.nome", "descricao": "tweak.mmcss-games-priority.desc",
  "oQueMuda": "tweak.mmcss-games-priority.muda", "comoDesfazer": "tweak.mmcss-games-priority.desfaz",
  "categoria": "desempenho", "tipo": "registry", "risco": "baixo", "reiniciar": false, "reversivel": true,
  "registry": [
    { "path": "HKLM:\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Multimedia\\SystemProfile\\Tasks\\Games",
      "name": "Priority", "type": "DWord", "value": 6, "padrao": { "value": 2 } },
    { "path": "HKLM:\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Multimedia\\SystemProfile\\Tasks\\Games",
      "name": "Scheduling Category", "type": "String", "value": "High", "padrao": { "value": "Medium" } } ] }
```

Não existe campo `presets` no tweak: **`presets.json` é a única fonte** (Manifest calcula `Presets` de cada tweak).

### 8.2 Outros arquivos

| arquivo | estrutura | observações |
|---|---|---|
| `presets.json` | `presets: [{id: seguro|gamer|extremo, nome, descricao, risco, revisar, destaque?, itens: [ids]}]` (exatamente 3) | `extremo.revisar` = true. Chaves: `preset.<id>.nome|descricao` (interface) |
| `apps.json` | `apps: [{id, nome, categoria, fonte: winget|msstore|url, url?, sha256?, site?, versao?, argumentos?, nota?}]` | `nome` é nome de marca, exibido como está. winget: `id` = ID do winget. msstore: `id` = ProductId (12 chars). url: `id` slug; com `url` exige `sha256`; sem `url` é só link do `site` (EXM). Categorias: `navegadores, jogos, dev, utilitarios, midia, ferramentas` (`categoria.app.<id>`). Defender Remover **não** entra |
| `gpu.json` | `nvidia.perfis: [{id, nome, descricao, arquivo: nvidia/<x>.nip, risco, resumo: [chaves]}]`, `amd.tweaks: [ids de tweaks.json]`, `amd.guia: [{id, secao, titulo, valor, porque}]` | AMD tweaks continuam aplicados pelo Engine |
| `scripts.json` | `scripts: [{id, arquivo: scripts/<x>.ps1|bat, nome?, descricao, nota?, comoDesfazer?, risco, reiniciar, reversivel, secao: scripts|manutencao, argumentos?, timeoutSeg?, requisitos?}]` | vários itens podem usar o mesmo arquivo com `argumentos` diferentes (`manutencao.ps1 -Acao X`) |
| `atalhos.json` | `atalhos: [{id, nome, icone: "E713", tipo: uri|comando, alvo, argumentos?, requisitos?}]` | uri: `ms-settings:...` ou `windowsdefender:`; comando: só nome de exe/msc/cpl do sistema (`control.exe` + `powercfg.cpl`, `perfmon.exe` + `/res`, `gpedit.msc` com `requisitos.edicao = Pro`) |
| `diagnostico.json` | `checagens: [{id, categoria: estabilidade|hardware|jogo|atualizacoes, titulo, porQueImporta, comoResolver, severidadeSeFalhar: atencao|conferir, tweaks: [ids], abrir: [{tipo: atalho|pagina, alvo}] (até 2), guia: <id>, custo: rapido|profundo, requerAdmin, timeoutSeg?}]` | seção 23. `tweaks` e atalhos precisam existir; `guia` é um arquivo de `config/guias` |
| `assets/tools/<x>/tool.json` | `{id, nome, versao, url (.zip), sha256, exe, licenca, licencaUrl?, site}` | D-006; binário nunca comitado |

### 8.3 Regras de validação em runtime (Manifest)

Para cada arquivo: JSON legível, `versao == 1`. Para cada item: campos obrigatórios presentes, enums válidos, id no padrão e único (duplicado → o segundo é ignorado), arquivos referenciados existem em `assets/` (e o caminho resolvido fica dentro de `assets/`), `reversivel` de ps1/bat exige `desfazer`, entrada de registro com `padrao`, chaves i18n existem (senão o item aparece com `[chave]` + AVISO, não é ignorado). Presets: ids de tweaks inexistentes são removidos com AVISO; itens `alto`, `experimental`, `avancado` ou com `opcoes` em `seguro`/`gamer` são removidos com AVISO (defesa em profundidade; o teste já impede). Item com `opcoes` não entra em preset nenhum.

### 8.4 Requisitos

`Test-AkariRequirement` avalia contra `SystemInfo` (seção 13.10). Item que não atende fica **oculto** da lista e dos presets (inclusive das contagens do card). O cabeçalho da categoria na tela Tweaks mostra "N ocultos" (`tweaks.ocultos.um|n`) com tooltip `tweaks.ocultos.titulo` + uma linha por item `tweaks.ocultos.item` ("Nome: motivo").

| requisito | atende quando | motivo (i18n) |
|---|---|---|
| `ramMinGB: n` | `RamGB >= n - 0.5` (tolerância do arredondamento do hardware) | `requisito.ramMinGB` |
| `edicao: "Pro"` | `EdicaoFamilia == 'Pro'` (Pro, Enterprise, Education, Pro Workstation) | `requisito.edicao.Pro` |
| `edicao: "Home"` | `EdicaoFamilia == 'Home'` (Core, CoreSingleLanguage...) | `requisito.edicao.Home` |
| `gpu: [..]` | alguma GPU do PC tem fabricante na lista | `requisito.gpu` (nomes `gpu.fabricante.*` unidos por `requisito.gpu.ou`) |
| `cpuHibrida: true/false` | `CpuHibrida` igual | `requisito.cpuHibrida.sim` / `.nao` |
| `buildMin: n` | `Build >= n` | `requisito.buildMin` |
| `notebook: true/false` | `Notebook` igual | `requisito.notebook.sim` / `.nao` |

Sem `SystemInfo` (ex.: testes) → tudo visível.

### 8.5 Contrato dos scripts de `assets/` (Migrador)

- `assets/tweaks/<id>.ps1` (aplicar), `<id>.undo.ps1` (desfazer), `<id>.detect.ps1` (detectar); `.bat`/`.cmd` para tipo bat. Helper compartilhado opcional `assets/tweaks/_akari.ps1` (dot-source com `. (Join-Path $PSScriptRoot '_akari.ps1')`), nunca referenciado no manifesto. Scripts da aba Scripts em `assets/scripts/`.
- `.ps1`: `#Requires -Version 5.1`, BOM + ASCII, `param([string]$Opcao)` quando o tweak tem `opcoes`. **Sem interação** (`Read-Host`, `pause`, `choice` proibidos), idempotente, não pega mutex (o app segura `Global\AKARI_V5`), não se auto-eleva (já roda elevado). Saída: linhas ASCII curtas via `Write-Output` (vão pro log como INFO). Código de saída: `0` = ok, `3010` = ok e exige reinício, outro = erro.
- `.bat`: `@echo off`, sem `pause`, `exit /b <código>` com a mesma convenção.
- `detect.ps1`: **somente leitura**, termina em < 2 s, sem `exit`. A **última linha** da saída é um destes: `aplicado`, `nao-aplicado`, `parcial`, `True` (= aplicado), `False` (= nao-aplicado), ou, em tweak com `opcoes`, o id da opção ativa / `nenhuma`. Qualquer outra coisa ou exceção = `desconhecido`.

---

## 9. Engine (aplicar / desfazer / detectar)

### 9.1 Estado de um tweak (`TweakState`)

`[pscustomobject]@{ Id; Estado; Fonte; OpcaoAtiva; Detalhes }`
- `Estado` ∈ `aplicado` | `nao-aplicado` | `parcial` | `desconhecido`
- `Fonte` ∈ `registro` | `servico` | `detect` | `historico` | `nenhuma`
- `OpcaoAtiva`: id da opção ativa (tweak com `opcoes`) ou `$null`
- `Detalhes`: string[] (diagnóstico curto por entrada, para log/tooltip)

Na UI o toggle de cada linha é **seleção** para a próxima ação (Aplicar / Desfazer selecionados); o estado detectado aparece como badge (`tweaks.estado.aplicado` / `.parcial`, tooltip `.dica`; `desconhecido` sem badge, tooltip `tweaks.estado.desconhecido.dica`; fonte `historico` usa `tweaks.estado.historico.dica`). Nada vem pré-selecionado, e item de risco alto nunca é selecionado automaticamente.

### 9.2 Resultado por item (`ItemResult`) e por lote (`BatchResult`)

```
ItemResult  = { Id; Nome (texto localizado); Prefixo; Acao ('aplicar'|'desfazer'|'restaurar'|'instalar'|'atualizar'|'desinstalar'|'script'|'gpu');
                Status ('ok'|'pulado'|'erro'|'simulado'); RequerReinicio (bool); Mensagens (string[] localizadas);
                Erro (string|$null); Opcao (string|$null); DuracaoMs (int) }
BatchResult = { Acao ('aplicar'|'desfazer'|'restaurar'|'apps-instalar'|'apps-atualizar'|'apps-desinstalar'|'script'|'gpu-importar');
                Preset; Origem; Total; Ok; Pulado; Erro; Simulado; RequerReinicio (nº de itens ok que exigem reinício);
                Cancelado (bool); Abortado (bool); MotivoAborto (string|$null);
                Status ('sucesso'|'parcial'|'erro'|'cancelado'|'simulado'); Itens (ItemResult[]);
                SessaoBackup (string|$null); PontoRestauracao ({Sequencia; Descricao}|$null); HistoricoId (string|$null) }
```

- `RequerReinicio` do item = `tweak.reiniciar -and Status -eq 'ok'` (ou código 3010).
- `Status` do lote: `Abortado` → `erro`; `Cancelado` → `cancelado`; todos `simulado`/`pulado` em `-DryRun` → `simulado`; `Erro == 0` → `sucesso`; `Ok == 0` → `erro`; senão `parcial`. `pulado` conta como sucesso.
- Mensagens de progresso do lote (`Send-AkariAsyncProgress -Data`): `{ Etapa = 'ponto'|'backup'|'item'|'itemFeito'|'fim'; Indice (1-based); Total; Id; Nome; Resultado (ItemResult, em itemFeito) }`.

### 9.3 Lote (`Invoke-AkariTweakBatch`)

1. Log `log.msg.aplicando` / `log.msg.desfazendo` (+ `log.msg.preset`).
2. Se `-CreateRestorePoint` → `New-AkariRestorePoint` (seção 10). Ponto novo → segue. Sem ponto novo mas já existem pontos → AVISO `log.msg.ponto.existente` e segue. Falhou e não existe nenhum ponto → **aborta** (`Abortado`, nada aplicado). Desmarcado → INFO `log.msg.ponto.pulado`.
3. `New-AkariBackupSession -Tipo aplicacao|desfazer`. Se `settings.backupRegistro`: `Export-AkariRegistryKey` de cada chave (sem repetir) das entradas registry/regfile dos itens, **antes** de mudar qualquer coisa (falha de export = AVISO, não aborta).
4. Ordem: aplicar na ordem do manifesto; desfazer na ordem **inversa**. Antes de cada item: `Test-AkariAsyncCancel` (cancelado → para; o item atual sempre termina).
5. Por item: detecta o estado (se detectável). Aplicar item já `aplicado` (ou opção já ativa) → `pulado` (`log.msg.item.pulado`). Desfazer item `nao-aplicado` → `pulado` (`log.msg.item.padrao`). Desfazer item com `reversivel = false` → `pulado` (`log.msg.item.semDesfazer`). Senão grava o estado anterior na sessão (falha ao gravar o backup = item `erro`, **não aplica**), executa, confere.
6. Fim: `Save-AkariBackupSession`, `Add-AkariHistoryEntry`, log `log.msg.resumo.aplicar|desfazer` (AVISO se houve erro, OK senão) e `log.msg.historico`.

### 9.4 Regras por tipo

| tipo | aplicar | desfazer | detectar | backup |
|---|---|---|---|---|
| `registry` | por entrada: cria a chave se faltar, grava (`Set-AkariRegistryValue`) e relê; entrada `remover` apaga o valor. Divergência na releitura = erro (`log.msg.reg.conferencia`) | por entrada: valor anterior da última sessão `aplicacao` deste tweak (`Get-AkariBackupValue`): existia → regrava tipo/valor; não existia → apaga o valor e, se a chave não existia e ficou vazia, apaga a chave. Sem backup → `padrao` (`value` → grava; `ausente` → apaga) + INFO `log.msg.item.semBackup` | compara cada entrada com o valor atual: todas batem → `aplicado`; nenhuma → `nao-aplicado`; algumas → `parcial`. Entrada `remover` bate quando o valor não existe | `{path, name, chaveExistia, existia, type, value}` por entrada |
| `regfile` | parseia o `.reg` (chaves `[...]`, `[-...]`, valores `"x"=dword:`, `hex(b):` QWord, `hex(2):` ExpandString, `hex(7):` MultiString, `hex:` Binary, strings, `=-` remoção) em entradas equivalentes às de registry; backup por valor; `reg.exe import <arquivo>`; relê | igual a registry (restauração por valor). Sem backup: `desfazer` (.reg) se existir, senão `padrao` não existe → item `erro` com mensagem | `detect` se houver; senão compara as entradas parseadas | igual a registry + `reg export` das chaves |
| `ps1` | `powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File <aplicar> [-Opcao <id>]` (processo separado, timeout `timeoutSeg`) | `-File <desfazer>` | `detect` **no próprio worker** (`& <detect>`), protocolo da seção 8.5. Sem `detect` → `desconhecido` | `opcaoAnterior` (saída do detect) |
| `bat` | `<SystemDirectory>\cmd.exe /d /c ""<aplicar>""` | `<desfazer>` | `detect` (.ps1) se houver; senão `historico` (`Get-AkariHistoryState`) ou `desconhecido` | — |
| `service` | por serviço: inexistente → mensagem `log.msg.svc.inexistente` e segue; grava startup/rodando anteriores; `Set-Service -StartupType` (AutomaticDelayed via `sc.exe config <n> start= delayed-auto`); `parar` → `Stop-Service -Force` | startup anterior do backup (ou `padrao`); se rodava antes, `Start-Service` | todos os existentes com o startup alvo → `aplicado`; nenhum → `nao-aplicado`; alguns → `parcial`; nenhum existe → `desconhecido` | `{nome, existia, startup, rodando}` |

Execução de processos (`Invoke-AkariProcess`): `System.Diagnostics.Process` com stdout/stderr redirecionados, `StandardOutputEncoding` = página OEM do sistema (`[Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)`), cada linha vai pro log como INFO com o prefixo; timeout → `Kill()` + `log.msg.script.timeout` + erro; código ≠ 0/3010 → erro `log.msg.script.codigo`. PowerShell filho sempre `<SystemDirectory>\WindowsPowerShell\v1.0\powershell.exe` (`[Environment]::SystemDirectory`).

Registro: use a API .NET `[Microsoft.Win32.RegistryKey]::OpenBaseKey(LocalMachine|CurrentUser, Registry64)` (tipos exatos, sem redirecionamento WOW64, sem as manias do provider). DWord > 2147483647 é gravado com o mesmo padrão de bits em Int32 e comparado como UInt32 (o pack V2 documentou o bug do `0xFFFFFFFF`). String/ExpandString: comparação `OrdinalIgnoreCase`; ExpandString lido com `DoNotExpandEnvironmentNames`; MultiString: mesma quantidade e itens iguais (`OrdinalIgnoreCase`); Binary: bytes iguais; tipo diferente = diferente.

`Get-AkariUndoAllCandidate` ("Desfazer tudo"): tweaks visíveis, `reversivel`, com estado `aplicado`/`parcial`, ou `desconhecido` com `Get-AkariHistoryState = 'aplicado'`. Os que não têm `Get-AkariHistoryState = 'aplicado'` vêm desmarcados na confirmação (`Show-AkariConfirmApply -Unchecked`): o Akari não aplicou, e desfazer levaria uma escolha do dono do PC ao padrão do Windows.

Testes do Engine: **somente** em `HKCU:\Software\AkariTest` (criada e apagada pelo teste) e com `Mock` de `Get-Service`/`Set-Service`/`Start-Process`/`Checkpoint-Computer` etc. Nunca HKLM.

---

## 10. Backup e ponto de restauração

### 10.1 Protocolo do ponto de restauração (`New-AkariRestorePoint`)

1. Política `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore` com `DisableSR = 1` ou `DisableConfig = 1` → **não mexe na política**; devolve `Ok = $false; BloqueadoPorPolitica = $true` + AVISO `log.msg.ponto.politica`.
2. `Get-AkariSystemProtection`: se a proteção do disco do sistema estiver desligada → `Enable-ComputerRestore -Drive "$env:SystemDrive\"` + INFO `log.msg.ponto.protecaoAtivada`.
3. Lê o valor original de `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore\SystemRestorePointCreationFrequency` (pode não existir) e grava `0` (DWord) — sem isso o Windows só cria 1 ponto a cada 24 h.
4. Conta os pontos (`Get-ComputerRestorePoint`), `Checkpoint-Computer -Description <d> -RestorePointType MODIFY_SETTINGS` (5-15 s; só no worker).
5. `finally`: devolve o valor original da frequência (ou remove, se não existia).
6. Ponto novo → `Ok = $true; Sequencia = n` + OK `log.msg.ponto.criado`. Nenhum novo mas há anteriores → `Ok = $false; JaExistiam = $true`. Nenhum → `Ok = $false` + ERRO `log.msg.ponto.falhou`.
- Descrição: `backup.ponto.descricao.aplicar|desfazer` (com Count) ou `.manual` — sempre começa com "Akari · " (é assim que `CriadoPeloAkari` é reconhecido).
- Não redimensiona o shadow storage (o pack V2 fazia `vssadmin resize`; mudar configuração de disco não é pedido).
- Restaurar um ponto do sistema na UI abre `rstrui.exe` (assistente do Windows); o app **nunca** chama `Restore-Computer` (reinicia na hora, sem volta).

### 10.2 Sessões de backup

- Tipos: `aplicacao` (antes de aplicar), `desfazer` (antes de desfazer: permite "voltar o desfazer" pela linha do tempo), `restauracao` (antes de restaurar outra sessão), `manual` ("Só backup do registro": exporta todas as chaves que o manifesto toca), `gpu` (perfil NVIDIA exportado antes de importar).
- O estado anterior em `session.json` é **sempre** salvo (o desfazer depende dele). Os `.reg` exportados são para recuperação manual e para sessões `manual` (restaurar uma sessão manual = `reg import` de cada `.reg`).
- Uma sessão vazia (nada mudou) não grava pasta.
- `Restore-AkariBackupSession`: cria antes uma sessão `restauracao` com os valores atuais, restaura cada valor/serviço gravado (ordem inversa), `tipo gpu` → `Import-AkariNvidiaProfile` do `.nip` da sessão; registra no histórico `acao = 'restaurar'`.
- Linha do tempo da tela Backup = sessões (`Get-AkariBackupSession`) + pontos do sistema (`Get-AkariRestorePoint`), agrupados por dia.

---

## 11. Async (runspaces sem scriptblock cross-thread)

**Decisão (registrar):** a spec fala em `Dispatcher.Invoke`; aqui o worker nunca toca a UI nem invoca scriptblock de outro runspace. Ele só escreve **dados** numa `ConcurrentQueue` dentro de `$AkariSync` (`[hashtable]::Synchronized`). Um `DispatcherTimer` de 75 ms no thread da UI drena a fila e chama `OnProgress`/`OnDone` **no runspace da UI**. Resultado equivalente (UI só atualizada no thread dela) sem o risco de scriptblock ligado ao runspace errado.

`$AkariSync` (criado por `Initialize-AkariAsync`):

| chave | tipo | uso |
|---|---|---|
| `Queue` | `Collections.Concurrent.ConcurrentQueue[object]` | mensagens worker → UI |
| `Cancel` | `Collections.Concurrent.ConcurrentDictionary[string,bool]` | pedido de cancelamento por job |
| `ModulePaths` | string[] | módulos que o worker carrega (seção 1, sem Backdrop) |
| `AppRoot`, `DataRoot`, `Language` | string | contexto do worker |
| `DryRun`, `NoElevate` | bool | seção 19 |
| `LogLock` | object | lock do arquivo de log |

Mensagem na fila: `[pscustomobject]@{ JobId; Kind = 'progress'|'log'|'done'; Data; Status; Output; Error; DurationMs }`.

Worker: script montado **como texto**: preâmbulo fixo + `$ScriptBlock.ToString()` do usuário, executado com `PowerShell.AddScript($texto)` + `AddParameter('AkariSync'|'JobId'|'JobName'|'Arguments'|'UserCode')`. O preâmbulo:
1. carrega os módulos uma vez por runspace do pool (guarda: `Get-Command Write-AkariLog -ErrorAction SilentlyContinue`);
2. `Initialize-AkariPath -AppRoot -DataRoot -NoCreate`, `Initialize-AkariRuntime -DryRun -NoElevate`, `Initialize-AkariLog -Sync $AkariSync -Worker`, `Initialize-AkariI18n -Language $AkariSync.Language`;
3. `$Job = [pscustomobject]@{ Id; Name; Sync = $AkariSync }`;
4. `$sb = [scriptblock]::Create($UserCode)` (criado **no** worker) e `& $sb -Job $Job -Arguments $Arguments` dentro de `try/catch`; no fim enfileira `Kind = 'done'` com `Status` = `Failed` (exceção, também logada como ERRO), `Canceled` (cancelamento pedido) ou `Completed`, e `Output` = saída do corpo.

O corpo do usuário declara `param($Job, $Arguments)` e é **autocontido**: sem variáveis da UI (não existe `$using:`), só funções do core e `$Arguments`. `Arguments` e a saída são **dados puros** (string, número, bool, hashtable, array, PSCustomObject só com NoteProperty) — nunca scriptblock nem objeto WPF.

Handle (UI): `[pscustomobject]@{ Id; Name; Exclusive; StartedAt; State ('Running'|'Completed'|'Failed'|'Canceled'); Result }`. `OnProgress` recebe `param($Data, $Handle)`; `OnDone` recebe `param($Result, $Handle)` com `Result = { Id; Name; Status; Output (object[]); Error; DurationMs }`. Se o `IAsyncResult` terminar sem mensagem `done` (runspace quebrado), o pump sintetiza `Failed`.

`-Exclusive`: só um job exclusivo por vez (aplicar, desfazer, restaurar, apps, script, gpu, ponto, backup manual). Se já houver → lança `AkariBusy` (a UI mostra `erro.ocupado`). `history.json` só é gravado por jobs exclusivos.

O sampler de estatísticas é um job de longa duração no mesmo esquema (laço de 1 s com `Send-AkariAsyncProgress` até `Test-AkariAsyncCancel`).

---

## 12. Binding (`Akari.BindableItem`) e objetos de linha

### 12.1 Tipo C#

Compilado por `Add-AkariType` (`Native.ps1`) e carregado do cache nas aberturas seguintes:

```csharp
namespace Akari {
  public sealed class BindableItem : System.ComponentModel.INotifyPropertyChanged {
    public event System.ComponentModel.PropertyChangedEventHandler PropertyChanged;
    public object this[string name] { get; set; }   // get: null se ausente; set = Set(name, value)
    public void Set(string name, object value);      // desembrulha PSObject (exceto PSCustomObject); se Equals(antigo, novo) não faz nada;
                                                     // senão grava e dispara PropertyChanged("Item[]") e PropertyChanged(name)
    public bool Has(string name);
    public string[] Names { get; }
  }
}
```

XAML: `{Binding [Nome]}`, `{Binding [Selecionado], Mode=TwoWay}`, gatilhos `<DataTrigger Binding="{Binding [Risco]}" Value="alto">`. Coleções: `System.Collections.ObjectModel.ObservableCollection[object]` (só modificadas no thread da UI). Filtro: `[System.Windows.Data.CollectionViewSource]::GetDefaultView($col).Filter = [Predicate[object]]{ param($i) ... }` + `.Refresh()` (busca com debounce de 150 ms). Lista de tweaks: `ListBox`/`ItemsControl` com `VirtualizingStackPanel` (`VirtualizationMode=Recycling`, `ScrollViewer.CanContentScroll=True`). Reagir a mudanças (ex.: contagem do rodapé): `$item.add_PropertyChanged({ ... })` criado na UI.

Criação: `New-AkariBindableItem -Property @{ Id = 'x'; Nome = '...' }` (objeto cru, sem PSObject).

### 12.2 Propriedades por tipo de linha

Texto = já localizado. "ref" = objeto de origem guardado para o PS (não é ligado em XAML).

| Linha | Propriedades |
|---|---|
| **TweakRow** | `Id`, `Nome`, `Descricao`, `OQueMuda`, `ComoDesfazer`, `Categoria` (id), `CategoriaNome`, `Tipo`, `TipoTag` (`reg`/`ps1`/`bat`/`svc`), `Risco` (`baixo`/`medio`/`alto`), `RiscoRotulo` ("Baixo"), `RequerReinicio`, `Reversivel`, `Experimental`, `Avancado`, `Estado` (seção 9.1 + `detectando`), `EstadoRotulo`, `EstadoDica`, `Selecionado` (TwoWay), `Expandido` (bool), `TemOpcoes`, `Opcoes` (ObservableCollection de OptionRow), `OpcaoSelecionada` (id, TwoWay), `OpcaoAtiva` (id), `OpcaoAtivaNome`, `Busca` (texto normalizado), `Tweak` (ref) |
| **OptionRow** | `Id`, `Nome` |
| **CategoryChip** | `Id`, `Nome`, `Contagem` (visíveis), `Selecionado`, `Ocultos` (int), `OcultosDica` (texto multilinha) |
| **PresetCard** | `Id`, `Nome`, `Descricao`, `Risco`, `RiscoRotuloLongo` ("Risco baixo"), `Resumo` ("38 itens · sem reinício"), `Revisar` (bool), `BotaoRotulo` (Aplicar/Revisar), `Destaque` (bool), `Habilitado` (bool), `Itens` (ref: tweaks visíveis) |
| **AppRow** | `Id`, `Nome`, `Monograma` (2 primeiros alfanuméricos), `Categoria`, `CategoriaNome`, `Fonte`, `Status` (`instalado`/`disponivel`/`atualizacao`/`site`/`verificando`/`instalando`/`erro`), `StatusRotulo`, `VersaoInstalada`, `VersaoDisponivel`, `Selecionado` (TwoWay), `Selecionavel` (false em site-only), `Site`, `Nota`, `Busca`, `App` (ref) |
| **NvidiaProfileRow** | `Id`, `Nome`, `Descricao`, `Arquivo` (nome do arquivo), `Risco`, `RiscoRotulo`, `Chips` (string[]), `Ativo` (bool), `BotaoRotulo` (Importar/Reimportar), `Perfil` (ref) |
| **AmdGuideItem** | `Id`, `Secao`, `Titulo`, `Valor`, `Porque`, `Feito` (TwoWay → `gpu.amdGuiaFeitos`) |
| **ScriptRow** | `Id`, `Arquivo` (nome), `Titulo` (`nome` ou arquivo), `Descricao`, `Nota` (montada), `Risco`, `RiscoRotulo`, `RiscoRotuloLongo`, `Tipo` (`ps1`/`bat`), `Argumentos` (texto), `Reiniciar`, `Reversivel`, `Secao`, `Linhas` (int), `Selecionado`, `Script` (ref) |
| **CodeLine** | `Numero`, `Texto`, `Classe` (`comentario`/`eco`/`comando`/`texto`) |
| **AtalhoRow** | `Id`, `Nome`, `Icone` (caractere do glifo), `Atalho` (ref) |
| **BackupDayGroup** | `Dia` (DateTime), `DiaRotulo` (caixa alta), `Itens` (ObservableCollection de BackupEntry) |
| **BackupEntry** | `Id`, `Tipo` (`ponto`/`registro`/`gpu`), `TipoRotulo`, `Hora`, `Titulo`, `Meta`, `Data`, `Destaque` (bolinha cheia = ponto), `Restauravel`, `Removivel`, `Sequencia` (pontos), `SessaoId` (sessões) |
| **LogEntry** | `Hora`, `Nivel` (`INFO`/`OK`/`AVISO`/`ERRO`), `NivelRotulo`, `Prefixo`, `Simulado` (bool), `Mensagem`, `Texto` (linha completa) |
| **LogLevelChip** | `Nivel` (`all`/`INFO`/...), `Rotulo`, `Contagem`, `Selecionado` |
| **ConfirmGroup** | `Risco`, `Rotulo` ("Risco alto · 2"), `Itens` (ConfirmItem) |
| **ConfirmItem** | `Id`, `Nome`, `Risco`, `RiscoRotulo`, `RequerReinicio`, `Marcado` (TwoWay), `Item` (ref) |
| **ResultItem** | `Nome`, `Prefixo`, `Mensagem` |

---

## 13. API pública de `src/core`

Assinaturas exatas (nome, parâmetros, retorno). Todas com `[CmdletBinding()]`; `(SP)` = `SupportsShouldProcess`. Parâmetros entre `[]` são opcionais. Funções privadas podem existir (prefixo `Get-AkariInternal...` não é exigido; só não documente como públicas).

### 13.1 `Native.ps1` (Core)

```
Add-AkariType -Name <string ^[A-Za-z][A-Za-z0-9]*$> -TypeDefinition <string> -TypeName <string>
              [-ReferencedAssemblies <string[]>] [-CacheRoot <string>]                       -> [type]
    Se TypeName já existe, devolve. Hash = 12 primeiros hex de SHA256(TypeDefinition|assemblies|versão do PS|CLR).
    DLL = <CacheRoot ou Get-AkariPath Cache>\<Name>_<hash>.dll: existe -> Add-Type -LiteralPath; senão
    Add-Type -OutputAssembly <tmp> -OutputType Library, move, carrega. DLLs antigas do mesmo Name são apagadas.
    Cache inacessível -> Add-Type em memória (sem falhar).
Initialize-AkariNativeType                                                                    -> void   (BindableItem)
New-AkariBindableItem [-Property <hashtable>]                                                 -> [Akari.BindableItem]
```

### 13.2 `Settings.ps1` (Core)

```
Initialize-AkariPath -AppRoot <string> [-DataRoot <string>] [-NoCreate]                       -> void
    DataRoot: parâmetro > $env:AKARI_DATA_ROOT > "$env:ProgramData\Akari". Cria backups, logs, app, tools (sem -NoCreate).
Get-AkariPath -Name <AppRoot|Src|Config|Schema|I18n|Assets|DataRoot|Settings|Stats|History|Backups|Logs|App|Tools|Cache> -> [string]
Initialize-AkariRuntime [-DryRun] [-NoElevate]                                                -> void
Get-AkariRuntime                                                                               -> { DryRun; NoElevate; Admin (bool) }
Test-AkariAdmin                                                                                -> [bool]
Get-AkariAppInfo  -> { Versao='5.0.0'; Canal='estavel'; RepoOwner='KhadaRyuuku'; RepoNome='akari';
                       RepoUrl; ReleasesApi='https://api.github.com/repos/KhadaRyuuku/akari/releases/latest';
                       DiscordUrl='https://discord.gg/swhW4H7npy'; GitHubUrl='https://github.com/KhadaRyuuku';
                       WinUtilUrl='https://christitus.com/win'; AppInstallerStoreUri='ms-windows-store://pdp/?ProductId=9NBLGGH4NNS1' }
Read-AkariJson -Path <string>                                                                  -> [object] (lança com o caminho na mensagem)
Write-AkariJson -Path <string> -InputObject <object> [-Depth <int>=10]          (SP)          -> void (atômico, UTF-8 sem BOM)
Get-AkariDefaultSetting                                                                        -> [pscustomobject] (seção 5)
Get-AkariSetting [-Name <string>]                                                              -> objeto completo ou o valor ('gpu.amdGuiaFeitos' aceita caminho com ponto)
Set-AkariSetting -Name <string> -Value <object>                                 (SP)          -> void (atualiza o cache e salva)
Save-AkariSetting [-Settings <object>]                                          (SP)          -> void
```

### 13.3 `Log.ps1` (Core)

```
Initialize-AkariLog [-Sync <hashtable>] [-Worker] [-RetentionDays <int>=30]                   -> void
    UI: cria a coleção em memória, abre logs\akari_yyyyMMdd.log, guarda o início da sessão, apaga logs antigos.
    Worker: sem coleção; grava no arquivo e enfileira Kind='log' (Data = LogEntry como PSCustomObject).
Write-AkariLog -Level <INFO|OK|AVISO|ERRO> -Message <string> [-Prefix <reg|ps1|bat|svc|app|winget|gpu>] [-Simulado] -> void
Add-AkariLogEntry -Entry <object>                                                             -> void (pump: entrada vinda do worker, só memória)
Get-AkariLogEntry                                                                              -> ObservableCollection[object] de LogEntry (UI)
Get-AkariLogText [-Level <string[]>]                                                          -> [string] (linhas CRLF)
Export-AkariLog -Path <string> [-Level <string[]>]                                            -> void (UTF-8 com BOM)
Get-AkariLogFile                                                                               -> [string]
Get-AkariLogSessionStart                                                                       -> [datetime]
ConvertFrom-AkariLogLine -Line <string>                                                        -> { Hora; Nivel; Prefixo; Simulado; Mensagem } | $null
```

### 13.4 `I18n.ps1` (Core)

```
Initialize-AkariI18n -Language <pt-BR|en> [-I18nRoot <string>]                                -> void
Get-AkariText -Key <string> [-Arguments <object[]>] [-Count <int>]                            -> [string]
Test-AkariTextKey -Key <string>                                                                -> [bool]
Get-AkariLanguage [-ListAvailable]                                                             -> 'pt-BR' | { Codigo; Nome }[]
Get-AkariCulture                                                                               -> [Globalization.CultureInfo]
New-AkariI18nDictionary                                                                        -> [Windows.ResourceDictionary] (System.String crus; só UI)
Format-AkariNumber -Value <double> [-Decimals <int>=1]                                         -> [string]  ("2,9")
Format-AkariBytes -Bytes <long>                                                                -> [string]  ("312 KB", "1,2 MB")
Format-AkariDate -Date <datetime> -Format <hora|horaSegundos|dataCurta|dataCompleta|dia>       -> [string]
Format-AkariRelativeTime -Date <datetime> [-Now <datetime>]                                    -> [string]  ("há 2 dias")
```

### 13.5 `Manifest.ps1` (Core)

```
Import-AkariManifest [-SystemInfo <object>] [-ConfigRoot <string>]                             -> Manifest (e guarda em cache)
Get-AkariManifest                                                                              -> Manifest (lança se não importado)
Get-AkariTweak -Id <string>                                                                    -> tweak | $null
Get-AkariPresetItem -PresetId <seguro|gamer|extremo>                                           -> tweak[] (visíveis, ordem do manifesto)
Test-AkariRequirement -Requisitos <object> [-SystemInfo <object>]                              -> { Atende (bool); Motivos (string[] localizados) }
Resolve-AkariAssetPath -RelativePath <string>                                                  -> [string] caminho completo (lança se sair de assets/)

Manifest = { Tweaks (todos os válidos, ordem do manifesto, com NoteProperties calculadas Prefixo, Presets (string[]), Visivel, Motivos);
             Categorias (string[]: ordem do schema, só as que têm tweak visível);
             Presets (itens de presets.json + ItensVisiveis (string[]), RequerReinicio (bool));
             Apps; Gpu; Scripts (com Visivel/Motivos); Atalhos (com Visivel/Motivos);
             Avisos (string[]); Carregado (datetime) }
```
Os objetos do manifesto são PSCustomObject do `ConvertFrom-Json` (campos com os nomes do JSON) + NoteProperties; podem ir para o worker em `-Arguments`.

### 13.6 `Backup.ps1` (Core)

```
Get-AkariSystemProtection [-Drive <string>=$env:SystemDrive]                                   -> { Drive; Habilitada (bool|$null); UsadoGB; MaximoGB; Percentual }
Enable-AkariSystemProtection [-Drive <string>]                                  (SP)           -> [bool]
New-AkariRestorePoint -Description <string>                                     (SP)           -> { Ok; Sequencia; Descricao; JaExistiam; BloqueadoPorPolitica; Erro; Simulado }
Get-AkariRestorePoint                                                                          -> { Sequencia; Descricao; Data; CriadoPeloAkari }[]
Remove-AkariRestorePoint -Sequencia <int>                                       (SP)           -> [bool]  (SRRemoveRestorePoint de srclient.dll via Add-AkariType 'AkariSrClient')
New-AkariBackupSession -Tipo <aplicacao|desfazer|restauracao|manual|gpu> [-Preset <string>] [-Origem <string>] (SP) -> Session (memória; pasta criada na 1a escrita)
Add-AkariBackupRegistryValue -Session <object> -TweakId <string> -TipoTweak <string> -Path <string> -Name <string> -> void (1 vez por path+name)
Add-AkariBackupService -Session <object> -TweakId <string> -TipoTweak <string> -Name <string>  -> void
Add-AkariBackupOption -Session <object> -TweakId <string> -OpcaoAnterior <string>              -> void
Export-AkariRegistryKey -Session <object> -Key <string>                                        -> 'NNN.reg' | $null (chave inexistente; sem repetir)
Save-AkariBackupSession -Session <object> [-HistoryId <string>] [-RestorePoint <object>] (SP)  -> id | $null (sessão vazia não grava)
Get-AkariBackupSession [-Id <string>]
    sem -Id -> resumos { Id; Data; Tipo; Preset; Origem; QtdItens; QtdValores; QtdChaves; Chaves (string[] curtas); TamanhoBytes; Caminho; PontoRestauracao }
    com -Id -> sessão completa (schema backup-session)
Get-AkariBackupValue -TweakId <string> -Path <string> -Name <string>                           -> valorRegistro | $null (sessão 'aplicacao' mais recente)
Get-AkariBackupServiceState -TweakId <string> -Name <string>                                   -> estadoServico | $null
Get-AkariBackupOption -TweakId <string>                                                        -> [string] | $null
Restore-AkariBackupSession -Id <string> [-Job <object>]                         (SP)           -> BatchResult (Acao 'restaurar')
Remove-AkariBackupSession -Id <string>                                          (SP)           -> void
New-AkariManualRegistryBackup [-Job <object>]                                   (SP)           -> id da sessão
Get-AkariHistory [-Last <int>]                                                                 -> entradas (antiga -> nova)
Add-AkariHistoryEntry -Entry <object>                                           (só jobs exclusivos) -> id
Get-AkariLastApply                                                                             -> entrada | $null (última 'aplicar' com resumo.ok > 0)
Get-AkariHistoryState -TweakId <string>                                                        -> 'aplicado' | 'nao-aplicado' | $null
```

### 13.7 `Engine.ps1` (Core)

```
Get-AkariTweakState -Tweak <object[]> [-Job <object>]                                         -> TweakState[]
Invoke-AkariTweak -Tweak <object> -Action <Apply|Undo> -Session <object> [-Opcao <string>] [-Job <object>] (SP) -> ItemResult
Invoke-AkariTweakBatch -Tweak <object[]> -Action <Apply|Undo> [-Opcoes <hashtable id->opcao>] [-CreateRestorePoint]
                       [-Preset <seguro|gamer|extremo>] [-Origem <painel|tweaks|backup|gpu>] [-Job <object>] (SP) -> BatchResult
Get-AkariUndoAllCandidate [-Job <object>]                                                      -> tweak[]
Invoke-AkariScript -Script <object> [-Job <object>]                             (SP)           -> ItemResult (itens de scripts.json; histórico 'script')
Invoke-AkariProcess -FilePath <string> [-ArgumentList <string[]>] [-TimeoutSeconds <int>=300] [-Prefix <string>] [-Job <object>]
                                                                                               -> { ExitCode; Saida (string[]); TimedOut }
Get-AkariRegistryValue -Path <string> -Name <string>                                           -> { Existe; ChaveExiste; Tipo; Valor }
Set-AkariRegistryValue -Path <string> -Name <string> -Type <string> -Value <object> (SP)        -> { Ok; Lido }
Remove-AkariRegistryValue -Path <string> -Name <string> [-RemoveEmptyKey]       (SP)           -> [bool]
Test-AkariRegistryValue -Path <string> -Name <string> -Type <string> -Value <object>           -> [bool] (regras da seção 9.4)
ConvertTo-AkariRegistryData -Type <string> -Value <object>                                     -> valor .NET (int/long/string/string[]/byte[])
ConvertFrom-AkariRegFile -Path <string>                                                        -> entradas no formato de registry[] (+ Chaves string[])
Get-AkariServiceState -Name <string>                                                           -> { Existe; Startup; Rodando }
Set-AkariServiceStartup -Name <string> -Startup <string> [-Stop] [-StartIfWasRunning]  (SP)    -> { Ok; Depois }
```

### 13.8 `Async.ps1` (Core)

```
Initialize-AkariAsync -ModulePath <string[]> -AppRoot <string> -DataRoot <string> -Language <string>
                      [-MaxRunspaces <int>=4] [-NoDispatcher]                                  -> [hashtable] $AkariSync
Invoke-AkariAsync -Name <string> -ScriptBlock <scriptblock> [-Arguments <hashtable>]
                  [-OnProgress <scriptblock>] [-OnDone <scriptblock>] [-Exclusive]             -> Handle
Send-AkariAsyncProgress -Job <object> -Data <object>                           (worker)       -> void
Test-AkariAsyncCancel -Job <object>                                            (worker)       -> [bool]
Stop-AkariAsync -Handle <object> [-Force]                                      (SP)           -> void (cooperativo; -Force = PowerShell.Stop())
Wait-AkariAsync -Handle <object> [-TimeoutSeconds <int>=60]                                    -> Result (bombeia a fila; testes e encerramento)
Invoke-AkariAsyncPump                                                                          -> void (o DispatcherTimer chama; público para testes)
Get-AkariAsyncJob [-Name <string>] [-Running]                                                  -> Handle[]
Test-AkariBusy                                                                                 -> [bool]
Stop-AkariAsyncAll [-TimeoutSeconds <int>=5]                                   (SP)           -> void
```
`-NoDispatcher`: sem `DispatcherTimer` (testes chamam `Invoke-AkariAsyncPump`/`Wait-AkariAsync`).

### 13.9 `Net.ps1` (Integrações)

```
Invoke-AkariDownload -Url <string https> -Destination <string> [-Sha256 <string>] [-Job <object>] (SP)
                                                                                               -> { Ok; Caminho; Sha256; Erro }
    TLS 1.2 ([Net.ServicePointManager]::SecurityProtocol), arquivo temporário, SHA256 conferido; diferente -> apaga + ERRO log.msg.download.hashErro.
    User-Agent genérico 'akari-optimizer'. Nunca executa nada.
Get-AkariFileHash -Path <string>                                                               -> [string] (hex minúsculo)
Get-AkariLatestRelease                                                                         -> { Versao; Tag; Url; Publicado; ZipUrl; Erro }
Test-AkariUpdate                                                                               -> { Disponivel; Atual; Nova; Erro }
Start-AkariUpdate                                                               (SP)           -> void (abre PowerShell elevado com o comando do bootstrap e pede para o app fechar)
```

### 13.10 `Stats.ps1` (Integrações)

```
Get-AkariSystemInfo [-Refresh]                                                                 -> SystemInfo (cache em memória)
Get-AkariLiveSample                                                                            -> { Data; CpuPct; RamUsadaGB; RamTotalGB; RamPct; Processos; Threads }
Start-AkariStatsSampler -OnSample <scriptblock> [-IntervalMs <int>=1000]        (SP)           -> Handle (OnSample(LiveSample) no thread da UI)
Stop-AkariStatsSampler                                                          (SP)           -> void
Invoke-AkariIdleSnapshot [-Job <object>] [-IdleSeconds <int>=30] [-Samples <int>=10] [-MaxWaitSeconds <int>=180]
                                                                                               -> { Ok; Snapshot; Motivo ('naoOcioso'|'cancelado'|$null) }
    Ocioso = CPU < 20% por IdleSeconds seguidos (reinicia a contagem se passar); depois a média de Samples amostras de 1 s
    (RAM usada, processos, serviços rodando). Progresso: { Fase='aguardando'; Restante } / { Fase='amostrando'; Amostra; Total }.
Save-AkariStatsSnapshot -Snapshot <object> -Rotulo <antes|depois> [-Preset <string>] (SP)      -> id
Get-AkariStatsComparison                                                                       -> { Antes; Depois; ProximoRotulo ('antes'|'depois'); SugerirDepois (bool) }
    ProximoRotulo = 'depois' se existe 'antes', a última aplicação (history) é posterior a ele e o PC reiniciou depois da
    aplicação (LastBootUpTime); senão 'antes' (refaz a base). Depois exibido = 'depois' mais recente posterior ao 'antes'.
Get-AkariRunningServiceCount                                                                   -> [int]

SystemInfo = { CpuNome; Nucleos; Threads; CpuHibrida; CpuFabricante ('intel'|'amd'|'outro');
               Gpus ({ Nome; Fabricante ('nvidia'|'amd'|'intel'|'outro'); VramGB; Driver }[]); GpuFabricantes (string[]); GpuPrincipal;
               RamGB; RamTipo ('DDR4'|...|$null); RamMTs; Pentes;
               WindowsNome ('Windows 11 Pro'); WindowsProduto ('11 Pro'); Edicao; EdicaoFamilia ('Pro'|'Home'); Build; DisplayVersion ('24H2');
               Notebook; DiscoSistema ('C:'); DiscoTipo ('NVMe'|'SSD'|'HD'|$null); DiscoModelo; DiscoTamanhoGB; DiscoLivreGB;
               PowerShell; Coletado }
```
Detecção (reaproveitar `legacy/_scripts/detector.ps1` e `_comum.ps1`): CPU híbrida = Intel com `LogicalProcessors > Cores` e `< 2*Cores`, ou nome `12th..19th Gen|Core Ultra`; notebook = bateria ou `ChassisTypes` em 8,9,10,14,31,32; VRAM real de `HardwareInformation.qwMemorySize` na classe `{4d36e968-...}` (WMI satura em 4 GB); edição por `EditionID` (`Core*` → Home; `Professional*`, `Enterprise*`, `Education*` → Pro); fabricante AMD por `ProviderName` ancorado (`^(Advanced Micro Devices|ATI Technologies|AMD)`: "ATI" solto casa em "CorporATIon"). CPU ao vivo: `PerformanceCounter('Processor','% Processor Time','_Total')` mantido vivo no sampler (a 1a leitura é 0); RAM: `Microsoft.VisualBasic.Devices.ComputerInfo`.

### 13.11 `Winget.ps1` (Integrações)

```
Test-AkariWinget                                                                               -> { Disponivel; Versao; Caminho }
Get-AkariAppStatus -App <object[]> [-Job <object>]                                             -> { Id; Status ('instalado'|'disponivel'|'atualizacao'|'site'|'desconhecido'); VersaoInstalada; VersaoDisponivel }[]
Install-AkariApp -App <object> [-Job <object>]                                  (SP)           -> ItemResult (Prefixo 'winget' ou 'app')
Update-AkariApp -App <object> [-Job <object>]                                   (SP)           -> ItemResult
Uninstall-AkariApp -App <object> [-Job <object>]                                (SP)           -> ItemResult
Invoke-AkariAppBatch -App <object[]> -Action <Install|Update|Uninstall> [-Job <object>] (SP)    -> BatchResult (histórico apps-*; sem sessão de backup)
Open-AkariAppInstallerStore                                                                    -> void
```
Comandos: `winget install --id <id> -e --silent --accept-source-agreements --accept-package-agreements --disable-interactivity` (msstore: `--source msstore`); `winget upgrade --id <id> -e --silent ...`; `winget uninstall --id <id> -e --silent --disable-interactivity`. Status: módulo `Microsoft.WinGet.Client` (`Get-WinGetPackage`) se existir; senão uma chamada de `winget list --accept-source-agreements` e uma de `winget upgrade --accept-source-agreements`, parse por colunas do cabeçalho. fonte=url: `Invoke-AkariDownload` para `tools\downloads\`, SHA256 obrigatório, executa com `argumentos` (sem argumentos → visível e espera), apaga o instalador. Site-only nunca instala.

### 13.12 `Nvidia.ps1` (Integrações)

```
Get-AkariGpuInfo [-SystemInfo <object>]                                                        -> { Fabricante ('nvidia'|'amd'|'intel'|'nenhuma'); Nome; VramGB; Driver; Gpus }
Get-AkariProfileInspector                                                                      -> { Disponivel; Caminho; Versao ([version]|$null); Silencioso (2.x, ou 3.0.2.3 em diante); Fixado (tool.json) }
Install-AkariProfileInspector [-Job <object>]                                   (SP)           -> { Ok; Caminho; Erro }
Export-AkariNvidiaProfile -Destination <string> [-Job <object>] [-SemLog]                                -> { Ok; Caminho; Erro }
Import-AkariNvidiaProfile -Path <string> [-PerfilId <string>] [-Modo mesclar|substituir] [-Job <object>]   (SP)           -> ItemResult (Prefixo 'gpu')
Get-AkariRunningGame                                                                           -> string[] (nomes amigáveis)
Open-AkariProfileInspector                                                                     -> void
Get-AkariNvidiaActiveProfile                                                                   -> { Id; Data } | $null
```
Import: sessão de backup `gpu` com o perfil atual exportado (se a versão fixada não exporta por linha de comando → AVISO `log.msg.gpu.semExportacao`, segue). 2.x: `-silentImport <nip>` oculto, espera 60 s. 3.0.2.3 em diante: igual, com `-mergeImport` (`-Modo mesclar`, padrão) ou `-replaceImport` (`substituir`, usado ao restaurar um backup), e o resultado é conferido com uma nova exportação (D-031). Outras 3.x: janela **visível** e espera até 300 s; ao fechar com código 0, `Status = 'ok'` e a linha de log é **AVISO** `log.msg.gpu.janela` (sem "[OK]" falso, D-006). Sucesso grava `settings.gpu.nvidiaPerfilAtivo`. Driver NVIDIA: `nvidia-smi --query-gpu=driver_version --format=csv,noheader` se existir; senão converte `DriverVersion` do WMI (`32.0.15.6636` → `566.36`).

### 13.13 `Backdrop.ps1` (Integrações; só UI)

```
Test-AkariBackdropSupport                                                                      -> [bool] (build >= 22621)
Initialize-AkariWindowChrome -Window <Windows.Window>                                          -> void (HWND necessário: chame no SourceInitialized)
Set-AkariBackdrop -Window <Windows.Window> -Mode <Auto|Mica|Acrylic|None>       (SP)           -> 'mica'|'acrylic'|'solido'
Set-AkariGlassIntensity -Percent <int 0..100> [-Window <Windows.Window>]        (SP)           -> void
Get-AkariGlassColor -Base <Windows.Media.Color> -GlassAlpha <byte> -Percent <int>              -> [Windows.Media.Color] (função pura)
```
Detalhes na seção 18.

---

## 14. XAML, nomes e a janela principal

### 14.1 Regras

- Sem `x:Class`, `x:Code`, `EventSetter` ou atributos de evento (`Click=`, `Checked=`...). Eventos no PS: `$UI.Tweaks_Aplicar.Add_Click({ ... })`.
- XAML só tem layout, estilos e bindings. Todo texto: `{DynamicResource chave}`. Cores e estilos: só chaves do `Theme.xaml` (ou estilos locais em `*.Resources` que usem essas chaves).
- `B.Glass`, `B.GlassHover`, `B.GlassCard` só com **DynamicResource** (são trocados em runtime; teste).
- Ícones: Segoe Fluent Icons por código (`Text="&#xE713;"` no XAML ou `[char]0xE713` no PS), nunca emoji.

### 14.2 Nomes e `Import-AkariXaml`

Hashtable única `$UI` (criada em `main.ps1`). `Import-AkariXaml -Path <xaml>` lê o texto (UTF-8), carrega como `XmlDocument`, coleta os `x:Name`/`Name` **globais** — de elementos que **não** estão dentro de `*Template`, `Style`, `ResourceDictionary` ou `*.Resources` —, faz `XamlReader.Parse`, e para cada nome `$UI[$n] = $root.FindName($n)`. Nome repetido em `$UI` ou `FindName` nulo → exceção. Devolve a raiz.

Prefixos (globalmente únicos, `^<Prefixo>_[A-Za-z0-9]+$`, teste):
- `src/ui/MainWindow.xaml` → `Main_`
- `src/ui/pages/<Pagina>.xaml` → `<Pagina>_` (`Painel_`, `Tweaks_`, `Apps_`, `Gpu_`, `Scripts_`, `Backup_`, `Log_`, `Config_`)
- `src/ui/dialogs/<Nome>.xaml` → `Dlg<Nome>_` (`DlgConfirmApply_`, `DlgProgress_`, `DlgResult_`, `DlgRebootBanner_`, `DlgAdminRequired_`, `DlgMessage_`)
- Outros XAML não declaram nomes globais.

No PS, referencie sempre com nome literal: `$UI.Tweaks_Lista` ou `$UI['Tweaks_Lista']` (o teste confere que existe em algum XAML; nomes montados dinamicamente não são conferidos — evite).

### 14.3 `MainWindow.xaml` (UI-Shell)

Janela: `WindowStyle=None`, `ResizeMode=CanResize`, `AllowsTransparency=False`, `WindowChrome` (`CaptionHeight=40`, `ResizeBorderThickness=6`, `GlassFrameThickness=-1`, `CornerRadius=0`, `UseAeroCaptionButtons=False`), 1100×700, mínimo 900×600, `Title="{DynamicResource app.nomeCompleto}"`. Fundo controlado pelo `Backdrop.ps1`.

Nomes obrigatórios (o resto é livre com prefixo `Main_`):

| Nome | Elemento | Papel |
|---|---|---|
| `Main_Root` | Grid | raiz |
| `Main_TitleBar` | Grid 40 px | logo (Path do design), "Akari" + "Optimizer", `Main_TitleVersion` (Tag "v5.0") |
| `Main_BtnMinimize`, `Main_BtnMaximize`, `Main_BtnClose` | Button 46×40 | `WindowChrome.IsHitTestVisibleInChrome="True"`; tooltips `titlebar.*`; maximizar alterna glifo E922/E923 |
| `Main_Sidebar` | Border | 220 ↔ 56 px, animação de 200 ms (`E.Out`); recolhe sozinha abaixo de 1000 px de largura (sem mudar `sidebarRecolhida`) |
| `Main_BtnSidebar` | Button | recolher/expandir (`nav.recolher`) |
| `Main_NavPainel`, `Main_NavTweaks`, `Main_NavApps`, `Main_NavGpu`, `Main_NavScripts`, `Main_NavBackup`, `Main_NavLog`, `Main_NavConfig` | RadioButton `NavItem` | `Tag` = glifo; `Content="{DynamicResource nav.*}"`; espaço flexível antes de Config; recolhida → só ícones + `ToolTip` |
| `Main_AdminCard`, `Main_AdminTitle`, `Main_AdminVersion`, `Main_AdminIcon` | | cartão "Administrador · v5.0.0 · canal estável" (escudo em `B.RiskLowFg`); recolhida → só `Main_AdminIcon`; sem admin → `sidebar.semAdmin.*` |
| `Main_BannerHost` | StackPanel | topo da área de conteúdo: `Main_DryRunBanner` (seção 19), RebootBanner, `Main_UpdateBanner` |
| `Main_UpdateBanner`, `Main_UpdateText`, `Main_UpdateView`, `Main_UpdateClose` | | atualização disponível |
| `Main_DryRunBanner` | Border | faixa "Modo simulação" (`banner.simulacao.texto`), visível só com `-DryRun` |
| `Main_PageHost` | ContentControl | página atual |
| `Main_OverlayHost` | Grid | cobre sidebar + conteúdo (não a titlebar); fundo `B.Overlay`; `Visibility=Collapsed` sem diálogo |
| `Main_ToastHost`, `Main_ToastText` | Border | aviso rápido ("Copiado", "Log copiado"), some em 2 s |

### 14.4 Tokens e estilos que o UI-Shell adiciona ao `Theme.xaml`

Cores do design que ainda não são tokens (valores tirados de `design/extracted`):

| chave | valor | uso |
|---|---|---|
| `C.Console`/`B.Console` | `#BF0A0A0B` | fundo do console (Log) e do visualizador (Scripts) |
| `C.Footer`/`B.Footer` | `#06FFFFFF` | fundo dos rodapés das páginas |
| `C.SidebarBg`/`B.SidebarBg` | `#04FFFFFF` | fundo da sidebar |
| `C.Overlay`/`B.Overlay` | `#99000000` | fundo escurecido dos diálogos |
| `C.WarnBg`/`B.WarnBg`, `C.WarnBorder`/`B.WarnBorder` | `#12BFA67A`, `#42BFA67A` | nota "Feche os jogos" (GPU) |
| `C.WarnTitle`/`B.WarnTitle`, `C.WarnText`/`B.WarnText` | `#FFE3D3B4`, `#FFB9AE9A` | idem + mensagens AVISO do log |
| `C.ErrorText`/`B.ErrorText` | `#FFE2BBB1` | mensagens ERRO do log |
| `C.LogTime`/`B.LogTime` | `#FF7E7E84` | hora do log |
| `C.LineNumber`/`B.LineNumber` | `#FF6E6E74` | números de linha do visualizador |
| `C.Strike`/`B.Strike` | `#FF85858A` | valor "antes" riscado (Painel) |

Estilos: `Btn.Caption` (46×40, botões da titlebar), `Badge.Risk` (Badge com `DataTrigger` em `{Binding [Risco]}` → Low/Medium/High), `Segment` (RadioButton do filtro segmentado: risco, tema), `Chip.Count` (Chip com contagem à direita, opacidade .6 no selecionado), `Skeleton` (Border `Glass.Flat` com opacidade pulsando 0.5 ↔ 1). Nível do log: INFO `B.NeutralFg`, OK `B.RiskLowFg`, AVISO `B.RiskMedFg`, ERRO `B.RiskHighFg`. Visualizador de código: comentário `B.TextSecondary` itálico, eco `B.NeutralFg`, comando `B.Text`, texto `B.TextMuted`.

### 14.5 `src/ui/Shell.ps1` (UI-Shell)

```
Import-AkariXaml -Path <string>                                                               -> raiz (registra em $UI)
Show-AkariPage -Name <Painel|Tweaks|Apps|Gpu|Scripts|Backup|Log|Config> [-Parameter <hashtable>] -> void
Get-AkariCurrentPage                                                                           -> [string]
Invoke-AkariPageRefresh [-Name <string[]>]                                                     -> void (chama Update-Akari<P>Page das páginas já inicializadas)
Set-AkariSidebarCollapsed -Collapsed <bool> [-Animate]                          (SP)           -> void
Show-AkariToast -Text <string>                                                                 -> void
Restart-AkariUi -Language <pt-BR|en>                                            (SP)           -> void
Open-AkariPath -Path <string> [-Select]                                                        -> void (explorer; erro → erro.abrirPasta)
Open-AkariUrl -Url <string https>                                                              -> void
```

Glifos sugeridos (Segoe Fluent Icons; conferir na fonte): Início E80F, Tweaks E9E9, Apps ECA5, GPU E950, Scripts E943, Backup E81C, Log E756, Config E713, sidebar E8A0/E89F, minimizar E921, maximizar E922, restaurar E923, fechar E8BB, escudo EA18, busca E721, info E946, reinício E72C, aviso E7BA, check E73E, baixar E896, exportar E898, pasta ED25, copiar E8C8, executar E768, excluir E74D, seta E72A.

---

## 15. Páginas

Arquivos: `src/ui/pages/<Pagina>.xaml` (raiz `UserControl`, sem `x:Class`/handlers) + `src/ui/pages/<Pagina>.ps1`. O controlador exporta:

```
Initialize-Akari<Pagina>Page                      # 1a navegação: Import-AkariXaml, liga eventos, cria coleções
Enter-Akari<Pagina>Page [-Parameter <hashtable>]  # toda vez que a página aparece (inicia timers/sampler, aplica parâmetro)
Exit-Akari<Pagina>Page                            # ao sair (para timers/sampler)
Update-Akari<Pagina>Page                          # opcional: recarrega dados depois de um fluxo (Invoke-AkariPageRefresh)
```

Cada página tem o **próprio rodapé** (56-60 px, `B.Footer`, borda superior `B.Divider`). Layout, tamanhos e textos: `design/extracted/0N-*.html` e `design/png/0N-*.png` (fonte da verdade visual). Números do design são placeholders: tudo vem da máquina. Sem dado → skeleton ou estado vazio, nunca número de exemplo.

| Página | Dono | Dados | Comportamento obrigatório |
|---|---|---|---|
| **Painel** (`Painel_`) | A | SystemInfo, `Get-AkariLiveSample` via sampler, `Get-AkariStatsComparison`, Manifest.Presets, `Get-AkariLastApply`, proteção, último backup | Subtítulo: `painel.subtitulo.preset|manual` (`Format-AkariRelativeTime`) ou `.nunca`. Botões: "Restaurar backup" → página Backup; "Criar ponto" → `Start-AkariRestorePointFlow`. Cards ao vivo (sampler só enquanto a página está visível e a janela não está minimizada): CPU % + sparkline de 60 pontos (`Polyline` 240×24), RAM GB (1 casa) + `Progress`, processos + threads + diferença para o "antes" (`painel.processos.menos|mais|igual|semAntes`). Sistema: skeleton até o SystemInfo. Antes × Depois: sem "antes" → estado vazio (`painel.antesDepois.vazio.*` + "Medir agora"); só "antes" → valores + "pendente" + dica; os dois → antes riscado → depois. "Medir" roda `Invoke-AkariIdleSnapshot` num job com status inline e cancelar. Presets: 3 cards (`PresetCard`), contagem só de itens visíveis, `painel.preset.semReinicio|comReinicio` com Count, botão Aplicar/Revisar → `Start-AkariApplyFlow -Items (Get-AkariPresetItem) -Action Apply -Preset <id> -Source painel`; 0 itens → desabilitado. Rodapé: proteção (ponto `B.RiskLowFg` ativa / `B.RiskHighFg` desligada), último backup, botão Log |
| **Tweaks** (`Tweaks_`) | A | Manifest.Tweaks visíveis, `Get-AkariTweakState` (job ao entrar a 1a vez e depois de cada fluxo) | Busca (debounce 150 ms, sem acento/caixa), filtro de risco segmentado (Todos/Baixo/Médio/Alto), chips de categoria (só as com itens visíveis; contagem; rolagem horizontal se não couber; 900 px → busca 200 px). Linha de resumo: `tweaks.resumo` = categoria · `comum.itens` · `comum.selecionados` (+ "N ocultos" com tooltip), "Selecionar categoria inteira" (Check tri-state). Lista virtualizada de `TweakRow`: Toggle (seleção), nome/descrição (reticências), badge de estado, badge Experimental, Tag mono (`TipoTag`), ícone de reinício (tooltip), badge de risco, botão ⓘ que expande "O QUE MUDA / COMO DESFAZER" em mono; tweak com `opcoes` mostra ComboBox (`OpcaoSelecionada`, inicia na ativa ou na 1a). Estado vazio da busca (`tweaks.vazio.*` + Limpar filtros); manifesto vazio (`tweaks.semManifesto.*`). Rodapé: "<n> selecionados · ⟳ <m> exigem reinício" (todas as categorias), "Desfazer selecionados" (habilitado se algum selecionado é reversível) e "Aplicar →" → `Start-AkariApplyFlow -Source tweaks -Opcoes <id→opção>`. Depois do fluxo: limpa a seleção e redetecta |
| **Apps** (`Apps_`) | A | Manifest.Apps, `Test-AkariWinget`, `Get-AkariAppStatus` (job) | Resumo `apps.resumo` (catálogo, atualizações). Busca (nome ou ID). Chips Todos + categorias presentes. Grade de cards (4 colunas; 3 abaixo de 760 px de área): monograma, Check, nome, ID mono, categoria, badge de status. Clique no card alterna a seleção (site-only não seleciona: botão "Abrir site oficial"). Categoria Ferramentas mostra no topo o card "Ferramentas externas" → WinUtil (`apps.externos.winutil.*`, confirmação de terceiros, abre `powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "irm <WinUtilUrl> \| iex"` em janela nova; nunca no `-DryRun`). Sem winget → estado vazio `apps.semWinget.*` + `Open-AkariAppInstallerStore`. Rodapé: contagem, Desinstalar (`Btn.Danger`, confirmação), Atualizar todos, Instalar selecionados → `Start-AkariAppsFlow` |
| **Gpu** (`Gpu_`) | A | `Get-AkariGpuInfo`, `Get-AkariProfileInspector`, Manifest.Gpu, settings | NVIDIA (prioridade se houver NVIDIA e AMD): card da GPU (badge Detectada, `gpu.info.nvidia`), nota amarela `gpu.aviso.*`, "Perfis do pack · N" + perfil ativo, lista `NvidiaProfileRow` (badge Ativo, chips, risco, Importar/Reimportar → `Start-AkariNvidiaImportFlow -Perfil`), linha "Restaurar padrão do driver" (mensagem `gpu.restaurar.manual.*` + `Open-AkariProfileInspector`). Rodapé: nota de backup, "Exportar perfil atual" (SaveFileDialog, filtro `gpu.arquivo.filtro`), "Importar .nip do PC…" (OpenFileDialog → fluxo com `-Path`). AMD: card + "Ajustes do driver" (linhas dos `amd.tweaks` com Aplicar/Desfazer → `Start-AkariApplyFlow -Items @($t) -Source gpu`) + "Guia do Adrenalin" (cards por seção, `AmdGuideItem`, progresso `gpu.amd.guia.progresso`). Intel/nenhuma: estado vazio `gpu.nenhuma.*` |
| **Scripts** (`Scripts_`) | B | Manifest.Scripts/Atalhos visíveis | Chips no topo: Scripts · Manutenção · Atalhos do Windows. Scripts/Manutenção: lista de 300 px (`ScriptRow`, card selecionado com borda clara) + visualizador read-only (cabeçalho: arquivo, Tag tipo, `scripts.visualizador.linhas` + argumentos, Copiar; linhas `CodeLine` numeradas, fundo `B.Console`). Rodapé: arquivo mono + badge "Risco x" + nota (ou montada de `scripts.nota.*`), "Abrir pasta" (explorer `/select`), "Executar" → `Start-AkariScriptFlow`. Atalhos: grade de botões de vidro pequenos (glifo + nome) → `Start-Process` do alvo (uri ou comando + argumentos), log `log.msg.atalho`; falha → toast `scripts.atalhos.erro` |
| **Backup** (`Backup_`) | B | `Get-AkariSystemProtection`, `Get-AkariBackupSession`, `Get-AkariRestorePoint`, history | Coluna de 280 px: card ponto de restauração ("Criar agora" `Btn.Primary` 44 px → `Start-AkariRestorePointFlow`; "Só backup do registro" → `Start-AkariManualBackupFlow`) e card de espaço reservado (`backup.espaco.*` + Progress) ou proteção desligada + "Ativar proteção". Linha do tempo: chips Tudo/Pontos/Backups de registro, linha vertical, grupos por dia (`tempo.hoje|ontem` ou `formato.dia`, caixa alta), `BackupEntry` (hora, título, badge tipo, meta, Restaurar, lixeira). Restaurar ponto → mensagem + `rstrui.exe`; restaurar sessão → `Start-AkariBackupRestoreFlow`; excluir → confirmação `backup.excluir.*` (permanente) → `Remove-AkariRestorePoint` / `Remove-AkariBackupSession`. Estado vazio. Rodapé: "N itens · backups de registro em <pasta mono>" (`%ProgramData%\Akari\backups` quando a raiz é a padrão), "Abrir pasta de backups", "Desfazer tudo" (`Btn.Danger`) → `Start-AkariUndoAllFlow` |
| **Log** (`Log_`) | B | `Get-AkariLogEntry`, `Get-AkariLogSessionStart` | Cabeçalho: título, `log.subtitulo` (hora de início), Copiar (`Get-AkariLogText` do filtro atual → toast), Exportar .txt (SaveFileDialog, nome `log.exportar.nome` com `yyyyMMdd-HHmm`). Console (`B.Console`): chips de nível com bolinha colorida e contagem, "Rolar automaticamente" (Check → `logRolarAuto`), lista virtualizada de `LogEntry` (hora, nível 44 px colorido, mensagem colorida por nível, reticências). `-Parameter @{ Nivel = 'ERRO' }` abre filtrado (usado por "Ver no log") |
| **Config** (`Config_`) | B | settings, `Get-AkariAppInfo`, `Test-AkariUpdate` | Duas colunas de cards `Glass` (o slider mostra o efeito ao vivo). Aparência: Tema (segmentado; Claro desabilitado com tooltip `config.tema.claro.dica`), Intensidade do vidro (`Slider.Neutral` 0-100 + "{0}%"; `Set-AkariGlassIntensity` com debounce de 50 ms; grava `vidro` ao soltar/500 ms), Idioma (ComboBox `idioma.*` → confirmação `dlg.idioma.*` → `Restart-AkariUi`). Segurança: 3 Toggles (`pontoRestauracao`, `backupRegistro`, `confirmarRiscoAlto`). Atualizações: Toggle `checarAtualizacoes`; "Versão 5.0.0" + estado (`config.versao.*`) + Checar agora / Atualizar (`Start-AkariUpdate`). Sobre: logo, nome, texto, Discord/GitHub (`Open-AkariUrl`), "github.com/KhadaRyuuku" mono, créditos, licença |

---

## 16. Diálogos (`src/ui/dialogs/`, dono UI-Shell)

Overlays dentro da janela (Grid em `Main_OverlayHost`, cartão `Glass` centralizado), carregados uma vez (lazy) e reutilizados. Um por vez: pedidos durante outro diálogo entram numa fila (Progress → Result substitui direto). `Esc` = cancelar quando houver cancelar; `Enter` = ação principal. Exceção: `AdminRequired.xaml` é uma `Window` própria (antes da principal). `RebootBanner.xaml` é uma faixa em `Main_BannerHost`.

| XAML | Raiz obrigatória | Função |
|---|---|---|
| `ConfirmApply.xaml` | `DlgConfirmApply_Root` | `Show-AkariConfirmApply` |
| `Progress.xaml` | `DlgProgress_Root` | `Show-AkariProgress` / `Update-AkariProgress` / `Close-AkariProgress` |
| `Result.xaml` | `DlgResult_Root` | `Show-AkariResult` |
| `RebootBanner.xaml` | `DlgRebootBanner_Root` | `Show-AkariRebootBanner` / `Hide-AkariRebootBanner` |
| `Message.xaml` | `DlgMessage_Root` | `Show-AkariMessage` (confirmações e avisos genéricos) |
| `AdminRequired.xaml` | `DlgAdminRequired_Root` (Window) | `Show-AkariAdminRequired` |

```
Show-AkariConfirmApply -Items <object[]> -Action <Apply|Undo> [-Preset <string>] -OnConfirm <scriptblock> [-OnCancel <scriptblock>] -> void
    OnConfirm: param([object[]]$Items, [bool]$CreateRestorePoint)  (só os marcados)
Show-AkariProgress -Title <string> [-Cancelable] [-OnCancel <scriptblock>]                    -> void
Update-AkariProgress [-Value <int>] [-Maximum <int>] [-ItemText <string>] [-Indeterminate] [-Canceling] -> void
Close-AkariProgress                                                                            -> void
Show-AkariResult -Result <object>                                                              -> void (BatchResult)
Show-AkariRebootBanner -Count <int>                                                            -> void
Hide-AkariRebootBanner                                                                         -> void
Show-AkariUpdateBanner -Version <string>                                                       -> void
Hide-AkariUpdateBanner                                                                         -> void
Show-AkariMessage -Title <string> -Text <string> [-ConfirmText <string>] [-CancelText <string>] [-Danger]
                  [-OnConfirm <scriptblock>] [-OnCancel <scriptblock>]                         -> void
Show-AkariAdminRequired                                                                        -> 'retry' | 'close'
```

- **ConfirmApply**: título `dlg.confirmar.titulo.aplicar|desfazer` (Count) ou `.preset`; subtítulo; grupos por risco (`ConfirmGroup`: alto primeiro e em destaque, depois médio, baixo) com `ConfirmItem` marcáveis; contagem de reinícios (`dlg.confirmar.reinicio.*`); checkbox "Criar ponto de restauração antes" (inicial = `settings.pontoRestauracao`; aviso `dlg.confirmar.protecaoDesligada` se a proteção estiver desligada). Com `-Preset`: itens de risco **alto vêm desmarcados** e aparece `dlg.confirmar.extremo.aviso` quando houver alto; sem `-Preset` os itens vêm marcados (o usuário já escolheu). Botões Cancelar / Aplicar (ou Desfazer); nenhum marcado → botão desabilitado + `dlg.confirmar.nenhum`. **2a confirmação**: ação Apply + algum item alto marcado + `confirmarRiscoAlto` → segunda etapa no mesmo cartão (`dlg.confirmar.riscoAlto.*`, lista dos altos com "O que muda") com Voltar / "Aplicar mesmo assim" (`Btn.Danger`); só então `OnConfirm`.
- **Progress**: título, barra (`Progress`), texto do item atual (`dlg.progresso.item` "3 de 12 · Nome" ou etapa `dlg.progresso.etapa.*`), mini-log ao vivo (últimas 6 `LogEntry` desde o início do fluxo), Cancelar → `-Canceling` (`dlg.progresso.cancelando`, botão desabilitado) e `Stop-AkariAsync`: termina o item atual e para.
- **Result**: `sucesso` (`dlg.resultado.sucesso.*` + pulados + reinícios), `parcial` (`dlg.resultado.parcial.texto` + lista `ResultItem` dos que falharam), `erro` (`dlg.resultado.erro.*` + `MotivoAborto`), `cancelado`, `simulado` (`dlg.resultado.simulado.*`). Botões "Ver no log" (→ `Show-AkariPage Log -Parameter @{ Nivel = 'ERRO' }` quando houve erro) e Fechar.
- **RebootBanner**: `banner.reinicio.texto` (Count) + "Reiniciar agora" (confirmação `banner.reinicio.confirmar.*` → `Restart-Computer`, log `log.msg.reinicio`; no `-DryRun` só loga) + "Depois" (esconde até o próximo fluxo que exija reinício).

---

## 17. Fluxos (`src/ui/Flows.ps1`, dono UI-Shell)

Todos: se `Test-AkariBusy` → `Show-AkariMessage erro.ocupado`; job com `-Exclusive`; progresso no overlay; resultado; `Invoke-AkariPageRefresh` no fim. Páginas, presets e Backup chamam estes fluxos; **ninguém chama Engine/Backup/Winget/Nvidia direto da UI** para ações que mudam o sistema.

```
Start-AkariApplyFlow -Items <object[]> -Action <Apply|Undo> [-Preset <seguro|gamer|extremo>] [-Source <painel|tweaks|backup|gpu>] [-Opcoes <hashtable>]
Start-AkariAppsFlow -Apps <object[]> -Action <Install|Update|Uninstall>
Start-AkariScriptFlow -Script <object>
Start-AkariNvidiaImportFlow -Perfil <object> | -Path <string>
Start-AkariRestorePointFlow
Start-AkariManualBackupFlow
Start-AkariBackupRestoreFlow -SessionId <string>
Start-AkariUndoAllFlow
```

**Start-AkariApplyFlow**
1. Itens vazios → nada. `Show-AkariConfirmApply -Items -Action -Preset` (seção 16).
2. `OnConfirm($itens, $ponto)` → `Show-AkariProgress -Title dlg.progresso.titulo.aplicar|desfazer -Cancelable`.
3. `Invoke-AkariAsync -Name 'apply' -Exclusive -Arguments @{ Tweaks = $itens; Action; Opcoes; CreateRestorePoint = $ponto; Preset; Origem = $Source } -ScriptBlock { param($Job, $Arguments) Invoke-AkariTweakBatch -Tweak $Arguments.Tweaks ... -Job $Job }`.
4. `OnProgress` → `Update-AkariProgress` (Etapa `ponto`/`backup` = indeterminado + texto da etapa; `item` = valor/máximo + "i de n · Nome").
5. `OnDone` → `Close-AkariProgress`; `Status = Failed` → `Show-AkariResult` com BatchResult sintético (`Abortado`, `MotivoAborto = Error`); senão `Show-AkariResult -Result $Output`. `RequerReinicio > 0` → `Show-AkariRebootBanner -Count`. Refresh: Tweaks (estados, limpa seleção), Painel (subtítulo, presets, rodapé), Backup, Gpu.

**Start-AkariAppsFlow**: Uninstall pede confirmação (`apps.confirmar.desinstalar.*`, `-Danger`); Install/Update não. Progresso `dlg.progresso.titulo.apps|appsAtualizar|appsDesinstalar` → `Invoke-AkariAppBatch` → Result → refresh Apps.

**Start-AkariScriptFlow**: `Show-AkariMessage scripts.confirmar.*` (nota/reversível) → progresso indeterminado sem cancelar (`dlg.progresso.titulo.script`) → `Invoke-AkariScript` → Result → RebootBanner se `reiniciar` e ok.

**Start-AkariNvidiaImportFlow**: `Get-AkariRunningGame` → se houver, `Show-AkariMessage gpu.jogoAberto.*` ("Importar mesmo assim") → Inspector ausente → `gpu.inspector.ausente.*` → job `Install-AkariProfileInspector` → Inspector 3.x → aviso `gpu.inspector.janela.*` antes → progresso → `Import-AkariNvidiaProfile` → Result → refresh Gpu/Backup (sem banner de reinício).

**Start-AkariRestorePointFlow** / **Start-AkariManualBackupFlow**: progresso indeterminado (`.ponto` / `.backup`) → `New-AkariRestorePoint -Description (backup.ponto.descricao.manual)` / `New-AkariManualRegistryBackup` → Result de 1 item → refresh Backup/Painel.

**Start-AkariBackupRestoreFlow**: confirmação `backup.restaurar.sessao.*` → progresso `.restaurar` → `Restore-AkariBackupSession` → Result → banner se algum tweak restaurado exige reinício → refresh.

**Start-AkariUndoAllFlow**: job `Get-AkariUndoAllCandidate` → vazio → `Show-AkariMessage backup.desfazerTudo.nada`; senão `Start-AkariApplyFlow -Items $c -Action Undo -Source backup`.

---

## 18. Vidro (intensidade) e backdrop

- Janela: `AllowsTransparency=False`. Com backdrop: `Window.Background = Transparent`, `HwndSource.CompositionTarget.BackgroundColor = Transparent`, `DwmExtendFrameIntoClientArea` com margens -1, `DwmSetWindowAttribute`: `DWMWA_USE_IMMERSIVE_DARK_MODE` (20) = 1, `DWMWA_WINDOW_CORNER_PREFERENCE` (33) = 2, `DWMWA_SYSTEMBACKDROP_TYPE` (38) = 2 (Mica) — `Auto` = Mica; Acrylic (3) fica disponível em `-Mode Acrylic`. Só em build ≥ 22621. Sem suporte, ou vidro = 0 → `Window.Background = {DynamicResource B.WindowFallback}`, backdrop 1 (nenhum). Log `log.msg.vidro` com `vidro.modo.*`.
- Sem `BlurEffect` atrás de cards. `DropShadowEffect` só no estilo `Glass` (cards grandes); listas usam `Glass.Flat`.
- **Intensidade** `t = p / 100`. Cor efetiva = mistura de um card sólido opaco com o vidro do design (branco com alpha `a` = byte do token / 255):

```
alpha  = (1 - t) * 1 + t * a
canal  = ((1 - t) * base + t * a * 255) / alpha          (arredondar AwayFromZero; alpha em byte = round(alpha * 255))
```

| brush | base | a (token) | p = 0 | p = 60 | p = 100 |
|---|---|---|---|---|---|
| `B.Glass` (Solid) | `#17171A` | `C.Glass` 0x0B | `#FF17171A` | `#6D252528` | `#0BFFFFFF` |
| `B.GlassCard` stop 0 | `#17171A` | `C.GlassTop` 0x1A | `#FF17171A` | `#76363638` | `#1AFFFFFF` |
| `B.GlassCard` stop 1 | `#17171A` | `C.Glass` 0x0B | `#FF17171A` | `#6D252528` | `#0BFFFFFF` |
| `B.GlassHover` (Solid) | `#1E1E21` | `C.GlassHover` 0x12 | `#FF1E1E21` | `#71343436` | `#12FFFFFF` |

  O hover usa base `#1E1E21` (a mesma cor sólida do ToolTip do tema) para continuar visível com vidro 0. `B.GlassCard` mantém `MappingMode=Absolute`, `0,0 → 0,48`. Brushes criados com `::new()`, congelados (`Freeze()`) e gravados **no nível de cima** de `Application.Current.Resources` (`$app.Resources['B.GlassCard'] = $brush`), que tem precedência sobre o dicionário mesclado; todo uso no XAML é `DynamicResource`, então atualiza na hora (teste `tests/ui/Xaml.Tests.ps1` prova a troca). p = 0 → backdrop desligado e `B.WindowFallback`.

---

## 19. Modo desenvolvimento: `-NoElevate`, `-DryRun` e render em PNG

Requisito do orquestrador: rodar e testar o app inteiro nesta máquina **sem aplicar nada**.

### 19.1 `-NoElevate`

`main.ps1 -NoElevate` não se auto-eleva nem mostra AdminRequired. `Get-AkariRuntime().Admin` reflete a realidade; a sidebar mostra `sidebar.semAdmin.*`; log INFO `log.msg.semAdmin`. Ações que exigem admin falham normalmente (erro por item) — a não ser em `-DryRun`.

### 19.2 `-DryRun` (modo simulação)

- `Initialize-AkariRuntime -DryRun` liga o modo; vai para `$AkariSync.DryRun` (workers herdam). Log INFO `log.msg.simulacao` na abertura; faixa `Main_DryRunBanner` (`banner.simulacao.texto`) fixa no topo do conteúdo.
- **Toda** função que muda o sistema é `SupportsShouldProcess` e, com DryRun, roda como `-WhatIf`: Engine (registro, serviços, processos de aplicar/desfazer, `reg import`), Backup (ponto de restauração, frequência, `Enable-ComputerRestore`, remoção de pontos, restauração de sessão), Winget (instalar/atualizar/desinstalar, instaladores baixados), Nvidia (import/export, download do Inspector), Net (`Invoke-AkariDownload`, `Start-AkariUpdate`), scripts da aba Scripts, `Restart-Computer`, WinUtil. Em vez de mudar, cada uma escreve a linha de log normal com a tag `[simulacao]` (`Write-AkariLog -Simulado`) e devolve `Status = 'simulado'`.
- **Leituras continuam reais**: detectar estado, SystemInfo, winget list, proteção, pontos existentes, amostras ao vivo, medição de ociosidade.
- Nada é gravado em `backups\` nem em `history.json` (o histórico e a linha do tempo não ficam poluídos). `settings.json`, `stats.json` e `logs\` são gravados normalmente (não mudam o Windows). Em desenvolvimento use também `$env:AKARI_DATA_ROOT` numa pasta temporária.
- `BatchResult.Status = 'simulado'` → Result mostra `dlg.resultado.simulado.*`; sem banner de reinício.
- Uso: `powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File .\src\main.ps1 -NoElevate -DryRun` (com `$env:AKARI_DATA_ROOT = "$env:TEMP\akari-dev"`).

### 19.3 Render de páginas em PNG (`tests/_lib/AkariRender.ps1`)

Helper de desenvolvimento (não é usado pelo app) para comparar a UI com `design/png/*.png` (9 telas 1:1):

```
Initialize-AkariRenderHost [-RepoRoot <string>] [-Language <pt-BR|en>]          -> Application (Theme + strings mesclados)
Export-AkariXamlPng -Path <xaml> -OutFile <png> [-Width 1100] [-Height 700] [-Page <Pagina>] [-Language <l>] [-Setup <scriptblock>] -> FileInfo
Compare-AkariPng -Expected <png> -Actual <png> [-Tolerance 24] [-DiffFile <png>] -> { Width; Height; DifferentPixels; Percent; SameSize; DiffFile }
Invoke-AkariRenderCompare -Page <Pagina> [-Compact] [-OutDir <pasta>] [-Setup <scriptblock>] -> resultado do Compare + Render + Design
```

```powershell
powershell.exe -NoProfile -STA -Command ". .\tests\_lib\AkariRender.ps1; Invoke-AkariRenderCompare -Page Tweaks | Format-List"
powershell.exe -NoProfile -STA -Command ". .\tests\_lib\AkariRender.ps1; Invoke-AkariRenderCompare -Page Tweaks -Compact"   # 900x600
```

- `-Page` coloca `src/ui/pages/<Pagina>.xaml` em `Main_PageHost` da `MainWindow.xaml`; a janela é renderizada pelo seu `Content` dentro de uma moldura que imita o export do design (`B.WindowFallback`, borda `B.Border`, cantos `R.Window`). Mapa: Painel→01, Tweaks→02 (Compact→09), Apps→03, Gpu→04-nvidia, Scripts→05, Backup→06, Log→07, Config→08.
- Saída em `TestResults/render/<nn-nome>.png` e `.diff.png` (pixels diferentes em vermelho sobre a imagem escurecida). `TestResults/` é ignorado pelo git.
- Os controladores **não** rodam: a tela sai como o XAML foi escrito. Para comparar com o design use `-Setup { param($root, $page) ... }` para preencher linhas de exemplo **no script de quem chama** (nunca em `src/`).
- Limitações: Storyboards não avançam no render offscreen (o Toggle ligado aparece com o knob na posição inicial); o vidro sai sem Mica (como o fallback); fonte Inter do export × Segoe UI do app gera diferença pequena e espalhada — use a % como tendência, e o `.diff.png` para achar desvios de layout.

---

## 20. Testes

Comandos (sempre num `powershell.exe` novo; Pester **5.7.1**):

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build\Format-AkariFiles.ps1          # antes de cada commit; -Check no CI
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build\Invoke-AkariLint.ps1           # 0 achados
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build\Invoke-AkariTests.ps1          # tudo verde
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build\Invoke-AkariTests.ps1 -Coverage  # src/core >= 80%
```

| arquivo | cobre |
|---|---|
| `tests/Encoding.Tests.ps1` | BOM/ASCII dos `.ps1`; UTF-8 sem BOM e JSON válido |
| `tests/_lib/JsonSchemaLite.ps1` + `.Tests.ps1` | validador draft-07 (subset): type, enum, const, números, strings, arrays, objetos, allOf/anyOf/oneOf/not, if/then/else, `$ref` local, schemas booleanos. `Test-AkariJsonSchema -Json <obj> -Schema <obj>` → erros `{ Path ($.a[0].b); Keyword; Message }` |
| `tests/Manifest.Tests.ps1` | cada `config/*.json` × schema; `tool.json`; i18n (schema, mesmas chaves e placeholders nos 2 idiomas, pares `.um/.n`, namespaces); ids únicos; arquivos em `assets/`; chaves i18n referenciadas existem em pt-BR e en; presets (3, ids existentes, sem alto/experimental/avancado em seguro/gamer, sem `opcoes`); reversível ⇒ desfazer/padrao; `padrao` compatível com o tipo; `amd.tweaks` existem. Blocos por arquivo só geram testes quando o arquivo existe |
| `tests/ui/Xaml.Tests.ps1` | Theme + strings em `Application.Resources`; troca de `B.GlassCard` em runtime; cada `src/ui/**/*.xaml` parseia; sem `x:Class`/eventos; prefixos e unicidade de `x:Name`; `$UI.X` do PS existe em algum XAML; chaves de recurso existem; vidro só com DynamicResource |
| `tests/_lib/AkariRender.Tests.ps1` | helper de render/compare |
| `tests/core/**` (Core) | Engine só em `HKCU:\Software\AkariTest` + mocks; aplicar → detectar → desfazer → valor original (inclusive "não existia"); Async com `-NoDispatcher` |
| `tests/integrations/**` (Integrações) | winget/nvidia/stats/net com mocks (nada de rede nem instalação real) |

Testes WPF precisam de thread STA (o `powershell.exe` já é STA). Uma `Application` por processo: reutilize `[System.Windows.Application]::Current` e o marcador `Akari.TestHost` (valor = idioma carregado) em `Application.Resources`.

---

## 21. Decisões tomadas nesta fase

Formato: contexto → escolha → alternativa descartada. (O orquestrador registra no `DECISIONS.md`.)

1. Presets em dois lugares (spec: campo `presets` no tweak **e** `presets.json`) → só `presets.json`; Manifest calcula `Presets` → manter os dois e testar consistência (duas fontes de verdade).
2. "Fora do fluxo automático" precisa ser testável → campo `avancado` no tweak → lista fixa de ids no teste.
3. Toggle da linha de tweak → é **seleção** (Aplicar/Desfazer selecionados); estado detectado vira badge; nada pré-selecionado → toggle = estado (entraria em conflito com "risco alto nunca pré-selecionado").
4. Itens com `opcoes` (DNS) → fora de qualquer preset → preset com opção embutida.
5. Categorias de tweak → `desempenho, jogos, entrada, privacidade, rede, energia, visual, servicos, politicas, apps, limpeza` (as 8 do design + Mouse e teclado, Políticas, Apps nativos) → `latencia`/`avancado` como categorias.
6. Namespaces i18n do manifesto (`tweak.`, `script.`, `atalho.`, `catalogo.`, `nip.`, `guia.`) separados da interface → prefixo livre (risco de colisão entre Migrador e UI).
7. Ponto de restauração → frequência zerada **só durante** a criação e devolvida depois (como o `restore-point.ps1` do V2); não remove política `DisableSR`; não redimensiona shadow storage → deixar 0 para sempre / forçar política.
8. Falha do ponto de restauração → aborta só se não existir nenhum ponto (semântica do V2) → abortar sempre / nunca.
9. Restaurar ponto do sistema → abre `rstrui.exe` → `Restore-Computer` direto (reinicia sem volta).
10. Registro via API .NET com `RegistryView.Registry64` e relançar em 64 bits → `Set-ItemProperty` (redirecionamento WOW64, tipos imprecisos).
11. Detect de ps1 roda dentro do worker (rápido, só leitura); aplicar/desfazer em processo separado (isolamento, exit code, timeout) → tudo em processo separado (~0,5 s por detect).
12. regfile desfeito por valor (parse do `.reg`) → só `reg import` do export (não remove valores novos).
13. Comparação de strings de registro sem diferenciar maiúsculas → ordinal exato.
14. Backdrop `Auto` = Mica → Acrylic.
15. Hover do vidro com base `#1E1E21` (continua visível com vidro 0) → mesma base `#17171A` (hover invisível em 0).
16. Log e export `.txt` em UTF-8 **com BOM**; retenção de 30 dias → sem BOM / sem limpeza.
17. `apps.json` `nome` = nome de marca literal (não é chave i18n) → chave i18n por app.
18. WinUtil (Chris Titus) no card "Ferramentas externas" da categoria Ferramentas da tela Apps → seção própria na tela Scripts.
19. Atalhos do Windows como terceiro chip da tela Scripts (grade em largura total) → grade espremida na coluna de 300 px.
20. Diálogo genérico `Message.xaml` (confirmações, avisos) além dos 5 da spec → `MessageBox` do Windows (fora do sistema visual).
21. `Net.ps1` (Integrações) para download com SHA256 e releases → espalhar o download por Winget/Nvidia/bootstrap.
22. Estado do `-DryRun`: nada em `backups\`/`history.json`; settings/stats/logs normais → simular gravando histórico (polui a linha do tempo).
23. Tokens de cor do design que faltavam no tema (console, rodapé, overlay, aviso, log) listados para o UI-Shell adicionar → páginas com cores soltas.
24. Rótulos em caixa alta do design já em caixa alta na string → conversor/`Typography.Capitals` (não confiável no Segoe UI).

---

## 22. Errata da revisão do PR #1 (orquestrador) — PREVALECE sobre as seções anteriores

### 22.1 Segurança do processo elevado
1. **Pastas confiáveis.** Quando o processo é admin e não está em `-DryRun`: `Initialize-AkariPath` trava `<DataRoot>` (= `%ProgramData%\Akari`) com ACL sem herança: `Administrators` e `SYSTEM` controle total, `Users` leitura/execução (`Set-Acl`; idempotente; falha = AVISO). O override de `DataRoot` (`-DataRoot`/`$env:AKARI_DATA_ROOT`) **só vale** com `-DryRun`, sem admin (testes/dev) ou com `-NoElevate`; em produção elevada é ignorado com AVISO.
2. **Cache de DLL.** Elevado: `Get-AkariPath Cache` = `<DataRoot>\cache` (travado). Sem admin: `%LOCALAPPDATA%\Akari\cache`. Antes de `Add-Type -LiteralPath`, confere o SHA256 da DLL contra `<Name>_<hash>.sha256` gravado ao lado no momento da compilação; diferente/ausente → recompila em memória.
3. **Sem dot-source por glob.** `main.ps1` carrega uma **lista explícita** de arquivos (`src/core` na ordem da seção 1; UI: `Shell.ps1`, `dialogs/Dialogs.ps1`, `Flows.ps1`, `pages/{Painel,Tweaks,Apps,Gpu,Scripts,Backup,Log,Config}.ps1`). Idem para `ModulePaths` do worker.
4. **Downloads.** `Invoke-AkariDownload -Sha256` é **obrigatório**. `Start-AkariUpdate` usa o hash do `SHA256SUMS` do release. Sempre `$ProgressPreference = 'SilentlyContinue'` em downloads.
5. **Executáveis por caminho absoluto.** `powershell.exe` = `$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe`; atalhos tipo comando e WinUtil resolvem o exe em `$env:SystemRoot\System32` (ou `SysWOW64` nunca); diálogo do WinUtil mostra a URL.
6. **Quoting** dos argumentos ao relançar (64 bits, STA, RunAs): cada argumento entre aspas com `"` internas escapadas.

### 22.2 Ordem do `main.ps1` (substitui passos 1, 4, 5, 6)
- Passo 0: `Add-Type` dos assemblies WPF **antes** de qualquer MessageBox. Erros antes do I18n (edição errada, falha de elevação sem janela, instância duplicada antes do I18n) usam texto fixo ASCII em inglês.
- O mutex `Global\AKARI_V5` só é adquirido **depois** de confirmar admin (ou `-NoElevate`/`-DryRun`). Antes de cada `Start-Process -Verb RunAs` (inclusive "Tentar de novo") o processo não segura o mutex. `WaitOne` trata `AbandonedMutexException` (adquirido) e `UnauthorizedAccessException` (= outra instância).
- `Restart-AkariUi` liga `$script:AkariRestarting = $true` antes de fechar a janela; o handler `Closed` (passo 14) pula shutdown/mutex quando a flag está ligada; a nova janela é mostrada com `Show()` (o `Run` já está ativo); também limpa o cache dos diálogos.
- `Get-AkariText` funciona sem `Initialize-AkariI18n` (carrega pt-BR sob demanda); AVISOs de leitura de settings antes do I18n usam isso.
- Versão: fonte única `Get-AkariAppInfo().Versao`; `Main_TitleVersion` e textos "v5.0" são preenchidos pelo PS (`app.versaoCurta` recebe `{0}`).

### 22.3 Nomes que o lint exige (substitui os nomes das seções 12-17)
Verbos `New/Set/Remove/Start/Stop/Restart/Reset/Update` sempre com `SupportsShouldProcess` **e** `$PSCmdlet.ShouldProcess`. Para funções que não mudam o sistema, renomeie:
| contrato antigo | novo |
|---|---|
| `New-AkariBindableItem` | `ConvertTo-AkariBindableItem -Property <hashtable>` |
| `New-AkariI18nDictionary` | `Get-AkariI18nDictionary` |
| `Update-AkariProgress` | `Write-AkariProgress` |
| `Update-Akari<Pagina>Page` | `Sync-Akari<Pagina>Page` (e `Invoke-AkariPageRefresh` chama `Sync-*`) |
| `Start-Akari*Flow` (os 8) | `Invoke-Akari*Flow` (`Invoke-AkariApplyFlow`, `Invoke-AkariAppsFlow`, `Invoke-AkariScriptFlow`, `Invoke-AkariNvidiaImportFlow`, `Invoke-AkariRestorePointFlow`, `Invoke-AkariManualBackupFlow`, `Invoke-AkariBackupRestoreFlow`, `Invoke-AkariUndoAllFlow`) |
| `Start-AkariStatsSampler`/`Stop-AkariStatsSampler`/`Start-AkariUpdate` | mantêm o nome, com SP |
Passam a ser **(SP)** (gravam ou executam): `Invoke-AkariProcess`, `Export-AkariRegistryKey`, `Export-AkariNvidiaProfile`, `Add-AkariHistoryEntry`, `Export-AkariLog`. O DryRun decide num ponto único: `Test-AkariShouldChange -Target <s> -Action <s>` (Core, em `Settings.ps1`): `$false` em DryRun (loga `[simulacao]`), senão `$PSCmdlet.ShouldProcess` do chamador.

### 22.4 Workers e settings
- **Só a UI grava `settings.json`.** `Import-AkariNvidiaProfile` devolve `PerfilAtivo = {Id; Data}` no `ItemResult`; o `OnDone` do fluxo chama `Set-AkariSetting`.
- `Get-AkariUndoAllCandidate -Tweak <object[]> [-Job]`: a UI passa os tweaks visíveis (o Manifest só existe no runspace da UI).
- `detect.ps1` roda com `Set-StrictMode -Off`, em runspace/processo com timeout de 5 s (estourou = `desconhecido`).
- Pool de runspaces: `-MaxRunspaces` padrão **6** (sampler permanente + exclusivo + detecção + status winget + folga).

### 22.5 Risco alto e ponto de restauração
- Com `-Preset extremo` **ou** algum item `alto` marcado na ação Apply: o checkbox "Criar ponto de restauração antes" fica **marcado e travado** (tooltip `dlg.confirmar.pontoObrigatorio`). Nesse caso, se `New-AkariRestorePoint` não criar um ponto **novo**, o lote **aborta** (não vale ponto antigo). Nos demais casos vale a regra 9.3.
- Todos os presets passam pelo ConfirmApply (o Extremo ainda abre com risco alto desmarcado e aviso). Decisão: mais seguro que aplicar Seguro/Gamer direto.

### 22.6 UI: eventos por linha e closures
- Ações dentro de `DataTemplate` (Importar, Restaurar, lixeira, Aplicar/Desfazer AMD, expandir ⓘ, clique no card de app): o botão do template declara a ação em `Uid` (`Uid="importar"`, `"restaurar"`, `"excluir"`, `"expandir"`...) e **não** tem `x:Name` (nomes em template não são globais). No PS, um único handler na lista: `$UI.X_Lista.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{ param($s, $e) $b = $e.OriginalSource; $acao = $b.Uid; $item = $b.DataContext; ... }, $true)` — `DataContext` é o `BindableItem` da linha.
- Scriptblocks de evento **não** enxergam variáveis locais da função que os criou: guarde estado em `$script:` (por página: `$script:AkariTweaks = @{...}`) ou use `.GetNewClosure()`. Com StrictMode isso vira erro.
- `BindableItem` se lê/grava por indexador: `$item['Nome']`, nunca `$item.Nome`.
- Rodapé só nas páginas que o design mostra com rodapé: Painel, Tweaks, Apps, Gpu, Scripts, Backup. Log e Config não têm rodapé. O console do Log termina com a linha do cursor piscante (`_` com opacidade animada).
- GPU "Restaurar padrão do driver": o Profile Inspector não tem restauração por linha de comando; o botão "Restaurar" do design abre a mensagem `gpu.restaurar.manual.*` e o Inspector (honesto, sem `[OK]` falso).

### 22.7 Encoding de assets executáveis
`.reg`, `.bat`, `.cmd` em `assets/` são **ASCII puro** (CRLF). `reg.exe import` lê UTF-16LE com BOM ou ANSI; `.bat` roda em OEM. Texto com acento vai para o i18n, nunca para esses arquivos.

### 22.8 Testes de completude
Depois da integração, `tests/Completeness.Tests.ps1` (orquestrador) exige `config/*.json`, os 8 XAML de página e os 6 de diálogo, e varre `src/**/*.ps1`/`assets/**/*.ps1` por AST: chaves literais de `Get-AkariText`/`Write-AkariLog` existem; nenhum literal com caractere não ASCII; `detect.ps1` sem cmdlets de escrita, `exit`, `Read-Host`, `pause`, `-Verb RunAs`.

### 22.9 Acréscimos do orquestrador durante as fases 1-2
- **Pasta `<DataRoot>\estado\`** (`Get-AkariPath -Name Estado`): os scripts `ps1` de tweak recebem o caminho em `$env:AKARI_ESTADO` para guardar o que precisarem para desfazer.
- **Tweak `ps1` sem detect:** o estado vem do histórico (último Apply/Undo com sucesso); sem histórico = `desconhecido`.
- **`Get-AkariBackupSessionPath`** devolve a pasta da sessão de backup; arquivos extras na pasta contam como conteúdo da sessão (não é sessão vazia).
- **`Test-AkariShouldChange -Target -Action`** é o portão do DryRun para mudanças no sistema e **não** grava log; quem chama registra com `Write-AkariLog -Simulado`. Em DryRun nada vai para backups nem histórico.
- **`Invoke-AkariTweakBatch -RequireNewRestorePoint`** implementa a regra 22.5 (a UI liga o switch com risco alto ou preset Extremo).
- **`OnDone` do `Start-AkariJob`** é chamado com `($Result, $Handle)`, e `$Result` inclui `Name`.
- **`Get-AkariLogEntry`** devolve a própria coleção (`return , $col`), para o binding não perder a referência.
- **`Import-AkariNvidiaProfile`** devolve `PerfilAtivo`; o Profile Inspector é considerado **silencioso** na 2.x e a partir da 3.0.2.3 (as outras 3.x abrem janela visível).
- **`SystemInfo.GpuPrincipal`** é um item de `Gpus` (objeto) ou `$null`, não string.
- **`Start-AkariUpdate`** roda só na thread da UI e devolve `FecharApp`.
- **Sidebar recolhida: 56 px** (o PNG do design mostra 64 px).

### 22.10 Acréscimos da fase 3 (páginas)
- **`Get-AkariAtalhoTargetError -Tipo -Alvo -Argumentos`** (Manifest, pública): `''` quando o alvo de `atalhos.json` pode abrir; senão, o motivo técnico. `uri` só `ms-settings:<pagina>` ou `windowsdefender:`; `comando` só `.msc`/`.cpl` sem argumentos ou programa da lista com a regra dele (`control.exe` só `<nome>.cpl`, `perfmon.exe` só `/res`). Chamada no carregador e de novo pela página Scripts.
- **`Move-AkariItemToRecycleBin -Path`** (Native, SP) → `{ Status ('ok'|'cancelado'|'simulado'|'erro'); Codigo; Erro }`. `SHFileOperation` com `FOF_ALLOWUNDO | FOF_WANTNUKEWARNING`; não grava log (quem chama registra). A página Backup usa esta função; `Remove-AkariBackupSession` apaga de vez e não é usada pela UI.
- **`settings.gpu.nvidiaPerfilAtivo`** = `{ id; data; nome? }`; `nome` só existe quando `id = 'arquivo'` (`.nip` escolhido no PC).
- **Pontos de restauração:** só `CriadoPeloAkari` libera a exclusão; o vínculo com o histórico serve apenas para o título.
- **Executáveis e pastas do Windows** vêm de `[Environment]::SystemDirectory`/`GetFolderPath`, não de `$env:SystemRoot` (variável de ambiente pode ser alterada). Vale para `src/`, `assets/` e `bootstrap.ps1`, cobrado por `tests/Completeness.Tests.ps1`.
- **Glifo de pasta: ED25.** E838 e E8B7 saem como retângulo na Segoe MDL2 Assets do Windows 10.
- **`R.Pill`** = 14 (chips de até 28 px) e **`R.Badge`** = 10 (selos). Um raio maior que a metade da altura vira elipse no WPF.
- **Seleção e interruptores** ouvem `Checked`/`Unchecked` com guarda de estado, não `Click`: a UI Automation muda `IsChecked` sem clique.
- **Nome acessível:** controle sem `Content` em texto precisa de `AutomationProperties.Name`.
- **`UpdateCheck`** no estado do shell guarda o último resultado de `Test-AkariUpdate`; a página Configurações lê dali.
- **Render em PNG:** `Export-AkariXamlPng -SettleMilliseconds` mostra a janela fora da tela para as animações de estado terminarem; a comparação usa 450 ms.
- **Testes de página** não dependem de fuso nem de o processo ser ou não admin (o CI roda elevado e em UTC).

---

## 23. Diagnóstico do PC (v5.1)

Lista das checagens, fontes e limites: `docs/DIAGNOSTICO.md`. Decisões: D-034 a D-038.

- **Checagem:** `src/core/checks/<id>.ps1` define só `Test-Akari<Id>Check -Contexto <hashtable>` (`{ SystemInfo; Tweaks; Profunda; Agora }`), que **só lê** e devolve `ConvertTo-AkariCheckResult` → `{ Id; Status (atencao|conferir|ok|indisponivel|erro); Confianca (confirmado|provavel); Evidencia (chave i18n); Argumentos; Contagem; Agora; Esperado; Dados; Tweaks }`. O id vira nome de arquivo e de função, por isso é validado por regex no manifesto e de novo em `Get-AkariCheckFunctionName`.
- **`Invoke-AkariDiagnostico -Check -Contexto [-Profunda] [-Job]`** → `{ Data; Profunda; DuracaoMs; Cancelada; Idioma; Resultados }`. RunspacePool próprio de 4, limite por checagem (5 s ou `timeoutSeg`; no mínimo 30 s na profunda) e no total (10 s na leitura rápida). Estouro, cmdlet ausente e falta de administrador viram `indisponivel` com o motivo em `Dados.motivo`; outra exceção vira `erro`. Uma checagem presa nunca segura a leitura.
- **`Compare-AkariDiagnostico -Leitura -Anterior`** acrescenta `Mudanca` (`novo|resolvido|igual|''`), `Ultimos` (uma checagem sem resposta mantém a última situação conhecida) e `Profundos`: o achado com `Profundo` continua em `Resultados`, com `LidoEm`, até outra leitura profunda responder.
- **`Test-AkariDiagnosticoStale -Leitura`**: `$true` quando a leitura salva é mais velha que a última entrada do histórico ou está em outro idioma.
- **`Save-AkariDiagnostico` / `Get-AkariDiagnostico`**: gravação atômica e a última leitura válida (arquivo ilegível é pulado com AVISO).
- **`Format-AkariDiagnosticoReport`** monta o Markdown de "Copiar relatório" e passa por `Protect-AkariReportText`, que tira nome de usuário, nome do PC, pastas do usuário, SID, e-mail, IP e MAC.
- **`Read-AkariGuia -Id`** lê `config/guias/<id>.md` (ou `.en.md`): `#` é o título, o texto antes do primeiro `##` é a introdução, e cada `##` é um passo.
- **`Get-AkariDiagnosticoTweak` / `Test-AkariDiagnosticoRecomendado`**: tweaks visíveis ligados ao achado, e quais entram no rodapé (risco baixo, reversível, sem experimental nem avançado).
- **Página `Diagnostico_`**: job `diagnostico` (não exclusivo), que não começa durante um fluxo. `Corrigir` e `Ativar` chamam `Invoke-AkariApplyFlow -Source diagnostico`, com o risco alto em `-Unchecked`. `Sync` marca a leitura como velha. O Painel mostra o resumo no card `Painel_Saude`, lido no job `painel-dados`.
- **Fontes trocáveis nos testes:** eventos, CIM, registro, ferramentas do sistema, telas e discos passam por funções `Get-AkariInternal*`. Nenhum teste depende do PC em que roda.
