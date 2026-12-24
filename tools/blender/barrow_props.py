"""The barrows' furniture, modelled in Blender (palette low-poly): grave
goods and clutter for MoundBuilder. Casey, 2026-12-24: "make things look less
AI built. Make objects a little less perfectly geometric", no green glow on
the mushrooms, bone piles better or gone (gone).

  C:\\games\\Blender\\blender.exe -b -P tools/blender/barrow_props.py -- [--blend] [--only=name,name]

Writes assets/blender/barrow_*.glb. In an open Blender, runpy the file with
sys.argv = ["blender"]: it lays every piece out on a grid and exports nothing.
Origin on the floor at the middle, front to -Z (the room), back to the wall.

Rules (Casey): stone, earth, wood, iron and moss tones; carving as near-black
cuts; nothing glows but a candle's flame. Nothing is a clean box or a clean
lathe: every board, stave, stone and pot is a little off true, worn or chipped.
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece, G, beam, frame_of  # noqa: E402
import yule_props as kit  # noqa: E402

rng = hall.rng
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
TAU = math.tau
U = rng.uniform


# ---------------------------------------------------------------- parts

def board(p, a, b, w, t, key="wood", tone=1, roll=0.0, wob=0.006):
    """A split board a to b, w across and t thick: ends sawn a little
    crooked, one edge wandering. 12 triangles."""
    a, b = Vector(a), Vector(b)
    side, up = frame_of(b - a)
    if roll:
        side, up = side * math.cos(roll) + up * math.sin(roll), up * math.cos(roll) - side * math.sin(roll)
    d = (b - a).normalized()
    rings = []
    for q in (a, b):
        r = []
        for sx, sy in ((1, 1), (1, -1), (-1, -1), (-1, 1)):
            r.append(tuple(q + side * (sx * w / 2 + U(-wob, wob)) + up * (sy * t / 2 + U(-wob, wob) * 0.4) + d * U(-wob, wob) * 1.5))
        rings.append(r)
    return p.loft(rings, [(key, tone)])


def cask(p, foot, axis, r, h, n=11, open_end=False, hoops=(0.1, 0.33, 0.66, 0.9), skip=()):
    """A coopered barrel from `foot` along `axis`: staves of different woods,
    iron hoops not quite level, the head sunk below the rim (or no head and
    a dark inside); `skip` leaves staves out."""
    foot, ax = Vector(foot), Vector(axis).normalized()
    side, up = frame_of(ax)
    prof = [(0.0, 0.80), (0.24, 0.95), (0.52, 1.0), (0.78, 0.94), (1.0, 0.79)]
    wob = [U(-0.018, 0.018) for _ in range(n)]
    end = [U(-0.018, 0.018) for _ in range(n)]
    turn = U(0, TAU)

    def at(t, k, j, inset=0.0, lift=0.0):
        a = turn + TAU * j / n + wob[j % n] * 1.6
        rr = r * (k + wob[j % n]) - inset
        return foot + ax * (h * t + lift) + (side * math.cos(a) + up * math.sin(a)) * rr

    tones = [kit.rng.choice([("wood", 1), ("wood", 2), ("wood", 1), ("wood", 2), ("wood_dark", 1)]) for _ in range(n)]
    rings = [[tuple(at(t, k, j, 0.0, end[j % n] if t == 1.0 else 0.0)) for j in range(n)] for t, k in prof]
    faces = p.loft(rings, [("wood", 1)], caps=False)
    gone = []
    for i, f in enumerate(faces):
        j = i % n
        if j in skip:
            gone.append(f)
        else:
            f.material_index = p.mi(*tones[j])
    if gone:
        bmesh.ops.delete(p.bm, geom=gone, context="FACES")
    rim = [[tuple(at(1.0, 0.79, j, 0.0, end[j % n])) for j in range(n)], [tuple(at(1.0, 0.79, j, 0.028, end[j % n])) for j in range(n)]]
    deep = 0.45 if open_end else 0.93
    rim.append([tuple(at(deep, 0.79 if not open_end else 0.9, j, 0.03)) for j in range(n)])
    c = foot + ax * h * deep
    for i in range(2):
        for j in range(n):
            k = (j + 1) % n
            q = [rim[i][j], rim[i][k], rim[i + 1][k], rim[i + 1][j]]
            mid = sum((Vector(v) for v in q), Vector()) / 4
            inward = foot + ax * (mid - foot).dot(ax) - mid
            p.face(q, "wood_dark", 1 if i == 0 else 3, tuple(ax) if i == 0 else tuple(inward))
    if open_end:
        p.face(rim[2], "dark", 1, tuple(ax))
    else:
        # The head: three boards.
        for lo, hi, tone in ((0, n // 3, 1), (n // 3, 2 * n // 3, 2), (2 * n // 3, n, 1)):
            pts = [rim[2][j % n] for j in range(lo, hi + 1)] + [tuple(c)]
            p.face(pts, "wood", tone, tuple(ax))
    p.face([tuple(at(0.0, 0.80, j)) for j in range(n)], "wood_dark", 2, tuple(-ax))
    for t in hoops:
        k = 0.80 + 0.20 * math.sin(math.pi * min(max((t * 0.86 + 0.07), 0), 1)) + 0.012
        tip = U(-0.012, 0.012)
        hr = [[tuple(at(t + dt, k, j, 0.0, tip * math.cos(TAU * j / n))) for j in range(n)] for dt in (-0.028, 0.028)]
        p.loft(hr, [("iron", 1 + (t > 0.5))], caps=False)


def sack(p, at, s=1.0, lean=(0.0, 0.0), tone=1, key="sack"):
    """A full grain sack: it slumps, bulges at the foot, and its neck is
    tied off with cord and flops to one side."""
    n = 9
    turn = U(0, TAU)
    lump = [U(-0.09, 0.09) for _ in range(n)]
    prof = [(0.0, 0.22), (0.05, 0.285), (0.17, 0.30), (0.31, 0.25), (0.42, 0.155), (0.48, 0.06), (0.54, 0.10), (0.58, 0.075)]
    rings = []
    for i, (y, r) in enumerate(prof):
        t = y / 0.58
        ring = []
        for j in range(n):
            a = turn + TAU * j / n
            k = r * (1 + lump[j] * (1.0 if 0 < i < 5 else 0.3) + U(-0.03, 0.03))
            drop = -0.03 * math.cos(a) if i > 5 else 0.0
            ring.append((at[0] + (math.cos(a) * k * 1.1 + lean[0] * t * t) * s, at[1] + (y + drop) * s,
                         at[2] + (math.sin(a) * k * 0.92 + lean[1] * t * t) * s))
        rings.append(ring)
    faces = p.loft(rings, [(key, tone)])
    kit.tones_by_normal(p, faces, key, (max(0, tone - 1), tone, min(3, tone + 1)))
    faces[-1].material_index = p.mi("dark", 1)
    t = 0.48 / 0.58
    cx, cz = at[0] + lean[0] * t * t * s, at[2] + lean[1] * t * t * s
    p.loft([kit.ring((cx, 0, cz), 0.074 * s, at[1] + (0.48 + dy) * s, 6, turn) for dy in (-0.018, 0.018)], [("root", 1)])


def pot(p, at, s=1.0, axis=(0, 1, 0), n=10, chip=2, broken=0.0, tone=1, band=True):
    """A hand-thrown urn: belly low and lopsided, an incised band, a rolled
    rim with a chip or two; `broken` > 0 leaves only that share of its height
    with a jagged edge, dark inside."""
    o, ax = Vector(at), Vector(axis).normalized()
    side, up = frame_of(ax)
    prof = [(0.0, 0.115), (0.05, 0.165), (0.17, 0.225), (0.27, 0.23), (0.31, 0.222), (0.35, 0.205), (0.44, 0.115), (0.48, 0.10), (0.53, 0.135)]
    if broken:
        prof = [q for q in prof if q[0] <= 0.53 * broken]
    turn = U(0, TAU)
    off = [U(-0.05, 0.05) for _ in range(n)]
    skew = U(-0.03, 0.03)

    def pt(y, r, j, dy=0.0):
        a = turn + TAU * j / n
        k = r * (1 + off[j % n] * 0.6)
        return tuple(o + (ax * (y + dy) + side * (math.cos(a) * k + skew * y * 2) + up * math.sin(a) * k) * s)

    last = len(prof) - 1
    jag = [0.0] * n
    for j in range(n):
        if broken:
            jag[j] = U(-0.03, 0.10)
    for c in range(0 if broken else chip):
        jag[kit.rng.randrange(n)] = -U(0.03, 0.05)
    rings = [[pt(y, r, j, jag[j] if i == last else 0.0) for j in range(n)] for i, (y, r) in enumerate(prof)]
    mats = []
    for i in range(last):
        y = prof[i][0]
        mats.append(("clay", tone + 1) if i == 0 else (("wood_dark", 2) if band and abs(y - 0.27) < 0.001 else ("clay", tone)))
    # Laid face by face: an open shell's normals can't be guessed (it came out inside out).
    for i in range(last):
        for j in range(n):
            k = (j + 1) % n
            q = [rings[i][j], rings[i][k], rings[i + 1][k], rings[i + 1][j]]
            mid = sum((Vector(v) for v in q), Vector()) / 4
            c = o + ax * (0.27 * s)
            p.face(q, mats[i][0], mats[i][1], tuple(mid - c if i < 4 else mid - (o + ax * (mid - o).dot(ax))))
    p.face(rings[0], "clay", 3, tuple(-ax))
    # Inside: a wall a little way down and a dark floor.
    y0, r0 = prof[-1]
    inner = [pt(y0 - 0.09, r0 * 0.78, j) for j in range(n)]
    for j in range(n):
        k = (j + 1) % n
        q = [rings[-1][j], rings[-1][k], inner[k], inner[j]]
        mid = sum((Vector(v) for v in q), Vector()) / 4
        p.face(q, "clay", 3, tuple(o + ax * (mid - o).dot(ax) - mid))
    p.face(inner, "dark", 1, tuple(ax))


def sherd(p, c, r, yaw):
    """A curved piece of a broken pot lying on the floor."""
    pts = []
    for k in range(5):
        a = yaw + TAU * k / 5 + U(-0.3, 0.3)
        pts.append((c[0] + math.cos(a) * r * U(0.6, 1.1), c[1] + U(0.004, 0.03), c[2] + math.sin(a) * r * U(0.6, 1.1)))
    mid = (c[0], c[1] + 0.045, c[2])
    for k in range(5):
        p.face([pts[k], pts[(k + 1) % 5], mid], "clay", 1 + k % 2, (0, 1, 0))


def coin(p, c, r=0.045, n=(0, 1, 0), tone=1):
    c, n = Vector(c), Vector(n).normalized()
    side, up = frame_of(n)
    turn = U(0, TAU)
    top, low = [], []
    for j in range(6):
        d = (side * math.cos(turn + TAU * j / 6) + up * math.sin(turn + TAU * j / 6)) * r
        top.append(tuple(c + d + n * 0.012))
        low.append(tuple(c + d))
    p.face(top, "gold", tone, tuple(n))
    for j in range(6):
        k = (j + 1) % 6
        q = [low[j], low[k], top[k], top[j]]
        p.face(q, "gold", min(3, tone + 1), tuple((Vector(q[0]) + Vector(q[1])) / 2 - c))


def spill(p, at, r, h, coins, seed_tone=2, squash=0.8):
    """Coins lying in a heap: a low lumpy mound with loose coins over it
    (never a smooth dome) and a few that rolled away."""
    n = 11
    rings = []
    side = [U(0.8, 1.15) for _ in range(n)]
    for y, k in ((-0.01, 1.0), (0.28, 0.76), (0.68, 0.42), (1.0, 0.13)):
        rings.append([(at[0] + math.cos(TAU * j / n) * r * k * side[j] * U(0.9, 1.08), at[1] + max(0.0, y) * h * U(0.85, 1.1),
                       at[2] + math.sin(TAU * j / n) * r * k * squash * side[j] * U(0.9, 1.08)) for j in range(n)])
    kit.tones_by_normal(p, p.loft(rings, [("gold", seed_tone)]), "gold", (seed_tone, 3, 3))
    for i in range(coins):
        a = U(0, TAU)
        k = math.sqrt(U(0.0, 1.0))
        far = i % 5 == 0
        k = U(1.05, 1.45) if far else k * 0.92
        y = 0.0 if far else h * max(0.0, 1.0 - k) ** 0.8
        tip = 0.05 if far else 0.45
        coin(p, (at[0] + math.cos(a) * r * k, at[1] + y + 0.006, at[2] + math.sin(a) * r * k * squash), U(0.04, 0.055),
             (math.cos(a) * tip * U(0.2, 1.2), 1.0, math.sin(a) * tip * U(0.2, 1.2)), kit.rng.choice([0, 1, 1, 2]))


def goblet(p, at, axis=(0, 1, 0), s=1.0):
    kitprof = [(0.0, 0.055), (0.012, 0.05), (0.03, 0.016), (0.085, 0.016), (0.10, 0.045), (0.135, 0.062), (0.19, 0.058), (0.185, 0.045), (0.14, 0.03)]
    o, ax = Vector(at), Vector(axis).normalized()
    side, up = frame_of(ax)
    rings = [[tuple(o + (ax * y + (side * math.cos(TAU * j / 7) + up * math.sin(TAU * j / 7)) * r) * s) for j in range(7)] for y, r in kitprof]
    p.loft(rings, [("gold", 1), ("gold", 2), ("gold", 2), ("gold", 1), ("gold", 1), ("gold", 0), ("gold", 2), ("gold", 3)])


def toadstool(p, at, s, lean=(0.0, 0.0), cap="fur", tone=1, open_=1.0):
    """A field mushroom: a stem that bends up out of the ground, a domed cap
    set at a tilt over pale gills, with a pale worn crown."""
    n = 8
    top = Vector((at[0] + lean[0], at[1] + 0.19 * s, at[2] + lean[1]))
    mid = Vector((at[0] + lean[0] * 0.25, at[1] + 0.09 * s, at[2] + lean[1] * 0.25))
    kit.tube(p, [at, tuple(mid), tuple(top)], [0.026 * s, 0.017 * s, 0.016 * s], "stem", 1, sides=5, caps=False)
    ax = Vector((lean[0] * 3.0 / max(s, 0.1), 1.0, lean[1] * 3.0 / max(s, 0.1))).normalized()
    side, up = frame_of(ax)
    turn = U(0, TAU)
    wob = [U(0.88, 1.1) for _ in range(n)]
    r = 0.08 * s * open_
    tall = 0.06 * s / max(open_, 0.7)

    def ring(k, y):
        return [tuple(top + ax * y + (side * math.cos(turn + TAU * j / n) + up * math.sin(turn + TAU * j / n)) * r * k * wob[j]) for j in range(n)]
    rings = [ring(0.25, 0.002), ring(1.0, -0.018 * s), ring(0.93, tall * 0.35), ring(0.62, tall * 0.8), ring(0.2, tall)]
    p.loft(rings, [("sack", 0), (cap, min(3, tone + 1)), (cap, tone), (cap, max(0, tone - 1))])


def patch(p, c, r, h, key="earth", tone=2, n=9, squash=1.0):
    """A low scuffed rise of earth or moss the piece stands in."""
    out = [(c[0] + math.cos(TAU * j / n) * r * U(0.82, 1.12), c[1] + 0.004, c[2] + math.sin(TAU * j / n) * r * squash * U(0.82, 1.12)) for j in range(n)]
    inn = [(c[0] + (q[0] - c[0]) * 0.6, c[1] + h * U(0.75, 1.1), c[2] + (q[2] - c[2]) * 0.6) for q in out]
    for j in range(n):
        k = (j + 1) % n
        p.face([out[j], out[k], inn[k], inn[j]], key, tone, (0, 1, 0))
    p.face(inn, key, max(0, tone - 1), (0, 1, 0))


def spear(p, a, b, key="wood", tone=1, head=0.3):
    """An ash shaft a to b, hand-shaved so it bows a little, with a leaf
    blade on a socket."""
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    side, up = frame_of(d)
    bow = side * U(-0.018, 0.018) + up * U(-0.018, 0.018)
    kit.tube(p, [tuple(a), tuple(a.lerp(b, 0.5) + bow), tuple(b)], [0.017, 0.02, 0.016], key, tone, sides=5)
    w = 0.042
    rings = []
    for t, k, th in ((0.0, 0.42, 0.016), (0.22, 0.42, 0.014), (0.42, 1.0, 0.009), (0.66, 0.8, 0.008), (1.0, 0.05, 0.002)):
        c = b + d * head * (t - 0.12)
        rings.append([tuple(c + side * w * k), tuple(c + up * th), tuple(c - side * w * k), tuple(c - up * th)])
    p.loft(rings, [("iron", 2), ("iron", 1), ("iron", 0), ("iron", 1)])
    kit.tube(p, [tuple(b - d * 0.16), tuple(b - d * 0.05)], 0.023, "root", 2, sides=5)


def axe(p, a, b, s=1.0):
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    side, up = frame_of(d)
    kit.tube(p, [tuple(a), tuple(a.lerp(b, 0.5) + up * 0.012), tuple(b)], [0.02, 0.018, 0.021], "wood", 2, sides=5)
    c = b - d * 0.06
    # The bearded blade, edge along `side`.
    rings = []
    for x, lo, hi, th in ((-0.03, -0.035, 0.035, 0.024), (0.04, -0.03, 0.035, 0.018), (0.12, -0.10, 0.055, 0.010), (0.165, -0.125, 0.075, 0.002)):
        q = c + side * x * s
        rings.append([tuple(q + d * hi * s + up * th), tuple(q + d * lo * s + up * th), tuple(q + d * lo * s - up * th), tuple(q + d * hi * s - up * th)])
    p.loft(rings, [("iron", 2), ("iron", 1), ("iron", 0)])


def boulder(p, c, size, tone=1, moss=0.0, key="stone", sub=2):
    """A field stone: an icosphere pressed flat on a few random planes, so
    it reads as split rock and not as a ball."""
    res = bmesh.ops.create_icosphere(p.bm, subdivisions=sub, radius=1.0)
    vs = res["verts"]
    for _ in range(9):
        n = Vector((U(-1, 1), U(-1, 1), U(-0.4, 1))).normalized()
        d = U(0.55, 0.82)
        for v in vs:
            over = v.co.dot(n) - d
            if over > 0:
                v.co -= n * over
    for v in vs:
        v.co += Vector((U(-1, 1), U(-1, 1), U(-1, 1))) * 0.02
    bmesh.ops.transform(p.bm, matrix=Matrix.Translation(G(*c)) @ Matrix.Rotation(U(0, TAU), 4, "Z") @ Matrix.Diagonal((size[0], size[2], size[1], 1.0)), verts=vs)
    faces = list({f for v in vs for f in v.link_faces})
    drop = [f for f in faces if all(v.co.z < 0.004 for v in f.verts)]
    for f in faces:
        f.normal_update()
        up = f.normal.z
        f.material_index = p.mi(key, max(0, tone - 1) if up > 0.55 else (tone if up > -0.1 else min(3, tone + 1)))
        if moss and up > 0.45 and U(0, 1) < moss:
            f.material_index = p.mi("moss", kit.rng.choice([1, 2]))
    if drop:
        bmesh.ops.delete(p.bm, geom=drop, context="FACES")


def simplify(p, angle=0.14):
    """Merge the flats of the split rocks into bigger facets."""
    bmesh.ops.dissolve_limit(p.bm, angle_limit=angle, verts=p.bm.verts[:], edges=p.bm.edges[:], delimit={"MATERIAL"})
    bmesh.ops.triangulate(p.bm, faces=[f for f in p.bm.faces if len(f.verts) > 4])


# ---------------------------------------------------------------- clutter

def barrel_a():
    p = Piece("barrow_barrel_a")
    cask(p, (0, 0, 0), (0.02, 1, -0.015), 0.33, 0.84)
    return p.finish()


def barrel_b():
    """On its side, head gone, two staves sprung."""
    p = Piece("barrow_barrel_b")
    cask(p, (-0.42, 0.315, 0.06), (1, 0.01, -0.12), 0.32, 0.82, open_end=True, skip=(3,))
    board(p, (0.36, 0.015, -0.42), (-0.32, 0.02, -0.36), 0.14, 0.024, "wood", 2)
    boulder(p, (0.1, 0.03, -0.3), (0.09, 0.07, 0.08), 2, sub=1)
    return p.finish()


def sacks_a():
    p = Piece("barrow_sacks_a")
    sack(p, (-0.22, 0, 0.08), 1.05, (0.07, -0.03))
    sack(p, (0.27, 0, -0.04), 0.86, (0.16, -0.06), tone=2)
    return p.finish()


def sacks_b():
    p = Piece("barrow_sacks_b")
    sack(p, (0.02, 0, 0.05), 1.1, (-0.1, 0.04), tone=1)
    return p.finish()


def crate_a():
    """Split boards nailed to four posts, a lid board pushed aside."""
    p = Piece("barrow_crate_a")
    w, h, d = 0.58, 0.46, 0.5
    p.loft([[(x * 0.94, y, z * 0.94) for x, z in ((w / 2, d / 2), (w / 2, -d / 2), (-w / 2, -d / 2), (-w / 2, d / 2))] for y in (0.02, h - 0.09)], [("dark", 1)])
    for sx in (-1, 1):
        for sz in (-1, 1):
            board(p, (sx * (w / 2 - 0.035), 0, sz * (d / 2 - 0.035)), (sx * (w / 2 - 0.035), h + U(-0.01, 0.03), sz * (d / 2 - 0.035)), 0.065, 0.065, "wood_dark", 1)
    y = 0.015
    for k in range(3):
        hh = (0.15, 0.13, 0.155)[k]
        for sz in (-1, 1):
            ty = U(-0.012, 0.012)
            board(p, (-w / 2 - U(0, 0.02), y + hh / 2 - ty, sz * (d / 2 + 0.008)), (w / 2 + U(0, 0.02), y + hh / 2 + ty, sz * (d / 2 + 0.008)), 0.026, hh - 0.014, "wood", kit.rng.choice([1, 2, 1]))
        for sx in (-1, 1):
            ty = U(-0.012, 0.012)
            board(p, (sx * (w / 2 + 0.006), y + hh / 2 - ty, -d / 2), (sx * (w / 2 + 0.006), y + hh / 2 + ty, d / 2), 0.026, hh - 0.014, "wood", kit.rng.choice([1, 2, 2]))
        y += hh
    for k, z in enumerate((0.15, 0.0)):
        board(p, (-0.32, h + 0.02 + 0.004 * k, z + U(-0.01, 0.01)), (0.33, h + 0.022, z + U(-0.02, 0.02)), 0.145, 0.024, "wood", 1 + k % 2)
    board(p, (-0.36, h + 0.046, -0.20), (0.2, h + 0.06, 0.09), 0.13, 0.024, "wood", 1)
    return p.finish()


def spears():
    p = Piece("barrow_spears")
    for x, dx, y in ((-0.16, 0.10, 1.62), (0.0, -0.05, 1.78), (0.17, -0.12, 1.55)):
        spear(p, (x, 0.0, -0.14 + U(-0.05, 0.05)), (x + dx, y, 0.27), "wood", kit.rng.choice([1, 2]))
    return p.finish()


def rocks_a():
    p = Piece("barrow_rocks_a")
    boulder(p, (-0.12, 0.09, 0.08), (0.27, 0.2, 0.22), 1, moss=0.35)
    boulder(p, (0.21, 0.05, -0.04), (0.17, 0.12, 0.15), 2)
    boulder(p, (0.02, 0.03, -0.24), (0.09, 0.07, 0.08), 1, sub=1)
    boulder(p, (-0.34, 0.03, -0.16), (0.07, 0.05, 0.06), 2, sub=1)
    simplify(p)
    return p.finish()


def rocks_b():
    p = Piece("barrow_rocks_b")
    boulder(p, (0.08, 0.07, 0.05), (0.22, 0.26, 0.2), 1)
    boulder(p, (-0.2, 0.05, -0.05), (0.16, 0.11, 0.17), 1, moss=0.5)
    boulder(p, (0.28, 0.02, -0.16), (0.07, 0.05, 0.07), 2, sub=1)
    simplify(p)
    return p.finish()


def urn_a():
    p = Piece("barrow_urn_a")
    pot(p, (0, 0, 0), 1.05)
    return p.finish()


def urn_b():
    """Toppled and broken, its sherds beside it."""
    p = Piece("barrow_urn_b")
    pot(p, (0.16, 0.2, 0.08), 1.0, axis=(-0.9, 0.12, -0.45), broken=0.7)
    for k in range(6):
        a = 2.3 + k * 0.42
        r = U(0.2, 0.42)
        sherd(p, (0.05 + math.cos(a) * r, 0.0, -0.05 - math.sin(a) * r * 0.7), U(0.05, 0.09), U(0, 6))
    return p.finish()


def coins():
    p = Piece("barrow_coins")
    spill(p, (0.0, 0.0, 0.03), 0.27, 0.12, 17)
    goblet(p, (0.36, 0.06, -0.12), (-0.55, 0.12, -0.8), 1.15)
    return p.finish()


def candles():
    """Grave candles burnt down on a flat stone, their wax run together."""
    p = Piece("barrow_candles")
    boulder(p, (0, 0.012, 0), (0.24, 0.055, 0.2), 1)
    simplify(p)
    patch(p, (0.0, 0.047, 0.0), 0.15, 0.022, "wax", 1, 8)
    for x, z, h, r in ((-0.07, 0.03, 0.22, 0.03), (0.055, 0.05, 0.145, 0.034), (0.02, -0.07, 0.08, 0.036), (-0.1, -0.06, 0.05, 0.03)):
        y = 0.05
        lx, lz = U(-0.012, 0.012), U(-0.012, 0.012)
        rings = [kit.ring((x, 0, z), r * 1.7, y, 6, 0, 0.12), kit.ring((x, 0, z), r * 1.08, y + 0.03, 6, 0, 0.08),
                 kit.ring((x + lx, 0, z + lz), r, y + h, 6, 0, 0.1), kit.ring((x + lx, 0, z + lz), r * 0.55, y + h - 0.012, 6, 0)]
        p.loft(rings, [("wax", 1), ("wax", 0), ("wax", 2)])
        kit.cone(p, (x + lx, y + h - 0.01, z + lz), 0.013, 0.07, "flame", 0, 5, (U(-0.006, 0.006), U(-0.006, 0.006)))
        kit.gem(p, (x + lx, y + h + 0.012, z + lz), 0.011, "flame_core", 0)
    return p.finish()


def mushrooms_a():
    """A troop of brown mushrooms, big ones leaning out of the middle."""
    p = Piece("barrow_mushrooms_a")
    patch(p, (0, 0, 0), 0.27, 0.03, "moss", 2, 9, 0.85)
    for x, z, s, o in ((0.0, 0.02, 1.7, 1.15), (-0.12, -0.05, 1.2, 1.0), (0.13, -0.04, 1.35, 1.05), (0.04, -0.15, 0.85, 0.8), (-0.05, 0.14, 1.0, 0.95), (0.2, 0.08, 0.7, 0.75)):
        toadstool(p, (x, 0.015, z), s, (x * 0.35 + U(-0.015, 0.015), z * 0.35 + U(-0.015, 0.015)), cap=kit.rng.choice(["fur", "fur", "wood"]), tone=kit.rng.choice([1, 2]), open_=o)
    return p.finish()


def mushrooms_b():
    p = Piece("barrow_mushrooms_b")
    for x, z, s, o in ((0.0, 0.02, 1.25, 1.1), (0.11, -0.05, 0.9, 0.85), (-0.09, -0.06, 0.7, 0.75)):
        toadstool(p, (x, -0.004, z), s, (x * 0.4 + U(-0.01, 0.01), z * 0.3), "fur", 1, o)
    return p.finish()


# ---------------------------------------------------------------- set pieces

def log_():
    """A rotten oak log fallen by the wall, hollow at one end, with bracket
    fungus and mushrooms: what grows in a barrow whose roof let the wet in."""
    p = Piece("barrow_log")
    n = 10
    prof = [(-0.98, 0.21), (-0.8, 0.235), (-0.35, 0.22), (0.15, 0.245), (0.62, 0.225), (0.92, 0.25)]
    jit = [U(-0.09, 0.09) for _ in range(n)]
    rings = []
    for i, (x, r) in enumerate(prof):
        rings.append([(x + (U(-0.07, 0.07) if i in (0, len(prof) - 1) else 0.0), 0.19 + math.sin(TAU * j / n) * r * (1 + jit[j] + U(-0.03, 0.03)),
                       0.08 + math.cos(TAU * j / n) * r * (1 + jit[j]) + 0.05 * math.sin(x * 1.7)) for j in range(n)])
    faces = p.loft(rings, [("root", 1)], caps=False)
    for f in faces:
        f.normal_update()
        up = f.normal.z
        f.material_index = p.mi("moss", 1 + int(U(0, 2))) if up > 0.6 and U(0, 1) < 0.65 else p.mi("root", 0 if up > 0.5 else (kit.rng.choice([1, 1, 2]) if up > -0.3 else 3))
    for e, sgn in ((0, -1), (-1, 1)):
        r = rings[e]
        c = Vector((sum(q[0] for q in r) / n, sum(q[1] for q in r) / n, sum(q[2] for q in r) / n))
        inn = [tuple(c + (Vector(q) - c) * 0.66 - Vector((sgn * 0.0, 0, 0))) for q in r]
        deep = [tuple(c + (Vector(q) - c) * 0.5 - Vector((sgn * 0.16, 0, 0))) for q in r]
        for j in range(n):
            k = (j + 1) % n
            p.face([r[j], r[k], inn[k], inn[j]], "wood", 1 + j % 2, (sgn, 0, 0))
            mid = (Vector(inn[j]) + Vector(deep[k])) / 2
            p.face([inn[j], inn[k], deep[k], deep[j]], "wood_dark", 3, tuple(c - mid + Vector((sgn * 0.02, 0, 0))))
        p.face(deep, "dark", 1, (sgn, 0, 0))
    # A snapped limb.
    kit.tube(p, [(0.3, 0.3, 0.08), (0.38, 0.5, 0.0), (0.44, 0.62, -0.02)], [0.075, 0.055, 0.03], "root", 1, sides=6)
    # Brackets on the room side, one over another.
    for x, y, r in ((-0.55, 0.24, 0.13), (-0.42, 0.33, 0.10), (-0.66, 0.14, 0.09), (0.02, 0.25, 0.11)):
        z = -0.13 + 0.05 * math.sin(x * 1.7)
        rim = [(x + math.cos(math.pi * j / 6) * r, y + U(-0.006, 0.006), z - math.sin(math.pi * j / 6) * r * 0.85) for j in range(7)]
        low = [(x + (q[0] - x) * 0.8, y - 0.035, z + (q[2] - z) * 0.75) for q in rim]
        back = (x, y + 0.04, z + 0.05)
        for j in range(6):
            p.face([rim[j], rim[j + 1], back], "fur", 0 if j % 2 else 1, (0, 1, 0))
            p.face([rim[j], rim[j + 1], low[j + 1], low[j]], "sack", 0, (q_dir(rim[j], x, z)))
        p.face(low, "sack", 1, (0, -1, 0))
    for x, z, s in ((0.62, -0.27, 1.35), (0.74, -0.2, 0.95), (0.52, -0.33, 0.75), (-0.95, -0.22, 0.9)):
        toadstool(p, (x, 0.0, z), s, (U(-0.03, 0.03), -0.03), tone=kit.rng.choice([1, 2]), open_=U(0.9, 1.15))
    toadstool(p, (-0.12, 0.41, 0.05), 0.8, (0.01, -0.02), tone=1)
    return p.finish()


def q_dir(q, x, z):
    return (q[0] - x, -0.2, q[2] - z - 0.001)


def chest(p, at=(0, 0, 0), w=0.82, d=0.5, h=0.4, open_=True, gold=True):
    x0, y0, z0 = at
    # Boarded body, a hand narrower at the foot.
    for sz in (-1, 1):
        for k in range(3):
            yy = h * (k + 0.5) / 3
            q = 0.94 + 0.03 * k
            board(p, (x0 - w / 2 * q, y0 + yy + U(-0.005, 0.005), z0 + sz * d / 2 * q), (x0 + w / 2 * q, y0 + yy + U(-0.005, 0.005), z0 + sz * d / 2 * q), 0.035, h / 3 - 0.008, "wood", kit.rng.choice([1, 2]))
    for sx in (-1, 1):
        for k in range(2):
            yy = h * (k + 0.5) / 2
            board(p, (x0 + sx * w / 2 * 0.95, y0 + yy, z0 - d / 2 * 0.95), (x0 + sx * w / 2 * 0.95, y0 + yy, z0 + d / 2 * 0.95), 0.035, h / 2 - 0.008, "wood", 2 - k)
    p.face([(x0 - w / 2, y0 + 0.02, z0 - d / 2), (x0 + w / 2, y0 + 0.02, z0 - d / 2), (x0 + w / 2, y0 + 0.02, z0 + d / 2), (x0 - w / 2, y0 + 0.02, z0 + d / 2)], "dark", 1, (0, 1, 0))
    # The lid: a half-barrel of boards, thrown back on its hinges.
    ang = 1.75 if open_ else 0.0
    hinge = Vector((x0, y0 + h, z0 + d / 2))

    def lid(u, v):   # u from the hinge to the front, v up
        c, s = math.cos(ang), math.sin(ang)
        return (-(u * c - v * s), u * s + v * c)
    n = 6
    arc = [(d / 2 - math.cos(math.pi * k / n) * (d / 2 + 0.01), math.sin(math.pi * k / n) * 0.15 + 0.01) for k in range(n + 1)]
    for k in range(n):
        (u0, v0), (u1, v1) = arc[k], arc[k + 1]
        for inner in (False, True):
            kk = 0.86 if inner else 1.0
            pts = []
            for sx, (u, v) in ((-1, (u0, v0)), (1, (u0, v0)), (1, (u1, v1)), (-1, (u1, v1))):
                dz, dy = lid(d / 2 + (u - d / 2) * kk, v * kk)
                pts.append((x0 + sx * (w / 2 + 0.01) + U(-0.006, 0.006), hinge.y + dy, hinge.z + dz))
            um, vm = (u0 + u1) / 2 - d / 2, (v0 + v1) / 2
            oz, oy = lid(um, vm)
            sg = -1 if inner else 1
            p.face(pts, "wood" if not inner else "wood_dark", 1 + k % 2 if not inner else 2, (0, oy * sg, oz * sg))
    for sx in (-1, 1):
        pts = [(x0 + sx * (w / 2 + 0.008), hinge.y + lid(u, v)[1], hinge.z + lid(u, v)[0]) for u, v in arc]
        p.face(pts, "wood", 2, (sx, 0, 0))
        p.face([(q[0] - sx * 0.03, q[1], q[2]) for q in pts], "wood_dark", 2, (-sx, 0, 0))
    # Iron straps, bent to the wood.
    for x in (-0.27, 0.26):
        xx = x0 + x * w / 0.82
        board(p, (xx, y0, z0 - d / 2 * 0.97 - 0.02), (xx, y0 + h + 0.005, z0 - d / 2 - 0.022), 0.055, 0.012, "iron", 1, roll=math.pi / 2)
        for k in range(n):
            (u0, v0), (u1, v1) = arc[k], arc[k + 1]
            pts = []
            for sx, (u, v) in ((-1, (u0, v0)), (1, (u0, v0)), (1, (u1, v1)), (-1, (u1, v1))):
                dz, dy = lid(d / 2 + (u - d / 2) * 1.05, v * 1.07 + 0.002)
                pts.append((xx + sx * 0.028, hinge.y + dy, hinge.z + dz))
            oz, oy = lid((u0 + u1) / 2 - d / 2, (v0 + v1) / 2)
            p.face(pts, "iron", 1, (0, oy, oz))
    board(p, (x0, y0 + h - 0.13, z0 - d / 2 - 0.028), (x0, y0 + h - 0.02, z0 - d / 2 - 0.028), 0.10, 0.016, "iron", 2, roll=math.pi / 2)
    if gold:
        spill(p, (x0, y0 + h - 0.12, z0 - 0.01), 0.36 * w / 0.82, 0.14, 9, squash=0.55)


def chest_():
    p = Piece("barrow_chest")
    chest(p)
    for x, z in ((-0.2, -0.42), (0.12, -0.5), (0.3, -0.38)):
        coin(p, (x, 0, z), 0.045)
    return p.finish()


def hoard():
    """The king's hoard: coins banked against the wall, a chest sunk in them,
    cups, a sword stuck in the heap."""
    p = Piece("barrow_hoard")
    spill(p, (-0.3, 0, 0.16), 0.6, 0.34, 26, squash=0.8)
    spill(p, (0.12, 0, -0.12), 0.5, 0.15, 24, squash=0.7)
    kit.stamp(p, lambda q: chest(q, (0, 0, 0), 0.7, 0.44, 0.36), -0.45, (0.5, 0.0, 0.22))
    goblet(p, (-0.78, 0.0, -0.3), (0.08, 1.0, -0.05), 1.3)
    goblet(p, (-0.1, 0.07, -0.62), (-0.8, 0.1, -0.5), 1.25)
    sword(p, (-0.38, 0.22, 0.2), (0.22, 1.0, 0.12), 0.62)
    return p.finish()


def sword(p, at, axis, blade=0.6):
    """Standing point down in something at `at`: blade up to a down-curved
    guard, leather grip, lobed pommel."""
    o, ax = Vector(at), Vector(axis).normalized()
    side = Vector((1, 0, 0)) - ax * ax.x
    side.normalize()
    up = side.cross(ax).normalized()
    rings = []
    for t in (0.0, 1.0):
        c = o + ax * blade * t
        rings.append([tuple(c + side * 0.034), tuple(c + up * 0.008), tuple(c - side * 0.034), tuple(c - up * 0.008)])
    f = p.loft(rings, [("iron", 0)])
    f[1].material_index = f[3].material_index = p.mi("iron", 1)
    g = o + ax * blade
    kit.tube(p, [tuple(g - side * 0.12 - ax * 0.025), tuple(g - side * 0.05), tuple(g + side * 0.05), tuple(g + side * 0.12 - ax * 0.025)], [0.018, 0.024, 0.024, 0.018], "gold", 2, sides=5)
    kit.tube(p, [tuple(g), tuple(g + ax * 0.08), tuple(g + ax * 0.15)], [0.017, 0.021, 0.016], "root", 2, sides=6)
    c = g + ax * 0.17
    p.loft([[tuple(c + side * math.cos(TAU * j / 7) * r * 1.5 + up * math.sin(TAU * j / 7) * r * 0.8 + ax * y) for j in range(7)] for y, r in ((-0.022, 0.03), (0.0, 0.037), (0.028, 0.018))], [("gold", 2), ("gold", 1)])


def seat():
    """A jarl's seat: carved posts, plank back, a fleece thrown over it."""
    p = Piece("barrow_seat")
    # Three flagstones to stand on.
    for x, w, tone in ((-0.4, 0.42, 1), (0.02, 0.4, 2), (0.42, 0.38, 1)):
        kit.cbox(p, (x, -0.05, 0.02 + U(-0.02, 0.02)), (w - 0.02, 0.17 + U(-0.012, 0.012), 0.86 + U(-0.05, 0.03)), "stone", tone, ch=0.03, yaw=U(-0.03, 0.03))
    y = 0.11
    for sx in (-1, 1):
        x = sx * 0.4
        hall.log(p, (x, y, 0.32), 1.42 + 0.03 * sx, 0.07, 0.058, "wood_dark", 1, bands=((0.55, 0.12), (1.12, 0.14)), sides=7)
        kit.ball(p, (x, y + 1.5 + 0.03 * sx, 0.32), 0.075, "wood_dark", 1, sub=1, sy=1.15, jit=0.06)
        hall.log(p, (x, y, -0.25), 0.62, 0.055, 0.05, "wood_dark", 1, bands=((0.44, 0.09),), sides=7)
        beam(p, (x, y + 0.63, -0.34), (x, y + 0.66, 0.3), 0.085, 0.06, "wood", 1, sag=0.015)
        beam(p, (x, y + 0.25, -0.25), (x, y + 0.25, 0.3), 0.05, 0.08, "wood_dark", 2)
    for k in range(4):
        x = -0.27 + k * 0.18
        board(p, (x, y + 0.22, 0.33), (x + U(-0.008, 0.008), y + 1.24 + (0.05, 0.12, 0.10, 0.03)[k], 0.36), 0.165, 0.035, "wood", 1 + k % 2, roll=math.pi / 2)
    beam(p, (-0.36, y + 1.02, 0.30), (0.36, y + 1.03, 0.30), 0.05, 0.1, "wood_dark", 1)
    for k in range(3):
        z = -0.2 + k * 0.19
        board(p, (-0.37, y + 0.33, z), (0.37, y + 0.33, z + U(-0.01, 0.01)), 0.18, 0.04, "wood", 1 + k % 2)
    # Fleece: over the seat and down its front.
    cols = 6
    rows = [(0.29, 0.62), (0.24, 0.43), (0.02, 0.385), (-0.2, 0.385), (-0.33, 0.36), (-0.36, 0.2), (-0.35, 0.09)]
    grid = []
    for i, (z, yy) in enumerate(rows):
        half = (0.2, 0.27, 0.3, 0.29, 0.27, 0.22, 0.12)[i]
        grid.append([(half * (2.0 * j / cols - 1.0) + U(-0.02, 0.02), y + yy + U(-0.012, 0.018) + (0.02 if 0 < j < cols else -0.01), z + U(-0.015, 0.015)) for j in range(cols + 1)])
    for i in range(len(rows) - 1):
        for j in range(cols):
            p.face([grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j]], "fur", kit.rng.choice([0, 0, 1]), (0, 0.6, -1))
    return p.finish()


