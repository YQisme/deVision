@echo off
setlocal EnableExtensions
cd /d "%~dp0"

set "MODE=%~1"
if "%MODE%"=="" set "MODE=web"
if /i "%MODE%"=="--help" goto :help
if /i not "%MODE%"=="api" if /i not "%MODE%"=="web" (
    echo Invalid mode: %MODE%
    goto :fail
)

if not defined DEVICE set "DEVICE=auto"
if not defined PORT set "PORT=8000"
if not defined HOST set "HOST=0.0.0.0"

rem Install dependencies on first use. Preserve an existing CPU/CUDA environment.
if not exist ".venv\Scripts\python.exe" (
    where uv >nul 2>&1
    if errorlevel 1 (
        echo uv is required for the first run: https://docs.astral.sh/uv/
        goto :fail
    )
    echo Installing dependencies ...
    uv sync --no-dev
    if errorlevel 1 goto :fail
)

set "PYTHON=.venv\Scripts\python.exe"
set "PYTHONPATH=%~dp0src;%PYTHONPATH%"
set "CKPT=checkpoints\devision"
if not exist "%CKPT%\model.safetensors" set "CKPT=lukbit/devision"

echo [deVision] Mode: %MODE%  Device: %DEVICE%
echo Checkpoint: %CKPT%
if /i "%MODE%"=="web" (
    echo Web: http://127.0.0.1:%PORT%/
    "%PYTHON%" -c "from devision.serve import serve_main; serve_main()" --checkpoint "%CKPT%" --device "%DEVICE%" --port "%PORT%" --open-browser
) else (
    echo API: http://127.0.0.1:%PORT%/predict
    echo Health: http://127.0.0.1:%PORT%/health
    "%PYTHON%" deploy\server.py --checkpoint "%CKPT%" --device "%DEVICE%" --host "%HOST%" --port "%PORT%"
)
if errorlevel 1 goto :fail
exit /b 0

:help
echo Usage: run.bat [api^|web]
echo Default: web (opens browser). Set DEVICE=auto^|cpu^|cuda, PORT, and HOST (API only) as needed.
exit /b 0

:fail
echo.
echo Failed to start deVision. See the error above.
pause
exit /b 1
