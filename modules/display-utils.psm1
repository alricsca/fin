<#
.SYNOPSIS
  Enhanced display utilities like ls, tree, and date.
#>

function Get-EnhancedChildItem {
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string]$Path = ".",
        [switch]$l,
        [switch]$a,
        [switch]$h
    )
    $force = [bool]$a
    if ($l -or $h) {
        Get-ChildItem -Path $Path -Force:$force | Format-Table -AutoSize
    } else {
        $items = Get-ChildItem -Path $Path -Force:$force
        foreach ($item in $items) {
            $color = "Gray"
            if ($item.PSIsContainer) {
                $color = if ($item.Attributes -band [System.IO.FileAttributes]::Hidden) { "DarkCyan" } else { "Cyan" }
            } elseif ($item.Attributes -band [System.IO.FileAttributes]::Hidden) {
                $color = "DarkGray"
            } elseif ($item.Extension) {
                $color = "DarkYellow"
            }
            Write-Host $item.Name -ForegroundColor $color
        }
    }
}
# 'ls' is registered as a function shim by shims.psm1 (pointing to Get-EnhancedChildItem).
# Do not bind a competing AllScope alias here.

function Get-Tree {
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string]$Path = ".",
        [int]$Depth = 3
    )
    $resolved = Resolve-Path -Path $Path -ErrorAction Stop
    $basePath = $resolved.ProviderPath.TrimEnd('\', '/')
    Get-ChildItem -Path $basePath -Recurse -Depth $Depth -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty FullName |
        ForEach-Object {
            if ($_.StartsWith($basePath, [System.StringComparison]::OrdinalIgnoreCase)) {
                $_.Substring($basePath.Length).TrimStart('\', '/')
            } else {
                $_
            }
        }
}
Set-Alias tree Get-Tree -Scope Global -Option AllScope -Force

function Get-DateEnhanced {
    param([string]$Format = "")
    if ($Format) { Get-Date -Format $Format } else { Get-Date }
}
Set-Alias date Get-DateEnhanced -Scope Global -Option AllScope -Force

function clear-enhanced {
    if ($Host.Name -eq 'ConsoleHost') { [System.Console]::Clear() } else { Clear-Host }
}
Set-Alias clear clear-enhanced -Scope Global -Option AllScope -Force