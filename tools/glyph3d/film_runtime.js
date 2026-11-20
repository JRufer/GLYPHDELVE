// Runs a film scene: deterministic frames for the renderer (window.FILM.frame(i)),
// or a looping real-time preview with a scrubber when opened in a browser.
import * as lib from './glyph3d.js';
export function runFilm(sceneFn) {
  const P = new URLSearchParams(location.search);
  const headless = P.has('render');
  const W = lib.createWorld({ GD: window.GD, controls: false, pixelRatio: headless ? 1 : Math.min(devicePixelRatio, 2),
    width: headless ? +P.get('w') || 1280 : innerWidth, height: headless ? +P.get('h') || 720 : innerHeight });

  const film = sceneFn(W, lib);           // {duration, fps, update(t)}
  const fps = film.fps || 30, n = Math.round(film.duration * fps);
  const at = t => { film.update(t, W); W.render(t, 1 / fps); };
  // frame(i) assumes frames are played in order; seek(i) warms up the few stateful
  // smoothings (paper turns) by running the preceding half second first.
  window.FILM = { fps, frames: n, duration: film.duration, frame: i => { at(i / fps); return true; },
    seek: i => { for (let j = Math.max(0, i - Math.round(fps / 2)); j <= i; j++) at(j / fps); return true; } };
  if (headless) return;
  addEventListener('resize', () => W.resize(innerWidth, innerHeight));
  const bar = document.createElement('input');
  Object.assign(bar, { type: 'range', min: 0, max: n - 1, value: 0 });
  bar.style.cssText = 'position:fixed;left:2%;right:2%;bottom:14px;width:96%;opacity:.5';
  document.body.appendChild(bar);
  let playing = true, t0 = performance.now(), held = false;
  bar.oninput = () => { held = true; playing = false; window.FILM.seek(+bar.value); };
  bar.onchange = () => { held = false; playing = true; t0 = performance.now() - bar.value / fps * 1000; };
  addEventListener('keydown', e => { if (e.key === ' ') { playing = !playing; t0 = performance.now() - bar.value / fps * 1000; } });
  (function loop() {
    let i = +bar.value;
    if (playing) { i = Math.floor((performance.now() - t0) / 1000 * fps) % n; bar.value = i; }
    at(i / fps); requestAnimationFrame(loop);
  })();
}
