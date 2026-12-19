@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" -Recommended %*
set "result=%errorlevel%"
if not "%result%"=="0" echo Setup failed. Check the messages above.
pause
exit /b %result%
