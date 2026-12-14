-- GLYPHDELVE: a rogue-lite dungeon crawler drawn in 3D text.
-- AUTO UPDATE (updater.lua): if a newer build was downloaded on an earlier launch,
-- it is mounted over the built-in files and its main.lua runs in place of this one.
local Up = require "updater"
if not GD_BOOTED then GD_BOOTED = true; if Up.boot() then return end end
local D = require "data"
local Game = require "game"
local R = require "render"
local S = require "sfx"
local T = require "touch"
local P = require "pad"
local Tilt = require "tilt"
local C, GL = D.C, D.G

local Cine = require "cine"
local Portrait = require "portrait"
local Logo = require "logo"
local Gen = require "gen"
local Edge = require "edge"
local VERSION = "v0.1"
-- build.sh writes buildinfo.lua ("build 61") into packaged builds; running from source has none
local okB, BUILD = pcall(require, "buildinfo")
local VERSION_LINE = VERSION .. "  " .. (okB and type(BUILD) == "string" and BUILD or "dev")
local state = "title"
local G            -- active run
local menu         -- active overlay menu
local save
local endT, endInfo = 0, nil
local test = os.getenv("GD_TEST")
local touchCtx     -- defined with the touch handlers below
local kcPlan       -- GD_KILLCAM test: the strike to make

