"""The enemies as carved figures (see carve.py). One function a picture;
each returns a baked Board. Sizes are the boards' own: the picture is as
wide and as tall as `Cutout.picture_size` gives its kind, and a figure
stands as tall as the old painted one did, so the game plays the same.
"""
import math

from carve import (Board, Stroke, curve, poly, oval, mirror, shift,
		BONE, CHALK, IRON, STEEL, BRONZE, OCHRE, OXIDE, WOAD, MOSS, VERDIGRIS, SOOT,
		LEATHER, HIDE, PLUM, SKIN, STONE, SNOW, OAK, OAK_DARK)


def _ring(cx, cy, r, n, start=0.0):
	return [(cx + math.cos(math.radians(start + i * 360.0 / n)) * r, cy + math.sin(math.radians(start + i * 360.0 / n)) * r) for i in range(n)]


def _pie(cx, cy, r, a0, a1, n=14):
	pts = [(cx, cy)]
	for i in range(n + 1):
		a = math.radians(a0 + (a1 - a0) * i / n)
		pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
	return poly(pts)


def _round_shield(b, cx, cy, r, a, c, rim=LEATHER, turn=20.0, boss=IRON, z=0.7):
	"""A plank shield: two colours in quarters, iron boss, a few rivets."""
	b.add(oval(cx, cy, r, r, n=48), h=1.3, z=z, col=rim, bevel=r * 0.8, profile="soft", facet=(0.9, 80 + turn * 0.3, 7, 0.8))
	b.dab(oval(cx, cy, r - 1.1, r - 1.1, n=48), a)
	b.dab(_pie(cx, cy, r - 1.1, turn, turn + 90), c)
	b.dab(_pie(cx, cy, r - 1.1, turn + 180, turn + 270), c)
	for off in (-0.62, -0.2, 0.24, 0.66):       # the joints between its planks
		x = cx + off * r
		half = math.sqrt(max(r * r - (off * r) ** 2, 0.0)) - 0.9
		b.cut(Stroke([(x - 0.2, cy - half), (x + 0.25, cy + half)], 0.5), 0.35, stain=0.6)
	b.add(oval(cx, cy, r * 0.29, r * 0.29, n=24), h=1.5, on=True, col=boss, facet=(0.5, 30, 2.5, 0.6), gloss=0.15)
	for px, py in _ring(cx, cy, r * 0.42, 5, turn + 12):
		b.dab(oval(px, py, 0.42, 0.42, n=10), boss, h=0.22, bevel=0.3)
	for px, py in _ring(cx, cy, r - 0.55, 9, turn):
		b.dab(oval(px, py, 0.36, 0.36, n=10), boss, h=0.18, bevel=0.25)


# ------------------------------------------------------------------ barrow

