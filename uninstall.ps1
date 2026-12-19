<#
.SYNOPSIS
    Uninstalls the Fin PowerShell Environment.
.DESCRIPTION
    This script cleanly removes Fin by:
    1. Removing all Fin integration blocks and manual sourcing lines from all PowerShell
       profiles across Windows PowerShell 5.1 and PowerShell 7+ (Console, VS Code, and AllHosts).
    2. Stripping stale Authenticode signature blocks left behind by the installer.
    3. Optionally removing the self-signed code-signing certificate.
    4. Deleting the Fin installation directory safely without file-lock failures.
.PARAMETER InstallPath
    The directory where Fin is installed. Defaults to "$env:USERPROFILE\fin".
.PARAMETER Force
    Skips interactive prompts and executes uninstallation non-interactively.
.PARAMETER RemoveCert
    Removes the Fin self-signed code-signing certificate from user certificate stores.
#>
[CmdletBinding()]
param(
    [string]$InstallPath = (Join-Path $env:USERPROFILE "fin"),
    [switch]$Force,
    [switch]$RemoveCert
)

$ErrorActionPreference = 'Stop'
$certSubject = "CN=Fin PowerShell Scripts"

function Write-Log {
    param([string]$Level, [string]$Message)
    $color = switch ($Level) {
        'INFO'    { 'Cyan' }
        'WARN'    { 'Yellow' }
        'ERROR'   { 'Red' }
        'SUCCESS' { 'Green' }
        default   { 'White' }
    }
    Write-Host "[$Level] $Message" -ForegroundColor $color
}

Write-Log 'WARN' "=================================================================="
Write-Log 'WARN' "Uninstalling Fin PowerShell Environment..."
Write-Log 'WARN' "=================================================================="

# --- 1. DISCOVER AND CLEAN PROFILES ---
Write-Log 'INFO' "[1/3] Purging Fin integration from all PowerShell profiles..."

$docRoots = [System.Collections.Generic.List[string]]::new()
$myDocs = [Environment]::GetFolderPath('MyDocuments')
if ($myDocs -and (Test-Path $myDocs)) { $docRoots.Add($myDocs) }

$defaultDocs = Join-Path $env:USERPROFILE 'Documents'
if ((Test-Path $defaultDocs) -and ($defaultDocs -notin $docRoots)) { $docRoots.Add($defaultDocs) }

$profilePaths = [System.Collections.Generic.List[string]]::new()

# Host-specific profiles
if (-not [string]::IsNullOrEmpty($PROFILE)) {
    $profilePaths.Add($PROFILE)
}

foreach ($root in $docRoots) {
    foreach ($edition in @('WindowsPowerShell', 'PowerShell')) {
        $dir = Join-Path $root $edition
        $profilePaths.Add((Join-Path $dir 'Microsoft.PowerShell_profile.ps1'))
        $profilePaths.Add((Join-Path $dir 'Microsoft.VSCode_profile.ps1'))
        $profilePaths.Add((Join-Path $dir 'profile.ps1'))
    }
}

$uniqueProfiles = $profilePaths | Select-Object -Unique
$cleanedCount = 0

function Clean-FinFromProfile {
    param([string]$Content)
    if ([string]::IsNullOrEmpty($Content)) { return "" }

    # Delimiters to remove
    $delimiters = @(
        @{ Start = "# --- BEGIN FIN INTEGRATION ---"; End = "# --- END FIN INTEGRATION ---" },
        @{ Start = "### Fin PowerShell Environment - Start ###"; End = "### Fin PowerShell Environment - End ###" },
        @{ Start = "### Fin import start"; End = "### Fin import end" }
    )

    foreach ($d in $delimiters) {
        $regex = [regex]"(?s)\r?\n?\s*$([regex]::Escape($d.Start)).*?$([regex]::Escape($d.End))\s*"
        $Content = $regex.Replace($Content, "`r`n")
    }

    # Remove unmanaged bare dot-sourcing of fin.ps1
    $manualRegex = [regex]'(?m)^\s*\.\s+.*fin\.ps1[''"\s]?.*$(\r?\n)?'
    $Content = $manualRegex.Replace($Content, "")

    # Strip existing trailing Authenticode signature cleanly
    $sigRegex = [regex]"(?s)\r?\n# SIG # Begin signature block.*# SIG # End signature block\s*$"
    $Content = $sigRegex.Replace($Content, "")

    return $Content.Trim()
}

