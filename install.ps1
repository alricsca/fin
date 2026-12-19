<#
.SYNOPSIS
    Installs/Configures the Fin PowerShell Environment.
.DESCRIPTION
    This is a comprehensive, idempotent installer that:
    0. Runs read-only Windows Security preflight checks (Smart App Control, Language Mode,
       Mark of the Web, Group Policy execution policies, and Controlled Folder Access),
       prompting with safe [y/N] defaults and aborting cleanly when needed.
    1. Checks and configures PowerShell execution policy.
    2. Installs and verifies critical dependencies: PSReadLine, oh-my-posh, and fastfetch.
       Rolls back and aborts with clear remediation instructions if dependencies cannot be acquired.
    3. Copies the Fin framework files to a stable local directory (%USERPROFILE%\fin).
    4. Provisons and trusts a self-signed code-signing certificate (Cert:\CurrentUser\TrustedPeople).
    5. Dynamically generates the oh-my-posh init script (Posh-Init.ps1).
    6. Injects an idempotent loader into PowerShell profiles across PS 5.1 and PS 7+ (Console & VS Code).
    7. Cleans and preserves Authenticode signatures on all scripts and modified profiles.
    8. Deploys complete uninstallation scripts to the install target.
.PARAMETER InstallPath
    The directory to install Fin into. Defaults to "$env:USERPROFILE\fin".
.PARAMETER SkipExecutionPolicy
    Skips the check and configuration of the execution policy.
.PARAMETER SkipSecurityCheck
    Skips the interactive Windows Security preflight checks (Smart App Control,
    Controlled Folder Access, Mark of the Web, and Group Policy checks).
#>
[CmdletBinding()]
param(
    [string]$InstallPath = (Join-Path $env:USERPROFILE "fin"),
    [switch]$SkipExecutionPolicy,
    [switch]$SkipSecurityCheck
)

$ErrorActionPreference = 'Stop'
$SourcePath = $PSScriptRoot

# Track installation state for automatic rollback on failure
$installState = @{
    InstallPathCreated = $false
    CertCreated        = $null
    ModifiedProfiles   = @{}
}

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

function Refresh-EnvironmentPath {
    try {
        $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
        $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
        $env:PATH = "$machinePath;$userPath"
    } catch {
        Write-Log 'WARN' "Could not refresh process environment PATH: $($_.Exception.Message)"
    }
}

function Invoke-FinRollback {
    param([string]$Reason)
    $hasChanges = ($installState.ModifiedProfiles.Count -gt 0) -or ($null -ne $installState.CertCreated) -or $installState.InstallPathCreated

    Write-Log 'ERROR' "=================================================================="
    Write-Log 'ERROR' "INSTALLATION ABORTED: $Reason"
    if (-not $hasChanges) {
        Write-Log 'INFO' "No system changes were made. Fin has not been installed."
        Write-Log 'ERROR' "=================================================================="
        return
    }
    Write-Log 'ERROR' "Rolling back modifications to ensure system stability..."
    Write-Log 'ERROR' "=================================================================="

    # 1. Restore modified profiles
    foreach ($pPath in $installState.ModifiedProfiles.Keys) {
        try {
            $originalContent = $installState.ModifiedProfiles[$pPath]
            if ($null -eq $originalContent) {
                if (Test-Path $pPath) {
                    Remove-Item -Path $pPath -Force
                    Write-Log 'INFO' "Removed newly created profile: $pPath"
                }
            } else {
                Set-Content -Path $pPath -Value $originalContent -Encoding Utf8
                Write-Log 'INFO' "Restored original profile: $pPath"
            }
        } catch {
            Write-Log 'WARN' "Failed to restore profile '$pPath': $($_.Exception.Message)"
        }
    }

    # 2. Remove certificate if created in this session
    if ($installState.CertCreated) {
        try {
            $thumb = $installState.CertCreated.Thumbprint
            foreach ($storeName in @("My", "TrustedPeople")) {
                $store = New-Object System.Security.Cryptography.X509Certificates.X509Store($storeName, "CurrentUser")
                $store.Open("ReadWrite")
                $found = $store.Certificates.Find("FindByThumbprint", $thumb, $false)
                if ($found.Count -gt 0) {
                    $store.RemoveRange($found)
                }
                $store.Close()
            }
            Write-Log 'INFO' "Removed self-signed certificate: $thumb"
        } catch {
            Write-Log 'WARN' "Failed to remove certificate during rollback: $($_.Exception.Message)"
        }
    }

    # 3. Remove install directory if created by installer
    if ($installState.InstallPathCreated -and (Test-Path $InstallPath)) {
        try {
            Remove-Item -Path $InstallPath -Recurse -Force
            Write-Log 'INFO' "Removed installation directory: $InstallPath"
        } catch {
            Write-Log 'WARN' "Failed to remove installation directory: $($_.Exception.Message)"
        }
    }

    Write-Log 'ERROR' "Rollback completed. Fin has not been installed."
}

