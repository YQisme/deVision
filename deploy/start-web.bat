@echo off
setlocal EnableExtensions
chcp 65001 >nul
cd /d "%~dp0\.."
set "PYTHONPATH=%CD%\src;%PYTHONPATH%"

if "%DEVICE%"=="" set "DEVICE=cpu"
if "%PORT%"=="" set "PORT=8000"
set "CKPT=checkpoints\devision"

if not exist "%CKPT%\model.safetensors" (
  echo Local checkpoint not found: %CKPT%
  echo Falling back to lukbit/devision
  set "CKPT=lukbit/devision"
)

echo [deVision] starting Web Demo ...
echo Browser: http://127.0.0.1:%PORT%
echo Checkpoint: %CKPT%
echo Device: %DEVICE%
echo.
echo Loading model, please wait (first start may take ~30s) ...
echo.

rem --no-sync keeps CUDA/CPU torch installed by deploy\setup.bat
uv run --no-sync devision-serve --checkpoint %CKPT% --device %DEVICE% --port %PORT% --open-browser
if errorlevel 1 (
  echo.
  echo Failed. Make sure uv is installed and run deploy\setup.bat cpu^|cuda first.
  pause
)
