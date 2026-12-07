-- Phone tilt from the device's gravity sensor, read through SDL2 via LuaJIT FFI.
-- LÖVE 11.5 has no sensor API, but its SDL2 does (on Android SDL lists every
-- hardware sensor). We prefer Android's gravity sensor and fall back to the
-- accelerometer. Tilt is measured against a slowly drifting "resting" pose, so
-- whatever angle you hold the phone at becomes neutral and only changes in
-- angle move the parallax. No sensor (desktops, or any failure): offset is 0,0.
--
-- Game controllers with motion sensors (Steam Controller, Steam Deck, DualShock 4,
-- DualSense, Switch Pro, Joy-Cons) tilt the view the same way. SDL reads their
-- gyro and accelerometer through its HIDAPI drivers, over USB, Bluetooth or the
-- Steam Controller's wireless dongle alike. The two are fused (gyro for quick,
-- steady turns, accelerometer to keep "down" from drifting) into a gravity
-- direction that then goes through the same resting-pose pipeline as the phone.
-- While such a pad is connected it drives the tilt; otherwise the phone does.

local Tilt = {}
local ok_ffi, ffi = pcall(require, "ffi")

local SDL, sensor, buf
local SDLC, pad, padN       -- controller sensor API, the open SDL_GameController, joystick count seen
local up                    -- pad's fused "up" (gravity reaction) in controller axes
local src                   -- "pad" or "phone": which one fed gx, gy last
local gx, gy             -- smoothed gravity in screen space (x right, y down), normalised
local bx, by             -- resting pose (slow average)
local ox, oy = 0, 0      -- current tilt offset, -1..1-ish
local fake = os.getenv("GD_TILT") -- test hook: "x,y" fixed offset, or "sweep" to circle
local sweepT = 0

local A_ACCEL, A_GRAVITY = 1, 9    -- Android sensor type ids
local SDL_INIT_SENSOR = 0x00008000
local SDL_SENSOR_ACCEL, SDL_SENSOR_GYRO = 1, 2
local FUSE = 2           -- how quickly the accelerometer corrects the gyro's "up" (1/s)
local FOLLOW = 8         -- how quickly the reading follows the phone (1/s)
local REST = 0.4         -- how quickly "resting" catches up (1/s): ~2.5 s to re-centre

local function loadSDL()
  ffi.cdef [[
    typedef struct SDL_Sensor SDL_Sensor;
    int SDL_InitSubSystem(uint32_t flags);
    int SDL_NumSensors(void);
    int SDL_SensorGetDeviceNonPortableType(int device_index);
    SDL_Sensor *SDL_SensorOpen(int device_index);
    int SDL_SensorGetData(SDL_Sensor *sensor, float *data, int num_values);
    void SDL_SensorUpdate(void);
    typedef struct _SDL_GameController SDL_GameController;
    int SDL_NumJoysticks(void);
    int SDL_IsGameController(int joystick_index);
    SDL_GameController *SDL_GameControllerOpen(int joystick_index);
    int SDL_GameControllerHasSensor(SDL_GameController *gc, int type);
    int SDL_GameControllerSetSensorEnabled(SDL_GameController *gc, int type, int enabled);
    int SDL_GameControllerGetSensorData(SDL_GameController *gc, int type, float *data, int num_values);
    int SDL_SetHint(const char *name, const char *value);
    const char *SDL_GetHint(const char *name);
  ]]
  -- the SDL already loaded by LÖVE: global symbols on desktop, by name on Android
  for _, name in ipairs { false, "SDL2", "libSDL2.so", "SDL2-2.0", "libSDL2-2.0.so.0" } do
    local okL, lib = pcall(function()
      local l = name and ffi.load(name) or ffi.C
      local _ = l.SDL_NumSensors
      return l
    end)
    if okL and lib then return lib end
  end
end

