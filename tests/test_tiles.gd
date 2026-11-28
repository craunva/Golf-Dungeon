extends SceneTree
## Shaped floor tiles on the Tile Showroom hole:
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_tiles.gd
## Side hills, mound, dip, ledge drop and the gap with its jump kicker.

var failures := 0
var main: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var h := HoleData.load_json("res://holes/tile_showroom.json")
	var report := HoleValidator.check(h)
	_check(h != null and report.ok and report.warnings.is_empty(), "Tile Showroom loads and validates %s %s" % [report.errors, report.warnings])
	main = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/tile_showroom.json"
	root.add_child(main)
	for i in 20:
		await physics_frame
	_test_floor_shapes()
	await _test_hill()
	await _test_mound()
	await _test_dip()
	await _test_ledge()
	await _test_gap()
	await _test_wall_jump()
	await _test_planner_and_bot(h)
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _floor_at(x: float, z: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 3, z), Vector3(x, -3, z))
	q.collision_mask = HoleBuilder.FLOOR_LAYER
	var hit: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(q)
	return NAN if hit.is_empty() else hit.position.y


func _test_floor_shapes() -> void:
	var hill := _floor_at(0.79, -2.0)
	var flat := _floor_at(-0.5, -2.0)
	_check(absf(hill - TileCatalog.HILL_HEIGHT) < 0.01 and absf(flat) < 0.005, "east side hill rises %.3f m by the rail, flat on the other side (%.3f)" % [hill, flat])
	_check(absf(_floor_at(0.7, -1.02)) < 0.01, "side hill tapers to nothing at the tile edge (%.3f)" % _floor_at(0.7, -1.02))
	_check(_floor_at(-0.79, -6.0) > 0.1 and _floor_at(0.79, -6.0) > 0.1 and absf(_floor_at(0, -6.0)) < 0.005, "both-sides hill banks both rails")
	_check(absf(_floor_at(0, -8.0) - TileCatalog.MOUND_HEIGHT) < 0.01, "mound top is %.3f m" % _floor_at(0, -8.0))
	_check(absf(_floor_at(0, -10.0) + TileCatalog.DIP_DEPTH) < 0.01, "dip bottom is %.3f m" % _floor_at(0, -10.0))
	_check(is_nan(_floor_at(0, -22.0)) and absf(_floor_at(0, -22.3)) < 0.01, "the gap tile has a trench with floor either side")


## Rolling down the east hill's lane next to the rail, the ball drifts away
## from the hill (west).
func _test_hill() -> void:
	main.ball.place(Vector3(0.45, 0.0, -1.0))
	await _frames(4)
	main.ball.putt(Vector3.FORWARD, 1.5)
	var min_x := 9.0
	for i in 200:
		await physics_frame
		min_x = minf(min_x, main.ball.global_position.x)
		if main.ball.global_position.z < -3.0 or main.ball.at_rest:
			break
	_check(min_x < 0.3, "the side hill pushes a passing ball off it (x %.2f -> %.2f)" % [0.45, min_x])


func _test_mound() -> void:
	# Straight over the top: carries on. Just off centre: pushed sideways.
	main.ball.place(Vector3(0, 0, -6.6))
	await _frames(4)
	main.ball.putt(Vector3.FORWARD, 2.8)
	await _until(func(): return main.ball.global_position.z < -9.3 or main.ball.at_rest)
	_check(main.ball.global_position.z < -9.3, "a firm putt rolls over the mound")
	main.ball.place(Vector3(0.15, 0, -6.6))
	await _frames(4)
	main.ball.putt(Vector3.FORWARD, 1.6)
	await _until(func(): return main.ball.global_position.z < -9.0 or main.ball.at_rest)
	_check(main.ball.global_position.x > 0.3, "an off-centre putt is kicked sideways by the mound (x %.2f)" % main.ball.global_position.x)


func _test_dip() -> void:
	main.ball.place(Vector3(0.35, 0, -9.7))
	await _frames(4)
	main.ball.putt(Vector3.LEFT, 0.05)
	await _until(func(): return main.ball.at_rest, 900)
	var p: Vector3 = main.ball.global_position
	_check(main.ball.at_rest and Vector2(p.x, p.z + 10).length() < 0.25, "a ball let go on the side of the dip settles in the bottom (%.2f m off)" % Vector2(p.x, p.z + 10).length())


