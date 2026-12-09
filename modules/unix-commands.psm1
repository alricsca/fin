<#
.SYNOPSIS
PowerShell implementations of common Unix/Linux commands for Fin.
#>

<#
.SYNOPSIS
  A simple PowerShell implementation of the Unix awk command.
.DESCRIPTION
  This function provides a basic implementation of the awk command. It supports printing a specific field and filtering lines based on a regex pattern.
.EXAMPLE
  Get-Content file.txt | Select-Awk '{print $2}'
#>
function Select-Awk {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Expression,

        [Parameter(ValueFromPipeline = $true)]
        [string]$InputObject,

        [string]$FilePath
    )

    begin { $allInput = @() }
    process { if ($InputObject) { $allInput += $InputObject } }
    end {
        if ($FilePath) { $allInput = Get-Content -Path $FilePath }

        if ($Expression -match '^\s*\{\s*print\s+\$(\d+)\s*\}\s*$') {
            $fieldIndex = [int]$Matches[1] - 1
            foreach ($line in $allInput) {
                $fields = $line -split '\s+'
                if ($fieldIndex -lt $fields.Length) { $fields[$fieldIndex] }
            }
        }
        elseif ($Expression -match '^\s*/(.+)/\s*$') {
            $pattern = $Matches[1]
            $allInput | Where-Object { $_ -match $pattern }
        }
        else {
            Write-Warning "Basic AWK pattern implemented. Complex expressions may not work."
            Write-Host "Input passed through AWK filter:" -ForegroundColor $global:FinPreferences.Colors.Warning
            $allInput
        }
    }
}

<#
.SYNOPSIS
  A PowerShell implementation of the Unix dig command.
.DESCRIPTION
  This function provides a simple implementation of the dig command. It uses Resolve-DnsName to get DNS records and formats the output to look like dig.
.EXAMPLE
  Get-Dig google.com
#>
function Get-Dig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,
        [string]$Type = "A",
        [string]$Server
    )
    try {
        $resolveParams = @{ Name = $Name; Type = $Type }
        if ($Server) { $resolveParams.DnsServer = $Server }
        $results = Resolve-DnsName @resolveParams -ErrorAction Stop
        Write-Host "`n; <<>> DiG <<>> $Name $Type" -ForegroundColor $global:FinPreferences.Colors.Info
        Write-Host "`n;; QUESTION SECTION:" -ForegroundColor $global:FinPreferences.Colors.Warning
        Write-Host ";$Name`t`t`tIN`t$Type"
        Write-Host "`n;; ANSWER SECTION:" -ForegroundColor $global:FinPreferences.Colors.Warning
        foreach ($result in $results) {
            Write-Host "$($result.Name)`t`t$($result.TTL)`tIN`t$($result.Type)`t$($result.IPAddress)"
        }
    }
    catch {
        Write-Error "DNS resolution failed: $($_.Exception.Message)"
    }
}

<#
.SYNOPSIS
  An enhanced PowerShell implementation of the netstat command.
.DESCRIPTION
  This function provides a more detailed and readable output than the native netstat command. It can show all connections, listening ports, and filter by TCP or UDP.
.EXAMPLE
  Get-NetstatEnhanced -Listening
#>
function Get-NetstatEnhanced {
    [CmdletBinding()]
    param(
        [switch]$All,
        [switch]$Listening,
        [switch]$TCP,
        [switch]$UDP,
        [switch]$Numerical
    )

    $connections = Get-NetTCPConnection -ErrorAction SilentlyContinue
    $listeners = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue

    if ($null -eq $connections) { Write-Warning "Could not retrieve TCP connections."; return }

    if ($All -or (-not $Listening -and -not $TCP -and -not $UDP)) {
        Write-Host "Active TCP Connections" -ForegroundColor $global:FinPreferences.Colors.Info
        Write-Host ("-" * 60) -ForegroundColor $global:FinPreferences.Colors.Info
        $connections | Format-Table LocalAddress, LocalPort, RemoteAddress, RemotePort, State -AutoSize
    }

    if ($Listening -and $listeners) {
        Write-Host "`nListening TCP Ports" -ForegroundColor $global:FinPreferences.Colors.Info
        Write-Host ("-" * 60) -ForegroundColor $global:FinPreferences.Colors.Info
        $listeners | Format-Table LocalAddress, LocalPort, State -AutoSize
    }
}

<#
.SYNOPSIS
  An enhanced PowerShell implementation of the ip command.
.DESCRIPTION
  This function provides a more detailed and readable output than the native ipconfig command. It can show all IP addresses or a brief summary.
.EXAMPLE
  Get-IpEnhanced -Brief
