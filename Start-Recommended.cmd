@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-Pi.ps1" -Recommended %*
if errorlevel 1 pause
