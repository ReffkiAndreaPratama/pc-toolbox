# Routing HTTP untuk PC Toolbox

$script:MaxUploadBytes = 200MB
# Token yang sudah lolos PIN. Dipakai bersama antar-worker runspace dan hilang saat server restart.
if (-not $global:ToolboxAuthTokens) { $global:ToolboxAuthTokens = @{} }

function Get-LanIpAddress {
    try {
        $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
            Sort-Object RouteMetric | Select-Object -First 1
        if ($route) {
            $addr = Get-NetIPAddress -InterfaceIndex $route.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                Select-Object -First 1
            if ($addr -and $addr.IPAddress) { return $addr.IPAddress }
        }
    } catch { }
    try {
        $entry = [System.Net.Dns]::GetHostEntry([System.Net.Dns]::GetHostName())
        $ip = $entry.AddressList |
            Where-Object { $_.AddressFamily -eq 'InterNetwork' -and -not [System.Net.IPAddress]::IsLoopback($_) } |
            Select-Object -First 1
        if ($ip) { return $ip.ToString() }
    } catch { }
    return '127.0.0.1'
}

function Get-JsonBody {
    param($Request)
    $text = Read-BodyText -Request $Request
    if (-not $text.Trim()) { return $null }
    return ($text | ConvertFrom-Json)
}

function Get-ScreenCapture {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bitmap = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.CopyFromScreen($bounds.Left, $bounds.Top, 0, 0, $bitmap.Size)
        $ms = New-Object System.IO.MemoryStream
        $bitmap.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        return @{ bytes = $ms.ToArray(); width = $bounds.Width; height = $bounds.Height; left = $bounds.Left; top = $bounds.Top }
    } finally {
        $graphics.Dispose()
        $bitmap.Dispose()
    }
}