def rack():
    """A weapon rack: two adzed posts, two rails, spears and an axe, one
    spear fallen across the rest."""
    p = Piece("barrow_rack")
    for sx in (-1, 1):
        hall.log(p, (sx * 0.72, -0.02, 0.12), 1.5 + 0.06 * sx, 0.06, 0.05, "wood_dark", 1, bands=((1.2, 0.1),), sides=7)
        beam(p, (sx * 0.72, 0.03, -0.18), (sx * 0.72, 0.03, 0.26), 0.09, 0.07, "wood_dark", 2)
    for y in (0.36, 1.28):
        beam(p, (-0.86, y + 0.015, 0.05), (0.86, y - 0.01, 0.05), 0.06, 0.075, "wood_dark", 1, sag=0.012)
    for x, top, dx in ((-0.5, 1.95, 0.03), (-0.2, 2.06, -0.02), (0.44, 1.88, 0.04)):
        spear(p, (x, 0.0, -0.14), (x + dx, top, 0.02), "wood", kit.rng.choice([0, 1, 2]))
    axe(p, (0.12, 0.42, -0.06), (0.10, 1.38, -0.02), 1.15)
    spear(p, (0.72, 0.0, -0.24), (-0.02, 1.55, -0.07), "wood", 1)
    return p.finish()


