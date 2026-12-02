class_name ChapterLayout
extends RefCounted
## Where a chapter's holes sit in one world space, and the walkways between
## them (2026-12-02: a run's 9 holes are one connected space; the party walks
## from each cup to the next tee instead of loading a new scene). Plain data
## like RunState, no nodes: ChapterStage builds the part near the party.
##
## Placing a hole copies it into world space by whole cells and height steps
## (`shifted`), so a placed hole is still an ordinary HoleData and the ball,
## combat, planner and builder all keep working in world coordinates. A copy
## never turns (generated holes all start facing north); `rot` is in the data
## for a later dungeon generator that turns rooms (it would rotate the hole
## data the way HoleEdit.rotate_clip turns a selection).
##
## Today's planner chains the holes: the next tee goes near the last cup,
## at the cup's height, with a flat walkway between (plan_next). A dungeon
## generator (hole rooms plus corridors, themed, the cozy crypt first) can
## fill `placements` and `connectors` itself instead; nothing that builds or
## plays the chapter cares how they were chosen.
##
## Who changes it: the RunDirector (solo, co-op host). Clients get copies
## (to_dict plus each hole's own JSON) when the host starts a hole.

## Empty cells kept between two holes' footprints (a ball flying off an open
## edge should not land on the next hole; corridors run through the gap).
const HOLE_GAP := 2
## How far from the last cup the next tee may go (cells), widened if boxed in.
const SEARCH_RADII := [9, 16, 30]
## A walkway is at least this many cells long.
const MIN_WALK := 2
## Candidate spots tried with a full path search before widening.
const MAX_TRIES := 40

## Theme id for walkways and later dungeon dressing (HoleTheme.get_theme).
var theme := "dungeon"
## One per placed hole, in play order:
## {offset: Vector3i (cells x, height steps y, cells z), rot: 0 (quarter turns),
##  cells: Array[Vector2i] (world footprint), cup_cell, cup_level, tee_cell, tee_back}
var placements: Array[Dictionary] = []
## One per walkway, joining hole `from` to hole `to`:
## {from, to, level (height step), cells: Array[Vector2i] (walkway cells in
##  order), enter: Vector2i (the hole cell it leaves), exit: Vector2i (the tee cell it reaches)}
var connectors: Array[Dictionary] = []
## Placed holes by index, in world space (host: as made; clients: rebuilt
## from `sources`). Not in to_dict.
var holes := {}
## Each placed hole's own JSON before shifting, by index (what the host sends:
## the strict loader refuses coordinates far from the origin).
var sources := {}


func size() -> int:
	return placements.size()


func hole(i: int) -> HoleData:
	return holes.get(i, null)


## The walkway that leads to hole `i` (empty for the first hole).
func connector_to(i: int) -> Dictionary:
	for c in connectors:
		if int(c.to) == i:
			return c
	return {}


## Floor height of a walkway (metres).
static func level_y(level: int) -> float:
	return level * TileCatalog.STEP


static func cell_centre(c: Vector2i, level: int) -> Vector3:
	return Vector3(c.x * TileCatalog.CELL, level_y(level), c.y * TileCatalog.CELL)


## The walk from hole `i - 1`'s cup to hole `i`'s tee, as floor points (for
## the desktop camera's walk and tests). Empty for the first hole.
func walk_points(i: int) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	var c := connector_to(i)
	if c.is_empty() or hole(i - 1) == null or hole(i) == null:
		return pts
	pts.append(hole(i - 1).cup)
	for cell in c.cells:
		pts.append(cell_centre(cell, int(c.level)))
	pts.append(hole(i).tee)
	return pts


# ---------------------------------------------------------------- placing

## A copy of `h` moved by whole cells (x, z) and height steps (y). Bypasses
## the loader's size cap on purpose (a chapter spreads far from the origin).
static func shifted(h: HoleData, o: Vector3i) -> HoleData:
	var w := h.duplicate_hole()
	w.id = h.id
	var dy := o.y * TileCatalog.STEP
	var fine := Sculpt.PER_CELL
	for list in [w.tiles, w.objects, w.open_edges, w.rails]:
		for e in list:
			e.x = int(e.x) + o.x
			e.y = int(e.y) + o.y
			e.z = int(e.z) + o.z
	for ob in w.objects:
		var params: Dictionary = ob.get("params", {})
		if params.has("base"):
			params.base = float(params.base) + dy
	for q in w.sculpt:
		q.x = int(q.x) + o.x * fine
		q.z = int(q.z) + o.z * fine
		var hs: Array = q.h
		for k in hs.size():
			hs[k] = float(hs[k]) + dy
	for e in w.sculpt_rails:
		e.x = int(e.x) + o.x * fine
		e.z = int(e.z) + o.z * fine
	w.refresh()
	return w


