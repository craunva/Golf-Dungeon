"""Palette low-poly export for Blender props (Golf Dungeon, style A).

Model with materials named "<key>:<tone>" (key from KEYS, tone 0-3 light to
dark, e.g. "rune:1", "moss:0", "rune_glow:0"). `export(obj, path)` then writes
the same data PaletteMesher.face makes in Godot:
  UV0   the centre of that swatch cell in assets/style_test/palette.png
  UV1   painted-atlas coordinates (painted_atlas.png regions), so a later
        painted look stays a material swap
  color baked ambient occlusion in r/g/b, alpha 0 on emissive faces
one material, flat shading, glTF with +Y up, no images. Godot reads it with
PaletteModels and copies it into the palette surface (no extra draw call).

Keep KEYS, EMISSIVE and REGION in step with scripts/scenery/palette_mesher.gd.
"""
import math
import os
import random

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

KEYS = ["earth", "stone", "flag", "wood", "wood_dark", "moss", "iron", "gold", "clay", "bone", "cloth",
        "rune", "root", "fur", "paint_red", "paint_cream", "paint_blue", "paint_black", "wax", "sack", "stem", "leaf",
        "dark", "flame", "flame_core", "ember", "glow_green", "glow_purple", "rune_glow", "cap_glow", "snow", "pine"]
EMISSIVE = ["flame", "flame_core", "ember", "glow_green", "glow_purple", "rune_glow", "cap_glow"]
REGION = {
    "earth": 0, "stone": 1, "flag": 2, "wood": 3, "wood_dark": 4, "moss": 5, "iron": 6, "gold": 7,
    "clay": 8, "bone": 9, "cloth": 10, "rune": 11, "root": 4, "fur": 14, "paint_red": 13, "paint_cream": 13,
    "paint_blue": 13, "paint_black": 13, "wax": 9, "sack": 13, "stem": 9, "leaf": 5, "dark": 4, "snow": 13, "pine": 5,
}
TEX_M = 1.6
ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
PALETTE_PNG = os.path.join(ROOT, "assets", "style_test", "palette.png")


def godot(v):
    """Blender (Z up, front +Y) -> Godot (Y up, front -Z)."""
    return Vector((v.x, v.z, -v.y))


def swatch_uv(key, tone):
    return ((KEYS.index(key) + 0.5) / 32.0, 1.0 - (min(max(tone, 0), 3) + 0.5) / 4.0)


