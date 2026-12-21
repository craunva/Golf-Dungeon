class_name ForestPlan
extends RefCounted
## The snowy pine forest round the holes of The Longest Night (bonus chapter,
## step 4, 2026-12-20): every hole stands out of doors in a clearing, a ridge
## of snow and pines round it, a lantern-lit path on to the next tee. Plain
## data like MoundPlan (ForestBuilder makes the mesh); ChapterLayout plans one
## entry a hole when `forest` is on.
##
## One entry a hole `k`, planned when hole k + 1 is placed (so it knows where
## the path goes; the last hole's is planned at once):
##   ground   every cell within REACH of hole k and the walk on to hole k + 1
##            that no earlier entry has, on hole k's side of the two (the far
##            side of hole k + 1 stays free: the hole after it is placed
##            there), plus the APRON round hole k + 1, where no hole can stand
##            anyway (ChapterLayout.HOLE_GAP).
##   ridge    ground more than FLAT cells from every green and walk, rising
##            to RIDGE (ForestBuilder) and falling back to the level at the
##            edge of the entry, so entries meet level. Pines stand on it.
##   spots    one or two cells beside hole k for what the villagers left.
##   village  -1 in the forest; in Holly Haven (ChapterLayout.village_from,
##            the back nine) how many holes into the village hole k is.
##   house    {cell, turn}: where the village entry's house stands, on the
##            foot of the ridge, its front turned (quarter turns) to the green.
##   houses   the boss's square (a PrankFight hole) has several instead:
##            [{cell, turn, kind}], kind an index into SQUARE_HOUSES. The
##            great tree behind its pile and the poles of the strings of
##            lights stand on this entry's ground: it stays level there, and
##            nothing else is put on them.
## Under hole k itself there is no ground (it would show in the cup and in
## pits), except its `fill` cells, which the green only half covers.
## No later hole may stand on an entry's ground (it would show in the cup and
## in pits; ChapterLayout.near_extra) and no later walk may cross its ridge or
## spots (blocked_extra). The ground under hole k + 1 is a separate lid, shown
## until that hole is built (ChapterStage._sync_lids).
##
## Entries go over the network as plain values (MoundPlan.to_plain), so cell
## sets are packed as flat lists of whole numbers (`rows`, `raised`).

## Cells of ground beyond the hole and the walk on.
const REACH := 10
## Cells round the next hole that this entry may take.
const APRON := 2
## Ground this near a green or a walk stays level.
const FLAT := 3
## How far (cells) a village house stands from anything played or walked on.
const HOUSE_AT := 5
## The buildings round the boss's square, [model, width, depth] with the front
## to the model's -Z, and where each stands as seen from the tee: degrees to
## the left of the line from the tee to the cup.
const SQUARE_HOUSES := [["yule_village_hall", 11.8, 6.0], ["yule_toy_workshop", 9.5, 5.2],
		["yule_cottage_a", 7.6, 6.7], ["yule_cottage_b", 8.0, 7.1]]
const SQUARE_BEARINGS := [38.0, -38.0, 105.0, -105.0]
## Houses on the square stand at least this far apart (cells).
const SQUARE_APART := 8
## Ground within this of the great tree's trunk is the tree's (m).
const TREE_KEEP := 4.5


