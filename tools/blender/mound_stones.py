"""The barrows' big stones, modelled in Blender: split rock with uneven
facets instead of tapered prisms and boxes (Casey, 2026-12-24: "a little less
perfectly geometric").

  C:\\games\\Blender\\blender.exe -b -P tools/blender/mound_stones.py

Writes into assets/blender/:
  mound_kerb_a .. _d   kerb stones round a mound's foot, about 0.8 m wide and
        0.5 to 0.65 m high, sunk 0.1 m; origin on the ground.
  mound_upright_a / _b the standing stones either side of a door: 1 m tall
        (stretched to height), 0.8 m wide (x), 0.62 m deep (z).
  mound_lintel_a / _b  the slab across them: 3.4 x 0.45 x 0.75 m, its middle
        at the origin.
  mound_pillar_a / _b  the pillars in a room's corners: 1 m tall (stretched),
        about 0.8 m through.
"""
import os
import sys

import bmesh
import bpy
from mathutils import Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece, G  # noqa: E402

rng = hall.rng
U = rng.uniform


def hewn(p, lo, hi, chip=0.16, taper=(1.0, 1.0), lean=(0.0, 0.0), bulge=0.06, tone=1, moss=0.0, mids=1, key="stone", vchip=None):
    """A split stone filling the box lo..hi (Godot): the hull of points near
    the box's corners and edges, so every facet is a different size. taper:
    the top's share of the width and depth. Chips are shares of the width;
    vchip the same up and down (a stone that is stretched tall needs less)."""
    lo, hi = Vector(lo), Vector(hi)
    c, half = (lo + hi) / 2, (hi - lo) / 2
    vchip = chip if vchip is None else vchip
    small = min(half.x, half.z) * 2
    pts = []

    def add(x, y, z):
        t = (y + 1) / 2
        kx, kz = 1 + (taper[0] - 1) * t, 1 + (taper[1] - 1) * t
        pts.append(Vector((c.x + x * half.x * kx + lean[0] * t, c.y + y * half.y, c.z + z * half.z * kz + lean[1] * t)))
    ex, ez, ey = chip * small / half.x, chip * small / half.z, vchip * small / half.y
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                cut = U(0.3, 1.5)
                if sy < 0:
                    cut *= 0.4
                add(sx * (1 - ex * cut * U(0.6, 1.4)), sy, sz * (1 - ez * cut * U(0.2, 0.9)))
                add(sx, sy * (1 - ey * cut * U(0.6, 1.4)), sz * (1 - ez * cut * U(0.4, 1.2)))
                if sy > 0:
                    add(sx * (1 - ex * cut * U(0.2, 0.9)), sy * (1 - ey * cut * U(0.3, 1.0)), sz)
    for _ in range(mids):
        for sx, sz in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            y = U(-0.6, 0.6)
            along = U(-0.6, 0.6)
            out = 1 + U(0.0, bulge) * 2
            add(sx * out if sx else along, y, sz * out if sz else along)
    add(U(-0.4, 0.4), 1 + bulge * 1.2 * vchip / max(chip, 0.01), U(-0.4, 0.4))
    vs = [p.bm.verts.new(G(*q)) for q in pts]
    res = bmesh.ops.convex_hull(p.bm, input=vs)
    faces = [f for f in res["geom"] if isinstance(f, bmesh.types.BMFace)]
    loose = [v for v in vs if v.is_valid and not v.link_faces]
    bmesh.ops.delete(p.bm, geom=loose, context="VERTS")
    bmesh.ops.recalc_face_normals(p.bm, faces=faces)
    for f in faces:
        f.normal_update()
        up = f.normal.z
        t = max(0, tone - 1) if up > 0.6 else (tone if up > -0.2 else 3)
        if abs(up) < 0.6 and U(0, 1) < 0.22:
            t = min(3, t + 1)
        f.material_index = p.mi(key, t)
        if moss and up > 0.35 and U(0, 1) < moss:
            f.material_index = p.mi("moss", rng.choice([1, 1, 2]))
    floor = [f for f in faces if f.is_valid and f.normal.z < -0.95 and lo.y <= 0.0]
    if floor:
        bmesh.ops.delete(p.bm, geom=floor, context="FACES_ONLY")


def one(name, *a, **k):
    p = Piece(name)
    hewn(p, *a, **k)
    return p.finish()


BUILDERS = {
    "mound_kerb_a": lambda n: one(n, (-0.42, -0.1, -0.3), (0.42, 0.5, 0.3), taper=(0.8, 0.75), lean=(0.05, 0.0), moss=0.4),
    "mound_kerb_b": lambda n: one(n, (-0.34, -0.1, -0.28), (0.34, 0.66, 0.26), taper=(0.7, 0.7), lean=(-0.06, 0.05), tone=2),
    "mound_kerb_c": lambda n: one(n, (-0.48, -0.1, -0.3), (0.48, 0.36, 0.32), taper=(0.85, 0.7), chip=0.2, moss=0.6),
    "mound_kerb_d": lambda n: one(n, (-0.36, -0.1, -0.33), (0.36, 0.54, 0.3), taper=(0.6, 0.8), lean=(0.08, -0.04), chip=0.2),
    "mound_upright_a": lambda n: one(n, (-0.42, -0.02, -0.33), (0.42, 1.0, 0.33), taper=(0.84, 0.86), lean=(0.03, 0.02), vchip=0.05, mids=3, moss=0.3),
    "mound_upright_b": lambda n: one(n, (-0.44, -0.02, -0.31), (0.4, 1.0, 0.31), taper=(0.9, 0.8), lean=(-0.04, 0.0), vchip=0.06, mids=3, tone=2),
    "mound_lintel_a": lambda n: one(n, (-1.72, -0.225, -0.37), (1.72, 0.225, 0.37), taper=(0.96, 0.88), chip=0.13, mids=3, moss=0.55),
    "mound_lintel_b": lambda n: one(n, (-1.68, -0.21, -0.36), (1.74, 0.235, 0.38), taper=(0.93, 0.85), chip=0.16, mids=3, moss=0.35),
    "mound_pillar_a": lambda n: one(n, (-0.4, -0.02, -0.38), (0.4, 1.0, 0.38), taper=(0.8, 0.84), lean=(0.04, 0.03), vchip=0.05, mids=4),
    "mound_pillar_b": lambda n: one(n, (-0.38, -0.02, -0.4), (0.38, 1.0, 0.4), taper=(0.88, 0.76), lean=(-0.03, 0.05), vchip=0.06, mids=4, tone=2),
}

if __name__ == "__main__":
    for i, (n, make) in enumerate(BUILDERS.items()):
        rng.seed(40 + i)
        obj = make(n)
        if bpy.app.background:
            tall = n.startswith(("mound_upright", "mound_pillar"))
            palette.export(obj, os.path.join(palette.ROOT, "assets", "blender", n + ".glb"), rays=32, reach=0.15 if tall else 0.4, ground=not n.startswith("mound_lintel"))
