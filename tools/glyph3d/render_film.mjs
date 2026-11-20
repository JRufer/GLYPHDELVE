// node render_film.mjs <film.html> <out.mp4|out.png> [--w 1280 --h 720 --still SECONDS --from S --to S --gpu 1]
// Renders every frame headless (Chrome + SwiftShader) and encodes with ffmpeg.
import puppeteer from 'puppeteer-core';
import fs from 'fs'; import path from 'path'; import { execFileSync } from 'child_process';
const [html, out, ...rest] = process.argv.slice(2);
const opt = {}; for (let i = 0; i < rest.length; i += 2) opt[rest[i].replace(/^--/, '')] = rest[i + 1];
const w = +opt.w || 1280, h = +opt.h || 720;
const exe = ['/usr/bin/google-chrome', '/usr/bin/chromium', '/usr/bin/chromium-browser'].find(p => fs.existsSync(p));
const browser = await puppeteer.launch({ executablePath: exe, headless: 'new',
  args: opt.gpu ? ['--no-sandbox', '--enable-webgl', '--ignore-gpu-blocklist'] : ['--no-sandbox', '--enable-unsafe-swiftshader', '--use-angle=swiftshader', '--enable-webgl', '--ignore-gpu-blocklist'] });
const page = await browser.newPage();
await page.setViewport({ width: w, height: h });
page.on('pageerror', e => console.error('page error:', e.message));
await page.goto('file://' + path.resolve(html) + `?render&w=${w}&h=${h}`);
await page.waitForFunction('window.FILM', { timeout: 60000 });
await new Promise(r => setTimeout(r, 1500));          // let the atlas texture upload
const { fps, frames } = await page.evaluate(() => ({ fps: FILM.fps, frames: FILM.frames }));
const grab = async (i, file, seek) => {
  await page.evaluate((i, seek) => seek ? FILM.seek(i) : FILM.frame(i), i, seek);
  const data = await page.evaluate(() => document.querySelector('canvas').toDataURL('image/png'));
  fs.writeFileSync(file, Buffer.from(data.split(',')[1], 'base64'));
};
if (opt.still !== undefined) { await grab(Math.round(+opt.still * fps), out, true); console.log('wrote', out); await browser.close(); process.exit(0); }
const dir = fs.mkdtempSync('/tmp/film-');
const a = Math.round((+opt.from || 0) * fps), b = opt.to ? Math.round(+opt.to * fps) : frames;
const t0 = Date.now();
if (a > 0) await page.evaluate(i => FILM.seek(i), a - 1);
for (let i = a; i < b; i++) {
  await grab(i, path.join(dir, String(i - a).padStart(5, '0') + '.png'));
  if ((i - a) % 30 === 0) console.log(`frame ${i - a}/${b - a}  ${((Date.now() - t0) / 1000).toFixed(0)}s`);
}
await browser.close();
execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-framerate', String(fps), '-i', path.join(dir, '%05d.png'),
  '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', out]);
fs.rmSync(dir, { recursive: true });
console.log('wrote', out, `${b - a} frames @ ${fps} fps`);
