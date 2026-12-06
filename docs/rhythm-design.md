# Rhythm Mode — Design

GLYPHDELVE stays a turn-based roguelite, but the turns now ride the music. You can move and act whenever you like, up to four times per beat; doing it **on the beat** is rewarded, doing it **off the beat** costs you. Monsters still only act when you act, but they always act **on the beat**.

The game is not a strict rhythm game: missing a beat never fails you, and standing still is always safe. The beat is a skill layer on top of the dungeon, not a replacement for it.

## 1. The rules

| | On the beat | Off the beat |
|---|---|---|
| **When it resolves** | At once | At once |
| **Who goes first** | You, then the monsters take their turn right on that beat | Monsters next to you that were about to attack hit you **first**, then your action resolves |
| **Energy** | Normal cost | +1 energy (moves cost 1 instead of 0; attacks cost their weapon cost + 1) |
| **Damage** | +50% (melee, ranged, wand, thrown) and an `ON BEAT` float | Normal |
| **Criticals** | +10 on the weapon's critical chance (see gameplay-systems.md, Critical Hits); the Monk's fist crit chance +10 | The weapon's own chance |
| **Rest of the monster turn** | Happens now, on this beat | Happens on the next beat |

**Speed cap.** You can act at most four times per beat (one every quarter beat). Input faster than that is buffered by one action, then dropped.

**Monsters move only when you move.** If you do nothing, nothing happens, however many beats pass. If you have acted since the last beat, the monsters take exactly **one** turn on the next beat, however many times you acted in between. So four quick off-beat steps cover four tiles while the monsters take one step. That speed is what the extra energy pays for.

**One attack per monster per beat.** A monster that hits you early because you moved off-beat has spent its action for that beat. It doesn't swing again when the beat lands, and four off-beat steps past it draw one hit, not four.

### Worked example (120 bpm, beats every 0.5 s)

```
time  0.00   0.12      0.25     0.50 (beat)        0.62
you   ·      step →    step →   ·                  attack (on beat, late edge)
foes  ·      goblin    —        everyone takes     —  (already acted this beat)
             swings               one turn
             first
             (off-beat)
```

## 2. Being in time: gold, grey and red

Every action is graded by how near it lands to the **beat**, the **half beat** or a **quarter beat** (you may act up to four times a beat, so all of those are in time). Each has a window either side, as a share of the beat (`Rh.GOLD` in [`rhythm.lua`](../rhythm.lua)); the beat's is the widest and a quarter's the tightest.

| Grade | When | Marker | Effect |
|---|---|---|---|
| **Gold** | Inside a window: beat ±16%, half ±8%, quarter ±4.5% of a beat | Glows gold, two rings burst out | In time: the on-beat bonuses (damage, critical chance) |
| **Grey** | Up to 3% of a beat outside a window | Glows grey | Just off: no bonus |
| **Red** | The dead ground between (about 0.33-0.39 and 0.61-0.67 of the way through a beat) | Glows red | Off the beat altogether: no bonus |

At 120 bpm that is ±80 ms round the beat, ±40 ms round the half and ±22 ms round a quarter. Roughly two thirds of a beat is gold, a fifth grey and an eighth red, so mashing at random still gets caught.

Still to build:

- **Settings → Beat window**: Forgiving (these numbers), Normal, Strict.
- **Settings → Audio offset**: −200 to +200 ms (`Rh.OFFSET`), plus a short tap-along calibration screen. Phones, and Bluetooth headphones above all, play sound late, so without this a player hitting the beat they *hear* is judged late. The offset is saved per device.
- Judging against the time the input arrived (the key or touch event time), not the frame it is handled on.

## 3. Finding the beat in the music

The tempo is detected from the music files, not entered by hand.

- `tools/beatmap.py` decodes each track in `music/` with ffmpeg, runs librosa's beat tracker, and writes `music/beats.lua`: each track's tempo, length and **every beat time** in seconds.
- The game keeps the full beat list rather than a tempo and a start time, because the tracks drift a little in tempo: a straight grid fitted to the whole song slips off the real beat within a minute on three of the four tracks.
- Re-run the script whenever a track is added or replaced. It is a dev tool only; nothing is analysed at runtime.

Detected so far:

