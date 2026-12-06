"""O que muda entre Linux e Windows no painel.

O Linux e o de sempre: /proc, RAPL, pactl, MPRIS, parec. O Windows nao tem nada disso,
entao cada funcao daqui escolhe o caminho certo e o resto do codigo (`server.py`) nao
precisa saber em que sistema esta. Tudo devolve o MESMO formato nos dois: o que nao der
pra ler volta None e o card mostra o traco, nunca um erro.

Windows, de onde vem cada coisa:
- temperatura e consumo da CPU: LibreHardwareMonitor com o servidor web ligado
  (127.0.0.1:8085); sem ele esses campos ficam vazios
- volume e mudo: pycaw (Core Audio)
- musica atual: WinRT GSMTC (o "Tocando agora" do Windows 10/11)
- som do PC pro visualizador: WASAPI loopback via pyaudiowpatch
- OneDrive: pasta local + processo (a cota exigiria a Graph API, ver onedrive.py)
"""
import asyncio
import json
import os
import shutil
import socket
import subprocess
import sys
import threading
import time
import urllib.request
from pathlib import Path

import psutil

IS_WIN = sys.platform.startswith("win")

AUDIO_RATE = 24000  # Hz do PCM que o visualizador consome (o navegador faz a FFT)
LHM_URL = "http://127.0.0.1:8085/data.json"  # LibreHardwareMonitor com o web server ligado
MPRIS = "org.mpris.MediaPlayer2"
TEMPO = 2  # segundos de cada consulta a um programa externo


# ---------------------------------------------------------------- pastas e config

def config_dir():
    """Pasta dos arquivos privados. No Linux e ~/.config/toca-do-texugo, como sempre foi."""
    if IS_WIN:
        base = os.environ.get("LOCALAPPDATA") or str(Path.home() / "AppData/Local")
        return Path(base) / "toca-do-texugo"
    return Path.home() / ".config/toca-do-texugo"


def config_file(nome):
    return config_dir() / nome


def caminho_claude():
    """Historico de uso dos limites do Claude, gravado pelo app de desktop. None se nao existir."""
    if IS_WIN:
        base = os.environ.get("APPDATA") or str(Path.home() / "AppData/Roaming")
        return Path(base) / "Claude" / "plan-usage-history.json"
    return Path.home() / ".config/Claude/plan-usage-history.json"


def discos_padrao():
    """[(caminho, nome)] quando o config.json nao diz nada."""
    return [("C:\\", "Sistema")] if IS_WIN else [("/", "Sistema")]


# ---------------------------------------------------------------- rede

def interface_padrao():
    """Interface da rota padrao, pra nao precisar configurar a rede."""
    if not IS_WIN:
        try:
            for line in Path("/proc/net/route").read_text().splitlines()[1:]:
                f = line.split()
                if f[1] == "00000000" and int(f[3], 16) & 2:
                    return f[0]
        except (OSError, ValueError, IndexError):
            pass
        return None
    # Windows: o IP local sai da rota padrao; a interface e a que tem esse IP
    ip = None
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            s.connect(("8.8.8.8", 80))
            ip = s.getsockname()[0]
        finally:
            s.close()
    except OSError:
        return None
    try:
        for nome, addrs in psutil.net_if_addrs().items():
            if any(a.family == socket.AF_INET and a.address == ip for a in addrs):
                return nome
    except psutil.Error:
        pass
    return None


def load():
    """Carga media (1, 5 e 15 min). `os.getloadavg` nao existe no Windows; psutil emula."""
    try:
        return list(psutil.getloadavg())
    except (AttributeError, OSError):
        return [0, 0, 0]


# ---------------------------------------------------------------- sensores

class ConsumoCPU:
    """Consumo do pacote da CPU (W): RAPL no Linux, LibreHardwareMonitor no Windows."""

    ZONE = Path("/sys/class/powercap/intel-rapl:0")

    def __init__(self):
        self._last = None
        self._max = None
        if IS_WIN:
            LHM.iniciar()
        else:
            try:
                self._max = int((self.ZONE / "max_energy_range_uj").read_text())
            except (OSError, ValueError):
                self._max = None

    def watts(self, now):
        if IS_WIN:
            return LHM.estado().get("power")
        try:
            e = int((self.ZONE / "energy_uj").read_text())
        except (OSError, ValueError):
            self._last = None
            return None
        prev, self._last = self._last, (e, now)
        if prev is None:
            return None
        de = e - prev[0]
        if de < 0 and self._max:  # contador deu a volta
            de += self._max
        dt = now - prev[1]
        return de / 1e6 / dt if dt > 0 else None


