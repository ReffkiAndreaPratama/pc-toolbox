param(
    [int]$Port = 0,
    [switch]$NoBrowser,
    [switch]$FirewallRule,
    [string]$Pin = $null
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path

. (Join-Path $Root 'server\HttpServer.ps1')
. (Join-Path $Root 'server\Routes.ps1')
. (Join-Path $Root 'actions\FileTools.ps1')
. (Join-Path $Root 'actions\Monitor.ps1')

$settingsPath = Join-Path $Root 'config\settings.json'
$settings = $null
if (Test-Path -LiteralPath $settingsPath) {
    try { $settings = Get-Content -LiteralPath $settingsPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
}

if ($Port -le 0) {
    $Port = 8740
    if ($settings -and $settings.port) { $Port = [int]$settings.port }
}

if ($null -eq $Pin) {
    $Pin = ''
    if ($settings -and $settings.PSObject.Properties.Name -contains 'pin') { $Pin = [string]$settings.pin }
}

if ($FirewallRule) {
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) {
        netsh advfirewall firewall delete rule name="PC Toolbox" | Out-Null
        netsh advfirewall firewall add rule name="PC Toolbox" dir=in action=allow protocol=TCP localport=$Port | Out-Null
        Write-Host "Aturan firewall ditambahkan untuk port $Port." -ForegroundColor Green
    } else {
        Write-Warning 'Butuh Administrator untuk menambah aturan firewall. Jalankan lagi sebagai Administrator.'
    }
}

$ip = Get-LanIpAddress
Write-Host ''
Write-Host '  PC Toolbox' -ForegroundColor Cyan
Write-Host '  ----------' -ForegroundColor Cyan
Write-Host "  HP  : http://${ip}:$Port/" -ForegroundColor Yellow
Write-Host "  PC  : http://localhost:$Port/" -ForegroundColor Yellow
if ($Pin) { Write-Host '  PIN : aktif - masukkan PIN di halaman web.' -ForegroundColor Green }
Write-Host ''
Write-Host '  Tekan Ctrl+C untuk berhenti.' -ForegroundColor DarkGray
Write-Host ''

if (-not $NoBrowser) { Start-Process "http://localhost:$Port/" }

try {
    Start-PhoneDeckServer -Port $Port -Handler {
        param($req, $stream)
        Invoke-ToolboxRoute -Request $req -Stream $stream -Root $Root -Port $Port -Pin $Pin
    }
} catch [System.Net.Sockets.SocketException] {
    Write-Host "Tidak bisa memakai port $Port (mungkin dipakai proses lain)." -ForegroundColor Red
    Write-Host "Coba: .\Start-Toolbox.ps1 -Port 8741" -ForegroundColor Red
} finally {
    Write-Host 'Server berhenti.' -ForegroundColor DarkGray
}
