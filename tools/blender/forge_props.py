"""Props of chapter 5 "The Club Forge", modelled in Blender (palette low-poly).

  C:\\games\\Blender\\blender.exe -b -P tools/blender/forge_props.py -- [--only=name,...] [--sheet=<png>] [--no-export]

Writes into assets/blender/ (Godot coordinates, front -Z, origin on the
floor in the middle unless it says otherwise):
Working parts (ForgeProps places them; keep the sizes in step):
  forge_hammer_head   a trip hammer's iron head, 1.0 x 0.3 x 0.4 (x, y, z),
        stretched to the part's own size.
  forge_hammer_stem   its shaft, 1 m tall, 0.12 square: stretched upwards.
  forge_gantry_post   the frame's post, 1.6 m tall, 0.18 x 0.26.
  forge_gantry_beam   1 m of the frame's top beam pair, along x (from -0.5
        to 0.5), y 0 its foot: stretched to the span.
  forge_cam           the pegged wheel that lifts the hammer, 0.7 m across,
        its axle along x, origin its middle.
  forge_bellows_stand / _board / _bag   a pair of bellows blowing to -Z: the
        stand with the nozzle and lower board, the upper board (origin its
        hinge at the nozzle end), the leather between them, 1 m high.
Dressing (small, for the shoulders of the greens):
  forge_anvil, forge_ingots, forge_coal, forge_quench, forge_rack,
  forge_mould, forge_tongs
Great pieces (the hall, the far cavern):
  forge_pillar 14 m, forge_furnace, forge_ladle and forge_chain (origin their
  top), forge_gear, forge_statue, forge_great_anvil, forge_bridge (2 m along
  z, 2.2 m wide, its top at y 0), forge_basalt_a / _b / _c

Rules (Casey): uneven and worn, nothing perfectly geometric; iron, stone,
timber and leather tones; only fire glows, and the hearths' coals are dull.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece, beam  # noqa: E402
import course_props  # noqa: E402
import ascent_props as ap  # noqa: E402

block = course_props.block
stick, turned, crate = ap.stick, ap.turned, ap.crate
rng = hall.rng
rng.seed(505)
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
U = rng.uniform


def slab(p, lo, hi, key, tone, chip=0.03, taper=0.0, top=None):
    """A worked block from corner lo to corner hi, its edges chamfered and
    each corner knocked a little: nothing sticks out of the box."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    w, d, h = x1 - x0, z1 - z0, y1 - y0
    c = min(w, d, h) * 0.16
    rings = []
    for y, inset in ((y0, c * 0.5), (y0 + c * 0.6, 0.0), (y1 - c * 0.7, taper), (y1, taper + c * 0.7)):
        hw, hd = w / 2 - inset, d / 2 - inset
        ring = []
        for sx, sz, first in ((1, 1, 0), (1, -1, 1), (-1, -1, 0), (-1, 1, 1)):
            a = (sx * (hw - c), sz * hd)
            b = (sx * hw, sz * (hd - c))
            for q in ((a, b) if first == 0 else (b, a)):
                ring.append((cx + q[0] - math.copysign(U(0, chip), q[0]) * w * 0.3, y, cz + q[1] - math.copysign(U(0, chip), q[1]) * d * 0.3))
        rings.append(ring)
    return p.loft(rings, [(key, tone), (key, tone), top or (key, max(0, tone - 1))])


def ringed(p, at, axis, profile, sides=8, wob=0.03):
    """`turned` with every point a little off true."""
    o, ax = Vector(at), Vector(axis).normalized()
    side, up = hall.frame_of(ax)
    turn = U(0, math.tau)
    jit = [U(1 - wob, 1 + wob) for _ in range(sides)]
    rings = [[tuple(o + ax * t + (side * math.cos(turn + math.tau * j / sides) + up * math.sin(turn + math.tau * j / sides)) * max(r, 0.001) * jit[j])
              for j in range(sides)] for t, r, _ in profile]
    return p.loft(rings, [m for _, _, m in profile[:-1]])


def bolt(p, at, axis, r=0.022):
    ringed(p, at, axis, [(0.0, r, ("iron", 0)), (r * 0.9, r * 0.6, ("iron", 1)), (r, 0.0, ("iron", 1))], sides=5)


def link_chain(p, top, length, size=0.22, tone=2):
    """Links hanging from `top`, turned a quarter each."""
    x, y, z = top
    n = max(1, round(length / (size * 0.78)))
    for i in range(n):
        cy = y - size * 0.78 * (i + 0.5)
        w, h, t = size * 0.3, size * 0.5, size * 0.13
        flat = i % 2
        def q(u, v):
            return (x + (0 if flat else u), cy + v, z + (u if flat else 0))
        for a, b in (((-w, -h * 0.6), (-w, h * 0.6)), ((w, -h * 0.6), (w, h * 0.6)), ((-w, h * 0.6), (0, h)), ((w, h * 0.6), (0, h)),
                     ((-w, -h * 0.6), (0, -h)), ((w, -h * 0.6), (0, -h))):
            stick(p, q(*a), q(*b), t, t, "iron", tone, caps=False)


