"""Export GLYPHDELVE designs + a signed-distance-field glyph atlas for the 3D renderer.
usage: python3 export_assets.py <repo> <out.js> [level.json ...]
Writes window.GD = {player, heroes, gear, mon, item, terrain, torch, wall, floor, tree, atlas, levels}."""
import sys, json, base64, io, os
REPO = sys.argv[1]
sys.path.insert(0, os.path.join(REPO, 'tools'))
import glyph_designs as D
from PIL import Image, ImageDraw, ImageFont
HI = 512          # glyphs rendered at 12.8x the game's 40px cell, then turned into a distance field
OUT = 128         # SDF cell size in the atlas
SPREAD = 16       # distance range (+/- px at OUT size) packed into 0..1
FONTS = {'cjk': ImageFont.truetype(os.path.join(REPO, 'fonts', 'glyphs-cjk.otf'), int(32 * HI / 40)),
         'sym': ImageFont.truetype(os.path.join(REPO, 'fonts', 'glyphs-sym.ttf'), int(32 * HI / 40))}
CB = 40
import numpy as np
from scipy.ndimage import distance_transform_edt as edt
keys = {}
def lay(Ls):
    out = []
    for g, z, c, o in Ls:
        f = o.get('f', 'cjk'); k = f + ':' + g
        keys.setdefault(k, len(keys))
        out.append([keys[k], z, c, o.get('dx', 0), o.get('dy', 0), o.get('s', 1), o.get('r', 0), o.get('glow', 0), 1 if o.get('flip') else 0])
    return out
B = [b for b in ['forest', 'ruins', 'crypt', 'cave', 'vault', 'desert', 'tomb', 'necropolis', 'sandcave', 'sunvault']]
data = dict(
  player=lay(D.PLAYER_BODY), split=D.PLAYER_SPLIT,
  heroes={k: lay(v) for k, v in D.HERO_BODIES.items()}, heroSplit=D.HERO_SPLIT,
  gear={k: lay(v) for k, v in D.GEAR.items()},
  mon={k: lay(v) for k, v in D.MONSTERS.items()},
  item={k: lay(v) for k, v in D.ITEMS.items()},
  terrain={k: lay(v) for k, v in D.TERRAIN.items()},
  torch=lay(D.torch_layers()),
  wall={b: [lay(D.wall(b, s)) for s in range(16)] for b in B},
  floor={b: [lay(D.floor(b, s)) for s in range(16)] for b in B + ['beach']},
  tree=[lay(D.tree(s)) for s in range(8)],
  dune=[lay(D.dune(s)) for s in range(8)], palm=[lay(D.palm(s)) for s in range(8)], torchSand=lay(D.torch_sand()),
)
# atlas: signed distance field, so edges stay vector-crisp at any zoom
n = len(keys); cols = 16; rows = (n + cols - 1) // cols
img = np.zeros((rows * OUT, cols * OUT), np.uint8)
cent = [None] * n
f = HI // OUT
for k, i in keys.items():
    fn, g = k.split(':', 1); fo = FONTS[fn]
    cell = Image.new('L', (HI, HI), 0); d = ImageDraw.Draw(cell)
    w = fo.getlength(g); asc, desc = fo.getmetrics()
    d.text(((HI - w) / 2, (HI - (asc + desc)) / 2), g, font=fo, fill=255)
    m = np.array(cell) > 127
    ys, xs = np.nonzero(m)
    cent[i] = [(xs.min() + xs.max() + 1) / 2 / HI, (ys.min() + ys.max() + 1) / 2 / HI] if len(xs) else [0.5, 0.5]
    dist = (edt(m) - edt(~m)) / f                   # + inside, - outside, in OUT px
    dist = dist.reshape(OUT, f, OUT, f).mean(axis=(1, 3))
    v = np.clip(0.5 + dist / (2 * SPREAD), 0, 1)
    img[(i // cols) * OUT:(i // cols + 1) * OUT, (i % cols) * OUT:(i % cols + 1) * OUT] = (v * 255).round()
im = Image.fromarray(img, 'L')
buf = io.BytesIO(); im.save(buf, 'PNG', optimize=True)
data['atlas'] = dict(cols=cols, rows=rows, cell=OUT, spread=SPREAD, cent=cent, keys=list(keys), png='data:image/png;base64,' + base64.b64encode(buf.getvalue()).decode())
data['levels'] = {}
for p in sys.argv[3:]:
    m = json.load(open(p)); data['levels'][os.path.splitext(os.path.basename(p))[0]] = m
open(sys.argv[2], 'w').write('window.GD=' + json.dumps(data, ensure_ascii=False) + ';')
print(n, 'glyphs,', len(data['levels']), 'levels,', os.path.getsize(sys.argv[2]) // 1024, 'KB')
