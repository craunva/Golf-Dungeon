class_name WindPlacer
extends RefCounted
## Where the generator lays wind lanes (WindField) on a random hole: chapter
## 2 "The Ascent", whose gimmick is wind (Casey, 2026-12-18). Like YulePlacer
## it only reads the hole and returns hole objects, best first; the generator
## adds them one at a time and keeps each only if the planner still plays the
## hole within par (HoleGenerator.generate_attempt).
##
## Three kinds, all on plain, level straights (the planner solves wind on
## level felt only, so never on ramps, bumps, curves or in rooms):
##   cross  a band across the fairway, 1 to 1.5 m deep: aim upwind or hit it
##          firm. Beside an open edge it blows off the edge on some holes
##          (the profile's `wind_off_edge`, more at higher difficulty) and
##          otherwise in from the edge, towards the rail.
##   tail   along two straights in a row, with the route: the putt runs on.
##   head   the same against the route (difficulty 3 up): hit it or it
##          comes back.
## A horn marks the upwind end of each. On a cross lane it stands outside
## the fairway (on the base where a rail is missing); beside a tail or head
## lane it stands outside a rail. Where another fairway is in the way the
## lane goes without a horn (its sheet and gusts still mark it).
## Every number is a GUESS to tune with Casey after the wind playtest.

## Lanes a hole asks for, by difficulty 1 to 5: [at least, at most].
const COUNT := [[1, 1], [1, 2], [1, 2], [2, 2], [2, 3]]
## Push (m/s^2) by difficulty: [from, to], in WindField.STRENGTH_STEP steps.
const STRENGTH := [[0.5, 0.75], [0.75, 1.0], [0.75, 1.25], [1.0, 1.5], [1.0, 1.5]]
## A lane that blows off an open edge, or against the route, is no stronger.
const EDGE_MAX := 1.25
const HEAD_MAX := 1.0
const HEAD_FROM := 3
## Chance a cross lane beside one open edge blows off it, by difficulty
## (times the profile's `wind_off_edge`).
const OFF_EDGE := [0.0, 0.25, 0.4, 0.55, 0.7]
## How the kinds are weighted when both fit.
const ALONG_SHARE := 0.4
const HEAD_SHARE := 0.4
## A horn beside a lane that runs along the fairway stands this far from the
## fairway's middle (m): just outside the rail (as in the Wind Lab).
const HORN_SIDE := 1.32
const R_OF := {"n": 0, "w": 90, "s": 180, "e": 270}
const BACK := {"n": "s", "s": "n", "e": "w", "w": "e"}


## Lanes to try, best first. `spots`: the walk's plain level straights
## ({cell: Vector2i, heading, y}, see HoleGenerator._Walk.wind_spots).
## More are returned than the hole wants, so that a lane the planner
## refuses has a stand-in; `want` says how many to keep.
static func lanes(h: HoleData, spots: Array, rng: RandomNumberGenerator, difficulty: int, prof: Dictionary) -> Dictionary:
	var d := clampi(difficulty, 1, 5) - 1
	var want := rng.randi_range(COUNT[d][0], COUNT[d][1])
	var mult := clampf(float(prof.get("wind_strength", 1.0)), 0.25, 2.0)
	var off_edge := clampf(float(OFF_EDGE[d]) * float(prof.get("wind_off_edge", 1.0)), 0.0, 1.0)
	var used := {}
	for t in h.tiles:
		used[Vector2i(t.x, t.z)] = true
	var lay := HoleLayout.new(h)
	for c: Vector2i in lay.cells2:
		used[c] = true
	var open := {}   # [cell, side] -> true
	for e in h.open_edges:
		open[[Vector2i(e.x, e.z), String(e.d)]] = true
	var busy := {}   # cells with something standing on them
	for o in h.objects:
		if String(o.type) != "torch":
			busy[Vector2i(o.x, o.z)] = true
	var by_cell := {}
	for s in spots:
		if not busy.has(s.cell):
			by_cell[s.cell] = s
	var order: Array = by_cell.values()
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	var out: Array[Dictionary] = []
	var taken := {}   # cells under a lane or next to one along the fairway
	for s in order:
		var c: Vector2i = s.cell
		if taken.has(c):
			continue
		var hd := String(s.heading)
		var f: Vector2i = TileCatalog.DIR_VEC[hd]
		var next: Variant = by_cell.get(c + f)
		var o := {}
		if next != null and String(next.heading) == hd and int(next.y) == int(s.y) and not taken.has(c + f) \
				and rng.randf() < ALONG_SHARE:
			o = _along(s, used, open, rng, d, mult)
			if not o.is_empty():
				for k in [-1, 0, 1, 2]:
					taken[c + f * k] = true
		if o.is_empty():
			o = _cross(s, used, open, rng, d, mult, off_edge)
			for k in [-1, 0, 1]:
				taken[c + f * k] = true
		out.append(o)
	return {"want": want, "lanes": out}


