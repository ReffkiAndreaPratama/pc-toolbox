# Statistik PC live untuk widget monitor

$script:MonitorCache = @{ Time = [datetime]::MinValue; Data = $null }

function Get-MonitorStats {
    $age = ((Get-Date) - $script:MonitorCache.Time).TotalSeconds
    if ($script:MonitorCache.Data -and $age -lt 2) { return $script:MonitorCache.Data }

    $stats = @{ ok = $true; time = (Get-Date).ToString('HH:mm:ss') }

    # CPU
    try {
        $cpu = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop
        $stats.cpu = [int]$cpu.PercentProcessorTime
    } catch {
        $stats.cpu = [int](Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average
    }

    # RAM
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $totalMb = [math]::Round($os.TotalVisibleMemorySize / 1024)
        $freeMb = [math]::Round($os.FreePhysicalMemory / 1024)
        $usedMb = $totalMb - $freeMb
        $percent = 0
        if ($totalMb -gt 0) { $percent = [math]::Round($usedMb / $totalMb * 100) }
        $stats.ram = @{ usedMb = $usedMb; totalMb = $totalMb; percent = $percent }
        $uptime = (Get-Date) - $os.LastBootUpTime
        $stats.uptimeHours = [math]::Round($uptime.TotalHours, 1)
        $stats.processes = @(Get-Process -ErrorAction SilentlyContinue).Count
    } catch {
        $stats.ram = @{ usedMb = 0; totalMb = 0; percent = 0 }
    }

    # Disk per drive
    $disks = @()
    try {
        foreach ($d in (Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop)) {
            if (-not $d.Size) { continue }
            $pct = [math]::Round(($d.Size - $d.FreeSpace) / $d.Size * 100)
            $disks += @{
                name    = $d.DeviceID
                freeGb  = [math]::Round($d.FreeSpace / 1GB, 1)
                totalGb = [math]::Round($d.Size / 1GB, 1)
                percent = $pct
            }
        }
    } catch { }
    $stats.disks = $disks

    # Jaringan (total byte per detik semua interface)
    try {
        $net = Get-CimInstance Win32_PerfFormattedData_Tcpip_NetworkInterface -ErrorAction Stop |
            Measure-Object -Property BytesTotalPerSec -Sum
        $stats.netBytesPerSec = [int64]($net.Sum)
    } catch {
        $stats.netBytesPerSec = 0
    }

    # GPU (mayoritas Windows 10/11 punya counter ini)
    try {
        $gpu = Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop |
            Measure-Object -Property UtilizationPercentage -Sum
        $stats.gpu = [int][math]::Min(100, $gpu.Sum)
    } catch {
        $stats.gpu = $null
    }

    # Suhu (sering tidak tersedia tanpa driver/izin admin)
    $stats.tempC = $null
    try {
        $zones = Get-CimInstance -Namespace 'root/wmi' -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop
        if ($zones) {
            $temps = @($zones | ForEach-Object { [math]::Round(($_.CurrentTemperature / 10) - 273.15, 1) })
            $stats.tempC = ($temps | Measure-Object -Maximum).Maximum
        }
    } catch { }

    $script:MonitorCache = @{ Time = (Get-Date); Data = $stats }
    return $stats
}