class LibreHardwareMonitor:
    """Le o coletor `sensores.py` (ou o web server da GUI do LHM) em 127.0.0.1:8085.

    O LHM precisa rodar COMO ADMINISTRADOR: o driver dele nao abre os MSRs sem isso e o JSON
    vem sem as temperaturas (o painel mostra o traco, nao um erro). O coletor do repo ja serve
    o formato plano; o web server da GUI usa uma arvore {"Text","Value","Children"} -- os dois
    sao aceitos por `_lhm_estado`.
    """

    EVERY = 2.0

    def __init__(self):
        self._estado = {}
        self._erro = None
        self._iniciado = False
        self._trava = threading.Lock()

    def iniciar(self):
        with self._trava:
            if self._iniciado:
                return
            self._iniciado = True
        threading.Thread(target=self._loop, daemon=True).start()

    def estado(self):
        return dict(self._estado)

    def diagnostico(self):
        """Por que os sensores estao vazios: None quando o ultimo ciclo leu. Vai no /api/stats."""
        return self._erro

    def _loop(self):
        while True:
            try:
                with urllib.request.urlopen(LHM_URL, timeout=3) as r:
                    arvore = json.loads(r.read().decode("utf-8", "replace"))
                estado = _lhm_estado(arvore)
                self._erro = "; ".join(estado.get("erros") or []) or None
                self._estado = estado
            except (OSError, ValueError):
                self._erro = ("coletor de sensores fora do ar em 127.0.0.1:8085 "
                              "(veja a tarefa 'Toca do Texugo - sensores')")
                self._estado = {}
            time.sleep(self.EVERY)


def _lhm_no(no, caminho, achados):
    """Anda a arvore do LHM juntando as folhas: (caminho, texto, numero, valor bruto)."""
    if not isinstance(no, dict):
        return
    texto = str(no.get("Text") or "")
    bruto = str(no.get("Value") or "")
    if texto and bruto:
        achados.append((caminho, texto, _lhm_num(bruto), bruto))
    for filho in no.get("Children") or ():
        _lhm_no(filho, caminho + [texto], achados)


def _lhm_num(texto):
    """'45,5 C' / '12.5 W' / '1 200 RPM' -> float. Virgula ou ponto como decimal."""
    num = ""
    for ch in texto:
        if ch.isdigit() or (ch == "-" and not num):
            num += ch
        elif ch in ".," and num and "." not in num and "," not in num:
            num += "."
        elif num and not ch.isspace():
            break  # comeca a unidade
    try:
        return float(num)
    except ValueError:
        return None


def _lhm_estado(arvore):
    """Temperatura do pacote da CPU, a do disco e o consumo da CPU.

    Aceita os dois formatos:
    - o do `sensores.py` deste repo (plano: {"cpu","nvme","power","erros"}), que le a DLL do
      LibreHardwareMonitor direto, sem GUI nem web server;
    - o do web server do proprio LHM (arvore {"Text","Value","Children"}), pra quem preferir
      rodar a GUI dele em vez do coletor.
    """
    if isinstance(arvore, dict) and "painel_sensores" in arvore:
        return {"cpu": arvore.get("cpu"), "nvme": arvore.get("nvme"),
                "power": arvore.get("power"), "erros": arvore.get("erros") or []}

    achados = []
    _lhm_no(arvore, [], achados)

    def procura(pistas, unidade, exclui=()):
        for caminho, texto, num, bruto in achados:
            if num is None or not bruto.rstrip().endswith(unidade):
                continue
            alvo = " ".join(caminho + [texto]).lower()
            if all(p in alvo for p in pistas) and not any(p in alvo for p in exclui):
                return num
        return None

    cpu = (procura(("cpu", "package"), "\u00b0C")
           or procura(("cpu", "core average"), "\u00b0C")
           or procura(("cpu", "cores"), "\u00b0C", exclui=("gpu",)))
    disco = (procura(("nvme",), "\u00b0C")
             or procura(("ssd",), "\u00b0C")
             or procura(("storage",), "\u00b0C")
             or procura(("drive",), "\u00b0C", exclui=("gpu", "cpu")))
    poder = (procura(("package",), "W")
             or procura(("cpu", "power"), "W"))
    return {"cpu": cpu, "nvme": disco, "power": poder, "erros": []}


LHM = LibreHardwareMonitor()


