-- Headless logic smoke test: GD_LOGIC=1 love .
local D = require "data"
local Game = require "game"
local Gen = require "gen"
return function(save)
  local menus = 0
  Game.ui.menu = function(m) menus = menus + 1; for _, it in ipairs(m.items) do assert(it.label) end; m.items[1].act() end
  Game.ui.close = function() end
  for level, lv in ipairs(D.levels) do
    for depth = 1, #lv.depths do
      for _ = 1, 6 do
        local m = Gen.make(depth, level)
        local d = Gen.bfs(m, m.start.x, m.start.y)
        if m.exit then assert(d[Gen.idx(m, m.exit.x, m.exit.y)], "exit unreachable at level " .. level .. " depth " .. depth) end
        assert(m.exit or m.boss, "no way on at level " .. level .. " depth " .. depth)
      end
    end
  end
  local G = Game.newRun(save)
  local p = G.p
  for id in pairs(D.items) do
    if D.items[id].kind ~= "quest" then
      p.bag = {}; p.weapon, p.bow, p.shield, p.armor = nil, nil, nil, nil
      local it = Game.newItem(id, 2)
      assert(Game.addItem(it)); p.hp = p.maxhp
      Game.useItem(it); Game.nearby()
    end
  end
  -- every tile interaction and every monster type, then beat each level's boss
  for level, lv in ipairs(D.levels) do
    G = Game.newRun(save, level); p = G.p
    local seenMon = {}
    for depth = 1, #lv.depths do
      Game.enter(depth)
      for _, m in ipairs(G.mons) do seenMon[m.def.id] = true end
      G.p.bag = { Game.newItem("key", 5), Game.newItem("spear"), Game.newItem("bow"), Game.newItem("arrows", 50) }
      Game.useItem(G.p.bag[2]); Game.useItem(G.p.bag[3])
      for y = 2, G.map.h - 1 do for x = 2, G.map.w - 1 do
        local t = Gen.get(G.map, x, y)
        if (t == "shrine" or t == "merchant" or t == "tablet" or t == "coffin" or t == "chest" or t == "gchest" or t == "door")
          and Gen.walk[Gen.get(G.map, x - 1, y)] and not G.monAt[Gen.idx(G.map, x - 1, y)] then
          p.x, p.y = x - 1, y; p.gold = 999; p.hp = p.maxhp; G.dead = nil
          Game.act(1, 0); Game.act(1, 0)
        end
      end end
      p.x, p.y = G.map.start.x, G.map.start.y
      for step = 1, 1500 do
        p.hp = p.maxhp; G.dead = nil
        local dx, dy = love.math.random(-1, 1), love.math.random(-1, 1)
        if step % 7 == 0 then Game.fire() elseif step % 11 == 0 then Game.wait() if G.depth ~= depth then break end else Game.act(dx, dy) end
        Game.nearby()
      end
    end
    for _, md in ipairs(D.monsters) do
      if (md.lv or 1) == level then assert(seenMon[md.id], md.id .. " never spawned in level " .. level) end
    end
    Game.enter(#lv.depths)
    for _, m in ipairs(G.mons) do if m.def.ai == "boss" then p.x, p.y = m.x + 1, m.y end end
    Game.computeFOV()
    p.bag = { Game.newItem("axe") }; Game.useItem(p.bag[1])
    for _ = 1, 300 do p.hp = p.maxhp; p.en = 5; G.dead = nil; Game.act(-1, 0); if G.won then break end
      local boss; for _, m in ipairs(G.mons) do if m.def.ai == "boss" then boss = m end end
      if not boss then -- walk onto the sunstone
        for i, it in pairs(G.items) do if it.id == D.monById[lv.boss].drop then
          local x, y = (i - 1) % G.map.w + 1, math.floor((i - 1) / G.map.w) + 1
          p.x, p.y = x - 1, y; Game.act(1, 0)
        end end
      end
    end
    assert(G.won, "could not win level " .. level)
  end
  -- HEROES: each one's kit and signature mechanic (docs/game-mechanics.md)
  local function duel(hero)   -- a fresh run with one stunned, sturdy foe standing next to the hero
    G = Game.newRun(save, 1, hero); p = G.p
    local m
    for _, o in ipairs(G.mons) do
      if Gen.walk[Gen.get(G.map, o.x + 1, o.y)] and Gen.get(G.map, o.x + 1, o.y) ~= "stairs" then m = o break end
    end
    assert(m, "no foe to duel")
    G.mons = { m }; G.monAt = { [Gen.idx(G.map, m.x, m.y)] = m }
    m.hp, m.stun, m.awake = 9999, 9999, true
    p.x, p.y = m.x + 1, m.y
    G.items = {}
    Game.computeFOV()
    return m
  end
  local function ground(id)
    local n = 0
    for _, it in pairs(G.items) do if it.id == id then n = n + it.n end end
    return n
  end
  local function finish(m) -- kill it with a blow
    m.hp = 1
    for _ = 1, 20 do p.en = 5; if #G.mons == 0 then break end; Game.act(-1, 0) end
    assert(#G.mons == 0, "foe would not die")
  end
  assert(#D.heroes == 3)
  -- Mage: 3 charges, one per bolt, one back every 7 turns (5 with the Focus Crystal), Mana Vessel adds one
  local m = duel("mage")
  assert(p.wand and p.weapon and p.maxMana == 3 and p.mana == 3, "mage kit")
  Game.fire(); assert(p.mana == 2 and m.hp < 9999, "a bolt costs one charge and always hits")
  p.mana, p.manaTick = 0, 0
  for _ = 1, 5 do Game.wait() end; Game.act(-1, 0); assert(p.mana == 0, "attacking counts as a turn")
  Game.wait(); assert(p.mana == 1, "a charge every 7 turns")
  p.mana, p.manaTick = 0, 0; local hp = m.hp
  Game.fire(); assert(m.hp == hp, "no charge, no bolt")
  assert(Game.addItem(Game.newItem("focus")))
  p.mana, p.manaTick = 0, 0
  for _ = 1, 4 do Game.wait() end; assert(p.mana == 0); Game.wait(); assert(p.mana == 1, "Focus Crystal: every 5 turns")
  assert(Game.addItem(Game.newItem("vessel")) and p.maxMana == 4 and #p.bag == 4, "Mana Vessel adds a charge, no bag slot")
  Game.throw(); assert(p.weapon, "the Mage does not throw daggers")
  -- Amazon: bow and 6 arrows; arrows stay in the foe; the Huntress Knife recovers them (75% each)
  for _, knife in ipairs { false, true } do
    m = duel("amazon")
    assert(p.bow and Game.has("arrows").n == 6, "amazon kit")
    if knife then assert(Game.addItem(Game.newItem("huntknife"))) end
    Game.addItem(Game.newItem("arrows", 40))
    for _ = 1, 30 do Game.fire() end
    local stuck = m.arrows
    assert(stuck and stuck > 15 and stuck <= 30, "arrows that hit stay in the foe")
    Game.ARROW_RECOVER = 1; finish(m); Game.ARROW_RECOVER = 0.75
    assert(ground("arrows") == (knife and stuck or 0), "arrows recovered only with the Huntress Knife")
  end
  -- Warrior: throws daggers; they come back (always) only with the Bandolier
  for _, belt in ipairs { false, true } do
    m = duel("warrior")
    assert(p.weapon.id == "dagger" and p.maxMana == 0, "warrior kit")
    if belt then assert(Game.addItem(Game.newItem("bandolier"))) end
    Game.fire(); assert(not p.weapon and m.stuck and #m.stuck == 1, "the dagger is thrown and sticks")
    finish(m)
    assert(ground("dagger") == (belt and 1 or 0), "daggers recovered only with the Bandolier")
  end
  print("SELFTEST OK", "menus", menus)
end
