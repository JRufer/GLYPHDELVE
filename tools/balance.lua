-- Balance model: GD_BALANCE=1 love .   (a dev tool; not packed into the game)
--
-- Walks a hero through a whole I-V run as a chain of duels on the real rules and
-- prints how hard the foes are to kill and how hard they hit, for three builds:
--   today    the rules before talents and threat scaling (+4 health a level, no picks,
--            foes grow only by the level's own step)
--   par      a random card every level
--   greedy   the card that best feeds one build (a priority list per hero)
--   veteran  greedy, with a deep Legacy: every Epic unlocked, Mastery 3, Fourth Card,
--            Sharp Deal, Keen Eye, Fleet, Lucky, Vigor, Armory
-- It is a model, not a playthrough: every duel starts at full health, one foe at a
-- time, on open ground, and the hero never uses items. It answers one question: does
-- an average build stay about where today's hero is, and does a good one pull ahead?
--   GD_RUNS=n  journeys per hero and build (default 20)     GD_HEROES=warrior,amazon
--   GD_CROWD=n  also, at depth 4 of each level, n fights against three foes at once
--               (the hero surrounded at the start), and print how often the hero falls
--   GD_MODES=par,greedy  only these builds
--   GD_STONE=1  in the crowd fights the hero carries one Thunder Stone and smashes it
--               the first time two or more foes stand beside them
local D = require "data"
local Game = require "game"
local Gen = require "gen"

local GREED = {
  warrior = { "twin", "reaper", "execute", "duelist", "keen", "might", "glass", "edge", "fuse", "rage", "opport", "runup", "thirst", "hide", "bulwark", "vitality" },
  amazon = { "ricochet", "volley", "pierce", "sharp", "marksman", "keen", "execute", "glass", "tunnel", "fletch", "reach", "nimble", "vitality" },
  mage = { "ricochet", "over", "well", "mind", "sharp", "marksman", "keen", "execute", "glass", "tunnel", "reach", "nimble", "vitality" },
  hook = { "whip", "chain", "twin", "execute", "duelist", "keen", "might", "glass", "edge", "opport", "hide", "vitality" },
  monk = { "palm", "flow", "execute", "duelist", "keen", "might", "glass", "edge", "nimble", "opport", "hide", "vitality" },
}
local KILL_SHARE = 0.6   -- of a floor's foes the hero fights
local CROWD = 0

return function(save)
  Game.ui.menu = function() end
  Game.ui.close = function() end
  local runs = tonumber(os.getenv("GD_RUNS") or "") or 20
  CROWD = tonumber(os.getenv("GD_CROWD") or "") or 0
  local modes = {}
  for m in (os.getenv("GD_MODES") or "today,par,greedy,veteran"):gmatch("[%w]+") do modes[#modes + 1] = m end
  local heroes = {}
  for h in (os.getenv("GD_HEROES") or "warrior,amazon,mage"):gmatch("[%w]+") do heroes[#heroes + 1] = h end
  local real = { LEVEL_HP = Game.LEVEL_HP, DEPTH_HP = Game.DEPTH_HP, JOURNEY_HP = Game.JOURNEY_HP,
    BOSS_JOURNEY_HP = Game.BOSS_JOURNEY_HP, JOURNEY_ELITE = Game.JOURNEY_ELITE, threatDmg = Game.threatDmg }
  local oldLegacy = save.legacy
  save.legacy = {}

  local function strip(G, n)
    for y = 3, G.map.h - 2 do for x = 3, G.map.w - n - 1 do
      local ok = true
      for k = 0, n - 1 do for dy = -1, 1 do
        local t = Gen.get(G.map, x + k, y + dy)
        if not (t == "floor" or t == "grass") then ok = false end
      end end
      if ok then return x, y end
    end end
  end

  -- three foes at once: one in front, one on each diagonal. The hero strikes the
  -- weakest beside them (casting or shooting when it has nothing to swing).
  local function crowdFights(G, p, sx, sy, pool, n)
    local out = { falls = 0, lost = 0, turns = 0, n = n }
    local melee = {}
    for _, d in ipairs(pool) do if d.ai ~= "ranged" and d.ai ~= "web" then melee[#melee + 1] = d end end
    if #melee == 0 then melee = pool end
    for _ = 1, n do
      G.mons, G.monAt, G.items, G.fire, G.smoke, G.toxic = {}, {}, {}, {}, {}, {}
      G.dead, G.won, G.cleared, G.aim = nil, nil, nil, nil
      G.stoneUsed, G.windUsed = true, true
      local cx, cy = sx + 3, sy
      p.x, p.y, p.rx, p.ry = cx, cy, cx, cy
      p.hp, p.en, p.mana, p.hunger, p.poison, p.slow, p.burn, p.fury, p.berserk = p.maxhp, p.maxen, p.maxMana, 0, 0, 0, 0, 0, 0
      local foes = {}
      for _, at in ipairs { { 1, 0 }, { 1, -1 }, { 1, 1 } } do
        local m = Game.spawnMon(melee[love.math.random(#melee)], cx + at[1], cy + at[2], 0)
        m.awake = true
        foes[#foes + 1] = m
      end
      Game.computeFOV()
      local stone
      if os.getenv("GD_STONE") then
        for i = #p.bag, 1, -1 do if p.bag[i].id == "thunder" then table.remove(p.bag, i) end end
        stone = Game.newItem("thunder"); Game.addItem(stone)
      end
      local turns, hp = 0, p.hp
      local function alive() local k = 0 for _, m in ipairs(foes) do if m.hp > 0 then k = k + 1 end end return k end
      while alive() > 0 and turns < 200 and not G.dead and p.hp > 0 do
        turns = turns + 1
        local t0 = G.turn
        pcall(function()
          local near = 0
          for _, m in ipairs(foes) do if m.hp > 0 and math.max(math.abs(m.x - p.x), math.abs(m.y - p.y)) <= 1 then near = near + 1 end end
          if stone and near >= 2 then Game.useItem(stone); stone = nil return end
          local tgt
          for _, m in ipairs(foes) do
            if m.hp > 0 and math.max(math.abs(m.x - p.x), math.abs(m.y - p.y)) <= 1 and (not tgt or m.hp < tgt.hp) then tgt = m end
          end
          if p.wand and p.mana > 0 then
            local any; for _, m in ipairs(foes) do if m.hp > 0 then any = any or m end end
            Game.cast(tgt or any)
          elseif tgt then Game.act(tgt.x - p.x, tgt.y - p.y)
          elseif p.bow then
            local any; for _, m in ipairs(foes) do if m.hp > 0 then any = any or m end end
            Game.fire(any)
          else Game.wait() end
          if G.aim then Game.aimFire() end
        end)
        if G.turn == t0 then pcall(Game.wait) end
      end
      if G.dead or p.hp <= 0 then out.falls = out.falls + 1; out.lost = out.lost + 1
      else out.lost = out.lost + (p.maxhp - p.hp) / p.maxhp end
      out.turns = out.turns + turns
      G.dead = nil
    end
    return out
  end

  local function journey(hero, mode)
    if mode == "today" then
      Game.LEVEL_HP, Game.DEPTH_HP, Game.JOURNEY_HP, Game.BOSS_JOURNEY_HP, Game.JOURNEY_ELITE = 4, 0, 0, 0, 0
      Game.threatDmg = Game.tierDmg
    else
      for k, v in pairs(real) do Game[k] = v end
    end
    save.legacy = {}
    if mode == "veteran" then
      save.legacy = { fourth = 1, sharpdeal = 3, keeneye = 5, fleet = 5, lucky = 3, vigor = 5, armory = 2, ["m_" .. hero] = 3 }
      for _, t in ipairs(D.talents) do if t.tier == "epic" then save.legacy["t_" .. t.id] = 1 end end
    end
    local G = Game.newRun(save, 1, hero)
    local p = G.p
    local sx, sy = strip(G, 9)
    assert(sx, "no open ground for the duels")
    local out = {}
    for level = 1, #D.levels do
      G.level = level
      local st = { turns = 0, kills = 0, hurt = 0, falls = 0, bossTurns = 0, bossHurt = 0 }
      -- the gear a run finds on the way, the same for every build
      if p.weapon and Game.plussable(p.weapon.id) then p.weapon.plus = math.max(p.weapon.plus or 0, level >= 4 and 2 or level >= 2 and 1 or 0) end
      for _, slot in ipairs { "bow", "wand" } do
        if p[slot] then p[slot].plus = math.max(p[slot].plus or 0, level >= 4 and 2 or level >= 2 and 1 or 0); p[slot].dur = p[slot].dur and 999 or nil end
      end
      if p.weapon then p.weapon.dur = p.weapon.dur and 999 or nil end
      if level == 2 then p.armor = Game.newItem("cloak") elseif level == 4 then p.armor = Game.newItem("mail") end
      for depth = 1, #D.levels[level].depths do
        G.depth = depth
        local pool = {}
        for _, d in ipairs(D.monsters) do
          if (d.lv or 1) == level and d.d[1] <= depth and depth <= d.d[2] and d.ai ~= "boss" and not d.special then pool[#pool + 1] = d end
        end
        if depth == 4 and CROWD > 0 then st.crowd = crowdFights(G, p, sx, sy, pool, CROWD) end
        local n = math.floor((9 + depth * 2) * KILL_SHARE + 0.5)
        local boss = depth == #D.levels[level].depths and D.monById[D.levels[level].boss]
        for k = 1, n + (boss and 1 or 0) do
          local def = k > n and boss or pool[love.math.random(#pool)]
          if def then
            G.mons, G.monAt, G.items, G.fire, G.smoke, G.toxic = {}, {}, {}, {}, {}, {}
            G.dead, G.won, G.cleared, G.aim = nil, nil, nil, nil
            G.stoneUsed, G.windUsed = (k % 4 ~= 1) or nil, (k % 4 ~= 1) or nil   -- once-a-floor talents: about one fight in four
            p.x, p.y, p.rx, p.ry = sx + 1, sy, sx + 1, sy
            p.hp, p.en, p.mana, p.hunger, p.poison, p.slow, p.burn = p.maxhp, p.maxen, p.maxMana, 0, 0, 0, 0
            if p.bow then local a = Game.has("arrows"); if a then a.n = 99 else Game.addItem(Game.newItem("arrows", 99)) end end
            local r = love.math.random()
            local el = Game.threat().elite
            local plus = def.ai == "boss" and 0 or (r < 0.03 + el * 0.3 and 2 or (r < 0.14 + el and 1 or 0))
            local far = (p.bow or p.wand) and 5 or 1
            local m = Game.spawnMon(def, sx + 1 + far, sy, plus)
            m.awake = true
            Game.computeFOV()
            local turns, hurt, hp = 0, 0, p.hp
            while m.hp > 0 and turns < 300 do
              turns = turns + 1
              local t0 = G.turn
              pcall(function()
                local adj = math.max(math.abs(m.x - p.x), math.abs(m.y - p.y)) <= 1
                if p.bow and not adj then Game.fire(m)
                elseif p.wand and p.mana > 0 then Game.cast(m)
                elseif adj then Game.act(m.x - p.x, m.y - p.y)
                else Game.wait() end
                if G.aim then Game.aimFire() end
              end)
              if G.turn == t0 then pcall(Game.wait) end   -- nothing happened (out of sight, out of reach): let it come
              hurt = hurt + math.max(0, hp - p.hp)
              if G.dead or p.hp <= 0 then st.falls = st.falls + 1; G.dead = nil; p.hp = p.maxhp end
              hp = p.hp
            end
            if def.ai == "boss" then st.bossTurns, st.bossHurt = turns, hurt / p.maxhp
            else st.turns, st.kills, st.hurt = st.turns + turns, st.kills + 1, st.hurt + hurt / p.maxhp end
            -- the talents this fight's levels owe
            while mode ~= "today" and p.picks > 0 do
              local deal = Game.dealTalents()
              if #deal == 0 then p.picks = 0 break end
              local pick = deal[love.math.random(#deal)]
              if mode ~= "par" then
                local best = 1e9
                for _, id in ipairs(deal) do
                  for rank, want in ipairs(GREED[hero] or GREED.warrior) do
                    if want == id and rank < best then best, pick = rank, id end
                  end
                end
              end
              Game.takeTalent(pick)
              p.picks = p.picks - 1
            end
            p.picks = 0
          end
        end
      end
      st.lv, st.maxhp = p.lv, p.maxhp
      out[level] = st
      G.levelsCleared = level
    end
    return out
  end

  print("BALANCE", runs .. " journeys each. turns = hero turns per kill; hurt = share of max health lost per kill; boss = turns / share lost; falls = fights lost per level")
  for _, hero in ipairs(heroes) do
    print("")
    print(string.format("%-8s %-7s | %s", hero, "build", "level I            II             III            IV             V"))
    for _, mode in ipairs(modes) do
      local sum = {}
      for _ = 1, runs do
        local j = journey(hero, mode)
        for level, st in ipairs(j) do
          local s = sum[level] or { turns = 0, kills = 0, hurt = 0, falls = 0, lv = 0, bossTurns = 0, bossHurt = 0, maxhp = 0 }
          for k, v in pairs(st) do
            if type(v) == "table" then
              s[k] = s[k] or { falls = 0, lost = 0, turns = 0, n = 0 }
              for kk, vv in pairs(v) do s[k][kk] = s[k][kk] + vv end
            else s[k] = s[k] + v end
          end
          sum[level] = s
        end
      end
      local a, b, c, e = {}, {}, {}, {}
      for level, s in ipairs(sum) do
        if s.crowd then e[#e + 1] = string.format("3 foes: fall%3.0f%% lost%3.0f%%", 100 * s.crowd.falls / s.crowd.n, 100 * s.crowd.lost / s.crowd.n) end
        a[#a + 1] = string.format("lv%4.1f hp%3d   ", s.lv / runs, s.maxhp / runs)
        b[#b + 1] = string.format("t%4.1f h%3.0f%% f%3.1f", s.turns / s.kills, 100 * s.hurt / s.kills, s.falls / runs)
        c[#c + 1] = string.format("boss t%3.0f h%3.0f%%", s.bossTurns / runs, 100 * s.bossHurt / runs)
      end
      print(string.format("%-8s %-7s | %s", "", mode, table.concat(a, " ")))
      print(string.format("%-8s %-7s | %s", "", "", table.concat(b, " ")))
      print(string.format("%-8s %-7s | %s", "", "", table.concat(c, " ")))
      if #e > 0 then print(string.format("%-8s %-7s | %s", "", "", table.concat(e, " "))) end
    end
  end
  for k, v in pairs(real) do Game[k] = v end
  save.legacy = oldLegacy
end
