// glyph3d.js: GLYPHDELVE's stacked-glyph art in a real 3D scene (three.js).
// Terrain stays in the game's language (flat glyph layers at height z, extruded so
// walls read solid). Actors (heroes, monsters, items, NPCs) rotate up off the floor
// into upright papercraft figures by `stand` (0 = game top-down, 1 = upright).
// Glyphs are drawn from a signed-distance-field atlas: crisp, smooth vector edges.
import * as THREE from 'three';
import { OrbitControls } from 'three/examples/jsm/controls/OrbitControls.js';
import { EffectComposer } from 'three/examples/jsm/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/examples/jsm/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/examples/jsm/postprocessing/UnrealBloomPass.js';
import { OutputPass } from 'three/examples/jsm/postprocessing/OutputPass.js';
export { THREE };

export const WALK = new Set('floor grass dooropen door stairs bush web trap mushroom rubble water lava path beach'.split(' '));
const SOLID = new Set(['wall', 'torch', 'tree', 'dune', 'palm', 'pyramid', 'obelisk', 'statue']);
const EXTRUDE = new Set(['pillar', 'door', 'rock', 'bush', 'coffin', 'chest', 'gchest', 'shrine', 'tablet', 'dooropen', 'obelisk', 'statue']);
const NL = 24;

// ---------------------------------------------------------------- easing / tracks
export const ease = t => t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;
// track([{t, v}, ...]) -> f(time): eased interpolation of numbers or arrays between keys
export function track(keys, easing = ease) {
  return time => {
    if (time <= keys[0].t) return keys[0].v;
    for (let i = 1; i < keys.length; i++) {
      const a = keys[i - 1], b = keys[i];
      if (time <= b.t) {
        const u = (b.ease || easing)((time - a.t) / Math.max(1e-6, b.t - a.t));
        return Array.isArray(a.v) ? a.v.map((x, j) => x + (b.v[j] - x) * u) : a.v + (b.v - a.v) * u;
      }
    }
    return keys[keys.length - 1].v;
  };
}

