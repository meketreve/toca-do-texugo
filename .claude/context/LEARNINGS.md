---
updated: 2026-11-22
tier: 2
---

# Aprendizados

<!-- TETO: 100 linhas fora de blocos auto. Uma linha por fato, formato grepável: `- [AAAA-MM-DD] [tag] fato — consequência`.
     O que foi tentado ou decidido leva veredito depois da tag: [✓] testado e mantido, [✗] tentado e descartado (nunca apagar), [↻ AAAA-MM-DD] substituído pela entrada dessa data. -->

## Preferências do usuário

- [2026-09-28] [prefs] tudo em português; **comentários e docstrings no código sem acento** — README, textos da interface e mensagens de commit com acento normal
- [2026-11-22] [prefs] `.ps1` é **ASCII puro**, sem exceção: o PowerShell 5.1 lê arquivo sem BOM como ANSI e um travessão (`—`) ou `·` vira erro de sintaxe no meio do script
- [2026-09-28] [privacidade] repo é público: antes de commitar, conferir que nada pessoal vaza — vale até pra exemplo de README (número inventado, não o valor real da máquina)
- [2026-09-28] [prefs] respostas curtas — sem repetir o código na conversa

## Pegadinhas (versão, API, CI)

- [2026-11-22] [windows] `output_name` e `stream_audio` no Sunshine do Windows são **globais**, não por app: é por isso que são duas instâncias, uma por monitor (a do serviço em `:47989` pros jogos, a portátil "PC-Tablet" em `:48989`/web UI `:48990` no virtual)
- [2026-11-22] [windows] `dd_configuration_option = ensure_active` liga o monitor virtual se ele estiver desligado e não mexe nos físicos; `ensure_only_display` **desliga os monitores físicos** enquanto transmite — não usar
- [2026-11-22] [windows] os binários do VDD vêm em `SignedDrivers\x86\VDD` (a pasta "x86" tem conteúdo x64) e o `devcon.exe` em `Dependencies\`; `devcon install Root\MttVDD` só roda como administrador
- [2026-11-22] [windows] o git instalado pelo winget **não entra no PATH da sessão**: `C:\Program Files\Git\cmd\git.exe` existe e o `Get-Command git` falha até reabrir o terminal — script que chama git precisa procurar nesse caminho
- [2026-11-22] [windows] `core.fileMode false` é obrigatório no clone Windows: sem ele todo `.sh` aparece modificado (só sumiu o bit de execução) e o `atualizar-painel.ps1` recusa atualizar por "mudança não commitada"
- [2026-11-22] [sensores] no Windows CPU, disco e consumo saem do **LibreHardwareMonitor** com o web server em `127.0.0.1:8085` e rodando **como administrador** — sem ele os campos voltam `None` e o card mostra o traço, nunca erro
- [2026-11-23] [sensores] [✓] o LHM agora é lido **pela DLL** (`sensores.py` + pythonnet), sem GUI nem web server: a GUI é WinForms pura (`Program.Main` só abre o `MainForm`) e não tem modo headless. Sem admin a leitura **não falha**: volta `cpu=None` e `power=0`, porque temperatura/consumo vêm de MSR via driver PawnIO — por isso a tarefa roda com `RunLevel Highest`
- [2026-11-23] [sensores] [✗] ler NVMe pela DLL do LHM nesta máquina: a `Liteon-512` não expõe SMART (0 sensores em `Storage`), e `Get-StorageReliabilityCounter` sem admin devolve "recurso CIM não disponível" — `nvme_temp` fica `None` e o card mostra o traço
- [2026-11-23] [coleta] [✓] no Windows `psutil` `memory_info` de ~330 processos custa ~1,5 s: a lista de processos foi pra thread própria, senão o `/api/stats` só atualizava a cada 4 s
- [2026-11-23] [coleta] [✓] `time.sleep(1)` no fim da rodada faz o período virar 1 s + custo da rodada; com prazo absoluto (`prazo += 1`) o tick fica no relógio
- [2026-11-23] [coleta] [✗] o GSMTC (`winsdk`) pendura em `asyncio.run` quando um player não responde — sem timeout a thread de coleta morre calada e o painel congela; `_midia_win_lento` roda a corrotina em thread daemon com prazo de 4 s
- [2026-11-23] [coleta] [✓] `psutil.process_iter(["name","memory_info"])` OMITE a chave do `.info` quando o acesso é negado (processo protegido no Windows) — `info["memory_info"]` estourava `KeyError` e derrubava a lista; usar `.get()`. Exceções a tratar: `NoSuchProcess`, `AccessDenied` e `ZombieProcess`
- [2026-11-23] [sensores] [✓] validado ao vivo com o PawnIO instalado: `cpu.temp=62`, `nvme_temp=42`, `cpu.power≈30 W` no `/api/stats`. O NVMe, que sem admin voltava `None`, aparece — era só privilégio, não falta de sensor
- [2026-11-23] [windows] [✓] tarefa agendada recém-criada fica `Ready` com código `267011` ("ainda não executou") e não sobe sozinha até o próximo logon — `Start-ScheduledTask` uma vez resolve; `267009` = rodando
- [2026-11-22] [midia] a capa do GSMTC no Windows não tem URL (é stream): o `plataforma.py` grava em `capa.bin` e serve em `/api/art`, porque o `index.html` só aceita `http(s)` em `art`
- [2026-11-22] [onedrive] no Windows não há journal nem cota: o `onedrive.py` lê processo + tamanho/arquivos da pasta local (a cota exigiria a Graph API) e o card vira "OneDrive (Windows)"
- [2026-09-23] [claude-usage] `~/.config/Claude/plan-usage-history.json` não é formato público, pode mudar sem aviso — falha de leitura devolve `None` e o painel some com a linha
- [2026-09-23] [claude-usage] o arquivo é amostrado de **15 em 15 min** e só com o app de desktop aberto — o histórico tem buracos de horas quando o app fica fechado
- [2026-09-23] [privacidade] o mesmo arquivo tem o campo `org` (id da organização) — ler só `t` e `u`; nunca servir o `org`
- [2026-10-05] [onedrive] aviso "cURL/libcurl 8.5.0 has known HTTP/2 bugs" a cada start do servico e cosmetico: o proprio cliente liga `force_http_11` sozinho e nada quebra; o painel ignora (so `ERROR:` vira `_last_error`) -- nao e bug do projeto
- [2026-09-28] [deploy] mudou `.py` → `systemctl --user restart toca-do-texugo.service`; mudou `index.html` → não precisa, o painel recarrega sozinho
- [2026-09-28] [kick] `followers_count` vem como **string** e a hora da live em **UTC sem fuso** — os dois são convertidos no provider

## Erros a não repetir

- [2026-11-22] [windows] `$x ? $a : $b` não existe no PowerShell 5.1 (é do 7): o script inteiro falha no parse com "Token '?' inesperado" — usar `if`
- [2026-11-22] [windows] `& chrome --dump-dom > arquivo` no PowerShell 5.1 grava UTF-16 e o `ConvertFrom-Json` morre com "JSON primitivo inválido": usar `Start-Process -RedirectStandardOutput` e ler com `[IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)`
- [2026-11-22] [windows] o perfil do Chrome fica travado enquanto um headless antigo está vivo: o `--dump-dom` seguinte sai **vazio e sem erro**. Matar os `chrome --headless` antes de rodar a bancada
- [2026-11-22] [windows] `python -m http.server` em foreground morre junto com o timeout do shell e a bancada passa a receber 0 bytes: subir com `Start-Process -WindowStyle Hidden`
- [2026-10-16] [medidores] classe curta dentro do desenho colide com a do número de fora: o knob do SVG usa `.vl` pro arco do valor e o número grande embaixo do desenho também é `.vl`, então o `querySelector(".vl")` do render achava o SVG primeiro e o número ficava em "—" pra sempre. Peças do desenho levam prefixo (`knob-vl`, `knob-pt`)
- [2026-10-16] [medidores] estrutura montada uma vez com os VALORES dentro: a legenda da bancada só era escrita quando mudava a quantidade de itens, então mostrava o número do primeiro render pra sempre. Montar a casca uma vez e reescrever os valores a cada passo (`leg.children[i].querySelector(".vl")`)
- [2026-10-16] [testes] teste que só olha erro de JS não vê cartão vazio: `renderDashB` engole a exceção de um medidor, e medidor que nunca foi desenhado não gera erro. O `monta-telas.py` reporta quanto cada cartão desenhou (`r.desenho`, o tamanho do `#widgets-b .widget .w-body`), que é o que pega esse caso
- [2026-10-16] [medidores] `addEstilo` entregava os stats CRUS em vez dos itens do medidor: todo estilo acrescentado depois do registro desenhava vazio (ou remontava a lista por conta própria e divergia calado). Agora `medidor()` guarda o `dadosDe` no widget e `addEstilo` embrulha com o mesmo `comDados()` — o estilo novo lê os MESMOS itens, com `curto`/`rodape`/`tag` — consequência: estilo novo não adivinha formato nem duplica lista
- [2026-10-16] [testes] o `--screenshot` do Chrome redimensiona a PÁGINA pro tamanho do print e o `--dump-dom` não: o mesmo teste mede cartões de 510 px no relatório e 548 px no print, e parece bug de grade que não existe — print com `--window-size=1920,1080`, relatório com `1920,1167` (o Chrome desconta ~87 px de janela)
- [2026-10-16] [testes] layout medido antes da fonte carregar não vale: o roteiro do `monta-telas.py` espera 5,2 s de tempo virtual de propósito, senão mede o layout da fonte de reserva

