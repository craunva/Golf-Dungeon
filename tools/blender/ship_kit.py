"""The tile kit in ship's timber (chapter 2's fleet), modelled in Blender:
the same pieces as tools/blender/tile_kit.py's stonework, which TileKit lays
in their place for a theme whose `kit` is "ship_" (HoleTheme). A piece that
has no ship version stays the stone kit's.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/ship_kit.py -- [--only=name,name]

Writes into assets/blender/ (Godot coordinates, metres):
  ship_rail_a .. _d   a run of rail 0.65 m long (x), 0.2 thick (z), from 5 cm
        under the felt to about 0.15: two strakes, one on the other. Every
        piece ends in the same section, so a run reads as one long timber;
        _b is worn, _c has an iron strap, _d a rope lashing.
  ship_short_a / _b   the same for 0.25 m: curves and short rails.
  ship_post_a / _b    the bollard where rails meet, the rail's own width: an iron
        band, a turn of rope.
  ship_base_a .. _c   planking 0.65 long, 0.3 high (y 0 to 0.3) for the side
        of a raised floor, its back at z = 0, its face 2 cm out (+z).
  ship_block / _light   a baulk of timber, 0.4 x 0.12 x 0.3, strapped.
  ship_pillar         a mast's foot, radius 1, 1 high, wound with rope.
Looks only: the collision is the plain box or drum, so every face a ball can
touch lies on it.

Rules (Casey): wood, iron and rope tones, a little uneven, no bright paint.
"""
import math
import os
import sys

import bpy  # noqa: F401

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece  # noqa: E402

rng = hall.rng
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

T = 0.1
ROPE = "sack"


def rail_section(lift=0.0, wear=0.0, out=0.0):
    """The rail's section, 14 points (z, y), from the +z foot over the top to
    the other foot. Upright on z = +-T up to 0.118."""
    half = [(T, -0.05), (T, 0.055), (T - 0.006, 0.060), (T - 0.006, 0.066), (T, 0.071), (T - wear * 0.4, 0.118 - wear), (T - 0.018 - wear, 0.146 + lift - wear)]
    half = [(z + out, y + (out if y > 0.14 else 0.0)) for z, y in half]
    return half + [(-z, y) for z, y in reversed(half)]


def rail_bands(low, high):
    side = [("wood", low), ("wood_dark", 3), ("wood_dark", 3), ("wood_dark", 3), ("wood", high), ("wood", max(0, high - 1))]
    return side + [("wood", high)] + side[::-1]


def skin(p, stations, bands):
    """stations [(x, section)]: the timber's faces between them; bands(i)."""
    mid = 0.05
    for i in range(len(stations) - 1):
        x0, a = stations[i]
        x1, b = stations[i + 1]
        bs = bands(i)
        for k in range(len(a) - 1):
            m = ((a[k][0] + a[k + 1][0]) / 2, (a[k][1] + a[k + 1][1]) / 2)
            tw = (0, 1.0 if k == 6 else (0.4 if m[1] > 0.12 else 0.0), 0 if k == 6 else m[0])
            p.face([(x0, a[k][1], a[k][0]), (x1, b[k][1], b[k][0]), (x1, b[k + 1][1], b[k + 1][0]), (x0, a[k + 1][1], a[k + 1][0])], bs[k][0], bs[k][1], tw)


def girdle(p, x, w, out, key, tone, knots=0):
    """A strap or lashing round the rail at x."""
    ring = [(T + out, -0.02), (T + out, 0.12), (T - 0.014 + out * 0.6, 0.147 + out)]
    ring += [(-z, y) for z, y in reversed(ring)]
    n = max(1, knots)
    for j in range(n):
        xa, xb = x - w / 2 + w * j / n, x - w / 2 + w * (j + 1) / n
        g = 0.004 if n > 1 else 0.0
        for k in range(len(ring) - 1):
            a, b = ring[k], ring[k + 1]
            m = ((a[0] + b[0]) / 2, 1.0 if k == 2 else 0.0)
            p.face([(xa + g, a[1], a[0]), (xb - g, a[1], a[0]), (xb - g, b[1], b[0]), (xa + g, b[1], b[0])], key, tone if j % 2 == 0 else min(3, tone + 1),
                   (0, m[1], 0 if k == 2 else m[0]))
        if n == 1:      # the strap's edges
            for xx, sx in ((xa, -1), (xb, 1)):
                for k in range(len(ring) - 1):
                    a, b = ring[k], ring[k + 1]
                    s = 1.0 - out / T
                    p.face([(xx, a[1], a[0]), (xx, b[1], b[0]), (xx, b[1] * (s if k == 2 else 1), b[0] * s), (xx, a[1] * (s if k == 2 else 1), a[0] * s)], key, 3, (sx, 0, 0))


def nail(p, x, y, sz):
    r = 0.006
    z = sz * (T + 0.0015)
    p.face([(x - r, y, z), (x, y + r, z), (x + r, y, z), (x, y - r, z)], "iron", 2, (0, 0, sz))


