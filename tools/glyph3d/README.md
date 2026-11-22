# glyph3d: GLYPHDELVE's glyph art in a real 3D scene

Renders the designs in `tools/glyph_designs.py` with three.js: the level stays flat on
the ground in the game's stacked-glyph language, and heroes, monsters and items stand
up as cut-paper figures with crisp distance-field edges. Used for concept shots,
interactive previews and animated films. Not part of the game build.

Setup: `npm install` here; `pip install pillow numpy scipy`; Chrome/Chromium and
`ffmpeg`; `love` + `xvfb` to dump levels.

```bash
REPO=$(git rev-parse --show-toplevel); T=$REPO/tools/glyph3d
# 1. a level from the game's generator (LV level, DP depth, SEED)
mkdir -p /tmp/dl && cp $T/dump_level.lua /tmp/dl/main.lua
(cd /tmp/dl && REPO=$REPO LV=1 DP=4 SEED=7 OUT=/tmp/crypt.json timeout 60 xvfb-run -a love .)
# 2. designs + glyph atlas + levels
python3 $T/export_assets.py $REPO /tmp/assets.js /tmp/crypt.json
# 3. scene -> one self-contained page (open it in a browser to preview with a scrubber)
$T/build_film.sh $T/demo_scene.js /tmp/assets.js /tmp/film.html "Demo"
# 4. a proof still, then the movie (--gpu 1 on a machine with a GPU)
node $T/render_film.mjs /tmp/film.html /tmp/shot.png --still 5.5
node $T/render_film.mjs /tmp/film.html /tmp/film.mp4
```

`demo_scene.js` is a worked example; `campfire_scene.js` is the offline film of the game's ending (the in-game version is `stage.lua`, see docs/animation-system.md section 8); the scene API is documented at the top of each
function in `glyph3d.js`.
