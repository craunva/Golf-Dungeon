"""The enemies as carved figures (see carve.py). One function a picture;
each returns a baked Board. Sizes are the boards' own: the picture is as
wide and as tall as `Cutout.picture_size` gives its kind, and a figure
stands as tall as the old painted one did, so the game plays the same.
"""
import math

from carve import (Board, Stroke, curve, poly, oval, mirror, shift,
		EMBER, BONE, CHALK, IRON, STEEL, BRONZE, OCHRE, OXIDE, WOAD, MOSS, VERDIGRIS, SOOT,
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


def _hooded(name, seed, robe, dark, trim, stain, eye=OCHRE, stone=True):
	"""All hood and sleeves, a hooked nose, a staff in the right hand."""
	b = Board(name, 50, 68.75, seed=seed)
	folds = (0.9, 92, 9, 1.0)
	# Staff and its stone, behind.
	b.add(Stroke([(15.6, 0.0), (15.0, 30), (15.7, 57.6)], [2.0, 1.8, 1.7]), h=0.8, col=HIDE, bevel=0.9, facet=(0.6, 89, 9, 0.8))
	if stone:           # a dull red stone in a bronze claw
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
		b.cut(Stroke([(x0, 33.6), (x1, 6.4)], [0.5, 1.0]), 0.4, col=stain, stain=0.7)
	b.add(Stroke([(-21.6, 3.0), (13.0, 3.0)], 3.4), h=0.3, on=True, col=trim)
	for i in range(12):
		x = -20.6 + i * 2.95
		b.cut(Stroke([(x, 1.9), (x + 1.45, 4.1), (x + 2.9, 1.9)], 0.4), 0.22, col=dark, stain=0.8)
	# Cord belt with two tails.
	b.add(Stroke([(-13.2, 36.9), (-2.0, 35.4), (8.6, 36.7)], 1.4), h=0.35, on=True, col=trim)
	b.add(Stroke([(-3.4, 35.3), (-4.6, 27.6)], 1.1), h=0.3, on=True, col=trim)
	b.add(Stroke([(-2.2, 35.3), (-1.6, 29.4)], 1.1), h=0.3, on=True, col=trim)
	b.dab(oval(-4.7, 27.0, 0.9, 1.0, n=12), BRONZE, h=0.25)
	b.dab(oval(-1.5, 28.8, 0.9, 1.0, n=12), BRONZE, h=0.25)
	# Hood and shoulders.
	b.add(curve([(-1.6, 65.8), (5.0, 63.2), (8.6, 56.4), (8.8, 49.4), (5.6, 45.4), (-9.6, 45.4), (-12.6, 49.4), (-12.2, 56.0), (-8.0, 62.0)]),
			h=2.5, bevel=5.0, col=robe, facet=(0.9, 100, 6, 1.0))
	b.cut(curve([(-1.8, 61.4), (2.8, 59.2), (4.4, 54.4), (3.2, 49.8), (-1.8, 48.2), (-7.0, 49.8), (-8.4, 54.4), (-6.4, 59.0)]), 1.3, bevel=1.3)
	b.dab(oval(-4.7, 55.5, 0.85, 0.55, turn=-12, n=12), eye)
	b.dab(oval(0.7, 55.5, 0.85, 0.55, turn=12, n=12), eye)
	b.dab(Stroke([(-2.0, 54.6), (-1.5, 50.8)], [1.1, 2.1]), SKIN, h=0.75, bevel=0.8)
	b.dab(curve([(-4.0, 49.2), (-1.8, 49.9), (0.6, 49.2), (-0.4, 47.9), (-3.0, 47.9)]), SKIN, h=0.4, bevel=0.6)
	b.dab(oval(-2.2, 43.4, 1.7, 1.7, n=16), BRONZE, h=0.5, bevel=0.7)
	b.cut(oval(-2.2, 43.4, 0.6, 0.6, n=10), 0.3, bevel=0.3)
	# Right sleeve up to the hand on the staff.
	b.add(Stroke([(6.6, 46.6), (12.6, 40.2)], [5.6, 5.0]), h=1.7, col=robe, bevel=2.2, facet=(0.9, 135, 5, 1.0))
	b.add(oval(15.3, 40.9, 2.3, 2.0), h=2.1, col=SKIN, facet=(0.5, 0, 3, 0.6))
	for dy in (-0.7, 0.2, 1.0):
		b.cut(Stroke([(13.5, 40.9 + dy), (17.2, 40.8 + dy)], 0.3), 0.25)
	return b


def caster():
	"""The barrow's seeress, with a dull red stone in a bronze claw."""
	return _hooded("caster", 7, PLUM, (0.24, 0.16, 0.25), OCHRE, (0.15, 0.10, 0.16)).bake()


def stoker():
	"""The forge's stoker: the seeress's cut in soot brown, a grey braid
	out of the hood, coals in an iron basket on his fire iron."""
	b = _hooded("stoker", 29, (0.37, 0.25, 0.16), (0.26, 0.17, 0.11), (0.50, 0.30, 0.15), (0.14, 0.09, 0.06), eye=EMBER, stone=False)
	grey = (0.58, 0.57, 0.54)
	b.dab(curve([(-6.6, 50.4), (-7.0, 44.6), (-4.6, 38.6), (-2.9, 42.6), (-1.2, 38.2), (2.4, 44.6), (2.6, 50.4), (-2.0, 49.0)]), grey, h=0.9, bevel=1.3)
	for x0, x1 in ((-4.9, -4.6), (-2.9, -2.9), (-0.6, -1.2), (1.0, 0.4)):
		b.cut(Stroke([(x0, 48.0), (x1, 41.6)], 0.4), 0.3, col=(0.34, 0.33, 0.32))
	# The basket: an iron cup on the staff, coals heaped in it.
	b.add(poly([(8.8, 62.6), (10.4, 56.6), (21.0, 56.6), (22.8, 62.6)]), h=1.3, z=0.2, bevel=1.2, col=IRON, facet=(0.6, 88, 4, 0.8))
	for x in (11.6, 14.4, 17.2, 20.0):
		b.cut(Stroke([(x, 61.6), (x, 57.8)], 0.6), 0.35)
	for cx, cy, r in ((11.4, 64.2, 2.5), (20.6, 64.0, 2.5), (14.2, 65.6, 2.5), (17.6, 65.8, 2.5), (15.8, 63.6, 2.4)):
		b.add(oval(cx, cy, r, r * 0.9), h=1.3, z=0.3, col=EMBER, facet=(0.6, 30, 1.5, 1.0))
		b.dab(oval(cx - 0.4, cy - 0.5, r * 0.55, r * 0.45, n=10), (0.36, 0.16, 0.10), soft=0.5)
	b.add(Stroke([(8.8, 62.6), (22.8, 62.6)], 1.3), h=0.4, on=True, col=(0.20, 0.20, 0.22))
	return b.bake()
	b.add(Stroke([(12.0, 62.6), (19.6, 62.6)], 1.3), h=0.4, on=True, col=(0.20, 0.20, 0.22))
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


def _troll(name, seed, hide, dark, pale, slag=False):
	"""All nose, ears and belly, hugging something round to roll."""
	b = Board(name, 60, 75, seed=seed)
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
			(16.0, 13.0), (14.8, 20.4)]), h=0.8, on=True, col=LEATHER if slag else HIDE, facet=(0.7, 90, 6, 1.0))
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
	if slag:            # smith's goggles pushed down over the eyes, apron straps
		for sx in (-1, 1):
			b.dab(oval(0.2 + sx * 4.9, 60.2, 2.5, 2.2, n=18), BRONZE, h=0.5, bevel=0.7)
			b.cut(oval(0.2 + sx * 4.9, 60.2, 1.6, 1.4, n=14), 0.4, col=(0.10, 0.12, 0.13), bevel=0.5)
			b.dab(oval(0.2 + sx * 4.5, 60.6, 0.5, 0.4, n=8), (0.45, 0.50, 0.50))
			b.dab(Stroke([(0.2 + sx * 7.2, 60.4), (0.2 + sx * 12.6, 61.4)], 1.3), LEATHER, h=0.3, bevel=0.5)
			b.dab(Stroke([(sx * 9.0, 49.6), (sx * 6.4, 38.0)], 2.2), LEATHER, h=0.4, bevel=0.6)
	ball = (0.27, 0.24, 0.24) if slag else STONE
	crack = EMBER if slag else SOOT
	# The boulder, hugged to the belly.
	b.add(curve([(-13.2, 27.6), (-11.6, 35.6), (-5.0, 40.0), (3.6, 39.6), (10.8, 35.4), (13.4, 27.4), (11.0, 19.0), (3.6, 15.0), (-5.6, 15.4),
			(-11.6, 19.6)]), h=2.8, z=1.4, bevel=9.0, col=ball, facet=(1.3, 25, 1.8, 1.0))
	b.cut(Stroke([(-6.4, 37.4), (-3.2, 31.6), (-5.4, 26.4), (-2.6, 22.4)], [0.5, 0.8, 0.6, 0.4]), 0.45, col=crack, stain=1.0)
	b.cut(Stroke([(-3.2, 31.6), (1.6, 29.6)], [0.6, 0.3]), 0.35, col=crack, stain=1.0)
	b.cut(Stroke([(8.6, 22.0), (5.6, 25.0), (6.6, 28.6)], [0.4, 0.6, 0.3]), 0.35, col=crack, stain=1.0)
	if slag:
		b.cut(Stroke([(4.6, 36.6), (7.4, 33.0), (5.8, 30.4)], [0.4, 0.6, 0.3]), 0.35, col=crack, stain=1.0)
		b.cut(Stroke([(-9.4, 24.0), (-6.6, 21.2)], [0.5, 0.3]), 0.3, col=crack, stain=1.0)
	else:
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


