"""The longship kit (chapter 2 "The Ascent": the fleet above the cloud),
modelled in Blender (palette low-poly), replacing the grey-box hull that
scripts/scenery/fleet_course.gd draws when these models are missing.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/fleet_props.py -- [--blend] [--only=name,name]
  (or `python3 tools/blender/fleet_props.py -- ...` with the bpy module)

Writes into assets/blender/. A ship is put together from sections so one kit
fits every deck (FleetCourse._ship_model): hull space is x across, y up, +z
to the bow, the deck at y 0. Hull sections are modelled HALF_BEAM (5.5 m)
wide each side and FleetCourse scales them across (x only) to the ship.
  fleet_hull_mid_a / _b  2 m of the hull's straight middle (z -1 to 1): the
        clinker strakes down to the keel, the bulwark with its cap rail and
        knees. They tile end to end; _b has two planks of another tone
        (FleetCourse lays one now and then: a butt joint).
  fleet_hull_bow    the bow: origin where the hull starts to draw in, z 0 to
        BOW_LONG (8 m), the gunwale sweeping up to the stem post.
  fleet_hull_stern  the stern the same way round (z 0 to -STERN_LONG, 6 m),
        its post curled over, the steering oar on the starboard quarter.
  fleet_prow        the dragon's head for the top of the stem post (origin
        its neck joint: PROW_AT in the bow section's frame), facing +z.
  fleet_mast        mast, yard and furled sail; origin the mast's foot on
        the deck, the yard along x. The stays are drawn by FleetCourse (they
        run to the real gunwale).
  fleet_shield_a .. _d   a round shield for the gunwale, 0.9 m across, its
        back at x 0 facing +x (FleetCourse hangs one a metre along the
        straight middle, none where a gangplank comes aboard).
Keep HALF_BEAM, BOW_LONG, STERN_LONG, PROW_AT and the plan curve in step
with fleet_course.gd (beam_at, MODEL_*): the deck is laid by the game.

Nothing may stand higher than the deck (y 0) inside the bulwark's inner
face: greens lie anywhere on the deck. FleetCourse presses the bulwark flat
where a gangplank lands, so nothing above the deck is wider than 0.5 m along
z without a vertex.
Run in a live Blender (the MCP) it builds without exporting, to look at.

Rules (Casey): wood, tar, wool and iron tones; no bright paint, no glow.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece, beam, log  # noqa: E402

rng = hall.rng
rng.seed(52)
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

HALF_BEAM = 5.5
BULWARK = 0.55
BOW_LONG = 8.0      # the taper starts FLAT (2 m) inside the terrace's end, then fleet_course's BOW (6 m)
STERN_LONG = 6.0    # 2 m + STERN (4 m)
DEPTH = 2.8         # keel under the deck amidships
STRAKES = 5
LAP = 0.055
END_B = 0.10
ABOVE = 10          # the profile's bands above the first strake under the deck
BOW_SHEER, STERN_SHEER = 1.5, 1.1
# The stem above the keel's end: (y, how far past the hull's end).
STEM_BOW = [(-1.0, 0.0), (-0.45, 0.14), (0.4, 0.36), (1.4, 0.58), (2.4, 0.74), (3.3, 0.76), (4.0, 0.60), (4.55, 0.30)]
STEM_STERN = [(-1.0, 0.0), (-0.4, 0.14), (0.5, 0.36), (1.4, 0.52), (2.2, 0.56), (2.9, 0.42)]
PROW_AT = (0.0, STEM_BOW[-1][0], BOW_LONG + STEM_BOW[-1][1])


class Aft(Piece):
    """A piece built as if it were a bow, then turned end for end (z -> -z)."""

    def face(self, pts, key, tone, toward=None):
        tw = None if toward is None else (toward[0], toward[1], -toward[2])
        return Piece.face(self, [(x, y, -z) for x, y, z in pts], key, tone, tw)

    def loft(self, rings, mats, caps=True):
        return Piece.loft(self, [[(x, y, -z) for x, y, z in r] for r in rings], mats, caps)


# ------------------------------------------------------------ the hull

def plan(t):
    """Half the beam, t of the way along a drawn-in end (as FleetCourse.beam_at)."""
    return max(HALF_BEAM * (1.0 - min(max(t, 0.0), 1.0) ** 2.0) ** 0.8, END_B)


def depth(b):
    return DEPTH * (0.25 + 0.75 * (b / HALF_BEAM) ** 0.8)


def lerp_list(pairs, y):
    if y <= pairs[0][0]:
        return pairs[0][1]
    for (y0, v0), (y1, v1) in zip(pairs, pairs[1:]):
        if y <= y1:
            return v0 + (v1 - v0) * (y - y0) / (y1 - y0)
    return pairs[-1][1]


def profile(b, top):
    """The starboard section at half-beam b with the gunwale `top` over the
    deck: [(x, y)] from the bulwark's inner foot, up, over the cap rail and
    down the strakes to the keel."""
    lap = LAP * min(1.0, b / 1.2)
    d = depth(b)
    pts = [(b - 0.14, -0.03), (b - 0.14, top - 0.03), (b - 0.20, top - 0.03), (b - 0.20, top + 0.05),
           (b + 0.07, top + 0.05), (b + 0.07, top - 0.02), (b + 0.02, top - 0.02),
           (b + 0.02 + lap, top * 0.45), (b + 0.02, top * 0.45), (b + lap, -0.12), (b - 0.01, -0.11)]

    def at(th):
        return (b * max(math.cos(th), 0.0) ** 0.75, -d * math.sin(th) ** 1.25)

    for j in range(STRAKES):
        th = (math.pi / 2) * ((j + 1) / STRAKES) ** 0.9
        x, y = at(th)
        xa, ya = at(th - 0.03)
        xb, yb = at(min(th + 0.03, math.pi / 2))
        tx, ty = xb - xa, yb - ya
        ln = math.hypot(tx, ty) or 1.0
        pts += [(x - ty / ln * lap, y + tx / ln * lap), (x, y)]
    return [(max(x, 0.02), y) for x, y in pts]


def bands(tones):
    """(key, tone, facing) of the faces between the profile's points."""
    out = [("wood", 2, (-1, 0, 0)), ("wood_dark", 2, (0, -1, 0)), ("wood", 1, (-1, 0, 0)), ("wood", tones[0], (0, 1, 0)),
           ("wood", 1, (1, 0, 0)), ("wood_dark", 2, (0, -1, 0)), ("wood", tones[1], (1, 0.1, 0)), ("wood_dark", 3, (0, -1, 0)),
           ("wood", tones[2], (1, 0.1, 0)), ("wood_dark", 3, (0, -1, 0))]
    for j in range(STRAKES):
        th = (math.pi / 2) * ((j + 0.5) / STRAKES) ** 0.9
        key = "wood" if j == 0 else "wood_dark"
        out.append((key, tones[3 + j], (math.cos(th), -math.sin(th) - 0.05, 0)))
        th = (math.pi / 2) * ((j + 1) / STRAKES) ** 0.9
        out.append(("wood_dark", 3, (-math.sin(th), -math.cos(th) - 0.05, 0)))
    return out


