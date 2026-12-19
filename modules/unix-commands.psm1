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

    $showTcp = $All -or $TCP -or (-not $UDP)
    $showUdp = $All -or $UDP

    if ($showTcp) {
        if ($Listening -and -not $All) {
            $listeners = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue
            if ($null -eq $listeners) {
                Write-Warning "Could not retrieve listening TCP ports."
            } else {
                Write-Host "`nListening TCP Ports" -ForegroundColor $global:FinPreferences.Colors.Info
                Write-Host ("-" * 60) -ForegroundColor $global:FinPreferences.Colors.Info
                $listeners | Format-Table LocalAddress, LocalPort, State, OwningProcess -AutoSize
            }
        } else {
            $connections = Get-NetTCPConnection -ErrorAction SilentlyContinue
            if ($null -eq $connections) {
                Write-Warning "Could not retrieve TCP connections."
            } else {
                Write-Host "Active TCP Connections" -ForegroundColor $global:FinPreferences.Colors.Info
                Write-Host ("-" * 60) -ForegroundColor $global:FinPreferences.Colors.Info
                $connections | Format-Table LocalAddress, LocalPort, RemoteAddress, RemotePort, State, OwningProcess -AutoSize
            }
            if ($Listening) {
                $listeners = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue
                if ($listeners) {
                    Write-Host "`nListening TCP Ports" -ForegroundColor $global:FinPreferences.Colors.Info
                    Write-Host ("-" * 60) -ForegroundColor $global:FinPreferences.Colors.Info
                    $listeners | Format-Table LocalAddress, LocalPort, State, OwningProcess -AutoSize
                }
            }
        }
    }

    if ($showUdp) {
        $udpEndpoints = Get-NetUDPEndpoint -ErrorAction SilentlyContinue
        if ($null -eq $udpEndpoints) {
            Write-Warning "Could not retrieve UDP endpoints."
        } else {
            Write-Host "`nUDP Endpoints" -ForegroundColor $global:FinPreferences.Colors.Info
            Write-Host ("-" * 60) -ForegroundColor $global:FinPreferences.Colors.Info
            $udpEndpoints | Format-Table LocalAddress, LocalPort, OwningProcess -AutoSize
        }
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
        # Win32_OperatingSystem reports memory in kilobytes (KB), so divide by 1KB to get MB
        $usedMemory = ($memory.TotalVisibleMemorySize - $memory.FreePhysicalMemory) / 1KB
        $totalMemory = $memory.TotalVisibleMemorySize / 1KB
        $memoryPercent = if ($totalMemory -gt 0) { [math]::Round(($usedMemory / $totalMemory) * 100, 2) } else { 0 }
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
    $minTime = $null
    $maxTime = $null

    do {
        try {
            if ($PSVersionTable.PSVersion.Major -ge 7) {
                $timeoutSec = [math]::Max(1, [int][math]::Ceiling($Timeout / 1000))
                $result = Test-Connection -TargetName $Target -Count 1 -TimeoutSeconds $timeoutSec -ErrorAction Stop | Select-Object -First 1
                $replyAddr = if ($result.Address) { $result.Address } else { $Target }
                $replyBytes = if ($result.Buffer) { $result.Buffer.Length } else { 32 }
                $replyMs = [int]$result.Latency
                $replyTtl = if ($result.Options) { $result.Options.Ttl } else { 'N/A' }
            } else {
                $result = Test-Connection -ComputerName $Target -Count 1 -ErrorAction Stop | Select-Object -First 1
                $replyAddr = if ($result.ProtocolAddress) { $result.ProtocolAddress } else { $result.Address }
                $replyBytes = $result.BufferSize
                $replyMs = [int]$result.ResponseTime
                $replyTtl = $result.ResponseTimeToLive
            }

            $pingCount++
            $successCount++
            $totalTime += $replyMs
            if ($null -eq $minTime -or $replyMs -lt $minTime) { $minTime = $replyMs }
            if ($null -eq $maxTime -or $replyMs -gt $maxTime) { $maxTime = $replyMs }
            Write-Host ("Reply from {0}: bytes={1} time={2}ms TTL={3}" -f $replyAddr, $replyBytes, $replyMs, $replyTtl) -ForegroundColor $global:FinPreferences.Colors.Success
        }
        catch {
            Write-Host "Request timed out." -ForegroundColor $global:FinPreferences.Colors.Error
            $pingCount++
        }

        if (-not $Continuous -and $pingCount -ge $Count) { break }
        if ($Continuous -or $pingCount -lt $Count) { Start-Sleep -Seconds 1 }
    } while ($Continuous -or ($pingCount -lt $Count))

    if ($pingCount -gt 0) {
        Write-Host "`nPing statistics for $Target :" -ForegroundColor $global:FinPreferences.Colors.Info
        Write-Host ("    Packets: Sent = {0}, Received = {1}, Lost = {2} ({3}% loss)," -f $pingCount, $successCount, ($pingCount - $successCount), [math]::Round((($pingCount - $successCount) / $pingCount) * 100, 2))
        if ($successCount -gt 0) {
            Write-Host ("Approximate round trip times in milli-seconds:")
            Write-Host ("    Minimum = {0}ms, Maximum = {1}ms, Average = {2}ms" -f $minTime, $maxTime, [math]::Round($totalTime / $successCount, 2))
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
    param(
        [Parameter(Position = 0)]
        [string]$File,
        [Parameter(ValueFromPipeline = $true)]
        [object]$InputObject,
        [Alias('l')][switch]$Lines,
        [Alias('w')][switch]$Words,
        [Alias('c','m')][switch]$Characters
    )
    begin {
        $pipedItems = [System.Collections.Generic.List[string]]::new()
    }
    process {
        if ($PSBoundParameters.ContainsKey('InputObject') -and $null -ne $InputObject) {
            $pipedItems.Add([string]$InputObject)
        }
    }
    end {
        if ($File) {
            $content = Get-Content -Path $File -Raw -ErrorAction Stop
            $lineCount = if ([string]::IsNullOrEmpty($content)) { 0 } else { @(($content -replace "\r?\n$", "") -split "\r?\n").Count }
        } else {
            $lineCount = $pipedItems.Count
            $content = $pipedItems -join "`n"
        }

        $wordCount = 0
        $charCount = 0
        if ($content) {
            $wordCount = @($content -split "\s+" | Where-Object { $_ }).Count
            $charCount = $content.Length
        }
        if ($Lines) { return $lineCount }
        if ($Words) { return $wordCount }
        if ($Characters) { return $charCount }
        Write-Host ("{0} {1} {2} {3}" -f $lineCount, $wordCount, $charCount, $File)
    }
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
    param(
        [Parameter(Position = 0)]
        [string]$File,
        [Parameter(Position = 1)]
        [int]$Lines = 10,
        [Parameter(ValueFromPipeline = $true)]
        [object]$InputObject
    )
    begin {
        $emitted = 0
    }
    process {
        if (-not $File -and $PSBoundParameters.ContainsKey('InputObject')) {
            if ($emitted -lt $Lines) {
                $emitted++
                $InputObject
            }
        }
    }
    end {
        if ($File) {
            Get-Content -Path $File -TotalCount $Lines
        }
    }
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
    param(
        [Parameter(Position = 0)]
        [string]$File,
        [Parameter(Position = 1)]
        [int]$Lines = 10,
        [Alias('f')]
        [switch]$Follow,
        [Parameter(ValueFromPipeline = $true)]
        [object]$InputObject
    )
    begin {
        $buffer = [System.Collections.Generic.List[object]]::new()
    }
    process {
        if (-not $File -and $PSBoundParameters.ContainsKey('InputObject')) {
            $buffer.Add($InputObject)
        }
    }
    end {
        if ($File -and $Follow) {
            Get-Content -Path $File -Tail $Lines -Wait
        } elseif ($File) {
            Get-Content -Path $File -Tail $Lines
        } else {
            $buffer | Select-Object -Last $Lines
        }
    }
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
function Expand-TrCharSet {
    param([string]$Set)
    if ([string]::IsNullOrEmpty($Set)) { return '' }
    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $Set.Length; $i++) {
        if ($i + 2 -lt $Set.Length -and $Set[$i + 1] -eq '-') {
            $startCode = [int][char]$Set[$i]
            $endCode = [int][char]$Set[$i + 2]
            if ($startCode -le $endCode) {
                for ($c = $startCode; $c -le $endCode; $c++) {
                    [void]$sb.Append([char]$c)
                }
                $i += 2
                continue
            }
        }
        [void]$sb.Append($Set[$i])
    }
    return $sb.ToString()
}

function Convert-Tr {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Set1,

        [Parameter(Position = 1)]
        [string]$Set2 = '',

        [Alias('d')]
        [switch]$Delete,

        [Parameter(ValueFromPipeline = $true)]
        [string]$InputObject
    )

    begin {
        $expanded1 = Expand-TrCharSet -Set $Set1
        $expanded2 = Expand-TrCharSet -Set $Set2
    }
    process {
        if ($null -eq $InputObject) { return }
        if ($Delete) {
            $sb = New-Object System.Text.StringBuilder
            foreach ($ch in $InputObject.ToCharArray()) {
                if ($expanded1.IndexOf($ch) -eq -1) {
                    [void]$sb.Append($ch)
                }
            }
            $sb.ToString()
        } elseif ($expanded1 -eq $expanded2 -or $expanded2.Length -eq 0) {
            $InputObject
        } else {
            $charArray = $InputObject.ToCharArray()
            for ($i = 0; $i -lt $charArray.Length; $i++) {
                $index = $expanded1.IndexOf($charArray[$i])
                if ($index -ne -1) {
                    $targetIdx = [math]::Min($index, $expanded2.Length - 1)
                    $charArray[$i] = $expanded2[$targetIdx]
                }
            }
            -join $charArray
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
    process { if ($PSBoundParameters.ContainsKey('InputObject') -and $null -ne $InputObject) { $allInput += $InputObject } }
    end {
        if ($File) { $allInput = Get-Content -Path $File }

        if ($Expression -match '^s/(.+?)/(.*)/([gi]*)$') {
            $pattern = $Matches[1]
            $replacement = $Matches[2]
            $flags = $Matches[3]
            $global = $flags -match 'g'
            $ignoreCase = $flags -match 'i'
            $regexOptions = if ($ignoreCase) { [System.Text.RegularExpressions.RegexOptions]::IgnoreCase } else { [System.Text.RegularExpressions.RegexOptions]::None }
            $regex = New-Object System.Text.RegularExpressions.Regex($pattern, $regexOptions)

            foreach ($line in $allInput) {
                if ($global) {
                    $regex.Replace($line, $replacement)
                }
                else {
                    $regex.Replace($line, $replacement, 1)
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

        [Parameter(Position = 1, ValueFromRemainingArguments = $true)]
        [string[]]$Arguments = @()
    )

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) {
        $shellExe = if ($PSVersionTable.PSVersion.Major -ge 7) { 'pwsh' } else { 'powershell.exe' }
        $escapedCmd = $Command -replace "'", "''"
        $argTokens = foreach ($a in $Arguments) { "'$($a -replace "'", "''")'" }
        $invokeLine = if ($argTokens) { "& '$escapedCmd' $($argTokens -join ' ')" } else { "& '$escapedCmd'" }
        $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($invokeLine))
        $proc = Start-Process -FilePath $shellExe -ArgumentList '-NoProfile', '-EncodedCommand', $encoded -Verb RunAs -PassThru
        if ($proc) { $proc.WaitForExit() }
    }
    else {
        if ($Arguments.Count -gt 0) {
            & $Command @Arguments
        } else {
            & $Command
        }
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
    $shellExe = if ($PSVersionTable.PSVersion.Major -ge 7) { 'pwsh' } else { 'powershell.exe' }
    Start-Process $shellExe -Credential $credential
}

# (Self-referential aliases for su/sudo/gzip/gunzip/scp were removed because they shadow the functions of the same name)

<#
.SYNOPSIS
  A PowerShell implementation of the gzip command.
.DESCRIPTION
  Compresses a file into standard RFC 1952 .gz format using .NET GZipStream.
.EXAMPLE
  gzip "file.txt"
#>
function gzip {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true, Position = 0)]
        [string]$Path,
        [string]$DestinationPath
    )

    process {
        $resolved = (Resolve-Path -Path $Path -ErrorAction Stop).ProviderPath
        $outPath = if ($DestinationPath) { $DestinationPath } else { "$resolved.gz" }
        $inStream = [System.IO.File]::OpenRead($resolved)
        try {
            $outStream = [System.IO.File]::Create($outPath)
            try {
                $gzStream = New-Object System.IO.Compression.GZipStream($outStream, [System.IO.Compression.CompressionMode]::Compress)
                try {
                    $inStream.CopyTo($gzStream)
                } finally {
                    $gzStream.Dispose()
                }
            } finally {
                $outStream.Dispose()
            }
        } finally {
            $inStream.Dispose()
        }
    }
}

<#
.SYNOPSIS
  A PowerShell implementation of the gunzip command.
.DESCRIPTION
  Decompresses a standard .gz file using .NET GZipStream.
.EXAMPLE
  gunzip "file.txt.gz"
#>
function gunzip {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true, Position = 0)]
        [string]$Path,
        [string]$DestinationPath
    )

    process {
        $resolved = (Resolve-Path -Path $Path -ErrorAction Stop).ProviderPath
        if ($DestinationPath) {
            $outPath = $DestinationPath
        } elseif ($resolved -match '\.gz$') {
            $outPath = $resolved.Substring(0, $resolved.Length - 3)
        } else {
            throw "Input file '$resolved' does not end with .gz. Specify -DestinationPath."
        }

        $inStream = [System.IO.File]::OpenRead($resolved)
        try {
            $gzStream = New-Object System.IO.Compression.GZipStream($inStream, [System.IO.Compression.CompressionMode]::Decompress)
            try {
                $outStream = [System.IO.File]::Create($outPath)
                try {
                    $gzStream.CopyTo($outStream)
                } finally {
                    $outStream.Dispose()
                }
            } finally {
                $gzStream.Dispose()
            }
        } finally {
            $inStream.Dispose()
        }
    }
}