static func plan(layout: ChapterLayout, k: int, seed_value: int) -> Dictionary:
	var h: HoleData = layout.hole(k)
	var cells: Array = layout.placements[k].cells
	var has_next := k + 1 < layout.placements.size()
	var next_cells: Array = layout.placements[k + 1].cells if has_next else []
	var walks: Array = []
	var out_cells: Array = []
	if has_next:
		var con := layout.connector_to(k + 1)
		if not con.is_empty():
			walks.append(MoundPlan._walk_of(con))
			out_cells = con.cells
	var in_cells: Array = layout.connector_to(k).get("cells", [])
	var taken := {}   # every placed hole's cells: no ground under a green
	for p in layout.placements:
		for c in p.cells:
			taken[c] = true
	var mine: Array = cells + out_cells
	var lo := Vector2i(1 << 20, 1 << 20)
	var hi := Vector2i(-(1 << 20), -(1 << 20))
	for c: Vector2i in mine + next_cells:
		lo = lo.min(c)
		hi = hi.max(c)
	lo -= Vector2i(REACH + 1, REACH + 1)
	hi += Vector2i(REACH + 1, REACH + 1)
	var da := spread(mine, lo, hi)
	var db := spread(next_cells, lo, hi)
	var owned := {}
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.y, hi.y + 1):
			var c := Vector2i(x, z)
			if taken.has(c) or layout.forest_owned.has(c):
				continue
			var a := int(da.get(c, 99))
			var b := int(db.get(c, 99))
			if (a <= REACH and a <= b) or b <= APRON:
				owned[c] = true
	# How far each cell is from anything played or walked on, and from the
	# entry's own edge.
	var play: Array = mine + next_cells + in_cells
	for c: Vector2i in taken:
		if c.x >= lo.x and c.x <= hi.x and c.y >= lo.y and c.y <= hi.y:
			play.append(c)
	var square := PrankFight.is_prank(h)
	if square:
		play.append_array(pile_cells(h))
	var dp := spread(play, lo, hi)
	var de := _inward(owned)
	var raised: Array = []
	var order := MoundPlan._sorted(owned.keys())
	for c: Vector2i in order:
		var amt := smoothstep(float(FLAT), FLAT + 3.0, float(dp.get(c, 99))) * smoothstep(1.0, 3.0, float(de[c]))
		if amt > 0.05:
			raised.append_array([c.x, c.y, roundi(amt * 100.0)])
	# Somewhere beside a green for a woodpile or a snowman family: level
	# ground two or three cells off this hole or the next (this entry has
	# the next one's apron; its own belongs to the entry before), no nearer
	# anything else, clear of the walks and the tees.
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var dk := spread(cells, lo, hi)
	var tees: Array = [layout.placements[k].tee_cell]
	if has_next:
		tees.append(layout.placements[k + 1].tee_cell)
	var cands: Array = []
	for c: Vector2i in order:
		var d := int(dp.get(c, 99))
		if (d == 2 or d == 3) and (int(dk.get(c, 99)) == d or int(db.get(c, 99)) == d) and int(de[c]) >= 2 \
				and tees.all(func(t): return maxi(absi(c.x - t.x), absi(c.y - t.y)) >= 3):
			cands.append(c)
	var spots: Array = []
	for n in 2:
		var free := cands.filter(func(c): return spots.all(func(s): return maxi(absi(c.x - s.x), absi(c.y - s.y)) >= 5))
		if free.is_empty() or (n == 1 and rng.randf() < 0.35):
			break
		spots.append(free[rng.randi_range(0, free.size() - 1)])
	var sum := Vector3.ZERO
	for c in cells:
		sum += ChapterLayout.cell_centre(c, 0)
	# Holly Haven: a house on the foot of the ridge, HOUSE_AT cells back from
	# anything played or walked on (its walls reach two or three cells out),
	# well inside the entry, beside this green rather than the next.
	var village := k - layout.village_from if layout.village_from >= 0 and k >= layout.village_from else -1
	var house := {}
	if village >= 0:
		var best: Array = []
		# Beside this green if there is room, else beside the walk or the next.
		for try in [[HOUSE_AT, true, 4], [HOUSE_AT + 1, true, 4], [HOUSE_AT, false, 4], [HOUSE_AT + 1, false, 4], [HOUSE_AT, false, 3]]:
			var want: int = try[0]
			for c: Vector2i in order:
				if int(dp.get(c, 99)) == want and (int(dk.get(c, 99)) == want or not try[1]) and int(de[c]) >= int(try[2]) \
						and spots.all(func(s): return maxi(absi(c.x - s.x), absi(c.y - s.y)) >= 5):
					best.append(c)
			if not best.is_empty():
				break
		if not best.is_empty():
			var hc: Vector2i = best[rng.randi_range(0, best.size() - 1)]
			house = {"cell": hc, "turn": _turn_to(hc, cells)}
	# The boss's square: the village hall, the toy workshop and two cottages
	# round it instead, each where its bearing from the tee says.
	var houses: Array = []
	if square and village >= 0:
		house = {}
		var ring: Array = []
		for c: Vector2i in order:
			if int(dp.get(c, 99)) == HOUSE_AT and int(de[c]) >= 4 and spots.all(func(s): return maxi(absi(c.x - s.x), absi(c.y - s.y)) >= 5):
				ring.append(c)
		var midc := Vector2(sum.x, sum.z) / cells.size() / TileCatalog.CELL
		var ahead := Vector2(h.cup.x - h.tee.x, h.cup.z - h.tee.z).normalized()
		for i in SQUARE_HOUSES.size():
			var want := ahead.rotated(-deg_to_rad(float(SQUARE_BEARINGS[i])))
			var pick := Vector2i.ZERO
			var score := -INF
			for c: Vector2i in ring:
				var s := (Vector2(c) - midc).normalized().dot(want)
				if s > score and houses.all(func(o): return maxi(absi(c.x - o.cell.x), absi(c.y - o.cell.y)) >= SQUARE_APART):
					score = s
					pick = c
			if score > 0.5:
				houses.append({"cell": pick, "turn": _turn_to(pick, cells), "kind": i})
	# Cells of the green its floor only half covers (cut corners, curves):
	# snow lies under those too, unless the floor dips below the ground there.
	var ground_y := ChapterLayout.level_y(layout.forest_level) - MoundPlan.SINK
	var lay := HoleLayout.new(h)
	var fill: Array = []
	for c: Vector2i in MoundPlan._sorted(cells):
		var open := false
		for o: Vector2 in [Vector2(-0.9, -0.9), Vector2(0.9, -0.9), Vector2(0.9, 0.9), Vector2(-0.9, 0.9)]:
			open = open or is_nan(lay.floor_at(Vector2(c) * TileCatalog.CELL + o))
		# A curved or diagonal tile's floor ends at its bank, which floor_at
		# does not know (Casey, 2026-12-20: curved corners "leave a gap in the
		# floor of the scenery").
		var ti := lay.tile_at_point(Vector2(c) * TileCatalog.CELL)
		if ti >= 0:
			var def := TileCatalog.get_def(String(h.tiles[ti].t))
			open = open or String(def.get("curve", "")) != "" or def.has("cut")
		if open and MoundPlan.lowest_in_cell(lay, c) >= ground_y:
			fill.append(c)
	return {
		"kind": "forest", "id": "forest%d" % k, "holes": [k, k + 1] if has_next else [k], "index": k, "seed": seed_value,
		"ground_y": ChapterLayout.level_y(layout.forest_level) - MoundPlan.SINK,
		"rows": _rows(owned), "raised": raised, "spots": spots, "village": village, "house": house, "houses": houses,
		"hole_cells": MoundPlan._sorted(cells), "next_cells": MoundPlan._sorted(next_cells), "fill": fill,
		"walks": walks, "walk_in": in_cells.duplicate(),
		"tee": h.tee, "cup": h.cup, "mid": Vector3(sum.x / cells.size(), 0.0, sum.z / cells.size()),
		"lo": lo, "hi": hi,
	}


