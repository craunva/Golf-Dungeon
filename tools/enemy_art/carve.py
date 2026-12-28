"""Carved wooden figures for the enemy boards (2026-12-27).

Casey found the enemies painted in code from ellipses and boxes "very AI
drawn". Here an enemy is a plank sawn to its outline, carved in low relief
with a chisel and painted in a few earth pigments that have worn off the
edges. A figure is written as pieces (outlines in centimetres, how far each
stands out of the board, its paint); this module turns them into a height
field, cuts it into chisel facets, and bakes three pictures:

  <name>_front.png   colour and cut-out (alpha), light only from above
  <name>_normal.png  the carving as a normal map, so the game's own lights
                     rake across it
  <name>_back.png    the plank's sawn back

Run with Blender's own Python (it has numpy, nothing else is needed):
  C:\\games\\Blender\\5.3\\python\\bin\\python.exe tools/enemy_art/make.py

Frame: x across in cm, 0 in the middle, + to the viewer's right; y up in cm
from the picture's bottom edge (the board's foot is just below it).
"""
import math
import struct
import zlib

import numpy as np

PX = 10.24          # pixels per centimetre: a 50 cm board is 512 wide

# Pigments: earths and soot, nothing brighter than a painted church door.
BONE = (0.84, 0.78, 0.63)
CHALK = (0.88, 0.85, 0.77)
IRON = (0.30, 0.31, 0.33)
STEEL = (0.47, 0.49, 0.50)
BRONZE = (0.60, 0.45, 0.22)
OCHRE = (0.74, 0.56, 0.24)
OXIDE = (0.54, 0.20, 0.15)
EMBER = (0.78, 0.40, 0.14)     # coals and hot slag: paint, never a glow
WOAD = (0.22, 0.32, 0.43)
MOSS = (0.36, 0.47, 0.27)
VERDIGRIS = (0.34, 0.50, 0.42)
SOOT = (0.11, 0.095, 0.09)
LEATHER = (0.33, 0.21, 0.13)
HIDE = (0.50, 0.36, 0.22)
PLUM = (0.33, 0.22, 0.34)
SKIN = (0.76, 0.56, 0.42)
STONE = (0.50, 0.50, 0.49)
SNOW = (0.90, 0.92, 0.94)
OAK = (0.50, 0.35, 0.20)      # the bare wood under the paint
OAK_DARK = (0.30, 0.20, 0.12)


def _hash(i, j, k, salt):
	"""Random floats in 0..1 from integer arrays (the same on every run)."""
	h = (i.astype(np.int64) * 73856093) ^ (j.astype(np.int64) * 19349663) ^ (np.int64(k) * 83492791) ^ np.int64(salt * 2654435761)
	h = (h ^ (h >> 13)) * 1274126177
	h = (h ^ (h >> 16)) & 0xFFFFFF
	return h / float(0xFFFFFF)


def blur(a, r):
	"""Soft blur of radius about `r` pixels (three box passes)."""
	r = int(max(1, round(r)))
	out = a.astype(np.float64)
	for _ in range(3):
		for axis in (0, 1):
			pad = [(0, 0)] * out.ndim
			pad[axis] = (r + 1, r)
			p = np.pad(out, pad, mode="edge")
			c = np.cumsum(p, axis=axis)
			n = out.shape[axis]
			hi = np.take(c, np.arange(2 * r + 1, 2 * r + 1 + n), axis=axis)
			lo = np.take(c, np.arange(0, n), axis=axis)
			out = (hi - lo) / (2 * r + 1)
	return out


