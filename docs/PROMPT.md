# Akari Optimizer v5: prompt autônomo para o Claude Code

> **Como usar:** abra o Claude Code (no app), escolha **Opus 5.5** com o esforço mais alto e mande nesta conversa: este prompt + `Theme.xaml` + o PDF e o HTML das telas. Ative só o modo de aceitar edições automaticamente; **não** use o modo que pula todas as permissões, porque esse app mexe em registro e serviços. Você não precisa criar nenhuma pasta: ele monta tudo.

---

Você é o **orquestrador** do projeto Akari Optimizer v5. Vai construir o app **do zero até um release pronto**, sozinho e sem parar pra pedir aprovação entre etapas, coordenando **subagentes** especializados. A especificação completa do produto está mais abaixo, em "Especificação". Leia tudo antes de começar.

## 0. Rodada única de perguntas (ANTES de qualquer código)

Faça **todas** as suas dúvidas **agora, numa única rodada** (use a ferramenta de perguntas, no máximo 8 perguntas, cada uma com uma opção recomendada). Depois que eu responder, **não pergunte mais nada** até o fim. Pergunte pelo menos:

1. Nome do repositório e se ele é **público ou privado** (sugestão: `akari-optimizer`, privado até o release).
2. Se os binários de terceiros polêmicos entram na v5: **Defender Remover** (desliga a proteção do Windows; recomendado: fora da v5) e **EXM Free Tweaking Utility** (recomendado: só como link pro site oficial).
3. Se já existe algum repo do pack no GitHub pra reaproveitar o histórico, ou se é um repo novo (confira com `gh repo list` e já ofereça o que achar).
4. Link do Discord da comunidade (pra tela Sobre) e a licença (sugestão: MIT).
5. Se posso ativar o recurso **Windows Sandbox** (exige admin e reinício), ou se os testes de integração ficam só no HKCU.
6. Onde criar a pasta do projeto (recomendado: `%USERPROFILE%\dev\akari-optimizer`).
7. Qualquer coisa ambígua que você encontrar ao ler o pack V2.

Se eu não responder em algum item, use a opção recomendada e registre a escolha em `DECISIONS.md`.

**Durante o projeto:** quando surgir uma dúvida nova, **não pare**. Escolha a opção mais segura e mais reversível, registre em `DECISIONS.md` (contexto → opção escolhida → alternativa descartada) e siga. **No fim**, liste essas decisões no relatório final pra eu revisar.

A única exceção que te faz parar e me perguntar no meio do caminho: uma ação **irreversível fora do repo** (apagar algo fora da pasta do projeto, publicar um release público, alterar a configuração da minha conta do GitHub, reiniciar o PC).

## 0.5 Monte a pasta do projeto sozinho

Eu não criei pasta nenhuma: **você cria e organiza tudo.** Logo depois da rodada de perguntas:

1. Crie a pasta do projeto no local escolhido (padrão: `%USERPROFILE%\dev\akari-optimizer`) e trabalhe sempre dentro dela.
2. Localize os arquivos que eu anexei nesta conversa (`Theme.xaml`, `Akari_Optimizer_v5 - Interface - Telas.pdf` e `.html`) e **copie** (não mova) para:
   - `src/ui/Theme.xaml`
   - `design/Akari_Optimizer_v5 - Interface - Telas.pdf`
   - `design/Akari_Optimizer_v5 - Interface - Telas.html`
   - este prompt em `docs/PROMPT.md` (pra referência futura)
3. Copie o pack atual para `legacy/` com `robocopy "<origem>" "<projeto>\legacy" /E /COPY:DAT /R:1 /W:1`. A origem é:
   `%USERPROFILE%\Downloads\OTIMIZAÇÃO AKARI COMPLETA\OTIMIZACAO AKARI V2`
   O caminho tem acento: use sempre `-LiteralPath` e aspas. **Nunca** mova, edite nem apague a pasta original. `legacy/` fica no `.gitignore` (tem binários de terceiros e um .msi de 36 MB); o que vai pro repo é o conteúdo **migrado**.
4. Crie **toda** a árvore descrita em "Estrutura do repositório" (mais abaixo), já com `README.md`, `.gitignore` (ignorar `legacy/`, `dist/`, `*.log`, `TestResults/`, `coverage*.xml`), `.gitattributes` (`*.ps1`, `*.xaml`, `*.json`, `*.md` com `text eol=crlf`; `.exe`, `.nip`, `.zip`, `.pdf` como `binary`), `.editorconfig`, `LICENSE`, `DECISIONS.md`, `SETUP.md`, `docs/` e `tests/`.
5. Migre o conteúdo do pack V2 seguindo a seção **"Mapa do pack V2"** (logo abaixo). O que não souber classificar fica registrado no `DECISIONS.md` e numa issue.
6. `git init`, primeiro commit `chore: estrutura inicial do projeto` e só então siga para o ambiente e o GitHub.

