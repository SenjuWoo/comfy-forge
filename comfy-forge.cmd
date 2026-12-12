@echo off
setlocal DisableDelayedExpansion
rem comfy-forge agent entry point: plan, doctor, capabilities and every lane (TOOLS\comfy_forge.py)
set "CF_PY=python"
if defined COMFY_PYTHON set "CF_PY=%COMFY_PYTHON%"
"%CF_PY%" "%~dp0TOOLS\comfy_forge.py" %*
exit /b %ERRORLEVEL%
