"""The hub mead hall's shell, modelled in Blender for the palette low-poly look.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/hall.py -- [--blend]

Writes assets/blender/hall_shell.glb (walls, footing, timber frame, roof
underside, door, dais and high seat) and assets/blender/hall_roof_patch.glb
(the new thatch over the two holes of the ruined roof, shown once the hall's
roof is mended). tools/make_hub.gd puts them in the hall when they exist and
falls back to its own boxes when they don't. Run inside a live Blender (the
MCP) it builds the objects without exporting, to look at.

Casey (2026-12-14): "make the mead hall look really good and not AI built".
So nothing here is a plain box: timbers are hewn (chamfered, a little uneven
along their length, beams sag), posts are adzed logs with a carved band,
braces and pegs hold the frame, the walls are staves of uneven width over a
dry-stone footing, and the roof is rafters, battens and thatch bundles.
Subtle colours only: wood, stone, straw, iron; carving is a near-black cut.

Coordinates are written in Godot's frame (x right, y up, z towards the door)
and turned into Blender's (Z up) by G(). The layout matches make_hub.gd:
13 x 16 m inside, roof posts at x +-2.5 and z -6, -2, 2, 6, plate 2.7 m,
purlins 4.3 m, ridge 5.7 m, smoke hole over the hearth (z -5), the door in
the south (+z) wall, the dais and high seat against the north wall.
"""
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
rng = random.Random(11)

HW, HL = 6.5, 8.0           # half width, half length (inside)
NAVE_X = 2.5
PLATE, PURLIN, RIDGE = 2.7, 4.3, 5.7
BAYS = [-6.0, -2.0, 2.0, 6.0]
DOOR_HALF, DOOR_H = 1.1, 2.3
FOOT_H = 0.9
DAIS_Z = -7.6
HEARTH_Z = -5.0
WALL_IN = HW + 0.12         # inner face of the wall staves (x)


def G(x, y, z):
    """Godot (x, y up, z to the door) -> Blender (x, -z, y)."""
    return Vector((x, -z, y))


def roof_y(x):
    a = abs(x)
    if a <= NAVE_X:
        return RIDGE + (PURLIN - RIDGE) * a / NAVE_X
    return PURLIN + (PLATE - PURLIN) * (a - NAVE_X) / (HW - NAVE_X)


def gap(x, z):
    """0 roofed, 1 the smoke hole, 2 fallen in while ruined (as make_hub)."""
    ax = abs(x)
    if ax < 1.25 and abs(z - HEARTH_Z) < 1.0:
        return 1
    if x > NAVE_X and -7.6 < z < -5.4:
        return 2
    if -NAVE_X < x < -1.25 and 3.4 < z < 5.2:
        return 2
    return 0