| Track | Used for | Tempo | Beats | Beat-to-beat jitter |
|---|---|---|---|---|
| `forest.ogg` | Thornwood surface, title screen | 129 bpm | 382 | 11 ms |
| `dungeon.ogg` | Thornwood underground | 112 bpm | 331 | 13 ms |
| `desert.ogg` | Isle of Sands surface | 136 bpm | 404 | 11 ms |
| `caves.ogg` | Isle of Sands caves | 108 bpm | 320 | 12 ms |
| `snowfields.ogg` ("Icy Arpeggio") | Rimefrost surface | 123 bpm | 201 | 12 ms |
| `icecaverns.ogg` ("Icicle Arpeggio") | Rimefrost underground | 103 bpm | 200 | 11 ms |
| `boss_rimejarl.ogg` ("Frozen Tyrant Stomp") | The Rime Jarl's fight | 144 bpm | 291 | 13 ms |
| `warrens.ogg` ("Spore Bounce") | Glowcap Warrens, fungal depths | 117 bpm | 122 | 12 ms |
| `mire.ogg` ("Sucking Mire") | Glowcap Warrens, mire and root depths | 99 bpm | 226 | 14 ms |
| `boss_mothercap.ogg` ("Ancient Horror Chiptune") | The Mycelial Mother's fight | 129 bpm | 271 | 13 ms |
| `ashwastes.ogg` ("Final Level March") | Cinder Forge surface | 123 bpm | 133 | 8 ms |
| `forge.ogg` ("Forge Protocol") | Cinder Forge underground | 112 bpm | 273 | 6 ms |
| `boss_bellowsking.ogg` ("Furnace Final Form") | The Bellows King's fight | 144 bpm | 416 | 12 ms |
| `boss_warden.ogg` ("Ancient Forest Vault") | The Vault Warden's fight | 136 bpm | 274 | 13 ms |
| `boss_pharaoh.ogg` ("Tomb of the Pharaoh") | The Hollow Pharaoh's fight | 136 bpm | 289 | 8 ms |

All four have a steady pulse (jitter well inside the ±120 ms window). The beat times still need a by-ear check in game with the metronome tick turned on (see §8).

### The beat clock (`rhythm.lua`)

- Reads the playing track's position with `Source:tell()` each frame and finds the nearest beat in its list (binary search; the list wraps when the track loops).
- **Crossfades** (surface ↔ underground): the clock follows the track that is fading *in* as soon as it starts; the old track's beats stop counting.
- **Music volume at 0, or sound off:** `sfx.lua` pauses the tracks, so the clock keeps a virtual playhead running from the last position on the frame timer. The beat still exists; you just can't hear it (the HUD marker and scenery still show it).
- **Slow motion** (kill cam, crit cam, level-up float) and every blocking cinematic: the clock is suspended and no input is judged. When control returns, the first action is always treated as on-beat, so a cinematic never costs you a beat.
- **Paused screens** (bag, shop, codex, the oil-flask aiming pause): no beat judging. A throw from the aiming pause is judged on the frame you press fire.

## 4. Showing the beat

**A pulsing marker.** A ring at the bottom centre of the play area, above the touch controls:

- An outer ring closes in toward a solid centre dot and meets it on each beat.
- On a judged action it glows **gold** (in time), **grey** (just off) or **red** (off the beat altogether); see §2. No sound for a miss.
- Every fourth beat (the bar) the dot is a touch larger, so the rhythm is easy to pick up.
- An optional on-beat streak counter beside it (see Open questions).

**Scenery on the beat.** The world, not the UI, moves in time, through the existing wind and light systems:

| Biome / place | What moves on the beat |
|---|---|
| Thornwood surface | Tree tops dip and grass blades nod on each beat, on top of the wind sway |
| Isle of Sands | Palm fronds dip; the shoreline waves break on every second beat |
| Rimefrost | Hanging icicles glint; snowfall drifts in short pulses |
| Glowcap Warrens | Glowcaps pulse brighter on the beat (their light radius too) |
| Cinder Forge | Lava pools and forge fires flare |
| Every underground floor | Torches and braziers flare (flame glyph and light radius), dust motes jolt |
| Everywhere | The hero's lantern light breathes very slightly; the hero's idle bob lands on the beat |

The pulses are short (about a sixth of a beat to rise, the rest of the beat to settle) and small, so they read as rhythm and not as a shaking screen. A **Settings → Scenery pulse** slider (Off / Subtle / Full) covers motion-sensitive players.

## 5. Changes to the turn system (`game.lua`)

Today every player action calls `endTurn()`, which runs the world tick (hunger, poison, energy regen, mana, smoke, fire...) and then `monstersTurn()`. That splits in two:

