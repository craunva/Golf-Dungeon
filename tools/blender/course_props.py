"""The back-nine course kit (chapter 1's valley), modelled in Blender
(palette low-poly), replacing the grey-box boxes in scripts/scenery/course.gd.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/course_props.py -- [--blend] [--only=name,name]
  (or `python3 tools/blender/course_props.py -- ...` with the bpy module)

Writes into assets/blender/, each in its own frame (Godot coordinates, front
-Z, origin where course.gd places it):
  course_door            a mound doorway: two standing jambs, a capstone
        lintel, a sill and the dark way in. Origin: middle of the sill at
        ground, the opening 1.8 m wide and 2.1 m high.
  course_slab_a / _b     an upright passage slab, 1 m tall (course.gd scales
        it to the cut's height), 0.4 m thick, 1.15 m along z.
  course_loop_door       the loop mound's single doorway (2.6 m wide, 2.0 m
        high), open behind (the hole runs on inside).
  course_wall_a / _b     a 1.65 m run of the boss chamber's dry-stone wall,
        big rough blocks, 1.6 m high (course.gd scales the height).
  course_wall_low        the same run tumbled, 0.7 m.
  course_jetty           the 8 x 20 m jetty: deck boards on bearers, piles,
        the carved gate at +z and the beacon basket.
  course_bridge_flat / _arch   the timber under a hole's bridge deck over
        the stream (hole object "bridge"): side beams that hide the deck's
        edge, cross beams, trestles down into the water, dry-stone
        abutments at the ends, a railing outside the deck. The deck runs
        along z, 10 m (-5 to 5), 1.5 m wide (HoleBuilder scales both); its
        felt top is at y 0 (the arch's rises 0.32 m mid-span, as a sine).
        The arch's +x railing is broken mid-span (hole 12's gap in the rail).
Run in a live Blender (the MCP) it builds without exporting, to look at.

Barrow rules (Casey, 2026-12-14): subtle, stone, earth, wood and moss tones,
no bright paint or glow. Nothing is a plain box.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece, beam, log, lathe, rock  # noqa: E402

rng = hall.rng
rng.seed(23)
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


# ------------------------------------------------------------ helpers

def block(p, centre, size, tone, key="stone", rough=0.05, taper=0.08, moss=False, yaw=0.0):
    """A rough dressed block: a chamfered outline lofted bottom -> top, each
    corner knocked off by a different amount, the top a little smaller, the
    faces off true. centre is the middle of its foot (Godot)."""
    cx, cy, cz = centre
    w, h, d = size
    c = min(w, d) * 0.18
    base = [(w / 2 - c, d / 2), (w / 2, d / 2 - c), (w / 2, -d / 2 + c), (w / 2 - c, -d / 2),
            (-w / 2 + c, -d / 2), (-w / 2, -d / 2 + c), (-w / 2, d / 2 - c), (-w / 2 + c, d / 2)]
    jit = [(rng.uniform(-rough, rough) * w, rng.uniform(-rough, rough) * d) for _ in base]
    ca, sa = math.cos(yaw), math.sin(yaw)
    rings = []
    levels = [(0.0, 1.0), (h * rng.uniform(0.45, 0.6), 1.0 + rng.uniform(-0.03, 0.04)), (h * rng.uniform(0.92, 1.02), 1.0 - taper)]
    for y, k in levels:
        ring = []
        for (u, v), (ju, jv) in zip(base, jit):
            uu = (u + ju) * k + rng.uniform(-0.012, 0.012)
            vv = (v + jv) * k + rng.uniform(-0.012, 0.012)
            ring.append((cx + uu * ca + vv * sa, cy + y + rng.uniform(-0.015, 0.015), cz - uu * sa + vv * ca))
        rings.append(ring)
    top = ("moss", rng.choice([1, 2])) if moss else (key, max(0, tone - 1))
    mats = [(key, tone), (key, tone), top]
    return p.loft(rings, mats)


def dark_way(p, w, h, z):
    """The dark opening behind a doorway: a near-black back face at depth z,
    with dark reveals so nothing shows through the sides."""
    p.face([(-w / 2, 0, z), (w / 2, 0, z), (w / 2, h, z), (-w / 2, h, z)], "dark", 1, (0, 0, -1))
    for s in (-1, 1):
        p.face([(s * w / 2, 0, z), (s * w / 2, 0, 0.0), (s * w / 2, h, 0.0), (s * w / 2, h, z)], "dark", 2, (-s, 0, 0))
    p.face([(-w / 2, h, z), (w / 2, h, z), (w / 2, h, 0.0), (-w / 2, h, 0.0)], "dark", 2, (0, -1, 0))


# ------------------------------------------------------------ the mounds

def course_door():
    p = Piece("course_door")
    # Jambs: tall standing stones, a little leaning in.
    for s in (-1, 1):
        block(p, (s * 1.3, -0.05, 0.0), (0.72, 2.55, 0.85), rng.choice([1, 2]), yaw=rng.uniform(-0.06, 0.06))
    # Capstone lintel, heavy and uneven.
    block(p, (0.0, 2.45, 0.02), (3.7, 0.62, 1.05), 1, moss=True, rough=0.07, taper=0.12)
    # Sill and a couple of packing stones at the jambs' feet.
    block(p, (0.0, -0.08, -0.25), (2.0, 0.16, 0.6), 2, rough=0.04, taper=0.03)
    for s in (-1, 1):
        rock(p, (s * 1.85, 0.0, -0.35), 0.28, 0.25, "stone", 2)
    dark_way(p, 1.88, 2.45, 0.2)
    return p.finish()


def course_slab(name, lean):
    p = Piece(name)
    block(p, (0.0, -0.05, 0.0), (0.4, 1.05, 1.1), rng.choice([1, 2]), rough=0.08, taper=0.15,
          moss=True, yaw=lean)
    return p.finish()


def course_loop_door():
    """The doorway into the small mound a hole goes into and back out of
    (Casey, 2026-12-15: one door, no middle post, not too wide): two jambs
    and one capstone, 2.6 m wide (a 2 m hole lane and its rails), 2.0 m
    high, open behind."""
    p = Piece("course_loop_door")
    half = 1.3
    for s in (-1, 1):
        block(p, (s * (half + 0.25), -0.05, 0.0), (0.75, 2.4, 0.9), rng.choice([1, 2]), yaw=rng.uniform(-0.05, 0.05))
    block(p, (0.0, 2.25, 0.02), (4.1, 0.65, 1.1), 1, moss=True, rough=0.05, taper=0.08)
    return p.finish()


# ------------------------------------------------------------ the chamber

def course_wall(name, height, tumbled=False):
    """A 1.65 m run of dry-stone wall (x along, 0.9 thick): big rough blocks
    in two or three courses, the top course mossy. Runs butt end to end."""
    p = Piece(name)
    y = 0.0
    courses = 1 if tumbled else 2
    for i in range(courses):
        hh = height / courses * rng.uniform(0.9, 1.05)
        x = -0.825 + rng.uniform(-0.05, 0.05)
        while x < 0.8:
            ln = min(rng.uniform(0.5, 0.95), 0.86 - x)
            if ln < 0.2:
                break
            block(p, (x + ln / 2, y, rng.uniform(-0.04, 0.04)), (ln - 0.03, hh - 0.02, 0.88 - 0.06 * i),
                  rng.choice([1, 1, 2, 2, 3]), rough=0.06, taper=0.06, moss=(i == courses - 1 and rng.random() < 0.5))
            x += ln
        y += hh
    if tumbled:
        for _ in range(2):
            rock(p, (rng.uniform(-0.6, 0.6), 0.0, rng.choice([-0.75, 0.75])), rng.uniform(0.2, 0.32), 0.25, "stone", 2)
    return p.finish()


# ------------------------------------------------------------ the jetty

def course_jetty():
    """8 x 20 m. Deck top at y 0. The gate stands at +z (the land end) and the
    beacon near -z (the sea end), as
    course.gd's _jetty."""
    p = Piece("course_jetty")
    hw, hl = 4.0, 10.0
    # Bearers under the boards, then the boards across, each a little off.
    for x in (-3.0, -1.0, 1.0, 3.0):
        beam(p, (x, -0.32, -hl), (x, -0.32, hl), 0.22, 0.24, "wood_dark", 2, rings=3)
    z = -hl
    while z < hl - 0.01:
        wd = min(rng.uniform(0.38, 0.48), hl - z)
        e = rng.uniform(-0.12, 0.12)
        beam(p, (-hw - e, -0.1, z + wd / 2), (hw + rng.uniform(-0.12, 0.12), -0.1, z + wd / 2), wd - 0.04, 0.12,
             "wood", rng.choice([0, 1, 1, 2]), rings=2, wobble=0.006)
        z += wd
    # Piles: adzed posts to below the water.
    pz = -hl + 0.5
    while pz <= hl:
        for s in (-1, 1):
            log(p, (s * (hw - 0.2), -3.2, pz), 3.7, 0.19, 0.16, "wood_dark", 2, sides=7)
        pz += 3.0
    # The gate: two carved posts with a crossbeam, bands cut near the top.
    gz = hl - 1.0
    for s in (-1, 1):
        log(p, (s * 3.0, 0.0, gz), 6.0, 0.3, 0.26, "wood_dark", 1, bands=((4.9, 0.2), (5.4, 0.15)), sides=8)
    beam(p, (-3.6, 6.2, gz), (3.6, 6.2, gz), 0.62, 0.55, "wood", 1, sag=0.03)
    for s in (-1, 1):
        beam(p, (s * 3.0, 4.9, gz), (s * 1.9, 5.95, gz), 0.18, 0.18, "wood_dark", 2)
    # The beacon: an iron pole and an open basket of bars.
    bx, bz = hw - 0.6, -(hl - 2.5)
    log(p, (bx, 0.0, bz), 2.8, 0.07, 0.06, "iron", 1, sides=6)
    lathe(p, (bx, 2.75, bz), [(0.0, 0.18, False), (0.12, 0.3, False), (0.5, 0.5, False), (0.62, 0.55, False)], sides=8, key="iron", tone=2)
    return p.finish()


