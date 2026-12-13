-- Cinematic data: hero pose clips, strike types per weapon, and the three
-- kill-cam styles. cine.lua plays them. Times are cine-clock seconds (real
-- time) relative to the moment of impact (t = 0); negative = before the blow.
--
-- A kill cam = a STRIKE (how this weapon delivers the blow: a pose clip for a
-- melee hit, or a projectile the camera rides) x a STYLE (the camera language
-- around the impact). Every weapon type has all three styles, so each weapon
-- gets three distinct kill cams; small random choices (orbit side, roll
-- direction, gib seed) keep repeats of the same one from looking identical.
local A = {}

A.ease = {
  linear = function(u) return u end,
  inQuad = function(u) return u * u end,
  outQuad = function(u) return 1 - (1 - u) ^ 2 end,
  inOutQuad = function(u) return u < 0.5 and 2 * u * u or 1 - (-2 * u + 2) ^ 2 / 2 end,
  inCubic = function(u) return u ^ 3 end,
  outCubic = function(u) return 1 - (1 - u) ^ 3 end,
  inOutCubic = function(u) return u < 0.5 and 4 * u ^ 3 or 1 - (-2 * u + 2) ^ 3 / 2 end,
  outExpo = function(u) return u >= 1 and 1 or 1 - 2 ^ (-10 * u) end,
  inOutSine = function(u) return -(math.cos(math.pi * u) - 1) / 2 end,
  outBack = function(u) local c = 1.70158; return 1 + (c + 1) * (u - 1) ^ 3 + c * (u - 1) ^ 2 end,
  smooth = function(u) return u * u * (3 - 2 * u) end,
}

-- POSES ------------------------------------------------------------------
-- Authored facing +x (fwd = toward the target, side = to its left), as four
-- poses: rest -> windup -> strike (contact, reached sd seconds after the windup
-- ends) -> follow (ft seconds later). p = the part (the hand-held item) turning
-- around its pivot (px, py in layer units). face = 1 turns the whole figure so
-- its layer "up" points at the target (the spear). cine.lua maps fwd/side onto
-- the real strike direction and mirrors the swing when striking leftward.
A.pivot = { weapon = { 0.46, 0.22 }, wand = { -0.46, 0.1 }, bow = { -0.5, 0 }, shield = { -0.46, 0.1 } }
A.pose = {
  slash = { part = "weapon", sd = 0.12, ft = 0.3,
    windup = { fwd = -0.12, rot = -0.10, dz = 0.05, p = { rot = -1.7 } },
    strike = { fwd = 0.32, rot = 0.14, p = { rot = 1.35 } },
    follow = { fwd = 0.26, rot = 0.10, p = { rot = 1.5 } } },
  chop = { part = "weapon", sd = 0.1, ft = 0.3,
    windup = { fwd = -0.18, dz = 0.32, sq = 1.06, p = { rot = -2.5, dz = 0.25 } },
    strike = { fwd = 0.38, dz = -0.04, sq = 0.96, p = { rot = 0.95 } },
    follow = { fwd = 0.30, p = { rot = 1.05 } } },
  thrust = { part = "weapon", sd = 0.08, ft = 0.3, face = 1,
    windup = { fwd = -0.30, p = { dy = 0.35 } },
    strike = { fwd = 0.45, p = { dy = -0.55 } },
    follow = { fwd = 0.35, p = { dy = -0.45 } } },
  punch = { sd = 0.08, ft = 0.25,
    windup = { fwd = -0.18, rot = -0.25 },
    strike = { fwd = 0.50, rot = 0.10, sq = 1.08 },
    follow = { fwd = 0.35 } },
  loose = { part = "bow", sd = 0.06, ft = 0.3,
    windup = { fwd = -0.08, p = { rot = -0.25, dx = 0.05 } },
    strike = { fwd = -0.16, p = { rot = 0.10 } },
    follow = { fwd = -0.05 } },
  cast = { part = "wand", sd = 0.08, ft = 0.35,
    windup = { dz = 0.12, p = { rot = -0.7 } },
    strike = { fwd = 0.10, p = { rot = 0.5 } },
    follow = { fwd = 0.04, p = { rot = 0.3 } } },
  hurl = { part = "weapon", sd = 0.08, ft = 0.3,
    windup = { fwd = -0.15, rot = -0.15, p = { rot = -1.8 } },
    strike = { fwd = 0.25, rot = 0.12, p = { rot = 1.2 } },
    follow = { fwd = 0.15, p = { rot = 1.0 } } },
  lob = { sd = 0.1, ft = 0.3,
    windup = { fwd = -0.15, dz = 0.1, rot = -0.2 },
    strike = { fwd = 0.25, rot = 0.15 },
    follow = { fwd = 0.1 } },
}

