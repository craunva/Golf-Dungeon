"""What stands far off in chapter 2's fleet (palette low-poly): the other
ships under sail and Golfhalla on its own floating mountain. Nobody comes
near them, so few triangles and big shapes.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/fleet_far.py -- [--only=name,name]

Writes into assets/blender/:
  fleet_far_a .. _c   a longship under sail, 12 m from stem to stern along z
        (bow to -z), its gunwale amidships at y 0.5; the sails striped red,
        blue, or plain wool. FleetCourse._far_ship scales it 2.2 to 3.2.
  fleet_golfhalla     the stronghold at the end of the bridge: origin the
        threshold of its gate (the bridge comes in from +z), about 330 m
        across: a curtain wall between round towers, the gate, the great
        hall with its stacked roofs of gold shields, lesser halls, all on a
        mountain that floats like the reef's rocks.
"""
import math
import os
import sys

import bpy  # noqa: F401
from mathutils import Vector

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece  # noqa: E402

rng = hall.rng
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def bar(p, path, sizes, key, tones, across=(1, 0, 0)):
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


def ship(name, stripes):
    p = Piece(name)
    n = 8
    L = 12.0

    def ring(i):
        t = i / n
        s = math.sin(math.pi * t) ** 0.75 if 0 < i < n else 0.0
        w = s * 1.45 + 0.06
        d = 0.35 + s * 0.85
        rise = abs(2 * t - 1) ** 3 * 1.1 + 0.5
        z = (t - 0.5) * L
        return [(w, rise, z), (w * 0.93, rise - d * 0.4, z), (w * 0.55, rise - d * 0.85, z), (0.0, rise - d, z)]
    rs = [ring(i) for i in range(n + 1)]
    for i in range(n):
        for sx in (1, -1):
            for k in range(3):
                q = [rs[i][k], rs[i + 1][k], rs[i + 1][k + 1], rs[i][k + 1]]
                p.face([(sx * x, y, z) for x, y, z in q], "wood" if k == 0 else "wood_dark", 2 if k == 0 else 1 + k % 2, (sx * (1.0 - k * 0.3), -0.35 * k, 0))
        # The deck, a little under the gunwale, both ways seen.
        a, b = rs[i][0], rs[i + 1][0]
        p.face([(a[0], a[1] - 0.12, a[2]), (b[0], b[1] - 0.12, b[2]), (-b[0], b[1] - 0.12, b[2]), (-a[0], a[1] - 0.12, a[2])], "wood", 1, (0, 1, 0))
    # Stem and stern: up in a curve, the bow's with a beast's head.
    bar(p, [(0, 1.0, -5.8), (0, 2.1, -6.75), (0, 3.2, -6.95), (0, 3.75, -6.7)], [(0.26, 0.34), (0.24, 0.32), (0.22, 0.3), (0.2, 0.3)], "wood_dark", (2, 1))
    bar(p, [(0, 3.7, -6.55), (0, 3.85, -7.0), (0, 3.7, -7.6)], [(0.34, 0.42), (0.34, 0.4), (0.12, 0.14)], "wood_dark", (1, 2))
    bar(p, [(0, 1.0, 5.8), (0, 2.0, 6.6), (0, 2.9, 6.6), (0, 3.2, 6.1), (0, 2.9, 5.85)], [(0.24, 0.32), (0.22, 0.28), (0.18, 0.24), (0.14, 0.18), (0.08, 0.08)], "wood_dark", (2, 1))
    # Shields along the side.
    for sx in (1, -1):
        for k in range(6):
            z = -2.6 + k * 1.05
            i = (z / L + 0.5) * n
            f = i - int(i)
            a, b = rs[int(i)][0], rs[min(n, int(i) + 1)][0]
            x, y = a[0] + (b[0] - a[0]) * f + 0.05, a[1] + (b[1] - a[1]) * f - 0.12
            key, tone = [stripes[0], ("paint_cream", 2)][k % 2]
            p.face([(sx * x, y + math.sin(math.tau * (j + 0.5) / 6) * 0.38, z + math.cos(math.tau * (j + 0.5) / 6) * 0.38) for j in range(6)], key, tone, (sx, 0, 0))
    # Mast, yard and the sail full of wind, striped down its cloths.
    bar(p, [(0, 0.2, -0.3), (0, 7.6, -0.2)], [(0.24, 0.24), (0.13, 0.13)], "wood", (2,))
    bar(p, [(-2.9, 6.7, -0.32), (0, 6.8, -0.34), (2.9, 6.72, -0.32)], [(0.12, 0.12), (0.17, 0.17), (0.12, 0.12)], "wood", (1,), across=(0, 1, 0))
    nx, ny = 8, 4
    g = []
    for i in range(nx + 1):
        f = i / nx
        col = []
        for j in range(ny + 1):
            h = j / ny
            belly = math.sin(math.pi * min(1.0, h * 0.85 + 0.05)) * (0.55 + 0.45 * math.sin(math.pi * f)) * 1.15
            foot = 0.25 * math.sin(math.pi * f) if j == ny else 0.0      # the foot is cut in an arch
            col.append(((f - 0.5) * (5.4 - 0.5 * h), 6.65 - 4.3 * h + foot, -0.45 - belly))
        g.append(col)
    for i in range(nx):
        for j in range(ny):
            key, tone = stripes[i % 2]
            q = [g[i][j], g[i + 1][j], g[i + 1][j + 1], g[i][j + 1]]
            p.face(q, key, tone, (0, 0, -1))
            p.face(q, key, min(3, tone + 1), (0, 0, 1))
    return p.finish()


