class_name ChapterArrangement
extends RefCounted
## Where a chapter's handcrafted holes sit relative to each other (Casey,
## 2026-11-28 design doc, built 2026-12-10): the polished nine are one
## connected course that Casey lays out by hand in the chapter map. Each hole
## gets an offset (cells x and z, height steps y) and a turn (quarter turns,
## the way a tile's r turns); holes may sit at other heights and pass over or
## under each other. Walkways between them are found here, from each cup to
## the next tee, and ramp when the two ends are at different heights.
##
## Saved in the chapter file as
##   "arrangement": [{"offset": [x, y, z], "rot": r}, ...]   one per hole, in play order
## Plain data, no nodes: the chapter map edits it, ChapterLayout plays it.

## Two holes over each other need this much clear height between the top
## of the lower one's floor and the bottom of the upper one's (m). GUESS:
## room for a ball's hop and for walking underneath.
const CLEARANCE := 2.0
## A walkway steeper than this (degrees) is flagged (players can still walk it).
const STEEP_DEG := 25.0
## Stone under each hole's floor: the upper hole's base hangs this far below it.
const BASE := HoleBuilder.BASE_THICKNESS

## [{offset: Vector3i, rot: int}] in play order.
var entries: Array[Dictionary] = []


static func from_array(a: Array) -> ChapterArrangement:
	var out := ChapterArrangement.new()
	for e in a:
		if not (e is Dictionary):
			continue
		var o: Array = e.get("offset", [0, 0, 0])
		if o.size() != 3:
			o = [0, 0, 0]
		out.entries.append({"offset": Vector3i(clampi(int(o[0]), -200, 200), clampi(int(o[1]), -60, 60), clampi(int(o[2]), -200, 200)),
				"rot": posmod(int(e.get("rot", 0)), 4)})
	return out


func to_array() -> Array:
	var out: Array = []
	for e in entries:
		var o: Vector3i = e.offset
		out.append({"offset": [o.x, o.y, o.z], "rot": int(e.rot)})
	return out


func copy() -> ChapterArrangement:
	var c := ChapterArrangement.new()
	for e in entries:
		c.entries.append(e.duplicate())
	return c


## A first arrangement for holes that have none: chained like a random run
## (each tee near the last cup, at its height), none turned.
static func auto(holes: Array) -> ChapterArrangement:
	var out := ChapterArrangement.new()
	var layout := ChapterLayout.new()
	for h in holes:
		var r: Variant = layout.plan_next(h) if h else null
		if r == null:
			out.entries.append({"offset": Vector3i(0, 0, (out.entries.size() + 1) * 20), "rot": 0})
			continue
		layout.add(r)
		out.entries.append({"offset": r.placement.offset, "rot": 0})
	return out


