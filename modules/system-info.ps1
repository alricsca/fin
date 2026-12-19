<#
.SYNOPSIS
  Cross-platform system inventory for Fin, built from scratch.

.DESCRIPTION
  Provides CPU, memory, USB, and PCI device inspectors with consistent, scriptable output.
  - Windows: Uses CIM/WMI and PnP associations with safe fallbacks.
  - Linux/macOS: Uses common CLI tools (lscpu, lsmem/free, lsusb, lspci) if present.

.NOTES
  Design goals:
  - No interactive prompts; predictable switches.
  - Raw mode returns data objects/strings for automation.
  - Format mode returns formatted tables (Windows) or passthrough text (Unix).
  - Default mode prints readable summaries.
#>

#region helpers

function global:Test-IsWindows {
    [CmdletBinding()]
    param()
    # Prefer the loader-provided platform flag if available, otherwise fall back to
    # PowerShell runtime checks for compatibility across PS versions.
    if ($null -ne (Get-Variable -Name 'FinIsWindows' -Scope Global -ErrorAction SilentlyContinue)) {
        return $global:FinIsWindows
    }
    if ($PSVersionTable.Platform) { return $PSVersionTable.Platform -eq 'Win32NT' }
    if ($PSVersionTable.PSEdition -eq 'Desktop') { return $true }
    if ($PSVersionTable.PSEdition -eq 'Core') { return $env:OS -eq 'Windows_NT' }
    return ($env:OS -eq 'Windows_NT')
} 

function global:Test-Command {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )
    $cmd = Get-Command -Name $Name -ErrorAction SilentlyContinue
    return ($null -ne $cmd)
}

function global:New-Table {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object[]]$Data,
        [string[]]$Columns
    )
    if (Test-IsWindows) {
        if ($Columns) { return $Data | Format-Table -Property $Columns -AutoSize }
        return $Data | Format-Table -AutoSize
    } else {
        # On non-Windows, emit a compact text table with -join spacing
        $lines = @()
        if ($Columns) {
            $lines += ($Columns -join ' | ')
            $lines += ('-' * ($lines[0].Length))
            foreach ($row in $Data) {
                $values = foreach ($c in $Columns) { $row.$c }
                $lines += ($values -join ' | ')
            }
        } else {
            foreach ($row in $Data) { $lines += ($row | Out-String).Trim() }
        }
        return $lines
    }
}

function global:Write-Heading {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Text)
    Write-Host "`n$Text" -ForegroundColor Cyan
}

function global:Render-Object {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object[]]$InputObject,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Template,

        [string]$ForegroundColor = 'White'
    )

    foreach ($item in $InputObject) {
        foreach ($formatString in $Template.Keys) {
            $propNames = $Template[$formatString]
            # Ensure propValues is an array for the -f operator
            $propValues = @($propNames | ForEach-Object { $item.$_ })
            try {
                $line = $formatString -f $propValues
                Write-Host $line -ForegroundColor $ForegroundColor
            } catch {
                Write-Warning "Failed to format line: $formatString. Error: $($_.Exception.Message)"
            }
        }
    }
}

#endregion helpers

#region CPU

<#
.SYNOPSIS
    Displays CPU architecture, core count, thread topology, and cache specifications.
.DESCRIPTION
    Inspects processor hardware using Win32_Processor CIM instances (Windows) or native lscpu (Linux/macOS).
.PARAMETER Format
    Displays an auto-sized table with Name, Vendor, Cores, Threads, BaseClock, and L3 cache.
.PARAMETER Raw
    Returns structured PSCustomObjects for piping and automation.
.EXAMPLE
    lscpu
    Displays CPU specifications.
.EXAMPLE
    lscpu -Format
    Displays formatted summary table.
.EXAMPLE
    Get-CpuInfo -Raw
    Returns CPU data objects.
.LINK
    sysinfo
.LINK
    lsmem