- [2026-10-16] [testes] print headless do clássico mostra "Uso por thread" por cima de "Temperaturas" — é métrica de fonte do Chrome headless, a versão antiga sai igual; na parede está certo. Pra print com tema/perfil: servir o `index.html` com `localStorage` injetado e repassar `/api` pro 8787
- [2026-10-16] [shell] `pkill -f "<trecho>"` mata o próprio shell quando o trecho aparece na linha de comando — ancorar: `pkill -f "^python3 …"`

- [2026-10-16] [editor] células do canvas no fluxo automático da grade: o bloco empurrava as que cobre pra linhas extras e o canvas parecia ter o dobro das linhas — célula com `grid-area` fixo, e linha com a proporção da célula do painel (`edMedeCanvas`)


- [2026-10-15] [medidores] estilo alternativo que remonta a própria lista de dados DIVERGE calado: a temperatura do NVMe virou "SSD NVMe" num estilo e "NVMe" no outro. Medidor declara os itens uma vez (`medidor()`), estilo só desenha
- [2026-10-12] [mudanca-de-pasta] o repo não tem caminho absoluto, mas 3 arquivos FORA dele apontam pra pasta do projeto: `~/.config/systemd/user/toca-do-texugo.service` (`ExecStart`), `~/.config/autostart/toca-do-texugo.desktop` (login) e `~/.local/share/applications/toca-do-texugo.desktop` (menu) — mudou de pasta, corrigir os três + `daemon-reload`; na mudança de 2026-10-11 o do menu passou batido e ficou quebrado
- [2026-10-12] [mudanca-de-pasta] `core.hooksPath .githooks` é por clone e **não** viaja na cópia — depois de mover/clonar, reconfigurar, senão o `pre-commit` que barra credencial em repo público não roda
- [2026-10-12] [chrome] painel "travado" também pode ser a janela do Chrome morta (o serviço segue 200): confere com `wmctrl -lx | awk '$3 ~ /toca-do-texugo$/'` e resolve com `bash abrir-painel.sh`, que reabre ou só reposiciona se já existir — cuidado que o jogo El Texugo da Steam também casa com "texugo" na busca por título
- [2026-10-01] [chrome] painel "travado" nem sempre é a página: se o servidor segue recebendo requisição, parou a composição do Chrome — destrava com o toggle de tela cheia do `wmctrl` (diagnóstico em `BUGS.md`)
- [2026-09-28] [css] `.live` (AO VIVO no cabeçalho) é `inline-flex`: texto quebrado em vários elementos perde os espaços — montar a frase num elemento só e trocar o `innerHTML`
- [2026-09-28] [rede] não servir na rede: o servidor só escuta em `127.0.0.1` e confere o `Host` — o tablet vê o painel pelo vídeo do Sunshine, não por HTTP