def troll_bowler():
	"""A barrow troll with a boulder to roll."""
	return _troll("troll_bowler", 13, (0.40, 0.47, 0.36), (0.28, 0.34, 0.26), (0.50, 0.56, 0.42))


def slag_roller():
	"""The forge's troll: soot grey, goggles and apron, a ball of slag."""
	return _troll("slag_roller", 31, (0.42, 0.40, 0.39), (0.28, 0.26, 0.26), (0.52, 0.49, 0.46), slag=True)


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


# -------------------------------------------------------------------- reef

def _oarsman(b, cx, seed):
	"""A drowned oarsman from the chest up: pale as the sea, mouth open."""
	j = (seed * 0.37) % 1.0 - 0.5
	ghost = (0.63, 0.76, 0.72)
	shade = (0.40, 0.56, 0.55)
	deep = (0.13, 0.22, 0.24)
	b.add(curve([(cx - 11.6, 22), (cx - 11.0, 35), (cx - 6.6, 39.6), (cx + 6.6, 39.6), (cx + 11.0, 35), (cx + 11.6, 22)]), h=1.5, bevel=3.0,
			col=shade, facet=(0.9, 90, 6, 1.0))
	b.add(curve([(cx - 6.2, 47), (cx - 6.4, 41), (cx - 3.4, 36.0 - j), (cx, 34.8 - j), (cx + 3.4, 36.0 - j), (cx + 6.4, 41), (cx + 6.2, 47), (cx, 50)]),
			h=2.0, bevel=3.2, col=ghost, facet=(0.5, 80, 3, 0.8))
	for sx in (-1, 1):
		b.cut(oval(cx + sx * 2.8, 45.2, 1.5, 1.9, turn=sx * -10, n=14), 0.8, col=deep, bevel=0.7)
	b.cut(oval(cx + j * 0.6, 39.4, 1.5, 2.3 + j, n=14), 0.8, col=deep, bevel=0.7)
	b.cut(Stroke([(cx - 0.4, 43.4), (cx - 0.5, 42.2)], 0.4), 0.3, col=deep)
	b.cut(Stroke([(cx + 0.5, 43.4), (cx + 0.6, 42.2)], 0.4), 0.3, col=deep)
	crust = (0.30, 0.40, 0.40)
	b.add(poly(curve([(cx - 7.8, 48.8), (cx - 7.8, 48.8), (cx - 7.0, 52.6), (cx - 3.6, 57.0), (cx + j, 59.2), (cx + j, 59.2), (cx + 3.6, 57.0), (cx + 7.0, 52.6),
			(cx + 7.8, 48.8), (cx + 7.8, 48.8), (cx, 47.9)])), h=2.6, bevel=4.2, col=crust, facet=(0.8, 84, 4, 0.8))
	b.add(Stroke([(cx - 7.6, 49.3), (cx, 48.5), (cx + 7.6, 49.3)], 1.7), h=0.4, on=True, col=VERDIGRIS)
	b.dab(curve([(cx - 5.6, 52.0), (cx - 3.0, 55.6), (cx - 1.6, 53.0)]), VERDIGRIS, soft=0.8)


def oarsmen():
	"""Chapter 2's shield wall: three drowned oarsmen at a ship's side,
	shields hung along it."""
	b = Board("oarsmen", 95, 59.375, seed=37)
	sea = (0.30, 0.47, 0.47)
	for x, top in ((-42.6, 59.3), (-15.6, 57.6), (15.9, 58.4), (42.8, 59.3)):
		b.add(Stroke([(x, 12.0), (x + 0.3, top - 12.0)], 1.7), h=0.7, col=HIDE, bevel=0.85, facet=(0.6, 89, 9, 0.8))
		b.add(curve([(x + 0.3, top - 13.6), (x - 2.3, top - 10.0), (x - 2.5, top - 2.0), (x + 0.3, top), (x + 3.1, top - 2.0), (x + 2.9, top - 10.0)]),
				h=0.9, z=0.2, bevel=1.3, col=HIDE, facet=(0.6, 88, 6, 0.9))
		b.cut(Stroke([(x + 0.3, top - 10.6), (x + 0.3, top - 1.4)], 0.4), 0.25, stain=0.5)
	for i, cx in enumerate((-31.4, 0.3, 31.6)):
		_oarsman(b, cx, i + 1)
	# The ship's side: two strakes, a rail, rivets.
	b.add(poly([(-46.4, 0.0), (-46.8, 27.6), (46.6, 27.2), (46.4, 0.0)]), h=1.3, z=1.0, bevel=0.9, col=HIDE, facet=(0.9, 1, 10, 1.0))
	b.cut(Stroke([(-46.4, 13.4), (0, 12.8), (46.4, 13.2)], 0.7), 0.4)
	b.add(Stroke([(-46.4, 26.4), (0, 26.0), (46.4, 26.2)], 3.0), h=0.5, on=True, col=LEATHER)
	for i in range(14):
		x = -43.6 + i * 6.7
		b.dab(oval(x, 11.6, 0.42, 0.42, n=10), IRON, h=0.2, bevel=0.25)
	_round_shield(b, -31.2, 15.4, 11.4, sea, CHALK, turn=18.0, z=2.3)
	_round_shield(b, 0.2, 15.0, 11.6, CHALK, sea, turn=-30.0, z=2.3)
	_round_shield(b, 31.4, 15.2, 11.4, OXIDE, CHALK, turn=62.0, z=2.3)
	return b.bake()