def patroller():
	"""The barrow's spearman: a draugr hunched under an iron cap, shield up."""
	b = Board("patroller", 50, 68.75, seed=3)
	# Spear, behind all the rest.
	b.add(Stroke([(16.5, 0.0), (16.0, 30), (15.6, 60.5)], 1.8), h=0.8, col=HIDE, bevel=0.9, facet=(0.6, 89, 9, 0.8))
	b.add(curve([(15.4, 68.5), (15.4, 68.5), (17.8, 63.0), (16.6, 59.4), (14.4, 59.4), (13.2, 63.0)]), h=0.9, col=STEEL, bevel=1.8,
			facet=(0.7, 88, 6, 0.6), gloss=0.2)
	b.cut(Stroke([(15.45, 60.5), (15.4, 67.2)], 0.4), 0.2, stain=0.35)
	b.add(Stroke([(14.7, 58.9), (16.5, 58.9)], 1.9), h=0.35, on=True, col=BRONZE)
	# Shins and turned shoes.
	for side in (-1, 1):
		off = 0.7 if side > 0 else 0.0
		b.add(Stroke([(side * 6.2 + off, 15.0), (side * 6.6 + off, 4.6)], [3.1, 2.5]), h=1.1, col=BONE, bevel=1.2)
		foot = curve([(-11.6, 0.0), (-11.6, 0.0), (-11.3, 3.4), (-7.6, 5.3), (-3.7, 4.5), (-2.6, 0.0), (-2.6, 0.0)])
		b.add(foot if side < 0 else shift(mirror(foot), off + 0.3), h=1.3, col=LEATHER, bevel=2.0, facet=(0.7, 10 * -side, 4, 0.9))
		b.cut(Stroke([(side * 4.2 + off, 4.2), (side * 9.6 + off, 3.4)], 0.45), 0.3, stain=0.5)
	# Left sleeve goes behind the shield.
	b.add(Stroke([(-10.4, 39.6), (-14.2, 33.6)], [4.4, 4.0]), h=1.2, col=WOAD, bevel=1.6)
	# Long ragged tunic.
	b.add(poly([(-10.2, 41.6), (-11.2, 34), (-11.8, 24), (-13.1, 13.6), (-10.2, 15.7), (-7.8, 12.5), (-4.8, 15.3), (-1.6, 12.7), (1.4, 15.5),
			(4.6, 12.5), (7.6, 15.5), (10.4, 12.7), (13.5, 14.0), (12.3, 24), (11.6, 34), (10.6, 41.6)]), h=1.6, bevel=2.4, col=WOAD,
			facet=(0.9, 90, 8, 1.0))
	for x0, x1 in ((-7.6, -9.4), (-3.2, -4.2), (1.6, 2.0), (5.8, 7.4)):
		b.cut(Stroke([(x0, 25.2), (x1, 15.8)], [0.5, 0.9]), 0.35, col=(0.13, 0.19, 0.27), stain=0.7)
	# The tear in the chest, and what shows through it.
	b.cut(curve([(-5.4, 40.8), (5.8, 40.8), (4.6, 34.4), (0.4, 29.8), (-4.0, 34.4)]), 0.55, col=SOOT, stain=0.92, bevel=0.5)
	for i, y in enumerate((38.9, 36.4, 34.0)):
		reach = 4.3 - i * 0.9
		b.dab(Stroke([(-0.3, y), (-reach, y - 0.8)], [1.2, 1.0]), BONE, h=0.45, bevel=0.5)
		b.dab(Stroke([(0.7, y), (reach + 0.5, y - 0.8)], [1.2, 1.0]), BONE, h=0.45, bevel=0.5)
	b.dab(Stroke([(0.2, 40.2), (0.2, 32.4)], [1.3, 1.0]), BONE, h=0.5, bevel=0.5)
	# Belt with a hanging end.
	b.add(Stroke([(-11.9, 27.2), (0, 26.6), (12.1, 27.0)], 2.6), h=0.5, on=True, col=LEATHER)
	b.add(Stroke([(2.7, 26.4), (3.5, 20.6)], [1.7, 1.5]), h=0.4, on=True, col=LEATHER)
	b.dab(oval(3.55, 20.3, 0.95, 1.0, n=12), BRONZE, h=0.25)
	b.dab(poly([(-1.0, 25.4), (2.0, 25.4), (2.0, 28.0), (-1.0, 28.0)]), BRONZE, h=0.35, bevel=0.4)
	b.cut(oval(0.5, 26.7, 0.6, 0.6, n=10), 0.3, bevel=0.3)
	# Right arm: sleeve, then bare bone up to a fist round the spear.
	b.add(Stroke([(10.4, 39.6), (13.2, 33.0)], [4.4, 3.8]), h=1.4, col=WOAD, bevel=1.6)
	b.add(Stroke([(13.2, 33.2), (15.7, 38.8)], [2.3, 2.0]), h=1.6, col=BONE, bevel=1.0)
	b.add(oval(15.8, 39.7, 2.3, 2.0), h=2.0, col=BONE, facet=(0.5, 0, 3, 0.6))
	for dy in (-0.7, 0.2, 1.0):
		b.cut(Stroke([(14.0, 39.7 + dy), (17.6, 39.6 + dy)], 0.3), 0.25)
	# Shield.
	_round_shield(b, -13.1, 29.4, 11.2, OCHRE, OXIDE, turn=24.0, z=0.8)
	# Skull, sunk between the shoulders: long jaw, hollow stare.
	bone_cut = (0.6, 60, 4, 0.9)
	b.add(curve([(-6.4, 46.6), (7.4, 46.6), (6.8, 41.6), (4.0, 38.5), (-3.0, 38.5), (-5.8, 41.6)]), h=2.1, bevel=3.0, col=BONE, facet=bone_cut)
	b.add(curve([(-8.8, 50.5), (-8.2, 55), (-4.5, 58.6), (0.6, 59.4), (5.6, 58.6), (9.4, 55), (10.0, 50.5), (8.8, 46.4), (6.8, 44.8),
			(-5.6, 44.8), (-7.6, 46.4)]), h=2.5, bevel=5.0, col=BONE, facet=bone_cut)
	socket = curve([(-6.6, 51.2), (-4.0, 53.3), (-1.0, 52.2), (-0.9, 49.2), (-3.4, 47.6), (-6.1, 48.6)])
	b.cut(socket, 1.1, bevel=1.0)
	b.cut(shift(mirror(socket), 1.2, 0.1), 1.1, bevel=1.0)
	b.dab(oval(-3.0, 49.9, 0.6, 0.6, n=10), OCHRE)
	b.dab(oval(4.9, 50.0, 0.6, 0.6, n=10), OCHRE)
	b.cut(curve([(0.6, 47.5), (1.7, 45.5), (0.6, 45.1), (-0.5, 45.5)]), 0.7, bevel=0.5)
	b.cut(Stroke([(-4.7, 42.3), (-2.0, 43.0), (3.2, 43.0), (5.9, 42.2)], 0.6), 0.65)
	for x in (-3.0, -1.3, 0.5, 2.3, 4.1):
		b.cut(Stroke([(x, 44.4), (x + 0.05, 41.5)], 0.34), 0.4)
	b.cut(Stroke([(-6.9, 46.9), (-5.3, 45.3)], 0.5), 0.3, stain=0.5)
	b.cut(Stroke([(8.1, 46.9), (6.5, 45.3)], 0.5), 0.3, stain=0.5)
	# Iron cap, bronze brow band and nasal.
	b.add(poly(curve([(-9.9, 54.4), (-9.9, 54.4), (-9.0, 58.8), (-5.0, 64.4), (0.6, 66.9), (0.6, 66.9), (6.2, 64.4), (10.4, 58.8),
			(11.1, 54.4), (11.1, 54.4), (0.6, 53.2)])), h=2.9, bevel=5.0, col=IRON, facet=(0.9, 82, 4, 0.8), gloss=0.15)
	b.add(Stroke([(-9.6, 55.0), (0.6, 53.9), (10.8, 55.0)], 2.0), h=0.45, on=True, col=BRONZE)
	b.add(Stroke([(0.6, 54.4), (0.6, 49.2)], [1.9, 1.3]), h=0.6, on=True, col=BRONZE)
	for x in (-7.0, -3.6, 4.8, 8.2):
		b.dab(oval(x, 54.75 - abs(x - 0.6) * 0.02, 0.4, 0.4, n=10), IRON, h=0.2, bevel=0.25)
	b.cut(Stroke([(0.6, 66.0), (0.6, 56.4)], 0.4), 0.25, stain=0.4)
	return b.bake()


