"""Stacked-glyph designs for every GLYPHDELVE object.

A design is a list of layers, bottom to top, at most 8:
    L(glyph, z, colour, dx=, dy=, s=scale, r=rotation deg, f='cjk'|'sym', glow=, flip=, shadow=)
z is height above the ground in tiles (the game's perspective camera fans
higher layers outward); dx/dy are offsets in tiles; s is size in tiles.
Floors and walls are functions of a per-tile seed so neighbours vary.
"""
import random

def L(g, z, col, **o): return (g, z, col, o)

# palette (same names as data.lua)
C = dict(stone='#8f8f91', dstone='#66666b', white='#ebebe6', brown='#9e5f2e', dbrown='#6b4226',
         orange='#f28f33', green='#5c9466', dgreen='#3d6b47', lime='#9ec759', yellow='#ffeb38',
         gold='#f2ad33', red='#ff6b4d', cyan='#4dd1d1', blue='#4d7acc', purple='#ad61bd', pink='#e680a6',
         cream='#f5db9e', bone='#d1ccb3', ember='#ff731f', grey='#9e9e9e', dgrey='#5c5c5e', teal='#409990',
         moss='#738c4d', steel='#b8c2cc', iron='#6e737a', black='#141416')

# ----------------------------------------------------------------- PLAYER
# The bare body; render.lua slots the equipped gear (GEAR below) in between:
# legs, cloak, [bow on back], mail, arms, [weapon] [shield | bow in hand], head, helm.
PLAYER_BODY = [
    L('人', 0.05, '#3e2616', s=0.7, dy=0.14),                     # legs
    L('凵', 0.28, '#9a2c20', s=1.05, dy=0.1),                      # cloak spread behind
    L('回', 0.48, '#a9b2bd', s=0.6),                               # mail
    L('大', 0.64, '#d9a066', s=1.0, dy=-0.02),                     # shoulders, arms
    L('●', 0.96, '#f0c08a', s=0.46),                               # head
    L('◓', 1.12, '#ff9a2e', s=0.5, glow=0.6),                      # helm (the old @ orange)
]
PLAYER_SPLIT = 4   # gear goes after this many body layers (before the head)

# Gear as worn. Weapons sit in the right hand (dx +0.46), the shield or a held
# bow in the left (dx -0.46); with a shield up the bow is slung across the back.
R, LH = 0.46, -0.46
GEAR = {
  'sword': [
    L('丨', 0.72, '#e8eef5', s=1.0, dx=R, dy=-0.12, glow=0.35),   # blade
    L('十', 0.80, '#e0b040', s=0.42, dx=R, dy=0.2),               # crossguard
  ],
  'dagger': [
    L('丨', 0.72, '#d8e0e8', s=0.52, dx=R, dy=0.0, glow=0.3),     # short blade
    L('一', 0.80, '#e0b040', s=0.26, dx=R, dy=0.2),               # small guard
  ],
  'axe': [
    L('丨', 0.72, '#8a5a2a', s=1.0, dx=R, dy=-0.12),               # haft
    L('◗', 0.84, '#9aa4ae', s=0.46, dx=R + 0.16, dy=-0.44, f='sym'), # head
    L('⌒', 0.88, '#e8eef5', s=0.34, dx=R + 0.26, dy=-0.44, r=90, glow=0.25), # edge
  ],
  'spear': [
    L('丨', 0.72, '#8a5a2a', s=1.5, dx=R, dy=-0.3),                # long shaft
    L('▲', 0.92, '#c8d0d8', s=0.3, dx=R, dy=-1.02, glow=0.35),     # point
    L('〃', 0.86, '#c03020', s=0.22, dx=R + 0.06, dy=-0.78),        # red tassel
  ],
  'mace': [
    L('丨', 0.72, '#6b4226', s=0.7, dx=R, dy=0.0),                 # handle
    L('●', 0.84, '#6e737a', s=0.4, dx=R, dy=-0.34),                # head
    L('米', 0.88, '#a8b0b8', s=0.5, dx=R, dy=-0.34),               # flanges
  ],
  'shield': [
    L('●', 0.70, '#7a4a22', s=0.62, dx=LH, dy=0.06),               # wood
    L('◯', 0.74, '#6e737a', s=0.66, dx=LH, dy=0.06),               # iron rim
    L('十', 0.78, '#9aa4ae', s=0.5, dx=LH, dy=0.06),               # bands
    L('・', 0.82, '#f0c040', s=0.28, dx=LH, dy=0.06, glow=0.3),    # boss
  ],
  'bow_hand': [
    L('弓', 0.74, '#8a5a2a', s=0.9, dx=LH - 0.04, dy=-0.04),       # bow
    L('丨', 0.76, '#f5ead0', s=0.74, dx=LH - 0.16, dy=-0.04),      # string
  ],
  'bow_back': [
    L('弓', 0.40, '#7a4e24', s=0.85, r=-40, dx=-0.12, dy=-0.16),   # slung across the back
  ],
}

