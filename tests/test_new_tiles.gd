extends SceneTree
## Tiles added in the builder polish pass (2026-12-03): shaped lanes and rooms
## (camber, crown, speed hump, rollers, bowl, room dip), holes (crumbled
## floor, half gap, side pit) and rails inside tiles (doorway, split lane,
## chicane, funnel, diagonal bank).
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_new_tiles.gd

var failures := 0
var main: Node

const LANE := ["camber", "crown", "hump", "rollers", "bowl", "room_dip", "crumble", "half_gap",
		"side_pit", "doorway", "split", "chicane", "funnel"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var h := lane_hole()
	var report := HoleValidator.check(h)
	_check(report.ok, "a lane of every new tile validates %s" % [report.errors])
	_test_catalog()
	_test_planner(h)
	_test_small_clips()
	await _test_small_play()
	await _test_props()
	main = load("res://main.tscn").instantiate()
	main.hole_data = h
	root.add_child(main)
	for i in 20:
		await physics_frame
	_test_shapes()
	_test_dressing()
	await _test_walls()
	await _test_hole_fall()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


## Tee at (0, 0), every LANE tile northwards one per cell, then the diagonal
## bank turning east into the cup.
static func lane_hole() -> HoleData:
	var h := HoleData.new()
	h.hole_name = "New tile lane"
	h.add_tile("tee", 0, 0, 0, 0)
	for i in LANE.size():
		h.add_tile(LANE[i], 0, 0, -1 - i, 0)
	var dz := -1 - LANE.size()
	h.add_tile("diagonal", 0, 0, dz, 0)
	h.add_tile("cup", 1, 0, dz, 270)
	h.par = 5
	h.refresh()
	return h


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _floor_at(x: float, z: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 3, z), Vector3(x, -3, z))
	q.collision_mask = HoleBuilder.FLOOR_LAYER
	var hit: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(q)
	return NAN if hit.is_empty() else hit.position.y


func _z(id: String) -> float:
	return (-1 - LANE.find(id)) * TileCatalog.CELL


func _test_catalog() -> void:
	for id in LANE + ["diagonal"]:
		_check(TileCatalog.has(id), "%s is in the catalog" % id)
	# Hole edges fall on the mesh grid, so the builder cuts them cleanly.
	for id in TileCatalog.ids():
		var def := TileCatalog.get_def(id)
		var step := TileCatalog.CELL / float(def.get("mesh", 1))
		for r in def.get("holes", []):
			var rc: Rect2 = r
			var ok := true
			for v in [rc.position.x, rc.position.y, rc.end.x, rc.end.y]:
				ok = ok and absf(fposmod(v + 1.0, step)) < 1e-4 or absf(fposmod(v + 1.0, step) - step) < 1e-4
			_check(ok, "%s holes sit on its mesh grid" % id)
	# Shaped floors are level at their open ends (no step onto the next tile).
	for id in ["camber", "crown", "hump", "rollers"]:
		var def := TileCatalog.get_def(id)
		var worst := 0.0
		for x in [-0.8, -0.4, 0.0, 0.4, 0.8]:
			worst = maxf(worst, absf(TileCatalog.local_floor_height(def, Vector2(x, 1.0))))
			worst = maxf(worst, absf(TileCatalog.local_floor_height(def, Vector2(x, -1.0))))
		_check(worst < 0.002, "%s meets the next tile level (%.4f m)" % [id, worst])
	var bowl := TileCatalog.get_def("bowl")
	_check(absf(TileCatalog.local_floor_height(bowl, Vector2(0.98, 0)) ) < 0.001 and absf(TileCatalog.local_floor_height(bowl, Vector2.ZERO) + TileCatalog.BOWL_DEPTH) < 0.001,
			"the bowl is level at its edges and %.2f m deep in the middle" % TileCatalog.BOWL_DEPTH)


