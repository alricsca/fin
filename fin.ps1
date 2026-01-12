<#
.SYNOPSIS
  Fin: A loader for the Fin PowerShell enhancement suite.

.DESCRIPTION
  Source this file from your PowerShell profile. Features:
  - Elegant greeting via fastfetch
  - Directory history navigation (n, p, fin -d)
  - Fish-like aliases and helpers
  - Unix-style commands and system info helpers
  - Cross-platform fallbacks; Windows-first defaults
#>

# Script root detection
if ($MyInvocation.MyCommand.CommandType -eq 'ExternalScript') {
    $FinScriptRoot = Split-Path -Path $MyInvocation.MyCommand.Path -Parent
} else {
    $FinScriptRoot = Split-Path -Path $MyInvocation.PSScriptRoot -Parent
}

# =============================================================================
# Platform and Version Detection - FIXED FOR PS5.1
# =============================================================================
# PS5.1-compatible platform detection
$global:FinIsWindows = $true
$global:FinIsLinux = $false
$global:FinIsMacOS = $false
if ($PSVersionTable.Platform) {
    $global:FinIsWindows = $PSVersionTable.Platform -eq 'Win32NT'
    $global:FinIsLinux = $PSVersionTable.Platform -eq 'Unix'
    $global:FinIsMacOS = $PSVersionTable.Platform -eq 'MacOSX'
} elseif ($PSVersionTable.PSEdition -eq 'Core') {
    $global:FinIsWindows = $env:OS -eq 'Windows_NT'
}

# =============================================================================
# Paths and profile-aware locations
# =============================================================================
$FinProfileDir = [System.IO.Path]::GetDirectoryName($PROFILE)
if (-not $FinProfileDir) { $FinProfileDir = (Get-Location).ProviderPath }
$FinModuleDir = Join-Path -Path $FinScriptRoot -ChildPath 'modules'

# =============================================================================
# Load Preferences
# =============================================================================
$FinPreferencesPath = Join-Path -Path $FinScriptRoot -ChildPath 'preferences.ps1'
if (Test-Path $FinPreferencesPath) {
    . $FinPreferencesPath
} else {
    $global:FinPreferences = @{
        LogoCommand = 'fastfetch'
        Colors      = @{ Success = 'Green'; Warning = 'Yellow'; Error = 'Red'; Info = 'Cyan'; Highlight = 'Green' }
    }
}

# =============================================================================
# fin dispatcher
# =============================================================================
function fin {
    [CmdletBinding()]
    param([string[]]$RemainingArgs)

    $normalized = ConvertTo-NormalizedArgs -InputArgs $RemainingArgs
    $history = Get-FinHistory

    if ($normalized.Flags -contains '-d') {
        # DIRECTORY MODE
        $finArgs = $normalized.PassThrough + $normalized.Numbers

        if ($finArgs.Count -eq 0) {
            for ($i = 0; $i -lt $history.History.Count; $i++) {
                if ($i -eq $history.Index) {
                    $marker = " -> "
                    $color = "Green"
                } else {
                    $marker = "    "
                    $color = "White"
                }
                Write-Host ("{0}{1} {2}" -f $marker, $i, $history.History[$i]) -ForegroundColor $color
            }
            return
        }

        if ($finArgs.Count -eq 1 -and $finArgs[0] -match '^-?\d+$') {
            $index = [int]$finArgs[0]
            if ($index -lt 0) {
                $target = $history.Index + $index
                if ($target -ge 0 -and $target -lt $history.History.Count) {
                    $history.Index = $target
                    Set-Location $history.History[$history.Index]
                    $history.Save()
                } else {
                    Write-Warning "Relative jump out of range for directory history."
                }
            } else {
                if ($index -lt $history.History.Count) {
                    $history.Index = $index
                    Set-Location $history.History[$history.Index]
                    $history.Save()
                } else {
                    Write-Warning "Invalid directory history index: $index"
                }
            }
        } else {
            Write-Warning "Invalid arguments for fin directory mode. Use '-d' with an optional numeric index."
        }
    } else {
        # COMMAND HISTORY MODE
        Invoke-HistoryUnified @RemainingArgs
    }
}

# =============================================================================
# Initialize Enhanced Environment with Elegant Greeting
# =============================================================================