# --------------------------------------------------------------- MONSTERS
MONSTERS = {
  'rat': [
    L('〜', 0.04, '#e08a9a', s=0.75, dx=-0.48, dy=0.1),
    L('●', 0.16, '#6e5240', s=0.82),
    L('ミ', 0.28, '#3e2c20', s=0.55, dx=-0.08),
    L('⌒', 0.38, '#b08a66', s=0.75, dy=-0.12),
    L('◀', 0.30, '#c49670', s=0.46, dx=0.4),
    L('ハ', 0.46, '#f0a8b8', s=0.4, dx=0.22, dy=-0.24),
    L('・', 0.52, '#ff3a2a', s=0.5, dx=0.34, dy=-0.06, glow=1.0),
    L('≡', 0.36, '#d8d0c0', s=0.32, dx=0.62, f='sym'),
  ],
  'bat': [
    L('八', 0.55, '#43225e', s=1.5),
    L('彡', 0.66, '#8a58b4', s=0.6, dx=-0.44),
    L('彡', 0.66, '#8a58b4', s=0.6, dx=0.44, flip=True),
    L('●', 0.74, '#2a1a30', s=0.58),
    L('米', 0.80, '#7a5266', s=0.44),
    L('∧', 0.90, '#6a4a7a', s=0.46, dy=-0.24, f='sym'),
    L('‥', 0.96, '#ff3050', s=0.5, dy=-0.06, glow=1.1),
    L('〃', 0.92, '#f2ece0', s=0.24, dy=0.14),
  ],
  'hatch': [  # hatchling: lime chick climbing out of a cracked egg
    L('凵', 0.05, '#f2ead0', s=0.9, dy=0.12),
    L('⺌', 0.14, '#e8dcb8', s=0.6, dy=0.3),
    L('●', 0.30, '#7fb040', s=0.62),
    L('ヾ', 0.42, '#5a8a2c', s=0.42, dx=-0.18, dy=0.05),
    L('◓', 0.52, '#b8e070', s=0.46, dy=-0.16),
    L('∨', 0.58, '#f2a030', s=0.26, dy=-0.04, f='sym'),
    L('‥', 0.62, '#1a1a10', s=0.4, dy=-0.22),
    L('・', 0.66, '#ffffff', s=0.2, dx=0.08, dy=-0.25),
  ],
  'wriggler': [  # pink worm with a ringed mouth
    L('・', 0.02, '#8cff6a', s=0.3, dx=0.3, dy=0.22, glow=0.8),   # festering slime
    L('〜', 0.06, '#8a3050', s=1.2),
    L('〜', 0.16, '#e680a6', s=1.1, dy=-0.05),
    L('ミ', 0.22, '#b04a70', s=0.5, dx=-0.1),
    L('●', 0.30, '#f0a0c0', s=0.46, dx=0.45),
    L('◯', 0.36, '#5a1020', s=0.3, dx=0.55),
    L('∴', 0.38, '#fff0e0', s=0.24, dx=0.56, f='sym'),
  ],
  'snake': [  # adder: coiled gold body, diamond back, flicking tongue
    L('己', 0.08, '#8a6020', s=1.1),
    L('己', 0.18, '#f2ad33', s=1.0, dx=0.04),
    L('◆', 0.24, '#6b4226', s=0.22, dx=-0.15, dy=0.05),
    L('◆', 0.24, '#6b4226', s=0.22, dx=0.18, dy=0.18),
    L('◆', 0.34, '#f2c050', s=0.42, dy=-0.42),
    L('‥', 0.40, '#ff2020', s=0.32, dy=-0.46, glow=1.0),
    L('ソ', 0.30, '#ff3a5a', s=0.26, dy=-0.66),
  ],
  'arach': [  # arachnid: eight legs, banded abdomen, cluster of eyes
    L('巛', 0.08, '#2c1838', s=0.9, dx=-0.36),
    L('巛', 0.08, '#2c1838', s=0.9, dx=0.36, flip=True),
    L('爪', 0.18, '#4a2a5a', s=1.25),
    L('●', 0.30, '#7a3a90', s=0.72, dy=0.16),
    L('※', 0.36, '#ff4040', s=0.4, dy=0.16, glow=0.4),
    L('●', 0.42, '#3a1a48', s=0.42, dy=-0.2),
    L('⁂', 0.48, '#ff3050', s=0.32, dy=-0.24, glow=1.0),
    L('〃', 0.44, '#f2e6c8', s=0.22, dy=-0.42),
  ],
  'archer': [  # skeletal archer: ragged cloak, bow drawn to the side, burning eyes
    L('八', 0.08, '#b8b29a', s=0.55, dy=0.18),
    L('冂', 0.36, '#3e4e3c', s=0.85, dy=0.08),
    L('三', 0.46, '#d1ccb3', s=0.42),
    L('弓', 0.58, '#9a6a34', s=0.7, dx=-0.5),
    L('一', 0.64, '#f5db9e', s=0.7, dx=-0.3),
    L('∩', 0.74, '#2e3c2c', s=0.62, dy=-0.06),
    L('●', 0.84, '#e0dccb', s=0.4),
    L('‥', 0.92, '#ffb030', s=0.32, dy=0.02, glow=1.0),
  ],
  'skel': [  # skeleton with a rusted blade
    L('八', 0.08, '#b8b29a', s=0.6, dy=0.16),
    L('凵', 0.28, '#c8c2aa', s=0.4, dy=0.06),
    L('丨', 0.44, '#d1ccb3', s=0.6),
    L('彡', 0.54, '#e6e0c8', s=0.5),
    L('大', 0.62, '#d1ccb3', s=0.85),
    L('丨', 0.68, '#a0603a', s=0.8, dx=0.42, dy=-0.1),
    L('●', 0.88, '#ece6d0', s=0.42),
    L('‥', 0.94, '#5ae0ff', s=0.34, glow=1.0),
  ],
  'undead': [  # rotting walker, arms out, red wounds
    L('巛', 0.08, '#5a1a14', s=0.8, dy=0.2),
    L('口', 0.30, '#6a7a5a', s=0.62),
    L('・', 0.36, '#ff3a2a', s=0.3, dx=-0.12, dy=0.05, glow=0.4),
    L('一', 0.56, '#7a8a66', s=1.15, dy=-0.12),
    L('爪', 0.60, '#8a9a76', s=0.5, dy=-0.36),
    L('●', 0.80, '#7a8a66', s=0.46),
    L('⺌', 0.90, '#2a2a20', s=0.4, dy=-0.1),
    L('‥', 0.92, '#ff3020', s=0.36, dy=0.04, glow=1.0),
  ],
  'ghoul': [  # hunched ghoul, long claws, green eyes
    L('∩', 0.10, '#6a5a10', s=0.95),
    L('爪', 0.26, '#e8d040', s=1.0, dy=-0.1),
    L('彡', 0.40, '#a89020', s=0.55, dx=-0.05),
    L('◓', 0.56, '#d8c040', s=0.62),
    L('凵', 0.62, '#2a2008', s=0.3, dy=0.06),
    L('〃', 0.64, '#fff8e0', s=0.22, dy=0.08),
    L('‥', 0.70, '#60ff60', s=0.38, dy=-0.12, glow=1.1),
  ],
  'myco': [  # myconid: walking mushroom, seen from above: a spotted cap on stubby legs
    L('八', 0.06, '#e8dcc0', s=0.6, dy=0.2),
    L('口', 0.26, '#f0e6cc', s=0.5, dy=0.06),
    L('◯', 0.74, '#1e7a7a', s=1.1),
    L('●', 0.80, '#4dd1d1', s=1.02, glow=0.35),
    L('⁂', 0.90, '#f0ffff', s=0.62),
    L('‥', 0.44, '#1a1a20', s=0.3, dy=0.3),
    L('・', 1.10, '#7ffcff', s=0.22, dx=0.55, dy=-0.3, glow=1.0),
    L('・', 1.20, '#7ffcff', s=0.18, dx=-0.5, dy=-0.4, glow=1.0),
  ],
  'wraith': [  # wraith: hooded robe trailing off into mist
    L('〜', 0.20, '#1e5a60', s=0.9, dy=0.42),
    L('巛', 0.40, '#2a8a8a', s=0.9, dy=0.22),
    L('冂', 0.56, '#3ab0b0', s=1.1),
    L('爪', 0.62, '#c0ffff', s=0.7, dy=-0.12),
    L('∩', 0.80, '#1e6a70', s=0.72, dy=-0.04),
    L('●', 0.84, '#020606', s=0.42),
    L('‥', 0.90, '#e8ffff', s=0.36, glow=1.2),
  ],
  'imp': [  # cinder imp: little horned devil wreathed in flame
    L('火', 0.06, '#ff6010', s=1.0, glow=0.7),
    L('八', 0.24, '#7a1a10', s=0.85),
    L('●', 0.32, '#5a1408', s=0.55),
    L('灬', 0.40, '#ffb030', s=0.55, dy=0.12, glow=0.8),
    L('〆', 0.30, '#c02010', s=0.4, dx=0.38, dy=0.2),
    L('丷', 0.60, '#2a0a06', s=0.5, dy=-0.24),
    L('‥', 0.64, '#ffe030', s=0.34, dy=-0.06, glow=1.2),
  ],
  'ogre': [  # ogre: huge mossy brute with a club
    L('八', 0.06, '#3e4a2a', s=1.0, dy=0.2),
    L('■', 0.30, '#5a6e38', s=0.9),
    L('◯', 0.40, '#8aa060', s=0.6, dy=0.08),
    L('大', 0.58, '#738c4d', s=1.45),
    L('丨', 0.62, '#6b4226', s=0.9, dx=0.66, dy=-0.1),
    L('●', 0.70, '#5a3a20', s=0.5, dx=0.66, dy=-0.5),
    L('●', 0.86, '#738c4d', s=0.52),
    L('〃', 0.92, '#f0e8d0', s=0.3, dy=0.12),
  ],
  'warden': [  # vault warden: armoured giant with a molten core
    L('口', 0.08, '#3a3c40', s=1.0),
    L('回', 0.36, '#5a5e66', s=1.0),
    L('※', 0.50, '#ff6a10', s=0.6, glow=1.0),
    L('甲', 0.62, '#2c2e32', s=0.85),
    L('∩', 0.80, '#a0521a', s=1.3, glow=0.3),
    L('凸', 0.98, '#4a4e56', s=0.62),
    L('一', 1.04, '#ffc040', s=0.4, glow=1.2),
    L('山', 1.16, '#ffd040', s=0.5, glow=0.8),
  ],
}
MON_ZOOM = {'ogre': 1.25, 'warden': 1.6, 'hatch': 0.9, 'wriggler': 0.95, 'skel': 1.15, 'archer': 1.05}

