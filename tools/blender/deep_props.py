"""Props for the bonus chapter "The Drowned Hall" (Aegir's sea floor), in the
palette low-poly style, for scripts/scenery/course.gd's seabed course.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/deep_props.py -- [--only=name,name]

Writes into assets/blender/ (Godot coordinates, front -Z, origin on the
ground at the middle of the piece):
  deep_kettle   Aegir's brewing kettle: an iron cauldron 8 m across and
        4.6 m high on three clawed feet, gold rim and belly bands, a carved
        rune band, chain handles, the brew (amber) inside the rim.
  deep_anchor   a ship's anchor fallen on its side, half sunk: shank, stock,
        two flukes and the ring. About 4 m long.
  deep_ribs     a whale's ribcage: six pairs of curved bone ribs arching over
        a 4 m wide lane, the spine along the top. 11 m long, 4.5 m high.
  deep_figurehead  a drowned longship's dragon prow, broken off, standing
        up out of the sand: neck, head, jaw and a curled crest. 3.4 m high.

Rules: subtle sea tones (iron, stone, bone, wood); gold only on Aegir's own
things, no glow (the gold is his light, not a casino). Nothing is a plain box.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece, beam, log, lathe, rock  # noqa: E402

rng = hall.rng
rng.seed(71)
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def ring_pts(c, r, y, n, rot=0.0, wob=0.0):
    return [(c[0] + math.cos(rot + math.tau * j / n) * r * (1 + rng.uniform(-wob, wob)), y,
             c[2] + math.sin(rot + math.tau * j / n) * r * (1 + rng.uniform(-wob, wob))) for j in range(n)]


def tube(p, pts, r, key, tone, sides=6):
    """A round bar through Godot points (bones, chains, the anchor's shank)."""
    rings = []
    for i, q in enumerate(pts):
        q = Vector(q)
        a = Vector(pts[max(i - 1, 0)])
        b = Vector(pts[min(i + 1, len(pts) - 1)])
        d = (b - a).normalized()
        side, up = hall.frame_of(d)
        rr = r[i] if isinstance(r, (list, tuple)) else r
        rings.append([tuple(q + (side * math.cos(math.tau * j / sides) + up * math.sin(math.tau * j / sides)) * rr)
                      for j in range(sides)])
    return p.loft(rings, [(key, tone)] * (len(rings) - 1))


# ------------------------------------------------------------ Aegir's kettle

def deep_kettle():
    p = Piece("deep_kettle")
    n = 20
    R = 4.0
    # Body: a squat belly from the narrow foot ring up to the lipped rim.
    prof = [(0.7, 2.4), (1.2, 3.3), (1.9, 3.85), (2.6, 4.0), (3.3, 3.9), (3.9, 3.6), (4.25, 3.55), (4.4, 3.75), (4.6, 3.8)]
    rings = [ring_pts((0, 0, 0), r, y, n, wob=0.012) for y, r in prof]
    mats = [("iron", 2), ("iron", 1), ("gold", 2), ("iron", 1), ("iron", 1), ("rune", 1), ("iron", 1), ("gold", 1)]
    p.loft(rings, mats, caps=False)
    # Inner wall down to the brew, and the brew itself (amber, a little low).
    inner = [ring_pts((0, 0, 0), 3.55, 4.55, n), ring_pts((0, 0, 0), 3.45, 4.0, n)]
    p.loft(inner, [("iron", 3)], caps=False)
    p.face(ring_pts((0, 0, 0), 3.45, 4.0, n), "clay", 0, (0, 1, 0))
    # Rim top (between the outer lip and the inner wall).
    outer = ring_pts((0, 0, 0), 3.8, 4.6, n)
    inn = ring_pts((0, 0, 0), 3.55, 4.6, n)
    for j in range(n):
        k = (j + 1) % n
        p.face([outer[j], outer[k], inn[k], inn[j]], "gold", 1, (0, 1, 0))
    # Bottom under the foot.
    p.face(ring_pts((0, 0, 0), 2.4, 0.7, n), "iron", 3, (0, -1, 0))
    # Three clawed feet.
    for k in range(3):
        a = math.tau * k / 3 + 0.3
        c = Vector((math.cos(a), 0, math.sin(a)))
        top = c * 2.7 + Vector((0, 1.3, 0))
        knee = c * 3.1 + Vector((0, 0.5, 0))
        foot = c * 3.4 + Vector((0, 0.08, 0))
        tube(p, [tuple(top), tuple(knee), tuple(foot)], [0.42, 0.34, 0.3], "iron", 2, sides=7)
        for t in (-0.5, 0.0, 0.5):
            side = Vector((-c.z, 0, c.x))
            toe = foot + c * 0.55 + side * t * 0.7
            tube(p, [tuple(foot), tuple(toe + Vector((0, 0.05, 0))), tuple(toe + c * 0.15 + Vector((0, -0.05, 0)))],
                 [0.14, 0.1, 0.03], "iron", 1, sides=5)
    # Chain handles on two sides: lugs and a loop of links.
    for s in (-1, 1):
        lug = Vector((s * 3.95, 3.9, 0))
        rock(p, tuple(lug), 0.35, 0.3, "gold", 1)
        pts = []
        for i in range(9):
            t = i / 8.0
            ang = math.pi * t
            pts.append((s * (4.05 + math.sin(ang) * 0.9), 3.9 - math.sin(ang) * 1.4, -1.2 + 2.4 * t))
        tube(p, pts, 0.09, "iron", 0, sides=5)
    # Bubbles on the brew (small domes, the ale foam).
    for i in range(7):
        a = rng.uniform(0, math.tau)
        d = rng.uniform(0.4, 2.8)
        rock(p, (math.cos(a) * d, 4.02, math.sin(a) * d), rng.uniform(0.18, 0.4), 0.12, "wax", 0)
    return p.finish()


# ------------------------------------------------------------ anchor

def deep_anchor():
    p = Piece("deep_anchor")
    # Lying on its side along x, sunk 0.25 m.
    y = 0.15
    tube(p, [(-1.9, y, 0), (0.0, y + 0.05, 0), (1.6, y, 0)], [0.17, 0.16, 0.15], "iron", 1, sides=7)
    # The crown and two curved arms ending in flukes.
    for s in (-1, 1):
        pts = []
        for i in range(6):
            a = math.pi * 0.5 * i / 5
            pts.append((1.6 - math.sin(a) * 0.2 + (1 - math.cos(a)) * -0.9, y + 0.02 * i, s * math.sin(a) * 1.25))
        tube(p, pts, [0.15, 0.15, 0.14, 0.13, 0.12, 0.11], "iron", 1, sides=6)
        tip = Vector(pts[-1])
        back = Vector(pts[-2])
        d = (tip - back).normalized()
        side = Vector((0, 1, 0)).cross(d).normalized()
        a, b, c = tip + d * 0.5, tip + side * 0.32 - d * 0.1, tip - side * 0.32 - d * 0.1
        p.loft([[tuple(a), tuple(b), tuple(c)], [tuple(a + Vector((0, 0.1, 0))), tuple(b + Vector((0, 0.1, 0))),
                tuple(c + Vector((0, 0.1, 0)))]], [("iron", 2)])
    # The stock across the top, wooden and half rotten.
    beam(p, (-1.55, 0.18, -1.3), (-1.55, 0.3, 1.3), 0.22, 0.2, "wood_dark", 2, rings=3)
    # The ring.
    pts = [(-2.05 - math.cos(math.tau * i / 10) * 0.32, 0.12 + abs(math.sin(math.tau * i / 10)) * 0.05,
            math.sin(math.tau * i / 10) * 0.32) for i in range(11)]
    tube(p, pts, 0.06, "iron", 0, sides=5)
    # Sand drifted against it.
    for x in (-0.8, 0.6, 1.4):
        rock(p, (x, -0.05, 0.25 * rng.choice((-1, 1))), 0.45, 0.16, "sack", 1)
    return p.finish()


# ------------------------------------------------------------ whale ribs

def deep_ribs():
    p = Piece("deep_ribs")
    L = 11.0
    spine = []
    for i in range(12):
        z = -L / 2 + L * i / 11
        spine.append((0.0, 4.2 + math.sin(math.pi * i / 11) * 0.4, z))
    tube(p, spine, [0.14 + 0.18 * math.sin(math.pi * i / 11) for i in range(12)], "bone", 1, sides=6)
    for k in range(6):
        z = -L / 2 + 1.2 + k * (L - 2.4) / 5
        top = 4.2 + math.sin(math.pi * (z + L / 2) / L) * 0.4
        span = 2.3 + math.sin(math.pi * (k + 0.5) / 6) * 0.6
        for s in (-1, 1):
            pts = []
            for i in range(8):
                t = i / 7.0
                a = math.pi * 0.5 * t
                pts.append((s * math.sin(a) * span, top - (1 - math.cos(a)) * top * 1.02 + rng.uniform(-0.04, 0.04),
                            z + t * 0.6))
            tube(p, pts, [0.16 - 0.08 * i / 7 for i in range(8)], "bone", rng.choice((0, 1)), sides=5)
            rock(p, (pts[-1][0], 0.0, pts[-1][2]), 0.3, 0.12, "sack", 1)
    # The skull end, a long low wedge half buried.
    rock(p, (0.0, 0.5, -L / 2 - 1.2), 1.4, 0.9, "bone", 1, squash=0.8)
    return p.finish()


# ------------------------------------------------------------ figurehead

def deep_figurehead():
    p = Piece("deep_figurehead")
    # The neck: a curved timber up out of the sand, leaning forward (-z).
    pts = []
    for i in range(8):
        t = i / 7.0
        pts.append((0.0, t * 3.0, -math.sin(t * math.pi * 0.6) * 1.0))
    tube(p, pts, [0.42, 0.4, 0.37, 0.34, 0.31, 0.3, 0.3, 0.29], "wood_dark", 1, sides=7)
    head = Vector(pts[-1])
    # Head and snout, a long box loft forward.
    sn = [(0.36, 0.0), (0.3, 0.5), (0.22, 0.95)]
    rings = []
    for w, f in sn:
        c = head + Vector((0, 0.1 - f * 0.12, -f))
        rings.append([tuple(c + Vector((x, y, 0))) for x, y in ((-w, -w * 0.6), (w, -w * 0.6), (w * 0.8, w * 0.7), (-w * 0.8, w * 0.7))])
    p.loft(rings, [("wood", 1), ("wood", 2)])
    # The jaw below, open.
    jaw = [[tuple(head + Vector((x, -0.38, -0.1 - f))) for x in (-0.22, 0.22, 0.18, -0.18)] for f in (0.0, 0.7)]
    for r in jaw:
        r[2] = (r[2][0], r[2][1] + 0.12, r[2][2])
        r[3] = (r[3][0], r[3][1] + 0.12, r[3][2])
    p.loft(jaw, [("wood_dark", 2)])
    # Eyes (carved dark) and a curled crest down the back of the neck.
    for s in (-1, 1):
        rock(p, tuple(head + Vector((s * 0.3, 0.25, -0.35))), 0.09, 0.08, "dark", 1)
    crest = []
    for i in range(9):
        a = math.pi * 1.4 * i / 8
        crest.append(tuple(head + Vector((0, 0.35 + math.sin(a) * 0.45, 0.25 + (1 - math.cos(a)) * 0.35))))
    tube(p, crest, [0.12 - 0.01 * i for i in range(9)], "wood", 0, sides=5)
    # Old paint bands and the broken end in the sand.
    for y in (0.9, 1.3):
        lathe(p, (0, y, -math.sin(y / 3.0 * math.pi * 0.6) * 1.0), [(0.0, 0.43, False), (0.12, 0.43, False)], sides=7, key="paint_red", tone=2)
    for i in range(4):
        rock(p, (rng.uniform(-0.6, 0.6), -0.05, rng.uniform(-0.4, 0.6)), rng.uniform(0.3, 0.5), 0.15, "sack", 1)
    return p.finish()


BUILDERS = {
    "deep_kettle": deep_kettle,
    "deep_anchor": deep_anchor,
    "deep_ribs": deep_ribs,
    "deep_figurehead": deep_figurehead,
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
            palette.export(obj, os.path.join(out, n + ".glb"), rays=32, reach=0.6)
