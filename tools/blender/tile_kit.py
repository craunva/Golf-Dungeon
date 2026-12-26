"""The tile kit's stonework (palette low-poly), modelled in Blender: the
pieces scripts/tiles/tile_kit.gd lays along rails, corners, arcs and floor
edges in place of the grey-box boxes. Looks only: HoleBuilder keeps the grey-box
collision shapes, so every face a ball can touch lies on the old box's face.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/tile_kit.py -- [--only=name,name] [--noexport]

Writes into assets/blender/ (Godot coordinates, metres):
  tile_rail_a .. _d   a run of rail 0.65 m long (x), 0.2 thick (z), from 5 cm
        under the felt (y -0.05) to about 0.15. Their sides are exactly at
        z = +-0.1 up to CONTACT, well above a ball's middle; only the shoulder leans in.
  tile_short_a / _b   the same for 0.25 m: arcs and short rails.
  tile_post_a / _b    the standing stone where rails meet: the rail's own width (what
                        you see is what the ball hits), a cap above it.
  tile_base_a .. _c   a foundation block 0.65 long, 0.3 high (y 0 to 0.3), its
        back at z = 0 and its face about 2 cm out (+z).
  tile_stake_a / _b   a sharpened stake for the spike pits, 0.26 m.
  tile_tee            the tee stone: a gold ring round a dressed disc, 4 mm.
Obstacles and props. Boxes are stretched by TileKit.fitted, which moves the
ends and leaves edges and trims their size; round ones are scaled.
  tile_block (dark) / tile_block_light   a dressed stone, 0.4 x 0.12 x 0.3.
  tile_crate          boards in a frame, 0.3 each way; the frame is the box.
  tile_coffin         0.6 x 0.14 x 0.26 with a hipped lid and iron straps.
  tile_rock_a / _b    a boulder of radius 1 (at a ball's height 0.9 of it).
  tile_menhir         a standing stone, foot radius 1, 1 high.
  tile_pillar         a dressed drum, radius 1, 1 high.
  tile_barrel         radius 1 at the belly, 2 high.
  tile_urn            radius 1 at the belly, 2.4 high.
  tile_candles        three candles, real size.
  tile_torch          a timber post with an iron basket and its flame, 1 m.
  soot_rail_b, soot_rock_b   the mossy two with soot for moss (the forge).

Barrow rules (Casey, 2026-12-14): subtle, stone, earth, wood and moss tones.
"""
import math
import os
import sys

import bpy

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import Piece  # noqa: E402

rng = hall.rng
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

T = 0.1          # half a rail's thickness
SINK = -0.05
TOP = 0.15
CONTACT = 0.105  # sides are upright to here (a ball's middle is at 0.021)


def outline(x0, x1, z0, z1, c):
    """A rectangle with its corners knocked off by c[0..3], 8 points."""
    return [(x1 - c[0], z1), (x1, z1 - c[0]), (x1, z0 + c[1]), (x1 - c[1], z0),
            (x0 + c[2], z0), (x0, z0 + c[2]), (x0, z1 - c[3]), (x0 + c[3], z1)]


def hewn(p, x0, x1, y0, y1, z0, z1, tone, contact, key="stone", lean=0.016, chip=0.02, tilt=0.008, mossy=False):
    """A dressed stone: upright to `contact`, then a rough shoulder leaning in
    to an uneven top a tone lighter. No underside (always buried). `mossy`:
    moss lies over the top and spills down part of the shoulder."""
    c = [chip * rng.uniform(0.6, 1.35) for _ in range(4)]
    low = outline(x0, x1, z0, z1, c)
    inn = [lean * rng.uniform(0.6, 1.5) for _ in range(4)]
    high = outline(x0 + inn[0], x1 - inn[1], z0 + inn[2], z1 - inn[3], [k * 1.2 for k in c])
    ta, tb = rng.uniform(-tilt, tilt), rng.uniform(-tilt, tilt)
    mx, mz = (x0 + x1) / 2, (z0 + z1) / 2
    hx, hz = (x1 - x0) / 2, (z1 - z0) / 2
    rings = [
        [(x, y0, z) for x, z in low],
        [(x, contact + rng.uniform(-0.012, 0.004), z) for x, z in low],
        [(x, y1 + ta * (x - mx) / hx + tb * (z - mz) / hz, z) for x, z in high],
    ]
    faces = p.loft(rings, [(key, tone), (key, max(0, tone - 1))], caps=False)
    if mossy:
        first = rng.randrange(8)
        for k in range(5):
            faces[8 + (first + k) % 8].material_index = p.mi(*(("moss", 2) if mossy != "soot" else ("stone", 3)))
    p.face(rings[-1], *((key, max(0, tone - 1)) if not mossy else ("moss", 1) if mossy != "soot" else ("iron", 2)), (0, 1, 0))


