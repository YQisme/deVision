@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0\.."

for /f %%I in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd"') do set "STAMP=%%I"
set "NAME=devision-portable-%STAMP%"
set "ZIP=%CD%\%NAME%.zip"

echo Packing %NAME%.zip ...
if exist "%ZIP%" del /f /q "%ZIP%"

where tar >nul 2>&1
if errorlevel 1 (
  echo Need Windows tar.exe or compress manually.
  pause
  exit /b 1
)

set "ITEMS="
for %%P in (
  deploy
  pyproject.toml
  uv.lock
  README.md
  LICENSE
  start-api.bat
  start-web.bat
  start-api.sh
  start-web.sh
  src
  configs
  examples
  assets
  docs
  scripts
  tests
  AGENTS.md
  CLAUDE.md
  TODO.md
  .python-version
) do if exist "%%P" set "ITEMS=!ITEMS! "%%P""

if exist "checkpoints\devision\model.safetensors" (
  set "ITEMS=!ITEMS! "checkpoints\devision""
) else (
  echo WARN: checkpoints\devision missing. Target needs HF or manual model copy.
)

rem One-shot zip; do not use tar -a -rf (Windows tar rejects -a with -r)
tar -a -cf "%ZIP%" --exclude=".venv" --exclude=".git" --exclude="__pycache__" --exclude="data" --exclude="runs" --exclude="examples/pic" --exclude="*.pyc" !ITEMS!
if errorlevel 1 (
  echo Pack failed.
  pause
  exit /b 1
)

if not exist "%ZIP%" (
  echo Pack failed: %ZIP% not created.
  pause
  exit /b 1
)

echo Done: %ZIP%
echo On target: unzip, run deploy\setup.bat cpu or deploy\setup.bat cuda, then start-api.bat
pause