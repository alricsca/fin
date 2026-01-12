@echo off
REM This batch file uninstalls Fin by running the PowerShell uninstall script.
REM It bypasses the execution policy to ensure the script can run without manual configuration.

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0\uninstall.ps1"
pause
