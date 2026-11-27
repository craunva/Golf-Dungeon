extends SceneTree
## Renders a scene in a window for a moment and saves a PNG, then quits.
##   godot --path . -s res://tools/screenshot.gd -- --scene=res://menu.tscn --out=res://docs/menu.png [--frames=90]

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"scene": "res://menu.tscn", "out": "user://screenshot.png", "frames": "90"}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	var scene: Node = load(args.scene).instantiate()
	root.add_child(scene)
	current_scene = scene
	for i in int(args.frames):
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var err := img.save_png(ProjectSettings.globalize_path(args.out))
	print("saved %s (%s)" % [args.out, error_string(err)])
	quit(0 if err == OK else 1)
