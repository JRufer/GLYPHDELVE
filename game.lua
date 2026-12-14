-- Game rules: turns, combat, items, monsters, field of view, light.
local D = require "data"
local Gen = require "gen"
local rnd = love.math.random
local C = D.C

local Game = {}
local G -- current run state
Game.fx = { float = function() end, burst = function() end, shake = function() end, shot = function() end, sfx = function() end,
  kill = function() return false end, die = function() return false end, levelup = function() end,
  ankh = function() return false end, win = function() end, grapple = function() return false end,
  chest = function() return false end, shrine = function() end, door = function() end,
  berserk = function() end, vault = function() end, thunder = function() end }
-- What the player's current action is hitting with (for the kill cam): set by
-- attack, fire, cast, throw and the oil flask before they hurt anything.
local hitCtx = nil
Game.ui = { menu = function() end, close = function() end }
-- true while a kill cam holds the player's turn (main.lua wires it to cine.lua)
Game.locked = function() return false end

local function idx(x, y) return (y - 1) * G.map.w + x end
local function tile(x, y) return Gen.get(G.map, x, y) end
local function setTile(x, y, t) Gen.set(G.map, x, y, t) end
-- the monster on a tile, nil off the map (idx alone would wrap onto the next row)
local function monAt(x, y)
  if x < 1 or y < 1 or x > G.map.w or y > G.map.h then return nil end
  return G.monAt[idx(x, y)]
end
local function cheb(ax, ay, bx, by) return math.max(math.abs(ax - bx), math.abs(ay - by)) end

function Game.state() return G end
function Game.itemDef(it) return D.items[it.id] end
function Game.itemName(it)
  if it.id == "gold" then return "Coins" end
  local n = D.items[it.id].name
  if it.plus and it.plus > 0 then n = n .. " +" .. it.plus end
  return n
end
function Game.itemGlyph(it)
  if it.id == "gold" then return D.G.COIN, C.gold end
  local d = D.items[it.id]; return d.g, d.col
end
function Game.monName(m)
  local pre = ""
  if m.affix then for _, a in ipairs(D.affixes) do if m.affix[a.id] then pre = pre .. a.name .. " " end end end
  return pre .. m.def.name .. (m.plus > 0 and (" +" .. m.plus) or "")
end

function Game.msg(s) G.message = s; G.msgT = 4; table.insert(G.log, 1, s); G.log[9] = nil end
local msg = Game.msg

local function has(id)
  for _, it in ipairs(G.p.bag) do if it.id == id then return it end end
end
Game.has = has

function Game.newItem(id, n)
  local d = D.items[id]
  local it = { id = id, n = n or 1, plus = 0 }
  if d and d.dur then it.dur = d.dur end
  return it
end

