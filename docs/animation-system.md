# Animation System (Cinematics)

GLYPHDELVE has **one animation engine** for everything that takes the camera away from plain play: the level intro, the kill cams, and any future cinematic (boss intros, death cams, level-up flourishes, stair transitions). This document is the full reference for using and extending it.

| File | Role |
| :--- | :--- |
| [`cine.lua`](../cine.lua) | **The director.** Starts and runs one sequence at a time: evaluates its tracks, fires its cues, drives the camera rig, world time scale, colour grade, hero pose, stand-in actors and screen overlays, and handles input (hold, skip). |
| [`anims.lua`](../anims.lua) | **The data.** Easing curves, hero pose clips, weapon strikes, the three kill-cam styles, the level intro, and the `A.sequences` registry. New cinematics are written here. |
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
-- draw: R.begin -> R.drawWorld (uses R.rig) -> HUD (unless Cine.hudHidden()) -> R.finish -> Cine.draw() (overlays)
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
| Kill cams | `killMon` in `game.lua` calls `Game.fx.kill(ev)` = `Cine.onKill(ev)`. It returns `true` when it claims the kill (then the usual burst is skipped). Rules: critical (First Strike / Sneak) or boss kills roll `Cine.chance` (0.10); oil-flask kills roll `Cine.oilChance` (0.5); other kills never trigger. Kills in the same turn (a cleave) join the same cam. The cam starts on the next `Cine.update`, after the turn has fully resolved; if the hero died that turn it is dropped and plain bursts play. |

| Death cams | `hurtPlayer` in `game.lua` calls `Game.fx.die(ev)` = `Cine.onDeath(ev)` when the hero's hp reaches 0 (`ev.dx, dy` point away from the attacker; 0, 0 for poison, hunger, lava or a trap). Always claimed (100%, even with Kill cam off); starts on the next `Cine.update`, ending any kill cam and bursting kills pending that turn. `main.lua` holds the end screen while `Cine.blocking()`. See 5.1. |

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
| `Cine.reset()` | Drop everything (new run, back to title). |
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

- **Strikes** (`A.strike`, chosen by `A.strikeFor(ev)`): `slash` (sword, dagger), `chop` (axe, mace), `thrust` (spear), `punch` (no weapon), `arrow` (bow), `bolt` (wand), `knife` (thrown dagger), `flask` (oil). A strike names its pose clip and, for ranged weapons, a projectile `proj = { g, col, s, glow, spin, arc }` that flies from the hand at `seq.launch` to the victim at 0 (the camera can `focus = "proj"`).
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
| `R.hole` | `{ x, y }` (the `hole` cue): the hero on this tile is cut at floor level (`o.clip`). |
| `R.cinematic` | True while anything plays (the idle zoom creep waits). |
| `R.onLevelStart` | Called on a new level's camera snap. |
| `R.burst(x, y, g, col, n, body)`, `R.slain` | Unfilmed kills (`killMon` when the kill cam passes). Every player shot (`R.shot`: arrows, knives, bolts, oil) registers where and when it lands; a burst inside that spot waits until the shot arrives, and with `body = { id, rx, ry, boss }` the dead monster stays drawn where it stood (in `R.slain`, blinking white on the hit) until then. Without this, logic removes the foe the moment the shot is fired. |
| `R.addPart(q)`, `R.clearShots(glyph)` | Particles: `x, y, z, vx, vy, vz, life, max, grav, g, col, scale` plus `rot, spin, glow, th` (extruded), `fadeT`, `alpha`, `grow`, `bounce`, `floor`, `splat` (chance of a floor decal on first landing), `gib = true` (keep its colour). |
| `R.addDecal(x, y, g, col, s, r)` | Floor splat that fades over 40 turns. Cleared on a new map. |
| `drawStack(lay, x, y, z0, b, o)` | `o.pose`, `o.solid`, `o.only = part`, `o.look`, `o.clip` (layers fade out below this height), plus the old options. |

`gibs.lua`: `Gibs.burst(R, actor, { style, dx, dy, power, rng, prewarm })`, `Gibs.lines(R, x, y, rng)`, `Gibs.flames(R, x, y, rng)`. Use the director's own RNG, never the game's, so seeded runs stay reproducible.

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
