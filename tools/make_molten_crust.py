"""Bakes assets/forge/molten_crust.png, the tiling texture of the Club Forge's
molten lake (MoltenLake, chapter 5):
  C:\\games\\Blender\\blender.exe -b -P tools/make_molten_crust.py   (for its numpy)
R = distance to the nearest crack between crust plates (0 at the crack),
G = broad patches where the crust is thin, B = the crust's own grain."""
import os
import bpy
import numpy as np

N = 512
rng = np.random.default_rng(5)
CELLS = 9


def plates(cells, jitter, seed):
    r = np.random.default_rng(seed)
    pts = (np.stack(np.meshgrid(np.arange(cells), np.arange(cells), indexing="ij"), -1) + 0.5 + r.uniform(-jitter, jitter, (cells, cells, 2))) / cells
    pts = pts.reshape(-1, 2)
    pts = np.concatenate([pts + (i, j) for i in (-1, 0, 1) for j in (-1, 0, 1)])
    pts = pts[(pts > -0.35).all(1) & (pts < 1.35).all(1)]
    return pts


def smooth(f, seed):
    """Tiling noise with `f` waves across."""
    r = np.random.default_rng(seed)
    g = r.uniform(0, 1, (f, f))
    t = np.arange(N) / N * f
    i = np.floor(t).astype(int)
    u = t - i
    u = u * u * (3 - 2 * u)
    a, b = i % f, (i + 1) % f
    top = g[np.ix_(a, a)] * (1 - u)[None, :] + g[np.ix_(a, b)] * u[None, :]
    low = g[np.ix_(b, a)] * (1 - u)[None, :] + g[np.ix_(b, b)] * u[None, :]
    return top * (1 - u)[:, None] + low * u[:, None]


y, x = np.mgrid[0:N, 0:N] / N
# Bend the grid a little so the cracks are not straight.
wx = x + (smooth(12, 1) - 0.5) * 0.05 + (smooth(40, 2) - 0.5) * 0.014
wy = y + (smooth(12, 3) - 0.5) * 0.05 + (smooth(40, 4) - 0.5) * 0.014
pts = plates(CELLS, 0.42, 7)
q = np.stack([wy, wx], -1).reshape(-1, 2)
best = np.full(len(q), 9.0)
second = np.full(len(q), 9.0)
for p in pts:
    d = np.hypot(q[:, 0] - p[0], q[:, 1] - p[1])
    nearer = d < best
    second = np.where(nearer, best, np.minimum(second, d))
    best = np.where(nearer, d, best)
crack = ((second - best) * CELLS).reshape(N, N).clip(0, 1)
broad = smooth(4, 11) * 0.65 + smooth(9, 12) * 0.35
broad = (broad - broad.min()) / (broad.max() - broad.min())
grain = smooth(24, 21) * 0.5 + smooth(64, 22) * 0.3 + smooth(128, 23) * 0.2
path = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "forge", "molten_crust.png"))
im = bpy.data.images.new("crust", N, N)
im.colorspace_settings.name = "Non-Color"
im.pixels.foreach_set(np.stack([crack, broad, grain, np.ones((N, N))], -1).astype(np.float32).ravel())
im.filepath_raw = path
im.file_format = "PNG"
im.save()
print("wrote", path)
