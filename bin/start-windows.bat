@echo off
rem Double-click starter for Windows: runs start-windows.ps1 without changing the system execution policy.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0start-windows.ps1" %*
set code=%errorlevel%
if not "%code%"=="0" pause
exit /b %code%
