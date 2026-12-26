"""Viking-styled putters (PutterModel.STYLES), modelled in Blender.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/clubs.py -- [--only=axe,..] [--renders=<folder>] [--no-export]

Writes assets/player/club/club_<name>_head.glb and club_<name>_grip.glb:
  axe      a bearded axe held head down: the flat of the blade is the face,
           the beard rises at the toe
  hammer   a thunder god's hammer: a steel block in bronze bands
  ship     a carved longship: clinker hull, shields on the rail, a dragon's
           neck at the toe

Looks only (Casey: nothing changes how the putter plays). The striking part of
every head fills the plain blade's box, PutterModel.HEAD_SIZE 0.135 x 0.022 x
0.03: flat faces at y +-0.011 up to well over the middle of the ball, the sole
at z -0.015. Anything outside that box is trim the ball does not meet: above it,
or a little past the toe and heel. `check` measures it.

Two pieces because the game stretches the shaft between them (VR fits the club
to the player); the shaft itself stays a plain wooden cylinder of radius SHAFT.

Head space (PutterModel's "Head"): x heel to toe, y the swing, z sole to top,
origin the middle of the blade; the shaft leaves (-0.028, 0, 0) leaning 22
degrees to the heel. Grip space (the putter's own): the hand at the origin, the
shaft down -z, the butt at +z 0.075.
"""
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
from smithy import Work, export, smooth  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
OUT = os.path.join(ROOT, "assets", "player", "club")
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def arg(name, default=None):
    for a in args:
        if a.startswith("--%s=" % name):
            return a.split("=", 1)[1]
    return default


HX, HY, HZ = 0.0675, 0.011, 0.015          # half of HEAD_SIZE
LIE = math.radians(22.0)
JOINT = Vector((-0.028, 0, 0))
UP = Vector((-math.sin(LIE), 0, math.cos(LIE)))      # up the shaft
SHAFT = 0.0085


class Club(Work):
    AO_REACH = 0.02
    GRAIN = 70.0

    def finish(self):
        # x, y, z as Godot has them -> Blender, so the +Y up export brings them back
        self.bm.transform(Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1))))
        return super().finish()

    def slab(self, stations, key, tone=0.0, keys=None):
        """A body along x: stations of (x, [(y, z) ...]) with as many points each."""
        rows = [[self.v(Vector((x(z) if callable(x) else x, y, z))) for y, z in sec] for x, sec in stations]
        fs = []
        n = len(rows[0])
        for i in range(len(rows) - 1):
            for k in range(n):
                fs.append(self.face([rows[i][k], rows[i][(k + 1) % n], rows[i + 1][(k + 1) % n], rows[i + 1][k]],
                                    keys(i, k) if keys else key, tone + self.rng.uniform(-0.03, 0.03)))
        fs.append(self.face(rows[0], keys(0, 0) if keys else key, tone))
        fs.append(self.face(rows[-1][::-1], keys(len(rows) - 2, 0) if keys else key, tone))
        self.orient(fs)

    def inlay(self, pts, side, width, key, y=HY, tone=0.0, h=0.0005):
        """A line let into a face: pts (x, z), side +1 or -1."""
        n = Vector((0, side, 0))
        self.strip([(Vector((x, side * (y(x, z) if callable(y) else y), z)), n) for x, z in pts], width, h, key, sink=0.0002, bevel=0.9, tone=tone)

    def collar(self, up0, radii, key, sides=8, tones=None, step=None, flat=True, wrap=None):
        """Rings round the shaft where it leaves the head, from up0 along it."""
        pts = [JOINT + UP * u for u in up0]
        self.tube(pts, radii, key, sides=sides, tones=tones, flat_end=flat, wrap=wrap)


# ---------------------------------------------------------------- heads

