/* koikoi 同期エンジン（DOM に触らない）。
   Shared/SyncEngine.swift と同じ規則で動く。片方を変えたら、もう片方と SYNC.md も直すこと。 */
(() => {
'use strict';

class SyncError extends Error {
  constructor(code, message){ super(message); this.name = 'SyncError'; this.code = code; }
}
const conflict = () => new SyncError('conflict', '他の端末と同時に更新されました');

/* ---------- ノートの正規形（Swift の NoteStore.encode / decode と同じ） ---------- */
const UUID_RE = /^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$/;

/* 旧PWAの 'n...' 形式のIDを、どの端末でも同じ結果になるUUIDへ変換する */
function normalizeId(id){
  const up = String(id).toUpperCase();
  if (UUID_RE.test(up)) return up;
  let hex = '';
  for (let seed = 0; seed < 4; seed++){
    let h = (0x811c9dc5 ^ Math.imul(seed + 1, 0x9e3779b1)) >>> 0;
    for (const ch of String(id)){
      h = Math.imul(h ^ ch.codePointAt(0), 0x01000193) >>> 0;
      h = (h ^ (h >>> 13)) >>> 0;
    }
    hex += h.toString(16).padStart(8, '0');
  }
  hex = hex.toUpperCase();
  return [hex.slice(0,8), hex.slice(8,12), '8' + hex.slice(13,16), 'A' + hex.slice(17,20), hex.slice(20,32)].join('-');
}

function newId(){
  const b = crypto.getRandomValues(new Uint8Array(16));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  const h = [...b].map(x => x.toString(16).padStart(2, '0')).join('').toUpperCase();
  return [h.slice(0,8), h.slice(8,12), h.slice(12,16), h.slice(16,20), h.slice(20)].join('-');
}

/* Swift 側の ISO8601DateFormatter は小数秒を読めないので、秒までにそろえる */
function isoSeconds(s){
  const d = new Date(s);
  return (isNaN(d) ? new Date(0) : d).toISOString().replace(/\.\d+Z$/, 'Z');
}

function encodeNote(n){
  return [
    '---',
    'id: ' + n.id,
    'title: ' + String(n.title || '').replace(/\r?\n/g, ' ').trim(),
    'tags: ' + (n.tags || []).join(','),
    'created: ' + isoSeconds(n.created),
    'updated: ' + isoSeconds(n.updated),
    'deleted: ' + !!n.deleted,
    '---', '',
    String(n.body || '').replace(/\r\n/g, '\n')
  ].join('\n');
}

function decodeNote(text){
  const t = String(text).replace(/\r\n/g, '\n');
  const end = t.indexOf('\n---\n', 3);
  if (!t.startsWith('---\n') || end < 0) return null;
  const head = {};
  for (const line of t.slice(4, end).split('\n')){
    const i = line.indexOf(':');
    if (i > 0) head[line.slice(0, i).trim()] = line.slice(i + 1).trim();
  }
  const id = String(head.id || '').toUpperCase();
  if (!UUID_RE.test(id)) return null;
  let body = t.slice(end + 5);
  if (body.startsWith('\n')) body = body.slice(1);
  return {
    id, title: head.title || '', body,
    tags: (head.tags || '').split(',').map(s => s.trim()).filter(Boolean),
    created: isoSeconds(head.created), updated: isoSeconds(head.updated),
    deleted: (head.deleted || '').toLowerCase() === 'true'
  };
}

/* 端末内で「前回の同期から変わったか」を見るためだけのハッシュ */
function hashText(s){
  let a = 0xdeadbeef, b = 0x41c6ce57;
  for (let i = 0; i < s.length; i++){
    const c = s.charCodeAt(i);
    a = Math.imul(a ^ c, 2654435761); b = Math.imul(b ^ c, 1597334677);
  }
  a = Math.imul(a ^ (a >>> 16), 2246822507) ^ Math.imul(b ^ (b >>> 13), 3266489909);
  b = Math.imul(b ^ (b >>> 16), 2246822507) ^ Math.imul(a ^ (a >>> 13), 3266489909);
  return (b >>> 0).toString(16).padStart(8, '0') + (a >>> 0).toString(16).padStart(8, '0') + s.length.toString(16);
}

const isBlank = n => !(n.title || '').trim() && !(n.body || '').trim() && !(n.tags || []).length;

/* ---------- 画像 ---------- */
const NAME_RE = /^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,120}$/;
/* 本文中の ![..](images/xxx.png) と ![..](img_xxx) から、画像のファイル名を取り出す */
function imageNames(body){
  const out = new Set();
  for (const m of String(body || '').matchAll(/!\[[^\]\n]*\]\(([^)\n]+)\)/g)){
    let p = m[1];
    if (p.startsWith('images/')) p = p.slice(7);
    else if (!p.startsWith('img_')) continue;
    if (NAME_RE.test(p)) out.add(p);
  }
  return [...out];
}

