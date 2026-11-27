class_name HoleValidator
extends RefCounted
## Cheap checks a hole must pass before it is saved or played. The map
## designer shows these as live warnings; the generator will add its physics
## bot on top later. Errors block saving, warnings do not.


static func check(h: HoleData) -> Dictionary:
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
	if tees.size() != 1:
		errors.append("A hole needs exactly one tee (found %d)" % tees.size())
	if cups.is_empty():
		errors.append("A hole needs at least one cup")
	for c in layout.overlaps:
		errors.append("Two tiles overlap at cell %s" % [c])

	if tees.size() == 1 and not cups.is_empty():
		var seen := layout.reachable_from(tees[0])
		var any_cup := false
		for c in cups:
			any_cup = any_cup or seen.has(c)
		if not any_cup:
			errors.append("No fairway path joins the tee to a cup")

	# Open sockets facing a neighbour that is closed or at another height.
	for s in layout.sockets:
		if s.type == "open" and not s.connected and not s.wall:
			continue
		if s.type == "open" and not s.connected:
			var dv: Vector2i = TileCatalog.DIR_VEC[s.d]
			var nb := Vector2i(s.cell.x + dv.x, s.cell.z + dv.y)
			for c in layout.cells:
				if c.x == nb.x and c.z == nb.y and layout.cells[c] != s.tile:
					warnings.append("Tile at %s opens %s onto a tile that does not join it (sealed with a rail)" % [s.cell, s.d])
					break
	var drops := layout.open_drop_edges()
	if not drops.is_empty():
		warnings.append("%d open edge%s without a rail: the ball can fall off" % [drops.size(), "" if drops.size() == 1 else "s"])
	return {"ok": errors.is_empty(), "errors": errors, "warnings": warnings, "layout": layout}
