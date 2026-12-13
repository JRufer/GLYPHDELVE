# Design Decisions

This document captures the deliberate design decisions governing how **GLYPHDELVE** behaves as an application and how it plays as a game.

---

## 1. Visual Identity & 3D Glyph Perspective

### 1.1 Everything is a 3D Glyph Stack (Zero Sprite Textures)
- **Decision**: There are no 2D tile bitmaps or sprite sheets in the game. Every wall, tree, floor slab, torch, creature, and particle is built by stacking monochrome 8x8 characters (standard ASCII `33..126` from `Press Start 2P` plus 13 custom 8x8 bitmaps at byte codes `128..140`) at varying heights `z` in 3D space.
- **Why**:
  - Preserves the readability and imagination of classic ASCII roguelikes while giving the world physical volume, height, and depth.
  - Tall structures (tree canopies up to `z = 3.9`, pillars up to `z = 2.6`, walls up to `z = 1.95`, sunken stairs down to `z = -1.3`) naturally lean outward from the camera center and shift against the ground as the player moves or tilts the device.
- **Tree Canopy Occlusion Fade**: Because 3D tree crowns at `z = 2.2..3.9` project outward over neighboring tiles, trees within `3.2` tiles of the player automatically fade down to `25%` opacity (`render.lua`) so they never obscure the player or adjacent enemies.

### 1.2 Underground Wall Mass vs. Floor Separation
- **Decision**: Underground walls (`ruins`, `crypt`, `cave`, `vault`) are rendered with an interior stack of solid `GL.BLOCK` glyphs (`\140`), a biome-specific surface texture (`BRICK`, `SLAB`, `RUBBLE`, `#`), and a brightened top cap (`capCol`), while underground floor brightness is scaled by `FLOOR_UNDER = 0.72`.
- **Why**: In a pure glyph renderer, hollow character walls can visually merge with busy floor glyphs. Giving walls a dim solid core, a bright top rim, and slightly recessed floors ensures dungeon geometry reads at a glance.

### 1.3 Daytime Radial Contrast Pool & Distance Haze
- **Decision**: At night and underground, the background is jet black (`{0, 0, 0}`) for maximum contrast. During daytime in outdoor biomes (`forest`), the ambient background lifts to warm charcoal (`DAY_BG = {0.165, 0.165, 0.17}`), distant visible tiles (>6 tiles away) desaturate into atmospheric haze, and a soft radial dark pool (`NEAR_R = 9` tiles) is drawn beneath the player where background colors drop back toward pure black and foreground colors become brighter and more saturated.
- **Why**:
  - Daylight should feel distinct from underground darkness without sacrificing the crispness of the immediate action area around the `@`.
  - Concentrating deep blacks and high saturation within 9 tiles of the player draws the eye naturally to tactical range while letting the outer forest fade into sunlit mist.

### 1.4 Enemy Visual Separation (Knockout Ring, Bloom & Tunable Sliders)
- **Decision**: "Pop" entities (monsters, items, player `@`, torch flames, shrine sparks) are rendered with:
  1. An 8-direction black knockout outline (`RING` in `render.lua`) that physically separates the glyph from busy floor/wall tiles behind it.
  2. Normalized vivid color boosting (`vivid(c)`) so darker hues (like brown rats or bone skeletons) never blend into stone or dirt.
  3. A half-resolution dual-pass Gaussian bloom shader (`BLUR_SRC`) additively blended over the scene.
  4. User-adjustable **Enemy contrast** and **Enemy colour** sliders in Settings (defaulting to `50%`), allowing players to dial between subtle integration and high-visibility tactical highlighting (which simultaneously boosts enemy glow/saturation and mutes background brightness/saturation).

---

## 2. Camera, Motion & Device Tilt Parallax

### 2.1 Ground-Anchored Tilt Parallax
- **Decision**: On Android devices, tilting the phone shifts the camera eye horizontally (`R.lean.x`, `R.lean.y`) up to `LEAN * cfg.tilt` tiles, causing elevated glyphs (`z > 0`) and sunken glyphs (`z < 0`) to lean in 3D perspective while ground level (`z = 0`) remains completely stationary:
  $$s_x = \frac{W}{2} + \left((w_x - \text{cam}_x) \cdot k - \text{lean}_x \cdot (k - 1)\right) \cdot \text{TS}, \quad k = \frac{\text{CAMH}}{\text{CAMH} - z}$$
- **Why**:
  - At ground level ($z = 0 \implies k = 1$), $(k - 1) = 0$, so ground tiles never shift under the user's fingers. Tap-to-walk and visual tile alignment remain 100% stable regardless of how much the phone tilts.
  - Uses the device's **Gravity / Accelerometer sensor** (rather than the magnetometer/compass) so parallax responds directly to tipping the screen in your hands and is immune to indoor magnetic interference.