local function rollLoot1(good)
  local depth = G.depth
  local total, pool = 0, {}
  for _, l in ipairs(D.loot) do
    local d = D.items[l[1]]
    local k = d.kind
    -- relics only for their own hero, and the one-off ones only until found
    local mine = (not d.hero or d.hero == G.hero) and d.nothero ~= G.hero and (not d.lv or d.lv == (G.level or 1))
    local spent = (k == "relic" and l[1] ~= "vessel" and G.p.relics[l[1]]) or (k == "pack" and G.p.pack)
      or (k == "enchant" and Game.hasEnchant(d.el))
    -- the Delver's Pack only turns up in good rolls (gilded chests, the Pedlar's best slot)
    local goodOnly = k == "pack"
    if mine and not spent and l[3] <= depth and (not goodOnly or good)
      and (not good or k == "charm" or k == "weapon" or k == "armor" or k == "shield" or k == "bow" or k == "relic" or k == "pack" or k == "lantern" or k == "enchant") then
      pool[#pool + 1] = l; total = total + l[2]
    end
  end
  local r = rnd() * total
  for _, l in ipairs(pool) do
    r = r - l[2]
    if r <= 0 then
      local it = Game.newItem(l[1])
      local d = D.items[l[1]]
      if l[1] == "arrows" then it.n = rnd(5, 10) end
      Game.rollPlus(it, good)
      return it
    end
  end
  return Game.newItem("food")
end
-- Luck: now and then a roll is made twice and the better find kept
local function lootWorth(it)
  local k = D.items[it.id].kind
  return Game.price(it) + ((k == "use" or k == "ammo") and 0 or 100)
end
local function rollLoot(good)
  local it = rollLoot1(good)
  local luck = Game.stat("luck")
  if luck > 0 and rnd(100) <= Game.LUCK_LOOT * luck then
    local b = rollLoot1(good)
    if lootWorth(b) > lootWorth(it) then it = b end
  end
  return it
end

-- +1 / +2 WEAPONS ----------------------------------------------------------------
-- Every hero's main weapon (D.heroes main=: sword, wand, bow) and the other blades
-- come plain, +1 or +2. The plus adds straight to every hit's damage. +1 is common
-- enough and always stocked by the Pedlar; +2 is very rare in the wild and costs a
-- small fortune in a shop. A wand found lying about is never plain (the Mage starts
-- with one), so it is at least +1.
Game.PLUS1_WILD, Game.PLUS1_GOOD = 0.20, 0.50   -- chance of +1 (good = gilded chest, the Pedlar's best slot)
Game.PLUS2_WILD, Game.PLUS2_GOOD = 0.03, 0.08   -- chance of +2: very rare
Game.SHOP_PLUS2 = 0.10                          -- chance the Pedlar's hero weapon is a +2
local PLUSSABLE = { weapon = true, bow = true, wand = true }
function Game.plussable(id) return PLUSSABLE[D.items[id].kind] or false end
function Game.rollPlus(it, good)
  if not PLUSSABLE[D.items[it.id].kind] then return it end
  if rnd() < (good and Game.PLUS2_GOOD or Game.PLUS2_WILD) then it.plus = 2
  elseif rnd() < (good and Game.PLUS1_GOOD or Game.PLUS1_WILD) then it.plus = 1 end
  if (it.id == "wand" or it.id == "knuckles") and it.plus < 1 then it.plus = 1 end   -- never plain
  return it
end
-- what the Pedlar asks: consumables are cheap, gear dearer, and a +2 very dear
Game.PLUS_PRICE = { 40, 400 }
Game.PRICE_CHEAP, Game.PRICE_GEAR = 20, 60          -- consumables, ammo and keys; everything else
Game.PRICE_PER_DEPTH, Game.PRICE_PLUS2_DEPTH = 5, 15   -- added per depth; extra per depth on a +2
function Game.price(it)
  local d = D.items[it.id]
  if d.kind == "enchant" then   -- dear: a whole run's worth of elemental damage
    local v = Game.ENCH_PRICE + G.depth * Game.ENCH_PRICE_DEPTH
    if G.omen and G.omen.id == "pedlar" then v = v * Game.QUIET_PEDLAR end
    if G.p and G.p.curses and G.p.curses.tongue then v = v * Game.TONGUE_PRICE end
    v = v * (1 - Game.HAGGLE * (G.legacy and G.legacy.haggler or 0))
    return math.floor(v + 0.5)
  end
  local base = (d.kind == "use" or d.kind == "ammo" or d.kind == "key") and Game.PRICE_CHEAP or Game.PRICE_GEAR
  local plus = it.plus or 0
  local v = base + G.depth * Game.PRICE_PER_DEPTH + (Game.PLUS_PRICE[plus] or 0) + (plus >= 2 and G.depth * Game.PRICE_PLUS2_DEPTH or 0)
  if G.omen and G.omen.id == "pedlar" then v = v * Game.QUIET_PEDLAR end   -- the Quiet Pedlar omen
  if G.p and G.p.curses and G.p.curses.tongue then v = v * Game.TONGUE_PRICE end   -- the Gilded Tongue bargain
  v = v * (1 - Game.HAGGLE * (G.legacy and G.legacy.haggler or 0))   -- Legacy: Haggler
  return math.floor(v + 0.5)
end
Game.QUIET_PEDLAR, Game.TONGUE_PRICE, Game.HAGGLE = 0.8, 0.5, 0.05

-- 10 slots, +2 per Packrat rank, +4 with the Delver's Pack (max 20)
Game.PACK_SLOTS = 4
Game.rollLoot = function(good) return rollLoot(good) end   -- tests
function Game.bagCap() return G.p and Game.stat("bag") or 10 + 2 * (G.legacy.pack or 0) end

-- relics take effect at once and stay for the run; they never use a bag slot
local function takeRelic(it)
  local p = G.p
  p.relics[it.id] = (p.relics[it.id] or 0) + 1
  G.save.codex[it.id] = true
  if it.id == "vessel" then p.maxMana = p.maxMana + 1; p.mana = p.mana + 1 end
  Game.fx.float(p.x, p.y - 0.6, D.items[it.id].name:upper(), C.cyan)
end
function Game.relic(id) return G.p.relics[id] end

-- STATS --------------------------------------------------------------------------
-- One place works out every number a build can move (D.stats): the combat formulas,
-- the HUD and the Character screen all read Game.stat(id). A stat is the sum of its
-- parts (Game.statParts: the hero, the level, Legacy, talents, gear, charms, curses),
-- held to its cap. Max health, energy and mana live on the hero (p.maxhp, p.maxen,
-- p.maxMana), since shrines and bargains move them too; their rows only explain them.
Game.MEND_EVERY = { 16, 13, 10, 8 }   -- Mending: turns between each health, by rank
Game.PRICE_EVERY = 4                  -- Blood Price
Game.NATURAL_EVERY, Game.MOSS_EVERY = 14, 6
Game.LUCK_LOOT, Game.LUCK_GOLD = 3, 5 -- per point of Luck: % second loot roll, % more coins
Game.MIN_LIGHT, Game.MIN_HP, Game.MIN_EN = 3, 6, 2   -- what a Bargain can never take you under
-- ranks of a talent held (nil when none), and what the talents add to a stat between them
function Game.talent(id) return G and G.p and G.p.talents and G.p.talents[id] or nil end
local function tstat(id) return G.p.tstat and G.p.tstat[id] or 0 end
local function lg(id) return G.legacy and G.legacy[id] or 0 end
Game.legacyRank = lg
-- the Monk fights with his fists: bare, or in Brass Knuckles (a weapon flagged fists)
function Game.fistWeapon(w) return not w or (D.items[w.id].fists and true) or false end
function Game.fistsNow() return Game.hero().fists and Game.fistWeapon(G.p.weapon) or false end
-- how often wounds mend on their own while fed (Legacy: Mender), and Mending's own beat
function Game.naturalEvery() return Game.NATURAL_EVERY - 2 * lg("mender") end
function Game.mendEvery()
  if Game.talent("price") then return Game.PRICE_EVERY end
  local r = tstat("mend")
  return r > 0 and Game.MEND_EVERY[math.min(#Game.MEND_EVERY, r)] or nil
end
-- the foes standing beside the hero (the Monk's Flow)
local function foesBeside()
  local p, n = G.p, 0
  if not p.x then return 0 end
  for _, m in ipairs(G.mons or {}) do if m.hp > 0 and cheb(m.x, m.y, p.x, p.y) <= 1 then n = n + 1 end end
  return n
end
-- the parts of a stat, in order: { label, value } (mul = true: a multiplier, not a sum)
function Game.statParts(id)
  local p, h = G.p, Game.hero()
  local out = {}
  local function add(label, v, mul) if v and v ~= 0 and not (mul and v == 1) then out[#out + 1] = { label, v, mul = mul } end end
  local half = math.floor((p.lv - 1) / 2)
  if id == "might" then
    add("level", half); add(h.name, h.melee); add("talents", tstat("might"))
    if Game.fistsNow() and lg("m_monk") >= 1 then add("Mastery", 1) end
  elseif id == "aim" then add("level", half); add("talents", tstat("aim"))
  elseif id == "crit" then add("talents", tstat("crit")); add("Keen Eye", 2 * lg("keeneye"))
  elseif id == "critmul" then add("base", 2); add("Executioner", tstat("critmul"))
  elseif id == "range" then add("talents", tstat("range"))
  elseif id == "maxhp" then
    local base, vig, lvl, tal = h.hp, 4 * lg("vigor"), Game.LEVEL_HP * (p.lv - 1), tstat("maxhp")
    add(h.name, base); add("Vigor", vig); add("levels", lvl); add("talents", tal); add("shrines and bargains", p.maxhp - base - vig - lvl - tal)
  elseif id == "maxen" then
    local base, st, tal = h.en, lg("stamina"), tstat("maxen")
    add(h.name, base); add("Stamina", st); add("talents", tal); add("shrines and bargains", p.maxen - base - st - tal)
  elseif id == "armor" then
    if p.armor then add(D.items[p.armor.id].name, D.items[p.armor.id].armor) end
    if has("scale") then add("Scale", 1) end
    add("talents", math.min(D.TALENT_ARMOR_CAP, tstat("armor")) + tstat("armorx"))
    if Game.talent("ironbody") and Game.fistsNow() then add("Iron Body", 1) end
  elseif id == "block" then
    local sd = p.shield and D.items[p.shield.id]
    if sd then add(sd.name, math.floor((sd.block or 0.25) * 100 + 0.5)); add("talents", tstat("block"))
    else add("parry (half of Guard)", math.floor(math.max(0, tstat("block")) / 2)) end
  elseif id == "dodge" then
    add("talents", tstat("dodge")); add("Fleet", 2 * lg("fleet"))
    if Game.talent("flow") then add("Flow", 5 * foesBeside()) end
  elseif id == "regen" then
    if p.hunger <= Game.HUNGRY then add("fed", 100 / Game.naturalEvery()) end
    if has("moss") then add("Moss", 100 / Game.MOSS_EVERY) end
    local n = Game.mendEvery()
    if n then add(Game.talent("price") and "Blood Price" or "Mending", 100 / n) end
  elseif id == "luck" then add("talents", tstat("luck")); add("Lucky", lg("lucky"))
  elseif id == "light" then
    add("base", 6); add("Lantern legacy", lg("lantern")); if has("cinder") then add("Cinder", 2) end
    local l = p.lantern
    if l then add(D.items[l.id].name, l.closed and Game.LANTERN_CLOSED or Game.LANTERN_OPEN) end
    add("talents", tstat("light"))
  elseif id == "hunger" then
    add("base", 100)
    if has("leaf") then add("Leaf", 0.6, true) end
    if p.curses.hollow then add("Hollow Belly", Game.HOLLOW_HUNGER, true) end
    add("talents", 1 + tstat("hunger") / 100, true)
  elseif id == "xp" then add("base", 100); add("talents", tstat("xp")); add("Scholar", 5 * lg("scholar"))
  elseif id == "gold" then
    add("base", 100); add("talents", tstat("gold")); add("Luck", Game.LUCK_GOLD * Game.stat("luck"))
  elseif id == "bag" then
    add("base", 10); add("Packrat", 2 * lg("pack")); if p.pack then add("Delver's Pack", Game.PACK_SLOTS) end
    add("talents", tstat("bag"))
  end
  return out
end
local STAT_MIN = { light = 3, luck = 0, armor = 0, block = 0, dodge = 0, range = 0, hunger = 25 }
function Game.stat(id)
  local v = 0
  for _, part in ipairs(Game.statParts(id)) do
    if part.mul then v = v * part[2] else v = v + part[2] end
  end
  local d = D.statById[id]
  if d and d.cap then v = math.min(d.cap, v) end
  if STAT_MIN[id] then v = math.max(STAT_MIN[id], v) end
  return v
end

-- TALENTS ------------------------------------------------------------------------
-- A level up owes the player a pick (p.picks): three cards from D.talents, one kept.
-- Rarity is rolled per card; Luck and Legacy's Sharp Deal turn Commons into Rares.
-- The three are always different, never all of one group, and at most one is a
-- Bargain. Milestone levels deal Rare or better with one of the hero's own talents.
Game.TIER_ODDS = { rare = 22, bargain = 6, epic = 4 }   -- in a hundred; the rest are Common
Game.LUCK_RARE, Game.LUCK_EPIC, Game.SHARP_RARE = 2, 0.5, 3
Game.TWIN_CHANCE, Game.VOLLEY_CHANCE = 20, 20
function Game.milestone(lv)
  local early = lg("m_" .. G.hero) >= 3   -- Mastery 3: the first hero card at level 3
  if early then return lv == 3 or (lv % 5 == 0 and lv ~= 5) end
  return lv % 5 == 0
end
function Game.rangedHero()
  local p, h = G.p, Game.hero()
  return (p.bow or p.wand or h.throws or h.grapple or has("hook")) and true or false
end
Game.rhythmOn = function() return false end   -- main.lua wires it to the rhythm setting
-- may this card be dealt now?
function Game.talentOk(t)
  local p = G.p
  if (p.talents[t.id] or 0) >= t.max or p.banished[t.id] then return false end
  if t.hero and t.hero ~= G.hero then return false end
  if t.mastery and lg("m_" .. t.hero) < 2 then return false end
  if t.tier == "epic" and lg("t_" .. t.id) < 1 then return false end
  if t.needs == "ranged" and not Game.rangedHero() then return false end
  if t.needs == "rhythm" and not Game.rhythmOn() then return false end
  if t.stat then
    local gains, open = 0, 0
    for k, v in pairs(t.stat) do
      if v > 0 then
        gains = gains + 1
        local d = D.statById[k]
        local full = (k == "armor" and tstat("armor") >= D.TALENT_ARMOR_CAP) or (d and d.cap and Game.stat(k) >= d.cap)
        if not full then open = open + 1 end
      elseif (k == "maxhp" and p.maxhp + v < Game.MIN_HP) or (k == "maxen" and p.maxen + v < Game.MIN_EN)
        or (k == "light" and Game.stat("light") + v < Game.MIN_LIGHT) then return false end
    end
    if gains > 0 and open == 0 and not t.flag then return false end   -- every stat it raises is at its cap
  end
  return true
end
-- n cards (3, or 4 with Legacy's Fourth Card). only: deal this tier alone (Head Start)
function Game.dealTalents(only)
  local p = G.p
  local n = 3 + (lg("fourth") >= 1 and 1 or 0)
  local luck = Game.stat("luck")
  local rare = Game.TIER_ODDS.rare + Game.LUCK_RARE * luck + Game.SHARP_RARE * lg("sharpdeal")
  local epic = Game.TIER_ODDS.epic + Game.LUCK_EPIC * luck
  local barg = Game.TIER_ODDS.bargain
  local mile = not only and Game.milestone(p.lv)
  local picked, out, groups, bargains = {}, {}, {}, 0
  local function pool(tier, lastGroup)
    local list, total = {}, 0
    for _, t in ipairs(D.talents) do
      if t.tier == tier and not picked[t.id] and t.group ~= lastGroup and Game.talentOk(t) then
        local w = t.half and 0.5 or 1
        list[#list + 1] = { t, w }; total = total + w
      end
    end
    return list, total
  end
  for i = 1, n do
    local tier
    if only then tier = only
    elseif mile and i == 1 then tier = "hero"
    else
      local r = rnd() * 100
      tier = r < epic and "epic" or r < epic + barg and "bargain" or r < epic + barg + rare and "rare" or "common"
      if mile and tier == "common" then tier = "rare" end
      if tier == "bargain" and bargains >= 1 then tier = "rare" end
    end
    -- the last card never makes the hand all one group
    local same = i == n and #out >= 2 and groups[1] or nil
    if same then for _, g in ipairs(groups) do if g ~= same then same = nil break end end end
    local list, total = pool(tier, same)
    for _, fall in ipairs { "rare", "common", "bargain", "epic", "hero" } do   -- an empty tier: the next that has a card
      if total > 0 then break end
      if fall ~= tier and not (fall == "bargain" and bargains >= 1) and not (only and fall ~= only) then list, total = pool(fall, same) end
    end
    if total == 0 and same then
      list, total = pool(tier, nil)
      if total == 0 and not only then list, total = pool("common", nil) end
      if total == 0 and not only then list, total = pool("rare", nil) end
    end
    if total > 0 then
      local r = rnd() * total
      for _, e in ipairs(list) do
        r = r - e[2]
        if r <= 0 then
          local t = e[1]
          picked[t.id] = true; out[#out + 1] = t.id; groups[#groups + 1] = t.group
          if t.tier == "bargain" then bargains = bargains + 1 end
          break
        end
      end
    end
  end
  return out
end
function Game.takeTalent(id)
  local t, p = D.talentById[id], G.p
  p.talents[id] = (p.talents[id] or 0) + 1
  for k, v in pairs(t.stat or {}) do
    if k == "maxhp" then
      p.maxhp = math.max(Game.MIN_HP, p.maxhp + v)
      p.hp = v > 0 and math.min(p.maxhp, p.hp + v) or math.min(p.hp, p.maxhp)
    elseif k == "maxen" then
      p.maxen = math.max(Game.MIN_EN, p.maxen + v)
      p.en = v > 0 and math.min(p.maxen, p.en + v) or math.min(p.en, p.maxen)
    elseif k == "maxmana" then p.maxMana = p.maxMana + v; p.mana = p.mana + v end
    p.tstat[k] = (p.tstat[k] or 0) + v
  end
  p.taken[#p.taken + 1] = id
  if p.talents[id] >= 5 then G.feat.maxed = true end
  msg("Talent: " .. t.name .. (t.max > 1 and (" " .. p.talents[id]) or ""))
  if p.x then Game.fx.float(p.x, p.y - 0.6, t.name:upper(), D.tierCol[t.tier]); Game.computeFOV() end
  Game.fx.sfx("level")
end
-- The pick itself. The menu is the game's own (Game.ui.menu), drawn as cards by main.lua.
-- Reroll and Banish (Legacy) sit under the cards while any are left this run.
function Game.offerTalent()
  local p = G.p
  if (p.picks or 0) <= 0 then return false end
  p.offer = p.offer or Game.dealTalents(p.headPick and "common" or nil)
  if #p.offer == 0 then p.picks, p.offer, p.headPick = 0, nil, nil; return false end   -- every card held at its last rank
  local items = {}
  for _, id in ipairs(p.offer) do
    local t = D.talentById[id]
    local rank = p.talents[id] or 0
    items[#items + 1] = { label = t.name, card = t, tier = D.tierName[t.tier], col = D.tierCol[t.tier], desc = t.desc, cost = t.cost,
      rank = t.max > 1 and ("rank " .. (rank + 1) .. " of " .. t.max) or nil,
      act = function()
        if p.banishing then
          p.banishing = nil; p.banishes = p.banishes - 1; p.banished[id] = true
          msg(t.name .. " is struck from the cards")
          p.offer = nil
        else
          Game.takeTalent(id)
          p.picks, p.offer, p.headPick = p.picks - 1, nil, nil
        end
        Game.ui.close()
        if p.picks > 0 then Game.offerTalent() end
      end }
  end
  if (p.rerolls or 0) > 0 and not p.banishing then
    items[#items + 1] = { label = "Reroll", right = p.rerolls .. " left", desc = "Deal these cards again", extra = true,
      act = function() p.rerolls = p.rerolls - 1; p.offer = nil; Game.ui.close(); Game.offerTalent() end }
  end
  if (p.banishes or 0) > 0 then
    items[#items + 1] = { label = p.banishing and "Keep them all" or "Banish", right = p.banishes .. " left", extra = true,
      desc = p.banishing and "Back to choosing a talent" or "Then pick a card: it is never dealt again this run, and the cards are dealt anew",
      act = function() p.banishing = not p.banishing or nil; Game.ui.close(); Game.offerTalent() end }
  end
  Game.ui.menu { title = p.banishing and "Banish which?" or (p.headPick and "Head Start" or ("Level " .. p.lv)),
    hint = p.banishing and "It will not be dealt again" or "Choose a talent", items = items, cards = true, locked = true }
  return true
end

-- THREAT -------------------------------------------------------------------------
-- Foes grow with how far the run has gone, never with the hero: by depth within a
-- level, by the level itself (TIER_HP, as before), and by every level already cleared
-- in this run (the journey). A fresh hero starting on a late level meets only the
-- level's own step. Health grows faster than damage. (Game.TIER_HP is set below.)
Game.DEPTH_HP, Game.JOURNEY_HP, Game.BOSS_JOURNEY_HP = 0.04, 0.20, 0.10
Game.JOURNEY_ELITE = 0.05   -- more elites per level cleared
function Game.journey() return G and G.levelsCleared or 0 end
function Game.threat(depth)
  local d, j, tier = (depth or G.depth or 1) - 1, Game.journey(), Game.tier()
  -- boss: a boss's own multiplier. It always stands on the last depth, so the depth
  -- step is left out for it (a first run's boss is as it always was) and the journey counts for more
  local base = 1 + Game.TIER_HP * tier + Game.JOURNEY_HP * j
  return { hp = base + Game.DEPTH_HP * d, boss = base + Game.BOSS_JOURNEY_HP * j,
    dmg = math.floor((d + 1) / 3) + Game.tierDmg() + j, elite = Game.JOURNEY_ELITE * j }
end

-- the slot an item is worn in; the wand is held in the shield hand.
-- Daggers have their own equipped projectile slot (p.dagger) in addition to
-- being usable as p.weapon when no other main weapon is in hand.
local SLOT = { weapon = "weapon", bow = "bow", shield = "shield", armor = "armor", wand = "wand", lantern = "lantern", grapple = "grapple" }
-- the off hand holds one of these at a time
local OFFHAND = { shield = true, wand = true, lantern = true }
function Game.slotOf(it)
  if it.id == "dagger" then return "dagger" end
  return SLOT[D.items[it.id].kind]
end

local function addItem(it)
  local p = G.p
  if it.id == "gold" then p.gold = p.gold + it.n; return true end
  local d = D.items[it.id]
  if d.kind == "relic" then takeRelic(it); return true end
  if d.kind == "enchant" then return Game.takeEnchant(it) end
  if d.kind == "pack" then   -- worn at once on the back; no slot, stays for the run
    p.pack = true
    G.save.codex[it.id] = true
    Game.fx.float(p.x, p.y - 0.6, "+" .. Game.PACK_SLOTS .. " BAG SLOTS", C.gold)
    return true
  end
  if d.stack then
    local e = has(it.id)
    if e then e.n = e.n + it.n; return true end
  end
  -- the Warrior's daggers stack in one slot (one stack per plus); the stack shares
  -- one durability, and a worn-out dagger just leaves the stack one shorter
  if it.id == "dagger" and Game.hero().throws then
    for _, e in ipairs(p.bag) do
      if e.id == "dagger" and (e.plus or 0) == (it.plus or 0) then
        e.n = e.n + (it.n or 1)
        if not p.dagger then e.eq = true; p.dagger = e end
        if not p.weapon then e.eq = true; p.weapon = e end
        return true
      end
    end
  end
  if #p.bag >= Game.bagCap() then return false end
  p.bag[#p.bag + 1] = it
  G.save.codex[it.id] = true
  if it.id == "dagger" and not Game.hero().fists then   -- the Monk keeps his hands free
    if not p.dagger then it.eq = true; p.dagger = it end
    if not p.weapon then it.eq = true; p.weapon = it end
  end
  return true
end
Game.addItem = addItem

function Game.daggerCount()
  local n = 0
  if G and G.p then
    for _, it in ipairs(G.p.bag) do if it.id == "dagger" then n = n + (it.n or 1) end end
  end
  return n
end

-- Sets an item down on the nearest free tile to (x, y), nearest ring first.
-- Tiles that can be walked to from (x, y) without leaving the 7x7 block win, so
-- loot does not land on the far side of a wall. If none is free it takes any
-- free tile, searching further out, and returns nil only if there is none.
local DROP_ON = { floor = true, grass = true, rubble = true, dooropen = true, beach = true, ash = true }
local DROP_R, DROP_FAR = 3, 6
local function dropNear(x, y, it)
  local m = G.map
  -- flood the walkable tiles around (x, y), which may itself be a chest or a wall
  local reach, q, qi = { [idx(x, y)] = true }, { x, y }, 1
  while qi < #q do
    local cx, cy = q[qi], q[qi + 1]; qi = qi + 2
    for k = 1, 4 do
      local nx, ny = cx + (k == 1 and 1 or k == 2 and -1 or 0), cy + (k == 3 and 1 or k == 4 and -1 or 0)
      if math.abs(nx - x) <= DROP_R and math.abs(ny - y) <= DROP_R and nx >= 1 and ny >= 1 and nx <= m.w and ny <= m.h then
        local i = idx(nx, ny)
        if not reach[i] and Gen.walk[m.t[i]] then reach[i] = true; q[#q + 1] = nx; q[#q + 1] = ny end
      end
    end
  end
  for pass = 1, 2 do
    for r = 0, pass == 1 and DROP_R or DROP_FAR do
      for dy = -r, r do for dx = -r, r do
        local nx, ny = x + dx, y + dy
        if nx >= 1 and ny >= 1 and nx <= m.w and ny <= m.h then
          local i = idx(nx, ny)
          if DROP_ON[m.t[i]] and not G.items[i] and (pass == 2 or reach[i]) then G.items[i] = it; return true end
        end
      end end
    end
  end
end

-- FIELD OF VIEW (recursive shadowcasting) ----------------------------
local mult = { { 1, 0, 0, -1, -1, 0, 0, 1 }, { 0, 1, -1, 0, 0, -1, 1, 0 }, { 0, 1, 1, 0, 0, -1, -1, 0 }, { 1, 0, 0, 1, -1, 0, 0, -1 } }
local function castLight(cx, cy, row, startS, endS, radius, xx, xy, yx, yy)
  if startS < endS then return end
  local r2 = radius * radius
  local newStart
  for j = row, radius do
    local dx, dy = -j - 1, -j
    local blocked = false
    while dx <= 0 do
      dx = dx + 1
      local X, Y = cx + dx * xx + dy * xy, cy + dx * yx + dy * yy
      local lS, rS = (dx - 0.5) / (dy + 0.5), (dx + 0.5) / (dy - 0.5)
      if startS < rS then
      elseif endS > lS then break
      else
        local inb = X >= 1 and Y >= 1 and X <= G.map.w and Y <= G.map.h
        if inb and dx * dx + dy * dy < r2 then
          local i = idx(X, Y); G.vis[i] = true; G.seen[i] = true
        end
        local op = (not inb) or Gen.opaque[G.map.t[idx(X, Y)]] or (G.smoke and G.smoke[idx(X, Y)])
        if blocked then
          if op then newStart = rS
          else blocked = false; startS = newStart end
        elseif op and j < radius then
          blocked = true
          castLight(cx, cy, j + 1, startS, lS, radius, xx, xy, yx, yy)
          newStart = rS
        end
      end
    end
    if blocked then break end
  end
end

-- Hooded Lantern: hood open +4 light, closed -1 (and quieter, see monstersTurn)
Game.LANTERN_OPEN, Game.LANTERN_CLOSED, Game.LANTERN_FLOOR_R = 4, -1, 6
Game.SIGHT = 11   -- field-of-view radius in tiles (light past this is never seen)
-- noLantern: the radius as if no lantern were held (the camera frames the
-- lantern's extra reach against this, see render.lua lanternZoom)
function Game.lightRadius(noLantern)
  local l = not noLantern and G.p.lantern
  local v = 6 + (G.legacy.lantern or 0) + (has("cinder") and 2 or 0) + tstat("light")
  if noLantern then return math.max(Game.MIN_LIGHT, v) end
  return math.max(Game.MIN_LIGHT, v + (l and (l.closed and Game.LANTERN_CLOSED or Game.LANTERN_OPEN) or 0))
end

function Game.computeFOV()
  local p = G.p
  G.vis = {}
  local i0 = idx(p.x, p.y); G.vis[i0] = true; G.seen[i0] = true
  for oct = 1, 8 do castLight(p.x, p.y, 1, 1.0, 0.0, Game.SIGHT, mult[1][oct], mult[2][oct], mult[3][oct], mult[4][oct]) end
  -- a pyramid towers over its own faces: seeing any block shows the whole thing
  if G.map.ph then
    local q = {}
    for i in pairs(G.vis) do if G.map.t[i] == "pyramid" then q[#q + 1] = i end end
    local h = 1
    while q[h] do
      local i = q[h]; h = h + 1
      local x, y = (i - 1) % G.map.w + 1, math.floor((i - 1) / G.map.w) + 1
      for dy = -1, 1 do for dx = -1, 1 do
        local j = idx(x + dx, y + dy)
        if tile(x + dx, y + dy) == "pyramid" and not G.vis[j] then G.vis[j] = true; G.seen[j] = true; q[#q + 1] = j end
      end end
    end
  end
  -- light
  local L = {}
  local pr = Game.lightRadius()
  local function addSource(sx, sy, r, power)
    for y = sy - r, sy + r do for x = sx - r, sx + r do
      if x >= 1 and y >= 1 and x <= G.map.w and y <= G.map.h then
        local i = idx(x, y)
        if G.vis[i] then
          local d = math.sqrt((x - sx) ^ 2 + (y - sy) ^ 2)
          if d < r then
            local v = power * (1 - d / r) ^ 1.2
            if v > (L[i] or 0) then L[i] = v end
          end
        end
      end
    end end
  end
  addSource(p.x, p.y, pr + 1, 1)
  for _, s in ipairs(G.sources) do
    if math.abs(s.x - p.x) < 20 and math.abs(s.y - p.y) < 14 then addSource(s.x, s.y, s.r, s.p) end
  end
  for i in pairs(G.fire) do   -- flames light what's around them
    local fx, fy = (i - 1) % G.map.w + 1, math.floor((i - 1) / G.map.w) + 1
    if math.abs(fx - p.x) < 20 and math.abs(fy - p.y) < 14 then addSource(fx, fy, Game.FIRE_LIGHT_R, 0.85) end
  end
  for i, it in pairs(G.items) do   -- a Hooded Lantern set down on the floor stays lit
    if it.id == "lantern" and not it.closed then
      addSource((i - 1) % G.map.w + 1, math.floor((i - 1) / G.map.w) + 1, Game.LANTERN_FLOOR_R, 0.9)
    end
  end
  if D.outdoor[G.map.biome] then -- pale daylight under the canopy, moonlight on the sand
    for i in pairs(G.vis) do L[i] = math.max(L[i] or 0, 0.3) end
  end
  G.light = L
  -- reveal traps
  for dy = -2, 2 do for dx = -2, 2 do
    local x, y = p.x + dx, p.y + dy
    if tile(x, y) == "trap" and not G.trapSeen[idx(x, y)] then
      local d = cheb(0, 0, dx, dy)
      if rnd() < (d <= 1 and 0.6 or 0.15) then G.trapSeen[idx(x, y)] = true; msg("You spot a trap") end
    end
  end end
  for _, m in ipairs(G.mons) do if G.vis[idx(m.x, m.y)] then G.save.codex[m.def.id] = true end end
end

-- LEVEL SETUP ----------------------------------------------------------
-- PROGRESSION: each level is a step harder than the one before (I easiest, V
-- hardest), whether you start there or carry a hero through from level I.
-- Foes get TIER_HP more health and TIER_XP more experience a level, and hit
-- harder by 1 every two levels (II and III +1, IV and V +2). On top of that comes the
-- run's own growth, by depth and by levels cleared (Game.threat, THREAT above).
Game.TIER_HP, Game.TIER_XP = 0.12, 0.12
function Game.tier() return (G and G.level or 1) - 1 end
function Game.tierDmg() return math.floor((Game.tier() + 1) / 2) end
-- what every foe's blow or shot adds: the level's step, and 1 for each level cleared in this run
function Game.threatDmg() return Game.tierDmg() + (G and G.levelsCleared or 0) end
local function spawnMon(def, x, y, plus)
  plus = plus or 0
  local m = { def = def, x = x, y = y, rx = x, ry = y, plus = plus, awake = false, stun = 0, tick = 0,
    flash = 0 }
  local th = Game.threat()
  m.hp = math.floor(def.hp * (1 + 0.5 * plus) * (def.ai == "boss" and th.boss or th.hp))
  m.maxhp = m.hp
  G.mons[#G.mons + 1] = m
  G.monAt[idx(x, y)] = m
  return m
end
Game.spawnMon = spawnMon   -- test hooks (GD_KILLCAM) only

function Game.level() return D.levels[G.level or 1] end

Game.ENTER_TRIES = 10   -- floors built before one whose way is walled off is let through (never seen in testing)
function Game.enter(depth)
  G.depth = depth
  local m = Gen.make(depth, G.level)
  G.map = m
  G.mons, G.monAt, G.items, G.seen, G.vis, G.light, G.trapSeen, G.shops, G.used = {}, {}, {}, {}, {}, {}, {}, {}, {}
  G.smoke, G.snares, G.salt, G.lure = {}, {}, nil, nil   -- smoke clouds, set snares, a salt ring, a ringing bell
  G.toxic, G.aim = {}, nil   -- the poisoned part of the smoke (Poison Bomb); an oil flask being aimed
  G.fire, G.cracks, G.altars = {}, {}, {}   -- burning tiles (turns left), blows a cracked wall has taken, each altar's offer
  G.vault, G.grave = nil, nil
  G.stoneUsed, G.windUsed = nil, nil   -- Stoneskin and Second Wind: once a floor
  G.omen = Game.rollOmen(m)   -- before the spawns: some omens change them
  if G.omen and G.omen.id == "blackout" then   -- every torch out, every brazier cold
    for i, t in ipairs(m.t) do if t == "torch" then m.t[i] = "wall" elseif t == "brazier" then m.t[i] = "statue" end end
  end
  local p = G.p
  p.x, p.y, p.rx, p.ry = m.start.x, m.start.y, m.start.x, m.start.y
  if not G.enterTries and (depth > 1 or (G.levelsCleared or 0) > 0) then   -- a new floor (not the run's first, not a rebuild)
    local breath = G.legacy.breath or 0   -- Legacy: Deep Breath
    if breath > 0 then p.hp = math.min(p.maxhp, p.hp + math.floor(p.maxhp * 0.10 * breath)) end
    if Game.talent("fletch") then addItem(Game.newItem("arrows", 3)) end
  end
  local free = Gen.freeCells(m)
  local fi = 1
  local function nextFree(minD)
    while fi <= #free do
      local c = free[fi]; fi = fi + 1
      local d = m.dist0[idx(c.x, c.y)]
      if d and d >= minD and not G.monAt[idx(c.x, c.y)] and not G.items[idx(c.x, c.y)] then return c end
    end
  end
  local lvl = G.level or 1
  if m.boss then
    spawnMon(D.monById[Game.level().boss], m.boss.x, m.boss.y).awake = false
    local guards = Game.level().guards
    for _ = 1, Game.BOSS_GUARDS do
      local c = nextFree(8); if c then spawnMon(D.monById[guards[rnd(#guards)]], c.x, c.y) end
    end
  else
    local pool = {}
    for _, d in ipairs(D.monsters) do
      if (d.lv or 1) == lvl and d.d[1] <= depth and depth <= d.d[2] then pool[#pool + 1] = d end
    end
    for _ = 1, 9 + depth * 2 do
      local c = nextFree(9)
      if c then
        local r = rnd()
        local el = Game.threat().elite   -- more elites the further the run has come
        local mo = spawnMon(pool[rnd(#pool)], c.x, c.y, r < 0.03 + el * 0.3 and 2 or (r < 0.14 + el and 1 or 0))
        if mo.plus > 0 then Game.rollAffixes(mo) end   -- elites carry a named trait (two at +2)
      end
    end
    Game.omenSpawns(pool, nextFree)
  end
  for _ = 1, 5 + rnd(3) do local c = nextFree(4); if c then G.items[idx(c.x, c.y)] = rollLoot() end end
  for _ = 1, 6 do local c = nextFree(4); if c then G.items[idx(c.x, c.y)] = { id = "gold", n = Game.coins(rnd(4, 9) + depth * 2) } end end
  Game.setupFloor(nextFree)   -- omen features, the secret room, the sealed vault, a fallen hero's grave
  -- the last check before the floor opens: from the start, the hero can reach the exit (or the boss)
  -- and everything to use or pick up. Props in the way are toppled; if walls are, build it again.
  if not Gen.repair(m, p.x, p.y, G.items) then
    G.enterTries = (G.enterTries or 0) + 1
    if G.enterTries < Game.ENTER_TRIES then return Game.enter(depth) end
  end
  G.enterTries = nil
  m.dist0 = Gen.bfs(m, m.start.x, m.start.y)
  G.sources = {}
  for y = 1, m.h do for x = 1, m.w do
    local t = m.t[idx(x, y)]
    if t == "torch" then G.sources[#G.sources + 1] = { x = x, y = y, r = 6, p = 0.95 }
    elseif t == "mushroom" then G.sources[#G.sources + 1] = { x = x, y = y, r = 4, p = 0.6 }
    elseif t == "lava" then G.sources[#G.sources + 1] = { x = x, y = y, r = 4, p = 0.8 }
    elseif t == "brazier" then G.sources[#G.sources + 1] = { x = x, y = y, r = 5, p = 0.9 }
    elseif t == "shrine" then G.sources[#G.sources + 1] = { x = x, y = y, r = 4, p = 0.7 }
    elseif t == "altar" then G.sources[#G.sources + 1] = { x = x, y = y, r = 4, p = 0.65 }
    elseif t == "camp" then G.sources[#G.sources + 1] = { x = x, y = y, r = 5, p = 0.9 } end
  end end
  G.areaT = 5
  G.snap = true
  if G.p.curses.eyes then Game.chart(); for _, mo in ipairs(G.mons) do mo.awake = true end end   -- Eyes of the Deep
  Game.computeFOV()
  msg(m.name)
  if G.omen then msg("Omen: " .. G.omen.name .. ". " .. G.omen.desc) end
  Game.fx.sfx("stairs")
end

function Game.hero() return D.heroById[G.hero or "warrior"] end

-- hero: "warrior" (default), "mage", "amazon", "hook" or "monk" (D.heroes)
function Game.newRun(save, level, hero)
  local lg = save.legacy
  local h = D.heroById[hero or "warrior"] or D.heroes[1]
  G = { save = save, legacy = lg, turn = 0, log = {}, message = "", msgT = 0, kills = 0, level = level or 1, hero = h.id }
  local p = { hp = h.hp + 4 * (lg.vigor or 0), en = h.en + (lg.stamina or 0), lv = 1, xp = 0, gold = 0, hunger = 0,
    bag = {}, poison = 0, slow = 0, regen = 0, burn = 0, enTick = 0, brace = false, flash = 0, hop = 0,
    relics = {}, ench = {}, mana = h.mana or 0, maxMana = h.mana or 0, manaTick = 0, hero = h.id,
    fury = 0, furyIdle = 0, berserk = 0, wet = 0, curses = {},
    talents = {}, tstat = {}, taken = {}, banished = {}, picks = 0, steps = 0,
    rerolls = lg.reroll or 0, banishes = lg.banish or 0 }
  p.maxhp, p.maxen = p.hp, p.en
  p.gold = Game.PURSE * (lg.purse or 0)
  G.p = p
  G.feat, G.bossKills, G.clearedSet = {}, 0, {}
  local mastery = lg["m_" .. h.id] or 0
  for i, id in ipairs(h.kit) do
    local it = Game.newItem(id)
    if i == 1 and (lg.armory or 0) >= 1 then
      if id == "dagger" then
        it = Game.newItem("sword")
        if lg.armory >= 2 then it.plus = 1 end
      elseif id == "sword" then
        it.plus = lg.armory
      end
    end
    if h.kitPlus and h.kitPlus[it.id] then it.plus = math.max(it.plus or 0, h.kitPlus[it.id]) end
    -- Mastery 1: the Mage's wand a plus better, the Amazon's bow longer-lived, the Warrior one more dagger
    if mastery >= 1 then
      if h.id == "mage" and it.id == "wand" then it.plus = (it.plus or 0) + 1 end
      if h.id == "amazon" and it.id == "bow" and it.dur then it.dur = math.floor(it.dur * 1.25) end
      if h.id == "warrior" and it.id == "dagger" then it.n = it.n + 1 end
    end
    if it.id == "dagger" and h.throws then it.n = it.n + (lg.quiver or 0) end   -- Legacy: Quiver
    p.bag[#p.bag + 1] = it
    if it.id == "dagger" then
      if not p.dagger then p.dagger = it; it.eq = true end
      if not p.weapon then p.weapon = it; it.eq = true end
    else
      local slot = Game.slotOf(it)
      if slot and not p[slot] then p[slot] = it; it.eq = true end
    end
  end
  if p.weapon and p.weapon.id ~= "dagger" and p.dagger == p.weapon then p.dagger = nil end
  if h.fists and (lg.armory or 0) >= 1 then   -- Armory, for the Monk: Brass Knuckles +1, then +2
    local k = Game.newItem("knuckles")
    k.plus = lg.armory
    addItem(k); p.weapon = k; k.eq = true
  end
  if h.arrows then addItem(Game.newItem("arrows", h.arrows + 3 * (lg.quiver or 0))) end
  addItem(Game.newItem("food", 2 + (lg.larder or 0)))
  addItem(Game.newItem("medicine", 1 + (lg.larder or 0)))
  -- Legacy kit: a Bolas for heroes with nothing to throw, oil and smoke, a key, an heirloom charm
  if (lg.quiver or 0) > 0 and not h.arrows and not h.throws then addItem(Game.newItem("bolas", lg.quiver)) end
  if (lg.tinder or 0) >= 1 then addItem(Game.newItem("oil")) end
  if (lg.tinder or 0) >= 2 then addItem(Game.newItem("smoke")) end
  if (lg.locks or 0) >= 1 then addItem(Game.newItem("key")) end
  if (lg.heirloom or 0) >= 1 then
    local charms = {}
    for _, l in ipairs(D.loot) do
      local d = D.items[l[1]]
      if d.kind == "charm" and (not d.lv or d.lv == G.level) then charms[#charms + 1] = l[1] end
    end
    table.sort(charms)
    if #charms > 0 then addItem(Game.newItem(charms[rnd(#charms)])) end
  end
  if (lg.headstart or 0) >= 1 then p.picks, p.headPick = 1, true end   -- Head Start: a Common pick before the first step
  Game.enter(1)
  return G
end

-- COMBAT ---------------------------------------------------------------
Game.XP_PER_LEVEL = 40
Game.LEVEL_HP = 3          -- max health gained per level (the rest is chosen: a talent every level)
Game.PURSE = 25            -- coins per rank of Legacy's Purse
Game.BOSS_GUARDS = 6
-- xp to climb from level lv to the next (the HUD shows the same figure)
function Game.xpNeed(lv) return Game.XP_PER_LEVEL * lv end
local function gainXP(n)
  local p = G.p
  p.xp = p.xp + math.floor(n * Game.stat("xp") / 100 + 0.5)
  while p.xp >= Game.xpNeed(p.lv) do
    p.xp = p.xp - Game.xpNeed(p.lv)
    p.lv = p.lv + 1
    p.maxhp = p.maxhp + Game.LEVEL_HP
    p.hp = math.min(p.maxhp, p.hp + math.floor(p.maxhp / 2))
    msg("Reached level " .. p.lv)
    Game.fx.float(p.x, p.y, "LEVEL UP", C.yellow)
    Game.fx.sfx("level")
    Game.fx.levelup(p.lv)   -- with the new level: a real level up (the Ankh's gold pulse passes none)
    p.blast = true          -- the blast of light throws back every foe in sight (levelBlast, at the end of this turn)
    p.picks = p.picks + 1   -- and a talent to choose (Game.offerTalent, opened once the level-up cinematic lets go)
  end
end

Game.grantXP = gainXP   -- tests (GD_LEVELUP)

-- A snapshot of a kill for the cinematic kill cam (cine.lua). Render-side only:
-- returns true when a kill cam claims the moment (then its gibs replace the burst).
local function killEvent(m)
  local h = hitCtx or { kind = "melee" }
  local dx, dy = h.dx, h.dy
  if not dx or (dx == 0 and dy == 0) then dx, dy = m.x - G.p.x, m.y - G.p.y end
  local near = {}   -- loot already lying around, so the kill cam only hides what this kill drops
  for yy = m.y - 1, m.y + 1 do for xx = m.x - 1, m.x + 1 do
    if xx >= 1 and yy >= 1 and xx <= G.map.w and yy <= G.map.h then
      local it = G.items[idx(xx, yy)]
      if it then near[it] = true end
    end
  end end
  return { id = Game.monArt(m), g = m.def.g, col = m.def.col, x = m.x, y = m.y, rx = m.rx, ry = m.ry,
    boss = m.def.ai == "boss", plus = m.plus, name = Game.monName(m), dmg = m.lastDmg or 0,
    kind = h.kind, weapon = h.weapon, dx = dx, dy = dy, sneak = m.lastSneak, turn = G.turn, before = near }
end

-- the stacked-glyph design a monster is drawn with: its own, or (a Revenant) its hero's
function Game.monArt(m) return m.def.art or m.def.id end

local function killMon(m)
  for i, o in ipairs(G.mons) do if o == m then table.remove(G.mons, i) break end end
  G.monAt[idx(m.x, m.y)] = nil
  local filmed = Game.fx.kill(killEvent(m))
  -- thrown daggers always drop when the foe falls (100% chance); the Amazon recovers 90% of her arrows
  if m.stuck then
    for _, it in ipairs(m.stuck) do dropNear(m.x, m.y, it) end
    m.stuck = nil
  end
  if m.arrows then
    -- the Amazon recovers 90% of arrows from a fallen foe innately. The Huntress Knife (75% for anyone
    -- holding it) is out of the loot table for now: only she could find it, and her own rate is higher
    local rate = Game.talent("fletch") and 1 or G.hero == "amazon" and Game.AMAZON_ARROW_RECOVER or (Game.relic("huntknife") and Game.ARROW_RECOVER)
    if rate then
      local n = 0
      for _ = 1, m.arrows do if rnd() < rate then n = n + 1 end end
      if n > 0 then dropNear(m.x, m.y, Game.newItem("arrows", n)) end
    end
    m.arrows = nil
  end
  G.kills = G.kills + 1
  Game.onKill(m)   -- affixes, revenants, hunters, vault waves, Fury (NEW MECHANICS below)
  -- unfilmed: it bursts where it stood, once any shot still flying at it lands
  if not filmed then Game.fx.burst(m.x, m.y, m.def.g, m.def.col, nil, { id = Game.monArt(m), rx = m.rx, ry = m.ry, boss = m.def.ai == "boss" }) end
  msg(Game.monName(m) .. " died")
  -- experience rises in step with the foes' health (Game.threat), so the pace of levels holds
  gainXP(math.floor(m.def.xp * (1 + 0.5 * m.plus) * (Game.threat().hp + (Game.TIER_XP - Game.TIER_HP) * Game.tier())))
  if has("fang") then G.p.hp = math.min(G.p.maxhp, G.p.hp + 1) end
  if Game.talent("thirst") then G.p.hp = math.min(G.p.maxhp, G.p.hp + Game.talent("thirst")) end
  if m.def.ai == "boss" then
    G.bossKills = (G.bossKills or 0) + 1
    dropNear(m.x, m.y, Game.newItem(m.def.drop or "sunstone"))
    msg(m.def.fallMsg or "Something gleams")
    Game.fx.shake(8)
  else
    local r = rnd()
    if r < 0.30 then dropNear(m.x, m.y, { id = "gold", n = Game.coins(rnd(3, 8) + G.depth * 2 + m.plus * 10) })
    elseif r < 0.42 + m.plus * 0.3 + Game.SCAVENGE * (Game.talent("scavenge") or 0) then dropNear(m.x, m.y, m.plus > 0 and rnd() < 0.4 and Game.newItem("key") or rollLoot()) end
  end
end

-- SNEAKING -------------------------------------------------------------
-- A step taken at least SNEAK_GAP real seconds after the previous one is a
-- sneaking step; waiting is silent too, attacking never is. While sneaking,
-- sleeping monsters stay asleep, and the first hit on a sleeper does double damage.
Game.SNEAK_GAP = 1.0
local function now() return love and love.timer and love.timer.getTime() or 0 end
function Game.sneaking() return G and G.p and G.p.sneak or false end

-- true while The Hook's free critical lands (set by attack): hurtMon marks the hit for the kill cam
local critHit = false
-- true while one of the hero's own strikes lands (attack, an arrow, a bolt, a thrown
-- dagger): hurtMon then lays the hero's enchantments on a foe that survives it
local enchanting = false
local RANGED_KIND = { bow = true, wand = true, throw = true, oil = true, reflect = true }
local NO_CRIT_KIND = { fire = true, boulder = true, shock = true }   -- the world's blows never roll a kill cam
-- RHYTHM (docs/rhythm-design.md): a blow or shot the hero lands on the beat hits
-- harder. Game.beat() judges the action now: true on the beat, false off, nil when
-- there is no beat (rhythm off, no beat map, a cinematic). main.lua wires it to rhythm.lua.
Game.ON_BEAT_DMG = 1.5
Game.BEAT_CRIT = 10   -- in a hundred: added to the weapon's critical chance on the beat
-- CRITICALS: every weapon has its own chance in a hundred (D.items[id].crit) that a
-- blow or shot lands as a critical: double damage, CRITICAL over the foe, and it
-- counts as a critical for the kill cam. Each +1 on the weapon adds PLUS_CRIT more.
-- The Monk's fists keep their own roll (FIST_CRIT); The Hook's follow-through is always one.
Game.PLUS_CRIT, Game.BARE_CRIT = 5, 4
function Game.critChance(item, onBeat)
  local base = item and D.items[item.id] and D.items[item.id].crit or Game.BARE_CRIT
  local c = base + Game.PLUS_CRIT * (item and item.plus or 0) + Game.stat("crit")
  return math.min(D.statById.crit.cap, c) + (onBeat and Game.beatCrit() or 0)
end
-- the Conductor (an Epic talent) gets more from the beat
Game.CONDUCT_CRIT, Game.CONDUCT_DMG = 20, 1.75
function Game.beatCrit() return Game.talent("conduct") and Game.CONDUCT_CRIT or Game.BEAT_CRIT end
function Game.beatDmg() return Game.talent("conduct") and Game.CONDUCT_DMG or Game.ON_BEAT_DMG end
function Game.critMul() return Game.stat("critmul") end
Game.SCAVENGE, Game.OPPORTUNE, Game.RUNUP_STEPS, Game.RUNUP_DMG = 0.15, 1.5, 3, 2
Game.WIND_AT, Game.WIND_HEAL = 0.25, 0.30   -- Second Wind
Game.beat = function() return nil end
local inWorld = false   -- the world's turn (endTurn): its burns and poisons are never on-beat blows
-- Only the hero's own blow or shot earns the beat's bonus and the weapon's critical:
-- strike() marks the next hurtMon as one. What follows from it (a knock-back's slam,
-- a slide into a foe, burns, poison) goes through hurtMon plain and never does.
local direct = false
local function hurtMon(m, dmg, quiet)
  local kind = hitCtx and hitCtx.kind
  local beatCrit = false
  local own = direct and not inWorld
  direct = false
  local struck = own and (kind == "bow" or kind == "wand" or kind == "throw" or (kind == "melee" and hitCtx.weapon ~= "fists"))
  local onBeat = own and (kind == "melee" or RANGED_KIND[kind]) and Game.beat()
  if onBeat then dmg = math.ceil(dmg * Game.beatDmg()) end
  -- Opportunist: a foe that can't answer takes half as much again
  if own and Game.talent("opport") and (m.stun > 0 or (m.root or 0) > 0 or (m.slowed or 0) > 0) then dmg = math.ceil(dmg * Game.OPPORTUNE) end
  -- the weapon's critical roll (the Monk's fists and The Hook's follow-through have their own)
  if struck and not critHit and m.awake and rnd(100) <= Game.critChance(hitCtx.item, onBeat) then
    beatCrit = true
    dmg = math.floor(dmg * Game.critMul())
  end
  -- Lucky Star: a critical shakes coins loose
  if own and (beatCrit or critHit) and Game.talent("star") then dropNear(m.x, m.y, { id = "gold", n = Game.coins(rnd(2, 4) + G.depth) }) end
  if onBeat or beatCrit then
    Game.fx.float(m.x, m.y - 0.9, (onBeat and beatCrit) and "ON BEAT  CRITICAL" or onBeat and "ON BEAT" or "CRITICAL", C.gold)
  end
  if m.affix then
    if m.affix.burning and kind == "fire" then return false end
    if m.affix.ironhide and not (hitCtx and hitCtx.sunder) then   -- shrugs off the first blow, then takes 1 less (a Flail or Warpick goes through)
      if not m.shrugged then
        m.shrugged, m.flash, m.awake, m.forgot = true, 0.18, true, nil
        Game.fx.float(m.x, m.y, "SHRUG", C.steel)
        if not quiet then Game.fx.sfx("block") end
        return false
      end
      dmg = math.max(1, dmg - 1)
    end
    if m.affix.warded and RANGED_KIND[kind] then dmg = math.max(1, math.floor(dmg / 2)) end
  end
  if G.p.curses.glass and kind ~= "poison" and kind ~= "fire" and kind ~= "shock" then dmg = math.ceil(dmg * Game.GLASS) end
  m.lastDmg, m.lastSneak = dmg, (not m.awake or critHit or beatCrit) and not NO_CRIT_KIND[kind]
  m.hp = m.hp - dmg
  m.flash = 0.18
  m.awake, m.forgot = true, nil
  Game.fx.float(m.x, m.y, tostring(dmg), C.white)
  if m.hp <= 0 then killMon(m); return true end
  if enchanting then Game.enchantHit(m) end
  if not quiet then Game.fx.sfx("hit") end
end
-- the hero's own blow or shot on m: the one hurtMon that may crit or ride the beat
local function strike(m, dmg, quiet)
  direct = true
  return hurtMon(m, dmg, quiet)
end

local function wearWeapon(w, slot)
  if not w.dur then return end
  if Game.talent("steady") and rnd() < 0.5 then return end   -- Steady Hands: half the wear
  w.dur = w.dur - 1
  if w.dur <= 0 and (w.n or 1) > 1 then   -- one dagger of a stack wears out; the rest carry on
    w.n = w.n - 1; w.dur = D.items[w.id].dur
    msg(Game.itemName(w) .. " breaks. " .. w.n .. " left")
    Game.fx.sfx("break")
  elseif w.dur <= 0 then
    msg(Game.itemName(w) .. " breaks")
    Game.fx.sfx("break")
    for i, it in ipairs(G.p.bag) do if it == w then table.remove(G.p.bag, i) break end end
    G.p[slot] = nil
    if G.p.dagger == w then
      G.p.dagger = nil
      for _, it in ipairs(G.p.bag) do if it.id == "dagger" then it.eq = true; G.p.dagger = it; break end end
    end
    if slot == "weapon" and G.p.dagger then G.p.weapon = G.p.dagger end
  elseif w.dur == Game.LOW_DUR then msg(Game.itemName(w) .. " is about to break") end
end

-- SNARES & KNOCKBACK ------------------------------------------------------------
-- A snare the hero set (Snare Kit) springs when a monster steps on it.
Game.SNARE_KINDS = { "spike", "dart", "alarm" }
local function springSnare(m, i)
  local k = G.snares[i]
  if not k then return end
  G.snares[i] = nil
  Game.fx.sfx("trap")
  if k == "spike" then Game.fx.float(m.x, m.y - 0.6, "SPIKED", C.red); hurtMon(m, 4 + G.depth)
  elseif k == "dart" then
    Game.fx.float(m.x, m.y - 0.6, "DARTED", C.lime)
    if not hurtMon(m, 2) then m.stun = math.max(m.stun, 2) end
  else
    msg("A snare bell rings")
    for _, o in ipairs(G.mons) do if cheb(o.x, o.y, m.x, m.y) <= 8 then o.awake = true end end
  end
end
Game.springSnare = springSnare

-- Maul: the struck foe flies KNOCK tiles along the blow. Something solid in
-- the way (wall, pillar, another monster, the hero) stops it: +KNOCK_SLAM
-- damage (to both monsters) and a 1-turn stun. Landing on lava sears it, a web
-- tangles it, a trap or a set snare springs on it. Heavy foes don't budge.
Game.KNOCK, Game.KNOCK_SLAM = 2, 3
-- FISTS: the Monk, bare-handed. A punch rolls FIST_DMG (plus half his level), costs 1
-- energy, and FIST_CRIT in a hundred land as a critical (double damage, CRITICAL, a
-- critical for the kill cam; CRANE_CRIT with the Crane Feather). Every punch that
-- doesn't kill knocks the foe back FIST_KNOCK tile, FIST_KNOCK_CRIT on a critical (or
-- a First Strike on an unaware foe). Driven into a wall, a pillar, a shut door or
-- another foe it stops dead: FIST_SLAM damage (PALM_SLAM with the Iron Palm), to both
-- foes, and a 1-turn stun. Heavy foes and bosses are not moved.
Game.FIST_DMG = { 3, 5 }
Game.FIST_CRIT, Game.CRANE_CRIT = 15, 30
Game.FIST_KNOCK, Game.FIST_KNOCK_CRIT = 1, 2
Game.FIST_SLAM, Game.PALM_SLAM = 3, 6
function Game.fists() return G and G.p and Game.hero().fists and Game.fistWeapon(G.p.weapon) or false end
function Game.fistCrit() return Game.relic("crane") and Game.CRANE_CRIT or Game.FIST_CRIT end
function Game.fistSlam() return Game.relic("ironpalm") and Game.PALM_SLAM or Game.FIST_SLAM end
-- WEAPON ATTACKS: every melee weapon strikes its own shape (docs/gameplay-systems.md,
-- "Weapon attacks"). On the beat each weapon's trick grows (the *_BEAT numbers).
Game.STUN_TURNS, Game.STUN_TURNS_BEAT = 1, 2            -- Mace: every hit stuns
Game.FLURRY, Game.FLURRY_BEAT = 2, 3                    -- Dagger: stabs at half damage on an aware foe
Game.ARC, Game.ARC_BEAT = 1, 2                          -- Scythe: squares either side of the one pressed
Game.PIERCE, Game.PIERCE_BEAT = 2, 3                    -- Spear: squares in a line
Game.KNOCK_BEAT = 3                                     -- Maul: knock-back on the beat
Game.LUNGE, Game.LUNGE_BEAT = 2, 3                      -- Rapier: how far away a foe can be lunged at
Game.LASH, Game.WHIP_SLOW, Game.WHIP_SLOW_BEAT = 2, 2, 4 -- Whip: reach, and turns a lashed foe is slowed
Game.MOMENTUM, Game.MOMENTUM_BEAT, Game.MOMENTUM_MAX = 2, 3, 6   -- Flail: extra damage per hit in a row on one foe
Game.SUNDER_MUL = 2                                     -- Warpick: against heavy foes, bosses and Ironhide elites
-- what foes do to the hero
Game.MON_SHOT_HIT = 0.7                                -- chance a foe's ranged shot lands
Game.BITE_CHANCE = 0.5                                 -- chance a poisonous or spore-laden hit takes hold
Game.BITE_POISON, Game.VENOM_POISON, Game.DART_POISON = 6, 4, 8   -- turns of poison: a bite, spat venom, a dart trap
Game.SPORE_SLOW = 4                                    -- turns slowed by spores
-- what the hero's supplies do
Game.FOOD_FILLS, Game.MEDICINE_HEAL, Game.DEW_TURNS = 750, 14, 20   -- hunger removed, health restored, turns of regeneration
Game.LUNGE_T = 0.12   -- seconds an attack lunge lasts (render.lua draws it from the same figure)
Game.LOW_DUR = 8      -- durability at which gear warns and the HUD marks it
-- dist tiles (Game.KNOCK), slam damage on a collision (Game.KNOCK_SLAM)
local function knockBack(m, dx, dy, dist, slam)
  if Game.hookHeavy(m) then Game.fx.float(m.x, m.y - 0.6, "UNMOVED", C.grey) return end
  local p = G.p
  slam = slam or Game.KNOCK_SLAM
  for _ = 1, dist or Game.KNOCK do
    local nx, ny = m.x + dx, m.y + dy
    local t = tile(nx, ny)
    local o = monAt(nx, ny)
    if nx < 1 or ny < 1 or nx > G.map.w or ny > G.map.h or not Gen.walk[t] or t == "door" or o or (nx == p.x and ny == p.y) then
      if t == "crack" then Game.breakCrack(nx, ny) end   -- a hollow wall gives way under the slam
      Game.fx.float(m.x, m.y - 0.6, "SLAM", C.orange)
      Game.fx.shake(3)
      local dead = hurtMon(m, slam, true)
      if o and o.hp > 0 then hurtMon(o, slam, true) end
      if not dead then m.stun = math.max(m.stun, 1) end
      return
    end
    G.monAt[idx(m.x, m.y)] = nil
    m.x, m.y = nx, ny
    G.monAt[idx(nx, ny)] = m
  end
  local i, t = idx(m.x, m.y), tile(m.x, m.y)
  if t == "lava" and not m.def.lavaproof then
    Game.fx.float(m.x, m.y - 0.6, "SEARED", C.ember); Game.fx.sfx("fire"); hurtMon(m, 6 + G.depth, true)
  elseif t == "web" then
    setTile(m.x, m.y, "floor"); m.stun = math.max(m.stun, 2); Game.fx.float(m.x, m.y - 0.6, "TANGLED", C.bone)
  elseif t == "trap" then
    setTile(m.x, m.y, "floor"); G.trapSeen[i] = nil
    G.snares[i] = Game.SNARE_KINDS[rnd(3)]
    springSnare(m, i)
  elseif G.snares[i] then springSnare(m, i) end
end

-- FURY: the Warrior's own resource. A pip for every blow he lands, every blow
-- that lands on him (blocked or not) and every kill; one fades for every
-- FURY_DECAY turns out of the fight. A full bar sends him BERSERK for
-- BERSERK_TURNS turns: striking, throwing and shoving cost no energy and hit
-- BERSERK_DMG harder, but he can't brace a shield.
Game.FURY_MAX, Game.FURY_DECAY = 5, 3
Game.BERSERK_TURNS, Game.BERSERK_DMG = 4, 2
Game.PIN_TURNS = 2   -- Bandolier: a dagger thrown while Berserk pins the foe
Game.FUSE_MAX, Game.RAGE_TURNS = 4, 6   -- the Warrior's talents: Short Fuse, Long Rage
function Game.furyMax() return Game.talent("fuse") and Game.FUSE_MAX or Game.FURY_MAX end
function Game.berserkTurns() return Game.talent("rage") and Game.RAGE_TURNS or Game.BERSERK_TURNS end
local function furyGain(n)
  local p = G.p
  if not Game.hero().fury or p.berserk > 0 or G.dead then return end
  p.fury = p.fury + n
  p.furyHit = true
  if p.fury >= Game.furyMax() then
    p.fury, p.berserk, p.berserkFresh = 0, Game.berserkTurns(), true
    msg("Fury takes you. BERSERK")
    Game.fx.float(p.x, p.y - 0.6, "BERSERK", C.red)
    Game.fx.burst(p.x, p.y, "*", C.red, 3)
    Game.fx.shake(5)
    Game.fx.sfx("level")
    Game.fx.berserk()
  end
end
Game.furyGain = furyGain
function Game.berserk() return G and G.p and (G.p.berserk or 0) > 0 or false end

-- the squares a Scythe sweeps: the pressed direction and `n` more round the ring on each side
local RING = { { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 }, { 1, -1 } }
function Game.arcDirs(dx, dy, n)
  local at = 1
  for i, d in ipairs(RING) do if d[1] == dx and d[2] == dy then at = i end end
  local out = {}
  for k = -n, n do out[#out + 1] = RING[(at - 1 + k) % 8 + 1] end
  return out
end
-- heavy foes, bosses and Ironhide elites: what a Warpick bites into
function Game.armoured(m) return m.def.heavy or m.def.ai == "boss" or (m.affix and m.affix.ironhide) or false end
-- a stun from the hero's weapon. Heavy foes and bosses can't be stunned two turns running
-- (a stagger, not a stun-lock)
function Game.stunMon(m, turns)
  if (m.def.heavy or m.def.ai == "boss") and m.lastStun and G.turn - m.lastStun <= 1 then return end
  m.stun, m.lastStun = math.max(m.stun, turns), G.turn
  Game.fx.float(m.x, m.y - 0.6, "STUN", C.cyan)
end

-- crit: The Hook's follow-through on a foe his grapple dragged in. Free (no
-- energy), double damage (triple with Reel Strike), and it counts as a critical for the kill cam.
local function attack(m, dx, dy, crit)
  local p = G.p
  local w = p.weapon
  local wd = w and D.items[w.id]
  local cost = (crit or Game.berserk()) and 0 or (wd and wd.en or 1)
  local fierce = Game.berserk() and Game.BERSERK_DMG or 0
  local fists = Game.hero().fists and Game.fistWeapon(w)   -- the Monk: bare-handed or in Brass Knuckles
  local knuckle = fists and w and (w.plus or 0) or 0
  -- a critical punch: rolled once, on the foe struck (not on The Hook's follow-through)
  local fistCrit = fists and not crit and m.awake and rnd(100) <= Game.fistCrit() + Game.PLUS_CRIT * knuckle + Game.stat("crit") + (Game.beat() and Game.beatCrit() or 0)
  local unaware = not m.awake
  local kills0 = G.kills
  -- Running Start: a few steps taken without a blow put weight behind the next one
  local runup = Game.talent("runup") and (p.steps or 0) >= Game.RUNUP_STEPS and Game.RUNUP_DMG * Game.talent("runup") or 0
  if runup > 0 then Game.fx.float(p.x, p.y - 1.2, "RUNNING START +" .. runup, C.orange) end
  p.steps = 0
  local beat = Game.beat()   -- judged once for the whole swing (hurtMon judges the same instant)
  p.lunge = { dx = dx, dy = dy, t = Game.LUNGE_T }
  hitCtx = { kind = "melee", weapon = fists and "fists" or (w and w.id), item = w, dx = dx, dy = dy,
    sunder = wd and (wd.momentum or wd.breaker) or nil }
  -- Flail: each blow in a row on the same foe swings harder
  local swing = 0
  if wd and wd.momentum then
    if p.flailOn == m then p.flailRun = math.min(Game.MOMENTUM_MAX, (p.flailRun or 0) + (beat and Game.MOMENTUM_BEAT or Game.MOMENTUM))
    else p.flailOn, p.flailRun = m, 0 end
    swing = p.flailRun
    if swing > 0 then Game.fx.float(m.x, m.y - 1.2, "MOMENTUM +" .. swing, C.orange) end
  end
  local tired = p.en < cost
  if tired then msg("Too tired to strike well. Wait to catch your breath") else p.en = p.en - cost end
  p.attacked = true
  p.sneak = false -- steel on bone is not quiet
  local function roll(target)
    local dmg = fists and rnd(Game.FIST_DMG[1], Game.FIST_DMG[2]) + knuckle or wd and rnd(wd.dmg[1], wd.dmg[2]) + (w.plus or 0) or rnd(1, 2)
    dmg = dmg + Game.stat("might") + fierce + (target == m and (swing + runup) or 0)
    if wd and wd.breaker and Game.armoured(target) then dmg = dmg * Game.SUNDER_MUL end   -- Warpick
    if tired then dmg = math.max(1, math.floor(dmg / 2)) end
    if crit and target == m then
      dmg = math.floor(dmg * ((Game.relic("reel") and 3 or 2) + Game.critMul() - 2)); Game.fx.float(target.x, target.y - 0.9, "CRITICAL", C.gold)
    elseif fistCrit and target == m then
      dmg = math.floor(dmg * Game.critMul()); Game.fx.float(target.x, target.y - 0.9, "CRITICAL", C.gold)
    elseif not target.awake then
      if wd and w.id == "dagger" then dmg = dmg * 3; Game.fx.float(target.x, target.y - 0.6, "SNEAK", C.yellow)
      else dmg = dmg * 2; Game.fx.float(target.x, target.y - 0.6, "FIRST STRIKE", C.yellow) end
    end
    return dmg
  end
  Game.fx.sfx("swing")
  enchanting = true
  -- the Warrior's rage, enchanted: every Berserk blow sweeps all round him, and the
  -- element bursts over every foe it touches
  local rage = Game.hero().fury and Game.berserk() and Game.enchanted()
  if rage then Game.rageBurst() end
  if wd and wd.cleave then   -- Axe: every foe all round
    for ddy = -1, 1 do for ddx = -1, 1 do
      local o = monAt(p.x + ddx, p.y + ddy)
      if o then strike(o, roll(o)) end
    end end
  elseif wd and wd.arc then   -- Scythe: the square pressed and its neighbours in the ring, cutting webs and brush
    for _, d in ipairs(Game.arcDirs(dx, dy, beat and Game.ARC_BEAT or Game.ARC)) do
      local x, y = p.x + d[1], p.y + d[2]
      local o = monAt(x, y)
      if o and o.hp > 0 then strike(o, roll(o)) end
      local t = tile(x, y)
      if t == "web" then setTile(x, y, "floor") elseif t == "bush" then setTile(x, y, "grass") end
    end
  else
    critHit = crit or fistCrit or false
    local dead
    if wd and wd.flurry and m.awake and not crit then   -- Dagger: quick stabs at half damage, each its own critical roll
      for _ = 1, beat and Game.FLURRY_BEAT or Game.FLURRY do
        dead = strike(m, math.max(1, math.ceil(roll(m) / 2)))
        if dead then break end
      end
    else
      dead = strike(m, roll(m))
      -- Twin Strike: now and then the blow lands twice
      if not dead and not crit and Game.talent("twin") and rnd(100) <= Game.TWIN_CHANCE then
        Game.fx.float(m.x, m.y - 1.2, "TWIN STRIKE", C.gold)
        dead = strike(m, roll(m))
      end
    end
    critHit = false
    -- the Monk's fists drive the foe back: a square, two on a critical
    if not dead and fists then
      knockBack(m, dx, dy, ((fistCrit or unaware) and Game.FIST_KNOCK_CRIT or Game.FIST_KNOCK) + (Game.talent("palm") and 1 or 0), Game.fistSlam())
    end
    if not dead and wd and wd.stun then Game.stunMon(m, beat and Game.STUN_TURNS_BEAT or Game.STUN_TURNS) end
    if not dead and wd and wd.knock then knockBack(m, dx, dy, beat and Game.KNOCK_BEAT or nil) end
    if not dead and wd and wd.lash then
      m.slowed = math.max(m.slowed or 0, beat and Game.WHIP_SLOW_BEAT or Game.WHIP_SLOW)
      Game.fx.float(m.x, m.y - 0.6, "SLOWED", C.cyan)
    end
    if wd and wd.reach then   -- Spear: on down the line (three squares on the beat), stopping at a wall
      for k = 1, beat and Game.PIERCE_BEAT or Game.PIERCE do
        local x, y = p.x + dx * k, p.y + dy * k
        if not Gen.walk[tile(x, y)] then break end
        local o = monAt(x, y)
        if o and o ~= m and o.hp > 0 then strike(o, roll(o)) end
      end
    end
    if rage then   -- then the rest of the ring round him
      local struck = { [m] = true }
      for ddy = -1, 1 do for ddx = -1, 1 do
        local o = monAt(p.x + ddx, p.y + ddy)
        if o and not struck[o] and o.hp > 0 then struck[o] = true; strike(o, roll(o)) end
      end end
    end
  end
  enchanting = false
  if w then wearWeapon(w, "weapon") end
  furyGain(1)
  -- Reaper: a kill gives the blow's energy back
  if Game.talent("reaper") and G.kills > kills0 and not tired then p.en = math.min(p.maxen, p.en + cost) end
end

-- Spear set (Game.wait): a free thrust at the first foe that steps up beside a hero who
-- waited with a spear. It lands in the foes' turn, so it never rides the beat or crits.
function Game.spearSet(m)
  local p = G.p
  local w = p.weapon
  p.setSpear = nil
  if not w then return end
  local wd = D.items[w.id]
  hitCtx = { kind = "melee", weapon = w.id, item = w, dx = m.x - p.x, dy = m.y - p.y }
  p.lunge = { dx = m.x - p.x, dy = m.y - p.y, t = Game.LUNGE_T }
  Game.fx.float(m.x, m.y - 0.9, "SET", C.yellow)
  Game.fx.sfx("swing")
  enchanting = true
  strike(m, rnd(wd.dmg[1], wd.dmg[2]) + (w.plus or 0) + Game.stat("might"))
  enchanting = false
  wearWeapon(w, "weapon")
end

function Game.armor() return Game.stat("armor") end

local function hurtPlayer(dmg, source, pierce, from)
  if G.dead then return end   -- already fallen this turn (starvation, then poison): one death, one cause
  local p = G.p
  if p.curses.glass then dmg = math.ceil(dmg * Game.GLASS) end   -- Glass Heart
  if not pierce then
    -- Stoneskin: the first blow on each floor does nothing
    if Game.talent("stone") and not G.stoneUsed then
      G.stoneUsed = true
      msg("Stoneskin turns " .. source); Game.fx.float(p.x, p.y, "STONESKIN", C.gold); Game.fx.sfx("block")
      return
    end
    local dodge = Game.stat("dodge")
    if dodge > 0 and rnd(100) <= dodge then
      msg("Dodged " .. source); Game.fx.float(p.x, p.y, "DODGE", C.cyan)
      return
    end
    local sd = p.shield and D.items[p.shield.id]
    -- Bronze Mirror, braced: a projectile goes back the way it came
    if sd and sd.reflect and p.brace and from and from.hp and from.hp > 0 and cheb(from.x, from.y, p.x, p.y) > 1 then
      msg("The mirror throws it back")
      Game.fx.float(p.x, p.y, "REFLECT", C.gold)
      Game.fx.shot(p.x, p.y, from.x, from.y, "*", C.gold)
      Game.fx.sfx("block")
      hitCtx = { kind = "reflect", weapon = "mirror", dx = from.x - p.x, dy = from.y - p.y }
      hurtMon(from, dmg)
      wearWeapon(p.shield, "shield")
      return
    end
    -- a shield's own chance plus Guard (Game.stat "block"); braced, Guard adds to the brace
    local block
    if sd then
      block = p.brace and math.max(0, math.min(0.95, (sd.brace or 0.8) + tstat("block") / 100)) or Game.stat("block") / 100
    end
    if not sd and tstat("block") > 0 and rnd(100) <= Game.stat("block") then   -- no shield: Guard is a parry at half value
      msg("Parried " .. source); Game.fx.float(p.x, p.y, "PARRY", C.cyan); Game.fx.sfx("block")
      furyGain(1)
      return
    end
    if sd and rnd() < block then
      msg("Blocked " .. source)
      Game.fx.float(p.x, p.y, "BLOCK", C.cyan)
      Game.fx.sfx("block")
      wearWeapon(p.shield, "shield")
      furyGain(1)
      return
    end
    dmg = math.max(1, dmg - Game.armor())
    furyGain(1)
  end
  p.hp = p.hp - dmg
  p.flash = 0.2
  Game.fx.float(p.x, p.y, "-" .. dmg, C.red)
  Game.fx.shake(2 + dmg * 0.4)
  Game.fx.sfx("hurt")
  if p.hp <= 0 then
    local ankh = has("ankh")
    if ankh then   -- the Ankh takes the killing blow: 1 HP, and it crumbles
      for i, it in ipairs(p.bag) do if it == ankh then table.remove(p.bag, i) break end end
      p.hp = 1
      msg("The Ankh crumbles. Not yet")
      local dx, dy = 0, 0
      if from then dx, dy = p.x - from.x, p.y - from.y end
      Game.fx.float(p.x, p.y - 0.6, "NOT YET", C.gold)
      Game.fx.levelup()
      if not Game.fx.ankh({ x = p.x, y = p.y, rx = p.rx, ry = p.ry, dx = dx, dy = dy, cause = source, dmg = dmg, turn = G.turn }) then
        Game.fx.burst(p.x, p.y, "+", C.gold)
      end
      Game.fx.sfx("level")
      return
    end
    p.hp = 0
    G.dead = true
    G.cause = source
    Game.recordEcho()   -- the next run of this level finds their grave
    -- the death cinematic (cine.lua) films the fall; from = the attacker, when there is one
    local dx, dy = 0, 0
    if from then dx, dy = p.x - from.x, p.y - from.y end
    if not Game.fx.die({ x = p.x, y = p.y, rx = p.rx, ry = p.ry, dx = dx, dy = dy, cause = source, dmg = dmg, turn = G.turn }) then
      Game.fx.burst(p.x, p.y, "@", C.orange)
    end
    Game.fx.sfx("death")
  elseif Game.talent("wind") and not G.windUsed and p.hp < p.maxhp * Game.WIND_AT then   -- Second Wind, once a floor
    G.windUsed = true
    p.hp = math.min(p.maxhp, p.hp + math.floor(p.maxhp * Game.WIND_HEAL))
    msg("Second Wind"); Game.fx.float(p.x, p.y - 0.6, "SECOND WIND", C.green)
  end
end

Game.hurt = hurtPlayer   -- tests (GD_DEATHCAM): deal a fatal blow

-- MONSTER AI -----------------------------------------------------------
-- Grave Salt: a ring (radius SALT_R) where phasing monsters lose their power
Game.SALT_R, Game.SALT_TURNS = 2, 15
function Game.salted(x, y) local s = G.salt; return s and cheb(x, y, s.x, s.y) <= Game.SALT_R end
local function monFree(x, y, m)
  local t = tile(x, y)
  if m.def.ai == "phase" and G.salt then
    local inT, inM = Game.salted(x, y), Game.salted(m.x, m.y)
    if inT and not inM then return false end       -- can't cross the salt
    if inM and not Gen.walk[t] then return false end -- inside it, solid: no walking through walls
  end
  if m.def.ai == "phase" then
    if x < 2 or y < 2 or x > G.map.w - 1 or y > G.map.h - 1 then return false end
  else
    if not Gen.walk[t] then return false end
    if t == "door" then return false end   -- foes never open doors, whatever draws them (a chase, an alarm, a lure)
    if t == "lava" and not m.def.lavaproof and m.def.ai ~= "boss" then return false end
    if t == "surf" and m.def.noSurf then return false end
    if G.fire[idx(x, y)] and not Game.fireproof(m) then return false end   -- foes won't walk into flames
  end
  if G.monAt[idx(x, y)] then return false end
  if x == G.p.x and y == G.p.y then return false end
  return true
end

local function monMove(m, nx, ny)
  local ox, oy = m.x, m.y
  G.monAt[idx(m.x, m.y)] = nil
  if m.def.ai == "web" and rnd() < 0.2 and tile(m.x, m.y) == "floor" then setTile(m.x, m.y, "web") end
  m.x, m.y = nx, ny
  G.monAt[idx(nx, ny)] = m
  -- a web holds a foe that walks into it for one turn, and tears. Not the spiders
  -- that spin them, nor foes that drift through walls.
  if tile(nx, ny) == "web" and m.def.ai ~= "web" and m.def.ai ~= "phase" then
    setTile(nx, ny, "floor")
    m.stun = math.max(m.stun, 1)
    if G.vis[idx(nx, ny)] then Game.fx.float(nx, ny - 0.6, "TANGLED", C.bone) end
  end
  if tile(nx, ny) == "mire" and not m.def.sporeproof and m.def.ai ~= "phase" then   -- the mire holds it a turn
    m.stun = math.max(m.stun, 1)
    if G.vis[idx(nx, ny)] then Game.fx.float(nx, ny - 0.6, "STUCK", C.dbrown) end
  end
  if tile(nx, ny) == "ice" and not Game.hookHeavy(m) then   -- black ice: it slides on until something stops it
    local dx, dy = nx - ox, ny - oy
    for _ = 1, Game.SLIDE_MAX do
      local sx, sy = m.x + dx, m.y + dy
      if tile(m.x, m.y) ~= "ice" or not monFree(sx, sy, m) then break end
      G.monAt[idx(m.x, m.y)] = nil; m.x, m.y = sx, sy; G.monAt[idx(sx, sy)] = m
    end
    nx, ny = m.x, m.y
  end
  if G.snares[idx(nx, ny)] then springSnare(m, idx(nx, ny)) end
  if G.toxic[idx(nx, ny)] then Game.poisonMon(m) end
  if (m.affix and m.affix.burning) or m.def.trail then Game.ignite(ox, oy, Game.TRAIL_TURNS, true) end   -- a Burning elite, a Magma Slug   -- a Burning elite leaves flames behind
  local t = tile(nx, ny)
  if (t == "water" or t == "surf") and (m.burn or 0) > 0 then m.burn = nil end
end

-- DOORS ---------------------------------------------------------------------------
-- Foes never open a door, but one chasing the hero will batter a closed door that
-- stands on its way: DOOR_HITS blows in a row from the same foe and it splinters
-- into rubble. Turning aside, or anything but another blow, starts the count over.
Game.DOOR_HITS = 5
local function bashDoor(m, x, y)
  local i = idx(x, y)
  local b = m.bash
  local n = (b and b.i == i and b.act == m.acts - 1) and b.n + 1 or 1
  m.bash = { i = i, n = n, act = m.acts }
  m.lunge = { dx = x - m.x, dy = y - m.y, t = Game.LUNGE_T }
  local seen = G.vis[i] or G.vis[idx(m.x, m.y)]
  if n >= Game.DOOR_HITS then
    m.bash = nil
    setTile(x, y, "rubble")
    Game.fx.door(x, y, "break")
    Game.fx.sfx("break")
    if seen then Game.fx.float(x, y - 0.6, "CRASH", C.orange); Game.fx.shake(3) end
    msg(seen and (Game.monName(m) .. " smashes the door down") or "Somewhere a door splinters")
  else
    Game.fx.door(x, y, "hit")
    Game.fx.sfx("hit")
    if seen then Game.fx.float(x, y - 0.6, "BANG", C.brown) end
    if n == 1 and seen then msg(Game.monName(m) .. " hammers at the door") end
  end
end
Game.bashDoor = bashDoor   -- tests

-- A level up's blast of light knocks every foe in sight one square back from
-- the hero: straight away if that square is free, else the nearest square to
-- either side that is still further off. Farthest first, so the near ones have
-- room. A foe with nowhere to go stays put. Run from endTurn, before the
-- monsters move, so the action that earned the level has fully resolved.
local function levelBlast()
  local p = G.p
  local function d2(x, y) return (x - p.x) ^ 2 + (y - p.y) ^ 2 end
  local list = {}
  for _, m in ipairs(G.mons) do if m.hp > 0 and G.vis[idx(m.x, m.y)] then list[#list + 1] = m end end
  table.sort(list, function(a, b)
    local da, db = d2(a.x, a.y), d2(b.x, b.y)
    if da ~= db then return da > db end
    if a.y ~= b.y then return a.y < b.y end
    return a.x < b.x
  end)
  local n = 0
  for _, m in ipairs(list) do
    local dx = m.x > p.x and 1 or (m.x < p.x and -1 or 0)
    local dy = m.y > p.y and 1 or (m.y < p.y and -1 or 0)
    local tries
    if dx ~= 0 and dy ~= 0 then tries = { { dx, dy }, { dx, 0 }, { 0, dy } }
    elseif dx ~= 0 then tries = { { dx, 0 }, { dx, 1 }, { dx, -1 } }
    else tries = { { 0, dy }, { 1, dy }, { -1, dy } } end
    for _, t in ipairs(tries) do
      local nx, ny = m.x + t[1], m.y + t[2]
      if d2(nx, ny) > d2(m.x, m.y) and monFree(nx, ny, m) then monMove(m, nx, ny); n = n + 1 break end
    end
  end
  return n
end

-- THUNDER STONE: smashed, it throws every foe within THUNDER_R squares a square
-- straight back from the hero (the furthest first, so the near ones have room) and
-- stuns each for THUNDER_STUN turn. One thrown into a wall, a door or another foe
-- stops dead and takes KNOCK_SLAM, as with the Maul; heavy foes and bosses don't
-- move, but are stunned all the same.
Game.THUNDER_R, Game.THUNDER_STUN = 2, 1
function Game.thunder()
  local p = G.p
  local list = {}
  for _, m in ipairs(G.mons) do
    if m.hp > 0 and cheb(m.x, m.y, p.x, p.y) <= Game.THUNDER_R then list[#list + 1] = m end
  end
  local function d2(m) return (m.x - p.x) ^ 2 + (m.y - p.y) ^ 2 end
  table.sort(list, function(a, b)
    if d2(a) ~= d2(b) then return d2(a) > d2(b) end
    if a.y ~= b.y then return a.y < b.y end
    return a.x < b.x
  end)
  for _, m in ipairs(list) do
    local dx = m.x > p.x and 1 or (m.x < p.x and -1 or 0)
    local dy = m.y > p.y and 1 or (m.y < p.y and -1 or 0)
    m.awake = true
    hitCtx = { kind = "slam", weapon = "thunder", dx = dx, dy = dy }
    knockBack(m, dx, dy, 1, Game.KNOCK_SLAM)
    if m.hp > 0 then Game.stunMon(m, Game.THUNDER_STUN) end
  end
  Game.fx.thunder(p.x, p.y)
  Game.fx.shake(6)
  Game.fx.sfx("level")
  p.sneak = false
  msg(#list > 0 and "The stone bursts in a clap of thunder" or "The stone bursts in a clap of thunder. Nothing was near")
  return #list
end

local function monApproach(m)
  if (m.root or 0) > 0 then return end   -- bolas
  local best, bx, by = 1e9, nil, nil
  local door, ddx, ddy = 1e9, nil, nil   -- the best closed door in the way (phasing foes just drift through)
  local p = G.p
  for dy = -1, 1 do for dx = -1, 1 do
    if dx ~= 0 or dy ~= 0 then
      local nx, ny = m.x + dx, m.y + dy
      if monFree(nx, ny, m) then
        local d
        if m.def.ai == "phase" then d = (nx - p.x) ^ 2 + (ny - p.y) ^ 2
        else d = G.pdist[idx(nx, ny)] end
        if d then
          d = d + ((dx ~= 0 and dy ~= 0) and 0.1 or 0)
          if d < best then best, bx, by = d, nx, ny end
        end
      elseif m.def.ai ~= "phase" and tile(nx, ny) == "door" and not G.monAt[idx(nx, ny)] and not (nx == p.x and ny == p.y) then
        local d = G.pdist[idx(nx, ny)]
        if d then
          d = d + ((dx ~= 0 and dy ~= 0) and 0.1 or 0)
          if d < door then door, ddx, ddy = d, nx, ny end
        end
      end
    end
  end end
  -- a shut door is the shortest way on: batter it rather than mill about
  if ddx and door < best and door < (G.pdist[idx(m.x, m.y)] or 1e9) then bashDoor(m, ddx, ddy) return end
  if bx then monMove(m, bx, by) end
end

local function monWander(m)
  if (m.root or 0) > 0 then return end
  local dx, dy = rnd(-1, 1), rnd(-1, 1)
  if (dx ~= 0 or dy ~= 0) and monFree(m.x + dx, m.y + dy, m) then monMove(m, m.x + dx, m.y + dy) end
end

-- CROWDING: foes get in each other's way. In one turn the first blow that comes at the
-- hero up close lands in full; the next at CROWD[2] of its force, every one after at
-- CROWD[3] (rounded up, never under 1). Shots from range are not crowded.
Game.CROWD = { 1, 0.5, 0.25 }
function Game.crowdMul()
  if G.crowdTurn ~= G.turn then G.crowdTurn, G.crowdN = G.turn, 0 end
  G.crowdN = G.crowdN + 1
  return Game.CROWD[math.min(#Game.CROWD, G.crowdN)]
end
local function monAttack(m)
  local p = G.p
  local dmg = rnd(m.def.dmg[1], m.def.dmg[2]) + m.plus + math.floor(G.depth / 3) + Game.threatDmg() + (Game.omen("fever") and 1 or 0)
  local crowd = Game.crowdMul()
  if crowd < 1 then
    dmg = math.max(1, math.ceil(dmg * crowd))
    Game.fx.float(p.x, p.y - 1.0, "CROWDED", C.grey)
  end
  m.lunge = { dx = p.x - m.x, dy = p.y - m.y, t = Game.LUNGE_T }
  local hp0 = p.hp
  hurtPlayer(dmg, Game.monName(m), nil, m)
  Game.affixHit(m, hp0 - p.hp)
  if p.hp < hp0 and not G.dead then
    if m.def.poison and rnd() < Game.BITE_CHANCE then p.poison = p.poison + Game.BITE_POISON; msg("Poisoned") end
    if m.def.slow and rnd() < Game.BITE_CHANCE then p.slow = p.slow + Game.SPORE_SLOW; msg("Spores slow you") end
    if m.def.drain and p.en > 0 and not (Game.salted(m.x, m.y) and rnd() < 0.5) then p.en = p.en - 1; msg("The Wraith drinks your vigor") end
  end
  -- Thorns: a foe that drew blood up close bleeds for it
  if Game.talent("thorns") and p.hp < hp0 and m.hp > 0 and cheb(m.x, m.y, p.x, p.y) <= 1 then
    hitCtx = { kind = "thorns", weapon = "thorns", dx = m.x - p.x, dy = m.y - p.y }
    hurtMon(m, Game.talent("thorns"), true)
  end
end

-- a Thieving elite that got its coins runs: the step that takes it furthest from the hero
local function monFlee(m)
  if (m.root or 0) > 0 then return end
  local best, bx, by = G.pdist[idx(m.x, m.y)] or 0, nil, nil
  for dy = -1, 1 do for dx = -1, 1 do
    if dx ~= 0 or dy ~= 0 then
      local nx, ny = m.x + dx, m.y + dy
      if monFree(nx, ny, m) then
        local d = G.pdist[idx(nx, ny)] or 0
        if d > best then best, bx, by = d, nx, ny end
      end
    end
  end end
  if bx then monMove(m, bx, by) end
end

local function monAct(m)
  m.acts = (m.acts or 0) + 1   -- door blows only count in a row (bashDoor)
  local p = G.p
  local d = cheb(m.x, m.y, p.x, p.y)
  local sees = G.vis[idx(m.x, m.y)]
  local ai = m.def.ai
  if (m.flee or 0) > 0 then m.flee = m.flee - 1; monFlee(m) return end
  if d <= 1 then monAttack(m) return end
  if m.lured and G.lure then   -- an alarm snare's bell: go see, unless the hero is right there
    if sees and d <= 3 then m.lured = nil
    else
      if (m.root or 0) > 0 then return end
      local L, best, bx, by = G.lure, 1e9, nil, nil
      for dy = -1, 1 do for dx = -1, 1 do
        local nx, ny = m.x + dx, m.y + dy
        local dd = L.dist[idx(nx, ny)]
        if (dx ~= 0 or dy ~= 0) and dd and dd < best and monFree(nx, ny, m) then best, bx, by = dd, nx, ny end
      end end
      local here = L.dist[idx(m.x, m.y)] or 1e9
      if bx and best < here then monMove(m, bx, by) else monWander(m) end
      return
    end
  end
  if ai == "erratic" and rnd() < 0.45 then monWander(m) return end
  if (ai == "ranged" or ai == "boss") and sees and d <= 6 and rnd() < (ai == "boss" and 0.35 or 0.65) then
    Game.fx.shot(m.x, m.y, p.x, p.y, m.def.shot or "*", m.def.col,
      m.def.fire and "fire" or nil)   -- the Cinder Imp and the Warden spit fire
    if m.def.fire and rnd() < Game.FIRE_SHOT_IGNITE then Game.ignite(p.x, p.y) end   -- and it can catch the grass at your feet
    if m.def.venom and rnd() < m.def.venom then -- venom in the eyes
      local hp0 = p.hp
      if rnd() < Game.MON_SHOT_HIT then hurtPlayer(rnd(m.def.dmg[1], m.def.dmg[2]) + Game.threatDmg(), Game.monName(m), nil, m) end
      if p.hp < hp0 and not G.dead then p.poison = p.poison + Game.VENOM_POISON; msg("Venom burns") end
      return
    end
    local hp0 = p.hp
    if rnd() < Game.MON_SHOT_HIT then hurtPlayer(rnd(m.def.dmg[1], m.def.dmg[2]) - (ai == "boss" and 2 or 0) + Game.threatDmg(), Game.monName(m), nil, m)
    else msg(Game.monName(m) .. " misses") end
    if m.def.slowShot and p.hp < hp0 and not G.dead then p.slow = p.slow + Game.SPORE_SLOW; msg("Spores! Your limbs grow heavy") end
    return
  end
  if ai == "boss" then
    m.cd = (m.cd or 4) - 1
    if m.cd <= 0 then
      m.cd = 7
      if m.def.power then Game.bossPower(m) end
      local n = 0
      for dy = -2, 2 do for dx = -2, 2 do
        if n < 2 and rnd() < 0.2 and monFree(m.x + dx, m.y + dy, m) and tile(m.x + dx, m.y + dy) == "floor" then
          local sm = m.def.summon or { "imp", "skel" }
          spawnMon(D.monById[sm[rnd(#sm)]], m.x + dx, m.y + dy).awake = true; n = n + 1
        end
      end end
      if n > 0 then msg(m.def.callMsg or "Servants answer the call"); Game.fx.shake(4) end
      return
    end
  end
  monApproach(m)
end

local function monstersTurn()
  local p = G.p
  G.pdist = Gen.bfs(G.map, p.x, p.y, true)
  local list = {}
  for i, m in ipairs(G.mons) do list[i] = m end
  for _, m in ipairs(list) do
    if G.dead then return end
    if m.hp > 0 then
      m.tick = m.tick + 1
      local d0 = cheb(m.x, m.y, p.x, p.y)
      -- smoke: a foe in the cloud, or one that can't see a hero hidden in it, forgets them at once
      local mi = idx(m.x, m.y)
      if m.awake and (G.smoke[mi] or (G.smoke[idx(p.x, p.y)] and d0 > 1 and not G.vis[mi])) then Game.forget(m) end
      if G.toxic[mi] then Game.poisonMon(m) end   -- a Poison Bomb's cloud
      if m.hunter and not m.awake and not m.forgot then m.awake = true end   -- the Hunted omen's elite never sleeps
      if m.stun > 0 then m.stun = m.stun - 1
      elseif m.forgot and not m.awake then
        -- a foe that lost the hero in smoke picks the trail up again only by sight, never by noise
        if Game.seesClearly(m) then
          m.awake, m.forgot = true, nil
          Game.fx.float(m.x, m.y - 0.5, "!", C.yellow)
        elseif rnd() < 0.15 then monWander(m) end
      elseif not m.awake then
        local d = cheb(m.x, m.y, p.x, p.y)
        local sneak = (p.weapon and p.weapon.id == "dagger") and 0.2 or 0.4
        local l = p.lantern
        if l and l.closed then sneak = sneak * 0.5
        elseif l and d <= Game.lightRadius() then sneak = sneak * 1.5 end
        if Game.night() then sneak = sneak * Game.NIGHT_WAKE end   -- the surface at night: light sleepers
        if Game.omen("silent") then sneak = sneak * 0.5 end
        local heard = not p.sneak and (d <= 1 or (G.vis[idx(m.x, m.y)] and d <= 7 and rnd() < sneak))
        if heard or G.alarm then
          m.awake = true
          if G.vis[idx(m.x, m.y)] then Game.fx.float(m.x, m.y - 0.5, "!", C.yellow) end
        elseif rnd() < 0.15 then monWander(m) end
      else
        -- slow foes act every other turn; the undead under an open sky by day, half as often again
        -- a whip's lash slows a foe the same way: every other turn while it lasts
        local every = (m.def.ai == "slow" and 2 or 1) * ((m.def.undead and Game.sunlit()) and 2 or 1) * (((m.slowed or 0) > 0) and 2 or 1)
        if every == 1 or m.tick % every == 1 then
          if (m.burn or 0) > 0 and m.def.ai ~= "boss" and rnd() < 0.5 then monWander(m)   -- on fire: it thrashes about
          else
            monAct(m)
            if (m.def.fast or (m.affix and m.affix.swift)) and not G.dead and m.hp > 0 then monAct(m) end
          end
          if p.setSpear and d0 > 1 and m.hp > 0 and not G.dead and cheb(m.x, m.y, p.x, p.y) == 1 then Game.spearSet(m) end
        end
      end
      if (m.root or 0) > 0 then m.root = m.root - 1 end
      if (m.slowed or 0) > 0 then m.slowed = m.slowed - 1 end
    end
  end
  G.alarm = nil
end

-- END OF TURN ----------------------------------------------------------
-- hunger climbs 1 a turn: past HUNGRY natural healing stops, past STARVING it costs health
Game.PECKISH, Game.HUNGRY, Game.STARVING = 600, 900, 1150
local function hungerName(h)
  if h > Game.STARVING then return "Starving", C.red end
  if h > Game.HUNGRY then return "Hungry", C.gold end
  if h > Game.PECKISH then return "Peckish", C.white end
end
Game.hungerName = function() return hungerName(G.p.hunger) end

local worldTick, burnPlayer   -- NEW MECHANICS, below
local function endTurn()
  local p = G.p
  if Game.fx.beat then Game.fx.beat(Game.beat()) end   -- the beat marker flashes gold or grey
  inWorld = true
  G.turn = G.turn + 1
  p.hunger = p.hunger + Game.stat("hunger") / 100   -- Leaf, the Hollow Belly bargain, talents
  local hn = hungerName(p.hunger)
  if hn ~= p.lastHunger then p.lastHunger = hn; if hn then msg("You are " .. hn:lower()) end end
  if p.hunger > Game.STARVING and G.turn % 3 == 0 then hurtPlayer(1, "starvation", true) end
  if p.poison > 0 then p.poison = p.poison - 1; if G.turn % 2 == 0 then hurtPlayer(1, "poison", true) end end
  if p.regen > 0 then p.regen = p.regen - 1; p.hp = math.min(p.maxhp, p.hp + 1) end
  if has("moss") and G.turn % 6 == 0 then p.hp = math.min(p.maxhp, p.hp + 1) end
  if p.hunger <= Game.HUNGRY and G.turn % Game.naturalEvery() == 0 then p.hp = math.min(p.maxhp, p.hp + 1) end
  local mend = Game.mendEvery()   -- Mending, or the Blood Price
  if mend and G.turn % mend == 0 then p.hp = math.min(p.maxhp, p.hp + 1) end
  if tile(p.x, p.y) == "lava" then hurtPlayer(4, "lava", true); msg("The lava sears you") end
  burnPlayer()
  if not p.attacked then
    p.enTick = p.enTick + 1
    if p.enTick >= 2 then p.enTick = 0; p.en = math.min(p.maxen, p.en + 1) end
  else p.enTick = 0; p.steps = 0 end
  p.attacked = false
  if p.maxMana > 0 and p.mana < p.maxMana then   -- the Mage's charges refill on their own
    p.manaTick = p.manaTick + 1
    if p.manaTick >= Game.manaRecharge() then p.manaTick = 0; p.mana = p.mana + 1 end
  else p.manaTick = 0 end
  if p.blast then p.blast = nil; if not G.dead then levelBlast() end end   -- a level up this turn: foes in sight are thrown back a square
  if not G.dead then monstersTurn() end
  if p.webbed then p.webbed = nil; if not G.dead then monstersTurn() end end   -- caught in a web: held for one turn
  if p.slow > 0 and not G.dead then
    p.slow = p.slow - 1
    if G.turn % 2 == 0 then monstersTurn() end
  end
  p.brace = false
  p.setSpear = nil
  p.digging = nil
  if not G.dead then Game.poisonTick() end
  if not G.dead then Game.shockTick() end
  if not G.dead then worldTick() end
  for i, v in pairs(G.smoke) do
    G.smoke[i] = v > 1 and v - 1 or nil
    if not G.smoke[i] then G.toxic[i] = nil end
  end
  if G.salt then G.salt.t = G.salt.t - 1; if G.salt.t <= 0 then G.salt = nil; msg("The salt ring scatters") end end
  if G.lure then
    G.lure.t = G.lure.t - 1
    if G.lure.t <= 0 then G.lure = nil; for _, m in ipairs(G.mons) do m.lured = nil end end
  end
  Game.computeFOV()
  inWorld = false
end

-- A level's prize taken, with a level still to come: go on into the next with
-- this hero (health, gear, experience, coins and bag all kept), or end the run
-- here as a win (the campfire ending). Asked again if the menu is closed unanswered.
function Game.clearedMenu()
  local nxt = D.levels[(G.level or 1) + 1]
  Game.ui.menu { title = Game.level().name .. " cleared", hint = "Go on, or rest here?", items = {
    { label = "Onward: " .. nxt.name, desc = "Keep your hero, gear and level. Foes there are tougher",
      act = function() Game.ui.close(); Game.nextLevel() end },
    { label = "End the run here", desc = "A victory: the campfire at dawn",
      act = function() Game.ui.close(); G.cleared = nil; G.won = true; Game.fx.win() end },
  } }
end
function Game.nextLevel()
  local p = G.p
  G.cleared = nil
  G.clearedSet[G.level or 1] = true
  G.level = (G.level or 1) + 1
  G.levelsCleared = (G.levelsCleared or 0) + 1
  p.hp, p.en = p.maxhp, p.maxen   -- a breather between lands
  p.poison, p.burn, p.slow = 0, 0, 0
  Game.enter(1)
  msg("Onward, to " .. Game.level().name)
end

-- PLAYER ACTIONS -------------------------------------------------------
local function pickup()
  local p = G.p
  local i = idx(p.x, p.y)
  local it = G.items[i]
  if not it then return end
  if tile(p.x, p.y) == "plinth" and G.vault and G.vault.state ~= "won" then return end   -- the vault's prize: earned, not taken
  if D.items[it.id] and D.items[it.id].kind == "quest" then
    G.items[i] = nil
    Game.fx.sfx("level")
    -- before the last level, the run can go on into the next one with this hero
    if (G.level or 1) < #D.levels then G.cleared = true; Game.clearedMenu() return end
    G.won = true; Game.fx.win(); return
  end
  if addItem(it) then
    G.items[i] = nil
    if it.id == "gold" then msg("+" .. it.n .. " coins")
    elseif it.melted then msg("Its power is already yours. It melts into " .. it.melted .. " coins")
    else msg("Took " .. Game.itemName(it)) end
    Game.fx.sfx(it.id == "gold" and "coin" or "pickup")
  else msg("Inventory full") end
end

Game.PACK_GILDED = 0.10
local function openChest(x, y, gilded)
  if gilded and not (G.map.unlocked and G.map.unlocked[idx(x, y)]) then   -- a secret room's hoard needs no key
    local k = has("key")
    if not k then msg("The gilded chest is locked") return false end
    k.n = k.n - 1
    if k.n <= 0 then for i, it in ipairs(G.p.bag) do if it == k then table.remove(G.p.bag, i) break end end end
  end
  local near = {}   -- loot already lying around, so the chest's animation only hides what the chest drops
  for yy = y - 3, y + 3 do for xx = x - 3, x + 3 do
    if xx >= 1 and yy >= 1 and xx <= G.map.w and yy <= G.map.h then
      local it = G.items[idx(xx, yy)]
      if it then near[it] = true end
    end
  end end
  setTile(x, y, "floor")
  G.items[idx(x, y)] = nil
  -- a gilded chest has a 10% chance to hold the Delver's Pack in place of its first roll
  if gilded and not G.p.pack and rnd() < Game.PACK_GILDED then dropNear(x, y, Game.newItem("pack"))
  else dropNear(x, y, rollLoot(gilded)) end
  -- its second roll: an enchantment the hero lacks, a good part of the time (ENCH_GILDED)
  if gilded then
    local e = rnd() < Game.ENCH_GILDED and Game.rollEnchant()
    dropNear(x, y, e or rollLoot(true))
  end
  if not G.p.curses.tongue then dropNear(x, y, { id = "gold", n = Game.coins((gilded and 50 or 10) + rnd(5, 15) * G.depth) }) end
  msg(gilded and "The gilded chest swings open" or "Opened chest")
  -- opened on film (cine.lua A.chest: a quick lid-pop, or the gilded chest's close-up); else it just bursts
  if not Game.fx.chest({ x = x, y = y, before = near, gilded = gilded and true or false }) then Game.fx.burst(x, y, D.G.CHEST, C.brown) end
  Game.fx.sfx("chest")
  return true
end

local function shrine(x, y)
  local p = G.p
  local i = idx(x, y)
  if G.used[i] then msg("The shrine is silent") return end
  local function done(text) G.used[i] = true; msg(text); Game.fx.sfx("level"); Game.fx.shrine(x, y); Game.ui.close() end   -- a red ripple washes out from it
  Game.ui.menu {
    title = "Shrine", hint = "Choose one blessing",
    items = {
      { label = "Vitality", desc = "+5 max health, fully healed", act = function() p.maxhp = p.maxhp + 5; p.hp = p.maxhp; done("Warmth floods your limbs") end },
      { label = "Edge", desc = "Your weapon gains +1 and is restored", act = function()
        if p.weapon then p.weapon.plus = p.weapon.plus + 1; p.weapon.dur = D.items[p.weapon.id].dur end; done("Your weapon hums") end },
      { label = "Breath", desc = "+1 max energy", act = function() p.maxen = p.maxen + 1; p.en = p.maxen; done("Your breath deepens") end },
      { label = "Leave", desc = "Save it for later", act = function() Game.ui.close() end },
    } }
end

local function merchant(x, y)
  local i = idx(x, y)
  if not G.shops[i] then
    local s = {}
    for k = 1, 5 do
      local it = k == 1 and Game.newItem("food") or (k == 2 and Game.newItem("medicine") or rollLoot(k == 5))
      s[k] = { it = it, price = Game.price(it) }
    end
    -- the sixth slot: the hero's own main weapon (a Wand for the Mage), +1, or now and then +2
    local main = Game.hero().main
    if main then
      local it = Game.newItem(main)
      it.plus = rnd() < Game.SHOP_PLUS2 and 2 or 1
      s[#s + 1] = { it = it, price = Game.price(it) }
    end
    -- now and then an enchantment the hero doesn't hold yet
    if rnd() < Game.SHOP_ENCH then
      local e = Game.rollEnchant()
      if e then s[#s + 1] = { it = e, price = Game.price(e) } end
    end
    G.shops[i] = s
  end
  local function build()
    local items = {}
    for _, e in ipairs(G.shops[i]) do
      local g, col = Game.itemGlyph(e.it)
      local desc = D.items[e.it.id].desc
      local held = D.items[e.it.id].kind == "enchant" and Game.hasEnchant(D.items[e.it.id].el) and not e.sold
      if held then desc = "You already hold this element. " .. desc end
      if (e.it.plus or 0) > 0 then desc = "+" .. e.it.plus .. " damage on every hit. " .. desc end
      items[#items + 1] = { label = Game.itemName(e.it) .. (e.it.n > 1 and (" x" .. e.it.n) or ""), glyph = g, col = col,
        portrait = "item:" .. e.it.id,
        right = e.sold and "sold" or (held and "held" or tostring(e.price)), desc = desc, dim = e.sold or held,
        -- a price you can't pay shows in red
        rightCol = (not e.sold and G.p.gold < e.price) and C.red or nil,
        act = function()
          if e.sold then return end
          if held then msg("You already hold that element") return end
          if G.p.gold < e.price then msg("Not enough coins") return end
          if addItem(e.it) then G.p.gold = G.p.gold - e.price; e.sold = true; msg("Bought " .. Game.itemName(e.it)); Game.fx.sfx("coin")
          else msg("Inventory full") end
          merchant(x, y)
        end }
    end
    return items
  end
  Game.ui.menu { title = "Pedlar", hint = "Coins " .. G.p.gold, items = build(), keep = true }
end

local LUNGE_BAD = { door = true, web = true, trap = true, lava = true, mire = true, vent = true }
local function inBounds(x, y) return x >= 1 and y >= 1 and x <= G.map.w and y <= G.map.h end
-- the first `n` squares from the hero along (dx, dy): open, safe ground with nobody on it
function Game.lungePath(dx, dy, n)
  local p = G.p
  for k = 1, n do
    local x, y = p.x + dx * k, p.y + dy * k
    local t = tile(x, y)
    if not inBounds(x, y) or not Gen.walk[t] or LUNGE_BAD[t] or monAt(x, y) then return false end
    local fx, fy = x - dx, y - dy   -- no squeezing through wall corners
    if dx ~= 0 and dy ~= 0 and not Gen.walk[tile(fx + dx, fy)] and not Gen.walk[tile(fx, fy + dy)] then return false end
  end
  return true
end

function Game.act(dx, dy)
  if Game.locked() then return end
  if G.dead or G.won or G.aim then return end
  local p = G.p
  local nx, ny = p.x + dx, p.y + dy
  local m = G.monAt[idx(nx, ny)]
  local t = tile(nx, ny)
  if m then attack(m, dx, dy); endTurn(); return end
  local w = p.weapon
  local wd = w and D.items[w.id]
  -- spear reach: an awake foe two squares off along an open line
  if wd and wd.reach and Gen.walk[t] and t ~= "door" then
    local m2 = monAt(nx + dx, ny + dy)
    if m2 and m2.awake then attack(m2, dx, dy); endTurn(); return end
  end
  -- whip: cracks over a gap (anything that doesn't block sight) at an awake foe two squares off
  if wd and wd.lash and not Gen.opaque[t] and t ~= "door" and inBounds(nx, ny) then
    local m2 = monAt(nx + dx, ny + dy)
    if m2 and m2.awake then attack(m2, dx, dy); endTurn(); return end
  end
  -- rapier: lunge over open ground at an awake foe two squares off (three on the beat), landing beside it
  if wd and wd.lunge then
    local far = Game.beat() and Game.LUNGE_BEAT or Game.LUNGE
    for k = 2, far do
      local tx, ty = p.x + dx * k, p.y + dy * k
      local m2 = monAt(tx, ty)
      if m2 then
        if m2.awake and Game.lungePath(dx, dy, k - 1) then
          p.x, p.y = p.x + dx * (k - 1), p.y + dy * (k - 1)
          p.hop = 1
          Game.fx.float(p.x, p.y - 0.6, "LUNGE", C.white)
          attack(m2, dx, dy); endTurn(); return
        end
        break
      end
    end
  end
  if t == "door" then setTile(nx, ny, "dooropen"); Game.fx.door(nx, ny, "open"); Game.fx.sfx("door"); endTurn(); return end
  if t == "chest" then openChest(nx, ny); endTurn(); return end
  if t == "gchest" then if openChest(nx, ny, true) then endTurn() end return end
  if t == "shrine" then shrine(nx, ny) return end
  if t == "merchant" then merchant(nx, ny) return end
  if t == "tablet" then local lore = Game.level().lore; msg(lore[(nx * 7 + ny * 13 + G.depth) % #lore + 1] .. Game.secretHint(nx, ny)) return end
  if t == "coffin" then
    if not G.used[idx(nx, ny)] then
      Game.openCoffin(nx, ny)
      endTurn()
    else msg(Gen.sandy[G.map.biome] and "An empty sarcophagus" or "An empty coffin") end
    return
  end
  if p.digging and not Gen.walk[t] then return Game.dig(nx, ny) end
  if t == "altar" then Game.altar(nx, ny) return end
  if t == "crack" then Game.hitCrack(nx, ny) return end
  if t == "grave" then msg("A fresh grave. The name scratched on it is yours") return end
  if t == "vsealed" then msg("The vault's gate is sealed fast") return end
  if t == "rock" then Game.push(nx, ny, dx, dy) return end
  if t == "puffball" then Game.puff(nx, ny); endTurn() return end
  if t == "trap" and G.trapSeen[idx(nx, ny)] and has("snarekit") and not has("feather") then
    if Game.disarm(nx, ny) then return end
  end
  if not Gen.walk[t] then return end
  if dx ~= 0 and dy ~= 0 then -- no squeezing through wall corners
    if not Gen.walk[tile(p.x + dx, p.y)] and not Gen.walk[tile(p.x, p.y + dy)] then return end
  end
  p.x, p.y = nx, ny
  p.hop = 1
  p.steps = (p.steps or 0) + 1
  local t0 = now()
  p.sneak = t0 - (p.lastStep or -100) >= Game.SNEAK_GAP
  p.lastStep = t0
  if Game.fx.step then Game.fx.step(p.x, p.y, p.sneak) else Game.fx.sfx("step") end
  if t == "web" then
    -- a web holds whoever walks into it for one turn, and tears: the foes get a free turn (endTurn)
    setTile(nx, ny, "floor"); p.webbed = true; msg("Caught in a web"); Game.fx.float(p.x, p.y - 0.6, "WEBBED", C.bone)
  elseif t == "mire" then
    -- the mire holds whoever wades in for one turn, like a web, but it never tears
    p.webbed = true; msg("The mire sucks at your boots"); Game.fx.float(p.x, p.y - 0.6, "STUCK", C.dbrown)
  elseif t == "trap" then
    setTile(nx, ny, "floor")
    if has("feather") then msg("You drift over a trap")
    else
      local r = rnd(3)
      Game.fx.sfx("trap")
      if r == 1 then msg("Spikes!"); hurtPlayer(3 + G.depth, "a spike trap", true)
      elseif r == 2 then msg("A dart! Poisoned"); p.poison = p.poison + Game.DART_POISON; hurtPlayer(1, "a dart trap", true)
      else msg("An alarm rings through the dark"); G.alarm = true end
    end
  elseif t == "stairs" then msg(D.biomes[G.map.biome].tombDoor and "The pyramid's door. Press E to enter" or "Stairs down. Press E to descend")
  elseif t == "water" and rnd() < 0.3 then msg(D.biomes[G.map.biome].oasis and "Cool oasis water" or "You wade through cold water")
  elseif t == "surf" and rnd() < 0.25 then msg("Waves wash around your ankles") end
  if t == "plinth" then Game.vaultStep() end
  if t == "ice" then Game.slide(dx, dy) end
  pickup()
  endTurn()
end

-- BIOME GIMMICKS (Levels III-V) ------------------------------------------------
-- Black ice: step onto it and you slide on the way you were going until you leave
-- the ice, reach something lying on it (you catch it) or something stops you; a foe in the way takes ICE_SLAM and loses a turn.
-- Foes slide the same way (monMove), all but the heavy ones.
Game.SLIDE_MAX, Game.ICE_SLAM = 12, 3
function Game.slide(dx, dy)
  local p = G.p
  local n = 0
  for _ = 1, Game.SLIDE_MAX do
    if tile(p.x, p.y) ~= "ice" or G.items[idx(p.x, p.y)] then break end   -- something lying on the ice: you catch it
    local sx, sy = p.x + dx, p.y + dy
    local t = tile(sx, sy)
    local o = monAt(sx, sy)
    if o then
      Game.fx.float(o.x, o.y - 0.6, "SLAM", C.cyan); Game.fx.shake(3)
      local dead = hurtMon(o, Game.ICE_SLAM, true)
      if not dead then o.stun = math.max(o.stun, 1) end
      break
    end
    if not Gen.walk[t] or t == "door" or t == "lava" then break end
    if dx ~= 0 and dy ~= 0 and not Gen.walk[tile(p.x + dx, p.y)] and not Gen.walk[tile(p.x, p.y + dy)] then break end
    p.x, p.y = sx, sy; n = n + 1
  end
  if n > 0 then msg(n > 2 and "You skid across the black ice" or "You slip on the ice"); Game.fx.float(p.x, p.y - 0.6, "SLIDE", C.cyan) end
end

-- Spore puffballs: bump one (or let the Mother seed them) and it bursts into a
-- cloud: the hero is slowed SPORE_SLOW turns, foes in it are dazed PUFF_STUN turns.
-- Sporelings and bosses breathe it in happily.
Game.PUFF_TURNS, Game.PUFF_STUN = 3, 2
function Game.puff(x, y)
  local p = G.p
  setTile(x, y, "floor")
  for dy = -1, 1 do for dx = -1, 1 do
    local cx, cy = x + dx, y + dy
    if cx >= 1 and cy >= 1 and cx <= G.map.w and cy <= G.map.h and not Gen.opaque[tile(cx, cy)] then
      G.smoke[idx(cx, cy)] = math.max(G.smoke[idx(cx, cy)] or 0, Game.PUFF_TURNS)
      if cx == p.x and cy == p.y then p.slow = p.slow + Game.SPORE_SLOW; msg("Spores! Your limbs grow heavy") end
      local m = monAt(cx, cy)
      if m and not m.def.sporeproof and m.def.ai ~= "boss" then
        m.stun = math.max(m.stun, Game.PUFF_STUN); Game.fx.float(m.x, m.y - 0.6, "DAZED", C.lime)
      end
    end
  end end
  Game.fx.burst(x, y, "o", C.lime, 3)
  Game.fx.sfx("fire")
end

-- Fire vents: each erupts every VENT_PERIOD turns on its own count (render.lua
-- glows it brighter as the count runs down), setting its tile and the four
-- around it alight. The Bellows King makes them all roar at once.
Game.VENT_PERIOD = 5
function Game.ventPhase(x, y) return (x * 3 + y * 7) % Game.VENT_PERIOD end
local function ventTick(all)
  local m = G.map
  if m.noVents then return end
  local any = false
  for i, t in ipairs(m.t) do
    if t == "vent" then
      any = true
      local x, y = (i - 1) % m.w + 1, math.floor((i - 1) / m.w) + 1
      if all or (G.turn + Game.ventPhase(x, y)) % Game.VENT_PERIOD == 0 then
        Game.ignite(x, y, 2, true)
        for _, d in ipairs { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
          local t2 = tile(x + d[1], y + d[2])
          if Gen.walk[t2] and t2 ~= "door" then Game.ignite(x + d[1], y + d[2], 1, true) end
        end
        if G.vis[i] then Game.fx.burst(x, y, "*", C.ember, 2) end
      end
    end
  end
  if not any then m.noVents = true end
end
Game.ventTick = ventTick

-- What a biome boss does as it calls its servants (D.monsters power=)
function Game.bossPower(m)
  local pw = m.def.power
  if pw == "freeze" then   -- the floor around the Jarl turns to black ice
    for dy = -3, 3 do for dx = -3, 3 do
      local x, y = m.x + dx, m.y + dy
      local t = tile(x, y)
      if dx * dx + dy * dy <= 10 and (t == "floor" or t == "grass") and rnd() < 0.6 and not (x == G.p.x and y == G.p.y) then setTile(x, y, "ice") end
    end end
  elseif pw == "mire" then   -- mire seeps out around the Mother, and puffballs sprout
    local sprouts = 0
    for dy = -3, 3 do for dx = -3, 3 do
      local x, y = m.x + dx, m.y + dy
      local d2 = dx * dx + dy * dy
      if tile(x, y) == "floor" and not G.monAt[idx(x, y)] and not (x == G.p.x and y == G.p.y) then
        if d2 <= 5 and rnd() < 0.4 then setTile(x, y, "mire")
        elseif d2 > 5 and sprouts < 3 and rnd() < 0.12 then setTile(x, y, "puffball"); sprouts = sprouts + 1 end
      end
    end end
  elseif pw == "vents" then   -- the bellows: every vent erupts at once
    G.map.noVents = nil
    ventTick(true)
    Game.fx.shake(6)
  end
end

-- Standing in a doorway, the action button pulls the door shut (or opens it again).
-- The hero stays in the doorway and can step out either side; the door stays shut
-- behind them. Not on a held button (isrepeat): holding it just keeps waiting.
function Game.toggleDoor()
  local p = G.p
  local t = tile(p.x, p.y)
  if t == "dooropen" then
    if G.items[idx(p.x, p.y)] then msg("Something on the threshold keeps the door from shutting") return false end
    setTile(p.x, p.y, "door")
    Game.fx.door(p.x, p.y, "close")
    msg("You pull the door shut")
  elseif t == "door" then
    setTile(p.x, p.y, "dooropen")
    Game.fx.door(p.x, p.y, "open")
    msg("You open the door")
  else return false end
  Game.fx.sfx("door")
  endTurn()
  return true
end

function Game.wait(isrepeat)
  if Game.locked() then return end
  if G.dead or G.won or G.aim then return end
  local p = G.p
  if not isrepeat and (tile(p.x, p.y) == "dooropen" or tile(p.x, p.y) == "door") and Game.toggleDoor() then return end
  if tile(p.x, p.y) == "stairs" then
    -- the descent itself; the presentation may film the climb first (Game.fx.descend
    -- returns true and calls go once the film has played out)
    local g0 = G
    local function go()
      if G ~= g0 or G.dead or G.won then return end
      G.p.hp = math.min(G.p.maxhp, G.p.hp + 3)
      Game.enter(G.depth + 1)
    end
    if Game.fx.descend and Game.fx.descend(D.biomes[G.map.biome].tombDoor and "tombdoor" or "climb", go) then return end
    go()
    return
  end
  if not isrepeat and tile(p.x, p.y) == "camp" and not G.used[idx(p.x, p.y)] then Game.campMenu() return end
  if G.items[idx(p.x, p.y)] then pickup() end
  local brace = p.shield and not Game.berserk()   -- fury doesn't stand behind a shield
  if brace then p.brace = true; msg("Holding " .. Game.itemName(p.shield)) end
  -- Spear: set against a charge. The first foe to step up beside you this turn takes a free thrust
  if p.weapon and D.items[p.weapon.id].reach then p.setSpear = true end
  p.sneak = true -- standing still is silent
  p.en = math.min(p.maxen, p.en + 1)
  endTurn()
  if brace then p.brace = true end
end

local function nearestFoe(range)
  local p, best, bd = G.p, nil, 1e9
  for _, m in ipairs(G.mons) do
    if G.vis[idx(m.x, m.y)] then
      local d = (m.x - p.x) ^ 2 + (m.y - p.y) ^ 2
      if d < bd and d <= range * range then best, bd = m, d end
    end
  end
  return best
end

-- AIMED SHOTS: a bow, a wand, a thrown dagger or a grapple with more than one foe
-- in range pauses the game on the nearest, highlighted (render.lua); up/down (or
-- left/right) picks another, action or F again fires, back lowers the weapon.
-- With one foe in range it simply fires. foesInRange: visible foes within range
-- (and passing ok), nearest first.
local function foesInRange(range, ok)
  local p, list = G.p, {}
  for _, m in ipairs(G.mons) do
    if m.hp > 0 and G.vis[idx(m.x, m.y)] and (m.x - p.x) ^ 2 + (m.y - p.y) ^ 2 <= range * range and (not ok or ok(m)) then list[#list + 1] = m end
  end
  table.sort(list, function(a, b)
    local da, db = (a.x - p.x) ^ 2 + (a.y - p.y) ^ 2, (b.x - p.x) ^ 2 + (b.y - p.y) ^ 2
    if da ~= db then return da < db end
    if a.y ~= b.y then return a.y < b.y end
    return a.x < b.x
  end)
  return list
end
Game.foesInRange = foesInRange
local aimMsg   -- below, with the oil flask
-- the foe to shoot: the one given (picked while aiming), the only one in range, or
-- nil while aiming starts (why = "aim") or when there is none in range (why = "none")
local function pickTarget(target, range, label, again, ok)
  if target then return target end
  local list = foesInRange(range, ok)
  if #list == 0 then return nil, "none" end
  if #list == 1 then return list[1] end
  G.aim = { kind = "shot", label = label, list = list, sel = 1, again = again }
  aimMsg()
  return nil, "aim"
end

-- F: the Mage casts with a wand, anyone with a bow shoots, the Warrior throws a dagger
function Game.fire(target)
  if Game.locked() then return end
  if G.dead or G.won or G.aim then return end
  local p = G.p
  if p.wand then return Game.cast(target) end
  if p.grapple then return Game.grapple(p.grapple, target) end
  if not p.bow then
    if Game.hero().throws then return Game.throw(target) end
    if (p.weapon and p.weapon.id == "dagger") or has("dagger") then
      msg("Only the Warrior throws daggers") return
    end
    msg("No bow equipped") return
  end
  local a = has("arrows")
  if not a then msg("Out of arrows") return end
  local m, why = pickTarget(target, Game.BOW_RANGE + Game.stat("range"), "Bow", Game.fire)
  if not m then if why == "none" then msg("No target in sight") end return end
  a.n = a.n - 1
  if a.n <= 0 then for i, it in ipairs(p.bag) do if it == a then table.remove(p.bag, i) break end end end
  local bd = D.items.bow
  hitCtx = { kind = "bow", weapon = "bow", item = p.bow, dx = m.x - p.x, dy = m.y - p.y }
  Game.fx.shot(p.x, p.y, m.x, m.y, "-", Game.enchColor() or C.cream)
  Game.fx.sfx("bow")
  p.sneak = false   -- a bowstring is not quiet either
  if G.hero == "amazon" then m.arrows = (m.arrows or 0) + 1 end
  if rnd() < (Game.relic("huntknife") and 1 or Game.BOW_HIT) then   -- the Huntress Knife: never a miss
    local function roll() return rnd(bd.dmg[1], bd.dmg[2]) + p.bow.plus + Game.stat("aim") end
    local dmg = roll()
    if not m.awake then dmg = dmg * 2 end
    if G.hero ~= "amazon" then m.arrows = (m.arrows or 0) + 1 end
    enchanting = true
    local dead = strike(m, dmg)
    -- the Amazon's talents: a second arrow for free, and one that flies on into the foe behind
    if not dead and Game.talent("volley") and rnd(100) <= Game.VOLLEY_CHANCE then
      Game.fx.float(m.x, m.y - 1.2, "VOLLEY", C.gold)
      Game.fx.shot(p.x, p.y, m.x, m.y, "-", Game.enchColor() or C.cream)
      strike(m, roll())
    end
    if Game.talent("pierce") then
      local o = Game.foeBehind(m, 3)
      if o then Game.fx.shot(m.x, m.y, o.x, o.y, "-", Game.enchColor() or C.cream); Game.fx.float(o.x, o.y - 0.9, "PIERCED", C.cream); hurtMon(o, roll()) end
    end
    enchanting = false
    Game.ricochet(m, dmg)
  else msg("The arrow goes wide"); m.awake = true end
  wearWeapon(p.bow, "bow")
  p.attacked = true
  endTurn()
  return true
end

-- MAGIC (the Mage) ------------------------------------------------------------
-- A bolt from the wand at the nearest visible foe: one mana charge, always hits,
-- wand roll + its plus + half the level (x2 on a sleeper). A charge comes back
-- every MANA_RECHARGE turns (MANA_FOCUS with the Focus Crystal).
Game.BOW_RANGE = 9
Game.BOW_HIT = 0.85        -- chance an arrow lands
Game.ARROW_RECOVER = 0.75
Game.AMAZON_ARROW_RECOVER = 0.90
Game.MANA_RECHARGE = 7
Game.MANA_FOCUS = 5
Game.CAST_RANGE = 8
function Game.manaRecharge()
  local n = Game.relic("focus") and Game.MANA_FOCUS or Game.MANA_RECHARGE
  return math.max(3, n - (Game.talent("mind") or 0))   -- Quick Mind
end
-- the next foe in line behind m as seen from the hero, within n tiles (Piercing Shot)
function Game.foeBehind(m, n)
  local p = G.p
  local dx, dy = m.x - p.x, m.y - p.y
  local len = math.max(math.abs(dx), math.abs(dy))
  if len == 0 then return nil end
  for k = 1, n do
    local x, y = math.floor(m.x + dx / len * k + 0.5), math.floor(m.y + dy / len * k + 0.5)
    if not Gen.walk[tile(x, y)] then return nil end
    local o = monAt(x, y)
    if o and o ~= m and o.hp > 0 then return o end
  end
end
-- Ricochet (an Epic talent): a shot that landed jumps to the nearest other foe within 2 tiles
function Game.ricochet(m, dmg)
  if not Game.talent("ricochet") then return end
  local best, bd
  for _, o in ipairs(G.mons) do
    local d = cheb(o.x, o.y, m.x, m.y)
    if o ~= m and o.hp > 0 and d <= 2 and G.vis[idx(o.x, o.y)] and (not bd or d < bd) then best, bd = o, d end
  end
  if not best then return end
  Game.fx.shot(m.x, m.y, best.x, best.y, "*", C.gold)
  Game.fx.float(best.x, best.y - 0.9, "RICOCHET", C.gold)
  hurtMon(best, math.max(1, math.floor(dmg / 2)), true)
end
function Game.cast(target)
  if Game.locked() then return end
  if G.dead or G.won or G.aim then return end
  local p = G.p
  if not p.wand then msg("Ready a wand to cast") return end
  if p.mana < 1 then msg("No mana. It returns in a few turns") return end
  local m, why = pickTarget(target, Game.CAST_RANGE + Game.stat("range"), "Wand", Game.cast)
  if not m then if why == "none" then msg("No target in sight") end return end
  local last = p.mana == 1 and Game.talent("over")   -- Overcharge: the last charge hits twice as hard
  p.mana = p.mana - 1
  local d = D.items.wand
  hitCtx = { kind = "wand", weapon = "wand", item = p.wand, dx = m.x - p.x, dy = m.y - p.y }
  Game.fx.shot(p.x, p.y, m.x, m.y, "*", C.cyan, "bolt")
  Game.fx.sfx("bow")
  local dmg = rnd(d.dmg[1], d.dmg[2]) + (p.wand.plus or 0) + Game.stat("aim")
  if last then dmg = dmg * 2; Game.fx.float(m.x, m.y - 1.2, "OVERCHARGE", C.cyan) end
  if not m.awake then dmg = dmg * 2; Game.fx.float(m.x, m.y - 0.6, "FIRST STRIKE", C.yellow) end
  p.attacked = true
  p.sneak = false
  enchanting = true
  strike(m, dmg)
  enchanting = false
  Game.ricochet(m, dmg)
  endTurn()
  return true
end

-- THROWN DAGGERS ------------------------------------------------------------
-- Throw a dagger at the nearest visible foe for 2.25x a dagger roll (5-9 base,
-- stronger than an arrow's 3-6; x2 again on a sleeper). Requires a main weapon
-- (like a sword or bow, or a dagger in hand) equipped; when another main weapon
-- is equipped it handles close combat and daggers in the bag act as projectiles
-- (unless a dagger is the only weapon in your hand, in which case it is both).
-- Each thrown dagger sticks in its target and always drops (100% chance) when
-- that monster dies. Only the Warrior throws.
Game.THROW_RANGE = 7
Game.THROW_MULT = 2.25
function Game.throw(target)
  if Game.locked() then return end
  if G.dead or G.won or G.aim then return end
  local p = G.p
  if not Game.hero().throws then msg("Only the Warrior throws daggers") return end
  if not (p.weapon or p.bow) then msg("Equip a main weapon to throw daggers") return end
  local w = p.dagger
  if not w then
    for _, it in ipairs(p.bag) do
      if it.id == "dagger" and it ~= p.weapon then w = it break end
    end
  end
  if not w and p.weapon and p.weapon.id == "dagger" then w = p.weapon end
  if not w then msg("Out of daggers") return end
  local d = D.items.dagger
  local wild = Game.berserk()
  local cost = wild and 0 or d.en
  if p.en < cost then msg("Too tired to throw. Wait to catch your breath") return end
  local m, why = pickTarget(target, Game.THROW_RANGE + Game.stat("range"), "Dagger", Game.throw)
  if not m then if why == "none" then msg("No target in sight") end return end
  p.en = p.en - cost
  if (w.n or 1) > 1 then   -- off the top of a stack: the stack stays in hand
    w.n = w.n - 1
    w = { id = "dagger", n = 1, plus = w.plus or 0, dur = w.dur }
  else
    local wasMain = (p.weapon == w)
    local wasDagger = (p.dagger == w)
    for i, it in ipairs(p.bag) do if it == w then table.remove(p.bag, i) break end end
    w.eq = nil
    if wasDagger then
      p.dagger = nil
      for _, it in ipairs(p.bag) do if it.id == "dagger" then it.eq = true; p.dagger = it; break end end
    end
    if wasMain then
      p.weapon = p.dagger
    end
  end
  hitCtx = { kind = "throw", weapon = "dagger", item = w, dx = m.x - p.x, dy = m.y - p.y }
  Game.fx.shot(p.x, p.y, m.x, m.y, d.g, Game.enchColor() or d.col)
  Game.fx.sfx("swing")
  local dmg = rnd(d.dmg[1], d.dmg[2]) + (w.plus or 0) + Game.stat("aim")
  dmg = math.max(1, math.floor(dmg * Game.THROW_MULT + 0.5)) + (wild and Game.BERSERK_DMG or 0)
  if not m.awake then dmg = dmg * 2; Game.fx.float(m.x, m.y - 0.6, "FIRST STRIKE", C.yellow) end
  if w.dur then w.dur = w.dur - 1 end
  if w.dur and w.dur <= 0 then
    msg(Game.itemName(w) .. " shatters")
  else
    m.stuck = m.stuck or {}
    m.stuck[#m.stuck + 1] = w
  end
  p.attacked = true
  p.sneak = false
  enchanting = true
  local dead = strike(m, dmg)
  if Game.talent("fan") then   -- Knife Fan: the blade cuts one foe beside its target on the way
    for _, o in ipairs(G.mons) do
      if o ~= m and o.hp > 0 and cheb(o.x, o.y, m.x, m.y) <= 1 then
        Game.fx.float(o.x, o.y - 0.9, "FAN", C.orange); hurtMon(o, dmg)
        break
      end
    end
  end
  enchanting = false
  Game.ricochet(m, dmg)
  if Game.relic("bandolier") then   -- daggers stoke the Fury; thrown in a rage they pin the foe
    if wild and not dead and m.def.ai ~= "boss" then m.root = math.max(m.root or 0, Game.PIN_TURNS); Game.fx.float(m.x, m.y - 0.6, "PINNED", C.red) end
    furyGain(1)
  end
  if Game.daggerCount() == 0 then msg("Out of daggers") end
  endTurn()
  return true
end

-- GRAPPLING HOOK -------------------------------------------------------------
-- Yank the nearest visible foe within HOOK_RANGE to the free tile beside you;
-- it is dazed (loses its next turn). Ogres, Colossi and bosses are too heavy to
-- move, so the hook hauls you to the tile beside them instead. 1 energy and 1
-- durability per throw; wakes the target. Doesn't hurt.
-- The Hook's Silver Grapple (it.id == "grapple") is the same throw, but it never
-- wears, stuns the foe for GRAPPLE_STUN turns (heavy foes and bosses only 1:
-- they shrug it off), and a foe it drags into reach takes a free critical from
-- his main weapon (double damage, a critical for the kill cam).
Game.HOOK_RANGE = 6
Game.BARB_RANGE = 8   -- with the Barbed Line (The Hook's relic)
function Game.hookRange()
  if not (G and G.p) then return Game.HOOK_RANGE end
  return (Game.relic("barbline") and Game.BARB_RANGE or Game.HOOK_RANGE) + Game.stat("range")
    + ((G.hero == "hook" and lg("m_hook") >= 1) and 1 or 0)   -- Mastery 1
end
Game.CHAIN_STUN = 3   -- The Hook's Long Chain
function Game.grappleStun() return Game.talent("chain") and Game.CHAIN_STUN or Game.GRAPPLE_STUN end
Game.GRAPPLE_STUN = 2
local HOOK_LAND_BAD = { lava = true, trap = true, web = true, door = true, surf = true }
function Game.hookHeavy(m) return m.def.heavy or m.def.ai == "boss" end   -- heavy: a flag on the D.monsters row
-- the context action: touch's extra button and the controller's X. "g" when a
-- grappling hook can be thrown, "t" when the Warrior has daggers but FIRE would shoot
-- his readied bow. withHook: count The Hook's Silver Grapple too (his FIRE already
-- throws it, so touch doesn't repeat it). Returns key, button label, or nil.
function Game.extraAction(withHook)
  if not G or not G.p or G.dead or G.won then return nil end
  local p = G.p
  if has("hook") or (withHook and p.grapple) then return "g", "HOOK" end
  if Game.hero().throws and p.bow and ((p.weapon and p.weapon.id == "dagger") or has("dagger")) then return "t", "THROW" end
  return nil
end

-- QUICK BAR -------------------------------------------------------------------
-- The throwables, in a row at the bottom of the screen: the hero's own ranged
-- weapon (what FIRE uses: wand, grapple, bow or thrown daggers) pinned at the far
-- left as the default, then a grappling hook from the bag, the Warrior's daggers
-- when FIRE shoots his bow, and the bombs and bolas in bag order. The D-pad (or
-- [ and ]) picks one, the right bumper (or R) uses it. A pick stays while it has
-- ammo; once it runs out the bar falls back to the first slot.
local QUICK_IDS = { oil = true, bolas = true, smoke = true, poison = true, thunder = true }
function Game.quickbar()
  if not G or not G.p then return {}, 0 end
  local p = G.p
  local list = {}
  local prim
  if p.wand then
    prim = { id = "wand", it = p.wand, n = p.mana, use = function() return Game.cast() end }
  elseif p.grapple then
    prim = { id = "grapple", it = p.grapple, use = function() return Game.grapple(p.grapple) end }
  elseif p.bow then
    local a = has("arrows")
    prim = { id = "bow", it = p.bow, n = a and a.n or 0, use = function() return Game.fire() end }
  elseif Game.hero().throws and Game.daggerCount() + ((p.weapon and p.weapon.id == "dagger" and not has("dagger")) and 1 or 0) > 0 then
    prim = { id = "dagger", it = p.dagger or has("dagger") or p.weapon, n = Game.daggerCount(), use = function() return Game.throw() end }
  end
  if prim then prim.primary = true; list[1] = prim end
  local hook = has("hook")
  if hook and not p.grapple then list[#list + 1] = { id = "hook", it = hook, n = hook.dur, use = function() return Game.grapple(hook) end } end
  if Game.hero().throws and (not prim or prim.id ~= "dagger") and Game.daggerCount() > 0 then
    list[#list + 1] = { id = "dagger", it = has("dagger"), n = Game.daggerCount(), use = function() return Game.throw() end }
  end
  for _, it in ipairs(p.bag) do
    if QUICK_IDS[it.id] then list[#list + 1] = { id = it.id, it = it, n = it.n, use = function() return Game.useItem(it) end } end
  end
  local sel = 1
  for i, e in ipairs(list) do if e.id == G.qsel then sel = i break end end
  if list[sel] then G.qsel = list[sel].id else G.qsel = nil end   -- ran out: back to the first slot
  return list, sel
end
function Game.quickStep(d)
  local list, sel = Game.quickbar()
  if #list < 2 then return false end
  G.qsel = list[(sel - 1 + d) % #list + 1].id
  return true
end
function Game.quickUse()
  if Game.locked() then return end
  if G.dead or G.won or G.aim then return end
  local list, sel = Game.quickbar()
  local e = list[sel]
  if not e then msg("Nothing to throw") return end
  return e.use()
end

function Game.grapple(it, target)
  if Game.locked() then return false end
  if G.dead or G.won or G.aim then return false end
  local p = G.p
  it = it or p.grapple or has("hook")
  if not it then msg("No grappling hook") return false end
  local silver = it.id == "grapple"
  local d = D.items[it.id]
  if p.en < d.en then msg("Too tired to throw. Wait to catch your breath") return false end
  local m, why = pickTarget(target, Game.hookRange(), silver and "Grapple" or "Hook",
    function(t) return Game.grapple(it, t) end, function(o) return cheb(o.x, o.y, p.x, p.y) > 1 end)
  if not m then
    if why == "none" then
      local n = nearestFoe(Game.hookRange())
      if n then msg(Game.monName(n) .. " is already within reach") else msg("No target in sight") end
    end
    return false
  end
  local best, bx, by = 1e9, nil, nil
  local heavy = Game.hookHeavy(m)
  local ax, ay = heavy and m.x or p.x, heavy and m.y or p.y     -- land beside this
  local tx, ty = heavy and p.x or m.x, heavy and p.y or m.y     -- as close to this as possible
  for dy = -1, 1 do for dx = -1, 1 do
    if dx ~= 0 or dy ~= 0 then
      local nx, ny = ax + dx, ay + dy
      local ok
      if heavy then
        local t = tile(nx, ny)
        ok = Gen.walk[t] and not HOOK_LAND_BAD[t] and not G.monAt[idx(nx, ny)]
      else ok = monFree(nx, ny, m) end
      if ok then
        local dd = (nx - tx) ^ 2 + (ny - ty) ^ 2
        if dd < best then best, bx, by = dd, nx, ny end
      end
    end
  end end
  if not bx then msg(heavy and "No footing beside it" or "No room to land it") return false end
  p.en = p.en - d.en
  -- a foe dragged in is filmed (cine.lua A.grapple: the throw, the ground heaving
  -- up as it is hauled over, then the strike); logic resolves at once as always
  local filmed = not heavy and Game.fx.grapple {
    m = m, id = Game.monArt(m), g = m.def.g, col = m.def.col, boss = m.def.ai == "boss",
    x0 = m.rx, y0 = m.ry, x1 = bx, y1 = by, hx = p.x, hy = p.y, strike = silver, turn = G.turn }
  if not filmed then
    Game.fx.shot(p.x, p.y, m.x, m.y, d.g, d.col)
    Game.fx.sfx("swing")
  end
  m.awake = true
  if not silver then Game.enchantHit(m) end   -- the plain hook draws no blood, but its barbs carry the element
  if Game.talent("barbs") then Game.poisonMon(m, 4, 1) end
  if heavy then
    p.x, p.y = bx, by
    p.hop = 1
    msg("You haul yourself to the " .. Game.monName(m))
    pickup()
    if silver then
      -- he arrives swinging: the same free critical as a foe dragged in
      m.stun = math.max(m.stun, 1)
      attack(m, m.x - p.x, m.y - p.y, true)
      if m.hp > 0 then Game.fx.float(m.x, m.y - 0.6, "STAGGERED", C.cyan) end
    end
  else
    monMove(m, bx, by)
    m.stun = math.max(m.stun, silver and Game.grappleStun() or 1)
    msg("You drag the " .. Game.monName(m) .. " in")
    if Game.talent("whip") then   -- Whiplash: it lands hard among its fellows
      for _, o in ipairs(G.mons) do
        if o ~= m and o.hp > 0 and cheb(o.x, o.y, m.x, m.y) <= 1 then
          hitCtx = { kind = "slam", weapon = "grapple", dx = o.x - p.x, dy = o.y - p.y }
          Game.fx.float(o.x, o.y - 0.9, "WHIPLASH", C.steel); hurtMon(o, 2, true)
        end
      end
    end
    if silver then attack(m, m.x - p.x, m.y - p.y, true) end
    if m.hp > 0 then Game.fx.float(m.x, m.y - 0.6, silver and "STUNNED" or "HOOKED", C.cyan) end   -- not over a foe the blow felled
  end
  p.attacked = true
  p.sneak = false
  if not silver then
    it.dur = (it.dur or d.dur) - 1
    if it.dur <= 0 then
      for i, o in ipairs(p.bag) do if o == it then table.remove(p.bag, i) break end end
      msg("The hook's rope snaps")
    elseif it.dur == 4 then msg("The hook's rope is fraying") end
  end
  endTurn()
  return true
end

-- PICKAXE --------------------------------------------------------------------
-- Use it, then move into a wall: digs it to rubble (2 energy, 1 wear). Rock,
-- trees, pillars and (on the island) dunes and palms give way too. Never the
-- map's edge, nor anything on a boss floor.
Game.DIG = { wall = true, rock = true, tree = true, pillar = true, dune = true, palm = true, crack = true, stump = true }
Game.DIG_EN = 2
function Game.diggable(x, y)
  if x <= 1 or y <= 1 or x >= G.map.w or y >= G.map.h then return false end
  return Game.DIG[tile(x, y)] and not G.map.boss
end
function Game.dig(x, y)
  local p = G.p
  local it = p.digging
  p.digging = nil
  if not it then return false end
  if G.map.boss then msg("This stone will not yield") return false end
  if not Game.diggable(x, y) then msg("Nothing the pick can bite there") return false end
  if p.en < Game.DIG_EN then msg("Too tired to dig. Wait to catch your breath") return false end
  p.en = p.en - Game.DIG_EN
  local crack = tile(x, y) == "crack"
  setTile(x, y, "rubble")
  if crack then Game.breakCrack(x, y) end
  Game.fx.burst(x, y, D.G.RUBBLE or "%", C.stone)
  Game.fx.shake(3)
  Game.fx.sfx("hit")
  p.lunge = { dx = x - p.x, dy = y - p.y, t = Game.LUNGE_T }
  p.attacked = true
  p.sneak = false
  it.dur = (it.dur or D.items.pick.dur) - 1
  if it.dur <= 0 then
    for i, o in ipairs(p.bag) do if o == it then table.remove(p.bag, i) break end end
    msg("The pickaxe head shears off")
  else msg("You dig through") end
  endTurn()
  return true
end

-- SNARE KIT ------------------------------------------------------------------
-- With the kit in the bag, stepping into a trap you've spotted disarms it
-- instead (SNARE_DISARM chance, 1 wear): you pocket it as a Snare of its kind.
-- A slip and you step on it. Snares are set on a tile beside you; a monster
-- that walks onto one springs it (spike hurts, dart stuns, alarm rings).
-- An alarm snare set down rings at once: foes nearby come to the bell.
Game.SNARE_DISARM, Game.LURE_TURNS, Game.LURE_R = 0.8, 8, 10
Game.SNARE_SIGHT = 9   -- a snare is laid toward the nearest foe within this many tiles
function Game.disarm(x, y)
  local p = G.p
  local kit = has("snarekit")
  kit.dur = (kit.dur or D.items.snarekit.dur) - 1
  if kit.dur <= 0 then
    for i, o in ipairs(p.bag) do if o == kit then table.remove(p.bag, i) break end end
    msg("The snare kit's last wire is spent")
  end
  if rnd() >= Game.SNARE_DISARM then msg("Your hand slips") return false end
  setTile(x, y, "floor")
  G.trapSeen[idx(x, y)] = nil
  local k = Game.SNARE_KINDS[rnd(3)]
  local it = Game.newItem("snare_" .. k)
  if not addItem(it) then dropNear(p.x, p.y, it) end
  msg("Disarmed a " .. k .. " trap")
  Game.fx.sfx("pickup")
  endTurn()
  return true
end
local function setSnare(it, kind)
  local p = G.p
  local foe = nearestFoe(Game.SNARE_SIGHT)
  local best, bx, by = 1e9, nil, nil
  for dy = -1, 1 do for dx = -1, 1 do
    local x, y = p.x + dx, p.y + dy
    local t, i = tile(x, y), idx(x, y)
    if (dx ~= 0 or dy ~= 0) and Gen.walk[t] and t ~= "door" and t ~= "trap" and t ~= "stairs" and t ~= "lava"
      and not G.monAt[i] and not G.snares[i] then
      local d = foe and (x - foe.x) ^ 2 + (y - foe.y) ^ 2 or rnd()
      if d < best then best, bx, by = d, x, y end
    end
  end end
  if not bx then msg("No room to set it") return false end
  G.snares[idx(bx, by)] = kind
  msg("Set a " .. kind .. " snare")
  Game.fx.sfx("trap")
  if kind == "alarm" then
    G.lure = { x = bx, y = by, t = Game.LURE_TURNS, dist = Gen.bfs(G.map, bx, by, true) }
    Game.fx.float(bx, by - 0.6, "RING", C.yellow)
    for _, m in ipairs(G.mons) do
      if cheb(m.x, m.y, bx, by) <= Game.LURE_R and m.def.ai ~= "boss" and cheb(m.x, m.y, p.x, p.y) > 1 and not m.forgot then
        m.awake, m.lured = true, true
      end
    end
  end
  return true
end

Game.BOLAS_RANGE, Game.BOLAS_TURNS = 7, 3
Game.OIL_RANGE = 7
Game.SMOKE_R, Game.SMOKE_TURNS = 2, 6
-- Smoke Bomb: every foe chasing the hero forgets them (unaware again, no bell
-- or alarm can call it back); it takes up the chase only on seeing the hero
-- clear of the smoke (Game.seesClearly)
function Game.forget(m)
  if not m.awake then return end
  m.awake, m.lured, m.forgot = false, nil, true
  Game.fx.float(m.x, m.y - 0.5, "?", C.grey)
end
-- Poison Bomb: the same cloud as a Smoke Bomb (it blocks sight and ends the chase),
-- but every foe standing in it or wandering in is poisoned: POISON_DMG a turn for
-- POISON_TURNS turns after it last breathed the cloud. The hero is never poisoned by it.
Game.POISON_TURNS, Game.POISON_DMG = 5, 2
-- turns, dmg (optional): the Venom Enchantment's own dose. The stronger dose of the two
-- running holds while it lasts; neither stacks.
function Game.poisonMon(m, turns, dmg)
  if m.hp <= 0 then return end
  turns, dmg = turns or Game.POISON_TURNS, dmg or Game.POISON_DMG
  if (m.poison or 0) == 0 then
    m.poisonDmg = dmg
    if G.vis[idx(m.x, m.y)] then Game.fx.float(m.x, m.y - 0.6, "POISONED", C.lime) end
  else m.poisonDmg = math.max(m.poisonDmg or Game.POISON_DMG, dmg) end
  m.poison = math.max(m.poison or 0, turns)
end
function Game.poisonTick()
  local list = {}
  for _, m in ipairs(G.mons) do if (m.poison or 0) > 0 and m.hp > 0 then list[#list + 1] = m end end
  for _, m in ipairs(list) do
    m.poison = m.poison - 1
    -- the sting doesn't tell a foe where the hero is: one that lost them in the cloud stays lost
    local awake, forgot = m.awake, m.forgot
    hitCtx = { kind = "poison", weapon = "poison" }
    if not hurtMon(m, (m.poisonDmg or Game.POISON_DMG) + (G.depth >= 5 and 1 or 0), true) then m.awake, m.forgot = awake, forgot end
  end
end

-- ENCHANTMENTS ---------------------------------------------------------------
-- Rare finds (D.items kind = "enchant"; loot weight 1, sometimes in a Pedlar's stock).
-- Taken on pickup with no bag slot and kept for the run. Every element the hero holds
-- rides on every strike of theirs, whatever it is: the blade in hand, an arrow, a wand
-- bolt, a thrown dagger, a grapple or hook. A foe that survives the strike takes the
-- element's damage each turn after. Holding more than one element lays all of them;
-- a second of the same element adds nothing (one found is melted into coins).
--   fire    ENCH_FIRE_DMG a turn for ENCH_FIRE_TURNS turns, and a burning foe thrashes
--           about (as in an oil fire). Water puts it out; fire-born foes are immune.
--   shock   ENCH_SHOCK_DMG a turn for ENCH_SHOCK_TURNS turns, doubled while it stands in
--           water or surf. On the strike a spark leaps to one other foe beside it.
--   poison  ENCH_POISON_DMG a turn for ENCH_POISON_TURNS turns: the slowest and the longest.
--           Shares the foe's poison with the Poison Bomb (the stronger dose holds).
-- The Warrior's rage: while Berserk with any enchantment, every blow sweeps the whole
-- ring round him (rageBurst), so the element lands on every foe beside him.
-- Every DoT gets +1 a turn from depth 5 (as poison always has).
Game.ENCH_FIRE_DMG, Game.ENCH_FIRE_TURNS = 2, 3   -- the damage is Game.BURN_DMG (fire tiles' after-burn)
Game.ENCH_SHOCK_DMG, Game.ENCH_SHOCK_TURNS = 3, 2
Game.ENCH_POISON_DMG, Game.ENCH_POISON_TURNS = 1, 6
Game.ENCH_PRICE, Game.ENCH_PRICE_DEPTH = 120, 12   -- the Pedlar's ask: dear, but a run's worth
Game.SHOP_ENCH = 0.25                               -- chance a Pedlar has one in stock
Game.ENCH_GILDED = 0.35                             -- chance a gilded (locked) chest holds one
Game.ENCH_MELT = 30                                 -- coins (+ 5 a depth) for an element already held
Game.ENCH_ORDER = { "fire", "shock", "poison" }
Game.ENCH_ITEM = { fire = "ench_fire", shock = "ench_shock", poison = "ench_poison" }
Game.ENCH_NAME = { fire = "Flame", shock = "Storm", poison = "Venom" }
Game.ENCH_COL = { fire = C.ember, shock = C.yellow, poison = C.lime }

function Game.hasEnchant(el) return G and G.p and G.p.ench and G.p.ench[el] or false end
-- the elements held, in a fixed order
function Game.enchants()
  local out = {}
  if G and G.p and G.p.ench then for _, el in ipairs(Game.ENCH_ORDER) do if G.p.ench[el] then out[#out + 1] = el end end end
  return out
end
function Game.enchanted() return #Game.enchants() > 0 end
-- the colour a shot flies in: the newest element taken, or nil for none
function Game.enchColor()
  local p = G and G.p
  if not (p and p.enchLast and p.ench[p.enchLast]) then return nil end
  return Game.ENCH_COL[p.enchLast]
end

function Game.takeEnchant(it)
  local p = G.p
  local el = D.items[it.id].el
  G.save.codex[it.id] = true
  if p.ench[el] then   -- already held: no stacking, so it melts into coins
    local n = Game.coins(Game.ENCH_MELT + 5 * G.depth)
    p.gold = p.gold + n
    it.melted = n
    Game.fx.float(p.x, p.y - 0.6, "+" .. n .. " COINS", C.gold)
    return true
  end
  p.ench[el], p.enchLast = true, el
  msg("Your weapons are imbued with " .. Game.ENCH_NAME[el]:lower())
  Game.fx.float(p.x, p.y - 0.6, Game.ENCH_NAME[el]:upper(), Game.ENCH_COL[el])
  Game.fx.burst(p.x, p.y, "*", Game.ENCH_COL[el], 3)
  Game.fx.sfx("level")
  return true
end
-- a fresh enchantment item of an element the hero doesn't hold (the Pedlar's stock), or nil
function Game.rollEnchant()
  local free = {}
  for _, el in ipairs(Game.ENCH_ORDER) do
    local id = Game.ENCH_ITEM[el]
    local row
    for _, l in ipairs(D.loot) do if l[1] == id then row = l end end
    if not Game.hasEnchant(el) and (not row or row[3] <= G.depth) then free[#free + 1] = id end
  end
  if #free == 0 then return nil end
  return Game.newItem(free[rnd(#free)])
end

local function deep() return G.depth >= 5 and 1 or 0 end
local ENCH_GLYPH = { fire = D.G.FLAME, shock = "*", poison = "~" }
local function shockMon(m, spark)
  if m.hp <= 0 then return end
  if (m.shock or 0) == 0 and G.vis[idx(m.x, m.y)] then Game.fx.float(m.x, m.y - (spark and 0.9 or 0.6), spark and "SPARK" or "SHOCKED", C.yellow) end
  m.shock = math.max(m.shock or 0, Game.ENCH_SHOCK_TURNS)
end
-- lay every element the hero holds on m (a foe still standing after the hero's strike)
function Game.enchantHit(m)
  if not (G and G.p and G.p.ench) or m.hp <= 0 then return end
  local any = false
  for _, el in ipairs(Game.ENCH_ORDER) do
    if G.p.ench[el] then
      any = true
      if el == "fire" then
        local t = tile(m.x, m.y)
        if Game.fireproof(m) then
          if G.vis[idx(m.x, m.y)] then Game.fx.float(m.x, m.y - 0.9, "UNBURNT", C.grey) end
        elseif t ~= "water" and t ~= "surf" then
          if (m.burn or 0) == 0 and G.vis[idx(m.x, m.y)] then Game.fx.float(m.x, m.y - 0.6, "ABLAZE", C.ember) end
          m.burn = math.max(m.burn or 0, Game.ENCH_FIRE_TURNS)
        end
      elseif el == "poison" then
        Game.poisonMon(m, Game.ENCH_POISON_TURNS, Game.ENCH_POISON_DMG)
      else
        shockMon(m)
        -- a spark leaps to the nearest other foe beside it
        local best
        for dy = -1, 1 do for dx = -1, 1 do
          local o = monAt(m.x + dx, m.y + dy)
          if o and o ~= m and o.hp > 0 and (o.shock or 0) == 0 and not best then best = o end
        end end
        if best then
          Game.fx.shot(m.x, m.y, best.x, best.y, "*", C.yellow)
          shockMon(best, true)
        end
      end
    end
  end
  if any and G.vis[idx(m.x, m.y)] then
    local els = Game.enchants()
    local el = els[rnd(#els)]
    Game.fx.burst(m.x, m.y, ENCH_GLYPH[el], Game.ENCH_COL[el], 1)
  end
end
-- the Warrior's enchanted rage going off round him
function Game.rageBurst()
  local p = G.p
  for _, el in ipairs(Game.enchants()) do Game.fx.burst(p.x, p.y, ENCH_GLYPH[el], Game.ENCH_COL[el], 2) end
  Game.fx.float(p.x, p.y - 0.9, "RAGE", C.red)
  Game.fx.shake(3)
end
-- each turn: shocked foes take their jolt (double standing in water)
function Game.shockTick()
  local list = {}
  for _, m in ipairs(G.mons) do if (m.shock or 0) > 0 and m.hp > 0 then list[#list + 1] = m end end
  for _, m in ipairs(list) do
    if m.hp > 0 then
      m.shock = m.shock - 1
      local t = tile(m.x, m.y)
      local dmg = Game.ENCH_SHOCK_DMG + deep()
      if t == "water" or t == "surf" then dmg = dmg * 2 end
      hitCtx = { kind = "shock", weapon = "shock" }
      hurtMon(m, dmg, true)
    end
  end
end

-- OIL FLASK: aimed. Using one pauses the game on the foes in range: left/right
-- cycles through them while the four squares the flask will set alight glow on
-- the floor; action throws it, back puts it away. The four squares are the 2x2
-- block round the chosen foe that catches the most foes without the hero.
function Game.oilBlock(tx, ty)
  local p = G.p
  local best, bs
  for oy = -1, 0 do for ox = -1, 0 do
    local cells, score, ok = {}, 0, true
    for yy = 0, 1 do for xx = 0, 1 do
      local x, y = tx + ox + xx, ty + oy + yy
      if x == p.x and y == p.y then ok = false end
      cells[#cells + 1] = { x = x, y = y }
      local o = G.monAt[idx(x, y)]
      if o and G.vis[idx(x, y)] then score = score + 10 end
      if Gen.walk[tile(x, y)] then score = score + 1 end
      score = score - 0.01 * ((x - tx) ^ 2 + (y - ty) ^ 2) + 0.05 * cheb(x, y, p.x, p.y)
    end end
    if ok and (not bs or score > bs) then best, bs = cells, score end
  end end
  return best
end
function Game.oilTargets()
  local p, list = G.p, {}
  for _, m in ipairs(G.mons) do
    if m.hp > 0 and G.vis[idx(m.x, m.y)] and (m.x - p.x) ^ 2 + (m.y - p.y) ^ 2 <= Game.OIL_RANGE * Game.OIL_RANGE then list[#list + 1] = m end
  end
  table.sort(list, function(a, b)
    local da, db = (a.x - p.x) ^ 2 + (a.y - p.y) ^ 2, (b.x - p.x) ^ 2 + (b.y - p.y) ^ 2
    if da ~= db then return da < db end
    if a.y ~= b.y then return a.y < b.y end
    return a.x < b.x
  end)
  return list
end
aimMsg = function()
  local a = G.aim
  local m = a.list[a.sel]
  local oil = a.kind ~= "shot"
  msg((oil and "Oil" or a.label) .. ": " .. Game.monName(m) .. (#a.list > 1 and (" (" .. a.sel .. "/" .. #a.list .. ") up/down to choose") or "")
    .. (oil and ". Action throws" or ". Action fires"))
end
function Game.aiming() return G and G.aim or nil end
function Game.aimOil(it)
  local list = Game.oilTargets()
  if #list == 0 then msg("No target in sight") return false end
  G.aim = { it = it, list = list, sel = 1 }
  G.aim.tiles = Game.oilBlock(list[1].x, list[1].y)
  aimMsg()
  return true
end
function Game.aimStep(d)
  local a = G.aim
  if not a then return end
  a.sel = (a.sel - 1 + d) % #a.list + 1
  local m = a.list[a.sel]
  if a.kind ~= "shot" then a.tiles = Game.oilBlock(m.x, m.y) end
  aimMsg()
end
function Game.aimCancel()
  local a = G.aim
  if not a then return end
  G.aim = nil
  msg(a.kind == "shot" and "You lower your " .. a.label:lower() or "You put the flask away")
end
local function consume(it)
  it.n = it.n - 1
  if it.n <= 0 then for i, o in ipairs(G.p.bag) do if o == it then table.remove(G.p.bag, i) break end end end
end
function Game.aimFire()
  if Game.locked() then return false end
  local a = G.aim
  if not a then return false end
  G.aim = nil
  if G.dead or G.won then return false end
  if a.kind == "shot" then return a.again(a.list[a.sel]) and true or false end
  local p = G.p
  local m = a.list[a.sel]
  hitCtx = { kind = "oil", weapon = "oil", dx = m.x - p.x, dy = m.y - p.y }
  Game.fx.shot(p.x, p.y, m.x, m.y, "o", C.ember, "oil")
  Game.fx.shake(4)
  p.sneak = false
  p.attacked = true
  for _, c in ipairs(a.tiles) do
    if not Gen.opaque[tile(c.x, c.y)] then
      Game.fx.burst(c.x, c.y, D.G.FLAME, C.ember, 2)
      Game.ignite(c.x, c.y, Game.OIL_BURN, true)   -- the oil keeps burning, and catches what will burn
      local o = G.monAt[idx(c.x, c.y)]
      if o and o.hp > 0 then hurtMon(o, rnd(6, 10) + G.depth, true) end
    end
  end
  Game.fx.sfx("fire")
  msg("Flames burst")
  consume(a.it)
  endTurn()
  return true
end

function Game.seesClearly(m)
  local mi = idx(m.x, m.y)
  return G.vis[mi] and not G.smoke[mi] and not G.smoke[idx(G.p.x, G.p.y)] and true or false
end
function Game.useItem(it)
  local p = G.p
  local d = D.items[it.id]
  local k = d.kind
  if Game.slotOf(it) then
    if it.id == "dagger" then
      if it.eq then
        it.eq = nil
        if p.dagger == it then p.dagger = nil end
        if p.weapon == it then p.weapon = nil end
        msg("Put away " .. Game.itemName(it))
      else
        if p.dagger and p.dagger ~= p.weapon then p.dagger.eq = nil end
        p.dagger = it; it.eq = true
        if not p.weapon then p.weapon = it end
        msg("Readied " .. Game.itemName(it))
      end
      Game.fx.sfx("pickup")
      endTurn()
      return true
    end
    local slot = Game.slotOf(it)
    if d.hero and d.hero ~= G.hero then msg("Only the " .. D.heroById[d.hero].name .. " can use that") return false end
    -- The Hook: the grapple never leaves his off hand, so nothing else goes there (nor a bow)
    if slot == "grapple" then return Game.grapple(it) end   -- using it from the bag throws it
    if p.grapple and (OFFHAND[slot] or slot == "bow") then msg("His off hand holds the grapple") return false end
    if slot == "lantern" and p.lantern == it then   -- the hood: open (bright) or shut (dim and quiet)
      it.closed = not it.closed
      msg(it.closed and "You shutter the lantern" or "You open the lantern's hood")
      Game.fx.sfx("door")
      endTurn()
      return true
    end
    if p[slot] == it then
      it.eq = nil; p[slot] = nil
      if slot == "weapon" and p.dagger then p.weapon = p.dagger end
      msg("Put away " .. Game.itemName(it))
    else
      if p[slot] and p[slot] ~= p.dagger then p[slot].eq = nil end
      -- the off hand holds a shield, a wand or a lantern
      if OFFHAND[slot] then
        for o in pairs(OFFHAND) do if o ~= slot and p[o] then p[o].eq = nil; p[o] = nil end end
      end
      p[slot] = it; it.eq = true; msg("Readied " .. Game.itemName(it))
    end
    Game.fx.sfx("pickup")
    endTurn()
    return true
  end
  if it.id == "hook" or it.id == "grapple" then return Game.grapple(it) end
  if it.id == "pick" then
    if G.map.boss then msg("This stone will not yield") return false end
    p.digging = it; msg("Move into a wall to dig")
    return true
  end
  if it.id == "snarekit" then msg("Step into a trap you've spotted to disarm it") return false end
  if k ~= "use" then msg(d.desc) return false end
  local id = it.id
  if id == "food" then p.hunger = math.max(0, p.hunger - Game.FOOD_FILLS); msg("Ate Food")
  elseif id == "medicine" then p.hp = math.min(p.maxhp, p.hp + Game.MEDICINE_HEAL); msg("Wounds close")
  elseif id == "dew" then p.regen = p.regen + Game.DEW_TURNS; msg("A cool calm settles in")
  elseif id == "serum" then p.poison, p.slow, p.en = 0, 0, p.maxen; msg("Clarity returns")
  elseif id == "map" then
    Game.chart()
    msg("The floor's shape becomes clear")
  elseif id == "blink" then
    local free = Gen.freeCells(G.map)
    local went
    for _, c in ipairs(free) do
      if not G.monAt[idx(c.x, c.y)] and cheb(c.x, c.y, p.x, p.y) > 10 and G.map.dist0[idx(c.x, c.y)] then
        Game.fx.burst(p.x, p.y, "*", C.purple)
        p.x, p.y, p.rx, p.ry = c.x, c.y, c.x, c.y
        went = true
        break
      end
    end
    if not went then msg("The rune finds nowhere to send you") return false end   -- kept, not spent
    msg("The world folds")
  elseif id == "whet" then
    if not p.weapon then msg("No weapon to hone") return false end
    p.weapon.dur = D.items[p.weapon.id].dur + 15; msg("Your weapon is keen again")
  elseif id == "bolas" then
    local m = nearestFoe(Game.BOLAS_RANGE)
    if not m then msg("No target in sight") return false end
    Game.fx.shot(p.x, p.y, m.x, m.y, d.g, d.col)
    Game.fx.sfx("bow")
    p.sneak = false
    m.awake = true
    if m.def.ai == "boss" then msg(Game.monName(m) .. " snaps the cords")
    else m.root = math.max(m.root or 0, Game.BOLAS_TURNS); Game.fx.float(m.x, m.y - 0.6, "ROOTED", C.brown); msg(Game.monName(m) .. " is bound") end
    p.attacked = true
  elseif id == "thunder" then
    Game.thunder()
  elseif id == "smoke" or id == "poison" then
    local toxic = id == "poison"
    for dy = -Game.SMOKE_R, Game.SMOKE_R do for dx = -Game.SMOKE_R, Game.SMOKE_R do
      local x, y = p.x + dx, p.y + dy
      if x >= 1 and y >= 1 and x <= G.map.w and y <= G.map.h and not Gen.opaque[tile(x, y)] then
        G.smoke[idx(x, y)] = Game.SMOKE_TURNS
        if toxic then G.toxic[idx(x, y)] = true end
      end
    end end
    for _, m in ipairs(G.mons) do if m.hp > 0 then Game.forget(m) end end   -- the chase is over
    if toxic then for _, m in ipairs(G.mons) do if G.toxic[idx(m.x, m.y)] then Game.poisonMon(m) end end end
    Game.fx.burst(p.x, p.y, "o", toxic and C.lime or C.grey, 3)
    Game.fx.sfx("fire")
    msg(toxic and "A green, choking smoke billows around you" or "Smoke billows around you")
  elseif id == "salt" then
    G.salt = { x = p.x, y = p.y, t = Game.SALT_TURNS }
    Game.fx.burst(p.x, p.y, ".", C.white, 2)
    Game.fx.sfx("pickup")
    msg("You pour a ring of grave salt")
  elseif id == "snare_spike" or id == "snare_dart" or id == "snare_alarm" then
    if not setSnare(it, id:sub(7)) then return false end
  elseif id == "oil" then
    return Game.aimOil(it)   -- thrown by Game.aimFire once a target is picked
  end
  if id == "food" or id == "medicine" or id == "dew" or id == "serum" then Game.fx.sfx("drink") end
  consume(it)
  endTurn()
  return true
end

function Game.dropItem(it)
  local p = G.p
  if p.grapple == it then msg("The grapple never leaves his hand") return false end
  for _, s in ipairs { "weapon", "dagger", "bow", "shield", "armor", "wand", "lantern" } do if p[s] == it then p[s] = nil; it.eq = nil end end
  if it.id == "lantern" then it.closed = nil end   -- set down lit
  for i, o in ipairs(p.bag) do if o == it then table.remove(p.bag, i) break end end
  if not p.dagger then
    for _, o in ipairs(p.bag) do if o.id == "dagger" then o.eq = true; p.dagger = o; break end end
  end
  if not p.weapon and p.dagger then p.weapon = p.dagger end
  if not dropNear(p.x, p.y, it) then   -- nowhere at all to set it down: it stays in the bag
    p.bag[#p.bag + 1] = it
    msg("No room to set that down") return false
  end
  msg("Dropped " .. Game.itemName(it))
end

-- NEARBY list for the HUD ---------------------------------------------
local featName = { tree = { "Tree", D.G.CHECK, C.green }, bush = { "Bush", D.G.CHECK, C.dgreen }, rock = { "Boulder", "0", C.stone },
  pillar = { "Pillar", "0", C.stone }, web = { "Web", "x", C.bone }, chest = { "Chest", D.G.CHEST, C.brown },
  gchest = { "Gilded Chest", D.G.CHEST, C.yellow }, stairs = { "Stairs", ">", C.yellow }, shrine = { "Shrine", "_", C.cyan },
  merchant = { "Pedlar", "@", C.cyan }, tablet = { "Tablet", "n", C.stone }, door = { "Door", "+", C.brown },
  mushroom = { "Glowcap", "\"", C.cyan }, lava = { "Lava", "~", C.ember }, water = { "Water", "~", C.blue },
  coffin = { "Coffin", "=", C.bone }, torch = { "Torch", "i", C.ember }, trap = { "Trap", "^", C.red },
  dune = { "Dune", "~", C.sand }, palm = { "Palm", "Y", C.green }, pyramid = { "Pyramid", "A", C.sand },
  obelisk = { "Obelisk", "|", C.sand }, statue = { "Statue", "&", C.sand }, brazier = { "Brazier", "u", C.ember },
  surf = { "Surf", "~", C.cyan }, sea = { "Sea", "~", C.blue },
  ice = { "Black Ice", "_", C.cyan }, mire = { "Mire", "~", C.dbrown }, puffball = { "Puffball", "o", C.lime },
  vent = { "Fire Vent", "#", C.ember },
  altar = { "Dark Altar", "T", C.red }, camp = { "Campfire", D.G.FLAME, C.ember }, grave = { "Grave", "t", C.bone },
  plinth = { "Vault Prize", "=", C.gold }, vgate = { "Vault Gate", "n", C.gold }, vsealed = { "Sealed Gate", "#", C.gold },
  stump = { "Burnt Stump", "i", C.dgrey } }
-- the sandstone level renames a few familiar things
local sandName = { coffin = { "Sarcophagus", "=", C.gold }, torch = { "Sconce", "i", C.ember }, pillar = { "Column", "0", C.sand },
  tablet = { "Stele", "n", C.sand }, stairs = { "Stairs", ">", C.yellow }, door = { "Stone Door", "+", C.sand } }

function Game.nearby()
  local p = G.p
  local out, seen = {}, {}
  local cand = {}
  local sandy = Gen.sandy[G.map.biome]
  for _, m in ipairs(G.mons) do
    if G.vis[idx(m.x, m.y)] then
      cand[#cand + 1] = { d = cheb(m.x, m.y, p.x, p.y) - 100, name = Game.monName(m), g = m.def.g, col = m.def.col, icon = "mon:" .. Game.monArt(m) }
    end
  end
  for dy = -6, 6 do for dx = -6, 6 do
    local x, y = p.x + dx, p.y + dy
    if x >= 1 and y >= 1 and x <= G.map.w and y <= G.map.h and (dx ~= 0 or dy ~= 0) then
      local i = idx(x, y)
      if G.vis[i] then
        local d = cheb(0, 0, dx, dy)
        local it = G.items[i]
        if it then
          local g, col = Game.itemGlyph(it)
          cand[#cand + 1] = { d = d - 50, name = Game.itemName(it), g = g, col = col, icon = "item:" .. it.id }
        end
        local t = G.map.t[i]
        local f = (sandy and sandName[t]) or featName[t]
        if t == "stairs" and D.biomes[G.map.biome].tombDoor then f = { "Tomb Door", ">", C.yellow } end
        local common = t == "tree" or t == "torch" or t == "dune" or t == "surf" or t == "sea" or t == "palm"
        if f and (t ~= "trap" or G.trapSeen[i]) then
          cand[#cand + 1] = { d = d + (common and 20 or 0), name = f[1], g = f[2], col = f[3], icon = "tile:" .. t }
        end
      end
    end
  end end
  table.sort(cand, function(a, b) return a.d < b.d end)
  for _, c in ipairs(cand) do
    if not seen[c.name] then seen[c.name] = true; out[#out + 1] = c; if #out >= 5 then break end end
  end
  return out
end

-- DAY / NIGHT ----------------------------------------------------------
-- 12 in-game hours pass every TURNS_PER_HALF_DAY turns; a run starts at 08:00.
Game.TURNS_PER_HALF_DAY = 100
Game.START_HOUR = 8
function Game.clock()
  local hours = Game.START_HOUR + (G and G.turn or 0) * 12 / Game.TURNS_PER_HALF_DAY
  return hours % 24, math.floor(hours / 24) + 1
end
-- 0 = full night, 1 = full day; dawn ramps 05-07, dusk 17-19
function Game.daylight()
  local h = Game.clock()
  local function ss(t) t = math.max(0, math.min(1, t)); return t * t * (3 - 2 * t) end
  if h < 12 then return ss((h - 5) / 2) end
  return 1 - ss((h - 17) / 2)
end
-- daylight that actually reaches the player: none indoors
function Game.skyLight()
  if not (G and G.map and D.outdoor[G.map.biome]) then return 0 end
  return Game.daylight()
end

-- =====================================================================
-- NEW MECHANICS: fire, elite affixes, omens, dark altars, secret rooms,
-- sealed vaults, echoes of the fallen, night packs and campfires, boulders.
-- See docs/gameplay-systems.md section 11.
-- =====================================================================

-- the Chart's reveal (also the Eyes of the Deep bargain): every open tile and the walls round it
function Game.chart()
  for i = 1, G.map.w * G.map.h do local t = G.map.t[i]; if t ~= "wall" and t ~= "tree" and t ~= "sea" then G.seen[i] = true end end
  for y = 2, G.map.h - 1 do for x = 2, G.map.w - 1 do
    if Gen.walk[tile(x, y)] then for dy = -1, 1 do for dx = -1, 1 do G.seen[idx(x + dx, y + dy)] = true end end end
  end end
end

local function shuffle(t) for i = #t, 2, -1 do local j = rnd(i); t[i], t[j] = t[j], t[i] end return t end
-- an open floor cell (all eight neighbours walkable) at least minD steps from the start, free of foes and loot
local function openCell(minD)
  local m = G.map
  for _, c in ipairs(Gen.freeCells(m)) do
    local d = m.dist0[idx(c.x, c.y)]
    local i = idx(c.x, c.y)
    if d and d >= minD and not G.monAt[i] and not G.items[i] then
      local ok = true
      for dy = -1, 1 do for dx = -1, 1 do if not Gen.walk[tile(c.x + dx, c.y + dy)] then ok = false end end end
      if ok then return c end
    end
  end
end

-- FIRE ------------------------------------------------------------------------
-- Oil, fire spat by Cinder Imps and the Warden, and Burning elites set tiles alight.
-- Each turn a fire may catch a neighbouring tile that burns (FLAMMABLE: the chance),
-- then burns down: grass and bushes to ash, webs away, trees and palms to stumps
-- (which no longer block sight). Anything standing in flames burns: foes take
-- FIRE_DMG + depth a turn and thrash about; the hero takes FIRE_DMG and catches
-- fire (1 a turn for BURN_TURNS) unless wet. Water puts it out and leaves you wet
-- for WET_TURNS. Foes won't step into fire unless it can't hurt them. At most
-- FIRE_CAP tiles burn at once.
Game.FLAMMABLE = { grass = 0.06, bush = 0.35, web = 0.6, tree = 0.03, palm = 0.03 }   -- tuned so a flask burns a patch (about 30 tiles), now and then a blaze, never the forest
Game.BURNT = { grass = "ash", bush = "ash", web = "floor", tree = "stump", palm = "stump" }
Game.FIRE_TURNS, Game.FIRE_TREE_TURNS, Game.OIL_BURN, Game.TRAIL_TURNS = 3, 5, 3, 2
Game.FIRE_CAP, Game.FIRE_LIGHT_R = 40, 3
Game.FIRE_DMG, Game.BURN_TURNS, Game.WET_TURNS = 3, 2, 2
Game.BURN_DMG = Game.ENCH_FIRE_DMG   -- a turn, to a foe still burning off the flames (an oil fire, the Flame Enchantment)
Game.FIRE_SHOT_IGNITE = 0.4
local NOFIRE = { water = true, surf = true, sea = true, lava = true, void = true, stairs = true }
function Game.fireproof(m) return m.def.lavaproof or m.def.fire or m.def.ai == "boss" or (m.affix and m.affix.burning) or false end
-- any: set fire to any open tile (oil, a burning trail), not only those that burn
function Game.ignite(x, y, turns, any)
  if x < 1 or y < 1 or x > G.map.w or y > G.map.h then return false end
  local t = tile(x, y)
  if NOFIRE[t] then return false end
  if not Game.FLAMMABLE[t] and not (any and Gen.walk[t]) then return false end
  local i = idx(x, y)
  turns = turns or ((t == "tree" or t == "palm") and Game.FIRE_TREE_TURNS or Game.FIRE_TURNS)
  if (G.fire[i] or 0) < turns then G.fire[i] = turns end
  return true
end
function Game.burningAt(x, y) return G and G.fire and G.fire[idx(x, y)] or nil end
local function fireTick()
  if not next(G.fire) then return end
  local w = G.map.w
  local list = {}
  for i in pairs(G.fire) do list[#list + 1] = i end
  table.sort(list)
  local n, new = #list, {}
  for _, i in ipairs(list) do
    local x, y = (i - 1) % w + 1, math.floor((i - 1) / w) + 1
    for dy = -1, 1 do for dx = -1, 1 do
      local nx, ny = x + dx, y + dy
      if (dx ~= 0 or dy ~= 0) and n < Game.FIRE_CAP and nx >= 1 and ny >= 1 and nx <= w and ny <= G.map.h then
        local j = idx(nx, ny)
        local c = Game.FLAMMABLE[G.map.t[j]]
        if c and not G.fire[j] and not new[j] and rnd() < c then new[j] = { nx, ny }; n = n + 1 end
      end
    end end
  end
  for _, i in ipairs(list) do   -- burn down
    local left = G.fire[i] - 1
    if left <= 0 then
      G.fire[i] = nil
      local b = Game.BURNT[G.map.t[i]]
      if b then G.map.t[i] = b end
    else G.fire[i] = left end
  end
  for _, c in pairs(new) do Game.ignite(c[1], c[2]) end
end
-- foes in the flames, or still burning, take their damage
local function burnTick()
  local list = {}
  for _, m in ipairs(G.mons) do
    if m.hp > 0 and not Game.fireproof(m) then
      local t = tile(m.x, m.y)
      if t == "water" or t == "surf" then m.burn = nil
      else
        if G.fire[idx(m.x, m.y)] then
          if (m.burn or 0) == 0 and G.vis[idx(m.x, m.y)] then Game.fx.float(m.x, m.y - 0.6, "ABLAZE", C.ember) end
          m.burn = math.max(m.burn or 0, Game.BURN_TURNS + 1)
        end
        if (m.burn or 0) > 0 then list[#list + 1] = m end
      end
    end
  end
  for _, m in ipairs(list) do
    if m.hp > 0 then
      m.burn = m.burn - 1
      hitCtx = { kind = "fire", weapon = "oil" }
      hurtMon(m, G.fire[idx(m.x, m.y)] and Game.FIRE_DMG + G.depth or Game.BURN_DMG + (G.depth >= 5 and 1 or 0), true)
    end
  end
end
burnPlayer = function()
  local p = G.p
  local t = tile(p.x, p.y)
  if t == "water" or t == "surf" then
    if p.burn > 0 then msg("The water puts out the flames") end
    p.burn, p.wet = 0, Game.WET_TURNS
    return
  end
  if p.wet > 0 then p.wet = p.wet - 1 end
  if G.fire[idx(p.x, p.y)] then
    hurtPlayer(Game.FIRE_DMG, "fire", true)
    if p.wet == 0 then
      if p.burn == 0 then msg("You catch fire! Get clear, or find water"); Game.fx.float(p.x, p.y - 0.6, "ABLAZE", C.ember) end
      p.burn = Game.BURN_TURNS
    end
  elseif p.burn > 0 then
    p.burn = p.burn - 1
    hurtPlayer(1, "fire", true)
  end
end

-- ELITE AFFIXES ---------------------------------------------------------------
Game.VAMP_HEAL = 0.5
Game.THIEF_GOLD, Game.THIEF_FLEE, Game.THIEF_BACK = { 10, 30 }, 10, 1.5
function Game.rollAffixes(m, n)
  n = n or m.plus
  m.affix = m.affix or {}
  local pool = {}
  for _, a in ipairs(D.affixes) do
    if not m.affix[a.id] and not (a.heavyOk == false and Game.hookHeavy(m)) then pool[#pool + 1] = a end
  end
  for _ = 1, n do
    if #pool == 0 then break end
    local k = rnd(#pool)
    m.affix[pool[k].id] = true
    table.remove(pool, k)
  end
end
-- after a foe's blow lands for `dealt` damage
function Game.affixHit(m, dealt)
  if not m.affix or dealt <= 0 or G.dead then return end
  local p = G.p
  if m.affix.vampiric and m.hp > 0 then
    local h = math.max(1, math.floor(dealt * Game.VAMP_HEAL + 0.5))
    m.hp = math.min(m.maxhp, m.hp + h)
    Game.fx.float(m.x, m.y - 0.3, "+" .. h, C.red)
  end
  if m.affix.thieving and not m.loot and p.gold > 0 then
    local take = math.min(p.gold, rnd(Game.THIEF_GOLD[1], Game.THIEF_GOLD[2]))
    p.gold = p.gold - take
    m.loot, m.flee = take, Game.THIEF_FLEE
    msg(Game.monName(m) .. " snatches " .. take .. " coins and runs")
    Game.fx.float(p.x, p.y - 0.6, "-" .. take .. " COINS", C.gold)
  end
end

-- what dying does, beyond the usual (called by killMon)
function Game.onKill(m)
  local p = G.p
  if hitCtx and (hitCtx.kind == "melee" or hitCtx.kind == "throw") then furyGain(1) end
  if m.affix and m.affix.splitting then
    local n = 0
    for dy = -1, 1 do for dx = -1, 1 do
      local x, y = m.x + dx, m.y + dy
      if n < 2 and monFree(x, y, m) then
        local c = spawnMon(m.def, x, y, 0)
        c.hp = math.max(1, math.floor(m.maxhp / 2)); c.maxhp = c.hp
        c.awake, c.vault = true, m.vault
        n = n + 1
      end
    end end
    if n > 0 then msg(Game.monName(m) .. " splits in two") end
  end
  if m.loot then dropNear(m.x, m.y, { id = "gold", n = math.floor(m.loot * Game.THIEF_BACK) }); msg("Your coins spill out, and then some") end
  if m.hunter then
    dropNear(m.x, m.y, Game.newItem("key"))
    dropNear(m.x, m.y, { id = "gold", n = 30 + 10 * G.depth })
    msg("The hunter is down. It carried a key")
  end
  if m.echo then   -- a Revenant: your fallen hero's best gear, and a share of their coins
    local e = m.echo
    if e.item and D.items[e.item.id] then
      local it = Game.newItem(e.item.id, e.item.n or 1); it.plus = e.item.plus or 0
      dropNear(m.x, m.y, it)
    end
    if (e.gold or 0) > 0 then dropNear(m.x, m.y, { id = "gold", n = e.gold }) end
    if G.save.echo then G.save.echo[G.level or 1] = nil end
    G.feat.revenant = true
    msg("The revenant falls. What it guarded is yours again")
  end
end

-- OMENS -----------------------------------------------------------------------
Game.OMEN_CHANCE = 0.4
Game.NIGHT_WAKE = 1.5
Game.forceOmen = nil   -- tests: an omen id to roll every time it fits
function Game.omenFits(o, m)
  if o.need == "coffin" then for _, t in ipairs(m.t) do if t == "coffin" then return true end end return false end
  if o.need == "torches" then return not D.outdoor[m.biome] end
  if o.need == "spiders" then return (G.level or 1) == 1 and not D.outdoor[m.biome] and m.depth >= 2 and m.depth <= 6 end
  return true
end
function Game.rollOmen(m)
  if m.depth < 2 or m.boss then return nil end
  if Game.forceOmen then local o = D.omenById[Game.forceOmen]; return Game.omenFits(o, m) and o or nil end
  if rnd() >= Game.OMEN_CHANCE then return nil end
  local pool = {}
  for _, o in ipairs(D.omens) do if Game.omenFits(o, m) then pool[#pool + 1] = o end end
  return pool[rnd(#pool)]
end
function Game.omen(id) return G and G.omen and G.omen.id == id or false end
function Game.goldMul() return Game.omen("fever") and 2 or 1 end
-- a pile of coins as it is found: the Gold Fever omen, then the hero's coin find (Prospector, Luck)
function Game.coins(n) return math.floor(n * Game.goldMul() * Game.stat("gold") / 100 + 0.5) end
-- spawns some omens add to a floor's monsters
function Game.omenSpawns(pool, nextFree)
  if Game.omen("overgrown") then
    for _ = 1, 4 do local c = nextFree(9); if c then spawnMon(D.monById.arach, c.x, c.y) end end
    for _, c in ipairs(Gen.freeCells(G.map)) do
      if tile(c.x, c.y) == "floor" and rnd() < 0.06 and G.map.dist0[idx(c.x, c.y)] and G.map.dist0[idx(c.x, c.y)] > 3 then setTile(c.x, c.y, "web") end
    end
  elseif Game.omen("hunted") and #pool > 0 then
    local c = nextFree(14) or nextFree(9)
    if c then
      local m = spawnMon(pool[rnd(#pool)], c.x, c.y, 2)
      m.awake, m.hunter = true, true
      Game.rollAffixes(m)
    end
  end
end
local function restlessTick()
  local p = G.p
  for dy = -4, 4 do for dx = -4, 4 do
    local x, y = p.x + dx, p.y + dy
    if tile(x, y) == "coffin" and not G.used[idx(x, y)] and G.vis[idx(x, y)] then
      msg("A lid slides open on its own")
      Game.openCoffin(x, y)
    end
  end end
end

-- a coffin (sarcophagus) opened, by the hero's hand or the Restless Dead
function Game.openCoffin(x, y)
  G.used[idx(x, y)] = true
  if rnd() < 0.4 then
    local sandy = Gen.sandy[G.map.biome]
    setTile(x, y, "rubble"); msg(sandy and "The lid grinds aside. Linen stirs" or "Something stirs in the coffin")
    spawnMon(D.monById[sandy and (rnd() < 0.7 and "mummy" or "scarab") or (G.depth >= 4 and "ghoul" or "skel")], x, y).awake = true
  else
    msg(Gen.sandy[G.map.biome] and "Dry linen and a gilded mask" or "Dust and old bones")
    if rnd() < 0.5 then dropNear(x, y, { id = "gold", n = Game.coins(rnd(8, 20)) }) end
  end
end

-- DARK ALTARS -----------------------------------------------------------------
Game.GLASS, Game.HOLLOW_HUNGER = 1.5, 1.5
Game.BLOOD_PLUS, Game.BLOOD_HP, Game.HOLLOW_EN = 2, 6, 2
function Game.altarOffer(x, y)
  local i = idx(x, y)
  if not G.altars[i] then
    local pool = {}
    for _, b in ipairs(D.bargains) do
      if not G.p.curses[b.id] and not (b.id == "blood" and not G.p.weapon) then pool[#pool + 1] = b end
    end
    shuffle(pool)
    G.altars[i] = { pool[1], pool[2] }
  end
  return G.altars[i]
end
function Game.altar(x, y)
  local i = idx(x, y)
  if G.used[i] then msg("The altar is cold") return end
  local items = {}
  for _, b in ipairs(Game.altarOffer(x, y)) do
    items[#items + 1] = { label = b.name, desc = b.desc, col = C.red, act = function()
      Game.bargain(b.id)
      G.used[i] = true
      Game.fx.shrine(x, y)
      Game.fx.sfx("level")
      Game.ui.close()
    end }
  end
  if #items == 0 then msg("The altar has nothing left to offer you") return end
  items[#items + 1] = { label = "Leave", desc = "Walk away", act = function() Game.ui.close() end }
  Game.ui.menu { title = "Dark Altar", hint = "A boon, and a curse that lasts the run", items = items }
end
function Game.bargain(id)
  local p = G.p
  p.curses[id] = true
  if id == "blood" then
    if p.weapon then p.weapon.plus = (p.weapon.plus or 0) + Game.BLOOD_PLUS end
    p.maxhp = math.max(4, p.maxhp - Game.BLOOD_HP); p.hp = math.min(p.hp, p.maxhp)
    msg("Your blade drinks deep. So does the altar")
  elseif id == "hollow" then
    p.maxen = p.maxen + Game.HOLLOW_EN; p.en = p.maxen
    msg("Breath like a bellows. A hollow in your belly")
  elseif id == "eyes" then
    Game.chart()
    for _, m in ipairs(G.mons) do m.awake, m.forgot = true, nil end
    msg("You see every hall. Every eye opens")
  elseif id == "glass" then msg("Your heart rings like glass")
  elseif id == "tongue" then msg("Your words turn to gold. Your purse to dust") end
end

-- SECRET ROOMS ----------------------------------------------------------------
-- gen.lua walls off a small room behind a cracked wall. Bump it CRACK_HITS times, dig
-- it with a pickaxe, slam a foe or roll a boulder into it. The floor's tablet hints
-- which way it lies.
Game.CRACK_HITS = 3
function Game.hitCrack(x, y)
  local p, i = G.p, idx(x, y)
  local n = (G.cracks[i] or 0) + 1
  G.cracks[i] = n
  p.lunge = { dx = x - p.x, dy = y - p.y, t = Game.LUNGE_T }
  p.sneak = false
  Game.fx.sfx("hit")
  Game.fx.shake(2)
  local w = p.weapon
  if n >= Game.CRACK_HITS or (w and D.items[w.id].breaker) then Game.breakCrack(x, y)   -- a Warpick breaks it in one
  else
    msg(n == 1 and "The wall sounds hollow here" or "Dust trickles from the crack")
    Game.fx.float(x, y - 0.6, "CRACK", C.stone)
  end
  endTurn()
end
function Game.breakCrack(x, y)
  setTile(x, y, "rubble")
  G.cracks[idx(x, y)] = nil
  Game.fx.burst(x, y, D.G.RUBBLE, C.stone, 2)
  Game.fx.shake(4)
  Game.fx.sfx("break")
  msg("The wall gives way. A hidden room")
  Game.fx.float(x, y - 0.6, "SECRET", C.gold)
  if G.map.secret then G.map.secret.found = true end
end
function Game.secretHint(tx, ty)
  local s = G.map.secret
  if not s or s.found then return "" end
  local dx, dy = s.x - tx, s.y - ty
  local dir = math.abs(dx) > math.abs(dy) and (dx > 0 and "EAST" or "WEST") or (dy > 0 and "SOUTH" or "NORTH")
  return ". Scratched beneath: THE " .. dir .. " WALL IS HOLLOW"
end

-- SEALED VAULTS ---------------------------------------------------------------
-- A room with gold-banded gates and a prize on a plinth. Step on the plinth: the
-- gates slam shut and VAULT_WAVES waves rise. Clear them all and the gates open
-- and the prize is yours. Leave the room (a Blink Rune) and the prize crumbles.
Game.VAULT_WAVES = 3
Game.VAULT_MAIN = 0.4   -- chance the prize is the hero's own main weapon, +1 (+2 a quarter of the time)
local function inVault(x, y)
  local v = G.vault
  return v and x >= v.x and x < v.x + v.w and y >= v.y and y < v.y + v.h or false
end
Game.inVault = inVault
function Game.vaultStep()
  local v = G.vault
  if not v or v.state ~= "idle" then return end
  v.state, v.wave = "trial", 0
  for _, g in ipairs(v.gates) do setTile(g.x, g.y, "vsealed") end
  msg("The gates slam shut. Survive the vault")
  Game.fx.float(G.p.x, G.p.y - 0.8, "SEALED", C.gold)
  Game.fx.shake(7)
  Game.fx.sfx("break")
  Game.fx.vault(v)
  Game.vaultWave()
end
function Game.vaultWave()
  local v = G.vault
  v.wave = v.wave + 1
  local pool = {}
  for _, d in ipairs(D.monsters) do
    if (d.lv or 1) == (G.level or 1) and not d.special and d.ai ~= "boss" and d.d[1] <= G.depth and G.depth <= d.d[2] then pool[#pool + 1] = d end
  end
  local cells = {}
  for y = v.y, v.y + v.h - 1 do for x = v.x, v.x + v.w - 1 do
    local t = tile(x, y)
    if (t == "floor" or t == "rubble" or t == "web") and not G.monAt[idx(x, y)] and cheb(x, y, G.p.x, G.p.y) >= 2 then cells[#cells + 1] = { x = x, y = y } end
  end end
  shuffle(cells)
  local n = math.min(#cells, 1 + v.wave + math.floor(G.depth / 3))
  local last
  for k = 1, n do
    local c = cells[k]
    last = spawnMon(pool[rnd(#pool)], c.x, c.y, (k == n and v.wave == Game.VAULT_WAVES) and 1 or 0)   -- the last wave brings an elite
    last.awake, last.vault = true, true
    if last.plus > 0 then Game.rollAffixes(last) end
  end
  msg("Wave " .. v.wave .. " of " .. Game.VAULT_WAVES)
  Game.fx.float(v.px, v.py - 1, "WAVE " .. v.wave, C.gold)
end
local function vaultTick()
  local v = G.vault
  if not v or v.state ~= "trial" then return end
  if not inVault(G.p.x, G.p.y) then
    v.state = "lost"
    for _, g in ipairs(v.gates) do setTile(g.x, g.y, "vgate") end
    G.items[idx(v.px, v.py)] = nil
    msg("You fled the vault. Its prize crumbles to dust")
    return
  end
  for _, m in ipairs(G.mons) do if m.vault and m.hp > 0 then return end end
  if v.wave < Game.VAULT_WAVES then Game.vaultWave() return end
  v.state = "won"
  for _, g in ipairs(v.gates) do setTile(g.x, g.y, "vgate") end
  msg("The vault yields. Claim your prize")
  Game.fx.float(v.px, v.py - 1, "VICTORY", C.gold)
  Game.fx.sfx("level")
  Game.fx.shake(3)
  G.feat.vault = true
  gainXP(10 * G.depth)
end

-- ECHOES OF THE FALLEN --------------------------------------------------------
-- A death leaves a grave on that depth in the next run of the level, guarded by a
-- Revenant of the fallen hero. It fights their way, and carries their best item
-- and ECHO_GOLD of their coins.
Game.ECHO_GOLD = 0.25
function Game.recordEcho()
  local p, save = G.p, G.save
  if G.backdrop or not save then return end
  local best, bv
  for _, it in ipairs(p.bag) do
    local d = D.items[it.id]
    if d and not d.hero and d.kind ~= "quest" and d.kind ~= "key" then
      local v = Game.price(it) + ((d.kind == "use" or d.kind == "ammo") and 0 or 100)   -- gear before supplies
      if not bv or v > bv then best, bv = it, v end
    end
  end
  save.echo = save.echo or {}
  save.echo[G.level or 1] = { depth = G.depth, hero = G.hero, gold = math.floor(p.gold * Game.ECHO_GOLD),
    item = best and { id = best.id, plus = best.plus or 0, n = (D.items[best.id].stack and best.n) or 1 } or nil }
end
local ECHO_WAY = { mage = { ai = "ranged", shot = "*" }, amazon = { ai = "ranged", shot = "-" },
  warrior = { ai = "ranged", shot = "!" }, hook = { ai = "melee", fast = true }, monk = { ai = "melee", fast = true } }
function Game.setupEcho(nextFree)
  local e = G.save.echo and G.save.echo[G.level or 1]
  if not e or e.depth ~= G.depth then return end
  local c = openCell(8) or nextFree(8)   -- in the open, never plugging a corridor
  if not c then return end
  local spot
  for dy = -1, 1 do for dx = -1, 1 do
    local t = tile(c.x + dx, c.y + dy)
    if not spot and (dx ~= 0 or dy ~= 0) and (t == "floor" or t == "grass") and not G.monAt[idx(c.x + dx, c.y + dy)] then spot = { x = c.x + dx, y = c.y + dy } end
  end end
  if not spot then return end
  setTile(c.x, c.y, "grave")
  G.items[idx(c.x, c.y)] = nil
  local h = D.heroById[e.hero] or D.heroes[1]
  local d = G.depth
  local def = setmetatable({ name = "Fallen " .. h.name, hp = 12 + d * 4, dmg = { 2 + math.floor(d / 2), 4 + math.floor(d / 2) }, xp = 20 + d * 5 },
    { __index = D.monById.revenant })
  for k, v in pairs(ECHO_WAY[e.hero] or ECHO_WAY.warrior) do def[k] = v end
  def.art = "fallen_" .. h.id   -- drawn as that hero, gone to the grave (glyph_designs.py FALLEN)
  local m = spawnMon(def, spot.x, spot.y)
  m.echo = e
  G.grave = { x = c.x, y = c.y }
end
local function graveTick()
  local g = G.grave
  if g and not g.seen and G.vis[idx(g.x, g.y)] then
    g.seen = true
    msg("A grave. The name on it is yours. Something stands over it")
  end
end

-- NIGHT & CAMPFIRES -----------------------------------------------------------
-- On the surface (open-sky biomes) the clock matters. At night sleepers wake
-- NIGHT_WAKE times as easily and a pack comes hunting by scent (it loses you in
-- water, or smoke). By day the undead are sluggish under the sun. A campfire lets
-- you rest to the next dawn or dusk for one Food: full health and energy, unless
-- something finds the fire (CAMP_AMBUSH).
Game.PACK_SIZE, Game.CAMP_AMBUSH = 2, 0.25
function Game.outdoors() return G and G.map and D.outdoor[G.map.biome] or false end
function Game.night() return Game.outdoors() and Game.daylight() < 0.25 end
function Game.sunlit() return Game.outdoors() and Game.daylight() > 0.6 end
-- which night it is (1 = the first): each runs 19:00 to 05:00
function Game.nightIndex()
  local hours = Game.START_HOUR + (G and G.turn or 0) * 12 / Game.TURNS_PER_HALF_DAY
  return math.floor((hours + 5) / 24)
end
local function spawnPack(n, near)
  local lv = G.level or 1
  local id = lv == 2 and "jackal" or lv == 5 and "ashghoul" or "wolf"
  local d = Gen.bfs(G.map, G.p.x, G.p.y, true)
  local cells = {}
  for _, c in ipairs(Gen.freeCells(G.map)) do
    local dd = d[idx(c.x, c.y)]
    if dd and not G.monAt[idx(c.x, c.y)] and ((near and dd >= 5 and dd <= 8) or (not near and dd >= 14)) then cells[#cells + 1] = c end
  end
  local c0, k = cells[1], 0
  if not c0 then return 0 end
  for _, c in ipairs(cells) do
    if k < n and cheb(c.x, c.y, c0.x, c0.y) <= 3 then
      local m = spawnMon(D.monById[id], c.x, c.y)
      m.awake, m.pack = true, true
      k = k + 1
    end
  end
  return k
end
Game.spawnPack = spawnPack   -- tests
local function packTick()
  if not Game.outdoors() then return end
  local p = G.p
  local ni = Game.nightIndex()
  if Game.night() and G.packNight ~= ni then
    G.packNight = ni
    if spawnPack(Game.PACK_SIZE + (ni >= 2 and 1 or 0)) > 0 then
      local lv = G.level or 1
      msg(lv == 2 and "Jackals yip in the dark. They have your scent"
        or lv == 5 and "Ash ghouls rise from the cinders. They smell your blood"
        or "Wolves howl. The pack is hunting you")
    end
  end
  local t = tile(p.x, p.y)
  if t == "water" or t == "surf" then   -- water breaks the trail
    local lost = false
    for _, m in ipairs(G.mons) do
      if m.pack and m.awake and cheb(m.x, m.y, p.x, p.y) > 1 then Game.forget(m); lost = true end
    end
    if lost then msg("The pack loses your scent in the water") end
  end
end
function Game.campMenu()
  local dawn = Game.daylight() < 0.5
  Game.ui.menu { title = "Campfire", hint = dawn and "Rest until dawn" or "Rest until dusk", items = {
    { label = dawn and "Camp until dawn" or "Camp until dusk", desc = "Eat 1 Food. Wake rested, if nothing finds the fire first",
      act = function() Game.ui.close(); Game.camp() end },
    { label = "Just rest", desc = "Wait a turn", act = function() Game.ui.close(); Game.wait(true) end },
  } }
end
function Game.camp()
  local p = G.p
  local i = idx(p.x, p.y)
  if tile(p.x, p.y) ~= "camp" then return false end
  if G.used[i] then msg("The fire has burned to ash") return false end
  local food = has("food")
  if not food then msg("You need Food to camp") return false end
  consume(food)
  G.used[i] = true
  p.hunger = math.max(0, p.hunger - Game.FOOD_FILLS)
  local h = Game.clock()
  local target = (h >= 7 and h < 19) and 19 or 7
  local n = math.ceil(((target - h) % 24) * Game.TURNS_PER_HALF_DAY / 12)
  local ambush = rnd() < Game.CAMP_AMBUSH
  if ambush then n = math.floor(n / 2) end
  G.turn = G.turn + n
  G.smoke, G.toxic, G.salt, G.lure = {}, {}, nil, nil
  p.poison, p.slow, p.burn = 0, 0, 0
  p.en, p.mana, p.manaTick = p.maxen, p.maxMana, 0
  p.fury, p.berserk = 0, 0
  if Game.night() then G.packNight = Game.nightIndex() end   -- slept through this night's hunt
  if ambush then
    p.hp = math.min(p.maxhp, p.hp + math.floor((p.maxhp - p.hp) / 2))
    spawnPack(Game.PACK_SIZE, true)
    msg("You wake to growls. Something found the fire")
    Game.fx.shake(4)
  else
    p.hp = p.maxhp
    msg(target == 7 and "You wake at dawn, rested" or "You wake at dusk, rested")
    Game.fx.float(p.x, p.y - 0.6, "RESTED", C.green)
  end
  Game.fx.sfx("level")
  endTurn()
  return true
end

-- BOULDERS --------------------------------------------------------------------
-- Shove a boulder one tile (two with a knock-back weapon) for PUSH_EN energy. It
-- crushes a foe in its way (CRUSH + depth), fills lava or a pool, breaks a hollow
-- wall, flattens a trap, and blocks a corridor (and sight) where it stops.
Game.PUSH_EN, Game.CRUSH = 2, 6
local ROLL_ON = { floor = true, grass = true, rubble = true, ash = true, beach = true, web = true }
function Game.push(x, y, dx, dy)
  local p = G.p
  local wild = Game.berserk()
  if p.en < Game.PUSH_EN and not wild then msg("Too tired to shift the boulder") return false end
  local far = (p.weapon and D.items[p.weapon.id].knock) and 2 or 1
  local under = D.biomes[G.map.biome].grass and "grass" or "floor"
  local bx, by, did = x, y, false
  for _ = 1, far do
    local nx, ny = bx + dx, by + dy
    local t, o = tile(nx, ny), monAt(nx, ny)
    local j = idx(nx, ny)
    if o then
      hitCtx = { kind = "boulder", weapon = "rock", dx = dx, dy = dy }
      Game.fx.float(o.x, o.y - 0.6, "CRUSHED", C.stone)
      Game.fx.shake(5)
      if not hurtMon(o, Game.CRUSH + G.depth) then o.stun = math.max(o.stun, 1) end
      did = true
      break
    elseif t == "lava" or t == "water" then
      setTile(bx, by, under)
      setTile(nx, ny, t == "lava" and "rubble" or "floor")
      msg(t == "lava" and "The boulder sinks into the lava and fills it" or "The boulder splashes down and fills the pool")
      Game.fx.burst(nx, ny, "~", t == "lava" and C.ember or C.blue, 2)
      did = true
      break
    elseif t == "crack" then Game.breakCrack(nx, ny); did = true; break
    elseif (ROLL_ON[t] or t == "trap") and not G.items[j] and not G.fire[j] and not (nx == p.x and ny == p.y) then
      setTile(bx, by, under)
      setTile(nx, ny, "rock")
      G.snares[j] = nil
      if t == "trap" then G.trapSeen[j] = nil; msg("The boulder flattens a trap") end
      bx, by, did = nx, ny, true
      if t == "trap" then break end
    else break end
  end
  if not did then msg("The boulder won't budge") return false end
  if not wild then p.en = p.en - Game.PUSH_EN end
  p.lunge = { dx = dx, dy = dy, t = Game.LUNGE_T }
  p.attacked, p.sneak = true, false
  Game.fx.sfx("hit")
  Game.fx.shake(2)
  endTurn()
  return true
end

-- FLOOR SETUP & THE WORLD'S TURN ----------------------------------------------
function Game.setupFloor(nextFree)
  local m = G.map
  if Game.omen("silent") then local c = openCell(6); if c then setTile(c.x, c.y, "chest") end end
  if Game.omen("pedlar") then
    local any = false
    for _, t in ipairs(m.t) do if t == "merchant" then any = true break end end
    if not any then local c = openCell(8); if c then setTile(c.x, c.y, "merchant") end end
  end
  local s = m.secret
  if s and s.kind == "trove" then   -- coins on the floor, and a trap or two among them
    for _, c in ipairs(s.cells) do
      if tile(c.x, c.y) == "floor" then G.items[idx(c.x, c.y)] = { id = "gold", n = Game.coins(rnd(8, 16) + G.depth * 3) } end
    end
  end
  local v = m.vault
  if v then
    G.vault = { x = v.x, y = v.y, w = v.w, h = v.h, gates = v.gates, px = v.px, py = v.py, state = "idle", wave = 0 }
    local it
    local main = Game.hero().main
    if main and rnd() < Game.VAULT_MAIN then it = Game.newItem(main); it.plus = rnd() < 0.25 and 2 or 1
    else it = rollLoot(true) end
    G.items[idx(v.px, v.py)] = it
  end
  Game.setupEcho(nextFree)
end

local function furyTick()
  local p = G.p
  if p.berserk > 0 then
    if p.berserkFresh then p.berserkFresh = nil
    else
      p.berserk = p.berserk - 1
      if p.berserk == 0 then msg("The fury drains away") end
    end
  elseif p.furyHit then p.furyIdle = 0
  elseif p.fury > 0 then
    p.furyIdle = p.furyIdle + 1
    if p.furyIdle >= Game.FURY_DECAY then p.furyIdle = 0; p.fury = p.fury - 1 end
  end
  p.furyHit = nil
end

worldTick = function()
  ventTick()
  fireTick()
  burnTick()
  if G.dead then return end
  furyTick()
  if Game.omen("restless") then restlessTick() end
  packTick()
  vaultTick()
  graveTick()
end

-- Item descriptions quote rule numbers as {NAME}: fill them in from the constants above.
for _, d in pairs(D.items) do
  if d.desc then d.desc = d.desc:gsub("{([%u_]+)}", function(k) return tostring(assert(Game[k], "no Game." .. k .. " for an item desc")) end) end
end

-- THE CHARACTER SHEET --------------------------------------------------------------
-- Everything the Character screen shows (main.lua openCharacter), from the same
-- Game.stat the rules use. Each row: { group, name, value, desc, delta } where desc
-- spells out the parts and delta is what talents alone add (its colour on screen).
local function fmtNum(v) return v == math.floor(v) and tostring(v) or string.format("%.1f", v) end
function Game.statSheet()
  local p, h = G.p, Game.hero()
  local rows = {}
  for _, d in ipairs(D.stats) do
    local parts = Game.statParts(d.id)
    local v = Game.stat(d.id)
    if d.id == "maxhp" then v = p.maxhp elseif d.id == "maxen" then v = p.maxen end
    local delta = 0
    for _, part in ipairs(parts) do
      if part[1] == "talents" or D.talentByName[part[1]] then delta = delta + (part.mul and (part[2] - 1) or part[2]) end
    end
    if d.id == "crit" then   -- shown for the weapon in hand (or the Monk's fists)
      local main = h.main == "bow" and p.bow or h.main == "wand" and p.wand or nil   -- the hero's own weapon first
      local w = (not Game.fistsNow()) and (main or p.weapon or p.bow or p.wand) or nil
      local base = Game.fistsNow() and Game.fistCrit() + Game.PLUS_CRIT * (p.weapon and p.weapon.plus or 0)
        or (w and D.items[w.id].crit or Game.BARE_CRIT) + Game.PLUS_CRIT * (w and w.plus or 0)
      table.insert(parts, 1, { Game.fistsNow() and (p.weapon and Game.itemName(p.weapon) or "fists") or (w and Game.itemName(w) or "bare hands"), base })
      v = Game.fistsNow() and math.min(d.cap, base + v) or Game.critChance(w)
    end
    local bits = {}
    for _, part in ipairs(parts) do
      local n = part[2]
      bits[#bits + 1] = part[1] .. " " .. (part.mul and ("x" .. fmtNum(n)) or fmtNum(d.id == "regen" and math.floor(n * 10 + 0.5) / 10 or n))
    end
    local desc = d.desc
    if #bits > 0 then desc = (desc ~= "" and (desc .. ". ") or "") .. "From: " .. table.concat(bits, ", ") end
    if d.cap and v >= d.cap then desc = desc .. ". At its cap" end
    local shown = string.format(d.fmt, d.id == "regen" and math.floor(v + 0.5) or v)
    rows[#rows + 1] = { group = d.group, id = d.id, name = d.name, value = shown, desc = desc, delta = d.low and -delta or delta }
  end
  -- the hero's own mechanic
  local function hero(name, value, desc) rows[#rows + 1] = { group = h.name, name = name, value = value, desc = desc, delta = 0 } end
  if p.maxMana > 0 then
    hero("Mana charges", tostring(p.maxMana), "One per bolt")
    hero("Mana recharge", Game.manaRecharge() .. " turns", "Turns for one charge to return")
  end
  if h.fury then
    hero("Fury to Berserk", tostring(Game.furyMax()), "Blows landed, blows taken and kills each add one")
    hero("Berserk", Game.berserkTurns() .. " turns", "Free strikes and throws, +" .. Game.BERSERK_DMG .. " damage, no bracing")
  end
  if h.arrows or p.bow then
    local rate = Game.talent("fletch") and 1 or G.hero == "amazon" and Game.AMAZON_ARROW_RECOVER or (Game.relic("huntknife") and Game.ARROW_RECOVER) or 0
    hero("Arrows recovered", math.floor(rate * 100 + 0.5) .. "%", "From each foe that falls with arrows in it")
    hero("Bow range", tostring(Game.BOW_RANGE + Game.stat("range")), "Tiles")
  end
  if p.wand then hero("Wand range", tostring(Game.CAST_RANGE + Game.stat("range")), "Tiles") end
  if h.throws then hero("Throw range", tostring(Game.THROW_RANGE + Game.stat("range")), "Tiles") end
  if h.grapple or has("hook") then
    hero("Grapple range", tostring(Game.hookRange()), "Tiles")
    if h.grapple then hero("Grapple stun", Game.grappleStun() .. " turns", "Heavy foes and bosses only 1") end
  end
  if h.fists then
    hero("Fist knock-back", tostring(Game.FIST_KNOCK + (Game.talent("palm") and 1 or 0)), "Squares; one more on a critical or a First Strike")
  end
  return rows
end
-- the talents taken, in the order they were first taken: { t, rank }
function Game.talentList()
  local seen, out = {}, {}
  for _, id in ipairs(G.p.taken) do
    if not seen[id] then seen[id] = true; out[#out + 1] = { D.talentById[id], G.p.talents[id] } end
  end
  return out
end
-- what the dungeon adds to every foe here, for the Character screen
function Game.threatLine()
  local th = Game.threat()
  local dmg = math.floor(G.depth / 3) + Game.threatDmg()
  return string.format("+%d%% health, +%d damage", math.floor((th.hp - 1) * 100 + 0.5), dmg)
end

-- FEATS ----------------------------------------------------------------------------
-- One-time bounties of embers (D.feats). Checked when a run ends (main.lua finishRun);
-- returns the feats this run earned for the first time and marks them in the save.
function Game.checkFeats(won)
  local p, s, out = G.p, G.save, {}
  s.feats = s.feats or {}
  local cleared = (G.levelsCleared or 0) + (won and 1 or 0)
  local set = {}
  for k in pairs(G.clearedSet or {}) do set[k] = true end
  if won then set[G.level or 1] = true end
  local bargains = 0
  for id, n in pairs(p.talents) do if D.talentById[id].tier == "bargain" and n > 0 then bargains = bargains + 1 end end
  local ok = {
    ["win_" .. G.hero] = cleared > 0, journey = cleared >= #D.levels,
    level10 = p.lv >= 10, kills100 = G.kills >= 100, rich = p.gold >= 1000,
    bare = won and not p.armor, bargains = won and bargains >= 2,
    revenant = G.feat.revenant, vault = G.feat.vault, maxed = G.feat.maxed, elements = #Game.enchants() >= 3,
  }
  for i = 1, #D.levels do ok["clear_" .. i] = set[i] end
  for _, f in ipairs(D.feats) do
    if ok[f.id] and not s.feats[f.id] then s.feats[f.id] = true; out[#out + 1] = f end
  end
  return out
end

return Game