## The cells a hole covers (tiles and small floor), xz only.
static func footprint(h: HoleData) -> Array[Vector2i]:
	var seen := {}
	for c in HoleLayout.new(h).cells2:
		seen[c] = true
	var fine := Sculpt.PER_CELL
	for q in h.sculpt:
		seen[Vector2i(floori((int(q.x) + fine / 2) / float(fine)), floori((int(q.z) + fine / 2) / float(fine)))] = true
	var out: Array[Vector2i] = []
	out.assign(seen.keys())
	return out


static func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))


static func _level_of(p: Vector3) -> int:
	return roundi(p.y / TileCatalog.STEP)


## Where hole `h` (its own coordinates) goes next, without changing anything:
## {hole: the world copy, placement, connector (empty for the first hole),
##  source: h's JSON}. Pure, so the director runs it on its thread on a
## copy(). Null if no spot was found (never seen: the search widens to 30 cells).
func plan_next(h: HoleData) -> Variant:
	var local_cells := footprint(h)
	var tee_dir := h.tee_direction()
	var t_cell := _cell_of(h.tee)
	var t_back := t_cell - Vector2i(roundi(tee_dir.x), roundi(tee_dir.z))
	if placements.is_empty():
		return _result(h, Vector3i.ZERO, local_cells, t_cell, t_back, {})
	var prev: Dictionary = placements[-1]
	var walls := {}       # every placed hole's cells: walkways go round them
	var near := {}        # ... grown by HOLE_GAP: no new hole cell may go here
	for p in placements:
		for c in p.cells:
			walls[c] = true
			for dx in range(-HOLE_GAP, HOLE_GAP + 1):
				for dz in range(-HOLE_GAP, HOLE_GAP + 1):
					near[c + Vector2i(dx, dz)] = true
	for k in connectors:
		for c in k.cells:
			walls[c] = true
			near[c] = true
	var start := _exit_cell(prev, walls)
	if start.is_empty():
		return null
	var s: Vector2i = start.cell
	var dy: int = int(prev.cup_level) - _level_of(h.tee)
	for radius in SEARCH_RADII:
		var spots: Array = []
		for bx in range(s.x - radius, s.x + radius + 1):
			for bz in range(s.y - radius, s.y + radius + 1):
				var b := Vector2i(bx, bz)
				if walls.has(b):
					continue
				var o := b - t_back
				if _fits(local_cells, o, near):
					var d := absi(b.x - s.x) + absi(b.y - s.y)
					spots.append([d if d >= MIN_WALK else 100 + MIN_WALK - d, bx, bz])
		spots.sort()
		for i in mini(spots.size(), MAX_TRIES):
			var b := Vector2i(spots[i][1], spots[i][2])
			var o := b - t_back
			var blocked := walls.duplicate()
			for c in local_cells:
				blocked[c + o] = true
			var path := find_path(s, b, blocked)
			if path.size() < MIN_WALK:
				continue
			var con := {"from": placements.size() - 1, "to": placements.size(), "level": int(prev.cup_level),
					"cells": path, "enter": start.enter, "exit": t_cell + o}
			return _result(h, Vector3i(o.x, dy, o.y), local_cells, t_cell, t_back, con)
	return null


func _result(h: HoleData, o: Vector3i, local_cells: Array[Vector2i], t_cell: Vector2i, t_back: Vector2i, con: Dictionary) -> Dictionary:
	var w := shifted(h, o) if o != Vector3i.ZERO else h.duplicate_hole()
	w.id = h.id
	var o2 := Vector2i(o.x, o.z)
	var cells: Array[Vector2i] = []
	for c in local_cells:
		cells.append(c + o2)
	var place := {"offset": o, "rot": 0, "cells": cells, "cup_cell": _cell_of(w.cup), "cup_level": _level_of(w.cup),
			"tee_cell": t_cell + o2, "tee_back": t_back + o2}
	return {"hole": w, "placement": place, "connector": con, "source": h.to_json()}


## Keep a plan_next result (in order).
func add(result: Dictionary) -> void:
	var i := placements.size()
	placements.append(result.placement)
	if not (result.connector as Dictionary).is_empty():
		connectors.append(result.connector)
	holes[i] = result.hole
	sources[i] = result.source


## Plan and keep `h` as the next hole; returns its world copy (or null).
func place_next(h: HoleData) -> HoleData:
	var r: Variant = plan_next(h)
	if r == null:
		return null
	add(r)
	return r.hole


func _fits(local_cells: Array[Vector2i], o: Vector2i, near: Dictionary) -> bool:
	for c in local_cells:
		if near.has(c + o):
			return false
	return true


