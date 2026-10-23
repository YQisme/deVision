@echo off
setlocal EnableExtensions
chcp 65001 >nul
cd /d "%~dp0\.."

if "%DEVICE%"=="" set "DEVICE=cpu"
if "%PORT%"=="" set "PORT=8000"
rem 0.0.0.0 = allow LAN; use 127.0.0.1 for local-only
if "%HOST%"=="" set "HOST=0.0.0.0"

echo [deVision] starting resident API ...
echo Local:  http://127.0.0.1:%PORT%/predict
echo LAN:    http://^<this-pc-ip^>:%PORT%/predict
echo Health: http://127.0.0.1:%PORT%/health
echo Bind:   %HOST%:%PORT%  Device: %DEVICE%
echo.
echo Loading model, please wait (first start may take ~30s) ...
echo.

rem --no-sync keeps CUDA/CPU torch installed by deploy\setup.bat
uv run --no-sync python deploy/server.py --host %HOST% --device %DEVICE% --port %PORT%
if errorlevel 1 (
  echo.
  echo Failed. Make sure uv is installed and run deploy\setup.bat cpu^|cuda first.
  pause
)