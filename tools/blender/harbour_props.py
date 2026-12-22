"""The sky-harbour kit (chapter 2 "The Ascent": the harbour gate over the
Eagle's Field and the foot of the bridge up to Golfhalla), modelled in
Blender (palette low-poly), replacing the grey-box boxes that
scripts/scenery/fleet_course.gd (`_harbour`) draws when these are missing.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/harbour_props.py -- [--blend] [--only=name,name]
  (or `python3 tools/blender/harbour_props.py -- ...` with the bpy module)

Writes into assets/blender/, in the gate's frame (x across, y up, +z out
over the field, -z on towards Golfhalla):
  harbour_gate    the wall between the towers: 9.5 m long (x -4.75 to 4.75),
        GATE_THICK through, GATE_TOP (6 m) high, the arched doorway DOOR_W
        wide and DOOR_H high at its middle. Origin: the middle of the
        doorway's sill. Its top is flat: the Wind-Eagle perches there.
  harbour_tower   a gate tower from 8 m under the field to its roof. Origin:
        its middle at the field's height; 4.5 m square.
  harbour_shaft   8 m of tower under that (origin its top's middle), stacked
        down into the sky.
  harbour_apron   the stone apron behind the gate, 19 x 10.2 m, 1.2 m
        thick, a parapet round it open to the bridge, two standing stones
        at the bridge's foot. Origin: the middle of its top; +z to the gate.
  harbour_span    6 m of the bridge (z -3 to 3), 7 m wide, 0.9 m thick, a
        parapet each side. Origin: the middle of its top. FleetCourse lays
        them end to end along each span, stretched a little to fit.
Keep the sizes in step with fleet_course.gd (GATE_DOOR, WindEagle.PERCH and
POST, `_harbour`): the walls a walker meets and the floors are the game's.

Rules (Casey): stone, wood and iron tones; no bright paint, no glow.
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
rng.seed(77)
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

GATE_HALF = 4.75
GATE_THICK = 1.1
GATE_TOP = 6.0
DOOR_W, DOOR_H = 2.4, 3.0
TOWER = 2.25        # half a tower's side
STONES = (2, 2, 2, 2, 2, 1, 2, 2, 3)   # mostly one tone: a wall, not a patchwork


def stick(p, a, b, w, h, key, tone, caps=False):
    """A plain four-sided block from a to b: w across, h up."""
    a, b = Vector(a), Vector(b)
    side, up = hall.frame_of(b - a)
    rings = [[tuple(m + side * u + up * v) for u, v in ((w / 2, h / 2), (w / 2, -h / 2), (-w / 2, -h / 2), (-w / 2, h / 2))] for m in (a, b)]
    return p.loft(rings, [(key, tone)], caps)


def box(p, lo, hi, key, tone, top=None):
    """A box from corner lo to corner hi; `top` gives its top another (key, tone)."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    for pts, tw in (([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], (0, 0, 1)),
                    ([(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0)], (0, 0, -1)),
                    ([(x1, y0, z0), (x1, y0, z1), (x1, y1, z1), (x1, y1, z0)], (1, 0, 0)),
                    ([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], (-1, 0, 0))):
        p.face(pts, key, tone, tw)
    k, t = top or (key, max(0, tone - 1))
    p.face([(x0, y1, z0), (x1, y1, z0), (x1, y1, z1), (x0, y1, z1)], k, t, (0, 1, 0))


def ashlar(p, at, toward, spans, v0, v1, course, wide, key="stone", tones=STONES):
    """A dressed stone face: courses of blocks, each a quad of its own tone.
    at(u, v) -> the point; spans(va, vb) -> the [(u from, u to)] the course
    between those heights covers."""
    v, row = v0, 0
    while v < v1 - 1e-6:
        vb = min(v + course, v1)
        if v1 - vb < course * 0.3:
            vb = v1
        for a, b in spans(v, vb):
            u = a - (wide * 0.5 if row % 2 else 0.0)
            while u < b - 1e-6:
                ub = u + wide * rng.uniform(0.8, 1.25)
                if b - ub < wide * 0.35:
                    ub = b
                ua = max(u, a)
                if ub - ua > 0.02:
                    p.face([at(ua, v), at(ub, v), at(ub, vb), at(ua, vb)], key, rng.choice(tones), toward)
                u = ub
        v, row = vb, row + 1


