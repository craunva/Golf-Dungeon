"""Buildings and hero pieces of Holly Haven, the village of the Christmas bonus
chapter "The Longest Night". Built with the kit in yule_props.py and run by
yule_build.py. Every building is one closed model in Godot coordinates, its
front to -Z and its origin on the ground at the middle of its footprint.

Houses share one frame (House): stone plinth, walls in one of four styles
(plaster and timber, log, painted plank, stone), a shingled roof under snow,
and windows and doors set into the walls as separate parts. Lit window panes
and candle flames are the only glow.
"""
import math

import bmesh
from mathutils import Vector

import hall
import yule_props as yp
from hall import Piece, beam
from yule_props import (ball, bar, bauble, bow, box, gem, candle, candy_cane, cbox, cone, drift, garland, gable_roof, icicles, lantern_head,
                        logs_stack, pillow, ribbon_box, ring, round_box, snow_on_bar, stamp, star, stick, swag, tones_by_normal,
                        tube, wreath)

rng = hall.rng
TAU = math.tau
PI = math.pi


# ================================================================ parts

def arch_pts(w, h, n=4):
    """The outline of an arched opening w wide and h high, from its bottom
    left corner over the top to its bottom right (x, y)."""
    hs = h - w / 2
    pts = [(-w / 2, 0.0)]
    for i in range(n + 1):
        a = PI - PI * i / n
        pts.append((math.cos(a) * w / 2, hs + math.sin(a) * w / 2))
    pts.append((w / 2, 0.0))
    return pts


def window(q, w, h, lit=True, shutters=None, frame="paint_cream", arch=False, sill=True, curtains="paint_red", cross=True, sill_key="stone"):
    """A window facing -Z, its sill at the origin: a lit pane, a frame and
    glazing bars, curtains drawn back, a snowy sill and (if a colour is
    given) a pair of board shutters."""
    z = -0.025
    out = arch_pts(w, h) if arch else [(-w / 2, 0.0), (-w / 2, h), (w / 2, h), (w / 2, 0.0)]
    q.face([(x, y, z) for x, y in out], "flame_core" if lit else "paint_blue", 0 if lit else 3, (0, 0, -1))
    top = h - (w / 2 if arch else 0.0)
    if curtains and lit:
        for sx in (-1, 1):
            q.face([(sx * w / 2, top, z - 0.006), (sx * w / 2, h * 0.28, z - 0.006), (sx * w * 0.3, h * 0.42, z - 0.006), (sx * w * 0.12, top, z - 0.006)],
                   curtains, 1, (0, 0, -1))
    ft = min(0.075, w * 0.11)
    loop = out + [out[0]]
    for a, b in zip(loop[:-1], loop[1:]):
        bar(q, (a[0], a[1], -0.05), (b[0], b[1], -0.05), 0.07, ft, frame, 1)
    if cross:
        bar(q, (0, 0, -0.045), (0, h - ft / 2, -0.045), 0.04, ft * 0.5, frame, 1)
        bar(q, (-w / 2, top * 0.58, -0.045), (w / 2, top * 0.58, -0.045), 0.04, ft * 0.5, frame, 1)
    if sill:
        box(q, (0, -0.09, -0.1), (w + 0.26, 0.08, 0.22), sill_key, 1)
        snow_on_bar(q, (-w / 2 - 0.1, -0.01, -0.11), (w / 2 + 0.1, -0.01, -0.11), 0.2, 0.07)
    if shutters:
        sw = w * 0.44
        for sx in (-1, 1):
            cx = sx * (w / 2 + sw / 2 + 0.06)
            box(q, (cx, 0.0, -0.05), (sw, h, 0.045), shutters, 1, yaw=sx * 0.1)
            for y in (h * 0.2, h * 0.8):
                bar(q, (cx - sw / 2 + 0.03, y, -0.09), (cx + sw / 2 - 0.03, y, -0.09), 0.02, 0.07, shutters, 2)


def round_window(q, r, lit=True, frame="paint_cream", n=10):
    """A round window facing -Z, centred on the origin."""
    pts = [(math.cos(TAU * i / n) * r, math.sin(TAU * i / n) * r) for i in range(n)]
    q.face([(x, y, -0.025) for x, y in pts], "flame_core" if lit else "paint_blue", 0 if lit else 3, (0, 0, -1))
    tube(q, [(x, y, -0.05) for x, y in pts + [pts[0]]], r * 0.14, frame, 1, sides=4, caps=False, plane=(0, 0, 1))
    bar(q, (-r, 0, -0.045), (r, 0, -0.045), 0.04, r * 0.1, frame, 1)
    bar(q, (0, -r, -0.045), (0, r, -0.045), 0.04, r * 0.1, frame, 1)


def door(q, w, h, key="paint_red", arch=False, double=False, frame="wood_dark", wreath_r=0.2, step_h=0.3, handle="gold", strap="iron"):
    """A plank door facing -Z, its threshold at the origin: uneven boards,
    strap hinges, a handle, a heavy frame, a stone step and a wreath."""
    n = max(4, int(w / 0.19))
    hs = h - w / 2 if arch else h

    def top_at(x):
        return hs + math.sqrt(max(0.0, (w / 2) ** 2 - x * x)) if arch else h
    for i in range(n):
        xm = -w / 2 + w * (i + 0.5) / n
        bar(q, (xm, 0.02, -0.04), (xm, top_at(xm) - 0.01, -0.04), 0.05, w / n - 0.012, key, 1 if i % 2 else 2)
    for y in (hs * 0.22, hs * 0.82):
        bar(q, (-w / 2 + 0.04, y, -0.075), (w / 2 - 0.04, y, -0.075), 0.016, 0.075, strap, 1)
    if double:
        bar(q, (0, 0.02, -0.07), (0, top_at(0) - 0.02, -0.07), 0.012, 0.03, "dark", 1)
        for sx in (-1, 1):
            gem(q, (sx * 0.1, hs * 0.5, -0.09), 0.045, handle, 1)
    else:
        gem(q, (w / 2 - 0.13, hs * 0.5, -0.09), 0.045, handle, 1)
    for sx in (-1, 1):
        beam(q, (sx * (w / 2 + 0.07), 0, -0.04), (sx * (w / 2 + 0.07), hs, -0.04), 0.16, 0.14, frame, 1, wobble=0.0, rings=2, even=True)
    if arch:
        pts = [(x * (w + 0.14) / w, y + (0.0 if i in (0, len(arch_pts(w, h)) - 1) else 0.07), -0.04) for i, (x, y) in enumerate(arch_pts(w, h))][1:-1]
        tube(q, pts, 0.075, frame, 1, sides=5, plane=(0, 0, 1))
    else:
        beam(q, (-w / 2 - 0.2, h + 0.07, -0.04), (w / 2 + 0.2, h + 0.07, -0.04), 0.16, 0.14, frame, 1, wobble=0.0, rings=2, even=True)
        snow_on_bar(q, (-w / 2 - 0.18, h + 0.14, -0.05), (w / 2 + 0.18, h + 0.14, -0.05), 0.16, 0.07)
    if step_h > 0:
        cbox(q, (0, -step_h, -0.4), (w + 0.6, step_h, 0.7), "flag", 1, ch=0.03)
        pillow(q, (-(w / 2 + 0.12), 0.0, -0.45), 0.34, 0.5, 0.08, n=7)
    if wreath_r > 0:
        if double:
            for sx in (-1, 1):
                wreath(q, (sx * w / 4, hs * 0.66, -0.09), wreath_r)
        else:
            wreath(q, (0, hs * 0.68, -0.09), wreath_r)


def wall_lantern(q, s=0.22, lit=True):
    """A lantern on an iron bracket, the bracket's root at the origin."""
    tube(q, [(0, -0.1, 0), (0, 0.1, -0.16), (0, 0.16, -0.34)], 0.018, "iron", 1, sides=4)
    tube(q, [(0, -0.3, 0), (0, 0.0, -0.14)], 0.012, "iron", 2, sides=4)
    lantern_head(q, (0, 0.15, -0.34), s, lit)


def smoke(p, c, n=4, r=0.16):
    """Puffs of chimney smoke rising and drifting from c."""
    x, y, z = c
    for i in range(n):
        ball(p, (x + i * 0.16 + rng.uniform(-0.05, 0.05), y + 0.25 + i * 0.36, z + rng.uniform(-0.06, 0.06)), r * (1.0 + i * 0.3), "snow", 2, sub=1, jit=0.04)