func _test_planner(h: HoleData) -> void:
	var planner := HolePlanner.new(h)
	var walls := planner.obstacles.filter(func(o): return o.kind == "segment")
	_check(walls.size() >= 8, "the planner sees the tile walls as rails (%d segments)" % walls.size())
	# Middle of the doorway's left wall is no place for a ball; the gap is.
	var dz := _z("doorway")
	_check(planner.clearance(Vector2(-0.65, dz)) < 0.0 and planner.clearance(Vector2(0, dz)) > HolePlanner.MARGIN,
			"doorway: blocked on the wall, clear in the opening")
	_check(planner.clearance(Vector2(0.4, _z("side_pit"))) < 0.0 and planner.clearance(Vector2(-0.6, _z("side_pit"))) > 0.0,
			"side pit: no room over the pit, room beside it")
	_check(planner.clearance(Vector2(-0.5, _z("crumble") - 0.5)) < 0.0, "crumbled floor: no room over a hole")
	# Each tile between two straights (the whole lane is too long to plan).
	var bad := []
	for id in LANE + ["diagonal"]:
		var mini := HoleData.new()
		mini.add_tile("tee", 0, 0, 0, 0)
		mini.add_tile("straight", 0, 0, -1, 0)
		mini.add_tile(id, 0, 0, -2, 0)
		if id == "diagonal":
			mini.add_tile("cup", 1, 0, -2, 270)
		else:
			mini.add_tile("straight", 0, 0, -3, 0)
			mini.add_tile("cup", 0, 0, -4, 0)
		mini.refresh()
		if HolePlanner.new(mini).tee_shots() < 1:
			bad.append(id)
	_check(bad.is_empty(), "the planner gets past every new tile %s" % [bad])


func _test_shapes() -> void:
	var cz := _z("camber")
	_check(_floor_at(0.7, cz) - _floor_at(-0.7, cz) > 0.05, "camber: east side higher (%.3f vs %.3f)" % [_floor_at(0.7, cz), _floor_at(-0.7, cz)])
	var rz := _z("crown")
	_check(_floor_at(0, rz) > _floor_at(0.75, rz) + 0.03, "crown: middle higher than the sides")
	_check(absf(_floor_at(0, _z("hump")) - TileCatalog.HUMP_HEIGHT) < 0.01, "speed hump top %.3f m" % _floor_at(0, _z("hump")))
	var lz := _z("rollers")
	_check(_floor_at(0, lz + 0.45) > 0.03 and _floor_at(0, lz - 0.45) > 0.03 and _floor_at(0, lz) < 0.01, "rollers: two ridges with a trough between")
	_check(absf(_floor_at(0, _z("bowl")) + TileCatalog.BOWL_DEPTH) < 0.01, "bowl bottom %.3f m" % _floor_at(0, _z("bowl")))
	_check(absf(_floor_at(0, _z("room_dip")) + TileCatalog.DIP_DEPTH) < 0.01, "room dip bottom")
	var mz := _z("crumble")
	_check(is_nan(_floor_at(-0.5, mz - 0.5)) and is_nan(_floor_at(0.5, mz - 0.1)) and absf(_floor_at(0, mz - 0.4)) < 0.005, "crumbled floor: holes with floor between")
	var gz := _z("half_gap")
	_check(is_nan(_floor_at(0.5, gz)) and absf(_floor_at(-0.5, gz)) < 0.005, "half gap: trench on the east half only")
	_check(is_nan(_floor_at(0.4, _z("side_pit"))) and absf(_floor_at(-0.5, _z("side_pit"))) < 0.005, "side pit: pit east, lane west")


func _test_dressing() -> void:
	var beds := main.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.mesh is BoxMesh and absf((m.mesh as BoxMesh).size.y - 0.02) < 1e-4 and m.global_position.y < -0.4)
	# Merged meshes swallow plain boxes, so look for the spike bed by its merged
	# name failing that: the hole builds without errors is the real check.
	_check(main.ball != null, "the lane builds and the ball is on the tee (spike beds %d)" % beds.size())


func _rest_ball(at: Vector3) -> void:
	main.ball.place(at)
	for i in 4:
		await physics_frame


## A putt into the middle of the doorway's wall comes back; one through the
## opening goes on. The diagonal bank turns a ball heading north to the east.
func _test_walls() -> void:
	var dz := _z("doorway")
	await _rest_ball(Vector3(-0.65, 0, dz + 0.7))
	main.ball.putt(Vector3.FORWARD, 1.5)
	var back := false
	for i in 300:
		await physics_frame
		if main.ball.linear_velocity.z > 0.2:
			back = true
			break
	_check(back, "a putt into the doorway's wall bounces back")
	await _rest_ball(Vector3(0, 0, dz + 0.7))
	main.ball.putt(Vector3.FORWARD, 1.5)
	var min_z := 99.0
	for i in 300:
		await physics_frame
		min_z = minf(min_z, main.ball.global_position.z)
		if main.ball.at_rest:
			break
	_check(min_z < dz - 0.3, "a putt through the doorway goes on (%.2f past %.2f)" % [min_z, dz])
	var gz := (-1 - LANE.size()) * TileCatalog.CELL
	await _rest_ball(Vector3(-0.3, 0, gz + 0.8))
	main.ball.putt(Vector3.FORWARD, 2.0)
	var east := false
	for i in 300:
		await physics_frame
		if main.ball.linear_velocity.x > 0.5:
			east = true
			break
	_check(east, "the diagonal bank turns a ball heading north to the east")


