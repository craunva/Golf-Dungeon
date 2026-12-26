"""Viking helmets for the bedsheet ghosts (GhostLook.HATS), modelled in Blender.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/helmets.py -- [--only=horned,..] [--renders=<folder>] [--no-export]

Writes assets/player/ghost/hat_<name>.glb:
  horned     a plain riveted iron cap on a leather lining, two cow horns in
             bronze sockets, one with its tip broken off
  spectacle  after the Gjermundbu helmet: ridged iron cap with a spike, the
             "spectacles" round the eyes, a curtain of mail at the back
  jarl       after the Vendel helmets: bronze crest with a beast's head over
             the brow, heavy eyebrows, pressed plates, cheek guards

One helmet fits all four bodies (tools/blender/ghosts.py): the origin is the
body's hat_anchor (top of the head dome, radius 0.11), the front is Blender
-Y. Anything lower than the brow is laid over the widest of the four sheets
(`Fit`), read from the ghost_*.glb files, and nothing covers any body's eyes
(they reach from 0.080 to 0.143 below the anchor, 0.014 to 0.065 to each
side). Below FIT_LOW the sheet sways in the shader, so nothing hangs lower.

One mesh, one material, no texture: smithy.py bakes colour and wear into the
vertices.
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
from smithy import Work, export, smooth  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
GHOSTS = os.path.join(ROOT, "assets", "player", "ghost")
BODIES = ["shroud", "wanderer", "little_one", "drifter"]
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def arg(name, default=None):
    for a in args:
        if a.startswith("--%s=" % name):
            return a.split("=", 1)[1]
    return default


CZ = -0.11            # centre of the head dome, under the anchor
BROW = -0.0735        # lowest a rim may come in front of the eyes
FIT_LOW = -0.20       # GhostAvatar.RIGID_BELOW_TOP 0.24, less a margin

# ---------------------------------------------------------------- the heads

class Fit:
    """The four sheets round the head, in anchor space."""

    def __init__(self):
        self.bodies = []
        for n in BODIES:
            before = set(bpy.data.objects)
            bpy.ops.import_scene.gltf(filepath=os.path.join(GHOSTS, "ghost_%s.glb" % n))
            new = [o for o in bpy.data.objects if o not in before]
            pick = lambda s: next(o for o in new if o.name.split(".")[0] == s)
            body, eyes, anchor = pick("body"), pick("eyes"), pick("hat_anchor")
            top = anchor.matrix_world.translation.copy()
            bm = bmesh.new()
            bm.from_mesh(body.data)
            bm.transform(Matrix.Translation(-top) @ body.matrix_world)
            self.bodies.append(dict(name=n, body=body, eyes=eyes, anchor=anchor, bvh=BVHTree.FromBMesh(bm)))
            bm.free()

    def radius(self, a, z):
        """Widest sheet at height z, looking out along azimuth a (0 = front)."""
        d = Vector((math.sin(a), -math.cos(a), 0))
        best = 0.0
        for b in self.bodies:
            h = b["bvh"].ray_cast(Vector((0, 0, z)) + d, -d)
            if h[0] is not None:
                best = max(best, 1.0 - h[3])
        return best

    def front(self, x, z):
        """The y of the foremost sheet at (x, z)."""
        ys = [b["bvh"].ray_cast(Vector((x, -1, z)), Vector((0, 1, 0)))[0] for b in self.bodies]
        return min(p.y for p in ys if p is not None)


# ---------------------------------------------------------------- the smith's kit

class Helm(Work):
    def __init__(self, name, seed, radius=0.122, peak=0.012, dent=0.0011):
        super().__init__("hat_" + name, seed)
        self.R = radius
        self.peak = peak
        self.dent = dent

    # -- surface of the cap
    def at(self, a, th, off=0.0):
        """Point on the cap at azimuth a and polar angle th, `off` proud of it."""
        k = max(0.0, 1.0 - th / math.radians(74))
        r = self.R + self.peak * k * k + off
        d = Vector((math.sin(th) * math.sin(a), -math.sin(th) * math.cos(a), math.cos(th)))
        n = noise.noise(d * 7.0 + Vector((self.seed, 0, 0)))
        return Vector((0, 0, CZ)) + d * (r + self.dent * 2 * n)

    def normal(self, a, th):
        e = 0.01
        th = max(th, 0.02)
        u = self.at(a + e, th) - self.at(a - e, th)
        v = self.at(a, th + e) - self.at(a, th - e)
        n = u.cross(v)
        n.normalize()
        out = self.at(a, th) - Vector((0, 0, CZ))
        return n if n.dot(out) > 0 else -n

    def th_at(self, z):
        """Polar angle of the cap at height z."""
        return math.acos(max(-1.0, min(1.0, (z - CZ) / self.R)))

    # -- parts
    def cap(self, th_max, key, seg=20, rings=6, plates=4):
        """The dome, closed by a lining lip under the rim; each quarter plate
        a tone of its own."""
        tones = [self.rng.uniform(-0.10, 0.10) for _ in range(plates)]
        top = self.v(self.at(0, 0))
        prev = None
        fs = []
        for k in range(1, rings + 1):
            th = th_max * k / rings
            ring = []
            for i in range(seg):
                a = 2 * math.pi * i / seg
                wob = 0.0 if k == rings else self.rng.uniform(-0.03, 0.03)
                ring.append(self.v(self.at(a + wob, th + wob * 0.5)))
            for i in range(seg):
                j = (i + 1) % seg
                t = tones[int(i * plates / seg)] + self.rng.uniform(-0.035, 0.035)
                if prev is None:
                    fs.append(self.face([top, ring[i], ring[j]], key, t))
                else:
                    fs.append(self.face([prev[i], ring[i], ring[j], prev[j]], key, t))
            prev = ring
        inner = [self.v(Vector((p.co.x * 0.9, p.co.y * 0.9, p.co.z - 0.001))) for p in prev]
        mid = self.v(Vector((0, 0, CZ + 0.05)))
        for i in range(seg):
            j = (i + 1) % seg
            fs.append(self.face([prev[i], inner[i], inner[j], prev[j]], "leather"))
            fs.append(self.face([inner[i], mid, inner[j]], "dark"))
        self.orient(fs)

    def on_cap(self, pts, off=0.0):
        return [(self.at(a, th, off), self.normal(a, th)) for a, th in pts]

D = math.radians


def arc(a, th0, th1, n):
    return [(a, th0 + (th1 - th0) * i / (n - 1)) for i in range(n)]


def over_top(h, th_front, th_back, n, a=0.0):
    """Path over the crown from the front rim to the back rim."""
    out = []
    for i in range(n):
        t = -th_front + (th_front + th_back) * i / (n - 1)
        out.append((a if t < 0 else a + math.pi, abs(t)))
    return out


def brow_band(h, z, width, height, key, seg=24, tone=0.0):
    th = h.th_at(z)
    path = [(h.at(2 * math.pi * i / seg, th, 0.0), Vector((math.sin(2 * math.pi * i / seg), -math.cos(2 * math.pi * i / seg), 0.12)).normalized())
            for i in range(seg)]
    h.strip(path, width, height, key, closed=True, sink=0.004, tone=tone, wander=0.03)
    return path


# ---------------------------------------------------------------- the helmets

def horned(fit):
    h = Helm("horned", 3, radius=0.123, peak=0.016)
    rim = h.th_at(BROW + 0.002)
    h.cap(rim, "iron")
    # lining: a roll of leather showing under the iron
    seg = 22
    roll = []
    for i in range(seg):
        a = 2 * math.pi * i / seg
        r = max(0.1205, fit.radius(a, BROW - 0.001) + 0.0015)
        roll.append((Vector((math.sin(a) * r, -math.cos(a) * r, BROW + 0.004)), Vector((math.sin(a), -math.cos(a), -0.35)).normalized()))
    h.strip(roll, 0.010, 0.0035, "leather", closed=True, sink=0.006, wander=0.12)
    # frame: front to back and side to side, then the brow band over the ends
    h.strip(h.on_cap(over_top(h, rim * 0.95, rim * 0.95, 13)), 0.025, 0.0032, "iron_dark", tone=0.05, wander=0.05)
    for s in (1, -1):
        h.strip(h.on_cap(arc(s * math.pi / 2, D(9), rim * 0.95, 6)), 0.023, 0.0030, "iron_dark", tone=0.03, wander=0.05)
    band = brow_band(h, BROW + 0.017, 0.023, 0.0050, "iron_dark", tone=0.12)
    # a round boss where the bands cross
    top = h.at(0, 0, 0.002)
    for r, z in ((0.021, 0.003),):
        ring = [h.v(top + Vector((math.cos(k * math.pi / 5) * r, math.sin(k * math.pi / 5) * r, -0.003))) for k in range(10)]
        ring2 = [h.v(top + Vector((math.cos(k * math.pi / 5) * r * 0.72, math.sin(k * math.pi / 5) * r * 0.72, z))) for k in range(10)]
        tip = h.v(top + Vector((0, 0, z + 0.005)))
        fs = []
        for k in range(10):
            j = (k + 1) % 10
            fs.append(h.face([ring[k], ring[j], ring2[j], ring2[k]], "bronze"))
            fs.append(h.face([ring2[k], ring2[j], tip], "bronze"))
        for f in fs:
            f.normal_update()
            if f.normal.z < 0:
                f.normal_flip()
    # rivets, by hand: not quite evenly spaced
    for i in range(12):
        a = 2 * math.pi * (i + 0.5) / 12 + h.rng.uniform(-0.04, 0.04)
        if abs(abs(math.remainder(a, 2 * math.pi)) - math.pi / 2) < 0.2:
            continue
        th = h.th_at(BROW + 0.017)
        n = Vector((math.sin(a), -math.cos(a), 0.12)).normalized()
        h.rivet(h.at(a, th) + n * 0.0045, n, key="bronze")
    for a, th in over_top(h, D(56), D(56), 7):
        if th > D(12):
            h.rivet(h.at(a, th, 0.003), h.normal(a, th), r=0.0038, key="iron", tone=0.15)
    # nasal: a short bar between the eyes
    nasal(h, fit, "iron_dark", -0.122, 0.0095, 0.012)
    # horns: out of the sides, a little forward, then up and in
    for s in (1, -1):
        broken = s < 0
        base = h.at(s * D(88), D(60), -0.004)
        pts, rad = [], []
        n = 11
        length = 0.215 if not broken else 0.170
        p = base.copy()
        for i in range(n):
            t = i / (n - 1.0) * (1.0 if not broken else 0.80)
            pts.append(p.copy())
            rad.append(0.0265 * (1 - t) ** 0.72 + 0.0030)
            ang = D(8) + D(94) * smooth(t * 1.08) + (D(5) if broken else 0)   # out, then up
            fwd = -0.30 * math.sin(math.pi * min(1.0, t * 1.1)) + 0.10 * t
            d = Vector((s * math.cos(ang), fwd, math.sin(ang))).normalized()
            p = p + d * length / (n - 1)
        keys = ["horn"] * (n - 1)
        tones = []
        for i in range(n - 1):
            t = i / (n - 1.0) * (1.0 if not broken else 0.80)
            tones.append(0.02 - 0.20 * smooth((t - 0.35) / 0.4) + (0.05 if i % 2 else -0.04))   # growth rings
            if t > 0.79:
                keys[i] = "horn_tip"
        h.tube(pts, rad, "horn", sides=9, keys=keys, tones=tones, flat_end=broken)
        # bronze socket: a flared collar with a rim at each end
        t0 = (pts[1] - pts[0]).normalized()
        c = [base + t0 * x for x in (0.002, 0.010, 0.014, 0.027, 0.031, 0.037)]
        h.tube(c, [0.0385, 0.0350, 0.0300, 0.0285, 0.0310, 0.0290], "bronze", sides=10, flat_end=True,
               tones=[0.1, 0.0, -0.12, 0.08, 0.1])
        for k in range(5):
            ang = 2 * math.pi * k / 5 + 0.4
            u = t0.orthogonal().normalized()
            w = t0.cross(u)
            d = (u * math.cos(ang) + w * math.sin(ang))
            h.rivet(base + t0 * 0.007 + d * 0.0355, (d + t0 * 0.4).normalized(), r=0.0034, h=0.0028, key="iron", tone=0.2)
    return h.finish()


def nasal(h, fit, key, z_low, half_top, spread, rivet=True):
    """A nose guard from the brow band down, just in front of every sheet."""
    path = []
    n = 6
    z0 = BROW + 0.026
    for i in range(n):
        z = z0 + (z_low - z0) * i / (n - 1.0)
        y = min(fit.front(0.0, z), fit.front(0.008, z), fit.front(-0.008, z)) - 0.004
        y = min(y, h.at(0, h.th_at(max(z, BROW))).y - 0.004)
        path.append((Vector((0, y, z)), Vector((0, -1, 0.10)).normalized()))
    h.strip(path, half_top * 2, 0.0045, key, sink=0.002, bevel=0.55, tone=0.1,
            taper=lambda t: 1.0 - 0.18 * math.sin(math.pi * t) + 0.10 * t)
    if rivet:
        p, nn = path[1]
        h.rivet(p + nn * 0.004, nn, key="bronze")


def spectacle(fit):
    h = Helm("spectacle", 8, radius=0.121, peak=0.010, dent=0.0013)
    rim = h.th_at(BROW + 0.002)
    h.cap(rim, "iron", seg=20)
    band = brow_band(h, BROW + 0.013, 0.021, 0.0045, "iron_dark", tone=0.08)
    # ridged bands front to back and ear to ear
    for a in (0.0, math.pi / 2):
        path = h.on_cap(over_top(h, rim * 0.93, rim * 0.93, 13, a))
        h.strip(path, 0.024, 0.0022, "iron_dark", wander=0.05)
        h.strip([(p + n * 0.002, n) for p, n in path], 0.009, 0.0042, "iron", bevel=0.35, tone=0.10)
    # the spike
    top = h.at(0, 0, 0.0)
    h.tube([top + Vector((0, 0, z)) for z in (-0.002, 0.007, 0.010, 0.020, 0.034)],
           [0.019, 0.016, 0.0095, 0.0075, 0.0025], "iron_dark", sides=8, tones=[0.0, 0.1, 0.05, 0.12])
    for a4 in range(4):
        for th in (D(30), D(50)):
            for off in (-1, 1):
                a = a4 * math.pi / 2 + off * 0.0095 / (h.R * math.sin(th))
                h.rivet(h.at(a, th, 0.0015), h.normal(a, th), r=0.0027, h=0.0026, tone=0.2)
    # the spectacles: one ring round each eye, joined over the nose
    ex, ez = 0.0405, -0.1105
    face_y = lambda x, z: min(fit.front(x, max(z, FIT_LOW)), h.at(math.asin(max(-0.9, min(0.9, x / 0.125))), rim).y + 0.002) - 0.0035
    seg = 18
    for s in (1, -1):
        rows = []
        for i in range(seg):
            t = 2 * math.pi * i / seg
            c, sn = math.cos(t), math.sin(t)
            corner = max(0.0, c * -sn * 2.0) ** 2                                   # drawn out to a point at the cheek
            temple = max(0.0, c * sn * 2.0) ** 2                                    # and filled in up to the brow band
            wide = 0.0105 + 0.0060 * max(0.0, sn) + 0.0100 * corner + 0.0120 * temple
            row = []
            for k, (rad, lift) in enumerate(((0.0, -0.002), (0.0012, 0.0045), (wide * 0.55, 0.0070), (wide, 0.0035), (wide + 0.0008, -0.002))):
                x = s * (ex + c * (0.0295 + rad))
                z = ez + sn * (0.0345 + rad)
                row.append(h.v(Vector((x, face_y(x, z) - lift, z))))
            rows.append(row)
        fs = []
        for i in range(seg):
            a, b = rows[i], rows[(i + 1) % seg]
            for k in range(4):
                up = math.sin(2 * math.pi * (i + 0.5) / seg)
                key = "bronze" if k == 1 and up > 0.25 else "iron_dark"                  # inlaid brows
                fs.append(h.face([a[k], a[k + 1], b[k + 1], b[k]], key, (0.10, 0.16 if key == "iron_dark" else 0.10 * (-1) ** i, 0.04, -0.05)[k]))
            fs.append(h.face([a[4], a[0], b[0], b[4]], "dark"))
        h.orient(fs)
    nasal(h, fit, "iron_dark", -0.150, 0.0100, 0.0)
    # mail from ear to ear round the back, shorter towards the ears
    a0, a1 = D(60), D(300)

    def hang(u, v):
        a = a0 + (a1 - a0) * u
        z = BROW + 0.004 - (0.090 - 0.022 * abs(2.0 * u - 1) ** 3) * v
        rr = max(fit.radius(a + e, z) for e in (-0.08, 0.0, 0.08)) + 0.0055
        rr = max(rr, 0.1225) + 0.0030 * math.cos(u * 47) * v      # soft folds
        return Vector((math.sin(a) * rr, -math.cos(a) * rr, z)), Vector((math.sin(a), -math.cos(a), 0.3)).normalized()

    h.mail(hang, 30, 8)
    return h.finish()


def jarl(fit):
    h = Helm("jarl", 14, radius=0.121, peak=0.006, dent=0.0008)
    rim = h.th_at(BROW + 0.002)
    h.cap(rim, "iron_dark", seg=20)
    brow_band(h, BROW + 0.014, 0.022, 0.0045, "bronze")
    # pressed bronze plates between the ribs, each with a raised border
    for q in range(4):
        for lane, (tha, thb, half) in enumerate(((D(30), D(56), 0.52),)):
            mid = math.pi / 4 + q * math.pi / 2
            corners = []
            for a, th in ((mid - half * 0.98, thb), (mid + half * 0.98, thb), (mid + half * 0.80, tha), (mid - half * 0.80, tha)):
                corners.append((a, th))
            loop = []
            for i in range(4):
                (aa, ta), (ab, tb) = corners[i], corners[(i + 1) % 4]
                for k in range(3):
                    loop.append((aa + (ab - aa) * k / 3, ta + (tb - ta) * k / 3))
            h.strip(h.on_cap(loop), 0.0062, 0.0024, "bronze", closed=True, tone=-0.02)
            # inside, a knot: two serpents crossing
            for s in (1, -1):
                wave = [(mid + half * 0.74 * (t * 2 - 1), (tha + thb) / 2 + s * D(8.0) * math.sin(t * math.pi * 3)) for t in [i / 9.0 for i in range(10)]]
                h.strip(h.on_cap(wave), 0.0052, 0.0022 + 0.0008 * (s > 0), "bronze", tone=0.05 * s, bevel=0.5)
    for s in (1, -1):
        h.strip(h.on_cap(arc(s * math.pi / 2, D(10), rim * 0.94, 6)), 0.017, 0.0032, "bronze", tone=-0.05, wander=0.04)
        for th in (D(24), D(40), D(56)):
            h.rivet(h.at(s * math.pi / 2, th, 0.003), h.normal(s * math.pi / 2, th), r=0.0036, key="iron")
    # the crest: a heavy ridge from brow to nape, humped, beaded along its back
    path = over_top(h, rim * 0.98, rim * 0.98, 17)
    pts = [h.at(a, th, 0.0) for a, th in path]
    nrm = [h.normal(a, th) for a, th in path]
    rows, fs = [], []
    side = Vector((1, 0, 0))
    for i, (p, n) in enumerate(zip(pts, nrm)):
        t = i / (len(pts) - 1.0)
        up = 0.010 + 0.014 * math.sin(math.pi * t) ** 0.7
        w = 0.0115 + 0.002 * math.sin(math.pi * t)
        rows.append([h.v(p + side * -w - n * 0.003), h.v(p + side * -w * 0.82 + n * up * 0.55), h.v(p + side * -w * 0.32 + n * up),
                     h.v(p + side * w * 0.32 + n * up), h.v(p + side * w * 0.82 + n * up * 0.55), h.v(p + side * w - n * 0.003)])
    for i in range(len(rows) - 1):
        for k in range(6):
            tone = 0.10 if i % 2 else -0.06
            fs.append(h.face([rows[i][k], rows[i][(k + 1) % 6], rows[i + 1][(k + 1) % 6], rows[i + 1][k]], "bronze", tone if k in (1, 2, 3) else -0.05))
    fs.append(h.face(rows[0], "bronze"))
    fs.append(h.face(rows[-1][::-1], "bronze"))
    h.orient(fs)
    # the beast: snout over the brow, jaw, ears, garnet-dark eyes
    p0, n0 = pts[0], nrm[0]
    y0 = p0.y - 0.004
    z0 = BROW + 0.030
    h.tube([Vector((0, y0 + 0.012, z0 + 0.012)), Vector((0, y0 - 0.004, z0 + 0.009)), Vector((0, y0 - 0.013, z0 + 0.001)),
            Vector((0, y0 - 0.019, z0 - 0.009)), Vector((0, y0 - 0.020, z0 - 0.016))],
           [0.0150, 0.0155, 0.0130, 0.0095, 0.0080], "bronze", sides=8, flat_end=True, tones=[0.0, 0.08, 0.10, 0.04])
    for s in (1, -1):
        d = Vector((s * 0.75, -0.62, 0.35)).normalized()
        h.rivet(Vector((s * 0.0105, y0 - 0.0105, z0 + 0.0065)), d, r=0.0038, h=0.0030, key="dark", tone=0.0)
        h.tube([Vector((s * 0.009, y0 + 0.002, z0 + 0.018)), Vector((s * 0.013, y0 + 0.006, z0 + 0.029)), Vector((s * 0.0135, y0 + 0.013, z0 + 0.038))],
               [0.0058, 0.0042, 0.0014], "bronze", sides=5)
        h.rivet(Vector((s * 0.0042, y0 - 0.0245, z0 - 0.0145)), Vector((s * 0.4, -1, 0)).normalized(), r=0.0018, h=0.0008, key="dark")
    # eyebrows: thick at the nose, swept out and ending in a curl
    for s in (1, -1):
        ps = []
        for i in range(8):
            t = i / 7.0
            x = s * (0.010 + 0.074 * t)
            z = BROW + 0.010 + 0.015 * math.sin(math.pi * min(1.0, t * 1.15)) - 0.004 * t
            a = math.asin(x / 0.1235)
            r = max(h.R * math.sin(h.th_at(z)), 0.114) + 0.0045
            ps.append((Vector((math.sin(a) * r, -math.cos(a) * r, z)), Vector((math.sin(a), -math.cos(a), 0.15)).normalized()))
        h.strip(ps, 0.0125, 0.0072, "bronze", bevel=0.45, tone=0.10, sink=0.004, taper=lambda t: 1.1 - 0.45 * t)
        p, n = ps[-1]
        h.rivet(p + n * 0.003, n, r=0.0068, h=0.0062, key="bronze", tone=0.05)
    nasal(h, fit, "bronze", -0.128, 0.0098, 0.0, rivet=False)
    # cheek guards and a neck guard of iron splints
    for s in (1, -1):
        for_plate(h, fit, s)
    for k in range(5):
        a = math.pi + (k - 2) * D(23)
        grid = []
        for r in range(4):
            z = BROW + 0.004 - 0.082 * r / 3.0
            row = []
            for c in range(3):
                aa = a + (c - 1) * D(10.2) * (1.0 - 0.06 * r)
                rr = max(fit.radius(aa + e, z) for e in (-0.1, 0.0, 0.1)) + 0.006
                rr = max(rr, 0.1235) + (0.0025 if c == 1 else 0.0)
                zz = z - (0.006 if r == 3 and c == 1 else 0.0)
                row.append((Vector((math.sin(aa) * rr, -math.cos(aa) * rr, zz)), Vector((math.sin(aa), -math.cos(aa), 0.2)).normalized()))
            grid.append(row)
        t = h.rng.uniform(-0.06, 0.1)
        h.sheet(grid, 0.003, "iron", tone=lambda r, c: t + h.rng.uniform(-0.03, 0.03))
        p, n = grid[1][1]
        h.rivet(p + n * 0.001, n, key="bronze")
    return h.finish()


def for_plate(h, fit, s):
    """A cheek guard: a leaf-shaped iron plate with a bronze border, hung
    beside the eyes (none reaches in front of them)."""
    # half width (radians) and middle azimuth by depth
    grid, border_l, border_r = [], [], []
    n = 6
    for r in range(n):
        t = r / (n - 1.0)
        z = BROW + 0.003 - 0.094 * t
        half = D(17.5) * (1.0 - 0.12 * t) * (1.0 - 0.78 * smooth((t - 0.55) / 0.45))
        mid = D(66) - D(7) * t                      # swings forward towards the chin
        row = []
        for c in range(4):
            a = s * (mid + half * (c / 1.5 - 1.0))
            rr = max(fit.radius(a + e, z) for e in (-0.12, 0.0, 0.12)) + 0.0065
            rr = max(rr, 0.1235)
            row.append((Vector((math.sin(a) * rr, -math.cos(a) * rr, z)), Vector((math.sin(a), -math.cos(a), 0.3)).normalized()))
        grid.append(row)
    h.sheet(grid, 0.0032, "iron")
    edge = [row[0] for row in grid] + [row[-1] for row in grid[::-1]]
    h.strip([(p + n * 0.0002, n) for p, n in edge], 0.0070, 0.0026, "bronze", sink=0.004)
    p, nn = grid[2][1]
    q, _ = grid[2][2]
    h.rivet((p + q) / 2, nn, r=0.0085, h=0.0065, key="bronze")
    p, nn = grid[0][1]
    q, _ = grid[0][2]
    h.rivet((p + q) / 2 + nn * 0.001, nn, key="bronze")


HELMETS = {"horned": horned, "spectacle": spectacle, "jarl": jarl}


# ---------------------------------------------------------------- checks, export, renders

def check(o, fit):
    """Nothing in front of an eye, nothing under the cloth where it shows."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    hat = BVHTree.FromBMesh(bm)
    bm.free()
    for b in fit.bodies:
        top = b["anchor"].matrix_world.translation
        hidden = 0
        total = 0
        me = b["eyes"].data
        for p in me.polygons:
            c = b["eyes"].matrix_world @ p.center - top
            total += 1
            if hat.ray_cast(c + Vector((0, -0.001, 0)), Vector((0, -1, 0)))[0] is not None:
                hidden += 1
        poke = 0
        for v in b["body"].data.vertices:
            p = b["body"].matrix_world @ v.co - top
            if p.z > BROW + 0.004:
                d = (p - Vector((0, 0, CZ))).normalized()
                if hat.ray_cast(p + d * 0.0005, d)[0] is None:
                    poke += 1
        print("  %s on %s: %d of %d eye faces covered, %d sheet points through the cap" % (o.name, b["name"], hidden, total, poke))


