"""The floating rocks of Wreck Reef (chapter 2 "The Ascent", the random
half), modelled in Blender (palette low-poly).

  C:\\games\\Blender\\blender.exe -b -P tools/blender/reef_props.py -- [--blend] [--only=name,name]
  (or `python3 tools/blender/reef_props.py -- ...` with the bpy module)

Writes into assets/blender/:
  reef_rock_a / _b / _c   a whole floating rock for the ones that hang all
        round the holes (ReefFar's three variants, 7, 9 and 8 m in radius;
        ReefBuilder.far_rock uses them when they are there and hangs a wreck
        on the third as before). Origin: the middle of its top (y 0); the
        rock hangs down no further than FAR_DEEP x its radius. A mossy top
        with an overhanging lip, flanks in ledges, more than one point.
  reef_crag_a / _b        a knot of jagged rocks to stand on the outer edge
        of a hole's own rock. Origin on the ground (they are sunk a little).
  reef_hang_a / _b        a cluster of hanging points for under the rim of a
        hole's rock. Origin at their top; they hang down 3 to 5 m.
ReefBuilder tints them rock or moss by which way a face looks, as it does
its own faces: model them in "stone" and "moss" only.
"""
import math
import os
import sys

import bpy

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece  # noqa: E402

rng = hall.rng
rng.seed(31)
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

FAR_DEEP = 1.6      # (ReefBuilder.far_depth is 1.5 x the radius, its point 1.12 x that)


def spike(p, base, r, h, lean=(0.0, 0.0), sides=5, tones=(1, 2, 2)):
    """A jagged point from `base` (x, y, z): r across at its foot, h tall
    (negative hangs down), leaning by `lean` (x, z) at its tip."""
    bx, by, bz = base
    turn = rng.uniform(0, math.tau)
    rings = []
    for f, k in ((0.0, 1.0), (0.45, 0.66), (0.82, 0.3), (1.0, 0.04)):
        ring = []
        for j in range(sides):
            a = turn + math.tau * j / sides * (1 if h > 0 else -1)
            rr = r * k * rng.uniform(0.8, 1.2)
            ring.append((bx + lean[0] * f * f + math.cos(a) * rr, by + h * f * rng.uniform(0.94, 1.04), bz + lean[1] * f * f + math.sin(a) * rr))
        rings.append(ring)
    return p.loft(rings, [("stone", t) for t in tones])


def boulder(p, centre, r, tone=1):
    hall.rock(p, centre, r, r * 0.7, "stone", tone)


def island(name, radius, sides, seed, spikes, extras):
    """A floating rock: `spikes` [(x, z, r, length)] hang under it as shares
    of the radius; extras(p) dresses its top."""
    p = Piece(name)
    r_ = __import__("random").Random(seed)
    rim = [radius * r_.uniform(0.82, 1.12) for _ in range(sides)]
    deep = radius * FAR_DEEP * 0.72     # the body; the points hang on below it
    # (share of the rim's radius, share of the depth, tone): a lip that
    # overhangs, cut in under it, then ledge after ledge drawing in.
    steps = [(1.0, 0.0, 1), (1.05, 0.035, 1), (0.84, 0.11, 2), (0.88, 0.34, 2), (0.6, 0.46, 3), (0.5, 0.74, 2), (0.2, 1.0, 3)]
    rings = []
    for k, (rin, d, _) in enumerate(steps):
        ring = []
        for j in range(sides):
            a = math.tau * j / sides
            rr = rim[j] * rin * (1.0 if k < 2 else r_.uniform(0.86, 1.14))
            y = -deep * d * (1.0 if k < 2 else r_.uniform(0.9, 1.1)) - (0.0 if k else r_.uniform(0.0, 0.05) * radius)
            ring.append((math.cos(a) * rr, y, math.sin(a) * rr))
        rings.append(ring)
    p.loft(rings, [("stone", t) for _, _, t in steps[:-1]], caps=False)
    # The top: moss in a low dome, bare rock in a patch or two.
    crown = (radius * 0.08, radius * 0.07, -radius * 0.05)
    for j in range(sides):
        a, b = rings[0][j], rings[0][(j + 1) % sides]
        bare = j % 4 == 1
        p.face([crown, a, b], "stone" if bare else "moss", 1 + j % 2, (0, 1, 0))
    for x, z, r, ln in spikes:
        spike(p, (x * radius, -deep * 0.66, z * radius), r * radius, -ln * radius, (r_.uniform(-0.05, 0.05) * radius, r_.uniform(-0.05, 0.05) * radius),
              sides=4, tones=(2, 3, 3))
    extras(p, radius)
    return p.finish()


