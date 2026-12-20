extends SceneTree
## Renders the flag close up and from the tee, to check it by eye (needs a window).
##   godot --path . -s res://tools/flag_shots.gd -- --out=<path prefix> [--hole=res://holes/crypt_sampler.json]
## Writes <prefix>close.png, <prefix>side.png and <prefix>tee.png.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"hole": "res://holes/crypt_sampler.json", "out": "user://flag_"}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	var h := HoleData.load_json(args.hole)
	var world := Node3D.new()
	root.add_child(world)
	var theme := HoleTheme.get_theme(h.theme)
	theme.build_environment(world, h)
	HoleBuilder.build(h, world, theme)
	var cam := Camera3D.new()
	cam.fov = 50
	world.add_child(cam)
	cam.make_current()
	var top := h.cup + Vector3(0, 0.95, 0)
	var to_tee := (h.tee - h.cup) * Vector3(1, 0, 1)
	to_tee = to_tee.normalized() if to_tee.length() > 0.01 else Vector3.BACK
	var side := to_tee.cross(Vector3.UP)
	var views := {
		"close": [top + to_tee * 0.9 + side * 0.35 + Vector3(0, 0.05, 0), top],
		"side": [top + side * 1.1 - to_tee * 0.3 + Vector3(0, -0.25, 0), top - Vector3(0, 0.3, 0)],
		"tee": [h.tee + Vector3(0, 1.6, 0), h.cup + Vector3(0, 0.5, 0)],
	}
	for name in views:
		var v: Array = views[name]
		cam.global_position = v[0]
		cam.look_at(v[1], Vector3.UP)
		for i in 20:
			await process_frame
		await RenderingServer.frame_post_draw
		var path: String = args.out + name + ".png"
		var err := root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
		print("saved %s (%s)" % [path, error_string(err)])
	quit(0)
