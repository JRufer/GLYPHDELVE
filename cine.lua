-- Cinematic director: plays the kill cam (and any future sequence built from
-- anims.lua). A sequence only changes what is drawn and heard: the camera rig,
-- the world's time scale, the colour grade, overlays, poses, a stand-in for the
-- slain monster and its gibs. It never writes game state, so it cannot change
-- a run, a save or the self-test.
--
-- Two clocks: the CINE clock is real seconds and drives the camera, grade,
-- overlays, poses and cue timing, so camera moves glide even when the world is
-- frozen; the WORLD clock (dt x Cine.scale) drives particles, gibs, tweens,
-- wind and monsters' movement, so bullet time slows the world but not the lens.
local A = require "anims"
local Gibs = require "gibs"
local Stage = require "stage"   -- the 3D view for sequences with a `stage` (the ending)

local Cine = { active = false, scale = 1, chance = 0.10, oilChance = 0.5, enabled = true }
local R, S, Game
local rng = love.math.newRandomGenerator(os.time())
local pending, run = nil, nil
local deathPending   -- the hero fell this turn: the death cam starts on the next update
local levelPending   -- the hero levelled up: A.levelup plays once nothing else is on film
local lastStyle, lastDeath, lastIdle
local vignette

local GRADE0 = { sat = 1, keepRed = 0, invert = 0, bright = 1, vig = 0, bars = 0, glow = 1 }
local CAM_FIELDS = { "w", "zoom", "h", "la", "lr", "roll", "tilt", "sway" }
-- tilt = how much of the phone-tilt lean still applies; sway = how much of the
-- camera's idle drift remains (both 0..1, blended with w)
local CAM0 = { w = 0, zoom = 1, h = 9, la = 0, lr = 0, roll = 0, tilt = 0.25, sway = 0, focus = "hero" }

function Cine.init(deps)
  R, S, Game = deps.R, deps.S, deps.Game
  Stage.init { R = R }
  -- GD_KILLCAM=executioner|vertigo|impact|any: every kill plays one (testing)
  local f = os.getenv("GD_KILLCAM")
  if f and f ~= "" then Cine.force = (A.styleFn[f] and f) or true end
  if os.getenv("GD_NOCAM") then Cine.force, Cine.enabled = nil, false end   -- the same strike, filmed as plain play
  -- GD_DEATHCAM=fallen|kneel|spin: always this death variation (testing)
  local d = os.getenv("GD_DEATHCAM")
  if d and A.deathFn[d] then Cine.forceDeath = d end
end

-- KEYFRAMES ----------------------------------------------------------------
local function fill(keys, fields, defaults)
  local prev = {}
  for k, v in pairs(defaults) do prev[k] = v end
  for _, key in ipairs(keys) do
    for _, f in ipairs(fields) do
      if key[f] == nil then key[f] = prev[f] else prev[f] = key[f] end
    end
    if key.focus == nil then key.focus = prev.focus else prev.focus = key.focus end
  end
