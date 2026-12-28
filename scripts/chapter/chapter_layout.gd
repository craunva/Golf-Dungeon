class_name ChapterLayout
extends RefCounted
## Where a chapter's holes sit in one world space, and the walkways between
## them (2026-12-02: a run's 9 holes are one connected space; the party walks
## from each cup to the next tee instead of loading a new scene). Plain data
## like RunState, no nodes: ChapterStage builds the part near the party.
##
## Placing a hole copies it into world space by whole cells and height steps
## (`shifted`), turned first by quarter turns where a chapter's hand
## arrangement says so (`placed`), so a placed hole is still an ordinary
## HoleData and the ball, combat, planner and builder all keep working in
## world coordinates. Generated holes are never turned.
##
## A chapter's handcrafted holes can be arranged by hand in the chapter map
## (2026-12-10, ChapterArrangement): `arranged` then holds where each sits in
## the arrangement's own space plus the walkways between them. The first
## arranged hole places the whole block (searched like any next hole, so the
## walk from the last random hole stays short), and every later arranged hole
## goes exactly where Casey put it, relative to the block.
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
## Cells of path for every metre a forest path climbs, where there is room.
const CLIMB_CELLS := 1.25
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
## {from, to, level (height step where it starts), level_to (where it ends;
##  arranged holes can sit at other heights, the walkway then ramps), cells:
##  Array[Vector2i] (walkway cells in order), enter: Vector2i (the hole cell it
##  leaves), exit: Vector2i (the tee cell it reaches)}
var connectors: Array[Dictionary] = []
## Hand-arranged holes by play index (ChapterArrangement.plan entries, in the
## arrangement's own space): {offset, rot, cells, cup_cell, cup_level,
## tee_cell, tee_back, tee_level, ways, walk}. Empty: holes are chained.
var arranged := {}
## Where the arranged block went in the world (set when its first hole is placed).
var block := Vector3i.ZERO
var block_set := false
## Placed holes by index, in world space (host: as made; clients: rebuilt
## from `sources`). Not in to_dict.
var holes := {}
## Each placed hole's own JSON before shifting, by index (what the host sends:
## the strict loader refuses coordinates far from the origin).
var sources := {}
## Generated scenery (prototype 2026-12-11, MoundPlan): play indices of holes
## that share one burial mound, e.g. [[0, 1, 2]]. When a group's last hole is
## placed, its mound is planned round the group; the hole after it goes
## outside on the surface, its walkway out through the mound's door.
var mound_groups: Array = []
## The planned scenery, in order: MoundPlan entries ("mound", "surface").
var scenery: Array[Dictionary] = []
## Cells walkways may not cross (mound walls, the door left open) and cells
## no later hole may cover (a mound and round it), from the scenery.
var blocked_extra := {}
var near_extra := {}
## Play index -> height step its lowest floor must sit at (the surface).
var ground_levels := {}
## Play index -> height step the first hole of a dug-in mound sits at (the
## surface minus MoundPlan.RISE_STEPS), and the cells every hole of that
## group keeps off (all that's placed, grown so the mound never covers it).
var dig_levels := {}
var reserve := {}
## A forest chapter (The Longest Night, ChapterDef.scenery "forest"): every
## hole out of doors on one forest floor, a ForestPlan entry round each
## instead of mounds. `forest_level` is that floor's height step (the first
## hole's lowest floor), `forest_last` the run's last hole (its ground is
## planned at once, no hole follows it), `forest_owned` the cells that have
## forest ground already.
var forest := false
var forest_level := 0
var forest_last := -1
## The first hole that stands in the village of Holly Haven (the handcrafted
## back nine, step 5): from there each forest entry has a house and village
## things (ForestPlan `village`). -1 = forest all the way.
var village_from := -1
var forest_owned := {}
## Wreck Reef (chapter 2, ChapterDef.scenery "reef"): every hole on its own
## floating rock, a ReefPlan entry each, planned as the hole is placed.
var reef := false
## The Club Forge's Old Workings (chapter 5, scenery "forge"): `reef` too, its
## rocks built as basalt standing in a molten lake (ForgeBuilder, ForgeFar).
var forge := false
## The handcrafted holes' course backdrop (Course id, ChapterDef.course): when
## the arranged block is placed, a "course" scenery entry puts the course at
## the block's origin (its space is the arrangement's space).
var course := ""
## The arranged holes' theme when it is not `theme` ("" = the same), and the
## play index they start at (ChapterDef.course_theme; chapter 2: the reef at
## night, then the fleet at dawn above the cloud). The two halves are two
## places: nothing of one is shown while the other is played, no walkway
## joins them, and the party is set down on the first arranged tee
## (`theme_of`, `same_side`; ChapterStage and main go by them).
var block_theme := ""
var block_from := -1
## Built scenery per entry id (MoundBuilder.build results), kept while the
## run lasts so a mound is built once. Not in to_dict or copy.
var scenery_built := {}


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
	var cells: Array = c.cells
	for k in cells.size():
		var p := cell_centre(cells[k], 0)
		p.y = walk_height(c, k)
		pts.append(p)
	pts.append(hole(i).tee)
	return pts


