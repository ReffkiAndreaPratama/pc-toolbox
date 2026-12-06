@echo off
rem Launcher PC Toolbox - double-click file ini
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-Toolbox.ps1" %*
pause
