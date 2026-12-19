<#
.SYNOPSIS
  Advanced command history management for Fin.
#>

function ConvertTo-NormalizedArgs {
    [CmdletBinding()]
    param([string[]]$InputArgs)

    $flags = @()
    $numbers = @()
    $passThrough = @()

    foreach ($arg in $InputArgs) {
        if ($arg -match '^-(\d+)$') { $numbers += [int]$arg }
        elseif ($arg -match '^\d+$') { $numbers += [int]$arg }
        elseif ($arg -match '^-(\w+)$') {
            $flag = $Matches[1]
            if ($flag -notmatch '^\d+$') { $flags += "-$flag" } else { $numbers += [int]$arg }
        }
        elseif ($arg -match '^--(\w+)$') { $flags += $arg }
        elseif ($arg -match '^/(\w+)$') { $flags += "-$($Matches[1])" }
        else { $passThrough += $arg }
    }

    $flags = $flags | Select-Object -Unique

    [PSCustomObject]@{
        Flags       = $flags
        Numbers     = $numbers
        PassThrough = $passThrough
    }
}

function Get-GlobalHistory {
    if (Get-Module -Name PSReadLine -ErrorAction SilentlyContinue) {
        try {
            return @([Microsoft.PowerShell.PSConsoleReadLine]::GetHistoryItems() |
                Select-Object -ExpandProperty CommandLine)
        } catch {
            return @(Get-History | Select-Object -ExpandProperty CommandLine)
        }
    } else {
        return @(Get-History | Select-Object -ExpandProperty CommandLine)
    }
}

function Get-SessionHistory {
    return @(Get-History | Select-Object -ExpandProperty CommandLine)
}

function Get-HistoryItemRelative {
    [CmdletBinding()]
    param([int]$RelativeIndex,[switch]$Full)

    if ($Full) {
        $history = @(Get-GlobalHistory)
    } else {
        $history = @(Get-SessionHistory)
        # Fall back to global persistent history if session history doesn't have enough entries
        if ($history.Count -eq 0 -or ($RelativeIndex -lt 0 -and ($history.Count + $RelativeIndex) -lt 0)) {
            $history = @(Get-GlobalHistory)
        }
    }
    $count = $history.Count
    if ($count -eq 0) { return "" }

    if ($RelativeIndex -eq 0) {
        $targetIndex = $count - 1
    } elseif ($RelativeIndex -lt 0) {
        $targetIndex = $count + $RelativeIndex
    } else {
        $targetIndex = $RelativeIndex - 1
    }

    if ($targetIndex -ge 0 -and $targetIndex -lt $count) {
        return $history[$targetIndex]
    } else {
        Write-Warning "History index out of range"
        return ""
    }
}

<#
.SYNOPSIS
    Unified command history inspector for Fin and PowerShell.
.DESCRIPTION
    Provides unified access to both session history and persistent cross-session history.
    Overwrites the default 'history' alias with enhanced options.
.PARAMETER f
    Full history mode. Lists all commands from the persistent global history file.
    Equivalent to --full.
.PARAMETER RemainingArgs
    Optional relative command index (e.g. -5 to retrieve 5th-to-last command).
.EXAMPLE
    history
    Displays commands executed in the current session.
.EXAMPLE
    history -f
    Displays the complete global command history across all sessions.
.EXAMPLE
    history --full
    Equivalent to 'history -f'.
.EXAMPLE
    history -3
    Retrieves the 3rd-to-last executed command.
.LINK
    fin
#>
function Invoke-HistoryUnified {
    [CmdletBinding()]
    param(
        [switch]$f,
        [Parameter(ValueFromRemainingArguments = $true)]
        [string[]]$RemainingArgs
    )

    $allArgs = @()
    if ($f) { $allArgs += '-f' }
    if ($RemainingArgs) { $allArgs += $RemainingArgs }

    $normalized = ConvertTo-NormalizedArgs $allArgs
    $isFull = $f -or ($normalized.Flags -contains '-f') -or ($normalized.Flags -contains '--full')

    # Single numeric argument (optionally combined with -f / --full)
    if ($normalized.Numbers.Count -eq 1 -and $normalized.PassThrough.Count -eq 0) {
        $n = $normalized.Numbers[0]
        $cmd = Get-HistoryItemRelative -RelativeIndex $n -Full:$isFull
        if ($cmd) { Write-Output $cmd }
        return
    }

    # Full history mode (-f or --full)
    if ($isFull) {
        $history = @(Get-GlobalHistory)
        for ($i = 0; $i -lt $history.Count; $i++) {
            Write-Output ("{0,4} {1}" -f ($i + 1), $history[$i])
        }
        return
    }

    # Default: native Get-History
    Get-History
}

# Override built-in history alias cleanly in Global scope
Set-Alias -Name history -Value Invoke-HistoryUnified -Scope Global -Option AllScope -Force

