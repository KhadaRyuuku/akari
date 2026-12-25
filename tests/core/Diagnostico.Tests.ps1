#Requires -Version 5.1
# Pester 5 - src/core/Diagnostico.ps1 and src/core/checks/*.ps1. Every source of the PC is mocked: the
# result never depends on the machine that runs the tests, and nothing is changed.

BeforeDiscovery {
    $agora = [datetime]'2026-12-24T12:00:00'
    $ev = { param($Id, $Dias, $Provider, $Level, $Valor) [pscustomobject]@{ Id = $Id; ProviderName = $Provider; Level = $Level; TimeCreated = $agora.AddDays(-$Dias); Properties = @([pscustomobject]@{ Value = $Valor }) } }
    $pnp = { param($Code, $Name) [pscustomobject]@{ ConfigManagerErrorCode = $Code; Name = $Name } }
    $ram = { param($Cfg, $Nom, $Slot) [pscustomobject]@{ ConfiguredClockSpeed = $Cfg; Speed = $Nom; DeviceLocator = $Slot; BankLabel = '' } }
    $net = { param($Medium, $State, $Mbps, $Name) [pscustomobject]@{ NdisPhysicalMedium = $Medium; MediaConnectState = $State; Speed = $Mbps * 1000000; Name = $Name; ConnectorPresent = $true; Virtual = $false } }
    $dup = { param($Name, $Valor, $Opcoes) [pscustomobject]@{ Name = $Name; RegistryValue = @($Valor); ValidDisplayValues = $Opcoes } }
    $tela = { param($Hz, $Max) [pscustomobject]@{ Tela = 1; Largura = 1920; Altura = 1080; Hz = $Hz; HzMaximo = $Max } }
    $giga = @('Auto Negotiation', '100 Mbps Full Duplex', '1.0 Gbps Full Duplex')
    $kp = 'Microsoft-Windows-Kernel-Power'
    $gb = 'HKCU:\Software\Microsoft\GameBar|AutoGameModeEnabled'
    $dvr = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'
    $hags = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers|HwSchMode'
    $plano = 'GUID do Esquema de Energia: {0}  ({1})'
    $tabela = "Nome  ID   Vers$([char]0xE3)o Dispon$([char]0xED)vel Origem`r`n----------------------------------`r`nApp A A.A  1.0    2.0        winget`r`nApp B B.B  1.0    3.0        winget`r`n2 atualiza$([char]0xE7)$([char]0xF5)es dispon$([char]0xED)veis."

    # Caso = saudavel, problema or semLeitura; Texto = regex of the evidence line
    $script:Cases = @(
        @{ Id = 'desligamentos'; Caso = 'saudavel'; Status = 'ok' }
        @{ Id = 'desligamentos'; Caso = 'problema'; Nota = ' (1)'; Status = 'atencao'; Texto = ' 1 vez em 7 dias'; Eventos = @(& $ev 41 1 $kp 1 '') }
        @{ Id = 'desligamentos'; Caso = 'problema'; Nota = ' (2: the same shutdown writes two events)'; Status = 'atencao'; Texto = ' 2 vezes em 7 dias'; Eventos = @((& $ev 41 1 $kp 1 ''), (& $ev 6008 1 'EventLog' 2 ''), (& $ev 41 3 $kp 1 ''), (& $ev 41 2 'Outro' 1 '')) }
        @{ Id = 'tela-azul'; Caso = 'saudavel'; Status = 'ok' }
        @{ Id = 'tela-azul'; Caso = 'problema'; Status = 'atencao'; Agora = '^1 \(0x9F\)$'; Eventos = @(& $ev 1001 4 'WER' 2 '0x0000009f (0x3, 0x0, 0x0, 0x0)') }
        @{ Id = 'erros-hardware'; Caso = 'saudavel'; Nota = ' (information only)'; Status = 'ok'; Eventos = @(& $ev 42 1 'WHEA' 4 '') }
        @{ Id = 'erros-hardware'; Caso = 'problema'; Status = 'atencao'; Texto = '^2 erros .* 1 grave'; Agora = 'WHEA 17, 18'; Eventos = @((& $ev 17 1 'WHEA' 3 ''), (& $ev 18 1 'WHEA' 2 '')) }
        @{ Id = 'erros-hardware'; Caso = 'problema'; Nota = ' (the query stops at 200)'; Status = 'atencao'; Texto = '^200\+ erros'; Agora = '^200\+ '; Eventos = @(1..200 | ForEach-Object { & $ev 17 1 'WHEA' 3 '' }) }
        @{ Id = 'drivers-erro'; Caso = 'saudavel'; Nota = ' (turned off, not connected or safely removed is not a defect)'; Status = 'ok'; Cim = @{ Win32_PnPEntity = @((& $pnp 0 'A'), (& $pnp 22 'B'), (& $pnp 45 'C'), (& $pnp 47 'D')) } }
        @{ Id = 'drivers-erro'; Caso = 'problema'; Status = 'atencao'; Texto = '^2 dispositivos com erro: Controlador SM, Chip'; Cim = @{ Win32_PnPEntity = @((& $pnp 0 'A'), (& $pnp 28 'Controlador SM'), (& $pnp 10 'Chip')) } }
        @{ Id = 'drivers-erro'; Caso = 'semLeitura'; Status = 'indisponivel' }
        @{ Id = 'reinicio-pendente'; Caso = 'saudavel'; Status = 'ok' }
        @{ Id = 'reinicio-pendente'; Caso = 'problema'; Nota = ' (Windows Update)'; Status = 'conferir'; Confianca = 'confirmado'; Chaves = @('RebootRequired') }
        @{ Id = 'reinicio-pendente'; Caso = 'problema'; Nota = ' (files)'; Status = 'conferir'; Confianca = 'provavel'; Reg = @{ 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager|PendingFileRenameOperations' = @('\??\C:\a.tmp', '') } }
        @{ Id = 'uptime'; Caso = 'saudavel'; Status = 'ok'; Cim = @{ Win32_OperatingSystem = @([pscustomobject]@{ LastBootUpTime = $agora.AddDays(-2) }) } }
        @{ Id = 'uptime'; Caso = 'problema'; Status = 'conferir'; Agora = '^9 dias$'; Cim = @{ Win32_OperatingSystem = @([pscustomobject]@{ LastBootUpTime = $agora.AddDays(-9.5) }) } }
        @{ Id = 'uptime'; Caso = 'semLeitura'; Status = 'indisponivel' }
        @{ Id = 'integridade'; Caso = 'saudavel'; Status = 'ok'; Imagem = 'Healthy' }
        @{ Id = 'integridade'; Caso = 'problema'; Status = 'atencao'; Imagem = 'Repairable' }
        @{ Id = 'integridade'; Caso = 'semLeitura'; Status = 'erro'; Imagem = 'Outro' }
        @{ Id = 'ram-xmp'; Caso = 'saudavel'; Nota = ' (3199 is 3200)'; Status = 'ok'; Cim = @{ Win32_PhysicalMemory = @((& $ram 3199 3200 'A'), (& $ram 3199 3200 'B')) } }
        @{ Id = 'ram-xmp'; Caso = 'problema'; Status = 'atencao'; Confianca = 'provavel'; Agora = '^2133 MT/s$'; Esperado = '^3200 MT/s$'; Cim = @{ Win32_PhysicalMemory = @(& $ram 2133 3200 'A') } }
        @{ Id = 'ram-xmp'; Caso = 'saudavel'; Nota = ' (BIOS that writes MHz)'; Status = 'ok'; Agora = '^2133 MT/s$'; Cim = @{ Win32_PhysicalMemory = @(& $ram 1067 2133 'A') } }
        @{ Id = 'ram-xmp'; Caso = 'problema'; Nota = ' (laptop)'; Status = 'conferir'; Resolver = 'diag.ramXmp.resolverNotebook'; Notebook = $true; Cim = @{ Win32_PhysicalMemory = @(& $ram 5200 5600 'A') } }
        @{ Id = 'ram-xmp'; Caso = 'semLeitura'; Status = 'indisponivel'; Cim = @{ Win32_PhysicalMemory = @(& $ram 0 $null 'A') } }
        @{ Id = 'ram-canal-unico'; Caso = 'saudavel'; Status = 'ok'; Cim = @{ Win32_PhysicalMemory = @((& $ram 1 1 'ChannelA-DIMM0'), (& $ram 1 1 'ChannelB-DIMM0')) } }
        @{ Id = 'ram-canal-unico'; Caso = 'saudavel'; Nota = ' (a single slot)'; Status = 'ok'; Cim = @{ Win32_PhysicalMemory = @(& $ram 1 1 'DIMM 0'); Win32_PhysicalMemoryArray = @([pscustomobject]@{ Use = 3; MemoryDevices = 1 }) } }
        @{ Id = 'ram-canal-unico'; Caso = 'problema'; Nota = ' (one stick)'; Status = 'conferir'; Confianca = 'provavel'; Cim = @{ Win32_PhysicalMemory = @(& $ram 1 1 'DIMM 0'); Win32_PhysicalMemoryArray = @([pscustomobject]@{ Use = 3; MemoryDevices = 2 }) } }
        @{ Id = 'ram-canal-unico'; Caso = 'problema'; Nota = ' (same channel)'; Status = 'conferir'; Cim = @{ Win32_PhysicalMemory = @((& $ram 1 1 'DIMM_A1'), (& $ram 1 1 'DIMM_A2')) } }
        @{ Id = 'ram-canal-unico'; Caso = 'semLeitura'; Status = 'indisponivel' }
        @{ Id = 'rede-velocidade'; Caso = 'saudavel'; Nota = ' (1 Gbps on a 2.5 Gbps card)'; Status = 'ok'; Cim = @{ MSFT_NetAdapter = @(& $net 14 1 1000 'Ethernet'); MSFT_NetAdapterAdvancedPropertySettingData = @(& $dup 'Ethernet' '0' ($giga + '2.5 Gbps Full Duplex')) } }
        @{ Id = 'rede-velocidade'; Caso = 'saudavel'; Nota = ' (no cable)'; Status = 'ok'; Cim = @{ MSFT_NetAdapter = @(& $net 14 2 0 'Ethernet') } }
        @{ Id = 'rede-velocidade'; Caso = 'problema'; Status = 'atencao'; Agora = '^100 Mbps$'; Esperado = '^1 Gbps$'; Cim = @{ MSFT_NetAdapter = @(& $net 14 1 100 'Ethernet'); MSFT_NetAdapterAdvancedPropertySettingData = @(& $dup 'Ethernet' '0' $giga) } }
        @{ Id = 'rede-velocidade'; Caso = 'problema'; Nota = ' (locked in the driver)'; Status = 'atencao'; Resolver = 'diag.redeVelocidade.resolverFixa'; Cim = @{ MSFT_NetAdapter = @(& $net 14 1 100 'Ethernet'); MSFT_NetAdapterAdvancedPropertySettingData = @(& $dup 'Ethernet' '4' $giga) } }
        @{ Id = 'rede-velocidade'; Caso = 'semLeitura'; Status = 'indisponivel'; Cim = @{ MSFT_NetAdapter = @(& $net 14 1 100 'Ethernet') } }
        @{ Id = 'rede-wifi-jogo'; Caso = 'saudavel'; Nota = ' (cable)'; Status = 'ok'; Cim = @{ MSFT_NetAdapter = @((& $net 9 1 300 'Wi-Fi'), (& $net 14 1 1000 'Ethernet')) } }
        @{ Id = 'rede-wifi-jogo'; Caso = 'problema'; Status = 'conferir'; Cim = @{ MSFT_NetAdapter = @((& $net 9 1 300 'Wi-Fi'), (& $net 14 2 0 'Ethernet')) } }
        @{ Id = 'rede-wifi-jogo'; Caso = 'semLeitura'; Status = 'indisponivel' }
        @{ Id = 'monitor-hz'; Caso = 'saudavel'; Nota = ' (143 is 144)'; Status = 'ok'; Telas = @(& $tela 143 144) }
        @{ Id = 'monitor-hz'; Caso = 'problema'; Status = 'atencao'; Texto = '60 Hz e aceita 144 Hz'; Telas = @(& $tela 60 144) }
        @{ Id = 'monitor-hz'; Caso = 'semLeitura'; Status = 'indisponivel' }
        @{ Id = 'disco-espaco'; Caso = 'saudavel'; Status = 'ok'; Cim = @{ Win32_LogicalDisk = @([pscustomobject]@{ FreeSpace = 200GB; Size = 500GB }) } }
        @{ Id = 'disco-espaco'; Caso = 'problema'; Nota = ' (12%)'; Status = 'conferir'; Agora = '^12% \(60 GB\)$'; Cim = @{ Win32_LogicalDisk = @([pscustomobject]@{ FreeSpace = 60GB; Size = 500GB }) } }
        @{ Id = 'disco-espaco'; Caso = 'problema'; Nota = ' (4%)'; Status = 'atencao'; Cim = @{ Win32_LogicalDisk = @([pscustomobject]@{ FreeSpace = 20GB; Size = 500GB }) } }
        @{ Id = 'disco-espaco'; Caso = 'semLeitura'; Status = 'indisponivel' }
        @{ Id = 'disco-saude'; Caso = 'saudavel'; Status = 'ok'; Cim = @{ MSFT_PhysicalDisk = @([pscustomobject]@{ HealthStatus = 0; FriendlyName = 'SSD' }) } }
        @{ Id = 'disco-saude'; Caso = 'problema'; Status = 'atencao'; Texto = 'HD Velho'; Cim = @{ MSFT_PhysicalDisk = @([pscustomobject]@{ HealthStatus = 0; FriendlyName = 'SSD' }, [pscustomobject]@{ HealthStatus = 2; FriendlyName = 'HD Velho ' }) } }
        @{ Id = 'disco-saude'; Caso = 'problema'; Nota = ' (deep: wear)'; Status = 'atencao'; Profundo = $true; Agora = '^85%$'; Profunda = $true; Contador = [pscustomobject]@{ Wear = 85; Temperature = 40 }; Cim = @{ MSFT_PhysicalDisk = @([pscustomobject]@{ HealthStatus = 0; FriendlyName = 'SSD' }) } }
        @{ Id = 'disco-saude'; Caso = 'problema'; Nota = ' (deep: temperature)'; Status = 'conferir'; Profundo = $true; Resolver = 'diag.discoSaude.resolverTemperatura'; Agora = '^75 '; Profunda = $true; Contador = [pscustomobject]@{ Wear = 3; Temperature = 75 }; Cim = @{ MSFT_PhysicalDisk = @([pscustomobject]@{ HealthStatus = 0; FriendlyName = 'SSD' }) } }
        @{ Id = 'disco-saude'; Caso = 'saudavel'; Nota = ' (deep)'; Status = 'ok'; Profundo = $true; Profunda = $true; Contador = [pscustomobject]@{ Wear = 3; Temperature = 40 }; Cim = @{ MSFT_PhysicalDisk = @([pscustomobject]@{ HealthStatus = 0; FriendlyName = 'SSD' }) } }
        @{ Id = 'disco-saude'; Caso = 'saudavel'; Nota = ' (deep, without the counters)'; Status = 'ok'; Profundo = $false; Profunda = $true; Contador = $null; Cim = @{ MSFT_PhysicalDisk = @([pscustomobject]@{ HealthStatus = 0; FriendlyName = 'SSD' }) } }
        @{ Id = 'disco-saude'; Caso = 'semLeitura'; Status = 'indisponivel'; Cim = @{ MSFT_PhysicalDisk = @([pscustomobject]@{ HealthStatus = 5; FriendlyName = 'USB' }) } }
        @{ Id = 'windows-em-hd'; Caso = 'saudavel'; Status = 'ok'; Disco = 'NVMe' }
        @{ Id = 'windows-em-hd'; Caso = 'problema'; Status = 'conferir'; Disco = 'HD' }
        @{ Id = 'windows-em-hd'; Caso = 'semLeitura'; Status = 'indisponivel'; Disco = '' }
        @{ Id = 'trim'; Caso = 'saudavel'; Status = 'ok'; Disco = 'NVMe'; Ferramenta = @{ 'fsutil.exe' = "NTFS DisableDeleteNotify = 0  (Desabilitado)`r`nReFS DisableDeleteNotify = 1" } }
        @{ Id = 'trim'; Caso = 'saudavel'; Nota = ' (Windows on a hard disk)'; Status = 'ok'; Disco = 'HD' }
        @{ Id = 'trim'; Caso = 'problema'; Status = 'atencao'; Disco = 'SSD'; Ferramenta = @{ 'fsutil.exe' = "NTFS DisableDeleteNotify = 1  (Habilitado)`r`nReFS DisableDeleteNotify = 0" } }
        @{ Id = 'trim'; Caso = 'problema'; Nota = ' (type of disk not reported)'; Status = 'conferir'; Confianca = 'provavel'; Disco = ''; Ferramenta = @{ 'fsutil.exe' = 'NTFS DisableDeleteNotify = 1' } }
        @{ Id = 'trim'; Caso = 'semLeitura'; Status = 'erro'; Disco = 'SSD'; Ferramenta = @{ 'fsutil.exe' = 'x' } }
        @{ Id = 'bios-antiga'; Caso = 'saudavel'; Status = 'ok'; Cim = @{ Win32_BIOS = @([pscustomobject]@{ ReleaseDate = $agora.AddMonths(-10) }) } }
        @{ Id = 'bios-antiga'; Caso = 'problema'; Status = 'conferir'; Cim = @{ Win32_BIOS = @([pscustomobject]@{ ReleaseDate = $agora.AddYears(-4) }) } }
        @{ Id = 'bios-antiga'; Caso = 'semLeitura'; Status = 'indisponivel' }
        @{ Id = 'modo-jogo'; Caso = 'saudavel'; Nota = ' (no value: the default is on)'; Status = 'ok' }
        @{ Id = 'modo-jogo'; Caso = 'problema'; Status = 'conferir'; Reg = @{ $gb = 0 } }
        @{ Id = 'gravacao-fundo'; Caso = 'saudavel'; Status = 'ok' }
        @{ Id = 'gravacao-fundo'; Caso = 'saudavel'; Nota = ' (turned off by policy)'; Status = 'ok'; Reg = @{ "$dvr|HistoricalCaptureEnabled" = 1; 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR|AllowGameDVR' = 0 } }
        @{ Id = 'gravacao-fundo'; Caso = 'problema'; Status = 'conferir'; Confianca = 'confirmado'; Reg = @{ "$dvr|HistoricalCaptureEnabled" = 1 } }
        @{ Id = 'gravacao-fundo'; Caso = 'problema'; Nota = ' (capture only)'; Status = 'conferir'; Confianca = 'provavel'; Agora = '^Captura ligada$'; Esperado = '^Captura desligada$'; Reg = @{ 'HKCU:\System\GameConfigStore|GameDVR_Enabled' = 1 } }
        @{ Id = 'hags'; Caso = 'saudavel'; Status = 'ok'; Reg = @{ $hags = 2 } }
        @{ Id = 'hags'; Caso = 'saudavel'; Nota = ' (card without HAGS)'; Status = 'ok' }
        @{ Id = 'hags'; Caso = 'problema'; Status = 'conferir'; Reg = @{ $hags = 1 } }
        @{ Id = 'plano-energia'; Caso = 'saudavel'; Status = 'ok'; Ferramenta = @{ 'powercfg.exe' = ($plano -f '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c', 'Alto desempenho') } }
        @{ Id = 'plano-energia'; Caso = 'saudavel'; Nota = ' (balanced laptop)'; Status = 'ok'; Notebook = $true; Ferramenta = @{ 'powercfg.exe' = ($plano -f '381b4222-f694-41f0-9685-ff5bb260df2e', 'Equilibrado') } }
        @{ Id = 'plano-energia'; Caso = 'saudavel'; Nota = ' (balanced on a Ryzen 9 X3D)'; Status = 'ok'; Confianca = 'provavel'; Cpu = 'AMD Ryzen 9 7950X3D 16-Core Processor'; Ferramenta = @{ 'powercfg.exe' = ($plano -f '381b4222-f694-41f0-9685-ff5bb260df2e', 'Equilibrado') } }
        @{ Id = 'plano-energia'; Caso = 'problema'; Nota = ' (single-die X3D)'; Status = 'conferir'; Cpu = 'AMD Ryzen 7 7800X3D 8-Core Processor'; Ferramenta = @{ 'powercfg.exe' = ($plano -f '381b4222-f694-41f0-9685-ff5bb260df2e', 'Equilibrado') } }
        @{ Id = 'plano-energia'; Caso = 'problema'; Status = 'conferir'; Agora = '^Equilibrado$'; Ferramenta = @{ 'powercfg.exe' = ($plano -f '381b4222-f694-41f0-9685-ff5bb260df2e', 'Equilibrado') } }
        @{ Id = 'plano-energia'; Caso = 'problema'; Nota = ' (power saver)'; Status = 'atencao'; Ferramenta = @{ 'powercfg.exe' = ($plano -f 'a1841308-3541-4fab-bc81-f71556f20b4a', 'Economia') } }
        @{ Id = 'plano-energia'; Caso = 'semLeitura'; Status = 'erro'; Ferramenta = @{ 'powercfg.exe' = 'x' } }
        @{ Id = 'vbs-hvci'; Caso = 'saudavel'; Status = 'ok'; Cim = @{ Win32_DeviceGuard = @([pscustomobject]@{ VirtualizationBasedSecurityStatus = 0; SecurityServicesRunning = @(0) }) } }
        @{ Id = 'vbs-hvci'; Caso = 'problema'; Status = 'conferir'; Cim = @{ Win32_DeviceGuard = @([pscustomobject]@{ VirtualizationBasedSecurityStatus = 2; SecurityServicesRunning = @(1, 2) }) } }
        @{ Id = 'vbs-hvci'; Caso = 'semLeitura'; Status = 'indisponivel' }
        @{ Id = 'hpet-forcado'; Caso = 'saudavel'; Status = 'ok'; Ferramenta = @{ 'bcdedit.exe' = "identificador   {current}`r`nhypervisorlaunchtype    Off" } }
        @{ Id = 'hpet-forcado'; Caso = 'saudavel'; Nota = ' (No)'; Status = 'ok'; Ferramenta = @{ 'bcdedit.exe' = "useplatformclock        N$([char]0xE3)o" } }
        @{ Id = 'hpet-forcado'; Caso = 'problema'; Status = 'conferir'; Ferramenta = @{ 'bcdedit.exe' = "identificador   {current}`r`nuseplatformclock        Sim" } }
        @{ Id = 'apps-inicializacao'; Caso = 'saudavel'; Status = 'ok'; Agora = '3'; Inicio = @(1..3 | ForEach-Object { "App $_" }) }
        @{ Id = 'apps-inicializacao'; Caso = 'problema'; Status = 'conferir'; Agora = '12'; Inicio = @(1..12 | ForEach-Object { "App $_" }) }
        @{ Id = 'tweaks-desfeitos'; Caso = 'saudavel'; Nota = ' (nothing applied)'; Status = 'ok' }
        @{ Id = 'tweaks-desfeitos'; Caso = 'saudavel'; Status = 'ok'; Historico = @('aplicar:a', 'aplicar:b', 'desfazer:b'); Estados = @{ a = 'aplicado'; b = 'nao-aplicado' } }
        @{ Id = 'tweaks-desfeitos'; Caso = 'saudavel'; Nota = ' (a later tweak wrote the same value)'; Status = 'ok'; Historico = @('aplicar:a', 'aplicar:b'); Estados = @{ a = 'parcial'; b = 'aplicado' }; Fora = @('comum=1') }
        @{ Id = 'tweaks-desfeitos'; Caso = 'saudavel'; Nota = ' (the same, applied in the other order)'; Status = 'ok'; Historico = @('aplicar:b', 'aplicar:a'); Estados = @{ a = 'aplicado'; b = 'parcial' }; Fora = @('comum=2') }
        @{ Id = 'tweaks-desfeitos'; Caso = 'problema'; Status = 'conferir'; Historico = @('aplicar:a', 'aplicar:b', 'aplicar:c', 'aplicar:d'); Estados = @{ a = 'nao-aplicado'; b = 'parcial'; c = 'parcial'; d = 'nao-aplicado' }; Fora = @('a=1', 'comum=1', 'b=1'); Tweaks = 'a,b,d' }
        @{ Id = 'tweaks-desfeitos'; Caso = 'problema'; Nota = ' (the shared value was changed: only its owner)'; Status = 'conferir'; Historico = @('aplicar:a', 'aplicar:b'); Estados = @{ a = 'parcial'; b = 'parcial' }; Fora = @('comum=1', 'comum=2'); Tweaks = 'b' }
        @{ Id = 'driver-gpu-antigo'; Caso = 'saudavel'; Status = 'ok'; Cim = @{ Win32_VideoController = @([pscustomobject]@{ Name = 'NVIDIA GeForce RTX 3060'; PNPDeviceID = 'PCI\VEN_10DE&DEV_2503'; AdapterCompatibility = 'NVIDIA'; DriverDate = $agora.AddMonths(-1) }) } }
        @{ Id = 'driver-gpu-antigo'; Caso = 'saudavel'; Nota = ' (Intel only)'; Status = 'ok'; Cim = @{ Win32_VideoController = @([pscustomobject]@{ Name = 'Intel(R) UHD Graphics'; PNPDeviceID = 'PCI\VEN_8086&DEV_4C8B'; AdapterCompatibility = 'Intel Corporation'; DriverDate = $agora.AddYears(-3) }) } }
        @{ Id = 'driver-gpu-antigo'; Caso = 'problema'; Status = 'conferir'; Texto = 'RTX 3060'; Cim = @{ Win32_VideoController = @([pscustomobject]@{ Name = 'NVIDIA GeForce RTX 3060'; PNPDeviceID = 'PCI\VEN_10DE&DEV_2503'; AdapterCompatibility = 'NVIDIA'; DriverDate = $agora.AddMonths(-10) }) } }
        @{ Id = 'apps-desatualizados'; Caso = 'saudavel'; Status = 'ok'; Winget = @{ ExitCode = 0; TimedOut = $false; Texto = '' } }
        @{ Id = 'apps-desatualizados'; Caso = 'problema'; Status = 'conferir'; Texto = '^2 programas'; Winget = @{ ExitCode = 0; TimedOut = $false; Texto = $tabela } }
        @{ Id = 'apps-desatualizados'; Caso = 'semLeitura'; Nota = ' (time)'; Status = 'indisponivel'; Winget = @{ ExitCode = -1; TimedOut = $true; Texto = '' } }
        @{ Id = 'apps-desatualizados'; Caso = 'semLeitura'; Nota = ' (no winget)'; Status = 'indisponivel' }
        @{ Id = 'windows-update'; Caso = 'saudavel'; Status = 'ok'; Cim = @{ Win32_QuickFixEngineering = @([pscustomobject]@{ InstalledOn = $agora.AddDays(-10) }, [pscustomobject]@{ InstalledOn = $agora.AddDays(-300) }) } }
        @{ Id = 'windows-update'; Caso = 'problema'; Nota = ' (date as text)'; Status = 'conferir'; Texto = '69'; Cim = @{ Win32_QuickFixEngineering = @([pscustomobject]@{ InstalledOn = '10/16/2026' }) } }
        @{ Id = 'windows-update'; Caso = 'semLeitura'; Status = 'indisponivel' }
    )
    foreach ($c in $script:Cases) { if (-not $c.ContainsKey('Nota')) { $c.Nota = '' } }
    $root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:CheckIds = @(([System.IO.File]::ReadAllText((Join-Path $root 'config\diagnostico.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json).checagens | ForEach-Object { @{ Id = $_.id; Covered = @($script:Cases | Where-Object { $_.Id -eq $args }) } })
    foreach ($i in $script:CheckIds) { $id = $i.Id; $i.Covered = @($script:Cases | Where-Object { $_.Id -eq $id } | ForEach-Object { $_.Caso } | Select-Object -Unique) }
}

BeforeAll {
    . (Join-Path $PSScriptRoot '_CoreTestHelper.ps1')
    Register-TestSafetyMock
    foreach ($f in Get-ChildItem -LiteralPath (Join-Path $script:RepoRoot 'src\core\checks') -File -Filter *.ps1) { . $f.FullName }

    function Get-TestResult {
        param([string]$Id = 'trim', [string]$Status = 'ok', [string]$Evidencia = 'diag.trim.ok', [hashtable]$Mais = @{})
        ConvertTo-AkariCheckResult -Id $Id -Status $Status -Evidencia $Evidencia @Mais
    }
    function Get-TestReading {
        param([object[]]$Resultado, [datetime]$Data = (Get-Date), [switch]$Profunda)
        [pscustomobject]@{ Data = $Data; Profunda = [bool]$Profunda; DuracaoMs = 900; Cancelada = $false; Idioma = 'pt-BR'; Resultados = $Resultado }
    }
    function Get-TestCheck {
        # Check file in a folder of its own + its item of the manifest
        param([string]$Id, [string]$Corpo, [hashtable]$Mais = @{})
        if ($Corpo) {
            $name = Get-AkariCheckFunctionName -Id $Id
            Write-TestFile -Path (Join-Path $script:Folder ($Id + '.ps1')) -Text ('function {0} {{ param([hashtable]$Contexto) {1} }}' -f $name, $Corpo)
        }
        $h = @{ id = $Id; custo = 'rapido'; requerAdmin = $false }
        foreach ($k in $Mais.Keys) { $h[$k] = $Mais[$k] }
        [pscustomobject]$h
    }
}

Describe 'Checks' {
    BeforeAll {
        Initialize-TestCore
        $script:Now = [datetime]'2026-12-24T12:00:00'
        Mock Get-AkariInternalCimData { if ($script:Case.ContainsKey('Cim') -and $script:Case.Cim.ContainsKey($ClassName)) { $script:Case.Cim[$ClassName] } }
        Mock Get-AkariRegistryValue {
            $k = '{0}|{1}' -f $Path, $Name
            if ($script:Case.ContainsKey('Reg') -and $script:Case.Reg.ContainsKey($k)) { return [pscustomobject]@{ Existe = $true; Tipo = 'DWord'; Valor = $script:Case.Reg[$k] } }
            [pscustomobject]@{ Existe = $false; Tipo = $null; Valor = $null }
        }
        Mock Test-AkariInternalKeyExist { if ($script:Case.ContainsKey('Chaves')) { foreach ($k in $script:Case.Chaves) { if ($Path -like "*\$k") { return $true } } }; $false }
        Mock Get-AkariInternalEventRecord { if ($script:Case.ContainsKey('Eventos')) { $script:Case.Eventos } }
        Mock Get-AkariInternalSystemTool { $script:Case.Ferramenta[$Name] }
        Mock Get-AkariInternalDisplayMode { if ($script:Case.ContainsKey('Telas')) { $script:Case.Telas } }
        Mock Get-AkariInternalSystemDisk { [pscustomobject]@{ Tipo = $script:Case.Disco } }
        Mock Get-AkariInternalStartupName { if ($script:Case.ContainsKey('Inicio')) { $script:Case.Inicio } }
        Mock Get-AkariInternalWingetPath { if ($script:Case.ContainsKey('Winget')) { 'C:\x\winget.exe' } }
        Mock Invoke-AkariInternalExe { [pscustomobject]$script:Case.Winget }
        Mock Repair-WindowsImage { [pscustomobject]@{ ImageHealthState = $script:Case.Imagem } }
        Mock Get-AkariInternalDiskCounter { $script:Case.Contador }
        Mock Get-AkariHistory { if ($script:Case.ContainsKey('Historico')) { foreach ($h in $script:Case.Historico) { $p = $h.Split(':'); [pscustomobject]@{ acao = $p[0]; itens = @([pscustomobject]@{ id = $p[1]; status = 'ok' }) } } } }
        Mock Test-AkariInternalEntryMatch { -not $script:Case.ContainsKey('Fora') -or $script:Case.Fora -notcontains ('{0}={1}' -f $Entry.name, $Entry.value) }
        Mock Get-AkariTweakState { foreach ($t in $Tweak) { [pscustomobject]@{ Id = $t.id; Estado = $script:Case.Estados[$t.id]; OpcaoAtiva = $null } } }
    }

    It '<Id>: <Caso><Nota> -> <Status>' -ForEach $script:Cases {
        $script:Case = $_
        # 'a' and 'b' write the same value ('comum')
        $entrada = { param($Name, $Value) [pscustomobject]@{ path = 'HKCU:\Software\X'; name = $Name; type = 'DWord'; value = $Value } }
        $ctx = @{
            SystemInfo = [pscustomobject]@{ Notebook = $script:Case.ContainsKey('Notebook'); CpuNome = [string]$script:Case['Cpu'] }; Profunda = $script:Case.ContainsKey('Profunda'); Agora = $script:Now
            Tweaks = @(
                [pscustomobject]@{ id = 'a'; tipo = 'registry'; reversivel = $true; registry = @((& $entrada 'a' 1), (& $entrada 'comum' 1)) }
                [pscustomobject]@{ id = 'b'; tipo = 'registry'; reversivel = $true; registry = @((& $entrada 'b' 1), (& $entrada 'Comum' 2)) }
                [pscustomobject]@{ id = 'c'; tipo = 'ps1'; reversivel = $true }
                [pscustomobject]@{ id = 'd'; tipo = 'ps1'; reversivel = $true }
            )
        }
        $r = @(& (Get-AkariCheckFunctionName -Id $Id) -Contexto $ctx)
        $r.Count | Should -Be 1
        $r[0].Id | Should -Be $Id
        $r[0].Status | Should -Be $Status
        $line = Get-AkariCheckEvidence -Resultado $r[0]
        $line | Should -Not -BeNullOrEmpty
        $line | Should -Not -Match '^diag\.|\{\d\}'
        if ($Caso -eq 'problema') {
            $r[0].Agora | Should -Not -BeNullOrEmpty
            # Memory integrity is only information: there is no expected value
            if ($Id -ne 'vbs-hvci') { $r[0].Esperado | Should -Not -BeNullOrEmpty }
        }
        if ($script:Case.ContainsKey('Texto')) { $line | Should -Match $script:Case.Texto }
        if ($script:Case.ContainsKey('Agora')) { $r[0].Agora | Should -Match $script:Case.Agora }
        if ($script:Case.ContainsKey('Esperado')) { $r[0].Esperado | Should -Match $script:Case.Esperado }
        if ($script:Case.ContainsKey('Confianca')) { $r[0].Confianca | Should -Be $script:Case.Confianca }
        if ($script:Case.ContainsKey('Tweaks')) { @($r[0].Tweaks) -join ',' | Should -Be $script:Case.Tweaks }
        if ($script:Case.ContainsKey('Profundo')) { $r[0].Profundo | Should -Be $script:Case.Profundo }
        $r[0].Resolver | Should -Be ([string]$script:Case['Resolver'])
        if ($r[0].Resolver) { Get-AkariText -Key $r[0].Resolver | Should -Not -Be $r[0].Resolver }
    }

    It '<Id> has a healthy and a problem case in this file' -ForEach $script:CheckIds {
        $Covered | Should -Contain 'saudavel'
        $Covered | Should -Contain 'problema'
    }

    It 'winget failing is an error, not "nothing to update"' {
        $script:Case = @{ Winget = @{ ExitCode = 5; TimedOut = $false; Texto = '' } }
        { Test-AkariAppsDesatualizadosCheck -Contexto @{} } | Should -Throw '*0x00000005*'
    }

    It 'the check files only read: no command that writes, starts or stops anything' {
        $allowed = @('Repair-WindowsImage')
        $bad = foreach ($f in Get-ChildItem -LiteralPath (Join-Path $script:RepoRoot 'src\core\checks') -File -Filter *.ps1) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$null)
            foreach ($c in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)) {
                $n = [string]$c.GetCommandName()
                if ($n -match '^(Set|New|Remove|Clear|Start|Stop|Restart|Enable|Disable|Add|Install|Uninstall|Update|Repair|Out|Export|Import|Rename|Move|Copy|Write)-' -and $allowed -notcontains $n -and $n -ne 'Set-StrictMode') { '{0}: {1}' -f $f.Name, $n }
            }
        }
        @($bad) -join '; ' | Should -BeNullOrEmpty
        # The one DISM command is -CheckHealth: it only reads the flag
        [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'src\core\checks\integridade.ps1')) | Should -Match 'Repair-WindowsImage -Online -CheckHealth -ErrorAction Stop'
    }
}

Describe 'Shared sources' {
    BeforeAll { Initialize-TestCore }

    It 'reads the highest speed of the driver options' {
        Get-AkariInternalWiredSpeed -Opcoes @('Auto', '10 Mbps Half', '100 Mbps Full Duplex', '1.0 Gbps Full Duplex') | Should -Be 1000
        Get-AkariInternalWiredSpeed -Opcoes @('2,5 Gbps Full Duplex') | Should -Be 2500
        Get-AkariInternalWiredSpeed -Opcoes @('Auto') | Should -Be 0
        Get-AkariInternalWiredSpeed -Opcoes $null | Should -Be 0
    }

    It 'memory speed in MT/s: configured <Cfg>, rated <Nom>, type <Tipo> -> <Esperado>' -ForEach @(
        @{ Cfg = 2133; Nom = 3200; Tipo = 26; Esperado = '2133/3200' }
        @{ Cfg = 1067; Nom = 2133; Tipo = 26; Esperado = '2133/2133' }
        @{ Cfg = 1600; Nom = 3200; Tipo = 26; Esperado = '3200/3200' }
        @{ Cfg = 1333; Nom = 3600; Tipo = 26; Esperado = '2666/3600' }
        @{ Cfg = 2400; Nom = 6000; Tipo = 34; Esperado = '4800/6000' }
        @{ Cfg = 800; Nom = 1600; Tipo = $null; Esperado = '1600/1600' }
        @{ Cfg = $null; Nom = 3200; Tipo = 26; Esperado = '0/3200' }
        @{ Cfg = 0; Nom = $null; Tipo = 0; Esperado = '0/0' }
    ) {
        $v = Get-AkariInternalRamSpeed -Module ([pscustomobject]@{ ConfiguredClockSpeed = $Cfg; Speed = $Nom; SMBIOSMemoryType = $Tipo })
        '{0}/{1}' -f $v.Configurado, $v.Nominal | Should -Be $Esperado
    }

    It 'type of the system disk: bus <Bus>, media <Media> -> <Tipo> (names once the Storage module is loaded)' -ForEach @(
        @{ Bus = 17; Media = 4; Tipo = 'NVMe' }
        @{ Bus = 'NVMe'; Media = 'SSD'; Tipo = 'NVMe' }
        @{ Bus = 11; Media = 4; Tipo = 'SSD' }
        @{ Bus = 'SATA'; Media = 'SSD'; Tipo = 'SSD' }
        @{ Bus = 'SATA'; Media = 'HDD'; Tipo = 'HD' }
        @{ Bus = 11; Media = 3; Tipo = 'HD' }
        @{ Bus = 8; Media = 0; Tipo = $null }
        @{ Bus = 'RAID'; Media = 'Unspecified'; Tipo = $null }
    ) {
        $script:Disk = [pscustomobject]@{ DeviceId = '0'; BusType = $Bus; MediaType = $Media; FriendlyName = 'X'; Size = 500GB }
        Mock Get-AkariInternalCimData {
            switch ($ClassName) { 'MSFT_Partition' { [pscustomobject]@{ DriveLetter = 'C'; DiskNumber = 0 } } 'MSFT_PhysicalDisk' { $script:Disk } }
        }
        (Get-AkariInternalSystemDisk -Drive 'C:').Tipo | Should -Be $Tipo
    }

    It 'lists the values that a tweak writes, also from a .reg file' {
        Mock Resolve-AkariAssetPath { 'C:\x.reg' }
        Mock Get-AkariInternalRegFile { [pscustomobject]@{ Entradas = @([pscustomobject]@{ path = 'HKCU:\Software\X'; name = 'Um' }); ChavesRemovidas = @() } }
        @(Get-AkariInternalTweakEntry -Tweak ([pscustomobject]@{ tipo = 'regfile'; arquivo = 'x.reg' })) -join ',' | Should -Be 'hkcu:\software\x|um'
        @(Get-AkariInternalTweakEntry -Tweak ([pscustomobject]@{ tipo = 'service' })).Count | Should -Be 0
    }

    It 'writes a link speed for people' {
        Format-AkariInternalLinkSpeed -Mbps 100 | Should -Be '100 Mbps'
        Format-AkariInternalLinkSpeed -Mbps 1000 | Should -Be '1 Gbps'
        Format-AkariInternalLinkSpeed -Mbps 2500 | Should -Be '2,5 Gbps'
    }

    It 'a startup entry turned off in the Task Manager does not count' {
        # Values in the format of the manifest, as Get-AkariRegistryValue returns them
        Mock Get-AkariRegistryValue { if ($Name -eq 'Off') { [pscustomobject]@{ Existe = $true; Tipo = 'Binary'; Valor = '03,00,00,00' } } elseif ($Name -eq 'On') { [pscustomobject]@{ Existe = $true; Tipo = 'Binary'; Valor = '02,00,00,00' } } else { [pscustomobject]@{ Existe = $false; Tipo = $null; Valor = $null } } }
        Test-AkariInternalStartupOff -Name 'Off' -Path @('HKCU:\x') | Should -BeTrue
        Test-AkariInternalStartupOff -Name 'On' -Path @('HKCU:\x') | Should -BeFalse
        Test-AkariInternalStartupOff -Name 'New' -Path @('HKCU:\x') | Should -BeFalse
    }

    It 'lists the names of a Run key without the ones turned off' {
        Reset-TestKey
        try {
            [void](New-ItemProperty -Path $script:TestKey -Name 'Ligado' -Value 'x')
            [void](New-ItemProperty -Path $script:TestKey -Name 'Desligado' -Value 'x')
            [void](New-Item -Path "$script:TestKey\Aprovado" -Force)
            [void](New-ItemProperty -Path "$script:TestKey\Aprovado" -Name 'Desligado' -PropertyType Binary -Value ([byte[]]@(3, 0, 0, 0)))
            @(Get-AkariInternalStartupName -Path $script:TestKey -ApprovedPath "$script:TestKey\Aprovado") -join ',' | Should -Be 'Ligado'
            @(Get-AkariInternalStartupName -Path "$script:TestKey\NaoExiste" -ApprovedPath "$script:TestKey\Aprovado").Count | Should -Be 0
        } finally { Remove-TestKey }
    }

    It 'no event is an empty list; any other failure is an error' {
        Mock Get-WinEvent { throw [System.Exception]::new('provider down') }
        { Get-AkariInternalEventRecord -Filter @{ LogName = 'System' } } | Should -Throw '*provider down*'
        Mock Get-WinEvent { Write-Error -Message 'none' -ErrorId 'NoMatchingEventsFound' -ErrorAction Stop }
        @(Get-AkariInternalEventRecord -Filter @{ LogName = 'System' }).Count | Should -Be 0
    }

    It 'a system tool that fails is an error' {
        Mock Invoke-AkariInternalNative { [pscustomobject]@{ ExitCode = 1; Output = 'access denied' } }
        { Get-AkariInternalSystemTool -Name fsutil.exe -ArgumentList @('x') } | Should -Throw '*exit code 1*'
    }
}

Describe 'Invoke-AkariDiagnostico' {
    BeforeAll {
        Initialize-TestCore
        $script:Folder = Join-Path $TestDrive 'checks'
        $script:Ok = "ConvertTo-AkariCheckResult -Id '{0}' -Status ok -Evidencia 'diag.trim.ok'"
        $script:Ctx = @{ SystemInfo = [pscustomobject]@{ Notebook = $false }; Tweaks = @() }
        Mock Get-AkariRuntime { [pscustomobject]@{ DryRun = $true; NoElevate = $true; Admin = $false } }
    }

    It 'runs the checks in parallel, answers in manifest order and says why one could not be read' {
        $checks = @(
            (Get-TestCheck -Id 'lenta' -Corpo 'Start-Sleep -Seconds 20' -Mais @{ timeoutSeg = 1 })
            (Get-TestCheck -Id 'boa' -Corpo ($script:Ok -f 'boa'))
            (Get-TestCheck -Id 'sem-cmdlet' -Corpo 'Get-CoisaQueNaoExiste')
            (Get-TestCheck -Id 'quebrada' -Corpo 'throw "boom"')
            (Get-TestCheck -Id 'negada' -Corpo 'throw [System.UnauthorizedAccessException]::new("no")')
            (Get-TestCheck -Id 'vazia' -Corpo '$null = $Contexto')
            (Get-TestCheck -Id 'so-admin' -Corpo ($script:Ok -f 'so-admin') -Mais @{ requerAdmin = $true })
            (Get-TestCheck -Id 'sem-arquivo')
            (Get-TestCheck -Id 'funda' -Corpo ($script:Ok -f 'funda') -Mais @{ custo = 'profundo' })
        )
        $w = [System.Diagnostics.Stopwatch]::StartNew()
        $l = Invoke-AkariDiagnostico -Check $checks -Contexto $script:Ctx -CheckRoot $script:Folder
        $w.Elapsed.TotalSeconds | Should -BeLessThan 15 -Because 'a stuck check never holds the reading'
        @($l.Resultados | ForEach-Object { $_.Id }) -join ',' | Should -Be 'lenta,boa,sem-cmdlet,quebrada,negada,vazia,so-admin,sem-arquivo'
        @($l.Resultados | ForEach-Object { $_.Status }) -join ',' | Should -Be 'indisponivel,ok,indisponivel,erro,indisponivel,erro,indisponivel,indisponivel'
        @($l.Resultados | Where-Object { $_.Id -ne 'boa' } | ForEach-Object { $_.Dados.motivo }) -join ',' | Should -Be 'tempo,ausente,erro,admin,erro,admin,ausente'
        ($l.Resultados | Where-Object { $_.Id -eq 'quebrada' }).Dados.detalhe | Should -Be 'boom'
        $l.Cancelada | Should -BeFalse
        $l.Profunda | Should -BeFalse
    }

    It 'the deep reading adds the slow checks and tells them that it is deep' {
        $l = Invoke-AkariDiagnostico -Profunda -Contexto $script:Ctx -CheckRoot $script:Folder -Check @(Get-TestCheck -Id 'funda2' -Corpo "ConvertTo-AkariCheckResult -Id 'funda2' -Status ok -Evidencia 'diag.trim.ok' -Agora ([string]`$Contexto.Profunda)" -Mais @{ custo = 'profundo' })
        $l.Profunda | Should -BeTrue
        $l.Idioma | Should -Be 'pt-BR'
        $l.Resultados[0].Agora | Should -Be 'True'
        $l.Resultados[0].Profundo | Should -BeTrue -Because 'the engine marks the answers of a deep check'
    }

    It 'the deep reading waits longer for each check: a sleeping disk takes long to answer' {
        $check = @(Get-TestCheck -Id 'disco-dormindo' -Corpo ('Start-Sleep -Seconds 2; ' + ($script:Ok -f 'disco-dormindo')) -Mais @{ timeoutSeg = 1 })
        (Invoke-AkariDiagnostico -Contexto $script:Ctx -CheckRoot $script:Folder -Check $check).Resultados[0].Status | Should -Be 'indisponivel'
        $l = Invoke-AkariDiagnostico -Profunda -Contexto $script:Ctx -CheckRoot $script:Folder -Check $check
        $l.Resultados[0].Status | Should -Be 'ok'
        $l.Resultados[0].Profundo | Should -BeFalse
    }

    It 'the whole reading has a limit too' {
        $checks = 1..6 | ForEach-Object { Get-TestCheck -Id "fila$_" -Corpo 'Start-Sleep -Seconds 20' -Mais @{ timeoutSeg = 15 } }
        $w = [System.Diagnostics.Stopwatch]::StartNew()
        $l = Invoke-AkariDiagnostico -Check $checks -Contexto $script:Ctx -CheckRoot $script:Folder -OrcamentoSegundos 1
        $w.Elapsed.TotalSeconds | Should -BeLessThan 10
        @($l.Resultados).Count | Should -Be 6
        @($l.Resultados | Where-Object { $_.Dados.motivo -ne 'tempo' }).Count | Should -Be 0
    }

    It 'sends the progress and stops when it is canceled' {
        $script:Seen = [System.Collections.Generic.List[object]]::new()
        Mock Send-AkariAsyncProgress { $script:Seen.Add($Data) }
        Mock Test-AkariAsyncCancel { $false }
        $job = [pscustomobject]@{ Id = 'x' }
        $checks = @((Get-TestCheck -Id 'p1' -Corpo ($script:Ok -f 'p1')), (Get-TestCheck -Id 'p2' -Corpo ($script:Ok -f 'p2')))
        $null = Invoke-AkariDiagnostico -Check $checks -Contexto $script:Ctx -CheckRoot $script:Folder -Job $job
        @($script:Seen | ForEach-Object { '{0}/{1}' -f $_.Feitas, $_.Total }) -join ',' | Should -Be '1/2,2/2'
        Mock Test-AkariAsyncCancel { $true }
        $l = Invoke-AkariDiagnostico -Check $checks -Contexto $script:Ctx -CheckRoot $script:Folder -Job $job
        $l.Cancelada | Should -BeTrue
        @($l.Resultados).Count | Should -Be 0
    }
}

Describe 'Saved readings' {
    BeforeEach { Initialize-TestCore }

    It 'marks what is new, solved or the same; a check without an answer keeps the last one' {
        $a = Compare-AkariDiagnostico -Leitura (Get-TestReading -Resultado @((Get-TestResult -Id 'a' -Status atencao), (Get-TestResult -Id 'b'), (Get-TestResult -Id 'c' -Status conferir), (Get-TestResult -Id 'd' -Status conferir))) -Anterior $null
        $a.Primeira | Should -BeTrue
        @($a.Resultados | ForEach-Object { $_.Mudanca }) -join ',' | Should -Be ',,,'
        $b = Compare-AkariDiagnostico -Leitura (Get-TestReading -Resultado @((Get-TestResult -Id 'a'), (Get-TestResult -Id 'b' -Status conferir), (Get-TestResult -Id 'c' -Status atencao), (Get-TestResult -Id 'd' -Status indisponivel))) -Anterior $a
        $b.Primeira | Should -BeFalse
        @($b.Resultados | ForEach-Object { $_.Mudanca }) -join ',' | Should -Be 'resolvido,novo,igual,'
        $c = Compare-AkariDiagnostico -Leitura (Get-TestReading -Resultado @(Get-TestResult -Id 'd')) -Anterior $b
        $c.Resultados[0].Mudanca | Should -Be 'resolvido'
    }

    It 'a finding of the deep reading stays, with its date, until the next deep reading' {
        $dia = [datetime]'2026-12-20T10:00:00'
        $gasto = { Get-TestResult -Id 'disco-saude' -Status atencao -Evidencia 'diag.discoSaude.desgaste' -Mais @{ Argumentos = @(85); Agora = '85%'; Profundo = $true } }
        $deep = Get-TestReading -Profunda -Data $dia -Resultado @((& $gasto), (Get-TestResult -Id 'integridade' -Status atencao -Evidencia 'diag.integridade.evidencia' -Mais @{ Profundo = $true }), (Get-TestResult -Id 'trim'))
        $null = Save-AkariDiagnostico -Leitura (Compare-AkariDiagnostico -Leitura $deep -Anterior $null)
        @($deep.Resultados | Where-Object { $null -ne $_.LidoEm }).Count | Should -Be 0 -Because 'they were read just now'

        # Quick: the disk only says that it is healthy and the Windows files are not checked
        foreach ($i in 1..2) {
            $q = Compare-AkariDiagnostico -Leitura (Get-TestReading -Data $dia.AddDays($i) -Resultado @((Get-TestResult -Id 'disco-saude' -Evidencia 'diag.discoSaude.ok' -Mais @{ Contagem = 1 }), (Get-TestResult -Id 'trim'))) -Anterior (Get-AkariDiagnostico)
            @($q.Resultados | ForEach-Object { '{0}:{1}:{2}' -f $_.Id, $_.Status, $_.Mudanca }) -join ',' | Should -Be 'disco-saude:atencao:igual,trim:ok:igual,integridade:atencao:igual'
            $q.Resultados[0].LidoEm | Should -Be $dia
            Get-AkariCheckEvidence -Resultado $q.Resultados[0] | Should -Match '85%.*\(.* de 20/12.*\)$'
            $file = Save-AkariDiagnostico -Leitura $q
            @(Get-TestSchemaError -File $file -Schema 'diagnostico-leitura.schema.json') -join '; ' | Should -BeNullOrEmpty
        }

        # A problem seen now comes first, and the one of the deep reading is not forgotten
        $q = Compare-AkariDiagnostico -Leitura (Get-TestReading -Resultado @(Get-TestResult -Id 'disco-saude' -Status atencao -Evidencia 'diag.discoSaude.evidencia' -Mais @{ Argumentos = @('X') })) -Anterior (Get-AkariDiagnostico)
        $q.Resultados[0].Evidencia | Should -Be 'diag.discoSaude.evidencia'
        @($q.Profundos | ForEach-Object { $_.Id }) -join ',' | Should -Be 'disco-saude,integridade'

        # Deep again: without an answer it stays, with an answer it changes
        $d = Compare-AkariDiagnostico -Leitura (Get-TestReading -Profunda -Resultado @((Get-TestResult -Id 'disco-saude' -Mais @{ Profundo = $true }), (ConvertTo-AkariInternalUnavailable -Id 'integridade' -Motivo tempo))) -Anterior $q
        @($d.Resultados | ForEach-Object { '{0}:{1}:{2}' -f $_.Id, $_.Status, $_.Mudanca }) -join ',' | Should -Be 'disco-saude:ok:resolvido,integridade:atencao:igual'
        @($d.Profundos | ForEach-Object { $_.Id }) -join ',' | Should -Be 'integridade'
        $d.Resultados[1].LidoEm | Should -Be $dia
    }

    It 'a reading is out of date after an action, also of a previous session, or in another language' {
        $l = Get-TestReading -Resultado @() -Data ([datetime]'2026-12-24T14:00:00')
        $script:Entry = $null
        Mock Get-AkariHistory { $script:Entry }
        Test-AkariDiagnosticoStale -Leitura $l | Should -BeFalse
        $script:Entry = [pscustomobject]@{ data = ([datetime]'2026-12-24T13:59:00').ToString('o') }
        Test-AkariDiagnosticoStale -Leitura $l | Should -BeFalse
        $script:Entry = [pscustomobject]@{ data = ([datetime]'2026-12-24T14:00:05').ToString('o') }
        Test-AkariDiagnosticoStale -Leitura $l | Should -BeTrue
        $script:Entry = $null
        $l.Idioma = 'en'
        Test-AkariDiagnosticoStale -Leitura $l | Should -BeTrue
    }

    It 'saves a reading that follows the schema and reads it back with its data' {
        $r = @(
            (Get-TestResult -Id 'drivers-erro' -Status atencao -Evidencia 'diag.driversErro.evidencia' -Mais @{ Contagem = 2; Argumentos = @(2, 'A, B'); Agora = '2 com erro'; Esperado = '0'; Dados = @{ quantidade = 2; nomes = [string[]]@('A', 'B') } })
            (Get-TestResult -Id 'tweaks-desfeitos' -Status conferir -Mais @{ Tweaks = @('x', 'y'); Confianca = 'provavel'; Resolver = 'diag.ramXmp.resolverNotebook' })
            (ConvertTo-AkariInternalUnavailable -Id 'trim' -Motivo tempo)
        )
        $file = Save-AkariDiagnostico -Leitura (Compare-AkariDiagnostico -Leitura (Get-TestReading -Resultado $r -Data ([datetime]'2026-12-24T14:02:10')) -Anterior $null)
        Split-Path -Leaf $file | Should -Be '2026-12-24_1402.json'
        @(Get-TestSchemaError -File $file -Schema 'diagnostico-leitura.schema.json') -join '; ' | Should -BeNullOrEmpty
        $l = Get-AkariDiagnostico
        $l.Data | Should -Be ([datetime]'2026-12-24T14:02:10')
        $l.Primeira | Should -BeTrue
        Get-AkariCheckEvidence -Resultado $l.Resultados[0] | Should -Be '2 dispositivos com erro: A, B'
        @($l.Resultados[0].Dados.nomes) -join ',' | Should -Be 'A,B'
        @($l.Resultados[1].Tweaks) -join ',' | Should -Be 'x,y'
        $l.Resultados[1].Resolver | Should -Be 'diag.ramXmp.resolverNotebook'
        $l.Idioma | Should -Be 'pt-BR'
        @($l.Profundos).Count | Should -Be 0
        $l.Ultimos.Count | Should -Be 2
        $s = Get-AkariDiagnosticoResumo -Resultado $l.Resultados
        '{0},{1},{2},{3},{4}' -f $s.Atencao, $s.Conferir, $s.Ok, $s.SemLeitura, $s.Total | Should -Be '1,1,0,1,3'
    }

    It 'keeps the last 30, never overwrites one and saves in the simulation too' {
        Initialize-TestCore -DryRun
        $t = [datetime]'2026-01-01T10:00:00'
        foreach ($i in 0..32) { $null = Save-AkariDiagnostico -Leitura (Compare-AkariDiagnostico -Leitura (Get-TestReading -Resultado @(Get-TestResult) -Data $t.AddMinutes($i)) -Anterior $null) }
        $files = @(Get-AkariDiagnosticoFile)
        $files.Count | Should -Be 30
        $files[0].Name | Should -Be '2026-01-01_1003.json'
        $again = 1..2 | ForEach-Object { Split-Path -Leaf (Save-AkariDiagnostico -Leitura (Compare-AkariDiagnostico -Leitura (Get-TestReading -Resultado @(Get-TestResult) -Data $t.AddMinutes(32)) -Anterior $null)) }
        $again -join ',' | Should -Be '2026-01-01_103200.json,2026-01-01_103200-2.json'
        Save-AkariDiagnostico -Leitura (Get-TestReading -Resultado @(Get-TestResult)) -WhatIf | Should -BeNullOrEmpty
        @(Get-AkariDiagnosticoFile).Count | Should -Be 30
    }

    It 'without readings there is no last one, and a broken file is skipped with a warning' {
        Get-AkariDiagnostico | Should -BeNullOrEmpty
        $null = Save-AkariDiagnostico -Leitura (Compare-AkariDiagnostico -Leitura (Get-TestReading -Resultado @(Get-TestResult -Id 'boa') -Data ([datetime]'2026-01-01T10:00:00')) -Anterior $null)
        Write-TestFile -Path (Join-Path (Get-AkariPath -Name Diagnosticos) '2026-01-02_1000.json') -Text '{ broken'
        Write-TestFile -Path (Join-Path (Get-AkariPath -Name Diagnosticos) 'anotacao.json') -Text '{}'
        (Get-AkariDiagnostico).Resultados[0].Id | Should -Be 'boa'
        @(Get-TestLogLine | Where-Object { $_ -match 'AVISO.*2026-01-02_1000\.json' }).Count | Should -Be 1
    }

    It 'the folder is only created with the first reading' {
        Test-Path -LiteralPath (Get-AkariPath -Name Diagnosticos) | Should -BeFalse
    }
}

Describe 'Links to tweaks' {
    It 'offers the visible tweaks of the finding, and nothing when there is no problem' {
        $tweaks = @([pscustomobject]@{ id = 'a'; Visivel = $true }, [pscustomobject]@{ id = 'b'; Visivel = $false }, [pscustomobject]@{ id = 'c' }, [pscustomobject]@{ id = 'd' })
        $check = [pscustomobject]@{ tweaks = @('c', 'a', 'b') }
        @(Get-AkariDiagnosticoTweak -Check $check -Resultado (Get-TestResult -Status conferir -Mais @{ Tweaks = @('d') }) -Tweak $tweaks | ForEach-Object { $_.id }) -join ',' | Should -Be 'a,c,d'
        @(Get-AkariDiagnosticoTweak -Check $check -Resultado (Get-TestResult) -Tweak $tweaks).Count | Should -Be 0
    }

    It 'only recommends low risk and reversible tweaks that are not experimental or advanced' {
        Test-AkariDiagnosticoRecomendado -Tweak ([pscustomobject]@{ risco = 'baixo'; reversivel = $true }) | Should -BeTrue
        Test-AkariDiagnosticoRecomendado -Tweak ([pscustomobject]@{ risco = 'medio'; reversivel = $true }) | Should -BeFalse
        Test-AkariDiagnosticoRecomendado -Tweak ([pscustomobject]@{ risco = 'alto'; reversivel = $true }) | Should -BeFalse
        Test-AkariDiagnosticoRecomendado -Tweak ([pscustomobject]@{ risco = 'baixo'; reversivel = $false }) | Should -BeFalse
        Test-AkariDiagnosticoRecomendado -Tweak ([pscustomobject]@{ risco = 'baixo'; reversivel = $true; experimental = $true }) | Should -BeFalse
        Test-AkariDiagnosticoRecomendado -Tweak ([pscustomobject]@{ risco = 'baixo'; reversivel = $true; avancado = $true }) | Should -BeFalse
    }
}

Describe 'Report' {
    BeforeAll {
        Initialize-TestCore
        $script:Checks = @([pscustomobject]@{ id = 'trim'; titulo = 'diag.trim.titulo' }, [pscustomobject]@{ id = 'drivers-erro'; titulo = 'diag.driversErro.titulo' })
        $script:Sys = [pscustomobject]@{ WindowsNome = 'Windows 11 Pro'; DisplayVersion = '24H2'; Build = 26100; CpuNome = 'AMD Ryzen 5 5600'; Gpus = @([pscustomobject]@{ Nome = 'NVIDIA GeForce RTX 3060' }); RamGB = 16; RamTipo = 'DDR4'; RamMTs = 3200 }
    }

    It 'removes user, computer, folders, SID, e-mail, MAC, IPv4 and IPv6' {
        $user = [Environment]::UserName
        $pc = [Environment]::MachineName
        $dirty = "C:\Users\$user\Desktop; $pc\$user; S-1-5-21-1-2-3-1001; pessoa@example.com; 00-1A-2B-3C-4D-5E; 00:1a:2b:3c:4d:5e; 192.168.0.12; fe80::1c2d:3e4f:5a6b:7c8d"
        $clean = Protect-AkariReportText -Text $dirty
        foreach ($bad in $user, $pc, 'S-1-5', 'example.com', '1A-2B', '1a:2b', '192.168', 'fe80') { $clean | Should -Not -Match ([regex]::Escape($bad)) }
        Protect-AkariReportText -Text '10.0.26100 build, 12:45, 3200 MT/s' | Should -Be '10.0.26100 build, 12:45, 3200 MT/s'
    }

    It 'has the versions, the parts and Agora -> Esperado of each finding, without personal data' {
        $res = @(
            (Get-TestResult -Status atencao -Mais @{ Agora = 'Desligado'; Esperado = 'Ligado' })
            (Get-TestResult -Id 'drivers-erro' -Status conferir -Mais @{ Agora = 'Fone de ' + [Environment]::UserName; Confianca = 'provavel' })
        )
        $t = Format-AkariDiagnosticoReport -Leitura (Get-TestReading -Resultado $res) -Check $script:Checks -SystemInfo $script:Sys
        foreach ($part in 'Windows 11 Pro 24H2 (build 26100)', 'AMD Ryzen 5 5600', 'NVIDIA GeForce RTX 3060', '16 GB DDR4 3200 MT/s', ('Desligado {0} Ligado' -f [char]0x2192)) { $t | Should -Match ([regex]::Escape($part)) }
        $t | Should -Match '\(prov.vel\)'
        # The first line has the name of the app, which can also be the name of a user
        $body = $t.Substring($t.IndexOf("`n"))
        foreach ($bad in [Environment]::UserName, [Environment]::MachineName) { $body | Should -Not -Match ('(?i)(?<![\p{L}\p{N}])' + [regex]::Escape($bad) + '(?![\p{L}\p{N}])') }
    }

    It 'says when nothing was found, and never calls a check without an answer healthy' {
        $nada = [regex]::Escape((Get-AkariText -Key 'diag.relatorio.semAchados'))
        Format-AkariDiagnosticoReport -Leitura (Get-TestReading -Resultado @(Get-TestResult)) -Check $script:Checks -SystemInfo $null | Should -Match $nada
        $mudo = ConvertTo-AkariInternalUnavailable -Id 'drivers-erro' -Motivo erro
        $t = Format-AkariDiagnosticoReport -Leitura (Get-TestReading -Resultado @((Get-TestResult), $mudo)) -Check $script:Checks -SystemInfo $null
        $t | Should -Not -Match $nada
        $t | Should -Match ([regex]::Escape((Get-AkariText -Key 'diag.relatorio.semAchadosParcial')))
        $t | Should -Match ('\*\*Sem leitura\*\* \(1\): ' + [regex]::Escape((Get-AkariText -Key 'diag.driversErro.titulo')) + '$')
        $t = Format-AkariDiagnosticoReport -Leitura (Get-TestReading -Resultado @($mudo)) -Check $script:Checks -SystemInfo $null
        $t | Should -Match ([regex]::Escape((Get-AkariText -Key 'diag.relatorio.semResposta')))
    }

    It 'dates a finding that came from an older deep reading' {
        $r = Get-TestResult -Status atencao -Mais @{ Agora = '85%'; Esperado = 'Abaixo de 80%' }
        $r.LidoEm = [datetime]'2026-12-20T10:00:00'
        Format-AkariDiagnosticoReport -Leitura (Get-TestReading -Resultado @($r)) -Check $script:Checks -SystemInfo $null | Should -Match '85%.*80% \(.* de 20/12.*\)$'
    }
}

Describe 'Guides' {
    BeforeAll {
        Initialize-TestCore
        $script:Guides = Join-Path $script:RepoRoot 'config\guias'
    }

    It '<_> has the same steps in both languages' -ForEach @('bios-xmp', 'cabo-rede', 'monitor-hz', 'canal-duplo') {
        $pt = Read-AkariGuia -Id $_ -Root $script:Guides
        Mock Get-AkariLanguage { 'en' }
        $en = Read-AkariGuia -Id $_ -Root $script:Guides
        foreach ($g in $pt, $en) {
            $g.Titulo | Should -Not -BeNullOrEmpty
            $g.Intro | Should -Not -BeNullOrEmpty
            @($g.Passos).Count | Should -BeGreaterThan 3
            @($g.Passos | Where-Object { -not $_.Titulo -or -not $_.Texto }).Count | Should -Be 0
        }
        @($en.Passos).Count | Should -Be @($pt.Passos).Count
        $en.Titulo | Should -Not -Be $pt.Titulo
    }

    It 'joins lines, keeps paragraphs and lists, and falls back to pt-BR' {
        Write-TestFile -Path (Join-Path $TestDrive 'guias\x.md') -Text "# T`r`n`r`nUma`r`nlinha.`r`n`r`n## Passo`r`n`r`nA **b**`r`nc`r`n`r`n- um`r`n- dois`r`n"
        Mock Get-AkariLanguage { 'en' }
        $g = Read-AkariGuia -Id 'x' -Root (Join-Path $TestDrive 'guias')
        $g.Intro | Should -Be 'Uma linha.'
        $g.Passos[0].Numero | Should -Be 1
        $g.Passos[0].Texto | Should -Be ("A b c`n{0} um`n{0} dois" -f [char]0x2022)
    }

    It 'an unknown guide is $null and a path is not an id' {
        Read-AkariGuia -Id 'nao-existe' -Root $script:Guides | Should -BeNullOrEmpty
        { Read-AkariGuia -Id '..\tweaks' -Root $script:Guides } | Should -Throw
    }
}