function Invoke-ToolboxRoute {
    param($Request, $Stream, [string]$Root, [int]$Port, [string]$Pin = '')

    $method = $Request.Method
    $path = $Request.Path
    $filesDir = Join-Path $Root 'files'

    try {
        # ---------- auth (PIN opsional) ----------
        if ($path -eq '/api/auth') {
            if ($method -eq 'GET') {
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true; required = [bool]$Pin }
                return
            }
            if ($method -eq 'POST') {
                $payload = Get-JsonBody -Request $Request
                $given = ''
                if ($payload -and $null -ne $payload.pin) { $given = [string]$payload.pin }
                if (-not $Pin) {
                    Send-JsonResponse -Stream $Stream -Data @{ ok = $true; token = '' }
                    return
                }
                if ($given -ceq $Pin) {
                    $token = [guid]::NewGuid().ToString('N')
                    $global:ToolboxAuthTokens[$token] = (Get-Date).ToString('o')
                    Send-JsonResponse -Stream $Stream -Data @{ ok = $true; token = $token }
                } else {
                    Start-Sleep -Milliseconds 700
                    Send-JsonResponse -Stream $Stream -StatusCode 401 -Data @{ ok = $false; message = 'PIN salah' }
                }
                return
            }
            Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Method tidak didukung' }
            return
        }

        if ($Pin -and $path -ne '/api/info') {
            $token = ''
            if ($Request.Headers.ContainsKey('x-toolbox-token')) { $token = [string]$Request.Headers['x-toolbox-token'] }
            elseif ($Request.Query.ContainsKey('token')) { $token = [string]$Request.Query['token'] }
            if (-not $token -or -not $global:ToolboxAuthTokens.ContainsKey($token)) {
                if ($path.StartsWith('/api/') -or $path.StartsWith('/files/')) {
                    Send-JsonResponse -Stream $Stream -StatusCode 401 -Data @{ ok = $false; auth = $true; message = 'PIN diperlukan' }
                    return
                }
            }
        }

        # ---------- info ----------
        if ($path -eq '/api/info') {
            Send-JsonResponse -Stream $Stream -Data @{
                ip       = Get-LanIpAddress
                port     = $Port
                hostname = $env:COMPUTERNAME
                user     = $env:USERNAME
                home     = $env:USERPROFILE
                downloads = Join-Path $env:USERPROFILE 'Downloads'
                version  = '1.2.0'
                pinRequired = [bool]$Pin
            }
            return
        }

        # ---------- clipboard ----------
        if ($path -eq '/api/clipboard') {
            if ($method -eq 'GET') {
                $text = ''
                try { $text = [string](Get-Clipboard -Raw -ErrorAction Stop) } catch { }
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true; text = $text; time = (Get-Date).ToString('HH:mm:ss') }
                return
            }
            if ($method -eq 'POST') {
                $payload = Get-JsonBody -Request $Request
                if ($null -eq $payload -or $null -eq $payload.text) {
                    Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Field "text" wajib ada' }
                    return
                }
                Set-Clipboard -Value ([string]$payload.text)
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true }
                return
            }
            Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Method tidak didukung' }
            return
        }

        # ---------- monitor ----------
        if ($path -eq '/api/monitor') {
            if ($method -ne 'GET') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan GET' }
                return
            }
            Send-JsonResponse -Stream $Stream -Data (Get-MonitorStats)
            return
        }

        # ---------- file sharing ----------
        if ($path -eq '/api/files') {
            if (-not (Test-Path -LiteralPath $filesDir)) { New-Item -ItemType Directory -Path $filesDir -Force | Out-Null }

            if ($method -eq 'GET') {
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true; files = Get-SharedFiles -Dir $filesDir }
                return
            }

            if ($method -eq 'PUT' -or $method -eq 'POST') {
                if ($Request.ContentLength -gt $script:MaxUploadBytes) {
                    Send-JsonResponse -Stream $Stream -StatusCode 413 -Data @{ ok = $false; message = "File terlalu besar (maks $([math]::Round($script:MaxUploadBytes / 1MB)) MB)" }
                    return
                }
                $name = ''
                if ($Request.Query.ContainsKey('name')) { $name = [string]$Request.Query['name'] }
                $name = Get-SafeFileName -Name $name
                $target = Get-UniqueFilePath -Dir $filesDir -Name $name
                Read-BodyToFile -Request $Request -Path $target
                $size = (Get-Item -LiteralPath $target).Length
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true; name = (Split-Path -Leaf $target); size = $size }
                return
            }

            if ($method -eq 'DELETE') {
                $name = ''
                if ($Request.Query.ContainsKey('name')) { $name = [string]$Request.Query['name'] }
                $safe = Get-SafeFileName -Name $name
                $target = Join-Path $filesDir $safe
                if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
                    Send-JsonResponse -Stream $Stream -StatusCode 404 -Data @{ ok = $false; message = 'File tidak ditemukan' }
                    return
                }
                Remove-Item -LiteralPath $target -Force
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true }
                return
            }

            Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Method tidak didukung' }
            return
        }

        if ($path -eq '/api/files/zip') {
            $names = $null
            if ($method -eq 'POST') {
                $payload = Get-JsonBody -Request $Request
                if ($payload -and $payload.names) { $names = @($payload.names | ForEach-Object { [string]$_ }) }
            } elseif ($method -ne 'GET') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan GET atau POST' }
                return
            }
            if (-not (Test-Path -LiteralPath $filesDir)) { New-Item -ItemType Directory -Path $filesDir -Force | Out-Null }
            $items = @(Get-ChildItem -LiteralPath $filesDir -File | Where-Object { $_.Name -ne '.gitkeep' })
            if ($names) {
                $wanted = @($names | ForEach-Object { Get-SafeFileName -Name $_ })
                $items = @($items | Where-Object { $wanted -contains $_.Name })
            }
            if (-not $items.Count) {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Tidak ada file untuk diunduh' }
                return
            }
            $zipPath = Join-Path ([System.IO.Path]::GetTempPath()) ('toolbox-' + [guid]::NewGuid().ToString('N') + '.zip')
            try {
                Compress-Archive -Path ($items | ForEach-Object { $_.FullName }) -DestinationPath $zipPath -Force
                Send-FileResponse -Stream $Stream -Path $zipPath -ContentType 'application/zip' -ExtraHeaders @{
                    'Content-Disposition' = "attachment; filename*=UTF-8''toolbox-files.zip"
                }
            } finally {
                Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
            }
            return
        }

        if ($path -eq '/api/files/open') {
            if ($method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            if (-not (Test-Path -LiteralPath $filesDir)) { New-Item -ItemType Directory -Path $filesDir -Force | Out-Null }
            Start-Process explorer.exe -ArgumentList $filesDir
            Send-JsonResponse -Stream $Stream -Data @{ ok = $true; message = 'Folder dibuka di PC' }
            return
        }

        if ($path -eq '/api/files/disk') {
            Send-JsonResponse -Stream $Stream -Data @{ ok = $true; drives = Get-DiskReport }
            return
        }

        if ($path -eq '/api/files/duplicates') {
            if ($method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            $payload = Get-JsonBody -Request $Request
            $folder = $env:USERPROFILE
            if ($payload -and $payload.folder) { $folder = [string]$payload.folder }
            try {
                $result = Get-DuplicateFiles -Folder $folder
                $result.ok = $true
                Send-JsonResponse -Stream $Stream -Data $result
            } catch {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = $_.Exception.Message }
            }
            return
        }

        if ($path -eq '/api/files/organize') {
            if ($method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            $payload = Get-JsonBody -Request $Request
            $folder = Join-Path $env:USERPROFILE 'Downloads'
            if ($payload -and $payload.folder) { $folder = [string]$payload.folder }
            $dryRun = $true
            if ($payload -and $payload.PSObject.Properties.Name -contains 'dryRun') { $dryRun = [bool]$payload.dryRun }
            try {
                if ($dryRun) {
                    $result = Get-OrganizePlan -Folder $folder
                    $result.ok = $true
                    $result.dryRun = $true
                } else {
                    $result = Invoke-OrganizeFolder -Folder $folder
                    $result.ok = $true
                    $result.dryRun = $false
                }
                Send-JsonResponse -Stream $Stream -Data $result
            } catch {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = $_.Exception.Message }
            }
            return
        }

        # ---------- upload resumable (chunked) ----------
        if ($path -eq '/api/upload/init') {
            if ($method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            $payload = Get-JsonBody -Request $Request
            if (-not $payload -or -not $payload.name) {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Field "name" wajib ada' }
                return
            }
            $name = Get-SafeFileName -Name ([string]$payload.name)
            $size = 0
            try { $size = [int64]$payload.size } catch { $size = 0 }
            if ($size -le 0) {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Ukuran file tidak valid' }
                return
            }
            $maxResume = 5GB
            if ($size -gt $maxResume) {
                Send-JsonResponse -Stream $Stream -StatusCode 413 -Data @{ ok = $false; message = 'File terlalu besar (maks 5 GB)' }
                return
            }
            $uploadId = [guid]::NewGuid().ToString('N')
            $uploadDir = Join-Path (Join-Path $Root 'data') ('uploads\' + $uploadId)
            New-Item -ItemType Directory -Path $uploadDir -Force | Out-Null
            $chunkSize = 4MB
            $meta = @{ name = $name; size = $size; chunkSize = $chunkSize; createdAt = (Get-Date).ToString('o') }
            ($meta | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath (Join-Path $uploadDir 'meta.json') -Encoding UTF8
            Send-JsonResponse -Stream $Stream -Data @{ ok = $true; uploadId = $uploadId; chunkSize = $chunkSize }
            return
        }
        if ($path -eq '/api/upload/chunk') {
            if ($method -ne 'PUT' -and $method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan PUT' }
                return
            }
            $uploadId = ''
            if ($Request.Query.ContainsKey('uploadId')) { $uploadId = [string]$Request.Query['uploadId'] }
            $idxStr = ''
            if ($Request.Query.ContainsKey('index')) { $idxStr = [string]$Request.Query['index'] }
            if (-not $uploadId -or $uploadId -notmatch '^[a-f0-9]{32}$') {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'uploadId tidak valid' }
                return
            }
            $index = -1
            if (-not [int]::TryParse($idxStr, [ref]$index) -or $index -lt 0) {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'index tidak valid' }
                return
            }
            $uploadDir = Join-Path (Join-Path $Root 'data') ('uploads\' + $uploadId)
            if (-not (Test-Path -LiteralPath $uploadDir)) {
                Send-JsonResponse -Stream $Stream -StatusCode 404 -Data @{ ok = $false; message = 'Upload tidak ditemukan' }
                return
            }
            $chunkFile = Join-Path $uploadDir ("chunk_{0}.part" -f $index)
            try {
                Read-BodyToFile -Request $Request -Path $chunkFile
                $received = (Get-Item -LiteralPath $chunkFile).Length
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true; index = $index; received = $received }
            } catch {
                Send-JsonResponse -Stream $Stream -StatusCode 500 -Data @{ ok = $false; message = $_.Exception.Message }
            }
            return
        }
        if ($path -eq '/api/upload/status') {
            if ($method -ne 'GET') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan GET' }
                return
            }
            $uploadId = ''
            if ($Request.Query.ContainsKey('uploadId')) { $uploadId = [string]$Request.Query['uploadId'] }
            if (-not $uploadId -or $uploadId -notmatch '^[a-f0-9]{32}$') {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'uploadId tidak valid' }
                return
            }
            $uploadDir = Join-Path (Join-Path $Root 'data') ('uploads\' + $uploadId)
            if (-not (Test-Path -LiteralPath $uploadDir)) {
                Send-JsonResponse -Stream $Stream -StatusCode 404 -Data @{ ok = $false; message = 'Upload tidak ditemukan' }
                return
            }
            $metaPath = Join-Path $uploadDir 'meta.json'
            if (-not (Test-Path -LiteralPath $metaPath)) {
                Send-JsonResponse -Stream $Stream -StatusCode 404 -Data @{ ok = $false; message = 'Meta tidak ditemukan' }
                return
            }
            $meta = Get-Content -LiteralPath $metaPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $uploaded = @()
            Get-ChildItem -LiteralPath $uploadDir -File -Filter 'chunk_*.part' -ErrorAction SilentlyContinue | ForEach-Object {
                if ($_.Name -match '^chunk_(\d+)\.part$') { $uploaded += [int]$Matches[1] }
            }
            $uploaded = @($uploaded | Sort-Object)
            Send-JsonResponse -Stream $Stream -Data @{ ok = $true; uploadId = $uploadId; name = $meta.name; size = [int64]$meta.size; chunkSize = [int64]$meta.chunkSize; uploaded = $uploaded }
            return
        }
        if ($path -eq '/api/upload/finalize') {
            if ($method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            $uploadId = ''
            if ($Request.Query.ContainsKey('uploadId')) { $uploadId = [string]$Request.Query['uploadId'] }
            if (-not $uploadId -or $uploadId -notmatch '^[a-f0-9]{32}$') {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'uploadId tidak valid' }
                return
            }
            $uploadDir = Join-Path (Join-Path $Root 'data') ('uploads\' + $uploadId)
            if (-not (Test-Path -LiteralPath $uploadDir)) {
                Send-JsonResponse -Stream $Stream -StatusCode 404 -Data @{ ok = $false; message = 'Upload tidak ditemukan' }
                return
            }
            $metaPath = Join-Path $uploadDir 'meta.json'
            if (-not (Test-Path -LiteralPath $metaPath)) {
                Send-JsonResponse -Stream $Stream -StatusCode 404 -Data @{ ok = $false; message = 'Meta tidak ditemukan' }
                return
            }
            $meta = Get-Content -LiteralPath $metaPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $chunkSize = [int64]$meta.chunkSize
            $totalSize = [int64]$meta.size
            $totalChunks = [int][Math]::Ceiling([double]$totalSize / [double]$chunkSize)
            if ($totalChunks -lt 0) { $totalChunks = 0 }
            for ($i = 0; $i -lt $totalChunks; $i++) {
                $cf = Join-Path $uploadDir ("chunk_{0}.part" -f $i)
                if (-not (Test-Path -LiteralPath $cf)) {
                    Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = "Chunk $i belum lengkap" }
                    return
                }
            }
            $filesDir = Join-Path $Root 'files'
            if (-not (Test-Path -LiteralPath $filesDir)) { New-Item -ItemType Directory -Path $filesDir -Force | Out-Null }
            $target = Get-UniqueFilePath -Dir $filesDir -Name ([string]$meta.name)
            try {
                $out = [System.IO.File]::Create($target)
                try {
                    for ($i = 0; $i -lt $totalChunks; $i++) {
                        $cf = Join-Path $uploadDir ("chunk_{0}.part" -f $i)
                        $bytes = [System.IO.File]::ReadAllBytes($cf)
                        $out.Write($bytes, 0, $bytes.Length)
                    }
                } finally { $out.Close() }
                $finalSize = (Get-Item -LiteralPath $target).Length
                if ($finalSize -ne $totalSize) {
                    Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
                    Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = "Ukuran akhir tidak cocok (diharapkan $totalSize, dapat $finalSize)" }
                    return
                }
                Remove-Item -LiteralPath $uploadDir -Recurse -Force -ErrorAction SilentlyContinue
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true; name = (Split-Path -Leaf $target); size = $finalSize }
            } catch {
                Send-JsonResponse -Stream $Stream -StatusCode 500 -Data @{ ok = $false; message = $_.Exception.Message }
            }
            return
        }
        if ($path -eq '/api/upload/cancel') {
            if ($method -ne 'POST' -and $method -ne 'DELETE') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            $uploadId = ''
            if ($Request.Query.ContainsKey('uploadId')) { $uploadId = [string]$Request.Query['uploadId'] }
            if (-not $uploadId -or $uploadId -notmatch '^[a-f0-9]{32}$') {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'uploadId tidak valid' }
                return
            }
            $uploadDir = Join-Path (Join-Path $Root 'data') ('uploads\' + $uploadId)
            if (Test-Path -LiteralPath $uploadDir) {
                Remove-Item -LiteralPath $uploadDir -Recurse -Force -ErrorAction SilentlyContinue
            }
            Send-JsonResponse -Stream $Stream -Data @{ ok = $true }
            return
        }

        # ---------- unduh file dari folder share ----------
        if ($path.StartsWith('/files/')) {
            $name = [System.Uri]::UnescapeDataString($path.Substring(7))
            $safe = Get-SafeFileName -Name $name
            $target = Join-Path $filesDir $safe
            if (Test-Path -LiteralPath $target -PathType Leaf) {
                $ext = [System.IO.Path]::GetExtension($target).ToLowerInvariant()
                $mime = 'application/octet-stream'
                if ($script:MimeTypes.ContainsKey($ext)) { $mime = $script:MimeTypes[$ext] }
                $encoded = [System.Uri]::EscapeDataString($safe)
                Send-FileResponse -Stream $Stream -Path $target -ContentType $mime -ExtraHeaders @{
                    'Content-Disposition' = "attachment; filename*=UTF-8''$encoded"
                }
                return
            }
            Send-HttpResponse -Stream $Stream -StatusCode 404 -ContentType 'text/plain; charset=utf-8' -Body ([System.Text.Encoding]::UTF8.GetBytes('File tidak ditemukan'))
            return
        }

        # ---------- notifikasi ----------
        if ($path -eq '/api/notify') {
            if (-not $script:NotifyPath) { Initialize-NotifyStore -Path (Join-Path $Root 'data\notifications.json') }
            if ($method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            $payload = Get-JsonBody -Request $Request
            $titleValue = 'Notifikasi'
            $textValue = ''
            if ($payload) {
                if ($payload.title) { $titleValue = [string]$payload.title }
                if ($payload.text) { $textValue = [string]$payload.text }
            }
            if (-not $textValue) {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Field "text" wajib ada' }
                return
            }
            $showed = Send-PcToast -Title $titleValue -Text $textValue
            $entry = Add-Notification -Title $titleValue -Text $textValue
            Send-JsonResponse -Stream $Stream -Data @{ ok = $true; shown = $showed; notification = $entry }
            return
        }

        if ($path -eq '/api/notifications') {
            if (-not $script:NotifyPath) { Initialize-NotifyStore -Path (Join-Path $Root 'data\notifications.json') }
            if ($method -ne 'GET') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan GET' }
                return
            }
            Send-JsonResponse -Stream $Stream -Data @{ ok = $true; notifications = @(Get-Notifications) }
            return
        }

        # ---------- kontrol PC (mini-VNC) ----------
        if ($path -eq '/api/screen') {
            if ($method -ne 'GET') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan GET' }
                return
            }
            $capture = Get-ScreenCapture
            Send-HttpResponse -Stream $Stream -StatusCode 200 -ContentType 'image/png' -Body $capture.bytes -ExtraHeaders @{
                'X-Screen-Width'  = [string]$capture.width
                'X-Screen-Height' = [string]$capture.height
                'X-Screen-Left'   = [string]$capture.left
                'X-Screen-Top'    = [string]$capture.top
            }
            return
        }

        if ($path -eq '/api/mouse') {
            if ($method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            $payload = Get-JsonBody -Request $Request
            try {
                $x = [int]($payload.x); $y = [int]($payload.y)
                $action = 'click'
                if ($payload.action) { $action = [string]$payload.action }
                $delta = 0
                if ($null -ne $payload.delta) { $delta = [int]$payload.delta }
                Invoke-MouseAction -X $x -Y $y -Action $action -Delta $delta
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true }
            } catch {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = $_.Exception.Message }
            }
            return
        }

        if ($path -eq '/api/type') {
            if ($method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            $payload = Get-JsonBody -Request $Request
            Invoke-TypeText -Text ([string]$payload.text)
            Send-JsonResponse -Stream $Stream -Data @{ ok = $true }
            return
        }

        if ($path -eq '/api/hotkey') {
            if ($method -ne 'POST') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan POST' }
                return
            }
            $payload = Get-JsonBody -Request $Request
            try {
                Invoke-HotkeyCombo -Keys ([string]$payload.keys)
                Send-JsonResponse -Stream $Stream -Data @{ ok = $true }
            } catch {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = $_.Exception.Message }
            }
            return
        }

        # ---------- pencarian file ----------
        if ($path -eq '/api/search') {
            if ($method -ne 'GET') {
                Send-JsonResponse -Stream $Stream -StatusCode 405 -Data @{ ok = $false; message = 'Gunakan GET' }
                return
            }
            $query = ''
            if ($Request.Query.ContainsKey('q')) { $query = [string]$Request.Query['q'] }
            $safeQuery = $query -replace '[\[\]\*\?\"]', ''
            if ($safeQuery.Trim().Length -lt 2) {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Kata kunci minimal 2 karakter' }
                return
            }
            $searchRoot = $env:USERPROFILE
            $limit = 40
            $results = @()
            try {
                $found = Get-ChildItem -LiteralPath $searchRoot -Recurse -File -ErrorAction SilentlyContinue -Filter "*$safeQuery*" |
                    Select-Object -First $limit
                foreach ($item in $found) {
                    $results += @{
                        path     = $item.FullName
                        name     = $item.Name
                        size     = $item.Length
                        modified = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
                    }
                }
            } catch { }
            Send-JsonResponse -Stream $Stream -Data @{ ok = $true; query = $safeQuery; root = $searchRoot; results = $results }
            return
        }

        if ($path -eq '/api/search/download') {
            $target = ''
            if ($Request.Query.ContainsKey('path')) { $target = [string]$Request.Query['path'] }
            if (-not $target) {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Path kosong' }
                return
            }
            try { $full = [System.IO.Path]::GetFullPath($target) } catch {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Path tidak valid' }
                return
            }
            $rootFull = [System.IO.Path]::GetFullPath($env:USERPROFILE).TrimEnd('\')
            if (-not $full.StartsWith($rootFull + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
                Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Di luar folder aman (hanya folder pengguna)' }
                return
            }
            if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
                Send-JsonResponse -Stream $Stream -StatusCode 404 -Data @{ ok = $false; message = 'File tidak ditemukan' }
                return
            }
            $ext = [System.IO.Path]::GetExtension($full).ToLowerInvariant()
            $mime = 'application/octet-stream'
            if ($script:MimeTypes.ContainsKey($ext)) { $mime = $script:MimeTypes[$ext] }
            $encoded = [System.Uri]::EscapeDataString([System.IO.Path]::GetFileName($full))
            Send-HttpResponse -Stream $Stream -StatusCode 200 -ContentType $mime -Body ([System.IO.File]::ReadAllBytes($full)) -ExtraHeaders @{
                'Content-Disposition' = "attachment; filename*=UTF-8''$encoded"
            }
            return
        }

        # ---------- static ----------
        if ($path -eq '/') { $path = '/index.html' }

        if ($path -match '\.\.') {
            Send-JsonResponse -Stream $Stream -StatusCode 400 -Data @{ ok = $false; message = 'Path tidak valid' }
            return
        }

        $relative = $path.TrimStart('/') -replace '/', [System.IO.Path]::DirectorySeparatorChar
        $full = Join-Path (Join-Path $Root 'public') $relative
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $ext = [System.IO.Path]::GetExtension($full).ToLowerInvariant()
            $mime = 'application/octet-stream'
            if ($script:MimeTypes.ContainsKey($ext)) { $mime = $script:MimeTypes[$ext] }
            $bytes = [System.IO.File]::ReadAllBytes($full)
            Send-HttpResponse -Stream $Stream -StatusCode 200 -ContentType $mime -Body $bytes
            return
        }

        Send-HttpResponse -Stream $Stream -StatusCode 404 -ContentType 'text/plain; charset=utf-8' -Body ([System.Text.Encoding]::UTF8.GetBytes('Not found'))
    } catch {
        try { Send-JsonResponse -Stream $Stream -StatusCode 500 -Data @{ ok = $false; message = $_.Exception.Message } } catch { }
    }
}

