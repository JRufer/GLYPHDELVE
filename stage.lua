-- The stage: a real 3D view for cinematics that need one (a horizon, a sky,
-- characters standing upright). The play view (render.lua) only ever looks down
-- at the ground; the stage looks across it. It draws the same stacked-glyph
-- designs (glyphs.lua) the way tools/glyph3d does for the films: terrain stays
-- flat glyph layers at their heights, extruded so they read solid from the side,
-- and actors stand up into papercraft figures (a front view: screen-down is lower
-- on the body, each later layer glued a little nearer the camera, a pale paper
-- backing behind each piece). Glyphs come from a signed-distance-field atlas
-- (fonts/glyphs-sdf.png, tools/export_sdf.py), so edges stay smooth and crisp
-- however close the camera gets.
--
-- The stage is presentation only and is driven by the one animation engine:
-- a sequence in anims.lua with a `stage` field (see docs/animation-system.md).
-- cine.lua opens it, updates it on the cine clock and closes it; main.lua draws
-- it in place of the world while it is open. It never touches game state.
--
-- Space: x = tile x, z = tile y, y = up (tiles). The camera orbits a target:
-- pol 0 looks straight down, about 1.4 looks across the ground; az 0 looks
-- north from the south.
local STK = require "glyphs"

local Stage = { active = false }
local R

local CELL, COLS, SPREAD = 128, 12, 16   -- keep in step with tools/export_sdf.py
local NL = 8                             -- point lights
local ZK = 0.95                          -- design height -> upright lift
local LEGS = { ["cjk:人"] = true, ["cjk:八"] = true, ["cjk:ハ"] = true }
local GEAR0 = {                          -- the companions' kit (the winner wears their own)
  warrior = { hero = "warrior", weapon = { id = "sword" }, shield = { id = "shield" } },
  mage = { hero = "mage", weapon = { id = "dagger" }, wand = { id = "wand" } },
  amazon = { hero = "amazon", weapon = { id = "dagger" }, bow = { id = "bow" } },
  hook = { hero = "hook", weapon = { id = "sword" }, grapple = { id = "grapple" } },
  monk = { hero = "monk" },
}

local sdf, idx, rows
local shader, skyShader, brightShader, blurShader, outShader
local fmt = {
  { "VertexPosition", "float", 3 }, { "VertexTexCoord", "float", 2 },
  { "VertexColor", "float", 4 }, { "Extra", "float", 4 },
}
local terrainMesh, actorMesh, ACTOR_MAX = nil, nil, 12000
local cv = {}                            -- canvases, rebuilt on a resize
local set                                -- the open set: map, actors, lights, camera, sky

-- SHADERS ------------------------------------------------------------------
local GLYPH_SRC = [[
#pragma language glsl3
uniform mat4 uVP;
uniform vec3 uFocus; uniform float uSight; uniform vec3 uAmbient;
uniform vec4 uL[8]; uniform vec3 uLC[8];
varying vec3 vW; varying vec4 vX;
#ifdef VERTEX
attribute vec4 Extra;
vec4 position(mat4 tp, vec4 vp) {
  vW = vp.xyz; vX = Extra;
  return uVP * vec4(vp.xyz, 1.0);
}
#endif
#ifdef PIXEL
vec4 effect(vec4 col, Image tex, vec2 uv, vec2 sc) {
  float sd = Texel(tex, uv).r;
  float mode = vX.x;
  bool backing = mode > 1.5 && mode < 2.5, shadow = mode > 2.5;
  float th = backing ? 0.38 : (shadow ? 0.3 : 0.5);   // the paper backing is cut a little wider
  float fw = clamp(fwidth(sd) * 0.7, 1e-4, 0.08);         // grazing angles: keep the edge, not a smear
  float a = smoothstep(th - fw, th + fw, sd);
  if (shadow) a *= 0.55;
  if (a < 0.02) discard;
  vec3 c = pow(col.rgb, vec3(2.2));                     // light in linear space
  float d = length(vW.xz - uFocus.xz);
  vec3 light = uAmbient;
  for (int i = 0; i < 8; i++) {
    float dl = length(vW - uL[i].xyz);
    light += uLC[i] * pow(clamp(1.0 - dl / uL[i].w, 0.0, 1.0), 2.0);
  }
  float seen = 1.0 - smoothstep(uSight, uSight + 3.5, d);
  vec3 o = c * light * vX.y * seen + c * vX.z * 0.55 * seen;
  if (backing) o = mix(o, vec3(0.70, 0.60, 0.43) * (0.2 + 0.6 * seen) * clamp(light.r, 0.3, 1.0), 0.85);
  if (shadow) o = vec3(0.0);
  return vec4(o, a);
}
#endif
]]