def point_top(p, lo, hi, rise, key, tone):
    """A low pyramid on the box top lo..hi (x, z corners at height lo[1])."""
    (x0, y, z0), (x1, _, z1) = lo, hi
    tip = ((x0 + x1) / 2, y + rise, (z0 + z1) / 2)
    for a, b, tw in (((x0, y, z1), (x1, y, z1), (0, 0.5, 1)), ((x1, y, z0), (x0, y, z0), (0, 0.5, -1)),
                     ((x1, y, z1), (x1, y, z0), (1, 0.5, 0)), ((x0, y, z0), (x0, y, z1), (-1, 0.5, 0))):
        p.face([a, b, tip], key, tone, tw)


# ------------------------------------------------------------ the gate

def gate():
    p = Piece("harbour_gate")
    hz = GATE_THICK / 2
    r = DOOR_W / 2
    spring = DOOR_H - r     # where the arch springs from its jambs
    ring = 0.52             # the arch stones' depth

    def opening(va, vb):
        if va >= DOOR_H:
            return [(-GATE_HALF, GATE_HALF)]
        e = r if va < spring else math.sqrt(max(r * r - (va - spring) ** 2, 0.0))
        return [(-GATE_HALF, -e), (e, GATE_HALF)]

    for sz in (1, -1):
        ashlar(p, lambda u, v: (u, v, sz * hz), (0, 0, sz), opening, 0.0, GATE_TOP, 0.46, 0.95)
        # A plinth course and the cornice the Eagle's perch rests on.
        for sx in (1, -1):
            stick(p, (sx * (r + ring), 0.19, sz * (hz + 0.05)), (sx * GATE_HALF, 0.19, sz * (hz + 0.05)), 0.10, 0.38, "stone", 2)
        stick(p, (-GATE_HALF, GATE_TOP - 0.2, sz * (hz + 0.07)), (GATE_HALF, GATE_TOP - 0.2, sz * (hz + 0.07)), 0.14, 0.4, "stone", 0)
        stick(p, (-GATE_HALF, GATE_TOP - 0.52, sz * (hz + 0.035)), (GATE_HALF, GATE_TOP - 0.52, sz * (hz + 0.035)), 0.07, 0.16, "stone", 1)
    p.face([(-GATE_HALF, GATE_TOP, -hz - 0.14), (GATE_HALF, GATE_TOP, -hz - 0.14), (GATE_HALF, GATE_TOP, hz + 0.14), (-GATE_HALF, GATE_TOP, hz + 0.14)],
           "flag", 1, (0, 1, 0))
    # The doorway's stones run through the wall and stand a little proud of
    # both faces: jambs up to the springing, then the arch, a keystone on top.
    oz = hz + 0.08
    for sx in (1, -1):
        y = 0.0
        k = 0
        while y < spring - 1e-6:
            yb = min(y + 0.45, spring)
            deep = ring + (0.12 if k % 2 else 0.0)
            box(p, (min(sx * r, sx * (r + deep)), y, -oz), (max(sx * r, sx * (r + deep)), yb, oz), "stone", k % 2, top=("stone", 2))
            y, k = yb, k + 1
    n = 11
    for i in range(n):
        a0, a1 = math.pi * i / n, math.pi * (i + 1) / n
        key = i == n // 2
        ro = r + ring + (0.22 if key else 0.0)
        z = oz + (0.07 if key else 0.0)
        rings = []
        for a in (a0, a1):
            c, s = math.cos(a), math.sin(a)
            rings.append([(c * r, spring + s * r, -z), (c * ro, spring + s * ro, -z), (c * ro, spring + s * ro, z), (c * r, spring + s * r, z)])
        p.loft(rings, [("stone", 0 if key else (i % 2))])
    return p.finish()


# ------------------------------------------------------------ the towers

def tower_faces(p, y0, y1, course, wide):
    t = TOWER
    for (ax, az), (bx, bz), tw in (((-t, t), (t, t), (0, 0, 1)), ((t, -t), (-t, -t), (0, 0, -1)),
                                   ((t, t), (t, -t), (1, 0, 0)), ((-t, -t), (-t, t), (-1, 0, 0))):
        ashlar(p, lambda u, v: (ax + (bx - ax) * u / (2 * t), v, az + (bz - az) * u / (2 * t)), tw,
               lambda va, vb: [(0.0, 2 * t)], y0, y1, course, wide)