def rail(name, cuts, tones, tops, mossy=(), what=True):
    """cuts: where the run's stones part, in x from -0.325 to 0.325; mossy:
    which of the stones carry moss (or `what`: "soot")."""
    p = Piece(name)
    for i in range(len(cuts) - 1):
        hewn(p, cuts[i] + 0.005, cuts[i + 1] - 0.005, SINK, TOP + tops[i], -T, T, tones[i], CONTACT, mossy=what if i in mossy else False)
    return p.finish()


def post(name, cut):
    """A squat standing stone, its cap dressed to a low hip; `cut` bands it
    with one dark chiselled line."""
    p = Piece(name)
    s = 0.1015
    c = [0.01 * rng.uniform(0.7, 1.3) for _ in range(4)]

    def ring(y, k, wob=0.0):
        return [(x * k + rng.uniform(-wob, wob), y + rng.uniform(-wob, wob), z * k + rng.uniform(-wob, wob))
                for x, z in outline(-s, s, -s, s, c)]
    rings = [ring(-0.03, 1.0), ring(0.148, 1.0)]
    mats = [("stone", 1)]
    if cut:
        rings += [ring(0.151, 0.92), ring(0.159, 0.92), ring(0.162, 1.0)]
        mats += [("dark", 1), ("dark", 1), ("dark", 1)]
    rings += [ring(0.182, 0.98, 0.002), ring(0.205, 0.66, 0.003)]
    mats += [("stone", 1), ("stone", 0)]
    p.loft(rings, mats, caps=False)
    p.face(rings[-1], "stone", 0, (0, 1, 0))
    return p.finish()


def base(name, cuts, tones):
    """Foundation blocks: big, rougher than the rail, pillowed faces."""
    p = Piece(name)
    for i in range(len(cuts) - 1):
        x0, x1 = cuts[i] + 0.006, cuts[i + 1] - 0.006
        y0, y1 = 0.006, 0.294
        out = rng.uniform(0.016, 0.026)
        c = 0.022
        back = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
        front = [(x0 + c * rng.uniform(0.7, 1.6), y0 + c * rng.uniform(0.7, 1.6)), (x1 - c * rng.uniform(0.7, 1.6), y0 + c * rng.uniform(0.7, 1.6)),
                 (x1 - c * rng.uniform(0.7, 1.6), y1 - c * rng.uniform(0.7, 1.6)), (x0 + c * rng.uniform(0.7, 1.6), y1 - c * rng.uniform(0.7, 1.6))]
        rb = [(x, y, 0.0) for x, y in back]
        rf = [(x, y, out + rng.uniform(-0.004, 0.004)) for x, y in front]
        for k in range(4):
            j = (k + 1) % 4
            t = tones[i] + (1 if k == 0 else -1 if k == 2 else 0)
            d = [(0, -1, 0.5), (1, 0, 0.5), (0, 1, 0.5), (-1, 0, 0.5)][k]
            p.face([rb[k], rb[j], rf[j], rf[k]], "stone", min(3, max(0, t)), d)
        p.face(rf[:3], "stone", tones[i], (0, 0, 1))
        p.face([rf[0], rf[2], rf[3]], "stone", tones[i], (0, 0, 1))
    return p.finish()