def painted_uv(p, n, key):
    """Godot-space point/normal -> painted atlas UV, as PaletteMesher._painted_uvs.
    Returned in Blender's UV convention (v up); glTF export flips it back."""
    region = REGION.get(key, 13)
    u, v = Vector((1, 0, 0)), Vector((0, 0, -1))
    if abs(n.y) <= 0.7:
        u = Vector((0, 0, 1)) if abs(n.x) > abs(n.z) else Vector((1, 0, 0))
        v = Vector((0, 1, 0))
    inset = 6.0 / 256.0
    tx = (p.dot(u) / TEX_M) % 1.0
    ty = 1.0 - (p.dot(v) / TEX_M) % 1.0
    gu = (region % 4 + inset + tx * (1.0 - 2.0 * inset)) / 4.0
    gv = (region // 4 + inset + ty * (1.0 - 2.0 * inset)) / 4.0
    return (gu, 1.0 - gv)


def key_mat(key, tone):
    """A viewport material for "<key>:<tone>": the palette swatch, nearest."""
    name = "%s:%d" % (key, tone)
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    img = bpy.data.images.load(PALETTE_PNG, check_existing=True)
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.interpolation = "Closest"
    uv = nt.nodes.new("ShaderNodeUVMap")
    uv.uv_map = "UVMap"
    nt.links.new(uv.outputs["UV"], tex.inputs["Vector"])
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.92
    if key in EMISSIVE:
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = 2.2
    return m


def parse(mat):
    name = mat.name.split(".")[0] if mat else "stone:1"
    key, _, tone = name.partition(":")
    if key not in KEYS:
        raise ValueError("material %r is not <palette key>:<tone>" % name)
    return key, int(tone or 1)


def apply_uvs(obj):
    """Swatch UV0 from each face's "<key>:<tone>" material, painted UV1."""
    me = obj.data
    while len(me.uv_layers) < 2:
        me.uv_layers.new()
    me.uv_layers[0].name = "UVMap"
    me.uv_layers[1].name = "UV2"
    uv0, uv1 = me.uv_layers[0].data, me.uv_layers[1].data
    for poly in me.polygons:
        key, tone = parse(obj.material_slots[poly.material_index].material if obj.material_slots else None)
        n = godot(poly.normal)
        for li in poly.loop_indices:
            uv0[li].uv = swatch_uv(key, tone)
            p = godot(me.vertices[me.loops[li].vertex_index].co)
            uv1[li].uv = (0.0, 0.0) if key in EMISSIVE else painted_uv(p, n, key)


def bake_ao(obj, rays=48, reach=0.7, ground=True, floor=0.0, strength=0.65, seed=3):
    """Ambient occlusion per face corner by ray casts against the object (and
    a ground plane at z = floor), stored in a corner colour attribute."""
    me = obj.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bvh = BVHTree.FromBMesh(bm)
    bm.free()
    rng = random.Random(seed)
    dirs = []
    for _ in range(rays):   # cosine-weighted hemisphere around +Z
        a = rng.random() * math.tau
        r = math.sqrt(rng.random())
        dirs.append(Vector((math.cos(a) * r, math.sin(a) * r, math.sqrt(max(0.0, 1.0 - r * r)))))
    attr = me.color_attributes.get("AO") or me.color_attributes.new("AO", "BYTE_COLOR", "CORNER")
    me.color_attributes.active_color = attr
    for poly in me.polygons:
        key, _ = parse(obj.material_slots[poly.material_index].material if obj.material_slots else None)
        nrm = poly.normal
        rot = Vector((0, 0, 1)).rotation_difference(nrm)
        for li in poly.loop_indices:
            if key in EMISSIVE:
                attr.data[li].color = (1, 1, 1, 0)
                continue
            co = me.vertices[me.loops[li].vertex_index].co
            # Pull the sample a little into the face so corners aren't self-hit.
            o = co.lerp(poly.center, 0.08) + nrm * 0.003
            hit = 0
            for d in dirs:
                w = rot @ d
                if bvh.ray_cast(o, w, reach)[0] is not None:
                    hit += 1
                elif ground and w.z < -1e-4 and o.z > floor and (o.z - floor) / -w.z < reach:
                    hit += 1
            k = 1.0 - strength * hit / len(dirs)
            attr.data[li].color = (k, k, k, 1.0)


def export(obj, path, **ao):
    """UVs, AO (bake_ao keywords in `ao`), then a single-material flat-shaded
    copy as glTF at `path`."""
    apply_uvs(obj)
    bake_ao(obj, **ao)
    for poly in obj.data.polygons:
        poly.use_smooth = False
    out = obj.copy()
    out.data = obj.data.copy()
    out.name = os.path.splitext(os.path.basename(path))[0]
    bpy.context.scene.collection.objects.link(out)
    pal = bpy.data.materials.get("palette") or key_mat("stone", 1).copy()
    pal.name = "palette"
    out.data.materials.clear()
    out.data.materials.append(pal)
    for poly in out.data.polygons:
        poly.material_index = 0
    bpy.ops.object.select_all(action="DESELECT")
    out.select_set(True)
    bpy.context.view_layer.objects.active = out
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=True, export_normals=True, export_texcoords=True,
                              export_vertex_color="ACTIVE", export_image_format="NONE",
                              export_materials="EXPORT", export_animations=False)
    tris = sum(len(p.vertices) - 2 for p in out.data.polygons)
    bpy.data.objects.remove(out)
    print("exported %s: %d triangles" % (path, tris))
    return tris
