# PC Toolbox

Satu server kecil di PC, dibuka dari HP lewat browser - tanpa instal aplikasi di HP.

| Tab         | Fungsi                                                                    |
| ----------- | ------------------------------------------------------------------------- |
| **Kirim**   | Share file HP ↔ PC (drag & drop / pilih file, unduh, hapus, QR code)      |
| **Papan**   | Clipboard sync PC → HP (salin) dan HP → PC (tempel manual lalu kirim)      |
| **Monitor** | CPU, RAM, GPU, jaringan, uptime, proses, dan pemakaian disk secara live    |
| **Bersih**  | Laporan ruang disk, pencarian file duplikat, dan merapikan folder per jenis |

Dibuat dengan PowerShell bawaan Windows - tidak perlu Node/Python/git.

## Cara pakai

1. Double-click **`Start-Toolbox.bat`** (atau jalankan `Start-Toolbox.ps1`).
2. Halaman terbuka otomatis di PC: `http://localhost:8740/`
3. Di HP (Wi-Fi yang sama), buka URL yang muncul di terminal, atau scan QR di tab **Kirim**.
4. Tambahkan ke Home Screen HP kalau mau terasa seperti aplikasi.

Kalau HP tidak bisa terhubung, biasanya Windows Firewall memblokir:

```powershell
Start-Process powershell -Verb RunAs -ArgumentList '-ExecutionPolicy','Bypass','-File',"$PWD\Start-Toolbox.ps1",'-FirewallRule'
```

Opsi launcher: `-Port 8741`, `-NoBrowser`, `-FirewallRule`.

## Detail per fitur

**Kirim file**
- Upload berjalan dengan progress bar per file; file disimpan di `files/`.
- Maks 200 MB per file (dibatasi agar server tetap ringan).
- Tombol "Buka folder di PC" membuka folder penerima di Explorer - praktis untuk AirDrop-style.
- Nama file diamankan (karakter ilegal diganti) dan tidak menimpa file yang sudah ada (otomatis diberi `(1)`, `(2)`).

**Papan clipboard**
- Browser di HP tidak boleh membaca clipboard otomatis; jadi: PC → HP pakai tombol "Salin ke HP", HP → PC dengan menempel teks di kotak lalu "Kirim ke PC".
- Hanya teks yang didukung (bukan gambar/file).

**Monitor**
- Data dibaca via CIM/PerfMon dan di-cache 2 detik.
- Suhu dan GPU muncul hanya jika Windows/driver menyediakan counter-nya (banyak laptop tidak menyediakan suhu tanpa akses khusus).

**Bersih**
- **Cari Duplikat**: membandingkan ukuran lalu hash MD5; dibatasi 5000 file pertama.
- **Preview Rapikan**: menampilkan rencana pemindahan tanpa menyentuh file.
- **Rapikan Sekarang**: memindahkan file di tingkat atas folder ke subfolder `Gambar/`, `Dokumen/`, `Video/`, `Audio/`, `Arsip/`, `Installer/`, `Lainnya/`. Selalu lihat preview dulu.

## Tes mandiri

```powershell
powershell -ExecutionPolicy Bypass -File .\Test-Toolbox.ps1
```

Menyalakan server sementara di port terpisah lalu menguji upload/unduh/hapus, clipboard, monitor, disk, duplikat, rapikan, dan error handling.

## Struktur

```
Start-Toolbox.ps1       launcher + server
server/
  HttpServer.ps1        HTTP server ringan + pembacaan body streaming
  Routes.ps1            semua endpoint API
actions/
  FileTools.ps1         duplikat, rapikan, laporan disk
  Monitor.ps1           statistik sistem live
public/                 UI (index.html, css, js)
config/settings.json    port default
files/                  folder file yang dibagikan
```

## Troubleshooting

- **Port dipakai** → jalankan dengan `-Port 8741`.
- **Clipboard kosong** → PC mengunci clipboard? Coba salin sesuatu di PC dulu.
- **Monitor kosong** → jalankan PowerShell sebagai user biasa (bukan service) agar counter sistem terbaca.
- **Upload file besar gagal** → maks 200 MB per file.