def light_string(p, pts, r=0.045, keys=("paint_red", "flame_core", "pine", "flame", "paint_blue", "flame_core")):
    """Fairy lights: a thin wire through pts with a bulb at every point."""
    tube(p, pts, 0.008, "dark", 1, sides=3)
    for i, q in enumerate(pts):
        gem(p, (q[0], q[1] - r * 1.2, q[2]), r * 1.15, keys[i % len(keys)], 0)


def barrel(p, c, r=0.3, h=0.75, snow=True):
    hall.lathe(p, c, [(0.0, r * 0.82, False), (h * 0.3, r, False), (h * 0.7, r, False), (h, r * 0.82, False)], sides=10, key="wood", tone=1)
    for y in (h * 0.18, h * 0.82):
        hall.lathe(p, (c[0], c[1] + y - 0.02, c[2]), [(0.0, r * 0.93, False), (0.045, r * 0.93, False)], sides=10, key="iron", tone=1)
    if snow:
        pillow(p, (c[0], c[1] + h, c[2]), r * 1.6, r * 1.6, 0.1, n=9)


def sack(p, c, r=0.3, key="sack"):
    ball(p, (c[0], c[1] + r * 0.75, c[2]), r, key, 1, sub=2, sy=0.95, jit=0.04)
    cone(p, (c[0], c[1] + r * 1.5, c[2]), r * 0.28, r * 0.5, key, 0, sides=6)
    tube(p, ring((c[0], 0, c[2]), r * 0.22, c[1] + r * 1.52, 6) + [ring((c[0], 0, c[2]), r * 0.22, c[1] + r * 1.52, 6)[0]], r * 0.05, "paint_red", 1, sides=3, caps=False)


class House:
    """The frame of one building: w along X (its ridge), d along Z, walls
    wall_h high over the ground, the ridge roof_h above that."""
    YAW = {"front": 0.0, "left": PI / 2, "right": -PI / 2, "back": PI}

    def __init__(self, p, w, d, wall_h, roof_h, plinth=0.3, ov=0.35, eo=0.42):
        self.p, self.w, self.d, self.wall_h, self.roof_h, self.plinth, self.ov, self.eo = p, w, d, wall_h, roof_h, plinth, ov, eo
        self.slope = roof_h / (d / 2)
        self.half = d / 2 + eo
        self.eave_y = wall_h - eo * self.slope
        self.ridge_y = wall_h + roof_h

    def at(self, side, u, y, out=0.0):
        """A point on a wall: u along it from its middle, y up, `out` proud."""
        a = self.YAW[side]
        x, z = u, -out
        cx, cz = {"front": (0, -self.d / 2), "back": (0, self.d / 2), "left": (-self.w / 2, 0), "right": (self.w / 2, 0)}[side]
        return (cx + x * math.cos(a) + z * math.sin(a), y, cz - x * math.sin(a) + z * math.cos(a))

    def put(self, side, u, y, build, out=0.0):
        stamp(self.p, build, self.YAW[side], self.at(side, u, y, out))

    def span(self, side):
        return self.w if side in ("front", "back") else self.d

    def roof_y(self, z):
        return self.ridge_y - abs(z) * self.slope

    def walls(self, key, tone=1, gable=None):
        p, w, d, h = self.p, self.w, self.d, self.wall_h
        for sz in (-1, 1):
            p.face([(-w / 2, 0, sz * d / 2), (w / 2, 0, sz * d / 2), (w / 2, h, sz * d / 2), (-w / 2, h, sz * d / 2)], key, tone, (0, 0, sz))
        for sx in (-1, 1):
            x = sx * w / 2
            p.face([(x, 0, -d / 2), (x, 0, d / 2), (x, h, d / 2), (x, h, -d / 2)], key, tone, (sx, 0, 0))
            gk = gable or (key, tone)
            p.face([(x, h, -d / 2), (x, h, d / 2), (x, self.ridge_y, 0)], gk[0], gk[1], (sx, 0, 0))

    def plinth_band(self, key="stone", stones=10):
        p, w, d, h = self.p, self.w, self.d, self.plinth
        for sz in (-1, 1):
            cbox(p, (0, 0, sz * d / 2), (w + 0.2, h, 0.2), key, 2, ch=0.03)
        for sx in (-1, 1):
            cbox(p, (sx * w / 2, 0, 0), (0.2, h, d + 0.2), key, 2, ch=0.03)
        for i in range(stones):
            side = ("front", "front", "left", "right", "back")[i % 5]
            q = self.at(side, rng.uniform(-0.45, 0.45) * self.span(side), rng.uniform(0.08, h - 0.06), 0.09)
            hall.rock(p, q, rng.uniform(0.12, 0.2), rng.uniform(0.08, 0.12), key, 1)

    def tim(self, side, a, b, t=0.15, key="wood_dark", tone=1):
        """A square timber on a wall from a = (u, y) to b, half let in."""
        return bar(self.p, self.at(side, a[0], a[1], 0.0), self.at(side, b[0], b[1], 0.0), t, t, key, tone)

    def frame(self, key="wood_dark", posts=3, braces=True, rail=None):
        """Timber framing: corner and wall posts, plates, braces, and a king
        post and collar in each gable."""
        h, pl = self.wall_h, self.plinth
        for side in ("front", "back", "left", "right"):
            s = self.span(side) / 2
            self.tim(side, (-s, pl + 0.07), (s, pl + 0.07), key=key)
            self.tim(side, (-s, h - 0.07), (s, h - 0.07), key=key)
            n = posts if side in ("front", "back") else 2
            for i in range(n + 1):
                u = -s + 2 * s * i / n
                self.tim(side, (u, pl), (u, h), key=key, tone=1 if i in (0, n) else 2)
            if rail:
                self.tim(side, (-s, rail), (s, rail), t=0.11, key=key, tone=2)
            if braces:
                for sx in (-1, 1):
                    self.tim(side, (sx * s, h - 0.75), (sx * (s - 0.75), h - 0.07), t=0.1, key=key, tone=2)
        for side in ("left", "right"):
            s = self.d / 2
            self.tim(side, (0, h), (0, self.ridge_y - 0.25), key=key, tone=2)
            for sx in (-1, 1):
                self.tim(side, (sx * s * 0.5, h), (0, h + self.roof_h * 0.5), t=0.1, key=key, tone=2)

    def logs(self, r=0.145, key="wood"):
        """Walls of round logs, notched over each other at the corners, with
        boarded gables."""
        p, w, d = self.p, self.w, self.d
        rows = int((self.wall_h - self.plinth) / (r * 1.85))
        for i in range(rows):
            y = self.plinth + r + i * r * 1.85
            for sz in (-1, 1):
                ex = rng.uniform(0.18, 0.3)
                fs = tube(p, [(-w / 2 - ex, y, sz * d / 2), (w / 2 + ex, y, sz * d / 2)], r * rng.uniform(0.93, 1.05), key, 1 + (i % 2), sides=7)
                for f in fs[-2:]:
                    f.material_index = p.mi(key, 0)
            for sx in (-1, 1):
                ex = rng.uniform(0.18, 0.3)
                fs = tube(p, [(sx * w / 2, y + r * 0.92, -d / 2 - ex), (sx * w / 2, y + r * 0.92, d / 2 + ex)], r * rng.uniform(0.93, 1.05), key, 2 - (i % 2), sides=7)
                for f in fs[-2:]:
                    f.material_index = p.mi(key, 0)
        for side in ("left", "right"):
            n = int(self.d / 0.45)
            for i in range(1, n):
                u = -self.d / 2 + self.d * i / n
                self.tim(side, (u, self.wall_h), (u, self.roof_y(u) - 0.05), t=0.05, key="wood_dark", tone=2)

    def battens(self, key="paint_cream", every=0.55, corner=0.2):
        """Board-and-batten walls: thin strips up the wall and wide corner
        boards and a frieze under the eaves."""
        for side in ("front", "back", "left", "right"):
            s = self.span(side) / 2
            n = int(2 * s / every)
            for i in range(1, n):
                u = -s + 2 * s * i / n
                top = self.wall_h if side in ("front", "back") else self.roof_y(u) - 0.04
                self.tim(side, (u, self.plinth), (u, top), t=0.05, key=key, tone=2)
            for sx in (-1, 1):
                self.tim(side, (sx * (s - corner / 2 + 0.03), self.plinth), (sx * (s - corner / 2 + 0.03), self.wall_h), t=corner, key=key, tone=1)
            self.tim(side, (-s, self.wall_h - 0.08), (s, self.wall_h - 0.08), t=0.16, key=key, tone=1)

    def stones(self, count=24, key="stone"):
        """Proud stones scattered over a stone wall."""
        for i in range(count):
            side = ("front", "left", "right", "back", "left")[i % 5]
            u = rng.uniform(-0.46, 0.46) * self.span(side)
            q = self.at(side, u, rng.uniform(self.plinth + 0.2, self.wall_h - 0.2), 0.02)
            hall.rock(self.p, q, rng.uniform(0.16, 0.3), rng.uniform(0.1, 0.16), key, rng.choice((0, 1, 2)), squash=0.5)

    def roof(self, key="wood_dark", courses=6, cols=7, thick=0.2, cover=1.0, tones=(1, 2, 2), icicle_count=7):
        gable_roof(self.p, -self.w / 2 - self.ov, self.w / 2 + self.ov, self.ridge_y, self.eave_y, self.half, key, courses, cols, thick, cover, tones=tones)
        if icicle_count:
            for sz in (-1, 1):
                icicles(self.p, -self.w / 2, self.w / 2, self.eave_y - 0.03, sz * (self.half + 0.06), icicle_count, length=0.3)

    def chimney(self, x, z, top=None, size=0.65, base_y=None, key="stone", smoking=True):
        p = self.p
        top = self.ridge_y + 0.7 if top is None else top
        base_y = self.roof_y(z) - 0.5 if base_y is None else base_y
        cbox(p, (x, base_y, z), (size, top - base_y, size), key, 1, ch=0.04, taper=0.92)
        for i in range(5):
            a = rng.uniform(0, TAU)
            yy = rng.uniform(max(base_y, self.roof_y(z)) + 0.2, top - 0.15)
            hall.rock(p, (x + math.cos(a) * size * 0.44, yy, z + math.sin(a) * size * 0.44), 0.13, 0.08, key, rng.choice((0, 2)))
        cbox(p, (x, top, z), (size + 0.12, 0.1, size + 0.12), "flag", 1, ch=0.03)
        hall.lathe(p, (x, top + 0.1, z), [(0.0, size * 0.2, False), (0.22, size * 0.17, False), (0.26, size * 0.21, False)], sides=7, key="clay", tone=1)
        pillow(p, (x - size * 0.12, top + 0.1, z + size * 0.1), size * 0.9, size * 0.9, 0.13, n=9)
        if smoking:
            smoke(p, (x, top + 0.3, z))

    def eave_garland(self, side="front", swags=3, y=None, bows=True, inset=0.3, sag=0.3, baubles=True):
        y = self.wall_h - 0.12 if y is None else y
        s = self.span(side) / 2 - inset
        for i in range(swags):
            u0, u1 = -s + 2 * s * i / swags, -s + 2 * s * (i + 1) / swags
            pts = swag(self.at(side, u0, y, 0.13), self.at(side, u1, y, 0.13), sag, n=6)
            garland(self.p, pts, r=0.06, baubles=[(1, "paint_red"), (3, "gold"), (5, "paint_red")] if baubles else (), sides=5)
        if bows:
            for i in range(0, swags + 1, 2 if swags > 2 else 1):
                u = -s + 2 * s * i / swags
                stamp(self.p, lambda q: bow(q, (0, 0, 0), 0.3), self.YAW[side], self.at(side, u, y, 0.17))

    def drifts(self, count=5):
        for i in range(count):
            side = ("front", "left", "back", "right")[i % 4]
            q = self.at(side, rng.uniform(-0.45, 0.45) * self.span(side), 0, rng.uniform(0.2, 0.5))
            drift(self.p, q, rng.uniform(0.6, 1.1), rng.uniform(0.16, 0.3), sub=1)


