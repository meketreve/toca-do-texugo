<#
.SYNOPSIS
    Instala o coletor de sensores (sensores.py) e registra a tarefa que o mantem no ar.

.DESCRIPTION
    Temperatura e consumo da CPU no Windows nao saem de nenhuma API publica: precisam ler MSR,
    e para isso existe um driver de kernel. Quem faz isso em software livre e o
    LibreHardwareMonitor (MPL-2.0), cuja DLL o sensores.py carrega pelo pythonnet.

    O driver (PawnIO) so abre os MSRs COMO ADMINISTRADOR -- sem elevacao a temperatura volta
    nula e o consumo zero. Por isso a tarefa "Toca do Texugo - sensores" roda com RunLevel
    Highest e o coletor serve 127.0.0.1:8085, que o server.py ja consulta.

    Este script PRECISA de um PowerShell como administrador.

.PARAMETER Remover
    Apaga a tarefa e o coletor. Nao desinstala o PawnIO nem apaga a DLL.

.PARAMETER Ver
    Mostra o estado da tarefa e a ultima leitura do coletor.

.EXAMPLE
    .\instalar-sensores.ps1
#>
[CmdletBinding()]
param(
    [switch]$Remover,
    [switch]$Ver
)

$ErrorActionPreference = 'Stop'
$Pasta = $PSScriptRoot
$Nome = 'Toca do Texugo - sensores'
$Destino = Join-Path $env:LOCALAPPDATA 'LibreHardwareMonitor'
$Coletor = Join-Path $Pasta 'sensores.py'
$Python = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe'
if (-not (Test-Path $Python)) { $Python = (Get-Command python.exe).Source }
$Pythonw = Join-Path (Split-Path $Python) 'pythonw.exe'
if (-not (Test-Path $Pythonw)) { $Pythonw = $Python }

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Ver-Sensores {
    $t = Get-ScheduledTask -TaskName $Nome -ErrorAction SilentlyContinue
    if (-not $t) { "${Nome}: nao existe"; return }
    $i = Get-ScheduledTaskInfo -TaskName $Nome
    "{0}: {1} | ultima {2} (codigo {3})" -f $Nome, $t.State, $i.LastRunTime, $i.LastTaskResult
    try {
        $d = Invoke-RestMethod 'http://127.0.0.1:8085/data.json' -TimeoutSec 4
        "leitura: cpu={0} nvme={1} power={2}" -f $d.cpu, $d.nvme, $d.power
        if ($d.erros) { "avisos: " + ($d.erros -join '; ') }
    } catch {
        "coletor fora do ar em 127.0.0.1:8085"
    }
}

if ($Ver) { Ver-Sensores; exit 0 }

if ($Remover) {
    Unregister-ScheduledTask -TaskName $Nome -Confirm:$false -ErrorAction SilentlyContinue
    Get-CimInstance Win32_Process -Filter "Name like '%python%'" |
        Where-Object { $_.CommandLine -like '*sensores.py*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    "Removida: $Nome"
    exit 0
}

if (-not (Test-Admin)) {
    throw ('Precisa de administrador: o driver dos sensores nao abre os MSRs sem elevacao.' +
           ' Abra o PowerShell como administrador e rode de novo.')
}
if (-not (Test-Path $Coletor)) { throw "Nao achei $Coletor." }

# 1. pythonnet: e o que carrega a DLL do LibreHardwareMonitor dentro do Python.
& $Python -m pip install --quiet --upgrade pythonnet
if ($LASTEXITCODE -ne 0) { throw 'Falhou o pip install pythonnet.' }

# 2. DLL do LibreHardwareMonitor (so a biblioteca; a GUI nao e usada).
$dll = Join-Path $Destino 'LibreHardwareMonitorLib.dll'
if (-not (Test-Path $dll)) {
    Write-Host 'Baixando o LibreHardwareMonitor (v0.9.6)...'
    $zip = Join-Path $env:TEMP 'lhm.zip'
    Invoke-WebRequest -UseBasicParsing -TimeoutSec 180 `
        -Uri 'https://github.com/LibreHardwareMonitor/LibreHardwareMonitor/releases/download/v0.9.6/LibreHardwareMonitor.zip' `
        -OutFile $zip
    Expand-Archive -Path $zip -DestinationPath $Destino -Force
    Remove-Item $zip -Force
}
if (-not (Test-Path $dll)) { throw "A DLL nao apareceu em $Destino." }

# 3. Driver PawnIO: sem ele a DLL abre, mas nenhum MSR responde.
$pawn = Get-ChildItem 'C:\Windows\System32\drivers' -Filter 'PawnIO*.sys' -ErrorAction SilentlyContinue
if (-not $pawn) {
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
        throw 'Falta o driver PawnIO e o winget nao esta no PATH. Instale o PawnIO a mao: https://pawnio.eu'
    }
    Write-Host 'Instalando o driver PawnIO (winget)...'
    & winget.exe install --id namazso.PawnIO --accept-package-agreements --accept-source-agreements --silent
}

# 4. Tarefa elevada: o coletor precisa de admin em toda subida, nao so na instalacao.
$acao = New-ScheduledTaskAction -Execute $Pythonw -Argument 'sensores.py' -WorkingDirectory $Pasta
$gatilho = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$gatilho.Delay = 'PT45S'   # o servidor do painel sobe antes e ja encontra o coletor
$config = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" `
    -LogonType Interactive -RunLevel Highest

Unregister-ScheduledTask -TaskName $Nome -Confirm:$false -ErrorAction SilentlyContinue
Register-ScheduledTask -TaskName $Nome -Action $acao -Trigger $gatilho `
    -Principal $principal -Settings $config `
    -Description 'Toca do Texugo: sensores de hardware (LibreHardwareMonitor) em 127.0.0.1:8085.' | Out-Null
Write-Host "Criada: $Nome"

Write-Host ''
Write-Host 'Teste agora:'
Write-Host "  Start-ScheduledTask -TaskName '$Nome'"
Write-Host '  .\instalar-sensores.ps1 -Ver'
