-- Portraits: one stacked-glyph design drawn alone, filling a square image at high
-- resolution. The codex shows them (Pt.get, papercraft style, drawn on demand and
-- cached); main.lua also runs this as a tool when GD_PORTRAIT is set, writing
-- PNG(s) to the save folder and quitting.
--
--   GD_PORTRAIT=player            the hero (GD_GEAR picks the loadout, default dagger)
--   GD_PORTRAIT=mon:mummy         a monster       GD_PORTRAIT=item:sundisk   an item
--   GD_PORTRAIT=terrain:statue    a terrain piece    GD_PORTRAIT=hero:mage  another hero
--   GD_PORTRAIT=all               every character, monster and item
-- GD_PORTRAIT_SIZE (default 1024) sets the image size.
-- GD_PORTRAIT_STYLE=paper draws each layer as a cut-paper piece instead (see paperRender).
-- GD_PORTRAIT_VIEW=top|angle renders just that view.
--
-- Same projection as the game (render.lua put/drawStack): a camera CAMH tiles up,
-- each layer scaled by k = CAMH / (CAMH - z), drop shadows and glow; but the
-- glyphs are rasterised from the fonts at full size instead of the 32 px atlas.
-- Each design gets two views: from straight above (as the hero is seen in play)
-- and from a little to the south, which fans the layers out to show the stack.
local STK = require "glyphs"

local Pt = {}
local CAMH = 9
local EM = 256              -- font size the glyphs are rasterised at
local SIZE = tonumber(os.getenv("GD_PORTRAIT_SIZE") or "") or 1024
local FILL = 0.86           -- how much of the frame the design spans
local VIEWS = { { name = "top", lean = 0 }, { name = "angle", lean = 4 } }

local fonts, ink = {}, {}

-- One pixel per unit, always. On high-density screens (phones) LÖVE otherwise
-- makes canvases and fonts at the display's DPI scale, so a canvas asked for at
-- 512 holds 1300+ pixels and the ink measured in inkOf lands in the wrong place.
local function newCanvas(w, h) return love.graphics.newCanvas(w, h, { dpiscale = 1 }) end

-- the inked box of a glyph, relative to where love.graphics.print puts it
local function inkOf(key)
  if ink[key] then return ink[key] end
  local f, g = key:match("^(%a+):(.+)$")
  local fo = fonts[f]
  local c = newCanvas(EM * 2, EM * 2)
  love.graphics.setCanvas(c)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.setFont(fo)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.print(g, EM / 2, EM / 2)
  love.graphics.setCanvas()
  local d = c:newImageData()
  local x0, y0, x1, y1 = math.huge, math.huge, -1, -1
  for y = 0, EM * 2 - 1 do for x = 0, EM * 2 - 1 do
    local _, _, _, a = d:getPixel(x, y)
    if a > 0.5 then
      if x < x0 then x0 = x end; if x > x1 then x1 = x end
      if y < y0 then y0 = y end; if y > y1 then y1 = y end
    end
  end end
  c:release()
  if x1 < 0 then x0, y0, x1, y1 = EM / 2, EM / 2, EM, EM end
  -- origin (centre of ink) in print coordinates, and the ink half-size
  local e = { fo = fo, g = g, ox = (x0 + x1 + 1) / 2 - EM / 2, oy = (y0 + y1 + 1) / 2 - EM / 2,
    hw = (x1 - x0 + 1) / 2, hh = (y1 - y0 + 1) / 2 }
  ink[key] = e
  return e
end

