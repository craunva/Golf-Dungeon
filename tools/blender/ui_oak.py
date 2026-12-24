"""Renders assets/ui/oak.png: the carved oak, iron and vellum the menus are
made of (UIBox, the "oak" look; Casey, 2026-12-24: heavily viking, not
cartoony).
  blender -b -P tools/blender/ui_oak.py [-- --out=<png> --samples=N]
One 2048 x 1024 picture at 2 px per menu unit:
  0,0      1024 x 1024  the panel's carved frame with iron corners, and inside
                        it (112..912) the boards that go behind
  1024,0    600 x 88    boards for buttons, one per row of 96: normal, hover,
                        pressed (bronze), red, red hover
  1024,480  600 x 44    the knotwork strip beside a title, ending in a serpent's head
  1536,544  448 x 448   vellum
Everything that repeats is cross-faded, so it tiles without a seam."""
import bpy, math, os, random, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
opt = dict(a.lstrip("-").split("=", 1) for a in args)
OUT = opt.get("out", os.path.join(HERE, "../../assets/ui/oak.png"))
SAMPLES = int(opt.get("samples", 96))
TMP = os.path.join(bpy.app.tempdir, "ui_oak.png")
PX = 100.0                     # render pixels per Blender unit
FRAME = 0.44                   # the carved frame's width (22 menu units)
PERIOD = 0.6                   # one repeat of the braid


def fresh():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = True
    sc.render.film_transparent = True
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.color_mode = "RGBA"
    w = bpy.data.worlds.new("w"); sc.world = w
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = (0.8, 0.74, 0.66, 1); bg.inputs[1].default_value = 0.42
    for rot, e, c, ang in (((math.radians(52), 0, math.radians(218)), 4.2, (1, .86, .68), 6),
                           ((math.radians(60), 0, math.radians(35)), 0.45, (.75, .82, 1), 30)):
        l = bpy.data.lights.new("sun", "SUN"); l.energy = e; l.color = c; l.angle = math.radians(ang)
        o = bpy.data.objects.new("sun", l); o.rotation_euler = rot; sc.collection.objects.link(o)
    return sc


def shoot(sc, w, h):
    cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; cam.ortho_scale = max(w, h) / PX
    o = bpy.data.objects.new("c", cam); o.location = (0, 0, 10); sc.collection.objects.link(o); sc.camera = o
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.filepath = TMP
    bpy.ops.render.render(write_still=True)
    im = bpy.data.images.load(TMP, check_existing=False)
    a = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(a)
    return a.reshape(h, w, 4)[::-1].copy()      # top row first


class Mat:
    def __init__(self, name):
        self.m = bpy.data.materials.new(name); self.m.use_nodes = True
        self.t = self.m.node_tree; self.n = self.t.nodes
        self.b = next(n for n in self.n if n.type == "BSDF_PRINCIPLED")

    def new(self, kind, **inputs):
        n = self.n.new(kind)
        for k, v in inputs.items():
            n.inputs[k.replace("_", " ")].default_value = v
        return n

    def link(self, a, b):
        self.t.links.new(a, b)

    def ramp(self, fac, stops):
        r = self.n.new("ShaderNodeValToRGB"); e = r.color_ramp.elements
        while len(e) < len(stops): e.new(0.5)
        for el, (p, c) in zip(e, stops): el.position = p; el.color = (*c, 1)
        self.link(fac, r.inputs["Fac"]); return r.outputs["Color"]


def rgb(h):
    return tuple(((int(h[i:i + 2], 16) / 255) ** 2.2) for i in (0, 2, 4))


