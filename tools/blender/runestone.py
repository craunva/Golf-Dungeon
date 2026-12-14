"""The barrow runestone, modelled in Blender for the palette low-poly look.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/runestone.py -- [--seed=N] [--blend]

Writes assets/blender/runestone.glb (and tools/blender/runestone.blend with
--blend, to open and keep working on by hand or over the Blender MCP).

A hewn stone with a rounded top and chamfered edges, buried 15 cm. A
red-painted serpent band is carved round the face (a recessed groove inside a
plain rim), the serpent's head and tail at the foot, glowing runes standing
across the band, a carved ring-cross in the field, moss on the top and an
earth collar with a few stones and moss clumps round the foot. Front (the
carved face) is Blender +Y = Godot -Z, the room side in MoundBuilder.
About 1.7 m tall, 0.85 m wide, 0.34 m thick, like the old procedural one.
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
SEED = 7
for a in args:
    if a.startswith("--seed="):
        SEED = int(a.split("=")[1])
rng = random.Random(SEED)

H = 1.72          # apex above ground
BURY = 0.15
T = 0.34          # thickness at the foot
SHOULDER = 1.2    # where the sides turn into the rounded top


def mat(bm_obj, key, tone):
    m = palette.key_mat(key, tone)
    mats = bm_obj.data.materials
    if m.name not in [x.name for x in mats if x]:
        mats.append(m)
    return [x.name for x in mats].index(m.name)


def outline():
    """Front-view outline (x, z), counter-clockwise from bottom right."""
    pts = []
    half_foot, half_sh = 0.43, 0.37
    for i in range(5):   # right side, bottom up
        t = i / 4
        z = -BURY + t * (SHOULDER + BURY)
        pts.append((half_foot + (half_sh - half_foot) * t + rng.uniform(-0.015, 0.015), z))
    for i in range(1, 8):   # rounded top, a slight lean to the left
        a = math.pi * i / 8
        rx, rz = half_sh, H - SHOULDER
        pts.append((math.cos(a) * rx - 0.03 * math.sin(a) + rng.uniform(-0.012, 0.012),
                    SHOULDER + math.sin(a) * rz + rng.uniform(-0.015, 0.01)))
    for i in range(5):   # left side, top down
        t = i / 4
        z = SHOULDER - t * (SHOULDER + BURY)
        pts.append((-(half_sh + (half_foot - half_sh) * t) + rng.uniform(-0.015, 0.015), z))
    return pts


def build():
    me = bpy.data.meshes.new("runestone")
    obj = bpy.data.objects.new("runestone", me)
    bpy.context.scene.collection.objects.link(obj)
    STONE_F = mat(obj, "rune", 1)
    STONE_S = mat(obj, "rune", 2)
    STONE_T = mat(obj, "rune", 0)
    STONE_D = mat(obj, "rune", 3)
    BAND = mat(obj, "paint_red", 1)
    GLOW = mat(obj, "rune_glow", 0)
    RUNE = mat(obj, "paint_black", 1)
    MOSS = mat(obj, "moss", 1)
    MOSS_L = mat(obj, "moss", 0)
    EARTH = mat(obj, "earth", 2)
    EARTH_L = mat(obj, "earth", 1)
    PEB = mat(obj, "stone", 1)
    PEB_D = mat(obj, "stone", 2)

    bm = bmesh.new()
    ol = outline()
    front, back = [], []
    for x, z in ol:
        # Thinner towards the top; the back is rougher than the dressed face.
        t = T * (1.0 - 0.25 * max(0.0, z) / H)
        front.append(bm.verts.new((x, t / 2, z)))
        back.append(bm.verts.new((x * rng.uniform(0.97, 1.0), -t / 2 - rng.uniform(0.0, 0.03), z)))
    ff = bm.faces.new(front)
    fb = bm.faces.new(list(reversed(back)))
    n = len(ol)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([front[j], front[i], back[i], back[j]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    # Chamfer every edge round the face and the back.
    edges = [e for e in bm.edges if (ff in e.link_faces) or (fb in e.link_faces)]
    bmesh.ops.bevel(bm, geom=edges, offset=0.035, segments=1, affect="EDGES", profile=0.5)
    bm.faces.ensure_lookup_table()
    bm.normal_update()
    face = max(bm.faces, key=lambda f: f.normal.y * f.calc_area())
    for f in bm.faces:
        f.material_index = STONE_S
        if f.normal.z > 0.45:
            f.material_index = STONE_T
        if f.normal.y < -0.9:
            f.material_index = STONE_D
    # Hewn look: nudge the back and side verts (the face stays flat for carving).
    for v in bm.verts:
        if v not in face.verts:
            v.co += Vector((rng.uniform(-0.01, 0.01), rng.uniform(-0.012, 0.004), rng.uniform(-0.008, 0.008)))
    # Rim, then the band recessed 12 mm, the field raised back 8 mm inside it.
    r1 = bmesh.ops.inset_region(bm, faces=[face], thickness=0.045, depth=0.0)
    rim = r1["faces"]
    r2 = bmesh.ops.inset_region(bm, faces=[face], thickness=0.0, depth=-0.012)
    walls1 = r2["faces"]
    r3 = bmesh.ops.inset_region(bm, faces=[face], thickness=0.11, depth=0.0)
    band = r3["faces"]
    r4 = bmesh.ops.inset_region(bm, faces=[face], thickness=0.0, depth=0.008)
    walls2 = r4["faces"]
    for f in rim:
        f.material_index = STONE_F
    for f in walls1 + walls2:
        f.material_index = STONE_S
    for f in band:
        f.material_index = BAND
    face.material_index = STONE_F
    field = face
    band_y = max(v.co.y for v in field.verts) - 0.008
    front_y = band_y + 0.012

    # Moss on the upward chamfers near the top.
    bm.normal_update()
    for f in bm.faces:
        if f.normal.z > 0.45 and f.calc_center_median().z > SHOULDER and rng.random() < 0.55:
            f.material_index = MOSS if rng.random() < 0.6 else MOSS_L

    # Band centre line: the field's outline (in loop order) pushed out by
    # half the band width; `across` points out of the field.
    centre = field.calc_center_median()
    loop = [Vector((v.co.x, 0, v.co.z)) for v in field.verts]
    mids = []
    for i in range(len(loop)):
        a, b = loop[i], loop[(i + 1) % len(loop)]
        t = (b - a).normalized()
        out = Vector((-t.z, 0, t.x))
        if out.dot((a + b) / 2 - Vector((centre.x, 0, centre.z))) < 0:
            out = -out
        mids.append((a + out * 0.055, out))
        mids.append((b + out * 0.055, out))

    def strip(a, b, w, y, mat_i):
        """A thin raised strip on the face plane from a to b (x, z)."""
        d = (b - a)
        d = Vector((d.x, 0, d.z)).normalized()
        side = Vector((-d.z, 0, d.x)) * (w / 2)
        pa, pb = Vector((a.x, y, a.z)), Vector((b.x, y, b.z))
        f = bm.faces.new([bm.verts.new(pa - side), bm.verts.new(pb - side), bm.verts.new(pb + side),
                          bm.verts.new(pa + side)])
        f.normal_update()
        if f.normal.y < 0:
            f.normal_flip()
        f.material_index = mat_i

    # Runes stand across the band (staff from inner to outer edge, then
    # one or two branches), every ~11 cm along it, above the earth collar.
    path = []
    carry = 0.0
    for i in range(0, len(mids), 2):
        a, b = mids[i], mids[i + 1]
        seg = b[0] - a[0]
        d = 0.11 - carry
        while d < seg.length:
            path.append((a[0] + seg.normalized() * d, a[1], seg.normalized()))
            d += 0.11
        carry = seg.length - (d - 0.11)
    glyphs = 0
    for p, across, along in path:
        if p.z < 0.16:
            continue
        if rng.random() < 0.1:   # worn away
            continue
        # Most are cut dark into the paint; a few glow with corruption.
        GLYPH = GLOW if rng.random() < 0.25 else RUNE
        y = band_y + 0.003
        half = 0.036
        top, bot = p + across * half, p - across * half
        strip(bot, top, 0.016, y, GLYPH)
        kind = rng.randrange(5)
        if kind == 0:     # F-like: two branches off the top
            strip(top, top - across * 0.03 + along * 0.03, 0.014, y, GLYPH)
            strip(p + across * 0.005, p - across * 0.02 + along * 0.03, 0.014, y, GLYPH)
        elif kind == 1:   # T-like: arrow head
            strip(top, top - across * 0.03 + along * 0.025, 0.014, y, GLYPH)
            strip(top, top - across * 0.03 - along * 0.025, 0.014, y, GLYPH)
        elif kind == 2:   # crossed staff
            strip(p - along * 0.025 - across * 0.02, p + along * 0.025 + across * 0.02, 0.014, y, GLYPH)
        elif kind == 3:   # R-like: a hook
            strip(top, p + along * 0.028 + across * 0.012, 0.014, y, GLYPH)
            strip(p + along * 0.028 + across * 0.012, p, 0.014, y, GLYPH)
        glyphs += 1

    # Serpent head and tail where the band meets the foot (left: head).
    ends = sorted([m for m in mids if m[0].z < 0.35], key=lambda m: m[0].x)
    if ends:
        hp = ends[0][0]
        head_c = Vector((hp.x + 0.07, front_y + 0.004, 0.2))
        hv = []
        for i in range(6):   # a lozenge head with a snout towards the field
            a = math.tau * i / 6
            hv.append(bm.verts.new(head_c + Vector((math.cos(a) * (0.085 if i == 0 else 0.06), 0, math.sin(a) * 0.045))))
        tip = bm.verts.new(head_c + Vector((0.01, 0.012, 0)))
        for i in range(6):
            f = bm.faces.new([hv[i], hv[(i + 1) % 6], tip])
            f.normal_update()
            if f.normal.y < 0:
                f.normal_flip()
            f.material_index = BAND
        eye = head_c + Vector((0.02, 0.013, 0.012))
        strip(eye - Vector((0.008, 0, 0)), eye + Vector((0.008, 0, 0)), 0.012, eye.y, GLOW)
        tp = ends[-1][0]
        tail = [Vector((tp.x - 0.02, 0, 0.18)), Vector((tp.x - 0.09, 0, 0.24)), Vector((tp.x - 0.13, 0, 0.2))]
        strip(tail[0], tail[1], 0.035, front_y + 0.002, BAND)
        strip(tail[1], tail[2], 0.022, front_y + 0.002, BAND)

    # Ring-cross in the field, raised and painted.
    c = Vector((-0.01, 0, 0.98))
    ring = 12
    rv_in, rv_out = [], []
    for i in range(ring):
        a = math.tau * i / ring
        rv_in.append(bm.verts.new((c.x + math.cos(a) * 0.12, front_y + 0.003, c.z + math.sin(a) * 0.12)))
        rv_out.append(bm.verts.new((c.x + math.cos(a) * 0.155, front_y + 0.003, c.z + math.sin(a) * 0.155)))
    for i in range(ring):
        j = (i + 1) % ring
        f = bm.faces.new([rv_in[i], rv_out[i], rv_out[j], rv_in[j]])
        f.normal_update()
        if f.normal.y < 0:
            f.normal_flip()
        f.material_index = BAND
    strip(c + Vector((0, 0, -0.2)), c + Vector((0, 0, 0.2)), 0.03, front_y + 0.004, BAND)
    strip(c + Vector((-0.2, 0, 0)), c + Vector((0.2, 0, 0)), 0.03, front_y + 0.004, BAND)
    # A corruption crack running down from the ring, glowing.
    p = c + Vector((0.05, 0, -0.16))
    for _ in range(4):
        q = p + Vector((rng.uniform(-0.05, 0.05), 0, -rng.uniform(0.07, 0.11)))
        strip(p, q, 0.009, front_y + 0.004, GLOW)
        p = q

    # Earth collar round the foot: a low ring mound.
    segs = 16
    inner, outer, top_ring = [], [], []
    for i in range(segs):
        a = math.tau * i / segs
        ca, sa = math.cos(a), math.sin(a)
        j = rng.uniform(0.9, 1.1)
        inner.append(bm.verts.new((ca * 0.47, sa * 0.21, 0.13 * j)))
        top_ring.append(bm.verts.new((ca * 0.62 * j, sa * 0.38 * j, 0.09 * j)))
        outer.append(bm.verts.new((ca * 0.78 * j, sa * 0.52 * j, -0.01)))
    for i in range(segs):
        k = (i + 1) % segs
        f = bm.faces.new([inner[i], top_ring[i], top_ring[k], inner[k]])
        f.normal_update()
        if f.normal.z < 0:
            f.normal_flip()
        f.material_index = MOSS if rng.random() < 0.2 else EARTH_L
        f = bm.faces.new([top_ring[i], outer[i], outer[k], top_ring[k]])
        f.normal_update()
        if f.normal.z < 0:
            f.normal_flip()
        f.material_index = EARTH

    # A few stones and moss clumps at the foot (low-poly icospheres).
    def lump(pos, size, squash, mat_i, mat_b):
        r = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=1.0)
        xf = Matrix.Translation(pos) @ Matrix.Rotation(rng.uniform(0, math.tau), 4, "Z") @ \
            Matrix.Diagonal((size[0], size[1], size[0] * squash, 1.0))
        bmesh.ops.transform(bm, matrix=xf, verts=r["verts"])
        for v in r["verts"]:
            v.co += Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * size[0] * 0.12
        for f in {f for v in r["verts"] for f in v.link_faces}:
            f.normal_update()
            f.material_index = mat_i if f.normal.z > 0.2 else mat_b
    lump(Vector((0.62, 0.32, 0.04)), (0.11, 0.08), 0.6, PEB, PEB_D)
    lump(Vector((-0.66, 0.22, 0.03)), (0.08, 0.07), 0.7, PEB, PEB_D)
    lump(Vector((0.35, -0.42, 0.03)), (0.09, 0.07), 0.6, PEB, PEB_D)
    lump(Vector((-0.4, 0.36, 0.1)), (0.08, 0.06), 0.45, MOSS_L, MOSS)
    lump(Vector((0.2, 0.0, H - 0.02)), (0.09, 0.05), 0.35, MOSS_L, MOSS)

    bm.to_mesh(me)
    bm.free()
    print("runestone: %d glyphs" % glyphs)
    return obj


for o in list(bpy.data.objects):
    bpy.data.objects.remove(o)
obj = build()
tris = palette.export(obj, os.path.join(palette.ROOT, "assets", "blender", "runestone.glb"))
if "--blend" in args:
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.path.dirname(__file__), "runestone.blend"))
