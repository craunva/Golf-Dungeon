extends SceneTree
## Writes the free-shape set pieces in res://setpieces/neutral (all "Random:
## yes", so the generator lays them into random holes). Each is built from
## plaza / straight tiles (their open sides are the piece's ways in and out)
## with the free-shape tools on top: banked curved walls, curved walls, small
## floor hills and a crater.
##   godot --headless --path . -s res://tools/make_free_pieces.gd
##
##   Bobsled Bend  a 90 degree corner with a banked bobsled wall round it
##   Hairpin       a U-turn: up one lane, round a banked half loop, back down
##   Slalom Fins   a straight lane with three curved fins to weave through
##   Camel Humps   a railed lane over two small floor humps with a dip between
##   Crater Cup    the cup at the bottom of a crater: over the rim and down
##
## They are content: no test suite lists them (Casey's rule, 2026-12-04).

const DIR := "res://setpieces/neutral"


func _initialize() -> void:
	var made := [
		_bobsled_bend(),
		_hairpin(),
		_slalom(),
		_camel_humps(),
		_crater_cup(),
	]
	var bad := 0
	for sp in made:
		var err: Error = sp.save("%s/%s.json" % [DIR, SetPiece._slug(sp.name)])
		var why := HoleGenerator.piece_check(sp)
		print("%s (%s, %d cells): %s, %s" % [sp.name, sp.size_class(), sp.cell_count(), error_string(err), "usable" if why == "" else why])
		if err != OK or why != "":
			bad += 1
	quit(1 if bad else 0)


func _new_piece(name: String, lo: int, hi: int) -> Array:
	var sp := SetPiece.new()
	sp.name = name
	sp.random_ok = true
	sp.theme = "neutral"
	sp.combat = false
	sp.difficulty = Vector2i(lo, hi)
	var h := HoleData.new()
	h.id = "free-" + SetPiece._slug(name)
	h.hole_name = name
	h.author = "Casey"
	sp.hole = h
	return [sp, HoleEdit.new(h)]


## Rail every side of these tiles that faces out of the piece, except the
## ports ([cell, d]).
func _rail_outside(h: HoleData, ports: Array) -> void:
	var cells := {}
	for t in h.tiles:
		cells[Vector2i(t.x, t.z)] = true
	for c in cells:
		for d in ["n", "e", "s", "w"]:
			if cells.has(c + TileCatalog.DIR_VEC[d]):
				continue
			if ports.any(func(p): return p[0] == c and p[1] == d):
				continue
			h.add_rail(c.x, 0, c.y, d)


func _arc(centre: Vector2, rx: float, rz: float, a0: float, a1: float, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		out.append(centre + Vector2(cos(a) * rx, sin(a) * rz))
	return out


## Squares (fine grid) covering whole tile cells.
func _squares_of(cells: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in cells:
		for x in range(c.x * Sculpt.PER_CELL - 4, c.x * Sculpt.PER_CELL + 4):
			for z in range(c.y * Sculpt.PER_CELL - 4, c.y * Sculpt.PER_CELL + 4):
				out.append(Vector2i(x, z))
	return out


## Give every square's corners the height f(corner point).
func _shape(h: HoleData, f: Callable) -> void:
	for q in h.sculpt:
		var cs := Sculpt.corners(Vector2i(q.x, q.z))
		var hh := []
		for k in 4:
			hh.append(snappedf(maxf(0.0, f.call(cs[k])), 0.001))
		q.h = hh


## Drop squares that are flat at tile height: plain tile floor does that.
func _drop_flat(h: HoleData, keep := func(_q): return false) -> void:
	for i in range(h.sculpt.size() - 1, -1, -1):
		var q: Dictionary = h.sculpt[i]
		if (q.h as Array).max() < 0.002 and not keep.call(q):
			h.sculpt.remove_at(i)


# --- The pieces -------------------------------------------------------------

## A corner: in from the south, out to the east, round a banked wall like a
## bobsled turn. A hard putt rides high up the bank and comes round; a soft
## one needs two.
func _bobsled_bend() -> SetPiece:
	var r := _new_piece("Bobsled Bend", 1, 5)
	var sp: SetPiece = r[0]
	var ed: HoleEdit = r[1]
	for c in [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 0)]:
		ed.place_tile("plaza", c.x, 0, c.y)
	_rail_outside(sp.hole, [[Vector2i(0, 1), "s"], [Vector2i(1, 0), "e"]])
	# Quarter circle round the inside corner (1, 1), with straight run-ins
	# along the rails so the bank tapers on and off before the turn.
	var pts := PackedVector2Array([Vector2(-0.82, 2.7)])
	pts.append_array(_arc(Vector2(1, 1), 1.82, 1.82, PI, PI * 1.5, 6))
	pts.append(Vector2(2.7, -0.82))
	var i := ed.add_curve_wall(pts, false)
	ed.set_object_param(i, "bank", CurveWall.auto_bank_side(sp.hole.objects[i]))
	ed.set_object_param(i, "bank_height", 0.3)
	return sp


## A U-turn: in up the west lane, round a banked half loop at the far end and
## back down the east lane. The two lanes are a cell apart so the generator's
## walk can carry on from it.
func _hairpin() -> SetPiece:
	var r := _new_piece("Hairpin", 2, 5)
	var sp: SetPiece = r[0]
	var ed: HoleEdit = r[1]
	for c in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(2, 1)]:
		ed.place_tile("plaza", c.x, 0, c.y)
	_rail_outside(sp.hole, [[Vector2i(0, 1), "s"], [Vector2i(2, 1), "s"]])
	var pts := PackedVector2Array([Vector2(-0.82, 2.75)])
	pts.append_array(_arc(Vector2(2, 1.15), 2.82, 1.97, PI, TAU, 10))
	pts.append(Vector2(4.82, 2.75))
	var i := ed.add_curve_wall(pts, false)
	ed.set_object_param(i, "bank", CurveWall.auto_bank_side(sp.hole.objects[i]))
	ed.set_object_param(i, "bank_height", 0.3)
	ed.set_object_param(i, "bank_width", 0.5)
	return sp