def tower_piers(p, y0, y1, parts):
    """A pier up each corner, standing a hand proud of the faces."""
    t = TOWER - 0.06
    step = (y1 - y0) / parts
    for sx in (1, -1):
        for sz in (1, -1):
            for k in range(parts):
                stick(p, (sx * t, y0 + step * k, sz * t), (sx * t, y0 + step * (k + 1), sz * t), 0.62, 0.62, "stone", 1)


def tower():
    p = Piece("harbour_tower")
    t = TOWER
    body = 13.0
    tower_faces(p, -8.0, body, 0.65, 1.2)
    tower_piers(p, -8.0, body, 4)
    # A string course, and arrow slits on every face.
    for y in (8.2,):
        for a, b in (((-t, y, t + 0.05), (t, y, t + 0.05)), ((-t, y, -t - 0.05), (t, y, -t - 0.05)),
                     ((t + 0.05, y, -t), (t + 0.05, y, t)), ((-t - 0.05, y, -t), (-t - 0.05, y, t))):
            stick(p, a, b, 0.10, 0.22, "stone", 0)
    for y in (4.6, 10.2):
        for sx, sz in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            o = t + 0.015
            if sx == 0:
                p.face([(-0.09, y, sz * o), (0.09, y, sz * o), (0.09, y + 1.5, sz * o), (-0.09, y + 1.5, sz * o)], "dark", 1, (0, 0, sz))
            else:
                p.face([(sx * o, y, -0.09), (sx * o, y, 0.09), (sx * o, y + 1.5, 0.09), (sx * o, y + 1.5, -0.09)], "dark", 1, (sx, 0, 0))
    # The head: corbelled out, a parapet with merlons, a steep timber roof.
    w = t + 0.45
    sq = lambda h, y: [(-h, y, -h), (h, y, -h), (h, y, h), (-h, y, h)]  # noqa: E731
    p.loft([sq(t, body), sq(w, body + 0.5), sq(w, body + 1.3)], [("stone", 2), ("stone", 1)], caps=False)
    p.face(sq(w, body + 1.3), "flag", 2, (0, 1, 0))
    m, mh = 0.9, 0.62
    spots = [(-w, -w), (w - m, -w), (-w, w - m), (w - m, w - m)]
    for u in (-1.45, 0.55):
        spots += [(u, -w), (u, w - 0.42), (-w, u), (w - 0.42, u)]
    for i, (x, z) in enumerate(spots):
        dx, dz = (m, m) if i < 4 else ((m, 0.42) if i % 4 in (0, 1) else (0.42, m))
        box(p, (x, body + 1.3, z), (x + dx, body + 1.3 + mh, z + dz), "stone", 1)
    eave, tip = body + 1.45, body + 6.2
    h = w - 0.5
    mid = (eave + tip) * 0.42
    p.loft([sq(h, eave), sq(h * 0.55, mid), sq(0.05, tip)], [("wood_dark", 2), ("wood_dark", 1)], caps=False)
    stick(p, (0, tip - 0.1, 0), (0, tip + 0.9, 0), 0.07, 0.07, "iron", 2, caps=True)
    return p.finish()


def shaft():
    p = Piece("harbour_shaft")
    tower_faces(p, -8.0, 0.0, 1.0, 1.6)
    tower_piers(p, -8.0, 0.0, 2)
    return p.finish()


# ------------------------------------------------------------ apron and bridge

def parapet(p, a, b, posts=True):
    """A low wall with a coping from a to b (x, z at the walk's height 0),
    a post at each end."""
    (ax, az), (bx, bz) = a, b
    stick(p, (ax, 0.36, az), (bx, 0.36, bz), 0.34, 0.72, "stone", 2, caps=True)
    stick(p, (ax, 0.78, az), (bx, 0.78, bz), 0.46, 0.12, "stone", 0, caps=True)
    if posts:
        for x, z in (a, b):
            post(p, x, z)


def post(p, x, z, tall=1.15, half=0.28):
    box(p, (x - half, 0.0, z - half), (x + half, tall, z + half), "stone", 1)
    point_top(p, (x - half, tall, z - half), (x + half, tall, z + half), 0.22, "stone", 0)