def stake(name, lean):
    """A stake hacked to a point: bark below, pale cut wood above."""
    p = Piece(name)
    n = 6
    rot = rng.uniform(0, 1)

    def ring(y, r):
        return [(math.cos(rot + math.tau * i / n) * r + lean[0] * y, y, math.sin(rot + math.tau * i / n) * r + lean[1] * y) for i in range(n)]
    body, neck, tip = ring(0.0, 0.034), ring(0.15, 0.031), ring(0.26, 0.004)
    p.loft([body, neck, tip], [("wood_dark", 1), ("wood", 0)], caps=False)
    p.face(tip, "wood", 0, (0, 1, 0))
    return p.finish()


def tee():
    """The tee stone, 4 mm proud like the old gold plate (radius 0.13)."""
    p = Piece("tile_tee")
    n = 16

    def ring(r, y):
        return [(math.cos(math.tau * i / n) * r, y, math.sin(math.tau * i / n) * r) for i in range(n)]
    rings = [ring(0.13, -0.004), ring(0.128, 0.0025), ring(0.108, 0.0025), ring(0.104, 0.001), ring(0.097, 0.001), ring(0.094, 0.0025)]
    p.loft(rings, [("gold", 1), ("gold", 0), ("dark", 1), ("dark", 1), ("stone", 0)], caps=False)
    p.face(rings[-1], "stone", 0, (0, 1, 0))
    return p.finish()


def block(name, tone):
    p = Piece(name)
    hewn(p, -0.2, 0.2, -0.02, 0.12, -0.15, 0.15, tone, 0.094, chip=0.016, lean=0.012, tilt=0.0)
    return p.finish()


def crate():
    p = Piece("tile_crate")
    h, b, r = 0.15, 0.035, 0.012   # half size, batten width, how deep the boards sit

    def side(P, out):
        """One face; P(u, v, d) is a point u across, v up, d in from the face."""
        o = [(-h, -h), (h, -h), (h, h), (-h, h)]
        n = [(-h + b, -h + b), (h - b, -h + b), (h - b, h - b), (-h + b, h - b)]
        for k in range(4):
            j = (k + 1) % 4
            p.face([P(*o[k], 0), P(*o[j], 0), P(*n[j], 0), P(*n[k], 0)], "wood_dark", 0 if k % 2 else 1, out)
            mid = P((n[k][0] + n[j][0]) / 2, (n[k][1] + n[j][1]) / 2, 0)
            c = P(0, 0, 0)
            p.face([P(*n[k], 0), P(*n[j], 0), P(*n[j], r), P(*n[k], r)], "dark", 1, [c[i] - mid[i] for i in range(3)])
        # Dark behind the boards, so nothing shows through their gaps.
        p.face([P(*n[0], r + 0.002), P(*n[1], r + 0.002), P(*n[2], r + 0.002), P(*n[3], r + 0.002)], "dark", 1, out)
        w = (h - b) * 2 / 3
        for k in range(3):
            v0 = -h + b + w * k
            p.face([P(-h + b, v0, r), P(h - b, v0, r), P(h - b, v0 + w - 0.004, r), P(-h + b, v0 + w - 0.004, r)], "wood", (1, 2, 1)[k], out)
    side(lambda u, v, d: (u, h + v, h - d), (0, 0, 1))
    side(lambda u, v, d: (u, h + v, -h + d), (0, 0, -1))
    side(lambda u, v, d: (h - d, h + v, u), (1, 0, 0))
    side(lambda u, v, d: (-h + d, h + v, u), (-1, 0, 0))
    side(lambda u, v, d: (u, 2 * h - d, v), (0, 1, 0))
    return p.finish()


