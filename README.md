# Akari Optimizer v5

Pack de otimização para Windows 10 e 11 voltado a gamers, feito para a comunidade Akari.
Interface WPF em **PowerShell 5.1** (sem .exe), distribuída com um comando:

```powershell
irm https://github.com/KhadaRyuuku/akari/releases/latest/download/bootstrap.ps1 | iex
```

## O que tem

- **Painel** com CPU, RAM e processos ao vivo e o comparativo *Antes × Depois* medido na sua máquina.
- **Diagnóstico** do PC: 28 checagens que só leem (memória, disco, rede, drivers, atualizações) e apontam o que resolve cada achado. Veja a [lista](docs/DIAGNOSTICO.md).
- **Tweaks** declarativos (registro, scripts, serviços), cada um com risco, "o que muda" e "como desfazer".
- **Presets** Seguro, Gamer e Extremo; o Extremo sempre abre a revisão antes de aplicar.
- **Apps** via winget, **GPU** (perfis NVIDIA ou guia AMD), **Scripts** de manutenção e atalhos do Windows.
- **Backup e Restauração**: ponto de restauração + backup de cada valor alterado, com "Desfazer tudo".
- **Log** completo de cada aplicação, exportável.

## Segurança

- Ponto de restauração e backup dos valores antes de qualquer mudança.
- Itens de risco alto nunca vêm pré-selecionados e pedem uma segunda confirmação.
- Sem telemetria. Nenhum binário é baixado sem conferência de SHA256.

## Desenvolvimento

Veja [SETUP.md](SETUP.md), [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [DECISIONS.md](DECISIONS.md) e o [relatório de QA](docs/QA-REPORT.md).

## Licença

[MIT](LICENSE). Inspirado no WinUtil, do Chris Titus. Perfis da GPU via NVIDIA Profile Inspector, de Orbmu2k (MIT). Apps instalados pelo winget.
