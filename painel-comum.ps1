# Funcoes comuns dos scripts do painel no Windows.
#
# Os scripts .ps1 sao o equivalente do abrir-painel.sh/atualizar-painel.sh do Linux. Tudo que
# precisa saber onde esta o monitor virtual, a pasta de config ou o Chrome mora aqui.
#
# Uso: . "$PSScriptRoot\painel-comum.ps1"

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$script:URL = 'http://127.0.0.1:8787'
$script:Raiz = $PSScriptRoot
$script:Marcador = 'toca-do-texugo'  # ultimo pedaco da pasta de config e do perfil do Chrome

# ------------------------------------------------------------------ descoberta do sistema

if (-not ([System.Management.Automation.PSTypeName]'PainelTelas').Type) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public class PainelTelaInfo {
    public string Nome;       // \\.\DISPLAY3
    public string Adaptador;  // nome da placa
    public string Monitor;    // id do monitor (\\?\DISPLAY#...)
    public string Descricao;  // descricao do monitor
    public int X, Y, L, A;
    public bool Principal;
}

public class PainelTelas {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public ushort dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public uint dmFields;
        public int dmPositionX, dmPositionY;
        public uint dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public ushort dmLogPixels;
        public uint dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public uint dmICMMethod, dmICMIntent, dmMediaType, dmDitherType;
        public uint dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplayDevices(string lpDevice, uint iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, uint dwFlags);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplaySettings(string lpszDeviceName, int iModeNum, ref DEVMODE lpDevMode);

    const int ATTACHED = 0x1;
    const int PRIMARY = 0x4;

    public static PainelTelaInfo[] Listar() {
        var saida = new List<PainelTelaInfo>();
        for (uint i = 0; ; i++) {
            var dd = new DISPLAY_DEVICE();
            dd.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
            if (!EnumDisplayDevices(null, i, ref dd, 0)) break;
            if ((dd.StateFlags & ATTACHED) == 0) continue;
            var dm = new DEVMODE();
            dm.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
            if (!EnumDisplaySettings(dd.DeviceName, -1, ref dm)) continue;
            var mon = new DISPLAY_DEVICE();
            mon.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
            EnumDisplayDevices(dd.DeviceName, 0, ref mon, 0);
            saida.Add(new PainelTelaInfo {
                Nome = dd.DeviceName,
                Adaptador = dd.DeviceString,
                Monitor = mon.DeviceID,
                Descricao = mon.DeviceString,
                X = dm.dmPositionX, Y = dm.dmPositionY,
                L = (int)dm.dmPelsWidth, A = (int)dm.dmPelsHeight,
                Principal = (dd.StateFlags & PRIMARY) != 0,
            });
        }
        return saida.ToArray();
    }
}

public class PainelJanela {
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr hWnd, out RECT r);

    [DllImport("user32.dll")]
    public static extern bool IsZoomed(IntPtr hWnd);

    public static int[] Retangulo(IntPtr h) {
        RECT r;
        if (!GetWindowRect(h, out r)) return null;
        return new int[] { r.Left, r.Top, r.Right - r.Left, r.Bottom - r.Top };
    }
}
'@
}

function Get-PastaConfig {
    <# Pasta dos arquivos privados: %LOCALAPPDATA%\toca-do-texugo (o mesmo que plataforma.py). #>
    $base = $env:LOCALAPPDATA
    if (-not $base) { $base = Join-Path $env:USERPROFILE 'AppData\Local' }
    $pasta = Join-Path $base $script:Marcador
    if (-not (Test-Path $pasta)) { New-Item -ItemType Directory -Force -Path $pasta | Out-Null }
    return $pasta
}

function Get-Config {
    <# config.json da pasta de config, ou objeto vazio se nao existir (ver config.exemplo.json). #>
    $arq = Join-Path (Get-PastaConfig) 'config.json'
    if (-not (Test-Path $arq)) { return [pscustomobject]@{} }
    try {
        return Get-Content $arq -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        Write-Warning "config.json invalido ($arq): $($_.Exception.Message)"
        return [pscustomobject]@{}
    }
}

function Get-Python {
    <# pythonw (sem console) ou python, do PATH ou das pastas padrao do instalador. #>
    param([switch]$Janela)
    $nomes = @('python.exe')
    if ($Janela) { $nomes = @('pythonw.exe', 'python.exe') }
    foreach ($n in $nomes) {
        $c = Get-Command $n -ErrorAction SilentlyContinue
        if ($c) { return $c.Source }
    }
    $bases = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Python'),
        $env:ProgramFiles,
        ${env:ProgramFiles(x86)}
    ) | Where-Object { $_ }
    foreach ($b in $bases) {
        $achado = Get-ChildItem $b -Filter 'python*' -Directory -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending
        foreach ($d in $achado) {
            foreach ($n in $nomes) {
                $exe = Join-Path $d.FullName $n
                if (Test-Path $exe) { return $exe }
            }
        }
    }
    throw "Nao achei o Python. Instale o Python 3 e marque 'Add to PATH'."
}