class Piece:
    """One exported model: a bmesh with "<key>:<tone>" materials."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.mats = []

    def mi(self, key, tone):
        name = "%s:%d" % (key, tone)
        if name not in self.mats:
            self.mats.append(name)
        return self.mats.index(name)

    def face(self, pts, key, tone, toward=None):
        """A face from Godot points, turned so its normal points along `toward`."""
        vs = [self.bm.verts.new(G(*p)) for p in pts]
        f = self.bm.faces.new(vs)
        f.normal_update()
        if toward is not None and f.normal.dot(G(*toward)) < 0:
            f.normal_flip()
        f.material_index = self.mi(key, tone)
        return f

    def loft(self, rings, mats, caps=True):
        """A closed solid through `rings` (lists of Godot points, same count);
        mats[i] is the (key, tone) of the band between ring i and i + 1."""
        bm = self.bm
        vr = [[bm.verts.new(G(*p)) for p in r] for r in rings]
        faces = []
        n = len(rings[0])
        for i in range(len(vr) - 1):
            m = self.mi(*mats[min(i, len(mats) - 1)])
            for j in range(n):
                k = (j + 1) % n
                f = bm.faces.new([vr[i][j], vr[i][k], vr[i + 1][k], vr[i + 1][j]])
                f.material_index = m
                faces.append(f)
        if caps:
            for r, m in ((vr[0], mats[0]), (vr[-1], mats[-1])):
                f = bm.faces.new(r)
                f.material_index = self.mi(*m)
                faces.append(f)
        bmesh.ops.recalc_face_normals(bm, faces=faces)
        return faces

    def finish(self):
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        obj = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(obj)
        for name in self.mats:
            key, _, tone = name.partition(":")
            me.materials.append(palette.key_mat(key, int(tone)))
        tris = sum(len(p.vertices) - 2 for p in me.polygons)
        print("%s: %d triangles" % (self.name, tris))
        return obj


def frame_of(d):
    """Unit side and up vectors across direction d (Godot)."""
    d = d.normalized()
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.95 else Vector((1, 0, 0))
    side = d.cross(ref).normalized()
    up = side.cross(d).normalized()
    return side, up


def section(w, h, c):
    """A chamfered rectangle, 8 points (u across, v up)."""
    return [(w / 2 - c, h / 2), (w / 2, h / 2 - c), (w / 2, -h / 2 + c), (w / 2 - c, -h / 2),
            (-w / 2 + c, -h / 2), (-w / 2, -h / 2 + c), (-w / 2, h / 2 - c), (-w / 2 + c, h / 2)]


def beam(p, a, b, w, h, key="wood_dark", tone=1, sag=0.0, wobble=0.012, rings=4, tones=None, even=False):
    """A hewn timber from a to b (Godot points): chamfered, a little uneven
    in width and line, sagging by `sag` in the middle."""
    a, b = Vector(a), Vector(b)
    d = b - a
    side, up = frame_of(d)
    c = min(w, h) * 0.16
    rs = []
    for i in range(rings):
        t = i / (rings - 1)
        mid = a + d * t
        mid -= up * sag * math.sin(math.pi * t)
        if 0 < i < rings - 1:
            mid += side * rng.uniform(-wobble, wobble) + up * rng.uniform(-wobble, wobble) * 0.5
        kw = 1.0 if even else 1.0 + rng.uniform(-0.07, 0.05)
        kh = 1.0 if even else 1.0 + rng.uniform(-0.06, 0.04)
        rs.append([tuple(mid + side * u * kw + up * v * kh) for u, v in section(w, h, c)])
    t0 = tone if tones is None else tones
    mats = [(key, t0 if isinstance(t0, int) else rng.choice(t0))] * (rings - 1)
    return p.loft(rs, mats)


def log(p, base, top_y, r0, r1, key="wood", tone=1, bands=(), sides=8):
    """An adzed post: `sides`-sided, tapering r0 -> r1, each face a little
    off true. bands: (y, height) of carved grooves (dark cut, 2 cm deep)."""
    base = Vector(base)
    heights = [0.0, top_y * 0.35, top_y * 0.7, top_y]
    cuts = []
    for y, hh in bands:
        cuts += [y, y + 0.025, y + hh - 0.025, y + hh]
    heights = sorted(set(heights + cuts))
    jit = [rng.uniform(0.92, 1.06) for _ in range(sides)]
    rot = rng.uniform(0, math.tau)
    rings, mats = [], []
    for i, y in enumerate(heights):
        r = r0 + (r1 - r0) * y / top_y
        inset = 0.0
        for by, hh in bands:
            if by + 0.02 < y < by + hh - 0.02:
                inset = 0.022
        ring = []
        for j in range(sides):
            a = rot + math.tau * j / sides
            rr = (r - inset) * jit[j] * rng.uniform(0.985, 1.015)
            ring.append(tuple(base + Vector((math.cos(a) * rr, y, math.sin(a) * rr))))
        rings.append(ring)
        if i < len(heights) - 1:
            ny = heights[i + 1]
            carved = any(by + 0.02 <= y and ny <= by + hh - 0.02 for by, hh in bands)
            mats.append(("wood_dark", 2) if carved else (key, tone))
    mats.append((key, tone))
    return p.loft(rings, mats)


def stone(p, centre, size, out, tone, key="stone", moss_top=False, depth=None):
    """A field stone in a dry wall, seen from one side: an irregular outline
    (corners knocked off by different amounts), a domed face, bevels back to
    the wall. `out` is the wall's inward normal."""
    c = Vector(centre)
    n = Vector(out).normalized()
    side, up = frame_of(n)
    w, h = size
    tilt = rng.uniform(-0.08, 0.08)
    side, up = side * math.cos(tilt) + up * math.sin(tilt), up * math.cos(tilt) - side * math.sin(tilt)
    # Outline: a rectangle with each corner cut, 8 points, jittered.
    pts = []
    for cx, cy in ((1, -1), (1, 1), (-1, 1), (-1, -1)):
        k1 = rng.uniform(0.15, 0.45) * min(w, h) / 2
        k2 = rng.uniform(0.15, 0.45) * min(w, h) / 2
        corner = Vector((cx * w / 2, cy * h / 2))
        a = corner - Vector((0, cy * k1))
        b = corner - Vector((cx * k2, 0))
        pts += [a, b] if cx * cy > 0 else [b, a]
    # order counter-clockwise starting bottom-right
    pts = sorted(pts, key=lambda q: math.atan2(q.y, q.x))
    depth = min(w, h) * rng.uniform(0.25, 0.4) if depth is None else depth

    def pt(q, dz):
        return tuple(c + side * (q.x + rng.uniform(-0.008, 0.008)) + up * (q.y + rng.uniform(-0.008, 0.008)) + n * dz)
    back = [pt(q, 0.0) for q in pts]
    mid = [pt(q * 0.78, depth * 0.8) for q in pts]
    tip = pt(Vector((rng.uniform(-0.1, 0.1) * w, rng.uniform(-0.1, 0.1) * h)), depth)
    bm = p.bm
    bv = [bm.verts.new(G(*q)) for q in back]
    mv = [bm.verts.new(G(*q)) for q in mid]
    tv = bm.verts.new(G(*tip))
    faces = []
    m = len(pts)
    for i in range(m):
        k = (i + 1) % m
        faces.append(bm.faces.new([bv[i], bv[k], mv[k], mv[i]]))
        faces.append(bm.faces.new([mv[i], mv[k], tv]))
    nn = G(*n)
    for f in faces:
        f.normal_update()
        if f.normal.dot(nn) < -0.05:
            f.normal_flip()
        f.material_index = p.mi(key, tone)
        if moss_top and f.normal.z > 0.35:
            f.material_index = p.mi("moss", rng.choice([1, 2]))