# ------------------------------------------------------------ the bridges

BRIDGE_L = 10.0
BRIDGE_DECK = 0.15   # Sculpt.DECK_THICKNESS: the felt slab on top of the timber


def course_bridge(name, rise, broken):
    """Timber under a 1.5 m bridge deck (see the module note). The rails a
    ball bounces off are the hole's own; this railing stands outside them."""
    p = Piece(name)
    L = BRIDGE_L

    def arch(z):
        return rise * math.sin(math.pi * (z + L / 2) / L)

    # Side beams: hide the deck slab's edge, top a hair over the felt.
    for s in (-1, 1):
        beam(p, (s * 0.8, -0.22, -L / 2), (s * 0.8, -0.22, L / 2), 0.17, 0.44, "wood_dark", 2,
             sag=-rise, rings=11, wobble=0.004)
    # The underside of the deck between the side beams, following the arch.
    n = 12
    for i in range(n):
        z0, z1 = -L / 2 + L * i / n, -L / 2 + L * (i + 1) / n
        y0, y1 = arch(z0) - BRIDGE_DECK - 0.02, arch(z1) - BRIDGE_DECK - 0.02
        p.face([(-0.72, y0, z0), (-0.72, y1, z1), (0.72, y1, z1), (0.72, y0, z0)], "wood_dark", rng.choice([1, 2]), (0, -1, 0))
    # Cross beams the side beams rest on, ends standing out for the railing.
    needles = [-L / 2 + 0.55 + i * (L - 1.1) / 6 for i in range(7)]
    for zc in needles:
        y = arch(zc) - 0.5
        beam(p, (-1.12, y, zc), (1.12, y, zc), 0.15, 0.17, "wood", 1, rings=2)
    # Trestles: two raked legs and braces under four of the cross beams.
    for zc in needles[1:-1]:
        if abs(zc) < 0.5 and rise > 0:
            continue   # the arch's middle is self-supporting
        top = arch(zc) - 0.58
        for s in (-1, 1):
            beam(p, (s * 1.25, -4.0, zc), (s * 0.95, top, zc), 0.17, 0.17, "wood_dark", 2, rings=3, wobble=0.01)
        beam(p, (-1.1, -1.25, zc), (1.1, -1.25, zc), 0.12, 0.14, "wood_dark", 2, rings=2)
        beam(p, (-1.15, -2.3, zc), (1.0, top - 0.1, zc), 0.08, 0.1, "wood_dark", 3, rings=2)
    # Abutments: dry-stone piers under each end, mossy.
    for e in (-1, 1):
        zc = e * (L / 2 - 0.3)
        y = -2.6
        for course, hh in enumerate((0.75, 0.7, 0.55)):
            x = -1.25
            while x < 1.2:
                ln = min(rng.uniform(0.55, 0.9), 1.25 - x)
                if ln < 0.25:
                    break
                block(p, (x + ln / 2, y, zc + rng.uniform(-0.04, 0.04)), (ln - 0.04, hh, 0.75), rng.choice([1, 2, 2, 3]),
                      rough=0.06, taper=0.07, moss=(course == 2 and rng.random() < 0.6))
                x += ln
            y += hh
        for s in (-1, 1):
            rock(p, (s * 1.45, -0.7, zc + e * 0.2), 0.3, 0.35, "stone", 2)
    # The railing: a post on each cross-beam end, a top rail between.
    for s in (-1, 1):
        posts = []
        for zc in needles:
            if broken and s > 0 and abs(zc) < 1.0:
                continue
            base = arch(zc) - 0.42
            log(p, (s * 1.02, base, zc), 1.1, 0.06, 0.05, "wood_dark", 2, sides=6)
            posts.append((zc, base + 1.1))
        for (z0, y0), (z1, y1) in zip(posts, posts[1:]):
            if broken and s > 0 and z0 < 0 < z1:
                # Snapped: one stub hangs down from each side of the gap.
                beam(p, (s * 1.02, y0 - 0.03, z0), (s * 1.06, y0 - 0.35, z0 + 0.8), 0.07, 0.08, "wood_dark", 3, rings=2)
                beam(p, (s * 1.02, y1 - 0.03, z1), (s * 1.08, y1 - 0.55, z1 - 0.6), 0.07, 0.08, "wood_dark", 3, rings=2)
                continue
            beam(p, (s * 1.02, y0 - 0.03, z0), (s * 1.02, y1 - 0.03, z1), 0.07, 0.08, "wood", 1, rings=2)
            ym = (y0 + y1) / 2 - 0.45
            beam(p, (s * 1.02, y0 - 0.5, z0), (s * 1.02, ym, (z0 + z1) / 2), 0.05, 0.06, "wood_dark", 2, rings=2)
    return p.finish()


# ------------------------------------------------------------ build

BUILDERS = {
    "course_door": course_door,
    "course_slab_a": lambda: course_slab("course_slab_a", 0.03),
    "course_slab_b": lambda: course_slab("course_slab_b", -0.05),
    "course_loop_door": course_loop_door,
    "course_wall_a": lambda: course_wall("course_wall_a", 1.6),
    "course_wall_b": lambda: course_wall("course_wall_b", 1.6),
    "course_wall_low": lambda: course_wall("course_wall_low", 0.7, tumbled=True),
    "course_jetty": course_jetty,
    "course_bridge_flat": lambda: course_bridge("course_bridge_flat", 0.0, False),
    "course_bridge_arch": lambda: course_bridge("course_bridge_arch", 0.32, True),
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
            palette.export(obj, os.path.join(out, n + ".glb"), rays=32, reach=0.6)
    if "--blend" in args:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.path.dirname(__file__), "course_props.blend"))