# ------------------------------------------------------------ working parts

def hammer_head():
    p = Piece("forge_hammer_head")
    slab(p, (-0.47, 0.055, -0.17), (0.47, 0.25, 0.17), "iron", 2)
    slab(p, (-0.5, 0.0, -0.2), (0.5, 0.075, 0.2), "iron", 1, chip=0.02, top=("iron", 1))     # the worn, bright face
    for x in (-0.33, 0.33):
        slab(p, (x - 0.05, 0.07, -0.19), (x + 0.05, 0.27, 0.19), "iron", 3)
        for sz in (-1, 1):
            bolt(p, (x, 0.17, sz * 0.19), (0, 0, sz))
    slab(p, (-0.13, 0.23, -0.12), (0.13, 0.3, 0.12), "iron", 2)
    return p.finish()


def hammer_stem():
    p = Piece("forge_hammer_stem")
    beam(p, (0, 0, 0), (0, 1, 0), 0.12, 0.12, "wood", 2, wobble=0.004)
    for y in (0.04, 0.9):
        slab(p, (-0.07, y, -0.07), (0.07, y + 0.05, 0.07), "iron", 2)
    return p.finish()


def gantry_post():
    p = Piece("forge_gantry_post")
    beam(p, (0, 0.0, 0), (0, 1.6, 0), 0.16, 0.22, "wood_dark", 1, tones=(1, 2), wobble=0.006)
    slab(p, (-0.1, 0.0, -0.15), (0.1, 0.13, 0.15), "iron", 2)
    slab(p, (-0.095, 1.24, -0.13), (0.095, 1.31, 0.13), "iron", 2)
    for sz in (-1, 1):
        stick(p, (0, 0.02, sz * 0.3), (0, 0.55, sz * 0.1), 0.09, 0.07, "wood_dark", 2)
        bolt(p, (0.0, 1.275, sz * 0.13), (0, 0, sz))
    return p.finish()


def gantry_beam():
    p = Piece("forge_gantry_beam")
    for sz in (-1, 1):
        beam(p, (-0.5, 0.09, sz * 0.13), (0.5, 0.09, sz * 0.13), 0.12, 0.18, "wood_dark", 1, tones=(1, 2), wobble=0.005)
    return p.finish()


def cam():
    p = Piece("forge_cam")
    ringed(p, (-0.05, 0, 0), (1, 0, 0), [(0.0, 0.05, ("wood", 2)), (0.0, 0.29, ("wood", 1)), (0.1, 0.29, ("wood", 2)), (0.1, 0.05, ("wood", 2))], sides=9)
    ringed(p, (-0.06, 0, 0), (1, 0, 0), [(0.0, 0.27, ("iron", 2)), (0.0, 0.31, ("iron", 1)), (0.12, 0.31, ("iron", 2)), (0.12, 0.27, ("iron", 2))], sides=9, wob=0.01)
    ringed(p, (-0.16, 0, 0), (1, 0, 0), [(0.0, 0.05, ("iron", 1)), (0.32, 0.05, ("iron", 2))], sides=6)
    for k in range(4):
        a = math.tau * k / 4 + 0.3
        c, s = math.cos(a), math.sin(a)
        stick(p, (0, c * 0.28, s * 0.28), (0, c * 0.39, s * 0.39), 0.08, 0.07, "wood", 2)
    return p.finish()


def paddle(p, y, lean, tone):
    """A bellows board: a leaf shape, wide at the back, hinged at the front (z -0.35)."""
    pts = [(-0.35, 0.09), (-0.2, 0.2), (0.05, 0.3), (0.3, 0.31), (0.46, 0.2)]
    def ring(yy, k):
        out = [(w * k, yy + lean * (z + 0.35), z) for z, w in pts]
        return out + [(-w * k, yy + lean * (z + 0.35), z) for z, w in reversed(pts)]
    p.loft([ring(y, 0.97), ring(y + 0.02, 1.0), ring(y + 0.045, 0.98)], [("wood", tone), ("wood", tone)])


def bellows_stand():
    p = Piece("forge_bellows_stand")
    paddle(p, 0.34, 0.0, 2)
    ringed(p, (0, 0.39, -0.33), (0, 0, -1), [(0.0, 0.09, ("iron", 2)), (0.1, 0.085, ("iron", 1)), (0.12, 0.06, ("iron", 2)), (0.42, 0.035, ("iron", 1)),
                                             (0.45, 0.05, ("iron", 2)), (0.5, 0.045, ("dark", 1))], sides=7)
    for z in (-0.24, 0.3):
        for sx in (-1, 1):
            stick(p, (sx * 0.2, 0.0, z), (sx * 0.12, 0.35, z), 0.07, 0.07, "wood_dark", 1 + (sx > 0))
        stick(p, (-0.18, 0.14, z), (0.18, 0.14, z), 0.05, 0.06, "wood_dark", 2)
    # The rocker post behind, that the board is hauled up on.
    stick(p, (0.36, 0.0, 0.34), (0.36, 1.05, 0.34), 0.08, 0.08, "wood_dark", 1)
    stick(p, (0.42, 1.0, 0.34), (-0.1, 1.06, 0.34), 0.06, 0.07, "wood", 2)
    return p.finish()


