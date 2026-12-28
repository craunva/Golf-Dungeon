"""The bosses' great boards and the forest's animals, carved like the enemies
(see carve.py, figures.py). They are laid out on the grids their boards
always had (`G`: x to the right, y DOWN from the top, in grid units), so a
hand, a staff's tip or the top of a head is where the game expects it; the
carving itself is done on a model a few times smaller than the board, which
makes the tool marks as bold as a carving that size would have.
"""
import math

from carve import (Board, Stroke, curve, poly, oval, mirror, shift,
		EMBER, BONE, CHALK, IRON, STEEL, BRONZE, OCHRE, OXIDE, WOAD, MOSS, VERDIGRIS, SOOT,
		LEATHER, HIDE, PLUM, SKIN, STONE, SNOW, OAK, OAK_DARK)
from figures import _round_shield, _ring

GILT = (0.78, 0.60, 0.24)


class G:
	"""A board laid out on a grid `gw` by `gh`, carved `w_cm` wide."""
	def __init__(self, name, gw, gh, w_cm, seed):
		self.k = w_cm / float(gw)
		self.gw, self.gh = gw, gh
		self.b = Board(name, w_cm, gh * self.k, seed=seed)

	def at(self, x, y):
		return ((x - self.gw / 2.0) * self.k, (self.gh - y) * self.k)

	def P(self, pts):
		return [self.at(x, y) for x, y in pts]

	def curve(self, pts):
		return curve(self.P(pts))

	def poly(self, pts):
		return poly(self.P(pts))

	def pc(self, pts):
		"""Smooth, with a corner wherever a point is given twice."""
		return poly(curve(self.P(pts)))

	def box(self, x0, y0, x1, y1):
		return poly(self.P([(x0, y0), (x0, y1), (x1, y1), (x1, y0)]))

	def oval(self, cx, cy, rx, ry, turn=0.0, n=40):
		x, y = self.at(cx, cy)
		return oval(x, y, rx * self.k, ry * self.k, turn=turn, n=n)

	def line(self, pts, w):
		return Stroke(self.P(pts), w * self.k if not isinstance(w, (list, tuple)) else [v * self.k for v in w])


def _lerp(a, b, t):
	return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


# -------------------------------------------------------------- mound-king