def axe_head():
    h = Club("club_axe_head", 4)
    # top and bottom outline along x, heel to toe
    top = [(-HX, 0.0145), (-0.055, 0.0170), (-0.044, 0.020), (-0.010, 0.020), (0.004, 0.0155), (0.022, 0.0165), (0.038, 0.024), (0.050, 0.038), (0.059, 0.055), (HX, 0.068)]
    low = [(-HX, -0.0125), (-0.055, -HZ), (-0.044, -HZ), (-0.010, -HZ), (0.004, -HZ), (0.022, -HZ), (0.038, -HZ), (0.050, -HZ), (0.059, -HZ), (HX, -HZ)]

    def thick(x, z):
        # full thickness where the ball can meet it, thinner up the beard
        t = HY if z <= 0.0155 else HY - 0.0062 * smooth((z - 0.0155) / 0.035)
        return t * (1.0 if x < 0.012 or z <= 0.0155 else 1.0 - 0.12 * smooth((x - 0.012) / 0.05))

    st = []
    fr = (0.0, 0.12, 0.36, 0.60, 0.90, 1.0)
    for (x, zt), (_, zb) in zip(top, low):
        zs = [zb, zb + 0.0022, 0.0, 0.0155 if zt > 0.0185 else zt - 0.004, zt - 0.0022, zt]
        zs = sorted(zs)
        side = [(thick(x, z) * (0.80 if i in (0, 5) else 1.0), z) for i, z in enumerate(zs)]
        st.append((x, side + [(-y, z) for y, z in side[::-1]]))
    # the edge: past the toe, curved, ground thin
    n = 6
    for k, (dx, t) in enumerate(((0.0085, 0.42), (0.0150, 0.06))):
        zt, zb = 0.071 + 0.003 * k, -HZ + 0.0010 * k
        zs = [zb, zb + 0.012, 0.012, 0.032, 0.054, zt]
        bow = lambda z, dx=dx, k=k: HX + dx * (0.80 + 0.35 * math.sin(math.pi * min(1.0, max(0.0, (z + 0.015) / 0.088)))) - (0.004 * k if z > 0.07 else 0.0)
        side = [(max(0.0005, thick(HX, z) * t), z) for z in zs]
        st.append((bow, side + [(-y, z) for y, z in side[::-1]]))
    ends = len(st) - 2
    h.slab(st, "iron", keys=lambda i, k: "steel" if i >= ends - 0 else ("iron" if i >= 4 else "iron_dark"))
    # silver let into the cheeks: one long beast coiling along the blade
    for s in (1, -1):
        y = lambda x, z: thick(x, z)
        body = [(-0.060 + 0.100 * t, 0.0010 + 0.0072 * math.sin(t * math.pi * 3.0)) for t in [i / 18.0 for i in range(19)]]
        body += [(0.046, 0.0085), (0.0515, 0.0145)]
        h.inlay(body, s, 0.0030, "steel", tone=0.12)
        vine = [(-0.060 + 0.100 * t, 0.0010 - 0.0072 * math.sin(t * math.pi * 3.0)) for t in [i / 18.0 for i in range(19)]]
        h.inlay(vine, s, 0.0018, "bronze", tone=0.05, h=0.0008)
        h.inlay([(-0.0645, -0.0095), (-0.030, -0.0112), (0.020, -0.0112), (0.060, -0.0112)], s, 0.0012, "steel", tone=0.05)
        for x, z in ((-0.043, 0.0010), (-0.010, 0.0010), (0.0235, 0.0010)):
            h.rivet(Vector((x, s * HY, z)), Vector((0, s, 0)), r=0.0021, h=0.0008, key="bronze")
    # the eye, then a wedge and thongs up the haft
    h.collar((0.012, 0.022, 0.030, 0.046, 0.050), (0.0165, 0.0160, 0.0138, 0.0128, 0.0120), "iron_dark", tones=[0.0, 0.08, 0.0, 0.12])
    h.collar([0.047 + 0.0042 * i for i in range(13)], [0.0112] * 13, "leather", wrap=(2, 0.12, 0.25))
    return h.finish()


