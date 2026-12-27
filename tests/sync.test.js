// node --test tests/
const test = require('node:test');
const assert = require('node:assert');
require('../PWA/sync.js');
const S = globalThis.KoikoiSync;
const bytes = s => new TextEncoder().encode(s);

/* 版つきの保存先。GitHub と同じく、版が合わない書き込みを拒否する */
class FakeRemote {
  constructor(){ this.files = new Map(); this.blobs = new Map(); this.n = 0; this.puts = 0; this.stale = null; this.before = null; }
  async list(){ return new Map(this.stale || [...this.files]); }
  async get(p, v){ return this.blobs.get(v); }
  async put(p, b, v){
    if (this.before) await this.before(p);
    if ((this.files.get(p) || null) !== (v || null)) throw new S.SyncError('conflict', 'x');
    const nv = 'v' + (++this.n); this.files.set(p, nv); this.blobs.set(nv, b); this.puts++; return nv;
  }
  async remove(p, v){ if (this.files.get(p) !== v) throw new S.SyncError('conflict', 'x'); this.files.delete(p); }
}
class Device {
  constructor(remote, key){ this.remote = remote; this.key = key; this.notes = new Map(); this.images = new Map(); this.state = S.newState(); }
  ids(){ return [...this.notes.keys()]; }
  get(id){ return this.notes.get(id) || null; }
  replace(n, t){ if (S.encodeNote(this.notes.get(n.id)) !== t) return false; this.notes.set(n.id, n); return true; }
  add(n){ this.notes.set(n.id, n); }
  remove(id, t){ if (S.encodeNote(this.notes.get(id)) !== t) return false; this.notes.delete(id); return true; }
  hasImage(n){ return this.images.has(n); }
  readImage(n){ return this.images.get(n); }
  writeImage(n, b){ this.images.set(n, b); }
  sync(){ return S.syncOnce({ local: this, remote: this.remote, key: this.key, state: this.state }); }
  write(body, min = 0, id = S.newId()){
    const t = new Date(Date.UTC(2026, 0, 1, 0, min)).toISOString();
    const old = this.notes.get(id);
    this.notes.set(id, { id, title: 't', tags: [], created: t, deleted: false, ...old, body, updated: t }); return id;
  }
  purge(id){ this.notes.delete(id); this.state.purges.push(id); }
  bodies(){ return [...this.notes.values()].map(n => n.body).sort(); }
}
let vault;
async function setup(){
  const remote = new FakeRemote();
  vault = await S.openVault(remote, 'ひみつの合言葉です123');
  return { remote, a: new Device(remote, vault.key), b: new Device(remote, vault.key) };
}

