# Utilitas file: nama aman, daftar file, duplikat, rapikan, laporan disk

$script:OrganizeCategories = [ordered]@{
    'Gambar'    = @('.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp', '.svg', '.heic', '.tif', '.tiff', '.ico')
    'Dokumen'   = @('.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx', '.txt', '.md', '.csv', '.json', '.xml', '.rtf', '.odt')
    'Video'     = @('.mp4', '.mkv', '.avi', '.mov', '.wmv', '.webm', '.flv', '.m4v')
    'Audio'     = @('.mp3', '.wav', '.flac', '.m4a', '.ogg', '.wma', '.aac')
    'Arsip'     = @('.zip', '.rar', '.7z', '.tar', '.gz', '.bz2', '.xz')
    'Installer' = @('.exe', '.msi', '.msix', '.appx')
}

function Get-SafeFileName {
    param([string]$Name)
    $n = [System.IO.Path]::GetFileName([string]$Name)
    $n = $n -replace '[<>:"/\\|?*\x00-\x1F]', '_'
    $n = $n.Trim().TrimEnd('.')
    if (-not $n -or $n -eq '.' -or $n -eq '..') { $n = 'file' }
    return $n
}

function Get-UniqueFilePath {
    param([string]$Dir, [string]$Name)
    $candidate = Join-Path $Dir $Name
    if (-not (Test-Path -LiteralPath $candidate)) { return $candidate }
    $base = [System.IO.Path]::GetFileNameWithoutExtension($Name)
    $ext = [System.IO.Path]::GetExtension($Name)
    for ($i = 1; $i -lt 1000; $i++) {
        $candidate = Join-Path $Dir ("$base ($i)$ext")
        if (-not (Test-Path -LiteralPath $candidate)) { return $candidate }
    }
    throw "Tidak bisa membuat nama unik untuk $Name"
}

function Get-SharedFiles {
    param([string]$Dir)
    if (-not (Test-Path -LiteralPath $Dir)) { return @() }
    return @(Get-ChildItem -LiteralPath $Dir -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        ForEach-Object {
            @{
                name     = $_.Name
                size     = $_.Length
                modified = $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
            }
        })
}

function Get-DiskReport {
    $drives = @()
    foreach ($d in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        $free = $d.Free
        $used = $d.Used
        if ($null -eq $free -and $null -eq $used) { continue }
        $total = [double]$free + [double]$used
        $percent = 0
        if ($total -gt 0) { $percent = [math]::Round(([double]$used / $total) * 100) }
        $drives += @{
            name    = "$($d.Name):"
            free    = [double]$free
            used    = [double]$used
            total   = $total
            percent = $percent
        }
    }
    return $drives
}

function Get-DuplicateFiles {
    param([string]$Folder, [int]$MaxFiles = 5000)
    $full = [System.IO.Path]::GetFullPath($Folder)
    if (-not (Test-Path -LiteralPath $full -PathType Container)) { throw "Folder tidak ditemukan: $Folder" }

    $files = @(Get-ChildItem -LiteralPath $full -File -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.Length -gt 0 } |
        Select-Object -First $MaxFiles)

    $groups = @()
    $wasted = 0
    $truncated = ($files.Count -ge $MaxFiles)

    foreach ($sizeGroup in ($files | Group-Object Length | Where-Object { $_.Count -gt 1 })) {
        $byHash = @{}
        foreach ($f in $sizeGroup.Group) {
            try { $h = (Get-FileHash -LiteralPath $f.FullName -Algorithm MD5 -ErrorAction Stop).Hash } catch { continue }
            if (-not $byHash.ContainsKey($h)) { $byHash[$h] = @() }
            $byHash[$h] += $f
        }
        foreach ($h in $byHash.Keys) {
            $list = @($byHash[$h])
            if ($list.Count -lt 2) { continue }
            $wasted += ($list[0].Length * ($list.Count - 1))
            $groups += @{
                hash  = $h
                size  = $list[0].Length
                files = @($list | ForEach-Object {
                    @{ path = $_.FullName; modified = $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm') }
                })
            }
        }
    }

    return @{
        folder       = $full
        scanned      = $files.Count
        truncated    = $truncated
        groups       = $groups
        wastedBytes  = $wasted
    }
}

function Get-OrganizePlan {
    param([string]$Folder)
    $full = [System.IO.Path]::GetFullPath($Folder)
    if (-not (Test-Path -LiteralPath $full -PathType Container)) { throw "Folder tidak ditemukan: $Folder" }

    $plan = @()
    foreach ($f in (Get-ChildItem -LiteralPath $full -File -ErrorAction SilentlyContinue)) {
        $ext = $f.Extension.ToLowerInvariant()
        $category = 'Lainnya'
        foreach ($cat in $script:OrganizeCategories.Keys) {
            if ($script:OrganizeCategories[$cat] -contains $ext) { $category = $cat; break }
        }
        $targetDir = Join-Path $full $category
        $target = Get-UniqueFilePath -Dir $targetDir -Name $f.Name
        # .NET Framework tidak punya Path.GetRelativePath - susun manual
        $plan += @{ file = $f.Name; to = (Join-Path $category ([System.IO.Path]::GetFileName($target))) }
    }
    return @{ folder = $full; plan = $plan }
}

function Invoke-OrganizeFolder {
    param([string]$Folder)
    $result = Get-OrganizePlan -Folder $Folder
    $moved = 0
    $errors = @()
    foreach ($item in $result.plan) {
        try {
            $src = Join-Path $result.folder $item.file
            $dst = Join-Path $result.folder $item.to
            $dstDir = Split-Path -Parent $dst
            if (-not (Test-Path -LiteralPath $dstDir)) { New-Item -ItemType Directory -Path $dstDir -Force | Out-Null }
            Move-Item -LiteralPath $src -Destination $dst -ErrorAction Stop
            $moved++
        } catch {
            $errors += "$($item.file): $($_.Exception.Message)"
        }
    }
    return @{ folder = $result.folder; moved = $moved; errors = $errors }
}