- [2026-10-16] [mascote] plataforma que não cabe não é plataforma: o texugo em pé ocupa `MH` ACIMA das patas (o pé fica na borda de cima do cartão), então no tema Linha — que não tem cabeçalho e por isso tem a fileira de cima colada no alto — ele subia metade pra fora da tela. `platforms()` agora pede `rect.top >= MH + 4`; no Atual e no Grafite nada muda (a fileira de cima já começa abaixo do cabeçalho)

## Decisões e o porquê

- [2026-11-07] [acesso] [✗] tablet direto no navegador (`acesso.py`, pareamento por código, SSE, teto de fps — commits 3568ce8, 0929071, d08c7ef, 6aae8b4, 9999bd1) revertido a pedido do dono: o padrão é janela local do Chrome no monitor virtual e uma segunda instância do Sunshine só pro tablet. Pra retomar, `git revert` do revert ou `git show 3568ce8`; as pegadinhas de Chrome 55 e do SSE ficam no histórico desses commits
- [2026-10-16] [editor] [✓] estilo de medidor com o MESMO nome de outro medidor some na prática: o "Rede" do Cérebro (o grafo neural) parecia não existir, porque no catálogo "Rede" é o tráfego (grupo "Rede e disco") e estilo não aparece no catálogo — só no botão "▾" do bloco. Virou "Rede neural"; o id segue `rede` pra não quebrar layout salvo
- [2026-10-16] [medidores] [✓] giro do carretel em JS, no `requestAnimationFrame` que já roda (mascote/viz), e não com `animation-duration`: duração trocada de 1 em 1 s dá um degrau (o disco salta de lento pra rápido), enquanto a velocidade que PERCORRE até a nova acelera e freia como um carretel de verdade, e para sozinha quando a vazão zera. O vinil do card Tocando agora continua em CSS, que é giro constante
- [2026-10-16] [tema] [✓] perfil de tema liga o tema: escolher "Linha · Dados" no seletor de perfil com o Atual ou o Grafite ligado mostrava os cartões na fonte e nas cores do outro tema — a tela e o tema andam em par, nos dois sentidos (`setPerfil` → `setTema`, e `setTema("linha")` → tela da máquina)
- [2026-10-16] [tema] [✓] Linha entra como OPÇÃO, mesmo contrato do Grafite: cores em `data-tema="linha"`, estrutura sob `.l`, Atual intacto. As duas telas do mockup ("mostradores da máquina" e "dados, música e texugo") são PERFIS de medidores de 4×3 — a grade já é 12×6 e o perfil já tem seletor e editor —, semeados por `semeiaLinha()` na primeira vez que o tema liga e sem apagar perfil nenhum
- [2026-10-16] [medidores] [✓] o LAYOUT do desenho é do medidor, não do tema: `.len`, `.lbn`, `.lfd`, `.lpf`, `.lpr`, `.lcl`, `.lrl`, `.lms` e a tipografia dos números ficam fora do `.l` — o tema só põe a cara (cartão, rótulo, canto, cores). Sem isso, escolher um perfil do Linha em outro tema dava cartão vazio, porque o CSS que dá tamanho ao SVG não existia ali
- [2026-10-16] [tema] [✓] no Linha o cabeçalho sai e o que ele mostrava vira o card Relógio: é o que faz o `calcLinhas()` fechar em 6 e a grade ficar 3×2 igual ao mockup. O AO VIVO e o ponto de conexão sobem pro canto do rótulo desse card (a barra lateral está escondida no Linha, então o ponto sumiria). E o layout clássico também cai na grade (`paginaDe`), senão quem está em "Clássico" veria a página do Atual com as cores do Linha
- [2026-10-16] [medidores] [✓] `curto`, `rodape` e `tag` no item do medidor: os mockups pedem número grande com unidade/limite pequenos e rótulo curto ("W", "°C") no mostrador, e o estilo não pode remontar a lista pra isso — o item é declarado UMA vez e o estilo só escolhe o que usar
- [2026-10-16] [fonte] [✓] Barlow Condensed vendorizada em `fontes/` (3 pesos × latin/latin-ext) e servida em `/fontes/<arquivo>` pelo próprio `server.py`, em vez de Google Fonts: o painel não pode depender de internet no boot e a regra da casa é não ter dependência externa. O `@font-face` fica declarado sempre, mas o navegador só baixa o arquivo quando algum elemento usa a família — no Atual e no Grafite nada usa
- [2026-10-16] [config] [✓] página de configurações nunca recebe segredo de volta (só `definido`), e Client ID/key contam como segredo — a tela vai pelo Sunshine e pode estar na live. Segredo vazio = mantém; `null` = apaga