def rock(p, centre, r, h, key="stone", tone=1, squash=1.0):
    """A low-poly boulder (icosphere, jittered, flattened)."""
    res = bmesh.ops.create_icosphere(p.bm, subdivisions=1, radius=1.0)
    xf = Matrix.Translation(G(*centre)) @ Matrix.Rotation(rng.uniform(0, math.tau), 4, "Z") @ \
        Matrix.Diagonal((r, r * rng.uniform(0.8, 1.1), h * squash, 1.0))
    bmesh.ops.transform(p.bm, matrix=xf, verts=res["verts"])
    for v in res["verts"]:
        v.co += Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.5, 0.5))) * r * 0.1
    for f in {f for v in res["verts"] for f in v.link_faces}:
        f.normal_update()
        f.material_index = p.mi(key, tone if f.normal.z > 0.3 else min(3, tone + 1))


# ------------------------------------------------------------ walls

def footing(p, length, d, axis, door=False):
    """Dry-stone courses along a wall. axis "x": wall at z = d (end wall),
    stones run along x; axis "z": wall at x = d, run along z."""
    inward = Vector((0, 0, -math.copysign(1, d))) if axis == "x" else Vector((-math.copysign(1, d), 0, 0))
    y = 0.0
    while y < FOOT_H - 0.04:
        hh = min(rng.uniform(0.13, 0.3), FOOT_H - y)
        u = -length - rng.uniform(0.0, 0.3)
        while u < length:
            ln = rng.uniform(0.26, 0.6)
            mid = u + ln / 2
            if not (door and abs(mid) < DOOR_HALF + 0.05):
                off = rng.uniform(-0.04, 0.03)
                dy = rng.uniform(-0.02, 0.02)
                sh = hh - rng.uniform(0.015, 0.05)
                if axis == "x":
                    c = (mid, y + hh / 2 + dy, d - inward.z * off)
                else:
                    c = (d - inward.x * off, y + hh / 2 + dy, mid)
                top = y + hh >= FOOT_H - 0.05
                low = y < 0.05
                stone(p, c, (ln - rng.uniform(0.02, 0.06), sh), inward, rng.choice([1, 1, 2, 2, 2, 3, 0]),
                      moss_top=(top and rng.random() < 0.35) or (low and rng.random() < 0.2))
            u += ln
        y += hh
    # Dark packing behind the stones (shows in the joints).
    if axis == "x":
        p.face([(-length, 0, d + math.copysign(0.06, d)), (length, 0, d + math.copysign(0.06, d)),
                (length, FOOT_H, d + math.copysign(0.06, d)), (-length, FOOT_H, d + math.copysign(0.06, d))], "dark", 1, tuple(inward))
    else:
        p.face([(d + math.copysign(0.06, d), 0, -length), (d + math.copysign(0.06, d), 0, length),
                (d + math.copysign(0.06, d), FOOT_H, length), (d + math.copysign(0.06, d), FOOT_H, -length)], "dark", 1, tuple(inward))


def stave(p, x0, x1, y0, y1a, y1b, plane, along, inward):
    """One upright plank. plane: the wall's inner face coordinate; along: "z"
    for long walls (x0/x1 are z), "x" for end walls."""
    t = 0.07
    c = 0.012
    lean = rng.uniform(-0.006, 0.006)
    inv = inward

    def P(u, y, depth):
        u2 = u + lean * (y - y0)
        if along == "z":
            return (plane - inv * depth, y, u2)
        return (u2, y, plane - inv * depth)
    sec = [(x0 + c, 0.0), (x1 - c, 0.0), (x1, -c), (x1, -t), (x0, -t), (x0, -c)]
    bot = [P(u, y0, -dd) for u, dd in sec]
    top = []
    for u, dd in sec:
        k = (u - x0) / max(x1 - x0, 1e-4)
        top.append(P(u, y1a + (y1b - y1a) * k, -dd))
    tone = rng.choice([1, 1, 2, 2, 3, 0])
    p.loft([bot, top], [("wood", tone)])


