# Relatório de QA · Akari Optimizer v5.0.0

Data: 24/12/2026. PC usado: i5-13420H, 8 GB, RTX 3050 Laptop + Intel UHD, Windows 10 Pro 22H2 (19045), Windows PowerShell 5.1.

**Resumo:** 59 dos 65 tweaks foram aplicados e desfeitos de verdade, com cada valor conferido no Windows: 50 no Windows Sandbox e mais 9 em um PC real, onde também passaram os três presets, o ponto de restauração e a importação NVIDIA. Dois dos 9 deixavam valores novos ao desfazer: foi corrigido, o teste foi repetido no mesmo PC e tudo voltou igual. Os outros 6 pedem um hardware ou um app que esse PC não tem. O que falta está no roteiro manual do fim deste arquivo.

## Como foi testado

Nada foi aplicado neste PC fora do próprio app. Há cinco níveis de prova, e a tabela diz qual vale para cada item:

- **App real:** o app aberto de verdade em `-NoElevate -DryRun`, com dados temporários, navegado por UI Automation (`tests/e2e/Test-AkariApp.ps1`).
- **Teste:** Pester, com registro só em `HKCU:\Software\AkariTest` e serviços, winget, GPU e proteção do sistema simulados.
- **Sandbox:** aplicado e desfeito de verdade no Windows Sandbox, que é descartável (`tests/sandbox`). O kit lê o registro, os serviços e os estados direto do Windows, não do que o app diz.
- **PC real:** aplicado e desfeito neste PC pelos botões do app, como administrador e com um ponto de restauração criado antes. Registro, serviços, energia, rede e perfil NVIDIA foram lidos do Windows antes e depois.
- **Manual:** ainda não verificado.

## Portões de qualidade

| Verificação | Resultado |
|---|---|
| Testes (Pester 5) | 2.180 passaram, 0 falharam, 3 pulados |
| Cobertura do `src/core` | 95,1% (mínimo: 80%) |
| PSScriptAnalyzer | 0 achados em 143 arquivos |
| Formato (BOM, ASCII, CRLF, UTF-8) | 0 a corrigir |
| Empacotamento e SHA256 | OK |

## Checklist da Fase 6

| Cenário | Prova | Resultado |
|---|---|---|
| Sem admin | App real | 8 páginas abrem; o rodapé mostra "Sem administrador"; Painel e Backup explicam o que não dá para ler |
| Sem winget | Teste | A página Apps mostra o aviso e o botão do Instalador de Aplicativo, e reconhece quando ele é instalado |
| Sem GPU NVIDIA | Teste | AMD mostra os ajustes e o guia do Adrenalin; Intel ou nenhuma GPU mostra o estado vazio |
| Proteção do sistema desligada | Teste e Sandbox | A confirmação avisa e a página Backup oferece a janela do Windows. Se o ponto pedido não puder ser criado, nada é aplicado e a tela diz o motivo |
| Vidro em 0 | App real | 8 páginas sem erro. No Windows 10 o fundo é sólido com qualquer valor; a diferença só aparece no Windows 11 (manual) |
| 900×600 | App real | 8 páginas sem erro; sidebar recolhida e rolagem onde precisa |
| Escala de 150% | App real, em 1280×693 (a área útil de um monitor 1080p em 150%) | 8 páginas sem erro. A nitidez na escala de verdade é manual |
| Inglês | App real | 8 páginas traduzidas |
| Aplicar e desfazer Seguro, Gamer, Extremo e todos os itens | Teste, Sandbox e PC real | `Resultado: OK`: registro, serviços e estados voltam ao que eram (tabelas abaixo) |
| Aplicar o Seguro e usar "Desfazer tudo" clicando na janela | Sandbox | `Resultado: OK`: 8 de 8 aplicados, 31 valores mudaram e todos voltaram |
| UI Automation (a base do Narrador) | Teste | Filtros, interruptores e menu respondem; todo controle tem nome. Usar o teclado e o Narrador de verdade é manual |

Tempos no app real: abre em 1,4 a 1,8 s (critério: menos de 2 s) e cada página abre em até 0,7 s. Nenhum ERRO nem AVISO no log em nenhuma das passagens.

## Resultado na Sandbox

Rodada final de 24/12/2026, na versão do Windows que vem na Sandbox (10.0.19041), sem ERRO nem AVISO no log:

| Lote | Itens | Aplicados | Já estavam assim | Valores que mudaram | Não voltaram |
|---|---|---|---|---|---|
| Seguro | 8 | 8 | 0 | 31 | 0 |
| Gamer | 22 | 22 | 0 | 67 | 0 |
| Extremo | 51 | 48 | 3 | 121 | 0 |
| Fora dos presets | 4 | 4 | 0 | 11 | 0 |