def skin(p, stations, tones_at, only=None):
    """Both sides' planking through `stations` ([[(x, y, z)]] as profile());
    tones_at(i) -> the tones (bands()) of the run from station i to i + 1.
    only: the band numbers to lay (all of them if None)."""
    for i in range(len(stations) - 1):
        bs = bands(tones_at(i))
        for sx in (1, -1):
            for k, (key, tone, tw) in enumerate(bs):
                if only is not None and k not in only:
                    continue
                quad = [stations[i][k], stations[i][k + 1], stations[i + 1][k + 1], stations[i + 1][k]]
                p.face([(sx * x, y, z) for x, y, z in quad], key, tone, (sx * tw[0], tw[1], tw[2]))


# Every plank keeps its tone from stem to stern (cap, two sheer planks, the
# STRAKES under them); a run differs from it in a plank or two, which reads
# as a butt joint and not as patchwork.
PLANKS = [1, 1, 2, 2, 1, 2, 1, 2]


def plank_tones(seed):
    r = __import__("random").Random(seed)
    out = list(PLANKS)
    for k in r.sample(range(1, len(out)), 2):
        out[k] = min(3, out[k] + 1) if out[k] < 2 or k < 4 else out[k] - 1
    return out


def stick(p, a, b, w, h, key, tone, caps=False):
    """A plain four-sided timber from a to b (cheap: 8 triangles)."""
    a, b = Vector(a), Vector(b)
    side, up = hall.frame_of(b - a)
    rings = [[tuple(m + side * u + up * v) for u, v in ((w / 2, h / 2), (w / 2, -h / 2), (-w / 2, -h / 2), (-w / 2, h / 2))] for m in (a, b)]
    return p.loft(rings, [(key, tone)], caps)