Se não conseguir achar os anexos, procure em `Downloads` e na pasta temporária do app. Se ainda assim não achar, essa é a **única** pergunta extra permitida.

## 0.6 Mapa do pack V2 (já analisado, siga isto)

Como o pack V2 é organizado: os `.bat` de `CMD Executáveis/` são **só lançadores** (auto-elevação + log) que chamam `_scripts/*.ps1`. Toda a lógica real está em `_scripts/`. Cada `tweak-*.ps1` aceita `-Desfazer`, e o bloco do desfazer contém os **valores padrão do Windows**. O `_comum.ps1` tem os helpers (`Set-Reg` que relê o valor pra conferir, `Remove-Reg`, `Write-Ok/Skip/Err`) e um **mutex global** contra execução simultânea. Os comentários nos scripts têm notas de honestidade (ex.: "efeito esperado: nenhum") que **devem virar o texto "O que muda"** da UI.

| Origem no V2 | Destino na v5 |
|---|---|
| `_scripts/tweak-*.ps1` (base, efeitos, energia, fso, latencia, privacidade, rede, teclado) | Cada `Set-Reg`/`Remove-Reg` vira entrada `registry` declarativa no `tweaks.json`, agrupada em tweaks lógicos (um toggle = uma intenção). O comentário/`Motivo` vira a chave i18n `oQueMuda`. Os valores do bloco `-Desfazer` viram `padrao` (usado no desfazer quando não existir backup). |
| Passos que não são registro (`powercfg`, `bcdedit`, `netsh`, `Set-Service`, Appx, MSI mode, core parking) | Tipo `ps1`: `assets/tweaks/<id>.ps1` + `<id>.undo.ps1`, reaproveitando a lógica original (`servicos.ps1`, `msi-mode.ps1`, `core-unparking.ps1`, `nagle.ps1`, `debloat.ps1`, `gpedit.ps1`, `amd.ps1`, `nvidia.ps1`). |
| `_scripts/_comum.ps1` | Portar pro `src/core`: releitura após gravar, contadores OK/pulado/erro e mutex `Global\AKARI_V5`. |
| `_scripts/otimizar-tudo.ps1` | Define os presets. O cabeçalho lista o que fica **fora** do fluxo automático e por quê (MSI Mode, Core unparking, FSO, Nagle, serviços agressivos, remoção de apps, OneDrive): esses itens **nunca** entram nos presets Seguro/Gamer; só no Extremo ou manual. |
| `CMD Executáveis/01..10 - *.bat` e `AVANCADO - *.bat` | Não importar os .bat; usar pra definir categorias, nomes e risco (AVANCADO = médio/alto). |
| `CMD Executáveis/DESFAZER/*` e `_scripts/desfazer-tudo.ps1` | Conferir que **todo** tweak migrado tem desfazer; vira o botão "Desfazer tudo" da aba Backup. |
| Arquivos novos de 11/12/2026: `01_Rede_TCPIP_Netsh.bat`, `02_Adaptador_Rede...ps1`, `03_Limpeza_Profunda.bat`, `03_Nagle_OFF_Jogos_TCP.ps1`, `04_DNS_Escolher.ps1`, `05_Hibernacao...bat`, `07_USB_HID...ps1`, `09_Dispositivos_Fantasmas...ps1`, `Energia Opcoes Ocultas.bat` | Migrar, mas **deduplicar** com `_scripts` (ex.: Nagle aparece duas vezes, FSO também). Quando dois fazem o mesmo, fique com o mais completo e registre no `DECISIONS.md`. `04_DNS_Escolher` é interativo: vira um seletor na UI (opções de DNS + "voltar ao automático"). |
| `GPEDIT/*.reg` | Viram tweaks `registry` declarativos (parse do .reg). Sufixo `_TESTE` → `"experimental": true`, risco médio, fora dos presets. `06c_DisablePagingExecutive_SO_16GB_ou_mais` → `"requisitos": { "ramMinGB": 16 }`. `Politicas_MegaPack_APLICAR.reg` vs `Equivalentes-Home.reg` → `"requisitos": { "edicao": "Pro" }` / `"Home"`. `10_HAGS_Ligar` → requisito de GPU/driver compatível. |
| `0-SEGURANCA/` | Ponto de restauração → aba Backup. DISM + SFC → aba Scripts, seção **Manutenção**. |
| `MANUTENCAO - *.bat`, `limpeza.ps1`, `manutencao.ps1`, `saude.ps1`, `corrigir.ps1` | Aba Scripts, seção **Manutenção** (risco, reversível ou não). "OneDrive - Desinstalar" = risco alto e não reversível, com aviso de arquivos só na nuvem. |
| `detector.ps1` | Reaproveitar a detecção de hardware em `Stats.ps1`/info do sistema (incluindo CPU híbrida, fabricante da GPU e edição do Windows), que alimenta os `requisitos`. |
| `_scripts/ATALHOS/*.url` e `*.lnk` | `config/atalhos.json` (URIs `ms-settings:` e comandos como `rstrui`, `devmgmt.msc`, `services.msc`, `dxdiag`) → nova seção **"Atalhos do Windows"** na aba Scripts: grade de botões de vidro pequenos. Não copiar os .lnk. |
| `NVIDIA/Akari V2.nip` + `Nvidia Profile/nvidiaProfileInspector/` | O único perfil real é **"Akari V2"** (os 3 perfis do mock eram exemplo). O Profile Inspector vai pra `assets/tools/` só se a licença permitir redistribuir; senão, download do release oficial com SHA256. |
| `AMD/` (`Otimizacao AMD.bat`, `Desfazer AMD.bat`, `CONFIGURACOES ADRENALIN.md`) | A aba "NVIDIA" vira **"GPU"**: detecta o fabricante; NVIDIA mostra os perfis .nip; AMD mostra os tweaks do `amd.ps1` + o guia do Adrenalin como checklist em cards. Mesmo visual do design. |
| `NVIDIA/NVCleanstall`, `Aplicativos/` (Geek Uninstaller, ParkControl, QuickCPU, Wintoys, ISLC) | **Não** comitar binários de terceiros (licença, tamanho e alerta de antivírus). Viram itens da aba Apps, categoria **"Ferramentas"**: winget quando existir um ID (confirme com `winget search`), senão download da versão fixada no site oficial com SHA256, senão botão "Abrir site oficial". |
| `ChrisTitus.bat` | Card "Ferramentas externas" → "Abrir WinUtil (Chris Titus)": abre um PowerShell elevado com `irm https://christitus.com/win \| iex`, com aviso de que é de terceiros. |
| `LOGS/`, `_scripts/estado/*.json` | Não migrar. Só leia os JSON de estado pra entender o formato do histórico. |

