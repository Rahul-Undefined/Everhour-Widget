@echo off
rem Makes "Share\Everhour Widget" (and a .zip) to give to anyone, with your
rem team's settings if you made them with "Make Team Package.bat".
rem On their laptop they double-click "Install Everhour Widget.cmd".
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0EverhourWidget.ps1" -BuildShare
pause