def slime():
	"""Barrow ooze in three slumped folds, heavy lidded, with something it
	ate still in it."""
	b = Board("slime", 50, 50, seed=5)
	ooze = (0.40, 0.54, 0.29)
	deep = (0.26, 0.37, 0.20)
	pale = (0.56, 0.66, 0.38)
	run = (1.0, 95, 5, 0.7)
	b.add(curve([(-23.4, 0.0), (-23.4, 0.0), (-23.8, 6), (-21.5, 11.5), (-13, 13.6), (-2, 14.2), (8, 13.8), (17, 12.4), (22.6, 9.5),
			(23.8, 4.6), (23.4, 0.0), (23.4, 0.0)]), h=1.6, bevel=4.0, col=deep, gloss=0.5, facet=(1.0, 4, 5, 0.7))
	b.add(curve([(-20.4, 7.4), (-21.6, 14), (-19.8, 21), (-15.4, 27.0), (-5, 30.6), (6, 30.2), (15.0, 26.6), (19.8, 20), (21.4, 13),
			(20, 7.6), (9, 5.6), (-9, 5.4)]), h=1.9, z=0.6, bevel=4.5, col=ooze, gloss=0.6, facet=run)
	b.add(curve([(-13.8, 23.6), (-14.4, 29.5), (-11.6, 36), (-6, 41), (0, 42.8), (6.2, 41.2), (11.0, 36.4), (13.6, 30), (13.2, 24.2),
			(6, 21.4), (-6.6, 21)]), h=2.0, z=1.1, bevel=4.5, col=ooze, gloss=0.6, facet=run)
	# Runs hanging off each fold: thin where they start, fat where they stop.
	for pts, w, z in (([(-11.0, 25.6), (-11.7, 18.0)], [1.6, 3.4], 1.3), ([(10.4, 25.0), (11.0, 20.0)], [1.4, 2.8], 1.3),
			([(-16.4, 11.6), (-17.0, 5.0)], [1.6, 3.2], 0.8), ([(2.0, 9.6), (2.2, 3.8)], [1.5, 3.0], 0.8), ([(16.2, 10.4), (16.8, 5.8)], [1.4, 2.6], 0.8)):
		b.add(Stroke(pts, w), h=1.8, z=z, col=ooze, gloss=0.6, bevel=1.5, facet=run)
	# Light from above, dark below: brushed on, not carved.
	b.dab(curve([(-9.6, 31.5), (-6.6, 37.2), (-1.4, 40.6), (1.8, 39.8), (-2.8, 36.6), (-6.4, 31.8)]), pale, soft=1.6)
	b.dab(curve([(-19.0, 15.0), (-16.6, 21.6), (-13.0, 24.8), (-14.4, 19.6), (-16.6, 14.4)]), pale, soft=1.4)
	b.dab(curve([(-20.0, 8.4), (-10, 6.2), (0, 6.0), (10, 6.2), (19.8, 8.6), (10, 9.6), (-10, 9.4)]), deep, soft=2.0)
	# A skull it has not finished.
	ghost = (0.60, 0.65, 0.45)
	b.add(curve([(7.0, 13.6), (8.0, 17.0), (11.0, 18.2), (13.8, 16.6), (14.4, 13.2), (13.0, 11.2), (12.6, 9.2), (9.0, 9.2), (8.6, 11.2)]),
			h=0.45, on=True, col=ghost, gloss=0.6, profile="soft", bevel=1.4)
	b.cut(oval(9.4, 14.0, 1.05, 1.2), 0.3, col=deep, bevel=0.5)
	b.cut(oval(12.3, 13.8, 1.05, 1.2), 0.3, col=deep, bevel=0.5)
	b.cut(Stroke([(9.6, 10.3), (12.2, 10.3)], 0.4), 0.2, col=deep)
	# Eyes: bulging, lids half down, not quite a pair.
	for cx, cy, r in ((-4.6, 31.4, 3.3), (4.7, 32.0, 2.9)):
		b.add(oval(cx, cy, r, r * 0.9), h=0.9, on=True, col=CHALK, gloss=0.3)
		b.dab(oval(cx + 0.6, cy - 0.9, r * 0.36, r * 0.36, n=14), SOOT)
		lid = curve([(cx - r - 0.3, cy + 0.1), (cx - r * 0.5, cy + r * 0.95), (cx + r * 0.5, cy + r * 0.95), (cx + r + 0.3, cy + 0.1),
				(cx + r * 0.4, cy + r * 0.3), (cx - r * 0.4, cy + r * 0.3)])
		b.dab(lid, deep, h=0.4, bevel=0.7)
		b.cut(Stroke([(cx - r - 0.2, cy - 0.5), (cx - r * 0.3, cy - r - 0.1), (cx + r * 0.4, cy - r - 0.1), (cx + r + 0.2, cy - 0.5)], 0.45), 0.3, col=deep)
	b.cut(Stroke([(-6.6, 17.6), (-2.4, 19.4), (3.0, 19.3), (7.0, 17.4)], [0.9, 1.5, 1.5, 0.9]), 0.8, col=(0.09, 0.13, 0.07))
	b.cut(Stroke([(-7.4, 18.8), (-6.4, 16.8)], 0.5), 0.35, col=deep)
	b.cut(Stroke([(7.8, 18.6), (6.8, 16.6)], 0.5), 0.35, col=deep)
	return b.bake()