def hammer_head():
    h = Club("club_hammer_head", 6)
    b = 0.0016
    sec = lambda y, z0, z1: [(y - b, z0), (y, z0 + b), (y, z1 - b), (y - b, z1), (-(y - b), z1), (-y, z1 - b), (-y, z0 + b), (-(y - b), z0)]
    # block, with bevelled ends running out past toe and heel
    h.slab([(-0.0775, sec(0.0062, -0.0085, 0.0150)), (-HX, sec(HY, -HZ, 0.0195)), (-0.052, sec(HY, -HZ, 0.0200)), (-0.0510, sec(0.0102, -0.0142, 0.0190)),
            (0.0510, sec(0.0102, -0.0142, 0.0190)), (0.052, sec(HY, -HZ, 0.0200)), (HX, sec(HY, -HZ, 0.0195)), (0.0775, sec(0.0062, -0.0085, 0.0150))],
           "steel", keys=lambda i, k: "iron_dark" if i == 3 else "steel")
    # the panel between, flat where the ball meets it, framed in bronze
    h.slab([(-0.0485, sec(HY, -0.0148, 0.0185)), (0.0485, sec(HY, -0.0148, 0.0185))], "iron", tone=0.05)
    # its shoulders: a roof up to the haft
    roof = [(-0.058, 0.0195, 0.0195), (-0.046, 0.0195, 0.0290), (-0.034, 0.0195, 0.0345), (-0.014, 0.0195, 0.0335), (0.010, 0.0195, 0.0265), (0.040, 0.0195, 0.0205), (0.047, 0.0195, 0.0197)]
    h.slab([(x, [(0.0098, 0.0175), (0.0098, z1 * 0.45 + 0.0195 * 0.55), (0.0055, z1), (-0.0055, z1), (-0.0098, z1 * 0.45 + 0.0195 * 0.55), (-0.0098, 0.0175)]) for x, z0, z1 in roof],
           "iron_dark", tone=0.06)
    for s in (1, -1):
        # a plait of three strands
        for k in range(3):
            w = [(-0.043 + 0.086 * t, 0.0018 + 0.0068 * math.sin(t * math.pi * 4.0 + k * 2 * math.pi / 3)) for t in [i / 24.0 for i in range(25)]]
            h.inlay(w, s, 0.0026, "bronze", tone=(0.10, 0.0, -0.10)[k], h=0.0005 + 0.0002 * k)
        for z in (-0.0108, 0.0145):
            h.inlay([(-0.0480, z), (-0.016, z), (0.016, z), (0.0480, z)], s, 0.0017, "bronze", tone=0.05)
        for x in (-0.0600, 0.0600):
            for z in (-0.0075, 0.0110):
                h.rivet(Vector((x, s * HY, z)), Vector((0, s, 0)), r=0.0026, h=0.0010, key="bronze")
            h.inlay([(x, -0.0045), (x, 0.0080)], s, 0.0016, "iron_dark", tone=-0.2)
    h.collar((0.026, 0.038, 0.042, 0.060, 0.064, 0.070), (0.0150, 0.0142, 0.0160, 0.0125, 0.0140, 0.0128), "bronze", tones=[0.0, 0.10, -0.05, 0.12, 0.05])
    h.collar([0.068 + 0.0042 * i for i in range(8)], [0.0106] * 8, "leather", wrap=(2, 0.12, 0.25))
    return h.finish()


