<#
.SYNOPSIS
    Cria (ou remove) as Tarefas Agendadas do painel no Windows.

.DESCRIPTION
    Equivalente ao systemd --user do Linux. Sao tres tarefas, todas na sessao do usuario
    (o painel precisa de sessao interativa: ele desenha no monitor virtual e abre o Chrome):

      Toca do Texugo - servidor   no logon, sobe o server.py (pythonw, sem janela)
      Toca do Texugo - painel     no logon +2 min, abre o Chrome no monitor virtual
      Toca do Texugo - vigia      a cada 5 min, garante que servidor e janela continuam vivos

    O atraso do painel e para o monitor virtual existir antes do Chrome abrir: se ele ainda
    nao estiver ligado, o Chrome cai no monitor principal.

    Rode uma vez, sem precisar de administrador (tarefas do usuario nao exigem elevacao).

.PARAMETER Remover
    Apaga as tres tarefas.

.PARAMETER Ver
    Mostra o estado das tarefas.

.EXAMPLE
    .\instalar-tarefas.ps1
#>
[CmdletBinding()]
param(
    [switch]$Remover,
    [switch]$Ver
)

$ErrorActionPreference = 'Stop'
$Pasta = $PSScriptRoot
$Abrir = Join-Path $Pasta 'abrir-painel.ps1'
$Powershell = (Get-Command powershell.exe).Source

$tarefas = @{
    'Toca do Texugo - servidor' = @{
        Argumentos = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Abrir`" -Servidor"
        Atraso     = 'PT15S'
        Repeticao  = $null
    }
    'Toca do Texugo - painel' = @{
        Argumentos = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Abrir`""
        Atraso     = 'PT2M'
        Repeticao  = $null
    }
    'Toca do Texugo - vigia' = @{
        Argumentos = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Abrir`""
        Atraso     = 'PT5M'
        Repeticao  = 'PT5M'
    }
}

if ($Remover) {
    foreach ($nome in $tarefas.Keys) {
        if (Get-ScheduledTask -TaskName $nome -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $nome -Confirm:$false
            Write-Host "Removida: $nome"
        }
    }
    exit 0
}

if ($Ver) {
    foreach ($nome in $tarefas.Keys) {
        $t = Get-ScheduledTask -TaskName $nome -ErrorAction SilentlyContinue
        if (-not $t) { "{0}: nao existe" -f $nome; continue }
        $i = Get-ScheduledTaskInfo -TaskName $nome
        "{0}: {1} | ultima {2} (codigo {3}) | proxima {4}" -f $nome, $t.State, $i.LastRunTime, $i.LastTaskResult, $i.NextRunTime
    }
    exit 0
}

if (-not (Test-Path $Abrir)) { throw "Nao achei $Abrir." }

$usuario = "$env:USERDOMAIN\$env:USERNAME"
$config = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 3 `
    -RestartInterval (New-TimeSpan -Minutes 1)

foreach ($nome in $tarefas.Keys) {
    $def = $tarefas[$nome]

    $acao = New-ScheduledTaskAction -Execute $Powershell -Argument $def.Argumentos -WorkingDirectory $Pasta

    # Logon do usuario (nao no boot): o painel depende da sessao grafica.
    $gatilho = New-ScheduledTaskTrigger -AtLogOn -User $usuario
    $gatilho.Delay = $def.Atraso

    if ($def.Repeticao) {
        # UM gatilho so, que espera o atraso e depois repete pelo resto da sessao. Antes daqui
        # eram dois gatilhos no mesmo horario (o vigia rodava duas vezes) e a repeticao tinha
        # Duration = P1D, ou seja, parava de vigiar depois de 24 h.
        $rep = (New-ScheduledTaskTrigger -Once -At (Get-Date).Date `
                -RepetitionInterval (New-TimeSpan -Minutes 5)).Repetition
        $rep.Duration = 'P30D'   # o servico reinicia o contador a cada logon
        $rep.StopAtDurationEnd = $false
        $gatilho.Repetition = $rep
    }
    $gatilhos = @($gatilho)

    $principal = New-ScheduledTaskPrincipal -UserId $usuario -LogonType Interactive -RunLevel Limited

    Unregister-ScheduledTask -TaskName $nome -Confirm:$false -ErrorAction SilentlyContinue
    Register-ScheduledTask -TaskName $nome -Action $acao -Trigger $gatilhos `
        -Principal $principal -Settings $config `
        -Description 'Toca do Texugo: painel no monitor virtual do tablet.' | Out-Null
    Write-Host "Criada: $nome"
}

Write-Host ''
Write-Host 'Pronto. Teste agora, sem esperar o logon:'
Write-Host "  Start-ScheduledTask -TaskName 'Toca do Texugo - servidor'"
Write-Host "  Start-ScheduledTask -TaskName 'Toca do Texugo - painel'"
Write-Host 'Estado:  .\instalar-tarefas.ps1 -Ver'
