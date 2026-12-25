# Migração do pack V2 para a v5

> Gerado por `build/Migrate-Legacy.ps1 -Report` (somente leitura no pack). Não edite à mão: corrija o `config/*.json` ou as regras de `build/Migrate-LegacyMap.ps1` e gere de novo.

## Cobertura

| ações e valores do pack | migrados | não migrados (com motivo) | pendentes | divergências justificadas | cobertura |
|---|---|---|---|---|---|
| 771 | 700 | 71 | 0 | 1 | **100%** |

Na v5: 65 tweaks, 11 scripts, 29 atalhos, 19 apps, 1 perfil NVIDIA, 22 itens no guia do Adrenalin.

## Tweaks (origem → id na v5 → tipo → risco → preset)

| origem no V2 | id na v5 | nome | categoria | tipo | risco | marcas | requisitos | presets |
|---|---|---|---|---|---|---|---|---|
| _scripts/tweak-base.ps1 | `prioridade-primeiro-plano` | Prioridade do programa em primeiro plano | desempenho | registry | baixo |  |  | gamer, extremo |
| _scripts/tweak-base.ps1; GPEDIT/01_MMCSS_Prioridade_Jogos.reg | `mmcss-responsividade` | Reduzir SystemResponsiveness | desempenho | registry | baixo | reinício |  | gamer, extremo |
| _scripts/tweak-base.ps1; GPEDIT/01_MMCSS_Prioridade_Jogos.reg | `mmcss-perfil-jogos` | Prioridade de CPU e GPU para jogos (MMCSS) | desempenho | registry | baixo | reinício |  | gamer, extremo |
| _scripts/tweak-energia.ps1; GPEDIT/06_PowerThrottling_OFF.reg | `power-throttling-off` | Desativar Power Throttling (EcoQoS) | desempenho | registry | baixo | reinício | notebook=False | gamer, extremo |
| GPEDIT/06c_DisablePagingExecutive_SO_16GB_ou_mais.reg | `kernel-na-ram` | Manter kernel e drivers na RAM | desempenho | registry | baixo | reinício | ramMinGB=16 | extremo |
| GPEDIT/05_Interface_Responsividade.reg | `inicializacao-sem-atraso` | Apps de inicialização sem espera | desempenho | registry | baixo | reinício |  | extremo |
| _scripts/core-unparking.ps1 | `core-unparking` | Desativar Core Parking | desempenho | ps1 | medio | avançado | cpuHibrida=False | extremo |
| _scripts/msi-mode.ps1 | `msi-mode` | MSI Mode em GPU e USB | desempenho | ps1 | alto | avançado, reinício |  | extremo |
| novo (DECISIONS D-005) | `mitigacoes-cpu-off` | Desativar mitigações Spectre/Meltdown | desempenho | registry | alto | reinício |  | extremo |
| _scripts/amd.ps1; AMD/Otimizacao AMD.bat | `amd-ulps-off` | Desativar ULPS da AMD | desempenho | ps1 | baixo | reinício | gpu=amd | — |
| _scripts/tweak-base.ps1; GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg; GPEDIT/Politicas_MegaPack_APLICAR.reg | `gamedvr-off` | Desativar gravação em segundo plano | jogos | registry | baixo |  |  | gamer, extremo |
| _scripts/tweak-base.ps1; GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg | `modo-de-jogo-on` | Modo de Jogo ligado | jogos | registry | baixo |  |  | gamer, extremo |
| _scripts/tweak-latencia.ps1; GPEDIT/10_HAGS_Ligar.reg | `hags-ligar` | Agendamento de GPU por hardware (HAGS) | jogos | registry | medio | reinício | gpu=nvidia/amd/intel, buildMin=19041 | gamer, extremo |
| _scripts/tweak-fso.ps1; GPEDIT/03_FSO_Fullscreen_Optimizations_OFF_TESTE.reg | `fso-off` | Desativar otimizações de tela cheia (FSO) | jogos | registry | medio | experimental, avançado, reinício |  | — |
| _scripts/tweak-latencia.ps1; GPEDIT/01_Mouse_Aceleracao_OFF.reg | `mouse-aceleracao-off` | Desativar aceleração do mouse | entrada | registry | baixo | reinício |  | gamer, extremo |
| _scripts/tweak-latencia.ps1; GPEDIT/04_Acessibilidade_Atalhos_OFF.reg | `acessibilidade-atalhos-off` | Desativar atalhos de acessibilidade | entrada | registry | baixo | reinício |  | gamer, extremo |
| _scripts/tweak-teclado.ps1 | `teclado-repeticao-rapida` | Repetição de teclado mais rápida | entrada | registry | baixo | reinício |  | extremo |
| GPEDIT/05_FilterKeys_Repeticao_Ultra_Rapida.reg | `filterkeys-repeticao-rapida` | FilterKeys com repetição ultrarrápida | entrada | registry | medio | reinício |  | — |
| GPEDIT/06_DataQueueSize_Mouse_Teclado_TESTE.reg | `mouse-teclado-fila-dados` | Fila de dados do mouse e do teclado = 32 | entrada | registry | medio | experimental, reinício |  | — |
| _scripts/tweak-privacidade.ps1; _scripts/gpedit.ps1; GPEDIT/Politicas_MegaPack_APLICAR.reg; GPEDIT/Equivalentes-Home.reg | `telemetria-minima` | Telemetria no mínimo | privacidade | registry | baixo |  |  | seguro, gamer, extremo |
| _scripts/tweak-privacidade.ps1; GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | `sugestoes-anuncios-off` | Desativar sugestões e apps promovidos | privacidade | registry | baixo |  |  | seguro, gamer, extremo |
| _scripts/tweak-privacidade.ps1; GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg; GPEDIT/Politicas_MegaPack_APLICAR.reg | `id-publicidade-off` | Desativar ID de publicidade | privacidade | registry | baixo |  |  | seguro, gamer, extremo |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg; GPEDIT/Politicas_MegaPack_APLICAR.reg | `busca-web-off` | Tirar o Bing e a Cortana da busca | privacidade | registry | baixo | reinício |  | extremo |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg; GPEDIT/Politicas_MegaPack_APLICAR.reg | `coleta-digitacao-off` | Desativar coleta de digitação e escrita | privacidade | registry | baixo |  |  | extremo |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg; GPEDIT/Politicas_MegaPack_APLICAR.reg | `feedback-off` | Sem pedidos de feedback | privacidade | registry | baixo |  |  | extremo |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg; GPEDIT/Politicas_MegaPack_APLICAR.reg | `historico-atividades-off` | Desativar histórico de atividades | privacidade | registry | baixo |  |  | extremo |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg; GPEDIT/Politicas_MegaPack_APLICAR.reg | `copilot-off` | Desativar o Copilot | privacidade | registry | baixo | reinício |  | extremo |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | `recall-off` | Desativar o Recall | privacidade | registry | baixo | reinício | edicao=Pro | extremo |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | `telemetria-extras-off` | Políticas extras de diagnóstico | privacidade | registry | baixo |  | edicao=Pro | extremo |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | `relatorio-erros-off` | Desativar Relatório de Erros do Windows | privacidade | registry | medio |  | edicao=Pro | extremo |
| _scripts/gpedit.ps1; GPEDIT/Politicas_MegaPack_APLICAR.reg; GPEDIT/Equivalentes-Home.reg | `experiencias-consumidor-off` | Desativar experiências do consumidor | privacidade | registry | baixo |  |  | seguro, gamer, extremo |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | `downloads-mapas-voz-off` | Sem downloads de mapas e modelos de voz | privacidade | registry | baixo |  | edicao=Pro | extremo |
| _scripts/tweak-rede.ps1; CMD Executáveis/01_Rede_TCPIP_Netsh.bat | `rede-tcp-ajustes` | Ajustes da pilha TCP/IP | rede | ps1 | baixo |  |  | gamer, extremo |
| _scripts/tweak-rede.ps1; _scripts/gpedit.ps1; GPEDIT/Politicas_MegaPack_APLICAR.reg; GPEDIT/Equivalentes-Home.reg | `delivery-optimization-sem-p2p` | Delivery Optimization sem P2P | rede | registry | baixo |  |  | seguro, gamer, extremo |
| _scripts/tweak-rede.ps1 -SemThrottling; GPEDIT/01_MMCSS_Prioridade_Jogos.reg | `rede-sem-throttling` | Remover limite de pacotes do MMCSS | rede | registry | medio | reinício |  | extremo |
| _scripts/nagle.ps1; CMD Executáveis/03_Nagle_OFF_Jogos_TCP.ps1 | `nagle-off` | Desativar algoritmo de Nagle | rede | ps1 | medio | avançado, reinício |  | extremo |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | `adaptador-rede-latencia` | Adaptador de rede sem economia de energia | rede | ps1 | medio |  |  | extremo |
| CMD Executáveis/04_DNS_Escolher.ps1 | `dns-servidor` | Servidor DNS | rede | ps1 | baixo |  |  | — |
| _scripts/tweak-energia.ps1 | `plano-energia-desempenho` | Plano de energia Desempenho Máximo | energia | ps1 | baixo |  |  | gamer, extremo |
| _scripts/tweak-energia.ps1 | `energia-usb-suspensao-off` | Desativar suspensão seletiva USB | energia | ps1 | baixo |  |  | gamer, extremo |
| _scripts/tweak-energia.ps1 | `energia-pcie-aspm-off` | Desativar ASPM do PCI Express | energia | ps1 | baixo |  |  | gamer, extremo |
| _scripts/tweak-energia.ps1 | `energia-disco-sem-desligar` | Disco nunca desliga por inatividade | energia | ps1 | baixo |  |  | gamer, extremo |
| CMD Executáveis/07_USB_HID_Economia_Energia_OFF.ps1 | `usb-hid-energia-off` | USB e HID sem economia de energia | energia | ps1 | baixo | reinício |  | extremo |
| CMD Executáveis/05_Hibernacao_e_Inicializacao_Rapida_OFF.bat | `hibernacao-off` | Desativar hibernação | energia | ps1 | baixo |  |  | extremo |
| CMD Executáveis/Energia Opcoes Ocultas.bat | `energia-opcoes-ocultas` | Mostrar opções de energia ocultas | energia | ps1 | baixo |  |  | extremo |
| _scripts/tweak-efeitos.ps1; GPEDIT/05_Interface_Responsividade.reg | `transparencia-off` | Desativar transparência | visual | registry | baixo |  |  | extremo |
| _scripts/tweak-efeitos.ps1; GPEDIT/05_Interface_Responsividade.reg | `animacoes-off` | Desativar animações de janela e da barra | visual | registry | baixo | reinício |  | extremo |
| _scripts/tweak-efeitos.ps1 | `efeitos-visuais-personalizado` | Efeitos visuais personalizados | visual | registry | baixo | reinício |  | extremo |
| _scripts/tweak-latencia.ps1; GPEDIT/05_Interface_Responsividade.reg | `menus-instantaneos` | Menus instantâneos | visual | registry | baixo | reinício |  | gamer, extremo |
| _scripts/servicos.ps1 -Perfil Seguro | `servicos-perfil-seguro` | Serviços desnecessários (perfil seguro) | servicos | service | baixo |  |  | gamer, extremo |
| _scripts/tweak-privacidade.ps1 | `diagtrack-manual` | DiagTrack sob demanda | servicos | service | baixo |  |  | gamer, extremo |
| _scripts/servicos.ps1 | `spooler-off` | Desativar Spooler de impressão | servicos | service | medio | avançado |  | extremo |
| _scripts/servicos.ps1 -Perfil Agressivo | `wsearch-off` | Desativar indexação (Windows Search) | servicos | service | medio | avançado |  | extremo |
| _scripts/servicos.ps1 -Perfil Agressivo | `geolocalizacao-off` | Desativar geolocalização | servicos | service | medio | avançado |  | extremo |
| _scripts/servicos.ps1 -Perfil Agressivo | `sysmain-off` | Desativar SysMain (Superfetch) | servicos | service | medio | avançado | ramMinGB=17 | extremo |
| _scripts/gpedit.ps1; GPEDIT/Politicas_MegaPack_APLICAR.reg; GPEDIT/Equivalentes-Home.reg | `windows-update-sem-reinicio` | Windows Update sem reinício automático | politicas | registry | baixo |  |  | seguro, gamer, extremo |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | `windows-update-sem-drivers` | Windows Update não troca drivers | politicas | registry | baixo |  | edicao=Pro | extremo |
| _scripts/gpedit.ps1; GPEDIT/Equivalentes-Home.reg | `autoplay-off` | Desativar AutoPlay | politicas | registry | baixo |  |  | seguro, gamer, extremo |
| _scripts/gpedit.ps1 | `ntfs-8dot3-off` | Desativar nomes curtos 8.3 do NTFS | politicas | registry | baixo |  |  | gamer, extremo |
| _scripts/debloat.ps1 -Perfil Seguro | `apps-remover-seguro` | Remover apps nativos (perfil seguro) | apps | ps1 | medio | avançado |  | extremo |
| _scripts/debloat.ps1 -Perfil Agressivo | `apps-remover-agressivo` | Remover apps nativos (perfil agressivo) | apps | ps1 | alto | avançado |  | extremo |
| GPEDIT/Opcional_Apps_em_Segundo_Plano_BLOQUEAR.reg | `apps-segundo-plano-bloquear` | Bloquear apps da Store em segundo plano | apps | registry | medio |  |  | extremo |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | `widgets-off` | Desativar Widgets e Notícias | apps | registry | baixo | reinício | edicao=Pro | extremo |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | `edge-segundo-plano-off` | Edge sem pré-carregamento | apps | registry | baixo |  | edicao=Pro | extremo |
| _scripts/limpeza.ps1; CMD Executáveis/09 - Limpeza Segura.bat | `limpeza-temporarios` | Limpar arquivos temporários | limpeza | ps1 | baixo | não reversível |  | seguro, gamer, extremo |

## Scripts (abas Scripts e Manutenção)

| origem no V2 | id na v5 | arquivo | argumentos | seção | risco | reversível |
|---|---|---|---|---|---|---|
| _scripts/detector.ps1 | `detector-hardware` | scripts/detector.ps1 |  | scripts | baixo | sim |
| _scripts/saude.ps1 | `saude` | scripts/saude.ps1 |  | manutencao | baixo | sim |
| 0-SEGURANCA/4 - Reparo do Windows (DISM + SFC).bat; _scripts/manutencao.ps1 | `reparo-integridade` | scripts/manutencao.ps1 | -Acao Integridade | manutencao | baixo | não |
| _scripts/corrigir.ps1 | `corrigir-packs-antigos` | scripts/corrigir.ps1 | -ManterSysMainDesativado | manutencao | medio | não |
| CMD Executáveis/MANUTENCAO - Limpeza + WinSxS.bat; _scripts/limpeza.ps1 | `limpeza-winsxs` | scripts/limpeza.ps1 | -ComWinSxS | manutencao | medio | não |
| CMD Executáveis/03_Limpeza_Profunda.bat | `limpeza-profunda` | scripts/limpeza-profunda.ps1 |  | manutencao | medio | não |
| CMD Executáveis/MANUTENCAO - Limpar Cache de Shader.bat; _scripts/manutencao.ps1 | `cache-shader` | scripts/manutencao.ps1 | -Acao ShaderCache | manutencao | baixo | não |
| CMD Executáveis/MANUTENCAO - Reparar Windows Update.bat; _scripts/manutencao.ps1 | `reparar-windows-update` | scripts/manutencao.ps1 | -Acao WindowsUpdate | manutencao | medio | não |
| CMD Executáveis/09_Dispositivos_Fantasmas_Remover.ps1 | `dispositivos-fantasmas` | scripts/dispositivos-fantasmas.ps1 |  | manutencao | baixo | não |
| CMD Executáveis/MANUTENCAO - OneDrive - Tirar da Inicializacao.bat; _scripts/manutencao.ps1 | `onedrive-inicializacao-off` | scripts/manutencao.ps1 | -Acao OneDriveOff | manutencao | baixo | sim |
| CMD Executáveis/MANUTENCAO - OneDrive - Desinstalar.bat; _scripts/manutencao.ps1 | `onedrive-desinstalar` | scripts/manutencao.ps1 | -Acao OneDriveDel | manutencao | alto | não |

## Decisões da migração

