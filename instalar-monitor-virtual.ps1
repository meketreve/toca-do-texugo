<#
.SYNOPSIS
    Instala o monitor virtual do painel (Virtual Display Driver) no Windows.

.DESCRIPTION
    No Linux o monitor virtual era o ConnectedMonitor + CustomEDID do driver NVIDIA. No
    Windows o equivalente e um driver IDD (Indirect Display Driver). Este script usa o
    Virtual Display Driver (VirtualDrivers/Virtual-Display-Driver), ja baixado pelo winget:

        winget install --id VirtualDrivers.Virtual-Display-Driver -e

    Ele copia os arquivos assinados para C:\VirtualDisplayDriver, escreve o vdd_settings.xml
    com um monitor 1920x1080 a 60 Hz e instala o driver via devcon. A instalacao de driver
    exige administrador: rode este script num PowerShell "como administrador".

    O driver cria o monitor; a POSICAO no desktop virtual (a direita do principal, por
    exemplo) e do Windows, em Configuracoes > Sistema > Video. Depois de posicionar, rode
    .\abrir-painel.ps1 -Ver para pegar as coordenadas e fixe no config.json:

        "monitor_virtual": { "x": 1920, "y": 0, "w": 1920, "h": 1080 }

.PARAMETER Remover
    Desinstala o monitor virtual (para antes de atualizar o driver da NVIDIA).

.PARAMETER Reinstalar
    Reinstala por cima, sem desinstalar antes. Util quando o XML mudou.

.EXAMPLE
    # PowerShell como administrador
    .\instalar-monitor-virtual.ps1
#>
[CmdletBinding()]
param(
    [switch]$Remover,
    [switch]$Reinstalar
)

$ErrorActionPreference = 'Stop'
$Destino = 'C:\VirtualDisplayDriver'
$IdDispositivo = 'Root\MttVDD'

function Get-PacoteVdd {
    <# Pasta onde o winget extraiu o VDD Control (ele vem junto com os drivers assinados). #>
    $raiz = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
    $pasta = Get-ChildItem $raiz -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'VirtualDrivers.Virtual-Display-Driver*' } |
        Select-Object -First 1
    if (-not $pasta) {
        throw "Nao achei o pacote do Virtual Display Driver. Rode primeiro: winget install --id VirtualDrivers.Virtual-Display-Driver -e"
    }
    return $pasta.FullName
}

function Confirmar-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    if (-not $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Este script precisa de administrador: abra o PowerShell com "Executar como administrador".'
    }
}

$devcon = Join-Path $Destino 'devcon.exe'

if ($Remover) {
    Confirmar-Admin
    if (-not (Test-Path $devcon)) { throw "Nao achei $devcon." }
    & $devcon remove $IdDispositivo
    Write-Host 'Monitor virtual removido. Reinicie o PC se ele ainda aparecer nas Configuracoes.'
    exit 0
}

Confirmar-Admin

$pacote = Get-PacoteVdd
$origem = Join-Path $pacote 'SignedDrivers\x86\VDD'  # "x86" e o nome da pasta; os binarios sao x64
if (-not (Test-Path (Join-Path $origem 'MttVDD.inf'))) {
    throw "Pacote incompleto: nao achei $origem\MttVDD.inf."
}

New-Item -ItemType Directory -Force -Path $Destino | Out-Null
foreach ($arq in 'MttVDD.inf', 'MttVDD.dll', 'mttvdd.cat') {
    Copy-Item (Join-Path $origem $arq) (Join-Path $Destino $arq) -Force
}
Copy-Item (Join-Path $pacote 'Dependencies\devcon.exe') (Join-Path $Destino 'devcon.exe') -Force

# Resolucao unica, 60 Hz. O painel foi desenhado para 1920x1080; o tablet recebe essa mesma
# imagem, entao nao ha ganho em oferecer 144 Hz ao Windows.
$settings = Join-Path $Destino 'vdd_settings.xml'
if (-not (Test-Path $settings)) {
    $xml = @'
<?xml version='1.0' encoding='utf-8'?>
<vdd_settings>
    <monitors>
        <count>1</count>
    </monitors>
    <gpu>
        <friendlyname>default</friendlyname>
    </gpu>
    <global>
        <g_refresh_rate>60</g_refresh_rate>
    </global>
    <resolutions>
        <resolution>
            <width>1920</width>
            <height>1080</height>
            <refresh_rate>60</refresh_rate>
        </resolution>
    </resolutions>
    <options>
        <CustomEdid>false</CustomEdid>
        <PreventSpoof>false</PreventSpoof>
        <EdidCeaOverride>false</EdidCeaOverride>
        <HardwareCursor>true</HardwareCursor>
        <SDR10bit>false</SDR10bit>
        <HDRPlus>false</HDRPlus>
        <logging>true</logging>
        <debuglogging>false</debuglogging>
    </options>
</vdd_settings>
'@
    Set-Content -Path $settings -Value $xml -Encoding utf8
    Write-Host "Escrevi $settings (1 monitor 1920x1080 @ 60 Hz)."
} else {
    Write-Host "Mantive o $settings que ja existia."
}

if ($Reinstalar) {
    & $devcon update (Join-Path $Destino 'MttVDD.inf') $IdDispositivo
} else {
    & $devcon install (Join-Path $Destino 'MttVDD.inf') $IdDispositivo
}
if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 1) {  # 1 = reinicio necessario, mas instalou
    throw "O devcon falhou (codigo $LASTEXITCODE). Veja C:\Windows\INF\setupapi.dev.log."
}

Start-Sleep -Seconds 2
$telas = Get-PnpDevice | Where-Object { $_.FriendlyName -match 'Virtual Display' }
if (-not $telas) {
    Write-Warning 'O driver nao apareceu em Gerenciador de Dispositivos > Adaptadores de video. Reinicie o PC.'
    exit 1
}

Write-Host ''
Write-Host 'Monitor virtual instalado. Proximos passos:'
Write-Host '  1. Configuracoes > Sistema > Video: escolha o monitor virtual, resolucao 1920x1080,'
Write-Host '     escala 100%, e posicione ao lado do principal (arrastando na tela de cima).'
Write-Host '  2. Rode:  .\abrir-painel.ps1 -Ver   (mostra as coordenadas e o nome do monitor)'
Write-Host '  3. Copie as coordenadas para o config.json (campo monitor_virtual) e suba o Sunshine do tablet.'