function Confirm-UserAction {
    param(
        [Parameter(Mandatory)]
        [string]$Prompt
    )
    try {
        if ([Console]::IsInputRedirected) {
            Write-Log 'INFO' "Non-interactive input detected; defaulting to 'No' for: $Prompt"
            return $false
        }
    } catch {
        # Some hosts do not expose Console redirection state; fall through to Read-Host
    }

    if ($Host.Name -eq 'Default Host') {
        Write-Log 'INFO' "Non-interactive host detected; defaulting to 'No' for: $Prompt"
        return $false
    }

    $response = Read-Host "$Prompt [y/N]"
    return ($response -match '^(y|yes)$')
}

function Open-WindowsSecurityPage {
    param(
        [Parameter(Mandatory)]
        [string]$Uri,
        [Parameter(Mandatory)]
        [string]$FriendlyName
    )
    try {
        Start-Process -FilePath $Uri -ErrorAction Stop
        Write-Log 'INFO' "Opened Windows Security ($FriendlyName)."
    } catch {
        Write-Log 'WARN' "Could not open Windows Security automatically ($($_.Exception.Message)). Please open Windows Security manually."
    }
}

function Get-SmartAppControlState {
    try {
        $ciPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy'
        if (Test-Path -Path $ciPath) {
            $props = Get-ItemProperty -Path $ciPath -Name 'VerifiedAndReputablePolicyState' -ErrorAction SilentlyContinue
            if ($null -ne $props -and $null -ne $props.VerifiedAndReputablePolicyState) {
                return [int]$props.VerifiedAndReputablePolicyState
            }
        }
    } catch {
        Write-Log 'WARN' "Could not query Smart App Control state: $($_.Exception.Message)"
    }
    return $null
}

