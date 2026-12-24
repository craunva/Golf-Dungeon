extends SceneTree
## Chapter 1's random half as barrows (Casey, 2026-12-13; MoundPlan.chain_groups):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_barrow_chain.gd
## Nine generated holes: mound (1-2), outdoor hole 3, mound (4-5), outdoor
## hole 6, the chieftain's barrow (7-9). Later mounds are dug in from the
## surface: no mound covers another's holes or walks, the walk from an
## outdoor hole goes in through the mound's open entrance and crosses no
## wall, outdoor holes stand on the one ground level, mounds grow and darken
## toward the end, and everything builds under the triangle cap.

var failures := 0
## Seed 2: hole 6 couldn't be placed before 2026-12-21 (mound 2's door
## opened into the wall's third cell in a bay of the room).
const SEEDS := [11, 4242, 2]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for s in SEEDS:
		print("seed %d" % s)
		var layout := _chain(s)
		if layout == null:
			failures += 1
			continue
		await _test_chain(layout)
		if s == SEEDS[0]:
			await _test_walk_back(layout)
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


## The nine random holes of chapter 1 laid out as a run lays them out.
func _chain(run_seed: int) -> ChapterLayout:
	var def := ChapterDef.load_file("res://chapters/chapter_1.json")
	var st := RunState.new()
	st.setup_chapter(def, "solo", [], run_seed)
	var layout := ChapterLayout.new()
	layout.mound_groups = MoundPlan.chain_groups(9)
	var opts := st.gen_options()
	for i in 9:
		var h := RunState.make_hole(run_seed, i, st.difficulty_for(i), st.progress_for(i), st.length, opts)
		var copy := layout.copy()
		var got: Variant = copy.plan_next(h) if h else null
		if got == null:
			_check(false, "hole %d placed" % (i + 1))
			return null
		layout.add(got)
	return layout


## The outdoor stretches stand together: no cell drawn by two, and one height
## wherever they meet. Each barrow hides the others' rooms from its first tee.
func _test_joined(layout: ChapterLayout) -> void:
	var parts: Array = []
	for e in layout.scenery:
		if e.kind == "surface" and int(e.get("rev", 0)) > 0:
			var b := MoundBuilder.new(int(e.seed))
			b.plan = layout.build_input(e)
			b._share_land()
			parts.append(b)
	_check(parts.size() == 2, "both outdoor stretches are planned to join")
	if parts.size() == 2:
		var twice := 0
		for c in parts[0]._owned:
			twice += 1 if parts[1]._owned.has(c) else 0
		_check(twice == 0 and parts[0]._flat_dist == parts[1]._flat_dist and parts[0].noise.seed == parts[1].noise.seed,
				"no ground is drawn twice, and both take their heights from the same land")
	var v := StageView.new()
	var alone := true
	for e in layout.scenery:
		if e.kind == "mound":
			v.look(layout, layout.hole(int(e.holes[0])).tee + Vector3.UP * 1.6)
			alone = alone and v.inside == e.id and v.sees_room(e.id)
	_check(alone, "the first tee of each barrow is seen to be inside it")


## Before the land is joined: playing hole 4, a walk back out to hole 3 still
## finds it and its ground there.
func _test_walk_back(layout: ChapterLayout) -> void:
	var root := Node3D.new()
	get_root().add_child(root)
	var st := ChapterStage.new()
	st.layout = layout
	st.theme = HoleTheme.get_theme("dungeon")
	root.add_child(st)
	st.show_hole(2)
	st.show_hole(3)
	st.drop_behind()
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.make_current()
	cam.global_position = layout.hole(2).cup + Vector3.UP * 1.6
	st.look()
	var ground := st.scenery_nodes.keys().filter(func(id): return String(st.scenery_nodes[id].get_meta("entry").kind) == "surface")
	_check(not st._land_joined() and ground.size() == 1 and (st.scenery_nodes[ground[0]] as Node3D).visible and (st.built[2].holder as Node3D).visible,
			"walking back out to a finished hole finds it and its ground, joined land or not")
	root.queue_free()
	await process_frame