def temperaturas():
    """(temperatura da CPU, temperatura do disco) em graus. None quando nao ha sensor."""
    if IS_WIN:
        e = LHM.estado()
        return e.get("cpu"), e.get("nvme")
    cpu = nvme = None
    try:
        temps = psutil.sensors_temperatures() or {}
    except (AttributeError, OSError):
        return None, None
    for t in temps.get("coretemp", []):
        if t.label.startswith("Package"):
            cpu = t.current
    lista = temps.get("nvme", [])
    if lista:
        nvme = lista[0].current
    return cpu, nvme


# ---------------------------------------------------------------- volume

_volume_win = [None, 0.0]


def _endpoint_volume_win():
    """Endpoint de volume do Windows, guardado pra nao reabrir o COM a cada 2 s."""
    agora = time.monotonic()
    if _volume_win[0] is not None and agora - _volume_win[1] < 60:
        return _volume_win[0]
    from pycaw.pycaw import AudioUtilities

    spk = AudioUtilities.GetSpeakers()
    ev = getattr(spk, "EndpointVolume", None)
    if ev is None:  # pycaw antigo: precisa do Activate
        from ctypes import POINTER, cast

        from comtypes import CLSCTX_ALL
        from pycaw.pycaw import IAudioEndpointVolume

        ev = cast(spk.Activate(IAudioEndpointVolume._iid_, CLSCTX_ALL, None),
                  POINTER(IAudioEndpointVolume))
    _volume_win[0], _volume_win[1] = ev, agora
    return ev


def volume():
    """{"pct": 0-100, "muted": bool} da saida padrao, ou None."""
    if IS_WIN:
        try:
            ev = _endpoint_volume_win()
            return {"pct": round(ev.GetMasterVolumeLevelScalar() * 100), "muted": bool(ev.GetMute())}
        except Exception:  # sem pycaw ou COM fora do ar: o card fica sem volume
            _volume_win[0], _volume_win[1] = None, 0.0
            return None
    if not shutil.which("pactl"):
        return None
    try:
        vol = subprocess.run(["pactl", "get-sink-volume", "@DEFAULT_SINK@"], capture_output=True,
                             text=True, timeout=TEMPO).stdout
        mute = subprocess.run(["pactl", "get-sink-mute", "@DEFAULT_SINK@"], capture_output=True,
                              text=True, timeout=TEMPO).stdout
        pct = next((int(tok.rstrip("%")) for tok in vol.split() if tok.endswith("%")), None)
        return {"pct": pct, "muted": "yes" in mute or "sim" in mute}
    except (OSError, subprocess.SubprocessError, ValueError):
        return None


# ---------------------------------------------------------------- musica atual

def _busctl(*args):
    out = subprocess.run(["busctl", "--user", "-j", *args], capture_output=True, text=True, timeout=TEMPO)
    return json.loads(out.stdout)["data"] if out.returncode == 0 and out.stdout else None


def _midia_linux():
    """Musica atual pelo MPRIS (Spotify, navegador, VLC...). Prefere quem esta tocando."""
    names = _busctl("call", "org.freedesktop.DBus", "/org/freedesktop/DBus",
                    "org.freedesktop.DBus", "ListNames") or [[]]
    best = None
    for name in (n for n in names[0] if n.startswith(MPRIS + ".")):
        def prop(p):
            return _busctl("get-property", name, "/org/mpris/MediaPlayer2", MPRIS + ".Player", p)
        status = prop("PlaybackStatus")
        if status not in ("Playing", "Paused"):
            continue
        meta = prop("Metadata") or {}
        val = lambda k: (meta.get(k) or {}).get("data")
        artist = val("xesam:artist")
        info = {
            "player": name[len(MPRIS) + 1:].split(".")[0],
            "status": status,
            "title": val("xesam:title") or "",
            "artist": ", ".join(artist) if isinstance(artist, list) else (artist or ""),
            "album": val("xesam:album") or "",
            "art": val("mpris:artUrl") or "",
            "length": (val("mpris:length") or 0) / 1e6,
            "position": (prop("Position") or 0) / 1e6,
        }
        if status == "Playing":
            return info
        best = best or info
    return best


