# Technical & Developer Guide

This document provides technical reference material for developers working on **GLYPHDELVE**, covering the codebase architecture, rendering pipeline, sensor FFI, save system, testing modes, and local/CI build workflows.

---

## 1. Architecture & Module Map

GLYPHDELVE is written in Lua for **LÖVE 11.5** (LuaJIT 2.1). It uses zero external Lua libraries; every subsystem is self-contained in the root directory:

```mermaid
flowchart TD
    Main["main.lua<br/>App States, Menus, Save I/O, Input Routing"]
    Conf["conf.lua<br/>LÖVE Window & Module Config"]
    Game["game.lua<br/>Turn Loop, Combat, AI, FOV, Lighting, Clock"]
    Gen["gen.lua<br/>Procedural Level Generators & BFS Pathing"]
    Data["data.lua<br/>Palette, Custom 8x8 Glyphs, Items, Monsters, Biomes, Legacy"]
    Render["render.lua<br/>Glyph Atlas, 3D Projection, Z-Buckets, Bloom Shader, HUD"]
    Tilt["tilt.lua<br/>LuaJIT FFI -> SDL2 phone sensor / controller gyro"]
    Touch["touch.lua<br/>On-Screen D-Pad, Action Buttons, Tap-to-Walk"]
    Pad["pad.lua<br/>Gamepad Stick/D-Pad Polling & Button Mapping"]
    Sfx["sfx.lua<br/>Procedural PCM Sound Effects & Ambient Drone"]
    Selftest["selftest.lua<br/>Headless Logic & Win-Path Smoke Test"]

    Main --> Game
    Main --> Render
    Main --> Sfx
    Main --> Touch
    Main --> Pad
    Main --> Tilt
    Main -.->|"GD_LOGIC=1"| Selftest
    Game --> Data
    Game --> Gen
    Gen --> Data
    Render --> Data
    Render --> Gen
    Render --> Game
    Render --> Tilt
    Touch --> Render
    Touch --> Data
```

| File | Responsibility |
| :--- | :--- |
| [`conf.lua`](../conf.lua) | Configures LÖVE identity (`glyphdelve`), window defaults (`1280x720`, min `640x360`, resizable, vsync), mobile fullscreen, and disables unused `physics`/`video` modules. |
| [`data.lua`](../data.lua) | Pure data definitions: color palette (`D.C`), custom 8x8 glyph bitmaps (`D.custom` at byte codes `128..140`), items (`D.items`), weighted loot table (`D.loot`), monsters (`D.monsters`), depth/biome table (`D.depths`), lore strings (`D.lore`), and Legacy upgrades (`D.legacy`). |
| [`gen.lua`](../gen.lua) | Generates `64x44` maps (`Gen.make(depth)`). Implements room/corridor builders (`genRooms`), cellular automata (`genForest`, `genCave`), the elliptical boss arena (`genVault`), BFS distance fields (`Gen.bfs`), largest-component pruning (`keepLargest`), and feature placement. |
| [`game.lua`](../game.lua) | Holds the active run state `G`. Implements recursive shadowcasting FOV, point-light accumulation, day/night clock, monster spawning and AI, melee/ranged combat, item usage, interactive tiles (shrines, pedlars, chests, traps, coffins), and the HUD `Game.nearby()` scanner. Decoupled from rendering/UI via callback tables `Game.fx` and `Game.ui`. |
| [`render.lua`](../render.lua) | Builds a binarized `16x16` glyph texture atlas from `font.ttf` (`Press Start 2P`) + `D.custom`. Projects 3D world glyphs into 80 Z-ordered buckets, populates `SpriteBatch`es, runs a 2-pass Gaussian blur shader for glowing glyphs, draws the daytime radial dark pool, and renders the HUD. |
| [`main.lua`](../main.lua) | Entry point (`love.load`, `love.update`, `love.draw`, input callbacks). Manages top-level state (`"title"`, `"play"`, `"over"`), overlay menus (`Bag`, `Legacy`, `Codex`, `Settings`, `Paused`, `Shrine`, `Pedlar`), save file serialization (`save.lua`), and automated test harnesses (`GD_LOGIC`, `GD_TEST`). |
| [`touch.lua`](../touch.lua) | Builds and renders responsive on-screen touch controls (8-way D-pad with center `WAIT`, context-sensitive action buttons, bottom-center opacity pill, and tap-and-hold world walking). |
| [`pad.lua`](../pad.lua) | Polls connected SDL gamepads for 8-way left-stick/D-pad movement and handles button presses, auto-hiding touch controls when active. |
| [`tilt.lua`](../tilt.lua) | Uses LuaJIT `ffi` to call SDL2's sensor API (`SDL_NumSensors`, `SDL_SensorOpen`, `SDL_SensorGetData`) directly, reading Android's hardware gravity sensor (`type 9`) or accelerometer (`type 1`) and rotating axes to match `love.window.getDisplayOrientation()`. A connected controller with motion sensors (wired or wireless) takes over: `SDL_GameControllerGetSensorData` gyro + accelerometer, fused into a gravity direction (see design-decisions 2.1b). `Tilt.hints()` (from `conf.lua`) enables SDL's HIDAPI Steam/PS/Switch drivers before the joystick system starts. |
| [`sfx.lua`](../sfx.lua) | Synthesizes 17 PCM sound effects, an 8-second looping ambient drone, and five bird calls at startup into static LÖVE audio sources; `S.update` mixes the ambience per scene (forest birds, sea distance, drone) and crossfades the streamed music tracks in `music/` (`S.setMusic`); `S.setVolumes` applies the Master / Music / Sound FX settings. |
| [`selftest.lua`](../selftest.lua) | Headless verification suite invoked via `GD_LOGIC=1 love .`. |
| [`cine.lua`](../cine.lua) | Cinematic director (the kill cam): trigger roll, camera rig blending, world time scale, colour grade, poses, overlays (letterbox, vignette, flashes, lens splats, damage stamp), skipping. Never writes game state. |
| [`anims.lua`](../anims.lua) | Cinematic data: easing, hero pose clips, one strike per weapon type and the three kill-cam styles, composed by `A.compose(strike, style)`. |
| [`gibs.lua`](../gibs.lua) | Kill-cam gibs: the victim's own layers as thick spinning chunks, red glyph debris that leaves floor splats, blood mist, speed lines, flask flames. |

