-- 3D glyph renderer: every tile, creature and particle is a stack of text
-- glyphs placed in 3D space and projected through a top-down perspective camera.
local D = require "data"
local Tilt = require "tilt"
local STK = require "glyphs"  -- stacked-glyph designs (tools/glyph_designs.py)

local Gen = require "gen"
local Game = require "game"
local C, GL, BG = D.C, D.G, D.BG
local bxor = bit.bxor

local R = {}
R.STK = STK
R.W, R.H = 640, 360         -- internal resolution; grows to match the window's shape (see R.fit)
R.MINW, R.MINH = 640, 360    -- the canvas is never smaller than this
R.smooth = false             -- true on phones: scale to fit exactly instead of whole-pixel steps
-- Window units per density-independent px. LÖVE is always high-dpi on Android
-- and iOS, so window units are dp there, and a desktop px is about a dp. The
-- GD_DP test hook simulates a phone's density on desktop (GD_WIN=2316x904
-- GD_DP=2.625: a folded Galaxy Fold at full resolution).
R.DP = tonumber(os.getenv("GD_DP") or "") or 1
local TS = 20               -- ground tile pitch in px
local CAMH = 9              -- camera height in tiles
local CELL, PITCH = 8, 10
-- Cinematic camera rig (cine.lua): nil in normal play. When set, drawWorld looks
-- at rig.x/y from height rig.h with focal length rig.zoom (multiplies TS), an
-- off-axis lean (rig.lx/ly, the angled papercraft view) and a screen roll. camH
-- and tsz are what put() projects with: CAMH and TS except while a rig is active.
R.rig = nil
local camH, tsz = CAMH, TS
-- World colour grade (cine.lua): sat drains colour, keepRed keeps reds at full
-- saturation, invert flips the world to pale ink (the impact frame), bright
-- scales. Applied per glyph in put(), so it costs no extra GPU pass.
R.grade = { sat = 1, keepRed = 0, invert = 0, bright = 1 }
R.solid = false             -- extrude actor layers (cinematic close-ups)
R.proxies = {}              -- cinematic-only actors: a dead monster still on film
R.heroPose = nil            -- cinematic pose for the hero (replaces the lunge)
R.corpse = nil              -- the fallen hero's last pose, kept after the death cinematic
R.hideItems = nil           -- tile index -> true: loot hidden until a gib reveals it
R.cineChest = nil           -- { x, y, open, alpha, col, glow }: a chest still on film, its lid lifting (A.chest)
R.cineProj = nil            -- a projectile the kill cam rides: { g, col, x, y, z, rot, glow }
R.hideMons = nil            -- monster -> true: not drawn (a cinematic stand-in is shown instead, the grapple drag)
R.floatDelay = nil          -- seconds: new floating numbers wait this long (until the filmed strike lands)
R.rope = nil                -- { x1, y1, z1, x2, y2, z2, col }: a taut line (the grapple's rope)
R.hole = nil                -- { x, y }: the climb down: the hero is cut at this hole's rim (cine.lua "hole" cue)
local MAX_SLICES = 14

R.cam = { x = 0, y = 0 }
-- Camera zoom: a pure 2D magnification of the projected world (perspective and
-- the tilt lean are unchanged). R.zoom is the live value; the Zoom setting
-- (cfg.zoom) is where it rests. ZTS is the zoomed tile pitch used by put().
R.zoom = 1
R.beatZoom = 1   -- the rhythm's camera bump on each beat (main.lua sets it from rhythm.lua)
local ZTS = TS
-- Tilt parallax: tipping the phone slides the eye up to LEAN tiles, so tall
-- glyph stacks lean the other way, like looking into the screen from an angle.
-- Ground level (z = 0) never moves, so tap-to-move picking is unaffected.
local LEAN = 1.2            -- most the eye can slide, in tiles
local TILT_GAIN = 2.4       -- tiles per unit of tilt (0.5 is about 30 degrees)
R.lean = { x = 0, y = 0 }
R.day = 1                   -- smoothed daylight, 0 night .. 1 day (see Game.daylight)
local DAY_BG = { 0.165, 0.165, 0.17 }  -- the original charcoal: daytime haze colour
local fade = 0              -- how far put() washes a glyph toward grey (daytime distance); negative = more saturated
local bgk = 1               -- how much of the background colour put() blends from (0 = from black)
-- Daytime focus: within NEAR_R tiles of the player the background drops toward
-- black and the world gets brighter and more saturated, fading out with distance.
local NEAR_R = 9
local pool                  -- radial gradient image for the dark pool under the player
local litPool               -- radial gradient image for the pool of light under a moving light
-- MOVING LIGHTS (render only, never game state): the Mage's bolt, the oil
-- flask, fire and fireballs carry q.light = { r = radius in tiles, p = power
-- 0..1, c = colour, flick = fire flicker 0..1 }. Each frame drawWorld gathers
-- them; put() brightens every glyph inside a light and tints it toward the
-- light's colour (the same falloff as the game's torches), and a soft additive
-- pool lights the floor between the glyphs, like a carried lamp.
local lights, nLights = {}, 0
local drawBolt
local MAX_LIGHTS = 12

