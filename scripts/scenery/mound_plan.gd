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
## Doors looked at before a mound settles for one.
const MAX_DOORS := 24
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]


## How much bigger / darker a mound is by its place in the chapter (0, 1, 2:
## the chieftain's barrow): room margin, wall torch spacing, light scale.
const RANK_MARGIN := [1, 1, 1]
const RANK_TORCH_EVERY := [4, 5, 6]
const RANK_LIGHT := [1.0, 0.85, 0.72]


## A chapter's barrow groups for `random` random holes: for 9, two holes in
## a mound, one outdoors, two in a mound, one outdoors, three in the
## chieftain's barrow (Casey, 2026-12-13). Other counts: none.
static func chain_groups(random: int) -> Array:
	if random == 9:
		return [[0, 1], [3, 4], [6, 7, 8]]
	return []


## Cells a dug group's holes must keep away from everything already placed,
## so the mound grown round them never covers it (room margin + shell + 1).
static func reserve_gap(rank: int) -> int:
	return int(RANK_MARGIN[clampi(rank, 0, 2)]) + SHELL + 1


## The mound round holes `group` (play indices, all placed in `layout`).
## `rank` is its place among the chapter's mounds. A group that doesn't start
## the run is dug in from the surface: it gets an open entrance facing the
## hole before it, and `entry` (cells, ys, enter) is the walk in, which the
## layout puts on that connector. Returns the entry; the caller keeps it and
## its blocking cells.
static func plan_mound(layout: ChapterLayout, group: Array, seed_value: int, rank := 0) -> Dictionary:
	var hole_cells := {}      # cell -> [bottom y of that hole's stone base, hole index]
	var walk := {}            # cell -> top y
	var walks: Array = []     # [{cells, ys}] per walkway inside the group
	var floor_lo := INF
	var green_lo := INF       # lowest point of any green, dips included
	var top := -INF
	var tees: Array = []
	var mids := {}
	var cuts: Array = []      # cups and pipe mouths: the floor leaves them open
	for k in group:
		var h: HoleData = layout.hole(k)
		var bottom := h.min_floor_y() - HoleBuilder.BASE_THICKNESS
		floor_lo = minf(floor_lo, h.min_floor_y())
		top = maxf(top, max_floor_y(h))
		var sum := Vector3.ZERO
		var lay := HoleLayout.new(h)
		cuts.append_array(HoleBuilder._cut_spots(h, lay))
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
	var room := _grow(hole_cells.keys() + walk.keys(), int(RANK_MARGIN[clampi(rank, 0, 2)]))
	_fill_notches(room)
	var shell := {}
	for c in _grow(room.keys(), SHELL):
		if not room.has(c):
			shell[c] = true
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var last: Dictionary = layout.placements[group[-1]]
	# A chain's mounds take the themes in turn from a run-wide start, so all differ.
	var theme_i := rng.randi() % THEMES.size()
	if layout.mound_groups.size() > 1:
		theme_i = (absi(hash(layout.sources.get(0, ""))) + rank) % THEMES.size()
	# The surface: the level the hole before this group stands on (all the
	# chapter's outdoor ground is one level), else 2 steps over the lowest hole.
	var ground_level := roundi(floor_lo / TileCatalog.STEP) + RISE_STEPS
	if int(group[0]) > 0 and layout.ground_levels.has(int(group[0]) - 1):
		ground_level = int(layout.ground_levels[int(group[0]) - 1])
	var plan := {
		"kind": "mound", "id": "mound%d" % group[0], "holes": group.duplicate(), "seed": seed_value,
		"theme": THEMES[theme_i],
		"room": _sorted(room.keys()), "shell": _sorted(shell.keys()),
		"plinths": _plinths(hole_cells), "walks": walks, "tees": tees, "mids": mids, "cuts": cuts,
		"floor_y": floor_y, "ceil_y": top + HEADROOM, "exit_y": layout.hole(group[-1]).cup.y,
		"ground_level": ground_level,
		"ground_y": ground_level * TileCatalog.STEP - SINK,
		"door": {}, "entrance": {}, "rank": rank,
		"sea": layout.theme == "deep",   # sunken barrows (bonus chapter): washed blue-green
	}
	var first: Dictionary = layout.placements[group[0]]
	var inner_walks: Array = plan.walks
	var doors := _doors(layout, room, shell, hole_cells, walk, last)
	for i in maxi(1, doors.size()):
		plan.door = doors[i] if not doors.is_empty() else {}
		plan.walks = inner_walks.duplicate()
		plan.erase("entry")
		var extra_used := {}
		if int(group[0]) > 0:
			var entry := _plan_entry(layout, group, room, shell, hole_cells, walk, plan.door, ground_level)
			plan.entrance = entry.get("entrance", {})
			if not entry.is_empty():
				plan.entry = entry.walk
				for c in entry.walk.cells:
					extra_used[c] = true
				# The walk in, where it runs in the room, is one of the room's walks.
				var inner := {"cells": [], "ys": [], "to": int(group[0])}
				for k in (entry.walk.cells as Array).size():
					if room.has(entry.walk.cells[k]):
						inner.cells.append(entry.walk.cells[k])
						inner.ys.append(entry.walk.ys[k])
				plan.walks.append(inner)
		else:
			plan.entrance = _pick_entrance(room, first, plan.door)
		var dome := _dome_cells(layout, room, shell, plan.door, plan.entrance, extra_used)
		plan.dome = _sorted(dome.keys())
		if doors.is_empty() or _leads_out(layout, group, plan.door, [room, shell, dome, extra_used]):
			break
		if i == doors.size() - 1:
			push_warning("%s: every door opens into a closed pocket" % plan.id)
	# Cells of other holes right beside the mound's foot (no kerb stones there).
	var foot := {}
	for c in room.keys() + shell.keys() + (plan.dome as Array):
		foot[c] = true
	var beside := {}
	for p in layout.placements:
		for c: Vector2i in p.cells:
			for d: Vector2i in DIRS:
				if foot.has(c + d) and not foot.has(c):
					beside[c] = true
	plan.beside = _sorted(beside.keys())
	return plan


