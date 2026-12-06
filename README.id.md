# PC Toolbox

**Ubah HP-mu jadi remote untuk PC - lewat Wi-Fi, langsung dari browser.**

Kirim file, sinkronkan clipboard, pantau statistik sistem, dan rapikan ruang disk dari satu
halaman. Tidak ada yang perlu diinstal di HP. Di PC pun tidak: cukup Windows PowerShell
bawaan, tanpa Node, Python, atau git.

![Platform: Windows 10/11](https://img.shields.io/badge/platform-Windows%2010%2F11-0078D6)
![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE)
![Dependencies: none](https://img.shields.io/badge/dependencies-none-success)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

![Tab Kirim - drop zone file, daftar file dan QR code](docs/send.jpeg)

## Fitur

| Tab | Isi |
| --- | --- |
| **Kirim** | Share file HP ↔ PC: upload drag & drop dengan progress per file, unduh, hapus, unduh semua sebagai satu ZIP, QR code untuk membuka halaman di HP, tombol "buka folder di Explorer". Maks 200 MB per file. |
| **Papan** | PC → HP: salin clipboard PC sekali ketuk. HP → PC: tempel teks lalu kirim ke clipboard PC. |
| **Monitor** | CPU, RAM, GPU, jaringan, uptime, proses, dan pemakaian disk secara live, diperbarui tiap 2 detik. |
| **Bersih** | Laporan ruang disk, pencari file duplikat (ukuran + MD5), dan rapikan folder sekali klik (gambar, dokumen, video, audio, arsip, installer, lainnya) dengan preview aman dulu. |

Opsional **PIN lock**: pasang PIN dan setiap panggilan API serta unduhan di LAN memerlukannya.
UI tersedia dalam **bahasa Indonesia dan Inggris** (toggle di header), mengikuti **mode gelap**
sistem, dan bisa ditambahkan ke Home Screen HP sebagai PWA.

| Kirim | Papan |
| --- | --- |
| ![Kirim](docs/send.jpeg) | ![Papan](docs/clipboard.jpeg) |

| Monitor | Bersih |
| --- | --- |
| ![Monitor](docs/monitor.jpeg) | ![Bersih](docs/clean.jpeg) |

## Kenapa bukan aplikasi transfer file biasa?

- **Tidak ada yang diinstal di HP.** Cukup halaman web - tambahkan ke Home Screen dan
  rasanya seperti aplikasi.
- **Tidak ada yang diinstal di PC.** Memakai PowerShell bawaan Windows. Tanpa runtime,
  package manager, atau build step.
- **Satu server, empat pekerjaan.** File, clipboard, monitor sistem, dan bersih-bersih disk
  dalam satu halaman, bukan empat tool berbeda.
- **Sepenuhnya lokal.** Tanpa cloud, akun, atau telemetri. Jalan offline di Wi-Fi sendiri -
  bahkan QR code dibuat di browser, tanpa layanan eksternal.

## Kebutuhan

- Windows 10 atau 11 dengan Windows PowerShell 5.1+
- HP dan PC di jaringan Wi-Fi yang sama

## Mulai cepat

1. Unduh atau clone repo ini.
2. Double-click **`Start-Toolbox.bat`** (atau jalankan `Start-Toolbox.ps1`).
3. Halaman terbuka di PC: `http://localhost:8740/`.
4. Di HP, buka URL LAN yang muncul di terminal - atau scan QR di tab **Kirim**.
5. Opsional: tambahkan halaman ke Home Screen HP.

Kalau HP tidak bisa terhubung, biasanya Windows Firewall. Jalankan sekali sebagai
Administrator:

```powershell
Start-Process powershell -Verb RunAs -ArgumentList '-ExecutionPolicy','Bypass','-File',"$PWD\Start-Toolbox.ps1",'-FirewallRule'
```

### Opsi launcher

| Opsi | Arti |
| --- | --- |
| `-Port 8741` | Pakai port lain (default `8740` atau `config/settings.json`). |
| `-NoBrowser` | Jangan buka browser saat start. |
| `-FirewallRule` | Tambah aturan firewall inbound untuk port (butuh Administrator). |
| `-Pin 1234` | Wajibkan PIN (menimpa `config/settings.json`). |

### PIN lock

Isi `"pin": "1234"` di `config/settings.json` (atau pakai `-Pin`) untuk mengunci toolbox saat
Wi-Fi dipakai bersama orang lain. Halaman akan meminta PIN sekali dan menyimpan token sesi di
browser; semua panggilan API dan unduhan file butuh token itu. Kosongkan `pin` untuk
menonaktifkan. Token disimpan di memori PC, jadi restart server akan meminta PIN lagi.

## Cara kerja

```
browser HP ──Wi-Fi──► PowerShell TcpListener ──► route ──► aksi PC
                                                          ├─ files/          upload & unduh
                                                          ├─ clipboard       baca/tulis clipboard PC
                                                          ├─ CIM / PerfMon   CPU, RAM, GPU, disk
                                                          └─ FileTools       duplikat, rapikan
```

Seluruh server adalah implementasi HTTP kecil di atas `System.Net.Sockets.TcpListener`
(`server/HttpServer.ps1`), jadi tidak butuh hak admin atau URL ACL untuk mendengarkan port.
Tiap koneksi ditangani worker runspace (STA, agar clipboard tetap jalan), jadi upload atau
unduhan besar tidak memblokir tab Monitor maupun Papan, dan unduhan file dikirim per potongan
(streaming) alih-alih dimuat seluruhnya ke memori.

## Struktur project

```
Start-Toolbox.bat        launcher double-click
Start-Toolbox.ps1        launcher + server
server/
  HttpServer.ps1         HTTP server minimal + pembacaan body streaming
  Routes.ps1             semua endpoint API
actions/
  FileTools.ps1          duplikat, rapikan folder, laporan disk
  Monitor.ps1            statistik sistem live
public/                  UI (index.html, css, js)
  js/vendor/qrcode.js    generator QR yang di-vendor (MIT, Kazuhiko Arase)
config/settings.json     port default dan PIN opsional
files/                   file yang dibagikan (diabaikan git)
Test-Toolbox.ps1         tes mandiri end-to-end
```

## Tes mandiri

```powershell
powershell -ExecutionPolicy Bypass -File .\Test-Toolbox.ps1
```

Menyalakan server sementara di port terpisah lalu menguji upload/unduh/hapus, streaming file
besar, unduh ZIP (semua file dan pilihan), konkurensi (server tetap responsif saat upload
lambat), clipboard, monitor, laporan disk, pencarian duplikat, preview/eksekusi rapikan,
error handling, dan PIN lock (401 tanpa token, PIN salah ditolak, unduh dengan token).
20 pemeriksaan, semuanya lulus di Windows 11 bersih.

## FAQ

**HP tidak bisa membuka halaman.** Pastikan kedua perangkat di Wi-Fi yang sama, izinkan
port lewat Windows Firewall (`-FirewallRule`), dan pastikan HP tidak di jaringan tamu yang
mengisolasi client.

**Clipboard kosong.** Browser di HP tidak bisa membaca clipboard otomatis. PC → HP lewat
tombol "Salin ke HP"; HP → PC dengan menempel teks di kotak lalu "Kirim ke PC".

**Suhu atau GPU tidak muncul.** Windows hanya menyediakan counter itu di sebagian hardware
dan driver. CPU, RAM, disk, dan jaringan jalan di semua mesin.

**Port sudah dipakai.** Jalankan `.\Start-Toolbox.ps1 -Port 8741`.

**Aman tidak?** Secara default server mendengarkan di LAN tanpa autentikasi, jadi siapa pun
di jaringan yang sama bisa membukanya. Pasang PIN (`"pin": "1234"` di `config/settings.json`)
agar API dan unduhan memerlukannya. Apa pun pilihannya, jalankan hanya di jaringan yang
dipercaya (Wi-Fi rumah), jangan pernah diekspos ke internet. Lihat [SECURITY.md](SECURITY.md).

## Rencana

- Upload resumable untuk file sangat besar
- Clipboard gambar, bukan hanya teks
- Drag & drop file dari PC ke HP

## Kontribusi

Issue dan pull request dipersilakan - lihat [CONTRIBUTING.md](CONTRIBUTING.md).

## Lisensi

[MIT](LICENSE) © Reffki Andrea Pratama

English: [README.md](README.md)