def coffin():
    p = Piece("tile_coffin")
    hx, hz = 0.3, 0.13

    def ring(y, ix, iz, c=0.012):
        return [(x, y, z) for x, z in outline(-hx + ix, hx - ix, -hz + iz, hz - iz, [c] * 4)]
    rings = [ring(0.0, 0, 0), ring(0.095, 0, 0), ring(0.098, 0.008, 0.008), ring(0.106, 0.008, 0.008), ring(0.109, 0, 0),
             ring(0.128, 0, 0), ring(0.152, 0.05, 0.06, 0.006)]
    p.loft(rings, [("wood_dark", 1), ("dark", 1), ("dark", 1), ("dark", 1), ("wood_dark", 0), ("wood", 2)], caps=False)
    p.face(rings[-1], "wood", 2, (0, 1, 0))
    top = 0.1535
    # A plain gold cross on the lid, a little towards the head.
    for a in [(-0.13, 0.13, -0.011, 0.011), (-0.061, -0.039, -0.055, 0.055)]:
        p.face([(a[0], top, a[2]), (a[1], top, a[2]), (a[1], top, a[3]), (a[0], top, a[3])], "gold", 1, (0, 1, 0))
        top += 0.0006
    return p.finish()


def rock_piece(name, mossy):
    p = Piece(name)
    n = 9
    rot = rng.uniform(0, 1)
    jit = [rng.uniform(0.94, 1.04) for _ in range(n)]

    def ring(y, r, wob):
        return [(math.cos(rot + math.tau * i / n) * r * jit[i] * rng.uniform(1 - wob, 1 + wob), y + rng.uniform(-wob, wob),
                 math.sin(rot + math.tau * i / n) * r * jit[i] * rng.uniform(1 - wob, 1 + wob)) for i in range(n)]
    rings = [ring(-0.12, 0.88, 0.0), ring(0.28, 0.93, 0.03), ring(0.66, 0.74, 0.07), ring(0.92, 0.36, 0.05)]
    faces = p.loft(rings, [("stone", 2), ("stone", 1), ("stone", 0)], caps=False)
    for f in faces:
        if rng.random() < 0.25:
            f.material_index = p.mi("stone", rng.choice([1, 2]))
    if mossy:
        for k in range(4):
            faces[n * 2 + k].material_index = p.mi(*(("moss", 2) if mossy != "soot" else ("stone", 3)))
    p.face(rings[-1], *(("stone", 0) if not mossy else ("moss", 1) if mossy != "soot" else ("iron", 2)), (0, 1, 0))
    return p.finish()


def menhir():
    p = Piece("tile_menhir")
    n = 7
    rot = 0.3
    jit = [rng.uniform(0.93, 1.05) for _ in range(n)]

    def ring(y, r, lean=0.0, wob=0.03):
        return [(math.cos(rot + math.tau * i / n) * r * jit[i] * rng.uniform(1 - wob, 1 + wob) + lean,
                 y + (0 if y <= 0 else rng.uniform(-0.02, 0.02)), math.sin(rot + math.tau * i / n) * r * jit[i] * 0.95) for i in range(n)]
    rings = [ring(-0.03, 1.0), ring(0.3, 1.02), ring(0.68, 0.9, 0.04), ring(0.9, 0.74, 0.08), ring(1.02, 0.36, 0.14)]
    faces = p.loft(rings, [("stone", 3), ("stone", 2), ("stone", 2), ("stone", 1)], caps=False)
    for k in range(3):
        faces[k].material_index = p.mi("moss", 3)
    p.face(rings[-1], "stone", 1, (0, 1, 0))
    return p.finish()


def drum(name, sides, profile):
    """A turned piece: profile = [(y, r, key, tone)], each colour up to the next ring."""
    p = Piece(name)

    def ring(y, r):
        return [(math.cos(math.tau * i / sides) * r, y, math.sin(math.tau * i / sides) * r) for i in range(sides)]
    rings = [ring(y, r) for y, r, _, _ in profile]
    p.loft(rings, [(k, t) for _, _, k, t in profile[:-1]], caps=False)
    p.face(rings[-1], profile[-1][2], profile[-1][3], (0, 1, 0))
    return p


