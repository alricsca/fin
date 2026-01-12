<#
.SYNOPSIS
  User preferences for the Fin PowerShell environment.
.DESCRIPTION
  This file allows you to customize the look, feel, and behavior of Fin.
  It is sourced by fin.ps1 on startup.
#>

$global:FinPreferences = @{
    LogoCommand = 'fastfetch'

    # Optional custom greeting
    # CustomGreeting = {
    #     Write-Host "My Custom Greeting!" -ForegroundColor Magenta
    #     sysinfo
    # }

    Colors = @{
        Default   = 'White'
        Success   = 'Green'
        Warning   = 'Yellow'
        Error     = 'Red'
        Info      = 'Cyan'
        Highlight = 'Green'
    }
}
