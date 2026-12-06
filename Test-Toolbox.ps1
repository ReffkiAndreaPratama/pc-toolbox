# Tes mandiri PC Toolbox
# Pakai: powershell -ExecutionPolicy Bypass -File .\Test-Toolbox.ps1

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Port = 18740
$Base = "http://localhost:$Port"
$script:Pass = 0
$script:Fail = 0
$script:BackupClip = $null
$script:ServerFiles = @()

function Test-Item {
    param([string]$Name, [scriptblock]$Body)
    try {
        & $Body
        Write-Host "  PASS  $Name" -ForegroundColor Green
        $script:Pass++
    } catch {
        Write-Host "  FAIL  $Name" -ForegroundColor Red
        Write-Host "        $($_.Exception.Message)" -ForegroundColor DarkRed
        $script:Fail++
    }
}

function Start-TestServer {
    param([int]$Port, [string]$Pin)
    $launcher = Join-Path $Root 'Start-Toolbox.ps1'
    $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Port {1} -NoBrowser' -f $launcher, $Port
    if ($Pin) { $argLine += ' -Pin "{0}"' -f $Pin }
    $outFile = Join-Path $env:TEMP ('toolbox_selftest_' + [guid]::NewGuid().ToString('N') + '.out')
    $errFile = $outFile -replace '\.out$', '.err'
    $script:ServerFiles += $outFile, $errFile
    $proc = Start-Process powershell -ArgumentList $argLine -PassThru -WindowStyle Hidden -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    return @{ Proc = $proc; Out = $outFile; Err = $errFile }
}

function Wait-TestServer {
    param([int]$Port, $Server)
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Milliseconds 500
        if ($Server.Proc.HasExited) { throw "Server tes berhenti terlalu cepat (exit code $($Server.Proc.ExitCode))" }
        $client = [System.Net.Sockets.TcpClient]::new()
        try {
            $async = $client.ConnectAsync('127.0.0.1', $Port)
            if ($async.Wait(1000) -and $client.Connected) { return }
        } catch { } finally { $client.Dispose() }
    }
    $diag = ''
    if (Test-Path $Server.Out) { $diag += "`n" + (Get-Content $Server.Out -Raw) }
    if (Test-Path $Server.Err) { $diag += "`n" + (Get-Content $Server.Err -Raw) }
    throw "Server tidak siap di port $Port$diag"
}

function Stop-TestServer {
    param($Server)
    if ($Server -and $Server.Proc -and -not $Server.Proc.HasExited) {
        Stop-Process -Id $Server.Proc.Id -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 300
    }
}

Write-Host ''
Write-Host '  PC Toolbox - Tes Mandiri' -ForegroundColor Cyan
Write-Host '  ------------------------' -ForegroundColor Cyan
Write-Host ''