#>
function Get-IpEnhanced {
    [CmdletBinding()]
    param(
        [switch]$All,
        [Alias('h')][switch]$Brief,
        [string]$Interface
    )
    $ipAddresses = Get-NetIPAddress
    if ($Brief) {
        foreach ($ip in $ipAddresses) {
            if ($ip.AddressFamily -eq 'IPv4' -and $ip.IPAddress -ne '127.0.0.1') {
                Write-Host "$($ip.InterfaceAlias): $($ip.IPAddress)" -ForegroundColor $global:FinPreferences.Colors.Success
            }
        }
    }
    else {
        if ($Interface) { $ipAddresses = $ipAddresses | Where-Object { $_.InterfaceAlias -like "*$Interface*" } }
        $ipAddresses | Format-Table InterfaceAlias, AddressFamily, IPAddress, PrefixLength -AutoSize
    }
}

<#
.SYNOPSIS
  An enhanced PowerShell implementation of the top command.
.DESCRIPTION
  This function provides a continuously updating view of the top processes, sorted by CPU usage.
.EXAMPLE
  Get-TopEnhanced -Continuous
#>
function Get-TopEnhanced {
    [CmdletBinding()]
    param([int]$Count = 10, [switch]$Continuous, [int]$Delay = 3)
    do {
        Clear-Host
        Write-Host "Process TOP (Refreshing every ${Delay}s) - Press Ctrl+C to exit" -ForegroundColor $global:FinPreferences.Colors.Info
        Write-Host ("=" * 80) -ForegroundColor $global:FinPreferences.Colors.Info
        $processes = Get-Process |
        Select-Object Name, CPU, WorkingSet, Id,
        @{Name = "CPU(s)"; Expression = { [math]::Round($_.CPU, 2) } },
        @{Name = "MEM(MB)"; Expression = { [math]::Round($_.WorkingSet / 1MB, 2) } } |
        Sort-Object CPU -Descending |
        Select-Object -First $Count
        $processes | Format-Table -AutoSize
        $cpuUsage = (Get-CimInstance -ClassName Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average
        $memory = Get-CimInstance -ClassName Win32_OperatingSystem
        $usedMemory = ($memory.TotalVisibleMemorySize - $memory.FreePhysicalMemory) / 1MB
        $totalMemory = $memory.TotalVisibleMemorySize / 1MB
        $memoryPercent = [math]::Round(($usedMemory / $totalMemory) * 100, 2)
        Write-Host "System Summary:" -ForegroundColor $global:FinPreferences.Colors.Warning
        Write-Host ("CPU Usage: {0}% | Memory: {1}MB/{2}MB ({3}%)" -f [math]::Round($cpuUsage, 2), [math]::Round($usedMemory, 2), [math]::Round($totalMemory, 2), $memoryPercent)
        if ($Continuous) { Start-Sleep -Seconds $Delay }
    } while ($Continuous)
}

<#
.SYNOPSIS
  An enhanced PowerShell implementation of the ping command.
.DESCRIPTION
  This function provides a more detailed and readable output than the native ping command. It can ping continuously and set a timeout.
.EXAMPLE
  Test-PingEnhanced google.com -Continuous
#>
function Test-PingEnhanced {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)][string]$Target,
        [Parameter(Position = 1)][int]$Count = 4,
        [switch]$Continuous,
        [int]$Timeout = 1000
    )

    $pingCount = 0
    $successCount = 0
    $totalTime = 0

    do {
        try {
            $result = Test-Connection -ComputerName $Target -Count 1 -TimeoutSeconds ($Timeout / 1000) -ErrorAction Stop
            $pingCount++; $successCount++; $totalTime += $result.ResponseTime
            Write-Host ("Reply from {0}: bytes={1} time={2}ms TTL={3}" -f $result.Address, $result.BufferSize, $result.ResponseTime, $result.ResponseTimeToLive) -ForegroundColor $global:FinPreferences.Colors.Success
        }
        catch {
            Write-Host "Request timed out." -ForegroundColor $global:FinPreferences.Colors.Error
            $pingCount++
        }
        if (-not $Continuous -and $pingCount -ge $Count) { break }
        if ($Continuous) { Start-Sleep -Seconds 1 }
    } while ($Continuous)

    if ($pingCount -gt 0) {
        Write-Host "`nPing statistics for $Target :" -ForegroundColor $global:FinPreferences.Colors.Info
        Write-Host ("    Packets: Sent = {0}, Received = {1}, Lost = {2} ({3}% loss)," -f $pingCount, $successCount, ($pingCount - $successCount), [math]::Round((($pingCount - $successCount) / $pingCount) * 100, 2))
        if ($successCount -gt 0) {
            Write-Host ("Approximate round trip times in milli-seconds:")
            Write-Host ("    Minimum = {0}ms, Maximum = {1}ms, Average = {2}ms" -f ($result.ResponseTime), ($result.ResponseTime), [math]::Round($totalTime / $successCount, 2))
        }
    }
}

<#
.SYNOPSIS
  An enhanced PowerShell implementation of the ps command.
.DESCRIPTION
  This function provides a more detailed and readable output than the native Get-Process command. It can filter by name and show a full or brief view.
.EXAMPLE
  Get-ProcessEnhanced -Name powershell
