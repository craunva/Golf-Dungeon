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
## Most path searches spent on one hole's spot.
const MAX_TRIES := 40
## Extra cost (in cells of walking) of reaching the tee from its side rather
## than from behind it, and of each turn in a walkway.
const SIDE_COST := 1.5
const TURN_COST := 0.4
## Walkways may leave from any free cell beside the last hole up to this many
## cells further from its cup than the nearest one.
const EXIT_SLACK := 1.5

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
##
## Spots are judged by the real walk (2026-12-03: picking the spot nearest
## as the crow flies sometimes sent the walkway all the way round the new
## hole when its tee faced the last cup). The walkway may reach the tee cell
## from behind (preferred) or from either side, never across the fairway.
func plan_next(h: HoleData) -> Variant:
	var local_cells := footprint(h)
	var tee_dir := h.tee_direction()
	var t_cell := _cell_of(h.tee)
	var fwd := Vector2i(roundi(tee_dir.x), roundi(tee_dir.z))
	var t_back := t_cell - fwd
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
	# Where the walk may start: free cells beside the last hole near its cup.
	var exits := _exit_cells(prev, walls)
	if exits.is_empty():
		return null
	var starts := {}
	var enters := {}
	for e in exits:
		starts[e.cell] = e.cost
		enters[e.cell] = e.enter
	var s: Vector2i = exits[0].cell
	var dy: int = int(prev.cup_level) - _level_of(h.tee)
	# Ways onto the tee cell (in the hole's own cells) and what each costs on
	# top of the walk: from behind is free, from a side a little.
	var side := Vector2i(-fwd.y, fwd.x)
	var own := {}
	for c in local_cells:
		own[c] = true
	var ways := {}
	for w in [[t_back, 0.0], [t_cell + side, SIDE_COST], [t_cell - side, SIDE_COST]]:
		if not own.has(w[0]):
			ways[w[0]] = w[1]
	if ways.is_empty():
		return null
	for radius in SEARCH_RADII:
		var tried := 0
		var spots: Array = []
		for tx in range(s.x - radius, s.x + radius + 1):
			for tz in range(s.y - radius, s.y + radius + 1):
				var o := Vector2i(tx, tz) - t_cell
				if _fits(local_cells, o, near):
					# No walk can be shorter than this (the tee is one step past it).
					var lb := INF
					for e in exits:
						lb = minf(lb, maxi(absi(tx - e.cell.x) + absi(tz - e.cell.y) - 1, 0) + e.cost)
					spots.append([lb, tx, tz])
		spots.sort()
		var best: Variant = null
		var best_cost := INF
		for sp in spots:
			if float(sp[0]) >= best_cost or tried >= MAX_TRIES:
				break
			var o := Vector2i(sp[1], sp[2]) - t_cell
			var blocked := walls.duplicate()
			for c in local_cells:
				blocked[c + o] = true
			var targets := {}
			for w in ways:
				targets[w + o] = ways[w]
			tried += 1
			var found := find_path_to(starts, targets, blocked)
			var path: Array[Vector2i] = found.path
			if path.size() < MIN_WALK or found.cost >= best_cost:
				continue
			best_cost = found.cost
			best = [o, path]
		if best != null:
			var o: Vector2i = best[0]
			var con := {"from": placements.size() - 1, "to": placements.size(), "level": int(prev.cup_level),
					"cells": best[1], "enter": enters[(best[1] as Array)[0]], "exit": t_cell + o}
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


## Where a walkway may leave hole `p`: free cells beside its footprint near
## the cup, nearest first: [{cell, enter (the hole cell beside it), cost
## (cells further from the cup than the nearest)}]. Several, so the walk can
## leave on whichever side of the cup the next hole is (the nearest alone
## sometimes sent it round the cup's far side).
static func _exit_cells(p: Dictionary, walls: Dictionary) -> Array:
	var cup: Vector2i = p.cup_cell
	var found := {}
	for c in p.cells:
		for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
			var n: Vector2i = c + d
			if walls.has(n):
				continue
			# Leaving straight out of the cup's own cell wins ties.
			var dist := Vector2(n - cup).length() + (0.0 if c == cup else 0.01)
			if not found.has(n) or dist < found[n].dist:
				found[n] = {"cell": n, "enter": c, "dist": dist}
	var out: Array = found.values()
	if out.is_empty():
		return out
	out.sort_custom(func(a, b): return a.dist < b.dist or (a.dist == b.dist and [a.cell.x, a.cell.y] < [b.cell.x, b.cell.y]))
	var nearest: float = out[0].dist
	var keep: Array = []
	for e in out:
		if e.dist - nearest <= EXIT_SLACK:
			keep.append({"cell": e.cell, "enter": e.enter, "cost": e.dist - nearest})
	return keep


## Shortest 4-way walk from `a` to `b` round `blocked` (both ends included),
## preferring fewer turns. Empty if there is none near.
static func find_path(a: Vector2i, b: Vector2i, blocked: Dictionary) -> Array[Vector2i]:
	return find_path_to({a: 0.0}, {b: 0.0}, blocked).path


## The cheapest walk from any of `starts` to any of `targets` (both {cell:
## extra cost}) round `blocked`: {path: cells from start to target (empty if
## none), cost: steps plus turns plus both extras}. Turns cost a little so
## walkways run straight. Searches a box round the ends with an 8 cell margin.
static func find_path_to(starts: Dictionary, targets: Dictionary, blocked: Dictionary) -> Dictionary:
	var out: Array[Vector2i] = []
	var none := {"path": out, "cost": INF}
	if starts.is_empty() or targets.is_empty():
		return none
	var a: Vector2i = starts.keys()[0]
	var lo := a
	var hi := a
	for t in starts.keys() + targets.keys():
		lo = Vector2i(mini(lo.x, t.x), mini(lo.y, t.y))
		hi = Vector2i(maxi(hi.x, t.x), maxi(hi.y, t.y))
	lo -= Vector2i(8, 8)
	hi += Vector2i(8, 8)
	var dirs := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	# Dijkstra over (cell, heading).
	var dist := {}
	var came := {}
	var open: Array = []
	for st in starts:
		if not blocked.has(st):
			open.append([float(starts[st]), st, -1])
			dist[[st, -1]] = float(starts[st])
	var end_key: Variant = null
	var end_cost := INF
	while not open.is_empty():
		var bi := 0
		for i in open.size():
			if open[i][0] < open[bi][0]:
				bi = i
		var cur: Array = open[bi]
		open.remove_at(bi)
		if cur[0] >= end_cost:
			break
		var cell: Vector2i = cur[1]
		var head: int = cur[2]
		var key := [cell, head]
		if cur[0] > dist.get(key, INF):
			continue
		if targets.has(cell) and not blocked.has(cell):
			var total: float = cur[0] + float(targets[cell])
			if total < end_cost:
				end_cost = total
				end_key = key
			continue
		for di in 4:
			var n: Vector2i = cell + dirs[di]
			if n.x < lo.x or n.y < lo.y or n.x > hi.x or n.y > hi.y or blocked.has(n):
				continue
			var cost: float = cur[0] + 1.0 + (TURN_COST if head >= 0 and head != di else 0.0)
			var nk := [n, di]
			if cost < dist.get(nk, INF):
				dist[nk] = cost
				came[nk] = key
				open.append([cost, n, di])
	if end_key == null:
		return none
	var k: Variant = end_key
	while k != null:
		out.push_front(k[0])
		k = came.get(k, null)
	return {"path": out, "cost": end_cost}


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
