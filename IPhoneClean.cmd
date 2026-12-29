@echo off
start "IPhoneClean" /min powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\aggiorna.ps1"