function Copy-ScpRemoting {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Source,

        [Parameter(Mandatory = $true)]
        [string]$Destination
    )

    $parts = $Destination.Split(':', 2)
    if ($parts.Count -lt 2) {
        Write-Error "Destination must be in 'host:path' format."
        return
    }
    $session = New-PSSession -ComputerName $parts[0]
    try {
        Copy-Item -Path $Source -Destination $parts[1] -ToSession $session
    } finally {
        Remove-PSSession -Session $session -ErrorAction SilentlyContinue
    }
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

Set-Alias -Name uptime -Value Get-Uptime -Scope Global -Option AllScope -Force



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

    begin {
        $pipedLines = [System.Collections.Generic.List[string]]::new()
    }
    process {
        if (-not $File -and $PSBoundParameters.ContainsKey('InputObject') -and $null -ne $InputObject) {
            $pipedLines.Add($InputObject)
        }
    }
    end {
        if ($File) {
            $resolved = (Resolve-Path -Path $File -ErrorAction Stop).ProviderPath
            if ($Decode) {
                $rawText = (Get-Content -Path $resolved -Raw).Trim()
                $bytes = [Convert]::FromBase64String($rawText)
                [System.Text.Encoding]::UTF8.GetString($bytes)
            }
            else {
                $bytes = [System.IO.File]::ReadAllBytes($resolved)
                [Convert]::ToBase64String($bytes)
            }
        }
        else {
            $text = $pipedLines -join "`n"
            if ($Decode) {
                $bytes = [Convert]::FromBase64String($text.Trim())
                [System.Text.Encoding]::UTF8.GetString($bytes)
            }
            else {
                $bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
                [Convert]::ToBase64String($bytes)
            }
        }
    }
}

