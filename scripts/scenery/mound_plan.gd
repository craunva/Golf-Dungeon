class_name MoundPlan
extends RefCounted
## Plans generated scenery round a chapter's random holes (scenery prototype,
## 2026-12-11; design doc https://claude.ai/artifact/1TAaAJJBQkqWw1dM3gTjrW):
## a burial mound grown round a group of placed holes, and the surface
## outside it where the next hole goes. Plain data only: the plan is a
## Dictionary in ChapterLayout.scenery (sent to co-op guests with the layout)
## and MoundBuilder turns it into meshes, on a thread.
##
## Holes first, room second: the room is every hole and walkway cell of the
## group grown by `MARGIN` cells, notches filled. The `SHELL` cells round it
## hold the walls and the mound's outer slope; walkways and later holes stay
## out of it except through the door, a passage `SHELL` cells long out of the
## room edge nearest the last cup.

## Cells of floor round every hole and walkway (2 m each).
const MARGIN := 1
## Cells of wall and slope round the room.
const SHELL := 2
## Height steps from the mound's lowest hole floor up to the surface outside
## (the room is dug in: the walk out climbs this).
const RISE_STEPS := 2
## Headroom over the highest hole or walkway floor (m).
const HEADROOM := 3.2
const THEMES := ["warrior", "hoard", "roots"]
## The earth sits this far under the green (Casey, 2026-12-12: holes built
## into the world, level with the floor, not stood on top of it).
const SINK := 0.03
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]


## The mound round holes `group` (play indices, all placed in `layout`).
## Returns the entry; the caller keeps it and its blocking cells.
static func plan_mound(layout: ChapterLayout, group: Array, seed_value: int) -> Dictionary:
	var hole_cells := {}      # cell -> [bottom y of that hole's stone base, hole index]
	var walk := {}            # cell -> top y
	var walks: Array = []     # [{cells, ys}] per walkway inside the group
	var floor_lo := INF
	var green_lo := INF       # lowest point of any green, dips included
	var top := -INF
	var tees: Array = []
	var mids := {}
	for k in group:
		var h: HoleData = layout.hole(k)
		var bottom := h.min_floor_y() - HoleBuilder.BASE_THICKNESS
		floor_lo = minf(floor_lo, h.min_floor_y())
		top = maxf(top, max_floor_y(h))
		var sum := Vector3.ZERO
		var lay := HoleLayout.new(h)
		for c in layout.placements[k].cells:
			hole_cells[c] = [bottom, k, minf(h.min_floor_y(), lowest_in_cell(lay, c))]
			green_lo = minf(green_lo, float(hole_cells[c][2]))
			sum += ChapterLayout.cell_centre(c, 0)
		var n: int = (layout.placements[k].cells as Array).size()
		mids[k] = Vector3(sum.x / n, max_floor_y(h), sum.z / n)
		tees.append({"pos": h.tee, "dir": h.tee_direction(), "cell": layout.placements[k].tee_cell, "hole": k})
		var con := layout.connector_to(k)
		if k != group[0] and not con.is_empty():
			var w := _walk_of(con)
			walks.append(w)
			for i in (w.cells as Array).size():
				walk[w.cells[i]] = w.ys[i]
				top = maxf(top, float(w.ys[i]))
	var floor_y := minf(floor_lo, green_lo) - SINK
	var room := _grow(hole_cells.keys() + walk.keys(), MARGIN)
	_fill_notches(room)
	var shell := {}
	for c in _grow(room.keys(), SHELL):
		if not room.has(c):
			shell[c] = true
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var last: Dictionary = layout.placements[group[-1]]
	var plan := {
		"kind": "mound", "id": "mound%d" % group[0], "holes": group.duplicate(), "seed": seed_value,
		"theme": THEMES[rng.randi() % THEMES.size()],
		"room": _sorted(room.keys()), "shell": _sorted(shell.keys()),
		"plinths": _plinths(hole_cells), "walks": walks, "tees": tees, "mids": mids,
		"floor_y": floor_y, "ceil_y": top + HEADROOM, "exit_y": layout.hole(group[-1]).cup.y,
		"ground_level": roundi(floor_lo / TileCatalog.STEP) + RISE_STEPS,
		"ground_y": (roundi(floor_lo / TileCatalog.STEP) + RISE_STEPS) * TileCatalog.STEP - SINK,
		"door": {}, "entrance": {},
	}
	plan.door = _pick_door(layout, room, shell, hole_cells, walk, last)
	var first: Dictionary = layout.placements[group[0]]
	plan.entrance = _pick_entrance(room, first, plan.door)
	plan.dome = _sorted(_dome_cells(layout, room, shell, plan.door).keys())
	return plan


