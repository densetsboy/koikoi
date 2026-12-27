#!/usr/bin/env node
// tools/icon.svg から、Mac / iPhone / PWA のアイコン PNG をまとめて書き出す。
// 絵を直すときは icon.svg を編集して `node tools/make-icons.js` を実行し、PNG をコミットする。
// 必要なもの: Playwright（npm i -g playwright && npx playwright install chromium）
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const root = path.join(__dirname, '..');
const svg = 'data:image/svg+xml;base64,' + fs.readFileSync(path.join(__dirname, 'icon.svg')).toString('base64');
const MAC = 'Mac/Assets.xcassets/AppIcon.appiconset';

// iOS と PWA は OS 側が角を丸めるので、端まで塗る。macOS は余白と角丸を画像に持たせる
const FLAT = [
  [180, 'PWA/icon-180.png'], [192, 'PWA/icon-192.png'], [512, 'PWA/icon-512.png'],
  [1024, 'iOS/Assets.xcassets/AppIcon.appiconset/icon-1024.png'],
];
const ROUNDED = [16, 32, 64, 128, 256, 512, 1024].map(s => [s, `${MAC}/icon-${s}.png`]);

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  const render = async (size, file, rounded) => {
    const inner = rounded ? size * 824 / 1024 : size;
    const radius = rounded ? size * 186 / 1024 : 0;
    await page.setViewportSize({ width: size, height: size });
    await page.setContent(`<body style="margin:0;background:none"><img src="${svg}" style="display:block;
      width:${inner}px;height:${inner}px;margin:${(size - inner) / 2}px;border-radius:${radius}px">`);
    await page.locator('img').evaluate(img => img.decode());
    await page.screenshot({ path: path.join(root, file), omitBackground: rounded });
    console.log(file);
  };
  for (const [size, file] of FLAT) await render(size, file, false);
  for (const [size, file] of ROUNDED) await render(size, file, true);
  await browser.close();
})();
