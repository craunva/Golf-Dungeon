extends SceneTree
## Open rooms: freestanding rails, the cup on room floor, spike pits.
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_rooms.gd

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test_v_room()
	await _test_pit()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## Casey's drawing: the cup inside a V of rails, opening away from the tee.
func _test_v_room() -> void:
	var h := HoleData.load_json("res://holes/v_room.json")
	var report := HoleValidator.check(h)
	_check(report.ok and report.warnings.is_empty(), "The V validates %s %s" % [report.errors, report.warnings])
	var planner := HolePlanner.new(h)
	_check(not planner.segment_clear(Vector2(0, 0), Vector2(planner.cup.x, planner.cup.z), true).ok, "the V blocks a straight putt from the tee")
	var shots := planner.tee_shots()
	_check(shots >= 2 and shots <= 3, "the planner goes round the V (%d putts)" % shots)
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/v_room.json"
	root.add_child(main)
	for i in 10:
		await physics_frame
	main.ball.place(Vector3(0, 0, 0))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.FORWARD, BallPhysics.speed_for_distance(3.81))
	var back := false
	for i in 400:
		await physics_frame
		if main.ball.linear_velocity.z > 0.2:
			back = true
		if main.ball.at_rest:
			break
	_check(back and not main.is_holed, "a straight putt at the cup bounces off the V")
	main.queue_free()
	await process_frame
	var old := HoleBot.speed_up(4)
	var bot := HoleBot.new()
	root.add_child(bot)
	var r: Dictionary = await bot.play(h, h.par + 2)
	bot.queue_free()
	HoleBot.restore(old)
	_check(r.ok, "the bot holes The V in %d (par %d) %s" % [r.strokes, h.par, r.reason])


## A ball rolled into a spike pit falls out (penalty, back to its spot); the
## planner goes round it.
func _test_pit() -> void:
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 0).add_tile("straight", 0, 0, -1)
	for x in [-1, 0, 1]:
		for z in [-2, -3, -4]:
			h.add_tile("pit" if x == 0 and z == -3 else "plaza", x, 0, z)
	h.add_tile("straight", 0, 0, -5).add_tile("cup", 0, 0, -6)
	h.par = 3
	h.refresh()
	_check(HoleValidator.check(h).ok, "a hole with a spike pit validates")
	var planner := HolePlanner.new(h)
	_check(planner.clearance(Vector2(0, -6)) < 0.0 and planner.clearance(Vector2(-2, -6)) > 0.3, "the pit has no room, the cells beside it do")
	var shots := planner.tee_shots()
	_check(shots >= 2, "the planner goes round the pit (%d putts)" % shots)
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = h
	root.add_child(main)
	for i in 10:
		await physics_frame
	var falls := [0]
	main.ball.fell_out.connect(func(): falls[0] += 1)
	main.ball.place(Vector3(0, 0, -3.0))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.FORWARD, BallPhysics.speed_for_distance(2.79))
	for i in 400:
		await physics_frame
		if falls[0] > 0:
			break
	_check(falls[0] == 1 and main.strokes == 1, "rolling into the pit costs a stroke and puts the ball back")
	_check(main.ball.fell_in_trap, "a spike pit is a trap (it costs a heart)")
	var shoved: Dictionary = main.combat.slide(Vector3(0, 0, -5.0), Vector3.FORWARD, 1.0)
	_check(shoved.fell and shoved.trap, "a ball shoved into it falls into a trap too")
	main.queue_free()
	await process_frame