## Cells beyond the shell that the earth dome also covers: pockets between
## its lobes (so it reads as one barrow, not a ring of banks) and a one-cell
## apron for the slope to run out on. Kept off holes, walks and the ground
## in front of the door.
static func _dome_cells(layout: ChapterLayout, room: Dictionary, shell: Dictionary, door: Dictionary) -> Dictionary:
	var used := {}
	for p in layout.placements:
		for c in p.cells:
			used[c] = true
	for con in layout.connectors:
		for c in con.cells:
			used[c] = true
	var mouth := Vector2i(1 << 20, 0)
	if not door.is_empty():
		mouth = (door.cells as Array).back() + door.dir
	var free := func(c: Vector2i) -> bool:
		return not used.has(c) and maxi(absi(c.x - mouth.x), absi(c.y - mouth.y)) > 1
	var region := room.merged(shell)
	var dome := {}
	# Close the outline (grow 2, shrink 2): bays up to 4 cells wide between
	# lobes fill in, so the barrow is one mound, not a ring of banks.
	var grown := _grow(region.keys(), 2)
	for c: Vector2i in grown:
		if region.has(c) or not free.call(c):
			continue
		var inside := true
		for dx in range(-2, 3):
			for dz in range(-2, 3):
				if not grown.has(c + Vector2i(dx, dz)):
					inside = false
		if inside:
			dome[c] = true
	region.merge(dome)
	for pass_i in 4:
		var add: Array = []
		for c: Vector2i in _grow(region.keys(), 1):
			if region.has(c) or not free.call(c):
				continue
			var n := 0
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					if region.has(c + Vector2i(dx, dz)):
						n += 1
			var slot := (region.has(c + Vector2i(1, 0)) and region.has(c - Vector2i(1, 0))) \
					or (region.has(c + Vector2i(0, 1)) and region.has(c - Vector2i(0, 1)))
			if n >= 5 or slot:
				add.append(c)
		if add.is_empty():
			break
		for c in add:
			region[c] = true
			dome[c] = true
	for c: Vector2i in _grow(region.keys(), 1):
		if not region.has(c) and free.call(c):
			dome[c] = true
	return dome


## What the layout must keep clear once the mound stands: walkways may not
## cross the shell or the dome's skirt except through the door; holes keep
## off all of it and one cell round it.
static func blocking(plan: Dictionary) -> Dictionary:
	var door := {}
	if not (plan.door as Dictionary).is_empty():
		for c in plan.door.cells:
			door[c] = true
	var blocked := {}
	for c in plan.shell + plan.get("dome", []):
		if not door.has(c):
			blocked[c] = true
	var near := {}
	for c in _grow(plan.room + plan.shell + plan.get("dome", []), 1):
		near[c] = true
	return {"blocked": blocked, "near": near}