const vert = `
uniform float uStand; uniform vec3 uRight; uniform vec2 uGrid; uniform float uTime;
attribute vec3 aPos; attribute vec3 aFlat; attribute vec3 aStand; attribute vec4 aGlyph;
attribute vec4 aSRF; attribute vec3 aCol; attribute vec4 aMode;
varying vec2 vUv; varying vec3 vCol; varying float vGlow; varying vec3 vW; varying float vMode; varying float vShade; varying float vStand;
void main(){
  vec2 uvImg = vec2(position.x + 0.5, 0.5 - position.y);
  vUv = (aGlyph.xy + uvImg) / uGrid;
  vec2 p = (uvImg - aGlyph.zw) * aSRF.x * 1.25;
  if (aSRF.z > 0.5) p.x = -p.x;
  float c = cos(aSRF.y), s = sin(aSRF.y);
  p = vec2(c * p.x - s * p.y, s * p.x + c * p.y);
  float face = aMode.z;
  p.x *= face;
  float st = aMode.w >= 0.0 ? aMode.w : uStand;         // per-actor stand override, else global
  float t = aMode.x > 0.5 ? smoothstep(0.0, 1.0, st) : 0.0;
  vStand = st;
  vec3 R = normalize(mix(vec3(1.0, 0.0, 0.0), uRight, t));
  vec3 U = vec3(0.0, 1.0, 0.0);
  vec3 D = cross(R, U);
  float th = t * 1.5707963;
  vec3 corner = p.x * R + p.y * (cos(th) * D - sin(th) * U);
  vec3 offF = aFlat.x * face * R + aFlat.y * U + aFlat.z * D;
  vec3 offS = aStand.x * face * R + aStand.y * U + aStand.z * D;
  float sway = aMode.y > 1.5 ? sin(uTime * 1.3 + aPos.x * 0.7 + aPos.z * 0.4) * 0.03 * aFlat.y : 0.0;
  vec3 w = aPos + mix(offF, offS, t) + corner + vec3(sway, 0.0, sway * 0.5);
  vW = w; vCol = aCol; vGlow = aSRF.w; vMode = aMode.x; vShade = aMode.y > 1.5 ? aMode.y - 2.0 : aMode.y;
  gl_Position = projectionMatrix * viewMatrix * vec4(w, 1.0);
}`;
const frag = `
uniform sampler2D uTex; uniform vec3 uHero; uniform float uDay; uniform vec3 uCam; uniform float uCut;
uniform float uSight; uniform float uLantern; uniform vec3 uAmbient;
uniform vec4 uL[${NL}]; uniform vec3 uLC[${NL}];
varying vec2 vUv; varying vec3 vCol; varying float vGlow; varying vec3 vW; varying float vMode; varying float vShade; varying float vStand;
void main(){
  float sd = texture2D(uTex, vUv).r;
  bool backing = vMode > 1.5 && vMode < 2.5, shadow = vMode > 2.5;
  float th = backing ? 0.5 - 0.12 * vStand : (shadow ? 0.3 : 0.5);
  float fw = max(fwidth(sd) * 0.7, 1e-4);
  float alpha = smoothstep(th - fw, th + fw, sd);
  if (shadow) alpha *= 0.55 * smoothstep(0.4, 0.9, vStand);
  if (backing) alpha *= smoothstep(0.45, 0.8, vStand);
  if (alpha < 0.02) discard;
  if (vMode < 0.5 && vW.y > 0.32 && uCut > 0.3) {          // dollhouse cutaway toward the camera
    vec2 h = uHero.xz, w = vW.xz; vec2 hc = uCam.xz - h; float L = length(hc); vec2 dir = hc / max(L, 1e-3);
    float along = dot(w - h, dir); float side = length((w - h) - dir * along);
    if (along > 0.55 && side < 1.3 + along * 0.22) discard;
  }
  float d = length(vW.xz - uHero.xz);
  vec3 light = uAmbient + vec3(1.25, 0.98, 0.72) * uLantern * pow(clamp(1.0 - d / 8.5, 0.0, 1.0), 1.4);
  for (int i = 0; i < ${NL}; i++) {
    float dl = length(vW - uL[i].xyz);
    light += uLC[i] * pow(clamp(1.0 - dl / uL[i].w, 0.0, 1.0), 2.0);
  }
  float seen = 1.0 - smoothstep(uSight, uSight + 3.5, d);
  vec3 night = vCol * light * vShade * seen + vCol * vGlow * 0.55 * seen;
  float far = smoothstep(uSight - 1.5, uSight + 5.5, d);
  vec3 day = mix(vCol * vShade * 1.05 + vCol * vGlow * 0.8, vec3(0.2) + vCol * 0.12, far * 0.85);
  vec3 col = mix(night, day, uDay);
  if (backing) col = mix(col, vec3(0.86, 0.8, 0.68) * (0.2 + 0.6 * seen) * clamp(light.r, 0.3, 1.0), 0.85);
  if (shadow) col = vec3(0.0);
  gl_FragColor = vec4(col, alpha);
}`;

class Batch {
  constructor(world, max) {
    this.w = world; this.max = max; this.n = 0;
    const g = new THREE.InstancedBufferGeometry(), pl = new THREE.PlaneGeometry(1, 1);
    g.index = pl.index; g.attributes.position = pl.attributes.position;
    this.a = {};
    for (const [k, sz] of [['aPos', 3], ['aFlat', 3], ['aStand', 3], ['aGlyph', 4], ['aSRF', 4], ['aCol', 3], ['aMode', 4]]) {
      const at = new THREE.InstancedBufferAttribute(new Float32Array(max * sz), sz);
      at.setUsage(THREE.DynamicDrawUsage); g.setAttribute(k, at); this.a[k] = at;
    }
    this.mesh = new THREE.Mesh(g, world.material); this.mesh.frustumCulled = false; this.g = g;
    world.scene.add(this.mesh);
  }
  // pos: tile anchor; flat: [dx, z, dy] offset lying down; stand: [x, up, towardCam] offset upright
  push(pos, flat, stand, g, s, r, flip, glow, col, mode, shade, face = 1, standOverride = -1) {
    if (this.n >= this.max) return;
    const i = this.n++, a = this.a, A = this.w.A, ce = A.cent[g];
    a.aPos.setXYZ(i, ...pos); a.aFlat.setXYZ(i, ...flat); a.aStand.setXYZ(i, ...stand);
    a.aGlyph.setXYZW(i, g % A.cols, Math.floor(g / A.cols), ce[0], ce[1]);
    a.aSRF.setXYZW(i, s, r * Math.PI / 180, flip, glow);
    a.aCol.setXYZ(i, col.r, col.g, col.b);
    a.aMode.setXYZW(i, mode, shade, face, standOverride);
  }
  done() { for (const k in this.a) this.a[k].needsUpdate = true; this.g.instanceCount = this.n; }
  reset() { this.n = 0; }
}