def long_wall(p, side):
    x = side * HW
    footing(p, HL + 0.2, x, "z")
    inward = side
    # Sill on the footing, staves to the plate, dark behind the joints.
    beam(p, (side * (HW + 0.04), FOOT_H + 0.07, -HL - 0.2), (side * (HW + 0.04), FOOT_H + 0.07, HL + 0.2), 0.2, 0.15, "wood_dark", 2, wobble=0.006)
    p.face([(side * (WALL_IN + 0.09), FOOT_H, -HL - 0.2), (side * (WALL_IN + 0.09), FOOT_H, HL + 0.2),
            (side * (WALL_IN + 0.09), PLATE + 0.4, HL + 0.2), (side * (WALL_IN + 0.09), PLATE + 0.4, -HL - 0.2)], "dark", 1, (-side, 0, 0))
    # A girt rail along the wall at head height, wall post to wall post,
    # with wooden pegs to hang things on.
    stops = [-HL] + BAYS + [HL]
    for a, b in zip(stops, stops[1:]):
        beam(p, (side * (WALL_IN - 0.07), 1.95, a + 0.12), (side * (WALL_IN - 0.07), 1.95 + rng.uniform(-0.02, 0.02), b - 0.12), 0.1, 0.14,
             "wood_dark", rng.choice([1, 2]), sag=0.01, rings=3)
        k = a + 0.5
        while k < b - 0.4:
            px = side * (WALL_IN - 0.13)
            beam(p, (px, 2.0, k), (px - side * 0.14, 2.04, k), 0.035, 0.035, "wood", 0, rings=2)
            k += rng.uniform(0.55, 0.9)
    z = -HL - 0.2
    while z < HL + 0.2:
        w = rng.uniform(0.2, 0.36)
        stave(p, z, z + w - 0.012, FOOT_H + 0.14, PLATE + 0.32 + rng.uniform(-0.03, 0.03), PLATE + 0.32 + rng.uniform(-0.03, 0.03),
              side * WALL_IN, "z", inward)
        z += w


def end_wall(p, end):
    zz = end * HL
    footing(p, HW + 0.2, zz, "x", door=end == 1)
    inward = end
    spans = [(-HW - 0.2, HW + 0.2)] if end != 1 else [(-HW - 0.2, -DOOR_HALF - 0.28), (DOOR_HALF + 0.28, HW + 0.2)]
    for x0, x1 in spans:
        beam(p, (x0, FOOT_H + 0.07, end * (HL + 0.04)), (x1, FOOT_H + 0.07, end * (HL + 0.04)), 0.2, 0.15, "wood_dark", 2, wobble=0.006)
    back = end * (HL + 0.12 + 0.09)
    p.face([(-HW - 0.2, FOOT_H, back), (HW + 0.2, FOOT_H, back), (HW + 0.2, roof_y(HW) + 0.4, back), (0, RIDGE + 0.6, back),
            (-HW - 0.2, roof_y(HW) + 0.4, back)], "dark", 1, (0, 0, -end))
    x = -HW - 0.2
    while x < HW + 0.2:
        w = rng.uniform(0.2, 0.36)
        x1 = min(x + w, HW + 0.2)
        mid = (x + x1) / 2
        y0 = FOOT_H + 0.14
        if end == 1 and abs(mid) < DOOR_HALF + 0.12:
            y0 = DOOR_H + 0.3
        stave(p, x, x1 - 0.012, y0, roof_y(x) + 0.34, roof_y(x1 - 0.012) + 0.34, end * (HL + 0.12), "x", inward)
        x = x1


def door(p):
    z = HL + 0.02
    # Jambs and a heavy lintel, the lintel's face carved with a row of
    # interlaced rings (dark cuts), subtle.
    for sx in (-1, 1):
        beam(p, (sx * (DOOR_HALF + 0.14), 0.0, z - 0.05), (sx * (DOOR_HALF + 0.14), DOOR_H + 0.05, z - 0.05), 0.26, 0.3, "wood_dark", 1, wobble=0.004)
        # Door leaf swung open against the wall.
        x0 = sx * (DOOR_HALF + 0.32)
        x1 = sx * (DOOR_HALF + 0.32 + DOOR_HALF * 0.95)
        lz = HL - 0.12
        xs = sorted([x0, x1])
        u = xs[0]
        while u < xs[1] - 0.01:
            w = min(rng.uniform(0.18, 0.26), xs[1] - u)
            p.loft([[(u, 0.04, lz), (u + w - 0.01, 0.04, lz), (u + w - 0.01, 0.04, lz - 0.06), (u, 0.04, lz - 0.06)],
                    [(u, DOOR_H - 0.06, lz), (u + w - 0.01, DOOR_H - 0.06, lz), (u + w - 0.01, DOOR_H - 0.06, lz - 0.06), (u, DOOR_H - 0.06, lz - 0.06)]],
                   [("wood", rng.choice([1, 2]))])
            u += w
        for hy in (0.45, DOOR_H - 0.5):
            p.loft([[(xs[0] + 0.05, hy, lz - 0.06), (xs[1] - 0.02, hy, lz - 0.06), (xs[1] - 0.02, hy + 0.07, lz - 0.06), (xs[0] + 0.05, hy + 0.07, lz - 0.06)],
                    [(xs[0] + 0.05, hy, lz - 0.075), (xs[1] - 0.02, hy, lz - 0.075), (xs[1] - 0.02, hy + 0.07, lz - 0.075), (xs[0] + 0.05, hy + 0.07, lz - 0.075)]],
                   [("iron", 1)])
    beam(p, (-DOOR_HALF - 0.5, DOOR_H + 0.17, z - 0.06), (DOOR_HALF + 0.5, DOOR_H + 0.17, z - 0.06), 0.36, 0.34, "wood_dark", 1, wobble=0.0, even=True)
    # A wolf-tooth band cut along the lintel's face: two rows of small
    # triangles facing each other, a groove line above and below.
    fz = z - 0.06 - 0.18 - 0.004
    yc = DOOR_H + 0.17
    for yy in (yc + 0.115, yc - 0.115):
        p.face([(-DOOR_HALF - 0.4, yy - 0.012, fz), (DOOR_HALF + 0.4, yy - 0.012, fz), (DOOR_HALF + 0.4, yy + 0.012, fz), (-DOOR_HALF - 0.4, yy + 0.012, fz)],
               "dark", 1, (0, 0, -1))
    n = 22
    for i in range(n):
        x = -DOOR_HALF - 0.35 + (2 * DOOR_HALF + 0.7) * i / (n - 1)
        p.face([(x - 0.045, yc + 0.09, fz), (x + 0.045, yc + 0.09, fz), (x, yc + 0.01, fz)], "dark", 1, (0, 0, -1))
        if i < n - 1:
            xh = x + (2 * DOOR_HALF + 0.7) / (n - 1) / 2
            p.face([(xh - 0.045, yc - 0.09, fz), (xh, yc - 0.01, fz), (xh + 0.045, yc - 0.09, fz)], "dark", 1, (0, 0, -1))
    # The night outside the open door, and a stone threshold.
    p.face([(-DOOR_HALF, 0, z + 0.32), (DOOR_HALF, 0, z + 0.32), (DOOR_HALF, DOOR_H, z + 0.32), (-DOOR_HALF, DOOR_H, z + 0.32)], "dark", 1, (0, 0, -1))
    for i in range(3):
        rock(p, (-0.75 + i * 0.75 + rng.uniform(-0.05, 0.05), 0.0, z - 0.2), 0.36, 0.05, "stone", 2)


