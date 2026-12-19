@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" -Recommended %*
if not errorlevel 1 echo Ready. Use Start-Recommended.cmd to launch Pi.
pause