def knee(p, b, top, z):
    """A knee inside the bulwark, deck to cap rail, both sides."""
    for sx in (1, -1):
        stick(p, (sx * (b - 0.20), -0.03, z), (sx * (b - 0.19), top - 0.03, z), 0.09, 0.11, "wood_dark", 1)


def hull_mid(name, seed):
    p = Piece(name)
    # Above the deck a vertex every metre (the bulwark is pressed flat where a
    # gangplank lands); the straight planks under it in one run.
    a = list(PLANKS)
    if seed:    # one mended strake, down where the hull is in shade (two in the topsides read as painted squares)
        a[seed] = 3 - a[seed]
    st = [[(x, y, z) for x, y in profile(HALF_BEAM, BULWARK)] for z in (-1.0, 0.0, 1.0)]
    skin(p, st, lambda i: a, only=range(ABOVE))
    skin(p, [st[0], st[2]], lambda i: a, only=range(ABOVE, ABOVE + 2 * STRAKES))
    for z in (-0.5, 0.5):
        knee(p, HALF_BEAM, BULWARK, z)
    d = depth(HALF_BEAM)
    stick(p, (0, -d - 0.08, -1.0), (0, -d - 0.08, 1.0), 0.30, 0.34, "wood_dark", 2)
    return p.finish()


def spar(p, path, sizes, key="wood_dark", tones=(2,)):
    """A timber in the centre plane along `path` [(y, z)], its ridge to the
    outside of the curve; sizes [(width across x, depth)] along it."""
    rings = []
    n = len(path)
    for i, (y, z) in enumerate(path):
        y0, z0 = path[max(i - 1, 0)]
        y1, z1 = path[min(i + 1, n - 1)]
        ty, tz = y1 - y0, z1 - z0
        ln = math.hypot(ty, tz) or 1.0
        ny, nz = -tz / ln, ty / ln      # to the outside: down under the keel, forward up the stem
        w, d = sizes[min(i, len(sizes) - 1)]
        rings.append([(x, y + ny * s, z + nz * s) for x, s in
                      ((-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d * 0.2), (0.0, d / 2), (-w / 2, d * 0.2))])
    return p.loft(rings, [(key, tones[i % len(tones)]) for i in range(n - 1)])


def hull_end(p, long, sheer, stem, seed):
    """A drawn-in end, built as a bow (z 0 to `long`). Returns the stem's path."""
    us = [float(i) for i in range(int(long))] + [long - 0.5, long - 0.15, long]
    stations = []
    for u in us:
        t = u / long
        b = plan(t)
        top = BULWARK + sheer * t ** 2.2
        lean = t ** 5
        stations.append([(x, y, u + lean * (lerp_list(stem, y) - 0.06)) for x, y in profile(b, top)])
    # One butt joint somewhere along the end, in two of its planks.
    other = plank_tones(seed)
    cut = rng.randrange(2, len(us) - 4)
    skin(p, stations, lambda i: other if i >= cut else PLANKS)
    for u in range(1, int(long)):
        t = u / long
        b = plan(t)
        if b > 1.2:
            knee(p, b, BULWARK + sheer * t ** 2.2, float(u))
    # Keel, forefoot and stem in one timber.
    path = [(-depth(plan(u / long)) - 0.08, u) for u in [float(i) for i in range(int(long))] + [long - 0.5]]
    path += [(y, long + dz) for y, dz in stem]
    n = len(path)
    sizes = [(0.30 - 0.10 * max(0.0, (i - n + len(stem)) / len(stem)), 0.36 - 0.08 * max(0.0, (i - n + len(stem)) / len(stem)))
             for i in range(n)]
    spar(p, path, sizes, "wood_dark", (2, 2, 1))
    return path