Os 15 itens que ela **não prova** e o que o PC real mostrou de cada um:

| Itens | Por que não na Sandbox | No PC real |
|---|---|---|
| `plano-energia-desempenho`, `energia-usb-suspensao-off`, `energia-pcie-aspm-off`, `energia-disco-sem-desligar`, `energia-opcoes-ocultas` | O `powercfg` do próprio Windows falha lá dentro, até para ler o plano ativo ("O servidor RPC não está disponível"). Os lotes acima já saem sem eles | Provados |
| `wsearch-off`, `limpeza-temporarios` | A indexação já vem desligada; a limpeza não deixa estado para ler | Provados |
| `usb-hid-energia-off`, `adaptador-rede-latencia` | O Windows de lá não responde à consulta que eles usam | Aplicam e desfazem, e tudo volta igual. Na primeira vez sobravam valores que antes não existiam; depois da correção o teste foi repetido e nada sobrou |
| `core-unparking` | Igual aos de energia | Escondido: o processador é híbrido |
| `kernel-na-ram`, `sysmain-off`, `amd-ulps-off` | Precisam de mais memória ou de placa AMD | Escondidos pelo mesmo motivo |
| `apps-remover-seguro`, `apps-remover-agressivo` | A Sandbox já vem sem esses apps | Os apps também não estão instalados; só há teste com dados simulados |

O ponto de restauração é simulado nos lotes, porque a Sandbox não tem Proteção do Sistema.

## Resultado no PC real

24/12/2026, notebook com Windows 10 Pro 19045 e só o plano de energia do Bitsum. Muitos itens já estavam aplicados neste PC, e por isso poucos mudam algo:

| Lote | Marcados | Aplicados | Falhas | Não voltaram |
|---|---|---|---|---|
| Seguro | 8 | 2 | 0 | 0 |
| Gamer | 25 | 14 | 0 | 0 |
| Extremo | 53 | 16 | 0 | 8 valores de `adaptador-rede-latencia` e `usb-hid-energia-off` (corrigido; a repetição está na última linha) |
| 5 itens que já estavam aplicados (energia e indexação), desfeitos e aplicados de novo | 5 | 5 | 0 | 0 |
| `adaptador-rede-latencia` e `usb-hid-energia-off`, repetidos depois da correção | 2 | 2 | 0 | 0 |

- No Gamer e no Extremo, o registro inteiro foi comparado antes e depois, não só os valores do manifesto.
- **Rede e USB, repetição:** os valores que tinham sobrado foram devolvidos e conferidos com a cópia do registro guardada no ponto de restauração criado antes do teste. Depois, 62 valores mudaram ao aplicar e nenhum ficou diferente ao desfazer. No registro inteiro só mudaram dados de conexão que o próprio Windows atualiza quando a rede reinicia.
- No Extremo, `msi-mode`, `mitigacoes-cpu-off` e `apps-remover-agressivo` ficaram desmarcados. Os dois primeiros são de risco alto e passaram na Sandbox.
- **Ponto de restauração:** criado pelo app, aparece na lista e no Windows.
- **Administrador:** o app abre elevado e o rodapé mostra "Administrador". Este PC eleva sem perguntar, então a janela do Windows e a recusa **não foram vistas**.
- **NVIDIA:** o app baixou o Profile Inspector com o SHA256 conferido e importou o "Akari V2" sem abrir janela. Só mudaram os 2 ajustes que eram diferentes, e os 7 do perfil foram conferidos no driver. Restaurar o backup deixou o perfil idêntico ao original: 139 ajustes comparados, 0 diferentes.
- **Instalação:** o segundo estágio do instalador rodou como administrador com um pacote gerado aqui. O app abriu em 2,3 s, as 8 páginas carregaram e nenhum ajuste do Windows mudou.
- Reiniciar o PC com o preset aplicado não foi feito.

## Falhas achadas no QA e corrigidas

Na Sandbox, com o app mudando o Windows de verdade:

- **Grave:** todo Aplicar e Desfazer mudava o Windows e terminava em erro, sem resultado na tela e sem histórico. Duas funções tinham o mesmo nome, e a de instalar apps tomava o lugar da do motor. Agora um teste impede nomes repetidos.
- "Desfazer tudo" vinha com itens que o Akari nunca aplicou já marcados, e levaria escolhas do dono do PC ao padrão do Windows. Agora eles vêm desmarcados, com a explicação.
- "Desativar Core Parking" deixava uma mudança pela metade quando o Windows recusava o ajuste.
- "MSI Mode" dava erro quando todos os dispositivos já estavam em MSI.
- "Mostrar opções de energia ocultas" dizia OK mesmo sem mudar nenhuma.
- Desfazer a hibernação ou o plano de energia ia para o padrão do Windows, e não para o que estava antes.
- "Limpar arquivos temporários" só rodava uma vez; depois dizia "já estava aplicado".
- O log repetia um aviso falso sobre a pasta de dados no modo administrador.

