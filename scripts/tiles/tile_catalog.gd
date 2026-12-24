class_name TileCatalog
extends RefCounted
## The logical tile set shared by the hole builder, the validator, and later
## the map designer and the random generator. A tile here is only rules and
## shape (footprint, floor height, sockets); how it looks comes from the theme.
##
## Grid: one cell is 2 m x 2 m, heights go in 0.5 m steps (see design docs).
## Directions: n = -Z, e = +X, s = +Z, w = -X. A tile's rotation `r` is in
## degrees around +Y (Godot convention), so r = 90 turns its north edge west.
##
## Sockets: one per footprint cell edge on the tile's outline.
##   type "open": fairway continues; joins a neighbour's open socket at the same height.
##   type "wall": solid edge; the builder puts a rail there.
##   h: floor height at that edge, in steps above the tile's own y.
## An open socket with no matching neighbour is sealed with a rail, unless the
## hole lists that edge in `open_edges` (then the ball can fall off there).

const VERSION := 1
const CELL := 2.0
const STEP := 0.5

const DIRS := ["n", "e", "s", "w"]
const DIR_VEC := {"n": Vector2i(0, -1), "e": Vector2i(1, 0), "s": Vector2i(0, 1), "w": Vector2i(-1, 0)}
const OPPOSITE := {"n": "s", "s": "n", "e": "w", "w": "e"}
# Order a direction moves through as the tile turns +90 degrees around Y.
const _TURN := ["n", "w", "s", "e"]

static var _defs: Dictionary = {}


static func defs() -> Dictionary:
	if _defs.is_empty():
		_defs = _build_defs()
	return _defs


static func has(id: String) -> bool:
	return defs().has(id)


static func get_def(id: String) -> Dictionary:
	return defs().get(id, {})


static func ids() -> Array:
	return defs().keys()


## Rotate a direction name by r degrees (multiple of 90).
static func rotate_dir(d: String, r: int) -> String:
	var steps := posmod(int(round(r / 90.0)), 4)
	return _TURN[(_TURN.find(d) + steps) % 4]


## Rotate a local cell offset by r degrees.
static func rotate_cell(c: Vector2i, r: int) -> Vector2i:
	var v := c
	for i in posmod(int(round(r / 90.0)), 4):
		v = Vector2i(v.y, -v.x)
	return v


## Rotate a local XZ point (metres) by r degrees.
static func rotate_point(p: Vector2, r: int) -> Vector2:
	var v := Vector3(p.x, 0, p.y).rotated(Vector3.UP, deg_to_rad(r))
	return Vector2(v.x, v.z)


static func unrotate_point(p: Vector2, r: int) -> Vector2:
	return rotate_point(p, -r)


## Side hill: how high it rises against the rail (m), where it starts (m from
## the lane's centre line) and how far from each open end it tapers to nothing,
## so it meets the next tile's flat floor without a step.
const HILL_HEIGHT := 0.12
const HILL_START := 0.3
const HILL_TAPER := 0.4
## Mound and dip: height (m, negative = dip) and radius (m) of a smooth bump.
const MOUND_HEIGHT := 0.07
const MOUND_RADIUS := 0.75
const DIP_DEPTH := 0.06
const DIP_RADIUS := 0.7
## Gap: a trench straight across the lane, this wide (m), centred in the cell.
const GAP_WIDTH := 0.4
## Spike pit: a square hole this wide (m) in the middle of a room cell.
const PIT_SIZE := 1.0
## Camber: a whole lane tilted across, this much higher on its east side (m),
## level again at both open ends (like the hill taper).
const CAMBER_RISE := 0.1
## Crown: the middle of the lane this much higher than its sides (m).
const CROWN_HEIGHT := 0.06
## Speed hump: a ridge straight across the lane, height and half depth (m).
const HUMP_HEIGHT := 0.06
const HUMP_HALF := 0.45
## Rollers: two smaller ridges across the lane, height and half depth (m).
const ROLLER_HEIGHT := 0.045
const ROLLER_HALF := 0.3
## Bowl: a wide shallow hollow filling a room cell.
const BOWL_DEPTH := 0.1
const BOWL_RADIUS := 0.95
## Knoll and basin (2026-12-24): one great mound or hollow over 2 x 2 room
## cells, big enough to see from the tee and to swing a putt round.
const KNOLL_HEIGHT := 0.3
const BASIN_DEPTH := 0.2
const KNOLL_RADIUS := 1.8

## Holes in a tile's floor (def key `holes`): rectangles in local metres
## (x, z, width, depth) where there is no floor. Their edges must fall on the
## def's `mesh` grid (CELL / mesh). Falling in costs a stroke, like an open
## edge. With `spikes` the builder dresses them as spike pits.
##
## Rails inside a tile (def key `walls`): segments [a, b] in local metres
## (unrotated), built like the outside rails and seen by the planner.


