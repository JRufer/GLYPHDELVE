-- Static game data: colours, custom glyphs, items, monsters, biomes, lore.
local D = {}

D.BG = {0, 0, 0}  -- jet black
-- biomes open to the sky; everywhere else always gets the night view
-- BIOMES ----------------------------------------------------------------
-- One row per biome; gen.lua, game.lua and render.lua read these flags, not biome names.
--   outdoor   open sky: daylight, wind, day/night        sandy   sandstone dressing (level 2)
--   grass     floor glyphs sway in the wind               tombDoor  the way down is a door, not a ladder hole
--   oasis     its water is oasis water                    shore   the run starts washed up on the beach
--   gen       generator in gen.lua (variant: its option)  fill    tile the map starts filled with
--   solid     keep only the largest open area, turning the rest into this tile (nil: keep everything)
--   torches   wall torches to place
D.biomes = {
  forest     = { outdoor = true, grass = true, gen = "forest", fill = "tree", solid = "tree" },
  ruins      = { gen = "rooms", fill = "wall", solid = "wall", torches = 16 },
  crypt      = { gen = "rooms", variant = true, fill = "wall", solid = "wall", torches = 10 },
  cave       = { gen = "cave", fill = "wall", solid = "wall", torches = 4 },
  vault      = { gen = "vault", fill = "wall", torches = 26 },
  desert     = { outdoor = true, sandy = true, tombDoor = true, oasis = true, shore = true, gen = "desert", fill = "sea", solid = "dune" },
  tomb       = { sandy = true, gen = "tomb", fill = "wall", solid = "wall", torches = 12 },
  necropolis = { sandy = true, gen = "tomb", variant = true, fill = "wall", solid = "wall", torches = 12 },
  sandcave   = { sandy = true, gen = "sandcave", fill = "wall", solid = "wall", torches = 6 },
  sunvault   = { sandy = true, gen = "sunvault", fill = "wall", torches = 20 },
  -- Level III preview biomes
  frost      = { outdoor = true, gen = "frost", fill = "tree", solid = "tree" },
  fungal     = { gen = "fungal", fill = "wall", solid = "wall", torches = 2 },
  forge      = { gen = "forge", fill = "wall", solid = "wall", torches = 18 },
  icecave    = { gen = "icecave", fill = "wall", solid = "wall", torches = 12 },
  frostkeep  = { gen = "frostkeep", fill = "wall", solid = "wall", torches = 14 },
  mirebog    = { gen = "mirebog", fill = "wall", solid = "wall", torches = 4 },
  rootdeep   = { gen = "rootdeep", fill = "wall", solid = "wall", torches = 4 },
  ashwaste   = { outdoor = true, gen = "ashwaste", fill = "tree", solid = "tree" },
  magmadeep  = { gen = "magmadeep", fill = "wall", solid = "wall", torches = 14 },
}
D.outdoor, D.sandy = {}, {}   -- lookups by biome id, built from the rows above
for id, b in pairs(D.biomes) do D.outdoor[id], D.sandy[id] = b.outdoor or nil, b.sandy or nil end