# ------------------------------------------------------------ frame

def frame(p):
    for side in (-1, 1):
        for z in BAYS:
            # Roof post: an adzed log on a stone pad, a carved band at eye height.
            log(p, (side * NAVE_X, 0.0, z), PURLIN - 0.02, 0.19, 0.155, "wood", rng.choice([1, 2]), bands=[(1.95, 0.16), (2.25, 0.05)])
            rock(p, (side * NAVE_X, 0.02, z), 0.32, 0.12, "stone", 1, squash=0.9)
            # Capital: a flared block under the purlin.
            p.loft([[(side * NAVE_X + u, PURLIN - 0.32, z + v) for u, v in section(0.3, 0.3, 0.05)],
                    [(side * NAVE_X + u, PURLIN - 0.02, z + v) for u, v in section(0.42, 0.42, 0.07)]],
                   [("wood_dark", 1)])
            # Wall post, aisle tie beam to the roof post, knee brace under it.
            beam(p, (side * (HW - 0.06), FOOT_H, z), (side * (HW - 0.06), PLATE, z), 0.22, 0.22, "wood", 2, wobble=0.005)
            beam(p, (side * (HW - 0.06), PLATE - 0.12, z), (side * (NAVE_X + 0.1), PLATE - 0.08, z), 0.2, 0.22, "wood_dark", 1, sag=0.015)
            beam(p, (side * (HW - 0.12), PLATE - 0.75, z), (side * (HW - 0.85), PLATE - 0.2, z), 0.11, 0.12, "wood_dark", 2, rings=2)
            # Knee braces: post to tie beam (across), post to purlin (along).
            beam(p, (side * (NAVE_X - 0.12), PURLIN - 1.15, z), (side * (NAVE_X - 0.95), PURLIN - 0.3, z), 0.12, 0.13, "wood_dark", 1, rings=2)
            for dz in (-1, 1):
                if abs(z + dz * 0.9) < HL:
                    beam(p, (side * NAVE_X, PURLIN - 1.0, z + dz * 0.12), (side * NAVE_X, PURLIN - 0.02, z + dz * 0.95), 0.11, 0.12, "wood_dark", 2, rings=2)
            # Principal rafters: plate to purlin, purlin to ridge.
            beam(p, (side * (HW + 0.25), PLATE + 0.12, z), (side * NAVE_X, PURLIN + 0.25, z), 0.16, 0.2, "wood_dark", 1, sag=0.01)
            beam(p, (side * NAVE_X, PURLIN + 0.25, z), (0, RIDGE + 0.1, z), 0.16, 0.2, "wood_dark", 1, sag=0.01)
        # Purlin and wall plate, in lengths scarfed at the bays.
        stops = [-HL - 0.15] + BAYS[1:3] + [HL + 0.15]
        for a, b in zip(stops, stops[1:]):
            beam(p, (side * NAVE_X, PURLIN + 0.1, a), (side * NAVE_X, PURLIN + 0.1, b), 0.26, 0.25, "wood_dark", rng.choice([0, 1]), sag=0.02)
            beam(p, (side * (HW - 0.04), PLATE + 0.1, a), (side * (HW - 0.04), PLATE + 0.1, b), 0.24, 0.22, "wood_dark", 1, sag=0.008)
    for z in BAYS:
        beam(p, (-NAVE_X - 0.18, PURLIN - 0.2, z), (NAVE_X + 0.18, PURLIN - 0.2, z), 0.24, 0.26, "wood_dark", rng.choice([0, 1]), sag=0.04)
        # Wooden pegs through the joints of the tie beam.
        for sx in (-1, 1):
            p.loft([[(sx * (NAVE_X - 0.05) + u, PURLIN - 0.2 + v, z + 0.13) for u, v in section(0.04, 0.04, 0.008)],
                    [(sx * (NAVE_X - 0.05) + u, PURLIN - 0.2 + v, z + 0.155) for u, v in section(0.04, 0.04, 0.008)]],
                   [("wood", 0)])
    for a, b in zip([-HL - 0.15, -2.0, 2.0], [-2.0, 2.0, HL + 0.15]):
        beam(p, (0, RIDGE, a), (0, RIDGE, b), 0.22, 0.26, "wood_dark", 2, sag=0.015)


