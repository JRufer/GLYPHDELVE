"""Rebuild fonts/glyphs-cjk.otf and fonts/glyphs-sym.ttf: subsets of Noto Sans CJK JP Bold
and DejaVu Sans Bold holding just the glyphs the stacked designs use (GL.glyphs in glyphs.lua).

Run from the repo root after tools/export_glyphs.py, whenever a design adds a new glyph:
    python3 tools/subset_fonts.py
Needs fontTools (pip install fonttools) and the two source fonts. Default paths are the
Debian/Ubuntu/Arch packages (fonts-noto-cjk, fonts-dejavu-core); override with
NOTO_CJK=/path/NotoSansCJK-Bold.ttc and DEJAVU=/path/DejaVuSans-Bold.ttf.
"""
import os, re, sys
from fontTools import subset
from fontTools.ttLib import TTCollection, TTFont

ROOT = os.path.join(os.path.dirname(__file__), '..')
NOTO = os.environ.get('NOTO_CJK', next((p for p in (
    '/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc',
    '/usr/share/fonts/noto-cjk/NotoSansCJK-Bold.ttc') if os.path.exists(p)), ''))
DEJAVU = os.environ.get('DEJAVU', next((p for p in (
    '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
    '/usr/share/fonts/TTF/DejaVuSans-Bold.ttf') if os.path.exists(p)), ''))
DEJAVU_MONO = os.environ.get('DEJAVU_MONO', next((p for p in (
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf',
    '/usr/share/fonts/TTF/DejaVuSansMono-Bold.ttf') if os.path.exists(p)), ''))

lua = open(os.path.join(ROOT, 'glyphs.lua'), encoding='utf-8').read()
block = lua[lua.index('GL.glyphs = {'):]
used = {f: re.findall(r'"([^"]+)"', body) for f, body in re.findall(r'(\w+) = \{ ([^}]*) \}', block)}
used['mono'] = [chr(c) for c in range(32, 127)]

def load(path, family):
    if path.endswith('.ttc'):
        for f in TTCollection(path).fonts:
            if f['name'].getDebugName(4) == family: return f
        sys.exit('no "%s" in %s' % (family, path))
    return TTFont(path)

for key, path, family, out in (('cjk', NOTO, 'Noto Sans CJK JP Bold', 'fonts/glyphs-cjk.otf'),
                               ('sym', DEJAVU, 'DejaVu Sans Bold', 'fonts/glyphs-sym.ttf'),
                               ('mono', DEJAVU_MONO, 'DejaVu Sans Mono Bold', 'fonts/glyphs-mono.ttf')):
    if not path: sys.exit('source font for %s not found; set NOTO_CJK / DEJAVU' % key)
    font = load(path, family)
    cmap = font.getBestCmap()
    missing = [g for g in used.get(key, []) if ord(g) not in cmap]
    if missing: sys.exit('%s lacks: %s' % (family, ' '.join(missing)))
    opts = subset.Options()
    opts.layout_features, opts.notdef_outline, opts.hinting = [], True, False
    opts.drop_tables += ['FFTM']
    s = subset.Subsetter(opts)
    s.populate(unicodes=[ord(g) for g in used.get(key, [])])
    s.subset(font)
    font.save(os.path.join(ROOT, out))
    print('%s: %d glyphs -> %s (%d bytes)' % (key, len(used.get(key, [])), out, os.path.getsize(os.path.join(ROOT, out))))
