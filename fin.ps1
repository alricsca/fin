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

# Re-entrancy guard to prevent duplicate initialization in multi-profile setups
if ($global:FinLoaded) {
    return
}
$global:FinLoaded = $true

# Script root detection (compatible with PS 5.1 and PS 7+)
$FinScriptRoot = $PSScriptRoot
if (-not $FinScriptRoot -and $MyInvocation.MyCommand.Path) {
    $FinScriptRoot = Split-Path -Path $MyInvocation.MyCommand.Path -Parent
}
$global:FinScriptRoot = $FinScriptRoot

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
$global:FinProfileDir = $FinProfileDir
$FinModuleDir = Join-Path -Path $FinScriptRoot -ChildPath 'modules'

# =============================================================================
# Load Preferences
# =============================================================================
$FinPreferencesPath = Join-Path -Path $FinScriptRoot -ChildPath 'preferences.ps1'
if (-not (Test-Path $FinPreferencesPath)) {
    $FinPreferencesPath = Join-Path -Path $FinModuleDir -ChildPath 'preferences.ps1'
}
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
function global:fin {
    <#
    .SYNOPSIS
        Fin master command dispatcher, navigation tool, and history manager.

    .DESCRIPTION
        Fin brings Fish-like shell ergonomics and unified command history to PowerShell.
        It provides instantaneous directory stack navigation, cross-session persistent command
        history retrieval, and environment status.

    .PARAMETER d
        Directory history mode.
        - Without an index: Displays visited directory stack with '->' marking current location.
        - With a positive index (e.g. 'fin -d 2'): Jumps directly to directory index 2.
        - With a negative relative index (e.g. 'fin -d -1'): Moves backward 1 directory in stack.

    .PARAMETER f
        Full history mode.
        Displays the complete, persistent global command history across all past and current sessions.

    .PARAMETER i
        Info mode (Aliases: --info, -i, --welcome, --greeting, --about).
        Reproduces the initial startup greeting screen (fastfetch logo/system summary and Fin command overview).

    .PARAMETER RemainingArgs
        Additional arguments passed to history search, directory jumps, or relative command retrieval.
        Passing a negative number (e.g. 'fin -5') retrieves the 5th-to-last executed command.

    .EXAMPLE
        fin
        Displays recent session command history.

    .EXAMPLE
        fin -d
        Lists visited directories in the current navigation history stack.

    .EXAMPLE
        fin -d 2
        Jumps to directory index 2 from the history stack.

    .EXAMPLE
        fin -d -1
        Jumps back one directory relative to current position.

    .EXAMPLE
        fin -f
        Displays full persistent global command history across all sessions.

    .EXAMPLE
        fin --full
        Equivalent to 'fin -f'.

    .EXAMPLE
        fin -5
        Retrieves the 5th-to-last command executed across sessions.

    .EXAMPLE
        fin --info
        Reproduces the initial startup greeting screen and system information.

    .EXAMPLE
        fin -i
        Short form to reproduce the startup welcome and system info screen.

    .LINK
        history
    .LINK
        n
    .LINK
        p
    #>
    [CmdletBinding()]
    param(
        [switch]$d,
        [switch]$f,
        [Alias('info','welcome','greeting','about')]
        [switch]$i,
        [Parameter(ValueFromRemainingArguments = $true)]
        [string[]]$RemainingArgs
    )

    $allArgs = @()
    if ($d) { $allArgs += '-d' }
    if ($f) { $allArgs += '-f' }
    if ($i) { $allArgs += '-i' }
    if ($RemainingArgs) { $allArgs += $RemainingArgs }

    $normalized = ConvertTo-NormalizedArgs -InputArgs $allArgs
    $history = Get-FinHistory

    # INFO / GREETING MODE (--info, -i, --welcome, --greeting, --about)
    if ($i -or ($normalized.Flags -contains '-i') -or ($normalized.Flags -contains '--info') -or ($normalized.Flags -contains '--welcome') -or ($normalized.Flags -contains '--greeting') -or ($normalized.Flags -contains '--about')) {
        Show-Greeting
        return
    }

    if ($d -or ($normalized.Flags -contains '-d')) {
        # DIRECTORY MODE
        $finArgs = $normalized.PassThrough + $normalized.Numbers

        if ($finArgs.Count -eq 0) {
            for ($idx = 0; $idx -lt $history.History.Count; $idx++) {
                if ($idx -eq $history.Index) {
                    $marker = " -> "
                    $color = "Green"
                } else {
                    $marker = "    "
                    $color = "White"
                }
                Write-Host ("{0}{1} {2}" -f $marker, $idx, $history.History[$idx]) -ForegroundColor $color
            }
            return
        }

        if ($finArgs.Count -eq 1 -and $finArgs[0] -match '^-?\d+$') {
            $index = [int]$finArgs[0]
            if ($index -lt 0) {
                $target = $history.Index + $index
                if ($target -ge 0 -and $target -lt $history.History.Count) {
                    $targetPath = $history.History[$target]
                    if (Test-Path -Path $targetPath) {
                        $history.Index = $target
                        Microsoft.PowerShell.Management\Set-Location -Path $targetPath
                        $history.Save()
                    } else {
                        Write-Warning "Directory no longer exists: $targetPath"
                    }
                } else {
                    Write-Warning "Relative jump out of range for directory history."
                }
            } else {
                if ($index -lt $history.History.Count) {
                    $targetPath = $history.History[$index]
                    if (Test-Path -Path $targetPath) {
                        $history.Index = $index
                        Microsoft.PowerShell.Management\Set-Location -Path $targetPath
                        $history.Save()
                    } else {
                        Write-Warning "Directory no longer exists: $targetPath"
                    }
                } else {
                    Write-Warning "Invalid directory history index: $index"
                }
            }
        } else {
            Write-Warning "Invalid arguments for fin directory mode. Use '-d' with an optional numeric index."
        }
    } else {
        # COMMAND HISTORY MODE
        Invoke-HistoryUnified @allArgs
    }
}

