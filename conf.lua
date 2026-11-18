function love.conf(t)
  t.identity = "glyphdelve"
  t.version = "11.4"
  t.window.title = "GLYPHDELVE"
  t.window.width = 1280
  t.window.height = 720
  t.window.resizable = true
  t.window.minwidth = 640
  t.window.minheight = 360
  t.window.vsync = 1
  -- Phones and tablets: true fullscreen (hides the status and navigation bars
  -- and draws under camera cutouts). The game fills any aspect ratio, and on
  -- foldables it follows the screen as it folds and unfolds.
  if love._os == "Android" or love._os == "iOS" then
    t.window.fullscreen = true
  end
  t.modules.physics = false
  t.modules.video = false
end