def shield_wall():
    """The rail the shields hang on (the shields are fleet_shield models)."""
    p = Piece("barrow_shield_rail")
    beam(p, (-1.08, 1.92, 0.06), (1.05, 1.89, 0.06), 0.08, 0.1, "wood_dark", 1, sag=0.02)
    for x in (-0.66, 0.02, 0.67):
        kit.tube(p, [(x, 1.9, 0.02), (x, 1.93, -0.11)], [0.02, 0.016], "wood", 2, sides=5)
    spear(p, (0.98, 0.0, -0.18), (0.72, 1.62, 0.06), "wood", 1)
    return p.finish()


def grave():
    """A warrior's grave: a long low cairn edged with set stones, his sword
    standing at the head and his helmet on the earth."""
    p = Piece("barrow_grave")
    n = 12
    rings = []
    for k, y in ((1.0, 0.0), (0.82, 0.16), (0.5, 0.27), (0.18, 0.31)):
        rings.append([(math.cos(TAU * j / n) * 0.78 * k * U(0.93, 1.06), y * U(0.88, 1.1), math.sin(TAU * j / n) * 0.52 * k * U(0.92, 1.07)) for j in range(n)])
    kit.tones_by_normal(p, p.loft(rings, [("earth", 1)]), "earth", (1, 2, 3))
    for j in range(13):
        a = TAU * (j + U(-0.18, 0.18)) / 13
        s = U(0.75, 1.2)
        boulder(p, (math.cos(a) * 0.82, 0.05 * s, math.sin(a) * 0.58), (0.13 * s, 0.13 * s, 0.10 * s), kit.rng.choice([1, 1, 2]), moss=0.2)
    simplify(p, 0.3)
    sword(p, (-0.42, 0.2, 0.06), (-0.1, 1.0, 0.08), 0.66)
    # The helmet: a dome with a brow band and nasal.
    c = (0.2, 0.27, -0.1)
    hr = [[(c[0] + math.cos(TAU * j / 9) * r, c[1] + y + math.cos(TAU * j / 9) * 0.02, c[2] + math.sin(TAU * j / 9) * r * 1.12) for j in range(9)]
          for y, r in ((0.0, 0.125), (0.035, 0.128), (0.04, 0.118), (0.11, 0.095), (0.16, 0.05), (0.185, 0.012))]
    p.loft(hr, [("iron", 2), ("iron", 1), ("iron", 1), ("iron", 0), ("iron", 0)])
    board(p, (c[0], c[1] + 0.04, c[2] - 0.145), (c[0], c[1] - 0.05, c[2] - 0.15), 0.028, 0.012, "iron", 2, roll=math.pi / 2)
    return p.finish()