## Floor height (m) of walkway cell `k` of connector `c`: flat at `level`, or
## an even ramp from `level` at the hole it leaves to `level_to` at the tee.
static func walk_height(c: Dictionary, k: int) -> float:
	if c.has("ys") and k < (c.ys as Array).size():
		return float(c.ys[k])   # a walk out of a mound: set per cell (out_of_mound)
	var y0 := level_y(int(c.level))
	var y1 := level_y(int(c.get("level_to", c.level)))
	var n: int = (c.cells as Array).size()
	return lerpf(y0, y1, float(k + 1) / float(n + 1))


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
	for e in w.snow:
		e.x = int(e.x) + o.x * fine
		e.z = int(e.z) + o.z * fine
	w.refresh()
	return w


## A copy of `h` turned by `rot` quarter turns about its own origin (the
## same way a tile's r turns: north to west, like HoleEdit.rotate_clip), then
## moved by `o`. rot 0 is plain `shifted`.
static func placed(h: HoleData, o: Vector3i, rot: int) -> HoleData:
	var r := posmod(rot, 4)
	if r == 0:
		if o == Vector3i.ZERO:
			var same := h.duplicate_hole()
			same.id = h.id
			return same
		return shifted(h, o)
	var ed := HoleEdit.new(h.duplicate_hole())
	var big := Vector2i(1 << 12, 1 << 12)
	var clip := HoleEdit.rotate_clip(ed.clip_from(ed.select_box(-big, big), Vector2i.ZERO), r)
	var turned := HoleEdit.clip_hole(clip)
	var w := h.duplicate_hole()
	w.id = h.id
	w.tiles = turned.tiles
	w.objects = turned.objects
	w.open_edges = turned.open_edges
	w.rails = turned.rails
	w.sculpt = turned.sculpt
	w.sculpt_rails = turned.sculpt_rails
	w.snow = SnowField.turned(h.snow, r)
	w.refresh()
	return shifted(w, o) if o != Vector3i.ZERO else w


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


const DIRS4: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

## Sides of a hole's cells its floor does not reach (the outer side of a
## curve, a cut corner, behind a banked wall): {[cell, dir]: true}. A walk
## that left there began with a gap too wide to step over (2026-12-24).
static func shut_sides(h: HoleData, cells: Array) -> Dictionary:
	var out := {}
	var lay := HoleLayout.new(h)
	var banks := HoleBuilder.bank_cuts(h, lay)
	for c: Vector2i in cells:
		var ti := lay.tile_at_point(Vector2(c) * TileCatalog.CELL)
		var tile: Dictionary = h.tiles[ti] if ti >= 0 else {}
		var def: Dictionary = TileCatalog.get_def(String(tile.t)) if ti >= 0 else {}
		var arc := TileCatalog.curve_arc(def)
		var cut := HoleBuilder.floor_cut(def)
		for d in DIRS4:
			var p := (Vector2(c) + Vector2(d) * 0.46) * TileCatalog.CELL
			var bare := is_nan(lay.floor_at(p))
			if ti >= 0 and not bare:
				var q := TileCatalog.rotate_point(p - Vector2(tile.x, tile.z) * TileCatalog.CELL, -int(tile.r))
				if not arc.is_empty():
					bare = q.distance_to(arc.centre) > float(arc.radius)
				elif not cut.is_empty():
					bare = Geometry2D.segment_intersects_segment(q, cut.keep, cut.a, cut.b) != null
			for b in banks:
				bare = bare or HoleBuilder.behind_bank(b, c, p)
			if bare:
				out[[c, d]] = true
	return out


