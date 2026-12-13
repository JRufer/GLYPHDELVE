# GLYPHDELVE

A turn-based rogue-lite dungeon crawler drawn entirely in **3D text**. Every wall, tree,
monster and spark is a glyph placed in 3D space and viewed through a top-down perspective
camera, so stacks of characters lean, parallax and fade as you move.

Runs natively on Linux, Windows and Android (LÖVE 11.5, no browser). The picture fills the window at any aspect ratio (16:9, 4:3, ultrawide, phones, foldables).

## Run

- **From source:** install [LÖVE 11.x](https://love2d.org) (`sudo apt install love`, `pacman -S love`, ...) and run `love .` in this folder.
- **Packaged builds:** `./build.sh` writes `dist/glyphdelve-linux.tar.gz` (bundled runtime, run `./glyphdelve`),
  `dist/glyphdelve-windows.zip` (run `glyphdelve.exe`) and `dist/glyphdelve.love`. With an Android SDK
  installed it also writes `dist/glyphdelve-android.apk` (see below).
- **Releases:** every push to `main` builds everything in CI and publishes a GitHub Release
  (`v0.1-build.N`, marked latest) with the APK, Windows zip, Linux tarball and `.love` attached.
  Pushing a `v*` tag publishes a release under that tag. The newest APK is always at
  `https://github.com/JRufer/GLYPHDELVE/releases/latest/download/glyphdelve-android.apk`.
  Pull requests only run the logic self-test, so each change is built once, on merge. To test a
  branch build, run the workflow by hand on that branch (a 3-day artifact). To publish a local
  build: `./build.sh && ./release.sh`.

## Android

The APK is LÖVE for Android 11.5 with the game embedded (`com.jrufer.glyphdelve`, landscape).
It runs true fullscreen (no status or navigation bar, drawn under camera cutouts) and fills any aspect
ratio: the view is at least 640x360 game pixels and widens on long phones or grows taller on 4:3 tablets
and the unfolded Galaxy Fold. Folding or unfolding mid-run resizes in place without restarting.
Install it by opening the `.apk` on the phone and allowing installs from that source.

On touchscreens the game shows its own controls: a d-pad on the left (centre = wait; tap to step, hold to keep walking slowly,
slide between arrows), and ACT / FIRE / BAG / MENU on the right. Only the controls respond to touch during play;
in menus you can tap rows directly (tap again to use). The phone's Back button pauses or closes menus. Text keeps a readable size on any screen (the HUD and menus re-flow to fit), and **Settings > Text size** makes it larger or smaller. The small pill at the bottom centre sets how see-through the controls are (30%, 20% or 10%); the choice is remembered.

Controllers work on every platform. Connecting or using one hides the on-screen controls (touching the
screen brings them back). The left stick picks one of the 8 squares around you (a faint white outline
marks it, red when a foe stands there and moving means attacking) and each tap of the left bumper steps
there (tap on the beat; holding does nothing). Throwables sit in the quick bar at the bottom of the screen:
your own ranged weapon (bow, wand, grapple or throwing daggers) first, then a grappling hook, daggers,
oil, bolas and bombs. The D-pad (left/right) picks one and the right bumper uses it; a pick stays while it
has ammo and falls back to your weapon when it runs out (touch: tap a slot to pick it, tap it again to use
it). A acts/waits (hold to keep waiting), B always fires your main ranged weapon, X throws the grappling hook
or daggers, Y opens the bag, Start pauses (the codex is in the pause menu), Back/Select zooms the minimap,
and clicking the right stick steps the camera zoom. While aiming a shot or flask, the stick or D-pad picks
the target, A or RB throws and B cancels. In menus: A confirm, B back, X drop.

Keyboard:

| Action | Keys |
|---|---|
| Move | `W` `A` `D` `X`, diagonals `Q` `E` `Z` `C` (arrows, numpad and `h j l y u b n` also walk) |
| Wait / act (stairs, doors, campfires) | `S` (hold to keep waiting), also `.`, numpad `5`, `Enter` |
| Fire the quick bar's pick (your weapon by default) | `Space` |
| Pick a quick-bar slot | `1`–`9` (or `[` `]`) |
| Grapple / throw dagger | `F` |
| Aim: next / previous target, cancel | `Tab` / `Shift+Tab` (or any direction), `Esc` |
| Inventory | `I` |
| Minimap zoom | `M` |
| Codex | `K` |
| Camera zoom | `-` / `=` |
| Menu | `Esc` |
| Fullscreen | `F11` |
| Menus | arrows or `W` `S` to move, `Enter` to confirm, `Esc` back, `X` drop |

To build locally: JDK 17, the Android SDK with `ndk;25.2.9519653`, `platforms;android-34` and a
`build-tools` version, then `ANDROID_SDK_ROOT=... ./build.sh` (or `./android/build-apk.sh` after a build).

The title screen shows the build under the version ("v0.1  build 61", matching the release tag
`v0.1-build.61`; "dev" when run from source), so you can tell which build is installed.

Signing: CI signs with a throwaway key unless the repo has the secrets `ANDROID_KEYSTORE_BASE64`
(`base64 -w0 my.keystore`), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and optionally
`ANDROID_KEY_PASSWORD`. With a throwaway key Android refuses to update over a previous install, so
uninstall first (your Legacy progress lives in app data and goes with it) or add the secrets.

## Play

Play as one of four heroes, chosen at the start of a run: the **Warrior** (throws daggers), the
**Mage** (magic bolts from a wand, on recharging mana), the **Amazon** (a strong archer) or
**The Hook** (a silver-armed fighter whose grapple stuns foes and drags them onto his sword). See
[docs/game-mechanics.md](docs/game-mechanics.md).

Press **Start**, choose your hero, then pick a level. Each level
is its own eight-depth run:

- **I. The Thornwood**: forest verge, sunken ruins, crypts, fungal caverns and the Ember Vault,
  where the Vault Warden keeps the Sunstone.
- **II. The Isle of Sands**: a desert island ringed by beaches and rolling surf, where sand dunes
  cut off your view and pyramids, obelisks, sphinxes and a ruined temple dot the dunes. The great
  pyramid's door leads down into painted sandstone tombs, a necropolis of sarcophagi and carved
  caverns, ending at the Sun Throne of the Hollow Pharaoh.
- **III. Rimefrost**: snowfields of pines and black ice that sends you sliding, blue ice caverns
  and the frozen keep of the Rime Jarl, who turns the floor to ice around him.
- **IV. The Glowcap Warrens**: glowing fungal caves, an underground swamp of sucking mire, root
  tunnels, and puffballs that burst into dazing spore clouds. The Mycelial Mother waits at the bottom.
- **V. The Cinder Forge**: an ash waste of charred trees and lava pools, a forge of fire vents that
  erupt on a count, and the magma deep. The Bellows King makes every vent roar at once.

Death is permanent, but every run earns **embers** that buy permanent Legacy upgrades from the
title screen.

| Key | Action |
| --- | --- |
| Arrows / WASD / hjkl (+ yubn or numpad for diagonals) | Move, attack by bumping |
| Space / E | Wait a turn, catch your breath, brace a shield, pick up, descend stairs |
| I | Bag (Enter use/equip, X drop) |
| F | Fire bow at the nearest visible foe |
| G | Throw a grappling hook |
| T | Throw daggers (Warrior) |
| C | Codex |
| Esc | Pause |
| F11 | Fullscreen |

A gamepad works too: left stick to pick a direction and left bumper to step, D-pad and right bumper for the quick bar, A act/wait, B fire, X grappling hook or throw daggers, Y bag, Start menu, Back codex.

On touch, a **HOOK** button appears above FIRE while you carry a grappling hook, and a **THROW** button while the Warrior has daggers but a bow readied.

Things worth knowing:

- Attacks cost **energy**. Out of energy you hit for half; step back or wait to recover.
- Weapons wear out. Daggers triple-hit sleeping foes, axes cleave, spears reach two tiles, maces stun.
- Charms work just by being carried. Hunger creeps up; starving hurts.
- Bump shrines, pedlars, tablets, coffins and chests. Gilded chests need a key.

## Code map

| File | What it holds |
| --- | --- |
| `render.lua` | Glyph atlas, perspective projection, lighting, particles, HUD |
| `game.lua` | Turn loop, combat, items, monster AI, field of view |
| `gen.lua` | Level generators (rooms, caves, forest, vault, desert island, tombs, sandstone caves) |
| `data.lua` | Items, monsters, biomes, custom glyph bitmaps, legacy upgrades |
| `glyphs.lua` | Stacked-glyph art: every creature, item and tile as up to 8 layered glyphs (generated) |
| `tools/glyph_designs.py` | Source of the stacked-glyph designs; `python3 tools/export_glyphs.py` regenerates `glyphs.lua` |
| `portrait.lua` | Large papercraft portraits of creatures and items for the codex and bag; also a PNG export tool (`GD_PORTRAIT`) |
| `tools/subset_fonts.py` | Rebuilds the two subset fonts in `fonts/` after a design uses a new glyph |
| `logo.lua` | The title-screen logo: stacked stone letters between copper bars, built from glyph layers |
| `fonts/` | Subsets of Noto Sans CJK and DejaVu Sans used by the stacked glyphs, and the logo's typeface (Metamorphous, renamed), with their licences |
| `sfx.lua` | Synthesised sound effects and ambience; streamed music and volume mixing |
| `music/` | Level music (OGG Vorbis): `forest.ogg`, `dungeon.ogg` (level 1), `desert.ogg`, `caves.ogg` (level 2) |
| `main.lua` | States, menus, input, save file |
| `touch.lua` | On-screen touch controls (d-pad, buttons) |
| `pad.lua` | Game controller input (stick/D-pad, buttons, hold-to-repeat) |
| `android/` | APK build script and launcher icons |
| `selftest.lua` | `GD_LOGIC=1 love .` runs a headless rules smoke test |

Font: Press Start 2P (SIL OFL 1.1), see `FONT-LICENSE.txt`. Logo typeface: Metamorphous by Sorkin Type Co (SIL OFL 1.1), see `fonts/LICENSE-Metamorphous.txt`.