func _test_chain(layout: ChapterLayout) -> void:
	_test_joined(layout)
	var mounds: Array = []
	var surfaces := {}
	for e in layout.scenery:
		if e.kind == "mound":
			mounds.append(e)
		else:
			surfaces[int(e.holes[0])] = e
	_check(mounds.size() == 3 and surfaces.has(2) and surfaces.has(5), "three mounds and the ground round outdoor holes 3 and 6")
	if mounds.size() != 3:
		return
	# No mound covers another's holes, or any outdoor hole.
	var apart := true
	for m in mounds:
		var mine := _cellset(m.room + m.shell + m.get("dome", []))
		for k in layout.size():
			if (m.holes as Array).has(k):
				continue
			for c in layout.placements[k].cells:
				apart = apart and not mine.has(c)
	_check(apart, "no mound covers a hole that isn't its own")
	# Walks in through the open entrance, crossing no wall.
	for mi in [1, 2]:
		var m: Dictionary = mounds[mi]
		var ent: Dictionary = m.entrance
		_check(bool(ent.get("open", false)) and m.has("entry"), "mound %d has an open entrance and a walk in" % (mi + 1))
		var con := layout.connector_to(int(m.holes[0]))
		var through := false
		var clean := true
		var ent_cells := _cellset(ent.get("cells", []))
		var walls := {}
		for other in mounds:
			for c in other.shell:
				walls[c] = true
		for c in other_doors(mounds):
			walls.erase(c)
		for c in con.cells:
			if ent_cells.has(c):
				through = true
			elif walls.has(c):
				clean = false
		_check(through and clean and con.has("ys"), "the walk into mound %d goes down its entrance and crosses no wall" % (mi + 1))
		var ys: Array = con.ys
		_check(float(ys[-1]) < float(ys[0]) - 0.4, "it walks down %.1f m into the mound" % (float(ys[0]) - float(ys[-1])))
	# One ground level outdoors.
	var g := float(surfaces[2].ground_y)
	_check(absf(float(surfaces[5].ground_y) - g) < 0.01 and absf(float(mounds[2].ground_y) - g) < 0.01,
			"both outdoor holes and every mound's top stand on one ground level")
	_check(int(mounds[2].rank) == 2 and (mounds[2].room as Array).size() > (mounds[0].room as Array).size(),
			"the chieftain's barrow is the biggest (%d room cells vs %d)" % [mounds[2].room.size(), mounds[0].room.size()])
	var t0 := Time.get_ticks_msec()
	var sizes: Array = []
	var under := true
	for e in layout.scenery:
		var b := MoundBuilder.build(e)
		sizes.append("%s %dk" % [e.id, (b.tris + b.glow_tris) / 1000])
		under = under and b.tris + b.glow_tris < MoundBuilder.tri_cap(int(e.get("rank", 0)))
	_check(under, "every piece builds under its triangle cap (%s) in %d ms" % [", ".join(sizes), Time.get_ticks_msec() - t0])
	await _test_walks(layout)


## Casey (2026-12-19): no stone walkway is laid between the chain's holes;
## the mounds' floors and the surface carry the walk from each cup to the
## next tee (feet following the floor as the desktop walker's do).
func _test_walks(layout: ChapterLayout) -> void:
	var world := Node3D.new()
	root.add_child(world)
	var stage := ChapterStage.new()
	stage.layout = layout
	var laid := false
	for k in range(1, layout.size()):
		laid = laid or stage.needs_walkway(k)
	_check(not laid, "no walkway is laid between the chain's holes")
	for e in layout.scenery:
		if not layout.scenery_built.has(e.id):
			layout.scenery_built[e.id] = MoundBuilder.build(e)
		world.add_child(MoundBuilder.make_node(layout.scenery_built[e.id]))
	for k in layout.size():
		var holder := Node3D.new()
		world.add_child(holder)
		HoleBuilder.build(layout.hole(k), holder, HoleTheme.get_theme("dungeon"))
	for i in 2:
		await physics_frame
	var space := world.get_world_3d().direct_space_state
	var bad: Array = []
	for i in range(1, layout.size()):
		if not walk_reaches(space, layout.walk_points(i)):
			bad.append(i + 1)
	_check(bad.is_empty(), "the scenery's own ground carries every walk to the next tee %s" % ("" if bad.is_empty() else "(not to holes %s)" % bad))
	stage.free()
	world.queue_free()
	await process_frame


## Feet follow the floor along `pts` (up a step at most, down at most 2.5 m,
## as DesktopPlayer.step_walk) and end on the last point's floor.
static func walk_reaches(space: PhysicsDirectSpaceState3D, pts: Array[Vector3]) -> bool:
	if pts.size() < 2:
		return true
	var feet := pts[0].y
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		var n := maxi(1, ceili(Vector2(b.x - a.x, b.z - a.z).length() / 0.25))
		for t in range(1, n + 1):
			var p := a.lerp(b, float(t) / n)
			var y := HoleBuilder.floor_below(space, p.x, p.z, feet + 0.6, feet, HoleBuilder.FLOOR_LAYER | ChapterStage.WALK_LAYER)
			if is_nan(y) or y < feet - 2.5:
				return false
			feet = y
	return absf(feet - pts[-1].y) < 0.3


static func other_doors(mounds: Array) -> Array:
	var out: Array = []
	for m in mounds:
		out.append_array(m.door.get("cells", []))
		out.append_array(m.entrance.get("cells", []))
	return out
