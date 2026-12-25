# Diagnóstico do PC

A página **Diagnóstico** lê o PC, mostra o que pede atenção e liga cada achado ao ajuste, à configuração do Windows ou ao guia que resolve. As checagens **só leem**: nada é corrigido sozinho, e todo ajuste passa pela confirmação normal, com backup e ponto de restauração.

- **Leitura rápida:** 27 checagens, 4 por vez, cada uma com limite de 5 s (9 s para `apps-desatualizados` e `tweaks-desfeitos`) e 10 s no total. O que não responder a tempo fica como "Sem leitura", e "Tudo certo" só aparece quando todas responderam.
- **Verificação profunda:** a leitura rápida mais `integridade` (até 4 minutos) e o desgaste e a temperatura do disco, com pelo menos 30 s por checagem. Só roda quando a pessoa pede. O que só ela vê continua na lista das leituras rápidas, com a data, até a próxima verificação profunda responder.
- **Situação:** `atencao` (Pede atenção), `conferir` (Vale conferir), `ok` (Tudo certo), `indisponivel` (o Windows não deixou ler, o recurso não existe ou o tempo acabou) e `erro`. As duas últimas aparecem juntas em "Sem leitura".
- **Selo "Provável":** a leitura é indireta e pode ter outra explicação. Um achado sem evidência não aparece.
- **Histórico:** `%ProgramData%\Akari\diagnosticos\AAAA-MM-DD_HHmm.json`, com as 30 últimas leituras. Cada achado é comparado com a leitura anterior: novo, resolvido ou igual. A leitura salva é refeita quando o histórico tem uma ação mais nova que ela ou quando o idioma mudou.

## Checagens

A coluna "Severidade" diz como o achado aparece quando há problema.

### Estabilidade

| id | Fonte | Severidade | Liga a |
|---|---|---|---|
| `desligamentos` | Log do Sistema, 7 dias: 41 (Kernel-Power) e 6008. O mesmo desligamento grava os dois, então vale o maior número, e não a soma | atenção | Visualizador de Eventos |
| `tela-azul` | Log do Sistema, 30 dias: 1001 (WER-SystemErrorReporting), com o código da última | atenção | Visualizador de Eventos |
| `erros-hardware` | Log do Sistema, 30 dias: WHEA-Logger de nível crítico, erro ou aviso. A consulta para em 200 eventos ("200+") | atenção | Visualizador de Eventos |
| `drivers-erro` | `Win32_PnPEntity` com `ConfigManagerErrorCode` diferente de 0. Desativado (22), desconectado (45) e USB removido com segurança (47) não contam | atenção | Gerenciador de Dispositivos |
| `reinicio-pendente` | Chaves `RebootRequired` (Windows Update) e `RebootPending` (CBS); `PendingFileRenameOperations` é "Provável" | conferir | Windows Update |
| `uptime` | `LastBootUpTime` com mais de 7 dias | conferir | só explica |
| `integridade` (profunda, administrador) | `Repair-WindowsImage -Online -CheckHealth`, que só lê a marca do Windows | atenção | Manutenção (DISM + SFC) |

### Hardware e configuração

| id | Fonte | Severidade | Liga a |
|---|---|---|---|
| `ram-xmp` | `Win32_PhysicalMemory`: `ConfiguredClockSpeed` abaixo de `Speed`, com 1% de folga. Valor em MHz (metade dos MT/s), que algumas BIOS gravam, é convertido. "Provável" | atenção; em notebook, conferir | Guia `bios-xmp` |
| `ram-canal-unico` | `Win32_PhysicalMemory`: 1 pente, ou todos no mesmo canal pelo nome do slot. PC com um slot só não é achado. "Provável" | conferir | Guia `canal-duplo` |
| `rede-velocidade` | `MSFT_NetAdapter` com cabo a até 100 Mbps em placa de 1 Gbps ou mais (opções de `*SpeedDuplex`). 1 Gbps em placa de 2,5 está certo | atenção | Guia `cabo-rede`, Adaptadores de rede |
| `rede-wifi-jogo` | `MSFT_NetAdapter`: conectado no Wi-Fi, com porta de rede sem cabo | conferir | Rede e Internet |
| `monitor-hz` | `EnumDisplaySettings`: taxa atual mais de 5 Hz abaixo da maior na resolução em uso | atenção | Guia `monitor-hz`, Vídeo avançado |
| `disco-espaco` | `Win32_LogicalDisk` do disco do Windows com menos de 15% livre | conferir; abaixo de 10%, atenção | Tweak `limpeza-temporarios`, Armazenamento |
| `disco-saude` | `MSFT_PhysicalDisk.HealthStatus`. Na profunda, `Get-StorageReliabilityCounter`: desgaste de 80% ou mais, ou 70 °C ou mais | atenção; temperatura, conferir | só explica |
| `windows-em-hd` | Tipo do disco do Windows igual a HD | conferir | só explica |
| `trim` | `fsutil behavior query DisableDeleteNotify` = 1 com o Windows em SSD. Se o Windows não diz o tipo do disco, "Provável" | atenção; tipo desconhecido, conferir | só explica, com o comando |
| `bios-antiga` | `Win32_BIOS.ReleaseDate` com mais de 2 anos | conferir | só explica |

