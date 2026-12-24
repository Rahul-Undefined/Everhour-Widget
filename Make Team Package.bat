@echo off
rem Makes Share\Everhour Widget.zip with your company's work hours, break and
rem meeting words, allowance and target already filled in. Send that one zip
rem to everyone; each person only pastes their own Everhour API token.
start "" "%SystemRoot%\System32\conhost.exe" --headless "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0EverhourWidget.ps1" -BuildTeam