function Test-FinSecurityPreconditions {
    param([switch]$Skip)

    if ($Skip) {
        Write-Log 'WARN' 'Windows security precondition checks skipped by user request.'
        return
    }

    Write-Log 'INFO' "Running Windows security compatibility checks..."

    # 1. Check Smart App Control state (read-only)
    $sacState = Get-SmartAppControlState

    # 2. Check PowerShell Language Mode
    $langMode = $ExecutionContext.SessionState.LanguageMode
    if ($langMode -ne 'FullLanguage') {
        Write-Log 'WARN' "=================================================================="
        Write-Log 'WARN' "POWERSHELL CONSTRAINED LANGUAGE MODE DETECTED ($langMode)"
        Write-Log 'WARN' "=================================================================="
        Write-Log 'WARN' "Fin requires FullLanguage mode for .NET APIs, certificate trust, and modules."
        Write-Log 'WARN' "This is commonly enforced by Windows 11 Smart App Control or App Control (WDAC)."
        Write-Log 'WARN' "Locally self-signed scripts (CN=Fin PowerShell Scripts) are NOT trusted by Smart App Control."
        if ($sacState -eq 1) {
            Write-Log 'WARN' "Detected: Smart App Control is currently ON (Enforced)."
            Write-Log 'WARN' "Note: Turning Smart App Control off reduces protection against untrusted apps,"
            Write-Log 'WARN' "and on some Windows 11 builds it cannot be re-enabled without resetting Windows."
            if (Confirm-UserAction -Prompt "Open Windows Security (App & browser control) to review Smart App Control?") {
                Open-WindowsSecurityPage -Uri 'windowsdefender://appbrowser/' -FriendlyName 'App & browser control'
            }
        }
        throw "PowerShell is running in '$langMode' mode. Resolve Smart App Control / App Control restrictions and re-run install.ps1 in a FullLanguage session."
    }

    # 3. Check Smart App Control (1 = On/Enforced, 2 = Evaluation)
    if ($sacState -eq 1) {
        Write-Log 'WARN' "=================================================================="
        Write-Log 'WARN' "WINDOWS SMART APP CONTROL IS ON (ENFORCED)"
        Write-Log 'WARN' "=================================================================="
        Write-Log 'WARN' "Fin signs its scripts with a locally generated self-signed certificate"
        Write-Log 'WARN' "('CN=Fin PowerShell Scripts'). Because self-signed certificates lack a"
        Write-Log 'WARN' "public CA root and Microsoft cloud reputation, Smart App Control will"
        Write-Log 'WARN' "block Fin's scripts or force PowerShell into Constrained Language Mode."
        Write-Log 'WARN' ""
        Write-Log 'WARN' "Trade-off: Turning Smart App Control off lowers protection against untrusted"
        Write-Log 'WARN' "apps, and on some Windows 11 builds it cannot be turned back on without"
        Write-Log 'WARN' "resetting Windows. Never attempt to disable it via the registry."

        if (Confirm-UserAction -Prompt "Open Windows Security (App & browser control) now to review Smart App Control?") {
            Open-WindowsSecurityPage -Uri 'windowsdefender://appbrowser/' -FriendlyName 'App & browser control'
            if (Confirm-UserAction -Prompt "Have you turned Smart App Control off and want to re-check now?") {
                $sacState = Get-SmartAppControlState
                if ($sacState -eq 0) {
                    Write-Log 'SUCCESS' "Verified: Smart App Control is now Off."
                } else {
                    Write-Log 'WARN' "Smart App Control still reports as active (state: $sacState)."
                    if (-not (Confirm-UserAction -Prompt "Continue installation anyway? (Not recommended - scripts will likely be blocked)")) {
                        throw "Installation cancelled by user while Smart App Control is enabled."
                    }
                }
            } else {
                throw "Installation cancelled by user so Smart App Control can be reviewed first. Re-run install.ps1 when ready."
            }
        } else {
            if (-not (Confirm-UserAction -Prompt "Continue installation anyway with Smart App Control ON? (Not recommended)")) {
                throw "Installation cancelled by user due to Smart App Control."
            }
        }
    } elseif ($sacState -eq 2) {
        Write-Log 'WARN' "Smart App Control is currently in Evaluation mode."
        Write-Log 'WARN' "If Windows later promotes it to Enforced, locally self-signed Fin scripts may be blocked."
        if (Confirm-UserAction -Prompt "Open Windows Security (App & browser control) to review Smart App Control?") {
            Open-WindowsSecurityPage -Uri 'windowsdefender://appbrowser/' -FriendlyName 'App & browser control'
        }
        if (-not (Confirm-UserAction -Prompt "Continue installing Fin while Smart App Control is in Evaluation mode?")) {
            throw "Installation cancelled by user while Smart App Control is in Evaluation mode."
        }
    }

    # 4. Check for Mark of the Web (Zone.Identifier) on downloaded Fin scripts
    $blockedFiles = @()
    $candidateFiles = Get-ChildItem -Path $SourcePath -Recurse -Include *.ps1, *.psm1, *.bat -File -ErrorAction SilentlyContinue
    foreach ($f in $candidateFiles) {
        try {
            $stream = Get-Item -Path $f.FullName -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue
            if ($stream) {
                $blockedFiles += $f
            }
        } catch {
            # Non-NTFS volumes or restricted environments may not support alternate streams
        }
    }

    if ($blockedFiles.Count -gt 0) {
        Write-Log 'WARN' "Found $($blockedFiles.Count) Fin file(s) marked as downloaded from the internet (Mark of the Web / Zone.Identifier)."
        Write-Log 'WARN' "Windows blocks execution of marked scripts under RemoteSigned execution policies."
        if (Confirm-UserAction -Prompt "Unblock these $($blockedFiles.Count) Fin file(s) using Unblock-File?") {
            foreach ($bf in $blockedFiles) {
                Unblock-File -Path $bf.FullName -ErrorAction Stop
            }
            Write-Log 'SUCCESS' "Unblocked $($blockedFiles.Count) Fin file(s)."
        } else {
            throw "Installation aborted: $($blockedFiles.Count) Fin file(s) remain blocked by Windows Mark of the Web. Run 'Get-ChildItem -Recurse | Unblock-File' and retry."
        }
    }

    # 5. Check Group Policy Execution Policies (MachinePolicy / UserPolicy)
    try {
        $policyList = Get-ExecutionPolicy -List -ErrorAction SilentlyContinue
        $gpoPolicies = $policyList | Where-Object { $_.Scope -in @('MachinePolicy', 'UserPolicy') -and $_.ExecutionPolicy -ne 'Undefined' }
        foreach ($gpo in $gpoPolicies) {
            if ($gpo.ExecutionPolicy -eq 'Restricted') {
                throw "Group Policy ($($gpo.Scope)) enforces 'Restricted' execution policy, which cannot be overridden by Set-ExecutionPolicy -Scope CurrentUser. Contact your administrator."
            } elseif ($gpo.ExecutionPolicy -eq 'AllSigned') {
                Write-Log 'WARN' "Group Policy ($($gpo.Scope)) enforces 'AllSigned'."
                Write-Log 'WARN' "Self-signed scripts require a trusted root certificate chain (CurrentUser\TrustedPeople alone may not satisfy AllSigned)."
                if (-not (Confirm-UserAction -Prompt "Continue installation under Group Policy 'AllSigned'?")) {
                    throw "Installation cancelled by user due to Group Policy 'AllSigned'."
                }
            }
        }
    } catch {
        if ($_.Exception.Message -match 'Group Policy') { throw }
        Write-Log 'WARN' "Could not inspect Group Policy execution policies: $($_.Exception.Message)"
    }

    # 6. Check Controlled Folder Access (Ransomware Protection)
    try {
        if (Get-Command -Name 'Get-MpPreference' -ErrorAction SilentlyContinue) {
            $mpPref = Get-MpPreference -ErrorAction SilentlyContinue
            if ($mpPref -and $mpPref.EnableControlledFolderAccess -eq 1) {
                Write-Log 'WARN' "Windows Controlled Folder Access (Ransomware protection) is ENABLED."
                Write-Log 'WARN' "It protects your Documents folder and may block PowerShell from updating your `$PROFILE files."
                Write-Log 'WARN' "You can allow powershell.exe / pwsh.exe through Controlled folder access without disabling antivirus protection."
                if (Confirm-UserAction -Prompt "Open Windows Security (Ransomware protection) to review Controlled folder access?") {
                    Open-WindowsSecurityPage -Uri 'windowsdefender://ransomwareprotection/' -FriendlyName 'Ransomware protection'
                }
                if (-not (Confirm-UserAction -Prompt "Continue installation with Controlled Folder Access enabled?")) {
                    throw "Installation cancelled by user due to Controlled Folder Access."
                }
            }
        }
    } catch {
        if ($_.Exception.Message -match 'Controlled Folder Access') { throw }
        # Non-admin or systems without Defender cmdlets: skip silently
    }

    Write-Log 'SUCCESS' "Windows security compatibility checks passed."
}

