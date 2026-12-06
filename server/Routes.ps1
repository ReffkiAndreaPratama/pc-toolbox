# Routing HTTP untuk PC Toolbox

$script:MaxUploadBytes = 200MB
# Token yang sudah lolos PIN (disimpan di memori; hilang saat server restart)
$script:AuthTokens = @{}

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
                    $script:AuthTokens[$token] = (Get-Date).ToString('o')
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
            if (-not $token -or -not $script:AuthTokens.ContainsKey($token)) {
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
                version  = '1.1.0'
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

        # ---------- unduh file dari folder share ----------
        if ($path.StartsWith('/files/')) {
            $name = [System.Uri]::UnescapeDataString($path.Substring(7))
            $safe = Get-SafeFileName -Name $name
            $target = Join-Path $filesDir $safe
            if (Test-Path -LiteralPath $target -PathType Leaf) {
                $ext = [System.IO.Path]::GetExtension($target).ToLowerInvariant()
                $mime = 'application/octet-stream'
                if ($script:MimeTypes.ContainsKey($ext)) { $mime = $script:MimeTypes[$ext] }
                $bytes = [System.IO.File]::ReadAllBytes($target)
                $encoded = [System.Uri]::EscapeDataString($safe)
                Send-HttpResponse -Stream $Stream -StatusCode 200 -ContentType $mime -Body $bytes -ExtraHeaders @{
                    'Content-Disposition' = "attachment; filename*=UTF-8''$encoded"
                }
                return
            }
            Send-HttpResponse -Stream $Stream -StatusCode 404 -ContentType 'text/plain; charset=utf-8' -Body ([System.Text.Encoding]::UTF8.GetBytes('File tidak ditemukan'))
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
