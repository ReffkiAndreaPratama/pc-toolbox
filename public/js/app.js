/* PC Toolbox - frontend */
(function () {
  'use strict';

  // ---------------- state & helpers ----------------
  const state = {
    info: null,
    activeTab: 'kirim',
    clipboardTimer: null,
    monitorTimer: null,
    lastClipboard: '',
  };

  const $ = (sel) => document.querySelector(sel);
  const esc = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  }[c]));

  function fmtBytes(n) {
    n = Number(n) || 0;
    if (n < 1024) return n + ' B';
    if (n < 1024 * 1024) return (n / 1024).toFixed(1) + ' KB';
    if (n < 1024 * 1024 * 1024) return (n / 1024 / 1024).toFixed(1) + ' MB';
    return (n / 1024 / 1024 / 1024).toFixed(2) + ' GB';
  }

  function meterClass(percent) {
    if (percent >= 85) return 'hot';
    if (percent >= 60) return 'warn';
    return '';
  }

  let toastTimer = null;
  function toast(message, isError) {
    const el = $('#toast');
    el.textContent = message;
    el.classList.toggle('error', !!isError);
    el.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove('show'), 2600);
  }

  async function apiGet(url) {
    const res = await fetch(url, { cache: 'no-store' });
    if (!res.ok) throw new Error('HTTP ' + res.status);
    return res.json();
  }

  async function apiJson(url, method, body) {
    const res = await fetch(url, {
      method,
      headers: { 'Content-Type': 'application/json' },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.message || 'HTTP ' + res.status);
    return data;
  }

  // ---------------- tabs ----------------
  function setTab(tab) {
    state.activeTab = tab;
    document.querySelectorAll('.tab').forEach((t) => t.classList.toggle('active', t.dataset.tab === tab));
    document.querySelectorAll('.view').forEach((v) => v.classList.toggle('active', v.id === 'view-' + tab));

    stopClipboardPolling();
    stopMonitorPolling();
    if (tab === 'papan') startClipboardPolling();
    if (tab === 'monitor') startMonitorPolling();
  }

  $('#tabs').addEventListener('click', (e) => {
    const tab = e.target.closest('.tab');
    if (tab) setTab(tab.dataset.tab);
  });

  // ---------------- kirim: upload ----------------
  const dropzone = $('#dropzone');
  const fileInput = $('#fileInput');
  const uploadList = $('#uploadList');

  ['dragenter', 'dragover'].forEach((ev) => dropzone.addEventListener(ev, (e) => {
    e.preventDefault();
    dropzone.classList.add('over');
  }));
  ['dragleave', 'drop'].forEach((ev) => dropzone.addEventListener(ev, (e) => {
    e.preventDefault();
    dropzone.classList.remove('over');
  }));
  dropzone.addEventListener('drop', (e) => {
    if (e.dataTransfer && e.dataTransfer.files.length) uploadFiles([...e.dataTransfer.files]);
  });
  fileInput.addEventListener('change', () => {
    if (fileInput.files.length) uploadFiles([...fileInput.files]);
    fileInput.value = '';
  });

  function renderUploadItem(file) {
    const item = document.createElement('div');
    item.className = 'upload-item';
    item.innerHTML = `<span class="name">${esc(file.name)}</span>
      <span class="bar-wrap"><span class="bar"></span></span>
      <span class="status">menunggu</span>`;
    uploadList.prepend(item);
    return item;
  }

  function uploadOne(file) {
    return new Promise((resolve) => {
      const item = renderUploadItem(file);
      const bar = item.querySelector('.bar');
      const status = item.querySelector('.status');

      const xhr = new XMLHttpRequest();
      xhr.open('PUT', '/api/files?name=' + encodeURIComponent(file.name));
      xhr.upload.onprogress = (e) => {
        if (!e.lengthComputable) return;
        const pct = Math.round((e.loaded / e.total) * 100);
        bar.style.width = pct + '%';
        status.textContent = pct + '%';
      };
      xhr.onload = () => {
        let data = {};
        try { data = JSON.parse(xhr.responseText); } catch (err) { /* diabaikan */ }
        if (xhr.status >= 200 && xhr.status < 300 && data.ok) {
          item.classList.add('done');
          bar.style.width = '100%';
          status.textContent = 'selesai';
          resolve(true);
        } else {
          item.classList.add('fail');
          status.textContent = 'gagal';
          toast(data.message || ('Upload gagal: ' + file.name), true);
          resolve(false);
        }
      };
      xhr.onerror = () => {
        item.classList.add('fail');
        status.textContent = 'gagal';
        toast('Koneksi terputus saat upload ' + file.name, true);
        resolve(false);
      };
      xhr.send(file);
    });
  }

  async function uploadFiles(files) {
    let ok = 0;
    for (const file of files) {
      if (await uploadOne(file)) ok++;
    }
    if (ok) {
      toast(ok + ' file terkirim');
      loadFiles();
    }
  }

  // ---------------- kirim: daftar file ----------------
  async function loadFiles() {
    const list = $('#fileList');
    try {
      const data = await apiGet('/api/files');
      const files = data.files || [];
      if (!files.length) {
        list.innerHTML = '<p class="empty">Belum ada file. Seret file ke area di atas.</p>';
        return;
      }
      list.innerHTML = '';
      files.forEach((f) => {
        const ext = (f.name.split('.').pop() || '?').slice(0, 4);
        const item = document.createElement('div');
        item.className = 'file-item';
        item.innerHTML = `
          <span class="ext">${esc(ext)}</span>
          <span class="meta">
            <div class="name">${esc(f.name)}</div>
            <div class="sub">${fmtBytes(f.size)} · ${esc(f.modified)}</div>
          </span>
          <a class="btn btn-small" href="/files/${encodeURIComponent(f.name)}">Unduh</a>
          <button class="btn btn-small btn-ghost" data-del="${esc(f.name)}">Hapus</button>`;
        item.querySelector('[data-del]').addEventListener('click', () => deleteFile(f.name));
        list.appendChild(item);
      });
    } catch (err) {
      list.innerHTML = '<p class="empty">Gagal memuat daftar file.</p>';
    }
  }

  async function deleteFile(name) {
    if (!confirm('Hapus "' + name + '" dari PC?')) return;
    try {
      await fetch('/api/files?name=' + encodeURIComponent(name), { method: 'DELETE' }).then((r) => r.json());
      toast('File dihapus');
      loadFiles();
    } catch (err) {
      toast('Gagal menghapus file', true);
    }
  }

  $('#refreshFilesBtn').addEventListener('click', loadFiles);
  $('#openFolderBtn').addEventListener('click', async () => {
    try {
      const data = await apiJson('/api/files/open', 'POST');
      toast(data.message || 'Folder dibuka');
    } catch (err) {
      toast('Gagal membuka folder', true);
    }
  });

  // ---------------- papan: clipboard ----------------
  async function pollClipboard() {
    const dot = $('#clipStatus');
    try {
      const data = await apiGet('/api/clipboard');
      const text = data.text || '';
      state.lastClipboard = text;
      $('#pcClipboard').textContent = text || '(kosong)';
      dot.className = 'status-dot ok';
    } catch (err) {
      dot.className = 'status-dot err';
    }
  }

  function startClipboardPolling() {
    pollClipboard();
    state.clipboardTimer = setInterval(pollClipboard, 3000);
  }
  function stopClipboardPolling() {
    clearInterval(state.clipboardTimer);
    state.clipboardTimer = null;
  }

  $('#copyToPhoneBtn').addEventListener('click', async () => {
    const text = state.lastClipboard;
    if (!text) { toast('Clipboard PC kosong', true); return; }
    try {
      await navigator.clipboard.writeText(text);
      toast('Disalin ke clipboard HP');
    } catch (err) {
      const ta = document.createElement('textarea');
      ta.value = text;
      document.body.appendChild(ta);
      ta.select();
      try { document.execCommand('copy'); toast('Disalin ke clipboard HP'); } catch (e2) { toast('Gagal menyalin', true); }
      ta.remove();
    }
  });

  $('#sendToPcBtn').addEventListener('click', async () => {
    const text = $('#phoneClipboardInput').value;
    if (!text) { toast('Teks masih kosong', true); return; }
    try {
      await apiJson('/api/clipboard', 'POST', { text });
      toast('Terkirim ke clipboard PC');
      $('#phoneClipboardInput').value = '';
      pollClipboard();
    } catch (err) {
      toast('Gagal mengirim: ' + err.message, true);
    }
  });
  $('#clearInputBtn').addEventListener('click', () => { $('#phoneClipboardInput').value = ''; });

  // ---------------- monitor ----------------
  function statCard(label, value, sub, percent) {
    let meter = '';
    if (typeof percent === 'number') {
      meter = `<div class="meter"><span class="fill ${meterClass(percent)}" style="width:${Math.min(100, percent)}%"></span></div>`;
    }
    return `<div class="stat-card">
      <div class="label">${esc(label)}</div>
      <div class="value">${value}</div>
      <div class="sub">${sub ? esc(sub) : ''}</div>
      ${meter}
    </div>`;
  }

  function renderDiskBars(target, disks) {
    if (!disks || !disks.length) { target.innerHTML = '<p class="empty">Tidak ada disk terdeteksi.</p>'; return; }
    target.innerHTML = disks.map((d) => `
      <div class="bar-row">
        <div class="bar-head">
          <span>${esc(d.name || d.name)} · ${d.percent}% terpakai</span>
          <span class="mono">${fmtBytes(d.free * 1024 * 1024 * 1024)} bebas dari ${fmtBytes(d.total * 1024 * 1024 * 1024)}</span>
        </div>
        <div class="bar-track"><div class="bar-fill ${meterClass(d.percent)}" style="width:${d.percent}%"></div></div>
      </div>`).join('');
  }

  async function pollMonitor() {
    const grid = $('#monitorGrid');
    try {
      const s = await apiGet('/api/monitor');
      const cards = [];
      cards.push(statCard('CPU', s.cpu + '<small>%</small>', '', s.cpu));
      if (s.ram) {
        cards.push(statCard('RAM', s.ram.percent + '<small>%</small>', `${s.ram.usedMb} / ${s.ram.totalMb} MB`, s.ram.percent));
      }
      if (typeof s.gpu === 'number') cards.push(statCard('GPU', s.gpu + '<small>%</small>', '', s.gpu));
      if (typeof s.tempC === 'number') cards.push(statCard('Suhu', s.tempC + '<small>°C</small>', '', Math.min(100, s.tempC)));
      cards.push(statCard('Jaringan', fmtBytes(s.netBytesPerSec) + '<small>/s</small>', 'total semua interface', null));
      cards.push(statCard('Uptime', (s.uptimeHours || 0) + '<small> jam</small>', `${s.processes || 0} proses`, null));
      grid.innerHTML = cards.join('');
      renderDiskBars($('#diskBars'), s.disks);
    } catch (err) {
      grid.innerHTML = '<p class="empty">Gagal memuat statistik.</p>';
    }
  }

  function startMonitorPolling() {
    pollMonitor();
    state.monitorTimer = setInterval(pollMonitor, 2000);
  }
  function stopMonitorPolling() {
    clearInterval(state.monitorTimer);
    state.monitorTimer = null;
  }

  // ---------------- bersih: file tools ----------------
  async function loadDiskReport() {
    const target = $('#diskReport');
    try {
      const data = await apiGet('/api/files/disk');
      const drives = (data.drives || []).map((d) => ({
        name: d.name,
        percent: d.percent,
        free: d.free / 1024 / 1024 / 1024,
        total: d.total / 1024 / 1024 / 1024,
      }));
      renderDiskBars(target, drives);
    } catch (err) {
      target.innerHTML = '<p class="empty">Gagal memuat informasi disk.</p>';
    }
  }

  function folder() {
    return $('#folderInput').value.trim();
  }

  $('#dupBtn').addEventListener('click', async () => {
    const result = $('#cleanResult');
    result.innerHTML = '<p class="empty">Memindai duplikat… (bisa butuh beberapa detik)</p>';
    try {
      const data = await apiJson('/api/files/duplicates', 'POST', { folder: folder() });
      if (!data.groups.length) {
        result.innerHTML = `<div class="result-block"><h3>Tidak ada duplikat</h3><span class="count">${data.scanned} file diperiksa di ${esc(data.folder)}</span></div>`;
        return;
      }
      result.innerHTML = `
        <div class="result-block">
          <h3>Ditemukan ${data.groups.length} grup duplikat</h3>
          <span class="count">${data.scanned} file diperiksa · potensi hemat <span class="wasted">${fmtBytes(data.wastedBytes)}</span>${data.truncated ? ' (dibatasi 5000 file)' : ''}</span>
          ${data.groups.map((g) => `<ul>${g.files.map((f) => `<li>${esc(f.path)}</li>`).join('')}</ul>`).join('')}
        </div>`;
    } catch (err) {
      result.innerHTML = `<div class="result-block"><h3>Gagal</h3><span class="count">${esc(err.message)}</span></div>`;
    }
  });

  async function organize(dryRun) {
    const result = $('#cleanResult');
    if (!dryRun && !confirm('Pindahkan file ke subfolder berdasarkan jenisnya di:\n' + folder())) return;
    result.innerHTML = '<p class="empty">Memproses…</p>';
    try {
      const data = await apiJson('/api/files/organize', 'POST', { folder: folder(), dryRun });
      if (dryRun) {
        if (!data.plan.length) {
          result.innerHTML = '<div class="result-block"><h3>Tidak ada file untuk dirapikan</h3></div>';
          return;
        }
        result.innerHTML = `
          <div class="result-block">
            <h3>Preview: ${data.plan.length} file akan dipindahkan</h3>
            <table class="plan-table">${data.plan.map((p) => `<tr><td>${esc(p.file)}</td><td>→</td><td>${esc(p.to)}</td></tr>`).join('')}</table>
          </div>`;
      } else {
        result.innerHTML = `
          <div class="result-block">
            <h3>${data.moved} file dipindahkan</h3>
            ${data.errors && data.errors.length ? '<ul>' + data.errors.map((e) => `<li>${esc(e)}</li>`).join('') + '</ul>' : ''}
          </div>`;
        toast(data.moved + ' file dirapikan');
      }
    } catch (err) {
      result.innerHTML = `<div class="result-block"><h3>Gagal</h3><span class="count">${esc(err.message)}</span></div>`;
    }
  }

  $('#organizePreviewBtn').addEventListener('click', () => organize(true));
  $('#organizeRunBtn').addEventListener('click', () => organize(false));

  // ---------------- init ----------------
  function tickClock() {
    const now = new Date();
    $('#clock').textContent = String(now.getHours()).padStart(2, '0') + ':' + String(now.getMinutes()).padStart(2, '0');
  }

  (async function init() {
    tickClock();
    setInterval(tickClock, 15000);

    try {
      state.info = await apiGet('/api/info');
      const url = `http://${state.info.ip}:${state.info.port}/`;
      $('#phoneUrl').textContent = url;
      $('#folderInput').value = state.info.downloads || state.info.home || '';
      const qr = $('#qrImg');
      qr.onload = () => { qr.hidden = false; };
      qr.onerror = () => { qr.hidden = true; };
      qr.src = 'https://api.qrserver.com/v1/create-qr-code/?size=200x200&data=' + encodeURIComponent(url);
      $('#connLed').className = 'led on';
    } catch (err) {
      $('#connLed').className = 'led';
      $('#connLed').style.background = 'var(--red)';
      toast('Tidak bisa menghubungi server', true);
    }

    loadFiles();
    loadDiskReport();
  })();
})();
