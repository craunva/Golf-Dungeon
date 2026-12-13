extends SceneTree
## Close-up renders of the palette bone props (CryptProps): the crypt wall
## niche with its sleeping skeleton, the skeleton alone, the skull and the
## bone pile, lit like a mound (warm torch light, dim ambient).
##   godot --path . -s res://tools/prop_shots.gd -- --out=<path prefix>
## Needs a window (not --headless).


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://props_"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#0e0a0c")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#7a6874")
	env.environment.ambient_light_energy = 0.8
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.add_child(env)
	var pm := PaletteMesher.new(7)
	# Floor and a bit of wall either side, so the niche sits in something.
	pm.box(Transform3D(Basis.IDENTITY, Vector3(0, -0.05, 0.5)), Vector3(8, 0.1, 5), "earth", 2)
	pm.box(Transform3D(Basis.IDENTITY, Vector3(0, 1.4, 0.6)), Vector3(6, 2.8, 0.3), "earth", 1)
	CryptProps.wall_niche(pm, Transform3D.IDENTITY)
	CryptProps.sleeping_skeleton(pm, Transform3D(Basis(Vector3.UP, 0.4), Vector3(-2.2, 0, -1.6)))
	CryptProps.floor_skull(pm, Transform3D(Basis(Vector3.UP, 0.5), Vector3(1.6, 0, -1.4)))
	CryptProps.bone_pile(pm, Transform3D(Basis.IDENTITY, Vector3(2.3, 0, -1.2)), 0.55, 1)
	for i in 3:
		CryptProps.floor_bone(pm, Transform3D(Basis(Vector3.UP, i * 1.3), Vector3(0.9 + i * 0.15, 0, -1.9 + i * 0.1)), 0.3 + i * 0.05)
	var arrays := pm.commit()
	print("props: %d triangles" % arrays.tris)
	var mi := MeshInstance3D.new()
	mi.mesh = PaletteMesher.make_mesh(arrays)
	world.add_child(mi)
	# The niche faces -z (the room side of its frame).
	var l := OmniLight3D.new()
	l.light_color = Color("#ffa04a")
	l.light_energy = 2.8
	l.omni_range = 9.0
	l.position = Vector3(-1.2, 2.2, -2.6)
	world.add_child(l)
	var l2 := OmniLight3D.new()
	l2.light_color = Color("#ffc870")
	l2.light_energy = 1.0
	l2.omni_range = 6.0
	l2.position = Vector3(1.8, 1.4, -2.4)
	world.add_child(l2)
	var cam := Camera3D.new()
	cam.fov = 45
	world.add_child(cam)
	cam.make_current()
	var shots := [
		["niche.png", Vector3(0.6, 1.25, -2.3), Vector3(0, 0.85, -0.1)],
		["niche_head.png", Vector3(1.3, 1.0, -0.9), Vector3(0.6, 0.82, -0.15)],
		["niche_top.png", Vector3(0.45, 1.1, -0.55), Vector3(0.55, 0.7, -0.15)],
		["niche_close.png", Vector3(0.35, 1.05, -1.0), Vector3(0.2, 0.82, -0.1)],
		["head.png", Vector3(0.3, 1.0, -0.55), Vector3(0.55, 0.85, -0.05)],
		["head_side.png", Vector3(0.95, 1.05, -0.45), Vector3(0.5, 0.85, -0.05)],
		["skeleton.png", Vector3(-1.6, 1.2, -2.6), Vector3(-2.2, 0.1, -1.6)],
		["skull_front.png", Vector3(1.6 - 0.48 * 0.55, 0.2, -1.4 - 0.88 * 0.55), Vector3(1.6, 0.1, -1.4)],
		["skull_macro.png", Vector3(1.6 - 0.48 * 0.3 + 0.08, 0.16, -1.4 - 0.88 * 0.3), Vector3(1.6, 0.13, -1.4)],
		["skull_bones.png", Vector3(1.6, 0.75, -2.4), Vector3(1.9, 0.08, -1.5)],
	]
	for s in shots:
		cam.global_position = s[1]
		cam.look_at(s[2])
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_viewport().get_texture().get_image()
		img.save_png(out + String(s[0]))
		print("saved ", out + String(s[0]))
	quit(0)