def hull_bow():
    p = Piece("fleet_hull_bow")
    hull_end(p, BOW_LONG, BOW_SHEER, STEM_BOW, 11)
    # Carved bands round the stem under the head.
    for y in (2.0, 2.9, 3.7):
        dz = lerp_list(STEM_BOW, y)
        beam(p, (0, y - 0.05, BOW_LONG + dz), (0, y + 0.05, BOW_LONG + dz + 0.01), 0.36, 0.44, "wood_dark", 3, rings=2, wobble=0.0)
    return p.finish()


def hull_stern():
    p = Aft("fleet_hull_stern")
    stem = list(STEM_STERN)
    # The post curls over into a spiral, towards the ship.
    cy, cz, r0 = 3.0, -0.05, 0.47
    for k in range(1, 13):
        a = k * 0.5
        r = r0 * (1.0 - k / 14.0)
        stem.append((cy + math.sin(a) * r, cz + math.cos(a) * r))
    us = STERN_LONG
    path_stem = [(y, dz) for y, dz in stem]
    # Planks lean to the post only below the curl.
    hull_end_stem = STEM_STERN
    rng_state = rng.getstate()
    path = hull_end(p, us, STERN_SHEER, hull_end_stem, 23)
    rng.setstate(rng_state)
    # The curl itself, thinning to its tip.
    curl = [(y, us + dz) for y, dz in path_stem[len(STEM_STERN) - 1:]]
    n = len(curl)
    spar(p, curl, [(0.20 - 0.11 * i / n, 0.28 - 0.17 * i / n) for i in range(n)], "wood_dark", (2, 1))
    # The steering oar on the starboard quarter (the ship's right, looking to
    # the bow: -x here, as this piece is turned end for end and not mirrored).
    u = 2.5
    b = plan(u / us)
    top = BULWARK + STERN_SHEER * (u / us) ** 2.2
    sx = -1
    head = (sx * (b + 0.22), top + 0.75, u)
    foot = (sx * (b + 0.30), -2.7, u + 0.55)
    beam(p, head, (sx * (b + 0.27), -0.9, u + 0.28), 0.12, 0.12, "wood", 2, rings=2)
    blade = []
    for k, (w, th) in enumerate(((0.12, 0.10), (0.42, 0.07), (0.50, 0.06), (0.30, 0.05))):
        f = k / 3.0
        cx = head[0] + (foot[0] - head[0]) * (0.48 + 0.52 * f)
        cyy = head[1] + (foot[1] - head[1]) * (0.48 + 0.52 * f)
        czz = head[2] + (foot[2] - head[2]) * (0.48 + 0.52 * f)
        blade.append([(cx - th / 2, cyy, czz - w / 2), (cx + th / 2, cyy, czz - w / 2), (cx + th / 2, cyy, czz + w / 2), (cx - th / 2, cyy, czz + w / 2)])
    p.loft(blade, [("wood", 2), ("wood", 3), ("wood", 2)])
    # Its tiller comes in over the rail, and the withy that holds it to the side.
    beam(p, (head[0], head[1] - 0.12, head[2]), (sx * (b - 1.3), top + 0.45, u + 0.05), 0.08, 0.09, "wood", 1, rings=2)
    beam(p, (sx * (b + 0.02), top - 0.25, u + 0.12), (sx * (b + 0.36), top - 0.25, u + 0.12), 0.16, 0.14, "wood_dark", 2, rings=2)
    return p.finish()