-- the sky: a dawn/dusk gradient, the sun, cloud streaks, two far ridges, stars while it is dark
local SKY_SRC = [[
// Phones default to mediump, too coarse for the sun's disc, the stars and the hashes, so
// the sky is worked out in highp. But effect() must keep LÖVE's own default precision:
// GLSL ES rejects it if its arguments' precision differs from LÖVE's declaration of it
// ("overloaded functions must have the same parameter precision qualifiers"), so the
// default goes back to mediump just before it, at the end.
#if defined(GL_ES) && defined(GL_FRAGMENT_PRECISION_HIGH)
precision highp float;
#endif
uniform mat4 uInv; uniform vec3 uEye; uniform vec2 uSize; uniform float uFlip;
uniform vec3 uSun; uniform float uK; uniform float uTime;
float hsh(float n) { return fract(sin(n) * 43758.5453); }
float vn(float x) { float i = floor(x), f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(hsh(i), hsh(i + 1.0), f); }
float fbm(float x) { return 0.55 * vn(x) + 0.28 * vn(x * 2.1 + 7.0) + 0.17 * vn(x * 4.3 + 3.0); }
vec3 lin(vec3 c) { return pow(c, vec3(2.2)); }
vec4 sky(vec2 sc) {
  vec2 ndc = vec2(sc.x / uSize.x * 2.0 - 1.0, (sc.y / uSize.y * 2.0 - 1.0) * uFlip);
  vec4 p = uInv * vec4(ndc, 1.0, 1.0);
  vec3 d = normalize(p.xyz / p.w - uEye);
  float e = d.y;
  float az = atan(d.x, -d.z);
  float sd = dot(d, uSun);
  vec3 c = mix(lin(vec3(1.0, 0.62, 0.28)), lin(vec3(0.95, 0.42, 0.36)), smoothstep(0.0, 0.07, e));
  c = mix(c, lin(vec3(0.62, 0.30, 0.46)), smoothstep(0.05, 0.18, e));
  c = mix(c, lin(vec3(0.22, 0.15, 0.34)), smoothstep(0.15, 0.38, e));
  c = mix(c, lin(vec3(0.06, 0.06, 0.15)), smoothstep(0.35, 0.8, e));
  vec3 n = mix(lin(vec3(0.78, 0.36, 0.26)), lin(vec3(0.36, 0.18, 0.34)), smoothstep(0.0, 0.06, e));
  n = mix(n, lin(vec3(0.10, 0.09, 0.24)), smoothstep(0.04, 0.2, e));
  n = mix(n, lin(vec3(0.02, 0.025, 0.07)), smoothstep(0.18, 0.6, e));
  c = mix(n, c, uK);
  float side = 0.5 + 0.5 * dot(normalize(d.xz), normalize(uSun.xz));
  c *= mix(0.55, 1.15, side * side) * mix(0.8, 1.0, uK);
  c *= mix(0.38, 1.0, smoothstep(-0.088, -0.04, uSun.y));   // deep night before the first light: the sky is nearly black
  float up = smoothstep(-0.06, 0.0, uSun.y);
  c += (lin(vec3(1.0, 0.55, 0.25)) * pow(max(sd, 0.0), 24.0) * 0.9 + lin(vec3(1.0, 0.75, 0.4)) * pow(max(sd, 0.0), 300.0) * 2.0) * up;
  vec2 sg = floor(vec2(az * 140.0, e * 140.0)); float st = hsh(sg.x * 17.0 + sg.y * 131.0);
  c += vec3(0.9, 0.9, 1.0) * 1.3 * step(0.972, st) * smoothstep(0.08, 0.3, e) * (1.0 - smoothstep(0.0, 0.45, uK)) * (0.5 + 0.5 * sin(uTime * 3.0 + st * 60.0));
  float band = smoothstep(0.05, 0.08, e) * (1.0 - smoothstep(0.16, 0.24, e));
  float cl = smoothstep(0.52, 0.8, fbm(az * 9.0 + uTime * 0.004) * (0.6 + 0.6 * vn(e * 60.0 + az * 3.0)));
  vec3 cc = mix(lin(vec3(0.42, 0.22, 0.36)), lin(vec3(1.0, 0.58, 0.42)), clamp(side * side * 1.2, 0.0, 1.0));
  cc = mix(lin(vec3(0.16, 0.10, 0.2)), cc, 0.35 + 0.65 * uK);
  cc *= mix(0.3, 1.0, smoothstep(-0.088, -0.04, uSun.y));   // clouds are only dim shapes until the light comes
  c = mix(c, cc, cl * band * 0.85);
  float disc = smoothstep(0.9993, 0.99955, sd);
  c = mix(c, lin(vec3(1.0, 0.86, 0.55)) * 4.0, disc);
  float r1 = 0.012 + 0.03 * fbm(az * 3.2 + 11.0);
  float r2 = -0.01 + 0.035 * fbm(az * 5.7 + 2.0);
  vec3 far = mix(lin(vec3(0.55, 0.30, 0.40)), lin(vec3(0.95, 0.55, 0.38)), pow(max(sd, 0.0), 8.0) * 0.6 * up);
  far = mix(lin(vec3(0.2, 0.13, 0.24)), far, 0.3 + 0.7 * uK);
  c = mix(c, far, smoothstep(r1 + 0.002, r1 - 0.002, e) * 0.92);
  c = mix(c, lin(vec3(0.16, 0.09, 0.17)), smoothstep(r2 + 0.002, r2 - 0.002, e));
  c = mix(c, lin(vec3(0.05, 0.03, 0.07)), smoothstep(-0.02, -0.12, e));
  return vec4(c, 1.0);
}
#if defined(GL_ES)
precision mediump float;   // LÖVE's default again, so effect() matches its declaration
#endif
vec4 effect(vec4 col, Image tex, vec2 uv, vec2 sc) { return sky(sc); }
]]

local BRIGHT_SRC = [[
vec4 effect(vec4 col, Image t, vec2 uv, vec2 sc) {
  vec3 c = Texel(t, uv).rgb;
  return vec4(max(c - vec3(1.0), vec3(0.0)), 1.0);
}
]]
local BLUR_SRC = [[
extern vec2 dir;
vec4 effect(vec4 c, Image t, vec2 uv, vec2 sc) {
  vec4 s = Texel(t, uv) * 0.227027;
  s += (Texel(t, uv + dir * 1.384615) + Texel(t, uv - dir * 1.384615)) * 0.316216;
  s += (Texel(t, uv + dir * 3.230769) + Texel(t, uv - dir * 3.230769)) * 0.070270;
  return s;
}
]]
-- scene + bloom, faded, back to display gamma
local OUT_SRC = [[
uniform Image uBloom; uniform float uBloomK; uniform float uBright;
vec4 effect(vec4 col, Image t, vec2 uv, vec2 sc) {
  vec3 c = Texel(t, uv).rgb + Texel(uBloom, uv).rgb * uBloomK;
  return vec4(pow(max(c * uBright, vec3(0.0)), vec3(1.0 / 2.2)), 1.0);
}
]]

