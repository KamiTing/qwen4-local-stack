@echo off
setlocal
set "RIO=%ProgramFiles%\Rio\rio.exe"
if exist "%RIO%" (
  start "" "%RIO%" --title "Safe-ARTEX (bwrap Sandbox)" -w "%~dp0..\.." -e powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-Artex-Safe.ps1" %*
) else (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-Artex-Safe.ps1" %*
)