-- STRIKES ---------------------------------------------------------------
-- What each weapon does on screen. proj = the projectile the camera rides
-- (g = glyph, spin = turns while flying, s = size, glow; kind = "bolt" draws
-- the Mage's orb; light = a render.lua R.LIGHT entry it carries).
local C = require("data").C
A.strike = {
  slash = { pose = "slash" },
  chop = { pose = "chop", heavy = true },
  thrust = { pose = "thrust" },
  punch = { pose = "punch" },
  arrow = { pose = "loose", proj = { g = "-", col = C.cream, s = 1.1, glow = 0.3 } },
  bolt = { pose = "cast", proj = { g = "*", col = C.cyan, s = 1.25, glow = 1.4, spin = 9, kind = "bolt", light = "bolt" } },
  knife = { pose = "hurl", proj = { g = "!", col = C.cream, s = 1.0, glow = 0.4, spin = 22 } },
  flask = { pose = "lob", proj = { g = "o", col = C.ember, s = 0.9, glow = 1.0, spin = 8, arc = 1.6, light = "flask" }, fire = true },
}
-- weapon / attack kind -> strike
function A.strikeFor(ev)
  if ev.kind == "bow" or ev.kind == "reflect" then return "arrow"
  elseif ev.kind == "wand" then return "bolt"
  elseif ev.kind == "throw" then return "knife"
  elseif ev.kind == "oil" then return "flask" end
  local w = ev.weapon
  if w == "axe" or w == "mace" or w == "maul" or w == "flail" or w == "warpick" then return "chop"
  elseif w == "spear" or w == "rapier" then return "thrust"
  elseif w == "sword" or w == "dagger" or w == "scythe" or w == "whip" then return "slash" end
  return "punch"
end

-- STYLES ----------------------------------------------------------------
-- Camera keys: w = blend weight against the live game camera; focus = hero |
-- victim | mid | proj; zoom = focal length (1 = play); h = camera height (9 =
-- play; lower = stronger parallax); la/lr = lean angle (relative to the strike
-- direction; pi = the eye behind the hero) and radius in tiles; roll in
-- radians; ease = easing into this key. Unset fields hold their last value.
-- time = world time-scale keys {t, scale, ease}. grade = colour/overlay keys.
-- cues fire once: pose, gib, sfx, flash, shake, lines, stamp, splats, reveal,
-- unlock, white (the victim flashes white), fire.
local pi = math.pi

local function executioner(o)   -- A: over the shoulder, hitstop, slow orbit while it bursts
  local s = o.side
  local seq = { name = "Executioner", post = 2.45, unlock = 2.1 }
  if o.ranged then
    seq.pre, seq.launch, seq.ws = 1.15, -0.62, -0.95
    seq.cam = {
      { t = -1.15, w = 0, focus = "hero", zoom = 1, h = 9, la = pi, lr = 0, roll = 0 },
      { t = -0.85, w = 1, focus = "hero", zoom = 2.3, h = 5.6, la = pi + 0.3 * s, lr = 2.3, ease = "outCubic" },
      { t = -0.55, focus = "proj", zoom = 2.5, h = 5.2, la = pi + 0.2 * s, lr = 2.0, ease = "inOutSine" },
      { t = -0.06, focus = "proj", zoom = 2.7, h = 5.0, la = pi + 0.4 * s, lr = 2.0, ease = "linear" },
    }
    seq.time = { { -1.15, 1 }, { -0.85, 0.3, "outQuad" }, { -0.005, 0.3 } }
  else
    seq.pre, seq.ws = 0.95, -0.6
    seq.cam = {
      { t = -0.95, w = 0, focus = "mid", zoom = 1, h = 9, la = pi, lr = 0, roll = 0 },
      { t = -0.6, w = 1, focus = "mid", zoom = 2.3, h = 5.6, la = pi + 0.35 * s, lr = 2.4, ease = "outCubic" },
      { t = -0.12, focus = "mid", zoom = 2.5, h = 5.3, la = pi + 0.5 * s, lr = 2.4, ease = "inOutSine" },
    }
    seq.time = { { -0.95, 1 }, { -0.6, 0.35, "outQuad" }, { -0.005, 0.35 } }
  end
  local c = seq.cam
  c[#c + 1] = { t = 0, focus = "victim", zoom = 2.9, h = 4.9, la = 0.5 * pi * s, lr = 2.0, ease = "outCubic" }
  c[#c + 1] = { t = 1.45, zoom = 3.15, h = 4.7, la = 0.5 * pi * s + 1.05 * s, ease = "linear" }   -- a 60 degree orbit
  c[#c + 1] = { t = 1.95, zoom = 2.6, h = 5.4, la = 0.5 * pi * s + 1.25 * s, ease = "inOutSine" }
  c[#c + 1] = { t = 2.45, w = 0, focus = "hero", zoom = 1, h = 9, lr = 0, ease = "inOutCubic" }
  local tm = seq.time
  tm[#tm + 1] = { 0, 0 }; tm[#tm + 1] = { 0.07, 0 }; tm[#tm + 1] = { 0.08, 0.17 }
  tm[#tm + 1] = { 1.45, 0.13 }; tm[#tm + 1] = { 2.0, 1, "inQuad" }
  seq.grade = {
    { t = -seq.pre },
    { t = seq.ws, bars = 0.1, vig = 0.25, ease = "outCubic" },
    { t = 0.07, bars = 0.1, vig = 0.25 },
    { t = 0.1, sat = 0.25, keepRed = 1, vig = 0.6, glow = 1.4, bars = 0.1, ease = "outQuad" },
    { t = 1.8, sat = 0.25, keepRed = 1, vig = 0.6, glow = 1.4, bars = 0.1 },
    { t = 2.45, ease = "inOutQuad" },
  }
  seq.cues = {
    { t = seq.ws + 0.15, sfx = "whoosh" },
    { t = 0, white = 0.07 }, { t = 0, flash = { 1, 1, 1, 0.45, 0.08 } }, { t = 0, shake = 6 }, { t = 0, sfx = "thud" },
    { t = 0.07, gib = "burst" }, { t = 0.07, sfx = "gib" }, { t = 0.07, reveal = true },
    { t = 0.35, sfx = "heartbeat" }, { t = 1.0, sfx = "heartbeat" },
  }
  return seq
end

local function vertigo(o)   -- B: snap in, dolly-zoom with a slow roll, spiral gibs, whip out
  local s = o.side
  local seq = { name = "Crimson Vertigo", post = 2.3, unlock = 2.0 }
  -- dolly zoom: keep the victim's middle (z ~ 0.6) the same size while the camera drops
  local z1, h1, h2 = 2.85, 6, 3.9
  local z2 = z1 * (h1 / (h1 - 0.6)) * ((h2 - 0.6) / h2)
  if o.ranged then
    seq.pre, seq.launch, seq.ws = 0.95, -0.7, -0.88
    seq.cam = {
      { t = -0.95, w = 0, focus = "hero", zoom = 1, h = 9, la = 0, lr = 0, roll = 0 },
      { t = -0.75, w = 1, focus = "victim", zoom = 2.5, h = h1, la = 0.5 * pi * s, lr = 1.2, ease = "outExpo" },  -- waits for it
    }
    seq.time = { { -0.95, 1 }, { -0.75, 0.22, "outQuad" }, { -0.005, 0.22 } }
  else
    seq.pre, seq.ws = 0.7, -0.5
    seq.cam = {
      { t = -0.7, w = 0, focus = "victim", zoom = 1, h = 9, la = 0, lr = 0, roll = 0 },
      { t = -0.52, w = 1, focus = "victim", zoom = z1, h = h1, la = 0.5 * pi * s, lr = 1.2, ease = "outExpo" },
    }
    seq.time = { { -0.7, 1 }, { -0.5, 0.2, "outQuad" }, { -0.005, 0.2 } }
  end
  local c = seq.cam
  c[#c + 1] = { t = 0, focus = "victim", zoom = z1, h = h1, ease = "outQuad" }
  c[#c + 1] = { t = 0.1, zoom = z1, h = h1 }
  c[#c + 1] = { t = 1.6, zoom = z2, h = h2, roll = -0.32 * s, lr = 1.6, la = 0.5 * pi * s + 0.5 * s, ease = "inOutSine" }
  c[#c + 1] = { t = 1.95, focus = "mid", zoom = 1.2, h = 8.5, roll = 0, lr = 0.3, ease = "outBack" }  -- whip out
  c[#c + 1] = { t = 2.3, w = 0, focus = "hero", zoom = 1, h = 9, lr = 0, ease = "inOutCubic" }
  local tm = seq.time
  tm[#tm + 1] = { 0, 0 }; tm[#tm + 1] = { 0.1, 0 }; tm[#tm + 1] = { 0.11, 0.15 }
  tm[#tm + 1] = { 1.6, 0.12 }; tm[#tm + 1] = { 1.95, 1, "inQuad" }
  seq.grade = {
    { t = -seq.pre },
    { t = seq.ws, bars = 0.12, vig = 0.3, ease = "outExpo" },
    { t = 0.08, bars = 0.12, vig = 0.3 },
    { t = 0.14, sat = 0.08, keepRed = 1, vig = 0.75, glow = 1.5, bars = 0.12, ease = "outQuad" },
    { t = 1.6, sat = 0.08, keepRed = 1, vig = 0.75, glow = 1.5, bars = 0.12 },
    { t = 2.3, ease = "inOutQuad" },
  }
  seq.cues = {
    { t = -0.55, sfx = "swell" },
    { t = 0, white = 0.1 }, { t = 0, flash = { 0.9, 0.05, 0.05, 0.35, 0.12 } }, { t = 0, shake = 8 },
    { t = 0, sfx = "thud" }, { t = 0.1, gib = "spiral" }, { t = 0.1, sfx = "gib" }, { t = 0.1, reveal = true },
    { t = 0.45, sfx = "heartbeat" }, { t = 1.05, sfx = "heartbeat" }, { t = 1.62, sfx = "whoosh" },
  }
  return seq
end

local function impact(o)   -- C: crash zoom overhead, inked impact frame, frozen burst, gibs up into the lens
  local s = o.side
  local hold = o.boss and 0.25 or 0   -- bosses get a longer freeze
  local seq = { name = "Impact Frame", post = 2.2 + hold, unlock = 1.9 + hold, hold = hold }
  if o.ranged then
    seq.pre, seq.launch, seq.ws = 0.85, -0.6, -0.75
    seq.cam = {
      { t = -0.85, w = 0, focus = "hero", zoom = 1, h = 9, la = 0, lr = 0, roll = 0 },
      { t = -0.62, w = 1, focus = "proj", zoom = 2.4, h = 14, la = 0, lr = 0, ease = "outExpo" },
      { t = -0.06, focus = "proj", zoom = 2.6, ease = "linear" },
    }
    seq.time = { { -0.85, 1 }, { -0.62, 0.28, "outQuad" }, { -0.005, 0.28 } }
  else
    seq.pre, seq.ws = 0.55, -0.33
    seq.cam = {
      { t = -0.55, w = 0, focus = "mid", zoom = 1, h = 9, la = 0, lr = 0, roll = 0 },
      { t = -0.33, w = 1, focus = "mid", zoom = 2.6, h = 14, la = 0, lr = 0, ease = "outExpo" },
    }
    seq.time = { { -0.55, 1 }, { -0.33, 0.3, "outQuad" }, { -0.005, 0.3 } }
  end
  local c = seq.cam
  c[#c + 1] = { t = 0, focus = "victim", zoom = 2.8, h = 14, la = 0, lr = 0, ease = "outQuad" }
  c[#c + 1] = { t = 0.05, zoom = 2.8 }
  c[#c + 1] = { t = 0.4 + hold, zoom = 2.97, la = 0.5 * pi * s, lr = 0.5, ease = "outQuad" }  -- slow push while frozen
  c[#c + 1] = { t = 1.4 + hold, zoom = 2.9, h = 13, ease = "linear" }
  c[#c + 1] = { t = 2.2 + hold, w = 0, focus = "hero", zoom = 1, h = 9, lr = 0, ease = "inOutCubic" }
  local tm = seq.time
  tm[#tm + 1] = { 0, 0 }; tm[#tm + 1] = { 0.4 + hold, 0 }; tm[#tm + 1] = { 0.42 + hold, 0.22, "outQuad" }
  tm[#tm + 1] = { 1.4 + hold, 0.2 }; tm[#tm + 1] = { 2.0 + hold, 1, "inQuad" }
  seq.grade = {
    { t = -seq.pre }, { t = -0.002 },
    { t = 0, invert = 1, glow = 1.3 }, { t = 0.07, invert = 1, glow = 1.3 },     -- a few inked frames
    { t = 0.072, sat = 0.35, keepRed = 1, vig = 0.5, glow = 1.5 },
    { t = 1.4 + hold, sat = 0.35, keepRed = 1, vig = 0.5, glow = 1.5 },
    { t = 2.2 + hold, ease = "inOutQuad" },
  }
  seq.cues = {
    { t = -0.3, sfx = "whoosh" },
    { t = 0, lines = true }, { t = 0, gib = "upward", prewarm = 0.05 }, { t = 0, reveal = true },
    { t = 0, shake = 10 }, { t = 0, sfx = "thud" }, { t = 0, sfx = "gib" },
    { t = 0.07, flash = { 0.95, 0.1, 0.08, 0.3, 0.1 } }, { t = 0.08, stamp = true }, { t = 0.09, sfx = "ring" },
    { t = 0.5 + hold, splats = true }, { t = 0.6 + hold, sfx = "heartbeat" },
  }
  return seq
end

A.styles = { "executioner", "vertigo", "impact" }
A.styleFn = { executioner = executioner, vertigo = vertigo, impact = impact }

-- LEVEL INTRO ------------------------------------------------------------
-- Each new level opens on a close-up of the hero filling most of the screen:
-- they look left, then right, then the camera pulls back fast to the Zoom
-- setting. Any input during the close-up cuts straight to the pull-back.
-- Times run from 0 (no impact marker). zoomAbs: zoom keys are the real
-- magnification (not scaled by the Zoom setting); the blend back to play runs
-- in log space, so the pull-back reads as a steady dolly.
local INTRO_CLOSE, INTRO_OUT, INTRO_OUT_LEN = 9, 2.05, 0.5
-- Below ground the hero arrives from above: the same close-up, but they drop
-- into frame out of the dark, land in a crouch (a thud, a jolt, a puff of
-- dust), straighten up, and only then look left and right. INTRO_DROP is how
-- much later everything else happens. Played by main.lua on floors reached by
-- the climb down (not the forest, the island, or through the pyramid's door).
local INTRO_DROP, DROP_LAND = 0.9, 0.42
function A.introDrop()
  local seq = A.intro()
  local D = INTRO_DROP
  seq.name = "Dungeon intro"
  seq.post, seq.unlock, seq.skipTo = seq.post + D, seq.unlock + D, seq.skipTo + D
  for i = 2, #seq.cam do seq.cam[i].t = seq.cam[i].t + D end
  for i = 2, #seq.look do seq.look[i][1] = seq.look[i][1] + D end
  seq.grade = { { t = 0, bright = 0 }, { t = 0.25, ease = "outQuad" } }
  seq.body = {
    { t = 0, dz = 2.3, sq = 1.03 },                                         -- falling, feet first
    { t = DROP_LAND, dz = 0, sq = 1.03, ease = "inQuad" },                  -- hits the floor
    { t = DROP_LAND + 0.09, sq = 0.9, kneel = 0.6, ease = "outQuad" },      -- folds into a crouch
    { t = DROP_LAND + 0.38, sq = 0.94, kneel = 0.55 },
    { t = D + 0.3, sq = 1, kneel = 0, ease = "inOutCubic" },                -- straightens up
  }
  seq.cues = {
    { t = DROP_LAND, sfx = "thud", shake = 0.3 },
    { t = DROP_LAND, ripple = { speed = 2.4, n = 26, life = 0.55, scale = 0.9, alpha = 0.3, col = { 0.74, 0.70, 0.62 } } },   -- dust off the floor
    { t = DROP_LAND + 0.05, ripple = { speed = 1.4, n = 18, life = 0.6, scale = 0.7, alpha = 0.22, col = { 0.74, 0.70, 0.62 } } },
  }
  return seq
end
function A.intro()
  return {
    name = "Level intro", pre = 0, post = INTRO_OUT + INTRO_OUT_LEN,
    unlock = INTRO_OUT, skipTo = INTRO_OUT, hud = "hold", zoomAbs = true,
    cam = {
      { t = 0, w = 1, focus = "hero", zoom = INTRO_CLOSE, h = 9, la = 0, lr = 0, roll = 0, tilt = 1, sway = 1 },
      { t = INTRO_OUT, w = 1 },
      { t = INTRO_OUT + INTRO_OUT_LEN, w = 0, ease = "inOutCubic" },
    },
    time = { { 0, 1 } },
    -- up out of black: after a climb down the screen is black, so the two read as one cut
    grade = { { t = 0, bright = 0 }, { t = 0.4, ease = "outQuad" } },
    cues = {},
    -- head turn (radians; + turns the face toward screen left)
    look = { { 0, 0 }, { 0.45, 0 }, { 0.8, 1.0, "smooth" }, { 1.1, 1.0 }, { 1.55, -1.0, "smooth" }, { 1.85, -1.0 }, { 2.15, 0, "smooth" } },
  }
end

-- THE WAY DOWN -------------------------------------------------------------
-- Taking the stairs (game.lua Game.wait -> Game.fx.descend, main.lua): the
-- camera closes in as tight as the level intro while the hero climbs down the
-- ladder into the hole a rung at a time, sinks out of sight and the screen
-- goes black. Only then (Cine.play's onEnd) does the game build the next
-- floor, whose intro fades up out of the same black. On the island the way
-- down is the pyramid's door: the hero walks in instead (A.tombdoor).
local CLIMB_END = 2.45
local CLIMB_ZOOM, CLIMB_H, CLIMB_LA, CLIMB_LR = 6, 5, 2.4, 2.2
-- every key carries the figure's alpha, so the fade runs smoothly across the step keys
local function fadeOut(body, t0, t1)
  table.sort(body, function(a, b) return a.t < b.t end)
  for _, k in ipairs(body) do
    local u = math.max(0, math.min(1, (k.t - t0) / (t1 - t0)))
    k.alpha = 1 - u * u
  end
  return body
end
local function rungs(t0, n, each, drop)   -- one hand over the other, a rung at a time
  local k = {}
  for i = 1, n do
    local t, s = t0 + (i - 1) * each, (i % 2 == 0) and 1 or -1
    k[#k + 1] = { t = t + each * 0.55, dz = -drop * i, side = 0.05 * s, rot = 0.07 * s, sq = 0.97, ease = "outQuad" }
    k[#k + 1] = { t = t + each, dz = -drop * i - 0.03, side = 0.02 * s, rot = 0.03 * s, sq = 1, ease = "inOutSine" }
  end
  return k
end
function A.climb()
  local body = {
    { t = 0, alpha = 1 },
    { t = 0.5, kneel = 0.2, sq = 0.94, ease = "outQuad" },     -- crouches to grip the top of the ladder
    { t = 0.72, kneel = 0, sq = 1, dz = -0.12, ease = "inOutSine" },
  }
  -- short rungs first, so head and shoulders stay above the rim while they climb
  for _, k in ipairs(rungs(0.72, 6, 0.21, 0.11)) do body[#body + 1] = k end
  body[#body + 1] = { t = CLIMB_END - 0.3, dz = -1.75, side = 0, rot = 0, ease = "inQuad" }   -- then gone into the dark
  body[#body + 1] = { t = CLIMB_END, dz = -1.75 }
  fadeOut(body, 1.55, CLIMB_END - 0.3)   -- the hero fades as they sink below the rim
  local cues = {}
  for i = 1, 6 do cues[#cues + 1] = { t = 0.72 + (i - 1) * 0.21 + 0.12, sfx = "step" } end
  cues[#cues + 1] = { t = 0, hole = true }   -- the hero is cut at the rim as they sink (render.lua R.hole)
  return {
    name = "Climb down", pre = 0, post = CLIMB_END, unlock = CLIMB_END, skipTo = 1.95, hud = "hold", zoomAbs = true,
    body = body,
    -- as close as the intro, but leaning off to the side (the papercraft view)
    -- so the figure is seen going down past the rim of the hole
    cam = {
      { t = 0, w = 0, focus = "hero", zoom = CLIMB_ZOOM, h = CLIMB_H, la = CLIMB_LA, lr = CLIMB_LR, roll = 0, tilt = 1, sway = 1 },
      { t = 0.6, w = 1, ease = "outCubic" },
      { t = 2.0, w = 1, zoom = CLIMB_ZOOM * 1.1, la = CLIMB_LA + 0.25, ease = "inOutSine" },   -- drifts round after them
      { t = CLIMB_END, w = 0, ease = "inOutCubic" },                                            -- hands back under the black
    },
    time = { { 0, 1 } },
    grade = {
      { t = 0 },
      { t = 1.2, vig = 0.35, ease = "inOutSine" },
      { t = 2.15, vig = 0.6, bright = 0, ease = "inQuad" },
      { t = CLIMB_END, bright = 0 },
    },
    cues = cues,
  }
end
-- The island: the pyramid's door. The hero walks into the dark doorway.
function A.tombdoor()
  local body = { { t = 0, alpha = 1 } }
  for i = 1, 4 do   -- four steps forward, a little bob each
    local t = 0.45 + (i - 1) * 0.3
    -- short steps: they stay inside the doorway (a longer stride walks them up the pyramid's face)
    body[#body + 1] = { t = t + 0.15, fwd = 0.065 * i - 0.03, dz = 0.04, sq = 0.99 - 0.015 * i, ease = "outQuad" }
    body[#body + 1] = { t = t + 0.3, fwd = 0.065 * i, dz = 0, sq = 0.985 - 0.015 * i, ease = "inQuad" }
  end
  body[#body + 1] = { t = 1.95 }
  body[#body + 1] = { t = CLIMB_END }
  fadeOut(body, 1.0, 1.95)   -- swallowed by the dark of the doorway
  local cues = {}
  for i = 1, 4 do cues[#cues + 1] = { t = 0.45 + (i - 1) * 0.3 + 0.28, sfx = "step" } end
  return {
    name = "Into the tomb", pre = 0, post = CLIMB_END, unlock = CLIMB_END, skipTo = 1.95, hud = "hold", zoomAbs = true,
    body = body,
    cam = {
      { t = 0, w = 0, focus = "hero", zoom = INTRO_CLOSE, h = 8, la = 0, lr = 0, roll = 0, tilt = 1, sway = 1 },
      { t = 0.6, w = 1, ease = "outCubic" },
      { t = 2.0, w = 1, zoom = INTRO_CLOSE * 1.12, ease = "inOutSine" },
      { t = CLIMB_END, w = 0, ease = "inOutCubic" },
    },
    time = { { 0, 1 } },
    grade = {
      { t = 0 },
      { t = 1.0, vig = 0.35, ease = "inOutSine" },
      { t = 2.15, vig = 0.6, bright = 0, ease = "inQuad" },
      { t = CLIMB_END, bright = 0 },
    },
    cues = cues,
  }
end

-- HERO DEATHS ------------------------------------------------------------
-- Every death is filmed (cine.lua Cine.onDeath, 100% of the time, whatever
-- the Kill cam setting). Bloody, never gory: the hero stays whole; the blood
-- is droplets along the blow, a thin mist, splats and a pool spreading under
-- the body (gibs.lua Gibs.bleed / Gibs.pool). t = 0 is the fatal blow.
-- body keys (see cine.lua bodyPose): fwd/side along the blow, kneel 0..1,
-- fall = topple angle (1.52 ~ lying flat), fa = topple direction relative to
-- the blow (0 = backward, away from the attacker; pi = forward onto them).
-- corpse = true: the last pose stays on the map under the end screen.
-- unlock = when the end screen may start (it fades in over the hand-back).
local FLAT = 1.52

local function fallen(o)   -- 1: rocked back by the blow, sways, topples backward; the lens rises overhead
  local s = o.side
  return {
    name = "Death: Fallen", pre = 0, post = 4.2, unlock = 3.0, side = s, corpse = true,
    body = {
      { t = 0, fa = 0 },
      { t = 0.12, fwd = 0.14, rot = 0.12 * s, ease = "outQuad" },
      { t = 0.9, fwd = 0.22, rot = 0.2 * s, kneel = 0.25, fall = 0.3, ease = "inOutSine" },
      { t = 1.55, fwd = 0.3, rot = 0.28 * s, kneel = 0.35, fall = FLAT, ease = "inQuad" },
      { t = 1.68, fall = FLAT - 0.07, ease = "outQuad" },
      { t = 1.82, fall = FLAT, ease = "inQuad" },
    },
    cam = {
      { t = 0, w = 0, focus = "hero", zoom = 1, h = 9, la = 0, lr = 0, roll = 0 },
      { t = 0.35, w = 1, zoom = 2.7, h = 5.0, la = 0.5 * pi * s, lr = 2.2, ease = "outCubic" },
      { t = 1.55, zoom = 3.0, h = 4.8, la = 0.5 * pi * s + 0.5 * s, ease = "linear" },
      { t = 3.0, zoom = 2.3, h = 10, la = 0.5 * pi * s + 0.9 * s, lr = 0.3, ease = "inOutSine" },
      { t = 4.2, w = 0, zoom = 1, h = 9, lr = 0, ease = "inOutCubic" },
    },
    time = { { 0, 0 }, { 0.08, 0 }, { 0.1, 0.22 }, { 1.4, 0.22 }, { 1.6, 0.6, "inQuad" }, { 2.4, 1, "inQuad" } },
    grade = {
      { t = 0 },
      { t = 0.12, sat = 0.2, keepRed = 1, vig = 0.55, bars = 0.1, glow = 1.3, ease = "outQuad" },
      { t = 3.0, sat = 0.05, keepRed = 1, vig = 0.85, bars = 0.1, bright = 0.6, glow = 1.2 },
      { t = 4.2, ease = "inOutQuad" },
    },
    cues = {
      { t = 0, white = 0.08 }, { t = 0, flash = { 0.85, 0.04, 0.04, 0.45, 0.25 } }, { t = 0, shake = 7 }, { t = 0, sfx = "thud" },
      { t = 0.08, bleed = { power = 1, spread = 0.6, arc = 1 } },
      { t = 0.5, sfx = "heartbeat" }, { t = 1.2, sfx = "heartbeat" },
      { t = 1.56, sfx = "thud" }, { t = 1.56, shake = 3 }, { t = 1.58, bleed = { power = 0.35, spread = 2.6, arc = 0.4 } },
      { t = 1.7, pool = { at = 0.75, size = 1 } },
      { t = 2.6, sfx = "heartbeat" },
    },
  }
end

local function kneel(o)   -- 2: drops to the knees facing the killer, head bows, slumps face down; drained to grey and red
  local s = o.side
  return {
    name = "Death: Last Kneel", pre = 0, post = 4.0, unlock = 3.0, side = s, corpse = true,
    body = {
      { t = 0, fa = pi },
      { t = 0.1, fwd = 0.1, rot = -0.08 * s, ease = "outQuad" },
      { t = 0.75, fwd = 0.05, kneel = 1, fall = 0.16, ease = "inOutCubic" },
      { t = 1.6, kneel = 1, fall = 0.32, rot = 0.04 * s, ease = "inOutSine" },
      { t = 2.25, fwd = -0.05, kneel = 1, fall = FLAT, ease = "inQuad" },
    },
    cam = {
      { t = 0, w = 0, focus = "hero", zoom = 1, h = 9, la = 0, lr = 0, roll = 0 },
      { t = 0.4, w = 1, zoom = 3.1, h = 5.0, la = pi + 0.55 * s, lr = 1.9, ease = "outCubic" },
      { t = 1.6, zoom = 3.4, h = 4.8, la = pi + 0.4 * s, ease = "inOutSine" },
      { t = 2.3, zoom = 2.7, h = 7.5, la = pi + 0.2 * s, lr = 0.6, ease = "inOutSine" },
      { t = 3.1, zoom = 2.5, h = 8.5, lr = 0.3, ease = "linear" },
      { t = 4.0, w = 0, zoom = 1, h = 9, lr = 0, ease = "inOutCubic" },
    },
    time = { { 0, 0 }, { 0.06, 0 }, { 0.08, 0.3 }, { 1.5, 0.3 }, { 2.2, 0.7, "inQuad" }, { 2.8, 1, "inQuad" } },
    grade = {
      { t = 0 },
      { t = 0.1, sat = 0, keepRed = 1, vig = 0.6, bars = 0.12, glow = 1.2, ease = "outQuad" },
      { t = 2.25, sat = 0, keepRed = 1, vig = 0.7, bars = 0.12, glow = 1.2 },
      { t = 3.1, sat = 0, keepRed = 1, vig = 0.85, bars = 0.12, bright = 0.55 },
      { t = 4.0, ease = "inOutQuad" },
    },
    cues = {
      { t = 0, white = 0.06 }, { t = 0, flash = { 0.8, 0.03, 0.03, 0.3, 0.2 } }, { t = 0, shake = 5 }, { t = 0, sfx = "thud" },
      { t = 0.06, bleed = { power = 0.65, spread = 0.5, arc = 0.8 } },
      { t = 0.4, sfx = "heartbeat" }, { t = 0.75, sfx = "thud" },
      { t = 0.85, pool = { at = 0.05, size = 0.55 } },
      { t = 1.35, sfx = "heartbeat" },
      { t = 2.26, sfx = "thud" }, { t = 2.26, shake = 2 }, { t = 2.3, bleed = { power = 0.3, spread = 2.8, arc = 0.3 } },
      { t = 2.35, pool = { at = 0.8, size = 1 } },
      { t = 2.6, sfx = "heartbeat" },
    },
  }
end

local function spin(o)   -- 3: inked impact frame from overhead, the blow spins them round and down; the lens drifts up and away
  local s = o.side
  return {
    name = "Death: Spin Out", pre = 0, post = 4.0, unlock = 2.9, side = s, corpse = true,
    body = {
      { t = 0, fa = 0.35 * pi * s },
      { t = 0.3 },
      { t = 1.15, fwd = 0.55, side = 0.15 * s, rot = 2.7 * s, kneel = 0.2, fall = FLAT, ease = "outCubic" },
      { t = 1.3, fall = FLAT - 0.08, ease = "outQuad" },
      { t = 1.45, fall = FLAT, ease = "inQuad" },
    },
    cam = {
      { t = 0, w = 0, focus = "hero", zoom = 1, h = 9, la = 0, lr = 0, roll = 0 },
      { t = 0.12, w = 1, zoom = 2.8, h = 14, ease = "outExpo" },
      { t = 0.3, zoom = 2.95 },
      { t = 1.2, zoom = 3.1, roll = 0.18 * s, la = 0.5 * pi * s, lr = 0.5, ease = "outQuad" },
      { t = 3.0, zoom = 1.7, h = 14, roll = 0.32 * s, lr = 0, ease = "inOutSine" },
      { t = 4.0, w = 0, zoom = 1, h = 9, roll = 0, ease = "inOutCubic" },
    },
    time = { { 0, 0 }, { 0.3, 0 }, { 0.32, 0.25, "outQuad" }, { 1.1, 0.25 }, { 1.8, 1, "inQuad" } },
    grade = {
      { t = 0, invert = 1, glow = 1.3 }, { t = 0.07, invert = 1, glow = 1.3 },
      { t = 0.072, sat = 0.3, keepRed = 1, vig = 0.5, glow = 1.4 },
      { t = 1.4, sat = 0.3, keepRed = 1, vig = 0.5, glow = 1.4 },
      { t = 3.0, sat = 0.08, keepRed = 1, vig = 0.8, bright = 0.55, glow = 1.2 },
      { t = 4.0, ease = "inOutQuad" },
    },
    cues = {
      { t = 0, lines = true }, { t = 0, white = 0.07 }, { t = 0, shake = 9 }, { t = 0, sfx = "thud" },
      { t = 0, bleed = { power = 1.25, spread = 0.8, arc = 1.4, turn = 20 } },
      { t = 0.07, flash = { 0.95, 0.1, 0.08, 0.3, 0.12 } }, { t = 0.09, sfx = "ring" },
      { t = 0.35, splats = true },
      { t = 0.6, bleed = { power = 0.5, spread = 0.5, arc = 0.7, turn = 110 } },
      { t = 1.16, sfx = "thud" }, { t = 1.16, shake = 3 },
      { t = 1.25, pool = { at = 0.75, size = 1.1 } },
      { t = 1.8, sfx = "heartbeat" },
    },
  }
end

-- NOT YET: the Ankh (a Level II charm) takes a killing blow. The death begins
-- (hitstop, red flash, a little blood, the hero sags to the knees in bullet
-- time), freezes, the Ankh flares gold and the hero rises. Not a death: no
-- corpse, the hero ends standing. Started by Cine.onAnkh (Game.fx.ankh).
function A.notyet(o)
  local s = o.side
  return {
    name = "Not Yet", pre = 0, post = 3.0, unlock = 2.3, side = s, skipTo = 2.3,
    body = {
      { t = 0, fa = pi },
      { t = 0.1, fwd = 0.12, rot = 0.1 * s, ease = "outQuad" },
      { t = 1.05, fwd = 0.08, kneel = 0.9, fall = 0.38, rot = 0.06 * s, ease = "inOutCubic" },
      { t = 1.3, kneel = 0.9, fall = 0.38 },
      { t = 2.05, fwd = 0, side = 0, kneel = 0, fall = 0, rot = 0, ease = "outCubic" },
    },
    cam = {
      { t = 0, w = 0, focus = "hero", zoom = 1, h = 9, la = 0, lr = 0, roll = 0 },
      { t = 0.4, w = 1, zoom = 3.0, h = 5.0, la = pi + 0.5 * s, lr = 1.9, ease = "outCubic" },
      { t = 1.25, zoom = 3.3, h = 4.8, la = pi + 0.35 * s, ease = "inOutSine" },
      { t = 2.1, zoom = 2.6, h = 6.5, la = pi + 0.15 * s, lr = 1.2, ease = "outCubic" },
      { t = 3.0, w = 0, zoom = 1, h = 9, la = 0, lr = 0, ease = "inOutCubic" },
    },
    time = { { 0, 0 }, { 0.06, 0 }, { 0.08, 0.25 }, { 1.05, 0.2 }, { 1.12, 0 }, { 1.3, 0 }, { 1.45, 0.5, "outQuad" }, { 2.3, 1, "inQuad" } },
    grade = {
      { t = 0 },
      { t = 0.1, sat = 0.2, keepRed = 1, vig = 0.55, bars = 0.1, glow = 1.2, ease = "outQuad" },
      { t = 1.2, sat = 0, keepRed = 1, vig = 0.75, bars = 0.12, bright = 0.7, glow = 1.2 },
      { t = 1.28, sat = 1.25, vig = 0.3, bars = 0.12, glow = 2.2, bright = 1.15, ease = "outQuad" },
      { t = 2.2, sat = 1.1, vig = 0.2, bars = 0.06, glow = 1.5, ease = "inOutSine" },
      { t = 3.0, ease = "inOutQuad" },
    },
    cues = {
      { t = 0, white = 0.06 }, { t = 0, flash = { 0.85, 0.05, 0.04, 0.4, 0.2 } }, { t = 0, shake = 5 }, { t = 0, sfx = "thud" },
      { t = 0.06, bleed = { power = 0.45, spread = 0.5, arc = 0.7 } },
      { t = 0.5, sfx = "heartbeat" }, { t = 1.0, sfx = "heartbeat" },
      { t = 1.26, flash = { 1, 0.82, 0.3, 0.7, 0.45 } }, { t = 1.26, white = 0.14 }, { t = 1.26, sfx = "ring" },
      { t = 1.28, sfx = "level" }, { t = 1.3, shake = 4 },
    },
  }
end

A.deaths = { "fallen", "kneel", "spin" }
A.deathFn = { fallen = fallen, kneel = kneel, spin = spin }

-- Build a kill cam for this strike and style. o = { side = 1 | -1, boss, ranged }
function A.compose(strikeId, styleId, o)
  local st = A.strike[strikeId]
  o.ranged = st.proj ~= nil
  local seq = A.styleFn[styleId](o)
  seq.style, seq.strikeId, seq.strike = styleId, strikeId, st
  seq.posing = A.pose[st.pose]
  if st.proj then   -- the projectile leaves the hand at launch and lands at 0
    seq.cues[#seq.cues + 1] = { t = seq.launch, sfx = strikeId == "knife" and "swing" or "bow" }
  else
    seq.cues[#seq.cues + 1] = { t = -seq.posing.sd - 0.02, sfx = "swing" }
  end
  if st.fire then seq.cues[#seq.cues + 1] = { t = 0, fire = true }; seq.cues[#seq.cues + 1] = { t = 0, sfx = "fire" } end
  return seq
end

-- named sequences for Cine.play
-- THE ENDING ---------------------------------------------------------------
-- After the run is won: the five heroes in a wide arc round a campfire on a
-- hilltop at the forest's edge, a rat roasting on a spit over the flames. The
-- hero you played sits in the middle and is the only one who talks; the others
-- listen and nod. Then they all turn to watch the sun come up as the stars fade.
-- It plays on the stage (stage.lua, a real 3D view with a sky) rather than the
-- play camera, in eight shots, and holds its last shot behind the victory screen.
-- stage.shots: { t, a, b, ease, rel } a slow move from framing a to b, cut at the
-- next shot. tg = { "fire" | "rat" | "winner" | "s1".."s5" (seats west to east;
-- s3 is the winner) | hero, dx, height, dz } is what the camera looks at;
-- c = { polar, azimuth, distance }; rel: the azimuth is measured from the
-- targeted hero's seat (0 = from the fire's side, looking at them).
-- beats: { from, to } when the winner talks (to each listener in turn).
-- turn: when everyone turns to the sunrise. sun: { t, height } (the sine of its elevation).
function A.ending()
  local L = 44
  return {
    name = "Ending", pre = 0, post = L, unlock = L, skipTo = L - 2.5,
    cam = { { t = 0, w = 0 } },
    time = { { 0, 1 } },
    grade = { { t = 0, bright = 0 }, { t = 1.5, bright = 1, ease = "outQuad" } },
    cues = {},   -- the win's own chime has just played
    stage = {
      set = "campfire", length = L, hold = true,
      shots = {
        { t = 0, a = { tg = { "fire", 0, 1.5, -1.2 }, c = { 1.24, 0.05, 9.4 } }, b = { tg = { "fire", 0, 1.4, -1.1 }, c = { 1.27, 0.1, 8.0 } } },   -- wide: the camp under the stars
        { t = 6, rel = true, a = { tg = { "winner" }, c = { 1.3, 0.3, 2.9 } }, b = { tg = { "winner" }, c = { 1.32, 0.22, 2.6 } } },     -- the winner starts to talk
        { t = 11.5, a = { tg = { "fire", 2.1, 0.8, -0.9 }, c = { 1.36, -1.95, 3.7 } }, b = { tg = { "fire", 2.1, 0.8, -0.9 }, c = { 1.36, -2.05, 3.4 } } },  -- over the winner's shoulder: two listen and nod
        { t = 15.5, a = { tg = { "rat", 0, 1.0 }, c = { 1.36, 0.5, 2.2 } }, b = { tg = { "rat", 0, 1.0 }, c = { 1.36, 0.3, 1.9 } } },  -- the rat on the spit, smoking
        { t = 20, rel = true, a = { tg = { "winner" }, c = { 1.3, -0.3, 2.9 } }, b = { tg = { "winner" }, c = { 1.32, -0.22, 2.6 } } },   -- the winner, from the other side
        { t = 24, a = { tg = { "fire", -2.1, 0.8, -0.9 }, c = { 1.36, 1.95, 3.7 } }, b = { tg = { "fire", -2.1, 0.8, -0.9 }, c = { 1.36, 2.05, 3.4 } } }, -- the other two
        { t = 28, a = { tg = { "fire", 0, 0.9, -1.5 }, c = { 1.44, 0.3, 7.0 } }, b = { tg = { "fire", 0, 0.9, -1.5 }, c = { 1.44, 0.26, 6.4 } } }, -- they turn to the dawn
        { t = 35, ease = true, a = { tg = { "fire", 0, 0.9, -1.5 }, c = { 1.43, 0.26, 6.4 } }, b = { tg = { "fire", 0, 1.0, -1.4 }, c = { 1.28, 0.1, 12.0 } } }, -- crane out into the sunrise
      },
      beats = { { 6.4, 10.9 }, { 11.7, 15.0 }, { 15.9, 19.3 }, { 20.3, 23.6 }, { 24.3, 27.3 } },
      turn = 28.6,
      -- a sunrise: dark under the stars while the winner talks, the sky pales and the stars go
      -- as they turn to watch, the sun clears the ridges at about 34 s and climbs through the last shot
      sun = { { 0, -0.09 }, { 24, -0.078 }, { 28.6, -0.066 }, { 34, 0.0 }, { 44, 0.07 } },
    },
  }
end

-- An art review on the stage, not used in play: GD_TEST=5 GD_CINE=turnaround.
-- The heroes turn together every 2.5 s: left, away to the left (their backs),
-- right, away to the right.
function A.turnaround()
  return {
    name = "Turnaround", pre = 0, post = 10, unlock = 10,
    cam = { { t = 0, w = 0 } }, time = { { 0, 1 } }, grade = { { t = 0 } }, cues = {},
    stage = { set = "turnaround", length = 10,
      cam = { 1.36, 0, 6.4 },
      turns = { { 0, -10, 0 }, { 2.5, -3, -10 }, { 5, 10, 0 }, { 7.5, 3, -10 } } },
  }
end

-- THE GRAPPLE DRAG ----------------------------------------------------------
-- A grappling hook hauls a foe in (game.lua Game.grapple -> Game.fx.grapple ->
-- Cine.onGrapple). Logic has already moved it (and, for The Hook, struck it);
-- this re-stages it on a stand-in: the hook flies out and bites, the foe is
-- yanked across the ground, which heaves up along its path (Gibs.heave: plates
-- and clods of earth, turf, dust, a torn furrow), slams to a stop in a ring of
-- earth, and then, for The Hook, the hitstop and his critical. Damage numbers,
-- the kill's burst and its loot wait for that strike.
-- o = { dist (tiles), strike (The Hook's follow-through), side = +-1 }
-- Returns the sequence plus its beats (the director reads them): tThrow (the
-- hook bites), tDragS / tDragE (the haul), tStrike (nil without a strike).
function A.grapple(o)
  local d = math.max(1.5, o.dist or 3)
  local side = o.side or 1
  -- o.snap(t, div): the first point of the music's beat grid (div steps a beat) at or
  -- after t (rhythm.lua), so the shot, the bite, the slam and the blow land in time
  local snap = o.snap or function(t) return t end
  local tShot = snap(0, 4)
  local tThrow = snap(tShot + 0.12 + 0.035 * d, 2)
  local tDragS = tThrow + 0.09
  local tDragE = snap(tDragS + 0.18 + 0.05 * d, 2)
  local tStrike = o.strike and snap(tDragE + 0.16, 4) or nil
  local tEnd = tStrike or tDragE
  local post = tEnd + 0.5
  -- over his shoulder, looking down the rope (la = pi is behind the hero), then
  -- swinging round to the side as the foe is hauled in past the lens
  local pi = math.pi
  local cam = {
    { t = 0, w = 0, focus = "mid", zoom = 1, h = 9, la = pi, lr = 0, roll = 0 },
    { t = tThrow, w = 1, zoom = 2.0, h = 6.0, la = pi + 0.35 * side, lr = 2.0, ease = "outCubic" },
    { t = tDragS, zoom = 2.15, h = 5.8, la = pi + 0.45 * side, lr = 2.1, ease = "linear" },
    { t = tDragE, zoom = 2.55, h = 5.3, la = pi + 0.95 * side, lr = 2.3, ease = "inOutQuad" },
  }
  if tStrike then
    cam[#cam + 1] = { t = tStrike, zoom = 2.8, h = 5.0, la = pi + 1.1 * side, lr = 2.3, ease = "outQuad" }
    cam[#cam + 1] = { t = tStrike + 0.2, zoom = 2.9, roll = 0.04 * side, la = pi + 1.2 * side, ease = "outQuad" }
  end
  cam[#cam + 1] = { t = post, w = 0, zoom = 1, h = 9, la = pi + 1.2 * side, lr = 0, roll = 0, ease = "inOutCubic" }
  local time = { { 0, 1 } }
  if tStrike then   -- a hitstop on the blow, a breath of slow motion, back to normal
    time = { { 0, 1 }, { tStrike - 0.001, 1 }, { tStrike, 0 }, { tStrike + 0.07, 0 }, { tStrike + 0.08, 0.3 }, { tStrike + 0.34, 1, "inQuad" } }
  else
    time = { { 0, 1 }, { tDragE - 0.001, 1 }, { tDragE, 0.25 }, { tDragE + 0.22, 1, "inQuad" } }
  end
  local grade = {
    { t = 0 },
    { t = tDragS, vig = 0.25, glow = 1.15, bars = 0.05, ease = "outQuad" },
    { t = tEnd, vig = 0.35, sat = tStrike and 0.75 or 0.9, keepRed = tStrike and 0.5 or 0, glow = 1.25, bars = 0.07 },
    { t = post, ease = "inOutQuad" },
  }
  local cues = {
    { t = tShot, sfx = "whoosh" },                                                    -- the hook flies
    { t = tThrow, sfx = "thud", shake = 0.12, white = 0.06 },                         -- the hook bites
    { t = tDragS, sfx = "whoosh" },                                                   -- the yank
    { t = tDragE, sfx = "thud", shake = 0.3, slam = true },                           -- slams to a stop in a ring of earth
  }
  if tStrike then
    cues[#cues + 1] = { t = tStrike - 0.08, sfx = "swing" }
    cues[#cues + 1] = { t = tStrike, sfx = "hit", strike = true, white = 0.1, lines = true, shake = 0.45, flash = { 1, 0.95, 0.85, 0.22, 0.12 } }
  end
  -- the hero: a lean into the throw, braced back hauling on the rope, then the lunge
  local body = {
    { t = 0, fwd = 0, side = 0, rot = 0 },
    { t = tThrow * 0.45, fwd = 0.08, rot = 0.12 * side, ease = "outQuad" },
    { t = tDragS, fwd = -0.04, rot = 0, ease = "inOutQuad" },
    { t = (tDragS + tDragE) / 2, fwd = -0.16, rot = -0.1 * side, ease = "outQuad" },
    { t = tDragE, fwd = -0.08, rot = -0.04 * side, ease = "inOutQuad" },
  }
  if tStrike then
    body[#body + 1] = { t = tStrike - 0.06, fwd = -0.14, rot = 0.22 * side, ease = "outQuad" }   -- wind up
    body[#body + 1] = { t = tStrike, fwd = 0.36, rot = -0.28 * side, ease = "inQuad" }           -- the blow
    body[#body + 1] = { t = tStrike + 0.22, fwd = 0.22, rot = -0.18 * side, ease = "outQuad" }
  end
  body[#body + 1] = { t = post, fwd = 0, rot = 0, ease = "inOutQuad" }
  return {
    name = tStrike and "Grapple strike" or "Grapple drag", pre = 0, post = post, unlock = tEnd + 0.22, hud = "hold",
    cam = cam, time = time, grade = grade, cues = cues, body = body,
    tThrow = tThrow, tDragS = tDragS, tDragE = tDragE, tStrike = tStrike,
  }
end

-- LEVEL UP: a blast of light ripples out from the hero, who glows like a lamp
-- and floats up off the ground for two seconds in a helix of white flourishes
-- while the camera pushes in fast; then they settle and play resumes.
-- Triggered by Game.fx.levelup(lv) -> Cine.onLevelUp (after any kill cam).
function A.levelup()
  local pi = math.pi
  local UP = 2.0   -- seconds off the ground
  local land = 0.45 + UP
  return {
    name = "Level up", pre = 0, post = land + 0.6, unlock = land + 0.1, skipTo = land + 0.1, hud = "hold",
    heroWhite = true, edge = 1,
    body = {
      { t = 0 },
      { t = 0.1, sq = 0.94, kneel = 0.12, ease = "outQuad" },              -- gathers
      { t = 0.45, dz = 0.2, sq = 1.03, kneel = 0, ease = "inQuad" },       -- lifts off
      { t = 0.95, dz = 0.9, sq = 1, rot = 0.10, ease = "outCubic" },       -- rises
      { t = 1.45, dz = 0.82, rot = -0.08, ease = "inOutSine" },            -- floats, turning a little
      { t = 1.95, dz = 0.92, rot = 0.06, ease = "inOutSine" },
      { t = land - 0.1, dz = 0.80, rot = 0, ease = "inOutSine" },
      { t = land, dz = 0, ease = "inQuad" },                                -- comes down
      { t = land + 0.08, sq = 0.95, kneel = 0.15, ease = "outQuad" },      -- lands
      { t = land + 0.3, sq = 1, kneel = 0, ease = "outQuad" },
    },
    cam = {
      { t = 0, w = 0, focus = "hero", zoom = 1, h = 9, la = pi * 0.5, lr = 0, roll = 0, tilt = 1, sway = 1 },
      { t = 0.32, w = 1, zoom = 2.7, h = 7.2, la = pi * 0.5 - 0.35, lr = 1.5, ease = "outCubic" },   -- the quick push in
      { t = land - 0.1, zoom = 3.0, h = 6.8, la = pi * 0.5 + 0.35, lr = 1.7, ease = "inOutSine" },    -- drifting round them
      { t = land + 0.6, w = 0, zoom = 1, h = 9, lr = 0, ease = "inOutCubic" },
    },
    time = { { 0, 1 }, { 0.12, 0.55, "outQuad" }, { land - 0.2, 0.55 }, { land + 0.1, 1, "inQuad" } },
    grade = {
      { t = 0 },
      { t = 0.12, glow = 2.1, bright = 1.12, vig = 0.1, bars = 0.05, sat = 1.1, ease = "outQuad" },
      { t = 0.6, glow = 1.6, bright = 1.04, vig = 0.15, bars = 0.07, sat = 1.1, ease = "outQuad" },   -- a light vignette: the gold edges show through
      { t = land, glow = 1.5, vig = 0.15, bars = 0.07, sat = 1.1 },
      { t = land + 0.6, ease = "inOutQuad" },
    },
    cues = {
      -- the blast: a flash, the hero white-hot, three rings of light rippling out
      { t = 0.1, flash = { 1, 0.95, 0.75, 0.42, 0.4 }, white = 0.16, shake = 0.3, sfx = "ring", pulse = UP },
      { t = 0.1, light = { "levelup", 1.7, 0.5 }, ripple = { speed = 6.5, n = 52, scale = 1.7 } },
      { t = 0.24, ripple = { speed = 5.2, n = 44, col = { 1, 0.90, 0.55 } } },
      { t = 0.42, ripple = { speed = 4.0, n = 36, scale = 1.2 }, sfx = "swell" },
      { t = 0.15, aura = land - 0.45 },                        -- white flourishes while they float
      { t = 1.3, ripple = { speed = 2.6, n = 30, scale = 1.0, life = 0.9, col = { 1, 0.90, 0.55 } } },
      { t = land, ripple = { speed = 3.4, n = 30, scale = 1.1, life = 0.5 }, sfx = "step" },   -- touching down
    },
  }
end

-- THE GILDED CHEST: a smaller moment. The camera pushes in over the hero's
-- shoulder as they bend to the chest; the lid lifts off a core of gold light
-- and sparks spill up out of it; the chest fades as its loot appears.
-- Triggered by Game.fx.chest -> Cine.onChest (extra.chest = its tile).
function A.chest(o)
  local pi, s = math.pi, (o and o.side) or 1
  if o and o.plain then
    -- a plain chest: small and quick. A nudge of the camera, the lid pops, a
    -- few motes of dust and a glimmer, and the loot is there. 0.3 s of held input.
    return {
      name = "Chest", pre = 0, post = 0.8, unlock = 0.3, skipTo = 0.3, hud = "hold", side = s, edge = 1,
      chestCol = { 0.62, 0.42, 0.24 }, chestGlow = 0.4,
      lid = { { 0.05, 0 }, { 0.3, 1, "outBack" } },
      fade = { { 0.42, 1 }, { 0.64, 0, "inQuad" } },
      body = {
        { t = 0 },
        { t = 0.14, fwd = 0.12, kneel = 0.22, ease = "outQuad" },
        { t = 0.4, fwd = 0.05, kneel = 0.1, ease = "outQuad" },
        { t = 0.66, fwd = 0, kneel = 0, ease = "inOutQuad" },
      },
      cam = {
        { t = 0, w = 0, focus = "at", zoom = 1.9, h = 8, la = pi, lr = 0, roll = 0, tilt = 1, sway = 1 },
        { t = 0.26, w = 0.5, ease = "outCubic" },
        { t = 0.46, w = 0.5 },
        { t = 0.8, w = 0, ease = "inOutCubic" },
      },
      time = { { 0, 1 } },
      grade = { { t = 0 } },
      cues = {
        { t = 0.12, sparkle = { n = 8, power = 0.5, col = { 0.86, 0.72, 0.5 } } },
        { t = 0.3, reveal = true, sparkle = { n = 5, power = 0.4 } },
      },
    }
  end
  return {
    name = "Gilded chest", pre = 0, post = 1.75, unlock = 1.2, skipTo = 1.2, hud = "hold", side = s,
    lid = { { 0.3, 0 }, { 0.62, 1, "outBack" } },          -- how far the lid has lifted (0..1)
    fade = { { 0.95, 1 }, { 1.2, 0, "inQuad" } },           -- the stand-in's alpha
    body = {
      { t = 0 },
      { t = 0.28, fwd = 0.16, kneel = 0.32, sq = 0.97, ease = "outQuad" },   -- bends to the lock
      { t = 0.5, fwd = 0.08, kneel = 0.2, ease = "outQuad" },                -- rocks back as it opens
      { t = 1.0, fwd = 0.08, kneel = 0.2 },
      { t = 1.4, fwd = 0, kneel = 0, sq = 1, ease = "inOutQuad" },
    },
    cam = {
      { t = 0, w = 0, focus = "at", zoom = 1, h = 9, la = pi, lr = 0, roll = 0, tilt = 1, sway = 1 },
      { t = 0.34, w = 1, zoom = 3.1, h = 6.4, la = pi + 0.7 * s, lr = 1.7, ease = "outCubic" },
      { t = 1.15, zoom = 3.4, h = 6.2, la = pi + 0.95 * s, ease = "inOutSine" },
      { t = 1.75, w = 0, zoom = 1, h = 9, lr = 0, ease = "inOutCubic" },
    },
    time = { { 0, 1 }, { 0.36, 0.5, "outQuad" }, { 0.95, 0.5 }, { 1.2, 1, "inQuad" } },
    grade = {
      { t = 0 },
      { t = 0.4, glow = 1.7, vig = 0.3, bars = 0.04, ease = "outQuad" },
      { t = 1.1, glow = 1.4, vig = 0.3, bars = 0.04 },
      { t = 1.75, ease = "inOutQuad" },
    },
    cues = {
      { t = 0.34, light = { "chest", 0.75, 0.35 }, sparkle = { n = 30 }, flash = { 1, 0.85, 0.4, 0.16, 0.3 }, sfx = "coin" },
      { t = 0.6, sparkle = { n = 14, power = 0.7 } },
      { t = 0.98, reveal = true, sparkle = { n = 18, power = 0.8 }, sfx = "pickup" },
    },
  }
end

-- IDLES: three little animations per hero, played when the controls are left
-- alone for a while (main.lua's idle timer -> Cine.playIdle). Plain play goes
-- on around them: no camera, no grade, no held input, no sound. Built from the
-- body track, part tracks (the hand-held gear turning about its pivot) and the
-- look track; every track must end at rest (Cine.selfCheck), since the pose is
-- simply dropped when the sequence ends. o.side = +-1 mirrors it for variety.
local function idle(name, len, t)
  t.name, t.idle, t.pre, t.post, t.unlock, t.hud, t.edge = name, true, 0, len, 0, "hold", 1
  t.cam = { { t = 0, w = 0, tilt = 1, sway = 1 } }
  t.time, t.grade, t.cues = { { 0, 1 } }, { { t = 0 } }, t.cues or {}
  return t
end
local TAU = 2 * math.pi
local SILVER, MANA = { 0.9, 0.95, 1 }, { 0.6, 0.85, 1 }
A.idles = {
  warrior = {
    function(o) local s = o.side   -- looks about: a long look one way, then the other
      return idle("Looks about", 2.7, {
        look = { { 0, 0 }, { 0.5, 0.65 * s, "inOutSine" }, { 1.05, 0.65 * s }, { 1.65, -0.65 * s, "inOutSine" }, { 2.2, -0.65 * s }, { 2.7, 0, "inOutSine" } },
        body = { { t = 0 }, { t = 0.5, rot = 0.07 * s, ease = "inOutSine" }, { t = 1.65, rot = -0.07 * s, ease = "inOutSine" }, { t = 2.7, rot = 0, ease = "inOutSine" } },
      }) end,
    function(o) local s = o.side   -- twirls the sword once round the hand and catches it
      return idle("Sword flourish", 1.7, {
        parts = { weapon = { { t = 0 }, { t = 0.3, rot = -0.7 * s, dz = 0.12, ease = "outQuad" },
          { t = 1.15, rot = (TAU + 0.25) * s, dz = 0.3, ease = "inOutCubic" }, { t = 1.45, rot = TAU * s, dz = 0, ease = "outQuad" }, { t = 1.7 } } },
        body = { { t = 0 }, { t = 0.3, sq = 1.03, ease = "outQuad" }, { t = 1.15, sq = 1.03 }, { t = 1.3, sq = 0.98, ease = "inQuad" }, { t = 1.55, sq = 1, ease = "outQuad" } },
        cues = { { t = 0.75, glint = { side = -0.4, z = 1.1, n = 4, col = SILVER, power = 0.35 } } },
      }) end,
    function(o) local s = o.side   -- takes a knee, sword planted, and gets back up
      return idle("Takes a knee", 2.9, {
        body = { { t = 0 }, { t = 0.55, kneel = 0.6, fwd = 0.04, sq = 0.97, ease = "inOutCubic" }, { t = 2.1, kneel = 0.6, fwd = 0.04, sq = 0.97 },
          { t = 2.65, kneel = 0, fwd = 0, sq = 1.02, ease = "inOutCubic" }, { t = 2.9, sq = 1, ease = "outQuad" } },
        parts = { weapon = { { t = 0 }, { t = 0.55, rot = 0.35 * s, dz = -0.15, ease = "inOutCubic" }, { t = 2.1, rot = 0.35 * s, dz = -0.15 }, { t = 2.65, rot = 0, dz = 0, ease = "inOutCubic" } } },
        look = { { 0, 0 }, { 0.9, 0 }, { 1.3, 0.4 * s, "inOutSine" }, { 1.8, 0.4 * s }, { 2.2, 0, "inOutSine" } },
      }) end,
  },
  mage = {
    function(o) local s = o.side   -- lifts the wand and lets it spit a few sparks
      return idle("Wand sparks", 2.3, {
        parts = { wand = { { t = 0 }, { t = 0.5, rot = -0.75, dz = 0.3, ease = "outCubic" }, { t = 0.7, rot = -0.6, ease = "inOutSine" }, { t = 0.9, rot = -0.8, ease = "inOutSine" },
          { t = 1.1, rot = -0.6, ease = "inOutSine" }, { t = 1.3, rot = -0.8, ease = "inOutSine" }, { t = 1.6, rot = -0.75 }, { t = 2.2, rot = 0, dz = 0, ease = "inOutCubic" } } },
        look = { { 0, 0 }, { 0.5, 0.3, "inOutSine" }, { 1.7, 0.3 }, { 2.2, 0, "inOutSine" } },
        cues = {
          { t = 0.7, glint = { side = 0.55, fwd = 0.1, z = 1.25, n = 5, col = MANA, power = 0.4 }, light = { "spark", 0.45, 0.3 } },
          { t = 1.1, glint = { side = 0.55, fwd = 0.1, z = 1.25, n = 6, col = MANA, power = 0.5 }, light = { "spark", 0.45, 0.3 } },
          { t = 1.3, glint = { side = 0.55, fwd = 0.1, z = 1.25, n = 4, col = MANA, power = 0.35 } },
        },
      }) end,
    function(o) local s = o.side   -- drifts up off the ground for a moment, robes stirring
      return idle("Hovers", 2.9, {
        body = { { t = 0 }, { t = 0.7, dz = 0.32, sq = 1.02, rot = 0.06 * s, ease = "outCubic" }, { t = 1.3, dz = 0.25, rot = -0.05 * s, ease = "inOutSine" },
          { t = 1.9, dz = 0.32, rot = 0.04 * s, ease = "inOutSine" }, { t = 2.6, dz = 0, rot = 0, sq = 1, ease = "inOutCubic" }, { t = 2.9 } },
        cues = { { t = 0.3, aura = { 1.9, rate = 9, col = MANA, alpha = 0.8 } } },
      }) end,
    function(o) local s = o.side   -- a slow twirl on the spot, with a small skip
      return idle("Twirls", 1.8, {
        body = { { t = 0 }, { t = 0.25, sq = 0.97, ease = "outQuad" }, { t = 0.8, dz = 0.14, sq = 1.04, rot = pi * s, ease = "inOutSine" },
          { t = 1.4, dz = 0, sq = 0.98, rot = TAU * s, ease = "inOutSine" }, { t = 1.65, sq = 1, ease = "outQuad" }, { t = 1.8 } },
      }) end,
  },
  amazon = {
    function(o) local s = o.side   -- tests the draw of her bow, sighting along it
      return idle("Tests the bow", 2.3, {
        parts = { bow = { { t = 0 }, { t = 0.5, rot = -0.45, dy = -0.08, dz = 0.15, ease = "outCubic" }, { t = 1.3, rot = -0.55, dy = -0.12, dz = 0.15, ease = "inOutSine" },
          { t = 1.38, rot = -0.3, dy = 0, ease = "outQuad" }, { t = 1.5, rot = -0.42, ease = "inOutSine" }, { t = 2.1, rot = 0, dz = 0, ease = "inOutCubic" } } },
        body = { { t = 0 }, { t = 0.5, rot = -0.14, ease = "outCubic" }, { t = 1.3, rot = -0.18, fwd = -0.03, ease = "inOutSine" }, { t = 1.4, fwd = 0.02, ease = "outQuad" }, { t = 2.1, rot = 0, fwd = 0, ease = "inOutCubic" } },
        look = { { 0, 0 }, { 0.5, 0.45, "inOutSine" }, { 1.6, 0.45 }, { 2.1, 0, "inOutSine" } },
      }) end,
    function(o) local s = o.side   -- two quick hops and a twist each way: keeping loose
      return idle("Warms up", 2.2, {
        body = { { t = 0 }, { t = 0.1, sq = 0.95, kneel = 0.12, ease = "outQuad" }, { t = 0.3, dz = 0.2, sq = 1.04, kneel = 0, ease = "outQuad" }, { t = 0.5, dz = 0, sq = 0.95, kneel = 0.12, ease = "inQuad" },
          { t = 0.7, dz = 0.2, sq = 1.04, kneel = 0, ease = "outQuad" }, { t = 0.9, dz = 0, sq = 0.96, kneel = 0.1, ease = "inQuad" }, { t = 1.05, sq = 1, kneel = 0, ease = "outQuad" },
          { t = 1.4, rot = 0.28 * s, ease = "inOutSine" }, { t = 1.8, rot = -0.28 * s, ease = "inOutSine" }, { t = 2.2, rot = 0, ease = "inOutSine" } },
      }) end,
    function(o) local s = o.side   -- shades her eyes and scans the distance, leaning into it
      return idle("Scans the horizon", 3.0, {
        look = { { 0, 0 }, { 0.6, 0.9 * s, "inOutSine" }, { 1.3, 0.9 * s }, { 2.0, -0.5 * s, "inOutSine" }, { 2.5, -0.5 * s }, { 3.0, 0, "inOutSine" } },
        body = { { t = 0 }, { t = 0.6, side = 0.06 * s, rot = 0.12 * s, sq = 1.03, ease = "inOutSine" }, { t = 1.3, side = 0.06 * s, rot = 0.12 * s, sq = 1.03 },
          { t = 2.0, side = -0.03 * s, rot = -0.07 * s, sq = 1, ease = "inOutSine" }, { t = 3.0, side = 0, rot = 0, ease = "inOutSine" } },
        parts = { weapon = { { t = 0 }, { t = 0.6, rot = 0.3, ease = "inOutSine" }, { t = 2.4, rot = 0.3 }, { t = 3.0, rot = 0, ease = "inOutSine" } } },
      }) end,
  },
  hook = {
    function(o) local s = o.side   -- whirls the grapple twice round his hand
      return idle("Whirls the hook", 2.3, {
        parts = { shield = { { t = 0 }, { t = 0.3, rot = -0.5 * s, dz = 0.25, ease = "outQuad" }, { t = 1.75, rot = (2 * TAU + 0.3) * s, dz = 0.3, ease = "inOutSine" },
          { t = 2.05, rot = 2 * TAU * s, dz = 0, ease = "outQuad" }, { t = 2.3 } } },
        body = { { t = 0 }, { t = 0.3, rot = -0.06 * s, ease = "outQuad" }, { t = 1.75, rot = 0.06 * s, ease = "inOutSine" }, { t = 2.1, rot = 0, ease = "outQuad" } },
      }) end,
    function(o) local s = o.side   -- spreads the silver arms and flexes: they catch the light
      return idle("Flexes", 2.2, {
        parts = {
          weapon = { { t = 0 }, { t = 0.45, rot = 0.55, dz = 0.12, ease = "outCubic" }, { t = 1.5, rot = 0.55, dz = 0.12 }, { t = 2.0, rot = 0, dz = 0, ease = "inOutCubic" } },
          shield = { { t = 0 }, { t = 0.45, rot = -0.55, dz = 0.12, ease = "outCubic" }, { t = 1.5, rot = -0.55, dz = 0.12 }, { t = 2.0, rot = 0, dz = 0, ease = "inOutCubic" } },
        },
        body = { { t = 0 }, { t = 0.45, sq = 1.05, ease = "outCubic" }, { t = 0.8, sq = 1.09, ease = "inOutSine" }, { t = 1.1, sq = 1.05, ease = "inOutSine" }, { t = 1.4, sq = 1.09, ease = "inOutSine" }, { t = 2.0, sq = 1, ease = "inOutCubic" } },
        cues = { { t = 0.8, glint = { side = 0.45, z = 1.0, n = 4, col = SILVER, power = 0.3 } }, { t = 1.4, glint = { side = -0.45, z = 1.0, n = 4, col = SILVER, power = 0.3 } } },
      }) end,
    function(o) local s = o.side   -- rolls his neck one way then the other, shrugs, settles
      return idle("Rolls his neck", 2.5, {
        look = { { 0, 0 }, { 0.35, 0.55 * s, "outQuad" }, { 0.75, 0.55 * s }, { 1.1, -0.55 * s, "inOutQuad" }, { 1.5, -0.55 * s }, { 1.8, 0, "inOutSine" } },
        body = { { t = 0 }, { t = 1.8, sq = 1 }, { t = 2.0, sq = 1.05, kneel = 0, ease = "outQuad" }, { t = 2.2, sq = 0.97, kneel = 0.12, ease = "inQuad" }, { t = 2.45, sq = 1, kneel = 0, ease = "outQuad" } },
        parts = {
          weapon = { { t = 0 }, { t = 1.8 }, { t = 2.0, dz = 0.14, ease = "outQuad" }, { t = 2.25, dz = 0, ease = "inQuad" } },
          shield = { { t = 0 }, { t = 1.8 }, { t = 2.0, dz = 0.14, ease = "outQuad" }, { t = 2.25, dz = 0, ease = "inQuad" } },
        },
      }) end,
  },
  monk = {
    function(o) local s = o.side   -- shadowboxes: a quick jab, a cross, a hop back
      return idle("Shadowboxes", 1.9, {
        body = { { t = 0 }, { t = 0.15, fwd = -0.03, sq = 0.97, rot = -0.08 * s, ease = "outQuad" }, { t = 0.3, fwd = 0.12, sq = 1.03, rot = 0.1 * s, ease = "outCubic" },
          { t = 0.5, fwd = 0, rot = 0, sq = 1, ease = "inOutQuad" }, { t = 0.65, fwd = 0.14, rot = -0.14 * s, sq = 1.04, ease = "outCubic" },
          { t = 0.9, fwd = 0, rot = 0, sq = 1, ease = "inOutQuad" }, { t = 1.1, dz = 0.16, fwd = -0.08, sq = 1.04, ease = "outQuad" },
          { t = 1.35, dz = 0, fwd = -0.08, sq = 0.95, kneel = 0.1, ease = "inQuad" }, { t = 1.9, dz = 0, fwd = 0, sq = 1, kneel = 0, ease = "inOutSine" } },
      }) end,
    function(o) local s = o.side   -- sinks to a knee and meditates, a soft gold glow about him
      return idle("Meditates", 3.2, {
        body = { { t = 0 }, { t = 0.6, kneel = 0.55, sq = 0.97, ease = "inOutCubic" }, { t = 2.5, kneel = 0.55, sq = 0.99, ease = "inOutSine" },
          { t = 3.0, kneel = 0, sq = 1.02, ease = "inOutCubic" }, { t = 3.2, sq = 1, ease = "outQuad" } },
        look = { { 0, 0 }, { 0.6, 0.15 * s, "inOutSine" }, { 2.5, 0.15 * s }, { 3.0, 0, "inOutSine" } },
        cues = { { t = 0.8, aura = { 1.6, rate = 6, col = { 1, 0.78, 0.4 }, alpha = 0.6 } } },
      }) end,
    function(o) local s = o.side   -- a spinning jump kick, landing light
      return idle("Spinning kick", 1.6, {
        body = { { t = 0 }, { t = 0.2, sq = 0.93, kneel = 0.15, ease = "outQuad" }, { t = 0.6, dz = 0.34, sq = 1.05, kneel = 0, rot = pi * s, ease = "outCubic" },
          { t = 1.0, dz = 0, sq = 0.95, kneel = 0.12, rot = TAU * s, ease = "inQuad" }, { t = 1.35, sq = 1, kneel = 0, ease = "outQuad" }, { t = 1.6 } },
      }) end,
  },
}

A.sequences = { intro = A.intro, climb = A.climb, tombdoor = A.tombdoor, ending = A.ending, turnaround = A.turnaround,
  levelup = A.levelup, introdrop = A.introDrop }

return A
