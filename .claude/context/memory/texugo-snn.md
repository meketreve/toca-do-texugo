# texugo-snn

Rede de spike com STDP que escolhe o comportamento do mascote (`texugo.py`). Entradas
promovidas do `LEARNINGS.md` em 2026-11-23 (a tag passou de 6 linhas). Veredito junto.

- [2026-10-16] [texugo-snn] sensor `noite` nasceu com o sinal trocado (`0.5 - 0.5·cos` → pico às 15 h) e ninguém viu porque na matriz "noite aceso" parece normal — sensor novo de relógio: conferir o valor numa hora conhecida no `/api/texugo`
- [2026-10-16] [texugo-snn] a inibição lateral vive perto do teto: medido em 120 amostras, 86% dos neurônios ficam acima de 0,3 o tempo todo, então corte fixo marca todo mundo. O que informa é o RELATIVO — o espalhamento entre eles é 0,68 na mediana, e o vencedor é o menos inibido em 70% das amostras
- [2026-10-15] [texugo-snn] inibição lateral divisiva ACUMULA: sem teto < 1 os perdedores chegam a 1.0, que é surdez permanente (carga × 0) e nunca mais disparam nem com limiar no piso — `INIB_MAX = 0.8`
- [2026-10-15] [texugo-snn] limiar grudado no teto = homeostase desligada: o neurônio dispara acima do alvo e vence o voto em qualquer situação. Teto é salvaguarda (60), não faixa de operação
- [2026-10-15] [texugo-snn] escala de tempo é tudo: o domínio do vencedor tem que durar na ordem do comportamento (~1,5 s), a homeostase mais lenta que ele, e a janela do voto com spike suficiente pra z significar algo (5 s a 4 Hz ≈ 20) — errando isso a rede funciona e não aprende nada
- [2026-10-16] [texugo-snn] [✓] o perfil do Cérebro lê o peso MENOS a média da coluna (o mesmo sensor nos outros comportamentos), com piso 0,20 — peso cru faz todo comportamento "preferir" o sensor que se correlaciona com tudo, e sem piso um cérebro de 0 spike já exibe gosto por sorteio (medido: em 500 nascimentos o desvio máximo foi 0,186; gosto aprendido fica entre 0,24 e 0,53)
- [2026-10-15] [texugo-snn] [✓] cérebro no Python (`texugo.py`, thread a 100 Hz), não no `index.html` — STDP precisa de passo de ~10 ms pra janela temporal significar algo (a 1×/s do Collector tudo seria simultâneo) e no servidor os pesos sobrevivem a recarregar a página
- [2026-10-15] [texugo-snn] [✓] entrada são os sinais do painel, não pixel da tela — na máquina o monitor do painel só mostra o painel, então capturar a tela seria circular; os stats já dão 16 canais prontos
- [2026-10-15] [texugo-snn] [✓] sem recompensa: afagar o texugo não treina (STDP puro + homeostase) — a homeostase é que garante que nenhum comportamento morra, que era a preocupação; a personalidade sai sem supervisão
- [2026-10-15] [texugo-snn] [✓] modo nasce em `instinto` — a chave mora no medidor Cérebro, que não está no layout padrão; vir ligado trocaria o comportamento sem o dono ter onde desligar. Aprende nos dois modos
- [2026-10-15] [texugo-snn] [✗] STDP em par pré/pós com depressão a cada spike de entrada — a depressão fica proporcional à TAXA do sensor, não à correlação: cpu/gpu/rede/musica foram a zero e a rede morreu de fome. Virou STDP só no pós-spike (Diehl & Cook)
- [2026-10-15] [texugo-snn] [✗] limiar fixo separando potenciar de deprimir — sensor sempre ligado domina todos os neurônios e sensor que marca uma situação morre antes de especializar alguém. Virou covariância: cada sensor contra a própria média
- [2026-10-15] [texugo-snn] [✗] voto por contagem bruta de spike, e também `votos/max(taxa,piso)` — o primeiro faz o neurônio mais barulhento vencer sempre, o segundo faz um spike solto de neurônio quieto valer mais que empolgação real. Virou z de Poisson `(votos-esperado)/√(esperado+1)`
