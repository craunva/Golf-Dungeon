extends SceneTree
## Writes holes/curve_sampler.json: a room shaped by freely drawn curved walls
## (CurveWall): rounded far corners the ball rides round, a swooping S-wall
## splitting the room (the far corners banked like bobsled turns) over a low small floor mound (the wall follows it up and
## over), a cup inside a horseshoe, and a raised oval island with a round
## floor edge (CurveWall.EDGE_TYPE).
##   godot --headless --path . -s res://tools/make_curve_sampler.gd


func _initialize() -> void:
	var ed := HoleEdit.new()
	var h := ed.hole
	h.id = "curve-sampler"
	h.hole_name = "Curve Sampler"
	h.author = "Casey"
	h.par = 3
	# HoleEdit.new() starts with tee, straight and cup: keep the tee and the
	# straight, swap the cup for a room.
	for i in range(h.tiles.size() - 1, -1, -1):
		if TileCatalog.get_def(h.tiles[i].t).get("feature", "") == "cup":
			ed.erase_at(Vector2i(h.tiles[i].x, h.tiles[i].z))
	ed.place_tile("straight", 0, 0, -1)
	for x in range(-1, 2):
		for z in range(-4, -1):
			if ed.tile_at(Vector2i(x, z)) < 0:
				ed.place_tile("plaza", x, 0, z)
	# Room spans x -3..3, z -9..-3. Round its two far corners (radius 2 m).
	ed.add_curve_wall(_arc(Vector2(-1.0, -7.0), 2.0, PI, PI * 1.5, 6), false)
	ed.add_curve_wall(_arc(Vector2(1.0, -7.0), 2.0, PI * 1.5, TAU, 6), false)
	# Both corners are banked like a bobsled turn (bank towards the room).
	for i in range(h.objects.size() - 2, h.objects.size()):
		ed.set_object_param(i, "bank", CurveWall.auto_bank_side(h.objects[i]))
	# A swooping S across the middle, leaving gaps at both rails.
	ed.add_curve_wall(PackedVector2Array([Vector2(-2.3, -4.6), Vector2(-1.2, -5.4), Vector2(0.0, -5.0), Vector2(1.0, -5.8), Vector2(1.6, -6.8)]), false, NAN, 0.15, 0.1)
	# A low mound of small floor under the S, so the wall can be seen
	# riding over it.
	var mound: Array[Vector2i] = []
	for x in range(-8, 8):
		for z in range(-28, -14):
			mound.append(Vector2i(x, z))
	ed.paint_squares(mound, 0.0)
	var c := Vector2(0.0, -5.2)
	for q in h.sculpt:
		var cs := Sculpt.corners(Vector2i(q.x, q.z))
		var hh := []
		for k in 4:
			var d: float = cs[k].distance_to(c)
			hh.append(snappedf(0.12 * 0.5 * (1.0 + cos(PI * minf(d / 1.6, 1.0))), 0.001))
		q.h = hh
	# A horseshoe round the cup, open to the south-west.
	ed.add_curve_wall(_arc(Vector2(1.6, -7.6), 0.7, PI * 0.75, PI * 2.25, 8), false, NAN, 0.15, 0.08)
	ed.place_object("cup", Vector2(1.6, -7.6), 0, false)
	# A raised round island with a truly round edge (Fill with Edge: round),
	# a bumper to bank off, north of the S.
	var island := PackedVector2Array()
	for i in 40:
		var a := TAU * i / 40.0
		island.append(Vector2(-0.3, -8.0) + Vector2(cos(a) * 0.75, sin(a) * 0.45))
	ed.fill_shape(island, 0.1, false, 0, true)
	var err := h.save_json("res://holes/curve_sampler.json")
	var rep := HoleValidator.check(h, false)
	print("saved: %s, valid: %s %s" % [error_string(err), rep.ok, rep.errors])
	quit(0 if err == OK else 1)


func _arc(centre: Vector2, r: float, a0: float, a1: float, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		out.append(centre + Vector2(cos(a), sin(a)) * r)
	return out