def rail(name, long, kind, low, high):
    p = Piece(name)
    h = long / 2
    end = rail_section()
    if kind == "plain":
        st = [(-h, end), (h, end)]
        skin(p, st, lambda i: rail_bands(low, high))
    elif kind == "worn":        # a joint in the upper strake, its top chafed
        st = [(-h, end), (-0.17, rail_section(-0.002, 0.004)), (0.06, rail_section(-0.004, 0.010)), (0.075, rail_section(0.001, 0.0)), (h, end)]
        skin(p, st, lambda i: rail_bands(low, high if i < 2 else min(3, high + 1)) if i != 2 else [("wood_dark", 3)] * 13)
    else:
        st = [(-h, end), (0.02, rail_section(0.003, 0.003)), (h, end)]
        skin(p, st, lambda i: rail_bands(low if i == 0 else low, high))
        if kind == "strap":
            girdle(p, 0.09, 0.045, 0.004, "iron", 1)
        elif kind == "rope":
            girdle(p, -0.06, 0.085, 0.006, ROPE, 1, knots=3)
    if long > 0.5:
        for sz in (1, -1):
            for x in (-h + 0.035, h - 0.035):
                nail(p, x, 0.025, sz)
    return p.finish()


def square(s, y, c):
    return [(s - c, y, s), (s, y, s - c), (s, y, -s + c), (s - c, y, -s), (-s + c, y, -s), (-s, y, -s + c), (-s, y, s - c), (-s + c, y, s)]


def post(name, rope):
    p = Piece(name)
    s, c = 0.1012, 0.005   # (a wider chamfer shows the rail inside)
    rings = [square(s, -0.05, c), square(s, 0.11, c)]
    mats = [("wood_dark", 1)]
    if rope:
        for k in range(3):
            y = 0.112 + k * 0.020
            rings += [square(s + 0.002, y, c), square(s + 0.002, y + 0.017, c)]
            mats += [(ROPE, 3), (ROPE, 1 + k % 2)]
        rings += [square(s, 0.174, c)]
        mats += [("dark", 1)]
    else:
        rings += [square(s + 0.002, 0.115, c), square(s + 0.002, 0.15, c), square(s, 0.153, c)]
        mats += [("iron", 1), ("iron", 1), ("iron", 2)]
    rings += [square(s, 0.186, c), square(s * 0.86, 0.206, c * 0.8)]
    mats += [("wood_dark", 1), ("wood", 1)]
    p.loft(rings, mats, caps=False)
    # The sawn end: rings of growth, a check across it.
    top = rings[-1]
    p.face(top, "wood", 0, (0, 1, 0))
    p.face([(x * 0.62, 0.2066, z * 0.62) for x, _, z in top], "wood", 1, (0, 1, 0))
    p.face([(x * 0.28, 0.2072, z * 0.28) for x, _, z in top], "wood", 0, (0, 1, 0))
    p.face([(0.0, 0.2078, 0.004), (0.075, 0.2078, 0.03), (0.0, 0.2078, -0.006)], "wood_dark", 2, (0, 1, 0))
    return p.finish()


def base(name, tones, nails):
    """Two strakes of planking to a course, lapped like a hull's."""
    p = Piece(name)
    h = 0.325
    for j, tone in enumerate(tones):
        y0, y1 = 0.15 * j, 0.15 * (j + 1)
        lo, hi = 0.026, 0.014      # each strake's foot stands out over the one below
        p.face([(-h, y0 + 0.004, lo), (h, y0 + 0.004, lo), (h, y1, hi), (-h, y1, hi)], "wood", tone, (0, 0, 1))
        p.face([(-h, y0 + 0.004, lo), (h, y0 + 0.004, lo), (h, y0, 0.0), (-h, y0, 0.0)], "dark", 1, (0, -1, 0.2))
        for x in nails:
            z = lo - (lo - hi) * 0.3 + 0.0015
            p.face([(x - 0.007, y0 + 0.045, z), (x, y0 + 0.052, z), (x + 0.007, y0 + 0.045, z), (x, y0 + 0.038, z)], "iron", 2, (0, 0, 1))
    p.face([(-h, 0.3, 0.014), (h, 0.3, 0.014), (h, 0.3, 0.0), (-h, 0.3, 0.0)], "wood", 1, (0, 1, 0))
    return p.finish()


