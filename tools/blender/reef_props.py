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
  reef_crag_a / _b / _c   a knot of tilted, split slabs to stand on the outer
        edge of a hole's own rock. Origin on the ground (sunk a little).
  reef_hang_a / _b        a cluster of hanging points for under the rim of a
        hole's rock. Origin at their top; they hang down 3 to 5 m.
ReefBuilder tints them rock or moss by which way a face looks, as it does
its own faces: model them in "stone" and "moss" only. The rest keep their
own colours:
  reef_wreck_a / _b       a wrecked longship WRECK_LONG (15 m) from stem to
        stern along x (+x the bow), its gunwale amidships at y 0, no wider
        than ReefPlan.BEAM allows (0.13 x the length each side): clinker
        planking with ragged gaps, ribs, thwarts; _a has a leaning mast with
        a torn sail, _b a stump and the mast fallen along the hull.
  reef_wreck_far          the same in a tenth of the triangles (ReefFar).
  reef_planks_a / _b      broken planks and a rib, washed up in a heap.
  reef_oars, reef_anchor  oars, one snapped; an iron anchor on its side.
  reef_tuft_a / _b        wind-bent grass (moss: tinted like the ground).
"""
import math
import os
import sys

import bpy
from mathutils import Vector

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


def slab(p, base, size, turn, lean=(0.0, 0.0), tilt=0.3, tones=(2, 1, 2, 1, 2), down=False, sides=6):
    """A split slab of rock: size (across, deep, high), stepped in where
    layers have broken away, its top a slanting break. `down`: it hangs."""
    bx, by, bz = base
    w, d, h = size
    out = []
    for j in range(sides):
        a = math.tau * (j + rng.uniform(-0.22, 0.22)) / sides
        x, z = math.cos(a), math.sin(a)
        k = 1.0 / max(abs(x), abs(z)) ** 0.7        # towards a box, not a cone
        out.append((x * k * w / 2 * rng.uniform(0.88, 1.08), z * k * d / 2 * rng.uniform(0.88, 1.08)))
    ca, sa = math.cos(turn), math.sin(turn)
    m = rng.uniform(0.25, 0.55)
    n = rng.uniform(m + 0.16, 0.86)
    if down:
        steps = [(0.0, 1.08), (m, 0.94), (m + 0.02, 0.8), (n, 0.62), (n + 0.02, 0.5), (1.0, 0.12)]
    else:
        steps = [(0.0, 1.06), (m, 0.98), (m + 0.015, 0.92), (n, 0.86), (n + 0.015, 0.8), (1.0, 0.7)]
    rings = []
    ox = oz = 0.0
    for i, (f, k) in enumerate(steps):
        if i in (2, 4):     # a layer slipped sideways
            a = rng.uniform(0, math.tau)
            ox += math.cos(a) * 0.09 * w
            oz += math.sin(a) * 0.09 * d
        ring = []
        for x, z in out:
            y = h * f
            if i:
                y += tilt * x * k * (0.5 if i < 5 else 1.0) * (1 if not down else 0.6) + rng.uniform(-0.02, 0.02) * h
            px, pz = x * k + ox, z * k + oz
            ring.append((bx + px * ca - pz * sa + lean[0] * f, by + (y if not down else -y), bz + px * sa + pz * ca + lean[1] * f))
        rings.append(ring)
    p.loft(rings, [("stone", t) for t in tones])


def crag(name, slabs, stones):
    p = Piece(name)
    for x, z, w, d, h, turn, lx, lz, tilt in slabs:
        slab(p, (x, -0.35, z), (w, d, h + 0.35), turn, (lx, lz), tilt, rng.choice([(2, 1, 2, 1, 2), (1, 2, 1, 2, 1), (2, 2, 1, 2, 1)]))
    for x, z, r in stones:
        boulder(p, (x, r * 0.15, z), r, rng.choice([1, 2]))
    return p.finish()


def hang(name, spots):
    p = Piece(name)
    for x, z, r, ln in spots:
        slab(p, (x, 0.5, z), (r * 2.0, r * 1.7, ln + 0.5), rng.uniform(0, 3), (rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3)), 0.35,
             (2, 3, 2, 3, 3), down=True, sides=5)
    return p.finish()


# ------------------------------------------------------------ the wrecks

WRECK_LONG = 15.0
STRAKES = 6


def timber(p, path, sizes, key="wood_dark", tones=(2,), across=(0, 0, 1)):
    """A squared timber along `path` (Godot points), sizes [(across, deep)]."""
    pts = [Vector(q) for q in path]
    sd = Vector(across).normalized()
    rings = []
    for i, q in enumerate(pts):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        u = sd - t * sd.dot(t)
        u = u.normalized() if u.length > 0.05 else hall.frame_of(t)[0]
        v = t.cross(u).normalized()
        w, d = sizes[min(i, len(sizes) - 1)]
        rings.append([tuple(q + u * a * w / 2 + v * b * d / 2) for a, b in ((1, 1), (1, -1), (-1, -1), (-1, 1))])
    return p.loft(rings, [(key, tones[i % len(tones)]) for i in range(len(rings) - 1)])


def section(t):
    """(half beam, depth, rise of the gunwale) t of the way from stern to bow."""
    s = max(math.sin(math.pi * t), 0.0)
    return s ** 0.8 * WRECK_LONG * 0.122 + 0.05, WRECK_LONG * (0.03 + 0.055 * s), abs(t - 0.5) ** 3 * 8.0 * WRECK_LONG * 0.11


def skin_at(t, k, side, off=0.0):
    """A point of the planking: strake edge k (0 the gunwale, STRAKES the
    keel) at t, `off` outward."""
    w, d, rise = section(t)
    th = math.pi / 2 * min(max(k / STRAKES, 0.0), 1.0)
    z, y = max(math.cos(th), 0.0) ** 0.7 * w, -d * math.sin(th) ** 1.2
    nz, ny = math.cos(th), -math.sin(th)
    return ((t - 0.5) * WRECK_LONG, rise + y + ny * off, side * (z + nz * off))


def strake(p, k, side, t0, t1, tone, step, detail=True):
    """One plank run of strake k from t0 to t1, its broken ends ragged."""
    n = max(1, round((t1 - t0) / step))
    cut0 = rng.uniform(-0.015, 0.02) if t0 > 0.03 else 0.0
    cut1 = rng.uniform(-0.02, 0.015) if t1 < 0.97 else 0.0
    lap = 0.05 if detail else 0.0
    rows = []
    for i in range(n + 1):
        t = t0 + (t1 - t0) * i / n
        a = min(max(t + (cut0 if i == 0 else cut1 if i == n else 0.0), 0.0), 1.0)
        b = min(max(t - (cut0 if i == 0 else cut1 if i == n else 0.0), 0.0), 1.0)
        rows.append((skin_at(a, k, side), skin_at(b, k + 1, side, lap), skin_at(b, k + 1, side, -0.01),
                     skin_at(a, k, side, -0.045), skin_at(b, k + 1, side, -0.045)))
    th = math.pi / 2 * (k + 0.5) / STRAKES
    out = (0, -math.sin(th), side * math.cos(th))
    for a, b in zip(rows, rows[1:]):
        p.face([a[0], b[0], b[1], a[1]], "wood" if k < 2 else "wood_dark", tone, out)
        p.face([a[3], b[3], b[4], a[4]], "wood_dark", 2 if (k + tone) % 2 else 1, tuple(-v for v in out))
        if detail:
            p.face([a[1], b[1], b[2], a[2]], "wood_dark", 3, (0, -1, 0))
            if k == 0:
                p.face([a[0], b[0], b[3], a[3]], "wood", 1, (0, 1, 0))
    if detail:      # pale splintered ends
        for r, sx in ((rows[0], -1), (rows[-1], 1)):
            p.face([r[0], r[1], r[4], r[3]], "wood", 0, (sx, 0, 0))


def rib(p, t, reach_a, reach_b):
    """A frame inside the planking, broken off where its reach (strakes left
    from the keel up) ends."""
    for side, reach in ((1, reach_a), (-1, reach_b)):
        ks = [STRAKES, STRAKES - 1.4, STRAKES - 3.0, STRAKES - 4.6, STRAKES - 6.4]
        path = []
        for k in ks:
            k = max(k, STRAKES - reach)
            q = skin_at(t, max(k, 0.0), side, -0.11)
            if k < 0:
                q = (q[0], q[1] - k * 0.2, q[2])
            path.append(q)
            if k == STRAKES - reach:
                break
        if len(path) > 1:
            timber(p, path, [(0.13, 0.17), (0.13, 0.15), (0.12, 0.13), (0.11, 0.12)], "wood_dark", (1, 2), across=(1, 0, 0))


def disc(p, centre, r, normal, keys):
    """A round shield hung on the side: a shallow cone, a rim and a boss."""
    n = Vector(normal).normalized()
    u, v = hall.frame_of(n)
    c = Vector(centre)
    turn = rng.uniform(0, 1)
    ring = [c + (u * math.cos(turn + math.tau * j / 8) + v * math.sin(turn + math.tau * j / 8)) * r for j in range(8)]
    tip = c + n * 0.07
    for j in range(8):
        a, b = ring[j], ring[(j + 1) % 8]
        ia, ib = c + (a - c) * 0.88 + n * 0.02, c + (b - c) * 0.88 + n * 0.02
        key, tone = keys[j % len(keys)]
        p.face([tuple(tip), tuple(ia), tuple(ib)], key, tone, tuple(n))
        p.face([tuple(ia), tuple(a), tuple(b), tuple(ib)], "wood_dark", 3, tuple(n))
    p.face([tuple(q) for q in ring], "wood_dark", 2, tuple(-n))


def sail(p, a, b, long, nx, ny, torn, belly=0.5):
    """A torn striped sail hung from yard points a to b: each strip of cloth
    ends where it ripped; `torn`: the share of its length lost at worst."""
    a, b = Vector(a), Vector(b)
    ln = [long * (1.0 - torn * rng.random() ** 1.5) for _ in range(nx + 1)]
    grid = []
    for i in range(nx + 1):
        col = []
        for j in range(ny + 1):
            f, g = i / nx, j / ny
            q = a.lerp(b, f)
            q = q + Vector((math.sin(g * 2.4) * belly * (0.6 + 0.4 * math.sin(f * math.pi)) + rng.uniform(-0.04, 0.04), -ln[i] * g, rng.uniform(-0.05, 0.05)))
            col.append(tuple(q))
        grid.append(col)
    for i in range(nx):
        for j in range(ny):
            if (j >= ny - 2 and rng.random() < 0.3 * torn) or (0 < i < nx - 1 and j == 1 and rng.random() < 0.12):
                continue
            q = [grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]]
            if j == ny - 1 and i % 2:       # a rag's point
                q = [q[0], q[1], q[2]]
            key, tone = ("cloth", 2) if i % 2 else ("paint_cream", 3)
            p.face(q, key, tone, (1, 0, 0))
            p.face(q, key, min(3, tone + 1), (-1, 0, 0))


def splinter(p, at, r, up, key="wood"):
    """The jagged break of a mast: three slivers."""
    d = Vector(up).normalized()
    u, v = hall.frame_of(d)
    c = Vector(at)
    for k in range(3):
        a = math.tau * k / 3 + 0.4
        o = c + (u * math.cos(a) + v * math.sin(a)) * r * 0.5
        timber(p, [tuple(o - d * 0.1), tuple(o + d * rng.uniform(0.25, 0.6))], [(r * 0.8, r * 0.8), (0.02, 0.02)], key, (0,))


def wreck(name, runs, ribs, mast_up, seed):
    """runs: {side: [per strake [(t0, t1), ...]]}; ribs [(t, reach +z, reach -z)]."""
    rng.seed(seed)
    p = Piece(name)
    for side, strakes in runs.items():
        for k, parts in enumerate(strakes):
            for t0, t1 in parts:
                strake(p, k, side, t0, t1, 1 + (k + (side > 0)) % 2, 0.1)
    for t, a, b in ribs:
        rib(p, t, a, b)
    # The keel and the stem in one curve; the sternpost snapped off short.
    keel = [skin_at(t, STRAKES, 1, 0.08) for t in (0.0, 0.12, 0.28, 0.5, 0.72, 0.88, 0.97)]
    keel = [(x, y, 0.0) for x, y, _ in keel]
    x, y = WRECK_LONG / 2, section(1.0)[2]
    up = WRECK_LONG * 0.2
    stem = [(x + 0.35, y + 0.35, 0), (x + 0.95, y + up * 0.5, 0), (x + 1.05, y + up * 0.85, 0), (x + 0.75, y + up * 1.1, 0), (x + 0.3, y + up * 1.12, 0),
            (x + 0.12, y + up * 0.94, 0), (x + 0.38, y + up * 0.85, 0)]
    timber(p, keel + stem, [(0.2, 0.26)] * 7 + [(0.2, 0.28), (0.19, 0.27), (0.18, 0.25), (0.16, 0.22), (0.14, 0.18), (0.12, 0.14), (0.08, 0.08)], "wood_dark", (2, 2, 3))
    y0 = section(0.0)[2]
    timber(p, [(-x, y0 - 0.45, 0), (-x - 0.4, y0 + 0.35, 0), (-x - 0.55, y0 + 1.0, 0.03)], [(0.18, 0.26), (0.17, 0.24), (0.14, 0.18)], "wood_dark", (2, 3))
    splinter(p, (-x - 0.55, y0 + 1.0, 0.03), 0.09, (-0.1, 1, 0))
    # Thwarts: one gone, one down at an end.
    for t, drop in ((0.24, 0.0), (0.38, 0.45), (0.62, 0.0), (0.74, 0.0)):
        w, d, rise = section(t)
        xx = (t - 0.5) * WRECK_LONG
        timber(p, [(xx, rise - 0.3 - drop, -w * 0.9), (xx + 0.05, rise - 0.33, 0.0), (xx, rise - 0.3, w * 0.9)], [(0.24, 0.09)], "wood", (2, 1), across=(1, 0, 0))
    # A few floorboards left along the bottom.
    for zz, t0, t1 in ((0.3, 0.52, 0.8), (-0.05, 0.42, 0.7), (-0.42, 0.55, 0.84)):
        q = [(tt, section(tt)) for tt in (t0, (t0 + t1) / 2, t1)]
        timber(p, [((tt - 0.5) * WRECK_LONG, r - d * 0.72, zz) for tt, (w, d, r) in q], [(0.28, 0.05)], "wood", (2, 1), across=(0, 0, 1))
    foot = Vector((-0.7, -1.0, 0.0))
    if mast_up:
        head = foot + Vector((0.8, 6.5, 0.45))
        hall.beam(p, tuple(foot), tuple(head), 0.26, 0.26, "wood", 2, rings=4, wobble=0.03)
        splinter(p, tuple(head), 0.11, tuple(head - foot))
        ya, yb = head + Vector((0.12, -1.25, -1.8)), head + Vector((0.12, -0.55, 1.5))
        hall.beam(p, tuple(ya), tuple(yb), 0.13, 0.13, "wood", 1, rings=3, wobble=0.03)
        sail(p, ya.lerp(yb, 0.04) + Vector((0.05, -0.05, 0)), ya.lerp(yb, 0.86) + Vector((0.05, -0.05, 0)), 3.5, 6, 5, 0.6)
        # A stay gone slack to the gunwale.
        end = Vector(skin_at(0.82, 0, 1))
        mid = head.lerp(end, 0.55) + Vector((0, -0.5, 0))
        timber(p, [tuple(head), tuple(mid), tuple(end)], [(0.035, 0.035)], "bone", (3,))
    else:
        top = foot + Vector((0.12, 2.3, 0.1))
        hall.beam(p, tuple(foot), tuple(top), 0.28, 0.28, "wood", 2, rings=3, wobble=0.02)
        splinter(p, tuple(top), 0.12, tuple(top - foot))
        a, b = Vector((1.5, 0.05, 0.9)), Vector((-7.4, 1.35, -0.55))
        hall.beam(p, tuple(a), tuple(b), 0.24, 0.24, "wood", 2, rings=4, wobble=0.04)
        splinter(p, tuple(a), 0.1, tuple(a - b))
        ya, yb = Vector((-4.6, 1.15, -1.9)), Vector((-3.6, 0.95, 1.9))
        hall.beam(p, tuple(ya), tuple(yb), 0.13, 0.13, "wood", 1, rings=3, wobble=0.03)
        # What is left of the sail hangs over the side from it.
        sail(p, Vector((-3.65, 0.9, 1.92)), Vector((-1.5, 0.35, 2.02)), 1.9, 4, 3, 0.5, belly=0.0)
    # Shields still on the gunwale that faces up.
    paint = [[("paint_red", 3), ("paint_cream", 3)], [("paint_cream", 3)], [("paint_blue", 3), ("paint_blue", 3), ("paint_cream", 3), ("paint_cream", 3)]]
    for i, t in enumerate((0.6, 0.68, 0.83)):
        x_, y_, z_ = skin_at(t, 0.45, 1, 0.1)
        disc(p, (x_, y_ + 0.08, z_), 0.42, (0.0, 0.12, 1.0), paint[i])
    return p.finish()


def far_wreck():
    p = Piece("reef_wreck_far")
    rng.seed(9)
    for side, strakes in {1: [(0.25, 1.0), (0.3, 1.0), (0.05, 1.0)], -1: [(0.45, 1.0), (0.12, 0.95), (0.0, 1.0)]}.items():
        for j, (t0, t1) in enumerate(strakes):
            n = 5
            for i in range(n):
                a, b = t0 + (t1 - t0) * i / n, t0 + (t1 - t0) * (i + 1) / n
                q = [skin_at(a, j * 2, side), skin_at(b, j * 2, side), skin_at(b, j * 2 + 2, side), skin_at(a, j * 2 + 2, side)]
                th = math.pi / 2 * (j + 0.5) / 3
                p.face(q, "wood" if j == 0 else "wood_dark", 1 + j % 2, (0, -math.sin(th), side * math.cos(th)))
                p.face(q, "wood_dark", 2, (0, math.sin(th), -side * math.cos(th)))
    for t in (0.12, 0.24):
        for side in (1, -1):
            timber(p, [skin_at(t, 6, side), skin_at(t, 3, side), skin_at(t, 0, side)], [(0.16, 0.16)], "wood_dark", (2,), across=(1, 0, 0))
    x, y = WRECK_LONG / 2, section(1.0)[2]
    timber(p, [(x - 0.3, y - 0.4, 0), (x + 0.9, y + 1.4, 0), (x + 0.95, y + 2.6, 0), (x + 0.3, y + 3.3, 0), (x - 0.1, y + 2.9, 0)], [(0.3, 0.34), (0.28, 0.3), (0.24, 0.28), (0.2, 0.24), (0.1, 0.1)],
           "wood_dark", (2,))
    foot, head = Vector((-0.7, -1.0, 0.0)), Vector((0.1, 5.5, 0.45))
    timber(p, [tuple(foot), tuple(head)], [(0.3, 0.3), (0.2, 0.2)], "wood", (2,))
    ya, yb = head + Vector((0.12, -1.25, -1.8)), head + Vector((0.12, -0.55, 1.5))
    timber(p, [tuple(ya), tuple(yb)], [(0.16, 0.16)], "wood", (1,), across=(0, 1, 0))
    sail(p, ya, ya.lerp(yb, 0.85), 3.3, 4, 2, 0.6)
    return p.finish()


# ------------------------------------------------------------ left lying about

def plank(p, a, b, w, tone, key="wood"):
    """A broken plank from a to b lying flat: worn edges, a sawn end and a split one."""
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    s = d.cross(Vector((0, 1, 0))).normalized()
    up = s.cross(d)
    th = 0.045
    long = (b - a).length
    rows = [(0.0, w * 0.96), (long * 0.5, w * rng.uniform(0.95, 1.05)), (long * 0.86, w * 0.94)]
    rings = [[tuple(a + d * t + s * x * ww / 2 + up * y) for x, y in ((1, th), (1, 0), (-1, 0), (-1, th))] for t, ww in rows]
    p.loft(rings, [(key, tone), (key, tone)])
    # The split end: two tongues.
    for x0, x1, more in ((-0.48, -0.02, rng.uniform(0.06, 0.14)), (0.02, 0.46, rng.uniform(0.1, 0.22))):
        t = rows[-1][0]
        r0 = [tuple(a + d * (t - 0.01) + s * x * w + up * y) for x, y in ((x1, th), (x1, 0.004), (x0, 0.004), (x0, th))]
        xm = (x0 + x1) / 2
        r1 = [tuple(a + d * (t + long * more + 0.05) + s * (xm + (x - xm) * 0.25) * w + up * y) for x, y in ((x1, th * 0.7), (x1, 0.01), (x0, 0.01), (x0, th * 0.7))]
        p.loft([r0, r1], [(key, max(0, tone - 1))])


def planks(name, seed, layout):
    rng.seed(seed)
    p = Piece(name)
    for a, b, w, tone, key in layout:
        plank(p, a, b, w, tone, key)
    timber(p, [(-0.5, 0.04, 0.55), (-0.1, 0.1, 0.72), (0.3, 0.26, 0.74), (0.62, 0.52, 0.66)], [(0.1, 0.12), (0.1, 0.12), (0.09, 0.1), (0.07, 0.08)], "wood_dark", (1, 2))
    return p.finish()


def oars():
    rng.seed(77)
    p = Piece("reef_oars")
    for a, b, whole in (((-1.5, 0.05, -0.2), (1.4, 0.09, 0.15), True), ((-1.1, 0.12, 0.4), (0.7, 0.13, -0.35), False)):
        va, vb = Vector(a), Vector(b)
        d = (vb - va).normalized()
        timber(p, [a, tuple(va.lerp(vb, 0.5)), b], [(0.07, 0.07), (0.075, 0.075), (0.06, 0.06)], "wood", (1, 2))
        if whole:
            timber(p, [tuple(vb - d * 0.1), tuple(vb + d * 0.25), tuple(vb + d * 0.75), tuple(vb + d * 0.86)], [(0.08, 0.05), (0.2, 0.035), (0.2, 0.03), (0.12, 0.025)], "wood", (1, 2, 1),
                   across=tuple(d.cross(Vector((0, 1, 0)))))
        else:
            splinter(p, b, 0.04, tuple(d))
    return p.finish()


def anchor():
    rng.seed(78)
    p = Piece("reef_anchor")
    timber(p, [(-0.85, 0.42, 0.0), (0.0, 0.25, 0.0), (0.75, 0.06, 0.0)], [(0.07, 0.09), (0.08, 0.1), (0.1, 0.12)], "iron", (2, 1))
    for s in (1, -1):
        timber(p, [(0.75, 0.08, 0.0), (0.66, 0.1 + 0.03 * s, s * 0.32), (0.4, 0.14 + 0.05 * s, s * 0.56)], [(0.1, 0.1), (0.09, 0.09), (0.05, 0.05)], "iron", (1, 2), across=(0, 1, 0))
        q = Vector((0.4, 0.14 + 0.05 * s, s * 0.56))
        p.face([tuple(q + Vector((-0.1, 0, s * 0.05))), tuple(q + Vector((0.14, 0.05, s * -0.02))), tuple(q + Vector((0.12, -0.07, s * 0.02)))], "iron", 1, (0, 0, s))
        p.face([tuple(q + Vector((-0.1, 0, s * 0.05))), tuple(q + Vector((0.14, 0.05, s * -0.02))), tuple(q + Vector((0.12, -0.07, s * 0.02)))], "iron", 3, (0, 0, -s))
    # The wooden stock near its ring.
    timber(p, [(-0.7, 0.4, -0.5), (-0.68, 0.4, 0.0), (-0.7, 0.36, 0.5)], [(0.07, 0.07), (0.12, 0.12), (0.07, 0.07)], "wood_dark", (1, 2), across=(1, 0, 0))
    ring = [(-0.93 + math.cos(math.tau * k / 7) * 0.12, 0.44 + math.sin(math.tau * k / 7) * 0.12, 0.0) for k in range(8)]
    timber(p, ring, [(0.035, 0.035)], "iron", (2,))
    return p.finish()


def tuft(name, seed, blades, spread, high):
    """Grass bent one way by the wind: thin two-sided blades in a clump."""
    rng.seed(seed)
    p = Piece(name)
    for i in range(blades):
        a = rng.uniform(0, math.tau)
        r = spread * rng.random() ** 0.8
        x, z = math.cos(a) * r, math.sin(a) * r
        h = high * rng.uniform(0.55, 1.1) * (1.0 - 0.45 * r / spread)
        w = 0.022 * rng.uniform(0.8, 1.4)
        f = rng.uniform(0, math.pi)
        sx, sz = math.cos(f) * w, math.sin(f) * w
        tip = (x * 1.6 + h * rng.uniform(0.25, 0.6), h, z * 1.6 + h * rng.uniform(-0.1, 0.2))
        tone = rng.choice([1, 2, 2, 3])
        for sg in (1, -1):
            p.face([(x - sx, -0.05, z - sz), (x + sx, -0.05, z + sz), tip], "moss", tone, (-math.sin(f) * sg, 0.0, math.cos(f) * sg))
    return p.finish()


def full(*gaps):
    """A strake's runs: the whole length less the given gaps."""
    out, t = [], 0.0
    for a, b in gaps:
        if a > t:
            out.append((t, a))
        t = b
    if t < 1.0:
        out.append((t, 1.0))
    return out