## Everything the chapter map and ChapterLayout need, in the arrangement's
## own space: {holes: [{hole (placed copy), offset, rot, cells, cup_cell,
## cup_level, tee_cell, tee_back, tee_level, ways, walk, low, high}],
## problems: [{text, holes: [indices]}]}. `walk` is the walkway from the hole
## before ({} for the first, or when none was found: the player warps).
## `first`: the play number of the first hole, for the problem texts.
func plan(holes: Array, first := 1) -> Dictionary:
	var out: Array = []
	var problems: Array = []
	for k in mini(holes.size(), entries.size()):
		var h: HoleData = holes[k]
		var e: Dictionary = entries[k]
		var w := ChapterLayout.placed(h, e.offset, int(e.rot))
		var cells := ChapterLayout.footprint(w)
		var td := w.tee_direction()
		var fwd := Vector2i(roundi(td.x), roundi(td.z))
		var t_cell := ChapterLayout._cell_of(w.tee)
		var range_y := height_range(w)
		out.append({"hole": w, "offset": e.offset, "rot": int(e.rot), "cells": cells, "shut": ChapterLayout.shut_sides(w, cells),
				"cup_cell": ChapterLayout._cell_of(w.cup), "cup_level": ChapterLayout._level_of(w.cup),
				"tee_cell": t_cell, "tee_back": t_cell - fwd, "tee_level": ChapterLayout._level_of(w.tee),
				"ways": ChapterLayout.tee_ways(t_cell, fwd, cells), "walk": {}, "low": range_y.x, "high": range_y.y})
	# Holes too close over (or into) each other.
	for a in out.size():
		var ca := {}
		for c in out[a].cells:
			ca[c] = true
		for b in range(a + 1, out.size()):
			var shared := false
			for c in out[b].cells:
				if ca.has(c):
					shared = true
					break
			if not shared:
				continue
			var lo: Dictionary = out[a] if out[a].low <= out[b].low else out[b]
			var hi: Dictionary = out[b] if lo == out[a] else out[a]
			if float(hi.low) - BASE - float(lo.high) < CLEARANCE:
				problems.append({"text": "Holes %d and %d overlap" % [a + first, b + first], "holes": [a, b]})
	# Walkways, in order: round every hole and earlier walkway; failing that,
	# round only the two holes it joins (it then crosses another hole).
	var walls := {}
	for p in out:
		for c in p.cells:
			walls[c] = true
	for k in range(1, out.size()):
		var prev: Dictionary = out[k - 1]
		var cur: Dictionary = out[k]
		var walk := _walk(prev, cur, walls)
		if walk.is_empty():
			var only := {}
			for c in prev.cells + cur.cells:
				only[c] = true
			walk = _walk(prev, cur, only)
			if not walk.is_empty():
				problems.append({"text": "Walk %d to %d crosses another hole" % [k + first - 1, k + first], "holes": [k - 1, k]})
		if walk.is_empty():
			problems.append({"text": "No walkway from %d to %d (players warp)" % [k + first - 1, k + first], "holes": [k - 1, k]})
			continue
		walk.from = k - 1
		walk.to = k
		cur.walk = walk
		for c in walk.cells:
			walls[c] = true
		var rise := absf(ChapterLayout.level_y(int(walk.level_to)) - ChapterLayout.level_y(int(walk.level)))
		var run := ((walk.cells as Array).size() + 1) * TileCatalog.CELL
		if rad_to_deg(atan2(rise, run)) > STEEP_DEG:
			problems.append({"text": "Walk %d to %d is steep" % [k + first - 1, k + first], "holes": [k - 1, k]})
	return {"holes": out, "problems": problems}


static func _walk(prev: Dictionary, cur: Dictionary, blocked: Dictionary) -> Dictionary:
	var exits := ChapterLayout._exit_cells(prev, blocked)
	if exits.is_empty():
		return {}
	var starts := {}
	var enters := {}
	for e in exits:
		starts[e.cell] = e.cost
		enters[e.cell] = e.enter
	var found := ChapterLayout.find_path_to(starts, cur.ways, blocked)
	var path: Array[Vector2i] = found.path
	if path.is_empty():
		return {}
	return {"level": int(prev.cup_level), "level_to": int(cur.tee_level), "cells": path,
			"enter": enters[path[0]], "exit": cur.tee_cell}


## Lowest and highest floor of a hole (m): tiles (a ramp's top too) and small floor.
static func height_range(h: HoleData) -> Vector2:
	var lo := INF
	var hi := -INF
	for t in h.tiles:
		var y := int(t.y) * TileCatalog.STEP
		lo = minf(lo, y)
		hi = maxf(hi, y + (TileCatalog.STEP if String(t.t).contains("ramp") else 0.0))
	for q in h.sculpt:
		for v in q.h:
			lo = minf(lo, float(v))
			hi = maxf(hi, float(v))
	if lo == INF:
		return Vector2.ZERO
	return Vector2(lo, hi)