def facing_front(name, build):
    """A building whose gable faces the player: built with its ridge along X
    and its show wall on the left, then turned a quarter."""
    p = Piece(name)
    stamp(p, build, -PI / 2, (0, 0, 0))
    return p.finish()


# ================================================================ cottages

def yule_cottage_a():
    """A plaster and timber cottage: red door with a wreath, green shutters,
    a stone chimney up one gable, firewood under the window."""
    p = Piece("yule_cottage_a")
    H = House(p, 5.2, 4.2, 2.35, 2.1)
    H.walls("paint_cream", 1)
    H.plinth_band()
    H.frame(posts=4, rail=None)
    H.roof("wood_dark", courses=6, cols=7, thick=0.22, cover=0.74)
    H.put("front", -1.3, H.plinth, lambda q: door(q, 0.95, 1.85, "paint_red"))
    H.put("front", 1.2, 1.05, lambda q: window(q, 1.15, 0.95, shutters="pine"))
    H.put("front", -0.45, 1.95, lambda q: wall_lantern(q))
    H.put("back", -1.25, 1.05, lambda q: window(q, 0.9, 0.95, shutters="pine"))
    H.put("back", 1.25, 1.05, lambda q: window(q, 0.9, 0.95, shutters="pine"))
    H.put("left", 0.0, 2.75, lambda q: window(q, 0.6, 0.7, sill=True, curtains=None))
    H.put("left", 0.0, 1.05, lambda q: window(q, 0.9, 0.95, shutters="pine"))
    H.chimney(H.w / 2 + 0.25, 0.0, base_y=0.0, size=0.9, top=H.ridge_y + 0.9)
    H.eave_garland("front", swags=4)
    logs_stack(p, (1.2, 0.0, -H.d / 2 - 0.42), 0.5, [5, 4, 3], r=0.1, axis="z")
    pillow(p, (1.2, 0.52, -H.d / 2 - 0.42), 1.0, 0.6, 0.1, n=10)
    H.drifts(5)
    return p.finish()


def yule_cottage_b():
    """A log cabin with a gabled porch over a green door, red shutters, a
    chimney on the ridge, a barrel and a pair of skis by the wall."""
    p = Piece("yule_cottage_b")
    H = House(p, 6.0, 4.4, 2.25, 1.9, eo=0.5)
    H.walls("wood_dark", 3, gable=("wood", 2))
    H.plinth_band(stones=6)
    H.logs()
    H.roof("wood", courses=6, cols=8, thick=0.24, tones=(2, 2, 3))
    H.put("front", 0.5, H.plinth, lambda q: door(q, 1.0, 1.8, "pine", wreath_r=0.22))
    # The porch: two posts and a little roof at right angles to the big one.
    fz = -H.d / 2
    for sx in (-1, 1):
        px = 0.5 + sx * 0.85
        hall.lathe(p, (px, 0, fz - 1.25), [(0.0, 0.11, False), (0.3, 0.09, False), (0.34, 0.11, True), (0.4, 0.11, False), (0.44, 0.075, False), (2.0, 0.07, False)],
                   sides=7, key="wood_dark", tone=1)
        beam(p, (px, 2.0, fz - 1.3), (px, 2.0, fz), 0.12, 0.12, "wood_dark", 1, wobble=0.0, rings=2, even=True)
        beam(p, (px, 1.6, fz - 1.25), (px, 2.0, fz - 0.85), 0.07, 0.07, "wood_dark", 2, wobble=0.0, rings=2, even=True)
    stamp(p, lambda q: gable_roof(q, 0.0, 1.55, 2.85, 2.05, 1.1, "wood", courses=3, cols=3, thick=0.16, tones=(2, 2, 3), stations=5), PI / 2, (0.5, 0, fz + 0.15))
    p.face([(0.5 - 0.95, 2.1, fz - 1.36), (0.5 + 0.95, 2.1, fz - 1.36), (0.5, 2.8, fz - 1.36)], "wood", 1, (0, 0, -1))
    stamp(p, lambda q: star(q, (0, 0, 0), 0.16), 0.0, (0.5, 2.36, fz - 1.4))
    cbox(p, (0.5, 0.0, fz - 0.75), (2.0, 0.18, 1.5), "wood", 2, ch=0.03)
    H.put("front", -1.8, 1.0, lambda q: window(q, 1.1, 0.9, shutters="paint_red", sill_key="wood"))
    H.put("front", 2.35, 1.0, lambda q: window(q, 0.7, 0.9, shutters="paint_red", sill_key="wood"))
    H.put("back", 0.0, 1.0, lambda q: window(q, 1.1, 0.9, shutters="paint_red", sill_key="wood"))
    H.put("right", 0.0, 1.0, lambda q: window(q, 0.9, 0.9, shutters="paint_red", sill_key="wood"))
    H.put("left", 0.0, 2.6, lambda q: round_window(q, 0.3))
    H.put("front", -0.55, 1.95, lambda q: wall_lantern(q))
    H.chimney(-1.4, 0.0, size=0.75)
    barrel(p, (-2.75, 0, fz - 0.5))
    for i, dx in enumerate((0.0, 0.13)):   # skis against the wall
        bar(p, (2.95 + dx, 0.0, fz - 0.45), (2.9 + dx, 1.75, fz - 0.17), 0.02, 0.09, "paint_blue", 1 + i)
    stick(p, (3.2, 0.0, fz - 0.4), (3.15, 1.3, fz - 0.17), 0.012, "wood", 1, sides=4)
    H.drifts(6)
    return p.finish()


