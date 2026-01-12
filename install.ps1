<#
.SYNOPSIS
    Installs/Configures the Fin PowerShell Environment.
.DESCRIPTION
    This is a comprehensive installer that:
    1. Checks and configures PowerShell execution policy.
    2. Installs dependencies: oh-my-posh, fastfetch, and PSReadLine.
    3. Copies the Fin scripts to a stable local directory (%USERPROFILE%\fin).
    4. Creates a self-signed certificate to sign all scripts for security and trusts it.
    5. Generates the oh-my-posh init script.
    6. Injects a loader into the user's PowerShell profile.
    7. Signs all scripts, including the profile.
    8. Creates an uninstaller.
.PARAMETER InstallPath
    The directory to install Fin into. Defaults to "$env:USERPROFILE\fin".
.PARAMETER SkipExecutionPolicy
    Skips the check and configuration of the execution policy.
#>
[CmdletBinding()]
param(
    [string]$InstallPath = (Join-Path $env:USERPROFILE "fin"),
    [switch]$SkipExecutionPolicy
)

$ErrorActionPreference = 'Stop'
$SourcePath = $PSScriptRoot

#==============================================================================
# Helper Functions
#==============================================================================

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

function Test-IsAdmin {
    try {
        $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function FinEnsureExecutionPolicy {
    param([bool]$IsAdmin, [switch]$Skip)
    if ($Skip) {
        Write-Log 'INFO' 'Execution policy check skipped by user.'
        return
    }
    try {
        $currentPolicy = Get-ExecutionPolicy -Scope CurrentUser
        Write-Log 'INFO' "Current user execution policy: $currentPolicy"
        if ($currentPolicy -in @('Restricted', 'AllSigned')) {
            if ($IsAdmin) {
                Write-Log 'INFO' 'Setting execution policy to RemoteSigned for current user...'
                Set-ExecutionPolicy RemoteSigned -Scope CurrentUser -Force
                Write-Log 'SUCCESS' 'Execution policy set to RemoteSigned for current user.'
            } else {
                 Write-Log 'WARN' "Execution policy is '$currentPolicy'. Run this installer as an Administrator to allow it to be set to 'RemoteSigned' automatically. Otherwise, script execution may fail."
            }
        } else {
            Write-Log 'INFO' "Execution policy is '$currentPolicy', which is sufficient."
        }
    } catch {
        Write-Log 'WARN' "Could not check or set execution policy: $($_.Exception.Message)"
    }
}

function Install-ModuleSafe {
    param([string]$Name)
    try {
        if (-not (Get-Module -ListAvailable -Name $Name)) {
            Write-Log 'INFO' "Installing PowerShell module: $Name..."
            if (-not (Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue)) {
                Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force | Out-Null
            }
            $repo = Get-PSRepository -Name PSGallery -ErrorAction SilentlyContinue
            if ($repo -and $repo.InstallationPolicy -ne 'Trusted') {
                Set-PSRepository -Name PSGallery -InstallationPolicy Trusted -ErrorAction SilentlyContinue
            }
            Install-Module -Name $Name -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
            Write-Log 'SUCCESS' "$Name installed successfully."
        } else {
            Write-Log 'INFO' "Module '$Name' is already installed."
        }
    } catch {
        Write-Log 'WARN' "Failed to install module '$Name': $($_.Exception.Message)"
    }
}

function Install-WingetPackage {
    param([string]$Id, [string]$Command)
    if (-not (Get-Command $Command -ErrorAction SilentlyContinue)) {
        Write-Log 'INFO' "Attempting to install '$Command' via winget (package: $Id)..."
        try {
            & winget install $Id -e --source winget --accept-package-agreements --accept-source-agreements
            # Re-check for the command
            if (Get-Command $Command -ErrorAction SilentlyContinue) {
                Write-Log 'SUCCESS' "'$Command' installed successfully via winget."
            } else {
                Write-Log 'ERROR' "Winget installation of '$Command' completed, but the command is still not found in PATH. A shell restart might be required."
            }
        } catch {
            Write-Log 'ERROR' "Failed to install '$Command' via winget: $($_.Exception.Message)"
        }
    } else {
        Write-Log 'INFO' "'$Command' command is already available."
    }
}

#==============================================================================
# Installation Steps
#==============================================================================

Write-Log 'INFO' "Starting Fin installation..."
$IsAdmin = Test-IsAdmin
Write-Log 'INFO' "Running as Administrator: $IsAdmin"

# --- 1. PRE-FLIGHT CHECKS & DEPENDENCIES ---
FinEnsureExecutionPolicy -IsAdmin $IsAdmin -Skip:$SkipExecutionPolicy

Install-ModuleSafe -Name 'PSReadLine'
Install-WingetPackage -Id 'JanDeDobbeleer.OhMyPosh' -Command 'oh-my-posh'
Install-WingetPackage -Id 'fastfetch.fastfetch' -Command 'fastfetch'

# --- 2. SETUP and FILE COPY ---
Write-Log 'INFO' "Source: $SourcePath"
Write-Log 'INFO' "Destination: $InstallPath"

if (-not (Test-Path -Path $InstallPath)) {
    Write-Log 'INFO' "Creating installation directory..."
    New-Item -Path $InstallPath -ItemType Directory -Force | Out-Null
}

Write-Log 'INFO' "Copying essential Fin files to $InstallPath..."
$itemsToCopy = @(
    "fin.ps1",
    "fin.md",
    "Posh-Init.ps1",
    "modules",
    "scripts"
)

foreach ($item in $itemsToCopy) {
    $sourceItemPath = Join-Path $SourcePath $item
    if (Test-Path $sourceItemPath) {
        Copy-Item -Path $sourceItemPath -Destination $InstallPath -Recurse -Force
    } else {
        Write-Log 'WARN' "Source item '$item' not found and will not be copied."
    }
}

# --- 3. CERTIFICATE MANAGEMENT ---
Write-Log 'INFO' "Ensuring code-signing certificate is present..."
$certSubject = "CN=Fin PowerShell Scripts"
$cert = Get-ChildItem -Path Cert:\CurrentUser\My -CodeSigningCert | Where-Object { $_.Subject -eq $certSubject -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date) } | Sort-Object -Property NotAfter -Descending | Select-Object -First 1

if (-not $cert) {
    Write-Log 'INFO' "No valid certificate found. Creating a new self-signed certificate."
    try {
        $cert = New-SelfSignedCertificate -Subject $certSubject -Type CodeSigningCert -CertStoreLocation "Cert:\CurrentUser\My" -KeyUsage DigitalSignature -KeyAlgorithm RSA -KeyLength 2048 -NotAfter (Get-Date).AddYears(5)
        Write-Log 'SUCCESS' "Certificate created. Thumbprint: $($cert.Thumbprint)"
    } catch {
        Write-Log 'ERROR' "Failed to create self-signed certificate."
        throw
    }
} else {
    Write-Log 'INFO' "Found valid certificate. Thumbprint: $($cert.Thumbprint)"
}

if ($IsAdmin) {
    Write-Log 'INFO' "Running as admin, attempting to trust the certificate..."
    try {
        $store = New-Object System.Security.Cryptography.X509Certificates.X509Store("TrustedPeople", "CurrentUser")
        $store.Open("ReadWrite")
        if (-not ($store.Certificates.Contains($cert))) {
            $store.Add($cert)
            Write-Log 'SUCCESS' "Certificate added to Trusted People store for the current user."
        } else {
            Write-Log 'INFO' "Certificate is already in the Trusted People store."
        }
        $store.Close()
    } catch {
        Write-Log 'WARN' "Failed to add certificate to Trusted People store: $($_.Exception.Message)"
    }
} else {
    Write-Log 'WARN' "Not running as administrator. The self-signed certificate may not be trusted. If you have issues, re-run this installer as an admin."
}


# --- 5. PROFILE INJECTION ---
Write-Log 'INFO' "Updating PowerShell profile to load Fin..."
# We use $PROFILE which is host-specific (e.g. for PowerShell Console vs. VSCode). Run this installer in the host you want to modify.
$profilePath = $PROFILE
Write-Log 'INFO' "Target profile path: $profilePath"

if ([string]::IsNullOrEmpty($profilePath)) {
    Write-Log 'ERROR' "Could not determine PowerShell profile path (`$PROFILE` is empty). Cannot proceed with profile update."
} else {
    $profileDir = Split-Path -Path $profilePath -Parent
    if (-not (Test-Path -Path $profileDir)) {
        Write-Log 'INFO' "Creating profile directory: $profileDir"
        New-Item -Path $profileDir -ItemType Directory -Force | Out-Null
    }
    if (-not (Test-Path $profilePath)) {
        Write-Log 'INFO' "Creating profile file: $profilePath"
        New-Item -Path $profilePath -ItemType File -Force | Out-Null
    }

    $startDelimiter = "# --- BEGIN FIN INTEGRATION ---"
    $endDelimiter   = "# --- END FIN INTEGRATION ---"
    $escapedInstallPath = $InstallPath -replace "'", "''"
    $injectionBlock = @"

$startDelimiter
# This block is auto-generated by the Fin installer. Do not modify.
# Generated on: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
`$FinScriptDir = '$escapedInstallPath'
try {
    . (Join-Path `$FinScriptDir 'fin.ps1')
    . (Join-Path `$FinScriptDir 'Posh-Init.ps1')
} catch {
    Write-Warning "Fin profile initialization error: `$(`$_.Exception.Message)"
}
$endDelimiter
"@

    $profileContent = Get-Content -Path $profilePath -Raw -ErrorAction SilentlyContinue
    if ($null -eq $profileContent) {
        $profileContent = ""
    }
    $regex = [regex]"(?s)$([regex]::Escape($startDelimiter)).*?$([regex]::Escape($endDelimiter))"
    
    # Clean out any old signature before modification
    $signatureRegex = [regex]"(?s)`n# SIG # Begin signature block.*# SIG # End signature block\s*$"
    if ($signatureRegex.IsMatch($profileContent)) {
        $profileContent = $signatureRegex.Replace($profileContent, "")
    }

    $profileContent = $regex.Replace($profileContent, "")
    $newProfileContent = $profileContent.Trim() + $injectionBlock
    Set-Content -Path $profilePath -Value $newProfileContent -Encoding Utf8
    Write-Log 'SUCCESS' "Profile updated successfully."
}


# --- 6. SCRIPT SIGNING ---
Write-Log 'INFO' "Signing all PowerShell scripts in $InstallPath..."
$filesToSign = Get-ChildItem -Path $InstallPath -Recurse -Include *.ps1, *.psm1
if (Test-Path $profilePath) {
    $filesToSign += $profilePath
}

foreach ($file in $filesToSign) {
    try {
        Set-AuthenticodeSignature -FilePath $file -Certificate $cert -TimestampServer "http://timestamp.digicert.com" -ErrorAction Stop | Out-Null
        Write-Log 'SUCCESS' "Signed: $(Split-Path -Leaf $file)"
    } catch {
        Write-Log 'WARN' "Failed to sign '$($file)': $($_.Exception.Message)"
    }
}


Write-Log 'INFO' "Skipping uninstaller creation as a separate uninstall.bat is now provided."

Write-Log 'SUCCESS' "Installation complete! Please restart your PowerShell session for changes to take effect."