local cdefDone, lib
local function getSDL()
  if not ok_ffi then return nil end
  if not cdefDone then cdefDone = true; lib = loadSDL() end
  return lib
end

-- Called from conf.lua, before LÖVE starts its joystick system: let SDL talk to
-- Steam Controllers directly (SDL2 leaves that driver off by default), so their
-- gyro reaches us. Anything already set (env var) wins.
function Tilt.hints()
  pcall(function()
    local L = getSDL()
    if not L then return end
    for _, h in ipairs { "SDL_JOYSTICK_HIDAPI_STEAM", "SDL_JOYSTICK_HIDAPI_PS4", "SDL_JOYSTICK_HIDAPI_PS5",
      "SDL_JOYSTICK_HIDAPI_SWITCH", "SDL_JOYSTICK_HIDAPI_JOY_CONS" } do
      if L.SDL_GetHint(h) == nil then L.SDL_SetHint(h, "1") end
    end
  end)
end

-- (re)find the first connected controller with motion sensors and turn them on
local function openPad()
  pad, up = nil, nil
  if not SDLC then return end
  local ok = pcall(function()
    for i = 0, SDLC.SDL_NumJoysticks() - 1 do
      if SDLC.SDL_IsGameController(i) ~= 0 then
        local gc = SDLC.SDL_GameControllerOpen(i)   -- LÖVE has it open too; SDL shares the handle
        if gc ~= nil and SDLC.SDL_GameControllerHasSensor(gc, SDL_SENSOR_ACCEL) ~= 0 then
          SDLC.SDL_GameControllerSetSensorEnabled(gc, SDL_SENSOR_ACCEL, 1)
          if SDLC.SDL_GameControllerHasSensor(gc, SDL_SENSOR_GYRO) ~= 0 then
            SDLC.SDL_GameControllerSetSensorEnabled(gc, SDL_SENSOR_GYRO, 1)
          end
          pad = gc
          return
        end
      end
    end
  end)
  if not ok then SDLC, pad = nil, nil end
end