const colCache = {};
export const C = h => colCache[h] || (colCache[h] = new THREE.Color(h).convertSRGBToLinear());
export function hash(x, y) { let h = (x * 374761393 + y * 668265263) | 0; h = (h ^ (h >>> 13)) * 1274126177 | 0; return (h ^ (h >>> 16)) >>> 0; }

// ---------------------------------------------------------------- actors
// Upright mapping: the top-down design is already a front view (screen-down = lower on
// the body); height z adds lift; later layers sit nearer the camera like glued paper.
const ZK = 0.95;
function standLayout(lay, float) {
  let low = Infinity, minZ = Infinity;
  for (const L of lay) { low = Math.min(low, L[1] * ZK - L[4] - 0.42 * L[5]); minZ = Math.min(minZ, L[1]); }
  const lift = minZ > 0.3 || float ? 0.45 - (minZ * ZK - 0.2) : -low;
  // every piece shares one body plane (a hair apart, in order) and is extruded backward from it
  return lay.map((L, i) => [L[3], L[1] * ZK - L[4] + lift, 0.07 + i * 0.016]);
}
export class Actor {
  // lay: design layers [glyph, z, colour, dx, dy, s, r, glow, flip]
  // opts: float (hovers), scale, stand (fixed per-actor stand, else global)
  constructor(world, lay, x, y, opts = {}) {
    Object.assign(this, { world, lay, x, y, px: x, py: y, face: 1, faceT: 1, hop: 0, opts, scale: opts.scale || 1, visible: true, lift: 0, tilt: 0 });
    this.stand = standLayout(lay, opts.float); this.phase = opts.phase ?? (x * 1.7 + y * 2.3);
  }
  setLayers(lay) { this.lay = lay; this.stand = standLayout(lay, this.opts.float); }
  // face toward a world x as seen from the camera (+1 right, -1 left)
  lookAtX(wx, wy) { const R = this.world.uniforms.uRight.value, sd = (wx - this.px) * R.x + (wy - this.py) * R.z; if (Math.abs(sd) > 0.2) this.faceT = Math.sign(sd); }
  push(b, time, dt) {
    if (!this.visible) return;
    this.face += (this.faceT - this.face) * Math.min(1, dt * 14);
    const f = Math.abs(this.face) < 0.08 ? Math.sign(this.face || 1) * 0.08 : this.face;
    const bob = this.opts.float ? Math.sin(time * 3 + this.phase) * 0.08 : 0;
    const breathe = 1 + Math.sin(time * 2 + this.phase) * 0.012;
    const lift = Math.abs(Math.sin(this.hop * Math.PI)) * 0.22 + bob + this.lift;
    const pos = [this.px, 0, this.py], k = this.scale, so = this.opts.stand ?? -1;
    b.push([this.px, 0.012, this.py], [0, 0, 0], [0, 0.012, 0], this.world.G('●'), 0.8 * k, 0, 0, 0, C('#000000'), 3, 1, 1, so);
    const th = 0.15 * this.scale, steps = 11;
    this.lay.forEach((L, i) => {
      const [g, z, col, dx, dy, s, r, glow, flip] = L, st = this.stand[i], c = C(col);
      const up = st[1] * k * breathe + lift, rr = r + this.tilt;
      b.push(pos, [dx * k, z * k + 0.02, dy * k], [st[0] * k, up, st[2] - 0.004], g, s * k, rr, flip, 0, c, 2, 1, f, so);
      // depth: extrude each piece backward in thin slices, like the walls, darker toward the back
      for (let j = steps; j >= 1; j--)
        b.push(pos, [dx * k, z * k + 0.02 - j * 0.006, dy * k], [st[0] * k, up, st[2] - th * j / steps],
          g, s * k, rr, flip, 0, c, 1, 0.38 + 0.42 * (1 - j / (steps + 1)), f, so);
      b.push(pos, [dx * k, z * k + 0.02, dy * k], [st[0] * k, up, st[2]], g, s * k, rr, flip, glow, c, 1, 1, f, so);
    });
  }
}

