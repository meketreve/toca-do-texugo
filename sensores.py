#!/usr/bin/env python3
"""Sensores de hardware do Windows, lidos da DLL do LibreHardwareMonitor.

Por que existe: temperatura e consumo da CPU no Windows nao saem de nenhuma API publica --
precisa ler MSR, e isso so por driver de kernel. O LibreHardwareMonitor (MPL-2.0) faz isso e
publica a `LibreHardwareMonitorLib.dll`, que o Python carrega pelo pythonnet. Assim o painel
nao precisa da GUI aberta nem do web server dele na porta 8085.

O driver (PawnIO) so abre os MSRs COMO ADMINISTRADOR. Sem admin a leitura nao falha: volta
`None` na temperatura e `0` no consumo, e o painel mostra o traco. Por isso este modulo roda
como tarefa agendada elevada e serve um JSON minimo em 127.0.0.1:8085, no lugar do web server
do LHM -- o `plataforma.py` ja sabe ler essa porta.

Uso:
    python sensores.py              # serve em 127.0.0.1:8085
    python sensores.py --uma-vez    # imprime uma leitura e sai (diagnostico)
"""
import argparse
import json
import os
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PORTA = 8085
INTERVALO = 1.0  # s entre leituras: o LHM custa ~0,1 s por ciclo
ALLOWED_HOSTS = {f"127.0.0.1:{PORTA}", f"localhost:{PORTA}"}


def achar_dll():
    """Caminho da LibreHardwareMonitorLib.dll, na ordem: config, pasta do projeto, instalacoes."""
    tentativas = []
    cfg = Path(os.environ.get("LOCALAPPDATA", "")) / "toca-do-texugo" / "config.json"
    try:
        tentativas.append(json.loads(cfg.read_text())["lhm_dll"])
    except (OSError, ValueError, KeyError, TypeError):
        pass
    tentativas += [
        Path(__file__).resolve().parent / "LibreHardwareMonitor" / "LibreHardwareMonitorLib.dll",
        Path(os.environ.get("LOCALAPPDATA", "")) / "LibreHardwareMonitor" / "LibreHardwareMonitorLib.dll",
        Path(os.environ.get("ProgramFiles", "")) / "LibreHardwareMonitor" / "LibreHardwareMonitorLib.dll",
        Path(os.environ.get("ProgramFiles(x86)", "")) / "LibreHardwareMonitor" / "LibreHardwareMonitorLib.dll",
    ]
    for p in tentativas:
        if p and Path(p).is_file():
            return str(p)
    return None


class Leitor:
    """Le o LHM pela DLL, numa thread, e guarda a ultima leitura boa.

    A DLL precisa ser carregada uma vez (`Computer.Open`); cada ciclo so chama `Update()` nos
    hardwares. `Update` de um hardware que nao existe no PC nao estoura, so nao devolve nada.
    """

    def __init__(self):
        self.estado = {"ok": False, "cpu": None, "nvme": None, "power": None, "erros": []}
        self._trava = threading.Lock()
        self._pc = None
        self._tipo = None

    def abrir(self):
        """Carrega a DLL e abre o Computer. Devolve a mensagem de erro, ou None se deu certo."""
        dll = achar_dll()
        if not dll:
            return "LibreHardwareMonitorLib.dll nao encontrada (ver instalar-sensores.ps1)"
        try:
            import clr  # pythonnet
        except ImportError:
            return "pythonnet nao instalado (pip install -r requirements.txt)"
        try:
            clr.AddReference(dll)
            from LibreHardwareMonitor.Hardware import Computer, SensorType

            pc = Computer()
            pc.IsCpuEnabled = True
            pc.IsGpuEnabled = True
            pc.IsStorageEnabled = True
            pc.IsMotherboardEnabled = True
            pc.Open()
            self._pc, self._tipo = pc, SensorType
        except Exception as exc:  # DLL de outra arquitetura, .NET ausente, driver recusado
            return f"{exc.__class__.__name__}: {exc}"
        return None

    def ler(self):
        """Uma leitura. Grava em `self.estado` e devolve o mesmo dicionario."""
        erro = None if self._pc is not None else self.abrir()
        if erro:
            with self._trava:
                self.estado = {**self.estado, "ok": False, "erros": [erro]}
            return self.estado

        SensorType = self._tipo
        cpu = nvme = poder = None
        erros = []
        try:
            for hw in self._pc.Hardware:
                self._atualiza(hw)
                nome = f"{hw.HardwareType} {hw.Name}".lower()
                for s in hw.Sensors:
                    rotulo = (s.Name or "").lower()
                    valor = s.Value
                    if valor is None:
                        continue
                    if s.SensorType == SensorType.Temperature:
                        if "cpu" in nome:
                            if "package" in rotulo:
                                cpu = float(valor)
                            elif cpu is None and ("core max" in rotulo or "core average" in rotulo):
                                cpu = float(valor)
                        elif any(p in nome for p in ("storage", "nvme", "ssd")):
                            nvme = nvme if nvme is not None else float(valor)
                        elif any(p in rotulo for p in ("nvme", "ssd")) and nvme is None:
                            nvme = float(valor)
                    elif s.SensorType == SensorType.Power and "cpu" in nome:
                        if rotulo in ("cpu package", "package") and valor > 0:
                            poder = float(valor)
        except Exception as exc:
            erros.append(f"{exc.__class__.__name__}: {exc}")

        # Sem admin o driver nao abre o MSR: a temperatura vem None e o consumo 0. Avisa uma
        # vez pra o painel saber que o dado nao esta chegando por falta de privilegio.
        if cpu is None and not erros:
            erros.append("CPU sem temperatura: rode como administrador (driver PawnIO)")

        with self._trava:
            self.estado = {"ok": cpu is not None, "cpu": cpu, "nvme": nvme, "power": poder,
                           "erros": erros, "t": time.time()}
        return self.estado

    @staticmethod
    def _atualiza(hw):
        hw.Update()
        for sub in hw.SubHardware or []:
            Leitor._atualiza(sub)


class Servidor(BaseHTTPRequestHandler):
    """Serve /data.json no mesmo formato minimo que o plataforma.py espera."""

    leitor = None

    def log_message(self, fmt, *args):
        pass

    def do_GET(self):
        if self.headers.get("Host", "") not in ALLOWED_HOSTS:
            return self._send(403, {"error": "host"})
        if self.path.split("?", 1)[0] not in ("/data.json", "/"):
            return self._send(404, {"error": "not found"})
        self._send(200, {**self.leitor.estado, "painel_sensores": 1})

    def _send(self, code, obj):
        dados = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(dados)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(dados)


def main():
    ap = argparse.ArgumentParser(description="Sensores de hardware para o painel.")
    ap.add_argument("--uma-vez", action="store_true", help="imprime uma leitura e sai")
    args = ap.parse_args()

    leitor = Leitor()
    if args.uma_vez:
        print(json.dumps(leitor.ler(), indent=2, ensure_ascii=False))
        return 0

    def loop():
        while True:
            leitor.ler()
            time.sleep(INTERVALO)

    threading.Thread(target=loop, daemon=True).start()
    Servidor.leitor = leitor
    servidor = ThreadingHTTPServer(("127.0.0.1", PORTA), Servidor)
    servidor.daemon_threads = True
    print(f"sensores em http://127.0.0.1:{PORTA}/data.json", flush=True)
    servidor.serve_forever()
    return 0


if __name__ == "__main__":
    sys.exit(main())
