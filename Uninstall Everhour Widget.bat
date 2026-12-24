@echo off
rem Removes the Everhour widget from this PC. It asks first, and can keep
rem your settings. Your time in Everhour is not touched.
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0EverhourWidget.ps1" -Uninstall