test('作成と編集が往復し、変化がなければ書き込まない', async () => {
  const { remote, a, b } = await setup();
  const id = a.write('一\n\n---\n二: 三\n', 1);
  await a.sync(); await b.sync();
  assert.equal(b.get(id).body, '一\n\n---\n二: 三\n');
  b.write('編集', 2, id); await b.sync(); await a.sync();
  assert.equal(a.get(id).body, '編集');
  const n = remote.puts; await a.sync(); await b.sync(); assert.equal(remote.puts, n);
});
test('保存先に平文が出ない', async () => {
  const { remote, a } = await setup();
  a.write('SECRET-BODY', 1); await a.sync();
  for (const b of remote.blobs.values()) assert.ok(!Buffer.from(b).toString('latin1').includes('SECRET'));
});
test('両方で編集したら新しい方を採り、もう一方もコピーで残す', async () => {
  for (const [ma, mb] of [[5, 3], [3, 5], [4, 4]]){
    const { a, b } = await setup();
    const id = a.write('元', 1); await a.sync(); await b.sync();
    a.write('A', ma, id); b.write('B', mb, id);
    await a.sync(); await b.sync(); await a.sync();
    assert.deepEqual(a.bodies(), ['A', 'B']); assert.deepEqual(b.bodies(), ['A', 'B']);
    assert.equal(a.get(id).body, b.get(id).body);
    assert.equal(a.get(id).body, ma >= mb ? 'A' : 'B');
  }
});
test('ゴミ箱への移動が伝わる', async () => {
  const { a, b } = await setup();
  const id = a.write('x', 1); await a.sync(); await b.sync();
  a.notes.set(id, { ...a.get(id), deleted: true, updated: '2026-02-01T00:00:00Z' });
  await a.sync(); await b.sync(); assert.equal(b.get(id).deleted, true);
});
test('完全な削除が伝わり、復活しない', async () => {
  const { remote, a, b } = await setup();
  const id = a.write('x', 1); await a.sync(); await b.sync();
  a.purge(id); await a.sync(); await b.sync(); await a.sync(); await b.sync();
  assert.equal(a.get(id), null); assert.equal(b.get(id), null);
  assert.ok(![...remote.files.keys()].some(p => p.startsWith('posts/')));
});
test('削除と編集が重なったら編集を残す（どちらの順でも）', async () => {
  for (const first of ['purge', 'edit']){
    const { a, b } = await setup();
    const id = a.write('x', 1); await a.sync(); await b.sync();
    a.purge(id); b.write('大事', 2, id);
    if (first === 'purge'){ await a.sync(); await b.sync(); } else { await b.sync(); await a.sync(); }
    await a.sync(); await b.sync(); await a.sync();
    assert.equal(a.get(id).body, '大事'); assert.equal(b.get(id).body, '大事');
  }
});
test('端末のデータが消えても、保存先が消えても、もう一方を消さない', async () => {
  const { remote, a, b } = await setup();
  const id = a.write('x', 1); await a.sync(); await b.sync();
  a.notes.clear(); await a.sync(); assert.equal(a.get(id).body, 'x');
  for (const p of [...remote.files.keys()]) if (p.startsWith('posts/')) remote.files.delete(p);
  await b.sync(); assert.equal(b.get(id).body, 'x');
  await a.sync(); assert.equal(a.get(id).body, 'x');
});
test('古い一覧が返っても巻き戻さない', async () => {
  const { remote, a } = await setup();
  const id = a.write('1', 1); await a.sync();
  const stale = [...remote.files];
  a.write('2', 2, id); await a.sync();
  remote.stale = stale; await a.sync(); assert.equal(a.get(id).body, '2');
  remote.stale = null; a.write('3', 3, id); await a.sync(); assert.equal(a.get(id).body, '3');
});
test('送信中に編集しても入力を失わない', async () => {
  const { remote, a, b } = await setup();
  const id = a.write('1', 1);
  remote.before = async () => { remote.before = null; a.write('12', 2, id); };
  await a.sync(); assert.equal(a.get(id).body, '12');
  await a.sync(); await b.sync(); assert.equal(b.get(id).body, '12');
});
test('空の自動作成ノートは送らない', async () => {
  const { remote, a } = await setup();
  const id = a.write('', 1); a.get(id).title = ''; const n = remote.puts;
  await a.sync(); assert.equal(remote.puts, n);
});
test('画像が両形式とも届く。危険な名前は無視する', async () => {
  const { a, b } = await setup();
  a.images.set('A-1.png', bytes('png')); a.images.set('img_x', bytes('jpg'));
  a.write('![i](images/A-1.png)\n![i](img_x)\n![e](https://e.com/a.png)\n![p](images/../../x)', 1);
  await a.sync(); await b.sync();
  assert.deepEqual([...b.images.keys()].sort(), ['A-1.png', 'img_x']);
  assert.deepEqual(S.imageNames('![p](images/../x) ![p](images/.hid) ![q](images/a/b)'), []);
});
test('合言葉の誤りと、ファイルの入れ替えを検出する', async () => {
  const { remote, a, b } = await setup();
  await assert.rejects(S.openVault(remote, 'ちがう合言葉です123'), e => e.code === 'passphrase');
  await assert.rejects(S.openVault(remote, 'みじかい'), e => e.code === 'passphrase');
  const x = a.write('X', 1), y = a.write('Y', 1); await a.sync();
  remote.files.set(`posts/${x}.md.enc`, remote.files.get(`posts/${y}.md.enc`));
  const r = await b.sync(); assert.equal(r.skipped, 1); assert.deepEqual(b.bodies(), ['Y']);
});
test('2台同時の初期設定でも同じ鍵になる', async () => {
  const remote = new FakeRemote();
  const [p, q] = await Promise.all([S.openVault(remote, '同時に設定する合言葉'), S.openVault(remote, '同時に設定する合言葉')]);
  assert.equal(p.vault, q.vault);
});
test('旧IDは常に同じUUIDになる', () => {
  const u = S.normalizeId('nabc123'); assert.match(u, S.UUID_RE);
  assert.equal(u, S.normalizeId('nabc123')); assert.notEqual(u, S.normalizeId('nabc124'));
  assert.equal(S.normalizeId(u.toLowerCase()), u);
});
test('GitHub: 公開リポジトリでは送らない / 空リポジトリ / エラーの区別', async () => {
  const mk = routes => new S.GitHubRemote({ repo: 'o/r', token: 't', fetch: async u => {
    const [status, body, headers] = routes[u.replace('https://api.github.com/repos/o/r', '').split('?')[0]];
    return new Response(JSON.stringify(body), { status, headers }); } });
  await assert.rejects(mk({ '': [200, { private: false }] }).list(), e => e.code === 'public');
  assert.equal((await mk({ '': [200, { private: true, size: 0, default_branch: 'main' }], '/git/trees/main': [409, {}] }).list()).size, 0);
  await assert.rejects(mk({ '': [401, {}] }).list(), e => e.code === 'auth');
  await assert.rejects(mk({ '': [403, {}, { 'x-ratelimit-remaining': '0' }] }).list(), e => e.code === 'limit');
  assert.throws(() => new S.GitHubRemote({ repo: 'o/r/../x', token: 't' }));
});
test('Swift と共有する見本データ', async () => {
  const v = require('./vectors.json');
  const key = await S.deriveKey(v.passphrase, S.fromBase64(v.salt), v.iterations);
  const text = new TextDecoder().decode(await S.open(key, v.path, S.fromBase64(v.sealed)));
  assert.equal(text, v.text); assert.equal(S.encodeNote(S.decodeNote(text)), text);
  assert.equal(S.encodeNote(v.note), text);
});