- [2026-10-16] [tema] [✓] Grafite é OPÇÃO (`painel.tema`), não substituto: cores em `data-tema`, estrutura só sob `.g` — o Atual fica byte a byte igual. Trocar de tema recarrega a página (cores do canvas lidas uma vez, página do layout muda)
- [2026-10-16] [tema] [✓] no Grafite o clássico vira outra página (`page-dash-g`), não CSS por cima da antiga: o mockup junta 4 cards num só com abas e muda Redes de lugar — CSS não remonta isso

- [2026-09-28] [kick] [✓] endpoint interno `kick.com/api/v2/channels/<slug>` (sem credencial) — a API oficial exige app OAuth e **não** devolve seguidores, que é o número do card; card conferido com número real em 2026-10-03
- [2026-09-28] [kick] [✗] ler o `kick.com` com `urllib` — o Cloudflare devolve 403; a leitura vai por `curl`
- [2026-09-28] [redes] [✗] Instagram no card de redes — saiu, trocado pela Kick (exigia conta Profissional e token de 60 dias)
- [2026-09-23] [claude-usage] [✓] limites do Claude como **linha no cabeçalho**, não card — o card ia tomar o lugar do painel de redes sociais
- [2026-09-23] [claude-usage] [✓] hora do reset **estimada** pelas viradas do histórico (porcentagem cai ou sai do zero; meio entre as duas amostras + duração da janela) — validado contra 30 dias: 10 de 10 previsões certas, erro mediano 10 min; daí o `~`, arredondar de 5 em 5 min e não mostrar horário quando a virada cai num buraco > 1 h
- [2026-09-19] [chrome] [✓] flags `--disable-backgrounding-occluded-windows` e cia. no `abrir-painel.sh` (0219986) — evitam o throttling por janela oculta, mas não cobrem a parada de composição de 2026-10-01

## Long-term memory

- [2026-11-23] [front] → `memory/front.md` — 16 entradas: testar a página sem a máquina, polyline vs path, `layout` vs PÁGINA, grid implícito, zona morta temporal, `pointerdown`, TTL do `innerHTML`
- [2026-11-23] [texugo-snn] → `memory/texugo-snn.md` — 13 entradas: STDP só no pós-spike, covariância no lugar de limiar fixo, voto por z de Poisson, teto da inibição, escala de tempo