def noise(shape, scale, seed, stretch=(1.0, 1.0)):
	"""Smooth noise in -1..1 with blobs about `scale` pixels (stretched in y, x)."""
	h, w = shape
	sy, sx = scale * stretch[0], scale * stretch[1]
	gh, gw = int(h / sy) + 3, int(w / sx) + 3
	g = np.random.default_rng(seed).random((gh, gw)) * 2 - 1
	y = np.arange(h) / sy
	x = np.arange(w) / sx
	y0 = y.astype(int)
	x0 = x.astype(int)
	fy = (y - y0)[:, None]
	fx = (x - x0)[None, :]
	fy = fy * fy * (3 - 2 * fy)
	fx = fx * fx * (3 - 2 * fx)
	a = g[y0][:, x0]
	b = g[y0][:, x0 + 1]
	c = g[y0 + 1][:, x0]
	d = g[y0 + 1][:, x0 + 1]
	return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fibre(shape, seed, ry, rx):
	"""Fine random streaks about `ry` by `rx` pixels, -1..1 (no lattice)."""
	a = np.random.default_rng(seed).random(shape) - 0.5
	for axis, r in ((0, ry), (1, rx)):
		r = int(round(r))
		if r < 1:
			continue
		for _ in range(2):
			pad = [(0, 0), (0, 0)]
			pad[axis] = (r + 1, r)
			c = np.cumsum(np.pad(a, pad, mode="wrap"), axis=axis)
			n = a.shape[axis]
			a = (np.take(c, np.arange(2 * r + 1, 2 * r + 1 + n), axis=axis) - np.take(c, np.arange(0, n), axis=axis)) / (2 * r + 1)
	return a / (np.abs(a).max() + 1e-9)


# ------------------------------------------------------------------ outlines

def curve(pts, per=10):
	"""A closed smooth line through the points (Catmull-Rom). A point given
	twice in a row makes a corner."""
	p = np.array(pts, dtype=float)
	n = len(p)
	out = []
	for i in range(n):
		p0, p1, p2, p3 = p[(i - 1) % n], p[i], p[(i + 1) % n], p[(i + 2) % n]
		if np.allclose(p1, p2):
			continue
		for s in range(per):
			t = s / per
			out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
	return np.array(out)


def poly(pts):
	return np.array(pts, dtype=float)


def oval(cx, cy, rx, ry, turn=0.0, n=40, squash=0.0):
	"""An oval, a little egg shaped with `squash` (wider below when > 0)."""
	t = np.linspace(0, 2 * math.pi, n, endpoint=False)
	x = np.cos(t) * rx * (1 + squash * -np.sin(t) * 0.5)
	y = np.sin(t) * ry
	c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
	return np.stack([cx + x * c - y * s, cy + x * s + y * c], axis=1)


def mirror(pts):
	p = np.array(pts, dtype=float).copy()
	p[:, 0] = -p[:, 0]
	return p[::-1]


def shift(pts, dx=0.0, dy=0.0, scale=1.0, about=(0.0, 0.0)):
	p = np.array(pts, dtype=float).copy()
	p[:, 0] = (p[:, 0] - about[0]) * scale + about[0] + dx
	p[:, 1] = (p[:, 1] - about[1]) * scale + about[1] + dy
	return p


class Stroke:
	"""A line of joints with a thickness at each: limbs, shafts, bones."""
	def __init__(self, pts, widths):
		self.pts = np.array(pts, dtype=float)
		self.w = [float(widths)] * len(pts) if np.isscalar(widths) else [float(v) for v in widths]


def _sd_poly(X, Y, pts):
	d2 = np.full(X.shape, 1e18)
	inside = np.zeros(X.shape, dtype=bool)
	n = len(pts)
	for i in range(n):
		ax, ay = pts[i]
		bx, by = pts[(i + 1) % n]
		ex, ey = bx - ax, by - ay
		px, py = X - ax, Y - ay
		t = np.clip((px * ex + py * ey) / (ex * ex + ey * ey + 1e-12), 0, 1)
		dx, dy = px - ex * t, py - ey * t
		d2 = np.minimum(d2, dx * dx + dy * dy)
		if ey != 0:
			inside ^= ((ay > Y) != (by > Y)) & (X < ex * (Y - ay) / ey + ax)
	d = np.sqrt(d2)
	return np.where(inside, -d, d)


def _sd_stroke(X, Y, s):
	d = np.full(X.shape, 1e9)
	for i in range(len(s.pts) - 1):
		ax, ay = s.pts[i]
		bx, by = s.pts[i + 1]
		ex, ey = bx - ax, by - ay
		px, py = X - ax, Y - ay
		t = np.clip((px * ex + py * ey) / (ex * ex + ey * ey + 1e-12), 0, 1)
		r = (s.w[i] + (s.w[i + 1] - s.w[i]) * t) / 2
		d = np.minimum(d, np.hypot(px - ex * t, py - ey * t) - r)
	return d