# ------------------------------------------------------------------ ITEMS
# lying on the ground: small (about 0.6-0.8 tile), mostly at an angle
ITEMS = {
  'dagger': [
    L('丨', 0.06, '#d8e0e8', s=0.55, r=45, dx=0.08, dy=-0.08, glow=0.2),
    L('一', 0.10, '#e0b040', s=0.3, r=45, dx=-0.06, dy=0.06),
    L('丨', 0.08, '#6b4226', s=0.26, r=45, dx=-0.16, dy=0.16),
    L('・', 0.12, '#e0b040', s=0.2, dx=-0.24, dy=0.24),
  ],
  'sword': [
    L('丨', 0.06, '#e8eef5', s=0.85, r=45, dx=0.1, dy=-0.1, glow=0.25),
    L('十', 0.10, '#e0b040', s=0.42, r=45, dx=-0.14, dy=0.14),
    L('丨', 0.08, '#4a2c18', s=0.26, r=45, dx=-0.26, dy=0.26),
    L('●', 0.12, '#e0b040', s=0.16, dx=-0.34, dy=0.34),
  ],
  'axe': [
    L('丨', 0.06, '#8a5a2a', s=0.85, r=30),
    L('◗', 0.12, '#9aa4ae', s=0.46, dx=0.2, dy=-0.28, f='sym'),
    L('⌒', 0.16, '#e8eef5', s=0.36, dx=0.3, dy=-0.3, r=90),
    L('一', 0.10, '#3a2010', s=0.2, r=30, dx=-0.18, dy=0.3),
  ],
  'spear': [
    L('丨', 0.06, '#8a5a2a', s=1.0, r=45),
    L('▲', 0.12, '#c8d0d8', s=0.3, r=45, dx=0.34, dy=-0.34, glow=0.2),
    L('〃', 0.10, '#c03020', s=0.22, dx=0.2, dy=-0.12),
  ],
  'mace': [
    L('丨', 0.06, '#6b4226', s=0.75, r=30, dx=-0.08, dy=0.1),
    L('●', 0.12, '#6e737a', s=0.42, dx=0.14, dy=-0.24),
    L('米', 0.16, '#a8b0b8', s=0.5, dx=0.14, dy=-0.24),
  ],
  'bow': [
    L('弓', 0.06, '#8a5a2a', s=0.8),
    L('丨', 0.08, '#f5ead0', s=0.72, dx=-0.2),
    L('一', 0.10, '#3a2010', s=0.24, dx=0.14),
  ],
  'arrows': [
    L('丨', 0.04, '#8a5a2a', s=0.7, r=40, dx=-0.08),
    L('丨', 0.06, '#8a5a2a', s=0.7, r=50, dx=0.08),
    L('▲', 0.10, '#c8d0d8', s=0.18, r=45, dx=0.22, dy=-0.26),
    L('〃', 0.10, '#f0f0f0', s=0.26, dx=-0.24, dy=0.24),
  ],
  'shield': [
    L('●', 0.06, '#7a4a22', s=0.7),
    L('◯', 0.10, '#6e737a', s=0.74),
    L('十', 0.14, '#9aa4ae', s=0.58),
    L('・', 0.18, '#f0c040', s=0.3, glow=0.3),
  ],
  'cloak': [
    L('冂', 0.06, '#c86a1e', s=0.72),
    L('巛', 0.10, '#8a4410', s=0.5, dy=0.1),
    L('・', 0.14, '#f0c040', s=0.22, dy=-0.24),
  ],
  'mail': [
    L('回', 0.06, '#6e737a', s=0.72),
    L('田', 0.10, '#b8c2cc', s=0.56),
    L('凵', 0.14, '#9aa4ae', s=0.36, dy=-0.24),
  ],
  'feather': [
    L('丨', 0.06, '#e8e8e8', s=0.7, r=30),
    L('彡', 0.10, '#ffffff', s=0.42, r=30, dx=0.06, dy=-0.1),
    L('・', 0.12, '#a0d0ff', s=0.16, dx=0.18, dy=-0.3, glow=0.6),
  ],
  'scale': [
    L('◇', 0.06, '#7fe0d0', s=0.56),
    L('◆', 0.10, '#409990', s=0.44),
    L('・', 0.14, '#ffffff', s=0.16, dx=-0.08, dy=-0.1, glow=0.6),
  ],
  'moss': [
    L('⁂', 0.04, '#4a5a30', s=0.6),
    L('艹', 0.08, '#738c4d', s=0.56),
    L('・', 0.12, '#c8f080', s=0.18, dx=0.1, dy=-0.06, glow=0.5),
  ],
  'leaf': [
    L('◆', 0.06, '#5c9466', s=0.56),
    L('丨', 0.10, '#9ec759', s=0.5, r=45),
    L('丿', 0.08, '#6b4226', s=0.2, dx=-0.24, dy=0.24),
  ],
  'cinder': [
    L('●', 0.04, '#2a1008', s=0.42),
    L('火', 0.10, '#ff731f', s=0.5, glow=1.0),
    L('・', 0.16, '#ffe040', s=0.18, glow=1.0),
  ],
  'fang': [
    L('⌒', 0.04, '#6b4226', s=0.5, dy=-0.14),
    L('∨', 0.08, '#d1ccb3', s=0.5, f='sym'),
    L('・', 0.12, '#ff5040', s=0.14, dy=0.2, glow=0.4),
  ],
  'food': [
    L('●', 0.04, '#b87a3a', s=0.6),
    L('◓', 0.08, '#e0a860', s=0.56),
    L('三', 0.12, '#7a4a1a', s=0.3, r=20),
  ],
  'medicine': [
    L('凵', 0.04, '#c8e0e8', s=0.48, dy=0.06),
    L('■', 0.08, '#e83a30', s=0.3, dy=0.1),
    L('丨', 0.10, '#c8e0e8', s=0.24, dy=-0.26),
    L('・', 0.14, '#8a5a2a', s=0.18, dy=-0.36),
    L('十', 0.16, '#ffffff', s=0.22, dy=0.08, glow=0.5),
  ],
  'dew': [
    L('◆', 0.03, '#3d6b47', s=0.42, dy=0.14),
    L('●', 0.07, '#4dd1d1', s=0.38),
    L('▲', 0.09, '#4dd1d1', s=0.26, dy=-0.18),
    L('・', 0.12, '#ffffff', s=0.14, dx=-0.06, dy=-0.04, glow=0.8),
  ],
  'serum': [
    L('口', 0.04, '#c8e0e8', s=0.38),
    L('■', 0.08, '#f2ad33', s=0.24, dy=0.04, glow=0.4),
    L('・', 0.12, '#8a5a2a', s=0.18, dy=-0.26),
    L('・', 0.14, '#fff080', s=0.12, dx=0.04, dy=0.0, glow=1.0),
  ],
  'oil': [
    L('●', 0.04, '#2a2018', s=0.5),
    L('●', 0.08, '#ff731f', s=0.32, glow=0.4),
    L('〃', 0.12, '#f5db9e', s=0.24, dy=-0.3),
    L('火', 0.16, '#ffb030', s=0.22, dy=-0.42, glow=1.0),
  ],
  'map': [
    L('口', 0.04, '#f5db9e', s=0.62),
    L('丨', 0.08, '#d8b880', s=0.62, dx=-0.3),
    L('丨', 0.08, '#d8b880', s=0.62, dx=0.3),
    L('三', 0.10, '#8a5a2a', s=0.34),
    L('十', 0.12, '#e83a30', s=0.2, r=45, dx=0.12, dy=0.12),
  ],
  'blink': [
    L('◆', 0.04, '#3a2050', s=0.6),
    L('◇', 0.08, '#ad61bd', s=0.62),
    L('己', 0.12, '#e0a0ff', s=0.3, glow=1.0),
  ],
  'whet': [
    L('■', 0.04, '#6e737a', s=0.5, r=20),
    L('一', 0.08, '#c8d0d8', s=0.4, r=20, dy=-0.06),
    L('・', 0.12, '#ffffff', s=0.14, dx=0.16, dy=-0.14, glow=0.8),
  ],
  'key': [
    L('●', 0.04, '#e0b020', s=0.4, dx=-0.24),
    L('●', 0.06, '#1a1408', s=0.16, dx=-0.24, shadow=0),
    L('一', 0.06, '#ffeb38', s=0.56, dx=0.12),
    L('一', 0.07, '#ffeb38', s=0.56, dx=0.12, dy=0.03),
    L('丨', 0.08, '#ffeb38', s=0.22, dx=0.34, dy=0.12),
    L('丨', 0.08, '#ffeb38', s=0.16, dx=0.22, dy=0.1),
    L('・', 0.10, '#fff8c0', s=0.14, dx=-0.3, dy=-0.08, glow=0.6),
  ],
  'sunstone': [
    L('米', 0.06, '#ffd040', s=1.0, glow=0.5),
    L('◇', 0.12, '#ffeb38', s=0.66, glow=0.8),
    L('◆', 0.18, '#f2ad33', s=0.5, glow=1.0),
    L('✦', 0.24, '#ffffff', s=0.3, f='sym', glow=1.2),
  ],
  'gold': [
    L('●', 0.03, '#c08020', s=0.3, dx=-0.16, dy=0.1),
    L('●', 0.05, '#f2ad33', s=0.3, dx=0.14, dy=0.12),
    L('●', 0.08, '#ffd050', s=0.3, dy=-0.08),
    L('◯', 0.10, '#8a5a10', s=0.3, dy=-0.08),
  ],
}

