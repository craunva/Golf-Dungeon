extends SceneTree
## Visual check of who-may-putt see-through (needs a window):
##   godot --path . -s res://tools/see_through_shots.gd [-- --out=C:/tmp/see]
## Saves: the desktop aim view with two other golfers' ghosts standing on the
## line, solid (we wait) and see-through (we may putt), and a club beside our
## real one at the ball, solid next to the waiting see-through look.

var out := "res://tools/blender/ghost_renders/see_through"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	GhostLook.settings_path = "user://see_through_shots_settings.cfg"
	GhostLook.reload()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/crypt_sampler.json"
	root.add_child(main)
	await _frames(60)
	var ball: GolfBall = main.ball
	var at: Vector3 = ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
	var dir: Vector3 = main.player.aim_direction()
	var side := dir.cross(Vector3.UP).normalized()
	var ghosts: Array[GhostAvatar] = []
	for i in 2:
		var g := GhostAvatar.make({"body": ["shroud", "drifter"][i]}, GhostBall.COLORS[i + 1])
		main.add_child(g)
		g.set_target(at + dir * (1.6 + i * 1.4) + side * (0.25 - i * 0.5), atan2(dir.x, dir.z), true)
		ghosts.append(g)
	await _frames(20)
	await _save("aim_solid")
	for g in ghosts:
		g.see_through = true
	await _frames(40)
	await _save("aim_see_through")
	for g in ghosts:
		g.visible = false
	# Our club at the ball (solid, we may putt) and a copy beside it as it
	# looks while we wait.
	var club: Node3D = main.player.club_node()
	var copy := PutterModel.build()
	main.add_child(copy)
	copy.global_transform = club.global_transform.translated(side * 0.25)
	PutterModel.set_transparency(copy, PutterModel.WAIT_TRANSPARENCY)
	var cam := Camera3D.new()
	main.add_child(cam)
	cam.current = true
	cam.fov = 50
	var head: Vector3 = club.get_node("Head").global_position
	cam.look_at_from_position(head - dir * 1.0 + side * 0.4 + Vector3(0, 0.55, 0), head + side * 0.12 + Vector3(0, 0.2, 0))
	await _frames(10)
	await _save("club_solid_vs_waiting")
	quit()


func _save(what: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "%s_%s.png" % [out, what]
	root.get_texture().get_image().save_png(path)
	print("saved ", ProjectSettings.globalize_path(path))


func _frames(n: int) -> void:
	for i in n:
		await process_frame
