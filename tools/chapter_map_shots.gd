extends SceneTree
## Pictures of the chapter map (needs a window):
##   godot --path . -s res://tools/chapter_map_shots.gd -- --out=<prefix>
## <prefix>start.png (chapter 1 as saved or chained), moved.png (hole 12
## raised two steps and turned, hole 13 dragged onto hole 14 to show the
## red problem outline), help.png (orbited, help panel). Nothing is saved.

const ChapterMap := preload("res://scripts/editor/chapter_map.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"out": "user://chapter_map_"}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	var cm: Node = load("res://chapter_map.tscn").instantiate()
	root.add_child(cm)
	current_scene = cm
	await _wait(1.0)
	await _shot(args.out + "start.png")
	cm.select_hole(2)
	cm.raise_selected(2)
	cm.turn_selected(1)
	var to: Vector3i = cm.arr.entries[5].offset - cm.arr.entries[4].offset
	cm.move_hole(4, to)
	await _wait(0.5)
	await _shot(args.out + "moved.png")
	cm.desk_yaw = 0.8
	cm.desk_pitch = deg_to_rad(35)
	cm.desk_dist *= 0.7
	cm._help.visible = true
	await _wait(0.5)
	await _shot(args.out + "help.png")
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