// ---------------------------------------------------------------- world
export function createWorld({ GD, container = document.body, width = innerWidth, height = innerHeight, pixelRatio = Math.min(devicePixelRatio, 2), controls: wantControls = true } = {}) {
  const A = GD.atlas;
  const renderer = new THREE.WebGLRenderer({ antialias: false, preserveDrawingBuffer: true });
  renderer.setPixelRatio(pixelRatio); renderer.setSize(width, height);
  container.appendChild(renderer.domElement);
  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(42, width / height, 0.1, 200);
  const rt = new THREE.WebGLRenderTarget(width * pixelRatio, height * pixelRatio, { type: THREE.HalfFloatType, samples: 4 });
  const composer = new EffectComposer(renderer, rt);
  composer.addPass(new RenderPass(scene, camera));
  const bloom = new UnrealBloomPass(new THREE.Vector2(width, height), 0.55, 0.35, 0.95);
  composer.addPass(bloom); composer.addPass(new OutputPass());
  const tex = new THREE.TextureLoader().load(A.png);
  tex.flipY = false; tex.magFilter = THREE.LinearFilter; tex.minFilter = THREE.LinearMipmapLinearFilter; tex.anisotropy = 4;
  const uniforms = {
    uTex: { value: tex }, uStand: { value: 1 }, uRight: { value: new THREE.Vector3(1, 0, 0) },
    uHero: { value: new THREE.Vector3() }, uDay: { value: 0 }, uTime: { value: 0 }, uCam: { value: new THREE.Vector3() },
    uCut: { value: 1 }, uSight: { value: 7.5 }, uLantern: { value: 1 }, uAmbient: { value: new THREE.Vector3(0.16, 0.17, 0.24) },
    uL: { value: Array.from({ length: NL }, () => new THREE.Vector4()) },
    uLC: { value: Array.from({ length: NL }, () => new THREE.Vector3()) },
    uGrid: { value: new THREE.Vector2(A.cols, A.rows) },
  };
  const material = new THREE.ShaderMaterial({ uniforms, vertexShader: vert, fragmentShader: frag, alphaToCoverage: true, side: THREE.DoubleSide });
  const controls = wantControls ? new OrbitControls(camera, renderer.domElement) : null;
  if (controls) { controls.enableDamping = true; controls.enablePan = false; }

  const W = { GD, A, THREE, renderer, scene, camera, composer, bloom, uniforms, material, controls,
    actors: [], lights: [], extraLights: [], map: null, focus: null, target: new THREE.Vector3(),
    G: ch => { const i = A.keys.indexOf('cjk:' + ch); return i >= 0 ? i : A.keys.indexOf('sym:' + ch); } };
  const terrain = new Batch(W, 700000), actorsB = new Batch(W, 40000);
  const RUNG = W.G('丨'), ROUND = W.G('●');

  function pushStack(x, y, lay, sway = false, solid = true) {
    let prev = -1;
    for (const L of [...lay].sort((p, q) => p[1] - q[1])) {
      const [g, z, col, dx, dy, s, r, glow, flip] = L, c = C(col);
      if (solid && z > 0.12) {        // extrude down to the layer below: solid from the side
        const bottom = Math.max(prev + 0.01, z - 0.3), steps = Math.max(0, Math.floor((z - bottom) / 0.016));
        for (let k = steps; k >= 1; k--) {
          const sh = 0.45 + 0.4 * (1 - k / (steps + 1));
          terrain.push([x, 0, y], [dx, z - k * 0.016, dy], [0, 0, 0], g, s, r, flip, 0, c, 0, sway ? 2 + sh : sh);
        }
      }
      terrain.push([x, 0, y], [dx, z, dy], [0, 0, 0], g, s, r, flip, glow, c, 0, sway ? 3 : 1);
      prev = z;
    }
  }
  W.pushStack = (x, y, lay, sway, solid) => { pushStack(x, y, lay, sway, solid); terrain.done(); };

  // a level: {w, h, biome, tiles[y][x] (tile ids as in gen.lua), start:[x,y]}; tiles are 1-based in x,y
  // opts.around [x,y] + opts.radius: only build that part of the map (much faster film renders)
  W.buildLevel = (map, opts = {}) => {
    W.map = map; terrain.reset(); W.lights = [];
    const sandy = ['desert', 'tomb', 'necropolis', 'sandcave', 'sunvault'].includes(map.biome);
    const wallB = map.biome === 'desert' ? 'desert' : map.biome, floorB = map.biome;
    const T = (x, y) => (x < 1 || y < 1 || x > map.w || y > map.h) ? 'wall' : map.tiles[y - 1][x - 1];
    for (let y = 1; y <= map.h; y++) for (let x = 1; x <= map.w; x++) {
      if (opts.around && Math.max(Math.abs(x - opts.around[0]), Math.abs(y - opts.around[1])) > (opts.radius || 13)) continue;
      const t = T(x, y), h = hash(x, y);
      if (SOLID.has(t)) {
        let buried = true;
        for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) if (!SOLID.has(T(x + i, y + j))) buried = false;
        if (buried) continue;
      }
      if (t === 'wall' || t === 'torch' || t === 'pyramid') {
        pushStack(x, y, GD.wall[wallB] ? GD.wall[wallB][h % 16] : GD.wall.ruins[h % 16]);
        if (t === 'torch') { pushStack(x, y, sandy ? GD.torchSand : GD.torch); W.lights.push([x, 2.4, y, 5.5, 1.3, 0.6, 0.22]); }
        continue;
      }
      if (t === 'void' || t === 'sea' || t === 'surf') continue;
      const fl = GD.floor[t === 'beach' ? 'beach' : floorB] || GD.floor.ruins;
      pushStack(x, y, fl[h % 16]);
      if (t === 'tree') pushStack(x, y, GD.tree[h % 8].map(L => L[0] === RUNG ? [ROUND, L[1], L[2], L[3], L[4], 0.42, 0, 0, 0] : L), true);
      else if (t === 'palm' && GD.palm) pushStack(x, y, GD.palm[h % 8], true);
      else if (t === 'dune' && GD.dune) pushStack(x, y, GD.dune[h % 8]);
      else if (t === 'merchant') continue;
      else if (GD.terrain[t]) pushStack(x, y, GD.terrain[t], false, EXTRUDE.has(t));
      if (t === 'shrine') W.lights.push([x, 0.6, y, 3.5, 0.5, 0.7, 1.0]);
      if (t === 'stairs') W.lights.push([x, 0.2, y, 3, 0.9, 0.7, 0.2]);
    }
    terrain.done();
  };
  W.walkable = (x, y) => !!(W.map && W.map.tiles[y - 1] && WALK.has(W.map.tiles[y - 1][x - 1]));

  // ---- characters
  W.heroLayers = (hero = 'warrior', gearIds) => {
    const gear = GD.gear;
    const def = { warrior: ['sword', 'shield'], mage: ['dagger', 'wand'], amazon: ['dagger', 'bow_hand'] }[hero];
    const g = (gearIds || def).flatMap(id => gear[id] || []);
    const body = hero === 'warrior' ? GD.player : GD.heroes[hero], split = hero === 'warrior' ? GD.split : GD.heroSplit[hero];
    return [...body.slice(0, split), ...g, ...body.slice(split)];
  };
  W.addActor = (lay, x, y, opts) => { const a = new Actor(W, lay, x, y, opts); W.actors.push(a); return a; };
  W.addHero = (id, x, y, opts) => W.addActor(W.heroLayers(id, opts && opts.gear), x, y, opts);
  W.addMonster = (id, x, y, opts = {}) => W.addActor(GD.mon[id], x, y, { float: ['bat', 'wraith', 'locusts', 'sandwraith'].includes(id), ...opts });
  W.addItem = (id, x, y, opts = {}) => W.addActor(GD.item[id], x, y, { scale: 0.85, ...opts });
  W.addLight = (x, h, y, radius, rgb) => { const l = [x, h, y, radius, ...rgb]; W.extraLights.push(l); return l; };
  W.clearActors = () => { W.actors = []; W.extraLights = []; };

  // ---- camera: orbit around a target (azimuth 0 = from the south, looking north)
  W.setCamera = ({ target, az = 0.35, pol = 0.98, dist = 7.2, fov }) => {
    if (target) W.target.set(...target);
    if (fov) { camera.fov = fov; camera.updateProjectionMatrix(); }
    camera.position.copy(W.target).add(new THREE.Vector3().setFromSpherical(new THREE.Spherical(dist, Math.max(0.001, pol), az)));
    camera.lookAt(W.target);
    if (controls) controls.target.copy(W.target);
  };
  W.resize = (w, h) => { camera.aspect = w / h; camera.updateProjectionMatrix(); renderer.setSize(w, h); composer.setSize(w, h); };

  // ---- render one frame at absolute time t (deterministic: film uses this)
  W.render = (t, dt = 1 / 30) => {
    uniforms.uTime.value = t;
    camera.updateMatrixWorld();
    const r = new THREE.Vector3().setFromMatrixColumn(camera.matrixWorld, 0); r.y = 0;
    if (r.lengthSq() > 1e-4) uniforms.uRight.value.copy(r.normalize().applyAxisAngle(new THREE.Vector3(0, 1, 0), 0.28));
    const f = W.focus || { px: W.target.x, py: W.target.z };
    uniforms.uHero.value.set(f.px, 0, f.py); uniforms.uCam.value.copy(camera.position);
    const all = [...W.lights, ...W.extraLights];
    const near = all.map(l => [l, (l[0] - f.px) ** 2 + (l[2] - f.py) ** 2]).sort((a, b) => a[1] - b[1]).slice(0, NL);
    for (let i = 0; i < NL; i++) {
      const l = near[i] && near[i][0];
      if (!l) { uniforms.uL.value[i].set(0, -99, 0, 0.01); uniforms.uLC.value[i].set(0, 0, 0); continue; }
      const fl = l.length > 7 ? 1 : 0.88 + 0.12 * Math.sin(t * 9 + l[0] * 3) * Math.sin(t * 5.3 + l[2]);
      uniforms.uL.value[i].set(l[0], l[1], l[2], l[3]); uniforms.uLC.value[i].set(l[4] * fl, l[5] * fl, l[6] * fl);
    }
    const cp = camera.position;
    W.actors.sort((a, b) => ((b.px - cp.x) ** 2 + (b.py - cp.z) ** 2) - ((a.px - cp.x) ** 2 + (a.py - cp.z) ** 2));
    actorsB.reset(); for (const a of W.actors) a.push(actorsB, t, dt); actorsB.done();
    renderer.setClearColor(new THREE.Color(0x000000).lerp(new THREE.Color(0x202022).convertSRGBToLinear(), uniforms.uDay.value));
    bloom.strength = 0.55 * (1 - 0.6 * uniforms.uDay.value);
    composer.render();
  };
  return W;
}

