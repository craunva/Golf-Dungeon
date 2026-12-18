extends SceneTree
## Moving parts (builder phase 3): godot --headless --fixed-fps 90 --path . -s res://tests/test_moving_parts.gd
## Gates, sliding walls and pistons: their cycles, that they push a resting
## ball, that a closed gate blocks and an open one lets a putt through, the
## settings and undo, and that the planner keeps clear of what they sweep.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_cycles()
	_test_settings()
	_test_planner()
	await _test_sliding_wall_pushes()
	await _test_piston_shoots()
	await _test_gate()
	await _test_gate_on_ball()
	_test_held_gate()
	await _test_bounce_off_sides()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## A 3 x 3 plaza room (6 m square, centre at the origin) with one part.
func _room(type: String, offset: Vector2, r: int, params: Dictionary) -> HoleData:
	var h := HoleData.new()
	for x in range(-1, 2):
		for z in range(-1, 2):
			h.add_tile("plaza", x, 0, z)
	var p: Dictionary = (HoleEdit.OBJECTS[type] as Dictionary).duplicate(true)
	p.merge(params, true)
	p.offset = [offset.x, offset.y]
	h.add_object(type, 0, 0, 0, r, p)
	return h


## Build a hole into a fresh world and start the parts' clock.
func _build(h: HoleData) -> Node3D:
	var world := Node3D.new()
	root.add_child(world)
	MovingPart.restart_clock()
	HoleBuilder.build(h, world)
	await _frames(3)
	return world


func _ball(world: Node3D, at: Vector3) -> GolfBall:
	var b := GolfBall.new()
	b.out_of_bounds_y = -5.0
	world.add_child(b)
	b.place(at)
	await _frames(5)
	return b


func _part(world: Node3D) -> MovingPart:
	var list := world.find_children("*", "MovingPart", true, false)
	return list[0] as MovingPart if not list.is_empty() else null


func _test_cycles() -> void:
	var theme := HoleTheme.get_theme("dungeon")
	var g := MovingPart.create("gate", {"period": 4.0, "lift": 0.35}, Transform3D.IDENTITY, theme)
	_check(is_zero_approx(g.offset_at(0.0).y) and is_equal_approx(g.offset_at(1.2).y, 0.35) and is_zero_approx(g.offset_at(3.2).y),
		"a gate starts closed, is fully open a third of the way through and closed again near the end")
	g.params.phase = 0.5
	_check(is_zero_approx(g.offset_at(1.2).y), "phase shifts the cycle")
	var w := MovingPart.create("sliding_wall", {"period": 3.0, "travel": 1.0}, Transform3D.IDENTITY, theme)
	_check(is_zero_approx(w.offset_at(0.0).x) and is_equal_approx(w.offset_at(1.5).x, 1.0) and absf(w.offset_at(3.0).x) < 1e-4,
		"a sliding wall goes out by its travel and back over one period")
	var p := MovingPart.create("piston", {"period": 3.0, "travel": 0.6}, Transform3D.IDENTITY, theme)
	_check(is_zero_approx(p.offset_at(0.0).z) and is_equal_approx(p.offset_at(0.6).z, -0.6) and is_zero_approx(p.offset_at(2.7).z),
		"a piston shoots out fast (towards local -Z), holds, then draws back")
	_check(p.offset_at(0.18).z < -0.2 and p.offset_at(1.5).z > -0.6, "it shoots out much faster than it draws back")
	for n in [g, w, p]:
		n.free()


