"""The smith's kit for the cosmetics that are worked in metal, wood, leather and
horn: helmets.py and clubs.py build with it.

A `Work` collects faces with a colour key and a tone. `finish` closes it into one
mesh with one material and no texture: colour, wear on the edges, rust or dirt
in patches and ambient occlusion are baked into the vertex colours, facets are
flat and every part is a little uneven on purpose.
"""
import math
import random

import bmesh
import bpy
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

# sRGB: light colour, dark colour (rust, dirt or shade the noise mixes in)
COLOURS = {
    "iron": ((0.47, 0.48, 0.50), (0.33, 0.29, 0.27)),
    "iron_dark": ((0.33, 0.34, 0.36), (0.24, 0.20, 0.18)),
    "bronze": ((0.66, 0.49, 0.25), (0.40, 0.30, 0.17)),
    "leather": ((0.36, 0.23, 0.14), (0.22, 0.14, 0.09)),
    "horn": ((0.83, 0.76, 0.61), (0.68, 0.57, 0.41)),
    "horn_tip": ((0.27, 0.21, 0.17), (0.19, 0.15, 0.12)),
    "mail": ((0.40, 0.41, 0.43), (0.24, 0.23, 0.23)),
    "steel": ((0.66, 0.67, 0.68), (0.46, 0.45, 0.44)),
    "oak": ((0.50, 0.35, 0.21), (0.31, 0.21, 0.13)),
    "oak_dark": ((0.34, 0.23, 0.14), (0.22, 0.15, 0.09)),
    "rope": ((0.68, 0.57, 0.40), (0.48, 0.38, 0.26)),
    "red": ((0.52, 0.17, 0.13), (0.36, 0.13, 0.10)),
    "cream": ((0.82, 0.76, 0.63), (0.62, 0.55, 0.43)),
    "dark": ((0.07, 0.06, 0.06), (0.05, 0.04, 0.04)),
}
KEYS = list(COLOURS)


def lin(c):
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