function FinEnsureExecutionPolicy {
    param([switch]$Skip)
    if ($Skip) {
        Write-Log 'INFO' 'Execution policy check skipped by user request.'
        return
    }
    try {
        $currentPolicy = Get-ExecutionPolicy -Scope CurrentUser
        Write-Log 'INFO' "Current user execution policy: $currentPolicy"
        if ($currentPolicy -in @('Restricted', 'AllSigned', 'Undefined')) {
            Write-Log 'INFO' 'Setting execution policy to RemoteSigned for CurrentUser...'
            Set-ExecutionPolicy RemoteSigned -Scope CurrentUser -Force
            Write-Log 'SUCCESS' 'Execution policy set to RemoteSigned for CurrentUser.'
        } else {
            Write-Log 'INFO' "Execution policy is '$currentPolicy', which is sufficient."
        }
    } catch {
        Write-Log 'WARN' "Could not configure execution policy: $($_.Exception.Message)"
    }
}

function Assert-ModuleInstalled {
    param([string]$Name)
    if (-not (Get-Module -ListAvailable -Name $Name)) {
        Write-Log 'INFO' "Installing critical PowerShell module: $Name..."
        try {
            if (-not (Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue)) {
                Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force | Out-Null
            }
            $repo = Get-PSRepository -Name PSGallery -ErrorAction SilentlyContinue
            if ($repo -and $repo.InstallationPolicy -ne 'Trusted') {
                Set-PSRepository -Name PSGallery -InstallationPolicy Trusted -ErrorAction SilentlyContinue
            }
            Install-Module -Name $Name -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
        } catch {
            throw "Failed to install required module '$Name': $($_.Exception.Message)"
        }
    }

    if (-not (Get-Module -ListAvailable -Name $Name)) {
        throw "Module '$Name' could not be verified after installation."
    }
    Write-Log 'SUCCESS' "Verified dependency module: $Name"
}

