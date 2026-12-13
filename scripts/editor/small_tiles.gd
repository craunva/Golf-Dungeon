class_name SmallTiles
extends RefCounted
## Small tiles (builder polish, 2026-12-03, Casey: new tiles in a normal and
## a small size). A small tile is a half-size copy of a catalog tile (a 1 m
## lane instead of 2 m, heights halved too, so slopes keep their angle) made
## of small floor squares: its floor shape becomes the squares' corner
## heights, its walled sides become placed square rails, holes become missing
## squares, and rails inside it (bank, curve, doorway, split, ...) become thin
## freestanding rails. So it plays, saves and plans like any small floor,
## with no new hole format, and it can go anywhere on the 0.25 m grid.
##
## clip(id, r) gives a clip in HoleEdit's format (squares, square_rails,
## objects) centred on the fine grid point (0, 0); HoleEdit.place_small puts
## one down.

const SCALE := 0.5
## Tiles with no small version: the tee is a whole tile (the hole's start),
## the walled cup and ledge mean nothing at small size (use the cup object,
## and a step between two small floor heights), and the flat tiles that only
## differ by rails are Small floor with the Edges tool.
const NONE := ["tee", "cup", "ledge", "straight", "t_junction", "cross", "dead_end", "bend"]   # bend: its 2x2 arc floor has no square version
## Thin rails inside small tiles (m), like placed square rails.
const RAIL := Sculpt.RAIL_THICKNESS


static func has_small(id: String) -> bool:
	return TileCatalog.has(id) and not id in NONE


## The small version of `id` turned by r degrees (multiple of 90), as a clip
## with heights from 0 (add the floor height when placing). Empty if none.
static func clip(id: String, r := 0) -> Dictionary:
	if not has_small(id):
		return {}
	var def := TileCatalog.get_def(id)
	var out := {"tiles": [], "edges": [], "squares": [], "square_rails": [], "objects": []}
	var per := roundi(TileCatalog.CELL * SCALE / Sculpt.Q)   # squares along a small cell: 4
	var cells := {}
	for c in def.cells:
		cells[c] = true
	# Heights come from the floor shape alone; holes are snapped to whole
	# squares (at least one wide) so a narrow trench does not vanish.
	var shape := def.duplicate()
	shape.erase("holes")
	var holes: Array[Rect2] = []
	for hr in def.get("holes", []):
		holes.append(_snap_hole(hr))
	if def.get("floor", "") == "gap":
		holes.append(_snap_hole(Rect2(-TileCatalog.CELL / 2, -TileCatalog.GAP_WIDTH / 2, TileCatalog.CELL, TileCatalog.GAP_WIDTH)))
		shape.floor = "flat"
	var have := {}
	for c in def.cells:
		var base := Vector2i(c) * per - Vector2i.ONE * (per / 2)
		for iz in per:
			for ix in per:
				var f := base + Vector2i(ix, iz)
				var small_mid := Sculpt.centre(f)
				if holes.any(func(hr: Rect2): return hr.has_point(small_mid)):
					continue   # a hole: no square, no rail (a drop)
				var mid := small_mid / SCALE
				var h := []
				for k in 4:
					var p: Vector2 = Sculpt.corners(f)[k] / SCALE
					var v := TileCatalog.local_floor_height(shape, p.lerp(mid, 0.001))
					h.append(snappedf(0.0 if is_nan(v) else v * SCALE, 0.001))
				out.squares.append({"x": f.x, "z": f.y, "h": h})
				have[f] = true
	# Walled sides: a placed rail along each square on that side.
	for s in def.sockets:
		if s.type != "wall":
			continue
		var c: Vector2i = s.cell
		var base := c * per - Vector2i.ONE * (per / 2)
		for i in per:
			var f: Vector2i
			match s.d:
				"n": f = base + Vector2i(i, 0)
				"s": f = base + Vector2i(i, per - 1)
				"w": f = base + Vector2i(0, i)
				_: f = base + Vector2i(per - 1, i)
			if have.has(f):
				out.square_rails.append({"x": f.x, "z": f.y, "d": s.d})
	# Rails inside the tile: thin freestanding rails.
	for seg in inner_walls(def):
		out.objects.append({"o": {"type": "rail", "x": 0, "y": 0, "z": 0, "r": 0,
				"params": {"a": [snappedf(seg[0].x, 0.001), snappedf(seg[0].y, 0.001)],
						"b": [snappedf(seg[1].x, 0.001), snappedf(seg[1].y, 0.001)], "thickness": RAIL, "base": 0.0}},
				"xz": Vector2.ZERO})
	if def.get("feature", "") == "cup":
		out.objects.append({"o": {"type": "cup", "x": 0, "y": 0, "z": 0, "r": 0, "params": {"base": 0.0}}, "xz": Vector2.ZERO})
	return HoleEdit.rotate_clip(out, posmod(roundi(r / 90.0), 4))


