@echo off
rem Double-click starter for Windows: runs get-subtitles.ps1 without changing the system execution policy.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0get-subtitles.ps1" %*
set code=%errorlevel%
pause
exit /b %code%
