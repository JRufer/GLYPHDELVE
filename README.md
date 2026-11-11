# GLYPHDELVE

A turn-based rogue-lite dungeon crawler drawn entirely in **3D text**. Every wall, tree,
monster and spark is a glyph placed in 3D space and viewed through a top-down perspective
camera, so stacks of characters lean, parallax and fade as you move.

Runs natively on Linux and Windows (LÖVE 11.5, no browser).

## Run

- **From source:** install [LÖVE 11.x](https://love2d.org) (`sudo apt install love`, `pacman -S love`, ...) and run `love .` in this folder.
- **Packaged builds:** `./build.sh` writes `dist/glyphdelve-linux.tar.gz` (bundled runtime, run `./glyphdelve`),
  `dist/glyphdelve-windows.zip` (run `glyphdelve.exe`) and `dist/glyphdelve.love`.

## Play

Eight depths lie between you and the Sunstone: forest verge, sunken ruins, crypts,
fungal caverns and the Ember Vault. Death is permanent, but every run earns **embers**
that buy permanent Legacy upgrades from the title screen.

| Key | Action |
| --- | --- |
| Arrows / WASD / hjkl (+ yubn or numpad for diagonals) | Move, attack by bumping |
| Space / E | Wait a turn, catch your breath, brace a shield, pick up, descend stairs |
| I | Bag (Enter use/equip, X drop) |
| F | Fire bow at the nearest visible foe |
| C | Codex |
| Esc | Pause |
| F11 | Fullscreen |

A gamepad works too (d-pad, A, B, X = bag, Y = fire).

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
| `gen.lua` | Level generators (rooms, caves, forest, vault) |
| `data.lua` | Items, monsters, biomes, custom glyph bitmaps, legacy upgrades |
| `sfx.lua` | Synthesised sound effects and ambience |
| `main.lua` | States, menus, input, save file |
| `selftest.lua` | `GD_LOGIC=1 love .` runs a headless rules smoke test |

Font: Press Start 2P (SIL OFL 1.1), see `FONT-LICENSE.txt`.
