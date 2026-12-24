"""Wooden signs for the mead hall (HubStation), modelled in Blender. The words
are cut into them in Godot (scripts/scenery/carved_text.gd).

  C:\\games\\Blender\\blender.exe -b -P tools/blender/sign_props.py

Writes into assets/blender/:
  sign_board_a / _b   a split plank 1 m long, 0.22 m high, 0.035 m thick, its
        face on z 0 looking along +Z, its middle at the origin: ends broken
        off uneven, top edge wandering, a nail head near each end. Stretched
        along x to fit its words.
  sign_post           a hewn stake 1 m tall (stretched to height), 7 cm
        through, three stones and scuffed earth at its foot.
"""
import math
import os
import sys

import bpy

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import palette  # noqa: E402
import hall  # noqa: E402
import yule_props as kit  # noqa: E402
import barrow_props as bp  # noqa: E402
from hall import Piece  # noqa: E402

U = hall.rng.uniform
T = 0.035


def sign_board(name, tone, notch):
    p = Piece(name)
    top = [(-0.5, 0.085), (-0.31, 0.112), (-0.02, 0.104), (0.27, 0.115), (0.5, 0.09)]
    low = [(0.485, -0.098), (0.2, -0.112), (-0.08, -0.105), (-0.3, -0.113), (-0.49, -0.09)]
    outline = [(x + U(-0.006, 0.006), y + U(-0.006, 0.006)) for x, y in low[::-1] + top[::-1]]
    # A bite out of one end where the plank split.
    outline.insert(5, (0.5 - 0.035 * notch, -0.02 + 0.03 * notch))
    outline.append((-0.5 + 0.045 * notch, 0.01))
    c = 0.93
    front = [(x * 0.988, y * c, 0.0) for x, y in outline]
    edge = [(x, y, -0.010) for x, y in outline]
    back = [(x, y, -T) for x, y in outline]
    f = p.loft([back, edge, front], [("wood_dark", 2), ("wood", tone)])
    f[-1].material_index = p.mi("wood", tone)
    # Grain: two long shallow cuts.
    for y, x0, x1 in ((0.085, -0.4, 0.12), (-0.088, -0.1, 0.43)):
        p.face([(x0, y, 0.0012), (x1, y + 0.004, 0.0012), (x1 - 0.06, y - 0.004, 0.0012), (x0 + 0.05, y - 0.005, 0.0012)], "wood_dark", 2, (0, 0, 1))
    for x in (-0.455, 0.45):
        kit.ball(p, (x, U(-0.03, 0.03), 0.002), 0.011, "iron", 1, sub=1, sz=0.6)
    return p.finish()


def sign_post():
    p = Piece("sign_post")
    hall.log(p, (0, -0.02, 0), 1.02, 0.042, 0.034, "wood_dark", 1, sides=7)
    kit.cone(p, (0, 1.0, 0), 0.034, 0.05, "wood_dark", 0, sides=7, tip=(0.008, 0.0))
    for a, s in ((0.4, 1.0), (2.3, 0.8), (4.4, 1.1)):
        bp.boulder(p, (math.cos(a) * 0.085, 0.015, math.sin(a) * 0.085), (0.075 * s, 0.055 * s, 0.065 * s), 1 + (s < 1), sub=1)
    bp.patch(p, (0, 0, 0), 0.17, 0.02, "earth", 2, 8)
    return p.finish()


if __name__ == "__main__":
    hall.rng.seed(11)
    built = {"sign_board_a": sign_board("sign_board_a", 1, 1.0), "sign_board_b": sign_board("sign_board_b", 2, -0.4), "sign_post": sign_post()}
    if bpy.app.background:
        for n, obj in built.items():
            palette.export(obj, os.path.join(palette.ROOT, "assets", "blender", n + ".glb"), rays=32, reach=0.3, ground=n == "sign_post")