def oak(name, dark, mid, light, along=1, worn=None, rough=0.62, bump=0.35):
    """Old oiled oak, its grain along x (0) or y (1). worn: (z low, z high,
    colour) rubs the high parts of a carving pale and leaves its depths dark."""
    m = Mat(name)
    geo = m.new("ShaderNodeTexCoord")
    info = m.new("ShaderNodeObjectInfo")
    mp = m.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (0.35, 5.5, 1) if along == 0 else (5.5, 0.35, 1)
    add = m.n.new("ShaderNodeVectorMath")
    comb = m.n.new("ShaderNodeCombineXYZ")
    mul = m.n.new("ShaderNodeMath"); mul.operation = "MULTIPLY"; mul.inputs[1].default_value = 37.0
    m.link(info.outputs["Random"], mul.inputs[0])
    for i in range(3): m.link(mul.outputs[0], comb.inputs[i])
    m.link(geo.outputs["Object"], mp.inputs["Vector"])
    m.link(mp.outputs[0], add.inputs[0]); m.link(comb.outputs[0], add.inputs[1])
    big = m.new("ShaderNodeTexNoise", Scale=1.3, Detail=6.0, Roughness=0.6, Distortion=0.7)
    fine = m.new("ShaderNodeTexNoise", Scale=9.0, Detail=5.0, Roughness=0.7)
    m.link(add.outputs[0], big.inputs["Vector"]); m.link(add.outputs[0], fine.inputs["Vector"])
    mix = m.n.new("ShaderNodeMath"); mix.operation = "MULTIPLY_ADD"; mix.inputs[1].default_value = 0.35
    m.link(fine.outputs["Fac"], mix.inputs[0])
    sub = m.n.new("ShaderNodeMath"); sub.operation = "MULTIPLY"; sub.inputs[1].default_value = 0.68
    m.link(big.outputs["Fac"], sub.inputs[0]); m.link(sub.outputs[0], mix.inputs[2])
    col = m.ramp(mix.outputs[0], [(0.36, rgb(dark)), (0.52, rgb(mid)), (0.68, rgb(light))])
    if worn:
        pos = m.n.new("ShaderNodeNewGeometry"); sep = m.n.new("ShaderNodeSeparateXYZ")
        m.link(pos.outputs["Position"], sep.inputs[0])
        mr = m.n.new("ShaderNodeMapRange"); mr.inputs["From Min"].default_value = worn[0]; mr.inputs["From Max"].default_value = worn[1]
        m.link(sep.outputs["Z"], mr.inputs["Value"])
        mc = m.n.new("ShaderNodeMixRGB"); mc.blend_type = "MULTIPLY"; mc.inputs[0].default_value = 1
        tint = m.ramp(mr.outputs[0], [(0.0, (.16, .13, .11)), (0.55, (.8, .75, .7)), (1.0, worn[2])])
        m.link(col, mc.inputs[1]); m.link(tint, mc.inputs[2]); col = mc.outputs[0]
    m.link(col, m.b.inputs["Base Color"])
    m.b.inputs["Roughness"].default_value = rough
    bp = m.new("ShaderNodeBump", Strength=bump, Distance=0.02)
    m.link(mix.outputs[0], bp.inputs["Height"]); m.link(bp.outputs[0], m.b.inputs["Normal"])
    return m.m


def metal(name, dark, light, rough=0.5, scale=7.0, bump=0.5):
    m = Mat(name)
    geo = m.new("ShaderNodeTexCoord")
    n = m.new("ShaderNodeTexNoise", Scale=scale, Detail=7.0, Roughness=0.62)
    m.link(geo.outputs["Object"], n.inputs["Vector"])
    m.link(m.ramp(n.outputs["Fac"], [(0.35, rgb(dark)), (0.68, rgb(light))]), m.b.inputs["Base Color"])
    m.b.inputs["Metallic"].default_value = 0.75; m.b.inputs["Roughness"].default_value = rough
    bp = m.new("ShaderNodeBump", Strength=bump, Distance=0.02)
    m.link(n.outputs["Fac"], bp.inputs["Height"]); m.link(bp.outputs[0], m.b.inputs["Normal"])
    return m.m


def obj(name, verts, faces, mat, bevel=0.0, segs=2, smooth=False):
    me = bpy.data.meshes.new(name); me.from_pydata(verts, [], faces); me.update()
    me.materials.append(mat)
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
    if bevel:
        b = o.modifiers.new("b", "BEVEL"); b.width = bevel; b.segments = segs; b.limit_method = "ANGLE"
    if smooth:
        for p in me.polygons: p.use_smooth = True
    return o


def box(x0, y0, x1, y1, z0, z1, mat, bevel=0.012, wob=0.0, rng=random):
    v = [(x, y, z) for z in (z0, z1) for x, y in ((x0, y0), (x1, y0), (x1, y1), (x0, y1))]
    v = [(x + rng.uniform(-wob, wob), y + rng.uniform(-wob, wob), z) for x, y, z in v]
    return obj("box", v, [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], mat, bevel)