-- SAVE -----------------------------------------------------------------
local function ser(v, ind)
  ind = ind or ""
  if type(v) == "table" then
    local out = { "{\n" }
    for k, x in pairs(v) do
      local key = type(k) == "number" and ("[" .. k .. "]") or ("[" .. string.format("%q", k) .. "]")
      out[#out + 1] = ind .. "  " .. key .. " = " .. ser(x, ind .. "  ") .. ",\n"
    end
    out[#out + 1] = ind .. "}"
    return table.concat(out)
  elseif type(v) == "string" then return string.format("%q", v)
  else return tostring(v) end
end
local function saveGame() love.filesystem.write("save.lua", "return " .. ser(save)) end
local function loadSave()
  save = { legacy = {}, embers = 0, scores = {}, codex = {}, fullscreen = false, sound = true,
    tiltStrength = 2.0, enemyContrast = 0.5, enemySaturation = 0.5 }
  if love.filesystem.getInfo("save.lua") then
    local ok, chunk = pcall(love.filesystem.load, "save.lua")
    if ok and chunk then
      local ok2, t = pcall(chunk)
      if ok2 and type(t) == "table" then for k, v in pairs(t) do save[k] = v end end
    end
  end
end

-- MENUS ----------------------------------------------------------------
local function openMenu(m) m.sel = math.min(m.sel or (menu and m.keep and menu.sel) or 1, math.max(1, #m.items)); menu = m end
local function closeMenu() menu = nil end
Game.ui.menu, Game.ui.close = openMenu, closeMenu
Game.fx.float, Game.fx.burst, Game.fx.shake, Game.fx.shot = R.float, R.burst, R.shake, R.shot
-- RHYTHM (rhythm.lua, docs/rhythm-design.md): the beat clock judges each action, and
-- the sounds of blows and shots are held back a hair to land on the music's grid
local Rh = require "rhythm"
Game.beat = Rh.judge
Game.rhythmOn = function() return Rh.on and true or false end
Game.fx.beat = Rh.mark
local ON_GRID = { swing = true, hit = true, bow = true, thud = true, whoosh = true, block = true, fire = true, ["break"] = true }
Game.fx.sfx = function(name, vol)
  if ON_GRID[name] then S.playAt(name, vol, Rh.untilGrid(4)) else S.play(name, vol) end
end
Game.fx.door = R.doorSwing   -- a door swinging open or shut, or shaking under a foe's blows (render.lua)
Game.fx.levelup = function() Edge.pulse() end   -- screen edges pulse gold (edge.lua)
-- kill cam (cine.lua): some kills replay in slow motion; never under the headless self-test
Cine.init { R = R, S = S, Game = Game }
local deathFilmed = false
if not os.getenv("GD_LOGIC") then
  Game.fx.kill = Cine.onKill
  -- every death is filmed (anims.lua: fallen, kneel, spin); the end screen waits for it
  Game.fx.die = function(ev) deathFilmed = Cine.onDeath(ev); return deathFilmed end
  Game.fx.ankh = Cine.onAnkh   -- the Ankh saves the hero: A.notyet
  Game.fx.grapple = Cine.onGrapple   -- a grapple drag: the hook, the ground heaving up, the strike (A.grapple)
  Game.fx.win = Cine.onWin     -- the ending: the heroes at a campfire as the sun rises (A.ending, on the 3D stage)
  -- a level up: the hero rises in a blast of light (A.levelup); its `pulse` cue lights the gold
  -- edges. The Ankh's "not yet" (no level passed) only pulses the edges.
  Cine.onPulse = Edge.pulse
  Game.fx.levelup = function(lv) Edge.pulse(); if lv then Cine.onLevelUp() end end
  Game.fx.shrine = Cine.onShrine   -- a blessing taken: a glowing red ripple from the shrine
  Game.fx.thunder = Cine.onThunder -- a Thunder Stone smashed: a gold shock ring from the hero
  Game.fx.chest = Cine.onChest   -- opening a chest: a quick lid-pop, or the gilded chest's close-up in gold light (A.chest)
end
Game.locked = Cine.blocking
-- every new level opens with its intro cinematic (anims.lua A.intro), played by the same director
local introOn = true
local arrivedBy   -- how the hero came down to this floor: "climb" | "tombdoor" (nil: a new run)
-- below ground they drop in from above before looking round (A.introDrop), unless they
-- walked in through the pyramid's door
R.onLevelStart = function()
  local how = arrivedBy
  arrivedBy = nil
  if not introOn then return end
  local below = G and G.map and not D.outdoor[G.map.biome]
  Cine.play((below and how ~= "tombdoor") and "introdrop" or "intro")
end
-- the way down: film the hero climbing into the hole (or walking into the
-- pyramid's door), then the game builds the next floor and its intro fades up
Game.fx.descend = function(kind, go)
  if not introOn then return false end
  -- the pyramid's door faces south: the hero walks north, in through it
  arrivedBy = kind
  Cine.play(kind, { onEnd = go, dirx = 0, diry = -1, ang = -math.pi / 2 })
  return true
end
-- footsteps: a tiny sound and a ripple across the ground; sneaking steps are softer
Game.fx.step = function(x, y, sneak)
  S.play("step", sneak and 0.25 or 0.6)
  R.ripple(x, y, sneak and 0.45 or 1)
end

local openInventory
openInventory = function(sel)
  local items = {}
  for _, it in ipairs(G.p.bag) do
    local g, col = Game.itemGlyph(it)
    local d = D.items[it.id]
    local right = ""
    if it.n > 1 then right = "x" .. it.n elseif it.dur then right = math.ceil(100 * it.dur / d.dur) .. "%" end
    local desc = d.desc
    if d.crit then desc = string.format("%s. %d%% critical", (desc:gsub("%.$", "")), Game.critChance(it)) end   -- a weapon's critical chance, its +s counted
    items[#items + 1] = { label = Game.itemName(it), glyph = g, col = col, right = right, desc = desc, mark = it.eq, it = it,
      portrait = "item:" .. it.id,
      act = function()
        local used = Game.useItem(it)
        if used then closeMenu() end
      end }
  end
  -- enchantments ride along without a slot: listed after the bag, never dropped
  for _, el in ipairs(Game.enchants()) do
    local id = Game.ENCH_ITEM[el]
    local d = D.items[id]
    items[#items + 1] = { label = d.name, glyph = d.g, col = d.col, right = "imbued", desc = d.desc, portrait = "item:" .. id,
      act = function() end }
  end
  if #items == 0 then items[1] = { label = "(empty)", dim = true, act = function() end } end
  openMenu { title = "Bag", hint = #G.p.bag .. "/" .. Game.bagCap(), items = items, sel = sel, inv = true, portraits = true,
    foot = P.active and "A use/equip   X drop   B close"
      or T.enabled and "OK use/equip   DROP   BACK close" or "Enter use/equip   X drop   Esc close" }
end

-- LEGACY: embers buy upgrades that last across runs. Five tabs (D.legacyTabs), the
-- Feats (one-time bounties) and a free refund of everything bought.
local openLegacy
local function legacySpent()
  local n = 0
  for _, l in ipairs(D.legacy) do
    for r = 1, save.legacy[l.id] or 0 do n = n + l.cost * r end
  end
  return n
end
local function openLegacyTab(tab, sel)
  local items = {}
  for _, l in ipairs(D.legacy) do
    if l.tab == tab.id then
      local rank = save.legacy[l.id] or 0
      local cost = l.cost * (rank + 1)
      items[#items + 1] = { label = l.name .. " " .. string.rep(GL.PIP, rank) .. string.rep(".", l.max - rank), desc = l.desc,
        right = rank >= l.max and "max" or tostring(cost), dim = rank >= l.max,
        rightCol = (rank < l.max and save.embers < cost) and C.red or nil,
        act = function()
          if rank >= l.max then return end
          if save.embers < cost then S.play("block") return end
          save.embers = save.embers - cost
          save.legacy[l.id] = rank + 1
          saveGame(); S.play("level")
          openLegacyTab(tab, menu.sel)
        end }
    end
  end
  openMenu { title = "Legacy: " .. tab.name, hint = "Embers " .. save.embers, items = items, sel = sel,
    foot = tab.desc, back = function() openLegacy(tab.id) end }
end
local function openFeats()
  local items, done = {}, 0
  save.feats = save.feats or {}
  for _, f in ipairs(D.feats) do
    local got = save.feats[f.id]
    if got then done = done + 1 end
    items[#items + 1] = { label = f.name, desc = f.desc, right = got and "done" or ("+" .. f.embers), dim = got, mark = got or nil,
      rightCol = C.ember, act = function() end }
  end
  openMenu { title = "Feats", hint = done .. "/" .. #D.feats, items = items, foot = "Each pays its embers once, when the run ends",
    back = function() openLegacy("feats") end }
end
openLegacy = function(at)
  local items, sel = {}, 1
  for i, tab in ipairs(D.legacyTabs) do
    local have, total = 0, 0
    for _, l in ipairs(D.legacy) do if l.tab == tab.id then have = have + (save.legacy[l.id] or 0); total = total + l.max end end
    if tab.id == at then sel = i end
    items[#items + 1] = { label = tab.name, right = have .. "/" .. total, desc = tab.desc, act = function() openLegacyTab(tab) end }
  end
  local done = 0
  for _, f in ipairs(D.feats) do if save.feats and save.feats[f.id] then done = done + 1 end end
  if at == "feats" then sel = #items + 1 end
  items[#items + 1] = { label = "Feats", right = done .. "/" .. #D.feats, desc = "One-time bounties of embers", act = openFeats }
  local spent = legacySpent()
  items[#items + 1] = { label = "Refund all", right = spent > 0 and ("+" .. spent) or "", dim = spent == 0,
    desc = "Take back every ember spent, free, to try another setup",
    act = function()
      if spent == 0 then return end
      save.embers = save.embers + spent
      save.legacy = {}
      saveGame(); S.play("coin")
      openLegacy(); menu.sel = #menu.items
    end }
  openMenu { title = "Legacy", hint = "Embers " .. save.embers, items = items, sel = sel, foot = "Embers are earned at the end of every run" }
end


local function openCodex()
  local items = {}
  for _, m in ipairs(D.monsters) do
    local known = save.codex[m.id]
    items[#items + 1] = { label = known and m.name or "???", glyph = known and m.g or "?", col = known and m.col or C.dgrey,
      desc = known and (m.desc .. "  hp " .. m.hp) or "Not yet encountered", dim = not known, act = function() end,
      portrait = "mon:" .. m.id }
  end
  local ids = {}
  for id in pairs(D.items) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local d = D.items[id]
    local known = save.codex[id]
    items[#items + 1] = { label = known and d.name or "???", glyph = known and d.g or "?", col = known and d.col or C.dgrey,
      desc = known and d.desc or "Not yet found", dim = not known, act = function() end,
      portrait = "item:" .. id }
  end
  openMenu { title = "Codex", hint = "", items = items, portraits = true }
end

local toTitle
-- SETTINGS -------------------------------------------------------------
local RESOLUTIONS = {
  { 640, 360 },
  { 960, 540 },
  { 1280, 720 },
  { 1600, 900 },
  { 1920, 1080 },
  { 2560, 1440 },
  { 3840, 2160 },
}
local function resLabel()
  local w, h = save.resW or 1280, save.resH or 720
  return w .. "x" .. h
end
local function applyResolution()
  if T.mobile or test or os.getenv("GD_LOGIC") or os.getenv("GD_PORTRAIT") then return end
  local w, h = save.resW or 1280, save.resH or 720
  local cw, ch, flags = love.window.getMode()
  local fs = save.fullscreen and true or false
  if fs ~= flags.fullscreen or (not fs and (cw ~= w or ch ~= h)) then
    flags.fullscreen = fs
    flags.resizable = true
    flags.minwidth = 640
    flags.minheight = 360
    love.window.setMode(w, h, flags)
  end
end
local function cycleResolution(dir)
  local w, h = save.resW or 1280, save.resH or 720
  local idx = 3
  for i, r in ipairs(RESOLUTIONS) do
    if r[1] == w and r[2] == h then idx = i break end
  end
  idx = (idx - 1 + (dir or 1)) % #RESOLUTIONS + 1
  save.resW, save.resH = RESOLUTIONS[idx][1], RESOLUTIONS[idx][2]
  if save.fullscreen then save.fullscreen = false end
  applyResolution()
  saveGame()
  S.play("select")
end
local function toggleFullscreen()
  save.fullscreen = not save.fullscreen
  applyResolution()
  saveGame()
end
local function applySettings()
  R.setConfig { tilt = save.tiltStrength or 2.0, contrast = save.enemyContrast or 0.5, saturation = save.enemySaturation or 0.5,
    zoom = save.cameraZoom or 1.25 }
  R.uiScale = save.uiScale or 1
  R.detailed = save.glyphStyle ~= "classic"
  Cine.enabled = save.killcam ~= false
  S.setVolumes(save.masterVolume or 1, save.musicVolume or 0.5, save.sfxVolume or 1)
end
local function pct(v) return math.floor(v * 100 + 0.5) .. "%" end
local function volPct(v) return v == 0 and "off" or pct(v) end
local function openSettings()
  local items = {
    { label = "Text size", desc = "Size of the HUD and menu text. Phones keep text a readable size at 100%",
      slider = { key = "uiScale", min = 0.8, max = 1.5, step = 0.05, def = 1, fmt = pct } },
    { label = "Zoom", desc = "Camera zoom. 100% = the original view; right = closer",
      slider = { key = "cameraZoom", min = 0.75, max = 3, step = 0.05, def = 1.25, fmt = pct } },
    { label = "Tilt", desc = "How far the view leans when you tip the phone or a gyro controller. 0 = off",
      slider = { key = "tiltStrength", min = 0, max = 4, step = 0.25, def = 2.0,
        fmt = function(v) return v == 0 and "off" or string.format("x%.2g", v) end } },
    { label = "Enemy contrast", desc = "Enemies against the background: outline, glow and brightness",
      slider = { key = "enemyContrast", min = 0, max = 1, step = 0.05, def = 0.5, fmt = pct } },
    { label = "Enemy colour", desc = "Enemy saturation against the surroundings (right: vivid enemies, muted world)",
      slider = { key = "enemySaturation", min = 0, max = 1, step = 0.05, def = 0.5, fmt = pct } },
    { label = "Glyph style", right = save.glyphStyle == "classic" and "classic" or "detailed",
      desc = "Detailed: stacked multi-glyph art. Classic: one letter per thing",
      act = function(it)
        save.glyphStyle = save.glyphStyle == "classic" and "detailed" or "classic"
        it.right = save.glyphStyle; applySettings(); saveGame()
      end },
    { label = "Kill cam", right = save.killcam ~= false and "on" or "off",
      desc = "Critical (First Strike / Sneak) and boss kills: 1 in 10 replay up close in slow motion; oil kills: 1 in 2. Any key skips",
      act = function(it)
        save.killcam = save.killcam == false
        it.right = save.killcam and "on" or "off"; applySettings(); saveGame()
      end },
    { label = "Sound", right = save.sound and "on" or "off", desc = "Mute or unmute all sound, keeping the volumes below",
      act = function(it) save.sound = not save.sound; S.set(save.sound); it.right = save.sound and "on" or "off"; saveGame() end },
    { label = "Master volume", desc = "Everything: music, effects and ambience",
      slider = { key = "masterVolume", min = 0, max = 1, step = 0.05, def = 1, fmt = volPct } },
    { label = "Music volume", desc = "The level themes",
      slider = { key = "musicVolume", min = 0, max = 1, step = 0.05, def = 0.5, fmt = volPct } },
    { label = "Sound FX volume", desc = "Effects, footsteps, ambience and birdsong",
      slider = { key = "sfxVolume", min = 0, max = 1, step = 0.05, def = 1, fmt = volPct } },
    { label = "Auto update", right = save.autoUpdate ~= false and "on" or "off",
      desc = "On launch, download the newest build in the background and start from it (about 20 MB)",
      act = function(it) save.autoUpdate = not (save.autoUpdate ~= false); it.right = save.autoUpdate and "on" or "off"; saveGame()
        Up.start(save.autoUpdate) end },
  }
  if not T.mobile then
    table.insert(items, 7, { label = "Resolution", right = resLabel(),
      desc = "Desktop window resolution (Enter or Left/Right to change)",
      step = function(it, dir) cycleResolution(dir); it.right = resLabel() end,
      act = function(it) cycleResolution(1); it.right = resLabel() end })
    table.insert(items, 8, { label = "Fullscreen", right = save.fullscreen and "on" or "off",
      desc = "Toggle fullscreen mode (F11)",
      act = function(it) toggleFullscreen(); it.right = save.fullscreen and "on" or "off" end })
  end
  if T.mobile or T.enabled then
    table.insert(items, 6, { label = "Touch controls", desc = "Opacity of the on-screen controls",
      slider = { min = 0.1, max = 1, step = 0.05, def = 0.35, fmt = pct,
        get = function() return T.opacity end, set = function(v) T.opacity = v; save.touchOpacity = v end } })
  end
  items[#items + 1] = { label = "Reset to defaults", act = function()
    for _, it in ipairs(items) do
      local sl = it.slider
      if sl then if sl.set then sl.set(sl.def) else save[sl.key] = sl.def end end
      if it.label == "Resolution" then save.resW, save.resH = 1280, 720; applyResolution(); it.right = resLabel() end
      if it.label == "Fullscreen" then it.right = save.fullscreen and "on" or "off" end
    end
    applySettings(); saveGame(); S.play("select")
  end }
  for _, it in ipairs(items) do
    local sl = it.slider
    if sl then
      sl.get = sl.get or function() return save[sl.key] or sl.def end
      sl.set = sl.set or function(v) save[sl.key] = v end
      it.act = it.act or function() end
    end
  end
  openMenu { title = "Settings", hint = "", items = items, sliders = true,
    foot = "Left/right or tap the bar to adjust" }
end
-- move a slider by n steps, or to a fraction 0..1 of its range
local function nudgeSlider(it, n, frac)
  local sl = it.slider
  local v = frac and (sl.min + frac * (sl.max - sl.min)) or (sl.get() + n * sl.step)
  v = math.floor(v / sl.step + 0.5) * sl.step
  v = math.max(sl.min, math.min(sl.max, v))
  if v ~= sl.get() then sl.set(v); applySettings(); saveGame(); S.play("select") end
end
local openPause
-- CHARACTER: every stat with where it comes from, then the build (Game.statSheet)
local function openCharacter(sel)
  local p, h = G.p, Game.hero()
  local items = {}
  local function head(s) items[#items + 1] = { label = s, header = true, dim = true, act = function() end } end
  local function row(t) t.portrait = "hero:" .. h.id; t.act = t.act or function() end; items[#items + 1] = t end
  row { label = "Level " .. p.lv, right = p.xp .. "/" .. Game.xpNeed(p.lv) .. " xp",
    desc = "Health " .. p.hp .. "/" .. p.maxhp .. ", energy " .. p.en .. "/" .. p.maxen .. ", coins " .. p.gold }
  row { label = "Foes here", right = Game.threatLine(),
    desc = "The dungeon grows with each depth and each level you clear in a run. It never grows with your hero" }
  local group
  for _, r in ipairs(Game.statSheet()) do
    if r.group ~= group then group = r.group; head(group) end
    row { label = r.name, right = r.value, rightCol = r.delta > 0 and C.lime or (r.delta < 0 and C.red or nil), desc = r.desc }
  end
  local tl = Game.talentList()
  if #tl > 0 then
    head("Talents")
    for _, e in ipairs(tl) do
      local t, n = e[1], e[2]
      row { label = t.name, right = t.max > 1 and (n .. "/" .. t.max) or D.tierName[t.tier], rightCol = D.tierCol[t.tier],
        desc = t.desc .. (t.cost and (". Cost: " .. t.cost) or "") }
    end
  end
  local carried = {}
  for id in pairs(p.relics) do carried[#carried + 1] = id end
  for _, it in ipairs(p.bag) do if D.items[it.id].kind == "charm" then carried[#carried + 1] = it.id end end
  for _, el in ipairs(Game.enchants()) do carried[#carried + 1] = Game.ENCH_ITEM[el] end
  table.sort(carried)
  if #carried > 0 then
    head("Relics, charms and enchantments")
    for _, id in ipairs(carried) do row { label = D.items[id].name, desc = D.items[id].desc } end
  end
  local cursed = false
  for _, b in ipairs(D.bargains) do
    if p.curses[b.id] then
      if not cursed then cursed = true; head("Curses") end
      row { label = b.name, desc = b.desc }
    end
  end
  openMenu { title = "Character", hint = h.name, items = items, sel = sel or 1, portraits = true,
    foot = "Select a stat to see where it comes from", back = function() openPause(2) end }
end
openPause = function(sel)
  local items = {
    { label = "Resume", act = closeMenu },
    { label = "Character", desc = "Your stats, talents and everything else in the build", act = function() openCharacter() end },
    { label = "Codex", act = openCodex },
    { label = "Settings", act = openSettings },
    { label = "Fullscreen", act = toggleFullscreen },
    { label = "Abandon run", act = function() closeMenu(); toTitle() end },
  }
  if T.mobile then -- phones are always fullscreen
    for i = #items, 1, -1 do if items[i].label == "Fullscreen" then table.remove(items, i) end end
  end
  openMenu { title = "Paused", hint = "", items = items, sel = sel,
    foot = P.active and "Stick pick  LB move  D-pad pick  RB use  A act/wait  B fire  X hook/throw  Y bag  Back map  RS zoom"
      or T.enabled and "Pad move  ACT interact  hold WAIT rest  BAG items"
      or "WADX/QEZC move  S wait/act  Space fire  1-9 pick  F hook/throw  I bag  M map  K codex  V character  -/= zoom" }
end

local titleSel = 1
local titleItems = T.mobile and { "Start", "Legacy", "Codex", "Settings", "Quit" }
  or { "Start", "Legacy", "Codex", "Settings", "Fullscreen", "Quit" }

local function startRun(level, hero)
  R.clearFx(); Cine.reset(); Edge.reset()
  deathFilmed = false
  closeMenu()
  G = Game.newRun(save, level, hero)
  R.snapCam(G)
  state = "play"
  endInfo = nil
end
-- The menu's backdrop is level 1's forest floor with the whole map in view and
-- no hero: the camera drifts slowly from one open clearing to another.
local PAN_SPEED = 0.55   -- tiles per second
local function openness(m, x, y)
  local n = 0
  for dy = -3, 3 do for dx = -3, 3 do if Gen.walk[Gen.get(m, x + dx, y + dy)] then n = n + 1 end end end
  return n
end
local function nextClearing(bd)
  local m = G.map
  local best, bs
  for _, c in ipairs(Gen.freeCells(m)) do
    local d = math.sqrt((c.x - bd.x) ^ 2 + (c.y - bd.y) ^ 2)
    if d >= 14 and d <= 40 then
      local s = openness(m, c.x, c.y) + love.math.random() * 12
      if not bs or s > bs then best, bs = c, s end
    end
  end
  best = best or Gen.freeCells(m)[1]
  bd.goal, bd.dist = best, Gen.bfs(m, best.x, best.y)
end
local function startBackdrop()
  local m, p = G.map, G.p
  for i = 1, m.w * m.h do G.seen[i], G.vis[i] = true, true end
  if D.outdoor[m.biome] then for i = 1, m.w * m.h do G.light[i] = math.max(G.light[i] or 0, 0.3) end end
  G.backdrop = { x = p.x, y = p.y, vx = 0, vy = 0 }
  nextClearing(G.backdrop)
end
-- glide toward a point a few steps along the path to the goal, easing the velocity
local function panBackdrop(dt)
  local bd, m, p = G.backdrop, G.map, G.p
  local tx, ty = math.floor(bd.x + 0.5), math.floor(bd.y + 0.5)
  if bd.dist[Gen.idx(m, tx, ty)] then
    for _ = 1, 4 do
      local here, nx, ny = bd.dist[Gen.idx(m, tx, ty)], tx, ty
      for dy = -1, 1 do for dx = -1, 1 do
        local d = bd.dist[Gen.idx(m, tx + dx, ty + dy)]
        if d and d < here then here, nx, ny = d, tx + dx, ty + dy end
      end end
      tx, ty = nx, ny
    end
  else
    tx, ty = bd.goal.x, bd.goal.y
  end
  local dx, dy = tx - bd.x, ty - bd.y
  local d = math.sqrt(dx * dx + dy * dy)
  if math.abs(bd.goal.x - bd.x) + math.abs(bd.goal.y - bd.y) < 1.5 then nextClearing(bd) end
  local wx, wy = 0, 0
  if d > 0.01 then wx, wy = dx / d * PAN_SPEED, dy / d * PAN_SPEED end
  local e = math.min(1, dt * 0.8)
  bd.vx, bd.vy = bd.vx + (wx - bd.vx) * e, bd.vy + (wy - bd.vy) * e
  bd.x, bd.y = bd.x + bd.vx * dt, bd.y + bd.vy * dt
  p.x, p.y, p.rx, p.ry = bd.x, bd.y, bd.x, bd.y
end

toTitle = function()
  R.clearFx(); Cine.reset(); Edge.reset()
  G = Game.newRun(save) -- backdrop
  startBackdrop()
  R.snapCam(G)
  state = "title"
end

-- Start: choose a hero, then a level (each level is its own run), then the run
-- begins. The last hero and level played are preselected; going back from the
-- level select returns to the hero select.
-- Set SHOW_HERO_STATS = false to hide the character stats breakdown on the hero select screen.
local SHOW_HERO_STATS = true

local function heroStatLines(h)
  local lg = save and save.legacy or {}
  local hp = h.hp + 4 * (lg.vigor or 0)
  local en = h.en + (lg.stamina or 0)
  local wId = "dagger"
  for _, id in ipairs(h.kit) do
    if D.items[id].kind == "weapon" then wId = id break end
  end
  local wPlus = 0
  if (lg.armory or 0) >= 1 then
    if wId == "dagger" then
      wId = "sword"
      if lg.armory >= 2 then wPlus = 1 end
    elseif wId == "sword" then
      wPlus = lg.armory
    end
  end
  local wd = D.items[wId]
  local mBon = h.melee or 0
  local mMin, mMax = wd.dmg[1] + wPlus + mBon, wd.dmg[2] + wPlus + mBon
  local ranged
  if h.mana then
    local d = D.items.wand
    ranged = string.format("Wand %d-%d (%d mp, 1/%dt)", d.dmg[1], d.dmg[2], h.mana, Game.MANA_RECHARGE)
  elseif h.arrows then
    local d, bp = D.items.bow, (h.kitPlus and h.kitPlus.bow) or 0
    ranged = string.format("Bow %d-%d (%d arrows, %d%% return)", d.dmg[1] + bp, d.dmg[2] + bp, h.arrows, math.floor(Game.AMAZON_ARROW_RECOVER * 100 + 0.5))
  elseif h.grapple then
    ranged = string.format("Grapple: stun %d + critical", Game.GRAPPLE_STUN)
  elseif h.throws then
    local d = D.items.dagger
    local tMin = math.floor(d.dmg[1] * Game.THROW_MULT + 0.5)
    local tMax = math.floor(d.dmg[2] * Game.THROW_MULT + 0.5)
    ranged = string.format("Throw Dagger %d-%d (100%% return)", tMin, tMax)
  else
    ranged = "None"
  end
  local kit = {}
  for i, id in ipairs(h.kit) do
    if i == 1 and wId == "sword" then
      kit[#kit + 1] = "Sword" .. (wPlus > 0 and (" +" .. wPlus) or "")
    else
      kit[#kit + 1] = D.items[id].name
    end
  end
  if h.arrows then kit[#kit + 1] = h.arrows .. " Arrows" end
  local melee = string.format("%s %d-%d%s, %d%% crit", wd.name, mMin, mMax, mBon > 0 and (" (+" .. mBon .. ")") or "",
    Game.critChance({ id = wId, plus = wPlus }))
  if h.fists then   -- the Monk: fists (Armory: in Brass Knuckles +1 / +2), knock-back
    local kp = lg.armory or 0
    melee = string.format("Fists %d-%d (%d%% crit, knock-back)", Game.FIST_DMG[1] + kp, Game.FIST_DMG[2] + kp, Game.FIST_CRIT + Game.PLUS_CRIT * kp)
    ranged = "None"
    if kp > 0 then kit[#kit + 1] = "Brass Knuckles +" .. kp elseif #kit == 0 then kit[1] = "Bare hands" end
  end
  return {
    { "Health", tostring(hp) .. ((lg.vigor or 0) > 0 and string.format(" (%d+%d)", h.hp, 4 * lg.vigor) or ""), C.red },
    { "Energy", tostring(en), C.yellow },
    { "Melee",  melee, C.white },
    { "Ranged", ranged, C.cyan },
    { "Kit",    table.concat(kit, ", "), C.grey },
  }
end

local openLevels
local function openHeroes()
  local items, sel = {}, 1
  for i, h in ipairs(D.heroes) do
    if h.id == save.hero then sel = i end
    items[#items + 1] = {
      label = h.name,
      desc = h.desc,
      right = SHOW_HERO_STATS and ("hp " .. (h.hp + 4 * ((save.legacy and save.legacy.vigor) or 0))) or nil,
      stats = SHOW_HERO_STATS and heroStatLines(h) or nil,
      portrait = "hero:" .. h.id,
      act = function() save.hero = h.id; saveGame(); openLevels(h.id) end,
    }
  end
  openMenu { title = "Choose your hero", hint = "", items = items, sel = sel, portraits = true }
end

openLevels = function(hero)
  local items, sel = {}, 1
  for i, lv in ipairs(D.levels) do
    if i == save.level then sel = i end
    items[#items + 1] = { label = lv.short .. string.rep(" ", 4 - #lv.short) .. lv.name, desc = lv.desc,
      act = function() save.level = i; saveGame(); startRun(i, hero) end }
  end
  local h
  for _, x in ipairs(D.heroes) do if x.id == hero then h = x end end
  openMenu { title = "Choose a level", hint = h and h.name or "", items = items, sel = sel,
    foot = "Each level is a separate run", back = openHeroes }
end

local EMBERS_PER_LEVEL, EMBERS_PER_BOSS, EMBER_SENSE = 2, 25, 0.10
local function finishRun(won)
  local p = G.p
  local through = G.levelsCleared or 0   -- whole levels already won on the way here
  local embers = math.floor(p.gold / 10) + (G.depth - 1 + 8 * through) * 4 + (won and 60 or 0) + 60 * through
    + EMBERS_PER_LEVEL * p.lv + EMBERS_PER_BOSS * (G.bossKills or 0)
  embers = math.floor(embers * (1 + EMBER_SENSE * (save.legacy.embers or 0)) + 0.5)   -- Legacy: Ember Sense
  local feats = Game.checkFeats(won)   -- one-time bounties, paid on top
  for _, f in ipairs(feats) do embers = embers + f.embers end
  local score = p.gold + (G.depth - 1 + 8 * through) * 100 + G.kills * 5 + (won and 1000 or 0) + 1000 * through
  save.embers = save.embers + embers
  table.insert(save.scores, score)
  table.sort(save.scores, function(a, b) return a > b end)
  save.scores[6] = nil
  saveGame()
  endInfo = { won = won, embers = embers, feats = feats, score = score, depth = G.depth, cause = G.cause, kills = G.kills, level = Game.level(), hero = Game.hero() }
  state = "over"
  endT = 0
end

-- LOVE CALLBACKS -------------------------------------------------------
R.smooth = T.mobile -- fill phone screens exactly; desktop keeps whole-pixel scaling

function love.load()
  -- GD_PORTRAIT: render design portraits for proofing (portrait.lua) and quit
  if os.getenv("GD_PORTRAIT") then
    Portrait.run(os.getenv("GD_PORTRAIT"))
    love.event.quit()
    return
  end
  love.keyboard.setKeyRepeat(true)
  loadSave()
  Up.start(save.autoUpdate ~= false)   -- look for a newer build in the background
  Tilt.init()
  applyResolution()
  R.load()
  S.load()
  S.set(save.sound)
  T.opacity = save.touchOpacity or T.opacity
  applySettings()
  T.onOpacity = function(v) save.touchOpacity = v; saveGame() end
  if P.connected() then T.enabled = false end
  toTitle()
  if os.getenv("GD_LOGIC") then
    local ok, err = xpcall(function() require("selftest")(save) end, debug.traceback)
    if not ok then print("SELFTEST FAIL", err) end
    love.event.quit(ok and 0 or 1)
    return
  end
  if os.getenv("GD_BALANCE") then   -- GD_BALANCE=1: the balance model (tools/balance.lua; source runs only)
    local ok, err = xpcall(function() love.filesystem.load("tools/balance.lua")()(save) end, debug.traceback)
    if not ok then print("BALANCE FAIL", err) end
    love.event.quit(ok and 0 or 1)
    return
  end
  if test then
    introOn = os.getenv("GD_INTRO") ~= nil   -- GD_INTRO=1: play the level intro in test runs
    love.math.setRandomSeed(tonumber(test) or 1)
    if os.getenv("GD_HOUR") then Game.START_HOUR = tonumber(os.getenv("GD_HOUR")) end
    if os.getenv("GD_TITLE") then
      if os.getenv("GD_TITLE") == "levels" then openLevels(os.getenv("GD_HERO") or save.hero) end -- GD_TITLE=levels: the level select (after the hero)
      if os.getenv("GD_TITLE") == "heroes" then               -- GD_TITLE=heroes: the hero select (GD_SEL picks the row)
        openHeroes(); menu.sel = tonumber(os.getenv("GD_SEL") or "") or menu.sel
      end
      return
    end
    startRun(tonumber(os.getenv("GD_LEVEL") or "") or 1, os.getenv("GD_HERO")) -- GD_HERO=warrior|mage|amazon|hook|monk
    local dd = tonumber(os.getenv("GD_DEPTH") or "")
    if dd then Game.enter(dd); R.snapCam(G) end
    if os.getenv("GD_MANA") then G.p.mana = tonumber(os.getenv("GD_MANA")) end -- GD_MANA=n: charges left (Mage)
    -- GD_MENU=codex|bag|settings|pause|legacy: open that menu (GD_SEL picks the row; GD_KNOWN=1 fills the codex)
    local gm = os.getenv("GD_MENU")
    if gm then
      if os.getenv("GD_KNOWN") then
        for _, m in ipairs(D.monsters) do save.codex[m.id] = true end
        for id in pairs(D.items) do save.codex[id] = true end
      end
      -- GD_TALENT=id,id: talents already taken. GD_MENU=character | levelup | legacy:<tab> | feats
      for id in (os.getenv("GD_TALENT") or ""):gmatch("[%w_]+") do if D.talentById[id] then Game.takeTalent(id) end end
      local open = { codex = openCodex, settings = openSettings, pause = openPause, legacy = openLegacy,
        character = openCharacter, feats = openFeats,
        levelup = function() G.p.picks = 1; G.p.lv = tonumber(os.getenv("GD_LV") or "") or G.p.lv; Game.offerTalent() end }
      for _, tab in ipairs(D.legacyTabs) do open["legacy:" .. tab.id] = function() openLegacyTab(tab) end end
      ;(open[gm] or openInventory)()
      menu.sel = math.min(#menu.items, tonumber(os.getenv("GD_SEL") or "") or 1)
    end
    -- GD_PEEK=1: stand a few steps in front of the way down (the pyramid door on the island)
    if os.getenv("GD_PEEK") and os.getenv("GD_PEEK") ~= "start" and (G.map.exit or G.map.boss) then
      local Gen, e = require "gen", G.map.exit or G.map.boss
      local bx, by, bd = G.p.x, G.p.y, 1e9
      for y = e.y - 5, e.y + 5 do for x = e.x - 5, e.x + 5 do
        local d = math.abs(math.max(math.abs(x - e.x), math.abs(y - e.y)) - 3) + (y < e.y and 0.5 or 0)
        if Gen.get(G.map, x, y) == "floor" and d < bd then bx, by, bd = x, y, d end
      end end
      G.p.x, G.p.y, G.p.rx, G.p.ry = bx, by, bx, by
      Game.computeFOV(); R.snapCam(G)
    end
    -- GD_CLIMB=1: stand on the way down and take it (films the climb; stills at GD_KCTIMES).
    -- GD_CLIMB=look: stand a couple of steps from it instead (to see the hole and its stones)
    if os.getenv("GD_CLIMB") then
      local Gen, look = require "gen", os.getenv("GD_CLIMB") == "look"
      for y = 1, G.map.h do for x = 1, G.map.w do
        if G.map.t[(y - 1) * G.map.w + x] == "stairs" then
          local px, py = x, y
          if look then
            for _, o in ipairs { { 0, 2 }, { 2, 0 }, { -2, 0 }, { 0, -2 }, { 1, 2 }, { -1, 2 } } do
              local w = Gen.walk[Gen.get(G.map, x + o[1], y + o[2])]
              if w then px, py = x + o[1], y + o[2]; break end
            end
          end
          G.p.x, G.p.y, G.p.rx, G.p.ry = px, py, px, py
        end
      end end
      Game.computeFOV(); R.snapCam(G)
      if not look then kcPlan = { act = "descend" } end
    end
    -- GD_GEAR="axe,shield,bow": equip these (weapon id, shield, bow; "none" = empty hands)
    local gear = os.getenv("GD_GEAR")
    if gear then
      local p = G.p
      if p.weapon then p.weapon.eq = nil; p.weapon = nil end
      for id in gear:gmatch("[^,]+") do
        if id ~= "none" then
          local it = Game.newItem(id)
          local slot = D.items[id].kind
          it.eq = true; p.bag[#p.bag + 1] = it; p[slot] = it
        end
      end
    end
    -- GD_ENCH="fire,shock,poison": hold these enchantments; with GD_ENCH_MARK=1 every foe
    -- also starts burning, shocked and poisoned (to proof the markers)
    local ench = os.getenv("GD_ENCH")
    if ench then
      for el in ench:gmatch("[^,]+") do Game.addItem(Game.newItem(Game.ENCH_ITEM[el])) end
      if os.getenv("GD_ENCH_MARK") then
        local Gen = require "gen"
        for _, d in ipairs { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } } do   -- a stunned foe beside the hero to look at
          local x, y = G.p.x + d[1], G.p.y + d[2]
          if Gen.walk[Gen.get(G.map, x, y)] and not G.monAt[Gen.idx(G.map, x, y)] then
            local m = Game.spawnMon(D.monById[os.getenv("GD_KCMON") or "skel"], x, y); m.hp, m.maxhp, m.stun = 999, 999, 999
            break
          end
        end
        for _, m in ipairs(G.mons) do m.burn, m.shock, m.poison = 99, 99, 99 end
        Game.computeFOV()
      end
    end
    -- GD_KILLCAM=executioner|vertigo|impact|any: put a foe (GD_KCMON, default a
    -- skeleton) next to the hero, kill it with GD_KCACT (melee | fire | throw |
    -- oil) and save kcNN.png stills through the kill cam, then quit
    -- GD_DEATHCAM=fallen|kneel|spin|any: a foe (GD_KCMON) next to the hero deals
    -- a fatal blow; stills through the death cam, then one of the end screen
    if os.getenv("GD_DEATHCAM") then
      local p = G.p
      -- GD_DEATHCAM=notyet: the hero carries an Ankh, so the blow films A.notyet instead
      if os.getenv("GD_DEATHCAM") == "notyet" then Game.addItem(Game.newItem("ankh")) end
      local def = D.monById[os.getenv("GD_KCMON") or "skel"] or D.monsters[1]
      for _, m in ipairs(G.mons) do if math.max(math.abs(m.x - p.x), math.abs(m.y - p.y)) <= 6 then m.hp = -1 end end
      for i = #G.mons, 1, -1 do local m = G.mons[i]; if m.hp < 0 then G.monAt[(m.y - 1) * G.map.w + m.x] = nil; table.remove(G.mons, i) end end
      for _, d in ipairs { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { -1, -1 } } do
        local x, y = p.x + d[1], p.y + d[2]
        if Gen.walk[Gen.get(G.map, x, y)] and not G.monAt[(y - 1) * G.map.w + x] then
          local m = Game.spawnMon(def, x, y); m.awake = true
          kcPlan = { act = "die", foe = m }
          break
        end
      end
      Game.computeFOV(); R.snapCam(G)
    end
    if os.getenv("GD_CHEST") then   -- GD_CHEST=1: a gilded chest beside the hero (who is given a key), opened on film
      local Gen, p = require "gen", G.p
      for _, d in ipairs { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { -1, -1 } } do
        local x, y = p.x + d[1], p.y + d[2]
        if Gen.walk[Gen.get(G.map, x, y)] and not G.monAt[(y - 1) * G.map.w + x] and not G.items[(y - 1) * G.map.w + x] then
          Gen.set(G.map, x, y, os.getenv("GD_CHEST") == "plain" and "chest" or "gchest")   -- GD_CHEST=plain: a regular chest
          Game.addItem(Game.newItem("key"))
          kcPlan = { act = "melee", dx = d[1], dy = d[2] }
          break
        end
      end
    end
    if os.getenv("GD_KILLCAM") then
      local p, ranged = G.p, (os.getenv("GD_KCACT") or "melee") ~= "melee"   -- melee | fire | throw | oil | hook
      local def = D.monById[os.getenv("GD_KCMON") or "skel"] or D.monsters[1]
      local best
      for _, d in ipairs { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { -1, -1 }, { 1, -1 }, { -1, 1 } } do
        local r = ranged and (tonumber(os.getenv("GD_KCDIST")) or 3) or 1   -- GD_KCDIST: how far off a ranged target stands
        local x, y = p.x + d[1] * r, p.y + d[2] * r
        local ok = Gen.walk[Gen.get(G.map, x, y)] and not G.monAt[(y - 1) * G.map.w + x]
        if ok and ranged then   -- a clear line for the shot
          for k = 1, r - 1 do if not Gen.walk[Gen.get(G.map, p.x + d[1] * k, p.y + d[2] * k)] then ok = false end end
        end
        if ok then best = { x, y, d[1], d[2] } break end
      end
      for _, m in ipairs(G.mons) do   -- clear the stage
        if math.max(math.abs(m.x - p.x), math.abs(m.y - p.y)) <= 6 then m.hp = -1 end
      end
      for i = #G.mons, 1, -1 do local m = G.mons[i]; if m.hp < 0 then G.monAt[(m.y - 1) * G.map.w + m.x] = nil; table.remove(G.mons, i) end end
      if best then
        local m = Game.spawnMon(def, best[1], best[2])
        m.hp, m.awake = tonumber(os.getenv("GD_KCHP")) or 1, true   -- GD_KCHP: a foe that survives the blow
        kcPlan = { act = os.getenv("GD_KCACT") or "melee", dx = best[3], dy = best[4] }
      end
      if (os.getenv("GD_KCACT") or "") == "hook" and not p.grapple then p.bag[#p.bag + 1] = Game.newItem("hook") end
      if (os.getenv("GD_KCACT") or "") == "oil" then local it = Game.newItem("oil"); p.bag[#p.bag + 1] = it; kcPlan.oil = it end
      if p.bow then p.bag[#p.bag + 1] = Game.newItem("arrows", 6) end
      Game.computeFOV(); R.snapCam(G)
    end
  end
end

local shots, frame, tstep = 0, 0, 0
local lvSeen
local KC_TIMES = { -0.9, -0.6, -0.4, -0.2, -0.08, 0.01, 0.06, 0.15, 0.45, 0.9, 1.4, 1.8, 2.1 }
if os.getenv("GD_KCTIMES") then   -- override the still times: GD_KCTIMES="0.02,0.3"
  KC_TIMES = {}
  for v in os.getenv("GD_KCTIMES"):gmatch("[^,]+") do KC_TIMES[#KC_TIMES + 1] = tonumber(v) end
end
local kcShot, kcStarted = 1, false
-- GD_REC=1 (with GD_KILLCAM or GD_DEATHCAM): film it. The clock runs in fixed
-- 1/30 s steps, so the frames make a smooth 30 fps video however slow the
-- (software) renderer is
local rec, recN = os.getenv("GD_REC") ~= nil, 0
-- GD_NOCAM=n (with GD_KILLCAM): strike without a kill cam and film n frames of
-- plain play (the shot, its light, the burst)
local nocam = os.getenv("GD_NOCAM") ~= nil
local sweep   -- GD_SWEEP=1 (with GD_CHECK and an open menu): step through screen densities, text sizes and rows, one per frame
local function testDrive(dt)
  frame = frame + 1
  if os.getenv("GD_SWEEP") and menu then
    if not sweep then
      sweep = {}
      for _, dp in ipairs { 1, 1.5, 2, 2.25, 2.625, 3, 3.5, 4 } do
        for _, sc in ipairs { 0.8, 1, 1.25, 1.5 } do
          for sel = 1, math.min(#menu.items, 4) do sweep[#sweep + 1] = { dp, sc, sel } end
        end
      end
      sweep.i = 0
    end
    sweep.i = sweep.i + 1
    local c = sweep[sweep.i]
    if not c then love.event.quit() return end
    R.DP, R.uiScale, menu.sel = c[1], c[2], c[3]
    print("CASE", c[1], c[2], c[3])
    return
  end
  if rec and frame >= 22 then   -- GD_REC=1: every frame (fixed 1/30 s steps) as recNNNN.png
    recN = recN + 1
    love.graphics.captureScreenshot(string.format("rec%04d.png", recN))
  end
  -- GD_SCENE=aim|shot|poison|shop|door (with GD_FRAMES): stage one of the newer systems for stills.
  -- aim: three foes, an oil flask being aimed (stepped to the 2nd target); shot: the same, aiming the
  -- hero's ranged attack (GD_HERO=amazon for the bow, mage for the wand); poison: a Poison Bomb
  -- among foes; shop: a Pedlar with too few coins (red prices); door: the hero shuts a door at frame 40
  local scene = os.getenv("GD_SCENE")
  if scene and state == "play" and (frame == 34 or (scene == "door" and frame == 40)) then
    local Gen, p = require "gen", G.p
    if frame == 34 then
      G.mons, G.monAt = {}, {}
      if scene == "door" then
        local best
        for y = 2, G.map.h - 1 do for x = 2, G.map.w - 1 do
          if not best and Gen.get(G.map, x, y) == "door" and Gen.walk[Gen.get(G.map, x - 1, y)] and Gen.walk[Gen.get(G.map, x + 1, y)] then best = { x, y } end
        end end
        if best then Gen.set(G.map, best[1], best[2], "dooropen"); p.x, p.y, p.rx, p.ry = best[1], best[2], best[1], best[2] end
      elseif scene == "shop" then
        for _, d in ipairs { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
          if Gen.walk[Gen.get(G.map, p.x + d[1], p.y + d[2])] then
            Gen.set(G.map, p.x + d[1], p.y + d[2], "merchant"); p.gold = tonumber(os.getenv("GD_GOLD") or "") or 70
            Game.computeFOV(); Game.act(d[1], d[2]) break
          end
        end
      else
        local n = 0
        for r = 2, 4 do for dy = -r, r do for dx = -r, r do
          local x, y = p.x + dx, p.y + dy
          local tt = Gen.get(G.map, x, y)
          if n < 3 and math.max(math.abs(dx), math.abs(dy)) == r and (tt == "floor" or tt == "grass") and G.vis[Gen.idx(G.map, x, y)] then
            if n < 3 and not G.monAt[Gen.idx(G.map, x, y)] and love.math.random() < 0.25 then
              local m = Game.spawnMon(D.monById[n == 1 and "skel" or "rat"], x, y); m.awake, m.stun, m.hp = true, 99, 99; n = n + 1
            end
          end
        end end end
        Game.computeFOV()
        if scene == "shot" then Game.fire(); Game.aimStep(1)   -- the hero's own ranged attack, aimed at the 2nd foe
        else
          local it = Game.newItem(scene == "aim" and "oil" or "poison"); Game.addItem(it); Game.useItem(it)
          if scene == "aim" then Game.aimStep(1) end
        end
      end
      R.snapCam(G)
    else Game.wait() end
  end
  -- GD_QUICK=1 (with GD_FRAMES): a controller player's view: a stocked quick bar (oil picked)
  -- and the stick's move pick on a foe beside the hero (the red outline); GD_QUICK=2: on an empty square
  if os.getenv("GD_QUICK") and state == "play" and frame == 34 then
    local p = G.p
    local bow = Game.newItem("bow"); p.bag[#p.bag + 1] = bow; bow.eq = true; p.bow = bow
    for _, id in ipairs { "arrows", "dagger", "oil", "bolas", "smoke" } do p.bag[#p.bag + 1] = Game.newItem(id, id == "arrows" and 7 or 2) end
    G.qsel = "oil"
    P.active = true; T.enabled = false
    G.mons, G.monAt = {}, {}
    local Gen = require "gen"
    for _, d in ipairs { { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 0 }, { 0, -1 } } do
      local x, y = p.x + d[1], p.y + d[2]
      if not Gen.opaque[G.map.t[(y - 1) * G.map.w + x]] then
        P.aim = { d[1], d[2] }
        if os.getenv("GD_QUICK") == "1" then local m = Game.spawnMon(D.monById.rat, x, y); m.awake = false end
        break
      end
    end
    Game.computeFOV()
  end
  if os.getenv("GD_SHRINE") and state == "play" and frame == 40 then   -- GD_SHRINE=1 (with GD_FRAMES): a shrine beside the hero, its ripple
    local Gen, p = require "gen", G.p
    for _, d in ipairs { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
      if Gen.walk[Gen.get(G.map, p.x + d[1], p.y + d[2])] then
        Gen.set(G.map, p.x + d[1], p.y + d[2], "shrine"); Game.fx.shrine(p.x + d[1], p.y + d[2]) break
      end
    end
  end
  local idleN = os.getenv("GD_IDLE")   -- GD_IDLE=1|2|3: play that idle of the hero's (GD_HERO), stills at GD_KCTIMES
  local cineName = os.getenv("GD_CINE") or (idleN and "idle")
  if cineName and state == "play" and not kcStarted and frame == 40 then   -- GD_CINE=<name>: play a named sequence
    kcPlan = kcPlan or {}
    if idleN then Cine.playIdle(tonumber(idleN)) else Cine.play(cineName) end
  end
  -- GD_WIN=1: win the run (the ending plays, stills at GD_KCTIMES, then the victory
  -- screen over its last shot as kcover.png); GD_WIN=skip: skip the ending at once
  local winMode = os.getenv("GD_WIN")
  if winMode and state == "play" and frame == 40 and not G.won then
    kcPlan = kcPlan or {}
    G.won = true; Game.fx.win()
    print("WIN", Cine.current and Cine.current.name)
  end
  if winMode == "skip" and frame == 70 then love.keypressed("space", "space", false); print("SKIP", Cine.time()) end
  if winMode and kcStarted and not Cine.active then
    if state == "over" and endT > 1.2 then
      love.graphics.captureScreenshot("kcover.png"); print("KC over", state, "stage", Cine.stage())
      kcPlan = nil; winMode = nil; love.event.quit()
    end
    return
  end
  if kcPlan then   -- GD_KILLCAM / GD_CINE: strike (or play), then stills through the cinematic
    if frame % 70 == 40 and not Cine.active and not kcStarted and not cineName then
      local a = kcPlan.act
      kcPlan.struck = frame
      if a == "die" then Game.hurt(G.p.hp, Game.monName(kcPlan.foe), true, kcPlan.foe)
      elseif a == "wait" then Game.wait()   -- GD_KCACT=wait: let the foe act (a Cinder Imp spits fire)
      elseif a == "descend" then introOn = true; Game.wait()   -- GD_CLIMB: the climb down, then the next floor's intro
      elseif a == "fire" then Game.fire(); if Game.aiming() then Game.aimFire() end
      elseif a == "throw" then Game.throw(); if Game.aiming() then Game.aimFire() end
      elseif a == "hook" then Game.grapple(); if Game.aiming() then Game.aimFire() end   -- GD_KCACT=hook: throw a grappling hook (any hero is given one)
      elseif a == "oil" then if Game.useItem(kcPlan.oil) and Game.aiming() then Game.aimFire() end else Game.act(kcPlan.dx, kcPlan.dy) end
    end
    if Cine.active then
      kcStarted = true
      local t = Cine.time()
      if t and KC_TIMES[kcShot] and t >= KC_TIMES[kcShot] then
        love.graphics.captureScreenshot(string.format("kc%02d.png", kcShot))
        print("KC", kcShot, Cine.current.name, Cine.current.strikeId, string.format("%.2f", t), "scale", Cine.scale)
        kcShot = kcShot + 1
      end
    elseif nocam and kcPlan.struck and frame > kcPlan.struck + (tonumber(os.getenv("GD_NOCAM")) or 30) then
      print("KC done (no cam)"); love.event.quit()
    elseif nocam then
    elseif kcStarted and kcPlan.act == "die" and not kcPlan.over then   -- then the end screen
      kcPlan.over = frame
    elseif kcPlan.over and frame < kcPlan.over + (rec and 45 or 40) then
      if frame == kcPlan.over + 39 then love.graphics.captureScreenshot("kcover.png"); print("KC over", state) end
    elseif kcStarted and rec and not kcPlan.tail then kcPlan.tail = frame   -- a short tail of live play after the cam
    elseif kcPlan.tail and frame < kcPlan.tail + 18 then
    elseif kcStarted or frame > 900 then
      print("KC done", kcStarted); love.event.quit()
    end
    return
  end
  if state == "play" and not menu and frame % 3 == 0 and tstep < (os.getenv("GD_PEEK") and 0 or 400) then
    tstep = tstep + 1
    local r = love.math.random(10)
    G.p.hp = math.max(G.p.hp, 12)
    local foe
    for dy = -1, 1 do for dx = -1, 1 do
      local m = G.monAt[(G.p.y + dy - 1) * G.map.w + G.p.x + dx]
      if m then foe = { dx, dy } end
    end end
    if foe then Game.act(foe[1], foe[2])
    elseif r <= 8 then
      -- walk toward the stairs using the map's distance field when possible
      local best, bx, by = 1e9, 0, 0
      local Gen = require "gen"
      G.exitDist = G.exitDist and G.exitMap == G.map and G.exitDist or (G.map.exit and Gen.bfs(G.map, G.map.exit.x, G.map.exit.y))
      G.exitMap = G.map
      for dy = -1, 1 do for dx = -1, 1 do
        local d = G.exitDist and G.exitDist[Gen.idx(G.map, G.p.x + dx, G.p.y + dy)]
        if d and d + love.math.random() * 3 < best then best, bx, by = d + love.math.random() * 3, dx, dy end
      end end
      if bx == 0 and by == 0 then Game.wait() else Game.act(bx, by) end
    elseif r == 9 then Game.wait() else Game.fire(); if Game.aiming() then Game.aimFire() end end
  elseif menu and state ~= "title" and not os.getenv("GD_MENU") and not os.getenv("GD_SCENE") and frame % 30 == 0 then menu.items[1].act(); if menu and frame % 60 == 0 then closeMenu() end end
  -- GD_THUNDER=1: foes gather round at frame 30, a Thunder Stone is smashed at frame 40,
  -- and thunder01.png.. are saved every 3rd frame to 76 (then quit)
  if os.getenv("GD_THUNDER") and state == "play" then
    local p = G.p
    if frame == 30 then
      local Gen = require "gen"
      for _, d in ipairs { { 1, 0 }, { -1, 0 }, { 1, 1 }, { 0, -2 }, { -2, 1 }, { 2, -2 } } do
        local x, y = p.x + d[1], p.y + d[2]
        if Gen.walk[Gen.get(G.map, x, y)] and not G.monAt[Gen.idx(G.map, x, y)] then
          local mo = Game.spawnMon(D.monById[os.getenv("GD_KCMON") or "skel"], x, y); mo.hp, mo.maxhp, mo.awake, mo.stun = 999, 999, true, 99
        end
      end
      Game.computeFOV()
    end
    if frame == 40 then print("THUNDER", Game.thunder()) end
    if frame >= 37 and frame <= 76 and (frame - 37) % 3 == 0 then love.graphics.captureScreenshot(string.format("thunder%02d.png", (frame - 37) / 3 + 1)) end
    if frame > 78 then love.event.quit() end
    return
  end
  -- GD_LEVELUP=1: earn a level at frame 40 and report when its cards come up (after the cinematic)
  if os.getenv("GD_LEVELUP") and state == "play" then
    if frame == 40 then Game.grantXP(Game.xpNeed(G.p.lv)); print("LEVELUP given", G.p.lv, G.p.picks) end
    if menu and menu.cards and not lvSeen then lvSeen = frame; print("LEVELUP cards", frame, "cine", tostring(Cine.active), "blocking", tostring(Cine.blocking()), #menu.items) end
    if lvSeen and frame == lvSeen + 20 then love.graphics.captureScreenshot("levelup.png") end
    if lvSeen and frame == lvSeen + 40 then if menu then menu.items[1].act() end; print("LEVELUP picked", G.p.picks, #G.p.taken, tostring(menu)) end
    if lvSeen and frame > lvSeen + 60 then love.event.quit() end
    if frame > 900 then print("LEVELUP never came up"); love.event.quit() end
    return
  end
  -- GD_FRAMES=n: n quick frames (every 4th) for an animated look at the waves, then quit
  -- GD_EDGE=poison|hurt|both|gold: hold an edge tint and take one still (edge.png)
  local ge = os.getenv("GD_EDGE")
  if ge and state == "play" then
    local p = G.p
    if ge == "hurt" or ge == "both" then p.hp = math.max(1, math.floor(p.maxhp * 0.15)) else p.hp = p.maxhp end
    if ge == "poison" or ge == "both" then p.poison = 9 end
    if ge == "gold" and frame == 60 then Edge.pulse() end
    if frame == (ge == "gold" and 64 or 120) then
      love.graphics.captureScreenshot("edge-" .. ge .. ".png"); print("EDGE", ge)
    end
    if frame > 130 then love.event.quit() end
    return
  end
  local nf = tonumber(os.getenv("GD_FRAMES") or "")
  if nf then
    if frame > 30 and frame % 4 == 0 then
      shots = shots + 1
      love.graphics.captureScreenshot(string.format("frame%03d.png", shots))
      if shots >= nf then love.event.quit() end
    end
    return
  end
  if frame % 90 == 60 then
    shots = shots + 1
    do local n = 0; for _ in pairs(G.seen) do n = n + 1 end
      print("SHOT", shots, state, G.depth, G.p.x, G.p.y, G.p.rx, G.p.ry, R.cam.x, R.cam.y, "seen", n, "dead", tostring(G.dead), G.map.w, #G.mons, G.message) end
    love.graphics.captureScreenshot("shot" .. shots .. ".png")
    if shots == 3 and state == "play" then openInventory() end
    if shots == 4 then closeMenu() end
    if shots >= (tonumber(os.getenv("GD_SHOTS") or "") or 9) then love.event.quit() end   -- GD_SHOTS=n: stop after n
  end
end

-- What the background sound should do (see S.update): just the odd bird on
-- level 1's forest surface, the sea on level 2 fading as you walk away from the
-- water, and the usual drone everywhere else.
local waterMap, waterList, waterAt, waterNear = nil, nil, nil, 0
-- which music track fits the scene (sfx.lua crossfades between them):
-- the title screen pans across level 1's forest, so it shares the forest theme
local function musicFor()
  if state == "title" or Cine.stage() then return "forest" end   -- the ending sits at the forest's edge
  if state ~= "play" or not G or not G.map then return nil end
  -- the boss's own theme plays from the moment you step into its depth, the level's last
  local L = Game.level()
  if G.depth == #L.depths and L.boss and S.bossTrack(L.boss) then return S.bossTrack(L.boss) end
  local up = D.outdoor[G.map.biome]
  local lv = G.level or 1
  if lv == 1 then return up and "forest" or "dungeon" end
  if lv == 3 then return up and "snowfields" or "icecaverns" end
  if lv == 4 then   -- all underground: the glowing warrens, then the mire and the root tunnels below
    local b = G.map.biome
    return (b == "mirebog" or b == "rootdeep") and "mire" or "warrens"
  end
  if lv == 5 then return up and "ashwastes" or "forge" end
  return up and "desert" or "caves"
end
local function ambience()
  if Cine.stage() then return nil end
  if state ~= "play" or not G or not G.map then return nil end
  local m = G.map
  if (G.level or 1) == 1 then
    if D.outdoor[m.biome] then return { nature = true, day = Game.skyLight() } end
    return nil
  end
  if waterMap ~= m then   -- new map: list its open water once
    waterMap, waterList, waterAt = m, {}, nil
    for y = 1, m.h do for x = 1, m.w do
      local t = m.t[(y - 1) * m.w + x]
      if t == "sea" or t == "surf" then waterList[#waterList + 1] = { x, y } end
    end end
  end
  local px, py = G.p.x, G.p.y
  local key = px * 65536 + py
  if waterAt ~= key then  -- re-measure only when the player moves
    waterAt = key
    local best = math.huge
    for _, w in ipairs(waterList) do
      local d = (w[1] - px) ^ 2 + (w[2] - py) ^ 2
      if d < best then best = d end
    end
    -- full on the beach (2 tiles or less), faint 14+ tiles inland
    local u = math.max(0, math.min(1, (math.sqrt(best) - 2) / 12))
    waterNear = 1 - u * u * (3 - 2 * u)
  end
  return { ocean = waterNear }
end

local updateIdle   -- the idle-animation timer (defined with the input handlers below)
local readyT = 0   -- how long a downloaded update has been waiting on the title screen
function love.update(dt)
  dt = rec and 1 / 30 or math.min(dt, 0.05)
  Up.update(dt)
  -- a downloaded update starts at once from the bare title screen (a moment to read the
  -- note first); in a menu or a run it waits for the next launch
  if Up.ready() and state == "title" and not menu then
    readyT = readyT + dt
    if readyT > 1.5 then Up.restart(); readyT = -1e9 end
  else readyT = math.max(0, readyT) end
  Tilt.update(dt)
  if test then testDrive(dt) end
  T.update(dt, touchCtx())
  P.update(dt, touchCtx())
  R.moveAim = state == "play" and not menu and G and not G.dead and not G.won and not Cine.active and P.aim or nil
  if state == "title" and G and G.backdrop then panBackdrop(dt) end
  local wdt = Cine.update(dt)       -- world time: slowed or frozen by a kill cam
  R.update(wdt, G, dt)
  Cine.late()
  updateIdle(dt)                    -- the hero's idle animations when the controls are left alone
  Cine.tickStage(dt)                -- the ending's last shot stays alive behind the victory screen
  Edge.update(dt, G, state == "play")
  -- a level up owes a talent: the three cards come up once its cinematic lets go of the turn
  if state == "play" and G and (G.p.picks or 0) > 0 and not menu and not Cine.blocking() and not Cine.levelDue()
    and not G.dead and not G.won and not G.aim then
    Game.offerTalent()
  end
  if state == "play" and G and G.cleared and not menu and not Cine.blocking() then Game.clearedMenu() end   -- a level won: go on, or stop
  if state ~= "over" then S.setMusic(musicFor()) end   -- the end screen keeps the run's tune
  S.update(dt, ambience())
  do   -- the beat clock follows the music; nothing is judged under a menu or a blocking cinematic
    local name, src = S.musicNow()
    Rh.update(dt, name, src, state ~= "play" or menu ~= nil or Cine.blocking() or not G or G.dead)
    R.beatZoom = (state == "play" and not menu) and Rh.zoomBump() or 1
  end
  if G then
    if G.msgT > 0 and not menu then G.msgT = G.msgT - dt end
    if G.areaT > 0 and not Cine.blocking() then G.areaT = G.areaT - dt end
    if state == "play" and (G.dead or G.won) then
      if not Cine.blocking() then endT = endT + dt end   -- the death cam plays out first
      if endT > (G.won and 0.6 or deathFilmed and 0.1 or 1.3) then closeMenu(); finishRun(G.won) end
    end
  end
  if state == "over" then endT = endT + dt end
end

-- SCREEN LAYOUT ----------------------------------------------------------
-- Menus, the title and the end screen are laid out in UI space (R.ui, see
-- render.lua). On a desktop window that is the canvas, at least 640x360; on a
-- phone it is much shorter (a folded Fold is about 500x200), because text keeps
-- a readable physical size there. Each screen measures the room it has and
-- flows into it, and one layout function per screen gives the geometry that
-- drawing, taps and the portrait card all share.

-- MENUS
local ROW = 12                        -- row pitch
local LIST_W, LIST_MIN = 250, 194     -- label column origin to the right column's edge: preferred, narrowest
local MAX_ROWS = 15
local DESC_LINES, FOOT_LINES = 3, 2   -- most wrapped lines of description and footer
local SLIDER_CELLS = 10               -- slider bar: pips, 6 units apart, ending 40 units left of the value
local CODEX_PANEL, PANEL_MIN, PANEL_GAP = 156, 64, 22   -- portrait card: largest, smallest, gap before the cursor

-- Geometry of the open menu:
--   x0     label column origin (cursor at x0-14, mark x0+2, glyph x0+16, label x0+30)
--   rx     right edge of the right-hand column (values, slider readouts, the hint)
--   slx    left end of the slider bars
--   y0, ly title row, first row
--   rows, top   rows shown and the first item shown (the list scrolls with the cursor)
--   cx, cw centre and width of the column the description and footer wrap in
--   desc, descY, foot, footY   wrapped lines and where they start
--   card   the portrait card { x, y, size } (codex, bag, heroes), or nil
local function menuLayout()
  local ui, items = R.ui, menu.items
  local l, t, r, b = R.uiArea()
  local cw = r - l
  local lw = math.max(LIST_MIN, math.min(LIST_W, cw - 14))
  -- room below the list: the hero stats, the longest description, the footer
  local chars = math.floor(cw / 8)
  local descN, statsN = 0, 0
  for _, it in ipairs(items) do
    if it.desc then descN = math.max(descN, math.min(DESC_LINES, #R.wrap(it.desc, chars))) end
    if it.stats and SHOW_HERO_STATS then statsN = math.max(statsN, #it.stats) end
  end
  local foot = menu.foot and R.wrap(menu.foot, chars) or {}
  while #foot > FOOT_LINES do table.remove(foot) end
  local head = b - t >= 300 and 30 or 20                  -- title row to the first row
  -- the rows: as many as fit (the slot is reserved whatever the item count, so the
  -- description sits still); the hero stats are drawn inside it under the rows.
  -- When the screen is short the footer goes first, then the description
  -- shortens, and last the hero stats give way to the rows.
  local statRows = statsN > 0 and math.ceil((statsN * 12 + 10) / ROW) or 0
  local want = math.min(#items, 6) + statRows
  local below, slot
  for _ = 1, 3 do
    below = (descN > 0 and descN * 11 + 2 or 0) + (#foot > 0 and #foot * 11 + 8 or 0)
    slot = math.floor((b - t - head - 14 - below) / ROW)
    if slot >= want then break end
    if #foot > 0 then foot = {} elseif descN > 2 then descN = 2 end
  end
  slot = math.max(3, math.min(MAX_ROWS, slot, #items + statRows))   -- a short menu keeps its description close
  local stats = statRows > 0 and slot - statRows >= math.min(#items, 3)
  local rows = math.max(1, math.min(#items, slot - (stats and statRows or 0)))
  local top = math.max(1, math.min(menu.sel - math.floor(rows / 2), #items - rows + 1))
  local blockH = head + slot * ROW + 14 + below
  local y0 = math.floor(t + math.max(0, (b - t - blockH) / 2))
  local ly = y0 + head
  local descY = ly + slot * ROW + 14
  local cardMax = math.min(CODEX_PANEL, descY - 8 - ly)   -- the card never reaches the description
  -- across: the list centred in the column, or with a portrait card to its left
  local listW = 14 + lw                                    -- cursor column + list
  local x0 = math.floor(l + (cw - listW) / 2) + 14
  local card
  if menu.portraits then
    if cw >= cardMax + PANEL_GAP + listW then              -- card and list side by side, centred
      local bx = math.floor(l + (cw - cardMax - PANEL_GAP - listW) / 2)
      card = { x = bx, y = ly, size = math.floor(cardMax) }
      x0 = bx + cardMax + PANEL_GAP + 14
    else                                                   -- the list keeps right; the card takes what is left
      x0 = r - lw
      local right = x0 - 14 - PANEL_GAP
      local size = math.floor(math.min(cardMax, right - l))
      if size >= PANEL_MIN then card = { x = right - size, y = ly, size = size }
      else x0 = math.floor(l + (cw - listW) / 2) + 14 end              -- no room: just the list
    end
  end
  local rx = x0 + lw
  -- the label column starts after the mark and glyph columns, when the menu has them
  local glyphs, marks = false, false
  for _, it in ipairs(items) do glyphs = glyphs or it.glyph ~= nil; marks = marks or it.mark ~= nil end
  local lx = glyphs and 30 or marks and 16 or 2
  local sp = lw >= 240 and 6 or 4                          -- slider pip spacing: tighter in a narrow list
  return { r = r, stats = stats, x0 = x0, rx = rx, lx = lx, sp = sp, slx = rx - 40 - SLIDER_CELLS * sp, y0 = y0, ly = ly, rows = rows, top = top,
    cx = (l + r) / 2, cw = cw, descY = descY, footY = descY + (descN > 0 and descN * 11 + 8 or 0), foot = foot, card = card }
end

-- LEVEL-UP CARDS (Game.offerTalent): the menu's card items side by side, or stacked
-- on a narrow screen; Reroll and Banish, when owned, in a row beneath. cardLayout gives
-- every item's rectangle (the cards and the rows under them), for drawing and for taps.
local CARD_W, CARD_H, CARD_GAP, CARD_MIN = 172, 128, 12, 124
local function cardLayout()
  local l, t, r, b = R.uiArea()
  local cw, ch = r - l, b - t
  local cards, extras = {}, {}
  for i, it in ipairs(menu.items) do if it.card then cards[#cards + 1] = i else extras[#extras + 1] = i end end
  local n = math.max(1, #cards)
  local head = 28
  local below = (#extras > 0 and 18 or 0) + 2 * 11 + 6 + 11
  local rects = {}
  local L = { rects = rects, cx = (l + r) / 2, cw = cw }
  L.wide = (cw - CARD_GAP * (n - 1)) / n >= CARD_MIN
  if L.wide then
    local w = math.floor(math.min(CARD_W, (cw - CARD_GAP * (n - 1)) / n))
    local h = math.floor(math.max(96, math.min(CARD_H, ch - head - below)))
    local x = math.floor(l + (cw - n * w - (n - 1) * CARD_GAP) / 2)
    L.y0 = math.floor(t + math.max(0, (ch - head - h - below) / 2))
    for k, i in ipairs(cards) do rects[i] = { x = x + (k - 1) * (w + CARD_GAP), y = L.y0 + head, w = w, h = h } end
    L.bottom = L.y0 + head + h
  else
    local w = math.floor(math.min(cw, 320))
    local h = math.floor(math.max(40, math.min(64, (ch - head - below - (n - 1) * 5) / n)))
    L.y0 = math.floor(t + math.max(0, (ch - head - n * h - (n - 1) * 5 - below) / 2))
    for k, i in ipairs(cards) do rects[i] = { x = math.floor(l + (cw - w) / 2), y = L.y0 + head + (k - 1) * (h + 5), w = w, h = h } end
    L.bottom = L.y0 + head + n * h + (n - 1) * 5
  end
  local total = 0
  for _, i in ipairs(extras) do
    local it = menu.items[i]
    rects[i] = { w = (#it.label + (it.right and #it.right + 2 or 0)) * 8 + 24, h = 12 }
    total = total + rects[i].w
  end
  local x = math.floor(L.cx - (total + 12 * math.max(0, #extras - 1)) / 2)
  for _, i in ipairs(extras) do rects[i].x, rects[i].y = x, L.bottom + 8; x = x + rects[i].w + 12 end
  L.descY = L.bottom + (#extras > 0 and 26 or 8)
  L.footY = L.descY + 2 * 11 + 6
  return L
end
local function drawCards()
  R.veil(0.82)
  local L = cardLayout()
  local lg = love.graphics
  R.textC(menu.title, L.cx, L.y0, C.yellow)
  R.textC(R.clip(menu.hint or "", L.cw / 8), L.cx, L.y0 + 13, C.grey)
  for i, it in ipairs(menu.items) do
    local b, sel = L.rects[i], i == menu.sel
    if it.card then
      local col = it.col
      lg.setColor(col[1], col[2], col[3], sel and 0.13 or 0.04)
      lg.rectangle("fill", b.x, b.y, b.w, b.h, 3, 3)
      lg.setColor(col[1], col[2], col[3], sel and 1 or 0.4)
      lg.setLineWidth(sel and 2 or 1)
      lg.rectangle("line", b.x + 0.5, b.y + 0.5, b.w - 1, b.h - 1, 3, 3)
      lg.setLineWidth(1)
      lg.setColor(1, 1, 1, 1)
      local pad = 8
      local chars = math.floor((b.w - 2 * pad) / 8)
      local x, y = b.x + pad, b.y + pad
      local bottom = b.y + b.h - pad
      if L.wide then
        R.text(it.tier, x, y, col)
        if it.rank then   -- "rank 2 of 5", or just "2/5" on a narrow card
          local short = it.rank:gsub("rank ", ""):gsub(" of ", "/")
          R.textR(#it.tier + #it.rank + 2 <= chars and it.rank or short, b.x + b.w - pad, y, C.dgrey)
        end
        y = y + 18
        for _, ln in ipairs(R.wrap(it.label, chars)) do R.text(ln, x, y, sel and C.yellow or C.white); y = y + 11 end
        y = y + 7
      else
        R.text(R.clip(it.label, chars - #it.tier - 1), x, y, sel and C.yellow or C.white)
        R.textR(it.tier, b.x + b.w - pad, y, col)
        y = y + 13
      end
      local cost = it.cost and R.wrap("Cost: " .. it.cost, chars) or {}
      local room = math.max(1, math.floor((bottom - y - #cost * 11) / 11))
      local desc = R.wrap(it.desc, chars)
      for k = 1, math.min(room, #desc) do R.text(desc[k], x, y, C.grey); y = y + 11 end
      if L.wide then y = math.max(y + 5, bottom - #cost * 11) end
      for _, ln in ipairs(cost) do if y + 8 <= bottom + 2 then R.text(ln, x, y, C.red); y = y + 11 end end
    else
      if sel then R.text(GL.CURSOR, b.x, b.y, C.yellow) end
      R.text(it.label, b.x + 14, b.y, sel and C.yellow or C.white)
      if it.right then R.text(it.right, b.x + 14 + (#it.label + 2) * 8, b.y, C.dgrey) end
    end
  end
  local it = menu.items[menu.sel]
  if it and not it.card and it.desc then
    local lines = R.wrap(it.desc, L.cw / 8)
    for i = 1, math.min(2, #lines) do R.textC(lines[i], L.cx, L.descY + (i - 1) * 11, C.grey) end
  end
  R.textC(R.clip(P.active and "Stick or D-pad choose   A take" or T.enabled and "Tap a card, then tap it again to take it"
    or "Left / right choose   Enter take", L.cw / 8), L.cx, L.footY, C.dgrey)
end

local function drawMenu()
  R.veil(0.86)
  local L = menuLayout()
  local x0, rx = L.x0, L.rx
  -- the title, from the cursor column; the hint, right-aligned, gives way to it
  local tx = x0 - 14
  local title = R.clip(menu.title, (rx - tx) / 8)
  local hint = R.clip(menu.hint or "", (rx - tx) / 8 - #title - 2)
  R.text(title, tx, L.y0, C.white)
  if #hint >= 4 or hint == (menu.hint or "") then R.textR(hint, rx, L.y0, C.white) end
  local y = L.ly
  for i = L.top, L.top + L.rows - 1 do
    local it = menu.items[i]
    local sel = i == menu.sel
    local col = sel and C.yellow or (it.dim and C.dgrey or C.white)
    if sel then R.text(GL.CURSOR, x0 - 14, y, C.yellow) end
    if it.mark then R.text("e", x0 + 2, y, C.dgrey) end
    if it.glyph then
      if it.portrait and not it.dim then R.icon(it.portrait, x0 + 16, y, it.glyph, it.col, false, G)
      else R.text(it.glyph, x0 + 16, y, it.dim and C.dgrey or it.col) end
    end
    -- the label gets what the right-hand column leaves it
    local labelEnd = it.slider and L.slx - 6 or (it.right and rx - #it.right * 8 - 8 or rx)
    R.text(R.clip(it.label, (labelEnd - x0 - L.lx) / 8), x0 + L.lx, y, col)
    if it.right and not it.slider then R.textR(it.right, rx, y, it.dim and C.dgrey or (it.rightCol or C.white)) end
    if it.slider then
      local sl = it.slider
      local v = sl.get()
      local f = (v - sl.min) / (sl.max - sl.min)
      local lit = math.floor(f * SLIDER_CELLS + 0.5)
      for c = 1, SLIDER_CELLS do
        R.text(GL.PIP, L.slx + (c - 1) * L.sp, y, c <= lit and (sel and C.yellow or C.white) or C.dgrey)
      end
      R.textR(sl.fmt(v), rx, y, sel and C.yellow or C.white)
    end
    y = y + ROW
  end
  if L.top + L.rows - 1 < #menu.items then R.text("...", x0 + L.lx, y, C.dgrey) end
  if L.top > 1 then R.text("...", rx - 24, L.ly - ROW + 2, C.dgrey) end
  local it = menu.items[menu.sel]
  if it and it.stats and SHOW_HERO_STATS and L.stats then
    local sy = y + 10
    for _, st in ipairs(it.stats) do
      -- stats sit under the rows, clear of the cursor, and may run past the list
      local sx = x0 + math.max(2, L.lx - 14)
      R.text(st[1], sx, sy, C.dgrey)
      R.text(R.clip(st[2], (L.r - sx - 64) / 8), sx + 64, sy, st[3] or C.white)
      sy = sy + 12
    end
  end
  if it and it.desc then
    local lines = R.wrap(it.desc, L.cw / 8)
    for i = 1, math.min(DESC_LINES, #lines) do R.textC(lines[i], L.cx, L.descY + (i - 1) * 11, C.grey) end
  end
  for i, f in ipairs(L.foot) do R.textC(f, L.cx, L.footY + (i - 1) * 11, C.dgrey) end
end

-- Codex, bag and heroes: the selected entry as a large papercraft portrait
-- (portrait.lua) on the layout's card. Drawn after R.finish at full screen
-- resolution, so the paper detail survives; undiscovered entries show as a dark
-- silhouette. On a phone the card tilts with it and its paper pieces slide
-- against each other.
local function drawCodexPortrait()
  local it = menu.items[menu.sel]
  if not (it and it.portrait and R.detailed) then return end
  local card = menuLayout().card
  if not card then return end
  local us = R.ui.s
  local img = Portrait.get(it.portrait, math.ceil(card.size * us * love.window.getDPIScale()), it.dim)
  if not img then return end
  local tx, ty = R.tiltNorm()                           -- the card turns with the phone
  Portrait.drawCard(img, card.x * us, card.y * us, card.size * us, tx, ty)
end

-- TITLE: the logo, the tagline, then two columns: the menu, and the embers,
-- the best scores and the build. The logo takes the height that is left.
local LOGO_W = 440   -- widest logo, UI units
local function titleLayout()
  local ui = R.ui
  local wl = 14 + 8 * 12                                        -- cursor + "Level select"
  local wr = 8 * math.max(#VERSION_LINE, 14)
  local l, t, r, b = R.uiArea()
  local roomy = b - t >= 300
  local rowH = roomy and 14 or 12
  local g1, g2 = roomy and 16 or 10, roomy and 34 or 16         -- logo to tagline, tagline to the columns
  local n = math.max(#titleItems, 7)                            -- right column: embers, five scores, build
  local fixed = g1 + 8 + g2 + n * rowH
  local logoW = math.min(LOGO_W, 0.85 * (ui.W - ui.safe.l - ui.safe.r - 2 * ui.m))   -- room for the rails' arrowheads
  logoW = math.max(120, math.min(logoW, Logo.width(b - t - fixed)))
  local y = math.floor(t + math.max(0, (b - t - fixed - Logo.height(logoW)) / 2))
  -- the two columns, centred under the logo
  local gap = math.max(24, math.min(150, r - l - wl - wr))
  local x = math.floor((l + r - wl - gap - wr) / 2)
  local tagY = y + Logo.height(logoW) + g1
  return { cx = (l + r) / 2, logoY = y, logoW = logoW, tagY = tagY, listY = tagY + 8 + g2, rowH = rowH,
    lx = x + 14, rxs = x + wl + gap }
end

local function drawTitle()
  local T_ = titleLayout()
  R.textC("eight stairs down, one light up", R.ui.W / 2, T_.tagY, C.grey)
  for i, name in ipairs(titleItems) do
    local sel = i == titleSel
    local label = name
    if name == "Sound" then label = "Sound " .. (save.sound and "on" or "off") end
    local y = T_.listY + (i - 1) * T_.rowH
    if sel then R.text(GL.CURSOR, T_.lx - 12, y, C.yellow) end
    R.text(label, T_.lx, y, sel and C.yellow or C.white)
  end
  local x, y = T_.rxs, T_.listY
  R.text(GL.FLAME .. " " .. save.embers .. " embers", x, y, C.ember)
  local medal = { C.gold, C.grey, C.brown, C.dgrey, C.dgrey }
  for i = 1, 5 do
    if save.scores[i] then
      R.text(GL.COIN, x, y + i * T_.rowH, medal[i])
      R.text(tostring(save.scores[i]), x + 14, y + i * T_.rowH, C.white)
    end
  end
  R.text(VERSION_LINE, x, y + 6 * T_.rowH, C.dgrey)
  local us = Up.status()   -- "downloading build 201", "build 201 ready"
  if us then R.text(us .. (Up.ready() and ": restarting" or ""), x, y + 7 * T_.rowH, Up.ready() and C.gold or C.dgrey) end
end

-- END SCREEN: centred in the room there is; a smaller headline on short screens.
local function drawOver()
  local e = endInfo
  local l, t, r, b = R.uiArea()
  local roomy = b - t >= 260
  local big, rowH = roomy and 3 or 2, roomy and 14 or 12
  local lines = {
    e.won and e.level.winLine or ("Slain by " .. (e.cause or "the dark") .. " on depth " .. e.depth),
    e.hero.name .. ", " .. e.level.name,
    "", "Foes felled    " .. e.kills, "Coins          " .. G.p.gold, "Score          " .. e.score,
  }
  for _, f in ipairs(e.feats or {}) do lines[#lines + 1] = "Feat: " .. f.name .. "  +" .. f.embers end
  local blockH = 8 * big + 20 + #lines * rowH + 12 + 8 + 24 + 8
  local cx, chars = (l + r) / 2, (r - l) / 8
  local y = math.floor(t + math.max(0, (b - t - blockH) / 2))
  R.textC(e.won and e.level.winTitle or "YOU DIED", cx, y, e.won and C.yellow or C.red, big)
  y = y + 8 * big + 20
  for _, l_ in ipairs(lines) do R.textC(R.clip(l_, chars), cx, y, C.white); y = y + rowH end
  y = y + 12
  R.textC(R.clip(GL.FLAME .. " +" .. e.embers .. " embers for your legacy", chars), cx, y, C.ember)
  if endT > 0.8 then R.textC(P.active and "Press A" or T.enabled and "Tap to continue" or "Press Enter", cx, y + 32, C.dgrey) end
end

-- The beat marker, bottom centre: a ring closes in on a dot and meets it on the
-- beat (the bar's dot a touch bigger); the last action's verdict makes it glow gold
-- (in time: on the beat, the half or a quarter), grey (just off) or red (off altogether).
local BEAT_COL = { gold = { 1, 0.82, 0.3 }, grey = { 0.6, 0.6, 0.64 }, red = { 0.95, 0.24, 0.2 } }
local function drawBeat()
  if not Rh.active() then return end
  local u = R.ui
  R.flushHud()
  local lg = love.graphics
  local cx, cy = u.W / 2, u.H - u.m - u.safe.b - 60   -- above the area name
  local ph = Rh.phase()
  local since = love.timer.getTime() - Rh.beatT
  local pulse = math.max(0, 1 - since / 0.18)
  local bar = Rh.count % 4 == 0
  local dot = (bar and 5 or 4) + 3 * pulse
  local fl = Rh.flash and (love.timer.getTime() - Rh.flash.t) or 9
  local fk = math.max(0, 1 - fl / 0.45)
  local grade = fk > 0 and Rh.flash.grade or nil
  local col = grade and BEAT_COL[grade] or { 0.95, 0.9, 0.8 }
  -- the verdict glows: a soft halo in its colour, widest for gold
  if grade then
    local reach = grade == "gold" and 30 or grade == "red" and 24 or 18
    for i = 4, 1, -1 do
      lg.setColor(col[1], col[2], col[3], 0.11 * fk)
      lg.circle("fill", cx, cy, dot + reach * i / 4)
    end
  end
  lg.setLineWidth(2)
  -- the closing ring: wide just after a beat, tight on the next
  local r = dot + 3 + 22 * (1 - ph)
  lg.setColor(col[1], col[2], col[3], 0.18 + 0.5 * ph)
  lg.circle("line", cx, cy, r)
  -- and a ring bursting out from the dot: two for gold
  if grade then
    lg.setColor(col[1], col[2], col[3], 0.8 * fk)
    lg.circle("line", cx, cy, dot + 4 + 18 * (1 - fk))
    if grade == "gold" then lg.circle("line", cx, cy, dot + 8 + 26 * (1 - fk)) end
  end
  lg.setColor(col[1], col[2], col[3], 0.55 + 0.45 * math.max(pulse, fk))
  lg.circle("fill", cx, cy, dot)
  lg.setLineWidth(1)
  lg.setColor(1, 1, 1, 1)
end

function love.draw()
  R.begin()
  if Cine.stage() then Cine.drawStage(R.grade.bright)   -- the ending: the 3D stage replaces the play view
  else R.drawWorld(G, state == "title" and 0.55 or 1) end
  R.beginUI()
  if state == "title" then
    R.veil(0.2)
    if not menu then drawTitle() end   -- the logo itself is drawn after R.finish, at full resolution
  else
    R.quickBottom = T.enabled and T.pillTop and select(2, R.toUI(0, T.pillTop)) - 3 or nil
    if state == "play" and not menu and not Cine.hudHidden() and not Cine.stage() then R.drawHud(G); drawBeat() end   -- a menu covers the HUD
    if state == "over" then R.veil(math.min(0.8, endT * 0.8)); drawOver() end
  end
  if menu then
    R.flushHud()
    -- GD_CHECK=1: report menu text that overlaps other menu text or leaves the screen (layout tests)
    if os.getenv("GD_CHECK") then R.rects = {} end
    if menu.cards then drawCards() else drawMenu() end
    if R.rects then
      local rs, u = R.rects, R.ui
      for i = 1, #rs do
        local a = rs[i]
        if a.x < -0.5 or a.y < -0.5 or a.x + a.w > u.W + 0.5 or a.y + a.h > u.H + 0.5 then print("OFFSCREEN", a.s) end
        for j = i + 1, #rs do
          local b = rs[j]
          local pips = #a.s == 1 and #b.s == 1   -- slider pips sit closer than a cell on purpose
          if not pips and a.x < b.x + b.w - 1 and b.x < a.x + a.w - 1 and a.y < b.y + b.h - 1 and b.y < a.y + a.h - 1 then
            print("OVERLAP", a.s, "|", b.s)
          end
        end
      end
      R.rects = nil
    end
  end
  R.finish()
  if state == "title" and not menu then local L = titleLayout(); Logo.draw(L.cx, L.logoY, L.logoW) end
  if menu and menu.portraits then drawCodexPortrait() end
  if state ~= "title" and not Cine.stage() then Edge.draw(Cine.active and (Cine.current.edge or 0.35) or 1) end   -- status tint at the screen edges
  Cine.draw()
  if not Cine.hudHidden() and not (Cine.stage() and state == "play") then T.draw() end
end

local moves = {
  up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 },
  -- W A D X orthogonal and Q E Z C diagonal round S (S itself waits); the vi keys
  -- (h j l y u b n) still walk, but K opens the codex
  w = { 0, -1 }, x = { 0, 1 }, a = { -1, 0 }, d = { 1, 0 },
  q = { -1, -1 }, e = { 1, -1 }, z = { -1, 1 }, c = { 1, 1 },
  j = { 0, 1 }, h = { -1, 0 }, l = { 1, 0 }, y = { -1, -1 }, u = { 1, -1 }, b = { -1, 1 }, n = { 1, 1 },
  kp8 = { 0, -1 }, kp2 = { 0, 1 }, kp4 = { -1, 0 }, kp6 = { 1, 0 }, kp7 = { -1, -1 }, kp9 = { 1, -1 }, kp1 = { -1, 1 }, kp3 = { 1, 1 },
}

local function menuStep(d)   -- headers (the Character screen's group names) are passed over
  for _ = 1, #menu.items do
    menu.sel = (menu.sel - 1 + d) % #menu.items + 1
    if not menu.items[menu.sel].header then break end
  end
  S.play("select")
end
local function menuKey(key)
  if menu.cards and (key == "left" or key == "a" or key == "h" or key == "kp4") then menuStep(-1)
  elseif menu.cards and (key == "right" or key == "d" or key == "l" or key == "kp6") then menuStep(1)
  elseif key == "up" or key == "w" or key == "k" or key == "kp8" then menuStep(-1)
  elseif key == "down" or key == "s" or key == "j" or key == "kp2" then menuStep(1)
  elseif key == "return" or key == "kpenter" or key == "space" or key == "e" then menu.items[menu.sel].act(menu.items[menu.sel])
  elseif (key == "left" or key == "a" or key == "h" or key == "kp4") and menu.items[menu.sel].slider then nudgeSlider(menu.items[menu.sel], -1)
  elseif (key == "right" or key == "d" or key == "l" or key == "kp6") and menu.items[menu.sel].slider then nudgeSlider(menu.items[menu.sel], 1)
  elseif (key == "left" or key == "a" or key == "h" or key == "kp4") and menu.items[menu.sel].step then menu.items[menu.sel].step(menu.items[menu.sel], -1)
  elseif (key == "right" or key == "d" or key == "l" or key == "kp6") and menu.items[menu.sel].step then menu.items[menu.sel].step(menu.items[menu.sel], 1)
  elseif key == "x" and menu.inv then
    local it = menu.items[menu.sel].it
    if it then local s = menu.sel; Game.dropItem(it); openInventory(s) end
  elseif key == "escape" or key == "i" or key == "c" or key == "backspace" then
    if menu.locked then return end   -- a level up's cards: one must be taken
    if menu.back then menu.back() else closeMenu() end   -- the level select steps back to the hero select
  end
end

-- IDLE: leave the controls alone for IDLE_WAIT seconds in play and the hero
-- plays one of their three idle animations (anims.lua A.idles), then another
-- every IDLE_GAP seconds of rest after each, until any input or turn.
local IDLE_WAIT, IDLE_GAP = 5, 3.5
local idleT, idleTurn = 0, nil
local function noteInput() idleT = 0; Cine.stopIdle() end
updateIdle = function(dt)
  if test and not os.getenv("GD_IDLETIMER") then return end   -- test runs: no timer (GD_IDLE plays one; GD_IDLETIMER=1 turns it on)
  if state ~= "play" or not G or menu or G.dead or G.won or G.aim then idleT = 0; Cine.stopIdle() return end
  if G.turn ~= idleTurn then idleTurn = G.turn; noteInput() return end   -- a turn passed (a held stick or key too)
  if Cine.active then if not Cine.idle() then idleT = 0 end return end
  idleT = idleT + dt
  if idleT >= IDLE_WAIT then
    Cine.playIdle()
    idleT = IDLE_WAIT - IDLE_GAP
  end
end

local QUICK_KEYS = { ["1"] = 1, ["2"] = 2, ["3"] = 3, ["4"] = 4, ["5"] = 5, ["6"] = 6, ["7"] = 7, ["8"] = 8, ["9"] = 9 }
-- camera zoom in steps from the keyboard (- =) or the right stick click (wrap = cycle round)
local ZOOM_STEPS = { 0.75, 1, 1.25, 1.6, 2, 2.5, 3 }
local function stepZoom(d, wrap)
  local z, pick = save.cameraZoom or 1.25, nil
  for k = d > 0 and 1 or #ZOOM_STEPS, d > 0 and #ZOOM_STEPS or 1, d do   -- the next step past the current zoom
    if (d > 0 and ZOOM_STEPS[k] > z + 0.01) or (d < 0 and ZOOM_STEPS[k] < z - 0.01) then pick = ZOOM_STEPS[k] break end
  end
  if not pick then
    if not wrap then return end
    pick = d > 0 and ZOOM_STEPS[1] or ZOOM_STEPS[#ZOOM_STEPS]
  end
  save.cameraZoom = pick
  applySettings(); saveGame()
  Game.msg("Zoom " .. math.floor(pick * 100 + 0.5) .. "%")
  S.play("select")
end

local function handleKey(key, isrepeat)
  noteInput()
  if key == "f11" and not T.mobile then toggleFullscreen() return end
  if menu then menuKey(key) return end
  if state == "title" then
    if isrepeat then return end
    if key == "up" or key == "w" then titleSel = (titleSel - 2) % #titleItems + 1; S.play("select")
    elseif key == "down" or key == "s" then titleSel = titleSel % #titleItems + 1; S.play("select")
    elseif key == "return" or key == "kpenter" or key == "space" then
      local n = titleItems[titleSel]
      if n == "Start" then openHeroes()
      elseif n == "Legacy" then openLegacy()
      elseif n == "Codex" then openCodex()
      elseif n == "Fullscreen" then toggleFullscreen()
      elseif n == "Settings" then openSettings()
      elseif n == "Quit" then love.event.quit() end
    elseif key == "escape" then love.event.quit() end
  elseif state == "play" then
    -- the ending can be skipped (a fresh press jumps to its last moments)
    if G.won and Cine.active and Cine.blocking() and not isrepeat then Cine.skip() end
    if G.dead or G.won then return end
    -- a cinematic (level intro, kill cam): a fresh press skips it (the intro cuts
    -- straight to its pull-back); once it has let go, the press also plays on
    if Cine.active then
      if Cine.blocking() then if not isrepeat then Cine.skip() end return end
      Cine.skip()
    end
    -- aiming (an oil flask, or a ranged shot with several foes in range): the game holds
    -- still; a direction or Tab / Shift+Tab picks the target, Space, S or F fires (the
    -- controller's A or RB), Esc cancels (the controller's B)
    if Game.aiming() then
      if isrepeat then return end
      local mv = moves[key]
      if mv then Game.aimStep((mv[1] < 0 or (mv[1] == 0 and mv[2] < 0)) and -1 or 1); S.play("select")
      elseif key == "tab" then Game.aimStep(love.keyboard.isDown("lshift", "rshift") and -1 or 1); S.play("select")
      elseif key == "space" or key == "s" or key == "." or key == "kp5" or key == "return" or key == "kpenter" or key == "f" or key == "fire" or key == "quse" or key == "r" then Game.aimFire()
      elseif key == "escape" or key == "backspace" or key == "i" or key == "padfire" then Game.aimCancel() end
      return
    end
    local mv = moves[key]
    if mv then Game.act(mv[1], mv[2])
    elseif key == "s" or key == "." or key == "kp5" or key == "return" then if not isrepeat or key == "s" then Game.wait(isrepeat) end   -- wait / act (A; hold to keep waiting)
    elseif isrepeat then return
    elseif key == "i" or key == "tab" then openInventory()
    elseif key == "space" or key == "quse" or key == "r" then Game.quickUse()   -- the quick bar's pick (your weapon by default): Space, RB or R
    elseif key == "fire" or key == "padfire" then Game.fire()                  -- always the main ranged weapon: the controller's B, touch FIRE
    elseif QUICK_KEYS[key] then   -- 1-9 pick a quick-bar slot; Space then uses it
      local list, sel = Game.quickbar()
      if list[QUICK_KEYS[key]] and QUICK_KEYS[key] ~= sel then Game.quickStep(QUICK_KEYS[key] - sel); S.play("select") end
    elseif key == "qprev" or key == "[" then if Game.quickStep(-1) then S.play("select") end   -- D-pad left/right or [ ]
    elseif key == "qnext" or key == "]" then if Game.quickStep(1) then S.play("select") end
    elseif key == "g" then Game.grapple()
    elseif key == "f" or key == "ctx" then   -- F, touch's HOOK/THROW button, the controller's X
      local k = Game.extraAction(true) or "g"
      if k == "t" then Game.throw() else Game.grapple() end
    elseif key == "m" then R.mmBig = not R.mmBig; S.play("select")   -- minimap zoom: M, the controller's Back
    elseif key == "-" or key == "kp-" then stepZoom(-1)                -- camera zoom
    elseif key == "=" or key == "kp+" then stepZoom(1)
    elseif key == "zoomstep" then stepZoom(1, true)                   -- right stick click: cycles round
    elseif key == "t" then Game.throw()
    elseif key == "k" then openCodex()
    elseif key == "v" then openCharacter()
    elseif key == "escape" then openPause() end
  elseif state == "over" then
    if endT > 0.8 and not isrepeat and (key == "return" or key == "space" or key == "escape" or key == "kpenter") then toTitle() end
  end
end

function love.keypressed(key, _, isrepeat)
  -- some Android controllers also send the system Back key with B/Back
  if key == "escape" and love.timer.getTime() - P.lastBack < 0.25 then return end
  -- a real keyboard on desktop hides the touch overlay again (Android's back
  -- button arrives as "escape" and must not)
  if not T.mobile and T.enabled then T.enabled = false; T.reset() end
  P.active = false
  handleKey(key, isrepeat)
end

-- TOUCH / MOUSE ----------------------------------------------------------
local function tapAt(cx, cy)   -- UI units
  noteInput()
  if menu and menu.cards then
    for i, b in ipairs(cardLayout().rects) do
      if cx >= b.x and cx <= b.x + b.w and cy >= b.y and cy <= b.y + b.h then
        if i == menu.sel then menu.items[i].act(menu.items[i]) else menu.sel = i; S.play("select") end
        break
      end
    end
  elseif menu then
    local L = menuLayout()
    local i = L.top + math.floor((cy - L.ly + 2) / ROW)
    if cx >= L.x0 - 28 and cx <= L.rx + 12 and cy >= L.ly - 2 and i < L.top + L.rows and menu.items[i] then
      local it = menu.items[i]
      local bx0, bx1 = L.slx - 3, L.slx + SLIDER_CELLS * L.sp + 3
      if it.slider and cx >= bx0 - 10 and cx <= bx1 + 10 then
        menu.sel = i
        nudgeSlider(it, 0, math.max(0, math.min(1, (cx - bx0) / (bx1 - bx0))))
      elseif i == menu.sel then it.act(it) else menu.sel = i; S.play("select") end
    end
  elseif state == "title" then
    local L = titleLayout()
    local i = math.floor((cy - L.listY + 2) / L.rowH) + 1
    if cy >= L.listY - 2 and cx >= L.lx - 24 and cx <= L.lx + 120 and titleItems[i] then titleSel = i; handleKey("return", false) end
  elseif state == "play" and G.won and Cine.active then Cine.skip()   -- a tap skips the ending
  elseif state == "play" and R.quickRects and not G.aim then   -- the quick bar: tap a slot to pick it, tap the pick to use it
    for i, b in ipairs(R.quickRects) do
      if cx >= b.x and cx <= b.x + b.w and cy >= b.y and cy <= b.y + b.h then
        local _, sel = Game.quickbar()
        if i == sel then Game.quickUse() else Game.quickStep(i - sel); S.play("select") end
        break
      end
    end
  elseif state == "over" then
    handleKey("return", false)
  end
end

touchCtx = function()
  if menu then return { mode = "menu", inv = menu.inv, sliders = menu.sliders } end
  if state == "play" then
    local k, label = Game.extraAction()
    return { mode = state, extra = k and label or nil, aiming = Game.aiming() }
  end
  return { mode = state }
end
T.press = handleKey
T.tap = tapAt
function love.touchpressed(id, x, y) P.active = false; T.pressed(id, x, y, touchCtx()) end
function love.touchmoved(id, x, y) T.moved(id, x, y) end
function love.touchreleased(id) T.released(id) end
function love.mousepressed(x, y, button, istouch)
  if istouch or button ~= 1 then return end
  tapAt(R.toUI(x, y))
end

-- CONTROLLERS ------------------------------------------------------------
-- A connected or used controller hides the on-screen controls; touching the
-- screen brings them back (and on phones they return when the last controller
-- disconnects).
local function hideTouch()
  if T.enabled then T.enabled = false; T.reset() end
end
P.press = handleKey
P.onActive = hideTouch
function love.gamepadpressed(_, button) P.pressed(button, touchCtx()) end
function love.gamepadreleased(_, button) P.released(button) end
function love.joystickadded(j) if j:isGamepad() then hideTouch() end end
function love.joystickremoved()
  if not P.connected() then
    P.active = false; P.reset()
    if T.mobile then T.enabled = true end
  end
end

function love.quit() Up.settle() end   -- a clean exit: the running update has proved itself
