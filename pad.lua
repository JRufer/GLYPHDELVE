-- Game controller support. Directions (left stick or D-pad, 8-way) are polled
-- so holding repeats at the same slow walking pace as the touch controls;
-- buttons arrive through love.gamepadpressed. Everything becomes the same key
-- names the keyboard uses, so main.lua handles one kind of input.
local P = {}
P.press = function() end    -- set by main.lua: press(key, isrepeat)
P.onActive = function() end -- set by main.lua: a controller was connected or used
P.active = false            -- last input came from a controller (for on-screen hints)

local MOVE_DELAY, MOVE_RATE = 0.65, 0.65 -- same pace as holding a touch arrow
local MENU_DELAY, MENU_RATE = 0.30, 0.13
local DEAD = 0.5

local DIR = { ["0,-1"] = "up", ["0,1"] = "down", ["-1,0"] = "left", ["1,0"] = "right",
  ["-1,-1"] = "y", ["1,-1"] = "u", ["-1,1"] = "b", ["1,1"] = "n" }
local SECT = { { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 }, { 1, -1 } }

-- button -> key, per screen
local MAP = {
  play = { a = "space", b = "f", x = "ctx", y = "i", start = "escape", back = "c" },   -- ctx: hook or throw (main.lua)
  menu = { a = "return", b = "escape", x = "x", start = "escape", back = "escape" },
  title = { a = "return", start = "return" },
  over = { a = "return", start = "return", b = "return" },
}
local HOLD = { space = true } -- buttons that repeat while held in play (keep waiting)

local function pads()
  local out = {}
  for _, j in ipairs(love.joystick.getJoysticks()) do
    if j:isGamepad() then out[#out + 1] = j end
  end
  return out
end
function P.connected() return #pads() > 0 end

local function readDir(mode)
  local dx, dy = 0, 0
  for _, j in ipairs(pads()) do
    local x = (j:isGamepadDown("dpright") and 1 or 0) - (j:isGamepadDown("dpleft") and 1 or 0)
    local y = (j:isGamepadDown("dpdown") and 1 or 0) - (j:isGamepadDown("dpup") and 1 or 0)
    if x == 0 and y == 0 then
      local ax, ay = j:getGamepadAxis("leftx"), j:getGamepadAxis("lefty")
      if ax * ax + ay * ay > DEAD * DEAD then
        local d = SECT[math.floor(math.atan2(ay, ax) / (math.pi / 4) + 0.5) % 8 + 1]
        x, y = d[1], d[2]
      end
    end
    if x ~= 0 or y ~= 0 then dx, dy = x, y break end
  end
  if mode ~= "play" and mode ~= "menu" then dx = 0 end -- title only scrolls vertically; menus use left/right for sliders
  if mode == "menu" and dy ~= 0 then dx = 0 end
  if dx == 0 and dy == 0 then return nil end
  return DIR[dx .. "," .. dy]
end

local dirKey, dirT = nil, 0
local held = {} -- button -> { key, t }
local lastMode

local function timing(mode)
  if mode == "play" then return MOVE_DELAY, MOVE_RATE end
  return MENU_DELAY, MENU_RATE
end

function P.update(dt, ctx)
  if ctx.mode ~= lastMode then held = {}; lastMode = ctx.mode end -- don't carry a held A into a menu
  local k = readDir(ctx.mode)
  local delay, rate = timing(ctx.mode)
  if k ~= dirKey then
    dirKey, dirT = k, 0
    if k then P.active = true; P.onActive(); P.press(k, false) end
  elseif k then
    dirT = dirT + dt
    if dirT >= delay then dirT = dirT - rate; P.press(k, true) end
  end
  for _, h in pairs(held) do
    h.t = h.t + dt
    if h.t >= delay then h.t = h.t - rate; P.press(h.key, true) end
  end
end

P.lastBack = -1 -- time of the last B/Back press (see main.lua love.keypressed)
function P.pressed(button, ctx)
  P.active = true
  if button == "b" or button == "back" then P.lastBack = love.timer.getTime() end
  P.onActive()
  local m = MAP[ctx.mode] or MAP.title
  local k = m[button]
  if not k then return end
  if ctx.mode == "menu" and k == "x" and not ctx.inv then return end
  P.press(k, false)
  if ctx.mode == "play" and HOLD[k] then held[button] = { key = k, t = 0 } end
end

function P.released(button) held[button] = nil end
function P.reset() held = {}; dirKey = nil end

return P