## True strictly inside a floor hole rect. Its edges count as floor, so the
## grid points on them keep a height and the slab is cut to the rect itself
## (2026-12-15: with Rect2.has_point the low x and z edges had no floor, so
## every hole was cut one grid square bigger on two sides, and spike pits
## showed bare drop beside their spikes; Casey).
static func in_hole(r: Rect2, local: Vector2) -> bool:
	const EPS := 1e-4
	return local.x > r.position.x + EPS and local.x < r.end.x - EPS \
			and local.y > r.position.y + EPS and local.y < r.end.y - EPS


## Floor height (metres, relative to the tile's base level) at a local XZ
## point, or NAN where there is no floor (the trench of a gap tile).
static func local_floor_height(def: Dictionary, local: Vector2) -> float:
	for r in def.get("holes", []):
		if in_hole(r, local):
			return NAN
	match def.get("floor", "flat"):
		"ramp":
			# The ramp climbs northward from its south edge (local z = +1) over
			# `slope_cells` cells, then the rest of the footprint is a flat landing.
			var run: float = CELL * def.get("slope_cells", def.cells.size())
			var t := clampf((1.0 - local.y) / run, 0.0, 1.0)
			return t * def.rise * STEP
		"hill":
			# Banked against the rail on the listed sides (local "e" = +X, "w" = -X).
			var h := 0.0
			var taper := smoothstep(0.0, HILL_TAPER, CELL / 2 - absf(local.y))
			for side in def.hill:
				var x := local.x if side == "e" else -local.x
				h = maxf(h, HILL_HEIGHT * smoothstep(HILL_START, CELL / 2 - 0.2, x))
			return h * taper
		"mound":
			return _bump(local, MOUND_HEIGHT, MOUND_RADIUS)
		"dip":
			return _bump(local, -DIP_DEPTH, DIP_RADIUS)
		"gap":
			return NAN if absf(local.y) < GAP_WIDTH / 2 else 0.0
		"camber":
			return CAMBER_RISE * (local.x / CELL + 0.5) * _end_taper(local)
		"crown":
			return CROWN_HEIGHT * (1.0 - smoothstep(0.0, CELL / 2 - 0.15, absf(local.x))) * _end_taper(local)
		"hump":
			return _ridge(local.y, HUMP_HEIGHT, HUMP_HALF)
		"rollers":
			return maxf(_ridge(local.y - 0.45, ROLLER_HEIGHT, ROLLER_HALF), _ridge(local.y + 0.45, ROLLER_HEIGHT, ROLLER_HALF))
		"bowl":
			return _bump(local, -BOWL_DEPTH, BOWL_RADIUS)
		"knoll":
			return _bump(local - Vector2(CELL, -CELL) / 2, KNOLL_HEIGHT, KNOLL_RADIUS)
		"basin":
			return _bump(local - Vector2(CELL, -CELL) / 2, -BASIN_DEPTH, KNOLL_RADIUS)
	return 0.0


## 1 in the middle of a lane, easing to 0 at its open north and south ends
## (so a shaped lane meets the next tile's flat floor without a step).
static func _end_taper(local: Vector2) -> float:
	return smoothstep(0.0, HILL_TAPER, CELL / 2 - absf(local.y))


## A ridge straight across the lane: cos² profile along z.
static func _ridge(z: float, height: float, half: float) -> float:
	if absf(z) >= half:
		return 0.0
	var c := cos(PI * 0.5 * z / half)
	return height * c * c


static func _bump(local: Vector2, height: float, radius: float) -> float:
	var r := local.length()
	if r >= radius:
		return 0.0
	var c := cos(PI * 0.5 * r / radius)
	return height * c * c


## Curved tiles (def key `curve`, the outer corner it rounds off, e.g. "nw"):
## the quarter circle in local metres: {centre (the footprint's inner
## corner), radius (the footprint's width: the arc's outer face)}. The floor
## ends at the arc (Casey, 2026-12-13: no corner of floor behind the curve),
## and the footprint's outer sides on the curve corner get no straight rail.
## {} for other tiles.
static func curve_arc(def: Dictionary) -> Dictionary:
	var corner: String = def.get("curve", "")
	if corner == "":
		return {}
	var lo := Vector2(INF, INF)
	var hi := -lo
	for c in def.cells:
		lo = lo.min(Vector2(c) * CELL - Vector2.ONE * CELL / 2)
		hi = hi.max(Vector2(c) * CELL + Vector2.ONE * CELL / 2)
	var inner := Vector2(hi.x if corner.contains("w") else lo.x, hi.y if corner.contains("n") else lo.y)
	return {"centre": inner, "radius": hi.x - lo.x}