def caster():
	"""The barrow's seeress: all hood and sleeves, a hooked nose, a staff
	with a dull red stone in a bronze claw."""
	b = Board("caster", 50, 68.75, seed=7)
	robe = PLUM
	dark = (0.24, 0.16, 0.25)
	folds = (0.9, 92, 9, 1.0)
	# Staff and its stone, behind.
	b.add(Stroke([(15.6, 0.0), (15.0, 30), (15.7, 57.6)], [2.0, 1.8, 1.7]), h=0.8, col=HIDE, bevel=0.9, facet=(0.6, 89, 9, 0.8))
	for dx in (-3.3, 3.5):
		b.add(Stroke([(15.7, 56.8), (15.9 + dx * 1.15, 60.4), (15.9 + dx, 64.6)], [1.5, 1.3, 0.9]), h=0.9, col=BRONZE, bevel=0.6)
	b.add(oval(15.9, 63.4, 3.3, 3.5), h=1.7, z=0.2, col=OXIDE, gloss=0.5, facet=(0.5, 40, 2.5, 0.6))
	b.add(Stroke([(14.5, 57.4), (17.0, 57.4)], 2.0), h=0.4, on=True, col=BRONZE)
	# Hanging left sleeve.
	b.add(Stroke([(-11.0, 46.5), (-14.8, 32.6)], [5.4, 6.4]), h=1.5, col=robe, bevel=2.2, facet=folds)
	b.add(oval(-15.3, 29.6, 2.1, 1.9), h=1.3, col=SKIN)
	# Robe to the floor.
	b.add(poly(curve([(-10.4, 48.0), (-14.0, 38), (-18.4, 20), (-22.4, 0.0), (-22.4, 0.0), (13.4, 0.0), (13.4, 0.0), (11.0, 20),
			(8.6, 38), (6.6, 48.0), (6.6, 48.0), (-10.4, 48.0)])), h=1.8, bevel=3.2, col=dark, facet=folds)
	for x0, x1 in ((-10.0, -16.4), (-5.6, -9.4), (-1.0, -2.4), (3.4, 4.8), (6.4, 9.8)):
		b.cut(Stroke([(x0, 33.6), (x1, 6.4)], [0.5, 1.0]), 0.4, col=(0.15, 0.10, 0.16), stain=0.7)
	b.add(Stroke([(-21.6, 3.0), (13.0, 3.0)], 3.4), h=0.3, on=True, col=OCHRE)
	for i in range(12):
		x = -20.6 + i * 2.95
		b.cut(Stroke([(x, 1.9), (x + 1.45, 4.1), (x + 2.9, 1.9)], 0.4), 0.22, col=dark, stain=0.8)
	# Cord belt with two tails.
	b.add(Stroke([(-13.2, 36.9), (-2.0, 35.4), (8.6, 36.7)], 1.4), h=0.35, on=True, col=OCHRE)
	b.add(Stroke([(-3.4, 35.3), (-4.6, 27.6)], 1.1), h=0.3, on=True, col=OCHRE)
	b.add(Stroke([(-2.2, 35.3), (-1.6, 29.4)], 1.1), h=0.3, on=True, col=OCHRE)
	b.dab(oval(-4.7, 27.0, 0.9, 1.0, n=12), BRONZE, h=0.25)
	b.dab(oval(-1.5, 28.8, 0.9, 1.0, n=12), BRONZE, h=0.25)
	# Hood and shoulders.
	b.add(curve([(-1.6, 65.8), (5.0, 63.2), (8.6, 56.4), (8.8, 49.4), (5.6, 45.4), (-9.6, 45.4), (-12.6, 49.4), (-12.2, 56.0), (-8.0, 62.0)]),
			h=2.5, bevel=5.0, col=robe, facet=(0.9, 100, 6, 1.0))
	b.cut(curve([(-1.8, 61.4), (2.8, 59.2), (4.4, 54.4), (3.2, 49.8), (-1.8, 48.2), (-7.0, 49.8), (-8.4, 54.4), (-6.4, 59.0)]), 1.3, bevel=1.3)
	b.dab(oval(-4.7, 55.5, 0.85, 0.55, turn=-12, n=12), OCHRE)
	b.dab(oval(0.7, 55.5, 0.85, 0.55, turn=12, n=12), OCHRE)
	b.dab(Stroke([(-2.0, 54.6), (-1.5, 50.8)], [1.1, 2.1]), SKIN, h=0.75, bevel=0.8)
	b.dab(curve([(-4.0, 49.2), (-1.8, 49.9), (0.6, 49.2), (-0.4, 47.9), (-3.0, 47.9)]), SKIN, h=0.4, bevel=0.6)
	b.dab(oval(-2.2, 43.4, 1.7, 1.7, n=16), BRONZE, h=0.5, bevel=0.7)
	b.cut(oval(-2.2, 43.4, 0.6, 0.6, n=10), 0.3, bevel=0.3)
	# Right sleeve up to the hand on the staff.
	b.add(Stroke([(6.6, 46.6), (12.6, 40.2)], [5.6, 5.0]), h=1.7, col=robe, bevel=2.2, facet=(0.9, 135, 5, 1.0))
	b.add(oval(15.3, 40.9, 2.3, 2.0), h=2.1, col=SKIN, facet=(0.5, 0, 3, 0.6))
	for dy in (-0.7, 0.2, 1.0):
		b.cut(Stroke([(13.5, 40.9 + dy), (17.2, 40.8 + dy)], 0.3), 0.25)
	return b.bake()