func _test_ledge() -> void:
	main.ball.place(Vector3(0, 0.5, -16.6))
	await _frames(4)
	var falls := [0]
	var cb := func(): falls[0] += 1
	main.ball.fell_out.connect(cb)
	main.ball.putt(Vector3.FORWARD, 2.0)
	await _until(func(): return main.ball.at_rest, 900)
	main.ball.fell_out.disconnect(cb)
	var p: Vector3 = main.ball.global_position
	_check(falls[0] == 0 and main.ball.at_rest and absf(p.y - GolfBall.RADIUS) < 0.005 and p.z < -17.0, "rolling off the ledge drops onto the lower floor and stops there (z %.2f)" % p.z)


func _test_gap() -> void:
	var falls := [0]
	var cb := func(): falls[0] += 1
	main.ball.fell_out.connect(cb)
	# Too soft: rolls back off the kicker (never reaches the trench).
	main.ball.place(Vector3(0, 0, -20.0))
	await _frames(4)
	main.ball.putt(Vector3.FORWARD, 1.0)
	await _until(func(): return main.ball.at_rest, 900)
	_check(falls[0] == 0 and main.ball.global_position.z > -21.3, "a soft putt does not get over the kicker")
	# Firm: jumps the trench and lands beyond it.
	main.ball.place(Vector3(0, 0, -20.0))
	await _frames(4)
	main.ball.putt(Vector3.FORWARD, 3.6)
	await _until(func(): return main.ball.at_rest or main.is_holed, 900)
	_check(falls[0] == 0 and main.ball.global_position.z < -22.3, "a firm putt jumps the gap (rests at z %.2f)" % main.ball.global_position.z)
	main.ball.fell_out.disconnect(cb)


## Kicker then a low wall: a soft putt is stopped by the wall, a firm one clears it.
func _test_wall_jump() -> void:
	main.ball.place(Vector3(0, 0, -22.6))
	await _frames(4)
	main.ball.putt(Vector3.FORWARD, 1.6)
	await _until(func(): return main.ball.at_rest, 900)
	_check(main.ball.global_position.z > -24.0, "a soft putt does not get over the low wall (z %.2f)" % main.ball.global_position.z)
	main.ball.place(Vector3(0, 0, -22.6))
	await _frames(4)
	main.ball.putt(Vector3.FORWARD, 3.2)
	await _until(func(): return main.ball.at_rest or main.is_holed, 900)
	_check(main.ball.global_position.z < -24.1 or main.is_holed, "a firm putt jumps the low wall (z %.2f)" % main.ball.global_position.z)


## The planner models jumps, drops and slopes: it finds a way round the
## showroom, and the physics bot holes it.
func _test_planner_and_bot(h: HoleData) -> void:
	var planner := HolePlanner.new(h)
	var shots := planner.tee_shots()
	_check(shots > 0 and shots <= h.par + 1, "the planner gets round the Tile Showroom in %d lay-up putts" % shots)
	var jump := planner.speed_for(Vector2(0, -20.0), Vector2(0, -22.8))
	planner._stop_distance(Vector2(0, -20.0), Vector2(0, -1), jump, false, 2.8)
	_check(jump > 0.0 and planner._sim_flew, "the roll model plans a jump over the gap (%.2f m/s)" % jump)
	_check(planner._stop_distance(Vector2(0, -20.0), Vector2(0, -1), 1.0) > 0.0 and not planner._sim_flew, "and a 1 m/s putt just stops short")
	_check(planner._stop_distance(Vector2(0, -20.6), Vector2(0, -1), 2.2) < 0.0, "a putt that reaches the kicker but not far enough falls in (-1)")
	_check(planner._stop_distance(Vector2(0, -19.0), Vector2(0, 1), 3.0) < 0.0, "the ledge cannot be climbed from below")
	var old := HoleBot.speed_up(4)
	var bot := HoleBot.new()
	root.add_child(bot)
	var r: Dictionary = await bot.play(h, h.par + 3)
	bot.queue_free()
	HoleBot.restore(old)
	_check(r.ok, "the bot holes the Tile Showroom in %d (par %d, %d falls) %s" % [r.strokes, h.par, r.falls, r.reason])


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _until(cond: Callable, limit := 600) -> void:
	for i in limit:
		await physics_frame
		if cond.call():
			return
