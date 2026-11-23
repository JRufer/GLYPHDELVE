"""Build the signed-distance-field glyph atlas for the 3D stage (stage.lua).

Run from the repo root after tools/export_glyphs.py:  python3 tools/export_sdf.py
Needs pillow, numpy and scipy. Writes fonts/glyphs-sdf.png: every glyph in
glyphs.lua's GL.glyphs (cjk list, then sym list, in that order) in a CELL x CELL
cell, COLS per row, the ink centred in its cell, the em 0.8 of the cell (so a
layer of size s spans 1.25 s tiles). The value is 0.5 on the glyph's edge,
rising inside and falling outside over SPREAD px; the stage thresholds it, so
edges stay smooth and vector-crisp however close the camera gets.
Keep CELL, COLS and SPREAD in step with stage.lua.
"""
import os, re
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.ndimage import distance_transform_edt as edt

ROOT = os.path.join(os.path.dirname(__file__), '..')
HI, CELL, COLS, SPREAD = 512, 128, 12, 16
FONTS = {f: ImageFont.truetype(os.path.join(ROOT, 'fonts', n), int(HI * 0.8))
         for f, n in (('cjk', 'glyphs-cjk.otf'), ('sym', 'glyphs-sym.ttf'))}

src = open(os.path.join(ROOT, 'glyphs.lua'), encoding='utf-8').read()
block = src[src.index('GL.glyphs = {'):]
keys = []
for f in ('cjk', 'sym'):
    line = re.search(r'^\s*%s = \{(.*)\},\s*$' % f, block, re.M).group(1)
    keys += [(f, g) for g in re.findall(r'"((?:[^"\\]|\\.)*)"', line)]

n = len(keys)
rows = (n + COLS - 1) // COLS
img = np.zeros((rows * CELL, COLS * CELL), np.uint8)
k = HI // CELL
for i, (f, g) in enumerate(keys):
    fo = FONTS[f]
    big = Image.new('L', (HI * 2, HI * 2), 0)
    ImageDraw.Draw(big).text((HI // 2, HI // 2), g, font=fo, fill=255)
    m = np.array(big) > 127
    ys, xs = np.nonzero(m)
    if len(xs):   # centre the ink in the cell
        cx, cy = (xs.min() + xs.max() + 1) // 2, (ys.min() + ys.max() + 1) // 2
        m = m[cy - HI // 2:cy + HI // 2, cx - HI // 2:cx + HI // 2]
    else:
        m = m[HI // 2:HI + HI // 2, HI // 2:HI + HI // 2]
    d = (edt(m) - edt(~m)) / k                         # + inside, - outside, in CELL px
    d = d.reshape(CELL, k, CELL, k).mean(axis=(1, 3))
    v = np.clip(0.5 + d / (2 * SPREAD), 0, 1)
    r, c = divmod(i, COLS)
    img[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL] = (v * 255).round()
out = os.path.join(ROOT, 'fonts', 'glyphs-sdf.png')
Image.fromarray(img, 'L').save(out, optimize=True)
print('wrote', out, n, 'glyphs,', os.path.getsize(out) // 1024, 'KB')