-- One step of the pad's gravity estimate. SDL controller axes, held in front of
-- you: x left to right, y bottom to top, z far to near; gyro in rad/s about them.
-- Returns screen-space gravity (x right, y down: tipping the far edge down is +y,
-- like tipping a phone's top edge away), or nil before the first reading.
local function padGravity(dt)
  if SDLC.SDL_GameControllerGetSensorData(pad, SDL_SENSOR_ACCEL, buf, 3) ~= 0 then return end
  local ax, ay, az = buf[0], buf[1], buf[2]
  local n = math.sqrt(ax * ax + ay * ay + az * az)
  if n < 1 then return end
  ax, ay, az = ax / n, ay / n, az / n
  if not up then up = { ax, ay, az } end
  local u = up
  if SDLC.SDL_GameControllerGetSensorData(pad, SDL_SENSOR_GYRO, buf, 3) == 0 then
    -- the world's "up" turns the other way round the controller: du = -(w x u) dt
    local wx, wy, wz = buf[0] * dt, buf[1] * dt, buf[2] * dt
    u[1], u[2], u[3] = u[1] - (wy * u[3] - wz * u[2]), u[2] - (wz * u[1] - wx * u[3]), u[3] - (wx * u[2] - wy * u[1])
    local k = math.min(1, dt * FUSE)
    u[1], u[2], u[3] = u[1] + (ax - u[1]) * k, u[2] + (ay - u[2]) * k, u[3] + (az - u[3]) * k
  else
    u[1], u[2], u[3] = ax, ay, az   -- accelerometer only: the follow smoothing below steadies it
  end
  local m = math.sqrt(u[1] * u[1] + u[2] * u[2] + u[3] * u[3])
  if m < 1e-6 then up = nil return end
  u[1], u[2], u[3] = u[1] / m, u[2] / m, u[3] / m
  return u[1], u[3]
end

-- feed a gravity reading (screen space) through smoothing and the resting pose
local function feed(sx, sy, dt, from)
  if not gx or src ~= from then gx, gy, bx, by = sx, sy, sx, sy; src = from end
  local f, r = math.min(1, dt * FOLLOW), math.min(1, dt * REST)
  gx, gy = gx + (sx - gx) * f, gy + (sy - gy) * f
  bx, by = bx + (gx - bx) * r, by + (gy - by) * r
  ox, oy = gx - bx, gy - by
end

function Tilt.init()
  if fake then
    local x, y = fake:match("([-%d.]+),([-%d.]+)")
    ox, oy = tonumber(x) or 0, tonumber(y) or 0
    return
  end
  if not ok_ffi then return end
  pcall(function()
    local L = getSDL()
    if L and L.SDL_GameControllerGetSensorData then SDLC = L end   -- SDL 2.0.14+
  end)
  if not buf then buf = ffi.new("float[3]") end
  local ok, err = pcall(function()
    SDL = getSDL()
    if not SDL or SDL.SDL_InitSubSystem(SDL_INIT_SENSOR) ~= 0 then SDL = nil; return end
    local accel
    for i = 0, SDL.SDL_NumSensors() - 1 do
      local t = SDL.SDL_SensorGetDeviceNonPortableType(i)
      if t == A_GRAVITY and not sensor then sensor = SDL.SDL_SensorOpen(i)
      elseif t == A_ACCEL and not accel then accel = i end
    end
    if sensor == nil then sensor = nil end -- NULL cdata -> nil
    if not sensor and accel then sensor = SDL.SDL_SensorOpen(accel) end
    if sensor == nil then sensor = nil end
    if not sensor then SDL = nil end
  end)
  if not ok then SDL = nil; print("tilt unavailable: " .. tostring(err)) end
end

-- device axes (x right, y up along the natural/portrait screen) -> screen axes
-- (x right, y down) for the current display rotation
local function toScreen(dx, dy)
  local o = love.window.getDisplayOrientation and love.window.getDisplayOrientation() or "unknown"
  if o == "landscape" then return dy, dx            -- natural top points left
  elseif o == "landscapeflipped" then return -dy, -dx -- natural top points right
  elseif o == "portraitflipped" then return -dx, dy
  end
  return dx, -dy                                     -- portrait (or unknown)
end

function Tilt.update(dt)
  if fake == "sweep" then
    sweepT = sweepT + dt
    ox, oy = math.sin(sweepT * 1.6) * 0.45, math.cos(sweepT * 1.1) * 0.3
    return
  end
  if fake then return end
  if SDLC then
    local n = love.joystick.getJoystickCount()
    if n ~= padN then padN = n; openPad() end   -- plugged, paired or switched off
    if pad then
      local ok, sx, sy = pcall(padGravity, dt)
      if not ok then SDLC, pad = nil, nil
      elseif sx then feed(sx, sy, dt, "pad") end
      if pad then return end
    end
  end
  if not SDL then if src == "pad" then ox, oy, src, gx = 0, 0, nil, nil end return end
  local ok = pcall(function()
    pcall(SDL.SDL_SensorUpdate)
    if SDL.SDL_SensorGetData(sensor, buf, 3) ~= 0 then return end
    local x, y, z = buf[0], buf[1], buf[2]
    local n = math.sqrt(x * x + y * y + z * z)
    if n < 1 then return end -- free fall / no data yet
    local sx, sy = toScreen(x / n, y / n)
    feed(sx, sy, dt, "phone")
  end)
  if not ok then SDL = nil; ox, oy = 0, 0 end
end

-- tilt away from the resting pose, screen space; about 0.5 per 30 degrees
function Tilt.offset() return ox, oy end
function Tilt.available() return SDL ~= nil or pad ~= nil or fake ~= nil end
function Tilt.source() return pad and "controller" or (SDL and "phone") or nil end

return Tilt