static func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))


static func _level_of(p: Vector3) -> int:
	return roundi(p.y / TileCatalog.STEP)


## Where hole `h` (its own coordinates) goes next, without changing anything:
## {hole: the world copy, placement, connector (empty for the first hole),
##  source: h's JSON}. Pure, so the director runs it on its thread on a
## copy(). Null if no spot was found, unless `force`: then the hole goes out
## past everything placed, with no walkway (the party is set down on its tee),
## so a run never stops for want of room.
##
## Spots are judged by the real walk (2026-12-03: picking the spot nearest
## as the crow flies sometimes sent the walkway all the way round the new
## hole when its tee faced the last cup). The walkway may reach the tee cell
## from behind (preferred) or from either side, never across the fairway.
func plan_next(h: HoleData, force := false) -> Variant:
	if arranged.has(placements.size()):
		return _plan_arranged(h, placements.size(), force)
	var local_cells := footprint(h)
	var tee_dir := h.tee_direction()
	var t_cell := _cell_of(h.tee)
	var fwd := Vector2i(roundi(tee_dir.x), roundi(tee_dir.z))
	var t_back := t_cell - fwd
	if placements.is_empty():
		return _result(h, Vector3i.ZERO, local_cells, t_cell, t_back, {})
	var prev: Dictionary = placements[-1]
	var dy: int = int(prev.cup_level) - _level_of(h.tee)
	if forest:
		dy = forest_level - _level_of(Vector3(0, h.min_floor_y(), 0))   # every green's lowest floor on the forest floor
	elif ground_levels.has(placements.size()):
		dy = int(ground_levels[placements.size()]) - _level_of(Vector3(0, h.min_floor_y(), 0))
	elif dig_levels.has(placements.size()):
		dy = int(dig_levels[placements.size()]) - _level_of(Vector3(0, h.min_floor_y(), 0))
	var ways := tee_ways(t_cell, fwd, local_cells)
	var found: Variant = null
	if forest and not ways.is_empty():
		# Up to a tee high over the snow the path gets the length to climb it.
		var rise := absf(level_y(_level_of(h.tee) + dy) - level_y(int(prev.cup_level)))
		if ceili(rise * CLIMB_CELLS) > MIN_WALK:
			found = _search_spot(local_cells, local_cells, ways, t_cell, ceili(rise * CLIMB_CELLS))
	if found == null and not ways.is_empty():
		found = _search_spot(local_cells, local_cells, ways, t_cell)
	if found == null:
		if not force:
			return null
		var far := _spot_past(local_cells)
		return _result(h, Vector3i(far.x, dy, far.y), local_cells, t_cell, t_back, {})
	var o: Vector2i = found.o
	var con := {"from": placements.size() - 1, "to": placements.size(), "level": int(prev.cup_level),
			"level_to": _level_of(h.tee) + dy, "cells": found.path, "enter": found.enter, "exit": t_cell + o}
	if ground_levels.has(placements.size()):
		_out_of_mound(con, int(ground_levels[placements.size()]))
	return _result(h, Vector3i(o.x, dy, o.y), local_cells, t_cell, t_back, con)


## A shift for `cells` that puts them clear of everything placed or planned.
func _spot_past(cells: Array) -> Vector2i:
	var right := -(1 << 20)
	for p in placements:
		for c: Vector2i in p.cells:
			right = maxi(right, c.x)
	for set_: Dictionary in [near_extra, blocked_extra, reserve]:
		for c: Vector2i in set_:
			right = maxi(right, c.x)
	var left := 1 << 20
	var top := 1 << 20
	for c: Vector2i in cells:
		left = mini(left, c.x)
		top = mini(top, c.y)
	return Vector2i(right + 2 * HOLE_GAP + 6 - left, (placements[-1].cup_cell as Vector2i).y - top)


