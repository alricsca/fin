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

    # If $Name and $PsFunctionName are identical:
    # A shim is only meaningful if forwarding between different implementations.
    # If $Name and $PsFunctionName are the same, wrapping it creates an infinite self-recursion loop.
    if ($Name -eq $PsFunctionName) {
        Write-Verbose "Skipping shim for '$Name': Name and PsFunctionName are identical ($PsFunctionName)."
        return $true
    }

    $shim = {
        param(
            [object[]]$RemainingArgs = @(),
            [object[]]$PipelineInput = @(),
            [switch]$HasPipeline
        )

        $psCmd = Get-Command -Name $PsFunctionName -CommandType Function,Cmdlet -ErrorAction SilentlyContinue
        $psExists = $null -ne $psCmd
        $nativeCmd = Get-Command -Name $Name -CommandType Application,ExternalScript -ErrorAction SilentlyContinue |
            Where-Object { $_.Source -notlike '*.ps1' } | Select-Object -First 1
        $nativeExists = $null -ne $nativeCmd

        $invokePs = {
            param($rawArgs, $pipeItems, [bool]$usePipe)
            # Parse args using target function parameter metadata so switches don't eat positional args
            $splat = @{}
            $positional = @()
            $paramMeta = @{}
            if ($psCmd -and $psCmd.Parameters) {
                foreach ($kv in $psCmd.Parameters.GetEnumerator()) {
                    $paramMeta[$kv.Key.ToLowerInvariant()] = $kv.Value
                    foreach ($al in $kv.Value.Aliases) {
                        $paramMeta[$al.ToLowerInvariant()] = $kv.Value
                    }
                }
            }

            if ($rawArgs) {
                for ($i = 0; $i -lt $rawArgs.Count; $i++) {
                    $tok = $rawArgs[$i]
                    if ($tok -is [string] -and $tok -match '^--?[A-Za-z][A-Za-z0-9_-]*$') {
                        $pName = $tok -replace '^--?', ''
                        $key = $pName.ToLowerInvariant()
                        $matched = $null
                        if ($paramMeta.ContainsKey($key)) {
                            $matched = $paramMeta[$key]
                        } else {
                            # Support unambiguous PowerShell prefix matching (e.g., -Lines vs -Line)
                            $prefixMatches = @($paramMeta.Keys | Where-Object { $_.StartsWith($key) } | ForEach-Object { $paramMeta[$_] } | Select-Object -Unique)
                            if ($prefixMatches.Count -eq 1) { $matched = $prefixMatches[0] }
                        }

                        if ($matched) {
                            if ($matched.SwitchParameter) {
                                $splat[$matched.Name] = $true
                                continue
                            } elseif ($i + 1 -lt $rawArgs.Count) {
                                $splat[$matched.Name] = $rawArgs[$i + 1]
                                $i++
                                continue
                            } else {
                                $splat[$matched.Name] = $true
                                continue
                            }
                        } else {
                            # Unknown flag: only consume a single following non-flag token if present
                            if ($i + 1 -lt $rawArgs.Count -and -not (($rawArgs[$i + 1] -is [string]) -and ($rawArgs[$i + 1] -match '^--?'))) {
                                $splat[$pName] = $rawArgs[$i + 1]
                                $i++
                                continue
                            } else {
                                $splat[$pName] = $true
                                continue
                            }
                        }
                    } else {
                        $positional += ,$tok
                    }
                }
            }

            # Map numeric positional args into common named parameters (e.g., 'ping host 1' -> Count)
            if ($positional.Count -gt 1 -and ($positional[1] -is [string] -or $positional[1] -is [int]) -and ($positional[1] -as [int] -ne $null)) {
                if ($psCmd) {
                    if ($psCmd.Parameters.ContainsKey('Count') -and -not $splat.ContainsKey('Count')) {
                        $splat['Count'] = [int]$positional[1]
                        if ($positional.Count -gt 2) {
                            $positional = @($positional[0]) + @($positional[2..($positional.Count - 1)])
                        } else {
                            $positional = @($positional[0])
                        }
                    } else {
                        $p = $psCmd.Parameters.Values | Where-Object { $_.Position -eq 1 -and $_.ParameterType.Name -match 'Int' } | Select-Object -First 1
                        if ($p -and -not $splat.ContainsKey($p.Name)) {
                            $splat[$p.Name] = [int]$positional[1]
                            if ($positional.Count -gt 2) {
                                $positional = @($positional[0]) + @($positional[2..($positional.Count - 1)])
                            } else {
                                $positional = @($positional[0])
                            }
                        }
                    }
                }
            }

            if ($usePipe) {
                if ($splat.Keys.Count -gt 0 -and $positional.Count -gt 0) {
                    $pipeItems | & $PsFunctionName @splat @positional
                } elseif ($splat.Keys.Count -gt 0) {
                    $pipeItems | & $PsFunctionName @splat
                } elseif ($positional.Count -gt 0) {
                    $pipeItems | & $PsFunctionName @positional
                } else {
                    $pipeItems | & $PsFunctionName
                }
            } else {
                if ($splat.Keys.Count -gt 0 -and $positional.Count -gt 0) {
                    & $PsFunctionName @splat @positional
                } elseif ($splat.Keys.Count -gt 0) {
                    & $PsFunctionName @splat
                } elseif ($positional.Count -gt 0) {
                    & $PsFunctionName @positional
                } else {
                    & $PsFunctionName
                }
            }
        }

        # Help flag handling (preserve -h for commands like ip -h / ls -h / df -h)
        $stringArgs = @($RemainingArgs | Where-Object { $_ -is [string] })
        if ($stringArgs.Count -gt 0 -and ($stringArgs -contains '-?' -or $stringArgs -contains '--help')) {
            if ($psExists -and ($PreferPS -or ($env:PreferPS -eq '1') -or -not $nativeExists)) {
                Get-Help -Name $PsFunctionName -Full
                return
            }
        }

        # Normalize flags for PS decision-making
        $normalizedArgs = $null
        if (Get-Command -Name ConvertTo-NormalizedArgs -ErrorAction SilentlyContinue) {
            $normalizedArgs = ConvertTo-NormalizedArgs -InputArgs $stringArgs
        } else {
            $normalizedArgs = [PSCustomObject]@{
                Flags       = @()
                Numbers     = @()
                PassThrough = $stringArgs
            }
        }

        # Detect if PS can handle based on declared supported flags
        $canPsHandle = $false
        if ($PsSupportedFlags -and $PsSupportedFlags.Count -gt 0 -and $normalizedArgs.Flags.Count -gt 0) {
            foreach ($s in $PsSupportedFlags) {
                if ($normalizedArgs.Flags -contains $s) { $canPsHandle = $true; break }
            }
        }

        # Session-level override
        $envPreferPS = ($env:PreferPS -eq '1')

        # Prefer PS (or when pipeline input is passed and PS implementation exists)
        if (($PreferPS -or $envPreferPS) -and $psExists) {
            & $invokePs $RemainingArgs $PipelineInput ([bool]$HasPipeline)
            return
        }

        # Use PS if flags indicate PS handling
        if ($canPsHandle -and $psExists) {
            & $invokePs $RemainingArgs $PipelineInput ([bool]$HasPipeline)
            return
        }

        # Try native first
        if ($nativeExists) {
            try {
                if ($HasPipeline) {
                    $PipelineInput | & $nativeCmd.Source @RemainingArgs
                } else {
                    & $nativeCmd.Source @RemainingArgs
                }
                return
            } catch {
                if ($psExists) {
                    Write-Warning "Native command failed, using PowerShell implementation: $($_.Exception.Message)"
                    & $invokePs $RemainingArgs $PipelineInput ([bool]$HasPipeline)
                    return
                }
                throw
            }
        }

        # Fallback to PS
        if ($psExists) {
            & $invokePs $RemainingArgs $PipelineInput ([bool]$HasPipeline)
            return
        }

        Write-Error "Neither native command '$Name' nor PowerShell function '$PsFunctionName' is available."
    }

    try {
        # Remove any conflicting alias so the function shim is not shadowed by Alias > Function precedence
        if (Test-Path "Alias:\${Name}") {
            Remove-Item "Alias:\${Name}" -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path "Function:\${Name}") {
            $existing = Get-Item "Function:\${Name}"
            if ($existing.ScriptBlock.ToString() -like "*& *shimClosure*") {
                if (-not $global:FinRegisteredShims) { $global:FinRegisteredShims = [System.Collections.Generic.List[string]]::new() }
                if ($Name -notin $global:FinRegisteredShims) { $global:FinRegisteredShims.Add($Name) }
                return $true
            }
            Remove-Item "Function:\${Name}" -Force -ErrorAction SilentlyContinue
        }
        $shimClosure = $shim.GetNewClosure()
        # Deliberately omit [CmdletBinding()] so PowerShell common parameters (-d/-Debug, -v/-Verbose,
        # -w/-WarningAction, -e/-ErrorAction, etc.) are NEVER intercepted before reaching the target command.
        $wrapperCode = @"
<#
.FORWARDHELPTARGETNAME $PsFunctionName
.FORWARDHELPCATEGORY Function
#>
`$pipeItems = @(`$input)
`$hasPipe = [bool]`$MyInvocation.ExpectingInput
& `$shimClosure -RemainingArgs `$args -PipelineInput `$pipeItems -HasPipeline:`$hasPipe
"@
        $shimWithHelp = [ScriptBlock]::Create($wrapperCode).GetNewClosure()
        Set-Item -Path "Function:\Global:${Name}" -Value $shimWithHelp -Force
        if (-not $global:FinRegisteredShims) { $global:FinRegisteredShims = [System.Collections.Generic.List[string]]::new() }
        if ($Name -notin $global:FinRegisteredShims) { $global:FinRegisteredShims.Add($Name) }
        Write-Verbose "Created shim for '${Name}' -> '${PsFunctionName}'"
        return $true
    } catch {
        Write-Warning "Failed to create shim for ${Name}: $($_.Exception.Message)"
        return $false
    }
}