def bellows_board():
    p = Piece("forge_bellows_board")
    paddle(p, 0.0, 0.0, 1)
    stick(p, (0, 0.05, 0.1), (0, 0.06, 0.6), 0.05, 0.05, "wood_dark", 2)
    for x in (-0.12, 0.12):
        stick(p, (x, 0.05, -0.18), (x, 0.05, 0.36), 0.04, 0.02, "iron", 2)
    # moved so its hinge (z -0.35) is the origin
    for v in p.bm.verts:
        v.co.y -= 0.35
    return p.finish()


def bellows_bag():
    p = Piece("forge_bellows_bag")
    pts = [(-0.35, 0.08), (-0.2, 0.18), (0.05, 0.27), (0.3, 0.28), (0.44, 0.18)]
    rings, mats = [], []
    folds = 6
    for i in range(folds + 1):
        k = 1.0 if i % 2 == 0 else 0.86
        y = i / folds
        rings.append([(w * k, y * (z + 0.35) / 0.8, z) for z, w in pts] + [(-w * k, y * (z + 0.35) / 0.8, z) for z, w in reversed(pts)])
        mats.append(("fur", 1 + i % 2))
    p.loft(rings, mats, caps=False)
    for v in p.bm.verts:
        v.co.y -= 0.35
    return p.finish()


# ------------------------------------------------------------ dressing

def anvil_on(p, at, s, stump=True, key="iron"):
    x, y, z = at
    if stump:
        ringed(p, (x, y, z), (0, 1, 0), [(0.0, 0.29 * s, ("wood_dark", 1)), (0.1 * s, 0.26 * s, ("wood_dark", 2)), (0.42 * s, 0.25 * s, ("wood", 2)), (0.43 * s, 0.0, ("wood", 1))], sides=8, wob=0.06)
        ringed(p, (x, y, z), (0, 1, 0), [(0.3 * s, 0.262 * s, ("iron", 3)), (0.36 * s, 0.262 * s, ("iron", 3))], sides=8, wob=0.05)
        y += 0.42 * s
    slab(p, (x - 0.2 * s, y, z - 0.13 * s), (x + 0.2 * s, y + 0.07 * s, z + 0.13 * s), key, 2)
    slab(p, (x - 0.12 * s, y + 0.06 * s, z - 0.08 * s), (x + 0.12 * s, y + 0.2 * s, z + 0.08 * s), key, 3)
    slab(p, (x - 0.24 * s, y + 0.18 * s, z - 0.11 * s), (x + 0.22 * s, y + 0.33 * s, z + 0.11 * s), key, 2, top=(key, 0))
    # the horn
    ringed(p, (x + 0.2 * s, y + 0.26 * s, z), (1, 0.12, 0), [(0.0, 0.085 * s, (key, 1)), (0.14 * s, 0.07 * s, (key, 1)), (0.27 * s, 0.035 * s, (key, 0)), (0.33 * s, 0.004, (key, 0))], sides=7)


def anvil():
    p = Piece("forge_anvil")
    anvil_on(p, (0, 0, 0), 1.0)
    stick(p, (-0.3, 0.0, 0.18), (-0.19, 0.55, 0.12), 0.035, 0.035, "wood", 1)     # a hand hammer leaning on it
    slab(p, (-0.27, 0.5, 0.05), (-0.1, 0.58, 0.18), "iron", 1)
    return p.finish()


def ingots():
    p = Piece("forge_ingots")
    def bar(x, y, z, turn, tone):
        n = len(p.bm.verts)
        slab(p, (-0.2, 0, -0.055), (0.2, 0.075, 0.055), "iron" if tone < 4 else "gold", tone % 4, taper=0.014)
        p.bm.verts.ensure_lookup_table()
        c, s = math.cos(turn), math.sin(turn)
        for v in p.bm.verts[n:]:
            gx, gy, gz = v.co.x, v.co.z, -v.co.y
            v.co = hall.G(x + gx * c - gz * s, y + gy, z + gx * s + gz * c)
    for i in range(4):
        bar(U(-0.02, 0.02), 0.0, -0.2 + i * 0.13, U(-0.06, 0.06), 1 + i % 2)
    for i in range(3):
        bar(-0.14 + i * 0.14, 0.076, 0.0, math.pi / 2 + U(-0.08, 0.08), 1 + (i + 1) % 2)
    bar(0.02, 0.152, 0.0, 0.25, 7)
    bar(0.42, 0.0, 0.14, 1.0, 2)
    return p.finish()


