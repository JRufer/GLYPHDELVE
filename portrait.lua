-- Portraits: one stacked-glyph design drawn alone, filling a square image at high
-- resolution. The codex shows them (Pt.get, papercraft style, drawn on demand and
-- cached); main.lua also runs this as a tool when GD_PORTRAIT is set, writing
-- PNG(s) to the save folder and quitting.
--
--   GD_PORTRAIT=player            the hero (GD_GEAR picks the loadout, default dagger)
--   GD_PORTRAIT=mon:mummy         a monster       GD_PORTRAIT=item:sundisk   an item
--   GD_PORTRAIT=terrain:statue    a terrain piece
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

-- the inked box of a glyph, relative to where love.graphics.print puts it
local function inkOf(key)
  if ink[key] then return ink[key] end
  local f, g = key:match("^(%a+):(.+)$")
  local fo = fonts[f]
  local c = love.graphics.newCanvas(EM * 2, EM * 2)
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
local function heroStack(gear)
  local w, sh, bow
  for id in (gear or "dagger"):gmatch("[^,]+") do
    if id == "shield" then sh = true elseif id == "bow" then bow = true elseif id ~= "none" then w = id end
  end
  local body, gr, split = STK.player, STK.gear, STK.playerSplit
  local lay = {}
  local function add(t) if t then for _, L in ipairs(t) do lay[#lay + 1] = L end end end
  for i = 1, split do
    lay[#lay + 1] = body[i]
    if i == 2 and bow and sh then add(gr.bow_back) end
  end
  add(w and gr[w])
  if sh then add(gr.shield) elseif bow then add(gr.bow_hand) end
  for i = split + 1, #body do lay[#lay + 1] = body[i] end
  return lay, 1.4
end

local function loadFonts()
  if fonts.cjk then return end
  fonts.cjk = love.graphics.newFont("fonts/glyphs-cjk.otf", EM)
  fonts.sym = love.graphics.newFont("fonts/glyphs-sym.ttf", EM)
  fonts.cjk:setFilter("linear", "linear"); fonts.sym:setFilter("linear", "linear")
end

local function resolve(name)
  if name == "player" then return heroStack(os.getenv("GD_GEAR")) end
  local kind, id = name:match("^(%a+):(.+)$")
  if kind == "mon" and STK.mon[id] then return STK.mon[id], 1.4 * (STK.monZoom[id] or 1) end
  if kind == "item" and STK.item[id] then return STK.item[id], 1 end
  if kind == "terrain" and STK.terrain[id] then return STK.terrain[id], 1 end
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

  local main = love.graphics.newCanvas(SIZE, SIZE)
  local GW = math.floor(SIZE / 2)
  local ga, gb = love.graphics.newCanvas(GW, GW), love.graphics.newCanvas(GW, GW)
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

-- sil: a silhouette in dark paper (codex entries not yet discovered)
local function paperDraw(lay, zoom, lean, SIZE, sil, fill)
  local P = project(lay, zoom, lean)
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, q in ipairs(P) do
    local hw, hh = q.e.hw * q.s, q.e.hh * q.s
    if q.rot ~= 0 then local r = math.sqrt(hw * hw + hh * hh); hw, hh = r, r end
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
  local main = love.graphics.newCanvas(SIZE, SIZE)
  main:setFilter("linear", "linear")
  local HW = math.floor(SIZE / 2)
  local sa, sb = love.graphics.newCanvas(HW, HW), love.graphics.newCanvas(HW, HW)
  sa:setFilter("linear", "linear"); sb:setFilter("linear", "linear")
  -- backdrop card
  love.graphics.setCanvas(main)
  love.graphics.clear(0.13, 0.12, 0.115, 1)
  love.graphics.setShader(paperSh); paperSh:send("amt", 0.35)
  love.graphics.setColor(0.17, 0.16, 0.15, 1)
  love.graphics.rectangle("fill", 0, 0, SIZE, SIZE)
  love.graphics.setShader()

  local function glyph(q, ox, oy, m, scale)
    local e = q.e
    love.graphics.setFont(e.fo)
    m = m or 1
    local sz = q.s * U * m * (scale or 1)
    love.graphics.print(e.g, (cx + q.x * U) * m + ox, (cy + q.y * U) * m + oy, q.rot, sz * q.flip, sz, e.ox, e.oy)
  end
  local edge = math.max(2, SIZE / 340)      -- width of the pale cut edge
  local prevZ = 0
  for i, q in ipairs(P) do
    -- 1. soft shadow on what is already down; raised pieces throw it further
    local lift = 0.35 + math.max(0, q.z - prevZ) * 2 + 0.12 * i
    local off = SIZE / 120 * lift
    love.graphics.setCanvas(sa); love.graphics.clear(0, 0, 0, 0)
    love.graphics.setColor(0, 0, 0, 1)
    glyph(q, off * 0.6 * 0.5, off * 0.5, 0.5)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(blur)
    local px = 1 / HW
    for _ = 1, 2 do
      love.graphics.setCanvas(sb); love.graphics.clear(0, 0, 0, 0)
      blur:send("dir", { px * 2.2, 0 }); love.graphics.draw(sa)
      love.graphics.setCanvas(sa); love.graphics.clear(0, 0, 0, 0)
      blur:send("dir", { 0, px * 2.2 }); love.graphics.draw(sb)
    end
    love.graphics.setShader()
    love.graphics.setCanvas(main)
    love.graphics.setColor(1, 1, 1, 0.8)
    love.graphics.draw(sa, 0, 0, 0, 2, 2)
    -- 2. the cut edge: a paler rim, showing most along the top-left
    local c = sil and { 0.075, 0.07, 0.068 } or matte(q.c, q.glow)
    local rim = sil and { 0.2, 0.19, 0.18 } or mix(c, { 1, 0.98, 0.92 }, 0.55)
    love.graphics.setShader(paperSh); paperSh:send("amt", 0.12)
    love.graphics.setColor(rim[1], rim[2], rim[3], 1)
    for a = 0, 11 do
      local ang = a / 12 * math.pi * 2
      glyph(q, math.cos(ang) * edge, math.sin(ang) * edge)
    end
    glyph(q, -edge * 1.6, -edge * 1.6)
    -- 3. the paper face, slightly darker toward the bottom-right edge
    local dk = mix(c, { 0, 0, 0 }, 0.25)
    love.graphics.setColor(dk[1], dk[2], dk[3], 1)
    glyph(q, edge * 0.7, edge * 0.7)
    paperSh:send("amt", 0.22)
    love.graphics.setColor(c[1], c[2], c[3], 1)
    glyph(q, 0, 0)
    love.graphics.setShader()
    prevZ = q.z
  end
  love.graphics.pop()
  sa:release(); sb:release()
  return main
end

local function paperRender(lay, zoom, lean, file)
  local c = paperDraw(lay, zoom, lean, SIZE)
  c:newImageData():encode("png", file)
  print("PORTRAIT", love.filesystem.getSaveDirectory() .. "/" .. file)
  c:release()
end

-- For the codex: a papercraft portrait of `name` ("player", "mon:<id>", "item:<id>"),
-- seen from the angle, `size` px square. Kept in a small cache (the last CACHE
-- portraits, about 1 MB each at 512 px) so paging through the codex stays smooth.
-- Returns nil if there is no design by that name.
local CACHE, cache, order = 8, {}, {}
local CARD_FILL = 0.72      -- in the codex the design spans less of the card, leaving a border
function Pt.has(name) return (pcall(resolve, name)) end
function Pt.get(name, size, sil)
  size = math.max(96, math.min(1024, math.floor(size)))
  local key = name .. "@" .. size .. (sil and "s" or "")
  if cache[key] then return cache[key] end
  local ok, lay, zoom = pcall(resolve, name)
  if not ok then return nil end
  loadFonts()
  local c = paperDraw(lay, zoom, VIEWS[2].lean, size, sil, CARD_FILL)
  cache[key] = c
  order[#order + 1] = key
  if #order > CACHE then
    local old = table.remove(order, 1)
    if cache[old] then cache[old]:release(); cache[old] = nil end
  end
  return c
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