def pillar():
    return drum("tile_pillar", 16, [(-0.05, 1.01, "stone", 2), (0.56, 1.01, "dark", 1), (0.6, 0.93, "dark", 1), (0.66, 0.93, "stone", 1),
                                    (0.7, 1.01, "stone", 1), (0.9, 1.01, "stone", 0), (1.0, 0.86, "stone", 0)]).finish()


def barrel():
    p = drum("tile_barrel", 12, [(0.0, 0.88, "wood", 2), (0.3, 0.97, "iron", 1), (0.46, 1.0, "wood", 1), (1.0, 1.02, "wood", 1),
                                 (1.54, 1.0, "iron", 1), (1.7, 0.97, "wood", 2), (2.0, 0.88, "wood_dark", 1), (2.0, 0.76, "dark", 1), (1.93, 0.75, "wood", 1)])
    p.bm.faces.ensure_lookup_table()
    for band in (0, 2, 3, 5):   # staves: every third a shade off
        for i in range(12):
            if i % 3 == band % 3:
                p.bm.faces[band * 12 + i].material_index = p.mi("wood", 2 if band in (2, 3) else 3)
    return p.finish()


def urn():
    return drum("tile_urn", 10, [(0.0, 0.52, "clay", 2), (0.18, 0.56, "clay", 1), (0.65, 0.95, "clay", 1), (1.05, 1.0, "paint_cream", 2),
                                 (1.17, 0.98, "clay", 1), (1.6, 0.66, "clay", 2), (1.9, 0.42, "clay", 1), (2.15, 0.46, "clay", 0),
                                 (2.4, 0.64, "clay", 2), (2.4, 0.5, "dark", 1), (2.2, 0.4, "dark", 1)]).finish()


def candles():
    p = Piece("tile_candles")
    for (x, z), h in [((0, 0), 0.12), ((0.06, 0.04), 0.08), ((-0.05, 0.05), 0.06)]:
        def ring(y, r, n=7):
            return [(x + math.cos(math.tau * i / n) * r, y, z + math.sin(math.tau * i / n) * r) for i in range(n)]
        rings = [ring(0, 0.026), ring(0.008, 0.021), ring(h - 0.01, 0.019), ring(h, 0.015)]
        p.loft(rings, [("wax", 1), ("wax", 1), ("wax", 0)], caps=False)
        p.face(rings[-1], "wax", 0, (0, 1, 0))
        fl = [ring(h + 0.002, 0.004, 5), ring(h + 0.013, 0.010, 5), ring(h + 0.04, 0.001, 5)]
        p.loft(fl, [("flame_core", 1), ("flame", 1)], caps=False)
    return p.finish()


def torch():
    p = Piece("tile_torch")

    def sq(y, s, c=0.2):
        return [(x, y, z) for x, z in outline(-s, s, -s, s, [s * c * 2] * 4)]

    def ring(y, r, n=8, rot=0.0):
        return [(math.cos(rot + math.tau * i / n) * r, y, math.sin(rot + math.tau * i / n) * r) for i in range(n)]
    # A hewn post on a stone foot, an iron collar, the basket, and the fire.
    foot = [sq(-0.02, 0.1), sq(0.05, 0.095), sq(0.075, 0.075)]
    p.loft(foot, [("stone", 2), ("stone", 1)], caps=False)
    p.face(foot[-1], "stone", 1, (0, 1, 0))
    post_ = [sq(0.07, 0.052), sq(0.36, 0.046), sq(0.66, 0.05)]
    p.loft(post_, [("wood_dark", 1), ("wood_dark", 0)], caps=False)
    collar = [sq(0.64, 0.062), sq(0.69, 0.062)]
    p.loft(collar, [("iron", 1)])
    bowl = [ring(0.685, 0.05), ring(0.75, 0.1), ring(0.785, 0.112), ring(0.785, 0.095), ring(0.76, 0.085)]
    p.loft(bowl, [("iron", 2), ("iron", 1), ("iron", 0), ("dark", 1)], caps=False)
    p.face(bowl[-1], "ember", 1, (0, 1, 0))
    for (x, z, h, r) in [(0, 0, 0.2, 0.062), (0.035, 0.02, 0.13, 0.036), (-0.03, 0.028, 0.115, 0.034)]:
        def fr(y, k, dx=0.0):
            return [(x + dx + math.cos(0.4 + math.tau * i / 6) * r * k, 0.76 + y, z + math.sin(0.4 + math.tau * i / 6) * r * k) for i in range(6)]
        p.loft([fr(0, 0.7), fr(h * 0.32, 1.0), fr(h * 0.68, 0.55, 0.008), fr(h, 0.04, -0.006)], [("flame_core", 1), ("flame", 0), ("flame", 2)], caps=False)
    return p.finish()