def outline(pts, z0, z1, mat, bevel=0.015, segs=3):
    n = len(pts)
    v = [(x, y, z0) for x, y in pts] + [(x, y, z1) for x, y in pts]
    f = [tuple(range(n - 1, -1, -1)), tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    return obj("cut", v, f, mat, bevel, segs)


def band(path, half, h, mat):
    """A carved strand along path [(x, y, z)]: rounded shoulders and a groove
    down its middle, as in the ring-chain and Urnes carvings."""
    prof = [(-1, -1.2), (-1, .35), (-.8, .85), (-.52, 1), (-.26, .92), (0, .45), (.26, .92), (.52, 1), (.8, .85), (1, .35), (1, -1.2)]
    v, f, k = [], [], len(prof)
    for i, (x, y, z) in enumerate(path):
        a, b = path[max(i - 1, 0)], path[min(i + 1, len(path) - 1)]
        dx, dy = b[0] - a[0], b[1] - a[1]; d = math.hypot(dx, dy) or 1
        w = half(i / (len(path) - 1)) if callable(half) else half
        for s, u in prof: v.append((x - dy / d * s * w, y + dx / d * s * w, z + u * h))
        if i:
            for j in range(k - 1): f.append(((i - 1) * k + j, (i - 1) * k + j + 1, i * k + j + 1, i * k + j))
    f = [q[::-1] for q in f]
    return obj("band", v, f, mat, smooth=True)


def braid(x0, x1, y, z, amp, half, h, mat, along=0):
    """Three strands plaited over and under from x0 to x1."""
    for s in range(3):
        ph = math.tau * s / 3
        path = []
        n = int((x1 - x0) / PERIOD * 40)
        for i in range(n + 1):
            x = x0 + (x1 - x0) * i / n
            t = math.tau * (x - x0) / PERIOD + ph
            p = (x, y + amp * math.sin(t), z + h * 0.75 * math.sin(2 * t))
            path.append(p if along == 0 else (p[1], p[0], p[2]))
        band(path, half, h, mat)


def tileable(a, fade, axis):
    """Drop the last `fade` pixels, blended into the first ones."""
    a = np.moveaxis(a, axis, 0).copy(); n = a.shape[0]
    t = np.linspace(0, 1, fade)[:, None, None]
    a[:fade] = a[n - fade:] * (1 - t) + a[:fade] * t
    return np.moveaxis(a[: n - fade], 0, axis)


def panel():
    sc = fresh(); rng = random.Random(4)
    R = 5.12; I = R - FRAME
    rail = {k: oak("rail%d" % k, "2a1b11", "4a3120", "6b4a30", k, worn=(0.1, 0.4, (1.5, 1.42, 1.3)), bump=0.3) for k in (0, 1)}
    cut = {k: oak("cut%d" % k, "3a2616", "61422a", "8a623f", k, worn=(0.12, 0.38, (1.65, 1.5, 1.32)), bump=0.22) for k in (0, 1)}
    iron = metal("iron", "17181a", "4b4d50", 0.48)
    for k in (0, 1):
        for side in (-1, 1):
            def rect(a, b, z0, z1, m, bv):   # a..b out from the inner edge of the frame
                lo, hi = sorted((side * (I + a), side * (I + b)))
                return box(-R, lo, R, hi, z0, z1, m, bv) if k == 0 else box(lo, -R, hi, R, z0, z1, m, bv)
            rect(0, FRAME, -.2, .13, rail[k], .01)
            rect(0, .065, 0, .33, rail[k], .02)
            rect(FRAME - .075, FRAME, 0, .36, rail[k], .025)
            n = int(2 * I / PERIOD); half = n * PERIOD / 2
            braid(-half - PERIOD, half + PERIOD, side * (I + .215), .2, .088, .04, .05, cut[k], k)
    # Forged straps over the corners, nailed down.
    for sx in (-1, 1):
        for sy in (-1, 1):
            L, W = 1.0, FRAME + .02
            pts = [(R, R), (R - L + .12, R), (R - L, R - W * .5), (R - L + .12, R - W), (R - W - .08, R - W), (R - W, R - W - .08), (R - W, R - L + .12), (R - W * .5, R - L), (R, R - L + .12)]
            pts = [(x + rng.uniform(-.012, .012) * (x < R), y + rng.uniform(-.012, .012) * (y < R)) for x, y in pts]
            pts = [(x * sx, y * sy) for x, y in pts]
            if sx * sy < 0: pts.reverse()
            outline(pts, .1, .43, iron, .03)
            for px, py in ((R - .23, R - .23), (R - .74, R - .22), (R - .22, R - .74)):
                bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=10, radius=.066, location=(px * sx, py * sy, .44))
                o = bpy.context.object; o.scale = (1, 1, .75); o.data.materials.append(iron)
                for p in o.data.polygons: p.use_smooth = True
    a = shoot(sc, 1024, 1024)
    # Corners 112 px; the edges between them repeat every braid, the middle
    # every board. The space the fades free is left as it is.
    c = 112; f = int(PERIOD * PX); L = 1024 - 2 * c
    keep = (L - f) // f * f
    for s in (slice(0, 48), slice(976, 1024)):
        t = tileable(a[s, c:c + keep + f], f, 1); a[s, c:c + keep] = t
        t = tileable(a[c:c + keep + f, s], f, 0); a[c:c + keep, s] = t
    # The boards behind it: six, cut at their gaps, so only their length fades.
    sc = fresh()
    base = oak("boards", "120c08", "21160f", "352419", 1, rough=0.75, bump=0.3)
    w = 800 / PX / 6
    for i in range(-1, 7):
        x = -4 + w * i
        box(x + .008, -5, x + w - .008, 5, -0.3, rng.uniform(-.015, .015), base, 0.018)
    a[c:c + 800, c:c + 800] = tileable(shoot(sc, 800, 920), 120, 0)
    print("PANEL edge tile", keep)
    return a


