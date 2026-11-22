// Title-screen backdrop: the three heroes sit round a campfire on a hilltop at the
// forest's edge, talking while the sun sets behind the ridges, in six shots from
// different angles. 36 s; the video is made a seamless loop afterwards by dissolving
// its last 2 s into its first 2 s (see the README), so the film needs no loop maths.
export default function scene(W, { THREE, track }) {
  const DUR = 36, TAU = Math.PI * 2;
  const loop = (t, n = 1, ph = 0) => Math.sin(TAU * n * t / DUR + ph);   // n whole cycles per loop
  const G = W.G;

  // ---- the hilltop: a grass clearing, trees behind and to the sides, open to the north
  const MW = 40, MH = 34, FX = 20, FY = 22;           // fire tile
  const tiles = [];
  for (let y = 1; y <= MH; y++) {
    const row = [];
    for (let x = 1; x <= MW; x++) {
      const dx = x - FX, dy = y - FY, h = (x * 73 + y * 151) % 97;
      let t = 'grass';
      if (dy < -5 - (Math.abs(dx) > 6 ? 1 : 0) + ((x * 7) % 3 === 0 ? 1 : 0)) t = 'void';   // the hill's crest
      else if (Math.abs(dx) > 7 && dy > 0 && dy < 3 && h % 3 === 0) t = 'tree';   // none on the skyline or the camera's side
      else if (Math.abs(dx) > 5 && h % 5 === 0) t = 'bush';
      else if (dy === -5 && h % 4 === 0 && t !== 'void') t = 'rock';
      row.push(t);
    }
    tiles.push(row);
  }
  W.buildLevel({ w: MW, h: MH, biome: 'forest', tiles, start: [FX, FY] }, { around: [FX, FY], radius: 14 });

  // ---- sky dome: dusk gradient, a setting sun, cloud streaks and two far ridges
  const SUN = new THREE.Vector3(-0.5, 0.014, -1).normalize();
  const skyMat = new THREE.ShaderMaterial({
    side: THREE.BackSide, depthWrite: false, depthTest: false,
    uniforms: { uSun: { value: SUN.clone() }, uTime: { value: 0 }, uK: { value: 1 } },
    vertexShader: `varying vec3 vD; void main(){ vD = normalize((modelMatrix * vec4(position, 1.0)).xyz - cameraPosition);
      gl_Position = projectionMatrix * viewMatrix * modelMatrix * vec4(position, 1.0); gl_Position.z = gl_Position.w; }`,
    fragmentShader: `
      uniform vec3 uSun; uniform float uTime; uniform float uK; varying vec3 vD;
      float hsh(float n){ return fract(sin(n) * 43758.5453); }
      float vn(float x){ float i = floor(x), f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(hsh(i), hsh(i + 1.0), f); }
      float fbm(float x){ return 0.55 * vn(x) + 0.28 * vn(x * 2.1 + 7.0) + 0.17 * vn(x * 4.3 + 3.0); }
      vec3 lin(vec3 c){ return pow(c, vec3(2.2)); }
      void main(){
        vec3 d = normalize(vD); float e = d.y;
        float az = atan(d.x, -d.z);
        float sd = dot(d, uSun);
        // gradient: gold at the horizon, coral, rose, violet, night blue
        vec3 c = mix(lin(vec3(1.0, 0.62, 0.28)), lin(vec3(0.95, 0.42, 0.36)), smoothstep(0.0, 0.07, e));
        c = mix(c, lin(vec3(0.62, 0.30, 0.46)), smoothstep(0.05, 0.18, e));
        c = mix(c, lin(vec3(0.22, 0.15, 0.34)), smoothstep(0.15, 0.38, e));
        c = mix(c, lin(vec3(0.06, 0.06, 0.15)), smoothstep(0.35, 0.8, e));
        // twilight: the glow shrinks to a band on the horizon, the rest goes to deep blue
        vec3 n = mix(lin(vec3(0.78, 0.36, 0.26)), lin(vec3(0.36, 0.18, 0.34)), smoothstep(0.0, 0.06, e));
        n = mix(n, lin(vec3(0.10, 0.09, 0.24)), smoothstep(0.04, 0.2, e));
        n = mix(n, lin(vec3(0.02, 0.025, 0.07)), smoothstep(0.18, 0.6, e));
        c = mix(n, c, uK);
        // the warm side of the sky is brighter, the far side cooler
        float side = 0.5 + 0.5 * dot(normalize(d.xz), normalize(uSun.xz));
        c *= mix(0.55, 1.15, side * side) * mix(0.8, 1.0, uK);
        float up = smoothstep(-0.06, 0.0, uSun.y);           // the halo fades once the sun is down
        c += (lin(vec3(1.0, 0.55, 0.25)) * pow(max(sd, 0.0), 24.0) * 0.9 + lin(vec3(1.0, 0.75, 0.4)) * pow(max(sd, 0.0), 300.0) * 2.0) * up;
        // stars come out as the light goes
        vec2 sg = floor(vec2(az * 140.0, e * 140.0)); float st = hsh(sg.x * 17.0 + sg.y * 131.0);
        c += vec3(0.9, 0.9, 1.0) * step(0.985, st) * smoothstep(0.08, 0.3, e) * (1.0 - smoothstep(0.0, 0.45, uK)) * (0.5 + 0.5 * sin(uTime * 3.0 + st * 60.0));
        // cloud streaks, lit from below on the sun side
        float band = smoothstep(0.05, 0.08, e) * (1.0 - smoothstep(0.16, 0.24, e));
        float cl = smoothstep(0.52, 0.8, fbm(az * 9.0 + uTime * 0.004) * (0.6 + 0.6 * vn(e * 60.0 + az * 3.0)));
        vec3 cc = mix(lin(vec3(0.42, 0.22, 0.36)), lin(vec3(1.0, 0.58, 0.42)), clamp(side * side * 1.2, 0.0, 1.0));
        cc = mix(lin(vec3(0.16, 0.10, 0.2)), cc, 0.35 + 0.65 * uK);
        c = mix(c, cc, cl * band * 0.85);
        // the sun: a bright disc low on the horizon
        float disc = smoothstep(0.9993, 0.99955, sd);
        c = mix(c, lin(vec3(1.0, 0.86, 0.55)) * 4.0, disc);
        // far ridge (hazy rose-violet), near ridge (deep plum), then the dark valley below
        float r1 = 0.012 + 0.03 * fbm(az * 3.2 + 11.0);
        float r2 = -0.01 + 0.035 * fbm(az * 5.7 + 2.0);
        vec3 far = mix(lin(vec3(0.55, 0.30, 0.40)), lin(vec3(0.95, 0.55, 0.38)), pow(max(sd, 0.0), 8.0) * 0.6 * up);
        far = mix(lin(vec3(0.2, 0.13, 0.24)), far, 0.3 + 0.7 * uK);
        c = mix(c, far, smoothstep(r1 + 0.002, r1 - 0.002, e) * 0.92);
        c = mix(c, lin(vec3(0.16, 0.09, 0.17)), smoothstep(r2 + 0.002, r2 - 0.002, e));
        c = mix(c, lin(vec3(0.05, 0.03, 0.07)), smoothstep(-0.02, -0.12, e));
        gl_FragColor = vec4(c, 1.0);
      }`,
  });
  const sky = new THREE.Mesh(new THREE.SphereGeometry(150, 48, 24), skyMat);
  sky.renderOrder = -1; sky.frustumCulled = false; W.scene.add(sky);

  // dusk lighting: no lantern, a warm low ambient, the fire does the rest
  W.uniforms.uDay.value = 0; W.uniforms.uLantern.value = 0; W.uniforms.uCut.value = 0;
  W.uniforms.uSight.value = 9; W.uniforms.uAmbient.value.set(0.5, 0.32, 0.34);

  // ---- props
  const L = (g, z, col, dx = 0, dy = 0, s = 1, r = 0, glow = 0) => [G(g), z, col, dx, dy, s, r, glow, 0];
  const log = (len = 1) => [L('一', 0.05, '#4a2c18', 0, 0.04, 0.95 * len), L('一', 0.08, '#7a4c2a', 0, 0, 0.9 * len),
    L('◯', 0.1, '#c08a50', 0.4 * len, 0, 0.16)];
  const fireLay = k => [
    L('●', 0.02, '#5a5a5e', -0.34, 0.06, 0.24), L('●', 0.02, '#6e6e72', 0.34, 0.06, 0.24), L('●', 0.02, '#4a4a4e', 0, 0.1, 0.26),
    L('〆', 0.06, '#5a3820', -0.05, 0.02, 0.5), L('ノ', 0.07, '#6b4226', 0.08, 0.02, 0.48),
    L('火', 0.22 + 0.04 * k[0], '#ff4a12', 0.02 * k[1], -0.02, 0.7 + 0.06 * k[0], 3 * k[1], 1.6),
    L('火', 0.40 + 0.05 * k[2], '#ff9a2e', -0.03 * k[2], -0.06, 0.48 + 0.05 * k[2], -4 * k[0], 1.8),
    L('灬', 0.55 + 0.06 * k[1], '#ffe070', 0.02 * k[0], -0.1, 0.32 + 0.04 * k[1], 0, 2.2),
  ];
  const fire = W.addActor(fireLay([0, 0, 0]), FX, FY + 0.15, { phase: 0 });
  const fireLight = W.addLight(FX, 0.9, FY, 7.5, [2.0, 1.0, 0.42]);

  // ---- the three heroes, sat on logs round the fire, the open side toward the sunset
  const seats = { amazon: [FX - 1.55, FY + 0.2], mage: [FX + 0.1, FY - 1.1], warrior: [FX + 1.55, FY + 0.25] };
  const hero = {};
  for (const id of ['amazon', 'mage', 'warrior']) {
    const [x, y] = seats[id];
    hero[id] = W.addHero(id, x, y, { phase: { amazon: 0.4, mage: 2.1, warrior: 4.0 }[id] });
    // seated: the legs fold out of sight behind the log
    const legs = new Set(['人', '八', 'ハ'].map(G));
    hero[id].setLayers(hero[id].lay.filter(l => !(legs.has(l[0]) && l[1] < 0.2)));
    hero[id].face = hero[id].faceT = -1;   // the loop opens as it ends: everyone watching the sun
    if (id !== 'mage') W.addActor(log(0.85), x, y + 0.3, { phase: 0 });   // the fire screens the Mage   // the log hides the legs: sitting
  }
  W.focus = { px: FX, py: FY };

  // embers drifting up from the fire (each rises once per cycle, offsets spread them)
  const embers = Array.from({ length: 7 }, (_, i) => W.addActor([L('・', 0.1, i % 2 ? '#ffb040' : '#ff7020', 0, 0, 0.16, 0, 1.6)], FX, FY, { phase: i }));

  // ---- who talks when. Facing: -1 = toward the sunset (screen left), otherwise at a speaker.
  // [start, end, speaker]; between beats everyone watches the sun.
  const beats = [[6.4, 10.8, 'warrior'], [11.3, 15.8, 'mage'], [16.3, 20.6, 'amazon'], [28.0, 30.6, 'warrior']];
  const SUNX = -1e3, SUNY = -2e3;   // a point toward the sunset for lookAtX
  const listenTo = { warrior: 'mage', mage: 'warrior', amazon: 'mage' };
  const order = ['amazon', 'mage', 'warrior'];
  // a small speech mark that bubbles beside the speaker's head
  const talk = W.addActor([L('‥', 0.1, '#f4e4c8', 0, 0, 0.5, 0, 0)], FX, FY, { phase: 0 });

  // ---- six shots, each a slow move between two framings; cuts between them
  const at = id => [hero[id].px, 0.8, hero[id].py];
  const shots = [
    { t: 0, a: { tg: [FX, 0.9, FY - 0.5], c: [1.33, 0.05, 8.6] }, b: { tg: [FX, 0.88, FY - 0.3], c: [1.36, 0.12, 6.6] } },  // wide: the camp and the sun
    { t: 6, a: { tg: at('warrior'), c: [1.38, -0.5, 3.3] }, b: { tg: at('warrior'), c: [1.38, -0.38, 2.8] } },             // the Warrior speaks
    { t: 11, a: { tg: [FX + 0.1, 0.75, FY - 0.9], c: [1.39, 0.14, 3.3] }, b: { tg: [FX + 0.1, 0.75, FY - 0.9], c: [1.39, 0.04, 3.0] } },  // the Mage, over the fire
    { t: 16, a: { tg: at('amazon'), c: [1.37, -0.05, 3.0] }, b: { tg: at('amazon'), c: [1.37, -0.2, 2.7] } },             // the Amazon's story
    { t: 21, a: { tg: [FX - 0.3, 0.75, FY - 0.6], c: [1.47, 0.36, 5.4] }, b: { tg: [FX - 0.3, 0.7, FY - 0.6], c: [1.47, 0.3, 4.7] } }, // low: the sun goes down
    { t: 27, a: { tg: [FX, 0.85, FY - 0.3], c: [1.41, 0.32, 4.6] }, b: { tg: [FX, 0.9, FY - 0.5], c: [1.33, 0.05, 8.6] } },  // crane up and out into dusk
  ];
  const shotAt = t => { let i = 0; while (i + 1 < shots.length && t >= shots[i + 1].t) i++; return i; };
  // the sun: slow at first, behind the ridges in the low shot, then twilight
  const sunE = track([{ t: 0, v: 0.068 }, { t: 21, v: 0.038 }, { t: 27.5, v: -0.025 }, { t: 36, v: -0.08 }], x => x);
  let lastShot = -1;
  return {
    duration: DUR, fps: 30,
    update(t) {
      skyMat.uniforms.uTime.value = t;
      const se = sunE(t), k = Math.min(1, Math.max(0, (se + 0.06) / 0.12));   // k: 1 sun up, 0 dusk
      skyMat.uniforms.uSun.value.set(SUN.x, se, SUN.z).normalize(); skyMat.uniforms.uK.value = k;
      W.uniforms.uAmbient.value.set(0.16 + 0.34 * k, 0.15 + 0.17 * k, 0.26 + 0.08 * k);
      const fl = [loop(t, 37), loop(t, 53, 1), loop(t, 29, 2)];
      fire.setLayers(fireLay(fl));
      fireLight[4] = 2.0 + 0.3 * fl[0]; fireLight[5] = 1.0 + 0.14 * fl[1];
      embers.forEach((e, i) => {
        const u = (t / 3 + i / 7) % 1;                  // one rise every 3 s
        e.lift = 0.5 + u * 2.2; e.px = FX + 0.25 * Math.sin(u * 5 + i * 2) + (u * 0.4) * (i % 2 ? 1 : -1); e.py = FY;
        e.scale = 1 - u * 0.8; e.visible = u < 0.85;
      });
      const beat = beats.find(b => t >= b[0] && t < b[1]);
      const speaker = beat && beat[2];
      for (const id of order) {
        const h = hero[id];
        // who to face
        let at = null;
        if (speaker && speaker !== id) at = hero[speaker];
        else if (speaker === id) at = hero[listenTo[id]];
        if (at) h.lookAtX(at.px, at.py); else h.lookAtX(SUNX, SUNY);
        // speaking: a syllable bounce and a lean in; listening: the odd nod
        let lift = -0.02, tilt = 0;
        if (speaker === id) {
          const env = Math.min(1, (t - beat[0]) / 0.3, (beat[1] - t) / 0.3);
          lift += env * 0.045 * Math.abs(Math.sin(t * 9.5 + order.indexOf(id))) * (0.6 + 0.4 * Math.sin(t * 2.7));
          tilt = env * h.face * -(4 + 3 * Math.sin(t * 1.9));
        } else if (speaker) {
          const nod = Math.max(0, Math.sin((t - beat[0]) * 2.6 + order.indexOf(id) * 1.7));
          tilt = -h.face * 3 * Math.pow(nod, 6);
          lift -= 0.02 * Math.pow(nod, 6);
        }
        // the Amazon laughs at the end of her story
        if (id === 'amazon' && t > 19.6 && t < 20.6) lift += 0.06 * Math.abs(Math.sin((t - 19.6) * 12));
        if (id === 'warrior' && t > 20.0 && t < 20.8) lift += 0.03 * Math.abs(Math.sin((t - 20.0) * 10));
        h.lift = lift; h.tilt = tilt;
      }
      talk.visible = false;
      if (speaker) {
        const h = hero[speaker], env = Math.min(1, (t - beat[0]) / 0.4, (beat[1] - t) / 0.4);
        const on = Math.sin(t * 3.1) > -0.4;                  // pauses between phrases
        talk.visible = env > 0.05 && on;
        talk.px = h.px + 0.5 * h.faceT; talk.py = h.py - 0.05;
        talk.lift = 1.0 + 0.04 * Math.sin(t * 6); talk.scale = env * (0.9 + 0.15 * Math.abs(Math.sin(t * 9.5)));
      }
      const si = shotAt(t), sh = shots[si], end = si + 1 < shots.length ? shots[si + 1].t : DUR;
      const u = (t - sh.t) / (end - sh.t), e = si === shots.length - 1 ? u * u * (3 - 2 * u) : u;   // steady drift; the crane eases
      const mix = (p, q) => p.map((x, j) => x + (q[j] - x) * e);
      const [pol, az, dist] = mix(sh.a.c, sh.b.c);
      W.setCamera({ target: mix(sh.a.tg, sh.b.tg), pol, az, dist, fov: 44 });
      sky.position.copy(W.camera.position);
      if (si !== lastShot) {   // a cut: paper figures already face their way, no turn on screen
        W.camera.updateMatrixWorld();
        const r = new THREE.Vector3().setFromMatrixColumn(W.camera.matrixWorld, 0); r.y = 0; W.uniforms.uRight.value.copy(r.normalize());
        for (const id of order) { const h = hero[id]; h.lookAtX(...(speaker && speaker !== id ? [hero[speaker].px, hero[speaker].py] : speaker === id ? [hero[listenTo[id]].px, hero[listenTo[id]].py] : [SUNX, SUNY])); h.face = h.faceT; }
        lastShot = si;
      }
    },
  };
}
