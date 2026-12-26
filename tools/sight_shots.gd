extends SceneTree
## The aim view with a wall between the camera and the ball: the ball is put
## by the tee's rails and looked at from low down, from four sides (one sheet).
##   godot --path . -s res://tools/sight_shots.gd -- --desktop --hole=res://holes/crypt_sampler.json --out=<path prefix> [--at=x,y,z] [--dist=1.4] [--pitch=-8]
## or --chapter=chapter_1 [--index=0] [--random=0] for a hole in its scenery.
## Needs a window (not --headless; --position -3000,-3000 keeps it out of the way).

const DP := preload("res://scripts/desktop_player.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(60.0).timeout.connect(quit.bind(1))   # never hangs on an error
	var args := {"hole": "res://holes/crypt_sampler.json", "out": "user://sight_", "at": "", "dist": "1.4", "pitch": "-8", "chapter": "", "index": "0", "random": "0"}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	DP.settings_path = "user://sight_shots_settings.cfg"
	var main: Node
	if args.chapter != "":   # its handcrafted hole number --index (0 the first), scenery and all
		var def := ChapterDef.load_file("res://chapters/%s.json" % args.chapter)
		def.random_holes = int(args.random)
		var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, 21, RunState.LENGTH, def)
		await d.start()
		while current_scene == null or current_scene.get("combat") == null or current_scene.combat.rules == null or current_scene.combat.rules.phase != CombatRules.PHASE_PLAYER:
			await process_frame
		if int(args.index) > 0:
			d.state.index = int(args.index)
			await d._go_to(int(args.index))
		main = current_scene
	else:
		main = load("res://main.tscn").instantiate()
		main.hole_path = args.hole
		root.add_child(main)
		current_scene = main
	await create_timer(1.5).timeout
	if main.player.is_walking():
		main.player.end_walk()
	var dp: Node = main.player
	if args.at != "":
		var p: PackedFloat64Array = args.at.split_floats(",")
		main.ball.global_position = Vector3(p[0], p[1], p[2])
	dp.distance = float(args.dist)
	dp.pitch = deg_to_rad(float(args.pitch))
	var sheet: Image
	for i in 4:
		dp.yaw = i * PI / 2
		await create_timer(0.7).timeout
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		if sheet == null:
			sheet = Image.create_empty(img.get_width() * 2, img.get_height() * 2, false, Image.FORMAT_RGB8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(i % 2, i / 2) * img.get_size())
		print("side %s ball %s cam %s open %.2f worn %d" % [i, main.ball.global_position, dp.camera.global_position, dp.sight.open, dp.sight._worn.size()])
	var path: String = args.out + "sides.png"
	sheet.save_png(ProjectSettings.globalize_path(path) if path.contains("://") else path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))
	quit(0)