func _test_settings() -> void:
	var ed := HoleEdit.new(HoleData.new().add_tile("plaza", 0, 0, 0))
	var i := ed.place_object("sliding_wall", Vector2(0.0, 0.0), 0, true)
	_check(i >= 0 and float(ed.hole.objects[i].params.travel) == 1.0, "a sliding wall is placed with its default settings")
	_check(ed.set_object_param(i, "travel", 1.5) and float(ed.hole.objects[i].params.travel) == 1.5, "a setting can be changed")
	_check(not ed.set_object_param(i, "travel", 1.5), "setting the same value again is not an edit")
	ed.undo()
	_check(float(ed.hole.objects[i].params.travel) == 1.0, "undo puts it back")
	ed.set_object_param(i, "period", 5.0)
	var back := HoleData.from_dict(JSON.parse_string(JSON.stringify(ed.hole.to_dict())))
	_check(float(back.objects[0].params.period) == 5.0 and back.objects[0].type == "sliding_wall", "settings save and load with the hole")


func _test_planner() -> void:
	var h := _room("sliding_wall", Vector2(-0.8, 0.0), 0, {"travel": 1.0})
	var pl := HolePlanner.new(h)
	var hit := false
	for o in pl.obstacles:
		if o.kind == "rect":
			var c: Vector2 = o.c
			if absf(c.x - (-0.3)) < 0.01 and absf((o.half as Vector2).x - 0.8) < 0.01:
				hit = true
	_check(hit, "the planner keeps clear of everywhere a sliding wall sweeps")
	var plp := HolePlanner.new(_room("piston", Vector2.ZERO, 90, {}))
	_check(plp.obstacles.size() >= 1, "and of a piston's stroke")
	var plg := HolePlanner.new(_room("gate", Vector2.ZERO, 0, {}))
	var blocks_lane := false
	for o in plg.obstacles:
		if o.kind == "rect" and absf((o.c as Vector2).x) < 0.5:
			blocks_lane = true
	_check(not blocks_lane and plg.obstacles.size() == 2, "a gate only blocks at its side posts (it is open half the time)")


func _test_sliding_wall_pushes() -> void:
	# Wall home centred at x = -0.8 (right face at -0.5), slides +1 m.
	var world := await _build(_room("sliding_wall", Vector2(-0.8, 0.0), 0, {"travel": 1.0, "period": 3.0}))
	var b := await _ball(world, Vector3(0.1, 0, 0))
	_check(b.at_rest, "the ball rests in the wall's path")
	MovingPart.restart_clock()
	await _frames(int(1.6 * 90))
	var x := b.global_position.x
	print("    ball pushed to x = %.2f" % x)
	_check(x > 0.5 + GolfBall.RADIUS - 0.03, "the sliding wall wakes the resting ball and pushes it out of the way")
	await _frames(4 * 90)
	_check(b.at_rest and b.global_position.y > 0.0, "then the ball settles again on the floor")
	world.queue_free()
	await _frames(2)


func _test_piston_shoots() -> void:
	# Ram at the cell centre pushing north (-Z); its face starts at z = -0.15.
	var world := await _build(_room("piston", Vector2.ZERO, 0, {"travel": 0.6, "period": 3.0}))
	var b := await _ball(world, Vector3(0, 0, -0.25))
	MovingPart.restart_clock()
	await _frames(90)
	var z := b.global_position.z
	print("    ball shot to z = %.2f" % z)
	_check(z < -0.9, "the piston shoots the ball well past its stroke")
	world.queue_free()
	await _frames(2)


func _test_gate() -> void:
	# Phase 0.7: closed for the first ~1.2 s of a 4 s cycle.
	var world := await _build(_room("gate", Vector2.ZERO, 0, {"period": 4.0, "phase": 0.7}))
	var b := await _ball(world, Vector3(0, 0, 0.8))
	MovingPart.restart_clock()
	b.putt(Vector3(0, 0, -1), 1.5)
	await _frames(90)
	_check(b.global_position.z > 0.0, "a closed gate turns the ball back (z = %.2f)" % b.global_position.z)
	world.queue_free()
	await _frames(2)
	world = await _build(_room("gate", Vector2.ZERO, 0, {"period": 4.0, "phase": 0.2}))
	b = await _ball(world, Vector3(0, 0, 0.8))
	MovingPart.restart_clock()
	b.putt(Vector3(0, 0, -1), 1.5)
	await _frames(90)
	_check(b.global_position.z < -0.1, "an open gate lets the putt through (z = %.2f)" % b.global_position.z)
	world.queue_free()
	await _frames(2)