#>
function global:Get-CpuInfo {
    [CmdletBinding()]
    param(
        [switch]$Format,
        [switch]$Raw
    )

    try {
        if (Test-IsWindows) {
            $cpuCim = Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop
            $sysType = (Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue).SystemType
            $socketCount = @($cpuCim).Count
            $result = foreach ($c in $cpuCim) {
                if ($c.L2CacheSize -and $c.L2CacheSize -gt 0) { $l2 = $c.L2CacheSize } else { $l2 = 0 }
                if ($c.L3CacheSize -and $c.L3CacheSize -gt 0) { $l3 = $c.L3CacheSize } else { $l3 = 0 }
                [PSCustomObject]@{
                    Name              = ($c.Name -replace '\s+', ' ').Trim()
                    Vendor            = $c.Manufacturer
                    Sockets           = $socketCount
                    Cores             = $c.NumberOfCores
                    Threads           = $c.NumberOfLogicalProcessors
                    BaseClockMHz      = $c.MaxClockSpeed
                    L2CacheKB         = $l2
                    L3CacheKB         = $l3
                    Architecture      = $sysType
                }
            }
            if ($Format) { return New-Table -Data $result -Columns @('Name','Vendor','Cores','Threads','BaseClockMHz','L3CacheKB') }
            return $result
        }

        $nativeCmd = Get-Command -Name 'lscpu' -CommandType 'Application' -ErrorAction SilentlyContinue
        if ($nativeCmd) {
            return (& $nativeCmd.Source 2>$null)
        } else {
            Write-Warning 'CPU info unavailable: lscpu not found.'
            return $null
        }
    } catch {
        Write-Warning ("Get-CpuInfo error: {0}" -f $_.Exception.Message)
        return $null
    }
}

#endregion CPU

#region Memory

<#
.SYNOPSIS
    Displays physical memory slot allocations, capacities, vendors, and clock speeds.
.DESCRIPTION
    Inspects RAM hardware via Win32_PhysicalMemory CIM instances (Windows) or free/lsmem (Linux/macOS).
.PARAMETER Summary
    Returns total RAM capacity in GB and total installed module count.
.PARAMETER Format
    Displays an auto-sized table of memory slots, capacity, speed, vendor, and part number.
.PARAMETER Raw
    Returns structured PSCustomObjects for piping and automation.
.EXAMPLE
    lsmem
    Displays all installed memory modules.
.EXAMPLE
    lsmem -Summary
    Shows total installed RAM and module count.
.EXAMPLE
    lsmem -Format
    Displays an aligned table of memory slots.
.LINK
    sysinfo
.LINK
    lscpu
#>
function global:Get-MemoryInfo {
    [CmdletBinding()]
    param(
        [switch]$Format,
        [switch]$Raw,
        [switch]$Summary
    )

    try {
        if (Test-IsWindows) {
            $modules = Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop
            $items = foreach ($m in $modules) {
                $gb = [math]::Round([double]$m.Capacity / 1GB, 2)
                if ($m.Speed) { $speed = [int]$m.Speed } else { $speed = $null }
                [PSCustomObject]@{
                    Slot         = $m.DeviceLocator
                    CapacityGB   = $gb
                    SpeedMHz     = $speed
                    Vendor       = $m.Manufacturer
                    PartNumber   = $m.PartNumber
                    FormFactor   = $m.FormFactor
                }
            }

            if ($Summary) {
                $total = ($items | Measure-Object -Property CapacityGB -Sum).Sum
                return [PSCustomObject]@{
                    TotalGB   = [math]::Round($total, 2)
                    Modules   = $items.Count
                }
            }

            if ($Format) { return New-Table -Data $items -Columns @('Slot','CapacityGB','SpeedMHz','Vendor','PartNumber') }
            return $items
        }

        # Non-Windows
        $nativeFree = Get-Command -Name 'free' -CommandType 'Application' -ErrorAction SilentlyContinue
        if ($Summary -and $nativeFree) {
            return (& $nativeFree.Source -h 2>$null)
        }

        $nativeLsmem = Get-Command -Name 'lsmem' -CommandType 'Application' -ErrorAction SilentlyContinue
        if ($nativeLsmem) {
            $ar = @()
            if ($Summary) { $ar += '--summary' }
            return (& $nativeLsmem.Source $ar 2>$null)
        } elseif ($nativeFree) {
            return (& $nativeFree.Source -h 2>$null)
        } else {
            Write-Warning 'Memory info unavailable: lsmem/free not found.'
            return $null
        }
    } catch {
        Write-Warning ("Get-MemoryInfo error: {0}" -f $_.Exception.Message)
        return $null
    }
}

