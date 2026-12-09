extends SceneTree
## Hidden pipes (2026-12-03, Casey): a mouth in the floor, the ball carried
## out of sight to an exit on a lower floor, rolling out of a stone hood.
## Content suite: run_tests.ps1 -Content or `run_tests.ps1 pipes`.

var failures := 0
var main: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var h := pipe_hole()
	_test_data(h)
	_test_edit(h)
	await _test_play(h)
	await _test_workshop()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## Tee and a dead end up on a 0.5 m terrace; the cup down on the floor two
## cells east, reached only through a pipe from the dead end.
static func pipe_hole(with_pipe := true) -> HoleData:
	var h := HoleData.new()
	h.hole_name = "Pipe test"
	h.add_tile("tee", 0, 1, 0, 0)
	h.add_tile("dead_end", 0, 1, -1, 0)
	h.add_tile("plaza", 2, 0, -1, 0)
	h.add_tile("cup", 2, 0, -2, 0)
	if with_pipe:
		h.add_object("pipe", 0, 1, -1, 0, {"to": [4.0, 0.6]})   # mouth (0, -2), exit (4, -1.4), out north
	h.par = 3
	h.refresh()
	return h


func _test_data(h: HoleData) -> void:
	var layout := HoleLayout.new(h)
	var pp: Array = layout.pipes()
	_check(pp.size() == 1 and (pp[0].mouth as Vector3).is_equal_approx(Vector3(0, 0.5, -2)) and (pp[0].exit as Vector3).is_equal_approx(Vector3(4, 0, -1.4)) and pp[0].ok,
			"the pipe's mouth is up on the terrace and its exit on the floor below")
	_check((pp[0].dir as Vector3).is_equal_approx(Vector3(0, 0, -1)), "it lets the ball out northwards (r 0)")
	_check(HoleValidator.check(h).ok, "the pipe joins the terrace to the cup for the path check %s" % [HoleValidator.check(h).errors])
	_check(not HoleValidator.check(pipe_hole(false)).ok, "without it there is no path")
	var planner := HolePlanner.new(h)
	var shots := planner.tee_shots()
	_check(shots >= 2 and shots <= 3, "the planner putts into the mouth and on from where it comes out (%d putts)" % shots)
	var first := planner.next_shot(h.tee)
	_check(not first.is_empty() and (first.target as Vector3).distance_to(Vector3(0, 0.5, -2)) < 0.01,
			"its first putt aims at the mouth (%.2f m/s)" % (first.get("speed", 0.0)))
	_check(HolePlanner.new(pipe_hole(false)).tee_shots() == -1, "no pipe, no plan")
	_check(BallPhysics.pipe_exit_speed(1.0, 0.5) > BallPhysics.pipe_exit_speed(1.0, 0.0) and BallPhysics.pipe_exit_speed(0.0, 0.0) == BallPhysics.PIPE_MIN_EXIT,
			"a deeper drop lets it out faster, never slower than the minimum")


func _test_edit(h: HoleData) -> void:
	var ed := HoleEdit.new(h.duplicate_hole())
	var i := ed.hole.objects.size() - 1
	_check(ed.set_pipe_exit(i, Vector2(0.2, -2.0), 0) != "", "an exit too near the mouth is refused")
	_check(ed.set_pipe_exit(i, Vector2(8, -2), 0) != "", "an exit with no floor is refused")
	_check(ed.set_pipe_exit(i, Vector2(4, -1.2), 180) != "", "an exit facing into a rail is refused")
	_check(ed.set_pipe_exit(i, Vector2(4, -1.6), 0) == "" and is_equal_approx(float(ed.hole.objects[i].params.to[1]), 0.4), "a good exit is set")
	_check(HoleLayout.new(ed.hole).pipes()[0].mouth.is_equal_approx(Vector3(0, 0.5, -2)), "and the mouth stays put")
	ed.undo()
	_check(is_equal_approx(float(ed.hole.objects[i].params.to[1]), 0.6), "undo puts the old exit back")
	var clip := {"tiles": [], "edges": [], "squares": [], "square_rails": [], "objects": [{"o": ed.hole.objects[i].duplicate(true), "xz": Vector2(0, -2)}]}
	var turned := HoleEdit.rotate_clip(clip, 1)
	var to: Array = turned.objects[0].o.params.to
	_check(Vector2(float(to[0]), float(to[1])).is_equal_approx(TileCatalog.rotate_point(Vector2(4, 0.6), 90)), "turning a selection turns the pipe's exit with it")