| | Runs when | Contains |
|---|---|---|
| `playerTick()` | After every player action (as now) | Hunger, energy regen, poison on the hero, regen, mana recharge, the hero's burn, lava |
| `beatTurn()` | On the next beat after any player action, or at once for an on-beat action | `monstersTurn()`, `worldTick()`, monster poison and shock, smoke/salt/lure timers, level-up blast |

Plus:

- **`monsterStrikeFirst()`** — for an off-beat action: every awake monster in reach whose next act would be an attack swings now (using up its action for this beat), then the player's action resolves. It runs through `monAttack`, so armour, bracing and dodge work as usual.
- **Monster `actedBeat`** — the beat index each monster last acted on, so nobody acts twice in one beat.
- **Webs and slow.** Today these give monsters extra turns. In rhythm mode they hold *you* instead: webbed means your next action can't come before the next beat; slowed means at most one action per beat for its duration.
- **Fast monsters** (`fast`, `swift`) still get two acts in their beat turn; **slow** ones act every other beat.
- **Energy.** Off-beat actions cost +1 energy, and plain steps then cost 1 too. Regen stays at +1 per two actions without attacking. Too tired to pay: the step still happens, but you are winded (like attacking tired: the step's on-beat bonus is lost until you rest).
- **Day/night and hunger** stay counted in player actions, not beats, so standing still keeps costing nothing.

## 6. Input

- **Keyboard / controller.** Each press is one action, judged by its own timestamp. **Holding** a direction now steps *on the beat* (not on the OS key-repeat), so a casual player can just hold the stick and walk in time.
- **Touch.** Same as a press; a held tap-to-move steps on the beat.
- **Wait** (space / A on empty ground) is an action too: an on-beat wait is how you let the monsters come to you in time.
- **The 4-per-beat cap** applies to every input path in the same place (`Game.act` / `Game.wait` / item use), so no input method is faster than another.

## 7. Settings

| Setting | Values | Default |
|---|---|---|
| Rhythm mode | On / Off (classic turns) | On |
| Beat window | Forgiving / Normal / Strict | Forgiving |
| Audio offset | −200…+200 ms, with calibration | 0 |
| Beat marker | On / Off | On |
| Scenery pulse | Off / Subtle / Full | Subtle |
| Metronome tick | On / Off (a soft click on each beat, for learning and for testing) | Off |

Classic turns stay in the game: they are what the headless self-tests and the auto test-drive run on, and they are the fallback if a track's beat map is missing.

## 8. Build order

1. **Beat map** — `tools/beatmap.py`, `music/beats.lua`. *(Done on this branch.)*
2. **Beat clock** — `rhythm.lua`: track position, nearest beat, judging, virtual playhead, suspension during cinematics. *(Done.)* Metronome tick for checking the beat times by ear *(to do)*.
3. **Beat marker** on the HUD, a subtle **camera zoom bump** on every beat (bigger on the bar), the **+50% on-beat damage** with an `ON BEAT` float, and **combat sounds held to the beat grid** (the next sixteenth note), including the grappling hook's shot, bite, slam and follow-through. *(Done.)*
4. **Turn split** — `playerTick` / `beatTurn`, the per-beat monster turn, strike-first, the 4-per-beat cap, the on-beat damage bonus, off-beat energy.
5. **Held input steps on the beat**, for keyboard, controller and touch.
6. **Scenery pulse** through the wind and light systems, biome by biome.
7. **Settings** and the calibration screen.
8. **Self-tests** with a fake beat clock (fixed tempo), docs updates (`game-mechanics.md`, `gameplay-systems.md`), and playtest tuning.

## 9. Open questions

1. **On-beat streak.** Should a run of on-beat actions build up (e.g. +10% damage per beat in a row up to +50%, shown by the marker), or is the flat +50% enough?
2. **Bigger on-beat rewards.** Beyond damage: a higher crit chance on beat, or on-beat moves costing no energy at all, so a perfect player never tires?
3. **Classes.** Should any hero lean into the rhythm? (e.g. the Monk's knock-back reaches two squares on beat; the Mage regains a mana charge after eight on-beat actions in a row.)
4. **Monsters on the beat later.** Bosses could telegraph on the off-beat and strike on the beat, which makes their fights feel like a dance.
5. **Music with no clear beat.** All four current tracks have one. If a future track doesn't, fall back to classic turns for that level, or a plain metronome at a set tempo?