-- MATHS ----------------------------------------------------------------------
local function sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end
local function cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function norm(a) local l = math.sqrt(a[1] ^ 2 + a[2] ^ 2 + a[3] ^ 2); return { a[1] / l, a[2] / l, a[3] / l } end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function mmul(a, b)   -- 4x4, row-major tables {r1..r4}
  local o = {}
  for i = 1, 4 do
    o[i] = {}
    for j = 1, 4 do o[i][j] = a[i][1] * b[1][j] + a[i][2] * b[2][j] + a[i][3] * b[3][j] + a[i][4] * b[4][j] end
  end
  return o
end
local function inverse(m)   -- general 4x4 inverse (Gauss-Jordan)
  local a = {}
  for i = 1, 4 do a[i] = { m[i][1], m[i][2], m[i][3], m[i][4], i == 1 and 1 or 0, i == 2 and 1 or 0, i == 3 and 1 or 0, i == 4 and 1 or 0 } end
  for c = 1, 4 do
    local p = c
    for r = c + 1, 4 do if math.abs(a[r][c]) > math.abs(a[p][c]) then p = r end end
    a[c], a[p] = a[p], a[c]
    local d = a[c][c]
    for k = 1, 8 do a[c][k] = a[c][k] / d end
    for r = 1, 4 do
      if r ~= c then
        local f = a[r][c]
        for k = 1, 8 do a[r][k] = a[r][k] - f * a[c][k] end
      end
    end
  end
  local o = {}
  for i = 1, 4 do o[i] = { a[i][5], a[i][6], a[i][7], a[i][8] } end
  return o
end
local function lookAt(eye, at)
  local f = norm(sub(at, eye))
  local r = norm(cross(f, { 0, 1, 0 }))
  local u = cross(r, f)
  return {
    { r[1], r[2], r[3], -dot(r, eye) },
    { u[1], u[2], u[3], -dot(u, eye) },
    { -f[1], -f[2], -f[3], dot(f, eye) },
    { 0, 0, 0, 1 },
  }, r
end
local function perspective(fovy, aspect, n, f)
  local t = 1 / math.tan(fovy / 2)
  return {
    { t / aspect, 0, 0, 0 }, { 0, t, 0, 0 },
    { 0, 0, (f + n) / (n - f), 2 * f * n / (n - f) }, { 0, 0, -1, 0 },
  }
end

-- LOADING ----------------------------------------------------------------------
function Stage.init(deps) R = deps.R end

function Stage.supported()
  local g = love.graphics.getSupported()
  return g and g.glsl3 and true or false
end

local function load()
  if sdf then return true end
  if not Stage.supported() then return false end
  sdf = love.graphics.newImage("fonts/glyphs-sdf.png", { mipmaps = true })
  sdf:setFilter("linear", "linear", math.min(8, love.graphics.getSystemLimits().anisotropy or 1))
  sdf:setMipmapFilter("linear")
  idx = {}
  local n = 0
  for _, f in ipairs { "cjk", "sym" } do
    for _, g in ipairs(STK.glyphs[f] or {}) do idx[f .. ":" .. g] = n; n = n + 1 end
  end
  rows = math.ceil(n / COLS)
  shader = love.graphics.newShader(GLYPH_SRC)
  skyShader = love.graphics.newShader(SKY_SRC)
  brightShader = love.graphics.newShader(BRIGHT_SRC)
  blurShader = love.graphics.newShader(BLUR_SRC)
  outShader = love.graphics.newShader(OUT_SRC)
  actorMesh = love.graphics.newMesh(fmt, ACTOR_MAX, "triangles", "stream")
  actorMesh:setTexture(sdf)
  return true
end
Stage.glyphIndex = function(key) load(); return idx and idx[key] end

-- QUADS ------------------------------------------------------------------------
-- Append one glyph quad (two triangles) to list `v`. c = centre, X/Y = world
-- axes for the glyph's image right and image down, s = size, r = rotation
-- (rad), face = +1/-1 paper flip, col = colour, x = { mode, shade, glow }.
local function quad(v, key, c, X, Y, s, r, flip, face, col, mode, shade, glow)
  local gi = idx[key]
  if not gi then return end
  local u0, v0 = (gi % COLS) / COLS, math.floor(gi / COLS) / rows
  local du, dv = 1 / COLS, 1 / rows
  local cr, sr = math.cos(r or 0), math.sin(r or 0)
  local h = s * 1.25 * 0.5
  local cw = {}
  for k, uv in ipairs { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } } do
    local px, py = (uv[1] * 2 - 1) * h, (uv[2] * 2 - 1) * h
    if flip then px = -px end
    px, py = cr * px - sr * py, sr * px + cr * py
    px = px * face
    cw[k] = { c[1] + px * X[1] + py * Y[1], c[2] + px * X[2] + py * Y[2], c[3] + px * X[3] + py * Y[3],
      u0 + uv[1] * du, v0 + uv[2] * dv, col[1], col[2], col[3], 1, mode, shade, glow or 0, 0 }
  end
  local n = #v
  v[n + 1], v[n + 2], v[n + 3], v[n + 4], v[n + 5], v[n + 6] = cw[1], cw[2], cw[3], cw[1], cw[3], cw[4]
end
Stage._quad = quad

