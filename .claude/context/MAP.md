---
updated: 2026-11-22
tier: 2
---

# Mapa do projeto

<!-- TETO: 60 linhas FORA do bloco auto (o bloco é do script e não conta). O `git log` guarda o resto. -->

Painel em tela cheia (Python + HTML, sem build) em `127.0.0.1:8787`, num monitor virtual, no
tablet por Sunshine/Moonlight. Roda no **Linux** (monitor virtual do driver NVIDIA, `DP-0`) e no
**Windows** (driver IDD + segunda instância do Sunshine).

## Comandos

<!-- auto:start -->
gerado em: 2026-10-16

primeiro nível:

```
abrir-painel.sh
agenda.exemplo.json
agenda.py
atalhos.exemplo.json
atualizar-painel.sh
config.exemplo.json
docs
fontes
index.html
LICENSE
onedrive.py
README.md
redes.py
server.py
testes
texugo.py
```
<!-- auto:end -->

| Ação | Linux | Windows |
|---|---|---|
| Rodar / abrir | `bash abrir-painel.sh` (sobe o serviço e o Chrome) | `.\abrir-painel.ps1` (`-Forcar` destrava, `-Ver` diagnostica) |
| Reiniciar o servidor | `systemctl --user restart toca-do-texugo.service` | `.\abrir-painel.ps1 -Servidor` (mata o antigo e sobe) |
| Ver log | `journalctl --user -u toca-do-texugo -f` | `%LOCALAPPDATA%\toca-do-texugo\painel.log` |
| Testar sem o painel | `testes/README.md` (Chromium headless) | idem (só trocar `chromium` pelo `chrome.exe`) |
| Atualizar | `bash atualizar-painel.sh` (`--voltar`) | `.\atualizar-painel.ps1` (`-Voltar`) |

## Onde fica cada coisa

- `server.py` — HTTP + coleta (`Collector` 1×/s, `GpuReader`, `ClaudeUsage`), rotas no `Handler`
  (`_send_fonte` pra `/fontes/`, `_send_art` pra `/api/art`).
- `plataforma.py` — tudo que muda entre SO: `config_dir()`, `interface_padrao()`, `load()`,
  `ConsumoCPU`/`LHM` (sensores), `volume()`, `midia()`/`capa()`, `audio_abre()`, `atalhos_padrao()`,
  `rodar()`. O Linux continua no caminho antigo; o Windows ganha o equivalente.
- `index.html` — a página inteira: `render(s)` despacha pelo `PAGES[0]`, e o mascote fica no fim.
- **tema**: `<script>` do `<head>` aplica `painel.tema` (`data-tema` + `.g`/`.l`) antes do 1º
  desenho; no Grafite o clássico é `page-dash-g`, no Linha os dois layouts caem na grade.
- **barra lateral**: `#rail` no CSS base (coluna 1 do `.app`, 76 px); os temas só trocam a moldura.
- **telas**: atalhos lista `renderTelas()` (clássico + um botão por perfil) e `setTela()` grava o
  par; `renderEdPerfis()` é a barra do editor e `semeiaLinha()`/`ativaLinha()` criam as do Linha.
- perfis: `perfis()` lê `painel.perfis` `{nome: [itens]}`, `perfilAtual()` o ativo, e `layoutB()`/
  `salvarB()` falam só com o ativo.
- medidor: `medidor(id, nome, dadosDe, opts)` + `ESTILOS_MEDIDOR`; ele declara os itens UMA vez e
  todo estilo (inclusive os de `addEstilo`) lê os mesmos. `grupo` organiza o catálogo do editor.
- **Linha, peças**: `fontes/*.woff2` (Barlow Condensed, OFL) em `/fontes/`; `linhaCab()`, os
  estilos Encoders/Bancada/Faders/Faixa/Pratos/Cilindros e os medidores `relogio`/`musica` na seção
  "Tema Linha: os desenhos dos mockups". O Disco gira por `giraPratos()`, no quadro da animação.
- **configurações**: `page-config` (`cfrAbre`, `CFR`) ↔ `GET/POST /api/config/redes` ↔
  `redes.config_publica()`/`grava_config()` (o segredo nunca volta).
- `redes.py` (classe por rede + `Redes`), `agenda.py` (long polling do bot), `onedrive.py` (journal
  + cota no Linux; processo + pasta local no Windows) e `texugo.py` (spike + STDP).
- **Windows**: `painel-comum.ps1` (descoberta de monitores por `EnumDisplayDevices`, config,
  subir/parar o servidor, abrir/achar a janela do Chrome), `abrir-painel.ps1`,
  `atualizar-painel.ps1`, `instalar-monitor-virtual.ps1` (VDD via devcon),
  `instalar-sunshine-tablet.ps1` (segunda instância do Sunshine) e `instalar-tarefas.ps1`.
- `testes/` (bancada em Chromium headless) e `.githooks/pre-commit` (barra credencial).

## Fluxos principais

- Painel: `GET /` → `index.html` → `/api/stats` 1×/s → `render(s)` (métricas: thread do `Collector`).
- Redes (`/api/redes`, 30 s), áudio (`/api/audio`, PCM mono 24 kHz → FFT), atalhos (`POST
  /api/run/<id>`, exige `X-Dash: 1`), agenda (bot → `/api/agenda`) e mascote (`/api/texugo` →
  `doCerebro()`; em `instinto`, `chooseNext()`).
- Capa da música: `/api/stats` traz `media.art = /api/art?v=<mtime>` e o `_send_art` serve o
  `capa.bin` gravado do GSMTC (no Linux o MPRIS já dá uma URL e isso não é usado).

## Fora do repo

Linux: `~/.config/toca-do-texugo/`. Windows: `%LOCALAPPDATA%\toca-do-texugo\` — mesmos nomes
(`config.json`, `redes.json`, `redes-tokens.json`, `redes-historico.json`, `atalhos.json`,
`agenda.json`, `agenda-itens.json`, `texugo-cerebro.json`, `onedrive-cota.json`, `capa.bin`,
`painel.log`, `chrome/`). Mudou de pasta? Corrigir `systemd/user/…service`, `autostart/…desktop`,
`applications/…desktop` no Linux e as Tarefas Agendadas (`instalar-tarefas.ps1`) no Windows.
