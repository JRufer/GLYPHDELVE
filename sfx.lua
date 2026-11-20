-- Procedurally synthesised sound effects and ambience (no audio assets).
-- Ambience: the old drone (wind and low sines, which reads as the sea on the
-- island) plays everywhere except level 1's forest, which gets a quiet nature
-- bed: rustling leaves that swell with the on-screen wind, plus the odd bird.
-- S.update mixes between them each frame.
local S = { on = true, src = {}, birds = {} }
local RATE = 22050

local function make(dur, fn)
  local n = math.floor(dur * RATE)
  local sd = love.sound.newSoundData(n, RATE, 16, 1)
  for i = 0, n - 1 do
    local t = i / RATE
    local v = fn(t, t / dur)
    sd:setSample(i, math.max(-1, math.min(1, v)))
  end
  return sd
end
local function noise() return love.math.random() * 2 - 1 end
-- a seamless loop: render dur + xf seconds, then fold the tail over the head
-- (equal-power crossfade) so the end runs straight back into the start
local function loop(dur, xf, fn)
  local n, m = math.floor(dur * RATE), math.floor(xf * RATE)
  local buf = {}
  for i = 0, n + m - 1 do buf[i] = fn(i / RATE) end
  local sd = love.sound.newSoundData(n, RATE, 16, 1)
  for i = 0, n - 1 do
    local v = buf[i]
    if i < m then local u = i / m; v = buf[i] * math.sqrt(u) + buf[n + i] * math.sqrt(1 - u) end
    sd:setSample(i, math.max(-1, math.min(1, v)))
  end
  return sd
end
-- a bird call: notes are { start s, length s, from Hz, to Hz, vibrato Hz depth }
local function song(dur, notes, vol)
  local ph = 0
  return make(dur, function(t)
    for _, nt in ipairs(notes) do
      local u = (t - nt[1]) / nt[2]
      if u >= 0 and u < 1 then
        local f = nt[3] + (nt[4] - nt[3]) * u + (nt[5] or 0) * math.sin(t * 6.2832 * 32)
        ph = ph + f / RATE
        local e = math.sin(math.pi * u)
        return (math.sin(ph * 6.2832) + 0.12 * math.sin(ph * 12.566)) * e * e * vol
      end
    end
    return 0
  end)
end
local function sq(x) return (x % 1) < 0.5 and 1 or -1 end
local function sweep(f0, f1, dur, vol, wave)
  local ph = 0
  return make(dur, function(_, u)
    ph = ph + (f0 + (f1 - f0) * u) / RATE
    local w = wave == "sq" and sq(ph) or math.sin(ph * 6.2832)
    return w * vol * (1 - u) ^ 1.5
  end)
end
local function burst(dur, vol, lp)
  local last = 0
  return make(dur, function(_, u)
    last = last + (noise() - last) * lp
    return last * vol * (1 - u) ^ 2
  end)