def ship_head():
    h = Club("club_ship_head", 9)
    # hull: strakes lapping like roof tiles; full thickness from below the
    # ball's middle up to the rail
    xs = [-0.0725, -0.0650, -0.045, -0.025, 0.0, 0.025, 0.045, 0.0650, 0.0725]
    pinch = [0.38, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.38]
    sheer = [0.0060, 0.0030, 0.0012, 0.0, 0.0, 0.0002, 0.0016, 0.0040, 0.0080]
    lines = [(0.0050, -0.0150), (0.0092, -0.0118), (0.0100, -0.0118), (0.0108, -0.0052), (0.0102, -0.0052), (0.0110, 0.0030), (0.0104, 0.0030),
             (0.0110, 0.0118), (0.0110, 0.0146), (0.0082, 0.0146), (0.0074, 0.0100)]
    st = []
    for x, p, s in zip(xs, pinch, sheer):
        rock = 0.0060 if p < 1.0 else 0.0                      # the keel lifts at both ends
        side = [(y * p, z + (rock if z < -0.011 else 0.0) + (s if z > -0.014 else s * 0.25) * (0.3 + 0.7 * (z + 0.015) / 0.03)) for y, z in lines]
        st.append((x, side + [(-y, z) for y, z in side[::-1]]))
    n = len(lines)

    def plank(i, k):
        k = min(k, 2 * n - 2 - k) if k < 2 * n - 1 else -1
        if k in (7, 8):
            return "oak_dark"
        if k in (9, 10):
            return "oak_dark"
        return "oak"

    h.slab(st, "oak", keys=plank)
    # the shadow under each lap, and rivets along it
    for s in (1, -1):
        for z, y in ((-0.0118, 0.0096), (-0.0052, 0.0105), (0.0030, 0.0107)):
            h.inlay([(x, z + sh * (0.3 + 0.7 * (z + 0.015) / 0.03)) for x, sh in zip(xs[1:-1], sheer[1:-1])], s, 0.0011, "dark", y=y, h=0.0004, tone=0.3)
    for s in (1, -1):
        for z, y in ((-0.0085, 0.0104), (-0.0010, 0.0106), (0.0068, 0.0107)):
            for i in range(8):
                x = -0.0525 + 0.105 * i / 7.0 + h.rng.uniform(-0.001, 0.001)
                h.rivet(Vector((x, s * y, z)), Vector((0, s, 0)), r=0.0010, h=0.0006, key="iron_dark", tone=-0.1)
        # shields hung on the rail, over the ball's middle
        for i in range(7):
            if i == 1:
                continue                            # the mast stands here
            x = -0.0510 + 0.0170 * i
            c = Vector((x, s * 0.0110, 0.0165 + (0.0008 if i in (0, 6) else 0.0)))
            shield(h, c, s, 0.0083, i)
    # stem and stern: one curling neck each, the dragon's at the toe
    neck = [Vector(p) for p in ((0.0600, 0, -0.0085), (0.0700, 0, 0.0000), (0.0775, 0, 0.0130), (0.0800, 0, 0.0280), (0.0775, 0, 0.0420), (0.0755, 0, 0.0530), (0.0790, 0, 0.0620))]
    h.tube(neck, [0.0050, 0.0075, 0.0070, 0.0062, 0.0056, 0.0056, 0.0064], "oak", sides=8, squash=0.85, flat_end=True, tones=[0, 0.05, -0.05, 0.05, -0.05, 0.05])
    # its head looks out over the toe
    h.tube([Vector(p) for p in ((0.0725, 0, 0.0610), (0.0790, 0, 0.0655), (0.0870, 0, 0.0650), (0.0950, 0, 0.0615), (0.1010, 0, 0.0600))],
           [0.0042, 0.0068, 0.0060, 0.0044, 0.0036], "oak", sides=8, flat_end=True, tones=[0.05, 0.10, 0.05, 0.12])
    h.tube([Vector(p) for p in ((0.0800, 0, 0.0590), (0.0880, 0, 0.0565), (0.0960, 0, 0.0535))], [0.0036, 0.0030, 0.0018], "oak_dark", sides=6)
    for s in (1, -1):
        h.rivet(Vector((0.0835, s * 0.0052, 0.0680)), Vector((0.2, s, 0.45)).normalized(), r=0.0021, h=0.0014, key="bronze", tone=0.2)
        h.tube([Vector((0.0780, s * 0.0040, 0.0690)), Vector((0.0735, s * 0.0062, 0.0745)), Vector((0.0665, s * 0.0068, 0.0770))], [0.0026, 0.0020, 0.0008], "oak_dark", sides=5)
    # mane: a comb down the back of the neck
    for i, (x, z) in enumerate(((0.0705, 0.0560), (0.0700, 0.0480), (0.0715, 0.0395), (0.0730, 0.0310), (0.0728, 0.0225))):
        h.tube([Vector((x + 0.004, 0, z)), Vector((x - 0.0040, 0, z + 0.0035))], [0.0026, 0.0010], "red", sides=5)
    stern = [Vector(p) for p in ((-0.0610, 0, -0.0085), (-0.0705, 0, 0.0000), (-0.0775, 0, 0.0120), (-0.0805, 0, 0.0250), (-0.0790, 0, 0.0350), (-0.0735, 0, 0.0400), (-0.0690, 0, 0.0370), (-0.0705, 0, 0.0325))]
    h.tube(stern, [0.0050, 0.0072, 0.0062, 0.0050, 0.0042, 0.0036, 0.0030, 0.0024], "oak", sides=8, squash=0.85, tones=[0, 0.05, -0.05, 0.05, -0.05, 0.05, 0.0])
    # the mast step and its lashing
    h.collar((0.004, 0.022, 0.027, 0.034), (0.0135, 0.0122, 0.0140, 0.0118), "oak_dark", tones=[0.0, 0.10, 0.05])
    h.collar([0.033 + 0.0040 * i for i in range(12)], [0.0108] * 12, "rope", wrap=(1, 0.16, 0.30))
    return h.finish()