def coal():
    p = Piece("forge_coal")
    for _ in range(16):
        a, r = U(0, math.tau), math.sqrt(U(0, 1)) * 0.5
        s = U(0.08, 0.17)
        hall.rock(p, (math.cos(a) * r, (0.5 - r) * 0.55 + s * 0.3, math.sin(a) * r), s, s * 0.8, "dark" if U(0, 1) < 0.6 else "iron", 3 if U(0, 1) < 0.5 else 2)
    # a shovel stuck in it
    stick(p, (0.1, 0.25, 0.05), (0.42, 1.05, 0.3), 0.035, 0.035, "wood", 1)
    stick(p, (0.34, 1.0, 0.36), (0.5, 1.08, 0.24), 0.035, 0.035, "wood", 2)
    return p.finish()


def quench():
    p = Piece("forge_quench")
    # a stone trough of dark water, a blade-thin iron club head cooling in it
    for lo, hi in (((-0.62, 0, -0.3), (0.62, 0.42, -0.18)), ((-0.62, 0, 0.18), (0.62, 0.42, 0.3)), ((-0.64, 0, -0.27), (-0.5, 0.44, 0.27)), ((0.5, 0, -0.27), (0.64, 0.44, 0.27))):
        slab(p, lo, hi, "stone", rng.choice((1, 2)), chip=0.05)
    p.face([(-0.52, 0.33, -0.2), (0.52, 0.33, -0.2), (0.52, 0.33, 0.2), (-0.52, 0.33, 0.2)], "paint_black", 2, (0, 1, 0))
    club(p, (0.16, 0.2, 0.0), (0.42, 1.25, 0.2), 1.0)
    return p.finish()


def club(p, head, grip, s, kind="iron"):
    """A dwarf-made club: head at `head`, shaft up to `grip`."""
    stick(p, head, grip, 0.03 * s, 0.03 * s, "wood", 1)
    a, b = Vector(head), Vector(grip)
    d = (b - a).normalized()
    stick(p, tuple(b - d * 0.26 * s), tuple(b), 0.045 * s, 0.045 * s, "fur", 2)
    stick(p, tuple(a), tuple(a + d * 0.1 * s), 0.05 * s, 0.05 * s, "iron", 2)
    x, y, z = head
    if kind == "iron":
        rings = []
        for u, h, t in ((-0.03, 0.07, 0.03), (0.08, 0.1, 0.028), (0.19, 0.14, 0.022), (0.23, 0.08, 0.015)):
            rings.append([(x + u * s, y - 0.03 * s, z - t * s), (x + u * s, y - 0.03 * s, z + t * s), (x + u * s, y + (h - 0.03) * s, z + t * 0.5 * s), (x + u * s, y + (h - 0.03) * s, z - t * 0.3 * s)])
        p.loft(rings, [("iron", 1), ("iron", 0), ("iron", 1)])
    else:
        slab(p, (x - 0.12 * s, y - 0.04 * s, z - 0.04 * s), (x + 0.14 * s, y + 0.05 * s, z + 0.05 * s), "iron", 1)
        slab(p, (x - 0.11 * s, y - 0.035 * s, z - 0.055 * s), (x + 0.13 * s, y + 0.045 * s, z - 0.035 * s), "gold", 2)


def rack():
    p = Piece("forge_rack")
    for x in (-0.75, 0.75):
        beam(p, (x, 0, 0.12), (x, 1.35, -0.05), 0.09, 0.1, "wood_dark", 1)
        stick(p, (x, 0.04, 0.3), (x, 0.04, -0.3), 0.1, 0.08, "wood_dark", 2)
    for y, z in ((1.15, -0.02), (0.22, 0.1)):
        beam(p, (-0.85, y, z), (0.85, y, z), 0.07, 0.1, "wood", 2, wobble=0.006)
    for i in range(6):
        x = -0.55 + i * 0.22 + U(-0.03, 0.03)
        if i == 3:
            continue
        club(p, (x, 0.12, -0.14 - U(0, 0.05)), (x + U(-0.05, 0.05), 1.32 + U(-0.06, 0.08), -0.08), 0.95, "iron" if i % 3 else "putter")
    return p.finish()


def mould():
    p = Piece("forge_mould")
    slab(p, (-0.5, 0.0, -0.34), (0.5, 0.24, 0.34), "stone", 2, chip=0.05)
    # the club head's hollow, the cooled iron in it dark
    out = [(-0.34, -0.1), (-0.1, -0.12), (0.16, -0.2), (0.34, -0.14), (0.36, 0.06), (0.1, 0.14), (-0.34, 0.04)]
    p.face([(x, 0.247, z) for x, z in out], "iron", 3, (0, 1, 0))
    p.face([(x * 0.86 + 0.01, 0.251, z * 0.8) for x, z in out], "iron", 1, (0, 1, 0))
    slab(p, (-0.44, 0.0, 0.42), (0.38, 0.2, 0.56), "stone", 1, chip=0.06)
    stick(p, (-0.62, 0.02, -0.3), (-0.5, 0.42, 0.1), 0.03, 0.03, "iron", 2)
    return p.finish()