def boards():
    out = []
    looks = [("241811", "3a281b", "523a28"), ("38271a", "57402c", "765841"), None, ("2f100c", "4d1b14", "682a1f"), ("431812", "6b281d", "8a3b2b")]
    for i, lk in enumerate(looks):
        sc = fresh(); rng = random.Random(20 + i)
        m = oak("b", *lk, 0, bump=0.4, rough=0.58) if lk else metal("bronze", "b58f50", "d9b777", 0.46, 11.0, 0.3)
        edge = metal("rim", "7a5a2c", "c9a262", 0.4)
        under = oak("u", "080504", "0d0806", "150e0a", 0)
        box(-3, -.44, 3, .44, -.1, 0, under, .03)
        box(-2.96, -.385, 2.96, .4, 0, .2, m, .05, .008, rng)
        if i in (1, 4):      # the pointer is on it: a thin bronze line let into the wood
            for y in (-.325, .34): box(-2.9, y - .013, 2.9, y + .013, .1, .213, edge, .004)
            for x in (-2.89, 2.89): box(x - .013, -.325, x + .013, .34, .1, .213, edge, .004)
        out.append(shoot(sc, 600, 88))
    return out


def strip():
    sc = fresh()
    br = metal("bronze", "5d4120", "b48c4c", 0.45, 6.0, 0.3)
    dark = metal("eye", "070504", "0c0907", 0.8)
    x1 = -3 + PERIOD * 8
    braid(-3 - PERIOD, x1, 0, .1, .115, .046, .05, br)
    # The three strands run together into a serpent's neck and head.
    for s in range(3):
        ph = math.tau * s / 3; y0 = .115 * math.sin(ph); path = []
        for i in range(24):
            t = i / 23; e = t * t * (3 - 2 * t)
            path.append((x1 + .34 * t, y0 * (1 - e) + .115 * math.cos(ph) * math.tau * .34 / PERIOD * t * (1 - t) ** 2, .1 + .04 * math.sin(2 * ph) * (1 - e)))
        band(path, lambda u: .046 + .02 * u, .05, br)
    hx = x1 + .3
    head = [(0, .06), (.1, .13), (.22, .165), (.36, .16), (.5, .115), (.68, .085), (.8, .1), (.86, .06), (.84, .0), (.72, -.015), (.56, -.01), (.44, -.03), (.58, -.075), (.68, -.1), (.66, -.15), (.5, -.15), (.34, -.13), (.16, -.12), (0, -.06)]
    outline([(hx + x, y) for x, y in head][::-1], .02, .17, br, .035, 4)
    band([(hx + .16 - .2 * t, .13 + .05 * math.sin(t * 3.1), .12) for t in [i / 12 for i in range(13)]], lambda u: .035 * (1 - .8 * u), .05, br)
    eye = [(hx + .3 + .075 * math.cos(a) , .07 + .036 * math.sin(a)) for a in [math.tau * i / 16 for i in range(16)]]
    outline(eye, .1, .19, br, .01)
    outline([(x * .55 + (hx + .3) * .45, y * .55 + .07 * .45) for x, y in eye], .1, .195, dark, .004)
    return shoot(sc, 600, 44)


