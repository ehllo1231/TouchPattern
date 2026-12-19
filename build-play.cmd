@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\build-android.ps1" -Play %*
if errorlevel 1 (
    pause
    exit /b 1
)
