// Renders the Buy Me a Coffee post images (1600 x 900) from the App Store screenshots.
// Run from the repository root:  node marketing/buymeacoffee/render.mjs
// Needs Playwright with Chromium, and the Inter / Inter Display fonts installed.
import { createRequire } from 'node:module';
const { chromium } = createRequire(import.meta.url)('playwright');
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
const shots = path.join(here, '../../AppStore/screenshots/6.3');
const out = path.join(here, 'images');

const img = (name) =>
  'data:image/png;base64,' + readFileSync(path.join(shots, name)).toString('base64');

// Colours from DESIGN.md
const C = { band: '#8FCBE8', ink: '#121316', lane: '#1C1D21', red: '#D6262E', redDark: '#FF5A5F', paper: '#E9E7E0', blue: '#7FA2F5' };

const posts = [
  { file: '1-web-bluetooth-on-iphone.png', no: '01', kicker: 'Introducing EZ BLE',
    title: 'Web Bluetooth<br>on iPhone.', sub: 'Smart trainers, heart-rate straps and power meters, in web apps that only worked in Chrome until now.',
    phones: ['7-modes.png'] },
  { file: '2-ride-mode.png', no: '02', kicker: 'Ride mode',
    title: 'suffer.online,<br>full screen.', sub: 'No browser chrome. No stray swipe can end your workout. The screen stays awake.',
    phones: ['1-ride.png'] },
  { file: '3-pair-once.png', no: '03', kicker: 'Pairing',
    title: 'Pair once.<br>Ride forever.', sub: 'One tap in a native device list. After that, saved devices reconnect at launch with no picker.',
    phones: ['2-pair-a-device.png'] },
  { file: '4-picture-in-picture.png', no: '04', kicker: 'Picture-in-picture',
    title: 'Leave the app.<br>Keep the numbers.', sub: 'Power, cadence and heart rate stay live in a floating card, decoded natively while the web app is paused.',
    phones: ['3-picture-in-picture.png'] },
  { file: '5-dev-tools.png', no: '05', kicker: 'Dev mode',
    title: 'See every<br>Bluetooth byte.', sub: 'A live inspector of every call a page makes, plus a scanner with decoded advertisements and a signal graph.',
    phones: ['4-inspector.png', '5-scanner-device.png'] },
  { file: '6-virtual-devices.png', no: '06', kicker: 'Virtual devices',
    title: 'No hardware?<br>No problem.', sub: 'Test Web Bluetooth apps against virtual trainers and heart-rate straps. Your iPhone can even advertise them over the air.',
    phones: ['6-virtual-devices.png'] },
];

const html = (p) => `<!DOCTYPE html><html><head><style>
  * { margin: 0; box-sizing: border-box; }
  body { width: 1600px; height: 900px; background: ${C.ink}; color: ${C.paper};
         font-family: 'Inter', sans-serif; overflow: hidden; position: relative; }
  .band { height: 72px; background: ${C.band}; color: ${C.ink}; display: flex; align-items: center;
          justify-content: space-between; padding: 0 64px; font-family: 'Inter Display'; font-weight: 900;
          font-size: 30px; letter-spacing: 0.02em; }
  .band .no { font-feature-settings: 'tnum'; }
  .copy { position: absolute; left: 96px; top: 190px; width: ${p.phones.length > 1 ? 660 : 820}px; }
  .kicker { font-size: 26px; font-weight: 700; color: ${C.band}; text-transform: uppercase; letter-spacing: 0.12em; }
  h1 { font-family: 'Inter Display'; font-weight: 900; font-size: ${p.phones.length > 1 ? 88 : 104}px; line-height: 1.0;
       letter-spacing: -0.02em; margin-top: 28px; }
  .line { width: 260px; height: 10px; background: ${C.redDark}; margin: 44px 0 40px; }
  p { font-size: ${p.phones.length > 1 ? 30 : 34}px; line-height: 1.38; font-weight: 500; color: #C9C7C0; }
  .phones { position: absolute; right: 90px; top: 128px; display: flex; gap: 36px; }
  .phone { width: 330px; height: 717px; border-radius: 52px; padding: 12px; background: #2A2B30;
           box-shadow: 0 40px 80px rgba(0,0,0,0.55), inset 0 0 0 2px #3A3B41; }
  .phone img { width: 100%; height: 100%; object-fit: cover; object-position: top; border-radius: 42px; display: block; }
  .foot { position: absolute; left: 96px; bottom: 56px; font-size: 22px; color: #8A8984; font-weight: 500; }
</style></head><body>
  <div class="band"><span>EZ BLE</span><span class="no">${p.no}</span></div>
  <div class="copy">
    <div class="kicker">${p.kicker}</div>
    <h1>${p.title}</h1>
    <div class="line"></div>
    <p>${p.sub}</p>
  </div>
  <div class="phones">${p.phones.map((f) => `<div class="phone"><img src="${img(f)}"></div>`).join('')}</div>
  <div class="foot">Free and open source · github.com/feherstefan/ezble</div>
</body></html>`;

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1600, height: 900 }, deviceScaleFactor: 1 });
for (const p of posts) {
  await page.setContent(html(p), { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: path.join(out, p.file) });
  console.log('wrote', p.file);
}
await browser.close();