# ------------------------------------------------------------ roof

def roof_points(xs):
    out = []
    for x in xs:
        out.append((x, roof_y(x)))
    return out


def roof(p, patch=None):
    """Common rafters, battens and the thatch underside. With `patch`, only
    what covers the ruined holes (new straw, lighter)."""
    slopes = []
    for side in (-1, 1):
        slopes.append((side, 0.0, NAVE_X))
        slopes.append((side, NAVE_X, HW + 0.3))
    if patch is None:
        # Common rafters every 0.8 m between the principals.
        z = -HL + 0.3
        while z < HL - 0.1:
            if all(abs(z - b) > 0.3 for b in BAYS) and not (abs(z - HEARTH_Z) < 1.0):
                for side in (-1, 1):
                    beam(p, (side * (HW + 0.25), PLATE + 0.12, z), (side * NAVE_X, PURLIN + 0.22, z), 0.1, 0.13, "wood_dark", rng.choice([1, 2]), rings=2)
                    beam(p, (side * NAVE_X, PURLIN + 0.22, z), (0, RIDGE + 0.08, z), 0.1, 0.13, "wood_dark", rng.choice([1, 2]), rings=2)
            elif abs(z - HEARTH_Z) < 1.0:
                for side in (-1, 1):   # the smoke hole: only the aisle half
                    beam(p, (side * (HW + 0.25), PLATE + 0.12, z), (side * NAVE_X, PURLIN + 0.22, z), 0.1, 0.13, "wood_dark", 2, rings=2)
            z += 0.8
        # Trimmers round the smoke hole.
        for zz in (HEARTH_Z - 1.0, HEARTH_Z + 1.0):
            beam(p, (-1.3, roof_y(1.3) + 0.2, zz), (1.3, roof_y(1.3) + 0.2, zz), 0.14, 0.16, "wood_dark", 1, rings=2)
        for sx in (-1, 1):
            beam(p, (sx * 1.27, roof_y(1.27) + 0.22, HEARTH_Z - 1.1), (sx * 1.27, roof_y(1.27) + 0.22, HEARTH_Z + 1.1), 0.12, 0.14, "wood_dark", 2, rings=2)
    for side, a0, a1 in slopes:
        run = a1 - a0
        span = math.hypot(run, roof_y(side * a0) - roof_y(side * a1))
        # Battens along the hall, every 0.42 m up the slope.
        n = max(2, int(span / 0.42))
        for i in range(n):
            t = (i + 0.5) / n
            x = side * (a0 + run * t)
            y = roof_y(x) + 0.26
            # Cut where the roof is open.
            segs = []
            z0 = -HL - 0.2
            zz = z0
            open_now = None
            step = 0.1
            while zz <= HL + 0.2:
                g = gap(x, zz)
                is_open = g == 1 or (g == 2 and patch is None)
                want = (patch is None and not is_open) or (patch is not None and g == 2)
                if want and open_now is None:
                    open_now = zz
                if not want and open_now is not None:
                    segs.append((open_now, zz - step))
                    open_now = None
                zz += step
            if open_now is not None:
                segs.append((open_now, HL + 0.2))
            for s0, s1 in segs:
                if s1 - s0 < 0.15:
                    continue
                # Ragged ends at the ruined holes: battens snapped short.
                if patch is None and gap(x, s1 + 0.15) == 2 and rng.random() < 0.6:
                    s1 += rng.uniform(0.1, 0.5)
                if patch is None and gap(x, s0 - 0.15) == 2 and rng.random() < 0.6:
                    s0 -= rng.uniform(0.1, 0.5)
                beam(p, (x, y, s0), (x, y + rng.uniform(-0.01, 0.01), s1), 0.07, 0.05, "wood_dark", rng.choice([0, 1, 1, 2]) if patch is None else 0,
                     rings=2, wobble=0.0)
        # Thatch bundles: rows up the slope, each bulging down between
        # battens, long runs along the hall with the joins staggered. Old
        # straw under a smoke hole goes dark with soot, darkest by the ridge.
        rows = max(2, int(span / 0.21))
        for i in range(rows):
            xa = side * (a0 + run * i / rows)
            xb = side * (a0 + run * (i + 1) / rows)
            xm = (xa + xb) / 2
            soot = 1.0 - abs(xm) / (HW + 0.3)
            z = -HL - 0.25
            prev = None
            while z < HL + 0.25 - 0.01:
                z2 = min(z + rng.uniform(0.35, 0.6), HL + 0.25)
                zm = (z + z2) / 2
                g = gap(xm, zm)
                show = (patch is None and g == 0) or (patch is not None and g == 2)
                if show:
                    ya, yb = roof_y(xa) + 0.32, roof_y(xb) + 0.32
                    if prev is None or prev[0] != z:
                        prev = (z, rng.uniform(0.02, 0.06))
                    ym0 = roof_y(xm) + 0.32 - prev[1]
                    d2 = rng.uniform(0.02, 0.06)
                    ym1 = roof_y(xm) + 0.32 - d2
                    prev = (z2, d2)
                    if patch is None:
                        r = rng.random() + soot * 0.6
                        key, tone = ("fur", 2) if r < 0.45 else (("fur", 3) if r < 0.85 else ("root", 3))
                        if rng.random() < 0.08:
                            key, tone = "sack", 3   # a newer bundle
                    else:
                        key, tone = "sack", rng.choice([1, 2])
                    p.face([(xa, ya, z), (xm, ym0, z), (xm, ym1, z2), (xa, ya, z2)], key, tone, (0, -1, 0))
                    p.face([(xm, ym0, z), (xb, yb, z), (xb, yb, z2), (xm, ym1, z2)], key, tone, (0, -1, 0))
                    # Straw hanging over the edge of a hole.
                    if patch is None and rng.random() < 0.6 and (gap(xm, z2 + 0.3) == 2 or gap(xm, z - 0.3) == 2):
                        ze = z2 if gap(xm, z2 + 0.3) == 2 else z
                        for _ in range(3):
                            u = xa + (xb - xa) * rng.random()
                            yy = roof_y(u) + 0.3
                            p.face([(u - 0.03, yy, ze), (u + 0.03, yy, ze), (u + rng.uniform(-0.05, 0.05), yy - rng.uniform(0.15, 0.4), ze + rng.uniform(-0.05, 0.05))],
                                   "fur", 2, (0, 0, 1))
                else:
                    prev = None
                z = z2