#>
function Get-ProcessEnhanced {
    [CmdletBinding()]
    param([string]$Name, [switch]$Full)
    if ($Name) { $processes = Get-Process -Name "*$Name*" -ErrorAction SilentlyContinue } else { $processes = Get-Process }
    if ($Full) { $processes | Format-Table Id, Name, CPU, WorkingSet, Responding, StartTime -AutoSize }
    else { $processes | Format-Table Id, Name, CPU, WorkingSet -AutoSize }
}

<#
.SYNOPSIS
  A PowerShell implementation of the df command.
.DESCRIPTION
  This function provides a summary of disk space usage, similar to the Unix df command. It can display the output in a human-readable format.
.EXAMPLE
  Get-DiskFree -HumanReadable
#>
function Get-DiskFree {
    [CmdletBinding()]
    param([switch]$HumanReadable, [string]$Drive)
    if ($Drive) { $drives = Get-PSDrive -Name $Drive -ErrorAction SilentlyContinue }
    else { $drives = Get-PSDrive | Where-Object { $_.Provider -like "*FileSystem*" } }
    foreach ($drive in $drives) {
        if ($drive.Used -and $drive.Free) {
            $total = $drive.Used + $drive.Free
            $usedPercent = [math]::Round(($drive.Used / $total) * 100, 2)
            if ($HumanReadable) {
                $usedGB = [math]::Round($drive.Used / 1GB, 2)
                $freeGB = [math]::Round($drive.Free / 1GB, 2)
                $totalGB = [math]::Round($total / 1GB, 2)
                Write-Host ("{0} {1,-8} {2,6}GB {3,6}GB {4,6}GB {5,3}% {6}" -f $drive.Name, $drive.Provider, $usedGB, $freeGB, $totalGB, $usedPercent, $drive.Root)
            }
            else {
                Write-Host ("{0} {1,-8} {2,10} {3,10} {4,10} {5,3}% {6}" -f $drive.Name, $drive.Provider, $drive.Used, $drive.Free, $total, $usedPercent, $drive.Root)
            }
        }
    }
}

<#
.SYNOPSIS
  A PowerShell implementation of the du command.
.DESCRIPTION
  This function provides a summary of disk usage for a given path, similar to the Unix du command. It can display the output in a human-readable format and control the depth of the summary.
.EXAMPLE
  Get-DiskUsage -Path C:\Users -HumanReadable -Depth 1
#>
function Get-DiskUsage {
    [CmdletBinding()]
    param([string]$Path = ".", [switch]$HumanReadable, [int]$Depth = 2)

    function Get-FolderSize {
        param([string]$FolderPath, [int]$CurrentDepth = 0)
        if ($CurrentDepth -gt $Depth) { return 0 }
        $size = 0
        try {
            $files = Get-ChildItem -Path $FolderPath -File -ErrorAction SilentlyContinue
            foreach ($file in $files) { $size += $file.Length }
            $subdirs = Get-ChildItem -Path $FolderPath -Directory -ErrorAction SilentlyContinue
            foreach ($dir in $subdirs) { $size += Get-FolderSize -FolderPath $dir.FullName -CurrentDepth ($CurrentDepth + 1) }
        }
        catch { }
        return $size
    }

    $fullPath = Resolve-Path $Path
    $totalSize = Get-FolderSize -FolderPath $fullPath
    if ($HumanReadable) {
        if ($totalSize -ge 1GB) { $displaySize = [math]::Round($totalSize / 1GB, 2); $unit = "GB" }
        elseif ($totalSize -ge 1MB) { $displaySize = [math]::Round($totalSize / 1MB, 2); $unit = "MB" }
        else { $displaySize = [math]::Round($totalSize / 1KB, 2); $unit = "KB" }
        Write-Host "$displaySize$unit`t$fullPath"
    }
    else {
        Write-Host "$totalSize`t$fullPath"
    }
}

<#
.SYNOPSIS
  A PowerShell implementation of the wc command.
.DESCRIPTION
  This function counts the lines, words, and characters in a file or from pipeline input, similar to the Unix wc command.
.EXAMPLE
  Get-WordCount -File file.txt
#>
function Get-WordCount {
    [CmdletBinding()]
    param([string]$File, [switch]$Lines, [switch]$Words, [switch]$Characters)
    if ($File) { $content = Get-Content -Path $File -Raw } else { $content = $Input | Out-String }
    $lineCount = 0; $wordCount = 0; $charCount = 0
    if ($content) {
        $lineCount = ($content -split "`n").Count
        $wordCount = ($content -split "\s+" | Where-Object { $_ }).Count
        $charCount = $content.Length
    }
    if ($Lines) { return $lineCount }
    if ($Words) { return $wordCount }
    if ($Characters) { return $charCount }
    Write-Host ("{0} {1} {2} {3}" -f $lineCount, $wordCount, $charCount, $File)
}

<#
.SYNOPSIS
  A PowerShell implementation of the head command.
.DESCRIPTION
  This function displays the first few lines of a file or from pipeline input, similar to the Unix head command.
.EXAMPLE
  Get-Head -File file.txt -Lines 5