/* ---------- 暗号化（PBKDF2-SHA256 + AES-256-GCM） ---------- */
const enc = new TextEncoder();
const dec = new TextDecoder('utf-8', { fatal: true });
const ITERATIONS = 600000;
const MIN_PASSPHRASE = 10;
const CHECK_TEXT = 'koikoi';
const VAULT_PATH = 'koikoi.json';

function toBase64(bytes){
  let bin = '';
  for (let i = 0; i < bytes.length; i += 0x8000) bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
  return btoa(bin);
}
function fromBase64(s){
  const bin = atob(String(s).replace(/\s/g, ''));
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

async function deriveKey(passphrase, salt, iterations){
  const raw = await crypto.subtle.importKey('raw', enc.encode(passphrase.normalize('NFKC')), 'PBKDF2', false, ['deriveKey']);
  return crypto.subtle.deriveKey({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations }, raw,
    { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
}
/* 形式: iv(12) + 暗号文 + tag(16)。path を認証に含め、ファイルの入れ替えを検出する */
async function seal(key, path, bytes, iv = crypto.getRandomValues(new Uint8Array(12))){
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv, additionalData: enc.encode(path) }, key, bytes));
  const out = new Uint8Array(12 + ct.length);
  out.set(iv); out.set(ct, 12);
  return out;
}
async function open(key, path, bytes){
  try {
    return new Uint8Array(await crypto.subtle.decrypt(
      { name: 'AES-GCM', iv: bytes.subarray(0, 12), additionalData: enc.encode(path) }, key, bytes.subarray(12)));
  } catch(e){ throw new SyncError('decrypt', '暗号を解けないファイルがあります'); }
}

