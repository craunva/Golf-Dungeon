extends SceneTree
## Generated mound scenery (prototype, 2026-12-11; MoundPlan, MoundBuilder):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_mound.gd
## Four fixed sample holes in a chapter layout with a mound round the first
## three: the room holds every hole with a cell of floor round it, the fourth
## hole goes outside the mound on the surface, its walkway leaves through the
## door only and climbs to the ground, props keep out of play areas and
## walkways, the build stays under its triangle cap in two draw calls, the
## plan survives the trip to a co-op guest, and the stage builds the mound
## and its one light only near its holes.

var failures := 0
const SAMPLES := ["test_hole", "crypt_sampler", "v_room", "test_hole"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var layout := ChapterLayout.new()
	layout.mound_groups = [[0, 1, 2]]
	for i in SAMPLES.size():
		_check(layout.place_next(HoleData.load_json("res://holes/%s.json" % SAMPLES[i])) != null, "hole %d placed" % (i + 1))
	if layout.size() < 4:
		quit(1)
		return
	_test_plan(layout)
	_test_build(layout)
	_test_copy(layout)
	await _test_stage(layout)
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _cellset(a: Array) -> Dictionary:
	var d := {}
	for c in a:
		d[c] = true
	return d


func _test_plan(layout: ChapterLayout) -> void:
	_check(layout.scenery.size() == 2 and layout.scenery[0].kind == "mound" and layout.scenery[1].kind == "surface",
			"a mound round holes 1-3 and the surface round hole 4 are planned")
	var m: Dictionary = layout.scenery[0]
	var room := _cellset(m.room)
	var shell := _cellset(m.shell)
	var margin_ok := true
	for k in 3:
		for c in layout.placements[k].cells:
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					if not room.has(c + Vector2i(dx, dz)):
						margin_ok = false
	_check(margin_ok, "every cell of holes 1-3 has a cell of room floor all round it")
	var outside := true
	for c in layout.placements[3].cells:
		if room.has(c) or shell.has(c):
			outside = false
	_check(outside, "hole 4 is outside the mound")
	_check(not (m.door as Dictionary).is_empty(), "the mound has a door")
	var door := _cellset(m.door.get("cells", []))
	var con := layout.connector_to(3)
	var through := false
	var no_wall := true
	for c in con.cells:
		if door.has(c):
			through = true
		elif shell.has(c):
			no_wall = false
	_check(through and no_wall, "the walk to hole 4 leaves through the door and crosses no wall")
	var dc: Array = m.door.get("cells", [])
	var past: Vector2i = dc[-1] + (dc[-1] - dc[0]).sign() if dc.size() > 1 else Vector2i.ZERO
	_check(dc.size() == MoundPlan.SHELL and not shell.has(past) and not room.has(past),
			"the door passage goes right through the wall (the cell past it is outside)")
	var dome := _cellset(m.get("dome", []))
	var dome_clear := not dome.is_empty()
	for k in layout.size():
		for c in layout.placements[k].cells:
			dome_clear = dome_clear and not dome.has(c)
	for c in con.cells:
		dome_clear = dome_clear and not dome.has(c)
	_check(dome_clear, "the dome's skirt (%d cells) keeps off every hole and the walk out" % dome.size())
	var ys: Array = con.get("ys", [])
	var cup_y: float = layout.hole(2).cup.y
	_check(ys.size() == (con.cells as Array).size() and absf(float(ys[0]) - ChapterLayout.level_y(int(con.level))) < 0.01
			and absf(ChapterLayout.level_y(int(con.level)) - cup_y) < 0.3,
			"the walk out starts level with the last cup")
	var ground := float(m.ground_y)
	_check(absf(layout.hole(3).min_floor_y() - MoundPlan.SINK - ground) < 0.01 and ground > float(m.floor_y) + 0.5,
			"hole 4 stands on the surface, %.1f m above the mound floor" % (ground - float(m.floor_y)))
	var ceil_ok: bool = float(m.ceil_y) >= MoundPlan.max_floor_y(layout.hole(0)) + 3.0
	_check(ceil_ok, "headroom over the holes")


func _test_build(layout: ChapterLayout) -> void:
	var m: Dictionary = layout.scenery[0]
	var t0 := Time.get_ticks_msec()
	var b := MoundBuilder.build(m)
	var ms := Time.get_ticks_msec() - t0
	_check(b.tris > 5000 and b.tris + b.glow_tris < MoundBuilder.TRI_CAP, "mound built: %d + %d glow triangles in %d ms (theme %s)" % [b.tris, b.glow_tris, ms, m.theme])
	_check(b.set_pieces >= 1 and b.set_pieces <= MoundBuilder.MAX_SET_PIECES, "%d set pieces, %d clutter" % [b.set_pieces, b.clutter])
	# No prop in a hole's play area or on a walkway.
	var holes := {}
	for e in m.plinths:
		holes[e[0]] = true
	var walks := {}
	for w in m.walks:
		for c in w.cells:
			walks[c] = true
	var clear := true
	for pc in b.pieces:
		var p: Vector3 = pc[0]
		var c := Vector2i(roundi(p.x / 2.0), roundi(p.z / 2.0))
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var q := c + Vector2i(dx, dz)
				var q2 := Vector2(absf(p.x - q.x * 2.0), absf(p.z - q.y * 2.0)) - Vector2(1, 1)
				var d := Vector2(maxf(q2.x, 0.0), maxf(q2.y, 0.0)).length()
				if holes.has(q) and d < MoundBuilder.PLAY_PAD:
					clear = false
				if walks.has(q) and d < MoundBuilder.WALK_PAD:
					clear = false
	_check(clear, "no prop stands in a hole's play area or on a walkway (%d props)" % b.pieces.size())
	# Holes are set into the floor: the earth (and its walk collision) round
	# every hole is level with that hole's green.
	var level := true
	for e in m.plinths:
		var c: Vector2i = e[0]
		var green := minf(layout.hole(int(e[2])).min_floor_y(), float(e[3]))
		level = level and absf(float(b.fh[c]) - (green - MoundPlan.SINK)) < 0.01
		var boxed := false
		for bx in b.boxes:
			var bp: Vector3 = bx[1]
			var bs: Vector3 = bx[2]
			if bx[0] == "floor" and absf(c.x * 2.0 - bp.x) < bs.x / 2.0 and absf(c.y * 2.0 - bp.z) < bs.z / 2.0 \
					and absf(bp.y + bs.y / 2.0 - (green - MoundPlan.SINK)) < 0.01:
				boxed = true
		level = level and boxed
	_check(level, "the floor and its walk collision are level with every hole's green")
	# Casey (2026-12-15): the earth 3 cm under the greens capped the cups.
	var open := true
	for q: Vector3 in m.cuts:
		for o: Vector2 in [Vector2.ZERO, Vector2(0.06, 0), Vector2(0, -0.06), Vector2(-0.05, 0.05)]:
			open = open and not PaletteMesher.covers(b.main, q.x + o.x, q.z + o.y, q.y - HoleBuilder.CUP_DEPTH + 0.005, q.y - 0.002)
	_check(open and (m.cuts as Array).size() >= (m.holes as Array).size(), "the floor leaves every cup open (%d cups)" % (m.cuts as Array).size())
	# A shaped dip goes below its tile's level: the earth under it drops too.
	var dh := HoleData.new()
	dh.tiles.append({"t": "dip", "x": 0, "y": 0, "z": 0, "r": 0})
	var low := MoundPlan.lowest_in_cell(HoleLayout.new(dh), Vector2i.ZERO)
	_check(low < -TileCatalog.DIP_DEPTH * 0.8, "a dip tile's lowest green is found (%.3f m)" % low)
	var n := MoundBuilder.make_node(b)
	var mi := n.get_node("Mesh") as MeshInstance3D
	_check(mi.mesh.get_surface_count() == 2 and n.get_node_or_null("MoundLight") != null,
			"one mesh in two draws (swatch, glow), one real light")
	var floors := 0
	for s in n.get_node("SceneryFloor").get_children():
		floors += 1
	_check(floors > 0 and n.get_node("SceneryWalls").get_child_count() > 0, "walk floor and wall collision")
	n.free()
	var s := MoundBuilder.build(layout.scenery[1])
	_check(s.tris > 2000 and s.tris < MoundBuilder.TRI_CAP, "surface built: %d triangles" % s.tris)


func _test_copy(layout: ChapterLayout) -> void:
	var d := layout.to_dict()
	var guest := ChapterLayout.from_dict(JSON.parse_string(JSON.stringify(d)))
	var same := guest.scenery.size() == layout.scenery.size()
	if same:
		var a: Dictionary = layout.scenery[0]
		var b: Dictionary = guest.scenery[0]
		same = a.room == b.room and a.door.cells == b.door.cells and a.theme == b.theme and absf(float(a.floor_y) - float(b.floor_y)) < 1e-4 \
				and b.mids.has(1)
	var con: Dictionary = guest.connector_to(3)
	_check(same and con.has("ys"), "a co-op guest gets the same mound and the walk out's heights")


func _test_stage(layout: ChapterLayout) -> void:
	var root := Node3D.new()
	get_root().add_child(root)
	var st := ChapterStage.new()
	st.layout = layout
	st.theme = HoleTheme.get_theme("dungeon")
	root.add_child(st)
	st.show_hole(0)
	_check(st.scenery_nodes.has("mound0") and not st.scenery_nodes.has("surface3"), "on hole 1 the mound is built, not the surface")
	var l := st.scenery_nodes["mound0"].get_node("MoundLight") as OmniLight3D
	var mid: Vector3 = layout.scenery[0].mids[0]
	_check(l.visible and Vector2(l.position.x - mid.x, l.position.z - mid.z).length() < 0.01, "the mound's light hangs over hole 1")
	_check(is_equal_approx(st.scenery_floor_y(1), layout.hole(1).min_floor_y() - HoleBuilder.BASE_THICKNESS),
			"the ball is out once it drops through the floor to the bottom of the hole's base")
	st.show_hole(2)
	_check(st.scenery_nodes.has("surface3"), "on hole 3 the surface is built too")
	st.show_hole(3)
	st.drop_behind()
	await process_frame
	_check(st.scenery_nodes.has("mound0") and st.scenery_nodes.has("surface3") and st.built.has(2), "once out on hole 4 the mound and its holes stay")
	# A teleport out of the mound: the ground is there on the next frame.
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.make_current()
	cam.global_position = layout.scenery[0].mids[0]
	st.look()
	var hidden: bool = not (st.scenery_nodes["surface3"] as Node3D).visible
	st._next_look = 60.0
	cam.global_position = layout.hole(3).tee + Vector3.UP * 1.6
	await process_frame
	await process_frame
	_check(hidden and (st.scenery_nodes["surface3"] as Node3D).visible, "a jump out of the mound shows the ground at once")
	root.queue_free()
	await process_frame