def peppermint(q, r, n=10):
    """A peppermint swirl disc facing -Z, centred on the origin."""
    for i in range(n):
        a0, a1 = TAU * i / n, TAU * (i + 1) / n
        q.face([(0, 0, -0.07), (math.cos(a0) * r, math.sin(a0) * r, -0.05), (math.cos(a1) * r, math.sin(a1) * r, -0.05)],
               "paint_red" if i % 2 else "snow", 1, (0, 0, -1))
    tube(q, [(math.cos(TAU * i / n) * r, math.sin(TAU * i / n) * r, -0.04) for i in range(n + 1)], r * 0.1, "snow", 0, sides=4, caps=False, plane=(0, 0, 1))
    q.face([(math.cos(TAU * i / n) * r, math.sin(TAU * i / n) * r, 0.0) for i in range(n)], "snow", 2, (0, 0, 1))


def yule_cottage_gingerbread():
    """The gingerbread house of hole 16: biscuit walls piped with icing, a
    roof thick with icing and gumdrops, peppermint swirls, candy canes at the
    door and lollipops in the garden."""
    p = Piece("yule_cottage_gingerbread")
    H = House(p, 4.6, 3.8, 2.0, 2.4, plinth=0.22, eo=0.5)
    H.walls("clay", 1, gable=("clay", 1))
    for sz in (-1, 1):   # a rounded biscuit edge at every corner
        for sx in (-1, 1):
            tube(p, [(sx * H.w / 2, 0, sz * H.d / 2), (sx * H.w / 2, H.wall_h, sz * H.d / 2)], 0.09, "clay", 2, sides=6)
    H.roof("clay", courses=5, cols=6, thick=0.3, tones=(2, 3, 3), icicle_count=0)
    # Icing: scallops under the eaves, piping along the walls and gables.
    for sz in (-1, 1):
        n = 13
        for i in range(n):
            x = -H.w / 2 - 0.2 + (H.w + 0.4) * (i + 0.5) / n
            gem(p, (x, H.eave_y - 0.05, sz * (H.half + 0.05)), 0.2, "snow", 1)
    for side in ("front", "back"):
        s = H.w / 2 - 0.1
        for y0, amp in ((H.wall_h - 0.3, 0.1), (H.plinth + 0.2, 0.08)):   # zig-zag piping
            pts = [H.at(side, -s + 2 * s * i / 16, y0 + amp * (1 if i % 2 else -1), 0.03) for i in range(17)]
            tube(p, pts, 0.04, "snow", 1, sides=3)
    H.put("front", 0.0, 0.0, lambda q: door(q, 0.9, 1.75, "wood_dark", arch=True, frame="snow", wreath_r=0.0, step_h=0.0, handle="paint_red", strap="snow"))
    for sx in (-1, 1):   # a heart on the door, canes beside it
        ball(p, (sx * 0.075, 1.2, -H.d / 2 - 0.09), 0.085, "paint_red", 1, sub=1)
    cone(p, (0, 1.18, -H.d / 2 - 0.09), 0.14, -0.2, "paint_red", 1, sides=4)
    for sx in (-1, 1):
        candy_cane(p, (sx * 0.85, 0, -H.d / 2 - 0.25), 1.7, 0.07, mirror=-sx)
    for u in (-1.55, 1.55):
        H.put("front", u, 0.85, lambda q: window(q, 0.7, 0.95, frame="snow", arch=True, curtains=None, sill_key="snow"))
    for side in ("left", "right"):
        H.put(side, 0.0, 0.85, lambda q: window(q, 0.7, 0.95, frame="snow", arch=True, curtains=None, sill_key="snow"))
        H.put(side, 0.0, 2.9, lambda q: peppermint(q, 0.38))
    H.put("back", 0.0, 0.85, lambda q: window(q, 0.9, 0.95, frame="snow", arch=True, curtains=None, sill_key="snow"))
    # Gumdrops down both slopes and along the ridge.
    gum = ["paint_red", "pine", "gold", "paint_blue", "cloth", "paint_cream"]
    k = 0
    for sz in (-1, 1):
        for row, zz in enumerate((0.55, 1.2, 1.85)):
            n = 5 if row % 2 == 0 else 4
            for i in range(n):
                x = -H.w / 2 + H.w * (i + 0.5) / n
                ball(p, (x + rng.uniform(-0.12, 0.12), H.roof_y(zz) + 0.4, sz * zz), 0.24, gum[k % len(gum)], 1, sub=1, sy=0.8)
                k += 1
    for i in range(6):
        cone(p, (-H.w / 2 + H.w * (i + 0.5) / 6, H.ridge_y + 0.3, 0), 0.2, 0.42, gum[(i * 2 + 1) % len(gum)], 1, sides=6)
    H.chimney(1.2, 0.5, size=0.55, key="clay", smoking=True)
    # The garden: lollipops and a row of gumdrops along the front.
    for x, hh, rr in ((-2.75, 1.5, 0.34), (2.8, 1.2, 0.28), (-3.3, 0.95, 0.24)):
        z = -H.d / 2 - 0.7 + rng.uniform(-0.3, 0.3)
        stick(p, (x, 0, z), (x, hh, z), 0.03, "snow", 1, sides=5)
        stamp(p, lambda q, rr=rr: peppermint(q, rr), 0.0, (x, hh + rr * 0.9, z))
    for i in range(9):
        x = -2.0 + 4.0 * i / 8
        if abs(x) > 0.75:
            ball(p, (x, 0.02, -H.d / 2 - 0.25), 0.13, gum[i % len(gum)], 1, sub=1, sy=0.9)
    H.drifts(5)
    return p.finish()


# ================================================================ village