def _king(pose, up):
	"""Jarl Haugbui: draugr-grey under an iron helm, a white beard in two
	braids, a red cloak over mail, a staff with a rune orb in an iron claw.
	Seated (grid 256 x 300) or standing (256 x 400); `pose` moves the staff."""
	gh = 400 if up else 300
	g = G("mound_king_%s_%s" % ("standing" if up else "seated", pose), 256, gh, 70.0, seed=101)
	b = g.b
	skin = (0.52, 0.60, 0.53)
	cloak = (0.44, 0.17, 0.14)
	fold = (0.27, 0.10, 0.09)
	beard = (0.84, 0.82, 0.75)
	hose = (0.33, 0.28, 0.23)
	boot = (0.24, 0.17, 0.12)
	orb = (0.44, 0.34, 0.52) if pose == "idle" else (0.66, 0.44, 0.82)
	cloth = (0.9, 90, 9, 1.0)
	hem = 330 if up else 250
	# Cloak behind everything.
	b.add(g.pc([(66, 100), (66, 100), (42, 180), (28, hem), (28, hem), (228, hem), (228, hem), (214, 180), (190, 100), (190, 100)]),
			h=1.3, bevel=2.6, col=cloak, facet=cloth)
	for x0, x1 in ((58, 40), (50, 60), (198, 216), (206, 196)):
		b.cut(g.line([(x0, 150), (x1, hem - 6)], [2, 4]), 0.4, col=fold, stain=0.8)
	b.add(g.pc([(30, hem - 16), (30, hem - 16), (28, hem), (28, hem), (228, hem), (228, hem), (226, hem - 16), (226, hem - 16)]), h=0.3, on=True, col=OCHRE,
			facet=(0.5, 0, 6, 0.6))
	for x in range(36, 224, 12):
		b.cut(g.line([(x, hem - 13), (x + 6, hem - 4), (x + 12, hem - 13)], 1.6), 0.22, col=fold, stain=0.9)
	b.add(g.pc([(72, 95), (58, 100), (53, 112), (60, 126), (60, 126), (196, 126), (196, 126), (203, 112), (198, 100), (184, 95)]), h=1.6, z=0.7,
			bevel=2.6, col=(0.60, 0.54, 0.44), facet=(0.5, 75, 1.6, 1.0))
	# Legs.
	if up:
		for sx in (-1, 1):
			cx = 128 + sx * 22
			b.add(g.pc([(cx - 18, 236), (cx - 18, 236), (cx - 16, 376), (cx - 16, 376), (cx + 16, 376), (cx + 16, 376), (cx + 18, 236), (cx + 18, 236)]),
					h=1.8, z=0.5, bevel=3.2, col=hose, facet=cloth)
			for y in (268, 300, 332):       # cross garters
				b.cut(g.line([(cx - 15, y - 9), (cx + 15, y + 9)], 3), 0.3, col=OCHRE, stain=0.9)
				b.cut(g.line([(cx + 15, y - 9), (cx - 15, y + 9)], 3), 0.3, col=OCHRE, stain=0.9)
			b.add(g.pc([(cx - 16, 366), (cx - 16, 366), (cx - 20 + sx * 6, 386), (cx - 22 + sx * 8, 400), (cx - 22 + sx * 8, 400),
					(cx + 22 + sx * 8, 400), (cx + 22 + sx * 8, 400), (cx + 20 + sx * 6, 386), (cx + 16, 366), (cx + 16, 366)]),
					h=2.0, z=0.9, bevel=2.8, col=boot, facet=(0.7, 10 * sx, 4, 0.9))
	else:
		b.add(g.pc([(70, 204), (70, 204), (66, 222), (72, 240), (72, 240), (184, 240), (184, 240), (190, 222), (186, 204), (186, 204)]),
				h=1.8, z=0.5, bevel=3.2, col=hose, facet=(0.9, 0, 6, 0.9))
		for sx in (-1, 1):
			cx = 128 + sx * 29
			b.add(g.pc([(cx - 19, 232), (cx - 19, 232), (cx - 18, 284), (cx - 18, 284), (cx + 18, 284), (cx + 18, 284), (cx + 19, 232), (cx + 19, 232)]),
					h=1.9, z=1.0, bevel=3.4, col=hose, facet=cloth)
			b.add(g.oval(cx, 224, 22, 17), h=2.0, z=1.6, bevel=4.0, col=hose, facet=(0.9, 30 * sx, 3, 0.9))
			for y in (250, 268):
				b.cut(g.line([(cx - 16, y - 7), (cx + 16, y + 7)], 3), 0.3, col=OCHRE, stain=0.9)
				b.cut(g.line([(cx + 16, y - 7), (cx - 16, y + 7)], 3), 0.3, col=OCHRE, stain=0.9)
			b.add(g.pc([(cx - 20, 276), (cx - 20, 276), (cx - 25 + sx * 4, 290), (cx - 26 + sx * 5, 300), (cx - 26 + sx * 5, 300),
					(cx + 26 + sx * 5, 300), (cx + 26 + sx * 5, 300), (cx + 25 + sx * 4, 290), (cx + 20, 276), (cx + 20, 276)]),
					h=2.0, z=1.4, bevel=2.8, col=boot, facet=(0.7, 10 * sx, 4, 0.9))
	if up:      # the hauberk's skirt, split for riding
		b.add(g.pc([(74, 200), (74, 200), (70, 230), (68, 262), (68, 262), (124, 266), (124, 266), (128, 236), (132, 266), (132, 266),
				(188, 262), (188, 262), (186, 230), (182, 200), (182, 200)]), h=1.9, z=0.8, bevel=3.0, col=STEEL, facet=(0.5, 0, 2.2, 0.7))
		for i, y in enumerate(range(214, 262, 9)):
			b.cut(g.line([(72, y), (184, y)], 1.6), 0.22, col=IRON, stain=0.7)
			for x in range(76 + (i % 2) * 5, 184, 10):
				b.cut(g.line([(x, y + 1), (x, y + 7)], 1.3), 0.18, col=IRON, stain=0.6)
	# Mail shirt and belt.
	b.add(g.pc([(82, 106), (82, 106), (76, 150), (73, 206), (73, 206), (183, 206), (183, 206), (180, 150), (174, 106), (174, 106)]),
			h=2.1, z=0.9, bevel=3.4, col=STEEL, facet=(0.5, 0, 2.2, 0.7))
	for i, y in enumerate(range(120, 196, 9)):
		b.cut(g.line([(78, y), (178, y)], 1.6), 0.22, col=IRON, stain=0.7)
		for x in range(82 + (i % 2) * 5, 178, 10):
			b.cut(g.line([(x, y + 1), (x, y + 7)], 1.3), 0.18, col=IRON, stain=0.6)
	b.add(g.box(73, 195, 183, 210), h=0.45, on=True, col=LEATHER)
	b.dab(g.box(119, 193, 137, 212), GILT, h=0.6, bevel=0.5, gloss=0.3)
	b.cut(g.box(124, 198, 132, 207), 0.35, col=LEATHER)
	# His left arm (the picture's left) on his knee or hip, hand a fist.
	b.add(g.line([(72, 116), (60, 160), (58, 204)], [27, 25, 22]), h=1.9, z=1.2, bevel=3.0, col=cloak, facet=cloth)
	b.add(g.oval(60, 214, 14, 12.5), h=1.9, z=1.8, col=skin, facet=(0.5, 0, 3, 0.8))
	for dx in (-6, 0, 6):
		b.cut(g.line([(60 + dx, 209), (60 + dx, 221)], 1.6), 0.3)
	# The staff and the arm that holds it.
	if pose == "raised":
		hand, top, butt, tip = (212, 42), (212, 30), (212, 156), (212, 20)
		elbow = (208, 84)
	elif pose == "forward":
		hand, top, butt, tip = (220, 150), (194, 100), (234, 210), (238, 222)
		elbow = (212, 128)
	else:
		hand, top, butt, tip = (204, 196), (204, 44), (204, gh - 3), (204, 30)
		elbow = (202, 158)
	b.add(g.line([top, butt], 8.5), h=1.1, z=1.5, bevel=1.1, col=HIDE, facet=(0.6, 89, 9, 0.8))
	b.add(g.line([(184, 116), elbow, hand], [27, 25, 22]), h=1.9, z=1.6, bevel=3.0, col=cloak, facet=cloth)
	b.add(g.oval(hand[0], hand[1], 14, 12.5), h=1.9, z=2.6, col=skin, facet=(0.5, 0, 3, 0.8))
	for dy in (-5, 0, 5):
		b.cut(g.line([(hand[0] - 9, hand[1] + dy), (hand[0] + 9, hand[1] + dy)], 1.6), 0.3)
	# The rune orb in its iron claw.
	b.add(g.oval(tip[0], tip[1], 15.5, 15.5), h=1.5, z=1.6, bevel=1.6, col=IRON, facet=(0.5, 40, 3, 0.7))
	b.add(g.oval(tip[0], tip[1], 11.5, 11.5), h=1.9, z=2.2, bevel=2.6, col=orb, gloss=0.6, facet=(0.5, 40, 2.5, 0.5))
	for a in (30, 150, 270):
		c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
		b.dab(g.line([(tip[0] + c * 15, tip[1] + s * 15), (tip[0] + c * 7, tip[1] + s * 7)], [5, 2.5]), IRON, h=0.7, bevel=0.5)
	b.cut(g.line([(tip[0] - 3, tip[1] - 6), (tip[0] - 3, tip[1] + 6)], 1.4), 0.2, col=CHALK, stain=0.8)
	b.cut(g.line([(tip[0] - 3, tip[1] - 5), (tip[0] + 4, tip[1] - 1), (tip[0] - 3, tip[1] + 2)], 1.4), 0.2, col=CHALK, stain=0.8)
	# Cloak clasps.
	for x in (84, 172):
		b.dab(g.oval(x, 110, 8.5, 8.5, n=20), GILT, h=0.8, bevel=0.8, gloss=0.3)
		b.cut(g.oval(x, 110, 3, 3, n=12), 0.3, bevel=0.3)
	# Head: a grey face under an iron helm with a nasal.
	b.add(g.oval(128, 84, 31, 32), h=2.4, z=1.9, bevel=5.0, col=skin, facet=(0.6, 20, 3, 0.9))
	for sx in (-1, 1):
		b.cut(g.oval(128 + sx * 14, 82, 9, 6.5, n=18), 0.6, col=SOOT, bevel=0.5)
		b.dab(g.oval(128 + sx * 14, 82.5, 5.2, 3.4, n=14), (0.86, 0.62, 0.24), h=0.3, bevel=0.4)
		b.dab(g.line([(128 + sx * 25, 72), (128 + sx * 6, 78)], [4, 5.5]), SOOT, h=0.55, bevel=0.5)
	b.dab(g.oval(128, 96, 7, 8.5, n=16), (0.44, 0.52, 0.46), h=1.0, bevel=1.6)
	b.add(g.pc([(95, 70), (95, 70), (95, 54), (104, 38), (118, 30), (128, 28.5), (138, 30), (152, 38), (161, 54), (161, 70), (161, 70)]),
			h=2.7, z=2.8, bevel=5.0, col=IRON, facet=(0.8, 85, 4, 0.8), gloss=0.15)
	b.add(g.box(94, 62, 162, 71), h=0.5, on=True, col=(0.22, 0.22, 0.24))
	for x in range(100, 162, 11):
		b.dab(g.oval(x, 66.5, 2, 2, n=10), STEEL, h=0.3, bevel=0.3)
	for sx in (-1, 1):                  # the guard round each eye
		ring = [(128 + sx * 14 + math.cos(math.radians(a)) * 11.5, 81 + math.sin(math.radians(a)) * 9.5) for a in range(0, 181, 20)]
		b.dab(g.line(ring, 3.6), (0.24, 0.24, 0.26), h=0.8, bevel=0.7)
		b.cut(g.line([(128 + sx * 6, 34), (128 + sx * 22, 60)], 1.8), 0.25, col=(0.2, 0.2, 0.22), stain=0.6)
	b.dab(g.line([(128, 66), (128, 92)], [8, 6]), (0.24, 0.24, 0.26), h=0.9, bevel=0.8)
	b.cut(g.line([(128, 32), (128, 60)], 1.8), 0.25, col=(0.2, 0.2, 0.22), stain=0.6)
	# The beard: full, with a frown in it, and two braids with gold beads.
	b.add(g.curve([(96, 100), (97, 128), (108, 176), (128, 190), (148, 176), (159, 128), (160, 100), (140, 96), (116, 96)]), h=1.7, on=True,
			col=beard, facet=(0.5, 90, 8, 1.0))
	for dx in (-22, -11, 0, 11, 22):
		b.cut(g.line([(128 + dx, 120), (128 + dx * 0.6, 182 - abs(dx) * 0.5)], 1.6), 0.35, col=None)
	for sx in (-1, 1):
		b.dab(g.line([(128 + sx * 3, 104), (128 + sx * 24, 110)], [8, 4]), (0.90, 0.88, 0.82), h=0.7, bevel=0.7)
	b.cut(g.line([(115, 116), (121, 111), (135, 111), (141, 116)], 3.2), 0.4, col=SOOT, stain=1.0)
	for x in (117.5, 139.5):
		b.dab(g.line([(x, 182), (x, 210)], [8.5, 7]), beard, h=0.9, bevel=1.0)
		for y in (190, 198, 206):
			b.cut(g.line([(x - 4, y - 2), (x + 4, y + 2)], 1.3), 0.25)
		b.dab(g.oval(x, 214, 5, 4.5, n=12), GILT, h=0.6, bevel=0.6, gloss=0.3)
	return b.bake()


