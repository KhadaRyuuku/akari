# NVIDIA Profile Inspector

Ferramenta de terceiros (Orbmu2k, licença MIT) usada pela tela GPU para importar e exportar perfis `.nip`.

- **O binário não fica no repositório** (DECISIONS D-006). `tool.json` fixa a versão 3.0.2.3, a URL do release oficial e o SHA256 do zip.
- O `build/Compile.ps1` baixa o zip, confere o hash e embute no pacote de release junto com o texto da licença (`licencaUrl`).
- Em runtime, se faltar, o app baixa para `%ProgramData%\Akari\tools\nvidiaProfileInspector\3.0.2.3\` e confere o mesmo hash.
- A 3.0.2.3 importa sem abrir janela. O app sempre diz o modo (`-mergeImport` ou `-replaceImport`) e confere o resultado no driver, porque ela sai com código 0 mesmo quando um perfil falha. Outras versões 3.x abrem uma janela: o app espera, sem `[OK]` falso.

Site: https://github.com/Orbmu2k/nvidiaProfileInspector
