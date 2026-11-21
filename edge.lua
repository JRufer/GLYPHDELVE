-- Screen-edge tint: a faint coloured glow around the window edges that reports
-- the hero's condition at a glance. Presentation only: it reads G, never writes it.
--   poison      green, a slow breathe while p.poison > 0
--   low health  red, a soft heartbeat at 30% HP or less (stronger as HP falls)
--   level up    one gold pulse (Edge.pulse, wired to Game.fx.levelup)
-- Drawn in window pixels after R.finish, under the cinematic overlays.
local Edge = {}

-- Peak opacities are deliberately low: the tint should be felt more than seen.
local POISON = { 0.45, 0.95, 0.40, 0.13 }   -- r, g, b, alpha
local HURT   = { 0.95, 0.20, 0.16, 0.16 }
local GOLD   = { 1.00, 0.84, 0.40, 0.24 }
local LOW_HP = 0.30                          -- fraction of max HP where the red starts

local lv = { poison = 0, hurt = 0 }           -- eased 0..1 levels, so states fade in and out
local gold = -1                               -- seconds since the last level-up pulse (<0: none)
local t = 0
local masks, mw, mh = {}, 0, 0

-- A soft frame: alpha 1 at the edge, falling smoothly to 0 at `width` (a fraction of
-- the short side, so the band is the same thickness on 16:9, 4:3 and the Fold).
-- Built at quarter resolution and scaled up with linear filtering.
-- With `hole`, the frame becomes a ring: clear at the very edge, so another colour can own it.
local function mask(width, hole)
  local ww, wh = love.graphics.getDimensions()
  if ww ~= mw or wh ~= mh then masks, mw, mh = {}, ww, wh end
  local key = width .. ":" .. (hole or 0)
  if masks[key] then return masks[key] end
  local q = 4
  local w, h = math.max(8, math.ceil(ww / q)), math.max(8, math.ceil(wh / q))
  local s = math.min(w, h)
  local d = love.image.newImageData(w, h)
  d:mapPixel(function(x, y)
    local keep, keepIn = 1, 1
    for _, e in ipairs { x + 0.5, w - x - 0.5, y + 0.5, h - y - 0.5 } do
      local k = math.max(0, 1 - e / s / width)
      keep = keep * (1 - k * k * k)                -- cubic falloff: a long, faded tail
      if hole then local j = math.max(0, 1 - e / s / hole); keepIn = keepIn * (1 - j * j) end
    end
    return 1, 1, 1, (1 - keep) * keepIn
  end)
  local img = love.graphics.newImage(d)
  img:setFilter("linear", "linear")
  masks[key] = img
  return img
end

local function approach(v, target, dt, up, down)
  if target > v then return math.min(target, v + dt / up) end
  return math.max(target, v - dt / down)
end

-- A level up: one gold pulse that rises fast and fades out over about 1.4 s.
function Edge.pulse() gold = 0 end

function Edge.reset() lv.poison, lv.hurt, gold = 0, 0, -1 end

function Edge.update(dt, G, playing)
  t = t + dt
  local p = playing and G and G.p
  local poison, hurt = 0, 0
  if p and not G.dead and not G.won then
    if (p.poison or 0) > 0 then poison = 1 end
    local f = p.hp / math.max(1, p.maxhp)
    if f <= LOW_HP then hurt = 0.55 + 0.45 * (1 - f / LOW_HP) end
  end
  lv.poison = approach(lv.poison, poison, dt, 0.6, 1.0)
  lv.hurt = approach(lv.hurt, hurt, dt, 0.5, 1.2)
  if gold >= 0 then gold = gold + dt; if gold > 1.6 then gold = -1 end end
end

local function draw(img, c, a, ww, wh)
  if a < 0.004 then return end
  love.graphics.setColor(c[1], c[2], c[3], a)
  love.graphics.draw(img, 0, 0, 0, ww / img:getWidth(), wh / img:getHeight())
end

-- `dim` scales everything down (cinematics bring their own grade).
function Edge.draw(dim)
  dim = dim or 1
  if lv.poison < 0.004 and lv.hurt < 0.004 and gold < 0 then return end
  local ww, wh = love.graphics.getDimensions()
  local lg = love.graphics
  lg.push("all")
  lg.origin()
  lg.setBlendMode("alpha")
  -- poison: a slow breathe (about 3 s), a wide band
  local breathe = 0.8 + 0.2 * math.sin(t * 2.1)
  -- with low health showing too, the green steps inward to a ring and leaves the edge
  -- to the red, so the two never mix into a muddy olive
  local ring = math.min(1, lv.hurt * 1.6)
  local pa = POISON[4] * lv.poison * breathe * dim
  draw(mask(0.20), POISON, pa * (1 - ring), ww, wh)
  draw(mask(0.24, 0.09), POISON, pa * ring * 1.6, ww, wh)
  -- low health: lub-dub about once a second; narrower when poison is showing
  local ph = (t * 1.05) % 1
  local beat = math.exp(-ph * 9) + 0.6 * math.exp(-math.max(0, ph - 0.2) * 9) * (ph >= 0.2 and 1 or 0)
  local hw = lv.poison > 0.3 and 0.12 or 0.17
  draw(mask(hw), HURT, HURT[4] * lv.hurt * (0.7 + 0.45 * beat) * dim, ww, wh)
  -- level up: quick rise (0.12 s), long ease out
  if gold >= 0 then
    local k = gold < 0.12 and gold / 0.12 or math.exp(-(gold - 0.12) * 3.2)
    draw(mask(0.24), GOLD, GOLD[4] * k * dim, ww, wh)
  end
  lg.pop()
end

-- Test hook: force a state for screenshots.
function Edge.force(poison, hurt, goldT)
  lv.poison, lv.hurt = poison or lv.poison, hurt or lv.hurt
  if goldT then gold = goldT end
end

return Edge
