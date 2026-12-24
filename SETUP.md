# Ambiente de desenvolvimento

O app roda em **Windows PowerShell 5.1** (o que já vem no Windows). As ferramentas abaixo são só para desenvolver, testar e publicar.

| Ferramenta | Versão | Como foi instalada (15/12/2026) |
|---|---|---|
| Git | 2.56.1 | `winget install --id Git.Git -e --silent --scope user` (o instalador pediu UAC uma vez) |
| GitHub CLI | 2.106.1 | `winget install --id GitHub.cli -e --silent --scope user` · login já existente (`KhadaRyuuku`) |
| PowerShell 7 | 7.7.1 | o pacote winget (MSIX) falhou com "nenhuma licença aplicável"; instalado o zip oficial (`PowerShell-7.7.1-win-x64.zip`, SHA256 conferido) em `%LOCALAPPDATA%\Programs\PowerShell\7\` |
| Poppler | 26.09.0 | `winget install --id oschwartz10612.Poppler -e --silent --scope user` (renderiza o PDF do design em `design/png/`) |
| Pester | **5.7.1** | `Install-Module Pester -RequiredVersion 5.7.1 -Scope CurrentUser -Force -SkipPublisherCheck` |
| PSScriptAnalyzer | 1.25.0 | `Install-Module PSScriptAnalyzer -Scope CurrentUser -Force` |
| NuGet provider | 2.8.5.208+ | `Install-PackageProvider NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force` |

Depois de instalar via winget, recarregue o PATH na sessão:

```powershell
$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
```

## Rodar os testes

```powershell
Import-Module Pester -RequiredVersion 5.7.1
Invoke-Pester -Path .\tests -Output Detailed
```

## Lint

```powershell
Invoke-ScriptAnalyzer -Path . -Recurse -Severity Warning,Error -Settings .\PSScriptAnalyzerSettings.psd1
```

## Observações

- O Pester 6.3.0 também ficou instalado (veio com `-MinimumVersion 5.5`); por isso os scripts importam a 5.7.1 explicitamente (DECISIONS D-002).
- Nada de teste mexe em `HKLM`, serviços ou arquivos do sistema: o Engine é testado só em `HKCU:\Software\AkariTest` e com mocks do Pester.