def raven():
	"""Chapter 2's caster: a raven on a broken yard, one wing up."""
	b = Board("raven", 50, 68.75, seed=41)
	black = (0.13, 0.14, 0.18)
	slate = (0.24, 0.27, 0.33)
	feather = (0.7, 60, 7, 1.0)
	# The perch: foot, post, braces, the yard with a rag of sail.
	b.add(poly([(-11.0, 0.0), (-11.3, 4.6), (11.3, 4.4), (11.0, 0.0)]), h=1.2, bevel=0.9, col=LEATHER, facet=(0.9, 1, 9, 1.0))
	b.add(Stroke([(-7.2, 4.4), (-0.6, 12.4)], 1.9), h=0.8, col=HIDE, bevel=0.8)
	b.add(Stroke([(7.6, 4.4), (0.9, 12.4)], 1.9), h=0.8, col=HIDE, bevel=0.8)
	b.add(Stroke([(0.3, 3.0), (0.0, 31.0)], 3.6), h=1.1, col=HIDE, bevel=1.6, facet=(0.7, 89, 9, 0.9))
	b.add(poly([(11.4, 30.6), (16.8, 30.8), (17.0, 22.4), (15.3, 19.0), (14.6, 22.8), (12.8, 18.4), (11.7, 23.2)]), h=0.7, bevel=0.8, col=OXIDE,
			facet=(0.7, 90, 6, 1.0))
	b.add(poly([(-14.6, 29.4), (-12.8, 30.6), (-14.2, 31.4), (-12.4, 32.4), (15.6, 33.2), (15.6, 30.0)]), h=1.3, z=0.4, bevel=1.3, col=HIDE,
			facet=(0.7, 2, 9, 0.9))
	for dx in (-1.8, -0.6, 0.6, 1.8):
		b.dab(Stroke([(dx - 0.5, 29.6), (dx + 0.5, 33.2)], 0.8), CHALK, h=0.3, bevel=0.4)
	# Tail and the raised wing, feather by feather.
	b.add(poly([(-4.6, 40.6), (-12.6, 30.4), (-9.6, 29.4), (-7.6, 32.2), (-6.0, 30.0), (-1.4, 37.6)]), h=1.1, bevel=1.2, col=black, facet=feather)
	for k, ang in enumerate((168, 158, 148, 138, 128, 118)):
		ln = 21.6 + (1.2 if k in (2, 3) else 0.0)
		tip = (-2.4 + math.cos(math.radians(ang)) * ln, 48.6 + math.sin(math.radians(ang)) * ln)
		b.add(Stroke([(-2.4, 48.6), tip], [6.4, 4.4]), h=1.0, z=0.12 * k, col=black if k % 2 else slate, bevel=1.3, facet=(0.5, ang, 8, 0.7))
	b.add(curve([(-2.0, 43.6), (-9.6, 47.0), (-15.6, 53.6), (-13.6, 58.6), (-9.0, 61.2), (-3.6, 57.6), (1.0, 51.0)]), h=1.7, z=0.9, bevel=3.0, col=black,
			facet=feather)
	for t in (0.0, 1.0, 2.0):
		b.cut(Stroke([(-13.6 + t * 2.4, 54.0 - t * 2.2), (-9.4 + t * 2.4, 58.6 - t * 2.2)], 0.45), 0.3, col=slate)
	# Body, head, beak.
	b.add(oval(0.4, 43.6, 7.6, 10.6, turn=-18), h=2.3, z=0.3, bevel=5.0, col=black, facet=(0.7, 75, 6, 1.0))
	b.dab(curve([(-2.8, 50.0), (3.6, 47.2), (4.6, 40.4), (1.6, 34.8), (-3.2, 36.8), (-4.8, 44.0)]), slate, h=0.6, bevel=1.4)
	for y in (46.4, 43.6, 40.8, 38.2):
		b.cut(Stroke([(-3.6, y - 0.6), (0.0, y - 1.8), (3.4, y - 0.4)], 0.45), 0.3, col=black)
	b.add(oval(6.6, 56.4, 5.4, 5.0), h=2.2, z=0.6, col=black, facet=(0.6, 20, 4, 0.9))
	b.add(curve([(10.2, 58.8), (15.4, 57.6), (20.8, 54.2), (20.8, 54.2), (15.0, 53.8), (10.4, 53.2)]), h=1.3, z=0.4, bevel=1.6, col=(0.21, 0.21, 0.23),
			facet=(0.5, -15, 5, 0.8), gloss=0.2)
	b.cut(Stroke([(11.0, 55.7), (19.6, 54.5)], 0.35), 0.3)
	b.dab(oval(8.3, 57.8, 1.0, 1.0, n=14), OCHRE, h=0.3, bevel=0.5)
	b.dab(oval(8.5, 57.7, 0.42, 0.42, n=10), SOOT)
	for dx in (-1.6, 1.6):
		b.add(Stroke([(dx, 35.4), (dx + 0.2, 33.0)], 1.1), h=0.7, z=1.6, col=(0.35, 0.33, 0.30), bevel=0.5)
		for t in (-1.0, 0.0, 1.0):
			b.dab(Stroke([(dx + 0.2, 33.2), (dx + 0.2 + t * 1.1, 31.6)], 0.6), (0.35, 0.33, 0.30), h=0.3, bevel=0.3)
	return b.bake()


def barrel_roller():
	"""Chapter 2's bowler: a drowned deckhand, barrel in his arms, weed
	for a beard."""
	b = Board("barrel_roller", 60, 75, seed=43)
	skin = (0.50, 0.63, 0.58)
	weed = (0.27, 0.42, 0.36)
	coat = WOAD
	dark = (0.15, 0.22, 0.31)
	cloth = (0.9, 90, 6, 1.0)
	for side in (-1, 1):
		b.add(Stroke([(side * 8.6, 17.0), (side * 9.6, 6.0)], [8.6, 7.6]), h=1.5, col=(0.20, 0.21, 0.24), bevel=2.8, facet=cloth)
		foot = curve([(-17.6, 0.0), (-17.6, 0.0), (-17.8, 4.6), (-12.6, 7.4), (-5.6, 6.4), (-4.0, 0.0), (-4.0, 0.0)])
		b.add(foot if side < 0 else shift(mirror(foot), 0.5), h=1.8, col=LEATHER, bevel=2.6, facet=(0.7, 10 * -side, 4, 0.9))
		b.cut(Stroke([(side * 5.6, 5.4), (side * 15.6, 4.4)], 0.5), 0.3, stain=0.5)
	b.add(curve([(-18.6, 42), (-20.0, 28), (-17.4, 15.6), (-8, 12.0), (8, 12.0), (17.4, 15.6), (20.0, 28), (18.6, 42), (13, 50.2), (-13, 50.2)]),
			h=2.3, bevel=7.0, col=coat, facet=cloth)
	b.cut(Stroke([(0.2, 49.0), (0.3, 13.0)], 0.6), 0.35, col=dark, stain=0.8)
	# Head under a flat cap.
	b.add(curve([(-9.6, 53), (-10.2, 60), (-7.0, 65.4), (0.2, 67.4), (7.4, 65.4), (10.6, 60), (10.0, 53), (5.0, 48.6), (-4.6, 48.6)]), h=2.5, z=0.3,
			bevel=6.0, col=skin, facet=(0.8, 30, 3, 0.9))
	for sx in (-1, 1):
		b.dab(oval(0.2 + sx * 4.0, 59.4, 1.7, 1.3, n=14), (0.80, 0.76, 0.55), h=0.3, bevel=0.5)
		b.dab(oval(0.2 + sx * 3.8, 59.2, 0.55, 0.55, n=10), SOOT)
		b.cut(Stroke([(0.2 + sx * 6.0, 57.0), (0.2 + sx * 2.4, 57.2)], 0.4), 0.25, col=weed)
	for k, (x, dx, dy) in enumerate(((-4.4, -1.6, 0.0), (-2.2, -0.4, -2.2), (0.2, 0.5, -3.4), (2.6, 1.0, -2.0), (4.8, 1.8, 0.4))):
		b.dab(Stroke([(x, 56.0), (x + dx * 0.6, 51.6), (x + dx, 46.6 + dy)], [2.0, 1.6, 0.9]), weed, h=0.75, bevel=0.8)
	b.add(curve([(-10.8, 63.0), (-9.6, 68.4), (-3.0, 72.0), (4.0, 72.2), (10.0, 69.4), (12.8, 64.4), (11.6, 62.6), (0.4, 64.4)]), h=1.9, z=0.9,
			bevel=3.0, col=(0.42, 0.23, 0.17), facet=(0.8, 10, 5, 1.0))
	b.add(Stroke([(-9.6, 63.2), (1.0, 62.0), (11.8, 63.0)], 2.3), h=0.5, on=True, col=(0.30, 0.16, 0.12))
	# The barrel.
	b.add(poly(curve([(-11.6, 38.0), (-11.6, 38.0), (-13.4, 27.6), (-11.6, 17.2), (-11.6, 17.2), (11.8, 17.2), (11.8, 17.2), (13.6, 27.6),
			(11.8, 38.0), (11.8, 38.0)])), h=2.7, z=1.4, bevel=4.5, col=HIDE, facet=(0.8, 90, 8, 1.0))
	for x in (-7.2, -2.6, 2.4, 7.2):
		b.cut(Stroke([(x * 0.92, 37.4), (x, 27.6), (x * 0.92, 17.8)], 0.45), 0.35, stain=0.6)
	for y in (34.2, 21.0):
		b.add(Stroke([(-12.6, y), (0.1, y - 0.3), (12.8, y)], 1.9), h=0.4, on=True, col=IRON)
	# Arms round it.
	for side in (-1, 1):
		o = 0.3 if side > 0 else 0.0
		b.add(Stroke([(side * 16.8 + o, 44.0), (side * 21.4 + o, 33.0), (side * 15.6 + o, 25.4)], [7.8, 7.0, 6.2]), h=2.0, z=1.2, col=coat, bevel=3.0,
				facet=cloth)
		b.add(oval(side * 12.8 + o, 25.2, 4.0, 3.5, turn=side * 20), h=2.0, z=2.6, col=skin, facet=(0.6, 0, 3, 0.8))
		for dy in (-1.2, 0.1, 1.4):
			b.cut(Stroke([(side * 9.4 + o, 25.4 + dy * 1.1), (side * 12.6 + o, 25.2 + dy)], 0.45), 0.4, col=weed)
	return b.bake()


