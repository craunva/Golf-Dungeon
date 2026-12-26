extends SceneTree
## Visual check of the ghost player bodies in game (needs a window):
##   godot --path . -s res://tools/ghost_shots.gd [-- --hole=res://holes/x.json --out=C:/tmp/ghost]
## Saves: our own ghost from the desktop aim camera, all four bodies on the
## hole in player colours, each body close, a dressed one, and a ghost
## walking past and turning (the hem trailing, then swinging back).

var out := "res://tools/blender/ghost_renders/ingame"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60   # the walk below steps 1/60 s a frame
	GhostLook.settings_path = "user://ghost_shots_settings.cfg"
	GhostLook.reload()
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/crypt_sampler.json"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hole="):
			main.hole_path = a.trim_prefix("--hole=")
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	root.add_child(main)
	await _frames(60)
	await _save("own_desktop")

	# Everyone else: the four bodies by the tee, in player colours.
	var ball: GolfBall = main.ball
	var tee: Vector3 = ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
	var to_cup: Vector3 = main.hole.cup - main.hole.tee
	to_cup.y = 0
	to_cup = to_cup.normalized()
	var side := to_cup.cross(Vector3.UP).normalized()
	main.own_ghost.visible = false
	var ghosts: Array[GhostAvatar] = []
	for i in GhostLook.BODIES.size():
		var g := GhostAvatar.make({"body": GhostLook.BODIES[i]}, GhostBall.COLORS[i])
		main.add_child(g)
		var at: Vector3 = tee + to_cup * (1.3 + i * 1.1) + side * ((i % 2) * 0.7 - 0.35)
		var face := -to_cup
		g.set_target(at, atan2(-face.x, -face.z), true)
		ghosts.append(g)
	var cam := Camera3D.new()
	main.add_child(cam)
	cam.current = true
	cam.fov = 60
	var eye: Vector3 = tee - to_cup * 1.2 + Vector3(0, 1.3, 0)
	cam.look_at_from_position(eye, tee + to_cup * 2.8 + Vector3(0, 0.5, 0))
	await _frames(20)
	await _save("lineup")
	# Cost: the same view with and without the four ghosts.
	var with: Array = await _render_info()
	for g in ghosts:
		g.visible = false
	await _frames(4)
	var without: Array = await _render_info()
	for g in ghosts:
		g.visible = true
	print("four ghosts add %d draw calls and %d primitives (%s with, %s without)" % [with[0] - without[0], with[1] - without[1], with, without])
	# One other golfer as our desktop camera sees them, down the fairway.
	cam.current = false
	for g in ghosts:
		g.visible = false
	ghosts[1].visible = true
	var aim: Vector3 = main.player.aim_direction()
	var aim_right := aim.cross(Vector3.UP)
	ghosts[1].set_target(tee + aim * 4.5 + aim_right * 0.6, atan2(aim.x, aim.z), true)   # facing us
	await _frames(10)
	await _save("other_player_view")
	cam.current = true
	for g in ghosts:
		g.visible = true
	ghosts[1].set_target(tee + to_cup * (1.3 + 1.1) + side * 0.35, atan2(to_cup.x, to_cup.z), true)
	for i in ghosts.size():
		var g := ghosts[i]
		var gp := g.global_position
		cam.look_at_from_position(gp - g.global_basis.z * -2.0 + Vector3(0, 0.9, 0) + side * 0.4, gp + Vector3(0, 0.6, 0))
		await _frames(6)
		await _save("body_%s" % GhostLook.BODIES[i])
	# The horned helm and argyle sheet on the shroud.
	ghosts[0].set_look({"body": "shroud", "cloth": "argyle", "hat": "horned"})
	var g0 := ghosts[0]
	cam.look_at_from_position(g0.global_position + g0.global_basis.z * 2.0 + Vector3(0, 1.0, 0) + side * 0.4, g0.global_position + Vector3(0, 0.7, 0))
	await _frames(6)
	await _save("hat_argyle")
	ghosts[0].set_look({"body": "shroud"})

	# Moving: the wanderer glides sideways past the camera, then stops.
	for g in ghosts:
		g.visible = false
	var mover := ghosts[3]   # drifter
	mover.visible = true
	var start := tee + to_cup * 0.8
	var head := atan2(-to_cup.x, -to_cup.z)
	mover.set_target(start, head, true)
	main.player.club_node().visible = false
	main.player.set_process(false)
	cam.look_at_from_position(tee + to_cup * 2.0 + side * 3.2 + Vector3(0, 1.0, 0), tee + to_cup * 2.0 + Vector3(0, 0.6, 0))
	await _frames(30)
	await _save("move_0_still")
	var speed := 2.0
	var t := 0.0
	var dt := 1.0 / 60.0
	while t < 1.2:
		mover.set_target(start + to_cup * speed * t, head)
		await process_frame
		t += dt
	await _save("move_1_moving")
	# Stop dead: the hem swings past and settles.
	var stop := mover._target
	var peak := 0.0
	for i in 40:
		mover.set_target(stop, head)
		await process_frame
		var sw: Vector2 = mover.sway_state().sway
		if i == 14:
			await _save("move_2_overshoot")
		peak = maxf(peak, sw.length())
	await _save("move_3_settled")
	# A quick turn.
	var yaw0 := head
	for i in 20:
		mover.set_target(stop, yaw0 + PI * 0.5 * (i + 1) / 20.0)
		await process_frame
	await _save("turn")
	# Our own ghost from a far third-person camera (it hides from the aim view).
	mover.visible = false
	main.own_ghost.visible = true
	main.player.club_node().visible = true
	var og: GhostAvatar = main.own_ghost
	cam.look_at_from_position(og.global_position - to_cup * 2.6 + side * 1.6 + Vector3(0, 2.2, 0), og.global_position + side * 0.4)
	await _frames(10)
	await _save("own_far")
	print("ghost shots done; peak sway after stopping ", peak)
	quit()


func _save(what: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "%s_%s.png" % [out, what]
	root.get_texture().get_image().save_png(path)
	print("saved ", ProjectSettings.globalize_path(path))


func _render_info() -> Array:
	await _frames(2)
	await RenderingServer.frame_post_draw
	return [RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)]


func _frames(n: int) -> void:
	for i in n:
		await process_frame
