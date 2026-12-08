extends SceneTree
## Pictures of the desktop hole builder (needs a window):
##   godot --path . -s res://tools/desk_builder_shots.gd -- --out=<prefix> [--hole=res://holes/curve_sampler.json]
## <prefix>start.png (opening view), wall.png (Wall tool, handles, orbited),
## help.png (H panel, zoomed in, a tile carried).

const WorkshopBase := preload("res://scripts/editor/workshop_base.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"out": "user://desk_builder_", "hole": "res://holes/curve_sampler.json"}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	WorkshopBase.AUTOSAVE = "user://shots_desk_builder_autosave.json"
	WorkshopBase.AUTOSAVE_PATH = "user://shots_desk_builder_autosave_path.txt"
	WorkshopBase.session = HoleEdit.new(HoleData.load_json(args.hole))
	var ws: Node = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	current_scene = ws
	await _wait(1.0)
	ws._desk_mouse = ws.desk_camera.unproject_position(ws.content.to_global(Vector3(2, 0, 0)))
	await _shot(args.out + "start.png")
	ws.set_tool("wall")
	ws.desk_orbit(Vector2(-90, 50))
	ws.desk_zoom(ws.desk_camera.unproject_position(ws.content.to_global(Vector3.ZERO)), 1.6)
	ws._desk_mouse = ws.desk_camera.unproject_position(ws.content.to_global(Vector3(0, 0, -2)))
	await _wait(0.5)
	await _shot(args.out + "wall.png")
	ws.reset_view()
	ws.set_tool("paint")
	ws.toggle_help()
	ws.pick_up(ws.content.to_global(Vector3(0, 0, 0)), "mouse")
	ws._desk_mouse = ws.desk_camera.unproject_position(ws.content.to_global(Vector3(4, 0, 0)))
	await _wait(0.5)
	await _shot(args.out + "help.png")
	ws.cancel_carry()
	quit(0)


func _wait(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		await process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(path) if path.begins_with("user://") or path.begins_with("res://") else path)
	print("saved ", path)
