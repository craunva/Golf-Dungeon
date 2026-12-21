"""Builds the props of the Christmas bonus chapter "The Longest Night" (the kit
and small props in yule_props.py, the buildings and hero pieces in
yule_buildings.py), renders contact sheets of them and exports them.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/yule_build.py -- [--only=name,group,...] [--sheets] [--scene] [--export] [--blend]

  --sheets  one labelled picture a prop (name, height, triangles; a 1.7 m
            figure beside anything tall), joined into one sheet a group, in
            tools/blender/yule_renders/
  --scene   a dusk picture of a corner of the village made from the props
  --export  assets/blender/yule_<name>.glb for the game (palette UVs, baked
            corner shading), which nothing loads until Casey approves the set
"""
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Vector

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
import yule_props as yp  # noqa: E402
import yule_buildings as yb  # noqa: E402

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDERS = os.path.join(os.path.dirname(__file__), "yule_renders")
GROUPS = dict(yp.GROUPS, **yb.GROUPS)
BUILDERS = dict(yp.BUILDERS, **yb.BUILDERS)
# Sheet layout a group: columns, tile width, tile height (pixels).
LAYOUT = {"forest": (3, 1000, 800), "village": (4, 900, 760), "festive": (5, 760, 640), "buildings": (3, 1200, 960), "heroes": (2, 1500, 1300)}


def emission_mat(name, col):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = col
    b.inputs["Roughness"].default_value = 1.0
    return m


def setup(w, h, dusk=False):
    sc = bpy.context.scene
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT", "BLENDER_WORKBENCH"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            continue
    sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = w, h, 100
    sc.render.film_transparent = False
    try:
        sc.view_settings.view_transform = "Standard"
    except TypeError:
        pass
    world = bpy.data.worlds.get("yule_world") or bpy.data.worlds.new("yule_world")
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.035, 0.05, 0.12, 1) if dusk else (0.30, 0.38, 0.55, 1)
    bg.inputs["Strength"].default_value = 0.7 if dusk else 0.75
    sc.world = world
    if "yule_ground" not in bpy.data.objects:
        bpy.ops.mesh.primitive_plane_add(size=600, location=(0, 0, 0))
        g = bpy.context.active_object
        g.name = "yule_ground"
        g.data.materials.append(emission_mat("yule_ground", (0.62, 0.68, 0.78, 1)))
        ld = bpy.data.lights.new("yule_sun", "SUN")
        sun = bpy.data.objects.new("yule_sun", ld)
        sc.collection.objects.link(sun)
        cd = bpy.data.cameras.new("yule_cam")
        cam = bpy.data.objects.new("yule_cam", cd)
        sc.collection.objects.link(cam)
        sc.camera = cam
    sun = bpy.data.objects["yule_sun"]
    sun.data.energy = 0.5 if dusk else 2.6
    sun.data.color = (0.55, 0.65, 1.0) if dusk else (1.0, 0.9, 0.78)
    sun.data.angle = math.radians(8)
    sun.rotation_euler = (math.radians(52), math.radians(8), math.radians(150))
    return bpy.data.objects["yule_cam"]


def figure():
    """A 1.7 m golfer-sized figure in plain grey, for scale."""
    o = bpy.data.objects.get("scale_figure")
    if o:
        return o
    p = hall.Piece("scale_figure")
    hall.lathe(p, (0, 0, 0), [(0.0, 0.13, False), (0.85, 0.16, False), (1.38, 0.2, False), (1.45, 0.07, False), (1.48, 0.07, False)], sides=8, key="flag", tone=2)
    yp.ball(p, (0, 1.59, 0), 0.115, "flag", 2, sub=1, shade=False)
    o = p.finish()
    o.data.materials.clear()
    o.data.materials.append(emission_mat("scale_grey", (0.36, 0.42, 0.55, 1)))
    for poly in o.data.polygons:
        poly.material_index = 0
    return o


def bounds(objs):
    pts = []
    for o in objs:
        for v in o.data.vertices:
            pts.append(o.matrix_world @ v.co)
    return pts