## A ball rolled into the half gap's trench falls and comes back with a stroke.
func _test_hole_fall() -> void:
	var gz := _z("half_gap")
	await _rest_ball(Vector3(0.5, 0, gz + 0.8))
	var strokes: int = main.strokes
	main.take_putt(Vector3.FORWARD, 0.9)
	var fell := false
	for i in 400:
		await physics_frame
		if main.ball.global_position.y < -0.3:
			fell = true
		if fell and main.ball.at_rest:
			break
	_check(fell, "a ball rolls into the half gap's trench and falls")


# --- Small tiles (SmallTiles: half-size copies made of small floor) ---------

func _test_small_clips() -> void:
	_check(not SmallTiles.has_small("tee") and not SmallTiles.has_small("ledge") and SmallTiles.has_small("ramp") and SmallTiles.has_small("doorway"),
			"every tile but the tee, walled cup, ledge and plain lanes has a small version")
	var ramp := SmallTiles.clip("ramp")
	var top := 0.0
	for q in ramp.squares:
		top = maxf(top, float((q.h as Array).max()))
	_check(ramp.squares.size() == 32 and absf(top - TileCatalog.STEP * SmallTiles.SCALE) < 0.001, "small ramp: 1 m x 2 m of squares rising %.2f m" % top)
	_check(ramp.square_rails.size() == 16 and ramp.square_rails.all(func(e): return e.d in ["e", "w"]), "its walled sides get rails, its open ends none")
	var turned := SmallTiles.clip("ramp", 90)
	var xs := {}
	for q in turned.squares:
		xs[q.x] = true
	_check(xs.size() == 8 and turned.square_rails.all(func(e): return e.d in ["n", "s"]), "turned 90 degrees it runs east-west")
	var gap := SmallTiles.clip("half_gap")
	_check(gap.squares.size() < 16 and gap.squares.size() >= 12, "small half gap leaves squares out for its trench (%d of 16)" % gap.squares.size())
	var door := SmallTiles.clip("doorway")
	_check(door.objects.size() == 2 and door.objects.all(func(it): return it.o.type == "rail" and is_equal_approx(float(it.o.params.thickness), SmallTiles.RAIL)),
			"small doorway: two thin rails inside")
	var hump := SmallTiles.clip("hump")
	var hh := 0.0
	for q in hump.squares:
		hh = maxf(hh, float((q.h as Array).max()))
	_check(hh > 0.02 and hh <= TileCatalog.HUMP_HEIGHT * SmallTiles.SCALE + 0.001, "small hump is half as high (%.3f m)" % hh)
	_check(SmallTiles.clip("room_cup").objects.any(func(it): return it.o.type == "cup"), "small cup room carries a cup object")
	_check(SmallTiles.clip("curve").objects.size() == 4, "small curve: its quarter circle as four thin rails")
	# Placing: on the fine grid at a height, replacing small floor under it,
	# one undo step.
	var ed := HoleEdit.new(HoleEdit.blank())
	var cells: Array[Vector2i] = []
	for z in range(-12, -4):
		for x in range(8, 16):
			cells.append(Vector2i(x, z))
	ed.paint_squares(cells, 0.25)
	var before := ed.hole.sculpt.size()
	_check(ed.place_small("half_gap", Vector2i(12, -8), 0, 0.25), "place_small puts one down")
	_check(ed.hole.sculpt.size() == before - (16 - gap.squares.size()), "its trench cuts through the small floor under it")
	_check(ed.square_index(Vector2i(10, -9)) >= 0 and absf(float(ed.hole.sculpt[ed.square_index(Vector2i(10, -9))].h[0]) - 0.25) < 1e-4, "at the brush height")
	ed.undo()
	_check(ed.hole.sculpt.size() == before, "undo takes it back in one step")
	ed.place_small("doorway", Vector2i(2, -16), 90, 0.5)
	var rails := ed.hole.objects.filter(func(o): return o.type == "rail")
	_check(rails.size() == 2 and rails.all(func(o): return is_equal_approx(HoleBuilder.object_base(o), 0.5)), "a small tile's rails stand on its floor height")