func _test_play(h: HoleData) -> void:
	main = load("res://main.tscn").instantiate()
	main.hole_data = h
	root.add_child(main)
	for i in 20:
		await physics_frame
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var down := func(x: float, z: float) -> Dictionary:
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 2, z), Vector3(x, -1, z))
		q.collision_mask = HoleBuilder.FLOOR_LAYER
		return space.intersect_ray(q)
	_check(down.call(0.0, -2.0).is_empty() or down.call(0.0, -2.0).position.y < 0.3, "the mouth is a real hole in the floor")
	_check(not down.call(0.15, -2.0).is_empty() and absf(down.call(0.15, -2.0).position.y - 0.5) < 0.01, "with floor right beside it")
	var ball: GolfBall = main.ball
	_check(ball.pipes.size() == 1, "the ball knows the pipe")
	# A gentle putt from the tee drops in, vanishes and comes out below.
	var shot := HolePlanner.new(h).next_shot(h.tee)
	ball.place(h.tee)
	for i in 4:
		await physics_frame
	ball.putt(shot.dir, shot.speed)
	var hidden := false
	var out_at := Vector3.INF
	var last_seen_y := INF
	for i in 600:
		await physics_frame
		if not hidden and ball.visible and not ball.in_pipe():
			last_seen_y = ball.global_position.y
		if ball.in_pipe():
			hidden = hidden or not ball.visible
		elif hidden and out_at == Vector3.INF:
			out_at = ball.global_position
		if out_at != Vector3.INF and ball.at_rest:
			break
	_check(hidden, "a gentle putt drops into the mouth and the ball is hidden")
	_check(last_seen_y < 0.5 - GolfBall.RADIUS * 2.0 - 0.05,
			"it is seen to fall all the way into the mouth before it vanishes (last seen at y %.3f, rim 0.5)" % last_seen_y)
	_check(out_at != Vector3.INF and Vector2(out_at.x, out_at.z).distance_to(Vector2(4, -1.4)) < 0.15 and absf(out_at.y - GolfBall.RADIUS) < 0.03,
			"it comes out at the exit on the floor below (%s)" % out_at)
	var rest := ball.global_position
	_check(ball.at_rest and rest.z < -1.6 and absf(rest.y - GolfBall.RADIUS) < 0.01 and rest.x > 3.5 and rest.x < 4.5, "it rolls out northwards and stops (%s)" % rest)
	# A firm putt skims over the mouth (the cup's lip rules).
	ball.place(Vector3(0, 0.5, -0.4))
	for i in 4:
		await physics_frame
	ball.putt(Vector3.FORWARD, 4.0)
	var dropped := false
	for i in 200:
		await physics_frame
		dropped = dropped or ball.in_pipe()
		if ball.global_position.z < -2.4:
			break
	_check(not dropped, "a firm putt skims over the mouth")
	# The desktop follow camera holds while the ball is in the pipe, then
	# cuts to the exit (no glide across that gives the trick away).
	var cam: Camera3D = main.player.camera if "camera" in main.player else null
	if cam:
		var shot2 := HolePlanner.new(h).next_shot(h.tee)
		ball.place(h.tee)
		for i in 10:
			await physics_frame
		main.take_putt(shot2.dir, shot2.speed)
		var held := true
		var held_at := Vector3.INF
		var jump := 0.0
		var last := cam.global_position
		var was_in := false
		for i in 600:
			await process_frame
			var now := cam.global_position
			if ball.in_pipe():
				if held_at == Vector3.INF:
					held_at = now
				held = held and now.distance_to(held_at) < 0.01
				was_in = true
			elif was_in:
				# process_frame fires before the camera's own _process, so
				# look at the next couple of frames' moves.
				jump = maxf(jump, now.distance_to(last))
				if jump > 1.0 or i > 590:
					break
			last = now
		_check(was_in and held, "the camera holds still while the ball is in the pipe")
		_check(jump > 1.0, "and cuts to the exit when it comes out (%.2f m in one frame)" % jump)
	# Exit settings: x2 speed rolls further; a spread varies the aim.
	var pipe_o: Dictionary = h.objects.filter(func(o): return o.type == "pipe")[0]
	var outs := []
	for setting in [[1.0, 0.0], [2.0, 0.0], [1.0, 25.0], [1.0, 25.0], [1.0, 25.0]]:
		pipe_o.params.speed = setting[0]
		pipe_o.params.spread = setting[1]
		ball.pipes = HoleLayout.new(h).pipes()
		ball.place(Vector3(0, 0.5, -1.0))
		for i in 4:
			await physics_frame
		ball.putt(Vector3.FORWARD, 1.5)
		var vel := Vector3.ZERO
		var was := false
		for i in 600:
			await physics_frame
			if ball.in_pipe():
				was = true
			elif was and vel == Vector3.ZERO:
				vel = ball.linear_velocity
			if was and ball.at_rest and not ball.in_pipe():
				break
		outs.append([vel, ball.global_position])
	_check(outs[1][0].length() > outs[0][0].length() * 1.8 and outs[1][1].z < outs[0][1].z, "speed x2 lets it out twice as fast and it rolls further (%.2f vs %.2f m/s)" % [outs[1][0].length(), outs[0][0].length()])
	var xs := [outs[2][0].x, outs[3][0].x, outs[4][0].x]
	_check(absf(outs[0][0].x) < 0.01 and xs.max() - xs.min() > 0.05, "with no spread it comes out straight; with a spread the aim varies (%s)" % [xs])
	pipe_o.params.speed = 1.0
	pipe_o.params.spread = 0.0
	ball.pipes = HoleLayout.new(h).pipes()
	main.queue_free()
	await process_frame


