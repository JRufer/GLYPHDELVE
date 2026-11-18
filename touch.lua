-- On-screen touch controls for phones and tablets (and touchscreen laptops).
-- Everything here is translated into the same key names the keyboard uses, so
-- the game logic in main.lua stays input-agnostic.
local R = require "render"
local D = require "data"
local C = D.C

local T = {}
local os_ = love.system.getOS()
T.mobile = os_ == "Android" or os_ == "iOS"
T.enabled = T.mobile
T.press = function() end   -- set by main.lua: press(key, isrepeat)
T.tap = function() end     -- set by main.lua: tap(canvasX, canvasY) for menus/title

local held = {}            -- touch id -> { b = button, t = time held, key = current key }
local btns = {}            -- current layout
local DELAY, RATE = 0.30, 0.13

local DIRS = {             -- d-pad cells (col, row) -> key
  { -1, -1, "y" }, { 0, -1, "up" }, { 1, -1, "u" },
  { -1, 0, "left" }, { 0, 0, "space" }, { 1, 0, "right" },
  { -1, 1, "b" }, { 0, 1, "down" }, { 1, 1, "n" },
}

-- ctx: { mode = "play"|"menu"|"title"|"over", inv = bool }
local function build(ctx)
  btns = {}
  local ww, wh = love.graphics.getDimensions()
  local u = math.max(34, math.min(64, wh / 8.2))      -- one d-pad cell
  local m = math.floor(u * 0.35)
  local c = R.ctrl
  if not T.enabled then c.lw, c.lh, c.rw, c.rh = 0, 0, 0, 0 return end
  -- step in from camera cutouts (safe area is in canvas px; controls are in window units)
  local vs = R.view.s
  local sl, sr, sb = R.safe.l * vs, R.safe.r * vs, R.safe.b * vs

  -- d-pad, bottom-left. In menus only up/down matter.
  local cx, cy = sl + m + 1.5 * u, wh - sb - m - 1.5 * u
  for _, d in ipairs(DIRS) do
    local key = d[3]
    local show = true
    if ctx.mode ~= "play" then
      show = d[1] == 0 and d[2] ~= 0
    end
    if show then
      btns[#btns + 1] = { kind = "pad", dx = d[1], dy = d[2], key = key, x = cx + d[1] * u, y = cy + d[2] * u, r = u * 0.5,
        rep = true, label = (d[1] == 0 and d[2] == 0) and "WAIT" or nil }
    end
  end

  -- action buttons, bottom-right 2x2 plus a menu button top-right
  local list
  if ctx.mode == "play" then
    list = { { "ACT", "space", C.yellow }, { "FIRE", "f", C.orange }, { "BAG", "i", C.cyan }, { "MENU", "escape", C.grey } }
  elseif ctx.mode == "menu" then
    list = { { "OK", "return", C.yellow }, { "BACK", "escape", C.grey } }
    if ctx.inv then list[3] = { "DROP", "x", C.red } end
  else
    list = { { "OK", "return", C.yellow } }
  end
  local r = u * 0.62
  local bx, by = ww - sr - m - r, wh - sb - m - r
  -- tell the HUD how much of each bottom corner the controls take (canvas px)
  c.lw, c.lh = (sl + 2 * m + 3 * u) / vs, (sb + 2 * m + 3 * u) / vs
  c.rw, c.rh = (sr + 1.5 * m + 4.3 * r) / vs, (sb + 1.5 * m + 4.3 * r) / vs
  -- primary action sits closest to the thumb
  local spots = { { bx, by }, { bx, by - 2.15 * r }, { bx - 2.15 * r, by }, { bx - 2.15 * r, by - 2.15 * r } }
  for i, b in ipairs(list) do
    btns[#btns + 1] = { kind = "btn", label = b[1], key = b[2], col = b[3], rep = b[4], x = spots[i][1], y = spots[i][2], r = r }
  end
end

local function hit(x, y)
  local best, bd
  for _, b in ipairs(btns) do
    local dx, dy = x - b.x, y - b.y
    local d = dx * dx + dy * dy
    local reach = b.kind == "pad" and (b.r * 1.45) or (b.r * 1.2)
    if d <= reach * reach and (not bd or d < bd) then best, bd = b, d end
  end
  return best
end

-- Tap-and-hold on the world walks toward the finger (the player sits at the canvas centre).
local function worldKey(x, y)
  local cx, cy = R.toCanvas(x, y)
  local dx, dy = cx - R.W / 2, cy - R.H / 2
  if dx * dx + dy * dy < 14 * 14 then return "space" end
  local a = math.atan2(dy, dx)
  local o = math.floor((a / (math.pi / 4)) + 0.5) % 8   -- 0 = east, clockwise
  return ({ "right", "n", "down", "b", "left", "y", "up", "u" })[o + 1]
end

local function buzz() if T.mobile then pcall(love.system.vibrate, 0.012) end end

function T.update(dt, ctx)
  build(ctx)
  for _, h in pairs(held) do
    if h.rep then
      h.t = h.t + dt
      if h.t >= DELAY then
        h.t = h.t - RATE
        T.press(h.key, true)
      end
    end
  end
end

function T.pressed(id, x, y, ctx)
  T.enabled = true
  build(ctx)
  local b = hit(x, y)
  if b then
    held[id] = { b = b, key = b.key, rep = b.rep, t = 0 }
    buzz()
    T.press(b.key, false)
  elseif ctx.mode == "play" then
    local k = worldKey(x, y)
    held[id] = { world = true, key = k, rep = true, t = 0 }
    T.press(k, false)
  else
    T.tap(R.toCanvas(x, y))
  end
end

function T.moved(id, x, y)
  local h = held[id]
  if not h then return end
  if h.world then
    h.key = worldKey(x, y)
  elseif h.b.kind == "pad" then
    -- slide across the d-pad to change direction
    local b = hit(x, y)
    if b and b.kind == "pad" and b ~= h.b then
      h.b, h.key, h.t = b, b.key, 0
      buzz()
      T.press(b.key, false)
    end
  end
end

function T.released(id) held[id] = nil end
function T.reset() held = {} end

local function isHeld(b)
  for _, h in pairs(held) do if h.b == b then return true end end
  return false
end

-- largest half-step text scale that fits the label in `w` screen units
local function fit(s, w) return math.max(0.5, math.floor(w / (#s * 8) * 2) / 2) end

function T.draw()
  if not T.enabled then return end
  local lg = love.graphics
  for _, b in ipairs(btns) do
    local on = isHeld(b)
    local a = on and 0.55 or 0.28
    if b.kind == "pad" then
      local s = b.r * 0.92
      lg.setColor(0.05, 0.05, 0.06, on and 0.75 or 0.5)
      lg.rectangle("fill", b.x - s, b.y - s, 2 * s, 2 * s, s * 0.3)
      lg.setColor(1, 1, 1, a)
      lg.rectangle("line", b.x - s, b.y - s, 2 * s, 2 * s, s * 0.3)
      if b.label then
        R.screenText(b.label, b.x, b.y, fit(b.label, b.r * 1.6), C.grey, on and 1 or 0.7)
      else
        -- arrow pointing in the cell's direction
        local len = math.sqrt(b.dx * b.dx + b.dy * b.dy)
        local ux, uy = b.dx / len, b.dy / len
        local px, py = -uy, ux
        local t = s * 0.55
        lg.setColor(1, 1, 1, on and 0.95 or 0.6)
        -- shaft + head, so diagonals read as clearly as the cardinals
        lg.setLineWidth(math.max(2, t * 0.28))
        lg.line(b.x - ux * t * 0.8, b.y - uy * t * 0.8, b.x + ux * t * 0.2, b.y + uy * t * 0.2)
        lg.setLineWidth(1)
        local hx, hy = b.x + ux * t, b.y + uy * t
        lg.polygon("fill", hx, hy,
          hx - ux * t * 0.75 + px * t * 0.55, hy - uy * t * 0.75 + py * t * 0.55,
          hx - ux * t * 0.75 - px * t * 0.55, hy - uy * t * 0.75 - py * t * 0.55)
      end
    else
      lg.setColor(0.05, 0.05, 0.06, on and 0.8 or 0.55)
      lg.circle("fill", b.x, b.y, b.r)
      lg.setColor(b.col[1], b.col[2], b.col[3], on and 0.95 or 0.55)
      lg.setLineWidth(2)
      lg.circle("line", b.x, b.y, b.r)
      lg.setLineWidth(1)
      R.screenText(b.label, b.x, b.y, fit(b.label, b.r * 1.6), b.col, on and 1 or 0.85)
    end
  end
  lg.setColor(1, 1, 1, 1)
end

return T