# ------------------------------------------------------------ the head

def ring_xy(cx, cy, z, w, h, n=6, flat_top=0.0):
    """An n-gon across the head at z: w wide, h high, centred (cx, cy)."""
    out = []
    for j in range(n):
        a = math.tau * (j + 0.5) / n
        x, y = math.sin(a) * w / 2, math.cos(a) * h / 2
        out.append((cx + x, cy + y, z))
    return out


def wedge(p, base, tip, key, tone):
    """A little spike: a triangle of `base` points drawn to `tip`."""
    a, b, c = base
    mid = tuple((a[i] + b[i] + c[i]) / 3.0 for i in range(3))
    out = tuple(tip[i] - mid[i] for i in range(3))
    for q in ((a, b, tip), (b, c, tip), (c, a, tip)):
        m = tuple((q[0][i] + q[1][i] + q[2][i]) / 3.0 - mid[i] for i in range(3))
        p.face(list(q), key, tone, tuple(m[i] + out[i] * 0.2 for i in range(3)))
    p.face([a, b, c], key, tone, tuple(-o for o in out))


def prow():
    """The dragon's head: a long skull on a short neck, jaw open, a crest
    down the back of the neck, two swept horns. Faces +z."""
    p = Piece("fleet_prow")
    # Neck: up and forward out of the post's top into the back of the skull.
    neck = [(-0.05, -0.02), (0.22, -0.06), (0.46, 0.00), (0.62, 0.14)]
    spar(p, neck, [(0.20, 0.28), (0.22, 0.32), (0.26, 0.36), (0.26, 0.34)], "wood_dark", (2,))
    # Skull and upper jaw.
    rings = [ring_xy(0, 0.66, 0.02, 0.26, 0.34), ring_xy(0, 0.72, 0.22, 0.40, 0.44), ring_xy(0, 0.76, 0.46, 0.38, 0.36),
             ring_xy(0, 0.76, 0.74, 0.28, 0.22), ring_xy(0, 0.78, 1.02, 0.22, 0.17), ring_xy(0, 0.82, 1.22, 0.16, 0.13),
             ring_xy(0, 0.86, 1.32, 0.07, 0.06)]
    p.loft(rings, [("wood_dark", 2), ("wood_dark", 1), ("wood_dark", 2), ("wood_dark", 1), ("wood_dark", 2), ("wood_dark", 2)])
    # Lower jaw, dropped open.
    jaw = [ring_xy(0, 0.56, 0.30, 0.30, 0.12, 4), ring_xy(0, 0.48, 0.62, 0.24, 0.10, 4), ring_xy(0, 0.42, 0.92, 0.17, 0.08, 4),
           ring_xy(0, 0.41, 1.10, 0.08, 0.05, 4)]
    p.loft(jaw, [("wood_dark", 2), ("wood_dark", 1), ("wood_dark", 2)])
    # The dark of the mouth between them.
    p.face([(-0.10, 0.60, 0.40), (0.10, 0.60, 0.40), (0.07, 0.62, 0.95), (-0.07, 0.62, 0.95)], "dark", 1, (0, -1, 0))
    # Teeth: upper pairs point down, lower pairs up.
    for z, x in ((0.80, 0.105), (0.98, 0.085), (1.16, 0.06)):
        for sx in (1, -1):
            wedge(p, [(sx * x, 0.70, z - 0.035), (sx * x, 0.70, z + 0.035), (sx * (x - 0.05), 0.70, z)], (sx * (x - 0.01), 0.62, z + 0.01), "bone", 3)
    for z, x in ((0.72, 0.09), (0.90, 0.065)):
        for sx in (1, -1):
            wedge(p, [(sx * x, 0.47, z - 0.03), (sx * x, 0.47, z + 0.03), (sx * (x - 0.045), 0.47, z)], (sx * (x - 0.01), 0.54, z), "bone", 3)
    # Eyes under a brow ridge.
    for sx in (1, -1):
        wedge(p, [(sx * 0.185, 0.80, 0.36), (sx * 0.185, 0.80, 0.50), (sx * 0.175, 0.72, 0.43)], (sx * 0.225, 0.775, 0.43), "iron", 0)
        beam(p, (sx * 0.19, 0.86, 0.26), (sx * 0.16, 0.84, 0.58), 0.07, 0.06, "wood_dark", 1, rings=2, wobble=0.0)
        # Horns swept back.
        horn = [ring_xy(sx * 0.13, 0.90, 0.20, 0.10, 0.10, 4), ring_xy(sx * 0.19, 1.02, -0.02, 0.07, 0.07, 4),
                ring_xy(sx * 0.23, 1.20, -0.20, 0.02, 0.02, 4)]
        p.loft(horn, [("bone", 3), ("bone", 2)])
        # Nostril.
        wedge(p, [(sx * 0.06, 0.885, 1.14), (sx * 0.06, 0.885, 1.22), (sx * 0.02, 0.895, 1.18)], (sx * 0.05, 0.93, 1.16), "wood_dark", 1)
    # The crest: fins down the back of the head and neck.
    for (y, z), s in (((0.92, 0.10), 0.20), ((0.80, -0.14), 0.17), ((0.58, -0.22), 0.15), ((0.34, -0.24), 0.12)):
        wedge(p, [(0.035, y - s * 0.35, z + 0.10), (-0.035, y - s * 0.35, z + 0.10), (0.0, y - s * 0.9, z + 0.06)],
              (0.0, y + s * 0.5, z - s * 0.9), "wood_dark", 3)
    return p.finish()