// ---------------------------------------------------------------- film helpers
// walk(actor, [[x,y], ...], t0, stepDur): returns f(t) that moves the actor tile by tile
// with a hop per step and turns it to face its direction of travel.
export function walk(actor, path, t0, stepDur = 0.32) {
  return t => {
    const u = (t - t0) / stepDur;
    if (u <= 0) { [actor.px, actor.py] = path[0]; actor.hop = 0; return; }
    const i = Math.min(path.length - 1, Math.floor(u)), fr = u - Math.floor(u);
    if (i >= path.length - 1) { [actor.px, actor.py] = path[path.length - 1]; actor.x = actor.px; actor.y = actor.py; actor.hop = 0; return; }
    const [ax, ay] = path[i], [bx, by] = path[i + 1];
    actor.px = ax + (bx - ax) * fr; actor.py = ay + (by - ay) * fr; actor.hop = fr;
    actor.x = bx; actor.y = by;
    actor.lookAtX(actor.px + (bx - ax) * 5, actor.py + (by - ay) * 5);
  };
}
// path between tiles over walkable ground (BFS), for walk()
export function pathTo(W, from, to) {
  const key = (x, y) => x + ',' + y, prev = new Map([[key(...from), null]]), q = [from];
  while (q.length) {
    const [x, y] = q.shift();
    if (x === to[0] && y === to[1]) break;
    for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
      const k = key(x + i, y + j);
      if (!prev.has(k) && W.walkable(x + i, y + j)) { prev.set(k, [x, y]); q.push([x + i, y + j]); }
    }
  }
  const out = []; let c = to;
  while (c) { out.unshift(c); c = prev.get(key(...c)); }
  return out[0] && out[0][0] === from[0] && out[0][1] === from[1] ? out : [from];
}
// nearest walkable tile to [x, y] (for placing actors safely)
export function nearFree(W, [x, y], taken = []) {
  for (let r = 0; r < 12; r++) for (let j = -r; j <= r; j++) for (let i = -r; i <= r; i++)
    if (Math.max(Math.abs(i), Math.abs(j)) === r && W.walkable(x + i, y + j) && !taken.some(([a, b]) => a === x + i && b === y + j)) return [x + i, y + j];
  return [x, y];
}
// nearest open spot (most walkable tiles in a 5x5) within n steps of a tile: good for staging
export function openSpot(W, from, n = 14) {
  let best = -1, out = from; const seen = new Set([from + '']), q = [[...from, 0]];
  while (q.length) {
    const [x, y, d] = q.shift(); if (d > n) continue;
    let open = 0; for (let j = -2; j <= 2; j++) for (let i = -2; i <= 2; i++) if (W.walkable(x + i, y + j)) open++;
    if (open > best) { best = open; out = [x, y]; }
    for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) { const k = [x + i, y + j] + ''; if (!seen.has(k) && W.walkable(x + i, y + j)) { seen.add(k); q.push([x + i, y + j, d + 1]); } }
  }
  return out;
}