No PC real:

- **Grave:** o comando de instalação baixava o pacote e não abria o app, em qualquer PC. O instalador trancava a pasta e uma segunda chamada, que só trocava o dono, desfazia a trava; a checagem seguinte recusava a pasta. Os testes simulavam justamente a trava. Agora dono e permissões vão em uma chamada só, e dois testes instalam com permissões de verdade.
- O instalador deixava uma pasta temporária para trás a cada uso.
- **Grave:** desfazer "Ajustes da pilha TCP/IP" levava a rede ao padrão do Windows, e não ao que estava antes. Agora os 7 valores são guardados, e nada muda se não der para ler algum.
- **Grave:** importar um perfil NVIDIA abria uma janela em inglês com "Replace" e "Merge", e "Replace" apaga os ajustes globais do dono do PC. Agora o app importa sem janela, mantém os outros ajustes e confere o resultado no driver. Restaurar um backup troca o perfil inteiro.
- "Remover apps nativos" se confundia ao contar o que falhou e podia dizer que deu certo.
- "Plano de energia Desempenho Máximo" dava erro em notebook sem o plano "Alto desempenho". Agora o app cria uma cópia própria, e desfazer a apaga.
- "Mostrar opções de energia ocultas" escondia, ao desfazer, até as que já estavam visíveis.
- "Adaptador de rede sem economia de energia" e "USB e HID sem economia de energia" deixavam valores que antes não existiam. Agora desfazer apaga o que o item criou, e o teste repetido confirmou.
- Itens de energia apareciam como "Não aplicado" quando o valor vinha do padrão do Windows, e não do plano.
- Depois de restaurar o backup da NVIDIA, a página GPU ainda dizia que o perfil do Akari estava ativo.
- O passo a passo de "Restaurar padrão do driver" citava um botão que não existe na versão atual do Profile Inspector.
- Na lista de backups, o selo do tipo saía cortado.

No app e nos testes:

- Escolher uma página pelo Narrador marcava o item do menu, mas não trocava de página. O mesmo valia para filtros, interruptores e a seleção de tweaks.
- Botões com ícone e texto eram lidos só como "botão".
- Selos e chips saíam como elipses em alguns tamanhos.
- Em 900×600, a linha "Intensidade do vidro" cortava o rótulo.
- Os caminhos dos programas do Windows vinham de variáveis de ambiente, que podem ser alteradas; agora vêm da API do sistema, no app, nos scripts e no instalador.

## Limites conhecidos

- No Windows 10 não há Mica: o fundo é sólido. O vidro do Windows 11 não foi visto em uma máquina real.
- `filterkeys-repeticao-rapida` e `acessibilidade-atalhos-off` mexem nos mesmos valores. Aplicar os dois deixa um deles como "Parcial"; nenhum preset junta os dois.
- Os scripts não são assinados. Um antivírus pode reclamar de scripts que mexem em serviços e registro.

## Roteiro manual

### 1. Na Sandbox (já feito; para repetir depois de mudar algum tweak)

Nada chega no seu PC. Precisa do recurso "Área Restrita do Windows" (Windows Pro). Para ligar, abra o PowerShell **como administrador**; o Windows pede para reiniciar:

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName Containers-DisposableClientVM -All
```

Depois, na pasta do projeto, este comando aplica e desfaz sozinho os três presets e também os itens que não estão em nenhum preset, como o servidor DNS:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\sandbox\Start-AkariSandbox.ps1 -Modo Presets
```

O resultado sai em `TestResults\sandbox\resultado.md`, e a linha **Resultado** precisa dizer `OK`. O arquivo também lista o que não foi provado e por quê. Trocando `Presets` por `Interface`, o teste clica na janela do app e grava `interface.md` com fotos; com `App`, só abre o app para usar à mão.

Se nada aparecer, veja `logon.log` na mesma pasta. Em PCs com .NET 4.8.1, o PowerShell da Sandbox fecha na hora com o código -65536, porque falta lá uma DLL do .NET; o kit leva a do PC e resolve.

### 2. Em um PC real