MAKE = {
    "tile_rail_a": lambda: rail("tile_rail_a", [-0.325, 0.07, 0.325], [1, 2], [0.004, 0.014]),
    "tile_rail_b": lambda: rail("tile_rail_b", [-0.325, -0.12, 0.325], [2, 1], [0.016, 0.0], [0]),
    "tile_rail_c": lambda: rail("tile_rail_c", [-0.325, 0.325], [1], [0.01]),
    "tile_rail_d": lambda: rail("tile_rail_d", [-0.325, -0.09, 0.14, 0.325], [1, 1, 2], [0.002, 0.018, 0.008]),
    "tile_short_a": lambda: rail("tile_short_a", [-0.125, 0.125], [1], [0.012]),
    "tile_short_b": lambda: rail("tile_short_b", [-0.125, 0.125], [2], [0.002]),
    "tile_post_a": lambda: post("tile_post_a", True),
    "tile_post_b": lambda: post("tile_post_b", False),
    "tile_base_a": lambda: base("tile_base_a", [-0.325, 0.05, 0.325], [2, 1]),
    "tile_base_b": lambda: base("tile_base_b", [-0.325, 0.325], [2]),
    "tile_base_c": lambda: base("tile_base_c", [-0.325, -0.08, 0.325], [1, 2]),
    "tile_stake_a": lambda: stake("tile_stake_a", (0.1, 0.05)),
    "tile_stake_b": lambda: stake("tile_stake_b", (-0.08, 0.1)),
    "tile_tee": tee,
    "tile_block": lambda: block("tile_block", 3),
    "tile_block_light": lambda: block("tile_block_light", 1),
    "tile_crate": crate,
    "tile_coffin": coffin,
    "tile_rock_a": lambda: rock_piece("tile_rock_a", False),
    "tile_rock_b": lambda: rock_piece("tile_rock_b", True),
    "tile_menhir": menhir,
    "tile_pillar": pillar,
    "tile_barrel": barrel,
    "tile_urn": urn,
    "tile_candles": candles,
    "tile_torch": torch,
    # The Club Forge's set ("soot_"): the two mossy pieces, sooty instead.
    "soot_rail_b": lambda: rail("soot_rail_b", [-0.325, -0.12, 0.325], [2, 1], [0.016, 0.0], [0], "soot"),
    "soot_rock_b": lambda: rock_piece("soot_rock_b", "soot"),
}


def main():
    only = next((a.split("=")[1].split(",") for a in args if a.startswith("--only=")), list(MAKE))
    for i, (name, make) in enumerate(MAKE.items()):
        rng.seed(100 + i)   # each piece its own seed: remaking one never changes another
        if name not in only:
            continue
        obj = make()
        unit = 5.0 if name in ("tile_rock_a", "tile_rock_b", "tile_menhir", "tile_pillar", "tile_barrel", "tile_urn", "soot_rock_b") else 1.0
        if "--noexport" not in args:
            ground = not name.startswith("tile_base")
            palette.export(obj, os.path.join(palette.ROOT, "assets", "blender", name + ".glb"),
                           ground=ground, strength=0.5, reach=0.3 * unit)


main()