def frame(cam, pts, az, el, aspect, pad=1.12, label_room=0.13):
    """Points an orthographic camera at `pts` from az (round, 0 = straight
    on the front) and el (up), leaving a strip below for the label."""
    dvec = Vector((math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)))
    fwd = -dvec
    right = fwd.cross(Vector((0, 0, 1))).normalized()
    up = right.cross(fwd).normalized()
    rs = [q.dot(right) for q in pts]
    us = [q.dot(up) for q in pts]
    ds = [q.dot(dvec) for q in pts]
    w, h = max(rs) - min(rs), max(us) - min(us)
    scale = max(w, h * aspect / (1.0 - label_room)) * pad
    cu = (max(us) + min(us)) / 2 - scale / aspect * label_room / 2
    target = right * (max(rs) + min(rs)) / 2 + up * cu + dvec * (max(ds) + min(ds)) / 2
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = scale
    cam.data.clip_start, cam.data.clip_end = 0.5, 400
    cam.location = target + dvec * 120
    cam.rotation_euler = (-dvec).to_track_quat("-Z", "Y").to_euler()
    return scale


def label(cam, text, scale, aspect):
    cu = bpy.data.curves.new("label", "FONT")
    cu.body = text
    cu.size = scale * 0.034
    cu.align_x = "CENTER"
    cu.space_line = 1.1
    o = bpy.data.objects.new("label", cu)
    bpy.context.scene.collection.objects.link(o)
    o.parent = cam
    o.location = (0, -scale / aspect / 2 * 0.80, -20)
    cu.materials.append(emission_mat("label_ink", (0.03, 0.05, 0.1, 1)))
    return o


def show_only(objs):
    for o in bpy.data.objects:
        if o.type == "MESH" and o.name != "yule_ground":
            o.hide_render = o not in objs


def tile(obj, path, w, h, tris):
    cam = setup(w, h)
    shown = [obj]
    zs = [v.co.z for v in obj.data.vertices]
    xs = [v.co.x for v in obj.data.vertices]
    ys = [v.co.y for v in obj.data.vertices]
    height = max(zs)
    if height > 1.3:
        fig = figure()
        fig.location = (min(xs) - 0.75, max(ys) * 0.5, 0)   # clear of the prop, on the camera's right
        bpy.context.view_layer.update()
        shown.append(fig)
    show_only(shown)
    aspect = w / h
    big = max(max(xs) - min(xs), height) > 4.0
    scale = frame(cam, bounds(shown), math.radians(-24), math.radians(17 if big else 22), aspect)
    name = obj.name.replace("yule_", "").replace("_", " ")
    lab = label(cam, "%s\n%.1f m wide, %.1f m tall, %s triangles" % (name, max(xs) - min(xs), height, format(tris, ",")), scale, aspect)
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(lab)


def board(path):
    """A painted cardboard cutout stood in the snow: the PNG `path`
    (<kind>@<width in metres>.png) on an upright plane, cut out by its alpha."""
    kind, _, width = os.path.splitext(os.path.basename(path))[0].partition("@")
    img = bpy.data.images.load(path)
    w = float(width)
    h = w * img.size[1] / img.size[0]
    me = bpy.data.meshes.new("board_" + kind)
    # Seen from +Y (where the camera stands), +X is on the left.
    me.from_pydata([(w / 2, 0, 0.02), (-w / 2, 0, 0.02), (-w / 2, 0, h + 0.02), (w / 2, 0, h + 0.02)], [], [(0, 1, 2, 3)])
    uv = me.uv_layers.new(name="UVMap")
    for loop, co in zip(uv.data, ((0, 0), (1, 0), (1, 1), (0, 1))):
        loop.uv = co
    m = bpy.data.materials.new("board_" + kind)
    m.use_nodes = True
    nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.interpolation = "Closest"
    nt.links.new(tex.outputs["Color"], b.inputs["Base Color"])
    nt.links.new(tex.outputs["Alpha"], b.inputs["Alpha"])
    b.inputs["Roughness"].default_value = 1.0
    for attr, val in (("surface_render_method", "DITHERED"), ("blend_method", "CLIP"), ("use_transparent_shadow", True)):
        try:
            setattr(m, attr, val)
        except (AttributeError, TypeError):
            pass
    me.materials.append(m)
    o = bpy.data.objects.new("board_" + kind, me)
    bpy.context.scene.collection.objects.link(o)
    return o, kind, w, h