def yule_market_stall():
    """A Christmas market stall: a striped awning under snow, a counter of
    loaves, jars and gingerbread, wreaths and a lantern hung from the rail."""
    p = Piece("yule_market_stall")
    W, D = 3.2, 1.7
    for sx in (-1, 1):
        beam(p, (sx * W / 2, 0, D / 2), (sx * W / 2, 2.55, D / 2), 0.12, 0.12, "wood_dark", 1, wobble=0.0, rings=2, even=True)
        beam(p, (sx * W / 2, 0, -D / 2), (sx * W / 2, 2.1, -D / 2), 0.12, 0.12, "wood_dark", 1, wobble=0.0, rings=2, even=True)
        beam(p, (sx * W / 2, 2.55, D / 2 + 0.1), (sx * W / 2, 2.02, -D / 2 - 0.5), 0.08, 0.1, "wood_dark", 2, wobble=0.0, rings=2, even=True)
    beam(p, (-W / 2 - 0.1, 2.1, -D / 2), (W / 2 + 0.1, 2.1, -D / 2), 0.1, 0.1, "wood_dark", 1, wobble=0.0, rings=2, even=True)
    # Counter, its striped skirt and a back wall of boards.
    cbox(p, (0, 0.92, -D / 2 + 0.3), (W + 0.2, 0.08, 0.75), "wood", 1, ch=0.02)
    n = 10
    for i in range(n):
        x0, x1 = -W / 2 + W * i / n, -W / 2 + W * (i + 1) / n
        p.face([(x0, 0.92, -D / 2 - 0.06), (x1, 0.92, -D / 2 - 0.06), (x1, 0.12, -D / 2 - 0.02), (x0, 0.12, -D / 2 - 0.02)],
               "paint_red" if i % 2 else "paint_cream", 1, (0, 0, -1))
    for i in range(7):
        x = -W / 2 + W * (i + 0.5) / 7
        bar(p, (x, 0.05, D / 2), (x, 2.4, D / 2), 0.04, W / 7 - 0.02, "wood", 1 + (i % 2))
    cbox(p, (0, 1.55, D / 2 - 0.2), (W - 0.2, 0.05, 0.35), "wood", 2, ch=0.012)
    # The awning: stripes from the back posts down over the counter, with a
    # scalloped front edge.
    n = 12
    hi, lo = (2.6, D / 2 + 0.12), (2.0, -D / 2 - 0.55)
    for i in range(n):
        x0, x1 = -W / 2 - 0.2 + (W + 0.4) * i / n, -W / 2 - 0.2 + (W + 0.4) * (i + 1) / n
        key = "paint_red" if i % 2 else "paint_cream"
        p.face([(x0, hi[0], hi[1]), (x1, hi[0], hi[1]), (x1, lo[0], lo[1]), (x0, lo[0], lo[1])], key, 1, (0, 1, 0))
        p.face([(x0, hi[0] - 0.02, hi[1]), (x1, hi[0] - 0.02, hi[1]), (x1, lo[0] - 0.02, lo[1]), (x0, lo[0] - 0.02, lo[1])], key, 3, (0, -1, 0))
        p.face([(x0, lo[0], lo[1]), (x1, lo[0], lo[1]), ((x0 + x1) / 2, lo[0] - 0.2, lo[1] - 0.02)], key, 2, (0, 0, -1))
    yp.roof_snow(p, (-W / 2 - 0.2, hi[0] + 0.03, hi[1]), (W / 2 + 0.2, hi[0] + 0.03, hi[1]), (W / 2 + 0.2, lo[0] + 0.03, lo[1]), (-W / 2 - 0.2, lo[0] + 0.03, lo[1]),
                 thick=0.09, cover=0.5, stations=8)
    # Goods.
    for i, x in enumerate((-1.2, -0.85, -0.5)):
        ball(p, (x, 1.07, -D / 2 + 0.25 + (i % 2) * 0.12), 0.16, "sack", 1 + (i % 2), sub=1, sy=0.55, sz=0.7)
    for i, x in enumerate((0.0, 0.28, 0.56)):
        hall.lathe(p, (x, 1.0, -D / 2 + 0.25), [(0.0, 0.09, False), (0.2, 0.1, False), (0.24, 0.07, False), (0.28, 0.075, False)], sides=8,
                   key=("paint_red", "gold", "pine")[i], tone=1)
        hall.lathe(p, (x, 1.28, -D / 2 + 0.25), [(0.0, 0.085, False), (0.04, 0.085, False)], sides=8, key="paint_cream", tone=1)
    for i in range(4):   # gingerbread men stood against a rack
        x = 0.95 + i * 0.2
        ball(p, (x, 1.25, -D / 2 + 0.3), 0.055, "clay", 1, sub=1, sz=0.4)
        box(p, (x, 1.02, -D / 2 + 0.3), (0.11, 0.18, 0.03), "clay", 1)
    for x, key in ((-0.9, "paint_red"), (-0.3, "gold"), (0.3, "paint_blue"), (0.9, "pine")):
        hall.lathe(p, (x, 1.6, D / 2 - 0.2), [(0.0, 0.1, False), (0.22, 0.11, False), (0.26, 0.08, False)], sides=8, key=key, tone=1)
    for x in (-1.0, 1.0):
        tube(p, [(x, 2.1, -D / 2), (x, 1.98, -D / 2)], 0.008, "sack", 1, sides=3)
        wreath(p, (x, 1.76, -D / 2), 0.2)
    lantern_head(p, (0, 2.08, -D / 2), 0.2, True)
    garland(p, swag((-W / 2, 2.08, -D / 2 - 0.08), (-1.0, 2.08, -D / 2 - 0.08), 0.12, n=4), r=0.045)
    garland(p, swag((1.0, 2.08, -D / 2 - 0.08), (W / 2, 2.08, -D / 2 - 0.08), 0.12, n=4), r=0.045)
    # A crate of apples and a sack at the side.
    cbox(p, (W / 2 + 0.55, 0, -0.3), (0.6, 0.35, 0.45), "wood", 2, ch=0.02, yaw=0.3)
    for i in range(7):
        gem(p, (W / 2 + 0.55 + rng.uniform(-0.2, 0.2), 0.39, -0.3 + rng.uniform(-0.14, 0.14)), 0.08, "paint_red", 1)
    sack(p, (-W / 2 - 0.5, 0, -0.2), 0.3)
    drift(p, (-W / 2 - 0.4, 0, 0.6), 0.6, 0.14, sub=1)
    drift(p, (W / 2 + 0.3, 0, 0.7), 0.7, 0.16, sub=1)
    return p.finish()


def toy_train(p, c, s=1.0, yaw=0.0):
    """A wooden toy train: engine and two wagons, s the engine's length."""
    def build(q):
        def wheel(x, r=0.085):
            for sz in (-1, 1):
                tube(q, [(x, r * s, sz * 0.15 * s), (x, r * s, sz * 0.19 * s)], r * s, "gold", 1, sides=6)
        box(q, (0, 0.1 * s, 0), (0.62 * s, 0.1 * s, 0.3 * s), "paint_red", 2)
        tube(q, [(-0.02 * s, 0.31 * s, 0), (0.3 * s, 0.31 * s, 0)], 0.115 * s, "pine", 1, sides=7)
        box(q, (-0.18 * s, 0.2 * s, 0), (0.26 * s, 0.34 * s, 0.3 * s), "paint_red", 1)
        box(q, (-0.18 * s, 0.54 * s, 0), (0.32 * s, 0.04 * s, 0.34 * s), "paint_black", 1)
        hall.lathe(q, (0.2 * s, 0.4 * s, 0), [(0.0, 0.04 * s, False), (0.12 * s, 0.04 * s, False), (0.16 * s, 0.065 * s, False)], sides=7, key="paint_black", tone=1)
        for x in (-0.2, 0.05, 0.24):
            wheel(x * s)
        for i, key in enumerate(("paint_blue", "gold")):
            x = -(0.72 + i * 0.6) * s
            box(q, (x, 0.1 * s, 0), (0.46 * s, 0.26 * s, 0.3 * s), key, 1)
            bar(q, (x + 0.23 * s, 0.14 * s, 0), (x + 0.37 * s, 0.14 * s, 0), 0.02 * s, 0.02 * s, "iron", 1)
            for dx in (-0.13, 0.13):
                wheel(x + dx * s)
            if i == 0:
                for k in range(3):
                    gem(q, (x + (k - 1) * 0.12 * s, 0.42 * s, 0), 0.08 * s, ("paint_red", "pine", "paint_cream")[k], 1)
            else:
                box(q, (x, 0.36 * s, 0), (0.2 * s, 0.18 * s, 0.2 * s), "paint_red", 1)
                box(q, (x, 0.362 * s, 0), (0.05 * s, 0.182 * s, 0.205 * s), "snow", 1)
    stamp(p, build, yaw, c)


def toy_blocks(q, c, s=0.2):
    keys = ["paint_red", "paint_blue", "gold", "pine"]
    for i, (dx, dy, yaw) in enumerate(((-0.55, 0, 0.2), (0.55, 0, -0.3), (0.0, 0, 0.1), (-0.2, 1, 0.5), (0.3, 1, -0.2), (0.05, 2, 0.3))):
        box(q, (c[0] + dx * s, c[1] + dy * s, c[2]), (s * 0.95, s * 0.95, s * 0.95), keys[i % 4], 1, yaw=yaw, top=(keys[i % 4], 0))


