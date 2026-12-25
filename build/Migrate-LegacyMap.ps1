#Requires -Version 5.1
# Akari Optimizer v5 - migration rules used by build/Migrate-Legacy.ps1 (data only, nothing runs here).
# Text may use HTML entities (&atilde; ...): the report decodes them and this file stays ASCII.
# Destinations: tweak:<id>, script:<id>, app:<id>, atalho:<id>, nip:<id>, gpu:amd.guia,
# tool:nvidiaProfileInspector, or a pointer to the app itself (src:, ui:, backup:, presets:, config:);
# "nao" = not migrated, with Motivo. Several destinations are separated by ';'.

function Get-AkariMigrationRule {
    <#
    .SYNOPSIS
        Ordered coverage rules. Antes = evaluated before the automatic registry match.
        The first rule whose Arquivo (and optional Chave/Tipo) regex matches wins.
    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    param()
    $cmd = 'CMD Execut[^/]*/'
    $semElevar = 'auto-eleva&ccedil;&atilde;o removida: o app j&aacute; roda elevado e o script n&atilde;o se relan&ccedil;a (contrato 8.5)'
    $semPausa = 'intera&ccedil;&atilde;o removida: scripts da v5 n&atilde;o pedem entrada (contrato 8.5)'

    # ---------------------------------------------------------- whole files ported as one item (before the registry match)
    @{ Antes = $true; Arquivo = '^_scripts/corrigir\.ps1$'; Destino = 'script:corrigir-packs-antigos' }
    @{ Antes = $true; Arquivo = '^_scripts/saude\.ps1$'; Destino = 'script:saude;src:core/Diagnostico.ps1' }
    @{ Antes = $true; Arquivo = '^_scripts/detector\.ps1$'; Destino = 'script:detector-hardware;src:core/Stats.ps1;src:core/Diagnostico.ps1' }
    @{ Antes = $true; Arquivo = '^_scripts/_comum\.ps1$'; Destino = 'src:core/Engine.ps1'; Motivo = 'helpers (Set-Reg com releitura, contadores OK/pulado/erro, mutex Global\AKARI_V5) portados para o Core' }
    @{ Antes = $true; Arquivo = '^_scripts/backup-registro\.ps1$'; Destino = 'nao'; Motivo = 'substitu&iacute;do pelo backup por sess&atilde;o do app (valores anteriores + .reg das chaves tocadas) e pelo &quot;S&oacute; backup do registro&quot; da aba Backup' }
    @{ Antes = $true; Arquivo = '^_scripts/restore-point\.ps1$'; Chave = 'vssadmin'; Destino = 'nao'; Motivo = 'a v5 n&atilde;o redimensiona o shadow storage (ARCHITECTURE 10.1)' }
    @{ Antes = $true; Arquivo = '^_scripts/restore-point\.ps1$'; Chave = 'DisableSR|DisableConfig'; Destino = 'nao'; Motivo = 'a v5 s&oacute; reporta a pol&iacute;tica que bloqueia a Restaura&ccedil;&atilde;o, n&atilde;o a remove (D-011); o script Corrigir packs antigos remove DisableSR' }
    @{ Antes = $true; Arquivo = '^_scripts/restore-point\.ps1$'; Destino = 'backup:New-AkariRestorePoint' }
    @{ Antes = $true; Arquivo = '^_scripts/core-unparking\.ps1$'; Destino = 'tweak:core-unparking' }
    @{ Antes = $true; Arquivo = '^_scripts/msi-mode\.ps1$'; Destino = 'tweak:msi-mode' }
    @{ Antes = $true; Arquivo = '^_scripts/amd\.ps1$'; Destino = 'tweak:amd-ulps-off' }
    @{ Antes = $true; Arquivo = '^_scripts/nvidia\.ps1$'; Destino = 'nip:akari-v2;src:core/Nvidia.ps1' }
    @{ Antes = $true; Arquivo = '^_scripts/atalhos\.ps1$'; Destino = 'config:atalhos.json'; Motivo = 'os atalhos viram bot&otilde;es na aba Scripts; nenhum .lnk/.url &eacute; criado' }
    @{ Antes = $true; Arquivo = '^_scripts/otimizar-tudo\.ps1$'; Destino = 'presets:presets.json' }
    @{ Antes = $true; Arquivo = '^_scripts/desfazer-tudo\.ps1$'; Destino = 'ui:Backup > Desfazer tudo' }
    @{ Antes = $true; Arquivo = '^_scripts/estado/'; Destino = 'nao'; Motivo = 'estado do pack V2, s&oacute; lido para entender o formato; a v5 usa history.json, backups\ e estado\ pr&oacute;prios' }
    @{ Antes = $true; Arquivo = '^LOGS/$'; Destino = 'nao'; Motivo = 'logs antigos n&atilde;o s&atilde;o migrados (mapa 0.6)' }
    @{ Antes = $true; Arquivo = '^GPEDIT/06_PowerThrottling_OFF\.reg$'; Chave = 'LargeSystemCache$'; Destino = 'script:corrigir-packs-antigos'; Motivo = 'LargeSystemCache = 0 j&aacute; &eacute; o padr&atilde;o; a corre&ccedil;&atilde;o (1 &rarr; 0) foi para o Corrigir packs antigos' }
    @{ Antes = $true; Arquivo = '^GPEDIT/Politicas_MegaPack_APLICAR\.reg$'; Chave = 'AITEnable$'; Destino = 'nao'; Motivo = 'o pr&oacute;prio pack (corrigir.ps1) remove AITEnable = 0: quebra shims de compatibilidade sem ganho' }
    @{ Antes = $true; Arquivo = '^GPEDIT/Politicas_MegaPack_APLICAR\.reg$'; Chave = 'NonBestEffortLimit$'; Destino = 'nao'; Motivo = 'mito documentado pelo pr&oacute;prio pack (tweak-rede.ps1, gpedit.ps1, Equivalentes-Home.reg): o Windows n&atilde;o reserva 20% da banda, efeito zero' }
    @{ Antes = $true; Arquivo = '^GPEDIT/01_Mouse_Aceleracao_OFF\.reg$'; Chave = '^HKU:'; Destino = 'nao'; Motivo = 'HKEY_USERS\.DEFAULT &eacute; o perfil da tela de logon (sem efeito na sess&atilde;o do usu&aacute;rio) e o schema s&oacute; aceita HKLM/HKCU' }

    # ---------------------------------------------------------- _scripts split into several items
    @{ Arquivo = '^_scripts/tweak-energia\.ps1$'; Chave = '48e6b7a6'; Destino = 'tweak:energia-usb-suspensao-off' }
    @{ Arquivo = '^_scripts/tweak-energia\.ps1$'; Chave = 'ee12f906'; Destino = 'tweak:energia-pcie-aspm-off' }
    @{ Arquivo = '^_scripts/tweak-energia\.ps1$'; Chave = '6738e2c4'; Destino = 'tweak:energia-disco-sem-desligar' }
    @{ Arquivo = '^_scripts/tweak-energia\.ps1$'; Chave = 'setactive SCHEME_CURRENT'; Destino = 'tweak:energia-usb-suspensao-off;tweak:energia-pcie-aspm-off;tweak:energia-disco-sem-desligar' }
    @{ Arquivo = '^_scripts/tweak-energia\.ps1$'; Chave = 'powercfg'; Destino = 'tweak:plano-energia-desempenho' }
    @{ Arquivo = '^_scripts/tweak-rede\.ps1$'; Chave = 'netsh|ipconfig'; Destino = 'tweak:rede-tcp-ajustes' }
    @{ Arquivo = '^_scripts/tweak-privacidade\.ps1$'; Chave = 'DiagTrack'; Destino = 'tweak:diagtrack-manual' }
    @{ Arquivo = '^_scripts/tweak-fso\.ps1$'; Chave = 'Save-Estado|Remove-Item'; Destino = 'nao'; Motivo = 'marcador para o corrigir.ps1 respeitar o FSO; na v5 o Corrigir packs antigos n&atilde;o mexe no FSO (fso-off tem desfazer pr&oacute;prio)' }
    @{ Arquivo = '^_scripts/servicos\.ps1$'; Chave = 'WSearch'; Destino = 'tweak:wsearch-off' }
    @{ Arquivo = '^_scripts/servicos\.ps1$'; Chave = 'lfsvc'; Destino = 'tweak:geolocalizacao-off' }
    @{ Arquivo = '^_scripts/servicos\.ps1$'; Chave = 'SysMain'; Destino = 'tweak:sysmain-off' }
    @{ Arquivo = '^_scripts/servicos\.ps1$'; Destino = 'tweak:servicos-perfil-seguro;tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off' }
    @{ Arquivo = '^_scripts/debloat\.ps1$'; Chave = '^\$seguro:'; Destino = 'tweak:apps-remover-seguro;tweak:apps-remover-agressivo' }
    @{ Arquivo = '^_scripts/debloat\.ps1$'; Chave = '^\$agressivo:'; Destino = 'tweak:apps-remover-agressivo' }
    @{ Arquivo = '^_scripts/debloat\.ps1$'; Destino = 'tweak:apps-remover-seguro;tweak:apps-remover-agressivo' }
    @{ Arquivo = '^_scripts/gpedit\.ps1$'; Chave = 'gpupdate'; Destino = 'nao'; Motivo = 'valores gravados direto no registro j&aacute; valem; gpupdate /force pode at&eacute; sobrescrev&ecirc;-los com a GPO local' }
    @{ Arquivo = '^_scripts/nagle\.ps1$'; Destino = 'tweak:nagle-off' }
    @{ Arquivo = '^_scripts/limpeza\.ps1$'; Chave = 'DISM'; Destino = 'script:limpeza-winsxs' }
    @{ Arquivo = '^_scripts/limpeza\.ps1$'; Destino = 'tweak:limpeza-temporarios;script:limpeza-winsxs' }
    @{ Arquivo = '^_scripts/manutencao\.ps1$'; Chave = 'ScanHealth|RestoreHealth|sfc'; Destino = 'script:reparo-integridade' }
    @{ Arquivo = '^_scripts/manutencao\.ps1$'; Chave = 'OneDrive'; Tipo = 'reg-remove'; Destino = 'script:onedrive-inicializacao-off' }
    @{ Arquivo = '^_scripts/manutencao\.ps1$'; Chave = 'OneDrive'; Destino = 'script:onedrive-desinstalar' }
    @{ Arquivo = '^_scripts/manutencao\.ps1$'; Chave = 'shadercache|^Remove-Item -Recurse'; Destino = 'script:cache-shader' }
    @{ Arquivo = '^_scripts/manutencao\.ps1$'; Chave = 'Service|Rename-Item|velho|usoclient'; Destino = 'script:reparar-windows-update' }
    @{ Arquivo = '^_scripts/manutencao\.ps1$'; Destino = 'script:reparo-integridade;script:reparar-windows-update;script:cache-shader;script:onedrive-inicializacao-off;script:onedrive-desinstalar' }
    @{ Arquivo = '^_scripts/(tweak-(base|latencia|efeitos|teclado|fso|privacidade|rede|energia)|gpedit)\.ps1$'; Tipo = 'arquivo'; Destino = 'config:tweaks.json' }

    # ---------------------------------------------------------- new files of 11/12/2026
    @{ Arquivo = $cmd + '01_Rede_TCPIP_Netsh\.bat$'; Chave = 'show global'; Destino = 'nao'; Motivo = 's&oacute; exibe o estado antes/depois; a v5 detecta pelo detect.ps1' }
    @{ Arquivo = $cmd + '01_Rede_TCPIP_Netsh\.bat$'; Destino = 'tweak:rede-tcp-ajustes'; Motivo = 'deduplicado com tweak-rede.ps1 (este &eacute; o mais completo)' }
    @{ Arquivo = $cmd + '0[2-9]_.*\.ps1$'; Chave = '-Verb RunAs'; Destino = 'nao'; Motivo = $semElevar }
    @{ Arquivo = $cmd + '0[2-9]_.*\.ps1$'; Chave = '^Read-Host (ENTER|$)|^Read-Host$'; Destino = 'nao'; Motivo = $semPausa }
    @{ Arquivo = $cmd + '02_Adaptador'; Destino = 'tweak:adaptador-rede-latencia'; Motivo = 'backup em CSV virou estado JSON em %ProgramData%\Akari\estado (desfazer restaura cada valor)' }
    @{ Arquivo = $cmd + '03_Nagle'; Destino = 'tweak:nagle-off'; Motivo = 'deduplicado: _scripts/nagle.ps1 &eacute; o mais completo (s&oacute; interfaces com IP ativo, desfazer)' }
    @{ Arquivo = $cmd + '04_DNS'; Destino = 'tweak:dns-servidor'; Motivo = 'o menu interativo virou o seletor de op&ccedil;&otilde;es da UI; desfazer = autom&aacute;tico' }
    @{ Arquivo = $cmd + '07_USB'; Destino = 'tweak:usb-hid-energia-off' }
    @{ Arquivo = $cmd + '09_Dispositivos'; Destino = 'script:dispositivos-fantasmas'; Motivo = 'a confirma&ccedil;&atilde;o (s/N) virou a confirma&ccedil;&atilde;o do app antes de executar' }
    @{ Arquivo = $cmd + '05_Hibernacao'; Destino = 'tweak:hibernacao-off' }
    @{ Arquivo = $cmd + 'Energia Opcoes Ocultas\.bat$'; Chave = 'control powercfg'; Destino = 'atalho:planos-energia' }
    @{ Arquivo = $cmd + 'Energia Opcoes Ocultas\.bat$'; Destino = 'tweak:energia-opcoes-ocultas' }
    @{ Arquivo = $cmd + '03_Limpeza_Profunda\.bat$'; Chave = '^choice'; Destino = 'nao'; Motivo = 'pergunta interativa virou par&acirc;metro (-ComShader, -WinSxS), desligado por padr&atilde;o' }
    @{ Arquivo = $cmd + '03_Limpeza_Profunda\.bat$'; Chave = 'Clear-RecycleBin'; Destino = 'script:limpeza-profunda'; Motivo = 'par&acirc;metro -EsvaziarLixeira, desligado por padr&atilde;o (arquivos do usu&aacute;rio, irrevers&iacute;vel)' }
    @{ Arquivo = $cmd + '03_Limpeza_Profunda\.bat$'; Chave = 'Cache|ResetBase|StartComponentCleanup'; Destino = 'script:limpeza-profunda;script:cache-shader;script:limpeza-winsxs' }
    @{ Arquivo = $cmd + '03_Limpeza_Profunda\.bat$'; Destino = 'script:limpeza-profunda' }
    @{ Arquivo = $cmd + 'ChrisTitus\.bat$'; Chave = 'christitus'; Destino = 'ui:Apps > Ferramentas externas (WinUtil)' }
    @{ Arquivo = $cmd + 'ChrisTitus\.bat$'; Destino = 'nao'; Motivo = 'lan&ccedil;ador (cor, auto-eleva&ccedil;&atilde;o): o card WinUtil abre o PowerShell com aviso de terceiros' }
    @{ Arquivo = $cmd + 'EXM Free'; Destino = 'app:exm-free-tweaking-utility'; Motivo = 'Q2: s&oacute; link para o site oficial (exmtweaks.com, o mesmo dom&iacute;nio do .cmd)' }

    # ---------------------------------------------------------- launchers (no logic of their own)
    @{ Arquivo = $cmd + 'DESFAZER/'; Destino = 'ui:Tweaks > Desfazer selecionados;ui:Backup > Desfazer tudo' }
    @{ Arquivo = $cmd + 'MANUTENCAO - Limpeza'; Destino = 'script:limpeza-winsxs' }
    @{ Arquivo = $cmd + 'MANUTENCAO - Limpar Cache'; Destino = 'script:cache-shader' }
    @{ Arquivo = $cmd + 'MANUTENCAO - OneDrive - Desinstalar'; Destino = 'script:onedrive-desinstalar' }
    @{ Arquivo = $cmd + 'MANUTENCAO - OneDrive - Tirar'; Destino = 'script:onedrive-inicializacao-off' }
    @{ Arquivo = $cmd + 'MANUTENCAO - Reparar'; Destino = 'script:reparar-windows-update' }
    @{ Arquivo = $cmd + '09 - Limpeza Segura'; Destino = 'tweak:limpeza-temporarios' }
    @{ Arquivo = $cmd + 'AVANCADO - Desativar FSO'; Destino = 'tweak:fso-off' }
    @{ Arquivo = $cmd + 'AVANCADO - Desativar Nagle'; Destino = 'tweak:nagle-off' }
    @{ Arquivo = $cmd + 'AVANCADO - MSI'; Destino = 'tweak:msi-mode' }
    @{ Arquivo = $cmd + 'AVANCADO - Rede sem'; Destino = 'tweak:rede-sem-throttling' }
    @{ Arquivo = $cmd + 'AVANCADO - Remover Apps \(seguro'; Destino = 'tweak:apps-remover-seguro' }
    @{ Arquivo = $cmd + 'AVANCADO - Remover Apps \(agressivo'; Destino = 'tweak:apps-remover-agressivo' }
    @{ Arquivo = $cmd + 'AVANCADO - Servicos'; Destino = 'tweak:spooler-off;tweak:wsearch-off;tweak:geolocalizacao-off;tweak:sysmain-off' }
    @{ Arquivo = $cmd + '06 - Servicos'; Destino = 'tweak:servicos-perfil-seguro' }
    @{ Arquivo = $cmd + '10 - Politicas'; Destino = 'tweak:delivery-optimization-sem-p2p;tweak:windows-update-sem-reinicio;tweak:autoplay-off;tweak:telemetria-minima;tweak:experiencias-consumidor-off;tweak:ntfs-8dot3-off' }
    @{ Arquivo = $cmd + '0[1-8] - '; Destino = 'config:tweaks.json'; Motivo = 'lan&ccedil;ador do _scripts/tweak-*.ps1 correspondente (os .bat n&atilde;o s&atilde;o importados)' }
    @{ Arquivo = '^0-SEGURANCA/1 - '; Destino = 'backup:New-AkariRestorePoint' }
    @{ Arquivo = '^0-SEGURANCA/4 - '; Destino = 'script:reparo-integridade' }
    @{ Arquivo = '^AMD/(Otimizacao|Desfazer) AMD\.bat$'; Destino = 'tweak:amd-ulps-off' }
    @{ Arquivo = '^AMD/CONFIGURACOES ADRENALIN\.md$'; Destino = 'gpu:amd.guia' }
    @{ Arquivo = '^NVIDIA/Aplicar Perfil NVIDIA\.bat$'; Destino = 'nip:akari-v2' }
    @{ Arquivo = '^NVIDIA/Akari V2\.nip$'; Destino = 'nip:akari-v2'; Motivo = 'copiado para assets/nvidia/akari-v2.nip' }
    @{ Arquivo = '^NVIDIA/NVCleanstall'; Destino = 'app:TechPowerUp.NVCleanstall'; Motivo = 'bin&aacute;rio n&atilde;o comitado; instala&ccedil;&atilde;o pelo winget' }
    @{ Arquivo = '^NVIDIA/Nvidia Profile/'; Destino = 'tool:nvidiaProfileInspector'; Motivo = 'build 3.0.1.7 sem licen&ccedil;a ao lado n&atilde;o &eacute; comitada; release oficial 3.0.2.3 (MIT) com SHA256 (D-006)' }
    @{ Arquivo = '^GPEDIT/'; Tipo = 'arquivo'; Destino = 'config:tweaks.json'; Motivo = 'cada valor do .reg virou entrada registry de um tweak' }

    # ---------------------------------------------------------- third-party binaries (never committed)
    @{ Arquivo = '^Aplicativos/Defender\.Remover'; Destino = 'nao'; Motivo = 'Q2: Defender Remover fora da v5 (nem link)' }
    @{ Arquivo = '^Aplicativos/geek\.exe$'; Destino = 'app:GeekUninstaller.GeekUninstaller' }
    @{ Arquivo = '^Aplicativos/parkcontrol'; Destino = 'app:BitSum.ParkControl' }
    @{ Arquivo = '^Aplicativos/QuickCpu'; Destino = 'app:CoderBag.QuickCPUx64' }
    @{ Arquivo = '^Aplicativos/Wintoys'; Destino = 'app:9P8LTPGCBZXD' }
    @{ Arquivo = '^Aplicativos/ISLC'; Destino = 'app:Wagnardsoft.ISLC' }

    # ---------------------------------------------------------- shortcuts (_scripts/ATALHOS)
    $atalhos = [ordered]@{
        '01' = 'graficos'; '02' = 'video-avancado'; '03' = 'modo-de-jogo'; '04' = 'xbox-game-bar'; '05' = 'nao-perturbe'
        '06' = 'energia-suspensao'; '07' = 'apps-inicializacao'; '08' = 'rede-internet'; '09' = 'mouse'; '10' = 'windows-update'
        '11' = 'seguranca-windows'; '12' = 'sensor-armazenamento'; '13' = 'solucao-problemas'; '20' = 'planos-energia'
        '21' = 'efeitos-visuais'; '22' = 'protecao-sistema'; '23' = 'restaurar-pc'; '24' = 'adaptadores-rede'; '25' = 'som'
        '26' = 'gerenciador-dispositivos'; '27' = 'servicos'; '28' = 'monitor-recursos'; '29' = 'gerenciador-tarefas'
        '30' = 'dxdiag'; '31' = 'limpeza-disco'; '32' = 'msconfig'; '33' = 'editor-registro'; '34' = 'politicas-grupo'; '35' = 'visualizador-eventos'
    }
    foreach ($n in @($atalhos.Keys)) { @{ Arquivo = ('^_scripts/ATALHOS/{0} - ' -f $n); Destino = 'atalho:' + $atalhos[$n] } }
}

