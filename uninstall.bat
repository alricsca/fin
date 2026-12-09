@echo off
setlocal
REM This batch file uninstalls Fin by running the PowerShell uninstall script.
REM It bypasses the execution policy to ensure the script can run without manual configuration.
where pwsh.exe >nul 2>nul
if %errorlevel% equ 0 (
    echo Launching uninstaller via PowerShell 7 (pwsh.exe)...
    pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall.ps1" %*
) else (
    echo Launching uninstaller via Windows PowerShell (powershell.exe)...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall.ps1" %*
)
pause
