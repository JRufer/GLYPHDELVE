# GLYPHDELVE Documentation

Welcome to the developer and design documentation for **GLYPHDELVE**, a turn-based rogue-lite dungeon crawler rendered entirely in 3D perspective text glyphs on LÖVE 11.5 (Linux, Windows, Android).

## Contents

1. [**Gameplay Systems (`gameplay-systems.md`)**](gameplay-systems.md)
   Complete reference of all implemented gameplay rules, formulas, items, weapons, charms, consumables, monsters, AI behaviors, procedural biomes, world features, field of view, lighting, day/night cycle, and Legacy meta-progression.

2. [**Design Decisions (`design-decisions.md`)**](design-decisions.md)
   Architectural and game-design rationale explaining *why* the application behaves and plays the way it does: 3D glyph perspective, tilt parallax with auto-centering rest pose, daytime contrast falloff, enemy visual separation, energy-gated combat, unified multi-modal input (keyboard, touch, controller), foldable/multi-aspect responsiveness, and zero-asset procedural audio.

3. [**Technical & Developer Guide (`technical-guide.md`)**](technical-guide.md)
   Technical reference for working on the codebase: module architecture, the 3D glyph rendering and shader pipeline, LuaJIT FFI SDL2 sensor integration, save serialization format, running and testing on Linux (including headless self-tests and automated test-drive modes), building packages locally, serving APKs to mobile devices, and the GitHub Actions CI/CD release pipeline.

4. [**Animation System (`animation-system.md`)**](animation-system.md)
   Full reference for the cinematic engine behind the level intro and kill cams: the director (`cine.lua`), sequence format (camera, time, grade, cue and look tracks), hero pose clips, kill-cam strikes and styles, render hooks, gibs, a recipe for new cinematics, preview hooks (`GD_CINE`, `GD_KILLCAM`) and pitfalls.

5. [**Rhythm Mode (`rhythm-design.md`)**](rhythm-design.md)
   Design for playing on the music's beat: on-beat bonuses, off-beat costs, monsters acting on the beat, beat detection from the music files (`tools/beatmap.py`), the beat marker and scenery pulse, and the build order.