D.C = {
  stone = {0.56, 0.56, 0.57}, dstone = {0.40, 0.40, 0.42}, white = {0.92, 0.92, 0.90},
  brown = {0.62, 0.37, 0.18}, dbrown = {0.42, 0.26, 0.15}, orange = {0.95, 0.56, 0.20},
  green = {0.36, 0.58, 0.40}, dgreen = {0.24, 0.42, 0.28}, lime = {0.62, 0.78, 0.35},
  yellow = {1.0, 0.92, 0.22}, gold = {0.95, 0.68, 0.20}, red = {1.0, 0.42, 0.30},
  cyan = {0.30, 0.82, 0.82}, blue = {0.30, 0.48, 0.80}, purple = {0.68, 0.38, 0.74},
  pink = {0.90, 0.50, 0.65}, cream = {0.96, 0.86, 0.62}, bone = {0.82, 0.80, 0.70},
  ember = {1.0, 0.45, 0.12}, grey = {0.62, 0.62, 0.62}, dgrey = {0.36, 0.36, 0.37},
  teal = {0.25, 0.60, 0.55}, moss = {0.45, 0.55, 0.30},
  sand = {0.86, 0.72, 0.46}, dsand = {0.62, 0.50, 0.30}, lapis = {0.25, 0.42, 0.80},
  steel = {0.80, 0.85, 0.90},   -- polished silver (The Hook's grapple)
}

-- custom 8x8 glyphs, stored in the atlas at byte codes 128+
D.G = { CHECK = "\128", BRICK = "\129", TUFT = "\130", CHEST = "\131", FLAME = "\132",
        GEM = "\133", COIN = "\134", PIP = "\135", CURSOR = "\136", SLAB = "\137",
        DOTS = "\138", RUBBLE = "\139", BLOCK = "\140", AMPULE = "\141" }
D.custom = {
  [128] = {"11001100","11001100","00110011","00110011","11001100","11001100","00110011","00110011"},
  [129] = {"11101110","11101110","00000000","10111011","10111011","00000000","11101110","11101110"},
  [130] = {"00000000","00000000","00010000","00010010","01010010","01001010","00000000","00000000"},
  [131] = {"00000000","01111110","11111111","11000011","11111111","11011011","11111111","00000000"},
  [132] = {"00010000","00011000","00111000","00111100","01101110","01100110","00111100","00011000"},
  [133] = {"00000000","00011000","00111100","01111110","01111110","00111100","00011000","00000000"},
  [134] = {"00011000","00111100","00011000","00111100","01111110","01111110","00111100","00000000"},
  [135] = {"00000000","01111110","01111110","01111110","01111110","01111110","01111110","00000000"},
  [136] = {"11000000","11110000","11111100","11111111","11111100","11110000","11000000","00000000"},
  [137] = {"00000000","11110111","11110111","00000000","00000000","01111011","01111011","00000000"},
  [138] = {"00000000","01100000","01100000","00000110","00000110","00000000","00110000","00110000"},
  [139] = {"00000000","00000000","00001100","01101100","01100000","00000110","00110110","00110000"},
  [140] = {"11111111","11111111","11111111","11111111","11111111","11111111","11111111","11111111"},
  [141] = {"00111100","00011000","00011000","00111100","01111110","01111110","01111110","00111100"}, -- ampule: a stoppered vial
}

local C, G = D.C, D.G

-- ITEMS ---------------------------------------------------------------
-- A {NAME} in a desc is filled in from Game.NAME when game.lua loads, so the text follows the rule.
D.items = {
  -- weapons: dmg range, energy cost, durability
  dagger = {name="Dagger", g="!", col=C.cream, kind="weapon", dmg={2,4}, crit=18, en=1, dur=70, flurry=true, desc="Light. Two quick stabs at half damage, each its own critical; triple damage on an unaware foe"},
  sword  = {name="Sword",  g="/", col=C.white, kind="weapon", dmg={3,6}, crit=12, en=1, dur=60, desc="Reliable blade. One foe, cheap to swing"},
  axe    = {name="Axe",    g="P", col=C.gold,  kind="weapon", dmg={4,8}, crit=8, en=2, dur=50, cleave=true, desc="Heavy. Cleaves every foe around you"},
  spear  = {name="Spear",  g="|", col=C.brown, kind="weapon", dmg={3,5}, crit=10, en=1, dur=55, reach=true, desc="Strikes two tiles in a line. Wait with it set, and the first foe to step up takes a free thrust"},
  maul   = {name="Maul",   g="Y", col=C.stone, kind="weapon", dmg={4,8}, crit=6, en=2, dur=55, knock=true, desc="Heavy. Knocks foes back into walls and worse"},
  mace   = {name="Mace",   g="T", col=C.grey,  kind="weapon", dmg={5,9}, crit=8, en=2, dur=65, stun=true, desc="Heavy. Every hit stuns for a turn"},
  scythe = {name="Scythe", g="}", col=C.bone,  kind="weapon", dmg={2,5}, crit=10, en=1, dur=55, arc=true, desc="Sweeps the square you strike and the two beside it, cutting webs and brush"},
  rapier = {name="Rapier", g=">", col=C.steel, kind="weapon", dmg={3,5}, crit=16, en=1, dur=50, lunge=true, desc="Lunge: strike a foe two squares off in a line, stepping in beside it"},
  flail  = {name="Flail",  g="{", col=C.grey,  kind="weapon", dmg={3,6}, crit=8, en=2, dur=60, momentum=true, desc="Heavy. Each hit in a row on the same foe swings harder; goes through Ironhide"},
  whip   = {name="Whip",   g="<", col=C.brown, kind="weapon", dmg={2,4}, crit=10, en=1, dur=50, lash=true, desc="Lashes a foe two squares off, over gaps, and slows it"},
  warpick = {name="Warpick", g="7", col=C.stone, kind="weapon", dmg={3,6}, crit=8, en=2, dur=65, breaker=true, desc="Heavy. Double damage to big foes, bosses and Ironhide; breaks a cracked wall in one blow"},
  -- the Monk's own: fists still (they knock back, punch and crit as fists), a plus harder.
  -- Never plain: found, bought or begun with at +1 or +2. Never wears out
  knuckles = {name="Brass Knuckles", g="=", col=C.gold, kind="weapon", fists=true, hero="monk", en=1, desc="Brass over the fists. Every punch hits harder by the plus and lands a critical more often, and still drives the foe back"},
  bow    = {name="Bow",    g=")", col=C.brown, kind="bow", dmg={3,6}, crit=12, dur=45, desc="Press F to loose an arrow"},
  arrows = {name="Arrows", g="-", col=C.cream, kind="ammo", stack=true, desc="Ammunition for a bow"},
  shield = {name="Shield", g="]", col=C.brown, kind="shield", dur=40, block=0.25, brace=0.8, desc="Blocks blows. Waiting braces it"},
  -- Level 2 only (lv=2): a polished bronze disc. Braced, it sends shots back
  mirror = {name="Bronze Mirror", g="[", col=C.gold, kind="shield", dur=35, block=0.15, brace=0.5, reflect=true, lv=2, desc="Weak guard, but braced it reflects arrows, spit and fire"},
  -- the off hand: open for light, shut for stealth; set it down to light a room
  lantern = {name="Hooded Lantern", g="q", col=C.ember, kind="lantern", desc="Use to open or shut the hood. Open: +{LANTERN_OPEN} light, foes wake easier. Shut: quieter. Drop it to light a room"},
  -- the Mage's wand: held in the off hand (instead of a shield), fires magic bolts
  wand   = {name="Wand",   g="/", col=C.cyan, kind="wand", dmg={3,6}, crit=10, hero="mage", desc="Press F to cast a bolt. One mana charge each"},
  cloak  = {name="Cloak",  g="n", col=C.orange, kind="armor", armor=1, desc="Armor 1"},
  mail   = {name="Mail",   g="H", col=C.grey,   kind="armor", armor=2, desc="Armor 2"},
  -- charms: passive while carried
  feather = {name="Feather", g="~", col=C.white,  kind="charm", desc="Traps do not trigger"},
  scale   = {name="Scale",   g="^", col=C.teal,   kind="charm", desc="Armor +1"},
  moss    = {name="Moss",    g="*", col=C.moss,   kind="charm", desc="Slowly mends wounds"},
  leaf    = {name="Leaf",    g="*", col=C.green,  kind="charm", desc="Hunger grows slower"},
  cinder  = {name="Cinder",  g="*", col=C.ember,  kind="charm", desc="Your light reaches further"},
  ankh    = {name="Ankh",    g="t", col=C.gold,   kind="charm", lv=2, desc="Survive one killing blow at 1 health. Then it crumbles"},
  fang    = {name="Fang",    g="v", col=C.bone,   kind="charm", desc="Kills restore 1 health"},
  -- relics: hero power-ups. Taken on pickup (no bag slot), last the whole run,
  -- and only ever found by the hero they belong to (hero=)
  focus     = {name="Focus Crystal", g="*", col=C.cyan,   kind="relic", hero="mage",    desc="Regain a mana charge every {MANA_FOCUS} turns instead of {MANA_RECHARGE}"},
  vessel    = {name="Mana Vessel",   g="o", col=C.blue,   kind="relic", hero="mage",    desc="+1 mana charge. Each one found adds another"},
  huntknife = {name="Huntress Knife", g="!", col=C.orange, kind="relic", hero="amazon", desc="Your arrows never miss"},
  bandolier = {name="Bandolier",     g="=", col=C.brown,  kind="relic", hero="warrior", desc="Thrown daggers stoke your Fury, and a dagger thrown while Berserk pins the foe for {PIN_TURNS} turns"},
  barbline  = {name="Barbed Line",   g="J", col=C.steel,  kind="relic", hero="hook",    desc="The grapple reaches {BARB_RANGE} tiles instead of {HOOK_RANGE}"},
  reel      = {name="Reel Strike",   g="!", col=C.steel,  kind="relic", hero="hook",    desc="The critical after a pull deals triple damage instead of double"},
  ironpalm  = {name="Iron Palm",     g="=", col=C.gold,   kind="relic", hero="monk",    desc="A foe your fists drive into something solid takes {PALM_SLAM} instead of {FIST_SLAM}"},
  crane     = {name="Crane Feather", g="~", col=C.cream,  kind="relic", hero="monk",    desc="{CRANE_CRIT}% of your bare-handed blows are critical instead of {FIST_CRIT}%"},
  -- enchantments: rare. Taken on pickup (no bag slot) and kept for the run. Each imbues
  -- whatever you strike with (blade, arrows, wand bolts, thrown daggers, the grapple) with
  -- its element: a foe it touches takes damage every turn after. Hold any number of
  -- different ones; a second of the same element adds nothing. See game.lua ENCHANTMENTS.
  ench_fire   = {name="Flame Enchantment", g=G.FLAME, col=C.ember,  kind="enchant", el="fire",   desc="Your strikes set foes ablaze: {ENCH_FIRE_DMG} a turn for {ENCH_FIRE_TURNS} turns, and they thrash about. Fire-born foes shrug it off"},
  ench_shock  = {name="Storm Enchantment", g="z",    col=C.yellow, kind="enchant", el="shock",  desc="Your strikes shock: {ENCH_SHOCK_DMG} a turn for {ENCH_SHOCK_TURNS} turns, double in water, and a spark leaps to a foe beside it"},
  ench_poison = {name="Venom Enchantment", g="~",    col=C.lime,   kind="enchant", el="poison", desc="Your strikes poison: {ENCH_POISON_DMG} a turn for {ENCH_POISON_TURNS} turns. The slowest, the longest"},
  -- consumables
  food     = {name="Food",     g="%", col=C.orange, kind="use", stack=true, desc="Fills the belly"},
  medicine = {name="Medicine", g="&", col=C.red,    kind="use", stack=true, desc="Restores health"},
  dew      = {name="Dew",      g="u", col=C.cyan,   kind="use", stack=true, desc="Makes health regenerate"},
  serum    = {name="Serum",    g="j", col=C.gold,   kind="use", stack=true, desc="Cures ailments, restores energy"},
  oil      = {name="Oil",      g="o", col=C.ember,  kind="use", stack=true, desc="Aim with left/right, then throw: sets four squares ablaze"},
  bolas    = {name="Bolas",    g=":", col=C.brown, kind="use", stack=true, desc="Hurl at the nearest foe. Roots it for {BOLAS_TURNS} turns"},
  thunder  = {name="Thunder Stone", g="%", col=C.yellow, kind="use", stack=true, desc="Smash it: every foe within {THUNDER_R} squares is thrown back a square and stunned for a turn. A foe thrown into something solid takes {KNOCK_SLAM}"},
  smoke    = {name="Smoke Bomb", g="\"", col=C.grey, kind="use", stack=true, desc="A cloud that blocks sight. Foes who lose you forget you"},
  poison   = {name="Poison Bomb", g="\"", col=C.lime, kind="use", stack=true, desc="A smoke bomb laced with venom. Foes inside it or wandering in are poisoned"},
  salt     = {name="Grave Salt", g=",", col=C.white, kind="use", stack=true, desc="A ring wraiths cannot cross. Inside it they are solid"},
  snare_spike = {name="Spike Snare", g="^", col=C.red,    kind="use", stack=true, desc="Set beside you. Spikes the next foe to step on it"},
  snare_dart  = {name="Dart Snare",  g="^", col=C.lime,   kind="use", stack=true, desc="Set beside you. Stuns the next foe to step on it"},
  snare_alarm = {name="Alarm Snare", g="^", col=C.yellow, kind="use", stack=true, desc="Set beside you. Its bell draws nearby foes to it"},
  map      = {name="Chart",    g="?", col=C.cream,  kind="use", stack=true, desc="Reveals this floor"},
  blink    = {name="Blink Rune", g="?", col=C.purple, kind="use", stack=true, desc="Whisks you elsewhere"},
  -- tools: used from the bag (or a hotkey), wear down with use
  pick     = {name="Pickaxe", g="(", col=C.grey, kind="tool", dur=5, desc="Use it, then move into a wall to dig through"},
  snarekit = {name="Snare Kit", g="+", col=C.bone, kind="tool", dur=10, desc="Step into a spotted trap to disarm it and keep it as a snare"},
  grapple  = {name="Silver Grapple", g="J", col=C.steel, kind="grapple", en=1, hero="hook", desc="The Hook's own. Always in his off hand and never wears out. F or G throws it: stuns the foe {GRAPPLE_STUN} turns, and one dragged into reach takes a critical from your weapon"},
  hook     = {name="Grappling Hook", nothero="hook", g="J", col=C.grey, kind="tool", dur=20, en=1, desc="Press G (or use it) to yank the nearest foe to you. Heavy foes pull you to them"},
  -- packs: taken on pickup, no bag slot; one per run
  pack     = {name="Delver's Pack", g="8", col=C.brown, kind="pack", desc="+{PACK_SLOTS} bag slots for the rest of the run. Uses no slot"},
  whet     = {name="Whetstone", g="=", col=C.grey,  kind="use", stack=true, desc="Restores and hones your weapon"},
  key      = {name="Key",      g="f", col=C.yellow, kind="key", stack=true, desc="Opens a gilded chest"},
  sunstone = {name="Sunstone", g=G.GEM, col=C.yellow, kind="quest", desc="It hums with stolen daylight"},
  sundisk  = {name="Sun Disk", g="o", col=C.gold, kind="quest", desc="The island's stolen noon, cast in gold"},
  frostheart  = {name="Frost Heart", g=G.GEM, col=C.cyan, kind="quest", desc="Winter's heart, still beating cold"},
  lanternseed = {name="Lantern Seed", g="o", col=C.teal, kind="quest", desc="It glows like a held breath"},
  forgeheart  = {name="Forge Heart", g=G.GEM, col=C.ember, kind="quest", desc="A coal that has burned since the first fire"},
}
for id, it in pairs(D.items) do it.id = id end

-- loot tables: {id, weight, minDepth}
D.loot = {
  {"food",10,1},{"medicine",9,1},{"dew",4,1},{"serum",4,2},{"oil",5,2},{"map",3,1},{"blink",3,2},
  {"whet",3,2},{"hook",2,2},{"pack",2,2},{"pick",2,2},{"snarekit",2,2},{"bolas",4,1},{"thunder",4,1},{"knuckles",3,1},{"smoke",3,2},{"poison",2,3},{"salt",3,4},
  {"maul",2,3},{"lantern",2,1},{"mirror",2,2},{"ankh",1,3},{"arrows",6,1},{"key",3,1},{"dagger",3,1},{"sword",3,1},{"spear",3,1},{"axe",3,2},
  {"mace",2,4},{"scythe",3,1},{"rapier",2,2},{"whip",2,2},{"flail",2,3},{"warpick",2,3},{"bow",3,1},{"wand",2,1},{"shield",3,1},{"cloak",2,1},{"mail",1,4},
  {"feather",1,1},{"scale",1,2},{"moss",1,2},{"leaf",1,1},{"cinder",1,1},{"fang",1,3},
  -- relics (each hero only rolls its own; all but the Mana Vessel once per run)
  {"focus",2,2},{"vessel",3,2},{"huntknife",3,2},{"bandolier",3,2},{"barbline",2,2},{"reel",2,2},{"ironpalm",3,2},{"crane",2,2},
  -- enchantments: rare (and never one you already hold). The Pedlar sometimes has one too
  {"ench_fire",1,2},{"ench_poison",1,2},{"ench_shock",1,3},
}

-- HEROES -----------------------------------------------------------------
-- Chosen on the title screen. Legacy upgrades apply to all of them on top of these.
-- kit: starting items, the first of each kind equipped. kitPlus: starting plus per kit item id. main: the weapon the Pedlar always
-- stocks at +1 (rarely +2) for this hero. See docs/game-mechanics.md.
D.heroes = {
  { id = "warrior", name = "Warrior", hp = 20, en = 3, kit = { "sword", "dagger" }, main = "sword", throws = true, fury = true,
    desc = "Steel and grit. Throws daggers, and Fury built in the thick of a fight turns him Berserk" },
  { id = "mage", name = "Mage", hp = 12, en = 3, mana = 3, kit = { "wand", "dagger" }, main = "wand",
    desc = "Frail, but casts magic bolts from a wand. Mana charges refill over time" },
  { id = "amazon", name = "Amazon", hp = 24, en = 3, melee = 1, kit = { "bow", "dagger" }, main = "bow", arrows = 6, kitPlus = { bow = 1 },
    desc = "Strong and quick to shoot. Starts with a +1 bow and 6 arrows" },
  { id = "hook", name = "The Hook", hp = 16, en = 3, kit = { "sword", "grapple" }, main = "sword", grapple = true,
    desc = "Lean, with forged silver arms. His grapple stuns and drags foes onto his sword for a critical" },
  -- fists: bare-handed (no weapon readied) he hits for FIST_DMG, may land a critical,
  -- and every blow knocks the foe back a square (two on a critical). See game.lua FISTS
  { id = "monk", name = "Monk", hp = 18, en = 3, kit = {}, fists = true, main = "knuckles",
    desc = "Fights with his fists. Every blow drives foes back a square, two on a critical, and slams them into walls. Brass Knuckles make them hit harder" },
}
D.heroById = {}
for _, h in ipairs(D.heroes) do D.heroById[h.id] = h end

-- MONSTERS -------------------------------------------------------------
-- ai: melee | erratic | ranged | web | slow | phase | boss
-- Behaviour flags (game.lua reads these, never a monster's id or colour):
--   shot      glyph of its ranged shot ("*" when unset)      fire      the shot is a fireball (lit, burns)
--   venom     chance its spit blinds instead of wounding     lavaproof walks on lava unharmed
--   noSurf    will not wade into the surf                     heavy     too big for knock-back or the hook to move
--   undead    sluggish under an open sky by day (acts every other turn)
--   special   never in a floor's normal spawns (night packs, revenants): game.lua places them
D.monsters = {
  {id="rat",      name="Rat",       g="r", col=C.brown,  hp=5,  dmg={1,2}, xp=6,  d={1,3}, ai="melee",  desc="Bold when hungry. Always hungry"},
  {id="bat",      name="Bat",       g="b", col=C.purple, hp=4,  dmg={1,2}, xp=7,  d={1,4}, ai="erratic", fast=true, desc="Flits about without pattern"},
  {id="hatch",    name="Hatchling", g="a", col=C.lime,   hp=4,  dmg={1,3}, xp=7,  d={1,3}, ai="melee",  desc="Newly hatched, already biting"},
  {id="wriggler", name="Wriggler",  g="w", col=C.pink,   hp=7,  dmg={1,3}, xp=9,  d={1,4}, ai="melee",  poison=true, desc="Its bite festers"},
  {id="snake",    name="Adder",     g="S", col=C.gold,   hp=9,  dmg={2,3}, xp=12, d={2,5}, ai="melee",  poison=true, desc="Patient and venomous"},
  {id="arach",    name="Arachnid",  g="A", col=C.purple, hp=11, dmg={2,4}, xp=15, d={2,6}, ai="web",    desc="Spins webs that bind"},
  {id="archer",   name="Archer",    g="R", col=C.bone,   hp=9,  dmg={2,4}, xp=16, d={2,7}, ai="ranged", shot="-", desc="Dead hands, steady aim"},
  {id="skel",     name="Skeleton",  g="s", col=C.bone,   hp=13, dmg={2,5}, xp=16, d={3,6}, ai="melee", undead=true,  desc="Rattles toward the living"},
  {id="undead",   name="Undead",    g="U", col=C.red,    hp=22, dmg={3,6}, xp=22, d={3,7}, ai="slow", undead=true,   desc="Slow. Do not let it corner you"},
  {id="ghoul",    name="Ghoul",     g="G", col=C.yellow, hp=18, dmg={3,6}, xp=24, d={4,8}, ai="melee", undead=true,  desc="Feeds on what the crypt keeps"},
  {id="myco",     name="Myconid",   g="M", col=C.cyan,   hp=16, dmg={2,4}, xp=22, d={5,8}, ai="melee",  slow=true, desc="Its spores weigh on the limbs"},
  {id="wraith",   name="Wraith",    g="W", col=C.cyan,   hp=14, dmg={3,5}, xp=28, d={5,8}, ai="phase", undead=true,  drain=true, desc="Walks through walls. Drinks vigor"},
  {id="imp",      name="Cinder Imp",g="i", col=C.ember,  hp=12, dmg={3,5}, xp=26, d={6,8}, ai="ranged", shot="*", fire=true, lavaproof=true, fast=false, desc="Spits fire from afar"},
  {id="ogre",     name="Ogre",      g="O", col=C.moss,   hp=36, dmg={5,9}, xp=40, d={6,8}, ai="slow", heavy=true,   desc="A wall with fists"},
  {id="warden",   name="Vault Warden", g="V", col=C.ember, hp=95, dmg={5,9}, xp=200, d={99,99}, ai="boss", fire=true, desc="Keeper of the Sunstone",
    summon={"imp","skel"}, drop="sunstone", callMsg="The Warden calls its servants", fallMsg="The Warden falls. Something gleams"},
  -- Level 2, the Isle of Sands (lv=2: only spawn there)
  {id="scarab",   name="Scarab",    g="c", col=C.teal,   hp=5,  dmg={1,2}, xp=6,  d={1,3}, lv=2, ai="melee",  desc="A beetle the size of a fist, all jaw"},
  {id="jackal",   name="Jackal",    g="j", col=C.dsand,  hp=6,  dmg={1,3}, xp=8,  d={1,4}, lv=2, ai="erratic", fast=true, desc="Circles, then darts in"},
  {id="scorpion", name="Scorpion",  g="x", col=C.orange, hp=8,  dmg={1,3}, xp=10, d={1,5}, lv=2, ai="melee",  poison=true, desc="The tail finds the gap in any armor"},
  {id="cobra",    name="Spitting Cobra", g="S", col=C.lime, hp=9, dmg={2,4}, xp=15, d={1,6}, lv=2, ai="ranged", venom=0.35, desc="Spits venom from afar"},
  {id="ushabti",  name="Ushabti",   g="u", col=C.lapis,  hp=13, dmg={2,5}, xp=16, d={2,6}, lv=2, ai="melee",  desc="A clay servant, still working"},
  {id="mummy",    name="Mummy",     g="m", col=C.bone,   hp=22, dmg={3,6}, xp=22, d={1,7}, lv=2, ai="slow", undead=true, noSurf=true,   desc="Slow. Its grip is not"},
  {id="locusts",  name="Locust Swarm", g="y", col=C.lime, hp=8, dmg={2,3}, xp=18, d={4,8}, lv=2, ai="erratic", fast=true, desc="A buzzing cloud of mouths"},
  {id="sandwraith", name="Sand Wraith", g="W", col=C.sand, hp=14, dmg={3,5}, xp=28, d={5,8}, lv=2, ai="phase", undead=true, drain=true, desc="Blows through stone like wind"},
  {id="colossus", name="Colossus",  g="K", col=C.sand,   hp=36, dmg={5,9}, xp=40, d={6,8}, lv=2, ai="slow", heavy=true, noSurf=true,   desc="A temple statue that stood up"},
  {id="pharaoh",  name="Hollow Pharaoh", g="P", col=C.gold, hp=100, dmg={5,9}, xp=200, d={99,99}, lv=2, ai="boss", desc="Keeper of the Sun Disk",
    summon={"mummy","scarab"}, drop="sundisk", callMsg="The Pharaoh raises its servants", fallMsg="The Pharaoh crumbles to dust. Gold gleams"},
  -- Level III preview
  -- Level III Rimefrost, IV Glowcap Warrens, V Cinder Forge. slowShot: its shot slows the hero;
  -- trail: leaves fire where it crawls; sporeproof: spore clouds and mire don't hold it.
  -- A boss's power (game.lua Game.bossPower) fires as it calls its servants: freeze | mire | vents
  {id="snowsprite", name="Snow Sprite", g="s", col=C.cyan, hp=6, dmg={1,3}, xp=10, d={1,3}, lv=3, ai="erratic", fast=true, desc="A whirl of snow that bites"},
  {id="rimestalker", name="Rime Stalker", g="Y", col=C.white, hp=16, dmg={3,5}, xp=24, d={1,5}, lv=3, ai="melee", fast=true, desc="Hunts by the sound of breath on cold air"},
  {id="icemaw", name="Ice Maw", g="w", col=C.cyan, hp=14, dmg={3,5}, xp=20, d={3,6}, lv=3, ai="melee", desc="It waits under the ice for footsteps"},
  {id="frostarcher", name="Frozen Archer", g="R", col=C.cyan, hp=10, dmg={3,5}, xp=22, d={4,8}, lv=3, ai="ranged", shot="-", undead=true, desc="Frozen at its post, still loosing arrows"},
  {id="yeti", name="Yeti", g="Y", col=C.white, hp=34, dmg={5,8}, xp=38, d={5,8}, lv=3, ai="slow", heavy=true, desc="A wall of white fur. Slow, until it isn't"},
  {id="icewraith", name="Ice Wraith", g="W", col=C.cyan, hp=14, dmg={3,5}, xp=28, d={6,8}, lv=3, ai="phase", undead=true, drain=true, desc="Drifts through the ice walls of the keep"},
  {id="rimejarl", name="The Rime Jarl", g="J", col=C.cyan, hp=120, dmg={5,9}, xp=200, d={99,99}, lv=3, ai="boss", power="freeze", desc="Winter's king. Where he stamps, the ground turns to ice",
    summon={"rimestalker","frostarcher"}, drop="frostheart", callMsg="The Jarl stamps. The ground freezes and his hunters come", fallMsg="The Jarl shatters. Something glitters in the frost"},
  {id="sporeling", name="Sporeling", g="t", col=C.purple, hp=9, dmg={2,4}, xp=16, d={1,4}, lv=4, ai="melee", sporeproof=true, desc="A walking glowcap. Spore clouds don't trouble it"},
  {id="glowmoth", name="Glowmoth", g="m", col=C.cyan, hp=5, dmg={1,2}, xp=9, d={1,4}, lv=4, ai="erratic", fast=true, sporeproof=true, desc="Flutters to any light, yours included"},
  {id="mirelurker", name="Mire Lurker", g="L", col=C.moss, hp=16, dmg={3,5}, xp=22, d={3,6}, lv=4, ai="melee", sporeproof=true, desc="Lies in the mire with only its eyes showing"},
  {id="sporespitter", name="Spore Spitter", g="p", col=C.lime, hp=10, dmg={2,4}, xp=20, d={3,7}, lv=4, ai="ranged", shot="o", slowShot=true, sporeproof=true, desc="Its spores weigh on the limbs"},
  {id="rootwyrm", name="Root Wyrm", g="Z", col=C.dbrown, hp=36, dmg={5,8}, xp=38, d={5,8}, lv=4, ai="slow", heavy=true, sporeproof=true, desc="A root that grew hungry"},
  {id="mycoknight", name="Mycelid Knight", g="K", col=C.purple, hp=24, dmg={4,7}, xp=30, d={6,8}, lv=4, ai="melee", sporeproof=true, desc="A knight the fungus wore home"},
  {id="mothercap", name="The Mycelial Mother", g="M", col=C.purple, hp=110, dmg={4,8}, xp=200, d={99,99}, lv=4, ai="boss", power="mire", sporeproof=true, desc="Mother of the Warrens. She seeds the ground with mire and puffballs",
    summon={"sporeling","glowmoth"}, drop="lanternseed", callMsg="The Mother shudders. Mire and spores spread around her", fallMsg="The Mother wilts. A seed glows among the gills"},
  {id="emberbat", name="Ember Bat", g="b", col=C.ember, hp=5, dmg={1,3}, xp=9, d={1,4}, lv=5, ai="erratic", fast=true, lavaproof=true, desc="Roosts in chimneys. Never cools"},
  {id="ashghoul", name="Ash Ghoul", g="g", col=C.grey, hp=14, dmg={2,5}, xp=16, d={1,4}, lv=5, ai="melee", undead=true, desc="What the fire left, still walking"},
  {id="forgehand", name="Forgehand", g="h", col=C.orange, hp=12, dmg={3,5}, xp=22, d={3,7}, lv=5, ai="ranged", shot="*", fire=true, lavaproof=true, desc="Flings white-hot rivets"},
  {id="slaggolem", name="Slag Golem", g="G", col=C.ember, hp=30, dmg={4,7}, xp=36, d={3,8}, lv=5, ai="slow", heavy=true, lavaproof=true, desc="Cooled iron that never quite cooled"},
  {id="lavaslug", name="Magma Slug", g="S", col=C.ember, hp=26, dmg={4,6}, xp=30, d={5,8}, lv=5, ai="slow", lavaproof=true, trail=true, desc="Leaves fire where it crawls"},
  {id="flamewraith", name="Flame Wraith", g="W", col=C.orange, hp=16, dmg={3,6}, xp=30, d={6,8}, lv=5, ai="phase", undead=true, lavaproof=true, desc="Passes through basalt like smoke"},
  {id="bellowsking", name="The Bellows King", g="K", col=C.ember, hp=130, dmg={5,10}, xp=200, d={99,99}, lv=5, ai="boss", power="vents", fire=true, desc="An iron furnace on legs. When he pumps his bellows, every vent erupts",
    summon={"slaggolem","forgehand"}, drop="forgeheart", callMsg="The King pumps his bellows. Every vent roars", fallMsg="The King's fire goes out. A heart-coal still burns"},
  -- placed by game.lua, never in a floor's spawns: the night pack on the Thornwood's surface,
  -- and the Revenant of the hero who last fell on a floor (it takes that hero's way of fighting)
  {id="wolf",     name="Wolf",      g="d", col=C.grey,   hp=7,  dmg={1,3}, xp=9,  d={99,99}, ai="melee", special=true, desc="Hunts at night, by scent. Water breaks the trail"},
  {id="revenant", name="Revenant",  g="@", col=C.grey,   hp=12, dmg={2,4}, xp=30, d={99,99}, ai="melee", special=true, desc="What is left of a delver who fell here. It still holds their best gear"},
}
D.monById = {}
for _, m in ipairs(D.monsters) do D.monById[m.id] = m end

-- BIOMES per depth -----------------------------------------------------
D.depths = {
  {biome="forest", names={"Thornwood Verge","Hollow Grove","The Wilting Mile"}},
  {biome="ruins",  names={"Forgotten Passage","Sunken Cloister","Broken Arcade"}},
  {biome="ruins",  names={"Hall of Dust","The Low Archive","Drowned Stair"}},
  {biome="crypt",  names={"Weeping Ossuary","Spider Crypt","Chapel of Moths"}},
  {biome="crypt",  names={"The Long Sleep","Gravewarden Row","Vault of Names"}},
  {biome="cave",   names={"Fungal Hollow","Glowmire","The Dripping Dark"}},
  {biome="cave",   names={"Sporefall Deep","Blind Lake","Rootless Cavern"}},
  {biome="vault",  names={"The Ember Vault"}},
}
D.MAXDEPTH = #D.depths

-- Level 2: a desert island of dunes and pyramids above sandstone tombs
D.sandDepths = {
  {biome="desert",   names={"Shore of Lost Kings","Sunscorch Isle","The Shifting Strand"}},
  {biome="tomb",     names={"Hall of the Ibis","Antechamber of Reeds","The Painted Passage"}},
  {biome="tomb",     names={"Corridor of Ra","Gallery of Jackals","The Gilded Way"}},
  {biome="necropolis", names={"Chamber of Canopics","The Sleeping Court","Hall of Sarcophagi"}},
  {biome="necropolis", names={"The Embalmers' Rest","Tomb of the Nameless Queen","Vault of Linen"}},
  {biome="sandcave", names={"Sandstone Deep","The Buried River","Hollow of Scarabs"}},
  {biome="sandcave", names={"Well of Dust","The Sunless Oasis","Roots of the Pyramid"}},
  {biome="sunvault", names={"The Sun Throne"}},
}

D.sandLore = {
  "Painted reeds and a boat: THE KING SAILED WEST AND THE SUN WENT WITH HIM",
  "A scratched warning: the clay ones do not sleep",
  "Rows of jackals, each with a lamp",
  "The glyphs read: EIGHT HALLS DOWN SITS THE NOON THAT WAS TAKEN",
  "A robber's tally, then nothing",
  "The glyphs read: WATER BELOW THE SAND. DRINK AND LIVE",
  "A painted scale: a heart against a feather",
  "Carved in haste: fire keeps the wrapped ones back",
  "A mural of the island ringed by gold waves",
  "The glyphs read: THE PHARAOH IS HOLLOW. WHAT FILLS HIM IS STOLEN",
}

D.lore = {
  "The stone reads: THE SUN WAS NOT LOST. IT WAS LOCKED AWAY",
  "Scratched low on the wall: do not wait for the slow ones",
  "A tally of days, abandoned after the ninth row",
  "The stone reads: EIGHT STAIRS DOWN, ONE LIGHT UP",
  "Someone carved: the Warden only keeps what we gave it",
  "A faded mural of a city under a black disc",
  "The stone reads: STEEL DULLS. PLAN FOR IT",
  "Carved in haste: webs burn",
  "A child's drawing of a door with a sun behind it",
  "The stone reads: REST IS A WEAPON",
}

-- LEVELS: each is its own run, chosen from the title screen
D.levels = {
  { name = "The Thornwood", short = "I", desc = "Forest, ruins, crypts and caves. Eight depths",
    depths = D.depths, lore = D.lore, boss = "warden", guards = { "imp", "ghoul" },
    winTitle = "THE SUN RETURNS", winLine = "You carried the Sunstone out of the dark" },
  { name = "The Isle of Sands", short = "II", desc = "A desert island of dunes, pyramids and sandstone tombs",
    depths = D.sandDepths, lore = D.sandLore, boss = "pharaoh", guards = { "mummy", "ushabti" },
    winTitle = "NOON RETURNS", winLine = "You carried the Sun Disk up into the light" },
}

-- Levels III-V: one land each, eight depths and a biome boss. gen= on a depth overrides
-- the biome's generator (lair: the boss hall), pool= is the lair's hazard, torches= its light
D.frostDepths = {
  {biome="frost",     names={"Rimefrost Reach","The White Waste","Pinefall"}},
  {biome="frost",     names={"Hoarfrost Hollow","The Frozen Mere","Wolfsteeth Ridge"}},
  {biome="icecave",   names={"The Blue Throat","Glass Caverns","Icicle Gallery"}},
  {biome="icecave",   names={"The Singing Ice","Frozen Falls","Hall of Rime"}},
  {biome="icecave",   names={"The Deep Freeze","Crystal Sink","Where the Light Stops"}},
  {biome="frostkeep", names={"The Jarl's Gate","Hall of Shields","The Cold Barracks"}},
  {biome="frostkeep", names={"The Long Hall","Hearth Without Fire","Throne Stair"}},
  {biome="frostkeep", gen="lair", pool="ice", names={"Hall of the Rime Jarl"}},
}
D.fungalDepths = {
  {biome="fungal",   names={"The Glowcap Warrens","Sporefall","The Soft Dark"}},
  {biome="fungal",   names={"Gillwood","The Breathing Cave","Lantern Hollow"}},
  {biome="mirebog",  names={"The Sucking Mire","Bogglow","The Drowned Garden"}},
  {biome="mirebog",  names={"Reedmouth","The Still Water","Mudlight Marsh"}},
  {biome="rootdeep", names={"The Root Halls","Under the Mycelium","Taproot Way"}},
  {biome="rootdeep", names={"The Knotted Dark","Heartwood Tunnels","The Old Growth"}},
  {biome="fungal",   names={"The Gill Cathedral","Spore Nave","The Choir of Caps"}},
  {biome="fungal", gen="lair", pool="mire", torches=14, names={"The Mother's Bed"}},
}
D.forgeDepths = {
  {biome="ashwaste",  names={"The Ash Waste","Cinderfield","The Burnt Road"}},
  {biome="ashwaste",  names={"Smoke Hills","The Charred Wood","Glassplain"}},
  {biome="forge",     names={"The Cinder Forge","Bellows Row","The Slag Halls"}},
  {biome="forge",     names={"The Quench Pits","Anvil Deep","The Smelting Floor"}},
  {biome="forge",     names={"The Rivet Works","Hammerfall","The Coal Stores"}},
  {biome="magmadeep", names={"The Magma Deep","Red Throat","The Boiling Dark"}},
  {biome="magmadeep", names={"Under the Furnace","The Molten Road","Heart of Slag"}},
  {biome="forge", gen="lair", pool="lava", names={"Throne of the Bellows King"}},
}
D.frostLore = {
  "Carved in the ice: KEEP OFF THE BLACK ICE. IT DOES NOT LET GO",
  "A frozen hand still holds a torch",
  "The runes read: THE JARL STOLE WINTER'S HEART AND WEARS IT",
  "Scratched deep: stalkers hunt by breath. Breathe slow",
  "A tally of nights, each a little shakier",
  "The runes read: SLIDE INTO THEM. THE ICE HITS HARDER THAN YOU",
  "A mural of a giant crowned in icicles",
  "Carved in haste: the archers never sleep. They never wake either",
  "The runes read: EIGHT HALLS DOWN SITS THE KING WHO STOPPED SPRING",
  "A frozen pack, half full of food. The owner is not here",
}
D.fungalLore = {
  "A note pinned with a thorn: DON'T KICK THE PUFFBALLS. OR DO, NEAR THEM",
  "The walls breathe here",
  "Scrawled in glowing dust: THE MOTHER SEEDS THE MIRE",
  "A boot, stuck fast in the mud. No foot in it",
  "A diagram of a spore cloud, with little stick figures asleep inside",
  "Scratched into a cap: the moths come to light. Put yours out",
  "Glowing letters: EVERYTHING DOWN HERE IS ONE THING, UNDERNEATH",
  "A knight's oath carved in a shield, half eaten by mould",
  "Scrawled: the spitters slow you. Close in fast or not at all",
  "A child's drawing of a mushroom with a smiling face. Someone crossed out the smile",
}
D.forgeLore = {
  "Stamped in iron: THE VENTS BREATHE ON THE KING'S COUNT",
  "A tally of hammer strikes, thousands long",
  "The plate reads: HE BURNS THE COAL OF THE FIRST FIRE",
  "Soot letters: count the vents. Step after they roar",
  "A melted helmet. The face inside it was made of iron too",
  "Stamped in iron: QUOTA. QUOTA. QUOTA",
  "Scratched in ash: the slugs leave fire. Don't follow them close",
  "A smith's mark: a hammer and a heart",
  "The plate reads: WHEN THE BELLOWS FILL, EVERY VENT SPEAKS",
  "Written in soot: water would put him out. There is no water here",
}
D.levels[3] = { name = "Rimefrost", short = "III", desc = "Snowfields, ice caverns and the Jarl's frozen keep. Eight depths",
  depths = D.frostDepths, lore = D.frostLore, boss = "rimejarl", guards = { "frostarcher", "yeti" },
  winTitle = "WINTER BREAKS", winLine = "You carried the Frost Heart out of the snow" }
D.levels[4] = { name = "The Glowcap Warrens", short = "IV", desc = "Glowing fungus, sucking mire and root-choked tunnels. Eight depths",
  depths = D.fungalDepths, lore = D.fungalLore, boss = "mothercap", guards = { "sporeling", "rootwyrm" },
  winTitle = "THE DARK BLOOMS", winLine = "You carried the Lantern Seed up into the air" }
D.levels[5] = { name = "The Cinder Forge", short = "V", desc = "Ash wastes, a fire-vent forge and the magma deep. Eight depths",
  depths = D.forgeDepths, lore = D.forgeLore, boss = "bellowsking", guards = { "forgehand", "slaggolem" },
  winTitle = "THE FORGE GOES COLD", winLine = "You carried the Forge Heart out of the fire" }

-- OMENS ----------------------------------------------------------------
-- From depth 2, a floor has an OMEN_CHANCE (game.lua) chance of one of these, named under the
-- floor name as it opens. need: only where the floor allows it (game.lua Game.omenFits).
D.omens = {
  { id = "silent",   name = "Silent Halls",  col = C.teal,   desc = "Sleepers wake half as often. An extra chest" },
  { id = "restless", name = "Restless Dead", col = C.bone,   desc = "Coffins open by themselves as you pass", need = "coffin" },
  { id = "blackout", name = "Blackout",      col = C.dgrey,  desc = "Every torch is out", need = "torches" },
  { id = "fever",    name = "Gold Fever",    col = C.gold,   desc = "Gold falls twice as thick. Foes hit 1 harder" },
  { id = "overgrown",name = "Overgrown",     col = C.purple, desc = "Webs everywhere, and twice the spiders", need = "spiders" },
  { id = "hunted",   name = "Hunted",        col = C.red,    desc = "An elite hunts you from the start. Only smoke throws it off" },
  { id = "pedlar",   name = "Quiet Pedlar",  col = C.cyan,   desc = "A Pedlar is here, and his prices are down a fifth" },
}
D.omenById = {}
for _, o in ipairs(D.omens) do D.omenById[o.id] = o end

-- DARK ALTARS: a boon tied to a curse for the rest of the run. An altar offers two
-- you don't already carry; the curse is listed in red on the HUD.
D.bargains = {
  { id = "blood",  name = "Blood for Steel", desc = "Your weapon gains +2. Max health -6" },
  { id = "hollow", name = "Hollow Belly",    desc = "+2 max energy. You hunger half again as fast" },
  { id = "eyes",   name = "Eyes of the Deep",desc = "Every floor starts charted. Every foe starts awake" },
  { id = "glass",  name = "Glass Heart",     desc = "You deal half again the damage, and take half again" },
  { id = "tongue", name = "Gilded Tongue",   desc = "The Pedlar's prices are halved. Chests hold no coins" },
}
D.bargainById = {}
for _, b in ipairs(D.bargains) do D.bargainById[b.id] = b end

-- ELITE AFFIXES: a +1 elite gets one, a +2 elite two. Shown as a prefix on its name
-- and a coloured mark over it. heavyOk = false: not for foes too big to split or flee.
D.affixes = {
  { id = "vampiric", name = "Vampiric", col = C.red,    desc = "heals by half the damage it deals" },
  { id = "ironhide", name = "Ironhide", col = C.steel,  desc = "shrugs off the first blow, then takes 1 less" },
  { id = "swift",    name = "Swift",    col = C.yellow, desc = "acts twice a turn" },
  { id = "burning",  name = "Burning",  col = C.ember,  desc = "leaves fire where it walks; fire can't hurt it" },
  { id = "thieving", name = "Thieving", col = C.gold,   desc = "steals coins and runs; kill it to get them back with interest" },
  { id = "splitting",name = "Splitting",col = C.lime,   desc = "splits in two when it dies", heavyOk = false },
  { id = "warded",   name = "Warded",   col = C.cyan,   desc = "takes half damage from anything thrown or shot" },
}
D.affixById = {}
for _, a in ipairs(D.affixes) do D.affixById[a.id] = a end

-- STATS ----------------------------------------------------------------
-- Every number the hero's build can move. Game.stat(id) is the one place each is worked
-- out (game.lua, STATS); the Character screen lists them in this order with where each
-- point comes from. cap: the most the stat can reach (talent armor has its own, below).
D.stats = {
  { id = "might",  group = "Offence", name = "Might",       fmt = "+%d",   desc = "Added to every melee blow" },
  { id = "aim",    group = "Offence", name = "Aim",         fmt = "+%d",   desc = "Added to every arrow, bolt and thrown dagger" },
  { id = "crit",   group = "Offence", name = "Crit chance", fmt = "%d%%",  cap = 60, desc = "Chance a blow or shot with the weapon in hand is a critical" },
  { id = "critmul",group = "Offence", name = "Crit damage", fmt = "x%.1f", desc = "What a critical multiplies the blow by" },
  { id = "range",  group = "Offence", name = "Range",       fmt = "+%d",   cap = 3, desc = "Extra tiles for the bow, wand, thrown dagger and grapple" },
  { id = "maxhp",  group = "Defence", name = "Max health",  fmt = "%d",    desc = "" },
  { id = "armor",  group = "Defence", name = "Armor",       fmt = "%d",    desc = "Taken off every blow that lands (a blow always does at least 1)" },
  { id = "block",  group = "Defence", name = "Block",       fmt = "%d%%",  cap = 60, desc = "Chance to stop a blow outright. Waiting braces a shield for far more" },
  { id = "dodge",  group = "Defence", name = "Dodge",       fmt = "%d%%",  cap = 35, desc = "Chance a blow or shot misses you" },
  { id = "regen",  group = "Defence", name = "Regen",       fmt = "%d",    desc = "Health mended per 100 turns" },
  { id = "maxen",  group = "Utility", name = "Max energy",  fmt = "%d",    desc = "" },
  { id = "luck",   group = "Utility", name = "Luck",        fmt = "%d",    desc = "Each point: better level-up cards, a 3% second roll on loot, +5% coins" },
  { id = "light",  group = "Utility", name = "Light",       fmt = "%d",    desc = "How far your light reaches, in tiles" },
  { id = "hunger", group = "Utility", name = "Hunger",      fmt = "%d%%",  desc = "How fast hunger grows", low = true },
  { id = "xp",     group = "Utility", name = "XP gain",     fmt = "%d%%",  desc = "" },
  { id = "gold",   group = "Utility", name = "Coin find",   fmt = "%d%%",  desc = "" },
  { id = "bag",    group = "Utility", name = "Bag slots",   fmt = "%d",    desc = "" },
}
D.statById = {}
for _, s in ipairs(D.stats) do D.statById[s.id] = s end
D.TALENT_ARMOR_CAP = 2   -- armor from talents (stat armor); armorx (Heavy Plating, Iron Body) sits on top

-- TALENTS ----------------------------------------------------------------
-- Every level up deals three of these and the player keeps one (game.lua, TALENTS).
-- tier: common | rare | bargain (a big gain, a small cost) | epic (bought into the pool
--   in Legacy) | hero (dealt at milestone levels, to that hero only)
-- group: off | def | util (a deal is never all one group)
-- stat: what one rank adds (see D.stats; mend = a rank of Mending, maxmana = a charge)
-- flag: a rule checked in game.lua by Game.talent(id)
-- cost: the red line on a bargain's card      needs: "ranged" | "shield" | "rhythm"
-- half: dealt half as often     mastery: joins the pool at that hero's Mastery rank 2
D.talents = {
  -- common
  { id = "might",    name = "Might",        tier = "common", group = "off",  max = 5, stat = { might = 1 }, desc = "+1 melee damage" },
  { id = "marksman", name = "Marksman",     tier = "common", group = "off",  max = 5, stat = { aim = 1 }, needs = "ranged", desc = "+1 damage with arrows, bolts and thrown daggers" },
  { id = "keen",     name = "Keen Edge",    tier = "common", group = "off",  max = 5, stat = { crit = 5 }, desc = "+5% critical chance" },
  { id = "vitality", name = "Vitality",     tier = "common", group = "def",  max = 5, stat = { maxhp = 6 }, desc = "+6 max health, healed at once" },
  { id = "hide",     name = "Thick Hide",   tier = "common", group = "def",  max = 2, stat = { armor = 1 }, half = true, desc = "+1 armor" },
  { id = "guard",    name = "Guard",        tier = "common", group = "def",  max = 5, stat = { block = 5 }, desc = "+5% block. With no shield, half of it as a parry" },
  { id = "nimble",   name = "Nimble",       tier = "common", group = "def",  max = 5, stat = { dodge = 4 }, desc = "+4% dodge" },
  { id = "mending",  name = "Mending",      tier = "common", group = "def",  max = 4, stat = { mend = 1 }, desc = "Mend 1 health every 16 turns. Further ranks: every 13, 10, 8" },
  { id = "endure",   name = "Endurance",    tier = "common", group = "util", max = 2, stat = { maxen = 1 }, desc = "+1 max energy" },
  { id = "fortune",  name = "Fortune",      tier = "common", group = "util", max = 5, stat = { luck = 1 }, desc = "+1 Luck: better cards, better loot, more coins" },
  { id = "reach",    name = "Long Reach",   tier = "common", group = "off",  max = 3, stat = { range = 1 }, needs = "ranged", desc = "+1 range for bow, wand, thrown dagger and grapple" },
  { id = "lamp",     name = "Lamplight",    tier = "common", group = "util", max = 2, stat = { light = 1 }, desc = "+1 light radius" },
  { id = "stomach",  name = "Iron Stomach", tier = "common", group = "util", max = 3, stat = { hunger = -15 }, desc = "Hunger grows 15% slower" },
  { id = "study",    name = "Quick Study",  tier = "common", group = "util", max = 3, stat = { xp = 10 }, desc = "+10% experience" },
  { id = "prospect", name = "Prospector",   tier = "common", group = "util", max = 3, stat = { gold = 20 }, desc = "+20% coins" },
  { id = "pockets",  name = "Deep Pockets", tier = "common", group = "util", max = 2, stat = { bag = 2 }, desc = "+2 bag slots" },
  -- rare
  { id = "duelist",  name = "Duelist",      tier = "rare", group = "off",  max = 3, stat = { might = 1, crit = 5 }, desc = "+1 melee damage and +5% critical chance" },
  { id = "sharp",    name = "Sharpshooter", tier = "rare", group = "off",  max = 2, stat = { aim = 1, range = 1 }, needs = "ranged", desc = "+1 ranged damage and +1 range" },
  { id = "bulwark",  name = "Bulwark",      tier = "rare", group = "def",  max = 1, stat = { armor = 1, block = 5 }, desc = "+1 armor and +5% block" },
  { id = "survivor", name = "Survivor",     tier = "rare", group = "def",  max = 2, stat = { maxhp = 6, mend = 1 }, desc = "+6 max health and a rank of Mending" },
  { id = "execute",  name = "Executioner",  tier = "rare", group = "off",  max = 2, stat = { critmul = 0.5 }, desc = "Criticals multiply by half as much again (x2.5, then x3)" },
  { id = "wind",     name = "Second Wind",  tier = "rare", group = "def",  max = 1, flag = true, desc = "Once a floor, falling under a quarter health heals 30% of it" },
  { id = "thirst",   name = "Bloodthirst",  tier = "rare", group = "def",  max = 2, flag = true, desc = "Every kill restores 1 health" },
  { id = "thorns",   name = "Thorns",       tier = "rare", group = "def",  max = 3, flag = true, desc = "A foe that hits you up close takes 1" },
  { id = "runup",    name = "Running Start",tier = "rare", group = "off",  max = 2, flag = true, desc = "After 3 steps without attacking, your next blow deals +2" },
  { id = "scavenge", name = "Scavenger",    tier = "rare", group = "util", max = 2, flag = true, desc = "Foes drop loot 15% more often" },
  { id = "steady",   name = "Steady Hands", tier = "rare", group = "util", max = 1, flag = true, desc = "Weapons, bows and shields wear half as fast" },
  { id = "opport",   name = "Opportunist",  tier = "rare", group = "off",  max = 1, flag = true, desc = "+50% damage to stunned, rooted and slowed foes" },
  -- bargains
  { id = "glass",    name = "Glass Cannon",     tier = "bargain", group = "off",  max = 1, stat = { might = 3, aim = 3, maxhp = -8 }, desc = "+3 damage on every attack", cost = "-8 max health" },
  { id = "edge",     name = "Berserker's Edge", tier = "bargain", group = "off",  max = 1, stat = { crit = 12, armorx = -1 }, desc = "+12% critical chance", cost = "-1 armor" },
  { id = "plating",  name = "Heavy Plating",    tier = "bargain", group = "def",  max = 1, stat = { armorx = 2, maxen = -1 }, desc = "+2 armor", cost = "-1 max energy" },
  { id = "giant",    name = "Giant's Blood",    tier = "bargain", group = "def",  max = 1, stat = { maxhp = 14, hunger = 25 }, desc = "+14 max health", cost = "Hunger grows 25% faster" },
  { id = "gambler",  name = "Gambler",          tier = "bargain", group = "util", max = 1, stat = { luck = 3, dodge = -10 }, desc = "+3 Luck", cost = "-10% dodge" },
  { id = "tunnel",   name = "Tunnel Vision",    tier = "bargain", group = "off",  max = 1, stat = { range = 2, aim = 2, light = -2 }, needs = "ranged", desc = "+2 range and +2 ranged damage", cost = "-2 light radius" },
  { id = "reckless", name = "Reckless",         tier = "bargain", group = "off",  max = 1, stat = { might = 2, maxen = 1, block = -10 }, desc = "+2 melee damage and +1 max energy", cost = "-10% block" },
  { id = "price",    name = "Blood Price",      tier = "bargain", group = "def",  max = 1, stat = { maxhp = -6 }, flag = true, desc = "Mend 1 health every 4 turns", cost = "-6 max health" },
  -- epic: locked until bought in Legacy (id "t_" .. id)
  { id = "twin",     name = "Twin Strike", tier = "epic", group = "off",  max = 1, flag = true, desc = "One melee blow in five lands twice" },
  { id = "ricochet", name = "Ricochet",    tier = "epic", group = "off",  max = 1, flag = true, needs = "ranged", desc = "A shot that lands jumps to a second foe within 2 tiles for half damage" },
  { id = "star",     name = "Lucky Star",  tier = "epic", group = "util", max = 1, stat = { luck = 2 }, flag = true, desc = "+2 Luck, and every critical shakes coins loose" },
  { id = "stone",    name = "Stoneskin",   tier = "epic", group = "def",  max = 1, flag = true, desc = "The first blow that lands on each floor does nothing" },
  { id = "conduct",  name = "Conductor",   tier = "epic", group = "off",  max = 1, flag = true, needs = "rhythm", desc = "On the beat: critical chance +20% instead of +10%, and damage x1.75 instead of x1.5" },
  { id = "reaper",   name = "Reaper",      tier = "epic", group = "util", max = 1, flag = true, desc = "A melee kill gives back the energy the blow cost" },
  -- hero talents (milestone levels)
  { id = "fuse",     name = "Short Fuse",    tier = "hero", hero = "warrior", group = "off", max = 1, flag = true, desc = "Berserk at 4 Fury, not 5" },
  { id = "rage",     name = "Long Rage",     tier = "hero", hero = "warrior", group = "off", max = 1, flag = true, desc = "Berserk lasts 6 turns, not 4" },
  { id = "fan",      name = "Knife Fan",     tier = "hero", hero = "warrior", group = "off", max = 1, flag = true, mastery = true, desc = "A thrown dagger that lands also cuts one foe beside its target" },
  { id = "well",     name = "Deep Well",     tier = "hero", hero = "mage", group = "util", max = 2, stat = { maxmana = 1 }, desc = "+1 mana charge" },
  { id = "mind",     name = "Quick Mind",    tier = "hero", hero = "mage", group = "util", max = 2, flag = true, desc = "Mana returns 1 turn sooner (never faster than every 3)" },
  { id = "over",     name = "Overcharge",    tier = "hero", hero = "mage", group = "off", max = 1, flag = true, mastery = true, desc = "The bolt that spends your last charge deals double damage" },
  { id = "fletch",   name = "Fletcher",      tier = "hero", hero = "amazon", group = "util", max = 1, flag = true, desc = "Recover every arrow from the fallen, and find 3 more on each new floor" },
  { id = "pierce",   name = "Piercing Shot", tier = "hero", hero = "amazon", group = "off", max = 1, flag = true, desc = "An arrow that lands flies on into the next foe behind, within 3 tiles" },
  { id = "volley",   name = "Volley",        tier = "hero", hero = "amazon", group = "off", max = 1, flag = true, mastery = true, desc = "One shot in five looses a second arrow for free" },
  { id = "chain",    name = "Long Chain",    tier = "hero", hero = "hook", group = "def", max = 1, flag = true, desc = "The grapple stuns for 3 turns, not 2" },
  { id = "whip",     name = "Whiplash",      tier = "hero", hero = "hook", group = "off", max = 1, flag = true, desc = "A foe dragged in slams the ground: every other foe beside it takes 2" },
  { id = "barbs",    name = "Barbs",         tier = "hero", hero = "hook", group = "off", max = 1, flag = true, mastery = true, desc = "A grappled foe is poisoned for 4 turns" },
  { id = "palm",     name = "Open Palm",     tier = "hero", hero = "monk", group = "off", max = 1, flag = true, desc = "Your fists knock a foe back one square further" },
  { id = "flow",     name = "Flow",          tier = "hero", hero = "monk", group = "def", max = 1, flag = true, desc = "+5% dodge for every foe beside you" },
  { id = "ironbody", name = "Iron Body",     tier = "hero", hero = "monk", group = "def", max = 1, flag = true, mastery = true, desc = "+1 armor while fighting with your fists" },
}
D.talentById, D.talentByName = {}, {}
for _, t in ipairs(D.talents) do D.talentById[t.id] = t; D.talentByName[t.name] = t end
D.tierCol = { common = C.white, rare = C.cyan, bargain = C.red, epic = C.gold, hero = C.purple }
D.tierName = { common = "Common", rare = "Rare", bargain = "Bargain", epic = "Epic", hero = "Hero" }

-- LEGACY (meta progression) -------------------------------------------
-- Bought with embers between runs (main.lua, Legacy). A rank costs cost x (rank + 1).
-- tab: body | kit | fortune | talents | heroes     hero: a hero's Mastery track
D.legacyTabs = {
  { id = "body",    name = "Body",    desc = "The hero's own strength" },
  { id = "kit",     name = "Kit",     desc = "What you set out with" },
  { id = "fortune", name = "Fortune", desc = "Luck, coins and embers" },
  { id = "talents", name = "Talents", desc = "Control over the level-up cards" },
  { id = "heroes",  name = "Heroes",  desc = "A Mastery track for each hero" },
}
D.legacy = {
  {id="vigor",   tab="body", name="Vigor",     max=5, cost=25, desc="+4 max health per rank"},
  {id="stamina", tab="body", name="Stamina",   max=2, cost=60, desc="+1 max energy per rank"},
  {id="keeneye", tab="body", name="Keen Eye",  max=5, cost=30, desc="+2% critical chance per rank"},
  {id="fleet",   tab="body", name="Fleet",     max=5, cost=30, desc="+2% dodge per rank"},
  {id="mender",  tab="body", name="Mender",    max=2, cost=60, desc="Wounds mend on their own every 12 turns, then 10 (from 14)"},
  {id="breath",  tab="body", name="Deep Breath", max=3, cost=40, desc="Heal 10% of max health per rank on each new floor"},
  {id="pack",    tab="kit", name="Packrat",   max=3, cost=30, desc="+2 bag slots per rank"},
  {id="lantern", tab="kit", name="Lantern",   max=2, cost=40, desc="+1 light radius per rank"},
  {id="larder",  tab="kit", name="Larder",    max=2, cost=25, desc="Begin with extra food and medicine"},
  {id="armory",  tab="kit", name="Armory",    max=2, cost=50, desc="Begin with a better blade"},
  {id="quiver",  tab="kit", name="Quiver",    max=2, cost=40, desc="Begin with more to throw: +3 arrows, +1 dagger, or a Bolas for the others"},
  {id="purse",   tab="kit", name="Purse",     max=3, cost=30, desc="Begin with 25 coins per rank"},
  {id="tinder",  tab="kit", name="Tinderbox", max=2, cost=50, desc="Begin with an Oil flask. Second rank: a Smoke Bomb too"},
  {id="locks",   tab="kit", name="Locksmith", max=1, cost=120, desc="Begin with a Key"},
  {id="heirloom",tab="kit", name="Heirloom",  max=1, cost=200, desc="Begin with one random charm"},
  {id="lucky",   tab="fortune", name="Lucky",       max=3, cost=60, desc="+1 Luck per rank"},
  {id="haggler", tab="fortune", name="Haggler",     max=3, cost=40, desc="The Pedlar's prices are 5% lower per rank"},
  {id="scholar", tab="fortune", name="Scholar",     max=3, cost=40, desc="+5% experience per rank"},
  {id="embers",  tab="fortune", name="Ember Sense", max=5, cost=50, desc="+10% embers from every run per rank"},
  {id="reroll",  tab="talents", name="Reroll",      max=3, cost=80, desc="Once a run per rank, deal a level up's cards again"},
  {id="banish",  tab="talents", name="Banish",      max=2, cost=100, desc="Once a run per rank, strike a card from the pool for the rest of the run"},
  {id="headstart",tab="talents", name="Head Start", max=1, cost=250, desc="Begin every run with a pick from three Common talents"},
  {id="sharpdeal",tab="talents", name="Sharp Deal", max=3, cost=90, desc="+3% Rare cards per rank"},
  {id="fourth",  tab="talents", name="Fourth Card", max=1, cost=400, desc="Every level up deals four cards"},
}
for _, t in ipairs(D.talents) do
  if t.tier == "epic" then
    D.legacy[#D.legacy + 1] = { id = "t_" .. t.id, tab = "talents", name = "Unlock: " .. t.name, max = 1, cost = 120, desc = "Adds an Epic card to the pool. " .. t.desc }
  end
end
D.MASTERY = {   -- rank 1 of each hero's Mastery
  warrior = "Begin with one more dagger", mage = "The wand is +1 better", amazon = "The bow lasts a quarter longer",
  hook = "The grapple reaches 1 tile further", monk = "+1 damage with your fists",
}
for _, h in ipairs(D.heroes) do
  local third
  for _, t in ipairs(D.talents) do if t.hero == h.id and t.mastery then third = t.name end end
  D.legacy[#D.legacy + 1] = { id = "m_" .. h.id, tab = "heroes", hero = h.id, name = h.name .. " Mastery", max = 3, cost = 60,
    desc = "1: " .. D.MASTERY[h.id] .. ". 2: " .. third .. " joins the cards. 3: the first hero card comes at level 3, not 5" }
end
D.legacyById = {}
for _, l in ipairs(D.legacy) do D.legacyById[l.id] = l end

-- FEATS: one-time bounties of embers (main.lua finishRun; game.lua Game.feats)
D.feats = {
  { id = "win_warrior", name = "Blade's End",   embers = 60,  desc = "Win a level as the Warrior" },
  { id = "win_mage",    name = "Last Charge",   embers = 60,  desc = "Win a level as the Mage" },
  { id = "win_amazon",  name = "True Flight",   embers = 60,  desc = "Win a level as the Amazon" },
  { id = "win_hook",    name = "Reeled In",     embers = 60,  desc = "Win a level as The Hook" },
  { id = "win_monk",    name = "Empty Hands",   embers = 60,  desc = "Win a level as the Monk" },
  { id = "clear_1",     name = "Thornwood Cleared", embers = 40, desc = "Take the prize of Level I" },
  { id = "clear_2",     name = "Sands Cleared",     embers = 50, desc = "Take the prize of Level II" },
  { id = "clear_3",     name = "Rimefrost Cleared", embers = 60, desc = "Take the prize of Level III" },
  { id = "clear_4",     name = "Warrens Cleared",   embers = 70, desc = "Take the prize of Level IV" },
  { id = "clear_5",     name = "Forge Cleared",     embers = 80, desc = "Take the prize of Level V" },
  { id = "journey",     name = "The Long Road", embers = 150, desc = "Clear all five levels in one run" },
  { id = "level10",     name = "Seasoned",      embers = 40,  desc = "Reach hero level 10" },
  { id = "kills100",    name = "Reaping",       embers = 40,  desc = "Fell 100 foes in one run" },
  { id = "rich",        name = "Hoard",         embers = 40,  desc = "End a run holding 1,000 coins" },
  { id = "bare",        name = "Skin and Bone", embers = 75,  desc = "Win a level wearing no armor" },
  { id = "bargains",    name = "Deal with It",  embers = 50,  desc = "Win a level holding two Bargain talents" },
  { id = "revenant",    name = "Laid to Rest",  embers = 30,  desc = "Fell a Revenant" },
  { id = "elements",    name = "Storm of Three", embers = 50, desc = "Hold all three enchantments at once" },
  { id = "vault",       name = "Vault Breaker", embers = 30,  desc = "Clear a Sealed Vault" },
  { id = "maxed",       name = "Specialist",    embers = 40,  desc = "Take one talent to its last rank (5 ranks)" },
}

return D