$server = $null
$tmp = Join-Path $env:TEMP ('toolbox_test_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

try {
    # ================= fase 1: tanpa PIN =================
    $server = Start-TestServer -Port $Port
    Wait-TestServer -Port $Port -Server $server

    Test-Item 'API info merespons' {
        $info = Invoke-RestMethod "$Base/api/info"
        if (-not $info.port) { throw 'field port tidak ada' }
        if ($info.pinRequired) { throw 'pinRequired seharusnya false tanpa PIN' }
    }

    Test-Item 'UI & aset statis tersedia' {
        $html = (Invoke-WebRequest "$Base/" -UseBasicParsing).Content
        if ($html -notmatch 'PC Toolbox') { throw 'index.html tidak valid' }
        $css = (Invoke-WebRequest "$Base/css/style.css" -UseBasicParsing).Content
        if ($css -notmatch '--lime') { throw 'style.css tidak valid' }
        $js = (Invoke-WebRequest "$Base/js/app.js" -UseBasicParsing).Content
        if ($js -notmatch 'uploadOne') { throw 'app.js tidak valid' }
        $i18n = (Invoke-WebRequest "$Base/js/i18n.js" -UseBasicParsing).Content
        if ($i18n -notmatch 'window.I18N') { throw 'i18n.js tidak valid' }
        $manifest = Invoke-RestMethod "$Base/manifest.webmanifest"
        if ($manifest.name -ne 'PC Toolbox') { throw 'manifest.webmanifest tidak valid' }
    }

    Test-Item 'Upload, daftar, unduh, hapus file' {
        $src = Join-Path $tmp 'uji.bin'
        $bytes = New-Object byte[] 50000
        [System.Random]::new(7).NextBytes($bytes)
        [System.IO.File]::WriteAllBytes($src, $bytes)
        $hash = (Get-FileHash $src -Algorithm MD5).Hash

        $up = Invoke-RestMethod "$Base/api/files?name=uji.bin" -Method Put -InFile $src -ContentType 'application/octet-stream'
        if (-not $up.ok) { throw 'upload gagal' }

        $list = Invoke-RestMethod "$Base/api/files"
        if (-not ($list.files | Where-Object { $_.name -eq 'uji.bin' })) { throw 'file tidak muncul di daftar' }

        $dl = Join-Path $tmp 'uji-unduh.bin'
        Invoke-WebRequest "$Base/files/uji.bin" -OutFile $dl | Out-Null
        if ((Get-FileHash $dl -Algorithm MD5).Hash -ne $hash) { throw 'isi file berubah setelah unduh' }

        $del = Invoke-RestMethod "$Base/api/files?name=uji.bin" -Method Delete
        if (-not $del.ok) { throw 'hapus gagal' }
        $list = Invoke-RestMethod "$Base/api/files"
        if ($list.files | Where-Object { $_.name -eq 'uji.bin' }) { throw 'file masih ada setelah dihapus' }
    }

    Test-Item 'Unduh file besar (streaming) tetap utuh' {        $src = Join-Path $tmp 'besar.bin'
        $bytes = New-Object byte[] (12MB)
        [System.Random]::new(11).NextBytes($bytes)
        [System.IO.File]::WriteAllBytes($src, $bytes)
        $hash = (Get-FileHash $src -Algorithm MD5).Hash

        Invoke-RestMethod "$Base/api/files?name=besar.bin" -Method Put -InFile $src -ContentType 'application/octet-stream' | Out-Null
        $dl = Join-Path $tmp 'besar-unduh.bin'
        Invoke-WebRequest "$Base/files/besar.bin" -OutFile $dl | Out-Null
        if ((Get-FileHash $dl -Algorithm MD5).Hash -ne $hash) { throw 'hash file besar tidak cocok' }
        Invoke-RestMethod "$Base/api/files?name=besar.bin" -Method Delete | Out-Null
    }

    Test-Item 'Unduh semua file sebagai ZIP' {
        $zipA = Join-Path $tmp 'zip-a.txt'
        $zipB = Join-Path $tmp 'zip-b.txt'
        'aaa' | Set-Content $zipA
        'bbb' | Set-Content $zipB
        Invoke-RestMethod "$Base/api/files?name=zip-a.txt" -Method Put -InFile $zipA | Out-Null
        Invoke-RestMethod "$Base/api/files?name=zip-b.txt" -Method Put -InFile $zipB | Out-Null

        $zipOut = Join-Path $tmp 'semua.zip'
        Invoke-WebRequest "$Base/api/files/zip" -OutFile $zipOut | Out-Null
        $extract = Join-Path $tmp 'zip-extract'
        Expand-Archive -Path $zipOut -DestinationPath $extract -Force
        if (-not (Test-Path (Join-Path $extract 'zip-a.txt'))) { throw 'zip-a.txt tidak ada di dalam zip' }
        if (-not (Test-Path (Join-Path $extract 'zip-b.txt'))) { throw 'zip-b.txt tidak ada di dalam zip' }

        Invoke-RestMethod "$Base/api/files?name=zip-a.txt" -Method Delete | Out-Null
        Invoke-RestMethod "$Base/api/files?name=zip-b.txt" -Method Delete | Out-Null
    }

    Test-Item 'Unduh ZIP hanya file terpilih (POST)' {
        $selA = Join-Path $tmp 'sel-a.txt'
        $selB = Join-Path $tmp 'sel-b.txt'
        'aaa' | Set-Content $selA
        'bbb' | Set-Content $selB
        Invoke-RestMethod "$Base/api/files?name=sel-a.txt" -Method Put -InFile $selA | Out-Null
        Invoke-RestMethod "$Base/api/files?name=sel-b.txt" -Method Put -InFile $selB | Out-Null

        $zipOut = Join-Path $tmp 'sebagian.zip'
        Invoke-WebRequest "$Base/api/files/zip" -Method Post -Body (@{ names = @('sel-a.txt') } | ConvertTo-Json) -ContentType 'application/json' -OutFile $zipOut | Out-Null
        $extract = Join-Path $tmp 'zip-extract-sel'
        Expand-Archive -Path $zipOut -DestinationPath $extract -Force
        if (-not (Test-Path (Join-Path $extract 'sel-a.txt'))) { throw 'sel-a.txt tidak ada di zip terpilih' }
        if (Test-Path (Join-Path $extract 'sel-b.txt')) { throw 'sel-b.txt ikut masuk padahal tidak dipilih' }

        Invoke-RestMethod "$Base/api/files?name=sel-a.txt" -Method Delete | Out-Null
        Invoke-RestMethod "$Base/api/files?name=sel-b.txt" -Method Delete | Out-Null
    }

    Test-Item 'Server tetap responsif saat upload lambat berjalan' {
        $marker = Join-Path $tmp 'slow-started'
        $job = Start-Job -ScriptBlock {
            param($Port, $Marker)
            $tcp = [System.Net.Sockets.TcpClient]::new()
            $tcp.Connect('127.0.0.1', $Port)
            $stream = $tcp.GetStream()
            $body = New-Object byte[] 524288   # 512 KB, dikirim lambat
            $header = "PUT /api/files?name=slow.bin HTTP/1.1`r`nHost: localhost`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n"
            $hb = [System.Text.Encoding]::ASCII.GetBytes($header)
            $stream.Write($hb, 0, $hb.Length)
            $stream.Flush()
            Set-Content -Path $Marker -Value 'started'
            for ($i = 0; $i -lt $body.Length; $i += 16384) {
                $n = [Math]::Min(16384, $body.Length - $i)
                $stream.Write($body, $i, $n)
                $stream.Flush()
                Start-Sleep -Milliseconds 150
            }
            $tcp.Close()
        } -ArgumentList $Port, $marker

        for ($i = 0; $i -lt 50 -and -not (Test-Path $marker); $i++) { Start-Sleep -Milliseconds 200 }
        if (-not (Test-Path $marker)) { throw 'upload lambat tidak pernah mulai' }

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        Invoke-RestMethod "$Base/api/monitor" | Out-Null
        $sw.Stop()

        Wait-Job $job -Timeout 30 | Out-Null
        Receive-Job $job | Out-Null
        Remove-Job $job -Force
        Invoke-RestMethod "$Base/api/files?name=slow.bin" -Method Delete | Out-Null

        if ($sw.ElapsedMilliseconds -gt 2500) { throw "monitor butuh $($sw.ElapsedMilliseconds) ms saat upload berjalan" }
    }

    Test-Item 'Clipboard PC bisa dibaca & ditulis' {
        $script:BackupClip = ''
        try { $script:BackupClip = [string](Get-Clipboard -Raw) } catch { }
        $marker = 'toolbox-test-' + [guid]::NewGuid().ToString('N')
        Invoke-RestMethod "$Base/api/clipboard" -Method Post -Body (@{ text = $marker } | ConvertTo-Json) -ContentType 'application/json' | Out-Null
        if ((Get-Clipboard -Raw) -ne $marker) { throw 'clipboard PC tidak berubah' }
        $read = Invoke-RestMethod "$Base/api/clipboard"
        if ($read.text -ne $marker) { throw 'API tidak mengembalikan isi clipboard' }
    }

    Test-Item 'Monitor mengembalikan statistik' {
        $m = Invoke-RestMethod "$Base/api/monitor"
        if ($null -eq $m.cpu) { throw 'cpu tidak ada' }
        if ($null -eq $m.ram) { throw 'ram tidak ada' }
        if (-not $m.disks) { throw 'disk tidak ada' }
    }

    Test-Item 'Laporan disk' {
        $d = Invoke-RestMethod "$Base/api/files/disk"
        if (-not $d.drives -or $d.drives.Count -lt 1) { throw 'tidak ada drive' }
    }

    Test-Item 'Cari duplikat' {
        $dupDir = Join-Path $tmp 'dup'
        New-Item -ItemType Directory -Path $dupDir | Out-Null
        ('a' * 500) | Set-Content (Join-Path $dupDir 'satu.txt')
        ('a' * 500) | Set-Content (Join-Path $dupDir 'dua.txt')
        'beda' | Set-Content (Join-Path $dupDir 'beda.txt')
        $r = Invoke-RestMethod "$Base/api/files/duplicates" -Method Post -Body (@{ folder = $dupDir } | ConvertTo-Json) -ContentType 'application/json'
        if ($r.groups.Count -ne 1) { throw "harusnya 1 grup duplikat, dapat $($r.groups.Count)" }
    }

    Test-Item 'Rapikan: preview tidak mengubah file' {
        $orgDir = Join-Path $tmp 'org'
        New-Item -ItemType Directory -Path $orgDir | Out-Null
        'x' | Set-Content (Join-Path $orgDir 'a.txt')
        'x' | Set-Content (Join-Path $orgDir 'b.jpg')
        $r = Invoke-RestMethod "$Base/api/files/organize" -Method Post -Body (@{ folder = $orgDir; dryRun = $true } | ConvertTo-Json) -ContentType 'application/json'
        if ($r.plan.Count -ne 2) { throw "harusnya 2 rencana, dapat $($r.plan.Count)" }
        if (@(Get-ChildItem $orgDir -File).Count -ne 2) { throw 'preview memindahkan file!' }
    }

    Test-Item 'Rapikan: eksekusi memindahkan ke subfolder' {
        $orgDir = Join-Path $tmp 'org'
        $r = Invoke-RestMethod "$Base/api/files/organize" -Method Post -Body (@{ folder = $orgDir; dryRun = $false } | ConvertTo-Json) -ContentType 'application/json'
        if ($r.moved -ne 2) { throw "harusnya 2 file dipindah, dapat $($r.moved)" }
        if (-not (Test-Path (Join-Path $orgDir 'Dokumen\a.txt'))) { throw 'a.txt tidak ada di Dokumen' }
        if (-not (Test-Path (Join-Path $orgDir 'Gambar\b.jpg'))) { throw 'b.jpg tidak ada di Gambar' }
    }

    Test-Item 'Folder tidak ada ditolak (400)' {
        try {
            Invoke-RestMethod "$Base/api/files/organize" -Method Post -Body (@{ folder = 'C:\tidak-ada-xyz-999'; dryRun = $true } | ConvertTo-Json) -ContentType 'application/json' | Out-Null
            throw 'seharusnya ditolak'
        } catch {
            $resp = $_.Exception.Response
            if ($resp -and [int]$resp.StatusCode -eq 400) { return }
            throw
        }
    }

    Test-Item '404 untuk file yang tidak ada' {
        try {
            Invoke-WebRequest "$Base/files/tidak-ada.xyz" -UseBasicParsing | Out-Null
            throw 'seharusnya 404'
        } catch {
            $resp = $_.Exception.Response
            if ($resp -and [int]$resp.StatusCode -eq 404) { return }
            throw
        }
    }

    # ================= fase 2: dengan PIN =================
    Stop-TestServer $server
    $server = Start-TestServer -Port $Port -Pin '4321'
    Wait-TestServer -Port $Port -Server $server

    Test-Item 'PIN: info melaporkan pinRequired' {
        $info = Invoke-RestMethod "$Base/api/info"
        if (-not $info.pinRequired) { throw 'pinRequired seharusnya true' }
    }

    Test-Item 'PIN: API tanpa token ditolak (401)' {
        try {
            Invoke-RestMethod "$Base/api/files" | Out-Null
            throw 'seharusnya ditolak'
        } catch {
            $resp = $_.Exception.Response
            if ($resp -and [int]$resp.StatusCode -eq 401) { return }
            throw
        }
    }

    Test-Item 'PIN: PIN salah ditolak (401)' {
        try {
            Invoke-RestMethod "$Base/api/auth" -Method Post -Body (@{ pin = '0000' } | ConvertTo-Json) -ContentType 'application/json' | Out-Null
            throw 'seharusnya ditolak'
        } catch {
            $resp = $_.Exception.Response
            if ($resp -and [int]$resp.StatusCode -eq 401) { return }
            throw
        }
    }

    Test-Item 'PIN: PIN benar memberi token & akses API' {
        $r = Invoke-RestMethod "$Base/api/auth" -Method Post -Body (@{ pin = '4321' } | ConvertTo-Json) -ContentType 'application/json'
        if (-not $r.token) { throw 'token kosong' }
        $script:AuthToken = $r.token
        $list = Invoke-RestMethod "$Base/api/files" -Headers @{ 'X-Toolbox-Token' = $script:AuthToken }
        if ($null -eq $list.files) { throw 'daftar file tidak bisa dibaca dengan token' }
    }

    Test-Item 'PIN: unduh file butuh token di query' {
        $src = Join-Path $tmp 'pin.bin'
        'pin-test' | Set-Content $src
        Invoke-RestMethod "$Base/api/files?name=pin.bin" -Method Put -InFile $src -Headers @{ 'X-Toolbox-Token' = $script:AuthToken } | Out-Null
        try {
            Invoke-WebRequest "$Base/files/pin.bin" -UseBasicParsing | Out-Null
            throw 'unduh tanpa token seharusnya 401'
        } catch {
            $resp = $_.Exception.Response
            if (-not ($resp -and [int]$resp.StatusCode -eq 401)) { throw }
        }
        $dl = Join-Path $tmp 'pin-unduh.bin'
        Invoke-WebRequest "$Base/files/pin.bin?token=$($script:AuthToken)" -OutFile $dl | Out-Null
        if ((Get-Content $dl -Raw).Trim() -ne 'pin-test') { throw 'isi unduhan salah' }
        Invoke-RestMethod "$Base/api/files?name=pin.bin" -Method Delete -Headers @{ 'X-Toolbox-Token' = $script:AuthToken } | Out-Null
    }
} finally {
    if ($script:BackupClip) {
        try { Set-Clipboard -Value $script:BackupClip } catch { }
    }
    Stop-TestServer $server
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    foreach ($f in $script:ServerFiles) { Remove-Item $f -Force -ErrorAction SilentlyContinue }
    Write-Host ''
    Write-Host "  Hasil: $script:Pass lulus, $script:Fail gagal" -ForegroundColor $(if ($script:Fail -eq 0) { 'Green' } else { 'Red' })
    Write-Host ''
}
