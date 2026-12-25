# Decisões do projeto

Formato: **contexto → opção escolhida → alternativa descartada**. Cada decisão tomada sem consulta durante o projeto fica aqui para revisão.

## Rodada inicial de perguntas (15/12/2026)

| # | Tema | Resposta |
|---|---|---|
| Q1 | Repositório | `KhadaRyuuku/akari-optimizer`, **privado** até o release. Conta sem repos anteriores (`gh repo list` vazio): repo novo. |
| Q2 | Binários polêmicos | **Defender Remover fora da v5.** **EXM Free Tweaking Utility só como link** para o site oficial. |
| Q3 | Licença / Discord | **MIT** + Discord `https://discord.gg/swhW4H7npy` na tela Sobre. |
| Q4 | Windows Sandbox | **Não ativar.** Testes de integração só em `HKCU:\Software\AkariTest`; `tests/sandbox/Akari.wsb` + roteiro em `docs/QA-REPORT.md`. |
| Q5 | Pasta do projeto | `%USERPROFILE%\dev\akari-optimizer` |
| Q6 | Tema claro | **Só escuro na v5.** "Claro" visível porém desabilitado com tooltip "em breve" + issue no milestone seguinte. |

## Decisões autônomas

### D-001 · Identidade dos commits
- **Contexto:** `git config user.name/user.email` vazios na máquina.
- **Escolha:** config **local do repo** com `KhadaRyuuku` e o e-mail *noreply* do GitHub (`<id>+KhadaRyuuku@users.noreply.github.com`).
- **Descartada:** `git config --global` (mexe na máquina toda) ou e-mail pessoal (exposição).

### D-002 · Pester 5 fixado em 5.7.1
- **Contexto:** `Install-Module Pester -MinimumVersion 5.5` instalou o 6.3.0; a spec pede Pester 5.
- **Escolha:** instalar também o 5.7.1 e importar sempre com `-RequiredVersion 5.7.1` (local e CI).
- **Descartada:** usar Pester 6 (mudanças de assertions e de configuração ainda não exigidas pela spec).

### D-003 · Ordem da migração
- **Contexto:** a seção 0.5 manda migrar antes do primeiro commit; a seção 3 coloca o Migrador depois do Arquiteto (precisa do schema).
- **Escolha:** primeiro commit só com a estrutura; a migração entra na fase 2 pelo Migrador, já validando contra `config/schema/`.
- **Descartada:** migrar sem schema e retrabalhar depois.

### D-004 · Design legível em `design/extracted/`
- **Contexto:** o HTML do design é um bundle (base64 + gzip) com fontes embutidas; o PDF não renderiza nesta máquina (sem poppler).
- **Escolha:** extrair cada tela para `design/extracted/NN-*.html` (sem as fontes), mais `component-titlebar.html`, `component-sidebar.html` e `09-tweaks-component.html`. É a referência de CSS exata para as páginas.
- **Descartada:** reler o bundle de 16 MB a cada consulta.

### D-005 · Mitigações Spectre/Meltdown
- **Contexto:** o design mostra o tweak e o preset Extremo diz "desliga mitigações", mas o pack V2 não tem esse tweak (só existe dentro do Defender Remover, que ficou fora).
- **Escolha:** tweak novo `mitigacoes-cpu-off` (`FeatureSettingsOverride=3`, `FeatureSettingsOverrideMask=3`), **risco alto**, `reiniciar: true`, só no preset **Extremo** (que sempre abre revisão) e nunca pré-selecionado; desfazer = remover os valores (padrão do Windows é ausente).
- **Descartada:** omitir (quebra o design) ou colocar no Gamer (raio de dano alto demais).

### D-006 · NVIDIA Profile Inspector
- **Contexto:** o pack traz a build 3.0.1.7 sem licença ao lado; o oficial (Orbmu2k, **MIT**) está em v3.0.2.3. O V2 documentou que o 3.x abre uma janela de confirmação mesmo com `-silentImport`.
- **Escolha:** **não comitar o .exe.** `assets/tools/nvidiaProfileInspector/tool.json` fixa versão, URL do release oficial e SHA256 do zip (`e2d12f0956377efd0021bf5b1f63e5b05ecd6732a311274db679dbe598ad4e61`). O `Compile.ps1` baixa, confere o hash e embute no zip de release com o texto da licença MIT; em runtime, se faltar, o app baixa e confere o mesmo hash. Import: 2.x → `-silentImport` oculto; 3.x → janela visível e espera, sem `[OK]` falso (a partir da 3.0.2.3, também oculto: D-031).
- **Descartada:** comitar o binário antigo do pack (não dá pra provar a procedência e dispara antivírus).