def noise(n, cells, rng, octaves=5):
    out = np.zeros((n, n)); amp = 1.0; tot = 0
    for o in range(octaves):
        g = rng.random((cells + 1, cells + 1)); p = np.linspace(0, cells, n, endpoint=False)
        i = p.astype(int); f = p - i; f = f * f * (3 - 2 * f)
        a = g[i][:, i] * (1 - f)[None] + g[i][:, i + 1] * f[None]; b = g[i + 1][:, i] * (1 - f)[None] + g[i + 1][:, i + 1] * f[None]
        out += amp * (a * (1 - f)[:, None] + b * f[:, None]); tot += amp; amp *= .5; cells = min(cells * 2, n)
    return out / tot


def vellum():
    n = 448; rng = np.random.default_rng(11)
    big, fine = noise(n, 4, rng), noise(n, 60, rng, 3)
    y, x = np.mgrid[0:n, 0:n]
    d = np.minimum(np.minimum(x, n - 1 - x), np.minimum(y, n - 1 - y)).astype(float)
    rag = noise(n, 26, rng, 4) * 11 + 2          # px the uneven edge eats in
    alpha = np.clip(d - rag, 0, 1.5) / 1.5
    inside = np.clip(d - rag, 0, None)
    tone = .93 + (big - .5) * .2 + (fine - .5) * .09
    age = np.exp(-inside / 9) * .42 + np.exp(-inside / 34) * .16
    base = np.array([226, 206, 170]) / 255; burnt = np.array([104, 74, 44]) / 255
    c = base[None, None] * tone[..., None]
    c = c * (1 - age[..., None]) + burnt[None, None] * age[..., None]
    for _ in range(420):                          # hairs and scratches of the hide
        px, py, a, l = rng.integers(30, n - 30), rng.integers(30, n - 30), rng.normal(0, .5), rng.integers(4, 22)
        for k in range(l):
            u, v = int(px + k * math.cos(a)), int(py + k * math.sin(a))
            if 0 <= u < n and 0 <= v < n: c[v, u] *= .955
    # Its shadow, so it lifts off whatever is behind it.
    sh = np.zeros((n, n)); sh[5:, 4:] = alpha[:-5, :-4]
    for _ in range(4):
        sh = (sh + np.roll(sh, 1, 0) + np.roll(sh, -1, 0) + np.roll(sh, 1, 1) + np.roll(sh, -1, 1)) / 5
    a = alpha + sh * .5 * (1 - alpha)
    return np.dstack([np.clip(c, 0, 1) * (alpha / np.maximum(a, 1e-4))[..., None], a]).astype(np.float32)


def main():
    sheet = np.zeros((1024, 2048, 4), np.float32)
    sheet[:, :1024] = panel()
    for i, b in enumerate(boards()): sheet[i * 96:i * 96 + 88, 1024:1624] = b
    sheet[480:524, 1024:1624] = strip()
    sheet[544:992, 1536:1984] = vellum()
    sheet[0:64, 1968:2032] = 1       # plain white, for shapes with no picture
    im = bpy.data.images.new("oak", 2048, 1024, alpha=True)
    im.pixels.foreach_set(sheet[::-1].ravel()); im.filepath_raw = os.path.abspath(OUT); im.file_format = "PNG"
    im.save(); print("saved", OUT)


main()
