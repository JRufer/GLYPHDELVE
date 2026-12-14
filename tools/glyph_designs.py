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
  'knuckles': [   # the Monk's Brass Knuckles: brass bands over both wrapped fists
    L('口', 0.73, '#c8962e', s=0.2, dx=R, dy=0.12),
    L('口', 0.73, '#c8962e', s=0.2, dx=LH, dy=0.12),
    L('・', 0.76, '#fff0b0', s=0.1, dx=R + 0.05, dy=0.08, glow=0.7),
    L('・', 0.76, '#fff0b0', s=0.1, dx=LH + 0.05, dy=0.08, glow=0.7),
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
  'scythe': [
    L('丨', 0.72, '#7a5230', s=1.45, dx=R, dy=-0.3),                 # long snath
    L('⌒', 0.94, '#c8d0d8', s=0.7, dx=R - 0.26, dy=-0.9, r=-10, glow=0.3),   # curved blade off the top of the snath
    L('・', 0.96, '#ffffff', s=0.1, dx=R - 0.56, dy=-0.8, glow=0.8),  # the tip's glint
    L('一', 0.80, '#5a3a20', s=0.24, dx=R + 0.08, dy=-0.2),          # grip
  ],
  'rapier': [
    L('｜', 0.72, '#e8eef5', s=1.1, dx=R, dy=-0.2, glow=0.4),        # long, thin blade
    L('◡', 0.80, '#e0b040', s=0.34, dx=R, dy=0.24, f='sym'),          # cup guard
    L('・', 0.82, '#f2ad33', s=0.12, dx=R, dy=0.34),                  # pommel
  ],
  'flail': [
    L('丨', 0.72, '#6b4226', s=0.5, dx=R, dy=0.12),                  # short handle
    L('〜', 0.80, '#9aa4ae', s=0.36, dx=R + 0.06, dy=-0.24, r=90),   # chain
    L('●', 0.86, '#5a5f66', s=0.36, dx=R + 0.1, dy=-0.5),            # iron ball
    L('米', 0.90, '#a8b0b8', s=0.46, dx=R + 0.1, dy=-0.5),           # spikes
  ],
  'whip': [
    L('丨', 0.72, '#4a2c18', s=0.4, dx=R, dy=0.14),                  # wrapped grip
    L('の', 0.78, '#8a5a2a', s=0.62, dx=R + 0.1, dy=-0.26),          # coiled lash
    L('丿', 0.80, '#a0703a', s=0.34, dx=R + 0.3, dy=-0.58),          # the tail flicking out
  ],
  'warpick': [
    L('丨', 0.72, '#6b4226', s=1.1, dx=R, dy=-0.14),                 # haft
    L('丁', 0.86, '#7a7f86', s=0.56, dx=R, dy=-0.52),                # pick head
    L('▲', 0.90, '#c8d0d8', s=0.16, dx=R + 0.3, dy=-0.6, r=90, glow=0.25),   # the spike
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
  'wand': [                                                       # the Mage's wand, left hand
    L('丨', 0.72, '#4a3058', s=0.52, dx=LH, dy=0.0, r=-15),          # dark wood
    L('◇', 0.84, '#9ad8ff', s=0.2, dx=LH - 0.07, dy=-0.24, glow=0.6), # crystal setting
    L('◆', 0.88, '#60c8ff', s=0.14, dx=LH - 0.07, dy=-0.24, glow=1.3),
  ],
  'grapple': [                                                    # The Hook's grappling hook, left hand, always held
    L('〜', 0.70, '#b07a40', s=0.4, dx=LH + 0.2, dy=-0.3, r=10),     # rope from the ring back to his coil
    L('丨', 0.74, '#9aa4ae', s=0.44, dx=LH, dy=-0.12),                # iron shank
    L('◡', 0.78, '#b8c2cc', s=0.36, dx=LH - 0.08, dy=0.08, f='sym'), # the J curve
    L('▲', 0.82, '#e8eef5', s=0.12, dx=LH - 0.2, dy=-0.02, glow=0.4), # barb
    L('◯', 0.82, '#9aa4ae', s=0.14, dx=LH, dy=-0.36),                # ring
    L('・', 0.86, '#ffffff', s=0.08, dx=LH + 0.04, dy=-0.2, glow=0.9), # glint
  ],
  'bow_back': [
    L('弓', 0.40, '#7a4e24', s=0.85, r=-40, dx=-0.12, dy=-0.16),   # slung across the back
  ],
  'maul': [
    L('丨', 0.72, '#6b4226', s=1.1, dx=R, dy=-0.14),                 # long haft
    L('■', 0.86, '#6e737a', s=0.46, dx=R, dy=-0.62),                # iron block head
    L('一', 0.90, '#9aa4ae', s=0.5, dx=R, dy=-0.62),                # banded face
    L('・', 0.92, '#e8eef5', s=0.12, dx=R + 0.14, dy=-0.7, glow=0.3),
  ],
  'mirror': [                                                     # Bronze Mirror, left hand
    L('●', 0.70, '#8a5a20', s=0.64, dx=LH, dy=0.06),
    L('◯', 0.74, '#e0b040', s=0.68, dx=LH, dy=0.06),
    L('●', 0.78, '#f6d890', s=0.36, dx=LH - 0.05, dy=0.02, glow=0.5),
    L('・', 0.82, '#ffffff', s=0.14, dx=LH - 0.14, dy=-0.08, glow=1.0),
  ],
  'lantern': [                                                    # Hooded Lantern, hood open
    L('冂', 0.72, '#4a4a50', s=0.42, dx=LH, dy=0.04),
    L('回', 0.76, '#ffb040', s=0.34, dx=LH, dy=0.06, glow=1.2),
    L('・', 0.80, '#fff0a0', s=0.16, dx=LH, dy=0.06, glow=1.6),
    L('▲', 0.84, '#3a3a40', s=0.26, dx=LH, dy=-0.18),
  ],
  'lantern_shut': [                                               # hood down: a dull glint
    L('冂', 0.72, '#4a4a50', s=0.42, dx=LH, dy=0.04),
    L('回', 0.76, '#5a3a1a', s=0.34, dx=LH, dy=0.06),
    L('■', 0.80, '#3a3a40', s=0.36, dx=LH, dy=0.0),
    L('・', 0.82, '#a06020', s=0.1, dx=LH, dy=0.16, glow=0.3),
  ],
  'pack': [                                                       # the Delver's Pack, on the back
    L('■', 0.36, '#6b4226', s=0.62, dy=-0.2),                      # leather body
    L('冖', 0.46, '#8a5a2a', s=0.6, dy=-0.24),                     # flap
    L('・', 0.50, '#e0b040', s=0.14, dy=-0.14),                    # brass buckle
    L('一', 0.56, '#d8c8a0', s=0.7, dy=-0.34),                     # bedroll strapped on top
    L('一', 0.58, '#b8a478', s=0.7, dy=-0.30),
  ],
}

# --------------------------------------------------------------- HEROES
# The Mage and the Amazon follow the Warrior's stack (PLAYER_BODY): feet,
# garment, torso, arms; then whatever gear is held (GEAR, inserted after
# HERO_SPLIT[id] body layers); then neck, head and hair on top.
# The same stack stands upright in the ending (stage.lua): a layer sits at
# height z - dy there. A lower body drawn well below the head (large dy, as on
# the Amazon and the Monk) therefore needs a higher z than the squat figures
# use, or the hips drop away from the waist and the figure stands too tall.
HERO_BODIES = {
  # Mage: pale skin, raven hair, a thin blue robe with an embroidered collar.
  # Wand in the left hand (GEAR 'wand'), her melee weapon in the right.
  'mage': [
    L('八', 0.05, '#16285e', s=0.95, dy=0.18),                     # robe hem pooling at the feet
    L('冂', 0.26, '#2a52a8', s=0.82, dy=0.1),                      # thin robe falling straight
    L('〃', 0.40, '#1e2a40', s=0.5, dy=0.3),                       # long hair down the back
    L('丨', 0.42, '#6a8ae0', s=0.46, dy=0.16),                     # robe's front seam
    L('一', 0.48, '#c8d4f0', s=0.44, dy=0.12),                     # silver sash
    L('大', 0.64, '#3a6ad0', s=0.92, dy=-0.02),                    # shoulders, long sleeves
    L('◡', 0.78, '#e0c060', s=0.5, dy=0.14, f='sym'),              # embroidered collar, gold thread
    L('∨', 0.80, '#f0d880', s=0.3, dy=0.2, f='sym'),               # V of the neckline
    L('⁘', 0.82, '#a8c8ff', s=0.22, dx=0.17, dy=0.16, f='sym'),    # stitched pattern
    L('⁘', 0.82, '#a8c8ff', s=0.22, dx=-0.17, dy=0.16, f='sym'),
    L('・', 0.84, '#40e0ff', s=0.15, dy=0.3, glow=0.9),            # clasp gem
    L('●', 0.96, '#f6e4d8', s=0.42),                               # pale face
    L('◓', 1.06, '#1e2a40', s=0.46),                               # raven hair parted over the crown
    L('・', 1.12, '#40e0ff', s=0.13, dy=-0.12, glow=1.0),          # circlet gem
  ],
  # Amazon: broad-shouldered, sun-browned, in leather, a quiver on her back.
  # Her bow is GEAR 'bow_hand' (left hand), her melee weapon in the right.
  # The Hook: a narrow, wiry delver with forged silver arms. Rope coiled over
  # his back; the grappling hook (GEAR 'grapple') is always in his left hand,
  # his sword in the right.
  'hook': [
    L('人', 0.05, '#23262e', s=0.62, dy=0.14),                     # thin dark legs
    L('冂', 0.24, '#2c3e4a', s=0.62, dy=0.12),                     # narrow slate coat
    L('◯', 0.36, '#9a6a34', s=0.5, dx=-0.12, dy=-0.2),             # rope coiled on his back
    L('◯', 0.38, '#c08a4a', s=0.34, dx=-0.12, dy=-0.2),
    L('日', 0.46, '#4a3a2c', s=0.38, dy=0.1),                      # leather jerkin, slim
    L('大', 0.62, '#c4ced8', s=0.86, dy=-0.02, glow=0.15),          # forged silver arms
    L('・', 0.66, '#ffffff', s=0.12, dx=0.3, dy=0.06, glow=0.7),   # polished elbow rivets
    L('・', 0.66, '#ffffff', s=0.12, dx=-0.3, dy=0.06, glow=0.7),
    L('ノ', 0.68, '#6a4a28', s=0.44, dy=0.08),                     # rope strap across the chest
    L('●', 0.96, '#d8b088', s=0.38),                               # lean face
    L('◓', 1.06, '#1c1f26', s=0.42),                               # close dark hood
    L('・', 1.10, '#c4ced8', s=0.1, dy=-0.14, glow=0.6),           # silver clasp on the hood
  ],
  # Monk: shaven-headed, bare-armed, in a saffron robe slung over one shoulder,
  # a red sash and wooden prayer beads. He fights bare-handed: his fists, wrapped
  # in pale cloth, are part of the body; a weapon he readies goes over the right one.
  'monk': [
    L('人', 0.15, '#3a2418', s=0.44, dy=0.56),                     # dark wrapped shins and feet
    L('八', 0.34, '#b8561a', s=0.56, dy=0.5),                      # loose saffron trousers
    L('▲', 0.40, '#9a4614', s=0.42, dy=0.4),                       # robe's skirt wrapped round the hips
    L('▼', 0.46, '#c48656', s=0.5, dy=0.26),                       # lean bare chest
    L('一', 0.50, '#b0281c', s=0.34, dy=0.44),                     # red sash
    L('⌒', 0.60, '#c48656', s=1.0, dy=0.1),                        # slim bare arms
    L('ノ', 0.66, '#e07a22', s=0.7, dy=0.22, glow=0.2),            # the robe slung over one shoulder
    L('●', 0.70, '#efe6d2', s=0.22, dx=R, dy=0.16),                # right fist, cloth-wrapped
    L('●', 0.70, '#efe6d2', s=0.22, dx=LH, dy=0.16),               # left fist
    L('二', 0.72, '#b89a70', s=0.14, dx=R, dy=0.16),               # the wraps' bands
    L('二', 0.72, '#b89a70', s=0.14, dx=LH, dy=0.16),
    L('◡', 0.80, '#4a2a12', s=0.46, dy=0.14, f='sym'),             # wooden prayer beads
    L('・', 0.82, '#f2ad33', s=0.14, dy=0.3, glow=0.6),            # the amber guru bead
    L('●', 0.96, '#d29a6a', s=0.4),                                # shaven head
    L('・', 1.02, '#f4d0a8', s=0.14, dx=-0.08, dy=-0.08),          # light on the bare crown
  ],
  'amazon': [
    L('人', 0.15, '#4a2a12', s=0.44, dy=0.62),                     # leather boots
    L('▮', 0.34, '#5a3418', s=0.46, dx=0.24, dy=-0.18, r=-30, f='sym'), # quiver on her back
    L('〃', 0.38, '#e8e0c8', s=0.36, dx=0.36, dy=-0.4, r=-30),     # arrow fletching over the shoulder
    L('▼', 0.40, '#3a1e10', s=0.8, dy=0.12),                       # long hair fanning down her back
    L('◗', 0.42, '#8a5428', s=0.8, dy=0.5, r=-90, f='sym'),        # leather skirt rounding out over the hips
    L('■', 0.44, '#c98a5e', s=0.2, dy=0.4),                        # bare waist
    L('▼', 0.46, '#c98a5e', s=0.62, dy=0.3),                       # bare torso tapering to it
    L('一', 0.50, '#4a2a12', s=0.36, dy=0.5),                      # belt slung on the hips
    L('・', 0.52, '#e0b040', s=0.14, dy=0.5, glow=0.3),            # bronze buckle
    L('⌒', 0.60, '#b8784e', s=1.15, dy=0.1),                       # wide bare shoulders
    L('◗', 0.66, '#8a5428', s=0.5, dy=0.2, r=90, f='sym'),         # leather top
    L('二', 0.68, '#6a3e1a', s=0.16, dx=0.5, dy=0.17),             # leather bracers
    L('二', 0.68, '#6a3e1a', s=0.16, dx=-0.5, dy=0.17),
    L('ノ', 0.70, '#4a2a12', s=0.4, dy=0.16),                      # quiver strap across the top
    L('八', 0.90, '#3a1e10', s=0.62, dy=0.16),                     # long hair falling over both shoulders
    L('●', 0.96, '#d0906a', s=0.44),                               # sun-browned face
    L('◓', 1.06, '#3a1e10', s=0.48),                               # dark hair
    L('一', 1.10, '#c03020', s=0.4, dy=-0.04),                     # red headband
  ],
}
HERO_SPLIT = {'mage': 6, 'amazon': 14, 'hook': 9, 'monk': 11}
# Play view only: shift a hero's whole figure up the screen (tiles, -y = north) so it sits
# centred on its square. The Monk's and Amazon's long legs reach into the square below otherwise.
# The upright 3D stage grounds figures by their feet, so it ignores this.
HERO_NUDGE = {'monk': -0.16, 'amazon': -0.18}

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
  # ---- Level 2: the Isle of Sands
  'scarab': [  # iridescent beetle: split wing cases, clacking mandibles
    L('爪', 0.06, '#1a3a34', s=0.8),
    L('●', 0.18, '#1e6a5a', s=0.7, dy=0.08),
    L('丨', 0.26, '#0a1a18', s=0.6, dy=0.08),
    L('◓', 0.30, '#40c0a0', s=0.6, dy=0.08, glow=0.3),
    L('●', 0.32, '#2a4a40', s=0.36, dy=-0.3),
    L('丷', 0.36, '#e0b040', s=0.36, dy=-0.5),
    L('‥', 0.40, '#ff5030', s=0.26, dy=-0.32, glow=1.0),
  ],
  'jackal': [  # lean desert dog, tall ears, low to the ground
    L('〜', 0.10, '#7a5a30', s=0.6, dx=-0.5, dy=0.08),
    L('八', 0.06, '#5a4020', s=0.8, dy=0.14),
    L('●', 0.22, '#a07a44', s=0.72),
    L('ミ', 0.30, '#6a4a22', s=0.5, dx=-0.08),
    L('◀', 0.30, '#b88c52', s=0.46, dx=0.42),
    L('∧', 0.44, '#c89a5a', s=0.44, dx=0.2, dy=-0.3, f='sym'),
    L('・', 0.46, '#ffcc30', s=0.4, dx=0.36, dy=-0.06, glow=1.0),
  ],
  'wolf': [  # the Thornwood's night hunter: big grey timber wolf, bushy tail, pale mane, amber eyes
    L('◗', 0.10, '#55585f', s=0.66, dx=-0.5, dy=0.02, r=180, f='sym'),  # bushy tail
    L('・', 0.12, '#d2d6dc', s=0.3, dx=-0.74, dy=0.02),                  # pale tail tip
    L('八', 0.05, '#2a2c31', s=0.98, dy=0.16),                            # legs
    L('●', 0.22, '#767a83', s=0.94),                                      # body
    L('ミ', 0.30, '#3e4147', s=0.62, dx=-0.14),                           # dark fur along the back
    L('彡', 0.36, '#d8dce2', s=0.62, dx=0.16, dy=0.02),                   # shaggy pale mane
    L('◀', 0.36, '#a4a8b0', s=0.56, dx=0.48),                             # long muzzle
    L('・', 0.40, '#141416', s=0.3, dx=0.7),                             # nose
    L('∧', 0.50, '#bcc0c8', s=0.34, dx=0.26, dy=-0.22, f='sym'),          # ears
    L('∧', 0.50, '#bcc0c8', s=0.34, dx=0.26, dy=0.22, f='sym'),
    L('‥', 0.52, '#ffc832', s=0.34, dx=0.44, r=90, glow=1.2),             # eyes
  ],
  'scorpion': [  # pincers forward, segmented tail arched over the back
    L('巛', 0.06, '#5a2a0a', s=0.8, dx=-0.3),
    L('巛', 0.06, '#5a2a0a', s=0.8, dx=0.3, flip=True),
    L('●', 0.18, '#c86a1e', s=0.6),
    L('∨', 0.24, '#e08a30', s=0.6, dy=-0.46, f='sym'),               # pincers
    L('目', 0.30, '#a04a10', s=0.4, dy=0.22),
    L('⌒', 0.62, '#f2a040', s=0.7, dy=0.3, r=180),
    L('丶', 0.80, '#ffe0a0', s=0.3, dy=0.0),
    L('・', 0.86, '#a0ff40', s=0.22, dy=-0.06, glow=1.0),
  ],
  'cobra': [  # reared cobra, hood spread, venom glinting
    L('己', 0.06, '#3a5a1a', s=1.0),
    L('丨', 0.30, '#6a8a2a', s=0.6, dy=-0.1),
    L('◯', 0.50, '#9ec759', s=0.8, dy=-0.2),
    L('●', 0.54, '#4a6a20', s=0.66, dy=-0.2),
    L('∴', 0.58, '#e0c040', s=0.4, dy=-0.16, f='sym'),
    L('‥', 0.62, '#ff3020', s=0.3, dy=-0.4, glow=1.0),
    L('ソ', 0.48, '#ff3a5a', s=0.22, dy=-0.62),
    L('・', 0.66, '#c0ff40', s=0.18, dx=0.18, dy=-0.5, glow=1.2),
  ],
  'ushabti': [  # blue-glazed clay servant: wig, folded arms, hoe
    L('口', 0.06, '#1e3a6a', s=0.7),
    L('目', 0.30, '#3a6ac0', s=0.6),
    L('十', 0.46, '#e0b040', s=0.42),
    L('丨', 0.52, '#8a5a2a', s=0.8, dx=0.4, dy=-0.1),
    L('冂', 0.66, '#1a2a50', s=0.78),
    L('●', 0.72, '#c09060', s=0.36, dy=0.04),
    L('‥', 0.78, '#40e0ff', s=0.28, dy=0.04, glow=1.0),
  ],
  'mummy': [  # linen-wrapped, arms out, one eye burning
    L('八', 0.06, '#a8a08a', s=0.6, dy=0.18),
    L('目', 0.28, '#d8d0b8', s=0.66),
    L('彡', 0.40, '#b8b098', s=0.6, r=20),
    L('一', 0.56, '#e8e0c8', s=1.2, dy=-0.14),
    L('彡', 0.62, '#c8c0a8', s=0.4, dx=0.5, dy=-0.14),
    L('●', 0.80, '#e0d8c0', s=0.44),
    L('三', 0.84, '#a8a08a', s=0.36, r=15),
    L('・', 0.90, '#40ff90', s=0.26, dx=0.08, glow=1.2),
  ],
  'locusts': [  # a buzzing cloud of insects
    L('⁂', 0.40, '#5a6a20', s=1.1),
    L('※', 0.56, '#8aa030', s=0.9),
    L('丶', 0.66, '#c0d050', s=0.3, dx=-0.3, dy=0.2),
    L('丶', 0.70, '#c0d050', s=0.3, dx=0.32, dy=-0.18),
    L('丶', 0.72, '#c0d050', s=0.3, dx=0.1, dy=0.34),
    L('⁘', 0.80, '#e0f060', s=0.6, f='sym', glow=0.4),
    L('・', 0.86, '#ff4020', s=0.18, dx=-0.1, dy=-0.1, glow=1.0),
  ],
  'sandwraith': [  # a whirl of sand with a hollow face
    L('〜', 0.20, '#6a5030', s=1.0, dy=0.4),
    L('彡', 0.40, '#a8884e', s=0.9, dy=0.2),
    L('∩', 0.56, '#d8b878', s=1.1),
    L('〜', 0.62, '#f0d898', s=0.8, dy=-0.1),
    L('●', 0.80, '#140c04', s=0.42),
    L('‥', 0.88, '#ffd060', s=0.36, glow=1.2),
  ],
  'colossus': [  # a striding temple statue: kilt, crook and crown
    L('八', 0.06, '#7a6440', s=1.0, dy=0.2),
    L('■', 0.30, '#a88c5a', s=0.85),
    L('三', 0.40, '#e0b040', s=0.6, dy=0.1),
    L('大', 0.58, '#c8a46a', s=1.45),
    L('乙', 0.64, '#3a6ac0', s=0.7, dx=0.66, dy=-0.2),
    L('●', 0.86, '#c8a46a', s=0.52),
    L('凸', 0.98, '#e8e0c8', s=0.5, dy=-0.06),
    L('‥', 0.96, '#40e0ff', s=0.3, dy=0.06, glow=1.0),
  ],
  'pharaoh': [  # the Hollow Pharaoh: striped headdress, crook and flail, a sun in the chest
    L('口', 0.08, '#4a3a20', s=1.0),
    L('回', 0.36, '#c8a040', s=1.0),
    L('☉', 0.50, '#ffd040', s=0.62, f='sym', glow=1.2),
    L('王', 0.62, '#2a2010', s=0.85),
    L('∩', 0.80, '#3a6ac0', s=1.35, glow=0.2),
    L('三', 0.86, '#ffd050', s=1.0),
    L('●', 1.00, '#1a1408', s=0.52),
    L('‥', 1.08, '#40ffe0', s=0.4, glow=1.4),
  ],
}
# The Revenant: the hero who last fell on a floor, risen over their grave and fighting
# their way (game.lua Game.setupEcho picks fallen_<hero>). Each is that hero's own
# stack gone to the grave: ashen skin, faded torn clothes, tarnished kit, grave-green
# eyes, and a wisp of grave mist at the feet so it reads as undead against black.
GHOST = '#7affc8'   # their eyes and the light in their kit
FALLEN = {
  'fallen_warrior': [   # the Warrior: torn red cloak, dull mail, a pitted sword, a rusted helm
    L('〜', 0.02, '#2a6a58', s=0.9, dy=0.32, glow=0.6, shadow=0),  # grave mist
    L('人', 0.05, '#2a2420', s=0.7, dy=0.14),                       # legs
    L('凵', 0.28, '#5a2620', s=1.05, dy=0.1),                       # the cloak, faded
    L('彡', 0.32, '#3a1a16', s=0.62, dy=0.36),                      # torn to tatters below
    L('回', 0.48, '#6a7078', s=0.6),                                # dull mail
    L('大', 0.64, '#8a968e', s=1.0, dy=-0.02),                      # ashen arms
    L('丨', 0.72, '#8a7a62', s=1.0, dx=R, dy=-0.12),                # pitted blade
    L('十', 0.80, '#6a4a22', s=0.42, dx=R, dy=0.2),                 # crossguard
    L('●', 0.96, '#6e7a74', s=0.46),                                # grey, sunken face
    L('◓', 1.08, '#7a4a20', s=0.5),                                 # the helm, rusted
    L('‥', 1.12, GHOST, s=0.32, dy=0.1, glow=1.4),                  # eyes
  ],
  'fallen_mage': [      # the Mage: robe gone grey-blue, hair gone white, a cracked wand burning green
    L('〜', 0.02, '#2a5a6a', s=0.9, dy=0.32, glow=0.6, shadow=0),
    L('八', 0.05, '#141c34', s=0.95, dy=0.18),                      # hem
    L('冂', 0.26, '#2e3c5e', s=0.82, dy=0.1),                       # the robe, faded
    L('彡', 0.30, '#141c34', s=0.52, dy=0.38),                      # torn hem
    L('〃', 0.40, '#5e6668', s=0.5, dy=0.3),                        # long hair, ash grey now
    L('大', 0.64, '#3e4c76', s=0.92, dy=-0.02),                     # sleeves
    L('丨', 0.72, '#2a1e34', s=0.52, dx=LH, dy=0.0, r=-15),         # the wand
    L('◆', 0.86, GHOST, s=0.16, dx=LH - 0.07, dy=-0.24, glow=1.4),  # its crystal, gone green
    L('◡', 0.78, '#7a6a38', s=0.5, dy=0.14, f='sym'),               # tarnished collar
    L('●', 0.96, '#b8c4c0', s=0.42),                                # bloodless face
    L('◓', 1.06, '#d8dcdc', s=0.48),                                # white hair over the crown
    L('‥', 1.10, GHOST, s=0.3, dy=0.1, glow=1.4),
  ],
  'fallen_amazon': [    # the Amazon: grey skin, a split quiver, a slack-strung bow
    L('〜', 0.02, '#3a5a3a', s=0.9, dy=0.32, glow=0.6, shadow=0),
    L('人', 0.15, '#2e2014', s=0.44, dy=0.62),                      # boots
    L('▮', 0.34, '#3a2414', s=0.46, dx=0.24, dy=-0.18, r=-30, f='sym'), # quiver
    L('〃', 0.38, '#8a8478', s=0.36, dx=0.36, dy=-0.4, r=-30),      # broken fletching
    L('▼', 0.40, '#2a2a2a', s=0.8, dy=0.12),                        # matted hair down her back
    L('◗', 0.42, '#4e3420', s=0.8, dy=0.5, r=-90, f='sym'),         # torn skirt over the hips
    L('▼', 0.46, '#8a9690', s=0.62, dy=0.3),                        # grey torso tapering to the waist
    L('一', 0.50, '#2e2014', s=0.36, dy=0.5),                       # belt
    L('⌒', 0.60, '#7e8a84', s=1.15, dy=0.1),                        # grey shoulders
    L('◗', 0.66, '#4e3420', s=0.5, dy=0.2, r=90, f='sym'),          # leather top
    L('弓', 0.74, '#5a4028', s=0.9, dx=LH - 0.04, dy=-0.04),        # the bow
    L('丨', 0.76, '#9aa4a0', s=0.6, dx=LH - 0.14, dy=0.0),          # slack string
    L('八', 0.90, '#2a2a2a', s=0.62, dy=0.16),                      # hair over her shoulders
    L('●', 0.96, '#7e8a84', s=0.44),                                # face
    L('◓', 1.06, '#2a2a2a', s=0.48),                                # dark hair, matted
    L('一', 1.10, '#5a2a20', s=0.4, dy=-0.04),                      # the headband, faded
    L('‥', 1.12, GHOST, s=0.32, dy=0.1, glow=1.4),
  ],
  'fallen_hook': [      # The Hook: silver arms tarnished dark, rope frayed, the hook dripping green
    L('〜', 0.02, '#2a5a5a', s=0.9, dy=0.32, glow=0.6, shadow=0),
    L('人', 0.05, '#1a1c22', s=0.62, dy=0.14),                      # legs
    L('冂', 0.24, '#26323a', s=0.62, dy=0.12),                      # slate coat
    L('彡', 0.28, '#141c22', s=0.44, dy=0.36),                      # tatters
    L('◯', 0.36, '#5a4a34', s=0.5, dx=-0.12, dy=-0.2),              # frayed coil of rope
    L('大', 0.62, '#5e666e', s=0.86, dy=-0.02),                     # silver arms, tarnished
    L('丨', 0.72, '#7a7a6a', s=0.9, dx=R, dy=-0.1),                 # his sword
    L('丨', 0.74, '#5a6068', s=0.44, dx=LH, dy=-0.12),              # the hook's shank
    L('◡', 0.78, '#6e767e', s=0.36, dx=LH - 0.08, dy=0.08, f='sym'), # the J
    L('▲', 0.82, GHOST, s=0.12, dx=LH - 0.2, dy=-0.02, glow=1.2),   # barb, glowing
    L('●', 0.96, '#7e8a84', s=0.38),                                # face
    L('◓', 1.06, '#101216', s=0.44),                                # hood
    L('‥', 1.10, GHOST, s=0.3, dy=0.1, glow=1.4),
  ],
  'fallen_monk': [      # the Monk: robe bleached to rags, wraps grave-stained, the beads glowing green
    L('〜', 0.02, '#4a5a2a', s=0.9, dy=0.32, glow=0.6, shadow=0),
    L('人', 0.05, '#221a16', s=0.66, dy=0.14),                      # legs
    L('凵', 0.26, '#6a4a2a', s=0.92, dy=0.1),                       # the robe, faded
    L('彡', 0.30, '#3a2a1a', s=0.5, dy=0.36),                       # tatters
    L('大', 0.60, '#7e8a84', s=1.04, dy=-0.02),                     # ashen arms
    L('ノ', 0.64, '#8a6a3a', s=0.62, dy=0.08),                      # the shoulder drape
    L('●', 0.70, '#8a8a74', s=0.24, dx=R, dy=0.16),                 # stained wraps
    L('●', 0.70, '#8a8a74', s=0.24, dx=LH, dy=0.16),
    L('◡', 0.80, '#2a3a2a', s=0.5, dy=0.14, f='sym'),               # beads
    L('・', 0.82, GHOST, s=0.14, dy=0.32, glow=1.2),                # the guru bead, gone green
    L('●', 0.96, '#7e8a84', s=0.42),                                # grey shaven head
    L('‥', 1.04, GHOST, s=0.3, dy=0.1, glow=1.4),
  ],
}
FALLEN['revenant'] = FALLEN['fallen_warrior']   # the codex entry (and any Revenant without a hero)
MONSTERS.update(FALLEN)

