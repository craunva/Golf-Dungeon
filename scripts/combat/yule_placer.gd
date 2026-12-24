class_name YulePlacer
extends RefCounted
## Where the generator puts The Longest Night's special pieces on a random
## hole (step 4, 2026-12-20): the Door-Slammer's door, the Lad in the
## presents and the lanterns. The snowman and nutcracker stand where any
## cutout enemy does (CombatRules.place_enemies). Everything here returns
## hole objects ({type, x, y, z, r, params}) and only reads the hole; the
## generator adds them and has the planner check the hole still plays.
##
## Rules (GUESSes to tune with Casey):
##   Door-Slammer  across a plain straight lane, at least two cells from the
##                 tee and the cup. The door fills the lane's right half as
##                 the golfer comes to it and a low wall the left half; the
##                 Lad stands on the golfer's side, in front of that wall,
##                 where a putt up the left of the lane knocks him over.
##   Lad in the presents  two to four presents close together on open, level
##                 floor away from tee and cup, in a room when the hole has
##                 one. Which one he is in is this file's choice (the first).
##   Lanterns      beside the route with the post on the rail, away from the
##                 tee and the cup and apart from each other.

## Tiles a door may stand on, and what may lie up and down the lane from it.
const LANE := ["straight"]
const NOT_LEVEL := ["ramp", "ramp_gentle", "gap", "half_gap", "ledge", "pit", "side_pit", "crumble", "tee"]
## Tiles presents and lanterns may stand on (flat, square floor).
const OPEN := ["plaza", "straight", "t_junction"]
## The doorway's middle sits this far right of the lane's centre line (m), so
## the frame meets the right rail and the Lad has room on the left.
const DOOR_SHIFT := 0.33
const WALL_HEIGHT := 0.3
## A lantern's ring sits this far from the lane's centre toward the rail, and
## its post this far on, which is on the rail.
const LANTERN_IN := 0.35
const LANTERN_POST := 0.62


## Hole metres (x, z) of an object.
static func at(o: Dictionary) -> Vector2:
	var off: Array = (o.get("params", {}) as Dictionary).get("offset", [0, 0])
	var local := Vector2(float(off[0]), float(off[1])) if off.size() >= 2 else Vector2.ZERO
	return Vector2(o.x, o.z) * TileCatalog.CELL + TileCatalog.rotate_point(local, int(o.r))


## Every cell of the hole (all the cells of tiles more than one cell big
## too) -> {t: tile id, r, y: the tile's height step, lvl: floor height at
## the cell's middle in steps}.
static func _tiles_by_cell(h: HoleData) -> Dictionary:
	var out := {}
	var lay := HoleLayout.new(h)
	for c: Vector2i in lay.cells2:
		var t: Dictionary = h.tiles[int(lay.cells2[c])]
		var y := lay.floor_at(Vector2(c) * TileCatalog.CELL)
		out[c] = {"t": String(t.t), "r": int(t.r), "y": int(t.y), "lvl": (float(t.y) if is_nan(y) else y / TileCatalog.STEP)}
	return out


## Cells from the tee along the fairway (through any two tiles side by side
## within a height step of each other), so "which way is back to the tee" is
## known at every cell. (Side by side is not always joined: a rail can stand
## between two lanes, so a door is also checked by the planner afterwards.)
static func _from_tee(h: HoleData, cells: Dictionary) -> Dictionary:
	var start := Vector2i(roundi(h.tee.x / TileCatalog.CELL), roundi(h.tee.z / TileCatalog.CELL))
	var dist := {start: 0}
	var frontier: Array = [start]
	while not frontier.is_empty():
		var next: Array = []
		for c: Vector2i in frontier:
			for d in TileCatalog.DIRS:
				var q: Vector2i = c + TileCatalog.DIR_VEC[d]
				if dist.has(q) or not cells.has(q) or absf(float(cells[q].lvl) - float(cells[c].lvl)) > 1.01:
					continue
				dist[q] = int(dist[c]) + 1
				next.append(q)
		frontier = next
	return dist


