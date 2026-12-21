extends SceneTree
## Before and after pictures of the tile kit's stonework (TileKit): one small
## hole from the same angles in the grey-box (HoleTheme.grey_box) and in stonework, with
## draws and triangles, and a check that both build the same collision.
##   godot --path . -s res://tools/tile_kit_shots.gd -- --out=<path prefix> [--size=1600x900] [--hole=res://...]
## Needs a window (not --headless).

const TILES := [["tee", 0, 0, 0, 0], ["straight", 0, 0, -1, 0], ["side_pit", 0, 0, -2, 0], ["curve", 0, 0, -3, 0],
		["ramp", 1, 0, -3, 270], ["corner", 3, 1, -3, 270], ["cup", 3, 1, -2, 180]]
## [name, eye, look-at]
const VIEWS := [
	["overview", Vector3(-3.2, 4.6, 2.6), Vector3(2.4, 0.0, -3.6)],
	["tee", Vector3(0.45, 1.35, 1.9), Vector3(0.0, 0.0, -2.2)],
	["pit", Vector3(-0.75, 0.95, -2.7), Vector3(0.45, -0.15, -4.1)],
	["curve", Vector3(1.3, 0.95, -4.6), Vector3(-0.5, 0.0, -6.5)],
	["ramp", Vector3(2.6, 1.5, -2.6), Vector3(4.2, 0.1, -6.0)],
	["cup", Vector3(5.1, 1.75, -2.2), Vector3(6.2, 0.5, -5.2)],
	["ball", Vector3(0.05, 0.22, -1.35), Vector3(0.85, 0.05, -2.0)],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://tile_kit_"
	var size := Vector2i(1600, 900)
	var path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--hole="):
			path = a.trim_prefix("--hole=")
		elif a.begins_with("--size="):
			var p := a.trim_prefix("--size=").split("x")
			size = Vector2i(int(p[0]), int(p[1]))
	DisplayServer.window_set_size(size)
	root.msaa_3d = Viewport.MSAA_4X
	var solid := {}
	for theme_id in ["grey_box", "stonework"]:
		HoleTheme.grey_box = theme_id == "grey_box"
		var h := HoleData.load_json(path if path != "" else "res://holes/test_hole.json")
		if path == "":
			h.tiles.clear()
			for t in TILES:
				h.tiles.append({"t": t[0], "x": t[1], "y": t[2], "z": t[3], "r": t[4]})
			h.objects.clear()
			for o in [[0, 0, 0.9, 0.9], [3, 1, 0.9, -0.9]]:
				h.objects.append({"type": "torch", "x": o[0], "y": o[1], "z": 0 if o[0] == 0 else -3, "r": 0, "params": {"offset": [o[2], o[3]]}})
		h.theme = "dungeon"
		var world := Node3D.new()
		root.add_child(world)
		var theme := HoleTheme.get_theme("dungeon")
		theme.build_environment(world, h)
		var built := HoleBuilder.build(h, world, theme)
		solid[theme_id] = _collision(built.root)
		var ball := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = HoleBuilder.BALL_RADIUS
		sm.height = sm.radius * 2
		ball.mesh = sm
		ball.position = Vector3(0.8 - sm.radius, sm.radius, -1.9)   # touching the east rail
		world.add_child(ball)
		var cam := Camera3D.new()
		cam.fov = 60
		cam.near = 0.02
		world.add_child(cam)
		for v in VIEWS:
			cam.position = v[1]
			cam.look_at(v[2])
			cam.make_current()
			for i in 8:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s%s_%s.png" % [out, v[0], "new" if theme.tile_kit else "old"])
			print("%-14s %-9s %3d draws %6d triangles" % [theme_id, v[0], RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
		world.free()
	print("collision the same: %s (%d shapes)" % [solid.grey_box == solid.stonework, (solid.stonework as Array).size()])
	quit(0)


static func _collision(n: Node) -> Array:
	var out := []
	for c: CollisionShape3D in n.find_children("*", "CollisionShape3D", true, false):
		var s := c.shape
		var what: Variant = s.get_faces() if s is ConcavePolygonShape3D else s.points if s is ConvexPolygonShape3D else s.size if s is BoxShape3D else [s.get("radius"), s.get("height")]
		# (Godot numbers the names it makes up itself, so those always differ.)
		var body := String(c.get_parent().name)
		out.append(["" if body.begins_with("@") else body, c.transform, s.get_class(), what])
	return out
