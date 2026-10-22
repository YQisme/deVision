@echo off
chcp 65001 >nul
cd /d "%~dp0.."

echo.
echo 离线包建议在「与目标机相同系统」上制作。
echo 若目标是 Linux 无网机，请在 Linux 或 WSL 里运行:
echo   ./deploy/pack-offline.sh cuda
echo.
echo 本 bat 仅提示；Windows 无网目标可用有网 Windows 机手动:
echo   1. 准备 checkpoints\devision
echo   2. uv pip download ... 到 offline\wheels
echo   3. 连同源码一起拷贝
echo.
pause
