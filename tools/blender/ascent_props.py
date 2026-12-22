"""Small props for chapter 2 "The Ascent", modelled in Blender (palette
low-poly).

  C:\\games\\Blender\\blender.exe -b -P tools/blender/ascent_props.py -- [--blend] [--only=name,name]
  (or `python3 tools/blender/ascent_props.py -- ...` with the bpy module)

Writes into assets/blender/:
  fleet_cargo_a / _b / _c   cargo for a longship's bow and stern, beyond the
        ends of the hole (FleetCourse._cargo): barrels and a sea chest; a
        coil of rope, crates and a sack; a lashed bundle of oars with a
        barrel and a coil. Origin on the deck, no more than 2.2 x 1.6 m.
  beacon_post     the beacon's stand (Beacon, hole object "beacon"): an iron
        pole on three feet and the fire basket, its floor BEACON_HEIGHT
        (2.75 m) up, 0.2 m across at its foot and 0.55 at its rim, 0.5 m
        deep (Beacon lays its coals and fire in it). Origin its foot.
  wind_horn       the little lur that blows down a wind lane (WindLane): 0.46
        m long, its mouth to -Z (z -0.31, 0.105 m across), its narrow end
        at z 0.15. Origin where it sits on its post.
  wind_vane_top   the spindle and finial of a weather vane (WindLane): the
        pennant's pivot at its origin, the hoist 0.28 m down from there.
Keep the sizes in step with scripts/combat/beacon.gd and scripts/wind_lane.gd.

Rules (Casey): wood, iron, wool and bone tones; no bright paint, no glow.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece  # noqa: E402

rng = hall.rng
rng.seed(64)
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

BEACON_HEIGHT = 2.75


def stick(p, a, b, w, h, key, tone, caps=True):
    a, b = Vector(a), Vector(b)
    side, up = hall.frame_of(b - a)
    rings = [[tuple(m + side * u + up * v) for u, v in ((w / 2, h / 2), (w / 2, -h / 2), (-w / 2, -h / 2), (-w / 2, h / 2))] for m in (a, b)]
    return p.loft(rings, [(key, tone)], caps)


def turned(p, origin, axis, profile, sides=8, bend=None):
    """A lathed piece along `axis` from `origin`: profile [(along, radius,
    (key, tone))], the band from each ring to the next in that ring's swatch.
    bend(along) -> an offset (x, y, z) of that ring, for a curved piece."""
    o, ax = Vector(origin), Vector(axis).normalized()
    side, up = hall.frame_of(ax)
    turn = rng.uniform(0, math.tau)
    rings = []
    for t, r, _ in profile:
        c = o + ax * t + (Vector(bend(t)) if bend else Vector((0, 0, 0)))
        rings.append([tuple(c + (side * math.cos(turn + math.tau * j / sides) + up * math.sin(turn + math.tau * j / sides)) * r) for j in range(sides)])
    return p.loft(rings, [m for _, _, m in profile[:-1]])


def barrel(p, at, axis=(0, 1, 0), s=1.0):
    w, wd, hoop = ("wood", 2), ("wood", 1), ("iron", 2)
    prof = [(0.0, 0.25, hoop), (0.09, 0.285, wd), (0.40, 0.32, w), (0.71, 0.285, hoop), (0.80, 0.25, w)]
    turned(p, at, axis, [(t * s, r * s, m) for t, r, m in prof], sides=7)


def box(p, lo, hi, key, tone, top=None):
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    for pts, tw in (([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], (0, 0, 1)),
                    ([(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0)], (0, 0, -1)),
                    ([(x1, y0, z0), (x1, y0, z1), (x1, y1, z1), (x1, y1, z0)], (1, 0, 0)),
                    ([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], (-1, 0, 0))):
        p.face(pts, key, tone, tw)
    k, t = top or (key, max(0, tone - 1))
    p.face([(x0, y1, z0), (x1, y1, z0), (x1, y1, z1), (x0, y1, z1)], k, t, (0, 1, 0))


def chest(p, at, long=0.95, wide=0.5, tall=0.42):
    """A sea chest: a box with a low arched lid, iron straps and a lock plate."""
    x, y, z = at
    box(p, (x - long / 2, y, z - wide / 2), (x + long / 2, y + tall, z + wide / 2), "wood_dark", 1)
    lid = []
    for xx in (x - long / 2 - 0.02, x + long / 2 + 0.02):
        lid.append([(xx, y + tall, z - wide / 2 - 0.02), (xx, y + tall + 0.10, z - wide * 0.28), (xx, y + tall + 0.14, z),
                    (xx, y + tall + 0.10, z + wide * 0.28), (xx, y + tall, z + wide / 2 + 0.02)])
    p.loft(lid, [("wood_dark", 2)])
    for sx in (-0.3, 0.3):
        box(p, (x + sx * long - 0.035, y, z - wide / 2 - 0.012), (x + sx * long + 0.035, y + tall + 0.02, z + wide / 2 + 0.012), "iron", 2)
    box(p, (x - 0.06, y + tall - 0.16, z + wide / 2), (x + 0.06, y + tall - 0.02, z + wide / 2 + 0.02), "iron", 1)


def coil(p, at, r=0.42, turns=3):
    """A coil of rope: stacked rings, hollow in the middle."""
    hemp, dark = ("bone", 2), ("bone", 3)
    prof = [(0.0, r * 0.55, dark)]
    for k in range(turns):
        y = 0.075 * k
        prof += [(y, r * (1.0 - 0.04 * k), hemp), (y + 0.04, r * (1.05 - 0.04 * k), hemp), (y + 0.075, r * (0.98 - 0.04 * k), dark)]
    top = 0.075 * turns
    prof += [(top, r * 0.6, dark), (top - 0.06, r * 0.55, dark)]
    turned(p, at, (0, 1, 0), prof, sides=7)


def crate(p, at, s=0.6, tone=1):
    x, y, z = at
    box(p, (x - s / 2, y, z - s / 2), (x + s / 2, y + s * 0.85, z + s / 2), "wood", tone + 1)
    for sx in (-1, 1):
        for a in ((sx * (s / 2 - 0.04), y, z - s / 2 - 0.012), (sx * (s / 2 - 0.04), y, z + s / 2 + 0.012)):
            stick(p, a, (a[0], y + s * 0.85, a[2]), 0.07, 0.03, "wood", tone, caps=False)


def cargo_a():
    p = Piece("fleet_cargo_a")
    barrel(p, (-0.55, 0.0, 0.1))
    barrel(p, (0.05, 0.0, -0.3), s=0.9)
    barrel(p, (-0.25, 0.3, 0.75), axis=(1, 0, 0.2), s=0.9)
    chest(p, (0.72, 0.0, 0.35))
    return p.finish()


def cargo_b():
    p = Piece("fleet_cargo_b")
    crate(p, (-0.5, 0.0, -0.1), 0.66)
    crate(p, (0.22, 0.0, -0.2), 0.56, tone=2)
    crate(p, (-0.38, 0.561, -0.12), 0.46)
    coil(p, (0.55, 0.0, 0.55))
    hall.rock(p, (-0.3, 0.16, 0.6), 0.3, 0.22, "sack", 1)
    return p.finish()


def cargo_c():
    p = Piece("fleet_cargo_c")
    # Oars lashed in a bundle on two chocks.
    for z in (-0.7, 0.7):
        stick(p, (-0.3, 0.06, z), (0.3, 0.06, z), 0.12, 0.12, "wood_dark", 2)
    for k, (x, y) in enumerate(((-0.14, 0.17), (0.0, 0.17), (0.14, 0.17), (-0.07, 0.27), (0.07, 0.27))):
        stick(p, (x, y, -1.05), (x, y, 0.75), 0.055, 0.055, "wood", 1 + k % 2, caps=True)
        stick(p, (x, y, 0.75), (x, y, 1.1), 0.11, 0.03, "wood", 2 - k % 2, caps=True)
    for z in (-0.5, 0.45):
        stick(p, (-0.2, 0.2, z), (0.2, 0.2, z), 0.05, 0.2, "bone", 3)
    barrel(p, (0.62, 0.0, -0.45))
    coil(p, (0.66, 0.0, 0.5), r=0.36, turns=2)
    return p.finish()


def beacon_post():
    p = Piece("beacon_post")
    h = BEACON_HEIGHT
    iron, dark = ("iron", 2), ("iron", 3)
    # Three feet, the pole, a collar under the basket.
    for k in range(3):
        a = math.tau * k / 3 + 0.4
        stick(p, (math.cos(a) * 0.42, 0.0, math.sin(a) * 0.42), (0.0, 0.62, 0.0), 0.06, 0.06, "iron", 3)
    turned(p, (0, 0, 0), (0, 1, 0), [(0.3, 0.05, iron), (h - 0.12, 0.04, dark), (h - 0.1, 0.09, iron), (h - 0.02, 0.09, iron), (h, 0.05, iron)], sides=6)
    # The basket: a deep iron bowl, banded at its rim, ribbed outside.
    bowl = [(h, 0.04, dark), (h, 0.2, iron), (h + 0.05, 0.24, iron), (h + 0.44, 0.545, dark), (h + 0.46, 0.585, iron), (h + 0.52, 0.585, iron),
            (h + 0.52, 0.52, ("dark", 1)), (h + 0.1, 0.22, ("dark", 1)), (h + 0.1, 0.02, ("dark", 1))]
    turned(p, (0, 0, 0), (0, 1, 0), bowl, sides=8)
    for k in range(4):
        a = math.tau * k / 4 + 0.2
        c, s = math.cos(a), math.sin(a)
        stick(p, (c * 0.23, h + 0.02, s * 0.23), (c * 0.58, h + 0.47, s * 0.58), 0.05, 0.03, "iron", 1, caps=False)
    return p.finish()


def wind_horn():
    p = Piece("wind_horn")
    bone, pale, iron = ("bone", 2), ("bone", 1), ("iron", 2)
    # From the mouthpiece (z 0.15) to the bell (z -0.31), lifting a little to
    # the mouthpiece like a blown lur.
    bend = lambda t: (0.0, 0.035 * (1.0 - t / 0.46) ** 2, 0.0)  # noqa: E731
    prof = [(0.0, 0.085, ("dark", 1)), (0.0, 0.105, ("gold", 2)), (0.02, 0.107, ("gold", 3)), (0.035, 0.092, pale), (0.10, 0.066, bone),
            (0.19, 0.047, iron), (0.215, 0.047, bone), (0.33, 0.031, pale), (0.44, 0.022, iron), (0.46, 0.026, iron)]
    turned(p, (0, 0, -0.31), (0, 0, 1), prof, sides=7, bend=bend)
    # The dark inside of the bell.
    turned(p, (0, 0, -0.305), (0, 0, 1), [(0.0, 0.088, ("dark", 1)), (0.07, 0.04, ("dark", 1)), (0.075, 0.0, ("dark", 1))], sides=7, bend=bend)
    # The cradle it rests in on its post.
    stick(p, (0, -0.075, -0.06), (0, -0.02, -0.06), 0.03, 0.09, "wood_dark", 2)
    return p.finish()


def wind_vane_top():
    p = Piece("wind_vane_top")
    iron = ("iron", 2)
    turned(p, (0, -0.36, 0), (0, 1, 0), [(0.0, 0.03, iron), (0.03, 0.045, iron), (0.06, 0.016, iron), (0.36, 0.012, iron), (0.40, 0.03, iron),
                                         (0.44, 0.012, iron), (0.52, 0.03, ("gold", 3)), (0.57, 0.03, ("gold", 2)), (0.68, 0.004, iron)], sides=6)
    return p.finish()


BUILDERS = {
    "fleet_cargo_a": cargo_a,
    "fleet_cargo_b": cargo_b,
    "fleet_cargo_c": cargo_c,
    "beacon_post": beacon_post,
    "wind_horn": wind_horn,
    "wind_vane_top": wind_vane_top,
}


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
            palette.export(obj, os.path.join(out, n + ".glb"), rays=32, reach=0.5, ground=n.startswith(("fleet_cargo", "beacon")))
    if "--blend" in args:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.path.dirname(__file__), "ascent_props.blend"))
