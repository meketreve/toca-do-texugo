<#
.SYNOPSIS
    Instala o Sunshine do tablet: uma segunda instancia, so para o monitor virtual.

.DESCRIPTION
    No Windows o Sunshine nao tem "uma saida por aplicativo": `output_name` e `stream_audio`
    sao globais. Como voce tambem joga pelo Moonlight no monitor fisico, a saida e ter duas
    instancias, igual ao monitor-virtual-tablet do Linux:

      Sunshine servico (47989) ......... monitor fisico  -> Moonlight dos jogos
      Sunshine "PC-Tablet" (48989) ...... monitor virtual -> Moonlight do tablet

    Esta segunda e uma copia portatil: pasta propria, config propria, chaves proprias, porta
    propria. Ela roda na sessao do usuario (Tarefa Agendada no logon), nao como servico, para
    nao brigar com a instalacao oficial.

    O `output_name` precisa do device_id do monitor virtual, que so existe depois de instalar
    o driver (ver instalar-monitor-virtual.ps1) e reiniciar o Sunshine uma vez para ele listar
    o monitor. Se voce nao passar -Dispositivo, o script tenta descobrir pelo log.

.PARAMETER Dispositivo
    device_id do monitor virtual, com chaves: "{64243705-4020-5895-b923-adc862c3457e}".
    Sai do log do Sunshine ("Currently available display devices") ou do `.\abrir-painel.ps1 -Ver`.

.PARAMETER Destino
    Onde instalar a copia. Padrao: C:\Tools\Sunshine-Tablet

.PARAMETER Porta
    Porta base. Padrao 48989 (web UI em 48990).

.PARAMETER SemTarefa
    Nao cria a Tarefa Agendada; so instala os arquivos e a config.

.PARAMETER Remover
    Para a instancia e apaga a pasta (pede confirmacao).

.EXAMPLE
    .\instalar-sunshine-tablet.ps1
.EXAMPLE
    .\instalar-sunshine-tablet.ps1 -Dispositivo '{64243705-4020-5895-b923-adc862c3457e}'
#>
[CmdletBinding()]
param(
    [string]$Dispositivo,
    [string]$Destino = 'C:\Tools\Sunshine-Tablet',
    [int]$Porta = 48989,
    [switch]$SemTarefa,
    [switch]$Remover
)

$ErrorActionPreference = 'Stop'
$Origem = 'C:\Program Files\Sunshine'
$Tarefa = 'Toca do Texugo - Sunshine tablet'

function Achar-DispositivoVirtual {
    <# Le o device_id do monitor virtual no log do Sunshine (a lista sai no startup). #>
    $log = Join-Path $Origem 'config\sunshine.log'
    if (-not (Test-Path $log)) { return $null }
    $texto = Get-Content $log -Raw
    # O log traz um bloco JSON por monitor, com "edid" aninhado: o padrao tem que aceitar
    # chaves de um nivel dentro do bloco, senao [^{}]* para no edid e nao casa nada.
    $blocos = [regex]::Matches($texto, '"device_id"\s*:\s*"(\{[0-9a-fA-F-]+\})"(?:[^{}]|\{[^{}]*\})*?"friendly_name"\s*:\s*"([^"]*)"')
    $achados = foreach ($m in $blocos) {
        [pscustomobject]@{ id = $m.Groups[1].Value; nome = $m.Groups[2].Value }
    }
    # Prefere o que tem cara de virtual; se nao houver, devolve o ultimo (o VDD costuma ser o
    # mais novo da lista, e o unico que sobra depois dos fisicos).
    $virtual = $achados | Where-Object { $_.nome -match 'virtual|MTT|VDD' } | Select-Object -First 1
    if ($virtual) { return $virtual }
    return $null
}

if ($Remover) {
    if (Get-ScheduledTask -TaskName $Tarefa -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $Tarefa -Confirm:$false
        Write-Host "Tarefa removida: $Tarefa"
    }
    Get-Process sunshine -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -like "$Destino*" } |
        Stop-Process -Force
    if (Test-Path $Destino) {
        Remove-Item $Destino -Recurse -Force
        Write-Host "Pasta apagada: $Destino"
    }
    exit 0
}

if (-not (Test-Path (Join-Path $Origem 'sunshine.exe'))) {
    throw "Nao achei o Sunshine em $Origem. Instale o Sunshine primeiro."
}

# --- copia portatil -------------------------------------------------------------------
# Fecha a instancia antes de copiar: o sunshine.exe em execucao fica travado e o
# Copy-Item estoura "processo nao pode acessar o arquivo".
$rodando = Get-Process sunshine -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$Destino*" }
if ($rodando) {
    foreach ($p in $rodando) {
        Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
    }
    Write-Host "Parei a instancia do tablet (pid $($rodando.Id -join ', ')) para copiar."
    # O .exe leva um instante para soltar o arquivo depois do Stop-Process.
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 250
        $ainda = Get-Process sunshine -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$Destino*" }
        if (-not $ainda) { break }
    }
}

