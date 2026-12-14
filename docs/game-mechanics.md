# GLYPHDELVE: Game Mechanics — Heroes

How the five playable heroes differ: what they start with, what only they can do, and the power-ups (relics) that grow their signature ability. Everything not listed here (hunger, energy, sneaking, shrines, the dungeon itself) works the same for all five and is covered in [gameplay-systems.md](gameplay-systems.md).

Data lives in `D.heroes` and `D.items` ([`data.lua`](../data.lua)); the rules are in [`game.lua`](../game.lua). The self-test ([`selftest.lua`](../selftest.lua)) checks every number in the "signature" and "relic" rows below.

---

## 1. Choosing a hero

**Start** opens **Choose your hero**, then **Choose a level** (Back returns to the heroes). The last hero and level played are preselected (`save.hero`, `save.level`). The choice lasts the run: `Game.newRun(save, level, hero)` stores it as `G.hero` / `G.p.hero`.

When `SHOW_HERO_STATS = true` in [`main.lua`](../main.lua), the **Choose your hero** screen displays each hero's starting HP on their row and renders a live stat block below the hero list (**Health**, **Energy**, **Melee** damage range, **Ranged** damage/resource/recovery, and **Starting Kit**, including any active Legacy bonuses). Set `SHOW_HERO_STATS = false` in [`main.lua`](../main.lua) to disable the stat readout.

Legacy upgrades apply to every hero on top of their base stats (Vigor +4 max health per rank, Stamina +1 max energy per rank, Armory swaps the starting Dagger for a Sword, and so on). Each hero also has a **Mastery** track in Legacy and three **hero talents** dealt at milestone levels: see [gameplay-systems.md](gameplay-systems.md) sections 9 and 12.

## 2. At a glance

| | **Warrior** | **Mage** | **Amazon** | **The Hook** | **Monk** |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Max health | 20 | 12 | 24 | 16 | 18 |
| Max energy | 3 | 3 | 3 | 3 | 3 |
| Starting kit | Sword (main hand), Dagger (thrown) | Wand (off hand), Dagger (main hand) | Bow +1, 6 Arrows, Dagger | Sword (main hand), Silver Grapple (off hand, always) | Bare hands (no weapon) |
| Also starts with | 2 Food, 1 Medicine | 2 Food, 1 Medicine | 2 Food, 1 Medicine | 2 Food, 1 Medicine | 2 Food, 1 Medicine |
| Melee bonus | none | none | +1 damage on every melee hit | none (but a free critical after each pull) | Fists 3–5, 15% critical; every punch knocks back 1 tile (2 on a critical) |
| **F** does | Throws a dagger from the bag | Casts a magic bolt | Looses an arrow | Throws the grapple (so does **G**) | Nothing of his own (a found bow works) |
| Ranged damage (base) | 5–9 (`2.25x` dagger roll, always hits) | 3–6 (wand roll, always hits) | 4–7 (+1 bow roll, 85% hit chance) | none itself: stuns 2 turns, then a critical (2x) main-weapon hit on a foe it drags in | none |
| Ranged resource | Daggers in bag (or solo dagger in hand) | Mana charges (3, 1 every 7 turns) | Arrows (starts with 6) | 1 energy per throw; the grapple never wears out | none |
| Innate projectile recovery | **100%** of thrown daggers drop on kill | N/A (mana recharges over time) | **90%** chance per arrow shot to drop on kill | N/A (the grapple comes back on its line) | N/A |
| Signature relic(s) | **Bandolier**: thrown daggers build Fury, and pin while Berserk | **Focus Crystal**: 1 charge every 5 turns; **Mana Vessel**: +1 max charge | **Huntress Knife**: arrows never miss | **Barbed Line**: grapple range 8; **Reel Strike**: triple-damage critical | **Iron Palm**: slams hit for 6; **Crane Feather**: 30% critical |
| Main weapon upgrades (`main=`) | Sword +1 / +2 | **Wand +1 / +2** (adds to every bolt) | Bow +1 / +2 | Sword +1 / +2 | none (his fists; the Pedlar has no main weapon for him) |