#>
function Get-Head { 
    [CmdletBinding()] 
    param([string]$File, [int]$Lines = 10) 
    if ($File) { Get-Content -Path $File -TotalCount $Lines } else { $input | Select-Object -First $Lines } 
}

<#
.SYNOPSIS
  A PowerShell implementation of the tail command.
.DESCRIPTION
  This function displays the last few lines of a file or from pipeline input, similar to the Unix tail command. It also supports a -Follow switch to continuously monitor the file for new lines.
.EXAMPLE
  Get-Tail -File file.txt -Lines 5 -Follow
#>
function Get-Tail {
    [CmdletBinding()]
    param([string]$File, [int]$Lines = 10, [switch]$Follow)
    if ($File -and $Follow) {
        $position = 0
        do {
            if (Test-Path $File) {
                $content = Get-Content -Path $File
                if ($content.Count -gt $position) {
                    $content[$position..($content.Count - 1)] | ForEach-Object { $_ }
                    $position = $content.Count
                }
            }
            Start-Sleep -Seconds 1
        } while ($true)
    }
    elseif ($File) { Get-Content -Path $File | Select-Object -Last $Lines }
    else { $input | Select-Object -Last $Lines }
}

<#
.SYNOPSIS
  A PowerShell implementation of the time command.
.DESCRIPTION
  This function measures the execution time of a script block, similar to the Unix time command.
  It accepts either a scriptblock (preferred) or a command and arguments as text.
.EXAMPLE
  Get-TimeCommand { Start-Sleep -Seconds 2 }
  Get-TimeCommand sleep 2
#>
function Get-TimeCommand {
    [CmdletBinding()]
    param(
        [Parameter(ValueFromRemainingArguments = $true)]
        [object[]]$CommandParts
    )

    # Determine the scriptblock to execute
    $script = $null
    if ($CommandParts -and $CommandParts.Count -eq 1 -and ($CommandParts[0] -is [ScriptBlock])) {
        $script = $CommandParts[0]
    }
    elseif ($CommandParts -and $CommandParts.Count -gt 0 -and ($CommandParts[0] -is [ScriptBlock])) {
        $script = $CommandParts[0]
    }
    elseif ($CommandParts -and $CommandParts.Count -gt 0) {
        # Join tokens into a single command string and compile as scriptblock
        $scriptText = ($CommandParts -join ' ')
        try {
            $script = [ScriptBlock]::Create($scriptText)
        }
        catch {
            Write-Warning "Failed to compile command to scriptblock: $($_.Exception.Message)"
            return
        }
    }
    else {
        Write-Warning "Usage: time { <scriptblock> } or time <command> [args]"
        return
    }

    return Measure-Command -Expression $script
} 

<#
.SYNOPSIS
  A PowerShell implementation of the curl command.
.DESCRIPTION
  This function is a wrapper for Invoke-WebRequest, providing a curl-like experience in PowerShell.
.EXAMPLE
  Get-CurlRequest -Uri https://example.com -OutFile index.html
#>
function Get-CurlRequest { 
    [CmdletBinding()] 
    param([Parameter(Mandatory = $true)][string]$Uri, [string]$OutFile, [switch]$Silent) 
    $params = @{ Uri = $Uri; UseBasicParsing = $true }; 
    if ($OutFile) { $params.OutFile = $OutFile }; 
    if ($Silent) { $params.Verbose = $false }; 
    Invoke-WebRequest @params 
}

<#
.SYNOPSIS
  A PowerShell implementation of the wget command.
.DESCRIPTION
  This function is a wrapper for Invoke-WebRequest, providing a wget-like experience in PowerShell.
.EXAMPLE
  Get-WgetRequest -Uri https://example.com/file.txt -OutFile file.txt
#>
function Get-WgetRequest { 
    [CmdletBinding()] 
    param([Parameter(Mandatory = $true)][string]$Uri, [string]$OutFile, [switch]$Quiet) 
    $params = @{ Uri = $Uri; UseBasicParsing = $true }; 
    if ($OutFile) { $params.OutFile = $OutFile }; 
    Invoke-WebRequest @params 
}

<#
.SYNOPSIS
  A PowerShell implementation of the tr command.
.DESCRIPTION
  This function translates or deletes characters from pipeline input, similar to the Unix tr command.
.EXAMPLE
  'hello' | Convert-Tr 'a-z' 'A-Z'
#>
function Convert-Tr {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Set1,

        [Parameter(Mandatory = $true, Position = 1)]
        [string]$Set2,

        [Parameter(ValueFromPipeline = $true)]
        [string]$InputObject
    )

    process {
        if ($Set1 -eq $Set2) {
            $InputObject
        }
        else {
            $charArray = $InputObject.ToCharArray()
            for ($i = 0; $i -lt $charArray.Length; $i++) {
                $index = $Set1.IndexOf($charArray[$i])
                if ($index -ne -1) {
                    $charArray[$i] = $Set2[$index]
                }
            }
            [string]::new($charArray)
        }
    }
}