def animal_tiles(w, h):
    folder = os.path.join(RENDERS, "animals")
    paths = []
    for f in sorted(os.listdir(folder), reverse=True):
        if not f.endswith(".png"):
            continue
        o, kind, bw, bh = board(os.path.join(folder, f))
        cam = setup(w, h)
        fig = figure()
        fig.location = (-bw / 2 - 0.6, 0.2, 0)
        bpy.context.view_layer.update()
        show_only([o, fig])
        scale = frame(cam, bounds([o, fig]), math.radians(-14), math.radians(12), w / h)
        lab = label(cam, "%s\n%.1f m wide, %.1f m tall, a painted board" % (kind.replace("_", " "), bw, bh), scale, w / h)
        path = os.path.join(RENDERS, "tiles", "animal_" + kind + ".png")
        bpy.context.scene.render.filepath = path
        bpy.ops.render.render(write_still=True)
        bpy.data.objects.remove(lab)
        bpy.data.objects.remove(o)
        paths.append(path)
    return paths


def join(paths, out, cols, w, h):
    rows = (len(paths) + cols - 1) // cols
    sheet = np.zeros((rows * h, cols * w, 4), dtype=np.float32)
    sheet[..., :3] = (0.62, 0.68, 0.78)
    sheet[..., 3] = 1.0
    for i, path in enumerate(paths):
        img = bpy.data.images.load(path)
        arr = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        bpy.data.images.remove(img)
        r, c = divmod(i, cols)
        y0 = (rows - 1 - r) * h
        sheet[y0:y0 + h, c * w:(c + 1) * w, :] = arr.reshape(h, w, 4)
    img = bpy.data.images.new("sheet", cols * w, rows * h, alpha=False)
    img.pixels.foreach_set(sheet.ravel())
    img.filepath_raw = out
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    print("sheet", out)


def village_scene(built, path):
    """A dusk picture of the village square made from the props: only the
    windows, lanterns and candles give warm light."""
    place = [("yule_village_hall", (0, -9.5, 0), 0), ("yule_cottage_a", (-13.0, -4.5, 0), 0.55), ("yule_toy_workshop", (10.5, -6.0, 0), -0.45),
             ("yule_cottage_gingerbread", (-19.5, 7.5, 0), 1.0), ("yule_cottage_b", (16.5, 3.0, 0), -1.0),
             ("yule_great_tree", (-6.0, 3.5, 0), 0), ("yule_prank_presents", (-1.6, 7.4, 0), 0.4), ("yule_market_stall", (6.2, 5.2, 0), -0.6),
             ("yule_well", (-12.0, 8.6, 0), 0.3), ("yule_snowmen", (4.2, 8.6, 0), -0.3), ("yule_garland_arch", (0, 11.5, 0), 0),
             ("yule_lantern_post_lit", (-3.4, 11.3, 0), 0), ("yule_bench", (-8.2, 11.0, 0), 0.6), ("yule_signpost", (3.3, 11.6, 0), 0),
             ("yule_pine_tall", (-19, -6, 0), 0), ("yule_pine_mid", (-6.2, -11.5, 0), 0), ("yule_pine_tall", (6.5, -12.5, 0), 1),
             ("yule_pine_mid", (19.5, -5, 0), 0), ("yule_pine_small", (-12, 9.5, 0), 0), ("yule_pine_small", (12.5, 9.8, 0), 2),
             ("yule_chapel", (-24, -22, 0), 0.3), ("yule_pine_tall", (22, -16, 0), 2), ("yule_pine_tall", (-13, -16, 0), 3),
             ("yule_pine_decorated", (8.8, 7.8, 0), 0), ("yule_fence", (-12.5, 12.0, 0), 0.15), ("yule_fence", (12.5, 12.3, 0), -0.15),
             ("yule_candy_cane", (-1.9, 11.4, 0), 0), ("yule_stocking_line", (-16.5, 2.5, 0), 1.2)]
    made = []
    for name, loc, yaw in place:
        if name not in built:
            continue
        o = bpy.data.objects.new("scene_" + name, built[name].data)
        bpy.context.scene.collection.objects.link(o)
        # Models face +Y in Blender (Godot -Z); the camera stands at +Y.
        o.location = loc
        o.rotation_euler = (0, 0, yaw)
        made.append(o)
    cam = setup(2400, 1350, dusk=True)
    show_only(made)
    lights = []
    for name, loc, col, power in (("tree", (-6.0, 6.5, 3.5), (1.0, 0.72, 0.4), 900), ("hall", (0, -6.5, 2.5), (1.0, 0.7, 0.38), 700),
                                  ("left", (-11.5, -1.5, 1.8), (1.0, 0.68, 0.35), 380), ("right", (9.5, -3.0, 2.0), (1.0, 0.68, 0.35), 380),
                                  ("stall", (5.8, 6.4, 1.6), (1.0, 0.7, 0.4), 200), ("arch", (-3.4, 12.0, 2.2), (1.0, 0.7, 0.4), 160),
                                  ("ginger", (-17.0, 8.5, 1.5), (1.0, 0.7, 0.4), 220), ("cabin", (14.8, 4.6, 1.5), (1.0, 0.7, 0.4), 220)):
        ld = bpy.data.lights.new("scene_light_" + name, "POINT")
        ld.energy, ld.color, ld.shadow_soft_size = power, col, 0.6
        ld.use_shadow = power >= 380
        lo = bpy.data.objects.new("scene_light_" + name, ld)
        bpy.context.scene.collection.objects.link(lo)
        lo.location = loc
        lights.append(lo)
    for m in bpy.data.materials:   # the glow carries the picture at dusk
        if m.name.split(":")[0] in palette.EMISSIVE and m.use_nodes:
            b = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
            if b:
                b.inputs["Emission Strength"].default_value = 6.0
    cam.data.type = "PERSP"
    cam.data.lens = 30
    cam.data.clip_start, cam.data.clip_end = 0.3, 600
    eye, target = Vector((-2.5, 27.0, 5.2)), Vector((0.0, 0.0, 3.4))
    cam.location = eye
    cam.rotation_euler = (target - eye).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print("scene", path)
    for o in made + lights:
        bpy.data.objects.remove(o)


