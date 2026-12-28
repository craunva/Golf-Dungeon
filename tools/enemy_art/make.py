"""Bakes the enemy boards into assets/enemies/ (see carve.py).

  C:\\games\\Blender\\5.3\\python\\bin\\python.exe tools/enemy_art/make.py [--only=a,b] [--preview=<dir>]

Writes <name>_front.png, <name>_normal.png, <name>_back.png and outlines.json
(each board's collision outline, which Cutout reads). `--preview` also saves
a lit look at each one and says how far its outline is from the one in
<dir>/old_outlines.json, when that file is there.
"""
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import carve
import figures
import bosses

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
OUT = os.path.join(ROOT, "assets", "enemies")
BOSSES = os.path.join(ROOT, "assets", "bosses")


def _gap(new, old):
	"""Furthest a corner of either outline lies from the other outline (m)."""
	def dist(p, ring):
		best = 1e9
		for i in range(len(ring)):
			ax, ay = ring[i]
			bx, by = ring[(i + 1) % len(ring)]
			ex, ey = bx - ax, by - ay
			t = max(0.0, min(1.0, ((p[0] - ax) * ex + (p[1] - ay) * ey) / (ex * ex + ey * ey + 1e-12)))
			best = min(best, ((p[0] - ax - ex * t) ** 2 + (p[1] - ay - ey * t) ** 2) ** 0.5)
		return best
	return max(max(dist(p, old) for p in new), max(dist(p, new) for p in old))


def _draw_ring(img, b, ring, col):
	"""A closed line (metres from the floor) drawn over a preview."""
	n = len(ring)
	for i in range(n):
		ax, ay = ring[i]
		bx, by = ring[(i + 1) % n]
		steps = int(max(abs(bx - ax), abs(by - ay)) * 100 * carve.PX) + 2
		for s in range(steps + 1):
			t = s / steps
			x = (ax + (bx - ax) * t) * 100
			y = (ay + (by - ay) * t) * 100 - 3.5
			c = int((x + b.wc / 2) * carve.PX)
			r = int((b.hc - y) * carve.PX)
			if 0 <= r < b.h and 0 <= c < b.w:
				img[r, c] = col


def _sheet(shots, preview):
	"""Every preview on one sheet, standing on shared ground lines."""
	import numpy as np
	gap = 24
	h = max(s.shape[0] for s in shots)
	rows = []
	per = 5
	for r in range(0, len(shots), per):
		row = shots[r:r + per]
		w = sum(s.shape[1] for s in row) + gap * (len(row) + 1)
		strip = np.zeros((h + gap * 2, w, 3))
		strip[:] = (0.25, 0.42, 0.24)
		x = gap
		for s in row:
			strip[gap + h - s.shape[0]:gap + h, x:x + s.shape[1]] = s
			x += s.shape[1] + gap
		rows.append(strip)
	wide = max(r.shape[1] for r in rows)
	sheet = np.zeros((sum(r.shape[0] for r in rows), wide, 3))
	sheet[:] = (0.25, 0.42, 0.24)
	y = 0
	for r in rows:
		sheet[y:y + r.shape[0], :r.shape[1]] = r
		y += r.shape[0]
	carve.save_png(os.path.join(preview, "sheet.png"), sheet)


def main():
	only = None
	preview = None
	for a in sys.argv[1:]:
		if a.startswith("--only="):
			only = a[7:].split(",")
		elif a.startswith("--preview="):
			preview = a[10:]
	os.makedirs(OUT, exist_ok=True)
	path = os.path.join(OUT, "outlines.json")
	outlines = json.load(open(path)) if os.path.exists(path) else {}
	old = {}
	if preview and os.path.exists(os.path.join(preview, "old_outlines.json")):
		old = json.load(open(os.path.join(preview, "old_outlines.json")))
	shots = []
	for name, (fn, foot) in figures.FIGURES.items():
		if only and name not in only:
			continue
		t = time.time()
		b = fn()
		carve.save_png(os.path.join(OUT, name + "_front.png"), b.front)
		carve.save_png(os.path.join(OUT, name + "_normal.png"), b.normal)
		parts = ["front", "normal", "back"]
		behind = figures.BACKS[name]() if name in figures.BACKS else None
		if behind is None:      # a bare plank needs no more than half the size
			carve.save_png(os.path.join(OUT, name + "_back.png"), (b.back[0::2, 0::2] + b.back[1::2, 0::2] + b.back[0::2, 1::2] + b.back[1::2, 1::2]) / 4)
		else:           # carved on the back too, sawn to the same line as the front
			back = behind.front.copy()
			back[..., 3] = b.back[..., 3]
			carve.save_png(os.path.join(OUT, name + "_back.png"), back)
			carve.save_png(os.path.join(OUT, name + "_back_normal.png"), behind.normal)
			parts.append("back_normal")
		for part in parts:         # mipmaps on, before Godot first imports it
			imp = os.path.join(OUT, "%s_%s.png.import" % (name, part))
			if not os.path.exists(imp):     # compressed for the graphics card (a Quest has little memory), with mipmaps
				with open(imp, "w", newline="\n") as f:
					f.write('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\ncompress/mode=2\ncompress/normal_map=%d\n'
							'mipmaps/generate=true\ndetect_3d/compress_to=0\n' % (1 if part.endswith("normal") else 2))
		ring = b.outline(foot)
		outlines[name] = {"outline": [list(p) for p in ring], "edge": [[list(p) for p in r] for r in b.rings()]}
		note = ""
		if name in old:
			note = "  top %.3f (was %.3f), outline within %.1f cm of the old" % (max(p[1] for p in ring), old[name]["height"],
					_gap(ring, [tuple(p) for p in old[name]["outline"]]) * 100)
		print("%s  %dx%d  %.1fs  edge of %d points%s" % (name, b.w, b.h, time.time() - t, sum(len(r) for r in outlines[name]["edge"]), note))
		if preview:
			lit = b.preview()
			if name in old:      # the old outline over it, to keep the board's shape
				_draw_ring(lit, b, [tuple(p) for p in old[name]["outline"]], (1.0, 1.0, 1.0))
			carve.save_png(os.path.join(preview, name + "_lit.png"), lit)
			shots.append(b.preview())
			if behind is not None:
				shots.append(behind.preview())
	# The bosses' boards and the forest's animals: a front and its relief, no
	# collision outline (nothing touches them) and no plank back.
	os.makedirs(BOSSES, exist_ok=True)
	for name, fn in bosses.BOARDS.items():
		if only and not any(name == o or name.startswith(o + "_") for o in only):
			continue
		t = time.time()
		b = fn()
		for part, img in (("front", b.front), ("normal", b.normal)):
			carve.save_png(os.path.join(BOSSES, "%s_%s.png" % (name, part)), img)
			imp = os.path.join(BOSSES, "%s_%s.png.import" % (name, part))
			if not os.path.exists(imp):
				with open(imp, "w", newline="\n") as f:
					f.write('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\ncompress/mode=2\ncompress/normal_map=%d\n'
							'mipmaps/generate=true\ndetect_3d/compress_to=0\n' % (1 if part == "normal" else 2))
		print("%s  %dx%d  %.1fs" % (name, b.w, b.h, time.time() - t))
		if preview:
			carve.save_png(os.path.join(preview, name + "_lit.png"), b.preview())
			shots.append(b.preview())
	if preview and shots:
		_sheet(shots, preview)
	with open(path, "w") as f:
		f.write("{\n" + ",\n".join('\t"%s": %s' % (k, json.dumps(v, separators=(",", ":"))) for k, v in sorted(outlines.items())) + "\n}\n")


main()