def apron():
    p = Piece("harbour_apron")
    hx, hz, deep = 9.5, 5.1, 1.2
    # Paving: big flags, a tone apart here and there.
    nx, nz = 10, 6
    for i in range(nx):
        for j in range(nz):
            x0, x1 = -hx + 2 * hx * i / nx, -hx + 2 * hx * (i + 1) / nx
            z0, z1 = -hz + 2 * hz * j / nz, -hz + 2 * hz * (j + 1) / nz
            p.face([(x0, 0, z0), (x1, 0, z0), (x1, 0, z1), (x0, 0, z1)], "flag", rng.choice([1, 1, 1, 2]), (0, 1, 0))
    for (ax, az), (bx, bz), tw in (((hx, hz), (hx, -hz), (1, 0, 0)), ((-hx, -hz), (-hx, hz), (-1, 0, 0)),
                                   ((hx, -hz), (-hx, -hz), (0, 0, -1)), ((-hx, hz), (hx, hz), (0, 0, 1))):
        ln = math.hypot(bx - ax, bz - az)
        ashlar(p, lambda u, v: (ax + (bx - ax) * u / ln, v, az + (bz - az) * u / ln), tw, lambda va, vb: [(0.0, ln)], -deep, 0.0, 0.6, 1.5)
    p.face([(-hx, -deep, -hz), (hx, -deep, -hz), (hx, -deep, hz), (-hx, -deep, hz)], "stone", 3, (0, -1, 0))
    # The parapet: down both sides from the towers' backs, along the far
    # edge either side of the bridge's 7 m mouth.
    back = 1.6
    for sx in (1, -1):
        x = sx * (hx - 0.25)
        parapet(p, (x, back), (x, -hz + 0.25))
        post(p, x, (back - hz + 0.25) / 2)
        parapet(p, (x, -hz + 0.25), (sx * 4.3, -hz + 0.25), posts=False)
        post(p, sx * 6.9, -hz + 0.25)
        # A standing stone at the bridge's foot: tall, drawn in, a carved band.
        cx, cz = sx * 4.3, -hz + 0.3
        sizes = ((0.0, 0.50, 0.40), (1.3, 0.46, 0.36), (1.42, 0.42, 0.33), (1.74, 0.42, 0.33), (1.86, 0.44, 0.34), (3.4, 0.30, 0.24), (3.75, 0.10, 0.08))
        rings = [[(cx - a, y, cz - b), (cx + a, y, cz - b), (cx + a, y, cz + b), (cx - a, y, cz + b)] for y, a, b in sizes]
        p.loft(rings, [("stone", 1), ("stone", 3), ("stone", 2), ("stone", 3), ("stone", 1), ("stone", 1)])
    return p.finish()


def span():
    p = Piece("harbour_span")
    hx, hz, deep = 3.5, 3.0, 0.9
    for x0, x1, tone in ((-hx, -1.2, 1), (-1.2, 1.2, 0), (1.2, hx, 1)):
        p.face([(x0, 0, -hz), (x1, 0, -hz), (x1, 0, hz), (x0, 0, hz)], "flag", tone, (0, 1, 0))
    for sx in (1, -1):
        p.face([(sx * hx, -deep, -hz), (sx * hx, -deep, hz), (sx * hx, 0, hz), (sx * hx, 0, -hz)], "stone", 1, (sx, 0, 0))
        x = sx * (hx - 0.2)
        stick(p, (x, 0.36, -hz), (x, 0.36, hz), 0.30, 0.72, "stone", 2)
        stick(p, (x, 0.78, -hz), (x, 0.78, hz), 0.42, 0.12, "stone", 0)
        post(p, x, 0.0, 1.1, 0.25)
        # A corbel under the post.
        stick(p, (sx * (hx + 0.12), -deep, 0.0), (sx * (hx + 0.12), -0.1, 0.0), 0.5, 0.24, "stone", 2, caps=True)
    p.face([(-hx, -deep, -hz), (hx, -deep, -hz), (hx, -deep, hz), (-hx, -deep, hz)], "stone", 3, (0, -1, 0))
    return p.finish()


# ------------------------------------------------------------ build

BUILDERS = {
    "harbour_gate": gate,
    "harbour_tower": tower,
    "harbour_shaft": shaft,
    "harbour_apron": apron,
    "harbour_span": span,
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
            # (They hang in the sky: no ground plane in their baked shading,
            # but the gate and the apron's parapet stand on a floor at 0.)
            palette.export(obj, os.path.join(out, n + ".glb"), rays=32, reach=0.6, ground=n in ("harbour_gate", "harbour_apron", "harbour_span"))
    if "--blend" in args:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.path.dirname(__file__), "harbour_props.blend"))
