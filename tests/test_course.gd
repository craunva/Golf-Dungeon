extends SceneTree
## Course backdrops (2026-12-14): the land a chapter's handcrafted holes are
## played in (Course, res://scenery/courses/*.tscn).
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_course.gd
## Chapter 1's course reads its shapes and stream; fitting puts each hole on
## a terrace with no walk problems, and in the saved arrangement (holes built
## round the course) every tee is on its own terrace at its height;
## the build stays in budget, keeps the ground under every green and the
## stream running downhill; the hole-to-course transform matches how
## ChapterLayout turns holes; in a run the arranged block gets a course entry
## and the stage builds the course at the block's origin.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _run() -> void:
	var def := ChapterDef.load_file("res://chapters/chapter_1.json")
	_check(def.course == "barrow_valley" and Course.exists(def.course), "chapter 1 names its course and the scene exists")
	var plan := Course.plan_of(Course.path_for(def.course))
	var numbered := {}
	for s in Course.shapes_of(plan, "terrace") + Course.shapes_of(plan, "chamber"):
		if int(s.hole) > 0:
			numbered[int(s.hole)] = s
	_check(numbered.size() == 9 and numbered.has(10) and numbered.has(18), "a terrace (or the chamber) for each of holes 10-18")
	_check(Course.shapes_of(plan, "arrival").size() == 1 and Course.shapes_of(plan, "jetty").size() == 1
			and (plan.stream as PackedVector2Array).size() > 20, "an arrival, a jetty and a stream")
	_test_xf()
	var holes := def.load_holes()
	var arr := ChapterArrangement.fit_to_course(holes, plan)
	var fit_plan := arr.plan(holes, 10)
	_check(fit_plan.problems.is_empty(), "fitted to the terraces: no overlaps, every walk found")
	# Chapter 1's holes are built round the course (2026-12-21,
	# tools/make_chapter1_back9.gd): each one's tee on its own terrace at the
	# terrace's height, in the saved arrangement (the rest of a hole runs on
	# from there, down the valley, over the stream, into the mound).
	var saved_plan := def.arrangement.plan(holes, 10)
	var on_terrace := true
	var off := ""
	for k in 9:
		var s: Dictionary = numbered[10 + k]
		var w: HoleData = saved_plan.holes[k].hole
		var l := Course._Builder._local(s, w.tee.x, w.tee.z)
		var ok := absf(l.x) <= (s.size as Vector2).x / 2.0 and absf(l.y) <= (s.size as Vector2).y / 2.0 and absf(w.tee.y - (s.pos as Vector3).y) < 0.01
		on_terrace = on_terrace and ok
		if not ok:
			off += " %d: tee %s, terrace %s" % [10 + k, w.tee, s.pos]
	_check(on_terrace, "each hole's tee is on its own terrace, at the terrace height" + off)
	var e18: Dictionary = arr.entries[8]
	_check(e18.offset == def.arrangement.entries[8].offset and int(e18.rot) == int(def.arrangement.entries[8].rot) and int(e18.rot) == 0,
			"the boss hole fits its chamber unturned, its field on the marker: the saved place %s" % e18)
	# Casey arranges the holes by hand in the chapter map, so the saved layout
	# need not be the automatic fit; it only has to work.
	_check(def.arrangement != null and def.arrangement.plan(holes, 10).problems.is_empty(),
			"chapter 1's saved arrangement has no overlaps and every walk is found")
	# The build, round the holes where they are played.
	var placed: Array = saved_plan.holes.map(func(e): return e.hole)
	var t0 := Time.get_ticks_msec()
	var built := Course.build(plan, {"pads": Course.pads_from(placed), "spots": true, "arrival": true})
	var ms := Time.get_ticks_msec() - t0
	_check(int(built.tris) > 10000 and int(built.tris) < 70000, "course in budget: %d triangles (built in %d ms)" % [built.tris, ms])
	var under := true
	var worst := ""
	for w in placed:
		var lay := HoleLayout.new(w)
		for c: Vector2i in ChapterLayout.footprint(w):
			var own := MoundPlan.lowest_in_cell(lay, c)
			if not is_finite(own):
				continue   # hardly any floor in it: what there is, the next check samples
			for o: Vector2 in [Vector2(0, 0), Vector2(-0.9, -0.9), Vector2(0.9, 0.9), Vector2(-0.9, 0.9), Vector2(0.9, -0.9)]:
				var x := c.x * TileCatalog.CELL + o.x
				var z := c.y * TileCatalog.CELL + o.y
				var g := Course.ground_at(built, x, z)
				if g > own - 0.01:
					under = false
					worst = "%s at (%.1f, %.1f): ground %.2f, floor %.2f" % [w.hole_name, x, z, g, own]
	_check(under, "the ground stays under every green " + worst)
	_test_boss_field(plan, built, placed[8])
	# Casey (2026-12-17): the land covered the bottom of Barrow Steps' bowl. It
	# stays under the green's own surface everywhere, dips and bowls too.
	var dips := true
	var dip_at := ""
	var n_dips := 0
	for w in placed:
		var lay := HoleLayout.new(w)
		for c: Vector2i in ChapterLayout.footprint(w):
			for i in 9:
				for j in 9:
					var x := (c.x + (i - 4) * 0.11) * TileCatalog.CELL
					var z := (c.y + (j - 4) * 0.11) * TileCatalog.CELL
					var f := lay.floor_at(Vector2(x, z))
					if is_nan(f):
						continue
					if f < (w as HoleData).tee.y - 0.02:
						n_dips += 1
					var g := Course.ground_at(built, x, z)
					if g > f - 0.005:
						dips = false
						dip_at = "(%s at %.2f, %.2f: ground %.3f, green %.3f)" % [w.hole_name, x, z, g, f]
	_check(dips and n_dips > 0, "the ground stays under the green where it runs below its tee too (%d samples) %s" % [n_dips, dip_at])
	# Casey (2026-12-15): the ground 3 cm under a green capped its cups. It
	# leaves every cup (and pipe mouth) open down to the cup's bottom.
	var open := true
	var n_cups := 0
	var capped := ""
	for pad in Course.pads_from(placed):
		for q: Vector3 in pad.cuts:
			n_cups += 1
			for o: Vector2 in [Vector2.ZERO, Vector2(0.06, 0), Vector2(0, -0.06), Vector2(-0.05, 0.05)]:
				if PaletteMesher.covers(built.main, q.x + o.x, q.z + o.y, q.y - HoleBuilder.CUP_DEPTH + 0.005, q.y - 0.002):
					open = false
					capped = "(capped at %.1f, %.1f)" % [q.x, q.z]
	_check(open and n_cups >= 9, "no ground caps a cup: %d cups and pipe mouths open %s" % [n_cups, capped])
	# Background land runs out to the horizon (Casey, 2026-12-15: not a diorama),
	# with nothing hanging in the sky (the cloud river was taken out).
	var verts: PackedVector3Array = (built.main as Array)[Mesh.ARRAY_VERTEX]
	var lo := Vector3.INF
	var hi := -Vector3.INF
	var near_top := -INF
	var mid := (plan.area as Rect2).get_center()
	for v in verts:
		lo = lo.min(v)
		hi = hi.max(v)
		if Vector2(v.x, v.z).distance_to(mid) < 600.0:
			near_top = maxf(near_top, v.y)
	_check(hi.x - lo.x > 2500.0 and hi.z - lo.z > 2500.0 and near_top < 150.0,
			"far land and mountains reach out past 1 km, nothing in the sky nearby (%.0f x %.0f m, top within 600 m: %.0f m)" % [hi.x - lo.x, hi.z - lo.z, near_top])
	# The loop mound (Casey's sketch): hollow, so its floor stays flat inside.
	var loops := Course.shapes_of(plan, "mound").filter(func(m): return String(m.dressing).contains("loop"))
	var flat := loops.size() == 1
	if flat:
		var lp: Vector3 = loops[0].pos
		for o: Vector2 in [Vector2(0, 0), Vector2(3, 3), Vector2(-4, 2), Vector2(2, -4)]:
			flat = flat and absf(Course.ground_at(built, lp.x + o.x, lp.z + o.y) - lp.y) < 0.15
	_check(flat, "one loop mound, hollow with a flat floor inside")
	# A level way in and out through its door, out past the trench (Casey, 2026-12-16).
	var level := loops.size() == 1
	if level:
		var lp: Vector3 = loops[0].pos
		var lyaw := float(loops[0].yaw)
		var lf := Vector3(-sin(lyaw), 0, -cos(lyaw))
		var ls := Vector3(cos(lyaw), 0, -sin(lyaw))
		var lr := (loops[0].size as Vector2).x / 2.0
		for u in range(0, int(lr) + 5):
			for v: float in [-1.0, 0.0, 1.0]:
				var q := lp + lf * float(u) + ls * v
				level = level and absf(Course.ground_at(built, q.x, q.z) - lp.y) < 0.12
	_check(level, "the loop mound's way in and out is level from inside to past the trench")
	_test_back_nine(plan, built, placed, loops)
	# Its shell is a heightfield like the other mounds (2026-12-16): the grid
	# keeps the doorway's lines, and the shell height used to keep kerb stones
	# out of the hollow matches the triangles as drawn.
	var lines: Array = Course._Builder._loop_lines(9.1, [3.92, 4.42, -1.85, 1.85])
	var lines_ok: bool = lines.has(3.92) and lines.has(4.42) and lines.has(-1.85) and lines.front() == -9.1 and lines.back() == 9.1
	for k in lines.size() - 1:
		lines_ok = lines_ok and float(lines[k + 1]) - float(lines[k]) >= 0.45 and float(lines[k + 1]) - float(lines[k]) <= 2.0
	var gu := [0.0, 2.0]
	var gv := [0.0, 2.0]
	var go := [[Vector3(0, 1, 0), Vector3(0, 2, 0)], [Vector3(0, 3, 0), Vector3(0, 5, 0)]]   # [u][v]
	var mesh_ok: bool = is_equal_approx(Course._Builder._loop_mesh_y(gu, gv, go, 0, 0), 1.0) \
			and is_equal_approx(Course._Builder._loop_mesh_y(gu, gv, go, 2, 2), 5.0) \
			and is_equal_approx(Course._Builder._loop_mesh_y(gu, gv, go, 2, 0), 3.0) \
			and is_equal_approx(Course._Builder._loop_mesh_y(gu, gv, go, 0, 2), 2.0) \
			and is_equal_approx(Course._Builder._loop_mesh_y(gu, gv, go, 1, 1), 3.0)
	_check(lines_ok and mesh_ok, "loop mound shell grid keeps the doorway lines; shell height matches its triangles")
	# The Blender kit (tools/blender/course_props.py) is there and small.
	var kit_ok := true
	var kit_tris := 0
	for m in ["course_door", "course_slab_a", "course_slab_b", "course_loop_door", "course_wall_a", "course_wall_b", "course_wall_low", "course_jetty"]:
		var a := PaletteModels.arrays(m)
		kit_ok = kit_ok and not a.is_empty() and int(a.tris) < 3500
		kit_tris += int(a.get("tris", 0))
	if kit_tris == 0:
		print("  skip the Blender course kit isn't exported here (run tools/blender/course_props.py)")
	else:
		_check(kit_ok, "the Blender course kit loads, each piece small (%d triangles in all)" % kit_tris)
	var down := true
	var water: Array = built.water
	for i in range(1, water.size()):
		down = down and float(water[i].y) <= float(water[i - 1].y) + 0.001
	_check(down and water.size() > 20, "the stream only ever runs downhill (%d samples)" % water.size())
	_check((built.labels as Array).size() >= 9 and (built.floor_faces as PackedVector3Array).size() > 1000 and (built.walls as Array).size() >= 8,
			"labels for the spots and terraces, walk floor, chamber walls")
	var bare := Course.build(plan, {"pads": Course.pads_from(placed), "spots": false, "arrival": false})
	var arrival: Dictionary = Course.shapes_of(plan, "arrival")[0]
	var yaw := float(arrival.yaw)
	var behind: Vector3 = (arrival.pos as Vector3) + Vector3(sin(yaw), 0, cos(yaw)) * 15.0
	var raised := Course.ground_at(built, behind.x, behind.z) - Course.ground_at(bare, behind.x, behind.z)
	_check((bare.labels as Array).is_empty() and raised > 4.0, "in play: no spot signs, no stand-in barrow (%d labels, barrow %.1f m)" % [(bare.labels as Array).size(), raised])
	await _test_run(def)
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


