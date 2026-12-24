**Akari Optimizer v5 no ar**

App gratuito e de código aberto pra deixar o Windows 10 e 11 melhor pra jogar. Não precisa instalar nada e não tem telemetria.

**Como abrir**
Abra o PowerShell e cole:
```powershell
irm https://github.com/KhadaRyuuku/akari/releases/latest/download/bootstrap.ps1 | iex
```
Ele baixa o pacote, confere o SHA256 e pede permissão de administrador.

**O que ele faz**
- 65 ajustes, cada um com o risco, o que muda e como desfazer
- Presets Seguro, Gamer e Extremo
- Instala, atualiza e remove apps pelo winget
- Perfil pra placa NVIDIA ou guia pra AMD
- Mostra CPU, RAM e processos ao vivo e mede o Antes × Depois no seu PC

**Antes de aplicar qualquer coisa**
Crie um ponto de restauração: **Backup e Restauração → Criar ponto de restauração agora**. Comece pelo Seguro. O Extremo mexe em proteções e serviços do Windows, então leia a lista antes de confirmar. Pra voltar atrás, use **Desfazer tudo** na mesma página.

**Deu problema?**
Abra **Log → Exportar .txt** e mande o arquivo aqui, com a versão do Windows e o que você clicou. Dê uma olhada nele antes: alguns caminhos podem mostrar seu nome de usuário.
Se o app nem abrir, mande um print da janela do PowerShell. A mensagem de erro fica 20 segundos na tela.

Código: <https://github.com/KhadaRyuuku/akari>
