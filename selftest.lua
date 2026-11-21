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
      p.bag = {}; p.weapon, p.dagger, p.bow, p.shield, p.armor = nil, nil, nil, nil, nil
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
  assert(p.wand and p.weapon and p.maxMana == 3 and p.mana == 3 and p.maxhp == 12 + 4 * (save.legacy.vigor or 0), "mage kit")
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
  -- Amazon: bow and 2 arrows; each arrow shot at a foe has a 90% chance to be recovered when it falls
  m = duel("amazon")
  assert(p.bow and Game.has("arrows").n == 2, "amazon kit")
  Game.addItem(Game.newItem("arrows", 40))
  for _ = 1, 20 do Game.fire() end
  local stuck = m.arrows
  assert(stuck == 20, "arrows shot by the Amazon stay with the foe")
  Game.AMAZON_ARROW_RECOVER = 1; finish(m); Game.AMAZON_ARROW_RECOVER = 0.90
  assert(ground("arrows") == stuck, "Amazon recovers arrows from fallen foes (90% each)")
  -- Warrior: starts with a Sword (main weapon) and an equipped Dagger (projectile); throws daggers while keeping the Sword for close combat;
  -- picking up a dagger when none is equipped auto-equips it.
  m = duel("warrior")
  assert(p.weapon and p.weapon.id == "sword" and p.dagger and p.dagger.eq and Game.daggerCount() == 1 and p.maxMana == 0, "warrior kit: sword + dagger both equipped")
  assert(math.floor(D.items.dagger.dmg[1] * Game.THROW_MULT + 0.5) > D.items.bow.dmg[1]
     and math.floor(D.items.dagger.dmg[2] * Game.THROW_MULT + 0.5) > D.items.bow.dmg[2], "thrown dagger does more damage than an arrow")
  Game.fire()
  assert(p.weapon and p.weapon.id == "sword" and not p.dagger and Game.daggerCount() == 0 and m.stuck and #m.stuck == 1, "throwing dagger keeps sword equipped")
  finish(m)
  assert(ground("dagger") == 1, "thrown daggers are always recovered (100% chance) on kill")
  -- Picking up a dagger when no dagger is equipped auto-equips it (even while a sword is equipped)
  for _, it in pairs(G.items) do
    if it.id == "dagger" then assert(Game.addItem(it)) break end
  end
  assert(p.weapon and p.weapon.id == "sword" and p.dagger and p.dagger.eq, "picked up dagger auto-equips alongside main weapon")
  -- Fallback: when a dagger is the only weapon in hand, it can be used for melee and thrown
  m = duel("warrior")
  p.bag = {}; p.weapon, p.dagger = nil, nil
  assert(Game.addItem(Game.newItem("dagger")))
  assert(p.weapon and p.weapon.id == "dagger" and p.dagger == p.weapon and p.dagger.eq, "picked up dagger auto-equips as main weapon and projectile when hands are empty")
  Game.fire()
  assert(not p.weapon and not p.dagger and m.stuck and #m.stuck == 1, "solo equipped dagger can also be thrown")
  finish(m)
  assert(ground("dagger") == 1, "solo thrown dagger recovered on kill")
  -- GRAPPLING HOOK: pulls a foe beside you (dazed a turn); heavy foes pull you to them instead
  m = duel("warrior")
  local hx, hy
  for y = 3, G.map.h - 2 do for x = 3, G.map.w - 6 do
    if not hx then
      local ok = true
      for k = 0, 4 do for dy = -1, 1 do
        local t = Gen.get(G.map, x + k, y + dy)
        if not (t == "floor" or t == "grass" or t == "rubble" or t == "beach") then ok = false end
      end end
      if ok then hx, hy = x, y end
    end
  end end
  assert(hx, "no open strip to test the hook")
  local function place(def)
    G.monAt = {}; m.def = def; m.x, m.y, m.rx, m.ry = hx, hy, hx, hy
    G.monAt[Gen.idx(G.map, hx, hy)] = m
    m.stun, m.awake = 0, false
    p.x, p.y = hx + 4, hy; p.en = p.maxen
    Game.computeFOV()
    assert(G.vis[Gen.idx(G.map, hx, hy)], "hook target in sight")
  end
  p.bag = {}; p.weapon, p.dagger = nil, nil
  assert(Game.addItem(Game.newItem("hook")))
  local hook = Game.has("hook")
  place(D.monById.rat)
  assert(Game.grapple() and math.max(math.abs(m.x - p.x), math.abs(m.y - p.y)) == 1 and p.x == hx + 4, "hook drags a foe beside you")
  assert(m.awake and m.stun == 0 and hook.dur == D.items.hook.dur - 1 and p.en == p.maxen - 1, "hooked foe is woken and loses its turn; 1 energy, 1 wear")
  assert(not Game.grapple() and hook.dur == D.items.hook.dur - 1, "no hook throw at a foe already in reach")
  place(D.monById.ogre)
  assert(Game.grapple() and m.x == hx and m.y == hy and math.max(math.abs(m.x - p.x), math.abs(m.y - p.y)) == 1, "a heavy foe pulls you to it")
  place(D.monById.rat); hook.dur = 1
  assert(Game.useItem(hook) and not Game.has("hook"), "the hook is used from the bag and its rope snaps at 0")
  -- DELVER'S PACK: +4 slots, no slot of its own, one per run, only from good rolls
  G = Game.newRun(save, 1, "warrior"); p = G.p; G.depth = 5
  local cap, n = Game.bagCap(), #p.bag
  local found = false
  for _ = 1, 3000 do
    assert(Game.rollLoot().id ~= "pack", "the pack never turns up in a normal roll")
    if Game.rollLoot(true).id == "pack" then found = true end
  end
  assert(found, "the pack turns up in good rolls")
  assert(Game.addItem(Game.newItem("pack")) and p.pack and #p.bag == n and Game.bagCap() == cap + Game.PACK_SLOTS, "pack adds 4 slots, uses none")
  for _ = 1, 3000 do assert(Game.rollLoot(true).id ~= "pack", "one pack per run") end
  local oldPack = save.legacy.pack
  save.legacy.pack = 3; assert(Game.bagCap() == 20, "max bag is 20 with Packrat 3 and the pack"); save.legacy.pack = oldPack
  -- kill cams: every weapon's strike composes with all three styles, and the
  -- director's tracks are well formed (cine.lua never touches game state)
  local kc = require("cine").selfCheck()
  assert(kc >= 8 * 3 * 2, "kill cam variants")
  print("SELFTEST OK", "menus", menus, "killcams", kc)
end
