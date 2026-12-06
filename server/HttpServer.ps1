# Minimal HTTP server built on TcpListener (no admin / URL ACL needed)
# Body request TIDAK dibaca otomatis: route memutuskan sendiri (teks vs file besar).

$script:MimeTypes = @{
    '.html'        = 'text/html; charset=utf-8'
    '.css'         = 'text/css; charset=utf-8'
    '.js'          = 'application/javascript; charset=utf-8'
    '.json'        = 'application/json; charset=utf-8'
    '.svg'         = 'image/svg+xml'
    '.png'         = 'image/png'
    '.ico'         = 'image/x-icon'
    '.webmanifest' = 'application/manifest+json'
    '.txt'         = 'text/plain; charset=utf-8'
    '.md'          = 'text/markdown; charset=utf-8'
    '.pdf'         = 'application/pdf'
    '.jpg'         = 'image/jpeg'
    '.jpeg'        = 'image/jpeg'
    '.gif'         = 'image/gif'
    '.webp'        = 'image/webp'
    '.mp3'         = 'audio/mpeg'
    '.mp4'         = 'video/mp4'
    '.zip'         = 'application/zip'
}

function Read-HttpLine {
    param($Stream)
    $bytes = [System.Collections.Generic.List[byte]]::new()
    while ($true) {
        $b = $Stream.ReadByte()
        if ($b -lt 0) { return $null }
        if ($b -eq 10) { break }        # LF akhir baris
        if ($b -eq 13) { continue }     # buang CR
        $bytes.Add([byte]$b)
    }
    return [System.Text.Encoding]::ASCII.GetString($bytes.ToArray())
}

function Read-HttpRequest {
    param($Stream)
    $buffered = [System.IO.BufferedStream]::new($Stream)

    $requestLine = Read-HttpLine -Stream $buffered
    if ([string]::IsNullOrEmpty($requestLine)) { return $null }

    $parts = $requestLine -split ' '
    if ($parts.Length -lt 2) { return $null }
    $method = $parts[0].ToUpperInvariant()
    $rawTarget = $parts[1]

    $headers = @{}
    while ($true) {
        $line = Read-HttpLine -Stream $buffered
        if ($null -eq $line -or $line -eq '') { break }
        $idx = $line.IndexOf(':')
        if ($idx -gt 0) {
            $name = $line.Substring(0, $idx).Trim().ToLowerInvariant()
            $value = $line.Substring($idx + 1).Trim()
            $headers[$name] = $value
        }
    }

    $contentLength = 0
    if ($headers.ContainsKey('content-length')) {
        [void][int64]::TryParse($headers['content-length'], [ref]$contentLength)
    }

    $path = $rawTarget
    $queryString = ''
    $qIdx = $rawTarget.IndexOf('?')
    if ($qIdx -ge 0) {
        $path = $rawTarget.Substring(0, $qIdx)
        $queryString = $rawTarget.Substring($qIdx + 1)
    }
    $path = [System.Uri]::UnescapeDataString($path)

    $query = @{}
    if ($queryString) {
        foreach ($pair in $queryString.Split('&')) {
            if (-not $pair) { continue }
            $kv = $pair.Split('=', 2)
            $key = [System.Uri]::UnescapeDataString($kv[0])
            if ($kv.Length -gt 1) { $query[$key] = [System.Uri]::UnescapeDataString($kv[1]) } else { $query[$key] = '' }
        }
    }

    return @{
        Method        = $method
        Path          = $path
        Query         = $query
        Headers       = $headers
        Stream        = $buffered
        ContentLength = $contentLength
    }
}

function Read-BodyText {
    param($Request)
    if ($Request.ContentLength -le 0) { return '' }
    $bytes = New-Object byte[] $Request.ContentLength
    $read = 0
    while ($read -lt $Request.ContentLength) {
        $n = $Request.Stream.Read($bytes, $read, $Request.ContentLength - $read)
        if ($n -le 0) { break }
        $read += $n
    }
    return [System.Text.Encoding]::UTF8.GetString($bytes, 0, $read)
}

function Read-BodyToFile {
    param($Request, [string]$Path)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $fs = [System.IO.File]::Create($Path)
    try {
        $buffer = New-Object byte[] 65536
        $remaining = $Request.ContentLength
        while ($remaining -gt 0) {
            $want = [int][Math]::Min($buffer.Length, $remaining)
            $n = $Request.Stream.Read($buffer, 0, $want)
            if ($n -le 0) { break }
            $fs.Write($buffer, 0, $n)
            $remaining -= $n
        }
    } finally {
        $fs.Close()
    }
}