const WorkshopBase := preload("res://scripts/editor/workshop_base.gd")


## Placing a pipe in the workshop: mouth, then exit.
func _test_workshop() -> void:
	WorkshopBase.AUTOSAVE = "user://test_pipes_autosave.json"
	WorkshopBase.AUTOSAVE_PATH = "user://test_pipes_autosave_path.txt"
	WorkshopBase.force_vr = true
	WorkshopBase.session = HoleEdit.new(pipe_hole(false))
	var ws: Node = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	for i in 2:
		await process_frame
	ws.set_brush("pipe")
	_check(ws._brush_buttons.has("pipe"), "Pipe is on the Objects palette")
	_check(ws.tool_at(Vector3(0, 0.5, -2), true), "the first pull places the mouth")
	_check(ws._pipe_pending >= 0, "and waits for the exit")
	_check(not ws.tool_at(Vector3(8, 0, -2), true) and ws._pipe_pending >= 0, "an exit off the floor is refused and it keeps waiting")
	_check(ws.tool_at(Vector3(4, 0, -1.4), true) and ws._pipe_pending < 0, "the second pull sets the exit")
	var pp: Array = HoleLayout.new(ws.edit.hole).pipes()
	_check(pp.size() == 1 and (pp[0].exit as Vector3).distance_to(Vector3(4, 0, -1.5)) < 0.15 and HoleValidator.check(ws.edit.hole).ok,
			"the hole is playable through the new pipe")
	_check(ws.part_summary().begins_with("Pipe exit") and ws._part_box.visible, "its exit settings show under the objects")
	var shown: Array = ws._part_buttons.filter(func(pr): return pr[1].visible).map(func(pr): return pr[0])
	_check(shown == ["Slower", "Faster", "Narrower", "Wider"], "only speed and spread buttons show for a pipe %s" % [shown])
	ws.adjust_part("period", -0.5)
	ws.adjust_part("width", 1.0)
	ws.adjust_part("width", 1.0)
	var po: Dictionary = ws.edit.hole.objects[pp[0].index]
	_check(is_equal_approx(float(po.params.speed), 1.25) and is_equal_approx(float(po.params.spread), 10.0), "Faster and Wider step speed and spread (x%.2f, ±%d°)" % [float(po.params.speed), float(po.params.spread)])
	ws.edit.undo()
	_check(is_equal_approx(float(ws.edit.hole.objects[pp[0].index].params.spread), 5.0), "each step is one undo")
	ws.queue_free()
	await process_frame
	WorkshopBase.force_vr = false
	WorkshopBase.session = null