def great_horn():
	"""Chapter 2's rune stone: a great horn on a trestle."""
	b = Board("great_horn", 50, 62.5, seed=47)
	horn = (0.80, 0.74, 0.60)
	b.add(poly([(-20.4, 0.0), (-20.8, 4.2), (19.8, 4.0), (19.4, 0.0)]), h=1.2, bevel=0.9, col=LEATHER, facet=(0.9, 1, 9, 1.0))
	b.add(Stroke([(-15.6, 3.4), (-3.4, 25.6)], 2.9), h=1.0, col=HIDE, bevel=1.3)
	b.add(Stroke([(14.6, 3.4), (-0.4, 25.6)], 2.9), h=1.0, col=HIDE, bevel=1.3)
	b.add(Stroke([(-10.6, 12.2), (8.4, 12.6)], 1.9), h=0.9, z=0.3, col=HIDE, bevel=0.9)
	# The horn, mouthpiece low on the left, bell high on the right.
	b.add(Stroke([(-19.4, 19.6), (-9.0, 21.8), (1.6, 29.4), (9.0, 40.6), (11.0, 48.6)], [1.9, 4.8, 9.2, 13.6, 17.6]), h=2.4, z=0.5, col=horn, gloss=0.25,
			facet=(0.7, 55, 7, 0.8))
	b.dab(curve([(-19.6, 20.6), (-9.0, 24.0), (-2.0, 28.6), (-6.0, 21.6), (-14.0, 19.0)]), HIDE, soft=2.2)
	for a, c, w in (((-9.9, 24.6), (-8.2, 19.2), 1.4), ((-2.2, 33.4), (5.2, 25.6), 1.6), ((2.2, 42.8), (15.8, 38.6), 1.7)):
		b.add(Stroke([a, c], w), h=0.45, on=True, col=BRONZE)
	b.add(oval(-20.2, 19.6, 1.7, 2.0), h=1.0, z=0.4, col=BRONZE)
	b.add(oval(11.9, 53.2, 11.2, 5.4, turn=8, n=40), h=1.3, z=1.6, col=BRONZE, bevel=1.6, facet=(0.5, 9, 4, 0.7), gloss=0.2)
	b.cut(oval(11.9, 53.2, 9.0, 3.5, turn=8, n=32), 1.2, bevel=1.0)
	# Lashed to the trestle.
	for dx in (-1.4, 0.0, 1.4):
		b.dab(Stroke([(-3.6 + dx, 22.8), (-1.6 + dx, 27.8)], 0.8), LEATHER, h=0.3, bevel=0.4)
	return b.bake()


# ------------------------------------------------------------------- forge

def slag():
	"""The forge's slime: a heap of cooling slag with a temper."""
	b = Board("slag", 50, 50, seed=23)
	rock = (0.28, 0.25, 0.25)
	dark = (0.16, 0.14, 0.15)
	b.add(poly([(-23.4, 0.0), (-23.7, 7), (-21.0, 14.5), (-19.6, 22), (-14.0, 30.5), (-9.6, 37.0), (-3.6, 41.4), (2.4, 42.8), (8.2, 38.4),
			(13.6, 31.2), (18.8, 23), (21.6, 13), (23.7, 6), (23.4, 0.0)]), h=2.5, bevel=6.5, col=rock, facet=(1.7, 35, 1.6, 1.0))
	b.add(poly([(-16.0, 0.0), (-17.4, 9.0), (-12.0, 15.6), (-4.0, 14.0), (-1.6, 6.0), (-2.6, 0.0)]), h=0.7, on=True, col=dark, facet=(1.3, 120, 1.5, 1.0))
	b.add(poly([(8.0, 0.0), (7.0, 8.4), (12.6, 13.0), (19.6, 9.0), (20.6, 0.0)]), h=0.6, on=True, col=dark, facet=(1.3, 60, 1.5, 1.0))
	for pts, w in (([(-17.0, 21.0), (-12.0, 17.6), (-13.6, 11.6), (-9.0, 7.0)], [0.5, 0.9, 0.7, 0.4]), ([(-12.0, 17.6), (-6.4, 15.4)], [0.7, 0.3]),
			([(4.0, 40.0), (6.4, 34.6), (3.6, 31.0)], [0.4, 0.8, 0.4]), ([(6.4, 34.6), (11.0, 31.4)], [0.6, 0.3]),
			([(18.6, 15.0), (13.0, 11.6), (14.6, 6.4), (10.4, 3.0)], [0.4, 0.9, 0.7, 0.4]), ([(-2.0, 9.6), (2.6, 6.6), (1.2, 2.6)], [0.4, 0.7, 0.4])):
		b.cut(Stroke(pts, w), 0.5, col=EMBER, stain=1.0)
	# A scowl.
	b.cut(poly([(-10.4, 28.4), (-2.6, 24.4), (-2.9, 21.6), (-9.6, 23.0)]), 0.5, col=OCHRE, stain=1.0, bevel=0.5)
	b.cut(poly([(11.0, 28.6), (3.2, 24.4), (3.5, 21.6), (10.2, 23.2)]), 0.5, col=OCHRE, stain=1.0, bevel=0.5)
	b.dab(oval(-5.4, 23.8, 1.2, 1.3, n=12), SOOT)
	b.dab(oval(6.0, 23.9, 1.2, 1.3, n=12), SOOT)
	b.dab(Stroke([(-11.6, 30.6), (-1.6, 25.4)], [2.4, 1.6]), dark, h=0.7, bevel=0.8)
	b.dab(Stroke([(12.2, 30.8), (2.2, 25.4)], [2.4, 1.6]), dark, h=0.7, bevel=0.8)
	b.cut(Stroke([(-5.6, 15.6), (0.2, 16.8), (6.2, 15.6)], [0.8, 1.3, 0.8]), 0.7)
	return b.bake()


def _striker(b, cx, beard, seed):
	"""A forge dwarf from the chest up: nose, brows, a beard down over the plate."""
	j = (seed * 0.37) % 1.0 - 0.5
	skin = (0.72, 0.50, 0.38)
	b.add(curve([(cx - 12.0, 20), (cx - 11.6, 33), (cx - 7.0, 38.0), (cx + 7.0, 38.0), (cx + 11.6, 33), (cx + 12.0, 20)]), h=1.6, bevel=3.0,
			col=LEATHER, facet=(0.9, 90, 6, 1.0))
	b.add(curve([(cx - 7.6, 39.4), (cx - 7.3, 46.0), (cx, 48.0), (cx + 7.3, 46.0), (cx + 7.6, 39.4), (cx + 4.0, 36.6), (cx - 4.0, 36.6)]), h=2.1,
			bevel=3.2, col=skin, facet=(0.5, 20, 3, 0.8))
	for sx in (-1, 1):
		b.dab(oval(cx + sx * 3.2, 44.2, 1.3, 0.95, n=14), CHALK, h=0.3, bevel=0.5)
		b.dab(oval(cx + sx * 3.0, 44.1, 0.5, 0.5, n=10), SOOT)
		b.dab(Stroke([(cx + sx * 5.4, 46.4 + j * 0.5), (cx + sx * 1.2, 45.2)], [1.3, 1.7]), beard, h=0.6, bevel=0.6)
	b.dab(oval(cx, 41.6, 2.3, 2.7, n=16), (0.76, 0.46, 0.36), h=1.0, bevel=1.8)
	return skin


