-- Headless logic smoke test: GD_LOGIC=1 love .
local D = require "data"
local Game = require "game"
local Gen = require "gen"
local R = require "render"
return function(save)
  local menus = 0
  -- the stub "clicks" the first row; a menu that reopens itself (the Pedlar with a full bag) stops after a few
  local depth = 0
  Game.ui.menu = function(m)
    menus = menus + 1; for _, it in ipairs(m.items) do assert(it.label) end
    if depth < 3 then depth = depth + 1; m.items[1].act(); depth = depth - 1 end
  end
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
        if step % 7 == 0 then Game.fire(); if Game.aiming() then Game.aimFire() end elseif step % 11 == 0 then Game.wait() if G.depth ~= depth then break end else Game.act(dx, dy) end
        if G.level ~= level then break end   -- the walk felled the boss and took the prize: onward
        Game.nearby()
      end
      G.level, G.won, G.cleared = level, nil, nil
    end
    for _, md in ipairs(D.monsters) do
      if (md.lv or 1) == level and not md.special then assert(seenMon[md.id], md.id .. " never spawned in level " .. level) end
    end
    -- every foe needs a stacked-glyph design, or it shows as a bare letter (the night Wolf did)
    for _, md in ipairs(D.monsters) do
      assert(R.STK.mon[md.id], md.id .. " has no stacked-glyph art in tools/glyph_designs.py")
    end
    -- the random walk can step onto the stairs, and logic mode never plays the climb out:
    -- drop it, or the boss fight is locked behind it
    require("cine").reset()
    Game.enter(#lv.depths)
    for _, m in ipairs(G.mons) do if m.def.ai == "boss" then p.x, p.y = m.x + 1, m.y end end
    Game.computeFOV()
    p.bag = { Game.newItem("axe") }; Game.useItem(p.bag[1])
    for _ = 1, 300 do
      -- stay beside the boss as it moves (a boss that steps away left the hero swinging at air)
      for _, m in ipairs(G.mons) do if m.def.ai == "boss" and not (p.x == m.x + 1 and p.y == m.y) then
        local o = G.monAt[Gen.idx(G.map, m.x + 1, m.y)]
        if o and o ~= m then   -- a summoned servant in the way: clear it off
          G.monAt[Gen.idx(G.map, o.x, o.y)] = nil
          for i, q in ipairs(G.mons) do if q == o then table.remove(G.mons, i) break end end
        end
        p.x, p.y = m.x + 1, m.y; Game.computeFOV()
      end end
      p.hp = p.maxhp; p.en = 5; G.dead = nil; Game.act(-1, 0); if G.won or G.level ~= level then break end
      local boss; for _, m in ipairs(G.mons) do if m.def.ai == "boss" then boss = m end end
      if not boss then -- walk onto the sunstone
        for i, it in pairs(G.items) do if it.id == D.monById[lv.boss].drop then
          local x, y = (i - 1) % G.map.w + 1, math.floor((i - 1) / G.map.w) + 1
          p.x, p.y = x - 1, y; Game.act(1, 0)
          break
        end end
        if G.won or G.level ~= level then break end
      end
    end
    if level < #D.levels then
      -- PROGRESSION: the prize offers the way on (the stubbed menu takes the first
      -- choice, Onward); the hero carries over into the next level, a tier tougher
      assert(G.level == level + 1 and not G.won and not G.cleared, "could not win level " .. level)
      assert(G.depth == 1 and Game.tier() == level, "onward from level " .. level .. ": a new land, a tier up " .. G.depth .. " " .. Game.tier())
      assert(G.p == p and p.weapon and p.weapon.id == "axe", "onward from level " .. level .. " keeps the hero and his gear")
    else
      assert(G.won, "could not win level " .. level)
    end
  end
  -- RHYTHM: the beat, the half and the quarters are in time (gold); a little outside
  -- a window is just off (grey); the dead ground between is off altogether (red)
  do
    local Rh = require "rhythm"
    for _, u in ipairs { 0, 0.1, 0.25, 0.5, 0.75, 0.95, 1 } do assert(Rh.gradeAt(u) == "gold", "in time at " .. u) end
    assert(Rh.gradeAt(0.18) == "grey" and Rh.gradeAt(0.31) == "grey" and Rh.gradeAt(0.6) == "grey", "just off")
    assert(Rh.gradeAt(0.36) == "red" and Rh.gradeAt(0.64) == "red", "off the beat")
  end
  -- CRITICALS: each weapon its own chance; every +1 adds to it, and so does the beat
  assert(Game.critChance(Game.newItem("dagger")) > Game.critChance(Game.newItem("maul")), "a dagger crits more often than a maul")
  do
    local s0, s2 = Game.newItem("sword"), Game.newItem("sword"); s2.plus = 2
    assert(Game.critChance(s2) == Game.critChance(s0) + 2 * Game.PLUS_CRIT, "+2 sharpens the critical chance")
    assert(Game.critChance(s0, true) == Game.critChance(s0) + Game.BEAT_CRIT, "the beat adds to it")
  end
  -- from here the checks count exact damage: no blow rolls a critical unless a check asks for one
  local realCrit = Game.critChance
  Game.critChance = function() return 0 end
  -- PROGRESSION: the same foe is tougher in a later level
  do
    local def = D.monById.goblin or D.monsters[1]
    G = Game.newRun(save, 1); local a = Game.spawnMon(def, 1, 1).hp
    G = Game.newRun(save, 5); local b = Game.spawnMon(def, 1, 1).hp
    assert(b > a and Game.tierDmg() == 2, "level V foes are tougher than level I's")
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
    m.affix, m.plus, m.hunter, m.echo = nil, 0, nil, nil   -- a plain foe: elite traits are tested on their own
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
  assert(#D.heroes == 5)
  -- every item and monster names a colour that exists (a nil one crashes the renderer)
  for id, d in pairs(D.items) do assert(type(d.col) == "table", "item " .. id .. " has no colour") end
  for _, d in ipairs(D.monsters) do assert(type(d.col) == "table", "monster " .. d.id .. " has no colour") end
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
  -- Amazon: +1 bow and 6 arrows; each arrow shot at a foe has a 90% chance to be recovered when it falls
  m = duel("amazon")
  assert(p.bow and p.bow.plus == 1 and Game.has("arrows").n == 6, "amazon kit: +1 bow, 6 arrows")
  Game.addItem(Game.newItem("arrows", 40))
  for _ = 1, 20 do Game.fire() end
  local stuck = m.arrows
  assert(stuck == 20, "arrows shot by the Amazon stay with the foe")
  -- count only what the kill adds: the map (unseeded here) may already have arrows lying about,
  -- and the foe's own loot can add more
  local lying = ground("arrows")
  Game.AMAZON_ARROW_RECOVER = 1; finish(m); Game.AMAZON_ARROW_RECOVER = 0.90
  assert(ground("arrows") - lying >= stuck, "Amazon recovers arrows from fallen foes (90% each)")
  -- Warrior: starts with a Sword (main weapon) and an equipped Dagger (projectile); throws daggers while keeping the Sword for close combat;
  -- picking up a dagger when none is equipped auto-equips it.
  m = duel("warrior")
  assert(p.weapon and p.weapon.id == "sword" and p.dagger and p.dagger.eq and Game.daggerCount() == 1 and p.maxMana == 0, "warrior kit: sword + dagger both equipped")
  assert(math.floor(D.items.dagger.dmg[1] * Game.THROW_MULT + 0.5) > D.items.bow.dmg[1]
     and math.floor(D.items.dagger.dmg[2] * Game.THROW_MULT + 0.5) > D.items.bow.dmg[2], "thrown dagger does more damage than an arrow")
  Game.fire()
  assert(p.weapon and p.weapon.id == "sword" and not p.dagger and Game.daggerCount() == 0 and m.stuck and #m.stuck == 1, "throwing dagger keeps sword equipped")
  finish(m)
  assert(ground("dagger") >= 1, "thrown daggers are always recovered (100% chance) on kill (the kill may also drop one)")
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
  assert(ground("dagger") >= 1, "solo thrown dagger recovered on kill (the kill may also drop one)")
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
  -- THE HOOK: sword + Silver Grapple, always in his off hand and never worn out. A throw
  -- stuns 2 turns; a foe dragged into reach takes a free critical from his sword
  m = duel("hook")
  assert(p.weapon and p.weapon.id == "sword" and p.grapple and p.grapple.id == "grapple" and p.grapple.eq
    and p.maxhp == 16 + 4 * (save.legacy.vigor or 0), "the hook kit: sword in hand, grapple always equipped")
  hx = nil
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
  assert(hx, "no open strip to test the grapple")
  local grap = p.grapple
  place(D.monById.rat); m.hp = 999
  local swordMin = (D.items.sword.dmg[1] + (p.weapon.plus or 0)) * 2
  assert(Game.fire() and math.max(math.abs(m.x - p.x), math.abs(m.y - p.y)) == 1, "the grapple (F) drags a foe beside him")
  assert(m.stun == Game.GRAPPLE_STUN - 1 and 999 - m.hp >= swordMin and p.en == p.maxen - 1,
    "stunned 2 turns (one already spent), struck for a free critical; 1 energy")
  assert(not grap.dur or grap.dur == D.items.grapple.dur, "the grapple never wears")
  place(D.monById.rat); m.hp = 999; p.en = 0
  assert(not Game.fire() and m.hp == 999, "too tired: no throw")
  place(D.monById.ogre); m.hp = 999
  assert(Game.grapple() and m.x == hx and m.y == hy and math.max(math.abs(m.x - p.x), math.abs(m.y - p.y)) == 1
    and 999 - m.hp >= swordMin and m.stun == 0, "a heavy foe: he is hauled over and lands a free critical as he arrives")
  assert(Game.dropItem(grap) == false and p.grapple == grap and Game.has("grapple"), "the grapple can't be dropped")
  local sh = Game.newItem("shield"); assert(Game.addItem(sh))
  assert(not Game.useItem(sh) and not p.shield and p.grapple == grap, "nothing else goes in his off hand")
  for _ = 1, 500 do assert(Game.rollLoot().id ~= "hook", "The Hook never finds a plain grappling hook") end
  R.clearShots()   -- the grapple's throws are still "in flight" (no frames pass here)
  do   -- clearing the shots clears where they were going to land
    R.shot(1, 1, 9, 9, "-", D.C.cream); R.clearShots()
    local n0 = #R.slain
    R.burst(9, 9, "g", D.C.lime, nil, { id = "goblin", rx = 9, ry = 9 })
    assert(#R.slain == n0, "no foe waits for a cleared shot")
  end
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
  -- BATCH 2 ITEMS ------------------------------------------------------------
  local function cheb(a, b, c, d) return math.max(math.abs(a - c), math.abs(b - d)) end
  local function strip(n)   -- an open row n tiles long, open above and below too
    for y = 3, G.map.h - 2 do for x = 3, G.map.w - n - 1 do
      local ok = true
      for k = 0, n - 1 do for dy = -1, 1 do
        local t = Gen.get(G.map, x + k, y + dy)
        if not (t == "floor" or t == "grass" or t == "rubble" or t == "beach") then ok = false end
      end end
      if ok then return x, y end
    end end
  end
  local function fresh(level, hero)   -- a run with no monsters, items or snares about
    G = Game.newRun(save, level or 1, hero or "warrior"); p = G.p
    G.mons, G.monAt, G.items = {}, {}, {}
    p.bag = {}; p.weapon, p.dagger, p.bow, p.shield, p.armor, p.wand, p.lantern = nil, nil, nil, nil, nil, nil, nil
    p.en, p.maxen = 9, 9
    local x, y = strip(7); assert(x, "no open strip")
    p.x, p.y, p.rx, p.ry = x + 6, y, x + 6, y
    return x, y
  end
  local function foe(id, x, y)
    local m = Game.spawnMon(D.monById[id], x, y); m.hp, m.maxhp, m.awake = 999, 999, true
    return m
  end
  local function equip(id) local it = Game.newItem(id); assert(Game.addItem(it)); Game.useItem(it); return it end
  -- Maul: knocks a foe 2 tiles back; a body in the way stops it (slam); lava sears; heavy foes don't budge
  local sx, sy = fresh()
  equip("maul"); assert(p.weapon and p.weapon.id == "maul")
  local m = foe("rat", sx + 5, sy); m.stun = 9; p.en = 9; Game.computeFOV()
  Game.act(-1, 0)
  assert(m.x == sx + 3 and m.y == sy, "maul knocks a foe back 2 tiles")
  local o = foe("rat", sx + 2, sy); o.stun = 9
  p.x = m.x + 1; p.en = 9; local hp0 = o.hp
  Game.act(-1, 0)
  assert(m.x == sx + 3 and o.hp == hp0 - Game.KNOCK_SLAM, "a body in the way: both slam, nobody moves")
  do   -- CRITICALS: only the blow itself can be one, never the slam that follows it
    local chance = Game.critChance
    Game.critChance = function() return 100 end
    p.en = 9; local m0, o0 = m.hp, o.hp
    Game.act(-1, 0)
    Game.critChance = chance
    assert(o.hp == o0 - Game.KNOCK_SLAM, "the slam on the body behind is never a critical")
    assert(m0 - m.hp >= 2 * D.items.maul.dmg[1] + Game.KNOCK_SLAM, "the blow itself is")
  end
  G.mons, G.monAt = {}, {}
  sx, sy = fresh(); equip("maul")
  Gen.set(G.map, sx + 3, sy, "lava")
  m = foe("rat", sx + 5, sy); m.stun = 9; p.en = 9; Game.computeFOV(); hp0 = m.hp
  Game.act(-1, 0)
  assert(m.x == sx + 3 and hp0 - m.hp >= D.items.maul.dmg[1] + 6 + G.depth, "knocked into lava, it sears")
  G.mons, G.monAt = {}, {}
  m = foe("ogre", sx + 5, sy); m.stun = 9; p.x = sx + 6; p.en = 9
  Game.act(-1, 0); assert(m.x == sx + 5, "an ogre doesn't budge")
  -- WEAPON ATTACKS: each melee weapon strikes its own shape
  do
    local chance, beat0, float0 = Game.critChance, Game.beat, Game.fx.float
    Game.critChance = function() return 0 end   -- no criticals: the counts below are exact
    local function hitsOn(m, f)   -- how many damage numbers rise over m while f runs
      local n = 0
      Game.fx.float = function(x, y, s, ...) if x == m.x and tonumber(s) then n = n + 1 end return float0(x, y, s, ...) end
      f(); Game.fx.float = float0
      return n
    end
    local function act(dx, dy) p.en = 9; Game.computeFOV(); Game.act(dx, dy) end
    -- Scythe: the square pressed and the two beside it; cuts a web in the arc; not behind
    sx, sy = fresh(); equip("scythe")
    local a, b, c = foe("rat", sx + 5, sy), foe("rat", sx + 5, sy + 1), foe("rat", sx + 6, sy - 1)
    Gen.set(G.map, sx + 5, sy - 1, "web")
    a.stun, b.stun, c.stun = 9, 9, 9
    act(-1, 0)
    assert(a.hp < 999 and b.hp < 999, "the scythe hits the square pressed and the one beside it")
    assert(c.hp == 999, "the scythe doesn't reach above the hero")
    assert(Gen.get(G.map, sx + 5, sy - 1) == "floor", "the scythe cuts a web in its arc")
    assert(p.x == sx + 6, "a scythe swing doesn't step")
    local d = Game.arcDirs(1, 1, 1)
    assert(#d == 3 and d[1][1] == 1 and d[1][2] == 0 and d[3][1] == 0 and d[3][2] == 1, "a diagonal arc is the corner and its two sides")
    assert(#Game.arcDirs(0, -1, Game.ARC_BEAT) == 5, "on the beat the arc is five squares")
    -- Mace: every hit stuns a turn; a heavy foe can't be stunned two turns running
    sx, sy = fresh(); equip("mace")
    m = foe("rat", sx + 5, sy)
    act(-1, 0); local s1 = m.lastStun
    assert(s1, "a mace hit always stuns")
    act(-1, 0); assert(m.lastStun and m.lastStun > s1, "and again on the next hit")
    G.mons, G.monAt = {}, {}
    m = foe("ogre", sx + 5, sy)
    act(-1, 0); s1 = m.lastStun
    act(-1, 0); assert(m.lastStun == s1, "an ogre isn't stunned two turns running")
    -- Dagger: two half-damage stabs on an aware foe, three on the beat, one sneak stab on a sleeper
    sx, sy = fresh(1, "amazon")   -- (the Warrior's daggers are for throwing)
    do local it = Game.newItem("dagger"); assert(Game.addItem(it)); if p.weapon ~= it then Game.useItem(it) end end
    assert(p.weapon and p.weapon.id == "dagger")
    m = foe("rat", sx + 5, sy); m.stun = 9
    assert(hitsOn(m, function() act(-1, 0) end) == Game.FLURRY, "a dagger stabs twice")
    Game.beat = function() return true end
    m.stun = 9
    assert(hitsOn(m, function() act(-1, 0) end) == Game.FLURRY_BEAT, "three stabs on the beat")
    Game.beat = beat0
    m.awake = false
    assert(hitsOn(m, function() act(-1, 0) end) == 1, "one sneak stab on a foe that hasn't noticed you")
    -- Spear set: wait, and the first foe to step up beside you takes a free thrust
    sx, sy = fresh(); equip("spear")
    m = foe("rat", sx + 4, sy)
    p.en = 9; Game.computeFOV(); Game.wait()
    assert(cheb(m.x, m.y, p.x, p.y) == 1 and m.hp < 999, "a set spear thrusts at the foe that steps up")
    assert(not p.setSpear, "the set lasts one turn")
    -- Rapier: lunge two squares (three on the beat), landing beside the foe
    sx, sy = fresh(); equip("rapier")
    m = foe("rat", sx + 4, sy); m.stun = 9
    act(-1, 0)
    assert(p.x == sx + 5 and m.hp < 999, "the rapier lunges in and strikes")
    G.mons, G.monAt = {}, {}
    p.x = sx + 6; m = foe("rat", sx + 3, sy); m.stun = 9
    act(-1, 0); assert(p.x == sx + 5 and m.hp == 999, "three squares off, off the beat: just a step")
    p.x = sx + 6
    Game.beat = function() return true end
    act(-1, 0); Game.beat = beat0
    assert(p.x == sx + 4 and m.hp < 999, "on the beat the lunge reaches three squares")
    -- Whip: two squares, over a gap, and slows the foe
    sx, sy = fresh(); equip("whip")
    Gen.set(G.map, sx + 5, sy, "lava")
    m = foe("rat", sx + 4, sy); m.stun = 9
    act(-1, 0)
    assert(p.x == sx + 6 and m.hp < 999, "the whip cracks over lava at a foe two squares off")
    assert((m.slowed or 0) >= 1, "and slows it")
    -- Flail: through Ironhide, and each hit in a row on one foe swings harder
    sx, sy = fresh(); equip("flail")
    m = foe("rat", sx + 5, sy); m.stun = 9; m.affix = { ironhide = true }
    act(-1, 0); assert(m.hp < 999 and not m.shrugged, "a flail goes through Ironhide")
    act(-1, 0); act(-1, 0)
    assert(p.flailRun == 2 * Game.MOMENTUM, "momentum builds hit by hit")
    local o2 = foe("rat", sx + 5, sy + 1); o2.stun = 9
    act(-1, 1); assert(p.flailRun == 0, "a new foe starts the swing over")
    -- Warpick: armoured foes, and a cracked wall in one blow
    sx, sy = fresh(); equip("warpick")
    assert(Game.armoured(foe("ogre", sx + 1, sy + 1)) and not Game.armoured(foe("rat", sx + 2, sy + 1)), "ogres are armoured, rats aren't")
    G.mons, G.monAt = {}, {}
    Gen.set(G.map, sx + 5, sy, "crack")
    act(-1, 0)
    assert(Gen.get(G.map, sx + 5, sy) == "rubble", "a warpick breaks a cracked wall in one blow")
    Game.critChance = chance
    -- chaos: every melee weapon, real floors full of foes, random moves, waits and on/off beats
    for _, id in ipairs({ "sword", "dagger", "axe", "spear", "maul", "mace", "scythe", "rapier", "flail", "whip", "warpick" }) do
      for _, lv in ipairs({ 1, 3 }) do
        G = Game.newRun(save, lv, "hook"); p = G.p
        local it = Game.newItem(id); Game.addItem(it); if p.weapon ~= it then Game.useItem(it) end
        for step = 1, 250 do
          p.hp, p.en, G.dead = p.maxhp, p.maxen, false
          Game.beat = (step % 3 == 0) and function() return true end or beat0
          if step % 7 == 0 then Game.wait() else Game.act(math.random(-1, 1), math.random(-1, 1)) end
          if G.aim then Game.aimCancel() end
        end
        Game.beat = beat0
      end
    end
    G.mons, G.monAt = {}, {}
  end
  -- MONK: bare fists hit FIST_DMG and knock the foe back a square (two on a critical or a
  -- First Strike); driven into something solid it takes FIST_SLAM (PALM_SLAM with the Iron
  -- Palm), as does a foe it hits. Readied steel fights as usual, and daggers don't jump to hand
  do
    local crit0 = Game.FIST_CRIT
    local function punch(hp0, m) p.en = 9; Game.computeFOV(); Game.act(-1, 0); return hp0 - m.hp end
    G.mons, G.monAt = {}, {}
    sx, sy = fresh(1, "monk")
    assert(Game.hero().fists and not p.weapon and Game.fists(), "the Monk starts bare-handed")
    Game.FIST_CRIT = 0
    m = foe("rat", sx + 5, sy); m.stun = 9
    local d = punch(m.hp, m)
    assert(m.x == sx + 4 and m.y == sy, "a punch knocks the foe back one square")
    assert(d >= Game.FIST_DMG[1] and d <= Game.FIST_DMG[2], "a punch rolls the Monk's fist damage")
    Game.FIST_CRIT = 100
    p.x = m.x + 1
    d = punch(m.hp, m)
    assert(m.x == sx + 2 and d >= 2 * Game.FIST_DMG[1], "a critical punch: double damage, two squares back")
    G.mons, G.monAt = {}, {}
    sx, sy = fresh(1, "monk"); Game.FIST_CRIT = 0
    Gen.set(G.map, sx + 3, sy, "wall")
    m = foe("rat", sx + 4, sy); m.stun = 0; m.stun = 9; p.x = sx + 5
    d = punch(m.hp, m)
    assert(m.x == sx + 4 and d >= Game.FIST_DMG[1] + Game.FIST_SLAM and d <= Game.FIST_DMG[2] + Game.FIST_SLAM, "punched into a wall: slam damage")
    Gen.set(G.map, sx + 3, sy, "floor")
    local o = foe("rat", sx + 3, sy); o.stun = 9; local ohp = o.hp
    punch(m.hp, m)
    assert(m.x == sx + 4 and o.hp == ohp - Game.FIST_SLAM, "punched into another foe: both slam")
    assert(Game.addItem(Game.newItem("ironpalm")) and Game.fistSlam() == Game.PALM_SLAM, "Iron Palm: harder slams")
    ohp = o.hp; punch(m.hp, m); assert(o.hp == ohp - Game.PALM_SLAM, "Iron Palm slam")
    G.mons, G.monAt = {}, {}
    sx, sy = fresh(1, "monk")
    m = foe("rat", sx + 5, sy); m.stun = 9; m.awake = false
    punch(m.hp, m); assert(m.x == sx + 3, "a First Strike counts as a critical: two squares back")
    assert(Game.addItem(Game.newItem("dagger")) and not p.weapon, "a dagger picked up stays in the bag")
    G.mons, G.monAt = {}, {}
    sx, sy = fresh(1, "monk"); equip("sword")
    m = foe("rat", sx + 5, sy); m.stun = 9
    punch(m.hp, m); assert(m.x == sx + 5 and not Game.fists(), "with a sword readied, no knock-back")
    m = foe("ogre", sx + 4, sy); m.stun = 9; G.mons, G.monAt = { m }, { [Gen.idx(G.map, m.x, m.y)] = m }
    p.weapon.eq = nil; p.weapon = nil
    punch(m.hp, m); assert(m.x == sx + 4, "an ogre doesn't budge for fists either")
    assert(Game.addItem(Game.newItem("crane")) and Game.fistCrit() == Game.CRANE_CRIT, "Crane Feather: more criticals")
    Game.FIST_CRIT = crit0
    G.mons, G.monAt = {}, {}
  end
  -- the context action (touch HOOK/THROW, controller X): a grappling hook in the bag,
  -- or the Warrior's daggers while his bow is readied; The Hook's grapple only for X
  do
    G.mons, G.monAt = {}, {}
    fresh(1, "warrior")
    p.bow = nil
    assert(Game.extraAction() == nil, "no hook, no bow: nothing for the extra button")
    local hk = Game.newItem("hook"); p.bag[#p.bag + 1] = hk
    local k, label = Game.extraAction()
    assert(k == "g" and label == "HOOK", "a grappling hook in the bag: HOOK")
    for i, it in ipairs(p.bag) do if it == hk then table.remove(p.bag, i) break end end
    local bow = Game.newItem("bow"); p.bag[#p.bag + 1] = bow; bow.eq = true; p.bow = bow
    assert(Game.extraAction() == nil, "a bow but no daggers: nothing")
    p.bag[#p.bag + 1] = Game.newItem("dagger")
    assert(Game.extraAction() == "t", "the Warrior with daggers and a readied bow: THROW")
    G.mons, G.monAt = {}, {}
    fresh(1, "hook")
    assert(Game.extraAction() == nil and Game.extraAction(true) == "g", "The Hook: FIRE throws his grapple; X still does")
    G.mons, G.monAt = {}, {}
  end
  -- the quick bar (controller D-pad + right bumper): the hero's own ranged weapon pinned
  -- first, then the other throwables; a pick stays while it has ammo, then falls back
  do
    G.mons, G.monAt = {}, {}
    local qx, qy = fresh(1, "warrior")
    local bow = Game.newItem("bow"); p.bag[#p.bag + 1] = bow; bow.eq = true; p.bow = bow
    p.bag[#p.bag + 1] = Game.newItem("arrows", 5)
    p.bag[#p.bag + 1] = Game.newItem("dagger")
    p.bag[#p.bag + 1] = Game.newItem("oil", 2)
    p.bag[#p.bag + 1] = Game.newItem("bolas", 1)
    local list, sel = Game.quickbar()
    local ids = {}
    for i, e in ipairs(list) do ids[i] = e.id end
    assert(table.concat(ids, ",") == "bow,dagger,oil,bolas" and list[1].primary and sel == 1,
      "quick bar: bow first and selected, then daggers, oil, bolas (got " .. table.concat(ids, ",") .. ")")
    Game.quickStep(-1)
    list, sel = Game.quickbar(); assert(list[sel].id == "bolas", "D-pad left wraps to the last slot")
    local m = foe("rat", qx + 3, qy); Game.computeFOV()
    Game.quickUse()
    assert((m.root or 0) > 0, "right bumper throws the picked bolas")
    list, sel = Game.quickbar(); assert(sel == 1 and list[1].id == "bow", "out of bolas: back to the bow")
    Game.quickStep(2)
    list, sel = Game.quickbar(); assert(list[sel].id == "oil", "D-pad right twice: oil")
    p.en = 9
    Game.quickUse(); assert(Game.aiming(), "the oil flask aims first")
    Game.aimFire()
    list, sel = Game.quickbar(); assert(list[sel].id == "oil" and list[sel].n == 1, "one flask left: oil stays picked")
    G.mons, G.monAt = {}, {}
    fresh(1, "monk")
    assert(#Game.quickbar() == 0, "nothing to throw: no quick bar")
    G.mons, G.monAt = {}, {}
  end
  -- Level up: the blast knocks every foe in sight one square back from the hero
  G.mons, G.monAt = {}, {}
  sx, sy = fresh()
  do
    p.x, p.rx = sx + 3, sx + 3
    local a, b = foe("rat", sx + 4, sy), foe("rat", sx + 2, sy)
    a.hp = 1; b.stun = 9
    p.xp = 40 * p.lv - 1; p.en = 9; Game.computeFOV()
    local lv0 = p.lv
    Game.act(1, 0)
    assert(p.lv == lv0 + 1 and not p.blast, "the kill levels the hero up, and the blast is spent")
    assert(b.x == sx + 1 and b.y == sy, "a level up knocks a foe in sight back one square")
  end
  G.mons, G.monAt = {}, {}
  -- Webs: walking into one holds you for a turn (the foes act twice) and tears it; a foe that walks
  -- into one is held for a turn too; the spiders that spin them are not
  sx, sy = fresh()
  do
    p.x, p.rx = sx, sx
    Gen.set(G.map, sx + 1, sy, "web")
    local far = foe("rat", sx + 6, sy)
    Game.computeFOV()
    Game.act(1, 0)
    assert(p.x == sx + 1 and Gen.get(G.map, sx + 1, sy) == "floor" and not p.webbed, "the hero walks into the web and it tears")
    assert(far.x == sx + 4, "caught in a web: the foes get two turns")
    G.mons, G.monAt = {}, {}
    sx, sy = fresh()
    p.x, p.rx = sx, sx
    Gen.set(G.map, sx + 4, sy, "web")
    local m = foe("rat", sx + 5, sy)
    Game.computeFOV()
    Game.wait()
    assert(m.x == sx + 4 and Gen.get(G.map, sx + 4, sy) == "floor", "a foe walks into the web and it tears")
    Game.wait()
    assert(m.x == sx + 4, "a foe caught in a web is held for one turn")
    Game.wait()
    assert(m.x == sx + 3, "then it comes on")
    G.mons, G.monAt = {}, {}
    sx, sy = fresh()
    p.x, p.rx = sx, sx
    Gen.set(G.map, sx + 4, sy, "web")
    local sp = foe("arach", sx + 5, sy)
    Game.computeFOV()
    Game.wait(); Game.wait()
    assert(sp.x == sx + 3 and Gen.get(G.map, sx + 4, sy) == "web", "a spider crosses its web freely and leaves it whole")
  end
  G.mons, G.monAt = {}, {}
  -- Doors: a foe never opens one, not even one roused by an alarm with the hero just beyond it
  sx, sy = fresh()
  do
    p.x, p.rx = sx, sx
    Gen.set(G.map, sx + 2, sy, "door")
    for dy = -1, 1, 2 do if Gen.get(G.map, sx + 2, sy + dy) ~= "wall" then Gen.set(G.map, sx + 2, sy + dy, "wall") end end
    local d = foe("rat", sx + 3, sy)
    Game.computeFOV()
    for _ = 1, Game.DOOR_HITS - 1 do G.alarm = true; Game.wait() end
    assert(Gen.get(G.map, sx + 2, sy) == "door", "a foe must not open a door, even on an alarm")
    assert(d.x ~= sx + 2 or d.y ~= sy, "a foe must not stand in a closed doorway")
    assert(d.bash and d.bash.n == Game.DOOR_HITS - 1, "a foe batters a shut door in its way")
    Game.wait()
    assert(Gen.get(G.map, sx + 2, sy) == "rubble", "five blows in a row and the door gives")
    Game.wait()
    assert(d.x == sx + 2 or d.x == sx + 1, "then the foe comes through")
  end
  G.mons, G.monAt = {}, {}
  -- the count is of blows in a row: a foe that turns aside starts over
  sx, sy = fresh()
  do
    Gen.set(G.map, sx + 2, sy, "door")
    local d = foe("rat", sx + 3, sy)
    d.acts = 10; d.bash = { i = Gen.idx(G.map, sx + 2, sy), n = 4, act = 8 }   -- the last blow was two actions ago
    d.acts = 11; Game.bashDoor(d, sx + 2, sy)
    assert(d.bash.n == 1 and Gen.get(G.map, sx + 2, sy) == "door", "blows only count in a row")
  end
  G.mons, G.monAt = {}, {}
  -- the hero closes a door: stand in the doorway, press action; step out either side, it stays shut
  sx, sy = fresh()
  do
    Gen.set(G.map, sx + 3, sy, "dooropen"); p.x, p.y = sx + 3, sy
    local t0 = G.turn
    Game.wait()
    assert(Gen.get(G.map, sx + 3, sy) == "door" and G.turn == t0 + 1, "action in a doorway shuts the door")
    Game.wait(true)
    assert(Gen.get(G.map, sx + 3, sy) == "door", "holding the button just waits")
    Game.act(-1, 0)
    assert(p.x == sx + 2 and Gen.get(G.map, sx + 3, sy) == "door", "step out one side: the door stays shut behind")
    Game.act(1, 0); assert(p.x == sx + 2 and Gen.get(G.map, sx + 3, sy) == "dooropen", "bumping opens it")
    Game.act(1, 0); Game.wait(); Game.act(1, 0)
    assert(p.x == sx + 4 and Gen.get(G.map, sx + 3, sy) == "door", "or out the other side")
  end
  G.mons, G.monAt = {}, {}
  -- Bolas: roots a foe in place for 3 turns; bosses snap the cords
  sx, sy = fresh()
  m = foe("rat", sx + 2, sy); Game.computeFOV()
  local b = Game.newItem("bolas", 2); assert(Game.addItem(b))
  assert(Game.useItem(b) and (m.root or 0) > 0, "bolas root")
  Game.wait(); Game.wait()
  assert(m.x == sx + 2 and m.y == sy, "a rooted foe stays put")
  for _ = 1, 3 do Game.wait() end
  assert(m.root == 0, "the cords come loose")
  -- Smoke Bomb: blocks sight; every chase ends at once, foes entering the cloud forget the
  -- hero, and only seeing them clear of the smoke (not noise) brings a foe back
  sx, sy = fresh()
  m = foe("rat", sx + 1, sy); Game.computeFOV()
  assert(G.vis[Gen.idx(G.map, m.x, m.y)] and m.awake, "foe in sight and chasing before the smoke")
  local sm = Game.newItem("smoke"); assert(Game.addItem(sm)); assert(Game.useItem(sm))
  assert(not G.vis[Gen.idx(G.map, m.x, m.y)], "smoke blocks sight")
  assert(not m.awake and m.forgot, "throwing the smoke ends the chase at once")
  for _ = 1, 2 do G.alarm = true; Game.wait() end
  assert(not m.awake, "an alarm can't call back a foe that lost the hero in smoke")
  local o = foe("rat", p.x - 2, sy)   -- an awake foe standing in the cloud
  Game.wait(); Game.wait()
  assert(not o.awake and o.forgot, "a foe in the cloud forgets the hero")
  for _ = 1, Game.SMOKE_TURNS do Game.wait() end
  assert(not next(G.smoke), "the smoke clears")
  local back = false
  for _ = 1, 4 do Game.wait(); if o.awake and not o.forgot then back = true break end end
  assert(back, "a forgotten foe takes up the chase again on seeing the hero once the smoke clears")
  -- Poison Bomb: the same cloud, but foes in it or walking in are poisoned; the hero isn't
  sx, sy = fresh()
  m = foe("rat", sx + 5, sy); Game.computeFOV()
  local pb = Game.newItem("poison"); assert(Game.addItem(pb)); assert(Game.useItem(pb))
  assert(next(G.smoke) and G.toxic[Gen.idx(G.map, m.x, m.y)] and (m.poison or 0) > 0, "a foe in the cloud is poisoned")
  assert(not m.awake and m.forgot, "and loses the hero, like a smoke bomb")
  hp0 = m.hp; Game.wait()
  assert(m.hp < hp0 and not m.awake and p.poison == 0, "poison stings each turn; the hero breathes it unharmed")
  local w2 = foe("rat", sx + 6, sy - 3); w2.poison = nil
  G.monAt[Gen.idx(G.map, w2.x, w2.y)] = nil; w2.x, w2.y = sx + 6, sy + 1; G.monAt[Gen.idx(G.map, w2.x, w2.y)] = w2
  Game.wait()
  assert((w2.poison or 0) > 0, "a foe wandering into the cloud is poisoned")
  for _ = 1, Game.SMOKE_TURNS + Game.POISON_TURNS + 1 do Game.wait() end
  assert(not next(G.toxic) and (m.poison or 0) == 0, "the cloud and the poison wear off")
  G.mons, G.monAt = {}, {}
  -- Oil flask: aimed. It waits on a target (left/right cycles), the four squares glow, action throws
  sx, sy = fresh()
  local a1, a2 = foe("rat", sx + 3, sy), foe("rat", sx + 1, sy)
  a1.hp, a2.hp = 50, 50
  Game.computeFOV()
  local oil = Game.newItem("oil", 2); assert(Game.addItem(oil))
  local t0 = G.turn
  assert(Game.useItem(oil) and Game.aiming() and G.turn == t0 and oil.n == 2, "using oil starts aiming; time stands still")
  assert(G.aim.list[1] == a1 and #G.aim.list == 2, "targets nearest first")
  local function check(tiles)
    assert(#tiles == 4, "four squares")
    for _, c in ipairs(tiles) do assert(not (c.x == p.x and c.y == p.y), "never on the hero") end
  end
  check(G.aim.tiles)
  Game.act(1, 0); assert(p.x == sx + 6 and Game.aiming(), "no moving while aiming")
  Game.aimStep(1); assert(G.aim.list[G.aim.sel] == a2); check(G.aim.tiles)
  Game.aimStep(1); assert(G.aim.list[G.aim.sel] == a1, "cycles round")
  local hit = {}; for _, c in ipairs(G.aim.tiles) do hit[c.x .. "," .. c.y] = true end
  assert(hit[a1.x .. "," .. a1.y], "the target is in the blast")
  local flam = Game.FLAMMABLE; Game.FLAMMABLE = {}   -- the flask's own blast only: no fire spreading through the grass
  assert(Game.aimFire() and not Game.aiming() and oil.n == 1 and G.turn == t0 + 1, "throwing takes the flask and the turn")
  Game.FLAMMABLE = flam
  assert(a1.hp < 50 and (hit[a2.x .. "," .. a2.y] and a2.hp < 50 or a2.hp == 50), "everything in the four squares burns, nothing else")
  Game.useItem(oil); Game.aimCancel(); assert(not Game.aiming() and oil.n == 1, "back puts it away")
  G.mons, G.monAt = {}, {}
  -- Aimed shots: two foes in range and F waits on the nearest (no charge spent, no time
  -- passes); up/down picks another, action fires at it, back lowers the weapon. One foe: it just fires
  sx, sy = fresh()
  local b1, b2 = foe("rat", sx + 3, sy), foe("rat", sx + 1, sy)
  b1.hp, b2.hp = 50, 50
  Game.computeFOV()
  local wand0, mana0, maxMana0 = p.wand, p.mana, p.maxMana
  p.wand, p.mana, p.maxMana = Game.newItem("wand"), 3, 3
  t0 = G.turn
  Game.fire()
  assert(Game.aiming() and G.aim.kind == "shot" and G.turn == t0 and p.mana == 3, "two in range: aiming, nothing spent, time stands still")
  assert(G.aim.list[1] == b1 and #G.aim.list == 2, "shot targets nearest first")
  Game.act(1, 0); assert(Game.aiming() and G.turn == t0, "no moving while aiming a shot")
  Game.aimStep(1); assert(G.aim.list[G.aim.sel] == b2, "down picks the next foe")
  Game.aimStep(-1); Game.aimStep(-1); assert(G.aim.list[G.aim.sel] == b2, "up cycles round")
  assert(Game.aimFire() and not Game.aiming() and b2.hp < 50 and b1.hp == 50 and p.mana == 2 and G.turn == t0 + 1, "the bolt flies at the chosen foe")
  Game.fire(); assert(Game.aiming()); Game.aimCancel(); assert(not Game.aiming() and p.mana == 2, "back lowers the wand")
  G.mons, G.monAt = {}, {}
  b1 = foe("rat", sx + 3, sy); b1.hp = 50
  Game.computeFOV()
  Game.fire(); assert(not Game.aiming() and b1.hp < 50 and p.mana == 1, "one foe in range: it simply fires")
  p.wand, p.mana, p.maxMana = wand0, mana0, maxMana0
  G.mons, G.monAt = {}, {}
  -- +1 / +2 weapons: the Pedlar stocks the hero's main weapon at +1 or +2 (a Wand for the Mage);
  -- a price you can't pay is red; a wand found lying about is never plain
  for _, hero in ipairs { "warrior", "mage", "amazon", "hook" } do
    sx, sy = fresh(1, hero)
    Gen.set(G.map, p.x - 1, p.y, "merchant")
    local shown
    local oldMenu = Game.ui.menu
    Game.ui.menu = function(mm) shown = mm end
    p.gold = 0
    Game.act(-1, 0)
    Game.ui.menu = oldMenu
    assert(shown and #shown.items == 6, "the Pedlar has six wares")
    local last = G.shops[Gen.idx(G.map, p.x - 1, p.y)][6]
    assert(last.it.id == D.heroById[hero].main and last.it.plus >= 1, hero .. ": the Pedlar stocks a +1 main weapon")
    assert(Game.itemName(last.it):find("%+" .. last.it.plus), "named with its plus")
    for k, row in ipairs(shown.items) do assert(row.rightCol == D.C.red, "no coins: every price is red") end
    p.gold = 99999; Game.act(-1, 0)
  end
  do
    local it = Game.newItem("wand"); it.plus = 2
    local it1 = Game.newItem("wand"); it1.plus = 1
    G.depth = 3
    assert(Game.price(it) > 3 * Game.price(it1), "a +2 costs a small fortune")
    sx, sy = fresh(1, "mage"); G.depth = 4
    local n2, nw = 0, 0
    for _ = 1, 4000 do
      local l = Game.rollLoot()
      if l.id == "wand" then nw = nw + 1; assert(l.plus >= 1, "found wands are +1 or better") end
      if Game.plussable(l.id) and l.plus == 2 then n2 = n2 + 1 end
    end
    assert(nw > 0, "the Mage finds wands")
    -- the wand's plus adds to the bolt
    local mm = duel("mage"); p.wand.plus = 2
    local hits = {}
    for _ = 1, 40 do p.mana = 1; local h = mm.hp; Game.fire(); hits[#hits + 1] = h - mm.hp end
    local lo = 99; for _, h in ipairs(hits) do lo = math.min(lo, h) end
    assert(lo >= D.items.wand.dmg[1] + 2, "a +2 wand hits for at least 2 more")
  end
  -- the Warrior's daggers stack in one slot; throwing takes one off the stack
  do
    G = Game.newRun(save, 1, "warrior"); p = G.p
    local dg = p.dagger
    assert(Game.addItem(Game.newItem("dagger")) and Game.addItem(Game.newItem("dagger")))
    local stacks = 0; for _, it in ipairs(p.bag) do if it.id == "dagger" then stacks = stacks + 1 end end
    assert(stacks == 1 and dg.n == 3 and Game.daggerCount() == 3, "daggers stack for the Warrior")
    local plus1 = Game.newItem("dagger"); plus1.plus = 1; assert(Game.addItem(plus1))
    stacks = 0; for _, it in ipairs(p.bag) do if it.id == "dagger" then stacks = stacks + 1 end end
    assert(stacks == 2, "a +1 dagger stacks apart")
    local mm = duel("warrior")
    assert(Game.addItem(Game.newItem("dagger", 2)) and p.dagger.n == 3)
    Game.fire()
    assert(p.dagger and p.dagger.n == 2 and p.dagger.eq and mm.stuck and #mm.stuck == 1 and mm.stuck[1] ~= p.dagger, "a throw takes one off the stack")
    p.dagger.dur = 1; local n0 = p.dagger.n
    p.weapon = p.dagger; Game.act(-1, 0)
    assert(p.dagger and p.dagger.n == n0 - 1 and p.dagger.dur == D.items.dagger.dur, "a worn-out dagger leaves the stack one shorter")
    G = Game.newRun(save, 1, "mage"); p = G.p
    assert(Game.addItem(Game.newItem("dagger")))
    stacks = 0; for _, it in ipairs(p.bag) do if it.id == "dagger" then stacks = stacks + 1 end end
    assert(stacks == 2, "only the Warrior's daggers stack")
  end
  -- a foe felled by an arrow stays standing until the arrow lands, then bursts
  do
    R.clearShots()   -- no arrows left in flight by the runs above (one near 9,9 delays that burst)
    local n0 = #R.slain
    R.shot(1, 1, 5, 1, "-", D.C.cream)
    R.burst(5, 1, "g", D.C.lime, nil, { id = "goblin", rx = 5, ry = 1 })
    local sl = R.slain[#R.slain]
    assert(#R.slain == n0 + 1 and sl.at > R.time, "a shot-down foe waits for the arrow")
    R.burst(9, 9, "g", D.C.lime, nil, { id = "goblin", rx = 9, ry = 9 })
    assert(#R.slain == n0 + 1, "a foe with no shot in flight bursts at once")
    R.clearShots(); table.remove(R.slain)
  end
  -- Hooded Lantern: +4 light open, -1 shut; shares the off hand; set down lit
  sx, sy = fresh()
  local base = Game.lightRadius()
  local lan = equip("lantern")
  assert(p.lantern == lan and Game.lightRadius() == base + Game.LANTERN_OPEN, "open lantern lights further")
  assert(Game.lightRadius(true) == base, "lantern-free radius ignores the lantern")
  assert(R.lanternTarget(G) < 1, "an open lantern pulls the camera back")
  assert(math.abs(R.lanternTarget(G) - (base + 1) / math.min(Game.SIGHT + 1, base + Game.LANTERN_OPEN + 1)) < 1e-6, "by the lit circle's growth")
  Game.useItem(lan); assert(lan.closed and Game.lightRadius() == base + Game.LANTERN_CLOSED, "shut lantern dims")
  assert(R.lanternTarget(G) == 1, "a shut lantern never zooms in or out")
  equip("shield"); assert(p.shield and not p.lantern and not lan.eq, "a shield takes the lantern's hand")
  Game.useItem(lan); assert(p.lantern == lan and not p.shield, "and back")
  Game.dropItem(lan); Game.computeFOV()
  assert(not p.lantern and not lan.closed and G.items[Gen.idx(G.map, p.x, p.y)] == lan, "set down, hood open")
  p.x = p.x - 4; Game.computeFOV(); assert((G.light[Gen.idx(G.map, p.x + 4, p.y)] or 0) > 0.8, "a lantern on the floor lights it")
  -- Pickaxe: use it, move into a wall: rubble, 2 energy, 1 wear
  sx, sy = fresh()
  local wx, wy, fx, fy
  for y = 3, G.map.h - 2 do for x = 3, G.map.w - 2 do
    if not wx and Gen.get(G.map, x, y) == "wall" and Gen.get(G.map, x + 1, y) == "floor" then wx, wy, fx, fy = x, y, x + 1, y end
  end end
  if wx then
    p.x, p.y = fx, fy; p.en = 9
    Game.act(-1, 0); assert(Gen.get(G.map, wx, wy) == "wall" and p.x == fx, "no digging without the pick")
    local pk = Game.newItem("pick"); assert(Game.addItem(pk)); assert(Game.useItem(pk))
    Game.act(-1, 0)
    assert(Gen.get(G.map, wx, wy) == "rubble" and pk.dur == D.items.pick.dur - 1 and p.en == 9 - Game.DIG_EN, "pickaxe digs a wall")
  end
  -- Snare Kit: disarm a spotted trap into a snare; set it; it springs on a foe; an alarm snare lures
  sx, sy = fresh()
  Gen.set(G.map, sx + 5, sy, "trap"); G.trapSeen[Gen.idx(G.map, sx + 5, sy)] = true
  local kit = Game.newItem("snarekit"); assert(Game.addItem(kit))
  local oldD = Game.SNARE_DISARM; Game.SNARE_DISARM = 1
  Game.act(-1, 0); Game.SNARE_DISARM = oldD
  assert(Gen.get(G.map, sx + 5, sy) == "floor" and p.x == sx + 6 and kit.dur == D.items.snarekit.dur - 1, "trap disarmed in place")
  local got; for _, it in ipairs(p.bag) do if it.id:sub(1, 6) == "snare_" then got = it end end
  assert(got, "the trap is kept as a snare")
  local sp = Game.newItem("snare_spike"); assert(Game.addItem(sp))
  m = foe("rat", sx + 3, sy); m.awake = false; Game.computeFOV()
  assert(Game.useItem(sp))
  local si; for i, k in pairs(G.snares) do if k == "spike" then si = i end end
  assert(si, "a spike snare is set")
  hp0 = m.hp; Game.springSnare(m, si); assert(m.hp < hp0 and not G.snares[si], "it springs on a foe")
  G.monAt[Gen.idx(G.map, m.x, m.y)] = nil; m.x, m.y, m.awake = sx, sy, false; G.monAt[Gen.idx(G.map, m.x, m.y)] = m
  local al = Game.newItem("snare_alarm"); assert(Game.addItem(al)); assert(Game.useItem(al))
  assert(G.lure and m.awake and m.lured, "an alarm snare rings and lures")
  -- Grave Salt: wraiths can't cross the ring
  sx, sy = fresh()
  m = foe("wraith", sx + 2, sy); m.hp = 999; Game.computeFOV()
  local salt = Game.newItem("salt"); assert(Game.addItem(salt)); assert(Game.useItem(salt) and G.salt)
  local sxc, syc = G.salt.x, G.salt.y
  -- the wraith starts inside the ring? push it out first
  G.monAt[Gen.idx(G.map, m.x, m.y)] = nil; m.x = sxc - 4; G.monAt[Gen.idx(G.map, m.x, m.y)] = m
  for _ = 1, 6 do p.hp = p.maxhp; Game.wait(); assert(cheb(m.x, m.y, sxc, syc) > Game.SALT_R, "a wraith can't cross the salt") end
  -- Bronze Mirror (Level II): braced, a shot goes back to the shooter; level-locked loot
  sx, sy = fresh(2)
  equip("mirror"); assert(p.shield and p.shield.id == "mirror")
  m = foe("cobra", sx + 3, sy); hp0, p.hp = m.hp, p.maxhp
  p.brace = true; Game.hurt(5, "test", nil, m)
  assert(p.hp == p.maxhp and m.hp == hp0 - 5, "the braced mirror reflects a shot")
  G.depth = 6; local seenL2 = {}
  for _ = 1, 3000 do local it = Game.rollLoot(true); seenL2[it.id] = true end
  assert(seenL2.mirror and seenL2.ankh, "level II rolls the mirror and the ankh")
  fresh(1); G.depth = 6
  for _ = 1, 3000 do local id = Game.rollLoot(true).id; assert(id ~= "mirror" and id ~= "ankh", "level I never rolls level II items") end
  -- Ankh: survives one killing blow at 1 HP, then crumbles
  fresh(2)
  assert(Game.addItem(Game.newItem("ankh")))
  p.hp = 3; Game.hurt(99, "test", true)
  assert(p.hp == 1 and not G.dead and not Game.has("ankh"), "the Ankh takes a killing blow")
  Game.hurt(99, "test", true); assert(G.dead, "but only one")
  -- NEW MECHANICS (docs/gameplay-systems.md section 11) ---------------------
  local function at(x, y) return Gen.get(G.map, x, y) end
  local function put(x, y, t) Gen.set(G.map, x, y, t) end
  local function under(m) return G.monAt[Gen.idx(G.map, m.x, m.y)] == m end
  -- FURY: five landed blows send the Warrior Berserk: free strikes, +2 damage, no brace; it fades
  sx, sy = fresh(1, "warrior")
  equip("sword")
  m = foe("rat", sx + 5, sy); m.stun = 99; Game.computeFOV()
  for k = 1, Game.FURY_MAX - 1 do Game.act(-1, 0); assert(p.fury == k and not Game.berserk(), "a pip of Fury per blow") end
  Game.act(-1, 0)
  assert(Game.berserk() and p.berserk == Game.BERSERK_TURNS and p.fury == 0, "a full bar: Berserk")
  p.en = 0; hp0 = m.hp; Game.act(-1, 0)
  assert(p.en == 0 and hp0 - m.hp >= D.items.sword.dmg[1] + Game.BERSERK_DMG, "berserk blows cost nothing and hit harder")
  equip("shield"); Game.wait(); assert(not p.brace, "no bracing while berserk")
  for _ = 1, Game.BERSERK_TURNS do Game.wait() end
  assert(not Game.berserk(), "berserk fades")
  p.fury, p.furyIdle = 3, 0
  for _ = 1, Game.FURY_DECAY do Game.wait() end
  assert(p.fury == 2, "a pip fades for every few turns out of the fight")
  -- Bandolier: a dagger thrown while Berserk pins the foe
  assert(Game.addItem(Game.newItem("bandolier")) and Game.addItem(Game.newItem("dagger", 3)))
  m.stun = 0; m.hp = 999
  G.monAt[Gen.idx(G.map, m.x, m.y)] = nil; m.x = p.x - 4; G.monAt[Gen.idx(G.map, m.x, m.y)] = m; m.stun = 99
  Game.computeFOV(); p.berserk, p.en = 2, 5
  Game.throw(); assert((m.root or 0) >= 1, "the Bandolier pins")
  sx, sy = fresh(1, "mage"); equip("dagger")
  m = foe("rat", sx + 5, sy); m.stun = 99; Game.computeFOV()
  for _ = 1, 6 do Game.act(-1, 0) end
  assert(p.fury == 0 and not Game.berserk(), "only the Warrior has Fury")

  -- FIRE: it spreads through grass, burns it to ash, burns foes and the hero; water puts it out
  sx, sy = fresh()
  local fl = Game.FLAMMABLE.grass; Game.FLAMMABLE.grass = 1
  put(sx, sy, "grass"); put(sx + 1, sy, "grass")
  assert(Game.ignite(sx, sy) and Game.burningAt(sx, sy), "grass catches")
  assert(not Game.ignite(sx, sy - 99), "nothing off the map")
  Game.wait()
  assert(Game.burningAt(sx + 1, sy), "fire spreads to grass")
  for _ = 1, Game.FIRE_TURNS do Game.wait() end
  assert(at(sx, sy) == "ash", "burnt grass is ash")
  Game.FLAMMABLE.grass = fl
  G.fire = {}
  m = foe("rat", sx + 2, sy); m.stun = 99; hp0 = m.hp
  G.fire[Gen.idx(G.map, m.x, m.y)] = 3
  Game.wait(); assert(m.hp < hp0 and (m.burn or 0) > 0, "a foe in the flames burns")
  G.fire = {}
  local ix = Gen.idx(G.map, p.x, p.y)
  G.fire[ix] = 3; p.wet = 0; hp0 = p.hp
  Game.wait(); assert(p.hp < hp0 and p.burn == Game.BURN_TURNS, "the hero catches fire")
  G.fire = {}; put(p.x, p.y, "water")
  Game.wait(); assert(p.burn == 0 and p.wet == Game.WET_TURNS, "water puts it out")
  G.fire[ix] = 3; hp0 = p.burn
  -- oil sets its squares alight
  put(p.x, p.y, "grass")
  m = foe("rat", sx + 2, sy); Game.computeFOV()
  local oil2 = Game.newItem("oil", 1); assert(Game.addItem(oil2))
  G.fire = {}
  assert(Game.useItem(oil2) and Game.aimFire())
  local lit = false; for _ in pairs(G.fire) do lit = true end
  assert(lit, "oil leaves its squares burning")

  -- ELITE AFFIXES
  sx, sy = fresh()
  m = foe("rat", sx + 5, sy); m.stun = 99; m.affix = {}
  Game.rollAffixes(m, 2); local na = 0; for _ in pairs(m.affix) do na = na + 1 end
  assert(na == 2 and Game.monName(m) ~= m.def.name, "two named traits at +2")
  m.affix = { ironhide = true }; hp0 = m.hp
  Game.act(-1, 0); assert(m.hp == hp0, "Ironhide shrugs off the first blow")
  Game.act(-1, 0); assert(m.hp < hp0, "but not the next")
  m.affix = { vampiric = true }; m.stun = 0; m.hp = 500
  for _ = 1, 10 do p.hp = p.maxhp; Game.wait(); if p.hp < p.maxhp then break end end
  assert(m.hp > 500, "Vampiric heals on a hit")
  m.affix = { thieving = true }; p.gold = 100
  for _ = 1, 10 do p.hp = p.maxhp; Game.wait(); if p.gold < 100 then break end end
  assert(p.gold < 100 and m.loot == 100 - p.gold and m.flee, "Thieving steals and runs")
  local loot = m.loot
  G.monAt[Gen.idx(G.map, m.x, m.y)] = nil; m.x, m.y = p.x - 1, p.y; G.monAt[Gen.idx(G.map, m.x, m.y)] = m
  m.hp, m.stun, m.flee = 1, 99, nil
  local g0 = ground("gold"); Game.act(-1, 0)
  assert(ground("gold") - g0 >= math.floor(loot * Game.THIEF_BACK), "kill the thief: coins back with interest")
  m = foe("rat", p.x - 1, p.y); m.affix = { splitting = true }; m.hp, m.stun = 1, 99
  Game.act(-1, 0)
  local kids = 0; for _, o in ipairs(G.mons) do if o.def.id == "rat" then kids = kids + 1 end end
  assert(kids == 2, "Splitting: two halves")
  sx, sy = fresh(1, "amazon")
  equip("bow"); assert(Game.addItem(Game.newItem("arrows", 30)))
  m = foe("rat", sx, sy); m.affix = { warded = true }; m.stun = 99; Game.computeFOV()
  for _ = 1, 10 do Game.fire(); if m.hp < 999 then break end end
  assert(m.hp < 999 and 999 - m.hp <= math.ceil(D.items.bow.dmg[2] / 2) + 1, "Warded halves shots")
  sx, sy = fresh()
  m = foe("rat", sx, sy); m.affix = { swift = true }; Game.computeFOV()
  Game.wait(); assert(m.x == sx + 2, "Swift moves twice")
  m.affix = { burning = true }; local ox = m.x
  Game.wait(); assert(Game.burningAt(ox, sy) or Game.burningAt(ox + 1, sy), "Burning leaves fire behind")

  -- OMENS: none on the first floor; each one changes its floor
  G = Game.newRun(save, 1); p = G.p
  Game.forceOmen = "fever"; Game.enter(1); assert(not G.omen, "no omen on depth 1")
  Game.enter(2); assert(G.omen and G.omen.id == "fever" and Game.goldMul() == 2, "Gold Fever")
  Game.forceOmen = "pedlar"; Game.enter(3)
  local shop = false; for _, t in ipairs(G.map.t) do if t == "merchant" then shop = true end end
  local it = Game.newItem("sword"); local cheap = Game.price(it)
  Game.forceOmen = "blackout"; Game.enter(3)
  for _, t in ipairs(G.map.t) do assert(t ~= "torch" and t ~= "brazier", "Blackout: no torch burns") end
  assert(shop and cheap < Game.price(it), "Quiet Pedlar: one is here, and cheaper")
  Game.forceOmen = "hunted"; Game.enter(3)
  local hunter; for _, o in ipairs(G.mons) do if o.hunter then hunter = o end end
  assert(hunter and hunter.awake and hunter.plus == 2, "Hunted: an awake +2 hunter")
  Game.forceOmen = "overgrown"; Game.enter(4)
  local webs = 0; for _, t in ipairs(G.map.t) do if t == "web" then webs = webs + 1 end end
  assert(G.omen.id == "overgrown" and webs > 10, "Overgrown: webs everywhere")
  Game.forceOmen = "restless"
  local rc
  for _ = 1, 20 do
    Game.enter(4)
    for y = 2, G.map.h - 1 do for x = 2, G.map.w - 1 do
      if not rc and at(x, y) == "coffin" and at(x, y + 1) == "floor" then rc = { x = x, y = y } end   -- plain floor to stand on: waiting on a stair, a door or a campfire does something else
    end end
    if rc then break end
  end
  assert(rc, "a crypt with a coffin")
  G.mons, G.monAt = {}, {}
  p.x, p.y = rc.x, rc.y + 1   -- right beside it, so nothing can stand in the line of sight
  Game.computeFOV(); Game.wait()
  assert(G.used[Gen.idx(G.map, rc.x, rc.y)], "Restless Dead: coffins open by themselves")
  Game.forceOmen = nil

  -- DARK ALTARS: a boon and a curse
  sx, sy = fresh()
  equip("sword"); put(p.x - 1, p.y, "altar")
  Game.act(-1, 0)
  local took; for id in pairs(p.curses) do took = id end
  assert(took, "an altar bargain is struck")
  Game.act(-1, 0); local n2 = 0; for _ in pairs(p.curses) do n2 = n2 + 1 end
  assert(n2 == 1, "an altar gives one bargain")
  p.curses = {}
  local hp1, pl = p.maxhp, p.weapon.plus
  Game.bargain("blood"); assert(p.weapon.plus == pl + Game.BLOOD_PLUS and p.maxhp == hp1 - Game.BLOOD_HP, "Blood for Steel")
  local en1 = p.maxen; Game.bargain("hollow"); assert(p.maxen == en1 + Game.HOLLOW_EN, "Hollow Belly")
  local h0 = p.hunger; Game.wait(); assert(math.abs(p.hunger - h0 - Game.HOLLOW_HUNGER) < 1e-6, "and a hollow belly")
  Game.bargain("glass"); hp0 = p.hp; Game.hurt(4, "test", true); assert(hp0 - p.hp == 6, "Glass Heart")
  local pr = Game.price(it); Game.bargain("tongue"); assert(Game.price(it) < pr, "Gilded Tongue")
  Game.bargain("eyes"); Game.enter(2)
  for _, o in ipairs(G.mons) do assert(o.awake, "Eyes of the Deep: every foe awake") end

  -- SECRET ROOMS: a cracked wall hides a room; three blows break it; the tablet hints at it
  G = Game.newRun(save, 1); p = G.p
  local sec
  for _ = 1, 40 do Game.enter(2); if G.map.secret then sec = G.map.secret break end end
  assert(sec, "a secret room turns up")
  assert(at(sec.x, sec.y) == "crack" and Gen.opaque.crack and not Gen.walk.crack, "a cracked wall")
  local dd = Gen.bfs(G.map, G.map.start.x, G.map.start.y)
  assert(not dd[Gen.idx(G.map, sec.cells[1].x, sec.cells[1].y)], "the room can't be walked into")
  assert(Game.secretHint(G.map.start.x, G.map.start.y) ~= "", "the tablet hints")
  for _, d in ipairs { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
    if at(sec.x + d[1], sec.y + d[2]) == "floor" then p.x, p.y = sec.x + d[1], sec.y + d[2] end
  end
  G.mons, G.monAt = {}, {}
  for _ = 1, Game.CRACK_HITS do p.hp = p.maxhp; Game.act(sec.x - p.x, sec.y - p.y) end
  assert(at(sec.x, sec.y) == "rubble" and sec.found and Game.secretHint(1, 1) == "", "the wall gives way")
  dd = Gen.bfs(G.map, p.x, p.y)
  assert(dd[Gen.idx(G.map, sec.cells[1].x, sec.cells[1].y)], "now the room is open")
  if sec.kind == "hoard" then
    local c = sec.cells[5]; p.bag = {}
    p.x, p.y = c.x, c.y - 1
    if not Gen.walk[at(p.x, p.y)] then p.x, p.y = c.x - 1, c.y end
    Game.act(c.x - p.x, c.y - p.y)
    assert(at(c.x, c.y) == "floor", "a hoard opens with no key")
  end

  -- SEALED VAULTS: the plinth seals the gates; three waves; then the prize
  local function vaultFloor()
    for _ = 1, 60 do G = Game.newRun(save, 1); p = G.p; Game.enter(3); if G.vault then return G.vault end end
  end
  local v = vaultFloor(); assert(v, "a sealed vault turns up")
  G.mons, G.monAt = {}, {}
  local prize = G.items[Gen.idx(G.map, v.px, v.py)]; assert(prize, "a prize on the plinth")
  local function stepOn()
    for _, d in ipairs { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { -1, -1 }, { 1, -1 }, { -1, 1 } } do
      local x, y = v.px + d[1], v.py + d[2]
      if Gen.walk[at(x, y)] and not G.monAt[Gen.idx(G.map, x, y)] then p.x, p.y = x, y; Game.computeFOV(); Game.act(-d[1], -d[2]) return end
    end
  end
  p.hp, p.maxhp = 999, 999
  stepOn()
  assert(v.state == "trial" and at(v.gates[1].x, v.gates[1].y) == "vsealed", "the gates slam shut")
  assert(G.items[Gen.idx(G.map, v.px, v.py)] == prize, "the prize waits")
  for wave = 1, Game.VAULT_WAVES do
    local n = 0
    for k = #G.mons, 1, -1 do local o = G.mons[k]; if o.vault then n = n + 1; G.monAt[Gen.idx(G.map, o.x, o.y)] = nil; table.remove(G.mons, k) end end
    assert(n > 0 and v.wave == wave, "wave " .. wave)
    p.hp = 999; Game.wait()
  end
  assert(v.state == "won" and at(v.gates[1].x, v.gates[1].y) == "vgate", "the vault yields")
  p.bag = {}; Game.wait(); assert(not G.items[Gen.idx(G.map, v.px, v.py)], "the prize is yours")
  v = vaultFloor(); G.mons, G.monAt = {}, {}; p.hp, p.maxhp = 999, 999
  stepOn(); assert(v.state == "trial")
  p.x, p.y = G.map.start.x, G.map.start.y; Game.wait()
  assert(v.state == "lost" and not G.items[Gen.idx(G.map, v.px, v.py)] and at(v.gates[1].x, v.gates[1].y) == "vgate", "flee the vault: the prize crumbles")

  -- ECHOES OF THE FALLEN: a death leaves a grave and a Revenant with your best gear
  local esave = { legacy = {}, codex = {}, scores = {}, embers = 0 }
  G = Game.newRun(esave, 1, "mage"); p = G.p; Game.enter(3)
  local best = Game.newItem("sword"); best.plus = 2; assert(Game.addItem(best))
  p.gold = 100; Game.hurt(999, "test", true)
  local e = esave.echo and esave.echo[1]
  assert(G.dead and e and e.depth == 3 and e.hero == "mage" and e.item.id == "sword" and e.item.plus == 2 and e.gold == 25, "a death is remembered")
  G = Game.newRun(esave, 1, "warrior"); p = G.p; Game.enter(3)
  local rev; for _, o in ipairs(G.mons) do if o.echo then rev = o end end
  assert(rev and rev.def.id == "revenant" and rev.def.ai == "ranged" and G.grave and at(G.grave.x, G.grave.y) == "grave", "a grave and the Fallen Mage")
  assert(Game.monArt(rev) == "fallen_mage" and R.STK.mon[Game.monArt(rev)], "the Fallen Mage wears her own design")
  for _, h in ipairs(D.heroes) do assert(R.STK.mon["fallen_" .. h.id], "no Fallen " .. h.name .. " design") end
  G.mons, G.monAt = { rev }, { [Gen.idx(G.map, rev.x, rev.y)] = rev }
  for dy = -1, 1 do for dx = -1, 1 do
    if (dx ~= 0 or dy ~= 0) and Gen.walk[at(rev.x + dx, rev.y + dy)] and at(rev.x + dx, rev.y + dy) ~= "grave" then p.x, p.y = rev.x + dx, rev.y + dy end
  end end
  rev.hp, rev.stun = 1, 99; G.items = {}; Game.computeFOV()
  Game.act(rev.x - p.x, rev.y - p.y)
  local back; for _, o in pairs(G.items) do if o.id == "sword" and o.plus == 2 then back = o end end
  assert(back and not esave.echo[1] and ground("gold") >= 25, "the Revenant gives back your gear")

  -- NIGHT & CAMPFIRES: a pack hunts at night and loses you in water; the undead are slow by day;
  -- a campfire rests you to dusk or dawn for one Food
  sx, sy = fresh()
  G.turn = math.ceil((22 - Game.START_HOUR) * Game.TURNS_PER_HALF_DAY / 12)
  assert(Game.night(), "22:00 is night")
  Game.wait()
  local pack = 0; for _, o in ipairs(G.mons) do if o.pack then pack = pack + 1 end end
  assert(pack >= 1, "the night pack comes")
  local packNow = pack
  Game.wait(); pack = 0; for _, o in ipairs(G.mons) do if o.pack then pack = pack + 1 end end
  assert(pack == packNow, "one pack a night")
  for _, o in ipairs(G.mons) do if o.pack and cheb(o.x, o.y, p.x, p.y) <= 1 then G.monAt[Gen.idx(G.map, o.x, o.y)] = nil; o.x = o.x + 30 end end
  put(p.x, p.y, "water"); Game.wait()
  for _, o in ipairs(G.mons) do if o.pack and cheb(o.x, o.y, p.x, p.y) > 1 then assert(not o.awake and o.forgot, "water breaks the trail") end end
  sx, sy = fresh(); G.turn = 0; assert(Game.sunlit())
  m = foe("skel", sx + 2, sy); Game.computeFOV()
  Game.wait(); Game.wait()
  assert(m.x == sx + 3, "the undead are sluggish by day")
  sx, sy = fresh(); G.turn = 0
  put(p.x, p.y, "camp"); assert(Game.addItem(Game.newItem("food", 1)))
  local amb = Game.CAMP_AMBUSH; Game.CAMP_AMBUSH = 0
  p.hp = 1; local t1 = G.turn
  Game.wait()
  assert(p.hp == p.maxhp and not Game.has("food") and G.turn > t1 + 80 and Game.clock() >= 19, "camp until dusk: rested")
  assert(not Game.camp(), "one rest per fire")
  sx, sy = fresh(); G.turn = 0; put(p.x, p.y, "camp"); assert(Game.addItem(Game.newItem("food", 1)))
  Game.CAMP_AMBUSH = 1; Game.camp(); Game.CAMP_AMBUSH = amb
  pack = 0; for _, o in ipairs(G.mons) do if o.pack then pack = pack + 1 end end
  assert(pack >= 1, "an ambush at the fire")

  -- BOULDERS: shove one a tile; it crushes a foe, fills water, won't go through walls
  sx, sy = fresh()
  local bx = p.x - 1
  put(bx, sy, "rock"); put(bx - 1, sy, "grass"); local e0 = p.en
  Game.act(-1, 0)
  assert(at(bx - 1, sy) == "rock" and Gen.walk[at(bx, sy)] and p.x == bx + 1 and p.en == e0 - Game.PUSH_EN, "a shove rolls it a tile")
  p.x = bx
  m = foe("rat", bx - 2, sy); m.stun = 99; hp0 = m.hp
  Game.act(-1, 0)
  assert(m.hp == hp0 - Game.CRUSH - G.depth and at(bx - 1, sy) == "rock", "it crushes a foe")
  G.monAt[Gen.idx(G.map, m.x, m.y)] = nil; G.mons = {}
  put(bx - 2, sy, "water")
  Game.act(-1, 0)
  assert(at(bx - 2, sy) == "floor" and Gen.walk[at(bx - 1, sy)], "it fills a pool")
  put(bx - 1, sy, "rock"); put(bx - 2, sy, "wall"); local t2 = G.turn
  Game.act(-1, 0); assert(G.turn == t2 and at(bx - 1, sy) == "rock", "a wall stops it, no turn spent")

  -- RELICS for The Hook and the Amazon
  sx, sy = fresh(1, "hook")
  assert(Game.hookRange() == Game.HOOK_RANGE)
  assert(Game.addItem(Game.newItem("barbline")) and Game.hookRange() == Game.BARB_RANGE, "the Barbed Line reaches further")
  sx, sy = fresh(1, "amazon"); equip("bow"); assert(Game.addItem(Game.newItem("arrows", 40)) and Game.addItem(Game.newItem("huntknife")))
  m = foe("rat", sx, sy); m.stun = 99; Game.computeFOV()
  local hits = 0
  for _ = 1, 20 do local h0 = m.hp; Game.fire(); if m.hp < h0 then hits = hits + 1 end end
  assert(hits == 20, "the Huntress Knife never misses")
  G.hero = "hook"; G.depth = 6; local seenR = {}
  for _ = 1, 2000 do seenR[Game.rollLoot(true).id] = true end
  assert(seenR.barbline and seenR.reel, "The Hook finds his relics")

  -- ENCHANTMENTS: no slot, one of each element; they ride on every kind of strike
  do
    sx, sy = fresh(); G.depth = 2; equip("sword")
    local bag0 = #p.bag
    assert(Game.addItem(Game.newItem("ench_fire")) and Game.hasEnchant("fire") and #p.bag == bag0, "an enchantment takes no bag slot")
    local g0 = p.gold
    local dup = Game.newItem("ench_fire")
    assert(Game.addItem(dup) and dup.melted and p.gold > g0 and #Game.enchants() == 1, "a second of the same element melts into coins")
    -- fire on the blade: the foe that survives burns, and keeps burning a few turns
    m = foe("rat", p.x - 1, sy); m.stun = 99; Game.computeFOV()
    Game.act(-1, 0)
    assert((m.burn or 0) > 0, "a flame-enchanted blow sets the foe ablaze")
    local hp1 = m.hp; m.burn = Game.ENCH_FIRE_TURNS
    for _ = 1, Game.ENCH_FIRE_TURNS do Game.wait() end
    assert(m.hp == hp1 - Game.ENCH_FIRE_TURNS * Game.BURN_DMG and (m.burn or 0) == 0, "it burns for its turns, then goes out")
    G.monAt[Gen.idx(G.map, m.x, m.y)] = nil; G.mons = {}
    -- fire-born foes don't catch
    m = foe("imp", p.x - 1, sy); m.stun = 99; Game.computeFOV()
    Game.act(-1, 0); assert((m.burn or 0) == 0, "fire-born foes shrug off the flame")
    G.monAt[Gen.idx(G.map, m.x, m.y)] = nil; G.mons = {}
    -- storm: shocks the foe and sparks to one beside it
    assert(Game.addItem(Game.newItem("ench_shock")) and #Game.enchants() == 2, "different elements are all held")
    m = foe("rat", p.x - 1, sy); m.stun = 99
    local o2 = foe("rat", p.x - 2, sy); o2.stun = 99; Game.computeFOV()
    Game.act(-1, 0)
    assert((m.shock or 0) > 0 and (m.burn or 0) > 0, "every element held lands on the same blow")
    assert((o2.shock or 0) > 0 and (o2.burn or 0) == 0, "a spark leaps to the foe beside it")
    hp1 = m.hp; m.burn = nil; m.shock = 1; Game.wait()
    assert(m.hp == hp1 - Game.ENCH_SHOCK_DMG, "a shocked foe takes its jolt each turn")
    put(m.x, m.y, "water"); hp1 = m.hp; m.burn = nil; m.shock = 1; Game.wait()
    assert(m.hp == hp1 - 2 * Game.ENCH_SHOCK_DMG, "the jolt doubles in water")
    G.mons, G.monAt = {}, {}
    -- the Warrior's rage: Berserk and enchanted, his blow sweeps every foe round him
    sx, sy = fresh(); G.depth = 2; equip("sword"); assert(Game.addItem(Game.newItem("ench_fire")))
    m = foe("rat", p.x - 1, sy); m.stun = 99
    local up = foe("rat", p.x, sy - 1); up.stun = 99
    local dn = foe("rat", p.x + 1, sy + 1); dn.stun = 99; Game.computeFOV()
    local u0, d0 = up.hp, dn.hp
    Game.act(-1, 0)
    assert(up.hp == u0 and (up.burn or 0) == 0, "no sweep outside the rage")
    p.berserk = 3
    Game.act(-1, 0)
    assert(up.hp < u0 and dn.hp < d0 and (up.burn or 0) > 0 and (dn.burn or 0) > 0, "an enchanted rage strikes all round and lays the element")
    G.mons, G.monAt = {}, {}
    -- venom on the Amazon's arrows, at its own (weaker, longer) dose
    sx, sy = fresh(1, "amazon"); G.depth = 2; equip("bow")
    assert(Game.addItem(Game.newItem("arrows", 10)) and Game.addItem(Game.newItem("huntknife")) and Game.addItem(Game.newItem("ench_poison")))
    m = foe("rat", sx, sy); m.stun = 99; Game.computeFOV()
    Game.fire()
    assert((m.poison or 0) > 0 and m.poisonDmg == Game.ENCH_POISON_DMG, "venom arrows poison")
    G.mons, G.monAt = {}, {}
    -- the Mage's bolts, and The Hook's grapple
    sx, sy = fresh(1, "mage"); G.depth = 2; equip("wand"); p.mana = 3; assert(Game.addItem(Game.newItem("ench_shock")))
    m = foe("rat", sx, sy); m.stun = 99; Game.computeFOV()
    Game.cast(); assert((m.shock or 0) > 0, "storm bolts shock")
    G.mons, G.monAt = {}, {}
    sx, sy = fresh(1, "hook"); G.depth = 2; equip("sword"); assert(Game.addItem(Game.newItem("ench_poison")))
    m = foe("rat", sx, sy); Game.computeFOV()
    assert(Game.grapple(), "the grapple flies"); assert((m.poison or 0) > 0, "an enchanted grapple carries the element")
    G.mons, G.monAt = {}, {}
    -- rare finds, never one already held; the Pedlar's stock and gilded chests skip held ones too
    sx, sy = fresh(); G.depth = 6
    local seenE = {}
    for _ = 1, 4000 do local it = Game.rollLoot(); if D.items[it.id].kind == "enchant" then seenE[it.id] = (seenE[it.id] or 0) + 1 end end
    assert(seenE.ench_fire and seenE.ench_shock and seenE.ench_poison, "enchantments turn up in loot")
    assert((seenE.ench_fire or 0) < 120, "but rarely")
    for _, id in ipairs { "ench_fire", "ench_shock", "ench_poison" } do assert(Game.addItem(Game.newItem(id))) end
    for _ = 1, 3000 do assert(D.items[Game.rollLoot(true).id].kind ~= "enchant", "no element already held rolls again") end
    assert(Game.rollEnchant() == nil, "nothing left to stock")
    assert(Game.price(Game.newItem("ench_fire")) > Game.price(Game.newItem("sword")), "enchantments cost dear")
  end

  -- REACHABILITY: every floor is checked before it opens (Gen.audit, Gen.repair in Game.enter)
  do
    -- the hero's corner rule: no squeezing diagonally between two blocked tiles
    local mm = { w = 5, h = 5, t = {} }
    for i = 1, 25 do mm.t[i] = "wall" end
    local function ms(x, y, t) mm.t[(y - 1) * 5 + x] = t end
    ms(2, 2, "floor"); ms(3, 3, "floor"); ms(4, 4, "stairs")
    ms(4, 3, "floor")
    assert(not Gen.bfs(mm, 2, 2)[(3 - 1) * 5 + 3], "no squeezing between two walls")
    ms(3, 2, "floor")
    assert(Gen.bfs(mm, 2, 2)[(3 - 1) * 5 + 3], "one open side is enough")
    -- the screenshot: a corridor comes down into a tomb room's top row, where a statue stands.
    -- The room's floor is diagonal to the corridor, past the wall corner and the statue: no way in.
    --   # # C # #      C corridor, S statue, . room floor, E exit
    --   # . S . #
    --   # . . E #
    mm = { w = 5, h = 5, t = {} }
    for i = 1, 25 do mm.t[i] = "wall" end
    ms(3, 1, "floor"); ms(3, 2, "statue"); ms(2, 2, "floor"); ms(4, 2, "floor")
    ms(2, 3, "floor"); ms(3, 3, "floor"); ms(4, 3, "stairs"); mm.exit = { x = 4, y = 3 }
    local cut = Gen.audit(mm, 3, 1)
    assert(#cut >= 1, "a statue in the doorway cuts off the exit")
    for _, g in ipairs(cut) do assert(g.x == 4 and g.y == 3, "only the exit") end
    local cl = {}
    assert(Gen.repair(mm, 3, 1, nil, cl) and #cl == 1 and mm.t[(2 - 1) * 5 + 3] == "rubble", "the statue is toppled")
    assert(#Gen.audit(mm, 3, 1) == 0, "and the exit is reachable")
    ms(3, 2, "wall")
    assert(not Gen.repair(mm, 3, 1), "a wall can't be toppled: the floor is built again")
    -- bump targets need a reachable side; items need their own tile
    ms(3, 2, "floor"); ms(4, 4, "chest")
    assert(#Gen.audit(mm, 3, 1) == 0, "a chest is used from beside it")
    assert(#Gen.audit(mm, 3, 1, { [(3 - 1) * 5 + 2] = { id = "gold" } }) == 0, "an item on an open tile")
    assert(#Gen.audit(mm, 3, 1, { [(5 - 1) * 5 + 5] = { id = "gold" } }) == 1, "an item in the wall is cut off")
    -- every floor of both levels, omens and all: nothing the hero needs is cut off
    local n = 0
    for level = 1, 2 do
      G = Game.newRun(save, level); p = G.p
      for depth = 1, #D.levels[level].depths do
        for k = 1, 5 do
          Game.forceOmen = k == 1 and D.omens[depth % #D.omens + 1].id or nil
          Game.enter(depth)
          local c = Gen.audit(G.map, p.x, p.y, G.items)
          assert(#c == 0, "level " .. level .. " depth " .. depth .. ": " .. (c[1] and (c[1].what .. " at " .. c[1].x .. "," .. c[1].y) or "") .. " cut off")
          n = n + 1
        end
      end
    end
    Game.forceOmen = nil
    -- if a floor's way stays walled off, Game.enter builds it again, and gives up after ENTER_TRIES
    local real, tries = Gen.repair, 0
    Gen.repair = function(...) tries = tries + 1; return tries > 3 and real(...) end
    Game.enter(2)
    Gen.repair = real
    assert(tries > 3 and #Gen.audit(G.map, p.x, p.y, G.items) == 0, "a walled-off floor is built again")
    Gen.repair = function() return false end
    Game.enter(2)
    Gen.repair = real
    assert(G.map and G.enterTries == nil, "and never loops forever")
  end

  -- BRASS KNUCKLES, THUNDER STONE, CROWDING -------------------------------------
  do
    -- Brass Knuckles: the Monk's fists still, a plus harder; never plain; the Monk's alone
    sx, sy = fresh(1, "monk")
    local k = Game.rollPlus(Game.newItem("knuckles"))
    assert((k.plus or 0) >= 1, "Brass Knuckles are never plain")
    k.plus = 2
    assert(Game.addItem(k)); Game.useItem(k)
    assert(p.weapon == k and Game.fists() and Game.fistsNow(), "Brass Knuckles fight as fists")
    for _ = 1, 6 do
      local m = foe("rat", sx + 5, sy); m.stun = 9; p.en = 9; Game.computeFOV()   -- held, so it can't walk back in
      Game.act(-1, 0)
      assert(m.x <= sx + 4, "a knuckled punch still knocks the foe back")
      assert(999 - m.hp >= Game.FIST_DMG[1] + 2 + Game.stat("might"), "the plus adds to the punch")
      G.mons, G.monAt = {}, {}
    end
    local w0 = k.dur
    assert(w0 == nil, "Brass Knuckles never wear out")
    assert(Game.critChance and true)
    sx, sy = fresh(1, "warrior")
    local k2 = Game.newItem("knuckles"); k2.plus = 1; Game.addItem(k2)
    Game.useItem(k2); assert(p.weapon ~= k2, "only the Monk can wear Brass Knuckles")
    -- Armory gives the Monk his knuckles; the Pedlar stocks them
    local oldLegacy = save.legacy
    save.legacy = { armory = 2 }
    G = Game.newRun(save, 1, "monk"); p = G.p
    assert(p.weapon and p.weapon.id == "knuckles" and p.weapon.plus == 2 and Game.fists(), "Armory 2: the Monk begins in Brass Knuckles +2")
    save.legacy = oldLegacy
    -- Thunder Stone: everything within 2 squares a square back and stunned; the far ones first
    sx, sy = fresh(1, "warrior")
    local a = foe("rat", sx + 5, sy)        -- beside the hero
    local b = foe("rat", sx + 4, sy)        -- two off, behind it
    local c = foe("rat", sx + 2, sy)        -- four off: out of reach
    local st = Game.newItem("thunder"); Game.addItem(st)
    assert(Game.quickbar and (function() for _, e in ipairs((Game.quickbar())) do if e.id == "thunder" then return true end end end)(), "the Thunder Stone is on the quick bar")
    Game.useItem(st)
    assert(a.x == sx + 4 and b.x == sx + 3 and a.hp == 999 and b.hp == 999, "the far foe moves first: both go back a square, no slam")
    assert(not Game.has("thunder"), "the stone is spent")
    assert(c.x >= sx + 2, "a foe out of reach is not thrown")
    -- thrown into something that won't move: a slam, and the stun on both
    sx, sy = fresh(1, "warrior")
    local og = foe("ogre", sx + 4, sy)      -- heavy: unmoved, still stunned
    local d = foe("rat", sx + 5, sy)
    og.stun, d.stun = 0, 0
    local st2 = Game.newItem("thunder"); Game.addItem(st2)
    local n = Game.thunder()
    assert(n == 2 and og.x == sx + 4 and d.x == sx + 5, "a heavy foe doesn't move, and blocks the one in front")
    assert(d.hp == 999 - Game.KNOCK_SLAM and og.hp == 999 - Game.KNOCK_SLAM, "the blocked one slams into it: both hurt")
    assert(og.stun >= Game.THUNDER_STUN and d.stun >= Game.THUNDER_STUN, "everyone in reach is stunned")
    -- Crowding: the first blow up close in a turn lands in full, the next at 60%, the rest at 35%
    G.turn = 500
    assert(Game.crowdMul() == 1 and Game.crowdMul() == Game.CROWD[2] and Game.crowdMul() == Game.CROWD[3] and Game.crowdMul() == Game.CROWD[3], "crowded blows weaken")
    G.turn = 501
    assert(Game.crowdMul() == 1, "a new turn, a fresh first blow")
    -- three foes at once can take no more than the crowded sum of their hardest blows
    sx, sy = fresh(1, "warrior")
    p.maxhp, p.hp = 999, 999
    local def = D.monById.rat
    local most = def.dmg[2] + Game.threatDmg()
    for _, at in ipairs { { 1, 0 }, { 1, -1 }, { 1, 1 } } do
      local m = Game.spawnMon(def, p.x + at[1], p.y + at[2]); m.awake = true; m.hp = 999
    end
    for _ = 1, 20 do
      local hp0 = p.hp
      Game.wait()
      local cap = 0
      for i = 1, 3 do cap = cap + math.max(1, math.ceil(most * Game.CROWD[i])) end
      assert(hp0 - p.hp <= cap, "three blows at once are crowded")
    end
    G = Game.newRun(save, 1); p = G.p
  end

  -- STATS, TALENTS, THREAT, FEATS (docs/gameplay-systems.md section 12) -----------
  do
    local oldLegacy = save.legacy
    save.legacy = {}
    sx, sy = fresh(1, "warrior"); p = G.p
    -- a fresh hero's sheet is today's rules: nothing added
    assert(Game.stat("might") == 0 and Game.stat("aim") == 0 and Game.stat("crit") == 0 and Game.stat("critmul") == 2
      and Game.stat("armor") == 0 and Game.stat("dodge") == 0 and Game.stat("luck") == 0 and Game.stat("range") == 0
      and Game.stat("hunger") == 100 and Game.stat("xp") == 100 and Game.stat("gold") == 100 and Game.stat("bag") == 10,
      "a fresh hero's stats are the old rules")
    -- every talent can be taken to its last rank, and each stat it names moves by what it says
    for _, t in ipairs(D.talents) do
      sx, sy = fresh(1, t.hero or "warrior"); p = G.p
      local hp0, en0, mana0 = p.maxhp, p.maxen, p.maxMana
      local before = {}
      for k in pairs(t.stat or {}) do before[k] = p.tstat[k] or 0 end
      for _ = 1, t.max do Game.takeTalent(t.id) end
      assert(Game.talent(t.id) == t.max, t.id .. ": ranks held")
      for k, v in pairs(t.stat or {}) do assert((p.tstat[k] or 0) == before[k] + v * t.max, t.id .. ": " .. k) end
      assert(p.maxhp >= Game.MIN_HP and p.maxen >= Game.MIN_EN and Game.stat("light") >= Game.MIN_LIGHT, t.id .. ": a floor under every cost")
      assert(not Game.talentOk(t), t.id .. ": never dealt past its last rank")
      for _, r in ipairs(Game.statSheet()) do assert(r.name and r.value and r.desc, "a sheet row") end
      -- a turn of everything with the talent held
      local m = foe("rat", sx + 5, sy); p.hp, p.en = p.maxhp, p.maxen; Game.computeFOV()
      Game.act(-1, 0); Game.wait(); Game.fire(); if Game.aiming() then Game.aimFire() end
      G.dead = nil
    end
    -- the sheet and the rules agree
    sx, sy = fresh(1, "warrior"); p = G.p
    equip("sword")
    Game.takeTalent("might"); Game.takeTalent("might"); Game.takeTalent("hide"); Game.takeTalent("keen"); Game.takeTalent("execute")
    assert(Game.stat("might") == 2 and Game.armor() == 1 and Game.stat("critmul") == 2.5, "talents reach the rules")
    assert(realCrit(p.weapon) == D.items.sword.crit + Game.PLUS_CRIT * (p.weapon.plus or 0) + 5, "Keen Edge adds to the weapon's own chance")
    local m = foe("ogre", sx + 5, sy); m.hp, m.maxhp = 999, 999
    local sw = D.items.sword
    p.en = 9; Game.computeFOV(); Game.act(-1, 0)
    local dealt = 999 - m.hp
    assert(dealt >= sw.dmg[1] + (p.weapon.plus or 0) + 2 and dealt <= sw.dmg[2] + (p.weapon.plus or 0) + 2, "Might adds to the blow")
    -- armor from talents stops at its cap; Heavy Plating sits on top
    Game.takeTalent("hide"); Game.takeTalent("bulwark")
    assert(Game.armor() == D.TALENT_ARMOR_CAP, "talent armor is capped")
    Game.takeTalent("plating"); assert(Game.armor() == D.TALENT_ARMOR_CAP + 2, "Heavy Plating goes over the cap")
    -- dodge: capped, and a dodged blow does nothing
    G.mons, G.monAt = {}, {}
    sx, sy = fresh(1, "warrior"); p = G.p
    p.tstat.dodge = 999; assert(Game.stat("dodge") == D.statById.dodge.cap, "dodge is capped")
    -- Stoneskin: the first blow of a floor does nothing, the second lands
    sx, sy = fresh(1, "warrior"); p = G.p
    Game.takeTalent("stone")
    local hp0 = p.hp; Game.hurt(5, "a test"); assert(p.hp == hp0 and G.stoneUsed, "Stoneskin turns the first blow")
    Game.hurt(5, "a test"); assert(p.hp == hp0 - 5, "and only the first")
    -- Second Wind: once a floor under a quarter health
    sx, sy = fresh(1, "warrior"); p = G.p
    Game.takeTalent("wind"); p.hp = 6
    Game.hurt(3, "a test", true); assert(p.hp == 3 + math.floor(p.maxhp * Game.WIND_HEAL) and G.windUsed, "Second Wind heals once")
    -- Bargains show their cost and keep their floors
    sx, sy = fresh(1, "warrior"); p = G.p
    local mh = p.maxhp; Game.takeTalent("glass")
    assert(p.maxhp == mh - 8 and Game.stat("might") == 3 and Game.stat("aim") == 3, "Glass Cannon")
    p.maxhp = Game.MIN_HP + 2; assert(not Game.talentOk(D.talentById.price), "a Bargain that would break the health floor is not dealt")
    -- THE DEAL: three different cards, never all one group, at most one Bargain, never a card that can't be taken
    for hi, h in ipairs(D.heroes) do
      for lv = 2, 21 do
        sx, sy = fresh(1, h.id); p = G.p
        p.lv = lv
        for _ = 1, 12 do
          local heroLeft = false
          for _, t in ipairs(D.talents) do if t.tier == "hero" and Game.talentOk(t) then heroLeft = true end end
          local deal = Game.dealTalents()
          assert(#deal == 3, "three cards")
          local seen, groups, barg, hero = {}, {}, 0, 0
          for _, id in ipairs(deal) do
            local t = D.talentById[id]
            assert(not seen[id], "no card twice"); seen[id] = true
            assert(Game.talentOk(t), "a dealt card can be taken")
            assert(t.tier ~= "epic", "Epic cards are locked until bought")
            assert(not t.hero or t.hero == h.id, "only the hero's own")
            assert(not t.mastery, "a Mastery talent waits for Mastery 2")
            groups[t.group] = true
            if t.tier == "bargain" then barg = barg + 1 end
            if t.tier == "hero" then hero = hero + 1 end
            if lv % 5 == 0 then assert(t.tier ~= "common", "a milestone deals Rare or better") end
          end
          local ng = 0; for _ in pairs(groups) do ng = ng + 1 end
          assert(ng >= 2 and barg <= 1, "mixed groups, one Bargain at most")
          if lv % 5 == 0 and heroLeft then assert(hero >= 1, "a milestone deals a hero talent") end
          Game.takeTalent(deal[1])   -- and the pool thins as cards are taken
        end
      end
    end
    -- the same seed deals the same cards
    sx, sy = fresh(1, "mage"); p = G.p
    love.math.setRandomSeed(77); local a = table.concat(Game.dealTalents(), ",")
    love.math.setRandomSeed(77); local b = table.concat(Game.dealTalents(), ",")
    assert(a == b, "a seeded deal repeats")
    -- Legacy: Fourth Card, an unlocked Epic, Mastery, Reroll, Banish, Head Start
    save.legacy = { fourth = 1, t_twin = 1, m_mage = 3, reroll = 1, banish = 1, headstart = 1, sharpdeal = 3 }
    sx, sy = fresh(1, "mage"); p = G.p
    assert(p.picks == 1 and p.headPick and p.rerolls == 1 and p.banishes == 1, "Head Start owes a pick; rerolls and banishes are stocked")
    assert(#Game.dealTalents() == 4, "the Fourth Card")
    assert(Game.talentOk(D.talentById.twin) and Game.talentOk(D.talentById.over), "bought cards join the pool")
    assert(Game.milestone(3) and not Game.milestone(5) and Game.milestone(10), "Mastery 3 moves the first milestone to level 3")
    for _, id in ipairs(Game.dealTalents("common")) do assert(D.talentById[id].tier == "common", "Head Start deals Commons") end
    -- the pick: the stub takes the first card; a level up owes one more
    local n0 = #p.taken
    Game.offerTalent(); assert(#p.taken == n0 + 1 and p.picks == 0 and not p.offer, "the pick is taken and spent")
    p.xp = Game.xpNeed(p.lv) - 1
    local m2 = foe("rat", sx + 5, sy); m2.hp = 1; p.en = 9; Game.computeFOV(); Game.act(-1, 0)
    assert(p.picks == 1, "a level up owes a talent")
    Game.offerTalent(); assert(p.picks == 0, "and it is taken")
    -- banish: the card is struck and never dealt again
    p.picks = 1; p.offer = { "might", "nimble", "fortune" }; p.banishing = true
    Game.offerTalent()
    assert(p.banished.might and p.banishes == 0 and not Game.talentOk(D.talentById.might), "a banished card is gone for the run")
    p.picks, p.offer = 0, nil
    save.legacy = {}
    -- Legacy kit and body
    save.legacy = { purse = 2, tinder = 2, locks = 1, heirloom = 1, quiver = 2, keeneye = 5, fleet = 5, lucky = 3, scholar = 3, haggler = 3, mender = 2 }
    sx, sy = fresh(1, "amazon"); p = G.p
    -- (fresh empties the bag: build the run again to see the kit)
    G = Game.newRun(save, 1, "amazon"); p = G.p
    assert(p.gold == 2 * Game.PURSE and Game.has("oil") and Game.has("smoke") and Game.has("key") and Game.has("arrows").n == 6 + 6, "Legacy kit")
    assert(Game.stat("crit") == 10 and Game.stat("dodge") == 10 and Game.stat("luck") == 3 and Game.stat("xp") == 115
      and Game.stat("gold") == 100 + 3 * Game.LUCK_GOLD and Game.naturalEvery() == 10, "Legacy body and fortune")
    save.legacy = {}
    -- THREAT: foes grow by depth and by levels cleared in this run, never with the hero
    G = Game.newRun(save, 1); p = G.p
    local def = D.monById.goblin or D.monsters[1]
    local h1 = Game.spawnMon(def, 1, 1).hp
    p.lv = 30; Game.takeTalent("might")
    assert(Game.spawnMon(def, 2, 1).hp == h1, "a stronger hero does not make stronger foes")
    G.depth = 8; local h8 = Game.spawnMon(def, 3, 1).hp
    assert(h8 > h1 and Game.threat().hp == 1 + Game.DEPTH_HP * 7, "deeper foes are tougher")
    G.depth = 1; G.levelsCleared = 2
    assert(Game.spawnMon(def, 4, 1).hp > h1 and Game.threatDmg() == 2 and Game.threat().elite > 0, "and tougher for each level cleared")
    G = Game.newRun(save, 4); assert(Game.threat().hp == 1 + Game.TIER_HP * 3 and Game.threatDmg() == Game.tierDmg(), "a fresh start on a late level meets only its own step")
    -- FEATS: paid once
    G = Game.newRun(save, 1, "monk"); p = G.p
    local oldFeats = save.feats; save.feats = {}
    p.lv = 10; G.kills = 100
    local got = Game.checkFeats(true)
    local ids = {}; for _, f in ipairs(got) do ids[f.id] = true end
    assert(ids.win_monk and ids.clear_1 and ids.level10 and ids.kills100 and ids.bare, "feats earned by the run")
    assert(#Game.checkFeats(true) == 0, "a feat pays once")
    save.feats = oldFeats
    save.legacy = oldLegacy
    G = Game.newRun(save, 1); p = G.p
  end

  -- kill cams: every weapon's strike composes with all three styles, and the
  -- director's tracks are well formed (cine.lua never touches game state)
  local kc = require("cine").selfCheck()
  assert(kc >= 8 * 3 * 2, "kill cam variants")
  Game.critChance = realCrit
  print("SELFTEST OK", "menus", menus, "killcams", kc)
end