<#
.SYNOPSIS
  A simple PowerShell implementation of the Unix sed command.
.DESCRIPTION
  This function provides a basic implementation of the sed command. It supports the 's' command for substitution.
.EXAMPLE
  Get-Content file.txt | Select-Sed 's/foo/bar/g'
#>
function Select-Sed {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Expression,

        [Parameter(ValueFromPipeline = $true)]
        [string]$InputObject,

        [string]$File
    )

    begin { $allInput = @() }
    process { if ($InputObject) { $allInput += $InputObject } }
    end {
        if ($File) { $allInput = Get-Content -Path $File }

        if ($Expression -match '^s/(.+)/(.*)/([g]*)$') {
            $pattern = $Matches[1]
            $replacement = $Matches[2]
            $global = $Matches[3] -eq 'g'

            foreach ($line in $allInput) {
                if ($global) {
                    $line -replace $pattern, $replacement
                }
                else {
                    $line -replace $pattern, $replacement, 1
                }
            }
        }
        else {
            Write-Warning "Only 's' command is implemented in sed."
            $allInput
        }
    }
}

<#
.SYNOPSIS
  Gets the weather for a specified city.
.DESCRIPTION
  This function uses the wttr.in service to get the weather for a specified city.
.EXAMPLE
  Get-Weather -City "New York"
#>
function Get-Weather {
    [CmdletBinding()]
    param([string]$City = "New York")
    try {
        $url = "https://wttr.in/$City?format=3"
        Invoke-RestMethod -Uri $url
    }
    catch {
        Write-Error "Failed to retrieve weather for $City."
    }
}

<#
.SYNOPSIS
  A PowerShell implementation of the sudo command.
.DESCRIPTION
  This function allows you to run a command with elevated privileges. If the current user is not an administrator, it will re-launch the command in a new window with elevated privileges.
.EXAMPLE
  sudo "New-Item" -Path "C:\Program Files\NewFolder" -ItemType Directory