def _striker_front(b, cx, beard, seed):
	j = (seed * 0.37) % 1.0 - 0.5
	b.add(curve([(cx - 7.8, 41.0), (cx - 8.6, 33), (cx - 5.2, 25.4 - j), (cx, 22.6 - j * 2), (cx + 5.2, 25.4 - j), (cx + 8.6, 33), (cx + 7.8, 41.0),
			(cx + 3.0, 39.0), (cx - 3.0, 39.0)]), h=1.6, on=True, col=beard, facet=(0.5, 90, 7, 1.0))
	for dx in (-4.4, -2.2, 0.0, 2.2, 4.4):
		b.cut(Stroke([(cx + dx, 37.6), (cx + dx * 0.8, 26.6 + abs(dx) * 0.7)], 0.45), 0.35, col=None)
	for sx in (-1, 1):
		b.dab(Stroke([(cx + sx * 0.8, 39.6), (cx + sx * 5.6, 37.6 - j)], [1.9, 1.0]), beard, h=0.6, bevel=0.6)
	b.add(curve([(cx - 8.2, 46.0), (cx - 7.6, 51.0), (cx - 3.6, 55.2), (cx, 56.0), (cx + 3.6, 55.2), (cx + 7.6, 51.0), (cx + 8.2, 46.0), (cx, 44.8)]),
			h=2.5, z=1.6, bevel=4.2, col=IRON, facet=(0.8, 84, 4, 0.8), gloss=0.15)
	b.add(Stroke([(cx - 8.0, 46.6), (cx, 45.6), (cx + 8.0, 46.6)], 1.8), h=0.4, on=True, col=BRONZE)
	for x in (-5.4, -1.8, 1.8, 5.4):
		b.dab(oval(cx + x, 46.4 - abs(x) * 0.08, 0.4, 0.4, n=10), IRON, h=0.2, bevel=0.25)


def strikers():
	"""The forge's shield wall: three dwarfs behind riveted plate, sledges up."""
	b = Board("strikers", 95, 59.375, seed=53)
	beards = ((0.50, 0.30, 0.16), (0.20, 0.17, 0.16), (0.60, 0.59, 0.55))
	centres = (-31.4, 0.3, 31.6)
	for x in (-41.4, 41.0):
		b.add(Stroke([(x, 22.0), (x + 0.5, 52.0)], 1.7), h=0.8, col=HIDE, bevel=0.85, facet=(0.6, 89, 9, 0.8))
		b.add(poly([(x - 4.6, 50.6), (x - 4.8, 59.0), (x + 5.2, 59.3), (x + 5.4, 51.0)]), h=1.4, z=0.3, bevel=1.1, col=IRON, facet=(0.7, 5, 4, 0.9),
				gloss=0.15)
		b.cut(Stroke([(x - 2.0, 51.6), (x - 2.1, 58.6)], 0.4), 0.2, stain=0.5)
	for i, cx in enumerate(centres):
		_striker(b, cx, beards[i], i + 1)
	# The plate: three sheets, seams and rivets.
	b.add(poly([(-46.4, 0.0), (-46.7, 25.0), (46.6, 24.8), (46.4, 0.0)]), h=1.4, z=1.0, bevel=0.9, col=IRON, facet=(1.3, 12, 2.2, 0.9), gloss=0.1)
	for x in (-15.6, 15.8):
		b.cut(Stroke([(x, 0.6), (x + 0.2, 24.4)], 0.7), 0.4)
		for y in (3.4, 9.4, 15.4, 21.4):
			for sx in (-1.5, 1.5):
				b.dab(oval(x + sx, y, 0.5, 0.5, n=10), (0.40, 0.41, 0.43), h=0.25, bevel=0.3)
	b.add(Stroke([(-46.2, 23.6), (0, 23.2), (46.2, 23.4)], 2.6), h=0.4, on=True, col=(0.21, 0.21, 0.23))
	for i in range(16):
		b.dab(oval(-44.0 + i * 5.87, 23.4, 0.5, 0.5, n=10), (0.40, 0.41, 0.43), h=0.25, bevel=0.3)
	for a, c in (((-40.0, 15.0), (-33.0, 8.4)), ((-6.4, 17.6), (-1.6, 6.0)), ((24.0, 6.6), (33.6, 10.4)), ((36.0, 17.4), (41.6, 12.6))):
		b.cut(Stroke([a, c], 0.35), 0.15, col=(0.42, 0.43, 0.45), stain=0.6)
	b.dab(curve([(-46.0, 0.4), (-46.2, 5.0), (-30, 2.6), (0, 3.2), (30, 2.4), (46.0, 5.0), (46.0, 0.4)]), (0.36, 0.22, 0.15), soft=2.6)
	for i, cx in enumerate(centres):
		_striker_front(b, cx, beards[i], i + 1)
	return b.bake()


def bellows_dwarf():
	"""The forge's own: a dwarf with a great pair of bellows in his arms."""
	b = Board("bellows_dwarf", 50, 59.375, seed=59)
	skin = (0.72, 0.50, 0.38)
	tunic = (0.33, 0.40, 0.28)
	beard = (0.62, 0.31, 0.15)
	b.add(curve([(-17.6, 5.0), (-21.0, 20), (-20.6, 31), (-15.6, 40.4), (15.6, 40.4), (20.6, 31), (21.0, 20), (17.6, 5.0)]), h=1.9, bevel=4.6,
			col=tunic, facet=(0.9, 90, 6, 1.0))
	foot = curve([(-20.8, 0.0), (-20.8, 0.0), (-21.0, 5.0), (-15.6, 8.0), (-7.6, 7.0), (-5.6, 0.0), (-5.6, 0.0)])
	b.add(foot, h=1.8, z=0.4, col=(0.22, 0.15, 0.11), bevel=2.6, facet=(0.7, 10, 4, 0.9))
	b.add(mirror(foot), h=1.8, z=0.4, col=(0.22, 0.15, 0.11), bevel=2.6, facet=(0.7, -10, 4, 0.9))
	# The bellows: a pear of board and hide, iron nozzle to the floor.
	b.add(poly([(-2.6, 11.0), (-1.3, 0.0), (1.3, 0.0), (2.6, 11.0)]), h=1.6, z=1.4, bevel=1.4, col=IRON, facet=(0.6, 90, 5, 0.8))
	pear = [(0.0, 33.6), (8.8, 30.6), (12.2, 22.8), (9.4, 14.0), (3.8, 9.4), (-3.8, 9.4), (-9.4, 14.0), (-12.2, 22.8), (-8.8, 30.6)]
	b.add(curve(pear), h=1.4, z=1.4, bevel=1.6, col=LEATHER, facet=(0.5, 0, 3, 1.0))
	b.add(shift(curve(pear), 0, 0, 0.84, (0.0, 21.6)), h=2.0, z=2.2, bevel=4.5, col=HIDE, facet=(0.8, 90, 7, 1.0))
	b.cut(Stroke([(0.0, 26.0), (0.0, 12.6)], 0.5), 0.3, stain=0.6)
	b.cut(oval(0.0, 19.6, 1.8, 1.8, n=16), 0.8, bevel=0.8)
	for px, py in _ring(0.0, 20.6, 7.6, 9, 20):
		if py < 27.0:
			b.dab(oval(px * 0.92, py, 0.5, 0.5, n=10), BRONZE, h=0.25, bevel=0.3)
	# Arms down to it.
	for side in (-1, 1):
		b.add(Stroke([(side * 15.0, 37.0), (side * 18.6, 27.6), (side * 13.2, 20.6)], [6.8, 6.2, 5.4]), h=1.8, z=2.4, col=tunic, bevel=2.6,
				facet=(0.9, 90, 5, 1.0))
		b.add(oval(side * 11.2, 19.8, 3.3, 2.9, turn=side * 25), h=1.8, z=3.6, col=skin, facet=(0.5, 0, 3, 0.8))
		for dy in (-0.9, 0.2, 1.2):
			b.cut(Stroke([(side * 8.7, 20.0 + dy), (side * 11.2, 19.8 + dy)], 0.4), 0.35)
	# Head: cap, nose, a red beard down over the bellows.
	b.add(curve([(-9.4, 40.4), (-9.0, 48.6), (0.0, 51.0), (9.0, 48.6), (9.4, 40.4), (5.0, 37.0), (-5.0, 37.0)]), h=2.2, z=2.6, bevel=3.6, col=skin,
			facet=(0.5, 20, 3, 0.8))
	b.add(curve([(-9.6, 43.0), (-10.8, 34.0), (-6.6, 26.4), (0.0, 23.2), (6.6, 26.4), (10.8, 34.0), (9.6, 43.0), (3.6, 40.4), (-3.6, 40.4)]),
			h=1.7, on=True, col=beard, facet=(0.5, 90, 7, 1.0))
	for dx in (-5.6, -2.8, 0.0, 2.8, 5.6):
		b.cut(Stroke([(dx, 38.8), (dx * 0.8, 27.4 + abs(dx) * 0.7)], 0.45), 0.35, col=None)
	for sx in (-1, 1):
		b.dab(oval(sx * 3.8, 46.2, 1.5, 1.05, n=14), CHALK, h=0.3, bevel=0.5)
		b.dab(oval(sx * 3.6, 46.0, 0.55, 0.55, n=10), SOOT)
		b.dab(Stroke([(sx * 6.6, 48.6), (sx * 1.4, 47.4)], [1.4, 1.9]), beard, h=0.6, bevel=0.6)
		b.dab(Stroke([(sx * 0.9, 41.0), (sx * 7.0, 38.6)], [2.2, 1.1]), beard, h=0.6, bevel=0.6)
	b.dab(oval(0.0, 43.2, 2.8, 3.2, n=16), (0.76, 0.46, 0.36), h=1.1, bevel=1.9)
	b.add(curve([(-10.6, 47.6), (-10.2, 53.4), (-5.6, 58.2), (0.0, 59.3), (5.6, 58.2), (10.2, 53.4), (10.6, 47.6), (0.0, 46.4)]), h=2.3, z=3.0, bevel=4.2,
			col=(0.40, 0.25, 0.15), facet=(0.8, 84, 4, 0.9))
	b.add(Stroke([(-10.4, 48.2), (0.0, 47.2), (10.4, 48.2)], 2.0), h=0.4, on=True, col=(0.26, 0.16, 0.10))
	return b.bake()


