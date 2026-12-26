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
  forge_mould, forge_tongs, forge_cart (an ore tub on its bit of track)
Combat: forge_slag (the slag roller's ball, origin its middle),
  forge_mask_plate (what falls off the Forge-Master's mask)
Great pieces (the hall, the far cavern):
  forge_pillar 14 m, forge_furnace, forge_ladle and forge_chain (origin their
  top), forge_gear, forge_statue, forge_great_anvil, forge_bridge (2 m along
  z, 2.2 m wide, its top at y 0), forge_basalt_a / _b / _c, forge_stamps (a
  stamp mill), forge_crane (its foot 3 m under the origin), forge_headframe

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


def shovel(p, blade, grip):
    """A coal shovel, its blade at `blade` running down past it."""
    a, b = Vector(blade), Vector(grip)
    d = (b - a).normalized()
    side = d.cross(Vector((0, 0, 1))).normalized()
    out = d.cross(side).normalized()
    stick(p, tuple(a), tuple(b), 0.034, 0.034, "wood", 1)
    stick(p, tuple(b - side * 0.09), tuple(b + side * 0.09), 0.036, 0.036, "wood", 2)
    stick(p, tuple(a - d * 0.02), tuple(a + d * 0.16), 0.05, 0.05, "iron", 2)
    rings = []
    for t, w, bow in ((0.02, 0.07, 0.0), (-0.03, 0.125, 0.012), (-0.2, 0.12, 0.02), (-0.27, 0.05, 0.03)):
        c = a + d * t
        rings.append([tuple(c - side * w + out * 0.03), tuple(c + out * bow * -1.0), tuple(c + side * w + out * 0.03),
                      tuple(c + side * w + out * 0.045), tuple(c + out * (0.016 - bow)), tuple(c - side * w + out * 0.045)])
    p.loft(rings, [("iron", 1), ("iron", 1), ("iron", 0)])


def coal():
    """A real heap: a mound of fines under the lumps, a shovel left in it."""
    p = Piece("forge_coal")
    rings = []
    turn = U(0, 1)
    jit = [U(0.82, 1.14) for _ in range(11)]
    for r, y in ((0.66, -0.02), (0.56, 0.07), (0.36, 0.22), (0.14, 0.33), (0.02, 0.36)):
        rings.append([(math.cos(turn + math.tau * j / 11) * r * jit[j], y + U(-0.015, 0.015), math.sin(turn + math.tau * j / 11) * r * jit[j] * 0.86) for j in range(11)])
    p.loft(rings, [("dark", 2), ("dark", 1), ("dark", 2), ("dark", 1)])
    for i in range(24):
        a = math.tau * i * 0.381966 + U(-0.2, 0.2)
        r = 0.1 + 0.52 * math.sqrt((i + 0.5) / 24)
        s = U(0.055, 0.12) * (1.15 if i < 8 else 0.95)
        hall.rock(p, (math.cos(a) * r, max(0.02, 0.37 - r * 0.62) + s * 0.25, math.sin(a) * r * 0.86), s, s * 0.8, "dark" if U(0, 1) < 0.65 else "iron", 3 if U(0, 1) < 0.4 else 2)
    for x, z in ((0.78, 0.2), (-0.7, -0.42), (0.35, -0.7)):
        hall.rock(p, (x, 0.03, z), U(0.04, 0.07), 0.05, "dark", 2)
    shovel(p, (0.16, 0.24, -0.06), (0.52, 1.12, 0.16))
    return p.finish()


def staves(p, at, r0, r1, h, n=12, wall=0.05, key="wood", long=1.0):
    """A coopered tub: staves of uneven height, hollow, two iron hoops."""
    x, y, z = at
    for j in range(n):
        a0, a1 = math.tau * j / n + 0.012, math.tau * (j + 1) / n - 0.012
        top = h + U(-0.02, 0.02)
        def pt(a, r, yy):
            return (x + math.cos(a) * r * long, yy, z + math.sin(a) * r)
        lo = [pt(a0, r0, y), pt(a1, r0, y), pt(a1, r0 - wall, y), pt(a0, r0 - wall, y)]
        hi = [pt(a0, r1, y + top), pt(a1, r1, y + top), pt(a1, r1 - wall, y + top), pt(a0, r1 - wall, y + top)]
        p.loft([lo, hi], [(key, rng.choice((1, 2, 2)))])
    for t in (0.2, 0.74):
        r = r0 + (r1 - r0) * t + 0.008
        yy = y + h * t
        rings = [[(x + math.cos(math.tau * j / n) * q * long, yy + dy, z + math.sin(math.tau * j / n) * q) for j in range(n)] for q, dy in ((r, -0.028), (r + 0.012, -0.02), (r + 0.012, 0.02), (r, 0.028))]
        p.loft(rings, [("iron", 2), ("iron", 1), ("iron", 2)], caps=False)


def pincers(p, jaw, spread, up, tone=2):
    """A smith's tongs hung over a rim: the jaws at `jaw`, handles along `up`."""
    j, u, s = Vector(jaw), Vector(up), Vector(spread)
    L = u.length
    piv = j + u * 0.2
    for k in (-1, 1):
        stick(p, tuple(piv), tuple(j + u * 0.09 + s * k * 0.55), 0.026, 0.03, "iron", tone)
        stick(p, tuple(j + u * 0.09 + s * k * 0.55), tuple(j + s * k * 0.12), 0.024, 0.03, "iron", tone)
        stick(p, tuple(piv), tuple(j + u + s * -k * 0.8), 0.022, 0.024, "iron", tone + (k > 0))
    bolt(p, tuple(piv), tuple(u.cross(s).normalized()), 0.024)


def quench():
    """A long coopered tub of black water on two bearers; a club head cooling."""
    p = Piece("forge_quench")
    for x in (-0.36, 0.36):
        beam(p, (x, 0.05, -0.36), (x, 0.05, 0.36), 0.12, 0.1, "wood_dark", 1, wobble=0.004)
    staves(p, (0, 0.09, 0), 0.31, 0.37, 0.42, n=14, long=1.75)
    n = 14
    ring = [(math.cos(math.tau * j / n) * 0.315 * 1.75, 0.38, math.sin(math.tau * j / n) * 0.315) for j in range(n)]
    p.face(ring, "paint_black", 2, (0, 1, 0))
    club(p, (0.2, 0.33, 0.02), (0.56, 1.28, 0.2), 0.95)
    pincers(p, (-0.36, 0.3, -0.1), (0.11, 0, 0.03), (-0.1, 0.62, -0.26))
    # a rag over the edge
    p.loft([[(-0.12, 0.53, -0.3), (0.1, 0.54, -0.3), (0.1, 0.52, -0.33), (-0.12, 0.51, -0.33)], [(-0.13, 0.52, -0.4), (0.1, 0.53, -0.4), (0.1, 0.51, -0.38), (-0.13, 0.5, -0.38)],
            [(-0.11, 0.27, -0.41), (0.07, 0.31, -0.4), (0.07, 0.31, -0.385), (-0.11, 0.27, -0.395)]], [("sack", 2), ("sack", 1)])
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
    """The casting bench: two stone moulds with club heads cooling in them,
    the third one's lid prised off and leaning on it."""
    p = Piece("forge_mould")
    slab(p, (-0.62, 0.0, -0.36), (-0.34, 0.2, 0.36), "stone", 2, chip=0.05)
    slab(p, (0.34, 0.0, -0.36), (0.62, 0.2, 0.36), "stone", 2, chip=0.05)
    slab(p, (-0.72, 0.19, -0.42), (0.72, 0.31, 0.42), "stone", 1, chip=0.02)
    head = [(-0.13, -0.05), (0.02, -0.07), (0.13, -0.11), (0.16, 0.0), (0.12, 0.09), (-0.02, 0.05), (-0.13, 0.03)]
    for i, x in enumerate((-0.46, 0.0, 0.46)):
        z = U(-0.04, 0.04)
        slab(p, (x - 0.2, 0.3, z - 0.27), (x + 0.2, 0.42, z + 0.27), "flag", (2, 1, 2)[i], chip=0.03)
        # the hollow's rim, then the iron in it standing a little proud
        p.loft([[(x + a * 1.18, 0.421, z - 0.05 + b * 1.3) for a, b in head], [(x + a * 1.18, 0.424, z - 0.05 + b * 1.3) for a, b in head]], [("dark", 1)])
        if i != 1:
            p.loft([[(x + a, 0.424, z - 0.05 + b) for a, b in head], [(x + a * 0.8, 0.445, z - 0.05 + b * 0.78) for a, b in head]], [("iron", 1)])
        # its pouring channel
        slab(p, (x - 0.035, 0.415, z + 0.09), (x + 0.035, 0.427, z + 0.27), "dark", 1, chip=0.0)
    # the lid, on edge against the bench
    rings = []
    for t, o in ((0.0, 0.0), (0.05, 0.02)):
        rings.append([(-0.18 + 0.02 * o, 0.02, -0.66 + t), (0.2, 0.02, -0.66 + t), (0.2, 0.47, -0.5 + t), (-0.18, 0.45, -0.5 + t)])
    p.loft(rings, [("flag", 2)])
    # a small ladle left on the end
    ringed(p, (0.62, 0.31, -0.25), (0, 1, 0), [(0.0, 0.045, ("iron", 3)), (0.03, 0.075, ("iron", 2)), (0.1, 0.085, ("iron", 1)), (0.1, 0.065, ("dark", 1)), (0.06, 0.0, ("dark", 2))], sides=8)
    stick(p, (0.62, 0.38, -0.18), (0.68, 0.5, 0.42), 0.022, 0.026, "iron", 2)
    return p.finish()


def tongs():
    """The tool bin: an open slatted box with handles, tongs, a hammer, files
    and a finished club standing in it."""
    p = Piece("forge_tongs")
    w, d, h = 0.32, 0.23, 0.44
    p.face([(-w, 0.06, -d), (w, 0.06, -d), (w, 0.06, d), (-w, 0.06, d)], "dark", 1, (0, 1, 0))
    for sx in (-1, 1):
        for sz in (-1, 1):
            stick(p, (sx * w, 0.0, sz * d), (sx * w * 1.03, h + 0.05, sz * d * 1.03), 0.06, 0.06, "wood_dark", 1 + (sx * sz > 0))
    for i in range(4):
        y = 0.07 + i * 0.105
        k = 1.0 + 0.03 * i / 4
        for sz in (-1, 1):
            slab(p, (-w * k - 0.02, y, sz * d * k - 0.012), (w * k + 0.02, y + 0.09 + U(-0.008, 0.006), sz * d * k + 0.012), "wood", rng.choice((1, 2, 2)), chip=0.012)
        for sx in (-1, 1):
            slab(p, (sx * w * k - 0.012, y, -d * k), (sx * w * k + 0.012, y + 0.09 + U(-0.008, 0.006), d * k), "wood", rng.choice((1, 2, 2)), chip=0.02)
    for sx in (-1, 1):
        stick(p, (sx * (w + 0.05), 0.33, -0.09), (sx * (w + 0.05), 0.33, 0.09), 0.03, 0.03, "wood_dark", 2)
    pincers(p, (-0.16, 0.92, 0.02), (0.1, 0, 0.04), (0.04, -0.8, 0.0))
    pincers(p, (0.02, 0.8, -0.12), (0.03, 0, 0.09), (0.03, -0.7, 0.04), tone=3)
    club(p, (0.18, 0.3, 0.1), (0.3, 1.25, 0.26), 0.9)
    stick(p, (0.2, 0.1, -0.1), (0.27, 0.74, -0.15), 0.032, 0.032, "wood", 1)
    slab(p, (0.17, 0.7, -0.2), (0.38, 0.79, -0.11), "iron", 1)
    return p.finish()


def slag():
    """The slag roller's ball: a cooling lump, 0.16 in radius, its middle the
    origin; the last heat dull in a few seams (no glow)."""
    p = Piece("forge_slag")
    res = hall.bmesh.ops.create_icosphere(p.bm, subdivisions=2, radius=0.15)
    for v in res["verts"]:
        v.co *= U(0.9, 1.07)
    seen = {f for v in res["verts"] for f in v.link_faces}
    for f in seen:
        f.normal_update()
        roll = U(0, 1)
        f.material_index = p.mi("clay", 3) if roll < 0.1 else p.mi("dark" if roll < 0.4 else "iron", 2 if roll < 0.75 else 3)
    for _ in range(7):
        a, b = U(0, math.tau), U(-0.9, 0.9)
        c = math.sqrt(1 - b * b)
        hall.rock(p, (math.cos(a) * c * 0.135, b * 0.135, math.sin(a) * c * 0.135), U(0.03, 0.05), 0.035, "iron", 2)
    return p.finish()


def mask_plate():
    """A plate of the Forge-Master's mask: beaten iron, riveted, bent; 0.6 x
    0.42, its middle the origin, its face to +Z (he faces the green)."""
    p = Piece("forge_mask_plate")
    out = [(-0.3, 0.16), (-0.1, 0.21), (0.14, 0.19), (0.3, 0.08), (0.26, -0.12), (0.08, -0.21), (-0.2, -0.17), (-0.31, -0.02)]
    def bent(k, z):
        return [(x * k, y * k, z - 0.5 * x * x * k) for x, y in out]
    p.loft([bent(0.96, -0.028), bent(1.0, -0.01), bent(1.0, 0.012), bent(0.93, 0.03)], [("iron", 3), ("iron", 3), ("iron", 1)], )
    for x, y in out[::2] + [(0.02, 0.0)]:
        bolt(p, (x * 0.8, y * 0.8, 0.026 - 0.4 * x * x), (0, 0, 1), 0.026)
    return p.finish()


def cart():
    """An ore tub on four iron wheels, on its own bit of track; 1.5 m long, along x."""
    p = Piece("forge_cart")
    for sz in (-1, 1):
        stick(p, (-1.0, 0.075, sz * 0.27), (1.0, 0.075, sz * 0.27), 0.045, 0.05, "iron", 1)
    for i in range(5):
        x = -0.84 + i * 0.42 + U(-0.04, 0.04)
        beam(p, (x, 0.02, -0.44 + U(-0.05, 0.03)), (x, 0.02, 0.44 + U(-0.03, 0.05)), 0.13, 0.07, "wood_dark", 1 + i % 2, wobble=0.006)
    for x in (-0.36, 0.36):
        for sz in (-1, 1):
            ringed(p, (x, 0.24, sz * 0.23), (0, 0, sz), [(0.0, 0.17, ("iron", 2)), (0.02, 0.17, ("iron", 1)), (0.025, 0.145, ("iron", 2)), (0.08, 0.145, ("iron", 1)), (0.08, 0.05, ("iron", 3)), (0.12, 0.045, ("iron", 2))], sides=10, wob=0.01)
        ringed(p, (x, 0.24, -0.24), (0, 0, 1), [(0.0, 0.03, ("iron", 2)), (0.48, 0.03, ("iron", 2))], sides=6)
    slab(p, (-0.62, 0.31, -0.24), (0.62, 0.38, 0.24), "wood_dark", 2)
    # the tub: planks between iron ribs, flaring upwards, open
    lo, hi = (0.5, 0.25), (0.68, 0.4)
    y0, y1 = 0.37, 0.9
    for i in range(4):
        a, b = i / 4, (i + 0.93) / 4
        def rim(t, inset):
            hx, hz = lo[0] + (hi[0] - lo[0]) * t - inset, lo[1] + (hi[1] - lo[1]) * t - inset
            return hx, hz, y0 + (y1 - y0) * t
        for sz in (-1, 1):
            q = []
            for t in (a, b):
                hx, hz, y = rim(t, 0)
                q.append([(-hx, y, sz * hz), (hx, y, sz * hz), (hx - 0.03, y, sz * (hz - 0.035)), (-hx + 0.03, y, sz * (hz - 0.035))])
            p.loft(q, [("wood", rng.choice((1, 2, 2)))])
        for sx in (-1, 1):
            q = []
            for t in (a, b):
                hx, hz, y = rim(t, 0)
                q.append([(sx * hx, y, -hz), (sx * hx, y, hz), (sx * (hx - 0.035), y, hz - 0.03), (sx * (hx - 0.035), y, -hz + 0.03)])
            p.loft(q, [("wood", rng.choice((1, 2, 2)))])
    for sx in (-1, 1):
        for sz in (-1, 1):
            stick(p, (sx * 0.5, y0 - 0.02, sz * 0.25), (sx * 0.69, y1 + 0.03, sz * 0.41), 0.075, 0.075, "iron", 2)
            stick(p, (sx * 0.17, y0, sz * 0.262), (sx * 0.22, y1 + 0.01, sz * 0.413), 0.06, 0.03, "iron", 2)
    for sz in (-1, 1):
        stick(p, (-0.7, y1 + 0.015, sz * 0.41), (0.7, y1 + 0.015, sz * 0.41), 0.05, 0.05, "iron", 1)
    for sx in (-1, 1):
        stick(p, (sx * 0.69, y1 + 0.015, -0.41), (sx * 0.69, y1 + 0.015, 0.41), 0.05, 0.05, "iron", 1)
        stick(p, (sx * 0.62, 0.35, 0), (sx * 0.8, 0.33, 0), 0.07, 0.06, "iron", 2)     # coupling
    p.face([(-0.62, 0.8, -0.35), (0.62, 0.8, -0.35), (0.62, 0.8, 0.35), (-0.62, 0.8, 0.35)], "dark", 2, (0, 1, 0))
    for i in range(17):
        a = math.tau * i * 0.381966
        r = math.sqrt((i + 0.5) / 17)
        hall.rock(p, (math.cos(a) * r * 0.5, 0.86 + 0.16 * (1 - r) + U(-0.02, 0.02), math.sin(a) * r * 0.26), U(0.09, 0.15), 0.1, rng.choice(("stone", "clay", "iron", "stone")), rng.choice((2, 3)))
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
    """A hearth as tall as a house: battered walls, a mouth to -Z with a fire
    burning in it, a hood drawing in to a flue."""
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
    # the mouth: a lining glowing low down, dark above, coals and a fire
    p.face([(-1.6, 0, 0.9), (1.6, 0, 0.9), (1.6, 2.5, 0.9), (-1.6, 2.5, 0.9)], "dark", 1, (0, 0, -1))
    for sx in (-1, 1):
        p.face([(sx * 0.97, 1.5, -1.4), (sx * 0.97, 1.7, 0.9), (sx * 0.97, 2.5, 0.9), (sx * 0.97, 2.5, -1.4)], "dark", 2, (-sx, 0, 0))
        p.face([(sx * 0.97, 0, -1.4), (sx * 0.97, 0, 0.9), (sx * 0.97, 1.7, 0.9), (sx * 0.97, 1.5, -1.4)], "clay", 3, (-sx, 0, 0))
    p.face([(-0.97, 0.4, 0.88), (0.97, 0.4, 0.88), (0.97, 1.35, 0.88), (0.3, 1.75, 0.88), (-0.45, 1.6, 0.88), (-0.97, 1.3, 0.88)], "clay", 2, (0, 0, -1))
    slab(p, (-0.96, 0.0, -1.35), (0.96, 0.45, 0.9), "stone", 3)
    for _ in range(26):
        hall.rock(p, (U(-0.8, 0.8), 0.48 + U(0, 0.16), U(-1.0, 0.7)), U(0.14, 0.24), 0.15, "ember" if U(0, 1) < 0.55 else "dark", rng.choice((1, 2, 2, 3)))
    for x, z, h, r in ((-0.05, 0.1, 1.35, 0.4), (-0.52, -0.1, 0.8, 0.27), (0.5, 0.0, 0.95, 0.3), (0.2, -0.55, 0.6, 0.22), (-0.3, 0.45, 1.05, 0.28)):
        lean, turn = U(-0.12, 0.12), U(0, 1)
        def tongue(y, k, dx=0.0):
            return [(x + dx + math.cos(turn + math.tau * j / 6) * r * k * U(0.9, 1.1), 0.5 + y, z + math.sin(turn + math.tau * j / 6) * r * k * 0.8) for j in range(6)]
        p.loft([tongue(0, 0.75), tongue(h * 0.28, 1.0), tongue(h * 0.62, 0.55, lean * 0.6), tongue(h, 0.04, lean)], [("flame", 0), ("flame", 1), ("flame", 2)], caps=False)
    # lintel, hood, flue
    slab(p, (-1.7, 2.42, -1.62), (1.7, 3.0, -0.6), "stone", 1, chip=0.05)
    rings = []
    for y, hx, hz in ((2.9, 2.3, 1.45), (3.3, 2.35, 1.5), (3.45, 2.1, 1.35), (5.6, 0.95, 0.8), (5.7, 1.1, 0.95), (6.0, 1.1, 0.95), (6.1, 0.85, 0.75), (9.0, 0.8, 0.7)):
        rings.append([(sx * hx + U(-0.05, 0.05), y, sz * hz + U(-0.05, 0.05)) for sx, sz in ((1, 1), (1, -1), (-1, -1), (-1, 1))])
    p.loft(rings, [("stone", 1), ("stone", 2), ("stone", 2), ("iron", 2), ("iron", 2), ("stone", 2), ("stone", 3)])
    for x in (-0.9, 0.0, 0.9):
        stick(p, (x * 1.9, 3.4, -1.46), (x * 0.75, 5.6, -0.86), 0.14, 0.06, "iron", 2)
    return p.finish()


def rubble(which):
    """Broken basalt lying in a heap, 0.6 m across: slabs and chips."""
    def build():
        p = Piece("forge_rubble_" + which)
        for i in range({"a": 6, "b": 4, "c": 8}[which]):
            a = math.tau * i * 0.381966 + U(-0.4, 0.4)
            r = 0.0 if i == 0 else U(0.14, 0.42)
            s = (U(0.13, 0.2) if i < 2 else U(0.05, 0.11)) * (1.3 if which == "b" else 1.0)
            x, z = math.cos(a) * r, math.sin(a) * r
            hall.rock(p, (x, s * 0.35, z), s, s * U(0.6, 1.0), "stone", rng.choice((1, 2, 2, 3)))
        return p.finish()
    return build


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
    """A dwarf smith-king in stone, 7 m: a fur-collared cloak over a smith's
    apron, plaited beard, crowned helm, both hands on the grip of a great
    club standing head down before him. A piece of the plinth has gone."""
    p = Piece("forge_statue")
    S = "stone"
    slab(p, (-1.6, 0, -1.45), (1.6, 0.55, 1.4), S, 2, chip=0.03)
    slab(p, (-1.4, 0.53, -1.25), (1.4, 1.02, 1.2), S, 1, chip=0.03)
    slab(p, (-1.5, 1.0, -1.35), (1.5, 1.22, 1.3), S, 2, chip=0.03)
    for k in range(5):     # a band of cut diamonds round the plinth's face
        x = -1.0 + k * 0.5
        p.loft([[(x - 0.16, 0.78, -1.25), (x, 0.92, -1.25), (x + 0.16, 0.78, -1.25), (x, 0.64, -1.25)], [(x - 0.03, 0.78, -1.32), (x, 0.81, -1.32), (x + 0.03, 0.78, -1.32), (x, 0.75, -1.32)]], [(S, 0)])
    hall.rock(p, (1.75, 0.16, -1.1), 0.32, 0.24, S, 2)

    def ring(y, w, d, z=0.0, n=10, sq=0.72):
        out = []
        for j in range(n):
            a = math.tau * (j + 0.5) / n
            c, s = math.cos(a), math.sin(a)
            out.append((math.copysign(abs(c) ** sq, c) * w * U(0.985, 1.015), y, z + math.copysign(abs(s) ** sq, s) * d * U(0.985, 1.015)))
        return out

    for sx in (-1, 1):     # boots with turned-up toes, gaiters, thick legs
        x = sx * 0.55
        p.loft([[(x + q[0], q[1], q[2]) for q in ring(1.2, 0.4, 0.62, -0.22)], [(x + q[0], q[1], q[2]) for q in ring(1.5, 0.38, 0.6, -0.22)],
                [(x + q[0], q[1], q[2]) for q in ring(1.72, 0.32, 0.38, -0.02)], [(x + q[0], q[1], q[2]) for q in ring(2.05, 0.36, 0.4, 0.0)],
                [(x + q[0], q[1], q[2]) for q in ring(2.1, 0.42, 0.45, 0.0)], [(x + q[0], q[1], q[2]) for q in ring(2.25, 0.42, 0.45, 0.0)],
                [(x + q[0], q[1], q[2]) for q in ring(2.3, 0.36, 0.4, 0.0)], [(x + q[0], q[1], q[2]) for q in ring(2.9, 0.44, 0.46, 0.0)]],
               [(S, 2), (S, 1), (S, 2), (S, 2), (S, 1), (S, 1), (S, 2)])
    # tunic and barrel of a body
    p.loft([ring(2.35, 1.06, 0.66), ring(2.5, 1.08, 0.7), ring(3.15, 0.98, 0.72, -0.03), ring(3.55, 1.04, 0.8, -0.06), ring(4.2, 1.16, 0.78, -0.03), ring(4.7, 1.12, 0.62), ring(5.0, 0.62, 0.48)],
           [(S, 1), (S, 2), (S, 2), (S, 1), (S, 1), (S, 1)])
    # the apron: a slab hanging in front, a pocket on it
    p.loft([[(-0.5, 4.25, -0.72), (0.5, 4.25, -0.72), (0.5, 4.25, -0.86), (-0.5, 4.25, -0.86)], [(-0.72, 3.35, -0.74), (0.72, 3.35, -0.74), (0.72, 3.35, -0.92), (-0.72, 3.35, -0.92)],
            [(-0.78, 2.15, -0.68), (0.78, 2.08, -0.68), (0.78, 2.08, -0.86), (-0.78, 2.15, -0.86)]], [(S, 0), (S, 1)])
    # belt with a great buckle
    p.loft([ring(3.08, 1.03, 0.94, -0.03), ring(3.12, 1.09, 0.99, -0.03), ring(3.34, 1.09, 1.0, -0.03), ring(3.38, 1.03, 0.95, -0.03)], [("iron", 2), ("iron", 2), ("iron", 2)])
    slab(p, (-0.27, 3.0, -1.14), (0.27, 3.46, -0.98), "iron", 1, chip=0.02)
    # the cloak, falling to the plinth behind, in folds
    n = 9
    rings = []
    for y, w, d in ((1.22, 1.3, 0.95), (2.6, 1.28, 0.86), (4.1, 1.34, 0.82), (4.85, 1.16, 0.66)):
        front = []
        back = []
        for j in range(n):
            a = -0.12 + (math.pi + 0.24) * j / (n - 1)
            f = 1.0 + (0.07 if j % 2 else -0.05) * (1.6 if y < 2 else 1.0)
            front.append((math.cos(a) * w * f, y, math.sin(a) * d * f))
            back.append((math.cos(a) * (w * f - 0.13), y, math.sin(a) * (d * f - 0.13)))
        rings.append(front + back[::-1])
    p.loft(rings, [(S, 2), (S, 3), (S, 2)])
    # fur collar and round shoulder plates
    p.loft([ring(4.62, 1.2, 0.76, 0.02, 12, 0.85), ring(4.8, 1.34, 0.86, 0.02, 12, 0.85), ring(5.02, 1.1, 0.74, 0.03, 12, 0.85), ring(5.12, 0.6, 0.5, 0.03, 12, 0.85)], [(S, 1), (S, 0), (S, 1)])
    for sx in (-1, 1):
        for k, (r, y) in enumerate(((0.56, 4.55), (0.48, 4.78))):
            hall.rock(p, (sx * (1.26 - k * 0.1), y, -0.08), r, r * 0.62, "iron" if k == 0 else S, 1)
        # upper arm, bracer, hand on the grip
        ringed(p, (sx * 1.34, 4.6, -0.08), (sx * -0.02, -1.0, -0.42), [(0.0, 0.34, (S, 2)), (0.5, 0.36, (S, 1)), (1.05, 0.29, (S, 2))], sides=8)
        ringed(p, (sx * 1.33, 3.72, -0.44), (sx * -1.1, -0.02, -0.82), [(0.0, 0.3, ("iron", 2)), (0.1, 0.35, ("iron", 1)), (0.72, 0.29, ("iron", 2)), (0.8, 0.23, (S, 1)), (1.2, 0.2, (S, 1))], sides=8)
    slab(p, (-0.34, 3.72, -1.62), (0.3, 4.05, -1.14), S, 1, chip=0.06)
    slab(p, (-0.3, 3.4, -1.6), (0.34, 3.72, -1.14), S, 0, chip=0.06)
    # the club: shaft, grip, and a putter's head like a hammer's on the plinth
    ringed(p, (0, 1.5, -1.38), (0, 1, 0), [(0.0, 0.11, (S, 2)), (1.7, 0.1, (S, 2)), (1.72, 0.14, ("iron", 1)), (1.84, 0.14, ("iron", 2)), (1.86, 0.12, (S, 2)), (3.0, 0.13, ("iron", 1)), (3.12, 0.2, ("iron", 1)), (3.24, 0.08, ("iron", 1))], sides=7)
    slab(p, (-0.42, 1.2, -1.66), (0.72, 1.62, -1.12), "iron", 2, chip=0.02)
    slab(p, (-0.46, 1.27, -1.7), (-0.3, 1.55, -1.08), "iron", 1, chip=0.02)
    # head: jaw, cheeks, brow, nose, eyes sunk under it
    hz = -0.14
    p.loft([ring(4.95, 0.46, 0.46, hz), ring(5.25, 0.56, 0.56, hz), ring(5.7, 0.58, 0.58, hz), ring(5.95, 0.56, 0.56, hz)], [(S, 1), (S, 1), (S, 1)])
    for sx in (-1, 1):
        slab(p, (min(sx * 0.1, sx * 0.4), 5.62, hz - 0.62), (max(sx * 0.1, sx * 0.4), 5.76, hz - 0.5), "dark", 2, chip=0.0)
        stick(p, (sx * 0.03, 5.8, hz - 0.62), (sx * 0.5, 5.9, hz - 0.5), 0.15, 0.16, S, 0)
        hall.rock(p, (sx * 0.31, 5.47, hz - 0.5), 0.17, 0.13, S, 1)
        ringed(p, (sx * 0.08, 5.36, hz - 0.62), (sx, -0.25, -0.04), [(0.0, 0.12, (S, 0)), (0.3, 0.12, (S, 0)), (0.58, 0.02, (S, 1))], sides=6)     # moustache
    p.loft([[(-0.07, 5.82, hz - 0.56), (0.07, 5.82, hz - 0.56), (0.07, 5.82, hz - 0.68), (-0.07, 5.82, hz - 0.68)], [(-0.15, 5.46, hz - 0.56), (0.15, 5.46, hz - 0.56), (0.13, 5.48, hz - 0.84), (-0.13, 5.48, hz - 0.84)]], [(S, 0)])
    # the beard: a broad fall, then three bound plaits over the belt
    p.loft([ring(5.42, 0.5, 0.3, hz - 0.42), ring(5.1, 0.56, 0.34, hz - 0.5), ring(4.6, 0.52, 0.3, hz - 0.62), ring(4.3, 0.42, 0.22, hz - 0.68)], [(S, 0), (S, 1), (S, 0)])
    for k, x in enumerate((-0.32, 0.0, 0.32)):
        lo = 3.62 if k == 1 else 3.85
        prof = []
        t = 0.0
        L = 4.5 - lo
        for i in range(4):
            prof += [(L * i / 4, 0.12, (S, i % 2)), (L * (i + 0.5) / 4, 0.17, (S, (i + 1) % 2))]
        prof += [(L, 0.09, ("iron", 1)), (L + 0.1, 0.11, ("iron", 1)), (L + 0.24, 0.03, (S, 1))]
        ringed(p, (x, 4.5, hz - 0.82), (x * 0.25, -1.0, -0.06), prof, sides=6)
    # crowned helm: brim, cheek plates, ridge
    p.loft([ring(5.88, 0.68, 0.68, hz), ring(5.92, 0.74, 0.74, hz), ring(6.12, 0.74, 0.74, hz), ring(6.16, 0.66, 0.66, hz), ring(6.5, 0.52, 0.52, hz), ring(6.76, 0.26, 0.26, hz), ring(6.86, 0.05, 0.05, hz)],
           [("iron", 1), ("iron", 2), ("iron", 1), (S, 1), (S, 0), (S, 0)])
    for j in range(7):
        a = math.tau * j / 7 - math.pi / 2
        c, s = math.cos(a), math.sin(a)
        stick(p, (c * 0.72, 6.05, hz + s * 0.72), (c * 0.78, 6.42 if j else 6.6, hz + s * 0.78), 0.2, 0.08, "iron", 1)
    for sx in (-1, 1):
        slab(p, (sx * 0.62 - 0.07, 5.3, hz - 0.34), (sx * 0.62 + 0.07, 5.92, hz + 0.2), "iron", 2, chip=0.03)
    return p.finish()


def stamps():
    """A stamp mill as tall as a house, 6 m wide: five iron-shod stamps in a
    timber frame over a stone mortar, their cam shaft and its great pulley.
    Front to -Z."""
    p = Piece("forge_stamps")
    for x0, x1, y1, t in ((-3.1, 3.1, 0.55, 2), (-2.7, 2.7, 1.0, 1)):
        slab(p, (x0, y1 - 0.56, -1.15 if t == 2 else -0.85), (x1, y1, 1.15 if t == 2 else 0.85), "stone", t, chip=0.02)
    slab(p, (-2.05, 0.98, -0.62), (2.05, 1.55, 0.62), "iron", 3, chip=0.01)
    slab(p, (-2.15, 1.45, -0.7), (2.15, 1.62, 0.7), "iron", 2, chip=0.01)
    for sx in (-1, 1):
        for z in (-0.45, 0.45):
            beam(p, (sx * 2.45, 0.9, z), (sx * 2.4, 6.6, z * 0.8), 0.42, 0.42, "wood_dark", 1, tones=(1, 2), wobble=0.03, rings=2)
            slab(p, (sx * 2.45 - 0.27, 0.95, z - 0.27), (sx * 2.45 + 0.27, 1.25, z + 0.27), "iron", 2)
        beam(p, (sx * 3.0, 0.9, 1.5), (sx * 2.45, 5.0, 0.3), 0.3, 0.3, "wood_dark", 2, wobble=0.03, rings=2)
        for y in (3.1, 5.3):
            slab(p, (sx * 2.42 - 0.25, y, -0.68), (sx * 2.42 + 0.25, y + 0.16, 0.68), "iron", 2)
    for y, z in ((3.3, -0.62), (3.3, 0.62), (5.5, -0.58), (5.5, 0.58)):
        beam(p, (-2.95, y, z), (2.95, y + U(-0.04, 0.04), z), 0.24, 0.42, "wood", 2, tones=(1, 2), wobble=0.03, rings=2)
    beam(p, (-3.1, 6.65, 0), (3.1, 6.7, 0), 1.0, 0.36, "wood_dark", 1, wobble=0.03, rings=2)
    for i, up in enumerate((0.1, 0.75, 1.15, 0.45, 0.0)):
        x = -1.56 + i * 0.78
        y = 1.6 + up
        slab(p, (x - 0.31, y, -0.36), (x + 0.31, y + 0.62, 0.36), "iron", 2, chip=0.015, top=("iron", 1))
        slab(p, (x - 0.25, y + 0.6, -0.27), (x + 0.25, y + 0.78, 0.27), "iron", 1, chip=0.01)
        beam(p, (x, y + 0.7, 0), (x, y + 4.4, 0), 0.27, 0.27, "wood", 1 + i % 2, wobble=0.012, rings=2)
        slab(p, (x - 0.2, y + 2.5, -0.42), (x + 0.2, y + 2.74, 0.17), "iron", 2)     # the tappet the cam lifts
    ringed(p, (-3.3, 3.95, -0.78), (1, 0, 0), [(0.0, 0.1, ("iron", 1)), (0.2, 0.2, ("wood_dark", 2)), (6.2, 0.2, ("wood_dark", 1)), (6.5, 0.1, ("iron", 1))], sides=8)
    for i in range(5):
        x = -1.56 + i * 0.78
        for k in range(3):
            a = math.tau * k / 3 + i * 0.9
            stick(p, (x, 3.95 + math.cos(a) * 0.12, -0.78 + math.sin(a) * 0.12), (x, 3.95 + math.cos(a) * 0.46, -0.78 + math.sin(a) * 0.46), 0.17, 0.15, "iron", 2)
    # the driving wheel on the end of the shaft
    cx = 3.45
    n = 12
    ring = []
    for x, r in ((cx - 0.14, 1.1), (cx - 0.16, 1.34), (cx + 0.16, 1.34), (cx + 0.14, 1.1)):
        ring.append([(x, 3.95 + math.cos(math.tau * j / n) * r, -0.78 + math.sin(math.tau * j / n) * r) for j in range(n)])
    p.loft(ring + [ring[0]], [("wood_dark", 2), ("iron", 2), ("wood_dark", 2), ("wood_dark", 3)], caps=False)
    for k in range(4):
        a = math.pi * k / 4 + 0.2
        c, s = math.cos(a) * 1.15, math.sin(a) * 1.15
        beam(p, (cx, 3.95 - c, -0.78 - s), (cx, 3.95 + c, -0.78 + s), 0.16, 0.16, "wood", 1 + k % 2, wobble=0.01, rings=2)
    return p.finish()


def crane():
    """A slewing crane of heavy timber on its own stone foot, 8 m tall, the
    jib out to -Z with a small crucible on its chain; origin its foot."""
    p = Piece("forge_crane")
    rings = []
    for y, r in ((-3.0, 1.75), (-0.1, 1.55), (0.0, 1.75), (0.5, 1.7), (0.56, 1.5), (1.0, 0.95), (1.1, 0.85)):
        rings.append([(x + U(-0.04, 0.04), h, z + U(-0.04, 0.04)) for x, h, z in octagon(r, y)])
    p.loft(rings, [("stone", 2), ("stone", 1), ("stone", 1), ("stone", 2), ("stone", 2), ("iron", 2)])
    beam(p, (0, 0.8, 0), (0.05, 7.9, 0), 0.62, 0.62, "wood_dark", 1, tones=(1, 2), wobble=0.03, rings=4)
    for y in (1.5, 3.2, 6.6):
        slab(p, (-0.38, y, -0.38), (0.4, y + 0.2, 0.38), "iron", 2)
    for sx in (-1, 1):
        beam(p, (sx * 0.4, 6.9, 1.7), (sx * 0.26, 7.35, -4.9), 0.26, 0.42, "wood", 1 + (sx > 0), tones=(1, 2), wobble=0.03, rings=4)
        beam(p, (sx * 0.38, 3.35, -0.2), (sx * 0.3, 6.95, -3.1), 0.24, 0.32, "wood_dark", 2, wobble=0.03, rings=2)
    for z, y in ((1.5, 6.95), (-1.6, 7.14), (-3.1, 7.24), (-4.8, 7.36)):
        slab(p, (-0.55, y - 0.27, z - 0.12), (0.55, y + 0.27, z + 0.12), "iron", 2)
    # the weight behind, the drum and its crank
    slab(p, (-0.75, 5.75, 1.25), (0.75, 6.75, 2.15), "stone", 2, chip=0.03)
    for sx in (-1, 1):
        stick(p, (sx * 0.5, 5.7, 1.7), (sx * 0.5, 7.05, 1.7), 0.14, 0.95, "iron", 2)
    ringed(p, (-0.8, 2.35, 0.62), (1, 0, 0), [(0.0, 0.42, ("iron", 2)), (0.08, 0.42, ("iron", 1)), (0.1, 0.24, ("iron", 3)), (1.5, 0.24, ("iron", 2)), (1.52, 0.42, ("iron", 1)), (1.6, 0.42, ("iron", 2))], sides=10, wob=0.01)
    stick(p, (0.8, 2.35, 0.62), (1.05, 2.35, 0.62), 0.1, 0.1, "iron", 1)
    stick(p, (1.02, 2.35, 0.62), (1.02, 1.8, 0.95), 0.1, 0.1, "iron", 2)
    for sx in (-1, 1):
        slab(p, (min(sx * 0.3, sx * 0.72), 2.2, 0.2), (max(sx * 0.3, sx * 0.72), 2.5, 0.72), "wood_dark", 2)
    stick(p, (0, 2.6, 0.62), (0, 7.2, 0.5), 0.05, 0.05, "iron", 2)
    # the block at the jib's end, the chain and the pot
    ringed(p, (-0.2, 7.36, -4.45), (1, 0, 0), [(0.0, 0.3, ("iron", 1)), (0.1, 0.22, ("iron", 2)), (0.3, 0.22, ("iron", 2)), (0.4, 0.3, ("iron", 1))], sides=8)
    link_chain(p, (0, 7.15, -4.45), 2.4, 0.36)
    stick(p, (-0.55, 4.72, -4.45), (0.55, 4.72, -4.45), 0.12, 0.14, "iron", 2)
    for sx in (-1, 1):
        stick(p, (sx * 0.52, 4.72, -4.45), (sx * 0.58, 3.9, -4.45), 0.08, 0.06, "iron", 2)
    ringed(p, (0, 3.1, -4.45), (0, 1, 0), [(0.0, 0.28, ("iron", 3)), (0.1, 0.42, ("iron", 2)), (0.5, 0.53, ("iron", 3)), (0.56, 0.59, ("iron", 1)), (0.68, 0.59, ("iron", 2)), (0.72, 0.54, ("iron", 3)),
                                          (1.0, 0.57, ("iron", 1)), (1.0, 0.48, ("dark", 1)), (0.85, 0.0, ("dark", 2))], sides=10)
    return p.finish()


def headframe():
    """The winding tower over an old shaft, 9 m tall: four raking legs, a
    great wheel, a plank hut's roof broken in. Seen from afar."""
    p = Piece("forge_headframe")
    top = 7.4
    for sx in (-1, 1):
        for sz in (-1, 1):
            beam(p, (sx * 1.9, 0, sz * 1.9 + (0.9 if sz > 0 else 0)), (sx * 0.75, top, sz * 0.7), 0.34, 0.34, "wood_dark", 1, tones=(1, 2), wobble=0.04)
        for y, k in ((1.7, 1.63), (4.2, 1.25)):
            beam(p, (sx * k, y, -k), (sx * k, y + U(-0.1, 0.1), k + 0.5), 0.2, 0.26, "wood", 2, wobble=0.03)
        beam(p, (sx * 1.6, 1.8, -1.6), (sx * 1.2, 4.2, 1.45), 0.15, 0.2, "wood", 1, wobble=0.03)
    for sz in (-1, 1):
        for y, k in ((1.7, 1.63), (4.2, 1.25)):
            beam(p, (-k, y, sz * k + (0.45 if sz > 0 else 0)), (k, y + U(-0.1, 0.1), sz * k + (0.45 if sz > 0 else 0)), 0.2, 0.26, "wood", 1, wobble=0.03)
    beam(p, (-1.65, 4.2, -1.26), (1.2, 1.75, -1.62), 0.15, 0.2, "wood", 2, wobble=0.03)
    for sx in (-1, 1):
        beam(p, (sx * 0.72, top, -1.25), (sx * 0.72, top, 1.3), 0.32, 0.36, "wood_dark", 1, wobble=0.02)
        slab(p, (sx * 0.72 - 0.2, top + 0.15, -0.25), (sx * 0.72 + 0.2, top + 0.5, 0.25), "iron", 2)
    n = 14
    cy = top + 0.4
    ring = []
    for x, r in ((-0.12, 1.12), (-0.17, 1.34), (0.0, 1.24), (0.17, 1.34), (0.12, 1.12)):
        ring.append([(x, cy + math.cos(math.tau * j / n) * r, math.sin(math.tau * j / n) * r) for j in range(n)])
    p.loft(ring + [ring[0]], [("iron", 2), ("iron", 3), ("iron", 3), ("iron", 2), ("iron", 3)], caps=False)
    for k in range(3):
        a = math.pi * k / 3 + 0.35
        c, s = math.cos(a) * 1.16, math.sin(a) * 1.16
        stick(p, (0, cy - c, -s), (0, cy + c, s), 0.12, 0.12, "iron", 2)
    ringed(p, (-0.8, cy, 0), (1, 0, 0), [(0.0, 0.1, ("iron", 1)), (1.6, 0.1, ("iron", 2))], sides=6)
    for z in (-1.24, 1.24):
        stick(p, (0, cy, z), (U(-0.05, 0.05), -0.2 if z < 0 else 1.0, z * (1.0 if z < 0 else 2.2)), 0.06, 0.06, "iron", 2)
    # the shaft's collar and a bucket left on it
    for k in range(3):
        slab(p, (-1.3, k * 0.32 - 0.1, -1.95), (1.3, k * 0.32 + 0.22, -1.65), "wood_dark", 1 + k % 2)
        for sx in (-1, 1):
            slab(p, (sx * 1.3 - 0.14, k * 0.32 - 0.1, -1.9), (sx * 1.3 + 0.14, k * 0.32 + 0.2, 0.5), "wood_dark", 1 + (k + 1) % 2)
    ringed(p, (0.3, 1.1, -1.25), (0.1, 1, 0), [(0.0, 0.3, ("iron", 2)), (0.7, 0.42, ("iron", 1)), (0.7, 0.36, ("dark", 1)), (0.5, 0.0, ("dark", 2))], sides=9)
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
    "forge_rubble_a": rubble("a"), "forge_rubble_b": rubble("b"), "forge_rubble_c": rubble("c"),
    "forge_slag": slag, "forge_mask_plate": mask_plate, "forge_cart": cart, "forge_stamps": stamps, "forge_crane": crane, "forge_headframe": headframe,
    "forge_pillar": pillar, "forge_furnace": furnace, "forge_ladle": ladle, "forge_chain": chain, "forge_gear": gear, "forge_statue": statue,
    "forge_great_anvil": great_anvil, "forge_bridge": bridge,
    "forge_basalt_a": lambda: basalt("forge_basalt_a", [(0, 0, 1.9), (1, 0, 1.2), (0, 1, 1.45), (-1, 1, 0.7), (-1, 0, 1.0), (1, -1, 0.5)]),
    "forge_basalt_b": lambda: basalt("forge_basalt_b", [(0, 0, 0.9), (1, 0, 0.55), (0, -1, 0.35), (-1, 1, 1.25)]),
    "forge_basalt_c": lambda: basalt("forge_basalt_c", [(0, 0, 3.4), (1, 0, 2.5), (0, 1, 2.9), (-1, 1, 1.9), (-1, 0, 2.2), (0, -1, 1.4), (1, -1, 1.7), (2, -1, 0.8)]),
}
GREAT = ("forge_stamps", "forge_crane", "forge_headframe", "forge_pillar", "forge_furnace", "forge_ladle", "forge_chain", "forge_gear", "forge_statue", "forge_great_anvil", "forge_bridge", "forge_basalt_c")


if __name__ == "__main__":
    only = [n for a in args if a.startswith("--only=") for n in a.split("=", 1)[1].split(",")]
    sheet = next((a.split("=", 1)[1] for a in args if a.startswith("--sheet=")), "")
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    built = {n: f() for n, f in BUILDERS.items() if not only or n in only}
    if "--no-export" not in args:
        out = os.path.join(palette.ROOT, "assets", "blender")
        for n, obj in built.items():
            palette.export(obj, os.path.join(out, n + ".glb"), rays=32, reach=1.5 if n in GREAT else 0.5, ground=n not in ("forge_ladle", "forge_chain", "forge_bridge", "forge_cam", "forge_bellows_bag", "forge_bellows_board",
                                                                                                          "forge_slag", "forge_mask_plate", "forge_crane"))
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