### 2.1b Controller Gyro Tilt
- **Decision**: a connected game controller with motion sensors (Steam Controller, Steam Deck, DualShock 4, DualSense, Switch Pro, Joy-Cons) drives the same tilt lean as a phone, wired or wireless (Bluetooth, the Steam Controller dongle). `tilt.lua` reads it through SDL's game-controller sensor API (SDL 2.0.14+), fuses gyro and accelerometer into a gravity direction (gyro integration, corrected toward the accelerometer at `FUSE = 2/s`), maps controller x to screen x and controller z (far to near) to screen y, and feeds it through the same follow/resting-pose pipeline below. While such a pad is connected it takes over from the phone sensor; switching source re-centres.
- **Why**: hand-held controllers are tipped like a phone, so the parallax should answer them the same way; gyro fusion keeps it steady when the pad is shaken by button presses, which raw accelerometer readings are not.
- **Steam Controller**: SDL2 leaves its Steam Controller driver off by default, so `conf.lua` calls `Tilt.hints()` before the joystick system starts to turn the HIDAPI Steam, PlayStation and Switch drivers on (an env var of the same name overrides). If the Steam client has the controller under Steam Input, the game only sees Steam's virtual pad, which has no gyro: disable Steam Input for GLYPHDELVE (or close Steam) to tilt with it.

### 2.2 Auto-Centering Resting Pose
- **Decision**: `tilt.lua` tracks both a fast-following gravity vector (`FOLLOW = 8/s`) and a slowly adapting resting baseline (`REST = 0.4/s`, ~2.5s re-centering time), outputting only the difference (`ox = gx - bx, oy = gy - by`).
- **Why**: Players hold phones at wildly different angles (sitting upright, leaning back, lying down). By measuring tilt relative to a drifting 2.5-second resting average, *any* comfortable holding posture automatically becomes neutral, and only deliberate changes in angle produce parallax lean.
- **Idle Breathing Sway**: Even when stationary or on desktop (where no sensor exists), the camera gently orbits (`sin(time * 0.35) * 0.18`, `cos(time * 0.27) * 0.14` tiles) so the 3D glyph stacks always feel alive rather than flat.
- **Camera Zoom**: the projected world is magnified by `R.zoom` (tile pitch `TS * R.zoom`, glyph size scaled to match; perspective and tilt lean unchanged). It rests at the **Zoom** setting (`save.cameraZoom`, 75%-300%, default 125%, i.e. the view shows 80% of the original width/height), reachable from the pause menu's Settings while playing. The idle sway shrinks when zoomed in so the drift stays a few pixels.
- **Level Intro**: every new floor opens on a 9x close-up of the hero (HUD hidden). The head and shoulders turn to look left, then right (`look` in `drawStack` rotates layers above the waist, fully from `z = 0.9`), then the camera pulls back over 0.5 s (ease in/out in log space) to the Zoom setting. Any input during the close-up cuts straight to the pull-back; the level-name banner waits until then. It is a cinematic sequence (`A.intro` in `anims.lua`) played by `cine.lua`, the same engine as the kill cam, so there is one animation system to extend.
- **Idle Zoom Creep**: standing still for 1.5 s eases the camera in another 10% over 5 s. Stepping eases it back out twice as fast, and each step also removes at least half of the built-up zoom, so it is gone by the second step.

---

## 3. Gameplay Design Philosophy

### 3.1 Energy as Tactical Pacing (Anti-Button-Mashing)
- **Decision**: Melee attacks cost **Energy** (`1` for light/medium weapons, `2` for heavy Axes/Maces) out of a small pool (`3` base). Attacking while at `0` Energy does not lock the player out of acting, but halves their damage (`Tired`). Stepping back or waiting recovers energy (`+1` immediately on Wait, or `+1` every 2 non-attack turns).
- **Why**:
  - Prevents mindless bump-spamming in corridors.
  - Makes **Waiting / Positioning** an active tactical choice ("REST IS A WEAPON", as a lore tablet hints), especially when paired with a **Shield**, where waiting braces the shield for an **80% block chance** while simultaneously recovering energy.