# ------------------------------------------------------------ mast and shields

def mast():
    p = Piece("fleet_mast")
    tall, yard_y, half = 13.0, 10.3, HALF_BEAM + 0.4
    # The mast fish: the block the mast steps in (no wider than the mast's
    # collision post, 0.6 m).
    fish = []
    for y, k in ((0.0, 1.0), (0.22, 1.0), (0.42, 0.72)):
        fish.append([(-0.27 * k, y, -0.30 * k), (0.27 * k, y, -0.30 * k), (0.27 * k, y, 0.30 * k), (-0.27 * k, y, 0.30 * k)])
    p.loft(fish, [("wood_dark", 2), ("wood_dark", 1)])
    log(p, (0, 0.3, 0), tall - 0.3, 0.19, 0.10, "wood", 2, bands=((1.5, 0.12), (yard_y - 0.55, 0.10)), sides=7)
    # The yard, thinner to its ends, slung a touch aslant.
    tilt = 0.0
    for sx in (1, -1):
        beam(p, (0, yard_y, 0.22), (sx * half * 0.55, yard_y + sx * tilt * 0.55, 0.22), 0.17, 0.17, "wood", 1, rings=2, wobble=0.0)
        beam(p, (sx * half * 0.55, yard_y + sx * tilt * 0.55, 0.22), (sx * half, yard_y + sx * tilt, 0.22), 0.15, 0.15, "wood", 1, rings=2, wobble=0.0)
    # The sail furled under it: a roll of wool, pinched in by its ties.
    xs = [-half + 0.5 + i * (2 * half - 1.0) / 16 for i in range(17)]
    rings = []
    for i, x in enumerate(xs):
        tied = i % 4 == 0
        r = (0.17 if tied else rng.uniform(0.26, 0.33)) * (0.75 if i in (0, 16) else 1.0)
        y = yard_y + tilt * x / half - 0.12 - r * 0.9 - (0.0 if tied else rng.uniform(0.02, 0.07))
        rings.append([(x, y + math.cos(math.tau * j / 6) * r, 0.22 + math.sin(math.tau * j / 6) * r * 1.15) for j in range(6)])
    p.loft(rings, [("paint_cream", rng.choice([1, 2, 2])) for _ in range(16)])
    for i in range(0, 17, 4):
        x = xs[i]
        y = yard_y + tilt * x / half
        ring = lambda dx, r: [(x + dx, y - 0.14 + math.cos(math.tau * j / 6) * r, 0.22 + math.sin(math.tau * j / 6) * r) for j in range(6)]  # noqa: E731
        p.loft([ring(-0.05, 0.22), ring(0.05, 0.22)], [("wood_dark", 3)])
    # The parrel that holds the yard to the mast, and the mast's cap.
    beam(p, (0, yard_y - 0.12, -0.12), (0, yard_y - 0.12, 0.34), 0.30, 0.22, "wood_dark", 2, rings=2, wobble=0.0)
    hall.lathe(p, (0, tall - 0.05, 0), [(0.0, 0.10, False), (0.08, 0.14, False), (0.16, 0.12, False), (0.34, 0.0, False)], sides=6,
               key="iron", tone=2)
    return p.finish()