Every hero's main weapon comes in **+1** and **+2** versions; the plus adds to every hit. Each Pedlar always stocks a **+1** of the hero's own main weapon (a **Wand +1** for the Mage), and one time in ten a **+2** instead, at a very high price. In the wild +2s are very rare (3%, 8% from gilded chests). Only the Mage ever finds a wand, and a found one is always at least +1. Details in [gameplay-systems.md](gameplay-systems.md).

## 3. The F key

`Game.fire()` decides what **F** (or the FIRE button) does, in this order:

1. A **wand** is readied: cast a bolt (`Game.cast`). Mage only, since only she can ready a wand.
1. The **Silver Grapple** is held (`p.grapple`, The Hook only): throw it (`Game.grapple`).
2. A **bow** is readied: loose an arrow. Any hero who finds a bow can use it.
3. The **Warrior** (`throws = true`): throws a dagger (`Game.throw`). Requires an equipped main weapon (such as a Sword, Axe, Spear, Mace, Bow, or a solo Dagger in hand). The Mage and Amazon get "Only the Warrior throws daggers".

All of them target the nearest visible monster within range, and a sleeping target takes double damage.

---

## 4. Warrior

Fights with a main weapon in close combat while hurling daggers from his bag as high-impact projectiles.

| Stat | Value |
| :--- | :--- |
| Max health / energy | 20 / 3 |
| Starting kit | Sword (readied, main hand), Dagger (in bag, projectile), 2 Food, 1 Medicine | Bare hands (no weapon) |
| `D.heroes` flags | `throws = true` |

### Signature: thrown daggers & main-weapon pairing
- **Main Weapon + Projectile Role**:
  - To throw a dagger, the Warrior must have a main weapon equipped (`p.weapon` or `p.bow`, e.g., his starting **Sword**).
  - The equipped main weapon is used for close-combat melee attacks, while daggers in the bag are ignored in melee and treated purely as projectiles (like arrows) when **F** or **T** is pressed.
  - **Solo Dagger Fallback**: If a Dagger is the *only* weapon in the Warrior's hand (`p.weapon.id == "dagger"` and no other daggers in the bag), it acts as **both** a close-combat weapon and a throwable projectile (throwing it leaves his hand empty until he picks it back up, or readies the next dagger in the bag).
