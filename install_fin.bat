@echo off
setlocal
where pwsh.exe >nul 2>nul
if %errorlevel% equ 0 (
    echo Launching installer via PowerShell 7 (pwsh.exe)...
    pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
) else (
    echo Launching installer via Windows PowerShell (powershell.exe)...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
)
pause