function Assert-WingetPackageInstalled {
    param([string]$PackageId, [string]$CommandName, [string]$FriendlyName, [string]$ManualInstallUrl)
    Refresh-EnvironmentPath
    if (-not (Get-Command $CommandName -ErrorAction SilentlyContinue)) {
        Write-Log 'INFO' "Attempting to install critical package '$FriendlyName' via winget ($PackageId)..."
        
        # Check if winget is present
        if (-not (Get-Command 'winget' -ErrorAction SilentlyContinue)) {
            throw @"
CRITICAL DEPENDENCY ERROR: '$FriendlyName' ($CommandName) is required by Fin, but 'winget' is not available on this system.
Please manually install '$FriendlyName' from:
$ManualInstallUrl
Once installed, re-run the Fin installer.
"@
        }

        try {
            & winget install $PackageId -e --source winget --accept-package-agreements --accept-source-agreements
        } catch {
            throw "Winget encountered an error installing '$FriendlyName': $($_.Exception.Message)"
        }

        Refresh-EnvironmentPath

        if (-not (Get-Command $CommandName -ErrorAction SilentlyContinue)) {
            throw @"
CRITICAL DEPENDENCY ERROR: Winget installation of '$FriendlyName' finished, but '$CommandName' was not found in PATH.
A terminal restart or manual PATH update may be required.
Manual download: $ManualInstallUrl
"@
        }
    }
    Write-Log 'SUCCESS' "Verified critical tool: $CommandName ($FriendlyName)"
}

function Get-FinTargetProfiles {
    $profiles = [System.Collections.Generic.List[string]]::new()
    
    if (-not [string]::IsNullOrEmpty($PROFILE)) {
        $profiles.Add($PROFILE)
    }

    $docRoots = [System.Collections.Generic.List[string]]::new()
    $myDocs = [Environment]::GetFolderPath('MyDocuments')
    if ($myDocs -and (Test-Path $myDocs)) { $docRoots.Add($myDocs) }

    $defaultDocs = Join-Path $env:USERPROFILE 'Documents'
    if ((Test-Path $defaultDocs) -and ($defaultDocs -notin $docRoots)) { $docRoots.Add($defaultDocs) }

    foreach ($root in $docRoots) {
        # Windows PowerShell (5.1)
        $ps5Dir = Join-Path $root 'WindowsPowerShell'
        $profiles.Add((Join-Path $ps5Dir 'Microsoft.PowerShell_profile.ps1'))
        $profiles.Add((Join-Path $ps5Dir 'Microsoft.VSCode_profile.ps1'))

        # PowerShell 7+
        $ps7Dir = Join-Path $root 'PowerShell'
        $profiles.Add((Join-Path $ps7Dir 'Microsoft.PowerShell_profile.ps1'))
        $profiles.Add((Join-Path $ps7Dir 'Microsoft.VSCode_profile.ps1'))
    }

    return ($profiles | Select-Object -Unique)
}