def tongs():
    p = Piece("forge_tongs")
    crate(p, (0, 0, 0), 0.52, tone=2)
    for sx in (-1, 1):
        stick(p, (sx * 0.05 - 0.1, 0.2, 0.0), (-0.1 - sx * 0.1, 0.95, 0.12), 0.03, 0.03, "iron", 2)
        stick(p, (0.12 + sx * 0.04, 0.2, -0.1), (0.2 - sx * 0.08, 0.85, -0.2), 0.03, 0.03, "iron", 3)
    club(p, (0.14, 0.35, 0.14), (0.3, 1.2, 0.3), 0.9)
    return p.finish()


# ------------------------------------------------------------ great pieces

def octagon(r, y, turn=math.pi / 8, k=1.0):
    return [(math.cos(turn + math.tau * j / 8) * r * k, y, math.sin(turn + math.tau * j / 8) * r * k) for j in range(8)]


def pillar():
    """A dwarves' column: squat angular foot, a banded shaft, a stepped head."""
    p = Piece("forge_pillar")
    prof = [(0.0, 1.75, 2), (0.9, 1.7, 1), (1.0, 1.45, 2), (1.7, 1.4, 1), (1.9, 1.05, 2)]
    y = 1.9
    k = 0
    while y < 11.2:
        prof += [(y + 2.0, 1.02 - 0.012 * y, 3), (y + 2.05, 1.16 - 0.012 * y, 1), (y + 2.35, 1.16 - 0.012 * y, 3)]
        prof.append((y + 2.4, 1.0 - 0.012 * y, 2 if k % 2 else 1))
        y += 2.4
        k += 1
    prof += [(12.1, 1.35, 1), (12.7, 1.4, 2), (12.8, 1.8, 1), (14.0, 1.95, 1)]
    rings = []
    for yy, r, _ in prof:
        rings.append([(x + U(-0.035, 0.035), h + U(-0.03, 0.03), z + U(-0.035, 0.035)) for x, h, z in octagon(r, yy)])
    p.loft(rings, [("stone", t) for _, _, t in prof[:-1]])
    # iron straps with a knot plate on two faces
    for yy in (4.1, 8.9):
        for a in (0, math.pi / 2, math.pi, math.pi * 1.5):
            c, s = math.cos(a), math.sin(a)
            stick(p, (c * 1.02, yy - 0.45, s * 1.02), (c * 1.02, yy + 0.35, s * 1.02), 0.34, 0.1, "iron", 2)
    # a chip or two out of the foot
    for a in (0.7, 3.9):
        hall.rock(p, (math.cos(a) * 1.8, 0.12, math.sin(a) * 1.8), 0.36, 0.26, "stone", 2)
    return p.finish()


def furnace():
    """A hearth as tall as a house: battered walls, an arched mouth of dull
    coals to -Z, a hood drawing in to a flue."""
    p = Piece("forge_furnace")
    # base courses, left and right of the mouth and behind
    for row in range(4):
        y0, y1 = row * 0.62, row * 0.62 + 0.62
        k = 1.0 - row * 0.035
        for sx in (-1, 1):
            x = 0.95
            while x < 2.35 * k:
                w = min(U(0.55, 0.85), 2.4 * k - x)
                if w < 0.2:
                    break
                lo, hi = sorted((sx * x, sx * (x + w)))
                slab(p, (lo, y0, -1.5 * k + U(0, 0.05)), (hi, y1, -0.7), "stone", rng.choice((1, 2, 2, 3)), chip=0.04)
                x += w
            slab(p, (min(sx * 1.5 * k, sx * 2.4 * k), y0, -0.75), (max(sx * 1.5 * k, sx * 2.4 * k), y1, 1.5 * k), "stone", rng.choice((1, 2, 3)), chip=0.04)
        slab(p, (-1.6, y0, 0.9), (1.6, y1, 1.5 * k), "stone", 2, chip=0.03)
    # the mouth: dark cheeks, coals heaped on a grate, dull
    p.face([(-1.6, 0, 0.9), (1.6, 0, 0.9), (1.6, 2.5, 0.9), (-1.6, 2.5, 0.9)], "dark", 1, (0, 0, -1))
    for sx in (-1, 1):
        p.face([(sx * 0.97, 0, -1.4), (sx * 0.97, 0, 0.9), (sx * 0.97, 2.5, 0.9), (sx * 0.97, 2.5, -1.4)], "dark", 2, (-sx, 0, 0))
    slab(p, (-0.96, 0.0, -1.35), (0.96, 0.45, 0.9), "stone", 3)
    for _ in range(26):
        hall.rock(p, (U(-0.8, 0.8), 0.48 + U(0, 0.16), U(-1.0, 0.7)), U(0.14, 0.24), 0.15, "ember" if U(0, 1) < 0.3 else "dark", 3 if U(0, 1) < 0.5 else 2)
    # lintel, hood, flue
    slab(p, (-1.7, 2.42, -1.62), (1.7, 3.0, -0.6), "stone", 1, chip=0.05)
    rings = []
    for y, hx, hz in ((2.9, 2.3, 1.45), (3.3, 2.35, 1.5), (3.45, 2.1, 1.35), (5.6, 0.95, 0.8), (5.7, 1.1, 0.95), (6.0, 1.1, 0.95), (6.1, 0.85, 0.75), (9.0, 0.8, 0.7)):
        rings.append([(sx * hx + U(-0.05, 0.05), y, sz * hz + U(-0.05, 0.05)) for sx, sz in ((1, 1), (1, -1), (-1, -1), (-1, 1))])
    p.loft(rings, [("stone", 1), ("stone", 2), ("stone", 2), ("iron", 2), ("iron", 2), ("stone", 2), ("stone", 3)])
    for x in (-0.9, 0.0, 0.9):
        stick(p, (x * 1.9, 3.4, -1.46), (x * 0.75, 5.6, -0.86), 0.14, 0.06, "iron", 2)
    return p.finish()