end
local function arp(notes, each, vol)
  local ph = 0
  return make(#notes * each, function(t)
    local k = math.min(#notes, math.floor(t / each) + 1)
    local u = (t % each) / each
    ph = ph + notes[k] / RATE
    return sq(ph) * vol * (1 - u * 0.7)
  end)
end

function S.load()
  local ok = pcall(function()
    local d = {
      step = burst(0.05, 0.25, 0.15), swing = burst(0.09, 0.4, 0.5), hit = burst(0.12, 0.7, 0.3),
      hurt = sweep(220, 70, 0.22, 0.5, "sq"), pickup = sweep(500, 900, 0.08, 0.3, "sq"),
      coin = arp({ 988, 1319 }, 0.06, 0.25), stairs = sweep(300, 90, 0.5, 0.35), level = arp({ 523, 659, 784, 1047 }, 0.09, 0.3),
      death = sweep(200, 30, 1.0, 0.6, "sq"), door = burst(0.15, 0.4, 0.08), chest = arp({ 392, 523, 784 }, 0.07, 0.25),
      block = sweep(900, 600, 0.07, 0.35, "sq"), ["break"] = burst(0.3, 0.6, 0.6), bow = sweep(700, 200, 0.12, 0.3),
      fire = burst(0.5, 0.7, 0.12), drink = sweep(300, 500, 0.18, 0.25), trap = sweep(1200, 300, 0.15, 0.4, "sq"),
      select = sweep(660, 660, 0.03, 0.2, "sq"),
    }
    for k, sd in pairs(d) do S.src[k] = love.audio.newSource(sd, "static") end
    -- ambient drone: detuned low sines under slow filtered wind, 8 s seamless loop
    local last = 0
    local amb = make(8, function(t)
      last = last + (noise() - last) * 0.02
      local wind = last * (0.5 + 0.5 * math.sin(t * math.pi / 4)) * 1.4
      local dr = math.sin(t * 6.2832 * 55) * 0.10 + math.sin(t * 6.2832 * 82.5) * 0.06 + math.sin(t * 6.2832 * 110.25) * 0.03
      return wind + dr * (0.7 + 0.3 * math.sin(t * math.pi / 2))
    end)
    S.amb = love.audio.newSource(amb, "static")
    S.amb:setLooping(true); S.amb:setVolume(0.35); S.amb:play()
    -- forest bed, 14 s loop: band-passed leaf rustle with a slowly wandering
    -- level and sparse leaf flicks, over a very soft low hush of air
    local la, lb, slow, flick, air = 0, 0, 0, 0, 0
    local bed = loop(14, 2, function()
      local n = noise()
      la = la + (n - la) * 0.45
      lb = lb + (la - lb) * 0.05
      slow = slow + (noise() - slow) * 0.0006
      if love.math.random() < 0.0012 then flick = 0.5 + love.math.random() * 0.6 end
      flick = flick * 0.9985
      air = air + (noise() - air) * 0.012
      local env = 0.65 + 0.35 * math.max(-1, math.min(1, slow * 30))
      return (la - lb) * (env * 0.75 + flick) * 0.4 + air * 0.6
    end)
    S.nature = love.audio.newSource(bed, "static")
    S.nature:setLooping(true); S.nature:setVolume(0); S.nature:play()
    -- a handful of songbird calls, picked at random and pitched per bird
    for _, sd in ipairs {
      song(0.40, { { 0, 0.05, 3200, 4300 }, { 0.12, 0.05, 3300, 4400 }, { 0.24, 0.06, 3100, 4200 } }, 0.5), -- chip chip chip
      song(0.75, { { 0, 0.42, 2700, 1950, 90 }, { 0.5, 0.2, 2300, 3100 } }, 0.45),                          -- whistled two-note
      song(0.70, (function() local t = {} for k = 0, 11 do t[#t + 1] = { k * 0.052, 0.04, 3900 - k * 40, 3600 - k * 40 } end return t end)(), 0.35), -- trill
      song(0.45, { { 0, 0.12, 4200, 2900 }, { 0.2, 0.12, 4100, 2800 } }, 0.45),                            -- tweet-tweet
      song(0.55, { { 0, 0.08, 2500, 3600 }, { 0.14, 0.3, 3600, 3300, 60 } }, 0.4),                          -- rising chirp, warble
    } do S.birds[#S.birds + 1] = love.audio.newSource(sd, "static") end
  end)
  if not ok then S.on = false; S.broken = true end
end

function S.play(name, vol)
  if not S.on or S.broken then return end
  local s = S.src[name]
  if s then
    local c = s:clone(); c:setPitch(0.94 + love.math.random() * 0.12)
    if vol then c:setVolume(vol) end
    c:play()
  end
end

function S.set(on)
  S.on = on
  for _, s in ipairs { S.amb, S.nature } do if on then s:play() else s:pause() end end
end

-- Mix the ambience for the scene, every frame. sc is nil on menus and under
-- ground on level 1 (the drone at its usual level), or a table with
--   nature = true, wind = 0..1 (wind at the player), day = 0..1  -- level 1 forest
--   ocean = 0..1 (how near the nearest sea tile is)               -- level 2
local mix = { amb = 0.35, nature = 0 }
local birdT, echoT, echoBird = 3, nil, nil
local function chirp(b, vol, pan)
  local c = b:clone()
  c:setPitch(0.85 + love.math.random() * 0.3)
  c:setVolume(vol)
  c:setPosition(pan, 0, -0.5)   -- within the reference distance: panned, not quieter
  c:play()
end
function S.update(dt, sc)
  if S.broken or not S.amb then return end
  local ta, tn = 0.35, 0
  if sc and sc.nature then ta, tn = 0, 0.2 + 0.3 * (sc.wind or 0)
  elseif sc and sc.ocean then ta = 0.07 + 0.28 * sc.ocean end
  mix.amb = mix.amb + (ta - mix.amb) * math.min(1, dt * 0.8)
  mix.nature = mix.nature + (tn - mix.nature) * math.min(1, dt * 2.5)
  S.amb:setVolume(mix.amb); S.nature:setVolume(mix.nature)
  if not (S.on and sc and sc.nature) then return end
  -- now and then a bird calls from somewhere off to one side; sometimes it calls again
  birdT = birdT - dt
  if birdT <= 0 then
    local day = sc.day or 1
    birdT = (4 + love.math.random() * 8) * (day > 0.5 and 1 or 3)   -- far fewer at night
    local b, vol, pan = S.birds[love.math.random(#S.birds)], 0.05 + love.math.random() * 0.07, love.math.random() * 1.6 - 0.8
    chirp(b, vol, pan)
    if love.math.random() < 0.35 then echoT, echoBird = 0.4 + love.math.random() * 0.8, { b, vol * 0.8, pan } end
  end
  if echoT then
    echoT = echoT - dt
    if echoT <= 0 then chirp(echoBird[1], echoBird[2], echoBird[3]); echoT = nil end
  end
end

return S