## The boss hole's gate: shut until released, then lifts and stays open;
## shut() drops it again. Its bars are merged into one mesh per material.
func _test_held_gate() -> void:
	var g := MovingPart.create("gate", {"hold": "boss", "lift": 1.6, "height": 1.5, "width": 1.9}, Transform3D.IDENTITY, HoleTheme.get_theme("dungeon"))
	g.time_override = 0.0
	var shut0 := g.offset_at(0.0).y
	var later := g.offset_at(100.0).y
	g.release()
	g.time_override = 5.0
	g.release()   # a second call keeps the first time
	var half := g.offset_at(MovingPart.OPEN_TIME / 2.0).y
	var open := g.offset_at(MovingPart.OPEN_TIME + 0.1).y
	var much_later := g.offset_at(200.0).y
	g.shut()
	var again := g.offset_at(300.0).y
	_check(g.is_held() and shut0 == 0.0 and later == 0.0, "a held gate stays shut however long it waits")
	_check(half > 0.0 and half < 1.6 and is_equal_approx(open, 1.6) and is_equal_approx(much_later, 1.6), "released, it lifts over %.1f s and stays open (%.2f, %.2f)" % [MovingPart.OPEN_TIME, half, open])
	_check(again == 0.0 and not g.is_open(), "shut() drops it again")
	var meshes := 0
	for c in g.get_children():
		if c is MeshInstance3D:
			meshes += 1
	_check(meshes <= 2, "its bars draw as one mesh per material (%d)" % meshes)
	g.free()


func _test_gate_on_ball() -> void:
	# A ball resting right under the gate as it drops.
	var world := await _build(_room("gate", Vector2.ZERO, 0, {"period": 4.0, "phase": 0.3}))
	var b := await _ball(world, Vector3(0.1, 0, 0))
	MovingPart.restart_clock()
	var low := 1.0
	for i in 3 * 90:
		await physics_frame
		low = minf(low, b.global_position.y)
	var gate := _part(world)
	print("    ball after the gate dropped on it: %s (lowest y %.3f), gate at y %.3f" % [b.global_position, low, gate.position.y if gate else -1.0])
	_check(low > GolfBall.RADIUS - 0.02 and absf(b.global_position.x) < 3.0, "a gate dropping on a ball does not push it through the floor")
	_check(absf(b.global_position.z) > GolfBall.RADIUS or (gate != null and gate.position.y > 0.03), "the ball ends up out from under the gate (or the gate rests on it)")
	world.queue_free()
	await _frames(2)


## A ball rolled into the side of a resting part bounces off like a rail,
## not dead (Casey 2026-11-30: it thudded and stopped on a piston).
func _test_bounce_off_sides() -> void:
	for type in ["piston", "sliding_wall"]:
		# Period 10 and timing near the end of the cycle: the part sits still at home.
		var world := await _build(_room(type, Vector2.ZERO, 0, {"period": 10.0, "phase": 0.9}))
		var b := await _ball(world, Vector3(-1.2, 0, 0))
		b.putt(Vector3(1, 0, 0), 1.5)
		var in_speed := 0.0
		var back_speed := 0.0
		for i in 120:
			await physics_frame
			if b.linear_velocity.x > 0.0 and back_speed == 0.0:
				in_speed = b.linear_velocity.x
			elif b.linear_velocity.x < 0.0:
				back_speed = maxf(back_speed, -b.linear_velocity.x)
		var ratio := back_speed / maxf(in_speed, 0.001)
		print("    %s: hits at %.2f m/s, comes back at %.2f m/s (%d%%)" % [type, in_speed, back_speed, roundi(ratio * 100)])
		_check(ratio > 0.55, "a ball bounces off the side of a %s like a rail (%d%% of its speed)" % [type, roundi(ratio * 100)])
		world.queue_free()
		await _frames(2)
