-- Compass heading from the device's sensors, read through SDL2 via LuaJIT FFI.
-- LÖVE 11.5 has no sensor API, but its SDL2 does: on Android SDL lists every
-- hardware sensor. We prefer the rotation-vector sensor (fused, already an
-- orientation) and fall back to magnetometer + accelerometer. On desktops, or if
-- anything here fails, Compass.heading() just returns nil and the game ignores it.

local Compass = {}
local ok_ffi, ffi = pcall(require, "ffi")

local SDL, rot, mag, acc
local buf
local heading -- radians, 0 = magnetic north, clockwise; nil when unknown
local fake = os.getenv("GD_HEADING") -- test hook: fixed heading in degrees
-- diagnostics for the pause-menu Sensors screen
local diag = { stage = "not started", lib = "-", sensors = {}, reads = 0, fails = 0, raw = "" }
Compass.diag = diag

-- Android sensor type ids (android.hardware.Sensor)
local A_ACCEL, A_MAG, A_ROT = 1, 2, 11
local SDL_INIT_SENSOR = 0x00008000

local function loadSDL()
  ffi.cdef [[
    typedef struct SDL_Sensor SDL_Sensor;
    int SDL_InitSubSystem(uint32_t flags);
    int SDL_NumSensors(void);
    int SDL_SensorGetDeviceNonPortableType(int device_index);
    const char *SDL_SensorGetDeviceName(int device_index);
    const char *SDL_GetError(void);
    SDL_Sensor *SDL_SensorOpen(int device_index);
    int SDL_SensorGetData(SDL_Sensor *sensor, float *data, int num_values);
    void SDL_SensorUpdate(void);
  ]]
  -- the SDL already loaded by LÖVE: global symbols on desktop, by name on Android
  for _, name in ipairs { false, "SDL2", "libSDL2.so", "SDL2-2.0", "libSDL2-2.0.so.0" } do
    local okL, lib = pcall(function()
      local l = name and ffi.load(name) or ffi.C
      local _ = l.SDL_NumSensors -- force symbol lookup
      return l
    end)
    if okL and lib then diag.lib = name or "ffi.C"; return lib end
  end
end

function Compass.init()
  if fake then heading = math.rad(tonumber(fake) or 0); diag.stage = "faked by GD_HEADING"; return end
  if not ok_ffi then diag.stage = "no LuaJIT FFI"; return end
  local ok, err = pcall(function()
    SDL = loadSDL()
    if not SDL then diag.stage = "SDL2 library not found"; return end
    if SDL.SDL_InitSubSystem(SDL_INIT_SENSOR) ~= 0 then
      diag.stage = "sensor init failed: " .. ffi.string(SDL.SDL_GetError()); SDL = nil; return
    end
    for i = 0, SDL.SDL_NumSensors() - 1 do
      local t = SDL.SDL_SensorGetDeviceNonPortableType(i)
      local nm = SDL.SDL_SensorGetDeviceName(i)
      diag.sensors[#diag.sensors + 1] = { type = t, name = nm ~= nil and ffi.string(nm) or "?" }
      if t == A_ROT and not rot then rot = SDL.SDL_SensorOpen(i)
      elseif t == A_MAG and not mag then mag = SDL.SDL_SensorOpen(i)
      elseif t == A_ACCEL and not acc then acc = SDL.SDL_SensorOpen(i) end
    end
    if rot == nil then rot = nil end -- NULL cdata -> nil
    if mag == nil then mag = nil end
    if acc == nil then acc = nil end
    if rot then diag.stage = "using rotation vector"
    elseif mag and acc then diag.stage = "using magnetometer + accelerometer"
    else diag.stage = "no compass among " .. #diag.sensors .. " sensors"; SDL = nil end
    buf = ffi.new("float[6]")
  end)
  if not ok then SDL = nil; diag.stage = "error: " .. tostring(err); print("compass unavailable: " .. tostring(err)) end
end

-- azimuth from a rotation-vector quaternion (same maths as Android's getOrientation)
local function fromRotation(x, y, z, w)
  if not w or w ~= w or w == 0 then w = math.sqrt(math.max(0, 1 - x * x - y * y - z * z)) end
  local r01 = 2 * x * y - 2 * z * w
  local r11 = 1 - 2 * x * x - 2 * z * z
  return math.atan2(r01, r11)
end

-- tilt-compensated azimuth from gravity + magnetic field (Android getRotationMatrix)
local function fromMagAccel(ax, ay, az, ex, ey, ez)
  local hx, hy, hz = ey * az - ez * ay, ez * ax - ex * az, ex * ay - ey * ax
  local hn = math.sqrt(hx * hx + hy * hy + hz * hz)
  if hn < 0.1 then return nil end -- free fall or next to a magnet
  hx, hy = hx / hn, hy / hn
  local an = math.sqrt(ax * ax + ay * ay + az * az)
  ax, ay, az = ax / an, ay / an, az / an
  local my = az * hx - ax * hz / hn
  return math.atan2(hy, my)
end

function Compass.update()
  if not SDL then return end
  local ok = pcall(function()
    pcall(SDL.SDL_SensorUpdate)
    if rot then
      buf[3] = 0 -- some devices omit the quaternion's w; fromRotation rebuilds it
      if SDL.SDL_SensorGetData(rot, buf, 5) == 0 then
        diag.reads = diag.reads + 1
        diag.raw = string.format("%.2f %.2f %.2f %.2f", buf[0], buf[1], buf[2], buf[3])
        local h = fromRotation(buf[0], buf[1], buf[2], buf[3])
        if h == h then heading = h end
      end
    elseif mag and acc then
      if SDL.SDL_SensorGetData(acc, buf, 3) == 0 then
        local ax, ay, az = buf[0], buf[1], buf[2]
        if SDL.SDL_SensorGetData(mag, buf, 3) == 0 then
          diag.reads = diag.reads + 1
          diag.raw = string.format("a %.1f %.1f %.1f  m %.0f %.0f %.0f", ax, ay, az, buf[0], buf[1], buf[2])
          local h = fromMagAccel(ax, ay, az, buf[0], buf[1], buf[2])
          if h then heading = h end
        end
      end
    end
  end)
  if not ok then SDL = nil; heading = nil; diag.stage = "read error" end
end

function Compass.heading() return heading end
function Compass.available() return heading ~= nil end

return Compass
