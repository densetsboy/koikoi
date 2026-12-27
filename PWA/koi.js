// 背景を泳ぐ鯉の影。位置は時刻だけで決まる（状態なし）。
// Shared/KoikoiPond.swift と同じ計算。片方を変えたらもう片方も合わせる。
(() => {
  const SCALE = 0.5;        // 低解像度で描いて拡大し、輪郭を水面越しのようにぼかす
  const FRAME = 1000 / 24;
  const SEG = 22;

  // 中心x, 中心y, 半径x, 半径y（画面比）, 初期位相, 1周の秒数（負は逆回り）, 大きさ
  const FISH = [
    [0.52, 0.46, 0.36, 0.34, 0.6, 118, 1.00],
    [0.40, 0.60, 0.40, 0.30, 3.9, -134, 0.86],
    [0.66, 0.40, 0.30, 0.42, 2.3, 126, 0.74],
    [0.30, 0.34, 0.34, 0.30, 5.2, -112, 0.92],
    [0.74, 0.70, 0.32, 0.32, 1.2, -140, 1.08],
    [0.50, 0.80, 0.46, 0.26, 4.6, 150, 0.70],
    [0.84, 0.28, 0.28, 0.34, 0.1, 122, 0.82],
  ];

  // 頭(0)から尾の付け根(1)までの半幅。体長比
  const WIDTH = [[0, 0.028], [0.05, 0.062], [0.14, 0.09], [0.3, 0.104], [0.5, 0.09],
    [0.72, 0.056], [0.9, 0.028], [1, 0.022]];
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

  // 頭から尾へ、泳いできた道筋に沿って背骨を伸ばす
  function spine(f, t, w, h, len) {
    const step = len / SEG;
    const vel = s => {
      const a = position(f, s - 0.05, w, h), b = position(f, s + 0.05, w, h);
      return [(b[0] - a[0]) / 0.1, (b[1] - a[1]) / 0.1];
    };
    let [x, y] = position(f, t, w, h);
    const pts = [];
    let s = t;
    for (let j = 0; j <= SEG + 6; j++) {
      const [vx, vy] = vel(s), v = Math.max(Math.hypot(vx, vy), 1);
      const dx = vx / v, dy = vy / v;
      const u = j / SEG;
      const wave = len * 0.075 * Math.pow(u, 1.6) * Math.sin(t * 2.6 + f[4] * 3 - u * 3.4);
      pts.push([x - dy * wave, y + dx * wave]);
      x -= dx * step; y -= dy * step;
      s -= step / v;
    }
    return pts;
  }

  function smooth(ctx, pts) {
    const n = pts.length;
    const mid = (a, b) => [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
    const m0 = mid(pts[n - 1], pts[0]);
    ctx.moveTo(m0[0], m0[1]);
    for (let i = 0; i < n; i++) {
      const m = mid(pts[i], pts[(i + 1) % n]);
      ctx.quadraticCurveTo(pts[i][0], pts[i][1], m[0], m[1]);
    }
    ctx.closePath();
  }

  function drawFish(ctx, f, t, w, h, len) {
    const sp = spine(f, t, w, h, len);
    // 背骨のj番目から、横にside・後ろにback（体長比）ずらした点
    const at = (j, side, back = 0) => {
      const a = sp[Math.max(0, j - 1)], b = sp[Math.min(sp.length - 1, j + 1)];
      const l = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1;
      const bx = (b[0] - a[0]) / l, by = (b[1] - a[1]) / l;
      return [sp[j][0] + (bx * back - by * side) * len, sp[j][1] + (by * back + bx * side) * len];
    };
    const shape = pts => { ctx.beginPath(); smooth(ctx, pts); ctx.fill(); };

    const left = [], right = [];
    for (let j = 0; j <= SEG; j++) {
      const hw = halfWidth(j / SEG);
      left.push(at(j, hw)); right.push(at(j, -hw));
    }
    shape(left.concat(right.reverse()));

    const flap = 0.02 * Math.sin(t * 1.7 + f[4]);
    for (const s of [1, -1]) {
      shape([at(5, 0.05 * s), at(5, 0.17 * s, 0.01), at(5, (0.25 + flap) * s, 0.08),
        at(5, (0.23 + flap) * s, 0.15), at(5, 0.15 * s, 0.12), at(7, 0.06 * s)]);
      shape([at(12, 0.04 * s), at(12, 0.12 * s, 0.03), at(12, 0.15 * s, 0.1),
        at(12, 0.1 * s, 0.1), at(14, 0.03 * s)]);
      shape([at(SEG - 2, -0.02 * s), at(SEG - 1, 0.03 * s), at(SEG + 2, 0.09 * s), at(SEG + 5, 0.15 * s),
        at(SEG + 6, 0.13 * s, 0.03), at(SEG + 5, 0.06 * s), at(SEG + 3, 0)]);
    }
  }

  const canvas = document.createElement('canvas');
  canvas.id = 'pond';
  canvas.setAttribute('aria-hidden', 'true');
  document.body.prepend(canvas);
  const ctx = canvas.getContext('2d');
  if (!ctx) return;

  const reduce = matchMedia('(prefers-reduced-motion: reduce)');
  let w = 0, h = 0, last = 0, raf = 0;

  function draw() {
    const t = performance.now() / 1000;
    const base = Math.min(Math.max(Math.min(w, h) * 0.24, 105), 190);
    const count = Math.min(Math.max(Math.round(w * h / 150000), 3), FISH.length);
    ctx.setTransform(SCALE, 0, 0, SCALE, 0, 0);
    ctx.clearRect(0, 0, w, h);
    ctx.fillStyle = getComputedStyle(canvas).color;
    for (const f of FISH.slice(0, count)) drawFish(ctx, f, t, w, h, base * f[6]);
  }
  function resize() {
    w = innerWidth; h = innerHeight;
    canvas.width = Math.ceil(w * SCALE); canvas.height = Math.ceil(h * SCALE);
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
