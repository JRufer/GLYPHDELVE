-- Procedurally synthesised sound effects and ambience (no audio assets).
-- Ambience: the old drone (wind and low sines, which reads as the sea on the
-- island) plays everywhere except level 1's forest, which is quiet apart from
-- the odd bird. S.update mixes it each frame.
-- Music: streamed, looping tracks from music/ (S.setMusic picks one, S.update
-- crossfades). Each level has a surface track and a below-ground track.
local S = { on = true, src = {}, birds = {}, pitch = 1, musicVol = 0.5, sfxVol = 1 }
local live = {}   -- recently started clones, so a kill cam's slow motion can bend them too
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
      -- kill cam: a rising whoosh, a deep thud, the wet burst of gibs, a heartbeat,
      -- the ringing silence of a freeze and a reverse swell into the blow
      whoosh = (function() local last = 0
        return make(0.38, function(_, u) last = last + (noise() - last) * (0.08 + 0.3 * u); return last * 1.6 * math.sin(math.pi * u) ^ 2 end) end)(),
      thud = (function() local ph = 0
        return make(0.45, function(t, u) ph = ph + (110 - 70 * u) / RATE
          return (math.sin(ph * 6.2832) * 0.9 + (t < 0.02 and noise() * 0.6 or 0)) * (1 - u) ^ 2.5 end) end)(),
      gib = (function() local last, ph = 0, 0
        return make(0.7, function(t, u) last = last + (noise() - last) * 0.28; ph = ph + (70 - 30 * u) / RATE
          local wet = 0.6 + 0.4 * math.sin(t * 6.2832 * 23) * math.sin(t * 6.2832 * 7)
          return (last * wet * 1.1 + math.sin(ph * 6.2832) * 0.6 * (1 - u) ^ 4) * (1 - u) ^ 1.6 end) end)(),
      heartbeat = (function() local ph = 0
        return make(0.62, function(t) ph = ph + 55 / RATE
          local e = math.max(0, 1 - math.abs(t - 0.05) / 0.06) + 0.75 * math.max(0, 1 - math.abs(t - 0.27) / 0.06)
          return math.sin(ph * 6.2832) * e * 0.9 end) end)(),
      ring = make(1.3, function(t, u) return math.sin(t * 6.2832 * 2640) * 0.08 * (1 - u) * math.min(1, t * 20) end),
      swell = (function() local last = 0
        return make(0.6, function(_, u) last = last + (noise() - last) * 0.05; return last * 2.4 * u ^ 2.2 end) end)(),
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


-- music --------------------------------------------------------------------
local TRACKS = {
  forest = "music/forest.ogg", dungeon = "music/dungeon.ogg",   -- level 1: the Thornwood and below
  desert = "music/desert.ogg", caves = "music/caves.ogg",       -- level 2: the Isle of Sands and its caves
  snowfields = "music/snowfields.ogg",                          -- level 3: Rimefrost's snowfields ("Icy Arpeggio")
  icecaverns = "music/icecaverns.ogg",                          --          and its ice caverns ("Icicle Arpeggio")
  boss_rimejarl = "music/boss_rimejarl.ogg",                    -- the Rime Jarl's fight ("Frozen Tyrant Stomp")
  warrens = "music/warrens.ogg", mire = "music/mire.ogg",       -- level 4: the Glowcap Warrens ("Spore Bounce") and the mire and roots below ("Sucking Mire")
  boss_mothercap = "music/boss_mothercap.ogg",                  -- the Mycelial Mother's fight ("Ancient Horror Chiptune")
  ashwastes = "music/ashwastes.ogg", forge = "music/forge.ogg", -- level 5: the Cinder Forge's ash wastes ("Final Level March") and the forge below ("Forge Protocol")
  boss_bellowsking = "music/boss_bellowsking.ogg",              -- the Bellows King's fight ("Furnace Final Form")
  boss_warden = "music/boss_warden.ogg",                        -- the Vault Warden's fight ("Ancient Forest Vault")
  boss_pharaoh = "music/boss_pharaoh.ogg",                      -- the Hollow Pharaoh's fight ("Tomb of the Pharaoh")
}
-- a boss's own fight theme, by monster id: music/boss_<id>.ogg, nil if it has none yet
function S.bossTrack(id) local k = "boss_" .. id; return TRACKS[k] and k or nil end
local tracks = {}          -- name -> { src = Source, v = 0..1 fade }
local want                 -- the track that should be playing (nil = none)
local duck = 1             -- slow motion pulls the music back (1 = full)
local function track(name)
  if tracks[name] ~= nil then return tracks[name] or nil end
  local path = TRACKS[name]
  local ok, src = pcall(function()
    assert(path and love.filesystem.getInfo(path), "missing")
    return love.audio.newSource(path, "stream")
  end)
  if not ok then tracks[name] = false; return nil end   -- missing file: stay quiet
  src:setLooping(true)
  tracks[name] = { src = src, v = 0 }
  return tracks[name]
end
-- name: a TRACKS key or nil for silence. Changing tracks crossfades in S.update.
function S.setMusic(name)
  if name == want then return end
  want = name
  if name and not S.broken then track(name) end
end
-- the track the music is on (the one fading in, during a crossfade) and its Source
function S.musicNow()
  local t = want and tracks[want]
  return want, t and t.src or nil