## A band across the straight at `s`.
static func _cross(s: Dictionary, used: Dictionary, open: Dictionary, rng: RandomNumberGenerator, d: int, mult: float, off_edge: float) -> Dictionary:
	var c: Vector2i = s.cell
	var hd := String(s.heading)
	var sides: Array = [HoleGenerator.TURN_LEFT[hd], HoleGenerator.TURN_RIGHT[hd]]
	var to := String(sides[rng.randi_range(0, 1)])   # the side the wind blows towards
	var open_to := open.has([c, to])
	var open_from := open.has([c, BACK[to]])
	var strength := _strength(rng, d, mult)
	if open_to != open_from:
		# One open side: off it on some holes, otherwise in from it.
		var off := rng.randf() < off_edge
		if off != open_to:
			to = BACK[to]
	elif not open_to and used.has(c + TileCatalog.DIR_VEC[BACK[to]]) and not used.has(c + TileCatalog.DIR_VEC[to]):
		to = BACK[to]   # the horn wants a side with no fairway behind it
	if open.has([c, to]):
		strength = minf(strength, EDGE_MAX)
	var deep := 1.0 + 0.25 * rng.randi_range(0, 2)
	var room := TileCatalog.CELL / 2.0 - deep / 2.0
	var at := snappedf(rng.randf_range(-room, room), 0.05)
	var r: int = R_OF[to]
	var off_local := TileCatalog.unrotate_point(Vector2(TileCatalog.DIR_VEC[hd]) * at, r)
	var params := {"size": [deep, TileCatalog.CELL], "strength": strength, "offset": [off_local.x, off_local.y]}
	if used.has(c + TileCatalog.DIR_VEC[BACK[to]]):
		params["horn"] = false
	return {"type": WindField.TYPE, "x": c.x, "y": int(s.y), "z": c.y, "r": r, "params": params}


## A lane along the straight at `s` and the next one: with the route (tail)
## or against it (head). {} when no horn side is free.
static func _along(s: Dictionary, used: Dictionary, open: Dictionary, rng: RandomNumberGenerator, d: int, mult: float) -> Dictionary:
	var c: Vector2i = s.cell
	var hd := String(s.heading)
	var f: Vector2i = TileCatalog.DIR_VEC[hd]
	var head := d + 1 >= HEAD_FROM and rng.randf() < HEAD_SHARE
	var to: String = BACK[hd] if head else hd
	var strength := _strength(rng, d, mult)
	var length := 3.0 + 0.5 * rng.randi_range(0, 2)
	if head:
		strength = minf(strength, HEAD_MAX)
		length = 3.0
	var r: int = R_OF[to]
	# The lane's middle is the seam between the two cells; the horn stands
	# beside the upwind cell, outside a rail with no fairway behind it.
	var up: Vector2i = c + f if head else c
	var mid := (Vector2(c) + Vector2(f) * 0.5) * TileCatalog.CELL
	var params := {"size": [TileCatalog.CELL, length], "strength": strength}
	var horn_x := NAN
	var sides: Array = [HoleGenerator.TURN_LEFT[hd], HoleGenerator.TURN_RIGHT[hd]]
	if rng.randf() < 0.5:
		sides.reverse()
	for side: String in sides:
		if used.has(up + TileCatalog.DIR_VEC[side]) or open.has([up, side]):
			continue
		# Which way is that side in the lane's own frame (+X is the wind turned a quarter right)?
		var sv := Vector2(TileCatalog.DIR_VEC[side])
		var tv := Vector2(TileCatalog.DIR_VEC[to])
		horn_x = HORN_SIDE * signf(sv.dot(Vector2(-tv.y, tv.x)))
		break
	if is_nan(horn_x):
		params["horn"] = false
	else:
		params["horn_x"] = horn_x
	var cell := Vector2i(roundi(mid.x / TileCatalog.CELL), roundi(mid.y / TileCatalog.CELL))
	var off_local := TileCatalog.unrotate_point(mid - Vector2(cell) * TileCatalog.CELL, r)
	params["offset"] = [off_local.x, off_local.y]
	return {"type": WindField.TYPE, "x": cell.x, "y": int(s.y), "z": cell.y, "r": r, "params": params}


static func _strength(rng: RandomNumberGenerator, d: int, mult: float) -> float:
	var lo: float = STRENGTH[d][0]
	var hi: float = STRENGTH[d][1]
	var steps := roundi((hi - lo) / WindField.STRENGTH_STEP)
	var v := (lo + WindField.STRENGTH_STEP * rng.randi_range(0, steps)) * mult
	return clampf(snappedf(v, 0.05), WindField.MIN_STRENGTH, WindField.MAX_STRENGTH)
