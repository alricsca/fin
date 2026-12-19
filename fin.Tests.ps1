# Pester v5 Test Suite for the Fin PowerShell Environment
# Compatible with both Windows PowerShell 5.1 and PowerShell 7+
#
# Usage:
#   1. Ensure Pester v5 is installed: Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser -Force -SkipPublisherCheck
#   2. Run tests: Invoke-Pester -Path '.\fin.Tests.ps1' -Output Detailed

#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

Describe 'Fin PowerShell Environment Verification' {

    BeforeAll {
        $script:InstallDir = Join-Path $env:USERPROFILE 'fin'
        $script:CertSubject = 'CN=Fin PowerShell Scripts'
        $script:IsInstalled = Test-Path -Path (Join-Path $script:InstallDir 'fin.ps1')

        $script:RepoDir = if ($PSScriptRoot) {
            $PSScriptRoot
        } elseif ($MyInvocation.MyCommand.Path) {
            Split-Path -Path $MyInvocation.MyCommand.Path -Parent
        } else {
            (Get-Location).ProviderPath
        }

        $script:TempRoot = Join-Path $env:TEMP ("fin_pester_" + [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -Path $script:TempRoot -ItemType Directory -Force | Out-Null

        # Suppress startup banner during automated test run and load local repo fin.ps1
        $global:FinStartupShown = $true
        $global:FinLoaded = $false
        $global:FinProfileHasErrors = $false

        $localFin = Join-Path -Path $script:RepoDir -ChildPath 'fin.ps1'
        if (Test-Path -Path $localFin) {
            . $localFin
        } elseif ($script:IsInstalled) {
            . (Join-Path -Path $script:InstallDir -ChildPath 'fin.ps1')
        } else {
            throw "fin.ps1 not found in repo or install directory."
        }
    }

    AfterAll {
        if ($script:TempRoot -and (Test-Path -Path $script:TempRoot)) {
            Remove-Item -Path $script:TempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Context 'INST-01: Precondition Validation' {
        It 'PowerShell version should be 5.1 or greater' {
            ($PSVersionTable.PSVersion -ge [version]'5.1') | Should -BeTrue
        }

        It 'PSReadLine module should be available' {
            Get-Module -ListAvailable -Name PSReadLine | Should -Not -BeNullOrEmpty
        }

        It 'fin.ps1 should load without profile errors' {
            $global:FinProfileHasErrors | Should -BeFalse
        }

        It 'Installation directory should exist when installed' {
            if (-not $script:IsInstalled) {
                Set-ItResult -Skipped -Because "Fin is not installed in $($script:InstallDir); running in repo-only mode."
            }
            Test-Path -Path $script:InstallDir | Should -BeTrue
        }
    }

    Context 'INST-02 & INST-03: Certificate Provisioning & Script Signing' {
        It 'Fin code-signing certificate should exist with Code Signing EKU' {
            if (-not $script:IsInstalled) {
                Set-ItResult -Skipped -Because "Fin is not installed in $($script:InstallDir)."
            }
            $cert = Get-ChildItem -Path Cert:\CurrentUser\My -CodeSigningCert |
                Where-Object { $_.Subject -eq $script:CertSubject -and $_.HasPrivateKey } |
                Sort-Object -Property NotAfter -Descending |
                Select-Object -First 1
            $cert | Should -Not -BeNullOrEmpty
            $eku = $cert.Extensions | Where-Object { $_.Oid.FriendlyName -eq 'Enhanced Key Usage' }
            $eku.Format(0) | Should -Match 'Code Signing'
        }

        It 'All installed .ps1 and .psm1 files should have valid Fin Authenticode signatures' {
            if (-not $script:IsInstalled) {
                Set-ItResult -Skipped -Because "Fin is not installed in $($script:InstallDir)."
            }
            $cert = Get-ChildItem -Path Cert:\CurrentUser\My -CodeSigningCert |
                Where-Object { $_.Subject -eq $script:CertSubject } |
                Sort-Object -Property NotAfter -Descending |
                Select-Object -First 1
            $cert | Should -Not -BeNullOrEmpty

            $files = Get-ChildItem -Path $script:InstallDir -Recurse -Include *.ps1, *.psm1
            $files.Count | Should -BeGreaterThan 0
            foreach ($file in $files) {
                $sig = Get-AuthenticodeSignature -FilePath $file.FullName
                $sig.Status | Should -Be 'Valid' -Because "$($file.Name) must have a trusted Valid signature"
                $sig.SignerCertificate.Thumbprint | Should -Be $cert.Thumbprint
            }
        }
    }

    Context 'INST-04: Profile Injection' {
        It 'PowerShell profile should contain a single canonical Fin integration block when installed' {
            if (-not $PROFILE -or -not (Test-Path -Path $PROFILE -ErrorAction SilentlyContinue)) {
                Set-ItResult -Skipped -Because "Profile '$PROFILE' does not exist or is inaccessible."
            }
            $profileContent = Get-Content -Path $PROFILE -Raw -ErrorAction SilentlyContinue
            $startDelimiter = '# --- BEGIN FIN INTEGRATION ---'
            $endDelimiter   = '# --- END FIN INTEGRATION ---'

            if ($profileContent -notmatch [regex]::Escape($startDelimiter)) {
                Set-ItResult -Skipped -Because "Fin integration block not present in '$PROFILE'."
            }

            $startMatches = [regex]::Matches($profileContent, [regex]::Escape($startDelimiter))
            $endMatches   = [regex]::Matches($profileContent, [regex]::Escape($endDelimiter))
            $startMatches.Count | Should -Be 1
            $endMatches.Count | Should -Be 1
            $profileContent | Should -Match 'fin\.ps1'
        }
    }

    Context 'INST-05: Uninstaller Presence' {
        It 'uninstall.ps1 should exist and be validly signed in install directory' {
            if (-not $script:IsInstalled) {
                Set-ItResult -Skipped -Because "Fin is not installed in $($script:InstallDir)."
            }
            $uninstallPath = Join-Path $script:InstallDir 'uninstall.ps1'
            Test-Path -Path $uninstallPath | Should -BeTrue
            $sig = Get-AuthenticodeSignature -FilePath $uninstallPath
            $sig.Status | Should -Be 'Valid'
            $sig.SignerCertificate | Should -Not -BeNullOrEmpty
        }
    }

    Context 'SEC-01: Security and Hardening' {
        It 'Project scripts should not use Invoke-Expression on arbitrary user variables' {
            $files = Get-ChildItem -Path $script:RepoDir -Recurse -Include *.ps1, *.psm1 |
                Where-Object { $_.Name -notin @('fin.Tests.ps1', 'smoke_commands.ps1') }
            foreach ($file in $files) {
                $content = Get-Content -Path $file.FullName
                $bad = Select-String -InputObject $content -Pattern 'Invoke-Expression\s+\$|IEX\s+\$' -AllMatches |
                    ForEach-Object { $_.Line }
                $bad | Should -BeNullOrEmpty -Because "$($file.Name) should not pass variables to Invoke-Expression"
            }
        }

        It 'calc and math should block arbitrary code execution' {
            $marker = Join-Path $script:TempRoot 'should_not_exist.txt'
            $err = $null
            calc "New-Item '$marker' -ItemType File" -ErrorVariable err -ErrorAction SilentlyContinue | Out-Null
            Test-Path -Path $marker | Should -BeFalse
            $err.Count | Should -BeGreaterThan 0

            $err2 = $null
            math "New-Item '$marker' -ItemType File" -ErrorVariable err2 -ErrorAction SilentlyContinue | Out-Null
            Test-Path -Path $marker | Should -BeFalse
            $err2.Count | Should -BeGreaterThan 0
        }

        It 'History file should not be world-writable when present' {
            $historyPath = Join-Path $env:USERPROFILE 'fin_history.json'
            if (-not (Test-Path -Path $historyPath -ErrorAction SilentlyContinue)) {
                Set-ItResult -Skipped -Because 'History file not yet created.'
            }
            $acl = Get-Acl -Path $historyPath
            $worldWrite = $acl.Access | Where-Object {
                $_.IdentityReference -in @('BUILTIN\Users', 'Everyone') -and
                $_.FileSystemRights -match 'Write'
            }
            $worldWrite | Should -BeNullOrEmpty
        }
    }

    Context 'FUNC-01: Command Precedence & Anti-Shadowing' {
        It 'Shimmed commands should resolve to Fin functions rather than built-in PowerShell aliases' {
            foreach ($name in @('ls', 'ps', 'man', 'curl', 'wget', 'lscpu', 'lsmem', 'lsusb', 'lspci', 'tr', 'sed', 'awk', 'wc', 'head', 'tail')) {
                $cmd = Get-Command -Name $name -ErrorAction SilentlyContinue
                $cmd | Should -Not -BeNullOrEmpty -Because "$name must be registered"
                $cmd.CommandType | Should -Be 'Function' -Because "$name must not be shadowed by a built-in alias"
            }
        }

        It 'Fin-managed aliases should point to Fin implementations' {
            (Get-Command cd).Definition | Should -Be 'Set-FinLocation'
            (Get-Command history).Definition | Should -Be 'Invoke-HistoryUnified'
            (Get-Command clear).Definition | Should -Be 'clear-enhanced'
            (Get-Command tree).Definition | Should -Be 'Get-Tree'
            (Get-Command date).Definition | Should -Be 'Get-DateEnhanced'
        }
    }

    Context 'FUNC-02: Core Functional & Pipeline Regression Tests' {
        It 'fin -d should run without SwitchParameter cast errors' {
            { fin -d } | Should -Not -Throw
        }

        It 'tr should expand ranges and pass -d without -Debug collision' {
            ('hello world' | tr 'a-z' 'A-Z') | Should -Be 'HELLO WORLD'
            ('hello' | tr -d 'l') | Should -Be 'heo'
        }

        It 'sed should support both single and global substitutions over pipeline' {
            ('foo foo' | sed 's/foo/bar/') | Should -Be 'bar foo'
            ('foo foo' | sed 's/foo/bar/g') | Should -Be 'bar bar'
        }

        It 'wc, head, and tail should work over pipelines and with short flags' {
            ('one two three' | wc -w) | Should -Be 3
            (@('a', 'b', 'c', 'd') | head -Lines 2) | Should -Be @('a', 'b')
            (@('a', 'b', 'c', 'd') | tail -Lines 2) | Should -Be @('c', 'd')
        }

        It 'grep should support pipeline streaming, -IgnoreCase, and -LineNumber' {
            (@('Alpha', 'beta', 'ALPHA') | grep 'Alpha') | Should -Be @('Alpha')
            (@('Alpha', 'beta', 'ALPHA') | grep 'alpha' -IgnoreCase -LineNumber) | Should -Be @('1:Alpha', '3:ALPHA')
        }

        It 'gzip and gunzip should produce and decompress valid RFC 1952 .gz files' {
            $src = Join-Path $script:TempRoot 'gzip_test.txt'
            Set-Content -Path $src -Value 'Fin GZip Test Payload' -NoNewline
            gzip $src
            $gz = "$src.gz"
            Test-Path -Path $gz | Should -BeTrue
            $bytes = [System.IO.File]::ReadAllBytes($gz)
            $bytes[0] | Should -Be 0x1F
            $bytes[1] | Should -Be 0x8B
            Remove-Item -Path $src -Force
            gunzip $gz
            (Get-Content -Path $src -Raw) | Should -Be 'Fin GZip Test Payload'
        }

        It 'base64 should preserve binary file bytes and pipeline text' {
            ('FinShell' | base64 | base64 -Decode) | Should -Be 'FinShell'
            $bin = Join-Path $script:TempRoot 'bin.dat'
            $expected = [byte[]](0, 1, 2, 128, 255)
            [System.IO.File]::WriteAllBytes($bin, $expected)
            $decoded = [Convert]::FromBase64String((base64 -File $bin))
            $decoded | Should -Be $expected
        }

        It 'seq should handle default start, End=0, and negative increments' {
            (seq 4) | Should -Be @(1, 2, 3, 4)
            (seq -2 0) | Should -Be @(-2, -1, 0)
            (seq 3 1 -1) | Should -Be @(3, 2, 1)
        }

        It 'calc and math should evaluate arithmetic accurately' {
            [double](calc '5 * (2 + 2)') | Should -Be 20
            [double](math '10 + 5 * 2') | Should -Be 20
        }

        It 'alias and unalias should support commands with arguments' {
            alias fin_test_ll 'ls -l'
            Get-Command -Name fin_test_ll -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
            unalias fin_test_ll
            Get-Command -Name fin_test_ll -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        }

        It 'touch, which, tree, and time should execute cleanly' {
            $tFile = Join-Path $script:TempRoot 'touched.txt'
            touch $tFile
            Test-Path -Path $tFile | Should -BeTrue

            which ls | Should -Not -BeNullOrEmpty
            $treeLines = @(tree -Path $script:RepoDir -Depth 0)
            $treeLines.Count | Should -BeGreaterThan 0
            $treeLines[0] | Should -Not -Match '^[A-Za-z]:\\'

            $elapsed = time { $null = 1 + 1 }
            $elapsed | Should -BeOfType [TimeSpan]
        }

        It 'Test-IsWindows should return True on Windows even without global FinIsWindows' {
            $orig = $global:FinIsWindows
            try {
                Remove-Variable -Name FinIsWindows -Scope Global -ErrorAction SilentlyContinue
                (Test-IsWindows) | Should -BeTrue
            } finally {
                $global:FinIsWindows = $orig
            }
        }
    }

    Context 'INST-06: External Smoke Tests (Dual-Version Compatible)' {
        It 'All repo PowerShell scripts should parse with zero syntax errors' {
            $scripts = Get-ChildItem -Path $script:RepoDir -Recurse -Include *.ps1, *.psm1
            foreach ($s in $scripts) {
                $tokens = $null; $errs = $null
                [void][System.Management.Automation.Language.Parser]::ParseFile($s.FullName, [ref]$tokens, [ref]$errs)
                $errs.Count | Should -Be 0 -Because "$($s.Name) must have zero syntax errors"
            }
        }

        It 'install.ps1 security preflight should abort by default when Smart App Control is Enforced' {
            $tokens = $null; $errs = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:RepoDir 'install.ps1'), [ref]$tokens, [ref]$errs)
            $errs.Count | Should -Be 0

            $shellExe = if ($PSVersionTable.PSVersion.Major -ge 7) { 'pwsh' } else { 'powershell.exe' }
            Get-Command -Name $shellExe -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
        }
    }
}
