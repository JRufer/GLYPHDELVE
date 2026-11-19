-- Procedurally synthesised sound effects and ambience (no audio assets).
local S = { on = true, src = {} }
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
  if S.amb then if on then S.amb:play() else S.amb:pause() end end
end

return S