# ---------------------------------------------------------------- TERRAIN
def _r(seed): return random.Random(seed * 7919 + 13)

def wall(biome, seed):
    r = _r(seed)
    spec = {
        'ruins':  (['田', '皿', '目', '田'], ['#5e5e66', '#6c6a70', '#56565e', '#74707a'], ['艹', '田', '田', '皿'], '#4f7a3c'),
        'crypt':  (['回', '囗', '皿', '回'], ['#4a4c5e', '#545670', '#40425a', '#5c5e78'], ['亠', '回', '回', '⺌'], '#c8c4b0'),
        'cave':   (['岩', '山', '岩', '石'], ['#5a4636', '#6a5442', '#4e3c2e', '#735c48'], ['山', '艹', '岩', '山'], '#4f7a3c'),
        'vault':  (['回', '田', '回', '目'], ['#5e3430', '#6e3c36', '#54302c', '#7a4440'], ['※', '回', '田', '回'], '#ff6a20'),
        'forest': (['田', '皿', '田', '目'], ['#5a6058', '#646a60', '#525850', '#6c7268'], ['艹', '艹', '田', '皿'], '#4f7a3c'),
    }[biome]
    glyphs, cols, tops, accent = spec
    lay = []
    for i, z in enumerate([0.0, 0.28, 0.56, 0.84, 1.12, 1.4, 1.68]):
        lay.append(L(r.choice(glyphs), z, cols[(i + seed) % 4], shadow=0.35))
    top = r.choice(tops)
    special = top in ('艹', '※', '⺌', '亠')
    lay.append(L(top, 1.95, accent if special else '#a8a4b0', s=0.95 if special else 1.0, shadow=0.4,
                 glow=0.8 if top == '※' else 0))
    return lay