def _warder(b, cx, beard, seed):
	"""One man of the shield wall from the chest up: mail, beard, iron cap."""
	j = (seed * 0.37) % 1.0 - 0.5          # each a little different
	b.add(curve([(cx - 12.5, 22), (cx - 12.0, 34), (cx - 7.5, 38.6), (cx + 7.5, 38.6), (cx + 12.0, 34), (cx + 12.5, 22)]), h=1.6, bevel=3.0,
			col=(0.36, 0.38, 0.40), facet=(0.45, 0, 2.2, 1.0))
	b.add(curve([(cx - 6.6, 46.5), (cx - 6.2, 40.2), (cx - 3.6, 34.6 - j), (cx, 32.8 - j * 2), (cx + 3.6, 34.6 - j), (cx + 6.2, 40.2), (cx + 6.6, 46.5)]),
			h=1.9, bevel=3.0, col=beard, facet=(0.5, 90, 6, 1.0))
	for dx in (-3.0, -1.0, 1.0, 3.0):
		b.cut(Stroke([(cx + dx, 42.6), (cx + dx * 0.9, 35.6 + abs(dx) * 0.5)], 0.45), 0.35, col=None)
	b.add(curve([(cx - 6.8, 44.4), (cx - 6.6, 48.6), (cx, 50.0), (cx + 6.6, 48.6), (cx + 6.8, 44.4), (cx + 4.0, 42.6), (cx - 4.0, 42.6)]),
			h=2.1, bevel=3.2, col=SKIN, facet=(0.5, 20, 3, 0.8))
	for sx in (-1, 1):
		b.dab(oval(cx + sx * 2.9, 46.9, 1.25, 0.95, n=14), CHALK, h=0.3, bevel=0.5)
		b.dab(oval(cx + sx * 2.7, 46.8, 0.5, 0.5, n=10), SOOT)
		b.cut(Stroke([(cx + sx * 4.6, 48.4 + j * 0.4), (cx + sx * 1.3, 47.7)], 0.55), 0.3)
		b.dab(Stroke([(cx + sx * 0.6, 43.5), (cx + sx * 4.6, 42.4 - j)], [1.6, 0.9]), beard, h=0.6, bevel=0.6)
	b.add(poly(curve([(cx - 7.8, 48.8), (cx - 7.8, 48.8), (cx - 7.0, 52.6), (cx - 3.6, 57.0), (cx + j, 59.2), (cx + j, 59.2), (cx + 3.6, 57.0), (cx + 7.0, 52.6),
			(cx + 7.8, 48.8), (cx + 7.8, 48.8), (cx, 47.9)])), h=2.6, bevel=4.2, col=IRON, facet=(0.8, 84, 4, 0.8), gloss=0.15)
	b.add(Stroke([(cx - 7.6, 49.3), (cx, 48.5), (cx + 7.6, 49.3)], 1.7), h=0.4, on=True, col=BRONZE)
	b.add(Stroke([(cx, 49.0), (cx, 43.6)], [1.7, 1.3]), h=0.6, on=True, col=BRONZE)
	b.cut(Stroke([(cx + j, 58.4), (cx, 50.6)], 0.4), 0.22, stain=0.4)


def shield_wall():
	"""Three warders shoulder to shoulder behind their shields, glaring
	over the rims."""
	b = Board("shield_wall", 95, 59.375, seed=11)
	# Two spears stand between them.
	for x, top in ((-15.8, 58.6), (15.4, 57.4)):
		b.add(Stroke([(x, 6), (x + 0.3, top - 8.6)], 1.5), h=0.7, col=HIDE, bevel=0.75, facet=(0.6, 89, 9, 0.8))
		b.add(curve([(x + 0.3, top), (x + 0.3, top), (x + 2.2, top - 5.0), (x + 1.2, top - 8.2), (x - 0.6, top - 8.2), (x - 1.6, top - 5.0)]),
				h=0.8, col=STEEL, bevel=1.4, gloss=0.2, facet=(0.6, 88, 5, 0.6))
	for i, (cx, beard) in enumerate(((-31.4, (0.62, 0.47, 0.25)), (0.3, (0.52, 0.25, 0.16)), (31.6, (0.60, 0.59, 0.55)))):
		_warder(b, cx, beard, i + 1)
	# The beam they stand behind.
	b.add(poly([(-46.2, 0.0), (-46.6, 6.2), (46.4, 6.0), (46.2, 0.0)]), h=1.3, bevel=0.9, col=LEATHER, facet=(0.9, 1, 9, 1.0))
	_round_shield(b, -31.2, 20.2, 15.2, OXIDE, CHALK, turn=18.0, z=1.0)
	_round_shield(b, 0.2, 19.6, 15.4, WOAD, OCHRE, turn=-30.0, z=1.2)
	_round_shield(b, 31.4, 20.0, 15.2, OCHRE, SOOT, turn=62.0, z=1.0)
	return b.bake()