function Get-AkariMigrationDivergence {
    <#
    .SYNOPSIS
        Justification for a registry value whose pack value differs from config/tweaks.json.
    .PARAMETER Chave
        HKLM:\path\name of the value.
    .PARAMETER Arquivo
        Pack file (relative path).
    .OUTPUTS
        System.String or $null
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Chave, [Parameter(Mandatory)][string]$Arquivo)
    $justificativas = @{
        '*\Multimedia\SystemProfile\NetworkThrottlingIndex' = 'o pack apaga o valor no desfazer; sem o valor o Windows usa 10, ent&atilde;o o padr&atilde;o da v5 grava 10 (mesmo efeito, detec&ccedil;&atilde;o exata)'
    }
    foreach ($k in @($justificativas.Keys)) {
        if ($Chave -like $k -or $Arquivo -like $k) { return $justificativas[$k] }
    }
    return $null
}

function Get-AkariMigrationDecision {
    <#
    .SYNOPSIS
        Decisions taken during the migration (listed in the report).
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    param()
    'Um toggle = uma inten&ccedil;&atilde;o: os Set-Reg de cada tweak-*.ps1 e os valores dos GPEDIT/*.reg foram agrupados por inten&ccedil;&atilde;o; quando a mesma chave aparece em mais de um arquivo, vira uma &uacute;nica entrada (ex.: DODownloadMode est&aacute; em tweak-rede, gpedit, MegaPack e Equivalentes-Home).'
    'padrao = valor do bloco -Desfazer do pack; sem bloco, o padr&atilde;o de f&aacute;brica do Windows (pol&iacute;ticas e valores criados pelo pack = ausente).'
    'Nagle: _scripts/nagle.ps1 (s&oacute; interfaces com IPv4 ativo, desfazer) fica; 03_Nagle_OFF_Jogos_TCP.ps1 (mesmos valores em toda interface com IP) &eacute; deduplicado, e o texto honesto sobre UDP foi para o &quot;O que muda&quot;.'
    'FSO: tweak-fso.ps1 (AVANCADO) e 03_FSO_..._TESTE.reg viram um s&oacute; fso-off, com os 5 valores do .reg (o mais completo, inclui GameDVR_EFSEFeatureFlags), experimental e avan&ccedil;ado.'
    'TCP: 01_Rede_TCPIP_Netsh.bat (mais completo) + os padr&otilde;es de tweak-rede.ps1 (ECN) = rede-tcp-ajustes.'
    'Pol&iacute;ticas: os tweaks feitos s&oacute; de valores do Politicas_MegaPack_APLICAR.reg t&ecirc;m requisitos.edicao = Pro. O Equivalentes-Home.reg &eacute; um subconjunto de _scripts/gpedit.ps1, que o pack aplica em qualquer edi&ccedil;&atilde;o: esses tweaks ficaram sem requisito de edi&ccedil;&atilde;o (um requisito Home esconderia do Pro valores que o pr&oacute;prio pack aplica no Pro).'
    'Spooler: o perfil seguro do pack s&oacute; desligava sem impressora detectada; a condi&ccedil;&atilde;o n&atilde;o cabe num tweak de servi&ccedil;o, ent&atilde;o spooler-off ficou no perfil agressivo (avan&ccedil;ado, s&oacute; Extremo).'
    'SysMain: o pack preservava com 16 GB ou menos; sysmain-off tem requisitos.ramMinGB = 17.'
    'Core unparking: o pack pulava CPU h&iacute;brida sem -Forcar; core-unparking tem requisitos.cpuHibrida = false (sem op&ccedil;&atilde;o de for&ccedil;ar).'
    'Energia: o plano escolhe desktop/notebook no pr&oacute;prio script (Desempenho M&aacute;ximo &times; Alto desempenho); power-throttling-off tem requisitos.notebook = false; a lat&ecirc;ncia de barramento virou tr&ecirc;s itens (USB, ASPM, disco).'
    'Presets: Seguro = privacidade, pol&iacute;ticas recomendadas (menos NTFS 8.3, que foi para o Gamer) e limpeza do fluxo autom&aacute;tico; Gamer = Seguro + base, lat&ecirc;ncia, energia, rede e servi&ccedil;os (perfil seguro) do otimizar-tudo.ps1; Extremo = todo o resto, menos dns-servidor (op&ccedil;&otilde;es), os experimentais (fso-off, mouse-teclado-fila-dados), filterkeys-repeticao-rapida (troca o Flags de acessibilidade-atalhos-off) e amd-ulps-off (corre&ccedil;&atilde;o de sintoma, aplicada pela tela GPU).'
    'Novo: mitigacoes-cpu-off (D-005), s&oacute; no Extremo.'
    'Limpeza profunda: Lixeira, cache de shader e WinSxS viraram par&acirc;metros desligados por padr&atilde;o (cache de shader e WinSxS t&ecirc;m itens pr&oacute;prios).'
    'Estado entre aplicar e desfazer (TCP, plano de energia, op&ccedil;&otilde;es de energia ocultas, energia USB/ASPM/disco, core unparking, MSI, ULPS, DNS, Nagle, adaptador de rede, USB/HID, apps removidos, cache de shader) fica em %ProgramData%\Akari\estado\&lt;id&gt;.json: o desfazer volta o valor exato de antes e s&oacute; cai no padr&atilde;o do Windows sem esse registro.'
    'Revis&atilde;o do PR #3: MSI desfaz por valor original de cada chave (.reg s&oacute; como extra); limpezas n&atilde;o seguem junction/symlink; dispositivos fantasmas sem Bluetooth; Corrigir packs antigos mant&eacute;m SysMain desativado e volta Win32PrioritySeparation a 2; OneDrive n&atilde;o desinstala com pastas do usu&aacute;rio dentro dele; To Do, Gravador de Som e Assist&ecirc;ncia R&aacute;pida foram para o perfil agressivo; HAGS inclui Intel (Arc).'
    'Diagn&oacute;stico (v5.1), de saude.ps1: HAGS, plano de energia, TRIM, mem&oacute;ria e useplatformclock viraram checagens da p&aacute;gina. O que procura estragos de packs antigos (Defender, Windows Update, pagefile, Prefetch, servi&ccedil;os) continua no script saude da Manuten&ccedil;&atilde;o.'
    'Diagn&oacute;stico (v5.1), de detector.ps1: tempo ligado, pente &uacute;nico, velocidade da mem&oacute;ria, idade do driver de v&iacute;deo, data da BIOS, sa&uacute;de e espa&ccedil;o do disco, TRIM, Hz do monitor e Windows em HD. A nota de honestidade foi mantida: gargalo de hardware n&atilde;o se resolve com registro, ent&atilde;o esses achados levam a um guia ou a uma explica&ccedil;&atilde;o, nunca a um tweak.'
    'Diagn&oacute;stico (v5.1), de corrigir.ps1: nada virou checagem nova. A li&ccedil;&atilde;o de comparar valor exato, e n&atilde;o qualquer texto parecido com desligado, foi seguida na leitura do fsutil e do bcdedit.'
}
