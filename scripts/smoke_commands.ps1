# Smoke test for Fin commands - runs in a clean PowerShell process
# Usage: pwsh -NoProfile -ExecutionPolicy Bypass -File .\scripts\smoke_commands.ps1

$root = Get-Location
$tests = @(
    @{ Name = 'lscpu'; Cmd = 'lscpu -Raw' },
    @{ Name = 'lsmem'; Cmd = 'lsmem -Summary' },
    @{ Name = 'lsusb'; Cmd = 'lsusb -Tree' },
    @{ Name = 'lspci'; Cmd = 'lspci -Raw' },
    @{ Name = 'time'; Cmd = 'time { Start-Sleep -Seconds 1 }' },
    @{ Name = 'sysinfo'; Cmd = 'sysinfo -Summary' },
    @{ Name = 'ls'; Cmd = 'ls' },
    @{ Name = 'dig'; Cmd = 'dig google.com' },
    @{ Name = 'netstat'; Cmd = 'netstat'; Timeout = 120 },
    @{ Name = 'ip'; Cmd = 'ip -h' },
    @{ Name = 'top'; Cmd = 'top 1' },
    @{ Name = 'ping'; Cmd = 'ping google.com -Count 1' },
    @{ Name = 'ps'; Cmd = 'ps' },
    @{ Name = 'df'; Cmd = 'df' },
    @{ Name = 'du'; Cmd = 'du .' },
    @{ Name = 'wc'; Cmd = 'wc -Lines' },
    @{ Name = 'head'; Cmd = 'head fin.ps1' },
    @{ Name = 'tail'; Cmd = 'tail fin.ps1' },
    @{ Name = 'weather'; Cmd = 'weather "London"' },
    @{ Name = 'math'; Cmd = 'math "1+2"' },
    @{ Name = 'reload'; Cmd = 'reload' },
    @{ Name = 'man_fin'; Cmd = 'Get-Help fin -Full | Out-String' },
    @{ Name = 'man_pwsh'; Cmd = 'man pwsh' }
)

$results = @()
foreach ($t in $tests) {
    Write-Host "Testing: $($t.Name) -> $($t.Cmd)" -ForegroundColor Cyan
    $job = Start-Job -ScriptBlock {
        param($rootPath, $Command)
        try {
            Set-Location $rootPath
        } catch {}
        # Try to load local fin if available
        if (Test-Path (Join-Path $rootPath 'fin.ps1')) {
            try { . (Join-Path $rootPath 'fin.ps1') } catch { }
        }
        try {
            $out = Invoke-Expression $Command 2>&1 | ForEach-Object { $_ }
            $obj = [PSCustomObject]@{ Passed = $true; Output = $out -join "`n"; Error = $null }
            return $obj
        } catch {
            $obj = [PSCustomObject]@{ Passed = $false; Output = $null; Error = $_.Exception.Message }
            return $obj
        }
    } -ArgumentList $root.Path, $t.Cmd

    if ($t.Timeout) {
        $timeout = $t.Timeout
    } else {
        $timeout = 10
    }
    $done = Wait-Job -Job $job -Timeout $timeout
    if (-not $done) {
        Stop-Job $job -ErrorAction SilentlyContinue
        Write-Host "  -> TIMEOUT (after $timeout s)" -ForegroundColor Yellow
        $results += [PSCustomObject]@{ Name = $t.Name; Cmd = $t.Cmd; Passed = $false; Output = $null; Error = 'Timeout' }
        continue
    }

    $res = Receive-Job $job -ErrorAction SilentlyContinue
    if ($res -and $res.Passed) {
        Write-Host "  -> OK" -ForegroundColor Green
        $results += [PSCustomObject]@{ Name = $t.Name; Cmd = $t.Cmd; Passed = $true; Output = $res.Output; Error = $null }
    } else {
        Write-Host "  -> FAIL: $($res.Error)" -ForegroundColor Red
        $results += [PSCustomObject]@{ Name = $t.Name; Cmd = $t.Cmd; Passed = $false; Output = $res.Output; Error = $res.Error }
    }

    Remove-Job $job -Force -ErrorAction SilentlyContinue
}

# Summary
$failed = $results | Where-Object { -not $_.Passed }
Write-Host "`nTest Summary:`n" -ForegroundColor Cyan
$results | Format-Table Name, Passed, Error -AutoSize

if ($failed.Count -gt 0) {
    Write-Host "`nFailures: $($failed.Count)" -ForegroundColor Red
    $failed | Format-Table -AutoSize
    exit 1
} else {
    Write-Host "`nAll smoke tests passed." -ForegroundColor Green
    exit 0
}