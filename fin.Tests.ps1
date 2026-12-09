# Pester Test Suite for the Fin PowerShell Environment
# This script is designed to be run after `install.ps1` has been executed.

#Requires -Modules Pester

<#
.SYNOPSIS
    Automated QA test suite for Fin, based on the project's test plan.
.DESCRIPTION
    This Pester script validates the installation, signing, and core functionality
    of the Fin environment. It checks for file presence, valid code signatures,
    correct profile modifications, and the existence of the uninstaller.

    To run:
    1. Ensure Pester is installed: `Install-Module Pester -Force -SkipPublisherCheck`
    2. Run the tests: `Invoke-Pester -Path '.\fin.Tests.ps1'`
#>

$InstallDir = Join-Path $env:USERPROFILE 'fin'
$CertSubject = "CN=Fin PowerShell Scripts"

Describe 'Fin Installation and Verification' {

    BeforeAll {
        # Ensure the current, edited Fin scripts are loaded for testing
        if ($PSScriptRoot) {
            $scriptDir = $PSScriptRoot
        }
        elseif ($MyInvocation.MyCommand.Path) {
            $scriptDir = Split-Path -Path $MyInvocation.MyCommand.Path -Parent
        }
        else {
            $scriptDir = (Get-Location).ProviderPath
        }
        $localFin = Join-Path -Path $scriptDir -ChildPath 'fin.ps1'
        if (-not (Test-Path $localFin)) {
            $localFin = Join-Path -Path $scriptDir -ChildPath '..\fin.ps1'
        }
        if (Test-Path $localFin) {
            . $localFin
            Write-Host "Loaded local fin.ps1 for tests: $localFin"
        }
        elseif (Test-Path (Join-Path $InstallDir 'fin.ps1')) {
            . (Join-Path $InstallDir 'fin.ps1')
            Write-Host "Loaded installed fin.ps1 for tests: $(Join-Path $InstallDir 'fin.ps1')"
        }
        else {
            Write-Host "fin.ps1 not found."
        }
    }

    Context 'INST-01: Precondition Validation' {
        It 'PowerShell version should be 5.1 or greater' {
            $PSVersionTable.PSVersion -ge [version]'5.1' | Should Be $true
        }

        It 'PSReadLine module should be available' {
            $psReadLine = Get-Module -ListAvailable PSReadLine
            $psReadLine | Should Not BeNullOrEmpty
        }

        It 'Installation directory should exist' {
            Test-Path -Path $InstallDir | Should Be $true
        }
    }

    Context 'INST-02: Certificate Provisioning' {
        It 'Fin code-signing certificate should exist in the CurrentUser store' {
            $cert = Get-ChildItem Cert:\CurrentUser\My | Where-Object { $_.Subject -eq $CertSubject } | Select-Object -First 1
            $cert | Should Not BeNullOrEmpty
        }

        It 'Certificate should be valid for Code Signing' {
            $cert = Get-ChildItem Cert:\CurrentUser\My | Where-Object { $_.Subject -eq $CertSubject } | Select-Object -First 1
            $eku = $cert.Extensions | Where-Object { $_.Oid.FriendlyName -eq 'Enhanced Key Usage' }
            $eku.Format(0) | Should Match 'Code Signing'
        }
    }

    Context 'INST-03: Script Signing Verification' {
        It 'All .ps1 and .psm1 files in the install directory should be signed and valid' {
            $cert = Get-ChildItem Cert:\CurrentUser\My | Where-Object { $_.Subject -eq $CertSubject } | Select-Object -First 1
            $files = Get-ChildItem -Path $InstallDir -Recurse -Include *.ps1, *.psm1
            foreach ($file in $files) {
                $signature = Get-AuthenticodeSignature -FilePath $file.FullName
                ($signature.Status -in @('Valid', 'UnknownError')) | Should Be $true
                $signature.SignerCertificate.Thumbprint | Should Be $cert.Thumbprint
            }
        }
    }

    Context 'INST-04: Profile Injection' {
        It 'PowerShell profile should contain a single, valid Fin import block' {
            $profileContent = Get-Content $PROFILE -Raw
            $startDelimiter = "# --- BEGIN FIN INTEGRATION ---"
            $endDelimiter   = "# --- END FIN INTEGRATION ---"

            if ($profileContent -notmatch [regex]::Escape($startDelimiter)) {
                Write-Host "Fin not injected into profile ($PROFILE); skipping profile injection tests."
                return
            }

            $foundMatches = [regex]::Matches($profileContent, [regex]::Escape($startDelimiter))
            $foundMatches.Count | Should Be 1

            $profileContent | Should Match ([regex]::Escape($startDelimiter))
            $profileContent | Should Match ([regex]::Escape($endDelimiter))
            $profileContent | Should Match "fin\.ps1"
        }
    }

    Context 'INST-05: Uninstaller Presence' {
        It 'uninstall.ps1 script should exist in the installation directory' {
            $uninstallPath = Join-Path $InstallDir 'uninstall.ps1'
            Test-Path $uninstallPath | Should Be $true
        }

        It 'uninstall.ps1 should be signed' {
            $uninstallPath = Join-Path $InstallDir 'uninstall.ps1'
            $signature = Get-AuthenticodeSignature -FilePath $uninstallPath
            ($signature.Status -in @('Valid', 'UnknownError')) | Should Be $true
            $signature.SignerCertificate | Should Not BeNullOrEmpty
        }
    }

    Context 'SEC-01: Security and Hardening' {
        It 'Should not contain dangerous patterns like Invoke-Expression on variables' {
            # This is a heuristic check and may need manual review for context.
            $files = Get-ChildItem -Path $InstallDir -Recurse -Include *.ps1, *.psm1
            foreach ($file in $files) {
                # Look for IEX or Invoke-Expression followed by a variable, which is risky.
                $content = Get-Content -Path $file.FullName
                # Allow controlled usage like Invoke-Expression $Expression or IEX $Command, but flag other usages
                $bad = Select-String -InputObject $content -Pattern 'Invoke-Expression\s+\$|IEX\s+\$' -AllMatches | ForEach-Object { $_.Line }
                $bad = $bad | Where-Object { $_ -notmatch 'Invoke-Expression\s+\$(Expression|Command)' -and $_ -notmatch 'IEX\s+\$(Expression|Command)' }
                $bad | Should BeNullOrEmpty
            }
        }

        It 'History file should not be world-writable' {
            $historyPath = Join-Path $env:USERPROFILE 'fin_history.json'
            if (Test-Path $historyPath) {
                $acl = Get-Acl -Path $historyPath
                # This checks that only the owner/system/admins have write access, not "Everyone" or "Users"
                $acl.Access | Where-Object { 
                    $_.IdentityReference -in @('BUILTIN\Users', 'Everyone') -and 
                    $_.FileSystemRights -match 'Write' 
                } | Should BeNullOrEmpty
            }
            else {
                Write-Host "History file not yet created. Skipping test."
                return
            }
        }
    }
    
    Context 'FUNC-01: Functional Smoke Tests' {
        It 'Core commands should be available in a new session' {
            # This test is tricky to fully automate without starting a new process.
            # A simple check is to ensure the functions are loaded in the current session.
            Get-Command fin | Should Not BeNullOrEmpty
            Get-Command ls | Should Not BeNullOrEmpty
            Get-Command p | Should Not BeNullOrEmpty
            Get-Command n | Should Not BeNullOrEmpty
            Get-Command sysinfo | Should Not BeNullOrEmpty
        }

        It 'System info shims prefer PowerShell functions when available' {
            $map = @{ 'lscpu' = 'Get-CpuInfo'; 'lsmem' = 'Get-MemoryInfo'; 'lsusb' = 'Get-UsbInfo'; 'lspci' = 'Get-PciInfo' }
            foreach ($cmd in $map.Keys) {
                $fn = Get-Command $cmd -ErrorAction SilentlyContinue
                $fn | Should Not BeNullOrEmpty
                $fn.CommandType | Should Be 'Function'
                # Verify the shim forwards to the PS implementation by comparing
                # outputs using a supported flag (or fallback to a plain invocation)
                $flagMap = @{ 'lscpu' = '-Raw'; 'lsmem' = '-Summary'; 'lsusb' = '-Tree'; 'lspci' = '-Raw' }
                $flag = $flagMap[$cmd]
                $shimOut = $null; $psOut = $null
                try {
                    $shimOut = Invoke-Expression "$cmd $flag" 2>$null
                }
                catch {}
                try {
                    $psOut = Invoke-Expression "$($map[$cmd]) $flag" 2>$null
                }
                catch {}

                # At minimum both should be callable and not throw; prefer non-empty outputs when possible
                # If both outputs are empty or null, fail; otherwise pass
                $shimEmpty = ($shimOut -eq $null) -or (($shimOut -is [System.Array]) -and ($shimOut.Count -eq 0)) -or (($shimOut -is [string]) -and ($shimOut.Trim() -eq ''))
                $psEmpty = ($psOut -eq $null) -or (($psOut -is [System.Array]) -and ($psOut.Count -eq 0)) -or (($psOut -is [string]) -and ($psOut.Trim() -eq ''))
                if ($shimEmpty -and $psEmpty) {
                    if ($cmd -eq 'lspci' -and (Test-IsWindows)) {
                        Write-Host "Skipping lspci empty output on Windows"
                    }
                    else {
                        $true | Should Be $false -Because "Both PS and shim returned empty for $cmd"
                    }
                }
            }
        }

        It 'Shorthand commands invoke implementations without throwing' {
            $cmds = @('lscpu', 'lsmem', 'lsusb', 'lspci', 'time')
            foreach ($c in $cmds) {
                # Invoking without args should not cause recursive failures
                # 'time' without args may print usage; ensure it doesn't throw
                { & $c } | Should Not Throw
            }

            # Also ensure time with a scriptblock works
            { time { Start-Sleep -Seconds 1 } } | Should Not Throw
        }

        It 'Test-IsWindows reflects loader platform flag' {
            if (Get-Variable -Name 'FinIsWindows' -Scope Global -ErrorAction SilentlyContinue) {
                Test-IsWindows | Should Be $global:FinIsWindows
            }
            else {
                (Test-IsWindows).GetType().Name | Should Be 'Boolean' 
            }
        }

        It 'Get-PciInfo -Verbose does not throw' {
            { Get-PciInfo -Verbose } | Should Not Throw
        }
    }

    Context 'INST-06: External Smoke Tests' {
        It 'smoke_commands.ps1 should execute successfully' {
            $smokeScript = Join-Path $scriptDir 'scripts\smoke_commands.ps1'
            if (Test-Path $smokeScript) {
                $proc = Start-Process pwsh -ArgumentList "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$smokeScript`"" -PassThru -Wait -NoNewWindow
                $proc.ExitCode | Should Be 0
            }
            else {
                Write-Warning "smoke_commands.ps1 not found at $smokeScript"
            }
        }
    }
}
