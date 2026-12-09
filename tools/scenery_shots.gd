extends SceneTree
## Pictures of a hole with its backdrop room (Scenery), for checking by eye:
## the desktop putting view, an eye-level look from the tee, a high overview
## and the far corner looking back.
##   godot --path . -s res://tools/scenery_shots.gd -- [--hole=res://holes/crypt_hall.json] --out=<path prefix>
## Needs a window (not --headless).

const DP := preload("res://scripts/desktop_player.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://scenery_"
	var hole := "res://holes/crypt_hall.json"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--hole="):
			hole = a.trim_prefix("--hole=")
	DP.settings_path = "user://scenery_shots_settings.cfg"
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = hole
	root.add_child(main)
	current_scene = main
	await create_timer(1.0).timeout
	await _shot(out + "putt_view.png")

	var room: Node3D = main.scenery
	var c: Vector3 = room.global_position if room else Vector3.ZERO
	var tee: Vector3 = main.ball.global_position
	var cam := Camera3D.new()
	cam.fov = 75
	main.add_child(cam)
	var views := [
		["tee_eye", tee + Vector3(0, 1.6, 1.2), tee + Vector3(0, 1.2, -6)],
		["overview", c + Vector3(-17, 22, 17), c],
		["corner", c + Vector3(11.5, 1.9, -11.5), c + Vector3(-4, 0.8, 4)],
		["wall_close", c + Vector3(0, 1.7, 8), c + Vector3(-12, 1.6, 9)],
		["north_end", c + Vector3(1.5, 1.8, -4), c + Vector3(0, 1.0, -12)],
	]
	for v in views:
		cam.global_position = v[1]
		cam.look_at(v[2])
		cam.make_current()
		await _shot(out + v[0] + ".png")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))
	quit(0)


func _shot(path: String) -> void:
	for i in 3:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(path)
	print("wrote ", path)