#endregion Memory

#region USB

<#
.SYNOPSIS
    Enumerates connected USB host controllers, hubs, and peripherals.
.DESCRIPTION
    Inspects USB controllers and attached devices with Vendor ID (VID) and Product ID (PID).
.PARAMETER Tree
    Displays a hierarchical view of USB controllers and downstream devices.
.PARAMETER Format
    Displays a formatted table of connected USB devices.
.PARAMETER Raw
    Returns structured PSCustomObjects for automation.
.PARAMETER VendorId
    Filters results by specific USB Vendor ID.
.PARAMETER ProductId
    Filters results by specific USB Product ID.
.EXAMPLE
    lsusb
    Lists all connected USB devices.
.EXAMPLE
    lsusb -Tree
    Shows hierarchical USB topology tree.
.EXAMPLE
    lsusb -Format
    Outputs table of device names, VIDs, and PIDs.
.LINK
    sysinfo
.LINK
    lspci
#>
function global:Get-UsbInfo {
    [CmdletBinding()]
    param(
        [switch]$Format,
        [switch]$Raw,
        [switch]$Tree,
        [string]$VendorId,
        [string]$ProductId
    )

    try {
        if (Test-IsWindows) {
            # Enumerate USB controllers and associated PnP entities
            $entities = Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue |
                        Where-Object { $_.PNPDeviceID -like 'USB*' -and $_.Status -eq 'OK' }

            $items = foreach ($e in $entities) {
                $vid = $null; $pnpid = $null
                if ($e.PNPDeviceID -match 'VID_([0-9A-F]{4})') { $vid = $Matches[1] }
                if ($e.PNPDeviceID -match 'PID_([0-9A-F]{4})') { $pnpid = $Matches[1] }
                if ($VendorId -and $vid -ne $VendorId) { continue }
                if ($ProductId -and $pnpid -ne $ProductId) { continue }

                if ($e.Name) { $name = $e.Name } else { $name = $e.Caption }
                if ($vid) { $vendor = $vid } else { $vendor = 'N/A' }
                if ($pnpid) { $product = $pnpid } else { $product = 'N/A' }
                [PSCustomObject]@{
                    Name       = $name
                    VendorId   = $vendor
                    ProductId  = $product
                    DeviceId   = $e.PNPDeviceID
                    Class      = $e.Class
                }
            }

            if ($Format) { return New-Table -Data $items -Columns @('Name','VendorId','ProductId','Class') }
            # Tree view is a special format, handle it here for now
            if ($Tree) {
                $lines = @("USB topology:")
                foreach ($i in $items) {
                    $label = "{0} (VID:{1} PID:{2})" -f $i.Name, $i.VendorId, $i.ProductId
                    $lines += ("|-- " + $label)
                }
                return $lines -join "`n"
            }
            return $items
        }

        $nativeCmd = Get-Command -Name 'lsusb' -CommandType 'Application' -ErrorAction SilentlyContinue
        if ($nativeCmd) {
            $ar = @()
            if ($Tree) { $ar += '-t' }
            if ($VendorId -or $ProductId) { $ar += '-v' }
            $text = & $nativeCmd.Source $ar 2>$null

            if ($VendorId -or $ProductId) {
                $filtered = foreach ($line in $text) {
                    $ok = $true
                    if ($VendorId -and $line -notmatch "idVendor.*$VendorId") { $ok = $false }
                    if ($ProductId -and $line -notmatch "idProduct.*$ProductId") { $ok = $false }
                    if ($ok) { $line }
                }
                $text = $filtered
            }
            return $text
        } else {
            Write-Warning 'USB info unavailable: lsusb not found.'
            return $null
        }
    } catch {
        Write-Warning ("Get-UsbInfo error: {0}" -f $_.Exception.Message)
        return $null
    }
}

#endregion USB

#region PCI