# --------------------------------------------------------------------- board

class Board:
	def __init__(self, name, w_cm, h_cm, seed=1, wood=OAK):
		self.name = name
		self.wc, self.hc = float(w_cm), float(h_cm)
		# Whole blocks of four pixels, as texture compression wants them.
		self.w, self.h = int(round(w_cm * PX / 4)) * 4, int(round(h_cm * PX / 4)) * 4
		ys, xs = np.mgrid[0:self.h, 0:self.w]
		self.X = (xs + 0.5) / PX - w_cm / 2
		self.Y = h_cm - (ys + 0.5) / PX
		self.H = np.zeros((self.h, self.w))
		self.sd = np.full((self.h, self.w), 1e9)
		self.col = np.zeros((self.h, self.w, 3))
		self.col[:] = wood
		self.wood = wood
		self.bare = np.ones((self.h, self.w))          # 1 = unpainted wood
		self.gloss = np.zeros((self.h, self.w))
		self.piece = np.zeros((self.h, self.w), dtype=np.int32)
		self.gen = np.zeros((self.h, self.w), dtype=np.int32)
		self.facets = {0: (0.7, 80.0, 5.0, 1.0)}        # piece -> flute width cm, angle, times as long, depth
		self.seed = seed
		self._n = 0
		self._details = []
		self._wob = noise((self.h, self.w), 28, seed * 7 + 1) * 0.07 + noise((self.h, self.w), 9, seed * 7 + 2) * 0.025

	# -- shapes
	def _sd(self, shape, wobble=True):
		if isinstance(shape, Stroke):
			pts = shape.pts
			pad = max(shape.w) / 2 + 0.6
			fn = lambda X, Y: _sd_stroke(X, Y, shape)
		else:
			pts = np.asarray(shape)
			pad = 0.6
			fn = lambda X, Y: _sd_poly(X, Y, pts)
		x0 = int(max(0, math.floor((pts[:, 0].min() - pad + self.wc / 2) * PX)))
		x1 = int(min(self.w, math.ceil((pts[:, 0].max() + pad + self.wc / 2) * PX)))
		y0 = int(max(0, math.floor((self.hc - pts[:, 1].max() - pad) * PX)))
		y1 = int(min(self.h, math.ceil((self.hc - pts[:, 1].min() + pad) * PX)))
		if x1 <= x0 or y1 <= y0:
			return None, None
		box = (slice(y0, y1), slice(x0, x1))
		sd = fn(self.X[box], self.Y[box])
		if wobble:
			sd = sd + self._wob[box]      # a hand does not saw a true line
		return box, sd

	@staticmethod
	def _rise(depth, bevel, profile):
		if bevel is None:
			bevel = max(depth.max(), 1e-3)
		t = np.clip(depth / max(bevel, 1e-4), 0, 1)
		if profile == "round":
			return np.sqrt(1 - (1 - t) ** 2)
		if profile == "soft":
			return t * t * (3 - 2 * t)
		return t                         # "chamfer"

	# -- masses (carved first, then cut into facets)
	def add(self, shape, h, col=None, z=0.0, bevel=None, profile="round", on=False,
			facet=None, gloss=0.0, bare=False):
		"""A raised piece. `h` cm proud at its middle, rising over `bevel` cm
		from its edge (None: one dome). `on`: it sits on whatever is carved
		under it and follows its shape; else it stands from the board at `z`.
		`facet` (size cm, angle deg, stretch, strength) says how the chisel
		went over it."""
		if on and facet is None:
			self._details.append(("dab", self._n, shape, h, bevel, col, gloss, profile, 0.0, z))
			return
		box, sd = self._sd(shape)
		if box is None:
			return
		self._n += 1
		ins = sd < 0
		up = self._rise(np.maximum(-sd, 0), bevel, profile) * h
		H = self.H[box]
		if on:
			new = H + z + up
			win = ins
		else:
			new = z + up
			win = ins & ((new >= H) | (self.sd[box] >= 0))
		H[win] = new[win]
		if col is not None or bare:
			self.col[box][win] = self.wood if bare else col
			self.bare[box][win] = 1.0 if bare else 0.0
			self.gloss[box][win] = gloss
		if facet is not None or not on:
			self.piece[box][win] = self._n
			if facet is None and isinstance(shape, Stroke):      # along the limb
				d = shape.pts[-1] - shape.pts[0]
				facet = (0.6, math.degrees(math.atan2(d[1], d[0])), 5.0, 1.0)
			self.facets[self._n] = facet if facet is not None else self.facets[0]
		self.gen[box][win] = self._n
		if not on:
			self.sd[box] = np.minimum(self.sd[box], sd)

	# -- details (cut and painted after the facets, so they stay crisp)
	def cut(self, shape, depth, width=None, col=SOOT, stain=0.85, bevel=0.25):
		"""A groove along a Stroke (V, `width` wide) or a hollow in a closed
		outline, stained with `col` at the bottom."""
		self._details.append(("cut", self._n, shape, depth, width, col, stain, bevel))

	def dab(self, shape, col, h=0.0, bevel=0.3, gloss=0.0, profile="round", soft=0.0):
		"""Paint (and with `h` a little raised bead) on what is carved there."""
		self._details.append(("dab", self._n, shape, h, bevel, col, gloss, profile, soft, 0.0))

	def _apply_details(self, H):
		for d in self._details:
			kind, gen, shape = d[0], d[1], d[2]
			if kind == "cut":
				_, _, _, depth, width, col, stain, bevel = d
				if isinstance(shape, Stroke):
					if width is not None:
						shape = Stroke(shape.pts, width)
					box, sd = self._sd(shape, wobble=False)
					if box is None:
						continue
					half = np.maximum(max(shape.w) / 2, 1e-3)
					f = np.clip(-sd / half, 0, 1)
				else:
					box, sd = self._sd(shape)
					if box is None:
						continue
					f = np.clip(-sd / bevel, 0, 1)
				ok = (self.gen[box] <= gen) & (self.sd[box] < 0)
				f = np.where(ok, f, 0.0)
				H[box] -= depth * f
				if col is not None:
					k = (np.clip(f * 1.6, 0, 1) * stain)[..., None]
					self.col[box] = self.col[box] * (1 - k) + np.array(col) * k
					self.bare[box] = self.bare[box] * (1 - k[..., 0])
			else:
				_, _, _, h, bevel, col, gloss, profile, soft, z = d
				box, sd = self._sd(shape)
				if box is None:
					continue
				ok = (self.gen[box] <= gen) & (self.sd[box] < 0)
				ins = (sd < 0) & ok
				if h != 0.0 or z != 0.0:
					H[box] += np.where(ins, z + self._rise(np.maximum(-sd, 0), bevel, profile) * h, 0.0)
				if col is None:
					continue
				if soft > 0:
					k = (np.clip(-sd / soft, 0, 1) * ok)[..., None]
					self.col[box] = self.col[box] * (1 - k) + np.array(col) * k
					self.bare[box] = self.bare[box] * (1 - k[..., 0])
				else:
					self.col[box][ins] = col
					self.bare[box][ins] = 0.0
					self.gloss[box][ins] = gloss

	# -- tool marks
	def _tooled(self):
		"""The shape with the gouge's marks in it: long shallow flutes, each
		piece cut along its own direction (`facet`: flute width cm, angle,
		how many times longer than wide, depth 0..1). Returns the marks alone
		and a tone for each flute."""
		xs = self.X * PX
		ys = self.Y * PX
		shp = self.H.shape
		marks = np.zeros(shp)
		tone = np.zeros(shp)
		for pid, (size, ang, stretch, power) in self.facets.items():
			m = self.piece == pid
			if not m.any() or size <= 0 or power <= 0:
				continue
			c, s = math.cos(math.radians(ang)), math.sin(math.radians(ang))
			u = (xs[m] * c + ys[m] * s) / (size * PX * stretch)
			v = (-xs[m] * s + ys[m] * c) / (size * PX)
			iv = np.floor(v).astype(np.int64)
			# Each row of flutes is shifted along itself and a little uneven in width.
			u = u + _hash(iv, iv * 0, pid, self.seed + 5) * 7.0
			iu = np.floor(u).astype(np.int64)
			fu = u - iu
			fv = v - iv
			# Across: a scoop. Along: it runs out at both ends.
			across = (fv - 0.5) ** 2 * 4.0
			along = np.clip((0.5 - np.abs(fu - 0.5)) * 5.0, 0, 1)
			deep = 0.55 + 0.45 * _hash(iu, iv, pid, self.seed + 7)
			marks[m] = -(1.0 - across) * along * deep * 0.045 * power * min(size, 1.6)
			tone[m] = (_hash(iu, iv, pid, self.seed + 9) - 0.5) * along * (1.0 - across)
		return marks, tone

	# -- bake
	def bake(self, facet_tone=0.07, wear=1.0, baked_light=0.30, normal_strength=1.0):
		mask = self.sd < 0
		depth_in = np.clip(-self.sd, 0, None)
		marks, tone = self._tooled()
		H = self.H.copy()
		self._apply_details(H)
		form = np.where(mask, H, 0.0)                  # the shape without tool marks
		H = H + marks
		# The sawn edge is eased with a knife all the way round.
		ease = np.clip(1 - depth_in / 0.22, 0, 1)
		H = H - 0.16 * ease * ease
		H = np.where(mask, H, 0.0)
		# Wood: grain running up the plank, a few darker growth lines.
		shp = (self.h, self.w)
		warp = noise(shp, 60, self.seed + 31, (3.0, 1.0)) * 14 + noise(shp, 16, self.seed + 32, (4.0, 1.0)) * 3
		xs = np.arange(self.w)[None, :] + warp
		period = 15.0 + 5.0 * noise(shp, 90, self.seed + 35, (1.0, 0.4))
		grain = 0.5 + 0.5 * np.sin(xs * 2 * math.pi / period)
		grain = grain ** 2 * (0.6 + 0.4 * noise(shp, 50, self.seed + 36, (3.0, 1.0)))
		fine = fibre(shp, self.seed + 33, 14, 1)
		wood_v = 1.0 - 0.14 * grain + 0.07 * fine + 0.05 * noise(shp, 40, self.seed + 34)
		H = H - 0.006 * grain * mask                    # grain you can feel
		# Normal map (OpenGL: +Y is up on the board).
		Hs = blur(H, 0.6)
		gx = np.zeros_like(H)
		gy = np.zeros_like(H)
		gx[:, 1:-1] = (Hs[:, 2:] - Hs[:, :-2]) * PX / 2
		gy[1:-1, :] = (Hs[:-2, :] - Hs[2:, :]) * PX / 2     # up the board
		nx, ny, nz = -gx * normal_strength, -gy * normal_strength, np.ones_like(H)
		ln = np.sqrt(nx * nx + ny * ny + nz * nz)
		nx, ny, nz = nx / ln, ny / ln, nz / ln
		# Hollows hold dirt and shadow, ridges lose their paint.
		wide = blur(form, 7)
		near = blur(form, 2.6)
		hollow = np.clip((wide - form) / 0.35, 0, 1)
		ridge = np.clip((form - near) / 0.07, 0, 1)
		ao = 1.0 - 0.42 * hollow ** 0.8
		# Paint: thin, brushed, a little uneven; rubbed through on ridges,
		# along the sawn edge and in a few patches.
		brush = fibre(shp, self.seed + 41, 1, 9) * 0.06 + noise(shp, 22, self.seed + 42) * 0.05
		patch = noise(shp, 26, self.seed + 43) * 0.5 + noise(shp, 7, self.seed + 44) * 0.5
		rub = ridge * 0.9 + np.clip(1 - depth_in / 0.35, 0, 1) * 0.55 + np.clip(patch - 0.35, 0, 1) * 1.6
		rub = rub + grain * 0.18 - 0.30
		rub = np.clip(rub * wear, 0, 1)
		rub = np.where(self.gloss > 0.01, rub * 0.35, rub)
		rub = np.maximum(rub, self.bare)
		paint = self.col * (1.0 + brush + tone * facet_tone * 2.0)[..., None]
		paint = paint * (1.0 - 0.04 * grain[..., None])     # the grain shows through thin paint
		wood = np.array(self.wood)[None, None, :] * wood_v[..., None] * (1.0 + tone * facet_tone)[..., None]
		rgb = paint * (1 - rub[..., None]) + wood * rub[..., None]
		# Soot and dirt in the hollows.
		rgb = rgb * ao[..., None]
		rgb = rgb * (1 - 0.25 * hollow[..., None]) + np.array(OAK_DARK) * 0.25 * hollow[..., None]
		# A little light from above baked in, so the carving reads in flat light too.
		L = np.array([-0.35, 0.62, 0.70])
		L = L / np.linalg.norm(L)
		lit = nx * L[0] + ny * L[1] + nz * L[2]
		rgb = rgb * (1.0 + baked_light * (lit - L[2]) / L[2])[..., None]
		# A glaze catches a painted highlight.
		spec = np.clip((nx * -0.3 + ny * 0.55 + nz * 0.78) - 0.93, 0, 1) * 9.0 * self.gloss
		rgb = rgb + spec[..., None] * 0.22
		rgb = np.clip(rgb, 0, 1)
		alpha = np.clip(0.5 - self.sd * PX, 0, 1)
		self.out_mask = mask
		self.out_h = H
		self.front = np.dstack([_bleed(rgb, mask), alpha])
		self.normal = np.dstack([nx * 0.5 + 0.5, ny * 0.5 + 0.5, nz * 0.5 + 0.5])
		self.normal[~mask] = (0.5, 0.5, 1.0)
		# The back: the plank as the saw left it, darker, with a pencil line or two.
		saw = 0.5 + 0.5 * np.sin((self.Y * 5.5 + self.X * 0.9 + noise(shp, 30, self.seed + 51) * 1.2) * 2 * math.pi / 1.0)
		back = np.array(self.wood)[None, None, :] * (0.62 * wood_v * (1.0 - 0.05 * saw))[..., None]
		back = back * (1.0 - 0.25 * np.clip(1 - depth_in / 0.5, 0, 1))[..., None]
		back = np.clip(back, 0, 1)
		self.back = np.dstack([_bleed(back, mask), alpha])[:, ::-1]
		return self

	def outline(self, foot_cm, lift=3.5, foot_h=4.0):
		"""The board's collision outline as Cutout works it out: the hull of
		the picture and the foot, in metres from the floor."""
		pts = [(-foot_cm / 2, 0.0), (foot_cm / 2, 0.0), (-foot_cm / 2, foot_h), (foot_cm / 2, foot_h)]
		a = self.front[..., 3] > 0.5
		for y in range(0, self.h, 4):
			row = np.nonzero(a[y])[0]
			if len(row) == 0:
				continue
			for yy in (y, min(self.h, y + 4)):
				py = lift + self.hc * (1.0 - yy / self.h)
				pts.append(((row[0] / self.w - 0.5) * self.wc, py))
				pts.append((((row[-1] + 1) / self.w - 0.5) * self.wc, py))
		return [(round(x / 100, 4), round(y / 100, 4)) for x, y in hull(pts)]

	def rings(self, lift=3.5, tol=0.15):
		"""The sawn edge all the way round (and round any hole sawn through),
		as closed lines in metres from the floor, the wood on the left: what
		the game builds the plank's side from."""
		a = np.pad(self.front[..., 3] > 0.5, 1)
		nxt = {}
		ins = a[1:-1, 1:-1]
		for dr, dc, (x0, y0), (x1, y1) in ((-1, 0, (1, 0), (0, 0)), (1, 0, (0, 1), (1, 1)), (0, -1, (0, 0), (0, 1)), (0, 1, (1, 1), (1, 0))):
			out = ~a[1 + dr:a.shape[0] - 1 + dr, 1 + dc:a.shape[1] - 1 + dc]
			rs, cs = np.nonzero(ins & out)
			for r, c in zip(rs.tolist(), cs.tolist()):
				nxt.setdefault((c + x0, r + y0), []).append((c + x1, r + y1))
		loops = []
		while nxt:
			start = next(iter(nxt))
			loop = [start]
			cur = start
			while True:
				ends = nxt[cur]
				to = ends.pop()
				if not ends:
					del nxt[cur]
				if to == start:
					break
				loop.append(to)
				cur = to
			if len(loop) >= 16:
				loops.append(loop)
		out = []
		for loop in loops:
			pts = [(c / PX - self.wc / 2, self.hc - r / PX + lift) for c, r in loop]
			pts = _simplify(pts, tol)
			if len(pts) >= 3:
				out.append([(round(x / 100, 4), round(y / 100, 4)) for x, y in pts])
		return out

	def preview(self, ground=(0.25, 0.42, 0.24), light=(-0.5, 0.45, 0.74), amb=0.42):
		"""How it will look lit in the game, roughly: for looking at here."""
		L = np.array(light)
		L = L / np.linalg.norm(L)
		n = self.normal * 2 - 1
		lit = np.clip(n[..., 0] * L[0] + n[..., 1] * L[1] + n[..., 2] * L[2], 0, 1)
		rgb = self.front[..., :3] * (amb + (1 - amb) * lit / L[2])[..., None]
		a = self.front[..., 3:4]
		bg = np.zeros_like(rgb)
		bg[:] = ground
		return np.clip(rgb * a + bg * (1 - a), 0, 1)