## A side of a curved tile that the arc closes off (local direction).
static func curve_side(def: Dictionary, local_d: String) -> bool:
	var corner: String = def.get("curve", "")
	return corner != "" and corner.contains(local_d)


static func _flat(id: String, label: String, open: Array, extra := {}) -> Dictionary:
	var sockets := []
	for d in DIRS:
		sockets.append({"cell": Vector2i.ZERO, "d": d, "type": "open" if d in open else "wall", "h": 0})
	var def := {"id": id, "name": label, "cells": [Vector2i.ZERO], "floor": "flat", "rise": 0, "sockets": sockets}
	def.merge(extra, true)
	return def


static func _build_defs() -> Dictionary:
	var list := [
		_flat("tee", "Tee", ["n"], {"feature": "tee"}),
		_flat("cup", "Cup", ["s"], {"feature": "cup"}),
		_flat("straight", "Straight", ["n", "s"]),
		# Corner enters from the south and turns east; a bank block cuts the outer corner.
		_flat("corner", "Corner", ["s", "e"], {"bank": "nw"}),
		# Curve enters from the south and turns east round a quarter-circle rail.
		_flat("curve", "Curve", ["s", "e"], {"curve": "nw"}),
		_flat("t_junction", "T-junction", ["w", "e", "s"]),
		_flat("cross", "Cross", ["n", "e", "s", "w"]),
		_flat("dead_end", "Dead end", ["s"]),
		# Plain open floor; lay several side by side to make a room.
		_flat("plaza", "Room floor", ["n", "e", "s", "w"]),
		# Shaped straights. `mesh` = floor grid divisions per cell side for the
		# builder (gap edges must fall on grid lines).
		_flat("hill_e", "Side hill (east)", ["n", "s"], {"floor": "hill", "hill": ["e"], "mesh": 10}),
		_flat("hill_w", "Side hill (west)", ["n", "s"], {"floor": "hill", "hill": ["w"], "mesh": 10}),
		_flat("hill_both", "Side hills (both)", ["n", "s"], {"floor": "hill", "hill": ["e", "w"], "mesh": 10}),
		_flat("mound", "Mound", ["n", "s"], {"floor": "mound", "mesh": 12}),
		_flat("dip", "Dip", ["n", "s"], {"floor": "dip", "mesh": 12}),
		# A trench across the lane: jump it (kicker before it) or fall in.
		_flat("gap", "Gap", ["n", "s"], {"floor": "gap", "mesh": 10}),
		_flat("room_mound", "Room floor with mound", ["n", "e", "s", "w"], {"floor": "mound", "mesh": 12}),
		# Room cell with a spike pit in the middle: fall in and it costs a stroke.
		_flat("pit", "Spike pit", ["n", "e", "s", "w"], {"mesh": 4, "spikes": true,
				"holes": [Rect2(-PIT_SIZE / 2, -PIT_SIZE / 2, PIT_SIZE, PIT_SIZE)]}),
		# The cup out on open room floor (reach it from any side).
		_flat("room_cup", "Room floor with cup", ["n", "e", "s", "w"], {"feature": "cup"}),
		# --- Added 2026-12-03 (builder polish, Casey: a bunch of new tiles) ---
		# Shaped lanes and rooms.
		_flat("camber", "Camber", ["n", "s"], {"floor": "camber", "mesh": 10}),
		_flat("crown", "Crown", ["n", "s"], {"floor": "crown", "mesh": 10}),
		_flat("hump", "Speed hump", ["n", "s"], {"floor": "hump", "mesh": 12}),
		_flat("rollers", "Rollers", ["n", "s"], {"floor": "rollers", "mesh": 16}),
		_flat("bowl", "Bowl", ["n", "e", "s", "w"], {"floor": "bowl", "mesh": 12}),
		_flat("room_dip", "Room floor with dip", ["n", "e", "s", "w"], {"floor": "dip", "mesh": 12}),
		# Holes to go round (or fall in).
		_flat("crumble", "Crumbled floor", ["n", "e", "s", "w"], {"mesh": 10,
				"holes": [Rect2(-0.6, -0.6, 0.2, 0.2), Rect2(0.4, -0.2, 0.2, 0.2), Rect2(-0.2, 0.4, 0.2, 0.2)]}),
		_flat("half_gap", "Half gap", ["n", "s"], {"mesh": 10, "holes": [Rect2(0.0, -0.2, 1.0, 0.4)]}),
		_flat("side_pit", "Side pit", ["n", "s"], {"mesh": 10, "spikes": true, "holes": [Rect2(0.0, -0.4, 0.8, 0.8)]}),
		# Rails inside the tile.
		_flat("doorway", "Doorway", ["n", "s"], {"walls": [[Vector2(-0.9, 0.0), Vector2(-0.4, 0.0)], [Vector2(0.4, 0.0), Vector2(0.9, 0.0)]]}),
		_flat("split", "Split lane", ["n", "s"], {"walls": [[Vector2(0.0, -0.5), Vector2(0.0, 0.5)]]}),
		_flat("chicane", "Chicane", ["n", "s"], {"walls": [[Vector2(0.9, -0.45), Vector2(-0.1, -0.45)], [Vector2(-0.9, 0.45), Vector2(0.1, 0.45)]]}),
		_flat("funnel", "Funnel", ["n", "s"], {"walls": [[Vector2(-0.9, 0.6), Vector2(-0.35, 0.05)], [Vector2(0.9, 0.6), Vector2(0.35, 0.05)]]}),
		# Enters from the south and turns east off one long 45 degree bank. The
		# floor ends at the bank (2026-12-13, `cut`: the floor is kept on the
		# side of `keep`), so the bank runs corner to corner.
		_flat("diagonal", "Diagonal bank", ["s", "e"], {"walls": [[Vector2(-1.0, 1.0), Vector2(1.0, -1.0)]], "cut": 0, "keep": Vector2(0.5, 0.5)}),
	]
	# Ledge: the lane drops one height step at its south edge. Enter from the
	# higher tile to the south and fall onto this tile's floor; one way only.
	var ledge := _flat("ledge", "Ledge (drop 1)", ["n", "s"], {"drop": 1})
	for s in ledge.sockets:
		if s.d == "s":
			s.h = 1
	list.append(ledge)
	# Wide bend (2026-12-13): a 2 x 2 quarter turn round one big curved rail,
	# for the generator's bobsled turns. Enters at the south of its south-west
	# cell, leaves at the east of its north-east cell; the floor ends at the arc.
	var bend := {"id": "bend", "name": "Wide bend (2x2)", "floor": "flat", "rise": 0, "curve": "nw",
			"cells": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(1, -1)], "sockets": []}
	for c in bend.cells:
		for d in DIRS:
			if (bend.cells as Array).has(c + DIR_VEC[d]):
				continue
			var open: bool = (c == Vector2i(0, 0) and d == "s") or (c == Vector2i(1, -1) and d == "e")
			bend.sockets.append({"cell": c, "d": d, "type": "open" if open else "wall", "h": 0})
	list.append(bend)
	for big in [["knoll", "Great mound (2x2)"], ["basin", "Great hollow (2x2)"]]:
		var def := {"id": big[0], "name": big[1], "floor": big[0], "rise": 0, "mesh": 10,
				"cells": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(1, -1)], "sockets": []}
		for c in def.cells:
			for d in DIRS:
				if not (def.cells as Array).has(c + DIR_VEC[d]):
					def.sockets.append({"cell": c, "d": d, "type": "open", "h": 0})
		list.append(def)
	# Ramp: 1 x 2 cells, climbs one height step from its south edge to its north
	# edge. The slope is all in the south cell (0.5 m over 2 m, 14 degrees) and
	# the north cell is a flat landing. Spread over both cells (7 degrees) the
	# felt drag over 4 m of slope needed a near full power putt to climb, and
	# gravity only just beat the felt, so short putts crept back for 8 s.
	list.append({
		"id": "ramp", "name": "Ramp (up 1)", "cells": [Vector2i(0, 0), Vector2i(0, -1)],
		"floor": "ramp", "rise": 1, "slope_cells": 1,
		"sockets": [
			{"cell": Vector2i(0, 0), "d": "s", "type": "open", "h": 0},
			{"cell": Vector2i(0, -1), "d": "n", "type": "open", "h": 1},
			{"cell": Vector2i(0, 0), "d": "e", "type": "wall", "h": 0},
			{"cell": Vector2i(0, 0), "d": "w", "type": "wall", "h": 0},
			{"cell": Vector2i(0, -1), "d": "e", "type": "wall", "h": 0},
			{"cell": Vector2i(0, -1), "d": "w", "type": "wall", "h": 0},
		],
	})
	# Gentle ramp (Casey 2026-12-18, hole 18's slope "a little too steep"):
	# the same one step spread over both cells, 7 degrees. Slow putts can
	# creep back down it for a few seconds (see the ramp's note).
	var gentle: Dictionary = list.back().duplicate(true)
	gentle.id = "ramp_gentle"
	gentle.name = "Gentle ramp (up 1 over 2)"
	gentle.slope_cells = 2
	list.append(gentle)
	var out := {}
	for d in list:
		out[d.id] = d
	return out
