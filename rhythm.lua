-- The beat clock (docs/rhythm-design.md). Follows the playing music track's
-- position against its beat list (music/beats.lua, from tools/beatmap.py) and
-- answers: where are we between beats, is now on the beat, how long until the
-- next beat or grid step. With no music to hear (volume 0, sound off) a virtual
-- playhead keeps running on the frame clock, so the beat goes on silently.
local Rh = {}

local ok, MAPS = pcall(require, "music.beats")
if not ok then MAPS = {} end

-- IN TIME: an action is graded by how near it lands to the beat, the half beat or
-- a quarter beat (you may act up to four times a beat). Each has a window either
-- side, as a share of the beat; the beat's is the widest, a quarter's the tightest.
--   gold  inside a window: in time (earns the on-beat bonuses)
--   grey  within GREY more of one: just off
--   red   in the dead ground between: off the beat altogether
Rh.GOLD = { beat = 0.16, half = 0.08, quarter = 0.045 }
Rh.GREY = 0.03
Rh.OFFSET = 0          -- audio latency (s): the beat the player hears comes this much later
Rh.on = true           -- Settings: rhythm mode

local cur              -- { name, map, pos } of the track the clock follows
local held = false     -- suspended (a blocking cinematic, a menu): nothing is judged
local lastIdx          -- the beat index last crossed (for Rh.beatT / Rh.count)
Rh.beatT = -1          -- love time of the last beat crossed
Rh.count = 0           -- beats crossed so far (every 4th is the bar)
Rh.flash = nil         -- { grade = "gold" | "grey" | "red", t = love time } of the last judged action

local function now() return love.timer.getTime() end

-- index of the last beat at or before pos (0 if before the first)
local function prevIdx(b, pos)
  local lo, hi = 1, #b
  if pos < b[1] then return 0 end
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if b[mid] <= pos then lo = mid else hi = mid - 1 end
  end
  return lo
end

-- the beats either side of pos, looping the list at the track's end
local function around(pos)
  local m = cur.map
  local b, len = m.beats, m.len
  local i = prevIdx(b, pos)
  local t0 = i > 0 and b[i] or (b[#b] - len)
  local t1 = i < #b and b[i + 1] or (b[1] + len)
  return t0, t1, i
end

-- name: the music track playing (sfx.lua), src: its Source or nil
function Rh.update(dt, name, src, suspend)
  held = suspend
  local map = name and MAPS[name]
  if not map or #map.beats < 2 then cur = nil; return end
  if not cur or cur.name ~= name then cur = { name = name, map = map, pos = 0 }; lastIdx = nil end
  cur.pos = (cur.pos + dt) % map.len
  if src and src:isPlaying() then
    local t = src:tell("seconds")
    -- tell() steps coarsely on some platforms: follow it, but glide on the frame clock between
    local d = t - cur.pos
    if math.abs(d) > 0.06 and math.abs(d) < map.len - 0.06 then cur.pos = t end
  end
  local pos = (cur.pos - Rh.OFFSET) % map.len
  local _, _, i = around(pos)
  if i ~= lastIdx then
    if lastIdx then Rh.beatT, Rh.count = now(), Rh.count + 1 end
    lastIdx = i
  end
end

function Rh.active() return Rh.on and cur ~= nil and not held end
function Rh.bpm() return cur and cur.map.bpm or 120 end

-- 0 at a beat rising to 1 just before the next; and the length of this beat
function Rh.phase()
  if not cur then return 0, 0.5 end
  local pos = (cur.pos - Rh.OFFSET) % cur.map.len
  local t0, t1 = around(pos)
  local u = (pos - t0) / (t1 - t0)
  return math.max(0, math.min(1, u)), t1 - t0
end

-- seconds to the nearest beat, signed (- early, + late)
function Rh.error()
  local u, per = Rh.phase()
  return u < 0.5 and u * per or (u - 1) * per
end

-- the grade of a moment `u` of the way through a beat (0..1)
function Rh.gradeAt(u)
  local best = math.huge   -- how far outside the nearest window, in beats (<= 0: inside)
  for _, g in ipairs { { 0, Rh.GOLD.beat }, { 0.25, Rh.GOLD.quarter }, { 0.5, Rh.GOLD.half }, { 0.75, Rh.GOLD.quarter }, { 1, Rh.GOLD.beat } } do
    best = math.min(best, math.abs(u - g[1]) - g[2])
  end
  return best <= 0 and "gold" or best <= Rh.GREY and "grey" or "red"
end

-- judge an action happening now. Memoised per frame, so one action that hits
-- several foes is judged once. Returns true (in time: gold), false (grey or red)
-- or nil (no beat); Rh.grade() is the full verdict of that same action.
local judgedAt, grade
function Rh.judge()
  if not Rh.active() then return nil end
  local t = now()
  if judgedAt ~= t then judgedAt, grade = t, Rh.gradeAt((Rh.phase())) end
  return grade == "gold"
end
function Rh.grade() return Rh.judge() ~= nil and grade or nil end
-- show the verdict (once per action, from the end of the hero's turn)
function Rh.mark() local g = Rh.grade(); if g then Rh.flash = { grade = g, t = now() } end end

-- seconds until the next step of a grid dividing the beat into `div` parts
-- (div = 4: sixteenth notes). 0 when the clock has no beat.
function Rh.untilGrid(div)
  if not (Rh.on and cur) then return 0 end
  local u, per = Rh.phase()
  local step = 1 / div
  local nxt = math.ceil(u / step - 1e-6) * step
  return (nxt - u) * per
end

-- the first point on that grid at or after `t` seconds from now
function Rh.gridAfter(t, div)
  if not (Rh.on and cur) then return t end
  local u, per = Rh.phase()
  local step = per / div
  local first = (math.ceil(u * div - 1e-6) / div - u) * per
  if first >= t then return first end
  return first + math.ceil((t - first) / step - 1e-6) * step
end

-- the camera's bump: 1 at rest, a touch more on each beat, more on the bar
function Rh.zoomBump()
  if not Rh.active() then return 1 end
  local s = now() - Rh.beatT
  if s < 0 or s > 0.3 then return 1 end
  local k = (1 - s / 0.3) ^ 2
  return 1 + k * ((Rh.count % 4 == 0) and 0.022 or 0.012)
end

return Rh
