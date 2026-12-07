function love.conf(t)
  -- before the joystick system starts: let SDL read controller gyros (tilt.lua)
  local okT, Tilt = pcall(require, "tilt")
  if okT then Tilt.hints() end
  t.identity = "glyphdelve"
  t.version = "11.4"
  t.window.title = "GLYPHDELVE"
  t.window.width = 1280
  t.window.height = 720
  t.window.resizable = true
  t.window.minwidth = 640
  t.window.minheight = 360
  t.window.vsync = 1
  -- GD_WIN=WxH: start at this window size (with GD_MOBILE/GD_DP, simulates a phone screen)
  local gw, gh = (os.getenv("GD_WIN") or ""):match("^(%d+)x(%d+)$")
  if gw then t.window.width, t.window.height = tonumber(gw), tonumber(gh) end
  -- Phones and tablets: true fullscreen (hides the status and navigation bars
  -- and draws under camera cutouts). The game fills any aspect ratio, and on
  -- foldables it follows the screen as it folds and unfolds.
  if love._os == "Android" or love._os == "iOS" then
    t.window.fullscreen = true
    t.window.highdpi = true   -- window units are dp, which the UI's readable text size relies on (render.lua R.fit)
  end
  t.modules.physics = false
  t.modules.video = false
end