def _throne():
	"""The burial ship's prow set on end behind him: strakes, two stem posts
	curling into dragon heads, faded shields along the gunwale."""
	g = G("mound_king_throne", 256, 320, 64.0, seed=103)
	b = g.b
	wood = (0.40, 0.27, 0.16)
	post = (0.34, 0.22, 0.13)
	# Strakes, clinker laid: each laps the next.
	edges = [50, 76, 102, 128, 154, 180, 206]
	for i in range(6):
		x0, x1 = edges[i], edges[i + 1]
		t0 = 62 + abs(x0 - 128) * 0.20
		t1 = 62 + abs(x1 - 128) * 0.20
		b.add(g.poly([(x0 - (8 if i == 0 else 1.5), 320), (x0 - (2 if i == 0 else 1.5), t0 + 8), (x1 + (2 if i == 5 else 1.5), t1 + 8),
				(x1 + (8 if i == 5 else 1.5), 320)]), h=1.0, z=0.25 * (i % 2), bevel=0.8, col=wood, facet=(0.9, 89, 10, 1.0))
		for y in range(96, 320, 44):
			b.dab(g.oval(x0 + 5, y + (i % 2) * 20, 1.8, 1.8, n=10), IRON, h=0.25, bevel=0.3)
	b.add(g.pc([(46, 80), (46, 80), (70, 64), (128, 58), (186, 64), (210, 80), (210, 80), (210, 92), (210, 92), (128, 72), (46, 92), (46, 92)]),
			h=1.4, z=0.5, bevel=1.4, col=post, facet=(0.8, 0, 8, 0.9))
	for side in (-1, 1):
		x = 128 + side * 96
		b.add(g.line([(x, 320), (x, 150), (x, 74), (x - side * 16, 36)], [24, 23, 21, 18]), h=2.0, z=0.9, bevel=3.0, col=post,
				facet=(0.8, 88, 8, 1.0))
		for y in range(100, 312, 26):       # a running knot down the post
			b.cut(g.line([(x - 7, y), (x, y + 9), (x + 7, y)], 2.2), 0.3, col=(0.20, 0.13, 0.08), stain=0.7)
			b.cut(g.line([(x - 7, y + 14), (x, y + 5), (x + 7, y + 14)], 2.2), 0.3, col=(0.20, 0.13, 0.08), stain=0.7)
		# The dragon's head, glaring in over the seat.
		hx, hy = x - side * 24, 26
		b.add(g.curve([(hx + side * 22, hy + 14), (hx + side * 20, hy - 10), (hx + side * 4, hy - 17), (hx - side * 16, hy - 12), (hx - side * 31, hy - 3),
				(hx - side * 33, hy + 6), (hx - side * 24, hy + 13), (hx - side * 6, hy + 15)]), h=2.3, z=1.4, bevel=4.0, col=(0.44, 0.30, 0.18),
				facet=(0.7, 10 * side, 5, 1.0))
		b.cut(g.line([(hx - side * 32, hy + 7), (hx - side * 20, hy + 9), (hx - side * 8, hy + 6)], 2.2), 0.45, col=SOOT, stain=1.0)
		for t in (0.25, 0.55, 0.85):
			tx = hx - side * (30 - 20 * t)
			b.dab(g.poly([(tx - 2, hy + 8), (tx, hy + 13), (tx + 2, hy + 8)]), CHALK, h=0.3, bevel=0.3)
		b.cut(g.oval(hx - side * 3, hy - 5, 6, 5, n=16), 0.5, col=SOOT, bevel=0.5)
		b.dab(g.oval(hx - side * 3, hy - 5, 3.6, 3.2, n=12), GILT, h=0.3, bevel=0.4, gloss=0.3)
		b.dab(g.line([(hx + side * 6, hy - 14), (hx - side * 12, hy - 9)], [3, 4.5]), (0.26, 0.17, 0.10), h=0.6, bevel=0.5)
		b.cut(g.oval(hx - side * 28, hy, 1.8, 1.5, n=10), 0.3)
		for k in range(3):                  # a mane of carved locks down the neck
			b.cut(g.line([(hx + side * (10 + k * 4), hy - 8 + k * 9), (hx + side * (20 + k), hy - 2 + k * 10)], 2.0), 0.35, col=(0.2, 0.13, 0.08), stain=0.7)
		# A shield on the gunwale, its paint mostly gone.
		cx, cy = g.at(x - side * 4, 220)
		_round_shield(b, cx, cy, 26 * g.k, (0.46, 0.30, 0.24) if side < 0 else (0.30, 0.37, 0.44), (0.66, 0.62, 0.52), turn=20.0 * side, z=2.6)
	# The seat, and the moss of long years.
	b.add(g.pc([(54, 230), (54, 230), (52, 242), (54, 254), (54, 254), (202, 254), (202, 254), (204, 242), (202, 230), (202, 230)]),
			h=1.6, z=2.2, bevel=1.6, col=(0.31, 0.20, 0.12), facet=(0.9, 2, 9, 1.0))
	for cx, cy, rx, ry in ((92, 300, 28, 12), (176, 118, 15, 9), (70, 160, 10, 15), (150, 290, 14, 8), (120, 96, 12, 6)):
		b.dab(g.oval(cx, cy, rx, ry, n=20), MOSS, soft=1.6)
	return b.bake()


def _crown(n):
	"""His crown, on a board of its own: a crack for each hit, and at the
	third a point broken clean off."""
	g = G("mound_king_crown_%d" % n, 128, 64, 22.5, seed=105)
	b = g.b
	for i in range(5):
		x = 22.0 + i * 21.0
		if n >= 3 and i == 3:
			b.add(g.poly([(x - 9.5, 40), (x - 8, 30), (x - 3, 34), (x + 2, 27), (x + 6, 33), (x + 9.5, 40)]), h=1.3, bevel=1.2, col=GILT, gloss=0.3,
					facet=(0.4, 80, 3, 0.6))
			continue
		b.add(g.poly([(x - 9.5, 40), (x - 2, 11), (x + 2, 11), (x + 9.5, 40)]), h=1.3, bevel=1.2, col=GILT, gloss=0.3, facet=(0.4, 80, 3, 0.6))
		b.add(g.oval(x, 8.5, 4.6, 4.6, n=18), h=1.1, z=0.3, bevel=1.0, col=GILT, gloss=0.4)
	b.add(g.pc([(13, 36), (13, 36), (12, 49), (13, 62.5), (13, 62.5), (115, 62.5), (115, 62.5), (116, 49), (115, 36), (115, 36)]), h=1.6, z=0.4,
			bevel=1.3, col=GILT, gloss=0.3, facet=(0.4, 0, 4, 0.6))
	for y in (40, 58.5):
		b.cut(g.line([(15, y), (113, y)], 1.6), 0.22, col=BRONZE, stain=0.8)
	for i, col in enumerate(((0.52, 0.16, 0.15), (0.20, 0.38, 0.27), (0.24, 0.27, 0.52))):
		b.dab(g.oval(36 + i * 28, 49, 6.2, 5.6, n=18), col, h=0.8, bevel=0.9, gloss=0.7)
	for i in range(4):
		b.dab(g.oval(22 + i * 28, 49, 1.8, 1.8, n=10), CHALK, h=0.3, bevel=0.3)
	for c in range(min(n, 3)):
		x = (30.0, 84.0, 58.0)[c]
		b.cut(g.line([(x, 16 + c * 4), (x + 6, 34), (x - 3, 48), (x + 4, 62)], [3.2, 4.4, 4.0, 3.0]), 0.9, col=SOOT, stain=1.0)
	return b.bake()


# -------------------------------------------------------------- wind-eagle

EAGLE_DARK = {"plume": (0.16, 0.17, 0.25), "wing": (0.12, 0.13, 0.20), "sheen": (0.29, 0.32, 0.46), "ruff": (0.34, 0.34, 0.47),
		"head": (0.21, 0.22, 0.31), "eye": (0.66, 0.44, 0.82), "beak": (0.56, 0.53, 0.47), "brow": (0.07, 0.07, 0.10)}
EAGLE_GOLD = {"plume": (0.55, 0.37, 0.18), "wing": (0.44, 0.28, 0.14), "sheen": (0.76, 0.57, 0.29), "ruff": (0.86, 0.78, 0.60),
		"head": (0.90, 0.85, 0.72), "eye": (0.90, 0.66, 0.22), "beak": (0.86, 0.68, 0.24), "brow": (0.62, 0.52, 0.36)}
# Wing tips on the picture's left (mirrored for the right), fanned from the shoulder.
TIPS_OUT = [(8, 98), (12, 130), (28, 158), (52, 180), (80, 194), (104, 200)]
TIPS_RAISED = [(20, 88), (22, 54), (40, 26), (68, 10), (98, 8)]
TIPS_FORWARD = [(12, 148), (18, 188), (38, 222), (66, 240), (96, 246)]