local FX_, FY_ = { 1, 0, 0 }, { 0, 0, 1 }   -- flat glyphs: image right = east, image down = south
-- a terrain stack lying flat at its heights; solid stacks are extruded down to
-- the layer below in thin slices so they read as blocks from the side
local function pushStack(v, x, y, lay, solid)
  local sorted = {}
  for i, L in ipairs(lay) do sorted[i] = L end
  table.sort(sorted, function(a, b) return a.z < b.z end)
  local prev = -1
  for _, L in ipairs(sorted) do
    local cx, cz = x + (L.dx or 0), y + (L.dy or 0)
    if solid and L.z > 0.12 then
      local bottom = math.max(prev + 0.01, L.z - 0.3)
      local steps = math.max(0, math.floor((L.z - bottom) / 0.016))
      for k = steps, 1, -1 do
        quad(v, L.g, { cx, L.z - k * 0.016, cz }, FX_, FY_, L.s or 1, L.r, L.flip, 1, L.c, 0, 0.45 + 0.4 * (1 - k / (steps + 1)), 0)
      end
    end
    quad(v, L.g, { cx, L.z, cz }, FX_, FY_, L.s or 1, L.r, L.flip, 1, L.c, 0, 1, L.glow)
    prev = L.z
  end
end

local function hash(x, y) return bit.bxor(x * 73856093, y * 19349663) % 1000 end
local SOLID = { tree = true }
local EXTRUDE = { rock = true, bush = true }
-- build the ground of a small tile map ({ w, h, biome, tiles[y][x] }) around a point
local function buildTerrain(map, cx, cy, radius)
  local v = {}
  local round = "cjk:●"
  for y = math.max(1, cy - radius), math.min(map.h, cy + radius) do
    for x = math.max(1, cx - radius), math.min(map.w, cx + radius) do
      local t = map.tiles[y][x]
      if t ~= "void" then
        local h = hash(x, y)
        local fl = STK.floor[map.biome] or STK.floor.ruins
        pushStack(v, x, y, fl[h % 16 + 1], false)
        if t == "tree" then   -- trunks: the flat bar becomes a round post
          local lay = {}
          for i, L in ipairs(STK.tree[h % 8 + 1]) do
            if L.g == "cjk:丨" then lay[i] = { g = round, z = L.z, c = L.c, dx = L.dx, dy = L.dy, s = 0.42 }
            else lay[i] = L end
          end
          pushStack(v, x, y, lay, true)
        elseif STK.terrain[t] then
          pushStack(v, x, y, STK.terrain[t], EXTRUDE[t])
        end
      end
    end
  end
  if terrainMesh then terrainMesh:release() end
  terrainMesh = #v > 0 and love.graphics.newMesh(fmt, v, "triangles", "static") or nil
  if terrainMesh then terrainMesh:setTexture(sdf) end
end

-- ACTORS -------------------------------------------------------------------------
-- An actor is a design (list of layers) standing upright at (px, py): the front
-- view of the top-down art. Fields to animate: px, py, faceT (+1 right / -1 left
-- as seen by the camera; face eases toward it), backT (facing away from the
-- camera; back eases toward it), lift, tilt (degrees), scale, visible.
--
-- The back view: the same paper flip (the figure turns edge-on and comes round),
-- but the stack is glued in reverse order, so the first layers (legs, body,
-- cloak) end up nearest the camera and cover the later ones (chest, collar,
-- belt, the gear held in front). The head is the exception: it stays in front of
-- the body (or the torso's top stroke would cover it), reversed within itself,
-- and its face disc takes the hair's (or helmet's) colour (the hair piece itself
-- is dropped, it is now the whole disc), so the back of the
-- head shows instead of a blank face. lookAt picks the back view when the target
-- lies mostly away from the camera. Stage.backMode = "reverse" (GD_BACKMODE)
-- reverses the whole stack with no head rule, for comparison.
local Actor = {}
Actor.__index = Actor
local function standLayout(lay)
  local low, minZ = math.huge, math.huge
  for _, L in ipairs(lay) do
    low = math.min(low, L.z * ZK - (L.dy or 0) - 0.42 * (L.s or 1))
    minZ = math.min(minZ, L.z)
  end
  local lift = minZ > 0.3 and 0.45 - (minZ * ZK - 0.2) or -low
  local st = {}
  for i, L in ipairs(lay) do st[i] = { L.dx or 0, L.z * ZK - (L.dy or 0) + lift, (i - 1) * 0.018 } end
  return st