# --------------------------------------------------------------- christmas

HOLLY = (0.64, 0.16, 0.13)
FIR = (0.21, 0.40, 0.26)
GILT = (0.80, 0.60, 0.20)
FUR = (0.90, 0.88, 0.82)


def snowman():
	"""A snowman in a top hat and scarf, a snowball ready in his twig hand."""
	b = Board("snowman", 50, 62.5, seed=61)
	shade = (0.72, 0.79, 0.86)
	twig = (0.36, 0.25, 0.16)
	felt = (0.13, 0.13, 0.15)
	carrot = (0.82, 0.44, 0.14)
	pack = (1.3, 20, 1.6, 0.8)
	b.add(Stroke([(-8.0, 35.0), (-16.0, 37.6), (-22.8, 38.4)], [1.8, 1.5, 1.2]), h=0.7, col=twig, bevel=0.7)
	b.add(Stroke([(-17.0, 37.8), (-20.6, 41.8)], [1.2, 0.9]), h=0.6, col=twig, bevel=0.5)
	b.add(Stroke([(-18.0, 37.6), (-21.6, 34.8)], [1.2, 0.9]), h=0.6, col=twig, bevel=0.5)
	b.add(Stroke([(8.0, 35.0), (14.6, 41.0), (19.4, 46.6)], [1.8, 1.5, 1.3]), h=0.7, col=twig, bevel=0.7)
	b.add(Stroke([(15.6, 42.2), (14.2, 46.4)], [1.1, 0.8]), h=0.6, col=twig, bevel=0.5)
	# Three balls.
	b.add(poly(curve([(-12.6, 0.0), (-12.6, 0.0), (-17.0, 7.0), (-16.6, 17.0), (-11.0, 25.6), (0, 28.6), (11.0, 25.6), (16.6, 17.0), (17.0, 7.0),
			(12.6, 0.0), (12.6, 0.0)])), h=2.6, bevel=9.0, col=SNOW, facet=pack)
	b.dab(curve([(1.0, 1.6), (11.6, 2.4), (15.4, 10.0), (13.6, 18.0), (11.4, 9.0)]), shade, soft=2.4)
	b.add(oval(0.0, 33.8, 11.8, 10.4), h=2.5, z=0.5, bevel=7.0, col=SNOW, facet=(1.2, 50, 1.6, 0.8))
	b.dab(curve([(1.0, 24.4), (8.0, 26.0), (11.0, 32.0), (9.6, 38.0), (7.6, 30.0)]), shade, soft=2.0)
	b.add(oval(0.0, 47.6, 8.4, 7.8), h=2.4, z=1.0, bevel=5.6, col=SNOW, facet=(1.1, 80, 1.6, 0.8))
	for x, y in ((0.3, 35.8), (0.4, 31.2), (0.2, 20.6), (0.3, 14.6)):
		b.dab(oval(x, y, 1.15, 1.1, n=12), SOOT, h=0.35, bevel=0.5)
	# Scarf, with a tail.
	b.add(poly([(4.2, 41.6), (9.0, 42.0), (10.0, 29.4), (5.4, 28.8)]), h=0.9, on=True, col=HOLLY, facet=(0.6, 88, 5, 0.8))
	b.add(Stroke([(-7.6, 42.0), (0.0, 40.6), (7.6, 42.0)], 3.7), h=1.0, on=True, col=HOLLY, facet=(0.6, 5, 5, 0.8))
	for y in (32.6, 35.0):
		b.dab(Stroke([(5.6, y - 0.2), (9.6, y + 0.2)], 0.8), FUR)
	for x in (5.9, 7.2, 8.5):
		b.cut(Stroke([(x, 30.6), (x + 0.1, 29.2)], 0.4), 0.3)
	# Coal and carrot.
	for sx in (-1, 1):
		b.dab(oval(sx * 3.1, 50.2, 1.05, 1.1, n=12), SOOT, h=0.3, bevel=0.45)
	for i, x in enumerate((-3.6, -1.9, 0.0, 1.9, 3.6)):
		b.dab(oval(x, 44.6 + abs(i - 2) * 0.5, 0.55, 0.55, n=10), SOOT, h=0.2, bevel=0.3)
	b.dab(curve([(-0.6, 48.4), (-0.6, 48.4), (-0.4, 46.0), (-0.4, 46.0), (9.8, 46.4), (9.8, 46.4)]), carrot, h=1.2, bevel=1.1)
	for x in (2.6, 5.0):
		b.cut(Stroke([(x, 47.6), (x + 0.3, 46.6)], 0.3), 0.2)
	# Top hat.
	b.add(poly([(-6.0, 54.4), (-6.8, 62.3), (6.8, 62.3), (6.0, 54.4)]), h=1.9, z=1.6, bevel=1.6, col=felt, facet=(0.7, 88, 5, 0.7))
	b.add(Stroke([(-7.7, 54.6), (7.7, 54.6)], 1.9), h=1.3, z=1.8, col=felt, bevel=0.95)
	b.add(poly([(-6.1, 55.7), (-6.3, 58.0), (6.3, 58.0), (6.1, 55.7)]), h=0.3, on=True, col=HOLLY)
	b.add(oval(21.0, 49.6, 3.7, 3.6), h=1.8, z=0.6, bevel=3.0, col=SNOW, facet=(0.9, 30, 1.5, 0.8))
	return b.bake()


