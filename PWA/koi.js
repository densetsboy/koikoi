// 背景を泳ぐ、文字でできた錦鯉。位置は時刻だけで決まる（状態なし）。
// Shared/KoikoiPond.swift と同じ計算。片方を変えたらもう片方も合わせる。
(() => {
  const FRAME = 1000 / 15;
  const CELL = 8;           // 文字の升目（px）
  const FONT = '700 11px ui-monospace, SFMono-Regular, Menlo, Consolas, monospace';
  const SEG = 20;           // 頭から尾の付け根までの節の数
  const TAIL = 7;           // 尾びれの節の数

  // 文字の濃さ。胴の芯から縁、ひれの先へ向かって軽くなる
  const HEAVY = '@#8&0%WGQBM$';
  const MEDIUM = 'zxseao*+';
  const LIGHT = "~-;:,.'`";

  // 中心x, 中心y, 半径x, 半径y（画面比）, 初期位相, 1周の秒数（負は逆回り）, 大きさ, 品種
  const FISH = [
    [0.52, 0.50, 0.36, 0.36, 0.6, 118, 1.00, 'sanke'],
    [0.40, 0.56, 0.42, 0.34, 3.4, -134, 0.90, 'ogon'],
    [0.62, 0.44, 0.34, 0.42, 2.3, 126, 0.80, 'kohaku'],
    [0.34, 0.38, 0.36, 0.32, 5.4, -112, 0.94, 'kohaku'],
    [0.72, 0.66, 0.34, 0.32, 1.2, -140, 1.06, 'ogon'],
    [0.50, 0.72, 0.46, 0.30, 4.6, 150, 0.84, 'sanke'],
  ];

  // [緋, 墨, 白地, 金, 金の明部, ひれ]
  const COLORS = {
    light: { red: '#de978f', ink: '#828181', pale: '#d9d4cc', gold: '#e2cc97', shine: '#eedba6', fin: '#c4c2c0' },
    dark: { red: '#a8574f', ink: '#6f6d6b', pale: '#8b857a', gold: '#8f7a45', shine: '#a8925a', fin: '#5c5a58' },
  };

  // 頭(0)から尾の付け根(1)までの半幅。体長比
  const WIDTH = [[0, 0.05], [0.06, 0.09], [0.16, 0.12], [0.32, 0.135], [0.5, 0.12],
    [0.72, 0.078], [0.9, 0.045], [1, 0.036]];
  const halfWidth = u => {
    for (let i = 1; i < WIDTH.length; i++) {
      const [a, x] = WIDTH[i - 1], [b, y] = WIDTH[i];
      if (u <= b) return x + (y - x) * (u - a) / (b - a);
    }
    return WIDTH[WIDTH.length - 1][1];
  };

  function position(f, t, w, h) {
    const p = f[4] + t * 2 * Math.PI / f[5];
    return [
      w * (f[0] + f[2] * Math.cos(p) + 0.04 * Math.sin(2 * p + f[4])),
      h * (f[1] + f[3] * Math.sin(p) + 0.04 * Math.cos(2 * p - f[4])),
    ];
  }

  // 頭から尾へ、泳いできた道筋に沿って背骨を伸ばす。各点は [x, y, 後ろ向きx, 後ろ向きy]
  function spine(f, t, w, h, len) {
    const step = len / SEG;
    let [x, y] = position(f, t, w, h);
    let s = t;
    const pts = [];
    for (let j = 0; j <= SEG + TAIL; j++) {
      const a = position(f, s - 0.05, w, h), b = position(f, s + 0.05, w, h);
      const vx = (b[0] - a[0]) / 0.1, vy = (b[1] - a[1]) / 0.1;
      const v = Math.max(Math.hypot(vx, vy), 1);
      const dx = vx / v, dy = vy / v;
      const u = j / SEG;
      const wave = len * 0.07 * Math.pow(u, 1.6) * Math.sin(t * 2.6 + f[4] * 3 - u * 3.4);
      pts.push([x - dy * wave, y + dx * wave]);
      x -= dx * step; y -= dy * step;
      s -= step / v;
    }
    return pts.map((p, j) => {
      const a = pts[Math.max(0, j - 1)], b = pts[Math.min(pts.length - 1, j + 1)];
      const l = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1;
      return [p[0], p[1], (b[0] - a[0]) / l, (b[1] - a[1]) / l];
    });
  }

  // 体の上の場所（u: 前後, v: 左右。体長比）から濃さ 0〜1 を返す。体の外は 0
  function density(u, v, flap) {
    const side = Math.abs(v);
    if (u <= 1) {
      const edge = side / halfWidth(Math.max(u, 0));
      if (edge < 1) return 1 - 0.45 * edge * edge * edge;
      // 胸びれと腹びれ。後ろへ流れる
      const pectoral = (side - 0.1) / (0.17 + flap);
      if (pectoral > 0 && pectoral < 1 && Math.abs(u - 0.26 - 0.16 * pectoral) < 0.075) return 0.42 - 0.26 * pectoral;
      const pelvic = (side - 0.07) / 0.1;
      if (pelvic > 0 && pelvic < 1 && Math.abs(u - 0.6 - 0.1 * pelvic) < 0.045) return 0.36 - 0.2 * pelvic;
      return 0;
    }
    // 尾びれ。先が二つに割れ、薄く消える
    const k = (u - 1) / (TAIL / SEG);
    if (k > 1 || side > 0.045 + 0.15 * k || side < 0.13 * (k - 0.45)) return 0;
    return 0.56 - 0.46 * k;
  }

  // 模様は体に貼りついて動く
  function color(kind, u, v, d, seed) {
    if (kind === 'ogon') return Math.sin(u * 17 + v * 30 + seed) > 0.45 || d < 0.5 ? 'shine' : 'gold';
    if (d < 0.5) return 'fin';
    const red = Math.sin(u * 11 + seed * 2) + 0.7 * Math.sin(u * 6 - v * 21 + seed);
    const ink = Math.sin(u * 19 + v * 25 + seed * 3) + 0.6 * Math.sin(v * 34 - u * 9 + seed);
    if (kind === 'sanke' && ink > 0.85) return 'ink';
    return red > -0.1 ? 'red' : 'pale';
  }

  // 升目ごとに決まった乱数。鯉が動いても文字がちらつかない
  const noise = (cx, cy) => {
    const n = Math.imul(cx, 73856093) ^ Math.imul(cy, 19349663);
    return ((n ^ (n >>> 13)) >>> 0) % 997;
  };

  // taken: すでに文字を置いた升目。鯉が重なっても文字が二重にならない
  function drawFish(ctx, f, t, w, h, len, palette, taken) {
    const sp = spine(f, t, w, h, len);
    const flap = 0.02 * Math.sin(t * 1.7 + f[4]);
    const reach = len * 0.3, step = len / SEG;
    const xs = sp.map(p => p[0]), ys = sp.map(p => p[1]);
    const x0 = Math.max(0, Math.floor((Math.min(...xs) - reach) / CELL));
    const x1 = Math.min(Math.ceil(w / CELL), Math.ceil((Math.max(...xs) + reach) / CELL));
    const y0 = Math.max(0, Math.floor((Math.min(...ys) - reach) / CELL));
    const y1 = Math.min(Math.ceil(h / CELL), Math.ceil((Math.max(...ys) + reach) / CELL));
    for (let cy = y0; cy < y1; cy++) {
      for (let cx = x0; cx < x1; cx++) {
        const cell = cy * 4096 + cx;
        if (taken.has(cell)) continue;
        const px = (cx + 0.5) * CELL, py = (cy + 0.5) * CELL;
        let best = Infinity, at = 0;
        for (let j = 0; j < sp.length; j++) {
          const dx = px - sp[j][0], dy = py - sp[j][1], q = dx * dx + dy * dy;
          if (q < best) { best = q; at = j; }
        }
        if (best > reach * reach) continue;
        const [sx, sy, bx, by] = sp[at];
        const along = (px - sx) * bx + (py - sy) * by;
        if (at === 0 && along < -step) continue;
        const u = at / SEG + along / len;
        const v = ((py - sy) * bx - (px - sx) * by) / len;
        const d = density(u, v, flap);
        if (d <= 0) continue;
        taken.add(cell);
        const set = d > 0.62 ? HEAVY : d > 0.32 ? MEDIUM : LIGHT;
        ctx.fillStyle = palette[color(f[7], u, v, d, f[4])];
        ctx.fillText(set[noise(cx, cy) % set.length], px, py);
      }
    }
  }

  const canvas = document.createElement('canvas');
  canvas.id = 'pond';
  canvas.setAttribute('aria-hidden', 'true');
  document.body.prepend(canvas);
  const ctx = canvas.getContext('2d');
  if (!ctx) return;

  const reduce = matchMedia('(prefers-reduced-motion: reduce)');
  let w = 0, h = 0, scale = 1, last = 0, raf = 0;

  function draw() {
    const t = performance.now() / 1000;
    const base = Math.min(Math.max(Math.min(w, h) * 0.34, 170), 250);
    const count = Math.min(Math.max(Math.round(w * h / 170000), 3), FISH.length);
    const palette = COLORS[document.documentElement.dataset.theme === 'dark' ? 'dark' : 'light'];
    ctx.setTransform(scale, 0, 0, scale, 0, 0);
    ctx.clearRect(0, 0, w, h);
    ctx.font = FONT;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    const taken = new Set();
    for (const f of FISH.slice(0, count)) drawFish(ctx, f, t, w, h, base * f[6], palette, taken);
  }
  function resize() {
    w = innerWidth; h = innerHeight;
    scale = Math.min(devicePixelRatio || 1, 2);
    canvas.width = Math.ceil(w * scale); canvas.height = Math.ceil(h * scale);
    draw();
  }
  function tick(now) {
    raf = requestAnimationFrame(tick);
    if (now - last < FRAME - 4) return;
    last = now;
    draw();
  }
  // 画面が隠れている間と「視差効果を減らす」設定では動かさない
  function run() {
    cancelAnimationFrame(raf);
    raf = 0;
    if (!document.hidden && !reduce.matches) raf = requestAnimationFrame(tick);
  }

  addEventListener('resize', resize);
  document.addEventListener('visibilitychange', run);
  reduce.addEventListener?.('change', run);
  new MutationObserver(draw).observe(document.documentElement, { attributeFilter: ['data-theme'] });
  resize();
  run();
})();