def yule_toy_workshop():
    """The toy workshop's front: red boards with cream trim, tall green
    double doors with portholes, shop windows full of toys, a wooden train
    on the shelf over the doors and fairy lights up the gable."""
    def build(q):
        H = House(q, 2.6, 7.6, 3.1, 2.5, plinth=0.3, ov=0.4, eo=0.45)
        H.walls("paint_red", 1)
        H.plinth_band(stones=6)
        H.battens("paint_cream")
        H.roof("wood_dark", courses=5, cols=4, thick=0.24, icicle_count=4)
        H.put("left", 0.0, H.plinth, lambda d_: door(d_, 2.0, 2.5, "pine", double=True, frame="paint_cream", wreath_r=0.0, step_h=0.3))
        for sx in (-1, 1):
            H.put("left", sx * 0.5, H.plinth + 1.7, lambda r_: round_window(r_, 0.23, frame="gold"), out=0.06)
            H.put("left", sx * 2.5, 1.1, lambda w_: window(w_, 1.5, 1.5, frame="paint_cream", curtains=None, shutters=None))
            H.put("left", sx * 1.3, 2.35, lambda l_: wall_lantern(l_, 0.24))
        # Toys on the window sills.
        H.put("left", -2.5, 1.12, lambda t_: toy_blocks(t_, (0.3, 0, -0.1), 0.2))
        H.put("left", -2.5, 1.12, lambda t_: ball(t_, (-0.4, 0.17, -0.12), 0.17, "paint_red", 1, sub=2))
        H.put("left", 2.5, 1.12, lambda t_: toy_train(t_, (0.2, 0, -0.1), 0.6, 0.0))
        # The shelf over the doors and its train.
        H.put("left", 0.0, 3.3, lambda s_: cbox(s_, (0, 0, -0.3), (3.2, 0.08, 0.6), "paint_cream", 1, ch=0.02))
        for sx in (-1, 1):
            H.put("left", sx * 1.4, 3.0, lambda s_: bar(s_, (0, 0, 0), (0, 0.3, -0.45), 0.05, 0.05, "paint_cream", 2))
        H.put("left", 0.75, 3.38, lambda s_: toy_train(s_, (0, 0, -0.3), 1.0, 0.0))
        H.put("left", 0.0, 4.6, lambda r_: round_window(r_, 0.42, frame="paint_cream"), out=0.04)
        H.put("left", 0.0, H.ridge_y + 0.2, lambda s_: star(s_, (0, 0, -0.45), 0.42))
        # Fairy lights up both barge boards.
        for sx in (-1, 1):
            pts = [H.at("left", sx * (H.half - 0.05) * (1 - i / 9), H.eave_y + (H.ridge_y - H.eave_y) * i / 9 - 0.28, 0.44) for i in range(10)]
            light_string(q, pts)
        H.eave_garland("left", swags=2, y=2.98, inset=2.7, sag=0.22, bows=False, baubles=False)
        # A stovepipe with a hat.
        x, z = 0.3, 2.2
        y0 = H.roof_y(z)
        tube(q, [(x, y0 - 0.2, z), (x, y0 + 1.3, z)], 0.14, "iron", 1, sides=8)
        cone(q, (x, y0 + 1.36, z), 0.3, 0.22, "iron", 2, sides=8)
        pillow(q, (x, y0 + 1.5, z), 0.4, 0.4, 0.1, n=8)
        smoke(q, (x, y0 + 1.6, z))
        # Outside: sacks, a crate of presents, a hobby horse.
        fx = -H.w / 2
        sack(q, (fx - 0.5, 0, 3.1), 0.34)
        sack(q, (fx - 0.75, 0, 2.55), 0.26, key="paint_red")
        stamp(q, lambda g: ribbon_box(g, (0, 0, 0), (0.6, 0.45, 0.5), "paint_blue", "gold"), 0.3, (fx - 0.6, 0, -3.0))
        stamp(q, lambda g: ribbon_box(g, (0, 0, 0), (0.4, 0.34, 0.4), "paint_cream", "paint_red"), -0.5, (fx - 0.55, 0.46, -3.0))
        stamp(q, lambda g: round_box(g, (0, 0, 0), 0.24, 0.3, "pine", "gold"), 0.0, (fx - 0.9, 0, -2.4))
        H.drifts(4)
    return facing_front("yule_toy_workshop", build)


def clock(q, r):
    """A clock face on the origin facing -Z, at five to midnight."""
    n = 12
    q.face([(math.cos(TAU * i / n) * r, math.sin(TAU * i / n) * r, -0.04) for i in range(n)], "paint_cream", 0, (0, 0, -1))
    tube(q, [(math.cos(TAU * i / n) * r, math.sin(TAU * i / n) * r, -0.05) for i in range(n + 1)], r * 0.1, "gold", 1, sides=4, caps=False, plane=(0, 0, 1))
    for i in range(12):
        a = TAU * i / 12
        bar(q, (math.cos(a) * r * 0.74, math.sin(a) * r * 0.74, -0.05), (math.cos(a) * r * 0.86, math.sin(a) * r * 0.86, -0.05), 0.012, r * 0.05, "paint_black", 1)
    bar(q, (0, 0, -0.06), (0, r * 0.5, -0.06), 0.012, r * 0.08, "paint_black", 1)            # hour hand at twelve
    a = PI / 2 + TAU / 12                                                                         # minute hand at eleven
    bar(q, (0, 0, -0.07), (math.cos(a) * r * 0.72, math.sin(a) * r * 0.72, -0.07), 0.012, r * 0.055, "paint_black", 1)
    ball(q, (0, 0, -0.08), r * 0.07, "gold", 1, sub=1)


def banner(q, w, h, key="cloth", trim="gold"):
    """A hanging banner facing -Z, its top middle on the origin."""
    q.face([(-w / 2, 0, -0.04), (w / 2, 0, -0.04), (w / 2, -h, -0.04), (0, -h - w * 0.45, -0.04), (-w / 2, -h, -0.04)], key, 1, (0, 0, -1))
    bar(q, (-w / 2 - 0.06, 0.02, -0.05), (w / 2 + 0.06, 0.02, -0.05), 0.04, 0.05, "wood_dark", 1)
    q.face([(-w / 2, -h * 0.82, -0.045), (w / 2, -h * 0.82, -0.045), (w / 2, -h * 0.9, -0.045), (-w / 2, -h * 0.9, -0.045)], trim, 1, (0, 0, -1))
    stamp(q, lambda s_: star(s_, (0, 0, 0), w * 0.28, depth=0.02), 0.0, (0, -h * 0.42, -0.06))


def yule_village_hall():
    """The village hall's front: stone below and plaster above, tall arched
    windows, great double doors up three steps, a clock at five to midnight
    and a bell under a little spire on the ridge."""
    def build(q):
        H = House(q, 3.0, 9.4, 3.9, 2.9, plinth=0.45, ov=0.45, eo=0.5)
        H.walls("paint_cream", 1)
        H.plinth_band(stones=8)
        # The stone lower storey of the front, and its string course.
        H.put("left", 0.0, 0.0, lambda s_: cbox(s_, (0, 0, -0.02), (9.4, 1.5, 0.14), "stone", 1, ch=0.03))
        for i in range(16):
            H.put("left", rng.uniform(-4.5, 4.5), rng.uniform(0.5, 1.35), lambda s_: hall.rock(s_, (0, 0, -0.1), rng.uniform(0.18, 0.3), rng.uniform(0.1, 0.16), "stone",
                                                                                               rng.choice((0, 2)), squash=0.5))
        H.put("left", 0.0, 1.5, lambda s_: cbox(s_, (0, 0, -0.05), (9.6, 0.12, 0.26), "flag", 1, ch=0.03))
        H.frame(posts=2, braces=False)
        for u in (-4.7, -1.55, 1.55, 4.7):
            H.tim("left", (u, 1.6), (u, H.wall_h), t=0.2)
        H.roof("clay", courses=6, cols=4, thick=0.26, tones=(1, 2, 2), icicle_count=4)
        H.put("left", 0.0, 0.45, lambda d_: door(d_, 2.1, 3.0, "wood", arch=True, double=True, frame="wood_dark", wreath_r=0.0, step_h=0.0))
        for i, (ww, dd) in enumerate(((3.6, 1.5), (3.2, 1.1), (2.8, 0.7))):   # three steps
            H.put("left", 0.0, i * 0.15, lambda s_, ww=ww, dd=dd: cbox(s_, (0, 0, -dd / 2), (ww, 0.15, dd), "flag", 1 + (i % 2), ch=0.025))
        for sx in (-1, 1):
            H.put("left", sx * 1.75, 0.0, lambda s_: pillow(s_, (0, 0.02, -0.7), 0.6, 1.2, 0.14, n=9))
            for u in (2.55, 3.85):
                H.put("left", sx * u, 1.75, lambda w_: window(w_, 0.8, 1.9, arch=True, frame="paint_cream", curtains=None, sill_key="flag"))
            H.put("left", sx * 1.55, 3.45, lambda b_: banner(b_, 0.42, 1.25), out=0.12)
            # Lanterns on stone piers at the foot of the steps.
            H.put("left", sx * 2.2, 0.0, lambda l_: (cbox(l_, (0, 0, -1.7), (0.42, 1.1, 0.42), "stone", 1, ch=0.04), pillow(l_, (0, 1.1, -1.7), 0.42, 0.42, 0.08, n=8)))
            H.put("left", sx * 2.2, 1.1, lambda l_: (stick(l_, (0, 0, -1.7), (0, 0.7, -1.7), 0.03, "iron", 1, sides=5), lantern_head(l_, (0, 1.05, -1.7), 0.26, True)))
        H.put("left", 0.0, 3.85, lambda w_: wreath(w_, (0, 0, -0.1), 0.34), out=0.08)
        H.put("left", 0.0, 5.25, lambda c_: clock(c_, 0.68), out=0.1)
        H.eave_garland("left", swags=4, y=3.62, inset=0.5, sag=0.3)
        # The bell-cote, set just behind the front gable.
        bx, by = -H.w / 2 + 0.75, H.ridge_y
        cbox(q, (bx, by - 0.5, 0), (1.25, 0.6, 1.25), "paint_cream", 1, ch=0.03)
        for sx in (-1, 1):
            for sz in (-1, 1):
                beam(q, (bx + sx * 0.5, by + 0.05, sz * 0.5), (bx + sx * 0.5, by + 1.25, sz * 0.5), 0.13, 0.13, "wood_dark", 1, wobble=0.0, rings=2, even=True)
        cbox(q, (bx, by + 1.22, 0), (1.4, 0.1, 1.4), "wood_dark", 1, ch=0.03)
        hall.lathe(q, (bx, by + 0.5, 0), [(0.0, 0.3, False), (0.1, 0.27, False), (0.36, 0.17, False), (0.48, 0.1, False), (0.52, 0.03, False)], sides=9, key="gold", tone=1)
        ball(q, (bx, by + 0.46, 0), 0.07, "iron", 1, sub=1)
        tube(q, [(bx, by + 1.02, 0), (bx, by + 1.25, 0)], 0.02, "iron", 1, sides=4)
        base = ring((bx, 0, 0), 1.05, by + 1.32, 4, rot=PI / 4)
        apex = (bx, by + 3.0, 0)
        for j in range(4):
            q.face([base[j], base[(j + 1) % 4], apex], "clay", 1 + (j % 2))
        sb = ring((bx, 0, 0), 0.74, by + 1.9, 8, rot=PI / 4, wob=0.1)
        fs = [q.face([sb[j], sb[(j + 1) % 8], (apex[0], apex[1] + 0.06, apex[2])], "snow", 1) for j in range(8)]
        bmesh.ops.recalc_face_normals(q.bm, faces=fs)
        tones_by_normal(q, fs, "snow")
        ball(q, (bx, by + 3.12, 0), 0.1, "gold", 1, sub=1)
        H.drifts(4)
    return facing_front("yule_village_hall", build)