## Ways onto a tee cell (cells not in the hole) and what each costs on top of
## the walk: from behind is free, from a side a little, never across the
## fairway in front.
static func tee_ways(t_cell: Vector2i, fwd: Vector2i, cells: Array) -> Dictionary:
	var side := Vector2i(-fwd.y, fwd.x)
	var own := {}
	for c in cells:
		own[c] = true
	var ways := {}
	for w in [[t_cell - fwd, 0.0], [t_cell + side, SIDE_COST], [t_cell - side, SIDE_COST]]:
		if not own.has(w[0]):
			ways[w[0]] = w[1]
	return ways


## Where something (a hole, or a whole arranged block) goes next to the last
## placed hole: {o: its shift in cells, path: walkway cells, enter: the last
## hole's cell it leaves} or null. `fit` must keep HOLE_GAP from every placed
## hole, `solid` is what the walkway goes round, `ways` the cells it may end
## on (with their extra cost), `t_cell` the tee it leads to; all in the
## thing's own cells.
func _search_spot(fit: Array, solid: Array, ways: Dictionary, t_cell: Vector2i, min_walk := MIN_WALK) -> Variant:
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
	walls.merge(blocked_extra)
	near.merge(near_extra)
	if _in_dug_group(placements.size()):
		near.merge(reserve)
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
	for radius in SEARCH_RADII:
		var tried := 0
		var spots: Array = []
		for tx in range(s.x - radius, s.x + radius + 1):
			for tz in range(s.y - radius, s.y + radius + 1):
				var o := Vector2i(tx, tz) - t_cell
				if _fits(fit, o, near):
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
			for c in solid:
				blocked[c + o] = true
			var targets := {}
			for w in ways:
				targets[w + o] = ways[w]
			tried += 1
			var found := find_path_to(starts, targets, blocked)
			var path: Array[Vector2i] = found.path
			if path.size() < min_walk or found.cost >= best_cost:
				continue
			best_cost = found.cost
			best = {"o": o, "path": path, "enter": enters[path[0]]}
		if best != null:
			return best
	return null


## A walkway out of a mound to the surface: level with the cup inside, a
## ramp through the door passage up (or down) to the ground, then an even
## ramp to the tee (an even ramp from end to end ran into the passage floor).
func _out_of_mound(con: Dictionary, ground: int) -> void:
	var door := {}
	for e in scenery:
		if e.kind == "mound" and not (e.door as Dictionary).is_empty():
			for c in e.door.cells:
				door[c] = true
	var cells: Array = con.cells
	var a := -1
	var b := -1
	for k in cells.size():
		if door.has(cells[k]):
			if a < 0:
				a = k
			b = k
	if a < 0:
		return
	var y0 := level_y(int(con.level))
	var ym := level_y(ground)
	var y1 := level_y(int(con.level_to))
	var n := cells.size()
	var ys: Array = []
	for k in n:
		if k < a:
			ys.append(y0)
		elif k <= b:
			ys.append(lerpf(y0, ym, float(k - a + 1) / float(b - a + 1)))
		else:
			ys.append(lerpf(ym, y1, float(k - b) / float(n - b)))
	con.ys = ys