## A hole rect (tile-local metres) at small size, its edges snapped to the
## square grid and at least one square across each way.
static func _snap_hole(r: Rect2) -> Rect2:
	var a := r.position * SCALE / Sculpt.Q
	var b := r.end * SCALE / Sculpt.Q
	var lo := Vector2(roundf(a.x), roundf(a.y))
	var hi := Vector2(roundf(b.x), roundf(b.y))
	for k in 2:
		if hi[k] - lo[k] < 1.0:
			lo[k] = floorf((a[k] + b[k]) / 2.0)
			hi[k] = lo[k] + 1.0
	return Rect2(lo * Sculpt.Q, (hi - lo) * Sculpt.Q)


## Every fine square the small tile covers (holes too), turned by r.
static func footprint(id: String, r := 0) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not has_small(id):
		return out
	var per := roundi(TileCatalog.CELL * SCALE / Sculpt.Q)
	var steps := posmod(roundi(r / 90.0), 4)
	for c in TileCatalog.get_def(id).cells:
		var base := Vector2i(c) * per - Vector2i.ONE * (per / 2)
		for iz in per:
			for ix in per:
				var f := base + Vector2i(ix, iz)
				for k in steps:
					f = Vector2i(f.y, -f.x - 1)   # as HoleEdit.rotate_clip turns squares
				out.append(f)
	return out


## The rails inside a tile at small size (metres from its centre, unrotated):
## the corner bank, a curve's quarter circle (as a few straight pieces) and
## the def's `walls`. Ends that met the tile's outside rail are pulled out to
## meet the small tile's thin edge rail.
static func inner_walls(def: Dictionary) -> Array:
	var out := []
	var edge := TileCatalog.CELL * SCALE / 2 - RAIL / 2
	var stretch := func(v: Vector2) -> Vector2:
		var w := v * SCALE
		if absf(v.x) >= 0.75:
			w.x = signf(v.x) * edge
		if absf(v.y) >= 0.75:
			w.y = signf(v.y) * edge
		return w
	for w in def.get("walls", []):
		out.append([stretch.call(w[0]), stretch.call(w[1])])
	var bank: String = def.get("bank", "")
	if bank != "":
		var sx := -1.0 if bank.contains("w") else 1.0
		var sz := -1.0 if bank.contains("n") else 1.0
		var leg := HoleBuilder.BANK_LEG * SCALE
		out.append([Vector2(sx * (edge - leg), sz * edge), Vector2(sx * edge, sz * (edge - leg))])
	var curve: String = def.get("curve", "")
	if curve != "":
		# Quarter circle round the inner corner (opposite the named one).
		var sx := -1.0 if curve.contains("w") else 1.0
		var sz := -1.0 if curve.contains("n") else 1.0
		var inner := Vector2(-sx, -sz) * (TileCatalog.CELL * SCALE / 2)
		var radius := TileCatalog.CELL * SCALE - RAIL
		var n := 4
		var prev := Vector2.ZERO
		for i in n + 1:
			var a := PI / 2 * i / n
			var p := inner + Vector2(sx * sin(a), sz * cos(a)) * radius
			if i > 0:
				out.append([prev, p])
			prev = p
	return out
