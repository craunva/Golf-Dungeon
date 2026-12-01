extends SceneTree
## Renders the desktop putting views to PNGs for checking by eye: the mouse
## swing drawn back, crouched to read, the follow cam mid-roll, the options.
##   godot --path . -s res://tools/desktop_shots.gd -- --hole=res://holes/crypt_sampler.json --out=<path prefix>
## Needs a window (not --headless). Uses a throwaway settings file.

const DP := preload("res://scripts/desktop_player.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"hole": "res://holes/crypt_sampler.json", "out": "user://desktop_"}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	DP.settings_path = "user://desktop_shots_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = args.hole
	root.add_child(main)
	current_scene = main
	await _frames(40)
	var dp: Node = main.player

	# Mouse swing at the top of a 30 cm backswing.
	dp.start_swing()
	for i in 15:
		dp.swing_move(20.0)
		await create_timer(1.0 / 60.0).timeout
	await _frames(5)
	await _shot(args.out + "swing.png")
	dp.end_swing()

	# Crouched.
	dp._crouch_key = true
	await _frames(60)
	await _shot(args.out + "crouch.png")
	dp._crouch_key = false
	await _frames(60)

	# Follow cam a moment into a firm putt.
	main.take_putt(dp.aim_direction(), 3.5)
	await _frames(70)
	await _shot(args.out + "follow.png")
	for i in 600:
		await create_timer(0.02).timeout
		if main.ball.at_rest:
			break
	await _frames(60)
	await _shot(args.out + "after.png")

	# Tempo wobble: follow-through with the face closed by the full 3 degrees,
	# seen close up from behind.
	var dist: float = dp.distance
	dp.distance = 0.6
	dp.start_swing()
	dp._swing_hit = true
	dp._face_turn = deg_to_rad(DP.WOBBLE_MAX_DEG)
	dp._swing_target = -0.12
	await _frames(20)
	await _shot(args.out + "wobble.png")
	dp.end_swing()
	dp._face_turn = 0.0
	dp.distance = dist
	dp.last_swing = {"head": 1.42, "ball": 1.48, "turn": 1.6}
	dp.show_options(true)
	await _frames(5)
	await _shot(args.out + "options.png")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))
	quit(0)


## Waits about n frames' worth of time at 60 fps (the window may run much faster).
func _frames(n: int) -> void:
	await create_timer(n / 60.0).timeout


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var err := img.save_png(ProjectSettings.globalize_path(path) if path.begins_with("user://") or path.begins_with("res://") else path)
	var dp: Node = current_scene.player
	print("saved %s (%s) ball=%s cam=%s crouch=%.2f following=%s dist=%.2f pitch=%.2f" % [path, error_string(err), current_scene.ball.global_position, dp.camera.global_position, dp.crouch, dp._following, dp._follow_dist, dp._follow_pitch])