## Arranged hole `i`: the first one places the whole block next to the last
## hole (or at the origin), later ones go where the arrangement puts them,
## with its own walkway from the hole before.
func _plan_arranged(h: HoleData, i: int, force := false) -> Variant:
	var a: Dictionary = arranged[i]
	var b := block
	var con := {}
	var new_block := false
	if not block_set:
		new_block = true
		b = Vector3i.ZERO
		if not placements.is_empty():
			var prev: Dictionary = placements[-1]
			var fit: Array = []
			var seen := {}
			for k in arranged:
				if k < i:
					continue
				var e: Dictionary = arranged[k]
				for c in e.cells:
					if not seen.has(c):
						seen[c] = true
						fit.append(c)
				if not (e.walk as Dictionary).is_empty():
					for c in e.walk.cells:
						if not seen.has(c):
							seen[c] = true
							fit.append(c)
			var found: Variant = _search_spot(fit, fit, a.ways, a.tee_cell)
			if found == null and not force:
				return null
			var o: Vector2i = found.o if found != null else _spot_past(fit)
			var tee_to := int(ground_levels.get(i, prev.cup_level))
			b = Vector3i(o.x, tee_to - int(a.tee_level), o.y)
			if found != null:
				con = {"from": i - 1, "to": i, "level": int(prev.cup_level), "level_to": tee_to,
						"cells": found.path, "enter": found.enter, "exit": (a.tee_cell as Vector2i) + o}
				if ground_levels.has(i):
					_out_of_mound(con, int(ground_levels[i]))
	elif not (a.walk as Dictionary).is_empty() and i > 0:
		con = shift_walk(a.walk, b)
		con.from = i - 1
		con.to = i
	var off: Vector3i = (a.offset as Vector3i) + b
	var w := placed(h, off, int(a.rot))
	w.id = h.id
	var b2 := Vector2i(b.x, b.z)
	var cells: Array[Vector2i] = []
	for c in a.cells:
		cells.append(c + b2)
	var place := {"offset": off, "rot": int(a.rot), "cells": cells, "shut": shut_sides(w, cells), "cup_cell": _cell_of(w.cup),
			"cup_level": _level_of(w.cup), "tee_cell": (a.tee_cell as Vector2i) + b2, "tee_back": (a.tee_back as Vector2i) + b2}
	var out := {"hole": w, "placement": place, "connector": con, "source": h.to_json()}
	if new_block:
		out.block = b
	return out


## A walkway moved by `b` (cells x/z, height steps y).
static func shift_walk(walk: Dictionary, b: Vector3i) -> Dictionary:
	var b2 := Vector2i(b.x, b.z)
	var cells: Array[Vector2i] = []
	for c in walk.cells:
		cells.append(c + b2)
	return {"from": int(walk.get("from", 0)), "to": int(walk.get("to", 0)), "level": int(walk.level) + b.y,
			"level_to": int(walk.get("level_to", walk.level)) + b.y, "cells": cells,
			"enter": (walk.enter as Vector2i) + b2, "exit": (walk.exit as Vector2i) + b2}


## Use a chapter's arrangement (ChapterArrangement.plan's `holes`) for the
## holes from play index `first` on.
func set_arranged(first: int, plan: Array) -> void:
	arranged.clear()
	for k in plan.size():
		arranged[first + k] = plan[k]
	block_from = first if not plan.is_empty() else -1
	block_set = false
	block = Vector3i.ZERO


## The theme hole `i` is built and lit in.
func theme_of(i: int) -> String:
	return block_theme if block_theme != "" and block_from >= 0 and i >= block_from else theme


## Are holes `a` and `b` in the same place (see block_theme)?
func same_side(a: int, b: int) -> bool:
	return theme_of(a) == theme_of(b)


func _result(h: HoleData, o: Vector3i, local_cells: Array[Vector2i], t_cell: Vector2i, t_back: Vector2i, con: Dictionary) -> Dictionary:
	var w := shifted(h, o) if o != Vector3i.ZERO else h.duplicate_hole()
	w.id = h.id
	var o2 := Vector2i(o.x, o.z)
	var cells: Array[Vector2i] = []
	for c in local_cells:
		cells.append(c + o2)
	var place := {"offset": o, "rot": 0, "cells": cells, "shut": shut_sides(w, cells), "cup_cell": _cell_of(w.cup), "cup_level": _level_of(w.cup),
			"tee_cell": t_cell + o2, "tee_back": t_back + o2}
	return {"hole": w, "placement": place, "connector": con, "source": h.to_json()}


## Keep a plan_next result (in order).
func add(result: Dictionary) -> void:
	var i := placements.size()
	if result.has("block"):
		block = result.block
		block_set = true
	placements.append(result.placement)
	if not (result.connector as Dictionary).is_empty():
		connectors.append(result.connector)
	holes[i] = result.hole
	sources[i] = result.source
	if forest and i == 0:
		forest_level = _level_of(Vector3(0, (result.hole as HoleData).min_floor_y(), 0))
	_plan_scenery(i)
	if result.has("block") and course != "":
		_plan_course()