Adicione ao schema do `tweaks.json` os campos `experimental` (bool), `requisitos` (`ramMinGB`, `edicao`, `gpu`, `cpuHibrida`) e `padrao` (valores de fábrica). O Engine **esconde** os itens que não atendem aos requisitos, com um tooltip explicando o motivo.

## 1. Ambiente: instale o que faltar e siga

Antes de tudo, rode um diagnóstico e **instale sozinho** o que estiver faltando (escopo do usuário sempre que possível), registrando cada instalação em `SETUP.md`:

| Ferramenta | Checar | Instalar se faltar |
|---|---|---|
| Git | `git --version` | `winget install --id Git.Git -e --silent --accept-source-agreements --accept-package-agreements` |
| GitHub CLI | `gh --version` | `winget install --id GitHub.cli -e --silent ...` |
| PowerShell 7 (só pra tooling; o app roda em 5.1) | `pwsh -v` | `winget install --id Microsoft.PowerShell -e --silent ...` |
| Pester 5 | `Get-Module Pester -ListAvailable` | `Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser -Force -SkipPublisherCheck` |
| PSScriptAnalyzer | idem | `Install-Module PSScriptAnalyzer -Scope CurrentUser -Force` |

- Depois de instalar via winget, recarregue o PATH na sessão (`$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')`).
- Se uma instalação falhar, tente o método alternativo (ex.: release do GitHub, ou `Install-Module` com `-Repository PSGallery` após `Set-PSRepository PSGallery -InstallationPolicy Trusted`), registre e siga.
- **Windows Sandbox** só se eu autorizar na rodada de perguntas.

## 2. GitHub: use a minha conta já logada