def floor(biome, seed):
    r = _r(seed)
    spec = {
        'ruins':  (['∷', '﹕', '丶', '∴', '⁘'], ['#3e3e44', '#44403c', '#3a3c42'], ['。', '、', '', ''], ['#5a5650']),
        'crypt':  (['冫', '丶', '∷', '氵', '⁘'], ['#363a4a', '#3c3e50', '#32344a'], ['、', '〃', '', ''], ['#5a5c70']),
        'cave':   (['∴', 'ヾ', '丶', '⁘', '冫'], ['#44382c', '#4a3c30', '#3c3228'], ['・', '。', '', '', ''], ['#4dd1d1', '#9ec759']),
        'vault':  (['回', '∷', '丶', '⁘'], ['#4a2c28', '#54302c', '#40262a'], ['・', '', ''], ['#ff731f']),
        'forest': (['丶', '〃', 'ソ', '⺌', '丶', 'ヾ'], ['#2e5a34', '#3d6b47', '#4a7a3c', '#355a2a'], ['✿', '・', '', '', '', ''], ['#f0e060', '#e88ab0', '#ffffff']),
    }[biome]
    base, tints, accs, accc = spec
    b = r.choice(base)
    lay = [L(b, 0.0, r.choice(tints), s=0.8, f='sym' if b in '∷⁘∴' else 'cjk', shadow=0.3)]
    if biome == 'forest':
        lay.append(L(r.choice(base), 0.02, r.choice(tints), s=0.6, dx=r.uniform(-0.25, 0.25), dy=r.uniform(-0.25, 0.25), shadow=0.3))
    a = r.choice(accs)
    if a:
        glow = 0.6 if biome in ('cave', 'vault') else 0
        lay.append(L(a, 0.04, r.choice(accc), s=0.32 if a != '✿' else 0.4, dx=r.uniform(-0.22, 0.22), dy=r.uniform(-0.22, 0.22), shadow=0.3, glow=glow))
    return lay

