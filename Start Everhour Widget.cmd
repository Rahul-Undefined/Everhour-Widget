@echo off
rem Starts the Everhour widget from this folder. It also sets itself to run
rem at every sign-in.
start "" "%SystemRoot%\System32\conhost.exe" --headless "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0EverhourWidget.ps1"
