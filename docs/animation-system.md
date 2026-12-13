# Animation System (Cinematics)

GLYPHDELVE has **one animation engine** for everything that takes the camera away from plain play: the level intro, the kill cams, and any future cinematic (boss intros, death cams, level-up flourishes, stair transitions). This document is the full reference for using and extending it.

| File | Role |
| :--- | :--- |
| [`cine.lua`](../cine.lua) | **The director.** Starts and runs one sequence at a time: evaluates its tracks, fires its cues, drives the camera rig, world time scale, colour grade, hero pose, stand-in actors and screen overlays, and handles input (hold, skip). |
| [`anims.lua`](../anims.lua) | **The data.** Easing curves, hero pose clips, weapon strikes, the three kill-cam styles, the level intro, and the `A.sequences` registry. New cinematics are written here. |
| [`stage.lua`](../stage.lua) | **The stage.** A real 3D view (perspective camera, sky, upright papercraft figures) for sequences that need a horizon, such as the ending. Opened, driven and closed by the director. See section 8. |
| [`gibs.lua`](../gibs.lua) | **Effects spawners.** Gibs (an actor's own layers as thick spinning chunks, red debris, mist), speed lines, flames. They push particles into `render.lua`. |
| [`render.lua`](../render.lua) | **The hooks.** Camera rig, per-glyph grade, solid (extruded) actors, posable stacks, proxies, decals, particles. |
| [`sfx.lua`](../sfx.lua) | Sounds, and pitch that follows the world time scale (`S.timeScale`). |

---

## 1. Ground rules

1. **Presentation only.** A cinematic never writes game state (`G`). Game logic resolves first (the monster is already dead, the level already built), and the cinematic re-stages it. This is why cinematics cannot break saves, seeded runs or the self-test, and why they are never wired under `GD_LOGIC`.
2. **One at a time.** `Cine.play` ends whatever is playing (cleanly) before it starts the new one. A kill cam asks for its slot with `Cine.onKill` and is refused while another sequence runs.
3. **Two clocks.**
   - The **cine clock** (`run.t`, real seconds) drives the camera, grade, overlays, cue timing and poses. The lens keeps moving even when the world is frozen.
   - The **world clock** (`dt × Cine.scale`) drives everything in the game world: particles, gibs, actor tweens, monster movement, wind, surf, motes, and sound pitch. Time scale 0 is a freeze (hitstop), 0.1 to 0.2 is bullet time, and 1 is normal.
4. **Blend from live play.** The camera key `w` blends between the live game camera (`w = 0`) and the cinematic camera (`w = 1`). Every sequence starts or ends at the live camera, so play never jumps.

### Frame order (`main.lua` `love.update` / `love.draw`)

```lua
local wdt = Cine.update(dt)   -- start pending/new sequences, advance run.t, fire cues, poses -> returns world dt
R.update(wdt, G, dt)          -- world on wdt; camera follow, shake, tilt and the Zoom setting on real dt
Cine.late()                   -- blend the cinematic rig + grade over the live camera (R.rig, R.grade)
Cine.tickStage(dt)            -- a held stage (the ending's last shot) keeps its fire and embers alive
-- draw: R.begin -> R.drawWorld (uses R.rig), or Cine.drawStage while the stage is open -> HUD (unless Cine.hudHidden()) -> R.finish -> Cine.draw() (overlays)
```

---

## 2. Playing a cinematic

```lua
Cine.play("intro")                                  -- a registered sequence (A.sequences.intro)
Cine.play(A.compose("slash", "impact", { side = 1 })) -- a sequence table
Cine.play("myseq", { at = { x, y } })               -- extra bindings, merged into the run (see focus "at")
```

Where they are triggered today:

| Sequence | Trigger |
| :--- | :--- |
| Level intro | `R.update` calls `R.onLevelStart()` when a new level's camera snaps into place (not on the title backdrop); `main.lua` answers `Cine.play("intro")`. Off in test runs unless `GD_INTRO=1`. |
| Dungeon intro | The same hook plays `introdrop` (`A.introDrop`) instead on floors below ground, unless the hero walked in through the pyramid's door (`arrivedBy` in `main.lua`): they drop into the close-up out of the dark, land in a crouch (a thud, a jolt, two rings of dust), straighten up, and only then look left and right. Everything after the landing is the level intro shifted 0.9 s later. Preview: `GD_TEST=5 GD_DEPTH=2 GD_CINE=introdrop GD_KCTIMES="0.12,0.25,0.36,0.46,0.6,0.9,1.25,1.75,2.5,3.2"`. |
| Shrine ripple | Taking a shrine's blessing (`shrine` in `game.lua`) calls `Game.fx.shrine(x, y)` = `Cine.onShrine`: three glowing red rings ripple out from the shrine (`Gibs.ripple` with `delay`, `glow`, `sparkCol`) under a red `shrine` light. An effect only: no sequence, camera or held input. Preview: `GD_TEST=5 GD_SHRINE=1 GD_FRAMES=14`. |
| Kill cams | `killMon` in `game.lua` calls `Game.fx.kill(ev)` = `Cine.onKill(ev)`. It returns `true` when it claims the kill (then the usual burst is skipped). Rules: critical (First Strike / Sneak) or boss kills roll `Cine.chance` (0.10); oil-flask kills roll `Cine.oilChance` (0.5); other kills never trigger. Kills in the same turn (a cleave) join the same cam. The cam starts on the next `Cine.update`, after the turn has fully resolved; if the hero died that turn it is dropped and plain bursts play. |

| Death cams | `hurtPlayer` in `game.lua` calls `Game.fx.die(ev)` = `Cine.onDeath(ev)` when the hero's hp reaches 0 (`ev.dx, dy` point away from the attacker; 0, 0 for poison, hunger, lava or a trap). Always claimed (100%, even with Kill cam off); starts on the next `Cine.update`, ending any kill cam and bursting kills pending that turn. `main.lua` holds the end screen while `Cine.blocking()`. See 5.1. |

| Grapple drag | `Game.grapple` (a grappling hook that drags a foe in, not a heavy one) calls `Game.fx.grapple(ev)` = `Cine.onGrapple(ev)` **before** logic moves the foe; it plays `A.grapple` at once (every throw, not gated by the Kill cam setting). See 5.2. |
| Level up | `gainXP` in `game.lua` calls `Game.fx.levelup(lv)`; `main.lua` pulses the gold screen edges and calls `Cine.onLevelUp()`, which plays `levelup` on the next `Cine.update` with nothing else on film (a kill cam for the blow that earned it goes first; dropped if the hero died). Always plays; a press skips to the landing. See 5.3. |
| Chests | `openChest` in `game.lua` calls `Game.fx.chest(ev)` = `Cine.onChest(ev)` after the loot has dropped (`ev.gilded` picks the version); it plays `A.chest` at once and returns true (then the plain burst is skipped). Refused while another sequence runs. See 5.3. |
| Idles | `main.lua`'s idle timer (`updateIdle`): 5 s in play with no input and no turn passing calls `Cine.playIdle()`, then again after every 3.5 s of rest. Any input (`handleKey`, `tapAt`), a turn passing, a menu or any other cinematic ends it. See 5.4. |
| The ending | Picking up a level's prize (`pickup` in `game.lua`) sets `G.won` and calls `Game.fx.win()` = `Cine.onWin()`, which plays `ending` on the stage (section 8). The end screen waits while `Cine.blocking()`, then shows over the stage's held last shot. A fresh press or tap skips to the last 2.5 s. If the device has no GLSL 3 (`Stage.supported()`), nothing plays and the end screen comes up as before. |

`Cine.enabled` (Settings > Kill cam) gates kill cams only. `Cine.force` (`GD_KILLCAM`) makes every kill play one.

### Director API (`cine.lua`)

| Call | Does |
| :--- | :--- |
| `Cine.play(nameOrSeq, extra)` | Start a sequence now (replacing any). `extra` keys are copied into the run state. |
| `Cine.onKill(ev)` → bool | Kill-cam entry point (see above). |
| `Cine.update(dt)` → wdt | Advance; returns the world dt for this frame. |
| `Cine.late()` | Set `R.rig`, `R.grade`, `R.solid` from the tracks, blended with the live camera. |
| `Cine.draw()` | Overlays in window pixels: vignette, lens splats, damage stamp, full-screen flash, letterbox. |
| `Cine.blocking()` | True while the sequence holds the player's turn (`run.t < seq.unlock`, not skipping). `Game.locked` points here. |
| `Cine.skip()` | A fresh press. With `seq.skipTo`, jumps ahead (firing cues on the way); otherwise fires what the game is owed (gibs, loot) and fades back to play in 0.25 s. |
| `Cine.hudHidden()` | HUD hidden for the whole sequence, or only while blocking if `seq.hud = "hold"`. |
| `Cine.reset()` | Drop everything (new run, back to title), including a held stage. |
| `Cine.onWin()` → bool | The ending (see above). |
| `Cine.stage()`, `Cine.drawStage(bright)`, `Cine.tickStage(dt)` | The stage is open; draw it in place of the world (faded by `bright`); keep a held stage animating after its sequence. |
| `Cine.time()`, `Cine.active`, `Cine.current`, `Cine.scale` | State, for tests and UI. |
| `Cine.selfCheck()` | Validates every registered sequence shape (run by `selftest.lua`). |

Input: `handleKey` in `main.lua` sends a fresh press to `Cine.skip()` while `Cine.blocking()`. After `unlock`, a press ends any remaining blend and also plays as normal. The area-name banner waits while blocking.

---

## 3. Sequence format (`anims.lua`)

A sequence is a plain table. Times are cine-clock seconds. The sequence runs from `t = -pre` to `t = post`: kill cams put the impact at `0`; the intro uses `pre = 0` and simply runs from the start.

```lua
{
  name = "Level intro",          -- shown in test output
  pre = 0, post = 2.55,          -- run from -pre to post
  unlock = 2.05,                 -- player input is held until here
  skipTo = 2.05,                 -- optional: a skip jumps here (else: fade back in 0.25 s)
  hud = "hold",                  -- optional: HUD back at unlock (default: hidden for the whole run)
  zoomAbs = true,                -- optional: zoom keys are real magnification (default: framed for the 125% Zoom setting, scaled up if the player zooms closer)
  cam   = { ... },               -- camera keys (required)
  time  = { { t, scale, ease }, ... },   -- world time scale (required; { { 0, 1 } } = normal)
  grade = { { t = ... }, ... },  -- colour grade + overlays (required; { { t = 0 } } = neutral)
  cues  = { ... },               -- one-shot events (may be empty)
  look  = { { t, radians, ease }, ... },  -- optional hero head-turn track
  -- kill cams also carry: ws (wind-up start), launch (projectile release), posing (pose clip), strike
}
```

### 3.1 Camera keys (`cam`)

Each key: `{ t = ..., field = value, ..., ease = "outCubic" }`. `ease` is the curve **into** this key from the previous one. Fields left out hold their previous value (the first key starts from the defaults below).

| Field | Default | Meaning |
| :--- | :--- | :--- |
| `w` | 0 | Blend weight: 0 = the live game camera, 1 = this camera. Start and end at 0 (or end at 0, for a sequence that opens already in close-up like the intro). |
| `focus` | `"hero"` | What the camera looks at: `hero`, `victim` (first proxy), `mid` (between hero and victim), `proj` (the flying projectile), `at` (`extra.at = { x, y }`). Positions are re-read every frame and blended between keys. |
| `zoom` | 1 | Focal length: ground scale relative to `TS` (play is about 1.25). |
| `h` | 9 | Camera height in tiles. Play is 9. Lower means stronger parallax and a close, low lens (A: 4.7 to 5.6). Higher means flatter, more graphic (C: 14). Keep it at 3.9 or more, or walls balloon in corridors. |
| `la`, `lr` | 0, 0 | Lean (an off-axis eye: the angled papercraft view). Angle (radians, relative to the strike direction; π = behind the hero) and radius in tiles. Sweeping `la` over keys orbits the subject. |
| `roll` | 0 | Screen roll in radians (world only; the HUD stays level). |
| `tilt` | 0.25 | How much of the phone-tilt lean still applies under this camera (0 to 1). |
| `sway` | 0 | How much of the camera's idle drift remains (0 to 1). |

Interpolation is linear per field with the key's ease. The final zoom blend with the live camera runs in **log space**, so pull-backs read as a steady dolly.

**Dolly zoom.** A layer at height `z` is scaled by `h / (h − z)`, but the ground depends only on `zoom`. To hold a subject's mid-height `zm` steady while the camera drops from `h1` to `h2`, set `zoom2 = zoom1 × (h1 / (h1 − zm)) × ((h2 − zm) / h2)` (see `vertigo` in `anims.lua`).

### 3.2 Time keys (`time`)

`{ t, scale, ease }`. Common shapes:

```lua
{ { -0.95, 1 }, { -0.6, 0.35, "outQuad" }, { -0.005, 0.35 },  -- slow the wind-up
  { 0, 0 }, { 0.07, 0 },                                        -- hitstop (freeze)
  { 0.08, 0.17 }, { 1.45, 0.13 },                               -- bullet time
  { 2.0, 1, "inQuad" } }                                        -- back to normal (must end at 1)
```

### 3.3 Grade keys (`grade`)

`{ t = ..., fields..., ease = ... }`. Missing fields are **neutral** (not held), so a key `{ t = 2.45 }` means "back to normal".

| Field | Neutral | Meaning |
| :--- | :--- | :--- |
| `sat` | 1 | World saturation (applied per glyph in `put()`). |
| `keepRed` | 0 | 0 to 1: reds keep full saturation while the rest drains (the bullet-time look). |
| `invert` | 0 | 0 to 1: pale page, dark ink, reds untouched (the impact frame). The screen clear turns pale too. |
| `bright` | 1 | Brightness multiplier. |
| `vig` | 0 | Vignette strength (overlay). |
| `bars` | 0 | Letterbox bar height as a fraction of screen height (thinner automatically on 4:3 and the unfolded Fold). |
| `glow` | 1 | Bloom gain multiplier. |

### 3.4 Cues (`cues`)

`{ t = ..., <kind> = ... }`, fired once when `run.t` passes `t` (sorted automatically). One cue can carry several kinds.

| Cue | Value | Effect |
| :--- | :--- | :--- |
| `sfx` | sound name | `S.play` (pitch follows the time scale). New kill-cam sounds: `whoosh`, `thud`, `gib`, `heartbeat`, `ring`, `swell`; plus all game sounds (`swing`, `bow`, `fire`, `hit`...). |
| `flash` | `{ r, g, b, alpha, seconds }` | Full-screen colour flash fading out. |
| `white` | seconds | Proxies flash white. |
| `shake` | amount | `R.shake` (decays on real time). |
| `gib` | `"burst"`, `"spiral"`, `"upward"` | Every proxy bursts (`gibs.lua`) along the strike direction and disappears. `prewarm = s` starts the burst already open (for a freeze frame). |
| `reveal` | true | Show loot hidden for this kill (`R.hideItems`). |
| `lines` | true | Radial speed lines at the victim. |
| `fire` | true | Flames at the victim. |
| `stamp` | true | Big damage number (and "<NAME> FELLED" for bosses) slams in. |
| `splats` | true | Red blots on the lens that drip and fade. |
| `slam` | true | The grapple drag: a ring of heaved ground where the dragged foe lands (`Gibs.slam`). |
| `strike` | true | The grapple drag: The Hook's blow lands; a foe it killed bursts and its loot appears. |
| `ripple` | true or `{ speed, n, scale, life, col, alpha }` | A ring of light ripples out over the ground from the hero (`Gibs.ripple`). Faint by default (`alpha` 0.42). |
| `light` | `{ name, seconds, fade }` | A light source (`R.LIGHT[name]`: `levelup`, `chest`...) glowing at the hero, or at the chest on film. Seconds are world time. |
| `aura` | seconds, or `{ seconds, rate, col, alpha }` | Flourishes wind up round the hero in a helix for this long (`Gibs.flourish`; white, 34 a second by default; following the body track's `dz`). |
| `glint` | `{ fwd, side, z, n, power, col }` | A few sparks off the hero's gear, at an offset from the body (the idles: a wand's sparks, a gleam on steel). |
| `sparkle` | `{ n, power, col }` | Sparks spill up out of the chest on film (`Gibs.sparkle`; gold by default). |
| `pulse` | seconds | The gold screen-edge tint, held this long (`Cine.onPulse` = `Edge.pulse`). |
| `hole` | true | The climb down: `R.hole` = the hero's tile, so the hero's figure is cut at floor level as it sinks (`drawStack` `o.clip`). |

To add a cue kind, add a line to `fire(c)` in `cine.lua`. Keep it presentational.

### 3.5 Look track (`look`)

`{ t, radians, ease }` keys for the hero's head. It turns the layers above the waist about the figure's axis: fully from `z = 0.9` up, easing to none at `z = 0.5`. Positive turns the face toward screen left. Used by the intro.

---

## 4. Hero poses (`A.pose`)

A pose clip is four poses (rest → windup → strike → follow), authored facing **+x**:

```lua
A.pose.slash = { part = "weapon", sd = 0.12, ft = 0.3,
  windup = { fwd = -0.12, rot = -0.10, dz = 0.05, p = { rot = -1.7 } },
  strike = { fwd = 0.32, rot = 0.14, p = { rot = 1.35 } },
  follow = { fwd = 0.26, rot = 0.10, p = { rot = 1.5 } } }
```

| Field | Meaning |
| :--- | :--- |
| `fwd`, `side` | Body offset in tiles toward the target / to its left. Mapped onto the real strike direction. |
| `dz`, `rot`, `sq` | Lift, body turn (radians, mirrored when striking leftward), scale. |
| `p = { rot, dx, dy, dz }` | The hand-held part turning around its pivot (`A.pivot`: the hand, in layer units). |
| `part` | Which tagged layers `p` moves: `weapon`, `wand`, `bow` (tags are set in `playerStack`: `body`, `weapon`, `wand`, `shield`, `bow`). No `part` = body only. |
| `face = 1` | The whole figure turns so its "up" points at the target (the spear thrust). |
| `sd`, `ft` | Seconds from the end of the wind-up to contact; from contact to the follow pose. |

Timing comes from the sequence. The wind-up runs from `seq.ws` to `hit − sd`, where `hit = seq.launch or 0`; the follow-through runs to `hit + ft`; the hero settles back to rest over the last 0.5 s. A three-ghost motion trail of the part is drawn around contact. Poses run on the **cine** clock, so the swing lands exactly on the impact whatever the time scale.

To pose the hero in a new sequence, set `seq.posing = A.pose.<clip>` and give `seq.ws` (and `seq.launch` if the contact isn't at 0).

---

## 5. Kill cams: strikes × styles

`A.compose(strikeId, styleId, { side = ±1, boss })` builds a kill cam.

- **Strikes** (`A.strike`, chosen by `A.strikeFor(ev)`): `slash` (sword, dagger, scythe, whip), `chop` (axe, mace, maul, flail, warpick), `thrust` (spear, rapier), `punch` (no weapon), `arrow` (bow), `bolt` (wand), `knife` (thrown dagger), `flask` (oil). A strike names its pose clip and, for ranged weapons, a projectile `proj = { g, col, s, glow, spin, arc }` that flies from the hand at `seq.launch` to the victim at 0 (the camera can `focus = "proj"`).
- **Styles** (`A.styles`, functions in `A.styleFn`): `executioner`, `vertigo`, `impact`. Each returns the camera, time, grade and cue tracks, with a branch for ranged strikes (`o.ranged`), and takes `o.side` for mirrored variety and `o.boss` (the impact style holds its freeze longer for bosses).
- The director picks a random style (never the same twice in a row) and a random side.

The kill event (`ev`, built by `killEvent` in `game.lua`) carries: `id, g, col, x, y, rx, ry, boss, plus, name, dmg, kind (melee|bow|wand|throw|oil), weapon, dx, dy, sneak, turn, before` (loot already around, so only new drops are hidden).

**Adding a fourth kill-cam style:** write `local function mystyle(o) ... return seq end` like the others, add it to `A.styleFn` and `A.styles`. Every weapon gets it automatically. **Adding a weapon strike:** add an `A.pose` clip and an `A.strike` entry, and map it in `A.strikeFor`.

### 5.0 The way down (`A.climb`, `A.tombdoor`)

Taking the stairs (`Game.wait` on a `stairs` tile) calls `Game.fx.descend(kind, go)`. `main.lua` plays `climb` (forest cave mouth, stairs below ground) or `tombdoor` (the island's pyramid door) with `extra.onEnd = go`. The game builds the next floor only when the sequence plays to its end (`Cine.update` calls `run.onEnd` after `finish()`; `Cine.reset` never does), and that floor's intro fades up out of the same black (the intro's grade starts at `bright = 0`).

- **climb** (2.45 s): the close-up of the intro, leaned into the papercraft view (zoom 6, h 5, `la` 2.4, `lr` 2.2), drifting round. The body track crouches to grip the ladder, then six short rungs (`dz` -0.11 each, alternating `side`/`rot`, a `step` sound per rung) keep head and shoulders above the rim before the drop to `dz` -1.75. A `hole` cue cuts the figure at floor level, every key carries `alpha` (fading 1.55 s → 2.15 s), and the grade goes to black by 2.15 s.
- **tombdoor**: four short steps north into the doorway (`extra.dirx/diry` point the body track's `fwd` there), fading into the dark.
- Both: `unlock = post` (no play, HUD hidden), `skipTo = 1.95` (a skip jumps to the fade; the descent still happens). `Cine.selfCheck` asserts the hero is gone and the screen black at the end.
- The body track's `alpha` field (default 1) fades the whole figure. `R.grade.bright` also dims the background clear, so a fade to black takes the daytime haze with it.
- Test: `GD_TEST=7 GD_CLIMB=1 GD_KCTIMES="0.3,1.1,1.7,2.15" love .` (stands on the way down and takes it; add `GD_DEPTH=2` for below ground, `GD_LEVEL=2` for the tomb door). `GD_CLIMB=look` stands two steps from it instead.

### 5.1 Death cams

`A.deaths = { "fallen", "kneel", "spin" }`, built by `A.deathFn[name]({ side = ±1 })`. The director picks one at random, never the same twice in a row (`GD_DEATHCAM=<name>` forces one). Bloody, never gory: no `gib` cue, the hero stays whole.

| Variation | Shot |
| :--- | :--- |
| `fallen` | Hitstop, red flash, blood along the blow; bullet time while the hero sways and topples backward (away from the attacker) with a small bounce; low side lens rising overhead; drained to red. |
| `kneel` | Front three-quarter close-up: drops to the knees facing the killer, bows, slumps face down; grey with red only; slowing heartbeats; a small pool under the knees, then a larger one. |
| `spin` | Inked impact frame from overhead with speed lines; the blow spins the hero ~155° as they fall sideways; lens splats; the camera rolls and drifts up and away. |

Extra fields a death sequence carries:

| Field | Meaning |
| :--- | :--- |
| `body` | Keys `{ t, fwd, side, dz, rot, sq, kneel, fall, fa, ease }` (unset fields hold, like `cam`): the whole hero's pose. `fwd`/`side` along the blow (away from the attacker) and to its left; `kneel` 0..1 folds the legs; `fall` = topple angle about the feet (1.52 is lying flat); `fa` = topple direction relative to the blow (0 backward, π forward onto the attacker). Rendered by `drawStack` via `pose.kneel/fall/fx/fy`. |
| `corpse = true` | The last pose stays on the map (`R.corpse`) under the end screen until `Cine.reset`. |
| `side` | ±1, mirrors the shot and the `bleed.turn` angle. |
| `unlock` | When the end screen may start; it fades in over the hand-back. |

Death cues: `bleed = { power, spread, arc, turn }` (`Gibs.bleed`: droplets and mist from the hero along the blow, `turn` degrees off it; droplets splat on the floor), `pool = { at, size }` (`Gibs.pool`: a dark pool spreading on the world clock, `at` tiles along the fallen body). `white` also flashes the hero. `lines` falls back to the hero when there is no proxy.

**Not Yet (the Ankh).** When the hero carries the Ankh (a Level II charm), `hurtPlayer` keeps them at 1 HP and calls `Game.fx.ankh(ev)` = `Cine.onAnkh(ev)` instead of `Game.fx.die`. It shares the death cam's pending slot and start (`startDeath`, with `d.ankh`), but plays `A.notyet`: hitstop, a red flash and a little blood, the hero sags to the knees in bullet time and the colour drains; the world freezes, a gold flash (`ring` + `level`) and the hero rises in an outCubic ease while the grade blooms gold, then hands back to play. No corpse; `Cine.selfCheck` asserts the hero ends standing. The game also pulses the screen edges gold (`Game.fx.levelup`). Preview: `GD_TEST=5 GD_LEVEL=2 GD_DEATHCAM=notyet` (gives the hero an Ankh first).

Test hooks: `GD_TEST=5 GD_DEATHCAM=fallen|kneel|spin|notyet [GD_KCMON=<monster>] [GD_HERO=…]` puts a foe next to the hero and deals the fatal blow (stills at `GD_KCTIMES`, plus `kcover.png` of the end screen). `GD_REC=1` (with `GD_KILLCAM` or `GD_DEATHCAM`) steps the clock at a fixed 1/30 s and saves every frame as `recNNNN.png` for a smooth 30 fps video:

```bash
GD_TEST=5 GD_REC=1 GD_KCTIMES=99 GD_DEATHCAM=spin xvfb-run -a -s "-screen 0 1280x720x24" love .
ffmpeg -framerate 30 -i ~/.local/share/love/glyphdelve/rec%04d.png -c:v libx264 -crf 18 -pix_fmt yuv420p death.mp4
```

### 5.2 The grapple drag (`A.grapple`)

Every grappling-hook throw that drags a foe in (The Hook's Silver Grapple, or the plain Grappling Hook on any hero) is filmed. `A.grapple { dist, strike, side }` returns the sequence plus its beats, which the director reads: `tThrow` (the hook bites), `tDragS`/`tDragE` (the haul), `tStrike` (The Hook's follow-through; nil for the plain hook). About 0.85 to 1.2 s depending on distance; input is held until just after the strike (`unlock`), and a press skips it.

| Beat | What you see |
| :--- | :--- |
| Throw (0 → `tThrow`) | The camera swings in over the hero's shoulder (`la = π`). The hook (`J`, silver) flies out on a beaded rope (`R.rope`) as the hero leans into the throw. |
| Bite (→ `tDragS`) | A thud, a small shake, the foe flashes white and jolts toward the hero. |
| Haul (→ `tDragE`) | The stand-in (`run.proxies[1]`, tipped back, bouncing) is yanked across the ground on the rope, the hero braced back hauling. **The ground comes up** along its path: every 0.3 tiles `Gibs.heave` lifts thick slabs either side of the furrow that rise and sink back, flings plates and clods of earth sideways and ahead, throws turf (on grass), rolls dust, and leaves a torn furrow (floor decals). The camera swings round to the side and pushes in. |
| Slam (`tDragE`) | It lands beside the hero in a ring of heaved ground (`Gibs.slam`, the `slam` cue). Without a strike, a brief slow-motion breath, then back to play. |
| Strike (`tStrike`, The Hook) | A wind-up, the lunge, then the hitstop: white flash, speed lines, shake, a 0.07 s freeze and a breath of slow motion. Only now do the damage number, CRITICAL and STUNNED float up (`R.floatDelay`) and, if the blow killed it, the foe bursts and its loot appears (the `strike` cue). |

The soil is chosen from the landing tile and biome (`Gibs.soil`): earth and turf in the forest, sand in the desert and on beaches, bare dirt in caves, cracked flagstones in ruins, crypts and tombs.

How it stays presentation-only: logic resolves the whole throw at once (the foe moved, stunned, struck). `Cine.onGrapple` hides the real foe (`R.hideMons`, its `rx/ry` snapped to where it landed) and films a stand-in; floating numbers created during that turn get a `delay` (`R.floatDelay`, cleared on the first frame). If the blow kills it, `Cine.onKill` hands the kill to the drag (`run.grap.kill`), which hides its drops on the first frame and bursts it on the strike. A critical kill still rolls the kill cam (`Cine.chance`, or `Cine.force`): it takes over once the foe is hauled in (`tDragE`) and plays its own wind-up and blow on the foe where it landed. A heavy foe (Ogre, Colossus, boss) hauls the hero instead and is not filmed.

Test: `GD_TEST=5 GD_HERO=hook GD_KILLCAM=any GD_KCACT=fire GD_KCHP=99 GD_KCDIST=5 GD_KCTIMES="0.12,0.3,0.48,0.6,0.72,0.84,0.96,1.08,1.4" xvfb-run -a -s "-screen 0 1280x720x24" love .` (a foe 5 tiles off that survives the blow; drop `GD_KCHP` for the kill and kill-cam hand-over; `GD_HERO=amazon GD_KCACT=hook` for the plain hook; `GD_LEVEL=2` for sand). `GD_KCHP` sets the test foe's health and `GD_KCDIST` how far off a ranged target stands.

### 5.3 Level up and the gilded chest (`A.levelup`, `A.chest`)

**Level up** (3.05 s, play resumes at 2.55 s). At 0.1 s a blast: a pale-gold flash, the hero white-hot, a shake, and three rings of light rippling out over the ground (`ripple` cues at 0.1, 0.24 and 0.42 s). A `levelup` light (radius 6.5) glows at the hero. The body track lifts them off the ground at 0.45 s and holds them about 0.9 tiles up for two seconds, bobbing and turning a little, while an `aura` of white flourishes winds up round them; they touch down at 2.45 s in a last small ring. The camera pushes in fast (zoom 2.7 by 0.32 s) and drifts round them. The world runs at 0.55 while they float. `seq.edge = 1` shows the screen-edge tint at full strength (other sequences dim it to 0.35), and the `pulse` cue holds the gold edges lit for the float. `seq.heroWhite = true` lets a `white` cue flash the hero outside a death cam.

**Gilded chest** (1.75 s, play resumes at 1.2 s): the smaller moment. The camera pushes in over the hero's shoulder (zoom 3.1) as they bend to the chest. Logic has already cleared the tile and dropped the loot, so the director draws a stand-in (`R.cineChest`, driven by the sequence's `lid` and `fade` tracks) and hides the new loot (`R.hideItems`). At 0.34 s the lid lifts off a core of gold light (`chest` light, a small gold flash, `sparkle`); at 0.98 s the `reveal` cue shows the loot as the chest fades. 
**Plain chest** (`A.chest { plain = true }`, 0.8 s, 0.3 s of held input): small and quick. The camera only nudges in (`w` 0.5), the hero dips, the lid pops off a faint glimmer with a few motes of dust (`seq.chestCol`, `seq.chestGlow` colour the stand-in), and the loot is there at 0.3 s.

`Cine.selfCheck` asserts all three hand back cleanly, the hero ends on the ground, the level up has its ripple and float, and the chest's loot shows by `skipTo`.

Test: `GD_TEST=5 GD_CINE=levelup GD_KCTIMES="0.14,0.3,0.5,0.9,1.4,2.0,2.5,2.8"`; `GD_TEST=5 GD_CHEST=1 GD_KCTIMES="0.2,0.4,0.55,0.8,1.05,1.4"` (puts a gilded chest beside the hero, gives them a key and opens it; `GD_CHEST=plain` for a regular chest).

### 5.4 Idles (`A.idles`)

Three little animations per hero, played when the controls are left alone. An idle is a sequence flagged `idle = true` (built by the `idle(name, length, tracks)` helper): the director runs its tracks and cues like any other, but `Cine.late` leaves the camera and grade alone, `R.cinematic` stays false (the camera's own idle creep carries on), input is never held (`unlock = 0`), the HUD stays, and there is no sound. `Cine.stopIdle()` eases the pose back to rest in 0.16 s; `Cine.skip()` and every other entry point (`Cine.play`, kills, deaths, chests) end it.

| Hero | 1 | 2 | 3 |
| :--- | :--- | :--- | :--- |
| Warrior | Looks about (a long look each way) | Sword flourish (twirls it once round the hand) | Takes a knee (sword planted, a glance aside) |
| Mage | Wand sparks (lifts the wand; blue sparks and a flicker of light) | Hovers (drifts up off the ground among pale motes) | Twirls (a slow turn on the spot with a skip) |
| Amazon | Tests the bow (draws, sights along it, lets it go) | Warms up (two hops, a twist each way) | Scans the horizon (leans and looks far off) |
| The Hook | Whirls the hook (twice round his hand) | Flexes (silver arms spread, catching the light) | Rolls his neck (each way, then a shrug) |

They are built from the body track, the look track and **part tracks**: `seq.parts = { weapon = { { t, rot, dx, dy, dz, ease }, ... }, wand = ..., shield = ..., bow = ... }` turns a tagged group of layers about its pivot (`A.pivot`; `shield` is the off hand: a shield, a lantern, The Hook's grapple). Any sequence may use part tracks. Every idle track must end at rest (a whole turn counts), because the pose is simply dropped at the end; `Cine.selfCheck` asserts that, three per hero, and that none touches the camera, clock, grade or sound.

Test: `GD_TEST=5 GD_HERO=mage GD_IDLE=2 GD_KCTIMES="0.5,1.0,1.9,2.4"` plays that idle; `GD_IDLETIMER=1` turns the real timer on in a test run.

---

## 6. Render hooks (`render.lua`)

| Hook | Meaning |
| :--- | :--- |
| `R.rig = { x, y, h, zoom, lx, ly, roll, w, sway, glow }` | When set, `drawWorld` projects from it instead of the follow camera (`put()` uses `camH` and `tsz = TS × zoom`). Set by `Cine.late`. |
| `R.grade = { sat, keepRed, invert, bright }` | Per-glyph grade in `put()`. |
| `R.solid` | Extrude actor layers (hero, proxies, chunks): `solidPut` draws slices from each layer down to the one beneath it (at most 0.3 tiles, or `L.th`), the same rule as `tools/glyph3d`. On while `w > 0.05`. |
| `R.heroPose` | `{ dx, dy, dz, rot, sq, parts, ghosts, trailPart, look }`: the hero is drawn with it instead of the lunge. |
| `R.proxies` | Stand-in actors: `{ id, g, col, x, y, boss, pose, white, gone }`, drawn like monsters with no health pips. |
| `R.cineProj` | A projectile glyph `{ g, col, x, y, z, rot, glow, s, vx, vy }` with a short trail. |
| `R.hideItems` | Tile index → true: loot not drawn. |
| `R.cineChest` | `{ x, y, open, alpha, lx, ly }`: a gilded chest on film, its lid lifted by `open` (0..1) off a core of gold light. |
| `R.hole` | `{ x, y }` (the `hole` cue): the hero on this tile is cut at floor level (`o.clip`). |
| `R.cinematic` | True while anything plays (the idle zoom creep waits). |
| `R.hideMons` | Monster → true: not drawn, its `rx/ry` held where it is (the grapple drag films a stand-in). |
| `R.floatDelay` | Seconds (world time): new floating numbers wait this long (the grapple's damage waits for the filmed blow). |
| `R.rope` | `{ x1, y1, z1, x2, y2, z2, col, sag }`: a beaded line drawn in the world (the grapple's rope). |
| `R.onLevelStart` | Called on a new level's camera snap. |
| `R.burst(x, y, g, col, n, body)`, `R.slain` | Unfilmed kills (`killMon` when the kill cam passes). Every player shot (`R.shot`: arrows, knives, bolts, oil) registers where and when it lands; a burst inside that spot waits until the shot arrives, and with `body = { id, rx, ry, boss }` the dead monster stays drawn where it stood (in `R.slain`, blinking white on the hit) until then. Without this, logic removes the foe the moment the shot is fired. |
| `R.addPart(q)`, `R.clearShots(glyph)` | Particles: `x, y, z, vx, vy, vz, life, max, grav, g, col, scale` plus `rot, spin, glow, th` (extruded), `fadeT`, `alpha`, `grow`, `bounce`, `floor`, `splat` (chance of a floor decal on first landing), `gib = true` (keep its colour). |
| `R.addDecal(x, y, g, col, s, r)` | Floor splat that fades over 40 turns. Cleared on a new map. |
| `drawStack(lay, x, y, z0, b, o)` | `o.pose`, `o.solid`, `o.only = part`, `o.look`, `o.clip` (layers fade out below this height), plus the old options. |

`gibs.lua`: `Gibs.burst(R, actor, { style, dx, dy, power, rng, prewarm })`, `Gibs.lines(R, x, y, rng)`, `Gibs.flames(R, x, y, rng)`, `Gibs.heave(R, x, y, { dx, dy, soil, power, rng })` and `Gibs.slam(R, x, y, { soil, rng })` (the ground coming up under a dragged foe; `Gibs.soil(tile, biome)` picks its palette). Use the director's own RNG, never the game's, so seeded runs stay reproducible.

---

## 7. Recipe: a new cinematic

1. **Write it** in `anims.lua` (template):

```lua
function A.levelup()
  return {
    name = "Level up", pre = 0, post = 1.4, unlock = 0.9, skipTo = 0.9, hud = "hold",
    cam = {
      { t = 0, w = 0, focus = "hero", zoom = 1, tilt = 1, sway = 1 },
      { t = 0.35, w = 1, zoom = 2.2, h = 7, ease = "outCubic" },
      { t = 0.9, w = 1, zoom = 2.35 },
      { t = 1.4, w = 0, ease = "inOutCubic" },
    },
    time = { { 0, 1 }, { 0.3, 0.4, "outQuad" }, { 0.9, 0.4 }, { 1.2, 1, "inQuad" } },
    grade = { { t = 0 }, { t = 0.3, glow = 1.6, vig = 0.3, ease = "outQuad" }, { t = 1.4, ease = "inOutQuad" } },
    cues = { { t = 0.3, sfx = "level" }, { t = 0.32, flash = { 1, 0.9, 0.5, 0.35, 0.2 } } },
  }
end
A.sequences.levelup = A.levelup
```

2. **Trigger it** from where the game event is surfaced (a `Game.fx` hook wired in `main.lua`, or `R.onLevelStart`), with `Cine.play("levelup")`. Never call it from inside game logic directly. Logic stays decoupled through `Game.fx`.
3. **Preview it** with stills at chosen cine times (no gameplay needed):

```bash
GD_TEST=5 GD_CINE=levelup GD_KCTIMES="0.1,0.4,0.9,1.3" xvfb-run -a -s "-screen 0 1280x720x24" love .
# -> kc01.png.. in the save folder (~/.local/share/love/glyphdelve); stdout prints "KC n <name> ..." per still
```

Kill cams: `GD_TEST=5 GD_KILLCAM=executioner|vertigo|impact|any GD_GEAR=<weapon> GD_KCACT=melee|fire|throw|oil GD_KCMON=<monster> GD_HERO=<hero>` (add `GD_LEVEL`/`GD_DEPTH` for other biomes). `GD_INTRO=1` turns the level intro back on in test runs. Stills are captured one frame after the printed time (the bot runs before `Cine.update`), and software rendering under xvfb runs at roughly 20 fps, so very short moments (2 to 4 frame flashes) may fall between stills.

4. **Check it**: `GD_LOGIC=1 love .` (`Cine.selfCheck` validates every strike × style and the registered sequences: add asserts for a new sequence there), and a normal `GD_TEST=<seed>` bot run.
5. **Document it** in this file (and the gameplay doc if players see it).

### Pitfalls

- A sequence must end with time scale 1 and camera `w = 0`, or play stays slowed or zoomed until the next sequence.
- `unlock` must come before `post`; input stays held until `unlock`.
- Poses and cue times run on real seconds. Particles, gibs and monsters run on world time, so a 0.1 time scale makes a 1-second gib flight take 10 real seconds.
- Don't mutate `G` from a cue. If the game needs something to happen, it happens in game logic before the cinematic, and the cinematic only hides and reveals it (`R.hideItems`, proxies).
- Low cameras (`h` under 4) make tall walls fill the screen in corridors; high zoom with roll needs the culling margin `drawWorld` already adds.
- Glyphs must exist in the atlas (ASCII, `D.G` custom glyphs, or a `GL.glyphs` stacked-glyph key such as `"cjk:●"`). New CJK glyphs need `tools/subset_fonts.py`.

---

## 8. The stage: 3D sequences (`stage.lua`)

The play view only ever looks down at the ground (`put()` scales each glyph by `camH / (camH - z)`), so it cannot show a horizon, a sky or a figure standing up. The **stage** is a second, real 3D view for sequences that need one. It draws the same designs from `glyphs.lua` the way `tools/glyph3d` does for the films:

- **Space:** x = tile x, z = tile y, y = up, in tiles. The camera orbits a target: `pol` 0 looks straight down, about 1.4 looks across the ground; `az` 0 looks north from the south. Squarer screens than 16:9 keep the 16:9 width of view (taller, never narrower).
- **Terrain** stays flat glyph layers at their heights; solid stacks (trees) and `rock`/`bush` are extruded down in 0.016-tile slices so they read as blocks from the side.
- **Actors** stand up: the top-down design is already a front view (screen-down is lower on the body, height `z` becomes lift ×0.95), each later layer sits 0.018 nearer the camera like glued paper, a pale paper backing (the glyph cut wider, SDF threshold 0.38) sits behind each piece, a soft round shadow lies at the feet. Figures always face the camera and flip like paper (`faceT` +1/-1, eased; snapped on a cut).
- **Back view:** when an actor looks at a point mostly away from the camera (`lookAt`: the look direction more than 0.75 into the screen), it turns its back (`backT`, eased as `back`): the same paper flip through edge-on, but past halfway the stack is glued in **reverse order**, so legs, body and cloak cover the chest, collar, belt and the gear held in front. The head keeps one rule: it stays in front of the reversed body (or the torso's top stroke would cover it), reversed within itself, and its face disc (the top `●`) takes the colour of the hair or helmet above it, whose own piece is dropped, so the back of the head shows. `GD_BACKMODE=reverse` reverses the whole stack with no head rule, for comparison. In the ending the heroes turn their backs to watch the sunrise.
- **Turnaround** (an art review, not used in play): `GD_TEST=5 GD_CINE=turnaround GD_KCTIMES="1.5,4,6.5,9"`: the five heroes standing in a row turn together every 2.5 s (left, away to the left, right, away to the right).
- **Crisp edges:** glyphs come from a signed-distance-field atlas, `fonts/glyphs-sdf.png`, made by `tools/export_sdf.py` (pillow, numpy, scipy). The shader thresholds it with `fwidth`, so edges stay smooth at any distance. **Re-run `python3 tools/export_sdf.py` after `tools/export_glyphs.py` adds a glyph**: the self-test fails on a stale atlas.
- **Light:** colours are lit in linear space (ambient + up to 8 point lights, falloff `(1 - d/r)^2`), outside a sight radius things go to black; glow layers add their own light. A bright-pass bloom at quarter size, then back to display gamma. Rendered at most 1920 px wide with 4× MSAA where available.
- **Needs GLSL 3** (`#pragma language glsl3`, for `fwidth`): `Stage.supported()`. Sequences with a stage simply do not play without it (`Cine.play` returns false).

### Writing a stage sequence

A sequence with a `stage` table plays on the stage. The usual fields still apply: `grade.bright` fades it, `skipTo`, `unlock`, `post`, `cues` (sounds), `Cine.draw` overlays. `cam` only needs `{ { t = 0, w = 0 } }` (the 2D rig is not drawn). The director calls `Stage.open(seq.stage, G)` before it starts, `Stage.update(run.t, dt)` every frame, and `Stage.close()` at the end, unless `stage.hold` keeps the last frame up (the ending does, behind the victory screen; `Cine.reset` closes it).

```lua
stage = {
  set = "campfire", length = 44, hold = true,
  shots = {   -- a slow move from framing a to b, cut at the next shot's t; ease = true eases it
    { t = 0, a = { tg = { "fire", 0, 1.5, -1.2 }, c = { 1.24, 0.05, 9.4 } }, b = { ... } },
    { t = 6, rel = true, a = { tg = { "winner" }, c = { 1.3, 0.3, 2.9 } }, b = { ... } },
  },          -- tg = { "fire" | "rat" | "winner" | "s1".."s5" (seats west to east) | hero id, dx, height, dz }:
              -- the look-at point; c = { polar, azimuth, distance }; rel: azimuth measured from the target's seat
  beats = { { 6.4, 10.9 }, ... },   -- when the winner talks (to each listener in turn); the others nod along
  turn = 28.6,                      -- everyone turns, one after another, to watch the sunrise
  sun = { { 0, -0.09 }, { 34, 0.0 }, { 44, 0.07 } },   -- the sun's height (sine of its elevation)
}
```

A **set** (`Stage.sets.<name>(spec, G)` in `stage.lua`) builds the world (a small tile map for the ground, actors, lights) and returns `update(t, dt)`, which poses everything for cine time `t`. Building blocks: `buildTerrain(map, cx, cy, radius)`, `newActor(layers, x, y, { face, phase, scale, shadow })` (fields `px, py, faceT, backT, lift, tilt, scale, visible`; `lookAt(x, y)` sets both facings, `ease(dt)` turns toward them, `snap()` on a cut; `setLayers` to swap the design), `heroLayers(p)` (a hero with their gear via `R.heroStack`, legs and trousers folded away for sitting, and a long skirt or robe tucked up to `SEAT_TUCK` so long-bodied figures sit level with the others), `set.lights = { { x, h, y, radius, r, g, b } }`, `set.ambient`, `set.sun`, `set.sunK` (1 = day light, 0 = dusk: the sky's palette, the stars), `Stage.camera(target, pol, az, dist, fov)`. Glyphs a set adds of its own go in `Stage.PROPS` so the self-test checks them.

### The ending (`A.ending`, set `campfire`)

The five heroes sit on logs in a wide arc round a campfire on a hilltop at the forest's edge (`SEAT_R` 2.9 tiles from the fire, seats at -80, -40, 0, 40 and 80 degrees, `SEAT_A`), with a rat roasting on a spit over the flames. The hero you played sits in the middle, across the fire from the camera, wears what they finished with, and is the **only one who talks**: the others carry their usual kit, turn to the winner and nod along (two quick dips now and then, each on their own rhythm), while the winner turns to each listener in turn. The rat is the codex rat browned by the fire, glued on both faces and turning about the spit in real 3D (`rat.phi`), and light, see-through smoke (the stage shader's soft mode 4, alpha in `Extra.w`) rises off it, drifting toward the dawn; the spit is two forked sticks (`丫`) and a rod of face-on beads that reads from any angle. 44 s in eight shots: wide on the camp in the dark under the stars (0 s), the winner talking (6 s), over the winner's shoulder at the two listeners to the east (11.5 s), close on the rat on the spit (15.5 s), the winner from the other side (20 s), the two listeners to the west (24 s), then at `turn` (28.6 s) they all turn, one after another and the winner last, to watch the sunrise: the sky pales, the stars fade and the sun clears the ridges at about 34 s (28 s shot, from behind them), and a crane out into the dawn (35 s). A small `‥` mark bubbles beside the winner's head while they talk. Fades up from black over 1.5 s; the music switches to the forest theme; HUD, edge tint and touch controls are hidden. `Cine.selfCheck` asserts the stage is held, shots and beats sit inside the film, beats name no speaker (only the winner talks), the turn comes after the talk, it opens in the dark, the sun only climbs and ends above the horizon, and the SDF atlas is current.

Test: `GD_TEST=5 GD_WIN=1 GD_KCTIMES="2,8,13,17.5,22,26,29.5,32,37,43" xvfb-run -a -s "-screen 0 1280x720x24" love .` wins the run at once (stills through the ending, then `kcover.png`, the victory screen over the last shot). `GD_WIN=skip` presses a key 1 s in. Add `GD_REC=1 GD_KCTIMES=99` to save every frame at a fixed 1/30 s for a video. `GD_CINE=ending` plays it without winning.

The same scene can be rendered offline as a film with the three.js toolkit: `tools/glyph3d/campfire_scene.js`.