## Put each hole on the course terrace marked for it (Course plan; a
## terrace or the chamber whose `hole` is the hole's play number, 10-18 for
## slots 0-8): turned so tee-to-cup runs the terrace's forward way, centred on
## it, its lowest floor on the terrace's height. Holes with no terrace keep
## the entry in `keep` (or sit at the origin). `first_number`: the number of
## slot 0. `only`: just these slots ([] = all); the others keep their entry.
static func fit_to_course(holes: Array, plan: Dictionary, keep: ChapterArrangement = null, first_number := 10, only := []) -> ChapterArrangement:
	var out := ChapterArrangement.new()
	var spots := terraces(plan)
	for k in holes.size():
		var h: HoleData = holes[k]
		var old: Dictionary = keep.entries[k] if keep and k < keep.entries.size() else {"offset": Vector3i.ZERO, "rot": 0}
		var s: Variant = spots.get(first_number + k, null)
		if h == null or s == null or not (only.is_empty() or only.has(k)):
			out.entries.append(old.duplicate())
			continue
		var yaw := float(s.yaw)
		if s.kind == "chamber":
			out.entries.append(_fit_chamber(h, s))
			continue
		var fwd := Vector2(-sin(yaw), -cos(yaw))
		var best := -INF
		var pick := {}
		for r in 4:
			var w := ChapterLayout.placed(h, Vector3i.ZERO, r)
			var run := Vector2(w.cup.x - w.tee.x, w.cup.z - w.tee.z)
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			for c in ChapterLayout.footprint(w):
				lo = Vector2(minf(lo.x, c.x), minf(lo.y, c.y))
				hi = Vector2(maxf(hi.x, c.x), maxf(hi.y, c.y))
			var score := run.normalized().dot(fwd) if run.length() > 0.01 else 0.0
			if score > best:
				best = score
				pick = {"r": r, "mid": (lo + hi) * TileCatalog.CELL / 2.0, "low": w.min_floor_y()}
		var p: Vector3 = s.pos
		var o := Vector3i(roundi((p.x - pick.mid.x) / TileCatalog.CELL), roundi(p.y / TileCatalog.STEP) - roundi(float(pick.low) / TileCatalog.STEP),
				roundi((p.z - pick.mid.y) / TileCatalog.CELL))
		out.entries.append({"offset": o, "rot": int(pick.r)})
	return out


## The boss hole on its chamber (2026-12-18): the hole's north turned to the
## marker's forward, the middle of its room floor (plaza cells: the fight
## field, not the victory lane running away from it) on the marker, and its
## tee floor at the marker's height (the lane runs downhill below it).
static func _fit_chamber(h: HoleData, s: Dictionary) -> Dictionary:
	var r := posmod(roundi(float(s.yaw) / (PI / 2.0)), 4)
	var w := ChapterLayout.placed(h, Vector3i.ZERO, r)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for t in w.tiles:
		if t.t == "plaza" or t.t == "room_cup":
			lo = Vector2(minf(lo.x, t.x), minf(lo.y, t.z))
			hi = Vector2(maxf(hi.x, t.x), maxf(hi.y, t.z))
	if lo.x == INF:
		for c in ChapterLayout.footprint(w):
			lo = Vector2(minf(lo.x, c.x), minf(lo.y, c.y))
			hi = Vector2(maxf(hi.x, c.x), maxf(hi.y, c.y))
	var mid := (lo + hi) * TileCatalog.CELL / 2.0
	var p: Vector3 = s.pos
	return {"offset": Vector3i(roundi((p.x - mid.x) / TileCatalog.CELL), roundi(p.y / TileCatalog.STEP) - roundi(w.tee.y / TileCatalog.STEP),
			roundi((p.z - mid.y) / TileCatalog.CELL)), "rot": r}


## The course's hole spots by hole number (terraces and the chamber).
static func terraces(plan: Dictionary) -> Dictionary:
	var out := {}
	for s in plan.get("shapes", []):
		if (s.kind == "terrace" or s.kind == "chamber") and int(s.hole) > 0:
			out[int(s.hole)] = s
	return out


## The cells of a hole that lie past its terrace's edge (their middle is
## outside). `cells` are the hole's own when `xf` (hole space to course space,
## Course.placement_xf) is given, else course cells.
static func cells_off(cells: Array, terrace: Dictionary, xf := Transform3D.IDENTITY) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var to_local := Transform3D(Basis(Vector3.UP, float(terrace.yaw)), terrace.pos as Vector3).affine_inverse()
	var half: Vector2 = (terrace.size as Vector2) / 2.0 + Vector2(0.01, 0.01)
	for c: Vector2i in cells:
		var p := to_local * (xf * Vector3(c.x * TileCatalog.CELL, 0, c.y * TileCatalog.CELL))
		if absf(p.x) > half.x or absf(p.z) > half.y:
			out.append(c)
	return out