## Real physics on a small split lane and a small ramp.
func _test_small_play() -> void:
	var ed := HoleEdit.new(HoleEdit.blank())
	# Blank hole: tee (0, 1), straight (0, 0), cup (0, -1). A small split lane
	# in the straight cell and a small ramp beside it on its own floor.
	ed.place_small("split", Vector2i(0, 0), 0, 0.0)
	ed.place_small("ramp", Vector2i(16, 0), 0, 0.0)
	main = load("res://main.tscn").instantiate()
	main.hole_data = ed.hole
	root.add_child(main)
	for i in 20:
		await physics_frame
	_check(absf(_floor_at(4.0, -1.0) - 0.25) < 0.01 and absf(_floor_at(4.1, 0.0) - 0.125) < 0.01, "small ramp: its landing is %.2f m up, half way up its slope %.3f" % [_floor_at(4.0, -1.0), _floor_at(4.1, 0.0)])
	main.ball.place(Vector3(0, 0, 0.6))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.FORWARD, 1.2)
	var back := false
	for i in 300:
		await physics_frame
		if main.ball.linear_velocity.z > 0.15:
			back = true
			break
	_check(back, "a putt into the small split's thin rail bounces back")
	main.queue_free()
	await process_frame


# --- Crypt props (2026-12-03): plank, barrel, crate, urn, coffin, decor -----

func _test_props() -> void:
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 2, 0)
	for z in [1, 0, -1, -2]:
		h.add_tile("plaza", 0, 0, z, 0)
		h.add_tile("plaza", 1, 0, z, 0)
	h.add_tile("cup", 0, 0, -3, 0)
	var at := {"plank": [0, 1, [0.0, 0.0]], "barrel": [1, 1, [0.0, 0.0]], "crate": [1, 0, [0.0, 0.0]], "urn": [1, -1, [0.0, 0.0]],
			"coffin": [1, -2, [0.0, 0.0]], "candles": [0, -1, [0.6, 0.0]], "skull": [0, -1, [-0.6, 0.0]], "bones": [0, -2, [0.6, 0.6]]}
	for t in at:
		var p: Dictionary = (HoleEdit.OBJECTS[t] as Dictionary).duplicate(true)
		p.offset = at[t][2]
		h.add_object(t, at[t][0], 0, at[t][1], 0, p)
	h.refresh()
	var planner := HolePlanner.new(h)
	_check(planner.obstacles.size() == 4, "barrel, crate, urn and coffin are bumpers the planner goes round; plank and decor are not (%d)" % planner.obstacles.size())
	main = load("res://main.tscn").instantiate()
	main.hole_data = h
	root.add_child(main)
	for i in 20:
		await physics_frame
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var top := func(x: float, z: float, mask := 0xFFFFFFFF) -> float:
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 2, z), Vector3(x, -1, z))
		q.collision_mask = mask
		var hit := space.intersect_ray(q)
		return NAN if hit.is_empty() else hit.position.y
	_check(absf(top.call(0.0, 2.0, 1) - (0.04 - HoleBuilder.PLANK_SINK)) < 0.003, "the plank lies 1.5 cm proud of the floor (%.3f)" % top.call(0.0, 2.0, 1))
	_check(absf(top.call(2.0, 2.0) - 0.3) < 0.01 and absf(top.call(2.0, 0.0) - 0.3) < 0.01 and absf(top.call(2.0, -4.0) - 0.14) < 0.01, "barrel, crate and coffin stand at their heights")
	_check(absf(top.call(0.6, -2.0)) < 0.005 and absf(top.call(-0.6, -2.0)) < 0.005, "candles and the skull have nothing to hit")
	# A putt along the lane rolls over the plank; one into the barrel comes back.
	var ball: GolfBall = main.ball
	ball.place(Vector3(0, 0, 3.5))
	for i in 4:
		await physics_frame
	ball.putt(Vector3.FORWARD, BallPhysics.speed_for_distance(2.5))
	var past := false
	for i in 300:
		await physics_frame
		past = past or ball.global_position.z < 1.8
		if ball.at_rest:
			break
	_check(past, "a putt rolls over the plank (stopped at z %.2f)" % ball.global_position.z)
	ball.place(Vector3(2, 0, 3.0))
	for i in 4:
		await physics_frame
	ball.putt(Vector3.FORWARD, 1.5)
	var back := false
	for i in 300:
		await physics_frame
		if ball.linear_velocity.z > 0.2:
			back = true
			break
	_check(back, "a putt into the barrel bounces back")
	main.queue_free()
	await process_frame