def _nome_player(aumid):
    """AUMID do app ("Spotify.exe", "Chrome") -> nome curto pro card."""
    a = (aumid or "").lower()
    for pista, nome in (("spotify", "spotify"), ("chrome", "navegador"), ("msedge", "navegador"),
                        ("firefox", "navegador"), ("opera", "navegador"), ("brave", "navegador"),
                        ("vlc", "vlc"), ("foobar", "foobar"), ("musicbee", "musicbee"),
                        ("tidal", "tidal"), ("deezer", "deezer"), ("amazon", "amazon music"),
                        ("itunes", "itunes"), ("zune", "groove"), ("wmplayer", "windows media")):
        if pista in a:
            return nome
    return (a.split("!")[-1].split(".")[-1].split("_")[0] or "player")[:14]


async def _dados_da_capa(thumbnail):
    """Le o thumbnail do GSMTC como bytes (a capa do Windows nao tem URL). Corrotina: quem
    chama ja esta dentro do loop do asyncio (nao da pra aninhar asyncio.run)."""
    stream = await thumbnail.open_read_async()
    tamanho = int(stream.size)
    if tamanho <= 0 or tamanho > 4 * 1024 * 1024:
        return None
    from winsdk.windows.storage.streams import DataReader

    reader = DataReader(stream)
    await reader.load_async(tamanho)
    return bytes(reader.read_buffer(tamanho))


_CAPA_TITULO = [None]  # titulo da capa ja gravada: so regrava quando a musica muda


def _art_da_capa():
    """URL interna da capa gravada, ou ""."""
    try:
        return "/api/art?v=%d" % int(CAPA.stat().st_mtime)
    except OSError:
        return ""


MIDIA_PRAZO = 4  # s: o GSMTC pendura quando um player nao responde, e ai a coleta inteira para


def _midia_windows():
    """Musica atual pelo GSMTC: e o "Tocando agora" do Windows (Spotify, navegador, VLC...).

    O GSMTC costuma deixar sessoes antigas abertas: a escolha e a que esta tocando, depois
    a pausada; sem nenhuma das duas, o card fica sem musica.

    A leitura tem prazo: com um player travado o `await` do WinRT nunca volta e o `asyncio.run`
    fica preso pra sempre. Estourou o prazo, devolve None e a proxima leitura tenta de novo.
    """
    import asyncio

    from winsdk.windows.media.control import (
        GlobalSystemMediaTransportControlsSessionManager as Manager,
        GlobalSystemMediaTransportControlsSessionPlaybackStatus as Status,
    )

    async def ler():
        mgr = await Manager.request_async()
        tocando, pausadas = [], []
        for s in mgr.get_sessions():
            estado = s.get_playback_info().playback_status
            if estado == Status.PLAYING:
                tocando.append(s)
            elif estado == Status.PAUSED:
                pausadas.append(s)
        escolha = (tocando or pausadas or [None])[0]
        if escolha is None:
            return None
        props = await escolha.try_get_media_properties_async()
        if props is None:
            return None
        tl = escolha.get_timeline_properties()
        status = "Playing" if escolha in tocando else "Paused"

        # A capa so muda quando a musica muda: regrava quando o titulo/artista mudam
        assinatura = f"{props.title}\x00{props.artist}"
        art = _art_da_capa()
        if assinatura != _CAPA_TITULO[0] or not art:
            try:
                dados = await _dados_da_capa(props.thumbnail) if props.thumbnail else None
            except Exception:
                dados = None
            if dados:
                try:
                    config_dir().mkdir(parents=True, exist_ok=True)
                    CAPA.write_bytes(dados)
                except OSError:
                    pass
            else:
                try:
                    CAPA.unlink()
                except OSError:
                    pass
            _CAPA_TITULO[0] = assinatura
            art = _art_da_capa()

        return {
            "player": _nome_player(escolha.source_app_user_model_id),
            "status": status,
            "title": props.title or "",
            "artist": props.artist or "",
            "album": props.album_title or "",
            "art": art,
            "length": max(tl.end_time.total_seconds(), 0) if tl.end_time else 0,
            "position": max(tl.position.total_seconds(), 0) if tl.position else 0,
        }

    return _midia_win_lento(ler)


_midia_win = {"ok": None, "rodando": False, "trava": threading.Lock()}


def _midia_win_lento(ler):
    """Roda a corrotina com prazo, numa thread a parte.

    `asyncio.run` nao tem timeout: se o WinRT pendurar, a chamada nunca volta. Aqui ela roda
    numa thread daemon e quem chamou espera no maximo `MIDIA_PRAZO`; estourou, devolve a ultima
    leitura boa (o card segue mostrando a musica, atrasada) e a proxima tentativa espera a
    anterior terminar, pra nao empilhar threads presas.
    """
    with _midia_win["trava"]:
        if _midia_win["rodando"]:
            return _midia_win["ok"]
        _midia_win["rodando"] = True

    def trabalho():
        try:
            valor = asyncio.run(ler())
        except Exception:  # player fechou no meio da leitura: fica com a anterior
            valor = _midia_win["ok"]
        with _midia_win["trava"]:
            _midia_win["ok"], _midia_win["rodando"] = valor, False

    t = threading.Thread(target=trabalho, daemon=True)
    t.start()
    t.join(MIDIA_PRAZO)
    return _midia_win["ok"]


