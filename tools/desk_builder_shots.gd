extends SceneTree
## Pictures of the desktop hole builder (needs a window):
##   godot --path . -s res://tools/desk_builder_shots.gd -- --out=<prefix> [--hole=res://holes/curve_sampler.json]
## <prefix>start.png (opening view), wall.png (Wall tool, handles, orbited),
## help.png (H panel, zoomed in, a tile carried), objects.png, hole.png, open.png
## and pieces.png (the pages). With --vr only vr.png: the wrist panel's pages
## side by side, flat.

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
	var vr := "--vr" in OS.get_cmdline_user_args()
	WorkshopBase.force_vr = vr
	var ws: Node = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	current_scene = ws
	await _wait(1.0)
	if vr:
		await _vr_pages(ws, args.out + "vr.png")
		quit(0)
		return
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
	ws.toggle_help()
	ws.set_brush("gate")
	ws.part_index = ws.edit.hole.objects.size()
	ws.edit.hole.objects.append({"type": "gate", "x": 0.0, "z": 0.0, "r": 0, "params": {}})
	for page in ["Objects", "Hole", "Open", "Pieces"]:
		ws._show_page(page)
		ws._refresh_ui()
		await _wait(0.6)
		await _shot(args.out + page.to_lower() + ".png")
	quit(0)


func _vr_pages(ws: Node, path: String) -> void:
	var ims: Array[Image] = []
	for page in ["Tiles", "Objects", "Hole", "Help"]:
		ws.set_tool("wall" if page == "Tiles" else "paint")
		ws.wall_index = 0
		ws._show_page(page)
		ws._refresh_ui()
		await _wait(0.5)
		await RenderingServer.frame_post_draw
		var im: Image = ws.palette.viewport.get_texture().get_image()
		im.convert(Image.FORMAT_RGBA8)
		ims.append(im)
	var w := ims[0].get_width()
	var sheet := Image.create((w + 20) * ims.size(), ims[0].get_height(), false, Image.FORMAT_RGBA8)
	for i in ims.size():
		sheet.blit_rect(ims[i], Rect2i(Vector2i.ZERO, ims[i].get_size()), Vector2i(i * (w + 20), 0))
	sheet.save_png(ProjectSettings.globalize_path(path))
	print("saved ", path)


func _wait(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		await process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(path) if path.begins_with("user://") or path.begins_with("res://") else path)
	print("saved ", path)
