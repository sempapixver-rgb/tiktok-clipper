@echo off
setlocal
cd /d "%~dp0"
echo Arraste um video para este arquivo (UM-CLICK.bat) ou use TikTokClipper.bat para o menu.
echo Para instalar dependencias de legendas: setup.bat
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0TikTokClipper.ps1"