- Confira com `gh auth status`. **Não** crie token nem mexa em configuração de conta. Se não estiver logado, essa é uma pergunta da rodada inicial.
- Crie o repositório com `gh repo create <nome> --private|--public --source . --remote origin` (conforme a resposta) e configure `main` como branch padrão.
- Fluxo por fase: branch `fase-N-<nome>` → commits pequenos em **Conventional Commits** (`feat:`, `fix:`, `test:`, `docs:`, `chore:`) → `gh pr create` com descrição (o que fez, como testou, decisões) → revisão pelo subagente **Revisor** → correções → `gh pr merge --squash --delete-branch`.
- Crie labels e um **milestone "v5.0.0"**, e abra issues pros itens que ficarem pra depois.
- No fim, crie o release **como rascunho** (`gh release create v5.0.0 --draft` com o zip e o `SHA256SUMS`). Quem publica sou eu.
- Configure um workflow `.github/workflows/ci.yml` em `windows-latest` que rode PSScriptAnalyzer + Pester + os checks de encoding e XAML em todo PR.

## 3. Subagentes: um objetivo cada, você integra

Use a ferramenta de subagentes (Task/Agent). Cada subagente recebe: o objetivo, os arquivos que **são dele** (só ele edita esses), os contratos/interfaces que precisa respeitar, a "definição de pronto" e a instrução de devolver um resumo curto (o que fez, testes, pendências). Rode em **paralelo** quando os arquivos não se cruzam; use worktrees isoladas quando houver risco de conflito.

| Subagente | Objetivo | Dono de |
|---|---|---|
| **Arquiteto** | Ler a spec, o `design/` e o pack V2 em `legacy/`; escrever `CLAUDE.md`, `docs/ARCHITECTURE.md` e os **contratos**: assinaturas das funções do core, schemas JSON (`config/schema/*.schema.json`) e a lista de chaves de i18n | `CLAUDE.md`, `docs/`, `config/schema/` |
| **Migrador** | `build/Migrate-Legacy.ps1` + migração completa do pack V2 conforme o "Mapa do pack V2", com um relatório `docs/MIGRACAO.md` (origem → id na v5 → tipo → risco → preset) | `build/Migrate*`, `config/*.json`, `assets/` |
| **Core** | `src/core/*` (Engine, Backup, Manifest, Log, Settings, Async, I18n) + testes Pester | `src/core/`, `tests/core/` |
| **Integrações** | `Winget.ps1`, `Nvidia.ps1`, `Stats.ps1`, `Backdrop.ps1` + testes com mocks | esses arquivos + `tests/integrations/` |
| **UI-Shell** | `MainWindow.xaml`, titlebar, sidebar recolhível, navegação, barra inferior, diálogos | `src/ui/MainWindow.xaml`, `src/ui/dialogs/`, `src/main.ps1` |
| **UI-Páginas** (até 2 em paralelo) | As 8 páginas fiéis ao PDF, ligadas ao core pelos contratos | `src/ui/pages/` |
| **Build/Release** | `Compile.ps1`, `bootstrap.ps1`, CI, `SHA256SUMS` | `build/`, `bootstrap.ps1`, `.github/` |
| **Revisor** (independente) | Revisar cada PR **sem ter escrito o código**: bugs, segurança (execução de scripts, elevação, download), PS 5.1, encoding, fidelidade ao design. Devolve uma lista de achados com severidade | só comenta; não edita |
| **QA** | No fim: rodar o checklist da Fase 6, testes de ponta a ponta no HKCU de teste (ou no Sandbox, se autorizado) e escrever `docs/QA-REPORT.md` | `tests/e2e/`, `docs/QA-REPORT.md` |

Ordem: (você monta a pasta) → Arquiteto → (Migrador ‖ Core ‖ Integrações ‖ UI-Shell) → UI-Páginas → Build/Release → QA. O Revisor entra em todo PR. Se dois subagentes precisarem mudar o mesmo contrato, **você** decide, atualiza o contrato e avisa os dois.

## 4. Padrão de qualidade ("pronto" = tudo isso verde)

- `Invoke-ScriptAnalyzer -Recurse -Severity Warning,Error` **sem nenhum achado** (exceções só com `SuppressMessage` justificado).
- Pester 5 passando, com cobertura do `src/core` **≥ 80%** (`-CodeCoverage`).
- Teste que carrega **cada** `.xaml` com `XamlReader` + o Theme e falha se der exceção ou se algum `x:Name` usado no PowerShell não existir.
- Teste de encoding: todo `.ps1` tem BOM UTF-8 e só caracteres ASCII; todo `.json`/`.xaml` é UTF-8 válido.
- Teste de manifesto: todos os JSON validam contra o schema, os ids são únicos e todo arquivo referenciado existe.
- Funções com `[CmdletBinding()]`, parâmetros tipados e validados, `Set-StrictMode -Version Latest`, `$ErrorActionPreference = 'Stop'` dentro do core, `try/catch` com mensagem útil no log, comment-based help nas funções públicas.
- Nada de código morto, TODO solto ou valor fixo de exemplo na UI.
- Lógica fora do XAML: o XAML só tem layout e bindings.