def _mix(a, c, t):
	return tuple(a[i] + (c[i] - a[i]) * t for i in range(3))


def _feather(g, a, t, w, col, sheen, z, h=1.0):
	"""One flight feather from `a` out to its tip `t`, a quill cut down it."""
	b = g.b
	b.add(g.line([a, _lerp(a, t, 0.62), t], [w * 0.5, w, w * 0.62]), h=h, z=z, bevel=1.3, col=col)
	b.cut(g.line([_lerp(a, t, 0.3), _lerp(a, t, 0.96)], 2.2), 0.3, col=sheen, stain=0.9)
	for f in (0.55, 0.7, 0.85):          # a few barbs off the quill
		m = _lerp(a, t, f)
		dx, dy = t[0] - a[0], t[1] - a[1]
		ln = math.hypot(dx, dy)
		nx, ny = -dy / ln, dx / ln
		ux, uy = dx / ln, dy / ln
		for sgn in (-1, 1):
			b.cut(g.line([m, (m[0] + (nx * sgn * 0.34 - ux * 0.25) * w, m[1] + (ny * sgn * 0.34 - uy * 0.25) * w)], 1.2), 0.15, col=None)


def _fan(g, side, tips, c):
	"""A wing held open: flight feathers fanned from the shoulder, two rows
	of coverts over their roots. `side`: -1 the picture's left, +1 its right."""
	b = g.b
	sh = (160 + side * 38, 112)
	all_tips = []
	for i, t in enumerate(tips):
		t = (320.0 - t[0], t[1]) if side > 0 else t
		if i > 0:
			all_tips.append(_lerp(sh, _lerp(all_tips[-1], t, 0.5), 0.94))
		all_tips.append(t)
	for i, t in enumerate(all_tips):
		_feather(g, sh, t, 25.0, c["wing"] if i % 2 == 0 else _mix(c["wing"], c["sheen"], 0.22), c["sheen"], 0.06 * i)
	for row, (reach, w, tone) in enumerate(((0.58, 22.0, 0.0), (0.36, 20.0, 0.28))):
		for i, t in enumerate(all_tips):
			if (i + row) % 2:
				continue
			tip = _lerp(sh, t, reach)
			b.add(g.line([sh, _lerp(sh, tip, 0.6), tip], [w * 0.6, w, w * 0.7]), h=0.9, z=0.9 + row * 0.45 + 0.03 * i, bevel=1.4,
					col=_mix(c["plume"], c["sheen"], tone))
			b.cut(g.line([_lerp(sh, tip, 0.45), _lerp(sh, tip, 0.95)], 1.8), 0.22, col=c["sheen"], stain=0.7)
	b.add(g.oval(sh[0], sh[1], 21, 19), h=1.4, z=1.7, bevel=3.4, col=c["plume"], facet=(0.6, 60 * side, 2.5, 0.9))


def _folded(g, side, c):
	"""A wing folded down his side."""
	b = g.b
	cx = 160.0 + side * 50.0
	b.add(g.curve([(cx - side * 18, 104), (cx + side * 12, 100), (cx + side * 25, 130), (cx + side * 24, 180), (cx + side * 10, 222),
			(cx + side * 6, 240), (cx - side * 4, 222), (cx - side * 20, 176), (cx - side * 24, 130)]), h=1.6, z=0.3, bevel=3.6, col=c["wing"],
			facet=(0.7, 88, 9, 1.0))
	for k, (x0, x1) in enumerate(((14, 6), (4, 2), (-8, -3))):
		b.cut(g.line([(cx + side * x0, 150), (cx + side * x1, 226 - k * 8)], 2.2), 0.3, col=c["sheen"], stain=0.9)
	for y in (122, 138):
		for k in (-1, 0, 1):
			x = cx + k * 13 + (6 if y == 138 else 0)
			b.cut(g.line([(x - 6, y), (x, y + 8), (x + 6, y)], 1.8), 0.25, col=c["sheen"], stain=0.6)


def _eagle(pose, gold):
	"""Hraesvelgr on his feet, wings by pose: dark while the corruption holds
	him, gold-brown once he is freed (grid 320 x 256)."""
	c = EAGLE_GOLD if gold else EAGLE_DARK
	g = G("wind_eagle_%s_%s" % ("gold" if gold else "dark", pose), 320, 256, 80.0, seed=111 + (1 if gold else 0))
	b = g.b
	claw = (0.16, 0.14, 0.13)
	# Wings, behind everything.
	for side in (-1, 1):
		tips = []
		if pose == "out_l":
			tips = TIPS_OUT if side < 0 else []
		elif pose == "out_r":
			tips = TIPS_OUT if side > 0 else []
		elif pose == "spread":
			tips = TIPS_OUT
		elif pose == "raised":
			tips = TIPS_RAISED
		elif pose == "forward":
			tips = TIPS_FORWARD
		if tips:
			_fan(g, side, tips, c)
		else:
			_folded(g, side, c)
	# Feathered legs and talons.
	for side in (-1, 1):
		lx = 160.0 + side * 19.0
		for toe in (-13.0, 0.0, 13.0):
			b.add(g.line([(lx, 234), (lx + toe * 0.6, 243), (lx + toe, 250)], [7.5, 6.5, 4.5]), h=1.1, z=1.6, bevel=1.0, col=c["beak"])
			b.dab(g.line([(lx + toe * 0.9, 248.5), (lx + toe * 1.08, 252.5)], [3.6, 1.6]), claw, h=0.3, bevel=0.4)
		b.add(g.oval(lx, 214, 17, 25), h=2.0, z=1.2, bevel=4.6, col=c["plume"], facet=(0.6, 85, 3, 1.0))
		for y in (206, 220):
			b.cut(g.line([(lx - 9, y), (lx, y + 9), (lx + 9, y)], 1.8), 0.25, col=c["sheen"], stain=0.5)
	# Body and the ruffled chest.
	b.add(g.oval(160, 152, 47, 70), h=2.8, z=1.4, bevel=9.0, col=c["plume"], facet=(0.8, 85, 4, 1.0))
	b.add(g.oval(160, 146, 33, 50), h=0.7, on=True, col=c["ruff"], facet=(0.6, 85, 3, 0.9))
	for row in range(5):
		y = 108.0 + row * 17.0
		for k in range(-3, 4):
			x = 160.0 + k * 13.0 + (6.5 if row % 2 else 0.0)
			if ((x - 160.0) / 30.0) ** 2 + ((y + 4 - 146.0) / 46.0) ** 2 > 1.0:
				continue
			b.cut(g.line([(x - 6, y), (x, y + 8), (x + 6, y)], 2.0), 0.3, col=_mix(c["ruff"], c["brow"], 0.55), stain=0.8)
	# A collar of points, like a vain bird's.
	for k in range(-3, 4):
		b.add(g.line([(160 + k * 8, 90), (160 + k * 13.5, 116)], [13, 6]), h=1.0, z=3.0 + 0.1 * abs(k), bevel=2.2, col=c["head"], gloss=0.05)
	# Crest and head.
	for x0, x1 in ((-12.0, -25.0), (0.0, -2.0), (12.0, 23.0)):
		b.add(g.line([(160 + x0, 48), (160 + x1, 17)], [12, 5.5]), h=1.0, z=2.0, bevel=2.2, col=c["head"], gloss=0.05)
	b.add(g.oval(160, 68, 31, 29), h=2.7, z=3.0, bevel=7.0, col=c["head"], facet=(0.6, 70, 3, 0.9))
	for k in (-1, 0, 1):
		b.cut(g.line([(160 + k * 11 - 5, 44), (160 + k * 11, 51), (160 + k * 11 + 5, 44)], 1.6), 0.22, col=None)
	# Eyes under a heavy brow (level, and with pupils, once he is freed).
	for side in (-1, 1):
		ex = 160 + side * 14
		b.cut(g.oval(ex, 66, 9.5, 8.5, n=18), 0.6, col=c["brow"], bevel=0.6)
		b.dab(g.oval(ex, 66.5, 6.6, 5.6, n=16), c["eye"], h=0.4, bevel=0.6, gloss=0.4)
		if gold:
			b.dab(g.oval(ex, 66.5, 2.8, 3.2, n=12), SOOT)
			b.dab(g.line([(160 + side * 26, 57), (160 + side * 5, 57.5)], [4, 5]), c["brow"], h=0.5, bevel=0.5)
		else:
			lift = 3.0 if pose in ("raised", "forward") else 0.0
			b.dab(g.line([(160 + side * 27, 53 - lift), (160 + side * 5, 61.5)], [5, 7]), c["brow"], h=0.8, bevel=0.7)
	# The hooked beak, open when his attack fires.
	dark_beak = _mix(c["beak"], SOOT, 0.35)
	if pose == "forward":
		b.add(g.oval(160, 101, 9.5, 13.5), h=0.8, z=3.2, col=(0.42, 0.14, 0.13))
		b.add(g.curve([(152, 108), (160, 106), (168, 108), (165, 117), (160, 120), (155, 117)]), h=1.2, z=3.6, bevel=1.4, col=dark_beak, gloss=0.2)
	b.add(g.curve([(148, 70), (160, 65), (172, 70), (172, 84), (167, 95), (161, 104), (157, 97), (149, 86)]), h=2.4, z=4.2, bevel=4.0,
			col=c["beak"], gloss=0.3, facet=(0.5, 85, 4, 0.7))
	b.dab(g.curve([(155, 93), (166, 93), (161.5, 103.5), (158.5, 100)]), dark_beak, h=0.2, bevel=0.3)
	for side in (-1, 1):
		b.cut(g.oval(160 + side * 4.5, 76, 1.7, 2.3, n=10), 0.3)
	return b.bake()