## The course entry for the arranged block: where it goes, which holes it
## stands round, and the cells the generated barrow chain already uses
## (course-local), where its ground drops away and grows nothing.
func _plan_course() -> void:
	var b2 := Vector2i(block.x, block.z)
	var keep: Array = []
	var seen := {}
	for e in scenery:
		for key in ["room", "shell", "dome", "cells"]:
			for c in e.get(key, []):
				if c is Vector2i and not seen.has(c):
					seen[c] = true
					keep.append(c - b2)
	var ground := level_y(int(placements[-2].cup_level)) if placements.size() > 1 else level_y(block.y)
	var low: Array = []   # [cell, y]: greens there that dip under the ground
	for k in placements.size() - 1:
		var lay := HoleLayout.new(hole(k)) if hole(k) and hole(k).min_floor_y() < ground else null
		for c in placements[k].cells:
			if not seen.has(c):
				seen[c] = true
				keep.append(c - b2)
			var y := MoundPlan.lowest_in_cell(lay, c) if lay else INF
			if y < ground:
				low.append([c - b2, y - block.y * TileCatalog.STEP])
	var ks: Array = arranged.keys()
	ks.sort()
	scenery.append({"id": "course", "kind": "course", "course": course, "holes": ks,
			"origin": Vector3(block.x * TileCatalog.CELL, block.y * TileCatalog.STEP, block.z * TileCatalog.CELL),
			"keep": keep, "keep_low": low, "keep_y": ground - block.y * TileCatalog.STEP, "arrival": scenery.is_empty()})


## After hole `i` is kept: a mound round its group when it ends one, the
## surface when it is the hole after a mound.
func _plan_scenery(i: int) -> void:
	if forest:
		_plan_forest(i)
		return
	if reef and not arranged.has(i):
		# Its rock and wreck. No later hole or walk goes where the wreck hangs.
		var e := ReefPlan.plan(self, i, hash([sources.get(i, ""), i, "reef"]), "forge" if forge else "reef")
		scenery.append(e)
		for c in e.wreck_cells:
			near_extra[c] = true
			blocked_extra[c] = true
		return
	for gi in mound_groups.size():
		var g: Array = mound_groups[gi]
		if g.is_empty() or int(g[-1]) != i:
			continue
		var m := MoundPlan.plan_mound(self, g, hash([sources.get(g[0], ""), i]), gi)
		if m.has("entry"):
			# The walk in now goes round to the entrance and down its passage.
			for con in connectors:
				if int(con.to) == int(g[0]):
					con.cells = m.entry.cells
					con.ys = m.entry.ys
					con.enter = m.entry.enter
		scenery.append(m)
		var b := MoundPlan.blocking(m)
		blocked_extra.merge(b.blocked)
		near_extra.merge(b.near)
		ground_levels[i + 1] = int(m.ground_level)
		reserve.clear()
		# The outdoor hole before this mound waited for it: plan its surface now.
		var k := int(g[0]) - 1
		var before := _mound_ending(k - 1)
		if k >= 0 and not before.is_empty():
			scenery.append(MoundPlan.plan_surface(self, before, k, hash([before.seed, k]), m))
		if gi > 0 and gi == mound_groups.size() - 1:
			_join_land()
		return
	var m := _mound_ending(i - 1)
	if m.is_empty():
		return
	var gi := _group_starting(i + 1)
	if gi < 0:
		if course == "" or not arranged.has(i):   # the course has its own ground: this hid it (2026-12-24)
			scenery.append(MoundPlan.plan_surface(self, m, i, hash([m.seed, i])))
		return
	# The next group is dug in from this surface: its holes go RISE_STEPS
	# below it, clear of everything placed so far (the surface waits for it).
	dig_levels[i + 1] = int(ground_levels.get(i, m.ground_level)) - MoundPlan.RISE_STEPS
	var used: Array = []
	for p in placements:
		used.append_array(p.cells)
	for con in connectors:
		used.append_array(con.cells)
	for e in scenery:
		if e.kind == "mound":
			used.append_array(e.room + e.shell + e.get("dome", []))
	reserve = MoundPlan._grow(used, MoundPlan.reserve_gap(gi))


