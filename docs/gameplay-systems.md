# Gameplay Systems

This document details every gameplay system currently implemented in **GLYPHDELVE** (primarily across [`data.lua`](../data.lua), [`gen.lua`](../gen.lua), [`game.lua`](../game.lua), and [`main.lua`](../main.lua)).

---

## 1. Core Run Structure & Victory Condition

- **Heroes** (`D.heroes`): after choosing Start or a level you pick the **Warrior**, **Mage**, **Amazon** or **The Hook**. Their stats, signature abilities and power-up relics are documented in [game-mechanics.md](game-mechanics.md).
- **Levels** (`D.levels` in [`data.lua`](../data.lua)): **Start** on the title screen opens the hero select, then the level select; each level starts its own run. Each level is a separate eight-depth run with its own monsters, boss and prize (see [section 10](#10-level-ii-the-isle-of-sands)).
- **Goal (Level I)**: Descend through **8 depths** (`D.MAXDEPTH = 8`), defeat the **Vault Warden** in **The Ember Vault** (Depth 8), and walk over the dropped **Sunstone** (`sunstone`) to carry stolen daylight back to the surface.
- **Going on (progression)**: picking up a level's prize before Level V asks **Onward** or **End the run here**. Onward carries the same hero into the next level's depth 1 with everything kept (experience level, health, gear, bag, coins, relics), healed to full and cleared of poison, burning and slow. Ending there counts as a win and plays the ending. Closing the menu unanswered asks again. So a run can start at Level I and go all the way through Level V.
- **Level tiers** (`Game.tier()` = level - 1, in [`game.lua`](../game.lua)): every level is a step harder than the last, whether you start there or arrive from the one before. Foes get **+12% health** and give **+12% experience** per tier, and their melee and ranged hits deal **+1 damage every two tiers** (`Game.tierDmg()`: Level I +0, II and III +1, IV and V +2).
- **The ending**: picking up the prize on the last level (or choosing to end the run at an earlier prize) plays the ending (the three heroes round a campfire on a hilltop at sunset, about 36 s; any key or a tap skips it), then the victory screen shows over its last shot. See [animation-system.md](animation-system.md#the-ending-aendingsetcampfire).
- **Permadeath & Meta-Progression**: Death ends the current run (`G.dead = true`). Both victories and deaths award **Embers**, which are spent on permanent **Legacy** upgrades from the Title screen.
- **Scoring & Ember Formulas** (`finishRun` in [`main.lua`](../main.lua)):
  - **Embers Earned**: `floor(gold / 10) + (depth - 1 + 8 * through) * 4 + (won and 60 or 0) + 60 * through`
  - **Run Score**: `gold + (depth - 1 + 8 * through) * 100 + kills * 5 + (won and 1000 or 0) + 1000 * through`
  - `through` is the number of levels already won and gone on from in this run (`G.levelsCleared`), so every level crossed counts like a win.
  - Top 5 high scores are persisted in `save.scores`.

---

## 2. Player Stats & Progression

At the start of a run (`Game.newRun` in [`game.lua`](../game.lua)):

| Stat | Base Value | Legacy / Level Modifier | Notes |
| :--- | :--- | :--- | :--- |
| **Health (`hp` / `maxhp`)** | `20` (Warrior), `12` (Mage), `24` (Amazon), `16` (The Hook) | `+4` per rank of **Vigor**; `+3` per character level (`Game.LEVEL_HP`); talents | Reaching `0` ends the run. |
| **Energy (`en` / `maxen`)** | `3` | `+1` per rank of **Stamina**; `+1` from Shrine *Breath* | Spent on melee attacks and thrown daggers; recovers when not attacking or when waiting. |
| **Mana Charges (`mana` / `maxMana`)** | `3` (Mage only) | `+1` per **Mana Vessel** relic found; recharges 1 charge every `7` turns (`5` with **Focus Crystal**) | Consumed by casting magic bolts with the Mage's Wand (`F`). |
| **Level (`lv`) & XP (`xp`)** | Level `1`, `0` XP | Threshold: `40 * lv` XP to level up (`Game.xpNeed`, `Game.XP_PER_LEVEL = 40`) | Leveling up grants `+3 maxhp`, a **talent pick** (section 12), heals `floor(maxhp / 2)`, knocks every foe in sight one square back from the hero (`levelBlast`, at the end of that turn, before foes move; a foe with no free square behind it stays put), and increases weapon/bow/wand/thrown damage by `+floor((lv - 1) / 2)` (the level's part of **Might** and **Aim**). |
| **Armor (`Game.armor()`)** | `0` | Equipped armor (`+1` Cloak, `+2` Mail) + `Scale` charm (`+1`) | Subtracted from incoming physical attacks (minimum 1 damage taken unless blocked). |
| **Bag Capacity (`Game.bagCap()`)** | `10` slots | `+2` slots per rank of **Packrat**; `+4` with the **Delver's Pack** (`Game.PACK_SLOTS`), up to 20 | Stackable items (`stack = true`) share a single slot per item ID; coins (`gold`), relics (`kind = "relic"`) and the Delver's Pack (`kind = "pack"`) do not use a slot. |
| **Light Radius (`Game.lightRadius()`)** | `6` tiles | `+1` per rank of **Lantern**; `+2` if carrying **Cinder** charm | Controls personal illumination falloff inside the 11-tile FOV radius. |
| **Starting Gear** | Hero kit (`Sword + Dagger` for Warrior; `Wand + Dagger` for Mage; `Bow + 2 Arrows + Dagger` for Amazon; `Sword + Silver Grapple` for The Hook) + 2 Food, 1 Medicine | **Armory** upgrades starting main weapon (+1/+2 Sword for Warrior; Sword / Sword +1 for Mage/Amazon); **Larder** adds `+1` Food & `+1` Medicine per rank | Starting main weapon/off-hand is automatically equipped. |

---

## 3. Turn Loop, Energy, Hunger & Status Effects

Every player action that consumes time calls `endTurn()` in [`game.lua`](../game.lua):

1. **Turn Counter**: Increments `G.turn` by 1.
2. **Hunger Accumulation**:
   - Increases by `+1.0` per turn (`+0.6` if carrying the **Leaf** charm).
   - Threshold states:
     - `<= 600`: Normal (no HUD label)
     - `> 600`: **Peckish** (white)
     - `> 900`: **Hungry** (gold) — natural passive health regeneration stops above 900.
     - `> 1150`: **Starving** (red) — deals `1` piercing damage every 3 turns (`G.turn % 3 == 0`).
3. **Status Effects & Regeneration**:
   - **Poison (`p.poison > 0`)**: Decrements by 1 each turn; deals `1` piercing damage on even turns (`G.turn % 2 == 0`).
   - **Regen (`p.regen > 0`, from Dew)**: Decrements by 1 each turn; heals `+1 HP` every turn.
   - **Moss Charm**: If carried, heals `+1 HP` every 6 turns (`G.turn % 6 == 0`).
   - **Natural Regeneration**: If `hunger <= 900`, heals `+1 HP` every 14 turns (`G.turn % 14 == 0`).
   - **Lava Tile Hazard**: Standing on `lava` deals `4` piercing damage per turn.
4. **Energy Recovery**:
   - If the player did **not** attack this turn (`not p.attacked`), `p.enTick` increments; every 2 non-attack turns, `+1` Energy is restored.
   - Explicitly **Waiting** (`Game.wait()`) immediately restores `+1` Energy *before* `endTurn()`, meaning waiting recovers energy rapidly.
5. **Monster Phase**:
   - Runs `monstersTurn()`.
   - **Slowed (`p.slow > 0`)**: Decrements by 1 each turn; on even turns (`G.turn % 2 == 0`), `monstersTurn()` runs a **second** time, effectively giving monsters double turns while the player is slowed by Myconid spores.
6. **Shield Brace Reset & FOV**:
   - Clears `p.brace` (unless `Game.wait()` re-applies it for the upcoming monster phase) and recomputes Field of View (`Game.computeFOV()`).

### Screen-edge status tint (`edge.lua`)

A faint glow around the window edges reports the hero's condition without reading the HUD. It is presentation only (it reads `G`, never writes it) and fades in and out smoothly.

| State | Colour | Behaviour |
| :--- | :--- | :--- |
| Poisoned (`p.poison > 0`) | Green | Slow breathe, wide soft band. |
| Low health (HP at 30% or less) | Red | Soft heartbeat; grows a little stronger as HP falls. |
| Both | Red edge, green ring | The green steps inward so the two never mix. |
| Level up | Gold | Lit for the two seconds of the level-up cinematic (`Edge.pulse(hold)`), then fades in about 1.4 s. The Ankh's rescue is a single pulse. |

**Idle animations.** After 5 s in play without input the hero plays one of their three idle animations, then another after every 3.5 s of rest; any input ends it at once (see `docs/animation-system.md` 5.4).

Peak opacities are kept low (about 0.13 to 0.24) so the tint is felt more than seen. During a cinematic it drops to 35%, since the cinematic carries its own grade. Preview with `GD_TEST=5 GD_EDGE=poison|hurt|both|gold` (writes `edge-<state>.png` to the save folder).

---

## 4. Combat System

### Critical Hits (`Game.critChance` in [`game.lua`](../game.lua))
Every weapon has its own chance in a hundred (`crit` on its `D.items` row) that a blow or shot against an awake foe lands as a **critical**: double damage, `CRITICAL` over the foe, and it counts as a critical for the kill cam. Each **+1** on the weapon adds **5** (`Game.PLUS_CRIT`); on the beat (rhythm mode) adds **10** more (`Game.BEAT_CRIT`).

| Weapon | Dagger (also thrown) | Rapier | Sword | Bow | Spear | Scythe | Whip | Wand | Axe | Mace | Flail | Warpick | Maul | No weapon |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Critical % | 18 | 16 | 12 | 12 | 10 | 10 | 10 | 10 | 8 | 8 | 8 | 8 | 6 | 4 |

The Monk's fists keep their own roll (`FIST_CRIT` 15%, Crane Feather 30%, +10 on the beat), and The Hook's follow-through after a pull is always a critical. Sneak hits on unaware foes have their own bonus and don't roll.

### Melee Combat (`attack` in [`game.lua`](../game.lua))
- Triggered by moving into a tile occupied by a monster (or 2 tiles away in a cardinal/diagonal line when wielding a **Spear** against an awake monster across a walkable non-door tile).
- **Energy Cost**: Each weapon requires `en` energy (`1` for Dagger/Sword/Spear/Scythe/Rapier/Whip, `2` for Axe/Mace/Maul/Flail/Warpick).
  - If `p.en >= cost`, energy is deducted.
  - If `p.en < cost` (**Tired**): the attack still executes, but total damage is halved (`max(1, floor(dmg / 2))`) and a warning message is shown.
- **Damage Calculation**:
  $$\text{Base} = \text{random}(\text{dmg}_{\min}, \text{dmg}_{\max}) + \text{weapon.plus} + \lfloor (\text{lv} - 1) / 2 \rfloor$$
  - Unarmed (if weapon broke): `random(1, 2) + floor((lv - 1) / 2)`.
  - Tired penalty: `max(1, floor(dmg / 2))`.
  - **Dagger Sneak Attack**: If wielding a **Dagger** and the target monster is asleep (`not target.awake`), damage is multiplied by **3x** and displays a yellow `SNEAK` popup.
- **Weapon attacks**: every melee weapon strikes its own shape. On the beat (rhythm mode) each one's trick grows, on top of the usual on-beat damage. The numbers are `Game.*` constants at the top of the melee section in `game.lua`.

  | Weapon | Flag | Attack | On the beat |
  | :--- | :--- | :--- | :--- |
  | Sword | — | One foe, 1 energy | — |
  | Dagger | `flurry` | An aware foe: **2 stabs at half damage** (`Game.FLURRY`), each rolling its own critical. An unaware foe: one Sneak stab at 3x | 3 stabs |
  | Scythe | `arc` | The square pressed **and the two beside it** round the ring (`Game.arcDirs`); cuts webs and bushes in the arc | 5-square arc |
  | Axe | `cleave` | Every foe in the 8 squares around you, 2 energy | — |
  | Spear | `reach` | Starts a fight 2 squares off; pierces down the line. **Set**: waiting with it (`Game.wait`) makes the first foe that steps up beside you that turn take a free thrust (`Game.spearSet`; no crit, no beat) | Pierces 3 squares |
  | Mace | `stun` | **Every hit stuns 1 turn** (`Game.stunMon`). Heavy foes and bosses can't be stunned two turns running | Stuns 2 turns |
  | Maul | `knock` | Knock-back 2 squares, slamming into whatever stops it | Knocks back 3 |
  | Rapier | `lunge` | **Lunge**: press toward an awake foe 2 squares off along open, safe ground (no door, web, trap, lava, mire or vent) and you step in and strike in one action (`Game.lungePath`) | Reaches 3 squares |
  | Whip | `lash` | Hits an awake foe **2 squares off in any direction**, over anything that doesn't block sight (lava, water, a pit), and **slows** it (`m.slowed`: it acts every other turn) for 2 turns | Slows 4 turns |
  | Flail | `momentum` | Each hit in a row on the **same foe** adds +2 damage, up to +6 (`p.flailRun`); a new foe starts over. Goes through **Ironhide** (no shrug, no -1) | +3 a hit |
  | Warpick | `breaker` | **2x damage** to heavy foes, bosses and Ironhide elites (`Game.armoured`); goes through Ironhide; breaks a **cracked wall** in one blow | — |
- **Durability**:
  - Every melee swing (or bow shot, or shield block) reduces the item's `dur` by `1`.
  - At `dur == 8`, a warning (`"<Item> is about to break"`) is logged.
  - At `dur <= 0`, the item breaks and is removed from the bag/equipment slot.

### Ranged & Magic Combat (`Game.fire`, `Game.cast`, `Game.throw` in [`game.lua`](../game.lua))
Pressing **F** (or the `FIRE` button) dispatches based on the hero's readied equipment:
1. **Magic Bolts (`Game.cast`, Mage with Wand)**:
   - Targets the nearest visible monster within **8 tiles** (`Game.CAST_RANGE`).
   - The bolt is a glowing blue orb that lights the walls and floor around it as it flies, like a carried lamp, and bursts in blue light where it lands. The oil flask's wick, its fire and the Cinder Imp's spat fire light their surroundings warm (technical guide, section 2.5b).
   - Costs **1 mana charge** (`p.mana`), **always hits**, deals `random(3, 6) + wand.plus + floor((lv - 1) / 2)` (doubled on a sleeping target), and never wears out.
   - Mana recharges at `+1` charge every **7 turns** (`Game.MANA_RECHARGE = 7`), or every **5 turns** (`Game.MANA_FOCUS = 5`) with the **Focus Crystal** relic.
2. **Bow & Arrows (`Game.fire`, Amazon or any hero with an equipped Bow)**:
   - Requires an equipped **Bow** and at least 1 **Arrow** in the bag.
   - Automatically targets the nearest visible monster within **9 tiles**.
   - Consumes `1` arrow and `1` bow durability, marks `p.attacked = true`, and has an **85% hit chance**:
     - Damage: `random(3, 6) + bow.plus + floor((lv - 1) / 2)` (doubled on a sleeping target).
     - **Arrow Recovery**: The Amazon starts with a **+1 bow** and **6 arrows** and innately recovers **90% of arrows** (`Game.AMAZON_ARROW_RECOVER = 0.90`) shot at an enemy when that enemy dies (other heroes recover 75% per hit arrow if holding the **Huntress Knife** relic).
3. **Thrown Daggers (`Game.throw`, Warrior)**:
   - Requires the **Warrior** (`throws = true`), an equipped main weapon (`p.weapon` or `p.bow`, such as a Sword or Bow), and a **Dagger** in the bag (or a Dagger as the sole weapon in hand). Triggered by **F** (when no bow is readied) or **T** (even if a bow is readied).
   - When another main weapon is equipped (e.g., a Sword), that weapon is used for close-combat melee attacks and daggers in the bag act purely as projectiles. If a Dagger is the *only* weapon in hand, it acts as both a close-combat weapon and a throwable projectile.
   - Targets the nearest visible monster within **7 tiles** (`Game.THROW_RANGE`), costs **1 Energy**, and **always hits**.
   - Deals **`2.25x`** a dagger roll (`Game.THROW_MULT = 2.25`, giving **5–9 base damage** — stronger than an arrow's 3–6), doubled again (`2x`) on a sleeping target.
   - Consumes `1` dagger durability and sticks the thrown dagger into the enemy (`m.stuck`).
   - **The Warrior's daggers stack**: all his daggers of the same plus share one bag slot (`n`), so a `+1` stack sits apart from a plain one. A throw takes one off the top of the stack and the stack stays readied. The stack shares one durability: when it runs out, one dagger breaks and the rest carry on with fresh edges. Other heroes' daggers don't stack.
   - **100% Dagger Recovery & Auto-Equip on Pickup**: When the enemy dies, every thrown dagger stuck in it **always drops** (`100%` chance) beside its body. Whenever you pick up a dagger and do not have a dagger equipped (`not p.dagger`), it automatically equips (`it.eq = true`) into your projectile dagger slot (`p.dagger`, and also as `p.weapon` if your main hand is empty).

### Defense, Blocking & Damage Reduction (`hurtPlayer` in [`game.lua`](../game.lua))
- **Piercing Damage** (`pierce = true`, used by starvation, poison, lava, and traps): Bypasses shield blocking and armor completely.
- **Shield Block**:
  - If a **Shield** is equipped, incoming non-piercing hits have a **25% chance** to be completely blocked.
  - **Bracing**: Using the **Wait** action (`Space` / `E` / `ACT` / D-pad center) while a shield is equipped braces the shield (`p.brace = true`), raising block chance to **80%** until the next turn and displaying a `]` glyph beside the player.
  - Blocking consumes `1` shield durability.
- **Armor**: Reduces unblocked physical damage by `Game.armor()`, to a minimum of `1`.
- **Crowding** (`Game.crowdMul`, `monAttack`): foes get in each other's way. In one turn, the first blow that comes at the hero up close lands in full, the second at **50%** and every one after at **25%** (`Game.CROWD = { 1, 0.5, 0.25 }`), rounded up and never under 1, before dodge, block and armor. A CROWDED float marks a weakened blow. Shots from range are not crowded. Three foes at once now hit for 1.75x one foe, not 3x.

---

### Kill Cam

A critical kill (a First Strike or Sneak hit on an unaware foe with melee, bow, wand or a thrown dagger) or a boss kill has a 1-in-10 chance, and any kill by the oil flask a 1-in-2 chance, to replay as a slow-motion close-up before play continues; other kills never do. It is purely visual and never changes the outcome. Each weapon type has three versions (Executioner, Crimson Vertigo, Impact Frame), picked at random, never the same twice in a row. Any key, tap or button skips it. Settings > Kill cam turns it off. See the technical guide, section 2.7.

### Death Cam

Every death is filmed, 100% of the time, whatever the Kill cam setting. One of three variations plays, at random and never the same twice in a row: **Fallen** (rocked back by the blow, the hero sways and topples backward while the camera rises overhead), **Last Kneel** (drops to the knees facing the killer, bows, slumps face down, drained to grey and red) and **Spin Out** (an inked impact frame from overhead, the blow spins the hero round and down, the camera drifts up and away). It is bloody but never gory: the hero stays whole; blood sprays along the blow, splashes the floor and pools under the body. The end screen fades in over the end of the shot, with the fallen hero still lying where they fell. Input is held while it plays. See [animation-system.md](animation-system.md), section 5.1.

## 5. Items, Equipment, Charms & Consumables

Defined in [`data.lua`](../data.lua) (`D.items` and `D.loot`):

### Weapons, Bow, Shield & Armor
Equipping or unequipping gear from the Bag takes **1 turn**.

**+1 and +2 weapons** (`Game.rollPlus`): melee weapons, bows and wands come plain, `+1` or `+2`; the plus is added to every hit's damage (melee, arrows, thrown daggers, wand bolts). Found as loot, `+2` is very rare: `3%` (`Game.PLUS2_WILD`), `8%` from gilded chests / the Pedlar's best slot (`Game.PLUS2_GOOD`), at any depth. Otherwise `+1` has a `20%` chance (`50%` good). A **Wand** is only ever found by the Mage, and a found wand is always at least `+1` (she starts with a plain one). Every Pedlar also stocks the hero's own main weapon (`main=` on the `D.heroes` row: Sword for the Warrior and The Hook, **Wand** for the Mage, Bow for the Amazon) at `+1`, or `+2` one time in ten (`Game.SHOP_PLUS2`). See the Pedlar's prices below.

| ID | Name | Glyph | Slot / Kind | Damage | Energy | Durability | Special / Notes |
| :--- | :--- | :---: | :--- | :---: | :---: | :---: | :--- |
| `dagger` | Dagger | `!` | `weapon` | 2–4 | 1 | 70 | **Flurry** of 2 half-damage stabs on an aware foe; **3x damage** against sleeping/unaware foes; halves monster wake-up chance while held. |
| `sword` | Sword | `/` | `weapon` | 3–6 | 1 | 60 | Balanced blade. |
| `axe` | Axe | `P` | `weapon` | 4–8 | 2 | 50 | **Cleave**: hits all adjacent foes around the player. |
| `scythe` | Scythe | `}` | `weapon` | 2–5 | 1 | 55 | **Arc**: the square struck and the two beside it; cuts webs and brush. Loot weight 3, depth 1+. |
| `rapier` | Rapier | `>` | `weapon` | 3–5 | 1 | 50 | **Lunge** 2 squares in a line. Loot weight 2, depth 2+. |
| `whip` | Whip | `<` | `weapon` | 2–4 | 1 | 50 | **Lash**: 2 squares any direction, over gaps; slows. Loot weight 2, depth 2+. |
| `flail` | Flail | `{` | `weapon` | 3–6 | 2 | 60 | **Momentum** on the same foe; through Ironhide. Loot weight 2, depth 3+. |
| `warpick` | Warpick | `7` | `weapon` | 3–6 | 2 | 65 | **2x vs armoured** foes; one-blow cracked walls. Loot weight 2, depth 3+. |
| `spear` | Spear | `\|` | `weapon` | 3–5 | 1 | 55 | **Reach**: attacks 2 tiles in a line and pierces through to the tile behind an adjacent target. **Set** when you wait. |
| `mace` | Mace | `T` | `weapon` | 5–9 | 2 | 65 | **Stun**: every hit stuns 1 turn (heavy foes and bosses not two turns running). |
| `maul` | Maul | `Y` | `weapon` | 4–8 | 2 | 55 | **Knockback** (`knock`): the struck foe flies **2 tiles** (`Game.KNOCK`) along the blow. A wall, door, pillar, another monster or the hero in the way stops it: **+3 damage** (`Game.KNOCK_SLAM`, to both monsters) and a 1-turn stun. Landing on **lava** sears it (`6 + depth`, not Cinder Imps), a **web** tangles it (2-turn stun), a **trap** or a set **snare** springs on it. Ogres, Colossi and bosses don't budge. Loot weight 2, depth 3+. |
| `bow` | Bow | `)` | `bow` | 3–6 | 0 | 45 | Fires arrows at nearest visible foe within 9 tiles (85% accuracy, 2x on unaware). |
| `arrows` | Arrows | `-` | `ammo` | — | — | Stack (5–10) | Ammunition consumed by Bow. |
| `shield` | Shield | `]` | `shield` | — | — | 40 | 25% block chance (80% when braced by waiting). Block chances come from the item (`block`, `brace`). |
| `mirror` | Bronze Mirror | `[` | `shield` (Level II only, `lv = 2`) | — | — | 35 | 15% block (50% braced). **Braced, it reflects** any shot from a foe more than a tile away (archer arrows, cobra spit, imp and boss bolts): the full damage hits the shooter instead, 1 wear. Loot weight 2, depth 2+. |
| `lantern` | Hooded Lantern | `q` | off hand (`kind = "lantern"`) | — | — | Permanent | Shares the off hand with the Shield, Mirror and Wand. **Use it again to open or shut the hood** (1 turn). Open: light radius **+4** (`Game.LANTERN_OPEN`) and sleeping foes within your light are 1.5x as likely to wake. Shut: light **-1**, wake chance halved (stacks with the Dagger). **Drop it** to set it down lit: a fixed light (radius 6, `Game.LANTERN_FLOOR_R`) until you pick it up. Loot weight 2, depth 1+. |
| `cloak` | Cloak | `n` | `armor` | — | — | Permanent | Armor +1. |
| `mail` | Mail | `H` | `armor` | — | — | Permanent | Armor +2. |

### Charms (Passive While Carried in Bag)
Charms do not need to be equipped; carrying them in the bag grants their effect automatically.

| ID | Name | Glyph | Effect |
| :--- | :--- | :---: | :--- |
| `feather` | Feather | `~` | Floor traps do not trigger when stepped on (`"You drift over a trap"`). |
| `scale` | Scale | `^` | Grants `+1` Armor passively. |
| `moss` | Moss | `*` | Restores `+1` HP every 6 turns. |
| `leaf` | Leaf | `*` | Slows hunger growth from `1.0`/turn to `0.6`/turn. |
| `cinder` | Cinder | `*` | Increases personal light radius by `+2` tiles. |
| `fang` | Fang | `v` | Every monster kill restores `+1` HP. |
| `ankh` | Ankh | `t` | **Level II only.** The first blow that would kill you leaves you at **1 HP**; the Ankh then crumbles (removed from the bag). Plays the **Not Yet** cinematic and pulses the screen edges gold. Loot weight 1, depth 3+. |

### Enchantments (`kind = "enchant"`; `ENCHANTMENTS` in [`game.lua`](../game.lua))
Rare elemental runes that imbue **whatever the hero strikes with**: the blade in hand (cleave and Spear reach included), arrows, wand bolts, thrown daggers, The Hook's Silver Grapple and the plain Grappling Hook. A foe that survives the strike takes the element's damage **every turn after** (damage over time).

- **No bag slot.** Taken on pickup like a relic (`Game.takeEnchant`, held in `p.ench`), kept for the run, for every hero.
- **Any number, one of each.** All the elements held land together on every strike. A second of an element you hold adds nothing: one picked up melts into coins (`30 + 5 x depth`, `Game.ENCH_MELT`), and the Pedlar shows one you already hold as **held** and won't sell it. Loot rolls, gilded chests and the Pedlar's extra slot never offer one you hold.
- **Refresh, never stack.** A new strike resets the timer to full; it never adds a second dose.
- Every DoT is **+1 a turn from depth 5**. DoT damage never rolls a kill cam (like fire and poison).

| ID | Name | Damage | Turns | Its own trait |
| :--- | :--- | :---: | :---: | :--- |
| `ench_fire` | Flame Enchantment | 2 (`Game.BURN_DMG`) | 3 | Sets the foe **ablaze** (`m.burn`, the same burn an oil fire leaves): a burning foe **thrashes about** half its turns. Water or surf puts it out. Fire-born foes (`Game.fireproof`: Cinder Imp, the Warden, Burning elites) are **unburnt**. |
| `ench_shock` | Storm Enchantment | 3 (`Game.ENCH_SHOCK_DMG`) | 2 | Harshest per turn, shortest. **Doubled** while the foe stands in water or surf. On the strike a **spark** leaps to one other foe beside the target and shocks it too (`m.shock`, `Game.shockTick`). |
| `ench_poison` | Venom Enchantment | 1 (`Game.ENCH_POISON_DMG`) | 6 | Slowest, longest. Shares the foe's poison with the Poison Bomb (`Game.poisonMon(m, turns, dmg)`; the stronger dose holds while it lasts). Doesn't wake a foe that lost you. |

**The Warrior's rage.** While he is **Berserk** and holds any enchantment, every blow **sweeps the whole ring round him**: the foe he struck takes the full blow (stun, knock-back and reach as usual), then every other foe beside him takes a blow too, and the elements land on all of them (`Game.rageBurst`). Outside the rage, or with no enchantment, his blows are as before.

**Where they come from.** Loot weight **1** each (Flame and Venom from depth 2, Storm from depth 3), so rare in the wild. A **gilded (locked) chest** gives one you lack in place of its second roll **35%** of the time (`Game.ENCH_GILDED`), on top of the small chance in its good rolls. A Pedlar has one in a **seventh slot** a quarter of the time (`Game.SHOP_ENCH`), priced `120 + 12 x depth` (`Game.ENCH_PRICE`), less with the Quiet Pedlar omen or the Gilded Tongue.

**Shown as:** a rune stone with the element inside (`ITEMS` in `tools/glyph_designs.py`); one HUD row of held elements (icon and name: Flame, Storm, Venom); rows marked **imbued** at the foot of the bag; shots fly in the newest element's colour; and over a foe a flame (burning), a crackling spark (shocked) or a rising green drip (poisoned).

### Level-locked items
Items with `lv = 2` (Bronze Mirror, Ankh) only roll on the Isle of Sands; `rollLoot` skips them on Level I, the same way monsters use `lv`.

### Tools (`kind = "tool"`, used from the bag; they wear with use)

| ID | Name | Glyph | Uses | Effect |
| :--- | :--- | :---: | :---: | :--- |
| `pick` | Pickaxe | `(` | 5 | Use it, then **move into a wall** to dig it to rubble (2 Energy, `Game.DIG_EN`; 1 wear). Digs walls, rock, trees and pillars, and on the island dunes and palms (`Game.DIG`). Never the map's edge, and nothing on a boss floor. Any other action puts it away. Loot weight 2, depth 2+. |
| `snarekit` | Snare Kit | `+` | 10 | While carried, **stepping into a trap you've spotted disarms it** instead (80%, `Game.SNARE_DISARM`; 1 wear either way): you stay put and pocket it as a Spike, Dart or Alarm Snare. A slip and you step on it. (The Feather takes precedence: you drift over.) Loot weight 2, depth 2+. |
| `hook` | Grappling Hook | `J` | 20 | See below. |

### Consumables & Special Items (`kind = "use"` / `"key"` / `"quest"`)
All consumables stack in the bag and consume 1 turn when used.

| ID | Name | Glyph | Effect |
| :--- | :--- | :---: | :--- |
| `food` | Food | `%` | Reduces `hunger` by `750` (down to 0). |
| `medicine` | Medicine | `&` | Restores `+14` HP (up to `maxhp`). |
| `dew` | Dew | `u` | Grants `+20` turns of `regen` (`+1` HP per turn). |
| `serum` | Serum | `j` | Clears `poison` and `slow` to 0 and restores Energy (`en`) to `maxen`. |
| `bolas` | Bolas | `:` | Hurled at the nearest visible foe within 7 tiles (`Game.BOLAS_RANGE`): **roots** it for 3 turns (`m.root`): it can still attack whatever is next to it, but can't move. No damage. Bosses snap the cords. Loot weight 4, depth 1+. |
| `poison` | Poison Bomb | `"` | A **Smoke Bomb** in every way (the same 5×5 cloud for 6 turns, sight blocked, every chase ended), but the cloud is venomous (`G.toxic`): every foe in it when it bursts, and any that wanders in while it hangs, is **poisoned** for 5 turns after it last breathed it (`Game.POISON_TURNS`), taking `2` damage a turn (`Game.POISON_DMG`, `3` from depth 5). The sting doesn't tell a foe where you are: one that lost you in the cloud stays lost. You breathe it unharmed. The cloud is drawn green. Loot weight 2, depth 3+. |
| `thunder` | Thunder Stone | `%` | Smash it (bag or quick bar): every foe within **2 squares** (`Game.THUNDER_R`) is thrown **1 square** straight back from you, the furthest first so the near ones have room, and **stunned 1 turn** (`Game.THUNDER_STUN`). A foe thrown into a wall, a shut door or another foe stops and takes **3** (`Game.KNOCK_SLAM`), as does the foe it hits; it lands on lava, webs and snares like a Maul's knock-back. Heavy foes and bosses don't move but are stunned (a boss not twice in a row). A gold shock ring plays (`Cine.onThunder`). Stackable; loot weight 4, depth 1+. |
| `smoke` | Smoke Bomb | `"` | A **5×5 cloud** around you for 6 turns (`G.smoke`, `Game.SMOKE_R/TURNS`) that **blocks line of sight** both ways. Throwing it **ends every chase on the floor at once** (`Game.forget`): each foe that was after you is unaware again (Dagger 3x, First Strike and sneak kill cams are back). Any awake foe that walks into the cloud, or can't see you while you're hidden in it, forgets you the same way. A forgotten foe (`m.forgot`) ignores noise, alarms and alarm-snare bells, and takes up the chase only on **seeing you with neither of you in smoke** (`Game.seesClearly`), or when you hit it. Ranged foes can't shoot what they can't see. Loot weight 3, depth 2+. |
| `salt` | Grave Salt | `,` | Pours a ring (radius 2, `Game.SALT_R`) around where you stand for **15 turns** (`G.salt`). Phasing monsters (Wraith, Sand Wraith) **can't cross it**; inside it they're solid (no walking through walls) and their vigor drain works only half the time. Loot weight 3, depth 4+. |
| `snare_spike` / `snare_dart` / `snare_alarm` | Spike / Dart / Alarm Snare | `^` | From the Snare Kit. Use to set it on a free tile beside you (the one nearest the closest foe; `G.snares`). It springs on the next monster to step there, or be knocked there: **spike** `4 + depth` damage; **dart** 2 damage and a 2-turn stun; **alarm** wakes everything within 8. An **alarm snare rings as it's set**: foes within 10 tiles wake and head for the bell for 8 turns (`G.lure`, `Game.LURE_TURNS`) unless they spot you within 3 tiles on the way. |
| `oil` | Oil | `o` | **Aimed.** Using it pauses the game on the visible foes within 7 tiles (`Game.OIL_RANGE`), nearest first (`G.aim`). **Left/right** (or up/down) cycles through them while the **four squares** the flask will hit glow on the floor; **action** (Space / E / Enter / F, controller A, touch ACT) throws it, **back** (Esc, controller B, touch MENU, I) puts it away at no cost. The four squares are the 2x2 block round the chosen foe that catches the most foes and never the hero (`Game.oilBlock`). Everything in them takes `random(6, 10) + depth` fire damage, and webs there burn away. Throwing takes the turn and one flask. |
| — | Aimed shots | — | **Bow, wand, thrown dagger and grapple aim too.** With **more than one** visible foe in range, F (or T, G) pauses the game on the nearest (`G.aim`, `kind = "shot"`): it is ringed and marked in white with a white line drawn out to it from the hero, and the other choices carry a small pale marker. **Up/down** (or left/right) picks another, **action** or **F** again fires, **back** lowers the weapon at no cost. Nothing (arrow, mana, energy, dagger) is spent and no time passes until it fires. With **one** foe in range it fires at once, as before. The grapple only offers foes not already beside you (`Game.foesInRange`, `pickTarget` in game.lua). |
| `map` | Chart | `?` | Reveals the layout of all non-wall/non-tree tiles and their adjacent walls on the current floor. |
| `blink` | Blink Rune | `?` | Teleports the player to a random reachable open tile at least 10 Chebyshev tiles away. |
| `whet` | Whetstone | `=` | Restores equipped melee weapon's durability to its base maximum **plus 15 bonus durability** (`dur = base_dur + 15`). |
| `hook` | Grappling Hook | `J` | **Tool** (`kind = "tool"`, 20 durability, 1 Energy). Press **G** (touch **HOOK**, controller **X**) or use it from the bag: yanks the nearest visible foe within **6 tiles** (`Game.HOOK_RANGE`) to the free tile beside you and dazes it (it loses its next turn). Ogres, Colossi and bosses (`Game.hookHeavy`) are too heavy, so it hauls **you** to the tile beside them instead (never onto lava, traps, webs, doors or surf). Wakes the target, deals no damage, and won't throw at a foe already in reach. Rope snaps at 0 durability. Loot weight 2, depth 2+. The Hook never finds one: he carries the **Silver Grapple** instead (see [game-mechanics.md](game-mechanics.md)). |
| `pack` | Delver's Pack | `8` | **Pack** (`kind = "pack"`): taken on pickup, uses no slot, `+4` bag slots for the rest of the run (`p.pack`). One per run. Never in normal rolls: a gilded chest has a 10% chance (`Game.PACK_GILDED`) to hold it in place of its first roll, and it can roll in good loot (the Pedlar's slot 5). Shown on the hero's back with a bedroll. |
| `key` | Key | `f` | Unlocks a **Gilded Chest** (`gchest`). Stackable. |
| `sunstone` | Sunstone | `GEM` (`\133`) | Dropped by the Vault Warden on Depth 8. Stepping onto it immediately wins the run. |

---

## 6. Monsters & AI Behaviors

Defined in [`data.lua`](../data.lua) (`D.monsters`) and simulated in [`game.lua`](../game.lua):

### Elite Variants (`+1` and `+2`)
On depths 1–7, regular monster spawns roll for elite status:
- **11% chance** for `+1`
- **3% chance** for `+2`
- Elite bonuses:
  - **HP**: `floor(base_hp * (1 + 0.5 * plus))`
  - **XP**: `floor(base_xp * (1 + 0.5 * plus))`
  - **Damage**: `+plus` added to attack rolls (on top of depth scaling `+floor(depth / 3)`)
  - **Loot**: Higher drop rates (`+30%` per plus) and a 40% chance to drop a **Key** when dropping an item.

### Sleep, Stealth & Wake-Up Rules
- Monsters spawn asleep (`awake = false`, displaying a floating `z` glyph).
- While asleep, a monster has a 15% chance per turn to wander 1 tile randomly.
- A monster wakes up (`awake = true`, displaying a `!` popup) when:
  - It takes damage,
  - The player moves adjacent to it (`Chebyshev distance <= 1`),
  - An alarm trap triggers on the floor (`G.alarm = true`), or
  - It is within the player's FOV at `Chebyshev distance <= 7` and passes a per-turn wake roll: **40% chance** normally, reduced to **20% chance** if the player has a **Dagger** equipped.

### Monster Roster

| ID | Name | Glyph | Depths | HP | Base Dmg | XP | AI Type | Special Traits |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :--- | :--- |
| `rat` | Rat | `r` | 1–3 | 5 | 1–2 | 6 | `melee` | Basic aggressive rusher. |
| `bat` | Bat | `b` | 1–4 | 4 | 1–2 | 7 | `erratic` | `fast = true` (acts **twice** per turn); 45% chance each action to move randomly instead of approaching. |
| `hatch` | Hatchling | `a` | 1–3 | 4 | 1–3 | 7 | `melee` | Fast early-depth biter. |
| `wriggler` | Wriggler | `w` | 1–4 | 7 | 1–3 | 9 | `melee` | `poison = true` (50% chance on unblocked hit to inflict `+6` Poison). |
| `snake` | Adder | `S` | 2–5 | 9 | 2–3 | 12 | `melee` | `poison = true` (50% chance on unblocked hit to inflict `+6` Poison). |
| `arach` | Arachnid | `A` | 2–6 | 11 | 2–4 | 15 | `web` | 20% chance each step to leave a `web` tile behind on floor tiles. |
| `archer` | Archer | `R` | 2–7 | 9 | 2–4 | 16 | `ranged` | Fires arrows from up to 6 tiles away (65% fire rate, 70% hit chance) when in LOS. |
| `skel` | Skeleton | `s` | 3–6 | 13 | 2–5 | 16 | `melee` | Undead warrior; also emerges from coffins or boss summons. |
| `undead` | Undead | `U` | 3–7 | 22 | 3–6 | 22 | `slow` | Acts only every other turn (`tick % 2 ~= 0`), high health and damage. |
| `ghoul` | Ghoul | `G` | 4–8 | 18 | 3–6 | 24 | `melee` | Crypt and vault bruiser. |
| `myco` | Myconid | `M` | 5–8 | 16 | 2–4 | 22 | `melee` | `slow = true` (50% chance on unblocked hit to inflict `+4` Slow). |
| `wraith` | Wraith | `W` | 5–8 | 14 | 3–5 | 28 | `phase` | **Phases through solid walls** (ignores BFS map pathing, moves via Euclidean distance); `drain = true` (drains `-1` Energy on hit). |
| `imp` | Cinder Imp | `i` | 6–8 | 12 | 3–5 | 26 | `ranged` | Fires bolts from up to 6 tiles away; can walk across `lava` tiles freely. |
| `ogre` | Ogre | `O` | 6–8 | 36 | 5–9 | 40 | `slow` | Acts every other turn; massive HP and damage. |
| `warden` | Vault Warden | `V` | 8 (Boss) | 95 | 5–9 | 200 | `boss` | Immune to lava; ranged fire attack (35% chance within 6 tiles); summons 1–2 awake Cinder Imps or Skeletons every 7 turns; drops the **Sunstone**. |

---

## 7. Procedural Biomes, Depths & World Features

Every floor is a `64 x 44` tile grid (`Gen.W, Gen.H = 64, 44` in [`gen.lua`](../gen.lua)). Generator output is validated via Breadth-First Search (`Gen.bfs`) to guarantee at least 350 connected walkable tiles and a valid path from the player start to the stairs (`m.exit`). Disconnected pockets are filled in by `keepLargest()`.

**Reachability check.** `Gen.bfs` walks the way the hero walks: a diagonal step needs at least one open side, so no squeezing between two blocked tiles (`Game.act`). Every floor is checked twice: by `Gen.make` once it's built, and by `Game.enter` once its loot, graves, omens and vault are in place, before the floor opens. `Gen.audit` lists anything the hero can't reach from the start: the exit (the stairs or the tomb door; the boss on a boss floor), every chest, gilded chest, Pedlar, shrine, altar, tablet and cracked wall (from any side), every campfire, plinth and stairs tile, and every item on the floor. A secret room's insides are meant to be shut and are left out. `Gen.repair` topples props in the way (statues, braziers, pillars, boulders, coffins, obelisks, palms, trees, dunes, graves, stumps) to rubble along the route needing the fewest. If only walls are in the way, the floor is built again (`Gen.MAKE_TRIES` = 60 in `Gen.make`, `Game.ENTER_TRIES` = 10 in `Game.enter`). Tomb statues and braziers are never placed where a corridor enters a room.

### The 8 Depths

| Depth | Biome | Algorithm | Outdoor / Sky? | Possible Floor Names |
| :---: | :--- | :--- | :---: | :--- |
| **1** | `forest` | Cellular automata (`tree`/`grass`, 40% fill, 3 steps) + ruined wall fragments, bushes, boulders | **Yes** (`D.outdoor.forest = true`) | *Thornwood Verge*, *Hollow Grove*, *The Wilting Mile* |
| **2** | `ruins` | Room & corridor placement (up to 13 rooms, L-corridors, doors, pillars, rubble, pools) + 16 torches | No | *Forgotten Passage*, *Sunken Cloister*, *Broken Arcade* |
| **3** | `ruins` | Room & corridor placement + 16 torches | No | *Hall of Dust*, *The Low Archive*, *Drowned Stair* |
| **4** | `crypt` | Room & corridor placement + coffins, spider webs, pillars, rubble + 10 torches | No | *Weeping Ossuary*, *Spider Crypt*, *Chapel of Moths* |
| **5** | `crypt` | Room & corridor placement + coffins, spider webs + 10 torches | No | *The Long Sleep*, *Gravewarden Row*, *Vault of Names* |
| **6** | `cave` | Cellular automata (`wall`/`floor`, 44% fill, 4 steps) + glowing mushrooms, boulders, 5 water pools + 4 torches | No | *Fungal Hollow*, *Glowmire*, *The Dripping Dark* |
| **7** | `cave` | Cellular automata + glowing mushrooms, boulders, water pools + 4 torches | No | *Sporefall Deep*, *Blind Lake*, *Rootless Cavern* |
| **8** | `vault` | Elliptical boss arena (`15x10` radii) ringed by 8 pillars, 6 lava clusters, 26 torches, southern entry hall | No | *The Ember Vault* |

### Interactive & Environmental Features
Interactive tiles are triggered by bumping into them (or pressing Wait/Act while standing on Stairs):

- **Stairs (`>`)**: Placed at the walkable cell farthest (by BFS distance) from the player's spawn point on Depths 1–7. Descending (`Space` / `E` / `ACT`) heals `+3` HP and enters `depth + 1`. The way down is ringed with stones (pale field stone in the forest, cut stone below ground) and a ladder stands in the hole; taking it plays a close-up of the hero climbing down the ladder into the dark (on the island, walking into the pyramid's door) before the next floor's intro.
- **Doors (`+` -> `'`)**: Block sight when closed; bumping opens them (`dooropen`) and costs 1 turn. **Standing in a doorway, the action button shuts the door** (`Game.toggleDoor`, 1 turn; again opens it). You stay in the doorway and can step out either side; the door stays shut behind you. A held action button only waits, and an item lying on the threshold keeps it from shutting. Opening and shutting play a quick swing; while you stand in a shut doorway its leaf is drawn see-through. Monsters never open doors, even when chasing the hero or drawn by an alarm or lure, but a foe chasing you whose shortest way on is a shut door **batters it**: `5` blows in a row from the same foe (`Game.DOOR_HITS`; the door shudders and BANGs) and it splinters into rubble for good. Turning aside starts its count over. Phasing foes such as wraiths still pass through, as they do walls, without opening it.
- **Chests (`CHEST`, brown)**: 2–4 per floor (2 in Vault). Bumping opens them, dropping 1 random item and `10 + random(5, 15) * depth` coins.
- **Gilded Chests (`CHEST`, yellow)**: 1 per floor (Depths 1–7, at least 12 tiles from start). Requires 1 **Key** (`key`) to unlock. Drops **2 high-tier items** (`good = true`: weapons, bows, shields, armor, or charms with +30% bonus enchantment chance) plus `50 + random(5, 15) * depth` coins.
- **Shrines (`T` with floating `*`)**: 70% chance to spawn 1 per floor (Depths 1–7). Bumping opens a one-time blessing menu:
  - **Vitality**: `+5` Max HP and full heal.
  - **Edge**: Equipped weapon gains `+1` enhancement and full durability repair.
  - **Breath**: `+1` Max Energy and full energy restore.
- **Pedlar / Merchant (`@` behind `=`)**: Spawns on all even depths (`depth % 2 == 0`) and 30% of odd depths. Sells 6 items:
  - Slot 1: Food
  - Slot 2: Medicine
  - Slots 3–4: Random loot
  - Slot 5: High-tier equipment/charm (`rollLoot(true)`)
  - Slot 6: the hero's own main weapon at `+1`, or `+2` one time in ten (a **Wand +1** for the Mage)
  - **Pricing** (`Game.price`): Consumables/Ammo/Keys cost `20 + depth * 5`; Equipment/Charms cost `60 + depth * 5`, plus `40` for a `+1` and `400 + depth * 15` for a `+2` (a small fortune).
  - A price you can't pay right now is shown in **red**.
- **Lore Tablets (`n`)**: 1 per floor (Depths 1–7). Bumping displays a deterministic inscription from `D.lore` without costing a turn.
- **Coffins (`=`, Crypts)**: Bumping a coffin for the first time costs 1 turn:
  - 40% chance: crumbles to rubble and spawns an awake **Skeleton** (Depth < 4) or **Ghoul** (Depth >= 4).
  - 60% chance: empty dust and bones, with a 50% chance to drop `8–20` coins.
- **Traps (`^`, red when spotted)**: `3 + depth` placed per floor (Depths 1–7). Hidden until the player comes within 2 tiles (`60%` spot chance at distance 1, `15%` at distance 2). Stepping on a trap without the **Feather** charm triggers 1 of 3 effects:
  1. **Spike Trap**: `3 + depth` piercing damage.
  2. **Dart Trap**: `1` piercing damage + `+8` turns of Poison.
  3. **Alarm Trap**: Sets `G.alarm = true`, waking every monster on the floor.
- **Webs (`x`)**: Found in crypts and spun by Arachnids. Walking into a web holds you for one turn (foes act twice that turn) and tears the web (`p.webbed`). A foe that walks into one is likewise held for one turn (`stun 1`, "TANGLED") and tears it; Arachnids and phasing foes cross freely. A foe knocked into a web by a Maul is tangled for 2 turns. Can be burned away with **Oil**.
- **Lava (`~`, ember/red)**: Found in The Ember Vault. Emits light (`r = 4, p = 0.8`) and deals `4` piercing damage per turn to the player. Non-flying/non-fire monsters avoid pathing through lava.
- **Water (`~`, blue)**: Wading through water is walkable and occasionally logs `"You wade through cold water"`.

---

## 8. Field of View, Lighting & Day/Night Cycle

### Recursive Shadowcasting & Point Lights (`Game.computeFOV` in [`game.lua`](../game.lua))
- **FOV**: Uses 8-octant recursive shadowcasting up to a radius of **11 tiles**. Opaque tiles (`wall`, `torch`, `tree`, `door`, `bush`, `pillar`, `void`) block line of sight.
- **Memory (`G.seen`)**: Once a tile enters `G.vis`, it is permanently recorded in `G.seen` for that floor and rendered in dimmed memory colors when out of sight.
- **Codex Discovery**: Any monster seen in `G.vis` or item added to the bag is permanently unlocked in `save.codex`.
- **Light Map (`G.light`)**:
  - Player light source: radius `Game.lightRadius() + 1`, power `1.0`, falloff `power * (1 - d / r)^1.2`.
  - Static light sources within `20x14` tiles of the player:
    - **Torch (`torch`)**: radius `6`, power `0.95`
    - **Lava (`lava`)**: radius `4`, power `0.80`
    - **Shrine (`shrine`)**: radius `4`, power `0.70`
    - **Glowcap (`mushroom`)**: radius `4`, power `0.60`
  - Forest minimum light: Visible tiles in the `forest` biome receive at least `0.3` ambient light even at night.

### Day / Night Cycle (`Game.clock`, `Game.daylight`, `Game.skyLight`)
- **Clock**: Runs start on **Day 1 at 08:00** (`Game.START_HOUR = 8`). Every `100` turns (`Game.TURNS_PER_HALF_DAY = 100`) advances the clock by **12 hours** (so 1 turn = 7.2 in-game minutes; a full 24-hour day is 200 turns).
- **Daylight Curve**: Smoothstep transition between night (`0.0`) and day (`1.0`):
  - **Dawn**: 05:00 to 07:00 (`0.0 -> 1.0`)
  - **Full Day**: 07:00 to 17:00 (`1.0`)
  - **Dusk**: 17:00 to 19:00 (`1.0 -> 0.0`)
  - **Full Night**: 19:00 to 05:00 (`0.0`)
- **Indoor vs. Outdoor (`Game.skyLight`)**:
  - Only biomes marked in `D.outdoor` (currently `forest` on Depth 1) receive actual sky light (`Game.daylight()`).
  - All underground biomes (`ruins`, `crypt`, `cave`, `vault`) have `skyLight() == 0`, keeping them in pitch-black night lighting regardless of the surface clock shown in the top-right HUD.

---

## 9. Legacy Meta-Progression

Bought from the Title screen (`Legacy`) with **Embers** (`save.embers`). A rank costs `base cost x (rank + 1)`. The menu has five tabs (`D.legacyTabs`), the **Feats**, and **Refund all** (every ember spent comes back, free). Everything is data in `D.legacy` in [`data.lua`](../data.lua). Buying all of it costs **9,250 embers** (1,080 before talents).

| Tab | Upgrade (`id`) | Ranks | Base cost | Effect per rank |
| :--- | :--- | :---: | :---: | :--- |
| Body | Vigor (`vigor`) | 5 | 25 | `+4` max health |
| | Stamina (`stamina`) | 2 | 60 | `+1` max energy |
| | Keen Eye (`keeneye`) | 5 | 30 | `+2%` critical chance |
| | Fleet (`fleet`) | 5 | 30 | `+2%` dodge |
| | Mender (`mender`) | 2 | 60 | Natural healing every 12, then 10 turns (from 14) |
| | Deep Breath (`breath`) | 3 | 40 | Heal 10% of max health on each new floor |
| Kit | Packrat (`pack`) | 3 | 30 | `+2` bag slots |
| | Lantern (`lantern`) | 2 | 40 | `+1` light radius |
| | Larder (`larder`) | 2 | 25 | `+1` Food and `+1` Medicine at the start |
| | Armory (`armory`) | 2 | 50 | A Sword in place of the Dagger, then a Sword +1 |
| | Quiver (`quiver`) | 2 | 40 | `+3` arrows (Amazon), `+1` dagger (Warrior), a Bolas (the others) |
| | Purse (`purse`) | 3 | 30 | Begin with 25 coins |
| | Tinderbox (`tinder`) | 2 | 50 | Begin with an Oil flask; rank 2 adds a Smoke Bomb |
| | Locksmith (`locks`) | 1 | 120 | Begin with a Key |
| | Heirloom (`heirloom`) | 1 | 200 | Begin with one random charm |
| Fortune | Lucky (`lucky`) | 3 | 60 | `+1` Luck |
| | Haggler (`haggler`) | 3 | 40 | Pedlar prices 5% lower |
| | Scholar (`scholar`) | 3 | 40 | `+5%` experience |
| | Ember Sense (`embers`) | 5 | 50 | `+10%` embers from every run |
| Talents | Reroll (`reroll`) | 3 | 80 | Once a run per rank, deal a level up's cards again |
| | Banish (`banish`) | 2 | 100 | Once a run per rank, strike a card from the pool for the run |
| | Head Start (`headstart`) | 1 | 250 | A pick from three Common talents before the first step |
| | Sharp Deal (`sharpdeal`) | 3 | 90 | `+3%` Rare cards |
| | Fourth Card (`fourth`) | 1 | 400 | Level ups deal four cards |
| | Unlock: *Epic talent* (`t_<id>`) | 1 each | 120 | Adds that Epic talent to the pool (six of them) |
| Heroes | *Hero* Mastery (`m_<hero>`) | 3 each | 60 | 1: a starter bump (Warrior one more dagger, Mage wand +1, Amazon bow lasts 25% longer, The Hook grapple +1 range, Monk +1 fist damage). 2: the hero's third talent joins the pool. 3: the first hero card comes at level 3, not 5 |

**Embers earned** (`finishRun` in [`main.lua`](../main.lua)): coins / 10, 4 per depth reached, 60 per level won, plus **2 per hero level** and **25 per boss felled**; the sum is raised 10% per rank of Ember Sense, and Feats are paid on top.

**Feats** (`D.feats`, `Game.checkFeats`): twenty one-time bounties of 30 to 150 embers, checked when a run ends and recorded in `save.feats`: a win with each hero, each level cleared, all five in one run, hero level 10, 100 kills, 1,000 coins, a win with no armor, a win with two Bargain talents, a Revenant felled, all three enchantments held, a Sealed Vault cleared, a talent at rank 5. The end screen lists the ones the run earned.

---

## 10. Level II: The Isle of Sands

A separate run, chosen in the level select after the hero (`Game.newRun(save, 2)`). Same rules, stats, items and Legacy upgrades as Level I; the world, monsters and boss are its own (`D.sandDepths`, monsters with `lv = 2`).

| Depth | Biome | Algorithm | Outdoor? | Floor Names |
| :---: | :--- | :--- | :---: | :--- |
| **1** | `desert` | Island: noisy ellipse of sand ringed by `beach`, `surf` and open `sea`. Dune ridges (contour bands of stretched value noise, with gaps). A 9x9 stepped **great pyramid** whose south door is the way down (flanked by obelisks), 2 lesser pyramids, a ruined temple (sandstone walls, two rows of columns, a seated king statue), 2 oases ringed by palms, scattered obelisks, statues and boulders, palms on the beach. You start on the coast farthest from the pyramid door. | **Yes** | *Shore of Lost Kings*, *Sunscorch Isle*, *The Shifting Strand* |
| **2–3** | `tomb` | Room & corridor placement + braziers and statues in rooms + 12 wall sconces | No | *Hall of the Ibis*, *Corridor of Ra*, ... |
| **4–5** | `necropolis` | As `tomb`, plus sarcophagi (coffin rules) and old webs | No | *Chamber of Canopics*, *Vault of Linen*, ... |
| **6–7** | `sandcave` | Cellular automata + springs, boulders, sand drifts, braziers, carved statues + 6 sconces | No | *Sandstone Deep*, *The Sunless Oasis*, ... |
| **8** | `sunvault` | **The Sun Throne**: elliptical court ringed by lotus columns, braziers and statues; southern entry hall | No | *The Sun Throne* |

### Island Terrain
- **Dunes (`dune`)**: impassable, and **block line of sight**, so the island opens up only as you crest around them.
- **Beach (`beach`)** and **Surf (`surf`)**: walkable. Waves roll in from the open sea (`m.shore` holds each tile's distance from the waterline), break as foam on the surf and wash up the beach. Mummies and Colossi will not wade into the surf.
- **Sea (`sea`)**: impassable but see-through; a Chart does not reveal it.
- **Pyramids (`pyramid`)**: impassable, opaque; seeing any block reveals the whole pyramid. Each tile's step height is `m.ph`.
- **Obelisks, statues, palms**: impassable, opaque. **Brazier** (`brazier`, all sand biomes): impassable, a light source (`r = 5, p = 0.9`).
- Day/night applies on the island (`D.outdoor.desert`); visible sand keeps at least `0.3` light at night (moonlight).

### Sarcophagi
Sarcophagi use the coffin rules, but what climbs out is a **Mummy** (70%) or a **Scarab** (30%), and empty ones may hold coins under the linen.

### Monsters (Level II)

| ID | Name | Depths | HP | Base Dmg | XP | AI | Traits |
| :--- | :--- | :---: | :---: | :---: | :---: | :--- | :--- |
| `scarab` | Scarab | 1–3 | 5 | 1–2 | 6 | `melee` | Basic rusher. |
| `jackal` | Jackal | 1–4 | 6 | 1–3 | 8 | `erratic` | `fast` (acts twice). |
| `scorpion` | Scorpion | 1–5 | 8 | 1–3 | 10 | `melee` | `poison`. |
| `cobra` | Spitting Cobra | 1–6 | 9 | 2–4 | 15 | `ranged` | 35% of its shots are venom: +4 Poison on a hit. |
| `ushabti` | Ushabti | 2–6 | 13 | 2–5 | 16 | `melee` | Clay servant. |
| `mummy` | Mummy | 1–7 | 22 | 3–6 | 22 | `slow` | Acts every other turn. |
| `locusts` | Locust Swarm | 4–8 | 8 | 2–3 | 18 | `erratic` | `fast`. |
| `sandwraith` | Sand Wraith | 5–8 | 14 | 3–5 | 28 | `phase` | Passes through walls; `drain`. |
| `colossus` | Colossus | 6–8 | 36 | 5–9 | 40 | `slow` | Massive statue. |
| `pharaoh` | Hollow Pharaoh | 8 (Boss) | 100 | 5–9 | 200 | `boss` | Ranged attack; summons Mummies and Scarabs every 7 turns; guarded by Mummies and Ushabti; drops the **Sun Disk**. Stepping on the Sun Disk wins the run (*NOON RETURNS*). |

---

## 10b. Levels III-V: Rimefrost, the Glowcap Warrens, the Cinder Forge

Each is its own eight-depth run from the level select, with its own foes (`lv = 3..5`), lore, prize and boss. Depth 8 is the boss's lair (`gen = "lair"`): an oval hall ringed with pillars and pooled with the land's hazard.

| Level | Depths | Gimmick | Foes | Boss (its power, used as it calls its servants) | Prize |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **III. Rimefrost** | 1-2 snowfield (outdoor: pines, ice ruins, ice spires; wolves at night), 3-5 ice caverns, 6-7 the Jarl's keep, 8 Hall of the Rime Jarl | **Black ice** (`ice`): step onto it and you slide on the way you were going until you leave the ice, reach an item lying on it (you catch it) or are stopped (up to `Game.SLIDE_MAX` tiles). A foe in the way takes `Game.ICE_SLAM` and loses a turn. Lava and doors stop a slide. Foes slide too, except heavy ones | Snow Sprite, Rime Stalker, Ice Maw, Frozen Archer, Yeti, Ice Wraith | **The Rime Jarl**: freezes the floor within 3 tiles to black ice | Frost Heart |
| **IV. The Glowcap Warrens** | 1-2 and 7 glowcap caves, 3-4 the mire (an underground swamp), 5-6 root tunnels, 8 the Mother's Bed | **Mire** (`mire`): holds whoever wades in for one turn, like a web, but it never tears. **Puffballs** (`puffball`): bump one and it bursts into a 3x3 spore cloud. The hero is slowed `Game.SPORE_SLOW` turns and foes are dazed `Game.PUFF_STUN` turns, except `sporeproof` ones | Sporeling, Glowmoth, Mire Lurker, Spore Spitter (its spores slow), Root Wyrm, Mycelid Knight | **The Mycelial Mother**: mire seeps out around her and up to 3 puffballs sprout | Lantern Seed |
| **V. The Cinder Forge** | 1-2 ash waste (outdoor: charred trees, obsidian, lava, a few vents; ash ghouls at night), 3-5 the forge, 6-7 the magma deep, 8 Throne of the Bellows King | **Fire vents** (`vent`): each erupts every `Game.VENT_PERIOD` turns on its own count (`Game.ventPhase`), setting its tile and the four beside it alight. It glows brighter as its count runs down | Ember Bat, Ash Ghoul, Forgehand (white-hot rivets), Slag Golem, Magma Slug (leaves fire), Flame Wraith | **The Bellows King**: every vent on the floor erupts at once | Forge Heart |

Music for now: Rimefrost uses Level I's forest and dungeon themes, the Warrens the caves theme, and the Forge the desert theme on the surface and the dungeon theme below.

## 11. Floor Events, Fire & Elites (new mechanics)

Ten systems added together; the rules live in the **NEW MECHANICS** section at the end of [`game.lua`](../game.lua), the layouts in [`gen.lua`](../gen.lua), the data in [`data.lua`](../data.lua) (`D.omens`, `D.bargains`, `D.affixes`). Every one is covered in `selftest.lua`.

### 11.1 Fury (the Warrior)
See [game-mechanics.md](game-mechanics.md#signature-fury). Red **fy** pips on the HUD; five send him **Berserk** for 4 turns (free strikes, throws and shoves at +2 damage; no bracing). The screen edge glows red while it lasts.

### 11.2 Fire
- Oil now leaves its four squares **burning** for 3 turns (`Game.OIL_BURN`). Cinder Imp and Warden fireballs catch the grass at your feet 40% of the time (`Game.FIRE_SHOT_IGNITE`). A **Burning** elite leaves flames on every tile it leaves.
- Each turn a fire may catch each neighbouring tile that burns (`Game.FLAMMABLE`: grass 6%, bush 35%, web 60%, tree and palm 3%), then burns down: grass and bushes to **ash** (walkable), webs away, trees and palms to **burnt stumps** (impassable, but they no longer block sight). Tuned so a flask in the forest burns about 30 tiles on average and rarely more than 100. At most 40 tiles burn at once (`Game.FIRE_CAP`).
- **Foes** won't step into fire unless it can't hurt them (lava-proof, fire-spitters, bosses, Burning elites). One caught in it takes `3 + depth` a turn, burns on for 2 turns after leaving, and thrashes about at random half the time.
- **The hero** standing in flames takes 3 a turn and catches fire (1 a turn for 2 turns). **Water** or **surf** puts it out and leaves you **Wet** for 2 turns: wet, you can't catch fire.
- Flames light their surroundings and throw a warm pool of light on the floor.

### 11.3 Elite affixes
Every `+1` elite gets one named trait, every `+2` two (`D.affixes`, `Game.rollAffixes`). The name gets a prefix (*Vampiric Ghoul +1*) and a coloured spark per trait floats over it.

| Affix | Effect |
| :--- | :--- |
| Vampiric | Heals by half the damage its blows deal. |
| Ironhide | Shrugs off the first blow it takes (SHRUG), then takes 1 less from each. |
| Swift | Acts twice a turn. |
| Burning | Leaves fire on every tile it walks off; fire can't hurt it. |
| Thieving | A hit steals 10-30 coins, then it runs for 10 turns. Kill it: 1.5x the coins back. |
| Splitting | Dies into two plain halves with half its health each. Not on heavy foes. |
| Warded | Arrows, bolts, thrown daggers, oil and reflected shots do half. |

### 11.4 Omens
From depth 2 (never on a boss floor), 40% of floors carry an omen (`Game.OMEN_CHANCE`), shown in its colour above the floor name as it opens, in the log, and on the HUD.

| Omen | Effect | Where |
| :--- | :--- | :--- |
| Silent Halls | Wake rolls halved; one extra chest. | Anywhere |
| Restless Dead | A coffin you can see within 4 tiles opens by itself. | Floors with coffins |
| Blackout | Every torch is a plain wall, every brazier cold. | Underground |
| Gold Fever | All gold doubled (floor, chests, kills, coffins); foes hit 1 harder. | Anywhere |
| Overgrown | Webs on 6% of the floor, 4 extra Arachnids. | Level I, depths 2-6 |
| Hunted | An awake `+2` elite with two traits hunts you from the start. It never sleeps; only smoke throws it off. It drops a Key and coins. | Anywhere |
| Quiet Pedlar | A Pedlar is guaranteed, and his prices are 20% lower. | Anywhere |

### 11.5 Dark Altars
A red altar (`altar`) on 25% of floors from depth 2 (`Gen.ALTAR_CHANCE`). Bump it: it offers two bargains you don't already carry; take one, or walk away. Each is a boon with a curse for the rest of the run, listed in red on the HUD.

| Bargain | Boon | Curse |
| :--- | :--- | :--- |
| Blood for Steel | Weapon +2 (offered only with a weapon in hand) | Max health -6 (never below 4) |
| Hollow Belly | Max energy +2 | Hunger grows 1.5x as fast |
| Eyes of the Deep | Every floor (this one too) starts charted | Every foe starts awake |
| Glass Heart | You deal 1.5x damage | You take 1.5x damage |
| Gilded Tongue | Pedlar prices halved | Chests hold no coins |

### 11.6 Secret rooms
On 50% of floors whose rock is wall (ruins, crypts, caves, tombs, necropolis, sandstone caves; `Gen.SECRET_CHANCE`), a 3x3 room is sealed in solid rock behind one **cracked wall** (`crack`: a wall with a pale fissure down its face; it never shows in the Nearby list or on the minimap). Bump it 3 times (`Game.CRACK_HITS`, a turn each), dig it with a Pickaxe, slam a Maul's victim or roll a boulder into it. Inside: a **hoard** (45%, a gilded chest that needs no key), a **shrine** (30%) or a **trove** (25%, coins on every tile, and one trap). The floor's tablet adds which wall is hollow (*THE EAST WALL IS HOLLOW*) until it's found. A Chart shows the room and its cracked wall.

### 11.7 Sealed vaults
On 50% of room-and-corridor floors from depth 2 (`Gen.VAULT_CHANCE`), a room at least 10 steps from the start becomes a vault: its openings are gold-banded **vault gates** (`vgate`) and a **plinth** in the middle holds a prize (40%: the hero's own main weapon at +1, or +2 a quarter of the time; else a good roll). Stepping on the plinth slams the gates shut (`vsealed`) and starts **3 waves** of awake foes for the depth (`1 + wave + depth/3` each; the last brings an elite). Clear all three and the gates open, you gain `10 x depth` XP, and the prize is yours. Leave the room (a Blink Rune) and the prize crumbles to dust.

### 11.8 Echoes of the Fallen
A death records `save.echo[level]`: the depth, the hero, their best item (gear before supplies, not hero-only items) and 25% of their coins (`Game.ECHO_GOLD`). The next run of that level finds a **grave** on that depth with a **Revenant** of the fallen hero standing over it (health `12 + 4 x depth`): a Fallen Mage shoots bolts, a Fallen Amazon arrows, a Fallen Warrior daggers, and a Fallen Hook is swift. Killing it drops the item and the coins and clears the echo; dying again replaces it.

**Its look.** Each Revenant is drawn as its own hero gone to the grave (`FALLEN` in `tools/glyph_designs.py`: `fallen_warrior`, `fallen_mage`, `fallen_amazon`, `fallen_hook`; `revenant` is the codex entry). Same silhouette and kit as the hero, with ashen skin, faded torn clothes, tarnished gear, glowing grave-green eyes and a wisp of mist at the feet. `Game.setupEcho` sets `def.art = "fallen_<hero>"`, and the renderer, kill cams, gibs and the nearby list draw `Game.monArt(m)` (the art if set, else the monster's id).

### 11.9 Night & campfires
On the surface (open-sky biomes):
- **Night** (daylight under 25%): sleepers wake 1.5x as easily (`Game.NIGHT_WAKE`), and once a night a **pack** comes hunting: 2 Wolves on the Thornwood (3 from the second night on), Jackals on the isle. They start awake and track you anywhere; standing in **water or surf** makes them lose the scent, as smoke does.
- **By day** (over 60%) the undead (Skeleton, Undead, Ghoul, Wraith, Mummy, Sand Wraith) act half as often under the open sky.
- **Campfire** (`camp`, one per surface floor): wait on it to camp until the next dawn (07:00) or dusk (19:00) for one Food. You wake fully healed, with full energy and mana. 25% of the time (`Game.CAMP_AMBUSH`) something finds the fire halfway: half the healing, and a pack close by. Camping by day wakes you at dusk, when the hunt starts. One rest per fire.

### 11.10 Boulders
Bump a boulder (`rock`) to shove it 1 tile (2 with a Maul) for 2 energy (`Game.PUSH_EN`, free while Berserk). It **crushes** a foe in its way for `6 + depth` (and stuns it a turn), **fills** lava or a pool (to rubble or floor), breaks a cracked wall, flattens a trap, and otherwise stops where it lands, blocking that tile and the sight through it. Against a wall it won't budge, and no turn is spent.

### 11.11 New relics
| Relic | Hero | Effect |
| :--- | :--- | :--- |
| Bandolier | Warrior | Thrown daggers build Fury; one thrown while Berserk pins the foe 2 turns. |
| Huntress Knife | Amazon | Arrows never miss. |
| Barbed Line | The Hook | The grapple reaches 8 tiles instead of 6. |
| Reel Strike | The Hook | The critical after a pull deals triple damage. |
| Iron Palm | Monk | A foe his fists drive into something solid takes 6 instead of 3. |
| Crane Feather | Monk | 30% of his bare-handed punches are critical instead of 15%. |

---

## 12. Stats, Talents & Threat

### 12.1 The stat layer

Every number a build can move is a **stat** (`D.stats`), worked out in one place: `Game.stat(id)` in [`game.lua`](../game.lua). It sums the stat's parts (`Game.statParts`: the hero, the level, Legacy, talents, gear, charms, curses) and holds it to its cap. Combat, the HUD and the Character screen all read it.

| Stat | What it does | Cap |
| :--- | :--- | :--- |
| Might | Added to every melee blow (half the level, the hero's own bonus, talents) | |
| Aim | Added to every arrow, bolt and thrown dagger | |
| Crit chance | Added to the weapon's own chance (`Game.critChance`) and the Monk's fists | 60% before the beat's bonus |
| Crit damage | A critical's multiplier, x2 to start | |
| Range | Extra tiles for bow, wand, throw and grapple | +3 |
| Armor | Off every blow that lands (at least 1 gets through) | +2 from talents (`D.TALENT_ARMOR_CAP`); Heavy Plating and Iron Body sit on top |
| Block | Added to the shield's own block; braced, to its brace (95% at most). With no shield, half of it is a parry | 60% |
| Dodge | A blow or shot misses outright (rolled before block) | 35% |
| Regen | Mending heals 1 every 16 / 13 / 10 / 8 turns by rank; the Blood Price every 4 | |
| Luck | Per point: +2% Rare and +0.5% Epic cards, a 3% second roll on loot (the better kept), +5% coins | |
| Light, Hunger, XP gain, Coin find, Bag slots | As named | Light never under 3 |

Max health, energy and mana stay on the hero (`p.maxhp`, `p.maxen`, `p.maxMana`), since shrines and altars move them too.

### 12.2 Talents

Each level up owes a pick (`p.picks`). When the level-up cinematic lets go, three cards come up (`Game.offerTalent`; drawn by `drawCards` in [`main.lua`](../main.lua)) and one must be taken. Talents are rows in `D.talents`: a pure stat talent is only a row, a rule talent has `flag = true` and is checked where the rule applies with `Game.talent(id)`.

**The deal** (`Game.dealTalents`):
- Each card rolls its tier: Epic 4%, Bargain 6%, Rare 22%, else Common. Luck and Sharp Deal move Commons to Rares.
- The cards are all different, never all one group (offence, defence, utility), and at most one is a Bargain.
- Never dealt (`Game.talentOk`): a talent at its last rank, a banished one, another hero's, a locked Epic, a ranged talent to a hero with nothing ranged, a talent whose every stat is at its cap, a Bargain whose cost would break a floor (health 6, energy 2, light 3).
- **Milestones** (levels 5, 10, 15, 20...): Rare or better, and the first card is one of the hero's own talents.

| Tier | Talents |
| :--- | :--- |
| Common | Might, Marksman, Keen Edge (+5%), Vitality (+6), Thick Hide, Guard (+5%), Nimble (+4%), Mending, Endurance, Fortune, Long Reach, Lamplight, Iron Stomach, Quick Study, Prospector, Deep Pockets |
| Rare | Duelist, Sharpshooter, Bulwark, Survivor, Executioner (x2.5, x3), Second Wind, Bloodthirst, Thorns, Running Start, Scavenger, Steady Hands, Opportunist |
| Bargain | Glass Cannon (+3 damage, -8 health), Berserker's Edge (+12% crit, -1 armor), Heavy Plating (+2 armor, -1 energy), Giant's Blood (+14 health, hunger +25%), Gambler (+3 Luck, -10% dodge), Tunnel Vision (+2 range and ranged damage, -2 light), Reckless (+2 melee and +1 energy, -10% block), Blood Price (regen every 4 turns, -6 health) |
| Epic (bought in Legacy) | Twin Strike, Ricochet, Lucky Star, Stoneskin, Conductor, Reaper |
| Hero | Warrior: Short Fuse, Long Rage, Knife Fan. Mage: Deep Well, Quick Mind, Overcharge. Amazon: Fletcher, Piercing Shot, Volley. The Hook: Long Chain, Whiplash, Barbs. Monk: Open Palm, Flow, Iron Body. The third of each waits for Mastery 2 |

Exact numbers are in each row's `desc` in [`data.lua`](../data.lua).

### 12.3 The Character screen

**Pause > Character** (or `V`): the level, the foes' current bonus, every stat by group with its value (green when talents raise it, red when they lower it), the hero's own mechanic, then the talents taken, relics, charms, enchantments and curses. Selecting a stat shows its parts, e.g. `From: Mail 2, talents 1, Scale 1`. It is built from `Game.statSheet()`, the same numbers the rules use.

### 12.4 Threat: how foes grow

Foes grow with how far the run has gone and **never with the hero** (`Game.threat`):

| | Rule | Constant |
| :--- | :--- | :--- |
| Health per level | +12% per level (as before) | `TIER_HP` |
| Health per depth | +4% per depth below the first | `DEPTH_HP` |
| Health per level cleared in this run | +20% each | `JOURNEY_HP` |
| Bosses | No depth step (a first run's boss is unchanged); +10% more per level cleared | `BOSS_JOURNEY_HP` |
| Damage | As before (`floor(depth / 3)` and the level's step), +1 per level cleared in this run | `Game.threatDmg` |
| Elites | +5% chance per level cleared | `JOURNEY_ELITE` |
| Experience | Rises with the foes' health | |

A fresh hero who starts on a late level meets only that level's own step.

### 12.5 The balance model

`GD_BALANCE=1 love .` runs [`tools/balance.lua`](../tools/balance.lua): each hero walks a whole I to V run as a chain of duels on the real rules, for four builds (the rules before talents, a random card each level, a focused build, a focused build with a deep Legacy). It prints turns per kill, health lost per kill and boss fights per level. It is a model (one foe at a time, full health each fight, no items), for comparing builds, not a playthrough.