## placement_xf puts a hole's points where ChapterLayout.placed does.
## The boss field (2026-12-18): the chamber marker is the levelled field, the
## room's north and east walls stand (a doorway in the east wall for the
## victory lane), its south and west walls are broken open, nothing of other
## holes' dressing stands on the field, and the ground is just under the
## field's floor (each cell is capped at its own floor, not the lane's foot).
func _test_boss_field(plan: Dictionary, built: Dictionary, h18: HoleData) -> void:
	var s: Dictionary = Course.shapes_of(plan, "chamber")[0]
	var p: Vector3 = s.pos
	var half: Vector2 = (s.size as Vector2) / 2.0
	var rh: Vector2 = (s.room as Vector2) / 2.0
	var ro: Vector2 = Vector2(p.x, p.z) + (s.room_offset as Vector2)
	var on := {"n": 0, "e": 0, "s": 0, "w": 0, "door": 0}
	var d := String(s.door).split(":")
	for wl in built.walls:
		var q: Vector3 = wl[0]
		var side := ""
		if absf(q.z - (ro.y - rh.y)) < 0.3 and absf(q.x - ro.x) < rh.x:
			side = "n"
		elif absf(q.z - (ro.y + rh.y)) < 0.3 and absf(q.x - ro.x) < rh.x:
			side = "s"
		elif absf(q.x - (ro.x - rh.x)) < 0.3 and absf(q.z - ro.y) < rh.y:
			side = "w"
		elif absf(q.x - (ro.x + rh.x)) < 0.3 and absf(q.z - ro.y) < rh.y:
			side = "e"
		if side == "":
			continue
		on[side] += 1
		var along := (q.x - ro.x) if side in ["n", "s"] else (q.z - ro.y)
		if side == d[0] and absf(along - float(d[1])) < float(d[2]) / 2.0:
			on.door += 1
	# Casey's sketch (2026-12-18): only the barrow's back wall stands, behind
	# the throne, with the doorway to the pier (wall stones and its two posts).
	_check(on.s >= 6 and on.n == 0 and on.e == 0 and on.w == 0 and on.door == 0,
			"the boss field: the back wall stands behind the throne with a doorway to the pier, the rest open %s" % on)
	var verts: PackedVector3Array = (built.main as Array)[Mesh.ARRAY_VERTEX]
	var tall := 0
	# Not counting the old wall's stubs (`ruins`), which stand on cells the hole leaves out.
	var ruins: Array[Rect2] = []
	for run in String(s.get("ruins", "")).split(";", false):
		var v4 := run.split(",")
		var ra := Vector2(p.x, p.z) + Vector2(float(v4[0]), float(v4[1]))
		var rb := Vector2(p.x, p.z) + Vector2(float(v4[2]), float(v4[3]))
		ruins.append(Rect2(ra, Vector2.ZERO).expand(rb).grow(1.3))
	for v in verts:
		if absf(v.x - p.x) < half.x - 1.6 and absf(v.z - p.z) < half.y - 1.6 and v.y > p.y + 0.5 \
				and not ruins.any(func(r: Rect2): return r.has_point(Vector2(v.x, v.z))):
			tall += 1
	_check(tall == 0, "nothing of the course stands on the boss field (%d points over it)" % tall)
	var worst := 0.0
	var lay := HoleLayout.new(h18)
	for c: Vector2i in ChapterLayout.footprint(h18):
		var f := lay.floor_at(Vector2(c) * TileCatalog.CELL)
		var inside := absf(c.x * TileCatalog.CELL - p.x) < half.x and absf(c.y * TileCatalog.CELL - p.z) < half.y   # not the pier
		if inside and not is_nan(f) and absf(f - p.y) < 0.6:
			worst = maxf(worst, f - Course.ground_at(built, c.x * TileCatalog.CELL, c.y * TileCatalog.CELL))
	_check(worst < 0.3 and absf(h18.tee.y - p.y) < 0.01, "the ground lies just under the boss field (at most %.2f m below)" % worst)


