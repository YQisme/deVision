@echo off
chcp 65001 >nul
cd /d "%~dp0.."

set "NAME=devision-portable-%DATE:~0,4%%DATE:~5,2%%DATE:~8,2%"
set "NAME=%NAME: =0%"
set "OUT=%TEMP%\%NAME%"

echo Packing %NAME%.zip ...
if exist "%OUT%" rmdir /s /q "%OUT%"
mkdir "%OUT%"

where tar >nul 2>&1
if errorlevel 1 (
  echo Need Windows tar.exe or compress manually.
  pause
  exit /b 1
)

:: 用 tar 打包，排除大目录与虚拟环境
tar -a -cf "%CD%\%NAME%.zip" ^
  --exclude=".venv" --exclude=".git" --exclude="__pycache__" ^
  --exclude="data" --exclude="runs" --exclude="examples/pic" ^
  --exclude="*.pyc" ^
  deploy pyproject.toml uv.lock README.md LICENSE ^
  start-api.bat start-web.bat start-api.sh start-web.sh ^
  src configs examples assets docs scripts tests AGENTS.md CLAUDE.md TODO.md .python-version 2>nul

if exist "checkpoints\devision\model.safetensors" (
  tar -a -rf "%CD%\%NAME%.zip" checkpoints\devision
) else (
  echo WARN: checkpoints\devision missing. Target needs HF or manual model copy.
)

echo Done: %CD%\%NAME%.zip
echo On target: unzip, run deploy\setup.bat cpu or deploy\setup.bat cuda, then start-api.bat
pause