if (-not (Test-Path $Destino)) { New-Item -ItemType Directory -Force -Path $Destino | Out-Null }
Copy-Item (Join-Path $Origem 'sunshine.exe') (Join-Path $Destino 'sunshine.exe') -Force
foreach ($d in 'assets', 'scripts') {
    $de = Join-Path $Origem $d
    if (Test-Path $de) { Copy-Item $de $Destino -Recurse -Force }
}
Write-Host "Copia do Sunshine em $Destino"

# --- device_id do monitor virtual -----------------------------------------------------
if (-not $Dispositivo) {
    $achado = Achar-DispositivoVirtual
    if ($achado) {
        $Dispositivo = $achado.id
        Write-Host "Monitor virtual encontrado no log: $($achado.nome) = $Dispositivo"
    }
}
if (-not $Dispositivo) {
    Write-Warning @'
Nao achei o monitor virtual. O Sunshine so lista os monitores quando inicia, entao:
  1. instale o driver (.\instalar-monitor-virtual.ps1, como administrador);
  2. reinicie o servico (Restart-Service SunshineService);
  3. rode este script de novo.

Ou passe o device_id na mao:  -Dispositivo "{...}"
Sem ele, o Sunshine do tablet usa o monitor padrao do Windows (o principal), e o tablet
mostraria o desktop fisico em vez do painel.
'@
    $Dispositivo = ''
}

# --- config ---------------------------------------------------------------------------
$confDir = Join-Path $Destino 'config'
New-Item -ItemType Directory -Force -Path $confDir | Out-Null
$conf = Join-Path $confDir 'sunshine.conf'

$linhas = @(
    '# Toca do Texugo: Sunshine do tablet (monitor virtual). Gerado por instalar-sunshine-tablet.ps1',
    'locale = pt_BR',
    'sunshine_name = PC-Tablet',
    "port = $Porta",
    ''
    '# Qual monitor transmitir: o virtual, pelo device_id. No Windows este campo e global,',
    '# por isso a segunda instancia em vez de um app a mais na instalacao principal.',
    "output_name = $Dispositivo"
    ''
    '# Garante o monitor virtual ligado antes de capturar. NAO use ensure_only_display:',
    '# ele apaga os monitores fisicos enquanto o tablet esta conectado.',
    'dd_configuration_option = ensure_active',
    'dd_resolution_option = manual',
    'dd_manual_resolution = 1920x1080',
    'dd_refresh_rate_option = manual',
    'dd_manual_refresh_rate = 60',
    'dd_hdr_option = disabled',
    ''
    '# Tablet nao toca audio nem usa gamepad: o painel e so imagem e toque.',
    '# O mouse fica LIGADO de proposito: no Moonlight o dedo chega como mouse, e o painel',
    '# tem botoes (agenda, atalhos, modo do texugo).',
    'stream_audio = disabled',
    'controller = disabled'
    ''
    '# WGC nao funciona no servico; o ddx e o caminho normal no Windows.',
    'capture = ddx',
    'encoder = nvenc',
    'min_log_level = info'
)
Set-Content -Path $conf -Value ($linhas -join "`r`n") -Encoding utf8
Write-Host "Config escrita em $conf"

# apps.json: um app so, o Desktop. O painel ja esta aberto no monitor virtual.
$apps = @(
    '{'
    '  "env": {},'
    '  "apps": ['
    '    {'
    '      "name": "Painel",'
    '      "image-path": "desktop.png"'
    '    }'
    '  ]'
    '}'
) -join "`r`n"
Set-Content -Path (Join-Path $confDir 'apps.json') -Value $apps -Encoding utf8

# --- tarefa no logon ------------------------------------------------------------------
$exe = Join-Path $Destino 'sunshine.exe'
if (-not $SemTarefa) {
    $usuario = "$env:USERDOMAIN\$env:USERNAME"
    $acao = New-ScheduledTaskAction -Execute $exe -WorkingDirectory $Destino
    $gatilho = New-ScheduledTaskTrigger -AtLogOn -User $usuario
    # O monitor virtual precisa existir antes de o Sunshine abrir a captura.
    $gatilho.Delay = 'PT40S'
    $config = New-ScheduledTaskSettingsSet `
        -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
    $principal = New-ScheduledTaskPrincipal -UserId $usuario -LogonType Interactive -RunLevel Limited
    Unregister-ScheduledTask -TaskName $Tarefa -Confirm:$false -ErrorAction SilentlyContinue
    Register-ScheduledTask -TaskName $Tarefa -Action $acao -Trigger $gatilho `
        -Principal $principal -Settings $config `
        -Description 'Sunshine do tablet: transmite o monitor virtual para o Moonlight.' | Out-Null
    Write-Host "Tarefa criada: $Tarefa"
}

Write-Host ''
Write-Host 'Proximos passos:'
Write-Host "  1. Abra https://localhost:$($Porta + 1) e crie usuario e senha desta instancia."
Write-Host "     (Sao separados da instalacao principal, de proposito.)"
Write-Host "  2. No Moonlight do tablet, adicione o PC e force a porta: <IP>:$Porta"
Write-Host "  3. Pareie pelo PIN que aparecer em https://localhost:$($Porta + 1)"
Write-Host ''
Write-Host "Teste agora:  Start-Process '$exe' -WorkingDirectory '$Destino'"
Write-Host 'Log:          ' (Join-Path $confDir 'sunshine.log')