# Shell-like Commands
<#
.SYNOPSIS
    Fish-like alias manager for listing and creating aliases.
.DESCRIPTION
    When invoked without parameters, lists user-defined aliases in a table.
    When invoked with Name and Value, sets a global alias (or global wrapper
    function if Value includes command arguments like 'ls -l').
.PARAMETER Name
    Name of the alias.
.PARAMETER Value
    Target command or command with arguments.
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
        $trimmed = $Value.Trim()
        if ($trimmed -match '\s') {
            # PowerShell Set-Alias cannot include arguments; create a global wrapper function
            if (Test-Path "Alias:\$Name") {
                Remove-Item -Path "Alias:\$Name" -Force -ErrorAction SilentlyContinue
            }
            $tokens = @([System.Management.Automation.PSParser]::Tokenize($trimmed, [ref]$null) | ForEach-Object { $_.Content })
            if ($tokens.Count -gt 0) {
                $cmdTarget = $tokens[0]
                $fixedArgs = if ($tokens.Count -gt 1) { @($tokens[1..($tokens.Count - 1)]) } else { @() }
                $wrapper = {
                    if ($fixedArgs.Count -gt 0 -and $args.Count -gt 0) {
                        & $cmdTarget @fixedArgs @args
                    } elseif ($fixedArgs.Count -gt 0) {
                        & $cmdTarget @fixedArgs
                    } elseif ($args.Count -gt 0) {
                        & $cmdTarget @args
                    } else {
                        & $cmdTarget
                    }
                }.GetNewClosure()
                Set-Item -Path "Function:\Global:$Name" -Value $wrapper -Force
            }
        } else {
            Set-Alias -Name $Name -Value $trimmed -Scope Global -Force
        }
    }
    else {
        Get-Alias | Where-Object { $_.Source -notlike "*.dll" } | Format-Table Name, Definition -AutoSize
    }
}