## The Door-Slammer's door and the wall beside it, or [] when the hole has no
## lane for it. `taken`: hole metres (x, z) other pieces already stand at.
static func door(h: HoleData, rng: RandomNumberGenerator, taken: Array = []) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cells := _tiles_by_cell(h)
	var dist := _from_tee(h, cells)
	var cup := Vector2(h.cup.x, h.cup.z)
	var tee := Vector2(h.tee.x, h.tee.z)
	var cands: Array = []
	for c: Vector2i in cells:
		var t: Dictionary = cells[c]
		if not (String(t.t) in LANE) or not dist.has(c) or int(dist[c]) < 2:
			continue
		var mid := Vector2(c) * TileCatalog.CELL
		if mid.distance_to(cup) < 1.5 * TileCatalog.CELL or mid.distance_to(tee) < 2.0 * TileCatalog.CELL:
			continue
		var axis := Vector2i(0, 1) if posmod(int(t.r), 180) == 0 else Vector2i(1, 0)
		var a: Vector2i = c + axis
		var b: Vector2i = c - axis
		if not cells.has(a) or not cells.has(b) or not dist.has(a) or not dist.has(b) or int(dist[a]) == int(dist[b]):
			continue
		var ok := true
		for n: Vector2i in [a, b]:
			ok = ok and not (String(cells[n].t) in NOT_LEVEL) and absf(float(cells[n].lvl) - float(t.lvl)) < 0.01
		if not ok:
			continue
		# Nothing else in the way of the door, its wall, the leaf or the Lad.
		for o in h.objects:
			if o.type != "torch" and at(o).distance_to(mid) < 1.5:
				ok = false
		for p: Vector2 in taken:
			ok = ok and p.distance_to(mid) >= 1.8
		if not ok:
			continue
		var back: Vector2i = a if int(dist[a]) < int(dist[b]) else b
		cands.append([c, Vector2(back - c)])
	if cands.is_empty():
		return out
	cands.sort()   # the same order whatever order the tiles are saved in
	var pick: Array = cands[rng.randi_range(0, cands.size() - 1)]
	var c: Vector2i = pick[0]
	# The door's own +Z looks back toward the tee: the leaf and the Lad are
	# on the side the golfer comes from.
	var r := 0
	for k in [0, 90, 180, 270]:
		if TileCatalog.rotate_point(Vector2(0, 1), k).distance_to(pick[1]) < 0.1:
			r = k
	var y := int(cells[c].y)
	var frame := Door.WIDTH / 2.0 + Door.JAMB
	var lane := TileCatalog.CELL / 2.0 - HoleBuilder.WALL_THICKNESS
	var wall := lane + DOOR_SHIFT - frame   # from the left rail to the frame
	out.append({"type": "door_slammer", "x": c.x, "y": y, "z": c.y, "r": r, "params": {"offset": [DOOR_SHIFT, 0.0]}})
	out.append({"type": "block", "x": c.x, "y": y, "z": c.y, "r": r,
			"params": {"offset": [snappedf(-lane + wall / 2.0, 0.001), 0.0], "size": [snappedf(wall, 0.001), WALL_HEIGHT, 0.2]}})
	return out


## Level points of open floor, half a metre apart, with room for a present
## or a ring: [[point, in a room]].
static func _open_points(h: HoleData, planner: HolePlanner, taken: Array, keep := 1.2) -> Array:
	var out: Array = []
	var cup := Vector2(h.cup.x, h.cup.z)
	var tee := Vector2(h.tee.x, h.tee.z)
	var cells := _tiles_by_cell(h)
	var keys: Array = cells.keys()
	keys.sort()
	for c: Vector2i in keys:
		var t: Dictionary = cells[c]
		if not (String(t.t) in OPEN):
			continue
		for i in range(-1, 2):
			for j in range(-1, 2):
				var p := Vector2(c) * TileCatalog.CELL + Vector2(i, j) * 0.5
				if p.distance_to(cup) < 1.8 or p.distance_to(tee) < 2.2 or planner.clearance(p) < 0.28:
					continue
				if planner.is_ramp_at(p) or not CombatRules.level_floor(planner, p, int(t.y) * TileCatalog.STEP):
					continue
				var ok := true
				for q: Vector2 in taken:
					ok = ok and q.distance_to(p) >= keep
				if ok:
					out.append([p, String(t.t) == "plaza"])
	return out


