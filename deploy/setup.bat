@echo off
setlocal EnableExtensions
chcp 65001 >nul
cd /d "%~dp0\.."

set "MODE=%~1"
if "%MODE%"=="" set "MODE=cpu"
if /I not "%MODE%"=="cpu" if /I not "%MODE%"=="cuda" (
  echo Usage: deploy\setup.bat cpu  or  deploy\setup.bat cuda
  pause
  exit /b 1
)

where uv >nul 2>&1
if errorlevel 1 (
  echo uv not found. Install from https://docs.astral.sh/uv/ then re-run.
  pause
  exit /b 1
)

rem Avoid hardlink warning when cache and .venv are on different drives
set "UV_LINK_MODE=copy"

echo [1/3] uv sync ...
uv sync
if errorlevel 1 goto :fail

if /I "%MODE%"=="cuda" (
  echo [2/3] install CUDA torch cu121 ...
  uv pip install torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu121
) else (
  echo [2/3] install CPU torch ...
  uv pip install torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cpu
)
if errorlevel 1 goto :fail

echo [3/3] check ...
rem --no-sync: do not let uv run reinstall lockfile torch and undo step 2
uv run --no-sync python -c "import torch; print('torch', torch.__version__); print('cuda_available', torch.cuda.is_available())"
if errorlevel 1 goto :fail

if /I "%MODE%"=="cuda" (
  uv run --no-sync python -c "import torch,sys; sys.exit(0 if torch.cuda.is_available() else 1)"
  if errorlevel 1 (
    echo.
    echo WARN: DEVICE=cuda but torch.cuda.is_available^(^)=False.
    echo Check NVIDIA driver, then re-run: deploy\setup.bat cuda
    echo Do not use plain "uv run" after setup; start scripts use --no-sync.
  )
)

if not exist "checkpoints\devision\model.safetensors" (
  echo WARN: no local checkpoint. First start may download lukbit/devision.
)

echo.
echo OK. Start API: set DEVICE=%MODE% ^& start-api.bat
echo OK. Or: set DEVICE=%MODE% ^&^& start-api.bat
pause
exit /b 0

:fail
echo Setup failed.
pause
exit /b 1