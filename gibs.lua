-- Kill-cam gibs: a slain monster comes apart into its own stacked-glyph layers
-- (thick paper chunks that spin, bounce and settle), a spray of red glyph
-- debris that can leave splats on the floor, and a slow red mist. Everything is
-- pushed into render.lua's particle list, so it runs on the world clock and
-- slows with bullet time. Purely visual: never touches game state.
local D = require "data"
local GL = D.G

local Gibs = {}

-- dark clotted red .. bright arterial red
local RAMP = { { 0.35, 0.0, 0.02 }, { 0.55, 0.02, 0.04 }, { 0.75, 0.06, 0.06 }, { 0.95, 0.12, 0.08 } }
local DEBRIS = { "*", ",", "'", ".", ";", "%", "o", ":", GL.DOTS, GL.RUBBLE }
local SPLAT = { "*", ".", ",", GL.DOTS, "o", ";" }
local SPLAT_COL = { 0.42, 0.02, 0.04 }
local function lerp3(a, b, t) return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t } end
local function red(u)
  local f = u * (#RAMP - 1)
  local i = math.min(#RAMP - 1, math.floor(f))
  return lerp3(RAMP[i + 1], RAMP[i + 2], f - i)
end

-- v = { id, g, col, x, y, boss }  (a proxy from cine.lua)
-- o = { style = "burst"|"spiral"|"upward", dx, dy = strike direction, power, rng, prewarm }
function Gibs.burst(R, v, o)
  local rng = o.rng
  local rf = function(a, b) return a + (b - a) * rng:random() end
  local power = (o.power or 1) * (v.boss and 1.6 or 1)
  local style = o.style or "burst"
  local dl = math.sqrt((o.dx or 1) ^ 2 + (o.dy or 0) ^ 2)
  local fx, fy = (o.dx or 1) / dl, (o.dy or 0) / dl
  local ang0 = math.atan2(fy, fx)
  local up = style == "upward"
  local made = {}
  local function add(q) made[#made + 1] = R.addPart(q) end

  -- 1. chunks: the monster's own layers, thick and spinning
  local lay = R.detailed and R.STK.mon[v.id]
  local zoom = 1.4 * ((R.STK.monZoom or {})[v.id] or 1)
  if lay then
    for i, L in ipairs(lay) do
      local lx, ly = (L.dx or 0) * zoom, (L.dy or 0) * zoom
      local ll = math.sqrt(lx * lx + ly * ly)
      local rx, ry
      if ll > 0.05 then rx, ry = lx / ll, ly / ll else local a = rf(0, 6.283); rx, ry = math.cos(a), math.sin(a) end
      local sp = rf(1.5, 3.6) * (0.8 + 0.4 * power)
      local push = rf(1.5, 4.0)
      local vx, vy = rx * sp + fx * push, ry * sp + fy * push
      if style == "spiral" then vx, vy = vx - ry * 4.5, vy + rx * 4.5 end
      add { g = L.g, col = L.c, x = v.x + lx, y = v.y + ly, z = 0.1 + (L.z or 0),
        vx = vx, vy = vy, vz = up and rf(8, 13) or (2 + (L.z or 0) * 3 + rf(0, 2)),
        grav = up and 9 or 12, bounce = 0.35, rot = L.r or 0, spin = rf(-9, 9), flip = L.flip,
        scale = (L.s or 1) * zoom, th = math.min(0.26, 0.08 + (L.s or 1) * zoom * 0.12),
        glow = L.glow, life = 2.8, max = 2.8, fadeT = 0.7, sh = 0.35, gib = true }
    end
  else
    add { g = v.g, col = v.col, x = v.x, y = v.y, z = 0.5, vx = fx * 3, vy = fy * 3, vz = up and 10 or 5,
      grav = 12, bounce = 0.35, spin = rf(-8, 8), scale = 1.1, th = 0.2, life = 2.6, max = 2.6, fadeT = 0.7, gib = true }
  end

  -- 2. red debris: mostly a cone along the blow, the rest all round
  local n = math.floor(70 * power)
  for i = 1, n do
    local a = (i % 10 < 7) and (ang0 + rf(-1.2, 1.2)) or rf(0, 6.283)
    local sp = rf(2, 7) * (0.8 + 0.3 * power)
    if style == "spiral" then sp = sp * 0.8 end
    local vx, vy = math.cos(a) * sp, math.sin(a) * sp
    if style == "spiral" then vx, vy = vx - math.sin(a) * 5, vy + math.cos(a) * 5 end
    local life = rf(1.4, 2.3)
    add { g = DEBRIS[rng:random(#DEBRIS)], col = red(rng:random()), x = v.x + rf(-0.2, 0.2), y = v.y + rf(-0.2, 0.2),
      z = rf(0.2, 0.8), vx = vx, vy = vy, vz = up and rf(6, 13) or rf(1.5, 7), grav = up and 10 or 13, bounce = 0.25,
      rot = rf(0, 6.28), spin = rf(-12, 12), scale = rf(0.4, 0.9), glow = rng:random() < 0.12 and 0.5 or 0,
      life = life, max = life, fadeT = 0.5, splat = 0.3, splatG = SPLAT[rng:random(#SPLAT)], splatCol = SPLAT_COL, gib = true }
  end

  -- 3. blood mist: soft swelling red haze around the burst
  for _ = 1, math.floor(7 * power) do
    local a = rf(0, 6.283)
    add { g = "cjk:●", col = red(rf(0.3, 0.8)), x = v.x + math.cos(a) * 0.3, y = v.y + math.sin(a) * 0.3, z = rf(0.3, 0.9),
      vx = math.cos(a) * 0.6 + fx * 0.8, vy = math.sin(a) * 0.6 + fy * 0.8, vz = 0.3, grav = 0, floor = 0.1,
      scale = rf(0.6, 1.0), grow = 0.7, alpha = 0.13, glow = 0.15, life = 1.8, max = 1.8, fadeT = 1.2, gib = true }
  end

  -- the burst can start already open (the frozen explosion of the impact frame)
  if o.prewarm then
    for _, q in ipairs(made) do
      q.x, q.y, q.z = q.x + q.vx * o.prewarm, q.y + q.vy * o.prewarm, q.z + q.vz * o.prewarm
      q.vz = q.vz - q.grav * o.prewarm
    end
  end
end

-- Radial speed lines around an impact (the impact frame): frozen with the world.
function Gibs.lines(R, x, y, rng)
  local rf = function(a, b) return a + (b - a) * rng:random() end
  for i = 1, 24 do
    local a = (i / 24) * 6.283 + rf(-0.08, 0.08)
    local r = rf(1.3, 2.4)
    R.addPart { g = "-", col = i % 3 == 0 and { 0.95, 0.15, 0.1 } or { 0.98, 0.94, 0.86 }, x = x + math.cos(a) * r, y = y + math.sin(a) * r,
      z = 0.25, vx = math.cos(a) * 3, vy = math.sin(a) * 3, vz = 0, grav = 0, rot = a, scale = rf(1.6, 2.6),
      glow = 0.9, life = 0.16, max = 0.16, fadeT = 0.08, gib = true }
  end
end

-- Flames for the oil flask's kill (they light the scene: R.LIGHT.fire).
function Gibs.flames(R, x, y, rng)
  local rf = function(a, b) return a + (b - a) * rng:random() end
  R.addPart { x = x, y = y, z = 0, vx = 0, vy = 0, vz = 0, grav = 0, life = 2.2, max = 2.2, fadeT = 1.2,
    light = R.LIGHT.fire, lightOnly = true }
  for _ = 1, 26 do
    local a = rf(0, 6.283)
    local sp = rf(0.5, 3)
    R.addPart { g = GL.FLAME, col = rng:random() < 0.5 and D.C.ember or D.C.yellow, x = x, y = y, z = rf(0.2, 0.6),
      vx = math.cos(a) * sp, vy = math.sin(a) * sp, vz = rf(1, 4), grav = -1, scale = rf(0.6, 1.1), glow = 1,
      life = rf(0.8, 1.4), max = 1.4, fadeT = 0.6, gib = true }
  end
end

-- The hero's death (anims.lua death cams): blood, never gore. No body chunks:
-- only droplets sprayed along the blow, a thin red mist, and floor splats.
-- o = { dx, dy (blow direction), power, spread (cone half-angle), arc (spurt
-- height), rng }
local DROPS = { ",", "'", ".", ".", "*", ";" }
function Gibs.bleed(R, x, y, o)
  local rng = o.rng
  local rf = function(a, b) return a + (b - a) * rng:random() end
  local power, spread = o.power or 1, o.spread or 0.7
  local dl = math.sqrt((o.dx or 1) ^ 2 + (o.dy or 0) ^ 2)
  local ang0 = math.atan2((o.dy or 0) / dl, (o.dx or 1) / dl)
  for i = 1, math.floor(38 * power) do
    local a = ang0 + rf(-spread, spread)
    local sp = rf(1.2, 4.2) * power
    local life = rf(1.2, 2.0)
    R.addPart { g = DROPS[rng:random(#DROPS)], col = red(rf(0.2, 1)), x = x + rf(-0.1, 0.1), y = y + rf(-0.1, 0.1),
      z = rf(0.7, 1.1), vx = math.cos(a) * sp, vy = math.sin(a) * sp, vz = rf(1, 4) * (o.arc or 1), grav = 12, bounce = 0.1,
      rot = a, spin = rf(-4, 4), scale = rf(0.3, 0.6), life = life, max = life, fadeT = 0.4,
      splat = 0.45, splatG = SPLAT[rng:random(#SPLAT)], splatCol = SPLAT_COL, gib = true }
  end
  for _ = 1, math.floor(4 * power) do
    local a = ang0 + rf(-spread, spread)
    R.addPart { g = "cjk:●", col = red(rf(0.4, 0.8)), x = x + math.cos(a) * 0.25, y = y + math.sin(a) * 0.25, z = rf(0.7, 1.0),
      vx = math.cos(a) * 0.7, vy = math.sin(a) * 0.7, vz = 0.2, grav = 0, floor = 0.1,
      scale = rf(0.4, 0.7), grow = 0.6, alpha = 0.12, glow = 0.1, life = 1.6, max = 1.6, fadeT = 1.1, gib = true }
  end
end

-- A dark pool that spreads slowly under the fallen hero (world clock), a few
-- overlapping blots so its edge is uneven. It lasts under the end screen.
function Gibs.pool(R, x, y, o)
  local rng = o.rng
  local rf = function(a, b) return a + (b - a) * rng:random() end
  local size = o.size or 1
  for i = 1, 5 do
    local a, r = rf(0, 6.283), i == 1 and 0 or rf(0.1, 0.32) * size
    R.addPart { g = "cjk:●", col = i == 1 and { 0.36, 0.01, 0.03 } or { 0.45, 0.02, 0.04 },
      x = x + math.cos(a) * r, y = y + math.sin(a) * r, z = 0.012 + i * 0.001, vx = 0, vy = 0, vz = 0, grav = 0, floor = 0,
      scale = 0.15, grow = rf(0.35, 0.55) * size, maxScale = rf(0.9, 1.35) * size, alpha = 0.85,
      life = 90, max = 90, fadeT = 2, gib = true }
  end
end

-- THE GROUND COMES UP (the grapple drag) ------------------------------------
-- The palette of torn ground for a floor tile: { soil colours, top (turf or
-- crust) colours, turf = true when green tufts fly too }.
local SOIL = {
  earth = { soil = { { 0.42, 0.27, 0.14 }, { 0.55, 0.36, 0.18 }, { 0.33, 0.21, 0.11 } }, top = { { 0.36, 0.58, 0.40 }, { 0.24, 0.42, 0.28 } }, turf = true },
  sand = { soil = { { 0.86, 0.72, 0.46 }, { 0.62, 0.50, 0.30 }, { 0.74, 0.60, 0.36 } }, top = { { 0.92, 0.82, 0.58 } } },
  stone = { soil = { { 0.40, 0.40, 0.42 }, { 0.56, 0.56, 0.57 }, { 0.30, 0.30, 0.32 } }, top = { { 0.62, 0.60, 0.55 } } },
}
SOIL.dirt = { soil = SOIL.earth.soil, top = { { 0.36, 0.25, 0.15 } } }   -- a cave floor: earth with no turf
function Gibs.soil(tileId, biome)
  local t, b = tileId or "", biome or ""
  if t:find("sand") or t:find("beach") or t:find("dune") or b == "desert" or b == "sandcave" then return SOIL.sand end
  if b == "forest" then return SOIL.earth end
  if b == "cave" then return SOIL.dirt end
  return SOIL.stone   -- ruins, crypts, vaults, tombs: flagstones crack and lift
end
-- One heave of ground at (x, y) as something is dragged through it along
-- (dx, dy): clods and plates of earth burst up out of the ground and tumble
-- off to either side and ahead, turf flies on grass, dust rolls, and a torn
-- furrow is left behind (floor decals). o = { dx, dy, soil (Gibs.soil), power, rng }
function Gibs.heave(R, x, y, o)
  local rng = o.rng
  local rf = function(a, b) return a + (b - a) * rng:random() end
  local pal, power = o.soil or SOIL.earth, o.power or 1
  local dl = math.max(1e-6, math.sqrt(o.dx * o.dx + o.dy * o.dy))
  local fx, fy = o.dx / dl, o.dy / dl   -- the way it is dragged (toward the hero)
  local px, py = -fy, fx                -- across it
  local function soil() return pal.soil[rng:random(#pal.soil)] end
  -- the ground buckles: thick slabs either side of the furrow push up out of
  -- the floor, tip, and sink back (they barely travel, so they read as ground)
  for _, sd in ipairs { -1, 1 } do
    if rng:random() < 0.75 then
      local a = rf(0.3, 0.5) * sd
      R.addPart { g = rng:random() < 0.5 and GL.BLOCK or "cjk:■", col = soil(), x = x + px * a, y = y + py * a, z = 0,
        vx = px * sd * rf(0.1, 0.4), vy = py * sd * rf(0.1, 0.4), vz = rf(2.2, 3.2) * power, grav = 8, bounce = 0,
        rot = math.atan2(fy, fx) + rf(-0.3, 0.3), spin = rf(-1.5, 1.5), scale = rf(0.32, 0.5),
        th = rf(0.14, 0.24), life = 0.8, max = 0.8, fadeT = 0.3, sh = 0.45, gib = true }
    end
  end
  -- plates of ground that break and lift (extruded, so they read as slabs of earth)
  for _ = 1, math.floor(1.2 * power + rng:random()) do
    local sd = rng:random() < 0.5 and -1 or 1
    local a = rf(0.25, 0.55) * sd
    R.addPart { g = rng:random() < 0.6 and GL.SLAB or "cjk:■", col = soil(), x = x + px * a + fx * 0.25, y = y + py * a + fy * 0.25, z = 0,
      vx = px * sd * rf(0.6, 1.6) + fx * rf(0.4, 1.4), vy = py * sd * rf(0.6, 1.6) + fy * rf(0.4, 1.4), vz = rf(3.2, 5.5) * power,
      grav = 13, bounce = 0.3, rot = math.atan2(fy, fx) + rf(-0.5, 0.5), spin = rf(-6, 6), scale = rf(0.32, 0.55),
      th = rf(0.08, 0.16), life = 1.3, max = 1.3, fadeT = 0.45, sh = 0.35, gib = true }
  end
  -- clods and grit
  for _ = 1, math.floor(5 * power) do
    local sd = rng:random() < 0.5 and -1 or 1
    R.addPart { g = DEBRIS[rng:random(#DEBRIS)], col = soil(), x = x + px * rf(-0.4, 0.4), y = y + py * rf(-0.4, 0.4), z = rf(0, 0.15),
      vx = px * sd * rf(0.5, 2.6) + fx * rf(0, 2), vy = py * sd * rf(0.5, 2.6) + fy * rf(0, 2), vz = rf(2.5, 6.5) * power,
      grav = 14, bounce = 0.25, rot = rf(0, 6.28), spin = rf(-12, 12), scale = rf(0.25, 0.55),
      life = rf(0.8, 1.3), max = 1.3, fadeT = 0.35, splat = 0.15, splatCol = pal.soil[3], gib = true }
  end
  -- turf (grass) or crust thrown off the top
  for _ = 1, math.floor((pal.turf and 3 or 1) * power) do
    R.addPart { g = pal.turf and GL.TUFT or ",", col = pal.top[rng:random(#pal.top)], x = x + px * rf(-0.3, 0.3), y = y + py * rf(-0.3, 0.3), z = 0.1,
      vx = px * rf(-2, 2) + fx * rf(0.5, 2), vy = py * rf(-2, 2) + fy * rf(0.5, 2), vz = rf(4, 7) * power,
      grav = 12, bounce = 0.2, rot = rf(0, 6.28), spin = rf(-10, 10), scale = rf(0.4, 0.7),
      life = 1.1, max = 1.1, fadeT = 0.4, gib = true }
  end
  -- dust rolling off the furrow
  for _ = 1, 2 do
    R.addPart { g = "cjk:●", col = pal.soil[2], x = x + px * rf(-0.3, 0.3), y = y + py * rf(-0.3, 0.3), z = rf(0.05, 0.3),
      vx = px * rf(-0.8, 0.8) - fx * 0.3, vy = py * rf(-0.8, 0.8) - fy * 0.3, vz = 0.35, grav = 0, floor = 0.05,
      scale = rf(0.45, 0.8), grow = 0.9, alpha = 0.16, life = 1.2, max = 1.2, fadeT = 0.9, gib = true }
  end
  -- the torn furrow: dark broken ground left in its wake
  R.addDecal(x + px * rf(-0.08, 0.08), y + py * rf(-0.08, 0.08), rng:random() < 0.5 and GL.RUBBLE or "=", pal.soil[3], rf(0.5, 0.7), math.atan2(fy, fx))
end
-- The heave where the dragged foe slams to a stop: a ring of ground bursts up.
function Gibs.slam(R, x, y, o)
  for k = 0, 4 do
    local a = k / 5 * 6.283 + o.rng:random() * 0.6
    Gibs.heave(R, x + math.cos(a) * 0.35, y + math.sin(a) * 0.35, { dx = math.cos(a), dy = math.sin(a), soil = o.soil, power = 0.6, rng = o.rng })
  end
end

-- LIGHT EFFECTS (the level-up and gilded-chest cinematics) -------------------
local WHITE, PALE, GOLDEN = { 1, 1, 1 }, { 1, 0.96, 0.82 }, { 1, 0.82, 0.36 }
local FLOURISH = { "*", "+", "'", ".", "cjk:◇", "cjk:※", "cjk:・", "*" }
-- A ring of light that ripples out over the ground from (x, y).
-- o = { rng, speed (tiles/s), life, col, n, z, scale, alpha, glow, delay (s, world time), sparkCol }
function Gibs.ripple(R, x, y, o)
  local rng = o.rng
  local al = o.alpha or 0.42   -- faint: the rings wash over the ground, they do not cover it
  local n, sp, life = o.n or 44, o.speed or 5.5, o.life or 0.75
  local off = rng:random() * 6.283
  for i = 1, n do
    local a = off + (i / n) * 6.283
    local c, s = math.cos(a), math.sin(a)
    R.addPart { g = "-", col = o.col or PALE, x = x + c * 0.25, y = y + s * 0.25, z = o.z or 0.12,
      vx = c * sp, vy = s * sp, vz = 0, grav = 0, rot = a + 1.5708, scale = o.scale or 1.5, grow = 2.2,
      glow = o.glow or 0.7, alpha = al, life = life, max = life, fadeT = life * 0.7, gib = true, delay = o.delay }
    if i % 4 == 0 then   -- a few sparks ride the ring
      R.addPart { g = "*", col = o.sparkCol or WHITE, delay = o.delay, x = x + c * 0.3, y = y + s * 0.3, z = (o.z or 0.12) + 0.1,
        vx = c * sp * 0.92, vy = s * sp * 0.92, vz = 0.5, grav = 0.6, spin = 5, scale = 0.45,
        glow = 0.9, alpha = math.min(1, al * 1.5), life = life * 0.9, max = life, fadeT = life * 0.6, gib = true }
    end
  end
end
-- One white flourish winding up round a floating figure: ph = where on the
-- circle it starts (the caller turns it, so successive ones draw a helix).
function Gibs.flourish(R, x, y, o)
  local rng = o.rng
  local rf = function(a, b) return a + (b - a) * rng:random() end
  local a, r = o.ph or rf(0, 6.283), rf(0.42, 0.7)
  local c, s = math.cos(a), math.sin(a)
  local life = rf(0.7, 1.1)
  R.addPart { g = FLOURISH[rng:random(#FLOURISH)], col = o.col or (rng:random() < 0.75 and WHITE or PALE), alpha = o.alpha,
    x = x + c * r, y = y + s * r, z = (o.z or 0) + rf(0.05, 0.5),
    vx = -s * 0.9 - c * 0.15, vy = c * 0.9 - s * 0.15, vz = rf(1.0, 1.7), grav = -0.3, spin = rf(-4, 4), rot = rf(0, 6.283),
    scale = rf(0.35, 0.7), glow = 1.2, life = life, max = life, fadeT = life * 0.55, gib = true }
end
-- Gold light spilling up out of an opened chest. o = { rng, n, power, col, z }
function Gibs.sparkle(R, x, y, o)
  local rng = o.rng
  local rf = function(a, b) return a + (b - a) * rng:random() end
  local pw = o.power or 1
  for _ = 1, o.n or 26 do
    local a, sp = rf(0, 6.283), rf(0.15, 1.1) * pw
    local life = rf(0.5, 1.0)
    R.addPart { g = FLOURISH[rng:random(4)], col = rng:random() < 0.3 and WHITE or (o.col or GOLDEN),
      x = x + math.cos(a) * 0.15, y = y + math.sin(a) * 0.15, z = o.z or 0.55,
      vx = math.cos(a) * sp, vy = math.sin(a) * sp, vz = rf(1.2, 2.6) * pw, grav = 2.2, spin = rf(-6, 6),
      scale = rf(0.3, 0.6), glow = 1.2, life = life, max = life, fadeT = life * 0.5, gib = true }
  end
end

return Gibs
