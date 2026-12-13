-- Game controller support. Directions (left stick or D-pad, 8-way) are polled
-- so holding repeats at the same slow walking pace as the touch controls;
-- buttons arrive through love.gamepadpressed. Everything becomes the same key
-- names the keyboard uses, so main.lua handles one kind of input.
-- In play the left stick doesn't walk: it picks one of the eight squares round
-- the hero (P.aim, outlined faintly by render.lua) and each tap of the left
-- bumper steps there once (holding it does nothing: tap on the beat). The D-pad
-- picks a slot on the quick bar and the right bumper uses it (game.lua
-- Game.quickbar). While a shot or flask is being aimed, stick and D-pad cycle
-- targets as before.
local P = {}
P.press = function() end    -- set by main.lua: press(key, isrepeat)
P.onActive = function() end -- set by main.lua: a controller was connected or used
P.active = false            -- last input came from a controller (for on-screen hints)
P.aim = nil                 -- { dx, dy }: the square the stick picked for the left bumper, in play

local MOVE_DELAY, MOVE_RATE = 0.65, 0.65 -- same pace as holding a touch arrow
local MENU_DELAY, MENU_RATE = 0.30, 0.13
local DEAD = 0.5

local DIR = { ["0,-1"] = "up", ["0,1"] = "down", ["-1,0"] = "left", ["1,0"] = "right",
  ["-1,-1"] = "y", ["1,-1"] = "u", ["-1,1"] = "b", ["1,1"] = "n" }
local SECT = { { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 }, { 1, -1 } }

-- button -> key, per screen
local MAP = {
  -- b "padfire" is always the main ranged weapon (it cancels a shot being aimed); rightshoulder uses the
  -- quick bar's pick; ctx: hook or throw (main.lua); back zooms the minimap; the right stick click steps the camera zoom
  play = { a = "s", b = "padfire", x = "ctx", y = "i", start = "escape", back = "m", leftshoulder = "aimstep", rightshoulder = "quse", rightstick = "zoomstep" },
  menu = { a = "return", b = "escape", x = "x", start = "escape", back = "escape" },
  title = { a = "return", start = "return" },
  over = { a = "return", start = "return", b = "return" },
}
local HOLD = { s = true } -- buttons that repeat while held in play (keep waiting)

local function pads()
  local out = {}
  for _, j in ipairs(love.joystick.getJoysticks()) do
    if j:isGamepad() then out[#out + 1] = j end
  end
  return out
end
function P.connected() return #pads() > 0 end

local function stickDir(j)
  local ax, ay = j:getGamepadAxis("leftx"), j:getGamepadAxis("lefty")
  if ax * ax + ay * ay <= DEAD * DEAD then return 0, 0 end
  local d = SECT[math.floor(math.atan2(ay, ax) / (math.pi / 4) + 0.5) % 8 + 1]
  return d[1], d[2]
end

-- stickWalks false: the stick is left out (in play it picks P.aim instead)
local function readDir(mode, stickWalks)
  local dx, dy = 0, 0
  for _, j in ipairs(pads()) do
    local x = (j:isGamepadDown("dpright") and 1 or 0) - (j:isGamepadDown("dpleft") and 1 or 0)
    local y = (j:isGamepadDown("dpdown") and 1 or 0) - (j:isGamepadDown("dpup") and 1 or 0)
    if x == 0 and y == 0 and stickWalks then x, y = stickDir(j) end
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

-- in play (not aiming a shot), the stick picks the square the left bumper steps to;
-- the pick stays after the stick is let go, so flick, then tap LB
local function updateAim(ctx)
  if ctx.mode ~= "play" or ctx.aiming then P.aim = nil return false end
  for _, j in ipairs(pads()) do
    local x, y = stickDir(j)
    if x ~= 0 or y ~= 0 then
      if not P.aim or P.aim[1] ~= x or P.aim[2] ~= y then P.aim = { x, y }; P.active = true; P.onActive() end
      break
    end
  end
  return true
end

-- in play (not aiming) the D-pad cycles the quick bar: left/right, one slot a press
local qKey
local function updateQuick()
  local x = 0
  for _, j in ipairs(pads()) do
    x = (j:isGamepadDown("dpright") and 1 or 0) - (j:isGamepadDown("dpleft") and 1 or 0)
    if x ~= 0 then break end
  end
  local k = x < 0 and "qprev" or x > 0 and "qnext" or nil
  if k ~= qKey then
    qKey = k
    if k then P.active = true; P.onActive(); P.press(k, false) end
  end
end

function P.update(dt, ctx)
  if ctx.mode ~= lastMode then held = {}; P.aim = nil; lastMode = ctx.mode end -- don't carry a held A into a menu
  local picking = updateAim(ctx)
  if picking then updateQuick() else qKey = nil end
  local k = not picking and readDir(ctx.mode, true) or nil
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
  if k == "aimstep" then   -- left bumper: one step to the square the stick picked; no hold-repeat, tap on the beat
    if P.aim then P.press(DIR[P.aim[1] .. "," .. P.aim[2]], false) end
    return
  end
  P.press(k, false)
  if ctx.mode == "play" and HOLD[k] then held[button] = { key = k, t = 0 } end
end

function P.released(button) held[button] = nil end
function P.reset() held = {}; dirKey = nil; P.aim = nil end

return P
