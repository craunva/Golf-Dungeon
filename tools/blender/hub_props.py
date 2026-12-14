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