def fallen_stone():
    """A runestone that fell and broke in two across the ring-cross. Its cuts
    are dark, moss has taken the joint."""
    p = Piece("barrow_fallen_stone")

    def slab(outline, y0, thick, tip):
        # tip: (dx, dz) slopes of its top.
        m = len(outline)
        cx = sum(q[0] for q in outline) / m
        cz = sum(q[1] for q in outline) / m

        def top(x, z, k=1.0):
            return y0 + thick + tip[0] * (x - cx) + tip[1] * (z - cz)
        low = [(x * 1.0, -0.06, z) for x, z in outline]
        mid = [(x, top(x, z) - 0.05 + U(-0.012, 0.012), z) for x, z in outline]
        hi = [(cx + (x - cx) * 0.93, top(x, z) + U(-0.006, 0.006), cz + (z - cz) * 0.88) for x, z in outline]
        f = p.loft([low, mid, hi], [("rune", 2), ("rune", 1)])
        f[-1].material_index = p.mi("rune", 0)
        return top, (cx, cz)

    foot = [(-1.05, -0.36), (-0.6, -0.40), (-0.12, -0.38), (-0.02, -0.12), (-0.14, 0.1), (-0.04, 0.34), (-0.5, 0.42), (-1.02, 0.38), (-1.1, 0.02)]
    head = [(0.1, -0.33), (0.6, -0.33), (0.9, -0.22), (1.06, 0.0), (0.94, 0.24), (0.62, 0.36), (0.12, 0.37), (0.02, 0.14), (0.14, -0.08)]
    t1, _ = slab(foot, 0.04, 0.22, (-0.05, 0.05))
    t2, _ = slab(head, 0.0, 0.2, (-0.12, 0.1))

    def cut(top, a, b, w=0.02):
        a, b = Vector((a[0], 0, a[1])), Vector((b[0], 0, b[1]))
        s = (b - a).normalized().cross(Vector((0, 1, 0))) * w / 2
        q = [a - s, b - s * 0.7, b + s * 0.7, a + s]
        p.face([(v.x, top(v.x, v.z) + 0.007, v.z) for v in q], "dark", 1, (0, 1, 0))
    for k in range(7):   # a row of staves with side cuts
        x = -0.92 + k * 0.115
        cut(t1, (x, -0.27), (x + U(-0.01, 0.01), -0.08))
        if k % 3 != 2:
            cut(t1, (x, -0.24 + 0.05 * (k % 2)), (x + 0.055, -0.19 + 0.05 * (k % 2)), 0.017)
        if k % 2:
            cut(t1, (x, -0.11), (x + 0.05, -0.155), 0.017)
    for a, b in (((-0.95, 0.24), (-0.25, 0.22)), ((-0.95, 0.03), (-0.28, 0.02))):
        cut(t1, a, b, 0.015)
    # The ring-cross on the head piece.
    c = (0.55, 0.02)
    m = 10
    for j in range(m):
        a0, a1 = TAU * j / m, TAU * (j + 1) / m
        cut(t2, (c[0] + math.cos(a0) * 0.18, c[1] + math.sin(a0) * 0.18), (c[0] + math.cos(a1) * 0.18, c[1] + math.sin(a1) * 0.18), 0.022)
    cut(t2, (c[0] - 0.25, c[1] + 0.01), (c[0] + 0.25, c[1]), 0.022)
    cut(t2, (c[0], c[1] - 0.24), (c[0] + 0.01, c[1] + 0.24), 0.022)
    patch(p, (0.03, 0.0, -0.05), 0.2, 0.1, "moss", 1, 8, 1.3)
    patch(p, (-0.95, 0.0, 0.42), 0.24, 0.06, "earth", 2, 7, 0.6)
    patch(p, (0.85, 0.0, -0.36), 0.22, 0.05, "moss", 2, 7, 0.6)
    boulder(p, (0.2, 0.03, -0.46), (0.09, 0.07, 0.08), 2, sub=1)
    boulder(p, (-0.32, 0.03, -0.5), (0.06, 0.05, 0.06), 1, sub=1)
    for x, z, s in ((-1.12, -0.38, 1.1), (-1.2, -0.27, 0.75), (1.1, -0.28, 0.9)):
        toadstool(p, (x, 0.0, z), s, (U(-0.02, 0.02), -0.02), tone=2)
    return p.finish()