Faça em um PC que possa ser restaurado, de preferência um com Windows 11 e outro com Windows 10. Antes de publicar o release, copie o projeto para uma pasta dentro do seu usuário e abra o app por ela:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -STA -File .\src\main.ps1
```

Em uma pasta que outros usuários podem alterar, o app se recusa a abrir como administrador (código de saída 6).

Marcado é o que já passou no Windows 10. No Windows 11, repita tudo.

- [ ] O app pede administrador uma vez e abre com "Administrador" no rodapé (visto). Recusar o pedido mostra a tela de aviso (falta: precisa de um PC em que o Windows pergunte).
- [x] **Backup → Criar ponto de restauração agora** cria o ponto, e ele aparece na lista e no Windows.
- [x] **Preset Seguro → Aplicar**: a confirmação aparece, o progresso anda e o resultado diz "sucesso". Depois, **Desfazer tudo** volta ao estado anterior.
- [ ] **Preset Gamer**: aplicar e desfazer (visto). Falta reiniciar pela faixa do topo, abrir de novo e conferir que os itens aparecem como "Aplicado".
- [x] **Preset Extremo**: abre a revisão, com os itens de risco alto desmarcados e o ponto de restauração obrigatório.
- [x] **GPU → Importar "Akari V2"**: o Profile Inspector é baixado e o perfil entra sem abrir janela. **Backup → Restaurar** volta o perfil de antes. **Restaurar padrão do driver** abre o Inspector no perfil global, com o passo a passo.
- [ ] **Apps**: instalar e desinstalar um app pequeno (7-Zip, por exemplo).
- [ ] **Teclado e Narrador**: dá para chegar a tudo com Tab e acionar com Espaço ou Enter, e o Narrador (Ctrl+Win+Enter) lê o nome de cada controle.
- [ ] **Itens que faltam**: `apps-remover-seguro` e `apps-remover-agressivo` (em um PC que ainda tenha os apps). `kernel-na-ram` e `sysmain-off` pedem um PC com 32 GB, `amd-ulps-off` uma placa AMD e `core-unparking` um processador não híbrido.
- [ ] No Windows 11, mexer na intensidade do vidro muda o fundo na hora.
- [ ] Com a escala em 150%, textos e ícones ficam nítidos e a janela cabe na tela.

### 3. Depois de publicar o release

Enquanto o release é rascunho, o comando responde 404: só um release publicado tem endereço.

- [x] `irm https://github.com/KhadaRyuuku/akari/releases/latest/download/bootstrap.ps1 | iex` baixa, confere o SHA256 e abre o app. Em 24/12/2026, no PC real: aberto em 6,1 s como administrador, 8 de 8 páginas, nenhum ERRO nem AVISO no log. Dos 1.381 valores do Windows comparados antes e depois, só o serviço BITS mudou, e quem o liga é o próprio Windows.
- [x] Rodar de novo usa o cache e abre mais rápido: 3,0 s, 8 de 8 páginas, nenhum valor diferente.
- [ ] **Configurações → Checar agora** diz que está na versão mais recente. A consulta responde certo (instalada 5.0.0, publicada 5.0.0); falta ver o botão na tela.

A primeira publicação, no mesmo dia, ficou poucos minutos no ar com o instalador quebrado (primeira falha da lista "No PC real"). Foi despublicada, corrigida e publicada de novo antes deste teste.

## Diagnóstico do PC (v5.1.0)

Medido em 24/12/2026 no mesmo PC, sem administrador. O Diagnóstico só lê: nada foi mudado.

| Verificação | Prova | Resultado |
|---|---|---|
| Leitura rápida em menos de 10 s | App real e linha de comando | 0,8 a 0,9 s para 27 checagens, em 5 leituras |
| 28 checagens com caso saudável e com problema | Teste | 180 testes com as fontes simuladas |
| Sem leitura | Teste | Tempo esgotado, comando ausente, falta de administrador e erro inesperado: a leitura termina e diz o motivo |
| Relatório sem dados pessoais | Teste | Usuário, nome do PC, pastas, SID, e-mail, IPv4, IPv6 e MAC não aparecem |
| Página e card do Painel | App real | 9 páginas sem ERRO nem AVISO em 1100×700 (português) e 900×600 (inglês) |
| Checagem presa em código nativo | App real em simulação, com uma cópia modificada | A leitura termina no limite com "Sem leitura", e o processo fecha em cerca de 2 s |
| Revisão do PR | Revisor | 1 achado grave (o que só a verificação profunda vê virava "Resolvido" na leitura rápida), 8 médios e 9 leves. Corrigidos e com teste, menos dois: o processo preso após fechar não se repetiu aqui, e o leitor de tela não foi testado com o Narrador |
| Achados deste PC | App real | 2 pedem atenção (drivers e TRIM), 6 valem conferir, 18 certos, 1 sem leitura (`hpet-forcado` pede administrador) |

**Não verificado em PC real:** `hpet-forcado` e a verificação profunda, que pedem administrador; os achados que este PC não tem (tela azul, WHEA, disco com defeito, cabo a 100 Mbps); e corrigir um ajuste a partir do Diagnóstico, que usa o mesmo fluxo de aplicar já testado.