def troll_bowler():
	"""A barrow troll with a boulder to roll: all nose, ears and belly."""
	b = Board("troll_bowler", 60, 75, seed=13)
	hide = (0.40, 0.47, 0.36)
	dark = (0.28, 0.34, 0.26)
	pale = (0.50, 0.56, 0.42)
	skin_cut = (1.0, 70, 4, 0.9)
	# Ears first, behind the head.
	ear = curve([(-11.6, 61.0), (-17.6, 69.4), (-19.6, 73.9), (-19.6, 73.9), (-15.8, 64.6), (-12.4, 56.6)])
	b.add(ear, h=1.3, bevel=2.0, col=hide, facet=skin_cut)
	b.add(shift(mirror(ear), 0.4, -0.5), h=1.3, bevel=2.0, col=hide, facet=skin_cut)
	b.dab(curve([(-13.4, 61.0), (-17.6, 69.6), (-14.8, 62.0)]), dark, soft=0.6)
	b.dab(curve([(13.8, 60.5), (18.0, 69.1), (15.2, 61.5)]), dark, soft=0.6)
	# Legs and feet.
	for side in (-1, 1):
		b.add(Stroke([(side * 9.4, 17.0), (side * 10.4, 5.4)], [10.0, 8.6]), h=1.6, col=hide, bevel=3.0, facet=skin_cut)
		foot = curve([(-18.6, 0.0), (-18.6, 0.0), (-18.8, 4.4), (-13.0, 7.0), (-6.0, 5.6), (-4.6, 0.0), (-4.6, 0.0)])
		b.add(foot if side < 0 else shift(mirror(foot), 0.5), h=1.8, col=hide, bevel=2.6, facet=skin_cut)
		for t in (-15.4, -12.2, -9.0):
			x = t if side < 0 else -t + 0.5
			b.cut(Stroke([(x, 0.7), (x + side * 0.3, 3.4)], 0.5), 0.35, col=dark)
	# Belly and shoulders.
	b.add(curve([(-20.6, 41), (-22.6, 28), (-18.8, 16.4), (-8, 11.8), (8, 11.8), (18.8, 16.4), (22.6, 28), (20.6, 41), (14, 50.4), (-14, 50.4)]),
			h=2.5, bevel=7.5, col=hide, facet=skin_cut)
	# Loincloth of hide.
	b.add(poly([(-14.6, 20.4), (-15.8, 13.0), (-12.0, 9.4), (-8.4, 12.2), (-4.2, 8.6), (0.2, 11.8), (4.4, 8.4), (8.6, 12.0), (12.2, 9.2),
			(16.0, 13.0), (14.8, 20.4)]), h=0.8, on=True, col=HIDE, facet=(0.7, 90, 6, 1.0))
	# Head, sunk in the shoulders.
	b.add(curve([(-11.8, 52), (-13.2, 60), (-8.8, 67.6), (0.2, 70.6), (9.2, 67.6), (13.6, 60), (12.2, 52), (6.2, 47.4), (-5.8, 47.4)]),
			h=2.7, z=0.3, bevel=6.5, col=hide, facet=(0.9, 30, 3, 0.9))
	b.add(Stroke([(-9.4, 63.0), (0.2, 61.2), (9.8, 63.0)], [3.0, 3.6, 3.0]), h=0.9, on=True, col=dark)
	for sx in (-1, 1):
		b.dab(oval(0.2 + sx * 4.9, 60.2, 1.5, 1.05, n=14), OCHRE, h=0.3, bevel=0.5)
		b.dab(oval(0.2 + sx * 4.6, 60.0, 0.55, 0.55, n=10), SOOT)
	b.add(curve([(0.2, 61.6), (2.6, 58.6), (3.9, 54.4), (2.4, 51.6), (-2.0, 51.6), (-3.5, 54.4), (-2.2, 58.6)]), h=1.5, on=True, col=pale,
			facet=(0.6, 80, 3, 0.7))
	b.cut(oval(-1.3, 52.6, 0.75, 0.6, n=10), 0.4, bevel=0.4)
	b.cut(oval(1.7, 52.6, 0.75, 0.6, n=10), 0.4, bevel=0.4)
	b.cut(Stroke([(-7.6, 50.6), (-3.0, 49.2), (3.4, 49.2), (8.0, 50.6)], [0.8, 1.3, 1.3, 0.8]), 0.7)
	for x, lean in ((-5.6, -0.4), (6.0, 0.0)):
		b.dab(poly([(x - 1.1, 49.0), (x + lean, 52.6), (x + 1.1, 49.0)]), BONE, h=0.6, bevel=0.6)
	for x in (-9.6, -8.2, 9.0, 10.4):
		b.dab(oval(x, 55.0 + (x % 1.3), 0.5, 0.45, n=8), dark)
	# The boulder, hugged to the belly.
	b.add(curve([(-13.2, 27.6), (-11.6, 35.6), (-5.0, 40.0), (3.6, 39.6), (10.8, 35.4), (13.4, 27.4), (11.0, 19.0), (3.6, 15.0), (-5.6, 15.4),
			(-11.6, 19.6)]), h=2.8, z=1.4, bevel=9.0, col=STONE, facet=(1.3, 25, 1.8, 1.0))
	b.cut(Stroke([(-6.4, 37.4), (-3.2, 31.6), (-5.4, 26.4), (-2.6, 22.4)], [0.5, 0.8, 0.6, 0.4]), 0.45)
	b.cut(Stroke([(-3.2, 31.6), (1.6, 29.6)], [0.6, 0.3]), 0.35)
	b.cut(Stroke([(8.6, 22.0), (5.6, 25.0), (6.6, 28.6)], [0.4, 0.6, 0.3]), 0.35)
	b.dab(curve([(2.4, 37.6), (7.6, 36.0), (10.4, 31.6), (6.4, 33.0)]), (0.62, 0.62, 0.58), soft=1.2)
	b.dab(curve([(-10.6, 22.6), (-8.0, 18.0), (-2.6, 16.2), (-7.0, 20.0)]), MOSS, soft=1.2)
	# Arms round it, thick fingers spread on the stone.
	for side in (-1, 1):
		o = 0.3 if side > 0 else 0.0
		b.add(Stroke([(side * 18.2 + o, 44.4), (side * 22.6 + o, 32.6), (side * 16.6 + o, 23.6)], [8.4, 7.6, 6.8]), h=2.0, z=1.2, col=hide,
				bevel=3.0, facet=skin_cut)
		b.add(oval(side * 13.6 + o, 23.4, 4.6, 3.9, turn=side * 20), h=2.0, z=2.6, col=hide, facet=(0.6, 0, 3, 0.8))
		for dy in (-1.3, 0.1, 1.5):
			b.cut(Stroke([(side * 9.6 + o, 23.6 + dy * 1.1), (side * 13.2 + o, 23.4 + dy)], 0.45), 0.4, col=dark)
		for k in range(3):
			b.dab(oval(side * 9.6 + o, 22.3 + k * 1.5, 0.55, 0.42, n=8), BONE, h=0.15, bevel=0.3)
	return b.bake()


