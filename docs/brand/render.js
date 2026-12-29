// node docs/brand/render.js: draws the app icon's layers and the README's pictures from the SVGs here (needs Playwright).
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const here = __dirname, root = path.join(here, '..', '..');
const svg = f => fs.readFileSync(path.join(here, f), 'utf8');
const layer = (f, extra) => `<div style="position:absolute;inset:0;${extra || ''}">${svg(f).replace('<svg ', '<svg style="width:100%;height:100%;display:block" ')
  // ids are per document in HTML: keep the two layers' apart
  .replace(/id="(\w+)"/g, `id="$1-${f.slice(5, 9)}"`).replace(/url\(#(\w+)\)/g, `url(#$1-${f.slice(5, 9)})`)}</div>`;
const icon = (size, radius) => `<div style="position:relative;width:${size}px;height:${size}px;border-radius:${radius}px;overflow:hidden;
  background:linear-gradient(180deg,#4A2BD6 0%,#1B0F52 100%)">
  <div style="position:absolute;inset:0;background:radial-gradient(75% 55% at 50% 8%,rgba(190,165,255,.55),transparent)"></div>
  ${layer('icon-back.svg', 'filter:drop-shadow(0 2% 3% rgba(10,4,40,.5))')}${layer('icon-front.svg', `filter:drop-shadow(0 ${size * .02}px ${size * .03}px rgba(10,4,40,.55))`)}
  <div style="position:absolute;inset:0;border-radius:${radius}px;box-shadow:inset 0 0 0 ${Math.max(1, size / 256)}px rgba(255,255,255,.18)"></div></div>`;
(async () => {
  const b = await chromium.launch();
  async function shot(html, w, h, out) {
    const p = await b.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
    await p.setContent(`<body style="margin:0;background:transparent">${html}</body>`);
    await p.screenshot({ path: path.join(root, out), omitBackground: true });
    await p.close();
  }
  await shot(svg('icon-front.svg'), 1024, 1024, 'ios/iOSMac/AppIcon.icon/Assets/l0.png');
  await shot(svg('icon-back.svg'), 1024, 1024, 'ios/iOSMac/AppIcon.icon/Assets/l1.png');
  await shot(icon(512, 116), 512, 512, 'docs/icon.png');
  await shot(`<div style="width:1280px;height:400px;border-radius:36px;overflow:hidden;position:relative;font-family:Inter,system-ui,sans-serif;
      background:linear-gradient(120deg,#120A38 0%,#2A1780 60%,#4A2BD6 100%);display:flex;align-items:center;gap:52px;padding-left:92px;box-sizing:border-box">
      ${icon(216, 49)}<div><div style="color:#fff;font-size:104px;font-weight:800;letter-spacing:-4px;line-height:1">iOSMac</div>
      <div style="color:#CFC4FF;font-size:32px;margin-top:16px">macOS on your iPhone and iPad.</div></div></div>`, 1280, 400, 'docs/banner.png');
  await b.close();
})();
