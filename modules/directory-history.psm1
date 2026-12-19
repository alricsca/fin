<#
.SYNOPSIS
  Directory history management for Fin.
#>

class FinHistoryManager {
    [System.Collections.Generic.List[string]] $History
    [int] $Index
    [string] $SavePath

    FinHistoryManager([string]$path) {
        $this.History = [System.Collections.Generic.List[string]]::new()
        $this.Index   = -1
        $this.SavePath = $path
        $this.Load()
    }

    [void] Update([string]$currentLocation) {
        # Don't add the same location twice in a row
        if ($this.History.Count -gt 0 -and $currentLocation -eq $this.History[$this.Index]) { return }

        # If we were browsing back in history, truncate the "future" before adding the new path
        if ($this.Index -lt ($this.History.Count - 1)) {
            $this.History.RemoveRange(($this.Index + 1), ($this.History.Count - $this.Index - 1))
        }

        $this.History.Add($currentLocation)
        $this.Index = $this.History.Count - 1
        $this.Save()
    }

    [void] Save() {
        try {
            $data = @{ History = @($this.History); Index = $this.Index }
            $json = $data | ConvertTo-Json -Depth 3
            $json | Set-Content -Path $this.SavePath -Encoding UTF8 -ErrorAction Stop
        } catch {
            Write-Verbose "Could not save Fin directory history to '$($this.SavePath)': $($_.Exception.Message)"
        }
    }

    [void] Load() {
        if (Test-Path $this.SavePath) {
            try {
                $data = Get-Content $this.SavePath -Raw | ConvertFrom-Json
                $this.History = [System.Collections.Generic.List[string]]::new()
                if ($null -ne $data.History) {
                    foreach ($entry in @($data.History)) {
                        if (-not [string]::IsNullOrWhiteSpace($entry)) {
                            $this.History.Add([string]$entry)
                        }
                    }
                }
                if ($null -ne $data.Index -and $this.History.Count -gt 0) {
                    $idx = [int]$data.Index
                    if ($idx -lt 0) { $idx = 0 }
                    if ($idx -ge $this.History.Count) { $idx = $this.History.Count - 1 }
                    $this.Index = $idx
                } elseif ($this.History.Count -gt 0) {
                    $this.Index = $this.History.Count - 1
                } else {
                    $this.Index = -1
                }
            } catch {
                # If the file is corrupt, start fresh
                $this.History = [System.Collections.Generic.List[string]]::new()
                $this.Index = -1
            }
        }
    }
}

function Get-FinHistory {
    if (-not $global:FinHistory) {
        $baseDir = if ($env:USERPROFILE) { $env:USERPROFILE } elseif ($HOME) { $HOME } else { (Get-Location).ProviderPath }
        $historyPath = Join-Path -Path $baseDir -ChildPath 'fin_history.json'
        $global:FinHistory = [FinHistoryManager]::new($historyPath)
    }
    return $global:FinHistory
}

<#
.SYNOPSIS
    Changes directory with Fin history tracking, multi-dot parent traversal, and 'cd -'.
.DESCRIPTION
    Wraps Set-Location to automatically track visited directories in Fin's persistent
    directory history across both Windows PowerShell 5.1 and PowerShell 7+.
    Supports 'cd -' (previous directory) and 'cd ...' / 'cd ....' (multi-level up).
.EXAMPLE
    cd C:\Windows
.EXAMPLE
    cd ...
.EXAMPLE
    cd -