def rune_stone():
	"""A standing stone, its runes cut in a band and reddened as they were."""
	b = Board("rune_stone", 50, 62.5, seed=17)
	shape = [(-17.6, 0.0), (-17.6, 0.0), (-19.0, 14), (-18.4, 34), (-15.4, 50), (-9.0, 59.4), (0.4, 62.2), (8.6, 59.8), (15.0, 51.4),
			(18.4, 36), (19.4, 16), (18.4, 0.0), (18.4, 0.0)]
	b.add(curve(shape), h=2.1, bevel=4.5, col=STONE, facet=(1.5, 30, 1.7, 1.0))
	inner = [(-17.6, 6), (-19.0, 14), (-18.4, 34), (-15.4, 50), (-9.0, 59.4), (0.4, 62.2), (8.6, 59.8), (15.0, 51.4), (18.4, 36), (19.4, 16), (18.4, 6)]
	about = (0.2, 27.0)
	band_out = shift(curve(inner + [(0.4, 4.0)]), 0, 0, 0.84, about)
	band_in = shift(curve(inner + [(0.4, 4.0)]), 0, 0, 0.60, about)
	n = len(band_out)
	for ring in (band_out, band_in):       # the band's two cut lines
		for i in range(0, n, 2):
			b.cut(Stroke([tuple(ring[i]), tuple(ring[(i + 2) % n])], 0.55), 0.4, stain=0.75)
	# Runes round the band: a stave each, with a twig or two.
	mid = shift(curve(inner + [(0.4, 4.0)]), 0, 0, 0.72, about)
	twigs = ((0.5, 1), (0.2, -1), (0.75, 1), (0.45, -1), (0.3, 1), (0.6, -1))
	k = 0
	for i in range(4, n - 4, 5):
		px, py = mid[i]
		tx, ty = mid[(i + 1) % n] - mid[i - 1]
		ln = math.hypot(tx, ty)
		tx, ty = tx / ln, ty / ln
		ox, oy = -ty, tx                    # out across the band
		a = (px - ox * 2.0, py - oy * 2.0)
		c = (px + ox * 2.0, py + oy * 2.0)
		b.cut(Stroke([a, c], 0.7), 0.45, col=OXIDE, stain=1.0)
		for t, way in (twigs[k % len(twigs)], twigs[(k + 3) % len(twigs)])[:1 + k % 2]:
			sx, sy = a[0] + (c[0] - a[0]) * t, a[1] + (c[1] - a[1]) * t
			b.cut(Stroke([(sx, sy), (sx + tx * way * 1.5 + ox * 1.0, sy + ty * way * 1.5 + oy * 1.0)], 0.6), 0.4, col=OXIDE, stain=1.0)
		k += 1
	# In the middle a wheel cross.
	for a, c in (((0.2, 37.5), (0.4, 19.5)), ((-6.4, 30.6), (7.0, 30.2))):
		b.cut(Stroke([a, c], 1.3), 0.55, col=OXIDE, stain=1.0)
	ringp = oval(0.3, 30.4, 5.2, 5.2, n=20)
	for i in range(20):
		b.cut(Stroke([tuple(ringp[i]), tuple(ringp[(i + 1) % 20])], 0.8), 0.45, col=OXIDE, stain=1.0)
	# Moss at the foot and where the rain runs.
	b.dab(curve([(-18.0, 0.6), (-18.6, 7.0), (-12.0, 4.4), (-4.0, 5.6), (6.0, 3.6), (18.6, 6.0), (18.2, 0.6)]), MOSS, soft=2.4)
	b.dab(curve([(-16.4, 44.0), (-13.0, 52.6), (-8.6, 57.6), (-11.6, 50.0), (-14.6, 42.0)]), MOSS, soft=1.6)
	b.cut(Stroke([(9.6, 58.0), (11.4, 50.6), (10.4, 44.6)], [0.5, 0.7, 0.3]), 0.4)
	return b.bake()


