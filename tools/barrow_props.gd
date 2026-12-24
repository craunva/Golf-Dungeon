extends SceneTree
## Every barrow prop (MoundBuilder's set pieces and clutter) in one picture,
## each on its own patch of earth in barrow light, for judging the models:
##   godot --path . -s res://tools/barrow_props.gd -- --out=<file.png> [--only=urn,chest] [--cols=5]
## Needs a window (not --headless).

const TILE := Vector2i(480, 400)
const PIECES := ["ship", "rack", "shields", "grave", "runestone", "gold", "chest", "seat", "urns", "fallen", "log", "mushrooms"]
const CLUTTER := ["barrel", "sacks", "crate", "spears", "rocks", "urn", "coins", "candles", "mushroom"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://barrow_props.png"
	var only: PackedStringArray = []
	var cols := 5
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
		elif a.begins_with("--cols="):
			cols = int(a.trim_prefix("--cols="))
	var kinds: Array = []
	for k in PIECES:
		if only.is_empty() or only.has(k):
			kinds.append([k, true])
	for k in CLUTTER:
		if only.is_empty() or only.has(k):
			kinds.append([k, false])
	var vp := SubViewport.new()
	vp.size = TILE
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#0e0a0c")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#7a6874")
	env.environment.ambient_light_energy = 0.8
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	vp.add_child(env)
	var l := OmniLight3D.new()
	l.light_color = Color("#ffa04a")
	l.light_energy = 3.0
	l.omni_range = 9.0
	l.shadow_enabled = true
	l.position = Vector3(-1.6, 2.4, -2.4)
	vp.add_child(l)
	var cam := Camera3D.new()
	cam.fov = 40
	vp.add_child(cam)
	cam.make_current()
	var rows := ceili(kinds.size() / float(cols))
	var sheet := Image.create(TILE.x * cols, TILE.y * rows, false, Image.FORMAT_RGB8)
	for i in kinds.size():
		var b := MoundBuilder.new(3 + i)
		b.box(Transform3D(Basis.IDENTITY, Vector3(0, -0.05, 0)), Vector3(9, 0.1, 9), "earth", 2)
		var before: int = b.tris + b.glow_tris
		if kinds[i][1]:
			b._set_piece(kinds[i][0], Vector3.ZERO, Vector3.RIGHT, Vector3.BACK)
		else:
			b._clutter(kinds[i][0], Vector3.ZERO, Vector3.BACK)
		print("%s: %d triangles" % [kinds[i][0], b.tris + b.glow_tris - before])
		var mi := MeshInstance3D.new()
		mi.mesh = PaletteMesher.make_mesh(b.commit())
		vp.add_child(mi)
		var far: float = {"ship": 6.4, "fallen": 3.6, "grave": 3.2, "gold": 3.2, "seat": 3.4, "shields": 5.0, "log": 3.4, "rack": 5.0, "runestone": 3.4}.get(kinds[i][0], 2.4 if kinds[i][1] else 1.9)
		cam.position = Vector3(0.45, 0.62, -0.78).normalized() * far + Vector3(0, 0.25, 0)
		cam.look_at(Vector3(0, 0.25 if far < 3.0 else 0.5, 0))
		for f in 4:
			await process_frame
		var img := vp.get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, TILE), Vector2i(i % cols, i / cols) * TILE)
		mi.free()
	sheet.save_png(out)
	print("saved ", out)
	quit()