def ladle():
    """A great crucible on its chains; origin the top of the chain, 7 m up."""
    p = Piece("forge_ladle")
    link_chain(p, (0, 0, 0), 4.2, 0.5)
    stick(p, (-0.95, -4.3, 0), (0.95, -4.3, 0), 0.16, 0.2, "iron", 2)
    for sx in (-1, 1):
        stick(p, (sx * 0.9, -4.3, 0), (sx * 0.98, -5.6, 0), 0.1, 0.07, "iron", 2)
    ringed(p, (0, -7.0, 0), (0, 1, 0), [(0.0, 0.45, ("iron", 3)), (0.12, 0.62, ("iron", 2)), (0.7, 0.85, ("iron", 3)), (0.78, 0.92, ("iron", 1)), (0.94, 0.92, ("iron", 2)),
                                       (1.0, 0.86, ("iron", 3)), (1.62, 0.95, ("iron", 1)), (1.72, 0.95, ("iron", 2)), (1.72, 0.84, ("dark", 1)), (1.4, 0.8, ("ember", 3)), (1.4, 0.0, ("ember", 3))], sides=10)
    stick(p, (0.0, -5.5, -0.85), (0.0, -5.38, -1.15), 0.34, 0.12, "iron", 2)
    return p.finish()


def chain():
    p = Piece("forge_chain")
    link_chain(p, (0, 0, 0), 5.0, 0.42)
    stick(p, (0, -4.95, 0), (0, -5.3, 0), 0.1, 0.1, "iron", 2)
    stick(p, (0, -5.3, 0), (0.22, -5.5, 0), 0.09, 0.09, "iron", 2)
    stick(p, (0.22, -5.5, 0), (0.34, -5.28, 0), 0.07, 0.07, "iron", 1)
    return p.finish()


def gear():
    """A great toothed wheel standing on its edge, its axle along z."""
    p = Piece("forge_gear")
    n = 14
    for a0 in range(n):
        a, b = math.tau * a0 / n, math.tau * (a0 + 1) / n
        ring = []
        for r, z in ((2.0, -0.18), (2.5, -0.2), (2.5, 0.2), (2.0, 0.18)):
            ring.append([(math.cos(q) * r, 2.75 + math.sin(q) * r, z) for q in (a, b)])
        for i in range(4):
            u, v = ring[i], ring[(i + 1) % 4]
            m = (a + b) / 2
            tw = [(0, 0, -1), (math.cos(m), math.sin(m), 0), (0, 0, 1), (-math.cos(m), -math.sin(m), 0)][i]
            p.face([u[0], u[1], v[1], v[0]], "iron", (2, 1, 2, 3)[i], tw)
        if a0 != 9:     # one tooth is broken off
            m = (a + b) / 2
            stick(p, (math.cos(m) * 2.45, 2.75 + math.sin(m) * 2.45, 0), (math.cos(m) * 2.75, 2.75 + math.sin(m) * 2.75, 0), 0.34, 0.36, "iron", 2)
    for k in range(5):
        a = math.tau * k / 5 + 0.2
        beam(p, (math.cos(a) * 0.3, 2.75 + math.sin(a) * 0.3, 0), (math.cos(a) * 2.05, 2.75 + math.sin(a) * 2.05, 0), 0.26, 0.2, "wood_dark", 1)
    ringed(p, (0, 2.75, -0.4), (0, 0, 1), [(0.0, 0.2, ("iron", 1)), (0.12, 0.42, ("iron", 2)), (0.68, 0.42, ("iron", 1)), (0.8, 0.2, ("iron", 2))], sides=8)
    return p.finish()