## A house at `hc` turns its front to the nearest cell of the green, in
## quarter turns: 0 looks along +z, then quarter turns about y (+x, -z, -x).
static func _turn_to(hc: Vector2i, cells: Array) -> int:
	var to := Vector2(1e9, 1e9)
	for c: Vector2i in cells:
		if Vector2(c - hc).length() < to.length():
			to = Vector2(c - hc)
	if absf(to.x) > absf(to.y):
		return 1 if to.x > 0 else 3
	return 2 if to.y < 0 else 0


## The cells the great tree behind a square's pile stands on, and those of
## the poles its strings of lights run to (PrankPile, placed hole `h`).
static func pile_cells(h: HoleData) -> Array:
	var out := {}
	for o in h.objects:
		if String(o.type) != PrankFight.PILE:
			continue
		var params: Dictionary = o.get("params", {})
		var at := HoleBuilder.object_point(o)
		var turn := Basis(Vector3.UP, deg_to_rad(float(o.r)))
		var tree := at + turn * Vector3(0, 0, float(params.get("tree", 0.0)))
		var n := ceili(TREE_KEEP / TileCatalog.CELL)
		var tc := Vector2i(roundi(tree.x / TileCatalog.CELL), roundi(tree.z / TileCatalog.CELL))
		for x in range(-n, n + 1):
			for z in range(-n, n + 1):
				var c := tc + Vector2i(x, z)
				if (Vector2(c) * TileCatalog.CELL - Vector2(tree.x, tree.z)).length() <= TREE_KEEP + 1.0:
					out[c] = true
		for q in params.get("strings", []):
			var p := at + turn * Vector3(float(q[0]), 0, float(q[1]))
			out[Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))] = true
	return MoundPlan._sorted(out.keys())


