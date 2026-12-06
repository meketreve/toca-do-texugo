---
updated: 2026-11-22
tier: 2
---

# Status — tier 2+

## Estado atual

**Duas máquinas, um repo.** O painel nasceu no Linux (monitor virtual do driver NVIDIA, `DP-0`,
`systemd --user`) e agora roda também no **Windows**, com as diferenças concentradas em
`plataforma.py`: `server.py`, `onedrive.py`, `redes.py`, `agenda.py` e `texugo.py` não sabem em que
sistema estão.

No Windows: servidor em `127.0.0.1:8787` pela tarefa do logon, Chrome em modo app no monitor
virtual (driver IDD) e duas instâncias do Sunshine — a do serviço (`:47989`) no monitor físico pros
jogos e a portátil "PC-Tablet" (`:48989`, web UI `:48990`) no virtual pro tablet.

### Windows — o que já está de pé
- `plataforma.py` completo e validado ao vivo: volume (pycaw, 68%), mídia (GSMTC com capa PNG em
  `/api/art`), áudio (WASAPI loopback), OneDrive local, GPU (RTX 2060). CPU/disco/consumo pelo
  `sensores.py` — **validado em 2026-11-23**: CPU 62 °C, NVMe 42 °C, consumo ~30 W.
- **Coleta consertada em 2026-11-23**: o painel ficou congelado desde 22/11 22:16 porque
  `plataforma.volume()` e `ClaudeUsage.read()` rodavam **fora** do `try` e uma exceção matou a
  thread. Agora toda fonte externa passa por `Collector._passo()`, a lista de processos foi pra
  thread própria e o tick usa prazo absoluto.
- `server.py` sem `os.getloadavg`; `onedrive.py` com os dois caminhos (`OneDriveWindows` sem cota,
  abraunegg com journal no Linux).
- Scripts `.ps1` (ASCII puro, todos passando no parser do 5.1): `painel-comum.ps1`,
  `abrir-painel.ps1` (testado), `instalar-monitor-virtual.ps1`, `instalar-sunshine-tablet.ps1`,
  `instalar-tarefas.ps1`, `instalar-sensores.ps1` e `atualizar-painel.ps1`.
- Bancada visual (`testes/monta-telas.py`) rodada no Chrome: **8 páginas, zero erro**.
- Git instalado pelo winget; `core.fileMode false` e `.gitattributes` (`eol=lf` no repo, `crlf` nos
  `.ps1`).

### Bloqueado

- **Instalação do driver VDD**: arquivos prontos em `C:\VirtualDisplayDriver` (inclui
  `vdd_settings.xml` 1920×1080@60 e o `devcon.exe`), mas `devcon install Root\MttVDD` exige
  administrador. Duas tentativas de elevação foram canceladas no UAC.

## Próxima fase

1. Rodar `.\instalar-monitor-virtual.ps1` num PowerShell **como administrador**.
2. Configurações → Vídeo: posicionar o monitor virtual à direita do principal, 1920×1080, escala
   100%. Depois `.\abrir-painel.ps1 -Ver` e fixar `"monitor_virtual": {"x":1920,"y":0,"w":1920,"h":1080}`
   no `config.json`.
3. `Restart-Service SunshineService` e `.\instalar-sunshine-tablet.ps1` de novo (ele lê o
   `device_id` do log e preenche o `output_name`).
4. `.\instalar-tarefas.ps1` e o teste no Moonlight (`IP:48989`, pareamento em
   `https://localhost:48990`).
5. `.\instalar-sensores.ps1` num PowerShell **como administrador** (temperatura e consumo da CPU;
   sem ele esses campos ficam no traço). Depois `.\instalar-sensores.ps1 -Ver`.

## Pendências e bloqueios

- `docs/painel.png` é de antes (sem a linha do Claude, sem os temas novos, sem o cérebro).
- O painel ainda pode congelar por parada de composição do Chrome no Linux (2026-10-01): `bash
  abrir-painel.sh` destrava. No Windows o `-Forcar` faz o mesmo.
- Se o `kick.com/api/v2` fechar, não há plano B (a API oficial não devolve seguidores).

## Concluído (recente)

- Coleta consertada e `sensores.py` (LibreHardwareMonitor pela DLL) (2026-11-23)
- Porta pro Windows: `plataforma.py`, `onedrive.py`, `server.py` e os seis `.ps1` (2026-11-22)
- Painel direto no navegador do tablet **revertido** (2026-11-07): volta o padrão janela local no monitor virtual (DP-0) + segunda instância do Sunshine só pro tablet; o código web continua no histórico (3568ce8…9999bd1)
- Tema Linha: os dois artboards como perfis, com dois medidores novos (Relógio, Tocando agora) (2026-10-16)
- Barra lateral nos três temas, e a lista de telas no lugar do par layout+perfil (2026-10-16)
- Cérebro do texugo: STDP + covariância + homeostase, medidor e chave de modo (2026-10-15)
- Bancada de testes portada pro repo (`testes/`) e `atualizar-painel.sh` (2026-10-16)

<!-- auto:start -->
data: 2026-10-16

```
f4396e7 Editor: Concluir volta pro painel, e o estilo Rede do Cérebro vira "Rede neural"
ddcca25 Contexto em dia: os três temas, a barra lateral e a lista de telas
93fa1b5 "Tela do painel": layout e perfil viram uma lista só
f14d796 Três defeitos dos desenhos do Linha que só a parede mostrava
a179783 Quem manda no desenho é a página, não o layout: grade do Linha ficava sem dado
a0de9a6 Barra lateral em todos os temas, no lugar do botão discreto de página
7474032 O desenho do medidor não é do tema: perfil do Linha fora do Linha desenhava vazio
35e499c O texugo não pisa onde não cabe: fora a fileira de cima do tema Linha
--- status ---
```
<!-- auto:end -->