- **Range, Cost & Damage**:
  - Targets the nearest visible monster within **7** tiles (`Game.THROW_RANGE`).
  - Costs **1 energy** and **always hits**.
  - Damage: a dagger roll (2–4) + the dagger's plus + half the hero's level, times **2.25** (`Game.THROW_MULT`, giving **5–9** base damage — stronger than an arrow's 3–6); doubled on a sleeping target.
- **Durability, Innate 100% Dagger Retrieval & Auto-Equip**:
  - The thrown dagger loses 1 durability and **sticks in the monster** (`m.stuck`), and the next dagger in the bag automatically equips into `p.dagger`.
  - When the monster dies, every dagger stuck in it **always** drops beside its body (`100%` recovery, without needing any relic).
- **Stacking**: the Warrior's daggers stack in one bag slot per plus (`x3` in the bag, `Dagger (3)` on the HUD). A throw takes one off the stack, which stays readied; picked-up daggers merge back into it. The stack shares one durability: when it wears out, one dagger breaks and the stack is one shorter.
  - **Auto-Equip on Pickup**: Whenever you pick up a dagger and do not currently have a dagger equipped (`not p.dagger`), it automatically equips (`p.dagger = it; it.eq = true`, and if you have no main close-combat weapon equipped either, it also equips as `p.weapon`).

### Signature: Fury
His own resource, on a par with mana and arrows: he gets stronger the longer he stays in the fight.
- **Fury pips** (max 5, `Game.FURY_MAX`), shown as red **fy** pips on the HUD under energy.
- **+1** for every melee attack he makes, every blow that lands on him (blocked or not; not traps, poison or fire) and every kill by blade or thrown dagger. With the **Bandolier**, every dagger throw too.
- **-1** for every 3 turns out of the fight (`Game.FURY_DECAY`).
- At 5 he goes **Berserk** for 4 turns (`Game.BERSERK_TURNS`): melee, thrown daggers and boulder shoves cost **no energy** and hit **+2** (`Game.BERSERK_DMG`), but waiting doesn't brace a shield. The bar empties, a red haze hangs round him, the screen edge glows red, and the HUD shows **BERSERK n**. No Fury is gained while Berserk.
- **Bandolier** (relic, from depth 2): throws build Fury, and a dagger thrown while Berserk **pins** the foe for 2 turns (`Game.PIN_TURNS`).
- **Enchanted rage**: Berserk with any enchantment (Flame, Storm, Venom), every blow sweeps all round him and lays the elements on every foe it touches. See *Enchantments* in [gameplay-systems.md](gameplay-systems.md).

---

## 5. Mage

Frail, with a ranged attack that costs nothing to carry but has to recharge.

| Stat | Value |
| :--- | :--- |
| Max health / energy | 12 / 3 |
| Mana charges | 3 (`mana = 3`) |
| Recharge | 1 charge every 7 turns (`Game.MANA_RECHARGE = 7`) |
| Starting kit | Wand (readied, off hand), Dagger (readied, main hand), 2 Food, 1 Medicine | Bare hands (no weapon) |

### Two hands
- The **Wand** is held in the off hand (slot `wand`), her melee weapon in the main hand (slot `weapon`). Any melee weapon works alongside it.
- The wand and a **shield share the off hand**: readying one puts the other away.
- Only the Mage can ready a wand (`hero = "mage"` on the item). The wand never wears out.

### Signature: magic bolts
- **F** with the wand readied casts a bolt at the nearest visible monster within **8** tiles (`Game.CAST_RANGE`).
- Costs **1 mana charge**. No charge: "No mana. It returns in a few turns", and no turn is spent.
- **Always hits.** Damage: a wand roll (3–6) + the wand's plus + half the hero's level; doubled on a sleeping target. It costs no energy, though like any attack it pauses energy recovery that turn.
- **Recharge:** while below maximum, a counter (`p.manaTick`) goes up by one at the end of every turn, whatever the Mage did, including casting. When it reaches 7 she regains one charge and it resets. At full charges the counter rests at 0.
- The HUD (bottom left, above energy) shows an **mp** row with one ampule per charge: blue when ready, greyed out when spent.

### Relics
| Relic | Effect | Limit |
| :--- | :--- | :--- |
| **Focus Crystal** | A charge every **5** turns instead of 7 (`Game.MANA_FOCUS`, `Game.manaRecharge()`). | One per run |
| **Mana Vessel** | **+1** maximum charge, and one charge filled at once. | Stacks: every one found adds another |

---

## 6. Amazon

The toughest hero, strongest in melee, and an archer from the first turn.

| Stat | Value |
| :--- | :--- |
| Max health / energy | 24 / 3 |
| Melee bonus | +1 damage on every melee hit (`melee = 1`) | Fists 3–5, 15% critical; every punch knocks back 1 tile (2 on a critical) |
| Starting kit | Bow +1 (readied), 6 Arrows, Dagger (readied), 2 Food, 1 Medicine | Bare hands (no weapon) |

The Dagger is there so she has a melee weapon; she cannot throw it.

### Signature: the bow & arrow recovery
- **F** looses an arrow at the nearest visible monster within **9** tiles. Uses 1 Arrow; **85%** to hit.
- Damage: a bow roll (3–6) + the bow's plus + half the hero's level; doubled on a sleeping target. The bow loses 1 durability per shot (45 when new).
- More Arrows are found as loot in bundles of 5–10.
- **Innate Arrow Retrieval**: The Amazon always retrieves arrows from fallen enemies as a drop without needing a relic — each arrow shot at an enemy (`m.arrows`) has a **90%** chance (`Game.AMAZON_ARROW_RECOVER = 0.90`) to be recovered when that enemy dies.

---

## 7. The Hook

A lean delver with forged silver arms, who fights by dragging foes onto his sword.

| Stat | Value |
| :--- | :--- |
| Max health / energy | 16 / 3 |
| Starting kit | Sword (readied, main hand), Silver Grapple (off hand, always), 2 Food, 1 Medicine | Bare hands (no weapon) |
| `D.heroes` flags | `grapple = true` |

### Signature: the Silver Grapple
- **Always equipped**, like the Mage's wand: it sits in its own `grapple` slot (`p.grapple`) and can't be put away, dropped or replaced. Nothing else goes in his off hand: shields, lanterns and bows are refused ("His off hand holds the grapple"). It never wears out.
- **F** or **G** (or using it from the bag) throws it at the nearest visible foe within **6** tiles (`Game.HOOK_RANGE`) for **1 energy**. It can't be thrown at a foe already within reach.
- **A hit stuns the foe for 2 turns** (`Game.GRAPPLE_STUN = 2`) and drags it to the free tile beside him.
- **On screen** every throw is a short animation (see [animation-system.md](animation-system.md) 5.2): the hook flies out and bites, the foe is hauled in as the ground heaves up along its path, slams down beside him, and then he strikes. The damage, CRITICAL and STUNNED appear on the blow.
- **The follow-through**: a foe dragged into reach is struck at once with his main weapon for a **critical**: double damage, no energy cost, "CRITICAL" over the foe. It counts as a critical for the kill cam (like a First Strike), so it can roll a slow-motion kill.
- **Heavy foes** (Ogres, Colossi) and **bosses** can't be moved: as with the plain hook, he is hauled to them instead. They are only staggered for **1 turn** (so a boss can't be stun-locked), but he still lands the free **critical** follow-through with his sword the moment he arrives beside them.
- He never finds the plain **Grappling Hook** in loot (`nothero = "hook"` on that item); his own is better.

