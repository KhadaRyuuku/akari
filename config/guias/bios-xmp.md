# Ligar o XMP ou EXPO na BIOS

A memória veio com um perfil mais rápido que o padrão, chamado XMP (Intel) ou EXPO (AMD). Ele só liga na BIOS, que é a tela de configuração da placa-mãe. O Akari não mexe nela.

## Antes de começar

Salve tudo e abra este guia no celular, porque o PC vai reiniciar.
Se o disco usa BitLocker, guarde a chave de recuperação: uma mudança na BIOS pode fazer o Windows pedir por ela. A chave fica na sua conta Microsoft, em aka.ms/myrecoverykey.

## Entre na BIOS

Reinicie e aperte Del ou F2 várias vezes assim que a tela acender.
Se não der tempo, use o Windows: Configurações, Recuperação, Inicialização avançada, Reiniciar agora. Depois Solução de problemas, Opções avançadas, Configurações de firmware UEFI.

## Ache o perfil da memória

O nome muda com a marca da placa-mãe:

- ASUS: Ai Overclock Tuner, com XMP, DOCP ou EXPO
- MSI: XMP, A-XMP ou EXPO na tela inicial
- Gigabyte: Extreme Memory Profile (X.M.P.) ou EXPO
- ASRock: Load XMP Setting ou EXPO

Se não achar, a BIOS pode não ter a opção. É comum em notebook e em PC de marca.

## Ligue o perfil 1 e salve

Escolha o primeiro perfil e não mude mais nada. Aperte F10 pra salvar e reiniciar.
A primeira vez pode demorar alguns minutos com a tela preta, porque a placa-mãe está testando a memória. Espere.

## Confira no Akari

Abra o Diagnóstico e use Analisar agora. A velocidade da memória deve aparecer igual à do perfil.

## Se der problema

Tela azul, travamento ou jogo fechando sozinho: volte na BIOS e desligue o perfil.
Se o PC não ligar mais a tela, siga a parte "Clear CMOS" do manual da placa-mãe. Ela volta a BIOS ao padrão.