## The open way into a dug mound and the walk in from the hole before it:
## a straight passage `SHELL` cells long through the room edge nearest that
## hole's cup (never the door), a walk round everything on the surface to
## its mouth, down the passage, and across the room to the first tee.
## {entrance: {cell, dir, cells (room side first)}, walk: {cells, ys, enter}}
## or {} when there is no way (the old walk stays).
static func _plan_entry(layout: ChapterLayout, group: Array, room: Dictionary, shell: Dictionary,
		hole_cells: Dictionary, walk: Dictionary, door: Dictionary, ground_level: int) -> Dictionary:
	var g0 := int(group[0])
	var prev: Dictionary = layout.placements[g0 - 1]
	var con := layout.connector_to(g0)
	if con.is_empty():
		return {}
	var target: Vector2i = (con.cells as Array).back()
	var blocked := hole_cells.duplicate()
	for p in layout.placements:
		for c in p.cells:
			blocked[c] = true
	for c in walk:
		blocked[c] = true
	for c in door.get("cells", []):
		blocked[c] = true
	var cup: Vector2i = prev.cup_cell
	var options: Array = []
	for c in room:
		if hole_cells.has(c) or walk.has(c) or (not door.is_empty() and c == door.cell):
			continue
		for d in DIRS:
			if room.has(c + d):
				continue
			var cells: Array = []
			var ok := true
			for s in range(1, SHELL + 2):
				var q: Vector2i = c + d * s
				# The cell past the passage must be outside the shell too: in
				# a bay of the room the shell runs 3 cells thick, and a door
				# opening into its third cell led nowhere (the run stopped at
				# the hole after the barrow, 1 run seed in 12; 2026-12-21).
				if room.has(q) or blocked.has(q) or (s > SHELL and shell.has(q)):
					ok = false
					break
				if s <= SHELL:
					cells.append(q)
			for q in cells:
				var side := Vector2i(-d.y, d.x)
				if room.has(q + side) or room.has(q - side):
					ok = false
			if ok:
				options.append([absi(c.x - cup.x) + absi(c.y - cup.y), c.x, c.y, d.x, d.y, cells])
	options.sort()
	# Outside: round every hole, the other walks and every mound's walls.
	var outside := blocked.duplicate()
	outside.merge(layout.blocked_extra)
	for k in layout.connectors:
		if int(k.to) != g0:
			for c in k.cells:
				outside[c] = true
	for c in room:
		outside[c] = true
	for c in shell:
		outside[c] = true
	var exits := ChapterLayout._exit_cells(prev, outside)
	var starts := {}
	var enters := {}
	for e in exits:
		starts[e.cell] = e.cost
		enters[e.cell] = e.enter
	for o in options.slice(0, 12):
		var c := Vector2i(o[1], o[2])
		var d := Vector2i(o[3], o[4])
		var pass_cells: Array = o[5]
		var mouth: Vector2i = c + d * (SHELL + 1)
		var out_path := ChapterLayout.find_path_to(starts, {mouth: 0.0}, outside)
		if out_path.path.is_empty():
			continue
		var in_path := ChapterLayout.find_path_to({c: 0.0}, {target: 0.0}, _outside(room, hole_cells, []))
		if in_path.path.is_empty():
			continue
		var cells: Array = []
		cells.append_array(out_path.path)
		var rev := pass_cells.duplicate()
		rev.reverse()
		cells.append_array(rev)
		cells.append_array(in_path.path)
		# Heights: the outside walk eases from the cup to the ground, the
		# passage ramps down to the room floor, then on to the tee.
		var n_out: int = out_path.path.size()
		var y_cup := ChapterLayout.level_y(int(con.level))
		var y_ground := ChapterLayout.level_y(ground_level)
		var y_in := ChapterLayout.level_y(roundi(layout.hole(g0).min_floor_y() / TileCatalog.STEP))
		var y_tee := ChapterLayout.level_y(int(con.get("level_to", con.level)))
		var ys: Array = []
		for k in n_out:
			ys.append(lerpf(y_cup, y_ground, float(k + 1) / n_out))
		for k in rev.size():
			ys.append(lerpf(y_ground, y_in, float(k + 1) / (rev.size() + 1)))
		var n_in: int = in_path.path.size()
		for k in n_in:
			ys.append(lerpf(y_in, y_tee, float(k) / maxf(1.0, n_in - 1)))
		var typed: Array[Vector2i] = []
		typed.assign(cells)
		return {"entrance": {"cell": c, "dir": d, "cells": pass_cells, "open": true},
				"walk": {"cells": typed, "ys": ys, "enter": enters[out_path.path[0]]}}
	return {}


