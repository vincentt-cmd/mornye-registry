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
import runpy
import sys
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

sys.argv = ["mornye", "--web", "--host", "127.0.0.1", "--port", "8002"]
runpy.run_module("mornye", run_name="__main__")