<#
.SYNOPSIS
    Removes an alias (or argument-bearing alias wrapper function) from the current session.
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
    if (Test-Path -Path "Alias:\$Name") {
        Remove-Item -Path "Alias:\$Name" -Force -ErrorAction SilentlyContinue
    }
    if (Get-Command -Name $Name -CommandType Function -ErrorAction SilentlyContinue) {
        Remove-Item -Path "Function:\Global:$Name" -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "Function:\$Name" -Force -ErrorAction SilentlyContinue
    }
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
    if (-not (Test-Path -Path $File)) {
        Write-Error "File not found: $File"
        return
    }
    $beforeFuncs = @{}
    Get-ChildItem Function:\ | ForEach-Object { $beforeFuncs[$_.Name] = $_.ScriptBlock.ToString() }
    . $File
    # Promote newly defined or modified functions to Global scope so they persist after 'source' exits
    Get-ChildItem Function:\ | ForEach-Object {
        if (-not $beforeFuncs.ContainsKey($_.Name) -or $beforeFuncs[$_.Name] -ne $_.ScriptBlock.ToString()) {
            Set-Item -Path "Function:\Global:$($_.Name)" -Value $_.ScriptBlock -Force
        }
    }
}

<#
.SYNOPSIS
    Interactively edits a function in Notepad.