def block(name, tone):
    p = Piece(name)

    def ring(x, k=1.0):
        a = [(0.15, -0.02), (0.15, 0.1), (0.134, 0.12), (0.006, 0.12), (0.0, 0.112), (-0.006, 0.12), (-0.134, 0.12), (-0.15, 0.1), (-0.15, -0.02)]
        return [(x, y if y < 0.05 else y - (1 - k) * 0.12, z * k) for z, y in a]
    xs = [(-0.2, 0.93), (-0.186, 1.0), (0.186, 1.0), (0.2, 0.93)]
    rs = [ring(x, k) for x, k in xs]
    key = "wood"
    for i in range(3):
        for k in range(8):
            t = tone if k < 4 else min(3, tone + 1)
            if k in (3, 4):
                mat = ("wood_dark", 3)
            elif i != 1:
                mat = (key, max(0, tone - 1))
            else:
                mat = (key, t if k in (0, 7) else max(0, t - 1))
            tw = [(0, 0, 1), (0, 1, 1), (0, 1, 0), (0, 1, -0.4), (0, 1, 0.4), (0, 1, 0), (0, 1, -1), (0, 0, -1)][k]
            p.face([rs[i][k], rs[i + 1][k], rs[i + 1][k + 1], rs[i][k + 1]], mat[0], mat[1], tw)
    for r, sx in ((rs[0], -1), (rs[-1], 1)):    # sawn ends
        p.face([r[0], r[1], r[2], r[3], r[4], (r[4][0], -0.02, 0.0)], key, max(0, tone - 1), (sx, 0, 0))
        p.face([r[4], r[5], r[6], r[7], r[8], (r[4][0], -0.02, 0.0)], key, tone, (sx, 0, 0))
    # Straps near the ends.
    for x in (-0.13, 0.13):
        e = 0.0025
        w = 0.016
        a = [(0.15 + e, -0.02), (0.15 + e, 0.101), (0.135, 0.12 + e), (-0.135, 0.12 + e), (-0.15 - e, 0.101), (-0.15 - e, -0.02)]
        for k in range(5):
            tw = [(0, 0, 1), (0, 1, 1), (0, 1, 0), (0, 1, -1), (0, 0, -1)][k]
            p.face([(x - w, a[k][1], a[k][0]), (x + w, a[k][1], a[k][0]), (x + w, a[k + 1][1], a[k + 1][0]), (x - w, a[k + 1][1], a[k + 1][0])], "iron", 1, tw)
    return p.finish()


def pillar():
    p = Piece("ship_pillar")
    n = 12
    jit = [rng.uniform(0.985, 1.015) for _ in range(n)]
    prof = [(-0.05, 1.0, "wood", 2), (0.30, 1.0, ROPE, 3)]
    for k in range(4):
        y = 0.31 + k * 0.07
        prof += [(y, 1.05, ROPE, 1 + k % 2), (y + 0.055, 1.05, ROPE, 3)]
    prof += [(0.60, 1.0, "wood", 1), (0.80, 1.0, "iron", 2), (0.805, 1.03, "iron", 1), (0.90, 1.03, "iron", 0), (0.905, 0.99, "wood", 1), (0.96, 0.97, "wood", 0), (1.0, 0.84, "wood", 0)]
    rings = [[(math.cos(math.tau * i / n) * r * jit[i], y, math.sin(math.tau * i / n) * r * jit[i]) for i in range(n)] for y, r, _, _ in prof]
    p.loft(rings, [(k, t) for _, _, k, t in prof[:-1]], caps=False)
    p.face(rings[-1], "wood", 0, (0, 1, 0))
    p.face([(x * 0.6, 1.004, z * 0.6) for x, _, z in rings[-1]], "wood", 1, (0, 1, 0))
    return p.finish()


MAKE = {
    "ship_rail_a": lambda: rail("ship_rail_a", 0.65, "plain", 2, 1),
    "ship_rail_b": lambda: rail("ship_rail_b", 0.65, "worn", 2, 1),
    "ship_rail_c": lambda: rail("ship_rail_c", 0.65, "strap", 2, 1),
    "ship_rail_d": lambda: rail("ship_rail_d", 0.65, "rope", 2, 1),
    "ship_short_a": lambda: rail("ship_short_a", 0.25, "plain", 2, 1),
    "ship_short_b": lambda: rail("ship_short_b", 0.25, "plain", 1, 1),
    "ship_post_a": lambda: post("ship_post_a", False),
    "ship_post_b": lambda: post("ship_post_b", True),
    "ship_base_a": lambda: base("ship_base_a", (2, 1), (-0.28, 0.28)),
    "ship_base_b": lambda: base("ship_base_b", (1, 2), ()),
    "ship_base_c": lambda: base("ship_base_c", (2, 2), (0.0,)),
    "ship_block": lambda: block("ship_block", 2),
    "ship_block_light": lambda: block("ship_block_light", 1),
    "ship_pillar": pillar,
}


def main():
    only = next((a.split("=")[1].split(",") for a in args if a.startswith("--only=")), list(MAKE))
    for name, make in MAKE.items():
        rng.seed(name)
        if name not in only:
            continue
        obj = make()
        if "--noexport" not in args:
            unit = 5.0 if name == "ship_pillar" else 1.0
            palette.export(obj, os.path.join(palette.ROOT, "assets", "blender", name + ".glb"),
                           ground=not name.startswith("ship_base"), strength=0.5, reach=0.3 * unit)


main()
