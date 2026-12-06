#!/usr/bin/env python3
"""Toca do Texugo: servidor local (127.0.0.1) com metricas do sistema e atalhos.

Metricas: /api/stats (JSON, atualizado 1x/s por uma thread de coleta).
OneDrive: campo "onedrive" do /api/stats (ver onedrive.py).
Redes:    /api/redes, contadores do YouTube/Twitch/... (ver redes.py).
Audio:    /api/audio, PCM s16le mono 24 kHz do monitor da saida padrao (o navegador faz a FFT).
Atalhos:  POST /api/run/<id>, somente ids definidos no atalhos.json da pasta de config.
Texugo:   /api/texugo, rede de spike com STDP que escolhe o comportamento do mascote (ver texugo.py).
Capa:     /api/art, a imagem do "tocando agora" (no Windows a capa nao tem URL; ver plataforma.py).

O que muda entre Linux e Windows mora em plataforma.py: pasta de config, interface de rede,
temperaturas, volume, musica atual e o som do PC.
"""
import json
import shutil
import subprocess
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import psutil

import plataforma
from agenda import Agenda
from onedrive import OneDrive
import redes
from redes import Redes
from texugo import Texugo

HOST, PORT = "127.0.0.1", 8787
BASE = Path(__file__).resolve().parent
CONFIG = plataforma.config_file("atalhos.json")
SETTINGS_FILE = plataforma.config_file("config.json")  # coisas da maquina (ver config.exemplo.json)
ALLOWED_HOSTS = {f"127.0.0.1:{PORT}", f"localhost:{PORT}"}
CLAUDE_USAGE = plataforma.caminho_claude()
CLAUDE_WINDOWS = {"five_hour": ("fh", 5 * 3600), "week": ("sd", 7 * 86400)}
CLAUDE_GAP = 3600  # buraco entre as duas amostras da virada: acima disso a estimativa nao vale
AUDIO_RATE = plataforma.AUDIO_RATE


def load_settings():
    try:
        return json.loads(SETTINGS_FILE.read_text())
    except (OSError, ValueError):
        return {}


SETTINGS = load_settings()
NET_IFACE = SETTINGS.get("rede") or plataforma.interface_padrao()
DISKS = [(d["caminho"], d["nome"]) for d in SETTINGS.get("discos", [])] or plataforma.discos_padrao()
CPU_TDP = SETTINGS.get("cpu_tdp_w")


def load_shortcuts():
    if not CONFIG.exists():
        CONFIG.parent.mkdir(parents=True, exist_ok=True)
        CONFIG.write_text(json.dumps(plataforma.atalhos_padrao(), ensure_ascii=False, indent=2) + "\n",
                          encoding="utf-8")
    try:
        items = json.loads(CONFIG.read_text(encoding="utf-8"))
        return [s for s in items if isinstance(s, dict) and s.get("id") and isinstance(s.get("cmd"), list)]
    except (OSError, ValueError):
        return plataforma.atalhos_padrao()


def shortcut_sub(s):
    """Subtitulo do atalho no tema Grafite: o campo `sub`, ou o programa que ele roda."""
    if s.get("sub"):
        return str(s["sub"])
    cmd = s.get("cmd") or []
    if not cmd:
        return ""
    if cmd[0] in ("xdg-open", "cmd", "explorer") and len(cmd) > 1:
        return str(cmd[-1]).split("://", 1)[-1]
    return Path(cmd[0]).name


