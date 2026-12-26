"""The bedsheets the ghosts can wear (GhostLook.CLOTHS), drawn as whole sheets.

  C:\\games\\Blender\\blender.exe -b -P tools/blender/ghost_cloths.py -- [--only=argyle,..]

Writes assets/player/ghost/cloth_<name>.png:
  plain    off-white bed linen
  argyle   red and navy diamonds on cream (the sample Casey liked)
  sail     a longship's sail: madder stripes on raw wool, sewn from lengths,
           patched and salt-stained
  knit     a Norse jumper: stars, zigzags and flecks in rings round the body

Every picture is the flat 3 m sheet before draping (tools/blender/ghosts.py):
the middle is the top of the head, the bottom edge of the picture is the front.
Rings round the middle become bands round the body, stripes up the picture run
down the front and back. The eyes lie 0.16 to 0.24 m in front of the middle and
up to 0.07 m to each side, so each pattern keeps that spot light: black eyes
vanish on a dark cloth. Colours are worn and wool-like, never bright.
(Runs in Blender only because its Python has numpy.)
"""
import math
import os
import sys

import bpy
import numpy as np

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
OUT = os.path.join(ROOT, "assets", "player", "ghost")
SHEET = 3.0
FACE = 0.19            # the middle of the face, in front of the middle of the sheet
F = np.float32


def rgb(*c):
    return np.array(c, F)


def coords(n):
    """x (to the ghost's left) and y (front is negative) in metres."""
    a = (np.arange(n, dtype=F) + 0.5) / n * SHEET - SHEET / 2
    return np.meshgrid(a, a)


def soft(n, cells, rs):
    """Smooth random patches, -1 to 1, about `cells` across."""
    g = rs.rand(cells + 2, cells + 2).astype(F) * 2 - 1
    t = np.linspace(0, cells, n, endpoint=False, dtype=F)
    i = t.astype(int)
    f = t - i
    f = f * f * (3 - 2 * f)
    rows = g[i][:, :] * (1 - f)[:, None] + g[i + 1][:, :] * f[:, None]
    return rows[:, i] * (1 - f)[None, :] + rows[:, i + 1] * f[None, :]


def mix(a, b, w):
    return a + (b - a) * w[..., None]


def step(d, w):
    """1 inside (d < 0), 0 outside, over a soft edge w wide."""
    return np.clip(0.5 - d / w, 0, 1)


def weave(x, y, n, rs, thread, depth):
    """Threads over and under, and wool that never dyed quite evenly."""
    t = np.sin((x + y) * 2 * math.pi / thread) * 0.6 + np.sin(x * 2 * math.pi / (thread * 1.9)) * 0.4
    return 1 + depth * t + 0.022 * soft(n, 210, rs) + 0.030 * soft(n, 34, rs) + 0.022 * soft(n, 8, rs)


