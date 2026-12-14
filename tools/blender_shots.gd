extends SceneTree
## Side-by-side renders of a Blender-made prop against the procedural one it
## replaces, lit like a mound (warm torch light, dim ambient): left the old
## MoundBuilder runestone, right the Blender one (assets/blender/runestone.glb).
##   godot --path . -s res://tools/blender_shots.gd -- --out=<path prefix>
## Needs a window (not --headless).


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://blender_"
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
	var b := MoundBuilder.new(11)
	b.box(Transform3D(Basis.IDENTITY, Vector3(0, -0.05, 0.3)), Vector3(8, 0.1, 5), "earth", 2)
	b.box(Transform3D(Basis.IDENTITY, Vector3(0, 1.4, 1.2)), Vector3(8, 2.8, 0.3), "earth", 1)
	# MoundBuilder set pieces: +z faces the wall, -z the room.
	var t0 := b.tris
	b._runestone(Transform3D(Basis.IDENTITY, Vector3(1.1, 0, 0.5)), false)
	var t1 := b.tris
	b._runestone(Transform3D(Basis.IDENTITY, Vector3(-1.1, 0, 0.5)), true)
	print("runestone triangles: old %d, blender %d" % [t1 - t0, b.tris - t1])
	var mi := MeshInstance3D.new()
	mi.mesh = PaletteMesher.make_mesh(b.commit())
	world.add_child(mi)
	var l := OmniLight3D.new()
	l.light_color = Color("#ffa04a")
	l.light_energy = 2.8
	l.omni_range = 9.0
	l.position = Vector3(-0.6, 2.4, -2.2)
	world.add_child(l)
	var l2 := OmniLight3D.new()
	l2.light_color = Color("#ffc870")
	l2.light_energy = 1.0
	l2.omni_range = 6.0
	l2.position = Vector3(2.4, 1.4, -1.6)
	world.add_child(l2)
	var cam := Camera3D.new()
	cam.fov = 45
	world.add_child(cam)
	cam.make_current()
	var shots := [
		["pair.png", Vector3(0, 1.3, -3.6), Vector3(0, 0.85, 0.5)],
		["pair_side.png", Vector3(2.6, 1.6, -2.6), Vector3(0, 0.8, 0.5)],
		["new_close.png", Vector3(-0.95, 1.1, -1.25), Vector3(-1.1, 0.9, 0.5)],
		["new_foot.png", Vector3(-1.6, 0.6, -1.0), Vector3(-1.1, 0.25, 0.5)],
		["old_close.png", Vector3(1.25, 1.1, -1.25), Vector3(1.1, 0.9, 0.5)],
		["player_eye.png", Vector3(0.4, 1.65, -4.5), Vector3(0.6, 0.8, 0.5)],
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