### 3.2 Weapon Identity & Durability Economy
- **Decision**: Weapons degrade by 1 durability per strike and break permanently at 0. Each weapon class has a distinct tactical role rather than just linear stat scaling:
  - **Dagger**: Stealth tool — halves monster wake-up chance while held and deals **3x damage** to sleeping foes.
  - **Sword**: Dependable all-rounder.
  - **Spear**: Positional spacing — hits awake foes 2 tiles away before they can close to melee, and pierces through adjacent foes to hit a second enemy behind them.
  - **Axe**: Crowd control — cleaves all 8 surrounding tiles at once, at the cost of 2 Energy per swing.
  - **Mace**: Single-target lockdown — heavy 5–9 base damage, and every hit stuns for a turn (heavy foes and bosses only every other turn), costing 2 Energy.
  - **Scythe**: Aimed sweep — the square pressed and the two beside it, cheap (1 Energy), clears webs and brush.
  - **Rapier**: Gap-closer — lunges in at a foe two squares off.
  - **Whip**: Control at range — lashes two squares off over gaps and slows the foe.
  - **Flail**: Duellist — builds momentum hitting one foe again and again; ignores Ironhide.
  - **Warpick**: Breaker — doubles damage on big and armoured foes and opens cracked walls in one blow.
  - Every weapon's trick grows on the beat (rhythm mode), so on-beat play feels different per weapon, not just +50% damage. See `docs/gameplay-systems.md`, *Weapon attacks*.
- **Why**: Combining durability wear with distinct weapon mechanics encourages players to adapt to what they find, conserve high-tier weapons, use **Whetstones** (which over-repair to `base + 15`) or **Shrine Edge** blessings strategically, and keep a backup blade or bow ready.

### 3.3 Passive Charms & Compact Inventory
- **Decision**: Bag capacity starts at a tight `10` slots. Stackable consumables share slots, and **Charms** work passively just by being carried in the bag (no separate charm equipment slots).
- **Why**: Every charm carried occupies 1 bag slot that could otherwise hold a spare weapon or consumable, creating an intuitive trade-off between passive power and inventory flexibility without complex Paper-Doll UI menus.

### 3.4 Stealth, Sleep & Dungeon Rhythm
- **Decision**: All monsters spawn asleep (`z`) and only wake when approached closely, spotted within 7 tiles over multiple turns, hurt, or alerted by an alarm trap. Both Daggers (3x) and Bows (2x) reward striking unaware targets.
- **Why**: Gives the player initiative upon entering a room or clearing — allowing them to pick off priority targets (like Archers or Wraiths), sneak past sleeping Ogres, or line up an Oil firebomb before combat erupts.

---

## 4. Platform, Input & UI Decisions