end
-- play a sound `delay` seconds from now (a combat sound held to land on the beat grid)
local later = {}
function S.playAt(name, vol, delay)
  if not delay or delay <= 0.004 then return S.play(name, vol) end
  later[#later + 1] = { name, vol, delay }
end
local function updateLater(dt)
  for i = #later, 1, -1 do
    local l = later[i]
    l[3] = l[3] - dt
    if l[3] <= 0 then table.remove(later, i); S.play(l[1], l[2]) end
  end
end
-- Settings volumes, each 0..1 (0 = off). Master scales everything (OpenAL's
-- listener gain); sound FX covers effects, the ambience and birdsong.
function S.setVolumes(master, music, fx)
  S.musicVol, S.sfxVol = music, fx
  love.audio.setVolume(master)
end
local function updateMusic(dt)
  local master = (S.on and not S.broken) and S.musicVol * duck or 0
  for name, t in pairs(tracks) do
    if t then
      local on = name == want and master > 0
      -- fade in over ~2.5 s, out over ~1.5 s
      t.v = on and math.min(1, t.v + dt / 2.5) or math.max(0, t.v - dt / 1.5)
      if t.v > 0 then
        t.src:setVolume(t.v * t.v * master)   -- squared: an even-sounding fade
        if not t.src:isPlaying() then t.src:play() end
      elseif t.src:isPlaying() then
        t.src:pause()   -- keeps its place, so returning picks the tune up again
      end
    end
  end
end

function S.play(name, vol)
  if not S.on or S.broken then return end
  local s = S.src[name]
  if s then
    local c = s:clone()
    local base = 0.94 + love.math.random() * 0.12
    c:setPitch(base * S.pitch)
    c:setVolume((vol or 1) * S.sfxVol)
    c:play()
    live[#live + 1] = { c, base }
    if #live > 24 then table.remove(live, 1) end
  end
end

-- Slow motion: k = world time scale (1 normal .. 0 frozen). Pitch drops with it
-- (never below 0.45), for the ambience and every sound still ringing out.
function S.timeScale(k)
  k = math.max(0, math.min(1, k))
  duck = 0.35 + 0.65 * k   -- the music steps back during a kill cam rather than bending
  local p = 0.45 + 0.55 * k
  if math.abs(p - S.pitch) < 0.002 then return end
  S.pitch = p
  if S.amb then S.amb:setPitch(p) end
  for i = #live, 1, -1 do
    local c = live[i]
    if c[1]:isPlaying() then c[1]:setPitch(c[2] * p) else table.remove(live, i) end
  end
end

function S.set(on)
  S.on = on
  if S.amb then if on then S.amb:play() else S.amb:pause() end end
  -- turning sound off silences what is still ringing out (heartbeats, a long death sweep)
  if not on then
    for i = #live, 1, -1 do live[i][1]:stop(); live[i] = nil end
  end
end

-- Mix the ambience for the scene, every frame. sc is nil on menus and under
-- ground on level 1 (the drone at its usual level), or a table with
--   nature = true, day = 0..1                                    -- level 1 forest
--   ocean = 0..1 (how near the nearest sea tile is)               -- level 2
local mix = { amb = 0.35 }
local birdT, echoT, echoBird = 3, nil, nil
local function chirp(b, vol, pan)
  local c = b:clone()
  local base = 0.85 + love.math.random() * 0.3
  c:setPitch(base * S.pitch)    -- a kill cam's slow motion bends birdsong too
  c:setVolume(vol * S.sfxVol)
  c:setPosition(pan, 0, -0.5)   -- within the reference distance: panned, not quieter
  c:play()
  live[#live + 1] = { c, base }
  if #live > 24 then table.remove(live, 1) end
end
function S.update(dt, sc)
  if S.broken or not S.amb then return end
  updateMusic(dt)
  updateLater(dt)
  local ta = 0.35
  if sc and sc.nature then ta = 0
  elseif sc and sc.ocean then ta = 0.07 + 0.28 * sc.ocean end
  -- under a music track the drone is only a faint bed; the sea on the island stays audible
  local t = want and tracks[want]
  if t and S.musicVol > 0 then ta = ta * ((sc and sc.ocean) and 0.7 or 0.35) end
  mix.amb = mix.amb + (ta - mix.amb) * math.min(1, dt * 0.8)
  S.amb:setVolume(mix.amb * S.sfxVol)
  if not (S.on and sc and sc.nature) then return end
  -- now and then a bird calls from somewhere off to one side; sometimes it calls again
  birdT = birdT - dt
  if birdT <= 0 then
    local day = sc.day or 1
    birdT = (1.5 + love.math.random() * 3) * (day > 0.5 and 1 or 3)   -- far fewer at night
    local b, vol, pan = S.birds[love.math.random(#S.birds)], 0.025 + love.math.random() * 0.025, love.math.random() * 1.6 - 0.8
    chirp(b, vol, pan)
    if love.math.random() < 0.35 then echoT, echoBird = 0.4 + love.math.random() * 0.8, { b, vol * 0.8, pan } end
  end
  if echoT then
    echoT = echoT - dt
    if echoT <= 0 then chirp(echoBird[1], echoBird[2], echoBird[3]); echoT = nil end
  end
end

return S