def smooth(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


class Work:
    AO_REACH = 0.06      # how far a neighbour shades (m)
    GRAIN = 34.0         # patches of dirt per metre, about

    def __init__(self, name, seed):
        self.name = name
        self.rng = random.Random(seed)
        self.seed = seed
        self.bm = bmesh.new()
        self.key = self.bm.faces.layers.int.new("key")
        self.tone = self.bm.faces.layers.float.new("tone")

    # -- faces
    def face(self, vs, key, tone=0.0):
        vs = [v for i, v in enumerate(vs) if v not in vs[:i]]
        if len(vs) < 3:
            return None
        try:
            f = self.bm.faces.new(vs)
        except ValueError:
            return None
        f[self.key] = KEYS.index(key)
        f[self.tone] = tone
        return f

    def v(self, p):
        return self.bm.verts.new(p)

    def orient(self, faces, centre=None):
        """Closed part: normals out."""
        fs = [f for f in faces if f is not None]
        bmesh.ops.recalc_face_normals(self.bm, faces=fs)

    def strip(self, path, width, height, key, closed=False, sink=0.002, bevel=0.72, taper=None, tone=0.0, wander=0.0):
        """A band laid along `path` [(point, normal)] with sloping edges."""
        rows = []
        n = len(path)
        fs = []
        for i, (p, nrm) in enumerate(path):
            q = path[(i + 1) % n][0] if closed or i + 1 < n else p
            o = path[i - 1][0] if closed or i > 0 else p
            side = nrm.cross((q - o).normalized()).normalized()
            w = width * (taper(i / (n - 1.0)) if taper else 1.0) * (1 + self.rng.uniform(-wander, wander))
            rows.append([self.v(p - side * w / 2 - nrm * sink), self.v(p - side * w / 2 * bevel + nrm * height),
                         self.v(p + side * w / 2 * bevel + nrm * height), self.v(p + side * w / 2 - nrm * sink)])
        for i in range(n if closed else n - 1):
            r, s = rows[i], rows[(i + 1) % n]
            t = tone + self.rng.uniform(-0.04, 0.04)
            for c in range(4):
                fs.append(self.face([r[c], r[(c + 1) % 4], s[(c + 1) % 4], s[c]], key, t))
        under = fs[3::4]
        if not closed:
            fs.append(self.face(rows[0], key, tone))
            fs.append(self.face(rows[-1][::-1], key, tone))
        self.orient(fs)
        # nobody sees the side it lies on
        bmesh.ops.delete(self.bm, geom=[f for f in under if f is not None], context="FACES_ONLY")
        return rows

    def rivet(self, p, nrm, r=0.0042, h=0.003, key="iron", tone=0.08):
        side = nrm.orthogonal().normalized()
        up = nrm.cross(side)
        ring, ring2 = [], []
        spin = self.rng.uniform(0, 1)
        for i in range(6):
            c, s = math.cos(spin + i * math.pi / 3), math.sin(spin + i * math.pi / 3)
            ring.append(self.v(p + (side * c + up * s) * r - nrm * 0.001))
        tip = self.v(p + nrm * h)
        fs = [self.face([ring[i], ring[(i + 1) % 6], tip], key, tone) for i in range(6)]
        for f in fs:
            f.normal_update()
            if f.normal.dot(nrm) < 0:
                f.normal_flip()

    def tube(self, pts, radii, key, sides=8, keys=None, tones=None, flat_end=False, squash=1.0, up=None, wrap=None):
        """A round body along pts, closed at both ends (`keys`: per length).
        `wrap` winds a thong or rope round it: (sides a turn climbs per length,
        how proud, how dark the groove)."""
        rows = []
        ref = up or Vector((0, 1, 0))
        fs = []
        for i, p in enumerate(pts):
            t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            u = ref - t * ref.dot(t)
            u.normalize()
            w = t.cross(u)
            ref = u
            rows.append([self.v(p + (u * math.cos(2 * math.pi * s / sides) * squash + w * math.sin(2 * math.pi * s / sides))
                                * radii[i] * (1 + self.rng.uniform(-0.03, 0.03) + (wrap[1] * ((s + i * wrap[0]) % sides) / sides if wrap else 0.0)))
                         for s in range(sides)])
        for i in range(len(pts) - 1):
            k = keys[i] if keys else key
            base = tones[i] if tones else 0.0
            for s in range(sides):
                fs.append(self.face([rows[i][s], rows[i][(s + 1) % sides], rows[i + 1][(s + 1) % sides], rows[i + 1][s]],
                                    k, base + self.rng.uniform(-0.03, 0.03) - (wrap[2] if wrap and (s + i * wrap[0]) % sides < 1 else 0.0)))
        fs.append(self.face(rows[0], keys[0] if keys else key))
        if flat_end:
            fs.append(self.face(rows[-1], keys[-1] if keys else key, 0.15))
        else:
            tip = self.v(pts[-1] + (pts[-1] - pts[-2]).normalized() * radii[-1] * 1.3)
            for s in range(sides):
                fs.append(self.face([rows[-1][s], rows[-1][(s + 1) % sides], tip], keys[-1] if keys else key))
        self.orient(fs)

    def sheet(self, grid, thick, key, tone=None):
        """A bent plate: grid[row][col] = (point, normal); closed all round."""
        nr, nc = len(grid), len(grid[0])
        fr = [[self.v(p) for p, _ in row] for row in grid]
        bk = [[self.v(p - n * thick) for p, n in row] for row in grid]
        fs = []
        for r in range(nr - 1):
            for c in range(nc - 1):
                t = tone(r, c) if tone else self.rng.uniform(-0.05, 0.05)
                fs.append(self.face([fr[r][c], fr[r][c + 1], fr[r + 1][c + 1], fr[r + 1][c]], key, t))
                fs.append(self.face([bk[r][c], bk[r + 1][c], bk[r + 1][c + 1], bk[r][c + 1]], "dark" if key != "mail" else "mail", -0.2))
        for r in range(nr - 1):
            fs.append(self.face([fr[r][0], fr[r + 1][0], bk[r + 1][0], bk[r][0]], key))
            fs.append(self.face([fr[r][-1], bk[r][-1], bk[r + 1][-1], fr[r + 1][-1]], key))
        for c in range(nc - 1):
            fs.append(self.face([fr[0][c], bk[0][c], bk[0][c + 1], fr[0][c + 1]], key))
            fs.append(self.face([fr[-1][c], fr[-1][c + 1], bk[-1][c + 1], bk[-1][c]], key))
        self.orient(fs)

    def mail(self, at, cols, rows):
        """A curtain of mail: at(u, v) = (point, outward normal), u along it,
        v from top to hem (0 to 1). Every row sits half a link over from the
        last, light and dark by turns; the back is a plain coarse sheet."""
        grid = [[self.v(at(min(1.0, max(0.0, (c + 0.5 * (r % 2)) / cols)), r / rows)[0]) for c in range(cols + 1)] for r in range(rows + 1)]
        fs = []
        for r in range(rows):
            a, b = grid[r], grid[r + 1]
            for c in range(cols):
                lit = 0.13 + self.rng.uniform(-0.06, 0.06)
                dim = -0.13 + self.rng.uniform(-0.06, 0.06)
                if r % 2 == 0:
                    fs.append(self.face([a[c], b[c], a[c + 1]], "mail", lit))
                    fs.append(self.face([b[c], b[c + 1], a[c + 1]], "mail", dim))
                else:
                    fs.append(self.face([a[c], b[c], b[c + 1]], "mail", lit))
                    fs.append(self.face([a[c], b[c + 1], a[c + 1]], "mail", dim))
        for f in fs:
            if f is not None:
                f.normal_update()
                c = f.calc_center_median()
                if f.normal.dot(Vector((c.x, c.y, 0))) < 0:
                    f.normal_flip()
        k = cols // 2
        back = []
        for v in (0.0, 0.5, 0.97):
            back.append([self.v(p - n * 0.0035) for p, n in [at(c / k, v) for c in range(k + 1)]])
        for r in range(2):
            for c in range(k):
                f = self.face([back[r][c], back[r][c + 1], back[r + 1][c + 1], back[r + 1][c]], "mail", -0.3)
                f.normal_update()
                m = f.calc_center_median()
                if f.normal.dot(Vector((m.x, m.y, 0))) > 0:
                    f.normal_flip()

    # -- finish: colours into the corners
    def finish(self):
        bm = self.bm
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
        bm.normal_update()
        bvh = BVHTree.FromBMesh(bm)
        rng = random.Random(9)
        rays = []
        for i in range(40):                       # even spread over a hemisphere
            z = (i + 0.5) / 40
            t = i * 2.399963
            s = math.sqrt(1 - z * z)
            rays.append(Vector((s * math.cos(t), s * math.sin(t), z)))
        col = bm.loops.layers.float_color.new("Color")
        for f in bm.faces:
            key = KEYS[f[self.key]]
            light, dark = COLOURS[key]
            rot = f.normal.to_track_quat("Z", "Y")
            for l in f.loops:
                p = l.vert.co
                q = p.lerp(f.calc_center_median(), 0.12) + f.normal * 0.0006
                hit = 0.0
                for r in rays:
                    h = bvh.ray_cast(q, rot @ r, self.AO_REACH)
                    if h[0] is not None:
                        hit += 1.0 - 0.5 * h[3] / self.AO_REACH
                ao = 1.0 - 0.62 * hit / len(rays)
                # rust and dirt gather in patches, and where it is sheltered
                n = noise.fractal(p * self.GRAIN + Vector((self.seed * 3.1, 0, 0)), 1.0, 2.0, 3)
                mix = smooth(0.30 + 0.55 * n + 0.9 * (1 - ao))
                # knocked and polished along the sharp edges
                sharp = [e.calc_face_angle_signed(0.0) for e in l.vert.link_edges if len(e.link_faces) == 2]
                wear = max(0.0, max(sharp, default=0.0) - 0.35) * (0.10 if key != "leather" else 0.05)
                k = ao * (1.0 + f[self.tone] + wear)
                c = [light[i] + (dark[i] - light[i]) * mix for i in range(3)]
                c = lin([min(1.0, max(0.0, x * k)) for x in c])
                l[col] = (c[0], c[1], c[2], 1.0)
        me = bpy.data.meshes.new(self.name)
        bm.to_mesh(me)
        bm.free()
        for p in me.polygons:
            p.use_smooth = False
        me.color_attributes.active_color = me.color_attributes["Color"]
        me.materials.append(material())
        o = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(o)
        print("%s: %d tris" % (self.name, sum(len(p.vertices) - 2 for p in me.polygons)))
        return o


def material():
    m = bpy.data.materials.get("worn")
    if m:
        return m
    m = bpy.data.materials.new("worn")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Color"
    nt.links.new(vc.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Base Color"].default_value = (1, 1, 1, 1)
    bsdf.inputs["Roughness"].default_value = 0.55
    bsdf.inputs["Metallic"].default_value = 0.0
    m.use_backface_culling = True
    return m


def export(o, path):
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    # A layer made through bmesh is not the render colour until it is picked,
    # and without one the exporter writes a white COLOR_0 (the only one Godot
    # reads) and puts ours in COLOR_1.
    colours = o.data.color_attributes
    colours.render_color_index = colours.find("Color")
    colours.active_color_index = colours.find("Color")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=True, export_normals=True, export_texcoords=False,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False,
                              export_materials="EXPORT", export_image_format="NONE",
                              export_animations=False, export_extras=False)
    print("exported", path)