# =============================================================================
# Initialize Enhanced Environment with Elegant Greeting
# =============================================================================

function global:Show-Greeting {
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

function global:Show-FirstRunInfo {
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
            Import-Module $modulePath -Global -Force -ErrorAction Stop
            Write-Verbose "Imported module: $module"
        } catch {
            $errorMessage = "Failed to import ${module}: $($_.Exception.Message)"
            Write-Warning $errorMessage
            $errorMessage | Out-File -FilePath (Join-Path $FinScriptRoot 'Fin-Error.log') -Append
            $global:FinProfileHasErrors = $true
        }
    }
}

# Dot-source any remaining helper scripts (*.ps1), excluding preferences.ps1 (already loaded above)
Get-ChildItem -Path $FinModuleDir -Filter '*.ps1' | Where-Object { $_.Name -ne 'preferences.ps1' } | ForEach-Object {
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

# Import any additional .psm1 modules not already loaded in $moduleLoadOrder
Get-ChildItem -Path $FinModuleDir -Filter '*.psm1' | Where-Object { $_.BaseName -notin $moduleLoadOrder } | ForEach-Object {
    try {
        Import-Module $_.FullName -Global -Force
        Write-Verbose "Imported module: $($_.Name)"
    } catch {
        $errorMessage = "Failed to import module: $($_.Name). Error: $($_.Exception.Message)"
        Write-Error $errorMessage
        $errorMessage | Out-File -FilePath (Join-Path $FinScriptRoot 'Fin-Error.log') -Append
        $global:FinProfileHasErrors = $true
    }
}

# Load user-persisted functions created via funcsave
$FinUserFunctionsDir = Join-Path -Path $FinProfileDir -ChildPath 'Functions'
if (Test-Path -Path $FinUserFunctionsDir) {
    Get-ChildItem -Path $FinUserFunctionsDir -Filter '*.ps1' -File -ErrorAction SilentlyContinue | ForEach-Object {
        try {
            . $_.FullName
            Write-Verbose "Loaded saved function: $($_.BaseName)"
        } catch {
            Write-Warning "Failed to load saved function '$($_.Name)': $($_.Exception.Message)"
        }
    }
}

# Register shims if available
if (Get-Command 'Register-AllShims' -ErrorAction SilentlyContinue) {
    Register-AllShims
} else {
    Write-Warning "Register-AllShims function not found. Some commands may not work properly."
}

# Remove built-in AllScope aliases in BOTH current dot-sourced scope and Global scope
# for every shimmed command (e.g., ls, ps, man, curl, wget) so Alias > Function precedence
# cannot silently shadow Fin's shims.
if ($global:FinRegisteredShims) {
    foreach ($shimName in $global:FinRegisteredShims) {
        if (Test-Path -Path "Alias:\$shimName") {
            Remove-Item -Path "Alias:\$shimName" -Force -ErrorAction SilentlyContinue
        }
        if (Get-Alias -Name $shimName -Scope Global -ErrorAction SilentlyContinue) {
            try { Remove-Item -Path "Alias:\$shimName" -Force -ErrorAction SilentlyContinue } catch {}
        }
    }
}

# Ensure Fin's own aliases win in BOTH Global and current dot-sourced scope
$finAliases = @{
    'cd'      = 'Set-FinLocation'
    'history' = 'Invoke-HistoryUnified'
    'clear'   = 'clear-enhanced'
    'tree'    = 'Get-Tree'
    'date'    = 'Get-DateEnhanced'
    'uptime'  = 'Get-Uptime'
}
foreach ($aName in $finAliases.Keys) {
    $aTarget = $finAliases[$aName]
    if (Get-Command -Name $aTarget -ErrorAction SilentlyContinue) {
        Set-Alias -Name $aName -Value $aTarget -Option AllScope -Force
        Set-Alias -Name $aName -Value $aTarget -Scope Global -Option AllScope -Force
    }
}

# Show greeting on first run
if (-not $global:FinStartupShown) {
    if (Get-Command 'Show-Greeting' -ErrorAction SilentlyContinue) { 
        Show-Greeting 
    }
    $global:FinStartupShown = $true
}
