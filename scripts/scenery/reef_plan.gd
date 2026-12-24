class_name ReefPlan
extends RefCounted
## Wreck Reef (chapter 2 "The Ascent", step 3, 2026-12-21): every random
## hole stands on its own floating rock, with a wrecked longship snagged on
## the rock's side on most. Plain data like MoundPlan and ForestPlan
## (ReefBuilder makes the mesh); ChapterLayout plans one entry a hole, as the
## hole is placed, when `reef` is on.
##
## One entry a hole `k`:
##   hole_cells  the hole's own cells. Nothing is drawn under them (it would
##               show in the cup, in pits and in gaps): the rock is a shell
##               round the hole.
##   shoulder    cells beside the hole with a mossy rock top, a little under
##               the hole's lowest felt. Never beside an open edge: there the
##               rock falls away from the very edge of the green, so a ball
##               that rolls off drops clear into the night (the scenery has
##               no collision for balls).
##   shoulder2   a second, broken ring of cells beyond those, sagging lower,
##               so each rock has its own ragged outline. Never within two
##               cells of an open edge's drop, another green or a walk.
##   top         height (m) of the shoulder where it meets the green.
##   wreck       {at: Vector3 (middle of the keel line at the gunwale), yaw,
##               roll, pitch (radians), length (m)} or {}: a hull hung on the
##               rock's flank beside the hole, off to one side of the line
##               from tee to cup (the walk in comes to the tee and the next
##               hole goes on from the cup).
##   wreck_cells cells under the hull: no later hole or walk goes there
##               (ChapterLayout.near_extra / blocked_extra).
## Walkways between holes stay (ChapterStage.needs_walkway): they are the
## gangways from rock to rock.

## Chance a hole's rock has a wreck on it.
const WRECK_CHANCE := 0.8
## Hull length (m): from, to.
const WRECK_LENGTH := [12.0, 18.0]
## Half the hull's beam as a share of its length (ReefBuilder draws the same).
const BEAM := 0.13
## The shoulder's top lies this far under the hole's lowest felt (m).
const SINK := 0.06
const AROUND := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(1, 0),
		Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]