def statue():
    """A dwarf smith-king in stone, hands on a great club, on a plinth: 7 m."""
    p = Piece("forge_statue")
    slab(p, (-1.5, 0, -1.3), (1.5, 0.9, 1.3), "stone", 2, chip=0.05)
    slab(p, (-1.25, 0.88, -1.1), (1.25, 1.25, 1.1), "stone", 1, chip=0.04)
    for sx in (-1, 1):     # boots and legs
        slab(p, (min(sx * 0.2, sx * 0.85), 1.24, -0.85), (max(sx * 0.2, sx * 0.85), 1.75, 0.35), "stone", 2, chip=0.05)
        slab(p, (min(sx * 0.22, sx * 0.8), 1.7, -0.4), (max(sx * 0.22, sx * 0.8), 2.7, 0.4), "stone", 2, chip=0.04)
    rings = []     # the body: a smith's apron, wide shoulders
    for y, w, d in ((2.55, 1.0, 0.62), (3.0, 1.05, 0.68), (3.7, 1.0, 0.66), (4.6, 1.42, 0.7), (4.95, 1.3, 0.6), (5.1, 0.6, 0.45)):
        rings.append([(sx * w + U(-0.04, 0.04), y, sz * d + U(-0.04, 0.04)) for sx, sz in ((0.7, 1), (1, 0.6), (1, -0.6), (0.7, -1), (-0.7, -1), (-1, -0.6), (-1, 0.6), (-0.7, 1))])
    p.loft(rings, [("stone", 2), ("stone", 1), ("stone", 2), ("stone", 1), ("stone", 1)])
    slab(p, (-1.08, 3.02, -0.74), (1.08, 3.3, 0.74), "iron", 2)     # belt
    for sx in (-1, 1):     # arms down to the club
        stick(p, (sx * 1.35, 4.7, -0.05), (sx * 1.25, 3.7, -0.6), 0.52, 0.55, "stone", 2)
        stick(p, (sx * 1.25, 3.75, -0.55), (sx * 0.2, 3.55, -1.05), 0.42, 0.44, "stone", 1)
    rings = []     # head and helm
    for y, w, d in ((4.95, 0.5, 0.5), (5.3, 0.62, 0.62), (5.85, 0.64, 0.64), (5.9, 0.74, 0.74), (6.1, 0.74, 0.74), (6.55, 0.5, 0.5), (6.85, 0.1, 0.1)):
        rings.append([(sx * w, y, sz * d) for sx, sz in ((0.6, 1), (1, 0.6), (1, -0.6), (0.6, -1), (-0.6, -1), (-1, -0.6), (-1, 0.6), (-0.6, 1))])
    p.loft(rings, [("stone", 1), ("stone", 1), ("stone", 1), ("iron", 2), ("stone", 1), ("stone", 0)])
    for k, x in enumerate((-0.34, 0.0, 0.34)):     # the beard in three plaits
        stick(p, (x, 5.45, -0.62), (x * 1.1, 4.0 - (k == 1) * 0.3, -0.92), 0.33, 0.22, "stone", 0 if k == 1 else 1)
    stick(p, (0, 5.75, -0.6), (0, 5.45, -0.76), 0.16, 0.16, "stone", 0)     # nose
    for sx in (-1, 1):
        slab(p, (min(sx * 0.12, sx * 0.42), 5.68, -0.7), (max(sx * 0.12, sx * 0.42), 5.78, -0.55), "dark", 2)
    stick(p, (0, 1.5, -1.05), (0, 4.0, -1.05), 0.16, 0.16, "stone", 2)     # the club, head down
    slab(p, (-0.25, 1.2, -1.32), (0.75, 1.62, -0.8), "iron", 2, chip=0.04)
    return p.finish()


def great_anvil():
    """The Forge-Master's anvil, 5 m long and 2.4 m tall: he works behind it."""
    p = Piece("forge_great_anvil")
    slab(p, (-1.7, 0.0, -0.95), (1.7, 0.42, 0.95), "stone", 1, chip=0.05)
    slab(p, (-1.35, 0.4, -0.75), (1.35, 0.8, 0.75), "iron", 2)
    slab(p, (-0.8, 0.76, -0.5), (0.8, 1.6, 0.5), "iron", 3)
    slab(p, (-1.55, 1.5, -0.72), (1.45, 2.4, 0.72), "iron", 2, top=("iron", 0))
    ringed(p, (1.35, 2.0, 0), (1, 0.12, 0), [(0.0, 0.55, ("iron", 1)), (0.7, 0.46, ("iron", 1)), (1.3, 0.24, ("iron", 0)), (1.65, 0.02, ("iron", 0))], sides=9)
    slab(p, (-2.1, 1.75, -0.5), (-1.5, 2.36, 0.5), "iron", 1, top=("iron", 0))
    for x in (-1.0, 0.0, 1.0):
        stick(p, (x, 1.98, -0.73), (x, 2.16, -0.73), 0.3, 0.05, "gold", 3)
    return p.finish()


def bridge():
    p = Piece("forge_bridge")
    z = -1.0
    while z < 0.99:
        d = min(U(0.42, 0.62), 1.0 - z)
        if 1.0 - z - d < 0.25:
            d = 1.0 - z
        slab(p, (-1.1, -0.28, z), (1.1, 0.0, z + d), "flag", rng.choice((1, 1, 2)), chip=0.012)
        z += d
    for sx in (-1, 1):
        slab(p, (min(sx * 0.98, sx * 1.22), -0.45, -1.0), (max(sx * 0.98, sx * 1.22), 0.2, 1.0), "stone", 2, chip=0.03)
        slab(p, (min(sx * 0.96, sx * 1.24), -0.5, -0.18), (max(sx * 0.96, sx * 1.24), 0.62, 0.18), "stone", 1, chip=0.05)
        stick(p, (sx * 1.1, 0.5, -1.0), (sx * 1.1, 0.5, 1.0), 0.05, 0.07, "iron", 2)
    slab(p, (-0.9, -0.75, -0.7), (0.9, -0.26, 0.7), "stone", 3, chip=0.03)
    return p.finish()