### Jogo e desempenho

| id | Fonte | Severidade | Liga a |
|---|---|---|---|
| `modo-jogo` | `HKCU\Software\Microsoft\GameBar`, `AutoGameModeEnabled` = 0 | conferir | Tweak `modo-de-jogo-on`, Modo de Jogo |
| `gravacao-fundo` | `HistoricalCaptureEnabled` = 1 (confirmado); `GameDVR_Enabled` ou `AppCaptureEnabled` = 1 ("Provável"). A política `AllowGameDVR` = 0 deixa certo | conferir | Tweak `gamedvr-off`, Xbox Game Bar |
| `hags` | `HwSchMode` diferente de 2. Sem o valor, o driver não oferece o HAGS e nada é sugerido | conferir | Tweak `hags-ligar`, Elementos gráficos |
| `plano-energia` | `powercfg /getactivescheme`: Equilibrado em desktop ou Economia. Num Ryzen 9 X3D, o Equilibrado está certo | conferir; Economia, atenção | Tweak `plano-energia-desempenho`, Opções de Energia |
| `vbs-hvci` | `Win32_DeviceGuard`: VBS e integridade da memória | conferir | só explica o custo e a proteção, sem botão de desligar |
| `hpet-forcado` (administrador) | `bcdedit /enum {current}` com `useplatformclock` ligado | conferir | só explica, com o comando |
| `apps-inicializacao` | Chaves `Run` e pastas Inicializar com mais de 10 itens, sem os desligados no Gerenciador de Tarefas | conferir | Aplicativos de inicialização |
| `tweaks-desfeitos` | `history.json` comparado com o estado atual. Um valor que outro ajuste gravou depois não conta | conferir | Botão "Reaplicar N ajustes", página Tweaks |

### Atualizações

| id | Fonte | Severidade | Liga a |
|---|---|---|---|
| `driver-gpu-antigo` | `Win32_VideoController.DriverDate` com mais de 6 meses (NVIDIA e AMD) | conferir | Páginas GPU e Apps |
| `apps-desatualizados` | `winget upgrade` | conferir | Página Apps |
| `windows-update` | `Win32_QuickFixEngineering`: última instalação há mais de 45 dias | conferir | Windows Update |

## Copiar relatório

Copia um Markdown curto para mandar no suporte: Windows, processador, placa de vídeo, memória, os achados com "Agora → Esperado" e o nome das checagens sem leitura. Nome de usuário, nome do PC, pastas do usuário, SID, e-mail, IP e MAC saem antes de o texto ir para a área de transferência, e número de série nunca é lido. Os testes cobram isso.

## Criar uma checagem

1. Adicione o item em `config/diagnostico.json` (o schema é `config/schema/diagnostico.schema.json`).
2. Crie `src/core/checks/<id>.ps1` com uma função `Test-Akari<Id>Check -Contexto`, que só lê e devolve `ConvertTo-AkariCheckResult`.
   - `-Profundo` marca a resposta que só a verificação profunda consegue dar (nas checagens com custo `profundo`, o app marca sozinho).
   - `-Resolver` troca o "Como resolver" quando a correção normal não serve para aquele caso, e esconde o guia.
3. Escreva os textos `diag.<id>.*` nos dois idiomas.
4. Coloque um caso saudável e um com problema em `tests/core/Diagnostico.Tests.ps1`. O teste recusa checagem sem os dois, com comando que escreve no Windows, com texto faltando ou que prometa FPS.
