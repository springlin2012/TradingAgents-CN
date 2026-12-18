@echo off
rem TradingAgents-CN frontend + backend launcher (double-click to run)
rem Extra args are passed through, e.g.: start_all.bat -SkipInstall
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start_all.ps1" %*
pause