- Um toggle = uma intenção: os Set-Reg de cada tweak-*.ps1 e os valores dos GPEDIT/*.reg foram agrupados por intenção; quando a mesma chave aparece em mais de um arquivo, vira uma única entrada (ex.: DODownloadMode está em tweak-rede, gpedit, MegaPack e Equivalentes-Home).
- padrao = valor do bloco -Desfazer do pack; sem bloco, o padrão de fábrica do Windows (políticas e valores criados pelo pack = ausente).
- Nagle: _scripts/nagle.ps1 (só interfaces com IPv4 ativo, desfazer) fica; 03_Nagle_OFF_Jogos_TCP.ps1 (mesmos valores em toda interface com IP) é deduplicado, e o texto honesto sobre UDP foi para o "O que muda".
- FSO: tweak-fso.ps1 (AVANCADO) e 03_FSO_..._TESTE.reg viram um só fso-off, com os 5 valores do .reg (o mais completo, inclui GameDVR_EFSEFeatureFlags), experimental e avançado.
- TCP: 01_Rede_TCPIP_Netsh.bat (mais completo) + os padrões de tweak-rede.ps1 (ECN) = rede-tcp-ajustes.
- Políticas: os tweaks feitos só de valores do Politicas_MegaPack_APLICAR.reg têm requisitos.edicao = Pro. O Equivalentes-Home.reg é um subconjunto de _scripts/gpedit.ps1, que o pack aplica em qualquer edição: esses tweaks ficaram sem requisito de edição (um requisito Home esconderia do Pro valores que o próprio pack aplica no Pro).
- Spooler: o perfil seguro do pack só desligava sem impressora detectada; a condição não cabe num tweak de serviço, então spooler-off ficou no perfil agressivo (avançado, só Extremo).
- SysMain: o pack preservava com 16 GB ou menos; sysmain-off tem requisitos.ramMinGB = 17.
- Core unparking: o pack pulava CPU híbrida sem -Forcar; core-unparking tem requisitos.cpuHibrida = false (sem opção de forçar).
- Energia: o plano escolhe desktop/notebook no próprio script (Desempenho Máximo × Alto desempenho); power-throttling-off tem requisitos.notebook = false; a latência de barramento virou três itens (USB, ASPM, disco).
- Presets: Seguro = privacidade, políticas recomendadas (menos NTFS 8.3, que foi para o Gamer) e limpeza do fluxo automático; Gamer = Seguro + base, latência, energia, rede e serviços (perfil seguro) do otimizar-tudo.ps1; Extremo = todo o resto, menos dns-servidor (opções), os experimentais (fso-off, mouse-teclado-fila-dados), filterkeys-repeticao-rapida (troca o Flags de acessibilidade-atalhos-off) e amd-ulps-off (correção de sintoma, aplicada pela tela GPU).
- Novo: mitigacoes-cpu-off (D-005), só no Extremo.
- Limpeza profunda: Lixeira, cache de shader e WinSxS viraram parâmetros desligados por padrão (cache de shader e WinSxS têm itens próprios).
- Estado entre aplicar e desfazer (TCP, plano de energia, opções de energia ocultas, energia USB/ASPM/disco, core unparking, MSI, ULPS, DNS, Nagle, adaptador de rede, USB/HID, apps removidos, cache de shader) fica em %ProgramData%\Akari\estado\<id>.json: o desfazer volta o valor exato de antes e só cai no padrão do Windows sem esse registro.
- Revisão do PR #3: MSI desfaz por valor original de cada chave (.reg só como extra); limpezas não seguem junction/symlink; dispositivos fantasmas sem Bluetooth; Corrigir packs antigos mantém SysMain desativado e volta Win32PrioritySeparation a 2; OneDrive não desinstala com pastas do usuário dentro dele; To Do, Gravador de Som e Assistência Rápida foram para o perfil agressivo; HAGS inclui Intel (Arc).
- Diagnóstico (v5.1), de saude.ps1: HAGS, plano de energia, TRIM, memória e useplatformclock viraram checagens da página. O que procura estragos de packs antigos (Defender, Windows Update, pagefile, Prefetch, serviços) continua no script saude da Manutenção.
- Diagnóstico (v5.1), de detector.ps1: tempo ligado, pente único, velocidade da memória, idade do driver de vídeo, data da BIOS, saúde e espaço do disco, TRIM, Hz do monitor e Windows em HD. A nota de honestidade foi mantida: gargalo de hardware não se resolve com registro, então esses achados levam a um guia ou a uma explicação, nunca a um tweak.
- Diagnóstico (v5.1), de corrigir.ps1: nada virou checagem nova. A lição de comparar valor exato, e não qualquer texto parecido com desligado, foi seguida na leitura do fsutil e do bcdedit.

## Não migrado (motivo)

| arquivo | linha | ação | motivo |
|---|---|---|---|
| _scripts/backup-registro.ps1 | 13 | `$chaves:PriorityControl.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 14 | `$chaves:GraphicsDrivers.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 15 | `$chaves:Power.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 16 | `$chaves:MemoryManagement.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 17 | `$chaves:SystemProfile.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 18 | `$chaves:DataCollection.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 19 | `$chaves:DeliveryOptimization.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 20 | `$chaves:Mouse.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 21 | `$chaves:Keyboard.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 22 | `$chaves:Desktop.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 23 | `$chaves:Accessibility.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 24 | `$chaves:GameConfigStore.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 25 | `$chaves:GameBar.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 26 | `$chaves:GameDVR.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 27 | `$chaves:ContentDeliveryManager.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 28 | `$chaves:Personalize.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 30 | `$chaves:TcpipInterfaces.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 31 | `$chaves:PoliciesExplorer.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 32 | `$chaves:FileSystem.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 33 | `$chaves:WindowsUpdateAU.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 34 | `$chaves:CloudContent.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 35 | `$chaves:GameDVRPolicy.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 36 | `$chaves:AdvertisingInfo.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 37 | `$chaves:ExplorerAdvanced.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 38 | `$chaves:PushNotifications.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 39 | `$chaves:VisualEffects.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 40 | `$chaves:Dwm.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 41 | `$chaves:SessionManagerKernel.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 42 | `$chaves:Environment.reg` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 47 | `reg.exe export $chaves[$nome] $arq /y` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 52 | `powercfg.exe /getactivescheme` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 53 | `powercfg.exe /list` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 54 | `netsh.exe int tcp show global` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 56 | `Export-Csv (Join-Path $dest 'servicos.csv') -NoTypeInformation -Encoding UTF8 -Force` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 57 | `powercfg.exe /qh SCHEME_CURRENT` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 58 | `bcdedit.exe /export (Join-Path $dest 'bcd.bcd')` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 59 | `fsutil.exe behavior query DisableDeleteNotify` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/backup-registro.ps1 | 0 | `_scripts/backup-registro.ps1` | substituído pelo backup por sessão do app (valores anteriores + .reg das chaves tocadas) e pelo "Só backup do registro" da aba Backup |
| _scripts/estado/apps-removidos.json | 0 | `_scripts/estado/apps-removidos.json` | estado do pack V2, só lido para entender o formato; a v5 usa history.json, backups\ e estado\ próprios |
| _scripts/estado/servicos.json | 0 | `_scripts/estado/servicos.json` | estado do pack V2, só lido para entender o formato; a v5 usa history.json, backups\ e estado\ próprios |
| _scripts/estado/shadercache.json | 0 | `_scripts/estado/shadercache.json` | estado do pack V2, só lido para entender o formato; a v5 usa history.json, backups\ e estado\ próprios |
| _scripts/gpedit.ps1 | 29 | `gpupdate.exe /force` | valores gravados direto no registro já valem; gpupdate /force pode até sobrescrevê-los com a GPO local |
| _scripts/gpedit.ps1 | 52 | `gpupdate.exe /force` | valores gravados direto no registro já valem; gpupdate /force pode até sobrescrevê-los com a GPO local |
| _scripts/restore-point.ps1 | 12 | `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore\DisableSR` | a v5 só reporta a política que bloqueia a Restauração, não a remove (D-011); o script Corrigir packs antigos remove DisableSR |
| _scripts/restore-point.ps1 | 13 | `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore\DisableConfig` | a v5 só reporta a política que bloqueia a Restauração, não a remove (D-011); o script Corrigir packs antigos remove DisableSR |
| _scripts/restore-point.ps1 | 19 | `vssadmin.exe resize shadowstorage /for=C: /on=C: /maxsize=10%` | a v5 não redimensiona o shadow storage (ARCHITECTURE 10.1) |
| _scripts/tweak-fso.ps1 | 20 | `Remove-Item -LiteralPath $m -Force -ErrorAction SilentlyContinue` | marcador para o corrigir.ps1 respeitar o FSO; na v5 o Corrigir packs antigos não mexe no FSO (fso-off tem desfazer próprio) |
| _scripts/tweak-fso.ps1 | 30 | `Save-Estado fso @([pscustomobject]@{ Aplicado = (Get-Date -Format 'yyyy-MM-dd HH:mm') })` | marcador para o corrigir.ps1 respeitar o FSO; na v5 o Corrigir packs antigos não mexe no FSO (fso-off tem desfazer próprio) |
| Aplicativos/Defender.Remover.13.exe | 0 | `Aplicativos/Defender.Remover.13.exe` | Q2: Defender Remover fora da v5 (nem link) |
| CMD Executáveis/01_Rede_TCPIP_Netsh.bat | 12 | `netsh int tcp show global` | só exibe o estado antes/depois; a v5 detecta pelo detect.ps1 |
| CMD Executáveis/01_Rede_TCPIP_Netsh.bat | 29 | `netsh int tcp show global` | só exibe o estado antes/depois; a v5 detecta pelo detect.ps1 |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 10 | `Start-Process powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Verb RunAs` | auto-elevação removida: o app já roda elevado e o script não se relança (contrato 8.5) |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 68 | `Read-Host ENTER para sair` | interação removida: scripts da v5 não pedem entrada (contrato 8.5) |
| CMD Executáveis/03_Limpeza_Profunda.bat | 65 | `choice /c SN /m "Limpar shader cache agora"` | pergunta interativa virou parâmetro (-ComShader, -WinSxS), desligado por padrão |
| CMD Executáveis/03_Limpeza_Profunda.bat | 82 | `choice /c NSR /m "N = pular, S = limpeza segura, R = segura + ResetBase"` | pergunta interativa virou parâmetro (-ComShader, -WinSxS), desligado por padrão |
| CMD Executáveis/03_Nagle_OFF_Jogos_TCP.ps1 | 11 | `Start-Process powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Verb RunAs` | auto-elevação removida: o app já roda elevado e o script não se relança (contrato 8.5) |
| CMD Executáveis/03_Nagle_OFF_Jogos_TCP.ps1 | 25 | `Read-Host ENTER para sair` | interação removida: scripts da v5 não pedem entrada (contrato 8.5) |
| CMD Executáveis/04_DNS_Escolher.ps1 | 9 | `Start-Process powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Verb RunAs` | auto-elevação removida: o app já roda elevado e o script não se relança (contrato 8.5) |
| CMD Executáveis/04_DNS_Escolher.ps1 | 31 | `Read-Host ENTER para sair` | interação removida: scripts da v5 não pedem entrada (contrato 8.5) |
| CMD Executáveis/07_USB_HID_Economia_Energia_OFF.ps1 | 12 | `Start-Process powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Verb RunAs` | auto-elevação removida: o app já roda elevado e o script não se relança (contrato 8.5) |
| CMD Executáveis/07_USB_HID_Economia_Energia_OFF.ps1 | 38 | `Read-Host ENTER para sair` | interação removida: scripts da v5 não pedem entrada (contrato 8.5) |
| CMD Executáveis/09_Dispositivos_Fantasmas_Remover.ps1 | 11 | `Start-Process powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Verb RunAs` | auto-elevação removida: o app já roda elevado e o script não se relança (contrato 8.5) |
| CMD Executáveis/09_Dispositivos_Fantasmas_Remover.ps1 | 16 | `Read-Host` | interação removida: scripts da v5 não pedem entrada (contrato 8.5) |
| CMD Executáveis/09_Dispositivos_Fantasmas_Remover.ps1 | 25 | `Read-Host ENTER para sair` | interação removida: scripts da v5 não pedem entrada (contrato 8.5) |
| CMD Executáveis/ChrisTitus.bat | 8 | `powershell -Command "Start-Process '%~f0' -Verb RunAs"` | lançador (cor, auto-elevação): o card WinUtil abre o PowerShell com aviso de terceiros |
| GPEDIT/01_Mouse_Aceleracao_OFF.reg | 20 | `HKU:\.DEFAULT\Control Panel\Mouse\MouseSpeed` | HKEY_USERS\.DEFAULT é o perfil da tela de logon (sem efeito na sessão do usuário) e o schema só aceita HKLM/HKCU |
| GPEDIT/01_Mouse_Aceleracao_OFF.reg | 21 | `HKU:\.DEFAULT\Control Panel\Mouse\MouseThreshold1` | HKEY_USERS\.DEFAULT é o perfil da tela de logon (sem efeito na sessão do usuário) e o schema só aceita HKLM/HKCU |
| GPEDIT/01_Mouse_Aceleracao_OFF.reg | 22 | `HKU:\.DEFAULT\Control Panel\Mouse\MouseThreshold2` | HKEY_USERS\.DEFAULT é o perfil da tela de logon (sem efeito na sessão do usuário) e o schema só aceita HKLM/HKCU |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 44 | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat\AITEnable` | o próprio pack (corrigir.ps1) remove AITEnable = 0: quebra shims de compatibilidade sem ganho |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 90 | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Psched\NonBestEffortLimit` | mito documentado pelo próprio pack (tweak-rede.ps1, gpedit.ps1, Equivalentes-Home.reg): o Windows não reserva 20% da banda, efeito zero |
| LOGS/ | 0 | `LOGS/` | logs antigos não são migrados (mapa 0.6) |

## Divergências de valor justificadas

| arquivo | linha | valor | divergência | destino | justificativa |
|---|---|---|---|---|---|
| _scripts/tweak-rede.ps1 | 25 | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\NetworkThrottlingIndex` | desfazer remove; padrao = 10 | `tweak:rede-sem-throttling` | o pack apaga o valor no desfazer; sem o valor o Windows usa 10, então o padrão da v5 grava 10 (mesmo efeito, detecção exata) |

## Inventário completo (ação do pack → destino na v5)

| arquivo | linha | tipo | ação | modo | destino | status |
|---|---|---|---|---|---|---|
| _scripts/_comum.ps1 | 62 | comando | `Set-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -Type $Type -Force -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `src:core/Engine.ps1` | migrado |
| _scripts/_comum.ps1 | 84 | comando | `Remove-ItemProperty -LiteralPath $Path -Name $Name -Force -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `src:core/Engine.ps1` | migrado |
| _scripts/_comum.ps1 | 96 | comando | `Stop-Service -Name $Nome -Force -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `src:core/Engine.ps1` | migrado |
| _scripts/_comum.ps1 | 97 | comando | `Set-Service -Name $Nome -StartupType $Tipo -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `src:core/Engine.ps1` | migrado |
| _scripts/_comum.ps1 | 110 | comando | `powercfg.exe @Args` | aplicar | `src:core/Engine.ps1` | migrado |
| _scripts/_comum.ps1 | 159 | comando | `Set-Content -LiteralPath $f -Encoding UTF8 -Force -Confirm:$false` | aplicar | `src:core/Engine.ps1` | migrado |
| _scripts/_comum.ps1 |  | arquivo | `_scripts/_comum.ps1` | aplicar | `src:core/Engine.ps1` | migrado |
| _scripts/amd.ps1 | 52 | reg | `$a.Caminho\EnableUlps` | desfazer | `tweak:amd-ulps-off` | migrado |
| _scripts/amd.ps1 | 54 | reg | `$a.Caminho\EnableUlps` | desfazer | `tweak:amd-ulps-off` | migrado |
| _scripts/amd.ps1 | 56 | reg-remove | `$a.Caminho\EnableUlps_NA` | desfazer | `tweak:amd-ulps-off` | migrado |
| _scripts/amd.ps1 | 77 | reg | `$a.Caminho\EnableUlps` | aplicar | `tweak:amd-ulps-off` | migrado |
| _scripts/amd.ps1 | 78 | reg | `$a.Caminho\EnableUlps_NA` | aplicar | `tweak:amd-ulps-off` | migrado |
| _scripts/amd.ps1 | 80 | comando | `Save-Estado amd $registro` | aplicar | `tweak:amd-ulps-off` | migrado |
| _scripts/amd.ps1 |  | arquivo | `_scripts/amd.ps1` | aplicar | `tweak:amd-ulps-off` | migrado |
| _scripts/atalhos.ps1 |  | arquivo | `_scripts/atalhos.ps1` | aplicar | `config:atalhos.json` | migrado |
| _scripts/ATALHOS/01 - Graficos (GPU por app e HAGS).url |  | arquivo | `_scripts/ATALHOS/01 - Graficos (GPU por app e HAGS).url` | aplicar | `atalho:graficos` | migrado |
| _scripts/ATALHOS/02 - Video avancado (taxa de atualizacao Hz).url |  | arquivo | `_scripts/ATALHOS/02 - Video avancado (taxa de atualizacao Hz).url` | aplicar | `atalho:video-avancado` | migrado |
| _scripts/ATALHOS/03 - Modo de Jogo.url |  | arquivo | `_scripts/ATALHOS/03 - Modo de Jogo.url` | aplicar | `atalho:modo-de-jogo` | migrado |
| _scripts/ATALHOS/04 - Xbox Game Bar.url |  | arquivo | `_scripts/ATALHOS/04 - Xbox Game Bar.url` | aplicar | `atalho:xbox-game-bar` | migrado |
| _scripts/ATALHOS/05 - Nao Perturbe e Assistente de Foco.url |  | arquivo | `_scripts/ATALHOS/05 - Nao Perturbe e Assistente de Foco.url` | aplicar | `atalho:nao-perturbe` | migrado |
| _scripts/ATALHOS/06 - Energia e suspensao.url |  | arquivo | `_scripts/ATALHOS/06 - Energia e suspensao.url` | aplicar | `atalho:energia-suspensao` | migrado |
| _scripts/ATALHOS/07 - Aplicativos de inicializacao.url |  | arquivo | `_scripts/ATALHOS/07 - Aplicativos de inicializacao.url` | aplicar | `atalho:apps-inicializacao` | migrado |
| _scripts/ATALHOS/08 - Rede e Internet (DNS e DoH).url |  | arquivo | `_scripts/ATALHOS/08 - Rede e Internet (DNS e DoH).url` | aplicar | `atalho:rede-internet` | migrado |
| _scripts/ATALHOS/09 - Mouse.url |  | arquivo | `_scripts/ATALHOS/09 - Mouse.url` | aplicar | `atalho:mouse` | migrado |
| _scripts/ATALHOS/10 - Windows Update.url |  | arquivo | `_scripts/ATALHOS/10 - Windows Update.url` | aplicar | `atalho:windows-update` | migrado |
| _scripts/ATALHOS/11 - Seguranca do Windows.url |  | arquivo | `_scripts/ATALHOS/11 - Seguranca do Windows.url` | aplicar | `atalho:seguranca-windows` | migrado |
| _scripts/ATALHOS/12 - Sensor de Armazenamento.url |  | arquivo | `_scripts/ATALHOS/12 - Sensor de Armazenamento.url` | aplicar | `atalho:sensor-armazenamento` | migrado |
| _scripts/ATALHOS/13 - Solucao de problemas.url |  | arquivo | `_scripts/ATALHOS/13 - Solucao de problemas.url` | aplicar | `atalho:solucao-problemas` | migrado |
| _scripts/ATALHOS/20 - Planos de Energia.lnk |  | arquivo | `_scripts/ATALHOS/20 - Planos de Energia.lnk` | aplicar | `atalho:planos-energia` | migrado |
| _scripts/ATALHOS/21 - Efeitos Visuais (Desempenho).lnk |  | arquivo | `_scripts/ATALHOS/21 - Efeitos Visuais (Desempenho).lnk` | aplicar | `atalho:efeitos-visuais` | migrado |
| _scripts/ATALHOS/22 - Restauracao do Sistema.lnk |  | arquivo | `_scripts/ATALHOS/22 - Restauracao do Sistema.lnk` | aplicar | `atalho:protecao-sistema` | migrado |
| _scripts/ATALHOS/23 - Restaurar o PC (rstrui).lnk |  | arquivo | `_scripts/ATALHOS/23 - Restaurar o PC (rstrui).lnk` | aplicar | `atalho:restaurar-pc` | migrado |
| _scripts/ATALHOS/24 - Adaptadores de Rede.lnk |  | arquivo | `_scripts/ATALHOS/24 - Adaptadores de Rede.lnk` | aplicar | `atalho:adaptadores-rede` | migrado |
| _scripts/ATALHOS/25 - Som.lnk |  | arquivo | `_scripts/ATALHOS/25 - Som.lnk` | aplicar | `atalho:som` | migrado |
| _scripts/ATALHOS/26 - Gerenciador de Dispositivos.lnk |  | arquivo | `_scripts/ATALHOS/26 - Gerenciador de Dispositivos.lnk` | aplicar | `atalho:gerenciador-dispositivos` | migrado |
| _scripts/ATALHOS/27 - Servicos.lnk |  | arquivo | `_scripts/ATALHOS/27 - Servicos.lnk` | aplicar | `atalho:servicos` | migrado |
| _scripts/ATALHOS/28 - Monitor de Recursos.lnk |  | arquivo | `_scripts/ATALHOS/28 - Monitor de Recursos.lnk` | aplicar | `atalho:monitor-recursos` | migrado |
| _scripts/ATALHOS/29 - Gerenciador de Tarefas.lnk |  | arquivo | `_scripts/ATALHOS/29 - Gerenciador de Tarefas.lnk` | aplicar | `atalho:gerenciador-tarefas` | migrado |
| _scripts/ATALHOS/30 - DirectX (dxdiag).lnk |  | arquivo | `_scripts/ATALHOS/30 - DirectX (dxdiag).lnk` | aplicar | `atalho:dxdiag` | migrado |
| _scripts/ATALHOS/31 - Limpeza de Disco.lnk |  | arquivo | `_scripts/ATALHOS/31 - Limpeza de Disco.lnk` | aplicar | `atalho:limpeza-disco` | migrado |
| _scripts/ATALHOS/32 - Configuracao do Sistema (msconfig).lnk |  | arquivo | `_scripts/ATALHOS/32 - Configuracao do Sistema (msconfig).lnk` | aplicar | `atalho:msconfig` | migrado |
| _scripts/ATALHOS/33 - Editor do Registro.lnk |  | arquivo | `_scripts/ATALHOS/33 - Editor do Registro.lnk` | aplicar | `atalho:editor-registro` | migrado |
| _scripts/ATALHOS/34 - Politicas de Grupo (so Pro).lnk |  | arquivo | `_scripts/ATALHOS/34 - Politicas de Grupo (so Pro).lnk` | aplicar | `atalho:politicas-grupo` | migrado |
| _scripts/ATALHOS/35 - Visualizador de Eventos.lnk |  | arquivo | `_scripts/ATALHOS/35 - Visualizador de Eventos.lnk` | aplicar | `atalho:visualizador-eventos` | migrado |
| _scripts/backup-registro.ps1 | 13 | tabela | `$chaves:PriorityControl.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 14 | tabela | `$chaves:GraphicsDrivers.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 15 | tabela | `$chaves:Power.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 16 | tabela | `$chaves:MemoryManagement.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 17 | tabela | `$chaves:SystemProfile.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 18 | tabela | `$chaves:DataCollection.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 19 | tabela | `$chaves:DeliveryOptimization.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 20 | tabela | `$chaves:Mouse.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 21 | tabela | `$chaves:Keyboard.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 22 | tabela | `$chaves:Desktop.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 23 | tabela | `$chaves:Accessibility.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 24 | tabela | `$chaves:GameConfigStore.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 25 | tabela | `$chaves:GameBar.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 26 | tabela | `$chaves:GameDVR.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 27 | tabela | `$chaves:ContentDeliveryManager.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 28 | tabela | `$chaves:Personalize.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 30 | tabela | `$chaves:TcpipInterfaces.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 31 | tabela | `$chaves:PoliciesExplorer.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 32 | tabela | `$chaves:FileSystem.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 33 | tabela | `$chaves:WindowsUpdateAU.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 34 | tabela | `$chaves:CloudContent.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 35 | tabela | `$chaves:GameDVRPolicy.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 36 | tabela | `$chaves:AdvertisingInfo.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 37 | tabela | `$chaves:ExplorerAdvanced.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 38 | tabela | `$chaves:PushNotifications.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 39 | tabela | `$chaves:VisualEffects.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 40 | tabela | `$chaves:Dwm.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 41 | tabela | `$chaves:SessionManagerKernel.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 42 | tabela | `$chaves:Environment.reg` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 47 | comando | `reg.exe export $chaves[$nome] $arq /y` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 52 | comando | `powercfg.exe /getactivescheme` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 53 | comando | `powercfg.exe /list` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 54 | comando | `netsh.exe int tcp show global` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 56 | comando | `Export-Csv (Join-Path $dest 'servicos.csv') -NoTypeInformation -Encoding UTF8 -Force` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 57 | comando | `powercfg.exe /qh SCHEME_CURRENT` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 58 | comando | `bcdedit.exe /export (Join-Path $dest 'bcd.bcd')` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 | 59 | comando | `fsutil.exe behavior query DisableDeleteNotify` | aplicar | `nao` | nao-migrado |
| _scripts/backup-registro.ps1 |  | arquivo | `_scripts/backup-registro.ps1` | aplicar | `nao` | nao-migrado |
| _scripts/core-unparking.ps1 | 32 | comando | `powercfg.exe /qh $plano 54533251-82be-4824-96c1-47b60b740d00 $setting` | aplicar | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 37 | comando | `powercfg.exe /getactivescheme` | aplicar | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 47 | comando | `powercfg.exe -setacvalueindex $planoAtual 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c1df-4637-891a-dec35c318583 $minAC` | desfazer | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 48 | comando | `powercfg.exe -setdcvalueindex $planoAtual 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c1df-4637-891a-dec35c318583 $minDC` | desfazer | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 49 | comando | `powercfg.exe -setacvalueindex $planoAtual 54533251-82be-4824-96c1-47b60b740d00 ea062031-0e34-4ff1-9b6d-eb1059334028 $maxAC` | desfazer | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 50 | comando | `powercfg.exe -setdcvalueindex $planoAtual 54533251-82be-4824-96c1-47b60b740d00 ea062031-0e34-4ff1-9b6d-eb1059334028 $maxDC` | desfazer | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 51 | comando | `powercfg.exe -setactive $planoAtual` | desfazer | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 53 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\54533251-82be-4824-96c1-47b60b740d00\0cc5b647-c1df-4637-891a-dec35c318583\Attributes` | desfazer | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 54 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\54533251-82be-4824-96c1-47b60b740d00\ea062031-0e34-4ff1-9b6d-eb1059334028\Attributes` | desfazer | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 74 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\54533251-82be-4824-96c1-47b60b740d00\0cc5b647-c1df-4637-891a-dec35c318583\Attributes` | aplicar | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 75 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\54533251-82be-4824-96c1-47b60b740d00\ea062031-0e34-4ff1-9b6d-eb1059334028\Attributes` | aplicar | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 82 | comando | `Save-Estado core-unparking $registro` | aplicar | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 87 | comando | `powercfg.exe -setacvalueindex $planoAtual 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c1df-4637-891a-dec35c318583 100` | aplicar | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 88 | comando | `powercfg.exe -setacvalueindex $planoAtual 54533251-82be-4824-96c1-47b60b740d00 ea062031-0e34-4ff1-9b6d-eb1059334028 100` | aplicar | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 | 89 | comando | `powercfg.exe -setactive $planoAtual` | aplicar | `tweak:core-unparking` | migrado |
| _scripts/core-unparking.ps1 |  | arquivo | `_scripts/core-unparking.ps1` | aplicar | `tweak:core-unparking` | migrado |
| _scripts/corrigir.ps1 | 136 | tabela | `$restaurar:Ndu` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 137 | tabela | `$restaurar:wuauserv` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 138 | tabela | `$restaurar:BITS` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 139 | tabela | `$restaurar:CryptSvc` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 140 | tabela | `$restaurar:Dnscache` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 141 | tabela | `$restaurar:Audiosrv` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 142 | tabela | `$restaurar:AudioEndpointBuilder` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 143 | tabela | `$restaurar:Themes` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 144 | tabela | `$restaurar:EventLog` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 145 | tabela | `$restaurar:Dhcp` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 146 | tabela | `$restaurar:nsi` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 147 | tabela | `$restaurar:Schedule` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 148 | tabela | `$restaurar:PlugPlay` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 19 | reg-remove | `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment\GPU_SCHEDULER_MODE` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 28 | comando | `Remove-Item -LiteralPath $k.PSPath -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 33 | reg-remove | `HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer\NoInstrumentation` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 34 | reg-remove | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer\NoInstrumentation` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 36 | reg-remove | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat\AITEnable` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 45 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters\EnablePrefetcher` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 49 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters\EnableSuperfetch` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 56 | servico | `SysMain -> Automatic` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 57 | comando | `Start-Service SysMain -ErrorAction SilentlyContinue` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 68 | comando | `Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 81 | reg | `HKCU:\Control Panel\Desktop\AutoEndTasks` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 85 | reg | `HKCU:\Control Panel\Desktop\HungAppTimeout` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 89 | reg | `HKCU:\Control Panel\Desktop\WaitToKillAppTimeout` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 92 | reg-remove | `HKCU:\Control Panel\Desktop\LowLevelHooksTimeout` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 97 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\WaitToKillServiceTimeout` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 105 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\SystemResponsiveness` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 109 | reg-remove | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\NetworkThrottlingIndex` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 116 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl\Win32PrioritySeparation` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 118 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl\Win32PrioritySeparation` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 129 | reg-remove | `HKCU:\System\GameConfigStore\$v` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 153 | servico | `$n -> $restaurar[$n][0]` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 160 | reg-remove | `HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\DisableAntiSpyware` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 161 | reg-remove | `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore\DisableSR` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 174 | comando | `netsh.exe int tcp show global` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 176 | comando | `netsh.exe int tcp set global autotuninglevel=normal` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 | 185 | reg-remove | `HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications\ToastEnabled` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/corrigir.ps1 |  | arquivo | `_scripts/corrigir.ps1` | aplicar | `script:corrigir-packs-antigos` | migrado |
| _scripts/debloat.ps1 | 46 | tabela | `$seguro:Microsoft.BingWeather` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 47 | tabela | `$seguro:Microsoft.BingNews` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 48 | tabela | `$seguro:Microsoft.GetHelp` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 49 | tabela | `$seguro:Microsoft.Getstarted` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 50 | tabela | `$seguro:Microsoft.WindowsMaps` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 51 | tabela | `$seguro:Microsoft.WindowsFeedbackHub` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 52 | tabela | `$seguro:Microsoft.MicrosoftSolitaireCollection` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 53 | tabela | `$seguro:Microsoft.MicrosoftOfficeHub` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 54 | tabela | `$seguro:Microsoft.549981C3F5F10` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 55 | tabela | `$seguro:Microsoft.Todos` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 56 | tabela | `$seguro:Microsoft.PowerAutomateDesktop` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 57 | tabela | `$seguro:Clipchamp.Clipchamp` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 58 | tabela | `$seguro:Microsoft.WindowsSoundRecorder` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 59 | tabela | `$seguro:MicrosoftCorporationII.QuickAssist` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 60 | tabela | `$seguro:Microsoft.People` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 63 | tabela | `$agressivo:Microsoft.XboxGamingOverlay` | aplicar | `tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 64 | tabela | `$agressivo:Microsoft.XboxGameOverlay` | aplicar | `tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 65 | tabela | `$agressivo:Microsoft.XboxSpeechToTextOverlay` | aplicar | `tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 66 | tabela | `$agressivo:Microsoft.ZuneMusic` | aplicar | `tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 67 | tabela | `$agressivo:Microsoft.ZuneVideo` | aplicar | `tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 68 | tabela | `$agressivo:Microsoft.YourPhone` | aplicar | `tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 69 | tabela | `$agressivo:Microsoft.OutlookForWindows` | aplicar | `tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 70 | tabela | `$agressivo:Microsoft.windowscommunicationsapps` | aplicar | `tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 71 | tabela | `$agressivo:MicrosoftTeams` | aplicar | `tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 72 | tabela | `$agressivo:MSTeams` | aplicar | `tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 83 | comando | `Get-AppxPackage -AllUsers -Name $item.Id -ErrorAction SilentlyContinue` | desfazer | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 87 | comando | `Add-AppxPackage -DisableDevelopmentMode -Register $m -ErrorAction SilentlyContinue` | desfazer | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 88 | comando | `Get-AppxPackage -Name $item.Id -ErrorAction SilentlyContinue` | desfazer | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 108 | comando | `Get-AppxPackage -ErrorAction SilentlyContinue` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 115 | comando | `Get-AppxPackage -Name $id -ErrorAction SilentlyContinue` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 116 | comando | `Remove-AppxPackage -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 118 | comando | `Get-AppxPackage -Name $id -ErrorAction SilentlyContinue` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 | 129 | comando | `Save-Estado apps-removidos $registro` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/debloat.ps1 |  | arquivo | `_scripts/debloat.ps1` | aplicar | `tweak:apps-remover-seguro;tweak:apps-remover-agressivo` | migrado |
| _scripts/desfazer-tudo.ps1 |  | arquivo | `_scripts/desfazer-tudo.ps1` | aplicar | `ui:Backup > Desfazer tudo` | migrado |
| _scripts/detector.ps1 | 122 | comando | `fsutil.exe behavior query DisableDeleteNotify` | aplicar | `script:detector-hardware;src:core/Stats.ps1;src:core/Diagnostico.ps1` | migrado |
| _scripts/detector.ps1 |  | arquivo | `_scripts/detector.ps1` | aplicar | `script:detector-hardware;src:core/Stats.ps1;src:core/Diagnostico.ps1` | migrado |
| _scripts/estado/apps-removidos.json |  | arquivo | `_scripts/estado/apps-removidos.json` | aplicar | `nao` | nao-migrado |
| _scripts/estado/servicos.json |  | arquivo | `_scripts/estado/servicos.json` | aplicar | `nao` | nao-migrado |
| _scripts/estado/shadercache.json |  | arquivo | `_scripts/estado/shadercache.json` | aplicar | `nao` | nao-migrado |
| _scripts/gpedit.ps1 | 23 | reg-remove | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization\DODownloadMode` | desfazer | `tweak:delivery-optimization-sem-p2p` | migrado |
| _scripts/gpedit.ps1 | 24 | reg-remove | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU\NoAutoRebootWithLoggedOnUsers` | desfazer | `tweak:windows-update-sem-reinicio` | migrado |
| _scripts/gpedit.ps1 | 25 | reg-remove | `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer\NoDriveTypeAutoRun` | desfazer | `tweak:autoplay-off` | migrado |
| _scripts/gpedit.ps1 | 26 | reg-remove | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\AllowTelemetry` | desfazer | `tweak:telemetria-minima` | migrado |
| _scripts/gpedit.ps1 | 27 | reg-remove | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent\DisableWindowsConsumerFeatures` | desfazer | `tweak:experiencias-consumidor-off` | migrado |
| _scripts/gpedit.ps1 | 28 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem\NtfsDisable8dot3NameCreation` | desfazer | `tweak:ntfs-8dot3-off` | migrado |
| _scripts/gpedit.ps1 | 29 | comando | `gpupdate.exe /force` | desfazer | `nao` | nao-migrado |
| _scripts/gpedit.ps1 | 37 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization\DODownloadMode` | aplicar | `tweak:delivery-optimization-sem-p2p` | migrado |
| _scripts/gpedit.ps1 | 40 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU\NoAutoRebootWithLoggedOnUsers` | aplicar | `tweak:windows-update-sem-reinicio` | migrado |
| _scripts/gpedit.ps1 | 43 | reg | `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer\NoDriveTypeAutoRun` | aplicar | `tweak:autoplay-off` | migrado |
| _scripts/gpedit.ps1 | 45 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\AllowTelemetry` | aplicar | `tweak:telemetria-minima` | migrado |
| _scripts/gpedit.ps1 | 47 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent\DisableWindowsConsumerFeatures` | aplicar | `tweak:experiencias-consumidor-off` | migrado |
| _scripts/gpedit.ps1 | 50 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem\NtfsDisable8dot3NameCreation` | aplicar | `tweak:ntfs-8dot3-off` | migrado |
| _scripts/gpedit.ps1 | 52 | comando | `gpupdate.exe /force` | aplicar | `nao` | nao-migrado |
| _scripts/gpedit.ps1 |  | arquivo | `_scripts/gpedit.ps1` | aplicar | `config:tweaks.json` | migrado |
| _scripts/limpeza.ps1 | 37 | comando | `Remove-Item -LiteralPath $f.FullName -Force -Confirm:$false -ErrorAction Stop` | aplicar | `tweak:limpeza-temporarios;script:limpeza-winsxs` | migrado |
| _scripts/limpeza.ps1 | 44 | comando | `Remove-Item -Force -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `tweak:limpeza-temporarios;script:limpeza-winsxs` | migrado |
| _scripts/limpeza.ps1 | 57 | comando | `Remove-Item -Force -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `tweak:limpeza-temporarios;script:limpeza-winsxs` | migrado |
| _scripts/limpeza.ps1 | 61 | comando | `ipconfig.exe /flushdns` | aplicar | `tweak:limpeza-temporarios;script:limpeza-winsxs` | migrado |
| _scripts/limpeza.ps1 | 66 | comando | `DISM.exe /Online /Cleanup-Image /StartComponentCleanup /Quiet` | aplicar | `script:limpeza-winsxs` | migrado |
| _scripts/limpeza.ps1 |  | arquivo | `_scripts/limpeza.ps1` | aplicar | `tweak:limpeza-temporarios;script:limpeza-winsxs` | migrado |
| _scripts/manutencao.ps1 | 26 | comando | `DISM.exe /Online /Cleanup-Image /ScanHealth` | aplicar | `script:reparo-integridade` | migrado |
| _scripts/manutencao.ps1 | 29 | comando | `DISM.exe /Online /Cleanup-Image /RestoreHealth` | aplicar | `script:reparo-integridade` | migrado |
| _scripts/manutencao.ps1 | 37 | comando | `sfc.exe /scannow` | aplicar | `script:reparo-integridade` | migrado |
| _scripts/manutencao.ps1 | 51 | comando | `Stop-Service -Name $s -Force -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `script:reparar-windows-update` | migrado |
| _scripts/manutencao.ps1 | 59 | comando | `Remove-Item -LiteralPath $($par[0]).old -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `script:reparo-integridade;script:reparar-windows-update;script:cache-shader;script:onedrive-inicializacao-off;script:onedrive-desinstalar` | migrado |
| _scripts/manutencao.ps1 | 61 | comando | `Rename-Item -LiteralPath $par[0] -NewName $($par[1]).old -Force -ErrorAction SilentlyContinue` | aplicar | `script:reparar-windows-update` | migrado |
| _scripts/manutencao.ps1 | 68 | comando | `Start-Service -Name $s -ErrorAction SilentlyContinue` | aplicar | `script:reparar-windows-update` | migrado |
| _scripts/manutencao.ps1 | 72 | comando | `usoclient.exe StartScan` | aplicar | `script:reparar-windows-update` | migrado |
| _scripts/manutencao.ps1 | 93 | comando | `Save-Estado shadercache @([pscustomobject]@{ Drivers = $drv; Data = (Get-Date -Format 'yyyy-MM-dd HH:mm') })` | aplicar | `script:cache-shader` | migrado |
| _scripts/manutencao.ps1 | 109 | comando | `Remove-Item -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `script:cache-shader` | migrado |
| _scripts/manutencao.ps1 | 119 | reg-remove | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Run\OneDrive` | aplicar | `script:onedrive-inicializacao-off` | migrado |
| _scripts/manutencao.ps1 | 120 | reg-remove | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Run\OneDriveSetup` | aplicar | `script:onedrive-inicializacao-off` | migrado |
| _scripts/manutencao.ps1 | 132 | comando | `Stop-Process -Name OneDrive -Force -ErrorAction SilentlyContinue` | aplicar | `script:onedrive-desinstalar` | migrado |
| _scripts/manutencao.ps1 |  | arquivo | `_scripts/manutencao.ps1` | aplicar | `script:reparo-integridade;script:reparar-windows-update;script:cache-shader;script:onedrive-inicializacao-off;script:onedrive-desinstalar` | migrado |
| _scripts/msi-mode.ps1 | 57 | comando | `reg.exe import $_.FullName` | desfazer | `tweak:msi-mode` | migrado |
| _scripts/msi-mode.ps1 | 65 | reg-remove | `$a.Caminho\MSISupported` | desfazer | `tweak:msi-mode` | migrado |
| _scripts/msi-mode.ps1 | 97 | comando | `reg.exe export $regKey $regFile /y` | aplicar | `tweak:msi-mode` | migrado |
| _scripts/msi-mode.ps1 | 102 | reg | `$a.Caminho\MSISupported` | aplicar | `tweak:msi-mode` | migrado |
| _scripts/msi-mode.ps1 |  | arquivo | `_scripts/msi-mode.ps1` | aplicar | `tweak:msi-mode` | migrado |
| _scripts/nagle.ps1 | 30 | comando | `Remove-ItemProperty -LiteralPath $p -Name $v -Force -Confirm:$false -ErrorAction SilentlyContinue` | desfazer | `tweak:nagle-off` | migrado |
| _scripts/nagle.ps1 | 58 | comando | `Set-ItemProperty -LiteralPath $p -Name TcpAckFrequency -Value 1 -Type DWord -Force -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `tweak:nagle-off` | migrado |
| _scripts/nagle.ps1 | 59 | comando | `Set-ItemProperty -LiteralPath $p -Name TCPNoDelay -Value 1 -Type DWord -Force -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `tweak:nagle-off` | migrado |
| _scripts/nagle.ps1 | 60 | comando | `Set-ItemProperty -LiteralPath $p -Name TcpDelAckTicks -Value 0 -Type DWord -Force -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `tweak:nagle-off` | migrado |
| _scripts/nagle.ps1 |  | arquivo | `_scripts/nagle.ps1` | aplicar | `tweak:nagle-off` | migrado |
| _scripts/nvidia.ps1 | 52 | comando | `Start-Process -FilePath $exe -ErrorAction SilentlyContinue` | desfazer | `nip:akari-v2;src:core/Nvidia.ps1` | migrado |
| _scripts/nvidia.ps1 | 79 | comando | `Start-Process -FilePath $exe -ArgumentList "$nip" -PassThru` | aplicar | `nip:akari-v2;src:core/Nvidia.ps1` | migrado |
| _scripts/nvidia.ps1 | 83 | comando | `Start-Process -FilePath $exe -ArgumentList '-silentImport', "`"$nip`"" -PassThru -WindowStyle Hidden` | aplicar | `nip:akari-v2;src:core/Nvidia.ps1` | migrado |
| _scripts/nvidia.ps1 | 85 | comando | `Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue` | aplicar | `nip:akari-v2;src:core/Nvidia.ps1` | migrado |
| _scripts/nvidia.ps1 |  | arquivo | `_scripts/nvidia.ps1` | aplicar | `nip:akari-v2;src:core/Nvidia.ps1` | migrado |
| _scripts/otimizar-tudo.ps1 |  | arquivo | `_scripts/otimizar-tudo.ps1` | aplicar | `presets:presets.json` | migrado |
| _scripts/restore-point.ps1 | 12 | reg-remove | `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore\DisableSR` | aplicar | `nao` | nao-migrado |
| _scripts/restore-point.ps1 | 13 | reg-remove | `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore\DisableConfig` | aplicar | `nao` | nao-migrado |
| _scripts/restore-point.ps1 | 15 | comando | `Enable-ComputerRestore -Drive C:\ -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `backup:New-AkariRestorePoint` | migrado |
| _scripts/restore-point.ps1 | 19 | comando | `vssadmin.exe resize shadowstorage /for=C: /on=C: /maxsize=10%` | aplicar | `nao` | nao-migrado |
| _scripts/restore-point.ps1 | 26 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore\SystemRestorePointCreationFrequency` | aplicar | `backup:New-AkariRestorePoint` | migrado |
| _scripts/restore-point.ps1 | 30 | comando | `Checkpoint-Computer -Description $Descricao -RestorePointType MODIFY_SETTINGS -Confirm:$false -ErrorAction SilentlyContinue` | aplicar | `backup:New-AkariRestorePoint` | migrado |
| _scripts/restore-point.ps1 | 32 | comando | `Remove-ItemProperty -LiteralPath HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore -Name SystemRestorePointCreationFrequency ` | aplicar | `backup:New-AkariRestorePoint` | migrado |
| _scripts/restore-point.ps1 | 33 | comando | `Set-ItemProperty -LiteralPath HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore -Name SystemRestorePointCreationFrequency -Va` | aplicar | `backup:New-AkariRestorePoint` | migrado |
| _scripts/restore-point.ps1 |  | arquivo | `_scripts/restore-point.ps1` | aplicar | `backup:New-AkariRestorePoint` | migrado |
| _scripts/saude.ps1 | 101 | tabela | `$servicos:Ndu` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 102 | tabela | `$servicos:Audiosrv` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 103 | tabela | `$servicos:AudioEndpointBuilder` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 104 | tabela | `$servicos:BITS` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 105 | tabela | `$servicos:CryptSvc` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 106 | tabela | `$servicos:Dhcp` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 107 | tabela | `$servicos:Dnscache` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 108 | tabela | `$servicos:Themes` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 109 | tabela | `$servicos:WSearch` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 110 | tabela | `$servicos:EventLog` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 111 | tabela | `$servicos:nvlddmkm` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 137 | comando | `powercfg /getactivescheme` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 147 | comando | `netsh int tcp show global` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 166 | comando | `fsutil.exe behavior query DisableDeleteNotify` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 | 197 | comando | `bcdedit.exe /enum {current}` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/saude.ps1 |  | arquivo | `_scripts/saude.ps1` | aplicar | `script:saude;src:core/Diagnostico.ps1` | migrado |
| _scripts/servicos.ps1 | 36 | tabela | `$seguro:Fax` | aplicar | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 37 | tabela | `$seguro:RetailDemo` | aplicar | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 38 | tabela | `$seguro:MapsBroker` | aplicar | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 39 | tabela | `$seguro:PhoneSvc` | aplicar | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 40 | tabela | `$seguro:WalletService` | aplicar | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 41 | tabela | `$seguro:SEMgrSvc` | aplicar | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 42 | tabela | `$seguro:RemoteRegistry` | aplicar | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 43 | tabela | `$seguro:WpcMonSvc` | aplicar | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 44 | tabela | `$seguro:dmwappushservice` | aplicar | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 47 | tabela | `$agressivo:WSearch` | aplicar | `tweak:wsearch-off` | migrado |
| _scripts/servicos.ps1 | 48 | tabela | `$agressivo:lfsvc` | aplicar | `tweak:geolocalizacao-off` | migrado |
| _scripts/servicos.ps1 | 49 | tabela | `$agressivo:SysMain` | aplicar | `tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 28 | servico | `$d.Nome -> $d.TipoOriginal` | desfazer | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 29 | comando | `Start-Service $d.Nome -ErrorAction SilentlyContinue` | desfazer | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 89 | servico | `$n -> Disabled` | aplicar | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 | 93 | comando | `Save-Estado servicos $registro` | aplicar | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/servicos.ps1 |  | arquivo | `_scripts/servicos.ps1` | aplicar | `tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| _scripts/tweak-base.ps1 | 11 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl\Win32PrioritySeparation` | desfazer | `tweak:prioridade-primeiro-plano` | migrado |
| _scripts/tweak-base.ps1 | 12 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\SystemResponsiveness` | desfazer | `tweak:mmcss-responsividade` | migrado |
| _scripts/tweak-base.ps1 | 15 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Priority` | desfazer | `tweak:mmcss-perfil-jogos` | migrado |
| _scripts/tweak-base.ps1 | 16 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Scheduling Category` | desfazer | `tweak:mmcss-perfil-jogos` | migrado |
| _scripts/tweak-base.ps1 | 17 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\SFIO Priority` | desfazer | `tweak:mmcss-perfil-jogos` | migrado |
| _scripts/tweak-base.ps1 | 18 | reg | `HKCU:\System\GameConfigStore\GameDVR_Enabled` | desfazer | `tweak:gamedvr-off` | migrado |
| _scripts/tweak-base.ps1 | 19 | reg | `HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR\AppCaptureEnabled` | desfazer | `tweak:gamedvr-off` | migrado |
| _scripts/tweak-base.ps1 | 20 | reg | `HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR\HistoricalCaptureEnabled` | desfazer | `tweak:gamedvr-off` | migrado |
| _scripts/tweak-base.ps1 | 21 | reg-remove | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR\AllowGameDVR` | desfazer | `tweak:gamedvr-off` | migrado |
| _scripts/tweak-base.ps1 | 22 | reg-remove | `HKCU:\SOFTWARE\Microsoft\GameBar\ShowStartupPanel` | desfazer | `tweak:gamedvr-off` | migrado |
| _scripts/tweak-base.ps1 | 23 | reg | `HKCU:\SOFTWARE\Microsoft\GameBar\UseNexusForGameBarEnabled` | desfazer | `tweak:gamedvr-off` | migrado |
| _scripts/tweak-base.ps1 | 24 | reg | `HKCU:\SOFTWARE\Microsoft\GameBar\AutoGameModeEnabled` | desfazer | `tweak:modo-de-jogo-on` | migrado |
| _scripts/tweak-base.ps1 | 31 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl\Win32PrioritySeparation` | aplicar | `tweak:prioridade-primeiro-plano` | migrado |
| _scripts/tweak-base.ps1 | 34 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\SystemResponsiveness` | aplicar | `tweak:mmcss-responsividade` | migrado |
| _scripts/tweak-base.ps1 | 37 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\GPU Priority` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| _scripts/tweak-base.ps1 | 38 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Priority` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| _scripts/tweak-base.ps1 | 39 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Scheduling Category` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| _scripts/tweak-base.ps1 | 40 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\SFIO Priority` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| _scripts/tweak-base.ps1 | 41 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Clock Rate` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| _scripts/tweak-base.ps1 | 42 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Background Only` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| _scripts/tweak-base.ps1 | 43 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Affinity` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| _scripts/tweak-base.ps1 | 44 | reg | `HKCU:\SOFTWARE\Microsoft\GameBar\AutoGameModeEnabled` | aplicar | `tweak:modo-de-jogo-on` | migrado |
| _scripts/tweak-base.ps1 | 45 | reg | `HKCU:\System\GameConfigStore\GameDVR_Enabled` | aplicar | `tweak:gamedvr-off` | migrado |
| _scripts/tweak-base.ps1 | 46 | reg | `HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR\AppCaptureEnabled` | aplicar | `tweak:gamedvr-off` | migrado |
| _scripts/tweak-base.ps1 | 47 | reg | `HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR\HistoricalCaptureEnabled` | aplicar | `tweak:gamedvr-off` | migrado |
| _scripts/tweak-base.ps1 | 48 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR\AllowGameDVR` | aplicar | `tweak:gamedvr-off` | migrado |
| _scripts/tweak-base.ps1 | 49 | reg | `HKCU:\SOFTWARE\Microsoft\GameBar\ShowStartupPanel` | aplicar | `tweak:gamedvr-off` | migrado |
| _scripts/tweak-base.ps1 | 50 | reg | `HKCU:\SOFTWARE\Microsoft\GameBar\UseNexusForGameBarEnabled` | aplicar | `tweak:gamedvr-off` | migrado |
| _scripts/tweak-base.ps1 |  | arquivo | `_scripts/tweak-base.ps1` | aplicar | `config:tweaks.json` | migrado |
| _scripts/tweak-efeitos.ps1 | 11 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize\EnableTransparency` | desfazer | `tweak:transparencia-off` | migrado |
| _scripts/tweak-efeitos.ps1 | 12 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects\VisualFXSetting` | desfazer | `tweak:efeitos-visuais-personalizado` | migrado |
| _scripts/tweak-efeitos.ps1 | 13 | reg | `HKCU:\Control Panel\Desktop\WindowMetrics\MinAnimate` | desfazer | `tweak:animacoes-off` | migrado |
| _scripts/tweak-efeitos.ps1 | 14 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarAnimations` | desfazer | `tweak:animacoes-off` | migrado |
| _scripts/tweak-efeitos.ps1 | 19 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize\EnableTransparency` | aplicar | `tweak:transparencia-off` | migrado |
| _scripts/tweak-efeitos.ps1 | 20 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects\VisualFXSetting` | aplicar | `tweak:efeitos-visuais-personalizado` | migrado |
| _scripts/tweak-efeitos.ps1 | 21 | reg | `HKCU:\Control Panel\Desktop\WindowMetrics\MinAnimate` | aplicar | `tweak:animacoes-off` | migrado |
| _scripts/tweak-efeitos.ps1 | 22 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarAnimations` | aplicar | `tweak:animacoes-off` | migrado |
| _scripts/tweak-efeitos.ps1 |  | arquivo | `_scripts/tweak-efeitos.ps1` | aplicar | `config:tweaks.json` | migrado |
| _scripts/tweak-energia.ps1 | 31 | comando | `powercfg.exe -setactive SCHEME_BALANCED` | desfazer | `tweak:plano-energia-desempenho` | migrado |
| _scripts/tweak-energia.ps1 | 33 | comando | `powercfg.exe -setacvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 1` | desfazer | `tweak:energia-usb-suspensao-off` | migrado |
| _scripts/tweak-energia.ps1 | 34 | comando | `powercfg.exe -setacvalueindex SCHEME_CURRENT 501a4d13-42af-4429-9fd1-a8218c268e20 ee12f906-d277-404b-b6da-e5fa1a576df5 1` | desfazer | `tweak:energia-pcie-aspm-off` | migrado |
| _scripts/tweak-energia.ps1 | 35 | comando | `powercfg.exe -setacvalueindex SCHEME_CURRENT 0012ee47-9041-4b5d-9b77-535fba8b1442 6738e2c4-e8a5-4a42-b16a-e040e769756e 1200` | desfazer | `tweak:energia-disco-sem-desligar` | migrado |
| _scripts/tweak-energia.ps1 | 36 | comando | `powercfg.exe -setactive SCHEME_CURRENT` | desfazer | `tweak:energia-usb-suspensao-off;tweak:energia-pcie-aspm-off;tweak:energia-disco-sem-desligar` | migrado |
| _scripts/tweak-energia.ps1 | 38 | comando | `powercfg.exe -delete 88888888-4444-4444-4444-121212121212` | desfazer | `tweak:plano-energia-desempenho` | migrado |
| _scripts/tweak-energia.ps1 | 40 | reg-remove | `HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling\PowerThrottlingOff` | desfazer | `tweak:power-throttling-off` | migrado |
| _scripts/tweak-energia.ps1 | 57 | comando | `powercfg.exe -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 88888888-4444-4444-4444-121212121212` | aplicar | `tweak:plano-energia-desempenho` | migrado |
| _scripts/tweak-energia.ps1 | 58 | comando | `powercfg.exe -setactive 88888888-4444-4444-4444-121212121212` | aplicar | `tweak:plano-energia-desempenho` | migrado |
| _scripts/tweak-energia.ps1 | 59 | comando | `powercfg.exe /getactivescheme` | aplicar | `tweak:plano-energia-desempenho` | migrado |
| _scripts/tweak-energia.ps1 | 62 | comando | `powercfg.exe -setactive SCHEME_MIN` | aplicar | `tweak:plano-energia-desempenho` | migrado |
| _scripts/tweak-energia.ps1 | 66 | comando | `powercfg.exe -setactive SCHEME_MIN` | aplicar | `tweak:plano-energia-desempenho` | migrado |
| _scripts/tweak-energia.ps1 | 67 | comando | `powercfg.exe -setactive SCHEME_BALANCED` | aplicar | `tweak:plano-energia-desempenho` | migrado |
| _scripts/tweak-energia.ps1 | 71 | comando | `powercfg.exe /getactivescheme` | aplicar | `tweak:plano-energia-desempenho` | migrado |
| _scripts/tweak-energia.ps1 | 75 | comando | `powercfg.exe -setacvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0` | aplicar | `tweak:energia-usb-suspensao-off` | migrado |
| _scripts/tweak-energia.ps1 | 78 | comando | `powercfg.exe -setacvalueindex SCHEME_CURRENT 501a4d13-42af-4429-9fd1-a8218c268e20 ee12f906-d277-404b-b6da-e5fa1a576df5 0` | aplicar | `tweak:energia-pcie-aspm-off` | migrado |
| _scripts/tweak-energia.ps1 | 81 | comando | `powercfg.exe -setacvalueindex SCHEME_CURRENT 0012ee47-9041-4b5d-9b77-535fba8b1442 6738e2c4-e8a5-4a42-b16a-e040e769756e 0` | aplicar | `tweak:energia-disco-sem-desligar` | migrado |
| _scripts/tweak-energia.ps1 | 84 | comando | `powercfg.exe -setactive SCHEME_CURRENT` | aplicar | `tweak:energia-usb-suspensao-off;tweak:energia-pcie-aspm-off;tweak:energia-disco-sem-desligar` | migrado |
| _scripts/tweak-energia.ps1 | 90 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling\PowerThrottlingOff` | aplicar | `tweak:power-throttling-off` | migrado |
| _scripts/tweak-energia.ps1 |  | arquivo | `_scripts/tweak-energia.ps1` | aplicar | `config:tweaks.json` | migrado |
| _scripts/tweak-fso.ps1 | 15 | reg-remove | `HKCU:\System\GameConfigStore\GameDVR_FSEBehavior` | desfazer | `tweak:fso-off` | migrado |
| _scripts/tweak-fso.ps1 | 16 | reg-remove | `HKCU:\System\GameConfigStore\GameDVR_FSEBehaviorMode` | desfazer | `tweak:fso-off` | migrado |
| _scripts/tweak-fso.ps1 | 17 | reg-remove | `HKCU:\System\GameConfigStore\GameDVR_HonorUserFSEBehaviorMode` | desfazer | `tweak:fso-off` | migrado |
| _scripts/tweak-fso.ps1 | 18 | reg-remove | `HKCU:\System\GameConfigStore\GameDVR_DXGIHonorFSEWindowsCompatible` | desfazer | `tweak:fso-off` | migrado |
| _scripts/tweak-fso.ps1 | 20 | comando | `Remove-Item -LiteralPath $m -Force -ErrorAction SilentlyContinue` | desfazer | `nao` | nao-migrado |
| _scripts/tweak-fso.ps1 | 25 | reg | `HKCU:\System\GameConfigStore\GameDVR_FSEBehavior` | aplicar | `tweak:fso-off` | migrado |
| _scripts/tweak-fso.ps1 | 26 | reg | `HKCU:\System\GameConfigStore\GameDVR_FSEBehaviorMode` | aplicar | `tweak:fso-off` | migrado |
| _scripts/tweak-fso.ps1 | 27 | reg | `HKCU:\System\GameConfigStore\GameDVR_HonorUserFSEBehaviorMode` | aplicar | `tweak:fso-off` | migrado |
| _scripts/tweak-fso.ps1 | 28 | reg | `HKCU:\System\GameConfigStore\GameDVR_DXGIHonorFSEWindowsCompatible` | aplicar | `tweak:fso-off` | migrado |
| _scripts/tweak-fso.ps1 | 30 | comando | `Save-Estado fso @([pscustomobject]@{ Aplicado = (Get-Date -Format 'yyyy-MM-dd HH:mm') })` | aplicar | `nao` | nao-migrado |
| _scripts/tweak-fso.ps1 |  | arquivo | `_scripts/tweak-fso.ps1` | aplicar | `config:tweaks.json` | migrado |
| _scripts/tweak-latencia.ps1 | 11 | reg-remove | `HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\HwSchMode` | desfazer | `tweak:hags-ligar` | migrado |
| _scripts/tweak-latencia.ps1 | 12 | reg | `HKCU:\Control Panel\Mouse\MouseSpeed` | desfazer | `tweak:mouse-aceleracao-off` | migrado |
| _scripts/tweak-latencia.ps1 | 13 | reg | `HKCU:\Control Panel\Mouse\MouseThreshold1` | desfazer | `tweak:mouse-aceleracao-off` | migrado |
| _scripts/tweak-latencia.ps1 | 14 | reg | `HKCU:\Control Panel\Mouse\MouseThreshold2` | desfazer | `tweak:mouse-aceleracao-off` | migrado |
| _scripts/tweak-latencia.ps1 | 15 | reg | `HKCU:\Control Panel\Accessibility\StickyKeys\Flags` | desfazer | `tweak:acessibilidade-atalhos-off` | migrado |
| _scripts/tweak-latencia.ps1 | 16 | reg | `HKCU:\Control Panel\Accessibility\Keyboard Response\Flags` | desfazer | `tweak:acessibilidade-atalhos-off` | migrado |
| _scripts/tweak-latencia.ps1 | 17 | reg | `HKCU:\Control Panel\Accessibility\ToggleKeys\Flags` | desfazer | `tweak:acessibilidade-atalhos-off` | migrado |
| _scripts/tweak-latencia.ps1 | 18 | reg | `HKCU:\Control Panel\Accessibility\MouseKeys\Flags` | desfazer | `tweak:acessibilidade-atalhos-off` | migrado |
| _scripts/tweak-latencia.ps1 | 19 | reg | `HKCU:\Control Panel\Desktop\MenuShowDelay` | desfazer | `tweak:menus-instantaneos` | migrado |
| _scripts/tweak-latencia.ps1 | 24 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\HwSchMode` | aplicar | `tweak:hags-ligar` | migrado |
| _scripts/tweak-latencia.ps1 | 25 | reg | `HKCU:\Control Panel\Mouse\MouseSpeed` | aplicar | `tweak:mouse-aceleracao-off` | migrado |
| _scripts/tweak-latencia.ps1 | 26 | reg | `HKCU:\Control Panel\Mouse\MouseThreshold1` | aplicar | `tweak:mouse-aceleracao-off` | migrado |
| _scripts/tweak-latencia.ps1 | 27 | reg | `HKCU:\Control Panel\Mouse\MouseThreshold2` | aplicar | `tweak:mouse-aceleracao-off` | migrado |
| _scripts/tweak-latencia.ps1 | 28 | reg | `HKCU:\Control Panel\Accessibility\StickyKeys\Flags` | aplicar | `tweak:acessibilidade-atalhos-off` | migrado |
| _scripts/tweak-latencia.ps1 | 29 | reg | `HKCU:\Control Panel\Accessibility\Keyboard Response\Flags` | aplicar | `tweak:acessibilidade-atalhos-off` | migrado |
| _scripts/tweak-latencia.ps1 | 30 | reg | `HKCU:\Control Panel\Accessibility\ToggleKeys\Flags` | aplicar | `tweak:acessibilidade-atalhos-off` | migrado |
| _scripts/tweak-latencia.ps1 | 31 | reg | `HKCU:\Control Panel\Accessibility\MouseKeys\Flags` | aplicar | `tweak:acessibilidade-atalhos-off` | migrado |
| _scripts/tweak-latencia.ps1 | 32 | reg | `HKCU:\Control Panel\Desktop\MenuShowDelay` | aplicar | `tweak:menus-instantaneos` | migrado |
| _scripts/tweak-latencia.ps1 |  | arquivo | `_scripts/tweak-latencia.ps1` | aplicar | `config:tweaks.json` | migrado |
| _scripts/tweak-privacidade.ps1 | 11 | reg-remove | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\AllowTelemetry` | desfazer | `tweak:telemetria-minima` | migrado |
| _scripts/tweak-privacidade.ps1 | 12 | reg-remove | `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection\AllowTelemetry` | desfazer | `tweak:telemetria-minima` | migrado |
| _scripts/tweak-privacidade.ps1 | 13 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SilentInstalledAppsEnabled` | desfazer | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 14 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SoftLandingEnabled` | desfazer | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 15 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SystemPaneSuggestionsEnabled` | desfazer | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 16 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\PreInstalledAppsEnabled` | desfazer | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 17 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\OemPreInstalledAppsEnabled` | desfazer | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 18 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-338388Enabled` | desfazer | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 19 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-338389Enabled` | desfazer | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 20 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-353698Enabled` | desfazer | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 21 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-310093Enabled` | desfazer | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 22 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo\Enabled` | desfazer | `tweak:id-publicidade-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 23 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\ShowSyncProviderNotifications` | desfazer | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 24 | servico | `DiagTrack -> Automatic` | desfazer | `tweak:diagtrack-manual` | migrado |
| _scripts/tweak-privacidade.ps1 | 29 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\AllowTelemetry` | aplicar | `tweak:telemetria-minima` | migrado |
| _scripts/tweak-privacidade.ps1 | 30 | reg | `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection\AllowTelemetry` | aplicar | `tweak:telemetria-minima` | migrado |
| _scripts/tweak-privacidade.ps1 | 31 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SilentInstalledAppsEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 32 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SoftLandingEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 33 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SystemPaneSuggestionsEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 34 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\PreInstalledAppsEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 35 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\OemPreInstalledAppsEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 36 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-338388Enabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 37 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-338389Enabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 38 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-353698Enabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 39 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-310093Enabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 40 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo\Enabled` | aplicar | `tweak:id-publicidade-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 41 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\ShowSyncProviderNotifications` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| _scripts/tweak-privacidade.ps1 | 42 | servico | `DiagTrack -> Manual` | aplicar | `tweak:diagtrack-manual` | migrado |
| _scripts/tweak-privacidade.ps1 |  | arquivo | `_scripts/tweak-privacidade.ps1` | aplicar | `config:tweaks.json` | migrado |
| _scripts/tweak-rede.ps1 | 25 | reg-remove | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\NetworkThrottlingIndex` | desfazer | `tweak:rede-sem-throttling` | migrado |
| _scripts/tweak-rede.ps1 | 26 | reg-remove | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization\DODownloadMode` | desfazer | `tweak:delivery-optimization-sem-p2p` | migrado |
| _scripts/tweak-rede.ps1 | 27 | comando | `netsh.exe int tcp set global autotuninglevel=normal` | desfazer | `tweak:rede-tcp-ajustes` | migrado |
| _scripts/tweak-rede.ps1 | 28 | comando | `netsh.exe int tcp set global rss=enabled` | desfazer | `tweak:rede-tcp-ajustes` | migrado |
| _scripts/tweak-rede.ps1 | 29 | comando | `netsh.exe int tcp set global ecncapability=default` | desfazer | `tweak:rede-tcp-ajustes` | migrado |
| _scripts/tweak-rede.ps1 | 38 | comando | `netsh.exe int tcp set global autotuninglevel=normal` | aplicar | `tweak:rede-tcp-ajustes` | migrado |
| _scripts/tweak-rede.ps1 | 39 | comando | `netsh.exe int tcp set global rss=enabled` | aplicar | `tweak:rede-tcp-ajustes` | migrado |
| _scripts/tweak-rede.ps1 | 40 | comando | `netsh.exe int tcp set global ecncapability=default` | aplicar | `tweak:rede-tcp-ajustes` | migrado |
| _scripts/tweak-rede.ps1 | 48 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization\DODownloadMode` | aplicar | `tweak:delivery-optimization-sem-p2p` | migrado |
| _scripts/tweak-rede.ps1 | 53 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\NetworkThrottlingIndex` | aplicar | `tweak:rede-sem-throttling` | migrado |
| _scripts/tweak-rede.ps1 | 60 | comando | `ipconfig.exe /flushdns` | aplicar | `tweak:rede-tcp-ajustes` | migrado |
| _scripts/tweak-rede.ps1 |  | arquivo | `_scripts/tweak-rede.ps1` | aplicar | `config:tweaks.json` | migrado |
| _scripts/tweak-teclado.ps1 | 14 | reg | `HKCU:\Control Panel\Keyboard\KeyboardDelay` | desfazer | `tweak:teclado-repeticao-rapida` | migrado |
| _scripts/tweak-teclado.ps1 | 15 | reg | `HKCU:\Control Panel\Keyboard\KeyboardSpeed` | desfazer | `tweak:teclado-repeticao-rapida` | migrado |
| _scripts/tweak-teclado.ps1 | 20 | reg | `HKCU:\Control Panel\Keyboard\KeyboardDelay` | aplicar | `tweak:teclado-repeticao-rapida` | migrado |
| _scripts/tweak-teclado.ps1 | 21 | reg | `HKCU:\Control Panel\Keyboard\KeyboardSpeed` | aplicar | `tweak:teclado-repeticao-rapida` | migrado |
| _scripts/tweak-teclado.ps1 |  | arquivo | `_scripts/tweak-teclado.ps1` | aplicar | `config:tweaks.json` | migrado |
| 0-SEGURANCA/1 - Criar Ponto de Restauracao.bat |  | arquivo | `0-SEGURANCA/1 - Criar Ponto de Restauracao.bat` | aplicar | `backup:New-AkariRestorePoint` | migrado |
| 0-SEGURANCA/4 - Reparo do Windows (DISM + SFC).bat |  | arquivo | `0-SEGURANCA/4 - Reparo do Windows (DISM + SFC).bat` | aplicar | `script:reparo-integridade` | migrado |
| AMD/CONFIGURACOES ADRENALIN.md |  | arquivo | `AMD/CONFIGURACOES ADRENALIN.md` | aplicar | `gpu:amd.guia` | migrado |
| AMD/Desfazer AMD.bat |  | arquivo | `AMD/Desfazer AMD.bat` | aplicar | `tweak:amd-ulps-off` | migrado |
| AMD/Otimizacao AMD.bat |  | arquivo | `AMD/Otimizacao AMD.bat` | aplicar | `tweak:amd-ulps-off` | migrado |
| Aplicativos/Defender.Remover.13.exe |  | arquivo | `Aplicativos/Defender.Remover.13.exe` | aplicar | `nao` | nao-migrado |
| Aplicativos/geek.exe |  | arquivo | `Aplicativos/geek.exe` | aplicar | `app:GeekUninstaller.GeekUninstaller` | migrado |
| Aplicativos/ISLC v1.0.4.8/ar/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/ar/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/config.json |  | arquivo | `Aplicativos/ISLC v1.0.4.8/config.json` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/cs/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/cs/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/da/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/da/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/de/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/de/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/el/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/el/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/es/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/es/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/fi/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/fi/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/fr/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/fr/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/Intelligent standby list cleaner ISLC.exe |  | arquivo | `Aplicativos/ISLC v1.0.4.8/Intelligent standby list cleaner ISLC.exe` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/Intelligent standby list cleaner ISLC.pdb |  | arquivo | `Aplicativos/ISLC v1.0.4.8/Intelligent standby list cleaner ISLC.pdb` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/ISLC.Core.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/ISLC.Core.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/ISLC.Core.pdb |  | arquivo | `Aplicativos/ISLC v1.0.4.8/ISLC.Core.pdb` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/it/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/it/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/ja/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/ja/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/ko/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/ko/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/LICENSE.txt |  | arquivo | `Aplicativos/ISLC v1.0.4.8/LICENSE.txt` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/nl/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/nl/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/no/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/no/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/pl/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/pl/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/pt/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/pt/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/ReadMe.txt |  | arquivo | `Aplicativos/ISLC v1.0.4.8/ReadMe.txt` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/ru/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/ru/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/sv/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/sv/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/THIRD-PARTY-NOTICES.txt |  | arquivo | `Aplicativos/ISLC v1.0.4.8/THIRD-PARTY-NOTICES.txt` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/tr/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/tr/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/ISLC v1.0.4.8/zh-Hans/Intelligent standby list cleaner ISLC.resources.dll |  | arquivo | `Aplicativos/ISLC v1.0.4.8/zh-Hans/Intelligent standby list cleaner ISLC.resources.dll` | aplicar | `app:Wagnardsoft.ISLC` | migrado |
| Aplicativos/parkcontrolsetup64.exe |  | arquivo | `Aplicativos/parkcontrolsetup64.exe` | aplicar | `app:BitSum.ParkControl` | migrado |
| Aplicativos/QuickCpuSetup.msi |  | arquivo | `Aplicativos/QuickCpuSetup.msi` | aplicar | `app:CoderBag.QuickCPUx64` | migrado |
| Aplicativos/Wintoys Installer.exe |  | arquivo | `Aplicativos/Wintoys Installer.exe` | aplicar | `app:9P8LTPGCBZXD` | migrado |
| CMD Executáveis/01 - Base Desempenho.bat |  | arquivo | `CMD Executáveis/01 - Base Desempenho.bat` | aplicar | `config:tweaks.json` | migrado |
| CMD Executáveis/01_Rede_TCPIP_Netsh.bat | 12 | comando | `netsh int tcp show global` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/01_Rede_TCPIP_Netsh.bat | 15 | comando | `netsh int tcp set global autotuninglevel=normal` | aplicar | `tweak:rede-tcp-ajustes` | migrado |
| CMD Executáveis/01_Rede_TCPIP_Netsh.bat | 17 | comando | `netsh int tcp set global rss=enabled` | aplicar | `tweak:rede-tcp-ajustes` | migrado |
| CMD Executáveis/01_Rede_TCPIP_Netsh.bat | 19 | comando | `netsh int tcp set global rsc=disabled` | aplicar | `tweak:rede-tcp-ajustes` | migrado |
| CMD Executáveis/01_Rede_TCPIP_Netsh.bat | 21 | comando | `netsh int tcp set heuristics disabled` | aplicar | `tweak:rede-tcp-ajustes` | migrado |
| CMD Executáveis/01_Rede_TCPIP_Netsh.bat | 23 | comando | `netsh int tcp set global timestamps=disabled` | aplicar | `tweak:rede-tcp-ajustes` | migrado |
| CMD Executáveis/01_Rede_TCPIP_Netsh.bat | 25 | comando | `netsh int ip set global icmpredirects=disabled` | aplicar | `tweak:rede-tcp-ajustes` | migrado |
| CMD Executáveis/01_Rede_TCPIP_Netsh.bat | 26 | comando | `ipconfig /flushdns >nul` | aplicar | `tweak:rede-tcp-ajustes` | migrado |
| CMD Executáveis/01_Rede_TCPIP_Netsh.bat | 29 | comando | `netsh int tcp show global` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/01_Rede_TCPIP_Netsh.bat |  | arquivo | `CMD Executáveis/01_Rede_TCPIP_Netsh.bat` | aplicar | `tweak:rede-tcp-ajustes` | migrado |
| CMD Executáveis/02 - Latencia e Input.bat |  | arquivo | `CMD Executáveis/02 - Latencia e Input.bat` | aplicar | `config:tweaks.json` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 16 | tabela | `$Ajustes:*EEE` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 17 | tabela | `$Ajustes:EEELinkAdvertisement` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 18 | tabela | `$Ajustes:AdvancedEEE` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 19 | tabela | `$Ajustes:EnableGreenEthernet` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 20 | tabela | `$Ajustes:GigaLite` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 21 | tabela | `$Ajustes:PowerSavingMode` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 22 | tabela | `$Ajustes:EnablePowerManagement` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 23 | tabela | `$Ajustes:ReduceSpeedOnPowerDown` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 24 | tabela | `$Ajustes:ULPMode` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 25 | tabela | `$Ajustes:*SelectiveSuspend` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 26 | tabela | `$Ajustes:*DeviceSleepOnDisconnect` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 27 | tabela | `$Ajustes:*FlowControl` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 28 | tabela | `$Ajustes:*InterruptModeration` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 29 | tabela | `$Ajustes:*LsoV2IPv4` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 30 | tabela | `$Ajustes:*LsoV2IPv6` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 31 | tabela | `$Ajustes:*RSS` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 32 | tabela | `$Ajustes:*PacketCoalescing` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 33 | tabela | `$Ajustes:*PMARPOffload` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 34 | tabela | `$Ajustes:*PMNSOffload` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 35 | tabela | `$Ajustes:*WakeOnMagicPacket` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 36 | tabela | `$Ajustes:*WakeOnPattern` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 37 | tabela | `$Ajustes:S5WakeOnLan` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 38 | tabela | `$Ajustes:WakeOnLink` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 39 | tabela | `$Ajustes:EnablePME` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 10 | comando | `Start-Process powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Verb RunAs` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 49 | comando | `Export-Csv C:\MegaPack_Backup\rede_adaptador_$stamp.csv -NoTypeInformation -Encoding UTF8` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 58 | comando | `Set-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $k -RegistryValue $Ajustes[$k][0] -NoRestart -ErrorAction Stop` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 62 | comando | `Disable-NetAdapterPowerManagement -Name $a.Name -NoRestart -ErrorAction SilentlyContinue` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 64 | comando | `Restart-NetAdapter -Name $a.Name -ErrorAction SilentlyContinue` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 | 68 | comando | `Read-Host ENTER para sair` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1 |  | arquivo | `CMD Executáveis/02_Adaptador_Rede_Ajustes_Latencia.ps1` | aplicar | `tweak:adaptador-rede-latencia` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 9 | comando | `del /s /f /q "%TEMP%\*" >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 10 | comando | `for /d %%D in ("%TEMP%\*") do rd /s /q "%%D" >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 11 | comando | `del /s /f /q "%SystemRoot%\Temp\*" >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 12 | comando | `for /d %%D in ("%SystemRoot%\Temp\*") do rd /s /q "%%D" >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 15 | comando | `net stop wuauserv /y >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 16 | comando | `net stop bits /y >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 17 | comando | `rd /s /q "%SystemRoot%\SoftwareDistribution\Download" >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 18 | comando | `md "%SystemRoot%\SoftwareDistribution\Download" >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 19 | comando | `net start bits >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 20 | comando | `net start wuauserv >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 23 | comando | `powershell -NoProfile -Command "Delete-DeliveryOptimizationCache -Force -ErrorAction SilentlyContinue" >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 26 | comando | `rd /s /q "%ProgramData%\Microsoft\Windows\WER\ReportArchive" >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 27 | comando | `rd /s /q "%ProgramData%\Microsoft\Windows\WER\ReportQueue" >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 28 | comando | `rd /s /q "%LOCALAPPDATA%\CrashDumps" >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 29 | comando | `del /f /q "%SystemRoot%\Minidump\*.dmp" >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 30 | comando | `del /f /q "%SystemRoot%\MEMORY.DMP" >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 33 | comando | `ipconfig /flushdns >nul` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 36 | comando | `powershell -NoProfile -Command "Clear-RecycleBin -Force -ErrorAction SilentlyContinue" >nul 2>&1` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Active Setup Temp Folders" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Delivery Optimization Files" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Device Driver Packages" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Downloaded Program Files" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Internet Cache Files" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Old ChkDsk Files" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Setup Log Files" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\System error memory dump files" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\System error minidump files" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Temporary Files" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Temporary Setup Files" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Thumbnail Cache" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Update Cleanup" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Windows Error Reporting Files" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 40 | comando | `reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Windows Upgrade Log Files" /v StateFlags0777 /t REG_DWORD /d 2 /f >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 58 | comando | `start /wait cleanmgr /sagerun:777` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 65 | comando | `choice /c SN /m "Limpar shader cache agora"` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 66 | comando | `if errorlevel 2 goto noshader` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 67 | comando | `rd /s /q "%LOCALAPPDATA%\D3DSCache" >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 68 | comando | `rd /s /q "%LOCALAPPDATA%\NVIDIA\DXCache" >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 69 | comando | `rd /s /q "%LOCALAPPDATA%\NVIDIA\GLCache" >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 70 | comando | `rd /s /q "%ProgramData%\NVIDIA Corporation\NV_Cache" >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 71 | comando | `rd /s /q "%LOCALAPPDATA%\AMD\DxCache" >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 72 | comando | `rd /s /q "%LOCALAPPDATA%\AMD\DxcCache" >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 73 | comando | `rd /s /q "%LOCALAPPDATA%\AMD\VkCache" >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 74 | comando | `rd /s /q "%LOCALAPPDATA%\AMD\GLCache" >nul 2>&1` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 82 | comando | `choice /c NSR /m "N = pular, S = limpeza segura, R = segura + ResetBase"` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 83 | comando | `if errorlevel 3 (Dism.exe /Online /Cleanup-Image /StartComponentCleanup /ResetBase & goto fim)` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat | 84 | comando | `if errorlevel 2 (Dism.exe /Online /Cleanup-Image /StartComponentCleanup & goto fim)` | aplicar | `script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs` | migrado |
| CMD Executáveis/03_Limpeza_Profunda.bat |  | arquivo | `CMD Executáveis/03_Limpeza_Profunda.bat` | aplicar | `script:limpeza-profunda` | migrado |
| CMD Executáveis/03_Nagle_OFF_Jogos_TCP.ps1 | 11 | comando | `Start-Process powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Verb RunAs` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/03_Nagle_OFF_Jogos_TCP.ps1 | 18 | comando | `New-ItemProperty -Path $_.PSPath -Name TcpAckFrequency -PropertyType DWord -Value 1 -Force` | aplicar | `tweak:nagle-off` | migrado |
| CMD Executáveis/03_Nagle_OFF_Jogos_TCP.ps1 | 19 | comando | `New-ItemProperty -Path $_.PSPath -Name TCPNoDelay -PropertyType DWord -Value 1 -Force` | aplicar | `tweak:nagle-off` | migrado |
| CMD Executáveis/03_Nagle_OFF_Jogos_TCP.ps1 | 20 | comando | `New-ItemProperty -Path $_.PSPath -Name TcpDelAckTicks -PropertyType DWord -Value 0 -Force` | aplicar | `tweak:nagle-off` | migrado |
| CMD Executáveis/03_Nagle_OFF_Jogos_TCP.ps1 | 25 | comando | `Read-Host ENTER para sair` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/03_Nagle_OFF_Jogos_TCP.ps1 |  | arquivo | `CMD Executáveis/03_Nagle_OFF_Jogos_TCP.ps1` | aplicar | `tweak:nagle-off` | migrado |
| CMD Executáveis/04 - Rede.bat |  | arquivo | `CMD Executáveis/04 - Rede.bat` | aplicar | `config:tweaks.json` | migrado |
| CMD Executáveis/04_DNS_Escolher.ps1 | 13 | tabela | `$opts:1` | aplicar | `tweak:dns-servidor` | migrado |
| CMD Executáveis/04_DNS_Escolher.ps1 | 14 | tabela | `$opts:2` | aplicar | `tweak:dns-servidor` | migrado |
| CMD Executáveis/04_DNS_Escolher.ps1 | 15 | tabela | `$opts:3` | aplicar | `tweak:dns-servidor` | migrado |
| CMD Executáveis/04_DNS_Escolher.ps1 | 9 | comando | `Start-Process powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Verb RunAs` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/04_DNS_Escolher.ps1 | 19 | comando | `Read-Host Opção` | aplicar | `tweak:dns-servidor` | migrado |
| CMD Executáveis/04_DNS_Escolher.ps1 | 23 | comando | `Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses` | aplicar | `tweak:dns-servidor` | migrado |
| CMD Executáveis/04_DNS_Escolher.ps1 | 25 | comando | `Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses ($opts[$c][1] + $opts[$c][2])` | aplicar | `tweak:dns-servidor` | migrado |
| CMD Executáveis/04_DNS_Escolher.ps1 | 29 | comando | `ipconfig /flushdns` | aplicar | `tweak:dns-servidor` | migrado |
| CMD Executáveis/04_DNS_Escolher.ps1 | 31 | comando | `Read-Host ENTER para sair` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/04_DNS_Escolher.ps1 |  | arquivo | `CMD Executáveis/04_DNS_Escolher.ps1` | aplicar | `tweak:dns-servidor` | migrado |
| CMD Executáveis/05 - Privacidade e Telemetria.bat |  | arquivo | `CMD Executáveis/05 - Privacidade e Telemetria.bat` | aplicar | `config:tweaks.json` | migrado |
| CMD Executáveis/05_Hibernacao_e_Inicializacao_Rapida_OFF.bat | 9 | comando | `powercfg -h off` | aplicar | `tweak:hibernacao-off` | migrado |
| CMD Executáveis/05_Hibernacao_e_Inicializacao_Rapida_OFF.bat | 10 | comando | `reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power" /v HiberbootEnabled /t REG_DWORD /d 0 /f` | aplicar | `tweak:hibernacao-off` | migrado |
| CMD Executáveis/05_Hibernacao_e_Inicializacao_Rapida_OFF.bat |  | arquivo | `CMD Executáveis/05_Hibernacao_e_Inicializacao_Rapida_OFF.bat` | aplicar | `tweak:hibernacao-off` | migrado |
| CMD Executáveis/06 - Servicos.bat |  | arquivo | `CMD Executáveis/06 - Servicos.bat` | aplicar | `tweak:servicos-perfil-seguro` | migrado |
| CMD Executáveis/07 - Teclado.bat |  | arquivo | `CMD Executáveis/07 - Teclado.bat` | aplicar | `config:tweaks.json` | migrado |
| CMD Executáveis/07_USB_HID_Economia_Energia_OFF.ps1 | 12 | comando | `Start-Process powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Verb RunAs` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/07_USB_HID_Economia_Energia_OFF.ps1 | 21 | comando | `Set-CimInstance -InputObject $_ -Property @{ Enable = $false } -ErrorAction SilentlyContinue` | aplicar | `tweak:usb-hid-energia-off` | migrado |
| CMD Executáveis/07_USB_HID_Economia_Energia_OFF.ps1 | 32 | comando | `Set-ItemProperty $_.PSPath -Name $v -Value 0 -ErrorAction SilentlyContinue` | aplicar | `tweak:usb-hid-energia-off` | migrado |
| CMD Executáveis/07_USB_HID_Economia_Energia_OFF.ps1 | 38 | comando | `Read-Host ENTER para sair` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/07_USB_HID_Economia_Energia_OFF.ps1 |  | arquivo | `CMD Executáveis/07_USB_HID_Economia_Energia_OFF.ps1` | aplicar | `tweak:usb-hid-energia-off` | migrado |
| CMD Executáveis/08 - Efeitos Visuais.bat |  | arquivo | `CMD Executáveis/08 - Efeitos Visuais.bat` | aplicar | `config:tweaks.json` | migrado |
| CMD Executáveis/09 - Limpeza Segura.bat |  | arquivo | `CMD Executáveis/09 - Limpeza Segura.bat` | aplicar | `tweak:limpeza-temporarios` | migrado |
| CMD Executáveis/09_Dispositivos_Fantasmas_Remover.ps1 | 11 | comando | `Start-Process powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Verb RunAs` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/09_Dispositivos_Fantasmas_Remover.ps1 | 16 | comando | `Read-Host` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/09_Dispositivos_Fantasmas_Remover.ps1 | 18 | comando | `Read-Host Remover os $($ghosts.Count) dispositivos acima? (s/N)` | aplicar | `script:dispositivos-fantasmas` | migrado |
| CMD Executáveis/09_Dispositivos_Fantasmas_Remover.ps1 | 21 | comando | `pnputil /remove-device $($g.InstanceId)` | aplicar | `script:dispositivos-fantasmas` | migrado |
| CMD Executáveis/09_Dispositivos_Fantasmas_Remover.ps1 | 25 | comando | `Read-Host ENTER para sair` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/09_Dispositivos_Fantasmas_Remover.ps1 |  | arquivo | `CMD Executáveis/09_Dispositivos_Fantasmas_Remover.ps1` | aplicar | `script:dispositivos-fantasmas` | migrado |
| CMD Executáveis/10 - Politicas (gpedit).bat |  | arquivo | `CMD Executáveis/10 - Politicas (gpedit).bat` | aplicar | `tweak:delivery-optimization-sem-p2p;tweak:windows-update-sem-reinicio;tweak:autoplay-off;tweak:telemetria-minima;tweak:experiencias-consumidor-off;tweak:ntfs-8dot3-off` | migrado |
| CMD Executáveis/AVANCADO - Desativar FSO.bat |  | arquivo | `CMD Executáveis/AVANCADO - Desativar FSO.bat` | aplicar | `tweak:fso-off` | migrado |
| CMD Executáveis/AVANCADO - Desativar Nagle.bat |  | arquivo | `CMD Executáveis/AVANCADO - Desativar Nagle.bat` | aplicar | `tweak:nagle-off` | migrado |
| CMD Executáveis/AVANCADO - MSI Mode.bat |  | arquivo | `CMD Executáveis/AVANCADO - MSI Mode.bat` | aplicar | `tweak:msi-mode` | migrado |
| CMD Executáveis/AVANCADO - Rede sem Throttling.bat |  | arquivo | `CMD Executáveis/AVANCADO - Rede sem Throttling.bat` | aplicar | `tweak:rede-sem-throttling` | migrado |
| CMD Executáveis/AVANCADO - Remover Apps (agressivo).bat |  | arquivo | `CMD Executáveis/AVANCADO - Remover Apps (agressivo).bat` | aplicar | `tweak:apps-remover-agressivo` | migrado |
| CMD Executáveis/AVANCADO - Remover Apps (seguro).bat |  | arquivo | `CMD Executáveis/AVANCADO - Remover Apps (seguro).bat` | aplicar | `tweak:apps-remover-seguro` | migrado |
| CMD Executáveis/AVANCADO - Servicos (agressivo).bat |  | arquivo | `CMD Executáveis/AVANCADO - Servicos (agressivo).bat` | aplicar | `tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off` | migrado |
| CMD Executáveis/ChrisTitus.bat | 8 | comando | `powershell -Command "Start-Process '%~f0' -Verb RunAs"` | aplicar | `nao` | nao-migrado |
| CMD Executáveis/ChrisTitus.bat | 18 | comando | `powershell -NoProfile -ExecutionPolicy Bypass -Command "irm 'https://christitus.com/win' \| iex"` | aplicar | `ui:Apps > Ferramentas externas (WinUtil)` | migrado |
| CMD Executáveis/ChrisTitus.bat |  | arquivo | `CMD Executáveis/ChrisTitus.bat` | aplicar | `ui:Apps > Ferramentas externas (WinUtil)` | migrado |
| CMD Executáveis/DESFAZER/01 - Desfazer Base.bat |  | arquivo | `CMD Executáveis/DESFAZER/01 - Desfazer Base.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/02 - Desfazer Latencia.bat |  | arquivo | `CMD Executáveis/DESFAZER/02 - Desfazer Latencia.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/03 - Desfazer Energia.bat |  | arquivo | `CMD Executáveis/DESFAZER/03 - Desfazer Energia.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/04 - Desfazer Rede.bat |  | arquivo | `CMD Executáveis/DESFAZER/04 - Desfazer Rede.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/05 - Desfazer Privacidade.bat |  | arquivo | `CMD Executáveis/DESFAZER/05 - Desfazer Privacidade.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/06 - Desfazer Servicos.bat |  | arquivo | `CMD Executáveis/DESFAZER/06 - Desfazer Servicos.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/07 - Desfazer Teclado.bat |  | arquivo | `CMD Executáveis/DESFAZER/07 - Desfazer Teclado.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/08 - Desfazer Efeitos Visuais.bat |  | arquivo | `CMD Executáveis/DESFAZER/08 - Desfazer Efeitos Visuais.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/10 - Desfazer Politicas.bat |  | arquivo | `CMD Executáveis/DESFAZER/10 - Desfazer Politicas.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/AVANCADO - Desfazer Core Unparking.bat |  | arquivo | `CMD Executáveis/DESFAZER/AVANCADO - Desfazer Core Unparking.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/AVANCADO - Desfazer FSO.bat |  | arquivo | `CMD Executáveis/DESFAZER/AVANCADO - Desfazer FSO.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/AVANCADO - Desfazer MSI Mode.bat |  | arquivo | `CMD Executáveis/DESFAZER/AVANCADO - Desfazer MSI Mode.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/AVANCADO - Desfazer Nagle.bat |  | arquivo | `CMD Executáveis/DESFAZER/AVANCADO - Desfazer Nagle.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/AVANCADO - Restaurar Apps.bat |  | arquivo | `CMD Executáveis/DESFAZER/AVANCADO - Restaurar Apps.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/DESFAZER/DESFAZER TUDO.bat |  | arquivo | `CMD Executáveis/DESFAZER/DESFAZER TUDO.bat` | aplicar | `ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 be337238-0d82-4146-a960-4f3749d470c7 -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c1df-4637-891a-dec35c318583 -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 ea062031-0e34-4ff1-9b6d-eb1059334028 -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 5d76a2ca-e8c0-402f-a133-2158492d58ad -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 36687f9e-e3a5-4dbf-b1dc-15eb381c6863 -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 06cadf0e-64ed-448a-8927-ce7bf90eb35d -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 12a0ab44-fe28-4fa9-b3bd-4b64f44960a6 -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 4d2b0152-7d5c-498b-88e2-34345392a2c5 -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 7f2f5cfa-f10c-4823-b5e1-e93ae85f46b5 -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 93b8b6dc-0698-4d1c-9ee4-0644e900c85d -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 bae08b81-2d5e-4688-ad6a-13243356654b -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 619b7505-003b-4e82-b7a6-4dd29c300971 -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 8 | comando | `powercfg -attributes 54533251-82be-4824-96c1-47b60b740d00 8baa4a8a-14c6-4451-8e8b-14bdbd197537 -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 25 | comando | `powercfg -attributes 0012ee47-9041-4b5d-9b77-535fba8b1442 0b2d69d7-a2a1-449c-9680-f91c70521c60 -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 27 | comando | `powercfg -attributes 2a737441-1930-4402-8d77-b2bebba308a3 d4e98f31-5ffe-4ce1-be31-1b38b384c009 -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 28 | comando | `powercfg -attributes 2a737441-1930-4402-8d77-b2bebba308a3 0853a681-27c8-4100-a2fd-82013e970683 -ATTRIB_HIDE 2>nul` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat | 31 | comando | `control powercfg.cpl` | aplicar | `atalho:planos-energia` | migrado |
| CMD Executáveis/Energia Opcoes Ocultas.bat |  | arquivo | `CMD Executáveis/Energia Opcoes Ocultas.bat` | aplicar | `tweak:energia-opcoes-ocultas` | migrado |
| CMD Executáveis/EXM Free Tweaking Utility V9.1.cmd |  | arquivo | `CMD Executáveis/EXM Free Tweaking Utility V9.1.cmd` | aplicar | `app:exm-free-tweaking-utility` | migrado |
| CMD Executáveis/MANUTENCAO - Limpar Cache de Shader.bat |  | arquivo | `CMD Executáveis/MANUTENCAO - Limpar Cache de Shader.bat` | aplicar | `script:cache-shader` | migrado |
| CMD Executáveis/MANUTENCAO - Limpeza + WinSxS.bat |  | arquivo | `CMD Executáveis/MANUTENCAO - Limpeza + WinSxS.bat` | aplicar | `script:limpeza-winsxs` | migrado |
| CMD Executáveis/MANUTENCAO - OneDrive - Desinstalar.bat |  | arquivo | `CMD Executáveis/MANUTENCAO - OneDrive - Desinstalar.bat` | aplicar | `script:onedrive-desinstalar` | migrado |
| CMD Executáveis/MANUTENCAO - OneDrive - Tirar da Inicializacao.bat |  | arquivo | `CMD Executáveis/MANUTENCAO - OneDrive - Tirar da Inicializacao.bat` | aplicar | `script:onedrive-inicializacao-off` | migrado |
| CMD Executáveis/MANUTENCAO - Reparar Windows Update.bat |  | arquivo | `CMD Executáveis/MANUTENCAO - Reparar Windows Update.bat` | aplicar | `script:reparar-windows-update` | migrado |
| GPEDIT/01_MMCSS_Prioridade_Jogos.reg | 17 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\SystemResponsiveness` | aplicar | `tweak:mmcss-responsividade` | migrado |
| GPEDIT/01_MMCSS_Prioridade_Jogos.reg | 18 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\NetworkThrottlingIndex` | aplicar | `tweak:rede-sem-throttling` | migrado |
| GPEDIT/01_MMCSS_Prioridade_Jogos.reg | 21 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Affinity` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| GPEDIT/01_MMCSS_Prioridade_Jogos.reg | 22 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Background Only` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| GPEDIT/01_MMCSS_Prioridade_Jogos.reg | 23 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Clock Rate` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| GPEDIT/01_MMCSS_Prioridade_Jogos.reg | 24 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\GPU Priority` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| GPEDIT/01_MMCSS_Prioridade_Jogos.reg | 25 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Priority` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| GPEDIT/01_MMCSS_Prioridade_Jogos.reg | 26 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\Scheduling Category` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| GPEDIT/01_MMCSS_Prioridade_Jogos.reg | 27 | reg | `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games\SFIO Priority` | aplicar | `tweak:mmcss-perfil-jogos` | migrado |
| GPEDIT/01_MMCSS_Prioridade_Jogos.reg |  | arquivo | `GPEDIT/01_MMCSS_Prioridade_Jogos.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/01_Mouse_Aceleracao_OFF.reg | 14 | reg | `HKCU:\Control Panel\Mouse\MouseSpeed` | aplicar | `tweak:mouse-aceleracao-off` | migrado |
| GPEDIT/01_Mouse_Aceleracao_OFF.reg | 15 | reg | `HKCU:\Control Panel\Mouse\MouseThreshold1` | aplicar | `tweak:mouse-aceleracao-off` | migrado |
| GPEDIT/01_Mouse_Aceleracao_OFF.reg | 16 | reg | `HKCU:\Control Panel\Mouse\MouseThreshold2` | aplicar | `tweak:mouse-aceleracao-off` | migrado |
| GPEDIT/01_Mouse_Aceleracao_OFF.reg | 17 | reg | `HKCU:\Control Panel\Mouse\MouseSensitivity` | aplicar | `tweak:mouse-aceleracao-off` | migrado |
| GPEDIT/01_Mouse_Aceleracao_OFF.reg | 20 | reg | `HKU:\.DEFAULT\Control Panel\Mouse\MouseSpeed` | aplicar | `nao` | nao-migrado |
| GPEDIT/01_Mouse_Aceleracao_OFF.reg | 21 | reg | `HKU:\.DEFAULT\Control Panel\Mouse\MouseThreshold1` | aplicar | `nao` | nao-migrado |
| GPEDIT/01_Mouse_Aceleracao_OFF.reg | 22 | reg | `HKU:\.DEFAULT\Control Panel\Mouse\MouseThreshold2` | aplicar | `nao` | nao-migrado |
| GPEDIT/01_Mouse_Aceleracao_OFF.reg |  | arquivo | `GPEDIT/01_Mouse_Aceleracao_OFF.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg | 14 | reg | `HKCU:\System\GameConfigStore\GameDVR_Enabled` | aplicar | `tweak:gamedvr-off` | migrado |
| GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg | 17 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR\AppCaptureEnabled` | aplicar | `tweak:gamedvr-off` | migrado |
| GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg | 18 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR\AudioCaptureEnabled` | aplicar | `tweak:gamedvr-off` | migrado |
| GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg | 19 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR\HistoricalCaptureEnabled` | aplicar | `tweak:gamedvr-off` | migrado |
| GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg | 20 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR\CursorCaptureEnabled` | aplicar | `tweak:gamedvr-off` | migrado |
| GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg | 23 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR\AllowGameDVR` | aplicar | `tweak:gamedvr-off` | migrado |
| GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg | 26 | reg | `HKCU:\Software\Microsoft\GameBar\ShowStartupPanel` | aplicar | `tweak:gamedvr-off` | migrado |
| GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg | 27 | reg | `HKCU:\Software\Microsoft\GameBar\UseNexusForGameBarEnabled` | aplicar | `tweak:gamedvr-off` | migrado |
| GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg | 30 | reg | `HKCU:\Software\Microsoft\GameBar\AutoGameModeEnabled` | aplicar | `tweak:modo-de-jogo-on` | migrado |
| GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg | 31 | reg | `HKCU:\Software\Microsoft\GameBar\AllowAutoGameMode` | aplicar | `tweak:modo-de-jogo-on` | migrado |
| GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg |  | arquivo | `GPEDIT/02_GameDVR_Captura_OFF_ModoJogo_ON.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/03_FSO_Fullscreen_Optimizations_OFF_TESTE.reg | 17 | reg | `HKCU:\System\GameConfigStore\GameDVR_FSEBehaviorMode` | aplicar | `tweak:fso-off` | migrado |
| GPEDIT/03_FSO_Fullscreen_Optimizations_OFF_TESTE.reg | 18 | reg | `HKCU:\System\GameConfigStore\GameDVR_FSEBehavior` | aplicar | `tweak:fso-off` | migrado |
| GPEDIT/03_FSO_Fullscreen_Optimizations_OFF_TESTE.reg | 19 | reg | `HKCU:\System\GameConfigStore\GameDVR_HonorUserFSEBehaviorMode` | aplicar | `tweak:fso-off` | migrado |
| GPEDIT/03_FSO_Fullscreen_Optimizations_OFF_TESTE.reg | 20 | reg | `HKCU:\System\GameConfigStore\GameDVR_DXGIHonorFSEWindowsCompatible` | aplicar | `tweak:fso-off` | migrado |
| GPEDIT/03_FSO_Fullscreen_Optimizations_OFF_TESTE.reg | 21 | reg | `HKCU:\System\GameConfigStore\GameDVR_EFSEFeatureFlags` | aplicar | `tweak:fso-off` | migrado |
| GPEDIT/03_FSO_Fullscreen_Optimizations_OFF_TESTE.reg |  | arquivo | `GPEDIT/03_FSO_Fullscreen_Optimizations_OFF_TESTE.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/04_Acessibilidade_Atalhos_OFF.reg | 12 | reg | `HKCU:\Control Panel\Accessibility\StickyKeys\Flags` | aplicar | `tweak:acessibilidade-atalhos-off` | migrado |
| GPEDIT/04_Acessibilidade_Atalhos_OFF.reg | 15 | reg | `HKCU:\Control Panel\Accessibility\ToggleKeys\Flags` | aplicar | `tweak:acessibilidade-atalhos-off` | migrado |
| GPEDIT/04_Acessibilidade_Atalhos_OFF.reg | 18 | reg | `HKCU:\Control Panel\Accessibility\Keyboard Response\Flags` | aplicar | `tweak:acessibilidade-atalhos-off` | migrado |
| GPEDIT/04_Acessibilidade_Atalhos_OFF.reg |  | arquivo | `GPEDIT/04_Acessibilidade_Atalhos_OFF.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 15 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\ContentDeliveryAllowed` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 16 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\OemPreInstalledAppsEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 17 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\PreInstalledAppsEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 18 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\PreInstalledAppsEverEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 19 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SilentInstalledAppsEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 20 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SoftLandingEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 21 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SystemPaneSuggestionsEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 22 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\RotatingLockScreenOverlayEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 23 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-310093Enabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 24 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-338387Enabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 25 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-338388Enabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 26 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-338389Enabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 27 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-338393Enabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 28 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-353694Enabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 29 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-353696Enabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 30 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager\SubscribedContent-353698Enabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 33 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo\Enabled` | aplicar | `tweak:id-publicidade-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 36 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy\TailoredExperiencesWithDiagnosticDataEnabled` | aplicar | `tweak:id-publicidade-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 39 | reg | `HKCU:\Software\Microsoft\Siuf\Rules\NumberOfSIUFInPeriod` | aplicar | `tweak:feedback-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 42 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Search\BingSearchEnabled` | aplicar | `tweak:busca-web-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 43 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Search\CortanaConsent` | aplicar | `tweak:busca-web-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 46 | reg | `HKCU:\Software\Policies\Microsoft\Windows\Explorer\DisableSearchBoxSuggestions` | aplicar | `tweak:busca-web-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 49 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\Start_TrackProgs` | aplicar | `tweak:historico-atividades-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 50 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\ShowSyncProviderNotifications` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 53 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement\ScoobeSystemSettingEnabled` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 56 | reg | `HKCU:\Software\Microsoft\InputPersonalization\RestrictImplicitInkCollection` | aplicar | `tweak:coleta-digitacao-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 57 | reg | `HKCU:\Software\Microsoft\InputPersonalization\RestrictImplicitTextCollection` | aplicar | `tweak:coleta-digitacao-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 60 | reg | `HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore\HarvestContacts` | aplicar | `tweak:coleta-digitacao-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 63 | reg | `HKCU:\Software\Microsoft\Personalization\Settings\AcceptedPrivacyPolicy` | aplicar | `tweak:coleta-digitacao-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 66 | reg | `HKCU:\Software\Policies\Microsoft\Windows\CloudContent\DisableTailoredExperiencesWithDiagnosticData` | aplicar | `tweak:id-publicidade-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 67 | reg | `HKCU:\Software\Policies\Microsoft\Windows\CloudContent\DisableWindowsSpotlightFeatures` | aplicar | `tweak:sugestoes-anuncios-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg | 70 | reg | `HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot\TurnOffWindowsCopilot` | aplicar | `tweak:copilot-off` | migrado |
| GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg |  | arquivo | `GPEDIT/04_Privacidade_Sugestoes_Anuncios_OFF.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/05_FilterKeys_Repeticao_Ultra_Rapida.reg | 21 | reg | `HKCU:\Control Panel\Accessibility\Keyboard Response\AutoRepeatDelay` | aplicar | `tweak:filterkeys-repeticao-rapida` | migrado |
| GPEDIT/05_FilterKeys_Repeticao_Ultra_Rapida.reg | 22 | reg | `HKCU:\Control Panel\Accessibility\Keyboard Response\AutoRepeatRate` | aplicar | `tweak:filterkeys-repeticao-rapida` | migrado |
| GPEDIT/05_FilterKeys_Repeticao_Ultra_Rapida.reg | 23 | reg | `HKCU:\Control Panel\Accessibility\Keyboard Response\BounceTime` | aplicar | `tweak:filterkeys-repeticao-rapida` | migrado |
| GPEDIT/05_FilterKeys_Repeticao_Ultra_Rapida.reg | 24 | reg | `HKCU:\Control Panel\Accessibility\Keyboard Response\DelayBeforeAcceptance` | aplicar | `tweak:filterkeys-repeticao-rapida` | migrado |
| GPEDIT/05_FilterKeys_Repeticao_Ultra_Rapida.reg | 25 | reg | `HKCU:\Control Panel\Accessibility\Keyboard Response\Flags` | aplicar | `tweak:filterkeys-repeticao-rapida` | migrado |
| GPEDIT/05_FilterKeys_Repeticao_Ultra_Rapida.reg |  | arquivo | `GPEDIT/05_FilterKeys_Repeticao_Ultra_Rapida.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/05_Interface_Responsividade.reg | 13 | reg | `HKCU:\Control Panel\Desktop\MenuShowDelay` | aplicar | `tweak:menus-instantaneos` | migrado |
| GPEDIT/05_Interface_Responsividade.reg | 16 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize\StartupDelayInMSec` | aplicar | `tweak:inicializacao-sem-atraso` | migrado |
| GPEDIT/05_Interface_Responsividade.reg | 19 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize\EnableTransparency` | aplicar | `tweak:transparencia-off` | migrado |
| GPEDIT/05_Interface_Responsividade.reg | 22 | reg | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarAnimations` | aplicar | `tweak:animacoes-off` | migrado |
| GPEDIT/05_Interface_Responsividade.reg |  | arquivo | `GPEDIT/05_Interface_Responsividade.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/06_DataQueueSize_Mouse_Teclado_TESTE.reg | 16 | reg | `HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters\MouseDataQueueSize` | aplicar | `tweak:mouse-teclado-fila-dados` | migrado |
| GPEDIT/06_DataQueueSize_Mouse_Teclado_TESTE.reg | 19 | reg | `HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters\KeyboardDataQueueSize` | aplicar | `tweak:mouse-teclado-fila-dados` | migrado |
| GPEDIT/06_DataQueueSize_Mouse_Teclado_TESTE.reg |  | arquivo | `GPEDIT/06_DataQueueSize_Mouse_Teclado_TESTE.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/06_PowerThrottling_OFF.reg | 15 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling\PowerThrottlingOff` | aplicar | `tweak:power-throttling-off` | migrado |
| GPEDIT/06_PowerThrottling_OFF.reg | 18 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\LargeSystemCache` | aplicar | `script:corrigir-packs-antigos` | migrado |
| GPEDIT/06_PowerThrottling_OFF.reg |  | arquivo | `GPEDIT/06_PowerThrottling_OFF.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/06c_DisablePagingExecutive_SO_16GB_ou_mais.reg | 12 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\DisablePagingExecutive` | aplicar | `tweak:kernel-na-ram` | migrado |
| GPEDIT/06c_DisablePagingExecutive_SO_16GB_ou_mais.reg |  | arquivo | `GPEDIT/06c_DisablePagingExecutive_SO_16GB_ou_mais.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/10_HAGS_Ligar.reg | 15 | reg | `HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\HwSchMode` | aplicar | `tweak:hags-ligar` | migrado |
| GPEDIT/10_HAGS_Ligar.reg |  | arquivo | `GPEDIT/10_HAGS_Ligar.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/Equivalentes-Home.reg | 19 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization\DODownloadMode` | aplicar | `tweak:delivery-optimization-sem-p2p` | migrado |
| GPEDIT/Equivalentes-Home.reg | 25 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU\NoAutoRebootWithLoggedOnUsers` | aplicar | `tweak:windows-update-sem-reinicio` | migrado |
| GPEDIT/Equivalentes-Home.reg | 30 | reg | `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer\NoDriveTypeAutoRun` | aplicar | `tweak:autoplay-off` | migrado |
| GPEDIT/Equivalentes-Home.reg | 35 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\AllowTelemetry` | aplicar | `tweak:telemetria-minima` | migrado |
| GPEDIT/Equivalentes-Home.reg | 41 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent\DisableWindowsConsumerFeatures` | aplicar | `tweak:experiencias-consumidor-off` | migrado |
| GPEDIT/Equivalentes-Home.reg |  | arquivo | `GPEDIT/Equivalentes-Home.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/Opcional_Apps_em_Segundo_Plano_BLOQUEAR.reg | 15 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy\LetAppsRunInBackground` | aplicar | `tweak:apps-segundo-plano-bloquear` | migrado |
| GPEDIT/Opcional_Apps_em_Segundo_Plano_BLOQUEAR.reg |  | arquivo | `GPEDIT/Opcional_Apps_em_Segundo_Plano_BLOQUEAR.reg` | aplicar | `config:tweaks.json` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 13 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\AllowTelemetry` | aplicar | `tweak:telemetria-minima` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 15 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\DoNotShowFeedbackNotifications` | aplicar | `tweak:feedback-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 16 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\AllowDeviceNameInTelemetry` | aplicar | `tweak:telemetria-extras-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 17 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\LimitDiagnosticLogCollection` | aplicar | `tweak:telemetria-extras-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 18 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\LimitDumpCollection` | aplicar | `tweak:telemetria-extras-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 19 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection\DisableOneSettingsDownloads` | aplicar | `tweak:telemetria-extras-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 22 | reg | `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection\AllowTelemetry` | aplicar | `tweak:telemetria-minima` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 26 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo\DisabledByGroupPolicy` | aplicar | `tweak:id-publicidade-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 30 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\System\EnableActivityFeed` | aplicar | `tweak:historico-atividades-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 31 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\System\PublishUserActivities` | aplicar | `tweak:historico-atividades-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 32 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\System\UploadUserActivities` | aplicar | `tweak:historico-atividades-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 36 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent\DisableWindowsConsumerFeatures` | aplicar | `tweak:experiencias-consumidor-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 38 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent\DisableSoftLanding` | aplicar | `tweak:experiencias-consumidor-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 39 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent\DisableCloudOptimizedContent` | aplicar | `tweak:experiencias-consumidor-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 40 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent\DisableConsumerAccountStateContent` | aplicar | `tweak:experiencias-consumidor-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 44 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat\AITEnable` | aplicar | `nao` | nao-migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 46 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat\DisableInventory` | aplicar | `tweak:telemetria-extras-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 48 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat\DisableUAR` | aplicar | `tweak:telemetria-extras-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 52 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting\Disabled` | aplicar | `tweak:relatorio-erros-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 56 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\SQMClient\Windows\CEIPEnable` | aplicar | `tweak:telemetria-extras-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 60 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search\AllowCortana` | aplicar | `tweak:busca-web-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 62 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search\DisableWebSearch` | aplicar | `tweak:busca-web-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 63 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search\ConnectedSearchUseWeb` | aplicar | `tweak:busca-web-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 64 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search\AllowCloudSearch` | aplicar | `tweak:busca-web-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 65 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search\AllowSearchToUseLocation` | aplicar | `tweak:busca-web-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 69 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot\TurnOffWindowsCopilot` | aplicar | `tweak:copilot-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 73 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI\DisableAIDataAnalysis` | aplicar | `tweak:recall-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 74 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI\AllowRecallEnablement` | aplicar | `tweak:recall-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 78 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Dsh\AllowNewsAndInterests` | aplicar | `tweak:widgets-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 82 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds\EnableFeeds` | aplicar | `tweak:widgets-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 86 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization\DODownloadMode` | aplicar | `tweak:delivery-optimization-sem-p2p` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 90 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Psched\NonBestEffortLimit` | aplicar | `nao` | nao-migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 94 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\ExcludeWUDriversInQualityUpdate` | aplicar | `tweak:windows-update-sem-drivers` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 98 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU\NoAutoRebootWithLoggedOnUsers` | aplicar | `tweak:windows-update-sem-reinicio` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 102 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Maps\AutoDownloadAndUpdateMapData` | aplicar | `tweak:downloads-mapas-voz-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 103 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Maps\AllowUntriggeredNetworkTrafficOnSettingsPage` | aplicar | `tweak:downloads-mapas-voz-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 107 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Speech\AllowSpeechModelUpdate` | aplicar | `tweak:downloads-mapas-voz-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 111 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\TabletPC\PreventHandwritingDataSharing` | aplicar | `tweak:coleta-digitacao-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 114 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\HandwritingErrorReports\PreventHandwritingErrorReports` | aplicar | `tweak:coleta-digitacao-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 118 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR\AllowGameDVR` | aplicar | `tweak:gamedvr-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 122 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Edge\StartupBoostEnabled` | aplicar | `tweak:edge-segundo-plano-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg | 124 | reg | `HKLM:\SOFTWARE\Policies\Microsoft\Edge\BackgroundModeEnabled` | aplicar | `tweak:edge-segundo-plano-off` | migrado |
| GPEDIT/Politicas_MegaPack_APLICAR.reg |  | arquivo | `GPEDIT/Politicas_MegaPack_APLICAR.reg` | aplicar | `config:tweaks.json` | migrado |
| NVIDIA/Akari V2.nip |  | arquivo | `NVIDIA/Akari V2.nip` | aplicar | `nip:akari-v2` | migrado |
| NVIDIA/Aplicar Perfil NVIDIA.bat |  | arquivo | `NVIDIA/Aplicar Perfil NVIDIA.bat` | aplicar | `nip:akari-v2` | migrado |
| NVIDIA/NVCleanstall_1.19.0.exe |  | arquivo | `NVIDIA/NVCleanstall_1.19.0.exe` | aplicar | `app:TechPowerUp.NVCleanstall` | migrado |
| NVIDIA/Nvidia Profile/nvidiaProfileInspector/nvidiaProfileInspector.exe |  | arquivo | `NVIDIA/Nvidia Profile/nvidiaProfileInspector/nvidiaProfileInspector.exe` | aplicar | `tool:nvidiaProfileInspector` | migrado |
| NVIDIA/Nvidia Profile/nvidiaProfileInspector/nvidiaProfileInspector.exe.config |  | arquivo | `NVIDIA/Nvidia Profile/nvidiaProfileInspector/nvidiaProfileInspector.exe.config` | aplicar | `tool:nvidiaProfileInspector` | migrado |
| NVIDIA/Nvidia Profile/nvidiaProfileInspector/nvidiaProfileInspector.pdb |  | arquivo | `NVIDIA/Nvidia Profile/nvidiaProfileInspector/nvidiaProfileInspector.pdb` | aplicar | `tool:nvidiaProfileInspector` | migrado |
| NVIDIA/Nvidia Profile/nvidiaProfileInspector/Reference.xml |  | arquivo | `NVIDIA/Nvidia Profile/nvidiaProfileInspector/Reference.xml` | aplicar | `tool:nvidiaProfileInspector` | migrado |
| LOGS/ |  | arquivo | `LOGS/` | aplicar | `nao` | nao-migrado |