---

## 7b. Monk

A shaven-headed fighter in a saffron robe who needs no weapon: his fists drive foes back into the walls.

| Stat | Value |
| :--- | :--- |
| Max health / energy | 18 / 3 |
| Starting kit | none: bare hands, 2 Food, 1 Medicine (Armory: Brass Knuckles +1, then +2) |
| `D.heroes` flags | `fists = true`, `main = "knuckles"` |

### Signature: bare-knuckle fighting (`Game.fists()`, FISTS in `game.lua`)
- **Fists: bare, or in Brass Knuckles.** With no weapon readied, or with **Brass Knuckles** (`knuckles`, a weapon flagged `fists`; `Game.fistWeapon`), a punch rolls **3–5** (`Game.FIST_DMG`) plus his Might, for 1 energy (any other hero's bare hands hit 1–2). He can still ready any other weapon he finds; then he fights like anyone else, with no knock-back. Picked-up daggers don't jump to his hand the way they do for the others.
- **Brass Knuckles** are the Monk's alone (`hero = "monk"`) and never plain: found at **+1** (sometimes **+2**), stocked by the Pedlar as his main weapon, and given at the start by Legacy's Armory (+1, then +2). The plus adds to every punch's damage and, at `Game.PLUS_CRIT` per plus, to the fists' critical chance. They never wear out. Brass bands show on both fists.
- **Criticals.** **15%** of punches on a foe that sees him coming (`Game.FIST_CRIT`) are **critical**: double damage, CRITICAL over the foe, and a critical for the kill cam. A First Strike on an unaware foe (already double) counts as a critical too.
- **Knock-back.** Every punch that doesn't kill drives the foe **1 tile** straight back along the blow (`Game.FIST_KNOCK`), **2 tiles** on a critical (`Game.FIST_KNOCK_CRIT`). It uses the Maul's knock-back, so landing on lava sears, a web tangles, and a trap or a set snare springs.
- **Slams.** If a wall, a pillar, a boulder, a shut door or another foe is in the way, the foe stops there and takes **3** extra damage (`Game.FIST_SLAM`) and is stunned 1 turn; a foe it is driven into takes the same 3. A cracked wall gives way.
- **Heavy foes** (Ogres, Colossi) and **bosses** don't budge ("UNMOVED"), but still take the punch.
- The HUD shows **Fists 3-5** in the equipment list while his hands are free.
- Knock-back also keeps a crowd off him: a foe driven back spends its next turn stepping back in rather than striking.

### Relics
| Relic | Effect | Limit |
| :--- | :--- | :--- |
| **Iron Palm** | Slams deal **6** instead of 3 (`Game.PALM_SLAM`). | One per run |
| **Crane Feather** | **30%** of bare-handed punches are critical instead of 15% (`Game.CRANE_CRIT`). | One per run |

---

## 8. Relics (hero power-ups)

Relics are items of `kind = "relic"`:

- **Taken on pickup**: they take effect at once, last the whole run, and **never use a bag slot** (`takeRelic` in `game.lua`; held in `p.relics`). They are listed in the HUD under the equipment.
- **Only for their hero**: each has `hero = "<id>"`, and `rollLoot` skips relics that belong to another hero, so a Warrior never finds a Mana Vessel.
- **Where they come from**: the normal loot table from **depth 2** on (monster drops, chests, the Pedlar), and they count as "good" loot for gilded chests and the Pedlar's best slot.
- The one-per-run relic (Focus Crystal) stops appearing once held; the Mana Vessel keeps appearing.
- Every relic but the Mana Vessel is one per run.

| Relic | Hero | Loot weight | From depth |
| :--- | :--- | :---: | :---: |
| Focus Crystal | Mage | 2 | 2 |
| Mana Vessel | Mage | 3 | 2 |
| Bandolier | Warrior | 3 | 2 |
| Huntress Knife | Amazon (arrows never miss) | 3 | 2 |
| Barbed Line | The Hook (grapple range 8) | 2 | 2 |
| Reel Strike | The Hook (the pull's critical is triple damage) | 2 | 2 |
| Iron Palm | Monk (slams deal 6) | 3 | 2 |
| Crane Feather | Monk (30% critical punches) | 2 | 2 |

(For comparison: Food has weight 10, a Sword 3, each charm 1.)

### Enchantments (every hero)
Not relics: any hero can find or buy them, they use no slot, and one of each element can be held. They ride on each hero's own attack: the Warrior's blade and thrown daggers (and his rage), the Mage's bolts, the Amazon's arrows, The Hook's sword and grapple, the Monk's fists. Full rules in *Enchantments* in [gameplay-systems.md](gameplay-systems.md).

## 9. Technical reference

| What | Where |
| :--- | :--- |
| Hero definitions (stats, kit, flags) | `D.heroes`, `D.heroById` in `data.lua` |
| Wand, grapple and relic items | `D.items.wand`, `.grapple`, `.focus`, `.vessel`, `.huntknife`, `.bandolier`; relic rows in `D.loot` |
| Run setup from a hero | `Game.newRun(save, level, hero)`; `Game.hero()` returns the current definition |
| F key dispatch, bolts, arrows, throwing, the grapple | `Game.fire`, `Game.cast`, `Game.throw`, `Game.grapple` |
| Mana recharge | `endTurn` (`p.mana`, `p.maxMana`, `p.manaTick`), `Game.manaRecharge()` |
| Monk's fists, knock-back and slams | `attack` (`fists`, `fistCrit`), `knockBack(m, dx, dy, dist, slam)`, `Game.fists()`, `Game.fistCrit()`, `Game.fistSlam()` |
| Recovery on death | `killMon` (`m.stuck` daggers, `m.arrows` count) |
| Equipment slots | `Game.slotOf(item)`: `weapon`, `bow`, `shield`, `armor`, `wand`, `lantern`, `grapple` |
| Hero art | `PLAYER_BODY`, `HERO_BODIES`, `HERO_SPLIT`, `GEAR` in `tools/glyph_designs.py`; `playerStack` in `render.lua` |
| Hero select & stats toggle | `openHeroes(level)`, `heroStatLines(h)`, `SHOW_HERO_STATS` in `main.lua` |
| Test hooks | `GD_HERO=warrior\|mage\|amazon\|hook\|monk` (with `GD_TEST`), `GD_TITLE=heroes` |

### Adding a hero
1. Add a row to `D.heroes` (id, name, hp, en, kit, any flags, a one-line `desc`).
2. Draw the body in `HERO_BODIES` with a `HERO_SPLIT` (the number of body layers below the hands), run `tools/export_glyphs.py` (and `tools/subset_fonts.py` if it uses new glyphs).
3. Add the starting kit string to `KIT` in `portrait.lua` so the hero select card shows it.
4. Put the signature mechanic behind a flag or slot check in `Game.fire`, add its relics to `D.items` and `D.loot` with `hero = "<id>"`, and cover it in `selftest.lua`.
