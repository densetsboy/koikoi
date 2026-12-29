(() => {
'use strict';

const KEY = 'koikoi.notes.v1';
const TKEY = 'koikoi.theme';
const MKEY = 'koikoi.mode';

/* 旧 BlackNote からのデータ移行 */
const OLD_KEY = 'blacknote.notes.v1';
if (!localStorage.getItem(KEY) && localStorage.getItem(OLD_KEY)) {
  localStorage.setItem(KEY, localStorage.getItem(OLD_KEY));
}

const $ = s => document.querySelector(s);
const el = {
  list: $('#list'), search: $('#search'), count: $('#count'),
  title: $('#title'), body: $('#body'), preview: $('#preview'),
  modeBtn: $('#modeBtn'), themeBtn: $('#themeBtn'), backBtn: $('#backBtn'),
  newBtn: $('#newBtn'), menuBtn: $('#menuBtn'), menu: $('#menu'),
  trashBtn: $('#trashBtn'), toast: $('#toast'), fileInput: $('#fileInput'),
  imageInput: $('#imageInput'), tagbar: $('#tagbar'), tagList: $('#tagList')
};

let notes = [];
let currentId = null;
let showTrash = false;
let selectedTag = null;
let mode = localStorage.getItem(MKEY) || 'edit';
let saveTimer = null;
let toastTimer = null;
let lastRaw = null;   /* このタブが最後に読み書きした保存内容 */
let sync = null;

const esc = s => String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;')
  .replace(/"/g,'&quot;').replace(/'/g,'&#39;');
const isWebLink = u => /^(https?:|mailto:)/i.test(u);
/* 外部サーバーの画像は読み込まない（開いただけで相手に通信が届くため） */
const isLocalImage = u => {
  try { const x = new URL(u, location.href); return x.origin === location.origin || x.protocol === 'data:'; }
  catch(e){ return false; }
};
const { newId, normalizeId, encodeNote } = globalThis.KoikoiSync;
const nowISO = () => new Date().toISOString();
const getNote = id => notes.find(n => n.id === id) || null;

function flash(msg){
  el.toast.textContent = msg;
  el.toast.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { el.toast.hidden = true; }, 1600);
}

/* ---------- IndexedDB（画像） ---------- */
const DB_NAME = 'koikoi-images';
const DB_STORE = 'images';
let dbPromise = null;
function openDB(){
  if (dbPromise) return dbPromise;
  dbPromise = new Promise((resolve, reject) => {
    const req = indexedDB.open(DB_NAME, 1);
    req.onupgradeneeded = () => {
      const db = req.result;
      if (!db.objectStoreNames.contains(DB_STORE)) db.createObjectStore(DB_STORE);
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
  return dbPromise;
}
async function putImage(id, blob){
  const db = await openDB();
  return new Promise((res, rej) => {
    const tx = db.transaction(DB_STORE, 'readwrite');
    tx.objectStore(DB_STORE).put(blob, id);
    tx.oncomplete = () => res();
    tx.onerror = tx.onabort = () => rej(tx.error);
  });
}
async function getImage(id){
  const db = await openDB();
  return new Promise((res, rej) => {
    const tx = db.transaction(DB_STORE, 'readonly');
    const req = tx.objectStore(DB_STORE).get(id);
    req.onsuccess = () => res(req.result);
    req.onerror = () => rej(req.error);
  });
}
async function getAllImages(){
  const db = await openDB();
  return new Promise((res, rej) => {
    const tx = db.transaction(DB_STORE, 'readonly');
    const s = tx.objectStore(DB_STORE);
    const keysReq = s.getAllKeys();
    const valsReq = s.getAll();
    tx.oncomplete = () => res({ keys: keysReq.result, vals: valsReq.result });
    tx.onerror = () => rej(tx.error);
  });
}

/* ---------- storage ---------- */
function load(){
  try {
    const raw = localStorage.getItem(KEY);
    lastRaw = raw;
    notes = raw ? JSON.parse(raw) : [];
    if (!Array.isArray(notes)) notes = [];
    for (const n of notes) n.id = normalizeId(n.id); /* Mac / iPhone 版と同じUUIDにそろえる */
  } catch(e){ notes = []; }
}
/* 別のタブが保存した内容を取り込む。入力途中のものがあれば先にこのタブを優先する */
function reloadIfChanged(){
  if (saveTimer || localStorage.getItem(KEY) === lastRaw) return;
  load(); refreshAfterSync();
}
function persist({ fromSync = false } = {}){
  const pending = !!saveTimer; /* 同期の書き込みに重なった、ユーザーの入力 */
  clearTimeout(saveTimer); saveTimer = null;
  try { const raw = JSON.stringify(notes); localStorage.setItem(KEY, raw); lastRaw = raw; }
  catch(e){ flash('保存に失敗しました'); if (fromSync) throw e; return; }
  if ((!fromSync || pending) && sync) sync.changed();
}
function scheduleSave(){
  clearTimeout(saveTimer);
  saveTimer = setTimeout(() => { persist(); renderList(); }, 350);
}
function updateNote(id, patch){
  const n = getNote(id); if (!n) return;
  Object.assign(n, patch, { updated: nowISO() });
  scheduleSave();
}

/* ---------- title ---------- */
function displayTitle(n){
  const t = (n.title || '').trim();
  if (t) return t;
  const first = (n.body || '').split('\n').find(l => l.trim());
  if (!first) return '無題のノート';
  return first.replace(/^#+\s*/, '').slice(0, 40);
}

/* ---------- list ---------- */
function renderList(){
  const q = (el.search.value || '').trim().toLowerCase();
  const items = notes
    .filter(n => !!n.deleted === showTrash)
    .filter(n => !selectedTag || (n.tags || []).includes(selectedTag))
    .filter(n => !q || ((n.title||'') + ' ' + (n.body||'')).toLowerCase().includes(q))
    .sort((a,b) => (b.updated||'').localeCompare(a.updated||''));

  el.list.innerHTML = '';
  if (!items.length){
    el.list.innerHTML = `<div class="empty">${showTrash ? 'ゴミ箱は空です' : 'ノートがありません'}</div>`;
  }
  for (const n of items){
    const d = document.createElement('div');
    d.className = 'note-row' + (n.id === currentId ? ' active' : '');
    const ex = (n.body || '').replace(/\n/g, ' ').slice(0, 60);
    d.innerHTML = `<div class="nt">${esc(displayTitle(n))}</div><div class="ne">${esc(ex) || '&nbsp;'}</div>`;
    d.addEventListener('click', () => openNote(n.id));
    el.list.appendChild(d);
  }
  el.count.textContent = notes.filter(n => !n.deleted).length;
  el.trashBtn.classList.toggle('on', showTrash);
  renderTagList();
}

function renderTagList(){
  const tags = [...new Set(notes.filter(n => !n.deleted).flatMap(n => n.tags || []))].sort();
  el.tagList.innerHTML = '';
  if (!tags.length) return;
  const all = document.createElement('button');
  all.className = 'tag-filter' + (selectedTag === null ? ' active' : '');
  all.textContent = 'すべて';
  all.onclick = () => { selectedTag = null; renderList(); };
  el.tagList.appendChild(all);
  for (const t of tags){
    const b = document.createElement('button');
    b.className = 'tag-filter' + (selectedTag === t ? ' active' : '');
    b.textContent = '#' + t;
    b.onclick = () => { selectedTag = selectedTag === t ? null : t; renderList(); };
    el.tagList.appendChild(b);
  }
}

/* ---------- editor ---------- */
function openNote(id){
  currentId = id;
  renderList();
  renderEditor();
  document.body.dataset.view = 'editor';
}

function renderEditor(){
  const n = getNote(currentId);
  if (!n){
    el.title.value = ''; el.body.value = ''; el.preview.innerHTML = '';
    el.tagbar.innerHTML = ''; return;
  }
  el.title.value = n.title || '';
  el.body.value = n.body || '';
  renderTags();
  renderPreview();
}

function renderTags(){
  const n = getNote(currentId);
  el.tagbar.innerHTML = '';
  if (!n) return;
  for (const t of (n.tags || [])){
    const chip = document.createElement('span');
    chip.className = 'tag-chip';
    chip.innerHTML = `<span>${esc(t)}</span><button>×</button>`;
    chip.querySelector('button').onclick = () => {
      n.tags = n.tags.filter(x => x !== t);
      n.updated = nowISO();
      persist(); renderTags(); renderList();
    };
    el.tagbar.appendChild(chip);
  }
  const add = document.createElement('button');
  add.className = 'tag-add';
  add.textContent = '＋タグ';
  add.onclick = () => {
    const t = prompt('タグ名');
    if (t && t.trim()){
      n.tags = n.tags || [];
      if (!n.tags.includes(t.trim())) n.tags.push(t.trim());
      n.updated = nowISO();
      persist(); renderTags(); renderList();
    }
  };
  el.tagbar.appendChild(add);
}

function renderPreview(){
  if (isSizing()){ sizing.redraw = true; return; } /* 操作中に描き直すとスライダーが消える */
  const n = getNote(currentId);
  el.preview.innerHTML = renderMarkdown(n ? n.body : '');
  const lines = String(n ? n.body : '').split('\n');
  el.preview.querySelectorAll('img').forEach(async img => {
    /* Mac / iPhone 版から同期した画像は images/xxx.png の形で参照されている */
    const src = img.getAttribute('src') || '';
    const id = img.dataset.imgId || (src.startsWith('images/') ? src.slice(7) : '');
    if (img.dataset.size) img.style.width = img.dataset.size + '%';
    if (!id) return;
    const blob = await getImage(id);
    if (!blob) return;
    img.src = URL.createObjectURL(blob);
    if (img.isConnected) addSizer(img, n.id, lines[img.dataset.line]);
  });
}

/* ---------- 画像の表示サイズ ---------- */
let sizing = null; /* 操作中のスライダー { noteId, input, redraw } */
function isSizing(){
  return !!sizing && sizing.noteId === currentId && sizing.input.isConnected;
}
/* 画像の上にスライダーを付ける。動かす間は表示だけを変え、離したときに本文の1行を書き換える */
function addSizer(img, noteId, original){
  const line = Number(img.dataset.line);
  let size = Number(img.dataset.size) || null;
  const row = document.createElement('div');
  row.className = 'img-size';
  const input = document.createElement('input');
  Object.assign(input, { type: 'range', min: 10, max: 100, step: 5, value: size || 100 });
  input.setAttribute('aria-label', '画像の大きさ');
  const label = document.createElement('span');
  const show = v => { img.style.width = v ? v + '%' : ''; label.textContent = (v || 100) + '%'; };
  const begin = () => { if (!sizing || sizing.input !== input) sizing = { noteId, input, redraw: false }; };
  const finish = keep => {
    if (!sizing || sizing.input !== input) return;
    let redraw = sizing.redraw;
    sizing = null;
    const v = Number(input.value), n = getNote(noteId);
    if (keep && n && v !== (size || 100)){
      const lines = (n.body || '').split('\n');
      if (lines[line] === original){
        original = lines[line] = withImageSize(original, v);
        size = v;
        updateNote(noteId, { body: lines.join('\n') });
        if (noteId === currentId) el.body.value = n.body; /* 入力欄が古いままだと次の入力で消える */
      } else redraw = true;
    }
    input.value = size || 100;
    show(size);
    if (redraw) renderPreview();
  };
  input.addEventListener('pointerdown', begin);
  input.addEventListener('input', () => { begin(); show(Number(input.value)); });
  input.addEventListener('change', () => { begin(); finish(true); });
  input.addEventListener('pointerup', () => setTimeout(() => finish(true)));
  input.addEventListener('pointercancel', () => finish(false)); /* 縦スクロールに切り替わった */
  input.addEventListener('blur', () => finish(true));
  show(size);
  row.append(input, label);
  img.before(row); /* 画像の下に置くと、動かす間にスライダーの位置がずれる */
}

function applyMode(){
  document.body.dataset.mode = mode;
  el.modeBtn.textContent = mode === 'edit' ? 'プレビュー' : '編集';
  localStorage.setItem(MKEY, mode);
}

/* ---------- markdown ---------- */
function inline(s){
  let t = esc(s);
  t = t.replace(/`([^`]+)`/g, '<code>$1</code>');
  t = t.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>');
  t = t.replace(/(^|[^*])\*([^*]+)\*/g, '$1<em>$2</em>');
  t = t.replace(/\[([^\]]+)\]\(([^)]+)\)/g, (all, label, href) =>
    isWebLink(href) ? `<a href="${href}" target="_blank" rel="noopener noreferrer">${label}</a>` : label);
  return t;
}

/* 表示サイズは画像行の [ ] の末尾に「|50」の形で書く（本文の幅に対する%。Shared/MarkdownView.swift と同じ規則） */
const SIZE_RE = /\|([1-9][0-9]|100)$/;
function imageSize(text){
  const m = text.match(SIZE_RE);
  return m ? { alt: text.slice(0, m.index), size: Number(m[1]) } : { alt: text, size: null };
}
function withImageSize(line, size){
  const from = line.indexOf('![') + 2, to = line.indexOf(']', from);
  return line.slice(0, from) + imageSize(line.slice(from, to)).alt + '|' + size + line.slice(to);
}

function renderMarkdown(src){
  const lines = String(src).replace(/\r\n/g,'\n').split('\n');
  const out = [];
  let i = 0;
  while (i < lines.length){
    const raw = lines[i];
    if (raw.startsWith('```')){
      const code = []; i++;
      while (i < lines.length && !lines[i].startsWith('```')){ code.push(lines[i]); i++; }
      i++;
      out.push('<pre><code>' + esc(code.join('\n')) + '</code></pre>');
      continue;
    }
    const t = raw.trim();
    if (!t){ i++; continue; }

    const im = t.match(/^!\[([^\]]*)\]\(([^)]+)\)$/);
    if (im){
      const { alt, size } = imageSize(im[1]), src2 = im[2];
      const at = ` data-line="${i}"` + (size ? ` data-size="${size}"` : '');
      if (src2.startsWith('img_')) out.push(`<img alt="${esc(alt)}" data-img-id="${esc(src2)}"${at}>`);
      else if (isLocalImage(src2)) out.push(`<img alt="${esc(alt)}" src="${esc(src2)}"${at}>`);
      else if (isWebLink(src2)) out.push(`<p><a href="${esc(src2)}" target="_blank" rel="noopener noreferrer">画像: ${esc(alt || src2)}</a></p>`);
      else out.push(`<p>${esc(alt)}</p>`);
      i++; continue;
    }

    if (t.startsWith('### ')){ out.push('<h3>'+inline(t.slice(4))+'</h3>'); i++; continue; }
    if (t.startsWith('## ')) { out.push('<h2>'+inline(t.slice(3))+'</h2>'); i++; continue; }
    if (t.startsWith('# '))  { out.push('<h1>'+inline(t.slice(2))+'</h1>'); i++; continue; }
    if (t === '---' || t === '***'){ out.push('<hr>'); i++; continue; }
    if (t.startsWith('> '))  { out.push('<blockquote>'+inline(t.slice(2))+'</blockquote>'); i++; continue; }
    if (/^[-*]\s/.test(t)){
      const items = [];
      while (i < lines.length && /^[-*]\s/.test(lines[i].trim())){
        items.push(lines[i].trim().slice(2)); i++;
      }
      out.push('<ul>' + items.map(x => '<li>'+inline(x)+'</li>').join('') + '</ul>');
      continue;
    }
    if (/^\d+\.\s/.test(t)){
      const items = [];
      while (i < lines.length && /^\d+\.\s/.test(lines[i].trim())){
        items.push(lines[i].trim().replace(/^\d+\.\s/,'')); i++;
      }
      out.push('<ol>' + items.map(x => '<li>'+inline(x)+'</li>').join('') + '</ol>');
      continue;
    }
    out.push('<p>'+inline(t)+'</p>');
    i++;
  }
  return out.join('\n');
}

/* ---------- copy / publish ---------- */
async function copyText(text, label){
  try { await navigator.clipboard.writeText(text); }
  catch(e){
    const ta = document.createElement('textarea');
    ta.value = text; ta.style.position = 'fixed'; ta.style.opacity = '0';
    document.body.appendChild(ta); ta.select();
    document.execCommand('copy'); ta.remove();
  }
  flash(label + 'をコピーしました');
}

function trimToX(s, limit = 280){
  let out = '', n = 0;
  for (const ch of s){
    const w = ch.codePointAt(0) < 128 ? 1 : 2;
    if (n + w > limit - 1) return out.trimEnd() + '…';
    out += ch; n += w;
  }
  return out;
}
function forX(n){
  const title = displayTitle(n);
  const body = (n.body || '').trim();
  return trimToX(body ? title + '\n\n' + body : title, 280);
}
function splitThread(n, limit = 280){
  const body = (n.body || '').trim();
  const title = displayTitle(n);
  const full = body ? title + '\n\n' + body : title;
  const weight = ch => ch.codePointAt(0) < 128 ? 1 : 2;
  if ([...full].reduce((a, ch) => a + weight(ch), 0) <= limit) return [full];
  // "1/N " の分を先に差し引いて分割する。N の桁数が想定を超えたら桁を増やしてやり直す
  for (let digits = 1; ; digits++){
    const room = limit - (digits * 2 + 2);
    const parts = [];
    let cur = '', w = 0;
    for (const ch of full){
      const cw = weight(ch);
      if (w + cw > room){ parts.push(cur); cur = ''; w = 0; }
      cur += ch; w += cw;
    }
    if (cur) parts.push(cur);
    const total = parts.length;
    if (String(total).length <= digits) return parts.map((p, i) => `${i+1}/${total} ${p}`);
  }
}

/* ---------- image ---------- */
async function handleImage(file, noteId = currentId){
  if (!file || !noteId) return;
  const id = 'img_' + Date.now().toString(36) + Math.random().toString(36).slice(2,6);
  await putImage(id, file);
  const n = getNote(noteId); /* 保存を待つ間に別のメモを開いても、元のメモに入れる */
  if (!n) return;
  n.body = (n.body || '') + `\n\n![image](${id})\n`;
  n.updated = nowISO();
  persist();
  if (noteId === currentId){
    const from = el.body.selectionStart, to = el.body.selectionEnd;
    el.body.value = n.body;
    if (document.activeElement === el.body) el.body.setSelectionRange(from, to);
    renderPreview();
  }
  flash('画像を追加しました');
}
async function isImageFile(file){
  if (!file.size) return false;
  if (file.type.startsWith('image/')) return true;
  try { return sniffImage(new Uint8Array(await file.slice(0, 16).arrayBuffer())).startsWith('image/'); }
  catch(e){ return false; } /* フォルダは読めない */
}
async function dropImages(files, noteId){
  let skipped = false, failed = false;
  for (const f of files){
    try {
      if (await isImageFile(f)) await handleImage(f, noteId);
      else skipped = true;
    } catch(e){ failed = true; }
  }
  if (failed) flash('画像を追加できませんでした');
  else if (skipped) flash('画像以外は追加できません');
}

/* ---------- export / import ---------- */
async function exportAll(){
  const images = {};
  try {
    const all = await getAllImages();
    for (let i = 0; i < all.keys.length; i++){
      const blob = all.vals[i];
      if (!blob) continue;
      const buf = await blob.arrayBuffer();
      const bytes = new Uint8Array(buf);
      let bin = '';
      const chunk = 0x8000;
      for (let j = 0; j < bytes.length; j += chunk){
        bin += String.fromCharCode.apply(null, bytes.subarray(j, j + chunk));
      }
      images[all.keys[i]] = { type: blob.type, data: btoa(bin) };
    }
  } catch(e){}

  const data = { app: 'koikoi', version: 2, notes, images };
  const blob = new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `koikoi-${new Date().toISOString().slice(0,10)}.json`;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
  flash('書き出しました');
}

async function importFile(file){
  const r = new FileReader();
  r.onload = async () => {
    try {
      const obj = JSON.parse(r.result);
      const arr = Array.isArray(obj) ? obj : (obj.notes || []);
      let added = 0, updated = 0;
      for (const n of arr){
        if (!n || !n.id) continue;
        n.id = normalizeId(n.id);
        const i = notes.findIndex(x => x.id === n.id);
        if (i === -1){ notes.push(n); added++; }
        else if ((n.updated || '') > (notes[i].updated || '')){ notes[i] = n; updated++; }
      }
      if (obj.images){
        for (const [id, img] of Object.entries(obj.images)){
          const bin = atob(img.data);
          const bytes = new Uint8Array(bin.length);
          for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
          await putImage(id, new Blob([bytes], { type: img.type }));
        }
      }
      persist(); renderList();
      flash(`追加 ${added} / 更新 ${updated}`);
    } catch(e){ flash('読み込みに失敗しました'); }
  };
  r.readAsText(file);
}

/* ---------- theme ---------- */
function applyTheme(t){
  document.documentElement.dataset.theme = t;
  el.themeBtn.textContent = t === 'dark' ? '☀️' : '🌙';
  localStorage.setItem(TKEY, t);
  document.querySelector('meta[name="theme-color"]')
    .setAttribute('content', t === 'dark' ? '#191919' : '#ffffff');
}

/* ---------- events ---------- */
el.newBtn.addEventListener('click', () => {
  const n = { id: newId(), title: '', body: '', tags: [], created: nowISO(), updated: nowISO(), deleted: false };
  notes.unshift(n);
  persist();
  showTrash = false; selectedTag = null;
  openNote(n.id);
  setTimeout(() => el.title.focus(), 280);
});

el.search.addEventListener('input', renderList);
el.trashBtn.addEventListener('click', () => { showTrash = !showTrash; renderList(); });
el.backBtn.addEventListener('click', () => { document.body.dataset.view = 'list'; renderList(); });
el.modeBtn.addEventListener('click', () => {
  mode = mode === 'edit' ? 'preview' : 'edit';
  if (mode === 'preview') renderPreview();
  applyMode();
});
el.themeBtn.addEventListener('click', () => {
  applyTheme(document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark');
});
el.menuBtn.addEventListener('click', () => { el.menu.hidden = !el.menu.hidden; });
document.addEventListener('click', e => {
  if (!el.menu.hidden && !el.menu.contains(e.target) && e.target !== el.menuBtn) el.menu.hidden = true;
});

el.menu.addEventListener('click', async e => {
  const btn = e.target.closest('button[data-act]');
  if (!btn) return;
  const act = btn.dataset.act;
  const n = getNote(currentId);
  el.menu.hidden = true;
  if (!n && act !== 'import') return;

  if (act === 'copyTitle') copyText(displayTitle(n), 'タイトル');
  if (act === 'copyBody')  copyText(n.body || '', '本文');
  if (act === 'copyX')     copyText(forX(n), 'X用テキスト');
  if (act === 'copyThread') copyText(splitThread(n).join('\n\n---\n\n'), 'スレッド');
  if (act === 'share'){
    const text = (n.body || '').trim() || displayTitle(n);
    if (navigator.share){ try { await navigator.share({ title: displayTitle(n), text }); } catch(e){} }
    else copyText(text, '本文');
  }
  if (act === 'image') el.imageInput.click();
  if (act === 'export') exportAll();
  if (act === 'import') el.fileInput.click();
  if (act === 'delete'){
    n.deleted = true; n.updated = nowISO();
    persist();
    document.body.dataset.view = 'list';
    renderList();
    flash('ゴミ箱へ移動しました');
  }
});

el.fileInput.addEventListener('change', e => {
  const f = e.target.files[0];
  if (f) importFile(f);
  e.target.value = '';
});
el.imageInput.addEventListener('change', e => {
  const f = e.target.files[0];
  if (f) handleImage(f);
  e.target.value = '';
});

/* 画像のドラッグ＆ドロップ。この画面の中から始まったドラッグと、文字のドラッグには手を出さない */
let ownDrag = false;
document.addEventListener('dragstart', () => { ownDrag = true; });
document.addEventListener('dragend', () => { ownDrag = false; });
const dropTarget = e => currentId && e.target.closest && e.target.closest('#pane') ? currentId : null;
const hasFiles = e => !ownDrag && !!e.dataTransfer && [...e.dataTransfer.types].includes('Files');
document.addEventListener('dragover', e => {
  if (!hasFiles(e)) return;
  e.preventDefault();
  e.dataTransfer.dropEffect = dropTarget(e) ? 'copy' : 'none';
});
document.addEventListener('drop', e => {
  if (!hasFiles(e)) return;
  e.preventDefault(); /* 画像のページへ移動させない */
  const noteId = dropTarget(e);
  if (noteId) dropImages([...e.dataTransfer.files], noteId);
});

el.title.addEventListener('input', () => { if (currentId) updateNote(currentId, { title: el.title.value }); });
el.body.addEventListener('input', () => { if (currentId) updateNote(currentId, { body: el.body.value }); });

/* ---------- 同期 ---------- */
/* 同期やほかのタブの変更を画面へ反映する。変わっていない入力欄は触らず、カーソルと日本語変換を守る */
function refreshAfterSync(){
  renderList();
  const n = getNote(currentId);
  if (!n){ if (currentId){ currentId = null; renderEditor(); document.body.dataset.view = 'list'; } return; }
  if (el.title.value !== (n.title || '')) el.title.value = n.title || '';
  if (el.body.value !== (n.body || '')){
    const at = el.body.selectionStart;
    el.body.value = n.body || '';
    if (document.activeElement === el.body) el.body.setSelectionRange(at, at);
  }
  renderTags(); renderPreview();
}
function sniffImage(b){
  const at = (i, s) => [...s].every((c, j) => b[i + j] === c.charCodeAt(0));
  if (b[0] === 0xff && b[1] === 0xd8) return 'image/jpeg';
  if (at(1, 'PNG')) return 'image/png';
  if (at(0, 'GIF8')) return 'image/gif';
  if (at(8, 'WEBP')) return 'image/webp';
  if (at(4, 'ftyphei') || at(4, 'ftypmif1')) return 'image/heic';
  return 'application/octet-stream';
}
const syncLocal = {
  ids: () => notes.map(n => n.id),
  get: id => getNote(id),
  replace(n, expected){
    const i = notes.findIndex(x => x.id === n.id);
    if (i < 0 || encodeNote(notes[i]) !== expected) return false;
    if (n.id === currentId && (composing || isSizing())) return false; /* 日本語変換中とサイズの操作中は次回に回す */
    notes[i] = n; persist({ fromSync: true }); refreshAfterSync();
    return true;
  },
  add(n){ notes.push(n); persist({ fromSync: true }); renderList(); },
  remove(id, expected){
    const i = notes.findIndex(x => x.id === id);
    if (i < 0 || encodeNote(notes[i]) !== expected) return false;
    notes.splice(i, 1); persist({ fromSync: true }); refreshAfterSync();
    return true;
  },
  hasImage: async name => !!(await getImage(name)),
  readImage: async name => { const b = await getImage(name); return b ? new Uint8Array(await b.arrayBuffer()) : null; },
  writeImage: async (name, bytes) => { await putImage(name, new Blob([bytes], { type: sniffImage(bytes) })); renderPreview(); }
};
let composing = false;
for (const f of [el.title, el.body]){
  f.addEventListener('compositionstart', () => { composing = true; });
  f.addEventListener('compositionend', () => { composing = false; });
}
window.addEventListener('storage', e => { if (e.key === KEY) reloadIfChanged(); });
window.addEventListener('pagehide', () => { if (saveTimer) persist(); });

/* ---------- init ---------- */
load();
const savedTheme = localStorage.getItem(TKEY)
  || (matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light');
applyTheme(savedTheme);
applyMode();
renderList();
if (window.innerWidth > 760 && notes.length){
  openNote(notes.filter(n => !n.deleted)
    .sort((a,b) => (b.updated||'').localeCompare(a.updated||''))[0]?.id);
}
sync = globalThis.KoikoiInitSync({ local: syncLocal, flash, reload: reloadIfChanged });
})();
