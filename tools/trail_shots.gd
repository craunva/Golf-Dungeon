extends SceneTree
## Renders the ball trail to PNGs for checking by eye: the follow cam during a
## firm putt on Crypt Sampler, and a side view of the Bounce Lab drop.
##   godot --path . -s res://tools/trail_shots.gd -- --out=<path prefix>
## Needs a window (not --headless). Uses throwaway settings files.

const DP := preload("res://scripts/desktop_player.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://trail_"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	DP.settings_path = "user://trail_shots_settings.cfg"
	BallTrail.settings_path = DP.settings_path
	BallTrail.enabled = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))

	var main := await _load("res://holes/crypt_sampler.json")
	main.take_putt(main.player.aim_direction(), 3.5)
	await _secs(0.35)
	await _shot(out + "follow_a.png")
	await _secs(0.5)
	await _shot(out + "follow_b.png")
	main.queue_free()
	await process_frame

	main = await _load("res://holes/bounce_lab.json")
	var dir: Vector3 = main.player.aim_direction()
	var side := dir.cross(Vector3.UP).normalized()
	var start: Vector3 = main.ball.global_position
	var cam := Camera3D.new()
	main.add_child(cam)
	cam.global_position = start + dir * 1.4 + side * 1.6 + Vector3(0, 1.1, 0)
	cam.look_at(start + dir * 1.4 - Vector3(0, 0.3, 0))
	cam.make_current()
	main.take_putt(dir, 3.2)
	await _secs(0.55)
	cam.make_current()
	await _shot(out + "drop_a.png")
	await _secs(0.25)
	cam.make_current()
	await _shot(out + "drop_b.png")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))
	quit(0)


func _load(path: String) -> Node:
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = path
	root.add_child(main)
	current_scene = main
	await _secs(0.7)
	return main


func _secs(s: float) -> void:
	await create_timer(s).timeout


func _shot(path: String) -> void:
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png(path)
	print("wrote ", path)