def _nutcracker(behind):
	"""A wooden soldier with the same outline both ways: only a ball in the
	back, where the key is, knocks him down."""
	b = Board("nutcracker", 50, 68.75, seed=67 + (2 if behind else 0))
	black = (0.12, 0.12, 0.14)
	hair = (0.86, 0.84, 0.78)
	turned = (0.6, 0, 6, 0.7)
	for sx in (-1, 1):
		b.add(poly([(sx * 1.2, 6.0), (sx * 1.0, 22.6), (sx * 9.2, 22.6), (sx * 8.6, 6.0)][::sx]), h=1.6, bevel=2.4, col=CHALK, facet=(0.6, 90, 6, 0.7))
		b.add(poly([(sx * 0.8, 0.0), (sx * 0.8, 8.4), (sx * 9.4, 8.4), (sx * 10.8, 0.0)][::sx]), h=1.9, z=0.2, bevel=1.8, col=black, gloss=0.2,
				facet=(0.7, 0, 4, 0.6))
	b.add(poly([(-12.4, 20.6), (-11.0, 43.6), (11.0, 43.6), (12.4, 20.6)]), h=2.2, z=0.4, bevel=3.0, col=HOLLY, facet=(0.7, 90, 6, 0.8))
	for sx in (-1, 1):
		b.add(Stroke([(sx * 14.6, 40.4), (sx * 15.6, 24.6)], [5.4, 4.8]), h=1.9, z=0.6, col=HOLLY, bevel=2.2, facet=(0.7, 90, 6, 0.8))
		b.add(poly([(sx * 13.0, 24.0), (sx * 13.0, 26.6), (sx * 18.0, 26.6), (sx * 18.0, 24.0)][::sx]), h=0.35, on=True, col=GILT)
		b.add(oval(sx * 15.8, 20.6, 2.8, 2.9), h=1.8, z=0.6, col=SKIN, facet=(0.5, 0, 3, 0.7))
		b.add(oval(sx * 14.8, 42.8, 4.8, 2.3), h=1.5, z=1.8, bevel=1.6, col=GILT, gloss=0.2)
		for dx in (-2.4, -0.8, 0.8, 2.4):
			b.cut(Stroke([(sx * 14.8 + dx, 42.4), (sx * 14.8 + dx * 1.15, 40.9)], 0.35), 0.3)
	b.add(poly([(-12.1, 26.0), (-11.9, 29.2), (11.9, 29.2), (12.1, 26.0)]), h=0.4, on=True, col=black)
	b.add(curve([(-8.0, 44.0), (-8.4, 50.0), (-7.6, 55.4), (7.6, 55.4), (8.4, 50.0), (8.0, 44.0), (4.0, 42.4), (-4.0, 42.4)]), h=2.3, z=1.2, bevel=3.6,
			col=hair if behind else SKIN, facet=(0.5, 90 if behind else 20, 6 if behind else 3, 0.8))
	for sx in (-1, 1):
		b.add(Stroke([(sx * 8.4, 53.6), (sx * 9.0, 45.4)], [2.6, 3.4]), h=1.6, z=1.4, col=hair, bevel=1.4, facet=(0.5, 90, 6, 0.9))
	b.add(poly([(-9.4, 54.4), (-10.6, 68.5), (10.6, 68.5), (9.4, 54.4)]), h=2.2, z=2.0, bevel=1.8, col=black, facet=turned, gloss=0.15)
	b.add(poly([(-9.45, 54.6), (-9.7, 57.4), (9.7, 57.4), (9.45, 54.6)]), h=0.35, on=True, col=GILT)
	if behind:
		# Hair in a queue with a black bow, a seam down the coat, and the key.
		for x in (-5.4, -2.8, 0.0, 2.8, 5.4):
			b.cut(Stroke([(x, 53.6), (x * 0.8, 44.6)], 0.45), 0.35, col=None)
		b.dab(Stroke([(0.0, 45.0), (0.0, 39.6)], [3.4, 1.8]), hair, h=0.9, bevel=1.1)
		for sx in (-1, 1):
			b.dab(curve([(0.0, 45.2), (sx * 3.6, 47.0), (sx * 3.8, 43.6)]), black, h=0.6, bevel=0.6)
		b.dab(oval(0.0, 45.2, 0.9, 0.9, n=10), black, h=0.8, bevel=0.5)
		b.cut(Stroke([(0.0, 38.6), (0.0, 29.4)], 0.5), 0.3, stain=0.6)
		b.cut(Stroke([(0.0, 25.8), (0.0, 21.0)], 0.5), 0.3, stain=0.6)
		for sx in (-1, 1):
			b.dab(oval(sx * 6.2, 34.0, 4.2, 4.8, n=24), GILT, h=1.0, bevel=1.2, gloss=0.3)
			b.cut(oval(sx * 6.5, 34.0, 2.0, 2.6, n=18), 0.8, col=(0.36, 0.09, 0.08), bevel=0.6)
		b.dab(oval(0.0, 34.0, 2.3, 2.3, n=16), GILT, h=1.5, bevel=1.4, gloss=0.3)
		b.cut(oval(0.0, 34.0, 0.7, 0.7, n=10), 0.4, bevel=0.3)
		for sx in (-1, 1):
			b.dab(oval(sx * 3.4, 27.6, 0.8, 0.8, n=10), GILT, h=0.3, bevel=0.4)
		return b.bake()
	# Front: brows, a moustache, a mouthful of teeth, a square white beard.
	b.dab(oval(0.0, 62.6, 2.5, 3.1, n=18), GILT, h=0.5, bevel=0.7, gloss=0.3)
	for sx in (-1, 1):
		b.dab(oval(sx * 3.5, 50.4, 1.35, 1.0, n=14), CHALK, h=0.3, bevel=0.5)
		b.dab(oval(sx * 3.3, 50.3, 0.5, 0.5, n=10), SOOT)
		b.dab(Stroke([(sx * 6.4, 53.2), (sx * 1.5, 51.4)], [1.3, 1.8]), black, h=0.55, bevel=0.6)
	b.add(curve([(-5.8, 44.6), (-5.0, 38.6), (0.0, 36.0), (5.0, 38.6), (5.8, 44.6)]), h=1.2, on=True, col=hair, facet=(0.5, 90, 6, 0.9))
	b.dab(poly([(-5.0, 46.2), (-5.0, 42.2), (5.0, 42.2), (5.0, 46.2)]), FUR, h=0.4, bevel=0.3)
	b.cut(Stroke([(-4.6, 44.2), (4.6, 44.2)], 0.4), 0.3, col=SOOT, stain=1.0)
	for x in (-2.5, 0.0, 2.5):
		b.cut(Stroke([(x, 45.9), (x, 42.5)], 0.4), 0.3, col=SOOT, stain=1.0)
	for sx in (-1, 1):
		b.dab(Stroke([(sx * 0.9, 47.4), (sx * 6.8, 48.0)], [2.0, 0.9]), black, h=0.6, bevel=0.6)
	b.dab(oval(0.0, 49.0, 1.5, 2.1, n=14), (0.78, 0.50, 0.40), h=0.9, bevel=1.2)
	for x in (-3.0, 3.0):
		b.cut(Stroke([(x, 43.6), (x * 0.8, 38.4)], 0.4), 0.3, col=None)
	for y in (35.2, 32.2):
		b.add(Stroke([(-4.4, y), (4.4, y)], 1.3), h=0.35, on=True, col=GILT)
		for sx in (-1, 1):
			b.dab(oval(sx * 5.2, y, 0.9, 0.9, n=10), GILT, h=0.4, bevel=0.4)
	b.dab(poly([(-2.3, 25.6), (-2.3, 29.6), (2.3, 29.6), (2.3, 25.6)]), GILT, h=0.5, bevel=0.4)
	b.cut(poly([(-1.1, 26.6), (-1.1, 28.6), (1.1, 28.6), (1.1, 26.6)]), 0.3, col=black)
	return b.bake()


def nutcracker():
	return _nutcracker(False)


def nutcracker_behind():
	return _nutcracker(True)