#>
function Set-FinLocation {
    [CmdletBinding(DefaultParameterSetName = 'Path')]
    param(
        [Parameter(ParameterSetName = 'Path', Position = 0, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [string]$Path,

        [Parameter(ParameterSetName = 'LiteralPath', Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('PSPath')]
        [string]$LiteralPath,

        [switch]$PassThru,

        [string]$StackName
    )

    $history = Get-FinHistory
    $beforePath = (Get-Location).ProviderPath
    if ($history.History.Count -eq 0) {
        $history.Update($beforePath)
    }

    # Handle 'cd -' consistently across PS 5.1 and PS 7+
    if ($PSCmdlet.ParameterSetName -eq 'Path' -and $Path -eq '-') {
        $target = $null
        if ($global:FinPreviousDirectory -and (Test-Path -Path $global:FinPreviousDirectory)) {
            $target = $global:FinPreviousDirectory
        } elseif ($history.Index -gt 0 -and (Test-Path -Path $history.History[$history.Index - 1])) {
            $target = $history.History[$history.Index - 1]
        }

        if ($target) {
            $global:FinPreviousDirectory = $beforePath
            $res = Microsoft.PowerShell.Management\Set-Location -Path $target -PassThru:$PassThru
            $history.Update((Get-Location).ProviderPath)
            if ($PassThru) { return $res }
        } else {
            Write-Warning "No previous directory recorded."
        }
        return
    }

    # Expand multi-dot parent shortcuts: '...' -> '..\..', '....' -> '..\..\..', etc.
    if ($PSCmdlet.ParameterSetName -eq 'Path' -and $Path -match '^\.{3,}$') {
        $levels = $Path.Length - 1
        $Path = (@('..') * $levels) -join [System.IO.Path]::DirectorySeparatorChar
    }

    $setLocParams = @{}
    if ($PSCmdlet.ParameterSetName -eq 'LiteralPath') {
        $setLocParams['LiteralPath'] = $LiteralPath
    } elseif ($PSBoundParameters.ContainsKey('Path')) {
        $setLocParams['Path'] = $Path
    }
    if ($PassThru) { $setLocParams['PassThru'] = $true }
    if ($PSBoundParameters.ContainsKey('StackName')) { $setLocParams['StackName'] = $StackName }

    $res = Microsoft.PowerShell.Management\Set-Location @setLocParams
    $afterPath = (Get-Location).ProviderPath
    if ($afterPath -ne $beforePath) {
        $global:FinPreviousDirectory = $beforePath
        $history.Update($afterPath)
    }
    if ($PassThru) { return $res }
}

<#
.SYNOPSIS
    Navigates forward to the next directory in Fin history.
.DESCRIPTION
    Moves forward in the directory history stack (similar to the browser 'Forward' button).
    Equivalent to moving down the stack displayed by 'fin -d'.
.EXAMPLE
    n
    Navigates to the next visited directory in history.
.LINK
    p
.LINK
    fin
#>
function n {
    [CmdletBinding()]
    param()

    $history = Get-FinHistory
    if (($history.Index + 1) -lt $history.History.Count) {
        $target = $history.History[$history.Index + 1]
        if (Test-Path -Path $target) {
            $global:FinPreviousDirectory = (Get-Location).ProviderPath
            $history.Index++
            Microsoft.PowerShell.Management\Set-Location -Path $target
            $history.Save()
        } else {
            Write-Warning "Next directory in history no longer exists: $target"
        }
    } else {
        Write-Host "At end of directory history." -ForegroundColor DarkGray
    }
}

<#
.SYNOPSIS
    Navigates backward to the previous directory in Fin history.
.DESCRIPTION
    Moves backward in the directory history stack (similar to the browser 'Back' button).
    Equivalent to moving up the stack displayed by 'fin -d'.
.EXAMPLE
    p
    Navigates to the previously visited directory in history.
.LINK
    n
.LINK
    fin
#>
function p {
    [CmdletBinding()]
    param()

    $history = Get-FinHistory
    if ($history.Index -gt 0) {
        $target = $history.History[$history.Index - 1]
        if (Test-Path -Path $target) {
            $global:FinPreviousDirectory = (Get-Location).ProviderPath
            $history.Index--
            Microsoft.PowerShell.Management\Set-Location -Path $target
            $history.Save()
        } else {
            Write-Warning "Previous directory in history no longer exists: $target"
        }
    } else {
        Write-Host "At beginning of directory history." -ForegroundColor DarkGray
    }
}

# Seed initial working directory into history on module load
try {
    $initHistory = Get-FinHistory
    $initLocation = (Get-Location).ProviderPath
    if ($initHistory.History.Count -eq 0 -or $initLocation -ne $initHistory.History[$initHistory.Index]) {
        $initHistory.Update($initLocation)
    }
} catch {
    Write-Verbose "Could not initialize Fin directory history: $($_.Exception.Message)"
}

# Override 'cd' alias in both Global scope and module export (for non-global dot-sourced callers)
Set-Alias -Name cd -Value Set-FinLocation -Option AllScope -Force
Set-Alias -Name cd -Value Set-FinLocation -Scope Global -Option AllScope -Force

Export-ModuleMember -Function Get-FinHistory, Set-FinLocation, n, p -Alias cd