# ------------------------------------------------------------ Golfhalla

def ringed(p, cx, cz, prof, sides, turn=0.0, cap=None):
    rings = [[(cx + math.cos(turn + math.tau * j / sides) * r, y, cz + math.sin(turn + math.tau * j / sides) * r) for j in range(sides)] for y, r, _, _ in prof]
    p.loft(rings, [(k, t) for _, _, k, t in prof[:-1]], caps=False)
    if cap:
        p.face(rings[-1], cap[0], cap[1], (0, 1, 0))


def tower(p, x, z, r, h, foot=-26.0, sides=10):
    ringed(p, x, z, [(foot, r * 1.18, "stone", 3), (4.0, r * 1.02, "stone", 2), (h * 0.62, r * 0.96, "stone", 1), (h * 0.66, r * 1.14, "wood_dark", 2), (h * 0.86, r * 1.16, "wood_dark", 3),
                     (h * 0.87, r * 1.42, "wood", 2), (h * 1.14, r * 0.8, "wood", 3), (h * 1.42, 0.3, "wood", 3)], sides, rng.uniform(0, 1))


def gable(p, cx, y, cz, wide, long, wall, roof, key="wood", tone=2, over=0.12, sag=0.05, axis="x", curve=0.86):
    """A long hall: board walls, a steep roof with a sagging ridge and a
    curve in its slopes. Its length runs along `axis`."""
    def P(u, h, v):
        return (cx + u, y + h, cz + v) if axis == "x" else (cx + v, y + h, cz + u)
    hl, hw = long / 2, wide / 2
    c = [P(-hl, 0, hw), P(hl, 0, hw), P(hl, 0, -hw), P(-hl, 0, -hw)]
    t = [P(-hl, wall, hw), P(hl, wall, hw), P(hl, wall, -hw), P(-hl, wall, -hw)]
    mid = Vector(P(0, 0, 0))
    for i in range(4):
        j = (i + 1) % 4
        m = (Vector(c[i]) + Vector(c[j])) / 2 - mid
        p.face([c[i], c[j], t[j], t[i]], "wood_dark", 2 if i % 2 == 0 else 1, tuple(m))
    n = 6
    hl2, hw2 = hl * (1 + over * 0.5), hw * (1 + over * 2)
    ridge, knee, eave = [], [], []
    for i in range(n + 1):
        f = 2.0 * i / n - 1
        up = roof * (1.0 + sag * 2.2 * (f * f - 0.5))
        k = hl2 * f * (1.0 + 0.04 * f * f)
        ridge.append((k, wall + up))
        knee.append((k, wall + up * (1 - curve) * 2.6))
        eave.append((k, wall - roof * 0.04))
    for i in range(n):
        for s in (1, -1):
            a, b = P(ridge[i][0], ridge[i][1], 0), P(ridge[i + 1][0], ridge[i + 1][1], 0)
            k0, k1 = P(knee[i][0], knee[i][1], s * hw2 * 0.56), P(knee[i + 1][0], knee[i + 1][1], s * hw2 * 0.56)
            e0, e1 = P(eave[i][0], eave[i][1], s * hw2), P(eave[i + 1][0], eave[i + 1][1], s * hw2)
            tw = Vector(P(0, 1.0, s)) - Vector(P(0, 0, 0))
            p.face([a, b, k1, k0], key, tone if i % 2 else max(0, tone - 1), tuple(tw))
            p.face([k0, k1, e1, e0], key, tone + (1 if i % 2 else 0) if tone < 3 else 3, tuple(tw))
    for i, f in ((0, -1), (n, 1)):      # gable ends, and the crossed horns of the ridge
        q = [P(ridge[i][0] * 0.985, ridge[i][1] - 0.5, 0), P(knee[i][0] * 0.985, knee[i][1] - 0.5, hw2 * 0.54), P(eave[i][0] * 0.985, wall, hw * 0.98),
             P(eave[i][0] * 0.985, wall, -hw * 0.98), P(knee[i][0] * 0.985, knee[i][1] - 0.5, -hw2 * 0.54)]
        p.face(q, "wood_dark", 1, tuple(Vector(P(f, 0, 0)) - Vector(P(0, 0, 0))))
        s = roof * 0.05
        x0, y0 = ridge[i]
        ax = (0, 0, 1) if axis == "x" else (1, 0, 0)
        bar(p, [P(x0 - f * s, y0 - s * 0.4, 0), P(x0 + f * s * 2.4, y0 + s * 1.6, 0), P(x0 + f * s * 3.0, y0 + s * 4.2, 0), P(x0 + f * s * 1.8, y0 + s * 5.2, 0)],
            [(s * 1.3, s * 1.5), (s * 1.1, s * 1.3), (s * 0.8, s), (s * 0.3, s * 0.4)], "wood_dark", (2, 1), across=ax)


