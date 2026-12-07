/* PC Toolbox - frontend */
(function () {
  'use strict';

  const t = window.I18N.t;
  const TOKEN_KEY = 'pctoolbox.token';
  let authToken = localStorage.getItem(TOKEN_KEY) || '';

  function authHeaders(extra) {
    const headers = Object.assign({}, extra || {});
    if (authToken) headers['X-Toolbox-Token'] = authToken;
    return headers;
  }

  function showLock(message) {
    $('#lockScreen').hidden = false;
    $('#lockError').textContent = message || '';
    setTimeout(() => $('#pinInput').focus(), 50);
  }

  function hideLock() {
    $('#lockScreen').hidden = true;
    $('#lockError').textContent = '';
  }

  // ---------------- state & helpers ----------------
  const state = {
    info: null,
    activeTab: 'kirim',
    clipboardTimer: null,
    monitorTimer: null,
    screenTimer: null,
    liveScreen: true,
    screenSize: null,
    lastPos: null,
    lastClipboard: '',
    selected: new Set(),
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
    const res = await fetch(url, { cache: 'no-store', headers: authHeaders() });
    if (res.status === 401) { showLock(t('lock.required')); throw new Error('auth'); }
    if (!res.ok) throw new Error('HTTP ' + res.status);
    return res.json();
  }

  async function apiJson(url, method, body) {
    const res = await fetch(url, {
      method,
      headers: authHeaders({ 'Content-Type': 'application/json' }),
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    if (res.status === 401) { showLock(t('lock.required')); throw new Error('auth'); }
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.message || 'HTTP ' + res.status);
    return data;
  }

  // ---------------- language ----------------
  const langBtn = $('#langBtn');
  langBtn.textContent = window.I18N.lang.toUpperCase();
  langBtn.addEventListener('click', () => {
    window.I18N.setLang(window.I18N.lang === 'id' ? 'en' : 'id');
    location.reload();
  });

  // ---------------- tabs ----------------
  function setTab(tab) {
    state.activeTab = tab;
    document.querySelectorAll('.tab').forEach((el) => el.classList.toggle('active', el.dataset.tab === tab));
    document.querySelectorAll('.view').forEach((v) => v.classList.toggle('active', v.id === 'view-' + tab));

    stopClipboardPolling();
    stopMonitorPolling();
    stopScreenPolling();
    if (tab === 'papan') startClipboardPolling();
    if (tab === 'monitor') startMonitorPolling();
    if (tab === 'kontrol') startScreenPolling();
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
      <span class="status">${esc(t('upload.waiting'))}</span>`;
    uploadList.prepend(item);
    return item;
  }

  function uploadOneDirect(file, item, bar, status) {
    return new Promise((resolve) => {
      const xhr = new XMLHttpRequest();
      xhr.open('PUT', '/api/files?name=' + encodeURIComponent(file.name));
      if (authToken) xhr.setRequestHeader('X-Toolbox-Token', authToken);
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
          status.textContent = t('upload.done');
          resolve(true);
        } else {
          item.classList.add('fail');
          status.textContent = t('upload.failed');
          toast(data.message || t('upload.failedName', { name: file.name }), true);
          resolve(false);
        }
      };
      xhr.onerror = () => {
        item.classList.add('fail');
        status.textContent = t('upload.failed');
        toast(t('upload.disconnected', { name: file.name }), true);
        resolve(false);
      };
      xhr.send(file);
    });
  }

  async function uploadOneResumable(file, item, bar, status) {
    try {
      // init
      const initRes = await fetch('/api/upload/init', {
        method: 'POST',
        headers: authHeaders({ 'Content-Type': 'application/json' }),
        body: JSON.stringify({ name: file.name, size: file.size }),
      });
      if (initRes.status === 401) { showLock(t('lock.required')); return false; }
      const init = await initRes.json().catch(() => ({}));
      if (!initRes.ok || !init.ok) {
        item.classList.add('fail');
        status.textContent = t('upload.failed');
        toast(init.message || t('upload.failedName', { name: file.name }), true);
        return false;
      }
      const uploadId = init.uploadId;
      const chunkSize = init.chunkSize || (4 * 1024 * 1024);
      const totalChunks = Math.ceil(file.size / chunkSize);
      // check status for resume
      let uploadedSet = new Set();
      try {
        const stRes = await fetch('/api/upload/status?uploadId=' + encodeURIComponent(uploadId), { headers: authHeaders() });
        if (stRes.ok) {
          const st = await stRes.json();
          if (st && st.uploaded) st.uploaded.forEach((i) => uploadedSet.add(i));
        }
      } catch (e) { /* ignore */ }
      let sentBytes = 0;
      // estimate sent bytes from uploaded chunks
      for (let i = 0; i < totalChunks; i++) {
        if (uploadedSet.has(i)) {
          const start = i * chunkSize;
          const end = Math.min(start + chunkSize, file.size);
          sentBytes += (end - start);
        }
      }
      bar.style.width = (file.size > 0 ? Math.round((sentBytes / file.size) * 100) : 0) + '%';
      status.textContent = (file.size > 0 ? Math.round((sentBytes / file.size) * 100) : 0) + '%';
      for (let i = 0; i < totalChunks; i++) {
        if (uploadedSet.has(i)) continue;
        const start = i * chunkSize;
        const end = Math.min(start + chunkSize, file.size);
        const chunk = file.slice(start, end);
        const putRes = await fetch('/api/upload/chunk?uploadId=' + encodeURIComponent(uploadId) + '&index=' + i, {
          method: 'PUT',
          headers: authHeaders(),
          body: chunk,
        });
        if (!putRes.ok) {
          const err = await putRes.json().catch(() => ({}));
          item.classList.add('fail');
          status.textContent = t('upload.failed');
          toast(err.message || t('upload.failedName', { name: file.name }), true);
          return false;
        }
        sentBytes += (end - start);
        const pct = Math.round((sentBytes / file.size) * 100);
        bar.style.width = pct + '%';
        status.textContent = pct + '%';
      }
      // finalize
      const finRes = await fetch('/api/upload/finalize?uploadId=' + encodeURIComponent(uploadId), {
        method: 'POST',
        headers: authHeaders(),
      });
      const fin = await finRes.json().catch(() => ({}));
      if (!finRes.ok || !fin.ok) {
        item.classList.add('fail');
        status.textContent = t('upload.failed');
        toast(fin.message || t('upload.failedName', { name: file.name }), true);
        return false;
      }
      item.classList.add('done');
      bar.style.width = '100%';
      status.textContent = t('upload.done');
      return true;
    } catch (e) {
      item.classList.add('fail');
      status.textContent = t('upload.failed');
      toast(t('upload.disconnected', { name: file.name }), true);
      return false;
    }
  }

  function uploadOne(file) {
    return new Promise((resolve) => {
      const item = renderUploadItem(file);
      const bar = item.querySelector('.bar');
      const status = item.querySelector('.status');
      // use resumable for files > 4MB to be safe and demonstrate resumable
      if (file.size > 4 * 1024 * 1024) {
        uploadOneResumable(file, item, bar, status).then(resolve);
      } else {
        uploadOneDirect(file, item, bar, status).then(resolve);
      }
    });
  }

  async function uploadFiles(files) {
    let ok = 0;
    for (const file of files) {
      if (await uploadOne(file)) ok++;
    }
    if (ok) {
      toast(t('upload.sent', { n: ok }));
      loadFiles();
    }
  }

  // ---------------- kirim: daftar file ----------------
  function updateSelectedButton() {
    $('#zipSelectedBtn').disabled = state.selected.size === 0;
  }

  async function loadFiles() {
    const list = $('#fileList');
    try {
      const data = await apiGet('/api/files');
      const files = data.files || [];
      const existing = new Set(files.map((f) => f.name));
      state.selected = new Set([...state.selected].filter((n) => existing.has(n)));
      updateSelectedButton();
      if (!files.length) {
        list.innerHTML = `<p class="empty">${esc(t('files.empty'))}</p>`;
        return;
      }
      list.innerHTML = '';
      files.forEach((f) => {
        const ext = (f.name.split('.').pop() || '?').slice(0, 4);
        const item = document.createElement('div');
        item.className = 'file-item';
        item.innerHTML = `
          <input type="checkbox" class="pick" data-pick="${esc(f.name)}" ${state.selected.has(f.name) ? 'checked' : ''}>
          <span class="ext">${esc(ext)}</span>
          <span class="meta">
            <div class="name">${esc(f.name)}</div>
            <div class="sub">${fmtBytes(f.size)} · ${esc(f.modified)}</div>
          </span>
          <a class="btn btn-small" href="/files/${encodeURIComponent(f.name)}${authToken ? '?token=' + encodeURIComponent(authToken) : ''}">${esc(t('files.download'))}</a>
          <button class="btn btn-small btn-ghost" data-del="${esc(f.name)}">${esc(t('files.delete'))}</button>`;
        item.querySelector('[data-del]').addEventListener('click', () => deleteFile(f.name));
        item.querySelector('[data-pick]').addEventListener('change', (e) => {
          if (e.target.checked) state.selected.add(f.name);
          else state.selected.delete(f.name);
          updateSelectedButton();
        });
        list.appendChild(item);
      });
    } catch (err) {
      list.innerHTML = `<p class="empty">${esc(t('files.loadFailed'))}</p>`;
    }
  }

  $('#zipSelectedBtn').addEventListener('click', async () => {
    const names = [...state.selected];
    if (!names.length) return;
    try {
      const res = await fetch('/api/files/zip', {
        method: 'POST',
        headers: authHeaders({ 'Content-Type': 'application/json' }),
        body: JSON.stringify({ names }),
      });
      if (res.status === 401) { showLock(t('lock.required')); return; }
      if (!res.ok) throw new Error('HTTP ' + res.status);
      const blob = await res.blob();
      const a = document.createElement('a');
      a.href = URL.createObjectURL(blob);
      a.download = 'toolbox-files.zip';
      document.body.appendChild(a);
      a.click();
      a.remove();
      URL.revokeObjectURL(a.href);
    } catch (err) {
      toast(t('send.zipFailed'), true);
    }
  });

  async function deleteFile(name) {
    if (!confirm(t('files.confirmDelete', { name }))) return;
    try {
      await fetch('/api/files?name=' + encodeURIComponent(name), { method: 'DELETE' }).then((r) => r.json());
      toast(t('files.deleted'));
      loadFiles();
    } catch (err) {
      toast(t('files.deleteFailed'), true);
    }
  }

  $('#refreshFilesBtn').addEventListener('click', loadFiles);
  $('#openFolderBtn').addEventListener('click', async () => {
    try {
      const data = await apiJson('/api/files/open', 'POST');
      toast(data.message || t('files.folderOpened'));
    } catch (err) {
      toast(t('files.folderFailed'), true);
    }
  });

  // ---------------- papan: clipboard ----------------
  async function pollClipboard() {
    const dot = $('#clipStatus');
    try {
      const data = await apiGet('/api/clipboard');
      const text = data.text || '';
      state.lastClipboard = text;
      $('#pcClipboard').textContent = text || t('board.empty');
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
    if (!text) { toast(t('clip.emptyPc'), true); return; }
    try {
      await navigator.clipboard.writeText(text);
      toast(t('clip.copied'));
    } catch (err) {
      const ta = document.createElement('textarea');
      ta.value = text;
      document.body.appendChild(ta);
      ta.select();
      try { document.execCommand('copy'); toast(t('clip.copied')); } catch (e2) { toast(t('clip.copyFailed'), true); }
      ta.remove();
    }
  });

  $('#sendToPcBtn').addEventListener('click', async () => {
    const text = $('#phoneClipboardInput').value;
    if (!text) { toast(t('clip.textEmpty'), true); return; }
    try {
      await apiJson('/api/clipboard', 'POST', { text });
      toast(t('clip.sentToPc'));
      $('#phoneClipboardInput').value = '';
      pollClipboard();
    } catch (err) {
      toast(t('clip.sendFailed', { msg: err.message }), true);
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
    if (!disks || !disks.length) { target.innerHTML = `<p class="empty">${esc(t('monitor.noDisk'))}</p>`; return; }
    target.innerHTML = disks.map((d) => `
      <div class="bar-row">
        <div class="bar-head">
          <span>${esc(d.name)} · ${esc(t('monitor.used', { percent: d.percent }))}</span>
          <span class="mono">${esc(t('monitor.freeOf', { free: fmtBytes(d.free * 1024 * 1024 * 1024), total: fmtBytes(d.total * 1024 * 1024 * 1024) }))}</span>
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
      if (typeof s.tempC === 'number') cards.push(statCard(t('monitor.temp'), s.tempC + '<small>°C</small>', '', Math.min(100, s.tempC)));
      cards.push(statCard(t('monitor.network'), fmtBytes(s.netBytesPerSec) + '<small>/s</small>', t('monitor.allInterfaces'), null));
      cards.push(statCard(t('monitor.uptime'), (s.uptimeHours || 0) + `<small>${esc(t('monitor.hours'))}</small>`, t('monitor.processes', { n: s.processes || 0 }), null));
      grid.innerHTML = cards.join('');
      renderDiskBars($('#diskBars'), s.disks);
    } catch (err) {
      grid.innerHTML = `<p class="empty">${esc(t('monitor.loadFailed'))}</p>`;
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

  // ---------------- kontrol: layar & input ----------------
  let screenObjectUrl = null;

  async function captureScreen() {
    const img = $('#screenImg');
    const loading = $('#screenLoading');
    try {
      const res = await fetch('/api/screen', { cache: 'no-store', headers: authHeaders() });
      if (res.status === 401) { showLock(t('lock.required')); return; }
      if (!res.ok) throw new Error('HTTP ' + res.status);

      const width = Number(res.headers.get('X-Screen-Width') || 0);
      const height = Number(res.headers.get('X-Screen-Height') || 0);
      state.screenSize = {
        width,
        height,
        left: Number(res.headers.get('X-Screen-Left') || 0),
        top: Number(res.headers.get('X-Screen-Top') || 0),
      };
      const blob = await res.blob();
      if (screenObjectUrl) URL.revokeObjectURL(screenObjectUrl);
      screenObjectUrl = URL.createObjectURL(blob);
      img.src = screenObjectUrl;
      loading.hidden = true;
      $('#screenInfo').textContent = width + '×' + height;
    } catch (err) {
      loading.hidden = false;
      loading.textContent = t('control.failed');
    }
  }

  function startScreenPolling() {
    captureScreen();
    state.screenTimer = setInterval(() => {
      if (state.liveScreen && state.activeTab === 'kontrol') captureScreen();
    }, 1500);
  }

  function stopScreenPolling() {
    clearInterval(state.screenTimer);
    state.screenTimer = null;
  }

  function screenToPc(evt) {
    const img = $('#screenImg');
    const size = state.screenSize;
    if (!size || !img.clientWidth) return null;
    const rect = img.getBoundingClientRect();
    const rx = (evt.clientX - rect.left) / rect.width;
    const ry = (evt.clientY - rect.top) / rect.height;
    if (rx < 0 || rx > 1 || ry < 0 || ry > 1) return null;
    return {
      x: Math.round(size.left + rx * size.width),
      y: Math.round(size.top + ry * size.height),
    };
  }

  async function sendMouse(pos, action, delta) {
    try {
      await apiJson('/api/mouse', 'POST', { x: pos.x, y: pos.y, action, delta });
      state.lastPos = pos;
      return true;
    } catch (err) {
      toast(t('control.failed'), true);
      return false;
    }
  }

  function requirePos() {
    if (!state.lastPos) { toast(t('control.noPosition'), true); return false; }
    return true;
  }

  $('#screenImg').addEventListener('click', (e) => {
    const pos = screenToPc(e);
    if (!pos) return;
    sendMouse(pos, 'click').then((ok) => { if (ok) toast(t('control.clicked')); });
  });
  $('#leftClickBtn').addEventListener('click', () => { if (requirePos()) sendMouse(state.lastPos, 'click'); });
  $('#rightClickBtn').addEventListener('click', () => { if (requirePos()) sendMouse(state.lastPos, 'rightclick'); });
  $('#scrollUpBtn').addEventListener('click', () => { if (requirePos()) sendMouse(state.lastPos, 'scroll', 120); });
  $('#scrollDownBtn').addEventListener('click', () => { if (requirePos()) sendMouse(state.lastPos, 'scroll', -120); });

  $('#screenToggleBtn').addEventListener('click', () => {
    state.liveScreen = !state.liveScreen;
    $('#screenToggleBtn').classList.toggle('btn-ghost', !state.liveScreen);
    if (state.liveScreen) captureScreen();
  });

  async function sendText(url, body) {
    try {
      await apiJson(url, 'POST', body);
      toast(t('control.sent'));
    } catch (err) {
      toast(t('control.failed'), true);
    }
  }
  $('#typeBtn').addEventListener('click', () => {
    const text = $('#typeInput').value;
    if (text) sendText('/api/type', { text });
  });
  $('#hotkeyBtn').addEventListener('click', () => {
    const keys = $('#hotkeyInput').value.trim();
    if (keys) sendText('/api/hotkey', { keys });
  });

  // ---------------- pencarian file ----------------
  async function runSearch() {
    const query = $('#searchInput').value.trim();
    if (query.length < 2) { toast(t('search.hint'), true); return; }
    const target = $('#searchResults');
    target.innerHTML = `<p class="empty">${esc(t('common.loading'))}</p>`;
    try {
      const data = await apiGet('/api/search?q=' + encodeURIComponent(query));
      const results = data.results || [];
      if (!results.length) {
        target.innerHTML = `<p class="empty">${esc(t('search.empty'))}</p>`;
        return;
      }
      target.innerHTML = `<p class="empty">${esc(t('search.found', { n: results.length, root: data.root }))}</p>` +
        results.map((f) => `
          <div class="file-item">
            <span class="ext">${esc((f.name.split('.').pop() || '?').slice(0, 4))}</span>
            <span class="meta">
              <div class="name">${esc(f.name)}</div>
              <div class="sub">${esc(f.path)} · ${fmtBytes(f.size)} · ${esc(f.modified)}</div>
            </span>
            <a class="btn btn-small" href="/api/search/download?path=${encodeURIComponent(f.path)}${authToken ? '&token=' + encodeURIComponent(authToken) : ''}">${esc(t('search.download'))}</a>
          </div>`).join('');
    } catch (err) {
      target.innerHTML = `<p class="empty">${esc(t('search.failed'))}</p>`;
    }
  }
  $('#searchBtn').addEventListener('click', runSearch);
  $('#searchInput').addEventListener('keydown', (e) => { if (e.key === 'Enter') runSearch(); });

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
      target.innerHTML = `<p class="empty">${esc(t('clean.diskFailed'))}</p>`;
    }
  }

  function folder() {
    return $('#folderInput').value.trim();
  }

  $('#dupBtn').addEventListener('click', async () => {
    const result = $('#cleanResult');
    result.innerHTML = `<p class="empty">${esc(t('clean.scanning'))}</p>`;
    try {
      const data = await apiJson('/api/files/duplicates', 'POST', { folder: folder() });
      if (!data.groups.length) {
        result.innerHTML = `<div class="result-block"><h3>${esc(t('clean.noDuplicates'))}</h3><span class="count">${esc(t('clean.scannedIn', { count: data.scanned, folder: data.folder }))}</span></div>`;
        return;
      }
      result.innerHTML = `
        <div class="result-block">
          <h3>${esc(t('clean.groups', { n: data.groups.length }))}</h3>
          <span class="count">${esc(t('clean.summary', { count: data.scanned, wasted: fmtBytes(data.wastedBytes) }))}${data.truncated ? esc(t('clean.limited')) : ''}</span>
          ${data.groups.map((g) => `<ul>${g.files.map((f) => `<li>${esc(f.path)}</li>`).join('')}</ul>`).join('')}
        </div>`;
    } catch (err) {
      result.innerHTML = `<div class="result-block"><h3>${esc(t('clean.failed'))}</h3><span class="count">${esc(err.message)}</span></div>`;
    }
  });

  async function organize(dryRun) {
    const result = $('#cleanResult');
    if (!dryRun && !confirm(t('clean.confirmOrganize', { folder: folder() }))) return;
    result.innerHTML = `<p class="empty">${esc(t('clean.processing'))}</p>`;
    try {
      const data = await apiJson('/api/files/organize', 'POST', { folder: folder(), dryRun });
      if (dryRun) {
        if (!data.plan.length) {
          result.innerHTML = `<div class="result-block"><h3>${esc(t('clean.nothingToTidy'))}</h3></div>`;
          return;
        }
        result.innerHTML = `
          <div class="result-block">
            <h3>${esc(t('clean.previewTitle', { n: data.plan.length }))}</h3>
            <table class="plan-table">${data.plan.map((p) => `<tr><td>${esc(p.file)}</td><td>→</td><td>${esc(p.to)}</td></tr>`).join('')}</table>
          </div>`;
      } else {
        result.innerHTML = `
          <div class="result-block">
            <h3>${esc(t('clean.movedTitle', { n: data.moved }))}</h3>
            ${data.errors && data.errors.length ? '<ul>' + data.errors.map((e) => `<li>${esc(e)}</li>`).join('') + '</ul>' : ''}
          </div>`;
        toast(t('clean.tidied', { n: data.moved }));
      }
    } catch (err) {
      result.innerHTML = `<div class="result-block"><h3>${esc(t('clean.failed'))}</h3><span class="count">${esc(err.message)}</span></div>`;
    }
  }

  $('#organizePreviewBtn').addEventListener('click', () => organize(true));
  $('#organizeRunBtn').addEventListener('click', () => organize(false));

  // ---------------- lock (PIN) ----------------
  $('#lockForm').addEventListener('submit', async (e) => {
    e.preventDefault();
    const pin = $('#pinInput').value.trim();
    if (!pin) return;
    try {
      const res = await fetch('/api/auth', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ pin }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok || !data.ok) {
        showLock(t('lock.wrong'));
        $('#pinInput').select();
        return;
      }
      authToken = data.token || '';
      if (authToken) localStorage.setItem(TOKEN_KEY, authToken);
      hideLock();
      $('#pinInput').value = '';
      initApp();
    } catch (err) {
      showLock(t('lock.wrong'));
    }
  });

  // ---------------- init ----------------
  function tickClock() {
    const now = new Date();
    $('#clock').textContent = String(now.getHours()).padStart(2, '0') + ':' + String(now.getMinutes()).padStart(2, '0');
  }

  async function initApp() {
    try {
      state.info = await apiGet('/api/info');
      const url = `http://${state.info.ip}:${state.info.port}/`;
      $('#phoneUrl').textContent = url;
      $('#folderInput').value = state.info.downloads || state.info.home || '';
      $('#zipBtn').href = '/api/files/zip' + (authToken ? '?token=' + encodeURIComponent(authToken) : '');
      const qrImg = $('#qrImg');
      try {
        const gen = qrcode(0, 'M');
        gen.addData(url);
        gen.make();
        qrImg.onload = () => { qrImg.hidden = false; };
        qrImg.src = gen.createDataURL(6, 4);
      } catch (e) {
        qrImg.hidden = true;
      }
      $('#connLed').className = 'led on';
    } catch (err) {
      if (err.message === 'auth') return;
      $('#connLed').className = 'led';
      $('#connLed').style.background = 'var(--red)';
      toast(t('app.serverUnreachable'), true);
      return;
    }

    if (state.info.pinRequired && !authToken) {
      showLock(t('lock.required'));
      return;
    }

    loadFiles();
    loadDiskReport();
  }

  tickClock();
  setInterval(tickClock, 15000);
  initApp();
})();