def _eagle_tail(n):
	"""The tail board under him: `n` feathers hanging from its top edge (the
	outer ones go first)."""
	c = EAGLE_DARK
	g = G("wind_eagle_tail_%d" % n, 128, 96, 30.0, seed=115)
	b = g.b
	root = (64, 6)
	tips = [(64, 88), (28, 80), (100, 80)]
	order = [i for i in (1, 2, 0) if i < n]       # the middle one lies over the others
	for z, i in enumerate(order):
		t = tips[i]
		b.add(g.line([root, _lerp(root, t, 0.6), t], [11, 21, 15]), h=1.1, z=0.25 * z, bevel=1.4, col=c["plume"])
		b.cut(g.line([_lerp(root, t, 0.12), _lerp(root, t, 0.92)], 2.4), 0.3, col=c["sheen"], stain=0.9)
		dx, dy = t[0] - root[0], t[1] - root[1]
		ln = math.hypot(dx, dy)
		for f in (0.35, 0.5, 0.65):
			m = _lerp(root, t, f)
			for sgn in (-1, 1):
				b.cut(g.line([m, (m[0] + (-dy / ln * sgn * 7 - dx / ln * 5), m[1] + (dx / ln * sgn * 7 - dy / ln * 5))], 1.3), 0.15, col=None)
		b.dab(g.oval(t[0] - dx / ln * 6, t[1] - dy / ln * 6, 6.5, 5.5, n=16), c["ruff"], h=0.2, bevel=0.4)
	return b.bake()


# ------------------------------------------------------------ forge-master

