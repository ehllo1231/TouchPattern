@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\normalize-songs.ps1" %*
exit /b %errorlevel%
