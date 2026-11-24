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
  assert(#D.heroes == 4)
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
  -- Amazon: bow and 2 arrows; each arrow shot at a foe has a 90% chance to be recovered when it falls
  m = duel("amazon")
  assert(p.bow and Game.has("arrows").n == 2, "amazon kit")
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
  G.mons, G.monAt = {}, {}
  sx, sy = fresh(); equip("maul")
  Gen.set(G.map, sx + 3, sy, "lava")
  m = foe("rat", sx + 5, sy); m.stun = 9; p.en = 9; Game.computeFOV(); hp0 = m.hp
  Game.act(-1, 0)
  assert(m.x == sx + 3 and hp0 - m.hp >= D.items.maul.dmg[1] + 6 + G.depth, "knocked into lava, it sears")
  G.mons, G.monAt = {}, {}
  m = foe("ogre", sx + 5, sy); m.stun = 9; p.x = sx + 6; p.en = 9
  Game.act(-1, 0); assert(m.x == sx + 5, "an ogre doesn't budge")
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
  assert(Game.aimFire() and not Game.aiming() and oil.n == 1 and G.turn == t0 + 1, "throwing takes the flask and the turn")
  assert(a1.hp < 50 and (hit[a2.x .. "," .. a2.y] and a2.hp < 50 or a2.hp == 50), "everything in the four squares burns, nothing else")
  Game.useItem(oil); Game.aimCancel(); assert(not Game.aiming() and oil.n == 1, "back puts it away")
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
  -- kill cams: every weapon's strike composes with all three styles, and the
  -- director's tracks are well formed (cine.lua never touches game state)
  local kc = require("cine").selfCheck()
  assert(kc >= 8 * 3 * 2, "kill cam variants")
  print("SELFTEST OK", "menus", menus, "killcams", kc)
end
