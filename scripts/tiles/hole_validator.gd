class_name HoleValidator
extends RefCounted
## Cheap checks a hole must pass before it is saved or played. The map
## designer shows these as live warnings; the generator will add its physics
## bot on top later. Errors block saving, warnings do not.
##
## strict (the generator, tests): no cup or no path from the tee to a cup are
## errors. Not strict (hand-built holes in the workshop, the hole menu and
## the game, Casey 2026-11-29: "very lax"): those are only warnings, and the
## only errors are a missing or second tee and tiles on top of each other.


static func check(h: HoleData, strict := true) -> Dictionary:
	var errors: PackedStringArray = []
	var warnings: PackedStringArray = h.load_warnings.duplicate()
	var layout := HoleLayout.new(h)

	var tees: Array[int] = []
	var cups: Array[int] = []
	for i in h.tiles.size():
		var f: String = TileCatalog.get_def(h.tiles[i].t).get("feature", "")
		if f == "tee":
			tees.append(i)
		elif f == "cup":
			cups.append(i)
	var tee_objects := layout.tee_objects()
	if tees.size() + tee_objects.size() != 1:
		errors.append("A hole needs exactly one tee (found %d)" % (tees.size() + tee_objects.size()))
	var cup_objects := layout.cup_objects()
	var soft: PackedStringArray = []   # errors when strict, else warnings
	if cups.is_empty() and cup_objects.is_empty():
		soft.append("A hole needs at least one cup" if strict else "No cup yet")
	for c in layout.overlaps:
		errors.append("Two tiles overlap at cell %s" % [c])

	if tees.size() + tee_objects.size() == 1 and not (cups.is_empty() and cup_objects.is_empty()):
		var groups := {}
		if not h.sculpt.is_empty() and not (cup_objects.is_empty() and tee_objects.is_empty()):
			groups = Sculpt.all_groups(h, layout)
		var seen := {}
		if not tees.is_empty():
			seen = layout.reachable_from(tees[0])
		else:
			# A tee object starts from the tiles its floor joins: the tile it
			# stands on, or those its small floor's joined squares touch.
			var tp := Vector2(tee_objects[0].x, tee_objects[0].z)
			var starts: Array = []
			var t0 := layout.tile_at_point(tp)
			if t0 >= 0 and absf(HoleLayout.floor_height(h.tiles[t0], tp) - tee_objects[0].y) < 0.02:
				starts.append(t0)
			var tsq := Sculpt.fine_of(tp)
			for l in HoleData.MAX_LAYER + 1:
				starts.append_array(groups.get(Vector3i(tsq.x, tsq.y, l), []))
			for st in starts:
				seen.merge(layout.reachable_from(st))
		var any_cup := false
		for c in cups:
			any_cup = any_cup or seen.has(c)
		# A cup object counts when the floor it stands on is reachable: its tile,
		# or small floor whose joined squares touch a reachable tile.
		for cp in cup_objects:
			var p := Vector2(cp.x, cp.z)
			var t := layout.tile_at_point(p)
			if t >= 0 and absf(HoleLayout.floor_height(h.tiles[t], p) - cp.y) < 0.02 and seen.has(t):
				any_cup = true
			var sq := Sculpt.fine_of(p)
			for l in HoleData.MAX_LAYER + 1:
				for tt in groups.get(Vector3i(sq.x, sq.y, l), []):
					any_cup = any_cup or seen.has(tt)
		if not any_cup:
			soft.append("No fairway path joins the tee to a cup" if strict else "No joined path from the tee to a cup (fine if you meant it)")

	# Open sockets facing a neighbour that is closed or at another height.
	for s in (layout.sockets if strict else []):
		if s.type == "open" and not s.connected and not s.wall:
			continue
		if s.type == "open" and not s.connected:
			var dv: Vector2i = TileCatalog.DIR_VEC[s.d]
			var nb := Vector2i(s.cell.x + dv.x, s.cell.z + dv.y)
			for c in layout.cells:
				if c.x == nb.x and c.z == nb.y and layout.cells[c] != s.tile:
					warnings.append("Tile at %s opens %s onto a tile that does not join it (sealed with a rail)" % [s.cell, s.d])
					break
	var drops: Array = layout.open_drop_edges() if strict else []
	if not drops.is_empty():
		warnings.append("%d open edge%s without a rail: the ball can fall off" % [drops.size(), "" if drops.size() == 1 else "s"])
	if strict:
		errors.append_array(soft)
	else:
		warnings.append_array(soft)
	return {"ok": errors.is_empty(), "errors": errors, "warnings": warnings, "layout": layout}