function Clean-FinIntegrationFromContent {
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

    # Remove any unmanaged bare dot-sourcing of fin.ps1
    $manualRegex = [regex]'(?m)^\s*\.\s+.*fin\.ps1[''"\s]?.*$(\r?\n)?'
    $Content = $manualRegex.Replace($Content, "")

    # Strip existing trailing Authenticode signature cleanly (accounting for CRLF)
    $sigRegex = [regex]"(?s)\r?\n# SIG # Begin signature block.*# SIG # End signature block\s*$"
    $Content = $sigRegex.Replace($Content, "")

    return $Content.Trim()
}

#==============================================================================
# Main Installation Pipeline with Rollback Protection
#==============================================================================

try {
    Write-Log 'INFO' "=================================================================="
    Write-Log 'INFO' "Starting Fin PowerShell Suite Installation"
    Write-Log 'INFO' "=================================================================="

    # --- 0. WINDOWS SECURITY PREFLIGHT CHECKS ---
    Test-FinSecurityPreconditions -Skip:$SkipSecurityCheck

    # --- 1. EXECUTION POLICY ---
    FinEnsureExecutionPolicy -Skip:$SkipExecutionPolicy

    # --- 2. CRITICAL DEPENDENCY VERIFICATION ---
    Write-Log 'INFO' "Checking and acquiring critical dependencies..."
    Assert-ModuleInstalled -Name 'PSReadLine'
    Assert-WingetPackageInstalled -PackageId 'JanDeDobbeleer.OhMyPosh' -CommandName 'oh-my-posh' -FriendlyName 'Oh My Posh' -ManualInstallUrl 'https://ohmyposh.dev'
    Assert-WingetPackageInstalled -PackageId 'Fastfetch-cli.Fastfetch' -CommandName 'fastfetch' -FriendlyName 'Fastfetch' -ManualInstallUrl 'https://github.com/fastfetch-cli/fastfetch'

    # --- 3. TARGET DIRECTORY & FILE DEPLOYMENT ---
    Write-Log 'INFO' "Deploying Fin framework to: $InstallPath"
    if (-not (Test-Path -Path $InstallPath)) {
        New-Item -Path $InstallPath -ItemType Directory -Force | Out-Null
        $installState.InstallPathCreated = $true
    }

    $itemsToCopy = @(
        "fin.ps1",
        "uninstall.ps1",
        "uninstall.bat",
        "modules",
        "scripts"
    )

    foreach ($item in $itemsToCopy) {
        $sourceItemPath = Join-Path $SourcePath $item
        if (Test-Path $sourceItemPath) {
            Copy-Item -Path $sourceItemPath -Destination $InstallPath -Recurse -Force
            Write-Log 'INFO' "Copied: $item"
        } else {
            Write-Log 'WARN' "Source item '$item' not found."
        }
    }

    # Copy documentation file (support both fin_docs.md and fin.md)
    $docsSource = Join-Path $SourcePath "fin_docs.md"
    if (-not (Test-Path $docsSource)) {
        $docsSource = Join-Path $SourcePath "fin.md"
    }
    if (Test-Path $docsSource) {
        Copy-Item -Path $docsSource -Destination (Join-Path $InstallPath "fin.md") -Force
        Copy-Item -Path $docsSource -Destination (Join-Path $InstallPath "fin_docs.md") -Force
        Write-Log 'INFO' "Copied documentation (fin.md / fin_docs.md)"
    }

    # Ensure preferences.ps1 is directly in $InstallPath for direct lookup
    $prefSource = Join-Path $SourcePath "modules\preferences.ps1"
    if (Test-Path $prefSource) {
        Copy-Item -Path $prefSource -Destination (Join-Path $InstallPath "preferences.ps1") -Force
        Write-Log 'INFO' "Deployed preferences.ps1 to root install directory."
    }

    # --- 4. DYNAMIC OH-MY-POSH INIT SCRIPT GENERATION ---
    Write-Log 'INFO' "Generating dynamic oh-my-posh init script..."
    $poshInitPath = Join-Path $InstallPath "Posh-Init.ps1"
    try {
        $poshScript = & oh-my-posh init pwsh --print
        $utf8Bom = New-Object System.Text.UTF8Encoding($true)
        if ($LASTEXITCODE -eq 0 -and (-not [string]::IsNullOrWhiteSpace(($poshScript -join "`n")))) {
            [System.IO.File]::WriteAllText($poshInitPath, ($poshScript -join "`r`n"), $utf8Bom)
            Write-Log 'SUCCESS' "Generated dynamic Posh-Init.ps1 successfully."
        } else {
            # Fallback to dynamic loader template if print is unsupported
            $fallbackScript = @"
if (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {
    oh-my-posh init pwsh | Out-String | Invoke-Expression
}
"@
            [System.IO.File]::WriteAllText($poshInitPath, $fallbackScript, $utf8Bom)
            Write-Log 'SUCCESS' "Deployed dynamic fallback Posh-Init.ps1."
        }
    } catch {
        throw "Failed to generate oh-my-posh init script: $($_.Exception.Message)"
    }

    # --- 5. CODE SIGNING CERTIFICATE PROVISIONING ---
    Write-Log 'INFO' "Ensuring code-signing certificate is present and trusted..."
    $certSubject = "CN=Fin PowerShell Scripts"
    $cert = Get-ChildItem -Path Cert:\CurrentUser\My -CodeSigningCert | 
        Where-Object { $_.Subject -eq $certSubject -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date) } | 
        Sort-Object -Property NotAfter -Descending | 
        Select-Object -First 1

    if (-not $cert) {
        Write-Log 'INFO' "Creating new self-signed certificate ($certSubject)..."
        $cert = New-SelfSignedCertificate -Subject $certSubject `
                                          -Type CodeSigningCert `
                                          -CertStoreLocation "Cert:\CurrentUser\My" `
                                          -KeyUsage DigitalSignature `
                                          -KeyAlgorithm RSA `
                                          -KeyLength 2048 `
                                          -NotAfter (Get-Date).AddYears(5)
        $installState.CertCreated = $cert
        Write-Log 'SUCCESS' "Created certificate: $($cert.Thumbprint)"
    } else {
        Write-Log 'INFO' "Found valid certificate: $($cert.Thumbprint)"
    }

    # Trust certificate in TrustedPeople for CurrentUser (requires NO admin)
    try {
        $store = New-Object System.Security.Cryptography.X509Certificates.X509Store("TrustedPeople", "CurrentUser")
        $store.Open("ReadWrite")
        if (-not ($store.Certificates.Contains($cert))) {
            $store.Add($cert)
            Write-Log 'SUCCESS' "Added certificate to CurrentUser TrustedPeople store."
        } else {
            Write-Log 'INFO' "Certificate is already in CurrentUser TrustedPeople store."
        }
        $store.Close()
    } catch {
        Write-Log 'WARN' "Could not add certificate to TrustedPeople: $($_.Exception.Message)"
    }

    # --- 6. IDEMPOTENT PROFILE INJECTION ---
    Write-Log 'INFO' "Discovering and configuring PowerShell profiles..."
    $targetProfiles = Get-FinTargetProfiles
    $startDelimiter = "# --- BEGIN FIN INTEGRATION ---"
    $endDelimiter   = "# --- END FIN INTEGRATION ---"
    $escapedInstallPath = $InstallPath -replace "'", "''"
    $injectionBlock = @"

$startDelimiter
# This block is auto-generated by the Fin installer. Do not modify.
# Generated on: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
`$FinScriptDir = '$escapedInstallPath'
`$FinMainScript = Join-Path `$FinScriptDir 'fin.ps1'
if (Test-Path -Path `$FinMainScript -ErrorAction SilentlyContinue) {
    try {
        . `$FinMainScript
        `$PoshInitScript = Join-Path `$FinScriptDir 'Posh-Init.ps1'
        if (Test-Path -Path `$PoshInitScript -ErrorAction SilentlyContinue) {
            . `$PoshInitScript
        }
    } catch {
        Write-Warning "Fin profile initialization error: `$(`$_.Exception.Message)"
    }
}
$endDelimiter
"@

    $profilesToSign = [System.Collections.Generic.List[string]]::new()

    foreach ($pPath in $targetProfiles) {
        $pDir = Split-Path -Path $pPath -Parent
        if (-not (Test-Path -Path $pDir)) {
            # Only create directory if it belongs to an installed PowerShell edition
            if ($pPath -match 'PowerShell' -and (Test-Path (Split-Path -Path $pDir -Parent))) {
                New-Item -Path $pDir -ItemType Directory -Force | Out-Null
            } else {
                continue
            }
        }

        # Backup state for rollback
        if (Test-Path $pPath) {
            $existingContent = Get-Content -Path $pPath -Raw -ErrorAction SilentlyContinue
            $installState.ModifiedProfiles[$pPath] = $existingContent
        } else {
            $installState.ModifiedProfiles[$pPath] = $null
            $existingContent = ""
        }

        # Clean old integration blocks, manual dot-sourcing, and old signatures
        $cleanedContent = Clean-FinIntegrationFromContent -Content $existingContent
        
        # Also clean generic profile.ps1 in the same directory to prevent double execution
        $allHostsProfile = Join-Path $pDir 'profile.ps1'
        if (Test-Path $allHostsProfile) {
            $ahContent = Get-Content -Path $allHostsProfile -Raw -ErrorAction SilentlyContinue
            $ahCleaned = Clean-FinIntegrationFromContent -Content $ahContent
            if ($ahCleaned -ne $ahContent) {
                if (-not $installState.ModifiedProfiles.ContainsKey($allHostsProfile)) {
                    $installState.ModifiedProfiles[$allHostsProfile] = $ahContent
                }
                Set-Content -Path $allHostsProfile -Value $ahCleaned -Encoding Utf8
                if (-not [string]::IsNullOrWhiteSpace($ahCleaned)) {
                    $profilesToSign.Add($allHostsProfile)
                }
                Write-Log 'INFO' "Cleaned duplicate Fin entries from: $allHostsProfile"
            }
        }

        $newProfileContent = ($cleanedContent + $injectionBlock).Trim()
        Set-Content -Path $pPath -Value $newProfileContent -Encoding Utf8
        $profilesToSign.Add($pPath)
        Write-Log 'SUCCESS' "Injected Fin integration into: $pPath"
    }

    # --- 7. CODE SIGNING (WITH TIMESTAMPER FALLBACK) ---
    Write-Log 'INFO' "Signing PowerShell scripts and modified profiles..."
    $filesToSign = [System.Collections.Generic.List[string]]::new()
    Get-ChildItem -Path $InstallPath -Recurse -Include *.ps1, *.psm1 | ForEach-Object { $filesToSign.Add($_.FullName) }
    foreach ($p in $profilesToSign) {
        if ((Test-Path $p) -and ($p -notin $filesToSign)) { $filesToSign.Add($p) }
    }

    $timestampUrl = "http://timestamp.digicert.com"
    $useTimestamp = $true

    foreach ($file in $filesToSign) {
        try {
            if ($useTimestamp) {
                try {
                    Set-AuthenticodeSignature -FilePath $file -Certificate $cert -TimestampServer $timestampUrl -ErrorAction Stop | Out-Null
                } catch {
                    Write-Log 'WARN' "Timestamp server unreachable; switching to local signing without timestamp."
                    $useTimestamp = $false
                    Set-AuthenticodeSignature -FilePath $file -Certificate $cert -ErrorAction Stop | Out-Null
                }
            } else {
                Set-AuthenticodeSignature -FilePath $file -Certificate $cert -ErrorAction Stop | Out-Null
            }
            Write-Log 'SUCCESS' "Signed: $(Split-Path -Leaf $file)"
        } catch {
            Write-Log 'WARN' "Could not sign '$file': $($_.Exception.Message)"
        }
    }

    Write-Log 'INFO' "=================================================================="
    Write-Log 'SUCCESS' "Fin installation complete!"
    Write-Log 'INFO' "Restart your PowerShell session or run 'reload' to activate."
    Write-Log 'INFO' "=================================================================="

} catch {
    Invoke-FinRollback -Reason $_.Exception.Message
    throw
}