function Show-Greeting {
    if ($global:FinProfileHasErrors) {
        Write-Warning "Errors occurred during profile loading. See Fin-Error.log for details."
        return
    }
    
    # Display logo or fallback system info
    if (Get-Command fastfetch -ErrorAction SilentlyContinue) {
        fastfetch        
    } else {
        if ($global:FinIsWindows) { $os = "Windows" }
        elseif ($global:FinIsLinux) { $os = "Linux" }
        elseif ($global:FinIsMacOS) { $os = "macOS" }
        else { $os = "Unknown OS" }

        if ($PSVersionTable.PSEdition -eq 'Core') { $edition = "PowerShell Core" }
        else { $edition = "Windows PowerShell" }
        $version = $PSVersionTable.PSVersion.ToString()

        Write-Host ""
        Write-Host "Welcome to FinShell!" -ForegroundColor Cyan
        Write-Host ("Running on {0} ({1}) - v{2}" -f $os, $edition, $version)
        Write-Host "Platform: Win: $global:FinIsWindows, Lin: $global:FinIsLinux, Mac: $global:FinIsMacOS"
    }
  
    # Show first-run info directly beneath logo or system info
    if (Get-Command 'Show-FirstRunInfo' -ErrorAction SilentlyContinue) {
        Show-FirstRunInfo
    }
}

function Show-FirstRunInfo {
    Write-Host "Enhanced Fish environment loaded with 60+ commands!" -ForegroundColor Green
    Write-Host "New commands: time, tar, curl, wget, alias, unalias, export, unset, source, funced, funcsave" -ForegroundColor Yellow
    Write-Host "              seq, yes, xargs, tr, sed, awk, weather, calc, clip, lscpu, lsmem, lsusb, lspci" -ForegroundColor Yellow
    Write-Host "              dig, ping, netstat, ip, top, pkill, jobs, bg, fg, md5sum, sha1sum, sha256sum, base64" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Useful commands: ls, tree, sysinfo, fin, n, p, grep, math, reload" -ForegroundColor Green
}

# =============================================================================
# Load Fin modules - FIXED MODULE LOADING ORDER
# =============================================================================

# Load modules in dependency order
$moduleLoadOrder = @('history', 'directory-history', 'display-utils', 'unix-commands', 'shims')
foreach ($module in $moduleLoadOrder) {
    $modulePath = Join-Path $FinModuleDir "$module.psm1"
    if (Test-Path $modulePath) {
        try {
            Import-Module $modulePath -Force -ErrorAction Stop
            Write-Verbose "Imported module: $module"
        } catch {
            $errorMessage = "Failed to import ${module}: $($_.Exception.Message)"
            Write-Warning $errorMessage
            $errorMessage | Out-File -FilePath (Join-Path $FinScriptRoot 'Fin-Error.log') -Append
            $global:FinProfileHasErrors = $true
        }
    }
}

# Dot-source any remaining helper scripts (*.ps1)
Get-ChildItem -Path $FinModuleDir -Filter '*.ps1' | ForEach-Object {
    try { 
        . $_.FullName 
        Write-Verbose "Loaded script: $($_.Name)"
    }
    catch { 
        $errorMessage = "Failed to load script: $($_.Name). Error: $($_.Exception.Message)"
        Write-Error $errorMessage
        $errorMessage | Out-File -FilePath (Join-Path $FinScriptRoot 'Fin-Error.log') -Append
        $global:FinProfileHasErrors = $true
    }
}

# Import any other .psm1 modules besides Shims
Get-ChildItem -Path $FinModuleDir -Filter '*.psm1' | Where-Object { $_.Name -notin ($moduleLoadOrder + 'shims') } | ForEach-Object {
    try {
        Import-Module $_.FullName -Force
        Write-Verbose "Imported module: $($_.Name)"
    } catch {
        $errorMessage = "Failed to import module: $($_.Name). Error: $($_.Exception.Message)"
        Write-Error $errorMessage
        $errorMessage | Out-File -FilePath (Join-Path $FinScriptRoot 'Fin-Error.log') -Append
        $global:FinProfileHasErrors = $true
    }
}

# Register shims if available
if (Get-Command 'Register-AllShims' -ErrorAction SilentlyContinue) {
    Register-AllShims
} else {
    Write-Warning "Register-AllShims function not found. Some commands may not work properly."
}

# Show greeting on first run
if (-not $global:FinStartupShown) {
    if (Get-Command 'Show-Greeting' -ErrorAction SilentlyContinue) { 
        Show-Greeting 
    }
    $global:FinStartupShown = $true
}
