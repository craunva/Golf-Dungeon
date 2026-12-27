extends SceneTree
## Palette bone props (CryptProps, 2026-12-12): the skull, bones, sleeping
## skeleton and crypt wall niche build as palette meshes that merge into one
## surface, the niche is solid like a wall while the rest is decoration, the
## planner goes round the niche, each prop stays in its triangle budget, and
## mounds set at most MAX_NICHES niches on plain wall edges clear of play.
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_crypt_props.gd
## A content suite: kept out of the default run (run_tests.ps1 -Content).

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_budget()
	_test_hole()
	_test_mound()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _tris(draw: Callable) -> int:
	var pm := PaletteMesher.new(3)
	draw.call(pm)
	return pm.tris


func _test_budget() -> void:
	var skel := _tris(func(pm): CryptProps.sleeping_skeleton(pm, Transform3D.IDENTITY))
	var niche := _tris(func(pm): CryptProps.wall_niche(pm, Transform3D.IDENTITY))
	var skull := _tris(func(pm): CryptProps.floor_skull(pm, Transform3D.IDENTITY))
	_check(skel < 6500 and niche < 7000 and skull < 2400, "triangles: skeleton %d, niche with skeleton %d, skull %d" % [skel, niche, skull])
	# The niche (with its candle) draws nothing on the glow surface
	# unless asked, so in a hole it costs no transparent draw.
	var pm := PaletteMesher.new(3)
	CryptProps.wall_niche(pm, Transform3D.IDENTITY)
	_check(pm.glow_tris == 0, "a plain niche has no glow faces")


func _test_hole() -> void:
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 2, 0)
	for z in [1, 0, -1, -2]:
		h.add_tile("plaza", 0, 0, z, 0)
		h.add_tile("plaza", 1, 0, z, 0)
	h.add_tile("cup", 0, 0, -3, 0)
	var at := {"skeleton": [1, 1, [0.0, 0.0]], "crypt_niche": [1, -1, [0.0, 0.0]], "skull": [0, -1, [-0.6, 0.0]], "bones": [0, 0, [0.6, 0.6]]}
	for t in at:
		var p: Dictionary = (HoleEdit.OBJECTS[t] as Dictionary).duplicate(true)
		p.offset = at[t][2]
		h.add_object(t, at[t][0], 0, at[t][1], 0, p)
	h.refresh()
	var planner := HolePlanner.new(h)
	_check(planner.obstacles.size() == 1, "the niche is the one prop the planner goes round (%d)" % planner.obstacles.size())
	var holder := Node3D.new()
	root.add_child(holder)
	var built: Dictionary = HoleBuilder.build(h, holder, HoleTheme.get_theme("dungeon"), {})
	var mat: Material = load(PaletteMesher.MAT_PATH)
	var palette := []
	var stack: Array = [built.root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			for i in (n as MeshInstance3D).mesh.get_surface_count():
				# (The rails' stones are in it too; the shadow of it all is a mesh
				# of its own: HoleBuilder.merge_static.)
				if (n as MeshInstance3D).get_active_material(i) == mat and (n as MeshInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
					palette.append(n)
	_check(palette.size() == 1, "all four props share one merged palette mesh (%d)" % palette.size())
	if palette.size() == 1:
		var arr: Array = (palette[0] as MeshInstance3D).mesh.surface_get_arrays(0)
		_check(arr[Mesh.ARRAY_TEX_UV2] != null and (arr[Mesh.ARRAY_TEX_UV2] as PackedVector2Array).size() > 0,
				"the merge keeps the painted-atlas UV2")
	# Collision: rays straight down onto each prop's spot.
	var shapes := 0
	var niche_top := -1.0
	for body in built.root.find_children("*", "StaticBody3D", true, false):
		for cs in (body as Node).get_children():
			if cs is CollisionShape3D and (cs as CollisionShape3D).shape is BoxShape3D \
					and ((cs as CollisionShape3D).shape as BoxShape3D).size.is_equal_approx(CryptProps.NICHE_SIZE):
				shapes += 1
				niche_top = (cs as CollisionShape3D).position.y + CryptProps.NICHE_SIZE.y / 2
	_check(shapes == 1 and absf(niche_top - CryptProps.NICHE_SIZE.y) < 0.01, "the niche is one solid block %.2f m tall" % niche_top)
	holder.queue_free()


func _test_mound() -> void:
	var layout := ChapterLayout.new()
	layout.mound_groups = [[0, 1, 2]]
	for name in ["test_hole", "crypt_sampler", "v_room", "test_hole"]:
		layout.place_next(HoleData.load_json("res://holes/%s.json" % name))
	var m: Dictionary = layout.scenery[0]
	var holes := {}
	for e in m.plinths:
		holes[e[0]] = true
	var walks := {}
	for w in m.walks:
		for c in w.cells:
			walks[c] = true
	var total := 0
	for sd in [3, 21, 40]:
		m.seed = sd
		var b := MoundBuilder.build(m)
		total += int(b.niches)
		_check(int(b.niches) <= MoundBuilder.MAX_NICHES, "seed %d: %d niches" % [sd, b.niches])
		for spot in b.niche_spots:
			var e: Vector3 = spot[0]
			var o: Vector3 = spot[1]
			var c := Vector2i(roundi((e.x - o.x) / 2.0), roundi((e.z - o.z) / 2.0))
			_check(m.room.has(c) and not holes.has(c) and not walks.has(c), "seed %d: niche on cell %s, a plain floor cell" % [sd, c])
	_check(total > 0, "some mound gets a niche (%d over 3 seeds)" % total)
