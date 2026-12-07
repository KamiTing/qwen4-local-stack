@echo off
title Pi Lite (bwrap Sandbox) - Qwen4 MTP 128K
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0pi-lite\Start-Pi-Lite.ps1" %*
if errorlevel 1 pause
