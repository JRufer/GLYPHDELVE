"""Fit actors and items to their square in the play view.

Used by tools/export_glyphs.py. For each design, measure the inked footprint of
its layers (each glyph's ink box from the subset fonts, scaled by s, turned by r,
placed at dx/dy), then work out a shift that centres it on its square and a
scale that keeps it no wider or taller than CAP tiles at its play zoom.
Bosses are only centred: they are meant to loom over their square.
Exported as GL.fit[<kind>][<name>] = { x, y, k } (x, y in design units, already
multiplied by k); render.lua drawStack applies it via o.fit. The upright stage
and the portraits do not use it (they ground and frame figures themselves).
Needs pillow and numpy.
"""
import math, os
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.join(os.path.dirname(__file__), '..')
CAP = 1.3          # widest / tallest footprint in tiles at play zoom (the Warrior's size)
ACTOR_ZOOM, ITEM_ZOOM = 1.4, 1.15   # render.lua's zoom for monsters/heroes and floor items
BOSSES = {'warden', 'pharaoh', 'rimejarl', 'mothercap', 'bellowsking'}
_F = {}
_ink = {}

def ink(g, f):
    """Width and height of a glyph's ink, in ems."""
    if (g, f) not in _ink:
        if f not in _F:
            _F[f] = ImageFont.truetype(os.path.join(ROOT, 'fonts', 'glyphs-cjk.otf' if f == 'cjk' else 'glyphs-sym.ttf'), 256)
        im = Image.new('L', (768, 768))
        ImageDraw.Draw(im).text((256, 256), g, font=_F[f], fill=255)
        ys, xs = np.nonzero(np.array(im) > 127)
        _ink[(g, f)] = ((xs.max() - xs.min() + 1) / 256, (ys.max() - ys.min() + 1) / 256) if len(xs) else (0, 0)
    return _ink[(g, f)]

def box(lay):
    x0 = y0 = math.inf
    x1 = y1 = -math.inf
    for g, z, c, o in lay:
        w, h = ink(g, o.get('f', 'cjk'))
        s = o.get('s', 1)
        r = math.radians(o.get('r', 0))
        cw = (abs(w * math.cos(r)) + abs(h * math.sin(r))) * s
        ch = (abs(w * math.sin(r)) + abs(h * math.cos(r))) * s
        dx, dy = o.get('dx', 0), o.get('dy', 0)
        x0, x1 = min(x0, dx - cw / 2), max(x1, dx + cw / 2)
        y0, y1 = min(y0, dy - ch / 2), max(y1, dy + ch / 2)
    return x0, y0, x1, y1

def fit(lay, zoom, boss=False):
    x0, y0, x1, y1 = box(lay)
    k = 1 if boss else min(1, CAP / (max(x1 - x0, y1 - y0) * zoom))
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    return (round(-cx * k, 3), round(-cy * k, 3), round(k, 3))

def all_fits(D):
    heroes = dict(D.HERO_BODIES, warrior=D.PLAYER_BODY)
    return {
        'hero': {n: fit(l, ACTOR_ZOOM) for n, l in heroes.items()},
        'mon': {n: fit(l, ACTOR_ZOOM * D.MON_ZOOM.get(n, 1), n in BOSSES) for n, l in D.MONSTERS.items()},
        'item': {n: fit(l, ITEM_ZOOM) for n, l in D.ITEMS.items()},
    }