## The surface round the hole after a mound (`k`, just placed), and the walk
## out of the mound to it.
static func plan_surface(layout: ChapterLayout, mound: Dictionary, k: int, seed_value: int) -> Dictionary:
	var h: HoleData = layout.hole(k)
	var cells: Array = layout.placements[k].cells
	var walks: Array = []
	var con := layout.connector_to(k)
	if not con.is_empty():
		walks.append(_walk_of(con))
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c in cells + mound.room + mound.shell:
		lo = lo.min(Vector2(c))
		hi = hi.max(Vector2(c))
	var sum := Vector3.ZERO
	for c in cells:
		sum += ChapterLayout.cell_centre(c, 0)
	return {
		"kind": "surface", "id": "surface%d" % k, "holes": [k], "seed": seed_value,
		"ground_y": h.min_floor_y() - SINK,
		"hole_cells": _sorted(cells), "walks": walks,
		"mound_cells": _sorted(mound.room + mound.shell), "mound_id": mound.id,
		"mound_room": mound.room.duplicate(), "mound_floor_y": mound.floor_y,
		"door_cells": (mound.door.get("cells", []) as Array).duplicate(),
		"lo": Vector2i(lo), "hi": Vector2i(hi),
		"tees": [{"pos": h.tee, "dir": h.tee_direction(), "cell": layout.placements[k].tee_cell, "hole": k}],
		"mids": {k: Vector3(sum.x / cells.size(), max_floor_y(h), sum.z / cells.size())},
	}


## The highest floor of a hole (tile tops, ramps' upper ends, small floor).
static func max_floor_y(h: HoleData) -> float:
	var hi := -INF
	for t in h.tiles:
		hi = maxf(hi, int(t.y) * TileCatalog.STEP + (TileCatalog.STEP if String(t.t).contains("ramp") else 0.0))
	for s in h.sculpt:
		for v in s.h:
			hi = maxf(hi, float(v))
	return 0.0 if hi == -INF else hi


## A walkway's cells and the floor height of each.
static func _walk_of(con: Dictionary) -> Dictionary:
	var ys: Array = []
	for i in (con.cells as Array).size():
		ys.append(ChapterLayout.walk_height(con, i))
	return {"cells": (con.cells as Array).duplicate(), "ys": ys, "to": int(con.to)}


static func _plinths(hole_cells: Dictionary) -> Array:
	var out: Array = []
	for c in _sorted(hole_cells.keys()):
		out.append([c, hole_cells[c][0], hole_cells[c][1], hole_cells[c][2]])
	return out


## The lowest green in cell `c` of a hole (shaped dips and bowls go below
## the tile's level), sampled on a 5 x 5 grid; INF where there is no floor.
## The earth under that cell drops to it, so a dip never sinks into the floor.
static func lowest_in_cell(lay: HoleLayout, c: Vector2i) -> float:
	var lo := INF
	for i in 5:
		for j in 5:
			var p := Vector2(c.x + (i - 2) * 0.2, c.y + (j - 2) * 0.2) * TileCatalog.CELL
			var y := lay.floor_at(p)
			if not is_nan(y):
				lo = minf(lo, y)
	return lo


## `cells` grown by `r` (8-way), as a set.
static func _grow(cells: Array, r: int) -> Dictionary:
	var out := {}
	for c in cells:
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				out[(c as Vector2i) + Vector2i(dx, dz)] = true
	return out


## Fills one-cell notches and slots, so walls run in straight stretches.
static func _fill_notches(room: Dictionary) -> void:
	for pass_i in 3:
		var lo := Vector2i(1 << 20, 1 << 20)
		var hi := -lo
		for c in room:
			lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
			hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
		var add: Array = []
		for x in range(lo.x, hi.x + 1):
			for z in range(lo.y, hi.y + 1):
				var c := Vector2i(x, z)
				if room.has(c):
					continue
				var n := 0
				for d in DIRS:
					if room.has(c + d):
						n += 1
				var slot := (room.has(c + Vector2i(1, 0)) and room.has(c - Vector2i(1, 0))) \
						or (room.has(c + Vector2i(0, 1)) and room.has(c - Vector2i(0, 1)))
				if n >= 3 or slot:
					add.append(c)
		if add.is_empty():
			return
		for c in add:
			room[c] = true


