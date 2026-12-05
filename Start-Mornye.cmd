@echo off
setlocal
set "MORNYE_LAUNCHER_FILE=%~f0"
set "MORNYE_PYTHON=%USERPROFILE%\mornye-test-venv\Scripts\python.exe"
if not exist "%MORNYE_PYTHON%" (
  echo Mornye's Python environment was not found at "%MORNYE_PYTHON%".
  pause
  exit /b 1
)
"%MORNYE_PYTHON%" -c "import os,pathlib; s=pathlib.Path(os.environ['MORNYE_LAUNCHER_FILE']).read_text(encoding='utf-8-sig'); exec(compile(s.split('\n# BEGIN PYTHON\n',1)[1],'<Mornye launcher>','exec'))"
if errorlevel 1 pause
exit /b

# BEGIN PYTHON
import inspect
import json
from pathlib import Path
import runpy
import subprocess
import sys
import time
from urllib.request import ProxyHandler, build_opener
from mornye.extensions.provider import JSExtensionProvider

original = getattr(JSExtensionProvider, "_provider_match_options", None)
if original and "resolve_links" in inspect.signature(original).parameters:
    async def match_options(self, metadata, **kwargs):
        if self.name == "ext:qobuz-web":
            kwargs["resolve_links"] = False
        return await original(self, metadata, **kwargs)

    JSExtensionProvider._provider_match_options = match_options
    print("Fast Qobuz lookup enabled.", flush=True)
else:
    print("This Mornye version uses a different resolver. Starting with normal lookup.", flush=True)

# Share the gateway deadline among Qobuz workers and across launcher restarts.
import math
import threading
from email.utils import parsedate_to_datetime

deadline_file = Path.home() / ".mornye" / "qobuz-zarz-retry-until.txt"
deadline_lock = threading.Lock()
try:
    gateway_until = float(deadline_file.read_text())
    if not math.isfinite(gateway_until):
        gateway_until = 0
except (OSError, ValueError):
    gateway_until = 0

def retry_seconds(reply):
    headers = reply.get("headers") or {}
    header = next((v for k, v in headers.items() if k.lower() == "retry-after"), None)
    body = reply.get("body") or {}
    if isinstance(body, str):
        try:
            body = json.loads(body)
        except ValueError:
            body = {}
    for value in (header, reply.get("retryAfterSeconds"),
                  body.get("retry_after") if isinstance(body, dict) else None):
        if value is None:
            continue
        try:
            seconds = float(value)
        except (ValueError, TypeError):
            try:
                seconds = parsedate_to_datetime(str(value)).timestamp() - time.time()
            except (ValueError, TypeError, OverflowError):
                continue
        if math.isfinite(seconds) and seconds >= 0:
            return seconds
    return 60

signed_request = getattr(JSExtensionProvider, "_session_signed_fetch_handler", None)
if signed_request:
    async def respect_gateway_wait(self, method, path, body, headers):
        global gateway_until
        if self.name != "ext:qobuz-web" or not self._settings.get("customEndpoint"):
            return await signed_request(self, method, path, body, headers)
        deferred = {"error": "Zarz fallback paused. Review this recording if public Qobuz cannot match it."}
        with deadline_lock:
            if time.time() < gateway_until:
                return deferred
        reply = await signed_request(self, method, path, body, headers)
        if str(reply.get("statusCode")) != "429" and str(reply.get("code")) != "RATE_LIMITED":
            return reply
        with deadline_lock:
            gateway_until = max(gateway_until, time.time() + retry_seconds(reply))
            try:
                deadline_file.parent.mkdir(parents=True, exist_ok=True)
                tmp = deadline_file.with_suffix(".tmp")
                tmp.write_text(str(gateway_until))
                tmp.replace(deadline_file)
            except OSError:
                print("Zarz cooldown saved for this session only.", flush=True)
        print("Zarz fallback paused until", time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(gateway_until)), flush=True)
        return deferred

    JSExtensionProvider._session_signed_fetch_handler = respect_gateway_wait
else:
    print("Gateway cooldown hook unavailable in this Mornye version.", flush=True)

local_http = build_opener(ProxyHandler({}))

def adapter_ready():
    try:
        with local_http.open("http://127.0.0.1:8003/", timeout=1) as response:
            health = json.load(response)
        return (isinstance(health, dict) and health.get("status") == "online"
                and str(health.get("version", "")).startswith("adapter-"))
    except (OSError, ValueError):
        return False

adapter = None
try:
    if adapter_ready():
        print("Using the running Qobuz adapter.", flush=True)
    else:
        downloads = Path.home() / "Downloads"
        script = downloads / "qobuz_mornye_adapter.py"
        cli = downloads / "qobuzdl" / "qobuz-dl-windows-amd64.exe"
        for path in (script, cli):
            if not path.is_file():
                sys.exit(f"Missing file: {path}")
        print("Starting the Qobuz adapter...", flush=True)
        adapter = subprocess.Popen([sys.executable, "-u", str(script), "--exe", str(cli)])
        deadline = time.monotonic() + 20
        while not adapter_ready():
            if adapter.poll() is not None:
                sys.exit(f"Qobuz adapter stopped during startup (exit {adapter.returncode}).")
            if time.monotonic() >= deadline:
                sys.exit("Qobuz adapter did not become ready on port 8003.")
            time.sleep(0.25)
        print("Qobuz adapter ready.", flush=True)

    sys.argv = ["mornye", "--web", "--host", "127.0.0.1", "--port", "8002"]
    runpy.run_module("mornye", run_name="__main__")
finally:
    if adapter is not None and adapter.poll() is None:
        adapter.terminate()
        adapter.wait()