## 5. Segurança durante o desenvolvimento (não negociável)

- **Nunca aplique tweaks, imports de perfil NVIDIA, mudanças de serviço ou scripts do pack nesta máquina.** Ela é o meu PC de uso.
- Os testes do Engine usam **somente** `HKCU:\Software\AkariTest` (criada e apagada pelo próprio teste) e serviços/arquivos falsos via mocks do Pester.
- O teste de verdade do pack completo é só no Windows Sandbox, se autorizado. Se não for, deixe pronto o `tests/sandbox/Akari.wsb` e as instruções em `docs/QA-REPORT.md` pra eu rodar.
- Não crie ponto de restauração, não rode `bcdedit` e não mexa em `HKLM` fora de mocks.

## 6. Entrega final

Quando tudo estiver mergeado na `main` e o CI estiver verde, me entregue um relatório curto com:
1. Link do repo e do release rascunho.
2. O comando `irm ... | iex` final.
3. O que foi feito, por fase.
4. A lista do `DECISIONS.md` (as escolhas que você fez sozinho).
5. O resultado do QA e o que eu preciso testar manualmente (Sandbox / PC real).
6. As issues abertas pro futuro.

As fases da especificação (1 a 6) são o **plano de trabalho**: siga-as em sequência, **sem pausar** entre elas; a revisão de cada fase é feita pelo subagente Revisor, não por mim.

---

# Especificação

O design já está pronto e é a fonte da verdade visual:
- `design/Akari_Optimizer_v5 - Interface - Telas.pdf`: 9 telas em 1100×700 (Painel, Tweaks, Apps, NVIDIA, Scripts, Backup e Restauração, Log, Configurações, Tweaks em 900×600).
- `design/...Telas.html`: o mesmo export, com o CSS exato. O HTML é um bundle: os estilos de cada tela ficam no manifesto embutido (`__bundler/manifest`, base64 + gzip). Extraia se precisar de algum valor.
- `src/ui/Theme.xaml`: ResourceDictionary já com todos os tokens e estilos (cores, vidro, tipografia, Btn.*, Badge.*, Tag, Toggle, Check, Chip, NavItem, SearchBox, Slider.Neutral, Progress, ScrollBar, ToolTip). **Use as chaves desse arquivo; não crie cores fora dele.** Se faltar algum estilo, adicione no próprio Theme.xaml no mesmo padrão.

O app: pack de otimização pra Windows 10/11 voltado a gamers, com interface no modelo do **WinUtil do Chris Titus**: **PowerShell 5.1 + WPF (XAML via `XamlReader`)**, sem .exe, distribuído com `irm <url> | iex`.

## Regras do produto

1. **Compatível com Windows PowerShell 5.1** (é o que vem no Windows). Nada de `??`, ternário `? :`, `ForEach-Object -Parallel`, `using namespace` depois de código, nem classes PS que dependam de 7.x.
2. **Encoding (bug antigo do projeto):**
   - Todo `.ps1` salvo em **UTF-8 com BOM**. `.xaml` e `.json` salvos em UTF-8 e lidos SEMPRE com `[IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)`.
   - **Nenhum texto de interface com acento dentro de `.ps1`.** Os textos ficam em `i18n/pt-BR.json` (e `en.json`). Os `.ps1` contêm só ASCII.
   - Ícones = glifos da Segoe Fluent Icons por código (`[char]0xE713`), nunca emoji.
3. **Sem `x:Class` e sem handlers no XAML.** Os eventos são ligados no PowerShell (`$el.Add_Click({...})`). Os elementos são achados por `x:Name` (gere um helper que popula uma hashtable `$UI` com todos os nomes, igual ao WinUtil).
4. **A UI nunca trava:** todo trabalho (aplicar tweaks, winget, restore point, NPI, medições) roda em **runspace** separado. A UI só é atualizada via `$window.Dispatcher.Invoke()`. Crie um helper `Invoke-Async { } -OnProgress { } -OnDone { }`.
5. **Segurança primeiro:**
   - Self-elevate no início: se não for admin, relança com `Start-Process powershell -Verb RunAs` passando os mesmos argumentos.
   - Antes de qualquer aplicação: ponto de restauração (se ligado nas configurações) + backup dos valores anteriores.
   - `Checkpoint-Computer` tem limite de 1 ponto a cada 24h: grave `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore` → `SystemRestorePointCreationFrequency` = 0 (DWord) antes de criar, e rode `Enable-ComputerRestore -Drive "$env:SystemDrive\"` se a proteção estiver desligada.
   - Itens de risco **alto** nunca vêm pré-selecionados e exigem uma segunda confirmação (configurável).
   - Nada de telemetria, nada de download de binário sem verificação de SHA256.
