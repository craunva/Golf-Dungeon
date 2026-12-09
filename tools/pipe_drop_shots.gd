extends SceneTree
## Renders a ball dropping into a pipe mouth, frame by frame, from a low camera
## beside the mouth, to check by eye that it falls all the way in before it
## vanishes.
##   godot --path . -s res://tools/pipe_drop_shots.gd -- --out=<path prefix>
## Needs a window (not --headless). One picture per physics step.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"hole": "res://holes/pipe_sampler.json", "out": "user://pipe_drop_"}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = args.hole
	root.add_child(main)
	current_scene = main
	await create_timer(0.7).timeout
	var ball: GolfBall = main.ball
	var mouth: Vector3 = ball.pipes[0].mouth
	# Roll in from 30 cm away, slowly, so it drops near the middle.
	var from := mouth + Vector3(0.3, GolfBall.RADIUS, 0)
	var cam := Camera3D.new()
	cam.fov = 40
	root.add_child(cam)
	cam.global_position = mouth + Vector3(-0.05, 0.22, 0.38)
	cam.look_at(mouth + Vector3(0, -0.02, 0))
	cam.make_current()
	ball.place(from)
	await create_timer(0.2).timeout
	ball.putt(Vector3.LEFT, 0.9)
	var n := 0
	var hidden_ticks := 0
	var seen_mouth := false
	for i in 400:
		await physics_frame
		await process_frame
		await process_frame
		var near := Vector2(ball.global_position.x - mouth.x, ball.global_position.z - mouth.z).length() < 0.12
		seen_mouth = seen_mouth or near
		if seen_mouth:
			print("tick %d  y below rim %.3f  visible %s" % [i, mouth.y + 0.0 - ball.global_position.y, ball.visible])
			root.get_texture().get_image().save_png(args.out + "%03d.png" % n)
			n += 1
		if not ball.visible:
			hidden_ticks += 1
			if hidden_ticks > 2:
				break
	print("frames: ", n)
	quit(0)
