@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0gitupload.ps1" %*
echo.
pause