def midia():
    """Formato igual nos dois: player, status, title, artist, album, art, length, position."""
    try:
        return _midia_windows() if IS_WIN else _midia_linux()
    except Exception:  # nunca derrubar a coleta por causa do player
        return None


def capa():
    """(bytes, content-type) da capa atual, pro /api/art."""
    try:
        dados = CAPA.read_bytes()
    except OSError:
        return None, None
    return dados, ("image/png" if dados[:8] == b"\x89PNG\r\n\x1a\n" else "image/jpeg")


# ---------------------------------------------------------------- audio do sistema

class _AudioPulse:
    """parec do monitor da saida padrao; um por cliente, vivo so enquanto o painel le."""

    def __init__(self):
        sink = subprocess.run(["pactl", "get-default-sink"], capture_output=True, text=True,
                              timeout=TEMPO).stdout.strip()
        fonte = sink + ".monitor" if sink else "@DEFAULT_MONITOR@"
        self.proc = subprocess.Popen(
            ["parec", "-d", fonte, "--format=s16le", f"--rate={AUDIO_RATE}", "--channels=1",
             "--latency-msec=20", "--raw"],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        self.fd = self.proc.stdout.fileno()

    def ler(self, n, espera):
        """Ate n bytes; b"" quando esgotou o tempo (saida suspensa), None no fim do fluxo."""
        import select

        if select.select([self.fd], [], [], espera)[0]:
            return os.read(self.fd, n)
        return b"" if self.proc.poll() is None else None

    def fechar(self):
        self.proc.kill()
        self.proc.wait()


class _AudioWindows:
    """WASAPI loopback (pyaudiowpatch): o som do PC inteiro como s16le mono 24 kHz.

    Uma thread le o dispositivo e enche um buffer curto; cada cliente consome do buffer. O
    buffer e curto de proposito: som atrasado nao serve pro visualizador, entao o mais
    antigo cai fora em vez de acumular.
    """

    TETO = AUDIO_RATE // 4  # 0,25 s: som atrasado nao serve pro visualizador

    def __init__(self):
        import pyaudiowpatch  # noqa: F401  -- falha aqui se a dependencia faltar
        self._buf = bytearray()
        self._cond = threading.Condition()
        self._fim = False
        threading.Thread(target=self._loop, daemon=True).start()

    def _loop(self):
        try:
            import numpy as np
            import pyaudiowpatch as pyaudio

            p = pyaudio.PyAudio()
            dev = p.get_default_wasapi_loopback()
            taxa = int(dev["defaultSampleRate"])
            canais = max(1, int(dev["maxInputChannels"]))
            stream = p.open(format=pyaudio.paFloat32, channels=canais, rate=taxa, input=True,
                            input_device_index=dev["index"], frames_per_buffer=1024)
            while not self._fim:
                bruto = stream.read(1024, exception_on_overflow=False)
                amostras = np.frombuffer(bruto, dtype=np.float32).reshape(-1, canais).mean(axis=1)
                if taxa != AUDIO_RATE and amostras.size:
                    n = max(1, int(amostras.size * AUDIO_RATE / taxa))
                    amostras = np.interp(np.linspace(0, amostras.size - 1, n),
                                         np.arange(amostras.size), amostras)
                pcm = (np.clip(amostras, -1, 1) * 32767).astype("<i2").tobytes()
                with self._cond:
                    self._buf += pcm
                    if len(self._buf) > self.TETO:
                        del self._buf[:len(self._buf) - self.TETO]
                    self._cond.notify_all()
            stream.close()
            p.terminate()
        except Exception:
            pass
        finally:
            with self._cond:
                self._fim = True
                self._cond.notify_all()

    def ler(self, n, espera):
        prazo = time.monotonic() + espera
        with self._cond:
            while not self._buf and not self._fim:
                resta = prazo - time.monotonic()
                if resta <= 0:
                    return b""
                self._cond.wait(resta)
            if not self._buf:
                return None
            dados = bytes(self._buf[:n])
            del self._buf[:n]
            return dados

    def fechar(self):
        self._fim = True
        with self._cond:
            self._cond.notify_all()


def audio_abre():
    """Fonte de PCM s16le mono 24 kHz com .ler(n, espera) e .fechar(). Levanta se nao der."""
    return _AudioWindows() if IS_WIN else _AudioPulse()


# ---------------------------------------------------------------- atalhos e comandos

def atalhos_padrao():
    """Atalhos da pagina de atalhos quando o atalhos.json ainda nao existe."""
    casa = str(Path.home())
    if not IS_WIN:
        return [
            {"id": "vol_down", "label": "Volume -", "icon": "\U0001F509",
             "cmd": ["pactl", "set-sink-volume", "@DEFAULT_SINK@", "-5%"]},
            {"id": "vol_up", "label": "Volume +", "icon": "\U0001F50A",
             "cmd": ["pactl", "set-sink-volume", "@DEFAULT_SINK@", "+5%"]},
            {"id": "mute", "label": "Mudo", "icon": "\U0001F507",
             "cmd": ["pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"]},
            {"id": "print", "label": "Print da tela", "icon": "\U0001F4F8", "cmd": ["gnome-screenshot"]},
            {"id": "terminal", "label": "Terminal", "icon": "\u2328", "cmd": ["gnome-terminal"]},
            {"id": "arquivos", "label": "Arquivos", "icon": "\U0001F4C1", "cmd": ["xdg-open", casa]},
            {"id": "steam", "label": "Steam", "icon": "\U0001F3AE", "cmd": ["steam"]},
            {"id": "monitor", "label": "Monitor do sistema", "icon": "\U0001F4CA",
             "cmd": ["gnome-system-monitor"]},
            {"id": "sunshine", "label": "Painel Sunshine", "icon": "\u2600",
             "cmd": ["xdg-open", "https://localhost:47990"]},
            {"id": "lock", "label": "Bloquear tela", "icon": "\U0001F512",
             "cmd": ["cinnamon-screensaver-command", "--lock"]},
        ]
    # Windows: as teclas de midia vao por SendKeys; char 173/174/175 = mudo / vol - / vol +
    tecla = lambda n: ["powershell", "-NoProfile", "-WindowStyle", "Hidden", "-Command",
                       f"(New-Object -ComObject WScript.Shell).SendKeys([char]{n})"]
    abre = lambda alvo: ["cmd", "/c", "start", "", alvo]
    return [
        {"id": "vol_down", "label": "Volume -", "icon": "\U0001F509", "sub": "tecla de midia",
         "cmd": tecla(174)},
        {"id": "vol_up", "label": "Volume +", "icon": "\U0001F50A", "sub": "tecla de midia",
         "cmd": tecla(175)},
        {"id": "mute", "label": "Mudo", "icon": "\U0001F507", "sub": "tecla de midia", "cmd": tecla(173)},
        {"id": "print", "label": "Print da tela", "icon": "\U0001F4F8", "sub": "Ferramenta de captura",
         "cmd": abre("ms-screenclip:")},
        {"id": "terminal", "label": "Terminal", "icon": "\u2328", "sub": "Windows Terminal",
         "cmd": abre("wt.exe")},
        {"id": "arquivos", "label": "Arquivos", "icon": "\U0001F4C1", "sub": "Explorer",
         "cmd": ["explorer", casa]},
        {"id": "steam", "label": "Steam", "icon": "\U0001F3AE", "sub": "Steam",
         "cmd": abre("steam://open/main")},
        {"id": "discord", "label": "Discord", "icon": "\U0001F4AC", "sub": "Discord", "cmd": abre("discord://")},
        {"id": "monitor", "label": "Monitor do sistema", "icon": "\U0001F4CA",
         "sub": "Gerenciador de tarefas", "cmd": ["taskmgr"]},
        {"id": "sunshine", "label": "Painel Sunshine", "icon": "\u2600", "sub": "localhost:47990",
         "cmd": abre("https://localhost:47990")},
        {"id": "lock", "label": "Bloquear tela", "icon": "\U0001F512", "sub": "Win+L",
         "cmd": ["rundll32.exe", "user32.dll,LockWorkStation"]},
    ]


def rodar(cmd):
    """Executa um atalho do painel solto: o servidor morre, o comando continua."""
    if IS_WIN:
        subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, close_fds=True,
                         creationflags=subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP)
    else:
        subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)


CAPA = config_file("capa.bin")  # capa do GSMTC gravada em disco; servida em /api/art