def golfhalla():
    p = Piece("fleet_golfhalla")
    # The mountain: a broad top just under the wall's foot, ledges drawing in.
    n = 18
    rx, rz, cz = 178.0, 118.0, -92.0
    jit = [rng.uniform(0.9, 1.08) for _ in range(n)]
    # The front stands forward at the gate, where the bridge comes in.
    steps = [(1.0, -3.0, "stone", 2), (1.04, -9.0, "stone", 1), (0.9, -22.0, "stone", 3), (0.95, -44.0, "stone", 2), (0.72, -58.0, "stone", 3), (0.74, -86.0, "stone", 2),
             (0.44, -104.0, "stone", 3), (0.4, -138.0, "stone", 2), (0.06, -190.0, "stone", 3)]
    rings = []
    for k, (f, y, _, _) in enumerate(steps):
        ring = []
        for j in range(n):
            a = math.tau * (j + 0.5) / n
            w = f * jit[j] * (1.0 if k < 2 else rng.uniform(0.9, 1.1))
            ring.append((math.cos(a) * rx * w, y + (0 if k == 0 else rng.uniform(-0.12, 0.12) * abs(y)), cz + math.sin(a) * rz * w))
        rings.append(ring)
    p.loft(rings, [(k, t) for _, _, k, t in steps[:-1]], caps=False)
    p.face(rings[0], "moss", 3, (0, 1, 0))
    for x, z, r, ln in ((-60, -90, 34, 120), (72, -70, 28, 95), (10, -120, 40, 160), (-118, -100, 20, 60), (124, -110, 22, 66)):    # its hanging points
        rr = [[(x + math.cos(math.tau * j / 5 + r) * r * k * rng.uniform(0.85, 1.15), -60 - ln * f, z + math.sin(math.tau * j / 5 + r) * r * k * rng.uniform(0.85, 1.15)) for j in range(5)]
              for f, k in ((0, 1.0), (0.45, 0.8), (0.5, 0.6), (1.0, 0.05))]
        p.loft(rr, [("stone", 2), ("stone", 3), ("stone", 3)])
    # Peaks behind the halls.
    for x, z, r, h in ((-120, -160, 34, 74), (-84, -176, 40, 108), (96, -172, 38, 92), (134, -150, 26, 60), (-20, -186, 36, 70)):
        lean = rng.uniform(-8, 8)
        rr = [[(x + lean * f + math.cos(math.tau * j / 6 + x) * r * k * rng.uniform(0.85, 1.15), -6 + h * f, z + math.sin(math.tau * j / 6 + x) * r * k * rng.uniform(0.85, 1.15)) for j in range(6)]
              for f, k in ((0, 1.0), (0.42, 0.7), (0.47, 0.58), (0.76, 0.3), (1.0, 0.03))]
        fs = p.loft(rr, [("stone", 2), ("stone", 1), ("stone", 2), ("snow", 2)])
    # The curtain wall, bowed towards the bridge, a hoarding along its top.
    pts = [(-150, -62), (-112, -30), (-68, -10), (-20, -1), (20, -1), (68, -10), (112, -30), (150, -62)]
    for (x0, z0), (x1, z1) in zip(pts, pts[1:]):
        gate = x0 == -20
        a, b = Vector((x0, 0, z0)), Vector((x1, 0, z1))
        d = (b - a).normalized()
        out = Vector((-d.z, 0, d.x))
        if out.z < 0:
            out = -out
        h = 34.0 if gate else 27.0 + rng.uniform(-1.5, 1.5)
        prof = [(0.0, -26.0, 3.0), (0.0, 4.0, 1.0), (0.0, h * 0.72, 0.0)]
        rows = [[tuple(q + out * o + Vector((0, y, 0))) for q in (a, b)] for _, y, o in prof]
        p.face([rows[0][0], rows[0][1], rows[1][1], rows[1][0]], "stone", 3, tuple(out))
        p.face([rows[1][0], rows[1][1], rows[2][1], rows[2][0]], "stone", 2, tuple(out))
        # Hoarding: jutting timber, a pitched roof over it.
        o0, o1 = out * 2.6, out * -5.0
        up = Vector((0, 1, 0))
        A, B = a + up * h * 0.72, b + up * h * 0.72
        C, D = a + up * h, b + up * h
        p.face([tuple(A + o0), tuple(B + o0), tuple(D + o0), tuple(C + o0)], "wood_dark", 2, tuple(out))
        p.face([tuple(A), tuple(B), tuple(B + o0), tuple(A + o0)], "dark", 1, (0, -1, 0))
        R0, R1 = a + up * (h + 5.5) + out * -1.0, b + up * (h + 5.5) + out * -1.0
        p.face([tuple(C + out * 4.4 - up), tuple(D + out * 4.4 - up), tuple(R1), tuple(R0)], "wood", 3, tuple(out + up))
        p.face([tuple(C + o1), tuple(D + o1), tuple(R1), tuple(R0)], "wood", 2, tuple(up - out))
        m = 3 if gate else 5
        for k in range(m):      # loopholes
            q = A.lerp(B, (k + 0.5) / m) + out * 2.75 + up * h * 0.12
            w = d * 0.8
            p.face([tuple(q - w), tuple(q + w), tuple(q + w + up * 2.4), tuple(q - w + up * 2.4)], "dark", 1, tuple(out))
    # The gate: a tall round-headed door between two towers, iron-bound leaves.
    arch = [(-7.0, -3.0), (7.0, -3.0)] + [(math.cos(math.pi * k / 6) * 7.0, 11.0 + math.sin(math.pi * k / 6) * 7.5) for k in range(7)]
    p.face([(x * 1.22, y * 1.08, 0.35) for x, y in arch], "stone", 0, (0, 0, 1))
    p.face([(x, y, 0.6) for x, y in arch], "wood_dark", 3, (0, 0, 1))
    for x in (-3.5, 0.0, 3.5):
        p.face([(x - 0.25, -3, 0.8), (x + 0.25, -3, 0.8), (x + 0.25, 16.0 - abs(x) * 0.5, 0.8), (x - 0.25, 16.0 - abs(x) * 0.5, 0.8)], "dark", 1, (0, 0, 1))
    for y in (3.0, 9.0):
        p.face([(-7, y, 0.85), (7, y, 0.85), (7, y + 0.8, 0.85), (-7, y + 0.8, 0.85)], "iron", 1, (0, 0, 1))
    for sx in (1, -1):
        tower(p, sx * 20, -1, 8.2, 44.0)
        tower(p, sx * 68, -11, 7.0, 34.0 + sx * 2)
        tower(p, sx * 112, -31, 7.0, 33.0 - sx * 2)
        tower(p, sx * 150, -62, 9.5, 42.0)
    # The great hall, broadside on: three stacked roofs of shields, wings, a porch.
    gable(p, 0, -4, -98, 62, 176, 26, 40, "gold", 3)
    gable(p, 0, 34, -98, 32, 132, 14, 26, "gold", 3)
    gable(p, 0, 66, -98, 15, 74, 8, 16, "gold", 3)
    gable(p, 0, -4, -66, 34, 46, 24, 30, "gold", 3, axis="z")
    ringed(p, 0, -98, [(86.0, 5.5, "wood_dark", 2), (100.0, 5.0, "gold", 2), (101.0, 7.5, "gold", 3), (124.0, 0.3, "gold", 3)], 8)
    # Lesser halls behind the wall.
    for x, z, w, l, ax in ((-116, -78, 20, 46, "x"), (118, -84, 22, 50, "x"), (-104, -116, 18, 40, "z"), (108, -120, 18, 36, "z"), (-52, -44, 13, 26, "z"), (54, -46, 14, 24, "z")):
        gable(p, x, -4, z, w, l, 13, w * 0.95, "wood", 2, axis=ax)
    return p.finish()


BUILDERS = {
    "fleet_far_a": lambda: ship("fleet_far_a", [("paint_red", 3), ("paint_cream", 2)]),
    "fleet_far_b": lambda: ship("fleet_far_b", [("paint_blue", 3), ("paint_cream", 2)]),
    "fleet_far_c": lambda: ship("fleet_far_c", [("paint_cream", 2), ("paint_cream", 3)]),
    "fleet_golfhalla": golfhalla,
}


if __name__ == "__main__":
    only = next((a.split("=", 1)[1].split(",") for a in args if a.startswith("--only=")), list(BUILDERS))
    for name, make in BUILDERS.items():
        if name not in only:
            continue
        rng.seed(name)
        obj = make()
        if bpy.app.background or "--export" in args:
            palette.export(obj, os.path.join(palette.ROOT, "assets", "blender", name + ".glb"), rays=24, reach=18.0 if name == "fleet_golfhalla" else 1.0, ground=False)