6. **Números reais:** o card "Antes × Depois" e qualquer estatística mostram apenas medições feitas na máquina do usuário. Sem medição → estado vazio ("Meça antes de otimizar"). Nunca use valores fixos de exemplo.

## Estrutura do repositório

```
akari-optimizer/
├─ CLAUDE.md                  # resumo destas regras pra sessões futuras
├─ bootstrap.ps1              # entrada do irm|iex
├─ src/
│  ├─ main.ps1                # admin check, carrega tema/janela/páginas, liga eventos
│  ├─ core/
│  │  ├─ Async.ps1            # runspaces + Dispatcher
│  │  ├─ Backdrop.ps1         # P/Invoke DWM (Mica/Acrylic, dark mode, cantos)
│  │  ├─ Manifest.ps1         # carrega e valida os JSON
│  │  ├─ Engine.ps1           # aplica/desfaz/detecta por tipo
│  │  ├─ Backup.ps1           # restore point + backup/restore de registro
│  │  ├─ Winget.ps1
│  │  ├─ Nvidia.ps1
│  │  ├─ Stats.ps1            # CPU/RAM/processos ao vivo + snapshots antes/depois
│  │  ├─ Log.ps1              # log em memória + arquivo, níveis INFO/OK/AVISO/ERRO
│  │  ├─ Settings.ps1         # %ProgramData%\Akari\settings.json
│  │  └─ I18n.ps1
│  └─ ui/
│     ├─ Theme.xaml
│     ├─ MainWindow.xaml      # titlebar custom + sidebar + host de páginas + barra inferior
│     ├─ pages/  Painel.xaml Tweaks.xaml Apps.xaml Gpu.xaml Scripts.xaml Backup.xaml Log.xaml Config.xaml
│     └─ dialogs/ ConfirmApply.xaml Progress.xaml Result.xaml RebootBanner.xaml AdminRequired.xaml
├─ config/  tweaks.json apps.json gpu.json scripts.json atalhos.json presets.json
├─ i18n/    pt-BR.json en.json
├─ assets/
│  ├─ tweaks/   (.reg .ps1 .bat legados do pack)
│  ├─ scripts/  (scripts avulsos da aba Scripts)
│  ├─ nvidia/   (*.nip)
│  └─ tools/    nvidiaProfileInspector/
├─ build/   Compile.ps1   # gera o pacote de release
├─ design/  (export do Claude Design: .html + .pdf)
├─ legacy/  (cópia local do pack V2; no .gitignore, nunca vai pro repo)
├─ docs/    ARCHITECTURE.md PROMPT.md QA-REPORT.md
├─ .github/workflows/ci.yml
└─ tests/   *.Tests.ps1 (Pester 5) + sandbox/Akari.wsb
```

## Manifesto (o coração do app)

A UI é 100% gerada a partir dos JSON. Para adicionar um tweak, basta uma entrada nova; não se mexe em XAML.

`config/tweaks.json`, um item por tweak:

```json
{
  "id": "mmcss-games-priority",
  "nome": "tweak.mmcss.nome",
  "descricao": "tweak.mmcss.desc",
  "oQueMuda": "tweak.mmcss.muda",
  "comoDesfazer": "tweak.mmcss.desfaz",
  "categoria": "desempenho",
  "tipo": "registry",
  "risco": "baixo",
  "reiniciar": false,
  "reversivel": true,
  "presets": ["gamer", "extremo"],
  "registry": [
    { "path": "HKLM:\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Multimedia\\SystemProfile\\Tasks\\Games",
      "name": "Priority", "type": "DWord", "value": 6 },
    { "path": "HKLM:\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Multimedia\\SystemProfile\\Tasks\\Games",
      "name": "Scheduling Category", "type": "String", "value": "High" }
  ]
}
```

Os campos de texto são chaves de i18n. Tipos suportados e como o `Engine.ps1` trata cada um:

| tipo | aplicar | desfazer | detectar estado (toggle) |
|---|---|---|---|
| `registry` (declarativo, **preferido**) | lê o valor atual → salva no backup JSON → `Set-ItemProperty`/`New-Item` | restaura o valor do backup ou apaga se não existia | compara os valores atuais com os do manifesto |
| `regfile` (.reg legado) | parseia as chaves do arquivo → `reg export` de cada uma pro backup → `reg import` | `reg import` do backup | campo opcional `detect` |
| `ps1` | `powershell -NoProfile -ExecutionPolicy Bypass -File <aplicar>` | `-File <desfazer>` (obrigatório se `reversivel: true`) | `detect`: script que retorna `$true`/`$false` |
| `bat` | `cmd /c "<aplicar>"`, capturando stdout/stderr + exit code pro log | `<desfazer>` | `detect` opcional, senão usa o histórico local |
| `service` | grava o StartupType anterior → `Set-Service` | restaura | `Get-Service` |

