@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0connect.ps1" -Big %*
if errorlevel 1 pause