foreach ($path in $uniqueProfiles) {
    if (Test-Path $path) {
        $content = Get-Content -Path $path -Raw -ErrorAction SilentlyContinue
        if ($null -ne $content) {
            $cleaned = Clean-FinFromProfile -Content $content
            if ($cleaned -ne $content) {
                Set-Content -Path $path -Value $cleaned -Encoding Utf8
                Write-Log 'SUCCESS' "Purged Fin integration from: $path"
                $cleanedCount++
            }
        }
    }
}

if ($cleanedCount -eq 0) {
    Write-Log 'INFO' "No active Fin integration blocks found in known profiles."
}

# --- 2. OPTIONALLY REMOVE CODE-SIGNING CERTIFICATE ---
Write-Log 'INFO' "[2/3] Checking for Fin code-signing certificates..."

$cert = Get-ChildItem -Path Cert:\CurrentUser\My -CodeSigningCert | 
    Where-Object { $_.Subject -eq $certSubject } | 
    Sort-Object -Property NotAfter -Descending | 
    Select-Object -First 1

if ($cert) {
    Write-Log 'INFO' "Found certificate: $($cert.Subject) ($($cert.Thumbprint))"
    $shouldDelete = $RemoveCert

    if (-not $shouldDelete -and -not $Force) {
        $choice = Read-Host "Do you want to remove this certificate from your system? [y/N]"
        $shouldDelete = ($choice -eq 'y' -or $choice -eq 'Y')
    }

    if ($shouldDelete) {
        try {
            foreach ($storeName in @("My", "TrustedPeople")) {
                $store = New-Object System.Security.Cryptography.X509Certificates.X509Store($storeName, "CurrentUser")
                $store.Open("ReadWrite")
                $found = $store.Certificates.Find("FindByThumbprint", $cert.Thumbprint, $false)
                if ($found.Count -gt 0) {
                    $store.RemoveRange($found)
                    Write-Log 'SUCCESS' "Removed certificate from '$storeName' store."
                }
                $store.Close()
            }
        } catch {
            Write-Log 'WARN' "Could not remove certificate: $($_.Exception.Message)"
        }
    } else {
        Write-Log 'INFO' "Certificate removal skipped."
    }
} else {
    Write-Log 'INFO' "No Fin code-signing certificate found."
}

# --- 3. SAFELY REMOVE INSTALLATION DIRECTORY ---
Write-Log 'INFO' "[3/3] Removing installation directory..."

if (Test-Path $InstallPath) {
    $scriptDir = $PSScriptRoot
    $runningFromInstall = ($scriptDir -and ($scriptDir.TrimEnd('\') -eq $InstallPath.TrimEnd('\')))

    if ($runningFromInstall) {
        # Delete everything other than the executing script first
        Get-ChildItem -Path $InstallPath -Exclude 'uninstall.ps1', 'uninstall.bat' | ForEach-Object {
            try {
                Remove-Item -Path $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
            } catch {}
        }
        # Schedule deferred directory cleanup via a safe EncodedCommand PowerShell process (no cmd.exe quoting injection)
        $escapedPath = $InstallPath -replace "'", "''"
        $cleanupScript = "Start-Sleep -Seconds 1; if (Test-Path -LiteralPath '$escapedPath') { Remove-Item -LiteralPath '$escapedPath' -Recurse -Force -ErrorAction SilentlyContinue }"
        $encodedCleanup = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($cleanupScript))
        $shellExe = if ($PSVersionTable.PSVersion.Major -ge 7) { 'pwsh' } else { 'powershell.exe' }
        Start-Process -FilePath $shellExe -ArgumentList '-NoProfile', '-WindowStyle', 'Hidden', '-EncodedCommand', $encodedCleanup -WindowStyle Hidden
        Write-Log 'SUCCESS' "Scheduled deferred cleanup of $InstallPath on process exit."
    } else {
        try {
            Remove-Item -Path $InstallPath -Recurse -Force
            Write-Log 'SUCCESS' "Removed installation directory: $InstallPath"
        } catch {
            Write-Log 'WARN' "Could not remove '$InstallPath': $($_.Exception.Message)"
        }
    }
} else {
    Write-Log 'INFO' "Installation directory does not exist: $InstallPath"
}

Write-Log 'SUCCESS' "=================================================================="
Write-Log 'SUCCESS' "Fin uninstallation complete!"
Write-Log 'INFO' "Please restart your PowerShell session for all changes to take effect."
Write-Log 'SUCCESS' "=================================================================="