## Where a walkway leaves hole `p`: the free cell beside its footprint
## nearest the cup. {cell, enter (the hole cell beside it)} or empty.
static func _exit_cell(p: Dictionary, walls: Dictionary) -> Dictionary:
	var cup: Vector2i = p.cup_cell
	var best := {}
	var best_d := INF
	for c in p.cells:
		for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
			var n: Vector2i = c + d
			if walls.has(n):
				continue
			# Nearest the cup; leaving straight out of the cup's own cell wins ties.
			var dist := Vector2(n - cup).length() + (0.0 if c == cup else 0.01)
			if dist < best_d or (is_equal_approx(dist, best_d) and [n.x, n.y] < [best.cell.x, best.cell.y]):
				best_d = dist
				best = {"cell": n, "enter": c}
	return best


## Shortest 4-way walk from `a` to `b` round `blocked` (both ends included),
## preferring fewer turns. Empty if there is none near.
static func find_path(a: Vector2i, b: Vector2i, blocked: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if blocked.has(a) or blocked.has(b):
		return out
	var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y)) - Vector2i(8, 8)
	var hi := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y)) + Vector2i(8, 8)
	var dirs := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	# Dijkstra over (cell, heading); turns cost a little so walkways run straight.
	var dist := {}
	var came := {}
	var open: Array = [[0.0, a, -1]]
	dist[[a, -1]] = 0.0
	var end_key: Variant = null
	while not open.is_empty():
		var bi := 0
		for i in open.size():
			if open[i][0] < open[bi][0]:
				bi = i
		var cur: Array = open[bi]
		open.remove_at(bi)
		var cell: Vector2i = cur[1]
		var head: int = cur[2]
		var key := [cell, head]
		if cur[0] > dist.get(key, INF):
			continue
		if cell == b:
			end_key = key
			break
		for di in 4:
			var n: Vector2i = cell + dirs[di]
			if n.x < lo.x or n.y < lo.y or n.x > hi.x or n.y > hi.y or blocked.has(n):
				continue
			var cost: float = cur[0] + 1.0 + (0.4 if head >= 0 and head != di else 0.0)
			var nk := [n, di]
			if cost < dist.get(nk, INF):
				dist[nk] = cost
				came[nk] = key
				open.append([cost, n, di])
	if end_key == null:
		return out
	var k: Variant = end_key
	while k != null:
		out.push_front(k[0])
		k = came.get(k, null)
	return out


# ---------------------------------------------------------------- copies

## A copy for a thread (plan_next reads placements and connectors only).
func copy() -> ChapterLayout:
	var c := ChapterLayout.new()
	c.theme = theme
	c.placements = placements.duplicate(true)
	c.connectors = connectors.duplicate(true)
	return c


func to_dict() -> Dictionary:
	var ps: Array = []
	for p in placements:
		var o: Vector3i = p.offset
		ps.append({"offset": [o.x, o.y, o.z], "rot": int(p.get("rot", 0))})
	var cs: Array = []
	for c in connectors:
		var cells: Array = []
		for v in c.cells:
			cells.append([v.x, v.y])
		cs.append({"from": c.from, "to": c.to, "level": c.level, "cells": cells,
				"enter": [c.enter.x, c.enter.y], "exit": [c.exit.x, c.exit.y]})
	return {"theme": theme, "placements": ps, "connectors": cs}


## Rebuild from to_dict(), keeping holes this copy already had.
func merge_dict(d: Dictionary) -> void:
	theme = String(d.get("theme", "dungeon"))
	placements.clear()
	for p in d.get("placements", []):
		var o: Array = p.offset
		placements.append({"offset": Vector3i(int(o[0]), int(o[1]), int(o[2])), "rot": int(p.get("rot", 0))})
	connectors.clear()
	for c in d.get("connectors", []):
		var cells: Array[Vector2i] = []
		for v in c.cells:
			cells.append(Vector2i(int(v[0]), int(v[1])))
		connectors.append({"from": int(c.from), "to": int(c.to), "level": int(c.level), "cells": cells,
				"enter": Vector2i(int(c.enter[0]), int(c.enter[1])), "exit": Vector2i(int(c.exit[0]), int(c.exit[1]))})


## Client: a hole's own JSON arrived; place it with its offset.
func add_source(i: int, json: String) -> bool:
	if holes.has(i) or i >= placements.size():
		return holes.has(i)
	var h := HoleData.from_json(json)
	if h == null:
		return false
	var o: Vector3i = placements[i].offset
	var w := shifted(h, o) if o != Vector3i.ZERO else h
	w.id = h.id
	holes[i] = w
	sources[i] = json
	return true


static func from_dict(d: Dictionary) -> ChapterLayout:
	var c := ChapterLayout.new()
	c.merge_dict(d)
	return c