function Get-Chrome {
    foreach ($caminho in @(
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'),
        (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe'),
        (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe')
    )) {
        if ($caminho -and (Test-Path $caminho)) { return $caminho }
    }
    throw "Nao achei o Chrome nem o Edge."
}

# ------------------------------------------------------------------ servidor

function Test-Painel {
    <# O servidor esta respondendo? #>
    try {
        $r = Invoke-WebRequest -Uri "$script:URL/api/stats" -UseBasicParsing -TimeoutSec 2
        return ($r.StatusCode -eq 200)
    } catch {
        return $false
    }
}

function Get-ProcessosPainel {
    <# Processos python rodando o server.py deste checkout. #>
    $alvo = Join-Path $script:Raiz 'server.py'
    return @(Get-CimInstance Win32_Process -Filter "Name='python.exe' OR Name='pythonw.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -and $_.CommandLine -like "*$alvo*" })
}

function Start-Painel {
    <# Sobe o servidor se ele nao estiver no ar e espera responder. $false = nao subiu. #>
    param([int]$Espera = 40)
    if (Test-Painel) { return $true }
    $log = Join-Path (Get-PastaConfig) 'painel.log'
    $py = Get-Python -Janela
    Start-Process -FilePath $py `
        -ArgumentList @('server.py') `
        -WorkingDirectory $script:Raiz `
        -WindowStyle Hidden `
        -RedirectStandardOutput $log `
        -RedirectStandardError "$log.erro"
    for ($i = 0; $i -lt $Espera; $i++) {
        Start-Sleep -Seconds 1
        if (Test-Painel) { return $true }
    }
    Write-Warning "O painel nao respondeu em $Espera s. Veja $log.erro"
    return $false
}

function Stop-Painel {
    foreach ($p in Get-ProcessosPainel) {
        Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
    }
    for ($i = 0; $i -lt 20; $i++) {
        if (-not (Test-Painel)) { return }
        Start-Sleep -Milliseconds 250
    }
}

function Restart-Painel {
    <# Reinicia e confirma que voltou. $false = nao subiu. #>
    Stop-Painel
    return (Start-Painel)
}

# ------------------------------------------------------------------ monitor virtual

function Get-Telas {
    <# Monitores ligados agora, com posicao no desktop virtual. #>
    return @([PainelTelas]::Listar())
}

function Get-TelaVirtual {
    <# Onde fica o monitor do tablet, em coordenadas do desktop.

    A ordem das tentativas:
    1. config.json -> monitor_virtual = { x, y, w, h } (fixo; bom quando o layout nao muda)
    2. config.json -> monitor_virtual = "\\\\.\\DISPLAY3" ou um pedaco da descricao ("virtual")
    3. pelo nome do monitor/placa: o driver IDD aparece como "MTT..." ou "Virtual Display Driver"
    4. o monitor que nao e o principal e tem a maior area
    5. o principal, se so houver um

    Devolve { x, y, w, h, nome }. #>
    $telas = Get-Telas
    if (-not $telas) { throw 'Nenhum monitor encontrado.' }
    $cfg = Get-Config
    $alvo = $cfg.monitor_virtual

    if ($alvo -and $alvo -isnot [string]) {
        if ($null -ne $alvo.x -and $null -ne $alvo.y -and $alvo.w -and $alvo.h) {
            return [pscustomobject]@{ x = [int]$alvo.x; y = [int]$alvo.y; w = [int]$alvo.w; h = [int]$alvo.h; nome = 'config.json' }
        }
    }
    if ($alvo -is [string] -and $alvo -and $alvo -ne 'auto') {
        $t = $telas | Where-Object {
            $_.Nome -ieq $alvo -or $_.Descricao -like "*$alvo*" -or $_.Monitor -like "*$alvo*"
        } | Select-Object -First 1
        if ($t) {
            return [pscustomobject]@{ x = $t.X; y = $t.Y; w = $t.L; h = $t.A; nome = $t.Nome }
        }
        Write-Warning "monitor_virtual = '$alvo' nao casou com nenhum monitor ligado; usando a deteccao automatica."
    }

    $t = $telas | Where-Object {
        $_.Descricao -like '*virtual*' -or $_.Monitor -like '*MTT*' -or $_.Adaptador -like '*virtual*'
    } | Select-Object -First 1
    if ($t) {
        return [pscustomobject]@{ x = $t.X; y = $t.Y; w = $t.L; h = $t.A; nome = $t.Nome }
    }

    $outros = @($telas | Where-Object { -not $_.Principal })
    if ($outros.Count -gt 0) {
        $t = $outros | Sort-Object { $_.L * $_.A } -Descending | Select-Object -First 1
        return [pscustomobject]@{ x = $t.X; y = $t.Y; w = $t.L; h = $t.A; nome = $t.Nome }
    }

    $t = $telas | Select-Object -First 1
    return [pscustomobject]@{ x = $t.X; y = $t.Y; w = $t.L; h = $t.A; nome = $t.Nome }
}

# ------------------------------------------------------------------ chrome

function Get-PerfilChrome { return (Join-Path (Get-PastaConfig) 'chrome') }

function Get-ChromePainel {
    <# Processos do Chrome rodando com o perfil do painel (o --user-data-dir e o marcador). #>
    $perfil = Get-PerfilChrome
    return @(Get-CimInstance Win32_Process -Filter "Name='chrome.exe' OR Name='msedge.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -and $_.CommandLine -like "*$perfil*" })
}

function Get-JanelaPainel {
    <# Retangulo da janela principal do painel, ou $null.

    Em modo --app o titulo da janela e o da pagina ("Toca do Texugo"), entao da pra achar sem
    depender do comando. Devolve { x, y, w, h, pid }. #>
    $vistos = @(Get-Process -Name chrome, msedge -ErrorAction SilentlyContinue |
        Where-Object { $_.MainWindowHandle -ne 0 -and $_.MainWindowTitle })
    foreach ($p in $vistos) {
        if ($p.MainWindowTitle -notlike '*Toca do Texugo*') { continue }
        $r = [PainelJanela]::Retangulo($p.MainWindowHandle)
        if (-not $r) { continue }
        return [pscustomobject]@{ x = $r[0]; y = $r[1]; w = $r[2]; h = $r[3]; pid = $p.Id }
    }
    return $null
}

function Start-ChromePainel {
    <# Abre (ou deixa aberto) o painel no monitor virtual. -Forcar fecha e reabre. #>
    param($Tela, [switch]$Forcar, [switch]$SemTelaCheia, [switch]$SoPosicionar)
    $perfil = Get-PerfilChrome
    $chrome = Get-Chrome

    if ($Forcar) {
        foreach ($p in Get-ChromePainel) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Milliseconds 600
    } elseif (-not $SoPosicionar) {
        # Ja aberto no lugar certo? Nao mexe (evita piscar a tela a cada vez que o script roda).
        $janela = Get-JanelaPainel
        if ($janela -and (Test-Posicao $janela $Tela)) { return $true }
        if ($janela) {
            # Janela viva mas fora do monitor: reabre, que e mais confiavel que mover a mao.
            foreach ($p in Get-ChromePainel) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
            Start-Sleep -Milliseconds 600
        }
    }

    if (-not (Test-Path $perfil)) { New-Item -ItemType Directory -Force -Path $perfil | Out-Null }
    $flags = [System.Collections.Generic.List[string]]::new()
    if (-not $SemTelaCheia) { $flags.Add('--start-fullscreen') }
    $flags.AddRange([string[]]@(
        "--user-data-dir=$perfil"
        "--app=$script:URL"
        "--window-position=$($Tela.x),$($Tela.y)"
        "--window-size=$($Tela.w),$($Tela.h)"
        # O VDD nao tem DPI de verdade; escala 1:1 para o layout bater com o que foi desenhado.
        '--force-device-scale-factor=1'
        '--no-first-run'
        '--no-default-browser-check'
        '--password-store=basic'
        '--noerrdialogs'
        '--disable-session-crashed-bubble'
        # O monitor virtual nem sempre e o "focado": sem isso o Chrome congela a aba.
        '--disable-backgrounding-occluded-windows'
        '--disable-background-timer-throttling'
        '--disable-renderer-backgrounding'
        '--disable-features=Translate,CalculateNativeWinOcclusion,IntensiveWakeUpThrottling'
    ))
    Start-Process -FilePath $chrome -ArgumentList $flags | Out-Null
    return $true
}

function Test-Posicao {
    <# A janela esta no monitor pedido, em tela cheia (tolerancia de 2 px)? #>
    param($Janela, $Tela)
    if (-not $Janela) { return $false }
    return [math]::Abs($Janela.x - $Tela.x) -le 2 -and
           [math]::Abs($Janela.y - $Tela.y) -le 2 -and
           [math]::Abs($Janela.w - $Tela.w) -le 2 -and
           [math]::Abs($Janela.h - $Tela.h) -le 2
}

function Show-Telas {
    <# Diagnostico: o que o script ve hoje. #>
    Get-Telas | Format-Table @{n = 'Monitor'; e = { $_.Nome } },
        @{n = 'Posicao'; e = { "$($_.X),$($_.Y)" } },
        @{n = 'Tamanho'; e = { "$($_.L)x$($_.A)" } },
        Principal,
        @{n = 'Descricao'; e = { $_.Descricao } } -AutoSize | Out-String
}