## `style` "forge": the same shell for the Club Forge's rocks (ForgeBuilder),
## without wrecks.
static func plan(layout: ChapterLayout, k: int, seed_value: int, style := "reef") -> Dictionary:
	var h: HoleData = layout.hole(k)
	var cells: Array = layout.placements[k].cells
	var mine := {}
	for c: Vector2i in cells:
		mine[c] = true
	# Everything placed so far: other greens, walks, earlier wrecks.
	var taken := {}
	for i in layout.placements.size():
		if i != k:
			for c in layout.placements[i].cells:
				taken[c] = true
	for con in layout.connectors:
		for c in con.cells:
			taken[c] = true
	# Cells a ball can roll off into: straight out of an open edge.
	var drop := {}
	for e in h.open_edges:
		drop[Vector2i(int(e.x), int(e.z)) + TileCatalog.DIR_VEC[String(e.d)]] = true
	var shoulder := {}
	for c: Vector2i in cells:
		for o: Vector2i in AROUND:
			var n: Vector2i = c + o
			if not mine.has(n) and not drop.has(n) and not _other_green(layout, k, n):
				shoulder[n] = true
	# A diagonal shoulder cell with both cells between it and the green gone
	# would hang by a corner: drop it.
	for n: Vector2i in shoulder.keys():
		var held := false
		for d: String in TileCatalog.DIRS:
			var m: Vector2i = n + TileCatalog.DIR_VEC[d]
			if mine.has(m) or shoulder.has(m):
				held = true
		if not held:
			shoulder.erase(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	# The second ring, in patches.
	var keep_off := {}
	for c: Vector2i in drop.keys() + taken.keys():
		for o: Vector2i in AROUND:
			keep_off[c + o] = true
		keep_off[c] = true
	for e in layout.scenery:
		if String(e.kind) == "reef":
			for c in (e.shoulder as Array) + (e.shoulder2 as Array):
				keep_off[c as Vector2i] = true
	var outer := {}
	var patch := FastNoiseLite.new()
	patch.seed = seed_value
	patch.frequency = 0.16
	for c: Vector2i in MoundPlan._sorted(shoulder.keys()):
		for o: Vector2i in AROUND:
			var n: Vector2i = c + o
			if mine.has(n) or shoulder.has(n) or keep_off.has(n) or outer.has(n):
				continue
			if patch.get_noise_2d(n.x, n.y) > -0.12:
				outer[n] = true
	var sum := Vector3.ZERO
	for c: Vector2i in cells:
		sum += ChapterLayout.cell_centre(c, 0)
	var mid := Vector3(sum.x / cells.size(), 0.0, sum.z / cells.size())
	var top := h.min_floor_y() - SINK
	var wreck := {}
	var wreck_cells: Array = []
	if style == "reef" and rng.randf() < WRECK_CHANCE:
		var line := Vector2(h.cup.x - h.tee.x, h.cup.z - h.tee.z)
		if line.length() < 0.1:
			line = Vector2(0, -1)
		line = line.normalized()
		var side := Vector2(-line.y, line.x) * (1.0 if rng.randf() < 0.5 else -1.0)
		var length := rng.randf_range(WRECK_LENGTH[0], WRECK_LENGTH[1])
		var turn := rng.randf_range(-0.3, 0.3)
		var roll := rng.randf_range(0.2, 0.5)
		var pitch := rng.randf_range(-0.16, 0.16)
		for u: Vector2 in [side, -side]:
			# How far the rock reaches that way, from its middle.
			var reach := 0.0
			for c: Vector2i in mine.keys() + shoulder.keys() + outer.keys():
				reach = maxf(reach, (Vector2(c) * TileCatalog.CELL - Vector2(mid.x, mid.z)).dot(u) + TileCatalog.CELL / 2.0)
			var beam := length * BEAM
			var at2 := Vector2(mid.x, mid.z) + u * (reach + beam * 0.75)
			var along := Vector2(-u.y, u.x).rotated(turn)
			var under := _hull_cells(at2, along, length, beam)
			if under.any(func(c): return mine.has(c) or taken.has(c) or layout.near_extra.has(c) or layout.blocked_extra.has(c)):
				continue
			# The hull lies along `along`, leaning in against the rock, its open deck towards the green.
			var yaw := atan2(-along.y, along.x)
			var lean := roll if Vector2(-along.y, along.x).dot(u) < 0.0 else -roll
			wreck = {"at": Vector3(at2.x, top - length * 0.02, at2.y), "yaw": yaw, "roll": lean, "pitch": pitch, "length": length}
			wreck_cells = under
			break
	return {
		"kind": "reef", "style": style, "drop": MoundPlan._sorted(drop.keys()), "id": "reef%d" % k, "holes": [k], "index": k, "seed": seed_value,
		"top": top, "mid": mid, "hole_cells": MoundPlan._sorted(cells), "shoulder": MoundPlan._sorted(shoulder.keys()),
		"fill": MoundPlan.half_covered(h, cells, top),
		"shoulder2": MoundPlan._sorted(outer.keys()),
		"wreck": wreck, "wreck_cells": wreck_cells, "tee": h.tee, "cup": h.cup,
	}


## Is cell n within ChapterLayout.HOLE_GAP of another placed green? (Holes
## keep that gap, so a one-cell shoulder never is; kept as a guard for
## arranged holes laid close by hand.)
static func _other_green(layout: ChapterLayout, k: int, n: Vector2i) -> bool:
	for i in layout.placements.size():
		if i != k and (layout.placements[i].cells as Array).has(n):
			return true
	return false


## Cells under a hull `length` long and 2 x `beam` wide, its middle at
## `at`, lying along `along` (hole x and z), with a cell to spare.
static func _hull_cells(at: Vector2, along: Vector2, length: float, beam: float) -> Array:
	var across := Vector2(-along.y, along.x)
	var out: Array = []
	var r := ceili((length / 2.0 + 1.0) / TileCatalog.CELL) + 1
	var c0 := Vector2i(roundi(at.x / TileCatalog.CELL), roundi(at.y / TileCatalog.CELL))
	for x in range(c0.x - r, c0.x + r + 1):
		for z in range(c0.y - r, c0.y + r + 1):
			var q := Vector2(x, z) * TileCatalog.CELL - at
			if absf(q.dot(along)) <= length / 2.0 + 1.0 and absf(q.dot(across)) <= beam + 1.0:
				out.append(Vector2i(x, z))
	return out
