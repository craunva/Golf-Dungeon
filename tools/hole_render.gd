extends SceneTree
## Renders one hole file from above at an angle to a PNG (needs a window).
##   godot --path . -s res://tools/hole_render.gd -- --hole=res://holes/sculpt_sampler.json --out=res://docs/x.png [--pitch=-55] [--yaw=25] [--zoom=3 --focus=x,z]
## --piece=res://setpieces/neutral/x.json renders a set piece instead of a hole.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"hole": "res://holes/test_hole.json", "out": "user://hole_render.png", "pitch": "-55", "yaw": "25", "zoom": "1", "focus": ""}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	var h: HoleData = SetPiece.load_file(args.piece).hole if args.has("piece") else HoleData.load_json(args.hole)
	var world := Node3D.new()
	root.add_child(world)
	var theme := HoleTheme.get_theme(h.theme)
	theme.build_environment(world, h)
	var built := HoleBuilder.build(h, world, theme)
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for c in (built.layout as HoleLayout).cells:
		var p := HoleData.cell_center(c.x, c.y, c.z)
		lo = lo.min(p)
		hi = hi.max(p)
	for q in h.sculpt:   # free floor (a hole can be all small floor, no tiles)
		var sp := Sculpt.centre(Vector2i(q.x, q.z))
		var s3 := Vector3(sp.x, float((q.h as Array).max()), sp.y)
		lo = lo.min(s3)
		hi = hi.max(s3)
	var target := (lo + hi) / 2
	var dist := ((hi - lo).length() * 0.9 + 5.0) / float(args.zoom)
	if args.focus != "":
		# --focus=x,z: look at this point instead of the middle of the hole.
		var f: PackedStringArray = args.focus.split(",")
		target = Vector3(float(f[0]), target.y, float(f[1]))
	var cam := Camera3D.new()
	cam.fov = 50
	world.add_child(cam)
	cam.global_position = target + Basis.from_euler(Vector3(deg_to_rad(float(args.pitch)), deg_to_rad(float(args.yaw)), 0)) * Vector3(0, 0, dist)
	cam.look_at(target, Vector3.UP)
	cam.make_current()
	for i in 30:
		await process_frame
	await RenderingServer.frame_post_draw
	var err := root.get_texture().get_image().save_png(ProjectSettings.globalize_path(args.out))
	print("saved %s (%s)" % [args.out, error_string(err)])
	quit(0 if err == OK else 1)