function global:Get-PciCategory {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$NameOrDesc)

    switch -regex ($NameOrDesc.ToLower()) {
        'net|ethernet|wireless|wifi' { return 'Network' }
        'display|graphics|video|vga' { return 'Display' }
        'audio|sound|hdmi'           { return 'Audio' }
        'storage|nvme|sata|raid'     { return 'Storage' }
        'usb'                         { return 'USB' }
        default                       { return 'Other' }
    }
}

<#
.SYNOPSIS
    Enumerates PCI and PCIe devices, controllers, and adapters.
.DESCRIPTION
    Lists PCI bus devices categorized by subsystem type (Display, Network, Storage, Audio, System).
.PARAMETER Verbose
    Includes operational status and hardware identifier details.
.PARAMETER Format
    Displays an auto-sized table of PCI devices.
.PARAMETER Raw
    Returns structured PSCustomObjects for scripting and automation.
.PARAMETER Class
    Filters devices by subsystem category (e.g. 'Display', 'Network', 'Storage').
.PARAMETER Vendor
    Filters devices by hardware vendor name.
.EXAMPLE
    lspci
    Lists PCI devices grouped by category.
.EXAMPLE
    lspci -Verbose
    Shows device status and hardware details.
.EXAMPLE
    lspci -Format
    Displays an aligned table of PCI devices.
.LINK
    sysinfo
.LINK
    lsusb
#>
function global:Get-PciInfo {
    [CmdletBinding()]
    param(
        [switch]$Format,
        [switch]$Raw,
        [string]$Class,
        [string]$Vendor
    )

    try {
        $isVerbose = $PSBoundParameters.ContainsKey('Verbose') -and ([bool]$PSBoundParameters['Verbose'])

        if (Test-IsWindows) {
            $pnp = Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue |
                   Where-Object { $_.PNPDeviceID -like 'PCI*' -and $_.Status -eq 'OK' }

            $items = foreach ($d in $pnp) {
                if ($d.Name) { $nameForText = $d.Name } else { $nameForText = '' }
                if ($d.Description) { $descForText = $d.Description } else { $descForText = '' }
                $text = ($nameForText + ' ' + $descForText).Trim()

                $cat = Get-PciCategory -NameOrDesc $text
                if ($Class -and ($cat -notmatch $Class)) { continue }
                if ($Vendor -and ($text -notmatch $Vendor)) { continue }

                if ($d.Name) { $objName = $d.Name } else { $objName = $d.Description }
                $obj = [PSCustomObject]@{
                    Name        = $objName
                    Description = $d.Description
                    Status      = $d.Status
                    Category    = $cat
                    DeviceId    = $d.PNPDeviceID
                }

                if ($isVerbose) { $obj } else {
                    [PSCustomObject]@{
                        Name     = $obj.Name
                        Category = $obj.Category
                        Status   = $obj.Status
                    }
                }
            }

            if ($Format) {
                if ($isVerbose) {
                    $cols = @('Name','Description','Status','Category','DeviceId')
                } else {
                    $cols = @('Name','Category','Status')
                }
                return New-Table -Data $items -Columns $cols
            }
            return $items
        }

        $nativeCmd = Get-Command -Name 'lspci' -CommandType 'Application' -ErrorAction SilentlyContinue
        if ($nativeCmd) {
            $ar = @()
            if ($isVerbose) { $ar += '-v' }
            $text = & $nativeCmd.Source @ar 2>$null
            if ($Vendor) { $text = $text | Where-Object { $_ -match $Vendor } }
            if ($Class)  { $text = $text | Where-Object { $_ -match $Class } }
            return $text
        } else {
            Write-Warning 'PCI info unavailable: lspci not found.'
            return $null
        }
    } catch {
        Write-Warning ("Get-PciInfo error: {0}" -f $_.Exception.Message)
        return $null
    }
}

#endregion PCI

#region sysinfo orchestrator

<#
.SYNOPSIS
    Displays comprehensive hardware and system inventory.
.DESCRIPTION
    Inspects CPU, memory, USB, and PCI subsystems and prints an elegant, formatted summary.
.PARAMETER Summary
    Prints a compact summary table of system resources.
.PARAMETER Raw
    Returns structured PSCustomObjects containing all subsystem data for scripting.
.EXAMPLE
    sysinfo
    Displays the full system overview.
