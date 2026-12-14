extends SceneTree
## Close-ups of the golf ball's dimples for checking by eye: a macro shot, the
## desktop view and a standing VR-height view, on two holes.
##   godot --path . -s res://tools/ball_shots.gd -- --out=<path prefix>
## Needs a window (not --headless).

const DP := preload("res://scripts/desktop_player.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://ball_"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	DP.settings_path = "user://ball_shots_settings.cfg"
	BallTrail.settings_path = DP.settings_path
	BallLook.settings_path = DP.settings_path
	for hole in [["crypt", "res://holes/crypt_sampler.json"], ["styleA", "res://holes/style_test/style_a_palette.json"]]:
		var main := await _load(hole[1])
		var ball: Node3D = main.ball
		var dir: Vector3 = main.player.aim_direction()
		var side := dir.cross(Vector3.UP).normalized()
		var p := ball.global_position
		await _shot(out + hole[0] + "_desktop.png")
		var cam := Camera3D.new()
		cam.fov = 60
		main.add_child(cam)
		cam.global_position = p + dir * 0.12 + side * 0.04 + Vector3(0, 0.05, 0)
		cam.look_at(p)
		cam.make_current()
		await _shot(out + hole[0] + "_macro.png")
		# Standing golfer beside the ball, eyes 1.6 m up.
		cam.fov = 90
		cam.global_position = p - side * 0.35 - dir * 0.15 + Vector3(0, 1.6, 0)
		cam.look_at(p)
		await _shot(out + hole[0] + "_vr.png")
		# Crouched or leaning in for a putt: head 0.5 m from the ball.
		cam.fov = 90
		cam.global_position = p - side * 0.3 - dir * 0.1 + Vector3(0, 0.4, 0)
		cam.look_at(p)
		await _shot(out + hole[0] + "_vr_lean.png")
		# A putt in progress, so the dimples show the ball rolling.
		main.take_putt(dir, 1.2)
		await create_timer(0.4).timeout
		var q := ball.global_position
		cam.global_position = q - side * 0.25 + dir * 0.15 + Vector3(0, 0.15, 0)
		cam.look_at(q)
		await _shot(out + hole[0] + "_rolling.png")
		main.queue_free()
		await process_frame
	await _styles(out)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))
	quit(0)


## Every ball style on the Style A tee, close up, then all seven in a row.
func _styles(out: String) -> void:
	var main := await _load("res://holes/style_test/style_a_palette.json")
	var ball: Node3D = main.ball
	var dir: Vector3 = main.player.aim_direction()
	var side := dir.cross(Vector3.UP).normalized()
	var p := ball.global_position
	var cam := Camera3D.new()
	cam.fov = 40
	main.add_child(cam)
	cam.global_position = p + dir * 0.13 + side * 0.03 + Vector3(0, 0.05, 0)
	cam.look_at(p)
	cam.make_current()
	for i in BallLook.STYLES.size():
		BallLook.set_style(i)
		await _shot(out + "style_%d.png" % i)
	# A row of all seven, as the menu cycles through them.
	for i in BallLook.STYLES.size():
		var mi := MeshInstance3D.new()
		mi.mesh = BallLook.mesh(GolfBall.RADIUS)
		mi.material_override = BallLook.material(i)
		main.add_child(mi)
		mi.global_position = p + side * (0.06 * (i - 3)) + dir * 0.12
		mi.rotation = Vector3(0.4 * i, 0.9 * i, 0.2)
	ball.visible = false
	cam.fov = 50
	cam.global_position = p + dir * 0.45 + Vector3(0, 0.12, 0)
	cam.look_at(p + dir * 0.12)
	await _shot(out + "styles_row.png")
	BallLook.set_style(5)
	main.player.show_options(true)
	await _shot(out + "options.png")
	BallLook.set_style(0)
	main.queue_free()
	await process_frame


func _load(path: String) -> Node:
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = path
	root.add_child(main)
	current_scene = main
	await create_timer(0.8).timeout
	return main


func _shot(path: String) -> void:
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png(path)
	print("wrote ", path)
