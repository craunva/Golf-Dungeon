extends SceneTree
## Renders generated holes to PNGs, one per difficulty, for eyeballing:
##   godot --path . -s res://tools/gen_render.gd -- --difficulties=1,3,5 --seed=1 --out=res://docs/generated
## Writes <out>_d<difficulty>.png. Needs a window (not --headless).

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"difficulties": "1,3,5", "seed": "1", "out": "user://generated"}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	root.size = Vector2i(1280, 800)
	for ds in str(args.difficulties).split(","):
		var d := int(ds)
		var h := HoleGenerator.generate(d, int(args.seed) * 100 + d)
		var scene := Node3D.new()
		root.add_child(scene)
		var theme := HoleTheme.get_theme(h.theme)
		theme.build_environment(scene, h)
		var built := HoleBuilder.build(h, scene, theme)
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		for c in (built.layout as HoleLayout).cells:
			var p := HoleData.cell_center(c.x, c.y, c.z)
			lo = lo.min(p)
			hi = hi.max(p)
		var centre := (lo + hi) / 2 + Vector3(0, 0, 0.12) * (hi.z - lo.z)
		var span := maxf(hi.x - lo.x, hi.z - lo.z) + TileCatalog.CELL * 2
		var cam := Camera3D.new()
		cam.fov = 45
		scene.add_child(cam)
		cam.global_position = centre + Vector3(0.3, 1.2, 0.7).normalized() * span * 1.3
		cam.look_at(centre, Vector3.UP)
		var label := Label.new()
		label.text = "Difficulty %d  ·  par %d  ·  %d tiles" % [d, h.par, h.tiles.size()]
		label.position = Vector2(20, 16)
		label.add_theme_font_size_override("font_size", 30)
		label.add_theme_constant_override("outline_size", 8)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		var layer := CanvasLayer.new()
		layer.add_child(label)
		scene.add_child(layer)
		for i in 30:
			await process_frame
		await RenderingServer.frame_post_draw
		var path := "%s_d%d.png" % [args.out, d]
		var err := root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
		print("saved %s (%s) %s" % [path, error_string(err), h.get_meta("generator")])
		scene.queue_free()
		await process_frame
	quit(0)