def plain():
    """As the first ghosts wore it (2026-12-18)."""
    rs = np.random.RandomState(5)
    n = 512
    yy, xx = np.mgrid[0:n, 0:n].astype(F)
    wv = 0.012 * np.sin(xx * math.pi * 2 / 4) * np.sin(yy * math.pi * 2 / 4)
    mott = np.zeros((n, n), F)
    for k in (8, 16, 32):
        g = rs.rand(k, k).astype(F)
        mott += (np.kron(g, np.ones((n // k, n // k), F)) - 0.5) * (0.02 * 8 / k)
    return rgb(0.93, 0.92, 0.88)[None, None, :] * (1 + wv + mott)[..., None]


def argyle(n=2048):
    rs = np.random.RandomState(7)
    x, y = coords(n)
    wob = 0.0016
    x = x + wob * soft(n, 150, rs)
    y = y + wob * soft(n, 150, rs)
    # diamonds 0.3 m wide and 0.5 m tall; a cream one frames the face
    u, v = x / 0.30, (y + FACE) / 0.50
    fu, fv = u - np.floor(u) - 0.5, v - np.floor(v) - 0.5
    inside = step(np.abs(fu) + np.abs(fv) - 0.5, 0.012)
    red = (np.floor(u) + np.floor(v)) % 2 > 0
    dye = np.where(red[..., None], rgb(0.53, 0.13, 0.14), rgb(0.16, 0.21, 0.37))
    img = mix(np.broadcast_to(rgb(0.90, 0.87, 0.79), (n, n, 3)), dye, inside)
    # the thin crossing lines, a running stitch
    for s, along in ((u + v, u - v), (u - v, u + v)):
        d = np.abs(s - np.round(s))
        line = step(d - 0.017, 0.010) * step(np.abs(along * 9 - np.round(along * 9)) - 0.40, 0.10)
        img = mix(img, rgb(0.93, 0.90, 0.81), line * 0.92)
    return img * weave(x, y, n, rs, 0.0125, 0.030)[..., None]


def sail(n=2048):
    rs = np.random.RandomState(12)
    x, y = coords(n)
    wx = x + 0.004 * soft(n, 40, rs) + 0.0015 * soft(n, 160, rs)
    raw, madder = rgb(0.85, 0.80, 0.68), rgb(0.50, 0.17, 0.13)
    k = np.floor((wx + 0.1) / 0.2)
    f = (wx + 0.1) / 0.2 - k
    edge = np.minimum(f, 1 - f) * 0.2
    odd = (k % 2 != 0)
    w = np.where(odd, np.clip(edge / 0.004 + 0.5, 0, 1), np.clip(0.5 - edge / 0.004, 0, 1)).astype(F)
    # sun and sea have taken the dye unevenly, each stripe its own dye bath
    bath = rs.rand(40).astype(F)[(k.astype(int) + 20) % 40]
    fade = np.clip(0.80 + 0.13 * soft(n, 9, rs) + 0.08 * soft(n, 40, rs) + 0.08 * (bath - 0.5), 0, 1)
    img = mix(np.broadcast_to(raw, (n, n, 3)), madder, w * fade)
    # lengths of cloth sewn edge to edge, a lapped seam and its stitches
    for i, ys in enumerate((-1.05, -0.47, 0.13, 0.70, 1.22)):
        d = y - ys - 0.006 * soft(n, 12, rs)
        img = img * (1 - 0.30 * step(np.abs(d) - 0.0035, 0.004) - 0.09 * step(np.abs(d - 0.011) - 0.010, 0.006))[..., None]
        st = step(np.abs(d - 0.019) - 0.0022, 0.003) * step(np.abs((x + i * 0.007) / 0.034 - np.round((x + i * 0.007) / 0.034)) - 0.28, 0.12)
        img = mix(img, rgb(0.33, 0.25, 0.18), st * 0.85)
    # patches where it tore, none on the face
    for px, py, pw, ph, turn, col in ((-0.27, -0.74, 0.085, 0.070, 0.16, (0.70, 0.62, 0.48)), (0.36, -0.60, 0.060, 0.085, -0.25, (0.42, 0.33, 0.25)),
                                      (0.62, 0.35, 0.090, 0.070, 0.5, (0.72, 0.65, 0.52)), (-0.45, 0.72, 0.070, 0.095, -0.1, (0.44, 0.35, 0.27)),
                                      (-0.80, -0.20, 0.075, 0.075, 0.9, (0.66, 0.58, 0.45))):
        c, s = math.cos(turn), math.sin(turn)
        a, b = (x - px) * c + (y - py) * s, -(x - px) * s + (y - py) * c
        a = a + 0.004 * soft(n, 60, rs)
        d = np.maximum(np.abs(a) - pw, np.abs(b) - ph)
        img = img * (1 - 0.28 * step(np.abs(d) - 0.004, 0.006))[..., None]
        img = mix(img, rgb(*col) * (1 + 0.05 * soft(n, 30, rs))[..., None], step(d, 0.003))
        run = np.where(np.abs(a) / pw > np.abs(b) / ph, b, a)
        st = step(np.abs(d + 0.007) - 0.006, 0.003) * step(np.abs(run / 0.022 - np.round(run / 0.022)) - 0.13, 0.08)
        img = mix(img, rgb(0.25, 0.18, 0.13), st * 0.9)
    # salt tide lines, and grime towards the hem
    r = np.hypot(x, y)
    tide = r + 0.10 * soft(n, 7, rs) + 0.025 * soft(n, 26, rs)
    for t0, amt in ((0.88, 0.16), (1.12, 0.20)):
        img = mix(img, rgb(0.88, 0.85, 0.77), amt * np.exp(-((tide - t0) / 0.012) ** 2) + 0.35 * amt * step(np.abs(tide - t0 - 0.05) - 0.04, 0.05))
    img = img * (1 - 0.20 * np.clip((tide - 1.0) / 0.45, 0, 1))[..., None]
    return img * weave(x, y, n, rs, 0.0135, 0.035)[..., None]


# ---- the jumper

CREAM, NAVY, RED = 0, 1, 2
YARN = np.stack([rgb(0.88, 0.84, 0.75), rgb(0.19, 0.25, 0.34), rgb(0.52, 0.16, 0.14)])
ROW, STITCH = 0.0125, 0.0135       # one stitch, metres


def chart(text, ink, ground):
    return np.array([[ink if c == "#" else ground for c in line] for line in text.split()], int)


def star(ink, ground):
    """The eight-petalled star, with a small diamond between one and the next."""
    g = np.full((15, 16), ground)
    for j in range(15):
        for i in range(16):
            dx, dy = abs(i - 7), abs(j - 7)
            a, b = max(dx, dy), min(dx, dy)
            if (1 <= b <= 3 and b + 1 <= a <= b + 4) or (i == 15 and dy <= 1) or (i in (0, 14) and dy == 0) or (dx == 7 and dy == 7) or (i == 15 and dy >= 6):
                g[j, i] = ink
    return g


TEETH = "...#.... ..###... .#####.. #######."
WAVE = "#...#... .#.#.#.# ..#...#."
CROSS = "#...#... .#.#..#. ..#..### .#.#..#. #...#..."
FLECK = "#..... ...... ...... ...#.. ...... ......"


def solid(c, k=1):
    return np.full((k, 1), c)


def knit(n=2048):
    rs = np.random.RandomState(21)
    x, y = coords(n)
    r = np.hypot(x, y)
    th = np.arctan2(x, -y) / (2 * math.pi)          # 0 down the front
    flecks = chart(FLECK, CREAM, NAVY)
    lower = [solid(RED, 2), solid(CREAM), chart(WAVE, NAVY, CREAM), solid(CREAM), solid(NAVY, 2)]
    bands = [solid(CREAM, 22), chart("#. .#", NAVY, CREAM), solid(CREAM), solid(RED, 2), solid(CREAM), chart(TEETH, CREAM, NAVY)[::-1],
             flecks, solid(NAVY, 2), solid(RED), solid(NAVY), star(CREAM, NAVY), solid(NAVY), solid(RED), solid(NAVY, 2),
             flecks, flecks, solid(NAVY)] + [solid(CREAM, 2), chart(CROSS, RED, CREAM), solid(CREAM, 2), solid(NAVY, 2)] + [
             flecks, solid(NAVY)] + lower + [star(CREAM, NAVY), solid(NAVY, 2)] + lower[::-1] + [flecks, flecks, flecks]
    row = np.floor(r / ROW).astype(int)
    img = np.zeros((n, n), int)
    col_f = np.zeros((n, n), F)
    at = 0
    for b in bands:
        h, w = b.shape
        here = (row >= at) & (row < at + h)
        mid = (at + h / 2) * ROW
        reps = max(1, round(2 * math.pi * mid / (max(w, 2) * STITCH)))      # whole motifs all the way round
        c = (th[here] * reps * max(w, 2)) + w / 2.0                         # a motif in the middle of the front
        img[here] = b[row[here] - at, np.floor(c).astype(int) % w]
        col_f[here] = c - np.floor(c)
        at += h
    out = YARN[img]
    # each stitch is a little V, its middle and its edges in shade
    fr = r / ROW - row
    v = fr + np.abs(col_f - 0.5) * 0.9
    leg = np.abs((v % 1.0) - 0.5) * 2
    shade = 1.05 - 0.20 * leg ** 3 - 0.13 * np.exp(-((col_f - 0.5) / 0.10) ** 2) - 0.12 * np.exp(-(np.minimum(col_f, 1 - col_f) / 0.09) ** 2)
    yarn = 1 + 0.05 * soft(n, 240, rs) + 0.035 * soft(n, 30, rs) + 0.02 * soft(n, 8, rs)
    return out * (shade * yarn)[..., None]


CLOTHS = {"plain": plain, "argyle": argyle, "sail": sail, "knit": knit}


def save_png(name, arr):
    h, w, _ = arr.shape
    img = bpy.data.images.new(name, w, h, alpha=False)
    rgba = np.ones((h, w, 4), F)
    rgba[..., :3] = np.clip(arr, 0, 1)
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = os.path.join(OUT, name + ".png")
    img.file_format = "PNG"
    img.save()
    print("wrote", img.filepath_raw, w)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = next((a.split("=")[1].split(",") for a in args if a.startswith("--only=")), list(CLOTHS))
    for name in only:
        save_png("cloth_" + name, CLOTHS[name]().astype(F))
