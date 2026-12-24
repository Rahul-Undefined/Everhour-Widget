@echo off
rem Installs the Everhour widget for this Windows user (no admin rights):
rem copies it to %LOCALAPPDATA%\Programs\EverhourWidget and starts it there,
rem so it keeps working even if this folder is deleted afterwards.
title Everhour Widget
if not exist "%~dp0EverhourWidget.ps1" (
  echo.
  echo   Please unzip the folder first: right-click the zip, choose Extract All,
  echo   then run this file from the new folder.
  echo.
  pause
  exit /b 1
)
echo.
echo   Installing the Everhour widget...
start "" "%SystemRoot%\System32\conhost.exe" --headless "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0EverhourWidget.ps1" -Setup
echo   Done. It opens on your desktop in a moment.
"%SystemRoot%\System32\timeout.exe" /t 4 >nul
