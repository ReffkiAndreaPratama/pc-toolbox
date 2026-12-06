# Notifikasi: toast Windows + riwayat untuk dibaca HP

$script:NotifyPath = $null
$script:NotifyMax = 50

function Initialize-NotifyStore {
    param([string]$Path)
    $script:NotifyPath = $Path
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
}

function Get-Notifications {
    if (-not $script:NotifyPath -or -not (Test-Path -LiteralPath $script:NotifyPath)) { return @() }
    try {
        $data = Get-Content -LiteralPath $script:NotifyPath -Raw -Encoding UTF8 | ConvertFrom-Json
        return @($data)
    } catch { return @() }
}

function Add-Notification {
    param([string]$Title, [string]$Text)
    $entry = [pscustomobject]@{
        time  = (Get-Date).ToString('HH:mm:ss')
        title = $Title
        text  = $Text
    }
    $list = @(Get-Notifications)
    $list = @($entry) + $list
    if ($list.Count -gt $script:NotifyMax) { $list = $list[0..($script:NotifyMax - 1)] }
    try {
        $json = $list | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($script:NotifyPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
    return $entry
}

function Send-PcToast {
    param([string]$Title, [string]$Text)
    $titleEsc = [System.Security.SecurityElement]::Escape($Title)
    $textEsc = [System.Security.SecurityElement]::Escape($Text)
    $toastScript = @"
`$ErrorActionPreference = 'Stop'
[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null
`$xml = New-Object Windows.Data.Xml.Dom.XmlDocument
`$xml.LoadXml(@'
<toast>
  <visual>
    <binding template="ToastGeneric">
      <text>$titleEsc</text>
      <text>$textEsc</text>
    </binding>
  </visual>
</toast>
'@)
`$toast = New-Object Windows.UI.Notifications.ToastNotification `$xml
`$appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier(`$appId).Show(`$toast)
"@
    $tmp = Join-Path $env:TEMP ('toast_' + [guid]::NewGuid().ToString('N') + '.ps1')
    [System.IO.File]::WriteAllText($tmp, $toastScript, (New-Object System.Text.UTF8Encoding($false)))
    try {
        $proc = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', $tmp) -Wait -PassThru -WindowStyle Hidden
        return ($proc.ExitCode -eq 0)
    } catch {
        return $false
    } finally {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}