def _bleed(rgb, mask, steps=10):
	"""Carry the edge colours outwards, so filtering never mixes in black."""
	out = rgb.copy()
	have = mask.copy()
	for _ in range(steps):
		acc = np.zeros_like(out)
		cnt = np.zeros(mask.shape)
		for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
			sh = np.roll(have, (dy, dx), axis=(0, 1))
			acc += np.roll(out, (dy, dx), axis=(0, 1)) * sh[..., None]
			cnt += sh
		new = (~have) & (cnt > 0)
		out[new] = acc[new] / cnt[new][..., None]
		have = have | new
	out[~have] = out[have].mean(axis=0) if have.any() else 0.0
	return out


def _simplify(pts, tol):
	"""A closed line with the points it can do without taken out."""
	n = len(pts)
	far = max(range(n), key=lambda i: (pts[i][0] - pts[0][0]) ** 2 + (pts[i][1] - pts[0][1]) ** 2)

	def run(seg):
		keep = [True] * len(seg)
		stack = [(0, len(seg) - 1)]
		for i in range(1, len(seg) - 1):
			keep[i] = False
		while stack:
			i, j = stack.pop()
			if j <= i + 1:
				continue
			ax, ay = seg[i]
			bx, by = seg[j]
			ex, ey = bx - ax, by - ay
			ln = (ex * ex + ey * ey) ** 0.5 + 1e-12
			best, at = 0.0, -1
			for k in range(i + 1, j):
				d = abs((seg[k][0] - ax) * ey - (seg[k][1] - ay) * ex) / ln
				if d > best:
					best, at = d, k
			if best > tol:
				keep[at] = True
				stack.append((i, at))
				stack.append((at, j))
		return [p for p, k in zip(seg, keep) if k]
	first = run(pts[:far + 1])
	second = run(pts[far:] + [pts[0]])
	return first[:-1] + second[:-1]


def hull(points):
	pts = sorted(set(points))
	if len(pts) < 3:
		return pts

	def cross(o, a, b):
		return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
	lower, upper = [], []
	for p in pts:
		while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
			lower.pop()
		lower.append(p)
	for p in reversed(pts):
		while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
			upper.pop()
		upper.append(p)
	return lower[:-1] + upper[:-1]


def save_png(path, img):
	"""`img`: h x w x 3 or 4 floats in 0..1."""
	a = (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)
	h, w, c = a.shape
	raw = np.zeros((h, w * c + 1), dtype=np.uint8)
	raw[:, 1:] = a.reshape(h, w * c)

	def chunk(tag, data):
		return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
	with open(path, "wb") as f:
		f.write(b"\x89PNG\r\n\x1a\n")
		f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6 if c == 4 else 2, 0, 0, 0)))
		f.write(chunk(b"IDAT", zlib.compress(raw.tobytes(), 6)))
		f.write(chunk(b"IEND", b""))