## Two to four presents, the Lad in the first, or [] when there is no room
## for at least two.
static func presents(h: HoleData, rng: RandomNumberGenerator, planner: HolePlanner, taken: Array = []) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pts := _open_points(h, planner, taken)
	if pts.is_empty():
		return out
	var rooms := pts.filter(func(e): return e[1])
	var from: Array = rooms if rooms.size() >= 4 else pts
	for tries in 6:
		var lad: Vector2 = from[rng.randi_range(0, from.size() - 1)][0]
		var chosen: Array[Vector2] = [lad]
		var near: Array = []
		for e in pts:
			var d := (e[0] as Vector2).distance_to(lad)
			if d >= 0.7 and d <= 2.3:
				near.append(e[0])
		var want := rng.randi_range(2, 4)
		while chosen.size() < want and not near.is_empty():
			var k := rng.randi_range(0, near.size() - 1)
			var q: Vector2 = near[k]
			near.remove_at(k)
			if chosen.all(func(p): return (p as Vector2).distance_to(q) >= 0.7):
				chosen.append(q)
		if chosen.size() < 2:
			continue
		for k in chosen.size():
			var p := chosen[k]
			var cell := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))
			var r := rng.randi_range(0, 5) * 15
			var local := TileCatalog.unrotate_point(p - Vector2(cell) * TileCatalog.CELL, r)
			out.append({"type": "present_lad" if k == 0 else "present", "x": cell.x,
					"y": roundi(planner.floor_y(p) / TileCatalog.STEP), "z": cell.y, "r": r,
					"params": {"offset": [snappedf(local.x, 0.001), snappedf(local.y, 0.001)]}})
		return out
	return out


## Up to `count` lanterns beside the route: the ring a little toward a rail,
## the post on it.
static func lanterns(h: HoleData, rng: RandomNumberGenerator, planner: HolePlanner, count: int, taken: Array = []) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if count <= 0:
		return out
	var cells := _tiles_by_cell(h)
	var cup := Vector2(h.cup.x, h.cup.z)
	var tee := Vector2(h.tee.x, h.tee.z)
	var cands: Array = []   # [distance from the tee, point, r]
	for i in planner.waypoints.size():
		var w: Vector3 = planner.waypoints[i]
		var c2 := Vector2(w.x, w.z)
		var cell := Vector2i(roundi(w.x / TileCatalog.CELL), roundi(w.z / TileCatalog.CELL))
		if not planner.is_centre[i] or planner.shots_to_cup[i] < 0 or not cells.has(cell) or not (String(cells[cell].t) in OPEN):
			continue
		if c2.distance_to(tee) < 2.5 or c2.distance_to(cup) < 1.6 or planner.is_ramp_at(c2):
			continue
		for r in [0, 90, 180, 270]:
			var d := TileCatalog.rotate_point(Vector2(1, 0), r)   # the post's side
			if planner.clearance(c2 + d * 0.9) > 0.25:
				continue   # no rail that way
			var p: Vector2 = c2 + d * LANTERN_IN
			if absf(planner.floor_y(p) - w.y) > 0.01 or planner.clearance(p) < 0.2:
				continue
			var ok := true
			for q: Vector2 in taken:
				ok = ok and q.distance_to(p) >= 1.0
			if ok:
				cands.append([c2.distance_to(tee), p, r, w.y])
	cands.sort()
	var picked: Array[Vector2] = []
	for k in count:
		var free := cands.filter(func(e): return picked.all(func(q): return (q as Vector2).distance_to(e[1]) >= 4.0))
		if free.is_empty():
			break
		var share := (k + 1.0) / (count + 1.0)
		var e: Array = free[clampi(roundi(share * (free.size() - 1)) + rng.randi_range(-1, 1), 0, free.size() - 1)]
		var p: Vector2 = e[1]
		picked.append(p)
		var cell := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))
		var local := TileCatalog.unrotate_point(p - Vector2(cell) * TileCatalog.CELL, int(e[2]))
		out.append({"type": "lantern", "x": cell.x, "y": roundi(float(e[3]) / TileCatalog.STEP), "z": cell.y, "r": int(e[2]),
				"params": {"offset": [snappedf(local.x, 0.001), snappedf(local.y, 0.001)], "post": LANTERN_POST}})
	return out
