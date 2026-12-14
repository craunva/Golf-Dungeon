"""The mead hall's furniture and floor, modelled in Blender (palette low-poly).

  C:\\games\\Blender\\blender.exe -b -P tools/blender/hub_props.py -- [--blend] [--only=name,name]

Writes into assets/blender/, each in its own frame (Godot coordinates, as
make_hub.gd places them):
  table_head, table_part1, table_part2   the long table in the parts it is
        mended in (station frame: the map end at z 0, the table runs to -z),
        top boards, trestles, stretcher and both benches
  table_wreck1, table_wreck2            those parts wrecked on the floor
  table_second                          the second table (its middle at x 0)
  hearth, hearth_cold, hearth_fire       the long hearth's kerb and ash bed
        with a cauldron on its tripod; charred logs; the burning logs
  mead_barrels                          three standing barrels, one lying on
        its cradle with a tap
  hall_floor                            packed earth, rushes along the walls,
        the flagstone path from the door
Run in a live Blender (the MCP) it builds without exporting, to look at.

Same rules as hall.py (Casey, 2026-12-14: "not AI built"; subtle colours):
nothing is a plain box, timbers are hewn and a little uneven, carving is a
near-black cut. Sizes follow make_hub.gd (table top 0.78 m, 1.1 m wide,
benches 0.95 m either side; the hearth's walk blocker is 1.9 m square).
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.append(os.path.dirname(__file__))
import palette  # noqa: E402
import hall  # noqa: E402
from hall import G, Piece, beam, log, lathe, rock, stone, section  # noqa: E402

rng = hall.rng
args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

TABLE_H = 0.78
TABLE_W = 1.1
BENCH_X = 0.95
TABLE_LEN = 5.4
SECOND_Z0, SECOND_Z1 = 2.0, -3.4
PARTS = {
    "table_head": (0.0, -2.0, [-0.4, -1.9]),
    "table_part1": (-2.0, -3.7, [-3.6]),
    "table_part2": (-3.7, -TABLE_LEN, [-TABLE_LEN + 0.1]),
}


# ------------------------------------------------------------ the long table

def board(p, x0, x1, y, z0, z1, t, key="wood", tone=1):
    """A plank lying flat, x0..x1 across, z0..z1 along, top at y, thickness
    t; ends cut a little off square, the top edges chamfered."""
    c = 0.01
    e0 = rng.uniform(-0.02, 0.02)
    e1 = rng.uniform(-0.02, 0.02)
    warp = rng.uniform(-0.006, 0.006)
    rings = []
    for z, e in ((z0, e0), (z1, e1)):
        zz = z + e
        rings.append([(x0 + c, y + warp, zz), (x1 - c, y + warp, zz), (x1, y - c, zz), (x1, y - t, zz), (x0, y - t, zz), (x0, y - c, zz)])
    # a middle ring so the board can bow
    mid = [(q[0], q[1] - rng.uniform(0.0, 0.008), (z0 + z1) / 2) for q in rings[0]]
    rings.insert(1, mid)
    p.loft(rings, [(key, tone)])


def table_top(p, z0, z1, cx=0.0):
    n = 3
    x = cx - TABLE_W / 2
    for i in range(n):
        w = TABLE_W / n + rng.uniform(-0.03, 0.03) if i < n - 1 else cx + TABLE_W / 2 - x
        board(p, x, x + w - 0.008, TABLE_H, z0 - 0.005, z1 + 0.005, 0.06, "wood", rng.choice([1, 1, 2, 0]))
        x += w


def trestle(p, z, cx=0.0):
    """Splayed legs on a foot beam, a bearer under the top, through-tenons
    with wedges."""
    beam(p, (cx - 0.52, 0.05, z), (cx + 0.52, 0.05, z), 0.12, 0.1, "wood_dark", 1, rings=3)
    beam(p, (cx - 0.5, TABLE_H - 0.1, z), (cx + 0.5, TABLE_H - 0.1, z), 0.1, 0.08, "wood_dark", 2, rings=3)
    for sx in (-1, 1):
        beam(p, (cx + sx * 0.4, 0.06, z), (cx + sx * 0.26, TABLE_H - 0.12, z), 0.1, 0.09, "wood_dark", 1, rings=3)
        # wedge pegs through the foot beam
        p.loft([[(cx + sx * 0.47 + u, 0.05 + v, z - 0.075) for u, v in section(0.03, 0.05, 0.005)],
                [(cx + sx * 0.47 + u, 0.05 + v, z + 0.075) for u, v in section(0.03, 0.05, 0.005)]], [("wood", 0)])


def stretcher(p, z0, z1, cx=0.0):
    beam(p, (cx, 0.32, z0 - 0.02), (cx, 0.32, z1 + 0.02), 0.08, 0.1, "wood_dark", 2, rings=3, sag=0.01)


def bench(p, sx, z0, z1, cx=0.0):
    """A plank bench on splayed round legs."""
    x = cx + sx * BENCH_X
    board(p, x - 0.17, x + 0.17, 0.46, z0 - 0.02, z1 + 0.02, 0.07, "wood", rng.choice([1, 2]))
    span = abs(z1 - z0)
    stops = [z0 - 0.22, z1 + 0.22] if span > 0.9 else [(z0 + z1) / 2]
    for z in stops:
        for lx in (-1, 1):
            top = Vector((x + lx * 0.09, 0.4, z))
            foot = Vector((x + lx * 0.15, 0.0, z + rng.uniform(-0.03, 0.03)))
            beam(p, tuple(foot), tuple(top), 0.06, 0.06, "wood_dark", rng.choice([1, 2]), rings=2)
        beam(p, (x - 0.15, 0.38, z), (x + 0.15, 0.38, z), 0.06, 0.06, "wood_dark", 2, rings=2)


def table_part(name, z0, z1, trestles, cx=0.0, benches=True):
    p = Piece(name)
    table_top(p, z0, z1, cx)
    for z in trestles:
        trestle(p, z, cx)
    stretcher(p, z0, z1, cx)
    # cleats under the top, where it would sag
    for z in [z0 - 0.1, z1 + 0.1]:
        beam(p, (cx - 0.48, TABLE_H - 0.08, z), (cx + 0.48, TABLE_H - 0.08, z), 0.06, 0.04, "wood_dark", 1, rings=2)
    if benches:
        for sx in (-1, 1):
            bench(p, sx, z0, z1, cx)
    return p.finish()


def table_wreck(name, z0, z1):
    """The same stretch smashed: boards fallen, one snapped, the trestle on
    its side, the benches down. Under 0.35 m: walked over."""
    p = Piece(name)
    mid = (z0 + z1) / 2
    span = abs(z1 - z0)
    for i in range(3):
        a = rng.uniform(-0.4, 0.4)
        c = Vector((rng.uniform(-0.35, 0.35), 0.0, mid + rng.uniform(-span * 0.2, span * 0.2)))
        ln = span * rng.uniform(0.45, 0.8)
        d = Vector((math.sin(a), 0, math.cos(a)))
        lift = rng.uniform(0.0, 0.22)
        a0 = c - d * ln / 2 + Vector((0, 0.03, 0))
        a1 = c + d * ln / 2 + Vector((0, 0.03 + lift, 0))
        beam(p, tuple(a0), tuple(a1), 0.34, 0.05, "wood", rng.choice([2, 3]), rings=3, wobble=0.01)
    # the trestle on its side
    zt = z1 + 0.4
    beam(p, (0.2, 0.05, zt - 0.5), (0.2, 0.05, zt + 0.5), 0.12, 0.1, "wood_dark", 2, rings=2)
    for sx in (-1, 1):
        beam(p, (0.2, 0.06, zt + sx * 0.4), (-0.4, 0.08, zt + sx * 0.26), 0.1, 0.09, "wood_dark", 2, rings=2)
    # bench planks down, one leg sticking up
    for sx in (-1, 1):
        x = sx * (BENCH_X + 0.08)
        a = sx * rng.uniform(0.04, 0.18)
        d = Vector((math.sin(a), 0, math.cos(a)))
        c = Vector((x, 0.04, mid))
        beam(p, tuple(c - d * span * 0.4), tuple(c + d * span * 0.4), 0.32, 0.06, "wood", 3, rings=3)
    beam(p, (BENCH_X + 0.1, 0.05, mid + 0.4), (BENCH_X - 0.05, 0.3, mid + 0.5), 0.06, 0.06, "wood_dark", 2, rings=2)
    # splinters
    for _ in range(6):
        q = Vector((rng.uniform(-0.6, 0.6), 0.015, mid + rng.uniform(-span / 2, span / 2)))
        a = rng.uniform(0, math.tau)
        d = Vector((math.cos(a), 0, math.sin(a))) * rng.uniform(0.15, 0.35)
        p.face([tuple(q), tuple(q + d), tuple(q + d * 0.5 + Vector((-d.z, 0, d.x)) * 0.12)], "wood", 2, (0, 1, 0))
    return p.finish()


# ------------------------------------------------------------ hearth

HEARTH_HX, HEARTH_HZ = 0.55, 0.85     # inside the kerb


def hearth():
    """A long hearth: kerb slabs set on edge round a bed of ash and stones,
    a cooking stone at one end, a tripod and cauldron at the other."""
    p = Piece("hearth")
    # kerb
    for side, (a, b, axis) in enumerate([((-HEARTH_HX, -HEARTH_HZ), (HEARTH_HX, -HEARTH_HZ), "x"),
                                         ((HEARTH_HX, -HEARTH_HZ), (HEARTH_HX, HEARTH_HZ), "z"),
                                         ((HEARTH_HX, HEARTH_HZ), (-HEARTH_HX, HEARTH_HZ), "x"),
                                         ((-HEARTH_HX, HEARTH_HZ), (-HEARTH_HX, -HEARTH_HZ), "z")]):
        a, b = Vector((a[0], 0, a[1])), Vector((b[0], 0, b[1]))
        ln = (b - a).length
        d = (b - a).normalized()
        out = Vector((d.z, 0, -d.x))
        u = -0.05
        while u < ln - 0.05:
            w = min(rng.uniform(0.25, 0.42), ln + 0.05 - u)
            h = rng.uniform(0.12, 0.3)
            q0 = a + d * u + out * 0.06
            q1 = a + d * (u + w - 0.02) + out * 0.06
            lean = rng.uniform(-0.02, 0.09)
            t = rng.uniform(0.08, 0.11)
            ring_lo = [q0, q1, q1 + out * t, q0 + out * t]
            top = [q + Vector((0, h + rng.uniform(-0.02, 0.02), 0)) + out * lean for q in ring_lo]
            for q in top[2:]:
                q -= out * 0.02
            lo = [tuple(q + Vector((0, -0.05, 0))) for q in ring_lo]
            mids = [tuple((Vector(lo[i]) + top[i]) / 2 + out * rng.uniform(-0.01, 0.01) + Vector((0, 0.02, 0))) for i in range(4)]
            p.loft([lo, mids, [tuple(q) for q in top]], [("stone", rng.choice([2, 3])), ("rune", rng.choice([1, 2]))])
            u += w
    # ash bed: low triangles, grey and black, a few stones in it
    nx, nz = 5, 8
    pts = {}
    for i in range(nx + 1):
        for j in range(nz + 1):
            x = -HEARTH_HX + 2 * HEARTH_HX * i / nx
            z = -HEARTH_HZ + 2 * HEARTH_HZ * j / nz
            edge = i in (0, nx) or j in (0, nz)
            pts[(i, j)] = (x, 0.03 if edge else 0.03 + rng.uniform(0.0, 0.05), z)
    for i in range(nx):
        for j in range(nz):
            q = [pts[(i, j)], pts[(i + 1, j)], pts[(i + 1, j + 1)], pts[(i, j + 1)]]
            key, tone = rng.choice([("rune", 3), ("rune", 2), ("dark", 1), ("iron", 3), ("paint_black", 1)])
            p.face([q[0], q[1], q[2]], key, tone, (0, 1, 0))
            key, tone = rng.choice([("rune", 3), ("rune", 2), ("dark", 1), ("iron", 3), ("paint_black", 1)])
            p.face([q[0], q[2], q[3]], key, tone, (0, 1, 0))
    for _ in range(5):
        rock(p, (rng.uniform(-0.4, 0.4), 0.05, rng.uniform(-0.7, 0.7)), rng.uniform(0.05, 0.09), 0.04, "stone", 3)
    # a flat cooking stone at the south end
    rock(p, (0.0, 0.07, HEARTH_HZ - 0.22), 0.3, 0.05, "stone", 1, squash=0.7)
    # tripod and cauldron at the north end
    top = Vector((0.0, 1.15, -HEARTH_HZ + 0.3))
    for k in range(3):
        a = math.tau * k / 3 + 0.4
        foot = Vector((math.cos(a) * 0.62, 0.0, -HEARTH_HZ + 0.3 + math.sin(a) * 0.45))
        beam(p, tuple(foot), tuple(top + (foot - top).normalized() * -0.08), 0.04, 0.04, "iron", 1, rings=2, wobble=0.004)
    for k in range(5):   # chain
        y = 1.1 - k * 0.09
        beam(p, (0.0, y, top.z), (0.0, y - 0.07, top.z), 0.025 if k % 2 else 0.012, 0.012 if k % 2 else 0.025, "iron", 2, rings=2, wobble=0.0)
    cz = top.z
    lathe(p, (0.0, 0.42, cz), [(0.0, 0.0, False), (0.02, 0.12, False), (0.1, 0.2, False), (0.2, 0.23, False), (0.3, 0.215, False),
                               (0.33, 0.22, False), (0.35, 0.2, False), (0.34, 0.0, False)], sides=10, key="iron", tone=2)
    for sx in (-1, 1):   # handle lugs and the bail
        beam(p, (sx * 0.2, 0.75, cz), (sx * 0.24, 0.78, cz), 0.03, 0.03, "iron", 1, rings=2)
    for k in range(6):
        a0 = math.pi * k / 6
        a1 = math.pi * (k + 1) / 6
        beam(p, (math.cos(a0) * 0.23, 0.78 + math.sin(a0) * 0.22, cz), (math.cos(a1) * 0.23, 0.78 + math.sin(a1) * 0.22, cz),
             0.015, 0.015, "iron", 1, rings=2, wobble=0.0)
    return p.finish()


def hearth_logs(lit):
    """Logs in the hearth: charred and cold, or a burning stack with glowing ends."""
    p = Piece("hearth_fire" if lit else "hearth_cold")
    if lit:
        for k in range(6):
            a = math.tau * k / 6 + rng.uniform(-0.2, 0.2)
            foot = Vector((math.cos(a) * 0.42, 0.06, math.sin(a) * 0.55))
            tip = Vector((rng.uniform(-0.05, 0.05), 0.42, rng.uniform(-0.05, 0.05)))
            log_ = beam(p, tuple(foot), tuple(tip), 0.1, 0.1, "wood_dark", 2, rings=3, wobble=0.01)
            # the burnt ends glow
            d = (tip - foot).normalized()
            q = tip - d * 0.02
            r = 0.055
            side, up = hall.frame_of(d)
            p.loft([[tuple(q - d * 0.12 + side * math.cos(t) * r + up * math.sin(t) * r) for t in [math.tau * j / 6 for j in range(6)]],
                    [tuple(q + side * math.cos(t) * r * 0.6 + up * math.sin(t) * r * 0.6) for t in [math.tau * j / 6 for j in range(6)]]],
                   [("ember", 0)])
        for _ in range(14):
            q = (rng.uniform(-0.4, 0.4), 0.05, rng.uniform(-0.6, 0.6))
            rock(p, q, rng.uniform(0.03, 0.06), 0.025, "ember", rng.choice([0, 1]))
        for _ in range(2):
            beam(p, (rng.uniform(-0.4, 0.4), 0.07, -0.6), (rng.uniform(-0.4, 0.4), 0.07, 0.6), 0.11, 0.11, "wood_dark", 3, rings=3)
    else:
        for k in range(4):
            a = math.tau * k / 4 + 0.5
            c = Vector((math.cos(a) * 0.18, 0.07, math.sin(a) * 0.22))
            d = Vector((math.cos(a + 1.3), 0.0, math.sin(a + 1.3)))
            beam(p, tuple(c - d * 0.35), tuple(c + d * 0.35 + Vector((0, 0.04, 0))), 0.1, 0.1, "dark", 1, rings=3, wobble=0.015)
        for _ in range(6):
            rock(p, (rng.uniform(-0.4, 0.4), 0.04, rng.uniform(-0.6, 0.6)), rng.uniform(0.08, 0.15), 0.04, "stone", 3, squash=0.6)
    return p.finish()


# ------------------------------------------------------------ barrels

def barrel(p, base, axis_xf=None, tone_set=(1, 2, 3)):
    """A coopered barrel: 14 staves of different tones bellied out, three
    iron hoops, a head set in the top with its board lines."""
    prof = [(0.0, 0.27), (0.1, 0.3), (0.25, 0.325), (0.42, 0.34), (0.59, 0.325), (0.74, 0.3), (0.84, 0.27)]
    sides = 14
    base = Vector(base) if base is not None else Vector()
    tones = [rng.choice(tone_set) for _ in range(sides)]
    rot = rng.uniform(0, math.tau)

    def X(v):
        return axis_xf(v) if axis_xf else base + v
    bm = p.bm
    rings = []
    for y, r in prof:
        rings.append([bm.verts.new(G(*X(Vector((math.cos(rot + math.tau * j / sides) * r, y, math.sin(rot + math.tau * j / sides) * r)))))
                      for j in range(sides)])
    faces = []
    for i in range(len(rings) - 1):
        for j in range(sides):
            k = (j + 1) % sides
            f = bm.faces.new([rings[i][j], rings[i][k], rings[i + 1][k], rings[i + 1][j]])
            f.material_index = p.mi("wood", tones[j])
            faces.append(f)
    # heads set a little in from the chime
    for y, inset, top in ((0.02, 0.025, False), (0.8, 0.025, True)):
        r = prof[0][1] - inset
        ring = [bm.verts.new(G(*X(Vector((math.cos(rot + math.tau * j / sides) * r, y, math.sin(rot + math.tau * j / sides) * r)))))
                for j in range(sides)]
        edge = rings[-1] if top else rings[0]
        for j in range(sides):
            k = (j + 1) % sides
            f = bm.faces.new([edge[j], edge[k], ring[k], ring[j]])
            f.material_index = p.mi("wood_dark", 2)
            faces.append(f)
        f = bm.faces.new(ring)
        f.material_index = p.mi("wood", 2)
        faces.append(f)
    import bmesh
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    # hoops
    for y0, y1 in ((0.07, 0.12), (0.36, 0.4), (0.72, 0.77)):
        r0 = [r for y, r in prof if True]
        def rad(y):
            for (ya, ra), (yb, rb) in zip(prof, prof[1:]):
                if ya <= y <= yb:
                    return ra + (rb - ra) * (y - ya) / (yb - ya)
            return prof[-1][1]
        ring_a = [tuple(X(Vector((math.cos(rot + math.tau * j / sides) * (rad(y0) + 0.008), y0, math.sin(rot + math.tau * j / sides) * (rad(y0) + 0.008)))))
                  for j in range(sides)]
        ring_b = [tuple(X(Vector((math.cos(rot + math.tau * j / sides) * (rad(y1) + 0.008), y1, math.sin(rot + math.tau * j / sides) * (rad(y1) + 0.008)))))
                  for j in range(sides)]
        p.loft([ring_a, ring_b], [("iron", 2)], caps=False)


def mead_barrels():
    p = Piece("mead_barrels")
    for b in ((0.0, 0.0, -0.75), (0.05, 0.0, 0.0), (0.0, 0.0, 0.75)):
        barrel(p, b)
    # one lying on a cradle, with a tap
    q = Vector((0.55, 0.42, 1.65))

    def lying(v):
        # barrel axis (its y) along +x, centred on q
        return q + Vector((v.y - 0.42, v.x, v.z))
    barrel(p, None, axis_xf=lying)
    for sz in (-0.25, 0.25):
        p.loft([[(q.x + sz - 0.04, 0.0, q.z - 0.34), (q.x + sz + 0.04, 0.0, q.z - 0.34), (q.x + sz + 0.04, 0.0, q.z + 0.34), (q.x + sz - 0.04, 0.0, q.z + 0.34)],
                [(q.x + sz - 0.04, 0.2, q.z - 0.34), (q.x + sz + 0.04, 0.2, q.z - 0.34), (q.x + sz + 0.04, 0.12, q.z - 0.1), (q.x + sz - 0.04, 0.12, q.z - 0.1)]],
               [("wood_dark", 2)])
        p.loft([[(q.x + sz - 0.04, 0.0, q.z + 0.1), (q.x + sz + 0.04, 0.0, q.z + 0.1), (q.x + sz + 0.04, 0.0, q.z + 0.34), (q.x + sz - 0.04, 0.0, q.z + 0.34)],
                [(q.x + sz - 0.04, 0.12, q.z + 0.1), (q.x + sz + 0.04, 0.12, q.z + 0.1), (q.x + sz + 0.04, 0.2, q.z + 0.34), (q.x + sz - 0.04, 0.2, q.z + 0.34)]],
               [("wood_dark", 2)])
    beam(p, (q.x + 0.42, q.y - 0.05, q.z), (q.x + 0.52, q.y - 0.07, q.z), 0.05, 0.05, "wood", 0, rings=2)
    beam(p, (q.x + 0.5, q.y - 0.07, q.z), (q.x + 0.5, q.y - 0.13, q.z), 0.03, 0.03, "wood", 0, rings=2)
    # a drip-stained clay jug under the tap
    lathe(p, (q.x + 0.53, 0.0, q.z), [(0.0, 0.0, False), (0.0, 0.06, False), (0.06, 0.075, False), (0.12, 0.05, False), (0.15, 0.03, False),
                                       (0.16, 0.035, False), (0.17, 0.0, False)], sides=8, key="clay", tone=1)
    return p.finish()


# ------------------------------------------------------------ floor

HW, HL = 6.5, 8.0


def hall_floor():
    """Packed earth in low facets, darker where it is walked, rushes along
    the walls, flagstones from the door to the long table."""
    p = Piece("hall_floor")
    g = 0.65
    nx, nz = int(round((2 * HW + 0.6) / g)), int(round((2 * HL + 0.6) / g))
    x0, z0 = -HW - 0.3, -HL - 0.3
    pts = {}
    for i in range(nx + 1):
        for j in range(nz + 1):
            x = x0 + (2 * HW + 0.6) * i / nx
            z = z0 + (2 * HL + 0.6) * j / nz
            inner = 0 < i < nx and 0 < j < nz
            pts[(i, j)] = (x + (rng.uniform(-0.18, 0.18) * g if inner else 0), rng.uniform(-0.006, 0.006) if inner else 0.0,
                           z + (rng.uniform(-0.18, 0.18) * g if inner else 0))

    def tone_at(x, z):
        worn = math.exp(-(x * x) / 4.0) * (0.6 if z > -5 else 0.3)     # the nave is walked most
        n = math.sin(x * 1.3 + z * 0.7) * 0.5 + math.sin(x * 0.4 - z * 1.1 + 1.7) * 0.5
        v = 1.4 + n * 0.6 + worn * 1.2 + rng.uniform(-0.45, 0.45)
        return max(0, min(3, int(round(v))))
    for i in range(nx):
        for j in range(nz):
            q = [pts[(i, j)], pts[(i + 1, j)], pts[(i + 1, j + 1)], pts[(i, j + 1)]]
            for tri in ((q[0], q[1], q[2]), (q[0], q[2], q[3])):
                cx = sum(t[0] for t in tri) / 3
                cz = sum(t[2] for t in tri) / 3
                p.face(list(tri), "earth", tone_at(cx, cz), (0, 1, 0))
    # rushes strewn along the walls (and under the benches' far ends)
    for _ in range(420):
        side = rng.random()
        if side < 0.35:
            x, z = -HW + rng.uniform(0.15, 1.1), rng.uniform(-HL, HL)
        elif side < 0.7:
            x, z = HW - rng.uniform(0.15, 1.1), rng.uniform(-HL, HL)
        else:
            x, z = rng.uniform(-HW, HW), -HL + rng.uniform(0.2, 1.0)
        a = rng.uniform(0, math.pi)
        ln = rng.uniform(0.18, 0.4)
        d = Vector((math.cos(a), 0, math.sin(a))) * ln / 2
        n = Vector((-d.z, 0, d.x)).normalized() * 0.012
        c = Vector((x, 0.012 + rng.uniform(0, 0.01), z))
        p.face([tuple(c - d - n), tuple(c + d - n), tuple(c + d + n), tuple(c - d + n)], "sack", rng.choice([1, 2, 3]), (0, 1, 0))
    # flagstones from the door to the table end, two or three across
    z = HL - 0.25
    while z > 3.6 + 0.3:
        row = rng.uniform(0.42, 0.58)
        x = -0.75 + rng.uniform(-0.05, 0.05)
        while x < 0.7:
            w = min(rng.uniform(0.42, 0.65), 0.78 - x)
            if w > 0.2:
                stone(p, (x + w / 2, -0.01, z - row / 2), (w - 0.04, row - 0.04), (0, 1, 0), rng.choice([1, 2, 2, 3]), key="flag",
                      depth=rng.uniform(0.03, 0.045))
            x += w
        z -= row
    return p.finish()


# ------------------------------------------------------------ small helpers

def turn(origin, yaw):
    """Map local points into a frame turned by yaw about up (Godot Basis(UP, yaw))."""
    o = Vector(origin)
    c, s_ = math.cos(yaw), math.sin(yaw)

    def f(v):
        v = Vector(v)
        return tuple(o + Vector((v.x * c + v.z * s_, v.y, -v.x * s_ + v.z * c)))

    def n(v):
        v = Vector(v)
        return (v.x * c + v.z * s_, v.y, -v.x * s_ + v.z * c)
    return f, n


def strip(p, a, b, w, z, key, tone, f=None, n=None):
    """A flat strip on the plane z (facing +z) from a to b (x, y)."""
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    side = Vector((-d.y, d.x)) * w / 2
    pts = [(q.x, q.y, z) for q in (a - side - d * w * 0.3, b - side + d * w * 0.3, b + side + d * w * 0.3, a + side - d * w * 0.3)]
    if f:
        pts = [f(q) for q in pts]
    p.face(pts, key, tone, n((0, 0, 1)) if n else (0, 0, 1))


def cut_strip(p, a, b, w, z, key, tone, f=None, n=None):
    """A strip let into a face: a dark cut round it, the strip in it."""
    strip(p, a, b, w + 0.026, z + 0.002, "dark", 1, f, n)
    strip(p, a, b, w, z + 0.005, key, tone, f, n)


def disc(p, c, r, t, axis, key, tone, sides=8, face_key=None):
    """A short round piece along axis (a token, a knob, a boss)."""
    c, ax = Vector(c), Vector(axis).normalized()
    side, up = frame_of(ax)
    rot = rng.uniform(0, math.tau)
    rings = []
    for k, (dz, rr) in enumerate(((0.0, r), (t * 0.75, r), (t, r * 0.82))):
        rings.append([tuple(c + ax * dz + (side * math.cos(rot + math.tau * j / sides) + up * math.sin(rot + math.tau * j / sides)) * rr)
                      for j in range(sides)])
    p.loft(rings, [(key, tone), (key, tone), (face_key or key, tone)])


frame_of = hall.frame_of


def standing_stone(p, at, h, w, d, key="rune", tones=(1, 2), f=None, slant=0.12):
    """A dressed standing stone: the face towards +z flat, the back and
    sides rough, the top broken off at a slant."""
    at = Vector(at)
    tmpl = [(0.42, 0.5), (0.5, 0.36), (0.49, -0.22), (0.3, -0.5), (-0.24, -0.48), (-0.5, -0.18), (-0.5, 0.34), (-0.4, 0.5)]
    levels = [(-0.06, 1.0), (0.28, 1.05), (0.6, 0.98), (0.84, 0.86), (1.0, 0.62)]
    rings, mats = [], []
    tilt = rng.uniform(-1, 1) * slant
    for li, (fy, sc) in enumerate(levels):
        ring = []
        for tx, tz in tmpl:
            jx = rng.uniform(-0.035, 0.035) * w
            jz = 0.0 if tz == 0.5 else rng.uniform(-0.05, 0.05) * d
            x = tx * w * sc + jx
            z = d / 2 if tz == 0.5 else tz * d * sc + jz
            y = fy * h
            if li == len(levels) - 1:
                y += x * tilt * 2.0 + rng.uniform(-0.03, 0.03) - (0.04 if tz < 0 else 0.0)
            q = at + Vector((x, y, z))
            ring.append(f(q) if f else tuple(q))
        rings.append(ring)
        mats.append((key, rng.choice(tones)))
    p.loft(rings, mats)


def pebbles(p, at, n, r0, r1, rx, rz, key="stone", f=None):
    at = Vector(at)
    for i in range(n):
        a = math.tau * i / n + rng.uniform(-0.3, 0.3)
        q = at + Vector((math.cos(a) * rx, -0.02, math.sin(a) * rz))
        rock(p, f(q) if f else tuple(q), rng.uniform(r0, r1), rng.uniform(r0, r1) * 0.6, key, rng.choice([1, 2]))


# ------------------------------------------------------------ station props

def continue_stone():
    """The Continue stone: a dressed standing stone with an arrow let in
    (gold in a dark cut), small stones round its foot."""
    p = Piece("continue_stone")
    d = 0.3
    standing_stone(p, (0, 0, 0), 1.25, 0.56, d, "rune", (1, 2))
    z = d / 2
    cut_strip(p, (0, 0.47), (0, 0.97), 0.05, z, "gold", 0)
    for sx in (-1, 1):
        cut_strip(p, (0, 0.97), (sx * 0.17, 0.76), 0.05, z, "gold", 0)
    # a band of cut chevrons below, pointing the same way
    for k in range(4):
        x = -0.15 + k * 0.1
        strip(p, (x - 0.035, 0.3), (x, 0.36), 0.014, z + 0.002, "dark", 1)
        strip(p, (x, 0.36), (x + 0.035, 0.3), 0.014, z + 0.002, "dark", 1)
    pebbles(p, (0, 0, 0), 6, 0.08, 0.15, 0.36, 0.26)
    return p.finish()


def guest_stone():
    """The guest stone: a broad stone with a smoothed panel where the room
    code is chalked, tally marks cut beside it."""
    p = Piece("guest_stone")
    d = 0.42
    standing_stone(p, (0, 0, 0), 1.4, 0.8, d, "stone", (1, 2), slant=0.08)
    z = d / 2
    # the panel: a cut border, chalk-pale inside
    strip(p, (-0.27, 0.98), (0.27, 0.98), 0.34, z + 0.002, "dark", 1)
    strip(p, (-0.25, 0.98), (0.25, 0.98), 0.3, z + 0.005, "paint_cream", 1)
    for i in range(6):
        x = -0.19 + i * 0.076
        a = rng.uniform(-0.03, 0.03)
        strip(p, (x - a, 0.91), (x + a, 1.05), 0.018, z + 0.008, "paint_black", 1)
    # tally of past games, cut in the stone below
    for x in (-0.24, -0.18, -0.12, -0.06, 0.08, 0.14):
        strip(p, (x, 0.55), (x + rng.uniform(-0.01, 0.01), 0.72), 0.016, z + 0.002, "dark", 1)
    strip(p, (-0.29, 0.57), (-0.01, 0.7), 0.016, z + 0.003, "dark", 1)
    pebbles(p, (0, 0, 0), 7, 0.09, 0.17, 0.5, 0.33)
    return p.finish()


def challenge_board():
    """A notice board of upright planks between two adzed posts, a little
    shingled hood, a cream header board, eight tokens on pegs (three won)."""
    p = Piece("challenge_board")
    for sx in (-0.85, 0.85):
        log(p, (sx, 0.0, 0.0), 2.2, 0.075, 0.065, "wood_dark", 1, bands=[(1.98, 0.05)], sides=7)
        rock(p, (sx, 0.02, 0.0), 0.16, 0.08, "stone", 2, squash=0.8)
    x = -0.8
    while x < 0.79:
        w = min(rng.uniform(0.24, 0.34), 0.8 - x)
        beam(p, (x + w / 2, 0.9 + rng.uniform(-0.02, 0.0), 0.0), (x + w / 2, 2.0 + rng.uniform(-0.02, 0.02), 0.0),
             0.045, w - 0.012, "wood", rng.choice([1, 1, 2]), rings=2, wobble=0.0)
        x += w
    for y in (1.05, 1.85):
        beam(p, (-0.92, y, -0.05), (0.92, y, -0.05), 0.04, 0.09, "wood_dark", 2, rings=2)
    # hood
    for k in range(3):
        y0 = 2.22 - k * 0.07
        beam(p, (-1.02, y0, -0.06 + k * 0.13), (1.02, y0 - 0.005, -0.06 + k * 0.13), 0.16, 0.025, "wood_dark", rng.choice([1, 2]), rings=3, wobble=0.004)
    for sx in (-0.85, 0.85):
        beam(p, (sx, 2.05, -0.02), (sx, 2.22, 0.24), 0.05, 0.05, "wood_dark", 2, rings=2)
    # header
    beam(p, (-0.46, 1.87, 0.04), (0.46, 1.87, 0.04), 0.03, 0.14, "paint_cream", 1, rings=2)
    for k in range(5):   # a cut line of knot marks on it
        x = -0.3 + k * 0.15
        strip(p, (x - 0.03, 1.84), (x + 0.03, 1.9), 0.012, 0.057, "dark", 1)
    for i in range(8):
        cx = -0.6 + (i % 4) * 0.4
        cy = 1.58 - (i // 4) * 0.4
        disc(p, (cx, cy, 0.022), 0.015, 0.03, (0, 0, 1), "wood_dark", 2, sides=5)
        disc(p, (cx, cy, 0.035), 0.11, 0.03, (0, 0, 1), "gold" if i < 3 else "iron", 1 if i < 3 else 2, sides=10)
    return p.finish()


def cosmetics():
    """Chest (lid open, gold in it), a bronze mirror on its stand, a putter
    rack, and the shelf of won rune stones above."""
    p = Piece("cosmetics")
    # chest body: a planked box with iron bands
    beam(p, (-0.45, 0.26, 0.0), (0.45, 0.26, 0.0), 0.55, 0.5, "wood", 1, rings=2, wobble=0.0, even=True)
    for y in (0.14, 0.27, 0.4):
        strip(p, (-0.44, y), (0.44, y), 0.008, 0.277, "dark", 1)
    for sx in (-0.33, 0.33):
        beam(p, (sx, 0.26, -0.29), (sx, 0.26, 0.29), 0.06, 0.53, "iron", 1, rings=2, wobble=0.0, even=True)
    disc(p, (0.0, 0.42, 0.28), 0.05, 0.02, (0, 0, 1), "iron", 1, sides=6)
    a = math.radians(20)
    hinge = Vector((0, 0.51, -0.275))
    up = Vector((0, math.cos(a), -math.sin(a)))
    beam(p, tuple(hinge + up * 0.02), tuple(hinge + up * 0.57), 0.9, 0.07, "wood", 0, rings=2, wobble=0.0)
    for sx in (-0.33, 0.33):
        beam(p, tuple(hinge + up * 0.02 + Vector((sx, 0, 0.0))), tuple(hinge + up * 0.58 + Vector((sx, 0, 0))), 0.06, 0.085, "iron", 1, rings=2, wobble=0.0)
    for _ in range(9):
        rock(p, (rng.uniform(-0.34, 0.34), 0.5, rng.uniform(-0.18, 0.18)), rng.uniform(0.06, 0.1), 0.05, "gold", rng.choice([0, 1]))
    for _ in range(5):
        disc(p, (rng.uniform(-0.3, 0.3), 0.55, rng.uniform(-0.15, 0.15)), 0.035, 0.008,
             (rng.uniform(-0.4, 0.4), 1, rng.uniform(-0.4, 0.4)), "gold", 0, sides=7)
    # the mirror
    f, n = turn((-1.15, 0, -0.25), 0.35)
    for sx in (-0.36, 0.36):
        beam(p, f((sx, 0.0, 0.0)), f((sx, 1.82, 0.0)), 0.07, 0.07, "wood_dark", 1, rings=3)
        beam(p, f((sx, 0.04, -0.2)), f((sx, 0.04, 0.22)), 0.08, 0.07, "wood_dark", 2, rings=2)
    beam(p, f((-0.42, 1.8, 0.0)), f((0.42, 1.8, 0.0)), 0.07, 0.08, "wood_dark", 1, rings=2)
    pts = []
    for k in range(10):
        t = math.tau * k / 10
        pts.append((math.cos(t) * 0.27, 1.0 + math.sin(t) * 0.66))
    for k in range(10):
        q0, q1 = pts[k], pts[(k + 1) % 10]
        beam(p, f((q0[0], q0[1], 0.0)), f((q1[0], q1[1], 0.0)), 0.06, 0.05, "wood", 2, rings=2, wobble=0.0)
    p.face([f((q[0] * 0.95, 1.0 + (q[1] - 1.0) * 0.95, 0.012)) for q in pts], "iron", 0, n((0, 0, 1)))
    p.face([f((q[0] * 0.95, 1.0 + (q[1] - 1.0) * 0.95, -0.012)) for q in pts], "wood_dark", 2, n((0, 0, -1)))
    for sx in (-0.33, 0.33):    # pegs holding it
        beam(p, f((sx * 0.85, 1.0, -0.03)), f((sx, 1.0, 0.0)), 0.03, 0.03, "wood_dark", 2, rings=2)
    # the putter rack
    f, n = turn((1.2, 0, -0.3), -0.35)
    for sx in (-0.5, 0.5):
        log(p, f((sx, 0.0, 0.0)), 1.3, 0.045, 0.04, "wood_dark", 1, sides=6)
    beam(p, f((-0.56, 1.2, 0.0)), f((0.56, 1.2, 0.0)), 0.1, 0.07, "wood_dark", 1, rings=2)
    beam(p, f((-0.56, 0.08, 0.12)), f((0.56, 0.08, 0.12)), 0.34, 0.07, "wood_dark", 2, rings=2)
    for i in range(4):
        x = -0.36 + i * 0.24
        bot = Vector((x, 0.14, 0.24))
        top = Vector((x, 1.23, 0.06))
        beam(p, f(bot), f(top), 0.022, 0.022, "iron" if i % 2 else "wood", 0, rings=2, wobble=0.0)
        beam(p, f(top - (top - bot).normalized() * 0.25), f(top + Vector((0, 0.03, 0))), 0.034, 0.034, "fur", 3, rings=2, wobble=0.0)
        beam(p, f(bot + Vector((-0.02, -0.02, 0.0))), f(bot + Vector((0.11, -0.03, 0.0))), 0.04, 0.035, "gold" if i == 1 else "iron", 1, rings=2, wobble=0.0)
    # the shelf of rune stones
    for sx in (-1.25, 1.25):
        log(p, (sx, 0.0, -0.8), 1.94, 0.05, 0.045, "wood_dark", 1, sides=6)
        beam(p, (sx, 1.6, -0.8), (sx * 0.86, 1.92, -0.8), 0.05, 0.05, "wood_dark", 2, rings=2)
    beam(p, (-1.38, 1.95, -0.8), (1.38, 1.95, -0.8), 0.24, 0.06, "wood", 1, rings=3, sag=0.012)
    for i in range(5):
        q = (-0.9 + i * 0.45, 1.98, -0.8)
        standing_stone(p, q, 0.22, 0.15, 0.08, "rune" if i < 2 else "stone", (1, 2), slant=0.2)
        if i < 2:
            cut_strip(p, (q[0], 2.04), (q[0], 2.13), 0.018, -0.8 + 0.04, "gold", 0)
    return p.finish()


def options_post():
    """A carved post on a stone, a small board with three turned knobs, a
    drinking horn hanging off it on a cord."""
    p = Piece("options_post")
    rock(p, (0, 0.0, 0), 0.2, 0.14, "stone", 1, squash=0.8)
    log(p, (0, 0.0, 0), 1.62, 0.075, 0.065, "wood_dark", 1, bands=[(0.35, 0.06), (1.0, 0.04)], sides=7)
    lathe(p, (0, 1.6, 0), [(0.0, 0.07, False), (0.05, 0.085, False), (0.09, 0.06, True), (0.13, 0.05, False), (0.18, 0.0, False)],
          sides=7, key="wood_dark", tone=1)
    beam(p, (-0.38, 1.3, 0.1), (0.38, 1.3, 0.1), 0.05, 0.5, "wood", 1, rings=2, wobble=0.0)
    for y in (1.06, 1.54):
        beam(p, (-0.4, y, 0.13), (0.4, y, 0.13), 0.03, 0.04, "wood_dark", 2, rings=2, wobble=0.0)
    for i in range(3):
        x = -0.22 + i * 0.22
        disc(p, (x, 1.3, 0.125), 0.075, 0.03, (0, 0, 1), "wood_dark", 2, sides=8)
        disc(p, (x, 1.3, 0.15), 0.055, 0.04, (0, 0, 1), "gold" if i == 1 else "iron", 1, sides=8)
        strip(p, (x, 1.3), (x, 1.345), 0.012, 0.192, "dark", 1)   # pointer notch
    # the horn: a curved cone on a cord from a peg
    beam(p, (0.4, 1.45, 0.1), (0.48, 1.45, 0.1), 0.025, 0.025, "wood_dark", 2, rings=2)
    beam(p, (0.47, 1.44, 0.1), (0.5, 1.28, 0.1), 0.01, 0.01, "fur", 3, rings=2, wobble=0.0)
    rings, mats = [], []
    steps = 7
    prev = None
    for k in range(steps + 1):
        t = k / steps
        ang = -0.6 + t * 2.2
        c = Vector((0.5 + math.sin(ang) * 0.16, 1.18 - math.cos(ang) * 0.16 + 0.06, 0.12))
        nxt = Vector((0.5 + math.sin(ang + 0.05) * 0.16, 1.18 - math.cos(ang + 0.05) * 0.16 + 0.06, 0.12))
        d = (nxt - c).normalized()
        side, up = frame_of(d)
        r = 0.055 * (1 - t) + 0.006
        rings.append([tuple(c + (side * math.cos(math.tau * j / 7) + up * math.sin(math.tau * j / 7)) * r) for j in range(7)])
        mats.append(("iron", 1) if k == 0 else (("rune", 3) if k >= steps - 1 else ("bone", rng.choice([0, 1]))))
    p.loft(rings, mats)
    return p.finish()


# ------------------------------------------------------------ hall dressing

TORCH_X = (-2.95, 2.95)


def hall_torches():
    """The torch brackets by the door: an iron wall plate and arm, a wooden
    torch wound with tarred cloth, an iron cage at the top for the fire."""
    p = Piece("hall_torches")
    for sx in TORCH_X:
        q = Vector((sx, 1.9, HL - 0.3))
        plate = q + Vector((0, -0.55, 0.26))
        beam(p, tuple(plate + Vector((0, -0.09, 0))), tuple(plate + Vector((0, 0.09, 0))), 0.1, 0.02, "iron", 2, rings=2, wobble=0.0)
        for dy in (-0.06, 0.06):
            disc(p, tuple(plate + Vector((0, dy, -0.01))), 0.012, 0.03, (0, 0, -1), "iron", 1, sides=5)
        beam(p, tuple(plate + Vector((0, 0.0, -0.02))), tuple(plate + Vector((0, 0.02, -0.16))), 0.03, 0.03, "iron", 1, rings=2, wobble=0.0)
        bot = q + Vector((0, -0.62, 0.12))
        top = q + Vector((0, -0.14, 0.0))
        beam(p, tuple(bot), tuple(top), 0.05, 0.05, "wood_dark", 1, rings=3, wobble=0.004)
        dd = (top - bot).normalized()
        for k in range(3):
            c = top - dd * (0.08 + k * 0.05)
            beam(p, tuple(c - dd * 0.02), tuple(c + dd * 0.02), 0.07, 0.07, "fur", 3 if k else 2, rings=2, wobble=0.0)
        # ring round the torch at the arm
        ring_c = q + Vector((0, -0.46, 0.08))
        disc(p, tuple(ring_c - dd * 0.015), 0.045, 0.03, tuple(dd), "iron", 2, sides=6)
        # the cage
        for k in range(6):
            a = math.tau * k / 6
            b0 = q + Vector((math.cos(a) * 0.035, -0.14, math.sin(a) * 0.035))
            b1 = q + Vector((math.cos(a) * 0.12, 0.03, math.sin(a) * 0.12))
            beam(p, tuple(b0), tuple(b1), 0.014, 0.014, "iron", 1, rings=2, wobble=0.0)
        disc(p, tuple(q + Vector((0, 0.015, 0))), 0.125, 0.015, (0, 1, 0), "iron", 2, sides=8)
    return p.finish()


NAVE_X = 2.5


def banner(p, f, n, w, h, tone_set=(1, 2)):
    """A hanging cloth with a woven border, pleats, a knot emblem and a
    swallow tail, on a pole with turned ends and a cord."""
    beam(p, f((-w / 2 - 0.15, -0.06, 0.2)), f((w / 2 + 0.15, -0.06, 0.2)), 0.045, 0.045, "wood_dark", 1, rings=3, wobble=0.004)
    for sx in (-1, 1):
        disc(p, f((sx * (w / 2 + 0.15), -0.06, 0.2)), 0.04, 0.05, n((sx, 0, 0)), "wood_dark", 2, sides=6)
        beam(p, f((sx * (w / 2 + 0.1), -0.06, 0.2)), f((0, 0.25, 0.05)), 0.008, 0.008, "fur", 3, rings=2, wobble=0.0)
    rows, cols = 12, 6
    pts = []
    for j in range(rows + 1):
        row = []
        y = -0.08 - h * j / rows
        for i in range(cols + 1):
            x = -w / 2 + w * i / cols
            pleat = (0.03 if i % 2 else -0.01) * (0.6 + 0.4 * j / rows)
            sway = math.sin(j * 0.7 + 0.4) * 0.02 * (j / rows)
            row.append((x, y, 0.22 + pleat + sway))
        pts.append(row)
    for j in range(rows):
        for i in range(cols):
            a, b, c, d = pts[j][i], pts[j][i + 1], pts[j + 1][i + 1], pts[j + 1][i]
            if j == 0 or j == rows - 1:
                key, tone = "gold", 2
            elif j in (2, rows - 3):
                key, tone = "paint_cream", 2
            else:
                key, tone = "cloth", tone_set[i % 2]
            p.face([f(a), f(b), f(c), f(d)], key, tone, n((0, 0, 1)))
            p.face([f(a), f(d), f(c), f(b)], "cloth", 3, n((0, 0, -1)))
    last = pts[rows]
    mid = (0, -0.08 - h - 0.12, 0.22)
    for half in (last[:cols // 2 + 1], last[cols // 2:]):
        tip = ((half[0][0] + half[-1][0]) / 2, -0.08 - h - 0.34, 0.24)
        for i in range(len(half) - 1):
            p.face([f(half[i]), f(half[i + 1]), f(tip)], "cloth", tone_set[i % 2], n((0, 0, 1)))
            p.face([f(half[i + 1]), f(half[i]), f(tip)], "cloth", 3, n((0, 0, -1)))


def shield(p, f, n, r, ka, kb):
    """A round board shield: planks painted in two colours, a rawhide-iron
    rim, a domed boss, hung on a peg."""
    sides = 14
    rim = []
    inner = []
    for s_ in range(sides):
        t = math.tau * s_ / sides
        rim.append((math.cos(t) * r, math.sin(t) * r, 0.0))
        inner.append((math.cos(t) * r * 0.88, math.sin(t) * r * 0.88, 0.018))
    centre = (0.0, 0.0, 0.035)
    for s_ in range(sides):
        k = (s_ + 1) % sides
        key = ka if (s_ * 4 // sides) % 2 == 0 else kb
        p.face([f(centre), f(inner[s_]), f(inner[k])], key, 1, n((0, 0, 1)))
        p.face([f(inner[s_]), f(rim[s_]), f(rim[k]), f(inner[k])], "iron", 2, n((0, 0, 1)))
        back = [(q[0], q[1], -0.03) for q in (rim[s_], rim[k])]
        p.face([f(rim[s_]), f(back[0]), f(back[1]), f(rim[k])], "wood_dark", 2)
    p.face([f((q[0], q[1], -0.03)) for q in rim], "wood_dark", 2, n((0, 0, -1)))
    # plank seams
    for x in (-r * 0.33, r * 0.33):
        hh = math.sqrt(max(0.0, (r * 0.86) ** 2 - x * x))
        strip(p, (x, -hh), (x, hh), 0.008, 0.024, "dark", 1, f, n)
    disc(p, f((0, 0, 0.03)), 0.075, 0.04, n((0, 0, 1)), "iron", 1, sides=8)


def hall_banners():
    """The banners on the nave posts and the shields on the end posts,
    hung once the roof is mended."""
    p = Piece("hall_banners")
    for z in (-2.0, 2.0):
        for side in (-1, 1):
            f, n = turn((side * (NAVE_X + 0.05), 3.9, z), -side * math.pi / 2)
            banner(p, f, n, 0.8, 1.6, (1, 2) if z < 0 else (2, 1))
    cols = [("paint_blue", "paint_cream"), ("paint_red", "paint_black"), ("paint_cream", "paint_red"), ("paint_black", "paint_cream")]
    i = 0
    for z in (-6.0, 6.0):
        for side in (-1, 1):
            ka, kb = cols[i % 4]
            i += 1
            f, n = turn((side * (NAVE_X - 0.2), 2.6, z), -side * math.pi / 2)
            shield(p, f, n, 0.34, ka, kb)
    return p.finish()


# ------------------------------------------------------------ build

BUILDERS = {
    "table_head": lambda: table_part("table_head", *PARTS["table_head"]),
    "table_part1": lambda: table_part("table_part1", *PARTS["table_part1"]),
    "table_part2": lambda: table_part("table_part2", *PARTS["table_part2"]),
    "table_wreck1": lambda: table_wreck("table_wreck1", -2.0, -3.7),
    "table_wreck2": lambda: table_wreck("table_wreck2", -3.7, -TABLE_LEN),
    "table_second": lambda: table_part("table_second", SECOND_Z0, SECOND_Z1,
                                       [SECOND_Z0 - 0.4, (SECOND_Z0 + SECOND_Z1) / 2, SECOND_Z1 + 0.4]),
    "hearth": hearth,
    "hearth_cold": lambda: hearth_logs(False),
    "hearth_fire": lambda: hearth_logs(True),
    "mead_barrels": mead_barrels,
    "hall_floor": hall_floor,
    "continue_stone": continue_stone,
    "guest_stone": guest_stone,
    "challenge_board": challenge_board,
    "cosmetics": cosmetics,
    "options_post": options_post,
    "hall_torches": hall_torches,
    "hall_banners": hall_banners,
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
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.path.dirname(__file__), "hub_props.blend"))
