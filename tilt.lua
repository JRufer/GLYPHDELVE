-- Phone tilt from the device's gravity sensor, read through SDL2 via LuaJIT FFI.
-- LÖVE 11.5 has no sensor API, but its SDL2 does (on Android SDL lists every
-- hardware sensor). We prefer Android's gravity sensor and fall back to the
-- accelerometer. Tilt is measured against a slowly drifting "resting" pose, so
-- whatever angle you hold the phone at becomes neutral and only changes in
-- angle move the parallax. No sensor (desktops, or any failure): offset is 0,0.

local Tilt = {}
local ok_ffi, ffi = pcall(require, "ffi")

local SDL, sensor, buf
local gx, gy             -- smoothed gravity in screen space (x right, y down), normalised
local bx, by             -- resting pose (slow average)
local ox, oy = 0, 0      -- current tilt offset, -1..1-ish
local fake = os.getenv("GD_TILT") -- test hook: "x,y" fixed offset, or "sweep" to circle
local sweepT = 0

local A_ACCEL, A_GRAVITY = 1, 9    -- Android sensor type ids
local SDL_INIT_SENSOR = 0x00008000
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

function Tilt.init()
  if fake then
    local x, y = fake:match("([-%d.]+),([-%d.]+)")
    ox, oy = tonumber(x) or 0, tonumber(y) or 0
    return
  end
  if not ok_ffi then return end
  local ok, err = pcall(function()
    SDL = loadSDL()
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
    buf = ffi.new("float[3]")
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
  if not SDL then return end
  local ok = pcall(function()
    pcall(SDL.SDL_SensorUpdate)
    if SDL.SDL_SensorGetData(sensor, buf, 3) ~= 0 then return end
    local x, y, z = buf[0], buf[1], buf[2]
    local n = math.sqrt(x * x + y * y + z * z)
    if n < 1 then return end -- free fall / no data yet
    local sx, sy = toScreen(x / n, y / n)
    if not gx then gx, gy, bx, by = sx, sy, sx, sy end
    local f, r = math.min(1, dt * FOLLOW), math.min(1, dt * REST)
    gx, gy = gx + (sx - gx) * f, gy + (sy - gy) * f
    bx, by = bx + (gx - bx) * r, by + (gy - by) * r
    ox, oy = gx - bx, gy - by
  end)
  if not ok then SDL = nil; ox, oy = 0, 0 end
end

-- tilt away from the resting pose, screen space; about 0.5 per 30 degrees
function Tilt.offset() return ox, oy end
function Tilt.available() return SDL ~= nil or fake ~= nil end

return Tilt