def top_a(p, r):
    boulder(p, (r * 0.35, r * 0.05, r * 0.3), r * 0.13)
    boulder(p, (-r * 0.5, 0.0, -r * 0.1), r * 0.09, 2)
    spike(p, (-r * 0.2, 0.0, r * 0.45), r * 0.1, r * 0.42, (r * 0.05, 0.0))


def top_b(p, r):
    # A ridge of standing crags along one side.
    for k, (x, z, s) in enumerate(((0.55, -0.2, 0.5), (0.38, 0.12, 0.36), (0.62, 0.3, 0.26))):
        spike(p, (x * r, 0.0, z * r), r * 0.12, r * s, (r * 0.04 * (k - 1), 0.0))
    boulder(p, (-r * 0.4, 0.0, r * 0.35), r * 0.1)


def top_c(p, r):
    # Kept low: a wreck lies across this one.
    boulder(p, (r * 0.6, 0.0, -r * 0.35), r * 0.09)
    boulder(p, (-r * 0.62, 0.0, r * 0.2), r * 0.07, 2)


def crag(name, spots):
    p = Piece(name)
    for x, z, r, h, lx, lz in spots:
        spike(p, (x, -0.3, z), r, h + 0.3, (lx, lz), sides=5, tones=(1, 2, 1))
    boulder(p, (spots[0][0] + 0.5, 0.05, spots[0][1] - 0.45), 0.32, 2)
    return p.finish()


def hang(name, spots):
    p = Piece(name)
    for x, z, r, ln in spots:
        spike(p, (x, 0.4, z), r, -ln - 0.4, (rng.uniform(-0.25, 0.25), rng.uniform(-0.25, 0.25)), sides=5, tones=(2, 3, 3))
    return p.finish()


BUILDERS = {
    "reef_rock_a": lambda: island("reef_rock_a", 7.0, 8, 5, [(0.0, 0.05, 0.3, 0.42), (0.3, -0.2, 0.16, 0.2)], top_a),
    "reef_rock_b": lambda: island("reef_rock_b", 9.0, 9, 8, [(-0.1, 0.0, 0.26, 0.4), (0.28, 0.22, 0.18, 0.27), (-0.3, -0.24, 0.13, 0.16)], top_b),
    "reef_rock_c": lambda: island("reef_rock_c", 8.0, 8, 12, [(0.08, -0.05, 0.32, 0.44), (-0.3, 0.2, 0.15, 0.22)], top_c),
    "reef_crag_a": lambda: crag("reef_crag_a", [(0.0, 0.0, 0.55, 2.4, 0.25, 0.1), (0.7, 0.35, 0.4, 1.5, 0.3, 0.2), (-0.55, 0.45, 0.34, 1.1, -0.2, 0.15)]),
    "reef_crag_b": lambda: crag("reef_crag_b", [(0.0, 0.0, 0.48, 1.7, -0.3, 0.0), (0.6, -0.3, 0.42, 2.9, 0.15, -0.25), (-0.2, 0.7, 0.3, 0.9, 0.0, 0.2),
                                                (1.1, 0.3, 0.26, 0.8, 0.2, 0.1)]),
    "reef_hang_a": lambda: hang("reef_hang_a", [(0.0, 0.0, 0.8, 4.6), (1.0, 0.4, 0.5, 2.6), (-0.8, 0.5, 0.42, 2.0)]),
    "reef_hang_b": lambda: hang("reef_hang_b", [(0.0, 0.0, 0.65, 3.2), (-0.9, -0.3, 0.55, 4.0), (0.7, -0.6, 0.36, 1.8), (0.4, 0.8, 0.3, 1.5)]),
}


if __name__ == "__main__":
    only = []
    for a in args:
        if a.startswith("--only="):
            only = a.split("=", 1)[1].split(",")
    names = [n for n in BUILDERS if not only or n in only]
    for o in list(bpy.data.objects):
        if o.name in names:
            bpy.data.objects.remove(o)
    built = {n: BUILDERS[n]() for n in names}
    if bpy.app.background or "--export" in args:
        out = os.path.join(palette.ROOT, "assets", "blender")
        for n, obj in built.items():
            palette.export(obj, os.path.join(out, n + ".glb"), rays=32, reach=1.2, ground=n.startswith("reef_crag"))
    if "--blend" in args:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.path.dirname(__file__), "reef_props.blend"))
