"""Bedsheet ghost player bodies, draped with Blender's cloth simulation.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/ghosts.py -- [--only=A,B] [--renders] [--blend] [--quick]

Writes assets/player/ghost/ghost_<name>.glb for each body, the test hat
assets/player/ghost/hat_test.glb, the test cloth textures
assets/player/ghost/cloth_plain.png and cloth_argyle.png, and with --renders
preview PNGs in tools/blender/ghost_renders/; --blend saves
tools/blender/ghosts.blend.

Design (Casey picked it from photos of real bedsheet-ghost costumes,
2026-12-18): a plain off-white sheet over a head. Round head dome, no neck
pinch (the cloth tents from the head over a slight shoulder bump), long
vertical folds to the floor, hem just above the ground with an uneven edge,
two small close-set dark oval eyes high on the head, no arms.

How: for each body a hidden lathe dummy (head sphere, shoulders, a flared
skirt) plus a ground plane. A disc cut from one shared 3 m square sheet is
laid onto the dummy compressed round its circumference (seeded with an
irregular fold pattern), then the cloth sim lets it relax into folds under
gravity. The result is decimated to about 1000 triangles and flat shaded.

Cosmetics conventions (same on every body):
- UV0 is the flat sheet before draping: the shared 3 m square, 0-1. So a
  texture has the same world scale on every ghost (a small ghost uses the
  middle of the square). One material, "cloth", double-sided.
- Eyes are their own mesh "eyes" (material "eyes", each eye's UVs 0-1).
- Empties: "hat_anchor" on the top of the head (same size dome, radius
  0.11 m, on every body), "club_anchor" on the ghost's right, hem radius +
  0.12 m out, 0.85 m up.
- Metres, origin at ground centre, facing Blender -Y (glTF / Godot +Z).
  glb nodes: body (mesh) with children eyes, hat_anchor, club_anchor.
"""
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
OUT = os.path.join(ROOT, "assets", "player", "ghost")
RENDERS = os.path.join(ROOT, "tools", "blender", "ghost_renders")

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
ONLY = None
DO_RENDERS = "--renders" in args
DO_BLEND = "--blend" in args
QUICK = "--quick" in args
for a in args:
    if a.startswith("--only="):
        ONLY = a.split("=")[1].split(",")

SHEET = 3.0          # the shared square sheet (UV 0-1 over it)
HEAD_R = 0.11        # cloth dome radius, the same on every body (hats fit all)
GRID = 0.032 if not QUICK else 0.05   # sim mesh spacing
FRAMES = 110 if not QUICK else 60
TARGET_TRIS = 1000
CLUB_UP = 0.85
CLUB_OUT = 0.12

# name, key, height, hem radius, shoulder radius, eye scale, float, flare, seed
BODIES = [
    dict(key="A", name="shroud", h=1.30, hem=0.40, sh=0.20, eye=1.2, float=0.0, seed=11),
    dict(key="B", name="wanderer", h=1.42, hem=0.31, sh=0.17, eye=0.65, float=0.0, seed=23),
    dict(key="C", name="little_one", h=0.95, hem=0.42, sh=0.20, eye=1.3, float=0.0, seed=37),
    dict(key="D", name="drifter", h=1.25, hem=0.34, sh=0.18, eye=1.0, float=0.14, seed=41),
]


# ---------------------------------------------------------------- helpers

def clear_scene():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.images, bpy.data.cameras, bpy.data.lights):
        for d in list(coll):
            if d.users == 0:
                coll.remove(d)


def link(obj, coll=None):
    (coll or bpy.context.scene.collection).objects.link(obj)
    return obj