<#
.SYNOPSIS
    Unified manual and documentation viewer for commands and topics.
.DESCRIPTION
    Provides Unix-style 'man' documentation. Queries PowerShell Get-Help,
    function comment-based documentation, or application '--help' output.
.PARAMETER RemainingArgs
    The command, topic, or keyword to look up (e.g. 'man fin', 'man lscpu').
.EXAMPLE
    man fin
.EXAMPLE
    man lscpu
.EXAMPLE
    man Get-Process
#>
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

<#
.SYNOPSIS
    Enhanced directory listing with color-coded file type formatting.
.DESCRIPTION
    Displays files and directories with custom color distinctions for containers,
    hidden items, extensions, and default files.
.PARAMETER Path
    Target folder path (defaults to current location).
.EXAMPLE
    ls
.EXAMPLE
    ls C:\Windows
#>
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
    New-InteropShim -Name 'netstat' -PsFunctionName 'Get-NetstatEnhanced' -PreferPS | Out-Null
    New-InteropShim -Name 'ip' -PsFunctionName 'Get-IpEnhanced' -PreferPS | Out-Null
    New-InteropShim -Name 'top' -PsFunctionName 'Get-TopEnhanced' -PreferPS | Out-Null
    New-InteropShim -Name 'ping' -PsFunctionName 'Test-PingEnhanced' -PreferPS | Out-Null
    New-InteropShim -Name 'ps' -PsFunctionName 'Get-ProcessEnhanced' -PreferPS | Out-Null
    New-InteropShim -Name 'df' -PsFunctionName 'Get-DiskFree' -PreferPS | Out-Null
    New-InteropShim -Name 'du' -PsFunctionName 'Get-DiskUsage' -PreferPS | Out-Null
    New-InteropShim -Name 'wc' -PsFunctionName 'Get-WordCount' -PreferPS | Out-Null
    New-InteropShim -Name 'head' -PsFunctionName 'Get-Head' -PreferPS | Out-Null
    New-InteropShim -Name 'tail' -PsFunctionName 'Get-Tail' -PreferPS | Out-Null
    New-InteropShim -Name 'weather' -PsFunctionName 'Get-Weather' -PreferPS | Out-Null
    # Ensure 'man' points to our Invoke-ManShim instead of the built-in alias
    if (Get-Alias man -ErrorAction SilentlyContinue) { Remove-Item Alias:man -Force -ErrorAction SilentlyContinue }
    New-InteropShim -Name 'man' -PsFunctionName 'Invoke-ManShim' -PreferPS | Out-Null

    # Additional Unix-like shims
    New-InteropShim -Name 'ls' -PsFunctionName 'Get-EnhancedChildItem' -PsSupportedFlags @('-l','-a','-h') -PreferPS | Out-Null
    New-InteropShim -Name 'time' -PsFunctionName 'Get-TimeCommand' -PreferPS | Out-Null
    New-InteropShim -Name 'curl' -PsFunctionName 'Get-CurlRequest' -PsSupportedFlags @('-Uri','-OutFile','-Silent') | Out-Null
    New-InteropShim -Name 'wget' -PsFunctionName 'Get-WgetRequest' -PsSupportedFlags @('-Uri','-OutFile','-Quiet') | Out-Null
    New-InteropShim -Name 'scp' -PsFunctionName 'Copy-ScpRemoting' | Out-Null
    New-InteropShim -Name 'awk' -PsFunctionName 'Select-Awk' -PreferPS | Out-Null
    New-InteropShim -Name 'sed' -PsFunctionName 'Select-Sed' -PreferPS | Out-Null
    New-InteropShim -Name 'tr' -PsFunctionName 'Convert-Tr' -PreferPS | Out-Null

    New-InteropShim -Name 'math' -PsFunctionName 'Get-Math' -PreferPS | Out-Null
    New-InteropShim -Name 'reload' -PsFunctionName 'Get-Reload' -PreferPS | Out-Null

    # History override (fin is handled directly by fin.ps1 dispatcher)
    Set-Alias -Name history -Value Invoke-HistoryUnified -Scope Global -Option AllScope -Force

    Write-Verbose "Shim registration complete"
}

Export-ModuleMember -Function Register-AllShims, New-InteropShim, Invoke-ManShim, Get-LSEnhanced
