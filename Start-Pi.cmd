@echo off
title Pi Docker - Qwen4 MTP 192K
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0pi-docker\Start-Pi-Docker.ps1" %*
if errorlevel 1 pause
