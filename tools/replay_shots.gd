extends SceneTree
## Visual check of the putt replay (needs a window):
##   godot --path . -s res://tools/replay_shots.gd [-- --hole=res://holes/x.json --out=C:/tmp/replay]
## Putts toward the cup, then saves each replay view mid-putt, and the VR
## floating screen as a desktop camera would see it plus its own picture.

var out := "user://replay"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/crypt_sampler.json"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hole="):
			main.hole_path = a.trim_prefix("--hole=")
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	root.add_child(main)
	await _frames(60)
	var ball: GolfBall = main.ball
	var d: Vector3 = main.hole.cup - main.hole.tee
	main.take_putt(Vector3(d.x, 0, d.z), 4.0, 12.0)
	var t := 0
	while not ball.at_rest and t < 1800:
		await physics_frame
		t += 1
	await _frames(10)
	var replay: PuttReplay = main.replay
	replay.play()
	for v in PuttReplay.View.size():
		replay.view = v as PuttReplay.View
		replay.time = replay.duration() * 0.4
		replay._show_pose()
		replay._place_camera(true)
		await _frames(4)
		_save(root.get_texture().get_image(), "view_%d_%s" % [v, PuttReplay.VIEW_NAMES[v].replace(" ", "_")])
	replay.stop()
	await _frames(3)
	replay.force_vr = true
	replay.view = PuttReplay.View.SIDE
	replay.play()
	replay.time = replay.duration() * 0.4
	replay._show_pose()
	replay._place_camera(true)
	await _frames(6)
	_save(replay._screen_view.get_texture().get_image(), "vr_screen_picture")
	_save(root.get_texture().get_image(), "vr_screen_in_world")
	replay.stop()
	quit()


func _save(img: Image, what: String) -> void:
	var path := "%s_%s.png" % [out, what]
	img.save_png(path)
	print("saved ", ProjectSettings.globalize_path(path))


func _frames(n: int) -> void:
	for i in n:
		await process_frame
