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

local_http = build_opener(ProxyHandler({}))

def adapter_ready():
    try:
        with local_http.open("http://127.0.0.1:8003/health", timeout=1) as response:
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
