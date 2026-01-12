<#
.SYNOPSIS
    Uninstalls the Fin PowerShell Environment.
.DESCRIPTION
    This script removes Fin by:
    1. Removing the Fin integration block from the user's PowerShell profile(s).
    2. Optionally removing the self-signed code-signing certificate.
    3. Deleting the Fin installation directory.
.PARAMETER InstallPath
    The directory where Fin is installed. Defaults to "$env:USERPROFILE\fin".
#>
[CmdletBinding()]
param(
    [string]$InstallPath = (Join-Path $env:USERPROFILE "fin")
)

$ErrorActionPreference = 'Stop'
$certSubject = "CN=Fin PowerShell Scripts"

Write-Host "Uninstalling Fin PowerShell Environment..." -ForegroundColor Yellow

# --- 1. REMOVE PROFILE INJECTION ---
Write-Host "[1/3] Checking PowerShell profiles for Fin integration..."

# The uninstaller must check all common profile paths to be thorough.
$profilePaths = @(
    $PROFILE.CurrentUserCurrentHost,
    $PROFILE.CurrentUserAllHosts,
    $PROFILE.AllUsersCurrentHost,
    $PROFILE.AllUsersAllHosts
) | Where-Object { -not [string]::IsNullOrEmpty($_) } | Get-Unique

$startDelimiter = "# --- BEGIN FIN INTEGRATION ---"
$endDelimiter   = "# --- END FIN INTEGRATION ---"
$blockRemoved = $false

foreach ($path in $profilePaths) {
    if (Test-Path $path) {
        Write-Host "      - Checking profile: $path"
        $profileContent = Get-Content -Path $path -Raw -ErrorAction SilentlyContinue
        if ($null -eq $profileContent) { continue }
        
        # Regex to find the block, including any surrounding whitespace
        $regex = [regex]"(?s)\s*$([regex]::Escape($startDelimiter)).*?$([regex]::Escape($endDelimiter))\s*"
        
        if ($profileContent -match $regex) {
            Write-Host "        ... Found Fin block. Removing it." -ForegroundColor Green
            $cleanedContent = $regex.Replace($profileContent, "")
            
            # Clean out any old signature before saving
            $signatureRegex = [regex]"(?s)`n# SIG # Begin signature block.*# SIG # End signature block\s*$"
            if ($signatureRegex.IsMatch($cleanedContent)) {
                $cleanedContent = $signatureRegex.Replace($cleanedContent, "")
            }

            Set-Content -Path $path -Value $cleanedContent.Trim() -Encoding Utf8
            $blockRemoved = $true
        }
    }
}

if (-not $blockRemoved) {
    Write-Host "      - No Fin integration block found in any known profile." -ForegroundColor Yellow
}


# --- 2. OPTIONALLY REMOVE CERTIFICATE ---
Write-Host "[2/3] Checking for Fin code-signing certificate..."

$cert = Get-ChildItem -Path Cert:\CurrentUser\My -CodeSigningCert | Where-Object { $_.Subject -eq $certSubject } | Sort-Object -Property NotAfter -Descending | Select-Object -First 1

if ($cert) {
    Write-Host "      - Found certificate: '$($cert.Subject)' (Thumbprint: $($cert.Thumbprint))"
    $choice = Read-Host "      - Do you want to remove this certificate? [y/N] "
    if ($choice -eq 'y') {
        Write-Host "        ... Removing certificate." -ForegroundColor Green
        # Also check the Trusted People store
        try {
            foreach($storeName in @("My", "TrustedPeople")) {
                $store = New-Object System.Security.Cryptography.X509Certificates.X509Store($storeName, "CurrentUser")
                $store.Open("ReadWrite")
                $certInStore = $store.Certificates.Find("FindByThumbprint", $cert.Thumbprint, $false)
                if ($certInStore.Count -gt 0) {
                     Write-Host "        ... Removing from '$storeName' store."
                    $store.RemoveRange($certInStore)
                }
                $store.Close()
            }
            Write-Host "        ... Certificate successfully removed." -ForegroundColor Green
        } catch {
             Write-Warning "An error occurred while trying to remove the certificate from all stores: $($_.Exception.Message)"
        }
    } else {
        Write-Host "      - Certificate removal skipped."
    }
} else {
    Write-Host "      - No Fin certificate found." -ForegroundColor Yellow
}


# --- 3. REMOVE INSTALLATION DIRECTORY ---
Write-Host "[3/3] Removing installation directory..."

if (Test-Path $InstallPath) {
    Write-Host "      - Found directory: $InstallPath"
    try {
        Remove-Item -Path $InstallPath -Recurse -Force
        Write-Host "      - Directory successfully removed." -ForegroundColor Green
    } catch {
        Write-Error "Failed to remove directory '$InstallPath': $($_.Exception.Message)"
    }
} else {
    Write-Host "      - Installation directory not found." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Fin uninstallation complete." -ForegroundColor Green
Write-Host "Please restart your PowerShell session for changes to take full effect."