def profile(b):
    """Dummy outline as (r, z) points from the apex down, and the cloth's
    intended hem z."""
    zc = b["h"] - HEAD_R                 # head centre
    rh = HEAD_R - 0.006                  # dummy head (cloth sits on it)
    pts = []
    for i in range(0, 8):                # head arc, apex to 70 degrees
        a = math.radians(70) * i / 7
        pts.append((rh * math.sin(a), zc + rh * math.cos(a)))
    drop = 0.16 + 0.05 * (b["h"] - 0.95) / 0.47   # head centre to shoulder
    zs = zc - drop
    sh = b["sh"]
    # tent line to a soft shoulder bump
    pts.append((sh * 0.80, zs + 0.045))
    pts.append((sh * 0.95, zs + 0.012))
    pts.append((sh, zs - 0.03))
    pts.append((sh * 1.01, zs - 0.08))
    fl = b["float"]
    if fl > 0:
        # bell: hangs fairly straight, then flares out at the hem
        base = fl + 0.02
        hem_r = b["hem"] - 0.04
        span = zs - 0.08 - base
        for t, r in ((0.35, sh * 1.06), (0.65, sh + (hem_r - sh) * 0.30),
                     (0.85, sh + (hem_r - sh) * 0.62), (1.0, hem_r)):
            pts.append((r, zs - 0.08 - span * t))
    else:
        base = 0.012
        hem_r = b["hem"] - 0.09          # folds stand out to about the hem radius
        z0 = zs - 0.08
        for t in (0.3, 0.6, 0.85, 1.0):
            r = sh * 1.01 + (hem_r - sh * 1.01) * (t ** 1.25)
            pts.append((r, z0 + (base - z0) * t))
    return pts