if __name__ == "__main__":
    only = []
    for a in args:
        if a.startswith("--only="):
            only = a.split("=", 1)[1].split(",")
    names = [n for n in BUILDERS if not only or n in only or any(n in GROUPS.get(g, []) for g in only)]
    if "--sheets" in args and (not only or "animals" in only):
        os.makedirs(os.path.join(RENDERS, "tiles"), exist_ok=True)
        tiles = animal_tiles(900, 900)
        if tiles:
            join(tiles, os.path.join(RENDERS, "sheet_animals.png"), 4, 900, 900)
    for o in list(bpy.data.objects):
        if o.name in names or o.name in ("Cube", "Light", "Camera"):
            bpy.data.objects.remove(o)
    built, tris = {}, {}
    for n in names:
        hall.rng.seed(1225 + sum(ord(ch) * (i + 1) for i, ch in enumerate(n)))
        built[n] = BUILDERS[n]()
        palette.apply_uvs(built[n])
        for poly in built[n].data.polygons:
            poly.use_smooth = False
        tris[n] = sum(len(pl.vertices) - 2 for pl in built[n].data.polygons)
    over = [n for n in names if tris[n] > (8000 if n in GROUPS["heroes"] else 4000)]
    print("TOTAL %d props, %d triangles; over budget: %s" % (len(names), sum(tris.values()), over or "none"))
    os.makedirs(os.path.join(RENDERS, "tiles"), exist_ok=True)
    if "--sheets" in args:
        for g, members in GROUPS.items():
            cols, w, h = LAYOUT[g]
            paths = []
            for n in members:
                if n in built:
                    path = os.path.join(RENDERS, "tiles", n + ".png")
                    tile(built[n], path, w, h, tris[n])
                    paths.append(path)
            if len(paths) == len(members):
                join(paths, os.path.join(RENDERS, "sheet_%s.png" % g), cols, w, h)
    if "--scene" in args:
        village_scene(built, os.path.join(RENDERS, "village_dusk.png"))
    if "--export" in args:
        out = os.path.join(palette.ROOT, "assets", "blender")
        for n, obj in built.items():
            palette.export(obj, os.path.join(out, n + ".glb"), rays=24, reach=0.6)
    if "--blend" in args:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.path.dirname(__file__), "yule_props.blend"))