end
Stage.backMode = os.getenv("GD_BACKMODE") or "head"
-- the back view's gluing order (farthest first) and colour changes
local function backLayout(lay)
  local n = #lay
  local head, hair
  for i, L in ipairs(lay) do if L.g == "cjk:●" and L.z > 0.85 then head = i end end
  if head then
    for i, L in ipairs(lay) do
      if L.z > lay[head].z and (not hair or (L.g == "cjk:◓" and lay[hair].g ~= "cjk:◓")) then hair = i end
    end
  end
  local order, col = {}, {}
  if Stage.backMode == "reverse" or not head then
    for i = n, 1, -1 do order[#order + 1] = i end
    return order, col
  end
  local hz = lay[head].z - 0.01
  for i = n, 1, -1 do if lay[i].z < hz then order[#order + 1] = i end end    -- the body, reversed
  for i = n, 1, -1 do if lay[i].z >= hz then order[#order + 1] = i end end   -- then the head, reversed
  if hair then col[head], col[hair] = lay[hair].c, false end   -- the hair becomes the whole back of the head
  return order, col
end
function Actor:setLayers(lay) self.lay = lay; self.st = standLayout(lay); self.bo, self.bc = backLayout(lay) end
local BACK = 0.75   -- facing away when the look direction is this far into the screen
function Actor:lookAt(wx, wy)
  local Rv, D = set.right, set.toward
  local dx, dy = wx - self.px, wy - self.py
  local sd = dx * Rv[1] + dy * Rv[3]
  if math.abs(sd) > 0.2 then self.faceT = sd > 0 and 1 or -1 end
  local l = math.sqrt(dx * dx + dy * dy)
  if l > 0.2 then self.backT = (dx * D[1] + dy * D[3]) / l < -BACK end
end
-- ease toward the target facing (a turn takes about a sixth of a second)
function Actor:ease(dt)
  self.face = self.face + (self.faceT - self.face) * math.min(1, dt * 14)
  local b = self.backT and 1 or 0
  self.back = self.back + math.max(-dt * 6, math.min(dt * 6, b - self.back))
end
-- a cut: already facing the new way, no turn on screen
function Actor:snap() self.face = self.faceT; self.back = self.backT and 1 or 0 end
local SHADOW_C = { 0, 0, 0 }
function Actor:push(v, t)
  if not self.visible then return end
  -- the paper turns edge-on through either flip; past halfway round to the back, the stack reverses
  local f = self.face * math.abs(1 - 2 * self.back)
  if math.abs(f) < 0.08 then f = (self.face < 0 and -1 or 1) * 0.08 end
  local rev = self.back > 0.5
  local n = #self.lay
  local k = self.scale
  local breathe = 1 + math.sin(t * 2 + self.phase) * 0.012
  local Rv, D = set.right, set.toward
  local U = { 0, 1, 0 }
  local Y = { 0, -1, 0 }
  local tilt = math.rad(self.tilt or 0)
  if self.shadow ~= false then quad(v, "cjk:●", { self.px, 0.012, self.py }, FX_, FY_, 0.8 * k, 0, false, 1, SHADOW_C, 3, 1, 0) end
  for j = 1, n do   -- farthest piece first
    local i = rev and self.bo[j] or j
    local L, st = self.lay[i], self.st[i]
    local up = st[2] * k * breathe + self.lift
    local ox = st[1] * k * f
    local depth = rev and (j - 1) * 0.018 or st[3]
    local col = L.c
    if rev and self.bc[i] ~= nil then col = self.bc[i] end
    for pass = 1, col and 2 or 0 do   -- the paper backing, then the coloured piece
      local dz = depth - (pass == 1 and 0.009 or 0)
      local c = { self.px + ox * Rv[1] + dz * D[1], up, self.py + ox * Rv[3] + dz * D[3] }
      quad(v, L.g, c, Rv, Y, (L.s or 1) * k, (L.r or 0) + tilt, L.flip, f, col, pass == 1 and 2 or 1, 1, pass == 2 and L.glow or 0)
    end
  end
  local _ = U
end
local function newActor(lay, x, y, o)
  o = o or {}
  local a = setmetatable({ px = x, py = y, face = o.face or 1, faceT = o.face or 1, back = 0, backT = false, lift = 0, tilt = 0,
    scale = o.scale or 1, visible = true, phase = o.phase or (x * 1.7 + y * 2.3), shadow = o.shadow }, Actor)
  a:setLayers(lay)
  set.actors[#set.actors + 1] = a
  return a
end

-- a hero as a seated figure: their design with their gear, the legs folded away
local function heroLayers(p)
  local lay = {}
  for _, L in ipairs(R.heroStack(p)) do
    if not (LEGS[L.g] and L.z < 0.2) then lay[#lay + 1] = L end
  end
  return lay
end

-- SETS ---------------------------------------------------------------------------
-- A set builds the world for a stage sequence and returns an update(t, dt)
-- that poses it at cine time t. spec = the sequence's stage table (anims.lua).
local sets = {}
local function L_(g, z, c, dx, dy, s, r, glow) return { g = "cjk:" .. g, z = z, c = c, dx = dx, dy = dy, s = s, r = r, glow = glow } end
local function hex(h) return { tonumber(h:sub(2, 3), 16) / 255, tonumber(h:sub(4, 5), 16) / 255, tonumber(h:sub(6, 7), 16) / 255 } end

local function scalar(keys, t)   -- { { t, v }, ... } linear
  if t <= keys[1][1] then return keys[1][2] end
  for i = 2, #keys do
    local b = keys[i]
    if t < b[1] then
      local a = keys[i - 1]
      return a[2] + (b[2] - a[2]) * (t - a[1]) / (b[1] - a[1])
    end
  end
  return keys[#keys][2]
end

-- The campfire on the hilltop at the forest's edge (the ending): the four heroes
-- on logs round a fire, the open side toward the sunrise. spec.beats say who
-- talks when, spec.shots frame it, spec.sun sets the sun's height over time.
function sets.campfire(spec, G)
  local MW, MH, FX, FY = 40, 34, 20, 22
  local tiles = {}
  for y = 1, MH do
    tiles[y] = {}
    for x = 1, MW do
      local dx, dy = x - FX, y - FY
      local h = (x * 73 + y * 151) % 97
      local t = "grass"
      if dy < -5 - (math.abs(dx) > 6 and 1 or 0) + ((x * 7) % 3 == 0 and 1 or 0) then t = "void"   -- the hill's crest
      elseif math.abs(dx) > 7 and dy > 0 and dy < 3 and h % 3 == 0 then t = "tree"
      elseif math.abs(dx) > 5 and h % 5 == 0 then t = "bush" end
      tiles[y][x] = t
    end
  end
  buildTerrain({ w = MW, h = MH, biome = "forest", tiles = tiles }, FX, FY, 14)
  set.focus = { FX, FY }
  set.sight = 9

  local log = function(len)
    return { L_("一", 0.05, hex "#4a2c18", 0, 0.04, 0.95 * len), L_("一", 0.08, hex "#7a4c2a", 0, 0, 0.9 * len),
      L_("◯", 0.1, hex "#c08a50", 0.4 * len, 0, 0.16) }
  end
  local GREY1, GREY2, GREY3 = hex "#5a5a5e", hex "#6e6e72", hex "#4a4a4e"
  local W1, W2 = hex "#5a3820", hex "#6b4226"
  local F1, F2, F3 = hex "#ff4a12", hex "#ff9a2e", hex "#ffe070"
  local function fireLay(k)
    return {
      L_("●", 0.02, GREY1, -0.34, 0.06, 0.24), L_("●", 0.02, GREY2, 0.34, 0.06, 0.24), L_("●", 0.02, GREY3, 0, 0.1, 0.26),
      L_("〆", 0.06, W1, -0.05, 0.02, 0.5), L_("ノ", 0.07, W2, 0.08, 0.02, 0.48),
      L_("火", 0.22 + 0.04 * k[1], F1, 0.02 * k[2], -0.02, 0.7 + 0.06 * k[1], math.rad(3 * k[2]), 1.6),
      L_("火", 0.40 + 0.05 * k[3], F2, -0.03 * k[3], -0.06, 0.48 + 0.05 * k[3], math.rad(-4 * k[1]), 1.8),
      L_("灬", 0.55 + 0.06 * k[2], F3, 0.02 * k[1], -0.1, 0.32 + 0.04 * k[2], 0, 2.2),
    }
  end
  local fire = newActor(fireLay { 0, 0, 0 }, FX, FY + 0.15, { phase = 0 })
  local fireLight = { FX, 0.9, FY, 7.5, 1.7, 0.85, 0.36 }
  set.lights = { fireLight }

  -- the hero who won wears what they finished with; the others their usual kit.
  -- The Mage, The Hook and the Monk sit across the fire from the camera, the other two either side
  local winner = G and G.p and G.p.hero or "warrior"
  local seats = { amazon = { FX - 1.55, FY + 0.2 }, mage = { FX - 0.55, FY - 1.15 }, hook = { FX + 0.85, FY - 1.05 },
    warrior = { FX + 1.55, FY + 0.25 }, monk = { FX + 0.15, FY - 1.55 } }
  local hero, order = {}, { "amazon", "mage", "hook", "warrior", "monk" }
  for i, id in ipairs(order) do
    local s = seats[id]
    local p = (id == winner and G and G.p) or GEAR0[id]
    hero[id] = newActor(heroLayers(p), s[1], s[2], { phase = ({ 0.4, 2.1, 3.1, 4.0, 5.2 })[i], face = -1 })
    if id ~= "mage" and id ~= "hook" and id ~= "monk" then newActor(log(0.85), s[1], s[2] + 0.3, { phase = 0 }) end   -- the fire screens the Mage
  end
  local embers = {}
  for i = 1, 7 do
    embers[i] = newActor({ L_("・", 0.1, i % 2 == 1 and hex "#ffb040" or hex "#ff7020", 0, 0, 0.16, 0, 1.6) }, FX, FY, { phase = i, shadow = false })
  end
  local talk = newActor({ L_("‥", 0.1, hex "#f4e4c8", 0, 0, 0.5, 0, 0) }, FX, FY, { phase = 0, shadow = false })

  local SUNX, SUNY = -1e3, -2e3
  local listenTo = { warrior = "mage", mage = "warrior", amazon = "mage", hook = "warrior", monk = "hook" }
  local sunDir = norm { -0.5, 0.03, -1 }
  local function target(tg)
    local a = tg[1]
    local x, y = FX, FY
    if hero[a] then x, y = hero[a].px, hero[a].py end
    return { x + (tg[2] or 0), tg[3] or 0.8, y + (tg[4] or 0) }
  end
  local function shotAt(t)
    local i = 1
    while spec.shots[i + 1] and t >= spec.shots[i + 1].t do i = i + 1 end
    return i
  end
  local lastShot

  local function faceFor(id, speaker)
    if speaker and speaker ~= id then return hero[speaker].px, hero[speaker].py end
    if speaker == id then return hero[listenTo[id]].px, hero[listenTo[id]].py end
    return SUNX, SUNY
  end

  return function(t, dt)
    -- the sun and the light it leaves
    local se = scalar(spec.sun, t)
    local k = math.max(0, math.min(1, (se + 0.06) / 0.12))
    local sd = norm { sunDir[1], se, sunDir[3] }
    set.sun, set.sunK, set.ambient = sd, k, { 0.16 + 0.34 * k, 0.15 + 0.17 * k, 0.26 + 0.08 * k }
    -- the camera: cuts between shots, a slow move within each
    local si = shotAt(t)
    local sh = spec.shots[si]
    local nx = spec.shots[si + 1]
    local u = (t - sh.t) / ((nx and nx.t or spec.length) - sh.t)
    u = math.max(0, math.min(1, u))
    if sh.ease then u = u * u * (3 - 2 * u) end
    local ta, tb = target(sh.a.tg), target(sh.b.tg)
    local c = {}
    for j = 1, 3 do c[j] = sh.a.c[j] + (sh.b.c[j] - sh.a.c[j]) * u end
    Stage.camera({ ta[1] + (tb[1] - ta[1]) * u, ta[2] + (tb[2] - ta[2]) * u, ta[3] + (tb[3] - ta[3]) * u }, c[1], c[2], c[3], sh.fov or 44)
    -- the fire
    local fl = { math.sin(t * 9.7), math.sin(t * 13.9 + 1), math.sin(t * 7.6 + 2) }
    fire:setLayers(fireLay(fl))
    fireLight[5], fireLight[6] = 1.7 + 0.26 * fl[1], 0.85 + 0.12 * fl[2]
    for i, e in ipairs(embers) do
      local w = (t / 3 + i / 7) % 1
      e.lift = 0.5 + w * 2.2
      e.px = FX + 0.25 * math.sin(w * 5 + i * 2) + w * 0.4 * (i % 2 == 1 and 1 or -1)
      e.py = FY
      e.scale = 1 - w * 0.8
      e.visible = w < 0.85
    end
    -- who is talking, and everyone's turn toward them (or the sunrise)
    local beat
    for _, b in ipairs(spec.beats) do if t >= b[1] and t < b[2] then beat = b end end
    local speaker = beat and beat[3]
    for oi, id in ipairs(order) do
      local h = hero[id]
      h:lookAt(faceFor(id, speaker))
      h:ease(dt)
      local lift, tilt = -0.02, 0
      if speaker == id then
        local env = math.min(1, (t - beat[1]) / 0.3, (beat[2] - t) / 0.3)
        lift = lift + env * 0.045 * math.abs(math.sin(t * 9.5 + oi)) * (0.6 + 0.4 * math.sin(t * 2.7))
        tilt = env * h.face * -(4 + 3 * math.sin(t * 1.9))
      elseif speaker then
        local nod = math.max(0, math.sin((t - beat[1]) * 2.6 + oi * 1.7)) ^ 6
        tilt = -h.face * 3 * nod
        lift = lift - 0.02 * nod
      end
      for _, lg in ipairs(spec.laughs or {}) do
        if lg[3] == id and t > lg[1] and t < lg[2] then lift = lift + (lg[4] or 0.06) * math.abs(math.sin((t - lg[1]) * 12)) end
      end
      h.lift, h.tilt = lift, tilt
    end
    talk.visible = false
    if speaker then
      local h = hero[speaker]
      local env = math.min(1, (t - beat[1]) / 0.4, (beat[2] - t) / 0.4)
      talk.visible = env > 0.05 and math.sin(t * 3.1) > -0.4   -- pauses between phrases
      talk.px, talk.py = h.px + 0.5 * h.faceT, h.py - 0.05
      talk.lift = 1.0 + 0.04 * math.sin(t * 6)
      talk.scale = env * (0.9 + 0.15 * math.abs(math.sin(t * 9.5)))
    end
    if si ~= lastShot then   -- a cut: the paper figures already face their way
      for _, id in ipairs(order) do local h = hero[id]; h:lookAt(faceFor(id, speaker)); h:snap() end
      lastShot = si
    end
  end
end
-- The turnaround (an art review, GD_CINE=turnaround): the four heroes standing
-- in a row in their usual kit, turning together: facing left, away to the left
-- (the back view), facing right, away to the right. spec.turns = { { t, dx, dy } }:
-- from t on, each looks toward its own position + (dx, dy).
function sets.turnaround(spec, G)
  local MW, MH, CX, CY = 20, 20, 10, 10
  local tiles = {}
  for y = 1, MH do tiles[y] = {} for x = 1, MW do tiles[y][x] = "grass" end end
  buildTerrain({ w = MW, h = MH, biome = "forest", tiles = tiles }, CX, CY, 8)
  set.focus, set.sight = { CX, CY }, 12
  set.lights = { { CX, 3, CY + 3, 12, 0.9, 0.75, 0.6 } }
  set.ambient, set.sunK = { 0.55, 0.45, 0.45 }, 1
  set.sun = norm { -0.5, 0.06, -1 }
  local heroes = {}
  for i, id in ipairs { "amazon", "mage", "hook", "warrior" } do
    heroes[i] = newActor(R.heroStack(GEAR0[id]), CX + (i - 2.5) * 1.6, CY, { phase = i })
  end
  local lastTurn
  return function(t, dt)
    Stage.camera({ CX, 0.75, CY }, spec.cam[1], spec.cam[2], spec.cam[3], 44)
    local turn = spec.turns[1]
    for _, tr in ipairs(spec.turns) do if t >= tr[1] then turn = tr end end
    for _, h in ipairs(heroes) do
      h:lookAt(h.px + turn[2], h.py + turn[3])
      if lastTurn == nil then h:snap() else h:ease(dt) end
    end
    lastTurn = turn
  end
end
Stage.sets = sets
Stage.PROPS = { "一", "◯", "●", "〆", "ノ", "火", "灬", "・", "‥" }   -- the campfire's own glyphs (checked by the self-test)

-- the self-test: the SDF atlas must match glyphs.lua (re-run tools/export_sdf.py
-- after tools/export_glyphs.py adds a glyph), and the props' glyphs must be in it
function Stage.check()
  local n = #(STK.glyphs.cjk or {}) + #(STK.glyphs.sym or {})
  local d = love.image.newImageData("fonts/glyphs-sdf.png")
  assert(d:getWidth() == COLS * CELL and d:getHeight() == math.ceil(n / COLS) * CELL,
    "fonts/glyphs-sdf.png is stale: run python3 tools/export_sdf.py")
  local have = {}
  for _, g in ipairs(STK.glyphs.cjk or {}) do have[g] = true end
  for _, g in ipairs(Stage.PROPS) do assert(have[g], "stage prop glyph missing from the designs: " .. g) end
end

-- CAMERA ---------------------------------------------------------------------------
function Stage.camera(target, pol, az, dist, fov)
  local s = set
  pol = math.max(0.001, pol)
  s.eye = { target[1] + dist * math.sin(pol) * math.sin(az), target[2] + dist * math.cos(pol), target[3] + dist * math.sin(pol) * math.cos(az) }
  s.target, s.fov = target, math.rad(fov or 44)
  local _, r = lookAt(s.eye, s.target)
  local rr = norm { r[1], 0, r[3] }
  s.right = rr
  s.toward = cross(rr, { 0, 1, 0 })   -- level, toward the camera
end

-- OPEN / UPDATE / CLOSE ----------------------------------------------------------------
-- spec: { set = "campfire", length, shots, beats, sun, ... } (anims.lua)
function Stage.open(spec, G)
  if not load() then return false end
  set = { actors = {}, lights = {}, ambient = { 0.3, 0.25, 0.3 }, sun = norm { -0.5, 0.05, -1 }, sunK = 1, time = 0,
    right = { 1, 0, 0 }, toward = { 0, 0, 1 }, focus = { 0, 0 }, sight = 9 }
  set.update = sets[spec.set](spec, G)
  set.update(0, 0)
  Stage.active = true
  return true
end
function Stage.update(t, dt)
  if not Stage.active then return end
  set.time = t
  set.update(t, dt)
end
function Stage.time() return set and set.time end
function Stage.close()
  Stage.active = false
  set = nil
  if terrainMesh then terrainMesh:release(); terrainMesh = nil end
end

-- DRAW -------------------------------------------------------------------------------
local function canvases(w, h)
  if cv.w == w and cv.h == h then return end
  for _, c in pairs(cv) do if type(c) == "userdata" then c:release() end end
  local fmts = love.graphics.getCanvasFormats()
  local hdr = fmts.rgba16f and "rgba16f" or "normal"
  local msaa = math.min(4, love.graphics.getSystemLimits().canvasmsaa or 0)
  cv = { w = w, h = h }
  cv.scene = love.graphics.newCanvas(w, h, { format = hdr, msaa = msaa > 1 and msaa or nil })
  cv.bw, cv.bh = math.max(1, math.floor(w / 4)), math.max(1, math.floor(h / 4))
  cv.b1 = love.graphics.newCanvas(cv.bw, cv.bh, { format = hdr })
  cv.b2 = love.graphics.newCanvas(cv.bw, cv.bh, { format = hdr })
  for _, c in ipairs { cv.scene, cv.b1, cv.b2 } do c:setFilter("linear", "linear") end
end

-- draw the stage over the whole window; bright = the grade's fade (1 = full)
function Stage.draw(bright)
  if not Stage.active or not set.eye then return end
  local lg = love.graphics
  local w, h = lg.getPixelDimensions()
  -- render at most about 1920 px wide: plenty for the soft dusk, cheaper on big phones
  local k = math.min(1, 1920 / w)
  local rw, rh = math.floor(w * k), math.floor(h * k)
  canvases(rw, rh)
  local aspect = rw / rh
  -- squarer screens keep the 16:9 width of view (taller, not narrower)
  local fovy = set.fov
  if aspect < 16 / 9 then fovy = 2 * math.atan(math.tan(fovy / 2) * (16 / 9) / aspect) end
  local view = lookAt(set.eye, set.target)
  local proj = perspective(fovy, aspect, 0.1, 300)
  local vp = mmul(proj, view)
  -- LÖVE canvases are y-down: flip clip-space y so the picture is the right way up
  local flip = { { 1, 0, 0, 0 }, { 0, -1, 0, 0 }, { 0, 0, 1, 0 }, { 0, 0, 0, 1 } }
  local vpc = mmul(flip, vp)

  -- actors, back to front
  local e = set.eye
  table.sort(set.actors, function(a, b) return (a.px - e[1]) ^ 2 + (a.py - e[3]) ^ 2 > (b.px - e[1]) ^ 2 + (b.py - e[3]) ^ 2 end)
  local v = {}
  for _, a in ipairs(set.actors) do a:push(v, set.time) end
  local nv = math.min(#v, ACTOR_MAX)
  if nv > 0 then actorMesh:setVertices(v, 1, nv); actorMesh:setDrawRange(1, nv) end

  lg.push("all")
  lg.origin()
  lg.setCanvas({ cv.scene, depth = true })
  lg.clear(0, 0, 0, 1, true, 1)
  -- sky
  lg.setDepthMode("always", false)
  lg.setShader(skyShader)
  skyShader:send("uInv", inverse(vp))
  skyShader:send("uEye", e)
  skyShader:send("uSize", { rw, rh })
  skyShader:send("uFlip", -1)
  skyShader:send("uSun", set.sun)
  skyShader:send("uK", set.sunK)
  skyShader:send("uTime", set.time)
  lg.rectangle("fill", 0, 0, rw, rh)
  -- ground and figures
  lg.setShader(shader)
  shader:send("uVP", vpc)
  shader:send("uFocus", { set.focus[1], 0, set.focus[2] })
  shader:send("uSight", set.sight)
  shader:send("uAmbient", set.ambient)
  local L, LC = {}, {}
  for i = 1, NL do
    local l = set.lights[i]
    if l then L[i], LC[i] = { l[1], l[2], l[3], l[4] }, { l[5], l[6], l[7] }
    else L[i], LC[i] = { 0, -99, 0, 0.01 }, { 0, 0, 0 } end
  end
  shader:send("uL", unpack(L))
  shader:send("uLC", unpack(LC))
  lg.setDepthMode("lequal", true)
  lg.setColor(1, 1, 1, 1)
  if terrainMesh then lg.draw(terrainMesh) end
  if nv > 0 then lg.draw(actorMesh) end
  lg.setDepthMode()
  lg.setShader()
  -- bloom: the bright parts, blurred at quarter size
  lg.setCanvas(cv.b1)
  lg.clear(0, 0, 0, 1)
  lg.setShader(brightShader)
  lg.draw(cv.scene, 0, 0, 0, cv.bw / rw, cv.bh / rh)
  lg.setShader(blurShader)
  lg.setBlendMode("replace", "premultiplied")
  for _, step in ipairs { 1, 2, 3.5 } do
    blurShader:send("dir", { step / cv.bw, 0 })
    lg.setCanvas(cv.b2); lg.draw(cv.b1)
    blurShader:send("dir", { 0, step / cv.bh })
    lg.setCanvas(cv.b1); lg.draw(cv.b2)
  end
  lg.setBlendMode("alpha")
  lg.pop()
  -- to the screen
  lg.push("all")
  lg.origin()
  lg.setShader(outShader)
  outShader:send("uBloom", cv.b1)
  outShader:send("uBloomK", 0.6)
  outShader:send("uBright", bright or 1)
  lg.setColor(1, 1, 1, 1)
  local sw, sh = lg.getDimensions()
  lg.draw(cv.scene, 0, 0, 0, sw / rw, sh / rh)
  lg.pop()
end

return Stage