- Valide o JSON na carga (ids únicos, arquivos existem, risco ∈ {baixo, medio, alto}, `reversivel` exige desfazer). Item inválido é ignorado com AVISO no log, sem derrubar o app.
- A migração do pack V2 é feita por `build/Migrate-Legacy.ps1` (ver "Mapa do pack V2").
- `presets.json`: `seguro` / `gamer` / `extremo` → lista de ids. O Extremo sempre abre o modal de revisão em vez de aplicar direto.

`apps.json`: `{ "id": "Mozilla.Firefox", "nome": "Firefox", "categoria": "navegadores" }`
- Instalar: `winget install --id <id> -e --silent --accept-source-agreements --accept-package-agreements`
- Status: rode `winget list --accept-source-agreements` uma vez, faça o parse e compare os ids. Atualizações: `winget upgrade` (parse). Se o módulo `Microsoft.WinGet.Client` estiver disponível, prefira `Get-WinGetPackage`.
- Sem winget → estado vazio com botão "Instalar App Installer" (abre a Store).

`nvidia.json`: perfis com `arquivo`, `risco` e `resumo` (os chips da tela: Baixa latência, V-Sync, Energia...).
- Detecta GPU NVIDIA via `Get-CimInstance Win32_VideoController`; driver via `nvidia-smi --query-gpu=driver_version --format=csv,noheader` (se existir).
- Antes de importar: exporta o perfil atual pro backup. Import silencioso com o Profile Inspector incluído em `assets/tools` (confira a flag na versão incluída; as builds atuais aceitam `-silentImport <arquivo.nip>`).
- Antes de importar, avisa se houver jogo aberto (lista simples de processos conhecidos).

`scripts.json`: scripts avulsos com `arquivo`, `risco`, `reiniciar` e `reversivel`. A tela mostra o conteúdo read-only antes de executar.

## Backup e log

- Pasta: `%ProgramData%\Akari\` → `backups\AAAA-MM-DD_HHmm\` (um JSON por aplicação com os valores anteriores e os .reg exportados), `logs\`, `settings.json`, `stats.json`, `history.json`.
- A timeline da aba Backup é montada com `history.json` + `Get-ComputerRestorePoint`.
- Log no formato `HH:mm:ss.fff NIVEL mensagem`, com prefixo `[reg]`/`[ps1]`/`[bat]` por item, igual à tela 7. Exportar `.txt`.

## Estatísticas (Painel)

- Ao vivo a cada 1s (DispatcherTimer + leitura em runspace):
  - CPU: `System.Diagnostics.PerformanceCounter('Processor','% Processor Time','_Total')`
  - RAM: `Microsoft.VisualBasic.Devices.ComputerInfo` (Add-Type Microsoft.VisualBasic)
  - Processos/threads: `[Diagnostics.Process]::GetProcesses()`
  - Sparkline de 60 pontos com `Polyline`.
- Snapshot "idle": botão "Medir agora", que espera 30s de ociosidade e tira a média de 10 amostras (RAM usada, nº de processos, serviços rodando). O primeiro snapshot vira "Antes"; após aplicar e reiniciar, o app sugere medir de novo → "Depois". Tudo salvo em `stats.json` com data e preset.
- Info do sistema via CIM (CPU, GPU, RAM + velocidade, versão/build do Windows, disco do sistema + espaço livre), com cache na abertura.

## Janela e vidro

- `WindowStyle=None` + `WindowChrome` (CaptionHeight 40, ResizeBorderThickness 6, GlassFrameThickness -1), `AllowsTransparency=False` (performance). Tamanho 1100×700, mínimo 900×600.
- `Backdrop.ps1` com P/Invoke `DwmSetWindowAttribute`:
  - `DWMWA_USE_IMMERSIVE_DARK_MODE` (20) = 1
  - `DWMWA_WINDOW_CORNER_PREFERENCE` (33) = 2 (cantos arredondados)
  - `DWMWA_SYSTEMBACKDROP_TYPE` (38) = 3 (Acrylic) ou 2 (Mica), só no Windows 11 build ≥ 22621
  - Para o backdrop aparecer: Background da janela transparente, `HwndSource.CompositionTarget.BackgroundColor = Transparent` e `DwmExtendFrameIntoClientArea` com margens -1.
- Fallback (Win10, build antiga ou "Intensidade do vidro" = 0): fundo `B.WindowFallback` do tema, sem blur.
- **Intensidade do vidro (slider 0–100):** escala o alpha de `C.Glass`/`C.GlassTop` em runtime (recria os brushes e substitui no dicionário). 0 = cards sólidos `#FF17171A`.
- WPF não faz blur por elemento de forma barata: **não** use `BlurEffect` atrás de cards. O vidro é preenchimento translúcido + highlight + borda (já no tema). `DropShadowEffect` só em cards grandes (estilo `Glass`); linhas de lista usam `Glass.Flat`.
- Sidebar recolhível (220 → 56px, só ícones) com animação de 200ms; recolhe automaticamente abaixo de 1000px de largura (tela 9 do design).

