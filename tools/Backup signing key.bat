@echo off
rem Saves the update-signing key to a password-protected file. Keep that file
rem and its password somewhere safe (not on this PC, not in the project folder).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0backup-key.ps1"
pause
