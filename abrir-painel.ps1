<#
.SYNOPSIS
    Abre o Toca do Texugo em tela cheia no monitor virtual (o do tablet).

.DESCRIPTION
    Equivalente Windows do abrir-painel.sh. Faz, em ordem:
      1. sobe o servidor (pythonw, sem console) se ele nao estiver no ar;
      2. descobre onde esta o monitor virtual (config.json -> monitor_virtual, senao deteccao);
      3. abre o Chrome em modo aplicativo, em tela cheia, naquele monitor, com as flags que
         impedem o navegador de congelar a pagina quando ele nao e a janela "focada".

    Sem -Forcar ele e idempotente: se a janela ja esta no lugar, nao faz nada (serve para a
    Tarefa Agendada rodar de tempos em tempos como watchdog).

.PARAMETER Forcar
    Fecha a janela do painel (se houver) e abre de novo. E o "destravar" do Linux.

.PARAMETER Servidor
    So garante o servidor no ar; nao mexe no Chrome.

.PARAMETER SemTelaCheia
    Abre em janela, no tamanho do monitor. Util para ver a barra de titulo e fechar na mao.

.PARAMETER Ver
    Mostra o que o script esta vendo (monitores, janela, servidor) e nao muda nada.

.EXAMPLE
    .\abrir-painel.ps1
.EXAMPLE
    .\abrir-painel.ps1 -Forcar
#>
[CmdletBinding()]
param(
    [switch]$Forcar,
    [switch]$Servidor,
    [switch]$SemTelaCheia,
    [switch]$Ver
)

. "$PSScriptRoot\painel-comum.ps1"

function Aviso {
    <# Aviso na tela e no log. Sem console (tarefa agendada) so o log recebe. #>
    param([string]$Texto)
    $log = Join-Path (Get-PastaConfig) 'painel.log'
    try { "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Texto" | Add-Content -Path $log -Encoding utf8 } catch {}
    Write-Host $Texto
}

if ($Ver) {
    "Servidor no ar: $(Test-Painel)"
    "Pasta de config: $(Get-PastaConfig)"
    "Perfil do Chrome: $(Get-PerfilChrome)"
    '--- monitores ---'
    Show-Telas
    $j = Get-JanelaPainel
    if ($j) { "Janela do painel: $($j.x),$($j.y) $($j.w)x$($j.h) (pid $($j.pid))" }
    else { 'Janela do painel: nao encontrada' }
    try { "Tela escolhida: " + ((Get-TelaVirtual) | ConvertTo-Json -Compress) } catch { "Tela escolhida: $($_.Exception.Message)" }
    return
}

if (-not (Start-Painel)) {
    Aviso 'O servidor nao subiu - veja painel.log.erro na pasta de config.'
    exit 1
}
if ($Servidor) { return }

try {
    $tela = Get-TelaVirtual
} catch {
    Aviso "Nao consegui descobrir o monitor: $($_.Exception.Message)"
    exit 1
}

# O servidor pode nao estar pronto para desenhar na primeira vez (nvidia-smi, LHM): a pagina
# espera sozinha, entao nao precisa atrasar a abertura aqui.

Start-ChromePainel -Tela $tela -Forcar:$Forcar -SemTelaCheia:$SemTelaCheia | Out-Null

# Confirma que a janela apareceu e caiu no monitor certo; se nao, tenta uma vez reabrindo. O
# Chrome leva alguns segundos na primeira vez (perfil novo), por isso a espera e generosa.
for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Milliseconds 500
    $janela = Get-JanelaPainel
    if ($janela) { break }
}
if (-not $janela) {
    Aviso 'A janela do painel nao apareceu. Rodando de novo com -Forcar.'
    Start-ChromePainel -Tela $tela -Forcar -SemTelaCheia:$SemTelaCheia | Out-Null
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Milliseconds 500
        $janela = Get-JanelaPainel
        if ($janela) { break }
    }
}
if (-not $janela) {
    Aviso 'Desisti: a janela do Chrome nao abriu. Tente .\abrir-painel.ps1 -Ver.'
    exit 1
}
if (-not (Test-Posicao $janela $tela)) {
    Aviso "A janela abriu em $($janela.x),$($janela.y) $($janela.w)x$($janela.h), nao no monitor do tablet ($($tela.x),$($tela.y) $($tela.w)x$($tela.h))."
    Aviso 'Se o monitor virtual nao estiver ligado, o Chrome cai no principal. Confira .\abrir-painel.ps1 -Ver.'
    exit 1
}
Aviso "Painel aberto em $($tela.w)x$($tela.h) ($($tela.nome))."