.EXAMPLE
    sysinfo -Summary
    Displays a compact summary.
.EXAMPLE
    sysinfo -Raw
    Outputs structured objects for filtering and scripting.
.LINK
    lscpu
.LINK
    lsmem
.LINK
    lsusb
.LINK
    lspci
#>
function global:sysinfo {
    [CmdletBinding()]
    param(
        [switch]$Summary,
        [switch]$Raw
    )

    # --- Templates for Rendering ---
    $cpuTemplate = [ordered]@{
        "CPU: {0} ({1})" = @('Name', 'Vendor')
        "  Sockets: {0}  Cores: {1}  Threads: {2}" = @('Sockets', 'Cores', 'Threads')
        "  Base: {0} MHz  L3: {1} KB" = @('BaseClockMHz', 'L3CacheKB')
    }
    $memTemplate = [ordered]@{
        "  {0}: {1} GB @ {2} MHz [{3} {4}]" = @('Slot', 'CapacityGB', 'SpeedMHz', 'Vendor', 'PartNumber')
    }
    $memSummaryTemplate = [ordered]@{
        "Memory: {0} GB across {1} modules" = @('TotalGB', 'Modules')
    }
    $usbTemplate = [ordered]@{
        "  {0}  VID:{1} PID:{2}" = @('Name', 'VendorId', 'ProductId')
    }
    $pciCatTemplate = [ordered]@{
        "`n{0}:" = @('Name')
    }
    $pciDevTemplate = [ordered]@{
        "  {0}" = @('Name')
    }
    $pciDevVerboseTemplate = [ordered]@{
        "  {0}" = @('Name')
        "    Status: {0}" = @('Status')
    }
    $summaryDeviceTemplate = [ordered]@{
        "Devices: {0} USB, {1} PCI" = @('UsbCount', 'PciCount')
    }

    try {
        if ($Raw) {
            return [PSCustomObject]@{
                CPU    = Get-CpuInfo
                Memory = Get-MemoryInfo
                USB    = Get-UsbInfo
                PCI    = Get-PciInfo
            }
        }

        if ($Summary) {
            Write-Heading -Text 'System summary'
            $cpu = Get-CpuInfo
            if ($cpu -is [System.Collections.IEnumerable] -and $cpu -isnot [string]) { $cpu = $cpu | Select-Object -First 1 }
            if ($cpu) {
                if ($cpu -isnot [string]) {
                    Render-Object -InputObject $cpu -Template $cpuTemplate -ForegroundColor Green
                }
            }

            $mem = Get-MemoryInfo -Summary
            if ($mem) {
                if ($mem -isnot [string]) {
                    Render-Object -InputObject $mem -Template $memSummaryTemplate -ForegroundColor Green
                } else {
                    Write-Host $mem -ForegroundColor Green
                }
            }

            $usbCount = 0
            $pciCount = 0
            $usbRaw = Get-UsbInfo
            if ($usbRaw) {
                if ($usbRaw -is [System.Collections.IEnumerable] -and $usbRaw -isnot [string[]]) { $usbCount = ($usbRaw | Measure-Object).Count }
                elseif ($usbRaw -is [string[]] -or $usbRaw -is [string]) { $usbCount = ($usbRaw -split "`n").Count }
            }
            $pciRaw = Get-PciInfo
            if ($pciRaw) {
                if ($pciRaw -is [System.Collections.IEnumerable] -and $pciRaw -isnot [string[]]) { $pciCount = ($pciRaw | Measure-Object).Count }
                elseif ($pciRaw -is [string[]] -or $pciRaw -is [string]) { $pciCount = ($pciRaw -split "`n").Count }
            }
            $deviceSummary = [PSCustomObject]@{ UsbCount = $usbCount; PciCount = $pciCount }
            Render-Object -InputObject $deviceSummary -Template $summaryDeviceTemplate -ForegroundColor Green
            return
        }

        # --- Default Detailed View ---

        Write-Heading -Text 'CPU info'
        $cpuInfo = Get-CpuInfo
        if ($cpuInfo) {
            if ($cpuInfo -isnot [string]) {
                Render-Object -InputObject $cpuInfo -Template $cpuTemplate -ForegroundColor Green
            } else {
                Write-Host $cpuInfo -ForegroundColor Green
            }
        }

        Write-Heading -Text 'Memory info'
        $memInfo = Get-MemoryInfo
        if ($memInfo) {
            if ($memInfo -isnot [string]) {
                Write-Host "Memory modules:" -ForegroundColor Green
                Render-Object -InputObject $memInfo -Template $memTemplate -ForegroundColor White
            } else {
                Write-Host $memInfo -ForegroundColor Green
            }
        }

        Write-Heading -Text 'USB devices'
        $usbInfo = Get-UsbInfo
        if ($usbInfo) {
            if ($usbInfo -isnot [string]) {
                Write-Host "USB devices:" -ForegroundColor Green
                Render-Object -InputObject $usbInfo -Template $usbTemplate -ForegroundColor White
            } else {
                Write-Host $usbInfo -ForegroundColor Green
            }
        }

        Write-Heading -Text 'PCI devices'
        $pciInfo = Get-PciInfo -Verbose:$false
        if ($pciInfo) {
            if ($pciInfo -isnot [string]) {
                Write-Host "PCI devices:" -ForegroundColor Green
                $groups = $pciInfo | Group-Object Category
                $devTemplate = $pciDevTemplate
                foreach ($g in $groups) {
                    Render-Object -InputObject $g -Template $pciCatTemplate -ForegroundColor Yellow
                    Render-Object -InputObject $g.Group -Template $devTemplate -ForegroundColor White
                }
            } else {
                Write-Host $pciInfo -ForegroundColor Green
            }
        }
    } catch {
        Write-Warning ("sysinfo error: {0}" -f $_.Exception.Message)
    }
}