### D-007 · Async sem scriptblock entre threads
- **Contexto:** a spec pede atualizar a UI via `Dispatcher.Invoke()`; invocar scriptblock de um runspace em outro thread é frágil no PS 5.1.
- **Escolha:** workers só enfileiram **dados** numa `ConcurrentQueue`; um `DispatcherTimer` (75 ms) no thread da UI drena a fila e chama `OnProgress`/`OnDone`. A UI continua sendo tocada só no thread dela (ARCHITECTURE §11).
- **Descartada:** `Dispatcher.Invoke` com scriptblock vindo do worker.

### D-008 · Modos de desenvolvimento `-NoElevate` e `-DryRun`
- **Contexto:** o app tem de ser testado de ponta a ponta nesta máquina, que é o PC de uso, sem aplicar nada.
- **Escolha:** `main.ps1 -NoElevate` (sem UAC) e `-DryRun` (toda função que muda o sistema passa por `ShouldProcess`, loga `[simulacao]` e devolve `simulado`; nada em `backups\`/`history.json`). Faixa "Modo simulação" na UI (ARCHITECTURE §19).
- **Descartada:** testar só peças isoladas e nunca o app inteiro.

### D-009 · Referências visuais em PNG
- **Contexto:** o PDF do design não renderizava (sem poppler).
- **Escolha:** Poppler instalado via winget (escopo do usuário); as 9 telas em `design/png/*.png` 1:1 (1100×700 e 900×600) e o helper `tests/_lib/AkariRender.ps1` que renderiza um XAML em PNG e compara.
- **Descartada:** comparar só lendo o CSS.

### D-010 · Donos das strings depois da fase 0
- **Contexto:** vários subagentes precisam de chaves novas em `i18n/<lang>.json` ao mesmo tempo.
- **Escolha:** qualquer subagente pode **acrescentar** chaves (nunca editar ou remover as existentes), sempre nos dois idiomas; no merge o orquestrador faz a união das chaves quando houver conflito de linha. Strings do manifesto continuam só no `*.manifest.json` (Migrador).
- **Descartada:** um único dono das strings (serializaria o trabalho paralelo).

### D-011 · Respostas às ambiguidades da fase 0
- **Toggle da linha de tweak = seleção** (estado detectado vira badge). Bate com o rodapé do design ("12 selecionados · Aplicar · Desfazer selecionados") e garante que risco alto nunca venha pré-selecionado.
- **Política `DisableSR`** (GPO): só reporta, não remove a política. Mexer em GPO é mudança de segurança que o usuário não pediu.
- **Export do perfil NVIDIA no 3.x:** o subagente Integrações confirma `-exportCustomized` na v3.0.2.3; se não exportar, segue com AVISO e sem backup do perfil (honesto, sem `[OK]` falso).

### D-012 · Decisões do Arquiteto (fase 0)
Lista completa em `docs/ARCHITECTURE.md` §21. As que o usuário mais sente:
1. **`presets.json` é a única fonte dos presets**; o tweak não tem campo `presets`.
2. Campo **`avancado: true`** marca o que fica fora do fluxo automático (MSI Mode, Core unparking, FSO, Nagle, serviços agressivos, remoção de apps). Esses itens nunca entram em Seguro/Gamer, e há teste que cobra isso.
3. Tweaks com `opcoes` (DNS) ficam fora de todos os presets.
4. Categorias: as 8 do design + `entrada` (mouse e teclado), `politicas` e `apps` (apps nativos).
5. A frequência de ponto de restauração é zerada **só durante** a criação e o valor original volta depois. Falha no ponto **aborta a aplicação só se não existir nenhum ponto**.
6. Restaurar ponto do sistema abre o `rstrui.exe`. O app nunca chama `Restore-Computer`.
7. O registro é lido e gravado pela API .NET em 64 bits; `main.ps1` relança em 64 bits se precisar.
8. `.reg` é desfeito valor a valor (parse do arquivo), não só com `reg import`.
9. Backdrop `Auto` = Mica; o hover do vidro tem base `#1E1E21`, para continuar visível com vidro 0.
10. Log em UTF-8 com BOM, com retenção de 30 dias.
11. WinUtil fica num card "Ferramentas externas" (Apps › Ferramentas); os atalhos do Windows viram o terceiro chip da tela Scripts.
12. Diálogo genérico `Message.xaml` para confirmações, para não cair no MessageBox do Windows.
13. `src/core/Net.ps1` (Integrações) concentra download com SHA256 e consulta de releases.

### D-013 · `bootstrap.ps1` da release sem BOM
- **Contexto:** a regra do repositório é `.ps1` em UTF-8 com BOM, mas `irm | iex` falha com BOM no início da string (verificado no 5.1).
- **Escolha:** a cópia do repositório mantém o BOM; o `Compile.ps1` grava a cópia da release **sem BOM** e só ASCII. O comando oficial aponta para o asset da release, nunca para o `raw.githubusercontent.com`.

### D-014 · Bootstrap carimbado
- **Escolha:** o `Compile.ps1` substitui `@@AKARI_VERSION@@` / `@@AKARI_ZIP_SHA256@@` no bootstrap da release. Sem carimbo, o hash vem do `SHA256SUMS` da mesma release, e a tela avisa que isso é mais fraco.
- **Limite honesto:** o carimbo protege contra zip corrompido ou trocado, não contra release comprometida.
- **Consequência:** `irm | iex` exige repositório e release **públicos**; enquanto o repo for privado, o teste é pelo zip local.

### D-015 · Segurança do processo elevado
ACL travada em `%ProgramData%\Akari`; override de DataRoot só sem admin, com `-NoElevate` ou `-DryRun`; cache de DLL só em pasta admin-only, carregado por `Assembly.Load(byte[])` após conferir o hash; executáveis por caminho absoluto. Detalhes em ARCHITECTURE §22.1.

### D-016 · Risco alto exige ponto de restauração novo
Item `alto` marcado ou preset Extremo: checkbox do ponto travado e lote abortado se não sair um ponto **novo** (`-RequireNewRestorePoint`). ARCHITECTURE §22.5.

### D-017 · Nomes ditados pelo lint
Renomes para verbos aprovados/substantivos no singular (`ConvertTo-AkariBindableItem`, `Get-AkariI18nDictionary`, `Write-AkariProgress`, `Sync-Akari<Pagina>Page`, `Invoke-Akari*Flow`) e `SupportsShouldProcess` nas funções que gravam. ARCHITECTURE §22.3.

### D-018 · Ajustes das fases 1-2
- Sidebar recolhida com **56 px** (o PNG mostra 64 px).
- Entradas `HKU\` do pack V2 **não** foram migradas (`HKEY_USERS\.DEFAULT` é o perfil da tela de logon, sem efeito na sessão do usuário, e o schema só aceita HKLM/HKCU; lista em `docs/MIGRACAO.md`).
- PR #4 foi fechado e substituído pelo #8 (fixture com o inventário real de programas trocado por amostras sintéticas, histórico reescrito com `--force-with-lease`); PR #6 foi substituído pelo #9 (rebase limpo sobre o main).
- O CI roda **elevado**: testes que dependem de "sem admin" fixam `Test-AkariAdmin` por mock.
- Itens menores da migração adiados para a v5.1.0: issue #7.

### D-019 · Página Painel
- "Revisar" do Extremo abre o `ConfirmApply` (`Invoke-AkariApplyFlow -Preset extremo`), como na §15/§22.5. Nada é aplicado antes da confirmação.
- "Último backup" é o mais recente entre as sessões de backup do registro e os pontos de restauração.
- Tamanho do disco em unidades decimais (931 GiB aparece como "1 TB", como o disco é vendido); espaço livre em GiB.
- Proteção do sistema ilegível sem admin (`Habilitada = $null`): a página diz que não deu para ler, sem afirmar ligada ou desligada.

### D-020 · Página Tweaks
- Carregar um preset seleciona todos os itens dele, inclusive os `avancado`; só os de risco alto ficam desmarcados (§22.5). A seleção em massa por categoria exclui risco alto, `avancado` e `experimental`.
- Mexer na seleção depois de carregar um preset sai do modo preset: o lote não é registrado como preset.
- Estados `desconhecido` e `nao-aplicado` não têm selo, só tooltip (§9.1).
- O `ComboBox` de opções tem estilo local em `Tweaks.xaml` (o Theme não traz um).

### D-021 · Página Apps
- WinUtil: confirmação de perigo mostrando o comando `irm https://christitus.com/win | iex` e só depois abre o `powershell.exe` por caminho absoluto. É código de terceiros que o usuário escolhe rodar: o Akari não baixa nem confere hash dele, e o aviso diz isso. Em `-DryRun` nada abre.
- Selos e chips usam raio fixo: um raio maior que a metade da altura vira elipse no WPF. Hoje são `R.Badge` = 10 e `R.Pill` = 14.

### D-022 · Página GPU
- Não há botão avulso para baixar o Profile Inspector: o download (com SHA256) só acontece dentro do fluxo de importação.
- Importar um `.nip` do PC grava `nvidiaPerfilAtivo` com `id = 'arquivo'` e o nome do arquivo; nenhum perfil do pack fica marcado como ativo.
- "Restaurar padrão do driver" em `-DryRun` não abre o Inspector (só log e aviso).
- Com NVIDIA e AMD no mesmo PC, a página mostra NVIDIA. Intel ou nenhuma GPU: estado vazio.
- A página AMD não tem design próprio e segue o vocabulário visual da NVIDIA.

### D-023 · Página Scripts
- Atalhos do Windows passam por uma lista de permitidos por programa (`Get-AkariAtalhoTargetError`), no carregador do manifesto e de novo antes de abrir.
- Atalhos abrem também em `-DryRun`: só abrem uma janela, e qualquer mudança depende de um clique do usuário nela.
- O visualizador de código faz o papel do "o que faz" e só lê dentro de `assets\scripts\`.

### D-024 · Página Log
- Exportar o log é permitido em `-DryRun`: copia dados do próprio app para um arquivo que o usuário escolhe.
- Copiar usa a seleção na ordem do log ou, sem seleção, o filtro atual. Ctrl+C copia só a seleção e Esc limpa. Exportar respeita o filtro.
- O cursor piscante e o relógio só rodam com a página visível e a janela não minimizada.

### D-025 · Página Backup
- Excluir um backup manda a pasta para a **Lixeira** (`Move-AkariItemToRecycleBin`). Se não couber lá, o Windows pergunta antes de apagar de vez, e cancelar não apaga nada.
- Só sai pasta filha direta de `Backups`, com nome de sessão e `session.json`. Links (junctions) são recusados na sessão, na pasta de backups e na de dados.
- Só dá para excluir ponto de restauração que o Windows marca como criado pelo Akari, conferido de novo na hora de excluir.
- Excluir uma sessão de aplicação ou de desfazer avisa que o Desfazer passa a usar o backup anterior.
- "Ativar proteção" explica, pergunta e só então abre a janela do Windows; o Akari não liga a proteção por esse botão.
- "Desfazer tudo" fica no rodapé: não está no PNG, mas a §15 exige.

### D-026 · Comparação visual das páginas
Cada página tem `docs/screens/<pagina>-comparacao.png` (design × render do XAML), gerado por `build/New-AkariScreenComparison.ps1`. O percentual é a parte dos pixels que ficou igual (com tolerância): dados de exemplo, sidebar de 56 px, fundo sem Mica no Windows 10 e fontes explicam o que falta para 100%.

### D-027 · Página Configurações
- Pasta de dados, logs e estado do Profile Inspector ficam em um card compacto "Dados", que não está no PNG mas está na §15. O Inspector é só leitura: nada é baixado por essa página.
- Animações, canal de atualização e estado da sidebar ficaram de fora: os dois primeiros não existem no schema de configurações, e a sidebar já tem o botão próprio.
- O tema Claro aparece desabilitado com "Em breve" (só escuro na v5).
- Atualizar pede confirmação, porque fecha o app. "Checar agora" roda em segundo plano.
- O vidro muda ao vivo e só grava ao soltar o controle ou 0,5 s depois. Trocar o idioma pede confirmação e volta para esta página.

### D-028 · Narrador e UI Automation
- Filtros, interruptores e o menu lateral reagem a `Checked`/`Unchecked`, não a `Click`: o Narrador muda o estado sem gerar clique. Descartado: tratar só mouse e teclado.
- Na lista de tweaks o `Click` continua e uma conferência adiada cobre o Narrador, porque linhas que entram na tela também disparam `Checked` e limpariam o preset carregado.
- Todo controle com ícone tem nome acessível, cobrado por `tests/Completeness.Tests.ps1`.

### D-029 · Testes e QA
- A cobertura usa tracing em vez de breakpoints: mesmo resultado, em cerca de um quinto do tempo de CI.
- Os presets são aplicados e desfeitos com o registro redirecionado para `HKCU:\Software\AkariTest` e serviços em memória. Itens `ps1` só rodam na Sandbox: executá-los aqui mudaria este PC. Lá rodam os três presets e um lote com os itens fora deles; os que não têm detecção ou não atendem aos requisitos da Sandbox saem listados no resultado, para conferir à mão.
- O kit da Sandbox se recusa a aplicar qualquer coisa fora dela.

### D-030 · Teste real na Sandbox
- **O PowerShell da Sandbox fechava com -65536 por causa do .NET, não do AMSI.** O registro do provedor do Defender existe lá, mas apagá-lo não mudou nada. O que falta é `vcruntime140_1_clr0400.dll`: a Sandbox usa os arquivos do .NET 4.8.1 do PC com a lista de arquivos do 4.8. `Start-AkariSandbox.ps1` leva as DLLs do PC e `Logon.cmd` copia só as que faltam. Descartado: `reg delete` dos provedores AMSI, que não resolve e deixaria a Sandbox diferente de um Windows normal.
- `Logon.cmd` grava tudo em `logon.log`, inclusive quando o PowerShell nem abre, e se recusa a rodar fora da Sandbox.
- Um item só sai do teste quando o próprio Windows recusa a operação **sem o Akari** (`powercfg`, `MSPower_DeviceEnable`). O resultado lista cada um com o motivo. Descartado: aceitar o erro do app como "limite da Sandbox".
- Os lotes desfazem só o que aplicaram. Item que já estava aplicado não tem backup, e desfazer levaria ao padrão do Windows.
- Toda função de `src` tem nome único, cobrado por `tests/Completeness.Tests.ps1`: os arquivos carregam no mesmo escopo, e a última definição ganha em silêncio.
- "Desfazer tudo" continua listando o que o Akari não aplicou, para quem vem do pack antigo, mas desmarcado. Descartado: tirar da lista.
- Uma limpeza (sem desfazer e sem detecção) roda sempre, mesmo que o histórico diga que já rodou.

### D-031 · Teste em PC real
- **Desfazer devolve o que estava antes, nunca o padrão do Windows.** Os scripts guardam em `estado\<id>.json` o valor de cada ajuste e também quais **não existiam**; desfazer apaga esses. Se a leitura falhar, nada é mudado. O padrão do Windows só entra quando não há esse registro, com `[AVISO]`.
- **Plano de energia sem "Alto desempenho":** o Akari cria uma cópia do "Desempenho Máximo", que fica escondido no Windows, com o tempo de disco do "Alto desempenho". Desfazer volta ao plano anterior e apaga a cópia. Descartado: `powercfg -restoredefaultschemes`, que apagaria os planos do dono do PC.
- **NVIDIA sem janela:** a 3.0.2.3 importa em silêncio, mas o padrão dela é `Replace`, que zera o perfil. O app sempre diz o modo: `-mergeImport` para perfis e `-replaceImport` para devolver um backup. Como o Inspector sai com código 0 mesmo quando um perfil falha, o app exporta de novo e compara; só então diz `[OK]`. Com o Inspector aberto a importação é recusada, porque ele receberia o arquivo e responderia antes de importar. Descartado: manter a janela e explicar os botões, porque um clique errado apaga os ajustes da pessoa.
- **Estado dos itens de energia:** um ajuste que o plano não guarda vale o padrão do Windows para aquele tipo de plano, lido do registro. Conferido contra o `powercfg /qh`.

### D-032 · Repositório público separado
- **Contexto:** o `irm | iex` só funciona com repositório e release públicos, e o histórico de desenvolvimento do `KhadaRyuuku/akari-optimizer` não deve ser público.
- **Escolha:** o `akari-optimizer` continua privado, com o histórico do desenvolvimento. O público é o `KhadaRyuuku/akari`, que nasce com um único commit igual à `main`. O bootstrap, a checagem de atualização e os textos apontam para ele nos dois.
- **Descartada:** tornar o repositório atual público, porque reescrever o histórico não apaga o que já está ligado a um PR.

### D-033 · Trava da pasta do instalador em uma chamada só
- **Contexto:** o `Set-Acl` grava o descritor inteiro. Trocar só o dono em uma segunda chamada devolvia as permissões herdadas, e o instalador recusava a própria pasta.
- **Escolha:** dono e regras vão juntos, e uma recusa do Windows para a instalação com a mensagem na tela. Os testes que usam permissões de verdade rodam como administrador, o que o CI já faz; sem administrador eles são pulados.
- **Descartada:** afrouxar a checagem da pasta, que é o que impede outro programa de trocar os arquivos que rodam como administrador.

### D-034 · Diagnóstico do PC: como as checagens rodam
- **Contexto:** o adendo pede 28 checagens em paralelo, com 5 s por checagem e menos de 10 s no total, sem travar o app.
- **Escolha:** cada checagem é uma função em `src/core/checks/<id>.ps1`, carregada só pelo id já validado do manifesto. `winget` e o estado dos tweaks têm 9 s e começam primeiro, porque são os mais lentos. Só `integridade` é exclusiva da verificação profunda; o desgaste e a temperatura do disco entram nela também.
- **Quando lê de novo:** depois de aplicar ou desfazer algo a leitura fica velha. Ela roda outra vez na hora, se a página estiver aberta, ou na próxima visita, mesmo que o app tenha sido fechado no meio. Se a ação aconteceu durante uma leitura, ela é refeita ao terminar.
- **Descartada:** ler ao abrir o app, porque atrasaria a abertura de quem nem usa a página.

### D-035 · O que conta como achado
- **Honestidade antes de quantidade:** dispositivo desativado de propósito ou desconectado não é erro de driver; 1 Gbps em placa de 2,5 Gbps está certo; a falta do valor do HAGS quer dizer que o driver não oferece, e não que está desligado.
- **Memória abaixo da nominal em notebook** é "Vale conferir" e não fala em XMP: o limite costuma ser do processador, e a BIOS não deixa mudar.
- **Sem botão de corrigir:** VBS (é proteção; o texto mostra os dois lados), TRIM e `useplatformclock` (a v5 não tem tweak para eles; o texto traz o comando), BIOS e tempo ligado.
- **Reaplicar:** entram os tweaks cuja última ação no histórico foi aplicar e que agora estão "não aplicados". "Parcial" só conta para os de registro, em que a leitura é exata. Quando dois tweaks gravam o mesmo valor, ele pertence ao último aplicado: reaplicar o outro desfaria esse.
- **Achado da verificação profunda:** a leitura rápida não olha o desgaste do disco nem os arquivos do Windows, então não pode dizer que foram resolvidos. O achado fica, com a data, até a próxima profunda.
- **Captura do Windows ligada** é o padrão de fábrica e não grava nada sozinha. Aparece como "Captura ligada", e não como gravação em segundo plano.
- **Plano Equilibrado em Ryzen 9 X3D** (7900X3D, 7950X3D, 9900X3D, 9950X3D) não é achado: é ele que estaciona os núcleos sem 3D V-Cache durante o jogo. Não achei um documento oficial da AMD; a escolha segue [este resumo](https://windowsforum.com/news/amd-ryzen-dual-ccd-x3d-gaming-why-windows-balanced-power-plan-matters.449796/) e relatos de quem usa, por isso a leitura sai como "Provável".
- **Ajustes recomendados do rodapé:** só risco baixo, reversíveis e fora de experimental e avançado. Risco alto ligado a um achado aparece desmarcado na confirmação.

### D-036 · Leituras salvas
- São dados do app, e não mudança no Windows: também são gravadas no modo simulação. Ficam as 30 últimas.
- A pasta `diagnosticos` só é criada na primeira leitura, para não dar erro na abertura quando a pasta de dados está trancada e o app roda sem administrador.
- O relatório copiado passa por um filtro de nome de usuário, nome do PC, pastas, SID, e-mail, IP e MAC.

### D-037 · Diagnóstico na interface
- Não há PNG de design para a página. Ela usa os mesmos componentes da Tweaks e é comparada com `design/png/02-tweaks.png`.
- O card "Saúde do PC" fica no fim do Painel, em uma linha, para não tirar do lugar o que foi aprovado no design nem criar rolagem em 1100×700.
- **Pack antigo:** a lógica de `saude.ps1` e `detector.ps1` foi aproveitada (lista em `docs/MIGRACAO.md`). As checagens de estragos de packs antigos continuam no script "Verificação de saúde do sistema" da Manutenção.
- **Branch e versão:** `release/v5.1.0`, porque um branch `v5.1.0` se confundiria com a tag. O app passa a se identificar como 5.1.0. Nenhum release foi criado.

### D-038 · Módulos do PowerShell com o app como administrador
- **Contexto:** a lista padrão de módulos começa em `Documentos\WindowsPowerShell\Modules`, que qualquer programa do usuário pode escrever. Um módulo plantado ali com o nome de um comando do Windows rodaria como administrador. Achado na revisão da v5.1; já existia na v5.0.0.
- **Escolha:** a etapa elevada do `bootstrap.ps1` usa só os módulos do Windows, e o `main.ps1`, os do Windows e de Arquivos de Programas (onde o módulo do winget é instalado para todos).
