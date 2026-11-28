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


## Floor height (metres, relative to the tile's base level) at a local XZ point.
static func local_floor_height(def: Dictionary, local: Vector2) -> float:
	if def.get("floor", "flat") == "ramp":
		# The ramp climbs northward from its south edge (local z = +1) over
		# `slope_cells` cells, then the rest of the footprint is a flat landing.
		var run: float = CELL * def.get("slope_cells", def.cells.size())
		var t := clampf((1.0 - local.y) / run, 0.0, 1.0)
		return t * def.rise * STEP
	return 0.0


static func _flat(id: String, label: String, open: Array, extra := {}) -> Dictionary:
	var sockets := []
	for d in DIRS:
		sockets.append({"cell": Vector2i.ZERO, "d": d, "type": "open" if d in open else "wall", "h": 0})
	var def := {"id": id, "name": label, "cells": [Vector2i.ZERO], "floor": "flat", "rise": 0, "sockets": sockets}
	def.merge(extra)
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
	]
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
	var out := {}
	for d in list:
		out[d.id] = d
	return out