MON_ZOOM = {'rimejarl': 1.6, 'mothercap': 1.6, 'bellowsking': 1.6, 'ogre': 1.25, 'wolf': 1.05, 'warden': 1.6, 'hatch': 0.9, 'wriggler': 0.95, 'skel': 1.15, 'archer': 1.05,
            'scarab': 0.85, 'colossus': 1.25, 'pharaoh': 1.6, 'locusts': 1.05}

# ------------------------------------------------------------------ ITEMS
# lying on the ground: small (about 0.6-0.8 tile), mostly at an angle
ITEMS = {
  'wand': [
    L('丨', 0.06, '#4a3058', s=0.6, r=45),
    L('一', 0.10, '#c0a060', s=0.18, r=45, dx=-0.04, dy=0.04),
    L('◇', 0.12, '#9ad8ff', s=0.24, dx=0.2, dy=-0.2, glow=0.6),
    L('◆', 0.16, '#60c8ff', s=0.16, dx=0.2, dy=-0.2, glow=1.3),
  ],
  # relics (hero power-ups)
  'focus': [   # Focus Crystal: a faceted shard on a little silver mount
    L('凵', 0.04, '#9aa4ae', s=0.5, dy=0.16),
    L('◆', 0.12, '#2a7ab0', s=0.6),
    L('◇', 0.18, '#9ad8ff', s=0.62, glow=0.6),
    L('・', 0.24, '#ffffff', s=0.18, dx=-0.1, dy=-0.12, glow=1.0),
  ],
  'vessel': [  # Mana Vessel: a stoppered flask of blue light
    L('●', 0.06, '#1a3a7a', s=0.62, dy=0.08),
    L('●', 0.12, '#3a7ae0', s=0.5, dy=0.08, glow=0.8),
    L('口', 0.20, '#c0a060', s=0.22, dy=-0.26),
    L('・', 0.22, '#c0e8ff', s=0.2, dx=-0.08, dy=0.0, glow=1.0),
  ],
  'huntknife': [  # Huntress Knife: a curved skinning knife with a bound grip
    L('ノ', 0.06, '#d8e0e8', s=0.62, dx=0.1, dy=-0.1, glow=0.2),
    L('三', 0.10, '#8a5428', s=0.24, r=45, dx=-0.16, dy=0.16),
    L('〃', 0.12, '#c03020', s=0.2, dx=-0.26, dy=0.26),
  ],
  'bandolier': [  # Bandolier: a leather belt of dagger sheaths
    L('ノ', 0.04, '#6a3e1a', s=0.85),
    L('川', 0.10, '#3a2010', s=0.42, r=-40),
    L('丨', 0.14, '#d8e0e8', s=0.24, dx=-0.12, dy=-0.1, glow=0.2),
    L('丨', 0.14, '#d8e0e8', s=0.24, dx=0.06, dy=0.06, glow=0.2),
    L('・', 0.16, '#e0b040', s=0.16, dx=0.24, dy=0.24),
  ],
  'barbline': [  # Barbed Line (The Hook): a wooden spool paying out a long steel line set with barbs
    L('●', 0.04, '#3a2410', s=0.46, dx=-0.22, dy=0.22),                # spool body
    L('◯', 0.08, '#8a5a2a', s=0.48, dx=-0.22, dy=0.22),                # spool flange
    L('◯', 0.10, '#b8c2cc', s=0.3, dx=-0.22, dy=0.22),                 # steel line wound on
    L('｜', 0.09, '#c4ced8', s=0.9, r=45, dx=0.1, dy=-0.1),            # the line, paid out long
    L('く', 0.12, '#e8eef5', s=0.2, r=-135, dx=0.02, dy=-0.02),        # barbs along it, hooked back
    L('く', 0.12, '#e8eef5', s=0.2, r=-135, dx=0.17, dy=-0.17),
    L('く', 0.12, '#e8eef5', s=0.2, r=-135, dx=0.32, dy=-0.32),
    L('▲', 0.15, '#ff6b4d', s=0.18, r=45, dx=0.42, dy=-0.42, glow=1.0),  # red-hot barbed tip
  ],
  'reel': [  # Reel Strike (The Hook): an iron winch reel with a crank, a strike spark flying off it
    L('●', 0.04, '#2a2c30', s=0.66),                                   # drum
    L('◯', 0.08, '#b8c2cc', s=0.68),                                   # steel rim
    L('米', 0.10, '#6e737a', s=0.46),                                  # spokes
    L('●', 0.12, '#d8e0e8', s=0.16),                                   # hub
    L('一', 0.12, '#8a5428', s=0.4, r=45, dx=0.24, dy=0.24),           # crank arm
    L('●', 0.15, '#e0a050', s=0.16, dx=0.38, dy=0.38),                 # crank knob
    L('✦', 0.18, '#ff8a4d', s=0.34, dx=-0.28, dy=-0.3, f='sym', glow=1.2),  # the strike
  ],
  'ironpalm': [  # Iron Palm (The Monk): a forged iron hand-seal, gold-riveted, ringed by a shockwave
    L('◯', 0.02, '#a07018', s=0.9, glow=0.6, shadow=0),                # shockwave ring on the floor
    L('●', 0.05, '#2a2c30', s=0.66),                                   # iron disc
    L('◯', 0.08, '#8a9098', s=0.66),                                   # its rim
    L('手', 0.10, '#5a5e66', s=0.5),                                   # the hand, forged deep
    L('手', 0.14, '#d8e0e8', s=0.46, glow=0.2),                         # its polished face
    L('・', 0.15, '#ffd050', s=0.12, dx=-0.23, dy=0.0, glow=0.8),       # gold rivets
    L('・', 0.15, '#ffd050', s=0.12, dx=0.23, dy=0.0, glow=0.8),
  ],
  'crane': [  # Crane Feather (The Monk): a long white flight feather, black-tipped, its quill tied with a red cord
    L('｜', 0.04, '#a89f88', s=1.0, r=12, dx=-0.04, dy=0.06),           # quill, poking out below
    L('◆', 0.06, '#dcd6c6', s=0.5, dx=-0.06, dy=0.15),                # the vane, overlapping
    L('◆', 0.08, '#f2efe6', s=0.54, dx=-0.02, dy=0.01),                #   diamonds so its edges
    L('◆', 0.10, '#fbf9f2', s=0.46, dx=0.02, dy=-0.13, glow=0.12),      #   notch like barbs
    L('◆', 0.12, '#1a1a1c', s=0.28, dx=0.05, dy=-0.27),                 # black tip
    L('｜', 0.13, '#c8c0a8', s=0.62, r=12, dx=0.0, dy=-0.06),           # quill down the middle
    L('〃', 0.13, '#c03020', s=0.2, dx=-0.13, dy=0.4),                 # red cord on the quill
    L('●', 0.15, '#ff3a2a', s=0.13, dx=-0.18, dy=0.44, glow=1.0),      # red crown bead
  ],
  # enchantments: a rune-cut stone with the element bound inside it, glowing
  'ench_fire': [   # Flame Enchantment: a charred stone, a flame caught in its heart
    L('●', 0.04, '#2a140a', s=0.66, dy=0.06),
    L('◯', 0.08, '#6b3018', s=0.7, dy=0.06),
    L('火', 0.14, '#ff731f', s=0.46, glow=1.3),
    L('・', 0.20, '#ffeb38', s=0.16, dx=0.06, dy=-0.1, glow=1.4),
    L('丶', 0.22, '#ffb040', s=0.14, dx=-0.14, dy=-0.2, glow=1.0),
  ],
  'ench_shock': [  # Storm Enchantment: slate split by a caught bolt
    L('●', 0.04, '#16182a', s=0.66, dy=0.06),
    L('◯', 0.08, '#3a4a70', s=0.7, dy=0.06),
    L('乙', 0.14, '#ffeb38', s=0.46, glow=1.5),
    L('✦', 0.20, '#fffbe0', s=0.22, dx=0.22, dy=-0.22, f='sym', glow=1.4),
    L('・', 0.20, '#9ad8ff', s=0.14, dx=-0.2, dy=0.16, glow=1.0),
  ],
  'ench_poison': [  # Venom Enchantment: mossy stone weeping green
    L('●', 0.04, '#122414', s=0.66, dy=0.06),
    L('◯', 0.08, '#3d6b47', s=0.7, dy=0.06),
    L('〜', 0.14, '#9ec759', s=0.44, dy=0.06, glow=1.3),
    L('・', 0.18, '#c8f070', s=0.18, dx=0.16, dy=0.22, glow=1.2),
    L('・', 0.18, '#9ec759', s=0.13, dx=-0.18, dy=0.28, glow=1.0),
  ],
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
  'scythe': [   # Scythe: a long snath and a curved blade
    L('丨', 0.06, '#7a5230', s=0.95, r=45),
    L('⌒', 0.12, '#c8d0d8', s=0.5, dx=0.22, dy=-0.3, r=25, glow=0.2),
    L('・', 0.14, '#ffffff', s=0.08, dx=0.02, dy=-0.36, glow=0.6),
  ],
  'rapier': [   # Rapier: a needle blade and a gold cup guard
    L('｜', 0.06, '#e8eef5', s=0.95, r=45, dx=0.1, dy=-0.1, glow=0.3),
    L('◡', 0.10, '#e0b040', s=0.3, r=45, dx=-0.2, dy=0.2, f='sym'),
    L('・', 0.12, '#f2ad33', s=0.14, dx=-0.27, dy=0.27),
  ],
  'flail': [   # Flail: a handle, a chain and a spiked ball
    L('丨', 0.06, '#6b4226', s=0.5, r=30, dx=-0.18, dy=0.18),
    L('〜', 0.09, '#9aa4ae', s=0.3, r=45, dx=0.0, dy=-0.02),
    L('●', 0.12, '#5a5f66', s=0.32, dx=0.2, dy=-0.2),
    L('米', 0.15, '#a8b0b8', s=0.42, dx=0.2, dy=-0.2),
  ],
  'whip': [   # Whip: a coiled lash
    L('の', 0.06, '#8a5a2a', s=0.62),
    L('丨', 0.09, '#4a2c18', s=0.3, r=45, dx=-0.24, dy=0.24),
    L('丿', 0.10, '#a0703a', s=0.26, dx=0.26, dy=0.2),
  ],
  'warpick': [   # Warpick: a haft and a spiked pick head
    L('丨', 0.06, '#6b4226', s=0.85, r=30),
    L('丁', 0.12, '#7a7f86', s=0.5, r=30, dx=0.18, dy=-0.28),
    L('・', 0.14, '#e8eef5', s=0.1, dx=0.36, dy=-0.36, glow=0.4),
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
  'maul': [   # Maul: a long haft with a banded iron block
    L('丨', 0.04, '#6b4226', s=0.8, r=45),
    L('■', 0.08, '#6e737a', s=0.36, dx=0.22, dy=-0.22, r=45),
    L('一', 0.11, '#9aa4ae', s=0.38, dx=0.22, dy=-0.22, r=45),
    L('・', 0.13, '#e8eef5', s=0.1, dx=0.28, dy=-0.3, glow=0.5),
  ],
  'bolas': [   # Bolas: three weights on knotted cords
    L('人', 0.04, '#8a5a2a', s=0.56),
    L('●', 0.07, '#5a5a60', s=0.22, dx=-0.24, dy=0.2),
    L('●', 0.07, '#5a5a60', s=0.22, dx=0.24, dy=0.2),
    L('●', 0.07, '#5a5a60', s=0.22, dy=-0.26),
    L('・', 0.09, '#c8d0d8', s=0.08, dx=-0.27, dy=0.16, glow=0.4),
    L('・', 0.09, '#c8d0d8', s=0.08, dx=0.21, dy=0.16, glow=0.4),
  ],
  'smoke': [   # Smoke Bomb: a black clay ball with a lit fuse
    L('●', 0.04, '#2a2a2e', s=0.46),
    L('一', 0.07, '#6e737a', s=0.4),
    L('丿', 0.09, '#8a5a2a', s=0.2, dx=0.12, dy=-0.24),
    L('火', 0.12, '#ff9030', s=0.16, dx=0.18, dy=-0.34, glow=1.2),
  ],
  'poison': [   # Poison Bomb: the smoke bomb's venomous cousin, a green-glassed ball, fuse lit green
    L('●', 0.04, '#24381f', s=0.46),
    L('●', 0.07, '#6b9e3d', s=0.26, dx=-0.06, dy=0.04, glow=0.3),
    L('一', 0.08, '#9ec759', s=0.4),
    L('丿', 0.09, '#8a5a2a', s=0.2, dx=0.12, dy=-0.24),
    L('火', 0.12, '#b3ff59', s=0.16, dx=0.18, dy=-0.34, glow=1.2),
  ],
  'lantern': [   # Hooded Lantern: iron frame, amber glass, hood up
    L('■', 0.04, '#3a2a1a', s=0.42),
    L('回', 0.08, '#ffb040', s=0.4, glow=0.8),
    L('冂', 0.12, '#4a4a50', s=0.46),
    L('▲', 0.16, '#3a3a40', s=0.3, dy=-0.22),
    L('・', 0.18, '#fff0a0', s=0.14, glow=1.2),
  ],
  'pick': [   # Pickaxe: a curved iron head on an ash handle
    L('丨', 0.04, '#8a5a2a', s=0.72, r=-30),
    L('⌒', 0.08, '#9aa4ae', s=0.62, dx=0.14, dy=-0.26, r=-30),
    L('▲', 0.10, '#c8d0d8', s=0.12, dx=-0.12, dy=-0.36, r=-120),
    L('・', 0.12, '#ffffff', s=0.08, dx=0.2, dy=-0.34, glow=0.6),
  ],
  'mirror': [   # Bronze Mirror: a polished disc in a gilt rim
    L('●', 0.04, '#8a5a20', s=0.6),
    L('◯', 0.07, '#e0b040', s=0.64),
    L('●', 0.10, '#f6d890', s=0.36, dx=-0.04, dy=-0.04, glow=0.4),
    L('・', 0.13, '#ffffff', s=0.12, dx=-0.12, dy=-0.12, glow=1.0),
  ],
  'snarekit': [   # Snare Kit: a leather roll, a coil of wire and pliers
    L('■', 0.04, '#6b4226', s=0.52, r=20),
    L('一', 0.07, '#3a2414', s=0.5, r=20, dy=0.06),
    L('◯', 0.09, '#9aa4ae', s=0.28, dx=0.18, dy=-0.12),
    L('十', 0.11, '#c8d0d8', s=0.22, dx=-0.16, dy=-0.1, r=30),
  ],
  'snare_spike': [   # a sprung-jaw trap, kept: spikes
    L('凵', 0.04, '#6e737a', s=0.5),
    L('一', 0.06, '#3a3a40', s=0.5, dy=0.12),
    L('▲', 0.09, '#e83a30', s=0.14, dx=-0.12, dy=-0.06),
    L('▲', 0.09, '#e83a30', s=0.14, dx=0.12, dy=-0.06),
  ],
  'snare_dart': [   # ...a dart tube
    L('凵', 0.04, '#6e737a', s=0.5),
    L('一', 0.06, '#3a3a40', s=0.5, dy=0.12),
    L('丨', 0.09, '#9ec65a', s=0.3, dy=-0.08, glow=0.3),
  ],
  'snare_alarm': [   # ...a little bell
    L('凵', 0.04, '#6e737a', s=0.5),
    L('一', 0.06, '#3a3a40', s=0.5, dy=0.12),
    L('◓', 0.09, '#ffd050', s=0.26, dy=-0.06, glow=0.5),
  ],
  'salt': [   # Grave Salt: a tied linen pouch, grains spilling
    L('●', 0.04, '#d8d0c0', s=0.42),
    L('〃', 0.07, '#8a7a60', s=0.2, dy=-0.2),
    L('・', 0.08, '#ffffff', s=0.08, dx=0.26, dy=0.14, glow=0.6),
    L('・', 0.08, '#ffffff', s=0.07, dx=0.32, dy=0.02, glow=0.6),
    L('・', 0.08, '#ffffff', s=0.06, dx=0.2, dy=0.26, glow=0.6),
  ],
  'ankh': [   # Ankh: gold, warm with borrowed life
    L('☥', 0.06, '#a07018', s=0.74, f='sym'),
    L('☥', 0.10, '#ffd050', s=0.64, f='sym', glow=0.8),
  ],
  'grapple': [   # Silver Grapple (The Hook's own): a bright silver J-hook on a tarred line
    L('◯', 0.04, '#6a4a28', s=0.56, dx=-0.14, dy=0.12),            # tarred line coiled
    L('◯', 0.06, '#8a6a40', s=0.36, dx=-0.14, dy=0.12),
    L('〜', 0.08, '#8a6a40', s=0.34, dx=0.06, dy=-0.2, r=-20),       # line running to the ring
    L('◯', 0.10, '#d8e0e8', s=0.16, dx=0.22, dy=-0.34),            # ring
    L('丨', 0.10, '#c4ced8', s=0.4, dx=0.24, dy=-0.1),              # silver shank
    L('◡', 0.12, '#d8e0e8', s=0.34, dx=0.15, dy=0.1, f='sym'),      # the curve
    L('▲', 0.13, '#ffffff', s=0.12, dx=0.04, dy=-0.0, glow=0.5),   # barb
    L('・', 0.16, '#ffffff', s=0.1, dx=0.26, dy=-0.2, glow=1.0),    # glint
  ],
  'hook': [   # Grappling Hook: a coil of rope tied to an iron J-hook
    L('◯', 0.04, '#8a5a2a', s=0.6, dx=-0.12, dy=0.1),             # rope coil
    L('◯', 0.06, '#b07a40', s=0.4, dx=-0.12, dy=0.1),
    L('丿', 0.08, '#b07a40', s=0.3, dx=0.08, dy=-0.12, r=-30),      # rope running to the ring
    L('◯', 0.10, '#9aa4ae', s=0.14, dx=0.2, dy=-0.32),             # ring
    L('丨', 0.10, '#9aa4ae', s=0.36, dx=0.26, dy=-0.12),            # shank
    L('◡', 0.12, '#9aa4ae', s=0.32, dx=0.17, dy=0.06, f='sym'),     # the curve
    L('▲', 0.13, '#c8d0d8', s=0.1, dx=0.08, dy=-0.04),             # barb point
    L('・', 0.16, '#ffffff', s=0.08, dx=0.28, dy=-0.2, glow=0.8),   # glint
  ],
  'pack': [   # Delver's Pack: leather pack with a bedroll strapped on top
    L('■', 0.04, '#6b4226', s=0.6),                                 # leather body
    L('冖', 0.08, '#8a5a2a', s=0.6, dy=0.04),                       # flap
    L('丨', 0.10, '#3a2414', s=0.56, dx=-0.16, dy=0.04),            # straps
    L('丨', 0.10, '#3a2414', s=0.56, dx=0.16, dy=0.04),
    L('・', 0.12, '#e0b040', s=0.12, dx=-0.16, dy=0.12, glow=0.4),  # brass buckles
    L('・', 0.12, '#e0b040', s=0.12, dx=0.16, dy=0.12, glow=0.4),
    L('一', 0.14, '#d8c8a0', s=0.72, dy=-0.3),                      # bedroll
    L('一', 0.16, '#b8a478', s=0.72, dy=-0.26),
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
  'sundisk': [
    L('◯', 0.06, '#c08020', s=0.9, glow=0.4),
    L('●', 0.10, '#ffd040', s=0.74, glow=0.8),
    L('☉', 0.16, '#fff0a0', s=0.5, f='sym', glow=1.2),
    L('▽', 0.12, '#3a6ac0', s=0.34, dy=0.42),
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

# glyphs that live in the DejaVu (sym) font rather than Noto CJK
SYM = set('∷⁘∴∧∨≡◗✦☥◬❄✧')
def font(g): return 'sym' if g in SYM else 'cjk'

# ---- Level 2 sandstone. Walls are dressed blocks; about half carry a painted
# band of hieroglyphs (eye, bird, feather, king, sun, water, jackal, snake, ankh)
# in lapis, red ochre, gold or turquoise.
SAND_WALL = {   # block glyphs, block tints, chance of painted glyphs, cap glyphs, cap tint
    'desert':     (['田', '皿', '目', '田'], ['#b8945a', '#c8a46a', '#a8844e', '#d4b07a'], 0.40, ['亠', '冖', '田', '皿'], '#ecd29c'),
    'tomb':       (['田', '皿', '目', '田'], ['#a07c48', '#b08a52', '#946e3e', '#bc9658'], 0.55, ['亠', '冖', '田', '皿'], '#e4c890'),
    'necropolis': (['回', '皿', '目', '田'], ['#94704a', '#a47c52', '#86643e', '#ae8a5a'], 0.50, ['亠', '冖', '回', '皿'], '#dcc08a'),
    'sandcave':   (['岩', '山', '岩', '石'], ['#9a7646', '#aa844e', '#8a683e', '#b8925a'], 0.15, ['山', '■', '◆', '■', '岩'], '#d8b880'),
    'sunvault':   (['田', '回', '目', '田'], ['#a87e3c', '#b88c46', '#9a7234', '#c49a50'], 0.65, ['亠', '冖', '田', '回'], '#f0d090'),
}
HIERO = ['目', '鸟', '羽', '王', '日', '水', '犬', '蛇', '☥', '☉']
PAINT = ['#3a6ad0', '#d0502e', '#f0c040', '#40c0b0']

def sand_wall(biome, seed):
    r = _r(seed + 101)
    glyphs, cols, band, tops, cap = SAND_WALL[biome]
    lay = []
    for i, z in enumerate([0.0, 0.33, 0.66, 1.0, 1.33, 1.66]):
        lay.append(L(r.choice(glyphs), z, cols[(i + seed) % 4], shadow=0.35))
    painted = r.random() < band
    if biome == 'sunvault' and r.random() < 0.25:
        lay.append(L('■', 1.95, cap, s=0.9, shadow=0.4))
        lay.append(L('☉', 1.99, '#ffd040', s=0.75, shadow=0, glow=0.6))
    elif painted:
        # a painted panel on the wall top: one glyph in lapis, ochre, gold or turquoise
        g = r.choice(HIERO)
        lay.append(L('■', 1.95, cap, s=0.9, shadow=0.4))
        lay.append(L(g, 1.99, r.choice(PAINT), s=0.66, f=font(g), shadow=0, glow=0.15))
    else:
        lay.append(L(r.choice(tops), 1.95, cap, s=1.0, shadow=0.4))
    return lay

SAND_FLOOR = {  # base marks, tints, accents, accent colours, accent glow
    'desert':     (['〜', '～', 'ミ', '丶', '冫', '〃'], ['#8a7040', '#9a7c48', '#a88a52', '#7c6438'], ['・', '◇', '', '', '', ''], ['#f0e0c0', '#e8a0a0', '#c8c0b0'], 0),
    'beach':      (['〜', '～', '〃', '丶'], ['#a89a74', '#b8a880', '#9a8c66'], ['◇', '・', '', ''], ['#f0a0b0', '#ffffff', '#f0d0a0'], 0),
    'tomb':       (['∷', '﹕', '丶', '∴', '⁘'], ['#4a3c26', '#54442c', '#463822'], ['☉', '◊', '', '', ''], ['#c89a3a', '#40a0a0'], 0.3),
    'necropolis': (['冫', '丶', '∷', '﹕', '⁘'], ['#463626', '#4e3c2a', '#40322a'], ['☥', '、', '', ''], ['#c89a3a', '#8a7a60'], 0.2),
    'sandcave':   (['∴', 'ヾ', '丶', '⁘', '冫', '〜'], ['#5a4630', '#64503a', '#4e3e2a'], ['・', '。', '', ''], ['#e0b040', '#9ec759'], 0.5),
    'sunvault':   (['回', '∷', '⁘', '◊'], ['#5a4424', '#64502c', '#4e3a20'], ['☉', '・', ''], ['#ffd040'], 0.6),
}

def sand_floor(biome, seed):
    r = _r(seed + 57)
    base, tints, accs, accc, glow = SAND_FLOOR[biome]
    b = r.choice(base)
    lay = [L(b, 0.0, r.choice(tints), s=0.8, f=font(b), shadow=0.3)]
    if biome in ('desert', 'beach'):  # open sand: a solid ground tone under the ripples
        tone = r.choice(['#3a2e1c', '#36291a', '#3e301e']) if biome == 'desert' else r.choice(['#3c3a32', '#38362e'])
        lay.insert(0, L('■', -0.02, tone, s=1.45, shadow=0))
        b2 = r.choice(base)
        lay.append(L(b2, 0.02, r.choice(tints), s=0.6, f=font(b2), dx=r.uniform(-0.25, 0.25), dy=r.uniform(-0.25, 0.25), shadow=0.3))
    a = r.choice(accs)
    if a:
        lay.append(L(a, 0.04, r.choice(accc), s=0.32, f=font(a), dx=r.uniform(-0.22, 0.22), dy=r.uniform(-0.22, 0.22), shadow=0.3, glow=glow))
    return lay

def dune(seed):  # a long sand ridge: square masses merge with neighbours, a lit crest on top
    r = _r(seed + 3)
    h = r.uniform(0.0, 0.35)
    return [
        L('■', 0.0, '#5a4428', s=1.1, shadow=0),
        L('■', 0.22, '#7a5e36', s=1.06, shadow=0.25),
        L('■', 0.42 + h * 0.5, '#9a7a46', s=1.0, dy=0.04, shadow=0.25),
        L('■', 0.60 + h, '#b8945a', s=0.92, dy=0.02, shadow=0.2),
        L('〜', 0.66 + h, '#f0d8a2', s=0.95, dy=-0.12, shadow=0),
        L(r.choice(['丶', '〃', '']) or '丶', 0.68 + h, '#d8bc84', s=0.4, dx=r.uniform(-0.2, 0.2), dy=r.uniform(0, 0.25), shadow=0),
    ]

def palm(seed):
    r = _r(seed + 11)
    lean = r.uniform(-0.2, 0.2)
    return [
        L('丿', 0.05, '#5a3a1e', s=0.7),
        L('丨', 0.45, '#7a5030', s=0.8, dx=lean * 0.3),
        L('丨', 0.9, '#8a5c34', s=0.8, dx=lean * 0.6),
        L('丨', 1.35, '#9a6a3c', s=0.75, dx=lean),
        L('●', 1.7, '#7a4a20', s=0.32, dx=lean + 0.1, dy=0.08),
        L('米', 1.8, '#2e6a3a', s=1.75, dx=lean),
        L('艹', 2.0, '#4a9a50', s=1.2, dx=lean, r=r.uniform(-30, 30)),
        L('ミ', 2.1, '#8ac860', s=0.7, dx=lean + r.uniform(-0.2, 0.2), r=r.uniform(0, 90)),
    ]

def torch_sand():  # a bronze sconce on a sandstone wall
    return [L('凵', 2.05, '#c08a30', s=0.45), L('火', 2.35, '#ff8a1f', s=0.6, glow=1.0), L('灬', 2.5, '#ffe080', s=0.4, glow=1.0)]

def wall(biome, seed):
    if biome in SAND_WALL: return sand_wall(biome, seed)
    if biome in NEW_WALL: return new_wall(biome, seed)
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
    if biome in SAND_FLOOR: return sand_floor(biome, seed)
    if biome in NEW_FLOOR: return new_floor(biome, seed)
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
  # Dark Altar: a black basalt slab on a two-step dais, blood pooled in a groove across
  # it, a horned skull idol behind with burning red eyes, two bone candles, and a
  # summoning ring smouldering on the floor. 'altar_cold' is the same once used: unlit.
  'altar': [
    L('◯', 0.02, '#7a0c16', s=1.3, f='sym', glow=0.7, shadow=0),   # summoning ring on the floor
    L('◇', 0.03, '#a0141c', s=0.32, dy=0.46, f='sym', glow=0.6, shadow=0),  # a sigil at its foot
    L('■', 0.06, '#18161a', s=1.02),                                # bottom step, obsidian
    L('■', 0.18, '#211e24', s=0.86),                                # top step
    L('■', 0.32, '#2a262e', s=0.72, dy=0.04),                       # the altar's block
    L('■', 0.48, '#3c3740', s=0.8, dy=0.04),                        # the slab
    L('●', 0.50, '#7a0a14', s=0.3, dx=0.1, dy=0.14, glow=0.4),      # blood pooled on the slab
    L('●', 0.50, '#7a0a14', s=0.18, dx=-0.1, dy=0.04, glow=0.4),
    L('●', 0.50, '#7a0a14', s=0.1, dx=-0.22, dy=0.2, glow=0.4),     # a spatter
    L('・', 0.51, '#e8303a', s=0.14, dx=0.06, dy=0.1, glow=0.8),     # its wet shine
    L('｜', 0.60, '#d8d0b8', s=0.3, dx=-0.4, dy=-0.16),             # bone candles
    L('｜', 0.60, '#d8d0b8', s=0.3, dx=0.4, dy=-0.16),
    L('●', 0.74, '#ff3a24', s=0.17, dx=-0.4, dy=-0.28, glow=1.3),   # their red flames
    L('●', 0.74, '#ff3a24', s=0.17, dx=0.4, dy=-0.28, glow=1.3),
    L('の', 0.78, '#6a5a4c', s=0.3, dx=-0.24, dy=-0.3, flip=True),  # ram horns, curling
    L('の', 0.78, '#6a5a4c', s=0.3, dx=0.24, dy=-0.3),
    L('●', 0.84, '#d8cfb6', s=0.32, dy=-0.26),                      # the skull
    L('▼', 0.86, '#d8cfb6', s=0.26, dy=-0.14, f='sym'),             # its long jaw
    L('‥', 0.90, '#ff2020', s=0.3, dy=-0.27, glow=1.4),             # its burning eyes
  ],
  'altar_cold': [
    L('■', 0.06, '#18161a', s=1.02),
    L('■', 0.18, '#211e24', s=0.86),
    L('■', 0.32, '#2a262e', s=0.72, dy=0.04),
    L('■', 0.48, '#3c3740', s=0.8, dy=0.04),
    L('●', 0.50, '#3a1a16', s=0.3, dx=0.1, dy=0.14),                # dried blood
    L('●', 0.50, '#3a1a16', s=0.18, dx=-0.1, dy=0.04),
    L('●', 0.50, '#3a1a16', s=0.1, dx=-0.22, dy=0.2),
    L('｜', 0.60, '#8a8478', s=0.3, dx=-0.4, dy=-0.16),             # snuffed candles
    L('｜', 0.60, '#8a8478', s=0.3, dx=0.4, dy=-0.16),
    L('の', 0.78, '#3e3632', s=0.3, dx=-0.24, dy=-0.3, flip=True),
    L('の', 0.78, '#3e3632', s=0.3, dx=0.24, dy=-0.3),
    L('●', 0.84, '#8a8478', s=0.32, dy=-0.26),
    L('▼', 0.86, '#8a8478', s=0.26, dy=-0.14, f='sym'),
    L('‥', 0.90, '#1a1416', s=0.3, dy=-0.27),                       # dead eyes
  ],
  # Grave: where a fallen hero lies (game.lua FALLEN). A heaped mound of dug earth,
  # a weathered round-topped headstone carved with a cross, the dead hero's sword
  # driven into the mound, and a sick green mist seeping from the soil.
  'grave': [
    L('〜', 0.03, GHOST, s=0.46, dx=-0.18, dy=0.36, glow=0.8, shadow=0),  # grave-mist seeping out
    L('〜', 0.03, GHOST, s=0.36, dx=0.26, dy=0.3, glow=0.8, shadow=0),
    L('●', 0.06, '#2e2216', s=0.56, dy=0.26),                       # the mound, heaped long
    L('●', 0.08, '#3a2a1c', s=0.56, dy=0.08),
    L('■', 0.18, '#4e4c56', s=0.42, dy=-0.3),                       # the headstone
    L('■', 0.38, '#5c5a64', s=0.42, dy=-0.3),
    L('■', 0.56, '#6a6872', s=0.42, dy=-0.3),
    L('●', 0.66, '#76747e', s=0.42, dy=-0.38),                      # its rounded top
    L('十', 0.70, '#34323a', s=0.2, dy=-0.34),                      # the carved cross
    L('・', 0.71, '#5a8a4a', s=0.14, dx=-0.15, dy=-0.2),            # moss
    L('・', 0.71, '#4a7a3a', s=0.1, dx=0.14, dy=-0.44),
    L('丨', 0.28, '#9a9aa2', s=0.4, dx=0.28, dy=0.16, r=20),        # the dead hero's sword, driven in
    L('一', 0.44, '#7a5a30', s=0.22, dx=0.31, dy=0.1, r=20),        # its crossguard
    L('●', 0.52, '#c8a040', s=0.09, dx=0.32, dy=0.06, glow=0.3),    # pommel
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

TERRAIN.update({
  # ---- Level 2 surface
  'sea': [
    L('〜', -0.9, '#0c2448', s=1.0),
    L('～', -0.6, '#16406e', s=0.95, dx=0.1),
    L('〜', -0.35, '#225c94', s=0.85),
  ],
  'surf': [
    L('〜', -0.6, '#184a78', s=1.0),
    L('～', -0.35, '#2a74a8', s=0.9, dx=-0.08),
    L('〜', -0.18, '#4aa0c8', s=0.8),
  ],
  'foam': [L('〜', -0.04, '#f2f6f0', s=1.05), L('～', -0.02, '#d8eef0', s=0.8, dy=0.18), L('・', 0.0, '#ffffff', s=0.16, dx=0.25, glow=0.5)],
  'pyramid_block': [L('■', 0.0, '#9a7a48', s=1.3, shadow=0)],
  'pyramid_cap': [L('■', 0.0, '#d4b07a', s=1.28, shadow=0.45), L('二', 0.02, '#f0daa8', s=0.9, shadow=0)],
  'pyramid_tip': [L('▲', 0.0, '#ffd040', s=0.8, glow=0.7), L('・', 0.25, '#ffffff', s=0.2, glow=1.0)],
  'obelisk': [
    L('■', 0.05, '#8a6c40', s=0.75),
    L('■', 0.50, '#b08c58', s=0.5),
    L('■', 0.95, '#c09c62', s=0.46),
    L('☥', 1.05, '#2f5fa8', s=0.36, f='sym'),
    L('■', 1.40, '#d0ac72', s=0.42),
    L('鸟', 1.50, '#b0402a', s=0.3),
    L('■', 1.85, '#e0bc82', s=0.38),
    L('▲', 2.20, '#ffd040', s=0.44, glow=0.7),
  ],
  'statue': [  # a seated king (or sphinx) in striped headdress
    L('凵', 0.06, '#8a6c40', s=1.05),
    L('■', 0.30, '#b8945a', s=0.85),
    L('大', 0.60, '#d4b07a', s=1.0),
    L('∩', 1.02, '#3a6ad0', s=0.78),
    L('三', 1.06, '#f0c040', s=0.55),
    L('●', 1.12, '#d4b07a', s=0.44),
    L('‥', 1.16, '#2a1a08', s=0.24),
    L('丨', 1.10, '#e0b040', s=0.24, dy=0.28),
  ],
  'brazier': [  # bronze fire bowl on a stand
    L('凵', 0.06, '#4a3418', s=0.7),
    L('丨', 0.30, '#8a6030', s=0.32),
    L('凵', 0.55, '#c08a30', s=0.85),
    L('火', 0.80, '#ff731f', s=0.72, glow=1.0),
    L('灬', 0.96, '#ffd060', s=0.5, glow=1.0),
  ],
  'tombdoor': [  # the great pyramid's door: the way down from the island
    L('囗', 0.04, '#8a6c40', s=1.0),
    L('■', 0.30, '#020202', s=0.72, shadow=0),
    L('三', 0.40, '#c08a28', s=0.42, dy=0.16, glow=0.6),
    L('▼', 0.42, '#ffeb38', s=0.2, dy=0.02, glow=1.2),
    L('冂', 0.95, '#d4b07a', s=1.05),
    L('三', 1.20, '#2f5fa8', s=0.7),
    L('☉', 1.40, '#ffd040', s=0.42, glow=0.6),
  ],
  # ---- sandstone versions of familiar tiles (render.lua uses <tile>_sand in sandy biomes)
  'pillar_sand': [  # painted lotus column
    L('口', 0.06, '#9a7a4a', s=0.95),
    L('目', 0.40, '#c8a46a', s=0.7),
    L('三', 0.70, '#2f5fa8', s=0.55),
    L('目', 0.95, '#c8a46a', s=0.7),
    L('三', 1.20, '#b0402a', s=0.55),
    L('✿', 1.55, '#40a0a0', s=0.95),
    L('亠', 1.80, '#ecd29c', s=1.0),
  ],
  'coffin_sand': [  # gilded sarcophagus with a painted face
    L('目', 0.06, '#5a4020', s=0.85),
    L('目', 0.24, '#c8a040', s=0.8),
    L('冂', 0.40, '#e0b040', s=0.78),
    L('三', 0.46, '#2f5fa8', s=0.5),
    L('●', 0.50, '#e8c070', s=0.34, dy=-0.28),
    L('‥', 0.54, '#1a1408', s=0.24, dy=-0.28),
  ],
  'tablet_sand': [  # carved stele
    L('口', 0.06, '#8a6c40', s=0.7),
    L('口', 0.40, '#b8945a', s=0.66),
    L('鸟', 0.48, '#2f5fa8', s=0.34, dy=-0.1, glow=0.3),
    L('目', 0.52, '#b0402a', s=0.26, dy=0.16),
    L('⌒', 0.92, '#d4b07a', s=0.62),
  ],
  'door_sand': [
    L('冂', 0.10, '#6a4e2c', s=1.0),
    L('皿', 0.40, '#b8945a', s=0.8),
    L('☥', 0.75, '#e0b040', s=0.42, f='sym', glow=0.2),
    L('冂', 0.90, '#a8844e', s=1.0),
    L('三', 1.15, '#2f5fa8', s=0.7),
    L('亠', 1.45, '#d4b07a', s=1.05),
  ],
  'dooropen_sand': [
    L('冂', 0.10, '#6a4e2c', s=1.0),
    L('丨', 0.60, '#b8945a', s=0.8, dx=-0.42),
    L('丨', 1.00, '#b8945a', s=0.8, dx=-0.42),
    L('亠', 1.45, '#d4b07a', s=1.05),
  ],
  'shrine_sand': [  # golden ankh on a step
    L('三', 0.04, '#8a6c40', s=0.95),
    L('口', 0.18, '#b8945a', s=0.62),
    L('☥', 0.70, '#c89a3a', s=1.1, f='sym', glow=0.4),
    L('✦', 0.95, '#4dd1d1', s=0.4, f='sym', glow=1.2),
    L('☥', 1.20, '#ffe060', s=1.0, f='sym', glow=0.8),
  ],
  'rubble_sand': [  # a drift of blown sand and broken stone
    L('∴', 0.04, '#8a7040', s=0.7, f='sym'),
    L('⌒', 0.10, '#b8945a', s=0.66),
    L('◆', 0.12, '#a8844e', s=0.22, dx=0.2, dy=-0.12),
  ],
  'rock_sand': [
    L('山', 0.06, '#7a5e36', s=0.9),
    L('岩', 0.30, '#9a7a4a', s=0.8),
    L('山', 0.52, '#b8945a', s=0.66, dy=-0.04),
    L('〆', 0.56, '#4a3418', s=0.3, dx=0.14, dy=0.06),
  ],
})

def torch_layers():  # added on top of a wall tile
    return [L('丨', 2.05, '#6b4226', s=0.4), L('火', 2.4, '#ff731f', s=0.6, glow=1.0), L('灬', 2.55, '#ffd060', s=0.4, glow=1.0)]


# ======================================================================
# BIOME PROPOSALS (Level III preview): frost (Rimefrost Reach, outdoor),
# fungal (Glowcap Warrens), forge (Cinder Forge). <tile>_<biome> variants
# replace familiar tiles in those biomes (render.lua terrainFor).
# ======================================================================
NEW_WALL = {   # block glyphs, block tints, cap, cap tint, accent glyphs, accent tints, accent chance, accent glow
    'frost':  (['■', '回', '■', '田'], ['#2e5670', '#3a6680', '#284e68', '#467490'], '回', '#6a9cb8',
               ['✦', '❄', '◇'], ['#e8fbff', '#9ae8ff'], 0.35, 0.7),
    'fungal': (['岩', '■', '岩', '■'], ['#3a2640', '#46304e', '#322238', '#523a5a'], '岩', '#5e4468',
               ['◓', '●', '∴', '◓'], ['#40e0c0', '#c070ff', '#9ef060'], 0.6, 0.8),
    'forge':  (['■', '■', '回', '■'], ['#2a2220', '#33282a', '#241e1e', '#3a2e2c'], '■', '#3e3230',
               ['〆', '〆', '丶', 'ノ'], ['#ff6a20', '#ffa030', '#ff4818'], 0.75, 1.0),
    'icecave':   (['■', '岩', '■', '山'], ['#2a4458', '#34506a', '#243c50', '#3e5c76'], '岩', '#7ab0cc',
                  ['✦', '◆', '✧'], ['#bff4ff', '#6ad0ff'], 0.45, 0.9),
    'frostkeep': (['回', '田', '■', '回'], ['#3a5468', '#46627a', '#324c60', '#507090'], '田', '#9cc8e0',
                  ['❄', '✦'], ['#e8fbff'], 0.25, 0.6),
    'mirebog':   (['岩', '■', '山', '■'], ['#2e3424', '#38402a', '#283020', '#424a30'], '艹', '#5a7a3c',
                  ['◓', '・'], ['#9ef060', '#40e0c0'], 0.4, 0.8),
    'rootdeep':  (['根', '■', '木', '■'], ['#3e2c1e', '#4a3624', '#34261a', '#56402c'], '木', '#7a5a3a',
                  ['◓', '・'], ['#40e0c0', '#c070ff'], 0.35, 0.8),
    'ashwaste':  (['■', '回', '■', '田'], ['#3a3230', '#463c38', '#302a28', '#504440'], '■', '#5a4e48',
                  ['〆', '丶'], ['#ff6a20', '#ffa030'], 0.35, 1.0),
    'magmadeep': (['岩', '■', '山', '■'], ['#2a2020', '#342828', '#241c1c', '#3c2e2c'], '岩', '#5a403a',
                  ['〆', 'ノ', '丶'], ['#ff4818', '#ff8a20'], 0.6, 1.0),
}

def new_wall(biome, seed):
    r = _r(seed + 211)
    glyphs, cols, cap, capc, accs, accc, chance, glow = NEW_WALL[biome]
    lay = []
    for i, z in enumerate([0.0, 0.28, 0.56, 0.84, 1.12, 1.4, 1.68]):
        g = r.choice(glyphs)
        lay.append(L(g, z, cols[(i + seed) % 4], s=1.12 if g == '■' else 1.0, shadow=0.35))
    lay.append(L(cap, 1.95, capc, s=1.0 if cap != '■' else 1.05, shadow=0.4))
    if r.random() < chance:
        a = r.choice(accs)
        lay.append(L(a, 1.99, r.choice(accc), s=0.5, f=font(a), dx=r.uniform(-0.15, 0.15), dy=r.uniform(-0.15, 0.15),
                     r=r.uniform(-30, 30) if a == '〆' else 0, shadow=0, glow=glow))
    return lay

NEW_FLOOR = {  # base marks, tints, ground tone (outdoor) or None, accents, accent tints, accent glow
    'frost':  (['〃', '丶', 'ミ', '冫', '丶', '〜'], ['#4e6074', '#566a7e', '#48586a', '#5e7286'], ['#283442', '#283442', '#2a3644'],
               ['✦', '・', '', '', '', '', ''], ['#dff8ff', '#9ae8ff'], 0.5),
    'fungal': (['〃', '丶', 'ヾ', '冫', '∴', '〆'], ['#5a4868', '#644e72', '#50405e'], None,
               ['・', '。', '✦', '', ''], ['#5af0d0', '#c070ff', '#9ef060'], 0.9),
    'forge':  (['井', '∷', '回', '⁘'], ['#4a3e3a', '#54463e', '#40363a'], None,
               ['・', '丶', '', ''], ['#ff7a20', '#ffb040'], 0.9),
    'icecave':   (['∴', '丶', '冫', '⁘', '〃'], ['#3a4e60', '#425868', '#34465a'], None,
                  ['✦', '・', '', ''], ['#bff4ff', '#6ad0ff'], 0.8),
    'frostkeep': (['回', '∷', '田', '⁘'], ['#3c4a58', '#445262', '#36424e'], None,
                  ['❄', '・', '', '', ''], ['#cfeeff'], 0.4),
    'mirebog':   (['〃', 'ヾ', '丶', '〜', '冫'], ['#3a4630', '#44503a', '#34402a'], None,
                  ['・', '。', '✿', '', ''], ['#9ef060', '#e0f060'], 0.6),
    'rootdeep':  (['∴', '丶', '〃', '⁘'], ['#4a3a2a', '#54422e', '#403224'], None,
                  ['・', '〆', '', ''], ['#c070ff', '#5af0d0'], 0.7),
    'ashwaste':  (['〃', '丶', '∴', '冫', '〜'], ['#5a5450', '#646060', '#504a48'], ['#24201e', '#28221f', '#221e1c'],
                  ['・', '丶', '', '', ''], ['#ff7a20', '#ffb040'], 0.9),
    'magmadeep': (['∴', '⁘', '丶', '冫'], ['#3a2a26', '#44302a', '#342420'], None,
                  ['・', '火', '', ''], ['#ff6a20', '#ffb040'], 1.0),
}

def new_floor(biome, seed):
    r = _r(seed + 77)
    base, tints, tones, accs, accc, glow = NEW_FLOOR[biome]
    b = r.choice(base)
    lay = [L(b, 0.0, r.choice(tints), s=0.62 if tones else 0.8, f=font(b), shadow=0.3)]
    if tones:   # open snow: a solid ground tone under the drifts
        lay.insert(0, L('■', -0.02, r.choice(tones), s=1.6, shadow=0))
        b2 = r.choice(base)
        lay.append(L(b2, 0.02, r.choice(tints), s=0.55, f=font(b2), dx=r.uniform(-0.25, 0.25), dy=r.uniform(-0.25, 0.25), shadow=0.3))
    a = r.choice(accs)
    if a:
        lay.append(L(a, 0.04, r.choice(accc), s=0.3, f=font(a), dx=r.uniform(-0.22, 0.22), dy=r.uniform(-0.22, 0.22), shadow=0.3, glow=glow))
    return lay

def tree_frost(seed):  # a snow-laden pine: dark tiers with white crests
    r = _r(seed + 31)
    sway = r.uniform(-0.05, 0.05)
    return [
        L('丨', 0.05, '#3a2818', s=0.8),
        L('丨', 0.45, '#4a3220', s=0.8),
        L('▲', 0.85, '#1e3a36', s=1.6, dx=sway),
        L('∧', 0.95, '#d8ecf8', s=1.4, dx=sway, dy=-0.1),
        L('▲', 1.30, '#28504a', s=1.25, dx=sway * 1.5),
        L('∧', 1.38, '#e6f4ff', s=1.05, dx=sway * 1.5, dy=-0.08),
        L('▲', 1.72, '#33625a', s=0.85, dx=sway * 2),
        L('△', 1.95, '#f4fbff', s=0.6, dx=sway * 2),
    ]

def tree_ashwaste(seed):  # a charred dead tree, embers still in the crook
    r = _r(seed + 47)
    lean = r.uniform(-0.12, 0.12)
    return [
        L('爪', 0.05, '#2a2220', s=0.85),
        L('丨', 0.40, '#3a302c', s=0.85, dx=lean * 0.3),
        L('丨', 0.80, '#443834', s=0.8, dx=lean * 0.6),
        L('丫', 1.20, '#4e403a', s=1.2, dx=lean),
        L('个', 1.50, '#3e3430', s=1.3, dx=lean, r=r.uniform(-20, 20)),
        L('丶', 1.55, '#ff6a20', s=0.25, dx=lean + r.uniform(-0.2, 0.2), dy=r.uniform(-0.2, 0.1), glow=1.0),
        L('〃', 1.80, '#6a6260', s=0.4, dx=lean + 0.1, dy=-0.25),
    ]

TERRAIN.update({
  # ---- frost
  'bush_frost': [   # a frozen shrub with blue berries
    L('艹', 0.08, '#3a5a64', s=0.95),
    L('米', 0.26, '#5a7a86', s=0.85),
    L('⌒', 0.40, '#e6f4ff', s=0.75),
    L('・', 0.44, '#40a8ff', s=0.24, dx=-0.2, dy=0.08, glow=0.5),
    L('・', 0.44, '#40a8ff', s=0.24, dx=0.18, dy=-0.12, glow=0.5),
  ],
  'rock_frost': [   # an ice spire
    L('◆', 0.06, '#2e6684', s=0.85),
    L('◆', 0.35, '#4a92b4', s=0.66),
    L('◆', 0.62, '#7cc4e0', s=0.46),
    L('◆', 0.85, '#c8f4ff', s=0.28, glow=0.6),
    L('✧', 0.90, '#ffffff', s=0.3, f='sym', dx=0.12, dy=-0.1, glow=1.0),
  ],
  'ice': [  # black ice: a frozen sheet you slide across
    L('■', -0.05, '#1a4058', s=1.6, shadow=0),
    L('〜', -0.03, '#2e6488', s=0.75, shadow=0),
    L('ノ', -0.01, '#6aa8cc', s=0.4, dx=0.12, dy=-0.05, shadow=0),
    L('・', 0.0, '#e8fbff', s=0.12, dx=-0.2, dy=-0.18, glow=0.7, shadow=0),
  ],
  # ---- fungal
  'mushroom_fungal': [  # a giant glowcap
    L('丨', 0.05, '#c8bca0', s=0.55),
    L('丨', 0.35, '#d8d0b8', s=0.5),
    L('丨', 0.62, '#e4dcc8', s=0.45),
    L('●', 0.88, '#4a2068', s=1.3),
    L('●', 0.96, '#8a40b8', s=1.05, glow=0.4),
    L('⁂', 1.02, '#80fff0', s=0.6, glow=1.1),
  ],
  'water_fungal': [  # a glowing spore pool
    L('〜', -0.9, '#0a3236', s=0.95),
    L('～', -0.55, '#1a7a70', s=0.85, dx=0.1, glow=0.4),
    L('〜', -0.3, '#40e0c0', s=0.75, glow=0.8),
    L('・', -0.22, '#d8fff4', s=0.16, dx=0.2, dy=-0.15, glow=1.2),
    L('・', -0.22, '#c070ff', s=0.12, dx=-0.18, dy=0.12, glow=1.2),
  ],
  'puffball': [   # spore puffballs: bump one and it bursts into a choking cloud
    L('●', 0.06, '#4a3a2e', s=0.62, dx=-0.14, dy=0.06),
    L('●', 0.10, '#6a5a44', s=0.5, dx=0.2, dy=0.12),
    L('●', 0.24, '#8a7a5c', s=0.66, dx=-0.04, dy=-0.06),
    L('◡', 0.30, '#c8f070', s=0.36, f='sym', dx=-0.04, dy=-0.06, glow=0.6),
    L('∴', 0.34, '#9ef060', s=0.3, f='sym', dx=-0.04, dy=-0.12, glow=1.0),
  ],
  'mire': [   # glowing spore mud: it holds whoever wades in for a turn
    L('■', -0.04, '#2a2018', s=1.5, shadow=0),
    L('〜', -0.02, '#6a5238', s=0.9, shadow=0),
    L('～', 0.0, '#806444', s=0.6, dx=0.12, dy=0.18, shadow=0),
    L('。', 0.01, '#5af0d0', s=0.26, dx=-0.2, dy=-0.15, glow=1.1, shadow=0),
    L('・', 0.01, '#c070ff', s=0.2, dx=0.22, dy=-0.05, glow=1.1, shadow=0),
  ],
  'pillar_fungal': [   # a towering glowcap stalk
    L('丨', 0.06, '#b8ac90', s=0.8),
    L('丨', 0.55, '#c8bca0', s=0.75),
    L('丨', 1.05, '#d8d0b8', s=0.7),
    L('●', 1.55, '#3a1858', s=1.6),
    L('●', 1.65, '#7a30a8', s=1.35, glow=0.4),
    L('⁂', 1.72, '#80fff0', s=0.8, glow=1.1),
  ],
  'pillar_frost': [   # an ice obelisk
    L('■', 0.06, '#2e5670', s=0.9),
    L('◆', 0.45, '#3e7a9a', s=0.8),
    L('◆', 0.90, '#5a9cbc', s=0.68),
    L('◆', 1.35, '#86c8e4', s=0.52),
    L('◆', 1.75, '#c8f4ff', s=0.34, glow=0.6),
    L('✧', 1.85, '#ffffff', s=0.3, f='sym', glow=1.0),
  ],
  # ---- forge
  'rock_forge': [   # an anvil on a slag heap
    L('∴', 0.04, '#3a3230', s=0.9, f='sym'),
    L('凵', 0.18, '#4a4246', s=0.7),
    L('丨', 0.36, '#5a5258', s=0.4),
    L('■', 0.52, '#6e6870', s=0.62),
    L('一', 0.58, '#a8a0a8', s=0.8),
    L('・', 0.60, '#ffb040', s=0.16, dx=0.2, glow=1.0),
  ],
  'vent': [   # a fire vent: an iron grate over a glowing pit (render.lua pulses it before it erupts)
    L('■', -0.3, '#1a0804', s=0.95, shadow=0),
    L('●', -0.2, '#ff4818', s=0.55, glow=0.9, shadow=0),
    L('井', 0.02, '#5a4e4a', s=0.9),
    L('囗', 0.04, '#3e3432', s=1.0),
  ],
  'pillar_forge': [   # a chimney stack with molten seams
    L('■', 0.06, '#3a3230', s=1.0),
    L('目', 0.40, '#4a403c', s=0.75),
    L('〆', 0.55, '#ff6a20', s=0.4, glow=1.0),
    L('目', 0.80, '#544844', s=0.75),
    L('目', 1.20, '#5e524c', s=0.72),
    L('■', 1.55, '#6e605a', s=0.85),
    L('火', 1.75, '#ff8a1f', s=0.55, glow=1.0),
  ],
})

MONSTERS.update({
  'rimejarl': [  # frost giant: furs, ice-plate mail, an icicle crown, a frozen axe
    L('人', 0.05, '#4a5866', s=1.3),
    L('凵', 0.28, '#8aa0b0', s=1.7),
    L('大', 0.62, '#cfe2ee', s=1.75),
    L('回', 0.70, '#4a7090', s=0.8, dy=0.1),
    L('斤', 0.85, '#9ae8ff', s=0.95, dx=0.8, glow=0.4),
    L('●', 1.05, '#e6f2fa', s=0.72, dy=-0.12),
    L('∨', 1.10, '#ffffff', s=0.5, dy=0.14),
    L('‥', 1.14, '#20b8ff', s=0.4, dy=-0.12, glow=1.4),
    L('山', 1.22, '#7fe0ff', s=0.5, dy=-0.48, glow=0.7),
  ],
  'mothercap': [  # the Mycelial Mother: a glowcap matron, gills trailing, arms out under her cap
    L('巛', 0.05, '#c8b898', s=1.9, dy=0.2),
    L('凵', 0.20, '#3a2848', s=1.5),
    L('●', 0.48, '#d8ccb0', s=0.9),
    L('大', 0.62, '#c8bca0', s=2.0),
    L('●', 0.98, '#3a1858', s=1.5, dy=-0.2),
    L('●', 1.04, '#7a30a8', s=1.25, dy=-0.2, glow=0.4),
    L('∴', 1.10, '#80fff0', s=0.6, f='sym', dy=-0.38, glow=1.2),
    L('‥', 1.12, '#ffe060', s=0.55, dy=0.08, glow=1.4),
  ],
  'bellowsking': [  # the Bellows King: an iron furnace on legs, chimneys smoking, fire in his belly
    L('人', 0.05, '#2a2422', s=1.4),
    L('■', 0.30, '#3a302c', s=1.35),
    L('大', 0.55, '#3e3432', s=1.85),
    L('回', 0.66, '#4a3e3a', s=1.2, dy=0.1),
    L('■', 0.72, '#140604', s=0.55, dy=0.18, shadow=0),
    L('火', 0.80, '#ff8a1f', s=0.62, dy=0.16, glow=1.3),
    L('■', 0.98, '#4a3e3a', s=0.6, dy=-0.42),
    L('丨', 1.20, '#5a4c46', s=0.55, dx=-0.4, dy=-0.5),
    L('丨', 1.20, '#5a4c46', s=0.55, dx=0.4, dy=-0.5),
    L('〃', 1.40, '#8a8080', s=0.45, dx=0.4, dy=-0.7),
    L('‥', 1.04, '#ffd040', s=0.42, dy=-0.44, glow=1.4),
  ],
  'rimestalker': [  # hunched pale beast, ice horns, blue eyes
    L('人', 0.05, '#5a6a78', s=0.8),
    L('凵', 0.28, '#b8cad8', s=1.15),
    L('大', 0.55, '#dce8f2', s=1.2),
    L('●', 0.88, '#eef6fc', s=0.62),
    L('∧', 0.98, '#6ab8e0', s=0.42, dy=-0.4, glow=0.4),
    L('‥', 1.00, '#20b8ff', s=0.36, dy=0.06, glow=1.3),
  ],
  'sporeling': [  # a walking glowcap with a lantern-yellow stare
    L('人', 0.05, '#c8b898', s=0.6),
    L('丨', 0.25, '#e0d4b8', s=0.5),
    L('●', 0.50, '#5a2480', s=1.0),
    L('●', 0.56, '#b060e0', s=0.78, glow=0.4),
    L('∴', 0.60, '#80fff0', s=0.4, f='sym', dy=-0.08, glow=1.0),
    L('‥', 0.62, '#ffe060', s=0.34, dy=0.14, glow=1.3),
  ],
  'slaggolem': [  # basalt bulk with a molten seam
    L('人', 0.05, '#3a3230', s=1.0),
    L('■', 0.30, '#4a403c', s=0.9),
    L('回', 0.52, '#5a4e48', s=0.95),
    L('大', 0.68, '#4e4440', s=1.3),
    L('〆', 0.74, '#ff6a20', s=0.6, glow=1.0),
    L('■', 0.92, '#5e524c', s=0.56),
    L('‥', 0.98, '#ffb020', s=0.38, glow=1.3),
  ],
})

ITEMS.update({
  'knuckles': [  # Brass Knuckles: a brass grip bar under four finger rings
    L('一', 0.04, '#4a3410', s=0.74, dy=0.2),
    L('一', 0.07, '#b8862a', s=0.7, dy=0.16),
    L('◆', 0.06, '#8a6420', s=0.2, dx=-0.34, dy=0.14),
    L('◆', 0.06, '#8a6420', s=0.2, dx=0.34, dy=0.14),
    L('口', 0.10, '#d8a840', s=0.22, dx=-0.27, dy=-0.04),
    L('口', 0.10, '#d8a840', s=0.22, dx=-0.09, dy=-0.06),
    L('口', 0.10, '#d8a840', s=0.22, dx=0.09, dy=-0.06),
    L('口', 0.10, '#d8a840', s=0.22, dx=0.27, dy=-0.04),
    L('・', 0.13, '#fff4c0', s=0.1, dx=0.12, dy=-0.16, glow=0.9),
  ],
  'thunder': [  # Thunder Stone: a dark storm-stone split by a glowing crack, ringed by a faint charge
    L('◯', 0.03, '#ffd040', s=0.74, glow=0.5, shadow=0),
    L('●', 0.05, '#252a3a', s=0.5),
    L('●', 0.09, '#3e4660', s=0.38, dx=-0.04, dy=-0.04),
    L('乙', 0.13, '#ffe060', s=0.28, glow=1.3),
    L('・', 0.15, '#ffffff', s=0.1, dx=0.08, dy=-0.1, glow=1.2),
  ],
  'frostheart': [  # Level III's prize: a heart of blue ice
    L('◆', 0.06, '#2e6684', s=0.6),
    L('◆', 0.16, '#6ab8e0', s=0.46, glow=0.6),
    L('✧', 0.24, '#ffffff', s=0.3, f='sym', glow=1.2),
  ],
  'lanternseed': [  # Level IV's prize: the Mother's glowing seed
    L('●', 0.06, '#1a6a60', s=0.5),
    L('●', 0.14, '#40e0c0', s=0.4, glow=1.0),
    L('∴', 0.22, '#e8fff8', s=0.28, f='sym', glow=1.2),
  ],
  'forgeheart': [  # Level V's prize: the King's still-burning coal
    L('■', 0.06, '#3a302c', s=0.5, r=45),
    L('●', 0.14, '#ff6a20', s=0.42, glow=1.0),
    L('火', 0.22, '#ffe060', s=0.3, glow=1.3),
  ],
})

# ---- sub-biome versions of familiar tiles (render.lua terrainFor: <tile>_<biome>)
TERRAIN['rock_icecave'] = TERRAIN['rock_frost']
TERRAIN['rock_frostkeep'] = TERRAIN['rock_frost']
TERRAIN['pillar_frostkeep'] = TERRAIN['pillar_frost']
TERRAIN['pillar_icecave'] = TERRAIN['pillar_frost']
TERRAIN['mushroom_mirebog'] = TERRAIN['mushroom_fungal']
TERRAIN['mushroom_rootdeep'] = TERRAIN['mushroom_fungal']
TERRAIN['water_rootdeep'] = TERRAIN['water_fungal']
TERRAIN['pillar_rootdeep'] = TERRAIN['pillar_fungal']
TERRAIN['pillar_mirebog'] = TERRAIN['pillar_fungal']
TERRAIN['rock_magmadeep'] = TERRAIN['rock_forge']
TERRAIN['pillar_magmadeep'] = TERRAIN['pillar_forge']
TERRAIN.update({
  'water_mirebog': [  # murky swamp water, a reed or two
    L('〜', -0.9, '#1a2414', s=0.95),
    L('～', -0.55, '#2e4024', s=0.85, dx=0.1),
    L('〜', -0.3, '#4a6234', s=0.75),
    L('丨', 0.0, '#6a8040', s=0.4, dx=0.22, dy=-0.18),
    L('・', -0.22, '#e0f060', s=0.14, dx=-0.18, dy=0.12, glow=1.0),
  ],
  'bush_ashwaste': [  # a scorched thornbush
    L('艹', 0.08, '#2e2622', s=0.95),
    L('米', 0.26, '#463a34', s=0.85),
    L('丶', 0.36, '#ff6a20', s=0.22, dx=0.15, dy=-0.1, glow=1.0),
  ],
  'rock_ashwaste': [  # an obsidian boulder
    L('山', 0.06, '#1e1a1e', s=0.9),
    L('岩', 0.30, '#2e2832', s=0.8),
    L('◆', 0.52, '#4a4258', s=0.5, dy=-0.04),
    L('丶', 0.56, '#a898c8', s=0.2, dx=-0.1, dy=-0.12),
  ],
})

MONSTERS.update({
  # ---- Level III, Rimefrost
  'snowsprite': [  # a whirl of snow with a pair of cold eyes
    L('〃', 0.20, '#cfeeff', s=0.6, dy=0.15),
    L('●', 0.40, '#e8fbff', s=0.45, glow=0.6),
    L('✦', 0.50, '#9ae8ff', s=0.6, f='sym', glow=1.0),
    L('‥', 0.55, '#2060ff', s=0.28, glow=1.0),
  ],
  'icemaw': [  # an ice worm rearing out of the floor, ring of teeth
    L('●', 0.05, '#3e6a86', s=0.5, dx=-0.3, dy=0.25),
    L('●', 0.12, '#5a8aa8', s=0.62, dx=-0.12, dy=0.1),
    L('●', 0.22, '#86c0dc', s=0.78),
    L('※', 0.32, '#e8fbff', s=0.5),
    L('・', 0.36, '#0a1a30', s=0.24),
  ],
  'frostarcher': [  # a frozen dead archer, bow rimed with ice
    L('人', 0.05, '#6a8aa0', s=0.6),
    L('目', 0.30, '#a8c8dc', s=0.6),
    L('大', 0.55, '#cfe2ee', s=0.9),
    L('弓', 0.75, '#7fe0ff', s=0.7, dx=-0.46, glow=0.3),
    L('●', 0.90, '#dceef8', s=0.42),
    L('‥', 0.94, '#40c8ff', s=0.26, glow=1.2),
  ],
  'yeti': [  # a shaggy white giant
    L('人', 0.05, '#8aa0b0', s=1.2),
    L('凵', 0.30, '#dce8f2', s=1.5),
    L('大', 0.60, '#eef6fc', s=1.7),
    L('●', 0.95, '#c8dce8', s=0.75),
    L('‥', 1.00, '#1a2a40', s=0.34, dy=-0.04),
    L('∪', 1.02, '#3a4a60', s=0.3, dy=0.16),
  ],
  'icewraith': [  # a shroud of frost with white eyes
    L('〃', 0.10, '#6ab8e0', s=0.8, dy=0.25, glow=0.3),
    L('∩', 0.40, '#9ad8f0', s=0.9, glow=0.3),
    L('●', 0.75, '#cfeeff', s=0.5, glow=0.4),
    L('‥', 0.80, '#ffffff', s=0.3, glow=1.3),
  ],
  # ---- Level IV, the Glowcap Warrens
  'glowmoth': [  # a moth with a glowing belly
    L('八', 0.30, '#5a2a80', s=1.0),
    L('丷', 0.36, '#b070e0', s=0.8, glow=0.4),
    L('丨', 0.40, '#e0d0b0', s=0.5),
    L('●', 0.45, '#80fff0', s=0.24, dy=0.2, glow=1.3),
  ],
  'mirelurker': [  # a squat swamp ambusher, eyes just above the mud
    L('凵', 0.05, '#2e3a24', s=1.1),
    L('●', 0.25, '#4a5a30', s=0.9),
    L('〜', 0.35, '#6a8040', s=0.7, dy=0.1),
    L('・', 0.42, '#e0f060', s=0.24, dx=-0.2, dy=-0.2, glow=1.2),
    L('・', 0.42, '#e0f060', s=0.24, dx=0.2, dy=-0.2, glow=1.2),
  ],
  'sporespitter': [  # a stalked pod that spits slowing spores
    L('丨', 0.10, '#8a7a5c', s=0.6),
    L('丨', 0.35, '#9a8a68', s=0.55),
    L('●', 0.60, '#5a7a20', s=0.8),
    L('◯', 0.65, '#c8f070', s=0.4, glow=0.6),
    L('∴', 0.70, '#9ef060', s=0.4, f='sym', dy=-0.12, glow=1.0),
  ],
  'rootwyrm': [  # a great root that moves, moss on its back
    L('乙', 0.05, '#3e2c1e', s=1.4),
    L('乙', 0.25, '#5a4030', s=1.2, r=20),
    L('●', 0.45, '#6a5038', s=0.8),
    L('艹', 0.55, '#5a7a3c', s=0.7),
    L('‥', 0.58, '#c070ff', s=0.36, dy=0.12, glow=1.3),
  ],
  'mycoknight': [  # a knight's corpse in rusted mail, a glowcap growing from its helm
    L('人', 0.05, '#4a4246', s=0.8),
    L('回', 0.30, '#6a6270', s=0.8),
    L('大', 0.55, '#7a7080', s=1.1),
    L('丨', 0.75, '#c8c4d0', s=0.75, dx=0.46),
    L('●', 0.90, '#5a5260', s=0.48),
    L('・', 0.95, '#40e0c0', s=0.22, dx=0.08, glow=1.2),
    L('◓', 1.05, '#9a50c8', s=0.46, dy=-0.3, glow=0.4),
  ],
  # ---- Level V, the Cinder Forge
  'emberbat': [  # a soot-black bat with ember eyes
    L('八', 0.30, '#3a2a28', s=1.0),
    L('丷', 0.34, '#ff6a20', s=0.5, dy=0.15, glow=0.6),
    L('●', 0.40, '#5a3a30', s=0.4),
    L('‥', 0.45, '#ffb020', s=0.28, glow=1.2),
  ],
  'ashghoul': [  # a grey husk trailing smoke
    L('人', 0.05, '#4a4440', s=0.7),
    L('彡', 0.30, '#6a6260', s=0.7),
    L('大', 0.55, '#8a8480', s=1.0),
    L('●', 0.85, '#9a9490', s=0.45),
    L('‥', 0.90, '#ff6a20', s=0.28, glow=1.3),
    L('〃', 1.00, '#5a5450', s=0.36, dx=0.2, dy=-0.42),
  ],
  'forgehand': [  # a squat smith in a leather apron, hammer up, goggles glowing
    L('人', 0.05, '#3a2a20', s=0.7),
    L('凵', 0.30, '#6a4a30', s=1.0),
    L('大', 0.55, '#c08060', s=1.05),
    L('丁', 0.75, '#a8a0a8', s=0.6, dx=0.46),
    L('●', 0.90, '#d09070', s=0.44),
    L('∨', 0.95, '#8a4a20', s=0.3, dy=0.24),
    L('‥', 0.96, '#ffb020', s=0.3, dy=-0.04, glow=1.0),
  ],
  'lavaslug': [  # a crusted slug that leaves fire where it crawls
    L('〜', 0.05, '#7a1a08', s=1.1, glow=0.4),
    L('●', 0.20, '#3a2a24', s=0.9),
    L('〆', 0.28, '#ff6a20', s=0.5, glow=1.0),
    L('●', 0.35, '#4a342c', s=0.55, dy=-0.15),
    L('‥', 0.42, '#ffe060', s=0.3, dy=-0.3, glow=1.2),
  ],
  'flamewraith': [  # a ghost of fire with dark eyes
    L('〃', 0.10, '#ff4818', s=0.8, dy=0.25, glow=0.6),
    L('火', 0.40, '#ff8a1f', s=1.0, glow=1.0),
    L('●', 0.75, '#ffd060', s=0.45, glow=0.8),
    L('‥', 0.80, '#2a0a04', s=0.3),
  ],
})