def _lad_head(b, cx, cy, r, top, z=1.2, dismay=False):
	"""A Yule Lad's head: grey beard, pink nose, a scowl (or with `dismay` a
	round mouth and worried brows), a red cap with a fur brim and a bobble up
	at `top`."""
	grey = (0.68, 0.68, 0.66)
	pr = r * 0.4
	for sx in (-1, 1):
		b.add(oval(cx + sx * (r + 0.5), cy + 0.6, 1.9, 2.3), h=1.4, z=z - 0.3, col=SKIN)
	b.add(oval(cx, cy, r, r * 0.95), h=2.3, z=z, bevel=r * 0.6, col=SKIN, facet=(0.5, 20, 3, 0.8))
	b.add(curve([(cx - r * 0.96, cy - 0.4), (cx - r * 0.92, cy - r * 0.75), (cx - r * 0.46, cy - r * 1.25), (cx, cy - r * 1.42),
			(cx + r * 0.46, cy - r * 1.25), (cx + r * 0.92, cy - r * 0.75), (cx + r * 0.96, cy - 0.4), (cx + r * 0.4, cy - r * 0.34),
			(cx - r * 0.4, cy - r * 0.34)]), h=1.5, on=True, col=grey, facet=(0.5, 90, 7, 1.0))
	for k in (-0.6, -0.3, 0.3, 0.6):
		b.cut(Stroke([(cx + r * k, cy - r * 0.62), (cx + r * k * 0.8, cy - r * (1.22 - abs(k) * 0.3))], 0.4), 0.3, col=None)
	if dismay:
		b.cut(oval(cx, cy - r * 0.7, r * 0.2, r * 0.25, n=16), 0.6, col=SOOT, bevel=0.4)
	else:
		b.cut(Stroke([(cx - r * 0.26, cy - r * 0.66), (cx, cy - r * 0.6), (cx + r * 0.26, cy - r * 0.66)], r * 0.14), 0.4, col=SOOT, stain=1.0)
	for sx in (-1, 1):
		b.dab(Stroke([(cx + sx * r * 0.1, cy - r * 0.38), (cx + sx * r * 0.7, cy - r * 0.5)], [r * 0.28, r * 0.13]), (0.80, 0.80, 0.78), h=0.6, bevel=0.6)
		b.dab(oval(cx + sx * r * 0.42, cy + r * 0.26, r * 0.18, r * 0.13, n=14), CHALK, h=0.3, bevel=0.4)
		b.dab(oval(cx + sx * r * 0.40, cy + r * 0.25, r * 0.07, r * 0.07, n=10), SOOT)
		brow = [(cx + sx * r * 0.78, cy + r * 0.42), (cx + sx * r * 0.18, cy + r * 0.62)] if dismay else \
				[(cx + sx * r * 0.78, cy + r * 0.58), (cx + sx * r * 0.16, cy + r * 0.36)]
		b.dab(Stroke(brow, [r * 0.16, r * 0.24]), (0.46, 0.46, 0.45), h=0.55, bevel=0.6)
	b.dab(oval(cx, cy - r * 0.1, r * 0.3, r * 0.33, n=16), (0.82, 0.50, 0.44), h=1.0, bevel=1.6)
	base = cy + r * 0.62
	b.add(poly(curve([(cx - r * 1.0, base), (cx - r * 1.0, base), (cx - r * 0.62, base + (top - base) * 0.45), (cx - 1.4, top - pr * 1.2),
			(cx + 1.4, top - pr * 1.2), (cx + r * 0.62, base + (top - base) * 0.45), (cx + r * 1.0, base), (cx + r * 1.0, base)])),
			h=2.2, z=z + 0.6, bevel=3.0, col=HOLLY, facet=(0.8, 80, 5, 0.9))
	b.add(Stroke([(cx - r * 0.92, base + r * 0.1), (cx + r * 0.92, base + r * 0.1)], r * 0.52), h=1.4, z=z + 1.4, col=FUR, bevel=r * 0.26,
			facet=(0.5, 30, 1.3, 1.0))
	b.add(oval(cx, top - pr, pr, pr), h=1.6, z=z + 0.9, bevel=pr * 0.8, col=FUR, facet=(0.5, 60, 1.3, 1.0))


def door_slammer():
	"""A Yule Lad in a green tunic and striped stockings, one arm out to
	the door he slams."""
	b = Board("door_slammer", 50, 68.75, seed=71)
	cloth = (0.9, 90, 6, 1.0)
	for sx in (-1, 1):
		b.add(Stroke([(sx * 5.0, 14.0), (sx * 5.2, 4.0)], 4.4), h=1.4, col=CHALK, bevel=1.9, facet=(0.5, 0, 5, 0.6))
		for y in (6.6, 9.4, 12.2):
			b.dab(Stroke([(sx * 3.7, y), (sx * 6.5, y)], 1.3), HOLLY)
		foot = curve([(2.2, 0.0), (2.2, 0.0), (2.0, 4.0), (6.0, 5.6), (11.8, 3.8), (13.0, 0.0), (13.0, 0.0)])
		b.add(foot if sx > 0 else mirror(foot), h=1.8, z=0.4, col=LEATHER, bevel=2.4, facet=(0.7, 10 * sx, 4, 0.9))
	b.add(poly(curve([(-12.6, 12.4), (-12.6, 12.4), (-12.8, 24.0), (-9.8, 38.2), (-9.8, 38.2), (9.8, 38.2), (9.8, 38.2), (12.8, 24.0),
			(12.6, 12.4), (12.6, 12.4)])), h=2.1, z=0.3, bevel=4.0, col=FIR, facet=cloth)
	for x in (-7.0, -2.4, 2.4, 7.0):
		b.cut(Stroke([(x, 19.6), (x * 1.04, 13.2)], 0.45), 0.3, stain=0.5)
	b.add(poly([(-12.8, 20.6), (-12.9, 24.0), (12.9, 24.0), (12.8, 20.6)]), h=0.4, on=True, col=LEATHER)
	b.dab(poly([(-2.3, 20.2), (-2.3, 24.4), (2.3, 24.4), (2.3, 20.2)]), GILT, h=0.5, bevel=0.4)
	b.cut(poly([(-1.1, 21.3), (-1.1, 23.3), (1.1, 23.3), (1.1, 21.3)]), 0.3, col=LEATHER)
	# One arm hangs, the other is out at the door.
	b.add(Stroke([(-10.4, 35.4), (-15.0, 27.4), (-14.8, 20.8)], [5.4, 5.0, 4.6]), h=1.8, z=0.9, col=FIR, bevel=2.4, facet=cloth)
	b.add(oval(-14.8, 17.8, 2.9, 2.9), h=1.8, z=0.9, col=SKIN, facet=(0.5, 0, 3, 0.7))
	b.add(Stroke([(10.0, 35.0), (16.4, 33.8), (20.2, 35.2)], [5.4, 4.8, 4.4]), h=1.8, z=0.9, col=FIR, bevel=2.4, facet=(0.9, 5, 6, 1.0))
	b.add(oval(21.5, 35.4, 3.2, 4.1), h=1.9, z=1.4, col=SKIN, facet=(0.5, 90, 3, 0.7))
	for dy in (-1.6, 0.0, 1.6):
		b.cut(Stroke([(21.6, 35.4 + dy), (24.4, 35.4 + dy * 1.1)], 0.4), 0.3)
	_lad_head(b, -1.0, 45.6, 8.4, 68.6)
	return b.bake()


def present_lad():
	"""A Yule Lad up out of a present with both arms in the air."""
	b = Board("present_lad", 50, 50, seed=73)
	cloth = (0.9, 90, 6, 1.0)
	b.add(poly(curve([(-9.8, 0.0), (-9.8, 0.0), (-9.2, 10.0), (-7.2, 17.4), (-7.2, 17.4), (7.2, 17.4), (7.2, 17.4), (9.2, 10.0), (9.8, 0.0),
			(9.8, 0.0)])), h=2.0, bevel=3.6, col=FIR, facet=cloth)
	b.cut(Stroke([(0.0, 12.6), (0.0, 0.6)], 0.5), 0.3, stain=0.6)
	for y in (9.6, 5.6, 1.8):
		b.dab(oval(1.5, y, 0.75, 0.75, n=10), GILT, h=0.3, bevel=0.35)
	for sx in (-1, 1):
		b.add(Stroke([(sx * 6.4, 14.4), (sx * 13.0, 18.8), (sx * 18.2, 23.8)], [5.4, 4.8, 4.2]), h=1.8, z=0.5, col=FIR, bevel=2.4,
				facet=(0.9, 40 * sx, 6, 1.0))
		b.add(oval(sx * 19.3, 25.9, 3.2, 3.3), h=1.9, z=1.0, col=SKIN, facet=(0.5, 0, 3, 0.7))
		for k in (-1.0, 0.0, 1.0):
			b.cut(Stroke([(sx * (19.3 + k * 1.3), 26.6), (sx * (19.6 + k * 1.6), 28.8)], 0.4), 0.3)
	_lad_head(b, 0.0, 23.8, 6.8, 48.7)
	return b.bake()


FIGURES = {
	"slime": (slime, 44.0),
	"caster": (caster, 42.0),
	"patroller": (patroller, 40.0),
	"shield_wall": (shield_wall, 90.0),
	"troll_bowler": (troll_bowler, 50.0),
	"rune_stone": (rune_stone, 42.0),
	"summoner": (summoner, 42.0),
	"oarsmen": (oarsmen, 90.0),
	"raven": (raven, 42.0),
	"barrel_roller": (barrel_roller, 50.0),
	"great_horn": (great_horn, 42.0),
	"slag": (slag, 44.0),
	"strikers": (strikers, 90.0),
	"stoker": (stoker, 42.0),
	"slag_roller": (slag_roller, 50.0),
	"bellows_dwarf": (bellows_dwarf, 42.0),
	"snowman": (snowman, 42.0),
	"nutcracker": (nutcracker, 32.0),
	"door_slammer": (door_slammer, 32.0),
	"present_lad": (present_lad, 30.0),
}

# Boards carved on the back too: the figure seen from behind, sawn to the
# mirror of its front.
BACKS = {"nutcracker": nutcracker_behind}