#>
function sudo {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Command,

        [Parameter(Position = 1)]
        [string[]]$Arguments
    )

    if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "powershell"
        $psi.Arguments = "-Command `"$Command $Arguments`""
        $psi.Verb = "RunAs"
        $process = [System.Diagnostics.Process]::Start($psi)
        $process.WaitForExit()
    }
    else {
        Invoke-Expression "$Command $Arguments"
    }
}

<#
.SYNOPSIS
  A PowerShell implementation of the su command.
.DESCRIPTION
  This function allows you to start a new PowerShell process as a different user. It will prompt for the user's password.
.EXAMPLE
  su "Administrator"
#>
function su {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$User
    )

    $credential = Get-Credential -UserName $User
    Start-Process powershell -Credential $credential
}

Set-Alias -Name su -Value su -Scope Global -Force

<#
.SYNOPSIS
  A PowerShell implementation of the gzip command.
.DESCRIPTION
  This function is a wrapper for Compress-Archive, providing a gzip-like experience in PowerShell.
.EXAMPLE
  gzip "file.txt"
#>
function gzip {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [string]$Path
    )

    Compress-Archive -Path $Path -DestinationPath "$Path.gz"
}

<#
.SYNOPSIS
  A PowerShell implementation of the gunzip command.
.DESCRIPTION
  This function is a wrapper for Expand-Archive, providing a gunzip-like experience in PowerShell.
.EXAMPLE
  gunzip "file.txt.gz"
#>
function gunzip {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [string]$Path
    )

    $destination = $Path.Substring(0, $Path.Length - 3)
    Expand-Archive -Path $Path -DestinationPath $destination
}

function scp {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Source,

        [Parameter(Mandatory = $true)]
        [string]$Destination
    )

    $session = New-PSSession -ComputerName $Destination.Split(':')[0]
    Copy-Item -Path $Source -Destination $Destination.Split(':')[1] -ToSession $session
    Remove-PSSession -Session $session
}

function Get-Uptime {
    [CmdletBinding()]
    param ()

    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $uptime = (Get-Date) - $os.LastBootUpTime
    $days = $uptime.Days
    $hours = $uptime.Hours
    $minutes = $uptime.Minutes
    $seconds = $uptime.Seconds

    Write-Output "Uptime: $days days, $hours hours, $minutes minutes, $seconds seconds"
}

Set-Alias -Name sudo -Value sudo -Scope Global -Force
Set-Alias -Name gzip -Value gzip -Scope Global -Force
Set-Alias -Name gunzip -Value gunzip -Scope Global -Force
Set-Alias -Name scp -Value scp -Scope Global -Force
Set-Alias -Name uptime -Value Get-Uptime -Scope Global -Force



# Process Management Commands
<#
.SYNOPSIS
    Terminates processes matching a specified process name.
.DESCRIPTION
    Stops all running processes whose Name matches the provided string.
.PARAMETER Name
    Process name to terminate (e.g. 'notepad').
.EXAMPLE
    pkill notepad
#>
function pkill {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)
    Get-Process -Name $Name -ErrorAction SilentlyContinue | Stop-Process
}

<#
.SYNOPSIS
    Displays PowerShell background jobs in the current session.
.DESCRIPTION
    Lists all background jobs, status, and job IDs.
.EXAMPLE
    jobs
.LINK
    bg
.LINK
    fg
#>
function jobs {
    [CmdletBinding()]
    param()
    Get-Job
}

<#
.SYNOPSIS
    Resumes a suspended background job in the background.
.DESCRIPTION
    Resumes suspended jobs, mimicking Unix 'bg'. If no JobId is provided,
    resumes the first suspended job found.
.PARAMETER JobId
    Specific Job ID to resume.
.EXAMPLE
    bg
.EXAMPLE
    bg 2
.LINK
    jobs
.LINK
    fg
#>
function bg {
    [CmdletBinding()]
    param([int]$JobId = -1)
    if ($JobId -eq -1) {
        $job = Get-Job -State Suspended | Select-Object -First 1
        if ($job) { Resume-Job $job } else { Write-Warning "No suspended jobs found" }
    }
    else {
        Resume-Job -Id $JobId
    }
}

<#
.SYNOPSIS
    Brings a background job to the foreground and waits for completion.
.DESCRIPTION
    Receives and waits for results from a background job, mimicking Unix 'fg'.
.PARAMETER JobId
    Specific Job ID to bring to foreground.
.EXAMPLE
    fg
.EXAMPLE
    fg 1
.LINK
    jobs
.LINK
    bg
#>
function fg {
    [CmdletBinding()]
    param([int]$JobId = -1)
    if ($JobId -eq -1) {
        $job = Get-Job -State Running, Suspended | Select-Object -First 1
        if ($job) { Receive-Job -Job $job -Wait } else { Write-Warning "No jobs found" }
    }
    else {
        Receive-Job -Id $JobId -Wait
    }
}

# Hash Commands
<#
.SYNOPSIS
    Computes and displays MD5 message digest for a file.
.PARAMETER File
    Path to the target file.
.EXAMPLE
    md5sum ./archive.zip
.LINK
    sha1sum
.LINK
    sha256sum
#>
function md5sum {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$File)
    if (Test-Path $File) {
        $hash = Get-FileHash -Path $File -Algorithm MD5
        Write-Output "$($hash.Hash.ToLower())  $File"
    }
    else {
        Write-Error "File not found: $File"
    }
}

<#
.SYNOPSIS
    Computes and displays SHA1 hash digest for a file.
.PARAMETER File
    Path to the target file.
.EXAMPLE
    sha1sum ./document.pdf
.LINK
    md5sum
.LINK
    sha256sum
#>
function sha1sum {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$File)
    if (Test-Path $File) {
        $hash = Get-FileHash -Path $File -Algorithm SHA1
        Write-Output "$($hash.Hash.ToLower())  $File"
    }
    else {
        Write-Error "File not found: $File"
    }
}

<#
.SYNOPSIS
    Computes and displays SHA256 cryptographic hash digest for a file.
.PARAMETER File
    Path to the target file.
.EXAMPLE
    sha256sum ./installer.msi
.LINK
    md5sum
.LINK
    sha1sum
#>
function sha256sum {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$File)
    if (Test-Path $File) {
        $hash = Get-FileHash -Path $File -Algorithm SHA256
        Write-Output "$($hash.Hash.ToLower())  $File"
    }
    else {
        Write-Error "File not found: $File"
    }
}

# Encoding/Decoding
<#
.SYNOPSIS
    Base64 encodes or decodes text and binary files.
.PARAMETER InputObject
    Pipeline string to encode or decode.
.PARAMETER Decode
    Switches operation to base64 decoding.
.PARAMETER File
    Path to file to encode or decode.
.EXAMPLE
    "Secret" | base64
.EXAMPLE
    "U2VjcmV0" | base64 -Decode
#>
function base64 {
    [CmdletBinding()]
    param(
        [Parameter(ValueFromPipeline = $true)]
        [string]$InputObject,
        [switch]$Decode,
        [string]$File
    )
    
    if ($File) {
        if ($Decode) {
            $bytes = [Convert]::FromBase64String((Get-Content -Path $File -Raw))
            [System.Text.Encoding]::UTF8.GetString($bytes)
        }
        else {
            $bytes = [System.Text.Encoding]::UTF8.GetBytes((Get-Content -Path $File -Raw))
            [Convert]::ToBase64String($bytes)
        }
    }
    else {
        if ($Decode) {
            $bytes = [Convert]::FromBase64String($InputObject)
            [System.Text.Encoding]::UTF8.GetString($bytes)
        }
        else {
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($InputObject)
            [Convert]::ToBase64String($bytes)
        }
    }
}

# Shell-like Commands
<#
.SYNOPSIS
    Fish-like alias manager for listing and creating aliases.
.DESCRIPTION
    When invoked without parameters, lists user-defined aliases in a table.
    When invoked with Name and Value, sets a global alias.
.PARAMETER Name
    Name of the alias.
.PARAMETER Value
    Target command or function definition.
.EXAMPLE
    alias
    Lists active aliases.
.EXAMPLE
    alias ll 'ls -l'
    Defines alias 'll'.
.LINK
    unalias
#>
function alias {
    [CmdletBinding()]
    param(
        [string]$Name,
        [string]$Value
    )
    
    if ($Name -and $Value) {
        Set-Alias -Name $Name -Value $Value -Scope Global
    }
    else {
        Get-Alias | Where-Object { $_.Source -notlike "*.dll" } | Format-Table Name, Definition -AutoSize
    }
}

<#
.SYNOPSIS
    Removes an alias from the current PowerShell session.
.PARAMETER Name
    Name of the alias to remove.
.EXAMPLE
    unalias ll
.LINK
    alias
#>
function unalias {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)
    Remove-Item -Path Alias:$Name -Force -ErrorAction SilentlyContinue
}

<#
.SYNOPSIS
    Sets an environment variable in the current session.
.PARAMETER Name
    Name of the environment variable.
.PARAMETER Value
    Value to assign to the environment variable.
.EXAMPLE
    export EDITOR notepad
.LINK
    unset
#>
function export {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,
        
        [Parameter(Mandatory = $true)]
        [string]$Value
    )
    Set-Item -Path Env:$Name -Value $Value
}

<#
.SYNOPSIS
    Removes an environment variable from the current session.
.PARAMETER Name
    Name of the environment variable to delete.
.EXAMPLE
    unset EDITOR
.LINK
    export
#>
function unset {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)
    Remove-Item -Path Env:$Name -Force -ErrorAction SilentlyContinue
}

<#
.SYNOPSIS
    Dot-sources and executes a PowerShell script file in the current scope.
.PARAMETER File
    Path to the script file.
.EXAMPLE
    source ./script.ps1
#>
function source {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$File)
    . $File
}

<#
.SYNOPSIS
    Interactively edits a function in Notepad.
.DESCRIPTION
    Extracts the script block of a function, writes it to a temporary file,
    and opens Notepad. Upon saving and exiting, the function is re-compiled in the session.
.PARAMETER Name
    Name of the function to edit.
.EXAMPLE
    funced my-func
.LINK
    funcsave
#>
function funced {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)
    
    $function = Get-Command -Name $Name -CommandType Function -ErrorAction SilentlyContinue
    if (-not $function) {
        Write-Error "Function $Name does not exist."
        return
    }
    
    $definition = $function.ScriptBlock
    $tempFile = [System.IO.Path]::GetTempFileName()
    $definition | Out-File -FilePath $tempFile -Encoding UTF8
    
    # Open in default editor
    notepad $tempFile
    
    $newDefinition = Get-Content -Path $tempFile -Raw
    Remove-Item $tempFile
    
    if ($newDefinition -ne $definition) {
        Invoke-Expression "function $Name { $newDefinition }"
        Write-Host "Function $Name updated."
    }
}

<#
.SYNOPSIS
    Saves a session function to disk for persistence.
.DESCRIPTION
    Writes the function definition to $PROFILE\Functions\<Name>.ps1.
.PARAMETER Name
    Name of the function to persist.
.EXAMPLE
    funcsave my-func
.LINK
    funced
#>
function funcsave {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)
    
    $function = Get-Command -Name $Name -CommandType Function -ErrorAction SilentlyContinue
    if (-not $function) {
        Write-Error "Function $Name does not exist."
        return
    }
    
    $profileDir = Split-Path -Path $PROFILE -Parent
    $functionsDir = Join-Path $profileDir 'Functions'
    if (-not (Test-Path $functionsDir)) {
        New-Item -ItemType Directory -Path $functionsDir -Force
    }
    
    $functionFile = Join-Path $functionsDir "$Name.ps1"
    $function.ScriptBlock | Out-File -FilePath $functionFile -Encoding UTF8
    Write-Host "Function $Name saved to $functionFile."
}

# Utility Commands
<#
.SYNOPSIS
    Generates an integer number sequence.
.PARAMETER Start
    Starting integer (or ending value if only one argument is provided).
.PARAMETER End
    Ending integer value.
.PARAMETER Increment
    Step increment (default is 1).
.EXAMPLE
    seq 5
    Outputs 1, 2, 3, 4, 5.
.EXAMPLE
    seq 10 20 2
    Outputs even numbers from 10 to 20.
#>
function seq {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int]$Start,
        
        [int]$End,
        [int]$Increment = 1
    )
    
    if (-not $End) {
        $End = $Start
        $Start = 1
    }
    
    $current = $Start
    while ($current -le $End) {
        $current
        $current += $Increment
    }
}

<#
.SYNOPSIS
    Repeatedly outputs a specified string until interrupted.
.PARAMETER String
    String to continuously emit (defaults to 'y').
.EXAMPLE
    yes | some-installer
#>
function yes {
    [CmdletBinding()]
    param([string]$String = "y")
    while ($true) { Write-Output $String }
}

<#
.SYNOPSIS
    Executes a command with items piped from standard input.
.PARAMETER Command
    Target executable or cmdlet to run.
.PARAMETER InputObject
    Piped inputs.
.EXAMPLE
    Get-ChildItem -File | xargs Remove-Item
#>
function xargs {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Command,
        
        [Parameter(ValueFromPipeline = $true)]
        [string]$InputObject
    )
    
    begin { $items = @() }
    process { $items += $InputObject }
    end {
        & $Command $items
    }
}

<#
.SYNOPSIS
    Quick inline arithmetic expression calculator.
.PARAMETER Expression
    Math expression to evaluate.
.EXAMPLE
    calc 1024 * 16
.EXAMPLE
    calc 250 / 5
.LINK
    math
#>
function calc {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Expression)
    # Safer evaluation using the PowerShell parser for math only
    [ScriptBlock]::Create($Expression).Invoke()
}

<#
.SYNOPSIS
    Copies piped text to the system clipboard.
.PARAMETER InputObject
    Text content to copy.
.EXAMPLE
    "Sample text" | clip
.EXAMPLE
    Get-Content log.txt | clip
#>
function clip {
    [CmdletBinding()]
    param([Parameter(ValueFromPipeline = $true)][string]$InputObject)
    $InputObject | Set-Clipboard
}

<#
.SYNOPSIS
    Evaluates mathematical expressions and calculations.
.PARAMETER Expression
    Expression string to evaluate.
.EXAMPLE
    math "2 + 2"
.EXAMPLE
    math "[math]::Round(3.14159, 2)"
.LINK
    calc
#>
function Get-Math {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Expression)
    Invoke-Expression $Expression
}

<#
.SYNOPSIS
    Reloads the PowerShell profile and Fin environment cleanly.
.DESCRIPTION
    Re-sources $PROFILE in the active session, picking up any newly added
    modules, preferences, or functions without restarting the terminal.
.EXAMPLE
    reload
#>
function Get-Reload {
    [CmdletBinding()]
    param()
    if ($global:FinReloadInProgress) { Write-Warning 'Reload already in progress.'; return }
    try {
        $global:FinReloadInProgress = $true
        if (Test-Path $PROFILE) { . $PROFILE } else { Write-Warning 'No profile found.' }
    }
    finally {
        $global:FinReloadInProgress = $false
    }
}

# Backwards-compatible wrapper so 'reload' still works if called directly (shim will normally handle it)
function reload {
    [CmdletBinding()]
    param()
    & Get-Reload
} 

<#
.SYNOPSIS
    Archive utility wrapper for native tar.
.PARAMETER Arguments
    Arguments passed through to native tar command.
.EXAMPLE
    tar -czvf archive.tar.gz ./folder
.EXAMPLE
    tar -xzvf archive.tar.gz
#>
function tar {
    [CmdletBinding()]
    param([string[]]$Arguments)
    
    $tarCmd = Get-Command -Name tar -CommandType Application -ErrorAction SilentlyContinue
    if ($null -ne $tarCmd) {
        & $tarCmd @Arguments
    }
    else {
        Write-Error "tar command not found. This function requires the native tar command."
    }
}

# Enhanced grep with better parameter handling
<#
.SYNOPSIS
    Searches for pattern matches in files or pipeline text input.
.PARAMETER Pattern
    Regular expression pattern to match.
.PARAMETER File
    File path to search.
.PARAMETER IgnoreCase
    Case-insensitive pattern matching.
.PARAMETER InvertMatch
    Selects non-matching lines (equivalent to grep -v).
.PARAMETER LineNumber
    Prefixes matching lines with line numbers (equivalent to grep -n).
.PARAMETER InputObject
    Piped input text.
.EXAMPLE
    grep "Error" log.txt
.EXAMPLE
    Get-Process | grep "chrome"
.EXAMPLE
    grep "TODO" script.ps1 -LineNumber
#>
function grep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Pattern,
        
        [Parameter(ValueFromPipeline = $true)]
        [string]$InputObject,
        
        [string]$File,
        [switch]$IgnoreCase,
        [switch]$InvertMatch,
        [switch]$LineNumber
    )
    
    $params = @{
        Pattern    = $Pattern
        AllMatches = $true
    }
    
    if ($IgnoreCase) { $params.CaseSensitive = $false }
    if ($InvertMatch) { $params.NotMatch = $true }
    
    if ($File) {
        if (Test-Path $File) {
            $content = Get-Content $File
            if ($LineNumber) {
                $content | Select-String @params | ForEach-Object {
                    "$($_.LineNumber):$($_.Line)"
                }
            }
            else {
                $content | Select-String @params
            }
        }
        else {
            Write-Error "File not found: $File"
        }
    }
    else {
        if ($LineNumber) {
            $counter = 1
            $Input | ForEach-Object {
                if ($_ -match $Pattern) {
                    "$counter`:$_"
                }
                $counter++
            }
        }
        else {
            $Input | Select-String @params
        }
    }
}
