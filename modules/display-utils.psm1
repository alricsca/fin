<#
.SYNOPSIS
  Enhanced display utilities like ls, tree, and date.
#>

function Get-EnhancedChildItem {
    param([string]$Path = ".", [switch]$l, [switch]$a, [switch]$h)
    $force = [bool]$a
    if ($l -or $h) {
        Get-ChildItem -Path $Path -Force:$force | Format-Table -AutoSize
    } else {
        Get-ChildItem -Path $Path -Force:$force | Format-Wide -AutoSize
    }
}
Set-Alias ls Get-EnhancedChildItem -Option AllScope -Force

function Get-Tree {
    [CmdletBinding()]
    param([string]$Path = ".", [int]$Depth = 3)
    Get-ChildItem -Path $Path -Recurse -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty FullName |
        ForEach-Object { $_.Replace($Path, "").TrimStart('\') }
}
Set-Alias tree Get-Tree -Option AllScope -Force

function Get-DateEnhanced {
    param([string]$Format = "")
    if ($Format) { Get-Date -Format $Format } else { Get-Date }
}
Set-Alias date Get-DateEnhanced -Option AllScope -Force

function clear-enhanced {
    if ($Host.Name -eq 'ConsoleHost') { [System.Console]::Clear() } else { Clear-Host }
}
Set-Alias clear clear-enhanced -Option AllScope -Force