WRECK_A = {1: [full((0.0, 0.34)), full((0.0, 0.3)), full((0.08, 0.36)), full((0.13, 0.27)), full((0.16, 0.24)), full()],
           -1: [full((0.0, 0.42), (0.56, 0.7)), full((0.0, 0.38), (0.52, 0.72)), full((0.04, 0.3), (0.5, 0.66)), full((0.1, 0.26), (0.54, 0.62)), full((0.12, 0.2)), full()]}
WRECK_B = {1: [full((0.0, 0.18), (0.36, 0.55)), full((0.0, 0.12), (0.33, 0.58)), full((0.38, 0.6)), full((0.42, 0.56)), full(), full()],
           -1: [full((0.0, 0.3), (0.78, 0.9)), full((0.0, 0.26), (0.74, 0.92)), full((0.05, 0.2), (0.76, 0.86)), full((0.1, 0.16)), full(), full()]}
RIBS_A = [(0.1, 4.2, 5.0), (0.18, 6.3, 4.0), (0.26, 6.6, 6.2), (0.34, 5.0, 6.4), (0.44, 6.0, 6.2), (0.54, 6.0, 4.4), (0.64, 6.0, 6.5), (0.74, 6.0, 6.0), (0.86, 6.0, 6.0)]
RIBS_B = [(0.08, 5.6, 6.0), (0.17, 6.2, 6.4), (0.27, 6.0, 5.0), (0.37, 6.4, 6.0), (0.46, 4.2, 6.0), (0.55, 6.5, 6.0), (0.66, 6.0, 6.0), (0.78, 6.0, 5.2), (0.87, 6.0, 6.5)]