SHIELD_PAINT = {
    "a": [("paint_red", 2), ("paint_cream", 2)] * 4,
    "b": [("paint_blue", 2), ("paint_blue", 2), ("paint_cream", 2), ("paint_cream", 2)] * 2,
    "c": [("paint_cream", 2)] * 7 + [("paint_cream", 3)],
    "d": [("paint_black", 1), ("paint_black", 1), ("paint_red", 3), ("paint_red", 3)] * 2,
}


def shield(letter):
    """Limewood boards, a rawhide rim and an iron boss. Its back lies on the
    plane x 0; the face looks along +x."""
    p = Piece("fleet_shield_" + letter)
    r, th, n = 0.45, 0.05, 8
    turn = rng.uniform(0, math.tau)

    def at(rad, x, j):
        a = turn + math.tau * j / n
        return (x, math.cos(a) * rad, math.sin(a) * rad)

    for j in range(n):
        key, tone = SHIELD_PAINT[letter][j]
        # The painted face: a wedge from the boss out to the rim.
        p.face([at(0.10, th + 0.012, j), at(0.10, th + 0.012, j + 1), at(r - 0.045, th, j + 1), at(r - 0.045, th, j)], key, tone, (1, 0, 0))
        p.face([at(r - 0.045, th, j), at(r - 0.045, th, j + 1), at(r, th - 0.01, j + 1), at(r, th - 0.01, j)], "wood_dark", 2, (1, 0, 0))
        a = turn + math.tau * (j + 0.5) / n
        p.face([at(r, th - 0.01, j), at(r, th - 0.01, j + 1), at(r, 0.0, j + 1), at(r, 0.0, j)], "wood_dark", 3, (0, math.cos(a), math.sin(a)))
        # The boss.
        p.face([at(0.10, th + 0.012, j), at(0.10, th + 0.012, j + 1), (th + 0.10, 0.0, 0.0)], "iron", j % 2, (1, math.cos(a), math.sin(a)))
    # Its bare back shows over the rail from the deck.
    p.face([at(r, 0.0, j) for j in range(n)], "wood", 2, (-1, 0, 0))
    return p.finish()


# ------------------------------------------------------------ build

BUILDERS = {
    "fleet_hull_mid_a": lambda: hull_mid("fleet_hull_mid_a", 0),
    "fleet_hull_mid_b": lambda: hull_mid("fleet_hull_mid_b", 4),
    "fleet_hull_bow": hull_bow,
    "fleet_hull_stern": hull_stern,
    "fleet_prow": prow,
    "fleet_mast": mast,
    "fleet_shield_a": lambda: shield("a"),
    "fleet_shield_b": lambda: shield("b"),
    "fleet_shield_c": lambda: shield("c"),
    "fleet_shield_d": lambda: shield("d"),
}
# Nothing stands under these: no ground plane in their baked shading.
NO_GROUND = ("fleet_hull", "fleet_prow", "fleet_shield")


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
            palette.export(obj, os.path.join(out, n + ".glb"), rays=32, reach=0.6, ground=not n.startswith(NO_GROUND))
    if "--blend" in args:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.path.dirname(__file__), "fleet_props.blend"))