## The exit: a room edge whose passage (SHELL cells straight out) and the
## cell past it are clear, nearest the last cup by walking. {} if none.
static func _pick_door(layout: ChapterLayout, room: Dictionary, shell: Dictionary, hole_cells: Dictionary,
		walk: Dictionary, last: Dictionary) -> Dictionary:
	var cup: Vector2i = last.cup_cell
	var blocked := hole_cells.duplicate()
	for c in walk:
		blocked[c] = true
	# Every placed hole outside the group too.
	for p in layout.placements:
		for c in p.cells:
			blocked[c] = true
	var options: Array = []
	for c in room:
		if hole_cells.has(c) or walk.has(c):
			continue
		for d in DIRS:
			if room.has(c + d):
				continue
			var cells: Array = []
			var ok := true
			for s in range(1, SHELL + 2):
				var q: Vector2i = c + d * s
				if room.has(q) or blocked.has(q):
					ok = false
					break
				if s <= SHELL:
					cells.append(q)
			# The passage needs solid shell either side (not a corner).
			for q in cells:
				var side := Vector2i(-d.y, d.x)
				if room.has(q + side) or room.has(q - side):
					ok = false
			if ok:
				var dist := absi(c.x - cup.x) + absi(c.y - cup.y)
				options.append([dist, c.x, c.y, d.x, d.y, cells])
	options.sort()
	for o in options:
		var c := Vector2i(o[1], o[2])
		# Reachable from the cup inside the room?
		var path := ChapterLayout.find_path_to({cup: 0.0}, {c: 0.0}, _outside(room, blocked, last.cells))
		if not path.path.is_empty():
			return {"cell": c, "dir": Vector2i(o[3], o[4]), "cells": o[5]}
	return {}


## Blocked cells for a walk that must stay in the room (the last hole's own
## cells open: the walk leaves from beside its cup).
static func _outside(room: Dictionary, blocked: Dictionary, open: Array) -> Dictionary:
	var out := blocked.duplicate()
	for c in open:
		out.erase(c)
	var lo := Vector2i(1 << 20, 1 << 20)
	var hi := -lo
	for c in room:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	for x in range(lo.x - 9, hi.x + 10):
		for z in range(lo.y - 9, hi.y + 10):
			var c := Vector2i(x, z)
			if not room.has(c):
				out[c] = true
	return out


## The way in (a sealed portal for now: the party starts inside): the room
## edge straight behind the first tee.
static func _pick_entrance(room: Dictionary, first: Dictionary, door: Dictionary) -> Dictionary:
	var back: Vector2i = first.tee_back
	var d: Vector2i = back - (first.tee_cell as Vector2i)
	var c := back
	for i in 12:
		if not room.has(c + d):
			if not door.is_empty() and c == door.cell and d == door.dir:
				return {}
			return {"cell": c, "dir": d}
		c += d
	return {}


static func _sorted(cells: Array) -> Array:
	var out := cells.duplicate()
	out.sort_custom(func(a, b): return a.y < b.y or (a.y == b.y and a.x < b.x))
	return out


# ---------------------------------------------------------------- network

## A plan as plain values (arrays and numbers) for to_dict / the network.
static func to_plain(v: Variant) -> Variant:
	if v is Vector2i:
		return {"_v2i": [v.x, v.y]}
	if v is Vector2:
		return {"_v2": [v.x, v.y]}
	if v is Vector3:
		return {"_v3": [v.x, v.y, v.z]}
	if v is Array:
		var out: Array = []
		for e in v:
			out.append(to_plain(e))
		return out
	if v is Dictionary:
		var d := {}
		for k in v:
			d[str(k) if k is int else k] = to_plain(v[k])
		if not (v as Dictionary).is_empty() and (v as Dictionary).keys()[0] is int:
			d["_int_keys"] = true
		return d
	return v


static func from_plain(v: Variant) -> Variant:
	if v is Dictionary:
		if v.has("_v2i"):
			return Vector2i(int(v._v2i[0]), int(v._v2i[1]))
		if v.has("_v2"):
			return Vector2(float(v._v2[0]), float(v._v2[1]))
		if v.has("_v3"):
			return Vector3(float(v._v3[0]), float(v._v3[1]), float(v._v3[2]))
		var ints: bool = v.get("_int_keys", false)
		var d := {}
		for k in v:
			if k == "_int_keys":
				continue
			d[int(k) if ints else k] = from_plain(v[k])
		return d
	if v is Array:
		var out: Array = []
		for e in v:
			out.append(from_plain(e))
		return out
	return v