def yule_chapel():
    """A small stone chapel for the far view: a steep slate roof, a square
    tower with a snow-capped spire and a star, lit arched windows."""
    def build(q):
        H = House(q, 7.0, 4.4, 3.0, 3.0, plinth=0.4, ov=0.3, eo=0.4)
        H.walls("stone", 1)
        H.plinth_band(stones=4)
        H.stones(14)
        H.roof("rune", courses=6, cols=6, thick=0.26, tones=(1, 2, 2), icicle_count=0)
        for side in ("front", "back"):
            for u in (-2.2, 0.0, 2.2):
                H.put(side, u, 1.0, lambda w_: window(w_, 0.6, 1.6, arch=True, frame="flag", curtains=None, sill_key="flag", cross=True))
        H.put("right", 0.0, 2.6, lambda r_: round_window(r_, 0.5, frame="flag"))
        # The tower, standing proud of the front gable.
        tx, ts, th = -H.w / 2 - 0.8, 2.4, 7.4
        cbox(q, (tx, 0, 0), (ts, th, ts), "stone", 1, ch=0.06, taper=0.94)
        cbox(q, (tx, 0, 0), (ts + 0.2, 0.4, ts + 0.2), "stone", 2, ch=0.04)
        cbox(q, (tx, th, 0), (ts + 0.1, 0.16, ts + 0.1), "flag", 1, ch=0.04)
        for i in range(10):
            a = rng.choice((0, 1, 2, 3)) * PI / 2
            u, y = rng.uniform(-0.9, 0.9), rng.uniform(0.6, th - 0.5)
            hall.rock(q, (tx + math.cos(a) * ts * 0.48 - math.sin(a) * u, y, math.sin(a) * ts * 0.48 + math.cos(a) * u), 0.22, 0.14, "stone", rng.choice((0, 2)), squash=0.5)
        stamp(q, lambda d_: door(d_, 1.1, 2.1, "wood_dark", arch=True, frame="flag", wreath_r=0.2, step_h=0.0), PI / 2, (tx - ts / 2, 0.0, 0))
        stamp(q, lambda r_: round_window(r_, 0.38, frame="flag"), PI / 2, (tx - ts / 2 + 0.05, 3.9, 0))
        for yaw, off in ((PI / 2, (-1, 0)), (0.0, (0, -1)), (PI, (0, 1))):   # belfry openings
            stamp(q, lambda w_: window(w_, 0.55, 1.1, lit=False, arch=True, frame="flag", sill=False, cross=False), yaw,
                  (tx + off[0] * (ts / 2 - 0.07), 5.7, off[1] * (ts / 2 - 0.07)))
        base = ring((tx, 0, 0), ts * 0.74, th + 0.16, 4, rot=PI / 4)
        apex = (tx, th + 4.0, 0)
        for j in range(4):
            q.face([base[j], base[(j + 1) % 4], apex], "rune", 1 + (j % 2))
        sb = ring((tx, 0, 0), ts * 0.5, th + 1.5, 8, rot=PI / 4, wob=0.12)
        fs = [q.face([sb[j], sb[(j + 1) % 8], (apex[0], apex[1] + 0.08, apex[2])], "snow", 1) for j in range(8)]
        bmesh.ops.recalc_face_normals(q.bm, faces=fs)
        tones_by_normal(q, fs, "snow")
        stick(q, apex, (tx, th + 4.5, 0), 0.03, "iron", 1, sides=4)
        stamp(q, lambda s_: star(s_, (0, 0, 0), 0.32), PI / 2, (tx, th + 4.75, 0))
        H.drifts(5)
    return facing_front("yule_chapel", build)


# ================================================================ heroes

def yule_great_tree():
    """The great Christmas tree of the village square: nine tiers of snowy
    boughs hung with glass balls, candles and three strings of gold beads,
    a great star on top, in a ring of stones."""
    p = Piece("yule_great_tree")
    H_, R_, TIERS, TRUNK = 9.6, 3.3, 9, 0.13
    n = 12
    for i in range(n):   # the planter
        a = TAU * i / n
        hall.rock(p, (math.cos(a) * 1.75, 0.2, math.sin(a) * 1.75), 0.52, 0.36, "stone", rng.choice((1, 2)))
    p.loft([ring((0, 0, 0), 1.6, 0.0, 12), ring((0, 0, 0), 1.6, 0.42, 12)], [("earth", 2)])
    tones_by_normal(p, ball(p, (0, 0.36, 0), 1.6, "snow", 1, sub=2, sy=0.16, jit=0.02, shade=False), "snow")
    yp.pine_tree(p, (0, 0.3, 0), H_, R_, TIERS, n=13, trunk=TRUNK, snow=1.0)
    span = H_ * (1 - TRUNK)

    def on_tree(t, a, k=0.9, dy=0.0):
        rr = (R_ * (1.0 - t) ** 0.9 + R_ * 0.06) * k
        return (math.cos(a) * rr, 0.3 + H_ * TRUNK + span * t * 0.94 + dy, math.sin(a) * rr)
    keys = ["paint_red", "gold", "paint_blue", "paint_red", "paint_cream", "gold"]
    for i in range(18):   # big glass balls, low and round the middle
        t = 0.03 + 0.62 * ((i * 7) % 18) / 18
        bauble(p, on_tree(t, i * 2.399 + 0.4, 0.93, -0.14), 0.15 * (1.1 - t * 0.4), keys[i % len(keys)])
    for i in range(26):   # small ones everywhere
        t = 0.05 + 0.85 * ((i * 11) % 26) / 26
        q = on_tree(t, i * 2.399 + 1.7, 0.84, -0.06)
        ball(p, q, 0.085, keys[(i + 2) % len(keys)], 1, sub=1)
    for i in range(20):   # candles on the bough tips
        t = 0.04 + 0.8 * ((i * 9) % 20) / 20
        candle(p, on_tree(t, i * 2.399 + 0.9, 0.97, 0.03), h=0.22, r=0.032)
    for k in range(3):   # strings of gold beads winding up
        pts = []
        for i in range(34):
            t = 0.02 + 0.86 * i / 33
            a = k * TAU / 3 + t * 9.0
            pts.append(on_tree(t, a, 0.9, -0.05 - 0.07 * math.sin(i * 1.3) ** 2))
        tube(p, pts, 0.035, "gold", 1, sides=4)
    top = 0.3 + H_ + 0.1
    stick(p, (0, top - 0.4, 0), (0, top + 0.25, 0), 0.04, "gold", 2, sides=5)
    star(p, (0, top + 0.75, 0), 0.62, depth=0.2)
    stamp(p, lambda s_: star(s_, (0, 0, 0), 0.62, depth=0.2), PI / 2, (0, top + 0.75, 0))
    ball(p, (0, top + 0.75, 0), 0.2, "flame_core", 0, sub=1, shade=False)
    drift(p, (2.2, 0, 1.0), 1.1, 0.2, sub=1)
    drift(p, (-2.0, 0, -1.4), 1.3, 0.22, sub=1)
    return p.finish()