## A straight lane with three curved fins sticking out of alternate rails:
## weave through, or bank off one.
func _slalom() -> SetPiece:
	var r := _new_piece("Slalom Fins", 2, 5)
	var sp: SetPiece = r[0]
	var ed: HoleEdit = r[1]
	for z in [0, -1, -2]:
		ed.place_tile("straight", 0, 0, z)
	# Lane x -1..1, z 1 (south end) .. -5 (north end).
	var fins := [
		[Vector2(-0.96, 0.5), Vector2(-0.6, 0.25), Vector2(-0.22, -0.1)],
		[Vector2(0.96, -1.5), Vector2(0.6, -1.75), Vector2(0.22, -2.1)],
		[Vector2(-0.96, -3.5), Vector2(-0.6, -3.75), Vector2(-0.22, -4.1)],
	]
	for f in fins:
		ed.add_curve_wall(PackedVector2Array(f), false, NAN, 0.15, 0.1)
	return sp


## A railed lane over two humps of small floor with a dip between them:
## too soft stalls in the dip, too hard flies off the second crest.
func _camel_humps() -> SetPiece:
	var r := _new_piece("Camel Humps", 2, 5)
	var sp: SetPiece = r[0]
	var ed: HoleEdit = r[1]
	var cells := [Vector2i(0, 0), Vector2i(0, -1), Vector2i(0, -2)]
	for c in cells:
		ed.place_tile("straight", c.x, 0, c.y)
	ed.paint_squares(_squares_of(cells), 0.0)
	# z runs from 1 (south end) to -5 (north end): two humps, 0.22 m high.
	_shape(sp.hole, func(p: Vector2) -> float:
		var s := clampf((1.0 - p.y) / 6.0, 0.0, 1.0)
		return 0.22 * pow(sin(TAU * s), 2))
	_drop_flat(sp.hole)
	# Rails along both sides wherever the humps rise over the tiles' own rails.
	for q in sp.hole.sculpt:
		if (q.h as Array).max() < 0.03:
			continue
		if q.x == -4:
			ed.set_fine_rail(Vector2i(q.x, q.z), "w", true)
		elif q.x == 3:
			ed.set_fine_rail(Vector2i(q.x, q.z), "e", true)
	return sp


## The cup at the bottom of a crater in a 2x2 room: over the rim and down,
## and the far wall of the crater sends a strong putt back.
func _crater_cup() -> SetPiece:
	var r := _new_piece("Crater Cup", 1, 5)
	var sp: SetPiece = r[0]
	var ed: HoleEdit = r[1]
	var cells := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]
	for c in cells:
		ed.place_tile("plaza", c.x, 0, c.y)
	_rail_outside(sp.hole, [[Vector2i(0, 1), "s"], [Vector2i(0, 0), "w"]])
	ed.paint_squares(_squares_of(cells), 0.0)
	var mid := Vector2(1, 1)   # where the four tiles meet
	const FLAT := 0.45   # crater floor
	# The outer slope ends at 1.75 m so the last ring of squares (and so the
	# strip along the rails, whose faces stand 1.85 m out) is flat: at 1.95
	# it sloped right into the rail and a ball wedged there crept for ever
	# (Casey, 2026-12-13).
	const RIM := 1.1     # rim crest
	const OUT := 1.75    # back to tile height
	const H := 0.15
	_shape(sp.hole, func(p: Vector2) -> float:
		var d := p.distance_to(mid)
		if d <= FLAT or d >= OUT:
			return 0.0
		if d < RIM:
			return H * 0.5 * (1.0 - cos(PI * (d - FLAT) / (RIM - FLAT)))
		return H * 0.5 * (1.0 + cos(PI * (d - RIM) / (OUT - RIM))))
	# Keep the crater floor's squares so the cup sits on one piece of floor.
	_drop_flat(sp.hole, func(q): return Sculpt.centre(Vector2i(q.x, q.z)).distance_to(mid) < FLAT + 0.3)
	var ci := ed.place_object("cup", mid, 0, false)
	if ci < 0:
		push_error("Crater Cup: cup refused: %s" % ed.cup_spot_problem(mid) if ed.has_method("cup_spot_problem") else "")
	return sp
