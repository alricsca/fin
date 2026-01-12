<#
.SYNOPSIS
  Shim system for managing native vs. PowerShell command implementations.
#>

# New-InteropShim: interoperable function that augments or forwards.
function New-InteropShim {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$PsFunctionName,
        [string[]]$PsSupportedFlags = @(),
        [switch]$PreferPS
    )

    $shim = {
        param(
            [Parameter(ValueFromRemainingArguments=$true)]
            [string[]]$RemainingArgs
        )

        # Normalize flags for PS decision-making
        $normalizedArgs = $null
        if (Get-Command -Name ConvertTo-NormalizedArgs -ErrorAction SilentlyContinue) {
            $normalizedArgs = ConvertTo-NormalizedArgs -InputArgs $RemainingArgs
        } else {
            $normalizedArgs = [PSCustomObject]@{
                Flags       = @()
                Numbers     = @()
                PassThrough = $RemainingArgs
            }
        }

        $psExists = $null -ne (Get-Command -Name $PsFunctionName -CommandType Function,Cmdlet -ErrorAction SilentlyContinue)
        $nativeCmd = Get-Command -Name $Name -CommandType Application,ExternalScript -ErrorAction SilentlyContinue |
            Where-Object { $_.Source -notlike '*.ps1' } | Select-Object -First 1
        $nativeExists = $null -ne $nativeCmd

        # Detect if PS can handle based on declared supported flags
        $canPsHandle = $false
        if ($PsSupportedFlags -and $PsSupportedFlags.Count -gt 0 -and $normalizedArgs.Flags.Count -gt 0) {
            foreach ($s in $PsSupportedFlags) {
                if ($normalizedArgs.Flags -contains $s) { $canPsHandle = $true; break }
            }
        }

        # Session-level override
        $envPreferPS = ($env:PreferPS -eq '1')

        # Prefer PS
        if (($PreferPS -or $envPreferPS) -and $psExists) {
            # Parse args to support named parameters and positional arguments
            $splat = @{}
            $positional = @()
            if ($RemainingArgs) {
                for ($i = 0; $i -lt $RemainingArgs.Count; $i++) {
                    $tok = $RemainingArgs[$i]
                    if ($tok -is [string] -and $tok -match '^--?') {
                        $name = $tok -replace '^--?',''
                        if ($i + 1 -lt $RemainingArgs.Count -and -not ($RemainingArgs[$i+1] -match '^--?')) {
                            $j = $i + 1
                            $vals = @()
                            while ($j -lt $RemainingArgs.Count -and -not ($RemainingArgs[$j] -match '^--?')) { $vals += $RemainingArgs[$j]; $j++ }
                            $splat[$name] = ($vals -join ' ')
                            $i = $j - 1
                            continue
                        } else { $splat[$name] = $true; continue }
                    } else { $positional += $tok }
                }
            }

            # Map numeric positional args into common named parameters (e.g., 'ping host 1' -> Count)
            if ($positional.Count -gt 1 -and ($positional[1] -as [int] -ne $null)) {
                $fn = Get-Command -Name $PsFunctionName -CommandType Function -ErrorAction SilentlyContinue
                if ($fn) {
                    if ($fn.Parameters.ContainsKey('Count')) { $splat['Count'] = [int]$positional[1]; $positional = ,$positional[0] + ($positional[2..($positional.Count-1)] -as [string[]]) }
                    else {
                        $p = $fn.Parameters.Values | Where-Object { $_.Position -eq 1 -and $_.ParameterType.Name -match 'Int' } | Select-Object -First 1
                        if ($p) { $splat[$p.Name] = [int]$positional[1]; $positional = ,$positional[0] + ($positional[2..($positional.Count-1)] -as [string[]]) }
                    }
                }
            }

            if ($splat.Keys.Count -gt 0) { if ($positional.Count -gt 0) { & $PsFunctionName @splat @positional } else { & $PsFunctionName @splat } }
            else { if ($positional.Count -gt 0) { & $PsFunctionName @positional } else { & $PsFunctionName } }
            return
        }

        # Use PS if flags indicate PS handling
        if ($canPsHandle -and $psExists) {
            # Parse args to support named parameters and positional arguments
            $splat = @{}
            $positional = @()
            if ($RemainingArgs) {
                for ($i = 0; $i -lt $RemainingArgs.Count; $i++) {
                    $tok = $RemainingArgs[$i]
                    if ($tok -is [string] -and $tok -match '^--?') {
                        $name = $tok -replace '^--?',''
                        if ($i + 1 -lt $RemainingArgs.Count -and -not ($RemainingArgs[$i+1] -match '^--?')) {
                            $j = $i + 1
                            $vals = @()
                            while ($j -lt $RemainingArgs.Count -and -not ($RemainingArgs[$j] -match '^--?')) { $vals += $RemainingArgs[$j]; $j++ }
                            $splat[$name] = ($vals -join ' ')
                            $i = $j - 1
                            continue
                        } else { $splat[$name] = $true; continue }
                    } else { $positional += $tok }
                }
            }

            # Map numeric positional args into common named parameters (e.g., 'ping host 1' -> Count)
            if ($positional.Count -gt 1 -and ($positional[1] -as [int] -ne $null)) {
                $fn = Get-Command -Name $PsFunctionName -CommandType Function -ErrorAction SilentlyContinue
                if ($fn) {
                    if ($fn.Parameters.ContainsKey('Count')) { $splat['Count'] = [int]$positional[1]; $positional = ,$positional[0] + ($positional[2..($positional.Count-1)] -as [string[]]) }
                    else {
                        $p = $fn.Parameters.Values | Where-Object { $_.Position -eq 1 -and $_.ParameterType.Name -match 'Int' } | Select-Object -First 1
                        if ($p) { $splat[$p.Name] = [int]$positional[1]; $positional = ,$positional[0] + ($positional[2..($positional.Count-1)] -as [string[]]) }
                    }
                }
            }

            if ($splat.Keys.Count -gt 0) { if ($positional.Count -gt 0) { & $PsFunctionName @splat @positional } else { & $PsFunctionName @splat } }
            else { if ($positional.Count -gt 0) { & $PsFunctionName @positional } else { & $PsFunctionName } }
            return
        }

        # Try native first
        if ($nativeExists) {
            try {
                & $nativeCmd.Source @RemainingArgs
                return
            } catch {
                if ($psExists) {
                    Write-Warning "Native command failed, using PowerShell implementation: $($_.Exception.Message)"
                    # Parse args to support named parameters and positional arguments
                    $splat = @{}
                    $positional = @()
                    if ($RemainingArgs) {
                        for ($i = 0; $i -lt $RemainingArgs.Count; $i++) {
                            $tok = $RemainingArgs[$i]
                            if ($tok -is [string] -and $tok -match '^--?') {
                                $name = $tok -replace '^--?',''
                                if ($i + 1 -lt $RemainingArgs.Count -and -not ($RemainingArgs[$i+1] -match '^--?')) {
                                    $j = $i + 1
                                    $vals = @()
                                    while ($j -lt $RemainingArgs.Count -and -not ($RemainingArgs[$j] -match '^--?')) { $vals += $RemainingArgs[$j]; $j++ }
                                    $splat[$name] = ($vals -join ' ')
                                    $i = $j - 1
                                    continue
                                } else { $splat[$name] = $true; continue }
                            } else { $positional += $tok }
                        }
                    }

                    # Map numeric positional args into common named parameters (e.g., 'ping host 1' -> Count)
                    if ($positional.Count -gt 1 -and ($positional[1] -as [int] -ne $null)) {
                        $fn = Get-Command -Name $PsFunctionName -CommandType Function -ErrorAction SilentlyContinue
                        if ($fn) {
                            if ($fn.Parameters.ContainsKey('Count')) { $splat['Count'] = [int]$positional[1]; $positional = ,$positional[0] + ($positional[2..($positional.Count-1)] -as [string[]]) }
                            else {
                                $p = $fn.Parameters.Values | Where-Object { $_.Position -eq 1 -and $_.ParameterType.Name -match 'Int' } | Select-Object -First 1
                                if ($p) { $splat[$p.Name] = [int]$positional[1]; $positional = ,$positional[0] + ($positional[2..($positional.Count-1)] -as [string[]]) }
                            }
                        }
                    }

                    if ($splat.Keys.Count -gt 0) { if ($positional.Count -gt 0) { & $PsFunctionName @splat @positional } else { & $PsFunctionName @splat } }
                    else { if ($positional.Count -gt 0) { & $PsFunctionName @positional } else { & $PsFunctionName } }
                    return
                }
                throw
            }
        }

        # Fallback to PS
        if ($psExists) {
            # Parse args to support named parameters and positional arguments
            $splat = @{}
            $positional = @()
            if ($RemainingArgs) {
                for ($i = 0; $i -lt $RemainingArgs.Count; $i++) {
                    $tok = $RemainingArgs[$i]
                    if ($tok -is [string] -and $tok -match '^--?') {
                        $name = $tok -replace '^--?',''
                        if ($i + 1 -lt $RemainingArgs.Count -and -not ($RemainingArgs[$i+1] -match '^--?')) {
                            $j = $i + 1
                            $vals = @()
                            while ($j -lt $RemainingArgs.Count -and -not ($RemainingArgs[$j] -match '^--?')) { $vals += $RemainingArgs[$j]; $j++ }
                            $splat[$name] = ($vals -join ' ')
                            $i = $j - 1
                            continue
                        } else { $splat[$name] = $true; continue }
                    } else { $positional += $tok }
                }
            }

            # Map numeric positional args into common named parameters (e.g., 'ping host 1' -> Count)
            if ($positional.Count -gt 1 -and ($positional[1] -as [int] -ne $null)) {
                $fn = Get-Command -Name $PsFunctionName -CommandType Function -ErrorAction SilentlyContinue
                if ($fn) {
                    if ($fn.Parameters.ContainsKey('Count')) { $splat['Count'] = [int]$positional[1]; $positional = ,$positional[0] + ($positional[2..($positional.Count-1)] -as [string[]]) }
                    else {
                        $p = $fn.Parameters.Values | Where-Object { $_.Position -eq 1 -and $_.ParameterType.Name -match 'Int' } | Select-Object -First 1
                        if ($p) { $splat[$p.Name] = [int]$positional[1]; $positional = ,$positional[0] + ($positional[2..($positional.Count-1)] -as [string[]]) }
                    }
                }
            }

            if ($splat.Keys.Count -gt 0) { if ($positional.Count -gt 0) { & $PsFunctionName @splat @positional } else { & $PsFunctionName @splat } }
            else { if ($positional.Count -gt 0) { & $PsFunctionName @positional } else { & $PsFunctionName } }
            return
        }

        Write-Error "Neither native command '$Name' nor PowerShell function '$PsFunctionName' is available."
    }

    try {
        if (Test-Path "Function:\${Name}") {
            $existing = Get-Item "Function:\${Name}"
            if ($existing.ScriptBlock.ToString() -like "*& $PsFunctionName*") { return $true }
            Remove-Item "Function:\${Name}" -Force -ErrorAction SilentlyContinue
        }
        Set-Item -Path "Function:\Global:${Name}" -Value $shim.GetNewClosure() -Force
        Write-Verbose "Created shim for '${Name}' -> '${PsFunctionName}'"
        return $true
    } catch {
        Write-Warning "Failed to create shim for ${Name}: $($_.Exception.Message)"
        return $false
    }
}