## Cells beyond the shell that the earth dome also covers: pockets between
## its lobes (so it reads as one barrow, not a ring of banks) and a one-cell
## apron for the slope to run out on. Kept off holes, walks and the ground
## in front of the door.
static func _dome_cells(layout: ChapterLayout, room: Dictionary, shell: Dictionary, door: Dictionary,
		entrance: Dictionary = {}, extra_used: Dictionary = {}) -> Dictionary:
	var used := extra_used.duplicate()
	for p in layout.placements:
		for c in p.cells:
			used[c] = true
	for con in layout.connectors:
		for c in con.cells:
			used[c] = true
	var mouths: Array = []
	for w in [door, entrance]:
		if not (w as Dictionary).get("cells", []).is_empty():
			mouths.append((w.cells as Array).back() + w.dir)
	var free := func(c: Vector2i) -> bool:
		if used.has(c):
			return false
		for m: Vector2i in mouths:
			if maxi(absi(c.x - m.x), absi(c.y - m.y)) <= 1:
				return false
		return true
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
	for c in (plan.get("entrance", {}) as Dictionary).get("cells", []):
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
## `next` is the mound the hole after this one is in (dug in from this
## surface), or {}: its walls and the walk into it join this ground.
static func plan_surface(layout: ChapterLayout, mound: Dictionary, k: int, seed_value: int, next: Dictionary = {}) -> Dictionary:
	var h: HoleData = layout.hole(k)
	var cells: Array = layout.placements[k].cells
	var walks: Array = []
	var con := layout.connector_to(k)
	if not con.is_empty():
		walks.append(_walk_of(con))
	var mcells: Array = mound.room + mound.shell
	var mroom: Array = mound.room.duplicate()
	var dcells: Array = (mound.door.get("cells", []) as Array).duplicate()
	if not next.is_empty():
		mcells = mcells + next.room + next.shell
		mroom.append_array(next.room)
		dcells.append_array((next.get("entrance", {}) as Dictionary).get("cells", []))
		var out := layout.connector_to(k + 1)
		if not out.is_empty():
			walks.append(_walk_of(out))
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c in cells + mcells:
		lo = lo.min(Vector2(c))
		hi = hi.max(Vector2(c))
	var sum := Vector3.ZERO
	for c in cells:
		sum += ChapterLayout.cell_centre(c, 0)
	return {
		"kind": "surface", "id": "surface%d" % k, "holes": [k], "seed": seed_value, "sea": layout.theme == "deep",
		"ground_y": h.min_floor_y() - SINK,
		"hole_cells": _sorted(cells), "fill": half_covered(h, cells, h.min_floor_y() - SINK), "walks": walks,
		"mound_cells": _sorted(mcells), "mound_id": mound.id, "next_mound": next.get("id", ""),
		"mound_room": mroom, "mound_floor_y": mound.floor_y,
		"door_cells": dcells,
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
	# y0, y1: where it leaves the green and where it meets the tee's.
	return {"cells": (con.cells as Array).duplicate(), "ys": ys, "to": int(con.to),
			"y0": ChapterLayout.level_y(int(con.level)), "y1": ChapterLayout.level_y(int(con.get("level_to", con.level))),
			"enter": con.enter, "exit": con.exit}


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


## Cells of a green its floor only half covers (cut corners, curves): the
## ground goes on under those, unless the floor dips below `ground_y` there or
## a cup or pipe mouth is in the cell (the ground would cap it). With
## `cut_mouths` those cells are in too: the caller lays their ground with
## `PaletteMesher.cut_quad` round `HoleBuilder._cut_spots`.
static func half_covered(h: HoleData, cells: Array, ground_y: float, cut_mouths := false) -> Array:
	var lay := HoleLayout.new(h)
	var mouths := lay.cup_objects()
	for p in lay.pipes():
		mouths.append_array([p.mouth, p.exit])
	mouths.append(h.cup)
	var fill: Array = []
	for c: Vector2i in _sorted(cells):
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
		if not open or lowest_in_cell(lay, c) < ground_y:
			continue
		if not cut_mouths and mouths.any(func(m: Vector3) -> bool: return absf(m.x - c.x * TileCatalog.CELL) < 1.2 and absf(m.z - c.y * TileCatalog.CELL) < 1.2 and m.y < ground_y + 0.3):
			continue
		fill.append(c)
	return fill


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
## cell past it are clear and that the last cup has a way to in the room.
## The best few, the nearest to that cup first ([] if none).
static func _doors(layout: ChapterLayout, room: Dictionary, shell: Dictionary, hole_cells: Dictionary,
		walk: Dictionary, last: Dictionary) -> Array[Dictionary]:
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
				# The cell past the passage must be outside the shell too: in
				# a bay of the room the shell runs 3 cells thick, and a door
				# opening into its third cell led nowhere (the run stopped at
				# the hole after the barrow, 1 run seed in 12; 2026-12-21).
				if room.has(q) or blocked.has(q) or (s > SHELL and shell.has(q)):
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
	var out: Array[Dictionary] = []
	var inside := _outside(room, blocked, last.cells)
	for o in options:
		var c := Vector2i(o[1], o[2])
		# Reachable from the cup inside the room?
		if not ChapterLayout.find_path_to({cup: 0.0}, {c: 0.0}, inside).path.is_empty():
			out.append({"cell": c, "dir": Vector2i(o[3], o[4]), "cells": o[5]})
			if out.size() >= MAX_DOORS:
				break
	return out


## Can one walk from `door` away from everything placed so far (`walls`: sets
## of cells the new mound takes)? A door in a bay whose mouth the dome closed
## led into a pocket of 3 x 3 cells: nothing could be placed after it, and the
## run stopped there (1 chapter 1 run in 24, at hole 10; 2026-12-24).
static func _leads_out(layout: ChapterLayout, group: Array, door: Dictionary, walls: Array) -> bool:
	var shut := layout.blocked_extra.duplicate()
	for p in layout.placements:
		for q in p.cells:
			shut[q] = true
	for con in layout.connectors:
		if int(con.to) != int(group[0]):   # (its walk in is laid anew, in `walls`)
			for q in con.cells:
				shut[q] = true
	for set_: Dictionary in walls:
		shut.merge(set_)
	var from: Vector2i = (door.cell as Vector2i) + (door.dir as Vector2i) * (SHELL + 1)
	var box := Rect2i(from, Vector2i.ONE)
	for q: Vector2i in shut:
		box = box.expand(q)
	box = box.grow(1)
	var seen := {from: true}
	var open: Array[Vector2i] = [from]
	while not open.is_empty():
		var q: Vector2i = open.pop_back()
		if not box.has_point(q):
			return true
		for d: Vector2i in DIRS:
			if not seen.has(q + d) and not shut.has(q + d):
				seen[q + d] = true
				open.append(q + d)
	return false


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