.DESCRIPTION
    Extracts the script block of a function, writes it to a temporary file,
    and opens Notepad (waiting until it closes). Upon saving and exiting, the
    function is re-compiled in the Global session scope.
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

    $definition = $function.ScriptBlock.ToString()
    $tempFile = [System.IO.Path]::GetTempFileName()
    try {
        Set-Content -Path $tempFile -Value $definition -Encoding UTF8

        # Open in Notepad and wait for editor to close
        $editor = if ($env:EDITOR) { $env:EDITOR } else { 'notepad.exe' }
        Start-Process -FilePath $editor -ArgumentList "`"$tempFile`"" -Wait

        $newDefinition = Get-Content -Path $tempFile -Raw
        if ($null -ne $newDefinition -and $newDefinition.Trim() -ne $definition.Trim()) {
            $newBlock = [ScriptBlock]::Create($newDefinition)
            Set-Item -Path "Function:\Global:$Name" -Value $newBlock -Force
            Write-Host "Function $Name updated."
        } else {
            Write-Host "No changes made to function $Name."
        }
    } finally {
        if (Test-Path -Path $tempFile) {
            Remove-Item -Path $tempFile -Force -ErrorAction SilentlyContinue
        }
    }
}

<#
.SYNOPSIS
    Saves a session function to disk for persistence.
.DESCRIPTION
    Writes a reloadable function definition to $PROFILE\Functions\<Name>.ps1.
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

    $profileDir = if ($global:FinProfileDir) { $global:FinProfileDir } else { Split-Path -Path $PROFILE -Parent }
    $functionsDir = Join-Path $profileDir 'Functions'
    if (-not (Test-Path $functionsDir)) {
        New-Item -ItemType Directory -Path $functionsDir -Force | Out-Null
    }

    $functionFile = Join-Path $functionsDir "$Name.ps1"
    $scriptContent = "function global:$Name {`r`n$($function.ScriptBlock.ToString())`r`n}"
    Set-Content -Path $functionFile -Value $scriptContent -Encoding UTF8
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
        [Parameter(Mandatory = $true, Position = 0)]
        [int]$Start,

        [Parameter(Position = 1)]
        [int]$End,

        [Parameter(Position = 2)]
        [int]$Increment = 1
    )

    if (-not $PSBoundParameters.ContainsKey('End')) {
        $End = $Start
        $Start = 1
    }

    if ($Increment -eq 0) {
        Write-Error "Increment cannot be 0."
        return
    }

    $current = $Start
    if ($Increment -gt 0) {
        while ($current -le $End) {
            $current
            $current += $Increment
        }
    } else {
        while ($current -ge $End) {
            $current
            $current += $Increment
        }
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
        [object]$InputObject
    )

    begin { $items = [System.Collections.Generic.List[object]]::new() }
    process {
        if ($PSBoundParameters.ContainsKey('InputObject') -and $null -ne $InputObject) {
            $items.Add($InputObject)
        }
    }
    end {
        if ($items.Count -gt 0) {
            $argArray = $items.ToArray()
            & $Command @argArray
        }
    }
}

function Invoke-SafeMathExpression {
    param([Parameter(Mandatory = $true)][string]$Expression)
    $trimmed = $Expression.Trim()
    if ($trimmed -notmatch '^[0-9\s\+\-\*\/\%\(\)\.\,]+$') {
        throw "Unsafe or unsupported characters in math expression. Only numbers and arithmetic operators (+, -, *, /, %, parentheses) are allowed."
    }
    $dt = New-Object System.Data.DataTable
    try {
        return $dt.Compute($trimmed, $null)
    } finally {
        $dt.Dispose()
    }
}

<#
.SYNOPSIS
    Quick inline arithmetic expression calculator.
.PARAMETER Expression
    Arithmetic expression to evaluate safely (no arbitrary code execution).
.EXAMPLE
    calc "1024 * 16"
.EXAMPLE
    calc "250 / 5"
.LINK
    math
#>
function calc {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromRemainingArguments = $true)]
        [string[]]$Expression
    )
    $exprText = ($Expression -join ' ').Trim()
    try {
        Invoke-SafeMathExpression -Expression $exprText
    } catch {
        Write-Error "Invalid math expression '$exprText': $($_.Exception.Message)"
    }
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
    param([Parameter(ValueFromPipeline = $true)][object]$InputObject)
    begin { $lines = [System.Collections.Generic.List[string]]::new() }
    process {
        if ($PSBoundParameters.ContainsKey('InputObject') -and $null -ne $InputObject) {
            $lines.Add([string]$InputObject)
        }
    }
    end {
        if ($lines.Count -gt 0) {
            ($lines -join [Environment]::NewLine) | Set-Clipboard
        }
    }
}

<#
.SYNOPSIS
    Evaluates arithmetic expressions safely without arbitrary code execution.
.PARAMETER Expression
    Arithmetic expression string to evaluate.
.EXAMPLE
    math "2 + 2"
.EXAMPLE
    math "(10 + 5) * 3"
.LINK
    calc
#>
function Get-Math {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromRemainingArguments = $true)]
        [string[]]$Expression
    )
    $exprText = ($Expression -join ' ').Trim()
    try {
        Invoke-SafeMathExpression -Expression $exprText
    } catch {
        Write-Error "Invalid math expression '$exprText': $($_.Exception.Message)"
    }
}

<#
.SYNOPSIS
    Reloads the PowerShell profile and Fin environment cleanly.
.DESCRIPTION
    Resets Fin's session re-entrancy guard and re-sources $PROFILE in the active
    session, picking up any newly added modules, preferences, or functions without
    restarting the terminal.
.EXAMPLE
    reload
#>
function Get-Reload {
    [CmdletBinding()]
    param()
    if ($global:FinReloadInProgress) { Write-Warning 'Reload already in progress.'; return }
    try {
        $global:FinReloadInProgress = $true
        $global:FinLoaded = $false
        $global:FinProfileHasErrors = $false
        if ($PROFILE -and (Test-Path -Path $PROFILE -ErrorAction SilentlyContinue)) {
            . $PROFILE
        } elseif ($global:FinScriptRoot -and (Test-Path -Path (Join-Path $global:FinScriptRoot 'fin.ps1') -ErrorAction SilentlyContinue)) {
            . (Join-Path $global:FinScriptRoot 'fin.ps1')
        } else {
            Write-Warning 'No profile found.'
        }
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
    Creates an empty file or updates the last-modified timestamp of an existing file.
.PARAMETER Path
    One or more file paths to create or update.
.EXAMPLE
    touch notes.txt
#>
function touch {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromRemainingArguments = $true)]
        [string[]]$Path
    )
    foreach ($p in $Path) {
        if (Test-Path -Path $p) {
            (Get-Item -Path $p).LastWriteTime = Get-Date
        } else {
            New-Item -Path $p -ItemType File -Force | Out-Null
        }
    }
}

<#
.SYNOPSIS
    Locates commands, executables, aliases, or functions in the current session.
.PARAMETER Name
    Command name to resolve.
.PARAMETER All
    Returns all matching command definitions instead of only the first.
.EXAMPLE
    which git
.EXAMPLE
    which ls
#>
function which {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Name,
        [Alias('a')]
        [switch]$All
    )
    $cmds = Get-Command -Name $Name -All:$All -ErrorAction SilentlyContinue
    if (-not $cmds) {
        Write-Error "Command not found: $Name"
        return
    }
    foreach ($c in $cmds) {
        if ($c.Source -and (Test-Path -Path $c.Source -ErrorAction SilentlyContinue)) {
            $c.Source
        } elseif ($c.Definition) {
            "$($c.CommandType): $($c.Name) -> $($c.Definition)"
        } else {
            $c.Name
        }
    }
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
# Deliberately omit [CmdletBinding()] so Unix tar flags (-v, -d, -w, -e, -o, -cvf, -xvf)
# are NEVER intercepted by PowerShell common parameters (-Verbose, -Debug, -WarningAction, etc.).
function tar {
    $tarCmd = Get-Command -Name tar -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $tarCmd) {
        & $tarCmd.Source @args
    }
    else {
        Write-Error "tar command not found. This function requires the native tar command."
    }
}

# Enhanced grep with proper pipeline streaming and consistent flag handling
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

        [Parameter(Position = 1)]
        [string]$File,

        [Parameter(ValueFromPipeline = $true)]
        [object]$InputObject,

        [Alias('i')]
        [switch]$IgnoreCase,

        [Alias('v')]
        [switch]$InvertMatch,

        [Alias('n')]
        [switch]$LineNumber
    )

    begin {
        $params = @{
            Pattern       = $Pattern
            AllMatches    = $true
            CaseSensitive = (-not [bool]$IgnoreCase)
        }
        if ($InvertMatch) { $params.NotMatch = $true }
        $pipeLines = [System.Collections.Generic.List[string]]::new()
    }
    process {
        if (-not $File -and $PSBoundParameters.ContainsKey('InputObject') -and $null -ne $InputObject) {
            $pipeLines.Add([string]$InputObject)
        }
    }
    end {
        if ($File) {
            if (-not (Test-Path -Path $File)) {
                Write-Error "File not found: $File"
                return
            }
            $matchesResult = Select-String -Path $File @params
            if ($LineNumber) {
                $matchesResult | ForEach-Object { "$($_.LineNumber):$($_.Line)" }
            } else {
                $matchesResult
            }
        } else {
            for ($idx = 0; $idx -lt $pipeLines.Count; $idx++) {
                $line = $pipeLines[$idx]
                $isMatch = if ($IgnoreCase) { $line -imatch $Pattern } else { $line -cmatch $Pattern }
                if ($InvertMatch) { $isMatch = -not $isMatch }
                if ($isMatch) {
                    if ($LineNumber) {
                        "$($idx + 1):$line"
                    } else {
                        $line
                    }
                }
            }
        }
    }
}
