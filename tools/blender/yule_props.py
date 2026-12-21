"""Props for the Christmas bonus chapter "The Longest Night" (Holly Haven), in
the palette low-poly style, at a higher budget than the earlier kits: bevelled
edges, real silhouettes and modelled snow caps (1,500 to 4,000 triangles for
ordinary props, up to 8,000 for the two hero pieces).

Built, rendered and exported by yule_build.py (which also takes the buildings
and hero pieces from yule_buildings.py); this file is the modelling kit and
the forest, village and festive props. Pieces are in Godot coordinates, front
to -Z, origin on the ground at the middle.

Rules (Casey): Christmas, not viking; warm and handmade, not a casino. Snow
lies on everything as a modelled cap, never as a flat tint. Lit windows and
candle flames are the only glow. Nothing is a plain box.
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece, G, beam, frame_of, section  # noqa: E402

rng = hall.rng
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDERS = os.path.join(os.path.dirname(__file__), "yule_renders")
TAU = math.tau


# ================================================================ helpers

def V(*a):
    return Vector(a[0]) if len(a) == 1 else Vector(a)


def stamp(p, build, yaw=0.0, at=(0.0, 0.0, 0.0)):
    """Builds a part in its own space with build(piece) and sets it into p,
    turned `yaw` about Y (as Godot's Basis(UP, yaw): a part facing -Z faces
    -X at a quarter turn) and moved to `at`."""
    q = Piece("stamp")
    build(q)
    me = bpy.data.meshes.new("stamp")
    q.bm.to_mesh(me)
    q.bm.free()
    me.transform(Matrix.Translation(G(*at)) @ Matrix.Rotation(yaw, 4, "Z"))
    remap = []
    for name in q.mats:
        key, _, tone = name.partition(":")
        remap.append(p.mi(key, int(tone)))
    before = len(p.bm.faces)
    p.bm.from_mesh(me)
    for f in list(p.bm.faces)[before:]:
        f.material_index = remap[f.material_index]
    bpy.data.meshes.remove(me)


def bar(p, a, b, w, t, key, tone=1):
    """A plain square-edged bar a to b (12 triangles): on a part that faces
    -Z, w is its depth and t the thickness you see."""
    a, b = Vector(a), Vector(b)
    side, up = frame_of(b - a)
    rs = [[tuple(q + side * sx * w / 2 + up * sy * t / 2) for sx, sy in ((1, 1), (1, -1), (-1, -1), (-1, 1))] for q in (a, b)]
    return p.loft(rs, [(key, tone)])


def tones_by_normal(p, faces, key, tones=(0, 1, 2)):
    """Colour faces of one material light to dark by how far they face up
    (top, side, underside): the hand-shaded look of every snow cap."""
    for f in faces:
        f.normal_update()
        up = f.normal.z
        f.material_index = p.mi(key, tones[0] if up > 0.55 else (tones[1] if up > -0.25 else tones[2]))
    return faces


def ring(c, r, y, n, rot=0.0, wob=0.0, rz=None):
    """A flat ring of n Godot points round (c.x, y, c.z); rz for an ellipse."""
    rz = r if rz is None else rz
    out = []
    for j in range(n):
        a = rot + TAU * j / n
        k = 1.0 + (rng.uniform(-wob, wob) if wob else 0.0)
        out.append((c[0] + math.cos(a) * r * k, y, c[2] + math.sin(a) * rz * k))
    return out


def tube(p, pts, r, key, tone, sides=6, caps=True, plane=None):
    """A round bar through Godot points; r a number or one radius a point.
    plane: the normal of the plane a curved path lies in, which keeps the
    rings from twisting round a bend."""
    rings = []
    for i, q in enumerate(pts):
        q = Vector(q)
        a = Vector(pts[max(i - 1, 0)])
        b = Vector(pts[min(i + 1, len(pts) - 1)])
        if plane is None:
            side, up = frame_of(b - a)
        else:
            side = Vector(plane).normalized()
            up = side.cross((b - a).normalized()).normalized()
        rr = r[i] if isinstance(r, (list, tuple)) else r
        rings.append([tuple(q + (side * math.cos(TAU * j / sides) + up * math.sin(TAU * j / sides)) * rr)
                      for j in range(sides)])
    return p.loft(rings, [(key, tone)] * (len(rings) - 1), caps=caps)


def ball(p, c, r, key, tone=1, sub=2, sy=1.0, sz=1.0, jit=0.0, shade=True):
    """A faceted ball (icosphere), optionally squashed (sy up, sz deep) and
    lumpy; with `shade` its top faces are a tone lighter, its underside darker."""
    res = bmesh.ops.create_icosphere(p.bm, subdivisions=sub, radius=1.0)
    xf = Matrix.Translation(G(*c)) @ Matrix.Rotation(rng.uniform(0, TAU), 4, "Z") @ Matrix.Diagonal((r, r * sz, r * sy, 1.0))
    bmesh.ops.transform(p.bm, matrix=xf, verts=res["verts"])
    if jit:
        for v in res["verts"]:
            v.co += Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * r * jit
    faces = list({f for v in res["verts"] for f in v.link_faces})
    for f in faces:
        f.normal_update()
        t = tone
        if shade:
            t = max(0, tone - 1) if f.normal.z > 0.5 else (min(3, tone + 1) if f.normal.z < -0.35 else tone)
        f.material_index = p.mi(key, t)
    return faces


def box(p, c, size, key, tone=1, yaw=0.0, top=None, tilt=(0.0, 0.0)):
    """A plain square-edged box standing on c (12 triangles): for parts too
    small for a chamfer to show."""
    w, h, d = size
    ca, sa = math.cos(yaw), math.sin(yaw)
    rings = [[(c[0] + u * ca - v * sa + tilt[0] * t, c[1] + h * t, c[2] + u * sa + v * ca + tilt[1] * t)
              for u, v in ((w / 2, d / 2), (w / 2, -d / 2), (-w / 2, -d / 2), (-w / 2, d / 2))] for t in (0.0, 1.0)]
    faces = p.loft(rings, [(key, tone)])
    if top:
        faces[-1].material_index = p.mi(*top)
    return faces


def gem(p, c, r, key, tone=1):
    """An eight-faced bead (a berry, a bulb): the cheapest round thing."""
    x, y, z = c
    mid = [(x + r, y, z), (x, y, z + r), (x - r, y, z), (x, y, z - r)]
    faces = []
    for j in range(4):
        faces.append(p.face([mid[j], mid[(j + 1) % 4], (x, y + r, z)], key, max(0, tone - 1)))
        faces.append(p.face([mid[j], mid[(j + 1) % 4], (x, y - r, z)], key, min(3, tone + 1)))
    bmesh.ops.recalc_face_normals(p.bm, faces=faces)
    return faces


def cbox(p, c, size, key, tone=1, ch=None, yaw=0.0, top=None, taper=1.0, tilt=(0.0, 0.0)):
    """A box with every edge chamfered, standing on c = (x, y of its
    underside, z); size (w along x, h, d along z); yaw about Y in radians;
    `top` another (key, tone) for the top face; taper narrows the top;
    tilt leans the top by (dx, dz) metres."""
    w, h, d = size
    ch = min(w, h, d) * 0.14 if ch is None else ch
    ca, sa = math.cos(yaw), math.sin(yaw)

    def at(y, inset, k):
        pts = []
        t = y / h if h else 0.0
        for u, v in section((w - 2 * inset) * k, (d - 2 * inset) * k, ch):
            pts.append((c[0] + u * ca - v * sa + tilt[0] * t, c[1] + y, c[2] + u * sa + v * ca + tilt[1] * t))
        return pts

    rings = [at(0, ch, 1.0), at(ch, 0, 1.0), at(h - ch, 0, taper), at(h, ch, taper)]
    mats = [(key, min(3, tone + 1)), (key, tone), top or (key, max(0, tone - 1))]
    return p.loft(rings, mats)


def pillow(p, c, w, d, h, yaw=0.0, key="snow", lumps=0.06, n=12, flat=0.55):
    """A soft cap of lying snow on c = (x, y of what it lies on, z): a rounded
    w x d footprint rising to h, a little lumpy, shaded by its normals."""
    ca, sa = math.cos(yaw), math.sin(yaw)
    rings = []
    for y, k in ((-0.01, 1.0), (h * 0.45, 0.97), (h * 0.85, 0.78), (h, flat * 0.75)):
        r = []
        for j in range(n):
            a = TAU * j / n
            # A superellipse: square-ish with round corners.
            cx, sx = math.cos(a), math.sin(a)
            u = math.copysign(abs(cx) ** 0.6, cx) * w / 2 * k * (1 + rng.uniform(-lumps, lumps))
            v = math.copysign(abs(sx) ** 0.6, sx) * d / 2 * k * (1 + rng.uniform(-lumps, lumps))
            r.append((c[0] + u * ca - v * sa, c[1] + y + (rng.uniform(-lumps, lumps) * h if y > 0 else 0.0),
                      c[2] + u * sa + v * ca))
        rings.append(r)
    return tones_by_normal(p, p.loft(rings, [(key, 1)]), key)


def drift(p, c, r, h, key="snow", sub=2):
    """A low mound of snow on the ground (half a squashed lumpy ball)."""
    return tones_by_normal(p, ball(p, (c[0], c[1] - h * 0.15, c[2]), r, key, 1, sub=sub, sy=h / r, jit=0.05, shade=False), key)


def cone(p, c, r, h, key, tone=1, sides=6, tip=(0.0, 0.0)):
    """A pointed cone standing on c (h below zero hangs: an icicle)."""
    base = ring(c, r, c[1], sides)
    apex = (c[0] + tip[0], c[1] + h, c[2] + tip[1])
    faces = []
    for j in range(sides):
        f = p.face([base[j], base[(j + 1) % sides], apex], key, tone)
        faces.append(f)
    faces.append(p.face(base, key, min(3, tone + 1)))
    bmesh.ops.recalc_face_normals(p.bm, faces=faces)
    return faces


def swag(a, b, sag, n=8):
    """Points of a hanging line from a to b (Godot), sagging by `sag`."""
    a, b = Vector(a), Vector(b)
    return [tuple(a.lerp(b, i / n) - Vector((0, sag * math.sin(math.pi * i / n), 0))) for i in range(n + 1)]


def garland(p, pts, r=0.07, key="pine", baubles=(), bows=(), plane=None, sides=6):
    """A rope of greenery through pts: a lumpy tube in two greens, with
    baubles (list of (index, key)) hung under it and bows at given indices."""
    rs = [r * rng.uniform(0.8, 1.2) for _ in pts]
    faces = tube(p, pts, rs, key, 1, sides=sides, plane=plane)
    for f in faces:
        f.normal_update()
        f.material_index = p.mi(key, 0 if f.normal.z > 0.4 else (1 if rng.random() < 0.6 else 2))
    for i, k in baubles:
        q = Vector(pts[i]) - Vector((0, r * 1.5, 0))
        bauble(p, tuple(q), r * 0.75, k)
    for i in bows:
        bow(p, pts[i], r * 2.6)


def bauble(p, c, r, key):
    """A glass ball ornament with a little gold cap (rounder when big)."""
    if r < 0.05:
        return gem(p, c, r * 1.15, key, 1)
    ball(p, c, r, key, 1, sub=2 if r > 0.085 else 1)
    cone(p, (c[0], c[1] + r * 0.85, c[2]), r * 0.3, r * 0.45, "gold", 1, sides=4)


def striped_tube(p, pts, r, key_a, key_b, sides=8, shift=1, width=3, plane=None):
    """A tube painted in a helix of two colours (a candy cane): each ring of
    faces steps the stripe one face round."""
    faces = tube(p, pts, r, key_a, 1, sides=sides, plane=plane)
    for i in range(len(pts) - 1):
        for j in range(sides):
            if (j + i * shift) % sides < width:
                faces[i * sides + j].material_index = p.mi(key_b, 1)
    return faces


def bow(p, c, s, key="paint_red", face=(0, 0, -1), flat=False):
    """A ribbon bow about s wide at c: two open loops, a knot and two tails.
    It faces `face`; flat lays the tails along a lid instead of hanging."""
    c = Vector(c)
    f = Vector(face).normalized()
    upv = Vector((0, 1, 0))
    side = f.cross(upv).normalized()
    out = (upv * (0.9 if flat else 1.0) + f * (0.25 if flat else 0.6)).normalized()
    for sgn in (-1, 1):
        sd = side * sgn
        loop = [c, c + sd * 0.3 * s + out * 0.2 * s, c + sd * 0.54 * s + out * 0.08 * s, c + sd * 0.3 * s - out * 0.08 * s, c]
        tube(p, [tuple(q) for q in loop], [s * 0.05, s * 0.08, s * 0.09, s * 0.075, s * 0.05], key, 1, sides=4, caps=False, plane=tuple(f.cross(sd)))
        if flat:
            tail = [c, c + sd * 0.22 * s + f * 0.25 * s - upv * 0.03 * s, c + sd * 0.34 * s + f * 0.5 * s - upv * 0.05 * s]
        else:
            tail = [c, c + sd * 0.16 * s - upv * 0.3 * s + f * 0.05 * s, c + sd * 0.28 * s - upv * 0.58 * s + f * 0.08 * s]
        tube(p, [tuple(q) for q in tail], [s * 0.05, s * 0.065, s * 0.08], key, 2, sides=3)
    gem(p, tuple(c + f * s * 0.03 + out * s * 0.03), s * 0.12, key, 1)


def wreath(p, c, r, face=(0, 0, -1), thick=None, berries=6, with_bow=True, n=11, sides=5):
    """A ring of greenery standing against a wall at c, facing `face`."""
    c = Vector(c)
    f = Vector(face).normalized()
    side = f.cross(Vector((0, 1, 0))).normalized()
    thick = r * 0.26 if thick is None else thick
    upv = Vector((0, 1, 0))
    rings = []
    for i in range(n):
        a = TAU * i / n
        radial = side * math.cos(a) + upv * math.sin(a)
        rr = thick * rng.uniform(0.85, 1.15)
        rings.append([tuple(c + radial * r + (radial * math.cos(TAU * j / sides) + f * math.sin(TAU * j / sides)) * rr) for j in range(sides)])
    faces = p.loft(rings + [rings[0]], [("pine", 1)], caps=False)
    for fc in faces:
        fc.normal_update()
        fc.material_index = p.mi("pine", rng.choice((0, 1, 1, 2)))
    for i in range(berries):
        a = TAU * (i + 0.35) / berries + rng.uniform(-0.2, 0.2)
        q = c + (side * math.cos(a) + Vector((0, 1, 0)) * math.sin(a)) * r + f * thick * 0.8
        gem(p, tuple(q), thick * 0.34, "paint_red", 1)
    if with_bow:
        bow(p, tuple(c - Vector((0, r, 0)) + f * thick * 0.9), r * 0.95, face=tuple(f))


def stick(p, a, b, r, key="wood_dark", tone=1, sides=6, r1=None):
    """A straight round bar a to b (a post, a rail, a twig arm)."""
    r1 = r if r1 is None else r1
    a, b = Vector(a), Vector(b)
    return tube(p, [tuple(a), tuple(a.lerp(b, 0.5)), tuple(b)], [r, (r + r1) / 2, r1], key, tone, sides=sides)


def plank(p, a, b, w, t, key="wood", tone=1, wob=0.006):
    """A sawn board a to b: w wide (across), t thick (up), chamfered."""
    return beam(p, a, b, w, t, key, tone, wobble=wob, rings=3)


def snow_on_bar(p, a, b, w, h=0.07):
    """Snow lying along the top of a rail or beam a to b (Godot points)."""
    a, b = Vector(a), Vector(b)
    d = b - a
    side, up = frame_of(d)
    if up.y < 0:
        up = -up
    n = max(3, int(d.length / 0.35))
    rings = []
    for i in range(n + 1):
        t = i / n
        mid = a + d * t
        hh = h * (0.35 if i in (0, n) else rng.uniform(0.75, 1.25))
        ww = w * (0.7 if i in (0, n) else rng.uniform(0.92, 1.12))
        rings.append([tuple(mid - side * ww / 2), tuple(mid - side * ww * 0.36 + up * hh * 0.8), tuple(mid + up * hh),
                      tuple(mid + side * ww * 0.36 + up * hh * 0.8), tuple(mid + side * ww / 2)])
    return tones_by_normal(p, p.loft(rings, [("snow", 1)]), "snow")


def candle(p, c, h=0.16, r=0.022, lit=True):
    """A wax candle standing on c with a small flame."""
    faces = p.loft([ring(c, r, c[1], 6), ring(c, r, c[1] + h, 6)], [("wax", 1)])
    if lit:
        cone(p, (c[0], c[1] + h + 0.004, c[2]), r * 0.95, r * 4.2, "flame", 0, sides=5)
        ball(p, (c[0], c[1] + h + r * 0.9, c[2]), r * 0.75, "flame_core", 0, sub=1, shade=False)
    return faces


# ================================================================ forest

def pine_tree(p, base, h, r, tiers, n=10, trunk=0.14, snow=1.0, lean=0.0):
    """A snow-laden pine: a tapering trunk and `tiers` skirts of drooping
    boughs (a zig-zag hem of tips), each carrying its own cap of snow whose
    lower edge wanders between the tips."""
    bx, by, bz = base
    th = h * trunk
    tr = h * 0.032 + 0.04
    rot0 = rng.uniform(0, TAU)
    trunk_rings = [ring((bx, 0, bz), tr * k, by + y, 7, rot0) for y, k in ((0, 1.35), (th * 0.4, 1.0), (th + 0.3 * (h - th), 0.6))]
    p.loft(trunk_rings, [("wood_dark", 1), ("wood_dark", 2)])
    span = h - th
    for i in range(tiers):
        t = i / tiers
        y0 = by + th + span * t * 0.94
        th_i = span / tiers * (1.75 if i < tiers - 1 else 1.3)
        rr = r * (1.0 - t) ** 0.9 + r * 0.06
        m = n * 2
        rot = rot0 + i * 0.55
        ox, oz = lean * t * h, 0.0
        hem, mid, top, s_hem, s_mid, s_top = [], [], [], [], [], []
        for j in range(m):
            a = rot + TAU * j / m
            tip = j % 2 == 0
            k = (1.0 if tip else 0.68) * rng.uniform(0.92, 1.08)
            dy = -rr * (0.2 if tip else 0.05) * rng.uniform(0.7, 1.3)
            ca, sa = math.cos(a), math.sin(a)
            hem.append((bx + ox + ca * rr * k, y0 + dy, bz + oz + sa * rr * k))
            mid.append((bx + ox + ca * rr * 0.55, y0 + th_i * 0.36, bz + oz + sa * rr * 0.55))
            top.append((bx + ox + ca * rr * 0.1, y0 + th_i, bz + oz + sa * rr * 0.1))
            # Snow: out over the tips, pulled back between them.
            sk = k * (1.03 if tip else 0.62) if rng.random() < 0.82 else k * 0.5
            lift = 0.035 + rr * 0.03
            s_hem.append((bx + ox + ca * rr * sk, y0 + dy * (1.0 if tip else 0.2) + lift + (0.0 if tip else th_i * 0.16), bz + oz + sa * rr * sk))
            s_mid.append((bx + ox + ca * rr * 0.6, y0 + th_i * 0.36 + lift * 1.6, bz + oz + sa * rr * 0.6))
            s_top.append((bx + ox + ca * rr * 0.13, y0 + th_i + lift, bz + oz + sa * rr * 0.13))
        faces = p.loft([hem, mid, top], [("pine", 1), ("pine", 1)], caps=False)
        for f in faces:
            f.normal_update()
            f.material_index = p.mi("pine", rng.choice((1, 1, 2)))
        p.face(hem, "pine", 3, (0, -1, 0))
        if snow > 0:
            sf = p.loft([s_hem, s_mid, s_top], [("snow", 1)], caps=False)
            tones_by_normal(p, sf, "snow", (0, 1, 2))
            sf.append(p.face(s_top, "snow", 0, (0, 1, 0)))
    return h


def yule_pine_small():
    p = Piece("yule_pine_small")
    pine_tree(p, (0, 0, 0), 3.0, 1.15, 4, n=8)
    drift(p, (0.2, 0, 0.1), 0.9, 0.16, sub=1)
    return p.finish()


def yule_pine_mid():
    p = Piece("yule_pine_mid")
    pine_tree(p, (0, 0, 0), 5.5, 1.9, 6, n=10)
    drift(p, (-0.3, 0, 0.2), 1.3, 0.2, sub=1)
    return p.finish()


def yule_pine_tall():
    p = Piece("yule_pine_tall")
    pine_tree(p, (0, 0, 0), 8.5, 2.6, 8, n=12, trunk=0.17, lean=0.012)
    drift(p, (0.4, 0, -0.2), 1.7, 0.24, sub=1)
    return p.finish()


def baubles_on_tree(p, base, h, r, tiers, trunk, count, keys, size=0.07, candles=0):
    """Ornaments hung at the bough tips of a pine built by pine_tree with the
    same numbers (placed on the cone it fills, not read back from the mesh)."""
    th = h * trunk
    span = h - th
    for i in range(count):
        t = rng.uniform(0.04, 0.9)
        a = rng.uniform(0, TAU)
        rr = (r * (1.0 - t) ** 0.9 + r * 0.06) * rng.uniform(0.78, 0.95)
        y = base[1] + th + span * t * 0.94 - 0.04
        q = (base[0] + math.cos(a) * rr, y, base[2] + math.sin(a) * rr)
        bauble(p, q, size * rng.uniform(0.85, 1.2), keys[i % len(keys)])
    for i in range(candles):
        t = (i + 0.5) / candles * 0.8 + 0.05
        a = i * 2.4
        rr = (r * (1.0 - t) ** 0.9 + r * 0.06) * 0.86
        y = base[1] + th + span * t * 0.94 + 0.05
        candle(p, (base[0] + math.cos(a) * rr, y, base[2] + math.sin(a) * rr), h=size * 2.2, r=size * 0.3)


def star(p, c, r, key="gold", depth=None, points=5):
    """A faceted star standing at c, facing front and back."""
    depth = r * 0.28 if depth is None else depth
    c = Vector(c)
    rim = []
    for i in range(points * 2):
        a = math.pi / 2 + TAU * i / (points * 2)
        rr = r if i % 2 == 0 else r * 0.45
        rim.append(c + Vector((math.cos(a) * rr, math.sin(a) * rr, 0)))
    faces = []
    for sgn in (-1, 1):
        apex = c + Vector((0, 0, sgn * depth))
        for i in range(points * 2):
            faces.append(p.face([tuple(rim[i]), tuple(rim[(i + 1) % (points * 2)]), tuple(apex)], key, 0 if i % 2 == 0 else 1))
    bmesh.ops.recalc_face_normals(p.bm, faces=faces)
    return faces


def yule_pine_decorated():
    """A little village tree: baubles, candles and a star, a tub for a foot."""
    p = Piece("yule_pine_decorated")
    cbox(p, (0, 0, 0), (0.5, 0.3, 0.5), "wood", 1, ch=0.04, taper=1.12)
    for y in (0.05, 0.22):
        tube(p, ring((0, 0, 0), 0.37 if y > 0.1 else 0.34, y, 9, rot=0.3)[:] + [ring((0, 0, 0), 0.37 if y > 0.1 else 0.34, y, 9, rot=0.3)[0]], 0.02, "iron", 1, sides=4)
    pillow(p, (0, 0.3, 0), 0.5, 0.5, 0.07)
    pine_tree(p, (0, 0.25, 0), 1.9, 0.72, 4, n=8, trunk=0.12, snow=1.0)
    baubles_on_tree(p, (0, 0.25, 0), 1.9, 0.72, 4, 0.12, 16, ["paint_red", "gold", "paint_blue", "paint_red", "gold"], size=0.05, candles=5)
    star(p, (0, 2.24, 0), 0.15)
    garland(p, [(math.cos(i * 0.7) * (0.66 - i * 0.045), 0.62 + i * 0.105, math.sin(i * 0.7) * (0.66 - i * 0.045)) for i in range(14)], r=0.022, key="gold")
    return p.finish()


def logs_stack(p, c, length, rows, r=0.11, axis="x"):
    """Split firewood stacked in rows (round backs, pale cut ends)."""
    y = c[1]
    for row, count in enumerate(rows):
        for i in range(count):
            off = (i - (count - 1) / 2) * r * 2.02 + rng.uniform(-0.01, 0.01)
            rr = r * rng.uniform(0.86, 1.08)
            ln = length * rng.uniform(0.9, 1.04)
            sh = rng.uniform(-0.04, 0.04)
            if axis == "x":
                a = (c[0] - ln / 2 + sh, y + rr, c[2] + off)
                b = (c[0] + ln / 2 + sh, y + rr, c[2] + off)
            else:
                a = (c[0] + off, y + rr, c[2] - ln / 2 + sh)
                b = (c[0] + off, y + rr, c[2] + ln / 2 + sh)
            faces = tube(p, [a, b], rr, "wood", 2, sides=7)
            for f in faces[-2:]:
                f.material_index = p.mi("wood", 0)
        y += r * 1.78


def yule_woodpile():
    """Firewood between two stakes under a thick cap of snow, an axe in the
    chopping block beside it."""
    p = Piece("yule_woodpile")
    for x in (-1.05, 1.05):
        for z in (-0.16, 0.16):
            stick(p, (x, 0, z), (x + rng.uniform(-0.03, 0.03), 1.25, z), 0.045, "wood_dark", 1)
    logs_stack(p, (0, 0.04, 0), 0.55, [9, 9, 8, 8, 7, 5], r=0.11, axis="z")
    pillow(p, (0, 1.08, 0), 2.1, 0.75, 0.3, lumps=0.09, n=14)
    for x in (-1.05, 1.05):
        for z in (-0.16, 0.16):
            ball(p, (x, 1.27, z), 0.07, "snow", 1, sub=1, sy=0.7)
    # Chopping block, axe, a few split logs in the snow.
    p.loft([ring((1.9, 0, 0.1), 0.3, 0.0, 9, wob=0.03), ring((1.9, 0, 0.1), 0.28, 0.48, 9, wob=0.03)], [("wood", 2)])
    p.face(ring((1.9, 0, 0.1), 0.26, 0.485, 9), "wood", 0, (0, 1, 0))
    stick(p, (1.82, 0.47, 0.1), (2.3, 1.05, 0.0), 0.022, "wood", 1)
    cbox(p, (1.8, 0.44, 0.1), (0.2, 0.14, 0.04), "iron", 1, ch=0.012, yaw=0.2, tilt=(0.05, 0))
    for q in ((1.5, 0.05, 0.6, 0.4), (2.2, 0.05, 0.55, -0.9), (1.75, 0.05, -0.5, 1.4)):
        a = q[3]
        tube(p, [(q[0] - math.cos(a) * 0.25, q[1] + 0.06, q[2] - math.sin(a) * 0.25), (q[0] + math.cos(a) * 0.25, q[1] + 0.06, q[2] + math.sin(a) * 0.25)],
             0.085, "wood", 1, sides=6)
    drift(p, (0, 0, 0.55), 1.2, 0.12, sub=1)
    drift(p, (1.9, 0, -0.1), 0.6, 0.1, sub=1)
    return p.finish()


def yule_campfire():
    """A ring of stones, a fire of leaning logs, a kettle on a tripod and two
    log benches under snow."""
    p = Piece("yule_campfire")
    for i in range(9):
        a = TAU * i / 9 + rng.uniform(-0.1, 0.1)
        hall.rock(p, (math.cos(a) * 0.62, 0.06, math.sin(a) * 0.62), rng.uniform(0.15, 0.21), rng.uniform(0.12, 0.17), "stone", rng.choice((1, 2)))
    p.face(ring((0, 0, 0), 0.55, 0.02, 10), "dark", 1, (0, 1, 0))
    for i in range(5):
        a = TAU * i / 5 + 0.3
        stick(p, (math.cos(a) * 0.42, 0.05, math.sin(a) * 0.42), (math.cos(a + 2.6) * 0.06, 0.6, math.sin(a + 2.6) * 0.06), 0.065, "wood_dark", 2, r1=0.05)
    for i in range(4):
        a = TAU * i / 4 + 0.9
        hall.rock(p, (math.cos(a) * 0.22, 0.07, math.sin(a) * 0.22), 0.11, 0.07, "ember", 0)
    for h_, r_, key, off in ((0.8, 0.2, "flame", (0.0, 0.0)), (0.6, 0.15, "flame", (0.14, 0.06)), (0.5, 0.13, "flame", (-0.12, 0.1)), (0.5, 0.1, "flame_core", (0.0, 0.03))):
        cone(p, (off[0], 0.12, off[1]), r_, h_, key, 0, sides=6, tip=(rng.uniform(-0.06, 0.06), rng.uniform(-0.06, 0.06)))
    # Tripod and kettle.
    for i in range(3):
        a = TAU * i / 3 + 0.5
        stick(p, (math.cos(a) * 0.95, 0, math.sin(a) * 0.95), (math.cos(a) * 0.03, 1.75, math.sin(a) * 0.03), 0.03, "wood_dark", 1)
    tube(p, [(0, 1.7, 0), (0, 1.3, 0)], 0.012, "iron", 1, sides=4)
    hall.lathe(p, (0, 0.98, 0), [(0.0, 0.1, False), (0.06, 0.17, False), (0.2, 0.19, False), (0.3, 0.14, False), (0.33, 0.15, False)], sides=9, key="iron", tone=1)
    tube(p, [(-0.15, 1.28, 0), (-0.1, 1.42, 0), (0, 1.47, 0), (0.1, 1.42, 0), (0.15, 1.28, 0)], 0.012, "iron", 0, sides=4)
    # Benches: half logs on stumps, snow on the ends where nobody sat.
    for ang in (0.35, 2.6):
        c = Vector((math.cos(ang) * 1.9, 0, math.sin(ang) * 1.9))
        along = Vector((-math.sin(ang), 0, math.cos(ang)))
        a, b = c - along * 1.0, c + along * 1.0
        tube(p, [(a.x, 0.42, a.z), (b.x, 0.42, b.z)], 0.2, "wood", 2, sides=8)
        for q in (a.lerp(b, 0.15), a.lerp(b, 0.85)):
            p.loft([ring((q.x, 0, q.z), 0.17, 0.0, 7), ring((q.x, 0, q.z), 0.16, 0.3, 7)], [("wood_dark", 1)])
        e0, e1 = a.lerp(b, 0.0), a.lerp(b, 0.36)
        snow_on_bar(p, (e0.x, 0.6, e0.z), (e1.x, 0.6, e1.z), 0.3, 0.09)
        e0, e1 = a.lerp(b, 0.72), a.lerp(b, 1.0)
        snow_on_bar(p, (e0.x, 0.6, e0.z), (e1.x, 0.6, e1.z), 0.3, 0.08)
    drift(p, (-1.6, 0, -1.2), 0.8, 0.14, sub=1)
    return p.finish()


# ================================================================ village

def lantern_head(p, c, s, lit):
    """A square iron lantern hanging at c (its top ring), s wide."""
    x, y, z = c
    glass = ("flame_core", 0) if lit else ("paint_blue", 3)
    tube(p, [(x, y, z), (x, y - s * 0.25, z)], s * 0.035, "iron", 1, sides=4)
    base = ring((x, 0, z), s * 0.66, y - s * 0.62, 4, rot=math.pi / 4)
    for j in range(4):
        p.face([base[j], base[(j + 1) % 4], (x, y - s * 0.2, z)], "iron", 1 + (j % 2), (base[j][0] - x, 0.5, base[j][2] - z))
    box(p, (x, y - s * 1.62, z), (s * 0.72, s, s * 0.72), glass[0], glass[1])
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(p, (x + sx * s * 0.37, y - s * 1.66, z + sz * s * 0.37), (s * 0.09, s * 1.08, s * 0.09), "iron", 1)
    box(p, (x, y - s * 1.74, z), (s * 0.9, s * 0.13, s * 0.9), "iron", 2)
    snow = ring((x, 0, z), s * 0.5, y - s * 0.52, 4, rot=math.pi / 4)
    for j in range(4):
        p.face([snow[j], snow[(j + 1) % 4], (x, y - s * 0.1, z)], "snow", j % 2, (snow[j][0] - x, 0.5, snow[j][2] - z))


def lantern_post(name, lit):
    p = Piece(name)
    # A turned timber post on a stone foot, an iron arm, the lantern.
    for i in range(6):
        a = TAU * i / 6
        hall.rock(p, (math.cos(a) * 0.2, 0.05, math.sin(a) * 0.2), 0.13, 0.11, "stone", rng.choice((1, 2)))
    hall.lathe(p, (0, 0, 0), [(0.0, 0.13, False), (0.3, 0.1, False), (0.34, 0.12, True), (0.4, 0.12, False), (0.44, 0.085, False),
                              (1.9, 0.07, False), (1.94, 0.1, True), (2.0, 0.1, False), (2.05, 0.075, False), (2.5, 0.06, False), (2.55, 0.09, False), (2.62, 0.03, False)],
               sides=8, key="wood_dark", tone=1)
    arm = [(0, 2.3, 0), (0, 2.42, -0.25), (0, 2.48, -0.5), (0, 2.4, -0.62)]
    tube(p, arm, 0.022, "iron", 1, sides=5)
    tube(p, [(0, 2.0, 0), (0, 2.2, -0.2), (0, 2.42, -0.3)], 0.015, "iron", 2, sides=4)
    lantern_head(p, (0, 2.4, -0.62), 0.26, lit)
    ball(p, (0, 2.65, 0), 0.08, "snow", 1, sub=1, sy=0.7)
    wreath(p, (0, 1.55, -0.1), 0.17, with_bow=True)
    drift(p, (0.1, 0, 0.05), 0.5, 0.1, sub=1)
    return p.finish()


def yule_lantern_post():
    return lantern_post("yule_lantern_post", False)


def yule_lantern_post_lit():
    return lantern_post("yule_lantern_post_lit", True)


def yule_well():
    """A stone well with a shingled little roof under snow, a bucket on the
    rope and a garland round the rim."""
    p = Piece("yule_well")
    R = 0.85
    # Wall: three courses of stones round a dark shaft.
    for course in range(4):
        n = 11
        for i in range(n):
            a = TAU * (i + 0.5 * (course % 2)) / n
            hall.rock(p, (math.cos(a) * R, 0.13 + course * 0.24, math.sin(a) * R), 0.27, 0.15, "stone", rng.choice((1, 1, 2)))
    p.loft([ring((0, 0, 0), R - 0.14, 0.0, 12), ring((0, 0, 0), R - 0.14, 0.95, 12)], [("rune", 2)], caps=False)
    p.face(ring((0, 0, 0), R - 0.14, 0.35, 12), "dark", 1, (0, 1, 0))
    faces = p.loft([ring((0, 0, 0), R + 0.2, 0.96, 14, wob=0.02), ring((0, 0, 0), R + 0.2, 1.06, 14, wob=0.02)], [("flag", 1)], caps=False)
    top_o, top_i = ring((0, 0, 0), R + 0.2, 1.06, 14), ring((0, 0, 0), R - 0.2, 1.06, 14)
    for j in range(14):
        k = (j + 1) % 14
        p.face([top_o[j], top_o[k], top_i[k], top_i[j]], "flag", 0, (0, 1, 0))
    p.loft([ring((0, 0, 0), R - 0.2, 1.06, 14), ring((0, 0, 0), R - 0.2, 0.9, 14)], [("flag", 2)], caps=False)
    # Snow on the rim, in two arcs.
    for a0, a1 in ((0.3, 2.4), (3.3, 5.6)):
        pts = [(math.cos(a0 + (a1 - a0) * i / 7) * R, 1.06, math.sin(a0 + (a1 - a0) * i / 7) * R) for i in range(8)]
        for i in range(7):
            snow_on_bar(p, pts[i], pts[i + 1], 0.36, 0.09)
    # Posts, windlass, roof.
    for sx in (-1, 1):
        beam(p, (sx * (R + 0.05), 0.0, 0), (sx * (R + 0.05), 2.35, 0), 0.16, 0.16, "wood_dark", 1)
        beam(p, (sx * (R + 0.05), 1.9, 0), (sx * 0.5, 2.3, 0), 0.08, 0.08, "wood_dark", 2)
    tube(p, [(-R - 0.3, 1.6, 0), (R + 0.45, 1.6, 0)], 0.06, "wood", 1, sides=7)
    tube(p, [(R + 0.45, 1.6, 0), (R + 0.45, 1.36, 0), (R + 0.7, 1.36, 0)], 0.022, "iron", 1, sides=4)
    tube(p, [(0.1, 1.6, 0), (0.1, 1.28, 0)], 0.015, "sack", 1, sides=4)
    hall.lathe(p, (0.1, 1.02, 0), [(0.0, 0.11, False), (0.22, 0.14, False), (0.25, 0.14, False)], sides=8, key="wood", tone=1)
    tube(p, [(-0.03, 1.25, 0), (0.1, 1.38, 0), (0.23, 1.25, 0)], 0.01, "iron", 1, sides=4)
    ridge_y, eave_y, half, ov = 3.0, 2.3, 0.8, R + 0.45
    gable_roof(p, -ov, ov, ridge_y, eave_y, half, "wood", courses=4, cols=5, thick=0.13, cover=0.62, stations=7)
    for sx in (-1, 1):   # gable boards
        p.face([(sx * (ov - 0.08), ridge_y - 0.06, 0), (sx * (ov - 0.08), eave_y, -half + 0.08), (sx * (ov - 0.08), eave_y, half - 0.08)], "wood", 2, (sx, 0, 0))
    for sz in (-1, 1):
        icicles(p, -ov + 0.1, ov - 0.1, eave_y - 0.02, sz * half, 5, length=0.16)
    garland(p, [(math.cos(a) * (R + 0.26), 0.9 - 0.08 * math.sin(a * 4) ** 2, math.sin(a) * (R + 0.26)) for a in [TAU * i / 24 for i in range(25)]], r=0.055,
            baubles=[(i, "paint_red") for i in range(2, 24, 4)])
    bow(p, (0, 0.95, -(R + 0.3)), 0.28)
    drift(p, (0.9, 0, 0.8), 0.7, 0.14, sub=1)
    drift(p, (-0.9, 0, -0.7), 0.6, 0.12, sub=1)
    return p.finish()


def _slope(a, b, c, d):
    """A roof slope from its ridge a -> b down to its eave d -> c (a above
    d): P(u along the ridge, t down the slope), its upward normal, the unit
    way down the slope and the level way out past the eave."""
    a, b, c, d = Vector(a), Vector(b), Vector(c), Vector(d)
    n = (b - a).cross(d - a).normalized()
    if n.y < 0:
        n = -n
    down = ((d - a) + (c - b)).normalized()
    out = Vector((down.x, 0, down.z)).normalized()

    def P(u, t):
        return a.lerp(b, u).lerp(d.lerp(c, u), t)
    return P, n, down, out


def shingles(p, a, b, c, d, key="wood_dark", courses=6, cols=6, step=0.035, tones=(1, 2, 2)):
    """Shingle courses on a slope: each course's butt stands `step` proud of
    the next, with the joints staggered and the tones mixed by hand."""
    P, n, _, _ = _slope(a, b, c, d)
    for i in range(courses):
        t0, t1 = i / courses, (i + 1) / courses
        us = [0.0] + sorted((j + rng.uniform(0.25, 0.75)) / cols for j in range(cols - 1)) + [1.0]
        for u0, u1 in zip(us[:-1], us[1:]):
            tone = rng.choice(tones)
            lip = n * step * rng.uniform(0.8, 1.25)
            q = [P(u0, t0), P(u1, t0), P(u1, t1) + lip, P(u0, t1) + lip]
            p.face([tuple(v) for v in q], key, tone, tuple(n))
            p.face([tuple(q[3]), tuple(q[2]), tuple(P(u1, t1)), tuple(P(u0, t1))], key, min(3, tone + 1), tuple(P(0.5, 1) - P(0.5, 0)))


def roof_snow(p, a, b, c, d, thick=0.2, cover=1.0, stations=9, drip=0.16, ends=True):
    """The snow lying on a slope (see _slope): `thick` deep, lumpy along its
    length. cover 1 rolls it over the eave in an uneven sagging lip; less
    than 1 stops it that far down the slope with a rounded edge, so the
    shingles show below it."""
    P, n, down, out = _slope(a, b, c, d)
    upv = Vector((0, 1, 0))
    rings = []
    for i in range(stations + 1):
        u = i / stations
        edge = i in (0, stations)
        t = thick * (0.5 if edge else rng.uniform(0.82, 1.2))
        tc = 1.0 if cover >= 1.0 else cover * rng.uniform(0.78, 1.0)
        o, e = P(u, 0.0), P(u, tc)
        ring_pts = [o - n * 0.01, o + n * t * 1.05, P(u, tc * 0.5) + n * t * rng.uniform(0.9, 1.15), e + n * t]
        if cover >= 1.0:
            dr = drip * (0.25 if edge else rng.uniform(0.2, 1.0))
            ring_pts += [e + out * 0.12 + n * t * 0.5 - upv * dr * 0.3, e + out * 0.09 - upv * dr, e - out * 0.03 - upv * 0.02]
        else:
            ring_pts += [e + down * t * 0.8 + n * t * 0.62, e + down * t * 1.2 + n * t * 0.18, e + down * t * 1.1 - n * 0.01]
        rings.append([tuple(q) for q in ring_pts])
    return tones_by_normal(p, p.loft(rings, [("snow", 1)], caps=ends), "snow")


def gable_roof(p, x0, x1, ridge_y, eave_y, half, key="wood_dark", courses=6, cols=6, thick=0.2, cover=1.0, ridge_z=0.0,
               tones=(1, 2, 2), barge="wood_dark", snow=True, stations=9):
    """A two-sided roof, its ridge along X from x0 to x1 at ridge_y, eaves
    `half` out at eave_y: shingles, a dark underside, barge boards on the
    gable ends, snow on both slopes and a roll of snow along the ridge."""
    for sz in (-1, 1):
        a, b = (x0, ridge_y, ridge_z), (x1, ridge_y, ridge_z)
        d, c = (x0, eave_y, ridge_z + sz * half), (x1, eave_y, ridge_z + sz * half)
        shingles(p, a, b, c, d, key, courses, cols, tones=tones)
        lo = Vector((0, -0.07, 0))
        p.face([tuple(Vector(q) + lo) for q in (a, b, c, d)], "wood_dark", 3, (0, -1, 0))
        p.face([d, c, tuple(Vector(c) + lo), tuple(Vector(d) + lo)], "wood_dark", 2, (0, 0, sz))
        if barge:
            for x, sx in ((x0, -1), (x1, 1)):
                beam(p, (x, ridge_y - 0.02, ridge_z), (x, eave_y - 0.02, ridge_z + sz * half), 0.07, 0.16, barge, 1, wobble=0.0, rings=2, even=True)
        if snow:
            up = Vector((0, 0.045, 0))
            roof_snow(p, *[tuple(Vector(q) + up) for q in (a, b, c, d)], thick=thick, cover=cover, stations=stations)
    if snow:
        snow_on_bar(p, (x0 + 0.05, ridge_y + thick * 0.75, ridge_z), (x1 - 0.05, ridge_y + thick * 0.75, ridge_z), thick * 2.0, thick * 0.6)


def icicles(p, x0, x1, y, z, count, length=0.3):
    for i in range(count):
        x = x0 + (x1 - x0) * (i + rng.uniform(0.2, 0.8)) / count
        cone(p, (x, y, z), rng.uniform(0.018, 0.03), -length * rng.uniform(0.35, 1.0), "snow", 2, sides=4)


def fence_post(p, x, z, h=1.1):
    cbox(p, (x, 0, z), (0.14, h, 0.14), "wood_dark", 1, ch=0.02, taper=0.9, tilt=(rng.uniform(-0.03, 0.03), rng.uniform(-0.02, 0.02)))
    ball(p, (x, h + 0.01, z), 0.1, "snow", 1, sub=1, sy=0.75)


def yule_fence():
    """A 3 m run of post-and-rail fence under snow, a garland swagged along
    it with red bows at the posts."""
    p = Piece("yule_fence")
    xs = [-1.5, 0.0, 1.5]
    for x in xs:
        fence_post(p, x, 0)
    for y in (0.45, 0.85):
        for a, b in zip(xs[:-1], xs[1:]):
            dy0, dy1 = rng.uniform(-0.03, 0.03), rng.uniform(-0.03, 0.03)
            plank(p, (a, y + dy0, -0.05), (b, y + dy1, -0.05), 0.035, 0.12, "wood", rng.choice((1, 2)))
            if y > 0.6:
                snow_on_bar(p, (a + 0.1, y + 0.06 + dy0, -0.05), (b - 0.1, y + 0.06 + dy1, -0.05), 0.09, 0.07)
    for a, b in zip(xs[:-1], xs[1:]):
        garland(p, swag((a, 0.98, -0.11), (b, 0.98, -0.11), 0.3, n=9), r=0.055, baubles=[(3, "gold"), (6, "paint_red")])
    for x in xs:
        bow(p, (x, 0.98, -0.13), 0.24)
    drift(p, (0.6, 0, 0.25), 0.9, 0.13, sub=1)
    drift(p, (-1.0, 0, -0.2), 0.6, 0.1, sub=1)
    return p.finish()


def yule_garland_arch():
    """Two posts and a bough arch to putt or walk under: greenery, baubles,
    a big bow at the crown, snow on the top."""
    p = Piece("yule_garland_arch")
    half, h = 1.6, 2.3
    for sx in (-1, 1):
        hall.lathe(p, (sx * half, 0, 0), [(0.0, 0.16, False), (0.25, 0.12, False), (0.3, 0.14, True), (0.36, 0.14, False), (0.4, 0.1, False), (h, 0.085, False)],
                   sides=8, key="wood_dark", tone=1)
        for i in range(5):
            a = TAU * i / 5
            hall.rock(p, (sx * half + math.cos(a) * 0.22, 0.05, math.sin(a) * 0.22), 0.13, 0.1, "stone", 2)
        # Candy stripe ribbon wound up each post.
        pts = [(sx * half + math.cos(t * 9.0) * 0.105, 0.45 + t * (h - 0.6), math.sin(t * 9.0) * 0.105) for t in [i / 26 for i in range(27)]]
        tube(p, pts, 0.026, "paint_red", 1, sides=4)
    arch = [(math.cos(math.pi - math.pi * i / 16) * half, h + math.sin(math.pi * i / 16) * 1.0, 0) for i in range(17)]
    tube(p, arch, 0.05, "wood_dark", 2, sides=5, plane=(0, 0, 1))
    garland(p, arch, r=0.14, baubles=[(i, ("paint_red", "gold", "paint_blue")[i % 3]) for i in range(1, 16, 2)], plane=(0, 0, 1), sides=7)
    for i in range(4, 13):
        if rng.random() < 0.8:
            snow_on_bar(p, (arch[i][0], arch[i][1] + 0.13, 0), (arch[i + 1][0], arch[i + 1][1] + 0.13, 0), 0.26, 0.09)
    bow(p, (0, h + 0.86, -0.17), 0.6)
    for sx in (-1, 1):
        lantern_head(p, (sx * (half - 0.45), h + 0.42, 0), 0.17, True)
    return p.finish()


def yule_bench():
    """A village bench: plank seat and back on wrought iron ends, snow on one
    half, a folded blanket on the other."""
    p = Piece("yule_bench")
    for sx in (-1, 1):
        x = sx * 0.8
        tube(p, [(x, 0, -0.28), (x, 0.3, -0.24), (x, 0.44, -0.2), (x, 0.44, 0.18), (x, 0.7, 0.24), (x, 0.98, 0.3)], 0.022, "iron", 1, sides=5)
        tube(p, [(x, 0, 0.26), (x, 0.44, 0.18)], 0.022, "iron", 1, sides=5)
        tube(p, [(x, 0.44, -0.2), (x, 0.62, -0.26), (x, 0.66, -0.08), (x, 0.6, 0.08), (x, 0.7, 0.24)], 0.016, "iron", 0, sides=4)
    for i, z in enumerate((-0.18, -0.06, 0.06, 0.17)):
        plank(p, (-0.95, 0.47, z), (0.95, 0.47, z), 0.105, 0.035, "wood", (1, 2, 1, 2)[i])
    for i, (y, z) in enumerate(((0.66, 0.245), (0.8, 0.275), (0.94, 0.3))):
        plank(p, (-0.95, y, z), (0.95, y, z), 0.03, 0.11, "wood", (2, 1, 2)[i])
    pillow(p, (-0.42, 0.49, 0.0), 0.95, 0.42, 0.1, n=12)
    snow_on_bar(p, (-0.95, 1.0, 0.3), (0.2, 1.0, 0.3), 0.07, 0.06)
    cbox(p, (0.5, 0.49, 0.0), (0.5, 0.09, 0.34), "paint_red", 1, ch=0.025, yaw=0.12, top=("paint_red", 0))
    cbox(p, (0.5, 0.575, 0.0), (0.46, 0.035, 0.1), "paint_cream", 1, ch=0.012, yaw=0.12)
    drift(p, (0.3, 0, 0.45), 0.7, 0.1, sub=1)
    return p.finish()


def stocking(p, c, key, s=1.0, sway=0.0):
    """A knitted stocking hanging from c, toe to the left or right."""
    x, y, z = c
    toe = 1 if rng.random() < 0.5 else -1
    pts = [(x, y, z), (x + sway * 0.3, y - 0.2 * s, z), (x + sway * 0.6, y - 0.36 * s, z), (x + sway + toe * 0.07 * s, y - 0.45 * s, z), (x + sway + toe * 0.19 * s, y - 0.44 * s, z)]
    tube(p, pts, [0.06 * s, 0.062 * s, 0.065 * s, 0.062 * s, 0.045 * s], key, 1, sides=7)
    tube(p, [(x, y + 0.02 * s, z), (x, y - 0.07 * s, z)], 0.072 * s, "snow", 1, sides=7)
    ball(p, (x + sway + toe * 0.2 * s, y - 0.44 * s, z), 0.047 * s, "snow", 1, sub=1)


def yule_stocking_line():
    """A washing line between two posts with seven stockings pegged out."""
    p = Piece("yule_stocking_line")
    for sx in (-1, 1):
        stick(p, (sx * 1.6, 0, 0), (sx * 1.65, 1.9, 0), 0.05, "wood_dark", 1, r1=0.04)
        stick(p, (sx * 1.63, 1.78, 0), (sx * 1.3, 1.5, 0), 0.025, "wood_dark", 2)
        ball(p, (sx * 1.65, 1.92, 0), 0.07, "snow", 1, sub=1, sy=0.7)
    line = swag((-1.63, 1.8, 0), (1.63, 1.8, 0), 0.22, n=14)
    tube(p, line, 0.012, "sack", 1, sides=4)
    keys = ["paint_red", "pine", "paint_cream", "paint_red", "paint_blue", "pine", "paint_red"]
    for i, k in enumerate(keys):
        q = line[1 + i * 2]
        stocking(p, (q[0], q[1] - 0.01, q[2]), k, s=rng.uniform(0.85, 1.15), sway=rng.uniform(-0.04, 0.04))
        cbox(p, (q[0], q[1] - 0.02, q[2]), (0.025, 0.07, 0.03), "wood", 0, ch=0.005)
    drift(p, (-1.6, 0, 0), 0.4, 0.1, sub=1)
    drift(p, (1.6, 0, 0.1), 0.45, 0.1, sub=1)
    return p.finish()


def arrow_board(p, c, length, yaw, key, tone, point=1):
    """A signpost arm: a board with one pointed end, snow along its top."""
    x, y, z = c
    ca, sa = math.cos(yaw), math.sin(yaw)

    def pt(u, v, w):
        return (x + u * ca - w * sa, y + v, z + u * sa + w * ca)
    hh = 0.11
    out = [(-0.08, -hh), (length - 0.16, -hh), (length, 0.0), (length - 0.16, hh), (-0.08, hh)]
    if point < 0:
        out = [(-u, v) for u, v in out][::-1]
    front = [pt(u, v, -0.02) for u, v in out]
    back = [pt(u, v, 0.02) for u, v in out]
    p.loft([front, back], [(key, tone)])
    a = pt(-0.06 * point, hh, 0)
    b = pt((length - 0.18) * point, hh, 0)
    snow_on_bar(p, a, b, 0.05, 0.05)


def yule_signpost():
    """A crooked signpost with three painted arms and a robin on top."""
    p = Piece("yule_signpost")
    stick(p, (0, 0, 0), (0.06, 2.35, 0.02), 0.065, "wood_dark", 1, r1=0.05, sides=7)
    for i in range(5):
        a = TAU * i / 5
        hall.rock(p, (math.cos(a) * 0.16, 0.04, math.sin(a) * 0.16), 0.11, 0.09, "stone", 2)
    arrow_board(p, (0.05, 2.0, -0.05), 0.85, 0.15, "paint_red", 1, 1)
    arrow_board(p, (0.04, 1.72, -0.05), 0.75, 0.3, "paint_cream", 1, -1)
    arrow_board(p, (0.03, 1.45, -0.05), 0.8, -0.25, "pine", 1, 1)
    ball(p, (0.06, 2.37, 0.02), 0.075, "snow", 1, sub=1, sy=0.7)
    # The robin: a round brown bird with a red breast.
    ball(p, (0.07, 2.48, 0.02), 0.055, "fur", 1, sub=1, sy=0.9)
    ball(p, (0.07, 2.475, -0.025), 0.04, "paint_red", 1, sub=1)
    ball(p, (0.07, 2.535, -0.01), 0.033, "fur", 1, sub=1)
    cone(p, (0.07, 2.535, -0.04), 0.008, 0.001, "gold", 1, sides=4, tip=(0, -0.03))
    drift(p, (0.2, 0, 0.1), 0.5, 0.1, sub=1)
    return p.finish()


# ================================================================ festive

def snowman(p, c, s, hat="top", scarf="paint_red", arms=True, face=0.0):
    """A snowman s metres tall at c, turned `face` radians about Y."""
    x, y, z = c
    ca, sa = math.cos(face), math.sin(face)

    def at(u, v, w):   # u right, v up, w forward (to -Z at face 0)
        return (x + u * ca + w * sa, y + v, z + u * sa - w * ca)
    r1, r2, r3 = s * 0.27, s * 0.2, s * 0.145
    y1, y2, y3 = r1 * 0.82, r1 * 1.55 + r2 * 0.8, r1 * 1.55 + r2 * 1.5 + r3 * 0.85
    for yy, rr, sy in ((y1, r1, 0.88), (y2, r2, 0.92), (y3, r3, 1.0)):
        tones_by_normal(p, ball(p, at(0, yy, 0), rr, "snow", 1, sub=2, sy=sy, jit=0.025, shade=False), "snow")
    cone(p, at(0, y3, r3 * 0.9), r3 * 0.16, 0.001, "ember", 1, sides=5, tip=(sa * r3 * 0.75, -ca * r3 * 0.75))
    for u in (-0.38, 0.38):
        ball(p, at(u * r3, y3 + r3 * 0.28, r3 * 0.86), r3 * 0.11, "paint_black", 1, sub=1, shade=False)
    for i in range(5):
        a = -0.6 + 1.2 * i / 4
        ball(p, at(math.sin(a) * r3 * 0.5, y3 - r3 * 0.32 - math.cos(a) * r3 * 0.12, r3 * 0.84), r3 * 0.06, "paint_black", 1, sub=1, shade=False)
    for i in range(3):
        ball(p, at(0, y2 - r2 * 0.45 + i * r2 * 0.45, r2 * (0.93 - abs(i - 1) * 0.08)), r2 * 0.1, "paint_black", 1, sub=1, shade=False)
    if scarf:
        n = 10
        pts = [at(math.cos(TAU * i / n) * r3 * 0.92, y3 - r3 * 0.78, math.sin(TAU * i / n) * r3 * 0.92) for i in range(n + 1)]
        tube(p, pts, r3 * 0.2, scarf, 1, sides=5, caps=False)
        tube(p, [at(r3 * 0.6, y3 - r3 * 0.8, r3 * 0.7), at(r3 * 0.78, y3 - r3 * 1.5, r3 * 0.95), at(r3 * 0.7, y3 - r3 * 2.3, r3 * 1.05)],
             [r3 * 0.18, r3 * 0.2, r3 * 0.22], scarf, 2, sides=4)
    if arms:
        for sgn in (-1, 1):
            a0 = at(sgn * r2 * 0.85, y2 + r2 * 0.2, 0)
            a1 = at(sgn * (r2 + s * 0.2), y2 + s * rng.uniform(0.08, 0.2), s * 0.03)
            stick(p, a0, a1, s * 0.012, "wood_dark", 2, sides=4, r1=s * 0.008)
            for k in (-1, 1):
                stick(p, a1, (a1[0] + (a1[0] - a0[0]) * 0.3, a1[1] + k * s * 0.05 + s * 0.03, a1[2]), s * 0.007, "wood_dark", 2, sides=4)
    top = y3 + r3 * 0.8
    if hat == "top":
        hall.lathe(p, at(0, top - r3 * 0.1, 0), [(0.0, r3 * 1.15, False), (r3 * 0.07, r3 * 1.15, False), (r3 * 0.08, r3 * 0.72, False), (r3 * 0.3, r3 * 0.72, False),
                                                  (r3 * 0.31, r3 * 0.74, False), (r3 * 0.95, r3 * 0.78, False)], sides=10, key="paint_black", tone=1)
        tube(p, [at(math.cos(TAU * i / 10) * r3 * 0.75, top + r3 * 0.12, math.sin(TAU * i / 10) * r3 * 0.75) for i in range(11)], r3 * 0.08, "paint_red", 1, sides=4, caps=False)
        pillow(p, at(0, top + r3 * 0.85, 0), r3 * 1.3, r3 * 1.3, r3 * 0.2, n=8)
    elif hat == "bobble":
        hall.lathe(p, at(0, top - r3 * 0.42, 0), [(0.0, r3 * 1.0, False), (r3 * 0.2, r3 * 1.02, False), (r3 * 0.22, r3 * 0.95, False), (r3 * 0.6, r3 * 0.72, False), (r3 * 0.9, r3 * 0.3, False)],
                   sides=9, key=scarf or "paint_red", tone=1)
        tube(p, [at(math.cos(TAU * i / 10) * r3 * 1.0, top - r3 * 0.32, math.sin(TAU * i / 10) * r3 * 1.0) for i in range(11)], r3 * 0.11, "snow", 1, sides=5, caps=False)
        ball(p, at(0, top + r3 * 0.56, 0), r3 * 0.22, "snow", 1, sub=1)
    elif hat == "pot":
        hall.lathe(p, at(0, top - r3 * 0.25, 0), [(0.0, r3 * 0.85, False), (r3 * 0.5, r3 * 0.95, False), (r3 * 0.56, r3 * 1.0, False)], sides=9, key="iron", tone=1)


def yule_snowmen():
    """The snowman family, built by the village children: father in a top
    hat, mother in a bobble hat, and a small one with a cooking pot on."""
    p = Piece("yule_snowmen")
    snowman(p, (-0.75, 0, 0.1), 1.75, hat="top", scarf="paint_red", face=0.15)
    snowman(p, (0.45, 0, 0.0), 1.45, hat="bobble", scarf="pine", face=-0.1)
    snowman(p, (1.25, 0, -0.35), 0.9, hat="pot", scarf="paint_blue", face=-0.35)
    stick(p, (-1.45, 0, -0.2), (-1.3, 1.5, -0.1), 0.02, "wood", 1, sides=5)   # a broom for father
    for i in range(7):
        a = -0.5 + i / 6.0
        stick(p, (-1.3, 1.5, -0.1), (-1.3 + a * 0.22, 1.86, -0.1 + rng.uniform(-0.05, 0.05)), 0.008, "sack", 1, sides=4)
    drift(p, (-0.2, 0, 0.3), 1.5, 0.12, sub=2)
    return p.finish()


def ribbon_box(p, c, size, key, ribbon="gold", yaw=0.0, lid=0.0, bow_s=None, tone=1):
    """A wrapped present: a chamfered box, a lid with a lip, a ribbon both
    ways over it and a bow on top. lid > 0 props the lid open by that angle."""
    w, h, d = size
    x, y, z = c
    lh = min(0.1, h * 0.22)
    cbox(p, (x, y, z), (w, h - lh * 0.4, d), key, tone, ch=min(w, d) * 0.04, yaw=yaw)
    ca, sa = math.cos(yaw), math.sin(yaw)
    rt = min(w, d) * 0.14
    eps = 0.006
    box(p, (x, y + eps, z), (rt, h - lh * 0.4 + eps, d + 2 * eps), ribbon, 1, yaw=yaw)
    box(p, (x, y + eps, z), (w + 2 * eps, h - lh * 0.4 + eps, rt), ribbon, 1, yaw=yaw)
    tilt = (0.0, 0.0)
    ly = y + h - lh
    lx, lz = x, z
    if lid > 0:
        ly += math.sin(lid) * d * 0.28
        tilt = (sa * -lid * 0.12, ca * lid * 0.12)
    cbox(p, (lx, ly, lz), (w + 0.03, lh, d + 0.03), key, max(0, tone - 1), ch=min(w, d) * 0.035, yaw=yaw, tilt=tilt)
    box(p, (lx, ly + eps, lz), (rt, lh + eps, d + 0.03 + 2 * eps), ribbon, 0, yaw=yaw, tilt=tilt)
    box(p, (lx, ly + eps, lz), (w + 0.03 + 2 * eps, lh + eps, rt), ribbon, 0, yaw=yaw, tilt=tilt)
    bs = min(w, d) * 0.62 if bow_s is None else bow_s
    if bs > 0:
        bow(p, (lx + tilt[0], ly + lh + bs * 0.06, lz + tilt[1]), bs, key=ribbon, face=(sa, 0, -ca), flat=True)
    return ly + lh


def round_box(p, c, r, h, key, ribbon="gold", tone=1):
    """A hat box: a round present with a lid and a ribbon round its waist."""
    x, y, z = c
    lh = h * 0.2
    p.loft([ring(c, r * 0.97, y, 14), ring(c, r, y + 0.02, 14), ring(c, r, y + h - lh, 14)], [(key, min(3, tone + 1)), (key, tone)])
    p.loft([ring(c, r + 0.015, y + h - lh, 14), ring(c, r + 0.015, y + h - 0.012, 14), ring(c, r, y + h, 14)], [(key, max(0, tone - 1))])
    p.loft([ring(c, r + 0.006, y + h * 0.32, 14), ring(c, r + 0.006, y + h * 0.5, 14)], [(ribbon, 1)], caps=False)
    bow(p, (x, y + h + r * 0.06, z), r * 1.1, key=ribbon, flat=True)
    return y + h


def present(name, kind):
    p = Piece(name)
    if kind == "cube":
        ribbon_box(p, (0, 0, 0), (0.5, 0.5, 0.5), "paint_red", "gold")
    elif kind == "flat":
        ribbon_box(p, (0, 0, 0), (0.75, 0.24, 0.5), "pine", "paint_red")
    elif kind == "tall":
        ribbon_box(p, (0, 0, 0), (0.38, 0.8, 0.38), "paint_blue", "snow")
    else:
        round_box(p, (0, 0, 0), 0.3, 0.36, "paint_cream", "paint_red")
    return p.finish()


def yule_present_cube():
    return present("yule_present_cube", "cube")


def yule_present_flat():
    return present("yule_present_flat", "flat")


def yule_present_tall():
    return present("yule_present_tall", "tall")


def yule_present_round():
    return present("yule_present_round", "round")


def door_leaf(p, x0, w, h, z, hinge_left=True):
    """A ledged plank door leaf from x0, w wide, h high, its face at z: five
    uneven planks, iron strap hinges, a ring handle, and a wreath."""
    n = 5
    for i in range(n):
        pw = w / n
        px = x0 + pw * (i + 0.5)
        cbox(p, (px, 0.03, z), (pw - 0.012, h - 0.03 + rng.uniform(-0.012, 0.0), 0.05), "wood", (1, 2, 1, 1, 2)[i], ch=0.012)
    for y in (0.3, h - 0.3):
        cbox(p, (x0 + w / 2, y - 0.04, z - 0.03), (w - 0.06, 0.08, 0.016), "iron", 1, ch=0.006)
        cbox(p, (x0 + w / 2, y - 0.045, z + 0.03), (w - 0.1, 0.09, 0.02), "wood_dark", 1, ch=0.006)
    hx = x0 + (w - 0.12 if hinge_left else 0.12)
    tube(p, [(hx + 0.05 * math.cos(TAU * i / 8), h * 0.48 + 0.05 * math.sin(TAU * i / 8), z - 0.045) for i in range(9)], 0.008, "iron", 0, sides=4, caps=False)
    ball(p, (hx, h * 0.48 + 0.05, z - 0.04), 0.018, "iron", 1, sub=1)


def yule_door_frame():
    """The Door-Slammer's doorway: two jambs and a lintel of heavy timber on
    stone feet, a carved holly band, snow and a lantern over the lintel.
    Clear opening 0.8 m wide, 0.95 m high (Door.WIDTH, Door.HEIGHT)."""
    p = Piece("yule_door_frame")
    W, H, J = 0.8, 0.95, 0.07
    for sx in (-1, 1):
        x = sx * (W / 2 + J / 2)
        beam(p, (x, 0.06, 0), (x, H + 0.05, 0), J, 0.13, "wood_dark", 1, wobble=0.0, even=True)
        cbox(p, (x, 0, 0), (J + 0.05, 0.08, 0.2), "stone", 1, ch=0.015)
        for i in range(4):   # holly leaves carved up the jamb
            y = 0.2 + i * 0.2
            ball(p, (x, y, -0.068), 0.022, "pine", 1, sub=1, sy=1.7, sz=0.35)
            ball(p, (x + 0.012, y - 0.03, -0.07), 0.009, "paint_red", 1, sub=1)
    beam(p, (-W / 2 - J - 0.06, H + 0.05, 0), (W / 2 + J + 0.06, H + 0.05, 0), 0.15, 0.1, "wood_dark", 1, wobble=0.0, even=True)
    snow_on_bar(p, (-W / 2 - J - 0.04, H + 0.1, 0), (W / 2 + J + 0.04, H + 0.1, 0), 0.15, 0.07)
    icicles(p, -W / 2, W / 2, H, -0.06, 4, length=0.09)
    return p.finish()


def yule_door_leaf():
    """The door leaf alone, hinged on x = 0 (its hinge edge), open along +X:
    0.8 m wide, 0.92 m high, a wreath on its face (-Z)."""
    p = Piece("yule_door_leaf")
    door_leaf(p, 0.0, 0.8, 0.92, 0.0)
    wreath(p, (0.4, 0.62, -0.05), 0.13)
    return p.finish()


def yule_sled():
    """A child's wooden sled leaning in the snow: slatted deck, curled
    runners shod in iron, a pull rope."""
    p = Piece("yule_sled")
    for sz in (-1, 1):
        z = sz * 0.2
        run = [(-0.55, 0.03, z), (0.35, 0.03, z), (0.55, 0.08, z), (0.66, 0.2, z), (0.64, 0.33, z), (0.54, 0.38, z)]
        tube(p, run, 0.022, "wood", 1, sides=5)
        tube(p, [(q[0], q[1] - 0.02, q[2]) for q in run[:4]], 0.012, "iron", 1, sides=4)
        for x in (-0.4, 0.15):
            stick(p, (x, 0.04, z), (x, 0.26, z * 0.95), 0.016, "wood_dark", 1, sides=5)
    for x in (-0.4, 0.15):
        plank(p, (x, 0.26, -0.22), (x, 0.26, 0.22), 0.05, 0.03, "wood_dark", 1)
    for i, z in enumerate((-0.16, -0.055, 0.055, 0.16)):
        plank(p, (-0.52, 0.295, z), (0.36, 0.295, z), 0.09, 0.022, "paint_red" if i in (0, 3) else "wood", 1)
    tube(p, [(0.54, 0.38, -0.2), (0.54, 0.38, 0.2)], 0.014, "wood", 1, sides=5)
    tube(p, swag((0.54, 0.38, -0.12), (0.54, 0.38, 0.12), 0.0, n=2) + [(0.75, 0.2, 0.2), (0.95, 0.04, 0.1), (1.1, 0.03, -0.1)], 0.01, "sack", 1, sides=4)
    pillow(p, (-0.25, 0.31, 0.0), 0.45, 0.38, 0.06, n=10)
    drift(p, (0.1, 0, 0.35), 0.6, 0.09, sub=1)
    return p.finish()


def yule_wreath():
    """A door wreath on its own (hang it on a wall, a gate, a post): 0.7 m."""
    p = Piece("yule_wreath")
    wreath(p, (0, 0.42, 0), 0.3, berries=9)
    for i in range(4):
        a = TAU * (i + 0.5) / 4
        ball(p, (math.cos(a) * 0.3, 0.42 + math.sin(a) * 0.3, -0.07), 0.035, "gold", 1, sub=1)
    return p.finish()


def candy_cane(p, base, h, r, lean=0.0, mirror=1):
    """A striped candy cane: a white crook with a red helix painted round it,
    standing on `base`, its crook to +X (mirror -1: to -X)."""
    x, y, z = base
    pts = []
    straight = h * 0.72
    n = max(8, int(straight / (r * 0.95)))
    for i in range(n + 1):
        pts.append((x + mirror * lean * i / n, y + straight * i / n, z))
    hook_r = h * 0.14
    for i in range(1, 13):
        a = math.pi * i / 12
        pts.append((x + mirror * (lean + hook_r - math.cos(a) * hook_r), y + straight + math.sin(a) * hook_r, z))
    for i in (1, 2):
        pts.append((pts[-1][0], pts[-1][1] - h * 0.055, z))
    striped_tube(p, pts, r, "snow", "paint_red", sides=8, shift=2, width=4, plane=(0, 0, 1))
    return pts


def yule_candy_cane():
    """A candy-cane post taller than a golfer's knee, a bow at its neck and a
    little snow on the crook."""
    p = Piece("yule_candy_cane")
    pts = candy_cane(p, (0, 0, 0), 1.5, 0.065, lean=0.04)
    q = pts[int(len(pts) * 0.5)]
    bow(p, (q[0], q[1], -0.08), 0.34, key="pine")
    top = max(pts, key=lambda q: q[1])
    pillow(p, (top[0], top[1] + 0.05, 0), 0.26, 0.15, 0.06, n=8)
    drift(p, (0.05, 0, 0.05), 0.35, 0.09, sub=1)
    return p.finish()


GROUPS = {
    "forest": ["yule_pine_small", "yule_pine_mid", "yule_pine_tall", "yule_pine_decorated", "yule_woodpile", "yule_campfire"],
    "village": ["yule_lantern_post", "yule_lantern_post_lit", "yule_well", "yule_fence", "yule_garland_arch", "yule_bench", "yule_stocking_line", "yule_signpost"],
    "festive": ["yule_snowmen", "yule_present_cube", "yule_present_flat", "yule_present_tall", "yule_present_round", "yule_door_frame", "yule_door_leaf",
                "yule_sled", "yule_wreath", "yule_candy_cane"],
}
BUILDERS = {n: globals()[n] for g in GROUPS.values() for n in g}
