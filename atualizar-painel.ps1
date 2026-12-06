<#
.SYNOPSIS
    Traz o painel pro que esta no GitHub e reinicia o servidor so se precisar.

.DESCRIPTION
    Equivalente Windows do atualizar-painel.sh. Mesma regra do Linux: este script nunca
    inventa versao, so segue o ramo. O merge pro main e o portao.

        .\atualizar-painel.ps1            atualiza pro main
        .\atualizar-painel.ps1 <ramo>     atualiza pro ramo dado
        .\atualizar-painel.ps1 -Voltar    desfaz a ultima atualizacao

    `.py` mudou -> reinicia o servidor. So `index.html` mudou -> nao reinicia, a pagina se
    recarrega sozinha pelo /api/version.

.PARAMETER Ramo
    Ramo do GitHub. Padrao: main.

.PARAMETER Voltar
    Volta pro commit que estava antes da ultima atualizacao.

.EXAMPLE
    .\atualizar-painel.ps1
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Ramo = 'main',
    [switch]$Voltar
)

. "$PSScriptRoot\painel-comum.ps1"

function Aviso {
    param([string]$Texto)
    $log = Join-Path (Get-PastaConfig) 'painel.log'
    try { "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Texto" | Add-Content -Path $log -Encoding utf8 } catch {}
    Write-Host $Texto
}

function Get-Git {
    <# O git do PATH, ou o dos pacotes que instalam sem mexer no PATH (Git for Windows, GitHub CLI). #>
    $c = Get-Command git.exe -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    $tentativas = @(
        (Join-Path $env:ProgramFiles 'Git\cmd\git.exe'),
        (Join-Path $env:ProgramFiles 'Git\bin\git.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Git\cmd\git.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Git\cmd\git.exe'),
        (Join-Path $env:LOCALAPPDATA 'GitHubDesktop\app-*\resources\app\git\cmd\git.exe')
    )
    foreach ($t in $tentativas) {
        $achado = Get-ChildItem $t -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($achado) { return $achado.FullName }
    }
    throw 'Nao achei o git. Instale com: winget install --id Git.Git -e'
}

$git = Get-Git
$Anterior = Join-Path (Get-PastaConfig) 'atualizar-anterior'

function Invoke-Git {
    # stderr do git nao e erro: o PowerShell transforma em NativeCommandError e mataria o script.
    param([string[]]$Argumentos)
    $out = & $git @Argumentos 2>&1
    return [pscustomobject]@{ codigo = $LASTEXITCODE; saida = ($out | Out-String).TrimEnd() }
}

Push-Location $script:Raiz
try {
    if ($Voltar) {
        $sha = if (Test-Path $Anterior) { (Get-Content $Anterior -Raw).Trim() } else { '' }
        if (-not $sha) { Write-Host 'Nao ha atualizacao anterior registrada.'; exit 1 }
        $r = Invoke-Git @('reset', '--hard', '--quiet', $sha)
        if ($r.codigo -ne 0) { Write-Host "Nao consegui voltar pro $sha."; exit 1 }
        if (-not (Restart-Painel)) { Aviso 'Voltei, mas o servidor nao respondeu - veja painel.log.erro.' }
        $atual = (Invoke-Git @('log', '--oneline', '--no-decorate', '-1')).saida
        Write-Host "Voltou pro $atual"
        Write-Host 'Atencao: a proxima atualizacao traz o commit de volta. Conserte no GitHub antes.'
        exit 0
    }

    $sujo = (Invoke-Git @('status', '--porcelain')).saida
    if ($sujo) {
        Write-Host 'Ha mudanca nao commitada aqui - resolva antes de atualizar:'
        Write-Host $sujo
        exit 1
    }

    $r = Invoke-Git @('fetch', '--quiet', 'origin', $Ramo)
    if ($r.codigo -ne 0) {
        Aviso "Nao consegui buscar origin/$Ramo - rede fora ou o ramo nao existe."
        exit 1
    }
    $antes = (Invoke-Git @('rev-parse', 'HEAD')).saida
    $depois = (Invoke-Git @('rev-parse', '--verify', '--quiet', "origin/$Ramo")).saida
    if (-not $depois) { Write-Host "Nao existe origin/$Ramo."; exit 1 }

    if ($antes -eq $depois) {
        $atual = (Invoke-Git @('log', '--oneline', '--no-decorate', '-1')).saida
        Write-Host "Ja esta em dia ($Ramo | $atual)."
        exit 0
    }

    # So anda em linha reta: divergiu, quem decide e voce.
    $anc = Invoke-Git @('merge-base', '--is-ancestor', $antes, $depois)
    if ($anc.codigo -ne 0) {
        Write-Host "O que esta aqui nao e ancestral de origin/$Ramo - os dois lados andaram."
        Write-Host 'Resolva a mao; este script so avanca em linha reta.'
        exit 1
    }

    Write-Host 'Vem ai:'
    (Invoke-Git @('log', '--oneline', '--no-decorate', "$antes..$depois")).saida -split "`n" |
        ForEach-Object { Write-Host "  $_" }

    Set-Content -Path $Anterior -Value $antes -Encoding utf8
    $r = Invoke-Git @('merge', '--ff-only', '--quiet', "origin/$Ramo")
    if ($r.codigo -ne 0) { Write-Host 'O merge falhou.'; Write-Host $r.saida; exit 1 }

    # `.py` precisa de restart; `index.html` nao - o painel se recarrega sozinho pelo /api/version
    $mudou = (Invoke-Git @('diff', '--name-only', $antes, 'HEAD')).saida
    if ($mudou -match '(?m)^.*\.py$') {
        if (Restart-Painel) {
            Aviso 'Painel atualizado e servidor reiniciado.'
        } else {
            # A parede nao pode ficar quebrada porque um commit nao sobe: volta sozinho
            Write-Host 'O servidor nao respondeu depois do restart - voltando pro que estava.'
            Invoke-Git @('reset', '--hard', '--quiet', $antes) | Out-Null
            if (Restart-Painel) {
                Aviso 'Atualizacao desfeita: o servidor nao subiu com a versao nova.'
            } else {
                Aviso 'Desfiz a atualizacao e mesmo assim o servidor nao responde - veja o log.'
            }
            exit 1
        }
    } else {
        Aviso 'Painel atualizado - a pagina se recarrega sozinha em alguns segundos.'
    }
} finally {
    Pop-Location
}