## The back nine uses the course (Casey, 2026-12-21: bridges over the
## stream, the hole that goes into the loop mound and back out): some hole
## crosses the stream on a bridge deck (small floor on layer 1) with timber
## (a "bridge" object) under it and water below, and some hole has floor
## through the loop mound's doorway, inside and out, both ways (a rail down
## the middle splits the way in from the way out).
func _test_back_nine(plan: Dictionary, built: Dictionary, placed: Array, loops: Array) -> void:
	var stream: PackedVector2Array = plan.stream
	var near_stream := func(p: Vector2) -> bool:
		for i in stream.size() - 1:
			if Geometry2D.get_closest_point_to_segment(p, stream[i], stream[i + 1]).distance_to(p) < 0.8:
				return true
		return false
	var bridges := 0
	for w: HoleData in placed:
		var over := false
		for q in w.sculpt:
			if int(q.get("layer", 0)) == 1:
				var c := Sculpt.centre(Vector2i(q.x, q.z))
				over = over or (near_stream.call(c) and Course.ground_at(built, c.x, c.y) < w.tee.y - 1.0)
		if over and w.objects.any(func(o): return o.type == "bridge"):
			bridges += 1
	_check(bridges >= 2, "%d holes cross the stream on a timber bridge deck" % bridges)
	if loops.size() != 1:
		return
	var lp: Vector3 = loops[0].pos
	var lyaw := float(loops[0].yaw)
	var lf := Vector2(-sin(lyaw), -cos(lyaw))   # out of the doorway
	var ls := Vector2(cos(lyaw), -sin(lyaw))
	var through := false
	for w: HoleData in placed:
		var lay := HoleLayout.new(w)
		var ok := true
		for u: float in [1.5, 3.92, 6.0]:   # inside, in the doorway, outside
			for v: float in [-0.6, 0.6]:
				var p := Vector2(lp.x, lp.z) + lf * u + ls * v
				ok = ok and absf(lay.floor_at(p) - lp.y) < 0.1
		through = through or ok
	_check(through, "a hole runs in through the loop mound's doorway and back out")


