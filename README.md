# PC Toolbox

**Turn your phone into a remote for your PC - over Wi-Fi, straight from the browser.**

Share files, sync the clipboard, watch system stats and clean up disk space from one page.
Nothing to install on the phone. Nothing to install on the PC either: it is plain Windows
PowerShell, no Node, Python or git required.

![Platform: Windows 10/11](https://img.shields.io/badge/platform-Windows%2010%2F11-0078D6)
![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE)
![Dependencies: none](https://img.shields.io/badge/dependencies-none-success)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

![Send tab - file drop zone, file list and QR code](docs/send.jpeg)
## What it does

| Tab | What you get |
| --- | --- |
| **Send** | Share files phone ↔ PC: drag & drop upload with per-file progress, download, delete, download everything as one ZIP, QR code to open the page on your phone, "open folder in Explorer" button. Max 200 MB per file. |
| **Clipboard** | PC → phone: copy the current PC clipboard with one tap. Phone → PC: paste text and send it to the PC clipboard. |
| **Monitor** | Live CPU, RAM, GPU, network, uptime, processes and disk usage, refreshed every 2 seconds. |
| **Clean** | Disk space report, duplicate-file finder (size + MD5), and one-click folder tidying (images, documents, videos, audio, archives, installers, other) with a safe preview first. |

Optional **PIN lock**: set a PIN and every API call and download on the LAN requires it.
The UI is available in **Indonesian and English** (toggle in the header), follows the
system **dark mode**, and can be added to your phone's home screen as a PWA.

| Send | Clipboard |
| --- | --- |
| ![Send](docs/send.jpeg) | ![Clipboard](docs/clipboard.jpeg) |

| Monitor | Clean |
| --- | --- |
| ![Monitor](docs/monitor.jpeg) | ![Clean](docs/clean.jpeg) |

## Why another file-transfer app?

- **Nothing to install on your phone.** It is just a web page - add it to your home screen
  and it feels like an app.
- **Nothing to install on your PC.** Uses the PowerShell that ships with Windows. No runtime,
  no package manager, no build step.
- **One server, four jobs.** Files, clipboard, system monitor and disk cleanup in the same
  page instead of four different tools.
- **Fully local.** No cloud, no account, no telemetry. Works offline on your own Wi-Fi -
  even the QR code is generated in the browser, no external service.

## Requirements

- Windows 10 or 11 with Windows PowerShell 5.1+
- Phone and PC on the same Wi-Fi network

## Quick start

1. Download or clone this repo.
2. Double-click **`Start-Toolbox.bat`** (or run `Start-Toolbox.ps1`).
3. The page opens on your PC at `http://localhost:8740/`.
4. On your phone, open the LAN URL shown in the terminal - or scan the QR code in the
   **Send** tab.
5. Optional: add the page to your phone's home screen for an app-like experience.

If your phone cannot connect, Windows Firewall is usually the culprit. Run once as
Administrator:

```powershell
Start-Process powershell -Verb RunAs -ArgumentList '-ExecutionPolicy','Bypass','-File',"$PWD\Start-Toolbox.ps1",'-FirewallRule'
```

### Launcher options

| Option | Meaning |
| --- | --- |
| `-Port 8741` | Use another port (default `8740` or `config/settings.json`). |
| `-NoBrowser` | Do not open the browser on start. |
| `-FirewallRule` | Add an inbound firewall rule for the port (needs Administrator). |
| `-Pin 1234` | Require a PIN (overrides `config/settings.json`). |

### PIN lock

Set `"pin": "1234"` in `config/settings.json` (or pass `-Pin`) to lock the toolbox when
you share the Wi-Fi with others. The page then asks for the PIN once and stores a session
token in the browser; all API calls and file downloads need that token. Leave `pin` empty
to disable the lock. The token lives in memory on the PC, so restarting the server asks
for the PIN again.

## How it works

```
phone browser ──Wi-Fi──► PowerShell TcpListener ──► routes ──► PC actions
                                                   ├─ files/          uploads & downloads
                                                   ├─ clipboard       PC clipboard read/write
                                                   ├─ CIM / PerfMon   CPU, RAM, GPU, disk
                                                   └─ FileTools       duplicates, tidy up
```

The whole server is a small HTTP implementation on top of `System.Net.Sockets.TcpListener`
(`server/HttpServer.ps1`), so it does not need admin rights or URL ACLs to listen. Each
connection is handled by a worker runspace (STA, so the clipboard keeps working), which
means a large upload or download never blocks the monitor or clipboard tabs, and file
downloads are streamed in chunks instead of being loaded into memory.

## Project structure

```
Start-Toolbox.bat        double-click launcher
Start-Toolbox.ps1        launcher + server
server/
  HttpServer.ps1         minimal HTTP server + streaming body reader
  Routes.ps1             all API endpoints
actions/
  FileTools.ps1          duplicates, folder tidy-up, disk report
  Monitor.ps1            live system statistics
public/                  UI (index.html, css, js)
  js/vendor/qrcode.js    QR generator vendored (MIT, Kazuhiko Arase)
config/settings.json     default port and optional PIN
files/                   shared files (ignored by git)
Test-Toolbox.ps1         end-to-end self test
```

## Self test

```powershell
powershell -ExecutionPolicy Bypass -File .\Test-Toolbox.ps1
```

It starts a temporary server on a separate port and checks upload/download/delete,
streaming of a large file, ZIP download (all files and a selection), concurrency (the
server stays responsive during a slow upload), clipboard, monitor, disk report, duplicate
search, tidy-up preview/execution, error handling, and the PIN lock (401 without token,
wrong PIN rejected, download with token). 20 checks, all passing on a clean Windows 11
machine.

## FAQ

**Phone cannot open the page.** Make sure both devices are on the same Wi-Fi, allow the
port through Windows Firewall (`-FirewallRule`), and check that the phone is not on a
guest network that isolates clients.

**Clipboard is empty.** Browsers on phones cannot read the clipboard automatically.
PC → phone works with the "Copy to phone" button; phone → PC requires pasting the text
into the box and pressing "Send to PC".

**Temperature or GPU missing.** Windows only exposes those counters on some hardware and
drivers. CPU, RAM, disk and network work everywhere.

**Port already in use.** Start with `.\Start-Toolbox.ps1 -Port 8741`.

**Is it safe?** By default it listens on your LAN without authentication, so anyone on
the same network could open it. Set a PIN (`"pin": "1234"` in `config/settings.json`) to
require it for the API and downloads. Either way, only run it on a network you trust
(home Wi-Fi) and never expose it to the internet. See [SECURITY.md](SECURITY.md).

## Roadmap

- Resumable uploads for very large files
- Clipboard images, not only text
- Drag & drop files from PC to phone

## Contributing

Issues and pull requests are welcome - see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © Reffki Andrea Pratama

Bahasa Indonesia: [README.id.md](README.id.md)

## Kontrol PC & Notifikasi

- Tab **Kontrol**: layar PC live (PNG per 1,5 dtk) dengan klik/sentuh langsung ke posisi
  di PC, plus klik kanan, scroll, ketik teks, dan hotkey (`ctrl+s`, `alt+tab`, …).
- **Notifikasi HP -> PC**: kirim `POST /api/notify` dengan `{"title": "...", "text": "..."}`
  untuk menampilkan toast Windows; riwayat terakhir di `GET /api/notifications`.