## Fases

**Fase 1: Esqueleto e tema**
`main.ps1` + `MainWindow.xaml` + `Backdrop.ps1` + `Async.ps1` + `I18n.ps1`. Titlebar custom, sidebar com os 8 itens (`NavItem`; "NVIDIA" vira "GPU"), troca de página, barra inferior, rodapé "Administrador · v5.0.0 · canal estável". Páginas vazias com título. Critério: abre em < 2s, arrasta/maximiza/redimensiona, vidro funciona no Win11 e o fallback no Win10.

**Fase 2: Núcleo sem UI**
`Manifest`, `Engine`, `Backup`, `Log`, `Settings` + migração do pack V2. Testes Pester usando uma chave de teste em `HKCU:\Software\AkariTest` (aplicar → detectar → desfazer → conferir que voltou ao valor original, inclusive "não existia").

**Fase 3: Páginas, fiel ao PDF**
Painel → Tweaks → Apps → GPU (NVIDIA/AMD) → Scripts (+ Manutenção e Atalhos do Windows) → Backup → Log → Configurações. Listas com `ItemsControl` + `DataTemplate` ligados a `ObservableCollection` de `PSCustomObject` (ou classes C# via `Add-Type` se precisar de `INotifyPropertyChanged`). Use `VirtualizingStackPanel` na lista de tweaks. A linha de tweak expande (ⓘ) mostrando "O que muda / Como desfazer" em mono, como na tela 2.

**Fase 4: Fluxos que não estão no design (siga o mesmo sistema visual)**
- `ConfirmApply`: resumo agrupado por risco, contagem de reinícios, checkbox "Criar ponto de restauração antes" marcado; itens altos listados em destaque e segunda confirmação.
- `Progress`: overlay com barra, item atual e mini-log ao vivo; botão Cancelar (termina o item atual e para).
- `Result`: sucesso / parcial (lista do que falhou + "Ver no log") / erro.
- `RebootBanner`: faixa no topo do conteúdo com "Reiniciar agora / Depois".
- `AdminRequired`: só aparece se a auto-elevação falhar.
- Estados vazios e skeletons (retângulos `Glass.Flat` pulsando a opacidade de 0.5 a 1).

**Fase 5: Distribuição**
- `build/Compile.ps1`: gera `dist/akari-v5.zip` (src + config + i18n + assets) + `SHA256SUMS`.
- `bootstrap.ps1` (o que roda no `irm | iex`): checa a versão no GitHub Releases (`KhadaRyuuku/<repo definido na rodada de perguntas>`), baixa o zip pra `%ProgramData%\Akari\app\<versao>`, verifica o SHA256, extrai e roda `main.ps1` elevado. Força TLS 1.2 (`[Net.ServicePointManager]::SecurityProtocol`). A segunda execução reutiliza o cache se a versão for igual.
- "Checar atualizações ao abrir" usa a mesma API de releases.

**Fase 6: QA**
- `tests/sandbox/Akari.wsb` (Windows Sandbox) que mapeia o repo e roda o app.
- Checklist: rodar sem admin, sem winget, sem GPU NVIDIA, com proteção do sistema desligada, com 0 de vidro, em 900×600, com escala de tela de 150%, e aplicar + desfazer todos os presets.

## Correções em relação ao design

- O slider "Intensidade do vidro" saiu **azul** no mock: use `Slider.Neutral` do tema.
- No mock, "Desativar mitigações Spectre/Meltdown" aparece ligado: risco alto **nunca** vem pré-selecionado.
- Os números da tela (Ryzen 5 5600, 2,9 GB → 1,6 GB etc.) são placeholders; tudo vem da máquina real.
- Fonte: o export usa Inter como fallback web; no app use as `FontFamily` do tema (Segoe UI Variable / Segoe UI / Cascadia Mono / Segoe Fluent Icons).

