"""What a golfer hides behind in a boss fight (Casey, 2026-12-26: the stones
should be as big as the shelter they cast). TileKit.cover lays them, turned
across the attack, exactly as wide as the safe strip.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/boss_cover.py -- [--only=name,name] [--noexport]

Writes into assets/blender/ (Godot coordinates):
  cover_slab_a / _b      a broad standing stone, 1 wide (x), 1 high, 1 deep:
        TileKit.cover stretches it. Its foot, under FOOT metres, is a round of
        radius FOOT_R that it fits to the stone's collision, so a ball meets
        the stone where it sees it; above a ball's height the stone swells out.
  cover_boulder_a / _b   the same for a low, wide boulder.
  cover_anvil            a broad anvil with a horn (+x), 1 m wide, real size, its
        foot at y = 0: it stands on a block that is the collision box.
"""
import math
import os
import sys

import bmesh
import bpy

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece  # noqa: E402

rng = hall.rng
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
sys.argv = ["blender"]   # forge_props reads them too

FOOT = 0.07      # m; keep in step with TileKit.COVER_FOOT
FOOT_R = 0.36    # and TileKit.COVER_FOOT_R


def fit_width(p):
    """Above the foot the piece spans exactly x -0.5 .. 0.5."""
    vs = [v for v in p.bm.verts if v.co.z > FOOT + 0.01]
    lo, hi = min(v.co.x for v in vs), max(v.co.x for v in vs)
    for v in vs:
        v.co.x = (v.co.x - lo) / (hi - lo) - 0.5
    # The top's fan is its own faces: weld it on, then every face looks out.
    bmesh.ops.remove_doubles(p.bm, verts=p.bm.verts[:], dist=1e-5)
    bmesh.ops.recalc_face_normals(p.bm, faces=p.bm.faces[:])


def stone(name, plan, levels, moss, tilt):
    """plan: the outline seen from above, (x, z) round the stone. levels: (y,
    width, depth, shift x, tone) of each course going up; `tilt` slopes the
    courses, the top most, so it ends in a high shoulder and a low one."""
    p = Piece(name)
    n = len(plan)
    rings, mats = [], []
    for y in (-0.03, FOOT):
        ring = []
        for x, z in plan:
            r = math.hypot(x, z)
            ring.append((x / r * FOOT_R, y, z / r * FOOT_R))
        rings.append(ring)
        mats.append(("stone", 3))
    for y, w, d, dx, tone in levels:
        rings.append([(x * w * rng.uniform(0.93, 1.05) + dx, y + tilt * x * y * y + rng.uniform(-0.03, 0.03) * y, z * d * rng.uniform(0.9, 1.06))
                      for x, z in plan])
        mats.append(("stone", tone))
    faces = p.loft(rings, mats, caps=False)
    for f in faces[n:]:
        if rng.random() < 0.2:
            f.material_index = p.mi("stone", rng.choice([1, 2, 3]))
    for k in moss:
        faces[k].material_index = p.mi("moss", rng.choice([2, 3]))
    top = rings[-1]
    mid = (sum(q[0] for q in top) / n + 0.04, sum(q[1] for q in top) / n + 0.015, sum(q[2] for q in top) / n)
    for i in range(n):
        p.face([top[i], top[(i + 1) % n], mid], "stone", rng.choice([0, 1, 1]), (0, 1, 0))
    fit_width(p)
    return p.finish()


SLAB_A = [(0.5, 0.2), (0.38, 0.46), (-0.08, 0.5), (-0.42, 0.42), (-0.5, 0.05), (-0.4, -0.38), (0.12, -0.48), (0.46, -0.32)]
SLAB_B = [(0.5, 0.08), (0.42, 0.4), (0.02, 0.44), (-0.36, 0.5), (-0.5, 0.22), (-0.46, -0.34), (-0.1, -0.5), (0.4, -0.42)]
LUMP_A = [(0.5, 0.12), (0.34, 0.42), (-0.05, 0.5), (-0.4, 0.34), (-0.5, -0.06), (-0.28, -0.4), (0.1, -0.5), (0.42, -0.26)]
LUMP_B = [(0.5, -0.05), (0.44, 0.3), (0.12, 0.5), (-0.3, 0.42), (-0.5, 0.1), (-0.42, -0.3), (-0.02, -0.46), (0.32, -0.4)]


def anvil():
    import forge_props as fp
    fp.rng.seed(77)
    p = Piece("cover_anvil")
    fp.slab(p, (-0.41, 0.0, -0.18), (0.41, 0.1, 0.18), "iron", 2)
    fp.slab(p, (-0.31, 0.08, -0.14), (0.31, 0.2, 0.14), "iron", 3)
    fp.slab(p, (-0.27, 0.18, -0.11), (0.27, 0.34, 0.11), "iron", 3)
    fp.slab(p, (-0.38, 0.32, -0.13), (0.3, 0.42, 0.13), "iron", 2)
    fp.slab(p, (-0.5, 0.4, -0.155), (0.24, 0.6, 0.155), "iron", 2, top=("iron", 0))
    fp.ringed(p, (0.22, 0.49, 0), (1, 0.1, 0), [(0.0, 0.125, ("iron", 1)), (0.12, 0.115, ("iron", 1)), (0.22, 0.085, ("iron", 0)), (0.28, 0.045, ("iron", 0))], sides=8)
    lo, hi = min(v.co.x for v in p.bm.verts), max(v.co.x for v in p.bm.verts)
    for v in p.bm.verts:
        v.co.x = (v.co.x - lo) / (hi - lo) - 0.5
    return p.finish()


MAKE = {
    "cover_slab_a": lambda: stone("cover_slab_a", SLAB_A, [(0.15, 1.0, 0.98, 0.0, 3), (0.5, 0.97, 0.92, 0.01, 2), (0.8, 0.94, 0.78, 0.02, 1), (0.93, 0.78, 0.55, 0.04, 1)], [17, 18, 26], 0.22),
    "cover_slab_b": lambda: stone("cover_slab_b", SLAB_B, [(0.15, 0.98, 1.0, 0.0, 3), (0.42, 1.0, 0.95, 0.0, 2), (0.84, 0.92, 0.7, -0.02, 2), (0.94, 0.72, 0.5, -0.05, 0)], [21, 13], -0.26),
    "cover_boulder_a": lambda: stone("cover_boulder_a", LUMP_A, [(0.18, 0.98, 0.98, 0.0, 3), (0.48, 1.0, 0.96, 0.0, 2), (0.78, 0.8, 0.74, 0.05, 1), (0.92, 0.46, 0.42, 0.1, 0)], [27, 28], 0.28),
    "cover_boulder_b": lambda: stone("cover_boulder_b", LUMP_B, [(0.18, 1.0, 0.98, 0.0, 3), (0.55, 0.98, 0.95, -0.02, 2), (0.82, 0.74, 0.76, -0.06, 1), (0.93, 0.42, 0.46, -0.1, 0)], [30, 31], -0.25),
    "cover_anvil": anvil,
}

only = next((a.split("=")[1].split(",") for a in args if a.startswith("--only=")), list(MAKE))
for i, (name, make) in enumerate(MAKE.items()):
    rng.seed(300 + i)
    if name in only:
        obj = make()
        if "--noexport" not in args:
            palette.export(obj, os.path.join(palette.ROOT, "assets", "blender", name + ".glb"), strength=0.5,
                           reach=0.5, ground=name != "cover_anvil")