def ship():
    """The burial boat: a clinker hull whose strakes overlap, ribs and
    thwarts inside, stems curling up at both ends, on two baulks. The shields
    along it are fleet_shield models, set by MoundBuilder."""
    p = Piece("barrow_ship")
    L, stations, strakes = 4.3, 11, 4

    def hull(t, k):
        """Point on the outside at station t (0..1), strake seam k (0 the keel, 1 the gunwale)."""
        u = abs(t - 0.5) * 2.0
        full = (1.0 - u ** 2.3)
        half = 0.70 * full + 0.03
        keel = 0.20 + 0.34 * u ** 3
        sheer = 0.76 + 0.46 * u ** 2.6
        a = k * math.pi / 2
        return Vector(((t - 0.5) * L, keel + (sheer - keel) * (1 - math.cos(a)) ** 0.8, half * math.sin(a) ** 0.75))
    for sz in (-1, 1):
        for s in range(strakes):
            k0, k1 = s / strakes, (s + 1) / strakes
            tones = [kit.rng.choice([1, 2, 1, 2, 3]) for _ in range(4)]
            for i in range(stations - 1):
                a, b = i / (stations - 1), (i + 1) / (stations - 1)
                lap = Vector((0, 0, 0.022))
                q = [hull(a, k0) + lap * (s > 0), hull(b, k0) + lap * (s > 0), hull(b, k1), hull(a, k1)]
                pts = [(v.x, v.y - (0.025 if n_ < 2 and s > 0 else 0.0), v.z * sz) for n_, v in enumerate(q)]
                p.face(pts, "wood", tones[(i + s) // 3 % 4], (0, -0.35, sz))
                if s == 2:   # one lining face for two strakes
                    q = [hull(a, 0.25), hull(b, 0.25), hull(b, 1.0), hull(a, 1.0)]
                    p.face([(v.x, v.y + 0.02, (v.z - 0.03) * sz if v.z > 0.05 else v.z * sz * 0.4) for v in q], "wood_dark", 2, (0, 0.5, -sz))
        # The gunwale.
        pts = [hull(i / (stations - 1), 1.0) for i in range(stations)]
        for i in range(stations - 1):
            a, b = pts[i], pts[i + 1]
            for dy0, dz0, dy1, dz1, toward in ((0.03, 0.025, 0.03, -0.035, (0, 1, 0)), (-0.03, 0.025, 0.03, 0.025, (0, 0, sz)), (-0.03, -0.035, 0.03, -0.035, (0, 0, -sz))):
                p.face([(a.x, a.y + dy0, (a.z + dz0) * sz), (b.x, b.y + dy0, (b.z + dz0) * sz), (b.x, b.y + dy1, (b.z + dz1) * sz), (a.x, a.y + dy1, (a.z + dz1) * sz)], "wood_dark", 1, toward)
    # The floor of the boat.
    for i in range(1, stations - 2):
        a, b = hull(i / (stations - 1), 0.42), hull((i + 1) / (stations - 1), 0.42)
        p.face([(a.x, a.y, a.z), (b.x, b.y, b.z), (b.x, b.y, -b.z), (a.x, a.y, -a.z)], "wood", 2 + i % 2, (0, 1, 0))
    for t in (0.3, 0.52, 0.71):
        e = hull(t, 0.85)
        board(p, (e.x, e.y, -e.z + 0.02), (e.x + U(-0.03, 0.03), e.y, e.z - 0.02), 0.17, 0.035, "wood", 1)
    # Stems: up, out and curled back over.
    for sx in (-1, 1):
        path = [(sx * 1.55, 0.26), (sx * 1.95, 0.42), (sx * 2.18, 0.8), (sx * 2.3, 1.22), (sx * 2.32, 1.55), (sx * 2.22, 1.74), (sx * 2.06, 1.76), (sx * 1.99, 1.64)]
        if sx > 0:
            path = path[:5]   # this stem has broken off
        r = [0.06, 0.075, 0.075, 0.065, 0.055, 0.047, 0.04, 0.045]
        kit.tube(p, [(x, y, 0) for x, y in path], r[:len(path)], "wood_dark", 1, sides=6, plane=(0, 0, 1))
    for x in (-0.85, 0.9):
        hall.log(p, (x, 0, 0), 0.01, 0.01, 0.01) if False else beam(p, (x, 0.1, -0.62), (x + 0.04, 0.1, 0.62), 0.17, 0.22, "wood_dark", 2)
    # Shores against the hull.
    for x, z in ((-0.5, 1), (0.55, 1), (-0.45, -1), (0.6, -1)):
        kit.tube(p, [(x, 0.0, z * 0.8), (x, 0.5, z * 0.56)], 0.035, "wood_dark", 1, sides=5)
    return p.finish()


BUILDERS = {
    "barrow_barrel_a": barrel_a, "barrow_barrel_b": barrel_b, "barrow_sacks_a": sacks_a, "barrow_sacks_b": sacks_b,
    "barrow_crate_a": crate_a, "barrow_spears": spears, "barrow_rocks_a": rocks_a, "barrow_rocks_b": rocks_b,
    "barrow_urn_a": urn_a, "barrow_urn_b": urn_b, "barrow_coins": coins, "barrow_candles": candles,
    "barrow_mushrooms_a": mushrooms_a, "barrow_mushrooms_b": mushrooms_b, "barrow_log": log_, "barrow_chest": chest_,
    "barrow_hoard": hoard, "barrow_seat": seat, "barrow_rack": rack, "barrow_shield_rail": shield_wall,
    "barrow_grave": grave, "barrow_fallen_stone": fallen_stone, "barrow_ship": ship,
}
BIG = ["barrow_log", "barrow_hoard", "barrow_seat", "barrow_rack", "barrow_shield_rail", "barrow_grave", "barrow_fallen_stone", "barrow_ship"]


def build(names):
    out = {}
    for n in names:
        old = bpy.data.objects.get(n)
        if old:
            bpy.data.objects.remove(old)
        rng.seed(sum(ord(c) * (i + 7) for i, c in enumerate(n)))   # its own dice: one piece changed leaves the rest
        out[n] = BUILDERS[n]()
    return out


if __name__ == "__main__":
    only = []
    for a in args:
        if a.startswith("--only="):
            only = a.split("=", 1)[1].split(",")
    names = [n for n in BUILDERS if not only or n in only]
    built = build(names)
    if bpy.app.background or "--export" in args:
        out = os.path.join(palette.ROOT, "assets", "blender")
        for n, obj in built.items():
            palette.export(obj, os.path.join(out, n + ".glb"), rays=40, reach=0.4, ground=True)
    if "--blend" in args:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.path.dirname(__file__), "barrow_props.blend"))