def renders(folder, hats, fit):
    os.makedirs(folder, exist_ok=True)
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
    bg.inputs["Color"].default_value = (0.22, 0.24, 0.30, 1)
    bg.inputs["Strength"].default_value = 0.9
    sc.world = w
    ld = bpy.data.lights.new("sun", "SUN")
    ld.energy = 2.6
    sun = bpy.data.objects.new("sun", ld)
    sun.rotation_euler = (D(48), D(-14), D(-32))
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 1.95
    for o in hats:
        o.hide_render = True
    for b in fit.bodies:
        for k in ("body", "eyes"):
            b[k].hide_render = True
    for o in hats:
        made = []
        # four bodies from the front (top row), the little one turned round (bottom)
        spots = [(b, 0) for b in fit.bodies] + [(fit.bodies[2], 45), (fit.bodies[2], 90), (fit.bodies[2], 180), (fit.bodies[1], 215)]
        for i, (b, turn) in enumerate(spots):
            top = b["anchor"].matrix_world.translation
            at = Matrix.Translation((-0.72 + 0.48 * (i % 4), 0, 0.28 - 0.62 * (i // 4))) @ Matrix.Rotation(D(turn), 4, "Z") @ Matrix.Translation(-top)
            for src in (b["body"], b["eyes"]):
                c = bpy.data.objects.new("c", src.data)
                sc.collection.objects.link(c)
                c.matrix_world = at @ src.matrix_world
                made.append(c)
            c = bpy.data.objects.new("c", o.data)
            sc.collection.objects.link(c)
            c.matrix_world = at @ Matrix.Translation(top)
            made.append(c)
            if i < 4:
                for m in made[-3:]:
                    m.location.y += 3.0      # the back row stands behind the front one
        cam.location = (0, -6, 0)
        cam.rotation_euler = (D(90), 0, 0)
        sc.render.filepath = os.path.join(folder, o.name + ".png")
        bpy.ops.render.render(write_still=True)
        for c in made:
            bpy.data.objects.remove(c, do_unlink=True)


def main():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    fit = Fit()
    for b in fit.bodies:
        for m in b["body"].data.materials:
            m.use_backface_culling = False
    only = arg("only")
    hats = [make(fit) for name, make in HELMETS.items() if not only or name in only.split(",")]
    for o in hats:
        check(o, fit)
        if "--no-export" not in args:
            export(o, os.path.join(GHOSTS, o.name + ".glb"))
    if arg("renders"):
        renders(arg("renders"), hats, fit)


main()