def lathe(name, pts, seg=40):
    bm = bmesh.new()
    rings = []
    for r, z in pts:
        ring = []
        for i in range(seg):
            a = 2 * math.pi * i / seg
            ring.append(bm.verts.new((r * math.cos(a), r * math.sin(a), z)) if r > 1e-5 else None)
        rings.append(ring)
    top = bm.verts.new((0, 0, pts[0][1]))
    first = 1 if pts[0][0] < 1e-5 else 0
    for i in range(seg):
        j = (i + 1) % seg
        bm.faces.new((top, rings[first][j], rings[first][i]))
    for k in range(first, len(rings) - 1):
        for i in range(seg):
            j = (i + 1) % seg
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
    bot = bm.verts.new((0, 0, pts[-1][1]))
    for i in range(seg):
        j = (i + 1) % seg
        bm.faces.new((bot, rings[-1][i], rings[-1][j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return link(bpy.data.objects.new(name, me))


class Path:
    """Arc-length walk down the dummy outline."""

    def __init__(self, pts):
        self.pts = pts
        self.cum = [0.0]
        for i in range(1, len(pts)):
            a, b = pts[i - 1], pts[i]
            self.cum.append(self.cum[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))
        self.total = self.cum[-1]

    def at(self, s):
        """(r, z, outward normal r, normal z)"""
        if s >= self.total:
            a, b = self.pts[-2], self.pts[-1]
            d = (b[0] - a[0], b[1] - a[1])
            ln = math.hypot(*d)
            d = (d[0] / ln, d[1] / ln)
            e = s - self.total
            return b[0] + d[0] * e, b[1] + d[1] * e, -d[1], d[0]
        for i in range(1, len(self.pts)):
            if s <= self.cum[i]:
                a, b = self.pts[i - 1], self.pts[i]
                t = (s - self.cum[i - 1]) / max(1e-9, self.cum[i] - self.cum[i - 1])
                dr, dz = b[0] - a[0], b[1] - a[1]
                ln = math.hypot(dr, dz)
                return a[0] + dr * t, a[1] + dz * t, -dz / ln, dr / ln
        return self.pts[-1][0], self.pts[-1][1], 1.0, 0.0


def make_sheet(b, path, rng):
    """Disc cut from the shared square, laid on the dummy, with sheet UVs."""
    slack = -0.03 if b["float"] == 0 else 0.0
    seed = b["seed"]
    def edge(theta):
        # uneven hem: a few slow lumps, not scallops
        n = noise.noise(Vector((math.cos(theta) * 1.3, math.sin(theta) * 1.3, seed * 0.37)))
        return path.total + slack + 0.035 * n
    n = int(round(SHEET / GRID))
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    grid = {}
    half = SHEET / 2
    for i in range(n + 1):
        for j in range(n + 1):
            x = -half + i * GRID
            y = -half + j * GRID
            s = math.hypot(x, y)
            th = math.atan2(y, x)
            if s > edge(th) + GRID * 1.2:
                continue
            grid[(i, j)] = (x, y)
    verts = {}
    for key, (x, y) in grid.items():
        verts[key] = bm.verts.new((x, y, 0.0))
    for (i, j) in grid:
        q = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
        if all(k in verts for k in q):
            f = bm.faces.new([verts[k] for k in q])
            for loop in f.loops:
                p = loop.vert.co
                loop[uv].uv = ((p.x + half) / SHEET, (p.y + half) / SHEET)
    # snap the cut edge onto the uneven hem line (keeps UVs where the flat sheet would be)
    bm.verts.ensure_lookup_table()
    for v in [v for v in bm.verts if not v.link_faces]:
        bm.verts.remove(v)
    for v in bm.verts:
        s = math.hypot(v.co.x, v.co.y)
        th = math.atan2(v.co.y, v.co.x)
        e = edge(th)
        if s > e or (v.is_boundary and s > e - GRID * 1.5):
            k = e / max(s, 1e-6)
            v.co.x *= k
            v.co.y *= k
    for f in bm.faces:
        for loop in f.loops:
            p = loop.vert.co
            loop[uv].uv = ((p.x + half) / SHEET, (p.y + half) / SHEET)
    # flat above the head, a hair of random lift so it doesn't fold in a
    # perfect four-way pattern; then it is dropped (real costume drape)
    for v in bm.verts:
        v.co.z = b["h"] + 0.012 + rng.uniform(0, 0.004)
    me = bpy.data.meshes.new("sheet")
    bm.to_mesh(me)
    bm.free()
    return link(bpy.data.objects.new("sheet_sim", me))


def drape(b):
    rng = random.Random(b["seed"])
    pts = profile(b)
    path = Path(pts)
    dummy = lathe("dummy", pts)
    col = dummy.modifiers.new("Collision", "COLLISION")
    dummy.collision.thickness_outer = 0.006
    dummy.collision.cloth_friction = 8.0
    dummy.collision.damping = 0.5
    ground = None
    if b["float"] == 0:
        bpy.ops.mesh.primitive_plane_add(size=4, location=(0, 0, 0.004))
        ground = bpy.context.active_object
        ground.modifiers.new("Collision", "COLLISION")
        ground.collision.thickness_outer = 0.004
        ground.collision.cloth_friction = 6.0
    sheet = make_sheet(b, path, rng)
    cl = sheet.modifiers.new("Cloth", "CLOTH")
    st = cl.settings
    st.quality = 7
    st.mass = 0.12
    st.air_damping = 4.0
    st.tension_stiffness = 12
    st.compression_stiffness = 12
    st.shear_stiffness = 6
    st.bending_stiffness = 0.6
    st.tension_damping = 5
    st.compression_damping = 5
    st.bending_damping = 0.5
    cs = cl.collision_settings
    cs.collision_quality = 3
    cs.distance_min = 0.004
    cs.use_self_collision = not QUICK
    cs.self_distance_min = 0.004
    cs.self_friction = 5
    cl.point_cache.frame_start = 1
    cl.point_cache.frame_end = FRAMES + 2
    wind = None
    sc = bpy.context.scene
    sc.frame_start = 1
    sc.frame_end = FRAMES + 2
    bpy.context.view_layer.update()
    for f in range(1, FRAMES + 1):
        sc.frame_set(f)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(sheet.evaluated_get(dg))
    sc.frame_set(1)
    for o in (sheet, dummy, ground, wind):
        if o is not None:
            bpy.data.objects.remove(o, do_unlink=True)
    body = link(bpy.data.objects.new(b["name"] + "_body", me))
    return body


def material(name, color, image=None, double=True):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = 0.9
    for n in [n for n in nt.nodes if n.type == "TEX_IMAGE"]:
        nt.nodes.remove(n)
    if image is not None:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = image
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    m.use_backface_culling = not double
    return m


def finish(body, b):
    me = body.data
    tris0 = sum(len(p.vertices) - 2 for p in me.polygons)
    bm = bmesh.new()
    bm.from_mesh(me)
    # soften the sim's small crinkles so the decimated folds read as long folds
    inner = [v for v in bm.verts if not v.is_boundary]
    for _ in range(5):
        bmesh.ops.smooth_vert(bm, verts=inner, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    if b["float"] > 0:
        # drifting: the hem billows out, unevenly, as if caught by a draught
        zt = b["float"] + 0.55
        for v in bm.verts:
            if v.co.z < zt:
                t = (zt - v.co.z) / (zt - b["float"])
                th = math.atan2(v.co.y, v.co.x)
                lump = 0.75 + 0.5 * (noise.noise(Vector((math.cos(th) * 1.6, math.sin(th) * 1.6, 3.3))) + 0.5)
                k = 1.0 + 0.42 * lump * t ** 2.2
                v.co.x *= k
                v.co.y *= k
                v.co.z += 0.05 * lump * t ** 3
    bm.to_mesh(me)
    bm.free()
    # the head dome keeps its shape: the sim's crinkles over the skull are
    # pressed onto a clean sphere, and decimation spares it (hats sit there)
    zc = b["h"] - HEAD_R
    c = Vector((0, 0, zc))
    for v in me.vertices:
        t = (v.co.z - (zc - 0.10)) / 0.10
        if t <= 0:
            continue
        t = min(1.0, t)
        w = t * t * (3 - 2 * t)
        d = v.co - c
        ln = d.length
        if ln < 1e-6:
            continue
        # on the skull: onto the sphere; where the tent leaves it: only out
        target = HEAD_R if (v.co.z > zc + 0.03 or ln < HEAD_R) else ln
        v.co = c + d * ((ln + (target - ln) * w) / ln)
    vg = body.vertex_groups.new(name="keep")
    for v in me.vertices:
        d = v.co.z - (zc - 0.03)
        w = 1.0 if d > 0.02 else (0.0 if d < -0.04 else (d + 0.04) / 0.06)
        vg.add([v.index], 1.0 - w, "REPLACE")
    dec = body.modifiers.new("Decimate", "DECIMATE")
    dec.decimate_type = "COLLAPSE"
    dec.ratio = min(1.0, TARGET_TRIS / max(1, tris0))
    dec.use_collapse_triangulate = True
    dec.vertex_group = "keep"
    dec.vertex_group_factor = float(os.environ.get("GVGF", "1.0"))
    dg = bpy.context.evaluated_depsgraph_get()
    new = bpy.data.meshes.new_from_object(body.evaluated_get(dg))
    body.modifiers.remove(dec)
    old = body.data
    body.data = new
    bpy.data.meshes.remove(old)
    new.name = b["name"] + "_body"
    for v in new.vertices:
        if b["float"] == 0 and v.co.z < 0.006:
            v.co.z = 0.006
    for p in new.polygons:
        p.use_smooth = False
    # normals out: the sim sheet faces up (+Z) at the apex
    bm = bmesh.new()
    bm.from_mesh(new)
    bm.normal_update()
    top = max(bm.faces, key=lambda f: f.calc_center_median().z)
    if top.normal.z < 0:
        for f in bm.faces:
            f.normal_flip()
    bm.to_mesh(new)
    bm.free()
    new.materials.clear()
    new.materials.append(bpy.data.materials["cloth"])
    tris = sum(len(p.vertices) - 2 for p in new.polygons)
    return tris0, tris


def surface(body):
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.transform(body.matrix_world)
    bvh = BVHTree.FromBMesh(bm)
    bm.free()
    return bvh


def front_hit(bvh, x, z):
    hit = bvh.ray_cast(Vector((x, -2.0, z)), Vector((0, 1, 0)))
    return hit  # (loc, normal, index, dist)


def make_eyes(body, b):
    bvh = surface(body)
    zc = b["h"] - HEAD_R
    sc = b["eye"]
    w, hgt = 0.019 * sc, 0.027 * sc          # half sizes of each oval
    sep = 0.034 + 0.004 * sc                 # centre to middle
    ez = zc - 0.004 - 0.008 * (sc - 1)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    seg = 14
    for side in (-1, 1):
        cx = side * sep
        loc, nrm, _, _ = front_hit(bvh, cx, ez)
        nrm = (nrm + Vector((0, -1, 0)) * 0.5).normalized()
        # eye plane basis: up roughly world z
        up = Vector((0, 0, 1))
        right = up.cross(nrm).normalized()
        up = nrm.cross(right).normalized()
        tilt = side * math.radians(8)        # slight inward tilt
        lift = 0.0045

        def place(fx, fy):
            ox, oy = fx * w, fy * hgt
            ox, oy = ox * math.cos(tilt) - oy * math.sin(tilt), ox * math.sin(tilt) + oy * math.cos(tilt)
            p = loc + right * ox + up * oy
            # drop onto the cloth along -normal, then lift a hair
            h = bvh.ray_cast(p + nrm * 0.05, -nrm)
            return (h[0] + h[1] * lift) if h[0] is not None else p + nrm * lift

        # centre, two rings: each vertex sits on the cloth, so the flat
        # triangles never dip under a curved head
        cv = bm.verts.new(place(0, 0))
        rings = []
        for rad in (0.5, 1.0):
            rings.append([(bm.verts.new(place(math.cos(2 * math.pi * i / seg) * rad,
                                               math.sin(2 * math.pi * i / seg) * rad)),
                           (0.5 + 0.5 * rad * math.cos(2 * math.pi * i / seg),
                            0.5 + 0.5 * rad * math.sin(2 * math.pi * i / seg))) for i in range(seg)])
        for i in range(seg):
            j = (i + 1) % seg
            f = bm.faces.new((cv, rings[0][i][0], rings[0][j][0]))
            for loop, t in zip(f.loops, [(0.5, 0.5), rings[0][i][1], rings[0][j][1]]):
                loop[uv].uv = t
            q = (rings[0][i], rings[1][i], rings[1][j], rings[0][j])
            f = bm.faces.new([x[0] for x in q])
            for loop, x in zip(f.loops, q):
                loop[uv].uv = x[1]
    bm.normal_update()
    for f in bm.faces:
        if f.normal.y > 0:
            f.normal_flip()
    me = bpy.data.meshes.new(b["name"] + "_eyes")
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = False
    me.materials.append(bpy.data.materials["eyes"])
    eyes = link(bpy.data.objects.new(b["name"] + "_eyes", me))
    eyes.parent = body
    return eyes


def make_anchors(body, b):
    bvh = surface(body)
    loc, _, _, _ = bvh.ray_cast(Vector((0, 0, 5)), Vector((0, 0, -1)))
    hat = link(bpy.data.objects.new(b["name"] + "_hat_anchor", None))
    hat.empty_display_type = "ARROWS"
    hat.empty_display_size = 0.08
    hat.location = (0, 0, loc.z)
    hat.parent = body
    club = link(bpy.data.objects.new(b["name"] + "_club_anchor", None))
    club.empty_display_type = "ARROWS"
    club.empty_display_size = 0.08
    # the ghost faces -Y, so its right hand side is -X
    club.location = (-(b["hem"] + CLUB_OUT), 0, CLUB_UP)
    club.parent = body
    return hat, club


# ---------------------------------------------------------------- textures and hat

def make_textures():
    os.makedirs(OUT, exist_ok=True)
    import numpy as np
    rs = np.random.RandomState(5)
    n = 512
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    # plain: off-white with a faint weave and wrinkle mottling (tiles)
    weave = 0.012 * np.sin(xx * math.pi * 2 / 4) * np.sin(yy * math.pi * 2 / 4)
    mott = np.zeros((n, n), np.float32)
    for k in (8, 16, 32):
        g = rs.rand(k, k).astype(np.float32)
        g = np.kron(g, np.ones((n // k, n // k), np.float32))
        mott += (g - 0.5) * (0.02 * 8 / k)
    base = np.array([0.93, 0.92, 0.88], np.float32)
    plain = np.clip(base[None, None, :] * (1 + weave + mott)[..., None], 0, 1)
    save_png("cloth_plain", plain)
    # argyle: whole-sheet texture, diamonds about 0.3 m across on the 3 m sheet
    m = 1024
    yy, xx = np.mgrid[0:m, 0:m].astype(np.float32) / m
    xx = xx * 10.0                     # 10 diamonds across the sheet
    yy = yy * 6.0                      # and 6 down: tall argyle diamonds
    u = xx - np.floor(xx) - 0.5
    v = yy - np.floor(yy) - 0.5
    diamond = (np.abs(u) + np.abs(v)) < 0.5
    cell = (np.floor(xx) + np.floor(yy)) % 2
    c1 = np.array([0.55, 0.12, 0.14], np.float32)     # deep red
    c2 = np.array([0.16, 0.22, 0.40], np.float32)     # navy
    bg = np.array([0.90, 0.87, 0.78], np.float32)     # cream
    img = np.where(diamond[..., None], np.where(cell[..., None] > 0, c1, c2), bg)
    # thin cream overcheck lines along the diagonals
    a = xx + yy
    b2 = xx - yy
    line = (np.abs(a - np.round(a)) < 0.018) | (np.abs(b2 - np.round(b2)) < 0.018)
    img = np.where(line[..., None], np.array([0.97, 0.95, 0.88], np.float32), img)
    save_png("cloth_argyle", img.astype(np.float32))


def save_png(name, arr):
    h, w, _ = arr.shape
    img = bpy.data.images.get(name) or bpy.data.images.new(name, w, h, alpha=False)
    if img.size[0] != w:
        img.scale(w, h)
    import numpy as np
    rgba = np.ones((h, w, 4), np.float32)
    rgba[..., :3] = arr
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = os.path.join(OUT, name + ".png")
    img.file_format = "PNG"
    img.save()
    img.colorspace_settings.name = "sRGB"
    return img


def make_hat():
    """Simple Viking nasal helm: iron dome, bronze brow band and cross bands,
    nasal guard. Origin = the hat_anchor (top of the head)."""
    iron = material("hat_iron", (0.32, 0.33, 0.35, 1), double=False)
    bronze = material("hat_bronze", (0.62, 0.42, 0.18, 1), double=False)
    bm = bmesh.new()
    R = HEAD_R + 0.014
    zc = -HEAD_R + 0.004        # dome centre relative to the head top
    seg, rings = 16, 5
    # dome (iron), from the top down to the brow
    top = bm.verts.new((0, 0, zc + R))
    prev = [top]
    rows = []
    for k in range(1, rings + 1):
        a = math.radians(70) * k / rings
        ring = [bm.verts.new((R * math.sin(a) * math.cos(2 * math.pi * i / seg),
                              R * math.sin(a) * math.sin(2 * math.pi * i / seg),
                              zc + R * math.cos(a))) for i in range(seg)]
        rows.append(ring)
        for i in range(seg):
            j = (i + 1) % seg
            if len(prev) == 1:
                f = bm.faces.new((prev[0], ring[i], ring[j]))
            else:
                f = bm.faces.new((prev[i], ring[i], ring[j], prev[j]))
            f.material_index = 0
        prev = ring
    # brow band: a short bronze cylinder slightly proud of the rim
    zr = prev[0].co.z
    rb = R * math.sin(math.radians(70)) + 0.006
    up = [bm.verts.new((rb * math.cos(2 * math.pi * i / seg), rb * math.sin(2 * math.pi * i / seg), zr + 0.012)) for i in range(seg)]
    dn = [bm.verts.new((rb * math.cos(2 * math.pi * i / seg), rb * math.sin(2 * math.pi * i / seg), zr - 0.016)) for i in range(seg)]
    for i in range(seg):
        j = (i + 1) % seg
        bm.faces.new((dn[i], dn[j], up[j], up[i])).material_index = 1
        bm.faces.new((prev[i], prev[j], up[j], up[i])).material_index = 1
    # cross bands: two raised strips over the dome
    def strip(axis):
        n = 10
        pts_l, pts_r = [], []
        for k in range(n + 1):
            a = -math.radians(68) + math.radians(136) * k / n
            rr = R + 0.004
            c = Vector((rr * math.sin(a), 0, zc + rr * math.cos(a)))
            side = Vector((0, 0.011, 0))
            if axis == "y":
                c = Vector((0, c.x, c.z))
                side = Vector((0.011, 0, 0))
            pts_l.append(bm.verts.new(c - side))
            pts_r.append(bm.verts.new(c + side))
        for k in range(n):
            bm.faces.new((pts_l[k], pts_r[k], pts_r[k + 1], pts_l[k + 1])).material_index = 1
    strip("x")
    strip("y")
    # nasal guard at the front (-Y)
    yb = -(rb + 0.002)
    q = [bm.verts.new(p) for p in ((-0.011, yb, zr - 0.01), (0.011, yb, zr - 0.01),
                                    (0.008, yb - 0.004, zr - 0.075), (-0.008, yb - 0.004, zr - 0.075))]
    bm.faces.new(q).material_index = 0
    bm.normal_update()
    me = bpy.data.meshes.new("hat_test")
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = False
    me.materials.append(iron)
    me.materials.append(bronze)
    hat = link(bpy.data.objects.new("hat_test", me))
    # everything must face out of the dome centre
    bm = bmesh.new()
    bm.from_mesh(me)
    for f in bm.faces:
        c = f.calc_center_median() - Vector((0, 0, zc))
        if f.normal.dot(c) < 0:
            f.normal_flip()
    bm.to_mesh(me)
    bm.free()
    return hat


# ---------------------------------------------------------------- export

def export_body(b, objs):
    body, eyes, hat, club = objs
    names = {body: "body", eyes: "eyes", hat: "hat_anchor", club: "club_anchor"}
    old = {o: o.name for o in names}
    for o, n in names.items():
        o.name = n
    bpy.ops.object.select_all(action="DESELECT")
    for o in names:
        o.select_set(True)
    path = os.path.join(OUT, "ghost_%s.glb" % b["name"])
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=True, export_normals=True, export_texcoords=True,
                              export_materials="EXPORT", export_image_format="NONE",
                              export_animations=False, export_extras=False)
    for o, n in old.items():
        o.name = n
    return path


def export_hat(hat):
    bpy.ops.object.select_all(action="DESELECT")
    hat.select_set(True)
    path = os.path.join(OUT, "hat_test.glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=True, export_normals=True, export_texcoords=True,
                              export_materials="EXPORT", export_image_format="NONE",
                              export_animations=False)
    return path


# ---------------------------------------------------------------- renders

def setup_render(w=1600, h=900):
    sc = bpy.context.scene
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT", "BLENDER_WORKBENCH"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            continue
    sc.render.resolution_x = w
    sc.render.resolution_y = h
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = False
    try:
        sc.view_settings.view_transform = "AgX"
    except TypeError:
        pass
    world = bpy.data.worlds.get("ghost_world") or bpy.data.worlds.new("ghost_world")
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.16, 0.17, 0.21, 1)
    bg.inputs["Strength"].default_value = 0.9
    sc.world = world
    if "ghost_ground" not in bpy.data.objects:
        bpy.ops.mesh.primitive_plane_add(size=30, location=(0, 0, 0))
        g = bpy.context.active_object
        g.name = "ghost_ground"
        g.data.materials.append(material("ground", (0.20, 0.24, 0.17, 1), double=False))
    if "ghost_sun" not in bpy.data.objects:
        ld = bpy.data.lights.new("ghost_sun", "SUN")
        ld.energy = 3.2
        ld.angle = math.radians(6)
        sun = link(bpy.data.objects.new("ghost_sun", ld))
        sun.rotation_euler = (math.radians(50), math.radians(-12), math.radians(-35))
        lf = bpy.data.lights.new("ghost_fill", "AREA")
        lf.energy = 250
        lf.size = 4
        fill = link(bpy.data.objects.new("ghost_fill", lf))
        fill.location = (4, -5, 3)
        fill.rotation_euler = (math.radians(65), 0, math.radians(40))
    if "ghost_cam" not in bpy.data.objects:
        cd = bpy.data.cameras.new("ghost_cam")
        cam = link(bpy.data.objects.new("ghost_cam", cd))
        sc.camera = cam
    return bpy.data.objects["ghost_cam"]


def aim(cam, target, eye, lens=50):
    cam.location = eye
    d = Vector(target) - Vector(eye)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens


def render(path):
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print("rendered", path)


def do_renders(sets, hat_src):
    os.makedirs(RENDERS, exist_ok=True)
    cam = setup_render()
    spacing = 1.15
    xs = [(i - (len(sets) - 1) / 2) * spacing for i in range(len(sets))]
    cloth = bpy.data.materials["cloth"]
    bsdf = next(n for n in cloth.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    plain = bpy.data.images.get("cloth_plain")
    argyle = bpy.data.images.get("cloth_argyle")

    def set_cloth(img):
        nt = cloth.node_tree
        for n in [n for n in nt.nodes if n.type == "TEX_IMAGE"]:
            nt.nodes.remove(n)
        if img is not None:
            t = nt.nodes.new("ShaderNodeTexImage")
            t.image = img
            nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])

    for (b, objs), x in zip(sets, xs):
        objs[0].location = (x, 0, 0)
    bpy.context.view_layer.update()
    lineup_eye = (1.5, -6.4, 1.6)
    lineup_tgt = (0.15, 0.0, 0.62)
    set_cloth(plain)
    aim(cam, lineup_tgt, lineup_eye, 50)
    render(os.path.join(RENDERS, "lineup_plain.png"))
    # each alone at 3/4 (others hidden)
    for (b, objs), x in zip(sets, xs):
        for (b2, o2) in sets:
            hide = o2 is not objs
            for o in o2:
                o.hide_render = hide
        hh = b["h"]
        aim(cam, (x, 0, hh * 0.5), (x + 2.2, -3.1, hh * 0.75 + 0.3), 50)
        render(os.path.join(RENDERS, "single_%s.png" % b["name"]))
    for (b2, o2) in sets:
        for o in o2:
            o.hide_render = False
    set_cloth(argyle)
    aim(cam, lineup_tgt, lineup_eye, 50)
    render(os.path.join(RENDERS, "lineup_argyle.png"))
    set_cloth(plain)
    hats = []
    for (b, objs), x in zip(sets, xs):
        h = bpy.data.objects.new("hat_on_" + b["name"], hat_src.data)
        link(h)
        h.parent = objs[2]            # the hat anchor
        hats.append(h)
    bpy.context.view_layer.update()
    render(os.path.join(RENDERS, "lineup_hat.png"))
    # a closer hat check
    aim(cam, (0.0, 0.0, 1.0), (0.0, -3.4, 1.25), 32)
    render(os.path.join(RENDERS, "hat_close.png"))
    for h in hats:
        bpy.data.objects.remove(h, do_unlink=True)
    for (b, objs) in sets:
        objs[0].location = (0, 0, 0)
    set_cloth(None)


# ---------------------------------------------------------------- main

def main():
    clear_scene()
    os.makedirs(OUT, exist_ok=True)
    make_textures()
    material("cloth", (0.93, 0.92, 0.88, 1), double=True)
    material("eyes", (0.02, 0.018, 0.02, 1), double=False)
    sets = []
    report = []
    for b in BODIES:
        if ONLY and b["key"] not in ONLY and b["name"] not in ONLY:
            continue
        body = drape(b)
        t0, tris = finish(body, b)
        eyes = make_eyes(body, b)
        hat, club = make_anchors(body, b)
        sets.append((b, (body, eyes, hat, club)))
        etri = len(eyes.data.polygons)
        report.append("%s %s: sim %d tris -> %d tris, eyes %d, hat_anchor z %.3f"
                      % (b["key"], b["name"], t0, tris, etri, hat.location.z))
    hat_obj = make_hat()
    hat_obj.location = (0, 0, -5)        # out of the way; exported at its origin
    for b, objs in sets:
        print("exported", export_body(b, objs))
    hat_obj.location = (0, 0, 0)
    print("exported", export_hat(hat_obj), len(hat_obj.data.polygons), "faces")
    hat_obj.location = (0, 0, -5)
    if DO_RENDERS:
        do_renders(sets, hat_obj)
    if DO_BLEND:
        p = os.path.join(ROOT, "tools", "blender", "ghosts.blend")
        bpy.ops.wm.save_as_mainfile(filepath=p)
        print("saved", p)
    for line in report:
        print(line)


main()