# ------------------------------------------------------------ high seat

def lathe(p, base, profile, sides=8, key="wood", tone=1, cut_key=None):
    """A turned or carved round piece: profile is [(y, r, carved)] bottom up;
    a band whose lower ring is marked carved is cut dark."""
    base = Vector(base)
    rot = rng.uniform(0, math.tau)
    rings, mats = [], []
    for i, (y, r, carved) in enumerate(profile):
        rings.append([tuple(base + Vector((math.cos(rot + math.tau * j / sides) * r, y, math.sin(rot + math.tau * j / sides) * r)))
                      for j in range(sides)])
        if i < len(profile) - 1:
            mats.append((cut_key or "wood_dark", 2) if carved else (key, tone))
    mats.append((key, tone))
    return p.loft(rings, mats)


def high_seat(p):
    z = DAIS_Z
    # Dais of planks with a kerb.
    x = -1.6
    while x < 1.6:
        w = min(rng.uniform(0.22, 0.32), 1.6 - x)
        p.loft([[(x, 0.0, z - 0.4), (x + w - 0.01, 0.0, z - 0.4), (x + w - 0.01, 0.0, z + 0.4), (x, 0.0, z + 0.4)],
                [(x, 0.2, z - 0.4), (x + w - 0.01, 0.2, z - 0.4), (x + w - 0.01, 0.2, z + 0.4), (x, 0.2, z + 0.4)]],
               [("wood", rng.choice([1, 2]))])
        x += w
    beam(p, (-1.62, 0.1, z + 0.42), (1.62, 0.1, z + 0.42), 0.12, 0.2, "wood_dark", 1, rings=2)
    y = 0.2
    zf = z + 0.3        # the seat's front
    # Sides: solid boards, the arm rest curving down to the front.
    for sx in (-1, 1):
        xo = sx * 0.6
        prof = [(-0.25, 0.0), (0.3, 0.0), (0.3, 0.62), (0.22, 0.72), (0.05, 0.75), (-0.25, 0.82)]
        ring_a = [(xo - sx * 0.035, y + py, zf - 0.25 + pz) for pz, py in prof]
        ring_b = [(xo + sx * 0.035, y + py, zf - 0.25 + pz) for pz, py in prof]
        # loft between the two outlines (a slab with that outline)
        p.loft([ring_a, ring_b], [("wood_dark", 1)])
    # Seat box: front panel carved with a wolf-tooth band, a thick seat.
    p.loft([[(-0.565, y, zf), (0.565, y, zf), (0.565, y, zf - 0.5), (-0.565, y, zf - 0.5)],
            [(-0.565, y + 0.44, zf), (0.565, y + 0.44, zf), (0.565, y + 0.44, zf - 0.5), (-0.565, y + 0.44, zf - 0.5)]], [("wood_dark", 1)])
    for i in range(9):
        cx = -0.48 + i * 0.12
        p.face([(cx - 0.05, y + 0.33, zf + 0.003), (cx + 0.05, y + 0.33, zf + 0.003), (cx, y + 0.24, zf + 0.003)], "dark", 1, (0, 0, 1))
    p.loft([[(-0.58, y + 0.44, zf + 0.04), (0.58, y + 0.44, zf + 0.04), (0.58, y + 0.44, zf - 0.52), (-0.58, y + 0.44, zf - 0.52)],
            [(-0.58, y + 0.52, zf + 0.04), (0.58, y + 0.52, zf + 0.04), (0.58, y + 0.52, zf - 0.52), (-0.58, y + 0.52, zf - 0.52)]], [("wood", 1)])
    # A fur thrown over the seat and down the front: a ragged pelt.
    pts_top, pts_front = [], []
    for i in range(7):
        u = -0.42 + i * 0.14
        pts_top.append((u + rng.uniform(-0.02, 0.02), y + 0.535 + rng.uniform(0, 0.02), zf - 0.42 + rng.uniform(-0.05, 0.03)))
        pts_front.append((u + rng.uniform(-0.02, 0.02), y + 0.535 + rng.uniform(0, 0.015), zf + 0.05))
    hang = [(q[0] * 0.92 + rng.uniform(-0.02, 0.02), y + rng.uniform(0.2, 0.32), zf + 0.06) for q in pts_front]
    for i in range(6):
        p.face([pts_top[i], pts_top[i + 1], pts_front[i + 1], pts_front[i]], "fur", rng.choice([1, 2]), (0, 1, 0))
        p.face([pts_front[i], pts_front[i + 1], hang[i + 1], hang[i]], "fur", rng.choice([1, 2]), (0, 0, 1))
    # The back: boards up to a crest board with carved rings, framed by the
    # two high-seat pillars.
    zb = zf - 0.5
    x = -0.56
    while x < 0.56:
        w = min(rng.uniform(0.2, 0.28), 0.56 - x)
        top = 1.62 - 0.12 * abs(x + w / 2) / 0.56
        p.loft([[(x, y + 0.5, zb), (x + w - 0.01, y + 0.5, zb), (x + w - 0.01, y + 0.5, zb - 0.06), (x, y + 0.5, zb - 0.06)],
                [(x, y + top, zb), (x + w - 0.01, y + top, zb), (x + w - 0.01, y + top, zb - 0.06), (x, y + top, zb - 0.06)]],
               [("wood_dark", rng.choice([0, 1]))])
        x += w
    beam(p, (-0.62, y + 1.66, zb - 0.03), (0.62, y + 1.66, zb - 0.03), 0.1, 0.2, "wood", 1, rings=2, even=True)
    for i in range(3):
        cx = -0.35 + i * 0.35
        ring = [(cx + math.cos(math.tau * j / 10) * 0.075, y + 1.66 + math.sin(math.tau * j / 10) * 0.065, zb + 0.022) for j in range(10)]
        inner = [(cx + (q[0] - cx) * 0.55, y + 1.66 + (q[1] - y - 1.66) * 0.55, zb + 0.022) for q in ring]
        for j in range(10):
            k = (j + 1) % 10
            p.face([ring[j], ring[k], inner[k], inner[j]], "dark", 1, (0, 0, 1))
    for sx in (-1, 1):
        r = 0.12
        lathe(p, (sx * 0.85, y, zf - 0.35), [
            (0.0, r + 0.02, False), (0.08, r + 0.02, False), (0.1, r, False),
            (0.5, r * 0.97, True), (0.56, r * 0.97, False),       # carved band
            (1.2, r * 0.93, True), (1.38, r * 0.93, False),       # carved band
            (1.95, r * 0.9, False), (2.0, r * 0.72, False),        # neck
            (2.12, r * 1.05, False), (2.26, r * 0.95, False),      # the knob
            (2.34, r * 0.55, False), (2.38, 0.0, False),
        ], sides=10, key="wood", tone=1)


# ------------------------------------------------------------ build

def build():
    for o in list(bpy.data.objects):
        if o.name.startswith("hall_") or o.name in ("Cube",):
            bpy.data.objects.remove(o)
    shell = Piece("hall_shell")
    for side in (-1, 1):
        long_wall(shell, side)
    for end in (-1, 1):
        end_wall(shell, end)
    door(shell)
    frame(shell)
    roof(shell)
    high_seat(shell)
    patch = Piece("hall_roof_patch")
    roof(patch, patch=True)
    return shell.finish(), patch.finish()


if __name__ == "__main__":
    shell_obj, patch_obj = build()
    if bpy.app.background or "--export" in args:
        out = os.path.join(palette.ROOT, "assets", "blender")
        palette.export(shell_obj, os.path.join(out, "hall_shell.glb"), rays=24, reach=0.9)
        palette.export(patch_obj, os.path.join(out, "hall_roof_patch.glb"), rays=24, reach=0.9)
    if "--blend" in args:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.path.dirname(__file__), "hall.blend"))