## A forest chapter (The Longest Night): the ground round hole i - 1 is
## planned now that hole i says where the path goes, and the run's last
## hole's at once. No later hole may stand on that ground and no later walk
## may cross its ridge (see ForestPlan).
func _plan_forest(i: int) -> void:
	var todo: Array = [i - 1] if i >= 1 else []
	if i == forest_last:
		todo.append(i)
	for k in todo:
		var e := ForestPlan.plan(self, k, hash([sources.get(k, ""), k, "forest"]))
		scenery.append(e)
		for c in ForestPlan.cells_of(e):
			forest_owned[c] = true
			near_extra[c] = true
		for c in ForestPlan.blocked(e):
			blocked_extra[c] = true


## Holes 0 .. this - 1 are the chapter's random half (every hole when there is
## no handcrafted half): ChapterStage keeps them all standing.
func random_count() -> int:
	if block_from >= 0:
		return block_from
	return village_from if village_from >= 0 else 1 << 20


## The last barrow of a chain stands, so everything on the chain's outdoor
## ground is known: its stretches are built once more (`rev` 1) to stand all
## at once, each drawing its own share of one ground (MoundBuilder._share_land).
## Until then only the stretch near the party is shown, as planned alone.
func _join_land() -> void:
	for e in scenery:
		if e.kind == "surface":
			e.rev = 1


## What MoundBuilder.build is given for entry `e`: a copy, with the whole
## chain's cells for a stretch of joined ground. Not kept in the entry, which
## goes to co-op guests; they have all of it in `scenery` too.
func build_input(e: Dictionary) -> Dictionary:
	var out := e.duplicate(true)
	if int(e.get("rev", 0)) < 1:
		return out
	var parts: Array = []
	var mounds: Array = []
	var seed_value := 0
	for s in scenery:
		if s.kind == "mound":
			mounds.append_array(s.room + s.shell)
		elif s.kind == "surface" and int(s.get("rev", 0)) > 0:
			seed_value = seed_value if seed_value else int(s.seed)
			var play: Array = (s.hole_cells as Array).duplicate()
			for w in s.walks:
				play.append_array(w.cells)
			parts.append({"id": s.id, "play": play, "hole_cells": s.hole_cells, "lo": s.lo, "hi": s.hi})
	out.land = {"seed": seed_value, "parts": parts, "mounds": mounds}
	return out


## Is entry `e` built as it is planned now?
func scenery_fresh(e: Dictionary) -> bool:
	return scenery_built.has(e.id) and int((scenery_built[e.id] as Dictionary).get("rev", 0)) == int(e.get("rev", 0))


func _mound_ending(i: int) -> Dictionary:
	for e in scenery:
		if e.kind == "mound" and int(e.holes[-1]) == i:
			return e
	return {}


func _group_starting(i: int) -> int:
	for gi in mound_groups.size():
		if not (mound_groups[gi] as Array).is_empty() and int(mound_groups[gi][0]) == i:
			return gi
	return -1


func _in_dug_group(i: int) -> bool:
	for g in mound_groups:
		if not (g as Array).is_empty() and int(g[0]) > 0 and i >= int(g[0]) and i <= int(g[-1]):
			return true
	return false


