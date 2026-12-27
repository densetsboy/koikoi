/* 同期の設定画面と、いつ同期するかの制御。エンジンは sync.js。
   鍵は取り出し不可の CryptoKey、アクセスキーは IndexedDB に置く。合言葉そのものは保存しない。 */
(() => {
'use strict';
const S = globalThis.KoikoiSync;
const IDLE_MS = 15000;   /* 入力が止まってから送るまで（GitHub の書き込み回数制限のため短くしすぎない） */
const POLL_MS = 60000;

let dbPromise = null;
function openDB(){
  return dbPromise ||= new Promise((resolve, reject) => {
    const req = indexedDB.open('koikoi-sync', 1);
    req.onupgradeneeded = () => req.result.createObjectStore('kv');
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => { dbPromise = null; reject(req.error); };
  });
}
async function kv(mode, fn){
  const db = await openDB();
  return new Promise((resolve, reject) => {
    const tx = db.transaction('kv', mode);
    const req = fn(tx.objectStore('kv'));
    tx.oncomplete = () => resolve(req.result);
    tx.onerror = tx.onabort = () => reject(tx.error);
  });
}
const read = k => kv('readonly', s => s.get(k));
const write = (k, v) => kv('readwrite', s => s.put(v, k));

/* 複数のタブが同時に同期しないようにする */
const exclusive = fn => navigator.locks ? navigator.locks.request('koikoi-sync', fn) : fn();

globalThis.KoikoiInitSync = app => {
  const $ = s => document.querySelector(s);
  const el = { dialog: $('#syncDialog'), btn: $('#syncBtn'), form: $('#syncForm'), repo: $('#syncRepo'), token: $('#syncToken'),
    pass: $('#syncPass'), msg: $('#syncMsg'), setup: $('#syncSetup'), on: $('#syncOn'), info: $('#syncInfo'),
    connect: $('#syncConnect'), now: $('#syncNow'), off: $('#syncOff'), close: $('#syncClose') };
  let config = null, running = null, again = false, timer = null, status = 'off', detail = '', lastOK = null;

  function show(s, d = ''){
    status = s; detail = d;
    el.btn.dataset.state = s;
    el.btn.setAttribute('aria-label', '同期: ' + text());
    el.setup.hidden = !!config; el.on.hidden = !config;
    el.info.textContent = text();
  }
  function text(){
    if (!config) return 'オフ';
    if (status === 'busy') return '同期しています…';
    if (status === 'error') return detail;
    if (status === 'offline') return 'オフラインです。つながったら同期します';
    return lastOK ? `同期済み（${lastOK.toLocaleTimeString('ja-JP', { hour: '2-digit', minute: '2-digit' })}）${detail}` : 'オン';
  }

  function run(){
    if (!config) return Promise.resolve();
    if (running){ again = true; return running; }
    clearTimeout(timer); timer = null;
    show('busy');
    running = exclusive(async () => {
      config = await read('config') || null; /* 別のタブでオフにされた場合 */
      if (!config) return show('off');
      app.reload();
      const state = await read('state') || S.newState();
      const r = await S.syncOnce({ local: app.local, remote: new S.GitHubRemote(config), key: config.key, state,
        saveState: s => write('state', s) });
      lastOK = new Date();
      show('ok', r.skipped ? ` 未処理 ${r.skipped} 件は次回に再試行します` : '');
      if (r.conflicts) app.flash(`同時に編集されたノートを「競合コピー」として ${r.conflicts} 件残しました`);
    }).catch(e => {
      if (e.code === 'offline') show('offline');
      else show('error', e instanceof S.SyncError ? e.message : '同期に失敗しました');
    }).finally(() => { running = null; if (again){ again = false; schedule(); } });
    return running;
  }
  function schedule(){
    if (!config) return;
    clearTimeout(timer);
    timer = setTimeout(run, IDLE_MS);
  }

  el.btn.addEventListener('click', () => { show(status, detail); el.msg.textContent = ''; el.dialog.showModal(); });
  el.close.addEventListener('click', () => el.dialog.close());
  el.now.addEventListener('click', run);
  el.form.addEventListener('submit', async e => {
    e.preventDefault();
    if (config) return;
    el.connect.disabled = true; el.msg.textContent = '接続しています…';
    try {
      const c = { repo: el.repo.value.trim(), token: el.token.value.trim() };
      const opened = await S.openVault(new S.GitHubRemote(c), el.pass.value);
      const prev = await read('state');
      /* 前と同じ保存先なら続きから。違う保存先なら最初から */
      if (!prev || prev.vault !== opened.vault || prev.repo !== c.repo)
        await write('state', { ...S.newState(), vault: opened.vault, repo: c.repo });
      await write('config', { ...c, key: opened.key });
      config = await read('config');
      el.token.value = el.pass.value = ''; el.msg.textContent = '';
      if (navigator.storage && navigator.storage.persist) navigator.storage.persist().catch(() => {});
      await run();
    } catch(err){
      el.msg.textContent = err.code === 'conflict' ? 'もう一度お試しください' : err instanceof S.SyncError ? err.message : '設定に失敗しました';
    } finally { el.connect.disabled = false; }
  });
  el.off.addEventListener('click', async () => {
    await kv('readwrite', s => s.delete('config'));
    config = null; show('off');
  });

  addEventListener('online', run);
  addEventListener('offline', () => { if (config) show('offline'); });
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' || timer) run(); });
  setInterval(() => { if (document.visibilityState === 'visible' && navigator.onLine && !timer) run(); }, POLL_MS);

  read('config').then(c => { config = c || null; show(config ? 'ok' : 'off'); run(); }).catch(() => show('off'));
  return { changed: schedule };
};
})();