class GpuReader:
    """Mantem um nvidia-smi rodando em loop (-lms) em vez de abrir um processo por segundo."""

    FIELDS = ["util", "enc", "dec", "mem_used", "mem_total", "temp", "power", "power_limit", "fan", "clock"]
    QUERY = ("utilization.gpu,utilization.encoder,utilization.decoder,memory.used,memory.total,"
             "temperature.gpu,power.draw,power.limit,fan.speed,clocks.gr,name")  # name por ultimo: pode ter virgula

    def __init__(self):
        self.latest = None
        threading.Thread(target=self._run, daemon=True).start()

    def _run(self):
        while True:
            try:
                proc = subprocess.Popen(
                    ["nvidia-smi", f"--query-gpu={self.QUERY}", "--format=csv,noheader,nounits", "-lms", "1000"],
                    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
                for line in proc.stdout:
                    vals = [v.strip() for v in line.split(",", len(self.FIELDS))]
                    if len(vals) != len(self.FIELDS) + 1:
                        continue
                    self.latest = {k: _num(v) for k, v in zip(self.FIELDS, vals)}
                    self.latest["name"] = vals[-1].replace("NVIDIA ", "").replace("GeForce ", "")
            except OSError:
                pass
            self.latest = None
            time.sleep(5)


def _claude_reset(samples, key, length, now=None):
    """Estimativa de quando a janela zera, tirada do historico. None quando nao da pra dizer.

    A janela virou entre duas amostras quando a porcentagem cai (zerou) ou sai do zero
    (janela nova comecou); o comeco fica entre elas, entao usa o meio das duas e soma a
    duracao. So vale se as duas estiverem perto: com o app de desktop fechado o historico
    fica com buracos de horas e o meio nao quer dizer nada.
    """
    for i in range(len(samples) - 1, 0, -1):
        before, after = samples[i - 1]["u"].get(key), samples[i]["u"].get(key)
        if before is None or after is None:
            return None
        if not (after < before or (before == 0 and after > 0)):
            continue
        if after == 0:  # zerou e nao teve nada depois: a janela nova ainda nem comecou
            return None
        t0, t1 = samples[i - 1]["t"] / 1000, samples[i]["t"] / 1000
        if t1 - t0 > CLAUDE_GAP:
            return None
        reset = (t0 + t1) / 2 + length
        return reset if reset > (now or time.time()) else None  # ja passou: a virada nao entrou no historico
    return None


class ClaudeUsage:
    """Uso dos limites do Claude (janela de 5 h e semanal), em %.

    Sai do historico que o app de desktop grava sozinho (no Linux em ~/.config/Claude, no
    Windows em %APPDATA%\\Claude): amostras {"t": ms, "u": {"fh": 5h, "sd": semana}} a cada
    ~15 min enquanto o app esta aberto. Nao tem API publica pra isso, entao o formato pode
    mudar; se faltar o arquivo ou a leitura falhar, o campo fica None e o painel simplesmente
    nao mostra nada.
    """

    def __init__(self):
        self.latest = None
        self._mtime = None

    def read(self):
        try:
            mtime = CLAUDE_USAGE.stat().st_mtime
        except (OSError, AttributeError):
            self.latest, self._mtime = None, None
            return
        if mtime == self._mtime:
            return
        self._mtime = mtime
        try:
            samples = json.loads(CLAUDE_USAGE.read_text(encoding="utf-8"))["samples"]
            last = samples[-1]
            out = {"t": last["t"] / 1000}
            for name, (key, length) in CLAUDE_WINDOWS.items():
                out[name] = last["u"].get(key)
                out[name + "_reset"] = _claude_reset(samples, key, length)
            self.latest = out
        except (OSError, ValueError, KeyError, IndexError, TypeError, AttributeError):
            self.latest = None


def _num(v):
    try:
        return float(v)
    except (TypeError, ValueError):
        return None


class Collector:
    """Coleta os numeros do painel 1x/s.

    Cada fonte externa (volume, midia, lista de processos) roda no proprio try: uma excecao
    numa delas matava a thread e o painel ficava congelado com os numeros da ultima leitura,
    sem aviso nenhum. O erro da fonte fica em `self.erros` e o /api/stats leva junto, pra o
    painel saber que o dado parou de chegar.
    """

    def __init__(self):
        self.gpu = GpuReader()
        self.consumo = plataforma.ConsumoCPU()
        self.claude = ClaudeUsage()
        self.stats = {}
        self.erros = {}
        self.procs = []
        self.volume = None
        self.media = None
        self._proc_cache = {}
        self._last_net = psutil.net_io_counters(pernic=True).get(NET_IFACE)
        self._last_disk = psutil.disk_io_counters()
        self._last_t = time.monotonic()
        self._silencio = 0  # seguidas sem musica: a capa do Windows so e relida de vez em quando
        psutil.cpu_percent(percpu=True)
        threading.Thread(target=self._loop, daemon=True).start()
        threading.Thread(target=self._loop_procs, daemon=True).start()

    def _passo(self, nome, fn, padrao=None):
        """Roda uma fonte externa sem derrubar a thread: o erro fica anotado e o valor antigo
        do painel continua valendo ate a proxima leitura boa."""
        try:
            valor = fn()
        except Exception as exc:  # noqa: BLE001 -- a coleta nunca morre por causa de uma fonte
            self.erros[nome] = f"{exc.__class__.__name__}: {exc}"
            return padrao
        self.erros.pop(nome, None)
        return valor

    def _loop(self):
        """Um tick por segundo, de relogio: `sleep(1)` no fim do trabalho fazia o periodo virar
        1 s + o custo da rodada e os numeros chegavam com 4 s de atraso."""
        tick = 0
        prazo = time.monotonic()
        while True:
            prazo += 1
            time.sleep(max(prazo - time.monotonic(), 0))
            tick += 1
            if tick % 30 == 1:
                self._passo("claude", self.claude.read)
            if tick % 2 == 0:
                self.volume = self._passo("volume", plataforma.volume, self.volume)
            self.media = self._passo("midia", plataforma.midia, self.media)
            novo = self._passo("stats", self._sample)
            if novo:  # leitura falhou: mantem a anterior visivel em vez de trocar por um erro
                self.stats = novo

    def _loop_procs(self):
        """Lista de processos em thread propria: no Windows ler `memory_info` de ~330 processos
        custa ~1,5 s, e na thread da coleta isso segurava o painel inteiro."""
        while True:
            self._passo("procs", self._sample_procs)
            time.sleep(5)

    def saude(self):
        """Idade da ultima leitura boa, as fontes que estao falhando e por que os sensores
        de hardware estao vazios. Vai no /api/stats pra o painel poder avisar."""
        t = self.stats.get("t")
        erros = dict(self.erros)
        motivo = plataforma.LHM.diagnostico()
        if motivo:
            erros["sensores"] = motivo
        return {"idade": round(time.time() - t, 1) if t else None, "erros": erros}

    def _sample(self):
        now = time.monotonic()
        dt = max(now - self._last_t, 0.001)
        self._last_t = now

        per = psutil.cpu_percent(percpu=True)
        freq = psutil.cpu_freq()
        vm = psutil.virtual_memory()
        sw = psutil.swap_memory()

        net = psutil.net_io_counters(pernic=True).get(NET_IFACE)
        rx = tx = 0.0
        if net and self._last_net:
            rx = (net.bytes_recv - self._last_net.bytes_recv) / dt
            tx = (net.bytes_sent - self._last_net.bytes_sent) / dt
        self._last_net = net

        dio = psutil.disk_io_counters()
        rd = wr = 0.0
        if dio and self._last_disk:
            rd = (dio.read_bytes - self._last_disk.read_bytes) / dt
            wr = (dio.write_bytes - self._last_disk.write_bytes) / dt
        self._last_disk = dio

        disks = []
        for mount, label in DISKS:
            try:
                u = psutil.disk_usage(mount)
                disks.append({"mount": mount, "label": label, "used": u.used, "total": u.total, "pct": u.percent})
            except OSError:
                disks.append({"mount": mount, "label": label, "used": None, "total": None, "pct": None})

        cpu_temp, nvme_temp = plataforma.temperaturas()

        return {
            "t": time.time(),
            "uptime": time.time() - psutil.boot_time(),
            "load": plataforma.load(),
            "cpu": {"pct": sum(per) / len(per) if per else 0, "per": per, "freq": freq.current if freq else None,
                    "temp": cpu_temp, "threads": len(per), "power": self.consumo.watts(now), "tdp": CPU_TDP},
            "mem": {"used": vm.total - vm.available, "total": vm.total, "pct": vm.percent,
                    "swap_used": sw.used, "swap_total": sw.total},
            "gpu": self.gpu.latest,
            "nvme_temp": nvme_temp,
            "disks": disks,
            "diskio": {"read": rd, "write": wr},
            "net": {"iface": NET_IFACE, "rx": rx, "tx": tx},
            "procs": self.procs,
            "volume": self.volume,
            "media": self.media,
            "claude": self.claude.latest,
        }

    def _sample_procs(self):
        ncpu = psutil.cpu_count() or 1
        seen = set()
        rows = []
        for p in psutil.process_iter(["name", "memory_info"]):
            if p.pid == 0:  # Windows: "System Idle Process" e o tempo ocioso, nao um programa
                continue
            seen.add(p.pid)
            # `info` vem de `as_dict()`, que OMITE a chave quando o acesso e negado (processo
            # protegido): `info["memory_info"]` estourava KeyError e derrubava a lista inteira.
            # Por isso `get` e nao indexacao.
            info = p.info or {}
            cached = self._proc_cache.get(p.pid)
            if cached is None:
                self._proc_cache[p.pid] = p
                p.cpu_percent(None)  # primeira leitura so inicializa
                continue
            try:
                cpu = cached.cpu_percent(None) / ncpu
                memoria = info.get("memory_info")
                rows.append({"pid": p.pid, "name": info.get("name") or "?", "cpu": cpu,
                             "mem": memoria.rss if memoria else 0})
            except (psutil.NoSuchProcess, psutil.AccessDenied, psutil.ZombieProcess):
                pass
        for pid in list(self._proc_cache):
            if pid not in seen:
                del self._proc_cache[pid]
        rows.sort(key=lambda r: (r["cpu"], r["mem"]), reverse=True)
        self.procs = rows[:10]


COLLECTOR = Collector()
REDES = Redes()
ONEDRIVE = OneDrive()
AGENDA = Agenda()


def _sentidos():
    """O que o cerebro do texugo recebe: os stats mais dois sinais que nao estao neles."""
    itens = (AGENDA.state.get("itens") or []) if AGENDA.state.get("ligado") else []
    live = any((r or {}).get("live") for r in (REDES.data or {}).values())
    return COLLECTOR.stats, {"agenda_itens": len(itens), "live": 1 if live else 0}


TEXUGO = Texugo(_sentidos)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def _host_ok(self):
        return self.headers.get("Host", "") in ALLOWED_HOSTS

    def _send(self, code, body, ctype="application/json; charset=utf-8"):
        data = body if isinstance(body, bytes) else body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def _send_fonte(self, nome):
        """Fonte do tema Linha (fontes/): so o que esta na pasta, e com cache -- ao contrario do
        resto, que e sempre no-store porque o painel se recarrega sozinho. Nao muda: uma semana."""
        arq = BASE / "fontes" / nome
        if arq.parent != BASE / "fontes" or not arq.is_file():
            return self._send(404, '{"error":"not found"}')
        self.send_response(200)
        self.send_header("Content-Type", "font/woff2")
        self.send_header("Content-Length", str(arq.stat().st_size))
        self.send_header("Cache-Control", "public, max-age=604800")
        self.end_headers()
        self.wfile.write(arq.read_bytes())

    def _send_art(self):
        """Capa do "tocando agora" gravada em disco (no Windows a capa nao tem URL). O nome tem
        a data do arquivo, entao pode ter cache longo: musica nova, nome novo."""
        dados, tipo = plataforma.capa()
        if not dados:
            return self._send(404, '{"error":"not found"}')
        self.send_response(200)
        self.send_header("Content-Type", tipo)
        self.send_header("Content-Length", str(len(dados)))
        self.send_header("Cache-Control", "public, max-age=86400")
        self.end_headers()
        self.wfile.write(dados)

    def do_GET(self):
        if not self._host_ok():
            return self._send(403, '{"error":"host"}')
        if self.path in ("/", "/index.html"):
            return self._send(200, (BASE / "index.html").read_bytes(), "text/html; charset=utf-8")
        if self.path.startswith("/fontes/"):
            return self._send_fonte(self.path[len("/fontes/"):])
        if self.path.split("?", 1)[0] == "/api/art":
            return self._send_art()
        if self.path == "/api/stats":
            return self._send(200, json.dumps({**COLLECTOR.stats, "onedrive": ONEDRIVE.state,
                                               "coleta": COLLECTOR.saude()}))
        if self.path == "/api/shortcuts":
            items = [{**{k: s.get(k) for k in ("id", "label", "icon")}, "sub": shortcut_sub(s)}
                     for s in load_shortcuts()]
            return self._send(200, json.dumps(items, ensure_ascii=False))
        if self.path == "/api/config/redes":
            return self._send(200, json.dumps(redes.config_publica(), ensure_ascii=False))
        if self.path == "/api/version":  # o painel se recarrega quando o index.html muda
            return self._send(200, json.dumps({"index": (BASE / "index.html").stat().st_mtime}))
        if self.path == "/api/redes":
            return self._send(200, json.dumps(REDES.data, ensure_ascii=False))
        if self.path == "/api/agenda":
            return self._send(200, json.dumps(AGENDA.state, ensure_ascii=False))
        if self.path == "/api/texugo":
            return self._send(200, json.dumps(TEXUGO.state, ensure_ascii=False))
        if self.path == "/tiktok/login" or urllib.parse.urlsplit(self.path).path.rstrip("/") == "/tiktok/callback":
            return self._tiktok_auth()
        if self.path == "/api/audio":
            return self._stream_audio()
        self._send(404, '{"error":"not found"}')

    def _tiktok_auth(self):
        """Autorizacao do TikTok (uma vez): /tiktok/login manda pro TikTok, que volta em /tiktok/callback/."""
        prov = REDES.provider("tiktok")
        page = lambda msg: self._send(200, f'<!doctype html><meta charset="utf-8"><title>TikTok</title>'
                                           f'<body style="font:20px system-ui;background:#0d0d0d;color:#fff;padding:40px">{msg}',
                                      "text/html; charset=utf-8")
        if not prov or not prov.configured():
            return page("Falta preencher <b>tiktok.client_key</b> e <b>tiktok.client_secret</b> no redes.json.")
        if self.path == "/tiktok/login":
            self.send_response(302)
            self.send_header("Location", prov.login_url())
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            return
        q = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
        if "error" in q:
            return page(f"O TikTok recusou: {q['error'][0]} {q.get('error_description', [''])[0]}".replace("<", ""))
        try:
            prov.finish_login(q.get("code", [""])[0], q.get("state", [""])[0])
        except Exception as exc:
            return page(f"Deu erro ao trocar o codigo: {str(exc)[:200]}".replace("<", ""))
        REDES.refresh_now("tiktok")
        page("TikTok conectado! Pode fechar esta aba; os numeros aparecem no painel em alguns segundos.")

    def _stream_audio(self):
        # Uma fonte por cliente, viva so enquanto o painel estiver lendo (parec no Linux,
        # WASAPI loopback no Windows -- o formato que sai e o mesmo nos dois).
        try:
            fonte = plataforma.audio_abre()
        except Exception:
            return self._send(503, '{"error":"audio"}')
        try:
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            silencio = bytes(AUDIO_RATE * 2 // 10)
            while True:
                # Saida suspensa nao gera amostras: manda silencio pra perceber se o cliente saiu
                data = fonte.ler(4096, 0.25)
                if data is None:
                    break
                self.wfile.write(data if data else silencio)
                self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            fonte.fechar()

    def do_POST(self):
        # Header customizado forca preflight CORS (que nunca aprovamos): outro site no
        # navegador nao consegue disparar atalhos.
        if not self._host_ok() or self.headers.get("X-Dash") != "1":
            return self._send(403, '{"error":"forbidden"}')
        # Marcar item da agenda como feito: estado local, nada volta pro Telegram
        if self.path.startswith("/api/agenda/"):
            partes = self.path.split("/")
            if len(partes) != 5 or partes[4] not in ("feito", "desfeito"):
                return self._send(404, '{"error":"not found"}')
            if not AGENDA.feito(urllib.parse.unquote(partes[3]), partes[4] == "feito"):
                return self._send(404, '{"error":"item desconhecido"}')
            return self._send(200, '{"ok":true}')
        # Cerebro do texugo: trocar de modo e mandar esquecer o que aprendeu
        if self.path == "/api/texugo/modo":
            tam = int(self.headers.get("Content-Length") or 0)
            corpo = self.rfile.read(min(tam, 200)).decode("utf-8", "replace") if tam else ""
            try:
                modo = (json.loads(corpo) or {}).get("modo")
            except ValueError:
                return self._send(400, '{"error":"json"}')
            if modo not in ("cerebro", "instinto"):
                return self._send(400, '{"error":"modo"}')
            return self._send(200, json.dumps({"modo": TEXUGO.set_modo(modo)}))
        # Pagina de configuracoes: grava o redes.json (o Redes rele sozinho quando o arquivo muda)
        if self.path == "/api/config/redes":
            tam = int(self.headers.get("Content-Length") or 0)
            if tam > 16384:
                return self._send(413, '{"error":"grande demais"}')
            try:
                mudancas = json.loads(self.rfile.read(tam).decode("utf-8")) if tam else {}
            except (ValueError, UnicodeDecodeError):
                return self._send(400, '{"error":"json"}')
            erro = redes.grava_config(mudancas)
            if erro:
                return self._send(400, json.dumps({"error": erro}, ensure_ascii=False))
            REDES.recarrega()
            return self._send(200, json.dumps(redes.config_publica(), ensure_ascii=False))
        if self.path == "/api/texugo/esquecer":
            TEXUGO.esquecer()
            return self._send(200, '{"ok":true}')
        if not self.path.startswith("/api/run/"):
            return self._send(404, '{"error":"not found"}')
        sid = self.path.rsplit("/", 1)[-1]
        item = next((s for s in load_shortcuts() if s["id"] == sid), None)
        if item is None:
            return self._send(404, '{"error":"atalho desconhecido"}')
        try:
            plataforma.rodar(item["cmd"])
        except OSError as exc:
            return self._send(500, json.dumps({"error": str(exc)}))
        self._send(200, '{"ok":true}')


def main():
    load_shortcuts()
    servidor = ThreadingHTTPServer((HOST, PORT), Handler)
    servidor.daemon_threads = True  # Ctrl+C nao fica esperando cliente de audio
    servidor.serve_forever()


if __name__ == "__main__":
    main()