def jack_in_box(q, s=0.8):
    """An open box with a jester head on a spring: the first prank."""
    cbox(q, (0, 0, 0), (s, s * 0.8, s), "paint_blue", 1, ch=s * 0.04)
    for a in (0.0, PI / 2):
        box(q, (0, 0.004, 0), (s * 0.14 if a == 0 else s + 0.012, s * 0.8, s + 0.012 if a == 0 else s * 0.14), "gold", 1)
    q.face([(-s * 0.44, s * 0.805, -s * 0.44), (s * 0.44, s * 0.805, -s * 0.44), (s * 0.44, s * 0.805, s * 0.44), (-s * 0.44, s * 0.805, s * 0.44)], "dark", 1, (0, 1, 0))
    cbox(q, (0, s * 0.82, s * 0.62), (s + 0.03, s * 0.12, s + 0.03), "paint_blue", 0, ch=s * 0.03, tilt=(0, 0.1))   # the lid, thrown back
    q.bm.verts.ensure_lookup_table()
    pts = [(math.cos(i * 0.9) * s * 0.17 + i * 0.006, s * 0.7 + i * s * 0.036, math.sin(i * 0.9) * s * 0.17 - i * 0.008) for i in range(26)]
    tube(q, pts, s * 0.022, "iron", 0, sides=4)
    hx, hy, hz = pts[-1][0], pts[-1][1] + s * 0.2, pts[-1][2]
    ball(q, (hx, hy, hz), s * 0.24, "paint_cream", 1, sub=2)
    ball(q, (hx, hy - s * 0.02, hz - s * 0.24), s * 0.065, "paint_red", 1, sub=1)
    for sx in (-1, 1):
        ball(q, (hx + sx * s * 0.09, hy + s * 0.07, hz - s * 0.2), s * 0.035, "paint_black", 1, sub=1, shade=False)
        cone(q, (hx + sx * s * 0.14, hy + s * 0.14, hz), s * 0.13, s * 0.42, "paint_red" if sx > 0 else "pine", 1, sides=5, tip=(sx * s * 0.3, 0))
        ball(q, (hx + sx * s * 0.44, hy + s * 0.56, hz), s * 0.055, "gold", 1, sub=1)
    tube(q, [(hx + math.cos(TAU * i / 8) * s * 0.2, hy - s * 0.2, hz + math.sin(TAU * i / 8) * s * 0.2) for i in range(9)], s * 0.05, "gold", 1, sides=4, caps=False)


def peeking_box(q, size, key, ribbon):
    """A present with its lid lifted a hand's breadth and two eyes inside."""
    w, h, d = size
    cbox(q, (0, 0, 0), (w, h * 0.78, d), key, 1, ch=w * 0.04)
    box(q, (0, 0.005, 0), (w * 0.14, h * 0.78, d + 0.012), ribbon, 1)
    q.face([(-w * 0.46, h * 0.785, -d * 0.46), (w * 0.46, h * 0.785, -d * 0.46), (w * 0.46, h * 0.785, d * 0.46), (-w * 0.46, h * 0.785, d * 0.46)], "dark", 1, (0, 1, 0))
    box(q, (0, h * 0.78, -d * 0.4), (w * 0.9, h * 0.14, 0.02), "dark", 1)
    for sx in (-1, 1):
        gem(q, (sx * w * 0.14, h * 0.85, -d * 0.42), w * 0.06, "flame_core", 0)
    cbox(q, (0, h * 0.86, d * 0.06), (w + 0.04, h * 0.2, d + 0.04), key, 0, ch=w * 0.035, tilt=(0, d * 0.05))
    box(q, (0, h * 0.865, d * 0.06), (w * 0.14, h * 0.2, d + 0.052), ribbon, 0, tilt=(0, d * 0.05))
    bow(q, (0, h * 1.08, d * 0.1), w * 0.6, key=ribbon, flat=True)


def yule_prank_presents():
    """The pile of prank presents for the boss's square: a heap of wrapped
    boxes taller than a golfer, one with eyes under its lid, one sprung open
    with a jester on a coil, snow settling on the top ones."""
    p = Piece("yule_prank_presents")
    wraps = [("paint_red", "gold"), ("pine", "paint_red"), ("paint_blue", "snow"), ("paint_cream", "paint_red"), ("cloth", "gold"), ("gold", "paint_red"),
             ("pine", "gold"), ("paint_red", "snow")]
    # (x, y, z, w, h, d, yaw): a ring of big boxes, a second storey, a crown.
    lay = [(-1.25, 0, 0.35, 1.1, 0.9, 1.0, 0.25), (0.0, 0, 0.75, 1.3, 0.8, 1.0, -0.1), (1.3, 0, 0.2, 1.0, 1.05, 1.0, 0.4),
           (-0.75, 0, -0.85, 1.0, 0.7, 0.9, -0.3), (0.55, 0, -0.75, 1.2, 0.85, 0.9, 0.15),
           (-0.6, 0.86, 0.3, 0.9, 0.7, 0.85, -0.35), (0.6, 0.86, 0.1, 0.85, 0.8, 0.8, 0.3), (0.0, 0.84, -0.6, 0.7, 0.6, 0.7, 0.6),
           (0.05, 1.62, 0.1, 0.75, 0.65, 0.7, 0.2)]
    for i, (x, y, z, w, h, d, yaw) in enumerate(lay):
        key, rib = wraps[i % len(wraps)]
        if i == 4:
            stamp(p, lambda q, s=(w, h, d): peeking_box(q, s, "pine", "gold"), yaw, (x, y, z))
        else:
            stamp(p, lambda q, s=(w, h, d), key=key, rib=rib: ribbon_box(q, (0, 0, 0), s, key, rib), yaw, (x, y, z))
    stamp(p, lambda q: jack_in_box(q, 0.8), -0.5, (-1.75, 0, -0.9))
    stamp(p, lambda q: round_box(q, (0, 0, 0), 0.42, 0.45, "paint_cream", "pine"), 0.0, (1.75, 0, -0.9))
    stamp(p, lambda q: ribbon_box(q, (0, 0, 0), (0.45, 0.4, 0.45), "paint_blue", "gold"), 0.7, (2.0, 0, 0.9))
    stamp(p, lambda q: ribbon_box(q, (0, 0, 0), (0.5, 0.3, 0.7), "paint_red", "snow"), -0.9, (-2.1, 0, 0.6))
    stamp(p, lambda q: round_box(q, (0, 0, 0), 0.3, 0.34, "cloth", "gold"), 0.0, (0.2, 0, -1.75))
    pillow(p, (-0.75, 1.58, 0.45), 0.5, 0.4, 0.07, n=8)
    pillow(p, (1.35, 1.08, 0.35), 0.5, 0.5, 0.07, n=8)
    for i in range(7):   # glass balls spilled in the snow
        a = rng.uniform(0, TAU)
        bauble(p, (math.cos(a) * rng.uniform(2.2, 2.7), 0.1, math.sin(a) * rng.uniform(1.6, 2.1)), 0.1, ("paint_red", "gold", "paint_blue")[i % 3])
    candy_cane(p, (2.45, 0, -0.2), 1.1, 0.05, lean=0.1)
    drift(p, (-0.4, 0, 1.7), 1.6, 0.16, sub=2)
    drift(p, (1.4, 0, -1.5), 1.2, 0.14, sub=1)
    return p.finish()


GROUPS = {
    "buildings": ["yule_cottage_a", "yule_cottage_b", "yule_cottage_gingerbread", "yule_market_stall", "yule_toy_workshop", "yule_village_hall", "yule_chapel"],
    "heroes": ["yule_great_tree", "yule_prank_presents"],
}
BUILDERS = {n: globals()[n] for g in GROUPS.values() for n in g}
