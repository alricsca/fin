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
        $data = @{ History = $this.History; Index = $this.Index }
        $json = $data | ConvertTo-Json -Depth 3
        $json | Set-Content -Path $this.SavePath -Encoding UTF8
    }

    [void] Load() {
        if (Test-Path $this.SavePath) {
            try {
                $data = Get-Content $this.SavePath -Raw | ConvertFrom-Json
                $this.History = [System.Collections.Generic.List[string]]::new()
                if ($data.History) { $this.History.AddRange($data.History) }
                if ($null -ne $data.Index) {
                    $this.Index = $data.Index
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
        # The $FinProfileDir variable is set by the main fin.ps1 loader
        $historyPath = Join-Path $FinProfileDir 'fin_history.json'
        $global:FinHistory = [FinHistoryManager]::new($historyPath)
    }
    return $global:FinHistory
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
        $history.Index++
        Set-Location $history.History[$history.Index]
        $history.Save()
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
        $history.Index--
        Set-Location $history.History[$history.Index]
        $history.Save()
    } else {
        Write-Host "At beginning of directory history." -ForegroundColor DarkGray
    }
}

# Register the engine event to automatically track directory changes.
# This event fires just before the prompt is rendered.
if (-not (Get-EventSubscriber -SourceIdentifier 'PowerShell.OnPromptCommand' -ErrorAction SilentlyContinue)) {
    Register-EngineEvent -SourceIdentifier PowerShell.OnPromptCommand -Action {
        $history = Get-FinHistory
        $currentLocation = (Get-Location).ProviderPath
        # Only update if the location has actually changed from what we have stored.
        if ($history.History.Count -eq 0 -or $currentLocation -ne $history.History[$history.Index]) {
            $history.Update($currentLocation)
        }
    } | Out-Null
}

# Ensure 'cd' is a standard alias for Set-Location. The event hook above is what
# robustly captures the location change, so we don't need a custom cd function.
Set-Alias -Name cd -Value Set-Location -Option AllScope -Force