def shield(h, c, s, r, i):
    """A round shield, quartered or plain, with a rim and an iron boss."""
    n = Vector((0, s, 0))
    seg = 10
    ring = lambda q, d: [h.v(c + Vector((math.cos(2 * math.pi * k / seg) * q, 0, math.sin(2 * math.pi * k / seg) * q)) + n * d) for k in range(seg)]
    back, rim, face, boss = ring(r, -0.0006), ring(r, 0.0011), ring(r * 0.86, 0.0013), ring(r * 0.30, 0.0014)
    tip = h.v(c + n * 0.0034)
    fs = []
    a, b = (("red", "cream"), ("oak_dark", "red"), ("cream", "oak_dark"))[i % 3]
    for k in range(seg):
        j = (k + 1) % seg
        fs.append(h.face([back[k], back[j], rim[j], rim[k]], "leather"))
        fs.append(h.face([rim[k], rim[j], face[j], face[k]], "leather", 0.1))
        fs.append(h.face([face[k], face[j], boss[j], boss[k]], a if (k * 4 // seg) % 2 == 0 else b, h.rng.uniform(-0.05, 0.05)))
        fs.append(h.face([boss[k], boss[j], tip], "iron", 0.1))
    fs.append(h.face(back, "dark"))
    h.orient(fs)


# ---------------------------------------------------------------- grips

def along(zs):
    return [Vector((0, 0, z)) for z in zs]


def axe_grip():
    h = Club("club_axe_grip", 5)
    n = 24
    h.tube(along([0.060 - 0.225 * i / n for i in range(n + 1)]), [0.0128 + 0.0008 * math.cos(i * 0.5) for i in range(n + 1)], "leather", sides=8, flat_end=True, wrap=(1, 0.10, 0.22))
    h.tube(along((0.080, 0.077, 0.068, 0.060, 0.056)), [0.0085, 0.0145, 0.0165, 0.0150, 0.0135], "iron_dark", sides=8, flat_end=True, tones=[0.1, 0.05, 0.1, 0])
    h.tube(along((-0.163, -0.167, -0.175, -0.179)), [0.0125, 0.0140, 0.0138, 0.0112], "iron_dark", sides=8, flat_end=True, tones=[0, 0.12, 0])
    return h.finish()


def hammer_grip():
    h = Club("club_hammer_grip", 7)
    n = 24
    h.tube(along([0.056 - 0.215 * i / n for i in range(n + 1)]), [0.0132] * (n + 1), "leather", sides=8, flat_end=True, tones=[-0.15] * n, wrap=(2, 0.10, 0.25))
    h.tube(along((0.078, 0.075, 0.066, 0.058, 0.054, 0.048)), [0.0090, 0.0140, 0.0160, 0.0140, 0.0155, 0.0138], "bronze", sides=8, flat_end=True, tones=[0.1, 0.0, 0.08, -0.05, 0.1])
    # a ring through the butt
    ring = [Vector((0.0125 * math.cos(2 * math.pi * k / 10), 0, 0.086 + 0.0125 * math.sin(2 * math.pi * k / 10))) for k in range(11)]
    h.tube(ring, [0.0022] * 11, "iron", sides=5, flat_end=True)
    h.tube(along((-0.156, -0.160, -0.166, -0.172, -0.176)), [0.0130, 0.0146, 0.0132, 0.0146, 0.0112], "bronze", sides=8, flat_end=True, tones=[0, 0.1, -0.05, 0.1])
    return h.finish()


def ship_grip():
    h = Club("club_ship_grip", 10)
    n = 34
    h.tube(along([0.052 - 0.205 * i / n for i in range(n + 1)]), [0.0126] * (n + 1), "rope", sides=8, flat_end=True, wrap=(1, 0.12, 0.28))
    h.tube(along((0.080, 0.077, 0.070, 0.062, 0.056, 0.050, 0.046)), [0.0070, 0.0125, 0.0158, 0.0150, 0.0125, 0.0145, 0.0128], "oak_dark", sides=8, flat_end=True, tones=[0.1, 0.1, 0.05, 0, 0.1, 0])
    h.tube(along((-0.150, -0.155, -0.168, -0.174)), [0.0128, 0.0142, 0.0128, 0.0102], "oak_dark", sides=8, flat_end=True, tones=[0.05, 0.1, 0])
    return h.finish()


CLUBS = {"axe": (axe_head, axe_grip), "hammer": (hammer_head, hammer_grip), "ship": (ship_head, ship_grip)}


# ---------------------------------------------------------------- checks, export, renders

def check(o):
    """The face is where the plain blade's is, over its whole length, at the
    height the ball meets it (its middle is 0.0063 above the blade's)."""
    from mathutils.bvhtree import BVHTree
    dg = bpy.context.evaluated_depsgraph_get()
    b = BVHTree.FromObject(o, dg)
    back = Matrix(((1, 0, 0), (0, 0, 1), (0, -1, 0)))          # Blender -> head space
    worst = 0.0
    for s in (1, -1):
        for i in range(27):
            x = -0.0645 + 0.129 * i / 26
            for z in (0.002, 0.0063, 0.010):
                p = back.transposed() @ Vector((x, s * 0.1, z))
                hit = b.ray_cast(p, back.transposed() @ Vector((0, -s, 0)))
                y = (back @ hit[0]).y * s if hit[0] is not None else 0.0
                worst = max(worst, abs(y - HY))
    zs = [(back @ v.co).z for v in o.data.vertices]
    print("  %s: face within %.1f mm of the plain blade's, sole %.1f mm from its" % (o.name, worst * 1000, (min(zs) + HZ) * 1000))


def renders(folder, clubs):
    os.makedirs(folder, exist_ok=True)
    D = math.radians
    sc = bpy.context.scene
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            continue
    sc.view_settings.view_transform = "Standard"
    sc.render.resolution_x, sc.render.resolution_y = 1500, 1000
    w = bpy.data.worlds.new("w")
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.24, 0.26, 0.32, 1)
    bg.inputs["Strength"].default_value = 0.9
    sc.world = w
    ld = bpy.data.lights.new("sun", "SUN")
    ld.energy = 2.8
    sun = bpy.data.objects.new("sun", ld)
    sun.rotation_euler = (D(48), D(-14), D(-32))
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 0.60
    cam.location = (0, -4, 0)
    cam.rotation_euler = (D(90), 0, 0)
    # head space -> Blender's with z up
    stand = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))
    for r, (head, grip) in enumerate(clubs):
        z = 0.125 - 0.135 * r
        for i, (yaw, pitch) in enumerate(((180, 0), (150, 25), (90, 0))):
            c = head if i == 0 else bpy.data.objects.new("c", head.data)
            if i:
                sc.collection.objects.link(c)
            c.matrix_world = Matrix.Translation((-0.205 + 0.165 * i, 0, z)) @ Matrix.Rotation(D(pitch), 4, "X") @ Matrix.Rotation(D(yaw), 4, "Z") @ stand
        grip.matrix_world = Matrix.Translation((0.215, 0, z - 0.02)) @ Matrix.Scale(0.5, 4) @ Matrix.Rotation(D(20), 4, "Z") @ stand
    sc.render.filepath = os.path.join(folder, "clubs.png")
    bpy.ops.render.render(write_still=True)


def main():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    os.makedirs(OUT, exist_ok=True)
    only = arg("only")
    clubs = [(head(), grip()) for name, (head, grip) in CLUBS.items() if not only or name in only.split(",")]
    for head, grip in clubs:
        check(head)
        if "--no-export" not in args:
            for o in (head, grip):
                export(o, os.path.join(OUT, o.name + ".glb"))
    if arg("renders"):
        renders(arg("renders"), clubs)


main()