/* 保存先を開く。初回は塩と確認用データを作る。戻り値の key は取り出し不可の CryptoKey */
async function openVault(remote, passphrase){
  if (passphrase.normalize('NFKC').length < MIN_PASSPHRASE)
    throw new SyncError('passphrase', `合言葉は${MIN_PASSPHRASE}文字以上にしてください`);
  for (let attempt = 0; attempt < 2; attempt++){
    const files = await remote.list();
    const version = files.get(VAULT_PATH);
    if (version){
      let v;
      try { v = JSON.parse(dec.decode(await remote.get(VAULT_PATH, version))); } catch(e){ v = null; }
      if (!v || v.app !== 'koikoi' || v.format !== 1 || !(v.iterations >= 100000 && v.iterations <= 5000000))
        throw new SyncError('vault', '保存先の形式が読めません');
      const key = await deriveKey(passphrase, fromBase64(v.salt), v.iterations);
      try { await open(key, VAULT_PATH, fromBase64(v.check)); }
      catch(e){ throw new SyncError('passphrase', '合言葉が違います'); }
      return { key, vault: v.salt };
    }
    if (files.size && [...files.keys()].some(p => /^(posts|images|purged)\//.test(p)))
      throw new SyncError('vault', '保存先の koikoi.json がありません');
    const salt = crypto.getRandomValues(new Uint8Array(16));
    const key = await deriveKey(passphrase, salt, ITERATIONS);
    const check = await seal(key, VAULT_PATH, enc.encode(CHECK_TEXT));
    const body = JSON.stringify({ app: 'koikoi', format: 1, kdf: 'PBKDF2-SHA256', iterations: ITERATIONS,
      salt: toBase64(salt), check: toBase64(check) }, null, 2) + '\n';
    try { await remote.put(VAULT_PATH, enc.encode(body), null); }
    catch(e){ if (e.code === 'conflict') continue; throw e; }
    return { key, vault: toBase64(salt) };
  }
  throw conflict();
}

/* ---------- 保存先: GitHub の非公開リポジトリ ----------
   保存先の約束: list() -> Map(path -> version) / get(path, version) -> bytes
   put(path, bytes, version|null) -> version / remove(path, version)。版が違えば 'conflict' */
class GitHubRemote {
  constructor({ repo, token, fetch: f }){
    if (!/^[A-Za-z0-9-]+\/[A-Za-z0-9._-]+$/.test(repo || '')) throw new SyncError('config', 'リポジトリは「名前/リポジトリ名」の形で入力してください');
    this.repo = repo; this.token = token; this.fetch = f || ((...a) => fetch(...a));
  }
  async call(method, path, { body, accept = 'application/vnd.github+json' } = {}){
    let res;
    const ctl = new AbortController();
    const timer = setTimeout(() => ctl.abort(), 60000);
    try {
      res = await this.fetch(`https://api.github.com/repos/${this.repo}${path}`, {
        method, cache: 'no-store', credentials: 'omit', referrerPolicy: 'no-referrer', signal: ctl.signal,
        headers: { Authorization: `Bearer ${this.token}`, Accept: accept, 'X-GitHub-Api-Version': '2022-11-28',
          ...(body ? { 'Content-Type': 'application/json' } : {}) },
        body: body ? JSON.stringify(body) : undefined
      });
      if (res.ok) return accept.includes('raw') ? new Uint8Array(await res.arrayBuffer()) : await res.json();
    } catch(e){ throw new SyncError('offline', 'インターネットにつながっていません'); }
    finally { clearTimeout(timer); }
    const limited = res.status === 429 || (res.status === 403 &&
      (res.headers.get('retry-after') || res.headers.get('x-ratelimit-remaining') === '0'));
    if (limited) throw new SyncError('limit', 'GitHub の回数制限中です。しばらくして再開します');
    if (res.status === 401) throw new SyncError('auth', 'アクセスキーが無効か、期限切れです');
    if (res.status === 403) throw new SyncError('auth', 'アクセスキーに書き込みの権限がありません');
    if (res.status === 409 || res.status === 422) throw conflict();
    if (res.status === 404) throw new SyncError('notfound', 'リポジトリが見つかりません。名前とアクセスキーの対象を確認してください');
    throw new SyncError('server', `GitHub のエラー (${res.status})`);
  }
  async list(){
    const info = await this.call('GET', '');
    if (info.private !== true) throw new SyncError('public', 'このリポジトリは公開されています。非公開にするまで同期しません');
    let tree;
    try { tree = await this.call('GET', `/git/trees/${encodeURIComponent(info.default_branch)}?recursive=1`); }
    catch(e){
      if (e.code === 'conflict' && info.size === 0) return new Map(); /* 空のリポジトリは 409 */
      throw e;
    }
    if (tree.truncated) throw new SyncError('server', 'ファイルが多すぎて一覧を取得できません');
    return new Map(tree.tree.filter(x => x.type === 'blob').map(x => [x.path, x.sha]));
  }
  get(path, version){ return this.call('GET', `/git/blobs/${version}`, { accept: 'application/vnd.github.raw+json' }); }
  async put(path, bytes, version){
    const body = { message: 'koikoi sync', content: toBase64(bytes) };
    if (version) body.sha = version;
    return (await this.call('PUT', `/contents/${path}`, { body })).content.sha;
  }
  async remove(path, version){
    await this.call('DELETE', `/contents/${path}`, { body: { message: 'koikoi sync', sha: version } });
  }
}

/* ---------- 同期 ----------
   local: ids() / get(id) / replace(note, expectedText) -> bool / add(note) / remove(id, expectedText) -> bool
          hasImage(name) / readImage(name) -> bytes|null / writeImage(name, bytes)   （どれも async 可）
   state: { notes: { id: { v: 版, h: ハッシュ, old: [古い版] } }, purges: [id] }
   規則: 片方だけ変わった → 変わった側を採用。両方変わった → updated が新しい側を採用し、
         負けた側は「競合コピー」として残す。印（purged/）が無い限り、どちらの側の欠落も削除とは見なさない。 */
const newState = () => ({ notes: {}, purges: [] });
const notePath = id => `posts/${id}.md.enc`;
const purgePath = id => `purged/${id}.enc`;
const imagePath = name => `images/${name}.enc`;

async function syncOnce({ local, remote, key, state, saveState = async () => {} }){
  const files = await remote.list();
  if (!files.has(VAULT_PATH)) throw new SyncError('vault', '保存先の koikoi.json がありません');
  const result = { up: 0, down: 0, conflicts: 0, skipped: 0 };
  const known = id => state.notes[id];
  const remember = async (id, v, text) => {
    const b = known(id);
    const old = b && b.v !== v ? [b.v, ...(b.old || [])].slice(0, 10) : (b && b.old) || [];
    state.notes[id] = { v, h: hashText(text), old };
    await saveState(state);
  };
  const forget = async id => { delete state.notes[id]; await saveState(state); };
  const readNote = async id => {
    const n = decodeNote(dec.decode(await open(key, notePath(id), await remote.get(notePath(id), files.get(notePath(id))))));
    if (!n || n.id !== id) throw new SyncError('decrypt', '読めないノートがあります');
    return n;
  };
  const upload = async (id, text, version) => remember(id, await remote.put(notePath(id),
    await seal(key, notePath(id), enc.encode(text)), version || null), text);
  /* 1件の失敗で全体を止めない。通信・認証の失敗は止める */
  const guarded = async fn => {
    try { await fn(); }
    catch(e){
      if (e.code === 'conflict' || e.code === 'decrypt' || e instanceof TypeError){ result.skipped++; return; }
      throw e;
    }
  };

  const purgedIds = new Set();
  for (const p of files.keys()){
    const m = p.match(/^purged\/([0-9A-F-]{36})\.enc$/);
    if (m && UUID_RE.test(m[1])) purgedIds.add(m[1]);
  }

  /* 1. この端末で完全に削除したものを伝える */
  for (const id of [...state.purges]) await guarded(async () => {
    const v = files.get(notePath(id)), b = known(id);
    const drop = async () => { state.purges = state.purges.filter(x => x !== id); await saveState(state); };
    if (await local.get(id)) return drop();
    if (v && b && v !== b.v && !(b.old || []).includes(v)){ await forget(id); return drop(); } /* 他の端末が編集済み → 残す */
    if (!purgedIds.has(id)){
      await remote.put(purgePath(id), await seal(key, purgePath(id), enc.encode(id)), null);
      purgedIds.add(id);
    }
    if (v){ await remote.remove(notePath(id), v); files.delete(notePath(id)); }
    await forget(id); await drop();
  });

  /* 2. 他の端末で完全に削除されたもの */
  for (const id of [...purgedIds]) await guarded(async () => {
    const n = await local.get(id), b = known(id);
    const v = files.get(notePath(id));
    if (v){ await remote.remove(notePath(id), v); files.delete(notePath(id)); }
    if (!n){ if (b) await forget(id); return; }
    const text = encodeNote(n);
    if (b && hashText(text) === b.h){
      if (await local.remove(id, text)){ await forget(id); result.down++; }
      return;
    }
    await remote.remove(purgePath(id), files.get(purgePath(id))); /* この端末で編集されている → 復活させる */
    purgedIds.delete(id);
    await forget(id);
  });

  /* 3. ノート */
  const ids = new Set(await local.ids());
  for (const p of files.keys()){
    const m = p.match(/^posts\/([0-9A-F-]{36})\.md\.enc$/);
    if (m && UUID_RE.test(m[1])) ids.add(m[1]);
  }
  for (const id of ids) await guarded(async () => {
    if (purgedIds.has(id) || state.purges.includes(id)) return;
    const v = files.get(notePath(id)), b = known(id), n = await local.get(id);
    if (!n){
      if (!v) return;
      const r = await readNote(id);
      if (await local.get(id)) return;
      await local.add(r); await remember(id, v, encodeNote(r)); result.down++;
      return;
    }
    const text = encodeNote(n);
    if (!v){
      if (isBlank(n) && !b) return; /* 起動時に自動で作られる空ノートは送らない */
      await upload(id, text, null); result.up++;
      return;
    }
    if (b && b.v !== v && (b.old || []).includes(v)) return; /* 反映前の古い一覧。次回に回す */
    const localChanged = !b || hashText(text) !== b.h;
    const remoteChanged = !b || b.v !== v;
    if (!remoteChanged){
      if (localChanged){ await upload(id, text, v); result.up++; }
      return;
    }
    const r = await readNote(id), rText = encodeNote(r);
    if (rText === text){ await remember(id, v, text); return; }
    if (!localChanged){
      if (await local.replace(r, text)){ await remember(id, v, rText); result.down++; }
      return;
    }
    const localWins = isoSeconds(n.updated) > r.updated;
    const loser = localWins ? r : n, winner = localWins ? n : r;
    const keepCopy = !isBlank(loser) && encodeNote({ ...loser, tags: [], created: 0, updated: 0, deleted: false })
      !== encodeNote({ ...winner, tags: [], created: 0, updated: 0, deleted: false });
    if (localWins) await upload(id, text, v);
    else if (await local.replace(r, text)) await remember(id, v, rText);
    else return;
    if (keepCopy){
      const copy = { ...loser, id: newId(), title: `${(loser.title || '').trim() || '無題のノート'}（競合コピー）` };
      await local.add(copy);
      result.conflicts++;
      const copyText = encodeNote(copy);
      await upload(copy.id, copyText, null);
    }
    if (localWins) result.up++; else result.down++;
  });

  /* 4. 本文から参照されている画像。中身は変わらないので、無い側へ写すだけ */
  const names = new Set();
  for (const id of await local.ids()) for (const x of imageNames((await local.get(id) || {}).body)) names.add(x);
  for (const name of names) await guarded(async () => {
    const path = imagePath(name), v = files.get(path), have = await local.hasImage(name);
    if (have && !v){
      const bytes = await local.readImage(name);
      if (bytes) await remote.put(path, await seal(key, path, bytes), null);
      else result.skipped++;
    } else if (!have && v){
      await local.writeImage(name, await open(key, path, await remote.get(path, v)));
    }
  });
  return result;
}

globalThis.KoikoiSync = { SyncError, GitHubRemote, openVault, syncOnce, newState, encodeNote, decodeNote, normalizeId,
  newId, imageNames, hashText, seal, open, deriveKey, toBase64, fromBase64, isoSeconds, UUID_RE, VAULT_PATH, MIN_PASSPHRASE };
})();