def basalt(name, columns):
    """A knot of six-sided basalt columns, broken off at different heights."""
    p = Piece(name)
    r = 0.42
    for (q, s, h) in columns:
        x = (q + s * 0.5) * r * 1.74
        z = s * r * 1.5
        rr = r * U(0.93, 1.02)
        tilt = (U(-0.12, 0.12), U(-0.12, 0.12))
        rings = []
        for y in (-0.4, h * 0.6, h):
            rings.append([(x + math.cos(math.pi / 6 + math.tau * j / 6) * rr, y + (tilt[0] * math.cos(math.tau * j / 6) + tilt[1] * math.sin(math.tau * j / 6)) * (y == h),
                           z + math.sin(math.pi / 6 + math.tau * j / 6) * rr) for j in range(6)])
        t = rng.choice((2, 2, 3))
        p.loft(rings, [("stone", t), ("stone", t)])
    return p.finish()


BUILDERS = {
    "forge_hammer_head": hammer_head, "forge_hammer_stem": hammer_stem, "forge_gantry_post": gantry_post, "forge_gantry_beam": gantry_beam,
    "forge_cam": cam, "forge_bellows_stand": bellows_stand, "forge_bellows_board": bellows_board, "forge_bellows_bag": bellows_bag,
    "forge_anvil": anvil, "forge_ingots": ingots, "forge_coal": coal, "forge_quench": quench, "forge_rack": rack, "forge_mould": mould, "forge_tongs": tongs,
    "forge_pillar": pillar, "forge_furnace": furnace, "forge_ladle": ladle, "forge_chain": chain, "forge_gear": gear, "forge_statue": statue,
    "forge_great_anvil": great_anvil, "forge_bridge": bridge,
    "forge_basalt_a": lambda: basalt("forge_basalt_a", [(0, 0, 1.9), (1, 0, 1.2), (0, 1, 1.45), (-1, 1, 0.7), (-1, 0, 1.0), (1, -1, 0.5)]),
    "forge_basalt_b": lambda: basalt("forge_basalt_b", [(0, 0, 0.9), (1, 0, 0.55), (0, -1, 0.35), (-1, 1, 1.25)]),
    "forge_basalt_c": lambda: basalt("forge_basalt_c", [(0, 0, 3.4), (1, 0, 2.5), (0, 1, 2.9), (-1, 1, 1.9), (-1, 0, 2.2), (0, -1, 1.4), (1, -1, 1.7), (2, -1, 0.8)]),
}
GREAT = ("forge_pillar", "forge_furnace", "forge_ladle", "forge_chain", "forge_gear", "forge_statue", "forge_great_anvil", "forge_bridge", "forge_basalt_c")


if __name__ == "__main__":
    only = [n for a in args if a.startswith("--only=") for n in a.split("=", 1)[1].split(",")]
    sheet = next((a.split("=", 1)[1] for a in args if a.startswith("--sheet=")), "")
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    built = {n: f() for n, f in BUILDERS.items() if not only or n in only}
    if "--no-export" not in args:
        out = os.path.join(palette.ROOT, "assets", "blender")
        for n, obj in built.items():
            palette.export(obj, os.path.join(out, n + ".glb"), rays=32, reach=1.5 if n in GREAT else 0.5, ground=n not in ("forge_ladle", "forge_chain", "forge_bridge", "forge_cam", "forge_bellows_bag", "forge_bellows_board"))
    if sheet:
        import yule_build as yb
        folder = os.path.dirname(sheet)
        for n, obj in built.items():
            zs = [v.co.z for v in obj.data.vertices]
            obj.location.z = max(0.0, -min(zs))
            yb.tile(obj, os.path.join(folder, n + ".png"), 560, 480, sum(len(q.vertices) - 2 for q in obj.data.polygons))
        ims = [bpy.data.images.load(os.path.join(folder, n + ".png")) for n in built]
        import numpy as np
        cols = 6
        rows = math.ceil(len(ims) / cols)
        big = np.zeros((rows * 480, cols * 560, 4), dtype=np.float32)
        for i, im in enumerate(ims):
            px = np.empty(560 * 480 * 4, dtype=np.float32)
            im.pixels.foreach_get(px)
            r, c = i // cols, i % cols
            y = (rows - 1 - r) * 480
            big[y:y + 480, c * 560:(c + 1) * 560] = px.reshape(480, 560, 4)
        img = bpy.data.images.new("sheet", cols * 560, rows * 480)
        img.pixels.foreach_set(big.ravel())
        img.filepath_raw = sheet
        img.file_format = "PNG"
        img.save()