---

## 2. 3D Glyph Rendering Pipeline (`render.lua`)

### 2.1 High-Resolution Vector Glyph Atlas & Direct Backbuffer Rendering
At startup (`R.load()`):
1. Loads the vector monospace font subset `fonts/glyphs-mono.ttf` (**DejaVu Sans Mono Bold**, `21px` in `24x24` cells with `30px` pitch) and the stacked-glyph vector font subsets `fonts/glyphs-cjk.otf` (**Noto Sans CJK JP Bold**, `64px` em size in `80x80` cells) and `fonts/glyphs-sym.ttf` (**DejaVu Sans Bold**, `64px` em size) with smooth `linear` filtering.
2. Renders printable ASCII characters (`33..126`), custom 8x8 bitmaps (`D.custom[128..141]`, scaled 3x to `24x24`), and all 91 stacked-glyph characters (`GL.glyphs`) onto a single `1080x800` texture atlas while preserving smooth vector anti-aliasing.
3. Scans the inked bounding box (`alpha > 0.05`) of every stacked glyph to compute its exact ink center `(ox, oy)` and **tight-crops its `Quad`** (`+1px` border) so the GPU never rasterizes empty transparent padding around overlapping layers and drop shadows.
4. Initializes three streaming `SpriteBatch`es:
   - `batch` (capacity 40,000) for world glyphs, drop shadows, & knockout outlines
   - `glowBatch` (capacity 2,000) for bloom sources
   - `hudBatch` (capacity 3,000) for UI & menu text, on a second atlas (below)
5. During `R.begin()`, `love.graphics.scale(R.view.s, R.view.s)` scales logical game coordinates (at least `640x360`, expanding to match any aspect ratio) directly to the native window backbuffer (`640x360` up to `3840x2160`), while keeping the bloom buffers (`glowA`, `glowB`) at fixed half-logical resolution (`~320x180`) for constant-cost shader performance. `R.beginUI()` then switches to UI space for the rest of the frame (2.1.1), and `R.finish()` ends it.