BUILDERS = {
    "reef_rock_a": lambda: island("reef_rock_a", 7.0, 8, 5, [(0.0, 0.05, 0.3, 0.42), (0.3, -0.2, 0.16, 0.2)], top_a),
    "reef_rock_b": lambda: island("reef_rock_b", 9.0, 9, 8, [(-0.1, 0.0, 0.26, 0.4), (0.28, 0.22, 0.18, 0.27), (-0.3, -0.24, 0.13, 0.16)], top_b),
    "reef_rock_c": lambda: island("reef_rock_c", 8.0, 8, 12, [(0.08, -0.05, 0.32, 0.44), (-0.3, 0.2, 0.15, 0.22)], top_c),
    "reef_crag_a": lambda: crag("reef_crag_a", [(0.0, 0.0, 1.25, 0.8, 1.9, 0.4, 0.35, 0.1, 0.35), (0.85, 0.35, 0.9, 0.65, 1.1, 0.9, 0.3, 0.15, 0.4),
                                                (-0.75, 0.3, 0.8, 0.6, 0.75, 0.1, -0.05, 0.1, 0.3)], [(0.45, -0.5, 0.32), (-0.45, -0.45, 0.2)]),
    "reef_crag_b": lambda: crag("reef_crag_b", [(0.0, 0.0, 0.9, 0.7, 2.6, 1.1, -0.3, 0.25, -0.4), (0.55, -0.45, 1.0, 0.6, 1.6, 1.3, -0.25, 0.2, -0.4),
                                                (-0.45, 0.7, 0.8, 0.7, 0.9, 0.7, -0.2, 0.1, -0.3), (1.1, 0.35, 0.6, 0.5, 0.5, 0.2, 0.0, 0.0, 0.2)], [(-0.8, -0.3, 0.26), (0.5, 0.75, 0.2)]),
    "reef_crag_c": lambda: crag("reef_crag_c", [(0.0, 0.0, 1.7, 1.1, 0.85, 0.2, 0.15, 0.0, 0.22), (0.3, 0.15, 1.1, 0.8, 1.35, 0.5, 0.2, 0.05, 0.25)],
                                                [(-0.85, 0.4, 0.3), (0.75, -0.6, 0.24)]),
    "reef_hang_a": lambda: hang("reef_hang_a", [(0.0, 0.0, 0.8, 4.6), (1.0, 0.4, 0.5, 2.6), (-0.8, 0.5, 0.42, 2.0)]),
    "reef_hang_b": lambda: hang("reef_hang_b", [(0.0, 0.0, 0.65, 3.2), (-0.9, -0.3, 0.55, 4.0), (0.7, -0.6, 0.36, 1.8), (0.4, 0.8, 0.3, 1.5)]),
    "reef_wreck_a": lambda: wreck("reef_wreck_a", WRECK_A, RIBS_A, True, 41),
    "reef_wreck_b": lambda: wreck("reef_wreck_b", WRECK_B, RIBS_B, False, 42),
    "reef_wreck_far": far_wreck,
    "reef_planks_a": lambda: planks("reef_planks_a", 71, [((-0.9, 0.02, 0.1), (0.8, 0.03, -0.25), 0.22, 1, "wood"), ((-0.5, 0.05, -0.45), (0.75, 0.1, 0.35), 0.2, 2, "wood"),
                                                          ((-0.75, 0.02, 0.42), (0.3, 0.03, 0.3), 0.18, 1, "wood_dark")]),
    "reef_planks_b": lambda: planks("reef_planks_b", 72, [((0.1, 0.02, -0.75), (-0.15, 0.03, 0.8), 0.24, 2, "wood"), ((-0.7, 0.06, 0.1), (0.85, 0.08, 0.0), 0.2, 1, "wood")]),
    "reef_oars": oars,
    "reef_anchor": anchor,
    "reef_tuft_a": lambda: tuft("reef_tuft_a", 81, 16, 0.12, 0.34),
    "reef_tuft_b": lambda: tuft("reef_tuft_b", 82, 26, 0.3, 0.24),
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
    built = {}
    for n in names:
        if not n.startswith("reef_rock"):
            rng.seed(n)     # each its own seed: making one again never changes another
        built[n] = BUILDERS[n]()
    if bpy.app.background or "--export" in args:
        out = os.path.join(palette.ROOT, "assets", "blender")
        for n, obj in built.items():
            palette.export(obj, os.path.join(out, n + ".glb"), rays=32, reach=1.2, ground=n.startswith("reef_crag"))
    if "--blend" in args:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.path.dirname(__file__), "reef_props.blend"))