## Scenery entries to show while hole `i` is played (any of their holes is
## built: i - 1 .. i + 1).
func scenery_near(i: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in scenery:
		for k in e.holes:
			if int(k) >= i - 1 and int(k) <= i + 1:
				out.append(e)
				break
	return out


## Plan and keep `h` as the next hole; returns its world copy (or null).
func place_next(h: HoleData) -> HoleData:
	var r: Variant = plan_next(h)
	if r == null:
		return null
	add(r)
	return r.hole


func _fits(local_cells: Array, o: Vector2i, near: Dictionary) -> bool:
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
	var shut: Dictionary = p.get("shut", {})
	if p.cells.all(func(c): return DIRS4.all(func(d): return walls.has(c + d) or shut.has([c, d]))):
		shut = {}   # better a gap to step round than no walk at all
	for c in p.cells:
		for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
			var n: Vector2i = c + d
			if walls.has(n) or shut.has([c, d]):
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
	c.arranged = arranged.duplicate(true)
	c.block = block
	c.block_set = block_set
	c.mound_groups = mound_groups.duplicate(true)
	c.blocked_extra = blocked_extra.duplicate()
	c.near_extra = near_extra.duplicate()
	c.ground_levels = ground_levels.duplicate()
	c.dig_levels = dig_levels.duplicate()
	c.reserve = reserve.duplicate()
	c.scenery = scenery.duplicate(true)
	c.forest = forest
	c.forest_level = forest_level
	c.forest_last = forest_last
	c.village_from = village_from
	c.forest_owned = forest_owned.duplicate()
	c.reef = reef
	c.forge = forge
	c.block_theme = block_theme
	c.block_from = block_from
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
		var cd := {"from": c.from, "to": c.to, "level": c.level, "level_to": int(c.get("level_to", c.level)), "cells": cells,
				"enter": [c.enter.x, c.enter.y], "exit": [c.exit.x, c.exit.y]}
		if c.has("ys"):
			cd.ys = c.ys
		cs.append(cd)
	return {"theme": theme, "village_from": village_from, "placements": ps, "connectors": cs, "scenery": MoundPlan.to_plain(scenery),
			"forest": forest, "forest_level": forest_level, "reef": reef, "forge": forge, "block_theme": block_theme, "block_from": block_from}


## Rebuild from to_dict(), keeping holes this copy already had.
func merge_dict(d: Dictionary) -> void:
	theme = String(d.get("theme", "dungeon"))
	forest = bool(d.get("forest", false))
	forest_level = int(d.get("forest_level", 0))
	reef = bool(d.get("reef", false))
	forge = bool(d.get("forge", false))
	block_theme = String(d.get("block_theme", ""))
	village_from = int(d.get("village_from", -1))
	block_from = int(d.get("block_from", -1))
	placements.clear()
	for p in d.get("placements", []):
		var o: Array = p.offset
		placements.append({"offset": Vector3i(int(o[0]), int(o[1]), int(o[2])), "rot": int(p.get("rot", 0))})
	connectors.clear()
	for c in d.get("connectors", []):
		var cells: Array[Vector2i] = []
		for v in c.cells:
			cells.append(Vector2i(int(v[0]), int(v[1])))
		var cd := {"from": int(c.from), "to": int(c.to), "level": int(c.level),
				"level_to": int(c.get("level_to", c.level)), "cells": cells,
				"enter": Vector2i(int(c.enter[0]), int(c.enter[1])), "exit": Vector2i(int(c.exit[0]), int(c.exit[1]))}
		if c.has("ys"):
			cd.ys = (c.ys as Array).map(func(v): return float(v))
		connectors.append(cd)
	scenery.clear()
	for e in MoundPlan.from_plain(d.get("scenery", [])):
		scenery.append(e)
	for i in placements.size():
		_know_cells(i)


## A guest's placements arrive as offset and turn only. What looks at a
## placement's `cells` on every machine (the forge's far cavern, which forest
## stays in sight) gets them from the hole once it is here: without, the
## Club Forge's cavern threw an error at every hole on a guest and its lake
## never moved (found 2026-12-28).
func _know_cells(i: int) -> void:
	if i < placements.size() and holes.has(i) and not placements[i].has("cells"):
		placements[i].cells = footprint(holes[i])


## Client: a hole's own JSON arrived; place it with its offset.
func add_source(i: int, json: String) -> bool:
	if holes.has(i) or i >= placements.size():
		return holes.has(i)
	var h := HoleData.from_json(json)
	if h == null:
		return false
	var o: Vector3i = placements[i].offset
	var w := placed(h, o, int(placements[i].get("rot", 0)))
	w.id = h.id
	holes[i] = w
	sources[i] = json
	_know_cells(i)
	return true


static func from_dict(d: Dictionary) -> ChapterLayout:
	var c := ChapterLayout.new()
	c.merge_dict(d)
	return c