def tree(seed):
    r = _r(seed)
    sway = r.uniform(-0.06, 0.06)
    return [
        L('爪', 0.05, '#4a2c18', s=0.9),
        L('丨', 0.35, '#5a3820', s=0.9),
        L('丨', 0.75, '#6b4226', s=0.9),
        L('丨', 1.15, '#7a4c2a', s=0.85),
        L('米', 1.55, '#2e5a34', s=1.65, dx=sway),
        L('森', 1.85, '#3d7a47', s=1.35, dx=sway * 1.5),
        L('艹', 2.15, '#5c9466', s=1.1, dx=sway * 2),
        L('※', 2.35, '#9ec759', s=0.6, dx=sway * 2 + r.uniform(-0.2, 0.2), dy=r.uniform(-0.2, 0.2)),
    ]

TERRAIN = {
  'bush': [
    L('艹', 0.08, '#2e5a34', s=0.95),
    L('米', 0.26, '#3d6b47', s=0.9),
    L('艹', 0.42, '#5c9466', s=0.72),
    L('・', 0.48, '#e83a40', s=0.24, dx=-0.2, dy=0.08, glow=0.3),
    L('・', 0.48, '#e83a40', s=0.24, dx=0.18, dy=-0.12, glow=0.3),
  ],
  'rock': [
    L('山', 0.06, '#56565a', s=0.9),
    L('岩', 0.30, '#6e6e72', s=0.8),
    L('山', 0.52, '#8a8a8e', s=0.66, dy=-0.04),
    L('〆', 0.56, '#3a3a3c', s=0.3, dx=0.14, dy=0.06),
    L('艹', 0.62, '#4f7a3c', s=0.38, dx=-0.16, dy=-0.16),
  ],
  'pillar': [
    L('口', 0.06, '#6c6a70', s=0.95),
    L('目', 0.40, '#7a7880', s=0.7),
    L('目', 0.80, '#86848c', s=0.7),
    L('目', 1.20, '#929098', s=0.7),
    L('※', 1.50, '#5a5860', s=0.5),
    L('亠', 1.80, '#a8a4b0', s=1.0),
  ],
  'rubble': [
    L('∴', 0.04, '#5c5c5e', s=0.7, f='sym'),
    L('◆', 0.10, '#7a7a7e', s=0.28, dx=-0.18, dy=0.1),
    L('◆', 0.12, '#8f8f91', s=0.22, dx=0.2, dy=-0.12),
  ],
  'door': [
    L('冂', 0.10, '#5a3418', s=1.0),
    L('皿', 0.40, '#8a5a2a', s=0.8),
    L('一', 0.62, '#6e737a', s=0.85),
    L('冂', 0.90, '#7a4a22', s=1.0),
    L('一', 1.10, '#6e737a', s=0.85),
    L('・', 1.20, '#f0c040', s=0.22, dx=0.24, glow=0.3),
    L('亠', 1.45, '#4a2a12', s=1.05),
  ],
  'dooropen': [
    L('冂', 0.10, '#5a3418', s=1.0),
    L('丨', 0.60, '#8a5a2a', s=0.8, dx=-0.42),
    L('丨', 1.00, '#8a5a2a', s=0.8, dx=-0.42),
    L('亠', 1.45, '#4a2a12', s=1.05),
  ],
  'stairs': [  # stairs down: steps sinking into a glowing shaft
    L('囗', 0.04, '#5a5860', s=1.0),
    L('三', -0.10, '#f2ad33', s=0.8, glow=0.5),
    L('三', -0.55, '#b07a20', s=0.72),
    L('三', -1.00, '#6a4a14', s=0.64),
    L('▼', -1.40, '#ffeb38', s=0.36, glow=1.0),
  ],
  'water': [
    L('〜', -1.0, '#1e3a6a', s=0.95),
    L('～', -0.6, '#2e5a9a', s=0.85, dx=0.1),
    L('〜', -0.3, '#4d7acc', s=0.8),
    L('・', -0.25, '#c0e0ff', s=0.14, dx=0.2, dy=-0.15, glow=0.4),
  ],
  'lava': [
    L('〜', -0.9, '#7a1a08', s=0.95, glow=0.4),
    L('〜', -0.5, '#ff4010', s=0.85, dx=0.08, glow=0.8),
    L('～', -0.25, '#ffa020', s=0.7, glow=1.0),
    L('火', -0.15, '#ffe060', s=0.3, dx=-0.2, dy=-0.15, glow=1.2),
  ],
  'web': [
    L('米', 0.40, '#c8c4b8', s=1.0),
    L('※', 0.50, '#e8e4d8', s=0.7),
    L('・', 0.56, '#c0e8ff', s=0.14, dx=0.18, dy=0.1, glow=0.6),
  ],
  'trap': [
    L('山', 0.04, '#8a3a2a', s=0.55),
    L('∧', 0.08, '#d0d0d8', s=0.3, dx=-0.15, f='sym'),
    L('∧', 0.08, '#d0d0d8', s=0.3, dx=0.15, f='sym'),
  ],
  'chest': [
    L('口', 0.08, '#5a3418', s=0.75),
    L('目', 0.24, '#8a5a2a', s=0.7),
    L('一', 0.36, '#6e737a', s=0.78),
    L('凸', 0.44, '#9a6a34', s=0.66),
    L('・', 0.52, '#f0c040', s=0.22, dy=0.04, glow=0.4),
  ],
  'gchest': [
    L('口', 0.08, '#8a6010', s=0.78),
    L('目', 0.24, '#f2ad33', s=0.72, glow=0.2),
    L('一', 0.36, '#ffeb38', s=0.8),
    L('凸', 0.44, '#ffd050', s=0.68, glow=0.3),
    L('◆', 0.54, '#ff3050', s=0.24, glow=1.0),
  ],
  'shrine': [  # torii gate over a stone step, a spirit light inside
    L('三', 0.04, '#7a7880', s=0.95),
    L('口', 0.18, '#929098', s=0.62),
    L('开', 0.50, '#a8281c', s=1.15),
    L('开', 0.90, '#c83020', s=1.15),
    L('✦', 0.95, '#4dd1d1', s=0.4, f='sym', glow=1.2),
    L('开', 1.30, '#d83a28', s=1.15),
    L('一', 1.58, '#1a1a1a', s=1.45),
    L('亠', 1.78, '#e04a30', s=1.35),
  ],
  'merchant': [  # pedlar under a striped awning, sack of goods
    L('●', 0.08, '#8a5a2a', s=0.5, dx=0.3, dy=0.22),
    L('人', 0.20, '#4a3a6a', s=0.7),
    L('●', 0.62, '#f0c08a', s=0.4),
    L('◓', 0.74, '#6a4a8a', s=0.5),
    L('冂', 1.30, '#c83a30', s=1.25),
    L('彡', 1.36, '#f5ead0', s=0.8, r=90),
    L('・', 0.30, '#ffd050', s=0.2, dx=0.3, dy=0.12, glow=0.6),
  ],
  'tablet': [
    L('口', 0.06, '#5a5860', s=0.7),
    L('口', 0.40, '#6c6a72', s=0.66),
    L('彡', 0.48, '#4dd1d1', s=0.4, glow=0.5),
    L('口', 0.74, '#7e7c84', s=0.62),
    L('⌒', 0.92, '#929098', s=0.62),
  ],
  'coffin': [
    L('目', 0.06, '#3a2414', s=0.85),
    L('目', 0.28, '#5a3418', s=0.8),
    L('冂', 0.44, '#6b4226', s=0.82),
    L('十', 0.50, '#d1ccb3', s=0.4),
  ],
  'mushroom': [
    L('丨', 0.06, '#e8dcc0', s=0.3),
    L('◯', 0.20, '#5a2a6a', s=0.5),
    L('●', 0.24, '#ad61bd', s=0.46, glow=0.6),
    L('⁂', 0.28, '#ffffff', s=0.26),
  ],
  'cavemouth': [  # forest stairs down: rock arch over a black hole, steps glowing below
    L('山', 0.04, '#4e4a44', s=1.15),
    L('■', 0.40, '#020202', s=0.78, shadow=0),
    L('■', 0.46, '#000000', s=0.66, shadow=0),
    L('三', 0.50, '#c08a28', s=0.42, dy=0.16, glow=0.6),
    L('▼', 0.52, '#ffeb38', s=0.2, dy=0.02, glow=1.2),
    L('冂', 0.95, '#8a867c', s=1.1),
    L('山', 1.30, '#a09a8e', s=0.9, dy=-0.36),
    L('艹', 1.45, '#4f7a3c', s=0.6, dx=-0.3, dy=-0.4),
  ],
}

def torch_layers():  # added on top of a wall tile
    return [L('丨', 2.05, '#6b4226', s=0.4), L('火', 2.4, '#ff731f', s=0.6, glow=1.0), L('灬', 2.55, '#ffd060', s=0.4, glow=1.0)]
