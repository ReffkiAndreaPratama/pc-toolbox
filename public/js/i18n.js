/* PC Toolbox - tiny i18n layer (Indonesian / English) */
(function () {
  'use strict';

  const dict = {
    id: {
      'tab.send': 'Kirim',
      'tab.board': 'Papan',
      'tab.monitor': 'Monitor',
      'tab.clean': 'Bersih',
      'tab.control': 'Kontrol',

      'control.screen': 'Layar PC',
      'control.live': 'Live',
      'control.tapHint': 'Ketuk gambar untuk klik di posisi itu di PC. Kontrol di bawah memakai posisi terakhir.',
      'control.title': 'Kontrol',
      'control.left': 'Klik Kiri',
      'control.right': 'Klik Kanan',
      'control.scrollUp': 'Scroll ↑',
      'control.scrollDown': 'Scroll ↓',
      'control.typePlaceholder': 'Teks yang akan diketik…',
      'control.type': 'Ketik',
      'control.hotkeyPlaceholder': 'Hotkey, mis. ctrl+s',
      'control.hotkey': 'Kirim Hotkey',
      'control.hotkeyHint': 'Contoh hotkey: ctrl+c, alt+tab, win+d, enter, f5.',
      'control.clicked': 'Klik dikirim ke PC',
      'control.sent': 'Dikirim ke PC',
      'control.failed': 'Gagal mengirim ke PC',
      'control.noPosition': 'Ketuk layar dulu untuk memilih posisi',

      'send.title': 'Kirim File HP → PC',
      'send.drop': 'Seret file ke sini, atau',
      'send.pick': 'pilih file',
      'send.hint': 'Maks 200 MB per file · tersimpan di folder',
      'send.filesTitle': 'File di PC',
      'send.reload': 'Muat ulang',
      'send.downloadAll': 'Unduh semua (ZIP)',
      'send.downloadSelected': 'Unduh terpilih (ZIP)',
      'send.zipFailed': 'Gagal mengunduh ZIP',
      'send.openFolder': 'Buka folder di PC',
      'send.connect': 'Buka di HP',
      'send.connectHint': 'HP dan PC harus di Wi-Fi yang sama.',

      'search.title': 'Cari file di PC',
      'search.placeholder': 'Nama file, mis. laporan',
      'search.button': 'Cari',
      'search.hint': 'Mencari di folder pengguna PC.',
      'search.empty': 'Tidak ada file yang cocok.',
      'search.found': '{n} file ditemukan di {root}',
      'search.download': 'Unduh',
      'search.failed': 'Pencarian gagal',

      'board.pcClipboard': 'Clipboard PC',
      'board.copyToPhone': 'Salin ke HP',
      'board.empty': '(kosong)',
      'board.sendTitle': 'Kirim Teks HP → PC',
      'board.placeholder': 'Tempel teks di sini, lalu kirim ke clipboard PC…',
      'board.send': 'Kirim ke PC',
      'board.clear': 'Bersihkan',
      'board.hint': 'Browser di HP tidak bisa membaca clipboard otomatis - tempel teks secara manual di kotak ini.',

      'monitor.disk': 'Disk',

      'clean.diskSpace': 'Ruang Disk',
      'clean.folder': 'Folder Kerja',
      'clean.findDuplicates': 'Cari Duplikat',
      'clean.preview': 'Preview Rapikan',
      'clean.run': 'Rapikan Sekarang',
      'clean.hint': 'Duplikat & rapikan memindai folder secara rekursif. "Rapikan" memindahkan file di tingkat atas folder ke subfolder per jenis (Gambar, Dokumen, Video, …). Selalu lihat preview dulu.',

      'common.loading': 'Memuat…',

      'upload.waiting': 'menunggu',
      'upload.done': 'selesai',
      'upload.failed': 'gagal',
      'upload.failedName': 'Upload gagal: {name}',
      'upload.disconnected': 'Koneksi terputus saat upload {name}',
      'upload.sent': '{n} file terkirim',

      'files.empty': 'Belum ada file. Seret file ke area di atas.',
      'files.loadFailed': 'Gagal memuat daftar file.',
      'files.download': 'Unduh',
      'files.delete': 'Hapus',
      'files.confirmDelete': 'Hapus "{name}" dari PC?',
      'files.deleted': 'File dihapus',
      'files.deleteFailed': 'Gagal menghapus file',
      'files.folderOpened': 'Folder dibuka',
      'files.folderFailed': 'Gagal membuka folder',

      'clip.emptyPc': 'Clipboard PC kosong',
      'clip.copied': 'Disalin ke clipboard HP',
      'clip.copyFailed': 'Gagal menyalin',
      'clip.textEmpty': 'Teks masih kosong',
      'clip.sentToPc': 'Terkirim ke clipboard PC',
      'clip.sendFailed': 'Gagal mengirim: {msg}',

      'monitor.temp': 'Suhu',
      'monitor.network': 'Jaringan',
      'monitor.allInterfaces': 'total semua interface',
      'monitor.uptime': 'Uptime',
      'monitor.hours': ' jam',
      'monitor.processes': '{n} proses',
      'monitor.noDisk': 'Tidak ada disk terdeteksi.',
      'monitor.loadFailed': 'Gagal memuat statistik.',
      'monitor.used': '{percent}% terpakai',
      'monitor.freeOf': '{free} bebas dari {total}',

      'clean.scanning': 'Memindai duplikat… (bisa butuh beberapa detik)',
      'clean.noDuplicates': 'Tidak ada duplikat',
      'clean.scannedIn': '{count} file diperiksa di {folder}',
      'clean.groups': 'Ditemukan {n} grup duplikat',
      'clean.summary': '{count} file diperiksa · potensi hemat {wasted}',
      'clean.limited': ' (dibatasi 5000 file)',
      'clean.failed': 'Gagal',
      'clean.diskFailed': 'Gagal memuat informasi disk.',
      'clean.processing': 'Memproses…',
      'clean.confirmOrganize': 'Pindahkan file ke subfolder berdasarkan jenisnya di:\n{folder}',
      'clean.nothingToTidy': 'Tidak ada file untuk dirapikan',
      'clean.previewTitle': 'Preview: {n} file akan dipindahkan',
      'clean.movedTitle': '{n} file dipindahkan',
      'clean.tidied': '{n} file dirapikan',

      'app.serverUnreachable': 'Tidak bisa menghubungi server',

      'lock.title': 'PIN diperlukan',
      'lock.hint': 'Masukkan PIN yang ditampilkan di terminal PC Toolbox.',
      'lock.placeholder': 'PIN',
      'lock.unlock': 'Buka',
      'lock.wrong': 'PIN salah, coba lagi.',
      'lock.required': 'Halaman ini dikunci. Masukkan PIN untuk lanjut.',
    },

    en: {
      'tab.send': 'Send',
      'tab.board': 'Clipboard',
      'tab.monitor': 'Monitor',
      'tab.clean': 'Clean',
      'tab.control': 'Control',

      'control.screen': 'PC Screen',
      'control.live': 'Live',
      'control.tapHint': 'Tap the image to click at that position on the PC. The controls below use the last position.',
      'control.title': 'Controls',
      'control.left': 'Left Click',
      'control.right': 'Right Click',
      'control.scrollUp': 'Scroll ↑',
      'control.scrollDown': 'Scroll ↓',
      'control.typePlaceholder': 'Text to type…',
      'control.type': 'Type',
      'control.hotkeyPlaceholder': 'Hotkey, e.g. ctrl+s',
      'control.hotkey': 'Send Hotkey',
      'control.hotkeyHint': 'Hotkey examples: ctrl+c, alt+tab, win+d, enter, f5.',
      'control.clicked': 'Click sent to PC',
      'control.sent': 'Sent to PC',
      'control.failed': 'Failed to send to PC',
      'control.noPosition': 'Tap the screen first to pick a position',

      'send.title': 'Send files phone → PC',
      'send.drop': 'Drag files here, or',
      'send.pick': 'pick files',
      'send.hint': 'Max 200 MB per file · stored in folder',
      'send.filesTitle': 'Files on PC',
      'send.reload': 'Reload',
      'send.downloadAll': 'Download all (ZIP)',
      'send.downloadSelected': 'Download selected (ZIP)',
      'send.zipFailed': 'Failed to download ZIP',
      'send.openFolder': 'Open folder on PC',
      'send.connect': 'Open on phone',
      'send.connectHint': 'Phone and PC must be on the same Wi-Fi.',

      'search.title': 'Search files on PC',
      'search.placeholder': 'File name, e.g. report',
      'search.button': 'Search',
      'search.hint': 'Searches your PC user folder.',
      'search.empty': 'No matching files.',
      'search.found': '{n} files found in {root}',
      'search.download': 'Download',
      'search.failed': 'Search failed',

      'board.pcClipboard': 'PC clipboard',
      'board.copyToPhone': 'Copy to phone',
      'board.empty': '(empty)',
      'board.sendTitle': 'Send text phone → PC',
      'board.placeholder': 'Paste text here, then send it to the PC clipboard…',
      'board.send': 'Send to PC',
      'board.clear': 'Clear',
      'board.hint': 'Phone browsers cannot read the clipboard automatically - paste the text into this box.',

      'monitor.disk': 'Disk',

      'clean.diskSpace': 'Disk space',
      'clean.folder': 'Working folder',
      'clean.findDuplicates': 'Find duplicates',
      'clean.preview': 'Preview tidy-up',
      'clean.run': 'Tidy up now',
      'clean.hint': 'Duplicates & tidy-up scan the folder recursively. "Tidy up" moves top-level files into per-type subfolders (Images, Documents, Videos, …). Always check the preview first.',

      'common.loading': 'Loading…',

      'upload.waiting': 'waiting',
      'upload.done': 'done',
      'upload.failed': 'failed',
      'upload.failedName': 'Upload failed: {name}',
      'upload.disconnected': 'Connection lost while uploading {name}',
      'upload.sent': '{n} file(s) sent',

      'files.empty': 'No files yet. Drop something above.',
      'files.loadFailed': 'Failed to load file list.',
      'files.download': 'Download',
      'files.delete': 'Delete',
      'files.confirmDelete': 'Delete "{name}" from the PC?',
      'files.deleted': 'File deleted',
      'files.deleteFailed': 'Failed to delete file',
      'files.folderOpened': 'Folder opened',
      'files.folderFailed': 'Failed to open folder',

      'clip.emptyPc': 'PC clipboard is empty',
      'clip.copied': 'Copied to phone clipboard',
      'clip.copyFailed': 'Copy failed',
      'clip.textEmpty': 'Text is still empty',
      'clip.sentToPc': 'Sent to PC clipboard',
      'clip.sendFailed': 'Send failed: {msg}',

      'monitor.temp': 'Temp',
      'monitor.network': 'Network',
      'monitor.allInterfaces': 'all interfaces combined',
      'monitor.uptime': 'Uptime',
      'monitor.hours': 'h',
      'monitor.processes': '{n} processes',
      'monitor.noDisk': 'No disk detected.',
      'monitor.loadFailed': 'Failed to load statistics.',
      'monitor.used': '{percent}% used',
      'monitor.freeOf': '{free} free of {total}',

      'clean.scanning': 'Scanning for duplicates… (may take a few seconds)',
      'clean.noDuplicates': 'No duplicates found',
      'clean.scannedIn': '{count} files checked in {folder}',
      'clean.groups': 'Found {n} duplicate groups',
      'clean.summary': '{count} files checked · potential savings {wasted}',
      'clean.limited': ' (limited to 5000 files)',
      'clean.failed': 'Failed',
      'clean.diskFailed': 'Failed to load disk information.',
      'clean.processing': 'Working…',
      'clean.confirmOrganize': 'Move files into per-type subfolders in:\n{folder}',
      'clean.nothingToTidy': 'Nothing to tidy up',
      'clean.previewTitle': 'Preview: {n} files will be moved',
      'clean.movedTitle': '{n} files moved',
      'clean.tidied': '{n} files tidied up',

      'app.serverUnreachable': 'Cannot reach the server',

      'lock.title': 'PIN required',
      'lock.hint': 'Enter the PIN shown in the PC Toolbox terminal.',
      'lock.placeholder': 'PIN',
      'lock.unlock': 'Unlock',
      'lock.wrong': 'Wrong PIN, try again.',
      'lock.required': 'This page is locked. Enter the PIN to continue.',
    },
  };

  const STORAGE_KEY = 'pctoolbox.lang';
  const supported = Object.keys(dict);
  let lang = localStorage.getItem(STORAGE_KEY);
  if (supported.indexOf(lang) === -1) {
    lang = (navigator.language || '').toLowerCase().indexOf('id') === 0 ? 'id' : 'en';
  }

  function t(key, vars) {
    const table = dict[lang] || dict.id;
    let text = table[key] || dict.id[key] || key;
    if (vars) {
      text = text.replace(/\{(\w+)\}/g, (m, name) => (name in vars ? String(vars[name]) : m));
    }
    return text;
  }

  function apply(root) {
    const scope = root || document;
    scope.querySelectorAll('[data-i18n]').forEach((el) => {
      el.textContent = t(el.getAttribute('data-i18n'));
    });
    scope.querySelectorAll('[data-i18n-ph]').forEach((el) => {
      el.setAttribute('placeholder', t(el.getAttribute('data-i18n-ph')));
    });
    document.documentElement.lang = lang;
  }

  function setLang(next) {
    if (supported.indexOf(next) === -1) return;
    lang = next;
    localStorage.setItem(STORAGE_KEY, next);
  }

  window.I18N = { t, apply, setLang, get lang() { return lang; } };
  document.addEventListener('DOMContentLoaded', () => apply());
})();