## Steps (8-way) from every cell of the box to the nearest of `from`.
static func spread(from: Array, lo: Vector2i, hi: Vector2i) -> Dictionary:
	var dist := {}
	var frontier: Array = []
	for c in from:
		if not dist.has(c):
			dist[c] = 0
			frontier.append(c)
	while not frontier.is_empty():
		var next: Array = []
		for c: Vector2i in frontier:
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					var q := c + Vector2i(dx, dz)
					if dist.has(q) or q.x < lo.x or q.y < lo.y or q.x > hi.x or q.y > hi.y:
						continue
					dist[q] = int(dist[c]) + 1
					next.append(q)
		frontier = next
	return dist


## Steps (8-way) from each cell of `region` to the nearest cell outside it
## (1 on its edge).
static func _inward(region: Dictionary) -> Dictionary:
	var dist := {}
	var frontier: Array = []
	for c: Vector2i in region:
		var edge := false
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				edge = edge or not region.has(c + Vector2i(dx, dz))
		if edge:
			dist[c] = 1
			frontier.append(c)
	while not frontier.is_empty():
		var next: Array = []
		for c: Vector2i in frontier:
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					var q := c + Vector2i(dx, dz)
					if region.has(q) and not dist.has(q):
						dist[q] = int(dist[c]) + 1
						next.append(q)
		frontier = next
	return dist


## A cell set as runs along x: [z, first x, last x, z, first x, last x, ...].
static func _rows(cells: Dictionary) -> Array:
	var by_z := {}
	for c: Vector2i in cells:
		if not by_z.has(c.y):
			by_z[c.y] = []
		(by_z[c.y] as Array).append(c.x)
	var zs: Array = by_z.keys()
	zs.sort()
	var out: Array = []
	for z in zs:
		var xs: Array = by_z[z]
		xs.sort()
		var a: int = xs[0]
		var prev: int = xs[0]
		for x in xs.slice(1) + [1 << 20]:
			if x != prev + 1:
				out.append_array([z, a, prev])
				a = x
			prev = x
	return out


## The cells an entry's ground covers.
static func cells_of(e: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var rows: Array = e.get("rows", [])
	for i in range(0, rows.size() - 2, 3):
		for x in range(int(rows[i + 1]), int(rows[i + 2]) + 1):
			out.append(Vector2i(x, int(rows[i])))
	return out


## An entry's ridge: cell -> how far up it is (0 to 1).
static func raised_of(e: Dictionary) -> Dictionary:
	var out := {}
	var r: Array = e.get("raised", [])
	for i in range(0, r.size() - 2, 3):
		out[Vector2i(int(r[i]), int(r[i + 1]))] = float(r[i + 2]) / 100.0
	return out


## Cells no later walk may cross: the ridge, the villagers' spots and the
## house (see `blocked`).
## Whether any of the entry's ground lies within `reach` cells of `cells`
## (a later hole's): its snow is then in plain sight from that green, and
## ChapterStage keeps it standing (an early entry reaches REACH cells out,
## often to where a later hole ends up).
static func near(e: Dictionary, cells: Array, reach: int) -> bool:
	if cells.is_empty():
		return false
	var lo: Vector2i = cells[0]
	var hi: Vector2i = cells[0]
	for c: Vector2i in cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	for g in cells_of(e):
		if g.x < lo.x - reach or g.x > hi.x + reach or g.y < lo.y - reach or g.y > hi.y + reach:
			continue
		for c: Vector2i in cells:
			if maxi(absi(g.x - c.x), absi(g.y - c.y)) <= reach:
				return true
	return false


static func blocked(e: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c: Vector2i in raised_of(e):
		out.append(c)
	for c in e.get("spots", []):
		out.append(c as Vector2i)
	var all: Array = (e.get("houses", []) as Array).duplicate()
	if not (e.get("house", {}) as Dictionary).is_empty():
		all.append(e.house)
	for house: Dictionary in all:
		var hc: Vector2i = house.cell
		for x in range(-3, 4):
			for z in range(-3, 4):
				out.append(hc + Vector2i(x, z))
	return out