### 4.1 Unified Key-Translation Architecture
- **Decision**: Both [`touch.lua`](../touch.lua) and [`pad.lua`](../pad.lua) translate all interactions into the exact same string key names (`"up"`, `"y"`, `"space"`, `"i"`, `"f"`, `"escape"`, `"return"`, `"x"`) consumed by `handleKey(key, isrepeat)` in [`main.lua`](../main.lua).
- **Why**: Game rules and menu navigation remain 100% input-agnostic. Furthermore, the UI dynamically switches active prompts and overlays based on the last input device used:
  - Connecting or pressing a controller button immediately hides the on-screen touch controls and updates menu footers to controller prompts (`A`, `B`, `X`, `Y`).
  - Touching the screen immediately re-enables the touch controls.
  - **Every keyboard action has a touch and controller path.** In play the controller maps A act/wait, B fire (main ranged weapon; cancels while aiming), X hook or throw, Y bag, Start menu (with the codex in it), Back minimap zoom, right stick click camera zoom, D-pad pick and RB use on the quick bar. The keyboard mirrors it: S wait/act, Space use the quick-bar pick, 1-9 pick a slot, F hook or throw, I bag, M minimap zoom, K codex, Esc menu. On touch, a fifth button appears above FIRE only while it has a job (`Game.extraAction`): **HOOK** while a grappling hook is in the bag, **THROW** while the Warrior has daggers but a readied bow (otherwise FIRE already throws them). Both send the virtual key `ctx`.
  - Pressing a physical keyboard key on desktop hides the touch overlay (while ignoring Android's hardware Back key, which arrives as `"escape"`).

### 4.2 Deliberate Hold-to-Walk Cadence on Touch & Controller
- **Decision**: Tapping a D-pad direction or map location steps immediately (with a 12ms haptic pulse on mobile), while holding a direction or holding a finger on the world map repeats at a measured **0.65 seconds per step** (`MOVE_DELAY = 0.65, MOVE_RATE = 0.65`), whereas menu scrolling repeats faster (`0.30s` delay, `0.13s` rate).
- **Why**: In a permadeath turn-based roguelike, fast auto-repeat (`0.13s`) causes accidental multi-step deaths when a monster appears. A 0.65s hold pace allows comfortable one-thumb cruising across open floors while ensuring tapping remains the primary, precise way to step during combat. Players can also slide their thumb across the 8-way D-pad to change directions smoothly.

### 4.3 Edge-to-Edge Any-Aspect Canvas & Foldable Resilience
- **Decision**:
  - The internal canvas guarantees at least `640x360` game pixels (`R.MINW, R.MINH`) and expands dynamically in width or height (`R.fit()`) to fill any aspect ratio (16:9 desktops, 20:9 phones, 4:3 tablets, and square-ish unfolded foldables like the Galaxy Fold) with zero letterboxing.
  - On desktop (`R.smooth = false`), scaling snaps to crisp half-pixel steps (`1.0x, 1.5x, 2.0x...`); on mobile (`R.smooth = true`), scaling fills the exact physical display dimensions, switching texture filtering from `nearest` to `linear` only if physical pixels per canvas pixel drop below `1.75`.
  - HUD corner stacks (`hudBox()`) inspect both the display cutout safe area (`love.window.getSafeArea()`) and the touch control bounding boxes (`R.ctrl`): on wide phone screens, stats and the nearby list sit *beside* the D-pad and action buttons; on squarer/unfolded screens, they automatically reflow *above* the controls.
  - On Android, `AndroidManifest.xml` is patched with `resizeableActivity="true"` and full `configChanges` (`orientation|screenSize|smallestScreenSize|screenLayout|density|uiMode...`) so folding or unfolding a device mid-run resizes the canvas in place without restarting the Activity or losing the active run.

### 4.4 Zero-Asset Procedural Audio
- **Decision**: All 17 sound effects and the 8-second looping ambient dungeon wind/drone are synthesized mathematically at startup in [`sfx.lua`](../sfx.lua) (`22050 Hz`, 16-bit mono `SoundData` buffers using frequency sweeps, low-pass filtered noise bursts, square-wave arpeggios, and detuned low sine drones), with slight random pitch variation (`0.94..1.06x`) on every trigger.
- **Why**: Keeps the repository lightweight (~240 KB `.love` archive including font), avoids external audio asset licensing or format decoding issues across platforms, and matches the synthesized retro aesthetic of the 3D glyph world.
- **Scene ambience**: `S.update` (called every frame from `main.lua`) mixes the background per scene. Level 1's forest surface is quiet apart from a quiet songbird call every 1.5-4.5 s (far fewer at night, sometimes answered). Level 2 keeps the drone, which reads as the sea, at full volume within 2 tiles of open water and fading smoothly to faint 14+ tiles inland. Everywhere else (menus, level 1 underground) the drone plays at its usual level.
- **Music (the exception to zero assets)**: composed themes are streamed from `music/` as looping OGG Vorbis (`S.setMusic`, crossfaded in `S.update`: ~2.5 s in, ~1.5 s out; a paused track keeps its place). `main.lua`'s `musicFor()` picks the track: `forest.ogg` on the title screen and level 1's forest surface, `dungeon.ogg` below ground on level 1; `desert.ogg` on level 2's island and `caves.ogg` in its sandstone caves. A missing file is simply silent. The end screen keeps the run's tune. Under a track the drone drops to about a third. A kill cam pulls the music back to 35% instead of bending its pitch.
- **Volumes**: Settings has Master (OpenAL's listener gain, `love.audio.setVolume`), Music and Sound FX (effects, footsteps, ambience, birdsong) sliders, applied by `S.setVolumes`; the Sound on/off toggle mutes everything and keeps them.

### 4.5 Wind
- **Decision**: Outdoor maps (`D.outdoor`) have wind: smooth fronts roll across the map from one direction picked per map (`windAt` in `render.lua`, fronts ~22 tiles apart moving ~3 tiles/s, with slower gusty and calm spells). Stacked layers lean downwind by `(z / 2.35)^2`, so tree canopies move the most and trunks hardly at all; canopy leaves also get a small flutter. Forest grass and bushes sway by a few hundredths of a tile with a slight tilt. Underground maps have no wind.
- **Desert dust**: on level 2's open sand (outdoor sandy biomes) the wind gusts every 16–34 s for 4–7 s (building over 1.3 s, dying away over 2 s). A gust lifts fine sand from visible floor, beach and dune tiles: up to 110 faint grains (small dots plus the odd thin dash) blow downwind at 2.4–4.4 tiles/s in a snaking ripple across the wind, rising and settling within 0.6 tiles of the ground and fading out where they meet stone or unknown tiles. They are paler than the ground so they read against it, dimmer at night unless a light is near, and trees and grass lean further while a gust blows (`R.gust`). Caves and level 1 have no dust. `updateDust` / `drawDust` in `render.lua`.
- **Step dust underground**: every map not open to the sky (both levels' dungeons, tombs and caves) has no wind, but each step stirs 3–5 faint motes within ~1.3 tiles of the hero, on visible floor. Each drifts slowly (0.12–0.3 tiles/s) in its own random direction while sinking, easing to rest over 0.8–1.2 s, then fades where it lies over 0.5–0.9 s. Stone-grey and bone in level 1's depths, pale sand in level 2's sandstone tombs; lit by nearby light like everything else (`stepMotes` in `render.lua`).
- **Why**: Gives the surface a living, breathing feel without competing with creatures for attention; the subtle motion also separates open sky from caves.