end
local function bracket(keys, t)
  if t <= keys[1].t then return keys[1], keys[1], 0 end
  for i = 2, #keys do
    local b = keys[i]
    if t < b.t then
      local a = keys[i - 1]
      local u = (t - a.t) / math.max(1e-6, b.t - a.t)
      return a, b, (A.ease[b.ease or "linear"] or A.ease.linear)(u)
    end
  end
  return keys[#keys], keys[#keys], 0
end
local function scalarAt(keys, t)   -- { {t, v, ease}, ... }
  if t <= keys[1][1] then return keys[1][2] end
  for i = 2, #keys do
    local b = keys[i]
    if t < b[1] then
      local a = keys[i - 1]
      local u = (t - a[1]) / math.max(1e-6, b[1] - a[1])
      return a[2] + (b[2] - a[2]) * (A.ease[b[3] or "linear"] or A.ease.linear)(u)
    end
  end
  return keys[#keys][2]
end

-- POSES ------------------------------------------------------------------
local function lerpPose(a, b, u)
  local ap, bp = a.p or {}, b.p or {}
  return {
    fwd = (a.fwd or 0) + ((b.fwd or 0) - (a.fwd or 0)) * u,
    side = (a.side or 0) + ((b.side or 0) - (a.side or 0)) * u,
    dz = (a.dz or 0) + ((b.dz or 0) - (a.dz or 0)) * u,
    rot = (a.rot or 0) + ((b.rot or 0) - (a.rot or 0)) * u,
    sq = (a.sq or 1) + ((b.sq or 1) - (a.sq or 1)) * u,
    p = { rot = (ap.rot or 0) + ((bp.rot or 0) - (ap.rot or 0)) * u,
      dx = (ap.dx or 0) + ((bp.dx or 0) - (ap.dx or 0)) * u,
      dy = (ap.dy or 0) + ((bp.dy or 0) - (ap.dy or 0)) * u,
      dz = (ap.dz or 0) + ((bp.dz or 0) - (ap.dz or 0)) * u },
  }
end
local REST = {}
-- the hero's pose at cine time t, as the abstract (fwd/side) values plus how far
-- the figure is turned toward the target (face, 0..1)
local function poseAt(t)
  local seq, clip = run.seq, run.seq.posing
  local hit, ws, sd = seq.launch or 0, seq.ws, clip.sd
  local v, face
  if t < ws then v, face = REST, 0
  elseif t < hit - sd then
    local u = A.ease.outCubic((t - ws) / math.max(0.01, hit - sd - ws))
    v, face = lerpPose(REST, clip.windup, u), u
  elseif t < hit then v, face = lerpPose(clip.windup, clip.strike, A.ease.inQuad((t - hit + sd) / sd)), 1
  elseif t < hit + clip.ft then v, face = lerpPose(clip.strike, clip.follow, A.ease.outQuad((t - hit) / clip.ft)), 1
  else v, face = clip.follow, 1 end
  local tail = seq.post - 0.5   -- settle back to rest as the camera hands back
  if t > tail then
    local u = A.ease.inOutQuad(math.min(1, (t - tail) / 0.5))
    v, face = lerpPose(v, REST, u), face * (1 - u)
  end
  return v, face
end
local function wrapAngle(a) return (a + math.pi) % (2 * math.pi) - math.pi end
-- abstract pose -> drawStack pose in the world
local function worldPose(v, face)
  local clip = run.seq.posing
  local c, s = run.dirx, run.diry
  local mirror = run.dirx < -0.01 and -1 or 1
  local p = v.p or {}
  local pose = {
    dx = (v.fwd or 0) * c - (v.side or 0) * s, dy = (v.fwd or 0) * s + (v.side or 0) * c,
    dz = v.dz or 0, sq = v.sq or 1,
    rot = (v.rot or 0) * mirror + (clip.face and wrapAngle(run.ang + math.pi / 2) * face or 0),
  }
  if clip.part then
    local pv = A.pivot[clip.part] or { 0, 0 }
    pose.parts = { [clip.part] = { rot = (p.rot or 0) * mirror, px = pv[1], py = pv[2], dx = p.dx, dy = p.dy, dz = p.dz } }
  end
  return pose
end

-- BODY TRACK (death cams) -------------------------------------------------
-- seq.body = keys { t, fwd, side, dz, rot, sq, kneel, fall, fa, ease }: the
-- whole hero's pose over time. fwd/side are along the blow (away from the
-- attacker) and to its left; fa = the direction the figure topples, relative
-- to the blow (0 = backward, away from the attacker; pi = forward onto them).
-- alpha fades the whole figure (the climb down: the hero sinks into the dark).
local BODY_FIELDS = { "fwd", "side", "dz", "rot", "sq", "kneel", "fall", "fa", "alpha" }
local BODY0 = { fwd = 0, side = 0, dz = 0, rot = 0, sq = 1, kneel = 0, fall = 0, fa = 0, alpha = 1 }
-- PART TRACKS: seq.parts = { weapon = { { t, rot, dx, dy, dz, ease }, ... }, wand = ..., shield = ..., bow = ... }
-- turns and moves a hand-held part about its pivot (A.pivot) over time, like a
-- body track for one tagged group of layers (the idles: a sword twirl, a whirled hook).
local PART_FIELDS = { "rot", "dx", "dy", "dz" }
local PART0 = { rot = 0, dx = 0, dy = 0, dz = 0 }
local function partPoses(t)
  local out = {}
  for part, keys in pairs(run.seq.parts) do
    local a, b, u = bracket(keys, t)
    local pv = A.pivot[part] or { 0, 0 }
    out[part] = { rot = a.rot + (b.rot - a.rot) * u, dx = a.dx + (b.dx - a.dx) * u, dy = a.dy + (b.dy - a.dy) * u,
      dz = a.dz + (b.dz - a.dz) * u, px = pv[1], py = pv[2] }
  end
  return out
end
local function bodyPose(t)
  local a, b, u = bracket(run.seq.body, t)
  local function f(k) return a[k] + (b[k] - a[k]) * u end
  local c, s = run.dirx, run.diry
  local fwd, side, fa = f("fwd"), f("side"), run.ang + f("fa")
  return { dx = fwd * c - side * s, dy = fwd * s + side * c, dz = f("dz"), rot = f("rot"), sq = f("sq"),
    kneel = f("kneel"), fall = f("fall"), fx = math.cos(fa), fy = math.sin(fa), alpha = f("alpha") }
end

-- STARTING ---------------------------------------------------------------
local function plainBurst(ev) R.burst(ev.x, ev.y, ev.g, ev.col) end

-- tile index -> true for loot a kill dropped (not what lay there before it)
local function hideDrops(G, evs)
  local hide = {}
  for _, e in ipairs(evs) do
    for yy = e.y - 1, e.y + 1 do for xx = e.x - 1, e.x + 1 do
      if xx >= 1 and yy >= 1 and xx <= G.map.w and yy <= G.map.h then
        local i = (yy - 1) * G.map.w + xx
        local it = G.items[i]
        if it and not e.before[it] then hide[i] = true end
      end
    end end
  end
  return hide
end

-- IDLES: little animations the hero plays when the controls are left alone
-- (main.lua's idle timer). An idle is a sequence like any other, flagged
-- `idle`: it never holds input, moves the camera or grades the picture, and
-- the first input (or any other cinematic) ends it, the pose easing to rest.
local IDLE_OUT = 0.16
local finish   -- defined below (ends whatever is on film); dropIdle needs it first
local function dropIdle() if run and run.seq.idle then finish() end end
function Cine.idle() return run ~= nil and run.seq.idle == true end
function Cine.stopIdle() if run and run.seq.idle and not run.out then run.out = 0 end end
-- n (optional): which of the hero's three; otherwise random, never the same twice running
function Cine.playIdle(n)
  local G = Game.state()
  if run or pending or deathPending or levelPending or not G or G.dead or G.won or G.backdrop then return false end
  local list = A.idles[G.p.hero or "warrior"] or A.idles.warrior
  if not n then repeat n = rng:random(#list) until n ~= lastIdle or #list < 2 end
  n = math.max(1, math.min(#list, n))
  lastIdle = n
  return Cine.play(list[n]({ side = rng:random() < 0.5 and -1 or 1 })) or false
end

function Cine.onKill(ev)
  dropIdle()
  -- the foe a grapple is dragging in died to the follow-through: the drag owns
  -- it (its burst waits for the filmed blow); a critical still rolls a kill cam,
  -- which takes over once the foe has been hauled in
  local gr = run and run.grap
  if gr and not gr.kill and ev.id == gr.id and ev.x == gr.x1 and ev.y == gr.y1 then
    gr.kill = ev
    ev.rx, ev.ry = ev.x, ev.y   -- it is filmed where it was dragged to
    gr.cam = Cine.enabled and not (Game.state() or {}).dead
      and (Cine.force or ((ev.sneak or ev.boss) and rng:random() < Cine.chance)) and true or false
    return true
  end
  if not Cine.enabled then return false end
  local G = Game.state()
  if not G or G.backdrop then return false end
  if pending then
    if pending.turn == ev.turn then pending.evs[#pending.evs + 1] = ev; return true end   -- a cleave: all burst together
    return false
  end
  if run then return false end
  -- who gets a roll: an oil-flask kill (Cine.oilChance), or a kill that lands
  -- as a critical (a First Strike / Sneak hit on an unaware foe: double damage,
  -- triple with a dagger) or fells a boss (Cine.chance). Other kills never.
  local oil = ev.kind == "oil"
  local critical = ev.sneak and not oil
  if not Cine.force and not (oil or critical or ev.boss) then return false end
  if Cine.force or rng:random() < (oil and Cine.oilChance or Cine.chance) then
    pending = { G = G, turn = ev.turn, evs = { ev } }
    return true
  end
  return false
end

-- The hero fell: always filmed (100%, whatever the Kill cam setting), from the
-- next update. ev = { x, y, rx, ry, dx, dy (from the attacker; 0,0 when nothing
-- struck: poison, hunger, a trap), cause, dmg, turn }.
function Cine.onDeath(ev)
  dropIdle()
  local G = Game.state()
  if not G or G.backdrop then return false end
  deathPending = { G = G, ev = ev }
  return true
end

-- The Ankh took a killing blow (game.lua hurtPlayer -> Game.fx.ankh): the
-- death starts, then the hero rises (A.notyet). Always filmed, like a death.
function Cine.onAnkh(ev)
  dropIdle()
  local G = Game.state()
  if not G or G.backdrop then return false end
  deathPending = { G = G, ev = ev, ankh = true }
  return true
end

-- A grappling hook drags a foe in (game.lua Game.grapple -> Game.fx.grapple),
-- before logic moves it. ev = { m, id, g, col, boss, x0, y0 (where it is
-- drawn now), x1, y1 (where it lands), hx, hy (the hero), strike (The Hook's
-- follow-through), turn }. Plays A.grapple at once on a stand-in; the real foe
-- stays hidden, and floating numbers wait for the filmed blow.
function Cine.onGrapple(ev)
  local G = Game.state()
  if not G or G.backdrop or G.dead then return false end
  local dx, dy = ev.x0 - ev.hx, ev.y0 - ev.hy
  local dl = math.sqrt(dx * dx + dy * dy)
  if dl < 1e-6 then return false end
  local Rh = require "rhythm"
  local seq = A.grapple { dist = dl, strike = ev.strike, side = rng:random() < 0.5 and -1 or 1, snap = Rh.gridAfter }
  Cine.play(seq, { grap = ev, dirx = dx / dl, diry = dy / dl, ang = math.atan2(dy, dx) })
  run.gibbed = true   -- nothing bursts unless the follow-through kills it
  run.proxies[1] = { id = ev.id, g = ev.g, col = ev.col, x = ev.x0, y = ev.y0, boss = ev.boss }
  local tile = require("gen").get(G.map, ev.x1, ev.y1)
  ev.soil = Gibs.soil(tile, G.map.biome)
  ev.acc, ev.lastx, ev.lasty = 0, ev.x0, ev.y0
  R.hideMons = { [ev.m] = true }
  R.floatDelay = seq.tStrike or seq.tDragE
  return true
end

-- A shrine's blessing taken (Game.fx.shrine): a glowing red ripple washes out
-- over the ground from the shrine, three rings one after another, in a red
-- glow. An effect only: no sequence, no camera, no held input.
local SHRINE_RED, SHRINE_HOT = { 1.0, 0.20, 0.16 }, { 1.0, 0.46, 0.32 }
function Cine.onShrine(x, y)
  for k, sp in ipairs { 5.4, 4.2, 3.1 } do
    Gibs.ripple(R, x, y, { rng = rng, speed = sp, n = 52 - k * 6, scale = 1.7 - k * 0.15, life = 0.9, delay = (k - 1) * 0.17,
      col = k == 2 and SHRINE_HOT or SHRINE_RED, sparkCol = SHRINE_HOT, alpha = 0.7, glow = 1.3 })
  end
  R.lightPart(x, y, R.LIGHT.shrine, 1.3, 0.8)
end

-- A Thunder Stone (Game.fx.thunder): a fast gold-white shock ring out from the hero,
-- two squares wide, and a flash of light. Presentation only, like the shrine's.
local THUNDER_GOLD, THUNDER_WHITE = { 1.0, 0.86, 0.30 }, { 1.0, 0.98, 0.86 }
function Cine.onThunder(x, y)
  for k, sp in ipairs { 7.0, 5.2 } do
    Gibs.ripple(R, x, y, { rng = rng, speed = sp, n = 56 - k * 8, scale = 1.5 - k * 0.15, life = 0.42, delay = (k - 1) * 0.08,
      col = k == 1 and THUNDER_WHITE or THUNDER_GOLD, sparkCol = THUNDER_WHITE, alpha = 0.8, glow = 1.5 })
  end
  R.lightPart(x, y, R.LIGHT.thunder, 0.5, 0.4)
end

-- A level up (Game.fx.levelup with the new level): A.levelup plays as soon as
-- nothing else is on film, so a kill cam for the blow that earned it goes first.
function Cine.onLevelUp()
  levelPending = { G = Game.state() }
  return true
end
-- a level-up cinematic is still waiting its turn (main.lua holds the talent cards until it has played)
function Cine.levelDue() return levelPending ~= nil end

-- A gilded chest opened (Game.fx.chest; logic has already cleared the tile and
-- dropped its loot): film the lid lifting on a stand-in, the loot hidden until
-- the `reveal` cue. Returns true when it claims the moment (no plain burst).
function Cine.onChest(ev)
  dropIdle()
  local G = Game.state()
  if run or pending or deathPending or not G or G.dead or G.won then return false end
  local p = G.p
  local dx, dy = ev.x - p.x, ev.y - p.y
  local dl = math.sqrt(dx * dx + dy * dy)
  if dl < 1e-6 then dx, dy, dl = 1, 0, 1 end
  local hide = {}
  for yy = ev.y - 3, ev.y + 3 do for xx = ev.x - 3, ev.x + 3 do
    if xx >= 1 and yy >= 1 and xx <= G.map.w and yy <= G.map.h then
      local i = (yy - 1) * G.map.w + xx
      local it = G.items[i]
      if it and not ev.before[it] then hide[i] = true end
    end
  end end
  if not Cine.play(A.chest { side = rng:random() < 0.5 and -1 or 1, plain = not ev.gilded },
    { chest = { x = ev.x, y = ev.y }, at = { p.x + dx * 0.6, p.y + dy * 0.6 },
      dirx = dx / dl, diry = dy / dl, ang = math.atan2(dy, dx) }) then return false end
  R.hideItems = hide
  return true
end

-- Every cinematic starts here: fill the keyframes, set up the run state.
-- extra = what this kind of sequence binds (a kill's event and direction...).
local function begin(seq, G, extra)
  fill(seq.cam, CAM_FIELDS, CAM0)
  if seq.body then fill(seq.body, BODY_FIELDS, BODY0) end
  for _, keys in pairs(seq.parts or {}) do fill(keys, PART_FIELDS, PART0) end
  for _, g in ipairs(seq.grade) do for k, v in pairs(GRADE0) do if g[k] == nil then g[k] = v end end end
  table.sort(seq.cues, function(a, b) return a.t < b.t end)
  run = { seq = seq, t = -seq.pre, G = G, cue = 1, proxies = {}, dirx = 1, diry = 0, ang = 0 }
  for k, v in pairs(extra or {}) do run[k] = v end
  R.proxies = run.proxies
  R.cinematic = not seq.idle   -- an idle is plain play: the camera's own idle creep carries on
  if G and G.p then G.p.lunge = nil end
  Cine.active, Cine.current = true, seq
end

local function start(p)
  local G = Game.state()
  if G ~= p.G or G.dead or G.won then   -- the hero fell this turn: no kill cam, just the bursts
    for _, ev in ipairs(p.evs) do plainBurst(ev) end
    return
  end
  local ev = p.evs[1]
  local strikeId = A.strikeFor(ev)
  local style = type(Cine.force) == "string" and Cine.force or nil
  if not style then
    repeat style = A.styles[rng:random(#A.styles)] until style ~= lastStyle
  end
  local side = rng:random() < 0.5 and -1 or 1
  local seq = A.compose(strikeId, style, { side = side, boss = ev.boss })
  local dl = math.sqrt(ev.dx * ev.dx + ev.dy * ev.dy)
  if dl < 1e-6 then ev.dx, ev.dy, dl = 1, 0, 1 end
  begin(seq, G, { evs = p.evs, ev = ev, dirx = ev.dx / dl, diry = ev.dy / dl, ang = math.atan2(ev.dy, ev.dx) })
  for i, e in ipairs(p.evs) do
    run.proxies[i] = { id = e.id, g = e.g, col = e.col, x = e.rx, y = e.ry, boss = e.boss, ev = e }
  end
  -- hide whatever this kill dropped until the gibs fly
  R.hideItems = hideDrops(G, p.evs)
  R.clearShots(seq.strike.fire and require("data").G.FLAME)   -- the cam flies its own shot (and lights its own fire)
  lastStyle = style
end

local function startDeath(d)
  local G = Game.state()
  if G ~= d.G then return end
  local ev = d.ev
  local style = Cine.forceDeath
  if d.ankh then style = "notyet"
  elseif not style then
    repeat style = A.deaths[rng:random(#A.deaths)] until style ~= lastDeath or #A.deaths < 2
  end
  if not d.ankh then lastDeath = style end
  local dx, dy = ev.dx or 0, ev.dy or 0
  local dl = math.sqrt(dx * dx + dy * dy)
  if dl < 1e-6 then   -- nothing struck the blow: fall any way
    local a = rng:random() * 2 * math.pi
    dx, dy, dl = math.cos(a), math.sin(a), 1
  end
  local seq = (d.ankh and A.notyet or A.deathFn[style])({ side = rng:random() < 0.5 and -1 or 1 })
  R.clearShots()
  begin(seq, G, { ev = ev, dirx = dx / dl, diry = dy / dl, ang = math.atan2(dy, dx), dying = true })
end

finish = function()
  if run and run.seq.corpse then R.corpse = R.heroPose end   -- the hero stays where they fell
  -- a stage sequence closes its stage, unless it holds its last shot (the ending
  -- stays up behind the victory screen; Cine.reset closes it on leaving the run)
  if run and run.seq.stage and not run.seq.stage.hold then Stage.close() end
  if run and not run.gibbed then for _, px in ipairs(run.proxies) do if not px.gone then plainBurst(px.ev) end end end
  local gr = run and run.grap
  if gr then   -- the grapple drag: whatever it still owes the game shows now
    if gr.kill and not gr.burst and not gr.handed then plainBurst(gr.kill) end
    R.hideMons, R.floatDelay, R.rope = nil, nil, nil
  end
  run = nil
  Cine.active, Cine.current = false, nil
  R.cinematic = false
  R.rig, R.solid, R.proxies, R.hideItems, R.heroPose, R.cineProj, R.hole, R.cineChest = nil, false, {}, nil, nil, nil, nil, nil
  for k, v in pairs(GRADE0) do if R.grade[k] ~= nil then R.grade[k] = v end end
  Cine.scale = 1
  S.timeScale(1)
end

-- drop any cinematic (leaving a run, a new map): the world goes back to normal
function Cine.reset() pending, deathPending, levelPending = nil, nil, nil; if run then finish() end; R.corpse = nil; Stage.close() end

-- Play a named sequence (A.sequences) or a sequence table now, replacing
-- whatever is playing. The hero is bound from the current run.
function Cine.play(seq, extra)
  if type(seq) == "string" then seq = A.sequences[seq]() end
  local G = Game.state()
  if not G then return end
  pending = nil
  if run then finish() end
  if seq.stage and not Stage.open(seq.stage, G) then return false end   -- no 3D support: no film
  begin(seq, G, extra)
  return true
end

-- the run is won: the ending (anims.lua A.ending) plays on the stage. Returns
-- whether it is playing (the end screen waits for it).
function Cine.onWin()
  if not Cine.enabled then return false end
  return Cine.play("ending") or false
end
-- the stage (stage.lua) is showing: main.lua draws it in place of the world
function Cine.stage() return Stage.active end
-- after the film, a held stage keeps its last shot alive (the fire, the embers)
function Cine.tickStage(dt) if Stage.active and not run then Stage.update((Stage.time() or 0) + dt, dt) end end
function Cine.drawStage(bright) Stage.draw(bright) end

-- CUES ---------------------------------------------------------------------
local function gib(c)
  if run.gibbed then return end
  run.gibbed = true
  for i, px in ipairs(run.proxies) do
    local power = 1 + math.min(1, (px.ev.dmg or 0) / 20) * 0.3
    if i > 1 then power = power * 0.8 end
    Gibs.burst(R, px, { style = c.gib or "burst", dx = run.dirx, dy = run.diry, power = power, rng = rng, prewarm = c.prewarm })
    px.gone = true
  end
end
local function heroAt()   -- where the hero's body is now (the pose included)
  local p, hp = run.G.p, R.heroPose
  return p.rx + (hp and hp.dx or 0), p.ry + (hp and hp.dy or 0)
end
local function fire(c)
  local v = run.proxies[1]
  if not v then local hx, hy = heroAt(); v = { x = hx, y = hy } end
  if c.sfx then S.play(c.sfx) end
  if c.white then
    for _, px in ipairs(run.proxies) do px.whiteUntil = run.t + c.white end
    if run.dying or run.seq.heroWhite then run.heroWhiteUntil = run.t + c.white end
  end
  if c.bleed then   -- the hero's blood, along the blow (b.turn = degrees off it)
    local b, hx, hy = c.bleed, heroAt()
    local a = run.ang + math.rad(b.turn or 0) * (run.seq.side or 1)
    Gibs.bleed(R, hx, hy, { dx = math.cos(a), dy = math.sin(a), power = b.power, spread = b.spread, arc = b.arc, rng = rng })
  end
  if c.hole then   -- the climb down: the hero is cut at the rim of the hole they sink into
    R.hole = { x = run.G.p.x, y = run.G.p.y }
  end
  if c.pool then   -- spreading under the body: at = how far along the fallen figure
    local hp, hx, hy = R.heroPose or {}, heroAt()
    local at = c.pool.at or 0.6
    Gibs.pool(R, hx + (hp.fx or 0) * at, hy + (hp.fy or 0) * at, { size = c.pool.size, rng = rng })
  end
  if c.flash then run.flash = { c.flash, run.t } end
  if c.shake then R.shake(c.shake) end
  if c.gib then
    if run.seq.strikeId == "bolt" then R.lightPart(v.x, v.y, R.LIGHT.boltHit, 1.4, 1.1) end   -- the bolt bursts in blue light
    gib(c)
  end
  if c.reveal then R.hideItems = nil end
  -- light effects (the level up, the gilded chest): at the hero, or at the chest on film
  local ch = run.chest
  if c.ripple then   -- a ring of light rippling out over the ground from the hero
    local hx, hy = heroAt()
    local o = type(c.ripple) == "table" and c.ripple or {}
    Gibs.ripple(R, hx, hy, { rng = rng, speed = o.speed, life = o.life, col = o.col, n = o.n, scale = o.scale })
  end
  if c.light then    -- { name (R.LIGHT), seconds, fade }: a light source glowing there
    local lx, ly = heroAt()
    if ch then lx, ly = ch.x, ch.y end
    R.lightPart(lx, ly, R.LIGHT[c.light[1]], c.light[2], c.light[3])
  end
  if c.aura then   -- flourishes winding up round the hero: seconds, or { seconds, rate, col, alpha }
    local a = type(c.aura) == "table" and c.aura or { c.aura }
    run.aura = { till = run.t + a[1], rate = a.rate or 34, col = a.col, alpha = a.alpha, acc = 0, ph = rng:random() * 6.283 }
  end
  if c.sparkle and ch then Gibs.sparkle(R, ch.x, ch.y, { rng = rng, n = c.sparkle.n, power = c.sparkle.power, col = c.sparkle.col }) end
  if c.glint then   -- a few sparks off the hero's gear: { fwd, side, z, n, power, col } (the idles)
    local g, hx, hy = c.glint, heroAt()
    Gibs.sparkle(R, hx + (g.fwd or 0) * run.dirx - (g.side or 0) * run.diry, hy + (g.fwd or 0) * run.diry + (g.side or 0) * run.dirx,
      { rng = rng, n = g.n or 6, power = g.power or 0.45, col = g.col, z = g.z or 0.9 })
  end
  if c.pulse and Cine.onPulse then Cine.onPulse(c.pulse) end   -- the gold screen edges, held this long (edge.lua)
  local gr = run.grap
  if c.slam and gr then Gibs.slam(R, gr.x1, gr.y1, { soil = gr.soil, rng = rng }) end
  if c.strike and gr and gr.kill and not gr.handed then   -- the follow-through felled it
    plainBurst(gr.kill)
    gr.burst = true
    v.gone = true
    R.hideItems = nil
  end
  if c.lines then Gibs.lines(R, v.x, v.y, rng) end
  if c.fire then Gibs.flames(R, v.x, v.y, rng) end
  if c.stamp then run.stamp = { text = tostring(run.ev.dmg or 0), t0 = run.t, boss = run.ev.boss and run.ev.name } end
  if c.splats then
    run.splats = {}
    for i = 1, rng:random(3, 5) do
      run.splats[i] = { x = rng:random() * 0.8 + 0.1, y = rng:random() * 0.6 + 0.1, r = 0.03 + rng:random() * 0.05, t0 = run.t, drip = rng:random() }
    end
  end
end

-- THE GRAPPLE DRAG (A.grapple): the hook, the stand-in hauled over the ground
-- as it heaves up, the rope. Returns true if it handed over to a kill cam.
local HOOK_COL = { 0.80, 0.85, 0.90 }
local ROPE_COL = { 0.62, 0.42, 0.22 }
local function grappleFrame(t)
  local seq, gr, px = run.seq, run.grap, run.proxies[1]
  local G = run.G
  if not gr.fdCleared then   -- the grapple's own turn has resolved
    gr.fdCleared = true
    R.floatDelay = nil   -- only that turn's numbers wait for the blow
    if gr.kill then R.hideItems = hideDrops(G, { gr.kill }) end   -- its loot (dropped after the kill was reported) waits too
  end
  -- a felled foe that rolled a kill cam: once it is hauled in, the kill cam takes over (its own wind-up and blow)
  if gr.kill and gr.cam and not gr.handed and t >= seq.tDragE then
    gr.handed = true
    local kill = gr.kill
    finish()
    start({ G = G, turn = kill.turn, evs = { kill } })
    return true
  end
  local hx, hy = G.p.rx, G.p.ry
  local hp = R.heroPose
  if hp then hx, hy = hx + (hp.dx or 0), hy + (hp.dy or 0) end
  local hand = { x = hx + run.dirx * 0.25, y = hy + run.diry * 0.25, z = 0.75 }
  local hook   -- where the hook is
  if t < seq.tThrow then   -- flying out, arcing a little
    local u = math.max(0, t / seq.tThrow)
    hook = { x = hand.x + (gr.x0 - hand.x) * u, y = hand.y + (gr.y0 - hand.y) * u, z = 0.75 + 0.6 * u * (1 - u) }
    px.pose = nil
  elseif t < seq.tDragS then   -- bitten: the foe jolts toward the hero
    local u = (t - seq.tThrow) / (seq.tDragS - seq.tThrow)
    px.pose = { dx = -run.dirx * 0.12 * math.sin(u * math.pi), dy = -run.diry * 0.12 * math.sin(u * math.pi), rot = -0.25 * math.sin(u * math.pi) }
  elseif t < seq.tDragE then   -- the haul: fast off the mark, the ground heaving up as it goes
    local u = A.ease.inOutQuad((t - seq.tDragS) / (seq.tDragE - seq.tDragS))
    px.x, px.y = gr.x0 + (gr.x1 - gr.x0) * u, gr.y0 + (gr.y1 - gr.y0) * u
    px.pose = { rot = -0.35 + 0.1 * math.sin(t * 40), dz = 0.06 * math.abs(math.sin(u * math.pi * 3)) }
    local mv = math.sqrt((px.x - gr.lastx) ^ 2 + (px.y - gr.lasty) ^ 2)
    gr.acc = gr.acc + mv
    gr.lastx, gr.lasty = px.x, px.y
    while gr.acc >= 0.3 do
      gr.acc = gr.acc - 0.3
      Gibs.heave(R, px.x, px.y, { dx = -run.dirx, dy = -run.diry, soil = gr.soil, rng = rng, power = gr.boss and 1.3 or 1 })
    end
  else   -- landed beside the hero; recoils from the blow
    px.x, px.y = gr.x1, gr.y1
    local st = seq.tStrike
    if st and t >= st then
      local u = math.min(1, (t - st) / 0.12)
      px.pose = { dx = run.dirx * 0.2 * u, dy = run.diry * 0.2 * u, rot = 0.25 * u }
    else
      px.pose = { rot = -0.12 }
    end
  end
  px.white = px.whiteUntil and t < px.whiteUntil
  if t < seq.tThrow then
    R.cineProj = { g = "J", col = HOOK_COL, s = 0.75, glow = 0.6, x = hook.x, y = hook.y, z = hook.z,
      rot = run.ang + t * 18, vx = run.dirx * 4, vy = run.diry * 4 }
  elseif t < seq.tDragE then   -- bitten into the foe, riding it in
    hook = { x = px.x - run.dirx * 0.3, y = px.y - run.diry * 0.3, z = 0.6 }
    R.cineProj = { g = "J", col = HOOK_COL, s = 0.7, glow = 0.5, x = hook.x, y = hook.y, z = hook.z, rot = run.ang + math.pi / 2, vx = 0, vy = 0 }
  else
    R.cineProj, hook = nil, nil
  end
  R.rope = hook and { x1 = hand.x, y1 = hand.y, z1 = hand.z, x2 = hook.x, y2 = hook.y, z2 = hook.z, col = ROPE_COL,
    sag = t < seq.tThrow and 0.15 or 0.02 } or nil
  return false
end

-- UPDATE -------------------------------------------------------------------
-- returns the world dt for this frame
function Cine.update(dt)
  if deathPending then   -- the hero's death outranks everything: kills that turn just burst
    local d = deathPending
    deathPending = nil
    if pending then for _, ev in ipairs(pending.evs) do plainBurst(ev) end; pending = nil end
    if run then finish() end
    startDeath(d)
  end
  if pending and not run then local p = pending; pending = nil; start(p) end
  if levelPending and not run then   -- the level up waits its turn (a kill cam first), and not for the dead
    local l, G = levelPending, Game.state()
    levelPending = nil
    if G == l.G and G and not G.dead and not G.won then Cine.play("levelup") end
  end
  if not run then Cine.scale = 1; return dt end
  local seq = run.seq
  if run.skip then
    run.skip.t = run.skip.t + dt
    Cine.scale = 1
    S.timeScale(1)
    R.heroPose, R.cineProj, R.rope, R.cineChest = nil, nil, nil, nil
    if run.skip.t >= 0.25 then finish() end
    return dt
  else
    run.t = run.t + dt
    while run.cue <= #seq.cues and seq.cues[run.cue].t <= run.t do fire(seq.cues[run.cue]); run.cue = run.cue + 1 end
    Cine.scale = scalarAt(seq.time, run.t)
    if seq.stage then Stage.update(math.min(run.t, seq.post), dt) end
    if run.t >= seq.post then
      -- extra.onEnd: what the game does once the film has played out (the climb
      -- down: only now the next floor). Never on a reset (leaving the run).
      local done = run.onEnd
      finish()
      if done then done() end
      return dt
    end
  end
  S.timeScale(Cine.scale)
  local t = run.t
  -- the hero's pose (a strike clip, with a fading trail of the swing just
  -- before and after contact) and head turn (a look track)
  local hp
  local clip = seq.posing
  if clip then
    hp = worldPose(poseAt(t))
    local hit = seq.launch or 0
    if clip.part and t > hit - clip.sd and t < hit + 0.14 then
      hp.ghosts, hp.trailPart = {}, clip.part
      for k = 1, 3 do hp.ghosts[k] = worldPose(poseAt(t - 0.03 * k)) end
    end
  end
  if seq.body then
    hp = bodyPose(t)
    hp.white = run.heroWhiteUntil and t < run.heroWhiteUntil
    hp.dying = run.dying   -- a death: the hero's white flash follows the cue, not the hurt flash
  end
  if seq.look then
    hp = hp or {}
    hp.look = scalarAt(seq.look, t)
  end
  if seq.parts then
    hp = hp or {}
    hp.parts = partPoses(t)
  end
  if run.out then   -- an idle interrupted: the pose eases back to rest, then play carries on
    run.out = run.out + dt
    local k = 1 - A.ease.outQuad(math.min(1, run.out / IDLE_OUT))
    if hp then
      for _, f in ipairs { "dx", "dy", "dz", "rot", "kneel", "fall", "look" } do if hp[f] then hp[f] = hp[f] * k end end
      if hp.sq then hp.sq = 1 + (hp.sq - 1) * k end
      for _, pp in pairs(hp.parts or {}) do pp.rot, pp.dx, pp.dy, pp.dz = pp.rot * k, pp.dx * k, pp.dy * k, pp.dz * k end
    end
    run.aura = nil
    if run.out >= IDLE_OUT then finish(); return dt end
  end
  R.heroPose = hp
  -- white flourishes winding up round the floating hero (the `aura` cue)
  local au = run.aura
  if au and t < au.till then
    au.acc = au.acc + dt * au.rate
    local hx, hy = heroAt()
    while au.acc >= 1 do
      au.acc = au.acc - 1
      au.ph = au.ph + 2.4   -- about the golden angle: successive sparks wind round in a helix
      Gibs.flourish(R, hx, hy, { rng = rng, ph = au.ph, z = (hp and hp.dz or 0) * 0.6, col = au.col, alpha = au.alpha })
    end
  end
  -- the gilded chest on film: its lid lifts, then it fades as the loot appears
  if run.chest and seq.lid then
    R.cineChest = { x = run.chest.x, y = run.chest.y, open = scalarAt(seq.lid, t), alpha = scalarAt(seq.fade, t),
      lx = run.dirx * 0.28, ly = run.diry * 0.28, col = seq.chestCol, glow = seq.chestGlow }
  end
  -- the doomed monster flinches as the blow comes, then is knocked back
  local G = run.G
  for _, px in ipairs(run.grap and {} or run.proxies) do
    if t < 0 then
      local u = math.max(0, math.min(1, (t - seq.ws) / -seq.ws))
      px.pose = { dx = -run.dirx * 0.04 * u, dy = -run.diry * 0.04 * u, rot = 0.06 * math.sin(t * 38) * u }
    else
      px.pose = { dx = run.dirx * 0.18, dy = run.diry * 0.18, rot = 0.12 }
    end
    px.white = px.whiteUntil and t < px.whiteUntil
  end
  -- the projectile the camera rides, from the hand to the target
  local pj = seq.strike and seq.strike.proj
  if pj and t >= seq.launch and t < 0 then
    local u = (t - seq.launch) / -seq.launch
    local v1 = run.proxies[1]
    local x0, y0 = G.p.rx, G.p.ry
    R.cineProj = { g = pj.g, col = pj.col, s = pj.s, glow = pj.glow,
      x = x0 + (v1.x - x0) * u, y = y0 + (v1.y - y0) * u, z = 0.8 + (pj.arc or 0) * 4 * u * (1 - u),
      rot = run.ang + (pj.spin or 0) * t, vx = run.dirx * 4, vy = run.diry * 4,
      kind = pj.kind, light = pj.light and R.LIGHT[pj.light] }
    if pj.kind == "bolt" and rng:random() < 0.6 then   -- sparks shed in its wake
      R.addPart { g = rng:random() < 0.5 and "." or "*", col = { 0.6, 0.86, 1 }, x = R.cineProj.x, y = R.cineProj.y, z = R.cineProj.z,
        vx = (rng:random() - 0.5) * 0.8, vy = (rng:random() - 0.5) * 0.8, vz = 0.3, grav = 0, glow = 0.9,
        scale = 0.2 + rng:random() * 0.25, life = 0.35, max = 0.35, fadeT = 0.35, gib = true }
    end
  else
    R.cineProj = nil
  end
  if run.grap then
    local done = grappleFrame(t)
    if done then return dt end
  end
  return dt * Cine.scale
end

-- After R.update (the live follow camera has moved): blend the cinematic rig
-- and grade over it.
function Cine.late()
  if not run then return end
  if run.seq.idle then return end   -- an idle never touches the camera or the grade
  local seq, t = run.seq, run.t
  local a, b, u = bracket(seq.cam, t)
  local function f(k) return a[k] + (b[k] - a[k]) * u end
  local G = run.G
  local function point(name)
    local v = run.proxies[1]
    if name == "at" and run.at then return run.at[1], run.at[2] end   -- Cine.play(seq, { at = { x, y } })
    if name == "hero" or not v then return G.p.rx, G.p.ry
    elseif name == "victim" then return v.x, v.y
    elseif name == "proj" then
      if R.cineProj then return R.cineProj.x, R.cineProj.y end
      return v.x, v.y
    else return (G.p.rx + v.x) / 2, (G.p.ry + v.y) / 2 end
  end
  local ax, ay = point(a.focus)
  local bx, by = point(b.focus)
  local fx, fy = ax + (bx - ax) * u, ay + (by - ay) * u
  local w = f("w")
  local ga, gb, gu = bracket(seq.grade, t)
  local gr = {}
  for k in pairs(GRADE0) do gr[k] = ga[k] + (gb[k] - ga[k]) * gu end
  if run.skip then   -- a skip hands straight back: everything eases to neutral in 0.25 s
    local k = 1 - A.ease.outQuad(math.min(1, run.skip.t / 0.25))
    w = w * k
    for key, v in pairs(GRADE0) do gr[key] = v + (gr[key] - v) * k end
  end
  local la, lr = run.ang + f("la"), f("lr")
  local tilt = f("tilt")
  local lx, ly = math.cos(la) * lr + R.lean.x * tilt, math.sin(la) * lr + R.lean.y * tilt
  -- kill-cam shots are framed for the default 125% zoom (a closer Zoom setting
  -- scales them up); zoomAbs sequences give the real magnification
  local cz = seq.zoomAbs and f("zoom") or f("zoom") * math.max(1, R.zoom / 1.25)
  R.rig = {
    x = R.cam.x + (fx - R.cam.x) * w, y = R.cam.y + (fy - R.cam.y) * w,
    h = 9 + (f("h") - 9) * w,
    zoom = math.exp(math.log(R.zoom) + (math.log(cz) - math.log(R.zoom)) * w),   -- a steady dolly, not a lurch
    lx = R.lean.x + (lx - R.lean.x) * w, ly = R.lean.y + (ly - R.lean.y) * w,
    roll = f("roll") * w, w = w, sway = f("sway"), glow = gr.glow,
  }
  R.solid = w > 0.05
  R.grade.sat, R.grade.keepRed, R.grade.invert, R.grade.bright = gr.sat, gr.keepRed, gr.invert, gr.bright
  run.vig, run.bars = gr.vig, gr.bars
end

-- INPUT --------------------------------------------------------------------
-- blocking: the player's moves are held until the sequence's unlock time
function Cine.blocking() return run ~= nil and not run.skip and run.t < run.seq.unlock end
function Cine.skip()
  if not run or run.skip then return end
  if run.seq.idle then Cine.stopIdle() return end
  local seq = run.seq
  if seq.skipTo then   -- this sequence skips by jumping ahead (the intro: straight to the pull-back)
    if run.t < seq.skipTo then
      run.t = seq.skipTo
      while run.cue <= #seq.cues and seq.cues[run.cue].t <= run.t do fire(seq.cues[run.cue]); run.cue = run.cue + 1 end
    end
    return
  end
  -- what the kill cam owes the game happens now: the gibs and the loot
  if not run.gibbed then gib({ gib = "burst" }) end
  R.hideItems = nil
  run.skip = { t = 0 }
end
function Cine.time() return run and run.t end
-- hud = "hold": the HUD is back once the player can move again
function Cine.hudHidden() return run ~= nil and (run.seq.hud ~= "hold" or Cine.blocking()) end

-- OVERLAYS (window pixels, after R.finish) ----------------------------------
local function makeVignette()
  local n = 256
  local d = love.image.newImageData(n, n)
  d:mapPixel(function(x, y)
    local dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    local r = math.sqrt(dx * dx + dy * dy) / 1.414
    local a = math.max(0, math.min(1, (r - 0.35) / 0.65))
    return 0, 0, 0, a * a * (3 - 2 * a)
  end)
  vignette = love.graphics.newImage(d)
  vignette:setFilter("linear", "linear")
end
function Cine.draw()
  if not run then return end
  local ww, wh = love.graphics.getDimensions()
  local lg = love.graphics
  lg.push("all")
  lg.origin()
  if (run.vig or 0) > 0.01 then
    if not vignette then makeVignette() end
    lg.setColor(1, 1, 1, run.vig)
    lg.draw(vignette, 0, 0, 0, ww / 256, wh / 256)
  end
  local t = run.t
  if run.splats then   -- gibs that reached the lens: red blots that run and fade
    for _, sp in ipairs(run.splats) do
      local age = t - sp.t0
      local a = math.max(0, 0.45 * (1 - age / 1.3))
      if a > 0 then
        local r = sp.r * wh
        lg.setColor(0.55, 0.02, 0.03, a)
        lg.circle("fill", sp.x * ww, sp.y * wh, r)
        lg.circle("fill", sp.x * ww + r * 0.6, sp.y * wh - r * 0.3, r * 0.55)
        lg.ellipse("fill", sp.x * ww, sp.y * wh + r * (1 + age * 1.5 * sp.drip), r * 0.25, r * (0.4 + age * 1.6 * sp.drip))
      end
    end
  end
  if run.stamp then   -- the damage number slams in
    local age = t - run.stamp.t0
    local k = 1 + 0.8 * math.max(0, 1 - age / 0.1)
    local a = math.max(0, math.min(1, 1.6 - age / 1.2))
    local sc = wh / 52 * k
    local o = math.max(2, sc * 0.6)
    for _, d in ipairs { { -o, -o }, { o, -o }, { -o, o }, { o, o }, { 0, o * 1.6 } } do
      R.screenText(run.stamp.text, ww / 2 + d[1], wh * 0.27 + d[2], sc, { 0, 0, 0 }, a)
    end
    R.screenText(run.stamp.text, ww / 2, wh * 0.27, sc, { 1, 0.86, 0.72 }, a)
    R.screenText(run.stamp.text, ww / 2, wh * 0.27 - sc * 0.4, sc, { 0.98, 0.16, 0.1 }, a * 0.85)
    if run.stamp.boss then
      local s2 = wh / 330
      R.screenText(run.stamp.boss:upper() .. " FELLED", ww / 2 + 2, wh * 0.27 + 52 * s2 + 2, s2, { 0, 0, 0 }, a)
      R.screenText(run.stamp.boss:upper() .. " FELLED", ww / 2, wh * 0.27 + 52 * s2, s2, { 0.98, 0.84, 0.4 }, a)
    end
  end
  if run.flash then
    local f, t0 = run.flash[1], run.flash[2]
    local a = f[4] * (1 - (t - t0) / f[5])
    if a > 0 then lg.setColor(f[1], f[2], f[3], a); lg.rectangle("fill", 0, 0, ww, wh) end
  end
  if (run.bars or 0) > 0.001 then   -- letterbox, slimmer on squarer screens
    local bh = wh * run.bars * math.min(1, (ww / wh) / (16 / 9))
    lg.setColor(0, 0, 0, 1)
    lg.rectangle("fill", 0, 0, ww, bh)
    lg.rectangle("fill", 0, wh - bh, ww, bh)
  end
  lg.pop()
end

-- HEADLESS CHECK (selftest.lua) ---------------------------------------------
-- the value each field holds at the end of a key track. One field at a time, on
-- purpose: LÖVE 11.5's LuaJIT miscompiles the nested form (for each key, for each
-- field, v[f] = k[f]) once it is hot, and drops a key's 0, so a kneel ending at 0
-- read as still kneeling and failed the self-test at random
local function lastKeys(keys, fields)
  local v = {}
  for _, f in ipairs(fields) do
    for _, k in ipairs(keys) do if k[f] ~= nil then v[f] = k[f] end end
  end
  return v
end
-- Every strike x style composes and its tracks are well formed.
function Cine.selfCheck()
  local n = 0
  for sid in pairs(A.strike) do
    for _, style in ipairs(A.styles) do
      for _, boss in ipairs { false, true } do
        local seq = A.compose(sid, style, { side = 1, boss = boss })
        assert(seq.pre > 0 and seq.post > seq.unlock, sid .. "/" .. style .. ": timing")
        assert(seq.posing and seq.posing.windup and seq.posing.strike, sid .. ": pose")
        assert(seq.ws < (seq.launch or 0) - seq.posing.sd, sid .. "/" .. style .. ": windup must start before the strike")
        if seq.strike.proj then assert(seq.launch and seq.launch < 0 and seq.launch > -seq.pre, sid .. ": launch") end
        local gibbed = false
        for _, c in ipairs(seq.cues) do
          assert(c.t >= -seq.pre and c.t <= seq.post, sid .. "/" .. style .. ": cue outside the sequence")
          if c.gib then gibbed = true end
        end
        assert(gibbed, style .. ": no gib cue")
        for i = 2, #seq.cam do assert(seq.cam[i].t > seq.cam[i - 1].t, style .. ": camera keys out of order") end
        assert(seq.cam[1].w == 0 and seq.cam[#seq.cam].w == 0, style .. ": must blend in and out of the live camera")
        assert(seq.time[#seq.time][2] == 1, style .. ": time must return to normal")
        n = n + 1
      end
    end
  end
  -- every registered sequence (Cine.play by name)
  for name, make in pairs(A.sequences) do
    local seq = make()
    assert(seq.pre and seq.post and seq.unlock and seq.cam and seq.time and seq.grade and seq.cues, name .. ": missing fields")
    assert(seq.unlock <= seq.post, name .. ": unlock after the end")
    assert(not seq.skipTo or (seq.skipTo >= -seq.pre and seq.skipTo <= seq.post), name .. ": skipTo outside the sequence")
    for i = 2, #seq.cam do assert(seq.cam[i].t > seq.cam[i - 1].t, name .. ": camera keys out of order") end
    assert(seq.cam[#seq.cam].w == 0, name .. ": must end on the live camera (w = 0)")
    assert(seq.time[#seq.time][2] == 1, name .. ": time must return to normal")
    for _, c in ipairs(seq.cues) do assert(c.t >= -seq.pre and c.t <= seq.post, name .. ": cue outside the sequence") end
    n = n + 1
  end
  -- death cams: the hero ends lying down, the run ends on the live camera
  assert(#A.deaths >= 3, "at least three death variations")
  for _, name in ipairs(A.deaths) do
    for _, side in ipairs { -1, 1 } do
      local seq = A.deathFn[name]({ side = side })
      assert(seq.body and seq.corpse, name .. ": a death needs a body track and a corpse")
      local fall = 0
      for _, k in ipairs(seq.body) do fall = k.fall or fall end
      assert(fall >= 1.3, name .. ": must end lying down")
      local bled = false
      for _, c in ipairs(seq.cues) do if c.bleed then bled = true end end
      assert(bled, name .. ": no blood")
      assert(seq.unlock <= seq.post and seq.cam[#seq.cam].w == 0 and seq.time[#seq.time][2] == 1, name .. ": hand back")
      n = n + 1
    end
  end
  for _, side in ipairs { -1, 1 } do   -- the Ankh: the hero ends standing, no corpse
    local seq = A.notyet({ side = side })
    local fall, kneel = 1, 1
    for _, k in ipairs(seq.body) do fall, kneel = k.fall or fall, k.kneel or kneel end
    assert(not seq.corpse and fall == 0 and kneel == 0, "notyet: the hero must end standing")
    assert(seq.unlock <= seq.post and seq.cam[#seq.cam].w == 0 and seq.time[#seq.time][2] == 1, "notyet: hand back")
    n = n + 1
  end
  for _, name in ipairs { "climb", "tombdoor" } do   -- the way down: the hero is gone by the end, on a black screen
    local seq = A.sequences[name]()
    local last = seq.body[#seq.body]
    assert(last.alpha == 0, name .. ": the hero must be gone by the end")
    assert(seq.grade[#seq.grade - 1].bright == 0 and seq.unlock == seq.post, name .. ": black, and no play, until the next floor")
    n = n + 1
  end
  -- the grapple drag: beats in order, the strike after the haul, a clean hand-back
  for _, strike in ipairs { false, true } do
    for _, dist in ipairs { 2, 4, 6 } do
      local seq = A.grapple { dist = dist, strike = strike, side = 1 }
      assert(seq.tThrow < seq.tDragS and seq.tDragS < seq.tDragE and seq.tDragE < seq.post, "grapple: beats out of order")
      assert(not strike or (seq.tStrike and seq.tStrike > seq.tDragE and seq.tStrike < seq.unlock), "grapple: the strike follows the haul")
      assert(seq.unlock <= seq.post and seq.cam[1].w == 0 and seq.cam[#seq.cam].w == 0 and seq.time[#seq.time][2] == 1, "grapple: hand back")
      for i = 2, #seq.cam do assert(seq.cam[i].t > seq.cam[i - 1].t, "grapple: camera keys out of order") end
      for _, c in ipairs(seq.cues) do assert(c.t >= 0 and c.t <= seq.post, "grapple: cue outside the sequence") end
      n = n + 1
    end
  end
  -- the level up: the hero lands again, the camera and clock hand back; the gilded chest likewise,
  -- and its loot is shown before play resumes
  for _, name in ipairs { "levelup", "chest", "plain chest" } do
    local seq = name == "chest" and A.chest { side = 1 } or (name == "plain chest" and A.chest { side = 1, plain = true }) or A.sequences.levelup()
    local dz, peak = 0, 0
    for _, k in ipairs(seq.body) do dz = k.dz or dz; peak = math.max(peak, dz) end
    assert(dz == 0, name .. ": the hero must end on the ground")
    assert(seq.unlock <= seq.post and seq.skipTo and seq.cam[1].w == 0 and seq.cam[#seq.cam].w == 0 and seq.time[#seq.time][2] == 1, name .. ": hand back")
    for i = 2, #seq.cam do assert(seq.cam[i].t > seq.cam[i - 1].t, name .. ": camera keys out of order") end
    local shown, rippled
    for _, c in ipairs(seq.cues) do
      assert(c.t >= 0 and c.t <= seq.post, name .. ": cue outside the sequence")
      if c.light then assert(R.LIGHT[c.light[1]], name .. ": unknown light") end
      if c.reveal and c.t <= seq.skipTo then shown = true end
      if c.ripple then rippled = true end
    end
    if name ~= "levelup" then assert(shown and seq.lid and seq.fade and seq.fade[#seq.fade][2] == 0, "chest: the loot must show and the stand-in go")
    else assert(rippled and peak > 0.5, "levelup: a blast of light and a hero in the air") end
    n = n + 1
  end
  -- the idles: three per hero; none holds input or moves the camera, every track ends at rest
  local D = require "data"
  for _, h in ipairs(D.heroes) do
    local list = A.idles[h.id]
    assert(list and #list == 3, h.id .. ": three idle animations")
    for i, fn in ipairs(list) do
      local seq = fn({ side = 1 })
      local nm = h.id .. " idle " .. i
      assert(seq.idle and seq.unlock == 0 and seq.hud == "hold" and seq.post > 0.8 and seq.post < 4, nm .. ": shape")
      assert(#seq.cam == 1 and seq.cam[1].w == 0 and #seq.time == 1 and seq.time[1][2] == 1 and #seq.grade == 1, nm .. ": plain play")
      assert(seq.body or seq.parts or seq.look, nm .. ": something must move")
      local function rest(v, turn) return math.abs(turn and (v % (2 * math.pi)) or v) < 1e-6 or (turn and math.abs((v % (2 * math.pi)) - 2 * math.pi) < 1e-6) end
      if seq.body then
        for _, k in ipairs(seq.body) do assert(k.t >= 0 and k.t <= seq.post, nm .. ": body key outside") end
        local v = lastKeys(seq.body, { "fwd", "side", "dz", "rot", "kneel", "fall", "sq" })
        for _, f in ipairs { "fwd", "side", "dz", "kneel", "fall" } do assert(rest(v[f] or 0), nm .. ": body " .. f .. " must end at rest") end
        assert(rest(v.rot or 0, true) and (v.sq or 1) == 1, nm .. ": body must end upright")
      end
      for part, keys in pairs(seq.parts or {}) do
        assert(part == "weapon" or part == "wand" or part == "shield" or part == "bow", nm .. ": unknown part " .. part)
        local v = lastKeys(keys, { "rot", "dx", "dy", "dz" })
        assert(rest(v.rot or 0, true) and rest(v.dx or 0) and rest(v.dy or 0) and rest(v.dz or 0), nm .. ": " .. part .. " must end at rest")
      end
      if seq.look then assert(seq.look[#seq.look][2] == 0, nm .. ": the head must end facing front") end
      for _, c in ipairs(seq.cues) do
        assert(c.t >= 0 and c.t <= seq.post and not c.sfx and not c.shake and not c.flash, nm .. ": a quiet cue inside the sequence")
        if c.light then assert(R.LIGHT[c.light[1]], nm .. ": unknown light") end
      end
      n = n + 1
    end
  end
  -- the dungeon intro: the hero drops in, lands and stands before the look round; same hand-back as the intro
  do
    local seq, plain = A.sequences.introdrop(), A.sequences.intro()
    local last, v = seq.body[#seq.body], lastKeys(seq.body, { "dz", "kneel", "sq" })
    assert(seq.body[1].dz > 1 and v.dz == 0 and v.kneel == 0 and v.sq == 1, "introdrop: falls in, ends standing")
    assert(seq.look[2][1] >= last.t - 0.31 and seq.skipTo >= last.t and seq.unlock == seq.skipTo and seq.hud == "hold", "introdrop: looks round once landed")
    assert(seq.post > plain.post and seq.cam[#seq.cam].w == 0 and seq.grade[1].bright == 0, "introdrop: up out of black, back to play")
    n = n + 1
  end
  local intro = A.sequences.intro()
  assert(intro.skipTo and intro.look and intro.hud == "hold", "intro sequence")
  -- the ending: a held stage, shots in order, beats inside the film, a sun that rises out of the dark
  local ending = A.sequences.ending()
  local st = ending.stage
  assert(st and st.hold and Stage.sets[st.set], "ending: a held stage with a known set")
  assert(ending.unlock == ending.post and ending.skipTo < ending.post and st.length == ending.post, "ending: timing")
  for i = 2, #st.shots do assert(st.shots[i].t > st.shots[i - 1].t, "ending: shots out of order") end
  assert(st.shots[1].t == 0 and st.shots[#st.shots].t < st.length, "ending: shots cover the film")
  for _, b in ipairs(st.beats) do assert(b[1] < b[2] and b[2] <= st.length and not b[3], "ending: a beat outside the film (only the winner talks)") end
  assert(st.turn and st.turn > st.beats[#st.beats][2] and st.turn < st.length, "ending: everyone turns to the sunrise after the talk")
  assert(st.sun[1][2] < -0.06 and st.sun[#st.sun][2] > 0.03, "ending: it must open in the dark and the sun must rise")
  for i = 2, #st.sun do assert(st.sun[i][2] >= st.sun[i - 1][2] and st.sun[i][1] > st.sun[i - 1][1], "ending: the sun only climbs") end
  Stage.check()
  n = n + 1
  return n
end

return Cine