function Invoke-ManShim {
    [CmdletBinding()]
    param(
        [Parameter(ValueFromRemainingArguments=$true)]
        [string[]]$RemainingArgs
    )

    # Disable pager/out-host paging in non-interactive contexts to avoid handle errors
    $oldPaging = $PSDefaultParameterValues['Out-Host:Paging']
    $PSDefaultParameterValues['Out-Host:Paging'] = $false

    try {
        if (-not $RemainingArgs -or $RemainingArgs.Count -eq 0) {
            Write-Output "Usage: man <topic>"
            return
        }

        $topic = $RemainingArgs -join ' '

        # 1) Try Get-Help (use ErrorAction Stop so host doesn't print errors)
        $h = $null
        try {
            $res = Get-Help -Name $topic -Full -ErrorAction Stop
            $h = $res | Out-String
        } catch {
            $h = $null
        }
        if ($h -and $h.Trim()) { Write-Output $h; return }

        # 2) Try to find a command and extract help from it
        $cmd = Get-Command -Name $topic -ErrorAction SilentlyContinue
        if ($cmd) {
            # Function / Cmdlet: try comment-based help from source
            if ($cmd.CommandType -in @('Function','Cmdlet')) {
                if ($cmd.CommandType -eq 'Function') {
                    $def = $cmd.ScriptBlock.ToString()
                    if ($def -match '<#([\s\S]*?)#>') { Write-Output $Matches[1].Trim(); return }
                }
                # As a fallback for cmdlets, try Get-Help by module-qualified name
                try { $h2 = Get-Help -Name $cmd.Name -Full -ErrorAction SilentlyContinue | Out-String } catch { $h2 = $null }
                if ($h2 -and $h2.Trim()) { Write-Output $h2; return }
            }

            # Application / external script: try common help flags
            if ($cmd.CommandType -in @('Application','ExternalScript')) {
                $exe = $cmd.Source
                $helpFlags = @('--help','-h','/?','-help')
                foreach ($f in $helpFlags) {
                    try {
                        $out = & $exe $f 2>&1 | Out-String
                        if ($out -and $out.Trim()) { Write-Output $out; return }
                    } catch { }
                }
            }
        }

        # 3) If all else fails, provide a friendly message
        Write-Output "Help not available for '$topic'. Try 'Get-Help $topic' or 'Update-Help' if appropriate."
    } finally {
        if ($null -ne $oldPaging) { $PSDefaultParameterValues['Out-Host:Paging'] = $oldPaging } else { $PSDefaultParameterValues.Remove('Out-Host:Paging') }
    }
}