#endregion sysinfo

# Backwards-compatible global command wrappers (only created if shims haven't already registered them).
# Defined in Global scope so they never shadow shims in non-global dot-sourced scopes.
if (-not (Get-Command -Name 'lscpu' -ErrorAction SilentlyContinue)) {
    function global:lscpu {
        param([switch]$Format, [switch]$Raw, [Parameter(ValueFromRemainingArguments=$true)][string[]]$RemainingArgs)
        $splat = @{}
        if ($Format) { $splat['Format'] = $true }
        if ($Raw) { $splat['Raw'] = $true }
        if ($RemainingArgs) { & Get-CpuInfo @splat @RemainingArgs } else { & Get-CpuInfo @splat }
    }
}

if (-not (Get-Command -Name 'lsmem' -ErrorAction SilentlyContinue)) {
    function global:lsmem {
        param([switch]$Format, [switch]$Raw, [switch]$Summary, [Parameter(ValueFromRemainingArguments=$true)][string[]]$RemainingArgs)
        $splat = @{}
        if ($Format) { $splat['Format'] = $true }
        if ($Raw) { $splat['Raw'] = $true }
        if ($Summary) { $splat['Summary'] = $true }
        if ($RemainingArgs) { & Get-MemoryInfo @splat @RemainingArgs } else { & Get-MemoryInfo @splat }
    }
}

if (-not (Get-Command -Name 'lsusb' -ErrorAction SilentlyContinue)) {
    function global:lsusb {
        param([switch]$Format, [switch]$Raw, [switch]$Tree, [Parameter(ValueFromRemainingArguments=$true)][string[]]$RemainingArgs)
        $splat = @{}
        if ($Format) { $splat['Format'] = $true }
        if ($Raw) { $splat['Raw'] = $true }
        if ($Tree) { $splat['Tree'] = $true }
        if ($RemainingArgs) { & Get-UsbInfo @splat @RemainingArgs } else { & Get-UsbInfo @splat }
    }
}

if (-not (Get-Command -Name 'lspci' -ErrorAction SilentlyContinue)) {
    function global:lspci {
        param([switch]$Format, [switch]$Raw, [Parameter(ValueFromRemainingArguments=$true)][string[]]$RemainingArgs)
        $splat = @{}
        if ($Format) { $splat['Format'] = $true }
        if ($Raw) { $splat['Raw'] = $true }
        if ($RemainingArgs) { & Get-PciInfo @splat @RemainingArgs } else { & Get-PciInfo @splat }
    }
}