def _smith(pose, warm):
	"""The Forge-Master behind his anvil (grid 256 x 288): a great dwarf with
	a sledge, cold and dark while the mask holds him, warm once freed. `pose`
	moves the hammer: at rest on the anvil, raised, or struck down."""
	g = G("forge_master_%s_%s" % ("warm" if warm else "dark", pose), 256, 288, 67.5, seed=121)
	b = g.b
	skin = (0.74, 0.52, 0.40) if warm else (0.45, 0.40, 0.41)
	shade = _mix(skin, SOOT, 0.25)
	beard = (0.66, 0.33, 0.15) if warm else (0.26, 0.23, 0.24)
	braid = _mix(beard, CHALK, 0.2)
	apron = (0.46, 0.29, 0.16) if warm else (0.23, 0.20, 0.21)
	shirt = (0.50, 0.19, 0.15) if warm else (0.27, 0.17, 0.18)
	hose = (0.19, 0.17, 0.17)
	boot = (0.25, 0.17, 0.11)
	cloth = (0.9, 90, 7, 1.0)
	fist_l, fist_r, head_at, butt = (62, 214), (188, 214), (56, 232), (214, 202)
	if pose == "raised":
		fist_l, fist_r, head_at, butt = (96, 36), (168, 46), (48, 30), (206, 52)
	elif pose == "struck":
		fist_l, fist_r, head_at, butt = (112, 212), (150, 200), (78, 240), (196, 172)
	# Legs, boots, body, apron.
	for side in (-1, 1):
		cx = 128 + side * 34
		b.add(g.box(cx - 21, 232, cx + 21, 278), h=1.8, z=0.3, bevel=3.2, col=hose, facet=cloth)
		foot = [(cx - 24, 288), (cx - 24, 288), (cx - 26 + side * 5, 276), (cx - 14 + side * 5, 267), (cx + 14 + side * 5, 267), (cx + 26 + side * 5, 276),
				(cx + 24 + side * 8, 288), (cx + 24 + side * 8, 288)]
		b.add(g.pc(foot), h=2.0, z=0.9, bevel=2.8, col=boot, facet=(0.7, 10 * side, 4, 0.9))
	b.add(g.oval(128, 178, 76, 64), h=2.6, z=0.6, bevel=9.0, col=shirt, facet=cloth)
	b.add(g.pc([(86, 148), (86, 148), (72, 206), (66, 262), (66, 262), (190, 262), (190, 262), (184, 206), (170, 148), (170, 148)]),
			h=1.0, z=2.6, bevel=1.4, col=apron, facet=(0.8, 88, 6, 0.9))
	for x in range(72, 188, 9):
		b.cut(g.line([(x, 251), (x + 4, 253)], 1.6), 0.2, col=_mix(apron, CHALK, 0.4), stain=0.9)
	for x0, x1 in ((96, 92), (160, 164)):                  # burn scars
		b.cut(g.line([(x0, 232), (x1, 244)], 2.0), 0.25, col=SOOT, stain=0.8)
	b.add(g.box(64, 211, 192, 227), h=0.5, on=True, col=LEATHER)
	b.dab(g.box(114, 207, 142, 231), GILT, h=0.7, bevel=0.5, gloss=0.3)
	b.cut(g.box(121, 213, 135, 225), 0.4, col=LEATHER)
	# Head: ears, face, an iron cap.
	cx, cy = 128, 104
	for side in (-1, 1):
		b.add(g.oval(cx + side * 38, cy + 2, 9, 12), h=1.5, z=2.6, col=shade)
	b.add(g.oval(cx, cy, 38, 38), h=2.7, z=3.0, bevel=7.0, col=skin, facet=(0.6, 20, 3, 0.9))
	for side in (-1, 1):
		b.cut(g.oval(cx + side * 17, cy - 7, 9, 6.5, n=18), 0.45, col=shade, bevel=0.6)
		b.dab(g.oval(cx + side * 17, cy - 7, 6.6, 4.6, n=16), (0.90, 0.86, 0.76), h=0.3, bevel=0.5)
		b.dab(g.oval(cx + side * 16, cy - 7, 3.0, 3.4, n=12), SOOT)
		brow = [(cx + side * 31, cy - 15), (cx + side * 7, cy - 16)] if warm else [(cx + side * 31, cy - 18), (cx + side * 7, cy - 11)]
		b.dab(g.line(brow, [6, 9]), beard, h=1.0, bevel=0.9)
	b.dab(g.oval(cx, cy + 5, 9.5, 11.5, n=18), _mix(skin, (0.8, 0.4, 0.35), 0.3), h=1.3, bevel=2.2)
	# The beard: a full base and three plaits bound in gold.
	b.add(g.curve([(cx - 39, cy + 12), (cx - 40, cy + 34), (cx - 24, cy + 52), (cx, cy + 56), (cx + 24, cy + 52), (cx + 40, cy + 34), (cx + 39, cy + 12),
			(cx + 14, cy + 16), (cx - 14, cy + 16)]), h=1.7, z=4.0, bevel=3.4, col=beard, facet=(0.5, 90, 7, 1.0))
	for k0, k1, w in ((-24.0, 74.0, 20.0), (24.0, 74.0, 20.0), (0.0, 92.0, 26.0)):
		a = (cx + k0 * 0.8, cy + 40)
		t = (cx + k0, cy + k1)
		b.add(g.line([a, t], [w + 3, w - 5]), h=1.5, z=4.3 + (0.3 if k0 == 0 else 0.0), bevel=2.4, col=beard, facet=(0.5, 90, 5, 0.8), gloss=0.03)
		for i in range(int((k1 - 46) / 9)):
			y = cy + 46 + i * 9
			sgn = 1 if i % 2 else -1
			b.cut(g.line([(cx + k0 - sgn * w * 0.4, y), (cx + k0 + sgn * w * 0.4, y + 7)], 2.0), 0.35, col=shade, stain=0.5)
		b.dab(g.line([(cx + k0 - w * 0.36, cy + k1 - 12), (cx + k0 + w * 0.36, cy + k1 - 12)], 6.5), GILT, h=0.6, bevel=0.6, gloss=0.3)
	dip = -2.0 if warm else 3.0            # freed, the frown is gone
	b.cut(g.line([(cx - 10, cy + 22 + dip), (cx - 5, cy + 22), (cx + 5, cy + 22), (cx + 10, cy + 22 + dip)], 3.4), 0.45, col=SOOT, stain=1.0)
	for side in (-1, 1):
		b.dab(g.line([(cx + side * 2, cy + 13), (cx + side * 16, cy + 15), (cx + side * 29, cy + 22)], [9, 10, 4]), braid, h=1.0, bevel=1.1)
	b.add(g.pc([(cx - 39, cy - 20), (cx - 39, cy - 20), (cx - 37, cy - 34), (cx - 24, cy - 45), (cx, cy - 49), (cx + 24, cy - 45), (cx + 37, cy - 34),
			(cx + 39, cy - 20), (cx + 39, cy - 20)]), h=2.5, z=3.8, bevel=4.6, col=IRON, facet=(0.9, 30, 1.6, 0.8), gloss=0.15)
	b.add(g.box(cx - 40, cy - 29, cx + 40, cy - 19), h=0.5, on=True, col=(0.21, 0.21, 0.23))
	for x in range(cx - 34, cx + 35, 11):
		b.dab(g.oval(x, cy - 24, 2, 2, n=10), STEEL, h=0.3, bevel=0.3)
	# The sledge, over his body, and the arms that hold it.
	dx, dy = butt[0] - head_at[0], butt[1] - head_at[1]
	ln = math.hypot(dx, dy)
	ax, ay = dx / ln, dy / ln            # along the shaft
	px, py = -ay, ax                     # across it
	b.add(g.line([head_at, butt], 10.5), h=1.3, z=5.0, bevel=1.4, col=HIDE, facet=(0.6, 0, 8, 0.8))
	corners = [(head_at[0] + px * sp * 23 + ax * sa * 17, head_at[1] + py * sp * 23 + ay * sa * 17) for sp, sa in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
	b.add(g.poly(corners), h=2.4, z=5.2, bevel=1.8, col=(0.25, 0.25, 0.28), facet=(1.0, 20, 1.5, 0.8), gloss=0.15)
	for sp in (-1, 1):
		b.cut(g.line([(head_at[0] + px * sp * 17 - ax * 15, head_at[1] + py * sp * 17 - ay * 15),
				(head_at[0] + px * sp * 17 + ax * 15, head_at[1] + py * sp * 17 + ay * 15)], 1.8), 0.25, col=STEEL, stain=0.6)
	b.dab(g.line([(head_at[0] - px * 9, head_at[1] - py * 9), (head_at[0] + px * 9, head_at[1] + py * 9)], 5), GILT, h=0.4, bevel=0.5, gloss=0.3)
	for side in (-1, 1):
		sh = (128 + side * 64, 150)
		fist = fist_l if side < 0 else fist_r
		elbow = ((sh[0] + fist[0]) / 2.0 + side * 24.0, (sh[1] + fist[1]) / 2.0 + 6.0)
		b.add(g.line([sh, elbow], [34, 30]), h=2.0, z=3.6, bevel=4.0, col=skin, facet=(0.7, 80, 3, 0.9))
		b.add(g.oval(sh[0], sh[1], 26, 24), h=1.9, z=4.0, bevel=5.0, col=_mix(shirt, CHALK, 0.06), facet=cloth)
		b.add(g.line([elbow, fist], [30, 26]), h=2.0, z=4.2, bevel=4.0, col=skin, facet=(0.7, 80, 3, 0.9))
		b.add(g.line([_lerp(elbow, fist, 0.42), _lerp(elbow, fist, 0.74)], [29, 27]), h=0.5, on=True, col=LEATHER)
		for f in (0.5, 0.66):
			m = _lerp(elbow, fist, f)
			b.dab(g.oval(m[0], m[1], 2.4, 2.4, n=10), BRONZE, h=0.35, bevel=0.35)
		b.add(g.oval(fist[0], fist[1], 17.5, 15.5), h=2.0, z=6.4, bevel=3.4, col=_mix(skin, CHALK, 0.05), facet=(0.5, 0, 3, 0.8))
		for f in range(3):
			b.cut(g.line([(fist[0] - 8 + f * 8, fist[1] - 8), (fist[0] - 8 + f * 8, fist[1] + 6)], 2.0), 0.35)
	return b.bake()


def _smith_mask(n):
	"""The dark iron mask over his face, `n` of its three plates left (the
	jaw goes first, then one side)."""
	g = G("forge_master_mask_%d" % n, 96, 96, 25.3, seed=123)
	b = g.b
	plate = (0.18, 0.18, 0.21)
	edge = (0.34, 0.34, 0.39)
	hammered = (0.9, 30, 1.5, 0.9)
	if n >= 3:
		b.add(g.pc([(12, 58), (12, 58), (16, 76), (28, 89), (28, 89), (68, 89), (68, 89), (80, 76), (84, 58), (84, 58)]), h=1.5, bevel=1.6,
				col=_mix(plate, CHALK, 0.05), facet=hammered, gloss=0.15)
		for k in range(5):
			b.cut(g.line([(30 + k * 9, 68), (30 + k * 9, 83)], 3.2), 0.6, col=SOOT, stain=1.0)
		for x in (17, 79):
			b.dab(g.oval(x, 63, 2.2, 2.2, n=10), edge, h=0.35, bevel=0.35)
	for side in ((-1, 1) if n >= 2 else (1,)):
		cx = 48 + side * 19
		b.add(g.curve([(48 + side * 1, 26), (48 + side * 22, 22), (48 + side * 39, 34), (48 + side * 41, 52), (48 + side * 32, 68),
				(48 + side * 14, 73), (48 + side * 1, 66)]), h=1.7, z=0.2, bevel=2.0, col=plate, facet=hammered, gloss=0.15)
		b.dab(g.line([(48 + side * 4, 33), (48 + side * 36, 25)], [7, 5]), edge, h=0.9, bevel=0.8)
		b.cut(g.oval(cx - side * 2, 43, 9.5, 5, n=18), 0.9, col=SOOT, bevel=0.6)
		b.dab(g.oval(cx - side * 3, 43, 4, 3, n=12), EMBER, h=0.2, bevel=0.3)
		for rx, ry in ((33, 8), (24, 19), (8, 16)):
			b.dab(g.oval(48 + side * rx, 48 + ry, 2.2, 2.2, n=10), edge, h=0.35, bevel=0.35)
	if n >= 2:
		b.add(g.line([(48, 27), (48, 66)], [9, 11]), h=1.0, z=1.4, bevel=1.2, col=_mix(edge, SOOT, 0.3), gloss=0.1)
	return b.bake()


# ------------------------------------------------------- the prank presents

def _prank_lad(pose):
	"""A Yule Lad on the heap (grid 128 x 128): peeking over a box, holding a
	present up to throw, or hands to his cheeks in dismay."""
	from figures import _lad_head, FIR, HOLLY, GILT as RIBBON
	g = G("prank_lad_" + pose, 128, 128, 47.5, seed=131)
	b = g.b
	cloth = (0.9, 90, 6, 1.0)
	top = {"peek": 40.0, "throw": 32.0, "dismay": 24.0}[pose]

	def head():
		cx, cy = g.at(64, 62 + top)
		_lad_head(b, cx, cy, 24 * g.k, g.at(64, 1 + top)[1], z=2.4, dismay=pose == "dismay")

	def tunic():
		b.add(g.pc([(38, 104), (38, 104), (33, 116), (32, 128), (32, 128), (96, 128), (96, 128), (95, 116), (90, 104), (90, 104)]), h=2.0,
				bevel=3.6, col=FIR, facet=cloth)

	if pose == "throw":
		tunic()
		for sx in (-1, 1):
			b.add(g.line([(64 + sx * 22, 110), (64 + sx * 30, 80), (64 + sx * 34, 48)], [13, 12, 11]), h=1.7, z=0.6, bevel=2.2, col=FIR, facet=cloth)
		b.add(g.pc([(34, 7), (34, 7), (33, 23), (34, 40), (34, 40), (94, 40), (94, 40), (95, 23), (94, 7), (94, 7)]), h=1.8, z=1.2, bevel=1.4,
				col=HOLLY, facet=(0.7, 2, 6, 0.8))
		b.add(g.box(59, 7, 69, 40), h=0.4, on=True, col=RIBBON)
		b.add(g.box(34, 19, 94, 27), h=0.4, on=True, col=RIBBON)
		b.dab(g.oval(64, 23, 5, 4.5, n=14), RIBBON, h=0.7, bevel=0.7)
		for sx in (-1, 1):
			b.add(g.oval(64 + sx * 34, 42, 8.5, 8.5), h=1.8, z=2.6, col=SKIN, facet=(0.5, 0, 3, 0.7))
			for dy in (-3, 1):
				b.cut(g.line([(64 + sx * 28, 42 + dy), (64 + sx * 36, 42 + dy)], 1.4), 0.3)
		head()
	elif pose == "dismay":
		tunic()
		for sx in (-1, 1):
			b.add(g.line([(64 + sx * 24, 124), (64 + sx * 34, 108), (64 + sx * 34, 94)], [13, 12, 11]), h=1.7, z=0.6, bevel=2.2, col=FIR, facet=cloth)
		head()
		for sx in (-1, 1):
			b.add(g.oval(64 + sx * 31, 91, 9, 10.5), h=1.9, z=5.2, col=SKIN, facet=(0.5, 90, 3, 0.7))
			for dx in (-3, 1):
				b.cut(g.line([(64 + sx * (31 + dx), 84), (64 + sx * (31 + dx), 92)], 1.4), 0.3)
	else:
		b.add(g.pc([(34, 114), (34, 114), (30, 128), (30, 128), (98, 128), (98, 128), (94, 114), (94, 114)]), h=1.8, bevel=3.0, col=FIR, facet=cloth)
		head()
		for sx in (-1, 1):
			b.add(g.oval(64 + sx * 38, 120, 9.5, 8), h=1.9, z=4.6, col=SKIN, facet=(0.5, 0, 3, 0.7))
			for dx in (-4, 0, 4):
				b.cut(g.line([(64 + sx * 38 + dx, 116), (64 + sx * 38 + dx, 125)], 1.4), 0.3)
	return b.bake()


# ------------------------------------------------------ the forest's animals

DEER = (0.52, 0.37, 0.24)
DEER_DARK = (0.34, 0.24, 0.16)
CREAM = (0.86, 0.81, 0.70)
ANTLER = (0.74, 0.65, 0.48)
FOX = (0.74, 0.40, 0.17)
FOX_DARK = (0.24, 0.17, 0.13)
OWL = (0.50, 0.40, 0.31)
OWL_DARK = (0.35, 0.27, 0.21)


def _reindeer(grazing):
	"""A reindeer side on, looking to the picture's left: standing with its
	head up (grid 128 x 152) or grazing (128 x 136). Red nose, red collar and
	a bell, because it is that kind of village."""
	from figures import HOLLY, GILT as BELL
	gh = 136 if grazing else 152
	g = G("yule_reindeer_" + ("grazing" if grazing else "standing"), 128, gh, 40.0, seed=141 + int(grazing))
	b = g.b
	gy = -2.0 if grazing else 14.0
	ox = 8.0 if grazing else 0.0     # room for antlers that point forward

	def at(x, y):
		return (x + ox, y + gy)

	hair = (0.6, 10, 5, 1.0)
	for x in (52.0, 96.0):           # far legs
		b.add(g.line([at(x, 90), at(x + 2, 118), (x + 2 + ox, gh)], [9, 7.5, 8.5]), h=1.3, bevel=2.0, col=DEER_DARK, facet=(0.5, 88, 5, 0.8))
		b.dab(g.box(x - 4 + ox, gh - 7, x + 8 + ox, gh), SOOT, h=0.2, bevel=0.3)
	b.add(g.oval(*at(104, 72), 7, 6), h=1.4, z=0.4, col=CREAM)
	b.add(g.oval(*at(70, 82), 35, 18), h=2.6, z=0.6, bevel=6.5, col=DEER, facet=hair)
	b.dab(g.oval(*at(70, 94), 24, 6), CREAM, soft=0.5)
	for k in range(4):               # a dappled back
		b.dab(g.oval(*at(60 + k * 11, 71 + (k % 2) * 3), 2.6, 2.0, n=10), _mix(DEER, CREAM, 0.6))
	for x in (44.0, 88.0):           # near legs
		b.add(g.line([at(x, 88), at(x - 2, 112), (x - 1 + ox, gh)], [14, 8.5, 9.5]), h=1.6, z=1.6, bevel=2.4, col=DEER, facet=(0.5, 88, 5, 0.8))
		b.dab(g.box(x - 7 + ox, gh - 7, x + 5 + ox, gh), SOOT, h=0.2, bevel=0.3)
	if grazing:
		neck = [at(44, 78), at(26, 104)]
		head = at(21, 113)
		nose = (head[0] - 10, head[1] + 9)
		n0, n1 = at(28, 90), at(42, 98)
		lean = -0.3
	else:
		neck = [at(44, 80), at(31, 50)]
		head = at(25, 43)
		nose = (head[0] - 13, head[1] + 4)
		n0, n1 = at(30, 60), at(43, 66)
		lean = 0.0
	b.add(g.line(neck, [20, 15]), h=2.2, z=1.2, bevel=4.0, col=DEER, facet=hair)
	# Antlers, the far one darker.
	ux, uy = 0.18, -1.0
	ux, uy = ux * math.cos(lean) - uy * math.sin(lean), ux * math.sin(lean) + uy * math.cos(lean)
	ax, ay = uy, -ux
	for i in (1, 0):
		o = (head[0] + 5 + 7.0 * i, head[1] - 7 + 1.5 * i)
		col = ANTLER if i == 0 else _mix(ANTLER, SOOT, 0.25)

		def pt(u, a):
			return (o[0] + ux * u + ax * a, o[1] + uy * u + ay * a)

		z = 0.9 - 0.4 * i
		b.add(g.line([o, pt(18, -3), pt(34, 0)], [7, 6, 5]), h=1.2, z=z, bevel=1.6, col=col)
		b.add(g.line([pt(10, -1), pt(17, 11)], [5.5, 4.4]), h=1.1, z=z, bevel=1.4, col=col)
		b.add(g.line([pt(20, -2), pt(30, -12)], [5.5, 4.4]), h=1.1, z=z, bevel=1.4, col=col)
		b.add(g.line([pt(34, 0), pt(41, 7)], [5, 4.2]), h=1.1, z=z, bevel=1.4, col=col)
	b.add(g.line([(head[0] + 6, head[1] - 4), (head[0] + 16, head[1] - 9)], [7, 5]), h=1.3, z=1.8, bevel=1.6, col=DEER_DARK)
	b.add(g.oval(head[0], head[1], 12.5, 10), h=2.4, z=2.4, bevel=4.2, col=DEER, facet=(0.5, 20, 3, 0.9))
	b.add(g.oval(nose[0] + 3, nose[1] + 1, 8.5, 6.5), h=2.0, z=2.9, bevel=3.0, col=CREAM)
	b.add(g.oval(nose[0] - 3, nose[1] - 1, 4.6, 4.0), h=1.6, z=3.6, col=HOLLY, gloss=0.3)
	b.cut(g.oval(head[0] - 3, head[1] - 2, 2.6, 2.8, n=12), 0.4, col=SOOT, bevel=0.3)
	# A red collar and its bell.
	b.dab(g.line([n0, n1], 6.0), HOLLY, h=0.5, bevel=0.5)
	bell = (_lerp(n0, n1, 0.4)[0] - 2, _lerp(n0, n1, 0.4)[1] + 6)
	b.dab(g.oval(bell[0], bell[1], 4.0, 4.0, n=14), BELL, h=0.8, bevel=0.8, gloss=0.3)
	b.cut(g.line([(bell[0] - 2, bell[1] + 1), (bell[0] + 2, bell[1] + 1)], 1.0), 0.2, col=SOOT)
	return b.bake()


def _fox():
	"""A fox sitting side on, looking left, in a green scarf (grid 128 x 116)."""
	from figures import FIR
	g = G("yule_fox", 128, 116, 28.0, seed=143)
	b = g.b
	fur = (0.6, 80, 4, 1.0)
	b.add(g.line([(90, 104), (112, 90)], [20, 22]), h=2.0, bevel=4.6, col=FOX, facet=(0.6, 35, 5, 1.0))            # the brush
	b.add(g.oval(116, 86, 10.5, 9.5), h=2.0, z=0.3, bevel=3.6, col=CHALK)
	b.add(g.oval(86, 99, 18, 17), h=2.2, z=0.5, bevel=5.0, col=FOX, facet=fur)                                      # haunch
	b.add(g.oval(72, 80, 23, 32), h=2.6, z=0.9, bevel=6.5, col=FOX, facet=fur)
	b.dab(g.oval(60, 84, 11, 21), CHALK, soft=0.5)
	for x in (54.0, 64.0):
		b.add(g.line([(x, 84), (x - 1, 116)], [12, 10.5]), h=1.5, z=2.0 - x * 0.01, bevel=2.2, col=FOX)
		b.dab(g.box(x - 8, 101, x + 6, 116), FOX_DARK, soft=0.3)
	for x in (44.0, 64.0):                                                                                          # ears
		b.add(g.pc([(x, 11), (x, 11), (x + 8.5, 34), (x + 8.5, 34), (x - 8.5, 34), (x - 8.5, 34)]), h=1.5, z=1.6, bevel=1.8, col=FOX)
		b.dab(g.poly([(x, 16), (x + 4.5, 30), (x - 4.5, 30)]), FOX_DARK, h=0.0)
	b.add(g.oval(54, 42, 18.5, 14.5), h=2.5, z=2.6, bevel=5.0, col=FOX, facet=(0.5, 30, 3, 0.9))
	b.add(g.line([(46, 46), (30, 51)], [12, 8]), h=2.1, z=3.0, bevel=2.8, col=FOX)                                  # snout
	b.dab(g.line([(48, 51), (32, 54.5)], [7, 4.5]), CHALK)
	b.dab(g.oval(58, 51, 10, 6), CHALK, soft=0.4)
	b.add(g.oval(27, 50, 3.8, 3.4), h=1.5, z=3.6, col=SOOT, gloss=0.3)
	b.cut(g.oval(48, 39, 2.6, 2.8, n=12), 0.4, col=SOOT, bevel=0.3)
	b.add(g.line([(45, 58), (69, 58)], 8.0), h=1.2, z=3.4, bevel=1.4, col=FIR, facet=(0.5, 0, 5, 0.7))              # scarf
	b.add(g.line([(51, 60), (47, 76)], [6.5, 7.5]), h=1.1, z=3.5, bevel=1.2, col=FIR)
	for y in (70, 73):
		b.cut(g.line([(44.5, y), (50.5, y + 1)], 1.0), 0.15, col=CHALK, stain=0.9)
	return b.bake()


def _owl():
	"""A snowy-headed owl on a post (grid 128 x 212)."""
	g = G("yule_owl", 128, 212, 22.0, seed=145)
	b = g.b
	b.add(g.box(54, 104, 74, 212), h=1.4, bevel=1.8, col=DEER_DARK, facet=(0.7, 88, 9, 1.0))
	for y in (124.0, 150.0, 178.0):
		b.cut(g.line([(58, y), (62, y + 12)], 1.8), 0.25, col=OAK_DARK, stain=0.6)
	b.add(g.oval(64, 104, 17, 5.5), h=1.3, z=0.4, col=SNOW)
	for x in (44.0, 84.0):                                         # ear tufts
		b.add(g.pc([(x, 20), (x, 20), (x + 9.5, 42), (x + 9.5, 42), (x - 9.5, 42), (x - 9.5, 42)]), h=1.4, z=0.6, bevel=1.8, col=OWL)
	for x in (39.0, 89.0):                                         # wings
		b.add(g.oval(x, 74, 9, 25), h=1.8, z=0.8, bevel=3.2, col=OWL_DARK, facet=(0.6, 85, 5, 0.9))
	b.add(g.oval(64, 66, 27, 36), h=2.7, z=1.2, bevel=7.0, col=OWL, facet=(0.6, 85, 3, 1.0))
	b.dab(g.oval(64, 77, 17, 24), CREAM, soft=0.4)
	for row in range(4):
		for i in range(3 - (row % 2)):
			cx, cy = 54.0 + i * 10.0 + (row % 2) * 5.0, 66.0 + row * 8.5
			b.cut(g.line([(cx - 3, cy - 2.5), (cx, cy), (cx + 3, cy - 2.5)], 1.6), 0.25, col=OWL, stain=0.9)
	for x in (52.0, 76.0):
		b.cut(g.oval(x, 48, 12, 12, n=24), 0.5, col=CREAM, bevel=1.2)
		b.dab(g.oval(x, 48, 7, 7, n=20), (0.85, 0.68, 0.24), h=0.5, bevel=0.6, gloss=0.3)
		b.dab(g.oval(x, 48, 3.4, 3.4, n=12), SOOT)
	b.add(g.pc([(59, 52), (59, 52), (69, 52), (69, 52), (64, 64), (64, 64)]), h=1.2, z=3.4, bevel=1.4, col=EMBER, gloss=0.2)
	for x in (56.0, 72.0):
		b.add(g.oval(x, 100, 5.5, 3.6), h=1.2, z=2.8, col=EMBER)
		for d in (-2, 1.5):
			b.cut(g.line([(x + d, 98), (x + d, 102.5)], 0.9), 0.2)
	b.add(g.oval(64, 31, 14, 4.2), h=1.1, z=3.6, col=SNOW)            # snow on its head
	return b.bake()


def _each(fn, *lists):
	"""name -> a function baking it, for every combination."""
	out = {}
	def walk(args, rest):
		if not rest:
			out[tuple(args)] = (lambda a=tuple(args): fn(*a))
			return
		for v in rest[0]:
			walk(args + [v], rest[1:])
	walk([], list(lists))
	return out


BOARDS = {}
for (_pose, _up), _fn in _each(_king, ("idle", "raised", "forward"), (False, True)).items():
	BOARDS["mound_king_%s_%s" % ("standing" if _up else "seated", _pose)] = _fn
BOARDS["mound_king_throne"] = _throne
for (_n,), _fn in _each(_crown, (0, 1, 2, 3)).items():
	BOARDS["mound_king_crown_%d" % _n] = _fn
for (_pose, _gold), _fn in _each(_eagle, ("tucked", "out_l", "out_r", "spread", "raised", "forward"), (False, True)).items():
	BOARDS["wind_eagle_%s_%s" % ("gold" if _gold else "dark", _pose)] = _fn
for (_n,), _fn in _each(_eagle_tail, (1, 2, 3)).items():
	BOARDS["wind_eagle_tail_%d" % _n] = _fn
for (_pose, _warm), _fn in _each(_smith, ("rest", "raised", "struck"), (False, True)).items():
	BOARDS["forge_master_%s_%s" % ("warm" if _warm else "dark", _pose)] = _fn
for (_n,), _fn in _each(_smith_mask, (1, 2, 3)).items():
	BOARDS["forge_master_mask_%d" % _n] = _fn
for (_pose,), _fn in _each(_prank_lad, ("peek", "throw", "dismay")).items():
	BOARDS["prank_lad_" + _pose] = _fn
BOARDS["yule_reindeer_standing"] = lambda: _reindeer(False)
BOARDS["yule_reindeer_grazing"] = lambda: _reindeer(True)
BOARDS["yule_fox"] = _fox
BOARDS["yule_owl"] = _owl