function Get-LSEnhanced {
    [CmdletBinding()]
    param (
        [string]$Path = (Get-Location)
    )

    $items = Get-ChildItem -Path $Path
    foreach ($item in $items) {
        $color = "Gray" # Default color for files with no extension
        if ($item.PSIsContainer) {
            if ($item.Attributes -band [System.IO.FileAttributes]::Hidden) {
                $color = "DarkCyan"
            } else {
                $color = "Cyan"
            }
        } elseif ($item.Attributes -band [System.IO.FileAttributes]::Hidden) {
            $color = "DarkGray"
        } elseif ($item.Extension) {
            $color = "DarkYellow"
        }
        Write-Host $item.Name -ForegroundColor $color
    }
}

function Register-AllShims {
    Write-Verbose "Registering all interoperability shims..."

    # System info shims - UPDATED WITH NEW FLAGS
    # Prefer PowerShell implementations to avoid recursive/native-shim conflicts
    New-InteropShim -Name 'lscpu' -PsFunctionName 'Get-CpuInfo' -PsSupportedFlags @('-Format','-Raw','--format','--raw') -PreferPS | Out-Null
    New-InteropShim -Name 'lsmem' -PsFunctionName 'Get-MemoryInfo' -PsSupportedFlags @('-Format','-Raw','-Summary','--format','--raw','--summary') -PreferPS | Out-Null
    New-InteropShim -Name 'lsusb' -PsFunctionName 'Get-UsbInfo' -PsSupportedFlags @('-Format','-Raw','-Tree','--format','--raw','--tree') -PreferPS | Out-Null
    New-InteropShim -Name 'lspci' -PsFunctionName 'Get-PciInfo' -PsSupportedFlags @('-Format','-Raw','-Verbose','--format','--raw','--verbose') -PreferPS | Out-Null

    # Enhanced command shims
    New-InteropShim -Name 'dig' -PsFunctionName 'Get-Dig' | Out-Null
    New-InteropShim -Name 'netstat' -PsFunctionName 'Get-NetstatEnhanced' | Out-Null
    New-InteropShim -Name 'ip' -PsFunctionName 'Get-IpEnhanced' -PreferPS | Out-Null
    New-InteropShim -Name 'top' -PsFunctionName 'Get-TopEnhanced' -PreferPS | Out-Null
    New-InteropShim -Name 'ping' -PsFunctionName 'Test-PingEnhanced' -PreferPS | Out-Null
    New-InteropShim -Name 'ps' -PsFunctionName 'Get-ProcessEnhanced' | Out-Null
    New-InteropShim -Name 'df' -PsFunctionName 'Get-DiskFree' | Out-Null
    New-InteropShim -Name 'du' -PsFunctionName 'Get-DiskUsage' -PreferPS | Out-Null
    New-InteropShim -Name 'wc' -PsFunctionName 'Get-WordCount' | Out-Null
    New-InteropShim -Name 'head' -PsFunctionName 'Get-Head' -PreferPS | Out-Null
    New-InteropShim -Name 'tail' -PsFunctionName 'Get-Tail' -PreferPS | Out-Null
    New-InteropShim -Name 'weather' -PsFunctionName 'Get-Weather' -PreferPS | Out-Null
    # Ensure 'man' points to our Invoke-ManShim instead of the built-in alias
    if (Get-Alias man -ErrorAction SilentlyContinue) { Remove-Item Alias:man -Force -ErrorAction SilentlyContinue }
    New-InteropShim -Name 'man' -PsFunctionName 'Invoke-ManShim' -PreferPS | Out-Null
    Set-Alias man Invoke-ManShim -Option AllScope -Force | Out-Null

    # Additional Unix-like shims
    New-InteropShim -Name 'ls' -PsFunctionName 'Get-LSEnhanced' | Out-Null
    New-InteropShim -Name 'time' -PsFunctionName 'Get-TimeCommand' -PreferPS | Out-Null
    New-InteropShim -Name 'curl' -PsFunctionName 'Get-CurlRequest' | Out-Null
    New-InteropShim -Name 'wget' -PsFunctionName 'Get-WgetRequest' | Out-Null
    New-InteropShim -Name 'awk' -PsFunctionName 'Select-Awk' | Out-Null
    New-InteropShim -Name 'sed' -PsFunctionName 'Select-Sed' | Out-Null
    New-InteropShim -Name 'tr' -PsFunctionName 'Convert-Tr' | Out-Null

    # Missing commands shims
    New-InteropShim -Name 'pkill' -PsFunctionName 'pkill' | Out-Null
    New-InteropShim -Name 'md5sum' -PsFunctionName 'md5sum' | Out-Null
    New-InteropShim -Name 'sha1sum' -PsFunctionName 'sha1sum' | Out-Null
    New-InteropShim -Name 'sha256sum' -PsFunctionName 'sha256sum' | Out-Null
    New-InteropShim -Name 'base64' -PsFunctionName 'base64' | Out-Null
    New-InteropShim -Name 'alias' -PsFunctionName 'alias' | Out-Null
    New-InteropShim -Name 'unalias' -PsFunctionName 'unalias' | Out-Null
    New-InteropShim -Name 'export' -PsFunctionName 'export' | Out-Null
    New-InteropShim -Name 'unset' -PsFunctionName 'unset' | Out-Null
    New-InteropShim -Name 'source' -PsFunctionName 'source' | Out-Null
    New-InteropShim -Name 'funced' -PsFunctionName 'funced' | Out-Null
    New-InteropShim -Name 'funcsave' -PsFunctionName 'funcsave' | Out-Null
    New-InteropShim -Name 'seq' -PsFunctionName 'seq' | Out-Null
    New-InteropShim -Name 'yes' -PsFunctionName 'yes' | Out-Null
    New-InteropShim -Name 'xargs' -PsFunctionName 'xargs' | Out-Null
    New-InteropShim -Name 'calc' -PsFunctionName 'calc' | Out-Null
    New-InteropShim -Name 'clip' -PsFunctionName 'clip' | Out-Null
    New-InteropShim -Name 'math' -PsFunctionName 'Get-Math' -PreferPS | Out-Null
    New-InteropShim -Name 'reload' -PsFunctionName 'Get-Reload' -PreferPS | Out-Null
    New-InteropShim -Name 'tar' -PsFunctionName 'tar' | Out-Null

    # History and fin shims
    New-InteropShim -Name 'history' -PsFunctionName 'Invoke-HistoryUnified' -PsSupportedFlags @('-f','--full') | Out-Null
    New-InteropShim -Name 'fin' -PsFunctionName 'fin' -PsSupportedFlags @('-d') | Out-Null

    Write-Verbose "Shim registration complete"
}

Export-ModuleMember -Function Register-AllShims, New-InteropShim, Invoke-ManShim