`buildAtlas` makes the atlas twice: the world atlas above, and a **UI atlas** with the same glyphs at 48 px per text cell (the font at 60 px, an advance of 6 of the cell's 8 units, in 80 px cells), with mipmaps. UI text therefore stays crisp at a phone's larger UI scale and reads as words rather than spaced-out letters; the world's glyphs are unchanged. `R.text`, `R.icon` and `R.screenText` draw from it.

### 2.1.1 UI Space: Readable Text on Every Screen
The HUD, menus, title and end screens are laid out in **UI units** (`R.ui`), not canvas px. A text cell is 8x8 units and a line 12. `R.fit()` sets:
- `R.ui.s`, window units per UI unit: the world scale `R.view.s`, but **never less than `UI_MIN_DP` (1.5) dp**, times the player's **Text size** setting (`R.uiScale`, 80% to 150%, saved as `uiScale`). Text size never squeezes the UI space below `UI_MIN_W x UI_MIN_H` (360x180), so the largest sizes are limited on small screens.
- `R.ui.W`, `R.ui.H` (the UI space's size), `R.ui.m` (the screen-edge margin, which keeps its desktop size in dp), and `R.ui.safe` (camera cutouts). `R.uiArea()` gives the area inside the margins. The touch controls are an **overlay**: they draw over the UI and never move it, so a layout depends only on the screen, never on whether touch controls are showing.

On a desktop window a UI unit is a canvas px, so nothing moves. On a phone the world still shrinks to fit the screen (a folded Galaxy Fold's canvas is about 920x360 at under 1 dp per px) but text keeps a readable physical size (capitals about 10 dp tall), so the UI space is smaller (about 590x230 on the folded Fold) and every layout flows into it:
- **HUD** (`R.drawHud`): edge-anchored. The message wraps beside the minimap (or below it when the gap is narrow); the stat stack shows as many rows as fit under the minimap, dropping relics, then charms, first (`statRows`, `fitRows`); the nearby list shows as many as fit under the top-right block. The minimap keeps the world's scale (two canvas px per tile), not the text's. The stacks sit in the bottom corners (the touch controls draw over them); nearby names are cut short rather than run into the stat stack, and the area name lifts over a stack it would cross.
- **Menus** (`menuLayout` in `main.lua`): one function gives the geometry that drawing, taps and the portrait card share. The list is centred, the portrait card to its left (smaller when the screen is narrow), and the rows, wrapped description and footer take the height there is (the footer goes first, then the description shortens, then the hero stats). The card never reaches the description, a short menu keeps its description close, the label column drops the glyph gutter in menus without glyphs, slider bars tighten in a narrow list, and the hero stats may run past the list to the screen margin. Long labels and values are clipped (`R.clip`), the list scrolls with `...` above and below, and a menu covers the HUD.
- **Title** (`titleLayout`): the logo takes the height left over by the tagline and two columns (the menu; embers, best scores and the build).
- **End screen** (`drawOver`): centred, with a smaller headline on short screens.

Window units are dp on Android and iOS (LÖVE is always high-dpi there) and about a dp per px on a desktop monitor; `R.DP` is window units per dp. To see a phone on desktop: `GD_WIN=2316x904 GD_DP=2.625 GD_MOBILE=1` (a folded Fold at full resolution) or `GD_WIN=2176x1812 GD_DP=2.25 GD_MOBILE=1` (unfolded).

### 2.2 Perspective Projection & Z-Bucketing
Every world glyph is submitted through:
```lua
put(ch, wx, wy, z, col, b, scale, alpha, glow)
```
- **Camera Height**: `CAMH = 9` tiles above the ground plane (`z = 0`).
- **Tile Pitch**: `TS = 20` canvas pixels per tile at `z = 0`.
- **Perspective Factor**:
  $$d = \text{CAMH} - z, \qquad k = \frac{\text{CAMH}}{d}$$
- **Screen Coordinates**:
  $$s_x = \frac{W}{2} + \left((w_x - \text{cam}_x) \cdot k - \text{lean}_x \cdot (k - 1)\right) \cdot \text{TS}$$
  $$s_y = \frac{H}{2} + \left((w_y - \text{cam}_y) \cdot k - \text{lean}_y \cdot (k - 1)\right) \cdot \text{TS}$$
- **Depth Sorting**: Glyphs are bucketed into `NB = 80` height slices (`bi = floor((z + 4) * 6) + 1`, covering `z` from `-4.0` to `+9.3`) with `STRIDE = 9` values per entry, then flushed back-to-front into `batch` and `glowBatch`.

### 2.3 Knockout Outlines & Dual-Pass Bloom
When a glyph has `glow > 0`:
1. Eight black copies of the glyph (`RING`) are added to `batch` behind the main glyph at offset `o = max(1, s * 0.6)` pixels.
2. The glyph is added to `glowBatch` at half resolution (`GS = 0.5`).
3. `drawGlow()` renders `glowBatch` into `glowA` (`W/2 x H/2`) and runs two separable horizontal/vertical passes of the 5-tap Gaussian blur shader (`BLUR_SRC`) across step radii `1.0` and `2.5`, then additively blends the result back onto the main canvas.

### 2.4 Codex & Bag Portraits
The codex and the bag show the selected entry as a large **papercraft** portrait in the space left of the list ([`portrait.lua`](../portrait.lua)). Each layer of the stacked design is drawn as a cut-paper piece: a soft shadow cast on the layers below (further for higher pieces), a pale cut edge, a matte fibrous texture, on a dark card. Undiscovered codex entries show as a dark silhouette.
- Drawn **after** `R.finish()` at the screen's real resolution, not into the 640x360 game canvas, so the detail survives.
- Rendered on demand when a row is selected (one blur pair per layer; ~0.1 s on a software renderer, much less on a GPU) and kept in a 4-entry cache. The glyph fonts are loaded at 256 px the first time a portrait is needed.
- Same camera as play, seen from 4 tiles off-centre so the layers fan out. Only drawn in the stacked glyph style.
- **Tilts with the phone**: each paper piece is kept as its own cropped canvas, so every frame the card is re-composed with the pieces sliding by height (`PARALLAX`) and drawn through an 8x8 mesh that turns it in 3D (up to `MAX_TURN`, 14 degrees). It follows the same smoothed tilt as the world (`R.tiltNorm()`), so the Tilt setting scales it and 0 turns it off. `GD_TILT=sweep` circles the tilt for testing.

### 2.5 Title Screen: Logo & Backdrop

The menu screen's logo ([`logo.lua`](../logo.lua)) is drawn live after `R.finish`, at full screen resolution, with no backdrop of its own. It is built the way the world is: the word **GLYPHDELVE** in `fonts/logo-stone.ttf` is printed nine times at rising heights, dark sides to a light top face, each layer scaled out from a camera below the word (the same `k = H / (H - z)` fan as the world). The top face (cap colour with a texture of small `石` and `∴` glyphs, clipped to the letters with a stencil) is drawn once per size into a canvas. The copper bars are squashed `■` glyphs in three layers with `◀` end caps, and each letter has a `●`/`・` rivet beneath it. The whole logo leans with phone tilt (`R.lean`) and the camera's idle sway. `Logo.draw(cx, topY, width)` takes UI coordinates; `main.lua` places it at most 440 UI units wide above the menu (smaller when the screen is short, see 2.1.1).

Behind it, `toTitle` builds level 1's first floor as before, then `startBackdrop` reveals the whole map and hides the hero (`G.backdrop`). `panBackdrop` glides the camera at `PAN_SPEED` (0.55 tiles/s) toward an open clearing 14-40 tiles away (chosen by how many walkable cells surround it), following the map's BFS distance field a few steps ahead with eased velocity, then picks the next clearing.

`fonts/logo-stone.ttf` is **Metamorphous** by Sorkin Type Co (SIL OFL 1.1), converted to TrueType and renamed "Glyphdelve Logo" because "Metamorphous" is a Reserved Font Name; see `fonts/LICENSE-Metamorphous.txt`.

### 2.5b Moving Light (shots and fire)

Torches and the hero's own light are game state (`G.light`, recomputed each turn). Things that fly or flare for a moment light the scene in `render.lua` alone, never in `G`:

- A particle (or the kill cam's `R.cineProj`) carrying `light = { r, p, c, flick, rise }` is a moving light: radius in tiles, power 0..1, colour, fire flicker 0..1, and fade-in seconds. It fades out with the particle's `fadeT`. The presets live in `R.LIGHT`: `bolt` / `boltHit` (blue), `flask`, `fire`, `fireball`, `fireHit` (warm).
- `drawWorld` gathers up to 12 lights a frame (`gatherLights`). `put()` brightens every glyph inside one with the torches' falloff and tints it toward the light's colour (glowing glyphs are left alone). A soft additive pool (`litPool`) lights the floor between the glyphs. Under a kill cam grade the pool dims rather than turning grey.
- `R.shot(x1, y1, x2, y2, g, col, kind)`: `kind = "bolt"` is the Mage's orb (`drawBolt`: white core, blue orb, halo, turning star; blue light; a spark trail; a burst of blue sparks and light where it lands; about 18 tiles/s), `"oil"` is the flask (arcs, spins, carries its lit wick, and the fire it sets waits until it lands), and `"fire"` is spat fire (the Cinder Imp and the Vault Warden). Game logic passes the kind as the last argument of `Game.fx.shot`.
- Every fire burst (`R.burst` with the flame glyph) lights its surroundings with one shared flickering light per blaze; `Gibs.flames` does the same in the oil kill cam. Bursts where a bolt or flask is about to land wait for it (`pending`), so a felled foe bursts when the bolt arrives.
- `R.lightPart(x, y, L, life, fadeT)` adds a light with no glyph (a flash).

### 2.6 Stacked-Glyph Art & Fonts
Designs live in [`tools/glyph_designs.py`](../tools/glyph_designs.py). After editing them:
```bash
python3 tools/export_glyphs.py   # regenerates glyphs.lua (and its GL.glyphs list)
python3 tools/subset_fonts.py    # only needed when a design uses a glyph not yet in fonts/
python3 tools/export_sdf.py      # the 3D stage's distance-field atlas (fonts/glyphs-sdf.png); needs pillow, numpy, scipy
```
`export_glyphs.py` also writes `GL.fit` (from [`tools/fit_designs.py`](../tools/fit_designs.py), needs pillow and numpy): for every hero, monster and item, a shift that centres its inked footprint on its square and a scale that keeps it within `CAP` (1.3) tiles at its play zoom. Bosses are only centred. `drawStack` applies it through `o.fit`; the 3D stage and portraits frame figures themselves and ignore it.
The self-test fails if `fonts/glyphs-sdf.png` no longer matches `GL.glyphs` (see [animation-system.md](animation-system.md), section 8).
`fonts/glyphs-cjk.otf` and `fonts/glyphs-sym.ttf` are subsets of **Noto Sans CJK JP Bold** and **DejaVu Sans Bold** holding only the glyphs in `GL.glyphs`. `subset_fonts.py` needs `fonttools` and the two source fonts (Debian/Ubuntu `fonts-noto-cjk` + `fonts-dejavu-core`, Arch `noto-fonts-cjk` + `ttf-dejavu`; or set `NOTO_CJK` / `DEJAVU` to their paths). Re-subsetting keeps the outlines of existing glyphs identical.

Sandy biomes (`Gen.sandy`: `desert`, `tomb`, `necropolis`, `sandcave`, `sunvault`) draw `<tile>_sand` designs from `GL.terrain` when one exists (lotus columns, sarcophagi, steles, ankh shrines, stone doors, sand drifts), the bronze `GL.torchSand` sconce, and walls whose tops carry painted hieroglyph panels.

---

### 2.6 3D Scenes & Films ([`tools/glyph3d/`](../tools/glyph3d/README.md))

A separate three.js toolkit renders the same designs in a real 3D scene: terrain stays flat in the stacked-glyph language while actors stand up as cut-paper figures drawn from a signed-distance-field glyph atlas. It builds interactive pages and frame-exact films from short scene scripts and is not part of the game build. See its README for the pipeline.

### 2.7 Cinematics: Level Intro & Kill Cam ([`cine.lua`](../cine.lua), [`anims.lua`](../anims.lua), [`gibs.lua`](../gibs.lua))

> Full reference and how-to for new cinematics: [`animation-system.md`](animation-system.md).

A critical kill (a First Strike / Sneak hit on an unaware foe, by melee, bow, wand or thrown dagger; `ev.sneak`) or a boss kill has a one-in-ten chance (`Cine.chance = 0.10`), and any oil-flask kill a one-in-two chance (`Cine.oilChance = 0.5`), to replay as a slow-motion close-up (Settings > Kill cam on/off, saved as `killcam`). Other kills never do: the hero winds up and strikes (or the camera rides the arrow, bolt, dagger or flask), the world freezes on the hit, the enemy bursts into its own layers and red gibs in bullet time, and the camera hands back to play. The full design is in the "Kill Cam & Cinematic System" plan.

**Pure presentation.** `killMon` resolves the kill as before and calls `Game.fx.kill(ev)` with a snapshot (monster, position, damage, weapon, attack kind, strike direction, loot already nearby). If the director claims it, the usual burst is skipped. The dead monster is drawn as a *proxy* (`R.proxies`) until the gib cue, loot it dropped is hidden (`R.hideItems`) until then, and nothing in `G` is touched. Under `GD_LOGIC` the hook is never wired.

**Two clocks.** `love.update` runs `Cine.update(dt)`, which returns the world dt (`dt * Cine.scale`), then `R.update(wdt, G, dt)` (particles, tweens, wind, monsters' movement on world time; camera follow, shake and tilt on real time), then `Cine.late()` blends the cinematic rig over the live camera. Camera, grade, overlays, poses and cue timing use real time, so the lens keeps moving when the world is frozen.

**Camera rig.** `R.rig = { x, y, h, zoom, lx, ly, roll, w, glow }` replaces the follow camera in `drawWorld`: `put()` projects with height `h` (was the constant `CAMH = 9`) and tile pitch `TS * zoom`, the lean is the off-axis eye (the angled papercraft view), and `roll` rotates the world batch around the screen centre (the HUD is untouched). The near-plane fade is relative to `h`. Culling widens when zoomed out or rolled. Each sequence blends from and back to the live camera with its `w` key.

**Solid actors.** While a cinematic is on, `R.solid` extrudes every actor layer down to the layer beneath it (at most 0.3 tiles): `solidPut` draws slices dark at the base and lighter toward the full-colour face, the same rule as `pushStack(..., solid)` in `tools/glyph3d/glyph3d.js`. The slice count follows how much side the camera can see (none straight overhead, up to 14 in a low angled close-up). Gib chunks are extruded too.

**Poses.** `playerStack` tags each layer (`part = body | weapon | wand | shield | bow`). `drawStack` takes a pose (`dx, dy, dz, rot, sq` for the body and a per-part turn around its pivot, the hand) plus `only = part` for the faint motion-trail ghosts of a swing.

**Grade.** `R.grade` (`sat`, `keepRed`, `invert`, `bright`) is applied per glyph in `put()`, so the drained-except-red bullet-time look and the inked impact frame cost no extra GPU pass; `R.begin` clears to a pale page while `invert` is on.

**Strikes x styles.** `A.strikeFor(ev)` maps the attack to a strike: `slash` (sword, dagger, scythe, whip), `chop` (axe, mace, maul, flail, warpick), `thrust` (spear, rapier), `punch` (no weapon), `arrow` (bow), `bolt` (wand), `knife` (thrown dagger), `flask` (oil). Each composes with all three styles, so every weapon type has three kill cams:

| Style | Camera | Impact |
| :--- | :--- | :--- |
| Executioner | Over the shoulder, low and angled; then a 60-degree orbit around the victim | Hitstop, white flash, `burst` gibs along the blow, drained grade with full red |
| Crimson Vertigo | Snap zoom onto the victim; dolly zoom (camera drops while the focal length compensates) with a slow roll; whip out | Red flash, `spiral` gibs, near-monochrome red grade |
| Impact Frame | Crash zoom to a flat overhead view | Inked (inverted) frames, speed lines, a freeze with the burst already open, the damage stamp, gibs flying up into the lens, lens splats |

Ranged strikes swap the wind-up for the camera riding the projectile (or, in Vertigo, waiting on the victim as it flies in). Random choices per play (orbit and roll side, gib seed, never the same style twice in a row) keep repeats fresh. Bosses get a longer freeze in Impact Frame and a "FELLED" line under the stamp.

**Input.** While a kill cam holds the turn (`Cine.blocking()`, until each style's `unlock` time), `Game.act/wait/fire/cast/throw` do nothing and a fresh key, tap or button skips: the gibs and loot happen at once and the camera eases back in 0.25 s. After `unlock`, a press both ends the blend and plays.

**One engine for every cinematic.** The level intro (each new level opens on a 9x close-up of the hero looking left, then right, then pulls back to the Zoom setting) is the sequence `A.intro()` in `anims.lua`, played by the same director: `R.update` calls `R.onLevelStart` when a new level's camera snaps, and `main.lua` answers with `Cine.play("intro")` (off in test runs unless `GD_INTRO=1`). The features it needed are general sequence options:

| Option | Meaning | Used by |
| :--- | :--- | :--- |
| `look = { {t, radians, ease}, ... }` | head-turn track for the hero (turns the layers above the waist about the figure's axis, in `drawStack`) | intro |
| `zoomAbs = true` | zoom keys are the real magnification, not scaled by the Zoom setting | intro |
| camera `tilt`, `sway` (0..1) | how much phone-tilt lean and idle drift survive under the cinematic camera (kill cams keep 25% tilt, no drift) | intro: both 1 |
| `skipTo = t` | a skip jumps to this time (the intro cuts to its pull-back) instead of the 0.25 s fade back | intro |
| `hud = "hold"` | the HUD returns as soon as the player can move (`unlock`), not when the sequence ends | intro |
| `pre = 0` | times run from the start instead of around an impact marker | intro |

The camera always blends from the live zoom in log space, so every hand-back reads as a steady dolly. `R.cinematic` is set while anything plays, and the idle zoom creep waits it out. `Cine.blocking()` holds the turn, pauses the area-name banner and makes a fresh press skip, for any sequence.

**Adding a cinematic.** Write a function in `anims.lua` returning `{ pre, post, unlock, cam = {...}, time = {...}, grade = {...}, cues = {...} }` plus any options above, register it in `A.sequences`, and call `Cine.play(name)`. A kill-cam style also takes `ws` (wind-up start, times relative to the impact at 0) and goes in `A.styles`. `Cine.selfCheck()` (run by the self-test) validates every strike x style.

## 3. Save System & Configuration (`save.lua`)

LÖVE writes save data to its platform-specific user data directory (`love.filesystem.getSaveDirectory()`):
- **Linux**: `~/.local/share/love/glyphdelve/save.lua`
- **Windows**: `%APPDATA%\LOVE\glyphdelve\save.lua`
- **Android**: `/data/data/com.jrufer.glyphdelve/files/save/glyphdelve/save.lua`

The file is a valid Lua chunk returning a table serialized by `ser()` in [`main.lua`](../main.lua):
```lua
return {
  ["embers"] = 42,
  ["legacy"] = { ["vigor"] = 2, ["armory"] = 1 },
  ["scores"] = { [1] = 1450, [2] = 620 },
  ["codex"] = { ["rat"] = true, ["dagger"] = true },
  ["fullscreen"] = false,
  ["sound"] = true,
  ["touchOpacity"] = 0.3,
  ["tiltStrength"] = 2.0,
  ["cameraZoom"] = 1.25,
  ["enemyContrast"] = 0.5,
  ["enemySaturation"] = 0.5,
  ["uiScale"] = 1.0,
}
```

---

## 4. Running & Testing Locally (Linux)

### 4.1 Running the Game on Linux
You can launch the game in three ways:
1. **Using the packaged Linux bundle** (no system-wide LÖVE installation required; uses the extracted LÖVE 11.5 AppImage runtime):
   ```bash
   ./build.sh
   tar -xzf dist/glyphdelve-linux.tar.gz -C /tmp
   /tmp/glyphdelve-linux/glyphdelve
   ```
2. **Directly from the cached LÖVE AppImage**:
   ```bash
   .cache/love-11.5-x86_64.AppImage .
   ```
3. **With a system-wide LÖVE 11.x installation** (`sudo pacman -S love` or `sudo apt install love`):
   ```bash
   love .
   ```

### 4.2 Environment Variable Test Hooks
The codebase includes several built-in environment variable hooks in [`main.lua`](../main.lua) and [`tilt.lua`](../tilt.lua) for automated testing and debugging:

| Variable | Effect | Example |
| :--- | :--- | :--- |
| `GD_LOGIC=1` | Runs [`selftest.lua`](../selftest.lua) headlessly and exits with `0` (pass) or `1` (fail). For both levels: verifies map connectivity across 48 generated floors per level, checks every monster of the level spawns, tests every item, exercises all interactive tiles (shrines, pedlars, chests, coffins, doors), simulates 1,500 turns per depth, and verifies that defeating each level's boss (Vault Warden, Hollow Pharaoh) and picking up its prize (Sunstone, Sun Disk) wins. | `GD_LOGIC=1 love .` |
| `GD_TEST=<seed>` | Seeds the RNG and starts an automated bot (`testDrive` in `main.lua`) that fights adjacent monsters, pathfinds toward the stairs via BFS, opens/closes the inventory, logs state, captures 9 screenshots (`shot1.png..shot9.png`) to the LÖVE save directory, and exits. | `GD_TEST=42 love .` |
| `GD_DEPTH=<1..8>` | Used with `GD_TEST`: immediately jumps to the specified depth (`1`–`8`) on startup. | `GD_TEST=1 GD_DEPTH=8 love .` |
| `GD_HOUR=<0..24>` | Used with `GD_TEST`: overrides `Game.START_HOUR` to test daytime (`8`), dusk (`18`), or night (`0`) lighting in outdoor biomes. | `GD_TEST=1 GD_HOUR=22 love .` |
| `GD_TITLE=1` | Used with `GD_TEST`: stays on the Title screen instead of auto-starting a run. | `GD_TEST=1 GD_TITLE=1 love .` |
| `GD_HERO=warrior\|mage\|amazon\|hook` | Used with `GD_TEST`: the hero for the run (default `warrior`). `GD_TITLE=heroes` shows the hero select instead (`GD_SEL` picks the row). `GD_MANA=<n>` sets the Mage's ready charges. | `GD_TEST=5 GD_HERO=mage love .` |
| `GD_LEVEL=<1..5>` | Used with `GD_TEST`: which level the run starts in (`1` the Thornwood, `2` the Isle of Sands, `3` Rimefrost, `4` the Glowcap Warrens, `5` the Cinder Forge). Combine with `GD_DEPTH`. | `GD_TEST=1 GD_LEVEL=2 GD_DEPTH=3 love .` |
| `GD_PEEK=1` / `GD_PEEK=start` | Used with `GD_TEST`: the bot stands still. `1` places the player a few tiles in front of the way down (the pyramid door on the island) or the boss; `start` stays at the start (on the island, by the beach). | `GD_TEST=5 GD_LEVEL=2 GD_PEEK=1 love .` |
| `GD_FRAMES=<n>` | Used with `GD_TEST`: captures `n` frames (every 4th, `frame001.png`...) and quits, for checking animation such as the surf. | `GD_TEST=5 GD_LEVEL=2 GD_PEEK=start GD_FRAMES=48 love .` |
| `GD_GUST=1` | Used with `GD_TEST`: on level 2's desert surface, start a long dust gust after 1 s instead of waiting for one. | `GD_TEST=5 GD_LEVEL=2 GD_PEEK=start GD_GUST=1 GD_FRAMES=75 love .` |
| `GD_INTRO=1` | Used with `GD_TEST`: play the level-intro close-up (test runs skip it by default). | `GD_TEST=3 GD_INTRO=1 GD_PEEK=start GD_FRAMES=45 love .` |
| `GD_TITLE=levels` | Like `GD_TITLE=1` but opens the level select (the step after the hero select) for `GD_HERO`. | `GD_TEST=1 GD_TITLE=levels GD_HERO=mage love .` |
| `GD_MENU=codex\|bag\|settings\|pause\|legacy\|legacy:<tab>\|feats\|character\|levelup` | Used with `GD_TEST`: opens that menu at the start (`GD_TALENT=id,id` takes talents first; `GD_LV=n` sets the level for `levelup`). `GD_SEL=<n>` picks the row; `GD_KNOWN=1` marks every codex entry discovered. | `GD_TEST=5 GD_MENU=codex GD_SEL=20 GD_KNOWN=1 love .` |
| `GD_THUNDER=1` | Used with `GD_TEST` (and `GD_PEEK=start`): six foes gather round at frame 30, a Thunder Stone is smashed at frame 40, and `thunder01.png`.. are saved every 3rd frame, then the game quits. | `GD_TEST=5 GD_PEEK=start GD_THUNDER=1 GD_HERO=monk GD_GEAR=knuckles love .` |
| `GD_LEVELUP=1` | Used with `GD_TEST`: earns a level at frame 40, reports when the talent cards come up after the cinematic, saves `levelup.png`, takes the first card and quits. | `GD_TEST=5 GD_LEVELUP=1 love .` |
| `GD_BALANCE=1` | Runs the balance model ([`tools/balance.lua`](../tools/balance.lua); source runs only) and quits. `GD_RUNS=n` journeys per build, `GD_HEROES=warrior,mage`, `GD_MODES=par,greedy`, `GD_CROWD=n` (n fights against three foes at once at depth 4 of each level), `GD_STONE=1` (with a Thunder Stone in hand). | `GD_BALANCE=1 GD_RUNS=12 love .` |
| `GD_SHOTS=<n>` | Used with `GD_TEST`: quit after `n` screenshots instead of 9 (`GD_SHOTS=1`: one still of the opening screen). | `GD_TEST=3 GD_MENU=settings GD_SHOTS=1 love .` |
| `GD_WIN=<W>x<H>` | Start with this window size. | `GD_WIN=1024x768 love .` |
| `GD_MOBILE=1` | Behave as on a phone: touch controls, phone menus (no Fullscreen or Resolution). | `GD_MOBILE=1 love .` |
| `GD_CHECK=1` | Prints `OVERLAP` for any two pieces of menu text that overlap and `OFFSCREEN` for menu text off the screen. | `GD_TEST=3 GD_MENU=codex GD_CHECK=1 love .` |
| `GD_SWEEP=1` | With `GD_CHECK` and an open menu (`GD_MENU`, `GD_TITLE=heroes\|levels`): one frame per case through densities (1 to 4), text sizes (80% to 150%) and the first rows, printing `CASE dp size row` before each, then quits. Run it at several `GD_WIN` shapes to check a layout everywhere. | `GD_WIN=1972x1248 GD_MOBILE=1 GD_TEST=3 GD_TITLE=heroes GD_CHECK=1 GD_SWEEP=1 love .` |
| `GD_DP=<density>` | Window units per dp: simulates a phone's screen density, so the UI space and touch controls take their phone sizes (2.1.1). With `GD_WIN` and `GD_MOBILE`, a phone screen at full resolution. | `GD_WIN=2316x904 GD_DP=2.625 GD_MOBILE=1 GD_TEST=3 GD_SHOTS=1 love .` |
| `GD_PORTRAIT=<name>` | Writes portrait PNGs to `portraits/` in the save folder and quits (no game). `player`, `mon:<id>`, `item:<id>`, `terrain:<id>` or `all`. `GD_PORTRAIT_STYLE=paper` for the papercraft look (as in the codex), `GD_PORTRAIT_VIEW=top\|angle`, `GD_PORTRAIT_SIZE=<px>` (default 1024), `GD_GEAR` for the hero's loadout. | `GD_PORTRAIT=all GD_PORTRAIT_STYLE=paper love .` |
| `GD_GEAR=<ids>` | Used with `GD_TEST`: equips the listed items at the start of the run (comma-separated, e.g. `axe,shield,bow`; `none` leaves the hands empty) so each loadout's look can be screenshotted. | `GD_TEST=1 GD_GEAR=spear,bow love .` |
| `GD_KILLCAM=<style>` | Used with `GD_TEST`: every kill plays a kill cam (`executioner`, `vertigo`, `impact` or `any`). Clears the area, puts a 1 HP foe (`GD_KCMON=<id>`, default `skel`) beside the hero (3 tiles away for ranged), strikes with `GD_KCACT=melee\|fire\|throw\|oil\|hook` (`hook` gives the hero a Grappling Hook and throws it), saves stills `kc01.png...` at fixed cine times (`GD_KCTIMES="-0.6,0.2,1.0"` to choose) and quits. Pick the weapon with `GD_GEAR` and the hero with `GD_HERO`. `GD_KCHP=<n>` gives the foe more health (to film a blow it survives), `GD_KCDIST=<n>` sets how far off a ranged target stands (the grapple drag). | `GD_TEST=5 GD_KILLCAM=impact GD_GEAR=mace love .` |
| `GD_NOCAM=<n>` | With `GD_KILLCAM`: the same strike without a kill cam; `n` frames of plain play, then quit (for checking a shot and its light). `GD_KCACT=wait` lets the foe act instead. | `GD_TEST=5 GD_KILLCAM=any GD_NOCAM=26 GD_HERO=mage GD_GEAR=wand GD_KCACT=fire love .` |
| `GD_DEATHCAM=<name>` | Used with `GD_TEST`: a foe deals the hero a fatal blow; stills through the death cam (`fallen`, `kneel`, `spin`) and of the end screen. | `GD_TEST=5 GD_DEATHCAM=spin love .` |
| `GD_WIN=1` | Used with `GD_TEST`: wins the run 40 frames in, so the ending plays (stills at `GD_KCTIMES`), then saves `kcover.png` (the victory screen over the ending's last shot) and quits. `GD_WIN=skip` presses a key during it. | `GD_TEST=5 GD_WIN=1 GD_KCTIMES="2,13,26" love .` |
| `GD_REC=1` | With `GD_KILLCAM` or `GD_DEATHCAM`: the clock steps at a fixed 1/30 s and every frame is saved (`rec0001.png`...) for a smooth 30 fps video. | `GD_TEST=5 GD_REC=1 GD_KCTIMES=99 GD_KILLCAM=impact love .` |
| `GD_CINE=<name>` | Used with `GD_TEST`: plays the registered sequence `A.sequences[name]` (e.g. `intro`) about a second into the run, saves stills `kc01.png...` at `GD_KCTIMES` and quits. | `GD_TEST=5 GD_CINE=intro GD_KCTIMES="0.2,1.0,2.2" love .` |
| `GD_CLIMB=1\|look` | Used with `GD_TEST`: `1` stands the hero on the way down and takes it (the climb-down cinematic, then the next floor's intro; stills at `GD_KCTIMES`). `look` stands two steps from it instead (to see the stone ring and ladder). | `GD_TEST=7 GD_DEPTH=2 GD_CLIMB=1 GD_KCTIMES="0.3,1.1,1.7" love .` |
| `GD_SCENE=aim\|poison\|shop\|door` | Used with `GD_TEST`, `GD_PEEK=start` and `GD_FRAMES`: stages one of the newer systems for stills. `aim`: three foes and an oil flask being aimed (the 4-square highlight); `poison`: a Poison Bomb among foes; `shop`: a Pedlar with `GD_GOLD` coins (default 70; prices you can't pay are red); `door`: the hero shuts the door they stand in at frame 40 (use a rooms depth). | `GD_TEST=3 GD_DEPTH=2 GD_PEEK=start GD_SCENE=door GD_FRAMES=7 love .` |
| `GD_TILT="<x>,<y>"` | Forces a fixed sensor tilt offset (`ox, oy`) on desktop to test or screenshot 3D tilt parallax without a physical accelerometer. | `GD_TILT="0.5,-0.3" love .` |

---

## 5. Building Packages & Android APK

### 5.1 Prerequisites
- **General**: `bash`, `git`, `curl`, `zip`, `unzip`, `squashfs-tools` (`unsquashfs`).
- **Android APK**:
  - **JDK 17** (detected automatically from `$JAVA_HOME`, `/usr/lib/jvm/java-17-openjdk`, or `~/.local/jdk17`).
  - **Android SDK** (detected automatically from `$ANDROID_SDK_ROOT`, `$ANDROID_HOME`, or `~/Android/Sdk`) with:
    - `platforms;android-34`
    - `build-tools;34.0.0` (or newer)
    - `ndk;25.2.9519653` (required by `love-android 11.5` native C++ build)

### 5.2 Build Scripts
- **Full Cross-Platform Build ([`./build.sh`](../build.sh))**:
  ```bash
  ./build.sh
  ```
  Produces in `dist/`:
  - `dist/glyphdelve.love` — Cross-platform LÖVE archive packing `./*.lua`, `font.ttf`, `FONT-LICENSE.txt` and `fonts/`.
  - `dist/glyphdelve-windows.zip` — Standalone Windows x64 executable (`love.exe` fused with `glyphdelve.love` + DLLs).
  - `dist/glyphdelve-linux.tar.gz` — Standalone Linux x86_64 bundle (extracted LÖVE 11.5 AppImage + launcher script).
  - `dist/glyphdelve-android.apk` — Signed Android release APK (`com.jrufer.glyphdelve`).
- **Fast Android-Only Rebuild ([`./android/build-apk.sh`](../android/build-apk.sh))**:
  ```bash
  ./android/build-apk.sh
  ```
  Repacks `dist/glyphdelve.love` if missing, unpacks loose assets into `.cache/love-android-11.5/app/src/embed/assets/` (required because `love-android 11.5`'s `embed` flavor loads loose assets rather than `game.love`), patches `gradle.properties` and `AndroidManifest.xml` for foldables, compiles `assembleEmbedNoRecordRelease`, signs with `apksigner`, and verifies that `assets/main.lua` is present in the APK.

### 5.3 Serving the APK to a Phone for Testing ([`./serve-apk.sh`](../serve-apk.sh))
```bash
./serve-apk.sh          # Serve existing dist/glyphdelve-android.apk
./serve-apk.sh --build  # Rebuild APK first, then serve
```
`serve-apk.sh` starts a local HTTP server on a free port and exposes it simultaneously via:
1. **Tailscale Serve (`https://<machine>.<tailnet>.ts.net/glyphdelve-android.apk`)** & Tailnet IP (`http://100.x.y.z:<port>/glyphdelve-android.apk`) for instant peer-to-peer WireGuard transfers that bypass local LAN firewalls.
2. **Cloudflare Quick Tunnel (`https://*.trycloudflare.com/glyphdelve-android.apk`)** over QUIC for high-speed public HTTPS downloads without needing Tailscale or local Wi-Fi.
3. Renders a scannable **QR code** directly in the terminal via `qrencode`.

---

## 6. Signing & CI/CD Pipeline ([`.github/workflows/build.yml`](../.github/workflows/build.yml))

- **Triggers**: Runs on every push to `main`, any `v*` tag, pull requests, and manual `workflow_dispatch`.
- **One build per change**: two jobs. `selftest` (every trigger) installs `love` and `xvfb` on Ubuntu 24.04 and runs `GD_LOGIC=1 xvfb-run -a love .`. `build` (everything but pull requests, and only after `selftest` passes) builds the packages once and publishes them straight to a Release. A pull request is never built, so merging it doesn't build the same code twice.
- **No stored artifacts**: Releases hold the downloads. The only workflow artifact is from a manual run on a branch other than `main`, kept 3 days, so the repo's artifact storage quota can't fill up. A newer push to a PR cancels its running check.
- **Consistent APK Signing**:
  - Locally, [`android/build-apk.sh`](../android/build-apk.sh) uses `.cache/glyphdelve-local.keystore` (creating it automatically if absent).
  - In GitHub Actions, the repository secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` hold that same signing key (`CN=GLYPHDELVE`, SHA-256 `50abc942493bc257f574db6217a5f83a7d459beafae6e5b3e4d0d85dad18f6f9`).
  - Because local builds and CI builds share the same signing certificate, players and developers can install local test APKs and GitHub Release APKs interchangeably as in-place upgrades without uninstalling or losing their `save.lua` progress.
- **Automated Releases ([`./release.sh`](../release.sh))**:
  - Every push to `main` publishes a GitHub Release tagged `v0.1-build.<N>` (marked as `latest`) with `glyphdelve-android.apk`, `glyphdelve-windows.zip`, `glyphdelve-linux.tar.gz`, and `glyphdelve.love` attached.

## 7. Auto Update ([`updater.lua`](../updater.lua))

The game's code and assets are one archive, `glyphdelve.love`, which every GitHub release carries. Release builds keep themselves current with it; the runtime around it (LÖVE, the Android app and its icon) is not replaced and still needs a fresh install when it changes.

1. **Check** (`Up.start`, from `love.load`): a `love.thread` asks `api.github.com/repos/JRufer/GLYPHDELVE/releases/latest` for the newest tag (`v0.1-build.N`) and the size of its `glyphdelve.love`. The repository must be public for this to work.
2. **Download**: a newer build's archive goes to `update/glyphdelve.love` in the save directory. It must match the release's size, open as an archive and hold a `main.lua`; only then is `update/build.txt` written with its number. The title screen shows `downloading build N`, then `build N ready`.
3. **Apply**: from the bare title screen the game restarts into it after a moment (`love.event.quit("restart")`); in a menu or a run it waits for the next launch. `Up.boot()`, the first thing `main.lua` does, mounts the archive over the built-in files and runs its `main.lua` instead.
4. **Safety**: `update/trying` is written before an update boots and removed after five seconds of running or a clean quit. If it is still there on the next launch the update crashed and is thrown away; an update whose `main.lua` fails to load is thrown away at once. An install newer than the downloaded update discards it too.

HTTPS: LÖVE 11.5 has none of its own, so the thread uses the `https` module where the runtime has one, else the system's `curl` (Windows 10+, nearly every Linux, recent Android). Without either the game simply stays on its build.

Only builds stamped `build N` (CI releases) update: a run from source, a local build (`local <commit>`) and the test modes (`GD_LOGIC`, `GD_TEST`, `GD_PORTRAIT`) never do. **Settings → Auto update** turns it off (`save.autoUpdate`).

Test hooks: `GD_UPDATE_API` and `GD_UPDATE_URL` point the check and the download elsewhere (`file://` URLs work with curl), and `GD_UPDATE_BUILD=<n>` overrides the running build's number.

## Adding content without touching the rules

Monster quirks, biome behaviour and quoted rule numbers are data, so new content should not need `if id == ...` in the code.

**Monsters (`D.monsters` in `data.lua`).** Besides `ai`, a row can carry:

| Flag | Effect |
| :--- | :--- |
| `shot = "-"` | glyph of its ranged shot (`"*"` when unset) |
| `fire = true` | its shot is a fireball (lit, drawn as fire) |
| `venom = 0.35` | chance its spit blinds instead of wounding |
| `lavaproof = true` | walks on lava unharmed |
| `noSurf = true` | will not wade into the surf |
| `heavy = true` | knock-back and the grappling hook cannot move it |
| `slowShot = true` | a shot that wounds also slows the hero (`Game.SPORE_SLOW` turns) |
| `trail = true` | leaves fire on the tile it leaves (`Game.TRAIL_TURNS`) |
| `sporeproof = true` | spore clouds don't daze it and the mire doesn't hold it |
| `power = "freeze" \| "mire" \| "vents"` | a boss's power, used as it calls its servants (`Game.bossPower`) |

A level's boss-floor escorts are `guards = { ... }` on its `D.levels` row (`Game.BOSS_GUARDS` of them spawn).

**Biomes (`D.biomes` in `data.lua`).** One row per biome: `outdoor`, `sandy`, `grass` (floor sways in wind), `tombDoor` (the way down is a door), `oasis`, `shore` (start on the beach), and the map recipe: `gen` (generator in `gen.lua`), `variant`, `fill`, `solid`, `torches`. `D.outdoor`, `D.sandy` and `Gen.sandy` are lookups built from these rows. A biome's floor and wall art still lives in `render.lua` (`floorSets`, `floorCol`, `wallCol`, `wallTex`) and `glyphs.lua`; stacked walls and floors for Levels III-V come from `NEW_WALL` / `NEW_FLOOR` in `tools/glyph_designs.py`. A familiar tile gets a biome's own look by adding `<tile>_<biome>` to `TERRAIN` (`render.lua` `terrainFor`; `<tile>_sand` still covers every sandy biome), and a tree set by adding `tree_<biome>` to the exporter.

**Depths (`D.levels[n].depths`).** A depth row can override its biome's recipe: `gen = "lair"` builds a boss hall (`genLair`), `pool` names the hazard tile pooled in it (`ice`, `mire`, `lava`), and `torches` sets its light.

**Rule numbers.** Constants are `Game.NAME` in `game.lua` (`Game.xpNeed`, `LOW_DUR`, `LUNGE_T`, `PECKISH` / `HUNGRY` / `STARVING`, `BOW_RANGE`, `OIL_RANGE`, `SNARE_SIGHT`, ...). An item `desc` in `data.lua` can quote one as `{NAME}`; `game.lua` fills it in when it loads, so the text cannot drift from the rule.