function Send-HttpResponse {
    param($Stream, [int]$StatusCode, [string]$ContentType, [byte[]]$Body, [hashtable]$ExtraHeaders)
    if ($null -eq $Body) { $Body = [byte[]]@() }

    $reasons = @{
        200 = 'OK'; 201 = 'Created'; 204 = 'No Content'; 400 = 'Bad Request'
        401 = 'Unauthorized'; 404 = 'Not Found'; 405 = 'Method Not Allowed'
        413 = 'Payload Too Large'; 500 = 'Internal Server Error'
    }
    $reason = $reasons[$StatusCode]
    if (-not $reason) { $reason = 'OK' }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("HTTP/1.1 $StatusCode $reason")
    if ($ContentType) { $lines.Add("Content-Type: $ContentType") }
    $lines.Add("Content-Length: $($Body.Length)")
    $lines.Add('Connection: close')
    $lines.Add('Cache-Control: no-store')
    $lines.Add('Access-Control-Allow-Origin: *')
    if ($ExtraHeaders) {
        foreach ($k in $ExtraHeaders.Keys) { $lines.Add("${k}: $($ExtraHeaders[$k])") }
    }
    $lines.Add('')
    $lines.Add('')

    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes(($lines -join "`r`n"))
    $Stream.Write($headerBytes, 0, $headerBytes.Length)
    if ($Body.Length -gt 0) { $Stream.Write($Body, 0, $Body.Length) }
    $Stream.Flush()
}

function Send-JsonResponse {
    param($Stream, $Data, [int]$StatusCode = 200)
    $json = $Data | ConvertTo-Json -Depth 30 -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    Send-HttpResponse -Stream $Stream -StatusCode $StatusCode -ContentType 'application/json; charset=utf-8' -Body $bytes
}

function Send-FileResponse {
    # Kirim file per potongan (streaming) supaya file besar tidak masuk memori sekaligus.
    param($Stream, [string]$Path, [string]$ContentType, [hashtable]$ExtraHeaders)
    $file = [System.IO.FileInfo]::new($Path)
    $length = $file.Length

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('HTTP/1.1 200 OK')
    if ($ContentType) { $lines.Add("Content-Type: $ContentType") }
    $lines.Add("Content-Length: $length")
    $lines.Add('Connection: close')
    $lines.Add('Cache-Control: no-store')
    if ($ExtraHeaders) {
        foreach ($k in $ExtraHeaders.Keys) { $lines.Add("${k}: $($ExtraHeaders[$k])") }
    }
    $lines.Add('')
    $lines.Add('')

    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes(($lines -join "`r`n"))
    $Stream.Write($headerBytes, 0, $headerBytes.Length)

    $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $buffer = New-Object byte[] 65536
        while (($n = $fs.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $Stream.Write($buffer, 0, $n)
        }
    } finally {
        $fs.Close()
    }
    $Stream.Flush()
}

function Start-ToolboxServer {
    # Server paralel: tiap koneksi ditangani worker runspace STA (clipboard butuh STA).
    param([int]$Port, [string]$Root, [string]$Pin = '', [int]$MaxWorkers = 6)

    $sharedTokens = [hashtable]::Synchronized(@{})
    $free = [System.Collections.Queue]::new()
    $pending = [System.Collections.Generic.List[object]]::new()
    $created = 0

    $dispatch = @'
param($client, $root, $port, $pin)
$ProgressPreference = 'SilentlyContinue'
try {
    . (Join-Path $root 'server\HttpServer.ps1')
    . (Join-Path $root 'server\Routes.ps1')
    . (Join-Path $root 'actions\FileTools.ps1')
    . (Join-Path $root 'actions\Monitor.ps1')
    . (Join-Path $root 'actions\Input.ps1')
    . (Join-Path $root 'actions\Notify.ps1')
    $client.ReceiveTimeout = 30000
    $client.SendTimeout = 30000
    $stream = $client.GetStream()
    $request = Read-HttpRequest -Stream $stream
    if ($request) {
        Invoke-ToolboxRoute -Request $request -Stream $stream -Root $root -Port $port -Pin $pin
    }
} catch {
} finally {
    $client.Close()
}
'@

    function Clear-FinishedRequests {
        for ($i = $pending.Count - 1; $i -ge 0; $i--) {
            $item = $pending[$i]
            if ($item.Handle.IsCompleted) {
                try { $item.PS.EndInvoke($item.Handle) } catch { }
                $item.PS.Dispose()
                $free.Enqueue($item.Runspace)
                $pending.RemoveAt($i)
            }
        }
    }

    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, $Port)
    $listener.Start()
    try {
        while ($true) {
            $client = $listener.AcceptTcpClient()
            Clear-FinishedRequests

            $rs = $null
            while ($true) {
                if ($free.Count -gt 0) { $rs = $free.Dequeue(); break }
                if ($created -lt $MaxWorkers) {
                    $rs = [runspacefactory]::CreateRunspace()
                    $rs.ApartmentState = 'STA'
                    $rs.ThreadOptions = 'ReuseThread'
                    $rs.Open()
                    $rs.SessionStateProxy.SetVariable('ToolboxAuthTokens', $sharedTokens)
                    $created++
                    break
                }
                Start-Sleep -Milliseconds 20
                Clear-FinishedRequests
            }

            $ps = [powershell]::Create()
            $ps.Runspace = $rs
            [void]$ps.AddScript($dispatch).AddArgument($client).AddArgument($Root).AddArgument($Port).AddArgument($Pin)
            $handle = $ps.BeginInvoke()
            $pending.Add([pscustomobject]@{ PS = $ps; Handle = $handle; Runspace = $rs })
        }
    } finally {
        $listener.Stop()
        foreach ($item in $pending) {
            try { $item.PS.Stop(); $item.PS.Dispose() } catch { }
        }
        while ($free.Count -gt 0) {
            $rs = $free.Dequeue()
            try { $rs.Close(); $rs.Dispose() } catch { }
        }
    }
}