-- the hero as play draws him: body layers with the gear slotted in (render.lua playerStack)
-- hero: nil/"warrior", "mage" or "amazon"; gear defaults to that hero's starting kit
local KIT = { warrior = "sword", mage = "wand,dagger", amazon = "bow,dagger", hook = "sword,grapple", monk = "" }
local function heroStack(gear, hero)
  local w, sh, bow, wand, pack, grap
  for id in (gear or KIT[hero or "warrior"]):gmatch("[^,]+") do
    if id == "shield" then sh = true elseif id == "bow" then bow = true elseif id == "wand" then wand = true
    elseif id == "pack" then pack = true elseif id == "grapple" then grap = true
    elseif id == "mirror" or id == "lantern" or id == "lantern_shut" then sh = id
    elseif id ~= "none" then w = id end
  end
  local body, gr, split = STK.heroes[hero] or STK.player, STK.gear, STK.heroSplit[hero] or STK.playerSplit
  local lay = {}
  local function add(t) if t then for _, L in ipairs(t) do lay[#lay + 1] = L end end end
  for i = 1, split do
    lay[#lay + 1] = body[i]
    if i == 2 and pack then add(gr.pack) end
    if i == 2 and bow and sh then add(gr.bow_back) end
  end
  add(w and gr[w])
  if grap then add(gr.grapple) elseif wand then add(gr.wand) elseif sh then add(gr[sh == true and "shield" or sh]) elseif bow then add(gr.bow_hand) end
  for i = split + 1, #body do lay[#lay + 1] = body[i] end
  return lay, 1.4
end

local function loadFonts()
  if fonts.cjk then return end
  fonts.cjk = love.graphics.newFont("fonts/glyphs-cjk.otf", EM, "normal", 1)
  fonts.sym = love.graphics.newFont("fonts/glyphs-sym.ttf", EM, "normal", 1)
  fonts.cjk:setFilter("linear", "linear"); fonts.sym:setFilter("linear", "linear")
end

local function resolve(name)
  if name == "player" then return heroStack(os.getenv("GD_GEAR")) end
  local kind, id = name:match("^(%a+):(.+)$")
  if kind == "mon" and STK.mon[id] then return STK.mon[id], 1.4 * (STK.monZoom[id] or 1) end
  if kind == "item" and STK.item[id] then return STK.item[id], 1 end
  if kind == "terrain" and STK.terrain[id] then return STK.terrain[id], 1 end
  if kind == "hero" and (STK.heroes[id] or id == "warrior") then return heroStack(os.getenv("GD_GEAR"), id) end
  error("no design called " .. tostring(name))
end

-- project every layer (and its shadow) at 1 px per tile around the origin
local function project(lay, zoom, lean)
  local out = {}
  for _, L in ipairs(lay) do
    local k = CAMH / (CAMH - L.z)
    local e = inkOf(L.g)
    local s = (L.s or 1) * zoom * k / EM          -- screen px per font px, at 1 px per tile
    out[#out + 1] = {
      e = e, c = L.c, glow = L.glow or 0, rot = L.r or 0, flip = L.flip and -1 or 1, sh = L.sh or 0.55, z = L.z,
      x = (L.dx or 0) * zoom * k, y = (L.dy or 0) * zoom * k - lean * (k - 1), s = s,
      so = (2.5 * k + L.z * 3) / 52,              -- drop-shadow offset in tiles, as in play
    }
  end
  return out
end

local blur
local BLUR_SRC = [[
extern vec2 dir;
vec4 effect(vec4 c, Image t, vec2 uv, vec2 sc) {
  vec4 s = Texel(t, uv) * 0.227027;
  s += (Texel(t, uv + dir * 1.384615) + Texel(t, uv - dir * 1.384615)) * 0.316216;
  s += (Texel(t, uv + dir * 3.230769) + Texel(t, uv - dir * 3.230769)) * 0.070270;
  return s * c;
}
]]

local function render(lay, zoom, lean, file)
  local P = project(lay, zoom, lean)
  -- fit: bounds of all ink (rotation ignored: a glyph's half-diagonal is used when rotated)
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, q in ipairs(P) do
    local hw, hh = q.e.hw * q.s, q.e.hh * q.s
    if q.rot ~= 0 then local r = math.sqrt(hw * hw + hh * hh); hw, hh = r, r end
    x0, x1 = math.min(x0, q.x - hw), math.max(x1, q.x + hw + q.so * q.sh)
    y0, y1 = math.min(y0, q.y - hh), math.max(y1, q.y + hh + q.so * q.sh)
  end
  local U = SIZE * FILL / math.max(x1 - x0, y1 - y0)   -- px per tile
  local cx, cy = SIZE / 2 - (x0 + x1) / 2 * U, SIZE / 2 - (y0 + y1) / 2 * U

  local main = newCanvas(SIZE, SIZE)
  local GW = math.floor(SIZE / 2)
  local ga, gb = newCanvas(GW, GW), newCanvas(GW, GW)
  ga:setFilter("linear", "linear"); gb:setFilter("linear", "linear")
  love.graphics.setCanvas(main)
  love.graphics.clear(0, 0, 0, 1)
  -- draw a layer centred on its ink (print() origin is the glyph's top-left)
  local function glyph(q, ox, oy, mul, scale)
    local e = q.e
    love.graphics.setFont(e.fo)
    local m = mul or 1
    local s = q.s * U * m * (scale or 1)
    love.graphics.print(e.g, (cx + q.x * U) * m + ox, (cy + q.y * U) * m + oy, q.rot, s * q.flip, s, e.ox, e.oy)
  end
  for _, q in ipairs(P) do
    if q.sh > 0 then
      local o = q.so * U
      love.graphics.setColor(0, 0, 0, q.sh)
      glyph(q, o, o)
    end
    love.graphics.setColor(q.c[1], q.c[2], q.c[3], 1)
    glyph(q, 0, 0)
  end
  -- glow: glowing layers, blurred at half size, added on top
  love.graphics.setCanvas(ga)
  love.graphics.clear(0, 0, 0, 0)
  local any = false
  for _, q in ipairs(P) do
    if q.glow > 0 then
      any = true
      love.graphics.setColor(q.c[1] * q.glow, q.c[2] * q.glow, q.c[3] * q.glow, 1)
      glyph(q, 0, 0, 0.5, 1.15)
    end
  end
  if any then
    blur = blur or love.graphics.newShader(BLUR_SRC)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(blur)
    local px = 1 / GW
    for _ = 1, 3 do
      love.graphics.setCanvas(gb); love.graphics.clear(0, 0, 0, 0)
      blur:send("dir", { px * 3, 0 }); love.graphics.draw(ga)
      love.graphics.setCanvas(ga); love.graphics.clear(0, 0, 0, 0)
      blur:send("dir", { 0, px * 3 }); love.graphics.draw(gb)
    end
    love.graphics.setShader()
    love.graphics.setCanvas(main)
    love.graphics.setBlendMode("add")
    love.graphics.setColor(1.5, 1.5, 1.5, 1)
    love.graphics.draw(ga, 0, 0, 0, 2, 2)
    love.graphics.setBlendMode("alpha")
  end
  love.graphics.setCanvas()
  love.graphics.setColor(1, 1, 1, 1)
  main:newImageData():encode("png", file)
  print("PORTRAIT", love.filesystem.getSaveDirectory() .. "/" .. file)
  main:release(); ga:release(); gb:release()
end

-- PAPERCRAFT -----------------------------------------------------------------
-- Each layer is a piece of matte paper: a soft shadow cast on everything below
-- (further off for pieces raised higher), a pale cut edge catching the light from
-- the top-left, and a fibrous texture. Glowing layers become brighter paper. The
-- backdrop is a dark textured card so the shadows read.
local PAPER_SRC = [[
extern Image grain;
extern vec2 size;
extern float amt;
vec4 effect(vec4 c, Image t, vec2 uv, vec2 sc) {
  float a = Texel(t, uv).a;
  float n = Texel(grain, sc / size).r;
  return vec4(c.rgb * (1.0 - amt + amt * 2.0 * n), c.a * a);
}
]]
local paperSh, grain

-- paper grain: soft blotches plus fine fibres, values around 0.5
local function makeGrain(n)
  local d = love.image.newImageData(n, n)
  local rnd = love.math.random
  local cells = {}
  local G = 48
  for i = 0, G * G - 1 do cells[i] = rnd() end
  local function blotch(x, y)
    local fx, fy = x / n * (G - 1), y / n * (G - 1)
    local i, j = math.floor(fx), math.floor(fy)
    local tx, ty = fx - i, fy - j
    local a = cells[j * G + i] + (cells[j * G + i + 1] - cells[j * G + i]) * tx
    local b = cells[(j + 1) * G + i] + (cells[(j + 1) * G + i + 1] - cells[(j + 1) * G + i]) * tx
    return a + (b - a) * ty
  end
  d:mapPixel(function(x, y)
    local v = 0.42 + blotch(x, y) * 0.12 + rnd() * 0.08
    return v, v, v, 1
  end)
  for _ = 1, n * 3 do  -- fibres: short pale strands in random directions
    local x, y, a = rnd() * n, rnd() * n, rnd() * math.pi
    local len, lift = 6 + rnd() * 18, 0.06 + rnd() * 0.08
    for t = 0, len do
      local px, py = math.floor(x + math.cos(a) * t) % n, math.floor(y + math.sin(a) * t) % n
      local r = d:getPixel(px, py)
      r = math.min(1, r + lift)
      d:setPixel(px, py, r, r, r, 1)
    end
  end
  local img = love.graphics.newImage(d)
  img:setWrap("repeat", "repeat")
  img:setFilter("linear", "linear")
  return img
end

local function mix(c, w, t) return { c[1] + (w[1] - c[1]) * t, c[2] + (w[2] - c[2]) * t, c[3] + (w[3] - c[3]) * t } end
local function matte(c, glow)
  local gy = (c[1] + c[2] + c[3]) / 3
  local m = { gy + (c[1] - gy) * 0.85, gy + (c[2] - gy) * 0.85, gy + (c[3] - gy) * 0.85 }
  if glow > 0 then m = mix(m, { 1, 1, 0.92 }, math.min(0.35, glow * 0.3)) end
  return m
end

-- Build a papercraft portrait as separate pieces, so it can be re-composed every
-- frame with the layers sliding against each other (the codex card tilts with the
-- phone). Returns { size, bg = card canvas, layers = { { c = canvas, x, y, z } } }:
-- each layer canvas is cropped to that piece (its shadow, cut edge and face) and
-- sits at x, y on the card. sil: a silhouette in dark paper (undiscovered entries).
local function buildPaper(lay, zoom, lean, SIZE, sil, fill)
  local P = project(lay, zoom, lean)
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, q in ipairs(P) do
    local hw, hh = q.e.hw * q.s, q.e.hh * q.s
    if q.rot ~= 0 then local r = math.sqrt(hw * hw + hh * hh); hw, hh = r, r end
    q.hw, q.hh = hw, hh
    x0, x1 = math.min(x0, q.x - hw), math.max(x1, q.x + hw)
    y0, y1 = math.min(y0, q.y - hh), math.max(y1, q.y + hh)
  end
  local U = SIZE * (fill or FILL) / math.max(x1 - x0, y1 - y0)
  local cx, cy = SIZE / 2 - (x0 + x1) / 2 * U, SIZE / 2 - (y0 + y1) / 2 * U
  paperSh = paperSh or love.graphics.newShader(PAPER_SRC)
  grain = grain or makeGrain(512)
  blur = blur or love.graphics.newShader(BLUR_SRC)
  paperSh:send("grain", grain)
  paperSh:send("size", { 512, 512 })

  love.graphics.push("all")
  local out = { size = SIZE, layers = {} }
  -- backdrop card
  local bg = newCanvas(SIZE, SIZE)
  bg:setFilter("linear", "linear")
  love.graphics.setCanvas(bg)
  love.graphics.clear(0.13, 0.12, 0.115, 1)
  love.graphics.setShader(paperSh); paperSh:send("amt", 0.35)
  love.graphics.setColor(0.17, 0.16, 0.15, 1)
  love.graphics.rectangle("fill", 0, 0, SIZE, SIZE)
  love.graphics.setShader()
  out.bg = bg

  local edge = math.max(2, SIZE / 340)      -- width of the pale cut edge
  local prevZ = 0
  for i, q in ipairs(P) do
    local lift = 0.35 + math.max(0, q.z - prevZ) * 2 + 0.12 * i
    local off = SIZE / 120 * lift
    -- this piece's box on the card: ink, cut edge, shadow offset and blur spread
    local pad = edge * 2 + 8 + SIZE / 60
    local bx0 = math.floor(cx + (q.x - q.hw) * U - pad)
    local by0 = math.floor(cy + (q.y - q.hh) * U - pad)
    local bw = math.ceil(q.hw * 2 * U + pad * 2 + off * 0.6)
    local bh = math.ceil(q.hh * 2 * U + pad * 2 + off)
    bw, bh = bw + bw % 2, bh + bh % 2
    local px0, py0 = cx - bx0, cy - by0     -- design origin inside this canvas
    local function glyph(ox, oy, m)
      local e = q.e
      love.graphics.setFont(e.fo)
      m = m or 1
      local sz = q.s * U * m
      love.graphics.print(e.g, (px0 + q.x * U) * m + ox, (py0 + q.y * U) * m + oy, q.rot, sz * q.flip, sz, e.ox, e.oy)
    end
    local lc = newCanvas(bw, bh)
    lc:setFilter("linear", "linear")
    local hw2, hh2 = bw / 2, bh / 2
    local sa, sb = newCanvas(hw2, hh2), newCanvas(hw2, hh2)
    sa:setFilter("linear", "linear"); sb:setFilter("linear", "linear")
    -- 1. soft shadow on what is already down; raised pieces throw it further
    love.graphics.setCanvas(sa); love.graphics.clear(0, 0, 0, 0)
    love.graphics.setColor(0, 0, 0, 1)
    glyph(off * 0.6 * 0.5, off * 0.5, 0.5)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(blur)
    for _ = 1, 2 do          -- 2.2 texel steps, as on the full card
      love.graphics.setCanvas(sb); love.graphics.clear(0, 0, 0, 0)
      blur:send("dir", { 2.2 / hw2, 0 }); love.graphics.draw(sa)
      love.graphics.setCanvas(sa); love.graphics.clear(0, 0, 0, 0)
      blur:send("dir", { 0, 2.2 / hh2 }); love.graphics.draw(sb)
    end
    love.graphics.setShader()
    love.graphics.setCanvas(lc)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setColor(1, 1, 1, 0.8)
    love.graphics.draw(sa, 0, 0, 0, 2, 2)
    -- 2. the cut edge: a paler rim, showing most along the top-left
    local c = sil and { 0.075, 0.07, 0.068 } or matte(q.c, q.glow)
    local rim = sil and { 0.2, 0.19, 0.18 } or mix(c, { 1, 0.98, 0.92 }, 0.55)
    love.graphics.setShader(paperSh); paperSh:send("amt", 0.12)
    love.graphics.setColor(rim[1], rim[2], rim[3], 1)
    for a = 0, 11 do
      local ang = a / 12 * math.pi * 2
      glyph(math.cos(ang) * edge, math.sin(ang) * edge)
    end
    glyph(-edge * 1.6, -edge * 1.6)
    -- 3. the paper face, slightly darker toward the bottom-right edge
    local dk = mix(c, { 0, 0, 0 }, 0.25)
    love.graphics.setColor(dk[1], dk[2], dk[3], 1)
    glyph(edge * 0.7, edge * 0.7)
    paperSh:send("amt", 0.22)
    love.graphics.setColor(c[1], c[2], c[3], 1)
    glyph(0, 0)
    love.graphics.setShader()
    sa:release(); sb:release()
    out.layers[#out.layers + 1] = { c = lc, x = bx0, y = by0, z = q.z }
    prevZ = q.z
  end
  love.graphics.pop()
  return out
end

local function freePaper(pp)
  pp.bg:release()
  for _, l in ipairs(pp.layers) do l.c:release() end
end

-- Draw the card with its pieces onto the current canvas at 0,0. tx, ty (-1..1):
-- tilt; raised pieces slide against the ones below (by height), the way stacks
-- lean in play.
local PARALLAX = 0.065      -- slide of a piece 1 tile up, as a share of the card, at full tilt
local function composePaper(pp, tx, ty)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(pp.bg, 0, 0)
  local k = PARALLAX * pp.size
  for _, l in ipairs(pp.layers) do
    love.graphics.draw(l.c, l.x - tx * l.z * k, l.y - ty * l.z * k)
  end
end

local function paperDraw(lay, zoom, lean, SIZE, sil, fill)
  local pp = buildPaper(lay, zoom, lean, SIZE, sil, fill)
  love.graphics.push("all")
  local main = newCanvas(SIZE, SIZE)
  love.graphics.setCanvas(main)
  composePaper(pp, 0, 0)
  love.graphics.pop()
  freePaper(pp)
  return main
end

local function paperRender(lay, zoom, lean, file)
  local c = paperDraw(lay, zoom, lean, SIZE)
  c:newImageData():encode("png", file)
  print("PORTRAIT", love.filesystem.getSaveDirectory() .. "/" .. file)
  c:release()
end

-- For the codex and bag: a papercraft portrait of `name` ("player", "mon:<id>",
-- "item:<id>"), seen from the angle, `size` px square, kept as separate pieces so
-- Pt.drawCard can tilt it. The last CACHE portraits are kept. Returns nil if there
-- is no design by that name.
local CACHE, cache, order = 4, {}, {}
local CARD_FILL = 0.72      -- in the codex the design spans less of the card, leaving a border
function Pt.has(name) return (pcall(resolve, name)) end
function Pt.get(name, size, sil)
  size = math.max(96, math.min(1024, math.floor(size)))
  local key = name .. "@" .. size .. (sil and "s" or "")
  if cache[key] then return cache[key] end
  local ok, lay, zoom = pcall(resolve, name)
  if not ok then return nil end
  loadFonts()
  local pp = buildPaper(lay, zoom, VIEWS[2].lean, size, sil, CARD_FILL)
  cache[key] = pp
  order[#order + 1] = key
  if #order > CACHE then
    local old = table.remove(order, 1)
    if cache[old] then freePaper(cache[old]); cache[old] = nil end
  end
  return pp
end

-- Draw a portrait as a card at screen position x, y, w px square, tilted by tx, ty
-- (-1..1, e.g. phone tilt): the card turns in 3D up to MAX_TURN, its near edge
-- growing, and the pieces on it slide by height. border: card edge colour.
local MAX_TURN = math.rad(14)
local GRID = 8              -- the card is a GRID x GRID mesh so the perspective bends smoothly
local scratch, mesh
function Pt.drawCard(pp, x, y, w, tx, ty, border)
  local bw = math.max(2, math.floor(pp.size / 90))
  local S = pp.size + bw * 2
  if not scratch or scratch:getWidth() ~= S then
    if scratch then scratch:release() end
    scratch = newCanvas(S, S)
    scratch:setFilter("linear", "linear")
  end
  love.graphics.push("all")
  love.graphics.setCanvas(scratch)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.setColor(border or { 0.42, 0.38, 0.32, 1 })
  love.graphics.rectangle("fill", 0, 0, S, S)
  love.graphics.translate(bw, bw)
  love.graphics.setScissor(bw, bw, pp.size, pp.size)
  composePaper(pp, tx, ty)
  love.graphics.pop()
  -- the card in 3D: turn about the vertical axis by tx and the horizontal by ty,
  -- seen from 2.6 card-widths away
  local ay, ax = tx * MAX_TURN, ty * MAX_TURN
  local cyw, syw, cxw, sxw = math.cos(ay), math.sin(ay), math.cos(ax), math.sin(ax)
  local D, half = 2.6, w / 2
  local verts = {}
  for j = 0, GRID do for i = 0, GRID do
    local u, v = i / GRID, j / GRID
    local px, py = u - 0.5, v - 0.5
    local x1, z1 = px * cyw, px * syw            -- right side comes forward as tx grows
    local y2, z2 = py * cxw, z1 + py * sxw       -- bottom comes forward as ty grows
    local f = D / (D - z2)
    verts[#verts + 1] = { x + half + x1 * f * w, y + half + y2 * f * w, u, v, 1, 1, 1, 1 }
  end end
  if not mesh then
    mesh = love.graphics.newMesh((GRID + 1) * (GRID + 1), "triangles", "stream")
    local map = {}
    for j = 0, GRID - 1 do for i = 0, GRID - 1 do
      local a = j * (GRID + 1) + i + 1
      local b, c, d = a + 1, a + GRID + 1, a + GRID + 2
      for _, n in ipairs { a, b, c, b, d, c } do map[#map + 1] = n end
    end end
    mesh:setVertexMap(map)
  end
  mesh:setVertices(verts)
  mesh:setTexture(scratch)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(mesh)
end

local function names()
  local list = { "player" }
  local function keys(t, pre)
    local ks = {}
    for k in pairs(t) do ks[#ks + 1] = k end
    table.sort(ks)
    for _, k in ipairs(ks) do list[#list + 1] = pre .. k end
  end
  keys(STK.mon, "mon:"); keys(STK.item, "item:")
  return list
end

function Pt.run(what)
  love.graphics.setDefaultFilter("linear", "linear")
  loadFonts()
  love.filesystem.createDirectory("portraits")
  local list = what == "all" and names() or { what }
  local paper = os.getenv("GD_PORTRAIT_STYLE") == "paper"
  local only = os.getenv("GD_PORTRAIT_VIEW")
  for _, name in ipairs(list) do
    local lay, zoom = resolve(name)
    local base = name:gsub(":", "-")
    for _, v in ipairs(VIEWS) do
      if not only or only == v.name then
        local f = "portraits/" .. base .. "-" .. v.name .. (paper and "-paper" or "") .. ".png"
        if paper then paperRender(lay, zoom, v.lean, f) else render(lay, zoom, v.lean, f) end
      end
    end
  end
end

return Pt