-- Footstep ripples: a faint ring that runs out from each step across the ground,
-- barely lifting floor brightness and saturation. Crosses the screen in ~0.5 s.
local ripples = {}
local RIP_SPEED, RIP_WIDTH, RIP_LIFE = 40, 1.1, 0.55  -- tiles/s, ring half-width in tiles, seconds
local RIP_SAT, RIP_GLOW, RIP_MAX = 0.3, 0.14, 0.6     -- saturation boost, brightness lift, cap on overlap
local rip = 0               -- ripple amount for the tile being drawn (read by drawFloor)
function R.ripple(x, y, strength) ripples[#ripples + 1] = { x = x, y = y, t = 0, s = strength or 1 } end

-- Wind: smooth fronts roll across outdoor maps from one direction (picked per
-- map). windAt gives 0 (calm) .. 1 (gust) at a tile. Tree tops bend downwind the
-- most and their leaves flutter; grass and bushes sway a little. Underground
-- maps (not D.outdoor) have no wind.
R.windDir = { x = 0.89, y = 0.45 }
local WIND_SPEED, WIND_K = 0.9, 0.28     -- radians/s, radians per tile: fronts ~22 tiles apart, moving ~3 tiles/s
local WIND_TOP = 2.35                    -- layer height that gets the full lean (the top of a tree canopy)
local TREE_SWAY, GRASS_SWAY = 0.15, 0.045 -- tiles of lean at full gust
local function windAt(x, y)
  local d, tm = R.windDir, R.time
  local along, cross = x * d.x + y * d.y, y * d.x - x * d.y
  -- the fronts bend slowly along their length so they never look ruler-straight
  local w = 0.5 + 0.5 * math.sin(along * WIND_K - tm * WIND_SPEED + math.sin(cross * 0.17 + tm * 0.11) * 0.9)
  w = w * w * (3 - 2 * w)
  local spell = 0.55 + 0.45 * math.sin(along * 0.06 - tm * 0.19 + 1.7)  -- gusty and calm spells
  return w * spell
end
R.windAt = windAt
local windNow = 0           -- wind at the tile being drawn (0 under ground)
local windMap               -- map the wind direction was picked for

-- player settings (main.lua Settings menu); 0.5 on the two enemy sliders = the default look
local cfg = { tilt = 2.0, contrast = 0.5, saturation = 0.5, zoom = 1.25 }
-- phone tilt as -1..1 per axis (0 with no sensor or the Tilt setting at 0), for UI
-- such as the codex card; follows the same smoothing as the world's lean
function R.tiltNorm()
  local m = LEAN * (cfg and cfg.tilt or 0)
  if m <= 0 then return 0, 0 end
  return math.max(-1, math.min(1, R.lean.x / m)), math.max(-1, math.min(1, R.lean.y / m))
end
local envSat, envMul = 1, 1         -- environment saturation / brightness, derived from cfg
local enemySat, enemyGlow, enemyMinB = 1.3, 1, 0.8
local vividCache = {}
function R.setConfig(c)
  for k, v in pairs(c) do cfg[k] = v end
  local ct, sa = cfg.contrast, cfg.saturation
  -- contrast: low = enemies blend in (no outline/glow); high = brighter enemies, darker world
  enemyGlow = math.min(1, ct * 2)
  enemyMinB = 0.5 + 0.5 * math.min(1, ct * 1.6)
  envMul = 1.1 - 0.2 * ct
  if ct > 0.5 then envMul = 1.0 - (ct - 0.5) * 0.7 end   -- 1.0 at default, 0.65 at max
  -- saturation: right = vivid enemies in a muted world, left = the reverse
  enemySat = 0.6 + 1.4 * sa                               -- 1.3 at default
  envSat = 1.3 - 0.6 * sa                                 -- 1.0 at default
  vividCache = {}
end
function R.getConfig() return cfg end
R.time = 0
R.shakeAmt = 0
local parts, motes = {}, {}
local quads, QI = {}, {}
local atlas, batch, hudBatch, canvas
local buckets, NB = {}, 80
local STRIDE = 13           -- glyph, x, y, scale, r, g, b, alpha, glow, rot, flip, shadow alpha, shadow offset
-- QI: glyph key -> { q = quad, ox, oy = origin, unit = px per scale unit at k 1 } (see buildAtlas)
local SZ, CB = 64, 80       -- stacked glyphs: high-res vector em size and atlas cell in px
local ASZ = 24              -- world atlas: vector ASCII / custom glyph cell size in px (3x super-sampled over 8px)
local UI_ASZ, UI_CELL = 48, 80   -- UI atlas: px per text cell (6x) and per atlas cell (see buildAtlas)
local uiAtlas, uiQuads, uiQI
R.detailed = true           -- stacked-glyph art (Settings > Glyph style)
-- Glow: "pop" glyphs (creatures, items, the player, flames) are also drawn into a
-- fixed half-logical-resolution canvas (~320x180), blurred, and added back on top.
local GS = 0.5
local glowA, glowB, glowBatch, blur
local GLOW_GAIN = 1.5
local BLUR_SRC = [[
extern vec2 dir;
vec4 effect(vec4 c, Image t, vec2 uv, vec2 sc) {
  vec4 s = Texel(t, uv) * 0.227027;
  s += (Texel(t, uv + dir * 1.384615) + Texel(t, uv - dir * 1.384615)) * 0.316216;
  s += (Texel(t, uv + dir * 3.230769) + Texel(t, uv - dir * 3.230769)) * 0.070270;
  return s * c;
}
]]

-- A high-resolution vector glyph atlas: ASCII and the custom 8x8 glyphs at
-- top-left, the 64px stacked-glyph art to the right. Returns the image, the
-- ASCII quads by byte and the quad info by glyph key (QI). Built twice:
--   world: 24 px per 8-unit text cell, the font at 21 px, in 24 px cells;
--   UI: 48 px per text cell, with mipmaps, so text stays crisp at a phone's larger
--   UI scale, and the font at 60 px (an advance of 6 of the cell's 8 units) in
--   80 px cells, so UI text reads as words rather than spaced-out letters.
-- o: asz (px per text cell), cell (px per atlas cell), font (px), pad, mipmaps.
local function buildAtlas(o)
  local asz, csz, pad = o.asz, o.cell, o.pad
  local pitch = csz + 2 * pad
  local font = love.graphics.newFont("fonts/glyphs-mono.ttf", o.font, "normal", 1)
  font:setFilter("linear", "linear")
  local cols = 16
  local big = {}
  for _, f in ipairs { "cjk", "sym" } do
    for _, g in ipairs(STK.glyphs[f] or {}) do big[#big + 1] = { f = f, g = g } end
  end
  local bcols = math.ceil(math.sqrt(#big))
  local bx0 = cols * pitch
  local aw, ah = bx0 + bcols * CB, math.max(16 * pitch, math.ceil(#big / bcols) * CB)
  local cv = love.graphics.newCanvas(aw, ah, { dpiscale = 1 })
  love.graphics.setCanvas(cv)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.setFont(font)
  love.graphics.setColor(1, 1, 1, 1)
  local function cell(code) return (code % cols) * pitch + pad, math.floor(code / cols) * pitch + pad end
  for code = 33, 126 do
    local ch = string.char(code)
    local cx, cy = cell(code)
    love.graphics.print(ch, cx + math.floor((csz - font:getWidth(ch)) / 2), cy + math.floor((csz - font:getHeight()) / 2))
  end
  local fonts = {
    cjk = love.graphics.newFont("fonts/glyphs-cjk.otf", SZ, "normal", 1),
    sym = love.graphics.newFont("fonts/glyphs-sym.ttf", SZ, "normal", 1),
  }
  fonts.cjk:setFilter("linear", "linear"); fonts.sym:setFilter("linear", "linear")
  for i, e in ipairs(big) do
    local fo = fonts[e.f]
    love.graphics.setFont(fo)
    local cx, cy = bx0 + ((i - 1) % bcols) * CB, math.floor((i - 1) / bcols) * CB
    love.graphics.print(e.g, cx + math.floor((CB - fo:getWidth(e.g)) / 2), cy + math.floor((CB - fo:getHeight()) / 2))
    e.cx, e.cy = cx, cy
  end
  love.graphics.setFont(font)
  love.graphics.setCanvas()
  local img = cv:newImageData()
  cv:release()
  local cs = asz / 8                     -- custom glyphs fill the text cell, centred in the atlas cell
  for code, rows in pairs(D.custom) do
    local cx, cy = cell(code)
    cx, cy = cx + (csz - asz) / 2, cy + (csz - asz) / 2
    for y = 1, 8 do for x = 1, 8 do
      if rows[y]:sub(x, x) == "1" then
        for dy = 0, cs - 1 do for dx = 0, cs - 1 do
          img:setPixel(cx + (x - 1) * cs + dx, cy + (y - 1) * cs + dy, 1, 1, 1, 1)
        end end
      end
    end end
  end
  -- centre each stacked glyph on its inked pixels, and tight-crop its quad so transparent border texels are never drawn
  for _, e in ipairs(big) do
    local x0, y0, x1, y1 = CB, CB, -1, -1
    for y = 0, CB - 1 do for x = 0, CB - 1 do
      local _, _, _, a = img:getPixel(e.cx + x, e.cy + y)
      if a > 0.05 then
        if x < x0 then x0 = x end; if x > x1 then x1 = x end
        if y < y0 then y0 = y end; if y > y1 then y1 = y end
      end
    end end
    if x1 < 0 then x0, y0, x1, y1 = 0, 0, CB - 1, CB - 1 end
    local cx, cy = (x0 + x1 + 1) / 2, (y0 + y1 + 1) / 2
    x0, y0 = math.max(0, x0 - 1), math.max(0, y0 - 1)
    x1, y1 = math.min(CB - 1, x1 + 1), math.min(CB - 1, y1 + 1)
    e.qx, e.qy, e.qw, e.qh = e.cx + x0, e.cy + y0, x1 - x0 + 1, y1 - y0 + 1
    e.ox, e.oy = cx - x0, cy - y0
  end
  local image = love.graphics.newImage(img, { mipmaps = o.mipmaps or false })
  image:setFilter("linear", "linear")
  if o.mipmaps then image:setMipmapFilter("linear") end
  local q, qi = {}, {}
  local aScale = CELL / asz
  for code = 32, 143 do
    local cx, cy = cell(code)
    q[code] = love.graphics.newQuad(cx, cy, csz, csz, aw, ah)
    -- icon: the factor that draws this glyph in R.icon at the size the art was made
    -- for (the world atlas: letters at 21 px, custom glyphs at 24 px)
    qi[string.char(code)] = { q = q[code], ox = csz / 2, oy = csz / 2, unit = 2 * aScale, rScale = 1 / aScale,
      icon = code >= 128 and 24 / asz or 21 / o.font }
  end
  for _, e in ipairs(big) do
    qi[e.f .. ":" .. e.g] = { q = love.graphics.newQuad(e.qx, e.qy, e.qw, e.qh, aw, ah), ox = e.ox, oy = e.oy, unit = TS / SZ, big = true, icon = 1 }
  end
  return image, q, qi
end

function R.load()
  love.graphics.setDefaultFilter("linear", "linear")
  atlas, quads, QI = buildAtlas { asz = ASZ, cell = ASZ, font = 21, pad = 3 }
  uiAtlas, uiQuads, uiQI = buildAtlas { asz = UI_ASZ, cell = UI_CELL, font = 60, pad = 12, mipmaps = true }
  batch = love.graphics.newSpriteBatch(atlas, 40000, "stream")
  glowBatch = love.graphics.newSpriteBatch(atlas, 2000, "stream")
  blur = love.graphics.newShader(BLUR_SRC)
  hudBatch = love.graphics.newSpriteBatch(uiAtlas, 3000, "stream")
  local pd = love.image.newImageData(128, 128)
  pd:mapPixel(function(x, y)
    local r = math.sqrt((x - 63.5) ^ 2 + (y - 63.5) ^ 2) / 63.5
    local t = math.max(0, math.min(1, r))
    return 0, 0, 0, (1 - t) ^ 1.6  -- long soft falloff, no visible edge
  end)
  pool = love.graphics.newImage(pd)
  pool:setFilter("linear", "linear")
  local ld = love.image.newImageData(128, 128)
  ld:mapPixel(function(x, y)
    local t = math.min(1, math.sqrt((x - 63.5) ^ 2 + (y - 63.5) ^ 2) / 63.5)
    return 1, 1, 1, (1 - t) ^ 2.2
  end)
  litPool = love.graphics.newImage(ld)
  litPool:setFilter("linear", "linear")
  for i = 1, NB do buckets[i] = { n = 0 } end
  for i = 1, 70 do
    motes[i] = { x = love.math.random() * 40 - 20, y = love.math.random() * 26 - 13, z = love.math.random() * 6 + 0.3,
      vx = (love.math.random() - 0.5) * 0.3, vy = (love.math.random() - 0.5) * 0.3, ph = love.math.random() * 6 }
  end
end

-- WORLD GLYPH QUEUE ----------------------------------------------------
local gradeOn = false
local function applyGrade(r, g, b)
  local gr = R.grade
  local lum = 0.3 * r + 0.59 * g + 0.11 * b
  local red = 0
  if gr.keepRed > 0 then red = math.max(0, math.min(1, (r - math.max(g, b)) * 3)) * gr.keepRed end
  local s = gr.sat + (1 - gr.sat) * red
  r, g, b = lum + (r - lum) * s, lum + (g - lum) * s, lum + (b - lum) * s
  if gr.invert > 0 then
    local k = gr.invert * (1 - red)
    local ink = math.max(0, 0.92 - lum * 1.6)   -- bright things become dark ink on a pale page
    r, g, b = r + (ink - r) * k, g + (ink - g) * k, b + (ink - b) * k
  end
  local br = gr.bright
  return math.min(1, r * br), math.min(1, g * br), math.min(1, b * br)
end

local function put(ch, wx, wy, z, col, b, scale, alpha, glow, rot, flip, sh, actor)
  local d = camH - z
  if d < 1.2 then return end
  local qi = QI[ch]
  if not qi then return end
  local k = camH / d
  local sx = R.W / 2 + ((wx - R.cam.x) * k - R.lean.x * (k - 1)) * tsz
  local sy = R.H / 2 + ((wy - R.cam.y) * k - R.lean.y * (k - 1)) * tsz
  local s = qi.unit * k * (scale or 1) * (tsz / TS)
  local mg = 60 * math.max(1, tsz / TS)
  if sx < -mg or sy < -mg or sx > R.W + mg or sy > R.H + mg then return end
  local a = alpha or 1
  local nf = camH * 0.5556   -- near-plane fade, relative to the camera height (5 tiles at the usual 9)
  if d < nf then a = a * math.max(0, (d - nf * 0.3) / (nf * 0.7)) end
  if a <= 0.02 then return end
  local bi = math.floor((z + 4) * 6) + 1
  if bi < 1 then bi = 1 elseif bi > NB then bi = NB end
  local bk = buckets[bi]
  local n = bk.n
  bk[n + 1], bk[n + 2], bk[n + 3], bk[n + 4] = ch, sx, sy, s
  local r, g, bl = col[1], col[2], col[3]
  if nLights > 0 and (not glow or glow < 0.5) then   -- moving lights: brighter, and tinted to their colour
    local lv, lr, lg, lb = 0, 0, 0, 0
    for li = 1, nLights do
      local L = lights[li]
      local dx, dy = wx - L.x, wy - L.y
      local d2 = dx * dx + dy * dy
      if d2 < L.r2 then
        local v = L.p * (1 - math.sqrt(d2) / L.r) ^ 1.2
        lv, lr, lg, lb = lv + v, lr + L.c[1] * v, lg + L.c[2] * v, lb + L.c[3] * v
      end
    end
    if lv > 0.002 then
      lr, lg, lb = lr / lv, lg / lv, lb / lv
      lv = math.min(1, lv)
      local lum = math.max(0.35, (r + g + bl) / 3) * 1.35
      local k = 0.62 * lv
      r = math.min(1, r + (lr * lum - r) * k)
      g = math.min(1, g + (lg * lum - g) * k)
      bl = math.min(1, bl + (lb * lum - bl) * k)
      b = b + (1.1 - b) * lv
    end
  end
  if not actor and (not glow or glow == 0) then
    b = b * envMul
    if envSat ~= 1 then
      local gy = (r + g + bl) / 3
      r = math.max(0, math.min(1, gy + (r - gy) * envSat))
      g = math.max(0, math.min(1, gy + (g - gy) * envSat))
      bl = math.max(0, math.min(1, gy + (bl - gy) * envSat))
    end
  end
  if fade ~= 0 then
    local gy = (r + g + bl) / 3
    r, g, bl = r + (gy - r) * fade, g + (gy - g) * fade, bl + (gy - bl) * fade
    if fade < 0 then
      r, g, bl = math.max(0, math.min(1, r)), math.max(0, math.min(1, g)), math.max(0, math.min(1, bl))
    end
  end
  local b1, b2, b3 = BG[1] * bgk, BG[2] * bgk, BG[3] * bgk
  local fr, fg, fb = b1 + (r - b1) * b, b2 + (g - b2) * b, b3 + (bl - b3) * b
  if gradeOn then fr, fg, fb = applyGrade(fr, fg, fb) end
  bk[n + 5], bk[n + 6], bk[n + 7] = fr, fg, fb
  bk[n + 8] = a
  bk[n + 9] = glow or 0
  bk[n + 10] = rot or 0
  bk[n + 11] = flip and -1 or 1
  bk[n + 12] = sh or 0
  bk[n + 13] = math.max(1, (2.5 * k + z * 3) * tsz / 52)  -- drop shadow grows with height
  bk.n = n + STRIDE
end

local function hash(x, y) return bxor(x * 73856093, y * 19349663) % 1000 end

-- STACKED GLYPHS ---------------------------------------------------------
-- Draw a design from glyphs.lua: each layer is put() at its own height with its
-- own colour, offset, size, rotation and drop shadow. o (all optional):
-- zoom, alpha, glowMul, actor (skip world dimming), sat (saturation scale),
-- white (hit flash), shMul (shadow strength), hiAlpha (alpha for layers z >= 1.4),
-- sway (wind lean in tiles at WIND_TOP; layers lean by (z / WIND_TOP)^2 so tops move
-- most), flat (every layer gets the full sway plus a tilt: grass), seed (flutter phase)
local satCache = {}
local function satCol(c, f)
  local t = satCache[c]; if not t then t = {}; satCache[c] = t end
  local v = t[f]
  if not v then
    local gy = (c[1] + c[2] + c[3]) / 3
    local function cl(x) return math.max(0, math.min(1, gy + (x - gy) * f)) end
    v = { cl(c[1]), cl(c[2]), cl(c[3]) }; t[f] = v
  end
  return v
end
local WHITE = { 1, 1, 1 }
local NO = {}
local CHEST_GLOW = { 1.0, 0.90, 0.55 }
-- A glyph with real thickness: drawn as slices from zb up to zt, dark at the
-- base and lighter toward the face, with the full-colour face on top. Mirrors
-- pushStack(..., solid) in tools/glyph3d/glyph3d.js. The slice count adapts to
-- how much side the camera can see (none straight overhead, a lot at a low
-- angled close-up) so the side never shows gaps and costs nothing when hidden.
local function solidPut(ch, wx, wy, zt, zb, col, b, s, a, glow, rot, flip, sh, actor)
  if zt - zb > 0.005 and camH - zt > 1.3 then
    local kt, kb = camH / (camH - zt), camH / (camH - zb)
    local vx, vy = wx - R.cam.x - R.lean.x, wy - R.cam.y - R.lean.y
    local len = math.sqrt(vx * vx + vy * vy) * (kt - kb) * tsz
    local n = math.min(MAX_SLICES, math.floor(len / 1.5))
    if n == 0 and len > 0.6 then n = 1 end
    for k = n, 1, -1 do
      local shade = 0.45 + 0.4 * (1 - k / (n + 1))
      put(ch, wx, wy, zt - (zt - zb) * k / n, col, b * shade, s, a, 0, rot, flip, 0, actor)
    end
  end
  put(ch, wx, wy, zt, col, b, s, a, glow, rot, flip, sh, actor)
end
R.solidPut = solidPut

-- Bottom of each layer's extrusion: down to the next layer beneath it, at most
-- 0.3 tiles (L.th overrides); layers at z <= 0.12 sit flat on the ground.
local bottomCache = setmetatable({}, { __mode = "k" })
local function bottoms(lay)
  local bt = bottomCache[lay]
  if bt then return bt end
  bt = {}
  for i = 1, #lay do
    local z, prev = lay[i].z or 0, -1
    for j = 1, #lay do
      local zj = lay[j].z or 0
      if zj < z and zj > prev then prev = zj end
    end
    bt[i] = z > 0.12 and math.max(prev + 0.01, z - (lay[i].th or 0.3)) or z
  end
  bottomCache[lay] = bt
  return bt
end

-- o.pose (cinematics): { dx, dy, dz = body offset in tiles, rot = body turn,
-- sq = scale, parts = { weapon = { rot, px, py, dx, dy }, ... } }. A part turns
-- around its pivot (px, py in layer units: the hand). Layers carry part tags
-- from playerStack. o.only = draw just the layers of that part (motion trails).
-- a fall (death cinematic): the height z of a layer after the legs fold (kneel)
-- and the figure tips over (fsin, fcos); returns the new height and how far it
-- has swung out. At file level so drawStack allocates no closure per call.
local function bend(z, kneel, fcos, fsin)
  z = z - kneel * math.min(z, 0.55) * 0.8
  return z * fcos + 0.03 * fsin, z * fsin
end
local function drawStack(lay, x, y, z0, b, o)
  o = o or NO
  local zoom, alpha, gm, sm = o.zoom or 1, o.alpha or 1, o.glowMul or 1, o.shMul or 1
  local sat, white, hi = o.sat, o.white, o.hiAlpha
  local sw, flat = o.sway, o.flat
  local look = o.look
  local wdx, wdy = R.windDir.x, R.windDir.y
  local pose, solid, only = o.pose, o.solid, o.only
  local fit = o.fit   -- { x, y, k }: centred on its square and kept to size (tools/fit_designs.py)
  if fit then x, y, zoom = x + fit[1] * zoom, y + fit[2] * zoom, zoom * fit[3] end
  local bt = solid and bottoms(lay)
  local bsq, brc, brs = 1, 1, 0
  -- a fall (death cinematic): kneel folds the legs (0..1); fall tips the whole
  -- figure over about its feet (radians, pi/2 = lying flat) toward (fx, fy)
  local kneel, fall, ffx, ffy = 0, 0, 0, 0
  local fsin, fcos = 0, 1
  if pose and (pose.fall or pose.kneel) then
    kneel, fall = pose.kneel or 0, pose.fall or 0
    ffx, ffy = pose.fx or 0, pose.fy or 0
    fsin, fcos = math.sin(fall), math.cos(fall)
  end
  if pose then
    x, y, z0 = x + (pose.dx or 0), y + (pose.dy or 0), z0 + (pose.dz or 0)
    bsq = pose.sq or 1
    brc, brs = math.cos(pose.rot or 0), math.sin(pose.rot or 0)
  end
  for i = 1, #lay do
    local L = lay[i]
    if not only or L.part == only then
      local a = alpha
      if hi and L.z >= 1.4 then a = a * hi end
      local col = white and WHITE or ((sat and sat ~= 1) and satCol(L.c, sat) or L.c)
      local ox, oy, rr = 0, 0, L.r
      if sw then
        local f = flat and 1 or math.min(1.2, (L.z / WIND_TOP) ^ 2)
        local m = sw * f
        -- leaves flutter with the gust: a quick small shiver across the wind
        local fl = (flat or L.z >= 1.4) and math.sin(R.time * 6.3 + i * 1.9 + (o.seed or 0)) * (0.15 + windNow) or 0
        ox, oy = wdx * m - wdy * fl * 0.02, wdy * m + wdx * fl * 0.02
        rr = (rr or 0) + wdx * m * (flat and 2.2 or 0.6) + fl * 0.05
      end
      local lx, ly = L.dx or 0, L.dy or 0
      if look and L.z > 0.5 then
        -- turn the head (and a little of the shoulders) about the figure's axis:
        -- full turn from z 0.9 up, easing to none at the waist
        local w = math.min(1, (L.z - 0.5) / 0.4)
        local ang = look * w * w
        local c, sn = math.cos(ang), math.sin(ang)
        lx, ly = lx * c - ly * sn, lx * sn + ly * c
        rr = (rr or 0) + ang
      end
      local zt = z0 + L.z
      if pose then
        local pp = L.part and pose.parts and pose.parts[L.part]
        if pp and pp.rot then
          local px, py = pp.px or 0, pp.py or 0
          local c, s = math.cos(pp.rot), math.sin(pp.rot)
          local rx0, ry0 = lx - px, ly - py
          lx, ly = px + rx0 * c - ry0 * s + (pp.dx or 0), py + rx0 * s + ry0 * c + (pp.dy or 0)
          rr = (rr or 0) + pp.rot
          zt = zt + (pp.dz or 0)
        end
        lx, ly = lx * brc - ly * brs, lx * brs + ly * brc
        rr = (rr or 0) + (pose.rot or 0)
      end
      local wx, wy, sc = x + lx * zoom * bsq + ox, y + ly * zoom * bsq + oy, (L.s or 1) * zoom * bsq
      local gl, sh = (L.glow or 0) * gm, (L.sh or 0.55) * sm
      local zb = bt and z0 + bt[i] + (zt - z0 - L.z)
      if kneel > 0 or fall ~= 0 then
        local zr, h = bend(zt - z0, kneel, fcos, fsin)
        wx, wy, zt = wx + ffx * h, wy + ffy * h, z0 + zr
        if zb then zb = math.min(zt, z0 + (bend(zb - z0, kneel, fcos, fsin))) end
      end
      if o.clip and zt < o.clip then   -- below the rim of a hole: fades out as it sinks past it
        a = a * math.max(0, 1 - (o.clip - zt) / 0.22)
      end
      if a <= 0.01 then
      elseif bt then
        solidPut(L.g, wx, wy, zt, zb, col, b, sc, a, gl, rr, L.flip, sh, o.actor)
      else
        put(L.g, wx, wy, zt, col, b, sc, a, gl, rr, L.flip, sh, o.actor)
      end
    end
  end
end
R.drawStackFn = drawStack

-- The player's look follows the gear: body layers with the equipped weapon,
-- shield and bow slotted in (see GEAR in tools/glyph_designs.py). Cached per loadout.
local gearCache = {}
-- hero: "warrior" uses STK.player; the others their own body from STK.heroes
local function playerStack(p)
  local w, sh, bow, wand, grap = p.weapon and p.weapon.id, p.shield and p.shield.id, p.bow ~= nil, p.wand ~= nil, p.grapple ~= nil
  local lan = p.lantern and (p.lantern.closed and "lantern_shut" or "lantern")
  local hero = p.hero or "warrior"
  local pack = p.pack and true or false
  local key = hero .. (w or "-") .. (sh or "") .. (bow and "B" or "") .. (wand and "W" or "") .. (grap and "J" or "") .. (lan or "") .. (pack and "K" or "")
  local lay = gearCache[key]
  if lay then return lay end
  local body, gear, split = STK.heroes[hero] or STK.player, STK.gear, STK.heroSplit[hero] or STK.playerSplit
  lay = {}
  -- each layer is a tagged copy (part = body | weapon | wand | shield | bow) so
  -- cinematic poses can swing the weapon around the hand (see drawStack)
  local function add(t, part)
    if t then for _, L in ipairs(t) do
      local c = {}
      for k, v in pairs(L) do c[k] = v end
      c.part = part
      lay[#lay + 1] = c
    end end
  end
  for i = 1, split do
    add({ body[i] }, "body")
    if i == 2 and pack then add(gear.pack, "body") end             -- the Delver's Pack, worn on the back
    if i == 2 and bow and sh then add(gear.bow_back, "body") end   -- behind the mail and arms
  end
  add(w and gear[w], "weapon")
  if grap then add(gear.grapple, "shield")   -- The Hook's grapple, always in his off hand
  elseif wand then add(gear.wand, "wand") elseif sh then add(gear[sh] or gear.shield, "shield")
  elseif lan then add(gear[lan], "shield") elseif bow then add(gear.bow_hand, "bow") end
  for i = split + 1, #body do add({ body[i] }, "body") end
  gearCache[key] = lay
  return lay
end

R.heroStack = playerStack   -- the hero's layers with their gear (stage.lua stands them up)

local floorSets = {
  ruins = { GL.SLAB, "=", GL.SLAB, "-", GL.SLAB, ".", "=", GL.SLAB },
  crypt = { "=", GL.SLAB, ":", "-", GL.SLAB, "=", ".", GL.BRICK },
  cave = { GL.DOTS, ".", ",", GL.RUBBLE, GL.DOTS, ":", ".", "," },
  forest = { GL.DOTS, ",", GL.DOTS, ".", GL.TUFT, GL.RUBBLE, "'", GL.DOTS, ".", ":" },
  vault = { GL.SLAB, "=", "+", GL.SLAB, "=", GL.SLAB, "-", "#" },
  desert = { "~", GL.DOTS, ".", "~", "'", GL.DOTS, ".", "," },
  beach = { "~", ".", GL.DOTS, "~", ",", "." },
  tomb = { GL.SLAB, "=", GL.SLAB, ".", GL.SLAB, ":" },
  necropolis = { "=", GL.SLAB, ":", "-", GL.SLAB, "." },
  sandcave = { GL.DOTS, ".", ",", GL.RUBBLE, "~", ":" },
  sunvault = { GL.SLAB, "=", "+", GL.SLAB, "#" },
  frost = { "~", GL.DOTS, ".", "'", GL.DOTS, "," },
  fungal = { GL.DOTS, ".", ",", GL.RUBBLE, ":", "'" },
  forge = { "#", GL.SLAB, "=", GL.DOTS, "#", "." },
  icecave = { GL.DOTS, ".", ",", "'", ":" }, frostkeep = { GL.SLAB, "=", GL.SLAB, ".", "#" },
  mirebog = { "~", GL.DOTS, ",", ".", "'" }, rootdeep = { GL.DOTS, ".", ",", GL.RUBBLE, ":" },
  ashwaste = { GL.DOTS, ".", ",", "'", ":" }, magmadeep = { GL.DOTS, ".", ",", GL.RUBBLE, ":" },
}
local floorCol = {
  ruins = { { 0.50, 0.50, 0.52 }, { 0.46, 0.44, 0.42 }, C.stone, { 0.52, 0.42, 0.34 } }, crypt = { { 0.40, 0.42, 0.50 }, { 0.46, 0.45, 0.42 }, C.dstone },
  cave = { { 0.47, 0.38, 0.30 }, C.dbrown, C.dstone }, forest = { C.dgreen, C.brown, C.dbrown, C.green, C.moss },
  vault = { { 0.50, 0.32, 0.28 }, C.dstone, { 0.42, 0.30, 0.30 } },
  desert = { C.dsand, { 0.68, 0.56, 0.34 }, { 0.56, 0.46, 0.28 } }, beach = { { 0.72, 0.66, 0.50 }, { 0.62, 0.58, 0.44 } },
  tomb = { { 0.42, 0.34, 0.22 }, { 0.48, 0.38, 0.24 } }, necropolis = { { 0.40, 0.32, 0.22 }, { 0.36, 0.30, 0.24 } },
  sandcave = { { 0.46, 0.36, 0.24 }, { 0.40, 0.32, 0.22 } }, sunvault = { { 0.48, 0.38, 0.20 }, { 0.40, 0.30, 0.18 } },
  frost = { { 0.62, 0.70, 0.78 }, { 0.54, 0.62, 0.70 } }, fungal = { { 0.34, 0.26, 0.40 }, { 0.30, 0.24, 0.34 } },
  forge = { { 0.30, 0.26, 0.24 }, { 0.36, 0.30, 0.28 } },
  icecave = { { 0.40, 0.50, 0.60 }, { 0.34, 0.44, 0.54 } }, frostkeep = { { 0.42, 0.50, 0.58 }, { 0.36, 0.44, 0.50 } },
  mirebog = { { 0.30, 0.36, 0.24 }, { 0.26, 0.32, 0.20 } }, rootdeep = { { 0.36, 0.28, 0.20 }, { 0.32, 0.24, 0.18 } },
  ashwaste = { { 0.40, 0.38, 0.36 }, { 0.34, 0.32, 0.30 } }, magmadeep = { { 0.30, 0.22, 0.20 }, { 0.26, 0.18, 0.16 } },
}
local wallCol = { ruins = C.stone, crypt = { 0.62, 0.62, 0.70 }, cave = { 0.70, 0.60, 0.50 }, forest = C.stone, vault = { 0.66, 0.42, 0.36 },
  desert = C.sand, tomb = { 0.72, 0.58, 0.38 }, necropolis = { 0.66, 0.52, 0.36 }, sandcave = { 0.72, 0.58, 0.38 }, sunvault = { 0.80, 0.62, 0.30 },
  frost = { 0.45, 0.65, 0.80 }, fungal = { 0.45, 0.32, 0.50 }, forge = { 0.40, 0.34, 0.32 },
  icecave = { 0.40, 0.58, 0.72 }, frostkeep = { 0.50, 0.66, 0.80 }, mirebog = { 0.36, 0.42, 0.28 },
  rootdeep = { 0.46, 0.34, 0.24 }, ashwaste = { 0.40, 0.36, 0.34 }, magmadeep = { 0.34, 0.24, 0.22 } }
-- underground walls: a dim solid core so they read as mass, a biome texture on
-- top of it, and a lighter cap so the top edge of every wall stands out
local wallTex = {
  cave = { GL.RUBBLE, GL.DOTS, GL.RUBBLE, "%" },
  crypt = { GL.BRICK, "#", GL.BRICK, "#" },
  ruins = { GL.BRICK, GL.SLAB, GL.BRICK, "#" },
  vault = { GL.BRICK, "#", GL.BRICK, "#" },
  tomb = { GL.BRICK, GL.SLAB, GL.BRICK, "#" },
  necropolis = { GL.BRICK, "#", GL.BRICK, "#" },
  sandcave = { GL.RUBBLE, GL.DOTS, GL.RUBBLE, "%" },
  sunvault = { GL.BRICK, "#", GL.BRICK, "#" },
  frost = { GL.BRICK, GL.SLAB, GL.BRICK, "#" },
  fungal = { GL.RUBBLE, GL.DOTS, GL.RUBBLE, "%" },
  forge = { GL.BRICK, "#", GL.BRICK, "#" },
  icecave = { GL.RUBBLE, GL.DOTS, GL.RUBBLE, "%" }, frostkeep = { GL.BRICK, GL.SLAB, GL.BRICK, "#" },
  mirebog = { GL.RUBBLE, GL.DOTS, GL.RUBBLE, "%" }, rootdeep = { GL.RUBBLE, GL.DOTS, GL.RUBBLE, "%" },
  ashwaste = { GL.BRICK, "#", GL.BRICK, "#" }, magmadeep = { GL.RUBBLE, GL.DOTS, GL.RUBBLE, "%" },
}
local capCache = {}
local function capCol(c)
  local v = capCache[c]
  if not v then v = { c[1] + (1 - c[1]) * 0.45, c[2] + (1 - c[2]) * 0.45, c[3] + (1 - c[3]) * 0.45 }; capCache[c] = v end
  return v
end
local FLOOR_UNDER = 0.72    -- underground floors sit back so walls read first

local function drawFloor(biome, x, y, h, b, key)
  local set, cols = floorSets[key or biome], floorCol[key or biome]
  if not D.outdoor[biome] then b = b * FLOOR_UNDER end
  local gx, gy = x, y
  if D.biomes[biome].grass and not key and windNow > 0.01 then   -- grass sways
    gx, gy = x + R.windDir.x * GRASS_SWAY * windNow, y + R.windDir.y * GRASS_SWAY * windNow
  end
  if rip > 0.01 then
    local f0 = fade
    fade = fade - RIP_SAT * rip
    put(set[h % #set + 1], gx, gy, 0, cols[math.floor(h / 8) % #cols + 1], b + RIP_GLOW * rip)  -- additive, so dim night floors show it too
    fade = f0
    return
  end
  put(set[h % #set + 1], gx, gy, 0, cols[math.floor(h / 8) % #cols + 1], b)
end

local FLOORED = { bush = true, rock = true, rubble = true, web = true, puffball = true, chest = true, gchest = true, shrine = true,
  merchant = true, tablet = true, coffin = true, mushroom = true, dooropen = true, obelisk = true, statue = true, brazier = true }
-- stackFloor(biome, ...) draws that biome's floor; key picks another floor set (the beach)
local GRASS_O = { flat = true }
local function stackFloor(biome, x, y, h, b, key)
  local v = STK.floor[key or biome]
  if not D.outdoor[biome] then b = b * FLOOR_UNDER end
  local lay = v[h % #v + 1]
  local o
  if D.biomes[biome].grass and not key and windNow > 0.01 then   -- grass sways
    GRASS_O.sway, GRASS_O.seed = GRASS_SWAY * windNow, h
    o = GRASS_O
  end
  if rip > 0.01 then
    local f0 = fade
    fade = fade - RIP_SAT * rip
    drawStack(lay, x, y, 0, b + RIP_GLOW * rip, o)
    fade = f0
  else drawStack(lay, x, y, 0, b, o) end
end
-- Waves on the island: a crest runs in from the open sea every few seconds
-- (shore = distance out from the waterline, from gen.lua), breaks as foam on the
-- surf and washes a little way up the beach before draining away.
local WAVE_SPEED, WAVE_LEN = 1.6, 1.3   -- radians/s, radians per tile of shore distance
local function wave(shore, h, tm)
  local ph = tm * WAVE_SPEED + shore * WAVE_LEN + (h % 5) * 0.02
  return (0.5 + 0.5 * math.sin(ph)) ^ 2.5
end
local function sandy(biome) return Gen.sandy[biome] end
-- a biome's own version of a tile (<tile>_<biome>, or <tile>_sand in sandy biomes), else the tile
local function terrainFor(t, biome)
  return STK.terrain[t .. "_" .. biome] or (sandy(biome) and STK.terrain[t .. "_sand"]) or STK.terrain[t]
end
local PYR_STEP = 0.42       -- height of each pyramid step, tiles

-- returns true when the tile was drawn in the stacked style
-- A ring of stones around a hole down (the forest's cave mouth and the
-- stairs below ground), so the way down stands out from the grass and floor
-- around it. Weathered stones, each with a lit top, jittered per tile.
local RING_SHADOW = { 0.02, 0.02, 0.02 }
local RING_OUT = { { 0.62, 0.6, 0.56 }, { 0.78, 0.76, 0.71 }, { 0.53, 0.52, 0.49 } }   -- pale field stone
local RING_IN = { { 0.42, 0.41, 0.43 }, { 0.55, 0.54, 0.56 }, { 0.36, 0.35, 0.38 } }    -- darker cut stone
local function stoneRing(x, y, h, b, outdoor)
  local pal = outdoor and RING_OUT or RING_IN
  -- in the forest the ring lies out in the grass, clear of the cave mouth's rock arch
  local RING_N, RING_R = outdoor and 15 or 12, outdoor and 0.84 or 0.62
  for k = 0, RING_N - 1 do
    local j = math.sin(h * 12.9898 + k * 78.233) * 43758.5453
    j = j - math.floor(j)   -- 0..1, fixed per stone
    local a = (k + 0.25 * j) / RING_N * 6.2832
    local r = RING_R + 0.05 * (j - 0.5)
    local sx, sy = x + math.cos(a) * r, y + math.sin(a) * r * 0.92
    local s = 0.27 + 0.09 * j
    local c = pal[k % 3 + 1]
    put("cjk:●", sx, sy, 0.03, RING_SHADOW, b * 0.8, s * 1.12, 0.55)                    -- its shadow in the grass
    put("cjk:●", sx, sy, 0.1 + 0.04 * j, c, b, s, 1, 0, nil, nil, 0.35)              -- the stone
    put("cjk:●", sx - 0.02, sy - 0.03, 0.17 + 0.04 * j, { c[1] * 1.18, c[2] * 1.18, c[3] * 1.16 }, b, s * 0.55, 0.9)   -- its lit top
  end
end

-- The ladder down: its rails stick up out of the cave mouth's hole; below
-- ground it runs down the shaft between the steps, into the dark.
local LADDER_WOOD = { 0.6, 0.4, 0.22 }
local LADDER_TOP = { 0.78, 0.56, 0.32 }
local function ladder(x, y, b, outdoor)
  if outdoor then
    put("cjk:目", x, y - 0.04, 0.49, LADDER_WOOD, b * 0.85, 0.4, 1, 0, nil, nil, 0.3)
    put("cjk:目", x, y - 0.04, 0.66, LADDER_WOOD, b, 0.36, 1, 0, nil, nil, 0.3)
    put("cjk:目", x, y - 0.04, 0.8, LADDER_TOP, b, 0.33, 1, 0.15)
  else
    for i, z in ipairs { 0.3, -0.15, -0.6, -1.05 } do
      put("cjk:目", x, y, z, i == 1 and LADDER_TOP or LADDER_WOOD, b * (1.1 - 0.22 * i), 0.5 - 0.03 * i, 1, i == 1 and 0.15 or 0)
    end
  end
end

-- Option tables reused every tile and frame (drawStack never keeps them), so
-- drawing the terrain allocates nothing. Set every field before each use.
local OPT_G, OPT_TREE, OPT_TERR = {}, {}, {}
local function drawTileStacked(G, t, x, y, b, mem, pdist, biome, h)
  if not STK.floor[biome] then return false end
  local tm = R.time
  local gm = mem and 0 or 1
  OPT_G.glowMul = gm
  if t == "floor" or t == "grass" then stackFloor(biome, x, y, h, b)
  elseif t == "beach" then
    stackFloor(biome, x, y, h, b, "beach")
    local sh = G.map.shore and G.map.shore[Gen.idx(G.map, x, y)]
    if sh and sh > -1.6 and not mem then -- the swash: foam sliding up the sand and back
      local w = wave(sh, h, tm)
      if w > 0.05 then drawStack(STK.terrain.foam, x, y, 0.08, b, { alpha = w * (1 + sh / 1.6) * 0.85, glowMul = 0 }) end
    end
  elseif t == "surf" or t == "sea" then
    local sh = G.map.shore and G.map.shore[Gen.idx(G.map, x, y)] or 3
    local bob = math.sin(tm * 1.2 + x * 0.7 + y * 0.5) * 0.08
    local w = mem and 0 or wave(sh, h, tm)
    local lift = t == "surf" and w * 0.35 or 0          -- the swell brightens as it shoals
    drawStack(STK.terrain[t], x + bob, y, lift * 0.3, b * (1 + lift), OPT_G)
    if not mem then
      local a = t == "surf" and math.min(1, w * 1.3) or w * 0.3 * math.max(0, 1 - (sh - 3) / 6) -- whitecaps fade out to sea
      if a > 0.05 then drawStack(STK.terrain.foam, x - bob, y, t == "surf" and -0.05 or -0.25, b, { alpha = a, glowMul = 0 }) end
    end
  elseif t == "dune" then
    drawStack(STK.dune[h % #STK.dune + 1], x, y, 0, b)
  elseif t == "pyramid" then
    -- solid body, then a pale terrace on top; each ring steps up PYR_STEP
    local k = G.map.ph and G.map.ph[Gen.idx(G.map, x, y)] or 1
    local top = k * PYR_STEP
    local blk = STK.terrain.pyramid_block
    for z = 0, top - 0.2, 0.25 do drawStack(blk, x, y, z, b * (0.45 + 0.4 * z / top)) end
    drawStack(STK.terrain.pyramid_cap, x, y, top, b * (0.8 + 0.04 * k))
    if k >= 5 then drawStack(STK.terrain.pyramid_tip, x, y, top + 0.1, math.max(b, 0.6), OPT_G) end
  elseif t == "wall" or t == "torch" then
    local v = STK.wall[biome]
    drawStack(v[h % #v + 1], x, y, 0, b, OPT_G)
    if t == "torch" then
      local fl = 0.8 + 0.2 * math.sin(tm * 11 + h)
      drawStack(sandy(biome) and STK.torchSand or STK.torch, x, y, 0, mem and b or fl, OPT_G)
    end
  elseif t == "tree" or t == "palm" then
    stackFloor(biome, x, y, h, b)
    local hi = 1
    if pdist < 3.2 then hi = 0.25 + 0.75 * math.max(0, (pdist - 1.2) / 2) end
    local set = t == "palm" and STK.palm or STK["tree_" .. biome] or STK.tree
    OPT_TREE.hiAlpha, OPT_TREE.sway, OPT_TREE.seed = hi, TREE_SWAY * (0.12 + windNow), h
    drawStack(set[h % #set + 1], x, y, 0, b, OPT_TREE)
  elseif t == "brazier" then
    stackFloor(biome, x, y, h, b)
    drawStack(STK.terrain.brazier, x, y, 0, mem and b or (0.8 + 0.2 * math.sin(tm * 9 + h)), OPT_G)
  elseif t == "stairs" then
    local pulse = mem and 1 or (0.85 + 0.15 * math.sin(tm * 3))
    local door = D.biomes[biome].tombDoor
    if not door then stoneRing(x, y, h, math.max(b, 0.5), D.outdoor[biome]) end
    local lay = door and STK.terrain.tombdoor or (D.outdoor[biome] and STK.terrain.cavemouth or STK.terrain.stairs)
    drawStack(lay, x, y, 0, math.max(b, 0.5) * pulse, OPT_G)
    if not door then ladder(x, y, math.max(b, 0.5), D.outdoor[biome]) end
  elseif t == "water" or t == "lava" then
    local w = math.sin(tm * (t == "lava" and 1.1 or 1.5) + x * 0.9 + y * 0.6) * 0.08
    drawStack(terrainFor(t, biome), x + w, y, 0, b, OPT_G)
  elseif t == "vent" then   -- glows brighter as its count runs down (game.lua ventTick)
    stackFloor(biome, x, y, h, b)
    local ph = (G.turn + Game.ventPhase(x, y)) % Game.VENT_PERIOD   -- 0: erupting now
    local k = ph == 0 and 1 or (Game.VENT_PERIOD - ph) / Game.VENT_PERIOD
    drawStack(STK.terrain.vent, x, y, 0, mem and b or b * (0.55 + 0.9 * k * k) * (0.92 + 0.08 * math.sin(tm * 9 + h)), OPT_G)
  elseif t == "trap" then
    stackFloor(biome, x, y, h, b)
    if G.trapSeen[Gen.idx(G.map, x, y)] then drawStack(STK.terrain.trap, x, y, 0, b) end
  elseif t == "mushroom" then
    stackFloor(biome, x, y, h, b)
    drawStack(terrainFor("mushroom", biome), x, y, 0, mem and b or (0.75 + 0.25 * math.sin(tm * 1.7 + h)), OPT_G)
  elseif STK.terrain[t] then
    if FLOORED[t] then stackFloor(biome, x, y, h, b) end
    local sw = t == "bush" and windNow > 0.01 and GRASS_SWAY * 1.2 * windNow or nil
    OPT_TERR.glowMul, OPT_TERR.sway, OPT_TERR.flat, OPT_TERR.seed = gm, sw, sw and true, h
    drawStack(terrainFor(t, biome), x, y, 0, b, OPT_TERR)
  else
    return false
  end
  return true
end

-- DOORS: a quick swing when one opens or shuts, a shudder under a foe's blows,
-- splinters when it breaks (game.lua calls Game.fx.door = R.doorSwing)
local DOOR_SWING, DOOR_SHAKE = 0.2, 0.28
local doorAnims, doorMap = {}, nil
function R.doorSwing(x, y, kind)
  local G = Game.state()
  if not (G and G.map) then return end
  if doorMap ~= G.map then doorAnims, doorMap = {}, G.map end
  if kind == "break" then
    doorAnims[Gen.idx(G.map, x, y)] = nil
    R.burst(x, y, "+", C.brown, 6)
    return
  end
  doorAnims[Gen.idx(G.map, x, y)] = { kind = kind, t = R.time }
end
-- f: how far open (0 shut .. 1 open); jx: a sideways judder
local function drawDoorFrame(t, x, y, b, biome, h, f, jx, see)
  see = see or 1   -- the shut leaf's opacity: see-through while the hero stands in the doorway
  if R.detailed and STK.floor[biome] then
    local sd = sandy(biome)
    local shut = sd and STK.terrain.door_sand or STK.terrain.door
    local open = sd and STK.terrain.dooropen_sand or STK.terrain.dooropen
    if f > 0 then stackFloor(biome, x, y, h, b) end
    if f < 1 then drawStack(shut, x, y, 0, b, { alpha = (1 - f) * see, pose = { dx = jx - 0.32 * f } }) end
    if f > 0 then drawStack(open, x, y, 0, b, { alpha = f }) end
  else
    if f > 0 then drawFloor(biome, x, y, h, b) end
    if f < 1 then
      local a, sc = (1 - f) * see, 1 - 0.5 * f
      put("+", x + jx - 0.3 * f, y, 0.2, C.dbrown, b * 0.6, sc, a)
      put("+", x + jx - 0.3 * f, y, 0.8, C.brown, b * 0.8, sc, a)
      put("+", x + jx - 0.3 * f, y, 1.4, C.brown, b, sc, a)
    end
    if f > 0 then
      put("'", x - 0.3, y, 0.6, C.brown, b, 1, f)
      put("'", x - 0.3, y, 1.2, C.brown, b, 1, f)
    end
  end
end
local DOOR_SEE = 0.4
local function doorAnimated(G, t, x, y, b, mem, biome, h)
  if mem then return false end
  local see = (G.p and G.p.x == x and G.p.y == y) and DOOR_SEE or 1
  local i = Gen.idx(G.map, x, y)
  local a = doorMap == G.map and doorAnims[i]
  if not a then
    if see < 1 and t == "door" then drawDoorFrame(t, x, y, b, biome, h, 0, 0, see) return true end
    return false
  end
  local k = (R.time - a.t) / (a.kind == "hit" and DOOR_SHAKE or DOOR_SWING)
  if k >= 1 or (t ~= "door" and t ~= "dooropen") then
    doorAnims[i] = nil
    if see < 1 and t == "door" then drawDoorFrame(t, x, y, b, biome, h, 0, 0, see) return true end
    return false
  end
  if a.kind == "hit" then
    if t ~= "door" then return false end
    drawDoorFrame(t, x, y, b, biome, h, 0, 0.09 * math.sin(k * 38) * (1 - k), see)
  else
    local e = k * k * (3 - 2 * k)
    drawDoorFrame(t, x, y, b, biome, h, a.kind == "open" and e or 1 - e, 0, see)
  end
  return true
end

-- tiles from the new mechanics (game.lua NEW MECHANICS): drawn glyph by glyph over the
-- biome's own floor, in both the stacked and the flat style
local NEWT = { ash = { 0.22, 0.21, 0.2 }, altar = { 0.42, 0.08, 0.1 }, crack = { 0.78, 0.74, 0.64 },
  tiles = { crack = true, ash = true, stump = true, altar = true, camp = true, grave = true, plinth = true, vgate = true, vsealed = true } }
function NEWT.floor(biome, x, y, h, b)
  if R.detailed and STK.floor[biome] then stackFloor(biome, x, y, h, b) else drawFloor(biome, x, y, h, b) end
end
local drawTile
function NEWT.draw(G, t, x, y, b, mem, pdist, biome, h)
  local ASH_COL, ALTAR_DARK, CRACK_COL, baseFloor = NEWT.ash, NEWT.altar, NEWT.crack, NEWT.floor
  local tm = R.time
  if t == "crack" then   -- a wall like any other, but for a pale fissure down its face
    drawTile(G, "wall", x, y, b, mem, pdist)
    put("/", x + 0.04, y, 0.75, CRACK_COL, b * 0.55, 0.85, 0.9, 0, nil, nil, 0)
    put("\\", x - 0.06, y, 1.25, CRACK_COL, b * 0.45, 0.7, 0.8, 0, nil, nil, 0)
  elseif t == "ash" then
    baseFloor(biome, x, y, h, b * 0.45)
    put(h % 2 == 0 and "." or ",", x + (h % 5 - 2) * 0.08, y, 0.04, ASH_COL, b, 0.8)
  elseif t == "stump" then
    baseFloor(biome, x, y, h, b * 0.5)
    put("n", x, y, 0.2, C.dbrown, b * 0.6)
    put("_", x, y, 0.42, ASH_COL, b, 0.9)
  elseif t == "altar" then
    baseFloor(biome, x, y, h, b)
    local cold = G.used[Gen.idx(G.map, x, y)]
    if R.detailed and STK.terrain.altar then   -- the stacked altar (tools/glyph_designs.py)
      drawStack(STK.terrain[cold and "altar_cold" or "altar"], x, y, 0, b, (mem or cold) and nil or OPT_G)
      if not mem and not cold then   -- faint embers drifting up off the slab
        for i = 0, 1 do
          local f = (tm * 0.3 + i * 0.5 + h * 0.13) % 1
          put(".", x + 0.16 * math.sin(tm * 1.7 + i * 3 + h), y + 0.1 - 0.15 * f, 0.62 + 0.8 * f, C.ember, 1, 0.45, (1 - f) * 0.7, 0.8)
        end
      end
    else
      put("T", x, y, 0.3, ALTAR_DARK, b * 0.8)
      put("T", x, y, 0.9, cold and C.dgrey or C.red, b)
      if not mem and not cold then put("*", x, y, 1.7 + 0.15 * math.sin(tm * 2.4), C.red, 1, 0.7, 1, 0.8) end
    end
  elseif t == "camp" then
    baseFloor(biome, x, y, h, b)
    stoneRing(x, y, h, math.max(b, 0.5), true)
    put("x", x, y, 0.1, C.dbrown, b, 0.8)
    if G.used[Gen.idx(G.map, x, y)] then put(".", x, y, 0.14, ASH_COL, b, 0.9)
    elseif not mem then
      local fl = 0.8 + 0.2 * math.sin(tm * 11 + h)
      put(GL.FLAME, x, y - 0.05, 0.38 + 0.05 * math.sin(tm * 7 + h), C.ember, fl, 0.85, 1, 0.8)
      put(GL.FLAME, x + 0.06, y, 0.55 + 0.04 * math.sin(tm * 9 + h), C.yellow, fl, 0.45, 0.9, 0.9)
    end
  elseif t == "grave" then
    baseFloor(biome, x, y, h, b)
    if R.detailed and STK.terrain.grave then   -- the stacked grave (tools/glyph_designs.py)
      drawStack(STK.terrain.grave, x, y, 0, b, mem and nil or OPT_G)
    else
      put("_", x, y + 0.15, 0.06, C.dbrown, b, 1.1)
      put("t", x, y - 0.1, 0.55, C.bone, b)
    end
  elseif t == "plinth" then
    baseFloor(biome, x, y, h, b)
    put("=", x, y, 0.12, C.dsand, b * 0.8)
    put("=", x, y, 0.26, C.gold, math.max(b, mem and 0 or 0.6), 1, 1, mem and 0 or 0.4)
  elseif t == "vgate" then
    baseFloor(biome, x, y, h, b)
    put("|", x - 0.38, y, 0.5, C.gold, b * 0.8, 0.9)
    put("|", x + 0.38, y, 0.5, C.gold, b * 0.8, 0.9)
    put("n", x, y, 1.15, C.gold, b, 1.25, 1, mem and 0 or 0.3)
  elseif t == "vsealed" then
    for i, z in ipairs { 0.2, 0.8, 1.4 } do put("#", x, y, z, i == 3 and C.yellow or C.gold, b * (0.55 + 0.15 * i), 1, 1, mem and 0 or 0.35) end
  else return false end
  return true
end

drawTile = function(G, t, x, y, b, mem, pdist)
  local biome = G.map.biome
  local h = hash(x, y)
  if NEWT.tiles[t] and NEWT.draw(G, t, x, y, b, mem, pdist, biome, h) then return end
  if (t == "door" or t == "dooropen") and doorAnimated(G, t, x, y, b, mem, biome, h) then return end
  if R.detailed and drawTileStacked(G, t, x, y, b, mem, pdist, biome, h) then return end
  local tm = R.time
  if t == "floor" or t == "grass" then drawFloor(biome, x, y, h, b)
  elseif t == "beach" then drawFloor(biome, x, y, h, b, "beach")
  elseif t == "sea" or t == "surf" then
    local w = math.sin(tm * 1.3 + x * 0.8 + y * 0.6) * 0.12
    local sh = G.map.shore and G.map.shore[Gen.idx(G.map, x, y)] or 3
    put("~", x + w, y, -0.4, t == "sea" and C.blue or C.cyan, b * (t == "sea" and 0.6 or 0.9))
    if t == "surf" and not mem then put("~", x - w, y, -0.1, C.white, b, 1, wave(sh, h, tm)) end
  elseif t == "dune" then
    put("~", x, y, 0.2, C.dsand, b * 0.7)
    put(GL.BLOCK, x, y, 0.35, C.dsand, b * 0.35)
    put("~", x, y, 0.7 + (h % 4) * 0.08, C.sand, b)
  elseif t == "pyramid" then
    local k = G.map.ph and G.map.ph[Gen.idx(G.map, x, y)] or 1
    for z = 0, k * 0.6 - 0.3, 0.3 do put(GL.BRICK, x, y, z, C.sand, b * (0.4 + 0.1 * z)) end
    put(k >= 5 and "^" or "=", x, y, k * 0.6, k >= 5 and C.yellow or C.cream, b)
  elseif t == "palm" then
    drawFloor(biome, x, y, h, b)
    for i = 0, 2 do put("|", x, y, 0.3 + i * 0.5, C.brown, b * (0.6 + i * 0.12)) end
    local m = TREE_SWAY * (0.12 + windNow)
    put("*", x + R.windDir.x * m, y + R.windDir.y * m, 1.9, C.green, b, 1.6, pdist < 3.2 and 0.4 or 1)
  elseif t == "obelisk" then
    drawFloor(biome, x, y, h, b)
    for i = 0, 3 do put("|", x, y, 0.2 + i * 0.55, C.sand, b * (0.55 + i * 0.12)) end
    put("^", x, y, 2.4, C.yellow, b)
  elseif t == "statue" then
    drawFloor(biome, x, y, h, b)
    put("&", x, y, 0.4, C.dsand, b * 0.7)
    put("&", x, y, 0.95, C.sand, b)
  elseif t == "brazier" then
    drawFloor(biome, x, y, h, b)
    put("u", x, y, 0.4, C.gold, b)
    if not mem then put(GL.FLAME, x, y, 0.85 + 0.05 * math.sin(tm * 7 + h), C.ember, 0.8 + 0.2 * math.sin(tm * 11 + h), 0.8, 1, 0.7) end
  elseif t == "wall" or t == "torch" then
    local wc = wallCol[biome]
    local tex = wallTex[biome]
    if tex then
      for i, z in ipairs { 0.15, 0.6, 1.05, 1.5 } do put(GL.BLOCK, x, y, z, wc, b * (0.12 + 0.05 * i)) end
      local o = h % 4
      put(tex[o % 4 + 1], x, y, 0.4, wc, b * 0.55)
      put(tex[(o + 1) % 4 + 1], x, y, 0.85, wc, b * 0.68)
      put(tex[(o + 2) % 4 + 1], x, y, 1.3, wc, b * 0.82)
      put(GL.BLOCK, x, y, 1.75, wc, b * 0.35)
      put((h % 5 == 0) and tex[4] or tex[1], x, y, 1.95, capCol(wc), b)
    else
      put(GL.BRICK, x, y, 0.3, wc, b * 0.45)
      put(GL.BRICK, x, y, 0.85, wc, b * 0.62)
      put(GL.BRICK, x, y, 1.4, wc, b * 0.80)
      put((h % 5 == 0) and "#" or GL.BRICK, x, y, 1.95, wc, b)
    end
    if t == "torch" then
      local fl = 0.8 + 0.2 * math.sin(tm * 11 + h)
      put("i", x, y, 2.3, C.brown, mem and b or 1)
      if not mem then put(GL.FLAME, x, y - 0.05, 2.75 + 0.05 * math.sin(tm * 7 + h), C.ember, fl, 0.8, 1, 0.7) end
    end
  elseif t == "tree" then
    -- lean downwind with the gust, tops most, plus a small leaf shiver
    local m = TREE_SWAY * (0.12 + windNow) * (1 + 0.25 * math.sin(tm * 6.3 + h) * windNow)
    local wx, wy = R.windDir.x * m, R.windDir.y * m
    local fade = 1
    if pdist < 3.2 then fade = 0.25 + 0.75 * math.max(0, (pdist - 1.2) / 2) end
    put("|", x, y, 0.3, C.dbrown, b * 0.6)
    put("|", x, y, 0.9, C.brown, b * 0.75)
    put("|", x, y, 1.5, C.brown, b * 0.85)
    local gc = (h % 3 == 0) and C.dgreen or C.green
    put(GL.CHECK, x + wx * 0.6, y + wy * 0.6, 2.2, gc, b * 0.8, 1.35, fade)
    put(GL.CHECK, x + (h % 7 - 3) * 0.07 + wx, y + (h % 5 - 2) * 0.07 + wy, 3.0, C.green, b, 1.1, fade)
    if h % 4 == 0 then put(GL.CHECK, x + wx * 1.5, y + wy * 1.5, 3.9, C.lime, b * 0.9, 0.8, fade * 0.8) end
  elseif t == "bush" then
    drawFloor(biome, x, y, h, b)
    local m = GRASS_SWAY * 1.2 * windNow
    put(GL.CHECK, x + R.windDir.x * m * 0.5, y + R.windDir.y * m * 0.5, 0.3, C.dgreen, b * 0.8)
    put(GL.CHECK, x + R.windDir.x * m, y + R.windDir.y * m, 0.75, C.green, b, 0.75)
  elseif t == "rock" then
    put("0", x, y, 0.15, C.dstone, b * 0.7)
    put("0", x, y, 0.6, C.stone, b)
  elseif t == "pillar" then
    for i = 0, 4 do put("0", x, y, 0.2 + i * 0.6, C.stone, b * (0.5 + i * 0.125)) end
  elseif t == "rubble" then
    drawFloor(biome, x, y, h, b)
    put(GL.RUBBLE, x, y, 0.15, C.stone, b * 0.8)
  elseif t == "door" then
    put("+", x, y, 0.2, C.dbrown, b * 0.6)
    put("+", x, y, 0.8, C.brown, b * 0.8)
    put("+", x, y, 1.4, C.brown, b)
  elseif t == "dooropen" then
    drawFloor(biome, x, y, h, b)
    put("'", x - 0.3, y, 0.6, C.brown, b)
    put("'", x - 0.3, y, 1.2, C.brown, b)
  elseif t == "stairs" then
    local pulse = mem and 1 or (0.8 + 0.2 * math.sin(tm * 3))
    put(">", x, y, 0.05, C.yellow, math.max(b, 0.5) * pulse, 1, 1, mem and 0 or 0.5)
    put(">", x + 0.1, y, -0.6, C.gold, b * 0.6)
    put(">", x + 0.2, y, -1.3, C.brown, b * 0.4)
  elseif t == "water" then
    local w = math.sin(tm * 1.5 + x * 0.9 + y * 0.6) * 0.12
    put("~", x + w, y, -0.35, C.blue, b)
    put("~", x - w, y + 0.1, -1.0, C.blue, b * 0.45)
  elseif t == "lava" then
    local w = math.sin(tm * 1.1 + x * 0.7 + y) * 0.12
    local glow = mem and b or (0.8 + 0.2 * math.sin(tm * 2 + h))
    put("~", x + w, y, -0.3, C.ember, glow)
    put("~", x - w, y, -0.9, C.red, glow * 0.5)
  elseif t == "web" then
    drawFloor(biome, x, y, h, b)
    put("x", x, y, 0.45, C.bone, b * 0.9)
  elseif t == "ice" then
    put("_", x, y, 0.02, C.cyan, b * 0.8)
    put("~", x, y, 0.0, C.blue, b * 0.4)
  elseif t == "mire" then
    put("~", x, y, 0.0, C.dbrown, b)
    put(".", x, y, 0.02, C.teal, b, 1, 1, mem and 0 or 0.6)
  elseif t == "puffball" then
    drawFloor(biome, x, y, h, b)
    put("o", x, y, 0.2, C.lime, b)
  elseif t == "vent" then
    drawFloor(biome, x, y, h, b)
    put("#", x, y, 0.05, C.ember, b, 1, 1, mem and 0 or 0.5)
  elseif t == "trap" then
    drawFloor(biome, x, y, h, b)
    if G.trapSeen[Gen.idx(G.map, x, y)] then put("^", x, y, 0.15, C.red, b) end
  elseif t == "chest" or t == "gchest" then
    drawFloor(biome, x, y, h, b)
    local cc = t == "gchest" and C.yellow or C.brown
    put(GL.CHEST, x, y, 0.2, cc, b * 0.7)
    put(GL.CHEST, x, y, 0.55, cc, math.max(b, mem and 0 or 0.5))
  elseif t == "shrine" then
    drawFloor(biome, x, y, h, b)
    put("T", x, y, 0.3, C.teal, b * 0.7)
    put("T", x, y, 0.9, C.cyan, b)
    if not mem then put("*", x, y, 1.7 + 0.15 * math.sin(tm * 2), C.cyan, 1, 0.7, 1, 0.6) end
  elseif t == "merchant" then
    drawFloor(biome, x, y, h, b)
    put("@", x, y, 0.5, C.cyan, math.max(b, mem and 0 or 0.6))
    put("=", x, y + 0.55, 0.3, C.brown, b)
  elseif t == "tablet" then
    drawFloor(biome, x, y, h, b)
    put("n", x, y, 0.3, C.dstone, b * 0.7)
    put("n", x, y, 0.8, C.stone, b)
  elseif t == "coffin" then
    drawFloor(biome, x, y, h, b)
    put("=", x, y, 0.2, C.dbrown, b * 0.7)
    put("=", x, y, 0.5, C.bone, b)
  elseif t == "mushroom" then
    drawFloor(biome, x, y, h, b)
    put(GL.TUFT, x, y, 0.2, C.cyan, mem and b or (0.75 + 0.25 * math.sin(tm * 1.7 + h)), 0.8)
  end
end

-- PARTICLES ------------------------------------------------------------
function R.float(x, y, text, col)
  parts[#parts + 1] = { x = x, y = y - 0.2, z = 1.2, vx = 0, vy = -0.4, vz = 1.6, text = text, col = col, life = 0.9, max = 0.9, grav = 0,
    delay = R.floatDelay }
end
-- light colours and the lights each kind of shot carries
R.BLUE_LIGHT = { 0.32, 0.58, 1.0 }
R.FIRE_LIGHT = { 1.0, 0.56, 0.22 }
R.LIGHT = {
  bolt = { r = 4.5, p = 0.95, c = R.BLUE_LIGHT },                      -- the Mage's bolt: a carried lamp, blue
  boltHit = { r = 4.0, p = 1.0, c = R.BLUE_LIGHT, rise = 0.03 },
  flask = { r = 3.0, p = 0.55, c = R.FIRE_LIGHT, flick = 0.3 },        -- the lit wick of the oil flask
  fire = { r = 5.0, p = 1.0, c = R.FIRE_LIGHT, flick = 0.35, rise = 0.06 },   -- a burst of flame
  fireball = { r = 3.5, p = 0.75, c = R.FIRE_LIGHT, flick = 0.25 },    -- a Cinder Imp's (or the Warden's) spat fire
  fireHit = { r = 3.0, p = 0.8, c = R.FIRE_LIGHT, flick = 0.3, rise = 0.03 },
  levelup = { r = 6.5, p = 1.15, c = { 1.0, 0.93, 0.70 }, rise = 0.18 },   -- the hero aglow as they rise (A.levelup)
  chest = { r = 4.2, p = 0.9, c = { 1.0, 0.80, 0.36 }, flick = 0.12, rise = 0.2 },   -- gold light out of a gilded chest (A.chest)
  shrine = { r = 5.5, p = 1.0, c = { 1.0, 0.24, 0.18 }, rise = 0.12 },                -- a shrine's blessing taken: a red glow (Cine.onShrine)
  spark = { r = 2.8, p = 0.6, c = R.BLUE_LIGHT, flick = 0.2, rise = 0.08 },
  thunder = { r = 4.5, p = 1.1, c = { 1.0, 0.92, 0.62 }, rise = 0.04 },   -- a Thunder Stone's flash (Cine.onThunder)          -- a flicker at the tip of the Mage's wand (an idle)
}
local pending = {}   -- shots in flight: bursts where they land (the oil's fire, a felled foe) wait for them
-- a light with no glyph (a flash of light, the glow of a fire), fading out
local function lightPart(x, y, L, life, fadeT, delay)
  parts[#parts + 1] = { x = x, y = y, z = 0, vx = 0, vy = 0, vz = 0, grav = 0, life = life, max = life, fadeT = fadeT,
    light = L, lightOnly = true, delay = delay }
end
R.lightPart = function(x, y, L, life, fadeT) lightPart(x, y, L, life, fadeT) end
-- Slain but not yet struck: a foe killed by a shot still in flight stays on
-- screen where it stood until the shot lands, then bursts (game logic has
-- already removed it). { id, g, col, x, y, boss, at = R.time it is hit }.
local slain = {}
R.slain = slain
-- body (optional): the monster that fell here { id, rx, ry, boss }, kept
-- standing until a shot in flight reaches it
function R.burst(x, y, g, col, n, body)
  local frag = { g, ".", ",", "'", GL.DOTS, "*" }
  local delay
  for i = #pending, 1, -1 do
    local h = pending[i]
    if h.at <= R.time then table.remove(pending, i)
    elseif math.abs(x - h.x) <= h.r and math.abs(y - h.y) <= h.r then delay = math.max(delay or 0, h.at - R.time) end
  end
  if delay and body then
    slain[#slain + 1] = { id = body.id, g = g, col = col, x = body.rx or x, y = body.ry or y, boss = body.boss, at = R.time + delay }
  end
  for i = 1, n or 9 do
    local a, sp = love.math.random() * 6.283, 1 + love.math.random() * 3
    parts[#parts + 1] = { x = x, y = y, z = 0.5, vx = math.cos(a) * sp, vy = math.sin(a) * sp, vz = 2 + love.math.random() * 5,
      g = frag[(i - 1) % #frag + 1], col = col, life = 0.9, max = 0.9, grav = 12, scale = i == 1 and 1 or 0.6, delay = delay }
  end
  if g == GL.FLAME then   -- fire lights its surroundings: one light per blaze (a 3x3 oil fire shares it)
    for _, q in ipairs(parts) do
      if q.fireLight and math.abs(q.x - x) <= 1.6 and math.abs(q.y - y) <= 1.6 and q.max - q.life < 0.05 then return end
    end
    lightPart(x, y, R.LIGHT.fire, 1.5, 1.0, delay)
    parts[#parts].fireLight = true
  end
end
-- kind (optional): "bolt" (the Mage's wand), "oil" (the flask), "fire" (spat fire)
function R.shot(x1, y1, x2, y2, g, col, kind)
  local dist = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
  if kind == "bolt" then
    local t = math.max(0.22, dist / 18)
    parts[#parts + 1] = { x = x1, y = y1, z = 0.8, vx = (x2 - x1) / t, vy = (y2 - y1) / t, vz = 0, grav = 0, life = t, max = t,
      draw = "bolt", rot = 0, spin = 9, light = R.LIGHT.bolt, trail = "bolt", solid = true, hit = "bolt" }
    pending[#pending + 1] = { x = x2, y = y2, r = 0.6, at = R.time + t }
  elseif kind == "oil" then
    local t, grav = math.max(0.32, dist / 14), 24
    pending[#pending + 1] = { x = x2, y = y2, r = 1.5, at = R.time + t }
    parts[#parts + 1] = { x = x1, y = y1, z = 0.8, vx = (x2 - x1) / t, vy = (y2 - y1) / t, vz = grav * t / 2, grav = grav,
      floor = -9, life = t, max = t, g = g, col = col, glow = 0.8, spin = 10, rot = 0, scale = 0.9,
      light = R.LIGHT.flask, trail = "ember", solid = true }
  elseif kind == "fire" then
    local t = math.max(0.16, dist / 22)
    parts[#parts + 1] = { x = x1, y = y1, z = 0.8, vx = (x2 - x1) / t, vy = (y2 - y1) / t, vz = 0, grav = 0, life = t, max = t,
      g = GL.FLAME, col = col, glow = 1, scale = 0.8, light = R.LIGHT.fireball, trail = "ember", solid = true, hit = "fire" }
  else
    local t = 0.14
    parts[#parts + 1] = { x = x1, y = y1, z = 0.8, vx = (x2 - x1) / t, vy = (y2 - y1) / t, vz = 0, g = g, col = col, life = t, max = t, grav = 0, solid = true }
    pending[#pending + 1] = { x = x2, y = y2, r = 0.6, at = R.time + t }   -- an arrow or a knife: the foe falls when it lands
  end
end
-- a trail spark behind a flying light, and the flash where it lands
local function trailSpark(q, kind)
  local blue = kind == "bolt"
  local a = love.math.random() * 6.283
  local life = 0.2 + love.math.random() * 0.2
  parts[#parts + 1] = { x = q.x, y = q.y, z = q.z + (love.math.random() - 0.5) * 0.2,
    vx = math.cos(a) * 0.6 - q.vx * 0.05, vy = math.sin(a) * 0.6 - q.vy * 0.05, vz = blue and 0.3 or 0.9, grav = 0,
    g = love.math.random() < 0.5 and "." or (blue and "*" or GL.FLAME),
    col = blue and (love.math.random() < 0.5 and { 0.55, 0.82, 1 } or { 0.85, 0.95, 1 }) or (love.math.random() < 0.5 and D.C.ember or D.C.yellow),
    glow = 0.9, scale = 0.25 + love.math.random() * 0.25, life = life, max = life, fadeT = life, rot = a }
end
local function impact(q)
  local blue = q.hit == "bolt"
  for i = 1, blue and 12 or 7 do
    local a, sp = love.math.random() * 6.283, 1 + love.math.random() * 3
    local life = 0.3 + love.math.random() * 0.25
    parts[#parts + 1] = { x = q.x, y = q.y, z = 0.8, vx = math.cos(a) * sp, vy = math.sin(a) * sp, vz = 1 + love.math.random() * 2, grav = 4,
      g = i % 3 == 0 and "*" or ".", col = blue and { 0.6, 0.85, 1 } or D.C.ember, glow = 1, scale = 0.3 + love.math.random() * 0.3,
      life = life, max = life, fadeT = life, rot = a }
  end
  lightPart(q.x, q.y, blue and R.LIGHT.boltHit or R.LIGHT.fireHit, 0.45, 0.4)
end
function R.shake(a) R.shakeAmt = math.min(10, R.shakeAmt + a) end
-- Kill-cam particles (gibs.lua): any table with x, y, z, vx, vy, vz, life, max,
-- grav and a glyph g; optional rot/spin, glow, th (extruded thickness), fadeT
-- (seconds of fade at the end of life), splat (may leave a floor decal on landing).
function R.addPart(q) parts[#parts + 1] = q; return q end
-- drop the in-flight shots (the kill cam flies its own projectile instead)
function R.clearShots(alsoGlyph)
  -- every solid shot goes, so nothing is left to land: drop their pending hits too,
  -- or a later kill near where one was aimed would wait for a shot that never comes
  for i = #pending, 1, -1 do pending[i] = nil end
  for i = #parts, 1, -1 do
    local q = parts[i]
    if q.solid or (alsoGlyph and q.g == alsoGlyph and not q.gib) then table.remove(parts, i) end
  end
end
-- Blood splats on the floor: render-only, fade over DECAL_TURNS turns, cleared with each new map.
local decals, decalMap = {}, nil
local DECAL_TURNS, DECAL_MAX = 40, 220
R.decalTurn = 0
function R.addDecal(x, y, g, col, s, r)
  if #decals >= DECAL_MAX then table.remove(decals, 1) end
  decals[#decals + 1] = { x = x, y = y, g = g, col = col, s = s or 0.5, r = r or 0, turn = R.decalTurn }
end
function R.clearFx() parts = {}; ripples = {}; decals = {}; pending = {} end

-- The level intro (a close-up of the hero looking left and right, then a fast
-- pull-back) is a cinematic in anims.lua, played by cine.lua like the kill cam.
-- R.cinematic is true while any cinematic plays (the idle creep waits it out);
-- R.onLevelStart is called when a new level's camera snaps into place.
R.cinematic = false
R.onLevelStart = nil
local function smooth(t) return t * t * (3 - 2 * t) end
-- Idle creep: standing still for IDLE_DELAY s eases the camera in another 10%
-- over IDLE_IN s; stepping away eases it back out twice as fast, and each step
-- also takes off at least half of what had built up, so it is gone by the
-- second step however quickly you move.
local IDLE_DELAY, IDLE_IN, IDLE_EXTRA = 1.5, 5, 0.10
local idle = { f = 0, shown = 0, still = 0, x = nil, y = nil, from = nil, steps = 0 }
local function updateIdle(dt, p)
  if p.x ~= idle.x or p.y ~= idle.y then
    if idle.x then   -- a step (not a new level)
      idle.from = idle.from or idle.f
      idle.steps = idle.steps + 1
      idle.f = math.min(idle.f, idle.from * math.max(0, 1 - idle.steps / 2))
    end
    idle.x, idle.y, idle.still = p.x, p.y, 0
  end
  idle.still = idle.still + dt
  if R.cinematic then idle.f, idle.still = 0, 0
  elseif idle.still > IDLE_DELAY then idle.f = math.min(1, idle.f + dt / IDLE_IN); idle.from, idle.steps = nil, 0
  else idle.f = math.max(0, idle.f - dt * 2 / IDLE_IN) end
  if idle.f == 0 then idle.from, idle.steps = nil, 0 end
  -- follow quickly so a per-step cut reads as a fast ease rather than a jump
  idle.shown = idle.shown + (idle.f - idle.shown) * math.min(1, dt * 10)
  return 1 + IDLE_EXTRA * smooth(idle.shown)
end

-- Lantern pull-back: an open Hooded Lantern lights further than the usual
-- view shows, so the camera eases out by the same ratio the lit circle grows
-- (radius 7 -> 11 tiles at the default zoom fits the whole glow on screen).
-- It only ever zooms out; a shut hood or no lantern returns to the Zoom setting.
local lanternK = 1
local function lanternTarget(G)
  if not (G and G.p and G.p.lantern) or not Game or not Game.lightRadius then return 1 end
  local cap = (Game.SIGHT or 11) + 1
  local r0 = math.min(cap, Game.lightRadius(true) + 1)
  local r = math.min(cap, Game.lightRadius() + 1)
  return math.min(1, r0 / r)
end
R.lanternTarget = lanternTarget
local function updateZoom(dt, p, G)
  -- a slower glide than the slider so opening the hood reads as the view breathing out
  local lt = lanternTarget(G)
  lanternK = math.exp(math.log(lanternK) + (math.log(lt) - math.log(lanternK)) * math.min(1, dt * 3))
  if math.abs(lanternK - lt) < 1e-4 then lanternK = lt end
  local target = (cfg.zoom or 1) * updateIdle(dt, p) * lanternK
  -- the Zoom slider glides rather than jumps (a cinematic's rig zooms on top of this)
  R.zoom = math.exp(math.log(R.zoom) + (math.log(target) - math.log(R.zoom)) * math.min(1, dt * 10))
  ZTS = TS * R.zoom * R.beatZoom
end

-- Desert dust: on level 2's open sand (an outdoor sandy biome) the wind now and
-- then gusts hard enough to lift fine sand off the ground and carry it across the
-- level, low and faint, in a ripple along the wind. Between gusts it is calm.
-- R.gust is the gust's strength (0..1); trees and grass lean a little further in
-- it. Grains rise only from visible sand and fade where they meet stone, so
-- caves and walls never fill with dust. GD_GUST=1 starts a long gust at once (tests).
local DUST_FROM = { floor = true, beach = true, dune = true }
local DUST_OVER = { floor = true, beach = true, dune = true, surf = true, sea = true, rubble = true, stairs = true }
local DUST_RATE, DUST_MAX = 60, 110                 -- grains per second at full gust, most alive at once
local DUST_GAP, DUST_LEN = { 16, 34 }, { 4, 7 }     -- seconds of calm between gusts, seconds a gust lasts
local DUST_UP, DUST_DOWN = 1.3, 2.0                 -- seconds to build, seconds to die away
local DUST_COLS = { D.C.cream, { 1, 0.93, 0.76 }, D.C.sand, D.C.cream }   -- paler than the ground, so it reads over it
-- Underground (every biome not open to the sky, on both levels) there is no
-- wind, but each step stirs a few motes of light dust round the hero that drift
-- slowly, each its own way, for about a second while they sink, then settle and
-- fade: stone-grey in the dungeon, pale sand in the sandstone tombs.
local STEP_MOTES, STEP_MOVE, STEP_REST = { 3, 5 }, { 0.8, 1.2 }, { 0.5, 0.9 }   -- per step, seconds drifting, seconds fading once settled
local STONE_DUST = { D.C.bone, D.C.grey, D.C.bone, { 0.80, 0.78, 0.72 } }
local SAND_DUST = { D.C.cream, D.C.sand, { 0.92, 0.84, 0.66 } }
local forceGust = os.getenv("GD_GUST") ~= nil
local dust, gust = {}, { t = 0, len = 0, next = 0, acc = 0, str = 1 }
R.gust = 0
local function rnd(a, b) return a + love.math.random() * (b - a) end
local function dustOn(map) return D.outdoor[map.biome] and Gen.sandy[map.biome] end
local function spawnGrain(G, k)
  local map, wx, wy = G.map, R.windDir.x, R.windDir.y
  for _ = 1, 6 do
    -- anywhere in view, shifted a little upwind so grains blow on through it
    local x = R.cam.x + rnd(-13, 13) - wx * 2.5
    local y = R.cam.y + rnd(-8, 8) - wy * 2.5
    local tx, ty = math.floor(x + 0.5), math.floor(y + 0.5)
    if tx >= 1 and ty >= 1 and tx <= map.w and ty <= map.h then
      local i = (ty - 1) * map.w + tx
      if G.vis[i] and DUST_FROM[map.t[i]] then
        local streak = love.math.random() < 0.2   -- now and then a thin dash of blown sand rather than a grain
        local life = rnd(1.6, 3.2)
        dust[#dust + 1] = { x = x, y = y, age = 0, life = life,
          sp = rnd(2.4, 4.4) * (0.75 + 0.45 * k), amp = rnd(0.12, 0.34), fq = rnd(1.4, 3.0), ph = rnd(0, 6.28),
          h = streak and rnd(0.04, 0.14) or rnd(0.12, 0.6), streak = streak,
          g = streak and "cjk:一" or (love.math.random() < 0.6 and "cjk:●" or "cjk:・"),
          s = streak and rnd(0.35, 0.6) or rnd(0.08, 0.14), a = streak and rnd(0.18, 0.3) or rnd(0.4, 0.65),
          col = DUST_COLS[love.math.random(#DUST_COLS)], ox = 0, oy = 0 }
        return
      end
    end
  end
end
local function stepMotes(G)
  local map, p = G.map, G.p
  local cols = Gen.sandy[map.biome] and SAND_DUST or STONE_DUST
  for _ = 1, love.math.random(STEP_MOTES[1], STEP_MOTES[2]) do
    local x, y = p.x + rnd(-1.3, 1.3), p.y + rnd(-1.3, 1.3)
    local tx, ty = math.floor(x + 0.5), math.floor(y + 0.5)
    local i = tx >= 1 and ty >= 1 and tx <= map.w and ty <= map.h and (ty - 1) * map.w + tx
    if i and G.vis[i] and DUST_OVER[map.t[i]] and #dust < DUST_MAX then
      local a, sp, mv = rnd(0, 6.283), rnd(0.12, 0.3), rnd(STEP_MOVE[1], STEP_MOVE[2])
      dust[#dust + 1] = { settle = true, x = x, y = y, z = rnd(0.25, 0.95), vx = math.cos(a) * sp, vy = math.sin(a) * sp,
        vz = -rnd(0.12, 0.3), age = 0, move = mv, life = mv + rnd(STEP_REST[1], STEP_REST[2]), ph = rnd(0, 6.28),
        g = love.math.random() < 0.6 and "cjk:●" or "cjk:・", s = rnd(0.06, 0.11), a = rnd(0.3, 0.5),
        col = cols[love.math.random(#cols)], ox = 0, oy = 0 }
    end
  end
end
local function updateDust(dt, G)
  local map = G.map
  if gust.map ~= map then   -- a new map: no dust in the air, the first gust a little way off
    gust.map, dust, gust.len, gust.t, gust.acc, gust.px = map, {}, 0, 0, 0, nil
    gust.next = forceGust and 1 or rnd(6, 14)
  end
  if not D.outdoor[map.biome] then   -- under ground: no wind, just the dust each step stirs
    R.gust = 0
    local p = G.p
    if gust.px and (p.x ~= gust.px or p.y ~= gust.py) and not G.dead then stepMotes(G) end
    gust.px, gust.py = p.x, p.y
  elseif not dustOn(map) then R.gust = 0; dust = {}; return end
  if D.outdoor[map.biome] then
    if gust.len > 0 then
      gust.t = gust.t + dt
      if gust.t >= gust.len then gust.len, gust.next = 0, rnd(DUST_GAP[1], DUST_GAP[2]) end
    else
      gust.next = gust.next - dt
      if gust.next <= 0 then
        gust.t, gust.len, gust.str = 0, forceGust and 60 or rnd(DUST_LEN[1], DUST_LEN[2]), rnd(0.65, 1)
      end
    end
    local k = 0
    if gust.len > 0 then k = smooth(math.max(0, math.min(1, gust.t / DUST_UP, (gust.len - gust.t) / DUST_DOWN))) * gust.str end
    R.gust = k
    if k > 0.05 then
      gust.acc = gust.acc + dt * DUST_RATE * k
      while gust.acc >= 1 do
        gust.acc = gust.acc - 1
        if #dust < DUST_MAX then spawnGrain(G, k) end
      end
    end
  end
  local wx, wy = R.windDir.x, R.windDir.y
  for i = #dust, 1, -1 do
    local q = dust[i]
    q.age = q.age + dt
    if q.settle then   -- step dust: drift and sink, slowing to rest, then fade where it lies
      local f = math.max(0, 1 - q.age / q.move)
      f = f * f
      q.x, q.y = q.x + q.vx * f * dt, q.y + q.vy * f * dt
      q.z = math.max(0.02, q.z + q.vz * f * dt)
      if q.age >= q.life then table.remove(dust, i) end
      goto nextGrain
    end
    q.x, q.y = q.x + wx * q.sp * dt, q.y + wy * q.sp * dt
    -- a ripple across the wind, so the dust snakes rather than flying ruler-straight
    local w = math.sin(q.age * q.fq + q.ph) * q.amp
    q.ox, q.oy = -wy * w, wx * w
    local tx, ty = math.floor(q.x + q.ox + 0.5), math.floor(q.y + q.oy + 0.5)
    local inside = tx >= 1 and ty >= 1 and tx <= map.w and ty <= map.h
    local ti = inside and (ty - 1) * map.w + tx
    if (not inside or not DUST_OVER[map.t[ti]] or not G.seen[ti]) and q.life - q.age > 0.25 then
      q.life = q.age + 0.25   -- met stone (or the edge of what you know): settle out quickly
    end
    if q.age >= q.life then table.remove(dust, i) end
    ::nextGrain::
  end
end
local function drawDust(G, dim)
  if #dust == 0 then return end
  local map, day = G.map, R.day
  local rot = math.atan2(R.windDir.y, R.windDir.x)
  for _, q in ipairs(dust) do
    local u = q.age / q.life
    local env = math.sin(math.pi * u) ^ 0.7                 -- fades in as it lifts, out as it settles
    if q.settle then env = math.min(1, q.age / 0.2, (q.life - q.age) / (q.life - q.move)) end
    local x, y = q.x + q.ox, q.y + q.oy
    local tx, ty = math.floor(x + 0.5), math.floor(y + 0.5)
    local i = (ty - 1) * map.w + tx
    local lt = (tx >= 1 and ty >= 1 and tx <= map.w and ty <= map.h) and (G.light[i] or 0) or 0
    local b = (0.35 + 0.65 * math.max(lt, day)) * dim       -- dimmer by night, unless a light is near
    local z = q.settle and q.z or q.h * (q.streak and 1 or math.sin(math.pi * math.min(1, u * 1.3)))
    put(q.g, x, y, z, q.col, b, q.g == "cjk:・" and q.s * 2.6 or q.s, q.a * env * (0.45 + 0.55 * day), 0, q.streak and rot or (q.settle and q.ph or q.age * 3), nil, q.streak and 0 or 0.15)
  end
end
R.drawDust = drawDust

function R.update(dt, G, rdt)
  rdt = rdt or dt   -- real seconds (camera, shake, tilt); dt is world time (slowed by cinematics)
  R.time = R.time + dt
  R.shakeAmt = math.max(0, R.shakeAmt - rdt * 30)
  for i = #ripples, 1, -1 do
    local rp = ripples[i]
    rp.t = rp.t + dt
    if rp.t >= RIP_LIFE then table.remove(ripples, i) end
  end
  if not G then R.zoom = 1; ZTS = TS; return end
  local p = G.p
  if G.map ~= windMap then   -- a new map, a new prevailing wind
    windMap = G.map
    for k = #slain, 1, -1 do slain[k] = nil end
    local a = love.math.random() * 6.2832
    R.windDir.x, R.windDir.y = math.cos(a), math.sin(a)
  end
  updateDust(dt, G)
  local dl = Game.skyLight()
  if G.snap then
    G.snap = nil; R.cam.x, R.cam.y = p.x, p.y; R.day = dl
    lanternK = lanternTarget(G)   -- a new level starts already framed for the lantern
    if not G.backdrop and R.onLevelStart then R.onLevelStart() end
  end
  if G.backdrop then R.zoom = 1; ZTS = TS else updateZoom(rdt, p, G) end
  R.day = R.day + (dl - R.day) * math.min(1, dt * 1.5)
  local ox, oy = Tilt.offset()
  local lean, gain = LEAN * cfg.tilt, TILT_GAIN * cfg.tilt   -- cfg.tilt: 1 = build 20, 2 = default
  local tx = math.max(-lean, math.min(lean, ox * gain))
  local ty = math.max(-lean, math.min(lean, oy * gain))
  local lk = math.min(1, rdt * 6)
  R.lean.x = R.lean.x + (tx - R.lean.x) * lk
  R.lean.y = R.lean.y + (ty - R.lean.y) * lk
  -- background follows the sun: jet black at night, the old charcoal by day
  for c = 1, 3 do BG[c] = DAY_BG[c] * R.day end
  local k = math.min(1, dt * 16)
  p.rx = p.rx + (p.x - p.rx) * k; p.ry = p.ry + (p.y - p.ry) * k
  if p.hop > 0 then p.hop = math.max(0, p.hop - dt * 6) end
  if p.flash > 0 then p.flash = p.flash - dt end
  if p.lunge then p.lunge.t = p.lunge.t - dt; if p.lunge.t <= 0 then p.lunge = nil end end
  for _, m in ipairs(G.mons) do
    if R.hideMons and R.hideMons[m] then m.rx, m.ry = m.x, m.y end   -- its stand-in is on film; it reappears in place
    m.rx = m.rx + (m.x - m.rx) * k; m.ry = m.ry + (m.y - m.ry) * k
    if m.flash > 0 then m.flash = m.flash - dt end
    if m.lunge then m.lunge.t = m.lunge.t - dt; if m.lunge.t <= 0 then m.lunge = nil end end
  end
  local ck = math.min(1, rdt * 5)
  R.cam.x = R.cam.x + (p.rx - R.cam.x) * ck
  R.cam.y = R.cam.y + (p.ry - R.cam.y) * ck
  for i = #parts, 1, -1 do
    local q = parts[i]
    if q.delay and q.delay > 0 then q.delay = q.delay - dt; goto continue end   -- not yet (the oil's fire)
    q.life = q.life - dt
    if q.trail and q.life > 0 then
      q.trailT = (q.trailT or 0) - dt
      while q.trailT <= 0 do q.trailT = q.trailT + 0.018; trailSpark(q, q.trail) end
    end
    q.x, q.y, q.z = q.x + q.vx * dt, q.y + q.vy * dt, q.z + q.vz * dt
    q.vz = q.vz - q.grav * dt
    if q.spin then q.rot = (q.rot or 0) + q.spin * dt end
    if q.grow then q.scale = math.min(q.maxScale or 1e9, q.scale + q.grow * dt) end
    if q.z < (q.floor or 0) then
      q.z = q.floor or 0; q.vz = -q.vz * (q.bounce or 0.4); q.vx = q.vx * 0.5; q.vy = q.vy * 0.5
      if q.spin then q.spin = q.spin * 0.4 end
      if q.splat and not q.landed then
        q.landed = true
        if love.math.random() < q.splat then
          R.addDecal(q.x, q.y, q.splatG or q.g, q.splatCol or q.col, (q.scale or 0.6) * (1 + love.math.random()), love.math.random() * 6.28)
        end
      end
    end
    if q.life <= 0 then
      if q.hit then impact(q) end
      table.remove(parts, i)
    end
    ::continue::
  end
  for _, mt in ipairs(motes) do
    mt.x = mt.x + mt.vx * dt; mt.y = mt.y + mt.vy * dt
    local rx, ry = mt.x - R.cam.x, mt.y - R.cam.y
    if rx > 20 then mt.x = mt.x - 40 elseif rx < -20 then mt.x = mt.x + 40 end
    if ry > 13 then mt.y = mt.y - 26 elseif ry < -13 then mt.y = mt.y + 26 end
  end
end

function R.snapCam(G) R.cam.x, R.cam.y = G.p.x, G.p.y end

-- WORLD ----------------------------------------------------------------
local function lungeOff(e)
  if not e.lunge then return 0, 0 end
  local s = math.sin(math.pi * (1 - e.lunge.t / Game.LUNGE_T)) * 0.35
  return e.lunge.dx * s, e.lunge.dy * s
end

local RING = { { -1, -1 }, { 0, -1 }, { 1, -1 }, { -1, 0 }, { 1, 0 }, { -1, 1 }, { 0, 1 }, { 1, 1 } }

-- Monster colours pushed to full brightness and a little more saturation, so a
-- bone-white skeleton or brown rat never sinks into the stone around it.
local function vivid(c)
  local v = vividCache[c]
  if v then return v end
  local m = math.max(c[1], c[2], c[3], 0.001)
  local r, g, b = c[1] / m, c[2] / m, c[3] / m
  local grey = (r + g + b) / 3
  local function sat(x) return math.max(0, math.min(1, grey + (x - grey) * enemySat)) end
  v = { sat(r), sat(g), sat(b) }
  vividCache[c] = v
  return v
end

local function drawGlow(gain)
  local prevCanvas = love.graphics.getCanvas()
  love.graphics.push("all")
  love.graphics.origin()
  love.graphics.setCanvas(glowA)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.setBlendMode("add")
  love.graphics.draw(glowBatch)
  love.graphics.setBlendMode("replace", "premultiplied")
  love.graphics.setShader(blur)
  local gw, gh = glowA:getDimensions()
  for _, step in ipairs { 1, 2.5 } do
    blur:send("dir", { step / gw, 0 })
    love.graphics.setCanvas(glowB); love.graphics.clear(0, 0, 0, 0); love.graphics.draw(glowA)
    blur:send("dir", { 0, step / gh })
    love.graphics.setCanvas(glowA); love.graphics.clear(0, 0, 0, 0); love.graphics.draw(glowB)
  end
  love.graphics.setShader()
  love.graphics.setCanvas(prevCanvas)
  love.graphics.pop()
  love.graphics.push("all")
  love.graphics.setBlendMode("add", "premultiplied")
  -- drawn twice rather than with a colour above 1, which some GPUs clamp
  local g1 = math.min(1, GLOW_GAIN * gain)
  love.graphics.setColor(g1, g1, g1, 1)
  love.graphics.draw(glowA, 0, 0, 0, 1 / GS, 1 / GS)
  local extra = GLOW_GAIN * gain - 1
  if extra > 0 then
    love.graphics.setColor(extra, extra, extra, 1)
    love.graphics.draw(glowA, 0, 0, 0, 1 / GS, 1 / GS)
  end
  love.graphics.pop()
end

R.LIGHT_FIRE_TILE = { r = 3.2, p = 0.7, c = { 1.0, 0.56, 0.22 }, flick = 0.35 }
local function gatherLights(G)
  nLights = 0
  local function add(x, y, L, k)
    if nLights >= MAX_LIGHTS or k <= 0.01 then return end
    local f = L.flick and (1 - L.flick * (0.5 + 0.5 * math.sin(R.time * 23 + x * 7) * math.sin(R.time * 9.1 + y * 5))) or 1
    nLights = nLights + 1
    local e = lights[nLights] or {}
    lights[nLights] = e
    e.x, e.y, e.r, e.r2, e.p, e.c = x, y, L.r, L.r * L.r, L.p * k * f, L.c
  end
  local pj = R.cineProj
  if pj and pj.light then add(pj.x, pj.y, pj.light, 1) end
  for _, q in ipairs(parts) do
    local L = q.light
    if L and not (q.delay and q.delay > 0) then
      -- a light fades out with its particle (fadeT), and in over L.rise seconds
      local k = q.fadeT and math.min(1, q.life / q.fadeT) or 1
      if L.rise then k = k * math.min(1, (q.max - q.life) / L.rise) end
      add(q.x, q.y, L, k)
    end
  end
  if G and G.fire and G.vis then   -- burning tiles throw a warm pool, after the moving lights
    for i in pairs(G.fire) do
      if nLights >= MAX_LIGHTS then break end
      if G.vis[i] then add((i - 1) % G.map.w + 1, math.floor((i - 1) / G.map.w) + 1, R.LIGHT_FIRE_TILE, 1) end
    end
  end
end
R.lightCount = function() return nLights end

-- The Mage's bolt: a white-hot core in a blue orb inside a soft halo, with a
-- turning star of sparks. Every layer glows (it feeds the bloom); its light
-- (R.LIGHT.bolt) lights the walls and floor around it as it flies.
local BOLT_HALO, BOLT_ORB, BOLT_CORE, BOLT_STAR = { 0.12, 0.3, 1.0 }, { 0.28, 0.58, 1.0 }, { 0.9, 0.97, 1.0 }, { 0.55, 0.85, 1.0 }
drawBolt = function(x, y, z, s, rot, b)
  local pulse = 1 + 0.08 * math.sin(R.time * 30)
  put("cjk:●", x, y, z - 0.02, BOLT_HALO, b, 1.05 * s * pulse, 0.35, 1.0, 0, nil, 0, true)
  put("*", x, y, z, BOLT_STAR, b, 1.0 * s, 0.85, 1.2, rot or 0, nil, 0, true)
  put("*", x, y, z + 0.005, BOLT_STAR, b, 0.75 * s, 0.6, 1.2, -(rot or 0) * 0.7 + 0.4, nil, 0, true)
  put("cjk:●", x, y, z + 0.01, BOLT_ORB, b, 0.58 * s * pulse, 1, 1.5, 0, nil, 0.35, true)
  put("cjk:●", x, y, z + 0.02, BOLT_CORE, b, 0.28 * s, 1, 1.9, 0, nil, 0, true)
end

function R.drawWorld(G, dim)
  for i = 1, NB do buckets[i].n = 0 end
  gatherLights(G)
  local map, p = G.map, G.p
  -- a cinematic rig (cine.lua) replaces the follow camera, height, zoom and lean
  local rig = R.rig
  local origX, origY, origLx, origLy = R.cam.x, R.cam.y, R.lean.x, R.lean.y
  local camx0, camy0 = R.cam.x, R.cam.y
  local swayK, zoomK = 1, R.zoom * R.beatZoom
  camH, tsz = CAMH, ZTS
  if rig then
    camx0, camy0 = rig.x, rig.y
    camH, tsz = rig.h, TS * rig.zoom
    R.lean.x, R.lean.y = rig.lx, rig.ly
    swayK, zoomK = 1 - (rig.w or 1) * (1 - (rig.sway or 0)), rig.zoom
  end
  local gr = R.grade
  gradeOn = gr.sat ~= 1 or gr.keepRed ~= 0 or gr.invert ~= 0 or gr.bright ~= 1
  -- gentle idle sway so the parallax is always alive (a few pixels on screen when zoomed in)
  local swk = math.min(1, 1.5 / zoomK)
  R.cam.x = camx0 + (math.sin(R.time * 0.35) * 0.18 * swayK + (love.math.random() - 0.5) * R.shakeAmt * 0.03) * swk
  R.cam.y = camy0 + (math.cos(R.time * 0.27) * 0.14 * swayK + (love.math.random() - 0.5) * R.shakeAmt * 0.03) * swk
  local day = R.day
  local flick = 0.96 + 0.04 * math.sin(R.time * 9) * math.sin(R.time * 2.3)
  flick = flick + (1 - flick) * day
  -- wider/taller screens see more, zooming in sees less; a rolled view needs its corners filled
  local zk = math.max(0.4, zoomK)
  local rx, ry = math.ceil(19 * R.W / R.MINW / zk) + 1, math.ceil(12 * R.H / R.MINH / zk) + 1
  if rig and rig.roll ~= 0 then rx, ry = math.ceil(rx * 1.42) + 2, math.ceil(ry * 1.42) + 2 end
  local x0, x1 = math.max(1, math.floor(camx0 - rx)), math.min(map.w, math.ceil(camx0 + rx))
  local y0, y1 = math.max(1, math.floor(camy0 - ry)), math.min(map.h, math.ceil(camy0 + ry))
  local windy = D.outdoor[map.biome]
  for y = y0, y1 do
    for x = x0, x1 do
      local i = (y - 1) * map.w + x
      if G.seen[i] then
        local t = map.t[i]
        local vis = G.vis[i]
        local b, mem
        local pd = math.sqrt((x - p.rx) ^ 2 + (y - p.ry) ^ 2)
        if vis then
          b = (0.16 + 0.84 * (G.light[i] or 0)) * flick
          b = b + (1 - b) * 0.85 * day                       -- sunlight fills what you can see
          local haze = math.max(0, math.min(1, (pd - 6) / 9)) * day  -- far but visible: drift to grey
          b = b * (1 - 0.45 * haze)
          -- close to the player: blacker blacks, brighter and richer colour, fading with distance
          local nt = math.max(0, 1 - pd / NEAR_R)
          local near = nt * nt * (3 - 2 * nt) * day
          b = b * (1 + 0.2 * near)
          fade = 0.8 * haze - 0.35 * near
          bgk = 1 - near
        else
          b, mem = 0.24 + 0.04 * day, true                     -- out of sight: the old faded-grey look by day
          fade = 0.85 * day
        end
        rip = 0
        for _, rp in ipairs(ripples) do
          local dd = math.sqrt((x - rp.x) ^ 2 + (y - rp.y) ^ 2) - rp.t * RIP_SPEED
          if dd > -3 * RIP_WIDTH and dd < 3 * RIP_WIDTH then
            rip = rip + rp.s * (1 - rp.t / RIP_LIFE) ^ 1.5 * math.exp(-(dd / RIP_WIDTH) ^ 2)
          end
        end
        if rip > RIP_MAX then rip = RIP_MAX end
        windNow = windy and math.min(1, windAt(x, y) * (1 + 0.5 * R.gust) + 0.2 * R.gust) or 0   -- a dust gust leans everything further
        drawTile(G, t, x, y, b * dim, mem, pd)
        fade, bgk, rip, windNow = 0, 1, 0, 0
        if G.snares and G.snares[i] and vis then   -- a snare the hero set
          local k = G.snares[i]
          put("^", x, y, 0.12, k == "spike" and C.red or (k == "dart" and C.lime or C.yellow), math.max(b, 0.7) * dim, 0.7, 0.9, 0.5)
        end
        if G.salt and vis and math.max(math.abs(x - G.salt.x), math.abs(y - G.salt.y)) == 2 then   -- the grave salt ring
          local tw = 0.5 + 0.5 * math.sin(R.time * 2.5 + x * 1.7 + y * 2.3)
          put("cjk:・", x - 0.24, y + 0.2, 0.05, C.white, math.max(b, 0.8) * dim, 0.55, 0.95, 0.5 + 0.6 * tw)
          put("cjk:・", x + 0.22, y - 0.18, 0.05, C.white, math.max(b, 0.8) * dim, 0.5, 0.95, 0.4 + 0.7 * (1 - tw))
          put("cjk:・", x + 0.04, y + 0.02, 0.06, C.cream, math.max(b, 0.8) * dim, 0.6, 1, 0.6)
        end
        local it = G.items[i]
        if it and R.hideItems and R.hideItems[i] then it = nil end
        if it and (vis or t ~= "void") then
          local lay = R.detailed and STK.item[it.id]
          if lay then
            drawStack(lay, x, y, vis and 0.06 + 0.06 * math.sin(R.time * 3 + x + y) or 0, (vis and math.max(b, 0.75) or 0.3) * dim,
              { zoom = 1.15, fit = STK.fit.item[it.id], glowMul = vis and 1 or 0, actor = true })
          else
            local g, col = Game.itemGlyph(it)
            put(g, x, y, 0.35 + (vis and 0.08 * math.sin(R.time * 3 + x + y) or 0), col, (vis and math.max(b, 0.75) or 0.3) * dim, 0.9, 1, vis and 0.55 or 0)
          end
        end
      end
    end
  end
  -- smoke bomb clouds: soft grey puffs stacked up, drifting on the wind wave
  if G.smoke and next(G.smoke) then
    for i, left in pairs(G.smoke) do
      local x, y = (i - 1) % map.w + 1, math.floor((i - 1) / map.w) + 1
      if x >= x0 and x <= x1 and y >= y0 and y <= y1 and G.seen[i] then
        local a = math.min(1, left / 3) * (G.vis[i] and 0.75 or 0.45)
        local tox = G.toxic and G.toxic[i]   -- a Poison Bomb's cloud: sickly green
        for k = 0, 2 do
          local ph = R.time * (0.6 + 0.15 * k) + x * 1.3 + y * 0.7 + k * 2.1
          put("cjk:●", x + 0.18 * math.sin(ph), y + 0.16 * math.cos(ph * 0.8), 0.25 + k * 0.32 + 0.05 * math.sin(ph),
            tox and (k == 1 and C.lime or C.dgreen) or (k == 1 and C.stone or C.grey), 0.75 * dim, 1.05 - k * 0.15,
            a * (0.55 - 0.1 * k), tox and 0.15 or 0, nil, nil, 0)
        end
      end
    end
  end
  -- flames on burning tiles: two flickering tongues each, lit (G.light) by game.lua
  if G.fire and next(G.fire) then
    for i, left in pairs(G.fire) do
      local x, y = (i - 1) % map.w + 1, math.floor((i - 1) / map.w) + 1
      if x >= x0 and x <= x1 and y >= y0 and y <= y1 and G.seen[i] then
        local vis = G.vis[i]
        local a = (vis and 0.95 or 0.4) * math.min(1, 0.45 + left * 0.25)
        for k = 0, 1 do
          local ph = R.time * (7 + k * 3) + x * 1.7 + y * 2.3 + k
          put(GL.FLAME, x + 0.16 * math.sin(ph * 0.7) + (k - 0.5) * 0.28, y + 0.08 * k, 0.22 + 0.22 * k + 0.06 * math.sin(ph),
            k == 0 and C.ember or C.yellow, (vis and 1 or 0.4) * dim, 0.8 - 0.18 * k, a, vis and 0.9 or 0, nil, nil, 0)
        end
      end
    end
  end
  -- aiming an oil flask: the four squares it will set alight glow on the floor, the target marked
  if G.aim and G.aim.tiles then
    local pulse = 0.5 + 0.5 * math.sin(R.time * 6)
    for _, c in ipairs(G.aim.tiles) do
      if c.x >= x0 and c.x <= x1 and c.y >= y0 and c.y <= y1 then
        put(GL.BLOCK, c.x, c.y, 0.05, C.ember, 1, 0.98, 0.42 + 0.18 * pulse, 1, nil, nil, 0)
        put("cjk:囗", c.x, c.y, 0.07, C.yellow, 1, 1.02, 0.75 + 0.25 * pulse, 1, nil, nil, 0)
        put(GL.FLAME, c.x, c.y, 0.3 + 0.08 * pulse, C.yellow, 1, 0.5, 0.45 + 0.3 * pulse, 1, nil, nil, 0)
      end
    end
    local m = G.aim.list[G.aim.sel]
    if m then put("v", m.x, m.y, 2.1 + 0.15 * pulse, C.yellow, 1, 0.8, 0.95, 1, nil, nil, 0) end
  elseif G.aim and G.aim.kind == "shot" then
    -- aiming a shot: a white line from the hero to the chosen foe, which is ringed and
    -- marked in white; the other choices carry a small pale marker
    local pulse = 0.5 + 0.5 * math.sin(R.time * 6)
    local p = G.p
    local W = C.white
    for k, o in ipairs(G.aim.list) do
      if k ~= G.aim.sel and o.x >= x0 and o.x <= x1 and o.y >= y0 and o.y <= y1 then
        put("cjk:囗", o.x, o.y, 0.05, W, 1, 0.9, 0.25, 0, nil, nil, 0)
        put("v", o.x, o.y, 2.0, W, 1, 0.55, 0.4, 0, nil, nil, 0)
      end
    end
    local m = G.aim.list[G.aim.sel]
    if m then
      local px, py, mx, my = p.rx or p.x, p.ry or p.y, m.rx or m.x, m.ry or m.y
      local len = math.sqrt((mx - px) ^ 2 + (my - py) ^ 2)
      local rot = math.atan2(my - py, mx - px)
      local n = math.max(2, math.ceil(len * 4))   -- overlapping dashes read as one solid line
      for k = 0, n do
        local f = k / n
        put("cjk:一", px + (mx - px) * f, py + (my - py) * f, 0.1, W, 1, 0.6, 0.85 + 0.15 * pulse, 0.5, rot, nil, 0)
      end
      put(GL.BLOCK, m.x, m.y, 0.04, W, 1, 1.15, 0.22 + 0.12 * pulse, 0, nil, nil, 0)
      put("cjk:囗", m.x, m.y, 0.06, W, 1, 1.3 + 0.06 * pulse, 0.9 + 0.1 * pulse, 0.8, nil, nil, 0)
      put("v", m.x, m.y, 2.1 + 0.15 * pulse, W, 1, 1.0, 0.95, 0.4, nil, nil, 0)
    end
  end
  -- controller: the square the left stick picked for the left bumper, a very faint white outline
  -- (red when a foe you can see stands there: moving that way attacks it)
  if R.moveAim and not G.aim then
    local ax, ay = G.p.x + R.moveAim[1], G.p.y + R.moveAim[2]
    local foe
    if ax >= 1 and ay >= 1 and ax <= map.w and ay <= map.h then
      local i = (ay - 1) * map.w + ax
      local m = G.monAt[i]
      foe = m and m.hp > 0 and G.vis[i]
    end
    if foe then
      put("cjk:囗", ax, ay, 0.06, C.red, 1, 1.45, 0.75, 0.2, nil, nil, 0)   -- wider than the white one: the foe hides a tile-sized ring
    else
      put("cjk:囗", ax, ay, 0.05, C.white, 1, 1.0, 0.22, 0, nil, nil, 0)
    end
  end
  -- blood splats from kill cams, fading over DECAL_TURNS turns
  if decalMap ~= map then decals = {}; decalMap = map end
  R.decalTurn = G.turn or 0
  for di = #decals, 1, -1 do
    local d = decals[di]
    local age = R.decalTurn - d.turn
    if age > DECAL_TURNS then table.remove(decals, di)
    else
      local tx, ty = math.floor(d.x + 0.5), math.floor(d.y + 0.5)
      local i = (ty - 1) * map.w + tx
      if tx >= x0 and tx <= x1 and ty >= y0 and ty <= y1 and G.seen[i] then
        local db = G.vis[i] and math.max(0.55, 0.25 + 0.75 * (G.light[i] or 0)) or 0.3
        put(d.g, d.x, d.y, 0.03, d.col, db * dim, d.s, 0.9 * (1 - age / DECAL_TURNS) ^ 0.7, 0, d.r, nil, 0, true)
      end
    end
  end
  for _, m in ipairs(G.mons) do
    local i = (m.y - 1) * map.w + m.x
    if G.vis[i] and not (R.hideMons and R.hideMons[m]) then
      local b = math.max(enemyMinB, 0.2 + 0.8 * (G.light[i] or 0))
      local ox, oy = lungeOff(m)
      local col = m.flash > 0 and C.white or vivid(m.def.col)
      local bob = m.awake and math.abs(math.sin(R.time * 4 + m.x)) * 0.12 or 0
      local art = m.def.art or m.def.id   -- a Revenant wears its hero's design (Game.monArt)
      local lay = R.detailed and STK.mon[art]
      if lay then
        drawStack(lay, m.rx + ox, m.ry + oy, bob, (m.awake and b or b * 0.7) * dim, {
          zoom = 1.4 * (STK.monZoom[art] or 1), fit = STK.fit.mon[art], actor = true, white = m.flash > 0, sat = enemySat / 1.3,
          glowMul = (m.awake and 1 or 0.6) * (0.4 + enemyGlow), shMul = 0.5 + cfg.contrast })
      else
        put(m.def.g, m.rx + ox, m.ry + oy, 0.5 + bob, col, (m.awake and b or b * 0.7) * dim, m.def.ai == "boss" and 1.6 or 1.15, 1, (m.awake and 1 or 0.6) * enemyGlow)
      end
      if m.plus > 0 then put("+", m.rx + 0.4, m.ry - 0.4, 1.0, C.yellow, b * dim, 0.5) end
      if m.affix then   -- one coloured spark per elite trait (D.affixes)
        local k = 0
        for _, a in ipairs(D.affixes) do
          if m.affix[a.id] then put("*", m.rx - 0.42 + k * 0.22, m.ry - 0.42, 1.05, a.col, dim, 0.42, 1, 0.9); k = k + 1 end
        end
      end
      if m.hunter then put("!", m.rx, m.ry - 0.6, 1.4 + 0.08 * math.sin(R.time * 5), C.red, dim, 0.55, 1, 1) end
      if (m.burn or 0) > 0 then put(GL.FLAME, m.rx + 0.1, m.ry - 0.1, 0.95 + 0.05 * math.sin(R.time * 9 + m.x), C.ember, dim, 0.6, 0.9, 1) end
      if not m.awake and math.floor(R.time * 1.2 + m.x) % 2 == 0 then put("z", m.rx + 0.4, m.ry - 0.4, 1.2, C.grey, 0.8 * dim, 0.5) end
      if m.stun > 0 then put("*", m.rx, m.ry - 0.5, 1.3, C.cyan, dim, 0.5) end
      if (m.poison or 0) > 0 then   -- a green drip rising off it
        local ph = (R.time * 0.8 + m.x * 0.37) % 1
        put("cjk:・", m.rx - 0.36, m.ry - 0.15 - ph * 0.35, 0.9 + ph * 0.5, C.lime, dim, 0.46, 1 - 0.7 * ph, 1.2)
      end
      if (m.shock or 0) > 0 and math.floor(R.time * 14 + m.y) % 3 ~= 0 then   -- crackling: a jagged spark that jumps about
        local j = math.floor(R.time * 7 + m.x) % 4
        put("cjk:乙", m.rx + (j - 1.5) * 0.14, m.ry - 0.2, 1.0 + (j % 2) * 0.12, C.yellow, dim, 0.34, 1, 1.4)
      end
      if (m.root or 0) > 0 then   -- bolas cords round the legs: two weights and the cord
        put("cjk:一", m.rx, m.ry + 0.3, 0.3, C.brown, dim, 0.7, 1)
        put("cjk:●", m.rx - 0.3, m.ry + 0.3, 0.32, C.grey, dim, 0.26, 1)
        put("cjk:●", m.rx + 0.3, m.ry + 0.3, 0.32, C.grey, dim, 0.26, 1)
      end
      if m.hp < m.maxhp then -- pips of remaining health hovering above
        local n = math.max(1, math.ceil(4 * m.hp / m.maxhp))
        for k = 1, n do put(".", m.rx + (k - (n + 1) / 2) * 0.22, m.ry - 0.75, 1.0, C.red, dim, 0.5, 1, 0.5) end
      end
    end
  end
  -- a gilded chest being opened on film: logic has already cleared the tile, so
  -- the cinematic draws it, the lid lifting and turning off a core of gold light
  local cc = R.cineChest
  if cc and cc.alpha > 0.01 then
    local o = cc.open
    local col, gk = cc.col or C.yellow, cc.glow or 1   -- gilded: yellow and bright; a plain chest: brown, a faint glimmer
    put(GL.CHEST, cc.x, cc.y, 0.2, col, dim * 0.75, nil, cc.alpha, 0.15 * o * gk)
    if o > 0.02 then put("cjk:●", cc.x, cc.y, 0.42, CHEST_GLOW, dim, (0.55 + 0.25 * o) * (0.6 + 0.4 * gk), cc.alpha * o * gk, 1.3 * gk, 0, nil, 0, true) end
    put(GL.CHEST, cc.x + (cc.lx or 0) * o, cc.y + (cc.ly or 0) * o, 0.55 + 0.55 * o, col, dim, nil, cc.alpha, (0.2 + 0.4 * o) * gk, 0.45 * o)
  end
  -- cinematic proxies (a slain monster kept on film until its gibs fly) and
  -- foes slain by a shot still in flight (standing until it lands)
  for k = #slain, 1, -1 do if slain[k].at <= R.time then table.remove(slain, k) end end
  for _, sl in ipairs(slain) do sl.white = sl.at - R.time < 0.06 end   -- the blink of the hit
  for _, list in ipairs { R.proxies, slain } do
  for _, px in ipairs(list) do
    if not px.gone then
      local i = (math.floor(px.y + 0.5) - 1) * map.w + math.floor(px.x + 0.5)
      local b = math.max(enemyMinB, 0.2 + 0.8 * (G.light[i] or 0.6))
      local lay = R.detailed and STK.mon[px.id]
      if lay then
        drawStack(lay, px.x, px.y, 0, b * dim, {
          zoom = 1.4 * (STK.monZoom[px.id] or 1), fit = STK.fit.mon[px.id], actor = true, white = px.white, sat = enemySat / 1.3,
          glowMul = 0.4 + enemyGlow, shMul = 0.5 + cfg.contrast, pose = px.pose, solid = R.solid })
      else
        local pp = px.pose or NO
        put(px.g, px.x + (pp.dx or 0), px.y + (pp.dy or 0), 0.5 + (pp.dz or 0), px.white and C.white or vivid(px.col), b * dim,
          px.boss and 1.6 or 1.15, 1, enemyGlow, pp.rot)
      end
    end
  end
  end
  -- a dead hero is still drawn while the death cinematic films the fall, then
  -- stays where they fell (R.corpse) under the end screen
  if (not G.dead or R.heroPose or R.corpse) and not G.backdrop then   -- the menu's backdrop has no hero
    local ox, oy = lungeOff(p)
    local hop = math.sin(math.pi * p.hop) * 0.5
    local hfit = STK.fit.hero[p.hero or "warrior"]
    local hp = R.heroPose or (G.dead and R.corpse)
    if hp then ox, oy = 0, 0 end
    if R.detailed and hp then
      local lay = playerStack(p)
      for k, gp in ipairs(hp.ghosts or NO) do   -- motion trail: earlier poses of the weapon, fading
        drawStack(lay, p.rx, p.ry, hop, dim, { zoom = 1.4, fit = hfit, actor = true, pose = gp, only = hp.trailPart or "weapon",
          alpha = 0.42 - k * 0.11, glowMul = 1.5 })
      end
      -- climbing down (R.hole): the figure is cut at floor level as it sinks into the hole
      local clip = R.hole and R.hole.x == p.x and R.hole.y == p.y and 0.02 or nil
      drawStack(lay, p.rx, p.ry, hop, dim, { zoom = 1.4, fit = hfit, actor = true, white = hp.white or (not hp.dying and p.flash > 0), pose = hp, solid = R.solid, look = hp.look, alpha = hp.alpha, clip = clip })
    elseif R.detailed then
      drawStack(playerStack(p), p.rx + ox, p.ry + oy, hop, dim, { zoom = 1.4, fit = hfit, actor = true, white = p.flash > 0, solid = R.solid })
    else
      put("@", p.rx + ox, p.ry + oy, 0.5 + hop, p.flash > 0 and C.white or C.orange, dim, 1.1, 1, 0.45)
    end
    if p.brace and p.shield then put("]", p.rx + 0.45, p.ry, 0.7, p.shield.id == "mirror" and C.gold or C.brown, dim, 0.7) end
    if (p.berserk or 0) > 0 and not G.dead then   -- a red haze round the Warrior while the fury lasts
      local ph = R.time * 6
      put("*", p.rx + 0.3 * math.sin(ph), p.ry - 0.2, 1.5 + 0.1 * math.cos(ph), C.red, dim, 0.5, 0.8, 1.2)
      put("*", p.rx - 0.3 * math.sin(ph), p.ry - 0.2, 1.3 + 0.1 * math.sin(ph), C.red, dim, 0.4, 0.7, 1.2)
    end
    if (p.burn or 0) > 0 and not G.dead then put(GL.FLAME, p.rx + 0.12, p.ry - 0.1, 1.0 + 0.06 * math.sin(R.time * 9), C.ember, dim, 0.7, 0.95, 1) end
  end
  for _, q in ipairs(parts) do
    local a = q.solid and 1 or (q.fadeT and math.min(1, q.life / q.fadeT) or math.min(1, q.life / q.max * 1.6))
    a = a * (q.alpha or 1)
    if q.lightOnly or (q.delay and q.delay > 0) then   -- a light with no glyph, or not started yet
    elseif q.draw == "bolt" then drawBolt(q.x, q.y, q.z, 1, q.rot, dim)
    elseif q.text then
      local n = #q.text
      for c = 1, n do put(q.text:sub(c, c), q.x + (c - (n + 1) / 2) * 0.36, q.y, q.z, q.col, dim, 0.5, a) end
    elseif q.th and R.solid then
      solidPut(q.g, q.x, q.y, q.z + q.th, q.z, q.col, dim * (q.b or 1), q.scale or 0.8, a, q.glow or 0, q.rot, q.flip, q.sh or 0.3, true)
    else put(q.g, q.x, q.y, q.z, q.col, dim * (q.b or 1), q.scale or 0.8, a, q.glow or 0, q.rot, q.flip, q.sh, q.gib) end
  end
  local rp = R.rope
  if rp then   -- a taut line of beads, sagging a little in the middle
    local len = math.sqrt((rp.x2 - rp.x1) ^ 2 + (rp.y2 - rp.y1) ^ 2)
    local n = math.max(2, math.floor(len / 0.16))
    for k = 0, n do
      local u = k / n
      put(".", rp.x1 + (rp.x2 - rp.x1) * u, rp.y1 + (rp.y2 - rp.y1) * u, rp.z1 + (rp.z2 - rp.z1) * u - (rp.sag or 0) * 4 * u * (1 - u),
        rp.col, dim, 0.55, 1, 0, 0, nil, 0, true)
    end
  end
  local pj = R.cineProj
  if pj then
    for k = 3, 1, -1 do   -- a short fading trail behind it
      if pj.kind == "bolt" then break end
      put(pj.g, pj.x - (pj.vx or 0) * k * 0.05, pj.y - (pj.vy or 0) * k * 0.05, pj.z, pj.col, dim, pj.s or 0.9, 0.5 - k * 0.12, (pj.glow or 0) * 0.5, pj.rot, nil, 0, true)
    end
    if pj.kind == "bolt" then
      drawBolt(pj.x, pj.y, pj.z, pj.s or 1, pj.rot, dim)
    elseif pj.lay and R.detailed then
      drawStack(pj.lay, pj.x, pj.y, pj.z - 0.7, dim, { zoom = pj.s or 1, actor = true, solid = R.solid, pose = { rot = pj.rot or 0 } })
    else
      put(pj.g, pj.x, pj.y, pj.z, pj.col, dim, pj.s or 0.9, 1, pj.glow or 0.8, pj.rot, nil, 0.4, true)
    end
  end
  drawDust(G, dim)
  for _, mt in ipairs(motes) do
    local tw = 0.25 + 0.2 * math.sin(R.time * 1.3 + mt.ph)
    put(".", mt.x, mt.y, mt.z, C.white, dim, 0.45, tw * (1 - 0.7 * day))
  end
  batch:clear()
  glowBatch:clear()
  local anyGlow = false
  for bi = 1, NB do
    local bk = buckets[bi]
    for n = 1, bk.n, STRIDE do
      local qi = QI[bk[n]]
      local s, q, x, y, a, gl = bk[n + 3], qi.q, bk[n + 1], bk[n + 2], bk[n + 7], bk[n + 8]
      local rot, fs, sh = bk[n + 9], s * bk[n + 10], bk[n + 11]
      local ox, oy = qi.ox, qi.oy
      if sh > 0 then
        local so = bk[n + 12]
        batch:setColor(0, 0, 0, a * sh)
        batch:add(q, x + so, y + so, rot, fs, s, ox, oy)
      end
      if gl > 0 then
        if not qi.big then
          -- black knockout ring so the glyph separates from whatever sits behind it
          local o = math.max(1, s * (qi.rScale or 1) * 0.6)
          batch:setColor(0, 0, 0, a * 0.95 * math.min(1, gl * 2))
          for _, d in ipairs(RING) do batch:add(q, x + d[1] * o, y + d[2] * o, 0, s, s, ox, oy) end
        end
        glowBatch:setColor(bk[n + 4] * gl, bk[n + 5] * gl, bk[n + 6] * gl, a)
        glowBatch:add(q, x * GS, y * GS, rot, fs * GS * 1.15, s * GS * 1.15, ox, oy)
        anyGlow = true
      end
      batch:setColor(bk[n + 4], bk[n + 5], bk[n + 6], a)
      batch:add(q, x, y, rot, fs, s, ox, oy)
    end
  end
  local roll = rig and rig.roll or 0
  if roll ~= 0 then   -- the cinematic roll turns the world only, never the HUD
    love.graphics.push()
    love.graphics.translate(R.W / 2, R.H / 2); love.graphics.rotate(roll); love.graphics.translate(-R.W / 2, -R.H / 2)
  end
  -- daytime: dark pool under the player so colour near you stands against black
  if R.day > 0.01 then
    local k = camH / (camH - 0.5)   -- centre on the @ as drawn (it floats at z 0.5)
    local sx = R.W / 2 + ((p.rx - R.cam.x) * k - R.lean.x * (k - 1)) * tsz
    local sy = R.H / 2 + ((p.ry - R.cam.y) * k - R.lean.y * (k - 1)) * tsz
    local rad = NEAR_R * tsz * 1.7
    love.graphics.setColor(1, 1, 1, R.day * 0.85 * math.min(1, dim * 1.5))
    love.graphics.draw(pool, sx, sy, 0, rad * 2 / 128, rad * 2 / 128, 64, 64)
  end
  if nLights > 0 then   -- the pool each moving light throws on the floor between the glyphs
    love.graphics.setBlendMode("add")
    for li = 1, nLights do
      local L = lights[li]
      local k = 1   -- the pool lies on the floor (z = 0)
      local sx = R.W / 2 + ((L.x - R.cam.x) * k - R.lean.x * (k - 1)) * tsz
      local sy = R.H / 2 + ((L.y - R.cam.y) * k - R.lean.y * (k - 1)) * tsz
      local rad = L.r * tsz * 0.8
      local a = math.min(1, L.p) * 0.38 * (1 - 0.6 * day)
      -- a drained or inked grade (kill cams) dims the pool rather than greying it
      -- (a grey additive pool would read as a white blob)
      if gradeOn then a = a * gr.bright * (0.2 + 0.8 * gr.sat) * (1 - gr.invert) end
      local c = L.c
      love.graphics.setColor(c[1], c[2], c[3], a)
      love.graphics.draw(litPool, sx, sy, 0, rad * 2 / 128, rad * 2 / 128, 64, 64)
    end
    love.graphics.setBlendMode("alpha")
  end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(batch)
  if anyGlow then drawGlow((1 - 0.55 * day) * (rig and rig.glow or 1)) end
  if roll ~= 0 then love.graphics.pop() end
  R.cam.x, R.cam.y, R.lean.x, R.lean.y = origX, origY, origLx, origLy
  camH, tsz, gradeOn = CAMH, ZTS, false
end

-- HUD TEXT & STACKED ICONS --------------------------------------------
-- Resolves an icon spec ("item:<id>", "mon:<id>", "tile:<t>") to its stacked
-- layer table in glyphs.lua. Drawn directly into hudBatch so HUD legends,
-- equipment rows, and menus show the exact in-game multi-layer art.
local function resolveIcon(spec, G)
  if not (R.detailed and spec) then return nil end
  local kind, id = spec:match("^(%a+):(.+)$")
  if kind == "item" then return STK.item[id]
  elseif kind == "mon" then return STK.mon[id]
  elseif kind == "tile" then
    local biome = G and G.map and G.map.biome or "forest"
    local isSand = Gen.sandy[biome]
    if id == "tree" then return STK.tree[1]
    elseif id == "palm" then return STK.palm[1]
    elseif id == "dune" then return STK.dune[1]
    elseif id == "torch" then return isSand and STK.torchSand or STK.torch
    elseif id == "pyramid" then return STK.terrain.pyramid_tip
    elseif id == "stairs" then
      return D.biomes[biome].tombDoor and STK.terrain.tombdoor or (D.outdoor[biome] and STK.terrain.cavemouth or STK.terrain.stairs)
    else
      return (isSand and STK.terrain[id .. "_sand"]) or STK.terrain[id]
    end
  end
end

function R.icon(spec, x, y, fbG, fbCol, dim, G)
  local lay = resolveIcon(spec, G)
  if not lay then
    if fbG then R.text(fbG, x, y, dim and C.dgrey or (fbCol or C.white)) end
    return
  end
  local cx, cy = x + 4, y + 4
  local zmin, zmax, smax = math.huge, -math.huge, 0
  for i = 1, #lay do
    local L = lay[i]
    local z = L.z or 0
    if z < zmin then zmin = z end
    if z > zmax then zmax = z end
    local ext = (L.s or 1) + math.max(math.abs(L.dx or 0), math.abs(L.dy or 0)) * 1.4
    if ext > smax then smax = ext end
  end
  local zmid = (zmin + zmax) / 2
  local fit = math.min(1.0, 1.05 / math.max(0.8, smax + (zmax - zmin) * 0.25))
  local px = 11 * fit
  local isz = px / SZ
  for i = 1, #lay do
    local L = lay[i]
    local qi = uiQI[L.g]
    if qi then
      local dz = (L.z or 0) - zmid
      local k = CAMH / math.max(2.5, CAMH - dz * 0.6)
      local s = (L.s or 1) * isz * k * qi.icon
      local lx = cx + (L.dx or 0) * px * k
      local ly = cy + (L.dy or 0) * px * k - dz * 1.0 * fit
      local fs = L.flip and -s or s
      local sh = L.sh or 0.55
      if sh > 0 then
        hudBatch:setColor(0, 0, 0, sh * (dim and 0.5 or 0.85))
        hudBatch:add(qi.q, lx + 0.8, ly + 0.8, L.r or 0, fs, s, qi.ox, qi.oy)
      end
      if dim then
        hudBatch:setColor(C.dgrey[1], C.dgrey[2], C.dgrey[3], 1)
      else
        hudBatch:setColor(L.c[1], L.c[2], L.c[3], 1)
      end
      hudBatch:add(qi.q, lx, ly, L.r or 0, fs, s, qi.ox, qi.oy)
    end
  end
end

function R.text(s, x, y, col, scale, alpha)
  scale = scale or 1
  if R.rects and #s > 0 then R.rects[#R.rects + 1] = { s = s, x = x, y = y, w = #s * 8 * scale, h = 8 * scale } end
  local qScale = scale * (CELL / UI_ASZ)
  hudBatch:setColor(col[1], col[2], col[3], alpha or 1)
  x, y = math.floor(x) + 4 * scale, math.floor(y) + 4 * scale   -- glyphs are placed by their cell centre
  local o = UI_CELL / 2
  for i = 1, #s do
    local c = s:byte(i)
    if c ~= 32 and uiQuads[c] then hudBatch:add(uiQuads[c], x + (i - 1) * 8 * scale, y, 0, qScale, qScale, o, o) end
  end
end
function R.textR(s, x, y, col, scale, alpha) R.text(s, x - #s * 8 * (scale or 1), y, col, scale, alpha) end
function R.textC(s, x, y, col, scale, alpha) R.text(s, x - #s * 4 * (scale or 1), y, col, scale, alpha) end

-- FRAME: WORLD SPACE, THEN UI SPACE ----------------------------------------
-- A frame draws in two spaces. First the world, in canvas px: the screen's
-- shape at least R.MINW x R.MINH, R.view.s window units each. The renderer
-- draws straight to the backbuffer at native resolution, and the bloom buffers
-- stay at a fixed half-logical size (~320x180) so thousands of vector glyphs
-- run at full speed. Then the UI (HUD, menus, title and end screens) in UI
-- units, R.ui.s window units each, R.ui.W x R.ui.H in all. A text cell is 8x8
-- UI units and a line 12.
--
-- On a desktop window a UI unit is a canvas px, as it has always been. On a
-- phone the world shrinks to fit the screen, but a UI unit never drops below
-- UI_MIN_DP dp, so text keeps a readable physical size (capitals at least
-- 10 dp tall) and the layouts flow into the smaller UI space instead. R.uiScale is
-- the player's Text size setting on top, kept from squeezing the UI space below
-- UI_MIN_W x UI_MIN_H. Window units are dp (see R.DP).
local UI_MIN_DP = 1.5
local UI_MIN_W, UI_MIN_H = 360, 180
R.uiScale = 1
R.view = { x = 0, y = 0, s = 1 }
R.ui = {
  s = 1, W = 640, H = 360,
  m = 26,                                     -- screen-edge margin
  safe = { l = 0, t = 0, r = 0, b = 0 },      -- display cutout insets
}
R.inset = { l = 0, t = 0, r = 0, b = 0 }       -- display cutout insets, window units

function R.fit()
  local ww, wh = love.graphics.getDimensions()
  local dpi = love.window.getDPIScale()
  local pw, ph = ww * dpi, wh * dpi
  local s = math.min(pw / R.MINW, ph / R.MINH)          -- device pixels per canvas px
  s = math.max(s, 0.25)
  local W, H = math.ceil(pw / s - 0.01), math.ceil(ph / s - 0.01)
  if W ~= R.W or H ~= R.H or not glowA then
    R.W, R.H = W, H
    if glowA then glowA:release(); glowB:release() end
    glowA = love.graphics.newCanvas(math.max(1, math.ceil(W * GS)), math.max(1, math.ceil(H * GS)))
    glowB = love.graphics.newCanvas(math.max(1, math.ceil(W * GS)), math.max(1, math.ceil(H * GS)))
    glowA:setFilter("linear", "linear"); glowB:setFilter("linear", "linear")
  end
  local v = R.view
  v.s = s / dpi
  v.x, v.y = 0, 0
  -- Android fullscreen draws under camera cutouts: the UI keeps clear of them
  local sx, sy, sw, sh = love.window.getSafeArea()
  local n = R.inset
  n.l, n.t = math.max(0, sx), math.max(0, sy)
  n.r, n.b = math.max(0, ww - sx - sw), math.max(0, wh - sy - sh)
  local u = R.ui
  local us = math.max(v.s, UI_MIN_DP * R.DP) * R.uiScale
  us = math.min(us, math.max(v.s, math.min(ww / UI_MIN_W, wh / UI_MIN_H)))
  u.s, u.W, u.H = us, ww / us, wh / us
  u.m = math.floor(math.max(10, math.min(26, 26 * v.s / us)))   -- the margin keeps its desktop size in dp
  u.safe.l, u.safe.t, u.safe.r, u.safe.b = n.l / us, n.t / us, n.r / us, n.b / us
  return v
end

-- Start a frame in world space.
function R.begin()
  R.fit()
  local inv = R.grade.invert   -- the impact frame turns the void pale
  local br = R.grade.bright    -- and a fade to black takes the daytime haze with it
  love.graphics.clear((BG[1] + (0.9 - BG[1]) * inv) * br, (BG[2] + (0.88 - BG[2]) * inv) * br, (BG[3] + (0.84 - BG[3]) * inv) * br, 1)
  love.graphics.push()
  love.graphics.scale(R.view.s, R.view.s)
  hudBatch:clear()
end
-- Switch from world space to UI space; the rest of the frame is UI.
function R.beginUI()
  love.graphics.pop()
  love.graphics.push()
  love.graphics.scale(R.ui.s, R.ui.s)
end
-- Draw the queued UI text and icons (call before drawing anything over them).
function R.flushHud()
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(hudBatch)
  hudBatch:clear()
end
-- End the frame's UI; what follows draws in window units.
function R.finish()
  R.flushHud()
  love.graphics.pop()
  love.graphics.setColor(1, 1, 1, 1)
end
-- Darken the whole screen (UI space).
function R.veil(a)
  love.graphics.setColor(BG[1], BG[2], BG[3], a)
  love.graphics.rectangle("fill", 0, 0, R.ui.W, R.ui.H)
  love.graphics.setColor(1, 1, 1, 1)
end
-- Window units (a touch, the mouse) to UI units.
function R.toUI(px, py) return px / R.ui.s, py / R.ui.s end

-- Window-space glyph text (touch control labels, cinematic stamps), drawn after R.finish.
function R.screenText(s, cx, cy, scale, col, alpha)
  love.graphics.setColor(col[1], col[2], col[3], alpha or 1)
  local x = math.floor(cx - #s * 4 * scale + 0.5) + 4 * scale
  local y = math.floor(cy - 4 * scale + 0.5) + 4 * scale
  local qScale = scale * (CELL / UI_ASZ)
  local o = UI_CELL / 2
  for i = 1, #s do
    local c = s:byte(i)
    if c ~= 32 and uiQuads[c] then love.graphics.draw(uiAtlas, uiQuads[c], x + (i - 1) * 8 * scale, y, 0, qScale, qScale, o, o) end
  end
  love.graphics.setColor(1, 1, 1, 1)
end

-- UI LAYOUT HELPERS ------------------------------------------------------------
-- Split s into lines of at most n characters, breaking at spaces where it can.
function R.wrap(s, n)
  n = math.max(1, math.floor(n))
  local lines, line = {}, ""
  for word in s:gmatch("%S+") do
    while #word > n do   -- a word longer than a line is cut
      if #line > 0 then lines[#lines + 1] = line; line = "" end
      lines[#lines + 1] = word:sub(1, n); word = word:sub(n + 1)
    end
    if #line == 0 then line = word
    elseif #line + 1 + #word <= n then line = line .. " " .. word
    else lines[#lines + 1] = line; line = word end
  end
  if #line > 0 or #lines == 0 then lines[#lines + 1] = line end
  return lines
end
-- s cut to at most n characters (with ".." when cut).
function R.clip(s, n)
  n = math.floor(n)
  if #s <= n then return s end
  return n >= 3 and (s:sub(1, n - 2) .. "..") or s:sub(1, math.max(0, n))
end

-- The UI area inside the screen-edge margins, clear of display cutouts. The
-- touch controls are an overlay: they draw over the UI and never move it.
-- Returns its left, top, right and bottom edges.
function R.uiArea()
  local u = R.ui
  local f, m = u.safe, u.m
  return f.l + m, f.t + m, u.W - f.r - m, u.H - f.b - m
end

-- HUD -------------------------------------------------------------------------
local LH = 12     -- HUD line pitch
-- MINIMAP --------------------------------------------------------------
-- A tiny map in the top-left that fills in as the player explores (G.seen).
-- Only pathways are drawn; the sole markers are unopened chests, unopened
-- doors, the way down and the player. Rebuilt only when something changes.
-- Two canvas px per map tile: it keeps the world's scale, not the text's.
local MS = 2
local mmData, mmImg
-- HUD work kept between frames (one table: this file is at Lua's limit of 200 locals).
-- marks: tile indices that carry a minimap marker, found in mmRebuild; map/depth/turn/px/py:
-- what the minimap was last built for; near, nearMap, nearTurn, nearAt: the nearby list.
local hud = { marks = {} }
local MM_FLOOR = { 0.44, 0.40, 0.35 }
local MM_WATER = { sea = { 0.10, 0.20, 0.36 }, surf = { 0.20, 0.38, 0.52 }, beach = { 0.58, 0.52, 0.38 } }
local MM_MARK = {
  chest = C.orange, gchest = C.yellow, door = C.cyan, stairs = C.white,
}
local function mmRebuild(G)
  local m = G.map
  if not mmData or mmData:getWidth() ~= m.w or mmData:getHeight() ~= m.h then
    if mmImg then mmImg:release() end
    mmData = love.image.newImageData(m.w, m.h)
    mmImg = love.graphics.newImage(mmData)
    mmImg:setFilter("nearest", "nearest")
  end
  for y = 1, m.h do for x = 1, m.w do
    local i = (y - 1) * m.w + x
    local t = m.t[i]
    if G.seen[i] and (Gen.walk[t] or not Gen.opaque[t]) and t ~= "void" then
      local f = MM_WATER[t] or MM_FLOOR
      mmData:setPixel(x - 1, y - 1, f[1], f[2], f[3], 1)
    else
      mmData:setPixel(x - 1, y - 1, 0, 0, 0, 0)
    end
  end end
  local marks, n = hud.marks, 0
  for i = 1, m.w * m.h do if G.seen[i] and MM_MARK[m.t[i]] then n = n + 1; marks[n] = i end end
  for i = #marks, n + 1, -1 do marks[i] = nil end
  mmImg:replacePixels(mmData)
end

-- Draws the minimap with its top-left at UI (x, y); returns its width and height.
-- The whole map, backing and markers included, is 30% transparent so the level shows through.
local MM_ALPHA = 0.7
-- The nearby list rescans and sorts the tiles around the hero: refresh it a few
-- times a second (and at once on a new turn or map), not every frame.
R.NEAR_EVERY = 0.15
function R.nearby(G)
  local now = love.timer.getTime()
  if not hud.near or G.map ~= hud.nearMap or G.turn ~= hud.nearTurn or now - hud.nearAt > R.NEAR_EVERY or now < hud.nearAt then
    hud.near, hud.nearMap, hud.nearTurn, hud.nearAt = Game.nearby(), G.map, G.turn, now
  end
  return hud.near
end

R.mmBig = false   -- M / the controller's Back: the minimap drawn large (up to half the screen wide)
function R.drawMinimap(G, x, y)
  local m = G.map
  if m ~= hud.map or G.depth ~= hud.depth or G.turn ~= hud.turn or G.p.x ~= hud.px or G.p.y ~= hud.py then
    hud.map, hud.depth, hud.turn, hud.px, hud.py = m, G.depth, G.turn, G.p.x, G.p.y
    mmRebuild(G)
  end
  local ts = MS * R.view.s / R.ui.s     -- one tile, UI units
  if R.mmBig then   -- zoomed: as large as fits in half the width and 60% of the height, never smaller
    ts = math.max(ts, math.min(R.ui.W * 0.5 / m.w, R.ui.H * 0.6 / m.h))
  end
  local k = ts / MS                      -- marker sizes were drawn for 2 px tiles
  local w, h = m.w * ts, m.h * ts
  local lg = love.graphics
  lg.setColor(0, 0, 0, 0.85 * MM_ALPHA)
  lg.rectangle("fill", x - 3 * k, y - 3 * k, w + 6 * k, h + 6 * k)
  lg.setColor(C.dgrey[1], C.dgrey[2], C.dgrey[3], 0.6 * MM_ALPHA)
  lg.rectangle("line", x - 2.5 * k, y - 2.5 * k, w + 5 * k, h + 5 * k)
  lg.setColor(1, 1, 1, MM_ALPHA)
  lg.draw(mmImg, x, y, 0, ts, ts)
  -- markers: a 3x3 dot centred on the tile so they read at this size
  local pulse = 0.75 + 0.25 * math.sin(love.timer.getTime() * 4)
  local marks = hud.marks
  for j = 1, #marks do
    local i = marks[j]
    local col = MM_MARK[m.t[i]]
    if col then
      local tx, ty = (i - 1) % m.w, math.floor((i - 1) / m.w)
      local a = m.t[i] == "stairs" and pulse or 1
      lg.setColor(col[1], col[2], col[3], a * MM_ALPHA)
      lg.rectangle("fill", x + tx * ts - 0.5 * k, y + ty * ts - 0.5 * k, ts + k, ts + k)
    end
  end
  local p = G.p
  local blink = (love.timer.getTime() * 2) % 1 < 0.7 and 1 or 0.35
  lg.setColor(C.red[1], C.red[2], C.red[3], blink * MM_ALPHA)
  lg.rectangle("fill", x + (p.x - 1) * ts - k, y + (p.y - 1) * ts - k, ts + 2 * k, ts + 2 * k)
  lg.setColor(1, 1, 1, 1)
  return w, h
end

local MANA_BLUE = { 0.30, 0.56, 1.0 }
-- The stat stack (bottom-left), as rows from the bottom up. Each row is a draw
-- function of (x, y) and its width; `drop` rows give way first when the screen
-- is too short (relics, then charms), from the top of the stack down.
local function statRows(G)
  local p = G.p
  local rows = {}
  local function add(w, f, drop) rows[#rows + 1] = { w = w, f = f, drop = drop } end
  local function text(s, col) add(#s * 8, function(x, y) R.text(s, x, y, col) end) end
  text("hp " .. p.hp .. "/" .. p.maxhp, C.red)
  add(24 + p.maxen * 8, function(x, y)
    R.text("en", x, y, C.yellow)
    for i = 1, p.maxen do R.text(GL.PIP, x + 16 + i * 8, y, i <= p.en and C.yellow or C.dgrey) end
  end)
  if p.maxMana > 0 then -- the Mage's charges
    add(22 + p.maxMana * 10, function(x, y)
      R.text("mp", x, y, C.blue)
      for i = 1, p.maxMana do -- one ampule per charge: blue when ready, grey when spent
        R.text(GL.AMPULE, x + 14 + i * 10, y, i <= p.mana and MANA_BLUE or C.dgrey)
      end
    end)
  end
  if Game.hero().fury then -- the Warrior's Fury: red pips, all lit while Berserk
    add(24 + Game.furyMax() * 8, function(x, y)
      R.text("fy", x, y, C.red)
      for i = 1, Game.furyMax() do R.text(GL.PIP, x + 16 + i * 8, y, ((p.berserk or 0) > 0 or i <= (p.fury or 0)) and C.red or C.dgrey) end
    end)
  end
  local lv, xp = "lv " .. p.lv, "(" .. p.xp .. "/" .. Game.xpNeed(p.lv) .. ")"
  add((#lv + 1 + #xp) * 8, function(x, y)
    R.text(lv, x, y, C.white)
    R.text(xp, x + (#lv + 1) * 8, y, C.gold)
  end)
  local function item(it, dim, drop)
    local g, col = Game.itemGlyph(it)
    local name = Game.itemName(it)
    if it.id == "bow" then local a = Game.has("arrows"); name = name .. " (" .. (a and a.n or 0) .. ")" end
    local low = it.dur and it.dur <= Game.LOW_DUR
    add(16 + #name * 8, function(x, y)
      R.icon("item:" .. it.id, x, y, g, col, false, G)
      R.text(name, x + 16, y, low and C.red or (dim and C.grey or C.white))
    end, drop)
  end
  for _, s in ipairs { "armor", "shield", "bow", "wand", "grapple", "weapon" } do if p[s] then item(p[s]) end end
  if Game.fists() then   -- the Monk, bare-handed: his fists are his weapon
    local f = "Fists " .. Game.FIST_DMG[1] .. "-" .. Game.FIST_DMG[2]
    add(16 + #f * 8, function(x, y) R.text("*", x + 4, y, C.gold); R.text(f, x + 16, y, C.white) end)
  end
  if p.dagger and p.dagger ~= p.weapon then
    local g, col = Game.itemGlyph(p.dagger)
    local dn = Game.daggerCount()
    if p.weapon and p.weapon.id == "dagger" then dn = dn - (p.weapon.n or 1) end
    local name = Game.itemName(p.dagger) .. (dn > 1 and (" (" .. dn .. ")") or "")
    local low = p.dagger.dur and p.dagger.dur <= Game.LOW_DUR
    add(16 + #name * 8, function(x, y)
      R.icon("item:dagger", x, y, g, col, false, G)
      R.text(name, x + 16, y, low and C.red or C.white)
    end)
  end
  for i = #p.bag, 1, -1 do if D.items[p.bag[i].id].kind == "charm" then item(p.bag[i], true, 2) end end
  for id, n in pairs(p.relics) do -- relics: hero power-ups held for the run
    local d = D.items[id]
    local name = d.name .. (n > 1 and (" x" .. n) or "")
    add(16 + #name * 8, function(x, y)
      R.icon("item:" .. id, x, y, d.g, d.col, false, G)
      R.text(name, x + 16, y, C.grey)
    end, 1)
  end
  local els = Game.enchants()   -- enchantments: one icon and name each, on one row
  if #els > 0 then
    local w = 0
    for _, el in ipairs(els) do w = w + 16 + #Game.ENCH_NAME[el] * 8 + 6 end
    add(w, function(x, y)
      for _, el in ipairs(els) do
        local id = Game.ENCH_ITEM[el]
        local d = D.items[id]
        R.icon("item:" .. id, x, y, d.g, d.col, false, G)
        R.text(Game.ENCH_NAME[el], x + 16, y, d.col)
        x = x + 16 + #Game.ENCH_NAME[el] * 8 + 6
      end
    end)
  end
  for _, b in ipairs(D.bargains) do   -- Dark Altar curses, in red
    if p.curses and p.curses[b.id] then
      add(16 + #b.name * 8, function(x, y) R.text("T", x + 2, y, C.red); R.text(b.name, x + 16, y, C.red) end, 1)
    end
  end
  if G.omen then local s = "Omen: " .. G.omen.name; add(#s * 8, function(x, y) R.text(s, x, y, G.omen.col) end, 1) end
  local hn, hc = Game.hungerName()
  if hn then text(hn, hc) end
  if (p.berserk or 0) > 0 then text("BERSERK " .. p.berserk, C.red) end
  if (p.burn or 0) > 0 then text("Burning", C.ember) end
  if (p.wet or 0) > 0 then text("Wet", C.blue) end
  if p.slow > 0 then text("Slowed", C.cyan) end
  if p.poison > 0 then text("Poisoned", C.lime) end
  if p.regen > 0 then text("Mending", C.green) end
  if p.sneak then text("Sneaking", C.teal) end
  return rows
end
-- Keep at most n rows, letting `drop` rows go first (lowest drop rank, topmost first).
local function fitRows(rows, n)
  for rank = 1, 2 do
    for i = #rows, 1, -1 do
      if #rows <= n then return rows end
      if rows[i].drop == rank then table.remove(rows, i) end
    end
  end
  while #rows > math.max(0, n) do table.remove(rows) end
  return rows
end

-- QUICK BAR: the throwables (game.lua Game.quickbar) in a row of small slots, the
-- hero's own ranged weapon first and set apart. The pick is framed in white; a slot
-- out of ammo is dimmed. Returns the bar's top (UI units), or nil with nothing to show.
-- R.quickRects: the slots' boxes, for taps (main.lua).
function R.drawQuickbar(G, yb)
  local QW, QH, QGAP = 30, 18, 3
  R.quickRects = nil
  local list, sel = Game.quickbar()
  if #list == 0 then return nil end
  local u = R.ui
  local split = list[1].primary and #list > 1 and 6 or 0
  local w = #list * QW + (#list - 1) * QGAP + split
  local x = math.floor(u.W / 2 - w / 2)
  local y = math.floor(yb - QH)
  local lg = love.graphics
  R.flushHud()
  R.quickRects = {}
  local boxes = {}
  for i, e in ipairs(list) do
    boxes[i] = x
    R.quickRects[i] = { x = x, y = y, w = QW, h = QH }
    lg.setColor(0, 0, 0, 0.45)
    lg.rectangle("fill", x, y, QW, QH, 3, 3)
    lg.setLineWidth(i == sel and 1.5 or 1)
    if i == sel then lg.setColor(1, 1, 1, 0.9) else lg.setColor(0.6, 0.58, 0.55, 0.35) end
    lg.rectangle("line", x + 0.5, y + 0.5, QW - 1, QH - 1, 3, 3)
    x = x + QW + QGAP + (i == 1 and split or 0)
  end
  lg.setColor(1, 1, 1, 1)
  for i, e in ipairs(list) do
    local bx = boxes[i]
    local out = e.n ~= nil and e.n <= 0
    local d = D.items[e.it and e.it.id or e.id] or D.items[e.id]
    local iy = y + QH / 2 - 4
    if e.n then
      R.icon("item:" .. e.id, bx + 3, iy, d and d.g, d and d.col, out, G)
      local ns = tostring(math.min(99, e.n))
      R.text(ns, bx + QW - 3 - #ns * 8, iy, out and C.red or (i == sel and C.white or C.grey))
    else
      R.icon("item:" .. e.id, bx + QW / 2 - 4, iy, d and d.g, d and d.col, false, G)
    end
  end
  return y
end

function R.drawHud(G)
  local p = G.p
  local u = R.ui
  local EL, ER = u.m + u.safe.l, u.m + u.safe.r     -- screen-edge insets
  local TP, TR = u.m + u.safe.t, u.W - ER
  -- top-right: coins, depth, clock
  local gs = tostring(p.gold)
  R.textR(gs, TR, TP, C.white)
  R.textR(GL.COIN, TR - #gs * 8 - 4, TP, C.gold)
  R.textR("depth " .. G.depth, TR, TP + LH, C.grey)
  local hr, dayN = Game.clock()
  local dl = Game.daylight()
  local icon = dl > 0.5 and "*" or ")"
  local clock = string.format("day %d  %02d:%02d", dayN, math.floor(hr), math.floor((hr % 1) * 60))
  R.textR(clock, TR, TP + 2 * LH, C.grey)
  R.textR(icon, TR - #clock * 8 - 4, TP + 2 * LH, dl > 0.5 and C.yellow or C.cyan)
  local infoW = (#clock + 2) * 8
  -- top-left: the minimap; the message wraps beside it, or below it when the gap is too narrow
  local mw, mh = R.drawMinimap(G, EL, TP)
  local topL = TP + mh                                -- the left column's top content ends here
  if G.msgT > 0 then
    local mx, my = EL + mw + 12, TP
    local maxW = TR - infoW - 12 - mx
    if maxW < 160 then mx, my, maxW = EL, TP + mh + 10, TR - infoW - 12 - EL end
    local lines = R.wrap(G.message, maxW / 8)
    for i = 1, math.min(3, #lines) do R.text(lines[i], mx, my + (i - 1) * LH, C.white, 1, math.min(1, G.msgT)) end
    if my > TP then topL = my + math.min(3, #lines) * LH - 4 end
  end
  -- bottom-left: the stat stack, built upward, as many rows as fit under the minimap
  local bottom = u.H - u.m - u.safe.b - 8
  local rows = statRows(G)
  local lx, ly = EL, bottom
  rows = fitRows(rows, math.max(0, math.floor((ly - topL - 8) / LH) + 1))
  local lw = 0
  for _, r in ipairs(rows) do lw = math.max(lw, r.w) end
  local leftEnd = lx + lw                              -- the stack's right edge
  local y = ly
  for _, r in ipairs(rows) do r.f(lx, y); y = y - LH end
  local leftTop = ly - (#rows - 1) * LH
  -- bottom-right: what is nearby, as many as fit under the top-right block,
  -- with names cut short rather than run into the stat stack
  local near = R.nearby(G)
  local shown = math.min(#near, math.max(0, math.floor((bottom - (TP + 3 * LH + 8)) / LH) + 1))
  local chars = math.floor((u.W - ER - leftEnd - 16 - 14) / 8)
  local wmax = 0
  for i = 1, shown do wmax = math.max(wmax, math.min(chars, #near[i].name)) end
  local nx = u.W - ER - wmax * 8
  local ny = bottom - (shown - 1) * LH
  local rightStart, rightTop = nx - 14, ny
  for i = 1, shown do
    local n = near[i]
    R.icon(n.icon, nx - 14, ny, n.g, n.col, false, G)
    R.text(R.clip(n.name, chars), nx, ny, C.white)
    ny = ny + LH
  end
  -- the quick bar: bottom centre, over the touch overlay's opacity pill if it's showing
  local qTop = R.drawQuickbar(G, R.quickBottom or (bottom + 10))
  -- area name: bottom centre, lifted over any stack it would cross (and over the quick bar)
  if G.areaT > 0 then
    local name = G.map.name
    local by = qTop and math.min(bottom, qTop - LH) or bottom
    local x0, x1 = u.W / 2 - #name * 4 - 8, u.W / 2 + #name * 4 + 8
    if #rows > 0 and x0 < leftEnd and by + 8 > leftTop then by = math.min(by, leftTop - LH - 4) end
    if shown > 0 and x1 > rightStart and by + 8 > rightTop then by = math.min(by, rightTop - LH - 4) end
    R.textC(name, u.W / 2, by, C.white, 1, math.min(1, G.areaT))
    if G.omen then R.textC(G.omen.name:upper(), u.W / 2, by - LH, G.omen.col, 1, math.min(1, G.areaT)) end   -- the floor's omen, above its name
  end
end

return R