func _test_xf() -> void:
	var h := HoleData.load_json("res://holes/dungeon/c1_10_stone_ship.json")
	var ok := true
	for r in 4:
		var o := Vector3i(3, 2, -5)
		var w := ChapterLayout.placed(h, o, r)
		var xf := Course.placement_xf(o, r)
		ok = ok and (xf * h.tee).is_equal_approx(w.tee) and (xf * h.cup).is_equal_approx(w.cup)
	_check(ok, "the hole-to-course transform matches ChapterLayout's quarter turns")


## A thin 4 x 4 m slab with its top at `top`, on `layer`.
func _box_body(parent: Node3D, layer: int, top: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	b.collision_mask = 0
	var s := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 0.1, 4)
	s.shape = box
	s.position = top - Vector3(0, 0.05, 0)
	b.add_child(s)
	parent.add_child(b)
	return b


## A chapter run's arranged block: a course entry at the block's origin,
## built by the stage round the handcrafted holes.
func _test_run(def: ChapterDef) -> void:
	var layout := ChapterLayout.new()
	layout.course = def.course
	var arranged := def.arranged_plan()
	layout.set_arranged(1, arranged)
	var hs := def.load_holes()
	var gen := HoleGenerator.new()
	var ok := layout.place_next(gen.generate(1, 5)) != null
	for k in 3:
		ok = ok and layout.place_next(hs[k]) != null
	var entry: Dictionary = {}
	for e in layout.scenery:
		if e.kind == "course":
			entry = e
	var b := layout.block
	_check(ok and not entry.is_empty() and (entry.origin as Vector3).is_equal_approx(Vector3(b.x * 2.0, b.y * 0.5, b.z * 2.0))
			and (entry.holes as Array).size() == 9 and (entry.keep as Array).size() > 0,
			"the arranged block gets a course entry at its origin, round all nine, keeping off the hole before")
	# Out of the last barrow onto the course: no second ground there (a barrow
	# chain's grass buried chapter 1's hole 11, 2026-12-24).
	var out := ChapterLayout.new()
	out.course = def.course
	out.mound_groups = [[0]]
	out.set_arranged(1, arranged)
	ok = out.place_next(gen.generate(1, 5)) != null and out.place_next(hs[0]) != null
	_check(ok and out.scenery.map(func(e): return e.kind) == ["mound", "course"], "the course is the only ground outside the last barrow")
	var world := Node3D.new()
	root.add_child(world)
	var stage := ChapterStage.new()
	stage.layout = layout
	stage.theme = HoleTheme.get_theme("dungeon")
	world.add_child(stage)
	stage.show_hole(1)
	await process_frame
	var c := stage.get_node_or_null("Course") as Course
	_check(c != null and c.position.is_equal_approx(entry.origin) and int(c.stats.get("tris", 0)) > 0 and not c.show_spots,
			"the stage builds the course at the block's origin, without design notes")
	var hit := world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
			layout.hole(1).tee + Vector3(3.0, 20, 3.0), layout.hole(1).tee + Vector3(3.0, -40, 3.0), ChapterStage.WALK_LAYER))
	_check(not hit.is_empty(), "the course floor is walkable (walk layer)")
	# Casey (2026-12-19): no stone path over the course, its ground is the way.
	_check(stage.walks.is_empty() and not stage.needs_walkway(2) and not stage.needs_walkway(3),
			"no walkway is laid between two holes on the course")
	_check(stage.needs_walkway(1), "the walk from a hole with no scenery round it still gets one")
	# With no walkway up to a raised tee, a walker on the grass steps up onto
	# the hole (step 0.5 m) instead of walking on under it through its base.
	var space := world.get_world_3d().direct_space_state
	var green := _box_body(world, HoleBuilder.FLOOR_LAYER, Vector3(5000, 0.5, 5000))
	var grass := _box_body(world, ChapterStage.WALK_LAYER, Vector3(5000, 0.0, 5000))
	for i in 2:
		await physics_frame
	var y := HoleBuilder.floor_below(space, 5000, 5000, 0.6, 0.0, HoleBuilder.FLOOR_LAYER | ChapterStage.WALK_LAYER)
	_check(is_equal_approx(y, 0.5), "from the grass the walker steps up onto a hole floor 0.5 m higher (%.2f)" % y)
	grass.collision_layer = HoleBuilder.FLOOR_LAYER
	await physics_frame
	y = HoleBuilder.floor_below(space, 5000, 5000, 0.6, 0.0, HoleBuilder.FLOOR_LAYER | ChapterStage.WALK_LAYER)
	_check(is_equal_approx(y, 0.0), "under a hole's own low bridge it still keeps to the floor below (%.2f)" % y)
	green.free()
	grass.free()
	_check(not is_nan(stage.scenery_floor_y(1)), "a ball off a course hole falls out below its base")
	world.queue_free()
