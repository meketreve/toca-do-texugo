# 🦡 Toca do Texugo

Dashboard em tela cheia que roda num **monitor virtual** e é transmitido pro **tablet** com Sunshine + Moonlight. Mostra o hardware em tempo real, um visualizador que reage à música tocando, os números das redes sociais e tem um texugo em pixel art passeando por cima dos cards. Roda no Linux (monitor virtual do driver NVIDIA) e no Windows (driver IDD) — ver [No Windows](#no-windows).

![Toca do Texugo rodando no monitor virtual](docs/painel.png)

## O que tem

**Monitoramento**
- CPU, RAM, GPU e VRAM com gráfico dos últimos 90 s (toque no gráfico pra ver o valor de cada segundo)
- Uso por thread da CPU, temperaturas (CPU, GPU, NVMe) e consumo em watts (RAPL + `nvidia-smi`)
- Discos, leitura e escrita, rede e os processos mais pesados (a lista se ajusta ao espaço)
- Volume, carga e uptime no cabeçalho

**Cérebro do texugo** (rede de spike com STDP)
- O mascote não tem uma tabela de "se acontecer X, faça Y": quem escolhe o comportamento é uma rede de neurônios com disparo e plasticidade sináptica, que aprende sozinha qual sinal do painel puxa qual reação
- 16 sensores (CPU, GPU, calor, rede, disco, música, hora do dia, picos e eventos) viram trens de spike; 6 neurônios de saída disputam o comando por inibição lateral
- Aprende o tempo todo, desde que o serviço sobe, e guarda o que aprendeu em disco — a personalidade se forma ao longo de dias
- Medidor **Cérebro** mostra os pesos se formando ao vivo, e a chave troca entre o cérebro e o instinto antigo

**OneDrive** (cliente [abraunegg/onedrive](https://github.com/abraunegg/onedrive))
- Estado da sincronização em tempo real (sincronizado há X, sincronizando, erro, sem conexão, serviço parado), lido do journal do serviço
- Cota da nuvem (`onedrive --display-quota`, 1× por hora), tamanho e número de arquivos da pasta local
- Últimos uploads, downloads e exclusões

**Música**
- **Tocando agora** pelo MPRIS (Spotify, navegador, VLC…): capa, título, artista e progresso
- **Visualizador de áudio** de 64 barras que capta o som do PC (qualquer programa), com FFT feita no navegador e ganho automático

![Tocando agora e visualizador de áudio](docs/musica.png)

**Redes sociais**
- Card na tela principal com seguidores, "+N hoje", views e likes de cada rede
- Página de detalhes com o último vídeo/post, os totais e a tendência dos últimos 30 dias
- Aviso **AO VIVO** no cabeçalho quando tem live na Twitch ou na Kick

| Rede | API | Dados |
|---|---|---|
| YouTube | Data API v3 (chave de API) | inscritos, views, likes somados, vídeos, último vídeo |
| Twitch | Helix (client credentials) | seguidores, live, espectadores, jogo |
| TikTok | Login Kit Desktop + Display API | seguidores, likes do perfil, views somadas, vídeos, último vídeo |
| Kick | endpoint interno `kick.com/api/v2` (sem credencial) | seguidores, live, espectadores, categoria |

**Limites do Claude** (só aparece pra quem usa o app de desktop)
- Quanto já foi usado da janela de **5 h** e da **semanal**, no cabeçalho, com o horário estimado do reset: `Claude 5 h 42%, reseta ~19h30 · semana 18%, reseta ~qui 09h`
- Amarelo passando de 75%, vermelho de 90%. Se a última amostra tiver mais de 45 min (app fechado), a linha fica cinza em vez de passar número velho por atual
- Sai do histórico que o próprio app de desktop grava em `~/.config/Claude/plan-usage-history.json`; o painel só **lê**, e só as porcentagens. Não tem API pública pra isso, então o formato pode mudar: se o arquivo sumir ou não der pra ler, a linha some junto
- O arquivo não guarda a hora do reset, só as porcentagens. Ela é estimada pelas viradas do histórico (a porcentagem cai, ou sai do zero), que é amostrado de 15 em 15 min — daí o `~`: o erro fica na casa dos 10 min. Se a virada caiu num buraco do histórico (app fechado na hora), o painel mostra a porcentagem e omite o horário

**Texugo** 🦡
- Anda por cima dos cards e pula de um pro outro, inclusive quando a página muda; cartão colado no alto da tela fica de fora, senão o corpo dele subiria pra fora — é o que acontece com a fileira de cima do tema Linha, que não tem cabeçalho (no Atual e no Grafite a fileira de cima também sai, pra ele não cobrir o cabeçalho)
- Dança no ritmo da música, dorme quando fica parado, sua quando o PC esquenta
- Comemora quando entra seguidor novo; tocar nele ganha um coração

**Páginas**: painel → redes → atalhos, trocadas pela **barra lateral** à esquerda (logo, as três páginas, Configurações e o editor de grade), que é a mesma nos três temas. A página de atalhos volta sozinha pro painel depois de 90 s sem toque, e o aviso da volta aparece no alto dela em qualquer tema.

**Temas e telas** (página de atalhos)
- **Tela do painel** é uma lista só: **Clássico** (a página fixa, escrita à mão) e uma entrada por **perfil de medidores** da grade agrupada. Por baixo são dois estados — o layout (`painel.layout`) escolhe a página e o perfil (`painel.perfis`) escolhe quais medidores na grade — mas quem escolhe escolhe uma tela, e o Clássico não tem perfil (as peças dele não são medidores do registro). Escolher um perfil do Linha liga o tema Linha junto: a tela e o tema andam em par
- **Tema** é separado: **Atual** é o visual de sempre, o **Grafite** (escuro e claro) vem dos mockups `Painel · Grafite` e o **Linha** dos mockups `Linha · mostradores da máquina` e `Linha · dados, música e texugo`: fundo preto, traço fino, caixa alta e a fonte Barlow Condensed, servida pelo próprio painel em `/fontes/` (SIL OFL, ver `fontes/OFL.txt`) — nenhuma dependência de CDN
- Cada tema é uma **opção** (`painel.tema`), nunca um substituto: as cores vivem em `data-tema` e só a estrutura muda, sob a classe do tema (`.g` no Grafite, `.l` no Linha). Trocar de tema recarrega a página
- As duas telas do Linha (`Linha · Máquina` e `Linha · Dados`, 3×2 cartões) entram como perfis na primeira vez que o tema é ligado — sem sobrescrever nem apagar perfil nenhum. Sob o Linha não existe Clássico: os dois layouts caem na mesma grade, então a lista mostra só as telas de perfil
- No tema Linha o **cabeçalho sai** e o que ele mostrava (hora, data, volume, carga, ligado, Claude) vai pro card **Relógio**, com o `AO VIVO` no canto dele — a conexão com o servidor o texugo mostra na barra lateral, como nos outros temas

## Como funciona

```
┌────────────── PC (Linux Mint) ──────────────┐           ┌── Tablet ──┐
│ server.py  :8787 ──► Chrome (modo app)      │           │            │
│   ├─ /api/stats   psutil, nvidia-smi, RAPL  │  monitor  │  Moonlight │
│   ├─ /api/audio   parec (monitor do som)    │  virtual  │            │
│   ├─ /api/redes   redes.py (APIs)           ├─ DP-0 ───►│            │
│   ├─ /api/texugo  texugo.py (rede de spike) │           │            │
│   └─ /api/version recarga automática        │ Sunshine  │            │
└─────────────────────────────────────────────┘           └────────────┘
```

- `server.py` coleta as métricas numa thread (1×/s), serve a página e só escuta em `127.0.0.1`
- `index.html` é a página inteira (HTML, CSS e JS, sem dependências): gráficos em SVG, visualizador e mascote em canvas
- `plataforma.py` isola o que muda entre Linux e Windows (áudio, volume, música, sensores, pastas)
- `onedrive.py` acompanha o journal do serviço `onedrive` e lê a cota; nunca mexe no token do cliente
- `redes.py` busca os números das redes em segundo plano, guarda o histórico diário e renova os tokens sozinho
- `texugo.py` roda a rede de spike numa thread a 100 Hz e escolhe o comportamento do mascote
- `fontes/` guarda a Barlow Condensed (um woff2 por peso e por subconjunto, do próprio Google Fonts) que o tema Linha usa; `/fontes/<arquivo>` serve só o que está na pasta e com cache de uma semana — o resto do servidor é sempre `no-store`, porque o painel se recarrega sozinho
- `abrir-painel.sh` sobe o serviço e abre o Chrome em modo app, em tela cheia no `DP-0`
- `atualizar-painel.sh` traz o que está no GitHub, reinicia o serviço só se mexeu em `.py`
  e volta sozinho se o painel não subir
- O painel se recarrega sozinho quando o `index.html` muda

Pra mostrar a tela no tablet, usei o [**monitor-virtual-tablet**](https://github.com/meketreve/monitor-virtual-tablet): um monitor virtual na placa NVIDIA transmitido por uma segunda instância do Sunshine. No Windows o equivalente é um driver IDD — ver [No Windows](#no-windows).

## Instalação

Precisa de Python 3 com `psutil`, `google-chrome`, `wmctrl`, `xrandr`, `curl`, `parec` (PulseAudio/PipeWire), `busctl` (systemd) e `nvidia-smi` pra GPU.

1. Serviço do usuário em `~/.config/systemd/user/toca-do-texugo.service`:

   ```ini
   [Unit]
   Description=Toca do Texugo (servidor local 127.0.0.1:8787)

   [Service]
   ExecStart=/usr/bin/python3 /caminho/para/toca-do-texugo/server.py
   KillMode=process
   Restart=on-failure
   RestartSec=3s
   ```

2. Pra abrir sozinho ao entrar na sessão, crie `~/.config/autostart/toca-do-texugo.desktop` com:

   ```ini
   [Desktop Entry]
   Type=Application
   Name=Toca do Texugo
   Exec=sh -c "sleep 15; bash /caminho/para/toca-do-texugo/abrir-painel.sh"
   X-GNOME-Autostart-enabled=true
   NoDisplay=true
   ```

3. Máquina: copie `config.exemplo.json` pra `~/.config/toca-do-texugo/config.json` e ajuste (tudo é opcional):

   | Chave | Pra que serve | Sem ela |
   |---|---|---|
   | `monitor` | saída do xrandr onde o painel abre | `DP-0` |
   | `rede` | interface de rede dos gráficos | a da rota padrão |
   | `discos` | lista de `{caminho, nome}` mostrados no card de discos | só `/` |
   | `cpu_tdp_w` | TDP da CPU pra barra de consumo | mostra só os watts |

4. Atalhos: copie `atalhos.exemplo.json` pra `~/.config/toca-do-texugo/atalhos.json` e ajuste. Cada item é `{id, label, icon, cmd}`, e só os ids desse arquivo podem ser executados.

Depois de mudar `server.py`, `redes.py` ou `onedrive.py`: `systemctl --user restart toca-do-texugo.service`.
Ou `bash atualizar-painel.sh`, que puxa o `main` e reinicia só se precisar (`--voltar` desfaz).

## No Windows

O painel também roda no Windows, com as mesmas páginas e o mesmo `index.html`. O que muda é de onde vêm os dados e como o monitor virtual e o Sunshine são montados — no Linux o monitor virtual é o `ConnectedMonitor` + `CustomEDID` do driver NVIDIA (`monitor-virtual-tablet`); no Windows é um driver IDD.

```
PC Windows
 ├─ monitor físico (principal)
 │    └─ Sunshine servico :47989 .......... Moonlight dos jogos
 └─ monitor virtual (IDD, sempre ligado)
      ├─ Chrome --app 127.0.0.1:8787 em tela cheia
      └─ Sunshine "PC-Tablet" :48989 ....... Moonlight do tablet
```

### O que muda no código

`plataforma.py` concentra as diferenças; o resto do código não sabe em que sistema está. O que não der pra ler volta `None` e o card mostra o traço, nunca um erro.

| Linux | Windows |
|---|---|
| `parec` (monitor do sink) | WASAPI loopback (`pyaudiowpatch` + `numpy`), mesmo PCM s16le mono 24 kHz |
| `pactl` volume/mudo | `pycaw` (Core Audio) |
| MPRIS / `busctl` | WinRT GSMTC (`winsdk`); a capa vem como stream e é servida em `/api/art` |
| `coretemp`, `nvme` + RAPL | `nvidia-smi` continua; CPU, disco e consumo vêm do **LibreHardwareMonitor** lido **pela DLL** (`sensores.py`, precisa de **administrador**) |
| `/proc/net/route` | IP local pela rota padrão + `psutil.net_if_addrs` |
| disco `/` | `C:\` |
| OneDrive abraunegg (journal, `--display-quota`) | app da Microsoft: processo, tamanho/arquivos da pasta local; a cota exigiria a Graph API e fica de fora |
| `~/.config/toca-do-texugo` | `%LOCALAPPDATA%\toca-do-texugo` |
| `~/.config/Claude` | `%APPDATA%\Claude` |
| `abrir-painel.sh` / `atualizar-painel.sh` | `abrir-painel.ps1` / `atualizar-painel.ps1` |
| systemd (serviço do usuário) | Tarefas Agendadas no logon, com `pythonw` |

Como o painel precisa de sessão gráfica, tudo roda na sessão do usuário — não como serviço.

### Instalação

Precisa de Python 3, Chrome (ou Edge), Sunshine e o [Virtual Display Driver](https://github.com/VirtualDrivers/Virtual-Display-Driver).

```powershell
# 1. Dependências (psutil + as de Windows, pelos markers do requirements.txt)
winget install --id VirtualDrivers.Virtual-Display-Driver -e
pip install -r requirements.txt

# 2. Monitor virtual: copia os arquivos, escreve o vdd_settings.xml (1920x1080@60) e instala
#    o driver. Precisa de um PowerShell COMO ADMINISTRADOR.
.\instalar-monitor-virtual.ps1
```

Depois do driver, **posicione o monitor** em Configurações → Sistema → Vídeo (1920×1080, escala 100%, ao lado do principal) e confira o que o script vê:

```powershell
.\abrir-painel.ps1 -Ver
```

O `-Ver` mostra os monitores com posição e tamanho, a janela do painel e a tela escolhida. Para fixar a escolha (e não depender da detecção automática), copie `config.exemplo.windows.json` para `%LOCALAPPDATA%\toca-do-texugo\config.json` e ajuste:

| Chave | Pra que serve | Sem ela |
|---|---|---|
| `monitor_virtual` | `{x,y,w,h}`, o nome (`\\.\DISPLAY3`) ou um pedaço da descrição — onde o painel abre | acha pelo driver IDD, senão o secundário de maior área |
| `rede` | interface de rede dos gráficos | a da rota padrão |
| `discos` | lista de `{caminho, nome}` | só `C:\` |
| `cpu_tdp_w` | TDP da CPU pra barra de consumo | mostra só os watts |

### Sunshine do tablet

No Windows o `output_name` e o `stream_audio` são **globais** (não são por app), então uma instância só transmite um monitor. Como o Moonlight também serve os jogos, são duas instâncias:

```powershell
.\instalar-sunshine-tablet.ps1                      # se o driver já estiver instalado
.\instalar-sunshine-tablet.ps1 -Dispositivo '{...}'  # ou passe o device_id na mão
```

Ele copia o Sunshine para `C:\Tools\Sunshine-Tablet`, escreve a config (`port = 48989`, `output_name` = monitor virtual, `stream_audio = disabled`, `controller = disabled`, `dd_configuration_option = ensure_active`) e cria a tarefa do logon. Depois:

1. `https://localhost:48990` — crie usuário e senha **desta** instância (são separados da principal).
2. No Moonlight do tablet, adicione o PC com a porta: `<IP>:48989`.
3. Pareie com o PIN que aparecer em `https://localhost:48990`.

O `device_id` do monitor virtual sai do log do Sunshine (`Currently available display devices`). Se o driver acabou de ser instalado, reinicie o serviço antes: `Restart-Service SunshineService`.

`dd_configuration_option = ensure_active` liga o monitor virtual se ele estiver desligado, sem mexer nos físicos. **Não** use `ensure_only_display`: ele desliga os monitores físicos enquanto o tablet está conectado, o que não acontecia no Linux.

### Abrir e manter de pé

```powershell
.\abrir-painel.ps1              # sobe o servidor e abre o Chrome no monitor virtual
.\abrir-painel.ps1 -Forcar      # fecha e reabre a janela (o "destravar")
.\abrir-painel.ps1 -Servidor    # só garante o servidor no ar
.\instalar-tarefas.ps1          # tarefas do logon: servidor, painel (+2 min) e vigia (5 em 5 min)
.\instalar-tarefas.ps1 -Ver     # estado das tarefas
.\instalar-sensores.ps1         # sensores de hardware; PRECISA de PowerShell como administrador
.\instalar-sensores.ps1 -Ver    # estado do coletor e a última leitura
.\atualizar-painel.ps1          # puxa o main e reinicia só se mexeu em .py (-Voltar desfaz)
```

O `abrir-painel.ps1` é idempotente: se a janela já está no lugar certo, não faz nada — é isso que permite a tarefa do vigia rodar de 5 em 5 minutos sem piscar a tela.

**Se o PowerShell recusar os `.ps1`** ("a execução de scripts foi desabilitada neste sistema"), a máquina está com `ExecutionPolicy` em `Restricted`. Não é bug do script: rode com bypass, ou libere a sessão.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\instalar-sensores.ps1
# ou, uma vez por usuário, sem precisar de admin:
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

Os que precisam de elevação (o `instalar-monitor-virtual.ps1` e o `instalar-sensores.ps1`) abrem a janela já como administrador:

```powershell
Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-NoExit','-File','D:\caminho\instalar-sensores.ps1'
```

### Pegadinhas do Windows

- **CPU, disco e consumo** vêm do [LibreHardwareMonitor](https://github.com/LibreHardwareMonitor/LibreHardwareMonitor) (MPL-2.0) **sem a interface dele aberta**: o `sensores.py` carrega a `LibreHardwareMonitorLib.dll` pelo pythonnet e serve um JSON em `127.0.0.1:8085`, que o `plataforma.py` consome. Temperatura e consumo de CPU só existem lendo MSR, e isso exige um driver de kernel — por isso a tarefa roda com **privilégio elevado** (`.\instalar-sensores.ps1`). Sem ele o painel mostra o traço, nunca um erro.
- **A capa do "tocando agora"** no Windows não tem URL: é um stream. O `plataforma.py` grava em `%LOCALAPPDATA%\toca-do-texugo\capa.bin` e serve em `/api/art`, porque o `index.html` só aceita `http(s)` em `art`.
- **Os `.ps1` são ASCII puro de propósito.** O PowerShell 5.1 lê arquivo sem BOM como ANSI e um travessão vira erro de sintaxe. Por isso não há acento nesses arquivos (nem nos comentários).
- **Atualizar o driver da NVIDIA** com o VDD instalado pode bagunçar a prioridade dos monitores (tela preta no boot). Desinstale antes com `.\instalar-monitor-virtual.ps1 -Remover` e reinstale depois.
- **Se o toque no tablet cair no monitor errado**, o plano B é `dd_configuration_option = ensure_only_display` só na instância do tablet (desliga os físicos enquanto ela transmite).
- O `git` não vem no PATH do Windows por padrão; o `atualizar-painel.ps1` procura nos caminhos do Git for Windows e avisa se não achar (`winget install --id Git.Git -e`).

## Configurando as redes

As credenciais ficam em `~/.config/toca-do-texugo/redes.json` (`chmod 600`, **fora do repo**). Dá pra preencher pela página **Configurações** do painel (botão na página de atalhos, ou a engrenagem da barra lateral no tema Grafite): os segredos nunca voltam pra tela, só aparece se estão definidos, e campo de segredo vazio mantém o que está salvo. Ou edite o arquivo à mão — ele é relido quando muda, sem precisar reiniciar:

```json
{
  "youtube":   { "handle": "@seu_canal", "api_key": "" },
  "twitch":    { "login": "seu_login", "client_id": "", "client_secret": "" },
  "kick":      { "usuario": "seu_slug" },
  "tiktok":    { "usuario": "seu_usuario", "client_key": "", "client_secret": "" }
}
```

- **YouTube**: no Google Cloud, ative a *YouTube Data API v3* e crie uma chave de API (de preferência restrita a essa API). Cada leitura gasta cerca de 5 unidades da cota diária de 10.000.
- **Twitch**: registre um app em dev.twitch.tv (tipo *Confidential*, redirect `http://localhost`) e copie o Client ID e um secret novo. Use um app próprio, pra não invalidar o secret de outros bots.
- **Kick**: só o slug do canal (o que vem depois de `kick.com/`), sem credencial. Os números saem do endpoint que o próprio site usa (`kick.com/api/v2/channels/<slug>`), que **não é documentado** e pode mudar ou passar a barrar. A API oficial (`api.kick.com`) exige app OAuth e mesmo assim não devolve número de seguidores, só a live — por isso a escolha. O Cloudflare do site recusa o `urllib`, então essa leitura vai por `curl`.
- **TikTok**: crie um app em developers.tiktok.com e um **Sandbox** com a sua conta como *target user*. Adicione o **Login Kit** com a plataforma **Desktop** e a Redirect URI `http://localhost:8787/tiktok/callback/`, e os escopos `user.info.basic`, `user.info.stats` e `video.list`. Depois abra `http://localhost:8787/tiktok/login` no navegador do PC e autorize. Os tokens se renovam sozinhos, e a autorização vale 1 ano.
  > **Pegadinha do portal:** se a aba **Web** do Login Kit guardar uma URI com `localhost`, o formulário recusa tudo, mesmo com a Web desmarcada. Coloque qualquer URL `https` nela.

Se a URI cadastrada no TikTok for outra, informe o endereço exato em `tiktok.redirect_uri` no `redes.json`.

## Agenda e recados pelo Telegram

Crie um bot com o [@BotFather](https://t.me/BotFather), mande qualquer mensagem pra ele e
descubra o seu `chat_id` em `https://api.telegram.org/bot<TOKEN>/getUpdates`. Copie o
`agenda.exemplo.json` pra `~/.config/toca-do-texugo/agenda.json` com os dois valores.

Daí é só mandar mensagem pro bot: o painel entende data e hora no começo do texto
("amanhã 14h dentista", "sexta comprar ração", "12/10 aniversário"). Mensagem sem data vira
recado solto. Tocar no item marca como feito.

O bot é público por natureza — qualquer um que descubra o nome dele consegue mandar mensagem.
Por isso tudo que não vier do `chat_id` configurado é descartado sem nem olhar o texto. O fluxo é
só de entrada: o painel lê as mensagens e nunca escreve de volta; "feito" é estado local.

## O cérebro do texugo

Inspirado no [DeskBuddy](https://www.tiktok.com/@jackyfernandess/video/7368840300162190597), de
[@jackyfernandess](https://www.tiktok.com/@jackyfernandess): em vez de um LLM, ou de uma regra
escrita à mão pra cada reação, o mascote é comandado por uma rede de neurônios com spike que
aprende por **STDP** (plasticidade dependente do tempo de disparo).

```
16 sensores do painel          6 comportamentos
  CPU, GPU, calor, memória  ┐   ┌ andar
  rede, disco, música       ├──►├ pular, parar
  volume, Claude, noite     │   ├ sentar, dormir
  picos e eventos           ┘   └ dançar
     (Poisson, 2 a 60 Hz)        (LIF, limiar adaptativo)
```

A cada passo de 10 ms:

| Mecanismo | O que faz |
|---|---|
| **STDP** | no instante do disparo, o sensor que estava ativo fortalece a sinapse; o que estava quieto, enfraquece |
| **Covariância** | cada sensor é comparado com a **própria média** — o que vive ligado (volume) fica neutro, e quem ensina é o "ligado agora, normalmente não" |
| **Inibição lateral** | quem dispara cala os outros por ~1,5 s e segue no comando enquanto a situação durar: é daí que sai a especialização |
| **Normalização** | a soma dos pesos que chegam num neurônio é constante, então os sensores competem entre si |
| **Homeostase** | o limiar sobe em quem dispara demais e desce em quem dispara de menos — nenhum comportamento morre nem domina pra sempre |

Não há recompensa nem supervisão: afagar o texugo **não** treina nada, de propósito. A escolha do
comportamento não é "quem disparou mais", e sim quem está disparando mais que o próprio normal
(desvio em unidades de ruído), pra neurônio barulhento não vencer em qualquer situação.

**Ligando:** o cérebro nasce desligado — adicione o medidor **Cérebro** pelo editor de grade e
toque em `cérebro`. Ele aprende desde o boot nos dois modos; o modo só decide quem comanda o
mascote. `instinto` volta pro comportamento sorteado de antes, e `esquecer` zera os pesos.

Pra ver a rede se organizando sem subir o painel (situações sintéticas, aprendizado acelerado):

```bash
python3 texugo.py 12 6
```

## Arquivos locais (nunca versionados)

| Arquivo | O que é |
|---|---|
| `~/.config/toca-do-texugo/config.json` | monitor, rede, discos e TDP da máquina |
| `~/.config/toca-do-texugo/redes.json` | credenciais das redes |
| `~/.config/toca-do-texugo/redes-tokens.json` | tokens renovados (TikTok) |
| `~/.config/toca-do-texugo/redes-historico.json` | histórico diário pro "+N hoje" e a tendência |
| `~/.config/toca-do-texugo/atalhos.json` | atalhos da página de atalhos |
| `~/.config/toca-do-texugo/agenda.json` | token do bot do Telegram e o seu `chat_id` |
| `~/.config/toca-do-texugo/agenda-itens.json` | itens da agenda e o offset já lido do Telegram |
| `~/.config/toca-do-texugo/texugo-cerebro.json` | pesos, limiares e idade do cérebro do texugo |
| `~/.config/toca-do-texugo/onedrive-cota.json` | última cota lida do OneDrive (cache de 1 h) |
| `~/.config/toca-do-texugo/chrome/` | perfil do Chrome do painel |
| `~/.config/toca-do-texugo/capa.bin` | capa do "tocando agora" gravada do GSMTC (só no Windows) |
| `~/.config/toca-do-texugo/painel.log` | log do launcher e do vigia (só no Windows) |

No Windows a pasta é `%LOCALAPPDATA%\toca-do-texugo`, com os mesmos nomes de arquivo.

## Segurança

- O servidor só escuta em `127.0.0.1` e confere o cabeçalho `Host`. Os atalhos exigem o cabeçalho `X-Dash`, então outro site aberto no navegador não consegue disparar comandos.
- Os erros das APIs mostram só a mensagem, nunca a URL, que pode conter a chave.
- Do histórico do Claude o painel lê só as porcentagens e a hora da amostra. O identificador da organização, que está no mesmo arquivo, não é lido nem servido.
- O hook `.githooks/pre-commit` bloqueia commit com arquivo privado, formato de chave conhecido ou o **valor real** de alguma credencial local, sem imprimir o valor. Num clone novo, ative com:

  ```bash
  git config core.hooksPath .githooks
  ```

## API local

| Rota | Conteúdo |
|---|---|
| `GET /` | a página do painel |
| `GET /api/stats` | métricas do PC, música atual, status do OneDrive e limites do Claude (JSON, 1×/s) |
| `GET /api/audio` | PCM s16le mono 24 kHz do som do PC (stream) |
| `GET /api/redes` | números das redes, "+hoje" e histórico |
| `GET /api/agenda` | compromissos e recados vindos do Telegram |
| `GET /api/texugo` | estado do cérebro: comportamento, sensores, neurônios e pesos |
| `GET /api/shortcuts` | lista de atalhos (sem os comandos) |
| `POST /api/run/<id>` | executa um atalho (exige `X-Dash: 1`) |
| `POST /api/agenda/<id>/feito` | marca um item como feito (exige `X-Dash: 1`) |
| `POST /api/texugo/modo` | troca entre `cerebro` e `instinto` (exige `X-Dash: 1`) |
| `POST /api/texugo/esquecer` | zera o que o cérebro aprendeu (exige `X-Dash: 1`) |
| `GET /api/version` | data do `index.html`, pra recarga automática |
| `GET /api/art` | capa do "tocando agora" (no Windows, onde a capa do GSMTC não tem URL) |
| `GET /tiktok/login` | inicia a autorização do TikTok |

## Licença

[MIT](LICENSE)