def summoner():
	"""The one who calls the fallen back up: antlers, a skull in a deep
	hood, both arms raised."""
	b = Board("summoner", 50, 68.75, seed=19)
	robe = (0.19, 0.27, 0.36)
	dark = (0.12, 0.18, 0.25)
	folds = (0.9, 92, 9, 1.0)
	# Antlers.
	for side in (-1, 1):
		o = 0.2 if side > 0 else 0.0
		b.add(Stroke([(side * 3.4 + o, 59.0), (side * 7.6 + o, 63.6), (side * 11.4 + o, 68.3)], [2.0, 1.6, 0.9]), h=0.9, col=BONE, bevel=0.8)
		b.add(Stroke([(side * 6.2 + o, 62.2), (side * 5.0 + o, 67.4)], [1.4, 0.8]), h=0.8, col=BONE, bevel=0.6)
		b.add(Stroke([(side * 8.6 + o, 64.8), (side * 12.6 + o, 64.2)], [1.4, 0.8]), h=0.8, col=BONE, bevel=0.6)
	# Raised arms: wide sleeves falling back, bony hands open.
	for side in (-1, 1):
		o = 0.3 if side > 0 else 0.0
		b.add(Stroke([(side * 19.6 + o, 49.0), (side * 20.2 + o, 53.4)], [1.9, 1.7]), h=1.0, col=BONE, bevel=0.9)
		b.add(oval(side * 20.3 + o, 55.6, 2.3, 2.2), h=1.2, col=BONE, facet=(0.5, 0, 3, 0.6))
		for k, (dx, top) in enumerate(((-2.2, 59.0), (-0.8, 60.6), (0.8, 60.4), (2.2, 58.6))):
			b.add(Stroke([(side * 20.3 + o + dx * 0.7, 56.6), (side * 20.3 + o + dx, top)], [1.0, 0.75]), h=0.9, col=BONE, bevel=0.5)
		b.add(poly(curve([(side * 8.6 + o, 47.0), (side * 14.0 + o, 43.4), (side * 17.4 + o, 36.6), (side * 17.4 + o, 36.6), (side * 20.6 + o, 41.6),
				(side * 22.6 + o, 49.6), (side * 22.6 + o, 49.6), (side * 16.8 + o, 49.8), (side * 16.8 + o, 49.8), (side * 14.6 + o, 46.8),
				(side * 9.6 + o, 41.0)])), h=1.6, bevel=2.4, col=robe, facet=(0.9, 90 - side * 40, 6, 1.0))
		b.cut(Stroke([(side * 18.2 + o, 39.4), (side * 20.4 + o, 48.4)], [0.5, 0.9]), 0.35, col=dark, stain=0.7)
	# Robe to the floor.
	b.add(poly(curve([(-9.2, 48.4), (-12.6, 30), (-17.4, 0.0), (-17.4, 0.0), (17.6, 0.0), (17.6, 0.0), (12.8, 30), (9.4, 48.4), (9.4, 48.4),
			(-9.2, 48.4)])), h=1.9, bevel=3.4, col=robe, facet=folds)
	for x0, x1 in ((-7.6, -12.4), (-3.4, -5.6), (0.8, 0.6), (4.6, 7.0), (8.0, 12.6)):
		b.cut(Stroke([(x0, 34.0), (x1, 3.4)], [0.5, 1.0]), 0.4, col=dark, stain=0.7)
	b.add(Stroke([(-16.6, 3.0), (16.8, 3.0)], 3.0), h=0.3, on=True, col=BONE)
	for i in range(8):
		x = -14.6 + i * 4.2
		b.cut(oval(x, 3.0, 0.7, 0.7, n=10), 0.25, col=dark, bevel=0.4)
	# A string of finger bones.
	for i in range(7):
		t = i / 6.0
		x = -6.6 + t * 13.4
		y = 41.6 - math.sin(t * math.pi) * 4.4
		b.dab(Stroke([(x, y + 0.9), (x + (t - 0.5) * 0.8, y - 1.3)], [1.0, 0.8]), BONE, h=0.4, bevel=0.5)
	# Hood and the skull in it.
	b.add(curve([(0.2, 62.0), (6.8, 59.4), (9.4, 52.6), (8.0, 45.6), (0.2, 43.4), (-7.6, 45.6), (-9.0, 52.6), (-6.4, 59.4)]), h=2.6, bevel=5.0,
			col=robe, facet=(0.9, 95, 6, 1.0))
	b.cut(curve([(0.2, 59.6), (4.8, 57.4), (6.4, 52.4), (5.0, 47.4), (0.2, 45.6), (-4.6, 47.4), (-6.0, 52.4), (-4.4, 57.4)]), 1.1, bevel=1.2)
	b.dab(curve([(0.2, 58.4), (3.8, 56.4), (4.9, 52.6), (3.4, 49.4), (2.6, 46.8), (-2.2, 46.8), (-3.0, 49.4), (-4.5, 52.6), (-3.4, 56.4)]), BONE,
			h=1.0, bevel=1.6)
	for sx in (-1, 1):
		b.cut(oval(0.2 + sx * 1.95, 53.4, 1.3, 1.55, turn=sx * -12, n=14), 0.6, bevel=0.6)
	b.cut(curve([(0.2, 51.2), (0.8, 49.9), (0.2, 49.6), (-0.4, 49.9)]), 0.4, bevel=0.35)
	b.cut(Stroke([(-1.9, 48.2), (2.3, 48.2)], 0.4), 0.4)
	for x in (-0.9, 0.2, 1.3):
		b.cut(Stroke([(x, 49.0), (x, 47.3)], 0.28), 0.3)
	return b.bake()


FIGURES = {
	"slime": (slime, 44.0),
	"caster": (caster, 42.0),
	"patroller": (patroller, 40.0),
	"shield_wall": (shield_wall, 90.0),
	"troll_bowler": (troll_bowler, 50.0),
	"rune_stone": (rune_stone, 42.0),
	"summoner": (summoner, 42.0),
}
